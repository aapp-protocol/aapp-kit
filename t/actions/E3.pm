package AAPP::T::Actions::E3;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd          ();
use File::Path   ();
use Time::HiRes  ();
use AAPP::Tests  ();

# Epoch E3: plan worktrees (planWorktrees on), on the action worker's one copy of the prepared
# repository. Inventory: .plans/pickup/salvage/start.md.

# Usage     : my $out = git_out($self, @args)
# Purpose   : A git command that must succeed, its output without the final newline.
# Returns   : The output.
sub git_out { my ( $self, @args ) = @_; return AAPP::T::Actions::E1::git_out( $self, @args ); }

# Usage     : my $r = in_repo($self, sub { ... })
# Purpose   : Runs the code in the prepared repository with plan worktrees on.
# Returns   : What the code returns.
sub in_repo
{
    my ( $self, $code ) = @_;
    return AAPP::T::Actions::E1::in_repo(
        $self,
        sub {
            $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'on' );
            return $code->();
        }
    );
}

# Usage     : my $p = wt_plan($self, 'alpha')
# Purpose   : A frozen plan targeting src/wt-<name>.py and the shared docs CHANGELOG.md, .agents/CODEMAP.md.
# Returns   : { id, n, file, slug, path (.workspace/P<n>), branch (plan/P<n>-<slug>) }.
sub wt_plan
{
    my ( $self, $name ) = @_;
    my $id   = AAPP::T::Actions::E2::frozen_plan( $self, "wt-$name", [ "src/wt-$name.py", 'CHANGELOG.md', '.agents/CODEMAP.md' ] );
    my $file = AAPP::T::Actions::E0::plan_file($id);
    my $n    = AAPP::T::Actions::E1::num($id);
    my $slug = $file =~ s{.*/P$n-}{}r =~ s/\.md\z//r;
    return { id => $id, n => $n, file => $file, slug => $slug, path => ".workspace/P$n", branch => "plan/P$n-$slug" };
}

# Usage     : my $c = start_wt($self, $plan, @tokens)
# Purpose   : Starts a plan and records the start's effects on its worktree, branch, plan file and buffers.
# Returns   : { call, text, same, head_same, buffer (main checkout), buffer_same, dir, wt_branch, wt_head,
#             wt_buffer, wt_status, branch_exists, upstream }.
sub start_wt
{
    my ( $self, $p, @tokens ) = @_;
    my $before = AAPP::Tests::plan_text( $p->{file} );
    my $head   = git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' );
    my $buf    = AAPP::T::Actions::E2::buffer($self) // '';
    my $call   = $self->verb_call( 'start', $p->{id}, @tokens );
    my $text   = AAPP::Tests::plan_text( $p->{file} );
    my ($dir)  = split( / /, AAPP::Tests::text_value( $text, 'Worktree' ) // '' );
    my $after  = AAPP::T::Actions::E2::buffer($self);
    my %c      = (
        call          => $call,
        id            => $p->{id},
        n             => $p->{n},
        slug          => $p->{slug},
        text          => $text,
        same          => $text eq $before ? 1 : 0,
        head_same     => git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' ) eq $head ? 1 : 0,
        buffer        => $after,
        buffer_same   => ( $after // '' ) eq $buf ? 1 : 0,
        dir_exists    => -d $p->{path} ? 1 : 0,
        branch_exists => $self->run_cmd( 'git', 'rev-parse', '--verify', '-q', "refs/heads/$p->{branch}" )->{exit} == 0 ? 1 : 0,
    );
    if ( defined $dir && -d $dir ) {
        my $branch = git_out( $self, '-C', $dir, 'rev-parse', '--abbrev-ref', 'HEAD' );
        my $sha    = git_out( $self, '-C', $dir, 'rev-parse', '--short', 'HEAD' );
        @c{qw(dir wt_branch wt_head wt_status)} = ( $dir, $branch, $sha, git_out( $self, '-C', $dir, 'status', '--porcelain' ) );
        $c{wt_buffer} = AAPP::T::Actions::E2::buffer( $self, $dir );
        $c{upstream}  = $self->run_cmd( 'git', 'rev-parse', '--abbrev-ref', "$branch\@{upstream}" )->{exit} == 0 ? 1 : 0;
        $c{links}     = { map { ( $_ => readlink("$dir/$_") // '' ) } qw(.githooks .agents .plans .claude) };
    }
    return \%c;
}

# Worktree starts: the happy path, an existing branch or path, a dirty primary, tokens with the setting off.
AAPP::Tests::register_action(
    'A060',
    epoch => 'E3',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                my %c;
                my $dev = git_out( $self, 'rev-parse', '--short', 'develop' );
                my $pa  = wt_plan( $self, 'alpha' );
                $c{alpha} = { %{ start_wt( $self, $pa ) }, dev_sha => $dev, path => $pa->{path}, branch => $pa->{branch} };
                $c{alpha}{exclude} = AAPP::Tests::read_text( git_out( $self, 'rev-parse', '--path-format=absolute', '--git-common-dir' ) . '/info/exclude' );

                my $b = wt_plan( $self, 'beta' );
                $self->ok_cmd( 'git', 'branch', $b->{branch} );
                $c{existing_branch} = start_wt( $self, $b );
                $self->ok_cmd( 'git', 'branch', '-D', $b->{branch} );
                File::Path::make_path( $b->{path} );
                $c{existing_path} = start_wt( $self, $b );
                rmdir( $b->{path} );

                AAPP::Tests::write_text( 'scratch.txt', "scratch\n" );
                $c{dirty} = start_wt( $self, $b );
                unlink('scratch.txt');

                $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'off' );
                my $g = wt_plan( $self, 'gamma' );
                $c{tokens} = start_wt( $self, $g, 'worktree', '../custom-gamma', 'branch', 'feat/gamma' );
                $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'on' );
                $c{tokens}{custom} = -d '../custom-gamma' ? git_out( $self, '-C', '../custom-gamma', 'rev-parse', '--abbrev-ref', 'HEAD' ) : '';
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# on-start gates (a rename, then a refusal), a link that cannot be made and a failing start commit; the
# hook registry and develop are set back after.
AAPP::Tests::register_action(
    'A082',
    epoch => 'E3',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                my %c;
                my $hooks    = '.agents/skills/aapp-hooks';
                my $registry = -f "$hooks/registry.tsv" ? AAPP::Tests::read_text("$hooks/registry.tsv") : undef;
                my $register = sub {
                    my ($script) = @_;
                    my $line = AAPP::T::Actions::E0::verb_ok( $self, 'hooks', 'hash', $script, 'event', 'on-start', 'timeout', '10', 'mode', 'gate' )->{out};
                    AAPP::Tests::write_text( "$hooks/registry.tsv", join( '', map {"$_\n"} grep {/^on-start/} split( /\n/, $line ) ) );
                };
                AAPP::Tests::write_text( "$hooks/rename.sh", <<'EOF' );
#!/usr/bin/env bash
p="$(cat)"
wt="$(printf '%s' "$p" | sed -nE 's/.*"worktree": *"([^"]*)".*/\1/p')"
[ -n "$wt" ] || exit 0
br="$(git -C "$wt" rev-parse --abbrev-ref HEAD)"
git branch -m "$br" "team/$br" && git worktree move "$wt" "$wt-moved"
EOF
                chmod( 0755, "$hooks/rename.sh" );
                $register->("$hooks/rename.sh");
                my $d = wt_plan( $self, 'delta' );
                $c{rename} = { %{ start_wt( $self, $d ) }, moved => -d "$d->{path}-moved" ? 1 : 0, abs => Cwd::getcwd() . "/$d->{path}-moved" };

                AAPP::Tests::write_text( "$hooks/fail.sh", "#!/usr/bin/env bash\ncat >/dev/null; exit 1\n" );
                chmod( 0755, "$hooks/fail.sh" );
                $register->("$hooks/fail.sh");
                my $e = wt_plan( $self, 'epsilon' );
                AAPP::Tests::plan_change( $e->{file}, sub { return $_[0]->change_log_add( '2026-11-16', 'my uncommitted note' ); } );
                $c{dirty} = start_wt( $self, $e );
                # The note committed: the on-start refusal is what the next case tests.
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', "fixture: $e->{id} note", '--', $e->{file} =~ s{^\.plans/}{}r );
                $c{on_start} = start_wt( $self, $e );
                defined $registry ? AAPP::Tests::write_text( "$hooks/registry.tsv", $registry ) : unlink("$hooks/registry.tsv");
                unlink( "$hooks/fail.sh", "$hooks/rename.sh" );

                # develop (this checkout's branch) tracks .claude: the link cannot be made.
                File::Path::make_path('.claude');
                AAPP::Tests::write_text( '.claude/x', "x\n" );
                $self->ok_cmd( 'git', 'add', '-f', '.claude/x' );
                $self->ok_cmd( 'git', 'commit', '-qm', 'track .claude', '--no-verify', '--', '.claude/x' );
                $c{link} = start_wt( $self, $e );
                $self->ok_cmd( 'git', 'rm', '-q', '.claude/x' );
                $self->ok_cmd( 'git', 'commit', '-qm', 'untrack .claude', '--no-verify', '--', '.claude/x' );

                # The plans worktree's index locked: the start commit fails.
                my $lock = git_out( $self, '-C', '.plans', 'rev-parse', '--path-format=absolute', '--git-path', 'index.lock' );
                AAPP::Tests::write_text( $lock, '' );
                $c{commit} = start_wt( $self, $e );
                unlink($lock);
                $self->ok_cmd( 'git', '-C', '.plans', 'checkout', '-q', '--', '.' );
                AAPP::T::Actions::E0::restore_committed( $self, $e->{file} );
                $_->{slug_branch} = $e->{branch} for @c{qw(on_start link commit)};
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# aapp.planSession: detached, with placeholders; then a command that cannot launch. Then the base branch:
# a remote-only development branch, a default branch (main, made for the call), none at all.
AAPP::Tests::register_action(
    'A083',
    epoch => 'E3',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                my %c;
                my $go = "$self->{dir}/session-go";
                $self->ok_cmd( 'git', 'config', 'aapp.planSession',
                    "while [ ! -f $go ]; do sleep 0.1; done; printf \"%s|%s|%s\\n\" {id} \"\$AAPP_BRANCH\" \"\$AAPP_PLAN_FILE\" > $self->{dir}/session-{id}.out" );
                my $z   = wt_plan( $self, 'zeta' );
                my $out = "$self->{dir}/session-P$z->{n}.out";
                $c{session} = start_wt( $self, $z );
                my $early = -f $out ? 1 : 0;
                AAPP::Tests::write_text( $go, '' );
                for ( 1 .. 50 ) { last if -f $out; Time::HiRes::sleep(0.1); }
                $c{session}{early} = $early;
                $c{session}{line}  = -f $out ? AAPP::Tests::read_text($out) =~ s/\n\z//r : '';
                $c{session}{want}  = "P$z->{n}|$z->{branch}|.plans/current/P$z->{n}-$z->{slug}.md";
                $self->ok_cmd( 'git', 'config', 'aapp.planSession', 'no-such-session-tool-xyz {path}' );
                $c{no_session} = start_wt( $self, wt_plan( $self, 'eta' ) );
                $self->ok_cmd( 'git', 'config', '--unset', 'aapp.planSession' );

                $self->ok_cmd( 'git', 'fetch', '-q', 'origin' );
                $self->ok_cmd( 'git', 'config', 'aapp.devBranch', 'remote-only/dev' );
                my $ro = wt_plan( $self, 'remote' );
                $c{remote_only} = { %{ start_wt( $self, $ro ) }, remote_sha => git_out( $self, 'rev-parse', 'origin/remote-only/dev' ),
                    plan_sha => git_out( $self, 'rev-parse', $ro->{branch} ) };
                $self->ok_cmd( 'git', 'config', 'aapp.devBranch', 'nonexistent-dev' );
                $self->ok_cmd( 'git', 'branch', 'main', 'develop' );
                $c{default} = start_wt( $self, wt_plan( $self, 'default' ) );
                $self->ok_cmd( 'git', 'branch', '-D', 'main' );
                $c{no_base} = start_wt( $self, wt_plan( $self, 'none' ) );
                $self->ok_cmd( 'git', 'config', '--unset', 'aapp.devBranch' );
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

1;
