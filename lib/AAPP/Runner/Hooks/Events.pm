package AAPP::Runner::Hooks::Events;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Hook          ();
use AAPP::Runner        ();
use AAPP::Runner::Hooks ();
use AAPP::Util          ();

# 'events'
our %SPEC = ( verb => 'hooks events', targets => [], texts => 0 );

# Usage     : AAPP::Runner::Hooks::Events->run()
# Purpose   : 'aapp hooks events': the lifecycle events catalog; as text, the catalog.
# Returns   : The result: groups [{ key, title, events }]; a refusal for an argument.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my @groups = AAPP::Hook::catalog();
    if ( !$AAPP::Runner::global_json ) {
        AAPP::Runner::Hooks::print_catalog( \@groups );
    }
    return { rc => RETURN_OK, message => '', data => { groups => \@groups }, notices => [] };
}

1;
