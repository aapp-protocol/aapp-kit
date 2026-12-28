package AAPP::Runner::Issue::Hotfix;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR DEFAULT_MAX_EMERGENCY_HOTFIXES);
use AAPP::CommitEngine   ();
use AAPP::Config         ();
use AAPP::Doc::Head      ();
use AAPP::Doc::Targets   ();
use AAPP::HookDispatcher ();
use AAPP::Issue          ();
use AAPP::JSON           ();
use AAPP::Logger         ();
use AAPP::MiniPlan       ();
use AAPP::Paths          ();
use AAPP::Rebase         ();
use AAPP::Runner         ();
use AAPP::Runner::Issue  ();
use AAPP::State          ();
use AAPP::Util           ();

# 'hotfix [ plan ] [ file <path> [ file <path> ]... ] [ branch <name> ] [ note "<text>" ] "<symptom>"'.
our %SPEC = (
    verb     => 'issue hotfix',
    keywords => { file => 'optional-plus', branch => 'optional', note => 'optional' },
    tokens   => ['plan'],
    texts    => 1,
);

# Usage     : AAPP::Runner::Issue::Hotfix->run([plan], [file <path>]..., [branch <name>], [note <text>], $text)
# Purpose   : 'aapp issue hotfix': from a plan's checkout, logs the bug blocking it, queues it under Plan
#             Blockers (or drafts a plan from it with `plan`), records it in the plan's Emergency
#             Hotfixes and blocks the plan, in one commit; past aapp.maxEmergencyHotfixes the block is
#             permanent. In a single checkout the plan's uncommitted work in the files is set aside.
# Returns   : The result: the issue logged and the plan it blocks; a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %opt = (
        files  => $parsed->{keywords}{file} // [],
        branch => $parsed->{keywords}{branch} // '',
        note   => $parsed->{keywords}{note} // '',
        plan   => $parsed->{tokens}{plan} ? 1 : 0,
    );
    my %data;
    ( $rc, my $message ) = hotfix( $parsed->{texts}[0], \%opt, \%data );
    if ( $rc != RETURN_OK && $rc != RETURN_WARN ) {
        return AAPP::Runner::refusal( $message, $rc );
    }
    return { %{ AAPP::Runner::Issue::result( $message, \%data ) }, rc => $rc };
}

# Usage     : my ($rc, $message) = hotfix($text, \%opt, \%data)
# Purpose   : The checks, the row, the block and their one commit; %data gets the issue and the plan.
# Returns   : (RETURN_OK, $message); (RETURN_WARN, $message) past the hotfix limit; (RETURN_FAIL or
#             RETURN_ERROR, $message).
sub hotfix
{
    my ( $text, $opt, $data ) = @_;
    if ( $opt->{branch} ne '' && !defined AAPP::State::branch_ref( $opt->{branch} ) ) {
        return ( RETURN_FAIL, "Branch '$opt->{branch}' does not exist, here or on a remote." );
    }
    ( my $s_rc, $text ) = AAPP::Issue::issue_symptom($text);
    if ( $s_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $text );
    }
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return ( RETURN_FAIL, ".plans directory not found. Run 'aapp init'." );
    }
    my $bound = AAPP::State::active_plan_id() // '';
    if ( $bound eq '' ) {
        return ( RETURN_FAIL, "No plan is bound in this worktree; a hotfix is raised from the plan it blocks ('aapp active <id>')." );
    }
    my $mini;
    if ( $bound =~ /^#/ ) {
        $mini = $bound;
    } elsif ( AAPP::MiniPlan::is_mini($bound) ) {
        $mini = AAPP::MiniPlan::of_name($bound)->{label};
    }
    if ( defined $mini ) {
        return ( RETURN_FAIL, "A mini plan ($mini) is bound here; raise the hotfix from the plan it blocks." );
    }
    my $pf = AAPP::Issue::plan_file_for( $plans, $bound );
    if ( !defined $pf ) {
        return ( RETURN_FAIL, "The bound plan '$bound' is not in .plans/current/." );
    }
    my $prel = 'current/' . File::Basename::basename($pf);
    my $doc  = AAPP::Doc::Head->plan_doc($pf);
    my $pid  = ( $doc->header('Plan ID') // $bound ) =~ s/\s.*//r;
    my @files = @{ $opt->{files} };
    my $loc   = @files ? join( ', ', map {"`$_`"} @files ) : '—';

    # Every file named is one of the plan's Target Files: the fix belongs to the plan's line of work.
    my $target = $opt->{branch};
    if ( $target eq '' && @files ) {
        my @own = AAPP::Doc::Targets::paths( $doc, 'targets' );
        if ( !grep { !AAPP::Paths::match_pattern_list( $_, @own ) } @files ) {
            $target = AAPP::Issue::issue_plan_parent($pf) // '';
        }
    }

    my ( $k_rc, $k_why ) = AAPP::Issue::issue_lock();
    if ( $k_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $k_why );
    }
    my ( $l_rc, $n, $offline ) = AAPP::Issue::issue_log_row( 'High', 'CORE', $text, $loc, "blocks [$pid]($prel)", $target, $opt->{note} );
    if ( $l_rc != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return ( $l_rc, $n );
    }
    if ( @files && !defined $doc->header('Worktree') ) {
        my ( $a_rc, $a_why ) = _set_aside( $pid, $n, @files );
        if ( $a_rc != RETURN_OK ) {
            AAPP::Issue::issue_unlock();
            return ( RETURN_ERROR, $a_why );
        }
    }
    if ($offline) {
        if ( !$opt->{plan} ) {
            local @ENV{qw(AAPP_LEDGER_ISSUES AAPP_LEDGER_ARCHIVE AAPP_LEDGER_ROADMAP AAPP_LEDGER_OFFLINE)};
            AAPP::Paths::ledger_use_offline();
            AAPP::Issue::roadmap_add_blocker( $n, $text, $pid );
        }
        AAPP::Issue::offline_commit("issue(hotfix): #$n blocks $pid, staged offline");
    } elsif ( !$opt->{plan} ) {
        AAPP::Issue::roadmap_add_blocker( $n, $text, $pid );
    }
    my ( $h_rc, $h_why ) = AAPP::Issue::record_hotfix( $pf, $n );
    if ( $h_rc == RETURN_OK ) {
        ( $h_rc, $h_why ) = AAPP::Issue::plan_block_on( $pf, $n );
    }
    if ( $h_rc != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return ( RETURN_ERROR, "Could not block $pid on #$n.\n   $h_why" );
    }
    my $rc = _check_limit( $pf, $pid );
    my @paths = ( $prel, AAPP::Issue::ledger_commit_paths(qw(issues roadmap)) );
    my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( "issue(hotfix): #$n blocks $pid", @paths );
    if ( $c_rc != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return ( RETURN_ERROR, $c_why );
    }
    AAPP::Issue::issue_unlock();
    if ($AAPP::Issue::PROVIDER_SEEN) {
        AAPP::Issue::provider_run_do();
    }
    %{$data} = ( id => "#$n", symptom => $text, files => \@files, branch => $target, blocked_plan => $pid, offline => $offline ? 1 : 0, plan => undef );
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "hotfix", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "blocked_plan": ' . AAPP::JSON::json_str($pid) . ', "files": [' . join( ', ', map { AAPP::JSON::json_str($_) } @files ) . ']}' );
    my $message = "#$n logged; $pid is blocked on it. Stop here: the fix runs in the main checkout ('aapp issue fix next-blocker').";
    if ( $opt->{plan} ) {
        my $draft = _draft( $text, $n );
        if ( $draft->{rc} != RETURN_OK ) {
            return ( $draft->{rc}, $draft->{message} );
        }
        $data->{plan} = $draft->{data};
        return ( $rc, "$message $draft->{message}" );
    }
    return ( $rc, $message );
}

# Usage     : my ($rc, $message) = _set_aside($pid, $n, @files)
# Purpose   : Single checkout: the fix will share this working copy, so the plan's uncommitted work in
#             the files named (only those) is set aside as hotfix-<n>, which 'aapp issue close' puts back.
# Returns   : (RETURN_OK, '') (also when there is nothing to set aside); (RETURN_ERROR, $message).
sub _set_aside
{
    my ( $pid, $n, @files ) = @_;
    my ( $rc, $sha ) = AAPP::Rebase::set_aside( AAPP::Paths::resolve()->{root}, "hotfix-$n", @files );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_ERROR, $sha );
    }
    if ( defined $sha ) {
        AAPP::Logger::print_msg( RETURN_OK, "Set aside ${pid}'s uncommitted work in @files; 'aapp issue close $n' puts it back.", 1 );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my $rc = _check_limit($plan_file, $pid)
# Purpose   : Past aapp.maxEmergencyHotfixes, the plan's block becomes permanent until it is re-scoped;
#             a warning step says so.
# Returns   : RETURN_OK; RETURN_WARN past the limit.
sub _check_limit
{
    my ( $pf, $pid ) = @_;
    my $max = AAPP::Config::get('aapp.maxEmergencyHotfixes') // '';
    if ( $max !~ /^[0-9]+$/ ) {
        $max = DEFAULT_MAX_EMERGENCY_HOTFIXES;
    }
    my @ids = AAPP::Issue::hotfix_list($pf);
    if ( @ids <= $max || ( AAPP::Doc::Head->plan_doc($pf)->header('Blocked On') // '' ) =~ /hotfix limit reached/ ) {
        return RETURN_OK;
    }
    AAPP::Issue::mark_hotfix_limit( $pf, \@ids );
    AAPP::Logger::print_msg( RETURN_WARN, "$pid has had " . scalar(@ids) . " emergency hotfixes (limit $max): it stays BLOCKED until you re-scope it.", 1 );
    return RETURN_WARN;
}

# Usage     : my $result = _draft($text, $n)
# Purpose   : `plan`: drafts a plan from the issue, as 'aapp plan draft <slug> issue <n>' does, in-process.
# Returns   : The draft's result.
sub _draft
{
    my ( $text, $n ) = @_;
    my $slug = lc($text) =~ s/[ _]/-/gr =~ s/[^a-z0-9-]//gr =~ s/-+/-/gr =~ s/^-//r =~ s/-$//r;
    $slug = substr( $slug, 0, 40 );
    $slug = "issue-$n" if $slug eq '';
    require AAPP::Runner::Plan::Draft;
    return AAPP::Runner::Plan::Draft->run( $slug, 'issue', $n );
}

1;
