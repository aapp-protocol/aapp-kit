package AAPP::Runner::Install;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Copy     ();
use File::Find     ();
use File::Path     ();
use IO::Handle     ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Runner ();
use AAPP::Util   ();

# 'install'
our %SPEC = ( verb => 'install', texts => 0 );

# What an install copies from the kit into the share folder: folders, then files. No tests (P-126).
our @KIT_FOLDERS = qw(lib templates examples docs);
our @KIT_FILES   = qw(COOKBOOK.md MANUAL.md);

# Folders an installer clone may hold and still be consumed: the kit's own and its tools'.
our @CONSUMABLE_NAMES = qw(aapp lib templates tests t examples scripts docs .agents .plans .githooks
    .claude .cursor .gemini .github .workspace);
our @CONSUMABLE_PREFIXES = qw(README MANUAL CHEATSHEET COOKBOOK CHANGELOG LICENSE COPYING CODEMAP ARCHITECTURE .git);

# Folder names that are development workspaces, never consumed.
our @DEVELOP_NAMES = qw(aapp-develop-kit agent-planning-kit);

# Usage     : AAPP::Runner::Install->run()
# Purpose   : 'aapp install': copies the kit next to this aapp (lib, templates, examples, docs and the
#             manuals) into the share folder and the executable into the bin folder, replacing links a
#             develop install left; advises on PATH; removes the installer clone when it holds only the
#             kit and no changes.
# Returns   : The result: kit_version, binary, share; a refusal for an argument, a source without
#             templates, or a failed copy.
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
    if ( $src eq '' || !-d "$src/templates" || !-f "$src/templates/pre-commit" ) {
        return AAPP::Runner::refusal("templates/ not found next to this script ($src). Re-clone the full AAPP repository and run 'aapp install' from inside it.");
    }
    if ( !defined $share || !defined $bin ) {
        return AAPP::Runner::refusal('No home folder is known (HOME is not set); nothing was installed.');
    }
    AAPP::Logger::print_msg( RETURN_OK, '🚀 Installing Asymmetric Agent Planning Protocol (AAPP v' . ( $ENV{AAPP_VERSION} // '' ) . ')...', 1 );
    my $bin_created = -d $bin ? 0 : 1;
    unlink($share)      if -l $share;
    unlink("$bin/aapp") if -l "$bin/aapp";
    foreach my $dir ( $share, $bin ) {
        next if -d $dir;
        File::Path::make_path($dir);
        if ( !-d $dir ) {
            return AAPP::Runner::refusal("Cannot create $dir.");
        }
    }
    AAPP::Logger::print_msg( RETURN_OK, "📦 Copying libraries and templates to $share...", 1 );
    File::Path::remove_tree("$share/$_") foreach ( @KIT_FOLDERS, 'tests' );
    foreach my $dir (@KIT_FOLDERS) {
        next if !-d "$src/$dir";
        if ( !copy_tree( "$src/$dir", "$share/$dir" ) ) {
            return AAPP::Runner::refusal("Cannot copy $src/$dir to $share/$dir.");
        }
    }
    foreach my $file (@KIT_FILES) {
        next if !-f "$src/$file";
        if ( !File::Copy::copy( "$src/$file", "$share/$file" ) ) {
            return AAPP::Runner::refusal("Cannot copy $src/$file: $!");
        }
    }
    chmod( 0755, grep {-f} glob("$share/templates/*") );
    AAPP::Logger::print_msg( RETURN_OK, "🔧 Installing binary into $bin...", 1 );
    if ( !File::Copy::copy( "$src/aapp", "$bin/aapp" ) || !chmod( 0755, "$bin/aapp" ) ) {
        return AAPP::Runner::refusal("Cannot install $bin/aapp: $!");
    }
    my $answer = path_advice( $bin, $bin_created );
    if ( !$ENV{AAPP_IS_UPGRADE} && _consume($src) != RETURN_OK ) {
        $answer = RETURN_WARN;
    }
    my %data;
    AAPP::JSON::set_key( \%data, 'kit_version', $ENV{AAPP_VERSION} // '' );
    AAPP::JSON::set_key( \%data, 'binary',  "$bin/aapp" );
    AAPP::JSON::set_key( \%data, 'share',   $share );
    my $message = "✨ AAPP successfully installed!\n   ➡️  Binary:   $bin/aapp\n   ➡️  Share:    $share\n   To initialize any git project with AAPP, run from your project root: aapp init";
    return { rc => $answer, message => $message, data => \%data };
}

# Usage     : if ( AAPP::Runner::Install->stream() ) { ... }
# Purpose   : Declares the install a stream: its progress lines print as they come, to stderr under json.
# Returns   : 1
sub stream { return 1; }

# Usage     : my $ok = copy_tree($from, $to)
# Purpose   : Copies a folder recursively, keeping file modes and symbolic links as links.
# Returns   : 1, or 0 when a file could not be copied.
sub copy_tree
{
    my ( $from, $to ) = @_;
    my $ok = 1;
    File::Find::find( {
            no_chdir => 1,
            wanted   => sub {
                my $rel  = substr( $File::Find::name, length($from) );
                my $dest = "$to$rel";
                if ( -l $File::Find::name ) {
                    $ok = 0 if !symlink( readlink($File::Find::name), $dest );
                } elsif ( -d $File::Find::name ) {
                    File::Path::make_path($dest);
                    $ok = 0 if !-d $dest;
                } elsif ( !File::Copy::copy( $File::Find::name, $dest ) || !chmod( ( stat($File::Find::name) )[2] & 07777, $dest ) ) {
                    $ok = 0;
                }
            },
        },
        $from );
    return $ok;
}

# Usage     : my $rc = path_advice($bin, $bin_created)
# Purpose   : Says, as steps, whether the bin folder is on PATH and, when not, how to put it there; asks
#             before adding the export line to the shell's rc file, and only on a terminal.
# Returns   : RETURN_OK, or RETURN_WARN when the rc file could not be written.
sub path_advice
{
    my ( $bin, $created ) = @_;
    my $export = 'export PATH="$HOME/.local/bin:$PATH"';
    my $say    = sub { AAPP::Logger::print_msg( RETURN_OK, $_[0], 1 ); return RETURN_OK };
    if ( grep { $_ eq $bin } split( /:/, $ENV{PATH} // '' ) ) {
        return $say->("✅ '$bin' is already in your PATH.");
    }
    if ($created) {
        return $say->("ℹ️  Created '$bin'. On many systems (Debian/Ubuntu/macOS), logging out and\n   back in will automatically add it to your PATH.");
    }
    my $home  = AAPP::Paths::home_dir() // '';
    my $shell = File::Basename::basename( $ENV{SHELL} // 'bash' );
    my $rc = $shell eq 'zsh' ? "$home/.zshrc" : $shell eq 'fish' ? "$home/.config/fish/config.fish" : "$home/.bashrc";
    if ( _mentions_local_bin($rc) || _mentions_local_bin("$home/.profile") ) {
        return $say->("ℹ️  '$bin' is referenced in your profile/rc file.\n   Restart your shell or run: source $rc");
    }
    if ( $shell eq 'fish' ) {
        return $say->("ℹ️  To add to PATH in fish shell, run:\n     fish_add_path ~/.local/bin");
    }
    if ( !-t STDIN ) {
        return $say->("ℹ️  To use 'aapp' globally, ensure '$bin' is in your PATH:\n     $export");
    }
    my $out = \*STDOUT;
    print {$out} "❓ Add '$bin' to PATH in $rc? [y/N] ";
    $out->flush();
    my $reply = <STDIN> // '';
    if ( $reply !~ /^\s*y(?:es)?\s*$/i ) {
        return $say->("ℹ️  Skipped rc edit. You can add it manually:\n     $export");
    }
    if ( open( my $fh, '>>', $rc ) ) {
        print {$fh} "\n# Added by AAPP installer\n$export\n";
        close($fh);
        return $say->("📝 Added export to $rc. Run: source $rc");
    }
    AAPP::Logger::print_msg( RETURN_WARN, "Cannot write $rc ($!). Add it manually:\n     $export", 1 );
    return RETURN_WARN;
}

# Usage     : if ( _mentions_local_bin($file) ) { ... }
# Purpose   : Tells whether a shell rc file names .local/bin.
# Returns   : 1 or 0.
sub _mentions_local_bin
{
    my ($file) = @_;
    open( my $fh, '<', $file ) or return 0;
    my $hit = grep {m{\.local/bin}} <$fh>;
    close($fh);
    return $hit ? 1 : 0;
}

# Usage     : my $rc = _consume($src)
# Purpose   : Removes the installer clone when it is safe to (is_consumable); says, as a step, when it
#             is kept.
# Returns   : RETURN_OK, or RETURN_WARN when the clone could not be removed.
sub _consume
{
    my ($src) = @_;
    if ( is_consumable($src) ) {
        # File::Path refuses to remove the folder the process stands in; the clone is often that.
        chdir( File::Basename::dirname($src) );
        File::Path::remove_tree( $src, { error => \my $errors } );
        if ( @{$errors} ) {
            my ( $path, $why ) = %{ $errors->[0] };
            AAPP::Logger::print_msg( RETURN_WARN, "Could not remove the installer directory '$src' ($path: $why); remove it by hand.", 1 );
            return RETURN_WARN;
        }
        AAPP::Logger::print_msg( RETURN_OK, "🧹 Consumed installer directory '$src'.", 1 );
    } elsif ( !_is_develop_folder($src) && !-f "$src/.git" ) {
        AAPP::Logger::print_msg( RETURN_OK, "ℹ️  Preserved installer directory '$src' (contains files or modifications beyond kit signature).", 1 );
    }
    return RETURN_OK;
}

# Usage     : if ( is_consumable($dir) ) { ... }
# Purpose   : An installer clone may be removed when it is a kit (has_kit_signature), not a linked
#             worktree (#113) nor a development workspace, holds only the kit's own entries, and has
#             no uncommitted change.
# Returns   : 1 or 0.
sub is_consumable
{
    my ($dir) = @_;
    return 0 if !-d $dir || -f "$dir/.git" || _is_develop_folder($dir) || !has_kit_signature($dir);
    opendir( my $dh, $dir ) or return 0;
    my @entries = grep { $_ ne '.' && $_ ne '..' } readdir($dh);
    closedir($dh);
    foreach my $name (@entries) {
        next if grep { $_ eq $name } @CONSUMABLE_NAMES;
        next if grep { index( $name, $_ ) == 0 } @CONSUMABLE_PREFIXES;
        return 0;
    }
    require AAPP::Git::Index;
    my ( undef, $changed ) = AAPP::Git::Index::has_changes( { dir => $dir } );
    return $changed ? 0 : 1;
}

# Usage     : if ( has_kit_signature($dir) ) { ... }
# Purpose   : Tells whether a folder holds a kit: templates/pre-commit, templates/seeds/AGENTS.md and lib/.
# Returns   : 1 or 0.
sub has_kit_signature
{
    my ($dir) = @_;
    return ( -f "$dir/templates/pre-commit" && -f "$dir/templates/seeds/AGENTS.md" && -d "$dir/lib" ) ? 1 : 0;
}

# Usage     : if ( _is_develop_folder($dir) ) { ... }
# Purpose   : Tells whether a folder, or the primary checkout of its repository, is a development
#             workspace by name.
# Returns   : 1 or 0.
sub _is_develop_folder
{
    my ($dir) = @_;
    my @names = ( File::Basename::basename($dir) );
    require AAPP::Git;
    my ( $ok, $common ) = AAPP::Git::common_dir( { dir => $dir } );
    if ( $ok == RETURN_OK ) {
        push @names, File::Basename::basename( $common =~ s{/[^/]+/*$}{}r );
    }
    foreach my $name (@names) {
        return 1 if grep { $_ eq $name } @DEVELOP_NAMES;
    }
    return 0;
}

1;
