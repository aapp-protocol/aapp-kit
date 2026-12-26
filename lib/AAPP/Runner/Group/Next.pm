package AAPP::Runner::Group::Next;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::JSON ();
use AAPP::Runner ();
use AAPP::Runner::Group ();
use AAPP::Util ();

# 'next <gid>'
our %SPEC = (
    verb    => 'group next',
    targets => [$AAPP::Runner::Group::GROUP_ID],
    texts   => 0,
);

# Usage     : AAPP::Runner::Group::Next->run($gid)
# Purpose   : The group's next member: the first in §3 order not started, not blocked, not missing.
# Returns   : The result: group and next (id, slug, title, status; empty when none is left); a refusal
#             on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $g_rc, $file, $doc ) = AAPP::Runner::Group::group_doc( $parsed->{targets}[0] );
    if ( $g_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $file, $g_rc );
    }
    my $gid  = $doc->header('Plan ID') // '';
    my $next = AAPP::Runner::Group::next_member( AAPP::Runner::Group::member_board($doc) );
    my %data;
    AAPP::JSON::set_key( \%data, 'group', $gid );
    my %member;
    if ($next) {
        AAPP::JSON::set_key( \%member, $_, $_ eq 'status' ? $next->{status_name} : $next->{$_} ) foreach qw(id slug title status);
    }
    AAPP::JSON::set_key( \%data, 'next', $next ? \%member : '' );
    my $message = $next ? "Next in $gid: $next->{id} ($next->{slug}), $next->{status_name}." : "No member of $gid is left to start.";
    return AAPP::Runner::Group::result( $message, \%data );
}

1;
