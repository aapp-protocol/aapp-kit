package AAPP::Runner::Test;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_FAIL);
use AAPP::Logger    ();
use AAPP::Paths     ();
use AAPP::Tests     ();

# Usage     : AAPP::Runner::Test->run([list] [strict] [quiet] [bail] [jobs <n>] [help] [verb [name…] | suite…])
# Purpose   : 'aapp test': runs the kit's Perl test suites under t/ (never the current repository's)
#             through AAPP::Tests.
# Returns   : RETURN_OK when every selected test passed or was skipped; RETURN_FAIL otherwise.
sub run
{
    my ( $class, @args ) = @_;
    my $kit = $ENV{AAPP_BASE} || AAPP::Paths::kit_dir();
    if ( !-d "$kit/t" ) {
        AAPP::Logger::print_msg( 'ERROR', "[Test Runner] No test directory '$kit/t'." );
        return RETURN_FAIL;
    }
    if ($AAPP::Logger::quiet) {
        $AAPP::Logger::quiet = 0;
        unshift @args, 'quiet';
    }
    return AAPP::Tests->new( kit => $kit )->run_cli(@args);
}

1;
