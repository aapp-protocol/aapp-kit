package AAPP::Runner::Issue::Queue;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::CommitEngine   ();
use AAPP::HookDispatcher ();
use AAPP::Issue          ();
use AAPP::JSON           ();
use AAPP::Logger         ();
use AAPP::Runner         ();
use AAPP::Runner::Issue  ();
use AAPP::State          ();
use AAPP::Util           ();

# 'queue <num> [ urgent | low | remove ]'; `normal` moves a queued issue back to the Normal level.
our %SPEC = (
    verb    => 'issue queue',
    targets => [$AAPP::Runner::Issue::ISSUE],
    tokens  => [qw(urgent normal low remove)],
    texts   => 0,
);

# Usage     : AAPP::Runner::Issue::Queue->run($num, [urgent | normal | low | remove])
# Purpose   : 'aapp issue queue': a person queues an Incubated or Planned issue for work at a level, moves
#             it, or takes it off the queue. Where a tracker keeps the record, its queue is the queue:
#             the step must succeed there.
# Returns   : The result: the issue and its level ('' when taken off); a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my @words = grep { $parsed->{tokens}{$_} } @{ $SPEC{tokens} };
    if ( @words > 1 ) {
        return AAPP::Runner::refusal("'@words': give one of urgent, low or remove; see 'aapp help issue'");
    }
    my %data;
    return AAPP::Runner::Issue::outcome( sub { return queue( $parsed->{targets}[0], $words[0] // 'normal', \%data ) }, 'Nothing was queued.', sub { return \%data } );
}

# Usage     : my $answer = queue($num, $word, \%data)
# Purpose   : The checks, the work queue line and its commit.
# Returns   : The result; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub queue
{
    my ( $num, $word, $data ) = @_;
    my $n = AAPP::State::issue_id_body($num);
    if ( !defined $n ) {
        return RETURN_FAIL;
    }
    my ( $remove, $lv ) = $word eq 'remove' ? ( 1, 'normal' ) : ( 0, $word );
    if ( AAPP::Issue::enter_offline($n) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my $row = AAPP::State::ledger_row($n);
    if ( !defined $row ) {
        AAPP::Logger::print_msg( 'ERROR', "#$n is not an active issue in ISSUES.md." );
        return RETURN_FAIL;
    }
    if ( $row !~ /Incubated|Planned/ ) {
        AAPP::Logger::print_msg( 'ERROR', "#$n is neither Incubated nor Planned; it cannot be queued." );
        return RETURN_FAIL;
    }
    my ( $step, $subject );
    if ($remove) {
        if ( !grep { $_ eq $n } AAPP::State::roadmap_queued() ) {
            AAPP::Logger::print_msg( 'ERROR', "#$n is not queued." );
            return RETURN_FAIL;
        }
        ( $step, $subject ) = ( 'unqueue', "issue(queue): #$n unqueued" );
    } else {
        my $cur = AAPP::State::roadmap_queue_level($n);
        if ( defined $cur && $cur eq $lv ) {
            AAPP::Logger::print_msg( 'ERROR', "#$n is already queued ($lv)." );
            return RETURN_FAIL;
        }
        if ( grep { $_ eq $n } AAPP::State::roadmap_blockers() ) {
            AAPP::Logger::print_msg( 'ERROR', "#$n is a plan blocker already; 'aapp issue fix next-blocker' takes it." );
            return RETURN_FAIL;
        }
        $step    = 'queue';
        $subject = defined $cur ? "issue(queue): #$n moved to $lv" : "issue(queue): #$n queued ($lv)";
    }
    my $issue = AAPP::Issue::issue_payload($n) // '"id": ' . AAPP::JSON::json_str("#$n");
    if ( !$remove ) {
        $issue .= ', "priority": ' . AAPP::JSON::json_str($lv);
    }
    my $external = !$ENV{AAPP_LEDGER_OFFLINE} && AAPP::State::ledger_record_external();
    if ($external) {
        my $rc = AAPP::Issue::issue_provider( $step, $issue, AAPP_ISSUE_ID => "#$n" );
        if ( $rc != RETURN_OK || ( $AAPP::Issue::LAST{status} // '' ) ne 'ok' ) {
            my $why = $AAPP::Issue::LAST{message} || $AAPP::Issue::LAST{status} || 'no answer';
            AAPP::Logger::print_msg( 'ERROR', "The tracker keeps the record and did not take '$step' for #$n ($why); nothing changed." );
            return RETURN_FAIL;
        }
    }
    if ($remove) {
        if ( AAPP::Issue::roadmap_prune($n) != RETURN_OK ) {
            return RETURN_ERROR;
        }
    } else {
        my ($cells) = grep { $_->[0] eq "#$n" } AAPP::State::ledger_rows();
        if ( AAPP::Issue::roadmap_queue_add( $n, $cells->[5], $lv ) != RETURN_OK ) {
            AAPP::Logger::print_msg( 'ERROR', 'Could not write 📋 Queued in issues_road_map.md.' );
            return RETURN_ERROR;
        }
    }
    if ( $ENV{AAPP_LEDGER_OFFLINE} ) {
        AAPP::Issue::offline_commit("$subject, offline");
    } elsif ( !$external ) {
        my @paths = AAPP::State::ledger_commit_paths('roadmap');
        if ( @paths && AAPP::CommitEngine::plans_commit( $subject, @paths ) != RETURN_OK ) {
            return RETURN_ERROR;
        }
        AAPP::Issue::issue_step( $step, $n, $issue );
    }
    %{$data} = ( id => "#$n", level => $remove ? '' : $lv );
    if ($remove) {
        AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "unqueue", "issue_id": ' . AAPP::JSON::json_str("#$n") . '}' );
        return AAPP::Runner::Issue::result( "#$n is off the work queue.", $data );
    }
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "queue", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "level": ' . AAPP::JSON::json_str($lv) . '}' );
    return AAPP::Runner::Issue::result( "#$n is queued for work ($lv): 'aapp issue fix $n' (or 'next-blocker') may take it.", $data );
}

1;
