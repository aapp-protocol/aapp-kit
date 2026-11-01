package AAPP::Runner::Issue::Hotfix;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR DEFAULT_MAX_EMERGENCY_HOTFIXES);
use AAPP::CommitEngine   ();
use AAPP::Config         ();
use AAPP::HookDispatcher ();
use AAPP::Issue          ();
use AAPP::JSON           ();
use AAPP::Logger         ();
use AAPP::Paths          ();
use AAPP::State          ();

our $USAGE = 'aapp issue hotfix "<text>" [file <path>]… [branch <name>] [note "<text>"] [plan]';

# Usage     : AAPP::Runner::Issue::Hotfix->run($text, [file <path>]…, [branch <name>], [note <text>], [plan])
# Purpose   : 'aapp issue hotfix': from a plan's checkout, logs the bug blocking it, queues it under Plan
#             Blockers (or drafts a plan from it with `plan`), records it in the plan's Emergency
#             Hotfixes and blocks the plan, in one commit; past aapp.maxEmergencyHotfixes the block is
#             permanent. In a single checkout the plan's uncommitted work in the files is set aside.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub run
{
    my ( $class, $text, @args ) = @_;
    if ( !defined $text || $text eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', "Usage: $USAGE" );
        return RETURN_FAIL;
    }
    my ( $rc, $opt ) = _options(@args);
    if ( $rc != RETURN_OK ) {
        return $rc;
    }
    if ( $opt->{branch} ne '' && !defined AAPP::State::branch_ref( $opt->{branch} ) ) {
        AAPP::Logger::print_msg( 'ERROR', "Branch '$opt->{branch}' does not exist, here or on a remote." );
        return RETURN_FAIL;
    }
    $text = AAPP::Issue::issue_symptom($text);
    if ( !defined $text ) {
        return RETURN_FAIL;
    }
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        AAPP::Logger::print_msg( 'ERROR', ".plans directory not found. Run 'aapp init'." );
        return RETURN_FAIL;
    }
    my $bound = AAPP::State::active_plan_id() // '';
    if ( $bound eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', "No plan is bound in this worktree; a hotfix is raised from the plan it blocks ('aapp active <id>')." );
        return RETURN_FAIL;
    }
    if ( $bound =~ /^#(.*)$/ ) {
        AAPP::Logger::print_msg( 'ERROR', "A mini plan (#$1) is bound here; raise the hotfix from the plan it blocks." );
        return RETURN_FAIL;
    }
    my $pf = AAPP::Issue::plan_file_for( $plans, $bound );
    if ( !defined $pf ) {
        AAPP::Logger::print_msg( 'ERROR', "The bound plan '$bound' is not in .plans/current/." );
        return RETURN_FAIL;
    }
    my $prel = 'current/' . File::Basename::basename($pf);
    my $pid  = ( AAPP::State::plan_field( $pf, 'Plan ID' ) // $bound ) =~ s/\s.*//r;
    my @files = @{ $opt->{files} };
    my $loc   = @files ? join( ', ', map {"`$_`"} @files ) : '—';

    # Every file named is one of the plan's Target Files: the fix belongs to the plan's line of work.
    my $target = $opt->{branch};
    if ( $target eq '' && @files ) {
        my %own = map { $_ => 1 } AAPP::State::plan_target_paths($pf);
        if ( !grep { !$own{$_} } @files ) {
            $target = AAPP::Issue::issue_plan_parent($pf) // '';
        }
    }

    if ( AAPP::Issue::issue_lock() != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my ( $l_rc, $n, $offline ) = AAPP::Issue::issue_log_row( 'High', 'CORE', $text, $loc, "blocks [$pid]($prel)", $target, $opt->{note} );
    if ( $l_rc != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return $l_rc;
    }
    if ( @files && !defined AAPP::State::plan_field( $pf, 'Worktree' ) && _set_aside( $pid, $n, @files ) != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return RETURN_ERROR;
    }
    if ($offline) {
        if ( !$opt->{plan} ) {
            local @ENV{qw(AAPP_LEDGER_ISSUES AAPP_LEDGER_ARCHIVE AAPP_LEDGER_ROADMAP AAPP_LEDGER_OFFLINE)};
            AAPP::State::ledger_use_offline();
            AAPP::Issue::roadmap_add_blocker( $n, $text, $pid );
        }
        AAPP::Issue::offline_commit("issue(hotfix): #$n blocks $pid, staged offline");
    } elsif ( !$opt->{plan} ) {
        AAPP::Issue::roadmap_add_blocker( $n, $text, $pid );
    }
    if ( AAPP::Issue::record_hotfix( $pf, $n ) != RETURN_OK || AAPP::Issue::plan_block_on( $pf, $n ) != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        AAPP::Logger::print_msg( 'ERROR', "Could not block $pid on #$n." );
        return RETURN_ERROR;
    }
    _check_limit( $pf, $pid );
    my @paths = ( $prel, AAPP::State::ledger_commit_paths(qw(issues roadmap)) );
    if ( AAPP::CommitEngine::plans_commit( "issue(hotfix): #$n blocks $pid", @paths ) != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return RETURN_ERROR;
    }
    AAPP::Issue::issue_unlock();
    if ($AAPP::Issue::PROVIDER_SEEN) {
        AAPP::Issue::provider_run_do();
    }
    AAPP::Logger::print_msg( 'NOTICE', "#$n logged; $pid is blocked on it. Stop here: the fix runs in the main checkout ('aapp issue fix next-blocker')." );
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "hotfix", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "blocked_plan": ' . AAPP::JSON::json_str($pid) . ', "files": [' . join( ', ', map { AAPP::JSON::json_str($_) } @files ) . ']}' );
    if ( $opt->{plan} ) {
        return _draft( $text, $n );
    }
    return RETURN_OK;
}

# Usage     : my ($rc, $opt) = _options(@tokens)
# Purpose   : Reads the optional tokens: file <path> (repeatable), branch <name>, note "<text>", plan.
# Returns   : (RETURN_OK, {files, branch, note, plan}); (RETURN_FAIL) after an [ ERROR ] line.
sub _options
{
    my (@args) = @_;
    my %opt = ( files => [], branch => '', note => '', plan => 0 );
    while (@args) {
        my $token = shift(@args);
        if ( $token eq 'plan' ) {
            $opt{plan} = 1;
            next;
        }
        my $value = shift(@args);
        if ( $token eq 'file' ) {
            if ( !defined $value ) {
                AAPP::Logger::print_msg( 'ERROR', "'file' needs a path." );
                return (RETURN_FAIL);
            }
            push @{ $opt{files} }, $value;
        } elsif ( $token eq 'branch' || $token eq 'note' ) {
            if ( !defined $value || $value eq '' ) {
                AAPP::Logger::print_msg( 'ERROR', $token eq 'branch' ? "'branch' needs a branch name." : "'note' needs a text." );
                return (RETURN_FAIL);
            }
            $opt{$token} = $value;
        } else {
            AAPP::Logger::print_msg( 'ERROR', "Unknown token '$token'. Usage: $USAGE" );
            return (RETURN_FAIL);
        }
    }
    return ( RETURN_OK, \%opt );
}

# Usage     : my $rc = _set_aside($pid, $n, @files)
# Purpose   : Single checkout: the fix will share this working copy, so the plan's uncommitted work in
#             the files named (only those) goes to a stash that 'aapp issue close' re-applies.
# Returns   : RETURN_OK (also when there is nothing to set aside); RETURN_ERROR after an [ ERROR ] line.
sub _set_aside
{
    my ( $pid, $n, @files ) = @_;
    my ( $ok, $changed ) = AAPP::Paths::git_capture( 'status', '--porcelain', '--', @files );
    if ( !$ok || $changed eq '' ) {
        return RETURN_OK;
    }
    my ($stashed) = AAPP::Paths::git_capture( 'stash', 'push', '--include-untracked', '-q', '-m', "aapp-hotfix:$pid:#$n", '--', @files );
    if ( !$stashed ) {
        AAPP::Logger::print_msg( 'ERROR', "Could not stash the uncommitted work in @files." );
        return RETURN_ERROR;
    }
    my ( $s_ok, $sha ) = AAPP::Paths::git_capture( 'rev-parse', 'stash@{0}' );
    my ( $p_ok, $buf ) = AAPP::Paths::git_capture( 'rev-parse', '--git-path', 'aapp_hotfix_stash' );
    chomp( $sha, $buf );
    if ( $s_ok && $p_ok && open( my $fh, '>>', $buf ) ) {
        print {$fh} "$sha #$n\n";
        close($fh);
    }
    AAPP::Logger::print_msg( 'NOTICE', "Set aside ${pid}'s uncommitted work in @files; 'aapp issue close $n' re-applies it." );
    return RETURN_OK;
}

# Usage     : _check_limit($plan_file, $pid)
# Purpose   : Past aapp.maxEmergencyHotfixes, the plan's block becomes permanent until it is re-scoped.
# Returns   : RETURN_OK.
sub _check_limit
{
    my ( $pf, $pid ) = @_;
    my $max = AAPP::Config::get('aapp.maxEmergencyHotfixes') // '';
    if ( $max !~ /^[0-9]+$/ ) {
        $max = DEFAULT_MAX_EMERGENCY_HOTFIXES;
    }
    my @ids = AAPP::Issue::hotfix_list($pf);
    if ( @ids <= $max || ( AAPP::State::plan_field( $pf, 'Blocked On' ) // '' ) =~ /hotfix limit reached/ ) {
        return RETURN_OK;
    }
    AAPP::Issue::mark_hotfix_limit( $pf, \@ids );
    AAPP::Logger::print_msg( 'ERROR', "$pid has had " . scalar(@ids) . " emergency hotfixes (limit $max): it stays BLOCKED until you re-scope it." );
    return RETURN_OK;
}

# Usage     : my $rc = _draft($text, $n)
# Purpose   : `plan`: drafts a plan from the issue, through 'aapp draft <slug> issue <n>'.
# Returns   : RETURN_OK, or RETURN_FAIL when the draft fails.
sub _draft
{
    my ( $text, $n ) = @_;
    my $slug = lc($text) =~ s/[ _]/-/gr =~ s/[^a-z0-9-]//gr =~ s/-+/-/gr =~ s/^-//r =~ s/-$//r;
    $slug = substr( $slug, 0, 40 );
    $slug = "issue-$n" if $slug eq '';
    return system( AAPP::HookDispatcher::aapp_command(), 'draft', $slug, 'issue', $n ) == 0 ? RETURN_OK : RETURN_FAIL;
}

1;
