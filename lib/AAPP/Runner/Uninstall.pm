package AAPP::Runner::Uninstall;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Paths ();
# Loaded now: uninstall removes the installed kit's lib/ before it asks git where the hooks are.
use AAPP::Git ();

# The executables an install puts into the bin folder, the current one and two retired names.
our @BINARIES = qw(aapp aapp-init aapp-install);

# The develop-only block of the pre-commit wrapper (P-34).
our $DEV_BEGIN = '# >>> aapp-pre-commit-develop (P-34) >>>';
our $DEV_END   = '# <<< aapp-pre-commit-develop (P-34) <<<';

# Usage     : AAPP::Runner::Uninstall->run()
# Purpose   : 'aapp uninstall': removes the aapp executable from the bin folder and the installed kit;
#             inside a repository also its develop-only pre-commit engine and wrapper block. Shell rc
#             files are left as they are.
# Returns   : RETURN_OK; RETURN_FAIL for an argument or when no home is known.
sub run
{
    my ( $class, @args ) = @_;
    if (@args) {
        print STDERR "❌ Error: Unknown option '$args[0]'.\nUsage: aapp uninstall\n";
        return RETURN_FAIL;
    }
    my $share = AAPP::Paths::install_dir();
    my $bin   = AAPP::Paths::bin_dir();
    if ( !defined $share || !defined $bin ) {
        print STDERR "❌ Error: No home folder is known (HOME is not set); nothing was removed.\n";
        return RETURN_FAIL;
    }
    print "🗑️  Uninstalling AAPP global tools...\n";
    my $removed = 0;
    foreach my $path ( map {"$bin/$_"} @BINARIES ) {
        next if !-e $path && !-l $path;
        unlink($path);
        print "   • Removed $path\n";
        $removed = 1;
    }
    if ( -l $share ) {
        unlink($share);
        print "   • Removed $share\n";
        $removed = 1;
    } elsif ( -e $share ) {
        File::Path::remove_tree($share);
        print "   • Removed $share\n";
        $removed = 1;
    }
    $removed = 1 if _remove_develop_hook();
    if ($removed) {
        print "✨ Uninstallation complete.\n";
        print "ℹ️  Note: Any PATH export lines added to your shell rc file were left untouched.\n";
    } else {
        print "ℹ️  No AAPP installation found in $bin or $share.\n";
    }
    return RETURN_OK;
}

# Usage     : my $removed = _remove_develop_hook()
# Purpose   : Inside a repository, removes the develop-only pre-commit engine and the wrapper's develop
#             block. The uninstaller keeps no record of other repositories, so only this one is cleaned.
# Returns   : 1 when something was removed, else 0.
sub _remove_develop_hook
{
    my ( $ok, $common ) = AAPP::Git::common_dir();
    return 0 if $ok != RETURN_OK;
    my $root    = $common =~ s{/[^/]+/*$}{}r;
    my $dev     = "$root/.githooks/aapp-pre-commit-develop";
    my $wrapper = "$root/.githooks/pre-commit";
    my $removed = 0;
    if ( -f $dev ) {
        unlink($dev);
        print "   • Removed $dev\n";
        $removed = 1;
    }
    return $removed if !-f $wrapper;
    my $in;
    if ( !open( $in, '<:encoding(UTF-8)', $wrapper ) ) {
        print STDERR "⚠️  Cannot read $wrapper ($!); its develop-only block, if any, is left.\n";
        return $removed;
    }
    my @lines = <$in>;
    close($in);
    return $removed if !grep { $_ eq "$DEV_BEGIN\n" } @lines;
    my ( $skip, @keep ) = (0);
    foreach my $line (@lines) {
        if ( $line eq "$DEV_BEGIN\n" ) { $skip = 1; next; }
        if ( $skip && $line eq "$DEV_END\n" ) { $skip = 0; next; }
        push @keep, $line if !$skip;
    }
    # Written in place, so the wrapper keeps its mode.
    my $out;
    if ( !open( $out, '>:encoding(UTF-8)', $wrapper ) || !print( {$out} @keep ) || !close($out) ) {
        print STDERR "⚠️  Cannot write $wrapper ($!); remove its develop-only block by hand.\n";
        return $removed;
    }
    print "   • Removed develop-only block from $wrapper\n";
    return 1;
}

1;
