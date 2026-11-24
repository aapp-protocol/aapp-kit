package AAPP::Runner::Plan::Amend;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_AMENDMENT_APPROVAL);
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
use AAPP::State        ();
use AAPP::Git          ();
use AAPP::Git::Index   ();

our $USAGE = join( "\n   ",
    'Usage: aapp plan amend <plan-id> deviation "<why>" [file <path>]',
    'aapp plan amend <plan-id> request "<why>" file <path> [land now]   (a plan in no group)',
    'aapp plan amend <plan-id> approve <n|a..b|all>… [land now]  |  refuse <n> "<reason>"  |  status [json]',
    'aapp plan amend <plan-id> withdraw <n> "<why>"',
    'aapp plan amend group <group-id> request "<why>" file <path> [for <owner-id>] [land now]',
    'aapp plan amend group <group-id> request "<why>" heading "<heading>"',
    'aapp plan amend group <group-id> approve <n|a..b|all>… [land now]  |  refuse <n> "<reason>"',
    'aapp plan amend group <group-id> withdraw <n> "<why>"',
    'aapp plan amend group <group-id> decision <n> "<reason>"  |  status [json]' );

# The words of each scope.
our %WORDS = (
    plan  => { map { $_ => 1 } qw(deviation request approve refuse withdraw status) },
    group => { map { $_ => 1 } qw(request approve refuse withdraw decision status) },
);

# The lock that keeps a ledger's numbering and its commit together.
our $LOCK_PREFIX = 'amend';

# aapp.amendmentApprovalRequired: 'false' approves a free file request when it is made.
our $APPROVAL_KEY = 'aapp.amendmentApprovalRequired';

# Usage     : my $required = approval_required()
# Purpose   : Whether a file request waits for an approval (aapp.amendmentApprovalRequired).
# Returns   : 1 or 0; undef after an [ ERROR ] line for a value other than true or false.
sub approval_required
{
    my $v = AAPP::Config::get($APPROVAL_KEY) // DEFAULT_AMENDMENT_APPROVAL;
    if ( $v ne 'true' && $v ne 'false' ) {
        _refuse("$APPROVAL_KEY is '$v'; use true or false.");
        return;
    }
    return $v eq 'true' ? 1 : 0;
}

# Usage     : AAPP::Runner::Plan::Amend->run(['group'], $id, $word, @args)
# Purpose   : 'aapp plan amend': a plan's deviations and, for a plan in no group, its file requests;
#             with 'group', a group's file and heading requests and its decisions. Each change is one
#             plans commit; every refusal comes before any change.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub run
{
    my ( $class, @args ) = @_;
    my $scope = @args && $args[0] eq 'group' ? 'group' : 'plan';
    shift(@args) if $scope eq 'group';
    my ( $id, $word, @rest ) = @args;
    if ( !defined $word || !$WORDS{$scope}{$word} ) {
        my $what = defined $word ? "'$word' is not a word of the $scope scope." : 'A plan and a word are needed.';
        return _refuse("$what\n   $USAGE");
    }
    my $pf = AAPP::Plan::plan_file( $id, 'amend' ) // return RETURN_FAIL;
    my $c  = { scope => $scope, pf => $pf, id => AAPP::Plan::id_of($pf), word => $word };
    my $is_group = AAPP::State::is_group_plan($pf);
    if ( $scope eq 'group' && !$is_group ) {
        return _refuse("$c->{id} is not a group plan; a plan's own amendments are 'aapp plan amend $c->{id} …'.");
    }
    if ( $scope eq 'plan' && $is_group ) {
        return _refuse("$c->{id} is a group plan: 'aapp plan amend group $c->{id} $word …'.");
    }
    my $group = AAPP::State::plan_field( $pf, 'Group' ) // '';
    if ( $scope eq 'plan' && $word ne 'deviation' && $group ne '' ) {
        return _refuse("$c->{id} is a member of group $group; it requests at group scope: 'aapp plan amend group $group $word …'.");
    }
    if ( $word ne 'status' && ( AAPP::Config::plan_status_slug($pf) // '' ) ne 'in-development' ) {
        return _refuse("$c->{id} is not ⚡ In Development; amendments are made while it is.");
    }
    $c->{lf}  = $pf;
    $c->{rel} = 'current/' . File::Basename::basename($pf);
    my %run = ( deviation => \&deviation, request => \&request, approve => \&approve, refuse => \&refuse, withdraw => \&withdraw, decision => \&decision, status => \&status );
    if ( $word eq 'status' ) {
        return status( $c, @rest );
    }
    if ( $word ne 'decision' && AAPP::Plan::refuse_uncommitted( $pf, 'Amend' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( AAPP::Paths::lock_acquire( "$LOCK_PREFIX/" . File::Basename::basename( $pf, '.md' ), undef, "$c->{id}'s amendments" ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $rc = $run{$word}->( $c, @rest );
    AAPP::Paths::lock_release( "$LOCK_PREFIX/" . File::Basename::basename( $pf, '.md' ) );
    return $rc;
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

# Usage     : return _refuse($text)
# Purpose   : An [ ERROR ] line naming the verb.
# Returns   : RETURN_FAIL.
sub _refuse
{
    my ($text) = @_;
    AAPP::Logger::print_msg( 'ERROR', "[Amend] $text" );
    return RETURN_FAIL;
}

# Usage     : my $text = _one_line($value, 'why')
# Purpose   : A required single-line text argument.
# Returns   : The text, or undef after an [ ERROR ] line.
sub _one_line
{
    my ( $value, $what ) = @_;
    if ( !defined $value || $value =~ /^\s*$/ ) {
        _refuse("The \"<$what>\" is required.\n   $USAGE");
        return;
    }
    if ( $value =~ /[\n\r]/ || $value =~ / — / ) {
        _refuse("The $what must be a single line without ' — '.");
        return;
    }
    return $value =~ s/^\s+|\s+$//gr;
}

# Usage     : my ($sha) = _commit($c, $subject, \%event, @extra_paths)
# Purpose   : The plans commit of one amend action, then the post-amend hook and the plan.amend event.
# Returns   : The short sha, or undef after an [ ERROR ] line (the ledger restored from HEAD).
sub _commit
{
    my ( $c, $subject, $ev, @extra ) = @_;
    my $plans = AAPP::State::plans_root();
    my @paths = ( $c->{rel}, @extra );
    if ( AAPP::CommitEngine::plans_commit( $subject, @paths ) != RETURN_OK ) {
        _restore( $plans, $c->{rel} );
        AAPP::State::forget( $c->{lf} );
        _refuse("Nothing committed; $c->{rel} is as it was.");
        return;
    }
    return _report( $c, $ev );
}

# Usage     : my $sha = _report($c, \%event)
# Purpose   : After an amend commit: the post-amend hook and the plan.amend event (scope, subaction,
#             target_id, r_num, owner, why, file).
# Returns   : The plans commit's short sha.
sub _report
{
    my ( $c, $ev ) = @_;
    my $sha = AAPP::Plan::short_sha( 'HEAD', AAPP::State::plans_root() ) // '';
    my %f = ( scope => $c->{scope}, subaction => $c->{word}, target_id => $c->{id}, r_num => '', owner => '', why => '', file => '', %{$ev} );
    my $data = AAPP::Plan::hook_data( command => '"plan"', event => '"amend"', ( map { $_ => AAPP::JSON::json_str( $f{$_} ) } qw(scope subaction target_id r_num owner why file) ),
        commit => AAPP::JSON::json_str($sha) );
    if ( AAPP::Plan::hook( 'post-amend', $data ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'WARN', '[Amend] A post-amend hook failed; the change stands.' );
    }
    AAPP::Logger::log_event( 'plan', 'amend', \%f );
    return $sha;
}

# Usage     : my $why = _verify($c, $n, $token, $heading)
# Purpose   : P-131's governance gate for an amendment (verify_amendment): with aapp.governanceHandler set
#             the handler decides; without one the approval recorded in the ledger stands.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub _verify
{
    my ( $c, $n, $token, $heading ) = @_;
    if ( AAPP::Governance::check_gate( 'verify_amendment', $c->{id}, $c->{pf}, decision_num => $n, token => $token, heading => $heading ) == RETURN_OK ) {
        return RETURN_OK;
    }
    return _refuse( "The governance handler (aapp.governanceHandler) refused $c->{word}" . ( $n ? " R$n" : '' ) . '; nothing changed.' );
}

# ------------------------------------------------------------------------------
# Plan scope: deviations
# ------------------------------------------------------------------------------

# Usage     : deviation($c, "<why>", [file => $path])
# Purpose   : Logs when and why the plan departs from its §2, under its '### Amendments'; a file named
#             must be one of its Target Files. Under 'strict' governance it passes verify_amendment.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub deviation
{
    my ( $c, $why, @rest ) = @_;
    $why = _one_line( $why, 'why' ) // return RETURN_FAIL;
    my $path = '';
    if (@rest) {
        if ( $rest[0] ne 'file' || !defined $rest[1] || $rest[1] eq '' || @rest > 2 ) {
            return _refuse("After the why only 'file <path>' may follow.\n   $USAGE");
        }
        $path = $rest[1];
        if ( !grep { $_ eq $path } AAPP::State::plan_target_paths( $c->{pf} ) ) {
            return _refuse("`$path` is not one of $c->{id}'s Target Files; a deviation names its own files only.");
        }
    }
    if ( AAPP::Plan::owner_check( $c->{pf}, $c->{id} ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( AAPP::Governance::governance_mode() eq 'strict' && _verify( $c, 0, 'deviation', '' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $k = AAPP::Plan::ledger_next( $c->{lf}, 'DEV' );
    my $line = AAPP::Doc::Plan::deviation_render( { n => $k, date => AAPP::Plan::today(), path => $path, why => $why } );
    if ( AAPP::Plan::ledger_append( $c->{lf}, 'amends', $line ) != RETURN_OK ) {
        return _refuse("Could not write $c->{rel}.");
    }
    my $sha = _commit( $c, "plan(amend): $c->{id} deviation DEV-$k", { why => $why, file => $path } ) // return RETURN_FAIL;
    AAPP::Logger::print_msg( 'NOTICE', "📝 [Amend] DEV-$k logged in $c->{id} ($sha)." );
    return RETURN_OK;
}

# ------------------------------------------------------------------------------
# Requests (group scope, or a plan in no group)
# ------------------------------------------------------------------------------

# Usage     : my ($id, $file) = _requester($c, $is_heading)
# Purpose   : Who asks: at group scope the plan this checkout is bound to (a member, or the group
#             itself for a heading request); at plan scope the plan itself, from its own checkout.
# Returns   : (id, plan file), or () after an [ ERROR ] line.
sub _requester
{
    my ( $c, $is_heading ) = @_;
    if ( $c->{scope} eq 'plan' ) {
        return AAPP::Plan::owner_check( $c->{pf}, $c->{id} ) == RETURN_OK ? ( $c->{id}, $c->{pf} ) : ();
    }
    my $bound = AAPP::Plan::buffer_value( AAPP::State::active_buffer_file() );
    return ( $c->{id}, $c->{pf} ) if $is_heading && $bound eq $c->{id};
    if ( $bound eq '' || $bound eq $c->{id} || !grep { $_ eq $bound } AAPP::State::group_members( $c->{pf} ) ) {
        _refuse( "A request comes from the checkout of a member of group $c->{id}, for itself; this checkout is bound to " . ( $bound ne '' ? $bound : 'no plan' ) . '.' );
        return ();
    }
    return ( $bound, AAPP::Plan::member_file($bound) );
}

# Usage     : my $owner = _owner($c, $requester, $path, $for)
# Purpose   : Whose change a file request is (§2.2.1): the one plan of the group that declares the file;
#             with several, the one 'for' names; with none, the requester or the plan 'for' names.
#             A plan outside the group in development that declares it refuses the request.
# Returns   : The owner's id, or undef after an [ ERROR ] line.
sub _owner
{
    my ( $c, $requester, $path, $for ) = @_;
    if ( $c->{scope} eq 'plan' ) {
        return $c->{id};
    }
    my @members = AAPP::State::group_members( $c->{pf} );
    my %in = map { $_ => 1 } $c->{id}, @members;
    my ($outside) = grep { $_->{via} eq 'target' && !$in{ $_->{plan} } && !AAPP::MiniPlan::is_mini( $_->{plan} ) } AAPP::State::claims_for_path($path);
    if ( defined $outside ) {
        _refuse("`$path` is a Target File of $outside->{plan}, outside group $c->{id}; it cannot be requested here.");
        return;
    }
    my @declare;
    foreach my $m (@members) {
        my $mf = AAPP::Plan::member_file($m) // AAPP::Plan::member_file( $m, 'done' );
        push @declare, $m if defined $mf && grep { $_ eq $path } AAPP::State::plan_target_paths($mf);
    }
    if ( defined $for ) {
        $for = 'P-' . ( $for =~ s/^[pP]-?//r );
        if ( !$in{$for} ) {
            _refuse("$for is not a plan of group $c->{id}; the owner is the group plan or one of its members.");
            return;
        }
        if ( @declare == 1 && $declare[0] ne $for ) {
            _refuse("`$path` is declared by $declare[0]; 'for $for' contradicts it.");
            return;
        }
        if ( @declare > 1 && !grep { $_ eq $for } @declare ) {
            _refuse( "`$path` is declared by " . join( ', ', @declare ) . "; 'for' names one of them." );
            return;
        }
        return $for;
    }
    if ( @declare > 1 ) {
        _refuse( "`$path` is declared by " . join( ', ', @declare ) . "; name the owner with 'for <plan-id>'." );
        return;
    }
    return @declare ? $declare[0] : $requester;
}

# Usage     : request($c, "<why>", file => $path, [for => $id], [land now])  /  request($c, "<why>", heading => "<h>")
# Purpose   : Records a request, pending, under the ledger: a file outside the requester's Target Files,
#             or (group scope) a heading of the group plan to correct. A held file is recorded too; it
#             waits for its holder, shown when read.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub request
{
    my ( $c, $why, @rest ) = @_;
    $why = _one_line( $why, 'why' ) // return RETURN_FAIL;
    my %o;
    while (@rest) {
        my $t = shift(@rest);
        if ( $t eq 'land' && @rest && $rest[0] eq 'now' ) {
            shift(@rest);
            $o{land} = 1;
        } elsif ( ( $t eq 'file' || $t eq 'for' || ( $t eq 'heading' && $c->{scope} eq 'group' ) ) && @rest && $rest[0] ne '' ) {
            $o{$t} = shift(@rest);
        } else {
            return _refuse("Unknown token '$t'.\n   $USAGE");
        }
    }
    if ( defined $o{file} == defined $o{heading} ) {
        return _refuse("A request names a file ('file <path>')" . ( $c->{scope} eq 'group' ? " or a heading ('heading \"<heading>\"')" : '' ) . ".\n   $USAGE");
    }
    if ( defined $o{heading} && ( $o{land} || defined $o{for} ) ) {
        return _refuse("'for' and 'land now' go with a file request.");
    }
    if ( $c->{scope} eq 'plan' && defined $o{for} ) {
        return _refuse("'for' is a group word; a plan in no group owns its own requests.");
    }
    my ( $requester, $rf ) = _requester( $c, defined $o{heading} );
    if ( !defined $requester ) {
        return RETURN_FAIL;
    }
    my $required = approval_required() // return RETURN_FAIL;
    my ( $owner, $heading );
    if ( defined $o{file} ) {
        if ( defined $rf && grep { $_ eq $o{file} } AAPP::State::plan_target_paths($rf) ) {
            return _refuse("`$o{file}` is already one of $requester\'s Target Files.");
        }
        my ($covered) = defined $rf ? AAPP::State::oob_covered( $rf, $o{file} ) : ();
        if ( defined $covered ) {
            return _refuse("`$o{file}` is under $requester\'s Out of Bounds '$covered->[1]'; the write guard refuses it even when granted.");
        }
        my ($open) = grep { $_->{requester} eq $requester && $_->{path} eq $o{file} && $_->{state} =~ /^(?:pending|approved\b|committed)/ }
            AAPP::State::amend_requests( $c->{lf} );
        if ( defined $open ) {
            return _refuse( "R$open->{n} holds `$o{file}`; use it, or withdraw it first: aapp plan amend " . _scope_words($c) . " withdraw $open->{n} \"<why>\"." );
        }
        $owner = _owner( $c, $requester, $o{file}, $o{for} ) // return RETURN_FAIL;
    } else {
        $heading = _one_line( $o{heading}, 'heading' ) // return RETURN_FAIL;
    }
    my $n = AAPP::Plan::ledger_next( $c->{lf}, 'R' );
    my %r = ( n => $n, date => AAPP::Plan::today(), requester => $requester, path => $o{file} // '', heading => $heading // '', summary => $why, owner => $owner // $requester, land_now => defined $o{file} && $o{land} ? 1 : 0, state => 'pending' );
    my @held = AAPP::State::request_holders( AAPP::State::parse_request( AAPP::Doc::Plan::request_render( \%r ) ) );
    my $auto = defined $o{file} && !$required && !$o{land} && !@held;
    $r{state} = $auto ? 'approved (auto)' : 'pending';
    my $line = AAPP::Doc::Plan::request_render( \%r );
    if ( AAPP::Plan::ledger_append( $c->{lf}, $c->{scope} eq 'group' ? 'requests' : 'amends', $line ) != RETURN_OK ) {
        return _refuse("Could not write $c->{rel}.");
    }
    my $sha = _commit( $c, "plan(amend): $c->{id} request R$n from $requester", { r_num => "R$n", owner => $requester, why => $why, file => $o{file} // '' } ) // return RETURN_FAIL;
    if ($auto) {
        AAPP::Logger::print_msg( 'NOTICE', "📝 [Amend] R$n recorded in $c->{id} and approved ($sha): make it from your worktree in one commit, 'aapp commit \"<msg>\" amendment $n'." );
        return RETURN_OK;
    }
    AAPP::Logger::print_msg( 'NOTICE', "📝 [Amend] R$n recorded in $c->{id} ($sha), waiting for approval" . ( @held ? '; it waits for ' . join( ', ', @held ) . ', which holds the file' : '' ) . '.' );
    AAPP::Logger::print_msg( 'NOTICE', '   Do not implement ' . ( $o{file} // $o{heading} ) . " yet; continue with your own Target Files, or stop. Check: aapp plan amend "
        . _scope_words($c) . ' status' );
    return RETURN_OK;
}

# Usage     : my $words = _scope_words($c)
# Purpose   : The words after 'aapp plan amend' that name the ledger: 'group <id>' or '<id>'.
# Returns   : The text.
sub _scope_words
{
    my ($c) = @_;
    return $c->{scope} eq 'group' ? "group $c->{id}" : $c->{id};
}

# Usage     : my @r = _numbered($c, @tokens)
# Purpose   : The requests a list names: '73', 'R73', 'r73', '73..78', 'all' (every pending one).
# Returns   : List of request hash refs, or () after an [ ERROR ] line.
sub _numbered
{
    my ( $c, @tokens ) = @_;
    my %by = map { $_->{n} => $_ } AAPP::State::amend_requests( $c->{lf} );
    my ( @nums, %seen );
    foreach my $t (@tokens) {
        if ( $t eq 'all' ) {
            push @nums, grep { $by{$_}{state} eq 'pending' } sort { $a <=> $b } keys %by;
        } elsif ( $t =~ /^[rR]?([0-9]+)\.\.[rR]?([0-9]+)$/ && $1 <= $2 ) {
            push @nums, $1 .. $2;
        } elsif ( $t =~ /^[rR]?([0-9]+)$/ ) {
            push @nums, $1;
        } else {
            _refuse("'$t' names no request (73, R73, 73..78 or all).\n   $USAGE");
            return ();
        }
    }
    @nums = grep { !$seen{$_}++ } @nums;
    if ( !@nums ) {
        _refuse("No pending request in $c->{id}.");
        return ();
    }
    foreach my $n (@nums) {
        if ( !$by{$n} ) {
            _refuse("$c->{id} has no request R$n.");
            return ();
        }
        if ( $by{$n}{state} ne 'pending' ) {
            _refuse("R$n is not pending ($by{$n}{state}).");
            return ();
        }
    }
    return map { $by{$_} } @nums;
}

# Usage     : approve($c, <n|a..b|all>…, [land now])
# Purpose   : Approves pending requests in one plans commit, each checked first: its file held by no
#             other plan or request, and passed by the governance gate. 'land now' (file requests)
#             opens each one's amendment mini plan, cut from the parent branch; without it the request
#             lands with its requester's done.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line, nothing changed.
sub approve
{
    my ( $c, @tokens ) = @_;
    my $land = 0;
    if ( @tokens >= 2 && $tokens[-2] eq 'land' && $tokens[-1] eq 'now' ) {
        splice( @tokens, -2 );
        $land = 1;
    }
    my $required = approval_required() // return RETURN_FAIL;
    if ( !$required ) {
        return _refuse("$APPROVAL_KEY is false: a free file request is approved when it is made.");
    }
    my @reqs = _numbered( $c, @tokens ) or return RETURN_FAIL;
    my %asked;
    foreach my $r (@reqs) {
        if ( $land && $r->{path} eq '' ) {
            return _refuse("R$r->{n} is a heading request; 'land now' goes with file requests.");
        }
        my @held = AAPP::State::request_holders($r);
        if (@held) {
            return _refuse( "R$r->{n}: `$r->{path}` is held by " . join( ', ', @held ) . "; it can be approved once that is closed." );
        }
        if ( $r->{path} ne '' && $asked{ $r->{path} }++ ) {
            return _refuse("Two requests in this approval ask for `$r->{path}`; approve one of them.");
        }
        if ( _verify( $c, $r->{n}, $land ? 'land now' : 'with done', $r->{heading} ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
    }
    my $parent = '';
    if ($land) {
        $parent = _parent($c) // return RETURN_FAIL;
    }
    my $approver = AAPP::Issue::issue_author();
    my ( @extra, @opened, @told );
    foreach my $r (@reqs) {
        my $line = $r->{line};
        my $now  = $land && $r->{path} ne '';
        if ( !$now && $r->{land_now} ) {
            push @told, "R$r->{n} asked for 'land now'; approved without it, it lands with $r->{requester}'s done ('approve $r->{n} land now' sets it).";
        }
        my $body = $line =~ s/ — [^—]*$//r;
        $body =~ s/ · land now$//;
        $body .= ' · land now' if $now;
        if ( _set_line( $c->{lf}, $line, "$body — approved ($approver)" ) != RETURN_OK ) {
            _rollback( $c, @extra );
            return _refuse("Could not write $c->{rel}.");
        }
        if ($now) {
            my $wt = _open_land_now( $c, $r, $parent );
            if ( !defined $wt ) {
                _rollback( $c, @extra );
                return RETURN_FAIL;
            }
            push @extra, AAPP::MiniPlan::amendment( $c->{id}, $r->{n} )->{file_rel};
            push @opened, [ $r, $wt ];
        }
    }
    my $list = _ranges( map { $_->{n} } @reqs );
    my $sha = _commit( $c, "plan(amend): $c->{id} approve $list" . ( $land ? ' land now' : '' ), { r_num => $list, owner => $approver, why => $land ? 'land now' : 'with done' }, @extra );
    if ( !defined $sha ) {
        _rollback( $c, @extra );
        return RETURN_FAIL;
    }
    my %wt_of = map { $_->[0]{n} => $_->[1] } @opened;
    foreach my $r (@reqs) {
        if ( $r->{path} eq '' ) {
            AAPP::Logger::print_msg( 'NOTICE', "📝 [Amend] R$r->{n} approved; $c->{id}'s owner applies it ('aapp plan amend group $c->{id} decision $r->{n} \"<reason>\"')." );
        } elsif ( defined $wt_of{ $r->{n} } ) {
            my $m = AAPP::MiniPlan::amendment( $c->{id}, $r->{n} );
            AAPP::Logger::print_msg( 'NOTICE', "📝 [Amend] R$r->{n} approved to land now: $r->{requester} makes it in $m->{wt_rel} ($m->{branch} from $parent), in one commit: aapp commit \"<msg>\" amendment $r->{n}" );
        } else {
            my ( undef, undef, $rel ) = AAPP::Plan::worktree_abs( AAPP::Plan::member_file( $r->{requester} ) // '' );
            AAPP::Logger::print_msg( 'NOTICE', "📝 [Amend] R$r->{n} approved: $r->{requester} makes it" . ( defined $rel ? " in $rel" : '' ) . ", in one commit: aapp commit \"<msg>\" amendment $r->{n}" );
        }
    }
    AAPP::Logger::print_msg( 'NOTICE', "   $_" ) foreach @told;
    return RETURN_OK;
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

# Usage     : my $branch = _parent($c)
# Purpose   : The branch a 'land now' change lands on: the group's feature branch, or the parent named in
#             the plan's Base.
# Returns   : The branch, or undef after an [ ERROR ] line.
sub _parent
{
    my ($c) = @_;
    my $br = $c->{scope} eq 'group' ? AAPP::State::plan_field( $c->{pf}, 'Feature Branch' ) : AAPP::State::plan_base_branch( $c->{pf} );
    if ( !defined $br || $br eq '' || !defined AAPP::State::branch_ref($br) ) {
        _refuse( "$c->{id} has no parent branch to land on" . ( defined $br && $br ne '' ? " ('$br' does not exist)" : '' ) . "; approve without 'land now'." );
        return;
    }
    return $br;
}

# Usage     : my $wt = _open_land_now($c, $r, $parent)
# Purpose   : R<n>'s amendment mini plan: its worktree cut from the parent's tip, R<n>'s file its only
#             declared file; the caller commits its file with the ledger.
# Returns   : The worktree path, or undef after an [ ERROR ] line.
sub _open_land_now
{
    my ( $c, $r, $parent ) = @_;
    my $m = AAPP::MiniPlan::amendment( $c->{id}, $r->{n} );
    my @head = (
        "# 🧩 Amendment $m->{label}: $r->{summary}",
        AAPP::Doc::Plan::field_render( 'Plan ID',   $m->{binding} ),
        AAPP::Doc::Plan::field_render( 'Amendment', "R$r->{n} of $c->{id} (by $r->{requester}, for $r->{owner})" ),
    );
    my $note = "Temporary mini plan (P-130): deleted when R$r->{n} lands on $parent; $c->{id}'s ledger is the record.";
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
        my $m  = AAPP::MiniPlan::of_name($rel);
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

# Usage     : refuse($c, $n, "<reason>")
# Purpose   : Refuses a pending request, with its reason.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub refuse
{
    my ( $c, $n, $reason, @more ) = @_;
    if ( !defined $n || @more ) {
        return _refuse("Usage: refuse <n> \"<reason>\".\n   $USAGE");
    }
    my ($r) = _numbered( $c, $n ) or return RETURN_FAIL;
    $reason = _one_line( $reason, 'reason' ) // return RETURN_FAIL;
    if ( AAPP::Plan::request_set_state( $c->{lf}, $r->{n}, "refused: $reason" ) != RETURN_OK ) {
        return _refuse("Could not write $c->{rel}.");
    }
    my $sha = _commit( $c, "plan(amend): $c->{id} refuse R$r->{n}", { r_num => "R$r->{n}", owner => $r->{requester}, why => $reason, file => $r->{path} } ) // return RETURN_FAIL;
    AAPP::Logger::print_msg( 'NOTICE', "📝 [Amend] R$r->{n} refused ($sha): $reason" );
    return RETURN_OK;
}

# Usage     : withdraw($c, $n, "<why>")
# Purpose   : Closes a pending or approved request not yet committed, 'closed · withdrawn: <why>', its
#             'land now' mini plan removed. By its requester, from its checkout; for an archived
#             requester, by an approver through the governance gate.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line, nothing changed.
sub withdraw
{
    my ( $c, $n, $why, @more ) = @_;
    if ( !defined $n || $n !~ /^[rR]?([0-9]+)$/ || @more ) {
        return _refuse("Usage: withdraw <n> \"<why>\".\n   $USAGE");
    }
    $n = $1;
    my ($r) = grep { $_->{n} == $n } AAPP::State::amend_requests( $c->{lf} );
    if ( !defined $r || ( $r->{path} eq '' && $r->{heading} eq '' ) ) {
        return _refuse("$c->{id} has no request R$n.");
    }
    if ( $r->{state} ne 'pending' && $r->{state} !~ /^approved\b/ ) {
        return _refuse("R$n is $r->{state}; only a pending or approved request not yet committed is withdrawn.");
    }
    $why = _one_line( $why, 'why' ) // return RETURN_FAIL;
    my $archived = $c->{scope} eq 'group' && !defined AAPP::Plan::member_file( $r->{requester} );
    if ($archived) {
        if ( _verify( $c, $n, 'withdraw', $r->{heading} ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
    } elsif ( $c->{scope} eq 'plan' ) {
        if ( AAPP::Plan::owner_check( $c->{pf}, $c->{id} ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
    } elsif ( AAPP::Plan::buffer_value( AAPP::State::active_buffer_file() ) ne $r->{requester} ) {
        return _refuse("R$n is $r->{requester}'s request; $r->{requester} withdraws it from its own checkout.");
    }
    if ( AAPP::Plan::request_set_state( $c->{lf}, $n, "closed · withdrawn: $why" ) != RETURN_OK ) {
        return _refuse("Could not write $c->{rel}.");
    }
    my @extra;
    if ( $r->{land_now} ) {
        my $rel = AAPP::Plan::drop_land_now( $c->{lf}, $n );
        push @extra, $rel if defined $rel;
    }
    my $sha = _commit( $c, "plan(amend): $c->{id} withdraw R$n", { r_num => "R$n", owner => $r->{requester}, why => $why, file => $r->{path} }, @extra );
    if ( !defined $sha ) {
        _restore( AAPP::State::plans_root(), $_ ) foreach @extra;
        AAPP::Logger::print_msg( 'WARN', "[Amend] R${n}'s amendment worktree is removed; 'aapp plan amend " . _scope_words($c) . " withdraw $n \"<why>\"' again closes it." ) if @extra;
        return RETURN_FAIL;
    }
    AAPP::Logger::print_msg( 'NOTICE', "📝 [Amend] R$n withdrawn ($sha): $why" );
    AAPP::Plan::freed_notice( $r->{path} ) if $r->{path} ne '';
    return RETURN_OK;
}

# ------------------------------------------------------------------------------
# Group scope: decisions and status
# ------------------------------------------------------------------------------

# Usage     : decision($c, $n, "<reason>")
# Purpose   : Applies an approved heading request: the group plan's edit to that heading, written first,
#             commits with its D-line, R<n> applied and base lines stamped; the design lock checks that
#             only the section named changed. From a checkout bound to a plan of the group.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line, the group plan keeping the edit.
sub decision
{
    my ( $c, $n, $reason, @more ) = @_;
    if ( !defined $n || $n eq '' || @more ) {
        return _refuse("Usage: decision <n> \"<reason>\".\n   $USAGE");
    }
    $reason = _one_line( $reason, 'reason' ) // return RETURN_FAIL;
    my $required = approval_required() // return RETURN_FAIL;
    my $r;
    if ( $n =~ /^[rR]?([0-9]+)$/ ) {
        $n = $1;
        ($r) = grep { $_->{n} == $n } AAPP::State::amend_requests( $c->{lf} );
        if ( !defined $r ) {
            return _refuse("$c->{id} has no request R$n.");
        }
        if ( $r->{heading} eq '' ) {
            return _refuse("R$n names no heading of the group plan.");
        }
        if ( $r->{state} !~ /^approved\b/ ) {
            return _refuse("R$n is not approved ($r->{state}).");
        }
    } elsif ($required) {
        return _refuse("Approval is required: request it with 'heading', approve it, then 'aapp plan amend group $c->{id} decision <n> \"<reason>\"'.");
    } else {
        $r = { heading => ( _one_line( $n, 'heading' ) // return RETURN_FAIL ), requester => '', n => '' };
        $n = '';
    }
    if ( AAPP::Plan::owner_check( $c->{pf}, $c->{id} ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $plans = AAPP::State::plans_root();
    my ( undef, $changed ) = AAPP::Git::Index::has_changes( { dir => $plans, paths => [ $c->{rel} ] } );
    if ( !$changed ) {
        my $closed = $n ne '' ? " If an earlier decision already made this change, $r->{requester} closes R$n: aapp plan amend group $c->{id} withdraw $n \"<why>\"." : '';
        return _refuse("Write the corrected section into $c->{rel} first; it has no changes.$closed");
    }
    if ( _verify( $c, $n, 'decision', $r->{heading} ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $edited = AAPP::Plan::snapshot( $c->{lf} ) // return _refuse("Could not read $c->{rel}.");
    my $k   = AAPP::Plan::ledger_next( $c->{lf}, 'D' );
    my $rn  = $n ne '' ? "R$n" : '';
    my $line = AAPP::Doc::Plan::decision_render( { k => $k, date => AAPP::Plan::today(), heading => $r->{heading}, r => $n, reason => $reason } );
    my $ok  = AAPP::Plan::ledger_append( $c->{lf}, 'decisions', $line ) == RETURN_OK;
    $ok &&= AAPP::Plan::request_set_state( $c->{lf}, $n, 'applied' ) == RETURN_OK if $rn ne '';
    $ok &&= AAPP::Plan::group_stamp( $c->{lf} ) == RETURN_OK;
    if ( !$ok ) {
        AAPP::Plan::plan_rollback( $c->{lf}, $edited );
        return _refuse("Could not write $c->{rel}.");
    }
    if ( AAPP::CommitEngine::plans_commit( "plan(amend): $c->{id} decision D$k" . ( $rn ne '' ? " ($rn)" : '' ), { approved => 1 }, $c->{rel} ) != RETURN_OK ) {
        my ($unstaged) = AAPP::Git::Index::unstage( [ $c->{rel} ], { dir => $plans } );
        AAPP::Logger::print_msg( 'WARN', "Could not unstage $c->{rel}: " . AAPP::Git::last_error() ) if $unstaged != RETURN_OK;
        AAPP::Plan::plan_rollback( $c->{lf}, $edited );
        my $expect = $r->{heading} =~ /Architecture & Codemap/i ? "each changed fenced section heading under '$r->{heading}'" : "the section named '$r->{heading}'";
        return _refuse("Nothing committed; $c->{rel} keeps your edit. The lock accepts a change to $expect only.");
    }
    my $sha = _report( $c, { r_num => $rn, owner => $r->{requester}, why => $reason } );
    AAPP::Logger::print_msg( 'NOTICE', "📝 [Amend] D$k ($sha): group $c->{id}'s section '$r->{heading}' corrected; members re-read it at their next start or session start." );
    return RETURN_OK;
}

# Usage     : status($c, ['json'])
# Purpose   : The group ledger: every request (requester, owner, target, why, state, and who a pending
#             file request waits for) and every decision.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub status
{
    my ( $c, @rest ) = @_;
    my $json = $AAPP::Runner::global_json || grep { $_ eq 'json' } @rest;
    if ( grep { $_ ne 'json' } @rest ) {
        return _refuse("status takes only 'json'.\n   $USAGE");
    }
    my @reqs = AAPP::State::amend_requests( $c->{lf} );
    my @decs = AAPP::State::amend_decisions( $c->{lf} );
    if ($json) {
        my @rj = map {
            my $r = $_;
            AAPP::Plan::hook_data( ( map { $_ => AAPP::JSON::json_str( $r->{$_} ) } qw(date requester owner path heading summary state) ),
                n => AAPP::JSON::json_num( $r->{n} ), land_now => $r->{land_now} ? 'true' : 'false',
                waits_for => AAPP::Plan::hook_list( $r->{state} eq 'pending' ? AAPP::State::request_holders($r) : () ) )
        } @reqs;
        my @dj = map { my $d = $_; AAPP::Plan::hook_data( k => AAPP::JSON::json_num( $d->{k} ), ( map { $_ => AAPP::JSON::json_str( $d->{$_} ) } qw(date heading r reason) ) ) } @decs;
        print STDOUT AAPP::Plan::hook_data( id => AAPP::JSON::json_str( $c->{id} ), requests => '[' . join( ', ', @rj ) . ']', decisions => '[' . join( ', ', @dj ) . ']' ), "\n";
        return RETURN_OK;
    }
    my @lines = ( "🧩 Amendments of $c->{id}", '--------------------------------------------------', 'Requests:' );
    push @lines, '  none' if !@reqs;
    foreach my $r (@reqs) {
        my $target = $r->{path} ne '' ? "`$r->{path}`" : "§ $r->{heading}";
        my @held   = $r->{state} eq 'pending' ? AAPP::State::request_holders($r) : ();
        push @lines, "  R$r->{n} $r->{date} · $r->{requester}" . ( $r->{owner} ne $r->{requester} ? " for $r->{owner}" : '' ) . " · $target · $r->{summary}"
            . ( $r->{land_now} ? ' · land now' : '' ) . " — $r->{state}" . ( @held ? ' (waits for ' . join( ', ', @held ) . ')' : '' );
    }
    if ( $c->{scope} eq 'group' ) {
        push @lines, 'Decisions:';
        push @lines, '  none' if !@decs;
        push @lines, map {"  D$_->{k} $_->{date} · § $_->{heading} · " . ( $_->{r} ne '' ? "R$_->{r} · " : '' ) . $_->{reason}} @decs;
    }
    AAPP::Plan::say_line(@lines);
    return RETURN_OK;
}

1;
