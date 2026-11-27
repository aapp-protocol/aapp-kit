package AAPP::Runner::Plan::Closes;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::State  ();
use AAPP::Util   ();

# 'closes <id> ( add | remove ) <num>': an issue's id without the '#'.
our %SPEC = (
    verb    => 'plan closes',
    targets => [ $AAPP::Runner::Plan::PLAN, { name => 'action', count => 'one', check => sub { return ( $_[0] eq 'add' || $_[0] eq 'remove' ) ? 1 : 0 } }, $AAPP::Runner::Plan::ISSUE ],
    texts   => 0,
);

# Usage     : AAPP::Runner::Plan::Closes->run($id, 'add' | 'remove', $num)
# Purpose   : 'aapp plan closes': adds an active issue to the plan's '* **Also Closes:**' list (its `done`
#             closes it too), or takes one off; the issue's row is not touched. One commit.
# Returns   : The result: plan_id, also_closes, commit ('' when already listed); a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    return AAPP::Runner::Plan::outcome( sub { return closes( @{ $parsed->{targets} }, \%data ) }, 'The Also Closes list was not changed.', sub { return \%data } );
}

# Usage     : my $rc = closes($id, 'add' | 'remove', $num, \%data)
# Purpose   : The checks, the Also Closes line and its commit; %data gets plan_id, also_closes and commit.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub closes
{
    my ( $query, $how, $raw, $data ) = @_;
    my $num = AAPP::State::issue_id_body($raw);
    my $pf  = AAPP::Plan::plan_file( $query, 'closes' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my %edit = ( kind => 'closes', sub => 'closes', pid => $pid, args => [ 'closes', $raw, $how eq 'remove' ? ('remove') : () ] );
    if ( AAPP::Plan::edit_event( 'pre-refine', \%edit ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my @list = map { s/^#//r } AAPP::State::plan_also_closes($pf);
    %{$data} = ( plan_id => $pid, also_closes => [ map {"#$_"} @list ], commit => '' );
    my $what;
    if ( $how eq 'remove' ) {
        if ( !grep { $_ eq $num } @list ) {
            AAPP::Logger::print_msg( 'ERROR', "[Plan] $pid does not list #$num in its Also Closes." );
            return RETURN_FAIL;
        }
        @list = grep { $_ ne $num } @list;
        $what = "no longer closes #$num";
    } else {
        if ( grep { $_ eq $num } @list ) {
            AAPP::Logger::print_msg( 'INFO', "[Plan] $pid already closes #$num; nothing changed." );
            return RETURN_OK;
        }
        if ( !defined AAPP::State::ledger_row($num) ) {
            AAPP::Logger::print_msg( 'ERROR', "[Plan] #$num is not an active issue in ISSUES.md." );
            return RETURN_FAIL;
        }
        if ( ( AAPP::Plan::target_issue($pf) // '' ) eq $num ) {
            AAPP::Logger::print_msg( 'ERROR', "[Plan] #$num is ${pid}'s own Target Issue: 'aapp plan done' closes it already." );
            return RETURN_FAIL;
        }
        push @list, $num;
        $what = "closes #$num";
    }
    if ( AAPP::Plan::write_plan_field( $pf, 'Also Closes', join( ', ', map {"#$_"} @list ), 'Target Issue / Milestone' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my ( $rc, $sha ) = AAPP::Plan::edit_commit( "plan(refine): $pid $what", \%edit, 'current/' . File::Basename::basename($pf) );
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    %{$data} = ( plan_id => $pid, also_closes => [ map {"#$_"} @list ], commit => $sha );
    AAPP::Logger::print_msg( 'NOTICE', "📝 [Plan] $pid committed ($sha): $what" );
    return RETURN_OK;
}

1;
