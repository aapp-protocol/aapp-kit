package AAPP::Runner::Hooks::Test;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL);
use AAPP::Hook   ();
use AAPP::Logger ();
use AAPP::Runner ();
use AAPP::Util   ();

# 'test <event> [ <plan-id> ]'
our %SPEC = (
    verb    => 'hooks test',
    targets => [
        { name => 'event',   count => 'one',      check => sub { my ($e) = @_; return ( grep { $_ eq $e } AAPP::Hook::events() ) ? 1 : 0 } },
        { name => 'plan-id', count => 'optional', check => sub { return defined AAPP::Util::plan_number( $_[0] ) ? 1 : 0 } },
    ],
    texts => 0,
);

# Usage     : AAPP::Runner::Hooks::Test->stream()
# Purpose   : The handlers' output is progress: under json it goes to stderr.
# Returns   : 1
sub stream { return 1; }

# Usage     : AAPP::Runner::Hooks::Test->run(<event> [plan-id])
# Purpose   : 'aapp hooks test': runs an event's handlers as a dry run ("dry_run": true in the data,
#             AAPP_DRY_RUN=1 in each handler's environment); a warning step says a handler that ignores
#             it acts for real.
# Returns   : The result (RETURN_WARN, for that step): event, plan_id, handlers [{ handler, source, mode,
#             status }]; a refusal for an argument or when a handler refused.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $event, $plan_id ) = @{ $parsed->{targets} };
    AAPP::Logger::print_msg( RETURN_OK, "🧪 Testing lifecycle event '$event' (dry run)...", 1 );
    my ( $t_rc, $data ) = AAPP::Hook::test_hook( $event, $plan_id );
    AAPP::Logger::print_msg( RETURN_WARN, '[Hooks] Handlers ran with dry_run set; a handler that ignores it acts for real.', 1 );
    if ( $t_rc != RETURN_OK ) {
        return { rc => RETURN_FAIL, message => "Hook execution failed or rejected '$event'.", data => $data };
    }
    return { rc => RETURN_WARN, message => "✅ Hook execution succeeded for '$event'.", data => $data };
}

1;
