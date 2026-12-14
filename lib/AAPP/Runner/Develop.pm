package AAPP::Runner::Develop;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Copy     ();
use File::Path     ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL);
use AAPP::JSON            ();
use AAPP::Logger          ();
use AAPP::Paths           ();
use AAPP::Runner          ();
use AAPP::Runner::Install ();
use AAPP::Util            ();

# 'develop'
our %SPEC = ( verb => 'develop', texts => 0 );

# The develop-only block of the pre-commit wrapper (P-34), copied from templates/pre-commit.
our $DEV_BEGIN = '# >>> aapp-pre-commit-develop (P-34) >>>';
our $DEV_END   = '# <<< aapp-pre-commit-develop (P-34) <<<';

# Usage     : if ( AAPP::Runner::Develop->stream() ) { ... }
# Purpose   : Declares the linking a stream: its progress lines print as they come, to stderr under json.
# Returns   : 1
sub stream { return 1; }

# Usage     : AAPP::Runner::Develop->run()
# Purpose   : 'aapp develop': links the kit clone this aapp runs from into the share and bin folders,
#             so its edits are live; seeds the develop-only pre-commit engine and its wrapper block in
#             the clone's .githooks (never done by 'aapp init').
# Returns   : The result: the links it made (link, target); a refusal for an argument, a source that is
#             not a kit, or a failed link.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $src   = $ENV{AAPP_SCRIPT_DIR} // '';
    my $share = AAPP::Paths::install_dir();
    my $bin   = AAPP::Paths::bin_dir();
    if ( $src eq '' || !-d "$src/templates" || !-f "$src/templates/pre-commit" || !-d "$src/lib" ) {
        return AAPP::Runner::refusal( "AAPP development signatures (templates/ and lib/) not found in '$src'.\n"
                . "   Run 'aapp develop' from the root of an AAPP development repository (e.g., aapp-develop-kit)." );
    }
    if ( !defined $share || !defined $bin ) {
        return AAPP::Runner::refusal('No home folder is known (HOME is not set); nothing was linked.');
    }
    AAPP::Logger::print_msg( RETURN_OK, '🛠️  Linking AAPP Development Environment (v' . ( $ENV{AAPP_VERSION} // '' ) . ")...\n   📍 Source Repository: $src", 1 );
    my $bin_created = -d $bin ? 0 : 1;
    File::Path::make_path( $bin, File::Basename::dirname($share) );
    AAPP::Logger::print_msg( RETURN_OK, "🔗 Symlinking shared data to $share...", 1 );
    if ( -l $share ) { unlink($share); } elsif ( -e $share ) { File::Path::remove_tree($share); }
    AAPP::Logger::print_msg( RETURN_OK, "🔧 Symlinking global binary to $bin/aapp...", 1 );
    unlink("$bin/aapp") if -e "$bin/aapp" || -l "$bin/aapp";
    if ( !symlink( $src, $share ) || !symlink( "$src/aapp", "$bin/aapp" ) ) {
        return AAPP::Runner::refusal("Cannot link the clone into $share and $bin: $!");
    }
    chmod( 0755, "$src/aapp" );
    my $answer = AAPP::Runner::Install::path_advice( $bin, $bin_created );
    $answer = RETURN_WARN if _seed_develop_hook($src) != RETURN_OK;
    my @links;
    foreach my $pair ( [ "$bin/aapp", "$src/aapp" ], [ $share, $src ] ) {
        my %link;
        AAPP::JSON::set_key( \%link, 'link',   $pair->[0] );
        AAPP::JSON::set_key( \%link, 'target', $pair->[1] );
        push @links, \%link;
    }
    my %data;
    AAPP::JSON::set_key( \%data, 'links', \@links );
    my $message = "✨ AAPP Development Environment Successfully Linked!\n   ➡️  Binary Symlink:  $bin/aapp -> $src/aapp\n   ➡️  Share Symlink:   $share -> $src\n"
        . '   Live development mode active — all local edits are immediately testable globally.';
    return { rc => $answer, message => $message, data => \%data };
}

# Usage     : my $rc = _seed_develop_hook($src)
# Purpose   : Copies the develop-only engine into the clone's .githooks and, when its pre-commit wrapper
#             lacks the develop block, appends the block as templates/pre-commit holds it. Both steps
#             may run again; each prints its step.
# Returns   : RETURN_OK, or RETURN_WARN after a warning step.
sub _seed_develop_hook
{
    my ($src) = @_;
    require AAPP::Git;
    my ( $ok, $root ) = AAPP::Git::toplevel( { dir => $src } );
    if ( $ok != RETURN_OK || !-d "$root/.githooks" ) {
        AAPP::Logger::print_msg( RETURN_OK, "ℹ️  No .githooks/ in '$src': develop-only hook not seeded. Run 'aapp init' there, then 'aapp develop' again.", 1 );
        return RETURN_OK;
    }
    my $engine = "$root/.githooks/aapp-pre-commit-develop";
    if ( !File::Copy::copy( "$src/templates/aapp-pre-commit-develop", $engine ) || !chmod( 0755, $engine ) ) {
        AAPP::Logger::print_msg( RETURN_WARN, "Cannot seed $engine: $!", 1 );
        return RETURN_WARN;
    }
    my $answer  = RETURN_OK;
    my $wrapper = "$root/.githooks/pre-commit";
    my $text    = _read("$wrapper") // '';
    if ( -f $wrapper && index( $text, $DEV_BEGIN ) < 0 ) {
        my $block = develop_block("$src/templates/pre-commit");
        if ( !defined $block ) {
            AAPP::Logger::print_msg( RETURN_WARN, "templates/pre-commit holds no develop block; $wrapper is left as it was.", 1 );
            $answer = RETURN_WARN;
        } elsif ( open( my $fh, '>>:encoding(UTF-8)', $wrapper ) ) {
            print {$fh} "\n$block";
            close($fh);
        } else {
            AAPP::Logger::print_msg( RETURN_WARN, "Cannot append the develop block to $wrapper: $!", 1 );
            $answer = RETURN_WARN;
        }
    }
    AAPP::Logger::print_msg( RETURN_OK, '🧪 Develop-only hook seeded: .githooks/aapp-pre-commit-develop (verb contract correspondence).', 1 );
    return $answer;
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
