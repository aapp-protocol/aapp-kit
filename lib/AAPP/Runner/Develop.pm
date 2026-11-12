package AAPP::Runner::Develop;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Copy     ();
use File::Path     ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Paths           ();
use AAPP::Runner::Install ();

# The develop-only block of the pre-commit wrapper (P-34), copied from templates/pre-commit.
our $DEV_BEGIN = '# >>> aapp-pre-commit-develop (P-34) >>>';
our $DEV_END   = '# <<< aapp-pre-commit-develop (P-34) <<<';

# Usage     : AAPP::Runner::Develop->run()
# Purpose   : 'aapp develop': links the kit clone this aapp runs from into the share and bin folders,
#             so its edits are live; seeds the develop-only pre-commit engine and its wrapper block in
#             the clone's .githooks (never done by 'aapp init').
# Returns   : RETURN_OK; RETURN_FAIL for an argument, a source that is not a kit, or a failed link.
sub run
{
    my ( $class, @args ) = @_;
    if (@args) {
        print "❌ Error: Unknown option '$args[0]'.\nUsage: aapp develop\n";
        return RETURN_FAIL;
    }
    my $src   = $ENV{AAPP_SCRIPT_DIR} // '';
    my $share = AAPP::Paths::install_dir();
    my $bin   = AAPP::Paths::bin_dir();
    if ( $src eq '' || !-d "$src/templates" || !-f "$src/templates/pre-commit" || !-d "$src/lib" ) {
        print "❌ Error: AAPP development signatures (templates/ and lib/) not found in '$src'.\n"
            . "   Run 'aapp develop' from the root of an AAPP development repository (e.g., aapp-develop-kit).\n";
        return RETURN_FAIL;
    }
    if ( !defined $share || !defined $bin ) {
        print STDERR "❌ Error: No home folder is known (HOME is not set); nothing was linked.\n";
        return RETURN_FAIL;
    }
    print "🛠️  Linking AAPP Development Environment (v" . ( $ENV{AAPP_VERSION} // '' ) . ")...\n📍 Source Repository: $src\n";
    my $bin_created = -d $bin ? 0 : 1;
    File::Path::make_path( $bin, File::Basename::dirname($share) );
    print "🔗 Symlinking shared data to $share...\n";
    if ( -l $share ) { unlink($share); } elsif ( -e $share ) { File::Path::remove_tree($share); }
    print "🔧 Symlinking global binary to $bin/aapp...\n";
    unlink("$bin/aapp") if -e "$bin/aapp" || -l "$bin/aapp";
    if ( !symlink( $src, $share ) || !symlink( "$src/aapp", "$bin/aapp" ) ) {
        print STDERR "❌ Error: Cannot link the clone into $share and $bin: $!\n";
        return RETURN_FAIL;
    }
    chmod( 0755, "$src/aapp" );
    AAPP::Runner::Install::path_advice( $bin, $bin_created );
    _seed_develop_hook($src);
    print "\n✨ AAPP Development Environment Successfully Linked!\n";
    print "➡️  Binary Symlink:  $bin/aapp -> $src/aapp\n➡️  Share Symlink:   $share -> $src\n\n";
    print "Live development mode active — all local edits are immediately testable globally.\n";
    return RETURN_OK;
}

# Usage     : _seed_develop_hook($src)
# Purpose   : Copies the develop-only engine into the clone's .githooks and, when its pre-commit wrapper
#             lacks the develop block, appends the block as templates/pre-commit holds it. Both steps
#             may run again.
# Returns   : 1
sub _seed_develop_hook
{
    my ($src) = @_;
    my ( $ok, $root ) = AAPP::Paths::git_capture( '-C', $src, 'rev-parse', '--show-toplevel' );
    chomp $root;
    if ( !$ok || $root eq '' || !-d "$root/.githooks" ) {
        print STDERR "ℹ️  No .githooks/ in '$src': develop-only hook not seeded. Run 'aapp init' there, then 'aapp develop' again.\n";
        return 1;
    }
    my $engine = "$root/.githooks/aapp-pre-commit-develop";
    if ( !File::Copy::copy( "$src/templates/aapp-pre-commit-develop", $engine ) || !chmod( 0755, $engine ) ) {
        print STDERR "⚠️  Cannot seed $engine: $!\n";
        return 1;
    }
    my $wrapper = "$root/.githooks/pre-commit";
    my $text    = _read("$wrapper") // '';
    if ( -f $wrapper && index( $text, $DEV_BEGIN ) < 0 ) {
        my $block = develop_block("$src/templates/pre-commit");
        if ( !defined $block ) {
            print STDERR "⚠️  templates/pre-commit holds no develop block; $wrapper is left as it was.\n";
        } elsif ( open( my $fh, '>>:encoding(UTF-8)', $wrapper ) ) {
            print {$fh} "\n$block";
            close($fh);
        } else {
            print STDERR "⚠️  Cannot append the develop block to $wrapper: $!\n";
        }
    }
    print "🧪 Develop-only hook seeded: .githooks/aapp-pre-commit-develop (verb contract correspondence).\n";
    return 1;
}

# Usage     : my $block = develop_block($template)
# Purpose   : The develop block of a pre-commit wrapper, its marker lines included.
# Returns   : The text, ending with a newline, or undef when the file has none.
sub develop_block
{
    my ($file) = @_;
    my $text = _read($file) // return;
    return $text =~ /^(\Q$DEV_BEGIN\E\n.*?^\Q$DEV_END\E\n)/ms ? $1 : undef;
}

# Usage     : my $text = _read($file)
# Purpose   : A file's text as UTF-8.
# Returns   : The text, or undef when it cannot be read.
sub _read
{
    my ($file) = @_;
    open( my $fh, '<:encoding(UTF-8)', $file ) or return;
    local $/;
    my $text = <$fh>;
    close($fh);
    return $text;
}

1;
