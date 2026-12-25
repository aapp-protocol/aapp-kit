package AAPP::Runner::Plan::Block;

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

# 'block <id> <num>': an issue's id without the '#', a number or a tracker's key (101, PROJ-101).
our %SPEC = (
    verb    => 'plan block',
    targets => [ $AAPP::Runner::Plan::PLAN, $AAPP::Runner::Plan::ISSUE ],
    texts   => 0,
);

# Usage     : AAPP::Runner::Plan::Block->run($id, $num)
# Purpose   : 'aapp plan block': the plan waits for an active issue: its Status becomes 🟥 BLOCKED and the
#             issue joins its '* **Blocked On:**' line (the status it had is kept there), one commit.
# Returns   : The result: plan_id, issue, commit ('' when already blocked on it); a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    my ( $b_rc, $message ) = block( @{ $parsed->{targets} }, \%data );
    if ( $b_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $b_rc );
    }
    return AAPP::Runner::Plan::result( $message, \%data );
}

# Usage     : my ( $rc, $message ) = block($id, $num, \%data)
# Purpose   : The checks, the Blocked On line and its commit; %data gets plan_id, issue and commit.
# Returns   : (RETURN_OK, message), or (RETURN_FAIL, message).
sub block
{
    my ( $query, $raw, $data ) = @_;
    my ( $b_rc, $num ) = AAPP::IssueId::issue_id_body($raw);
    if ( $b_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $num );
    }
    my ( $p_rc, $pf ) = AAPP::Plan::plan_file( $query, 'block' );
    if ( $p_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $pf );
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my %edit = ( kind => 'blocked', sub => 'blocked', pid => $pid, args => [ 'blocked', $raw ] );
    my ( $e_rc, $e_why ) = AAPP::Plan::edit_event( 'pre-refine', \%edit );
    if ( $e_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $e_why );
    }
    my $subject = "plan(block): $pid on #$num";
    my ( $s_rc, $s_why ) = AAPP::Plan::check_subject( $subject, "on #$num" );
    if ( $s_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $s_why );
    }
    if ( !defined AAPP::Issue::issue_row($num) ) {
        return ( RETURN_FAIL, "#$num is not an active issue in ISSUES.md." );
    }
    %{$data} = ( plan_id => $pid, issue => "#$num", commit => '' );
    my ($ids) = AAPP::Issue::blocked_on_parse( AAPP::Doc::Head->plan_doc($pf)->header('Blocked On') // '' );
    if ( grep { $_ eq "#$num" } @{$ids} ) {
        return ( RETURN_OK, "$pid is already blocked on #$num; nothing changed." );
    }
    ( $s_rc, $s_why ) = AAPP::Issue::plan_block_on( $pf, $num );
    if ( $s_rc != RETURN_OK ) {
        return ( RETURN_FAIL, 'Could not write the BLOCKED status into current/' . File::Basename::basename($pf) . ".\n   $s_why" );
    }
    AAPP::Util::forget($pf);
    my ( $rc, $sha ) = AAPP::Plan::edit_commit( $subject, \%edit, 'current/' . File::Basename::basename($pf) );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $sha );
    }
    $data->{commit} = $sha;
    return ( RETURN_OK, "$pid committed ($sha): blocked on #$num" );
}

1;
