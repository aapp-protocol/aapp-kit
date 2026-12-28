package AAPP::T::Core::Integrate;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Basename ();
use File::Path ();
use POSIX ();
use Time::HiRes ();
use AAPP::Tests ();
use AAPP::TestRepo ();

# Each test_<name> sub is described by its line in lib/docs/core/integrate.md. Run alone: prove -l t/core/integrate.t
# The tests share one copy of the prepared repository (Pool K). Each scenario is a chain of actions on its
# own seeded plan, run once; a test calls the actions it checks, which run their chain first. An action
# sets the settings it needs, restores what a refusal changed, and records as facts what its checks read,
# so a check never reads state a later action changes:
#   M  manual (P-54)            A500-A503    SQ1 squash (P-50)         A505-A509
#   SQ2 module parent (P-51)    A510-A513    SQ3 hotfix cap (P-53)     A515-A518
#   SQ4 no-integrate (P-55)     A520-A522    RB  target rescue (P-55)  A523-A524
#   NW  no worktree (P-60)      A525
#   HK  hook strategy (P-61)    A530-A534    FF  ff and rebase (P-52)  A535-A542
#   G   group P-56 (members P-57, P-59) on module/auth  A545-A561    CL  cleanup  A562-A563

our $HOOKS    = '.agents/skills/aapp-hooks';
our $REGISTRY = "$HOOKS/registry.tsv";
our $GROUP    = 'P-56';
our $MODULE   = 'module/auth';

# A test that runs alone replays its whole chain first: the ff and group chains run up to fourteen verbs.
our %TIMEOUT = map { ( $_ => 240 ) } qw(test_ff_keeps_microcommits_and_deletes_branch test_group_done_gates_merges_and_writes_docs
    test_group_done_commits_nothing_before_every_check_passed test_group_done_conflict_refuses_unchanged test_group_done_conflict_names_merge
    test_group_done_refuses_open_member test_group_done_refuses_feature_branch_checked_out test_group_done_releases_buffer_and_writes_utf8
    test_group_done_links_existing_worktree test_group_done_checks_before_merge test_group_done_veto_rolls_back_parent_merge
    test_auto_rebase_setting_refuses_or_rebases test_auto_rebase_conflict_aborts_cleanly
    test_concurrent_integrations_different_parents_proceed test_parent_lock_contended_wait_and_integration
    test_archive_failure_rolls_back_cas_and_preserves_active_buffer test_hook_strategy_refuses_without_handler_then_delegates
    test_target_refused_for_group_and_member test_done_retries_archived_plan test_group_done_keeps_version_line);

# Usage     : my $root = repo($self)
# Purpose   : Moves the test into the file's copy of the prepared repository and watches its log; plan
#             worktrees and microcommits on.
# Returns   : The repository's path.
sub repo
{
    my ($self) = @_;
    my $root = $self->prepared_repo();
    chdir($root) or die "cannot enter $root: $!\n";
    $self->enable_log($root);
    $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'on' );
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode',    'microcommits' );
    return $root;
}

# Usage     : my $text = trim($text)
# Purpose   : A command's output without its final whitespace.
# Returns   : The text.
sub trim { my ($text) = @_; return $text =~ s/\s+\z//r; }

# Usage     : my $text = all($r)
# Purpose   : A call's output and error output together.
# Returns   : The text.
sub all { my ($r) = @_; return ( $r->{out} // '' ) . ( $r->{err} // '' ); }

# Usage     : my $sha = rev($self, $ref)
# Purpose   : What a ref points at.
# Returns   : The SHA, or '' when it does not exist.
sub rev { my ( $self, $ref ) = @_; my $r = $self->run_cmd( 'git', 'rev-parse', '--verify', '-q', $ref ); return $r->{exit} == 0 ? trim( $r->{out} ) : ''; }

# Usage     : my $text = show($self, $ref, $path)
# Purpose   : A file as a commit holds it.
# Returns   : Its text, or '' when the commit does not hold it.
sub show { my ( $self, $ref, $path ) = @_; my $r = $self->run_cmd( 'git', 'show', "$ref:$path" ); return $r->{exit} == 0 ? $r->{out} : ''; }

# Usage     : my $yes = has_file($self, $ref, $path)
# Purpose   : Whether a commit holds a file.
# Returns   : 1 or ''.
sub has_file { my ( $self, $ref, $path ) = @_; return $self->run_cmd( 'git', 'cat-file', '-e', "$ref:$path" )->{exit} == 0 ? 1 : ''; }

# Usage     : my $branch = current($self)
# Purpose   : The checked-out branch.
# Returns   : Its name.
sub current { my ($self) = @_; return trim( $self->ok_cmd( 'git', 'rev-parse', '--abbrev-ref', 'HEAD' )->{out} ); }

# Usage     : my $text = status_of($self, $dir)
# Purpose   : A checkout's short status.
# Returns   : The text ('' when clean).
sub status_of { my ( $self, $dir ) = @_; return $self->run_cmd( 'git', '-C', $dir, 'status', '--porcelain' )->{out}; }

# Usage     : my $path = pfile($id)
# Purpose   : A plan's file, current or archived.
# Returns   : The path, or undef.
sub pfile
{
    my ($id) = @_;
    my ($n) = $id =~ /([0-9]+)/;
    my ($file) = ( glob(".plans/current/P$n-*.md"), glob(".plans/done/P$n-*.md") );
    return $file;
}

# Usage     : my $where = where_is($id)
# Purpose   : Whether a plan is current or archived.
# Returns   : 'current', 'done' or ''.
sub where_is { my ($id) = @_; my $file = pfile($id) // ''; return $file =~ m{/(current|done)/} ? $1 : ''; }

# Usage     : my $branch = branch_of($id)
# Purpose   : A plan's branch (plan/<file name>).
# Returns   : The name.
sub branch_of { my ($id) = @_; return 'plan/' . File::Basename::basename( pfile($id), '.md' ); }

# Usage     : my $branch = feature_of($id)
# Purpose   : A group's feature branch (feature/<slug>).
# Returns   : The name.
sub feature_of { my ($id) = @_; return 'feature/' . ( File::Basename::basename( pfile($id), '.md' ) =~ s/^P[0-9]+-//r ); }

# Usage     : my $path = target_of($id [, $i])
# Purpose   : A seeded plan's Target File (the first, or the $i-th).
# Returns   : The path.
sub target_of
{
    my ( $id, $i ) = @_;
    my ($n) = $id =~ /([0-9]+)/;
    my ($seed) = grep { $_->[0] == $n } @AAPP::TestRepo::PLANS;
    die "P-$n is no seeded plan\n" if !$seed;
    return $seed->[3][ $i // 0 ];
}

# Usage     : my $wt = wt_of($id)
# Purpose   : A plan's worktree path.
# Returns   : The absolute path.
sub wt_of { my ($id) = @_; my ($n) = $id =~ /([0-9]+)/; return Cwd::getcwd() . "/.workspace/P$n"; }

# Usage     : set($self, 'aapp.integrate' => 'squash', 'aapp.autoRebase' => undef)
# Purpose   : Sets repository settings; undef unsets one.
# Returns   : 1
sub set
{
    my ( $self, @pairs ) = @_;
    while ( my ( $key, $value ) = splice( @pairs, 0, 2 ) ) {
        if ( defined $value ) {
            $self->ok_cmd( 'git', 'config', $key, $value );
        } else {
            $self->run_cmd( 'git', 'config', '--unset', $key );
        }
    }
    return 1;
}

# Usage     : my $r = verb_ok($self, 'start', 'P-50')
# Purpose   : Runs a verb that must succeed.
# Returns   : The call result; dies naming the verb and its output when it fails.
sub verb_ok
{
    my ( $self, @args ) = @_;
    my $r = $self->verb_call(@args);
    $self->true_or_die( $r->{exit} == 0, "aapp @args exits 0", "exit $r->{exit}: " . all($r) );
    return $r;
}

# Usage     : my $r = done($self, @args)
# Purpose   : Runs aapp done.
# Returns   : The call result.
sub done { my ( $self, @args ) = @_; AAPP::Tests::tasks_ticked( $args[0] ); return $self->verb_call( 'done', @args ); }

# Usage     : my $r = group_done($self, $gid)
# Purpose   : Runs aapp group done.
# Returns   : The call result.
sub group_done { my ( $self, @args ) = @_; return $self->verb_call( 'group', 'done', @args ); }

# Usage     : my $r = done_asked($self, "ff\n", @args)
# Purpose   : Runs aapp done as on a terminal (AAPP::Logger::terminal answers yes in the forked call),
#             the text given as the person's answer.
# Returns   : The call result.
sub done_asked
{
    my ( $self, $answer, @args ) = @_;
    require AAPP::Logger;
    no warnings 'redefine';
    local *AAPP::Logger::terminal = sub { return 1 };
    AAPP::Tests::tasks_ticked( $args[0] );
    return $self->verb_call( { stdin => $answer }, 'done', @args );
}

# Usage     : my $r = done_ok($self, @args)
# Purpose   : Runs aapp done, which must succeed.
# Returns   : The call result; dies naming the output when it fails.
sub done_ok { my ( $self, @args ) = @_; AAPP::Tests::tasks_ticked( $args[0] ); return verb_ok( $self, 'done', @args ); }

# Usage     : done_events($self, $r, %want)
# Purpose   : The post-done event of a done call, with the data wanted, once done is ported.
# Returns   : 1
sub done_events
{
    my ( $self, $r, %want ) = @_;
    return $self->event_or_die( $r, 'done', 'done', %want );
}

# Usage     : my $r = with_facts($r, name => $value, ...)
# Purpose   : An action's result: the call result with the facts its checks read.
# Returns   : The result.
sub with_facts { my ( $r, %facts ) = @_; return { %{$r}, facts => \%facts }; }

# Usage     : commit_in($self, $dir, $file, $text, $message)
# Purpose   : Writes a file in a checkout and commits it with aapp commit there.
# Returns   : The commit's call result.
sub commit_in
{
    my ( $self, $dir, $file, $text, $message ) = @_;
    my $r;
    $self->in_dir(
        $dir,
        sub {
            my ($folder) = $file =~ m{^(.*)/};
            File::Path::make_path($folder) if defined $folder;
            AAPP::Tests::write_text( $file, $text );
            $self->ok_cmd( 'git', 'add', $file );
            $r = verb_ok( $self, 'commit', $message );
            $self->event_or_die( $r, 'commits', 'plans', status => 'ok' );
        }
    );
    return $r;
}

# Usage     : my $r = wt_plan($self, $n)
# Purpose   : Seeded plan P-<n> started into its worktree with its first target committed there.
# Returns   : The start's call result.
sub wt_plan
{
    my ( $self, $n ) = @_;
    my $id = "P-$n";
    my $r  = verb_ok( $self, 'start', $id );
    $self->event_or_die( $r, 'start', 'start', id => $id, worktree => ".workspace/P$n" );
    commit_in( $self, wt_of($id), target_of($id), "v=1\n", "feat: $id" );
    return $r;
}

# Usage     : my $sha = on_branch($self, $branch, $file, $text, $message)
# Purpose   : Commits a file on a branch through a temporary worktree (the branch is checked out nowhere
#             else), so the main checkout stays as it is.
# Returns   : The new commit.
sub on_branch
{
    my ( $self, $branch, $file, $text, $message ) = @_;
    return in_temp_worktree(
        $self, $branch,
        sub {
            my ($tmp) = @_;
            my ($folder) = $file =~ m{^(.*)/};
            File::Path::make_path("$tmp/$folder") if defined $folder;
            AAPP::Tests::write_text( "$tmp/$file", $text );
            $self->ok_cmd( 'git', '-C', $tmp, 'add', $file );
            $self->ok_cmd( 'git', '-C', $tmp, 'commit', '-qm', $message, '--no-verify' );
        }
    );
}

# Usage     : my $sha = undo_on($self, $branch, $sha, $path)
# Purpose   : Puts a file on a branch back as it was before the given commit, in a new commit.
# Returns   : The new commit.
sub undo_on
{
    my ( $self, $branch, $sha, $path ) = @_;
    my $existed = has_file( $self, "$sha~1", $path );
    return in_temp_worktree(
        $self, $branch,
        sub {
            my ($tmp) = @_;
            if ($existed) {
                $self->ok_cmd( 'git', '-C', $tmp, 'checkout', "$sha~1", '--', $path );
            } else {
                $self->ok_cmd( 'git', '-C', $tmp, 'rm', '-q', $path );
            }
            $self->ok_cmd( 'git', '-C', $tmp, 'commit', '-qm', "undo $path", '--no-verify' );
        }
    );
}

# Usage     : my $sha = in_temp_worktree($self, $branch, sub { my ($dir) = @_; ... })
# Purpose   : Runs code in the checkout of the branch: where it is checked out, else in a temporary
#             worktree, removed afterwards.
# Returns   : The branch's commit afterwards.
sub in_temp_worktree
{
    my ( $self, $branch, $code ) = @_;
    my $list = $self->ok_cmd( 'git', 'worktree', 'list', '--porcelain' )->{out};
    my ($there) = $list =~ /^worktree (.+)\nHEAD [0-9a-f]+\nbranch refs\/heads\/\Q$branch\E$/m;
    if ( defined $there ) {
        $code->($there);
        return rev( $self, $branch );
    }
    my $tmp = Cwd::getcwd() . '/.git/tmp-wt';
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', $tmp, $branch );
    my $ok    = eval { $code->($tmp); 1 };
    my $error = $@;
    $self->ok_cmd( 'git', 'worktree', 'remove', '--force', $tmp );
    die $error if !$ok;
    return rev( $self, $branch );
}

# Usage     : module_on_develop($self)
# Purpose   : Moves module/auth (cut from C0, before the kit's files) to develop, as a module parent, while
#             it holds no commit of its own.
# Returns   : 1
sub module_on_develop
{
    my ($self) = @_;
    if ( $self->run_cmd( 'git', 'merge-base', '--is-ancestor', $MODULE, 'develop' )->{exit} == 0 ) {
        $self->ok_cmd( 'git', 'branch', '-f', $MODULE, 'develop' );
    }
    return 1;
}

# Usage     : my $r = register_hook($self, $name, $script, $event, $priority)
# Purpose   : Writes a hook handler and adds its registry line (other handlers stay).
# Returns   : The hooks hash call result.
sub register_hook
{
    my ( $self, $name, $script, $event, $priority ) = @_;
    File::Path::make_path($HOOKS);
    AAPP::Tests::write_text( "$HOOKS/$name", $script );
    chmod( 0755, "$HOOKS/$name" ) or die "cannot chmod $name: $!\n";
    my $r     = verb_ok( $self, 'hooks', 'hash', "$HOOKS/$name", 'event', $event, 'timeout', $priority, 'mode', 'gate' );
    my @lines = grep {/^\Q$event\E\t/} split( /\n/, $r->{out} );
    my $kept  = -f $REGISTRY ? AAPP::Tests::read_text($REGISTRY) : '';
    AAPP::Tests::write_text( $REGISTRY, $kept . join( '', map {"$_\n"} @lines ) );
    return $r;
}

# Usage     : unregister_hook($self, $name)
# Purpose   : Removes a handler's registry lines and its script.
# Returns   : 1
sub unregister_hook
{
    my ( $self, $name ) = @_;
    my @kept = grep { index( $_, "$HOOKS/$name" ) < 0 } split( /\n/, AAPP::Tests::read_text($REGISTRY) );
    AAPP::Tests::write_text( $REGISTRY, join( '', map {"$_\n"} @kept ) );
    unlink("$HOOKS/$name") or die "cannot remove $name: $!\n";
    return 1;
}

# Usage     : my $path = lock_path($self, $name)
# Purpose   : Where a named lock lives.
# Returns   : The path.
sub lock_path { my ( $self, $name ) = @_; return trim( lock_script( $self, "print AAPP::Paths::lock_path('$name');" )->{out} ); }

# Usage     : my $r = lock_script($self, $perl)
# Purpose   : Runs Perl code against the kit's AAPP::Paths in a new process in the test's repository,
#             as a verb holding a lock runs.
# Returns   : { exit, out, err }, as run_cmd.
sub lock_script
{
    my ( $self, $code ) = @_;
    return $self->run_cmd( $^X, "-I$self->{kit}/lib", '-MAAPP::Paths', '-MAAPP::Constants=RETURN_OK', '-e', $code );
}

# Usage     : hold_lock($self, $name, $pid)
# Purpose   : Writes a named lock held by the PID.
# Returns   : The lock's path.
sub hold_lock
{
    my ( $self, $name, $pid ) = @_;
    my $lock = lock_path( $self, $name );
    File::Path::make_path($lock);
    AAPP::Tests::write_text( "$lock/pid", "$pid\n" );
    return $lock;
}

# Usage     : act($id, [$after], sub { my ($self) = @_; ... })
# Purpose   : Registers one step of a chain: it needs the steps named, and runs in the repository.
# Returns   : 1
sub act
{
    my ( $id, $after, $code ) = @_;
    return AAPP::Tests::register_action( $id, epoch => 'E0', depends => $after, code => $code );
}

# M: manual, the kit default (P-54): without a terminal a landing needs its strategy named.
act( 'A500', [], sub { wt_plan( $_[0], 54 ) } );
act(
    'A501',
    ['A500'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => undef );
        AAPP::Tests::tasks_ticked('P-54');
        my $plans = rev( $self, 'plans' );
        my $r     = done_asked( $self, "later\n", 'P-54' );
        return with_facts( $r, where => where_is('P-54'), plans_kept => rev( $self, 'plans' ) eq $plans ? 1 : 0 );
    }
);
act(
    'A502',
    ['A501'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => undef );
        my $dev   = rev( $self, 'develop' );
        my $plans = rev( $self, 'plans' );
        my $plain = done( $self, 'P-54' );
        my %refused = ( exit => $plain->{exit}, text => all($plain), where => where_is('P-54'), plans_kept => rev( $self, 'plans' ) eq $plans ? 1 : 0 );
        my $r = done( $self, 'P-54', 'no-integrate' );
        return with_facts(
            $r,
            refused  => \%refused,
            unset    => $self->run_cmd( 'git', 'config', 'aapp.integrate' )->{exit},
            dev_kept => rev( $self, 'develop' ) eq $dev ? 1 : 0,
            wt       => -d wt_of('P-54') ? 1 : 0,
            where    => where_is('P-54'),
        );
    }
);
act(
    'A503',
    ['A502'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'manual' );
        my ( $dev, $plans ) = ( rev( $self, 'develop' ), rev( $self, 'plans' ) );
        my %r;
        foreach my $call ( [ 'archived', 'P-54' ], [ 'target', 'P-54', 'target', 'develop' ] ) {
            my ( $name, @args ) = @{$call};
            my $c = done( $self, @args );
            $r{$name} = { exit => $c->{exit}, text => all($c) };
        }
        @r{qw(dev_kept plans_kept)} = ( rev( $self, 'develop' ) eq $dev ? 1 : 0, rev( $self, 'plans' ) eq $plans ? 1 : 0 );
        my $none = done_asked( $self, "none\n", 'P-54' );
        $r{asked_none} = { exit => $none->{exit}, text => all($none), dev_kept => rev( $self, 'develop' ) eq $dev ? 1 : 0 };
        set( $self, 'aapp.autoRebase' => 'true' );
        my $ff = done( $self, 'P-54', 'ff' );
        set( $self, 'aapp.integrate' => undef, 'aapp.autoRebase' => undef );
        return with_facts( $ff, %r, work => show( $self, 'develop', target_of('P-54') ), wt => -d wt_of('P-54') ? 1 : 0 );
    }
);

# SQ1: squash (P-50), refused while develop moved, then rebased and integrated.
act( 'A505', [], sub { set( $_[0], 'aapp.integrate' => 'squash' ); wt_plan( $_[0], 50 ) } );
act(
    'A507',
    ['A505'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'squash' );
        AAPP::Tests::tasks_ticked('P-50');
        my $plans =trim( $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out} );
        on_branch( $self, 'develop', 'moved.txt', "d=1\n", 'develop moves' );
        my $r = done( $self, 'P-50' );
        return with_facts(
            $r,
            plans_kept => trim( $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out} ) eq $plans ? 1 : 0,
            where      => where_is('P-50'),
        );
    }
);
act( 'A508', ['A507'], sub { $_[0]->ok_cmd( 'git', '-C', wt_of('P-50'), 'rebase', '-q', 'develop' ) } );
act(
    'A509',
    ['A508'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'squash' );
        my $prim   = current($self);
        my $branch = branch_of('P-50');
        my $r      = done( $self, 'P-50' );
        return with_facts(
            $r,
            work    => show( $self, 'develop', target_of('P-50') ),
            message => $self->ok_cmd( 'git', 'log', '-1', '--format=%B', 'develop' )->{out},
            wt      => -d wt_of('P-50') ? 1 : 0,
            branch  => rev( $self, $branch ),
            back    => current($self) eq $prim ? 1 : 0,
            status  => $self->ok_cmd( 'git', 'status', '--porcelain', '--untracked-files=no' )->{out},
        );
    }
);

# SQ2: squash into the module parent (P-51), an ignored file kept, then quarantined.
act(
    'A510',
    [],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'squash' );
        module_on_develop($self);
        my $ignore = show( $self, $MODULE, '.gitignore' );
        on_branch( $self, $MODULE, '.gitignore', $ignore . ".env\n", 'ignore .env' ) if $ignore !~ /^\.env$/m;
        set( $self, 'aapp.devBranch' => $MODULE );
        my $r = eval { wt_plan( $self, 51 ) };
        my $error = $@;
        set( $self, 'aapp.devBranch' => 'develop' );
        die $error if !$r;
        return $r;
    }
);
act(
    'A512',
    ['A510'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'squash' );
        my $dev = rev( $self, 'develop' );
        AAPP::Tests::write_text( wt_of('P-51') . '/.env', "SECRET=1\n" );
        my $r = done( $self, 'P-51' );
        return with_facts(
            $r,
            work     => show( $self, $MODULE, target_of('P-51') ),
            message  => $self->ok_cmd( 'git', 'log', '-1', '--format=%B', $MODULE )->{out},
            dev_kept => rev( $self, 'develop' ) eq $dev ? 1 : 0,
            env      => -f wt_of('P-51') . '/.env' ? 1 : 0,
        );
    }
);
act(
    'A513',
    ['A512'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'squash', 'aapp.quarantineIgnored' => 'true' );
        my $mod = rev( $self, $MODULE );
        my $r   = done( $self, 'P-51' );
        set( $self, 'aapp.quarantineIgnored' => undef );
        my $common = trim( $self->ok_cmd( 'git', 'rev-parse', '--git-common-dir' )->{out} );
        my $kept   = "$common/aapp_quarantine/P-51/.env";
        return with_facts(
            $r,
            mod_kept   => rev( $self, $MODULE ) eq $mod ? 1 : 0,
            wt         => -d wt_of('P-51') ? 1 : 0,
            quarantine => -f $kept ? AAPP::Tests::read_text($kept) : '',
        );
    }
);

# SQ3: the hotfix cap (P-53, seeded with #11, #12, #13).
act( 'A515', [], sub { set( $_[0], 'aapp.integrate' => 'squash' ); wt_plan( $_[0], 53 ) } );
act(
    'A517',
    ['A515'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'squash' );
        my $hotfixes = AAPP::Tests::plan_value( pfile('P-53'), 'Emergency Hotfixes' ) // '';
        my $r        = done( $self, 'P-53' );
        return with_facts( $r, hotfixes => $hotfixes eq '#11, #12, #13' ? 1 : 0 );
    }
);
act(
    'A518',
    ['A517'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'squash' );
        my $r = done( $self, 'P-53', 'override-hotfix-cap' );
        return with_facts( $r, work => show( $self, 'develop', target_of('P-53') ) );
    }
);

# SQ4: no-integrate (P-55).
act( 'A520', [], sub { set( $_[0], 'aapp.integrate' => 'squash' ); wt_plan( $_[0], 55 ) } );
act(
    'A522',
    ['A520'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'squash' );
        my $dev = rev( $self, 'develop' );
        my $r   = done( $self, 'P-55', 'no-integrate' );
        return with_facts( $r, dev_kept => rev( $self, 'develop' ) eq $dev ? 1 : 0, wt => -d wt_of('P-55') ? 1 : 0 );
    }
);

# Usage     : base_names($self, $id, $branch)
# Purpose   : Rewrites a plan's Base to name another branch (its commit kept) and commits it on the plans
#             branch, as when the branch it was cut from is gone.
# Returns   : 1
sub base_names
{
    my ( $self, $id, $branch ) = @_;
    my $file = pfile($id);
    my ($sha) = ( AAPP::Tests::plan_value( $file, 'Base' ) // '' ) =~ /`([0-9a-f]+)`/;
    AAPP::Tests::plan_set( $file, Base => "`$sha` ($branch)" );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', $file =~ s{^\.plans/}{}r );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', "test: $id Base names $branch", '--no-verify' );
    return 1;
}

# RB: P-55, archived without landing, its Base naming no branch, then a branch that is gone; target rescues it.
act(
    'A523',
    ['A522'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'squash' );
        base_names( $self, 'P-55', 'detached' );
        my $plans = rev( $self, 'plans' );
        my $r     = done( $self, 'P-55' );
        return with_facts( $r, plans_kept => rev( $self, 'plans' ) eq $plans ? 1 : 0, wt => -d wt_of('P-55') ? 1 : 0 );
    }
);
act(
    'A524',
    ['A523'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'squash' );
        base_names( $self, 'P-55', 'gone/base' );
        my $gone = done( $self, 'P-55' );
        set( $self, 'aapp.autoRebase' => 'true' );
        my $r = done( $self, 'P-55', 'target', 'develop' );
        set( $self, 'aapp.autoRebase' => undef );
        return with_facts(
            $r,
            gone => { exit => $gone->{exit}, text => all($gone) },
            work => show( $self, 'develop', target_of('P-55') ),
            wt   => -d wt_of('P-55') ? 1 : 0,
        );
    }
);

# NW: a plan started without a worktree (P-60), worked in the main checkout on develop.
act(
    'A525',
    [],
    sub {
        my ($self) = @_;
        my $root = Cwd::getcwd();
        my $prim = current($self);
        set( $self, 'aapp.integrate' => 'squash', 'aapp.planWorktrees' => 'off' );
        my $r = eval {
            verb_ok( $self, 'start', 'P-60' );
            $self->ok_cmd( 'git', 'checkout', '-q', 'develop' );
            commit_in( $self, $root, target_of('P-60'), "p=1\n", 'feat: plain' );
            my ( $dev, $head ) = ( rev( $self, 'develop' ), rev( $self, 'HEAD' ) );
            my $done = done( $self, 'P-60' );
            with_facts(
                $done,
                dev_kept  => rev( $self, 'develop' ) eq $dev  ? 1 : 0,
                head_kept => rev( $self, 'HEAD' ) eq $head    ? 1 : 0,
                integrat  => all($done) =~ s/\Q$root\E//gr =~ /integrat/i ? 1 : 0,
            );
        };
        my $error = $@;
        $self->run_cmd( 'git', 'checkout', '-q', $prim );
        set( $self, 'aapp.planWorktrees' => 'on' );
        die $error if !$r;
        return $r;
    }
);

# HK: the hook strategy (P-61): refused without a handler, a failing handler, then delegated.
act( 'A530', [], sub { wt_plan( $_[0], 61 ) } );
act(
    'A532',
    ['A530'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'hook' );
        my $r = done( $self, 'P-61' );
        return with_facts( $r, where => where_is('P-61') );
    }
);
act(
    'A533',
    ['A532'],
    sub {
        my ($self) = @_;
        my $root = Cwd::getcwd();
        set( $self, 'aapp.integrate' => 'hook' );
        register_hook( $self, 'integ.sh',
            "#!/usr/bin/env bash\np=\"\$(cat)\"\n[ -f \"\$AAPP_HOOK_FAIL\" ] && exit 1\nprintf \"%s\\n\" \"\$p\" > \"\$AAPP_HOOK_OUT\"\nexit 0\n",
            'on-integrate', '10' );
        local $ENV{AAPP_HOOK_OUT}  = "$root/.git/integ.json";
        local $ENV{AAPP_HOOK_FAIL} = "$root/.git/integ.fail";
        AAPP::Tests::write_text( $ENV{AAPP_HOOK_FAIL}, '' );
        my $r = done( $self, 'P-61' );
        unlink( $ENV{AAPP_HOOK_FAIL} ) or die "cannot remove the fail flag: $!\n";
        return with_facts( $r, where => where_is('P-61') );
    }
);
act(
    'A534',
    ['A533'],
    sub {
        my ($self) = @_;
        my $root = Cwd::getcwd();
        set( $self, 'aapp.integrate' => 'hook' );
        local $ENV{AAPP_HOOK_OUT}  = "$root/.git/integ.json";
        local $ENV{AAPP_HOOK_FAIL} = "$root/.git/integ.fail";
        my $dev = rev( $self, 'develop' );
        my $r   = done( $self, 'P-61' );
        unregister_hook( $self, 'integ.sh' );
        return with_facts(
            $r,
            payload  => -f $ENV{AAPP_HOOK_OUT} ? AAPP::Tests::read_text( $ENV{AAPP_HOOK_OUT} ) : '',
            dev_kept => rev( $self, 'develop' ) eq $dev ? 1 : 0,
            wt       => -d wt_of('P-61') ? 1 : 0,
            branch   => branch_of('P-61'),
        );
    }
);

# FF: ff with two commits (P-52): a failed archive rolls back, a conflicting rebase aborts, aapp.autoRebase
# refuses or rebases, and the parent's lock is waited for.
act(
    'A535',
    [],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'ff' );
        my $r = wt_plan( $self, 52 );
        commit_in( $self, wt_of('P-52'), target_of( 'P-52', 1 ), "w=1\n", 'feat: P-52 two' );
        return $r;
    }
);
act(
    'A538',
    ['A535'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'ff', 'aapp.autoRebase' => undef );
        my $dev = rev( $self, 'develop' );
        my $wt  = wt_of('P-52');
        my $buf = trim( $self->ok_cmd( 'git', '-C', $wt, 'rev-parse', '--git-path', 'aapp_active_plan' )->{out} );
        $buf = "$wt/$buf" if $buf !~ m{^/};
        chmod( 0555, '.plans/done' ) or die "cannot lock .plans/done: $!\n";
        my $r = eval { done( $self, 'P-52' ) };
        my $error = $@;
        chmod( 0755, '.plans/done' ) or die "cannot unlock .plans/done: $!\n";
        die $error if !$r;
        return with_facts(
            $r,
            dev_kept => rev( $self, 'develop' ) eq $dev ? 1 : 0,
            bound    => trim( AAPP::Tests::read_text($buf) ),
            where    => where_is('P-52'),
        );
    }
);
act(
    'A539',
    ['A538'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'ff', 'aapp.autoRebase' => 'true' );
        my $sha = on_branch( $self, 'develop', target_of('P-52'), "conflict=1\n", 'conflict advance' );
        my $r   = done( $self, 'P-52' );
        set( $self, 'aapp.autoRebase' => undef );
        return with_facts( $r, conflict => $sha, wt => -d wt_of('P-52') ? 1 : 0, status => status_of( $self, wt_of('P-52') ), where => where_is('P-52') );
    }
);
act(
    'A540',
    ['A539'],
    sub {
        my ($self) = @_;
        my $sha = $self->action('A539')->{facts}{conflict};
        undo_on( $self, 'develop', $sha, target_of('P-52') );
        return $self->ok_cmd( 'git', 'rev-parse', 'develop' );
    }
);
act(
    'A541',
    ['A540'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'ff', 'aapp.autoRebase' => 'false' );
        my $r = done( $self, 'P-52' );
        set( $self, 'aapp.autoRebase' => undef );
        return with_facts( $r, wt => -d wt_of('P-52') ? 1 : 0 );
    }
);
act(
    'A542',
    ['A541'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'ff', 'aapp.autoRebase' => 'true' );
        my $branch = branch_of('P-52');
        my $other  = hold_lock( $self, "integrate/$MODULE", $$ );
        my $lock   = lock_path( $self, 'integrate/develop' );
        my $pid    = fork();
        die "cannot fork the lock holder: $!\n" if !defined $pid;
        if ( $pid == 0 ) {
            File::Path::make_path($lock);
            AAPP::Tests::write_text( "$lock/pid", "$$\n" );
            sleep 3;
            File::Path::remove_tree($lock);
            POSIX::_exit(0);
        }
        Time::HiRes::sleep(0.5);
        my $r = done( $self, 'P-52' );
        waitpid( $pid, 0 );
        File::Path::remove_tree($other);
        set( $self, 'aapp.autoRebase' => undef );
        return with_facts(
            $r,
            subjects => $self->ok_cmd( 'git', 'log', '-2', '--format=%s', 'develop' )->{out},
            work     => show( $self, 'develop', target_of('P-52') ) . show( $self, 'develop', target_of( 'P-52', 1 ) ),
            branch   => rev( $self, $branch ),
            wt       => -d wt_of('P-52') ? 1 : 0,
        );
    }
);

# G: group P-56 on module/auth, with a pre-done recorder that, for P-56, writes what the gate saw to
# .git/gi-gate and vetoes while .git/gi-veto exists.
act(
    'A545',
    [],
    sub {
        my ($self) = @_;
        my $root = Cwd::getcwd();
        my $flags = "$root/.git";
        module_on_develop($self);
        AAPP::Tests::write_text( "$flags/gi-group", "$GROUP\n" );
        return register_hook( $self, 'rec.sh', <<"EOF", 'pre-done', '30' );
#!/usr/bin/env bash
p="\$(cat)"
id="\$(printf '%s' "\$p" | sed -nE 's/.*"plan_id": *"([^"]*)".*/\\1/p' | head -1)"
wt="\$(printf '%s' "\$p" | sed -nE 's/.*"worktree": *"([^"]*)".*/\\1/p' | head -1)"
ch="\$(printf '%s' "\$p" | sed -nE 's/.*"commit_hash": *"([^"]*)".*/\\1/p' | head -1)"
[ "\$id" = "\$(cat "$flags/gi-group" 2>/dev/null)" ] || exit 0
{ echo "wt=\$wt"
  grep -q 'Seed K 56 Architecture' "\$wt/ARCHITECTURE.md" 2>/dev/null && echo arch=yes || echo arch=no
  grep -q 'Seed K 56 Codemap' "$root/.agents/CODEMAP.md" && echo map=yes || echo map=no
  [ -f "\$wt/src/moved.sh" ] && echo moved=yes || echo moved=no
  [ -L "\$wt/.agents" ] && echo links=yes || echo links=no
  echo "ch=\$ch"; echo "head=\$(git -C "\$wt" rev-parse HEAD 2>/dev/null)"; } > "$flags/gi-gate"
[ ! -f "$flags/gi-veto" ]
EOF
    }
);
act(
    'A546',
    ['A545'],
    sub {
        my ($self) = @_;
        my $r = verb_ok( $self, 'group', 'start', $GROUP, 'base', $MODULE );
        $self->event_or_die( $r, 'start', 'start', id => $GROUP, type => 'group', base_branch => $MODULE );
        return $r;
    }
);
act(
    'A547',
    ['A546'],
    sub {
        my ($self) = @_;
        my $r = verb_ok( $self, 'start', 'P-57' );
        $self->event_or_die( $r, 'start', 'start', id => 'P-57', group => $GROUP );
        commit_in( $self, wt_of('P-57'), target_of('P-57'), "v=1\n", 'feat: P-57' );
        return $r;
    }
);
act(
    'A549',
    ['A547'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'ff' );
        my $r = done( $self, 'P-57' );
        return with_facts( $r, feature => show( $self, feature_of($GROUP), target_of('P-57') ), parent => show( $self, $MODULE, target_of('P-57') ) );
    }
);
act(
    'A550',
    ['A549'],
    sub {
        my ($self) = @_;
        my $r = verb_ok( $self, 'start', 'P-59' );
        commit_in( $self, wt_of('P-59'), target_of('P-59'), "v=1\n", 'feat: P-59' );
        return $r;
    }
);
act(
    'A551',
    ['A550'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'ff' );
        AAPP::Tests::tasks_ticked('P-59');
        my ( $mod, $fb, $plans ) = ( rev( $self, $MODULE ), rev( $self, feature_of($GROUP) ), rev( $self, 'plans' ) );
        my ( %r, $first );
        foreach my $id ( $GROUP, 'P-59' ) {
            my $c = done( $self, $id, 'target', 'develop' );
            $first //= $c;
            $r{$id} = { exit => $c->{exit}, text => all($c), where => where_is($id) };
        }
        return with_facts(
            $first, %r,
            mod_kept   => rev( $self, $MODULE ) eq $mod ? 1 : 0,
            fb_kept    => rev( $self, feature_of($GROUP) ) eq $fb ? 1 : 0,
            plans_kept => rev( $self, 'plans' ) eq $plans ? 1 : 0,
        );
    }
);
act(
    'A552',
    ['A550'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'ff' );
        my ( $mod, $fb ) = ( rev( $self, $MODULE ), rev( $self, feature_of($GROUP) ) );
        my $r = group_done( $self, $GROUP );
        return with_facts(
            $r,
            mod_kept => rev( $self, $MODULE ) eq $mod ? 1 : 0,
            fb_kept  => rev( $self, feature_of($GROUP) ) eq $fb ? 1 : 0,
            where    => where_is($GROUP),
        );
    }
);
act( 'A553', ['A552'], sub { set( $_[0], 'aapp.integrate' => 'ff' ); done_ok( $_[0], 'P-59' ) } );

# The feature branch checked out in the main checkout: the group's done refuses before any change.
act(
    'A554',
    ['A553'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'ff' );
        my $prim = current($self);
        my ( $mod, $fb ) = ( rev( $self, $MODULE ), rev( $self, feature_of($GROUP) ) );
        $self->ok_cmd( 'git', 'switch', '-q', feature_of($GROUP) );
        my $r = eval { group_done( $self, $GROUP ) };
        my $error = $@;
        $self->ok_cmd( 'git', 'switch', '-q', $prim );
        die $error if !$r;
        return with_facts(
            $r,
            mod_kept => rev( $self, $MODULE ) eq $mod ? 1 : 0,
            fb_kept  => rev( $self, feature_of($GROUP) ) eq $fb ? 1 : 0,
            where    => where_is($GROUP),
            wt       => -d wt_of($GROUP) ? 1 : 0,
        );
    }
);
act(
    'A555',
    ['A554'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'ff' );
        my $prim = current($self);
        my $sha  = on_branch( $self, $MODULE, target_of('P-57'), "conflict=1\n", 'conflicting' );
        my $fb   = rev( $self, feature_of($GROUP) );
        my $r    = group_done( $self, $GROUP );
        return with_facts(
            $r,
            conflict => $sha,
            mod_kept => rev( $self, $MODULE ) eq $sha ? 1 : 0,
            fb_kept  => rev( $self, feature_of($GROUP) ) eq $fb ? 1 : 0,
            where    => where_is($GROUP),
            back     => current($self) eq $prim ? 1 : 0,
            map      => AAPP::Tests::read_text('.agents/CODEMAP.md') =~ /Seed K 56 Codemap/ ? 1 : 0,
        );
    }
);
act(
    'A556',
    ['A555'],
    sub {
        my ($self) = @_;
        my $sha = $self->action('A555')->{facts}{conflict};

        # Put back, not undone by a new commit: a moved parent would be merged into the feature branch
        # before the gate, and A557's veto must find the feature branch as the members left it.
        if ( rev( $self, $MODULE ) eq $sha ) {
            $self->ok_cmd( 'git', 'branch', '-f', $MODULE, "$sha~1" );
        } else {
            undo_on( $self, $MODULE, $sha, target_of('P-57') );
        }
        return $self->ok_cmd( 'git', 'rev-parse', $MODULE );
    }
);
act(
    'A557',
    ['A561'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'ff' );
        my $veto = Cwd::getcwd() . '/.git/gi-veto';
        my $fb   = rev( $self, feature_of($GROUP) );
        AAPP::Tests::write_text( $veto, '' );
        my $r = eval { group_done( $self, $GROUP ) };
        my $error = $@;
        unlink($veto) or die "cannot remove the veto: $!\n";
        die $error if !$r;
        return with_facts( $r, fb_kept => rev( $self, feature_of($GROUP) ) eq $fb ? 1 : 0, where => where_is($GROUP), status => status_of( $self, wt_of($GROUP) ) );
    }
);
act(
    'A558',
    ['A557'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'ff' );
        my $hook = AAPP::Tests::read_text('.githooks/pre-commit');
        AAPP::Tests::write_text( '.githooks/pre-commit', "#!/usr/bin/env bash\nexit 1\n" );
        my $r = eval { group_done( $self, $GROUP ) };
        my $error = $@;
        AAPP::Tests::write_text( '.githooks/pre-commit', $hook );
        die $error if !$r;
        return with_facts( $r, status => status_of( $self, wt_of($GROUP) ) );
    }
);
act(
    'A559',
    ['A558'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'ff' );
        on_branch( $self, $MODULE, 'src/moved.sh', "m=1\n", 'parent moved' );
        on_branch( $self, $MODULE, 'ARCHITECTURE.md', "# Architecture 🧭\n\nPréambule.\n", 'parent architecture' );
        my $text = AAPP::Tests::read_text( pfile('P-57') );
        my ($asha) = $text =~ /^- `([0-9a-f]+)`/m;
        ($asha) = $text =~ /Commits:\*\* `([0-9a-f]+)`/ if !defined $asha;
        require AAPP::Paths;
        my $buf = AAPP::Paths::buffer_path( Cwd::getcwd() );
        AAPP::Tests::write_text( $buf, "$GROUP\n" );
        AAPP::Tests::write_text( "$buf.prev", "P-1\n" );
        # A group worktree made by hand: on the feature branch, without the kit links.
        my $wt = wt_of($GROUP);
        if ( -d $wt ) {
            unlink( map {"$wt/$_"} grep { -l "$wt/$_" } qw(.githooks .agents .plans .claude) );
        } else {
            $self->ok_cmd( 'git', 'worktree', 'add', '-q', $wt, feature_of($GROUP) );
        }
        my $r = group_done( $self, $GROUP );
        return with_facts(
            $r,
            buffer    => -e $buf ? AAPP::Tests::read_text($buf) : '',
            prev      => -e "$buf.prev" ? AAPP::Tests::read_text("$buf.prev") : '',
            members   => show( $self, $MODULE, target_of('P-57') ) . show( $self, $MODULE, target_of('P-59') ),
            feature   => rev( $self, feature_of($GROUP) ),
            in_parent => defined $asha && $self->run_cmd( 'git', 'merge-base', '--is-ancestor', $asha, $MODULE )->{exit} == 0 ? 1 : 0,
            where     => where_is($GROUP),
            gate      => AAPP::Tests::read_text('.git/gi-gate'),
            root      => Cwd::getcwd(),
            moved     => has_file( $self, $MODULE, 'src/moved.sh' ),
            arch      => show( $self, $MODULE, 'ARCHITECTURE.md' ),
            map       => AAPP::Tests::read_text('.agents/CODEMAP.md'),
            map_state => $self->ok_cmd( 'git', '-C', '.agents', 'status', '--porcelain', 'CODEMAP.md' )->{out},
            changelog => show( $self, $MODULE, 'CHANGELOG.md' ),
            archived  => join( '', map { AAPP::Tests::read_text($_) } glob( '.plans/done/P' . ( $GROUP =~ s/^P-//r ) . '-*.md' ) ),
        );
    }
);

sub test_manual_default_archives_without_integrating
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A502');
    my $f = $r->{facts};
    $self->eq_or_die( $f->{refused}{exit},       1,         'plain done refuses without a terminal', $f->{refused}{text} );
    $self->eq_or_die( $f->{refused}{where},      'current', 'the plan stays current' );
    $self->eq_or_die( $f->{refused}{plans_kept}, 1,         'nothing is committed' );
    $self->eq_or_die( $r->{exit}, 0, 'done no-integrate succeeds', all($r) );
    $self->eq_or_die( $f->{unset},    1,      'no setting: the kit default, manual' );
    $self->eq_or_die( $f->{dev_kept}, 1,      'nothing is integrated' );
    $self->eq_or_die( $f->{wt},       1,      'the worktree stays' );
    $self->eq_or_die( $f->{where},    'done', 'the plan is archived' );
    $self->true_or_die( index( all($r), 'done P-54 squash | ff | hook' ) >= 0, 'the landing advice names the strategies', all($r) );
    done_events( $self, $r, id => 'P-54', integrate => 'manual', worktree_removed => 0 );
    return 1;
}

sub test_manual_refuses_without_a_strategy
{
    my ($self) = @_;
    repo($self);
    my $plain = $self->action('A502')->{facts}{refused};
    my $r     = $self->action('A503');
    my $f     = $r->{facts};
    foreach my $case ( [ 'plain done', $plain ], [ 'done on the archived plan', $f->{archived} ], [ 'target without a strategy', $f->{target} ] ) {
        my ( $name, $c ) = @{$case};
        $self->eq_or_die( $c->{exit}, 1, "$name refuses", $c->{text} );
        $self->true_or_die( index( $c->{text}, 'aapp.integrate is manual' ) >= 0,             "$name: the error names the setting",    $c->{text} );
        $self->true_or_die( index( $c->{text}, 'aapp done P-54 squash | ff | hook' ) >= 0,    "$name: and the strategies",            $c->{text} );
        $self->true_or_die( index( $c->{text}, 'aapp done P-54 no-integrate' ) >= 0,          "$name: and how to archive only",       $c->{text} );
    }
    $self->eq_or_die( $f->{dev_kept},   1, 'the refusals land nothing' );
    $self->eq_or_die( $f->{plans_kept}, 1, 'and commit nothing' );
    $self->eq_or_die( $r->{exit}, 0, 'done P-54 ff lands', all($r) );
    $self->eq_or_die( $f->{work}, "v=1\n", 'the work is on develop' );
    $self->eq_or_die( $f->{wt},   0,       'the worktree is removed' );
    return 1;
}

sub test_manual_asks_in_a_terminal
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A501');
    $self->true_or_die( index( all($r), 'Land P-54 with: squash / ff / hook / none (archive only)?' ) >= 0, 'the question is asked', all($r) );
    $self->eq_or_die( $r->{exit}, 1, 'an answer that is no choice refuses', all($r) );
    $self->true_or_die( index( all($r), "'later' is not one of squash, ff, hook or none" ) >= 0, 'naming the choices', all($r) );
    $self->eq_or_die( $r->{facts}{where},      'current', 'the plan stays current' );
    $self->eq_or_die( $r->{facts}{plans_kept}, 1,         'nothing is committed' );
    my $none = $self->action('A503')->{facts}{asked_none};
    $self->eq_or_die( $none->{exit}, 0, 'none is taken', $none->{text} );
    $self->true_or_die( index( $none->{text}, 'P-54 stays archived; nothing landed.' ) >= 0, 'the plan stays archived', $none->{text} );
    $self->eq_or_die( $none->{dev_kept}, 1, 'nothing lands' );
    return 1;
}

sub test_done_retries_archived_plan
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A534');
    $self->eq_or_die( $r->{exit}, 0, 'plain done on the archived plan lands it with the setting (hook)', all($r) );
    $self->true_or_die( $r->{facts}{payload} ne '', 'the handler is given the branch' );
    my $sq = $self->action('A513');
    $self->eq_or_die( $sq->{exit}, 0, 'plain done on the archived plan finishes its squash landing', all($sq) );
    $self->eq_or_die( $sq->{facts}{wt}, 0, 'its worktree is removed' );
    return 1;
}

sub test_done_refuses_base_without_branch
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A523');
    $self->eq_or_die( $r->{exit}, 1, 'done refuses', all($r) );
    $self->true_or_die( index( all($r), "No integration target: the plan's Base names no branch; name one with 'target <branch>'." ) >= 0, 'naming target', all($r) );
    $self->eq_or_die( $r->{facts}{plans_kept}, 1, 'nothing is committed' );
    $self->eq_or_die( $r->{facts}{wt},         1, 'the worktree stays' );
    return 1;
}

sub test_target_rescues_plan_with_gone_base
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A524');
    my $f = $r->{facts};
    $self->eq_or_die( $f->{gone}{exit}, 1, 'done refuses while the Base names a branch that is gone', $f->{gone}{text} );
    $self->true_or_die( index( $f->{gone}{text}, "'gone/base' is not a local branch" ) >= 0, 'naming the branch', $f->{gone}{text} );
    $self->eq_or_die( $r->{exit}, 0, 'target develop lands it', all($r) );
    $self->eq_or_die( $f->{work}, "v=1\n", 'the work is on develop' );
    $self->eq_or_die( $f->{wt},   0,       'the worktree is removed' );
    return 1;
}

sub test_target_refused_for_group_and_member
{
    my ($self) = @_;
    repo($self);
    my $f = $self->action('A551')->{facts};
    my %want = ( $GROUP => "Unknown argument 'target' for 'aapp group done'", 'P-59' => "A member lands on its group's feature branch; 'target' is for a plan in no group." );
    foreach my $id ( $GROUP, 'P-59' ) {
        $self->eq_or_die( $f->{$id}{exit}, 1, "$id with target refuses", $f->{$id}{text} );
        $self->true_or_die( index( $f->{$id}{text}, $want{$id} ) >= 0, "$id: the refusal says why", $f->{$id}{text} );
        $self->eq_or_die( $f->{$id}{where}, 'current', "$id stays current" );
    }
    $self->eq_or_die( $f->{mod_kept},   1, 'the parent is unchanged' );
    $self->eq_or_die( $f->{fb_kept},    1, 'the feature branch is unchanged' );
    $self->eq_or_die( $f->{plans_kept}, 1, 'nothing is committed' );
    return 1;
}

sub test_squash_integrates_with_trailers_and_cleans_up
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A509');
    my $f = $r->{facts};
    $self->eq_or_die( $r->{exit}, 0, 'done succeeds after the rebase', all($r) );
    $self->match_or_die( $f->{work},    qr/^v=1$/m,               'the work is on develop' );
    $self->match_or_die( $f->{message}, qr/^Plan-ID: P-50$/m,     'the Plan-ID trailer' );
    $self->match_or_die( $f->{message}, qr/^Plan-Parent: develop$/m, 'the Plan-Parent trailer' );
    $self->eq_or_die( $f->{wt},     0,  'the worktree is removed' );
    $self->eq_or_die( $f->{branch}, '', 'the branch is removed' );
    $self->eq_or_die( $f->{back},   1,  'the main checkout is back on its branch' );
    $self->eq_or_die( $f->{status}, '', 'and clean' );
    done_events( $self, $r, id => 'P-50', integrate => 'squash', parent_branch => 'develop', worktree_removed => 1 );
    return 1;
}

sub test_integrates_into_module_parent_not_develop
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A512');
    my $f = $r->{facts};
    $self->eq_or_die( $r->{exit}, 0, 'done succeeds', all($r) );
    $self->match_or_die( $f->{work}, qr/^v=1$/m, 'the work lands on module/auth' );
    $self->eq_or_die( $f->{dev_kept}, 1, 'not on develop' );
    $self->match_or_die( $f->{message}, qr/^Plan-Parent: module\/auth$/m, 'naming its parent' );
    done_events( $self, $r, id => 'P-51', integrate => 'squash', parent_branch => $MODULE );
    return 1;
}

sub test_ff_keeps_microcommits_and_deletes_branch
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A542');
    my $f = $r->{facts};
    $self->eq_or_die( $r->{exit}, 0, 'done succeeds', all($r) );
    $self->eq_or_die( $f->{subjects}, "feat: P-52 two\nfeat: P-52\n", 'both commits are kept on develop' );
    $self->eq_or_die( $f->{branch},   '',                             'the branch is deleted' );
    $self->eq_or_die( $f->{wt},       0,                              'the worktree is removed' );
    done_events( $self, $r, id => 'P-52', integrate => 'ff', parent_branch => 'develop', worktree_removed => 1 );
    return 1;
}

sub test_preflight_failure_archives_nothing
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A507');
    $self->true_or_die( $r->{exit} != 0, 'done is refused' );
    $self->match_or_die( all($r), qr/rebase/i, 'asking for a rebase' );
    $self->eq_or_die( $r->{facts}{where},      'current', 'the plan stays current' );
    $self->eq_or_die( $r->{facts}{plans_kept}, 1,         'nothing is committed' );
    $self->no_event_or_die( $r, 'done', 'done' );
    return 1;
}

sub test_hotfix_cap_vetoes_without_override
{
    my ($self) = @_;
    repo($self);
    my $refused = $self->action('A517');
    $self->eq_or_die( $refused->{facts}{hotfixes}, 1, 'the plan has three hotfixes' );
    $self->true_or_die( $refused->{exit} != 0, 'done is refused past the cap' );
    $self->true_or_die( index( all($refused), 'override-hotfix-cap' ) >= 0, 'naming the override', all($refused) );
    $self->event_or_die( $refused, 'health', 'veto', pair => 'hotfix_cap', file => qr{P53-} );
    $self->no_event_or_die( $refused, 'done', 'done' );
    my $r = $self->action('A518');
    $self->eq_or_die( $r->{exit}, 0, 'the override integrates', all($r) );
    $self->match_or_die( $r->{facts}{work}, qr/^v=1$/m, 'the work is on develop' );
    done_events( $self, $r, id => 'P-53', integrate => 'squash' );
    return 1;
}

sub test_ignored_files_refuse_cleanup_then_quarantine
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A512');
    $self->eq_or_die( $r->{exit}, 0, 'done integrates', all($r) );
    $self->match_or_die( $r->{facts}{work}, qr/^v=1$/m, 'the work is on module/auth' );
    $self->eq_or_die( $r->{facts}{env}, 1, 'the worktree is kept' );
    $self->true_or_die( index( all($r), '.env' ) >= 0 && index( all($r), 'force-cleanup' ) >= 0, 'naming the file and force-cleanup', all($r) );
    done_events( $self, $r, id => 'P-51', integrate => 'squash', worktree_removed => 0 );
    my $retry = $self->action('A513');
    my $f     = $retry->{facts};
    $self->eq_or_die( $retry->{exit}, 0, 'the retry succeeds', all($retry) );
    $self->eq_or_die( $f->{mod_kept},   1,             'without merging again' );
    $self->eq_or_die( $f->{wt},         0,             'the worktree is cleaned up' );
    $self->eq_or_die( $f->{quarantine}, "SECRET=1\n",  'the file is in quarantine' );
    done_events( $self, $retry, id => 'P-51', worktree_removed => 1 );
    return 1;
}

sub test_no_integrate_token_archives_only
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A522');
    $self->eq_or_die( $r->{exit}, 0, 'done succeeds', all($r) );
    $self->eq_or_die( $r->{facts}{dev_kept}, 1, 'the parent is left' );
    $self->eq_or_die( $r->{facts}{wt},       1, 'and the worktree' );
    done_events( $self, $r, id => 'P-55', worktree_removed => 0 );
    return 1;
}

sub test_plan_without_worktree_never_integrated
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A525');
    my $f = $r->{facts};
    $self->eq_or_die( $r->{exit}, 0, 'done succeeds', all($r) );
    $self->eq_or_die( $f->{dev_kept},  1, 'develop is unchanged' );
    $self->eq_or_die( $f->{head_kept}, 1, 'HEAD is unchanged' );
    $self->eq_or_die( $f->{integrat},  0, 'no integration is mentioned' );
    done_events( $self, $r, id => 'P-60', worktree_removed => 0 );
    return 1;
}

sub test_hook_strategy_refuses_without_handler_then_delegates
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A532');
    $self->true_or_die( $r->{exit} != 0 && index( all($r), 'on-integrate' ) >= 0, 'without a handler done is refused', all($r) );
    $self->eq_or_die( $r->{facts}{where}, 'current', 'the plan stays current' );
    $r = $self->action('A533');
    $self->true_or_die( $r->{exit} != 0, 'a failing handler fails done', all($r) );
    $self->eq_or_die( $r->{facts}{where}, 'done', 'after archiving' );
    $self->event_or_die( $r, 'hook', 'dispatch', step => 'on-integrate', called => 1, status => 'failed' );
    $r = $self->action('A534');
    my $f = $r->{facts};
    $self->eq_or_die( $r->{exit}, 0, 'the retry with integrate succeeds', all($r) );
    $self->true_or_die( AAPP::Tests::json_holds( $f->{payload}, qq{"plan_branch": "$f->{branch}"} ), 'the handler gets the plan branch', $f->{payload} );
    $self->true_or_die( AAPP::Tests::json_holds( $f->{payload}, '"target_branch": "develop"' ),      'and the target branch',            $f->{payload} );
    $self->eq_or_die( $f->{dev_kept}, 1, 'the kit merges nothing itself' );
    $self->eq_or_die( $f->{wt},       1, 'and keeps the worktree' );
    $self->event_or_die( $r, 'hook', 'dispatch', step => 'on-integrate', called => 1, status => 'ok' );
    done_events( $self, $r, id => 'P-61', integrate => 'hook', worktree_removed => 0 );
    return 1;
}

sub test_member_integrates_into_feature_branch
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A549');
    $self->eq_or_die( $r->{exit}, 0, 'the member is done', all($r) );
    $self->match_or_die( $r->{facts}{feature}, qr/^v=1$/m, 'its work is on the feature branch' );
    $self->true_or_die( $r->{facts}{parent} !~ /^v=1$/m, 'not on the parent' );
    done_events( $self, $r, id => 'P-57', parent_branch => feature_of($GROUP) );
    return 1;
}

sub test_group_done_refuses_open_member
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A552');
    my $f = $r->{facts};
    $self->true_or_die( $r->{exit} != 0 && index( all($r), 'P-59' ) >= 0, 'the group is refused, naming the open member', all($r) );
    $self->eq_or_die( $f->{mod_kept}, 1,         'the parent is unchanged' );
    $self->eq_or_die( $f->{fb_kept},  1,         'the feature branch is unchanged' );
    $self->eq_or_die( $f->{where},    'current', 'the group stays current' );
    $self->no_event_or_die( $r, 'group', 'docs' );
    return 1;
}

sub test_group_done_gates_merges_and_writes_docs
{
    my ($self) = @_;
    repo($self);
    my $r    = $self->action('A559');
    my $f    = $r->{facts};
    my $gate = $f->{gate};
    $self->eq_or_die( $r->{exit}, 0, 'the group is done', all($r) );
    $self->eq_or_die( $f->{members}, "v=1\nv=1\n", 'both members are on the parent' );
    $self->eq_or_die( $f->{feature},   '',     'the feature branch is gone' );
    $self->eq_or_die( $f->{in_parent}, 1,      "member P-57's commit is in the parent" );
    $self->eq_or_die( $f->{where},     'done', 'the group is archived' );
    $self->match_or_die( $gate, qr/^wt=\Q$f->{root}\E\//m, 'the gate ran in the project' );
    $self->true_or_die( $gate =~ /^moved=yes$/m && $f->{moved}, 'the moved parent was merged in before the gate', $gate );
    $self->true_or_die( $gate =~ /^arch=no$/m && $gate =~ /^map=no$/m, 'the docs come after the gate', $gate );
    my ($gch)   = $gate =~ /^ch=(.*)$/m;
    my ($ghead) = $gate =~ /^head=(.*)$/m;
    $self->true_or_die( defined $gch && $gch ne '' && index( $ghead // '', $gch ) == 0, 'the gate ran on the head it names', $gate );
    $self->match_or_die( $f->{arch}, qr/^## Seed K 56 Architecture$/m, 'the ARCHITECTURE.md section is committed' );
    $self->match_or_die( $f->{map},  qr/^## Seed K 56 Codemap$/m,      'the CODEMAP.md section is written' );
    $self->eq_or_die( $f->{map_state}, '', 'and committed' );
    my @lines = split( /\n/, all($r) );
    my ($map_at)   = grep { $lines[$_] =~ /CODEMAP\.md/ } 0 .. $#lines;
    my ($clean_at) = grep { $lines[$_] =~ /\[Cleanup\]/ } 0 .. $#lines;
    $self->true_or_die( defined $map_at && defined $clean_at && $map_at < $clean_at && $lines[-1] =~ /\[Cleanup\]/, 'cleanup comes last', all($r) );
    $self->true_or_die( index( $f->{changelog}, "Seed K 56 (`$GROUP`)" ) >= 0 && index( $f->{changelog}, '(`P-57`)' ) >= 0, 'the umbrella changelog entry', $f->{changelog} );
    $self->event_or_die( $r, 'hook',  'dispatch', step => 'pre-done', called => 1, status => 'ok' );
    $self->event_or_die( $r, 'group', 'docs', group_id => $GROUP, action => 'apply' );
    $self->event_or_die( $r, 'done',  'done', id => $GROUP, type => 'group', parent_branch => $MODULE, worktree_removed => 1 );
    return 1;
}

sub test_group_done_keeps_version_line
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A559');
    my $f = $r->{facts};
    $self->eq_or_die( $r->{exit}, 0, 'the group is done without a marker pair', all($r) );
    $self->match_or_die( $f->{archived}, qr/^<!-- AAPP-PROTOCOL v\S+ -->$/m, 'the archived group keeps its version line' );
    $self->true_or_die( index( $f->{archived}, '<!-- AAPP-PROTOCOL:START' ) < 0, 'and holds no marker pair', $f->{archived} );
    return 1;
}

sub test_group_done_conflict_refuses_unchanged
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A555');
    my $f = $r->{facts};
    $self->true_or_die( $r->{exit} != 0, 'the group is refused', all($r) );
    $self->eq_or_die( $f->{mod_kept}, 1,         'the parent is unchanged' );
    $self->eq_or_die( $f->{fb_kept},  1,         'the feature branch is unchanged' );
    $self->eq_or_die( $f->{where},    'current', 'the group stays current' );
    $self->eq_or_die( $f->{back},     1,         'the main checkout is on its branch' );
    $self->eq_or_die( $f->{map},      0,         'no CODEMAP.md section is written' );
    $self->no_event_or_die( $r, 'group', 'docs' );
    return 1;
}

sub test_group_done_conflict_names_merge
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A555');
    $self->true_or_die( $r->{exit} != 0, 'the group is refused', all($r) );
    $self->match_or_die( all($r), qr/^\s+\Q${\ target_of('P-57')}\E$/m, 'the conflicted file is named', all($r) );
    $self->true_or_die( index( all($r), "aapp group merge $GROUP" ) >= 0, 'and aapp group merge', all($r) );
    return 1;
}

sub test_group_done_commits_nothing_before_every_check_passed
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A557');
    $self->true_or_die( $r->{exit} != 0, 'a gate veto refuses', all($r) );
    $self->eq_or_die( $r->{facts}{fb_kept}, 1,         'the feature branch is unchanged' );
    $self->eq_or_die( $r->{facts}{where},   'current', 'the group stays current' );
    $self->eq_or_die( $r->{facts}{status},  '',        'its worktree is clean' );
    $self->event_or_die( $r, 'hook', 'dispatch', step => 'pre-done', status => 'veto' );
    $r = $self->action('A558');
    $self->true_or_die( $r->{exit} != 0 && index( all($r), "Could not commit the group's ARCHITECTURE.md" ) >= 0, 'a refused docs commit refuses', all($r) );
    $self->eq_or_die( $r->{facts}{status}, '', 'leaving the worktree clean' );
    $r = $self->action('A559');
    $self->eq_or_die( $r->{exit}, 0, 'the next run lands it', all($r) );
    $self->match_or_die( $r->{facts}{arch}, qr/^## Seed K 56 Architecture$/m, 'with its section' );
    $self->event_or_die( $r, 'group', 'docs', group_id => $GROUP, action => 'apply' );
    return 1;
}

sub test_group_done_refuses_feature_branch_checked_out
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A554');
    my $f = $r->{facts};
    $self->true_or_die( $r->{exit} != 0 && index( all($r), 'checked out in the main checkout' ) >= 0 && index( all($r), 'git -C ' ) >= 0,
        'the group is refused, naming the main checkout and the switch', all($r) );
    $self->eq_or_die( $f->{mod_kept}, 1,         'the parent is unchanged' );
    $self->eq_or_die( $f->{fb_kept},  1,         'the feature branch is unchanged' );
    $self->eq_or_die( $f->{where},    'current', 'the group stays current' );
    $self->eq_or_die( $f->{wt},       0,         'no worktree is made' );
    $self->no_event_or_die( $r, 'group', 'docs' );
    return 1;
}

sub test_group_done_releases_buffer_and_writes_utf8
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A559');
    my $f = $r->{facts};
    $self->eq_or_die( $r->{exit}, 0, 'the group is done', all($r) );
    $self->true_or_die( index( all($r), "Released group $GROUP from the active-plan buffer of the main checkout" ) >= 0, 'the release is named', all($r) );
    $self->eq_or_die( $f->{buffer}, '',          "the main checkout's buffer is empty" );
    $self->eq_or_die( $f->{prev},   "$GROUP\n", 'its previous plan is the group' );
    $self->true_or_die( index( all($r), 'Wide character' ) < 0, 'no Wide character warning', all($r) );
    $self->true_or_die( index( $f->{arch}, "# Architecture 🧭\n\nPréambule.\n" ) == 0, "the parent's non-ASCII text is kept as it was", $f->{arch} );
    $self->match_or_die( $f->{arch}, qr/^## Seed K 56 Architecture$/m, 'the section is added' );
    return 1;
}

sub test_group_done_links_existing_worktree
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A559');
    $self->eq_or_die( $r->{exit}, 0, 'the group is done from a worktree made by hand', all($r) );
    $self->match_or_die( $r->{facts}{gate}, qr/^links=yes$/m, 'the gate ran with the kit linked into it', $r->{facts}{gate} );
    return 1;
}

act(
    'A560',
    ['A556'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'ff' );
        on_branch( $self, $MODULE, 'ahead_check.txt', "1\n", 'parent ahead' );
        require AAPP::Paths;
        my $buf = AAPP::Paths::buffer_path( Cwd::getcwd() );
        AAPP::Tests::write_text( $buf, "$GROUP\n" );
        my $gf           = pfile($GROUP);
        my $plans_before = trim( $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out} );
        AAPP::Tests::plan_change( $gf, sub {
            my ($doc) = @_;
            $doc->add_sub( 'Blast Radius', '### 🧪 Required Test Files' );
            return $doc->sub_append( 'Blast Radius', 'Required Test Files', '- `t/missing.t`' );
        } );
        my $fb_before = rev( $self, feature_of($GROUP) );
        my $r         = group_done( $self, $GROUP );
        my %f         = (
            fb_kept => rev( $self, feature_of($GROUP) ) eq $fb_before ? 1 : 0,
            wt      => -d wt_of($GROUP) ? 1 : 0,
            buffer  => -e $buf ? AAPP::Tests::read_text($buf) : '',
        );
        $self->ok_cmd( 'git', '-C', '.plans', 'reset', '--hard', $plans_before );
        unlink($buf);
        return with_facts( $r, %f );
    }
);
act(
    'A561',
    ['A560'],
    sub {
        my ($self) = @_;
        set( $self, 'aapp.integrate' => 'ff' );
        on_branch( $self, $MODULE, 'ahead_veto.txt', "1\n", 'parent ahead' );
        require AAPP::Paths;
        my $buf = AAPP::Paths::buffer_path( Cwd::getcwd() );
        AAPP::Tests::write_text( $buf, "$GROUP\n" );
        my $fb_before = rev( $self, feature_of($GROUP) );
        my $veto      = Cwd::getcwd() . '/.git/gi-veto';
        AAPP::Tests::write_text( $veto, '' );
        my $r   = eval { group_done( $self, $GROUP ) };
        my $err = $@;
        unlink($veto);
        die $err if !$r;
        require AAPP::Doc::Head;
        my %f = (
            fb_kept => rev( $self, feature_of($GROUP) ) eq $fb_before ? 1 : 0,
            wt      => -d wt_of($GROUP) ? 1 : 0,
            field   => AAPP::Doc::Head->plan_doc( pfile($GROUP) )->header('Worktree') // '',
            buffer  => -e $buf ? AAPP::Tests::read_text($buf) : '',
        );
        unlink($buf);
        return with_facts( $r, %f );
    }
);

sub test_group_done_checks_before_merge
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A560');
    my $f = $r->{facts};
    $self->true_or_die( $r->{exit} != 0, 'tdd gate refuses group done', all($r) );
    $self->eq_or_die( $f->{fb_kept}, 1,          'feature branch is not merged before checks' );
    $self->eq_or_die( $f->{wt},      0,          'group worktree is not created before checks' );
    $self->eq_or_die( $f->{buffer},  "$GROUP\n", 'main checkout buffer is not released before checks' );
    return 1;
}

sub test_group_done_veto_rolls_back_parent_merge
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A561');
    my $f = $r->{facts};
    $self->true_or_die( $r->{exit} != 0, 'pre-done veto refuses group done', all($r) );
    $self->event_or_die( $r, 'hook', 'dispatch', step => 'pre-done', status => 'veto' );
    $self->eq_or_die( $f->{fb_kept}, 1,          'feature branch rolled back to pre-merge commit' );
    $self->eq_or_die( $f->{wt},      0,          'newly created group worktree removed on veto' );
    $self->eq_or_die( $f->{field},   '',         'Worktree field restored on veto' );
    $self->eq_or_die( $f->{buffer},  "$GROUP\n", 'released buffer restored on veto' );
    my $ok = $self->action('A559');
    $self->eq_or_die( $ok->{facts}{where}, 'done', 'subsequent run archives group', all($ok) );
    return 1;
}

# Usage     : my $text = cleanup_said($ig [, $dir])
# Purpose   : Runs AAPP::Plan::ig_cleanup on its own (from $dir when given), its output caught.
# Returns   : What it printed, stdout and stderr together.
sub cleanup_said
{
    my ( $ig, $dir ) = @_;
    require AAPP::Plan;
    my $root    = Cwd::getcwd();
    my $caught  = "$root/.git/cleanup-said.$$";
    open( my $out, '>&', \*STDOUT ) or die "cannot keep stdout: $!\n";
    open( my $err, '>&', \*STDERR ) or die "cannot keep stderr: $!\n";
    open( STDOUT, '>', $caught ) or die "cannot catch stdout: $!\n";
    open( STDERR, '>&', \*STDOUT ) or die "cannot catch stderr: $!\n";
    chdir($dir) if defined $dir;
    eval { AAPP::Plan::ig_cleanup( 'P-0', { mode => 'ff', %{$ig} } ); 1 } or print STDERR "died: $@";
    open( STDOUT, '>&', $out ) or die "cannot restore stdout: $!\n";
    open( STDERR, '>&', $err ) or die "cannot restore stderr: $!\n";
    chdir($root) or die "cannot return to $root: $!\n";
    my $text = AAPP::Tests::read_text($caught);
    unlink($caught);
    return $text;
}

# CL: the cleanup after an integration, on branches of its own: run from inside the worktree it removes,
# a branch with commits the target lacks, and a check git cannot make.
act(
    'A562',
    [],
    sub {
        my ($self) = @_;
        my $wt = Cwd::getcwd() . '/.workspace/Pcl';
        $self->ok_cmd( 'git', 'worktree', 'add', '-q', '-b', 'cleanup/inside', $wt, 'develop' );
        my $said = cleanup_said( { wt => $wt, plan_br => 'cleanup/inside', target_br => 'develop' }, $wt );
        return with_facts( { exit => 0 }, said => $said, wt => -d $wt ? 1 : 0, branch => rev( $self, 'refs/heads/cleanup/inside' ) );
    }
);
act(
    'A563',
    [],
    sub {
        my ($self) = @_;
        $self->ok_cmd( 'git', 'branch', 'cleanup/ahead', 'develop' );
        on_branch( $self, 'cleanup/ahead', 'ahead.txt', "a\n", 'ahead one' );
        on_branch( $self, 'cleanup/ahead', 'ahead.txt', "b\n", 'ahead two' );
        my $none   = Cwd::getcwd() . '/.workspace/Pnone';
        my $ahead  = cleanup_said( { wt => $none, plan_br => 'cleanup/ahead', target_br => 'develop' } );
        my $failed = cleanup_said( { wt => $none, plan_br => 'cleanup/ahead', target_br => 'no-such-branch' } );
        my $kept   = rev( $self, 'refs/heads/cleanup/ahead' );
        $self->ok_cmd( 'git', 'branch', '-D', 'cleanup/ahead' );
        return with_facts( { exit => 0 }, ahead => $ahead, failed => $failed, kept => $kept );
    }
);

sub test_cleanup_from_inside_worktree
{
    my ($self) = @_;
    repo($self);
    my $f = $self->action('A562')->{facts};
    $self->eq_or_die( $f->{wt},     0,  'the worktree is removed', $f->{said} );
    $self->eq_or_die( $f->{branch}, '', 'the merged branch is deleted', $f->{said} );
    $self->true_or_die( $f->{said} !~ /WARN|ERROR/, 'no warning', $f->{said} );
    return 1;
}

sub test_cleanup_unmerged_branch_message
{
    my ($self) = @_;
    repo($self);
    my $f = $self->action('A563')->{facts};
    $self->true_or_die( $f->{kept} ne '', 'the unmerged branch is kept' );
    $self->match_or_die( $f->{ahead}, qr/'cleanup\/ahead' has 2 commits not in 'develop'; the branch is kept so they are not lost\./, 'the commits are counted', $f->{ahead} );
    $self->match_or_die( $f->{ahead}, qr/^\s+See them:\s+git log --oneline develop\.\.cleanup\/ahead$/m,  'how to see them',  $f->{ahead} );
    $self->match_or_die( $f->{ahead}, qr/^\s+Drop them:\s+git branch -D cleanup\/ahead$/m,               'how to drop them', $f->{ahead} );
    $self->match_or_die( $f->{failed}, qr/Could not check whether 'cleanup\/ahead' is in 'no-such-branch': .+; the branch is kept\./, 'a check git cannot make says so', $f->{failed} );
    return 1;
}

sub test_auto_rebase_setting_refuses_or_rebases
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A541');
    $self->true_or_die( $r->{exit} != 0 && all($r) =~ /rebase it first/i, 'aapp.autoRebase false refuses', all($r) );
    $self->eq_or_die( $r->{facts}{wt}, 1, 'the worktree stays' );
    $r = $self->action('A542');
    $self->eq_or_die( $r->{exit}, 0, 'aapp.autoRebase true integrates', all($r) );
    $self->eq_or_die( $r->{facts}{wt}, 0, 'the worktree is cleaned up' );
    $self->match_or_die( $r->{facts}{work}, qr/^v=1\nw=1$/m, 'the work is on develop' );
    $self->true_or_die( index( all($r), 'Successfully rebased' ) >= 0, 'after a rebase', all($r) );
    done_events( $self, $r, id => 'P-52', integrate => 'ff', worktree_removed => 1 );
    return 1;
}

sub test_auto_rebase_conflict_aborts_cleanly
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A539');
    my $f = $r->{facts};
    $self->true_or_die( $r->{exit} != 0 && all($r) =~ /Automated rebase encountered merge conflicts/i, 'the conflicting rebase aborts', all($r) );
    $self->eq_or_die( $f->{wt},     1,         'the worktree stays' );
    $self->eq_or_die( $f->{status}, '',        'clean' );
    $self->eq_or_die( $f->{where},  'current', 'the plan stays open' );
    $self->no_event_or_die( $r, 'done', 'done' );
    return 1;
}

sub test_named_lock_acquire_and_release
{
    my ($self) = @_;
    repo($self);
    my $script = <<'EOF';
my $lock = AAPP::Paths::lock_path('test/foo');
( AAPP::Paths::lock_acquire( 'test/foo', 2, 'Test Lock' ) )[0] == RETURN_OK or exit 1;
-d $lock or exit 2;
open( my $fh, '<', "$lock/pid" ) or exit 3;
chomp( my $holder = <$fh> // '' );
$holder eq $$ or exit 3;
close($fh);
AAPP::Paths::lock_release('test/foo');
!-d $lock or exit 4;
EOF
    $self->eq_or_die( lock_script( $self, $script )->{exit}, 0, 'the lock holds its PID and is removed on release' );
    return 1;
}

sub test_named_lock_reentrancy
{
    my ($self) = @_;
    repo($self);
    my $script = "( AAPP::Paths::lock_acquire( 'test/reentrant', 2 ) )[0] == RETURN_OK or exit 1;\n"
        . "( AAPP::Paths::lock_acquire( 'test/reentrant', 2 ) )[0] == RETURN_OK or exit 2;\nAAPP::Paths::lock_release('test/reentrant');\n";
    $self->eq_or_die( lock_script( $self, $script )->{exit}, 0, 'the holder acquires its lock again' );
    return 1;
}

sub test_named_lock_stale_pid_takeover
{
    my ($self) = @_;
    repo($self);
    hold_lock( $self, 'test/stale', 999999 );
    my $r = lock_script( $self,
        "my (\$rc) = AAPP::Paths::lock_acquire( 'test/stale', 2, 'Stale Lock' ); AAPP::Paths::lock_release('test/stale'); exit( \$rc == RETURN_OK ? 0 : 1 );" );
    $self->eq_or_die( $r->{exit}, 0, 'a dead holder is taken over' );
    $self->match_or_die( all($r), qr/Taking over the stale/, 'with a notice' );
    return 1;
}

sub test_concurrent_integrations_different_parents_proceed
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A542');
    $self->eq_or_die( $r->{exit}, 0, 'done integrates while module/auth is locked', all($r) );
    $self->match_or_die( $r->{facts}{work}, qr/^v=1$/m, 'into develop' );
    done_events( $self, $r, id => 'P-52', integrate => 'ff', parent_branch => 'develop' );
    return 1;
}

sub test_precommit_rejects_raw_commit_on_locked_parent
{
    my ($self) = @_;
    repo($self);
    my $prim = current($self);
    $self->ok_cmd( 'git', 'checkout', '-q', 'develop' );
    my $lock = hold_lock( $self, 'integrate/develop', $$ );
    AAPP::Tests::write_text( 'raw_test.txt', "raw=1\n" );
    $self->ok_cmd( 'git', 'add', 'raw_test.txt' );
    my $r = $self->run_cmd( 'git', 'commit', '-m', 'raw commit attempt' );
    File::Path::remove_tree($lock);
    $self->ok_cmd( 'git', 'reset', '-q', 'HEAD', 'raw_test.txt' );
    unlink('raw_test.txt');
    $self->ok_cmd( 'git', 'checkout', '-q', $prim );
    $self->true_or_die( $r->{exit} != 0, 'the raw commit is refused' );
    $self->match_or_die( all($r), qr/is currently locked for integration/, 'naming the lock' );
    return 1;
}

sub test_parent_lock_contended_wait_and_integration
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A542');
    $self->eq_or_die( $r->{exit}, 0, 'done integrates once the lock is free', all($r) );
    $self->true_or_die( index( all($r), 'held by PID' ) >= 0, 'saying it waits', all($r) );
    $self->match_or_die( $r->{facts}{work}, qr/^v=1$/m, 'the work is on develop' );
    done_events( $self, $r, id => 'P-52', integrate => 'ff' );
    return 1;
}

sub test_archive_failure_rolls_back_cas_and_preserves_active_buffer
{
    my ($self) = @_;
    repo($self);
    my $r = $self->action('A538');
    my $f = $r->{facts};
    $self->true_or_die( $r->{exit} != 0, 'the archive fails', all($r) );
    $self->eq_or_die( $f->{dev_kept}, 1,         'the parent is put back' );
    $self->eq_or_die( $f->{bound},    'P-52',    'the plan stays bound' );
    $self->eq_or_die( $f->{where},    'current', 'the plan stays current' );
    $self->no_event_or_die( $r, 'done', 'done' );
    return 1;
}

# Usage     : my $s = parent_scene($self, 'name' [, member_done => 1, request => 1])
# Purpose   : A fresh repository with plan worktrees on: ARCHITECTURE.md and .agents/CODEMAP.md each with
#             one section, a group P-<g> under '* **Landing:** parent' whose Architecture & Codemap
#             replaces both (stamped), started on the current branch, and member P-90 started from it with
#             one commit; with member_done it is done (squash); with request, R1 of P-90 refused first.
# Returns   : { gid, gfile, parent, member }.
sub parent_scene
{
    my ( $self, $name, %opt ) = @_;
    my $must = sub {
        my ( $label, $r ) = @_;
        die AAPP::Tests::where() . ": $label exited $r->{exit}\n" . all($r) if $r->{exit} != 0;
        return $r;
    };
    $self->fresh_repo($name);
    $self->enable_log( Cwd::getcwd() );
    $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'on' );
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode',    'microcommits' );
    AAPP::Tests::write_text( 'ARCHITECTURE.md', "# Architecture\n\n## Parent Section\nold architecture\n" );
    AAPP::Tests::write_text( 'CHANGELOG.md',    "# Changelog\n\n## [Unreleased]\n" );
    $self->ok_cmd( 'git', 'add', 'ARCHITECTURE.md', 'CHANGELOG.md' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'docs: architecture', '--no-verify' );
    AAPP::Tests::write_text( '.agents/CODEMAP.md', "# Codemap\n\n## Map Section\nold codemap\n" );
    $self->ok_cmd( 'git', '-C', '.agents', 'add', 'CODEMAP.md' );
    $self->ok_cmd( 'git', '-C', '.agents', 'commit', '-qm', 'rules(agents): codemap', '--no-verify' );
    my ( $gid, $gfile, $parent ) = $self->group_drafted( 'landing-parent', 'unfrozen' );
    $self->ok_cmd( 'git', 'config', 'aapp.devBranch', $parent );
    my $sections = join( "\n",
        '### ARCHITECTURE.md', '````markdown', '## Parent Section', 'new architecture', '````', '',
        '### .agents/CODEMAP.md', '````markdown', '## Map Section', 'new codemap', '````', '' );
    AAPP::Tests::plan_hand_edit( $gfile, AAPP::Tests::read_text($gfile) =~ s/### ARCHITECTURE\.md\nNo changes\.\n\n### \.agents\/CODEMAP\.md\nNo changes\.\n/$sections/r );
    $must->( 'plan commit', $self->verb_call( 'plan', 'commit', $gid, 'the sections' ) );
    $must->( 'landing', $self->verb_call( 'group', 'landing', $gid, 'parent' ) );
    $must->( 'freeze',  $self->verb_call( 'plan', 'freeze', $gid ) );
    $must->( 'start',   $self->verb_call( 'group', 'start', $gid, 'base', $parent ) );
    my $member = '.plans/current/P90-member.md';
    foreach my $m ( [ 90, 'member', 'src/member.py' ], [ 91, 'second', 'src/second.py' ] ) {
        AAPP::Tests::plan_write(
            ".plans/current/P$m->[0]-$m->[1].md",
            AAPP::Tests::plan_fixture(
                "Plan P-$m->[0]: " . ucfirst( $m->[1] ),
                [   'Target Issue' => 'none', 'Plan ID' => "P-$m->[0]", Changelog => "Added: $m->[1] work", 'Commit Mode' => 'microcommits',
                    'Changelog Mode' => 'plan', Status => '🔷 Frozen', Base => 'none', Group => $gid
                ],
                [ '<!-- AAPP-PROTOCOL:START v0.9.0 -->', '<!-- AAPP-PROTOCOL:END -->' ],
                [ 'Technical Blueprint', 'Member text.' ],
                [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => $m->[2], why => 'the work' } ) ]
            )
        );
    }
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture: members', '--no-verify' );
    $must->( 'add', $self->verb_call( 'group', 'add', $gid, 'P-90', 'last', 'the member' ) );
    $must->( 'member start', $self->verb_call( 'plan', 'start', 'P-90' ) );
    File::Path::make_path('.workspace/P90/src');
    AAPP::Tests::write_text( '.workspace/P90/src/member.py', "member=1\n" );
    $self->ok_cmd( 'git', '-C', '.workspace/P90', 'add', 'src/member.py' );
    $must->( 'member commit', $self->in_dir( '.workspace/P90', sub { return $self->verb_call( 'commit', 'feat: member work' ) } ) );
    if ( $opt{request} ) {
        $must->( 'request', $self->in_dir( '.workspace/P90', sub { return $self->verb_call( 'amend', 'request', 'P-90', 'file', 'src/other.py', 'another file' ) } ) );
        $must->( 'refuse', $self->verb_call( 'amend', 'refuse', $gid, '1', 'not needed' ) );
    }
    if ( $opt{member_done} ) {
        AAPP::Tests::tasks_ticked('P-90');
        $must->( 'member done', $self->verb_call( 'plan', 'done', 'P-90', 'squash' ) );
    }
    return { gid => $gid, gfile => $gfile, parent => $parent, member => $member };
}

sub test_parent_member_integrates_into_parent
{
    my ($self) = @_;
    my $s = parent_scene( $self, 'parent-member', member_done => 1 );
    $self->eq_or_die( show( $self, $s->{parent}, 'src/member.py' ), "member=1\n", "the member's work is on the parent" );
    $self->eq_or_die( $self->run_cmd( 'git', 'rev-list', '--merges', $s->{parent} )->{out}, '', 'no merge commit' );
    my $r = $self->verb_call( 'group', 'add', $s->{gid}, 'P-91', 'last', 'the second' );
    $self->eq_or_die( $r->{exit}, 0, 'the second member joins', all($r) );
    $r = $self->verb_call( 'plan', 'start', 'P-91' );
    $self->eq_or_die( $r->{exit}, 0, 'the next member starts', all($r) );
    $self->eq_or_die( AAPP::Tests::read_text('.workspace/P91/src/member.py'), "member=1\n", 'with the first member in it' );
    return 1;
}

sub test_parent_group_done_writes_docs_on_parent
{
    my ($self) = @_;
    my $s      = parent_scene( $self, 'parent-docs', member_done => 1 );
    my $before = rev( $self, $s->{parent} );
    my $r      = group_done( $self, $s->{gid} );
    $self->eq_or_die( $r->{exit}, 0, 'the group is done', all($r) );
    $self->match_or_die( show( $self, $s->{parent}, 'ARCHITECTURE.md' ), qr/^## Parent Section\nnew architecture$/m, 'the ARCHITECTURE.md section on the parent' );
    $self->match_or_die( show( $self, $s->{parent}, 'CHANGELOG.md' ), qr/\(`\Q$s->{gid}\E`\)/, 'the umbrella changelog entry on the parent' );
    $self->eq_or_die( trim( $self->ok_cmd( 'git', 'rev-list', '--count', "$before..$s->{parent}" )->{out} ), 1, 'one docs commit on the parent' );
    $self->eq_or_die( $self->run_cmd( 'git', 'rev-list', '--merges', $s->{parent} )->{out}, '', 'no feature-branch merge' );
    $self->match_or_die( AAPP::Tests::read_text('.agents/CODEMAP.md'), qr/^## Map Section\nnew codemap$/m, 'CODEMAP.md lands in .agents' );
    $self->eq_or_die( status_of( $self, '.agents' ), '', 'and is committed' );
    $self->eq_or_die( where_is( $s->{gid} ), 'done', 'the group is archived' );
    return 1;
}

sub test_parent_group_done_leaves_no_worktree
{
    my ($self) = @_;
    my $s   = parent_scene( $self, 'parent-clean', member_done => 1 );
    my ($n) = $s->{gid} =~ /([0-9]+)/;
    my $br  = "plan/P$n-landing-parent";
    my $hook = "$self->{scratch}/veto.sh";
    AAPP::Tests::write_text( $hook, "#!/bin/sh\ncat >/dev/null\nexit 1\n" );
    chmod( 0755, $hook ) or die "cannot chmod $hook: $!\n";
    my ($row) = grep {/^pre-done\t/} split( /\n/, $self->verb_call( 'hooks', 'hash', $hook, 'event', 'pre-done', 'timeout', '10', 'mode', 'gate' )->{out} );
    File::Path::make_path($HOOKS);
    AAPP::Tests::write_text( $REGISTRY, "$row\n" );
    my $r = group_done( $self, $s->{gid} );
    $self->true_or_die( $r->{exit} != 0, 'a pre-done veto refuses', all($r) );
    $self->true_or_die( !-e ".workspace/P$n" && rev( $self, $br ) eq '', 'no worktree or branch after a refusal', all($r) );
    $self->eq_or_die( where_is( $s->{gid} ), 'current', 'the group stays current' );
    AAPP::Tests::write_text( $REGISTRY, '' );
    $r = group_done( $self, $s->{gid} );
    $self->eq_or_die( $r->{exit}, 0, 'the next run lands it', all($r) );
    $self->true_or_die( !-e ".workspace/P$n" && rev( $self, $br ) eq '', 'no worktree or branch after success', all($r) );
    return 1;
}

sub test_parent_group_done_refuses_open_member
{
    my ($self) = @_;
    my $s      = parent_scene( $self, 'parent-open' );
    my $before = rev( $self, $s->{parent} );
    my $plans  = trim( $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out} );
    my $r      = group_done( $self, $s->{gid} );
    $self->true_or_die( $r->{exit} != 0 && index( all($r), 'P-90' ) >= 0, 'refused, naming the open member', all($r) );
    $self->eq_or_die( rev( $self, $s->{parent} ), $before, 'the parent unchanged' );
    $self->eq_or_die( trim( $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out} ), $plans, 'nothing committed' );
    return 1;
}

sub test_parent_group_done_drift_commits_nothing
{
    my ($self) = @_;
    my $s = parent_scene( $self, 'parent-drift', member_done => 1 );
    AAPP::Tests::write_text( 'ARCHITECTURE.md', "# Architecture\n\n## Parent Section\nchanged meanwhile\n" );
    $self->ok_cmd( 'git', 'commit', '-qam', 'docs: changed meanwhile', '--no-verify' );
    my $before = rev( $self, $s->{parent} );
    my $r      = group_done( $self, $s->{gid} );
    $self->true_or_die( $r->{exit} != 0 && index( all($r), 'Parent Section' ) >= 0, 'a drifted section is refused, naming it', all($r) );
    $self->eq_or_die( rev( $self, $s->{parent} ), $before, 'the parent unchanged' );
    $self->eq_or_die( where_is( $s->{gid} ), 'current', 'the group not archived' );
    return 1;
}

sub test_parent_group_done_dirty_primary_refused
{
    my ($self) = @_;
    my $s = parent_scene( $self, 'parent-dirty', member_done => 1 );
    AAPP::Tests::write_text( 'ARCHITECTURE.md', AAPP::Tests::read_text('ARCHITECTURE.md') . "uncommitted\n" );
    my $before = rev( $self, $s->{parent} );
    my $r      = group_done( $self, $s->{gid} );
    $self->true_or_die( $r->{exit} != 0, 'a dirty primary checkout is refused', all($r) );
    $self->eq_or_die( rev( $self, $s->{parent} ), $before, 'the parent unchanged' );
    $self->eq_or_die( where_is( $s->{gid} ), 'current', 'the group not archived' );
    return 1;
}

sub test_parent_group_done_returns_requests
{
    my ($self) = @_;
    my $s = parent_scene( $self, 'parent-requests', member_done => 1, request => 1 );
    my $r = group_done( $self, $s->{gid} );
    $self->eq_or_die( $r->{exit}, 0, 'the group is done', all($r) );
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/P90-member.md'), qr/^### Amendments\n(?:.*\n)*- \*\*R1\*\* .*`src\/other\.py`.*refused/m, "the refused request returned to P-90's own Amendments" );
    my ($archived) = glob(".plans/done/P*-landing-parent.md");
    $self->true_or_die( AAPP::Tests::read_text($archived) !~ /src\/other\.py/, "and left the group's ledger" );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
