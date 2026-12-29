package AAPP::T::Core::CommitEngine;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path  ();
use POSIX       ();
use Time::HiRes ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::CommitEngine ();
use AAPP::Tests        ();

# Each test_<name> sub is described by its line in lib/docs/core/commit_engine.md. Run alone: prove -l t/core/commit_engine.t
# Each test runs in a project of its own; a "command" is a Perl process on the sandbox kit.

our $PLAN = <<'END';
# 🗺️ Plan P-7: Fixture
* **Created:** 2026-11-01
* **Plan ID:** P-7
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
- goal
END

our $PLAN_REL  = 'current/P7-fixture.md';
our $LOCK_DIR  = '.git/aapp_plans-index.lock';
our $LOCK_NAME = 'plans-index';

# Usage     : project($self)
# Purpose   : An initialised project (hooks off) with the fixture plan and four notes committed in .plans.
# Returns   : 1
sub project
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    AAPP::Tests::plan_hand_edit( ".plans/$PLAN_REL", $PLAN );
    AAPP::Tests::write_text( ".plans/n$_.txt", "start\n" ) foreach 1 .. 4;
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'test: fixture' );
    return 1;
}

# Usage     : git_hook($self, 'post-commit', $shell)
# Purpose   : Makes a shell script the project's one git hook, .plans included. The commits the hook makes
#             itself do not run it again.
# Returns   : 1
sub git_hook
{
    my ( $self, $name, $body ) = @_;
    my $dir = "$self->{scratch}/hooks-$$-$name";
    File::Path::make_path($dir);
    AAPP::Tests::write_text( "$dir/$name", "#!/bin/sh\n[ -n \"\$IN_TEST_HOOK\" ] && exit 0\nexport IN_TEST_HOOK=1\n$body\n" );
    chmod( 0755, "$dir/$name" ) or die "cannot chmod $dir/$name: $!\n";
    $self->ok_cmd( 'git', 'config', 'core.hooksPath', $dir );
    return 1;
}

# Usage     : my $line = shell_command($self, $perl)
# Purpose   : A command of the sandbox kit as a shell line, for a hook's script.
# Returns   : The line.
sub shell_command
{
    my ( $self, $perl ) = @_;
    return join( ' ', map { "'" . s/'/'\\''/gr . "'" } $self->kit_command($perl) );
}

# Usage     : my $perl = note_commit(1, 'test: first')
# Purpose   : Code that changes note <n> and commits it (exit 4 when refused).
# Returns   : The code.
sub note_commit
{
    my ( $n, $subject ) = @_;
    return "my \$f = AAPP::State::plans_root() . '/n$n.txt'; open(my \$o, '>>', \$f) or die; print {\$o} qq($subject\\n); close(\$o); " . AAPP::Tests::plans_commit_code( $subject, "n$n.txt" );
}

# Usage     : my $perl = plan_change('Base', 'one')
# Purpose   : Code that sets a header value of the fixture plan through plan_edit (exit 5 when refused).
# Returns   : The code.
sub plan_change
{
    my ( $field, $value ) = @_;
    return "my (\$e_rc, \$e_why) = AAPP::Plan::plan_edit(AAPP::State::plans_root() . '/$PLAN_REL', sub { \$_[0]->set_header('$field', '$value'); 1 }); if (\$e_rc != RETURN_OK) { print \"\$e_why\\n\"; exit 5 } ";
}

# Usage     : my $pid = hold_index($self, 1.5)
# Purpose   : Starts a command that holds the index lock for the seconds given.
# Returns   : Its PID, once it holds the lock.
sub hold_index
{
    my ( $self, $seconds ) = @_;
    my $ready = "$self->{scratch}/held-$$-" . ++$self->{counter};
    return $self->kit_start( "(AAPP::Paths::lock_acquire('$LOCK_NAME'))[0] == RETURN_OK or die; open(my \$f, '>', '$ready'); close(\$f); select(undef, undef, undef, $seconds); AAPP::Paths::lock_release('$LOCK_NAME');", $ready );
}

# Usage     : my @subjects = subjects($self, 3)
# Purpose   : The subjects of the last <n> commits in .plans, the newest first.
# Returns   : The list.
sub subjects
{
    my ( $self, $n ) = @_;
    return split( /\n/, $self->ok_cmd( 'git', '-C', '.plans', 'log', "-$n", '--format=%s' )->{out} );
}

# Usage     : nothing_left($self, 'after a refusal')
# Purpose   : No index lock, no lease and no staged path is left.
# Returns   : 1
sub nothing_left
{
    my ( $self, $label ) = @_;
    $self->true_or_die( !-e $LOCK_DIR, "$label: the index lock is released" );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('plans') ), 0, "$label: no lease is left" );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'diff', '--cached', '--name-only' )->{out}, '', "$label: nothing is staged" );
    return 1;
}

sub test_parallel_commits_all_land
{
    my ($self) = @_;
    project($self);
    git_hook( $self, 'pre-commit', 'sleep 0.3' );
    my ( %pid, %ready );
    foreach my $n ( 1 .. 4 ) {
        $ready{$n} = "$self->{scratch}/parallel-$$-$n";
        $pid{$n}   = $self->kit_start( "open(my \$r, '>', '$ready{$n}'); close(\$r); " . note_commit( $n, "test: note $n" ), $ready{$n} );
    }
    foreach my $n ( sort keys %pid ) {
        waitpid( $pid{$n}, 0 );
        $self->eq_or_die( $? >> 8, 0, "command $n commits", AAPP::Tests::read_text("$ready{$n}.out") );
    }
    $self->eq_or_die( join( ',', sort( subjects( $self, 4 ) ) ), join( ',', map {"test: note $_"} 1 .. 4 ), 'one commit each' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'log', '-4', '--format=', '--name-only' )->{out} =~ tr/\n//, 4, 'each commit holds its own file' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'status', '--porcelain' )->{out}, '', 'nothing is left staged or changed' );
    nothing_left( $self, 'after four commands' );
    return 1;
}

sub test_held_index_refuses_at_limit
{
    my ($self) = @_;
    project($self);
    $self->ok_cmd( 'git', 'config', 'aapp.lockWait', '0' );
    my $head   = $self->plans_head();
    my $holder = hold_index( $self, 60 );
    my $r      = $self->kit_run( note_commit( 1, 'test: refused' ) );
    kill( 'KILL', $holder );
    waitpid( $holder, 0 );
    $self->eq_or_die( $r->{exit}, 4, 'the commit is refused', $r->{all} );
    $self->match_or_die( $r->{all}, qr/\.plans index lock is still held by process $holder.*aapp\.lockWait/, 'naming the holder and aapp.lockWait' );
    $self->eq_or_die( $self->plans_head(), $head, 'nothing is committed' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'diff', '--cached', '--name-only' )->{out}, '', 'nothing is staged' );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/n1.txt'), "start\ntest: refused\n", 'the edit stays' );
    return 1;
}

sub test_dead_holder_taken_over
{
    my ($self) = @_;
    project($self);
    my $holder = hold_index( $self, 60 );
    kill( 'KILL', $holder );
    waitpid( $holder, 0 );
    $self->true_or_die( -d $LOCK_DIR, 'the dead holder left its lock' );
    my $r = $self->kit_run( note_commit( 1, 'test: taken over' ) );
    $self->eq_or_die( $r->{exit}, 0, 'the commit lands', $r->{all} );
    $self->match_or_die( $r->{all}, qr/holder PID $holder is gone/, 'having taken the lock over' );
    nothing_left( $self, 'after a take-over' );
    return 1;
}

sub test_foreign_index_lock_retried
{
    my ($self) = @_;
    project($self);
    my $lock = $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', '--path-format=absolute', '--git-path', 'index.lock' )->{out} =~ s/\s+\z//r;
    AAPP::Tests::write_text( $lock, '' );
    my $child = fork() // die "cannot fork: $!\n";
    if ( $child == 0 ) {
        Time::HiRes::sleep(1);
        unlink($lock);
        POSIX::_exit(0);
    }
    my $r = $self->kit_run( note_commit( 1, 'test: after git' ) );
    waitpid( $child, 0 );
    $self->eq_or_die( $r->{exit}, 0, "a lock git lets go: the commit lands", $r->{all} );
    AAPP::Tests::write_text( $lock, '' );
    $r = $self->kit_run( note_commit( 2, 'test: refused' ) );
    unlink($lock) or die "the foreign lock is gone: $!\n";
    $self->eq_or_die( $r->{exit}, 4, 'a lock that stays: the commit fails', $r->{all} );
    $self->match_or_die( $r->{all}, qr/still locked after 5 attempts.*index\.lock/s, "with git's message" );
    nothing_left( $self, 'after the failure' );
    return 1;
}

sub test_lock_released_after_failure
{
    my ($self) = @_;
    project($self);
    git_hook( $self, 'pre-commit', "echo 'refused by the hook' >&2; exit 1" );
    my $r = $self->kit_run( note_commit( 1, 'test: refused' ) );
    $self->eq_or_die( $r->{exit}, 4, 'the hook refuses the commit', $r->{all} );
    $self->match_or_die( $r->{all}, qr/refused by the hook/, 'with its message' );
    nothing_left( $self, 'after a refused commit' );
    $r = $self->kit_run("eval { AAPP::CommitEngine::with_plans_index(sub { die qq(boom\\n) }); 1 } and exit 1; print \"passed on: \$@\"; my \@v = AAPP::CommitEngine::with_plans_index(sub { return (RETURN_OK, 'two') }); print \"\$v[1]\\n\";");
    $self->eq_or_die( $r->{out}, "passed on: boom\ntwo\n", 'an error is passed on, and the lock is free for the next call', $r->{all} );
    nothing_left( $self, 'after code that died' );
    return 1;
}

sub test_lease_wait_holds_no_index
{
    my ($self) = @_;
    project($self);
    my ( $one, $two ) = map {"$self->{scratch}/lease-$_-$$"} qw(one two);
    my $holder = $self->kit_start( plan_change( 'Base', 'one' ) . "open(my \$f, '>', '$one'); close(\$f); sleep 3; " . AAPP::Tests::plans_commit_code( 'test: holder', $PLAN_REL ), $one );
    my $waiter = $self->kit_start( "open(my \$f, '>', '$two'); close(\$f); " . plan_change( 'Commits', 'two' ) . AAPP::Tests::plans_commit_code( 'test: waiter', $PLAN_REL ), $two );
    my $r = $self->kit_run( note_commit( 1, 'test: other file' ) );
    $self->eq_or_die( $r->{exit}, 0, 'a third command commits another file', $r->{all} );
    $self->eq_or_die( ( subjects( $self, 1 ) )[0], 'test: other file', 'before the other two' );
    foreach my $pid ( $holder, $waiter ) {
        waitpid( $pid, 0 );
        $self->eq_or_die( $? >> 8, 0, 'the holder and the waiter commit', AAPP::Tests::read_text("$one.out") . AAPP::Tests::read_text("$two.out") );
    }
    $self->eq_or_die( join( ',', subjects( $self, 2 ) ), 'test: waiter,test: holder', 'one after the other' );
    return 1;
}

sub test_unstage
{
    my ($self) = @_;
    project($self);
    my $holder = hold_index( $self, 2 );
    my $start  = Time::HiRes::time();
    my $r      = $self->kit_run('my ($rc, $why) = AAPP::CommitEngine::plans_unstage([]); print "$rc|$why";');
    $self->eq_or_die( $r->{out}, RETURN_OK . '|', 'nothing staged: done', $r->{all} );
    $self->true_or_die( -d $LOCK_DIR && $r->{err} !~ /waiting/, 'at once, the lock still held', $r->{all} );
    AAPP::Tests::write_text( '.plans/n1.txt', "changed\n" );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', 'n1.txt' );
    $r = $self->kit_run("my (\$rc, \$why) = AAPP::CommitEngine::plans_unstage(['n1.txt']); print \"\$rc|\$why\";");
    waitpid( $holder, 0 );
    $self->eq_or_die( $r->{out}, RETURN_OK . '|', 'a staged path is unstaged', $r->{all} );
    $self->true_or_die( Time::HiRes::time() - $start >= 1.8, 'after the holder let go', $r->{all} );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/n1.txt'), "changed\n", 'the edit stays' );
    nothing_left( $self, 'after the unstage' );
    return 1;
}

sub test_post_commit_hook_borrows
{
    my ($self) = @_;
    project($self);
    my $log = "$self->{scratch}/borrow-$$.log";
    git_hook( $self, 'post-commit', '{ ' . shell_command( $self, note_commit( 1, 'test: hook, another file' ) ) . '; echo "one=$?"; '
            . shell_command( $self, plan_change( 'Commits', 'two' ) . AAPP::Tests::plans_commit_code( 'test: hook, the same file', $PLAN_REL ) ) . "; echo \"two=\$?\"; } > '$log' 2>&1" );
    my $r    = $self->kit_run( plan_change( 'Base', 'one' ) . AAPP::Tests::plans_commit_code( 'test: outer', $PLAN_REL ) );
    my $said = AAPP::Tests::read_text($log);
    $self->eq_or_die( $r->{exit}, 0, 'the outer commit lands', $r->{all} );
    $self->match_or_die( $said, qr/^one=0$/m, 'the hook commits another file' );
    $self->match_or_die( $said, qr/^two=0$/m, 'and the file just committed' );
    $self->true_or_die( $said !~ /; waiting [0-9]/, 'without a wait', $said );
    $self->eq_or_die( join( ',', subjects( $self, 3 ) ), 'test: hook, the same file,test: hook, another file,test: outer', 'three commits, in order' );
    my $text = AAPP::Tests::read_text(".plans/$PLAN_REL");
    $self->true_or_die( $text =~ /\*\*Base:\*\* one/ && $text =~ /\*\*Commits:\*\* two/, 'both changes stand', $text );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'status', '--porcelain' )->{out}, '', 'nothing is left changed' );
    nothing_left( $self, 'after the borrowed commits' );
    return 1;
}

sub test_borrower_keeps_lock
{
    my ($self) = @_;
    project($self);
    my $ready = "$self->{scratch}/keeps-$$";
    git_hook( $self, 'post-commit', "[ -e '$ready' ] && exit 0; " . shell_command( $self, note_commit( 1, 'test: hook' ) ) . " > /dev/null 2>&1; : > '$ready'; sleep 1.5" );
    my $outer = $self->kit_start( note_commit( 2, 'test: outer' ), $ready );
    my $r     = $self->kit_run( note_commit( 3, 'test: third' ) );
    waitpid( $outer, 0 );
    $self->eq_or_die( $? >> 8, 0, 'the outer command commits', AAPP::Tests::read_text("$ready.out") );
    $self->eq_or_die( $r->{exit}, 0, 'the third command commits', $r->{all} );
    $self->match_or_die( $r->{all}, qr/lock is held by PID $outer; waiting/, 'having waited for the lender' );
    $self->eq_or_die( join( ',', subjects( $self, 3 ) ), 'test: third,test: hook,test: outer', 'the third comes last' );
    return 1;
}

sub test_background_child_queues
{
    my ($self) = @_;
    project($self);
    my $log = "$self->{scratch}/background-$$.log";
    git_hook( $self, 'post-commit', '( sleep 1.5; ' . shell_command( $self, note_commit( 1, 'test: background' ) ) . "; echo \"exit=\$?\" ) > '$log' 2>&1 < /dev/null &" );
    my $r = $self->kit_run( note_commit( 2, 'test: outer' ) );
    $self->eq_or_die( $r->{exit}, 0, 'the outer command commits', $r->{all} );
    my $holder = hold_index( $self, 3 );
    my $until  = Time::HiRes::time() + 20;
    Time::HiRes::sleep(0.1) while AAPP::Tests::read_text($log) !~ /^exit=/m && Time::HiRes::time() < $until;
    waitpid( $holder, 0 );
    my $said = AAPP::Tests::read_text($log);
    $self->match_or_die( $said, qr/^exit=0$/m, 'the background command commits' );
    $self->match_or_die( $said, qr/lock is held by PID $holder; waiting/, 'having queued behind another holder' );
    $self->eq_or_die( ( subjects( $self, 1 ) )[0], 'test: background', 'its commit is there' );
    nothing_left( $self, 'after the background command' );
    return 1;
}

sub test_borrower_never_waits
{
    my ($self) = @_;
    project($self);
    my ( $ready, $go, $log ) = map {"$self->{scratch}/never-$_-$$"} qw(ready go log);
    git_hook( $self, 'post-commit', "[ -e '$go' ] && exit 0; : > '$go'; sleep 1; " . shell_command( $self, plan_change( 'Commits', 'hook' ) ) . " > '$log' 2>&1; echo \"exit=\$?\" >> '$log'" );
    my $second = $self->kit_start( plan_change( 'Base', 'second' ) . "open(my \$f, '>', '$ready'); close(\$f); select(undef, undef, undef, 0.05) while !-e '$go'; " . AAPP::Tests::plans_commit_code( 'test: second', $PLAN_REL ), $ready );
    my $r = $self->kit_run( note_commit( 1, 'test: outer' ) );
    waitpid( $second, 0 );
    my $status = $? >> 8;
    my $said   = AAPP::Tests::read_text($log);
    $self->match_or_die( $said, qr/^exit=5$/m, "the hook's command is refused" );
    $self->match_or_die( $said, qr/is held by PID $second .*git hook of a \.plans commit/, 'naming the holder and why it does not wait' );
    $self->true_or_die( $said !~ /; waiting [0-9]/, 'at once', $said );
    $self->eq_or_die( $r->{exit}, 0, 'the outer command commits', $r->{all} );
    $self->eq_or_die( $status, 0, 'the second command commits', AAPP::Tests::read_text("$ready.out") );
    $self->eq_or_die( join( ',', subjects( $self, 2 ) ), 'test: second,test: outer', 'in turn' );
    return 1;
}

sub test_pre_commit_nested_commit
{
    my ($self) = @_;
    project($self);
    my $log = "$self->{scratch}/pre-$$.log";
    git_hook( $self, 'pre-commit', shell_command( $self, note_commit( 1, 'test: hook' ) ) . " > '$log' 2>&1; echo \"exit=\$?\" >> '$log'; exit 0" );
    my $r = $self->kit_run( plan_change( 'Base', 'one' ) . AAPP::Tests::plans_commit_code( 'test: outer', $PLAN_REL ) );
    $self->match_or_die( AAPP::Tests::read_text($log), qr/^exit=0$/m, "the hook's commit lands" );
    $self->eq_or_die( $r->{exit}, 4, 'git refuses the outer commit', $r->{all} );
    $self->match_or_die( $r->{all}, qr/cannot lock ref 'HEAD'/, "with git's message" );
    $self->eq_or_die( ( subjects( $self, 1 ) )[0], 'test: hook', "the hook's commit stays" );
    $self->true_or_die( !-e $LOCK_DIR && !AAPP::Tests::lock_lines('plans'), 'no index lock and no lease is left' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'diff', '--cached', '--name-only' )->{out}, "n1.txt\n", "git leaves the hook's file staged, the outer commit's not" );
    $self->ok_cmd( 'git', '-C', '.plans', 'reset', '-q' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'status', '--porcelain' )->{out}, '', 'a reset of the index puts that right, nothing lost' );
    return 1;
}

sub test_plain_git_in_hook
{
    my ($self) = @_;
    project($self);
    git_hook( $self, 'post-commit', 'echo plain >> n1.txt; git commit -qm "test: plain" -- n1.txt' );
    my $r = $self->kit_run( note_commit( 2, 'test: outer' ) );
    $self->eq_or_die( $r->{exit}, 0, 'the outer command commits', $r->{all} );
    $self->eq_or_die( join( ',', subjects( $self, 2 ) ), 'test: plain,test: outer', 'a plain git commit in the hook lands' );
    nothing_left( $self, 'after a plain commit' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
