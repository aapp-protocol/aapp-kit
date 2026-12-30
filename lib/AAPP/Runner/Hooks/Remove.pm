package AAPP::Runner::Hooks::Remove;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Hook          ();
use AAPP::Runner        ();
use AAPP::Runner::Hooks ();
use AAPP::Util          ();

# 'remove <path> event <event>'
our %SPEC = (
    verb     => 'hooks remove',
    targets  => [ { name => 'path', count => 'one', check => sub { return ( $_[0] // '' ) ne '' ? 1 : 0; } } ],
    keywords => { event => 'optional' },
    texts    => 0,
);

# Usage     : AAPP::Runner::Hooks::Remove->run( <path>, 'event', <event> )
# Purpose   : 'aapp hooks remove': takes a hook out of the team's registry (committed) and off this
#             machine; a 'local' one off this machine only. The script itself stays.
# Returns   : The result: removed [{ event, path }], committed; a refusal, which writes nothing.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    return AAPP::Runner::refusal($parsed) if $rc != RETURN_OK;
    my $event = $parsed->{keywords}{event};
    ( $rc, my $why ) = AAPP::Runner::Hooks::event_check($event);
    return AAPP::Runner::refusal("$why; see 'aapp help hooks'") if $rc != RETURN_OK;
    $why = AAPP::Runner::Hooks::root_missing( 'remove', @args );
    return AAPP::Runner::refusal($why) if defined $why;
    ( $rc, my $done ) = AAPP::Hook::register( sub { return AAPP::Hook::remove_hook( $parsed->{targets}[0], $event ); } );
    return AAPP::Runner::refusal($done) if $rc != RETURN_OK;

    my $message = "Removed from this machine: $event  $done->{take}[0]{path}";
    $message .= "\n   Committed in $AAPP::Hook::TEAM_REGISTRY." if $done->{committed};
    return { rc => RETURN_OK, message => $message, data => AAPP::Runner::Hooks::change_data( 'removed', $done->{take}, $done->{committed} ) };
}

1;
