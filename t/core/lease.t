package AAPP::T::Core::Lease;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Tests  ();
use AAPP::Pickup ();

# Each test_<name> sub is described by its line in lib/docs/core/lease.md. Run alone: prove -l t/core/lease.t
# The lease table (P-180, AAPP::Lease): a file leased from its first write to its commit, one lock list
# per domain. Each test runs in a project of its own; a "command" is a Perl process on the sandbox kit.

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

our $LEDGER = <<'END';
# Ledger

| # | Note |
| :--- | :--- |
| 1 | first |
END

our $LEASE_FILE  = '.plans/current/P7-fixture.md';
our $LEDGER_FILE = '.plans/LEDGER.md';

# Usage     : project($self)
# Purpose   : An initialised project (hooks off) with the fixture plan and a ledger committed in .plans.
# Returns   : 1
sub project
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    $self->hookless('.plans');
    AAPP::Tests::plan_hand_edit( $LEASE_FILE, $PLAN );
    AAPP::Tests::write_text( $LEDGER_FILE, $LEDGER );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', 'current/P7-fixture.md', 'LEDGER.md' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'test: fixture plan and ledger' );
    return 1;
}

# Usage     : my $text = set_header($field, $value)
# Purpose   : Perl code that sets a doc-header value of the fixture plan through plan_edit.
# Returns   : The code.
sub set_header
{
    my ( $field, $value ) = @_;
    return "(AAPP::Plan::plan_edit('$LEASE_FILE', sub { \$_[0]->set_header('$field', '$value'); 1 }))[0] == RETURN_OK or die \"edit failed\\n\";";
}

sub test_two_writers_land_in_separate_commits
{
    my ($self) = @_;
    project($self);
    my $ready = "$self->{scratch}/first-ready-$$";
    my $first = $self->kit_start( set_header( 'Base', 'first' ) . " open(my \$f, '>', '$ready'); close(\$f); sleep 2; (AAPP::CommitEngine::plans_commit('test: first', 'current/P7-fixture.md'))[0] == RETURN_OK or die \"commit failed\\n\";", $ready );
    my $second = $self->kit_run( set_header( 'Commits', 'second' ) . " (AAPP::CommitEngine::plans_commit('test: second', 'current/P7-fixture.md'))[0] == RETURN_OK or die \"commit failed\\n\";" );
    waitpid( $first, 0 );
    $self->eq_or_die( $? >> 8, 0, 'the first writer commits', AAPP::Tests::read_text("$ready.out") );
    $self->eq_or_die( $second->{exit}, 0, 'the second writer commits after it', $second->{all} );
    $self->true_or_die( index( $second->{all}, 'is held by PID' ) >= 0, 'having waited for the first', $second->{all} );
    my $one = $self->ok_cmd( 'git', '-C', '.plans', 'show', '-U0', '--format=%s', 'HEAD~1' )->{out};
    my $two = $self->ok_cmd( 'git', '-C', '.plans', 'show', '-U0', '--format=%s', 'HEAD' )->{out};
    $self->true_or_die( $one =~ /^test: first/ && $one =~ /\+\* \*\*Base:\*\* first/ && $one !~ /second/, 'the first commit holds only its own change', $one );
    $self->true_or_die( $two =~ /^test: second/ && $two =~ /\+\* \*\*Commits:\*\* second/ && $two !~ /\+.*first/, 'the second commit holds only its own', $two );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('plans') ), 0, 'both locks are released' );
    return 1;
}

sub test_kit_commit_refuses_hand_edit
{
    my ($self) = @_;
    project($self);
    AAPP::Tests::plan_hand_edit( $LEASE_FILE, $PLAN =~ s/- goal/- goal edited by hand/r );
    my $head = $self->plans_head();
    my $r    = $self->kit_run( set_header( 'Base', 'kit' ) . ' ' . AAPP::Tests::plans_commit_code( 'test: kit', 'current/P7-fixture.md' ) );
    $self->true_or_die( $r->{exit} != 0, 'the kit commit is refused', $r->{all} );
    $self->true_or_die( index( $r->{all}, "current/P7-fixture.md has uncommitted edits; commit them with 'aapp plan commit P-7" ) >= 0, 'naming the file and aapp plan commit', $r->{all} );
    $self->eq_or_die( $self->plans_head(), $head, 'nothing committed' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'diff', '--cached', '--name-only' )->{out}, '', 'nothing staged' );
    return 1;
}

sub test_failed_commit_leaves_nothing_staged
{
    my ($self) = @_;
    project($self);
    $self->ok_cmd( 'git', 'config', 'aapp.aiAttribution', 'strict' );
    local @ENV{qw(AAPP_AGENT_NAME AAPP_AGENT_VENDOR AAPP_AGENT_MODEL)};
    my $r = $self->kit_run( set_header( 'Base', 'kit' ) . ' ' . AAPP::Tests::plans_commit_code( 'test: kit', 'current/P7-fixture.md' ) );
    $self->true_or_die( $r->{exit} != 0, 'the commit fails after staging (strict, no identity)', $r->{all} );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'diff', '--cached', '--name-only' )->{out}, '', 'nothing staged' );
    return 1;
}

# Usage     : ledger_hand_edits($self)
# Purpose   : Commits pickup.md with an idea in .plans, then edits the issues ledger, pickup.md and the
#             plans queue by hand.
# Returns   : 1
sub ledger_hand_edits
{
    my ($self) = @_;
    my $idea = '- [ ] ' . AAPP::Pickup::today_utc() . " : Hand idea :  : by hand\n";
    AAPP::Tests::write_text( '.plans/pickup.md', "# 💡 Pickup Queue (Unprocessed Ideas)\n\n" );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', 'pickup.md' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'test: pickup.md', '--no-verify' );
    AAPP::Tests::write_text( '.plans/pickup.md', "# 💡 Pickup Queue (Unprocessed Ideas)\n\n$idea" );
    foreach my $rel ( 'ISSUES.md', 'plans_road_map.md' ) {
        AAPP::Tests::write_text( ".plans/$rel", AAPP::Tests::read_text(".plans/$rel") =~ s/\n/\n\nA note by hand.\n/r );
    }
    return 1;
}

sub test_kit_commit_refuses_hand_edited_ledger
{
    my ($self) = @_;
    project($self);
    ledger_hand_edits($self);
    my $head = $self->plans_head();
    my %hint = (
        'ISSUES.md'         => "commit them with 'aapp issue commit",
        'pickup.md'         => "commit them with 'aapp pickup commit",
        'plans_road_map.md' => "put them back with 'git -C .plans restore -- plans_road_map.md'",
    );
    foreach my $rel ( sort keys %hint ) {
        my $r = $self->kit_run( AAPP::Tests::plans_commit_code( 'test: kit', $rel ) );
        $self->true_or_die( $r->{exit} != 0, "a kit commit of a hand-edited $rel is refused", $r->{all} );
        $self->true_or_die( index( $r->{all}, "$rel has uncommitted edits; $hint{$rel}" ) >= 0, 'naming the file and its channel', $r->{all} );
    }
    $self->eq_or_die( $self->plans_head(), $head, 'nothing committed' );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('ledgers') ), 0, 'no ledger lease is left' );
    return 1;
}

sub test_ledger_hand_edit_passes_its_commit_verb
{
    my ($self) = @_;
    project($self);
    ledger_hand_edits($self);
    foreach my $case ( [ 'issue', 'ISSUES.md' ], [ 'pickup', 'pickup.md' ] ) {
        my ( $verb, $rel ) = @{$case};
        my $r = $self->verb_call( $verb, 'commit', 'hand edit' );
        $self->eq_or_die( $r->{exit}, 0, "aapp $verb commit takes the hand edit", $r->{all} );
        my $show = $self->ok_cmd( 'git', '-C', '.plans', 'show', '--name-only', '--format=%s', 'HEAD' )->{out};
        $self->true_or_die( index( $show, $rel ) >= 0, "its commit holds $rel", $show );
    }
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('ledgers') ), 0, 'no ledger lease is left' );
    return 1;
}

sub test_foreign_write_inside_lease_refused
{
    my ($self) = @_;
    project($self);
    my $r = $self->kit_run(
        set_header( 'Base', 'mine' ) . " open(my \$f, '>>', '$LEASE_FILE'); print {\$f} \"by someone else\\n\"; close(\$f); my (\$rc, \$why) = AAPP::Plan::plan_edit('$LEASE_FILE', sub { \$_[0]->set_header('Commits', 'more'); 1 }); print \"rc=\$rc \$why\\n\";" );
    $self->true_or_die( index( $r->{out}, 'rc=' . AAPP::Constants::RETURN_FAIL() ) >= 0, 'the holder\'s next write is refused', $r->{all} );
    $self->true_or_die( index( $r->{all}, 'P7-fixture.md was changed outside its lock' ) >= 0, 'naming the file', $r->{all} );
    return 1;
}

sub test_end_restores_and_releases
{
    my ($self) = @_;
    project($self);
    my $r = $self->kit_run( set_header( 'Base', 'written' ) . ' die "boom\n";' );
    $self->true_or_die( $r->{exit} != 0, 'the command dies after its write', $r->{all} );
    $self->eq_or_die( AAPP::Tests::read_text($LEASE_FILE), $PLAN, 'the plan is as before the command' );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('plans') ), 0, 'and its lock is released' );
    return 1;
}

# Usage     : killed_writer($self)
# Purpose   : A command that changed the fixture plan and was killed: its change and its lease are left.
# Returns   : 1
sub killed_writer
{
    my ($self) = @_;
    my $ready  = "$self->{scratch}/killed-$$-" . ++$self->{counter};
    my $pid    = $self->kit_start( set_header( 'Base', 'lost' ) . " open(my \$f, '>', '$ready'); close(\$f); sleep 60;", $ready );
    kill( 'KILL', $pid );
    waitpid( $pid, 0 );
    $self->match_or_die( AAPP::Tests::read_text($LEASE_FILE), qr/Base:\*\* lost/, 'the killed command left its change' );
    return 1;
}

sub test_recovery_waits_for_index
{
    my ($self) = @_;
    project($self);
    killed_writer($self);
    my $hold = sub {
        my ( $name, $seconds ) = @_;
        my $ready = "$self->{scratch}/index-$name-$$";
        return $self->kit_start( "(AAPP::Paths::lock_acquire('plans-index'))[0] == RETURN_OK or die; open(my \$f, '>', '$ready'); close(\$f); sleep $seconds; AAPP::Paths::lock_release('plans-index');", $ready );
    };
    my $change = set_header( 'Commits', 'mine' ) . ' ' . AAPP::Tests::plans_commit_code( 'test: mine', 'current/P7-fixture.md' );
    my $holder = $hold->( 'short', 2 );
    my $r      = $self->kit_run($change);
    waitpid( $holder, 0 );
    $self->eq_or_die( $r->{exit}, 0, 'the file is recovered and the commit lands', $r->{all} );
    $self->match_or_die( $r->{all}, qr/index lock is held by PID $holder; waiting.*restored from its last commit/s, 'restored after the index lock is let go' );
    $self->true_or_die( AAPP::Tests::read_text($LEASE_FILE) !~ /Base:\*\* lost/, 'without the lost change' );

    killed_writer($self);
    $self->ok_cmd( 'git', 'config', 'aapp.lockWait', '0' );
    my $head = $self->plans_head();
    $holder = $hold->( 'long', 60 );
    $r      = $self->kit_run($change);
    kill( 'KILL', $holder );
    waitpid( $holder, 0 );
    $self->true_or_die( $r->{exit} != 0, 'at the limit the commit is refused', $r->{all} );
    $self->match_or_die( $r->{all}, qr/could not be restored/, 'the warning says so' );
    $self->match_or_die( $r->{all}, qr/P7-fixture\.md has uncommitted edits/, 'and the gate names the file' );
    $self->true_or_die( $r->{all} !~ /restored from its last commit/, 'nothing says it was restored', $r->{all} );
    $self->eq_or_die( $self->plans_head(), $head, 'nothing is committed' );
    return 1;
}

sub test_forked_child_leaves_parent_leases
{
    my ($self) = @_;
    project($self);
    my $r = $self->kit_run( set_header( 'Base', 'parent' )
            . " my \$pid = fork(); if (!\$pid) { exit 0 } waitpid(\$pid, 0); my \$text = do { local(\@ARGV, \$/) = '$LEASE_FILE'; <> }; my (\$ok) = AAPP::LockBroker::check(AAPP::Lease::lease_list('plans'), '$LEASE_FILE', AAPP::Lease::lease_of('$LEASE_FILE')->{token}); print( (\$text =~ /Base:\\*\\* parent/ ? 'kept' : 'lost') . \" \$ok\\n\" ); AAPP::CommitEngine::plans_commit('test: parent', 'current/P7-fixture.md');" );
    $self->eq_or_die( $r->{out}, "kept 1\n", 'after a child exits normally the parent\'s write and lease stand', $r->{all} );
    return 1;
}

sub test_two_domains_released_by_one_commit
{
    my ($self) = @_;
    project($self);
    my $ledger = "my (\$l_rc, \$e) = AAPP::Lease::lease('ledgers', '$LEDGER_FILE'); \$l_rc == RETURN_OK or die \"no ledger lease\\n\";"
        . " open(my \$f, '>>', '$LEDGER_FILE'); print {\$f} \"| 2 | second |\\n\"; close(\$f); AAPP::Lease::lease_stamp(\$e);";
    my $lists = " my \@n = map { scalar( grep { \$_ ne '' } split(/\\n/, do { local(\@ARGV, \$/) = \".git/aapp-locker/\$_\"; <> }) ) } qw(plans ledgers); print \"held=\@n\\n\";";
    my $r = $self->kit_run( set_header( 'Base', 'both' ) . " $ledger$lists " . AAPP::Tests::plans_commit_code( 'test: both', 'current/P7-fixture.md', 'LEDGER.md' ) );
    $self->eq_or_die( $r->{exit}, 0, 'the plan and the ledger are committed together', $r->{all} );
    $self->true_or_die( index( $r->{out}, "held=1 1\n" ) >= 0, 'each held in its own domain\'s list before the commit', $r->{all} );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('plans') ),   0, 'the plan lease is released' );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('ledgers') ), 0, 'and the ledger lease' );
    my $show = $self->ok_cmd( 'git', '-C', '.plans', 'show', '--name-only', '--format=%s', 'HEAD' )->{out};
    $self->true_or_die( index( $show, 'LEDGER.md' ) >= 0 && index( $show, 'current/P7-fixture.md' ) >= 0, 'one commit holds both', $show );
    return 1;
}

sub test_unknown_domain_dies
{
    my ($self) = @_;
    project($self);
    my $r = $self->kit_run("AAPP::Lease::lease('notes', '$LEDGER_FILE');");
    $self->true_or_die( $r->{exit} != 0 && index( $r->{all}, "unknown lease domain 'notes'" ) >= 0, 'a domain outside the allow-list dies, naming it', $r->{all} );
    $self->eq_or_die( AAPP::Tests::read_text($LEDGER_FILE), $LEDGER, 'the file is untouched' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
