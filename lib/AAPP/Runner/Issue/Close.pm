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
use AAPP::Runner ();
use AAPP::Runner::Issue ();
use AAPP::State  ();
use AAPP::Util   ();
use AAPP::Git::History ();

# 'close <id> [ sha <sha> ] [ summary "<text>" ]'.
our %SPEC = (
    verb     => 'issue close',
    targets  => [$AAPP::Runner::Issue::ISSUE],
    keywords => { sha => 'optional', summary => 'optional' },
    texts    => 0,
);

# Usage     : AAPP::Runner::Issue::Close->run($id, [sha <sha>], [summary <text>])
# Purpose   : 'aapp issue close': closing follows the code. An open fix lands on its branch as one
#             commit (within its declared files and the fix limits); the row moves to the archive with
#             that commit, the plans waiting on it resume, and the tracker is told. A row closed already
#             only re-notifies the tracker.
# Returns   : The result: the issue and the commit recorded ('' for none); a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    return AAPP::Runner::Issue::outcome(
        sub { return close_issue( $parsed->{targets}[0], $parsed->{keywords}{sha} // '', $parsed->{keywords}{summary} // '', \%data ) },
        'The issue was not closed.',
        sub { return \%data }
    );
}

# Usage     : my $answer = close_issue($id, $sha, $summary, \%data)
# Purpose   : The landing of an open fix, the archive and the tracker's step.
# Returns   : The result; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub close_issue
{
    my ( $raw, $sha, $summary, $data ) = @_;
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
        %{$data} = ( id => "#$n", commit => $sha, archived => 'already' );
        my $n_rc = AAPP::Issue::issue_notify_close( $n, $sha, $summary, undef, undef );
        return $n_rc != RETURN_OK ? $n_rc : AAPP::Runner::Issue::result( "#$n is already archived; re-notified the aapp-issue-tracker plugin only.", $data );
    }
    my $mp = "$plans/" . AAPP::MiniPlan::mini( 'issue', $n )->{file_rel};
    $mp = undef if !-f $mp;

    # Closing follows the code: the commit must be in the issue's branch.
    my ( $branch, $gone ) = AAPP::Issue::issue_branch_state($n);
    my $asked = '';
    if ( !defined $mp && ( ( AAPP::State::ledger_cell( $n, 'branch' ) // '' ) eq '' || $gone ne '' ) && !defined AAPP::Issue::issue_kit_branch($n) ) {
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
            AAPP::Logger::print_msg( 'ERROR', "#${n}'s fix recorded no commit; commit it with 'aapp commit' (or drop it with 'aapp issue abort $n')." );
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
    # No commit given and no fix: an issue closed for any reason; no commit is recorded.
    if ( AAPP::Issue::issue_clear_gone_branch( $n, $branch, $gone ) != RETURN_OK
        || ( $asked ne '' && AAPP::Issue::ledger_set_cell( $n, 'branch', AAPP::Issue::issue_branch_cell($asked) ) != RETURN_OK ) ) {
        return RETURN_ERROR;
    }
    AAPP::Issue::issue_bring_fix_to_groups( $n, $sha ) if $sha ne '';
    my $issue = AAPP::Issue::issue_payload($n);
    my ( $a_rc, $touched, $said ) = AAPP::Issue::archive_active( $n, $sha, $summary, "issue(close): archive #$n", $mp, $entry );
    if ( $a_rc != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my $message = "#$n archived to done/000-issues-archive.md (" . ( $sha ne '' ? "commit `$sha`" : 'no commit' ) . ').';
    AAPP::Issue::report_unblocked( @{$touched} );
    AAPP::Issue::notice_listing_plans(@fixed) if @fixed;
    %{$data} = ( id => "#$n", commit => $sha, archived => 'now', files => \@fixed );
    my $n_rc = AAPP::Issue::issue_notify_close( $n, $sha, $said // '', undef, $issue );
    return $n_rc != RETURN_OK ? $n_rc : AAPP::Runner::Issue::result( $message, $data );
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
        AAPP::Logger::print_msg( 'ERROR', "#$n changed undeclared file '$undeclared'; #$n stays open. Declare it first: 'aapp issue fix $n file $undeclared reason \"<text>\"'." );
        return RETURN_FAIL;
    }
    if ( AAPP::Issue::fix_over_limits($mp) ) {
        my ( $files, $lines, $max_files, $max_lines ) = AAPP::Issue::fix_size($mp);
        my $advice = "#$n changed $files files (limit: $max_files) and $lines lines (limit: $max_lines); #$n stays open. "
            . "Abort it and promote to a plan: 'aapp issue abort $n', then 'aapp draft <slug> issue $n'.";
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
    my ( undef, $in ) = AAPP::Git::History::is_ancestor( "$sha^{commit}", $ref );
    return $in;
}

# Usage     : _not_in($n, $what, $branch)
# Purpose   : The refusal for a fix that is not on the branch the issue's fix lands on.
# Returns   : 1
sub _not_in
{
    my ( $n, $what, $branch ) = @_;
    return AAPP::Logger::print_msg( 'ERROR', "$what is not in '$branch', the branch #${n}'s fix lands on; #$n stays open. "
        . "Bring the fix into '$branch' (merge or pull it), then close again. Another target: aapp issue branch $n <name>" );
}


1;
