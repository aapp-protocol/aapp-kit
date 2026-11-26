package AAPP::Runner::Group::Order;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK);
use AAPP::Plan ();
use AAPP::Runner ();
use AAPP::Runner::Group ();
use AAPP::Runner::Group::Add ();
use AAPP::Util ();

# 'order <gid> <pid> ( top | last | before <id> | after <id> )'
our %SPEC = (
    verb     => 'group order',
    targets  => $AAPP::Runner::Group::Add::SPEC{targets},
    keywords => { before => 'optional', after => 'optional' },
    tokens   => [qw(top last)],
    texts    => 0,
);

# Usage     : my @keys = AAPP::Runner::Group::Order->payload_keys()
# Purpose   : The result fields post-group and the group log event carry for 'order'.
# Returns   : The keys, in their order.
sub payload_keys
{
    return qw(group plan_id position);
}

# Usage     : AAPP::Runner::Group::Order->run($gid, $pid, $position...)
# Purpose   : Moves a member to a new position of '## 3. Members & Order' (top, last, before or after
#             another member); §3 renumbered and '* **Members:**' synced in one commit.
# Returns   : The result: group, plan_id, position and the new order; a refusal before any write on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $where, $anchor, $why ) = AAPP::Runner::Group::Add::position( $parsed->{keywords}, $parsed->{tokens} );
    if ( !defined $where ) {
        return AAPP::Runner::refusal("$why; see 'aapp help group'");
    }
    my ( $g_rc, $gf, $gdoc ) = AAPP::Runner::Group::group_doc( $parsed->{targets}[0] );
    if ( $g_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($gf);
    }
    my $gid = AAPP::Plan::id_of($gf);
    my $pid = 'P-' . AAPP::Util::plan_number( $parsed->{targets}[1] );
    my $before = join( ',', map { $_->{id} } $gdoc->members_order() );
    my ( $p_rc, $p_why ) = $gdoc->reorder_member( $pid, $where, $anchor );
    if ( $p_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($p_why);
    }
    my $shown = join( ' ', grep {defined} $where, $anchor );
    if ( join( ',', map { $_->{id} } $gdoc->members_order() ) eq $before ) {
        my $data = AAPP::Runner::Group::Add::fields( $gid, $pid, $shown, '', '', $gdoc );
        delete @{$data}{qw(r_num text)};
        return AAPP::Runner::Group::result( "$pid is already there in $gid; nothing changed.", $data );
    }
    my %edit  = ( kind => 'group', sub => 'order', pid => $pid, args => [ 'order', $gid, $shown ] );
    my ( $e_rc, $e_why ) = AAPP::Util::call_with_message( sub { return AAPP::Plan::edit_event( 'pre-refine', \%edit ) } );
    if ( $e_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $e_why ne '' ? $e_why : 'The pre-refine hook refused.' );
    }
    my $doc_after;
    my $w_rc = AAPP::Plan::plan_edit( $gf, sub { my ($doc) = @_; $doc_after = $doc; return ( $doc->reorder_member( $pid, $where, $anchor ) )[0] == RETURN_OK ? 1 : 0 } );
    if ( $w_rc != RETURN_OK ) {
        return AAPP::Runner::refusal("$gid could not be written.");
    }
    my ( $c_rc, $c_why ) = AAPP::Util::call_with_message( sub { return ( AAPP::Plan::edit_commit( "group(order): $pid in $gid", \%edit, 'current/' . File::Basename::basename($gf) ) )[0] } );
    if ( $c_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $c_why ne '' ? $c_why : 'The plans commit failed.' );
    }
    my $data = AAPP::Runner::Group::Add::fields( $gid, $pid, $shown, '', '', $doc_after );
    delete @{$data}{qw(r_num text)};
    return AAPP::Runner::Group::result( "📝 [Group] $pid moved in $gid ($shown).", $data );
}

1;
