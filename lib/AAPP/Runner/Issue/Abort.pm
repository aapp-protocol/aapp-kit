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
use AAPP::Runner         ();
use AAPP::Runner::Issue  ();
use AAPP::State          ();
use AAPP::Util           ();

# 'abort <num> [ keep-branch ] [ force ] [ force-cleanup ] [ confirm ] [ reason "<text>" ]'.
our %SPEC = (
    verb     => 'issue abort',
    targets  => [$AAPP::Runner::Issue::ISSUE],
    keywords => { reason => 'optional' },
    tokens   => [qw(keep-branch force force-cleanup confirm)],
    texts    => 0,
);

# The tokens passed on to 'aapp plan abort' unchanged.
our @PLAN_TOKENS = qw(keep-branch force force-cleanup confirm);

# The words that withdraw an issue; an open fix takes none of them.
our @WITHDRAW_WORDS = qw(reason keep-branch force-cleanup confirm);

# Usage     : AAPP::Runner::Issue::Abort->run($num, [keep-branch], [force], [force-cleanup], [confirm], [reason <text>])
# Purpose   : 'aapp issue abort', by the issue's state. An open fix ends (its mini plan, worktree and
#             branch go; `force` drops one with recorded commits) and the issue stays queued. Without an
#             open fix the issue is withdrawn with what was opened for it (its promoted plan, through
#             'aapp plan abort'); the plans it blocked resume, the row goes to the archive, the tracker
#             is told. A plan's abort and a fix's end never withdraw the issue.
# Returns   : The result: the issue and what went; a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $raw = $parsed->{targets}[0];
    my %data;
    return AAPP::Runner::Issue::outcome( sub { return abort( $raw, $parsed, \%data ) }, 'Nothing was aborted.', sub { return \%data } );
}

# Usage     : my $answer = abort($raw, $parsed, \%data)
# Purpose   : Ends the open fix, or withdraws the issue when none is open.
# Returns   : The result; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub abort
{
    my ( $raw, $parsed, $data ) = @_;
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
    if ( -f "$plans/" . AAPP::MiniPlan::mini( 'issue', $n )->{file_rel} ) {
        return end_fix( $plans, $n, $parsed, $data );
    }
    return withdraw( $plans, $n, $parsed, $data );
}

# Usage     : my $answer = end_fix($plans, $n, $parsed, \%data)
# Purpose   : An open fix ends, through AAPP::Issue::fix_abort; the issue stays queued.
# Returns   : The result; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub end_fix
{
    my ( $plans, $n, $parsed, $data ) = @_;
    my @given = grep { exists $parsed->{keywords}{$_} || $parsed->{tokens}{$_} } @WITHDRAW_WORDS;
    if (@given) {
        my $made = AAPP::State::plan_commits( "$plans/" . AAPP::MiniPlan::mini( 'issue', $n )->{file_rel} )
          ? " A fix with recorded commits is made: close it with 'aapp issue close $n'." : '';
        AAPP::Logger::print_msg( 'ERROR', "#$n has an open fix: end it first with 'aapp issue abort $n [ force ]'; '@given' withdraws the issue, which a second 'aapp issue abort $n' then does.$made" );
        return RETURN_FAIL;
    }
    my $rc = AAPP::Issue::fix_abort( $plans, $n, $parsed->{tokens}{force} ? 1 : 0 );
    if ( $rc != RETURN_OK ) {
        return $rc;
    }
    %{$data} = ( id => "#$n", ended => 'fix', withdrawn => 0 );
    return AAPP::Runner::Issue::result( "#${n}'s fix ended; the issue stays queued. A second 'aapp issue abort $n' withdraws it.", $data );
}

# Usage     : my $answer = withdraw($plans, $n, $parsed, \%data)
# Purpose   : Withdraws an active issue without an open fix, with its promoted plan.
# Returns   : The result; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub withdraw
{
    my ( $plans, $n, $parsed, $data ) = @_;
    my $reason = $parsed->{keywords}{reason} // 'Withdrawn';
    if ( $reason =~ /\n/ ) {
        AAPP::Logger::print_msg( 'ERROR', 'The reason must be a single line.' );
        return RETURN_FAIL;
    }
    my @pass = grep { $parsed->{tokens}{$_} } @PLAN_TOKENS;

    # What was opened for it goes first, through its own code and commit; a refusal leaves all as it was.
    my @went;
    if ( ( AAPP::State::ledger_cell( $n, 'link' ) // '' ) =~ m{^\[(P-[0-9]+)\]\(current/([^)]+)\)$} && -f "$plans/current/$2" ) {
        my $pid = $1;
        require AAPP::Runner::Plan::Abort;
        my $result = AAPP::Runner::Plan::Abort->run( $pid, @pass, 'reason', "Issue #$n aborted: $reason" );
        AAPP::Issue::forget_ledgers();
        if ( $result->{rc} != RETURN_OK ) {
            AAPP::Logger::print_msg( 'ERROR', $_ ) foreach split( /\n/, $result->{message} );
            return RETURN_FAIL;
        }
        push @went, "plan $pid";
    }

    # The row now links the aborted plan, when one went (also on a second run).
    my $link    = ( AAPP::State::ledger_cell( $n, 'link' ) // '' ) =~ m{^\[(P-[0-9]+)\]\(aborted/([^)]+)\)$} ? "[$1](../aborted/$2)" : '';
    my $summary = "Aborted: $reason" . ( $link ne '' ? " ($link)" : '' );
    my $issue   = AAPP::Issue::issue_payload($n) // '"id": ' . AAPP::JSON::json_str("#$n");
    my ( $rc, $touched ) = AAPP::Issue::archive_active( $n, 'aborted', $summary, "issue(abort): withdraw #$n" );
    if ( $rc != RETURN_OK ) {
        return RETURN_ERROR;
    }
    AAPP::Issue::report_unblocked( @{$touched} );
    AAPP::Issue::issue_step( 'abort', $n, "$issue, \"reason\": " . AAPP::JSON::json_str($reason) );
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "abort", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "reason": ' . AAPP::JSON::json_str($reason) . '}' );
    %{$data} = ( id => "#$n", ended => 'issue', withdrawn => 1, reason => $reason, removed => \@went );
    return AAPP::Runner::Issue::result( "#$n withdrawn to done/000-issues-archive.md: $reason" . ( @went ? '. Removed with it: ' . join( ', ', @went ) . '.' : '' ), $data );
}

1;
