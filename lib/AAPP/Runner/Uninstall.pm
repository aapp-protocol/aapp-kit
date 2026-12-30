package AAPP::Runner::Uninstall;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN);
use AAPP::Paths  ();
use AAPP::Runner ();
use AAPP::Util   ();
# Loaded now: uninstall removes the installed kit's lib/ before it asks git where the hooks are, and
# before its result is rendered.
use AAPP::Git      ();
use AAPP::JSON     ();
use AAPP::KitFiles ();
use AAPP::Logger   ();
use AAPP::SystemInstall ();

# 'uninstall'
our %SPEC = ( verb => 'uninstall', tokens => ['system'], texts => 0 );

# The executables an install puts into the bin folder, the current one and two retired names.
our @BINARIES = qw(aapp aapp-init aapp-install);

# The develop-only block of the pre-commit wrapper (P-34).
our $DEV_BEGIN = '# >>> aapp-pre-commit-develop (P-34) >>>';
our $DEV_END   = '# <<< aapp-pre-commit-develop (P-34) <<<';

# Usage     : AAPP::Runner::Uninstall->run([ 'system' ])
# Purpose   : 'aapp uninstall': removes the home's executable and kit, and inside a repository its
#             develop-only pre-commit engine and wrapper block; shell rc files are left as they are. Under
#             sudo, or as root with 'system', the system's kit (_uninstall_system).
# Returns   : The result: removed (the paths removed), develop_hook (whether the develop-only hook went);
#             a refusal for an argument, missing rights, or when no home is known.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $t_rc, $target ) = AAPP::SystemInstall::target( 'uninstall', $parsed->{tokens}{system} );
    if ( $t_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($target);
    }
    return _uninstall_system( $target->{caller} ) if $target->{system};
    my $share = AAPP::Paths::install_dir();
    my $bin   = AAPP::Paths::bin_dir();
    if ( !defined $share || !defined $bin ) {
        return AAPP::Runner::refusal('No home folder is known (HOME is not set); nothing was removed.');
    }
    AAPP::Logger::print_msg( RETURN_OK, 'Uninstalling AAPP global tools...', 1 );
    my @removed;
    foreach my $path ( map {"$bin/$_"} @BINARIES ) {
        next if !-e $path && !-l $path;
        unlink($path);
        AAPP::Logger::print_msg( RETURN_OK, "   • Removed $path", 1 );
        push @removed, $path;
    }
    if ( -l $share ) {
        unlink($share);
        AAPP::Logger::print_msg( RETURN_OK, "   • Removed $share", 1 );
        push @removed, $share;
    } elsif ( -e $share ) {
        File::Path::remove_tree($share);
        AAPP::Logger::print_msg( RETURN_OK, "   • Removed $share", 1 );
        push @removed, $share;
    }
    my ( $answer, $hook ) = _remove_develop_hook();
    my $message = ( @removed || $hook )
        ? "Uninstallation complete.\n   Note: Any PATH export lines added to your shell rc file were left untouched."
        : "No AAPP installation found in $bin or $share.";
    return _uninstalled( $answer, $message, \@removed, $hook );
}

# Usage     : return _uninstalled($rc, $message, \@removed, $hook)
# Purpose   : The result of an uninstall, of the home's kit or the system's.
# Returns   : The result hash.
sub _uninstalled
{
    my ( $rc, $message, $removed, $hook ) = @_;
    my %data;
    AAPP::JSON::set_key( \%data, 'removed',      $removed );
    AAPP::JSON::set_key( \%data, 'develop_hook', $hook ? $AAPP::JSON::true : $AAPP::JSON::false );
    return { rc => $rc, message => $message, data => \%data };
}

# Usage     : return _uninstall_system($caller)
# Purpose   : Removes the system's kit and its link (AAPP::SystemInstall::uninstall); no project is
#             touched, and the user the kit belonged to stays.
# Returns   : The result, or a refusal.
sub _uninstall_system
{
    my ($caller) = @_;
    chdir('/');    # the folder a process stands in cannot be removed
    AAPP::Logger::print_msg( RETURN_OK, "Uninstalling the system's AAPP kit...", 1 );
    my ( $rc, $removed ) = AAPP::SystemInstall::uninstall($caller);
    return AAPP::Runner::refusal($removed) if $rc != RETURN_OK;
    AAPP::Logger::print_msg( RETURN_OK, "   • Removed $_", 1 ) foreach @{$removed};
    my $message = @{$removed} ? "Uninstallation complete.\n   The user 'aapp' was kept." : 'No system install found in ' . AAPP::Paths::system_kit_dir() . '.';
    my $logs = AAPP::Paths::sys_log_dir();
    $message .= "\n   The logs were kept: $logs" if -d $logs;
    return _uninstalled( RETURN_OK, $message, $removed, 0 );
}

# Usage     : if ( AAPP::Runner::Uninstall->stream() ) { ... }
# Purpose   : Declares the removal a stream: its progress lines print as they come, to stderr under json.
# Returns   : 1
sub stream { return 1; }

# Usage     : my ($rc, $removed) = _remove_develop_hook()
# Purpose   : Inside a repository, removes the develop-only pre-commit engine and the wrapper's develop
#             block, each removal a step. The uninstaller keeps no record of other repositories, so only
#             this one is cleaned.
# Returns   : (RETURN_OK or RETURN_WARN after a warning step, 1 when something was removed else 0).
sub _remove_develop_hook
{
    my ( $ok, $common ) = AAPP::Git::common_dir();
    return ( RETURN_OK, 0 ) if $ok != RETURN_OK;
    my $root    = $common =~ s{/[^/]+/*$}{}r;
    my $dev     = "$root/.githooks/$AAPP::KitFiles::DEVELOP_ENGINE";
    my $wrapper = "$root/.githooks/pre-commit";
    my $removed = 0;
    if ( AAPP::KitFiles::remove($dev) ) {
        AAPP::Logger::print_msg( RETURN_OK, "   • Removed $dev", 1 );
        $removed = 1;
    }
    return ( RETURN_OK, $removed ) if !-f $wrapper;
    my $in;
    if ( !open( $in, '<:encoding(UTF-8)', $wrapper ) ) {
        AAPP::Logger::print_msg( RETURN_WARN, "Cannot read $wrapper ($!); its develop-only block, if any, is left.", 1 );
        return ( RETURN_WARN, $removed );
    }
    my @lines = <$in>;
    close($in);
    return ( RETURN_OK, $removed ) if !grep { $_ eq "$DEV_BEGIN\n" } @lines;
    my ( $skip, @keep ) = (0);
    foreach my $line (@lines) {
        if ( $line eq "$DEV_BEGIN\n" ) { $skip = 1; next; }
        if ( $skip && $line eq "$DEV_END\n" ) { $skip = 0; next; }
        push @keep, $line if !$skip;
    }
    # Written in place, so the wrapper keeps its mode.
    my $out;
    if ( !open( $out, '>:encoding(UTF-8)', $wrapper ) || !print( {$out} @keep ) || !close($out) ) {
        AAPP::Logger::print_msg( RETURN_WARN, "Cannot write $wrapper ($!); remove its develop-only block by hand.", 1 );
        return ( RETURN_WARN, $removed );
    }
    AAPP::Logger::print_msg( RETURN_OK, "   • Removed develop-only block from $wrapper", 1 );
    return ( RETURN_OK, 1 );
}

1;
