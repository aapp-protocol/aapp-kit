package AAPP::Runner::Upgrade;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Temp ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_UPSTREAM_URL);
use AAPP::Paths ();

# Usage     : AAPP::Runner::Upgrade->run()
# Purpose   : 'aapp upgrade' ('update'): clones the upstream kit ($AAPP_UPSTREAM_URL, else the default)
#             into a temporary folder and runs that kit's own installer as an upgrade, so the new
#             version installs itself; the clone is removed afterwards.
# Returns   : RETURN_OK; RETURN_FAIL when the clone fails, is not a kit, or its install fails.
sub run
{
    my ( $class, @args ) = @_;
    if (@args) {
        print STDERR "❌ Error: Unknown option '$args[0]'.\nUsage: aapp upgrade\n";
        return RETURN_FAIL;
    }
    my $url = ( $ENV{AAPP_UPSTREAM_URL} // '' ) ne '' ? $ENV{AAPP_UPSTREAM_URL} : DEFAULT_UPSTREAM_URL;
    my $tmp = File::Temp::tempdir( 'aapp-upgrade-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    print "🌐 Fetching latest AAPP release from $url...\n";
    require AAPP::Git::Remote;
    if ( ( AAPP::Git::Remote::clone( $url, $tmp, { depth => 1 } ) )[0] != RETURN_OK ) {
        print "❌ Error: Failed to clone upstream repository ($url).\n   Check your network connection and try again.\n";
        return RETURN_FAIL;
    }
    if ( !-f "$tmp/aapp" || !-d "$tmp/templates" ) {
        print "❌ Error: Upstream repository does not contain valid AAPP files.\n";
        return RETURN_FAIL;
    }
    print "🔄 Applying upgrade...\n";
    my $rc;
    {
        local $ENV{AAPP_IS_UPGRADE} = 1;
        $rc = system( "$tmp/aapp", 'install' );
    }
    if ( $rc != 0 ) {
        print "❌ Error: The upstream installer failed; the installed kit may be partly upgraded. Run 'aapp upgrade' again.\n";
        return RETURN_FAIL;
    }
    my $bin = AAPP::Paths::bin_dir();
    my $version = defined $bin ? `"$bin/aapp" version 2>/dev/null` // '' : '';
    chomp $version;
    print "\n✨ AAPP global tools successfully upgraded" . ( $version ne '' ? " ($version)" : '' ) . "!\n";
    print "➡️  Run 'aapp init' inside any project to sync it to the latest protocol.\n";
    return RETURN_OK;
}

1;
