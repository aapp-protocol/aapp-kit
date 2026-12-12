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
# Purpose   : 'aapp hooks list': the registered hooks and git config overrides with their states, and the
#             hook samples; as text, the list.
# Returns   : The result: registry, hooks, local, local_disabled, samples; a refusal for an argument.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $data = AAPP::Hook::hook_list();
    if ( !$AAPP::Runner::global_json ) {
        AAPP::Runner::Hooks::print_list($data);
    }
    return { rc => RETURN_OK, message => '', data => $data, notices => [] };
}

1;
