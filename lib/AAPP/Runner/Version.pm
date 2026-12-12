package AAPP::Runner::Version;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::JSON   ();
use AAPP::Paths  ();
use AAPP::Runner ();
use AAPP::Util   ();

# 'version' (aliases '-v', '--version', lib/aliases.tsv)
our %SPEC = ( verb => 'version', texts => 0 );

# Usage     : AAPP::Runner::Version->run()
# Purpose   : 'aapp version': the kit's version, printed as 'aapp version <v>'.
# Returns   : The result: kit_version; a refusal for an argument.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    AAPP::JSON::set_key( \%data, 'kit_version', version() );
    if ( !$AAPP::Runner::global_json ) {
        print "aapp version $data{kit_version}\n";
    }
    return { rc => RETURN_OK, message => '', data => \%data, notices => [] };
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
