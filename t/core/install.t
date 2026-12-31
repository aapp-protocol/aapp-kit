package AAPP::T::Core::Install;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Copy ();
use File::Path      ();
use AAPP::Config    ();
use AAPP::Constants ();
use AAPP::Doc::Plan ();
use AAPP::SystemInstall ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/core/install.md. Run alone: prove -l t/core/install.t

# The kit's governance skills.
our @SKILLS = qw(aapp-status aapp-digest aapp-freeze aapp-start aapp-done aapp-pause aapp-release aapp-plan aapp-tdd aapp-fix plan);

# What a kit clone holds, when the kit has it.
our @CLONE_PARTS = qw(lib templates tests examples docs CHEATSHEET.md CONTRIBUTING.md COOKBOOK.md MANUAL.md);

# A path with only the system's binaries: no aapp, and the bin directory not on it.
our $SYSTEM_PATH = '/usr/bin:/bin';

# Tests that install or copy the kit several times.
our %TIMEOUT = map { ( $_ => 240 ) } qw(test_install_keeps_folders_it_must_not_consume test_installed_kit_runs_from_path
    test_develop_hook_seeding test_install_after_develop test_install_copies_examples_and_docs test_test_verb_runs_a_named_suite
    test_front_door_repository_check test_init_seeds_settings_only_when_absent test_linked_kit_runs_as_real_path);

# Usage     : own_sandbox()
# Purpose   : This file moves the installed kit's library aside for a moment, so it gets a sandbox of its own.
# Returns   : 1
sub own_sandbox { return 1; }

# The project the fixture initializes once; each test gets its own copy.
our $PROJECT = 'proj';

# Usage     : fixture($self)
# Purpose   : A repository in ./proj with main.py committed and aapp init run in it.
# Returns   : 1; dies when init fails.
sub fixture
{
    my ($self) = @_;
    my $r = init_in( $self, project( $self, $PROJECT ) );
    die "the fixture's aapp init failed: $r->{all}\n" if $r->{exit} != 0;
    return 1;
}

# Usage     : my $text = trim($text)
# Purpose   : Output without its final whitespace.
# Returns   : The text.
sub trim { my ($text) = @_; return $text =~ s/\s+\z//r; }

# Usage     : my $path = here($name)
# Purpose   : A path in the test's folder.
# Returns   : The absolute path.
sub here { my ($name) = @_; return Cwd::getcwd() . "/$name"; }

# Usage     : my $version = kit_version($self)
# Purpose   : The kit's version, as its aapp declares it.
# Returns   : The version.
sub kit_version { my ($self) = @_; return AAPP::Tests::read_text("$self->{kit}/aapp") =~ /^AAPP_VERSION="(.*)"$/m ? $1 : ''; }

# Usage     : my $dir = project($self, $name)
# Purpose   : A repository in ./<name> with main.py committed.
# Returns   : Its absolute path.
sub project
{
    my ( $self, $name ) = @_;
    my $dir = here($name);
    File::Path::make_path($dir);
    $self->in_dir(
        $dir,
        sub {
            $self->init_repo();
            AAPP::Tests::write_text( 'main.py', "print('hello')\n" );
            $self->ok_cmd( 'git', 'add', 'main.py' );
            $self->ok_cmd( 'git', 'commit', '-qm', 'initial commit' );
        }
    );
    return $dir;
}

# Usage     : my $dir = kit_clone($self, $name)
# Purpose   : A copy of the kit in ./<name>, committed as a repository of its own.
# Returns   : Its absolute path.
sub kit_clone
{
    my ( $self, $name ) = @_;
    my $dir = here($name);
    File::Path::make_path($dir);
    File::Copy::copy( "$self->{kit}/aapp", "$dir/aapp" ) or die "cannot copy aapp: $!\n";
    chmod( 0755, "$dir/aapp" ) or die "cannot chmod aapp: $!\n";
    foreach my $part (@CLONE_PARTS) {
        my $src = "$self->{kit}/$part";
        if ( -d $src ) {
            AAPP::Tests::copy_tree( $src, "$dir/$part" );
        } elsif ( -f $src ) {
            File::Copy::copy( $src, "$dir/$part" ) or die "cannot copy $part: $!\n";
        }
    }
    $self->in_dir(
        $dir,
        sub {
            $self->init_repo();
            $self->ok_cmd( 'git', 'add', '.' );
            $self->ok_cmd( 'git', 'commit', '-qm', 'kit clone' );
        }
    );
    return $dir;
}

# Usage     : my $r = run_in($self, $dir, \%env, @command)
# Purpose   : Runs a command in a folder, with environment variables set for it.
# Returns   : { exit, out, err, all }.
sub run_in
{
    my ( $self, $dir, $env, @cmd ) = @_;
    local @ENV{ keys %{$env} } = values %{$env};
    my $r = $self->in_dir( $dir, sub { $self->run_cmd(@cmd) } );
    $r->{all} = $r->{out} . $r->{err};
    return $r;
}

# Usage     : my %env = home_env($home, $path)
# Purpose   : The environment of a separate home: HOME, its share directory, and PATH when given.
# Returns   : The variables.
sub home_env
{
    my ( $home, $path ) = @_;
    return ( HOME => $home, XDG_DATA_HOME => "$home/.local/share", defined $path ? ( PATH => $path ) : () );
}

# Usage     : my $home = new_home($name)
# Purpose   : An empty home folder.
# Returns   : Its path.
sub new_home { my ($name) = @_; my $home = here($name); File::Path::make_path($home); return $home; }

# Usage     : my $r = init_in($self, $dir)
# Purpose   : Runs aapp init in a folder.
# Returns   : { exit, out, err, all }.
sub init_in
{
    my ( $self, $dir ) = @_;
    my $r = $self->in_dir( $dir, sub { $self->verb_call('init') } );
    $r->{all} = $r->{out} . $r->{err};
    return $r;
}

# Usage     : my $dir = initialized()
# Purpose   : The test's copy of the project the fixture initialized.
# Returns   : Its absolute path.
sub initialized { return here($PROJECT); }

# Usage     : orphan_branch($self, $dir, $branch, \%files)
# Purpose   : Commits the files on a new orphan branch of the project, then returns to main.
# Returns   : 1
sub orphan_branch
{
    my ( $self, $dir, $branch, $files ) = @_;
    $self->in_dir(
        $dir,
        sub {
            my $back = trim( $self->ok_cmd( 'git', 'rev-parse', '--abbrev-ref', 'HEAD' )->{out} );
            $self->ok_cmd( 'git', 'checkout', '--orphan', $branch, '-q' );
            $self->run_cmd( 'git', 'rm', '-rf', '.', '-q' );
            foreach my $file ( sort keys %{$files} ) {
                my ($folder) = $file =~ m{^(.*)/};
                File::Path::make_path($folder) if defined $folder;
                AAPP::Tests::write_text( $file, $files->{$file} );
            }
            $self->ok_cmd( 'git', 'add', '.' );
            $self->ok_cmd( 'git', 'commit', '-qm', "$branch branch" );
            $self->ok_cmd( 'git', 'checkout', $back, '-q' );
        }
    );
    return 1;
}

# Usage     : put($path, $text)
# Purpose   : Writes a file, making its folder first.
# Returns   : 1
sub put
{
    my ( $path, $text ) = @_;
    my ($folder) = $path =~ m{^(.*)/};
    File::Path::make_path($folder) if defined $folder;
    return AAPP::Tests::write_text( $path, $text );
}

# Usage     : my $text = text($path)
# Purpose   : A file's text.
# Returns   : The text.
sub text { my ($path) = @_; return AAPP::Tests::read_text($path); }

sub test_version_and_help
{
    my ($self) = @_;
    my $want = 'aapp version ' . kit_version($self);
    $self->eq_or_die( trim( $self->ok_cmd( "$self->{kit}/aapp", $_ )->{out} ), $want, "aapp $_" ) for qw(version -v --version);
    my $help = $self->ok_cmd( "$self->{kit}/aapp", 'help' )->{out};
    $self->true_or_die( $help =~ /Usage: aapp <command>/ && $help =~ /init/ && $help =~ /upgrade/, 'aapp help prints the catalog', $help );
    return 1;
}

sub test_help_aliases
{
    my ($self) = @_;
    foreach my $alias (qw(-h --help)) {
        my $out = $self->ok_cmd( "$self->{kit}/aapp", $alias )->{out};
        $self->match_or_die( $out, qr/Usage: aapp <command>/, "aapp $alias prints the catalog" );
    }
    return 1;
}

sub test_update_alias_runs_upgrade
{
    my ($self) = @_;
    my $empty = here('t_update_upstream');
    File::Path::make_path($empty);
    $self->in_dir( $empty, sub { $self->init_repo() } );
    my $r = run_in( $self, here('.'), { AAPP_UPSTREAM_URL => $empty }, "$self->{kit}/aapp", 'update' );
    $self->eq_or_die( $r->{exit}, 1, 'update runs upgrade, which refuses an upstream that is no kit', $r->{all} );
    $self->match_or_die( $r->{all}, qr/Fetching latest AAPP release from \Q$empty\E/,           'update is upgrade' );
    $self->match_or_die( $r->{all}, qr/Upstream repository does not contain valid AAPP files/, 'with its refusal' );
    return 1;
}

sub test_init_confinement
{
    my ($self) = @_;
    my $self_kit = kit_clone( $self, 'kit_self' );
    $self->eq_or_die( run_in( $self, $self_kit, {}, './aapp', 'init' )->{exit}, 0, 'an uninstalled kit clone initializes itself' );
    $self->true_or_die( -d "$self_kit/$_", "it has $_" ) for qw(.plans .agents .githooks);
    my $proj = project( $self, 't_ext_proj' );
    my $kit  = kit_clone( $self, 't_ext_kit' );
    $self->match_or_die( run_in( $self, $proj, {}, "$kit/aapp", 'init' )->{all}, qr/AAPP must be installed globally before initializing projects/,
        'an uninstalled clone refuses another project' );
    my $none = here('non_git_dir');
    File::Path::make_path($none);
    $self->match_or_die( run_in( $self, $none, {}, 'aapp', 'init' )->{all}, qr/must be run inside a Git repository/, 'init outside a repository fails' );
    return 1;
}

sub test_init_refuses_home_from_subfolder
{
    my ($self) = @_;
    my $home = project( $self, 't_home_repo' );
    File::Path::make_path("$home/new/app");
    my $r = run_in( $self, "$home/new/app", { HOME => $home }, 'aapp', 'init' );
    $self->eq_or_die( $r->{exit}, 1, 'refused below the home repository', $r->{all} );
    $self->match_or_die( $r->{all}, qr/\Q$home\E' holds your home folder.*git init/s, 'names the root and the way out' );
    $self->true_or_die( !-e "$home/$_", "no $_ written" ) for qw(.plans .gitignore);
    $self->eq_or_die( run_in( $self, $home, { HOME => $home }, 'aapp', 'init' )->{exit}, 0, 'runs from the root itself' );
    return 1;
}

sub test_agents_protocol_block_adopt_upgrade_migrate
{
    my ($self) = @_;
    my $start = '<!-- AAPP-PROTOCOL:START v' . kit_version($self) . ' -->';

    my $p7 = project( $self, 't7_proj' );
    orphan_branch( $self, $p7, 'agents', { 'AGENTS.md' => "# Custom Project Rules (No Markers)\nrule 1: always write tests\n" } );
    init_in( $self, $p7 );
    my $agents = text("$p7/.agents/AGENTS.md");
    $self->true_or_die( index( $agents, $start ) >= 0 && index( $agents, '# Custom Project Rules (No Markers)' ) >= 0, 'an unmanaged AGENTS.md gets the block appended', $agents );

    my $p8 = project( $self, 't8_proj' );
    orphan_branch(
        $self, $p8, 'agents',
        {   'AGENTS.md' => "# Project Custom Rules\nCustom rule: always use snake_case for functions.\n\n<!-- AAPP-PROTOCOL:START v0.0.1 -->\n"
                . "Old protocol block v0.0.1 content that should be replaced.\n<!-- AAPP-PROTOCOL:END -->\n\n# Post-Protocol Custom Rules\nCustom rule: enforce 80 chars max line length.\n"
        }
    );
    init_in( $self, $p8 );
    $agents = text("$p8/.agents/AGENTS.md");
    $self->true_or_die(
        index( $agents, $start ) >= 0
            && index( $agents, 'Custom rule: always use snake_case for functions.' ) >= 0
            && index( $agents, 'Custom rule: enforce 80 chars max line length.' ) >= 0
            && index( $agents, 'Old protocol block v0.0.1 content' ) < 0,
        'an old block is upgraded in place, the rules around it kept', $agents
    );

    my $p9 = project( $self, 't9_proj' );
    AAPP::Tests::write_text( "$p9/AGENTS.md", "# Legacy Root AGENTS File\n" );
    init_in( $self, $p9 );
    $agents = text("$p9/.agents/AGENTS.md");
    $self->true_or_die( !-e "$p9/AGENTS.md" && index( $agents, '# Legacy Root AGENTS File' ) >= 0 && index( $agents, $start ) >= 0,
        'a root AGENTS.md moves into .agents/', $agents );

    my $p10 = project( $self, 't10_proj' );
    AAPP::Tests::write_text( "$p10/CODEMAP.md",      "# User Custom CODEMAP\n" );
    AAPP::Tests::write_text( "$p10/ARCHITECTURE.md", "# User Custom ARCHITECTURE\n" );
    init_in( $self, $p10 );
    $self->eq_or_die( text("$p10/.agents/CODEMAP.md"), "# User Custom CODEMAP\n",      'a root CODEMAP.md is kept in .agents/' );
    $self->eq_or_die( text("$p10/ARCHITECTURE.md"),    "# User Custom ARCHITECTURE\n", 'ARCHITECTURE.md is kept' );
    return 1;
}

sub test_init_installs_hook_engines
{
    my ($self) = @_;
    my $p = project( $self, 't11_proj' );
    orphan_branch( $self, $p, 'githooks',
        { 'pre-commit' => "#!/usr/bin/env bash\n# Custom Project Perl / Linter Hook\nperl -e 'print \"custom check\\n\"' || exit 1\n", 'blast-radius-guard' => "# old guard\n" } );
    init_in( $self, $p );
    $self->true_or_die( -x "$p/.githooks/$_", "$_ is executable" ) for qw(aapp-pre-commit blast-radius-guard pre-commit);
    my $hook = text("$p/.githooks/pre-commit");
    $self->true_or_die( $hook =~ /custom check/ && $hook =~ /aapp-pre-commit/, 'the custom pre-commit is kept and wired', $hook );
    $self->true_or_die( index( $hook, '"${0%/*}/aapp-pre-commit"' ) >= 0 && $hook !~ /\bgit\b/, 'the wiring line runs the engine beside it, no git', $hook );

    my $p2       = project( $self, 't11b_proj' );
    my $template = "$ENV{XDG_DATA_HOME}/aapp-kit/templates/aapp-pre-commit";
    my $away     = here('aapp-pre-commit.away');
    rename( $template, $away ) or die "cannot move the engine template aside: $!\n";
    my $r = eval { init_in( $self, $p2 ) };
    my $error = $@;
    rename( $away, $template ) or die "cannot put the engine template back: $!\n";
    die $error if $error;
    $self->true_or_die( $r->{exit} != 0 && $r->{all} =~ /aapp-pre-commit/ && $r->{all} =~ /Detected OS/, 'a kit without a hook engine fails loudly', $r->{all} );
    return 1;
}

sub test_init_links_kit_files
{
    my ($self) = @_;
    my $p         = initialized();
    my $templates = "$ENV{XDG_DATA_HOME}/aapp-kit/templates";
    my %want      = map { ( ".agents/skills/$_" => "$templates/skills/$_" ) } @SKILLS, 'aapp';
    $want{".githooks/$_"} = "$templates/$_" foreach qw(aapp-pre-commit aapp-commit-msg aapp-post-commit aapp-post-rewrite);
    $want{'.githooks/blast-radius-guard'} = "$templates/blast-radius-guard.sh";
    foreach my $path ( sort keys %want ) {
        $self->eq_or_die( ( -l "$p/$path" ? readlink("$p/$path") : 'no link' ), $want{$path}, "$path names the installed kit's file" );
        $self->true_or_die( -e "$p/$path", "$path leads to it" );
    }
    foreach my $dir (qw(.githooks .agents)) {
        $self->eq_or_die( $self->ok_cmd( 'git', '-C', "$p/$dir", 'status', '--porcelain' )->{out}, '', "$dir is clean: the links are ignored" );
        my $tracked = $self->ok_cmd( 'git', '-C', "$p/$dir", 'ls-files' )->{out};
        $self->true_or_die( $tracked !~ m{^(?:aapp-|blast-radius-guard|skills/)}m, "$dir tracks no kit file", $tracked );
    }
    $self->true_or_die( -f "$p/$_" && !-l "$p/$_", "$_ is a file" )
        foreach qw(.githooks/pre-commit .githooks/commit-msg .githooks/post-commit .githooks/post-rewrite);

    put( "$p/.agents/skills/custom-deploy/SKILL.md", "# Custom Deploy\n" );
    $self->eq_or_die( init_in( $self, $p )->{exit}, 0, 'init again' );
    $self->true_or_die( !-l "$p/.agents/skills/custom-deploy" && text("$p/.agents/skills/custom-deploy/SKILL.md") eq "# Custom Deploy\n", "the project's own skill is a file" );
    $self->match_or_die( $self->ok_cmd( 'git', '-C', "$p/.agents", 'status', '--porcelain', '-uall' )->{out}, qr{\A\?\? skills/custom-deploy/SKILL\.md\n\z}, 'and git sees it alone' );

    AAPP::Tests::write_text( "$p/main.py", "print('changed')\n" );
    $self->ok_cmd( 'git', '-C', $p, 'add', 'main.py' );
    my $r = run_in( $self, $p, {}, 'git', 'commit', '-m', 'code without a changelog entry' );
    $self->true_or_die( $r->{exit} != 0 && $r->{all} =~ /CHANGELOG\.md was not updated/, 'a commit runs the linked hook', $r->{all} );
    return 1;
}

sub test_init_replaces_copies_by_links
{
    my ($self) = @_;
    my $p         = project( $self, 'copies' );
    my $templates = "$ENV{XDG_DATA_HOME}/aapp-kit/templates";
    orphan_branch( $self, $p, 'githooks', {
        'aapp-pre-commit'    => "# an old copy\n",
        'blast-radius-guard' => "# an old copy\n",
        'pre-commit'         => text("$templates/pre-commit") . "echo own-check\n",
        '.gitignore'         => 'own-note',
    } );
    orphan_branch( $self, $p, 'agents', {
        'skills/aapp-status/SKILL.md'        => "an old copy\n",
        'skills/aapp-status/stale.txt'       => "stale\n",
        'skills/plan/SKILL.md'               => "an old copy\n",
        'skills/custom-deploy/SKILL.md'      => "# Custom Deploy\n",
    } );
    my $first = init_in( $self, $p );
    $self->eq_or_die( $first->{exit}, 0, 'init succeeds', $first->{all} );
    $self->true_or_die( -l "$p/$_" && -e "$p/$_", "$_ is a link now" )
        foreach qw(.githooks/aapp-pre-commit .githooks/blast-radius-guard .agents/skills/aapp-status .agents/skills/plan);
    my $hooks  = $self->ok_cmd( 'git', '-C', "$p/.githooks", 'ls-tree', '-r', '--name-only', 'HEAD' )->{out};
    my $agents = $self->ok_cmd( 'git', '-C', "$p/.agents",   'ls-tree', '-r', '--name-only', 'HEAD' )->{out};
    $self->true_or_die( $hooks !~ /^(?:aapp-|blast-radius-guard)/m && $hooks =~ /^pre-commit$/m, 'the engines left the githooks branch', $hooks );
    $self->true_or_die( $agents !~ m{^skills/(?:aapp-status|plan)/}m && $agents =~ m{^skills/custom-deploy/SKILL\.md$}m, 'the copies left the agents branch', $agents );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', "$p/$_", 'status', '--porcelain' )->{out}, '', "$_ is clean" ) foreach qw(.githooks .agents);
    $self->match_or_die( text("$p/.githooks/pre-commit"), qr/^echo own-check$/m, "the project's checks are kept" );
    $self->match_or_die( text("$p/.githooks/.gitignore"), qr{\Aown-note\n\n.*^/aapp-pre-commit$}ms, 'the ignore file keeps its own line whole' );
    $self->true_or_die( -f "$templates/skills/aapp-status/SKILL.md" && text("$templates/skills/aapp-status/SKILL.md") !~ /an old copy/, "the kit's own files are untouched" );

    my $state = sub {
        my @heads = map { trim( $self->ok_cmd( 'git', '-C', "$p/$_", 'rev-parse', 'HEAD' )->{out} ) } qw(.githooks .agents);
        my @links = map { $_ . ' ' . ( lstat($_) )[1] } grep {-l} sort( glob("$p/.githooks/*"), glob("$p/.agents/skills/*"), glob("$p/.claude/skills/*") );
        return join( "\n", @heads, @links );
    };
    my $before = $state->();
    $self->eq_or_die( init_in( $self, $p )->{exit}, 0, 'a second init succeeds' );
    $self->eq_or_die( $state->(), $before, 'it makes no commit and leaves every link as it was' );
    return 1;
}

# Usage     : my %env = system_env($self, $name)
# Purpose   : A machine with a system kit only: the kit and its link under ./<name>/usr, an empty home
#             with the git identity.
# Returns   : The environment to run in, no AAPP_LIB in it.
sub system_env
{
    my ( $self, $name ) = @_;
    my $home   = new_home("$name/home");
    my $prefix = here("$name/usr");
    my $kit    = "$prefix/share/aapp-kit";
    File::Path::make_path( "$prefix/bin", $kit );
    AAPP::Tests::copy_tree( "$self->{kit}/$_", "$kit/$_" ) foreach qw(lib templates);
    File::Copy::copy( "$self->{kit}/aapp", "$kit/aapp" ) or die "cannot copy aapp: $!\n";
    chmod( 0755, "$kit/aapp" )                   or die "cannot chmod aapp: $!\n";
    symlink( "$kit/aapp", "$prefix/bin/aapp" )   or die "cannot link aapp: $!\n";
    File::Copy::copy( "$ENV{HOME}/.gitconfig", "$home/.gitconfig" ) or die "cannot copy the git identity: $!\n";
    return ( home_env( $home, "$prefix/bin:$SYSTEM_PATH" ), AAPP_SYSTEM_PREFIX => $prefix, AAPP_LIB => '' );
}

sub test_hooks_find_system_kit
{
    my ($self) = @_;
    my %env = system_env( $self, 'syskit' );
    my $p   = project( $self, 'syskit_proj' );
    my $r   = run_in( $self, $p, \%env, 'aapp', 'init' );
    $self->eq_or_die( $r->{exit}, 0, 'init with a system kit only', $r->{all} );
    $self->eq_or_die( readlink("$p/.githooks/aapp-pre-commit"), "$env{AAPP_SYSTEM_PREFIX}/share/aapp-kit/templates/aapp-pre-commit", 'the links name the system kit' );
    AAPP::Tests::write_text( "$p/main.py", "print('changed')\n" );
    run_in( $self, $p, \%env, 'git', 'add', 'main.py' );
    $r = run_in( $self, $p, \%env, 'git', 'commit', '-m', 'feat: code alone' );
    $self->true_or_die( $r->{exit} != 0 && $r->{all} =~ /CHANGELOG\.md was not updated/, 'the commit hook runs', $r->{all} );
    AAPP::Tests::write_text( "$p/CHANGELOG.md", text("$p/CHANGELOG.md") . "- An entry.\n" );
    run_in( $self, $p, \%env, 'git', 'add', 'CHANGELOG.md' );
    $r = run_in( $self, $p, \%env, 'git', 'commit', '-m', 'feat: code with its entry' );
    $self->eq_or_die( $r->{exit}, 0, 'and lets a right commit pass', $r->{all} );
    $r = run_in( $self, $p, \%env, '.githooks/blast-radius-guard', "$p/.githooks/pre-commit" );
    $self->true_or_die( $r->{exit} == 2 && $r->{all} =~ /strictly prohibited/, 'the guard refuses a hook', $r->{all} );
    return 1;
}

sub test_commit_refuses_without_kit
{
    my ($self) = @_;
    my %env = system_env( $self, 'gonekit' );
    my $kit = "$env{AAPP_SYSTEM_PREFIX}/share/aapp-kit";
    my $p   = project( $self, 'gonekit_proj' );
    my $r   = run_in( $self, $p, \%env, 'aapp', 'init' );
    $self->eq_or_die( $r->{exit}, 0, 'init', $r->{all} );
    my $commit = sub { return run_in( $self, $p, \%env, 'git', 'commit', '--allow-empty', '-m', $_[0] ); };
    my $head   = sub { return trim( $self->ok_cmd( 'git', '-C', $p, 'rev-parse', 'HEAD' )->{out} ); };
    my $before = $head->();

    rename( $kit, "$kit.away" ) or die "cannot move the kit: $!\n";
    $r = $commit->('chore: no kit');
    $self->true_or_die( $r->{exit} != 0 && $r->{all} =~ /\[ pre-commit \] .*INSPECTION-ONLY mode.*'aapp init'.*aapp install/s, 'pre-commit refuses: inspection-only, with the install command', $r->{all} );
    {
        local $env{SKIP_BLAST_RADIUS} = 1;
        $r = $commit->('chore: no kit');
        $self->true_or_die( $r->{exit} != 0 && $r->{all} =~ /INSPECTION-ONLY mode/, 'SKIP_BLAST_RADIUS does not bypass it', $r->{all} );
    }
    unlink("$p/.githooks/pre-commit") or die "cannot remove the wrapper: $!\n";
    $r = $commit->('chore: no kit');
    $self->true_or_die( $r->{exit} != 0 && $r->{all} =~ /\[ commit-msg \] .*INSPECTION-ONLY mode.*'aapp init'.*aapp install/s, 'so does commit-msg', $r->{all} );
    $self->eq_or_die( $head->(), $before, 'nothing was committed' );

    rename( "$kit.away", $kit ) or die "cannot move the kit back: $!\n";
    unlink( glob("$p/.githooks/aapp-*") );
    $self->true_or_die( $commit->('chore: no links')->{exit} != 0, 'a missing link refuses too' );
    $r = run_in( $self, $p, \%env, 'aapp', 'init' );
    $self->eq_or_die( $r->{exit}, 0, 'init runs without the links', $r->{all} );
    $r = $commit->('chore: kit is back');
    $self->eq_or_die( $r->{exit}, 0, 'and the commit passes again', $r->{all} );
    return 1;
}

sub test_hook_files_run_on_sh
{
    my ($self) = @_;
    my $templates = "$self->{kit}/templates";
    my $guard     = 'blast-radius-guard.sh';
    # Each wrapper, and whether its engine's failure and absence stop git
    my %stops = ( 'pre-commit' => 1, 'commit-msg' => 1, 'post-commit' => 0, 'post-rewrite' => 0 );
    foreach my $name ( sort( keys %stops ), $guard ) {
        my $text = text("$templates/$name");
        $self->match_or_die( $text, qr{\A#!/bin/sh\n}, "$name starts with sh" );
        $self->true_or_die( $text !~ /\becho\b/, "$name prints with printf" );
    }

    my $dir = here('sh hooks');
    File::Path::make_path($dir);
    foreach my $name ( sort keys %stops ) {
        File::Copy::copy( "$templates/$name", "$dir/$name" ) or die "cannot copy $name: $!\n";
        my $engine = "$dir/aapp-$name";
        my $run    = sub {
            my $r = $self->run_cmd( '/bin/sh', "$dir/$name", 'a b', '', '*' );
            $r->{all} = $r->{out} . $r->{err};
            return $r;
        };
        AAPP::Tests::write_text( $engine, qq{#!/bin/sh\nprintf '<%s>' "\$@"\n} );
        chmod( 0755, $engine ) or die "cannot chmod $engine: $!\n";
        my $r = $run->();
        $self->eq_or_die( "$r->{exit} $r->{all}", '0 <a b><><*>', "$name hands its arguments to the engine" );

        AAPP::Tests::write_text( $engine, "#!/bin/sh\nexit 3\n" );
        $r = $run->();
        $self->eq_or_die( $r->{exit}, $stops{$name}, "$name with a failing engine" );

        unlink($engine) or die "cannot remove $engine: $!\n";
        $r = $run->();
        $self->eq_or_die( $r->{exit}, $stops{$name}, "$name without its engine" );
        if ( $stops{$name} ) {
            $self->match_or_die( $r->{err}, qr/\A\[ ERROR  \] \[ \Q$name\E \] The hook 'aapp-\Q$name\E' was not found.*\n.*\n.*INSPECTION-ONLY mode\.\n.*\n.*'aapp init' here:\n     git clone .*aapp install\n\z/, "$name says why, a line each" );
        } else {
            $self->eq_or_die( $r->{all}, '', "$name says nothing" );
        }
    }

    local $ENV{AAPP_LIB} = "$dir/no\\new lib";
    my $r = $self->run_cmd( '/bin/sh', "$templates/$guard", "$dir/x" );
    $self->eq_or_die( $r->{exit}, 2, 'the guard refuses without the library' );
    $self->true_or_die( index( $r->{err}, "Perl core missing: perl and $dir/no\\new lib/AAPP/JSON.pm are required." ) >= 0, 'naming the path as it is', $r->{err} );
    return 1;
}

# Usage     : my $m = root_machine($self, $name [, $sudo])
# Purpose   : The machine of t/core/system_install.t (root is faked, 'aapp' exists) with a home of its own
#             in ./<name>/home; with 'sudo', user lorand of that home called through it.
# Returns   : The machine with { home, env }: the variables a command there runs with.
sub root_machine
{
    my ( $self, $name, $sudo ) = @_;
    require "$self->{kit}/t/core/system_install.t";
    my $home = new_home("$name/home");
    my $m    = AAPP::T::Core::SystemInstall::machine( $name, user_by_id => sub { return ( 'lorand', 'x', 1000, 1000, '', '', '', $home, '/bin/sh' ); } );
    $m->{home} = $home;
    $m->{env}  = { home_env($home), SUDO_UID => $sudo ? 1000 : '', DOAS_USER => '' };
    return $m;
}

# Usage     : my $r = root_call($self, $machine, $dir, 'install' [, 'system'])
# Purpose   : Runs install, upgrade or uninstall as root of that machine, started from the kit in a folder.
# Returns   : { exit, message, text, record }: the exit code of the result, its message, all the output, and
#             the calls that changed an owner or a user.
sub root_call
{
    my ( $self, $m, $dir, $verb, @words ) = @_;
    my $module = 'AAPP::Runner::' . ucfirst($verb);
    local @ENV{ keys %{ $m->{env} } } = values %{ $m->{env} };
    local $ENV{AAPP_SCRIPT_DIR} = $dir;
    local $AAPP::Config::system_only = 1;    # as root_run sets it before the command
    AAPP::Tests::write_text( $m->{record}, '' );
    my $r = $self->in_dir( $dir, sub { return AAPP::T::Core::SystemInstall::on( $m, sub { return scalar $self->perl_call( {}, $module, 'run', $module, @words ); } ); } );
    return { exit => $AAPP::Constants::EXIT_FOR{ $r->{ret}[0]{rc} }, message => $r->{ret}[0]{message}, text => $r->{out} . $r->{err}, record => text( $m->{record} ) };
}

# Usage     : my $url = newer_kit($self, $name)
# Purpose   : A kit clone in ./<name> of version 99.9.9 whose own install copies one more file, NEW.md.
# Returns   : Its path, for AAPP_UPSTREAM_URL.
sub newer_kit
{
    my ( $self, $name ) = @_;
    my $dir = kit_clone( $self, $name );
    put( "$dir/aapp", text("$dir/aapp") =~ s/^AAPP_VERSION="[^"]*"/AAPP_VERSION="99.9.9"/mr );
    my $install = "$dir/lib/AAPP/Runner/Install.pm";
    put( $install, text($install) =~ s/KIT_FILES   = qw\(aapp /KIT_FILES   = qw(aapp NEW.md /r );
    put( "$dir/NEW.md", "new\n" );
    $self->in_dir( $dir, sub { $self->ok_cmd( 'git', 'add', '.' ); $self->ok_cmd( 'git', 'commit', '-qm', 'newer' ); } );
    return $dir;
}

sub test_system_install
{
    my ($self) = @_;
    my $m   = root_machine( $self, 'sysinst', 1 );
    my $dir = kit_clone( $self, 'sysinst_installer' );
    my $r   = root_call( $self, $m, $dir, 'install' );
    $self->eq_or_die( $r->{exit}, 0, 'install under sudo', "$r->{message}\n$r->{text}" );
    $self->true_or_die( -x "$m->{kit}/aapp" && -f "$m->{kit}/$_", "the kit holds $_" ) foreach qw(lib/AAPP/Runner.pm templates/seeds/AGENTS.md MANUAL.md);
    $self->eq_or_die( readlink("$m->{prefix}/bin/aapp"), "$m->{kit}/aapp", 'the link in bin' );
    $self->match_or_die( $r->{record}, qr/^uid 1000\n.*^chown 990:980 /ms, 'copied as the caller, given to aapp' );
    $self->true_or_die( !-d $dir && $r->{text} =~ /Consumed installer directory/, "the installer clone is consumed, and the caller's process says so", $r->{text} );
    $self->true_or_die( !glob("$m->{home}/{*,.[a-z]*}"), "nothing is written into the caller's home" );
    my $run = run_in( $self, here(''), { %{ $m->{env} }, AAPP_SYSTEM_PREFIX => $m->{prefix}, AAPP_LIB => '' }, "$m->{prefix}/bin/aapp", 'version' );
    $self->eq_or_die( trim( $run->{all} ), 'aapp version ' . kit_version($self), 'the installed kit runs through its link' );

    my $own = "$m->{home}/.local/share/aapp-kit";
    AAPP::Tests::copy_tree( $m->{kit}, $own );
    $r = root_call( $self, $m, kit_clone( $self, 'sysinst_installer' ), 'install' );
    $self->true_or_die( $r->{exit} == 0 && $r->{text} =~ /home install is still there.*\Q$own\E/, 'a home install is named in a warning', $r->{text} );
    $r = root_call( $self, $m, $own, 'install' );
    $self->true_or_die( $r->{exit} != 0 && $r->{message} =~ /is the installed kit itself/ && -f "$own/lib/AAPP/Runner.pm", 'an installed kit is no source, and is kept', $r->{message} );
    $r = root_call( $self, $m, $m->{kit}, 'install' );
    $self->true_or_die( $r->{exit} != 0 && -f "$m->{kit}/lib/AAPP/Runner.pm", "also the system's", $r->{message} );

    $r = root_call( $self, $m, $m->{kit}, 'uninstall' );
    $self->true_or_die( $r->{exit} == 0 && !-e $m->{kit} && !-l "$m->{prefix}/bin/aapp" && -d $own, 'uninstall removes the kit and the link, not the home install', "$r->{message}\n$r->{text}" );
    $self->eq_or_die( join( ',', AAPP::T::Core::SystemInstall::leftovers($m) ), '', 'and leaves nothing beside it' );
    return 1;
}

sub test_uninstall_keeps_logs
{
    my ($self) = @_;
    my $m    = root_machine( $self, 'syslogs', 1 );
    my $file = "$m->{logs}/kit.log";
    root_call( $self, $m, kit_clone( $self, 'syslogs_installer' ), 'install' );
    $self->true_or_die( -f $file, 'install makes the log' );
    put( $file, "a line\n" );
    my $r = root_call( $self, $m, $m->{kit}, 'uninstall' );
    $self->true_or_die( !-e $m->{kit} && text($file) eq "a line\n", 'uninstall keeps it', $r->{text} );
    $self->match_or_die( $r->{message}, qr/logs were kept: \Q$m->{logs}\E/, 'and says where it is' );
    return 1;
}

sub test_system_word
{
    my ($self) = @_;
    my $m   = root_machine( $self, 'sysword' );
    my $r   = root_call( $self, $m, kit_clone( $self, 'sysword_a' ), 'install' );
    $self->true_or_die( -f "$m->{home}/.local/share/aapp-kit/aapp" && !-e $m->{kit}, 'root without a caller installs into its home', "$r->{message}\n$r->{text}" );
    File::Path::remove_tree("$m->{home}/.local");

    my $dir = kit_clone( $self, 'sysword_b' );
    $r = root_call( $self, $m, $dir, 'install', 'system' );
    $self->true_or_die( $r->{exit} == 0 && -x "$m->{kit}/aapp" && !-e "$m->{home}/.local", "'install system' goes to the system's folder", "$r->{message}\n$r->{text}" );
    $self->true_or_die( $r->{record} !~ /^uid/m && -d $dir, 'copied by root itself, the clone kept', $r->{record} );

    local $ENV{AAPP_UPSTREAM_URL} = newer_kit( $self, 'sysword_new' );
    $r = root_call( $self, $m, $m->{kit}, 'upgrade' );
    $self->true_or_die( $r->{exit} != 0 && $r->{message} =~ m{\Q$m->{prefix}\E/bin/aapp upgrade system}, "'upgrade' alone refuses, naming the command", $r->{message} );
    $r = root_call( $self, $m, $m->{kit}, 'upgrade', 'system' );
    $self->true_or_die( $r->{exit} == 0 && $r->{record} =~ /^uid 990$/m, "'upgrade system' copies as aapp", "$r->{message}\n$r->{text}" );
    $self->true_or_die( text("$m->{kit}/aapp") =~ /^AAPP_VERSION="99\.9\.9"$/m && $r->{message} =~ /99\.9\.9/, 'the new version is installed and named', $r->{message} );
    $self->true_or_die( -f "$m->{kit}/NEW.md", "copied by the new kit's own code" );

    local $ENV{AAPP_UPSTREAM_URL} = here('sysword_none');
    $r = root_call( $self, $m, $m->{kit}, 'upgrade', 'system' );
    $self->true_or_die( $r->{exit} != 0 && -f "$m->{kit}/NEW.md", 'a failed fetch leaves the installed kit', $r->{message} );
    $m->{sys}{euid} = sub { return 1000; };
    $r = root_call( $self, $m, $dir, 'install', 'system' );
    $self->true_or_die( $r->{exit} != 0 && $r->{message} =~ m{sudo \Q$dir\E/aapp install}, "a plain user's 'install system' refuses, naming the command", $r->{message} );
    return 1;
}

sub test_system_kit_needs_sudo
{
    my ($self) = @_;
    my %env = system_env( $self, 'syssudo' );
    foreach my $verb (qw(upgrade uninstall)) {
        my $r = run_in( $self, $env{HOME}, \%env, 'aapp', $verb );
        $self->true_or_die( $r->{exit} == 1 && $r->{all} =~ m{sudo \Q$env{AAPP_SYSTEM_PREFIX}\E/bin/aapp $verb}, "$verb refuses, its hint with the full path", $r->{all} );
    }
    $self->true_or_die( -f "$env{AAPP_SYSTEM_PREFIX}/share/aapp-kit/lib/AAPP/Runner.pm" && -l "$env{AAPP_SYSTEM_PREFIX}/bin/aapp", 'nothing is changed' );
    return 1;
}

sub test_develop_refuses_with_system_kit
{
    my ($self) = @_;
    my %env = system_env( $self, 'sysdev' );
    my $kit = kit_clone( $self, 'sysdev_kit' );
    my $r   = run_in( $self, $kit, \%env, './aapp', 'develop' );
    $self->true_or_die( $r->{exit} == 1 && $r->{all} =~ m{sudo \Q$env{AAPP_SYSTEM_PREFIX}\E/bin/aapp uninstall}, 'refused, naming how to remove it', $r->{all} );
    $self->true_or_die( !-e "$env{HOME}/.local", 'nothing is linked' );
    return 1;
}

sub test_commands_refuse_under_sudo
{
    my ($self) = @_;
    my $ask = sub {
        my ( $m, $command ) = @_;
        local @ENV{ keys %{ $m->{env} } } = values %{ $m->{env} };
        local $AAPP::Config::system_only = 0;
        my ($why) = AAPP::T::Core::SystemInstall::on( $m, sub { return AAPP::SystemInstall::root_run( ref($command) ? @{$command} : $command ); } );
        return ( $why // '' ) . ( $AAPP::Config::system_only ? 'system only' : '' );
    };
    my $sudo = root_machine( $self, 'refuse', 1 );
    my $root = root_machine( $self, 'refuse' );
    foreach my $command ( 'init', 'plan done', 'status', 'develop', 'some-plugin' ) {
        $self->match_or_die( $ask->( $sudo, $command ), qr/^'aapp \Q$command\E' does not run under sudo.*as lorand, without sudo\.system only$/, "'$command' refuses under sudo, asking no git" );
        $self->eq_or_die( $ask->( $root, $command ), '', "'$command' runs for root without sudo, with its settings" );
    }
    $self->eq_or_die( $ask->( $sudo, $_ ), 'system only', "'$_' runs under sudo, with the system's settings" ) foreach qw(install upgrade uninstall version help);
    $self->match_or_die( $ask->( $sudo, [ 'hooks', 'add' ] ), qr/does not run under sudo/, "'hooks add' refuses under sudo on a home install" );
    $self->eq_or_die( $ask->( $root, [ 'hooks', 'add' ] ), '', 'and runs as any command for root without sudo' );
    AAPP::T::Core::SystemInstall::fill( $sudo->{kit}, 'the system kit' );
    foreach my $word (qw(add remove)) {
        $self->eq_or_die( $ask->( $_, [ 'hooks', $word ] ), 'system only', "with a system kit 'hooks $word' runs as root" ) foreach $sudo, $root;
    }
    foreach my $word (qw(set add unset)) {
        $self->eq_or_die( $ask->( $_, [ 'config', $word ] ), 'system only', "so does 'config $word'" ) foreach $sudo, $root;
    }
    $self->match_or_die( $ask->( $sudo, [ 'hooks',  $_ ] ), qr/^'aapp hooks' does not run under sudo/,  "'hooks $_' still refuses" )  foreach qw(list test);
    $self->match_or_die( $ask->( $sudo, [ 'config', $_ ] ), qr/^'aapp config' does not run under sudo/, "'config $_' still refuses" ) foreach qw(get list);
    $sudo->{sys}{euid} = sub { return 1000; };
    $self->eq_or_die( $ask->( $sudo, $_ ), '', "a plain user's '$_' is not affected" ) foreach qw(init install);
    return 1;
}

sub test_claude_settings_merged
{
    my ($self) = @_;
    my $p12 = initialized();
    $self->match_or_die( text("$p12/.claude/settings.json"), qr/blast-radius-guard/, 'a fresh init writes the guard' );
    my $p13 = project( $self, 't13_proj' );
    File::Path::make_path("$p13/.claude");
    AAPP::Tests::write_text( "$p13/.claude/settings.json",
        qq({\n  "userCustomSetting": true,\n  "hooks": {\n    "PostToolUse": [\n      {\n        "matcher": ".*",\n        "hooks": [{"type": "command", "command": "echo done"}]\n      }\n    ]\n  }\n}\n) );
    init_in( $self, $p13 );
    my $settings = text("$p13/.claude/settings.json");
    $self->true_or_die( $settings =~ /"userCustomSetting": true/ && $settings =~ /blast-radius-guard/ && $settings =~ /PostToolUse/, 'existing settings are merged', $settings );
    init_in( $self, $p13 );
    $self->eq_or_die( scalar( () = text("$p13/.claude/settings.json") =~ /blast-radius-guard/g ), 1, 'a rerun adds no duplicate' );
    return 1;
}

sub test_hooks_path_interop
{
    my ($self) = @_;
    my $warn  = 'existing hook configuration was detected';
    my $hooks = sub { my ($dir) = @_; return trim( run_in( $self, $dir, {}, 'git', 'config', '--get', 'core.hooksPath' )->{out} ); };

    my $p15 = project( $self, 't15_proj' );
    my $out = init_in( $self, $p15 )->{all};
    $self->true_or_die( $hooks->($p15) eq '.githooks' && index( $out, $warn ) < 0, 'an unset hooks path is set quietly', $out );

    my $p16 = project( $self, 't16_proj' );
    run_in( $self, $p16, {}, 'git', 'config', 'core.hooksPath', '.githooks' );
    $out = init_in( $self, $p16 )->{all};
    $self->true_or_die( $hooks->($p16) eq '.githooks' && index( $out, $warn ) < 0, 'the kit hooks path is left quietly', $out );

    my $p17 = project( $self, 't17_proj' );
    run_in( $self, $p17, {}, 'git', 'config', 'core.hooksPath', '.husky' );
    $out = init_in( $self, $p17 )->{all};
    $self->true_or_die( $hooks->($p17) eq '.husky' && -f "$p17/.githooks/pre-commit" && index( $out, q{core.hooksPath is currently set to: '.husky'} ) >= 0,
        'a foreign hooks path is left, with the wiring line', $out );

    my $p18 = project( $self, 't18_proj' );
    AAPP::Tests::write_text( "$p18/.git/hooks/pre-commit", "#!/bin/sh\n" );
    chmod( 0755, "$p18/.git/hooks/pre-commit" ) or die "cannot chmod: $!\n";
    $out = init_in( $self, $p18 )->{all};
    $self->true_or_die( $hooks->($p18) eq '' && index( $out, q{Executable hook found at '.git/hooks/pre-commit'} ) >= 0, 'an executable .git/hooks/pre-commit is left, with the wiring line', $out );
    $self->true_or_die( index( $out, q{"./.githooks/aapp-pre-commit" || exit 1} ) >= 0 && $out !~ /rev-parse/, 'the wiring line runs no git', $out );

    my $p19 = project( $self, 't19_proj' );
    File::Path::make_path("$p19/.husky");
    AAPP::Tests::write_text( "$p19/.husky/pre-commit", "#!/bin/sh\n\"./.githooks/pre-commit\" || exit 1\n" );
    chmod( 0755, "$p19/.husky/pre-commit" ) or die "cannot chmod: $!\n";
    run_in( $self, $p19, {}, 'git', 'config', 'core.hooksPath', '.husky' );
    init_in( $self, $p19 );
    File::Path::make_path("$p19/.plans/current");
    AAPP::Tests::plan_hand_edit(
        "$p19/.plans/current/plan.md",
        join( '', map {"$_\n"} AAPP::Doc::Plan->default_heading('Blast Radius'),
            $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => 'a.py', why => 'modify' } ), $AAPP::Doc::Targets::OOB_HEADING )
    );
    AAPP::Tests::write_text( "$p19/forbidden.py", "unauthorized\n" );
    run_in( $self, $p19, {}, 'git', 'add', 'forbidden.py' );
    $self->true_or_die( run_in( $self, $p19, {}, 'git', 'commit', '-m', 'violating commit' )->{exit} != 0, 'the wired custom hook refuses a violation' );
    return 1;
}

sub test_init_collisions_and_restore
{
    my ($self) = @_;
    my $p21 = project( $self, 't21_proj' );
    File::Path::make_path("$p21/templates");
    AAPP::Tests::write_text( "$p21/templates/index.html", "<h1>Flask App</h1>\n" );
    init_in( $self, $p21 );
    $self->file_exists_or_die("$p21/templates/index.html");

    my $p22 = project( $self, 't22_proj' );
    File::Path::make_path("$p22/.plans");
    AAPP::Tests::write_text( "$p22/.plans/custom.txt", "custom non-worktree content\n" );
    $self->match_or_die( init_in( $self, $p22 )->{all}, qr/exists as a normal directory, not an AAPP worktree/, 'a plain .plans/ is refused' );

    my $remote = project( $self, 't23_remote' );
    orphan_branch( $self, $remote, 'plans', { 'current/p.md' => "# Remote Plan\n" } );
    my $local = here('t23_local');
    $self->ok_cmd( 'git', 'clone', '-q', $remote, $local );
    my $r = init_in( $self, $local );
    $self->eq_or_die( $r->{exit}, 0, 'init in a clone succeeds', $r->{all} );
    $self->file_exists_or_die("$local/.plans/current/p.md");
    return 1;
}

# Usage     : my ($home, $r) = install_into($self, $name)
# Purpose   : Installs a fresh kit clone ./<name>_installer into the new home ./<name>_home.
# Returns   : (the home, the install's result).
sub install_into
{
    my ( $self, $name, $path ) = @_;
    my $home      = new_home("${name}_home");
    my $installer = kit_clone( $self, "${name}_installer" );
    my $r         = run_in( $self, $installer, { home_env( $home, $path ) }, './aapp', 'install' );
    return ( $home, $r, $installer );
}

sub test_install_creates_and_consumes
{
    my ($self) = @_;
    my ( $home, $r, $installer ) = install_into( $self, 't24' );
    my $share = "$home/.local/share/aapp-kit";
    $self->eq_or_die( $r->{exit}, 0, 'install succeeds', $r->{all} );
    $self->true_or_die( -x "$home/.local/bin/aapp", 'the binary is installed' );
    $self->file_exists_or_die("$share/$_")
        for qw(templates/pre-commit templates/documents/plan-template.md templates/seeds/AGENTS.md lib/AAPP/Runner.pm);
    my @bash = ( glob("$share/lib/*.sh"), glob("$share/templates/*.sh") );
    $self->true_or_die( "@bash" eq "$share/templates/blast-radius-guard.sh", 'no bash library is installed, only the guard', "@bash" );
    $self->true_or_die( !-d $installer, 'the installer clone is consumed' );
    return 1;
}

sub test_install_keeps_folders_it_must_not_consume
{
    my ($self) = @_;
    my $home = new_home('t25b_home');
    my $kit  = kit_clone( $self, 't25b_installer' );
    my $r    = run_in( $self, $kit, { home_env($home) }, './aapp', 'install', '--keep' );
    $self->true_or_die( $r->{exit} != 0 && $r->{all} =~ /'--keep'.*see 'aapp help install'/ && -d $kit && !-e "$home/.local/bin/aapp",
        '--keep is refused naming it, nothing installed, the folder kept', $r->{all} );

    $home = new_home('t25c_home');
    $kit  = kit_clone( $self, 't25c_installer' );
    AAPP::Tests::write_text( "$kit/user_data.txt", '' );
    $r = run_in( $self, $kit, { home_env($home) }, './aapp', 'install' );
    $self->true_or_die( $r->{exit} == 0 && -f "$kit/user_data.txt", 'a folder with extra files is kept', $r->{all} );

    $home = new_home('t25d_home');
    $kit  = kit_clone( $self, 't25d_installer' );
    AAPP::Tests::write_text( "$kit/templates/pre-commit", text("$kit/templates/pre-commit") . "# uncommitted change\n" );
    $r = run_in( $self, $kit, { home_env($home) }, './aapp', 'install' );
    $self->true_or_die( $r->{exit} == 0 && -d $kit, 'a folder with uncommitted changes is kept', $r->{all} );

    $home = new_home('t25e_home');
    my $parent = kit_clone( $self, 't25e_parent' );
    my $wt     = here('t25e_wt');
    run_in( $self, $parent, {}, 'git', 'worktree', 'add', $wt, '-b', 'wt_branch', '-q' );
    $r = run_in( $self, $wt, { home_env($home) }, './aapp', 'install' );
    $self->true_or_die( $r->{exit} == 0 && -d $wt && -f "$wt/.git", 'a linked worktree is kept', $r->{all} );
    return 1;
}

sub test_installed_kit_runs_from_path
{
    my ($self) = @_;
    my ( $home, $r ) = install_into( $self, 't26' );
    $self->eq_or_die( $r->{exit}, 0, 'install succeeds', $r->{all} );
    my $share = "$home/.local/share/aapp-kit";
    $self->true_or_die( -f "$share/lib/AAPP/JSON.pm" && !-e "$share/tests" && !-e "$share/t", 'the installed kit holds lib/ and no tests' );
    my $p   = project( $self, 't27_proj' );
    my %env = home_env( $home, "$home/.local/bin:$ENV{PATH}" );
    $r = run_in( $self, $p, \%env, 'aapp', 'init' );
    $self->true_or_die( $r->{exit} == 0 && -d "$p/.plans" && -d "$p/.agents" && -x "$home/.local/bin/aapp", 'aapp init runs from the path', $r->{all} );
    my $kit = kit_clone( $self, 't28_kit' );
    $r = run_in( $self, $kit, \%env, './aapp', 'install' );
    $self->match_or_die( $r->{all}, qr/is already in your PATH/, 'a bin directory on the path is reported' );
    return 1;
}

sub test_install_fresh_bin_advises_relogin
{
    my ($self) = @_;
    my ( $home, $r ) = install_into( $self, 't29', $SYSTEM_PATH );
    $self->true_or_die( $r->{all} =~ /logging out and/ && $r->{all} =~ /back in will automatically add it/, 'advice to log in again', $r->{all} );
    $self->true_or_die( !-e "$home/.bashrc" && !-e "$home/.profile", 'no rc file is written' );
    return 1;
}

sub test_uninstall_leaves_no_trace
{
    my ($self) = @_;
    my $home = new_home('t30_home');
    my $rc   = qq{export PATH="\$HOME/.local/bin:\$PATH"\n};
    AAPP::Tests::write_text( "$home/.bashrc", $rc );
    my $kit = kit_clone( $self, 't30_installer' );
    run_in( $self, $kit, { home_env( $home, $SYSTEM_PATH ) }, './aapp', 'install' );
    my $r = run_in( $self, Cwd::getcwd(), { home_env( $home, $SYSTEM_PATH ) }, "$home/.local/bin/aapp", 'uninstall' );
    $self->eq_or_die( $r->{exit}, 0, 'uninstall succeeds', $r->{all} );
    $self->true_or_die( !-e "$home/.local/bin/aapp" && !-e "$home/.local/share/aapp-kit", 'the binary and the share directory are gone' );
    $self->true_or_die( -d "$home/.local/bin" && -d "$home/.local/share", 'the shared directories stay' );
    $self->eq_or_die( text("$home/.bashrc"), $rc, 'the rc file is untouched' );
    return 1;
}

sub test_status_prints_four_pillars
{
    my ($self) = @_;
    my $p   = initialized();
    my $out = run_in( $self, $p, {}, 'aapp', 'status' )->{all};
    $self->match_or_die( $out, qr/\Q$_\E/, "the $_ pillar" ) for 'SHIPPED', 'ISSUES', 'PLANS', 'PICKUP QUEUE';
    return 1;
}

sub test_install_keeps_develop_kit_folder
{
    my ($self) = @_;
    my $kit  = kit_clone( $self, 'aapp-develop-kit' );
    my $home = new_home('t32_home');
    run_in( $self, $kit, { home_env( $home, $SYSTEM_PATH ) }, './aapp', 'install' );
    $self->true_or_die( -d $kit && -f "$kit/aapp", 'the develop folder is kept' );
    return 1;
}

sub test_unclosed_protocol_marker_preserves_file
{
    my ($self) = @_;
    my $p = initialized();
    AAPP::Tests::write_text( "$p/.agents/AGENTS.md",
        "# Custom Header\n<!-- AAPP-PROTOCOL:START v1.0.0 -->\nSome content that was not closed properly\n# Important custom notes that must not be deleted\n" );
    my $out = init_in( $self, $p )->{all};
    $self->true_or_die( index( $out, 'Found unclosed <!-- AAPP-PROTOCOL:START --> marker' ) >= 0, 'the unclosed block is reported', $out );
    $self->match_or_die( text("$p/.agents/AGENTS.md"), qr/Important custom notes that must not be deleted/, 'the file is left intact' );
    return 1;
}

sub test_develop_links_live_clone
{
    my ($self) = @_;
    my $home = new_home('t34_home');
    my $kit  = kit_clone( $self, 't34_dev_kit' );
    my $r    = run_in( $self, $kit, { home_env( $home, $SYSTEM_PATH ) }, './aapp', 'develop' );
    my $share = "$home/.local/share/aapp-kit";
    $self->true_or_die( -l "$home/.local/bin/aapp" && -l $share, 'the binary and the share directory are links', $r->{all} );
    AAPP::Tests::write_text( "$kit/lib/verbs.tsv", text("$kit/lib/verbs.tsv") . "# test_live_marker=1\n" );
    $self->match_or_die( text("$share/lib/verbs.tsv"), qr/test_live_marker=1/, 'an edit in the clone is live' );
    $self->true_or_die( -d $kit, 'the clone is not consumed' );
    $r = run_in( $self, $kit, { home_env( $home, "$home/.local/bin:$SYSTEM_PATH" ) }, 'aapp', 'develop' );
    $self->true_or_die( $r->{exit} == 0 && readlink($share) eq Cwd::realpath($kit), 'run through the link, it links the clone again', $r->{all} );
    ( $home, $r ) = install_into( $self, 't34_copy' );
    $r = run_in( $self, $kit, { home_env( $home, "$home/.local/bin:$SYSTEM_PATH" ) }, 'aapp', 'develop' );
    $self->true_or_die( $r->{exit} == 1 && -f "$home/.local/share/aapp-kit/lib/AAPP/Runner.pm", 'an installed copy is refused and kept', $r->{all} );
    return 1;
}

sub test_develop_refuses_argument
{
    my ($self) = @_;
    my $home = new_home('t34r_home');
    my $kit  = kit_clone( $self, 't34r_dev_kit' );
    my $r    = run_in( $self, $kit, { home_env( $home, $SYSTEM_PATH ) }, './aapp', 'develop', 'extra' );
    $self->eq_or_die( $r->{exit}, 1, 'refused', $r->{all} );
    $self->match_or_die( $r->{all}, qr/'extra'.*see 'aapp help develop'/, 'naming the argument and aapp help develop' );
    $self->true_or_die( !-e "$home/.local/bin/aapp" && !-e "$home/.local/share/aapp-kit", 'nothing is linked' );
    return 1;
}

sub test_linked_kit_runs_as_real_path
{
    my ($self) = @_;
    my $home = new_home('t34l_home');
    my $kit  = do { local @CLONE_PARTS = ( @CLONE_PARTS, 't' ); kit_clone( $self, 't34l_dev_kit' ) };
    my %env  = home_env( $home, "$home/.local/bin:$SYSTEM_PATH" );
    my $r    = run_in( $self, $kit, \%env, './aapp', 'develop' );
    $self->true_or_die( -l "$home/.local/share/aapp-kit", 'the share directory is a link', $r->{all} );
    my $real = Cwd::realpath($kit);
    $r = run_in( $self, initialized(), \%env, 'aapp', 'hooks', 'list' );
    $self->match_or_die( $r->{all}, qr/Location:\s+\Q$real\E\/examples\/hooks\//, 'the kit is named by its real path, not the link' );
    $r = run_in( $self, $kit, \%env, 'aapp', 'test', 'file', 'test_engine', 'quiet' );
    $self->match_or_die( $r->{all}, qr/Test Summary: 1\/1 files passed/, 'a test run through the link loads each test file once', $r->{all} );
    return 1;
}

sub test_develop_hook_seeding
{
    my ($self) = @_;
    my $home  = new_home('t34b_home');
    my $kit   = kit_clone( $self, 't34b_dev_kit' );
    my %env   = home_env( $home, $SYSTEM_PATH );
    my $block = qr/^# >>> aapp-pre-commit-develop \(P-34\) >>>$/m;
    init_in( $self, $kit );
    $self->true_or_die( -d "$kit/.githooks" && !-e "$kit/.githooks/aapp-pre-commit-develop", 'absent after init' );
    run_in( $self, $kit, \%env, './aapp', 'develop' );
    my $first = text("$kit/.githooks/pre-commit");
    $self->true_or_die( -x "$kit/.githooks/aapp-pre-commit-develop" && scalar( () = $first =~ /$block/g ) == 1, 'seeded once by develop', $first );
    $self->eq_or_die( readlink("$kit/.githooks/aapp-pre-commit-develop"), "$home/.local/share/aapp-kit/templates/aapp-pre-commit-develop", 'as a link to the installed kit' );
    run_in( $self, $kit, \%env, './aapp', 'develop' );
    $self->eq_or_die( text("$kit/.githooks/pre-commit"), $first, 'a second develop changes nothing' );
    run_in( $self, $kit, \%env, './aapp', 'uninstall' );
    $self->true_or_die( !-l "$kit/.githooks/aapp-pre-commit-develop" && text("$kit/.githooks/pre-commit") !~ /aapp-pre-commit-develop/,
        'uninstall removes the engine and its wrapper block' );
    return 1;
}

sub test_install_after_develop
{
    my ($self) = @_;
    my $home = new_home('t35_home');
    my $dev  = kit_clone( $self, 't35_dev_kit' );
    my %env  = home_env( $home, $SYSTEM_PATH );
    run_in( $self, $dev, \%env, './aapp', 'develop' );
    my $installer = kit_clone( $self, 't35_installer' );
    run_in( $self, $installer, \%env, './aapp', 'install' );
    my $share = "$home/.local/share/aapp-kit";
    $self->true_or_die( -f "$dev/lib/AAPP/Runner.pm", 'the develop source is kept' );
    $self->true_or_die( -d $share && !-l $share && !-l "$home/.local/bin/aapp", 'the links are replaced with copies' );
    return 1;
}

sub test_uninstall_cleans_dangling_links
{
    my ($self) = @_;
    my $home = new_home('t36_home');
    my $kit  = kit_clone( $self, 't36_dev_kit' );
    my %env  = home_env( $home, $SYSTEM_PATH );
    run_in( $self, $kit, \%env, './aapp', 'develop' );
    File::Path::remove_tree($kit);
    my $outside = here('t36_outside');
    File::Path::make_path($outside);
    my $r = run_in( $self, $outside, \%env, "$self->{kit}/aapp", 'uninstall' );
    $self->true_or_die( !-e "$home/.local/bin/aapp" && !-l "$home/.local/bin/aapp", 'the binary link is gone', $r->{all} );
    $self->true_or_die( !-e "$home/.local/share/aapp-kit" && !-l "$home/.local/share/aapp-kit", 'the share link is gone', $r->{all} );
    $self->match_or_die( $r->{all}, qr/Removed/, 'saying so' );
    return 1;
}

sub test_claude_settings_decoupled
{
    my ($self) = @_;
    my $p    = initialized();
    my $link = "$p/.claude/settings.json";
    $self->true_or_die( -l $link && readlink($link) eq '../.agents/claude/settings.json' && -f "$p/.agents/claude/settings.json", 'the settings link to .agents/claude' );
    $self->match_or_die( text($link), qr/blast-radius-guard/, 'holding the guard' );
    $self->true_or_die( grep( { $_ eq '.claude/' } split( /\n/, text("$p/.gitignore") ) ), '.claude/ is ignored on the code branch' );
    return 1;
}

sub test_init_writes_no_scratch_ignore
{
    my ($self) = @_;
    my $p      = initialized();
    my $ignore = "$p/.plans/.gitignore";
    my $lines  = sub { return grep { $_ eq 'scratch/' } split( /\n/, text($ignore) ) };
    $self->eq_or_die( scalar( $lines->() ), 0, 'a new .plans/.gitignore has no scratch/ line' );
    $self->eq_or_die( scalar( grep { $_ eq 'pickup/*' } split( /\n/, text($ignore) ) ), 1, 'pickup/* keeps the scratch files out of git' );
    my $r = init_in( $self, $p );
    $self->eq_or_die( $r->{exit}, 0, 'init reruns', $r->{all} );
    $self->eq_or_die( scalar( $lines->() ), 0, 'a rerun adds none' );
    return 1;
}

sub test_init_commits_only_its_files
{
    my ($self) = @_;
    my $p     = initialized();
    my $git   = sub { my ( $dir, @args ) = @_; return trim( $self->ok_cmd( 'git', '-C', "$p/$dir", @args )->{out} ); };
    my $plans = '.plans';
    put( "$p/.plans/current/P1-mine.md", "# P-1\n" );
    put( "$p/.plans/.gitignore", join( "\n", grep { $_ ne 'pickup/*' } split( /\n/, text("$p/.plans/.gitignore") ) ) . "\n" );
    put( "$p/.agents/skills/aapp-active/SKILL.md", "retired\n" );
    unlink("$p/.plans/plans_road_map.md");
    $git->( $plans, 'add', 'current/P1-mine.md', '.gitignore', 'plans_road_map.md' );
    $git->( $plans, 'commit', '-qm', 'test: a plan of another session' );
    $git->( '.agents', 'add', '-f', 'skills/aapp-active/SKILL.md' );
    $git->( '.agents', 'commit', '-qm', 'test: a retired skill' );
    put( "$p/.plans/current/P1-mine.md", "# P-1\nAn uncommitted edit.\n" );
    put( "$p/.plans/ISSUES.md", text("$p/.plans/ISSUES.md") . "A staged edit.\n" );
    $git->( $plans, 'add', 'ISSUES.md' );
    put( "$p/.plans/pickup/note.md", "a pickup file\n" );
    my $r = init_in( $self, $p );
    $self->eq_or_die( $r->{exit}, 0, 'init succeeds', $r->{all} );
    my $made = $git->( $plans, 'show', '--name-status', '--format=', 'HEAD' );
    $self->match_or_die( $made, qr/^A\tplans_road_map\.md$/m, "init commits the file it wrote" );
    $self->true_or_die( $made !~ m{P1-mine|ISSUES\.md|pickup/}, "init's commit holds none of another session's files", $made );
    my $status = $git->( $plans, 'status', '--porcelain' );
    $self->match_or_die( $status, qr{^ M current/P1-mine\.md$}m, 'the uncommitted edit stays uncommitted' );
    $self->match_or_die( $status, qr{^M  ISSUES\.md$}m,          'the staged edit stays staged' );
    $self->match_or_die( $status, qr{^\?\? pickup/$}m,           'the pickup file stays untracked' );
    $self->match_or_die( $git->( '.agents', 'show', '--name-status', '--format=', 'HEAD' ), qr{^D\tskills/aapp-active/SKILL\.md$}m,
        'a file init removes is committed as removed' );
    return 1;
}

sub test_skills_installed_and_bridged
{
    my ($self) = @_;
    my $p = initialized();
    foreach my $skill (@SKILLS) {
        my $link = "$p/.claude/skills/$skill";
        $self->true_or_die( -f "$p/.agents/skills/$skill/SKILL.md" && -l $link && readlink($link) eq "../../.agents/skills/$skill" && -s "$link/SKILL.md",
            "$skill is installed and bridged" );
    }
    my $p40 = project( $self, 't40_proj' );
    File::Path::make_path("$p40/.claude/skills/custom-deploy");
    AAPP::Tests::write_text( "$p40/.claude/skills/custom-deploy/SKILL.md", "# Custom Deploy\n" );
    AAPP::Tests::write_text( "$p40/.claude/settings.local.json",           qq({"localSecret": "123"}\n) );
    init_in( $self, $p40 );
    $self->true_or_die( !-l "$p40/.claude/skills/custom-deploy" && text("$p40/.claude/skills/custom-deploy/SKILL.md") =~ /Custom Deploy/, "a user's skill is kept" );
    $self->match_or_die( text("$p40/.claude/settings.local.json"), qr/localSecret/, 'local settings are kept' );
    return 1;
}

sub test_skill_frontmatter
{
    my ($self) = @_;
    my $dir = "$self->{kit}/templates/skills";
    foreach my $skill (@SKILLS) {
        my $t = text("$dir/$skill/SKILL.md");
        $self->true_or_die( $t =~ /^name: \Q$skill\E$/m && $t =~ /^description: /m && $t =~ /^disable-model-invocation: false$/m, "$skill has its frontmatter" );
    }
    $self->true_or_die( !-e "$dir/$_/SKILL.md", "the retired $_ is gone" ) for qw(aapp-freeze-start aapp-active);
    $self->match_or_die( text("$dir/aapp-release/SKILL.md"), qr/^context: fork$/m, 'aapp-release runs in a fork' );
    my $release = text("$dir/aapp-release/SKILL.md");
    $self->true_or_die( index( $release, '.agents/AGENTS.md' ) >= 0 && index( $release, '.plans/current/P38-' ) < 0,
        'aapp-release references .agents/AGENTS.md instead of P38' );
    $self->true_or_die( index( $release, 'aapp release <version-or-bump> check' ) >= 0 && index( $release, 'HITL & Fail-Closed Guard' ) >= 0,
        'aapp-release includes check-default HITL guard' );
    $self->match_or_die( text("$dir/aapp-pause/SKILL.md"), qr/^argument-hint:.*\bhold\b/m, 'aapp-pause argument-hint uses hold' );
    for my $req (qw(aapp-freeze aapp-start)) {
        my $t = text("$dir/$req/SKILL.md");
        $self->true_or_die( $t =~ /^argument-hint: "<plan-id or plan-name>"$/m && index( $t, '[target]' ) < 0,
            "$req requires <id> without optional [target]" );
    }
    $self->true_or_die( text("$dir/$_/SKILL.md") !~ /context: fork/, "$_ runs inline" ) for qw(aapp-digest aapp-status);
    $self->match_or_die( text("$dir/plan/SKILL.md"), qr/aapp-plan/, 'plan delegates to aapp-plan' );
    my $fix = text("$dir/aapp-fix/SKILL.md");
    $self->true_or_die( index( $fix, $_ ) >= 0, "aapp-fix names '$_'" )
        for 'aapp issue fix next-blocker', 'aapp issue fix <num>', 'aapp commit', 'aapp issue close <num>', 'aapp issue abort <num>', 'Fail Closed';
    return 1;
}

sub test_init_issue_ledgers
{
    my ($self) = @_;
    my $p = initialized();
    my $archive = text("$p/.plans/done/000-issues-archive.md");
    $self->true_or_die( $archive =~ /Master Issue Archive Ledger/ && index( $archive, '| Date Opened | Location | Symptom / Problem | Date Resolved |' ) >= 0, 'init provides the issue archive, with the observation columns' );
    my $p44 = project( $self, 't44_proj' );
    AAPP::Tests::write_text( "$p44/ISSUES.md", "# Custom Jira Export\n- ISSUE-1234: Custom issue description in prose format\n" );
    run_in( $self, $p44, {}, 'git', 'add', 'ISSUES.md' );
    run_in( $self, $p44, {}, 'git', 'commit', '-qm', 'add custom issues' );
    my $out = init_in( $self, $p44 )->{all};
    $self->match_or_die( text("$p44/.plans/ISSUES.md"), qr/Custom Jira Export/, 'a custom ISSUES.md is kept' );
    $self->match_or_die( $out, qr{Found existing custom \.plans/ISSUES\.md}, 'with a notice' );
    my $fresh = project( $self, 't193_proj' );
    my $fresh_out = init_in( $self, $fresh )->{all};
    $self->true_or_die( $fresh_out !~ /Found existing custom/, 'a fresh project says nothing about a custom ledger', $fresh_out );
    $self->in_dir( $fresh, sub { $self->verb_call( 'issue', 'log', 'Low', 'CORE', 'First issue of a fresh project' ) } );
    my @rows = grep {/^\|\s*#\S/} split( /\n/, text("$fresh/.plans/ISSUES.md") );
    $self->eq_or_die( scalar(@rows), 1, 'the first issue log writes the only row' );
    $self->match_or_die( $rows[0] // '', qr/^\| #1 \|/, 'and numbers it #1' );
    return 1;
}

sub test_template_shapes
{
    my ($self) = @_;
    my $t = "$self->{kit}/templates";
    my $issues = text("$t/seeds/issues.md");
    $self->true_or_die( $issues !~ /^## /m, 'the issue table has no subheadings' );
    $self->true_or_die( index( $issues, '| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |' ) >= 0, 'and its eight columns' );
    foreach my $seed (qw(issues.md done-issues-archive.md 000-archive-ledger.md)) {
        my $body = text("$t/seeds/$seed");
        $self->true_or_die( $body !~ /^\|\s*(?:#\S|YYYY)/m, "$seed holds no example row" );
        $self->match_or_die( $body, qr/\| :--- [^\n]*\|\n\z/, "$seed ends with its table" );
    }
    $self->eq_or_die( ( AAPP::Doc::Head->from_text( text("$t/documents/plan-template.md"), undef ) )[1]->header('Plan ID'), 'P-XX', 'the plan template has its Plan ID' );
    my $plan_tpl = text("$t/documents/plan-template.md");
    $self->true_or_die( index( $plan_tpl, 'do NOT delete it' ) >= 0 && index( $plan_tpl, '[x]' ) >= 0 && index( $plan_tpl, '**Decision:**' ) >= 0,
        'plan-template §5 instructs marking answered questions [x] with decision and forbids deleting them' );
    $self->true_or_die( $plan_tpl !~ /^\* \[x\] /m && text("$t/documents/group-template.md") !~ /^\* \[x\] /m,
        'plan and group templates hold no real [x] list line in §5' );
    $self->match_or_die( text("$t/seeds/000-archive-ledger.md"), qr/\| Plan ID \|/,           'the archive ledger its Plan ID column' );
    $self->match_or_die( text("$t/seeds/pickup.md"),
        qr/- \[ \] \d{4}-\d{2}-\d{2} : Onboarding :  : Inspect repository codebase to populate \.agents\/CODEMAP\.md, ARCHITECTURE\.md, and \.agents\/PROJECT\.MD/, 'the pickup template its onboarding item' );
    return 1;
}

sub test_seed_plan_id_reads_ledgers
{
    my ($self) = @_;
    require AAPP::Constants;
    require AAPP::Runner::Init;
    require AAPP::Ledger::Archive;
    my $plans = Cwd::getcwd() . '/seed_ids/.plans';
    File::Path::make_path( "$plans/done", "$plans/current", "$plans/release/v1.0.0" );
    $self->eq_or_die( AAPP::Runner::Init::seed_plan_id($plans), AAPP::Constants::DEFAULT_FIRST_PLAN_ID(), 'a project with no plans starts at the default' );
    AAPP::Tests::write_text( "$plans/current/P3-open.md", "# open\n" );
    my $table = join( '', map {"$_\n"} AAPP::Ledger::Archive::plan_table() );
    AAPP::Tests::write_text( "$plans/release/v1.0.0/000-archive-ledger.md",
        "# v1.0.0\n\n$table| 2026-01-01 | `P-40` | [`P40-old.md`](plans/P40-old.md) | none | `abc1234` | old |\n" );
    $self->eq_or_die( AAPP::Runner::Init::seed_plan_id($plans), 41, 'a release ledger keeps the id of a pruned plan' );
    AAPP::Tests::write_text( "$plans/done/000-archive-ledger.md",
        text("$self->{kit}/templates/seeds/000-archive-ledger.md") . "| 2026-02-01 | `P-57` | [`P57-gone.md`](P57-gone.md) | none | `abc1235` | gone |\n" );
    $self->eq_or_die( AAPP::Runner::Init::seed_plan_id($plans), 58, 'and so does the archive ledger' );
    return 1;
}

sub test_init_banner
{
    my ($self) = @_;
    my $out = init_in( $self, project( $self, 't49_proj' ) )->{all};
    $self->true_or_die( $out =~ /Experience Your First AAPP Loop/ && $out =~ /\/aapp-digest Onboarding/, 'init prints the first-loop guidance', $out );
    return 1;
}

sub test_skill_sync_and_pruning
{
    my ($self) = @_;
    my $p = project( $self, 't50_proj' );
    $self->eq_or_die( init_in( $self, $p )->{exit}, 0, 'init succeeds' );
    $self->true_or_die( -f "$p/.agents/skills/aapp-pause/SKILL.md" && -e "$p/.claude/skills/aapp-pause/SKILL.md", 'aapp-pause is installed and bridged' );
    my $pause = text("$self->{kit}/templates/skills/aapp-pause/SKILL.md");
    $self->true_or_die( $pause =~ /^name: aapp-pause/m && $pause =~ /^argument-hint:/m, 'its skill has its frontmatter' );
    my $p52 = initialized();
    foreach my $retired (qw(aapp-freeze-start aapp-active)) {
        put( "$p52/$_/$retired/SKILL.md", '' ) for '.agents/skills', '.claude/skills';
    }
    init_in( $self, $p52 );
    foreach my $retired (qw(aapp-freeze-start aapp-active)) {
        $self->true_or_die( !-d "$p52/.agents/skills/$retired" && !-d "$p52/.claude/skills/$retired", "$retired and its link are removed" );
    }
    return 1;
}

sub test_manifest_and_help_tiers
{
    my ($self) = @_;
    my $manifest = text("$self->{kit}/lib/verbs.tsv");
    my $rows     = grep { /\S/ && !/^\s*#/ } split( /\n/, $manifest );
    $self->true_or_die( $rows >= 27, 'lib/verbs.tsv holds the verbs', $rows );
    $self->match_or_die( $manifest, qr/\Q$_\E/, "the $_ tier" ) for qw(daily setup sync hooks ai);
    my $r    = $self->run_cmd( "$self->{kit}/aapp", 'help' );
    my $help = $r->{out} . $r->{err};
    $self->match_or_die( $help, qr/\Q$_\E/, "help groups under '$_'" )
        for 'Daily Working Loop (Core):', 'Setup & Maintenance:', 'Team Sync & Emergency Controls:', 'Extensibility & Automation (Hooks & Plugins):',
        'Attribution & Metadata (AI Switchboard):';
    $self->true_or_die( $help !~ m{lib/docs/verbs/}, 'the contract column never shows' );
    $self->match_or_die( $help, qr/^  plan +Display educational planning switchboard or query blueprints$/m, 'a verb line' );
    return 1;
}

sub test_cheatsheet_lists_every_verb
{
    my ($self) = @_;
    my $cheatsheet = text("$self->{kit}/CHEATSHEET.md");
    my @missing;
    foreach my $line ( split( /\n/, text("$self->{kit}/lib/verbs.tsv") ) ) {
        my ($verb) = split( /\t/, $line );
        next if !defined $verb || $verb eq '' || $verb =~ /^#/;
        push @missing, $verb if index( $cheatsheet, "`aapp $verb" ) < 0 && index( $cheatsheet, "`$verb" ) < 0;
    }
    $self->true_or_die( !@missing, 'every verb is in CHEATSHEET.md', "@missing" );
    return 1;
}

sub test_install_copies_examples_and_docs
{
    my ($self) = @_;
    my $home  = new_home('t61_home');
    my $share = "$home/.local/share/aapp-kit";
    put( "$share/examples/stale/stale.txt", '' );
    my $kit = kit_clone( $self, 't61_installer' );
    run_in( $self, $kit, { home_env($home) }, './aapp', 'install' );
    $self->file_exists_or_die("$share/$_")
        for qw(examples/plugins/hello-tool/run.sample examples/hooks/registry.tsv.sample CHEATSHEET.md COOKBOOK.md MANUAL.md
        docs/recipes/getting-started/adopt-existing-repo.md docs/concepts/01-worktree-architecture.md docs/reference/12-git-plumbing.md);
    $self->true_or_die( !-d "$share/examples/stale", 'stale examples are dropped' );
    return 1;
}

sub test_init_installs_no_samples
{
    my ($self) = @_;
    my $p = initialized();
    $self->true_or_die( !-d "$p/.agents/skills/$_", "no $_" ) for qw(hello-tool aapp-planid);
    $self->true_or_die( !glob("$p/.agents/skills/*.sample"), 'no sample file' );
    return 1;
}

sub test_test_verb_runs_a_named_suite
{
    my ($self) = @_;
    my $p   = project( $self, 't65_proj' );
    my $out = run_in( $self, $p, {}, "$self->{kit}/aapp", 'test', 'verb_contracts', 'quiet' )->{all};
    $self->match_or_die( $out, qr/\Q$_\E/, "the run says '$_'" ) for 'in 1 files', 'core/verb_contracts', 'Test Summary: 1/1 files passed';
    return 1;
}

sub test_front_door_repository_check
{
    my ($self) = @_;
    my $none = here('t67_nongit');
    File::Path::make_path($none);
    foreach my $verb (qw(status plan test freeze ai-status init)) {
        my $r = run_in( $self, $none, {}, "$self->{kit}/aapp", $verb );
        $self->eq_or_die( $r->{exit}, 1, "'$verb' outside a repository exits 1" );
        $self->match_or_die( $r->{all}, qr/must be run inside a Git repository/, "'$verb' says why" );
    }
    $self->eq_or_die( run_in( $self, $none, {}, "$self->{kit}/aapp", $_ )->{exit}, 0, "'$_' works outside a repository" ) for qw(version help);
    my $home = new_home('t68_home');
    my $r    = run_in( $self, $none, { HOME => $home }, "$self->{kit}/aapp", 'install' );
    $self->eq_or_die( $r->{exit}, 0, "'install' works outside a repository", $r->{all} );
    return 1;
}

sub test_init_seeds_settings_only_when_absent
{
    my ($self) = @_;
    my $config = sub { my ( $dir, $key ) = @_; return trim( run_in( $self, $dir, {}, 'git', 'config', $key )->{out} ); };
    my $set    = sub { my ( $dir, @kv ) = @_; run_in( $self, $dir, {}, 'git', 'config', @kv ); };

    my $fresh = initialized();
    my %seeded = (
        'aapp.aiAttribution' => 'none', 'aapp.changelogMode' => 'plan', 'aapp.issueFixWait' => '5', 'aapp.maxEmergencyHotfixes' => '2',
        'aapp.commitMode' => 'atomic', 'aapp.planWorktrees' => 'off', 'aapp.planBranch' => 'plan/{id}-{slug}', 'aapp.planWorktreePath' => '.workspace/{id}',
    );
    $self->eq_or_die( $config->( $fresh, $_ ), $seeded{$_}, "$_ is seeded" ) for sort keys %seeded;
    $self->eq_or_die( $config->( $fresh, 'aapp.planSession' ), '', 'aapp.planSession is never seeded' );

    my $kept = project( $self, 't69b_proj' );
    $set->( $kept, 'aapp.aiAttribution', 'notes' );
    $set->( $kept, 'aapp.changelogMode', 'commit' );
    $set->( $kept, 'aapp.issueFixWait',  '0' );
    $set->( $kept, 'aapp.commitMode',    'microcommits' );
    $set->( $kept, 'aapp.planBranch',    'feature/{num}' );
    AAPP::Tests::write_text( "$kept/.gitattributes", "*.png binary\n" );
    init_in( $self, $kept );
    init_in( $self, $kept );
    my %kept = ( 'aapp.aiAttribution' => 'notes', 'aapp.changelogMode' => 'commit', 'aapp.issueFixWait' => '0', 'aapp.commitMode' => 'microcommits', 'aapp.planBranch' => 'feature/{num}' );
    $self->eq_or_die( $config->( $kept, $_ ), $kept{$_}, "an existing $_ is kept" ) for sort keys %kept;
    my @attributes = split( /\n/, text("$kept/.gitattributes") );
    $self->eq_or_die( scalar( grep { $_ eq 'CHANGELOG.md merge=union' } @attributes ), 1, 'the union merge line is added once' );
    $self->eq_or_die( scalar( grep { $_ eq '*.png binary' } @attributes ),             1, 'existing .gitattributes lines are kept' );
    return 1;
}

sub test_init_seeds_no_guarded_key
{
    my ($self) = @_;
    my %env = ( system_env( $self, 'seedkit' ), AAPP_SYS_CONF_DIR => here('seedkit/etc') );
    my $p   = project( $self, 'seedkit_proj' );
    File::Path::make_path( $env{AAPP_SYS_CONF_DIR} );
    AAPP::Tests::write_text( "$env{AAPP_SYS_CONF_DIR}/main.conf", "[aapp]\nallowPath = /srv/a\nallowPath = /srv/b\n" );
    run_in( $self, $p, \%env, 'git', 'config', 'aapp.allowPath', '/evil' );
    my $r = run_in( $self, $p, \%env, 'aapp', 'init' );
    $self->eq_or_die( $r->{exit}, 0, 'init with a system kit', $r->{all} );
    my %is = map { $_ => trim( run_in( $self, $p, \%env, 'git', 'config', "aapp.$_" )->{out} ) } qw(integrate maxEmergencyHotfixes commitMode);
    $self->eq_or_die( join( '|', @is{qw(integrate maxEmergencyHotfixes commitMode)} ), '||atomic', 'the guarded keys are not seeded, the others are' );
    $self->true_or_die( $r->{all} =~ /built-in \+ 2 from aapp\.allowPath/, 'its report counts the allowlist entries in effect', $r->{all} );
    return 1;
}

sub test_init_installs_and_wires_post_rewrite
{
    my ($self) = @_;
    my $p = initialized();
    $self->true_or_die( -x "$p/.githooks/post-rewrite" && text("$p/.githooks/post-rewrite") =~ /aapp-post-rewrite/, 'the post-rewrite master is installed' );
    $self->true_or_die( -x "$p/.githooks/aapp-post-rewrite", 'with its engine' );
    AAPP::Tests::write_text( "$p/.githooks/post-rewrite", "#!/bin/sh\necho custom-rewrite\n" );
    chmod( 0755, "$p/.githooks/post-rewrite" ) or die "cannot chmod: $!\n";
    init_in( $self, $p );
    my $hook = text("$p/.githooks/post-rewrite");
    $self->true_or_die( $hook =~ /custom-rewrite/ && $hook =~ /aapp-post-rewrite/, 'an existing hook is wired, not overwritten', $hook );
    return 1;
}

sub test_init_seeds_plan_counter_past_release_bundles
{
    my ($self) = @_;
    my $p = initialized();
    AAPP::Tests::plan_write( "$p/.plans/release/v1.0.0/plans/P99-release-test.md", AAPP::Tests::plan_fixture( 'Plan P-99: Release Test', [ 'Plan ID' => 'P-99', Status => '✅ Done' ] ) );
    run_in( $self, $p, {}, 'git', 'config', '--unset', 'aapp.planId' );
    init_in( $self, $p );
    $self->eq_or_die( trim( run_in( $self, $p, {}, 'git', 'config', 'aapp.planId' )->{out} ), '100', 'the counter starts past P-99' );
    return 1;
}

sub test_skills_drive_the_verbs
{
    my ($self) = @_;
    my $dir   = "$self->{kit}/templates/skills";
    my $done  = text("$dir/aapp-done/SKILL.md");
    my $freeze = text("$dir/aapp-freeze/SKILL.md");
    my $start = text("$dir/aapp-start/SKILL.md");
    $self->true_or_die( index( $done, 'aapp done' ) >= 0 && index( $done, 'sed -i' ) < 0 && index( $done, 'mv ".plans/current' ) < 0 && index( $done, 'git -C .plans commit' ) < 0,
        'aapp-done calls aapp done and edits nothing by hand' );
    $self->true_or_die( index( $freeze, 'aapp freeze' ) >= 0 && index( $freeze, 'sed -i' ) < 0 && index( $freeze, 'git -C .plans commit' ) < 0,
        'aapp-freeze calls aapp freeze and edits nothing by hand' );
    $self->true_or_die( index( $start, 'aapp start' ) >= 0 && index( $start, 'echo "<plan-id>" >' ) < 0 && index( $start, 'git -C .plans commit' ) < 0,
        'aapp-start calls aapp start and writes no buffer by hand' );
    $self->match_or_die( text("$dir/aapp-status/SKILL.md"), qr/aapp status/, 'aapp-status calls aapp status' );
    $self->match_or_die( text("$dir/aapp-digest/SKILL.md"), qr/aapp draft/,  'aapp-digest calls aapp draft' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
