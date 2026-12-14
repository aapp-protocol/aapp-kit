package AAPP::Runner::Upgrade;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Temp ();
use AAPP::Constants qw(RETURN_OK DEFAULT_UPSTREAM_URL);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Runner ();
use AAPP::Util   ();

# 'upgrade' (alias 'update', lib/aliases.tsv)
our %SPEC = ( verb => 'upgrade', texts => 0 );

# Usage     : if ( AAPP::Runner::Upgrade->stream() ) { ... }
# Purpose   : Declares the upgrade a stream: its progress lines and the installer's print as they come,
#             to stderr under json.
# Returns   : 1
sub stream { return 1; }

# Usage     : AAPP::Runner::Upgrade->run()
# Purpose   : 'aapp upgrade' ('update'): clones the upstream kit ($AAPP_UPSTREAM_URL, else the default)
#             into a temporary folder and runs that kit's own installer as an upgrade, so the new
#             version installs itself; the clone is removed afterwards.
# Returns   : The result: url, kit_version (the installed one after the upgrade); a refusal for an argument,
#             or when the clone fails, is not a kit, or its install fails.
sub run
{
    my ( $class, @args ) = @_;
    my ( $a_rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $a_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $url = ( $ENV{AAPP_UPSTREAM_URL} // '' ) ne '' ? $ENV{AAPP_UPSTREAM_URL} : DEFAULT_UPSTREAM_URL;
    my $tmp = File::Temp::tempdir( 'aapp-upgrade-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    AAPP::Logger::print_msg( RETURN_OK, "🌐 Fetching latest AAPP release from $url...", 1 );
    require AAPP::Git::Remote;
    if ( ( AAPP::Git::Remote::clone( $url, $tmp, { depth => 1 } ) )[0] != RETURN_OK ) {
        return AAPP::Runner::refusal("Failed to clone upstream repository ($url). Check your network connection and try again.");
    }
    if ( !-f "$tmp/aapp" || !-d "$tmp/templates" ) {
        return AAPP::Runner::refusal('Upstream repository does not contain valid AAPP files.');
    }
    AAPP::Logger::print_msg( RETURN_OK, '🔄 Applying upgrade...', 1 );
    my $rc;
    {
        local $ENV{AAPP_IS_UPGRADE} = 1;
        $rc = system( "$tmp/aapp", 'install' );
    }
    if ( $rc != 0 ) {
        return AAPP::Runner::refusal("The upstream installer failed; the installed kit may be partly upgraded. Run 'aapp upgrade' again.");
    }
    my $bin = AAPP::Paths::bin_dir();
    my $version = defined $bin ? `"$bin/aapp" version 2>/dev/null` // '' : '';
    chomp $version;
    my %data;
    AAPP::JSON::set_key( \%data, 'url',     $url );
    AAPP::JSON::set_key( \%data, 'kit_version', $version =~ s/^aapp version //r );
    my $message = '✨ AAPP global tools successfully upgraded' . ( $version ne '' ? " ($version)" : '' ) . "!\n   ➡️  Run 'aapp init' inside any project to sync it to the latest protocol.";
    return { rc => RETURN_OK, message => $message, data => \%data };
}

1;
