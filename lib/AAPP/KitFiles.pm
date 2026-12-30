package AAPP::KitFiles;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd        ();
use File::Copy ();
use File::Path ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Paths ();

# The paths the kit keeps for itself, relative or absolute, each with why an edit is refused. A project's
# own aapp-* plugins are among them: the kit runs them.
our @PROTECTED = (
    [ qr{(?:^|/)\.claude/settings(?:\.local)?\.json$|(?:^|/)\.agents/claude/|(?:^|/)\.(?:agents|claude)/skills/(?:aapp-|(?:aapp|plan)(?:/|$))},
        'Tampering with AAPP core configuration or governance skills is strictly prohibited.' ],
    [ qr{(?:^|/)\.githooks/|(?:^|/)\.git/hooks/}, 'Tampering with AAPP git hooks engine is strictly prohibited.' ],
    [ qr{(?:^|/)\.git/config$},                   'Tampering with git configuration (.git/config) is strictly prohibited.' ],
    [ qr{(?:^|/)\.cursor/rules/},                 'Tampering with agent rule files (.cursor/rules/) is strictly prohibited.' ],
);

# The hook engines a project links to: the kit's template and the link's name in .githooks/.
our @ENGINES = (
    [ 'aapp-pre-commit',       'aapp-pre-commit' ],
    [ 'blast-radius-guard.sh', 'blast-radius-guard' ],
    [ 'aapp-commit-msg',       'aapp-commit-msg' ],
    [ 'aapp-post-commit',      'aapp-post-commit' ],
    [ 'aapp-post-rewrite',     'aapp-post-rewrite' ],
);

# The engine only 'aapp develop' links, in the kit's own repository.
our $DEVELOP_ENGINE = 'aapp-pre-commit-develop';

# Usage     : my $kit = home_of_links()
# Purpose   : The kit a project's links lead to: the installed one by its name, else the running one.
# Returns   : The folder, or undef when no kit is found.
sub home_of_links { return AAPP::Paths::installed_kit() // AAPP::Paths::kit_dir(); }

# Usage     : my @links = links($kit)
# Purpose   : The links a project holds in place of the kit's files: each hook engine in .githooks/, and
#             each kit skill with a SKILL.md in .agents/skills/.
# Returns   : List of { path, target }: the path relative to the repository, the target absolute.
sub links
{
    my ($kit) = @_;
    my @links = map { { path => ".githooks/$_->[1]", target => "$kit/templates/$_->[0]" } } @ENGINES;
    foreach my $file ( sort glob("\Q$kit\E/templates/skills/*/SKILL.md") ) {
        my ($name) = $file =~ m{/([^/]+)/SKILL\.md$};
        push @links, { path => ".agents/skills/$name", target => "$kit/templates/skills/$name" };
    }
    return @links;
}

# Usage     : my ($rc, $changed) = place($path, $target [, $source])
# Purpose   : Puts a link to a file or folder at a path, in place of what is there; where links do not
#             work, a copy of 'source' (needed for a relative target, else the target). A link that
#             already names the target is left.
# Returns   : (RETURN_OK, 1 when written else 0), or (RETURN_FAIL, $message).
sub place
{
    my ( $path, $target, $source ) = @_;
    $source //= $target;
    return ( RETURN_OK, 0 ) if -l $path && ( readlink($path) // '' ) eq $target;
    remove($path);
    return ( RETURN_OK, 1 ) if eval { symlink( $target, $path ) } && -e $path;
    remove($path);
    if ( -d $source ) {
        require AAPP::Runner::Install;
        return ( RETURN_OK, 1 ) if AAPP::Runner::Install::copy_tree( $source, $path );
    } elsif ( File::Copy::copy( $source, $path ) && chmod( 0755, $path ) ) {
        return ( RETURN_OK, 1 );
    }
    return ( RETURN_FAIL, "Cannot link or copy $source to $path: $!" );
}

# Usage     : my @paths = wrong_links($root)
# Purpose   : The links of an initialized project that do not lead to the installed kit: gone, replaced
#             or leading elsewhere. A copy with the kit's contents is right; a folder of the project that
#             is not there is not checked.
# Returns   : List of paths relative to the project.
sub wrong_links
{
    my ($root) = @_;
    my $kit = home_of_links() // return;
    my @links = links($kit);
    push @links, map { { path => $_->{path} =~ s/^\.agents/.claude/r, target => $_->{target} } } grep { $_->{path} =~ /^\.agents/ } @links;
    my @wrong;
    foreach my $link (@links) {
        my ($folder) = $link->{path} =~ m{^(.*)/};
        next if !-d "$root/$folder";
        push @wrong, $link->{path} if !_leads_to( "$root/$link->{path}", $link->{target} );
    }
    return @wrong;
}

# Usage     : my $yes = _leads_to($path, $target)
# Purpose   : Whether a path is the kit's file or folder, or a copy holding the same contents.
# Returns   : 1 or 0.
sub _leads_to
{
    my ( $path, $target ) = @_;
    return 0 if !-e $path || !-e $target;
    return 1 if ( Cwd::realpath($path) // '' ) eq ( Cwd::realpath($target) // '' );
    require File::Compare;
    if ( !-d $target ) {
        return File::Compare::compare( $path, $target ) == 0 ? 1 : 0;
    }
    foreach my $file ( glob("\Q$target\E/*") ) {
        my ($name) = $file =~ m{([^/]+)\z};
        return 0 if !_leads_to( "$path/$name", $file );
    }
    return 1;
}

# Usage     : my $gone = remove($path)
# Purpose   : Removes a link (never what it leads to), a file or a folder.
# Returns   : 1 when something was removed, else 0.
sub remove
{
    my ($path) = @_;
    return unlink($path) ? 1 : 0 if -l $path || -f $path;
    return 0 if !-d $path;
    File::Path::remove_tree($path);
    return 1;
}

# Usage     : my $why = refusal('.githooks/pre-commit')
# Purpose   : Why an edit of a path is refused: it is one the kit keeps for itself (@PROTECTED).
# Returns   : The sentence, or undef for any other path.
sub refusal
{
    my ($path) = @_;
    foreach my $rule (@PROTECTED) {
        return $rule->[1] if $path =~ $rule->[0];
    }
    return;
}

# Usage     : my $why = home_kit_refusal(@paths)
# Purpose   : Why an edit in the home-installed kit is refused, by its written or its real path. A kit
#             linked there by 'aapp develop' is a checkout: its plan decides.
# Returns   : The sentence, or undef when no path lies in it.
sub home_kit_refusal
{
    my (@paths) = @_;
    my $kit = AAPP::Paths::install_dir();
    return if !defined $kit || -l $kit;
    return _below( $kit, @paths ) ? "Modifying the installed kit ($kit) is strictly prohibited." : undef;
}

# Usage     : my $why = settings_refusal(@paths)
# Purpose   : Why an edit in the kit's settings folders, the user's or the system's, is refused, by its
#             written or its real path: they hold the hooks this machine runs.
# Returns   : The sentence, or undef when no path lies in one.
sub settings_refusal
{
    my (@paths) = @_;
    foreach my $dir ( grep { ( $_ // '' ) ne '' } AAPP::Paths::user_conf_dir(), AAPP::Paths::sys_conf_dir() ) {
        return "Modifying the kit's settings ($dir) is strictly prohibited: a person changes them, and 'aapp hooks add' registers a hook." if _below( $dir, @paths );
    }
    return;
}

# Usage     : if ( _below($folder, @paths) ) { ... }
# Purpose   : Whether one of the paths is a folder or lies in it, by the folder's own or its real path.
# Returns   : 1 or 0.
sub _below
{
    my ( $folder, @paths ) = @_;
    my $dir  = AAPP::Paths::abs_path($folder);
    my $real = AAPP::Paths::real_path($folder) // $dir;
    foreach my $path (@paths) {
        return 1 if grep { $path eq $_ || index( $path, "$_/" ) == 0 } $dir, $real;
    }
    return 0;
}

1;
