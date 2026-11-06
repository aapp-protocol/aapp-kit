package AAPP::Runner::Issue::Close;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR RETURN_NOT_FOUND);
use AAPP::Issue  ();
use AAPP::Logger   ();
use AAPP::MiniPlan ();
use AAPP::Paths    ();
use AAPP::Rebase ();
use AAPP::State  ();

our $USAGE = 'aapp issue close <id> [sha <sha>] [summary "<text>"]';

# Usage     : AAPP::Runner::Issue::Close->run($id, [sha <sha>], [summary <text>])
# Purpose   : 'aapp issue close': closing follows the code. An open fix lands on its branch as one
#             commit (within its declared files and the fix limits); the row moves to the archive with
#             that commit, the plans waiting on it resume, and the tracker is told. A row closed already
#             only re-notifies the tracker.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub run
{
    my ( $class, $raw, @args ) = @_;
    if ( !defined $raw || $raw eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', "Usage: $USAGE" );
        return RETURN_FAIL;
    }
    my ( $sha, $summary ) = ( '', '' );
    while (@args) {
        my $token = shift(@args);
        if ( $token ne 'sha' && $token ne 'summary' ) {
            AAPP::Logger::print_msg( 'ERROR', "Unknown token '$token'. Usage: $USAGE" );
            return RETURN_FAIL;
        }
        if ( !@args ) {
            AAPP::Logger::print_msg( 'ERROR', "'$token' needs a value." );
            return RETURN_FAIL;
        }
        ( $token eq 'sha' ? $sha : $summary ) = shift(@args);
    }
    my $n = AAPP::State::issue_id_body($raw);
    if ( !defined $n || AAPP::Issue::enter_offline($n) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $plans = AAPP::State::plans_root();
    my $where = AAPP::State::ledger_locate($n) // '';
    if ( $where eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', "#$n not found in ISSUES.md or done/000-issues-archive.md." );
        return RETURN_FAIL;
    }
    if ( $where eq 'archive' ) {
        if ( AAPP::Rebase::put_back( AAPP::Paths::resolve()->{root}, "hotfix-$n", "aapp issue close $n" ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        AAPP::Logger::print_msg( 'INFO', "#$n is already archived; re-notifying the aapp-issue-tracker plugin only." );
        return AAPP::Issue::issue_notify_close( $n, $sha eq '' ? _head('HEAD') : $sha, $summary, undef, undef );
    }
    my $mp = "$plans/" . AAPP::MiniPlan::mini( 'issue', $n )->{file_rel};
    $mp = undef if !-f $mp;

    # Closing follows the code: the commit must be in the issue's branch.
    my ( $branch, $gone ) = AAPP::Issue::issue_branch_state($n);
    my $asked = '';
    if ( !defined $mp && ( ( AAPP::State::ledger_cell( $n, 'branch' ) // '' ) eq '' || $gone ne '' ) ) {
        my $rc;
        ( $rc, $asked ) = AAPP::Issue::issue_ask_branch( $n, AAPP::Issue::location_paths( AAPP::State::ledger_row($n) ) );
        if ( $rc != RETURN_OK ) {
            return RETURN_FAIL;
        }
        $branch = $asked if $asked ne '';
    }
    my $bref = $branch ne '' ? AAPP::State::branch_ref($branch) : undef;
    if ( $sha ne '' && defined $bref && ( $ENV{AAPP_PLUGIN_MUTED} // '' ) eq '' && !_in( $sha, $bref ) ) {
        _not_in( $n, "Commit `$sha`", $branch );
        return RETURN_FAIL;
    }
    my ( $entry, @fixed );
    if ( defined $mp ) {
        my @commits = AAPP::State::plan_commits($mp);
        if ( !@commits ) {
            AAPP::Logger::print_msg( 'ERROR', "#${n}'s fix recorded no commit; commit it with 'aapp commit' (or drop it with 'aapp issue fix $n abort')." );
            return RETURN_FAIL;
        }
        ( undef, $entry ) = AAPP::State::plan_changelog_decl($mp);
        if ( !defined $entry || $entry eq '' ) {
            AAPP::Logger::print_msg( 'ERROR', "#${n}'s fix has no changelog entry; commit it with 'aapp commit \"<msg>\" changelog \"<what the fix changed>\"'." );
            return RETURN_FAIL;
        }
        my $last   = $commits[-1];
        my $landed = 0;
        if ( defined( ( AAPP::State::plan_worktree($mp) )[0] ) ) {
            if ( _within_limits( $n, $mp ) != RETURN_OK ) {
                return RETURN_FAIL;
            }
            my $l_rc;
            ( $l_rc, $last ) = AAPP::Issue::land_fix( $n, $mp );
            if ( $l_rc != RETURN_OK ) {
                return RETURN_FAIL;
            }
            $landed = 1;
        }
        if ( $sha eq '' ) {
            $sha = $last;
            if ( !$landed && defined $bref && !_in( $sha, $bref ) ) {
                _not_in( $n, "#${n}'s fix (`$sha`)", $branch );
                return RETURN_FAIL;
            }
        }
        @fixed = AAPP::State::plan_target_paths($mp);
    }
    if ( $sha eq '' ) {
        $sha = _head( $bref // 'HEAD' );
        if ( $sha eq '' ) {
            return RETURN_ERROR;
        }
    }
    if ( AAPP::Issue::issue_clear_gone_branch( $n, $branch, $gone ) != RETURN_OK
        || ( $asked ne '' && AAPP::Issue::ledger_set_cell( $n, 'branch', AAPP::Issue::issue_branch_cell($asked) ) != RETURN_OK ) ) {
        return RETURN_ERROR;
    }
    AAPP::Issue::issue_bring_fix_to_groups( $n, $sha );
    my $issue = AAPP::Issue::issue_payload($n);
    my ( $a_rc, $touched, $said ) = AAPP::Issue::archive_active( $n, $sha, $summary, "issue(close): archive #$n", $mp, $entry );
    if ( $a_rc != RETURN_OK ) {
        return RETURN_ERROR;
    }
    AAPP::Logger::print_msg( 'NOTICE', "#$n archived to done/000-issues-archive.md (commit `$sha`)." );
    AAPP::Issue::report_unblocked( @{$touched} );
    AAPP::Issue::notice_listing_plans(@fixed) if @fixed;
    return AAPP::Issue::issue_notify_close( $n, $sha, $said // '', undef, $issue );
}

# Usage     : my $rc = _within_limits($n, $mini_plan)
# Purpose   : A fix lands only within its declared files (Target Files or the issue's Location) and the
#             aapp.fixMaxFiles / aapp.fixMaxLines limits; past them it is promoted to a plan.
# Returns   : RETURN_OK, or RETURN_FAIL after an [ ERROR ] line.
sub _within_limits
{
    my ( $n, $mp ) = @_;
    my ( $wt, $br, $mb, @changed ) = AAPP::Issue::fix_changes($mp);
    if ( !defined $wt ) {
        return RETURN_OK;
    }
    my %known = map { $_ => 1 } AAPP::State::plan_target_paths($mp), AAPP::Issue::location_paths( AAPP::State::ledger_row($n) );
    my ($undeclared) = grep { !$known{$_} } @changed;
    if ( defined $undeclared ) {
        AAPP::Logger::print_msg( 'ERROR', "#$n changed undeclared file '$undeclared'; #$n stays open. Declare it first: 'aapp issue fix $n file $undeclared \"<why>\"'." );
        return RETURN_FAIL;
    }
    if ( AAPP::Issue::fix_over_limits($mp) ) {
        my ( $files, $lines, $max_files, $max_lines ) = AAPP::Issue::fix_size($mp);
        my $advice = "#$n changed $files files (limit: $max_files) and $lines lines (limit: $max_lines); #$n stays open. "
            . "Abort it and promote to a plan: 'aapp issue fix $n abort', then 'aapp draft <slug> issue $n'.";
        require AAPP::Governance;
        my $mode = AAPP::Governance::governance_mode();
        if ( $mode ne 'autonomous' ) {
            $advice .= "\n   🛑 STOP: Once drafted, present the plan to the user. Do not implement without review.";
        }
        AAPP::Logger::print_msg( 'ERROR', $advice );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

# Usage     : my $yes = _in($sha, $ref)
# Purpose   : Tells whether a commit is reachable from a ref.
# Returns   : 1 or 0.
sub _in
{
    my ( $sha, $ref ) = @_;
    my ($in) = AAPP::Paths::git_capture( 'merge-base', '--is-ancestor', "$sha^{commit}", $ref );
    return $in ? 1 : 0;
}

# Usage     : _not_in($n, $what, $branch)
# Purpose   : The refusal for a fix that is not on the branch the issue's fix lands on.
# Returns   : 1
sub _not_in
{
    my ( $n, $what, $branch ) = @_;
    return AAPP::Logger::print_msg( 'ERROR', "$what is not in '$branch', the branch #${n}'s fix lands on; #$n stays open. "
        . "Bring the fix into '$branch' (merge or pull it), then close again. Another target: aapp refine issues \"<msg>\" branch $n <name>" );
}

# Usage     : my $sha = _head($ref)
# Purpose   : A ref's commit, short (7).
# Returns   : The hash, or ''.
sub _head
{
    my ($ref) = @_;
    my ( $ok, $sha ) = AAPP::Paths::git_capture( 'rev-parse', '--short=7', $ref );
    return $ok ? $sha =~ s/\s+\z//r : '';
}

1;
