package AAPP::Runner::Plan::Status;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Basename ();
use AAPP::Amend ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Doc::Body ();
use AAPP::Doc::Group ();
use AAPP::Doc::Head ();
use AAPP::Doc::Plan ();
use AAPP::Doc::Targets ();
use AAPP::Git::History ();
use AAPP::IssueId ();
use AAPP::JSON ();
use AAPP::Ledger::Aborted ();
use AAPP::Ledger::Archive ();
use AAPP::Paths ();
use AAPP::Plan  ();
use AAPP::Review ();
use AAPP::Runner ();
use AAPP::Runner::Plan::List ();
use AAPP::State ();
use AAPP::Text  ();
use AAPP::Util  ();

# The detail tokens, in the summary's order; 'members' fits a group plan only.
our @TOKENS = qw(tasks questions amendments review targets commits members);

# The summary's sections, in order: each a line when the plan has it, and a json section.
our @SECTIONS = qw(group branch commits issues tasks questions amendments review targets members);

# 'status <id> [ tasks | questions | amendments | review | targets | commits | members | all ]'
our %SPEC = (
    verb    => 'plan status',
    targets => [ { name => 'id', count => 'one' } ],
    tokens  => [ @TOKENS, 'all' ],
    texts   => 0,
);

# Usage     : AAPP::Runner::Plan::Status->run($id, [token]...)
# Purpose   : 'aapp plan status <id>': one plan, live or archived, in one screen: a summary line per fact
#             it has, each line with detail naming the token that lists it; a token (or 'all') prints
#             its list after its line. Read-only; printed unless json.
# Returns   : The result: the plan's facts; a refusal for an unknown plan, an unreadable header or a token
#             of another kind.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %asked = %{ $parsed->{tokens} // {} };
    if ( delete $asked{all} ) {
        $asked{$_} = 1 foreach @TOKENS;
        $asked{all} = 1;
    }
    my ( $r_rc, $out, $data ) = plan_report( $parsed->{targets}[0], \%asked );
    if ( $r_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $out, $r_rc );
    }
    return { rc => RETURN_OK, message => '', data => $data, view => $out };
}

# Usage     : my ($rc, \@lines, \%data) = plan_report('P-12', { tasks => 1 })
# Purpose   : The report of one plan: the summary, the lists the tokens ask for, and the json sections
#             (every section without a token, else the tokens' own). A plan whose first line is not its
#             title has an unreadable header.
# Returns   : (RETURN_OK, the lines, the plan's fields), or (RETURN_FAIL or RETURN_NOT_FOUND, $message).
sub plan_report
{
    my ( $query, $asked ) = @_;
    $asked //= {};
    my ( $p_rc, $pf ) = AAPP::Plan::plan_file( $query, 'status', 'all' );
    if ( $p_rc != RETURN_OK ) {
        return ( $p_rc, $pf );
    }
    my $title = AAPP::Plan::heading_of($pf);
    if ( $title eq '' ) {
        return ( RETURN_FAIL, "The header of " . File::Basename::basename($pf) . " is unreadable: its first line is not its title ('# …')." );
    }
    my $ctx = context($pf);
    if ( $asked->{members} && !$asked->{all} && $ctx->{kind} ne 'group' ) {
        my @fit = grep { $_ ne 'members' } @TOKENS;
        return ( RETURN_FAIL, "'members' lists a group plan's members; $ctx->{pid} is not a group plan. Its tokens: " . join( ', ', @fit, 'all' ) . '.' );
    }
    my @tokens = grep { $asked->{$_} } @TOKENS;
    my %want   = map { $_ => 1 } ( @tokens ? @tokens : @SECTIONS );
    my ( $status, $slug, $label ) = status_of($ctx);
    my $plain = AAPP::Text::strip_leading_emoji($title);
    my @out   = ( "📄 $plain", line( 'Status', $status ) );
    my %data;
    AAPP::JSON::set_key( \%data, plan_id      => $ctx->{pid} );
    AAPP::JSON::set_key( \%data, title        => $plain );
    AAPP::JSON::set_key( \%data, status       => $slug );
    AAPP::JSON::set_key( \%data, status_label => $label );
    AAPP::JSON::set_key( \%data, file         => $ctx->{rel} );
    AAPP::JSON::set_key( \%data, archived     => $ctx->{archived} );
    foreach my $name (@SECTIONS) {
        my $section = __PACKAGE__->can("section_$name")->( $ctx, $asked->{$name} || $want{$name} );
        if ( !defined $section ) {
            AAPP::JSON::set_key( \%data, $name => undef ) if $want{$name};
            next;
        }
        if ( defined $section->{line} ) {
            my $hint = $section->{token} && @{ $section->{list} // [] } && !$asked->{$name} ? "  → aapp plan status $ctx->{pid} $name" : '';
            push @out, line( $section->{label}, $section->{line} ) . $hint;
        }
        if ( $asked->{$name} ) {
            push @out, @{ $section->{list} // [] } ? map { ref $_ ? "     $_->{heading}" : "     • $_" } @{ $section->{list} } : '     (none)';
        }
        AAPP::JSON::set_key( \%data, $name => $section->{json} ) if $want{$name};
    }
    return ( RETURN_OK, \@out, \%data );
}

# Usage     : my $ctx = context($plan_file)
# Purpose   : What every section reads: the document, its id, kind (group, member or plan), where it is
#             (repo-relative) and, for an archived plan, its ledger row.
# Returns   : Hash ref { pf, doc, pid, kind, rel, live, archived, group_file }.
sub context
{
    my ($pf)  = @_;
    my $doc   = AAPP::Doc::Head->plan_doc($pf);
    my $plans = AAPP::State::plans_root() // '';
    my $type  = $doc->type() // '';
    my $gid   = $doc->header('Group') // '';
    my $kind  = $type eq 'group' ? 'group' : $gid =~ /^P-[0-9]+/ ? 'member' : 'plan';
    my $rel   = AAPP::Runner::Plan::List::repo_rel($pf);
    my $dir   = Cwd::abs_path( File::Basename::dirname($pf) ) // '';
    my $live  = $plans ne '' && $dir eq ( Cwd::abs_path("$plans/current") // '' ) ? 1 : 0;
    my $pid   = $doc->plan_id() // AAPP::Plan::id_of($pf);
    my $ctx   = { pf => $pf, doc => $doc, pid => $pid, kind => $kind, rel => $rel, live => $live, plans => $plans };
    $ctx->{archived} = $live ? undef : archived_row( $pid, $dir, $plans );
    if ( $kind eq 'member' ) {
        my ( $g_rc, $gf ) = AAPP::Plan::plan_file( $gid =~ s/\s.*//r, 'status', 'all' );
        $ctx->{group_file} = $g_rc == RETURN_OK ? $gf : undef;
    }
    return $ctx;
}

# Usage     : my $row = archived_row('P-12', $plan_dir, $plans_dir)
# Purpose   : The ledger row of an archived plan, by the folder it is in: done/ from the archive ledger,
#             aborted/ from the aborted ledger, a release folder from that release's ledger.
# Returns   : { where (done, aborted, release), date, commit, release, reason }, the absent ones undef;
#             undef when no row lists it.
sub archived_row
{
    my ( $pid, $dir, $plans ) = @_;
    $plans = Cwd::abs_path($plans) // $plans;
    if ( $dir eq "$plans/aborted" ) {
        my $ledger = AAPP::Paths::aborted_ledger($plans);
        my $row    = defined $ledger && -f $ledger ? AAPP::Ledger::Aborted::find_by_id( $ledger, $pid ) : undef;
        return defined $row ? row( 'aborted', $row->{date}, undef, undef, $row->{reason} ) : undef;
    }
    my ( $where, $release, $ledger ) = ( 'done', undef, AAPP::Paths::archive_ledger($plans) );
    if ( substr( "$dir/", length("$plans/") ) =~ m{^release/([^/]+)/} ) {
        ( $where, $release, $ledger ) = ( 'release', $1, AAPP::Paths::release_ledger( $1, $plans ) );
    }
    my $row = defined $ledger && -f $ledger ? AAPP::Ledger::Archive::find_by_id( $ledger, $pid ) : undef;
    return defined $row ? row( $where, $row->{date}, $row->{commit}, $release, undef ) : undef;
}

# Usage     : my $row = row('done', '2026-11-17', 'f8f5b49b', undef, undef)
# Purpose   : An archived plan's ledger facts, keys in their json order.
# Returns   : Hash ref { where, date, commit, release, reason }.
sub row
{
    my %row;
    my @keys = qw(where date commit release reason);
    AAPP::JSON::set_key( \%row, $keys[$_] => $_[$_] ) foreach 0 .. $#keys;
    return \%row;
}

# Usage     : my ($text, $slug, $label) = status_of($ctx)
# Purpose   : The Status line's text, slug and plain name: a live plan's from its Status value; an
#             archived plan's from its ledger row (done or aborted).
# Returns   : (text, slug or undef, label).
sub status_of
{
    my ($ctx) = @_;
    if ( $ctx->{live} ) {
        my $slug = $ctx->{doc}->status_slug();
        my $text = AAPP::Config::plan_status_text( $ctx->{pf} );
        return ( $text, $slug, defined $slug ? AAPP::Config::plan_state_field( $slug, 'name' ) : AAPP::Text::strip_leading_emoji($text) );
    }
    my $row = $ctx->{archived};
    if ( !defined $row ) {
        return ( 'archived (no ledger row lists it)', undef, 'Archived' );
    }
    if ( $row->{where} eq 'aborted' ) {
        return ( "🚫 Aborted $row->{date}" . ( ( $row->{reason} // '' ) ne '' ? ": $row->{reason}" : '' ), 'aborted', 'Aborted' );
    }
    my $text = "✅ Done $row->{date}";
    $text .= ", landed $row->{commit}" if ( $row->{commit} // '' ) ne '';
    $text .= " in $row->{release}"     if defined $row->{release};
    return ( $text, 'done', 'Done' );
}

# Usage     : my $text = line('Tasks', '3/7 done')
# Purpose   : A summary line, its label padded so the values align.
# Returns   : The line.
sub line
{
    my ( $label, $value ) = @_;
    return sprintf( '   %-12s: %s', $label, $value );
}

# ------------------------------------------------------------------------------
# The sections: each returns { label, line, token, list, json }, or undef when the plan has none of it.
# The second argument says whether its list (json, or a token) is wanted; a section that costs a git
# call reads it only then.
# ------------------------------------------------------------------------------

sub section_group
{
    my ($ctx) = @_;
    return if $ctx->{kind} ne 'member';
    my $gid = $ctx->{doc}->header('Group') =~ s/\s.*//r;
    my ( $order, $of );
    if ( defined $ctx->{group_file} && -f $ctx->{group_file} ) {
        my @members = AAPP::Doc::Group->group_doc( $ctx->{group_file} )->members_order();
        my ($me) = grep { $_->{id} eq $ctx->{pid} } @members;
        ( $order, $of ) = ( defined $me ? $me->{order} : undef, scalar(@members) );
    }
    my $text = defined $order ? "$gid, member $order of $of" : $gid;
    my %json;
    AAPP::JSON::set_key( \%json, id    => $gid );
    AAPP::JSON::set_key( \%json, order => $order );
    AAPP::JSON::set_key( \%json, of    => $of );
    return { label => 'Group', line => $text, json => \%json };
}

sub section_branch
{
    my ($ctx) = @_;
    return if !$ctx->{live};
    my ( $path, $branch ) = $ctx->{doc}->worktree();
    my ( $sha,  $on )     = $ctx->{doc}->base();
    return if !defined $path && !defined $sha;
    my @parts;
    push @parts, "$branch ($path)" if defined $path;
    push @parts, 'base ' . $sha . ( defined $on ? " on $on" : '' ) if defined $sha;
    my %json;
    AAPP::JSON::set_key( \%json, branch      => $branch );
    AAPP::JSON::set_key( \%json, worktree    => $path );
    AAPP::JSON::set_key( \%json, base        => $sha );
    AAPP::JSON::set_key( \%json, base_branch => $on );
    return { label => 'Branch', line => join( ', ', @parts ), json => \%json };
}

sub section_commits
{
    my ( $ctx, $wanted ) = @_;
    my @shas = $ctx->{doc}->commits();
    my $mode = $ctx->{doc}->header('Commit Mode') // '';
    my ( @list, @json );
    if ( $wanted && @shas ) {
        my ( undef, $missing ) = AAPP::Git::History::missing_commits( \@shas );
        my %gone = map { $_ => 1 } @{$missing};
        my @found = grep { !$gone{$_} } @shas;
        my ( undef, $lines ) = @found ? AAPP::Git::History::log_lines( { revs => \@found, no_walk => 1, format => '%h %s' } ) : ( RETURN_OK, [] );
        my @read = @{$lines};
        foreach my $sha (@shas) {
            my $subject = $gone{$sha} ? undef : ( shift(@read) // '' ) =~ s/^\S+ //r;
            push @list, "$sha " . ( $subject // '(not found)' );
            my %c;
            AAPP::JSON::set_key( \%c, sha     => $sha );
            AAPP::JSON::set_key( \%c, subject => $subject );
            push @json, \%c;
        }
    }
    my %json;
    AAPP::JSON::set_key( \%json, mode    => $mode );
    AAPP::JSON::set_key( \%json, count   => scalar(@shas) + 0 );
    AAPP::JSON::set_key( \%json, commits => \@json );
    return { label => 'Commits', line => @shas ? scalar(@shas) . ( $mode ne '' ? " ($mode)" : '' ) : undef, token => 1, list => \@list, json => \%json };
}

sub section_issues
{
    my ($ctx) = @_;
    my $doc    = $ctx->{doc};
    my ($target) = AAPP::IssueId::issue_id_refs( $doc->header('Target Issue') // '' );
    $target //= '';
    my $milestone = $doc->header('Milestone') // '';
    my @also      = $doc->also_closes();
    my ($blocked) = AAPP::Doc::Head::blocked_on_parse( $doc->header('Blocked On') // '' );
    my @hotfixes  = $doc->emergency_hotfixes();
    my $max       = AAPP::Config::get('aapp.maxEmergencyHotfixes');
    my @closes    = grep { $_ ne '' } ( $target, @also );
    my @parts;
    push @parts, 'closes ' . join( ', ', @closes ) if @closes;
    push @parts, "milestone $milestone" if $milestone ne '' && $milestone ne 'none';
    push @parts, 'blocked on ' . join( ', ', @{$blocked} ) if @{$blocked};
    push @parts, 'hotfixes ' . scalar(@hotfixes) . ( defined $max && $max ne '' ? " of $max" : '' ) if @hotfixes;
    my %json;
    AAPP::JSON::set_key( \%json, target      => $target ne '' ? $target : undef );
    AAPP::JSON::set_key( \%json, milestone   => $milestone ne '' && $milestone ne 'none' ? $milestone : undef );
    AAPP::JSON::set_key( \%json, also_closes => \@also );
    AAPP::JSON::set_key( \%json, blocked_on  => $blocked );
    AAPP::JSON::set_key( \%json, hotfixes    => \@hotfixes );
    return { label => 'Issues', line => @parts ? join( '; ', @parts ) : undef, json => \%json };
}

sub section_tasks
{
    my ($ctx) = @_;
    return if $ctx->{kind} eq 'group';
    my ( $done, $total ) = AAPP::Doc::Plan::task_counts( $ctx->{doc} );
    my $next = $ctx->{live} ? AAPP::Doc::Plan::next_task( $ctx->{doc} ) : undef;
    my $list = $ctx->{doc}->section_list('Implementation Steps');
    my ( @list, @json );
    foreach my $l ( defined $list ? AAPP::Doc::Body::body_lines($list) : () ) {
        my $box = AAPP::Doc::Body::checkbox_parse($l) // next;
        my $text = $box->{text} =~ s/\s+\z//r;
        push @list, ( $box->{ticked} ? '[x] ' : '[ ] ' ) . $text;
        my %t;
        AAPP::JSON::set_key( \%t, done => $box->{ticked} ? $AAPP::JSON::true : $AAPP::JSON::false );
        AAPP::JSON::set_key( \%t, text => $text );
        push @json, \%t;
    }
    my $text = $total ? "$done/$total done" . ( defined $next ? '; next: ' . short($next) : '' ) : undef;
    my %json;
    AAPP::JSON::set_key( \%json, done  => $done + 0 );
    AAPP::JSON::set_key( \%json, total => $total + 0 );
    AAPP::JSON::set_key( \%json, next  => $next );
    AAPP::JSON::set_key( \%json, tasks => \@json );
    return { label => 'Tasks', line => $text, token => 1, list => \@list, json => \%json };
}

sub section_questions
{
    my ($ctx) = @_;
    my @open = $ctx->{doc}->open_questions();
    s/\s+\z// foreach @open;
    return { label => 'Questions', line => @open ? scalar(@open) . ' unresolved' : 'all resolved', token => 1, list => \@open, json => { open => \@open } };
}

sub section_amendments
{
    my ($ctx) = @_;
    my $doc = $ctx->{doc};
    my @r;
    if ( $ctx->{kind} eq 'member' ) {
        my $gf = $ctx->{group_file};
        @r = defined $gf ? grep { $_->{requester} eq $ctx->{pid} || ( $_->{owner} // '' ) eq $ctx->{pid} } AAPP::Amend::requests( AAPP::Doc::Head->plan_doc($gf) ) : ();
    } else {
        @r = AAPP::Amend::requests($doc);
    }
    my @d = $ctx->{kind} eq 'group' ? AAPP::Amend::decisions($doc) : ();
    my @v = AAPP::Amend::deviations($doc);
    my ( %by, @states );
    foreach my $state ( map { $_->{state} =~ s/[\s·:].*//sr } @r ) {
        push @states, $state if !$by{$state}++;
    }
    my @parts;
    push @parts, scalar(@r) . ' request' . ( @r == 1 ? '' : 's' ) . ' (' . join( ', ', map {"$by{$_} $_"} @states ) . ')' if @r;
    push @parts, scalar(@d) . ' decision' .  ( @d == 1 ? '' : 's' ) if @d;
    my $in_force = grep { $_->{state} eq '' } @v;
    push @parts, $in_force . ' deviation' . ( $in_force == 1 ? '' : 's' ) if $in_force;
    my @list = (
        ( map { $_->{line} =~ s/^- \*\*(R[0-9]+)\*\* /$1 /r } @r ),
        ( map { $_->{line} =~ s/^- \*\*(D[0-9]+)\*\* /$1 /r } @d ),
        ( map { $_->{line} =~ s/^- \*\*(DEV-[0-9]+)\*\* /$1 /r } @v ),
    );
    s/\s+\z// foreach @list;
    my %json;
    AAPP::JSON::set_key( \%json, requests   => [ map { $_->{line} =~ s/\s+\z//r } @r ] );
    AAPP::JSON::set_key( \%json, decisions  => [ map { $_->{line} =~ s/\s+\z//r } @d ] );
    AAPP::JSON::set_key( \%json, deviations => [ map { $_->{line} =~ s/\s+\z//r } @v ] );
    return { label => 'Amendments', line => @parts ? join( '; ', @parts ) : undef, token => 1, list => \@list, json => \%json };
}

sub section_review
{
    my ($ctx) = @_;
    my @f = AAPP::Review::findings( $ctx->{pf} );
    my @t = AAPP::Review::tasks( $ctx->{pf} );
    my ( $done, $total ) = AAPP::Review::counts( $ctx->{pf} );
    my $open = grep { $_->{state} eq 'open' || $_->{state} eq 'planned' } @f;
    my @parts;
    push @parts, scalar(@f) . ' finding' . ( @f == 1 ? '' : 's' ) . " ($open open)" if @f;
    push @parts, "fixes $done/$total" if $total;
    my @list = map { $_->{line} =~ s/^- //r =~ s/\s+\z//r } ( @f, @t );
    my %json;
    AAPP::JSON::set_key( \%json, open     => $open + 0 );
    AAPP::JSON::set_key( \%json, findings => [ map { $_->{line} =~ s/\s+\z//r } @f ] );
    AAPP::JSON::set_key( \%json, fixes    => [ map { $_->{line} =~ s/\s+\z//r } @t ] );
    return { label => 'Review', line => @parts ? join( '; ', @parts ) : undef, token => 1, list => \@list, json => \%json };
}

sub section_targets
{
    my ($ctx) = @_;
    my $doc   = $ctx->{doc};
    my @paths = AAPP::Doc::Targets::paths( $doc, 'targets' );
    my %in    = map { $_ => 1 } @paths;
    my %by;
    foreach my $l ( AAPP::Doc::Body::body_lines( $doc->section_list('Blast Radius') // [] ) ) {
        my $o = AAPP::Doc::Targets::owner_target_parse($l) // next;
        $by{ $o->{path} } = "R$o->{n}" if $in{ $o->{path} };
    }
    my @granted = grep { !$in{ $_->{path} } } amended_files($ctx);
    my ( @list, @json );
    my $shared = 0;
    my @entries = ( ( map { { path => $_, source => 'plan', request => $by{$_} } } @paths ),
        ( map { { path => $_->{path}, source => 'amendment', request => "R$_->{n}", state => $_->{state} } } @granted ) );
    foreach my $e (@entries) {
        my @with;
        if ( $ctx->{live} && !AAPP::Paths::is_shared_doc( $e->{path} ) ) {
            my %seen;
            @with = grep { $_ ne $ctx->{pid} && !$seen{$_}++ } map { $_->{plan} } AAPP::Amend::claims_for_path( $e->{path} );
        }
        $shared++ if @with;
        push @list, { heading => 'by amendment:' } if $e->{source} eq 'amendment' && $e == $entries[ scalar(@paths) ];
        my $mark = !defined $e->{request} ? '' : $e->{source} eq 'amendment' ? " ($e->{request}, $e->{state})" : " ($e->{request})";
        push @list, $e->{path} . $mark . ( @with ? ' shared with ' . join( ', ', @with ) : '' );
        my %t;
        AAPP::JSON::set_key( \%t, path          => $e->{path} );
        AAPP::JSON::set_key( \%t, source        => $e->{source} );
        AAPP::JSON::set_key( \%t, request       => $e->{request} );
        AAPP::JSON::set_key( \%t, request_state => $e->{state} );
        AAPP::JSON::set_key( \%t, shared_with   => \@with );
        push @json, \%t;
    }
    my $text = scalar(@paths) . ( @granted ? ' + ' . scalar(@granted) . ' by amendment' : '' ) . ( $shared ? "; $shared shared with other plans" : '' );
    return { label => 'Targets', line => @entries ? $text : undef, token => 1, list => \@list, json => \@json };
}

# Usage     : my @requests = amended_files($ctx)
# Purpose   : The files the plan's own requests let it write: approved, committed or landed, from its
#             ledger (a member's from its group's), each with its number and state, in ledger order.
# Returns   : List of hash refs (path, n, state).
sub amended_files
{
    my ($ctx) = @_;
    my $ledger = $ctx->{doc};
    if ( $ctx->{kind} eq 'member' ) {
        return () if !defined $ctx->{group_file};
        $ledger = AAPP::Doc::Head->plan_doc( $ctx->{group_file} );
    }
    my %seen;
    my @files = map { { path => $_->{path}, n => $_->{n}, state => $_->{state} =~ s/[\s·:].*//sr } }
        grep { $_->{requester} eq $ctx->{pid} && ( $_->{path} // '' ) ne '' && $_->{state} =~ $AAPP::Amend::HOLDING_STATE && !$seen{ $_->{path} }++ }
        AAPP::Amend::requests($ledger);
    return @files;
}

sub section_members
{
    my ($ctx) = @_;
    return if $ctx->{kind} ne 'group';
    my @members = AAPP::Doc::Group->group_doc( $ctx->{pf} )->members_order();
    my ( @list, @json, %count, @states );
    foreach my $m (@members) {
        my ( $rc, $mf ) = AAPP::Plan::plan_file( $m->{id}, 'status', 'all' );
        my $state = 'missing';
        if ( $rc == RETURN_OK ) {
            my $sub = context($mf);
            ( undef, undef, $state ) = status_of($sub);
        }
        $state = lc($state);
        push @states, $state if !$count{$state}++;
        push @list, "$m->{order}. $m->{id} — $state";
        my %j;
        AAPP::JSON::set_key( \%j, order  => $m->{order} );
        AAPP::JSON::set_key( \%j, id     => $m->{id} );
        AAPP::JSON::set_key( \%j, status => $state );
        push @json, \%j;
    }
    my $text = scalar(@members) . ( @members ? ' (' . join( ', ', map {"$count{$_} $_"} @states ) . ')' : '' );
    return { label => 'Members', line => $text, token => 1, list => \@list, json => \@json };
}

# Usage     : my $text = short('Task 3.3: a long task text …')
# Purpose   : A task cut to fit the summary line.
# Returns   : The text, at most 50 characters with '…' when cut.
sub short
{
    my ($text) = @_;
    return length($text) > 50 ? substr( $text, 0, 49 ) . '…' : $text;
}

1;
