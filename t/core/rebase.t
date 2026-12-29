package AAPP::T::Core::Rebase;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/rebase.md. Run alone: prove -l t/core/rebase.t
# The tests share one copy of the prepared repository (Pool K). Each makes its own pair: a parent branch
# rb/<name>-parent and a branch rb/<name> cut from it, checked out in .workspace/rb-<name> (the parent
# in .workspace/rb-<name>-p), with one commit each; nothing seeded is touched.

# Usage     : my $p = pair($self, 'clean')
# Purpose   : In the test's copy (the cwd): a branch behind its parent, each in its own worktree, the
#             branch holding one commit of rb-<name>.txt and the parent one commit of rb-<name>-p.txt.
# Returns   : Hash ref: wt, pwt (the parent's worktree), parent, branch, id, file (rb-<name>.txt).
sub pair
{
    my ( $self, $name ) = @_;
    my $repo = $self->prepared_repo();
    my %p    = ( wt => "$repo/.workspace/rb-$name", pwt => "$repo/.workspace/rb-$name-p", parent => "rb/$name-parent",
        branch => "rb/$name", id => "rb-$name", file => "rb-$name.txt" );
    $self->ok_cmd( 'git', 'branch', $p{parent}, 'HEAD' );
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', $p{pwt}, $p{parent} );
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', '-b', $p{branch}, $p{wt}, $p{parent} );
    commit_in( $self, $p{wt}, $p{file}, "one\ntwo\nthree\n", "branch work for $name" );
    commit_in( $self, $p{pwt}, "rb-$name-p.txt", "parent\n", "parent moves for $name" );
    return \%p;
}

# Usage     : commit_in($self, $worktree, 'rb-x.txt', $text, 'message')
# Purpose   : Writes a file in a worktree and commits it, the kit's hooks left out.
# Returns   : 1
sub commit_in
{
    my ( $self, $wt, $file, $text, $message ) = @_;
    AAPP::Tests::write_text( "$wt/$file", $text );
    $self->ok_cmd( 'git', '-C', $wt, 'add', $file );
    $self->ok_cmd( 'git', '-c', 'core.hooksPath=/dev/null', '-C', $wt, 'commit', '-qm', $message );
    return 1;
}

# Usage     : my $r = rebase($self, $p)
# Purpose   : AAPP::Rebase::rebase_onto on the pair's worktree, onto its parent.
# Returns   : The lib_call result.
sub rebase
{
    my ( $self, $p ) = @_;
    return $self->lib_call( 'rebase', 'rebase_onto', $p->{wt}, $p->{parent}, $p->{id}, "again $p->{id}" );
}

# Usage     : my $p = clash_pair($self, 'named')
# Purpose   : A pair whose branch commit clashes with its parent in two files both had at the fork:
#             rb-<name>-shared.txt at lines 2 and 15 (four parent commits), and rb-<name>-gone.txt,
#             which the parent deletes.
# Returns   : pair's hash ref, with shared and gone (the two files).
sub clash_pair
{
    my ( $self, $name ) = @_;
    my $p     = pair( $self, $name );
    my $lines = join( '', map {"$_\n"} 1 .. 20 );
    @{$p}{qw(shared gone)} = ( "rb-$name-shared.txt", "rb-$name-gone.txt" );
    commit_in( $self, $p->{pwt}, $p->{shared}, $lines, 'the shared file' );
    commit_in( $self, $p->{pwt}, $p->{gone}, "gone\n", 'the file to go' );
    $self->ok_cmd( 'git', '-c', 'core.hooksPath=/dev/null', '-C', $p->{wt}, 'rebase', '-q', $p->{parent} );
    foreach my $change ( [ 2, 'P-ONE' ], [ 15, 'P-TWO' ], [ 2, 'P-THREE' ], [ 15, 'P-FOUR' ] ) {
        my @now = split( /\n/, AAPP::Tests::read_text("$p->{pwt}/$p->{shared}") );
        $now[ $change->[0] - 1 ] = $change->[1];
        commit_in( $self, $p->{pwt}, $p->{shared}, join( '', map {"$_\n"} @now ), "parent $change->[1]" );
    }
    $self->ok_cmd( 'git', '-C', $p->{pwt}, 'rm', '-q', $p->{gone} );
    $self->ok_cmd( 'git', '-c', 'core.hooksPath=/dev/null', '-C', $p->{pwt}, 'commit', '-qm', 'parent drops the file' );
    AAPP::Tests::write_text( "$p->{wt}/$p->{gone}", "changed\n" );
    $self->ok_cmd( 'git', '-C', $p->{wt}, 'add', $p->{gone} );
    commit_in( $self, $p->{wt}, $p->{shared}, $lines =~ s/^2$/MINE/mr =~ s/^15$/MINE/mr, "branch clash for $name" );
    return $p;
}

# Usage     : my $r = rebase_kept($self, $p)
# Purpose   : rebase_onto with 'keep' on the pair's worktree; dies unless it stops.
# Returns   : lib_call's answer.
sub rebase_kept
{
    my ( $self, $p ) = @_;
    my $r = $self->lib_call( 'rebase', 'rebase_onto', $p->{wt}, $p->{parent}, $p->{id}, "again $p->{id}", { keep => 1 } );
    $self->eq_or_die( $r->{ret}[0], 0, 'a kept conflict fails' );
    $self->eq_or_die( $self->lib_call( 'rebase', 'in_progress', $p->{wt} )->{ret}[0], 1, 'and the rebase waits' );
    return $r;
}

# Usage     : my @refs = kit_refs($self, 'rb-clean')
# Purpose   : The refs the module keeps for one id (refs/aapp/stash/<id>, refs/aapp/applied/<id>).
# Returns   : List of ref names.
sub kit_refs
{
    my ( $self, $id ) = @_;
    return grep { m{/\Q$id\E\z} } split( /\n/, $self->ok_cmd( 'git', 'for-each-ref', '--format=%(refname)', 'refs/aapp/stash', 'refs/aapp/applied' )->{out} );
}

# Usage     : my $list = stash_list($self)
# Purpose   : The stash list, one '<sha> <subject>' line per entry.
# Returns   : The text.
sub stash_list
{
    my ($self) = @_;
    return $self->ok_cmd( 'git', 'stash', 'list', '--format=%H %gs' )->{out};
}

# Usage     : my $short = head_of($self, $worktree)
# Purpose   : A worktree's HEAD commit.
# Returns   : The full commit id.
sub head_of
{
    my ( $self, $wt ) = @_;
    return $self->ok_cmd( 'git', '-C', $wt, 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
}

# Usage     : on_parent($self, $p)
# Purpose   : Checks the branch now holds the parent's tip.
# Returns   : 1
sub on_parent
{
    my ( $self, $p ) = @_;
    $self->ok_cmd( 'git', '-C', $p->{wt}, 'merge-base', '--is-ancestor', $p->{parent}, 'HEAD' );
    return 1;
}

# Usage     : my $r = in_repo($self, sub { ... })
# Purpose   : Runs the code in the test's copy of the prepared repository.
# Returns   : What the code returns.
sub in_repo
{
    my ( $self, $code ) = @_;
    return $self->in_dir( $self->prepared_repo(), $code );
}

sub test_clean_worktree_sets_nothing_aside
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $p      = pair( $self, 'clean' );
            my $before = stash_list($self);
            my $r      = rebase( $self, $p );
            $self->eq_or_die( $r->{ret}[0], 1, 'a clean worktree rebases' );
            on_parent( $self, $p );
            $self->eq_or_die( stash_list($self), $before, 'no stash is pushed' );
            $self->eq_or_die( scalar( kit_refs( $self, $p->{id} ) ), 0, 'no ref is kept' );
        }
    );
    return 1;
}

sub test_carries_unstaged_and_untracked_work
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $p = pair( $self, 'carry' );
            AAPP::Tests::write_text( "$p->{wt}/$p->{file}", "one\ntwo\nthree\nlocal\n" );
            AAPP::Tests::write_text( "$p->{wt}/rb-carry-new.txt", "new\n" );
            my $r = rebase( $self, $p );
            $self->eq_or_die( $r->{ret}[0], 1, 'the rebase succeeds' );
            on_parent( $self, $p );
            $self->eq_or_die( AAPP::Tests::read_text("$p->{wt}/$p->{file}"), "one\ntwo\nthree\nlocal\n", 'the unstaged change is back' );
            $self->eq_or_die( AAPP::Tests::read_text("$p->{wt}/rb-carry-new.txt"), "new\n", 'the untracked file is back' );
            $self->true_or_die( stash_list($self) !~ /aapp-rebase-rb-carry-/, 'the stash is dropped', stash_list($self) );
            $self->eq_or_die( scalar( kit_refs( $self, $p->{id} ) ), 0, 'no ref is kept' );
        }
    );
    return 1;
}

sub test_kit_links_are_not_stashed
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $p       = pair( $self, 'links' );
            my $exclude = $self->ok_cmd( 'git', 'rev-parse', '--git-common-dir' )->{out} =~ s/\s+\z//r;
            $exclude = "$exclude/info/exclude";
            my $saved = -f $exclude ? AAPP::Tests::read_text($exclude) : undef;
            AAPP::Tests::write_text( $exclude, ( $saved // '' ) . "/.plans\n" ) if ( $saved // '' ) !~ m{^/\.plans$}m;
            symlink( '../../.plans', "$p->{wt}/.plans" ) or die "cannot link .plans: $!\n";
            AAPP::Tests::write_text( "$p->{wt}/$p->{file}", "changed\n" );
            my $r = $self->lib_call( 'rebase', 'set_aside', $p->{wt}, $p->{id} );
            $self->eq_or_die( $r->{ret}[0], 1, 'the work is set aside' );
            $self->true_or_die( -l "$p->{wt}/.plans", 'the .plans link stays in the worktree' );
            $self->eq_or_die( $self->lib_call( 'rebase', 'put_back', $p->{wt}, $p->{id} )->{ret}[0], 1, 'the work is put back' );
            unlink("$p->{wt}/.plans");
            if ( defined $saved ) {
                AAPP::Tests::write_text( $exclude, $saved );
            } else {
                unlink($exclude);
            }
        }
    );
    return 1;
}

sub test_other_sessions_stash_untouched
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $p = pair( $self, 'other' );
            AAPP::Tests::write_text( 'rb-other-session.txt', "another session\n" );
            $self->ok_cmd( 'git', 'stash', 'push', '-q', '-u', '-m', 'another session', '--', 'rb-other-session.txt' );
            my ($theirs) = stash_list($self) =~ /^(\S+) .*: another session$/m;
            AAPP::Tests::write_text( "$p->{wt}/$p->{file}", "mine\n" );
            my $r = rebase( $self, $p );
            $self->eq_or_die( $r->{ret}[0], 1, 'the rebase succeeds' );
            my ($kept) = stash_list($self) =~ /^(\S+) .*: another session$/m;
            $self->eq_or_die( $kept, $theirs, "the other session's stash is still in the list" );
            $self->true_or_die( !-e 'rb-other-session.txt', "the other session's work was not applied here" );
            my ($entry) = $self->ok_cmd( 'git', 'stash', 'list', '--format=%gd %gs' )->{out} =~ /^(\S+) .*: another session$/m;
            $self->ok_cmd( 'git', 'stash', 'drop', '-q', $entry );
        }
    );
    return 1;
}

sub test_kept_id_refuses_set_aside
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $p = pair( $self, 'kept' );
            $self->ok_cmd( 'git', 'update-ref', "refs/aapp/stash/$p->{id}", 'HEAD' );
            AAPP::Tests::write_text( "$p->{wt}/$p->{file}", "mine\n" );
            my $r = $self->lib_call( 'rebase', 'set_aside', $p->{wt}, $p->{id} );
            $self->eq_or_die( $r->{ret}[0], 0, 'a second set-aside for a kept id refuses' );
            $self->match_or_die( $r->{ret}[1], qr{still kept as refs/aapp/stash/rb-kept}, 'the refusal names the ref' );
            $self->eq_or_die( AAPP::Tests::read_text("$p->{wt}/$p->{file}"), "mine\n", 'the work stays in the worktree' );
            $self->ok_cmd( 'git', 'update-ref', '-d', "refs/aapp/stash/$p->{id}" );
            $self->ok_cmd( 'git', '-C', $p->{wt}, 'checkout', '-q', '--', $p->{file} );
        }
    );
    return 1;
}

sub test_rebase_conflict_leaves_branch_and_work
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $p = pair( $self, 'stop' );
            commit_in( $self, $p->{pwt}, $p->{file}, "parent's own\n", 'the parent writes the same file' );
            AAPP::Tests::write_text( "$p->{wt}/rb-stop-local.txt", "local\n" );
            my $tip = head_of( $self, $p->{wt} );
            my $r   = rebase( $self, $p );
            $self->eq_or_die( $r->{ret}[0], 0, 'a rebase that stops fails' );
            $self->match_or_die( $r->{ret}[1], qr{stops at \S+ branch work for stop with conflicts in rb-stop\.txt; it was undone}, 'the commit and the files are named' );
            $self->match_or_die( $r->{ret}[1], qr{^     rb-stop\.txt\n        [0-9a-f]{4,} the parent writes the same file$}m, 'so are the parent\'s commits' );
            $self->eq_or_die( head_of( $self, $p->{wt} ), $tip, 'the branch is at its tip' );
            $self->eq_or_die( AAPP::Tests::read_text("$p->{wt}/rb-stop-local.txt"), "local\n", 'the work is back' );
            $self->eq_or_die( $self->lib_call( 'rebase', 'in_progress', $p->{wt} )->{ret}[0], 0, 'no rebase is left in progress' );
            $self->eq_or_die( scalar( kit_refs( $self, $p->{id} ) ), 0, 'no ref is kept' );
            unlink("$p->{wt}/rb-stop-local.txt");
        }
    );
    return 1;
}

sub test_kept_conflict_names_lines_and_commits
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $p    = clash_pair( $self, 'named' );
            my $log  = $self->ok_cmd( 'git', 'log', '--format=%h %s', $p->{parent}, '-5' )->{out};
            my @last = split( /\n/, $log );
            my $at   = $self->ok_cmd( 'git', 'log', '-1', '--format=%h %s', $p->{branch} )->{out} =~ s/\s+\z//r;
            my $r    = rebase_kept( $self, $p );
            my $want = join(
                "\n",
                "The rebase of $p->{branch} onto $p->{parent} waits in .workspace/rb-named, at $at:",
                "     $p->{gone} (no markers: deleted or binary)",
                "        $last[0]",
                "     $p->{shared} (lines 2, 19)",
                "        $last[1]", "        $last[2]", "        $last[3]",
                '        and 1 more',
                "   Resolve these files there and 'git add' (or 'git rm') them; do not commit.",
                "   Then run 'again rb-named' again, or 'again rb-named abort' to undo the rebase."
            );
            $self->eq_or_die( $r->{ret}[1], $want, 'the message' );
            $self->ok_cmd( 'git', '-C', $p->{wt}, 'rebase', '--abort' );
        }
    );
    return 1;
}

sub test_resume_refuses_unmerged_then_finishes
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $p      = clash_pair( $self, 'resume' );
            my $resume = sub { return $self->lib_call( 'rebase', 'resume', $p->{wt}, $p->{parent}, $p->{id}, "again $p->{id}" )->{ret}; };
            AAPP::Tests::write_text( "$p->{wt}/rb-resume-local.txt", "local\n" );
            AAPP::Tests::write_text( "$p->{wt}/$p->{file}", "one\ntwo\nthree\nlocal\n" );
            rebase_kept( $self, $p );
            $self->eq_or_die( scalar( kit_refs( $self, $p->{id} ) ), 1, 'the work stays set aside' );
            my $ret = $resume->();
            $self->eq_or_die( $ret->[0], 0, 'unmerged files refuse' );
            $self->match_or_die( $ret->[1], qr{\Q$p->{gone}\E.*\Q$p->{shared}\E.*'again rb-resume' again}s, 'naming the one without markers, the one with, and the command' );
            AAPP::Tests::write_text( "$p->{wt}/$p->{shared}", "resolved\n" );
            $self->ok_cmd( 'git', '-C', $p->{wt}, 'rm', '-q', $p->{gone} );
            $ret = $resume->();
            $self->eq_or_die( $ret->[0], 0, 'a file without markers, not staged, still refuses' );
            $self->true_or_die( index( $ret->[1], $p->{shared} ) >= 0 && index( $ret->[1], $p->{gone} ) < 0, 'and only it is named', $ret->[1] );
            $self->ok_cmd( 'git', '-C', $p->{wt}, 'add', $p->{shared} );

            AAPP::Tests::write_text( "$p->{wt}/$p->{file}", "not staged\n" );
            $ret = $resume->();
            $self->eq_or_die( $ret->[0], 0, 'git cannot go on over an unstaged change' );
            $self->match_or_die( $ret->[1], qr{still waits: \S.*mark them as resolved.*'again rb-resume abort'}s, "git's own message and the two commands are given" );
            $self->eq_or_die( $self->lib_call( 'rebase', 'in_progress', $p->{wt} )->{ret}[0], 1, 'and the rebase still waits' );
            $self->ok_cmd( 'git', '-C', $p->{wt}, 'checkout', '-q', '--', $p->{file} );

            $ret = $resume->();
            $self->eq_or_die( "$ret->[0] '$ret->[1]'", "1 ''", 'once staged the rebase ends' );
            on_parent( $self, $p );
            $self->eq_or_die( $self->ok_cmd( 'git', '-C', $p->{wt}, 'symbolic-ref', '--short', 'HEAD' )->{out}, "$p->{branch}\n", 'on its branch' );
            $self->eq_or_die( AAPP::Tests::read_text("$p->{wt}/$p->{shared}"), "resolved\n", 'the resolution is in it' );
            $self->eq_or_die( AAPP::Tests::read_text("$p->{wt}/rb-resume-local.txt"), "local\n", 'the untracked work is back' );
            $self->eq_or_die( AAPP::Tests::read_text("$p->{wt}/$p->{file}"), "one\ntwo\nthree\nlocal\n", 'the unstaged work is back' );
            $self->eq_or_die( scalar( kit_refs( $self, $p->{id} ) ), 0, 'no ref is kept' );
        }
    );
    return 1;
}

sub test_resume_refuses_staged_markers
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $p      = clash_pair( $self, 'staged' );
            my $resume = sub { return $self->lib_call( 'rebase', 'resume', $p->{wt}, $p->{parent}, $p->{id}, "again $p->{id}" )->{ret}; };
            my $tip    = head_of( $self, $p->{wt} );
            rebase_kept( $self, $p );
            $self->ok_cmd( 'git', '-C', $p->{wt}, 'add', '-A' );
            my $ret  = $resume->();
            my $want = join(
                "\n",
                'The rebase in .workspace/rb-staged still has conflict markers in staged files:',
                "     $p->{shared} (lines 2, 19)",
                "   Resolve these files there and 'git add' (or 'git rm') them; do not commit.",
                "   Then run 'again rb-staged' again, or 'again rb-staged abort' to undo the rebase."
            );
            $self->eq_or_die( "$ret->[0] $ret->[1]", "0 $want", 'staged markers refuse, only their file named' );
            $self->eq_or_die( $self->lib_call( 'rebase', 'in_progress', $p->{wt} )->{ret}[0], 1, 'the rebase still waits' );
            $self->eq_or_die( $self->ok_cmd( 'git', 'rev-parse', $p->{branch} )->{out}, "$tip\n", 'the branch is at its tip' );
            AAPP::Tests::write_text( "$p->{wt}/$p->{shared}", "resolved\n" );
            $self->ok_cmd( 'git', '-C', $p->{wt}, 'add', $p->{shared} );
            $ret = $resume->();
            $self->eq_or_die( "$ret->[0] '$ret->[1]'", "1 ''", 'once resolved the rebase ends' );
            on_parent( $self, $p );
        }
    );
    return 1;
}

sub test_give_up_restores_branch_and_work
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $p = clash_pair( $self, 'giveup' );
            AAPP::Tests::write_text( "$p->{wt}/$p->{file}", "one\ntwo\nthree\nlocal\n" );
            my $tip = head_of( $self, $p->{wt} );
            rebase_kept( $self, $p );
            AAPP::Tests::write_text( "$p->{wt}/$p->{shared}", "half resolved\n" );
            my $r = $self->lib_call( 'rebase', 'give_up', $p->{wt}, $p->{id}, "again $p->{id}" );
            $self->eq_or_die( "$r->{ret}[0] '$r->{ret}[1]'", "1 ''", 'give_up succeeds' );
            $self->eq_or_die( $self->lib_call( 'rebase', 'in_progress', $p->{wt} )->{ret}[0], 0, 'no rebase is left in progress' );
            $self->eq_or_die( $self->ok_cmd( 'git', 'rev-parse', $p->{branch} )->{out}, "$tip\n", 'the branch is at its tip' );
            $self->eq_or_die( head_of( $self, $p->{wt} ), $tip, 'and checked out there' );
            $self->eq_or_die( AAPP::Tests::read_text("$p->{wt}/$p->{file}"), "one\ntwo\nthree\nlocal\n", 'the work is back' );
            $self->eq_or_die( scalar( kit_refs( $self, $p->{id} ) ), 0, 'no ref is kept' );
        }
    );
    return 1;
}

sub test_unfinished_rebase_refused
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $p = pair( $self, 'unfinished' );
            commit_in( $self, $p->{pwt}, $p->{file}, "parent's own\n", 'the parent writes the same file' );
            $self->fail_cmd( 'git', '-c', 'core.hooksPath=/dev/null', '-C', $p->{wt}, 'rebase', '-q', $p->{parent} );
            $self->eq_or_die( $self->lib_call( 'rebase', 'in_progress', $p->{wt} )->{ret}[0], 1, 'a stopped rebase is seen' );
            my $r = rebase( $self, $p );
            $self->eq_or_die( $r->{ret}[0], 0, 'rebase_onto refuses' );
            $self->match_or_die( $r->{ret}[1], qr{An unfinished rebase is in}, 'the refusal says why' );
            $self->ok_cmd( 'git', '-C', $p->{wt}, 'rebase', '--abort' );
        }
    );
    return 1;
}

sub test_index_falls_back_to_plain_apply
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $p     = pair( $self, 'index' );
            my $lines = join( '', map {"$_\n"} 1 .. 10 );
            commit_in( $self, $p->{pwt}, 'rb-index-shared.txt', $lines, 'the shared file' );
            $self->ok_cmd( 'git', '-c', 'core.hooksPath=/dev/null', '-C', $p->{wt}, 'rebase', '-q', $p->{parent} );
            commit_in( $self, $p->{pwt}, 'rb-index-shared.txt', $lines =~ s/^2$/TWO/mr, 'the parent changes line 2' );
            AAPP::Tests::write_text( "$p->{wt}/rb-index-shared.txt", $lines =~ s/^5$/FIVE/mr );
            $self->ok_cmd( 'git', '-C', $p->{wt}, 'add', 'rb-index-shared.txt' );
            my $r = rebase( $self, $p );
            $self->eq_or_die( $r->{ret}[0], 1, 'the rebase succeeds' );
            my $text = AAPP::Tests::read_text("$p->{wt}/rb-index-shared.txt");
            $self->true_or_die( $text =~ /^TWO$/m && $text =~ /^FIVE$/m, 'the staged change is back on the rebased file', $text );
            $self->eq_or_die( scalar( kit_refs( $self, $p->{id} ) ), 0, 'no ref is kept' );
            $self->ok_cmd( 'git', '-C', $p->{wt}, 'checkout', '-q', 'HEAD', '--', 'rb-index-shared.txt' );
        }
    );
    return 1;
}

sub test_apply_conflict_keeps_markers_and_ref
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $p = pair( $self, 'apply' );
            commit_in( $self, $p->{pwt}, 'rb-apply-shared.txt', "parent\n", 'the parent adds the shared file' );
            AAPP::Tests::write_text( "$p->{wt}/rb-apply-shared.txt", "mine\n" );
            $self->ok_cmd( 'git', '-C', $p->{wt}, 'add', 'rb-apply-shared.txt' );
            my $r = rebase( $self, $p );
            $self->eq_or_die( $r->{ret}[0], 0, 'a conflicting put-back fails' );
            on_parent( $self, $p );
            $self->match_or_die( $r->{ret}[1], qr{conflicts in rb-apply-shared\.txt.*kept as refs/aapp/stash/rb-apply.*'again rb-apply' again}s, 'the files, the ref and the command are named' );
            $self->match_or_die( AAPP::Tests::read_text("$p->{wt}/rb-apply-shared.txt"), qr/^<{7}/m, 'the conflict markers are on disk' );
            $self->true_or_die( ( grep { $_ eq 'refs/aapp/stash/rb-apply' } kit_refs( $self, $p->{id} ) ) ? 1 : 0, 'the ref is kept' );
            AAPP::Tests::write_text( "$p->{wt}/rb-apply-shared.txt", "resolved\n" );
            $self->eq_or_die( $self->lib_call( 'rebase', 'put_back', $p->{wt}, $p->{id} )->{ret}[0], 1, 'clean-up finishes' );
        }
    );
    return 1;
}

sub test_put_back_after_resolving_finishes
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $p = pair( $self, 'finish' );
            commit_in( $self, $p->{pwt}, 'rb-finish-shared.txt', "parent\n", 'the parent adds the shared file' );
            AAPP::Tests::write_text( "$p->{wt}/rb-finish-shared.txt", "mine\n" );
            $self->ok_cmd( 'git', '-C', $p->{wt}, 'add', 'rb-finish-shared.txt' );
            rebase( $self, $p );
            my $r = $self->lib_call( 'rebase', 'put_back', $p->{wt}, $p->{id}, "again $p->{id}" );
            $self->eq_or_die( $r->{ret}[0], 0, 'a put-back with markers left refuses' );
            $self->match_or_die( $r->{ret}[1], qr{Conflict markers remain in rb-finish-shared\.txt}, 'the file is named' );
            AAPP::Tests::write_text( "$p->{wt}/rb-finish-shared.txt", "resolved\n" );
            $self->eq_or_die( $self->lib_call( 'rebase', 'put_back', $p->{wt}, $p->{id} )->{ret}[0], 1, 'once resolved, put_back finishes' );
            $self->eq_or_die( AAPP::Tests::read_text("$p->{wt}/rb-finish-shared.txt"), "resolved\n", 'the resolution is kept' );
            $self->eq_or_die( $self->ok_cmd( 'git', '-C', $p->{wt}, 'diff', '--name-only', '--diff-filter=U' )->{out}, '', 'no file is left in conflict' );
            $self->true_or_die( stash_list($self) !~ /aapp-rebase-rb-finish-/, 'the stash is dropped', stash_list($self) );
            $self->eq_or_die( scalar( kit_refs( $self, $p->{id} ) ), 0, 'both refs are gone' );
        }
    );
    return 1;
}

sub test_post_rewrite_refusal_names_commit_record
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $p    = pair( $self, 'prref' );
            my $old  = $self->commit_in( $p->{wt}, 'pr.txt', "1\n", 'orig' );
            my ( undef, $old_s ) = AAPP::Git::Refs::short($old);
            my $pf = '.plans/current/P1-prref.md';
            AAPP::Tests::write_text( $pf, join( "\n",
                '# 🗺️ Plan P-1: Prref',
                '* **Plan ID:** P-1',
                '* **Status:** ⚡ In Development',
                "* **Commits:** `$old_s`",
                '<!-- AAPP-PROTOCOL:START v0.9.0 -->',
                '<!-- AAPP-PROTOCOL:END -->',
                '## 6. Change Log',
                '' ) );
            $self->ok_cmd( 'git', '-C', '.plans', 'add', 'current/P1-prref.md' );
            $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'seed P-1', '--no-verify' );
            my $gdir = $self->ok_cmd( 'git', '-C', $p->{wt}, 'rev-parse', '--git-dir' )->{out} =~ s/\s+\z//r;
            $gdir = "$p->{wt}/$gdir" unless File::Spec->file_name_is_absolute($gdir);
            AAPP::Tests::write_text( "$gdir/aapp_active_plan", "P-1\n" );

            AAPP::Tests::write_text( "$p->{wt}/pr.txt", "2\n" );
            $self->ok_cmd( 'git', '-C', $p->{wt}, 'add', 'pr.txt' );
            $self->ok_cmd( 'git', '-C', $p->{wt}, 'commit', '-q', '--amend', '--no-edit', '--no-verify' );
            my $new = $self->ok_cmd( 'git', '-C', $p->{wt}, 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
            my ( undef, $new_s ) = AAPP::Git::Refs::short($new);

            # Dirty plan -> post-rewrite refuses and prints aapp commit record <new_s>
            AAPP::Tests::write_text( $pf, AAPP::Tests::read_text($pf) . "* dirty\n" );
            my $kit = $self->{kit};
            my $res = $self->run_cmd( 'sh', '-c', "cd '$p->{wt}' && printf '%s %s\\n' '$old' '$new' | perl -I'$kit/lib' -MAAPP::Hooks::PostRewrite -e 'exit AAPP::Hooks::PostRewrite->run(\"amend\")'", );
            my $msg = $res->{out} . $res->{err};
            $self->match_or_die( $msg, qr/aapp commit record \Q$new_s\E/, 'dirty refusal names aapp commit record' );
            $self->true_or_die( index( $msg, "set '* **Commits:" ) < 0, 'does not tell user to edit Commits by hand', $msg );
        }
    );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
