package AAPP::Runner::Plan::Queue;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Copy ();
use AAPP::CommitEngine ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::Git::Refs ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::State  ();
use AAPP::Util   ();

# 'queue <id> [ top | normal | low | before <id> | remove ]'
our %SPEC = (
    verb     => 'plan queue',
    targets  => [$AAPP::Runner::Plan::PLAN],
    keywords => { before => 'optional' },
    tokens   => [qw(top normal low remove)],
    texts    => 0,
);

# Usage     : AAPP::Runner::Plan::Queue->run($id, [top | normal | low | before <id> | remove])
# Purpose   : 'aapp plan queue': a person places a plan in the plans queue (.plans/plans_road_map.md) at a
#             level (Normal by default) or just before another queued plan, moves it, or takes it off;
#             the queue alone is committed. `aapp status` orders the board by it.
# Returns   : The result: plan_id, level ('remove' when taken off), before, commit; a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my @given = ( sort( keys %{ $parsed->{tokens} } ), ( defined $parsed->{keywords}{before} ? ('before') : () ) );
    if ( @given > 1 ) {
        return AAPP::Runner::refusal( 'One of top, normal, low, before <id> or remove, not ' . join( ' and ', @given ) . "; see 'aapp help plan'" );
    }
    my $word = $given[0] // 'normal';
    my %data;
    my ( $q_rc, $message ) = queue( $parsed->{targets}[0], $word, $parsed->{keywords}{before}, \%data );
    if ( $q_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $q_rc );
    }
    return AAPP::Runner::Plan::result( $message, \%data );
}

# Usage     : my ( $rc, $message ) = queue($id, 'normal' | 'remove' | 'before' | ..., $before_id, \%data)
# Purpose   : The queue's new order and its commit; %data gets plan_id, level, before and commit.
# Returns   : (RETURN_OK, message), or (RETURN_FAIL or RETURN_ERROR, message).
sub queue
{
    my ( $query, $word, $before, $data ) = @_;
    my $remove = $word eq 'remove' ? 1 : 0;
    my $level  = ( $remove || $word eq 'before' ) ? 'normal' : $word;
    my ( $p_rc, $pf ) = AAPP::Plan::plan_file( $query, 'queue' );
    if ( $p_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $pf );
    }
    my $pid = AAPP::Plan::id_of($pf);
    my ( $s_rc, $s_why ) = seed();
    if ( $s_rc != RETURN_OK ) {
        return ( $s_rc, $s_why );
    }
    my @entries = AAPP::Plan::queue_entries();
    my ($old) = grep { $_->{id} eq $pid } @entries;
    my ( $subject, $said, $w_rc, $w_why );
    if ($remove) {
        if ( !defined $old ) {
            return ( RETURN_FAIL, "$pid is not queued." );
        }
        ( $subject, $said ) = ( "plan(queue): $pid removed", "$pid is off the plans queue." );
        $w_rc = AAPP::Plan::queue_prune($pid) ? RETURN_OK : RETURN_ERROR;
    } else {
        my $entry = { id => $pid, title => AAPP::Plan::title_of($pf), date => AAPP::Plan::today() };
        if ( defined $before ) {
            my ( $b_rc, $bf ) = AAPP::Plan::plan_file( $before, 'queue' );
            if ( $b_rc != RETURN_OK ) {
                return ( RETURN_FAIL, $bf );
            }
            my $bid = AAPP::Plan::id_of($bf);
            my ($at) = grep { $_->{id} eq $bid && $_->{id} ne $pid } @entries;
            if ( !defined $at ) {
                return ( RETURN_FAIL, "$bid is not queued; queue it first, or name a level." );
            }
            if ( $bid eq $pid ) {
                return ( RETURN_FAIL, "$pid cannot be queued before itself." );
            }
            $level = $at->{level};
            ( $subject, $said ) = ( "plan(queue): $pid before $bid", "$pid is queued before $bid ($level)." );
            ( $w_rc, $w_why ) = AAPP::Plan::queue_set( $entry, before => $bid );
        } else {
            if ( defined $old && $old->{level} eq $level ) {
                return ( RETURN_FAIL, "$pid is already queued ($level)." );
            }
            ( $subject, $said ) = ( "plan(queue): $pid $level", defined $old ? "$pid moved to $level in the plans queue." : "$pid is queued ($level)." );
            ( $w_rc, $w_why ) = AAPP::Plan::queue_set( $entry, $level );
        }
    }
    if ( $w_rc != RETURN_OK ) {
        return ( RETURN_ERROR, "Could not write $AAPP::Plan::QUEUE_FILE." . ( $w_why ? "\n$w_why" : '' ) );
    }
    my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( $subject, $AAPP::Plan::QUEUE_FILE );
    if ( $c_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $c_why );
    }
    AAPP::Logger::log_event( 'plan', 'queue', { id => $pid, level => $remove ? 'remove' : $level, before => $before // '' } );
    my ( undef, $sha ) = AAPP::Git::Refs::rev( 'HEAD', { dir => AAPP::State::plans_root() } );
    %{$data} = ( plan_id => $pid, level => $remove ? 'remove' : $level, before => $before // '', commit => $sha // '' );
    return ( RETURN_OK, $said );
}

# Usage     : my ( $rc, $message ) = seed()
# Purpose   : A missing plans queue is made from the seed templates/seeds/plans_road_map.md.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub seed
{
    my $file = AAPP::Paths::plans_queue( AAPP::State::plans_root() );
    if ( -f $file ) {
        return ( RETURN_OK, '' );
    }
    my ( $t_rc, $tpl ) = AAPP::Paths::template_path("seeds/$AAPP::Plan::QUEUE_FILE");
    if ( $t_rc != RETURN_OK || !File::Copy::copy( $tpl, $file ) ) {
        my $why = $t_rc != RETURN_OK ? "\n   $tpl" : '';
        return ( RETURN_ERROR, "Could not create .plans/$AAPP::Plan::QUEUE_FILE from templates/seeds/$AAPP::Plan::QUEUE_FILE.$why" );
    }
    return ( RETURN_OK, '' );
}

1;
