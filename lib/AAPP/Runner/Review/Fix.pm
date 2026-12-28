package AAPP::Runner::Review::Fix;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::CommitEngine ();
use AAPP::Implemented ();
use AAPP::Logger ();
use AAPP::Review ();
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::Util   ();

# The states each form starts from.
our %NEEDS = ( task => ['open'], done => ['planned'], decline => [ 'open', 'planned' ] );

# 'fix <id> F<n> "<task>"', 'fix done <id> F<n>', 'fix decline <id> F<n> "<reason>"': one spec per form,
# the action ('done', 'decline') before its target.
our %SPECS = map {
    my ( $action, $texts ) = @{$_};
    ( $action => { verb => 'review fix', targets => [ { name => 'id', count => 'one' }, { name => 'F<n>', count => 'one' } ], texts => $texts } )
} ( [ task => 1 ], [ done => 0 ], [ decline => 1 ] );

# Usage     : AAPP::Runner::Review::Fix->run($id, 'F<n>', "<task>") | run('done', $id, 'F<n>') | run('decline', $id, 'F<n>', "<reason>")
# Purpose   : The implementer's answer to a finding, from the plan's own checkout: a task in §8 (planned),
#             the task ticked (done), or the finding declined with a reason; one plans commit each.
# Returns   : The result: plan_id, finding, state; a refusal on error (RETURN_NOT_FOUND for an unknown plan).
sub run
{
    my ( $class, @args ) = @_;
    my $action = 'task';
    if ( @args && ( $args[0] eq 'done' || $args[0] eq 'decline' ) ) {
        $action = shift(@args);
    }
    if ( $action ne 'done' && @args > 2 && $args[-1] =~ /^\s*$/ ) {
        return AAPP::Runner::refusal( $action eq 'task' ? 'A fix needs its task.' : 'Declining a finding needs its reason.' );
    }
    my ( $rc, $parsed ) = AAPP::Util::args_read( $SPECS{$action}, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    ( $rc, my $message ) = answer( $action, @{ $parsed->{targets} }, $parsed->{texts}[0], \%data );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $rc );
    }
    return AAPP::Runner::Plan::result( $message, \%data );
}

# Usage     : my ($rc, $message) = answer('task' | 'done' | 'decline', $id, 'F<n>', $text, \%data)
# Purpose   : The answer written and committed; %data gets plan_id, finding and state.
# Returns   : (RETURN_OK, $message); (RETURN_FAIL or RETURN_ERROR, $message); RETURN_NOT_FOUND for an unknown plan.
sub answer
{
    my ( $action, $id, $label, $text, $data ) = @_;
    my $wants_text = $action ne 'done';
    my ( $rc, $plan ) = AAPP::Review::plan($id);
    if ( $rc != RETURN_OK ) {
        return ( $rc, $plan );
    }
    my ( $i_rc, $i_why ) = AAPP::Review::implementing($plan);
    if ( $i_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $i_why );
    }
    my ( $own, $owner ) = AAPP::Review::owner($plan);
    if ( !$own ) {
        return ( RETURN_FAIL, "$plan->{id} is in development; only $owner answers its review." );
    }
    my $finding = AAPP::Review::finding( $plan->{file}, $label );
    if ( !defined $finding ) {
        return ( RETURN_FAIL, "$label is not a finding of $plan->{id}." );
    }
    my $n = $finding->{n};
    if ( !grep { $finding->{state} eq $_ } @{ $NEEDS{$action} } ) {
        return ( RETURN_FAIL, "F$n is $finding->{state}: 'fix" . ( $action eq 'task' ? '' : " $action" ) . "' needs a finding that is " . join( ' or ', @{ $NEEDS{$action} } ) . '.' );
    }
    if ($wants_text) {
        $text = $text =~ s/\s+/ /gr =~ s/^ | $//gr;
        if ( $text eq '' ) {
            return ( RETURN_FAIL, $action eq 'task' ? 'A fix needs its task.' : 'Declining a finding needs its reason.' );
        }
    }
    my $early = $action eq 'task' ? undef : AAPP::Implemented::closing_refusal( $plan->{file}, finding => $n );
    if ( defined $early ) {
        return ( RETURN_FAIL, $early );
    }
    my ( $ok, $state );
    if ( $action eq 'task' ) {
        $ok    = AAPP::Review::add_task( $plan, $n, $text ) && AAPP::Review::set_state( $plan, $n, 'planned' );
        $state = 'planned';
    } elsif ( $action eq 'done' ) {
        my ($task) = grep { $_->{n} == $n } AAPP::Review::tasks( $plan->{file} );
        my ( $landed, $why ) = AAPP::Review::amendment_landed( $plan, $finding, $task ? $task->{task} : '' );
        if ( !$landed ) {
            return ( RETURN_FAIL, "F$n cannot be done yet: $why." );
        }
        $ok    = AAPP::Review::tick( $plan, $n ) && AAPP::Review::set_state( $plan, $n, 'done' );
        $state = 'done';
    } else {
        $ok    = AAPP::Review::set_state( $plan, $n, "declined: $text" );
        $state = 'declined';
    }
    if ( !$ok ) {
        return ( RETURN_ERROR, 'The finding was not answered.' );
    }
    my $change = AAPP::Implemented::implemented_sync( $plan->{file}, 'review fix' );
    ( $rc, my $c_why ) = AAPP::CommitEngine::plans_commit( "plan(review): $plan->{id} F$n $state", $plan->{rel} );
    if ( $rc != RETURN_OK ) {
        return ( $rc, $c_why );
    }
    AAPP::Implemented::dispatch($change);
    AAPP::Logger::log_event( 'review', 'fix', { plan_id => "$plan->{id}", finding => "F$n", action => $action } );
    %{$data} = ( plan_id => "$plan->{id}", finding => "F$n", state => $state );
    return ( RETURN_OK, AAPP::Implemented::note( "F$n on $plan->{id} is $state.", $change ) );
}

1;
