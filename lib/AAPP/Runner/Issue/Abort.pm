package AAPP::Runner::Issue::Abort;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR);
use AAPP::Doc::Head ();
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
    ( $rc, my $message ) = abort( $raw, $parsed, \%data );
    if ( $rc != RETURN_OK && $rc != RETURN_WARN ) {
        return AAPP::Runner::refusal( $message, $rc );
    }
    return { %{ AAPP::Runner::Issue::result( $message, \%data ) }, rc => $rc };
}

# Usage     : my ($rc, $message) = abort($raw, $parsed, \%data)
# Purpose   : Ends the open fix, or withdraws the issue when none is open.
# Returns   : (RETURN_OK, $message); (RETURN_WARN, $message) after a plan abort that warned; (RETURN_FAIL
#             or RETURN_ERROR, $message).
sub abort
{
    my ( $raw, $parsed, $data ) = @_;
    my ( $b_rc, $n ) = AAPP::IssueId::issue_id_body($raw);
    if ( $b_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $n );
    }
    if ( AAPP::Issue::enter_offline($n) != RETURN_OK ) {
        return ( RETURN_FAIL, "#$n is staged offline and the offline ledgers were not found; nothing was aborted." );
    }
    my $where = AAPP::Issue::issue_locate($n) // '';
    if ( $where ne 'active' ) {
        return ( RETURN_FAIL, $where eq 'archive' ? "#$n is already archived." : "#$n not found in ISSUES.md or done/000-issues-archive.md." );
    }
    my $plans = AAPP::State::plans_root();
    if ( -f "$plans/" . AAPP::MiniPlan::mini( 'issue', $n )->{file_rel} ) {
        return end_fix( $plans, $n, $parsed, $data );
    }
    return withdraw( $plans, $n, $parsed, $data );
}

# Usage     : my ($rc, $message) = end_fix($plans, $n, $parsed, \%data)
# Purpose   : An open fix ends, through AAPP::Issue::fix_abort; the issue stays queued.
# Returns   : (RETURN_OK, $message); (RETURN_FAIL or RETURN_ERROR, $message).
sub end_fix
{
    my ( $plans, $n, $parsed, $data ) = @_;
    my @given = grep { exists $parsed->{keywords}{$_} || $parsed->{tokens}{$_} } @WITHDRAW_WORDS;
    if (@given) {
        my $made = AAPP::Doc::Head->plan_doc( "$plans/" . AAPP::MiniPlan::mini( 'issue', $n )->{file_rel} )->commits()
          ? " A fix with recorded commits is made: close it with 'aapp issue close $n'." : '';
        return ( RETURN_FAIL, "#$n has an open fix: end it first with 'aapp issue abort $n [ force ]'; '@given' withdraws the issue, which a second 'aapp issue abort $n' then does.$made" );
    }
    my ( $rc, $why ) = AAPP::Issue::fix_abort( $plans, $n, $parsed->{tokens}{force} ? 1 : 0 );
    if ( $rc != RETURN_OK ) {
        return ( $rc, $why );
    }
    %{$data} = ( id => "#$n", ended => 'fix', withdrawn => 0 );
    return ( RETURN_OK, "#${n}'s fix ended; the issue stays queued. A second 'aapp issue abort $n' withdraws it." );
}

# Usage     : my ($rc, $message) = withdraw($plans, $n, $parsed, \%data)
# Purpose   : Withdraws an active issue without an open fix, with its promoted plan; the plan's abort
#             message is a step line.
# Returns   : (RETURN_OK, $message); (RETURN_WARN, $message) when the plan's abort warned; (RETURN_FAIL or
#             RETURN_ERROR, $message).
sub withdraw
{
    my ( $plans, $n, $parsed, $data ) = @_;
    my $reason = $parsed->{keywords}{reason} // 'Withdrawn';
    if ( $reason =~ /\n/ ) {
        return ( RETURN_FAIL, 'The reason must be a single line.' );
    }
    my @pass = grep { $parsed->{tokens}{$_} } @PLAN_TOKENS;

    # What was opened for it goes first, through its own code and commit; a refusal leaves all as it was.
    my @went;
    my $final = RETURN_OK;
    if ( _link($n) =~ m{^\[(P-[0-9]+)\]\(current/([^)]+)\)$} && -f "$plans/current/$2" ) {
        my $pid = $1;
        require AAPP::Runner::Plan::Abort;
        my $result = AAPP::Runner::Plan::Abort->run( $pid, @pass, 'reason', "Issue #$n aborted: $reason" );
        AAPP::Issue::forget_ledgers();
        if ( $result->{rc} != RETURN_OK && $result->{rc} != RETURN_WARN ) {
            return ( RETURN_FAIL, $result->{message} );
        }
        AAPP::Logger::print_msg( RETURN_OK, $result->{message}, 1 );
        $final = $result->{rc};
        push @went, "plan $pid";
    }

    # The row now links the aborted plan, when one went (also on a second run).
    my $link    = _link($n) =~ m{^\[(P-[0-9]+)\]\(aborted/([^)]+)\)$} ? "[$1](../aborted/$2)" : '';
    my $summary = "Aborted: $reason" . ( $link ne '' ? " ($link)" : '' );
    my $issue   = AAPP::Issue::issue_payload($n) // '"id": ' . AAPP::JSON::json_str("#$n");
    my ( $rc, $touched ) = AAPP::Issue::archive_active( $n, 'aborted', $summary, "issue(abort): withdraw #$n" );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_ERROR, $touched );
    }
    my $unblocked = AAPP::Issue::report_unblocked( @{$touched} );
    AAPP::Issue::issue_step( 'abort', $n, "$issue, \"reason\": " . AAPP::JSON::json_str($reason) );
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "abort", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "reason": ' . AAPP::JSON::json_str($reason) . '}' );
    %{$data} = ( id => "#$n", ended => 'issue', withdrawn => 1, reason => $reason, removed => \@went );
    return ( $final, "#$n withdrawn to done/000-issues-archive.md: $reason" . ( @went ? '. Removed with it: ' . join( ', ', @went ) . '.' : '' ) . $unblocked );
}

# Usage     : my $link = _link('12')
# Purpose   : The Target Plan / Fix cell of #<n>'s active row.
# Returns   : The cell as written, '' when there is no active row.
sub _link
{
    my ($n) = @_;
    my $issue = AAPP::Issue::issue_active($n);
    return defined $issue ? $issue->{link} : '';
}

1;
