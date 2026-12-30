package AAPP::Runner::Hooks::List;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Hook          ();
use AAPP::Runner        ();
use AAPP::Runner::Hooks ();
use AAPP::Util          ();

# 'list'
our %SPEC = ( verb => 'hooks list', targets => [], texts => 0 );

# Usage     : AAPP::Runner::Hooks::List->run()
# Purpose   : 'aapp hooks list': the hooks registered on this machine with their states, and the hook
#             samples; as text, the list.
# Returns   : The result: registry, hooks, local_disabled, samples; a refusal for an argument or a
#             registry that cannot be read.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $l_rc, $data ) = AAPP::Hook::hook_list();
    if ( $l_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($data);
    }
    return { rc => RETURN_OK, message => '', data => $data, view => [ AAPP::Runner::Hooks::list_view($data) ] };
}

1;
