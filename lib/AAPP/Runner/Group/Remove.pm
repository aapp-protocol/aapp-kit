package AAPP::Runner::Group::Remove;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK);
use AAPP::Doc::Head ();
use AAPP::Implemented ();
use AAPP::Plan ();
use AAPP::Runner ();
use AAPP::Runner::Group ();
use AAPP::Runner::Group::Add ();
use AAPP::State ();
use AAPP::Util ();

# 'remove <gid> <pid>'
our %SPEC = (
    verb    => 'group remove',
    targets => $AAPP::Runner::Group::Add::SPEC{targets},
    texts   => 0,
);

# Usage     : my @keys = AAPP::Runner::Group::Remove->payload_keys()
# Purpose   : The result fields post-group and the group log event carry for 'remove'.
# Returns   : The keys, in their order.
sub payload_keys
{
    return qw(group plan_id);
}

# Usage     : AAPP::Runner::Group::Remove->run($gid, $pid)
# Purpose   : A member not started leaves the group: its Group field, the group's Members field and its
#             '## 3. Members & Order' line go in one commit.
# Returns   : The result: group, plan_id and the new order; a refusal before any write on error; a plan not
#             in the group: nothing changes.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $g_rc, $gf, $gdoc ) = AAPP::Runner::Group::group_doc( $parsed->{targets}[0] );
    if ( $g_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $gf, $g_rc );
    }
    my $gid = AAPP::Plan::id_of($gf);
    my $pid = 'P-' . AAPP::Util::plan_number( $parsed->{targets}[1] );
    my $pf  = AAPP::Plan::member_file($pid);
    if ( !defined $pf ) {
        return AAPP::Runner::refusal("No plan $pid in .plans/current/.");
    }
    my $listed = grep { $_ eq $pid } ( map { $_->{id} } $gdoc->members_order() ), $gdoc->header_members();
    my $pdoc = AAPP::Doc::Head->plan_doc($pf);
    if ( ( $pdoc->header('Group') // '' ) ne $gid && !$listed ) {
        my $data = AAPP::Runner::Group::Add::fields( $gid, $pid, '', '', '', $gdoc );
        delete @{$data}{qw(position r_num text)};
        return AAPP::Runner::Group::result( "$pid is not in $gid; nothing changed.", $data );
    }
    if ( $pdoc->in_flight() ) {
        return AAPP::Runner::refusal("$pid is already started; its group can no longer change.");
    }
    my %edit = ( kind => 'group', sub => 'remove', pid => $pid, args => [ 'remove', $gid ] );
    my ( $e_rc, $e_why ) = AAPP::Plan::edit_event( 'pre-refine', \%edit );
    if ( $e_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($e_why);
    }
    my ( $w_rc, $w_why ) = AAPP::Plan::write_plan_field( $pf, 'Group', '' );
    ( $w_rc, $w_why ) = AAPP::Plan::set_member( $gf, $pid, 'remove' ) if $w_rc == RETURN_OK;
    if ( $w_rc != RETURN_OK ) {
        return AAPP::Runner::refusal("$w_why\n$pid or $gid could not be written.");
    }
    my @paths = map { 'current/' . File::Basename::basename($_) } $pf, $gf;
    my $change = AAPP::Implemented::implemented_sync( $gf, 'group remove' );
    my ( $c_rc, $c_why ) = AAPP::Plan::edit_commit( "group(remove): $pid from $gid", \%edit, @paths );
    if ( $c_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($c_why);
    }
    AAPP::Implemented::dispatch($change);
    my ( undef, undef, $after ) = AAPP::Runner::Group::group_doc($gid);
    my $data = AAPP::Runner::Group::Add::fields( $gid, $pid, '', '', '', $after );
    delete @{$data}{qw(position r_num text)};
    return AAPP::Runner::Group::result( AAPP::Implemented::note( "$pid removed from $gid.", $change ), $data );
}

1;
