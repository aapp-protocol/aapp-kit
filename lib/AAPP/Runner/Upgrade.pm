package AAPP::Runner::Upgrade;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use File::Temp ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_UPSTREAM_URL);
use AAPP::JSON            ();
use AAPP::Logger          ();
use AAPP::Paths           ();
use AAPP::Runner          ();
use AAPP::Runner::Install ();
use AAPP::SystemInstall   ();
use AAPP::Util            ();

# 'upgrade' (alias 'update', lib/aliases.tsv)
our %SPEC = ( verb => 'upgrade', tokens => ['system'], texts => 0 );

# Usage     : if ( AAPP::Runner::Upgrade->stream() ) { ... }
# Purpose   : Declares the upgrade a stream: its progress lines and the installer's print as they come,
#             to stderr under json.
# Returns   : 1
sub stream { return 1; }

# Usage     : AAPP::Runner::Upgrade->run([ 'system' ])
# Purpose   : 'aapp upgrade' ('update'): clones the upstream kit ($AAPP_UPSTREAM_URL, else the default)
#             into a temporary folder and lets the new version install itself, in the home or, under sudo
#             or as root with 'system', for the system (_upgrade_system).
# Returns   : The result: url, kit_version (the installed one after the upgrade); a refusal for an argument,
#             missing rights, or when the clone fails, is not a kit, or its install fails.
sub run
{
    my ( $class, @args ) = @_;
    my ( $a_rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $a_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $t_rc, $target ) = AAPP::SystemInstall::target( 'upgrade', $parsed->{tokens}{system} );
    if ( $t_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($target);
    }
    my $url = ( $ENV{AAPP_UPSTREAM_URL} // '' ) ne '' ? $ENV{AAPP_UPSTREAM_URL} : DEFAULT_UPSTREAM_URL;
    return _upgrade_system( $url, $target->{caller} ) if $target->{system};
    my $tmp = File::Temp::tempdir( 'aapp-upgrade-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    my ( $f_rc, $why ) = _fetch( $url, $tmp );
    if ( $f_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($why);
    }
    AAPP::Logger::print_msg( RETURN_OK, 'Applying upgrade...', 1 );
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
    return _upgraded( RETURN_OK, $url, $version =~ s/^aapp version //r );
}

# Usage     : return _upgraded($rc, $url, $version)
# Purpose   : The result of an upgrade, of the home's kit or the system's.
# Returns   : The result hash.
sub _upgraded
{
    my ( $rc, $url, $version ) = @_;
    my %data;
    AAPP::JSON::set_key( \%data, 'url',         $url );
    AAPP::JSON::set_key( \%data, 'kit_version', $version );
    my $message = 'AAPP global tools successfully upgraded' . ( $version ne '' ? " (aapp version $version)" : '' ) . "!\n   Run 'aapp init' inside any project to sync it to the latest protocol.";
    return { rc => $rc, message => $message, data => \%data };
}

# Usage     : my ($rc, $why) = _fetch($url, $dir)
# Purpose   : Clones the upstream kit into an empty folder and makes sure that it is one.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub _fetch
{
    my ( $url, $dir ) = @_;
    AAPP::Logger::print_msg( RETURN_OK, "Fetching latest AAPP release from $url...", 1 );
    require AAPP::Git::Remote;
    if ( ( AAPP::Git::Remote::clone( $url, $dir, { depth => 1 } ) )[0] != RETURN_OK ) {
        return ( RETURN_FAIL, "Failed to clone upstream repository ($url). Check your network connection and try again." );
    }
    return -f "$dir/aapp" && -d "$dir/templates" ? ( RETURN_OK, '' ) : ( RETURN_FAIL, 'Upstream repository does not contain valid AAPP files.' );
}

# Usage     : return _upgrade_system($url, $caller)
# Purpose   : Upgrades the system's kit: the caller, or the kit's user without one, fetches the new kit
#             and lets its own code copy it (_fetch_into); root runs none of it and reads the new version
#             as text.
# Returns   : The result, or a refusal that leaves the installed kit as it was.
sub _upgrade_system
{
    my ( $url, $caller ) = @_;
    chdir('/');    # the folder a process stands in cannot be removed
    if ( !AAPP::Paths::system_installed() ) {
        return AAPP::Runner::refusal( 'No system install is there (' . AAPP::Paths::system_kit_dir() . "). Install one from a clone: 'sudo ./aapp install'." );
    }
    my $why = AAPP::SystemInstall::place_refusal($caller);
    return AAPP::Runner::refusal($why) if defined $why;
    ( my $rc, $why ) = AAPP::SystemInstall::install( { caller => $caller, as => $caller ? 'caller' : 'aapp', fill => sub { return _fetch_into( $url, $_[0] ); } } );
    return AAPP::Runner::refusal($why) if $rc != RETURN_OK;
    my $version = '';
    if ( open( my $fh, '<', AAPP::Paths::system_kit_dir() . '/aapp' ) ) {
        ($version) = map { /^AAPP_VERSION="([^"]*)"$/ ? $1 : () } <$fh>;
        close($fh);
    }
    return _upgraded( AAPP::Runner::Install::after_system_install($caller), $url, $version // '' );
}

# Usage     : my ($rc, $why) = _fetch_into($url, $new)
# Purpose   : Fetches the new kit into a temporary folder and runs its own copy_kit, so files new in that
#             version are not missed. Runs as the caller or the kit's user, never as root.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub _fetch_into
{
    my ( $url, $new ) = @_;
    my $tmp = File::Temp::tempdir( 'aapp-upgrade-XXXXXX', TMPDIR => 1, CLEANUP => 0 );
    chdir($tmp);
    my ( $rc, $why ) = _fetch( $url, $tmp );
    if ( $rc == RETURN_OK ) {
        delete local @ENV{qw(PERL5LIB PERL5OPT)};
        my $code = 'my ($rc, $why) = AAPP::Runner::Install::copy_kit(@ARGV); $rc == AAPP::Constants::RETURN_OK() or die "$why\n";';
        if ( system( $^X, "-I$tmp/lib", '-MAAPP::Runner::Install', '-e', $code, $tmp, $new ) != 0 ) {
            ( $rc, $why ) = ( RETURN_FAIL, 'The new kit could not be copied.' );
        }
    }
    chdir('/');
    File::Path::remove_tree($tmp);
    return ( $rc, $why );
}

1;
