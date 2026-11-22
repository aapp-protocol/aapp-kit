package AAPP::Runner::Plan::Queue;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Copy ();
use AAPP::CommitEngine ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Plan   ();
use AAPP::State  ();

our $USAGE = 'aapp plan queue <id> [top | normal | low | before <id> | remove]';

# Usage     : AAPP::Runner::Plan::Queue->run($id, [top | normal | low | before <id> | remove])
# Purpose   : 'aapp plan queue': a person places a plan in the plans queue (.plans/plans_road_map.md) at a
#             level (Normal by default) or just before another queued plan, moves it, or takes it off;
#             the queue alone is committed. `aapp status` orders the board by it.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub run
{
    my ( $class, $query, @args ) = @_;
    if ( !defined $query || $query eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] Usage: $USAGE" );
        return RETURN_FAIL;
    }
    my ( $level, $before, $remove ) = ( 'normal', undef, 0 );
    my $word = shift(@args);
    if ( defined $word && $word eq 'remove' ) {
        $remove = 1;
    } elsif ( defined $word && $word eq 'before' ) {
        $before = shift(@args);
        if ( !defined $before || $before eq '' ) {
            AAPP::Logger::print_msg( 'ERROR', "[Plan] 'before' needs a plan. Usage: $USAGE" );
            return RETURN_FAIL;
        }
    } elsif ( defined $word && exists $AAPP::Plan::QUEUE_HEADING{$word} ) {
        $level = $word;
    } elsif ( defined $word ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] Unknown token '$word'. Usage: $USAGE" );
        return RETURN_FAIL;
    }
    if (@args) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] Usage: $USAGE" );
        return RETURN_FAIL;
    }
    my $pf = AAPP::Plan::plan_file( $query, 'queue' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    my $pid = AAPP::Plan::id_of($pf);
    if ( seed() != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my @entries = AAPP::Plan::queue_entries();
    my ($old) = grep { $_->[2] eq $pid } @entries;
    my @kept  = grep { $_->[2] ne $pid } @entries;
    my ( $subject, $said );
    if ($remove) {
        if ( !defined $old ) {
            AAPP::Logger::print_msg( 'ERROR', "[Plan] $pid is not queued." );
            return RETURN_FAIL;
        }
        ( $subject, $said ) = ( "roadmap: queue $pid removed", "$pid is off the plans queue." );
    } else {
        my $line = defined $old ? $old->[1] : "- `$pid` " . AAPP::Plan::title_of($pf) . ' (queued ' . AAPP::Plan::today() . ')';
        if ( defined $before ) {
            my $bf = AAPP::Plan::plan_file( $before, 'queue' );
            if ( !defined $bf ) {
                return RETURN_FAIL;
            }
            my $bid = AAPP::Plan::id_of($bf);
            my ($at) = grep { $kept[$_][2] eq $bid } 0 .. $#kept;
            if ( !defined $at ) {
                AAPP::Logger::print_msg( 'ERROR', "[Plan] $bid is not queued; queue it first, or name a level." );
                return RETURN_FAIL;
            }
            if ( $bid eq $pid ) {
                AAPP::Logger::print_msg( 'ERROR', "[Plan] $pid cannot be queued before itself." );
                return RETURN_FAIL;
            }
            $level = $kept[$at][0];
            splice( @kept, $at, 0, [ $level, $line, $pid ] );
            $said = "$pid is queued before $bid ($level).";
        } else {
            if ( defined $old && $old->[0] eq $level ) {
                AAPP::Logger::print_msg( 'ERROR', "[Plan] $pid is already queued ($level)." );
                return RETURN_FAIL;
            }
            push @kept, [ $level, $line, $pid ];
            $said = defined $old ? "$pid moved to $level in the plans queue." : "$pid is queued ($level).";
        }
        $subject = "roadmap: queue $pid";
    }
    if ( AAPP::Plan::queue_set(@kept) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] Could not write $AAPP::Plan::QUEUE_FILE." );
        return RETURN_ERROR;
    }
    if ( AAPP::CommitEngine::plans_commit( $subject, $AAPP::Plan::QUEUE_FILE ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    AAPP::Logger::log_event( 'plan', 'queue', { id => $pid, level => $remove ? 'remove' : $level, before => $before // '' } );
    AAPP::Logger::print_msg( 'NOTICE', "🗺️  [Plan] $said" );
    return RETURN_OK;
}

# Usage     : my $rc = seed()
# Purpose   : A missing plans queue is made from the seed templates/seeds/plans_road_map.md.
# Returns   : RETURN_OK; RETURN_ERROR after an [ ERROR ] line.
sub seed
{
    my $file = AAPP::Plan::queue_file();
    if ( -f $file ) {
        return RETURN_OK;
    }
    my $tpl = AAPP::Paths::template_path("seeds/$AAPP::Plan::QUEUE_FILE");
    if ( !defined $tpl || !File::Copy::copy( $tpl, $file ) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] Could not create .plans/$AAPP::Plan::QUEUE_FILE from templates/seeds/$AAPP::Plan::QUEUE_FILE." );
        return RETURN_ERROR;
    }
    return RETURN_OK;
}

1;
