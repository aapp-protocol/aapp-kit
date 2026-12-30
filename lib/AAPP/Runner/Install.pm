package AAPP::Runner::Install;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd            ();
use File::Basename ();
use File::Copy     ();
use File::Find     ();
use File::Path     ();
use IO::Handle     ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL);
use AAPP::JSON          ();
use AAPP::Logger        ();
use AAPP::Paths         ();
use AAPP::Runner        ();
use AAPP::SystemInstall ();
use AAPP::Util          ();

# 'install'
our %SPEC = ( verb => 'install', tokens => ['system'], texts => 0 );

# What an install copies from the kit into the kit folder: folders, then files. No tests (P-126).
our @KIT_FOLDERS = qw(lib templates examples docs);
our @KIT_FILES   = qw(aapp CHEATSHEET.md COOKBOOK.md MANUAL.md);

# Folders an installer clone may hold and still be consumed: the kit's own and its tools'.
our @CONSUMABLE_NAMES = qw(aapp lib templates tests t examples scripts docs .agents .plans .githooks
    .claude .cursor .gemini .github .workspace);
our @CONSUMABLE_PREFIXES = qw(README MANUAL CHEATSHEET COOKBOOK CHANGELOG CONTRIBUTING LICENSE COPYING CODEMAP ARCHITECTURE .git);

# Folder names that are development workspaces, never consumed.
our @DEVELOP_NAMES = qw(aapp-develop-kit agent-planning-kit);

# Usage     : AAPP::Runner::Install->run([ 'system' ])
# Purpose   : 'aapp install': puts the kit next to this aapp into the home (kit folder and executable;
#             advice on PATH), or under sudo, or as root with 'system', into the system's place
#             (_install_system); removes the installer clone when it holds only the kit and no changes.
# Returns   : The result: kit_version, binary, share; a refusal for an argument, missing rights, a source
#             that is no kit or the installed one, or a failed copy.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $t_rc, $target ) = AAPP::SystemInstall::target( 'install', $parsed->{tokens}{system} );
    if ( $t_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($target);
    }
    my $src   = $ENV{AAPP_SCRIPT_DIR} // '';
    my $share = AAPP::Paths::install_dir();
    my $bin   = AAPP::Paths::bin_dir();
    if ( $src eq '' || !-d "$src/templates" || !-f "$src/templates/pre-commit" ) {
        return AAPP::Runner::refusal("templates/ not found next to this script ($src). Re-clone the full AAPP repository and run 'aapp install' from inside it.");
    }
    my $real = Cwd::realpath($src) // $src;
    if ( grep { defined $_ && !-l $_ && ( Cwd::realpath($_) // '' ) eq $real } AAPP::Paths::system_kit_dir(), AAPP::SystemInstall::home_install( $target->{caller} ) ) {
        return AAPP::Runner::refusal("This aapp is the installed kit itself ($src). Run 'aapp upgrade' for a new version, or install from a clone.");
    }
    return _install_system( $src, $target->{caller} ) if $target->{system};
    if ( !defined $share || !defined $bin ) {
        return AAPP::Runner::refusal('No home folder is known (HOME is not set); nothing was installed.');
    }
    AAPP::Logger::print_msg( RETURN_OK, 'Installing Asymmetric Agent Planning Protocol (AAPP v' . ( $ENV{AAPP_VERSION} // '' ) . ')...', 1 );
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
    AAPP::Logger::print_msg( RETURN_OK, "Copying libraries and templates to $share...", 1 );
    my ( $c_rc, $why ) = copy_kit( $src, $share );
    if ( $c_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($why);
    }
    AAPP::Logger::print_msg( RETURN_OK, "Installing binary into $bin...", 1 );
    if ( !File::Copy::copy( "$src/aapp", "$bin/aapp" ) || !chmod( 0755, "$bin/aapp" ) ) {
        return AAPP::Runner::refusal("Cannot install $bin/aapp: $!");
    }
    my $answer = path_advice( $bin, $bin_created );
    if ( !$ENV{AAPP_IS_UPGRADE} && _consume($src) != RETURN_OK ) {
        $answer = RETURN_WARN;
    }
    if ( AAPP::Paths::system_installed() ) {
        AAPP::Logger::print_msg( RETURN_WARN, 'A system install is there (' . AAPP::Paths::system_kit_dir() . '): projects and hooks use it, not this one.', 1 );
        $answer = RETURN_WARN;
    }
    return _installed( $answer, "$bin/aapp", $share );
}

# Usage     : return _installed($rc, $binary, $share)
# Purpose   : The result of an install, in the home or for the system.
# Returns   : The result hash.
sub _installed
{
    my ( $rc, $binary, $share ) = @_;
    my %data;
    AAPP::JSON::set_key( \%data, 'kit_version', $ENV{AAPP_VERSION} // '' );
    AAPP::JSON::set_key( \%data, 'binary',      $binary );
    AAPP::JSON::set_key( \%data, 'share',       $share );
    my $message = "AAPP successfully installed!\n   Binary:   $binary\n   Share:    $share\n   To initialize any git project with AAPP, run from your project root: aapp init";
    return { rc => $rc, message => $message, data => \%data };
}

# Usage     : return _install_system($src, $caller)
# Purpose   : The system install: checks the place, then has the kit copied by the caller (as root itself
#             without one) and put in place by AAPP::SystemInstall::install. The caller's own process
#             removes the installer clone; without a caller it is kept. No shell file is edited.
# Returns   : The result, or a refusal that changed nothing.
sub _install_system
{
    my ( $src, $caller ) = @_;
    chdir('/');    # the folder a process stands in cannot be removed
    my $why = AAPP::SystemInstall::place_refusal($caller);
    return AAPP::Runner::refusal($why) if defined $why;
    my ( $kit, $binary ) = ( AAPP::Paths::system_kit_dir(), AAPP::Paths::system_bin_dir() . '/aapp' );
    AAPP::Logger::print_msg( RETURN_OK, 'Installing AAPP v' . ( $ENV{AAPP_VERSION} // '' ) . " for this system into $kit...", 1 );
    ( my $rc, $why ) = AAPP::SystemInstall::install( { caller => $caller, as => $caller ? 'caller' : 'root', fill => sub { return copy_kit( $src, $_[0] ); } } );
    return AAPP::Runner::refusal($why) if $rc != RETURN_OK;
    if ($caller) {
        ($rc) = AAPP::SystemInstall::run_as( $caller, sub { return ( _consume($src), 'The installer clone was not removed.' ); } );
        $rc = RETURN_WARN if $rc != RETURN_OK;
    }
    $rc = RETURN_WARN if after_system_install($caller) != RETURN_OK;
    return _installed( $rc, $binary, $kit );
}

# Usage     : my $rc = after_system_install($caller)
# Purpose   : What install and upgrade do once the system's kit is in place: make its log, and name what is
#             left of a home install, which is not used any more.
# Returns   : RETURN_OK, or RETURN_WARN after a warning.
sub after_system_install
{
    my ($caller) = @_;
    my ( $rc, $text ) = AAPP::SystemInstall::make_log($caller);
    $rc = RETURN_WARN if $rc != RETURN_OK;
    AAPP::Logger::print_msg( $rc, $text, 1 );
    my @left = AAPP::SystemInstall::home_install($caller);
    return $rc if !@left;
    AAPP::Logger::print_msg( RETURN_WARN, "A home install is still there; the system's kit is used in its place. Remove it by hand: " . join( ', ', @left ), 1 );
    return RETURN_WARN;
}

# Usage     : my ($rc, $why) = copy_kit($src, $to)
# Purpose   : Copies what an install takes from a kit (@KIT_FOLDERS, @KIT_FILES) into a folder that is
#             there, in place of an older copy.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub copy_kit
{
    my ( $src, $to ) = @_;
    File::Path::remove_tree("$to/$_") foreach ( @KIT_FOLDERS, 'tests' );
    foreach my $dir ( grep { -d "$src/$_" } @KIT_FOLDERS ) {
        return ( RETURN_FAIL, "Cannot copy $src/$dir to $to/$dir." ) if !copy_tree( "$src/$dir", "$to/$dir" );
    }
    foreach my $file ( grep { -f "$src/$_" } @KIT_FILES ) {
        return ( RETURN_FAIL, "Cannot copy $src/$file: $!" ) if !File::Copy::copy( "$src/$file", "$to/$file" );
    }
    chmod( 0755, "$to/aapp", grep {-f} glob("\Q$to\E/templates/*") );
    return ( RETURN_OK, '' );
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
        return $say->("'$bin' is already in your PATH.");
    }
    if ($created) {
        return $say->("Created '$bin'. On many systems (Debian/Ubuntu/macOS), logging out and\n   back in will automatically add it to your PATH.");
    }
    my $home  = AAPP::Paths::home_dir() // '';
    my $shell = File::Basename::basename( $ENV{SHELL} // 'bash' );
    my $rc = $shell eq 'zsh' ? "$home/.zshrc" : $shell eq 'fish' ? "$home/.config/fish/config.fish" : "$home/.bashrc";
    if ( _mentions_local_bin($rc) || _mentions_local_bin("$home/.profile") ) {
        return $say->("'$bin' is referenced in your profile/rc file.\n   Restart your shell or run: source $rc");
    }
    if ( $shell eq 'fish' ) {
        return $say->("To add to PATH in fish shell, run:\n     fish_add_path ~/.local/bin");
    }
    my ( $c_rc, $yes ) = AAPP::Logger::confirm( "Add '$bin' to PATH in $rc?", 0 );
    if ( $c_rc != RETURN_OK ) {
        return $say->("To use 'aapp' globally, ensure '$bin' is in your PATH:\n     $export");
    }
    if ( !$yes ) {
        return $say->("Skipped rc edit. You can add it manually:\n     $export");
    }
    if ( open( my $fh, '>>', $rc ) ) {
        print {$fh} "\n# Added by AAPP installer\n$export\n";
        close($fh);
        return $say->("Added export to $rc. Run: source $rc");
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
        AAPP::Logger::print_msg( RETURN_OK, "Consumed installer directory '$src'.", 1 );
    } elsif ( !_is_develop_folder($src) && !-f "$src/.git" ) {
        AAPP::Logger::print_msg( RETURN_OK, "Preserved installer directory '$src' (contains files or modifications beyond kit signature).", 1 );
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
