package AAPP::Runner::Version;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Logger ();
use AAPP::Paths  ();

# Usage     : AAPP::Runner::Version->run()
# Purpose   : 'aapp version' (-v, --version): prints the kit's version.
# Returns   : RETURN_OK; RETURN_FAIL when an argument is given.
sub run
{
    my ( $class, @args ) = @_;
    if (@args) {
        AAPP::Logger::print_msg( 'ERROR', "Unknown option '$args[0]'. Usage: aapp version" );
        return RETURN_FAIL;
    }
    print 'aapp version ' . version() . "\n";
    return RETURN_OK;
}

# Usage     : my $v = AAPP::Runner::Version::version()
# Purpose   : The kit's version: $AAPP_VERSION (the aapp entry exports it), else the AAPP_VERSION line of
#             the kit's aapp.
# Returns   : The version text, or '' when neither gives one.
sub version
{
    return $ENV{AAPP_VERSION} if ( $ENV{AAPP_VERSION} // '' ) ne '';
    my $kit = AAPP::Paths::kit_dir() // return '';
    open( my $fh, '<:encoding(UTF-8)', "$kit/aapp" ) or return '';
    local $/;
    my $text = <$fh> // '';
    close($fh);
    return $text =~ /^AAPP_VERSION="([^"]*)"$/m ? $1 : '';
}

1;
