package AAPP::Runner::Plan::Closes;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Doc::Head ();
use AAPP::Issue  ();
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
    my ( $c_rc, $message ) = closes( @{ $parsed->{targets} }, \%data );
    if ( $c_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $c_rc );
    }
    return AAPP::Runner::Plan::result( $message, \%data );
}

# Usage     : my ( $rc, $message ) = closes($id, 'add' | 'remove', $num, \%data)
# Purpose   : The checks, the Also Closes line and its commit; %data gets plan_id, also_closes and commit.
# Returns   : (RETURN_OK, message), or (RETURN_FAIL, message).
sub closes
{
    my ( $query, $how, $raw, $data ) = @_;
    my ( $b_rc, $num ) = AAPP::IssueId::issue_id_body($raw);
    if ( $b_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $num );
    }
    my ( $p_rc, $pf ) = AAPP::Plan::plan_file( $query, 'closes' );
    if ( $p_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $pf );
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my %edit = ( kind => 'closes', sub => 'closes', pid => $pid, args => [ 'closes', $raw, $how eq 'remove' ? ('remove') : () ] );
    my ( $e_rc, $e_why ) = AAPP::Plan::edit_event( 'pre-refine', \%edit );
    if ( $e_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $e_why );
    }
    my @list = map { s/^#//r } AAPP::Doc::Head->plan_doc($pf)->also_closes();
    %{$data} = ( plan_id => $pid, also_closes => [ map {"#$_"} @list ], commit => '' );
    my $what;
    if ( $how eq 'remove' ) {
        if ( !grep { $_ eq $num } @list ) {
            return ( RETURN_FAIL, "$pid does not list #$num in its Also Closes." );
        }
        @list = grep { $_ ne $num } @list;
        $what = "no longer closes #$num";
    } else {
        if ( grep { $_ eq $num } @list ) {
            return ( RETURN_OK, "$pid already closes #$num; nothing changed." );
        }
        if ( !defined AAPP::Issue::issue_row($num) ) {
            return ( RETURN_FAIL, "#$num is not an active issue in ISSUES.md." );
        }
        if ( ( AAPP::Plan::target_issue($pf) // '' ) eq $num ) {
            return ( RETURN_FAIL, "#$num is ${pid}'s own Target Issue: 'aapp plan done' closes it already." );
        }
        push @list, $num;
        $what = "closes #$num";
    }
    my ( $w_rc, $w_why ) = AAPP::Plan::write_plan_field( $pf, 'Also Closes', join( ', ', map {"#$_"} @list ) );
    if ( $w_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $w_why );
    }
    my ( $rc, $sha ) = AAPP::Plan::edit_commit( "plan(refine): $pid $what", \%edit, 'current/' . File::Basename::basename($pf) );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $sha );
    }
    %{$data} = ( plan_id => $pid, also_closes => [ map {"#$_"} @list ], commit => $sha );
    return ( RETURN_OK, "$pid committed ($sha): $what" );
}

1;
