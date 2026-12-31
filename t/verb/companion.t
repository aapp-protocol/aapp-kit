package AAPP::T::Verb::Companion;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd        ();
use File::Path ();
use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/companion.md. Run alone: perl -Ilib t/verb/companion.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    return 1;
}

sub make_plain_repo
{
    my ( $self, $dir ) = @_;
    File::Path::make_path($dir);
    $self->in_dir(
        $dir,
        sub {
            $self->init_repo();
            $self->commit_in( '.', 'readme.md', "plain\n", 'init plain' );
        }
    );
    return $dir;
}

sub test_companion_add_checkout_validates_repo
{
    my ($self) = @_;
    my $comp     = make_plain_repo( $self, "$self->{scratch}/comp_co.$$" );
    my $bad_name = $self->verb_call( 'companion', 'add', 'INVALID NAME!', $comp );
    $self->true_or_die( $bad_name->{exit} != 0, 'invalid companion name refused' );

    my $bad = $self->verb_call( 'companion', 'add', 'missing', "$self->{scratch}/nope.$$" );
    $self->true_or_die( $bad->{exit} != 0, 'missing directory refused' );

    my $ok = $self->verb_call( 'companion', 'add', 'comp_co', $comp );
    $self->eq_or_die( $ok->{exit}, 0, 'companion add checkout succeeds: ' . $ok->{err} );
    AAPP::Git::forget();
    my ( undef, $cfg_path ) = AAPP::Git::Config::config_get('aapp.companion.comp_co.path');
    my ( undef, $cfg_mode ) = AAPP::Git::Config::config_get('aapp.companion.comp_co.mode');
    $self->eq_or_die( $cfg_path, $comp,      'aapp.companion.comp_co.path set' );
    $self->eq_or_die( $cfg_mode, 'checkout', 'aapp.companion.comp_co.mode is checkout' );

    my $dup = $self->verb_call( 'companion', 'add', 'comp_co', $comp );
    $self->true_or_die( $dup->{exit} != 0, 'duplicate companion add refused' );
    return 1;
}

sub test_companion_add_worktree_non_aapp
{
    my ($self) = @_;
    my $comp = make_plain_repo( $self, "$self->{scratch}/comp_wt_src.$$" );
    my $r    = $self->verb_call( 'companion', 'add', 'comp_wt', $comp, 'worktree' );
    $self->eq_or_die( $r->{exit}, 0, 'companion add worktree succeeds: ' . $r->{err} );
    $self->true_or_die( -d '.workspace/companion/comp_wt' && -f '.workspace/companion/comp_wt/.git', 'worktree created under .workspace/companion/ with .git' );
    AAPP::Git::forget();
    my ( undef, $cfg_path ) = AAPP::Git::Config::config_get('aapp.companion.comp_wt.path');
    my ( undef, $cfg_mode ) = AAPP::Git::Config::config_get('aapp.companion.comp_wt.mode');
    $self->match_or_die( $cfg_path, qr{\.workspace/companion/comp_wt$}, 'aapp.companion.comp_wt.path set' );
    $self->eq_or_die( $cfg_mode, 'worktree', 'aapp.companion.comp_wt.mode is worktree' );
    return 1;
}

sub test_companion_writes_no_allow_path
{
    my ($self) = @_;
    my $plain = make_plain_repo( $self, "$self->{scratch}/no_allow.$$" );
    my $kit   = make_aapp_repo( $self, 'no-allow-kit' );
    enter_parent( $self, 'no_allow_parent' );
    $self->ok_cmd( 'git', 'config', '--add', 'aapp.allowPath', $_ ) foreach '/srv/one', '/srv/two';
    my $allowed = sub { return $self->ok_cmd( 'git', 'config', '--get-all', 'aapp.allowPath' )->{out}; };
    my $guard   = sub { return $self->perl_call( {}, 'AAPP::Hooks::WriteGuard', 'run', 'AAPP::Hooks::WriteGuard', $_[0] )->{exit}; };
    my $here    = Cwd::getcwd();

    my $r = $self->verb_call( 'companion', 'add', 'plain', $plain );
    $self->eq_or_die( $r->{exit}, 0, "a checkout is added: $r->{err}" );
    $r = $self->verb_call( 'companion', 'add', 'kit', $kit );
    $self->eq_or_die( $r->{exit}, 0, "an AAPP repository is hosted: $r->{err}" );
    $self->eq_or_die( $allowed->(), "/srv/one\n/srv/two\n", 'add leaves aapp.allowPath as it is' );
    $self->eq_or_die( $guard->("$plain/any.txt"), 0, 'a companion without a guard is open' );

    my $wt = "$here/.workspace/companion/kit";
    File::Path::make_path("$wt/.githooks");
    foreach my $exit ( 0, 2 ) {
        unlink("$wt/.githooks/blast-radius-guard");
        AAPP::Tests::write_text( "$wt/.githooks/blast-radius-guard", "#!/bin/sh\nexit $exit\n" );
        chmod( 0755, "$wt/.githooks/blast-radius-guard" ) or die "cannot chmod the guard: $!\n";
        $self->eq_or_die( $guard->("$wt/any.txt"), $exit, "one with a guard is decided by it: $exit" );
    }

    $r = $self->verb_call( 'companion', 'remove', $_, 'force' ) foreach qw(plain kit);
    $self->eq_or_die( $r->{exit}, 0, "remove: $r->{err}" );
    $self->eq_or_die( $allowed->(), "/srv/one\n/srv/two\n", 'and so does remove' );
    return 1;
}

# Usage     : my $comp = make_aapp_repo($self, 'comp-a')
# Purpose   : An AAPP repository in the test's scratch folder, its .agents committed.
# Returns   : Its path.
sub make_aapp_repo
{
    my ( $self, $name ) = @_;
    my $dir = "$self->{scratch}/$name.$$";
    File::Path::make_path($dir);
    $self->in_dir(
        $dir,
        sub {
            $self->init_project();
            $self->hookless();
            commit_agents($self);
        }
    );
    return $dir;
}

# Usage     : commit_agents($self)
# Purpose   : Commits what the current repository's .agents worktree holds.
# Returns   : 1
sub commit_agents
{
    my ($self) = @_;
    $self->ok_cmd( 'git', '-C', '.agents', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.agents', 'commit', '-q', '--allow-empty', '-m', 'fixture: rules' );
    return 1;
}

# Usage     : my $name = enter_parent($self, 'parent-a')
# Purpose   : A parent project of the test's own, entered, its .agents committed.
# Returns   : The name a companion knows it by: its folder's name.
sub enter_parent
{
    my ( $self, $name ) = @_;
    $self->fresh_repo($name);
    commit_agents($self);
    return $name;
}

# Usage     : my $text = git_out($self, $dir, @args)
# Purpose   : What a git command that must succeed prints in a folder.
# Returns   : The text, its trailing whitespace removed.
sub git_out { my ( $self, $dir, @args ) = @_; return $self->ok_cmd( 'git', '-C', $dir, @args )->{out} =~ s/\s+\z//r; }

# Usage     : my $value = git_setting($self, $dir, $key)
# Purpose   : A setting as git holds it in a repository.
# Returns   : The value, or '' when unset.
sub git_setting
{
    my ( $self, $dir, $key ) = @_;
    my ( undef, $out ) = AAPP::Git::run_git( { dir => $dir }, 'config', '--get', $key );
    return $out =~ s/\s+\z//r;
}

# Usage     : my $yes = has_branch($self, $dir, 'companion/parent-a')
# Purpose   : Whether a repository has a local branch.
# Returns   : 1 or 0.
sub has_branch { my ( $self, $dir, $name ) = @_; return git_out( $self, $dir, 'for-each-ref', '--format=%(refname:short)', "refs/heads/$name" ) ne '' ? 1 : 0; }

sub test_companion_add_hosts_aapp_repo
{
    my ($self) = @_;
    my $comp   = make_aapp_repo( $self, 'host-src' );
    my $parent = enter_parent( $self, 'host_parent' );
    my $root   = Cwd::getcwd();
    my $dev    = git_out( $self, $comp, 'rev-parse', '--abbrev-ref', 'HEAD' );
    $self->ok_cmd( 'git', '-C', $comp, 'checkout', '-q', '-b', 'feature/other' );
    $self->commit_in( $comp, 'other.txt', "other\n", 'a feature commit' );
    File::Path::make_path('sub/folder');
    my $before = git_out( $self, $root, 'status', '--porcelain' );
    my $r = $self->in_dir( 'sub/folder', sub { return $self->verb_call( 'companion', 'add', 'hosted', $comp ); } );
    $self->eq_or_die( $r->{exit}, 0, 'an AAPP repository is added: ' . $r->{err} );
    my $wt = "$root/.workspace/companion/hosted";
    $self->true_or_die( -f "$wt/.git", 'hosted under the primary checkout, whatever folder it ran in' );
    $self->eq_or_die( git_out( $self, $wt, 'rev-parse', '--abbrev-ref', 'HEAD' ), "companion/$parent", 'on the branch named for the parent' );
    $self->eq_or_die( git_out( $self, $wt, 'rev-parse', 'HEAD' ), git_out( $self, $comp, 'rev-parse', $dev ), 'cut from the development branch, not the one checked out' );
    $self->true_or_die( -l "$wt/$_" && -e "$wt/$_", "$_ linked" ) foreach qw(.plans .agents .githooks);
    $self->eq_or_die( git_out( $self, $wt, 'status', '--porcelain' ), '', 'its status is clean' );
    $self->eq_or_die( git_out( $self, $root, 'status', '--porcelain' ), $before, 'and the parent\'s is as it was' );
    $self->eq_or_die( git_setting( $self, $root, 'aapp.companion.hosted.path' ), $wt,        'the parent records the path' );
    $self->eq_or_die( git_setting( $self, $root, 'aapp.companion.hosted.mode' ), 'worktree', 'the mode' );
    $self->eq_or_die( git_setting( $self, $root, 'aapp.companion.hosted.root' ), $comp,      'and the companion\'s primary checkout' );
    $self->eq_or_die( git_setting( $self, $comp, "aapp.companionParent.$parent.path" ), $root, 'the companion records its parent' );
    $r = $self->verb_call( 'companion', 'add', 'again', $comp, 'worktree' );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /\Q$wt\E/, 'hosting it twice is refused, naming where it is', "$r->{out}$r->{err}" );
    return 1;
}

sub test_companion_hosted_branch_reused
{
    my ($self) = @_;
    my $comp   = make_aapp_repo( $self, 'reuse-src' );
    my $parent = enter_parent( $self, 'reuse_parent' );
    $self->ok_cmd( 'git', '-C', $comp, 'branch', "companion/$parent" );
    $self->commit_in( $comp, 'new.txt', "new\n", 'the development branch moves on' );
    my $r = $self->verb_call( 'companion', 'add', 'reused', $comp );
    $self->eq_or_die( $r->{exit}, 0, 'a branch behind is reused: ' . $r->{err} );
    my $wt = '.workspace/companion/reused';
    $self->eq_or_die( git_out( $self, $wt, 'rev-parse', 'HEAD' ), git_out( $self, $comp, 'rev-parse', 'HEAD' ), 'fast-forwarded' );

    $self->commit_in( $wt, 'mine.txt', "mine\n", 'work not landed' );
    $r = $self->verb_call( 'companion', 'remove', 'reused', 'force' );
    $self->eq_or_die( $r->{exit}, 0, 'removed with force: ' . $r->{err} );
    $self->commit_in( $comp, 'newer.txt', "newer\n", 'and moves on again' );
    my $tip = git_out( $self, $comp, 'rev-parse', "companion/$parent" );
    $r = $self->verb_call( 'companion', 'add', 'reused', $comp );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ m{companion/\Q$parent\E.*diverged}s, 'a diverged branch is refused, named', "$r->{out}$r->{err}" );
    $self->true_or_die( !-e $wt, 'no worktree is made' );
    $self->eq_or_die( git_setting( $self, '.', 'aapp.companion.reused.path' ), '', 'nothing is recorded' );
    $self->eq_or_die( git_out( $self, $comp, 'rev-parse', "companion/$parent" ), $tip, 'and the branch is as it was' );
    return 1;
}

sub test_companion_parent_name_collision
{
    my ($self) = @_;
    my $comp = make_aapp_repo( $self, 'collide-src' );
    enter_parent( $self, 'one/Shared Name' );
    my $one = Cwd::getcwd();
    my $r   = $self->verb_call( 'companion', 'add', 'lib', $comp );
    $self->eq_or_die( $r->{exit}, 0, 'the first parent: ' . $r->{err} );
    $self->eq_or_die( git_setting( $self, $comp, 'aapp.companionParent.shared-name.path' ), $one, 'its folder\'s name, normalized' );
    enter_parent( $self, 'two/shared-name' );
    $r = $self->verb_call( 'companion', 'add', 'lib', $comp );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /shared-name.*\Q$one\E.*parent <parent-name>/s, 'a name another parent holds is refused, saying what to add', "$r->{out}$r->{err}" );
    $self->true_or_die( !-e '.workspace/companion/lib', 'nothing is made' );
    $r = $self->verb_call( 'companion', 'add', 'lib', $comp, 'parent', 'second' );
    $self->eq_or_die( $r->{exit}, 0, 'with a name of its own it is added: ' . $r->{err} );
    $self->eq_or_die( git_out( $self, '.workspace/companion/lib', 'rev-parse', '--abbrev-ref', 'HEAD' ), 'companion/second', 'on a branch of that name' );
    my $plain = make_plain_repo( $self, "$self->{scratch}/collide-plain.$$" );
    $r = $self->verb_call( 'companion', 'add', 'plain', $plain, 'parent', 'second' );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /AAPP/, 'parent with a repository without the kit is refused', "$r->{out}$r->{err}" );
    return 1;
}

sub test_companion_add_rolls_back
{
    my ($self) = @_;
    my $comp = make_aapp_repo( $self, 'rollback-src' );
    File::Path::make_path("$comp/.claude");
    AAPP::Tests::write_text( "$comp/.claude/own.md", "own\n" );
    $self->ok_cmd( 'git', '-C', $comp, 'add', '-f', '.claude/own.md' );
    $self->ok_cmd( 'git', '-C', $comp, 'commit', '-q', '-m', 'a tracked .claude' );
    my $parent = enter_parent( $self, 'rollback_parent' );
    my $r      = $self->verb_call( 'companion', 'add', 'broken', $comp );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /\.claude/, 'a link that cannot be made refuses, naming it', "$r->{out}$r->{err}" );
    $self->true_or_die( !-e '.workspace/companion/broken', 'the worktree is gone' );
    $self->true_or_die( !has_branch( $self, $comp, "companion/$parent" ), 'and its branch' );
    $self->eq_or_die( git_setting( $self, '.',   'aapp.companion.broken.path' ),         '', 'nothing recorded here' );
    $self->eq_or_die( git_setting( $self, $comp, "aapp.companionParent.$parent.path" ), '', 'nor in the companion' );
    return 1;
}

sub test_companion_track_project_md
{
    my ($self) = @_;
    my $comp   = make_aapp_repo( $self, 'track-src' );
    my $parent = enter_parent( $self, 'track_parent' );
    my ( $mine, $theirs ) = ( '.agents/PROJECT.MD', "$comp/.agents/PROJECT.MD" );
    my ( $mine_before, $theirs_before ) = ( AAPP::Tests::read_text($mine), AAPP::Tests::read_text($theirs) );

    AAPP::Tests::write_text( $theirs, "${theirs_before}edited\n" );
    my $r = $self->verb_call( 'companion', 'add', 'tracked', $comp, 'track' );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /PROJECT\.MD.*uncommitted/s, 'a PROJECT.MD with uncommitted edits is refused', "$r->{out}$r->{err}" );
    $self->true_or_die( !-e '.workspace/companion/tracked', 'before anything is made' );
    AAPP::Tests::write_text( $theirs, $theirs_before );

    $r = $self->verb_call( 'companion', 'add', 'tracked', $comp, 'track' );
    $self->eq_or_die( $r->{exit}, 0, 'add with track: ' . $r->{err} );
    my ( $here, $there ) = ( AAPP::Tests::read_text($mine), AAPP::Tests::read_text($theirs) );
    $self->match_or_die( $here,  qr/^## Companions\n(?:.*\n)*\* \*\*Companion:\*\* tracked$/m,              'the parent names its companion' );
    $self->match_or_die( $there, qr/^## Companions\n(?:.*\n)*\* \*\*Companion Parent:\*\* \Q$parent\E$/m, 'the companion its parent' );
    $self->true_or_die( index( $here,  $mine_before =~ s/\s+\z//r ) == 0,   'the rest of the parent\'s file is as it was' );
    $self->true_or_die( index( $there, $theirs_before =~ s/\s+\z//r ) == 0, 'and of the companion\'s' );
    $self->true_or_die( index( $here . $there, $self->{scratch} ) < 0, 'no path is written' );
    $self->eq_or_die( git_out( $self, $_, 'status', '--porcelain' ), '', "$_ is committed" ) foreach '.agents', "$comp/.agents";
    $self->eq_or_die( git_out( $self, '.agents', 'show', '--name-only', '--format=', 'HEAD' ), 'PROJECT.MD', 'PROJECT.MD alone' );

    my $plain = make_plain_repo( $self, "$self->{scratch}/track-plain.$$" );
    $r = $self->verb_call( 'companion', 'add', 'plain', $plain, 'track' );
    $self->eq_or_die( $r->{exit}, 0, 'track with a plain repository: ' . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text($mine), qr/^\* \*\*Companion:\*\* plain$/m, 'the parent names it too' );

    AAPP::Tests::write_text( $mine, AAPP::Tests::read_text($mine) . "edited\n" );
    $r = $self->verb_call( 'companion', 'remove', 'tracked' );
    $self->true_or_die( $r->{exit} == 1 && -d '.workspace/companion/tracked', 'remove refuses uncommitted edits there, before anything', "$r->{out}$r->{err}" );
    $self->ok_cmd( 'git', '-C', '.agents', 'checkout', '-q', '--', 'PROJECT.MD' );
    foreach my $name (qw(tracked plain)) {
        $r = $self->verb_call( 'companion', 'remove', $name );
        $self->eq_or_die( $r->{exit}, 0, "$name removed: " . $r->{err} );
    }
    $self->eq_or_die( AAPP::Tests::read_text($mine),   $mine_before,   'the parent\'s file is as before the link' );
    $self->eq_or_die( AAPP::Tests::read_text($theirs), $theirs_before, 'and the companion\'s' );
    return 1;
}

sub test_companion_remove_hosted_unlanded
{
    my ($self) = @_;
    my $comp   = make_aapp_repo( $self, 'unlanded-src' );
    my $parent = enter_parent( $self, 'unlanded_parent' );
    my $wt     = '.workspace/companion/work';
    $self->verb_call( 'companion', 'add', 'work', $comp );
    $self->commit_in( $wt, 'mine.txt', "mine\n", 'not landed' );
    my $st = $self->verb_call( 'companion', 'status', 'work' );
    $self->match_or_die( $st->{out}, qr/ahead: 1, behind: 0/, 'its work is counted against the development branch' );
    my $r = $self->verb_call( 'companion', 'remove', 'work' );
    $self->true_or_die( $r->{exit} == 1 && -d $wt, 'work that has not landed is refused', "$r->{out}$r->{err}" );
    $self->match_or_die( "$r->{out}$r->{err}", qr/\(1\)/, 'counting that work alone, not the whole history' );
    $r = $self->verb_call( 'companion', 'remove', 'work', 'force' );
    $self->eq_or_die( $r->{exit}, 0, 'force removes it: ' . $r->{err} );
    $self->true_or_die( !-e $wt && has_branch( $self, $comp, "companion/$parent" ), 'the folder goes, the branch stays' );
    $self->match_or_die( "$r->{out}$r->{err}", qr{companion/\Q$parent\E}, 'and is named' );
    return 1;
}

sub test_companion_missing_folder_recovers
{
    my ($self) = @_;
    my $comp   = make_aapp_repo( $self, 'missing-src' );
    my $parent = enter_parent( $self, 'missing_parent' );
    my $wt     = '.workspace/companion/lost';
    $self->verb_call( 'companion', 'add', 'lost', $comp );
    File::Path::remove_tree($wt);
    my $r = $self->verb_call( 'companion', 'add', 'lost', $comp );
    $self->eq_or_die( $r->{exit}, 0, 'add takes over a registration whose folder is gone: ' . $r->{err} );
    $self->true_or_die( -f "$wt/.git", 'the folder is back' );
    File::Path::remove_tree($wt);
    $r = $self->verb_call( 'companion', 'remove', 'lost' );
    $self->eq_or_die( $r->{exit}, 0, 'remove works without the folder: ' . $r->{err} );
    $self->eq_or_die( git_setting( $self, $comp, "aapp.companionParent.$parent.path" ), '', 'the companion forgets its parent' );
    $self->true_or_die( !has_branch( $self, $comp, "companion/$parent" ), 'and its branch goes' );

    $self->verb_call( 'companion', 'add', 'lost', $comp );
    my $old = Cwd::getcwd();
    my $new = "$self->{scratch}/moved/$parent";
    File::Path::make_path("$self->{scratch}/moved");
    File::Path::remove_tree($wt);
    chdir( $self->{scratch} ) or die "cannot enter $self->{scratch}: $!\n";
    rename( $old, $new ) or die "cannot move $old: $!\n";
    chdir($new) or die "cannot enter $new: $!\n";
    $r = $self->verb_call( 'companion', 'add', 'lost', $comp );
    $self->eq_or_die( $r->{exit}, 0, 'a project that was moved takes its companion back: ' . "$r->{out}$r->{err}" );
    $self->eq_or_die( git_setting( $self, $comp, "aapp.companionParent.$parent.path" ), $new, 'which knows its new place' );
    return 1;
}

sub test_companion_user_flow
{
    my ($self) = @_;
    my $comp   = make_aapp_repo( $self, 'flow-src' );
    my $dev    = git_out( $self, $comp, 'rev-parse', '--abbrev-ref', 'HEAD' );
    my $parent = enter_parent( $self, 'flow_parent' );
    my $root   = Cwd::getcwd();
    my $r      = $self->verb_call( 'companion', 'add', 'flow', $comp );
    $self->eq_or_die( $r->{exit}, 0, 'add: ' . $r->{err} );
    my $id = $self->in_dir(
        "$root/.workspace/companion/flow",
        sub {
            $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'off' );
            my $pid = AAPP::T::Actions::E0::draft( $self, 'flow-work' );
            AAPP::T::Actions::E0::prep( $self, $pid, 'flow.sh' );
            AAPP::T::Actions::E0::verb_ok( $self, 'freeze-start', $pid );
            return $pid;
        }
    );
    my $plan_wt = "$comp/.workspace/P" . ( $id =~ s/^P-//r );
    $self->true_or_die( -f "$plan_wt/.git", 'the plan gets a worktree under the companion\'s primary checkout, planWorktrees off or not' );
    foreach my $case ( [ 'src/flow.sh', 1 ], [ 'src/other.sh', 0 ] ) {
        my ( $file, $allowed ) = @{$case};
        my $g = $self->perl_call( { stdin => "$plan_wt/$file\n" }, 'AAPP::Hooks::WriteGuard', 'run', 'AAPP::Hooks::WriteGuard' );
        $self->true_or_die( ( $g->{exit} == 0 ? 1 : 0 ) == $allowed, "$file: the companion's guard decides, asked from the parent", "$g->{out}$g->{err}" );
    }
    $self->in_dir(
        $plan_wt,
        sub {
            File::Path::make_path('src');
            AAPP::Tests::write_text( 'src/flow.sh', "v=1\n" );
            $self->ok_cmd( 'git', 'add', 'src/flow.sh' );
            AAPP::T::Actions::E0::verb_ok( $self, 'commit', 'feat: flow' );
        }
    );
    $self->in_dir( $comp, sub { AAPP::T::Actions::E0::verb_ok( $self, 'done', $id, 'squash' ); } );
    $self->match_or_die( git_out( $self, $comp, 'ls-tree', '-r', '--name-only', $dev ), qr{^src/flow\.sh$}m, 'done lands on the companion\'s development branch' );
    $r = $self->verb_call( 'companion', 'remove', 'flow' );
    $self->eq_or_die( $r->{exit}, 0, 'remove needs no force: ' . "$r->{out}$r->{err}" );
    $self->true_or_die( !-e '.workspace/companion/flow', 'the folder is gone' );
    $self->true_or_die( !has_branch( $self, $comp, "companion/$parent" ), 'and its branch' );
    $self->eq_or_die( git_setting( $self, $comp, "aapp.companionParent.$parent.path" ), '', 'the companion forgets its parent' );
    $self->eq_or_die( git_setting( $self, '.',   'aapp.companion.flow.path' ),          '', 'and the parent its companion' );
    return 1;
}

sub test_companion_status_offline_metrics
{
    my ($self) = @_;
    my $bare = "$self->{scratch}/comp_bare.$$";
    $self->git_or_die( 'init bare', AAPP::Git::init_repo( $bare, { bare => 1 } ) );
    my $comp = make_plain_repo( $self, "$self->{scratch}/comp_st.$$" );
    $self->ok_cmd( 'git', '-C', $comp, 'remote', 'add', 'origin', $bare );
    $self->ok_cmd( 'git', '-C', $comp, 'push', '-u', 'origin', 'HEAD' );
    $self->commit_in( $comp, 'extra.txt', "ahead\n", 'ahead commit' );
    AAPP::Tests::write_text( "$comp/dirty.txt", "untracked\n" );

    $self->verb_call( 'companion', 'add', 'comp_st', $comp );
    my $st = $self->verb_call( 'companion', 'status' );
    $self->eq_or_die( $st->{exit}, 0, 'companion status succeeds: ' . $st->{err} );
    $self->match_or_die( $st->{out}, qr/comp_st/, 'status lists companion' );
    $self->match_or_die( $st->{out}, qr/ahead:\s*1|1\s+ahead/i, 'reports ahead: 1' );
    $self->match_or_die( $st->{out}, qr/dirty:\s*1|1\s+dirty/i, 'reports dirty: 1' );
    return 1;
}

sub test_companion_push_bounded
{
    my ($self) = @_;
    my $bare = "$self->{scratch}/comp_push_bare.$$";
    $self->git_or_die( 'init bare', AAPP::Git::init_repo( $bare, { bare => 1 } ) );
    my $comp = make_plain_repo( $self, "$self->{scratch}/comp_push.$$" );
    $self->verb_call( 'companion', 'add', 'comp_push', $comp );

    my $no_up = $self->verb_call( 'companion', 'push', 'comp_push' );
    $self->true_or_die( $no_up->{exit} != 0, 'refuses unconfigured upstream' );

    $self->ok_cmd( 'git', '-C', $comp, 'remote', 'add', 'origin', $bare );
    $self->ok_cmd( 'git', '-C', $comp, 'push', '-u', 'origin', 'HEAD' );
    $self->commit_in( $comp, 'p1.txt', "p1\n", 'pushable' );

    AAPP::Tests::write_text( "$comp/dirty.txt", "dirty\n" );
    my $dirty = $self->verb_call( 'companion', 'push', 'comp_push' );
    $self->true_or_die( $dirty->{exit} != 0, 'refuses dirty companion' );
    unlink("$comp/dirty.txt");

    my $ok = $self->verb_call( 'companion', 'push', 'comp_push' );
    $self->eq_or_die( $ok->{exit}, 0, 'clean companion push succeeds: ' . $ok->{err} );
    my ( undef, $ahead_after ) = AAPP::Git::run_git( { dir => $comp }, 'rev-list', '--count', '@{u}..HEAD' );
    $self->eq_or_die( $ahead_after =~ s/\s+$//r, '0', '0 commits ahead of upstream after push' );
    return 1;
}

sub test_companion_remove_checkout_unlinks_only
{
    my ($self) = @_;
    my $comp = make_plain_repo( $self, "$self->{scratch}/comp_rm_co.$$" );
    $self->verb_call( 'companion', 'add', 'comp_rm', $comp );
    my $r = $self->verb_call( 'companion', 'remove', 'comp_rm' );
    $self->eq_or_die( $r->{exit}, 0, 'remove checkout succeeds: ' . $r->{err} );
    $self->true_or_die( -d $comp, 'checkout directory preserved' );
    AAPP::Git::forget();
    my ( undef, $cfg_after ) = AAPP::Git::Config::config_get('aapp.companion.comp_rm.path');
    $self->eq_or_die( $cfg_after // '', '', 'aapp.companion.comp_rm.path unset' );
    return 1;
}

sub test_companion_remove_worktree_guards_unpushed
{
    my ($self) = @_;
    my $comp = make_plain_repo( $self, "$self->{scratch}/comp_rm_wt.$$" );
    $self->verb_call( 'companion', 'add', 'comp_wt_rm', $comp, 'worktree' );
    $self->commit_in( '.workspace/companion/comp_wt_rm', 'local.txt', "unpushed\n", 'unpushed commit' );

    my $refused = $self->verb_call( 'companion', 'remove', 'comp_wt_rm' );
    $self->true_or_die( $refused->{exit} != 0, 'refuses unpushed commits without force' );
    $self->true_or_die( -d '.workspace/companion/comp_wt_rm', 'worktree kept on refusal' );

    my $forced = $self->verb_call( 'companion', 'remove', 'comp_wt_rm', 'force' );
    $self->eq_or_die( $forced->{exit}, 0, 'forced remove succeeds: ' . $forced->{err} );
    $self->true_or_die( !-d '.workspace/companion/comp_wt_rm', 'worktree removed with force' );
    AAPP::Git::forget();
    my ( undef, $cfg_after ) = AAPP::Git::Config::config_get('aapp.companion.comp_wt_rm.path');
    $self->eq_or_die( $cfg_after // '', '', 'aapp.companion.comp_wt_rm.path unset' );
    return 1;
}

# Usage     : my $comp = guarded_companion($self, $name)
# Purpose   : An AAPP repository in the scratch folder with a bound plan whose one target is
#             src/allowed.py, added as a companion.
# Returns   : Its path.
sub guarded_companion
{
    my ( $self, $name ) = @_;
    my $comp = "$self->{scratch}/$name.$$";
    File::Path::make_path($comp);
    $self->in_dir(
        $comp,
        sub {
            $self->init_project();
            $self->hookless();
            AAPP::Tests::plan_write(
                '.plans/current/P1-comp.md',
                AAPP::Tests::plan_fixture(
                    'Plan P-1: Comp',
                    [ 'Plan ID' => 'P-1', Status => '⚡ In Development' ],
                    [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => 'src/allowed.py', why => 'allowed' } ) ]
                )
            );
            $self->git_or_die( 'stage plan',  AAPP::Git::Index::stage( ['current/P1-comp.md'], { dir => '.plans' } ) );
            $self->git_or_die( 'commit plan', AAPP::Git::Index::commit( 'plan(start): P-1', { dir => '.plans', hooks => 0 } ) );
            my ( undef, $cgd ) = AAPP::Git::git_dir();
            AAPP::Tests::write_text( "$cgd/aapp_active_plan", "P-1\n" );
        }
    );
    $self->verb_call( 'companion', 'add', $name, $comp );
    return $comp;
}

# Usage     : my $r = guard_line($self, $path)
# Purpose   : The parent repository's write guard asked for a path on stdin.
# Returns   : The call result.
sub guard_line { my ( $self, $path ) = @_; return $self->perl_call( { stdin => "$path\n" }, 'AAPP::Hooks::WriteGuard', 'run', 'AAPP::Hooks::WriteGuard' ); }

sub test_companion_guard_delegation_aapp
{
    my ($self) = @_;
    my $comp   = guarded_companion( $self, 'comp_guard' );
    my $hosted = Cwd::getcwd() . '/.workspace/companion/comp_guard';
    $self->true_or_die( -d $hosted, 'hosted by a plain add' );
    my $guard = sub { return guard_line( $self, $_[0] ); };

    my $ok  = $guard->("$comp/src/allowed.py");
    my $bad = $guard->("$comp/src/disallowed.py");
    $self->eq_or_die( $ok->{exit}, 0, "allowed target in the companion's primary checkout permitted: $ok->{out} $ok->{err}" );
    $self->true_or_die( $bad->{exit} != 0, "disallowed target there refused: out=$bad->{out} err=$bad->{err}" );

    my ( undef, $hgd ) = AAPP::Git::git_dir( { dir => $hosted } );
    AAPP::Tests::write_text( "$hgd/aapp_active_plan", "P-1\n" );
    $ok  = $guard->("$hosted/src/allowed.py");
    $bad = $guard->("$hosted/src/disallowed.py");
    $self->eq_or_die( $ok->{exit}, 0, "allowed target in the hosted worktree permitted: $ok->{out} $ok->{err}" );
    $self->true_or_die( $bad->{exit} != 0, "disallowed target there refused: out=$bad->{out} err=$bad->{err}" );
    return 1;
}

sub test_companion_guard_follows_links
{
    my ($self) = @_;
    my $comp = guarded_companion( $self, 'comp_links' );
    my $here = Cwd::getcwd();
    File::Path::make_path( 'src', "$comp/src" );
    my %link = (
        'src/to_allowed.py'    => "$comp/src/allowed.py",
        'src/to_disallowed.py' => "$comp/src/disallowed.py",
        "$comp/src/out.py"     => '/var/data/none/file.py',
    );
    foreach my $name ( sort keys %link ) {
        symlink( $link{$name}, $name ) or die "cannot link $name: $!\n";
    }
    my $r = guard_line( $self, "$here/src/to_allowed.py" );
    $self->eq_or_die( $r->{exit}, 0, "a link to the companion plan's target: $r->{err}" );
    $r = guard_line( $self, "$here/src/to_disallowed.py" );
    $self->eq_or_die( $r->{exit}, 2, "a link to another file of the companion: $r->{err}" );
    $r = guard_line( $self, "$comp/src/out.py" );
    $self->eq_or_die( $r->{exit}, 2, "a companion's link leading out of it: $r->{err}" );
    return 1;
}

sub test_add_path_or_url
{
    my ($self) = @_;
    my $comp = make_plain_repo( $self, "$self->{scratch}/comp_po.$$" );
    my $r    = $self->verb_call( 'companion', 'add', 'comp_po', $comp, 'json' );
    $self->eq_or_die( $r->{exit}, 0, 'a path is added: ' . $r->{err} );
    $self->true_or_die( AAPP::Tests::json_holds( $r->{out}, '"mode": "checkout"' ) && AAPP::Tests::json_holds( $r->{out}, "\"path\": \"$comp\"" ), 'its result names the mode and path', $r->{out} );
    $r = $self->verb_call( 'companion', 'add', 'comp_pw', $comp, 'worktree' );
    $self->eq_or_die( $r->{exit}, 0, 'a path with worktree is added: ' . $r->{err} );
    $self->true_or_die( -d '.workspace/companion/comp_pw', 'as a worktree' );
    my $bare = "$self->{scratch}/comp_url.$$.git";
    $self->ok_cmd( 'git', 'clone', '-q', '--bare', $comp, $bare );
    $self->ok_cmd( 'git', 'config', '--global', "url.$bare.insteadOf", 'https://example.invalid/comp.git' );
    $r = $self->verb_call( 'companion', 'add', 'comp_url', 'https://example.invalid/comp.git' );
    $self->eq_or_die( $r->{exit}, 0, 'a URL is added: ' . $r->{err} );
    $self->true_or_die( -f '.workspace/companion/comp_url/readme.md', 'as a clone' );
    $r = $self->verb_call( 'companion', 'add', 'comp_three', $comp, 'extra' );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /extra/, 'a third value is refused, named', "$r->{out}$r->{err}" );
    return 1;
}

sub test_companion_list_and_bare_advisory
{
    my ($self) = @_;
    my $comp = make_plain_repo( $self, "$self->{scratch}/comp_ls.$$" );
    $self->verb_call( 'companion', 'add', 'comp_ls', $comp );
    my $r = $self->verb_call( 'companion', 'list' );
    $self->eq_or_die( $r->{exit}, 0, 'companion list exits 0: ' . $r->{err} );
    $self->match_or_die( $r->{out}, qr/comp_ls\s+\[checkout\s*\]/, 'it lists the added companion' );
    my $bare = $self->verb_call('companion');
    $self->eq_or_die( $bare->{exit}, 0, 'a bare companion exits 0' );
    $self->match_or_die( $bare->{out}, qr/aapp companion <word>: .*\blist\b.*; see 'aapp help companion'/, 'it answers the advisory' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
