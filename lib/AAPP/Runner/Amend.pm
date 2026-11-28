package AAPP::Runner::Amend;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Spec     ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_AMENDMENT_APPROVAL DEFAULT_CHANGELOG_MAX_LEN);
use AAPP::CommitEngine ();
use AAPP::Config       ();
use AAPP::Doc::Plan    ();
use AAPP::Governance   ();
use AAPP::Issue        ();
use AAPP::JSON         ();
use AAPP::Logger       ();
use AAPP::MiniPlan     ();
use AAPP::Paths        ();
use AAPP::Plan         ();
use AAPP::Runner       ();
use AAPP::State        ();
use AAPP::Util         ();
use AAPP::Git          ();
use AAPP::Git::Index   ();

# The actions of the amend verb, in the order help shows them.
our @ACTIONS = qw(request archived approve refuse withdraw decision deviation status);

# The actions an archived plan takes: its corrections (C lines) only.
our @ARCHIVED_ACTIONS = qw(archived approve refuse withdraw status);

# The plan an action names: its number, read by the one plan-number reader.
my $PLAN = { name => 'pid', count => 'one', check => sub { return defined AAPP::Util::plan_number( $_[0] ) ? 1 : 0 } };

# A ledger number: a request '73', 'R73', 'r73', a range '73..75' or 'all'; on an archived plan a
# correction '1', 'C1' or 'c1'. Which series it names follows the plan.
my $CHECK_NUMBER = sub { return scalar( AAPP::Doc::Plan::ledger_number( $_[0], 'R' ) ) || scalar( AAPP::Doc::Plan::ledger_number( $_[0], 'C' ) ) };

# The allow-list of each action (P-204 §2): its targets, keywords, tokens and texts.
our %SPECS = (
    request => { verb => 'amend request', targets => [$PLAN], keywords => { file => 'optional', heading => 'optional' }, tokens => ['land-now'], texts => 1 },
    archived => { verb => 'amend archived', targets => [$PLAN], keywords => { file => 'one-plus' }, texts => 1 },
    approve => { verb => 'amend approve', targets => [ $PLAN, { name => 'n', count => 'one-plus', check => $CHECK_NUMBER } ], tokens => ['land-now'] },
    refuse   => { verb => 'amend refuse',   targets => [ $PLAN, { name => 'n', count => 'one', check => $CHECK_NUMBER } ], texts => 1 },
    withdraw => { verb => 'amend withdraw', targets => [ $PLAN, { name => 'n', count => 'one', check => $CHECK_NUMBER } ], texts => 1 },
    decision => { verb => 'amend decision', targets => [ $PLAN, { name => 'n', count => 'optional', check => $CHECK_NUMBER } ], keywords => { heading => 'optional' }, texts => 1 },
    deviation => { verb => 'amend deviation', targets => [$PLAN], keywords => { file => 'optional' }, texts => 1 },
    status    => { verb => 'amend status',    targets => [$PLAN] },
);

# The lock that keeps a ledger's numbering and its commit together.
our $LOCK_PREFIX = 'amend';

# aapp.amendmentApprovalRequired: 'false' approves a free file request when it is made.
our $APPROVAL_KEY = 'aapp.amendmentApprovalRequired';

# The pointer a refusal of the command's form ends with.
our $SEE = "; see 'aapp help amend'";

# Usage     : my ($rc, $required) = approval_required()
# Purpose   : Whether a file request waits for an approval (aapp.amendmentApprovalRequired).
# Returns   : (RETURN_OK, 1 or 0), or (RETURN_FAIL, $message) for a value other than true or false.
sub approval_required
{
    my $v = AAPP::Config::get($APPROVAL_KEY) // DEFAULT_AMENDMENT_APPROVAL;
    if ( $v ne 'true' && $v ne 'false' ) {
        return ( RETURN_FAIL, "$APPROVAL_KEY is '$v'; use true or false." );
    }
    return ( RETURN_OK, $v eq 'true' ? 1 : 0 );
}

# Usage     : AAPP::Runner::Amend->run($action, $pid, @args)
# Purpose   : 'aapp amend': every plan's amendments. The ledger follows the plan named (its group's,
#             or its own); each change is one plans commit, and every refusal comes before any change.
# Returns   : The result { rc, message, data, notices }; a bare action prints the verb's help.
sub run
{
    my ( $class, $action, @args ) = @_;
    if ( !defined $action ) {
        require AAPP::Runner::Help;
        return AAPP::Runner::Help->run('amend');
    }
    if ( !$SPECS{$action} ) {
        return _fail( "Unknown amend action '$action'. Known: " . join( ', ', @ACTIONS ) . $SEE );
    }
    push @AAPP::Runner::words, $action;
    my ( $rc, $parsed ) = AAPP::Util::args_read( $SPECS{$action}, @args );
    if ( $rc != RETURN_OK ) {
        return _fail($parsed);
    }
    my ( $c, $why ) = _context( $action, $parsed );
    if ( !defined $c ) {
        return _fail($why);
    }
    my %run = ( deviation => \&deviation, request => \&request, approve => \&approve, refuse => \&refuse, withdraw => \&withdraw, decision => \&decision );
    if ( $c->{archived} ) {
        %run = ( archived => \&archived, approve => \&correction_approve, refuse => \&correction_refuse, withdraw => \&correction_withdraw );
    }
    if ( $action eq 'status' ) {
        return $c->{archived} ? correction_status($c) : status($c);
    }
    if ( $action ne 'decision' ) {
        my ( $clean, $msg ) = _helper( sub { return AAPP::Plan::refuse_uncommitted( $c->{lf}, 'Amend' ) } );
        return _fail($msg) if $clean != RETURN_OK;
    }
    my $lock = "$LOCK_PREFIX/" . File::Basename::basename( $c->{lf}, '.md' );
    my ( $locked, $msg ) = _helper( sub { return AAPP::Paths::lock_acquire( $lock, undef, "$c->{ledger}'s amendments" ) } );
    if ( $locked != RETURN_OK ) {
        return _fail($msg);
    }
    my $result = $run{$action}->($c);
    AAPP::Paths::lock_release($lock);
    return $result;
}

# Usage     : my ($c, $why) = _context($action, \%parsed)
# Purpose   : The plan named, its ledger (AAPP::State::ledger_file; a deviation's is always its own) and
#             the paths an action writes; every action but status needs the plan in development.
# Returns   : (\%context, ''), or (undef, $message).
sub _context
{
    my ( $action, $parsed ) = @_;
    my $num  = AAPP::Util::plan_number( $parsed->{targets}[0] );
    my $live = defined $num ? AAPP::Plan::member_file("P-$num") : undef;
    my $af   = defined $num && !defined $live ? AAPP::Plan::archived_file("P-$num") : undef;
    if ( $action eq 'archived' && defined $live ) {
        return ( undef, "P-$num is in current/; a change to a plan not yet archived is a request: aapp amend request P-$num file <path> \"<reason>\"." );
    }
    if ( $action eq 'archived' && !defined $af ) {
        return ( undef, "No archived plan P-$num in done/ or release/*/plans/." );
    }
    if ( defined $af ) {
        if ( !grep { $_ eq $action } @ARCHIVED_ACTIONS ) {
            return ( undef, "P-$num is archived; it takes corrections only: aapp amend archived P-$num file <path> \"<reason>\"." );
        }
        my $plans = AAPP::State::plans_root();
        my $c     = {
            action => $action, parsed => $parsed, pf => $af, id => "P-$num", archived => 1, is_group => 0, lf => $af, ledger => "P-$num", in_group => 0,
            rel    => File::Spec->abs2rel( $af, $plans ), texts => $parsed->{texts}, keywords => $parsed->{keywords}, tokens => $parsed->{tokens},
        };
        return ( $c, '' );
    }
    my ( $pf, $msg ) = _helper( sub { return AAPP::Plan::plan_file( $parsed->{targets}[0], 'amend' ) } );
    if ( !defined $pf ) {
        return ( undef, $msg );
    }
    my $id = AAPP::Plan::id_of($pf);
    my $lf = $action eq 'deviation' ? $pf : AAPP::State::ledger_file($pf);
    if ( !defined $lf ) {
        my $gid = AAPP::State::plan_field( $pf, 'Group' ) // '';
        return ( undef, "$id is a member of group $gid, which is not in current/; its ledger cannot be found." );
    }
    if ( $action ne 'status' && ( AAPP::Config::plan_status_slug($pf) // '' ) ne 'in-development' ) {
        return ( undef, "$id is not ⚡ In Development; amendments are made while it is." );
    }
    my $c = {
        action    => $action,
        parsed    => $parsed,
        pf        => $pf,
        id        => $id,
        is_group  => AAPP::State::is_group_plan($pf) ? 1 : 0,
        lf        => $lf,
        ledger    => AAPP::Plan::id_of($lf),
        in_group  => AAPP::State::is_group_plan($lf) ? 1 : 0,
        rel       => 'current/' . File::Basename::basename($lf),
        texts     => $parsed->{texts},
        keywords  => $parsed->{keywords},
        tokens    => $parsed->{tokens},
    };
    return ( $c, '' );
}

# Usage     : my ($value, $message) = _helper(sub { ... })
# Purpose   : Calls a shared helper that prints its own refusal; its [ ERROR ] text becomes the message
#             (AAPP::Util::call_with_message, P-205 DEV-1); its other lines are left out.
# Returns   : The helper's value and its error text (a general one when it printed none).
sub _helper
{
    my ($code) = @_;
    my ( $value, $message ) = AAPP::Util::call_with_message($code);
    return ( $value, $message ne '' ? $message : 'The command was refused.' );
}

# Usage     : return _fail($message)
# Purpose   : A refusal as a result.
# Returns   : { rc => RETURN_FAIL, message, data => {}, notices => [] }.
sub _fail
{
    my ($message) = @_;
    return AAPP::Runner::refusal($message);
}

# Usage     : return _done($message, [\%data], @notices)
# Purpose   : A success as a result; each notice a text, shown as an info line.
# Returns   : { rc => RETURN_OK, message, data, notices }.
sub _done
{
    my ( $message, $data, @notices ) = @_;
    return { rc => RETURN_OK, message => $message, data => $data // {}, notices => [ map { [ 'info', 'amend', $_ ] } @notices ] };
}

# Usage     : _restore($plans, 'current/P12-x.md')
# Purpose   : Puts a plan file back as it was before this command's first write to it (its lease's
#             snapshot), after a step that did not commit; a file this command never wrote stays.
# Returns   : 1; a [ WARN ] line when it cannot be written back.
sub _restore
{
    my ( $plans, $rel ) = @_;
    my $entry = AAPP::Plan::lease_of("$plans/$rel") // return 1;
    if ( AAPP::Plan::plan_rollback( "$plans/$rel", $entry->{snapshot} ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'WARN', "Could not restore $rel." );
    }
    return 1;
}

# Usage     : my ($rc, $text) = _one_line($value, 'reason')
# Purpose   : A text argument kept on one ledger line.
# Returns   : (RETURN_OK, the trimmed text), or (RETURN_FAIL, $message).
sub _one_line
{
    my ( $value, $what ) = @_;
    if ( !defined $value || $value =~ /^\s*$/ ) {
        return ( RETURN_FAIL, "The \"<$what>\" is required$SEE" );
    }
    if ( $value =~ /[\n\r]/ || $value =~ / — / ) {
        return ( RETURN_FAIL, "The $what must be a single line without ' — '." );
    }
    return ( RETURN_OK, $value =~ s/^\s+|\s+$//gr );
}

# Usage     : my ($sha, $message) = _commit($c, $subject, \%event, @extra_paths)
# Purpose   : The plans commit of one amend action, then the post-amend hook and the amend event.
# Returns   : (the short sha, ''), or (undef, $message) with the ledger restored.
sub _commit
{
    my ( $c, $subject, $ev, @extra ) = @_;
    my $plans = AAPP::State::plans_root();
    my ( $rc, $msg ) = _helper( sub { return AAPP::CommitEngine::plans_commit( $subject, $c->{rel}, @extra ) } );
    if ( $rc != RETURN_OK ) {
        _restore( $plans, $c->{rel} );
        AAPP::State::forget( $c->{lf} );
        return ( undef, "$msg\n   Nothing committed; $c->{rel} is as it was." );
    }
    return ( report( $c, $ev ), '' );
}

# Usage     : my $sha = report({ action, id, ledger }, { record, record_id, by, reason, file, [answers], [branch, landed] })
# Purpose   : After an amend commit, a landing's too: the post-amend hook and the amend event (event: the
#             action, or 'land'), naming the ledger line by record and record_id; 'answers' on a decision,
#             'branch' and 'landed' on a landing only. The one reporter of the amend lifecycle.
# Returns   : The plans commit's short sha.
sub report
{
    my ( $c, $ev ) = @_;
    my $sha = AAPP::Plan::short_sha( 'HEAD', AAPP::State::plans_root() ) // '';
    my %f   = ( plan_id => $c->{id}, ledger => $c->{ledger}, record => '', record_id => '', by => $c->{id}, reason => '', file => '', %{$ev} );
    my @keys = qw(plan_id ledger record record_id by reason file);
    push @keys, 'answers' if exists $ev->{answers};
    push @keys, qw(branch landed) if exists $ev->{landed};
    my $data = AAPP::Plan::hook_data( command => '"amend"', event => AAPP::JSON::json_str( $c->{action} ), ( map { $_ => AAPP::JSON::json_str( $f{$_} ) } @keys ),
        commit => AAPP::JSON::json_str($sha) );
    if ( AAPP::Plan::hook( 'post-amend', $data ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'WARN', '[Amend] A post-amend hook failed; the change stands.' );
    }
    AAPP::Logger::log_event( 'amend', $c->{action}, { map { $_ => $f{$_} } @keys } );
    return $sha;
}

# Usage     : my ($rc, $message) = _verify($c, $n, $token, $heading [, 'C1'])
# Purpose   : P-131's governance gate for an amendment (verify_amendment): with aapp.governanceHandler set
#             the handler decides; without one the approval recorded in the ledger stands. The label
#             names the line in the refusal (R<n> by default).
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub _verify
{
    my ( $c, $n, $token, $heading, $label ) = @_;
    my ($rc) = AAPP::Util::call_with_message(
        sub { return AAPP::Governance::check_gate( 'verify_amendment', $c->{ledger}, $c->{lf}, decision_num => $n, token => $token, heading => $heading ) } );
    if ( $rc == RETURN_OK ) {
        return ( RETURN_OK, '' );
    }
    $label //= $n ? "R$n" : '';
    return ( RETURN_FAIL, "The governance handler (aapp.governanceHandler) refused $c->{action}" . ( $label ne '' ? " $label" : '' ) . '; nothing changed.' );
}

# ------------------------------------------------------------------------------
# Deviations
# ------------------------------------------------------------------------------

# Usage     : deviation($c)   # aapp amend deviation <pid> [ file <path> ] "<reason>"
# Purpose   : Logs when and why the plan departs from its §2, under its own '### Amendments' (a group's
#             member too); a file named must be one of its Target Files. Under 'strict' governance it
#             passes verify_amendment.
# Returns   : The result.
sub deviation
{
    my ($c) = @_;
    if ( $c->{is_group} ) {
        return _fail("$c->{id} is a group plan; its sections change by a decision ('aapp amend decision').");
    }
    my ( $ok, $reason ) = _one_line( $c->{texts}[0], 'reason' );
    return _fail($reason) if $ok != RETURN_OK;
    my $path = $c->{keywords}{file} // '';
    if ( $path ne '' && !grep { $_ eq $path } AAPP::State::plan_target_paths( $c->{pf} ) ) {
        return _fail("`$path` is not one of $c->{id}'s Target Files; a deviation names its own files only.");
    }
    my ( $own, $msg ) = _helper( sub { return AAPP::Plan::owner_check( $c->{pf}, $c->{id} ) } );
    return _fail($msg) if $own != RETURN_OK;
    if ( AAPP::Governance::governance_mode() eq 'strict' ) {
        my ( $passed, $why ) = _verify( $c, 0, 'deviation', '' );
        return _fail($why) if $passed != RETURN_OK;
    }
    my $k    = AAPP::Plan::ledger_next( $c->{lf}, 'DEV' );
    my $line = AAPP::Doc::Plan::deviation_render( { n => $k, date => AAPP::Plan::today(), path => $path, why => $reason } );
    if ( AAPP::Plan::ledger_append( $c->{lf}, 'amends', $line ) != RETURN_OK ) {
        return _fail("Could not write $c->{rel}.");
    }
    my ( $sha, $why ) = _commit( $c, "amend(deviation): $c->{id} DEV-$k", { record => 'deviation', record_id => "DEV-$k", reason => $reason, file => $path } );
    return _fail($why) if !defined $sha;
    return _done("📝 [Amend] DEV-$k logged in $c->{id} ($sha).");
}

# ------------------------------------------------------------------------------
# Requests
# ------------------------------------------------------------------------------

# Usage     : my $why = _outside_claim($c, $path)
# Purpose   : For a group's ledger: a plan outside the group, in development, that declares the file.
# Returns   : The refusal's text, or '' when none does.
sub _outside_claim
{
    my ( $c, $path ) = @_;
    if ( !$c->{in_group} ) {
        return '';
    }
    my %in = map { $_ => 1 } $c->{ledger}, AAPP::State::group_members( $c->{lf} );
    my ($outside) = grep { $_->{via} eq 'target' && !$in{ $_->{plan} } && !AAPP::MiniPlan::is_mini( $_->{plan} ) } AAPP::State::claims_for_path($path);
    return defined $outside ? "`$path` is a Target File of $outside->{plan}, outside group $c->{ledger}; it cannot be requested here." : '';
}

# Usage     : request($c)   # aapp amend request <pid> ( file <path> [ land-now ] | heading "<heading>" ) "<reason>"
# Purpose   : Records the plan's request, pending, in its ledger: a file outside its Target Files, or (a
#             group's plan) a heading of the group plan to correct. The requester is the plan named, from
#             its own checkout. A held file is recorded too; it waits for its holder, shown when read.
# Returns   : The result.
sub request
{
    my ($c) = @_;
    my ( $file, $heading ) = @{ $c->{keywords} }{qw(file heading)};
    my $land = $c->{tokens}{'land-now'} ? 1 : 0;
    if ( defined $file == defined $heading ) {
        return _fail( q{A request names a file ('file <path>') or a heading ('heading "<heading>"')} . $SEE );
    }
    if ( defined $heading && $land ) {
        return _fail( q{'land-now' goes with a file request} . $SEE );
    }
    if ( defined $heading && !$c->{in_group} ) {
        return _fail("$c->{id} is in no group; a heading request corrects a group plan's section.");
    }
    if ( defined $file && $c->{is_group} ) {
        return _fail("$c->{id} is a group plan, which writes no code; a file request comes from the member that needs the file.");
    }
    my ( $ok, $reason ) = _one_line( $c->{texts}[0], 'reason' );
    return _fail($reason) if $ok != RETURN_OK;
    my ( $own, $msg ) = _helper( sub { return AAPP::Plan::owner_check( $c->{pf}, $c->{id} ) } );
    return _fail($msg) if $own != RETURN_OK;
    my ( $read, $required ) = approval_required();
    return _fail($required) if $read != RETURN_OK;
    my $requester = $c->{id};
    if ( defined $file ) {
        if ( grep { $_ eq $file } AAPP::State::plan_target_paths( $c->{pf} ) ) {
            return _fail("`$file` is already one of $requester\'s Target Files.");
        }
        my ($covered) = AAPP::State::oob_covered( $c->{pf}, $file );
        if ( defined $covered ) {
            return _fail("`$file` is under $requester\'s Out of Bounds '$covered->[1]'; the write guard refuses it even when granted.");
        }
        my ($open) = grep { $_->{requester} eq $requester && $_->{path} eq $file && $_->{state} =~ /^(?:pending|approved\b|committed)/ } AAPP::State::amend_requests( $c->{lf} );
        if ( defined $open ) {
            return _fail("R$open->{n} holds `$file`; use it, or withdraw it first: aapp amend withdraw $requester $open->{n} \"<reason>\".");
        }
        my $outside = _outside_claim( $c, $file );
        return _fail($outside) if $outside ne '';
    } else {
        ( $ok, $heading ) = _one_line( $heading, 'heading' );
        return _fail($heading) if $ok != RETURN_OK;
    }
    my $n    = AAPP::Plan::ledger_next( $c->{lf}, 'R' );
    my %r    = ( n => $n, date => AAPP::Plan::today(), requester => $requester, path => $file // '', heading => $heading // '', summary => $reason, land_now => defined $file && $land ? 1 : 0, state => 'pending' );
    my @held = AAPP::State::request_holders( AAPP::State::parse_request( AAPP::Doc::Plan::request_render( \%r ) ) );
    my $auto = defined $file && !$required && !$land && !@held;
    $r{state} = $auto ? 'approved (auto)' : 'pending';
    if ( AAPP::Plan::ledger_append( $c->{lf}, $c->{in_group} ? 'requests' : 'amends', AAPP::Doc::Plan::request_render( \%r ) ) != RETURN_OK ) {
        return _fail("Could not write $c->{rel}.");
    }
    my ( $sha, $why ) = _commit( $c, "amend(request): $c->{ledger} R$n from $requester", { record => 'request', record_id => "R$n", reason => $reason, file => $file // '' } );
    return _fail($why) if !defined $sha;
    if ($auto) {
        return _done("📝 [Amend] R$n recorded in $c->{ledger} and approved ($sha): make it from your worktree in one commit, 'aapp commit \"<msg>\" amendment $n'.");
    }
    return _done( "📝 [Amend] R$n recorded in $c->{ledger} ($sha), waiting for approval" . ( @held ? '; it waits for ' . join( ', ', @held ) . ', which holds the file' : '' ) . '.',
        {}, 'Do not implement ' . ( $file // $heading ) . " yet; continue with your own Target Files, or stop. Check: aapp amend status $requester" );
}

# Usage     : my ($rc, @requests) = _numbered($c, @tokens)
# Purpose   : The pending requests a list names: '73', 'R73', 'r73', '73..78', 'all' (every pending one),
#             each form read by AAPP::Doc::Plan::ledger_number.
# Returns   : (RETURN_OK, request hash refs), or (RETURN_FAIL, $message).
sub _numbered
{
    my ( $c, @tokens ) = @_;
    my %by = map { $_->{n} => $_ } AAPP::State::amend_requests( $c->{lf} );
    my ( @nums, %seen );
    foreach my $t (@tokens) {
        my @n = AAPP::Doc::Plan::ledger_number( $t, 'R' );
        if ( !@n ) {
            return ( RETURN_FAIL, "'$t' names no request (73, R73, 73..78 or all)$SEE" );
        }
        push @nums, $n[0] eq 'all' ? ( grep { $by{$_}{state} eq 'pending' } sort { $a <=> $b } keys %by ) : @n;
    }
    @nums = grep { !$seen{$_}++ } @nums;
    if ( !@nums ) {
        return ( RETURN_FAIL, "No pending request in $c->{ledger}." );
    }
    foreach my $n (@nums) {
        if ( !$by{$n} ) {
            return ( RETURN_FAIL, "$c->{ledger} has no request R$n." );
        }
        if ( $by{$n}{state} ne 'pending' ) {
            return ( RETURN_FAIL, "R$n is not pending ($by{$n}{state})." );
        }
    }
    return ( RETURN_OK, map { $by{$_} } @nums );
}

# Usage     : approve($c)   # aapp amend approve <pid> <n> [ <n> ]... [ land-now ]
# Purpose   : Approves pending requests of the plan's ledger in one plans commit, each checked first: its
#             file held by no other plan or request, and passed by the governance gate. 'land-now' (file
#             requests) opens each one's amendment mini plan, cut from the ledger plan's branch; without
#             it the request lands with its requester's done.
# Returns   : The result; nothing changed on a refusal.
sub approve
{
    my ($c) = @_;
    my $land = $c->{tokens}{'land-now'} ? 1 : 0;
    my ( $read, $required ) = approval_required();
    return _fail($required) if $read != RETURN_OK;
    if ( !$required ) {
        return _fail("$APPROVAL_KEY is false: a free file request is approved when it is made.");
    }
    my ( $ok, @reqs ) = _numbered( $c, @{ $c->{parsed}{targets}[1] } );
    return _fail( $reqs[0] ) if $ok != RETURN_OK;
    my %asked;
    foreach my $r (@reqs) {
        if ( $land && $r->{path} eq '' ) {
            return _fail("R$r->{n} is a heading request; 'land-now' goes with file requests.");
        }
        my @held = AAPP::State::request_holders($r);
        if (@held) {
            return _fail( "R$r->{n}: `$r->{path}` is held by " . join( ', ', @held ) . '; it can be approved once that is closed.' );
        }
        if ( $r->{path} ne '' && $asked{ $r->{path} }++ ) {
            return _fail("Two requests in this approval ask for `$r->{path}`; approve one of them.");
        }
        my ( $passed, $why ) = _verify( $c, $r->{n}, $land ? 'land-now' : 'with done', $r->{heading} );
        return _fail($why) if $passed != RETURN_OK;
    }
    my $parent = '';
    if ($land) {
        my $why;
        ( $parent, $why ) = _parent($c);
        return _fail($why) if !defined $parent;
    }
    my $approver = AAPP::Issue::issue_author();
    my ( @extra, @opened, @told );
    foreach my $r (@reqs) {
        my $line = $r->{line};
        my $now  = $land && $r->{path} ne '';
        if ( !$now && $r->{land_now} ) {
            push @told, "R$r->{n} asked for 'land-now'; approved without it, it lands with $r->{requester}'s done ('aapp amend approve $c->{ledger} $r->{n} land-now' sets it).";
        }
        my $body = $line =~ s/ — [^—]*$//r;
        $body =~ s/ · land now$//;
        $body .= ' · land now' if $now;
        if ( _set_line( $c->{lf}, $line, "$body — approved ($approver)" ) != RETURN_OK ) {
            _rollback( $c, @extra );
            return _fail("Could not write $c->{rel}.");
        }
        if ($now) {
            my ( $wt, $msg ) = _helper( sub { return _open_land_now( $c, $r, $parent ) } );
            if ( !defined $wt ) {
                _rollback( $c, @extra );
                return _fail($msg);
            }
            push @extra, AAPP::MiniPlan::amendment( $c->{ledger}, $r->{n} )->{file_rel};
            push @opened, [ $r, $wt ];
        }
    }
    my $list = _ranges( map { $_->{n} } @reqs );
    my ( $sha, $why ) = _commit( $c, "amend(approve): $c->{ledger} $list" . ( $land ? ' land-now' : '' ), { record => 'request', record_id => $list, by => $approver, reason => $land ? 'land-now' : 'with done' }, @extra );
    if ( !defined $sha ) {
        _rollback( $c, @extra );
        return _fail($why);
    }
    my %wt_of = map { $_->[0]{n} => $_->[1] } @opened;
    my @lines;
    foreach my $r (@reqs) {
        if ( $r->{path} eq '' ) {
            push @lines, "📝 [Amend] R$r->{n} approved; write the section into $c->{ledger}, then apply it: aapp amend decision $c->{ledger} $r->{n} \"<reason>\"";
        } elsif ( defined $wt_of{ $r->{n} } ) {
            my $m = AAPP::MiniPlan::amendment( $c->{ledger}, $r->{n} );
            push @lines, "📝 [Amend] R$r->{n} approved to land now: $r->{requester} makes it in $m->{wt_rel} ($m->{branch} from $parent), in one commit: aapp commit \"<msg>\" amendment $r->{n}";
        } else {
            my ( undef, undef, $rel ) = AAPP::Plan::worktree_abs( AAPP::Plan::member_file( $r->{requester} ) // '' );
            push @lines, "📝 [Amend] R$r->{n} approved: $r->{requester} makes it" . ( defined $rel ? " in $rel" : '' ) . ", in one commit: aapp commit \"<msg>\" amendment $r->{n}";
        }
    }
    return _done( join( "\n", @lines ), {}, @told );
}

# Usage     : my $text = _ranges(73, 74, 75, 80)
# Purpose   : Request numbers as a commit subject names them: runs as 'R73..R75', the rest one by one.
# Returns   : The text ('R73..R75, R80').
sub _ranges
{
    my (@nums) = sort { $a <=> $b } @_;
    my @runs;
    foreach my $n (@nums) {
        if ( @runs && $runs[-1][1] + 1 == $n ) {
            $runs[-1][1] = $n;
        } else {
            push @runs, [ $n, $n ];
        }
    }
    return join( ', ', map { $_->[0] == $_->[1] ? "R$_->[0]" : "R$_->[0]..R$_->[1]" } @runs );
}

# Usage     : my ($branch, $message) = _parent($c)
# Purpose   : The branch a 'land-now' change lands on, from the ledger plan: a group's landing branch
#             (AAPP::State::group_branch), or the parent named in the plan's Base.
# Returns   : ($branch, ''), or (undef, $message).
sub _parent
{
    my ($c) = @_;
    my $br = $c->{in_group} ? AAPP::State::group_branch( $c->{lf} ) : AAPP::State::plan_base_branch( $c->{lf} );
    if ( !defined $br || $br eq '' || !defined AAPP::State::branch_ref($br) ) {
        return ( undef, "$c->{ledger} has no parent branch to land on" . ( defined $br && $br ne '' ? " ('$br' does not exist)" : '' ) . "; approve without 'land-now'." );
    }
    return ( $br, '' );
}

# Usage     : my $wt = _open_land_now($c, $r, $parent)
# Purpose   : R<n>'s amendment mini plan: its worktree cut from the parent's tip, R<n>'s file its only
#             declared file; the caller commits its file with the ledger.
# Returns   : The worktree path, or undef after an [ ERROR ] line.
sub _open_land_now
{
    my ( $c, $r, $parent ) = @_;
    my $m    = AAPP::MiniPlan::amendment( $c->{ledger}, $r->{n} );
    my @head = (
        "# 🧩 Amendment $m->{label}: $r->{summary}",
        AAPP::Doc::Plan::field_render( 'Plan ID',   $m->{binding} ),
        AAPP::Doc::Plan::field_render( 'Amendment', "R$r->{n} of $c->{ledger} (by $r->{requester})" ),
    );
    my $note = "Temporary mini plan (P-130): deleted when R$r->{n} lands on $parent; $c->{ledger}'s ledger is the record.";
    return AAPP::MiniPlan::open_plan( AAPP::State::plans_root(), $m, $parent, 'Amendment', \@head, $note, "$r->{path}\tR$r->{n}" );
}

# Usage     : _rollback($c, @mini_plan_rels)
# Purpose   : Undoes an approval that did not commit: the ledger from HEAD, the mini plans opened.
# Returns   : 1.
sub _rollback
{
    my ( $c, @minis ) = @_;
    my $plans = AAPP::State::plans_root();
    foreach my $rel (@minis) {
        my $mp = "$plans/$rel";
        my ( $wt_rel, $br ) = AAPP::State::plan_worktree($mp);
        AAPP::MiniPlan::drop_worktree( AAPP::Paths::abs_path( $wt_rel, AAPP::Paths::resolve()->{primary_root} ), $br ) if defined $wt_rel;
        AAPP::Plan::plan_remove($mp);
    }
    _restore( $plans, $c->{rel} );
    AAPP::State::forget( $c->{lf} );
    return 1;
}

# Usage     : my $rc = _set_line($ledger_file, $old_line, $new_line)
# Purpose   : Replaces one ledger line as it reads now.
# Returns   : RETURN_OK, or RETURN_FAIL when the line is gone.
sub _set_line
{
    my ( $lf, $old, $new ) = @_;
    my $done = 0;
    my $rc   = -f $lf ? AAPP::Plan::plan_edit( $lf, sub { return $done = $_[0]->replace_line( $old, $new ) ? 1 : 0 } ) : RETURN_FAIL;
    return $rc == RETURN_OK && $done ? RETURN_OK : RETURN_FAIL;
}

# Usage     : my ($rc, $r) = _one_request($c)
# Purpose   : The one request the action's <n> names, whatever its state.
# Returns   : (RETURN_OK, the request), or (RETURN_FAIL, $message).
sub _one_request
{
    my ($c) = @_;
    my $given = $c->{parsed}{targets}[1];
    my @n     = AAPP::Doc::Plan::ledger_number( $given, 'R' );
    if ( @n != 1 || $n[0] eq 'all' ) {
        return ( RETURN_FAIL, "'$given' names more than one request; $c->{action} takes one$SEE" );
    }
    my ($r) = grep { $_->{n} == $n[0] } AAPP::State::amend_requests( $c->{lf} );
    if ( !defined $r ) {
        return ( RETURN_FAIL, "$c->{ledger} has no request R$n[0]." );
    }
    return ( RETURN_OK, $r );
}

# Usage     : refuse($c)   # aapp amend refuse <pid> <n> "<reason>"
# Purpose   : Refuses a pending request of the plan's ledger, with its reason.
# Returns   : The result.
sub refuse
{
    my ($c) = @_;
    my ( $ok, $r ) = _one_request($c);
    return _fail($r) if $ok != RETURN_OK;
    if ( $r->{state} ne 'pending' ) {
        return _fail("R$r->{n} is not pending ($r->{state}).");
    }
    my $reason;
    ( $ok, $reason ) = _one_line( $c->{texts}[0], 'reason' );
    return _fail($reason) if $ok != RETURN_OK;
    if ( AAPP::Plan::request_set_state( $c->{lf}, $r->{n}, "refused: $reason" ) != RETURN_OK ) {
        return _fail("Could not write $c->{rel}.");
    }
    my ( $sha, $why ) = _commit( $c, "amend(refuse): $c->{ledger} R$r->{n}", { record => 'request', record_id => "R$r->{n}", by => AAPP::Issue::issue_author(), reason => $reason, file => $r->{path} } );
    return _fail($why) if !defined $sha;
    return _done("📝 [Amend] R$r->{n} refused ($sha): $reason");
}

# Usage     : withdraw($c)   # aapp amend withdraw <pid> <n> "<reason>"
# Purpose   : Closes a pending or approved request not yet committed, 'closed · withdrawn: <reason>', its
#             'land-now' mini plan removed. By its requester, from its checkout; for an archived
#             requester, by an approver through the governance gate.
# Returns   : The result; nothing changed on a refusal.
sub withdraw
{
    my ($c) = @_;
    my ( $ok, $r ) = _one_request($c);
    return _fail($r) if $ok != RETURN_OK;
    my $n = $r->{n};
    if ( $r->{path} eq '' && $r->{heading} eq '' ) {
        return _fail("$c->{ledger} has no request R$n.");
    }
    if ( $r->{state} ne 'pending' && $r->{state} !~ /^approved\b/ ) {
        return _fail("R$n is $r->{state}; only a pending or approved request not yet committed is withdrawn.");
    }
    my $reason;
    ( $ok, $reason ) = _one_line( $c->{texts}[0], 'reason' );
    return _fail($reason) if $ok != RETURN_OK;
    my $rf = $r->{requester} eq $c->{ledger} ? $c->{lf} : AAPP::Plan::member_file( $r->{requester} );
    if ( !defined $rf ) {
        my ( $passed, $why ) = _verify( $c, $n, 'withdraw', $r->{heading} );
        return _fail($why) if $passed != RETURN_OK;
    } elsif ( !$c->{in_group} ) {
        my ( $own, $msg ) = _helper( sub { return AAPP::Plan::owner_check( $c->{lf}, $c->{ledger} ) } );
        return _fail($msg) if $own != RETURN_OK;
    } elsif ( AAPP::Plan::buffer_value( AAPP::State::active_buffer_file() ) ne $r->{requester} ) {
        return _fail("R$n is $r->{requester}'s request; $r->{requester} withdraws it from its own checkout.");
    }
    if ( AAPP::Plan::request_set_state( $c->{lf}, $n, "closed · withdrawn: $reason" ) != RETURN_OK ) {
        return _fail("Could not write $c->{rel}.");
    }
    my @extra;
    if ( $r->{land_now} ) {
        my $rel = AAPP::Plan::drop_land_now( $c->{lf}, $n );
        push @extra, $rel if defined $rel;
    }
    my ( $sha, $why ) = _commit( $c, "amend(withdraw): $c->{ledger} R$n", { record => 'request', record_id => "R$n", by => $r->{requester}, reason => $reason, file => $r->{path} }, @extra );
    if ( !defined $sha ) {
        _restore( AAPP::State::plans_root(), $_ ) foreach @extra;
        $why .= "\n   R${n}'s amendment worktree is removed; 'aapp amend withdraw $c->{id} $n \"<reason>\"' again closes it." if @extra;
        return _fail($why);
    }
    my ( undef, undef, $freed ) = $r->{path} ne '' ? AAPP::Util::call_with_message( sub { return AAPP::Plan::freed_notice( $r->{path} ) } ) : ( 1, '', [] );
    return _done( "📝 [Amend] R$n withdrawn ($sha): $reason", {}, @{$freed} );
}

# ------------------------------------------------------------------------------
# Corrections to archived plans (P-208)
# ------------------------------------------------------------------------------

# Usage     : my ($requester, $message) = _requester()
# Purpose   : Who asks for a correction: the plan in development bound in this checkout (its own
#             checkout, owner-checked), or '—' when the checkout is bound to no such plan.
# Returns   : ('P-<n>' or '—', ''), or (undef, $message).
sub _requester
{
    my $bound = AAPP::Plan::buffer_value( AAPP::State::active_buffer_file() ) // '';
    my $bpf   = $bound =~ /^P-[0-9]+\z/ ? AAPP::Plan::member_file($bound) : undef;
    if ( !defined $bpf || ( AAPP::Config::plan_status_slug($bpf) // '' ) ne 'in-development' ) {
        return ( '—', '' );
    }
    my ( $own, $msg ) = _helper( sub { return AAPP::Plan::owner_check( $bpf, $bound ) } );
    return $own == RETURN_OK ? ( $bound, '' ) : ( undef, $msg );
}

# Usage     : my $restore = _queue_keep()
# Purpose   : The plans queue as it is before a correction's write (seeded first when missing), and the
#             code that puts it back when the commit does not happen.
# Returns   : (RETURN_OK, the restore code), or (RETURN_FAIL, $message).
sub _queue_keep
{
    my $qf  = AAPP::Plan::queue_file();
    my $had = defined $qf && -f $qf;
    my $old = $had ? AAPP::Plan::read_lines($qf) : undef;
    require AAPP::Runner::Plan::Queue;
    my ( $seeded, $msg ) = _helper( sub { return AAPP::Runner::Plan::Queue::seed() } );
    if ( $seeded != RETURN_OK ) {
        return ( RETURN_FAIL, $msg );
    }
    return ( RETURN_OK, sub { return $had ? AAPP::Plan::write_lines( $qf, $old ) : unlink($qf) } );
}

# Usage     : archived($c)   # aapp amend archived <pid> file <path> [ file <path> ]... "<reason>"
# Purpose   : Records a correction to an archived plan, requested: its C line in the plan's own
#             '### Amendments' and its pointer in the plans queue's '## 🔧 Corrections', in one commit.
# Returns   : The result; nothing changed on a refusal.
sub archived
{
    my ($c) = @_;
    my ( $ok, $reason ) = _one_line( $c->{texts}[0], 'reason' );
    return _fail($reason) if $ok != RETURN_OK;
    my @files = @{ $c->{keywords}{file} };
    my %seen;
    foreach my $f (@files) {
        if ( $f =~ /^\s*$/ || index( $f, '`' ) >= 0 || index( $f, ', ' ) >= 0 ) {
            return _fail("'$f' is no path a correction line can hold.");
        }
        if ( $seen{$f}++ ) {
            return _fail("`$f` is named twice.");
        }
    }
    my ( $requester, $msg ) = _requester();
    return _fail($msg) if !defined $requester;
    my $k = AAPP::Plan::ledger_next( $c->{lf}, 'C' );
    my ( $max, $bad ) = _helper( sub { my ( $rc, $v ) = AAPP::Config::get_int( 'aapp.changelogMaxLen', DEFAULT_CHANGELOG_MAX_LEN, 1 ); return $rc == RETURN_OK ? $v : undef } );
    return _fail($bad) if !defined $max;
    my $bullet = AAPP::Plan::correction_bullet( $reason, $k, $c->{id} );
    if ( length($bullet) > $max ) {
        return _fail( "C${k}'s changelog line would be " . length($bullet) . " characters; the limit is $max (aapp.changelogMaxLen). Shorten the reason." );
    }
    my $restore;
    ( $ok, $restore ) = _queue_keep();
    return _fail($restore) if $ok != RETURN_OK;
    my $line = AAPP::Doc::Plan::correction_render( { n => $k, date => AAPP::Plan::today(), requester => $requester, files => \@files, reason => $reason, state => 'requested' } );
    if ( AAPP::Plan::ledger_append( $c->{lf}, 'amends', $line ) != RETURN_OK ) {
        $restore->();
        return _fail("Could not write $c->{rel}.");
    }
    if ( AAPP::Plan::correction_set( AAPP::Plan::corrections(), { plan_id => $c->{id}, correction => $k, by => $requester } ) != RETURN_OK ) {
        _restore( AAPP::State::plans_root(), $c->{rel} );
        $restore->();
        return _fail("Could not write $AAPP::Plan::QUEUE_FILE.");
    }
    my ( $sha, $why ) = _commit( $c, "amend(archived): $c->{id} C$k", { record => 'correction', record_id => "C$k", by => $requester, reason => $reason, file => join( ', ', @files ) },
        $AAPP::Plan::QUEUE_FILE );
    if ( !defined $sha ) {
        $restore->();
        return _fail($why);
    }
    return _done( "📝 [Amend] C$k recorded in $c->{id} ($sha), waiting for approval: aapp amend approve $c->{id} $k", {},
        'Do not change ' . join( ', ', @files ) . " yet; approval opens the correction's mini plan. Check: aapp amend status $c->{id}" );
}

# Usage     : my ($rc, $correction) = _one_correction($c)
# Purpose   : The one correction an action's <n> names on an archived plan: '1', 'C1' or 'c1'.
# Returns   : (RETURN_OK, the correction, as AAPP::State::amend_corrections), or (RETURN_FAIL, $message).
sub _one_correction
{
    my ($c) = @_;
    my $given = $c->{parsed}{targets}[1];
    my @given = ref($given) eq 'ARRAY' ? @{$given} : ($given);
    my @n     = @given == 1 ? AAPP::Doc::Plan::ledger_number( $given[0], 'C' ) : ();
    if ( @n != 1 ) {
        return ( RETURN_FAIL, "'@given' names no correction of $c->{id}; $c->{action} takes one: 1, C1 or c1$SEE" );
    }
    my ($cl) = grep { $_->{n} == $n[0] } AAPP::State::amend_corrections( $c->{lf} );
    if ( !defined $cl ) {
        return ( RETURN_FAIL, "$c->{id} has no correction C$n[0]." );
    }
    return ( RETURN_OK, $cl );
}

# Usage     : my $rc = _correction_state($c, $correction, 'approved')
# Purpose   : Rewrites a C line's state in the archived plan, its other fields as they are.
# Returns   : RETURN_OK, or RETURN_FAIL.
sub _correction_state
{
    my ( $c, $cl, $state ) = @_;
    return _set_line( $c->{lf}, $cl->{line}, AAPP::Doc::Plan::correction_render( { %{$cl}, state => $state } ) );
}

# Usage     : correction_approve($c)   # aapp amend approve <pid> <n>, <pid> archived
# Purpose   : Approves a requested correction through the governance gate, and opens its amendment mini
#             plan cut from the development branch, the correction's paths its Target Files, in one commit.
# Returns   : The result; nothing changed on a refusal.
sub correction_approve
{
    my ($c) = @_;
    if ( $c->{tokens}{'land-now'} ) {
        return _fail("A correction always lands at once on the development branch; 'land-now' is for requests$SEE");
    }
    my ( $ok, $cl ) = _one_correction($c);
    return _fail($cl) if $ok != RETURN_OK;
    my $k = $cl->{n};
    if ( $cl->{state} ne 'requested' ) {
        return _fail("C$k is not requested ($cl->{state}).");
    }
    my ( $passed, $why ) = _verify( $c, $k, 'correction', '', "C$k" );
    return _fail($why) if $passed != RETURN_OK;
    my $dev = AAPP::State::dev_branch();
    if ( !defined $dev ) {
        return _fail('No development branch to cut the correction from (aapp.devBranch).');
    }
    if ( _correction_state( $c, $cl, 'approved' ) != RETURN_OK ) {
        return _fail("Could not write $c->{rel}.");
    }
    my $m    = AAPP::MiniPlan::amendment( $c->{id}, "C$k" );
    my @head = (
        "# 🧩 Amendment $m->{label}: $cl->{reason}",
        AAPP::Doc::Plan::field_render( 'Plan ID',   $m->{binding} ),
        AAPP::Doc::Plan::field_render( 'Amendment', "C$k of $c->{id} (by $cl->{requester})" ),
    );
    my $note = "Temporary mini plan (P-208): deleted when C$k lands on $dev; $c->{id}'s C$k line is the record.";
    my ( $wt, $msg ) = _helper( sub { return AAPP::MiniPlan::open_plan( AAPP::State::plans_root(), $m, $dev, 'Amendment', \@head, $note, map {"$_\tC$k"} @{ $cl->{files} } ) } );
    if ( !defined $wt ) {
        _rollback($c);
        return _fail($msg);
    }
    my $approver = AAPP::Issue::issue_author();
    my $sha;
    ( $sha, $why ) = _commit( $c, "amend(approve): $c->{id} C$k", { record => 'correction', record_id => "C$k", by => $approver, reason => '', file => join( ', ', @{ $cl->{files} } ) }, $m->{file_rel} );
    if ( !defined $sha ) {
        _rollback( $c, $m->{file_rel} );
        return _fail($why);
    }
    return _done("📝 [Amend] C$k approved ($sha): make it in $m->{wt_rel} ($m->{branch} from $dev), in one commit: aapp commit \"<msg>\" amendment $k");
}

# Usage     : my ($sha, $message) = _correction_close($c, $correction, 'refuse' | 'withdraw', $state, $by, $reason)
# Purpose   : Closes a correction: its C line's state, its queue line gone and its open mini plan
#             (worktree, branch, file) dropped, in one commit; the queue put back when nothing commits.
# Returns   : (the short sha, ''), or (undef, $message).
sub _correction_close
{
    my ( $c, $cl, $action, $state, $by, $reason ) = @_;
    my $k     = $cl->{n};
    my $plans = AAPP::State::plans_root();
    my ( $ok, $restore ) = _queue_keep();
    return ( undef, $restore ) if $ok != RETURN_OK;
    if ( _correction_state( $c, $cl, $state ) != RETURN_OK ) {
        return ( undef, "Could not write $c->{rel}." );
    }
    if ( AAPP::Plan::correction_set( grep { !( $_->{plan_id} eq $c->{id} && $_->{correction} == $k ) } AAPP::Plan::corrections() ) != RETURN_OK ) {
        _restore( $plans, $c->{rel} );
        $restore->();
        return ( undef, "Could not write $AAPP::Plan::QUEUE_FILE." );
    }
    my $m  = AAPP::MiniPlan::amendment( $c->{id}, "C$k" );
    my $mp = "$plans/$m->{file_rel}";
    my @extra = ($AAPP::Plan::QUEUE_FILE);
    if ( -f $mp ) {
        my ( $wt_rel, $br ) = AAPP::State::plan_worktree($mp);
        AAPP::MiniPlan::drop_worktree( AAPP::Paths::abs_path( $wt_rel, AAPP::Paths::resolve()->{primary_root} ), $br ) if defined $wt_rel;
        AAPP::Plan::plan_remove($mp);
        push @extra, $m->{file_rel};
    }
    my ( $sha, $why ) = _commit( $c, "amend($action): $c->{id} C$k", { record => 'correction', record_id => "C$k", by => $by, reason => $reason, file => join( ', ', @{ $cl->{files} } ) }, @extra );
    if ( !defined $sha ) {
        $restore->();
        $why .= "\n   C${k}'s mini plan is removed; 'aapp amend $action $c->{id} $k \"<reason>\"' again closes it." if @extra > 1;
        return ( undef, $why );
    }
    return ( $sha, '' );
}

# Usage     : correction_refuse($c)   # aapp amend refuse <pid> <n> "<reason>", <pid> archived
# Purpose   : Refuses a requested correction with its reason: 'refused · <reason>', its queue line gone.
# Returns   : The result.
sub correction_refuse
{
    my ($c) = @_;
    my ( $ok, $cl ) = _one_correction($c);
    return _fail($cl) if $ok != RETURN_OK;
    if ( $cl->{state} ne 'requested' ) {
        return _fail("C$cl->{n} is not requested ($cl->{state}).");
    }
    my $reason;
    ( $ok, $reason ) = _one_line( $c->{texts}[0], 'reason' );
    return _fail($reason) if $ok != RETURN_OK;
    my ( $sha, $why ) = _correction_close( $c, $cl, 'refuse', "refused · $reason", AAPP::Issue::issue_author(), $reason );
    return _fail($why) if !defined $sha;
    return _done("📝 [Amend] C$cl->{n} refused ($sha): $reason");
}

# Usage     : correction_withdraw($c)   # aapp amend withdraw <pid> <n> "<reason>", <pid> archived
# Purpose   : Withdraws a correction not yet landed: 'withdrawn · <reason>', its queue line and mini plan
#             gone. A requester in development withdraws it from its own checkout; an ad hoc one, or one
#             whose requester left development, through the governance gate.
# Returns   : The result; nothing changed on a refusal.
sub correction_withdraw
{
    my ($c) = @_;
    my ( $ok, $cl ) = _one_correction($c);
    return _fail($cl) if $ok != RETURN_OK;
    my $k = $cl->{n};
    if ( $cl->{state} !~ /^(?:requested|approved|committed)\z/ ) {
        return _fail("C$k is $cl->{state}; only a correction not yet landed is withdrawn.");
    }
    my $reason;
    ( $ok, $reason ) = _one_line( $c->{texts}[0], 'reason' );
    return _fail($reason) if $ok != RETURN_OK;
    my $rf = $cl->{requester} =~ /^P-[0-9]+\z/ ? AAPP::Plan::member_file( $cl->{requester} ) : undef;
    if ( defined $rf && ( AAPP::Config::plan_status_slug($rf) // '' ) eq 'in-development' ) {
        if ( AAPP::Plan::buffer_value( AAPP::State::active_buffer_file() ) ne $cl->{requester} ) {
            return _fail("C$k is $cl->{requester}'s correction; $cl->{requester} withdraws it from its own checkout.");
        }
    } else {
        my ( $passed, $why ) = _verify( $c, $k, 'withdraw', '', "C$k" );
        return _fail($why) if $passed != RETURN_OK;
    }
    my ( $sha, $why ) = _correction_close( $c, $cl, 'withdraw', "withdrawn · $reason", $cl->{requester}, $reason );
    return _fail($why) if !defined $sha;
    my ( undef, undef, $freed ) = AAPP::Util::call_with_message( sub { return AAPP::Plan::freed_notice( @{ $cl->{files} } ) } );
    return _done( "📝 [Amend] C$k withdrawn ($sha): $reason", {}, @{ $freed // [] } );
}

# Usage     : correction_status($c)   # aapp amend status <pid> [ json ], <pid> archived
# Purpose   : An archived plan's corrections: each C line's number, date, requester, paths, reason and state.
# Returns   : The result; its data { id, corrections } is the JSON document.
sub correction_status
{
    my ($c) = @_;
    my @cs = AAPP::State::amend_corrections( $c->{lf} );
    my @cj = map {
        my $cl = $_;
        _ordered( n => $cl->{n} + 0, ( map { $_ => $cl->{$_} } qw(date requester) ), files => [ @{ $cl->{files} } ], reason => $cl->{reason}, state => $cl->{state} )
    } @cs;
    my $data = _ordered( id => $c->{id}, corrections => \@cj );
    if ($AAPP::Runner::global_json) {
        return _done( '', $data );
    }
    my @lines = ( "🧩 Corrections of $c->{id}", '--------------------------------------------------' );
    push @lines, '  none' if !@cs;
    push @lines, map { "  C$_->{n} $_->{date} · $_->{requester} · " . join( ', ', map {"`$_`"} @{ $_->{files} } ) . " · $_->{reason} — $_->{state}" } @cs;
    AAPP::Plan::say_line(@lines);
    return _done( '', $data );
}

# ------------------------------------------------------------------------------
# Decisions and status
# ------------------------------------------------------------------------------

# Usage     : decision($c)   # aapp amend decision <pid> <n> "<reason>"  |  <pid> heading "<heading>" "<reason>"
# Purpose   : Applies an approved heading request: the group plan's edit to that heading, written first,
#             commits with its D-line, R<n> applied and base lines stamped; the design lock checks that
#             only the section named changed. From a checkout bound to a plan of the group.
# Returns   : The result; the group plan keeps the edit on a refusal.
sub decision
{
    my ($c) = @_;
    my $given   = $c->{parsed}{targets}[1];
    my $heading = $c->{keywords}{heading};
    if ( defined $given == defined $heading ) {
        return _fail( q{A decision names an approved request (<n>) or, without approval, a heading ('heading "<heading>"')} . $SEE );
    }
    if ( !$c->{in_group} ) {
        return _fail("$c->{id} is in no group; a decision corrects a group plan's section.");
    }
    my ( $ok, $reason ) = _one_line( $c->{texts}[0], 'reason' );
    return _fail($reason) if $ok != RETURN_OK;
    my ( $read, $required ) = approval_required();
    return _fail($required) if $read != RETURN_OK;
    my $r;
    if ( defined $given ) {
        ( $ok, $r ) = _one_request($c);
        return _fail($r) if $ok != RETURN_OK;
        if ( $r->{heading} eq '' ) {
            return _fail("R$r->{n} names no heading of the group plan.");
        }
        if ( $r->{state} !~ /^approved\b/ ) {
            return _fail("R$r->{n} is not approved ($r->{state}).");
        }
    } elsif ($required) {
        return _fail("Approval is required: request it ('aapp amend request $c->{id} heading \"<heading>\" \"<reason>\"'), approve it, then 'aapp amend decision $c->{ledger} <n> \"<reason>\"'.");
    } else {
        ( $ok, $heading ) = _one_line( $heading, 'heading' );
        return _fail($heading) if $ok != RETURN_OK;
        $r = { heading => $heading, requester => '', n => '' };
    }
    my $n = $r->{n};
    my ( $own, $msg ) = _helper( sub { return AAPP::Plan::owner_check( $c->{lf}, $c->{ledger} ) } );
    return _fail($msg) if $own != RETURN_OK;
    my $plans = AAPP::State::plans_root();
    my ( undef, $changed ) = AAPP::Git::Index::has_changes( { dir => $plans, paths => [ $c->{rel} ] } );
    if ( !$changed ) {
        my $closed = $n ne '' ? " If an earlier decision already made this change, $r->{requester} closes R$n: aapp amend withdraw $r->{requester} $n \"<reason>\"." : '';
        return _fail("Write the corrected section into $c->{rel} first; it has no changes.$closed");
    }
    my ( $passed, $why ) = _verify( $c, $n, 'decision', $r->{heading} );
    return _fail($why) if $passed != RETURN_OK;
    my $edited = AAPP::Plan::snapshot( $c->{lf} ) // return _fail("Could not read $c->{rel}.");
    my $k      = AAPP::Plan::ledger_next( $c->{lf}, 'D' );
    my $rn     = $n ne '' ? "R$n" : '';
    my $line   = AAPP::Doc::Plan::decision_render( { k => $k, date => AAPP::Plan::today(), heading => $r->{heading}, r => $n, reason => $reason } );
    my $wrote  = AAPP::Plan::ledger_append( $c->{lf}, 'decisions', $line ) == RETURN_OK;
    $wrote &&= AAPP::Plan::request_set_state( $c->{lf}, $n, 'applied' ) == RETURN_OK if $rn ne '';
    $wrote &&= AAPP::Plan::group_stamp( $c->{lf} ) == RETURN_OK;
    if ( !$wrote ) {
        AAPP::Plan::plan_rollback( $c->{lf}, $edited );
        return _fail("Could not write $c->{rel}.");
    }
    my ($committed) = AAPP::Util::call_with_message(
        sub { return AAPP::CommitEngine::plans_commit( "amend(decision): $c->{ledger} D$k" . ( $rn ne '' ? " ($rn)" : '' ), { approved => 1 }, $c->{rel} ) } );
    if ( $committed != RETURN_OK ) {
        my ($unstaged) = AAPP::Git::Index::unstage( [ $c->{rel} ], { dir => $plans } );
        AAPP::Logger::print_msg( 'WARN', "Could not unstage $c->{rel}: " . AAPP::Git::last_error() ) if $unstaged != RETURN_OK;
        AAPP::Plan::plan_rollback( $c->{lf}, $edited );
        my $expect = $r->{heading} =~ /Architecture & Codemap/i ? "each changed fenced section heading under '$r->{heading}'" : "the section named '$r->{heading}'";
        return _fail("Nothing committed; $c->{rel} keeps your edit. The lock accepts a change to $expect only.");
    }
    my $sha = report( $c, { record => 'decision', record_id => "D$k", answers => $rn, by => $c->{id}, reason => $reason } );
    return _done("📝 [Amend] D$k ($sha): group $c->{ledger}'s section '$r->{heading}' corrected; members re-read it at their next start or session start.");
}

# ------------------------------------------------------------------------------
# Requests return to their plans at a group's done
# ------------------------------------------------------------------------------

# Usage     : my ($rc, \@rels, \@notices) = return_requests($group_file, sub { my ($rel) = @_; ... })
# Purpose   : At a group's done, before its archive commit: each file request line leaves the group's
#             '### Scope Requests'. A landed one is already recorded in its requester; a refused,
#             withdrawn or unused one is appended, as it reads, to its requester's '### Amendments' (in
#             done/ or release/*/plans/, AAPP::Plan::archived_file). Heading requests, decisions and
#             'new member' lines stay. The code is called with each plans path before its first write.
# Returns   : (RETURN_OK, the plans paths written, notices), or (RETURN_FAIL, [], [$message]).
sub return_requests
{
    my ( $gf, $before_write ) = @_;
    my $plans = AAPP::State::plans_root();
    my $gid   = AAPP::Plan::id_of($gf);
    my ( %rels, @notices, @moves );
    foreach my $r ( grep { $_->{path} ne '' } AAPP::State::amend_requests($gf) ) {
        my $landed = $r->{state} =~ /^closed · landed\b/ ? 1 : 0;
        if ( !$landed && $r->{state} !~ /^(?:closed · |refused: )/ ) {
            return ( RETURN_FAIL, [], ["R$r->{n} of $gid is still open ($r->{state}); a group's requests return to their plans once closed."] );
        }
        my $rf = $landed ? undef : AAPP::Plan::member_file( $r->{requester} ) // AAPP::Plan::archived_file( $r->{requester} );
        if ( !$landed && !defined $rf ) {
            push @notices, "R$r->{n} stays on $gid: its requester $r->{requester} is in neither current/, done/ nor release/*/plans/.";
            next;
        }
        push @moves, [ $r, $rf ];
    }
    my $group_rel = File::Spec->abs2rel( $gf, $plans );
    foreach my $move (@moves) {
        my ( $r, $rf ) = @{$move};
        if ( defined $rf ) {
            my $rel = File::Spec->abs2rel( $rf, $plans );
            $before_write->($rel) if !$rels{$rel};
            if ( AAPP::Plan::ledger_append( $rf, 'amends', AAPP::Doc::Plan::request_render($r) ) != RETURN_OK ) {
                return ( RETURN_FAIL, [], ["R$r->{n} could not be written to $rel."] );
            }
            $rels{$rel} = 1;
        }
        $before_write->($group_rel) if !$rels{$group_rel};
        $rels{$group_rel} = 1;
        my $gone = 0;
        if ( AAPP::Plan::plan_edit( $gf, sub { return $gone = $_[0]->remove_line( $r->{line} ) ? 1 : 0 } ) != RETURN_OK || !$gone ) {
            return ( RETURN_FAIL, [], ["R$r->{n} could not be taken off $group_rel."] );
        }
    }
    AAPP::State::forget($gf);
    push @notices, scalar(@moves) . " file request(s) of $gid returned to their plans." if @moves;
    return ( RETURN_OK, [ sort keys %rels ], \@notices );
}

# Usage     : my $hash = _ordered(key => value, ...)
# Purpose   : A hash whose JSON keeps the keys in the order given.
# Returns   : The hash ref.
sub _ordered
{
    my (@pairs) = @_;
    my $hash = {};
    while (@pairs) {
        my ( $key, $value ) = splice( @pairs, 0, 2 );
        AAPP::JSON::set_key( $hash, $key, $value );
    }
    return $hash;
}

# Usage     : status($c)   # aapp amend status <pid> [ json ]
# Purpose   : The plan's ledger: every request (requester, target, reason, state, and who a pending file
#             request waits for) and, for a group's, every decision. Any plan, in any status.
# Returns   : The result; its data { id, requests, decisions } is the JSON document.
sub status
{
    my ($c) = @_;
    my @reqs = AAPP::State::amend_requests( $c->{lf} );
    my @decs = AAPP::State::amend_decisions( $c->{lf} );
    my @rj   = map {
        my $r = $_;
        _ordered( ( map { $_ => $r->{$_} } qw(date requester path heading summary state) ),
            n => $r->{n} + 0, land_now => $r->{land_now} ? $AAPP::JSON::true : $AAPP::JSON::false,
            waits_for => [ $r->{state} eq 'pending' ? AAPP::State::request_holders($r) : () ] )
    } @reqs;
    my @dj = map { my $d = $_; _ordered( k => $d->{k} + 0, map { $_ => $d->{$_} } qw(date heading r reason) ) } @decs;
    my $data = _ordered( id => $c->{ledger}, requests => \@rj, decisions => \@dj );
    if ($AAPP::Runner::global_json) {
        return _done( '', $data );
    }
    my @lines = ( "🧩 Amendments of $c->{ledger}", '--------------------------------------------------', 'Requests:' );
    push @lines, '  none' if !@reqs;
    foreach my $r (@reqs) {
        my $target = $r->{path} ne '' ? "`$r->{path}`" : "§ $r->{heading}";
        my @held   = $r->{state} eq 'pending' ? AAPP::State::request_holders($r) : ();
        push @lines, "  R$r->{n} $r->{date} · $r->{requester} · $target · $r->{summary}" . ( $r->{land_now} ? ' · land now' : '' ) . " — $r->{state}"
            . ( @held ? ' (waits for ' . join( ', ', @held ) . ')' : '' );
    }
    if ( $c->{in_group} ) {
        push @lines, 'Decisions:';
        push @lines, '  none' if !@decs;
        push @lines, map { "  D$_->{k} $_->{date} · § $_->{heading} · " . ( $_->{r} ne '' ? "R$_->{r} · " : '' ) . $_->{reason} } @decs;
    }
    AAPP::Plan::say_line(@lines);
    return _done( '', $data );
}

1;
