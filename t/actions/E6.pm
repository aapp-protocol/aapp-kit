package AAPP::T::Actions::E6;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd          ();
use Digest::SHA  ();
use File::Basename ();
use File::Path   ();
use POSIX        ();
use Time::HiRes  ();
use AAPP::Config    ();
use AAPP::Doc::Plan ();
use AAPP::Ledger::Archive ();
use AAPP::Ledger::Issues ();
use AAPP::Tests     ();

# Epoch E6: archival (done), on the action worker's one copy of the prepared repository.
# Inventory: .plans/pickup/salvage/done.md.

# Usage     : my $out = git_out($self, @args)
# Purpose   : A git command that must succeed, its output without the final newline.
# Returns   : The output.
sub git_out { my ( $self, @args ) = @_; return AAPP::T::Actions::E1::git_out( $self, @args ); }

# Usage     : my $r = single($self, sub { ... })
# Purpose   : Runs the code in the prepared repository with plan worktrees off, issue #42 (the Target Issue
#             of the plans below) in one of the ledgers: the first done archives it.
# Returns   : What the code returns.
sub single
{
    my ( $self, $code ) = @_;
    return AAPP::T::Actions::E1::in_repo(
        $self,
        sub {
            $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'off' );
            $self->ok_cmd( 'git', 'config', 'aapp.commitMode',    'microcommits' );
            add_issue( $self, 42, 'src/x.py', 'Fixture issue.', '' )
                if !grep { AAPP::Tests::read_text($_) =~ /^\| #42 \|/m } '.plans/ISSUES.md', '.plans/done/000-issues-archive.md';
            return $code->();
        }
    );
}

# Usage     : add_issue($self, 43, 'src/y.py', 'Linked elsewhere.', '[P-5](current/P5-x.md)')
# Purpose   : A Planned issue row written into the ledger by hand, committed.
# Returns   : 1
sub add_issue
{
    my ( $self, $n, $at, $text, $fix ) = @_;
    my $day     = POSIX::strftime( '%Y-%m-%d', localtime );
    my $planned = AAPP::Config::issue_status_render('planned');
    my $ledger  = AAPP::Tests::read_text('.plans/ISSUES.md');
    $ledger =~ s/(\n\| :---[^\n]*\n)/$1| #$n | `Low` | `CORE` | $day | `$at` | $text | $fix | $planned |  |\n/;
    AAPP::Tests::write_text( '.plans/ISSUES.md', $ledger );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "fixture issue #$n" );
    return 1;
}

# Usage     : my $p = started_plan($self, 'archive-me')
# Purpose   : A plan targeting src/<slug>.py, Target Issue #42, its Commits the checkout's HEAD, freeze-started.
# Returns   : { id, file, base (the file name) }.
sub started_plan
{
    my ( $self, $slug ) = @_;
    my $id   = AAPP::T::Actions::E0::draft( $self, $slug );
    my $file = AAPP::T::Actions::E0::plan_file($id);
    my $sha  = git_out( $self, 'rev-parse', '--short', 'HEAD' );
    AAPP::T::Actions::E0::prep_edit( $id, "$slug.py" );
    AAPP::Tests::plan_change( $file, \&AAPP::Tests::tick_tasks );
    set_fields( $file, 'Target Issue' => '#42', Commits => "`$sha`" );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "prepare $id" );
    AAPP::T::Actions::E0::verb_ok( $self, 'freeze-start', $id );
    return { id => $id, file => $file, base => $file =~ s{.*/}{}r };
}

# Usage     : my $sha = code_commit($self, 'src/rec.py' [, @git_options])
# Purpose   : A raw commit of one file in the checkout (no hooks before it), recorded as checked.
# Returns   : Its short SHA.
sub code_commit
{
    my ( $self, $path, @opt ) = @_;
    AAPP::T::Actions::E0::append( $path, "# $path " . Time::HiRes::time() ) if -f $path;
    AAPP::Tests::write_text( $path, "# $path\n" ) if !-f $path;
    $self->ok_cmd( 'git', 'add', $path );
    $self->ok_cmd( 'git', @opt, 'commit', '-qm', "code: $path", '--no-verify' );
    $self->perl_call( {}, 'AAPP::CommitRecord', 'add', git_out( $self, 'rev-parse', 'HEAD' ) );
    return git_out( $self, 'rev-parse', '--short', 'HEAD' );
}

# Usage     : record($self, $plan, $sha)
# Purpose   : Writes the plan's Commits field by hand and commits it ('none' when $sha is undef).
# Returns   : 1
sub record
{
    my ( $self, $p, $sha ) = @_;
    my $value = defined $sha ? "`$sha`" : 'none';
    set_fields( $p->{file}, Commits => $value );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "record $p->{id}" );
    return 1;
}

# Usage     : set_fields($file, 'Target Issue' => '#42', …)
# Purpose   : Sets a plan's header fields through AAPP::Doc::Plan (uncommitted).
# Returns   : The file.
sub set_fields { return AAPP::Tests::plan_set(@_); }

# Usage     : my $value = field_of($file, 'Commits')
# Purpose   : A plan file's header field, read through AAPP::Doc::Plan.
# Returns   : The value, or '' (also when the file is missing).
sub field_of { my ( $file, $name ) = @_; return AAPP::Tests::plan_value( $file, $name ) // ''; }

# Usage     : my $r = done_call($self, 'P-3', @tokens)
# Purpose   : A done of a plan whose work is finished: its §3 tasks ticked first (AAPP::Tests::tasks_ticked).
# Returns   : The call result.
sub done_call
{
    my ( $self, @args ) = @_;
    AAPP::Tests::tasks_ticked( $args[0] );
    return $self->verb_call( 'done', @args );
}

# Usage     : my $c = done_case($self, $plan, @args)
# Purpose   : Runs done on a plan, its tasks ticked first, and records where the plan is afterwards.
# Returns   : { call, id, archived (in done/), current (still in current/), done_text, text_before (the plan
#             before), same (current/ unchanged), scratch_before, scratch (whether the scratch file exists before / after) }.
sub done_case
{
    my ( $self, $p, @args ) = @_;
    AAPP::Tests::tasks_ticked( $p->{id} );
    my $before  = AAPP::Tests::plan_text( $p->{file} );
    my $scratch = AAPP::Tests::scratch_file( $p->{id} );
    my $had     = -f $scratch ? 1 : 0;
    my $call    = $self->verb_call( 'done', $p->{id}, @args );
    my $done    = ".plans/done/$p->{base}";
    return { call => $call, id => $p->{id}, archived => -f $done ? 1 : 0, current => -f $p->{file} ? 1 : 0, done_text => AAPP::Tests::plan_text($done),
        text_before => $before, same => -f $p->{file} && AAPP::Tests::plan_text( $p->{file} ) eq $before ? 1 : 0, scratch_before => $had, scratch => -f $scratch ? 1 : 0 };
}

# Usage     : scratch_put($plan)
# Purpose   : Writes notes into the plan's scratch file, as an agent would.
# Returns   : 1
sub scratch_put
{
    my ($p) = @_;
    my $f = AAPP::Tests::scratch_file( $p->{id} );
    File::Path::make_path( File::Basename::dirname($f) );
    AAPP::Tests::write_text( $f, "## Handoff State\nnotes\n" );
    return 1;
}

# Usage     : my $file = rfc_put('P-12', 'slug') or rfc_put('topic')
# Purpose   : Writes a review RFC file in REVIEW_RFC_DIR for done/abort cleanup checks.
# Returns   : Relative path to the created RFC file.
sub rfc_put
{
    my ( $id_or_slug, $slug ) = @_;
    my $dir = '.plans/' . AAPP::Constants::REVIEW_RFC_DIR;
    File::Path::make_path($dir);
    my $name = $id_or_slug =~ /^(?:[Pp]-)?([0-9]+)$/ ? "p$1-$slug-rfc.md" : "$id_or_slug-rfc.md";
    AAPP::Tests::write_text( "$dir/$name", "# RFC\n" );
    return "$dir/$name";
}

# Refusals: an unknown plan, one not started, no commits, a commit amended away, a detached commit (then
# on a branch), a pre-done veto, a failing archive commit (then a retry).
AAPP::Tests::register_action(
    'A100',
    epoch => 'E6',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return single(
            $self,
            sub {
                my %c;
                my $count = sub { scalar( () = glob('.plans/done/P*.md') ) };
                my $n0    = $count->();
                $c{unknown} = { call => done_call( $self, 'P-999' ) };
                $c{unknown}{moved} = $count->() - $n0;

                my $draft = AAPP::T::Actions::E0::draft( $self, 'not-started' );
                my $df    = AAPP::T::Actions::E0::plan_file($draft);
                $c{not_started} = done_case( $self, { id => $draft, file => $df, base => $df =~ s{.*/}{}r } );

                my $empty = started_plan( $self, 'empty-commits' );
                record( $self, $empty, undef );
                $c{empty} = done_case( $self, $empty );
                AAPP::T::Actions::E0::verb_ok( $self, 'active', 'clear' );

                my $unreach = started_plan( $self, 'unreach' );
                my $gone    = code_commit( $self, 'src/unreach.py' );
                record( $self, $unreach, $gone );
                AAPP::T::Actions::E0::append( 'src/unreach.py', '# amend away' );
                $self->ok_cmd( 'git', 'add', 'src/unreach.py' );
                $self->ok_cmd( 'git', '-c', 'core.hooksPath=/dev/null', 'commit', '--amend', '-qm', 'amended commit' );
                $c{unreachable} = { %{ done_case( $self, $unreach ) }, sha => $gone };
                AAPP::T::Actions::E0::verb_ok( $self, 'active', 'clear' );

                my $det = started_plan( $self, 'det' );
                $self->ok_cmd( 'git', 'checkout', '-q', '--detach', 'HEAD' );
                my $dsha = code_commit( $self, 'src/det.py' );
                record( $self, $det, $dsha );
                $c{detached} = { %{ done_case( $self, $det ) }, sha => $dsha };
                $self->ok_cmd( 'git', 'branch', 'feat/contained-det' );
                $c{contained} = done_case( $self, $det );
                $self->ok_cmd( 'git', 'checkout', '-q', 'develop' );

                my $veto = started_plan( $self, 'veto' );
                record( $self, $veto, code_commit( $self, 'src/veto.py' ) );
                my $registry = '.agents/skills/aapp-hooks/registry.tsv';
                my $kept     = -f $registry ? AAPP::Tests::read_text($registry) : '';
                File::Path::make_path( '.agents/hooks', '.agents/skills/aapp-hooks' );
                AAPP::Tests::write_text( '.agents/hooks/veto_hook.sh', "#!/bin/sh\necho \"vetoing done for \$1\" >&2\nexit 1\n" );
                chmod( 0755, '.agents/hooks/veto_hook.sh' );
                my $hash = Digest::SHA::sha256_hex( AAPP::Tests::read_text('.agents/hooks/veto_hook.sh') );
                AAPP::Tests::write_text( $registry, $kept . "pre-done\t.agents/hooks/veto_hook.sh\tsha256:$hash\t10\tgate\n" );
                $c{veto} = done_case( $self, $veto );
                AAPP::Tests::write_text( $registry, $kept );
                unlink('.agents/hooks/veto_hook.sh');
                AAPP::T::Actions::E0::verb_ok( $self, 'active', 'clear' );

                # A plan with an uncommitted hand edit: refused before any change; the edit dropped after.
                my $dirty = started_plan( $self, 'dirty-plan' );
                record( $self, $dirty, code_commit( $self, 'src/dirty.py' ) );
                AAPP::Tests::plan_hand_edit( $dirty->{file}, AAPP::Tests::plan_text( $dirty->{file} ) . "* **2026-11-23:** a note by hand.\n" );
                $c{dirty} = done_case( $self, $dirty );
                $self->ok_cmd( 'git', '-C', '.plans', 'checkout', '-q', '--', $dirty->{file} =~ s{^\.plans/}{}r );
                AAPP::T::Actions::E0::verb_ok( $self, 'active', 'clear' );

                my $rf    = started_plan( $self, 'restore-me' );
                my %was   = map { ( $_ => AAPP::Tests::read_text($_) ) } ( $rf->{file}, '.plans/done/000-archive-ledger.md', '.plans/ISSUES.md' );
                my $st0   = git_out( $self, '-C', '.plans', 'status', '--porcelain' );
                my $lock  = git_out( $self, '-C', '.plans', 'rev-parse', '--path-format=absolute', '--git-path', 'index.lock' );
                AAPP::Tests::write_text( $lock, '' );
                $c{locked} = done_case( $self, $rf );
                unlink($lock);
                $c{locked}{restored} = ( !grep { !-f $_ || AAPP::Tests::read_text($_) ne $was{$_} } keys %was ) ? 1 : 0;
                $c{locked}{status_same} = git_out( $self, '-C', '.plans', 'status', '--porcelain' ) eq $st0 ? 1 : 0;
                $c{retry} = { %{ done_case( $self, $rf ) }, subject => AAPP::T::Actions::E1::plans_head($self)->{subject} };
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# The happy path: a plan with Target Issue #42, linked from issue #43, archived.
AAPP::Tests::register_action(
    'A101',
    epoch => 'E6',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return single(
            $self,
            sub {
                my $p = started_plan( $self, 'archive-me' );
                add_issue( $self, 43, 'src/y.py', 'Linked elsewhere.', "[$p->{id}](current/$p->{base})" );
                scratch_put($p);
                my $p_rfc     = rfc_put( $p->{id}, 'archive-me' );
                my $other_rfc = rfc_put( 'P-999',  'other' );
                my $topic_rfc = rfc_put('done-topic');
                my $rfc_had   = -f $p_rfc ? 1 : 0;
                my $c = done_case( $self, $p );
                my ($row) = grep { index( $_, "`$p->{id}`" ) >= 0 } split( /\n/, AAPP::Tests::read_text('.plans/done/000-archive-ledger.md') );
                my $plan  = AAPP::Ledger::Archive::find_by_id( '.plans/done/000-archive-ledger.md', $p->{id} ) // {};
                my ($i43) = grep {/^\| #43 \|/} split( /\n/, AAPP::Tests::read_text('.plans/ISSUES.md') );
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(
                    done => { %{$c}, %{ AAPP::T::Actions::E1::plans_head($self) }, base => $p->{base}, row => $row // '', row_issue => $plan->{target_issue} // '', row_summary => $plan->{summary} // '', issue_row => $i43 // '', buffer => AAPP::T::Actions::E2::buffer($self),
                        rfc_before => $rfc_had, rfc => -f $p_rfc ? 1 : 0, other_rfc => -f $other_rfc ? 1 : 0, topic_rfc => -f $topic_rfc ? 1 : 0 } );
                return { results => $r, facts => $f };
            }
        );
    }
);

# Seeded P-28 next to P-280 (#88): started, a recorded commit, an unrelated later commit, a file staged in
# the plans worktree (unstaged after), then done.
AAPP::Tests::register_action(
    'A102',
    epoch => 'E6',
    pools => ['D'],
    code  => sub {
        my ($self) = @_;
        return single(
            $self,
            sub {
                AAPP::T::Actions::E0::verb_ok( $self, 'start', 'P-28' );
                my $file = AAPP::T::Actions::E0::plan_file('P-28');
                my $p    = { id => 'P-28', file => $file, base => $file =~ s{.*/}{}r };
                my $sha  = code_commit( $self, 'src/d06.py' );
                record( $self, $p, $sha );
                code_commit( $self, 'src/other.py' );
                AAPP::Tests::write_text( '.plans/staged_outside.txt', "staged outside\n" );
                $self->ok_cmd( 'git', '-C', '.plans', 'add', 'staged_outside.txt' );
                my $c = done_case( $self, $p );
                $c->{staged} = git_out( $self, '-C', '.plans', 'diff', '--cached', '--name-only' );
                $self->ok_cmd( 'git', '-C', '.plans', 'rm', '-q', '--cached', 'staged_outside.txt' );
                unlink('.plans/staged_outside.txt');
                $c->{sha} = $sha;
                ($c->{row}) = grep { index( $_, '`P-28`' ) >= 0 } split( /\n/, AAPP::Tests::read_text('.plans/done/000-archive-ledger.md') );
                $c->{long_current} = scalar( () = glob('.plans/current/P280-*.md') );
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases( done => $c );
                return { results => $r, facts => $f };
            }
        );
    }
);

# The protocol block at done (P-152): a started plan holding two marker pairs, then one holding none;
# both refused, then set back and archived.
AAPP::Tests::register_action(
    'A114',
    epoch => 'E6',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return single(
            $self,
            sub {
                my %c;
                my $p = started_plan( $self, 'two-blocks' );
                my $t = AAPP::Tests::plan_text( $p->{file} );
                AAPP::Tests::plan_hand_edit( $p->{file}, $t =~ s/^(<!-- AAPP-PROTOCOL:END -->\n)/$1<!-- AAPP-PROTOCOL:START v0.0.1 -->\n> Copied.\n<!-- AAPP-PROTOCOL:END -->\n/mr );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "two blocks in $p->{id}" );
                $c{broken} = done_case( $self, $p );
                AAPP::Tests::plan_hand_edit( $p->{file}, $t =~ s/^<!-- AAPP-PROTOCOL:(?:START[^\n]*|END -->)\n//mgr );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "no markers in $p->{id}" );
                $c{bare} = done_case( $self, $p );
                AAPP::Tests::plan_hand_edit( $p->{file}, $t );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "markers back in $p->{id}" );
                AAPP::T::Actions::E0::verb_ok( $self, 'done', $p->{id} );
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# A recorded commit whose branch was merged and deleted.
AAPP::Tests::register_action(
    'A105',
    epoch => 'E6',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return single(
            $self,
            sub {
                my $p = started_plan( $self, 'temp' );
                $self->ok_cmd( 'git', 'checkout', '-qb', 'feat/temp-branch' );
                my $sha = code_commit( $self, 'src/temp.py' );
                record( $self, $p, $sha );
                $self->ok_cmd( 'git', 'checkout', '-q', 'develop' );
                $self->ok_cmd( 'git', '-c', 'core.hooksPath=/dev/null', 'merge', '-q', '--no-ff', 'feat/temp-branch', '-m', 'merge temp' );
                $self->ok_cmd( 'git', 'branch', '-D', 'feat/temp-branch' );
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases( deleted => done_case( $self, $p ) );
                return { results => $r, facts => $f };
            }
        );
    }
);

# Plans with their own worktree (P-54, P-60, #119), integrate manual: a dirty worktree, done from the
# primary, done from the worktree, a TDD plan through its done gates, the pre-done payload; then a
# plan in the single checkout. The hook registry is set back after.
AAPP::Tests::register_action(
    'A107',
    epoch => 'E6',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return AAPP::T::Actions::E1::in_repo(
            $self,
            sub {
                $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'on' );
                $self->ok_cmd( 'git', 'config', 'aapp.commitMode',    'microcommits' );
                $self->ok_cmd( 'git', 'config', 'aapp.integrate',     'manual' );
                my $root = Cwd::getcwd();
                my $in_wt = sub { my ( $p, $code ) = @_; return $self->in_dir( $p->{wt}, $code ); };
                my $commit = sub {
                    my ( $p, @paths ) = @_;
                    $in_wt->( $p, sub {
                        foreach my $path (@paths) {
                            File::Path::make_path( $path =~ s{/[^/]*\z}{}r );
                            AAPP::Tests::write_text( $path, "v=1\n" );
                        }
                        $self->ok_cmd( 'git', 'add', @paths );
                        AAPP::T::Actions::E0::verb_ok( $self, 'commit', "feat: @paths" );
                    } );
                };
                my $wt_started = sub {
                    my ($slug) = @_;
                    my $id   = AAPP::T::Actions::E0::draft( $self, $slug );
                    AAPP::T::Actions::E0::prep( $self, $id, "$slug.sh" );
                    AAPP::T::Actions::E0::verb_ok( $self, 'freeze-start', $id );
                    my $file = AAPP::T::Actions::E0::plan_file($id);
                    my $p    = { id => $id, n => AAPP::T::Actions::E1::num($id), file => $file, base => $file =~ s{.*/}{}r, wt => '.workspace/P' . AAPP::T::Actions::E1::num($id) };
                    $commit->( $p, "src/$slug.sh" );
                    return $p;
                };
                # A TDD plan on src/<slug>.sh with one required test in tests/<slug>_test.sh, freeze-started.
                my $tdd_plan = sub {
                    my ($slug) = @_;
                    my $id = AAPP::T::Actions::E0::draft( $self, $slug );
                    AAPP::T::Actions::E0::verb_ok( $self, 'tdd', $id );
                    my $file = AAPP::T::Actions::E0::plan_file($id);
                    AAPP::Tests::plan_change(
                        $file,
                        sub {
                            my ($doc) = @_;
                            AAPP::T::Actions::E0::targets_to( $doc, ["src/$slug.sh"], undef, "tests/${slug}_test.sh" );
                            AAPP::T::Actions::E0::tick_questions($doc);
                            $doc->sub_append( 'Implementation Steps', 'Required Tests', AAPP::Doc::Targets::target_render( { path => "tests/${slug}_test.sh::test_$slug", why => "asserts $slug" } ) );
                            return $doc->sub_append( 'Blast Radius', 'Required Test Files', AAPP::Doc::Targets::target_render( { path => "tests/${slug}_test.sh" } ) );
                        }
                    );
                    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "prepare $id" );
                    AAPP::T::Actions::E0::verb_ok( $self, 'freeze-start', $id );
                    my $n = AAPP::T::Actions::E1::num($id);
                    return { id => $id, n => $n, slug => $slug, file => $file, base => $file =~ s{.*/}{}r, wt => -d ".workspace/P$n" ? ".workspace/P$n" : '.' };
                };
                my $tick = sub {
                    my ($p) = @_;
                    my %e = ( path => "tests/$p->{slug}_test.sh::test_$p->{slug}", why => "asserts $p->{slug}" );
                    AAPP::Tests::plan_change( $p->{file}, sub { return $_[0]->replace_line( AAPP::Doc::Targets::target_render( \%e ), AAPP::Doc::Targets::target_render( { %e, done => 1 } ) ); } );
                    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "tick $p->{id}" );
                };
                my %c;

                my $pa = $wt_started->('dwa');
                AAPP::Tests::write_text( "$pa->{wt}/src/dwa.sh", "v=2\n" );
                $c{dirty} = done_case( $self, $pa, 'no-integrate' );
                $in_wt->( $pa, sub { $self->ok_cmd( 'git', 'checkout', '-q', '--', 'src/dwa.sh' ) } );
                $c{primary} = done_case( $self, $pa, 'no-integrate' );
                $c{primary}{n}         = $pa->{n};
                $c{primary}{wt_kept}   = -d $pa->{wt} ? 1 : 0;
                $c{primary}{wt_buffer} = AAPP::T::Actions::E2::buffer( $self, $pa->{wt} ) // '';

                my $pb = $wt_started->('dwb');
                $c{inside} = $in_wt->( $pb, sub { done_case( $self, { %{$pb}, file => "$root/$pb->{file}" }, 'no-integrate' ) } );
                $c{inside}{archived} = -f ".plans/done/$pb->{base}" ? 1 : 0;

                # A TDD plan whose test file is committed in its worktree only (#119).
                my $pt = $tdd_plan->('dwt');
                $commit->( $pt, 'src/dwt.sh', 'tests/dwt_test.sh' );
                $tick->($pt);
                $c{wt_tdd} = done_case( $self, $pt, 'no-integrate' );
                $c{wt_tdd}{in_primary} = -f 'tests/dwt_test.sh' ? 1 : 0;

                # The pre-done payload and the test gate's directory.
                my $registry = '.agents/skills/aapp-hooks/registry.tsv';
                my $kept     = -f $registry ? AAPP::Tests::read_text($registry) : '';
                my $dir      = $self->{dir};
                File::Path::make_path('.agents/hooks');
                AAPP::Tests::write_text( '.agents/hooks/rec.sh', "#!/usr/bin/env bash\ngrep -oE '\"worktree\": \"[^\"]*\"' > \"$dir/payload\"\n" );
                AAPP::Tests::write_text( '.agents/hooks/test-gate.sh',
                    AAPP::Tests::read_text("$self->{kit}/examples/hooks/test-gate.sh.sample") =~ s/^TEST_CMD=.*$/TEST_CMD='pwd > $dir\/cwd'/mr );
                chmod( 0755, '.agents/hooks/rec.sh', '.agents/hooks/test-gate.sh' );
                my $lines = join( '', map { AAPP::T::Actions::E0::verb_ok( $self, 'hooks', 'hash', ".agents/hooks/$_", 'event', 'pre-done', 'timeout', '20', 'mode', 'gate' )->{out} } qw(rec.sh test-gate.sh) );
                AAPP::Tests::write_text( $registry, $kept . join( '', map {"$_\n"} grep {/^pre-done/} split( /\n/, $lines ) ) );
                my $pc = $wt_started->('dwc');
                $c{payload} = done_case( $self, $pc, 'no-integrate' );
                $c{payload}{payload} = -f "$dir/payload" ? AAPP::Tests::read_text("$dir/payload") =~ s/\n\z//r : '';
                $c{payload}{cwd}     = -f "$dir/cwd"     ? AAPP::Tests::read_text("$dir/cwd") =~ s/\n\z//r     : '';
                $c{payload}{wt_abs}  = "$root/$pc->{wt}";
                unlink( "$dir/payload", "$dir/cwd" );

                $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'off' );
                my $did = AAPP::T::Actions::E0::draft( $self, 'dwd' );
                AAPP::T::Actions::E0::prep( $self, $did, 'dwd.sh' );
                AAPP::T::Actions::E0::verb_ok( $self, 'freeze-start', $did );
                my $df = AAPP::T::Actions::E0::plan_file($did);
                $commit->( { wt => '.' }, 'src/dwd.sh' );
                $c{single} = done_case( $self, { id => $did, file => $df, base => $df =~ s{.*/}{}r } );
                $c{single}{payload} = -f "$dir/payload" ? AAPP::Tests::read_text("$dir/payload") =~ s/\n\z//r : '';
                $c{single}{cwd}     = -f "$dir/cwd"     ? AAPP::Tests::read_text("$dir/cwd") =~ s/\n\z//r     : '';
                $c{single}{root}    = $root;
                AAPP::Tests::write_text( $registry, $kept );
                unlink( '.agents/hooks/rec.sh', '.agents/hooks/test-gate.sh' );

                # The TDD done gates in the single checkout: unticked, the test file missing, untracked, then
                # committed. The pre-commit hook wants the file on disk: it exists, untracked, for the first commit.
                my $ps = $tdd_plan->('dws');
                File::Path::make_path('tests');
                AAPP::Tests::write_text( 'tests/dws_test.sh', "# t\n" );
                $commit->( $ps, 'src/dws.sh' );
                $c{unticked} = done_case( $self, $ps, 'no-integrate' );
                $tick->($ps);
                unlink('tests/dws_test.sh');
                $c{missing} = done_case( $self, $ps );
                AAPP::Tests::write_text( 'tests/dws_test.sh', "# t\n" );
                $c{untracked} = done_case( $self, $ps );
                $self->ok_cmd( 'git', 'add', 'tests/dws_test.sh' );
                AAPP::T::Actions::E0::verb_ok( $self, 'commit', 'test: dws' );
                $c{tdd} = done_case( $self, $ps );
                ( $c{tdd}{row} ) = grep { index( $_, "`$ps->{id}`" ) >= 0 } split( /\n/, AAPP::Tests::read_text('.plans/done/000-archive-ledger.md') );
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# Integration (P-84): plans in their worktrees, landed by squash, ff or manual. Helpers below; the
# actions set aapp.integrate and the attribution mode they need.

# Usage     : my $n = mk_issue($self, 'beta')
# Purpose   : Logs an issue on src/<name>.sh.
# Returns   : Its number; dies when none is logged.
sub mk_issue
{
    my ( $self, $name ) = @_;
    my $r = AAPP::T::Actions::E0::verb_ok( $self, 'issue', 'log', 'Low', 'CORE', 'file', "src/$name.sh", "Defect in $name shows." );
    my ($n) = AAPP::Tests::output_text($r) =~ /#([0-9]+) logged/ or die AAPP::Tests::where() . ": no issue logged for $name\n";
    return $n;
}

# Usage     : my $p = mk_plan($self, 'alpha' [, 'issue', $n])
# Purpose   : Drafts a plan on src/<name>.sh and src/<name>_b.sh and freeze-starts it.
# Returns   : { id, file, wt, branch }.
sub mk_plan
{
    my ( $self, $name, @args ) = @_;
    my $id   = AAPP::T::Actions::E0::draft( $self, $name, @args );
    my $file = AAPP::T::Actions::E0::plan_file($id);
    AAPP::Tests::plan_change( $file, sub { AAPP::T::Actions::E0::targets_to( $_[0], ["src/$name.sh"], undef, "src/${name}_b.sh" ); return AAPP::T::Actions::E0::tick_questions( $_[0] ); } );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "prep $id" );
    my $start = AAPP::T::Actions::E0::verb_ok( $self, 'freeze-start', $id );
    my $n     = AAPP::T::Actions::E1::num($id);
    return { id => $id, file => $file, wt => ".workspace/P$n", branch => pbranch( $self, $id ), start => $start };
}

# Usage     : work($self, $plan, 'alpha', 2 [, @tokens])
# Purpose   : One aapp commit of src/<name>.sh in the plan's worktree.
# Returns   : 1
sub work
{
    my ( $self, $p, $name, $v, @tokens ) = @_;
    $self->in_dir(
        $p->{wt},
        sub {
            File::Path::make_path('src');
            AAPP::Tests::write_text( "src/$name.sh", "v=$v\n" );
            $self->ok_cmd( 'git', 'add', "src/$name.sh" );
            AAPP::T::Actions::E0::verb_ok( $self, 'commit', @tokens, "feat: $name $v" );
        }
    );
    return 1;
}

# Usage     : my $branch = pbranch($self, 'P-5')
# Purpose   : The plan's branch plan/P<n>-*.
# Returns   : Its name, or ''.
sub pbranch
{
    my ( $self, $id ) = @_;
    return ( split( /\n/, git_out( $self, 'branch', '--list', 'plan/P' . AAPP::T::Actions::E1::num($id) . '-*', '--format=%(refname:short)' ) ) )[0] // '';
}

# Usage     : my $sha = ledger_sha($id)
# Purpose   : The commit the plan's archive ledger line names.
# Returns   : The short SHA, or ''.
sub ledger_sha
{
    my ($id) = @_;
    my $plan = AAPP::Ledger::Archive::find_by_id( '.plans/done/000-archive-ledger.md', $id );
    return defined $plan ? $plan->{commit} : '';
}

# Usage     : my $sha = row_sha($n)
# Purpose   : The commit the issue's archive row names.
# Returns   : The short SHA, or ''.
sub row_sha
{
    my ($n) = @_;
    my $issue = AAPP::Ledger::Issues::find( '.plans/done/000-issues-archive.md', $n );
    return defined $issue ? $issue->{commit} : '';
}

# Usage     : my $value = plan_commits($id)
# Purpose   : The plan's Commits field, wherever the plan is (current/ or done/).
# Returns   : The value, or ''.
sub plan_commits
{
    my ($id) = @_;
    my $n = AAPP::T::Actions::E1::num($id);
    my ($file) = ( glob(".plans/current/P$n-*.md"), glob(".plans/done/P$n-*.md") );
    return field_of( $file, 'Commits' );
}

# Usage     : my $r = integrating($self, 'squash', sub { ... })
# Purpose   : Runs the code in the prepared repository with plan worktrees on, microcommits, no wait for
#             fixes, offline off, the given integrate mode.
# Returns   : What the code returns.
sub integrating
{
    my ( $self, $mode, $code ) = @_;
    return AAPP::T::Actions::E1::in_repo(
        $self,
        sub {
            local @ENV{qw(AAPP_AGENT_NAME AAPP_AGENT_VENDOR AAPP_AGENT_MODEL)};
            delete @ENV{qw(AAPP_AGENT_NAME AAPP_AGENT_VENDOR AAPP_AGENT_MODEL)};
            $self->ok_cmd( 'git', 'config', $_->[0], $_->[1] )
                for [ 'aapp.planWorktrees', 'on' ], [ 'aapp.commitMode', 'microcommits' ], [ 'aapp.issueFixWait', '0' ], [ 'aapp.offlineEnabled', 'false' ],
                [ 'aapp.pluginTimeout', '2' ], [ 'aapp.integrate', $mode ], [ 'aapp.aiAttribution', 'lax' ];
            return $code->();
        }
    );
}

# Squash: the recorded commit on the parent; an issue's row, the provider and a waiting plan.
AAPP::Tests::register_action(
    'A108',
    epoch => 'E6',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return integrating(
            $self, 'squash',
            sub {
                my %c;
                my $pa = mk_plan( $self, 'alpha' );
                work( $self, $pa, 'alpha', 1 );
                work( $self, $pa, 'alpha', 2 );
                my $dev0 = git_out( $self, 'rev-parse', 'develop' );
                $c{alpha} = { call => done_call( $self, $pa->{id} ), id => $pa->{id}, branch => $pa->{branch} };
                $c{alpha}{tip}       = git_out( $self, 'rev-parse', '--short', 'develop' );
                $c{alpha}{ledger}    = ledger_sha( $pa->{id} );
                $c{alpha}{commits}   = plan_commits( $pa->{id} );
                $c{alpha}{count}     = git_out( $self, 'rev-list', '--count', "$dev0..develop" );
                $c{alpha}{msg}       = git_out( $self, 'log', '-1', '--format=%B', 'develop' );
                $c{alpha}{branch_gone} = $self->run_cmd( 'git', 'rev-parse', '--verify', '-q', "refs/heads/$pa->{branch}" )->{exit} != 0 ? 1 : 0;
                $c{alpha}{wt_gone}   = -d $pa->{wt} ? 0 : 1;
                $c{alpha}{content}   = git_out( $self, 'show', 'develop:src/alpha.sh' );
                $c{alpha}{head}      = git_out( $self, 'rev-parse', '--abbrev-ref', 'HEAD' );

                my $n1 = mk_issue( $self, 'beta' );
                my $w  = mk_plan( $self, 'waiter' );
                work( $self, $w, 'waiter', 1 );
                AAPP::T::Actions::E0::verb_ok( $self, 'plan', 'block', $w->{id}, $n1 );
                my $blocked0 = field_of( $w->{file}, 'Blocked On' ) ne '' ? 1 : 0;
                my $pdir = '.agents/skills/aapp-issue-tracker';
                my $log  = "$self->{dir}/tracker.log";
                File::Path::make_path($pdir);
                AAPP::Tests::write_text( "$pdir/run", "#!/bin/sh\ntr -d '\\n' >> \"$log\"; echo >> \"$log\"\necho '{\"status\": \"declined\"}'\n" );
                chmod( 0755, "$pdir/run" );
                AAPP::Tests::write_text( $log, '' );
                my $b = mk_plan( $self, 'beta', 'issue', $n1 );
                work( $self, $b, 'beta', 1 );
                work( $self, $b, 'beta', 2 );
                $c{beta} = { call => done_call( $self, $b->{id} ), id => $b->{id} };
                File::Path::remove_tree($pdir);
                my $tip = git_out( $self, 'rev-parse', '--short', 'develop' );
                $c{beta}{tip}         = $tip;
                $c{beta}{row}         = row_sha($n1);
                $c{beta}{row_on_dev}  = $c{beta}{row} ne '' && $self->run_cmd( 'git', 'merge-base', '--is-ancestor', $c{beta}{row}, 'develop' )->{exit} == 0 ? 1 : 0;
                ( $c{beta}{sent} )    = reverse grep { index( $_, '"event": "issue.close"' ) >= 0 } split( /\n/, AAPP::Tests::read_text($log) );
                $c{beta}{blocked0}    = $blocked0;
                $c{beta}{waiter_text} = AAPP::Tests::plan_text( $w->{file} );
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# Squash attribution: the plan's last commit's trailers, or none; notes; a squash commit that cannot be made.
AAPP::Tests::register_action(
    'A109',
    epoch => 'E6',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return integrating(
            $self, 'squash',
            sub {
                my %c;
                my $runner = sub { my ($id) = @_; local @ENV{qw(AAPP_AGENT_NAME AAPP_AGENT_VENDOR AAPP_AGENT_MODEL)} = qw(Runner Other zero); return done_call( $self, $id ); };
                my $g = mk_plan( $self, 'gamma' );
                work( $self, $g, 'gamma', 1, 'agent', 'First Bot', 'vendor', 'Acme', 'model', 'one' );
                work( $self, $g, 'gamma', 2, 'agent', 'Last Bot',  'vendor', 'Acme', 'model', 'two' );
                $c{gamma} = { call => $runner->( $g->{id} ), id => $g->{id}, msg => git_out( $self, 'log', '-1', '--format=%B', 'develop' ) };
                my $d = mk_plan( $self, 'delta' );
                work( $self, $d, 'delta', 1, 'agent', 'First Bot', 'vendor', 'Acme', 'model', 'one' );
                work( $self, $d, 'delta', 2 );
                $c{delta} = { call => $runner->( $d->{id} ), id => $d->{id}, msg => git_out( $self, 'log', '-1', '--format=%B', 'develop' ) };

                $self->ok_cmd( 'git', 'config', 'aapp.aiAttribution', 'notes' );
                my $o = mk_plan( $self, 'omicron' );
                work( $self, $o, 'omicron', 1, 'agent', 'First Bot', 'vendor', 'Acme', 'model', 'one', 'note', 'first audit' );
                work( $self, $o, 'omicron', 2, 'agent', 'Last Bot',  'vendor', 'Acme', 'model', 'two', 'note', 'second audit' );
                $c{omicron} = { call => done_call( $self, $o->{id} ), id => $o->{id}, msg => git_out( $self, 'log', '-1', '--format=%B', 'develop' ) };
                $c{omicron}{ai}      = $self->run_cmd( 'git', 'notes', '--ref=refs/notes/ai',      'show', 'develop' )->{out};
                $c{omicron}{commits} = $self->run_cmd( 'git', 'notes', '--ref=refs/notes/commits', 'show', 'develop' )->{out};
                $self->ok_cmd( 'git', 'config', 'aapp.aiAttribution', 'lax' );

                my $e = mk_plan( $self, 'epsilon' );
                work( $self, $e, 'epsilon', 1 );
                work( $self, $e, 'epsilon', 2 );
                AAPP::Tests::tasks_ticked( $e->{id} );
                my %was = ( tip => git_out( $self, 'rev-parse', $e->{branch} ), dev => git_out( $self, 'rev-parse', 'develop' ), plans => git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' ) );
                $self->ok_cmd( 'git', 'config', 'commit.gpgsign', 'true' );
                $self->ok_cmd( 'git', 'config', 'gpg.program',    'false' );
                $c{failed} = { call => $self->verb_call( 'done', $e->{id} ), id => $e->{id} };
                $self->ok_cmd( 'git', 'config', '--unset', 'commit.gpgsign' );
                $self->ok_cmd( 'git', 'config', '--unset', 'gpg.program' );
                $c{failed}{tip_same}   = git_out( $self, 'rev-parse', $e->{branch} ) eq $was{tip}            ? 1 : 0;
                $c{failed}{dev_same}   = git_out( $self, 'rev-parse', 'develop' ) eq $was{dev}               ? 1 : 0;
                $c{failed}{plans_same} = git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' ) eq $was{plans} ? 1 : 0;
                $c{failed}{current}    = -f $e->{file} ? 1 : 0;
                $c{failed}{wt_status}  = git_out( $self, '-C', $e->{wt}, 'status', '--porcelain' );
                AAPP::T::Actions::E0::verb_ok( $self, 'done', $e->{id} );
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# ff: a plan with every commit kept; a plan made for an issue, squashed; a Target Issue set by hand.
AAPP::Tests::register_action(
    'A110',
    epoch => 'E6',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return integrating(
            $self, 'ff',
            sub {
                my %c;
                my $z = mk_plan( $self, 'zeta' );
                work( $self, $z, 'zeta', 1 );
                work( $self, $z, 'zeta', 2 );
                my ( $f1, $f2 ) = ( git_out( $self, 'rev-parse', "$z->{branch}~1" ), git_out( $self, 'rev-parse', $z->{branch} ) );
                my $dev0 = git_out( $self, 'rev-parse', 'develop' );
                $c{zeta} = { call => done_call( $self, $z->{id} ), id => $z->{id} };
                $c{zeta}{f1_on_dev} = $self->run_cmd( 'git', 'merge-base', '--is-ancestor', $f1, 'develop' )->{exit} == 0 ? 1 : 0;
                $c{zeta}{dev_is_f2} = git_out( $self, 'rev-parse', 'develop' ) eq $f2 ? 1 : 0;
                $c{zeta}{count}     = git_out( $self, 'rev-list', '--count', "$dev0..develop" );
                $c{zeta}{ledger}    = ledger_sha( $z->{id} );
                $c{zeta}{f2}        = git_out( $self, 'rev-parse', '--short', $f2 );

                my $n2 = mk_issue( $self, 'eta' );
                my $g  = mk_plan( $self, 'eta', 'issue', $n2 );
                work( $self, $g, 'eta', 1 );
                work( $self, $g, 'eta', 2 );
                $dev0 = git_out( $self, 'rev-parse', 'develop' );
                $c{eta} = { call => done_call( $self, $g->{id} ), id => $g->{id} };
                @{ $c{eta} }{qw(count tip row ledger msg)} = ( git_out( $self, 'rev-list', '--count', "$dev0..develop" ), git_out( $self, 'rev-parse', '--short', 'develop' ),
                    row_sha($n2), ledger_sha( $g->{id} ), git_out( $self, 'log', '-1', '--format=%B', 'develop' ) );

                my $n3 = mk_issue( $self, 'theta' );
                my $h  = mk_plan( $self, 'theta' );
                set_fields( $h->{file}, 'Target Issue' => "#$n3" );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'target by hand' );
                work( $self, $h, 'theta', 1 );
                work( $self, $h, 'theta', 2 );
                my $h2 = git_out( $self, 'rev-parse', $h->{branch} );
                $dev0 = git_out( $self, 'rev-parse', 'develop' );
                $c{theta} = { call => done_call( $self, $h->{id} ), id => $h->{id} };
                @{ $c{theta} }{qw(count dev_is_h2 row h2)} = ( git_out( $self, 'rev-list', '--count', "$dev0..develop" ), git_out( $self, 'rev-parse', 'develop' ) eq $h2 ? 1 : 0,
                    row_sha($n3), git_out( $self, 'rev-parse', '--short', $h2 ) );
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# manual: a plan made for an issue, one commit on its kept branch; then a later squash integration.
AAPP::Tests::register_action(
    'A111',
    epoch => 'E6',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return integrating(
            $self, 'manual',
            sub {
                my %c;
                my $n4 = mk_issue( $self, 'iota' );
                my $i  = mk_plan( $self, 'iota', 'issue', $n4 );
                work( $self, $i, 'iota', 1 );
                work( $self, $i, 'iota', 2 );
                my $dev0 = git_out( $self, 'rev-parse', 'develop' );
                $c{iota} = { call => done_call( $self, $i->{id}, 'no-integrate' ), id => $i->{id} };
                @{ $c{iota} }{qw(dev_same count tip row ledger wt_kept msg)} = (
                    git_out( $self, 'rev-parse', 'develop' ) eq $dev0 ? 1 : 0, git_out( $self, 'rev-list', '--count', "develop..$i->{branch}" ),
                    git_out( $self, 'rev-parse', '--short', $i->{branch} ), row_sha($n4), ledger_sha( $i->{id} ), -d $i->{wt} ? 1 : 0,
                    git_out( $self, 'log', '-1', '--format=%B', $i->{branch} ) );

                my $n5 = mk_issue( $self, 'kappa' );
                my $k  = mk_plan( $self, 'kappa' );
                set_fields( $k->{file}, 'Target Issue' => "#$n5" );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'target by hand' );
                work( $self, $k, 'kappa', 1 );
                work( $self, $k, 'kappa', 2 );
                my $k2 = git_out( $self, 'rev-parse', '--short', $k->{branch} );
                AAPP::T::Actions::E0::verb_ok( $self, 'done', $k->{id}, 'no-integrate' );
                my $old = row_sha($n5);
                my $ph0 = git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' );
                $dev0 = git_out( $self, 'rev-parse', 'develop' );
                $c{later} = { call => done_call( $self, $k->{id}, 'squash' ), id => $k->{id}, old_row => $old, k2 => $k2 };
                @{ $c{later} }{qw(count tip ledger row commits plans_count porcelain)} = (
                    git_out( $self, 'rev-list', '--count', "$dev0..develop" ), git_out( $self, 'rev-parse', '--short', 'develop' ), ledger_sha( $k->{id} ), row_sha($n5),
                    plan_commits( $k->{id} ), git_out( $self, '-C', '.plans', 'rev-list', '--count', "$ph0..HEAD" ), git_out( $self, '-C', '.plans', 'status', '--porcelain' ) );
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# planWorktrees off: freeze-start of a plan made for an issue makes its branch and worktree; another plan none.
AAPP::Tests::register_action(
    'A112',
    epoch => 'E6',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return integrating(
            $self, 'manual',
            sub {
                $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'off' );
                my $n6 = mk_issue( $self, 'lambda' );
                my $l  = mk_plan( $self, 'lambda', 'issue', $n6 );
                my $m  = mk_plan( $self, 'mu' );
                my $root = Cwd::getcwd();
                my %c = (
                    issue_plan => { call => $l->{start}, id => $l->{id}, wt => -d $l->{wt} ? 1 : 0, branch => $l->{branch}, wt_abs => "$root/$l->{wt}", text => AAPP::Tests::plan_text( $l->{file} ) },
                    other      => { call => $m->{start}, id => $m->{id}, wt => -d $m->{wt} ? 1 : 0, branch => $m->{branch} },
                );
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# Also Closes (P-86), ff: the list edited through `plan closes`, then done of a plan listing two issues,
# and of one whose listed issues were archived meanwhile or belong to another branch.
AAPP::Tests::register_action(
    'A113',
    epoch => 'E6',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return integrating(
            $self, 'ff',
            sub {
                my %c;
                my @n    = map { mk_issue( $self, $_ ) } qw(one two three four);
                my $row  = sub { my ($n) = @_; return ( grep {/^\| #$n \|/} split( /\n/, AAPP::Tests::read_text('.plans/ISSUES.md') ) )[0] // ''; };
                my $also = sub { my ($id) = @_; return field_of( AAPP::T::Actions::E0::plan_file($id), 'Also Closes' ); };
                my $head = sub { git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' ) };
                my $closes = sub { return $self->verb_call( 'plan', 'closes', @_ ) };
                my $row1 = $row->( $n[0] );
                my $p    = mk_plan( $self, 'cl-alpha' );
                $c{add} = { call => $closes->( $p->{id}, 'add', $n[0] ), id => $p->{id}, files => git_out( $self, '-C', '.plans', 'show', '--name-only', '--format=', 'HEAD' ), base => $p->{file} =~ s{.*/}{}r };
                $c{add2} = { call => $closes->( $p->{id}, 'add', $n[1] ), id => $p->{id}, also => $also->( $p->{id} ), n1 => $n[0], n2 => $n[1] };

                AAPP::T::Actions::E0::verb_ok( $self, 'issue', 'abort', $n[2], 'reason', 'Not a bug' );
                my $q = mk_plan( $self, 'cl-beta', 'issue', $n[3] );
                my ( $h0, $before ) = ( $head->(), $also->( $p->{id} ) );
                $c{unknown}  = { call => $closes->( $p->{id}, 'add', '999' ), id => $p->{id} };
                $c{archived} = { call => $closes->( $p->{id}, 'add', $n[2] ), id => $p->{id} };
                $c{own}      = { call => $closes->( $q->{id}, 'add', $n[3] ), id => $q->{id} };
                my $h1 = $head->();
                $c{listed} = { call => $closes->( $p->{id}, 'add', $n[0] ), id => $p->{id}, head_after_refusals => $h1 eq $h0 ? 1 : 0,
                    also_same => $also->( $p->{id} ) eq $before ? 1 : 0, q_also => $also->( $q->{id} ) };
                $c{listed}{head_same} = $head->() eq $h0 ? 1 : 0;

                $c{remove} = { call => $closes->( $p->{id}, 'remove', $n[1] ), id => $p->{id}, also => $also->( $p->{id} ), n1 => $n[0] };
                $c{remove_last} = { call => $closes->( $p->{id}, 'remove', $n[0] ), id => $p->{id} };
                $c{remove_last}{line_gone} = defined AAPP::Tests::plan_value( AAPP::T::Actions::E0::plan_file( $p->{id} ), 'Also Closes' ) ? 0 : 1;
                $c{remove_none} = { call => $closes->( $p->{id}, 'remove', $n[0] ), id => $p->{id} };
                $closes->( $p->{id}, 'add', $_ ) for @n[ 0, 1 ];
                $c{remove_none}{row_same} = $row->( $n[0] ) eq $row1 ? 1 : 0;

                # done of the plan listing #one and #two, with a plan waiting on #one and the tracker on.
                my $w = mk_plan( $self, 'cl-waiter' );
                work( $self, $w, 'cl-waiter', 1 );
                AAPP::T::Actions::E0::verb_ok( $self, 'plan', 'block', $w->{id}, $n[0] );
                work( $self, $p, 'cl-alpha', 1 );
                work( $self, $p, 'cl-alpha', 2 );
                my ( $c1, $c2, $dev0 ) = map { git_out( $self, 'rev-parse', $_ ) } ( "$p->{branch}~1", $p->{branch}, 'develop' );
                my $pdir = '.agents/skills/aapp-issue-tracker';
                my $log  = "$self->{dir}/closes.log";
                File::Path::make_path($pdir);
                AAPP::Tests::write_text( "$pdir/run", "#!/bin/sh\ntr -d '\\n' >> \"$log\"; echo >> \"$log\"\necho '{\"status\": \"declined\"}'\n" );
                chmod( 0755, "$pdir/run" );
                AAPP::Tests::write_text( $log, '' );
                $c{done} = { call => done_call( $self, $p->{id} ), id => $p->{id}, n1 => $n[0], n2 => $n[1] };
                File::Path::remove_tree($pdir);
                my $arch = sub { my ($n) = @_; return ( grep {/^\| #$n \|/} split( /\n/, AAPP::Tests::read_text('.plans/done/000-issues-archive.md') ) )[0] // ''; };
                @{ $c{done} }{qw(tip a1 a2 a1_row row1 row2 archived_in waiter_text sent count c1_on_dev dev_is_c2)} = (
                    git_out( $self, 'rev-parse', '--short', 'develop' ), row_sha( $n[0] ), row_sha( $n[1] ), $arch->( $n[0] ), $row->( $n[0] ), $row->( $n[1] ),
                    ( split( /\n/, git_out( $self, '-C', '.plans', 'log', '--format=%s', '--', 'done/000-issues-archive.md' ) ) )[0],
                    AAPP::Tests::plan_text( $w->{file} ), [ grep { index( $_, '"event": "issue.close"' ) >= 0 } split( /\n/, AAPP::Tests::read_text($log) ) ],
                    git_out( $self, 'rev-list', '--count', "$dev0..develop" ), $self->run_cmd( 'git', 'merge-base', '--is-ancestor', $c1, 'develop' )->{exit} == 0 ? 1 : 0,
                    git_out( $self, 'rev-parse', 'develop' ) eq $c2 ? 1 : 0 );

                # Listed issues not closed by the done: one archived meanwhile, one on another branch.
                my ( $n5, $n6 ) = map { mk_issue( $self, $_ ) } qw(five six);
                $self->ok_cmd( 'git', 'branch', 'core', 'develop' ) if $self->run_cmd( 'git', 'rev-parse', '--verify', '-q', 'refs/heads/core' )->{exit} != 0;
                AAPP::T::Actions::E0::verb_ok( $self, 'issue', 'branch', $n6, 'core' );
                my $g = mk_plan( $self, 'cl-gamma' );
                work( $self, $g, 'cl-gamma', 1 );
                $closes->( $g->{id}, 'add', $_ ) for $n5, $n6;
                AAPP::T::Actions::E0::verb_ok( $self, 'issue', 'abort', $n5, 'reason', 'Withdrawn meanwhile' );
                $c{left} = { call => done_call( $self, $g->{id} ), id => $g->{id}, n5 => $n5, n6 => $n6 };
                $c{left}{row6} = $row->($n6);
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# plan abort (P-69; inventory .plans/pickup/salvage/abort.md).

# Usage     : my $p = ab_plan($self, 'ab-draft' [, @draft_args] [, { prepare => 1, start => 1, commit => 1 }])
# Purpose   : Drafts a plan; prepared (target src/<slug>.sh, questions ticked), freeze-started and given one
#             aapp commit in its checkout or worktree when asked.
# Returns   : { id, n, file, base, wt (worktree or '.'), branch }.
sub ab_plan
{
    my ( $self, $slug, @args ) = @_;
    my $opt  = ref( $args[-1] ) eq 'HASH' ? pop(@args) : {};
    my $id   = AAPP::T::Actions::E0::draft( $self, $slug, @args );
    my $file = AAPP::T::Actions::E0::plan_file($id);
    my $n    = AAPP::T::Actions::E1::num($id);
    AAPP::T::Actions::E0::prep( $self, $id, "$slug.sh" ) if $opt->{prepare} || $opt->{start};
    AAPP::T::Actions::E0::verb_ok( $self, 'freeze-start', $id ) if $opt->{start};
    my $wt = -d ".workspace/P$n" ? ".workspace/P$n" : '.';
    if ( $opt->{commit} ) {
        $self->in_dir(
            $wt,
            sub {
                File::Path::make_path('src');
                AAPP::Tests::write_text( "src/$slug.sh", "v=1\n" );
                $self->ok_cmd( 'git', 'add', "src/$slug.sh" );
                AAPP::T::Actions::E0::verb_ok( $self, 'commit', "feat: $slug" );
            }
        );
    }
    return { id => $id, n => $n, file => $file, base => $file =~ s{.*/}{}r, wt => $wt, branch => pbranch( $self, $id ) };
}

# Usage     : my $c = abort_case($self, $plan, @args)
# Purpose   : Runs plan abort on a plan and records where the plan is afterwards.
# Returns   : { call, id, aborted (in aborted/), current (still in current/), text (the aborted file), subject, files }.
sub abort_case
{
    my ( $self, $p, @args ) = @_;
    my $opt  = ref( $args[0] ) eq 'HASH' ? shift(@args) : {};
    my $sf   = AAPP::Tests::scratch_file( $p->{id} );
    my $had  = -f $sf ? 1 : 0;
    my $call = $self->verb_call( $opt, 'plan', 'abort', $p->{id}, @args );
    my $ab   = ".plans/aborted/$p->{base}";
    my $head = AAPP::T::Actions::E1::plans_head($self);
    return { call => $call, id => $p->{id}, base => $p->{base}, aborted => -f $ab ? 1 : 0, current => -f $p->{file} ? 1 : 0, text => AAPP::Tests::plan_text($ab), %{$head},
        scratch_before => $had, scratch => -f $sf ? 1 : 0 };
}

# Usage     : my $text = aborted_ledger()
# Purpose   : The aborted ledger's text.
# Returns   : The text, or '' when there is none.
sub aborted_ledger { my $f = '.plans/aborted/000-aborted-ledger.md'; return -f $f ? AAPP::Tests::read_text($f) : ''; }

# Single checkout: a draft, a frozen plan, refusals, a started plan with a commit, issues and the hotfix
# stash, the post-abort handler (registry set back after).
AAPP::Tests::register_action(
    'A120',
    epoch => 'E6',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return AAPP::T::Actions::E1::in_repo(
            $self,
            sub {
                $self->ok_cmd( 'git', 'config', $_->[0], $_->[1] ) for [ 'aapp.planWorktrees', 'off' ], [ 'aapp.issueFixWait', '0' ], [ 'aapp.commitMode', 'microcommits' ];
                my %c;
                my $had = aborted_ledger() ne '' ? 1 : 0;
                my $pa  = ab_plan( $self, 'ab-draft' );
                $c{draft} = { %{ abort_case( $self, $pa, 'reason', 'Wrong | approach' ) }, had_ledger => $had, ledger => aborted_ledger(), today => POSIX::strftime( '%Y-%m-%d', localtime ) };
                my $pb = ab_plan( $self, 'ab-frozen', { prepare => 1 } );
                AAPP::T::Actions::E0::verb_ok( $self, 'freeze', $pb->{id} );
                $c{frozen} = abort_case( $self, $pb );
                $c{frozen}{files_norenames} = AAPP::T::Actions::E1::git_out( $self, '-C', '.plans', 'show', '--no-renames', '--name-only', '--format=', 'HEAD' );
                my $h0 = AAPP::T::Actions::E1::git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' );
                $c{archived} = { %{ abort_case( $self, $pa ) } };
                $c{archived}{head_same} = AAPP::T::Actions::E1::git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' ) eq $h0 ? 1 : 0;

                # The started plan first: removing the mini fixture must not leave current/ empty.
                my $pc = ab_plan( $self, 'ab-single', { start => 1, commit => 1 } );
                AAPP::Tests::plan_write( '.plans/current/fix-21.md', AAPP::Tests::plan_fixture( '🩹 Issue Fix #21', [ Status => '⚡ In Development', Commits => 'none' ] ) );
                $self->ok_cmd( 'git', '-C', '.plans', 'add', 'current/fix-21.md' );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'mini fixture' );
                $c{mini} = { call => $self->verb_call( 'plan', 'abort', 'fix-21' ), id => 'fix-21', kept => -f '.plans/current/fix-21.md' ? 1 : 0 };
                $self->ok_cmd( 'git', '-C', '.plans', 'rm', '-q', 'current/fix-21.md' );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'drop mini fixture' );

                my ($sha) = map { $_->{quoted} ? $_->{sha} : () } AAPP::Doc::Head::commits_parse( field_of( $pc->{file}, 'Commits' ) );
                my $buf0 = AAPP::T::Actions::E2::buffer($self) // '';
                scratch_put($pc);
                my $pc_rfc    = rfc_put( $pc->{id}, 'ab-single' );
                my $ab_other  = rfc_put( 'P-998',   'other' );
                my $ab_topic  = rfc_put('abort-topic');
                $c{single} = { %{ abort_case( $self, $pc, 'reason', 'Pivot' ) }, sha => $sha // '', buf0 => $buf0, buffer => AAPP::T::Actions::E2::buffer($self), ledger => aborted_ledger(),
                    rfc_before => 1, rfc => -f $pc_rfc ? 1 : 0, other_rfc => -f $ab_other ? 1 : 0, topic_rfc => -f $ab_topic ? 1 : 0 };
                my $pkr = ab_plan( $self, 'ab-keep-rev', { prepare => 1 } );
                my $kr_rfc = rfc_put( $pkr->{id}, 'ab-keep-rev' );
                $c{keep_review} = { %{ abort_case( $self, $pkr, 'keep-review' ) }, rfc => -f $kr_rfc ? 1 : 0 };
                $c{single}{on_head} = $c{single}{sha} ne '' && $self->run_cmd( 'git', 'merge-base', '--is-ancestor', $c{single}{sha}, 'HEAD' )->{exit} == 0 ? 1 : 0;
                $c{single}{file_kept} = -f 'src/ab-single.sh' ? 1 : 0;

                my $n7 = mk_issue( $self, 'ab-promoted' );
                my $pd = ab_plan( $self, 'ab-promoted', 'issue', $n7 );
                $c{promoted} = { %{ abort_case( $self, $pd ) }, n => $n7 };
                ( $c{promoted}{row} ) = grep {/^\| #$n7 \|/} split( /\n/, AAPP::Tests::read_text('.plans/ISSUES.md') );

                my $pe = ab_plan( $self, 'ab-blocked', { start => 1, commit => 1 } );
                AAPP::Tests::write_text( 'src/ab-blocked.sh', "v=2\n" );
                my $hot = AAPP::T::Actions::E0::verb_ok( $self, 'issue', 'hotfix', 'file', 'src/ab-blocked.sh', 'Parser crashes' );
                my ($hn) = AAPP::Tests::output_text($hot) =~ /#([0-9]+)/;
                AAPP::T::Actions::E0::append( '.plans/issues_road_map.md', "- [ ] #$n7 -> see [the plan](current/$pe->{base})" );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'road-map link fixture' );
                my $stash0 = $self->run_cmd( 'git', 'rev-parse', '-q', '--verify', "refs/aapp/stash/hotfix-$hn" )->{out} =~ s/\s+\z//r;
                $c{blocked} = { %{ abort_case( $self, $pe ) }, hn => $hn, stash0 => $stash0 };
                @{ $c{blocked} }{qw(issues roadmap stashes stash_names)} = ( AAPP::Tests::read_text('.plans/ISSUES.md'), AAPP::Tests::read_text('.plans/issues_road_map.md'),
                    $self->run_cmd( 'git', 'stash', 'list', '--format=%H' )->{out}, $self->run_cmd( 'git', 'stash', 'list' )->{out} );

                my $registry = '.agents/skills/aapp-hooks/registry.tsv';
                my $kept     = -f $registry ? AAPP::Tests::read_text($registry) : '';
                my $payload  = "$self->{dir}/abort-payload";
                File::Path::make_path('.agents/hooks');
                AAPP::Tests::write_text( '.agents/hooks/rec.sh', "#!/usr/bin/env bash\ncat > \"$payload\"\n" );
                chmod( 0755, '.agents/hooks/rec.sh' );
                my $line = AAPP::T::Actions::E0::verb_ok( $self, 'hooks', 'hash', '.agents/hooks/rec.sh', 'event', 'post-abort', 'timeout', '20', 'mode', 'notify' )->{out};
                AAPP::Tests::write_text( $registry, $kept . join( '', map {"$_\n"} grep {/^post-abort/} split( /\n/, $line ) ) );
                my $ph = ab_plan( $self, 'ab-hook' );
                $c{hook} = { %{ abort_case( $self, $ph, 'reason', 'Hooked' ) }, payload => -f $payload ? AAPP::Tests::read_text($payload) : '' };
                AAPP::Tests::write_text( $registry, $kept );
                unlink('.agents/hooks/rec.sh');
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# Plan worktrees: a dirty worktree (then force), worktree and branch removal, keep-branch, an ignored .env
# (then quarantined), a call from the plan's own worktree, a failing commit.
AAPP::Tests::register_action(
    'A121',
    epoch => 'E6',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return integrating(
            $self, 'ff',
            sub {
                my %c;
                my $root    = Cwd::getcwd();
                my $exclude = AAPP::T::Actions::E1::git_out( $self, 'rev-parse', '--path-format=absolute', '--git-path', 'info/exclude' );
                AAPP::T::Actions::E0::append( $exclude, '.env' ) if !-f $exclude || AAPP::Tests::read_text($exclude) !~ /^\.env$/m;
                my $branch = sub { $self->run_cmd( 'git', 'show-ref', '--verify', '--quiet', "refs/heads/$_[0]" )->{exit} == 0 ? 1 : 0 };
                my $state  = sub { my ($p) = @_; return { wt => -d $p->{wt} ? 1 : 0, branch => $branch->( $p->{branch} ) }; };

                my $wa = ab_plan( $self, 'wa', { start => 1, commit => 1 } );
                AAPP::Tests::write_text( "$wa->{wt}/src/wa.sh", "v=2\n" );
                $c{tracked} = abort_case( $self, $wa );
                $self->in_dir( $wa->{wt}, sub { $self->ok_cmd( 'git', 'checkout', '-q', '--', 'src/wa.sh' ) } );
                AAPP::Tests::write_text( "$wa->{wt}/untracked.txt", "new\n" );
                $c{untracked} = { %{ abort_case( $self, $wa ) }, %{ $state->($wa) } };
                $c{force}     = { %{ abort_case( $self, $wa, 'force' ) }, %{ $state->($wa) } };

                my $wb  = ab_plan( $self, 'wb', { start => 1, commit => 1 } );
                my $sha = AAPP::T::Actions::E1::git_out( $self, 'rev-parse', '--short', $wb->{branch} );
                $c{remove} = { %{ abort_case( $self, $wb ) }, %{ $state->($wb) }, branch_name => $wb->{branch}, sha => $sha,
                    listed => index( AAPP::T::Actions::E1::git_out( $self, 'worktree', 'list' ), "$root/$wb->{wt}" ) >= 0 ? 1 : 0 };

                my $wc = ab_plan( $self, 'wc', { start => 1, commit => 1 } );
                $c{keep} = { %{ abort_case( $self, $wc, 'keep-branch' ) }, %{ $state->($wc) } };

                my $wd = ab_plan( $self, 'wd', { start => 1, commit => 1 } );
                AAPP::Tests::write_text( "$wd->{wt}/.env", "SECRET=1\n" );
                $c{env} = { %{ abort_case( $self, $wd ) }, env_kept => -f "$wd->{wt}/.env" ? 1 : 0 };
                $self->ok_cmd( 'git', 'config', 'aapp.quarantineIgnored', 'true' );
                $c{quarantine} = { %{ abort_case( $self, $wd ) }, %{ $state->($wd) } };
                $self->ok_cmd( 'git', 'config', 'aapp.quarantineIgnored', 'false' );
                my $q = AAPP::T::Actions::E1::git_out( $self, 'rev-parse', '--path-format=absolute', '--git-common-dir' ) . "/aapp_quarantine/$wd->{id}/.env";
                $c{quarantine}{secret} = -f $q ? AAPP::Tests::read_text($q) =~ s/\n\z//r : '';

                my $we = ab_plan( $self, 'we', { start => 1, commit => 1 } );
                $c{inside} = { %{ $self->in_dir( $we->{wt}, sub { abort_case( $self, { %{$we}, file => "$root/$we->{file}" } ) } ) }, %{ $state->($we) }, root => $root };
                $c{inside}{current} = -f $we->{file} ? 1 : 0;
                my %was  = map { ( $_ => -f $_ ? AAPP::Tests::read_text($_) : '' ) } ( $we->{file}, '.plans/aborted/000-aborted-ledger.md', '.plans/ISSUES.md' );
                my $st0  = AAPP::T::Actions::E1::git_out( $self, '-C', '.plans', 'status', '--porcelain' );
                my $lock = AAPP::T::Actions::E1::git_out( $self, '-C', '.plans', 'rev-parse', '--path-format=absolute', '--git-path', 'index.lock' );
                AAPP::Tests::write_text( $lock, '' );
                $c{locked} = { %{ abort_case( $self, $we ) }, %{ $state->($we) } };
                unlink($lock);
                $c{locked}{restored}    = ( !grep { ( -f $_ ? AAPP::Tests::read_text($_) : '' ) ne $was{$_} } keys %was ) ? 1 : 0;
                $c{locked}{status_same} = AAPP::T::Actions::E1::git_out( $self, '-C', '.plans', 'status', '--porcelain' ) eq $st0 ? 1 : 0;
                AAPP::T::Actions::E0::verb_ok( $self, 'plan', 'abort', $we->{id} );
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# Groups: a member drafted, a member with commits, then the group: refused without confirm, aborted with it;
# a second group with keep-branch.
AAPP::Tests::register_action(
    'A122',
    epoch => 'E6',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return integrating(
            $self, 'ff',
            sub {
                my %c;
                my $branch  = sub { $self->run_cmd( 'git', 'show-ref', '--verify', '--quiet', "refs/heads/$_[0]" )->{exit} == 0 ? 1 : 0 };
                my $members = sub { field_of( $_[0], 'Members' ) };
                my $started_group = sub {
                    my ($slug) = @_;
                    my $id = AAPP::T::Actions::E0::draft( $self, $slug, 'group' );
                    AAPP::T::Actions::E0::prep( $self, $id );
                    AAPP::T::Actions::E0::verb_ok( $self, 'freeze', $id );
                    AAPP::T::Actions::E0::verb_ok( $self, 'start',  $id );
                    my $file = AAPP::T::Actions::E0::plan_file($id);
                    return { id => $id, file => $file, base => $file =~ s{.*/}{}r, feature => AAPP::T::Actions::E4::feature_branch($id) };
                };
                my $g  = $started_group->('grp-a');
                my $m1 = ab_plan( $self, 'mem-one', 'group', $g->{id} );
                my $listed = index( $members->( $g->{file} ), $m1->{id} ) >= 0 ? 1 : 0;
                $c{member} = { %{ abort_case( $self, $m1 ) }, listed => $listed, members => $members->( $g->{file} ), group_base => $g->{base} };

                my $m2  = ab_plan( $self, 'mem-two', 'group', $g->{id}, { start => 1, commit => 1 } );
                my $fb0 = AAPP::T::Actions::E1::git_out( $self, 'rev-parse', $g->{feature} );
                my $commits2 = field_of( $m2->{file}, 'Commits' );
                my $heading  = sub { my ( $reason, $h ) = @_; $self->in_dir( $m2->{wt}, sub { AAPP::T::Actions::E0::verb_ok( $self, 'amend', 'request', $m2->{id}, 'heading', $h, $reason ) } ) };
                $heading->( 'approved heading', 'Shared Decisions' );
                AAPP::T::Actions::E0::verb_ok( $self, 'amend', 'approve', $g->{id}, 'all' );
                $heading->( 'pending heading', 'Goal' );
                $c{member_commits} = { %{ abort_case( $self, $m2 ) }, commits => $commits2, wt => -d $m2->{wt} ? 1 : 0, branch => $branch->( $m2->{branch} ),
                    feature_same => AAPP::T::Actions::E1::git_out( $self, 'rev-parse', $g->{feature} ) eq $fb0 ? 1 : 0, members => $members->( $g->{file} ), group_kept => -f $g->{file} ? 1 : 0,
                    ledger => AAPP::Tests::plan_text( $g->{file} ) };

                my $m3 = ab_plan( $self, 'mem-three', 'group', $g->{id}, { start => 1, commit => 1 } );
                AAPP::T::Actions::E0::verb_ok( $self, 'done', $m3->{id} );
                my $m4 = ab_plan( $self, 'mem-four', 'group', $g->{id}, { start => 1, commit => 1 } );
                my $m5 = ab_plan( $self, 'mem-five', 'group', $g->{id} );
                my $fbsha = AAPP::T::Actions::E1::git_out( $self, 'rev-parse', '--short', $g->{feature} );
                my $h0    = AAPP::T::Actions::E1::git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' );
                $c{unconfirmed} = { %{ abort_case( $self, $g, { stdin => '' } ) }, m3 => $m3->{id}, m4 => $m4->{id}, m5 => $m5->{id}, feature => $g->{feature}, fbsha => $fbsha,
                    m4_current => -f $m4->{file} ? 1 : 0, feature_kept => $branch->( $g->{feature} ), m4_wt => -d $m4->{wt} ? 1 : 0 };
                $c{unconfirmed}{head_same} = AAPP::T::Actions::E1::git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' ) eq $h0 ? 1 : 0;
                my $g_rfc  = rfc_put( $g->{id},  'grp-a' );
                my $m4_rfc = rfc_put( $m4->{id}, 'mem-four' );
                $c{confirmed} = { %{ abort_case( $self, $g, { stdin => '' }, 'reason', 'Dropped', 'confirm' ) }, m3 => $m3->{id}, m4 => $m4->{id}, m5 => $m5->{id}, m4_base => $m4->{base},
                    m4_aborted => -f ".plans/aborted/$m4->{base}" ? 1 : 0, m5_aborted => -f ".plans/aborted/$m5->{base}" ? 1 : 0, ledger => aborted_ledger(),
                    m3_done => scalar( () = glob( '.plans/done/P' . $m3->{n} . '-*.md' ) ), m3_aborted => scalar( () = glob( '.plans/aborted/P' . $m3->{n} . '-*.md' ) ),
                    feature_kept => $branch->( $g->{feature} ), m4_branch => $branch->( $m4->{branch} ), m4_wt => -d $m4->{wt} ? 1 : 0,
                    g_rfc => -f $g_rfc ? 1 : 0, m4_rfc => -f $m4_rfc ? 1 : 0 };

                my $g2 = $started_group->('grp-b');
                my $m6 = ab_plan( $self, 'mem-six', 'group', $g2->{id}, { start => 1, commit => 1 } );
                my $g2_rfc = rfc_put( $g2->{id}, 'grp-b' );
                my $m6_rfc = rfc_put( $m6->{id}, 'mem-six' );
                $c{keep} = { %{ abort_case( $self, $g2, { stdin => '' }, 'keep-branch', 'keep-review', 'confirm' ) }, feature_kept => $branch->( $g2->{feature} ), m6_branch => $branch->( $m6->{branch} ),
                    m6_wt => -d $m6->{wt} ? 1 : 0, g2_rfc => -f $g2_rfc ? 1 : 0, m6_rfc => -f $m6_rfc ? 1 : 0 };
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# Amendments closed by the requester's done (P-129): a drafted group started on develop, members
# freeze-started into their worktrees with a first commit each; requests made from a member's worktree,
# approved from here, some committed as amendment commits.
AAPP::Tests::register_action(
    'A106',
    epoch => 'E6',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return AAPP::T::Actions::E1::in_repo(
            $self,
            sub {
                $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'on' );
                $self->ok_cmd( 'git', 'config', 'aapp.commitMode',    'microcommits' );
                my $gid = AAPP::T::Actions::E0::draft( $self, 'ga', 'group' );
                AAPP::T::Actions::E0::prep( $self, $gid );
                AAPP::T::Actions::E0::verb_ok( $self, 'freeze', $gid );
                AAPP::T::Actions::E0::verb_ok( $self, 'start', $gid, 'base', 'develop' );
                my $af     = AAPP::T::Actions::E0::plan_file($gid);
                my $fb     = AAPP::T::Actions::E4::feature_branch($gid);
                my $member = sub {
                    my ($slug) = @_;
                    my $id = AAPP::T::Actions::E0::draft( $self, $slug, 'group', $gid );
                    AAPP::T::Actions::E0::prep( $self, $id, "$slug.sh" );
                    AAPP::T::Actions::E0::verb_ok( $self, 'freeze-start', $id );
                    my $wt = '.workspace/P' . AAPP::T::Actions::E1::num($id);
                    $self->in_dir(
                        $wt,
                        sub {
                            File::Path::make_path('src');
                            AAPP::Tests::write_text( "src/$slug.sh", "v=1\n" );
                            $self->ok_cmd( 'git', 'add', "src/$slug.sh" );
                            AAPP::T::Actions::E0::verb_ok( $self, 'commit', "feat: $slug" );
                        }
                    );
                    return { id => $id, wt => $wt };
                };
                my $amend = sub {
                    my ( $m, $n, $path, $summary ) = @_;
                    $self->in_dir( $m->{wt}, sub { AAPP::T::Actions::E0::verb_ok( $self, 'amend', 'request', $m->{id}, 'file', $path, $summary ) } );
                    my $last = () = AAPP::Tests::plan_entries( $af, 'request' );
                    AAPP::T::Actions::E0::verb_ok( $self, 'amend', 'approve', $gid, $last );
                    return 1 if $n eq '-';
                    $self->in_dir(
                        $m->{wt},
                        sub {
                            AAPP::Tests::write_text( $path, "a=$n\n" );
                            $self->ok_cmd( 'git', 'add', $path );
                            AAPP::T::Actions::E0::verb_ok( $self, 'commit', 'request', $n, "feat: $summary" );
                        }
                    );
                    return 1;
                };
                my $m1 = $member->('ga-one');
                $amend->( $m1, 1,   'src/own.sh',    'own helper' );
                $amend->( $m1, '-', 'src/unused.sh', 'never used' );
                $amend->( $m1, 3,   'src/shared.sh', 'shared' );
                $self->in_dir( $m1->{wt}, sub { AAPP::T::Actions::E0::verb_ok( $self, 'amend', 'request', $m1->{id}, 'file', 'src/pend.sh', 'still pending' ) } );
                $self->in_dir( $m1->{wt}, sub { AAPP::T::Actions::E0::verb_ok( $self, 'amend', 'request', $m1->{id}, 'heading', 'Shared Decisions', 'heading unused' ) } );
                my $hn = () = AAPP::Tests::plan_entries( $af, 'request' );
                AAPP::T::Actions::E0::verb_ok( $self, 'amend', 'approve', $gid, $hn );
                $self->in_dir( $m1->{wt}, sub { AAPP::T::Actions::E0::verb_ok( $self, 'amend', 'request', $m1->{id}, 'heading', 'Goal', 'heading pending' ) } );
                my %r    = ( ff => done_call( $self, $m1->{id}, 'ff' ) );
                my $grep = sub { ( split( /\n/, git_out( $self, 'log', '--format=%h', "--grep=^Amendment: $_[0]\$", $fb ) ) )[0] // '' };
                my $done = sub { my ($id) = @_; my ($file) = glob( '.plans/done/P' . AAPP::T::Actions::E1::num($id) . '-*.md' ); return AAPP::Tests::plan_text($file); };
                my %f    = ( ff => { id => $m1->{id}, group => $gid, s1 => $grep->('R1'), s3 => $grep->('R3'), ledger => AAPP::Tests::plan_text($af), done_text => $done->( $m1->{id} ) } );

                my $m2 = $member->('ga-two');
                $amend->( $m2, 7, 'src/own2.sh', 'own two' );
                $self->in_dir( $m2->{wt}, sub { AAPP::T::Actions::E0::verb_ok( $self, 'amend', 'request', $m2->{id}, 'file', 'src/nope.sh', 'not wanted' ) } );
                my $nope = () = AAPP::Tests::plan_entries( $af, 'request' );
                AAPP::T::Actions::E0::verb_ok( $self, 'amend', 'refuse', $gid, $nope, 'another way' );
                $r{squash} = done_call( $self, $m2->{id}, 'squash' );
                $f{squash} = { id => $m2->{id}, s2 => git_out( $self, 'log', '-1', '--format=%h', $fb ), files => git_out( $self, 'show', '--name-only', '--format=', $fb ),
                    ledger => AAPP::Tests::plan_text($af), done_text => $done->( $m2->{id} ) };

                # The group's done, P-205: m2 is released first; the file requests return to their plans.
                my ($m2_file) = glob( '.plans/done/P' . AAPP::T::Actions::E1::num( $m2->{id} ) . '-*.md' );
                my $m2_rel = 'release/v0.1/plans/' . File::Basename::basename($m2_file);
                File::Path::make_path('.plans/release/v0.1/plans');
                $self->ok_cmd( 'git', '-C', '.plans', 'mv', 'done/' . File::Basename::basename($m2_file), $m2_rel );
                $self->git_or_die( 'release m2', AAPP::Git::Index::commit( "release: $m2->{id} to v0.1", { dir => '.plans', hooks => 0 } ) );
                my $ledger_before = AAPP::Tests::plan_text($af);
                $r{group} = done_call( $self, $gid );
                my ($gdone) = glob( '.plans/done/P' . AAPP::T::Actions::E1::num($gid) . '-*.md' );
                my $archive = git_out( $self, '-C', '.plans', 'log', '-1', '--format=%h', "--grep=^group(done): archive $gid to done/" );
                $f{group} = { id => $gid, m1 => $m1->{id}, m2 => $m2->{id}, ledger_before => $ledger_before, group_text => defined $gdone ? AAPP::Tests::plan_text($gdone) : '',
                    m1_text => $done->( $m1->{id} ), m2_text => AAPP::Tests::plan_text(".plans/$m2_rel"), m2_rel => $m2_rel,
                    archive_files => $archive ne '' ? git_out( $self, '-C', '.plans', 'show', '--name-only', '--format=', $archive ) : '' };

                # AAPP::Plan::archived_file: done/ first, then release/*/plans/; an unknown id names none.
                my $found = sub { my ($id) = @_; my $p = $self->perl_call( {}, 'AAPP::Plan', 'archived_file', $id )->{ret}[0]; return defined $p ? File::Spec->abs2rel( $p, Cwd::getcwd() . '/.plans' ) : 'undef'; };
                my %where = ( m1 => $found->( $m1->{id} ), m2 => $found->( $m2->{id} ), unknown => $found->('P-999') );
                my $twin  = '.plans/done/' . File::Basename::basename($m2_file);
                require File::Copy;
                File::Copy::copy( ".plans/$m2_rel", $twin ) or die "cannot copy $m2_rel: $!\n";
                $where{both} = $found->( $m2->{id} );
                unlink($twin) or die "cannot remove $twin: $!\n";
                $f{archived} = { %where, m1_rel => 'done/' . File::Basename::basename( glob( '.plans/done/P' . AAPP::T::Actions::E1::num( $m1->{id} ) . '-*.md' ) ), m2_rel => $m2_rel,
                    twin_rel => 'done/' . File::Basename::basename($m2_file) };
                $r{archived} = { exit => 0, out => '', err => '' };
                return { results => \%r, facts => \%f };
            }
        );
    }
);

1;
