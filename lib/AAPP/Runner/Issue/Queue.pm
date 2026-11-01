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
use AAPP::State          ();

our $USAGE = 'aapp issue queue <num> [urgent | low | remove]';

# The words after the number.
our %LEVELS = ( urgent => 1, normal => 1, low => 1 );

# Usage     : AAPP::Runner::Issue::Queue->run($num, [urgent | normal | low | remove])
# Purpose   : 'aapp issue queue': a person queues an Incubated or Planned issue for work at a level, moves
#             it, or takes it off the queue. Where a tracker keeps the record, its queue is the queue:
#             the step must succeed there.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub run
{
    my ( $class, $num, @args ) = @_;
    if ( !defined $num || $num eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', "Usage: $USAGE" );
        return RETURN_FAIL;
    }
    my $n = AAPP::State::issue_id_body($num);
    if ( !defined $n ) {
        return RETURN_FAIL;
    }
    my ( $remove, $lv ) = ( 0, 'normal' );
    my $word = shift(@args);
    if ( defined $word && $word eq 'remove' ) {
        $remove = 1;
    } elsif ( defined $word && $LEVELS{$word} ) {
        $lv = $word;
    } elsif ( defined $word ) {
        AAPP::Logger::print_msg( 'ERROR', "Unknown token '$word'. Usage: $USAGE" );
        return RETURN_FAIL;
    }
    if (@args) {
        AAPP::Logger::print_msg( 'ERROR', "Usage: $USAGE" );
        return RETURN_FAIL;
    }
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
    if ($remove) {
        AAPP::Logger::print_msg( 'NOTICE', "#$n is off the work queue." );
        AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "unqueue", "issue_id": ' . AAPP::JSON::json_str("#$n") . '}' );
    } else {
        AAPP::Logger::print_msg( 'NOTICE', "#$n is queued for work ($lv): 'aapp issue fix $n' (or 'next-blocker') may take it." );
        AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "queue", "issue_id": ' . AAPP::JSON::json_str("#$n")
            . ', "level": ' . AAPP::JSON::json_str($lv) . '}' );
    }
    return RETURN_OK;
}

1;
