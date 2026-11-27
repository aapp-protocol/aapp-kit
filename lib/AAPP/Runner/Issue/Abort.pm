package AAPP::Runner::Issue::Abort;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::HookDispatcher ();
use AAPP::Issue          ();
use AAPP::JSON           ();
use AAPP::Logger         ();
use AAPP::MiniPlan       ();
use AAPP::State          ();

our $USAGE = 'aapp issue abort <num> [reason "<text>"] [keep-branch] [force] [force-cleanup] [confirm]';

# The tokens passed on to 'aapp plan abort' unchanged.
our %PLAN_TOKENS = ( 'keep-branch' => 1, force => 1, 'force-cleanup' => 1, confirm => 1 );

# Usage     : AAPP::Runner::Issue::Abort->run($num, [reason <text>], [keep-branch], [force], [force-cleanup], [confirm])
# Purpose   : 'aapp issue abort': withdraws an active issue with what was opened for it (its promoted plan,
#             through 'aapp plan abort', or its open fix with nothing recorded); the plans it blocked
#             resume, the row goes to the archive, the tracker is told. One-way: a plan's abort and a
#             fix's abort never withdraw the issue.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub run
{
    my ( $class, $raw, @args ) = @_;
    if ( !defined $raw || $raw eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', "Usage: $USAGE" );
        return RETURN_FAIL;
    }
    my ( $reason, @pass ) = ('Withdrawn');
    while (@args) {
        my $token = shift(@args);
        if ( $PLAN_TOKENS{$token} ) {
            push @pass, $token;
        } elsif ( $token eq 'reason' ) {
            if ( !@args || $args[0] eq '' ) {
                AAPP::Logger::print_msg( 'ERROR', "'reason' needs a text." );
                return RETURN_FAIL;
            }
            $reason = shift(@args);
        } else {
            AAPP::Logger::print_msg( 'ERROR', "Unknown token '$token'. Usage: $USAGE" );
            return RETURN_FAIL;
        }
    }
    if ( $reason =~ /\n/ ) {
        AAPP::Logger::print_msg( 'ERROR', 'The reason must be a single line.' );
        return RETURN_FAIL;
    }
    my $n = AAPP::State::issue_id_body($raw);
    if ( !defined $n || AAPP::Issue::enter_offline($n) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $where = AAPP::State::ledger_locate($n) // '';
    if ( $where ne 'active' ) {
        AAPP::Logger::print_msg( 'ERROR', $where eq 'archive' ? "#$n is already archived." : "#$n not found in ISSUES.md or done/000-issues-archive.md." );
        return RETURN_FAIL;
    }
    my $plans = AAPP::State::plans_root();
    my $mp    = "$plans/" . AAPP::MiniPlan::mini( 'issue', $n )->{file_rel};
    if ( -f $mp && AAPP::State::plan_commits($mp) ) {
        AAPP::Logger::print_msg( 'ERROR', "#${n}'s fix has recorded commits: the fix is made. Close the issue with 'aapp issue close $n'." );
        return RETURN_FAIL;
    }

    # What was opened for it goes first, through its own code and commit; a refusal leaves all as it was.
    my @went;
    if ( ( AAPP::State::ledger_cell( $n, 'link' ) // '' ) =~ m{^\[(P-[0-9]+)\]\(current/([^)]+)\)$} && -f "$plans/current/$2" ) {
        my $pid = $1;
        require AAPP::Runner::Plan::Abort;
        my $result = AAPP::Runner::Plan::Abort->run( $pid, 'reason', "Issue #$n aborted: $reason", @pass );
        AAPP::Issue::forget_ledgers();
        if ( $result->{rc} != RETURN_OK ) {
            AAPP::Logger::print_msg( 'ERROR', $_ ) foreach split( /\n/, $result->{message} );
            return RETURN_FAIL;
        }
        push @went, "plan $pid";
    }
    if ( -f $mp ) {
        if ( AAPP::Issue::quietly( 1, sub { AAPP::Issue::fix_abort( $plans, $n, 0 ) } ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        push @went, 'its open fix';
    }

    # The row now links the aborted plan, when one went (also on a second run).
    my $link    = ( AAPP::State::ledger_cell( $n, 'link' ) // '' ) =~ m{^\[(P-[0-9]+)\]\(aborted/([^)]+)\)$} ? "[$1](../aborted/$2)" : '';
    my $summary = "Aborted: $reason" . ( $link ne '' ? " ($link)" : '' );
    my $issue   = AAPP::Issue::issue_payload($n) // '"id": ' . AAPP::JSON::json_str("#$n");
    my ( $rc, $touched ) = AAPP::Issue::archive_active( $n, 'aborted', $summary, "issue(abort): withdraw #$n" );
    if ( $rc != RETURN_OK ) {
        return RETURN_ERROR;
    }
    AAPP::Logger::print_msg( 'NOTICE', "#$n withdrawn to done/000-issues-archive.md: $reason" . ( @went ? '. Removed with it: ' . join( ', ', @went ) . '.' : '' ) );
    AAPP::Issue::report_unblocked( @{$touched} );
    AAPP::Issue::issue_step( 'abort', $n, "$issue, \"reason\": " . AAPP::JSON::json_str($reason) );
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "abort", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "reason": ' . AAPP::JSON::json_str($reason) . '}' );
    return RETURN_OK;
}

1;
