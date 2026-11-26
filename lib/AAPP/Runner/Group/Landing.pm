package AAPP::Runner::Group::Landing;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK);
use AAPP::Doc::Group ();
use AAPP::Plan ();
use AAPP::Runner ();
use AAPP::Runner::Group ();
use AAPP::State ();
use AAPP::Util ();

# 'landing <gid> ( feature | parent )'
our %SPEC = (
    verb     => 'group landing',
    targets  => [$AAPP::Runner::Group::GROUP_ID],
    keywords => {},
    tokens   => [@AAPP::Doc::Group::LANDINGS],
    texts    => 0,
);

# The statuses (by name) a group's landing may still change in: before it is frozen.
our @OPEN_STATUSES = ( 'Under Review', 'Refining' );

# Usage     : my @keys = AAPP::Runner::Group::Landing->payload_keys()
# Purpose   : The result fields post-group and the group log event carry for 'landing'.
# Returns   : The keys, in their order.
sub payload_keys
{
    return qw(group landing);
}

# Usage     : AAPP::Runner::Group::Landing->run($gid, $value)
# Purpose   : Sets where a group's members start and land, its '* **Landing:**' field (feature or
#             parent), before the group is frozen; the group plan alone in one commit.
# Returns   : The result: group and landing; a refusal before any write on error; the value already
#             set: nothing changes.
sub run
{
    my ( $class, @args ) = @_;
    my $values = join( ', ', @AAPP::Doc::Group::LANDINGS );
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal("$parsed; the landing is one of: $values");
    }
    my @given = grep { $parsed->{tokens}{$_} } @AAPP::Doc::Group::LANDINGS;
    if ( @given != 1 ) {
        return AAPP::Runner::refusal("Give one landing, one of: $values; see 'aapp help group'");
    }
    my $value = $given[0];
    my ( $g_rc, $gf, $gdoc ) = AAPP::Runner::Group::group_doc( $parsed->{targets}[0] );
    if ( $g_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($gf);
    }
    my $gid    = AAPP::Plan::id_of($gf);
    my $status = AAPP::Runner::Group::status_name( $gdoc->field('Status') );
    if ( !grep { $_ eq $status } @OPEN_STATUSES ) {
        return AAPP::Runner::refusal("$gid is $status; its landing is set before freeze. Send it back to Refining (its Status to 📝 Refining, 'aapp plan commit $gid'), then run 'aapp group landing $gid $value' again.");
    }
    my %data = ( group => $gid, landing => $value );
    if ( AAPP::State::group_landing($gf) eq $value && defined $gdoc->field('Landing') ) {
        return AAPP::Runner::Group::result( "$gid already lands on $value; nothing changed.", \%data );
    }
    my %edit = ( kind => 'group', sub => 'landing', pid => $gid, args => [ 'landing', $gid, $value ] );
    my ( $e_rc, $e_why ) = AAPP::Util::call_with_message( sub { return AAPP::Plan::edit_event( 'pre-refine', \%edit ) } );
    if ( $e_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $e_why ne '' ? $e_why : 'The pre-refine hook refused.' );
    }
    my $w_rc = AAPP::Plan::plan_edit( $gf, sub { my ($doc) = @_; return $doc->set_field( 'Landing', $value ) } );
    if ( $w_rc != RETURN_OK ) {
        return AAPP::Runner::refusal("$gid could not be written.");
    }
    my ( $c_rc, $c_why ) = AAPP::Util::call_with_message( sub { return ( AAPP::Plan::edit_commit( "group(landing): $gid $value", \%edit, 'current/' . File::Basename::basename($gf) ) )[0] } );
    if ( $c_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $c_why ne '' ? $c_why : 'The plans commit failed.' );
    }
    return AAPP::Runner::Group::result( "📝 [Group] $gid lands on $value.", \%data );
}

1;
