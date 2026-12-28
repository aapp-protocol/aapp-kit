package AAPP::T::Verb::Amend;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc::Plan ();
use AAPP::JSON      ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/amend.md. Run alone: perl -Ilib t/verb/amend.t

# The ledgers of the fixture.
my $SOLO  = '.plans/current/P1-solo.md';
my $GROUP = '.plans/current/P10-group.md';
my $M1    = '.plans/current/P2-m1.md';

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    return 1;
}

# Usage     : seed_solo_and_group($self [, steps => [@lines]])
# Purpose   : A lone plan P-1 and group P-10 with members P-2 and P-3, each in development; P-1, P-2 and
#             P-3 in their own worktrees, bound there. Steps given: P-1's §3 lines and a recorded commit.
# Returns   : 1
sub seed_solo_and_group
{
    my ( $self, %opt ) = @_;
    my $radius = sub {
        my ( $path, $why ) = @_;
        return [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => $path, why => $why } ) ];
    };
    my @dev = ( 'Target Issue' => 'none' );
    AAPP::Tests::plan_write( $SOLO,
        AAPP::Tests::plan_fixture(
            'Plan P-1: Solo',
            [ @dev, 'Plan ID' => 'P-1', Status => '⚡ In Development', Base => 'main', ( $opt{steps} ? ( Commits => '`abc1234`' ) : () ) ],
            [ 'Technical Blueprint', 'Solo text.' ],
            ( $opt{steps} ? [ 'Implementation Steps', @{ $opt{steps} } ] : () ),
            $radius->( 'src/a.py', 'owned' )
        )
    );
    AAPP::Tests::plan_write(
        $GROUP,
        AAPP::Tests::plan_fixture(
            'Group Plan P-10: Group',
            [ 'Plan ID' => 'P-10', Status => '⚡ In Development', Base => 'main', 'Feature Branch' => 'feature/group-10', Members => 'P-2, P-3' ],
            [ 'Technical Blueprint',       'Group blueprint.' ],
            [ '## Architecture & Codemap', '### Shared Decisions', 'Original shared decision.', '### ARCHITECTURE.md' ],
            [ '## 📋 Amendments Ledger',   '### Requests', '### Decisions' ]
        )
    );
    foreach my $m ( [ 2, 'P2-m1', 'Member One', 'src/m1.py', 'member 1' ], [ 3, 'P3-m2', 'Member Two', 'src/m2.py', 'member 2' ] ) {
        AAPP::Tests::plan_write( ".plans/current/$m->[1].md",
            AAPP::Tests::plan_fixture( "Plan P-$m->[0]: $m->[2]", [ @dev, 'Plan ID' => "P-$m->[0]", Status => '⚡ In Development', Base => 'feature/group-10', Group => 'P-10' ], $radius->( $m->[3], $m->[4] ) ) );
    }
    $self->git_or_die(
        'stage seed',
        AAPP::Git::Index::stage( [ 'current/P1-solo.md', 'current/P10-group.md', 'current/P2-m1.md', 'current/P3-m2.md' ], { dir => '.plans' } )
    );
    $self->git_or_die( 'commit seed', AAPP::Git::Index::commit( 'plan(draft): seed amend fixture', { dir => '.plans', hooks => 0 } ) );

    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P1', AAPP::Git::Worktree::worktree_add( '.workspace/P1', 'plan/P1-solo', { base => 'HEAD' } ) );
    my ( undef, $gd1 ) = AAPP::Git::git_dir( { dir => '.workspace/P1' } );
    AAPP::Tests::write_text( "$gd1/aapp_active_plan", "P-1\n" );

    $self->ok_cmd( 'git', 'branch', 'feature/group-10', 'HEAD' );
    $self->git_or_die( 'wt P2', AAPP::Git::Worktree::worktree_add( '.workspace/P2', 'plan/P2-m1', { base => 'feature/group-10' } ) );
    my ( undef, $gd2 ) = AAPP::Git::git_dir( { dir => '.workspace/P2' } );
    AAPP::Tests::write_text( "$gd2/aapp_active_plan", "P-2\n" );

    $self->git_or_die( 'wt P3', AAPP::Git::Worktree::worktree_add( '.workspace/P3', 'plan/P3-m2', { base => 'feature/group-10' } ) );
    my ( undef, $gd3 ) = AAPP::Git::git_dir( { dir => '.workspace/P3' } );
    AAPP::Tests::write_text( "$gd3/aapp_active_plan", "P-3\n" );
    return 1;
}

# Usage     : my $r = amend_in($self, '.workspace/P2', 'request', 'P-2', ...)  /  amend_in($self, '.', ...)
# Purpose   : 'aapp amend …' run from a checkout.
# Returns   : The call's result, with 'all' (stdout and stderr together).
sub amend_in
{
    my ( $self, $dir, @args ) = @_;
    my $opt = ref( $args[0] ) eq 'HASH' ? shift(@args) : {};
    my $r   = $self->in_dir( $dir, sub { return $self->verb_call( $opt, 'amend', @args ); } );
    $r->{all} = $r->{out} . $r->{err};
    return $r;
}

# Usage     : ok_call($self, $r, 'what it did')
# Purpose   : Dies naming the call's output when it did not exit 0.
# Returns   : The result.
sub ok_call
{
    my ( $self, $r, $what ) = @_;
    $self->eq_or_die( $r->{exit}, 0, "$what: " . ( $r->{all} // $r->{out} . $r->{err} ) );
    return $r;
}

# Usage     : my $state = request_state($file, 2)
# Purpose   : The state of request R<n> in a plan, read through its parser.
# Returns   : The state; '' when the plan has no such request.
sub request_state
{
    my ( $file, $n ) = @_;
    my ($r) = grep { $_->{n} == $n } AAPP::Tests::plan_entries( $file, 'request' );
    return $r ? $r->{state} : '';
}

# Usage     : my $sha = plans_head($self)
# Purpose   : The plans worktree's HEAD, to show a refusal committed nothing.
# Returns   : The hash.
sub plans_head
{
    my ($self) = @_;
    return $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
}

sub test_amend_refusals
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $before = plans_head($self);
    foreach my $args (
        [ 'bogus', 'P-1' ],
        [ 'request', 'P-10', 'file', 'src/x.py', 'a group writes no code' ],
        [ 'request', 'P-1', 'heading', 'Shared Decisions', 'no group' ],
        [ 'deviation', 'P-1', 'file', 'src/other.py', 'outside file' ],
        [ 'request', 'P-2', 'file', 'src/x.py', 'from P-1 checkout' ],
        [ 'request', 'P-1', 'file', 'src/a.py', 'already mine' ],
    ) {
        my $r = amend_in( $self, '.workspace/P1', @$args );
        $self->true_or_die( $r->{exit} != 0, "amend @$args refused", $r->{all} );
    }
    my $bad_cfg = amend_in( $self, '.workspace/P1', { config => { 'aapp.amendmentApprovalRequired' => 'maybe' } }, 'request', 'P-1', 'file', 'src/b.py', 'need b' );
    $self->true_or_die( $bad_cfg->{exit} != 0, 'invalid aapp.amendmentApprovalRequired refused' );
    $self->match_or_die( $bad_cfg->{all}, qr/amendmentApprovalRequired/, 'names config key' );
    $self->eq_or_die( plans_head($self), $before, 'nothing committed' );
    return 1;
}

sub test_amend_deviation_and_solo_requests
{
    my ($self) = @_;
    seed_solo_and_group($self);
    ok_call( $self, amend_in( $self, '.workspace/P1', 'deviation', 'P-1', 'file', 'src/a.py', 'adjusted helper' ), 'deviation succeeds' );
    my ($dev1) = grep { $_->{n} == 1 } AAPP::Tests::plan_entries( $SOLO, 'deviation' );
    $self->eq_or_die( $dev1 ? "$dev1->{path} · $dev1->{why}" : '', 'src/a.py · adjusted helper', 'DEV-1 logged' );

    ok_call( $self, amend_in( $self, '.workspace/P1', 'request', 'P-1', 'file', 'src/b.py', 'need b' ), 'solo request R1 succeeds' );
    ok_call( $self, amend_in( $self, '.', 'refuse', 'P-1', '1', 'not needed' ), 'refuse R1 succeeds' );
    $self->eq_or_die( request_state( $SOLO, 1 ), 'refused: not needed', 'R1 marked refused' );

    ok_call( $self, amend_in( $self, '.workspace/P1', { config => { 'aapp.amendmentApprovalRequired' => 'false' } }, 'request', 'P-1', 'file', 'src/c.py', 'auto c' ), 'auto-approved R2 succeeds' );
    $self->eq_or_die( request_state( $SOLO, 2 ), 'approved (auto)', 'R2 approved (auto)' );

    my $st = ok_call( $self, amend_in( $self, '.', 'status', 'P-1', 'json' ), 'status json succeeds' );
    $self->true_or_die( AAPP::Tests::json_holds( $st->{out}, '"id": "P-1"' ), 'status json carries plan id', $st->{out} );
    return 1;
}

sub test_withdraw_deviation
{
    my ($self) = @_;
    seed_solo_and_group($self);
    ok_call( $self, amend_in( $self, '.workspace/P1', 'deviation', 'P-1', 'file', 'src/a.py', 'adjusted helper' ), 'DEV-1 logged' );
    ok_call( $self, amend_in( $self, '.workspace/P1', 'deviation', 'P-1', 'kept the old name' ), 'DEV-2 logged' );
    my $r = ok_call( $self, amend_in( $self, '.workspace/P1', 'withdraw', 'P-1', 'DEV-1', 'obsolete' ), 'DEV-1 withdrawn' );
    my %dev = map { $_->{n} => $_ } AAPP::Tests::plan_entries( $SOLO, 'deviation' );
    $self->eq_or_die( "$dev{1}{path} · $dev{1}{why} — $dev{1}{state}", 'src/a.py · adjusted helper — withdrawn: obsolete', 'the line stays, its state written' );
    $self->eq_or_die( $dev{2}{state}, '', 'DEV-2 stays in force' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out} =~ s/\s+\z//r, 'amend(withdraw): P-1 DEV-1', 'the commit subject' );
    $self->event_or_die( $r, 'amend', 'withdraw', plan_id => 'P-1', ledger => 'P-1', record => 'deviation', record_id => 'DEV-1', reason => 'obsolete', file => 'src/a.py' );
    my $st = ok_call( $self, amend_in( $self, '.', 'status', 'P-1' ), 'status' );
    $self->true_or_die( index( $st->{out}, '  DEV-1 ' ) >= 0 && index( $st->{out}, 'adjusted helper — withdrawn: obsolete' ) >= 0, 'status shows the withdrawn deviation with its state', $st->{out} );
    my ( undef, $doc ) = AAPP::JSON::decode( ok_call( $self, amend_in( $self, '.', 'status', 'P-1', 'json' ), 'status json' )->{out} );
    $self->eq_or_die( join( ';', map {"$_->{n}|$_->{path}|$_->{state}"} @{ $doc->{deviations} // [] } ), '1|src/a.py|withdrawn: obsolete;2||', 'status json lists each deviation with its state' );

    AAPP::Tests::plan_set( $SOLO, Status => '🏁 Implemented' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'P-1 implemented' );
    ok_call( $self, amend_in( $self, '.workspace/P1', 'withdraw', '1', 'dev-2', 'rejected' ), 'an implemented plan withdraws one, by its bare plan number, any case' );
    my ($d2) = grep { $_->{n} == 2 } AAPP::Tests::plan_entries( $SOLO, 'deviation' );
    $self->eq_or_die( $d2->{state}, 'withdrawn: rejected', 'DEV-2 withdrawn' );

    ok_call( $self, amend_in( $self, '.workspace/P2', 'deviation', 'P-2', 'member departs' ), 'a member logs DEV-1' );
    ok_call( $self, amend_in( $self, '.workspace/P2', 'withdraw', 'P-2', 'DEV-1', 'undone' ), 'a member withdraws it' );
    my ($m1) = AAPP::Tests::plan_entries( $M1, 'deviation' );
    $self->eq_or_die( $m1->{state}, 'withdrawn: undone', "in the member's own amendments, not the group ledger" );
    return 1;
}

sub test_deviation_closes_task
{
    my ($self) = @_;
    seed_solo_and_group( $self, steps => [ '- [x] Task 1.1: done.', '- [ ] Task 1.2: dropped.', '- [ ] Task 1.3: kept.' ] );
    my $before = plans_head($self);
    my @cases  = (
        [ 'an unknown task', [ 'task', '9.9', 'why' ], 'P-1 has no §3 task 9.9' ],
        [ 'a ticked task',   [ 'task', '1.1', 'why' ], 'Task 1.1 of P-1 is closed' ],
        [ 'no task number',  [ 'task', 'x',   'why' ], "'x' names no task" ],
    );
    foreach my $case (@cases) {
        my ( $what, $args, $says ) = @{$case};
        my $r = amend_in( $self, '.workspace/P1', 'deviation', 'P-1', @{$args} );
        $self->true_or_die( $r->{exit} != 0 && index( $r->{all}, $says ) >= 0, "$what is refused", $r->{all} );
    }
    $self->eq_or_die( plans_head($self), $before, 'no refusal committed' );
    $self->eq_or_die( scalar( AAPP::Tests::plan_entries( $SOLO, 'deviation' ) ), 0, 'no deviation written' );

    my $r = ok_call( $self, amend_in( $self, '.workspace/P1', 'deviation', 'P-1', 'task', '1.2', 'not needed' ), 'DEV-1 closes task 1.2' );
    $self->true_or_die( index( $r->{all}, 'task 1.2 closed' ) >= 0, 'the message names the task', $r->{all} );
    $self->true_or_die( AAPP::Tests::plan_text($SOLO) =~ /^- \[-\] Task 1\.2: dropped\. \(DEV-1\)$/m, 'the task line is dropped, naming DEV-1', AAPP::Tests::plan_text($SOLO) );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'rev-list', '--count', "$before..HEAD" )->{out} =~ s/\s+\z//r, '1', 'one commit' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out} =~ s/\s+\z//r, 'amend(deviation): P-1 DEV-1', 'the commit subject' );
    $self->eq_or_die( AAPP::Tests::plan_value( $SOLO, 'Status' ), '⚡ In Development', 'a task stays open: still in development' );
    my $again = amend_in( $self, '.workspace/P1', 'deviation', 'P-1', 'task', '1.2', 'twice' );
    $self->true_or_die( $again->{exit} != 0 && index( $again->{all}, 'Task 1.2 of P-1 is closed' ) >= 0, 'a dropped task is refused', $again->{all} );

    my $last = ok_call( $self, amend_in( $self, '.workspace/P1', 'deviation', 'P-1', 'task', '1.3', 'out of scope' ), 'DEV-2 closes the last task' );
    $self->eq_or_die( AAPP::Tests::plan_value( $SOLO, 'Status' ), '🏁 Implemented', 'the last task closed turns the plan Implemented' );
    $self->true_or_die( index( $last->{all}, 'P-1 is now 🏁 Implemented' ) >= 0, 'the message names the switch', $last->{all} );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'status', '--porcelain' )->{out}, '', 'the switch is in the commit' );
    return 1;
}

sub test_deviation_refuses_last_task_uncommitted
{
    my ($self) = @_;
    seed_solo_and_group( $self, steps => [ '- [ ] Task 1.1: dropped.', '- [ ] Task 1.2: dropped too.' ] );
    File::Path::make_path('.workspace/P1/src');
    AAPP::Tests::write_text( '.workspace/P1/src/a.py', "a=1\n" );
    ok_call( $self, amend_in( $self, '.workspace/P1', 'deviation', 'P-1', 'task', '1.1', 'not needed' ), 'a task closed with another open' );
    my $before = plans_head($self);
    my $r = amend_in( $self, '.workspace/P1', 'deviation', 'P-1', 'task', '1.2', 'not needed' );
    $self->true_or_die( $r->{exit} != 0, 'closing the last task is refused', $r->{all} );
    $self->match_or_die( $r->{all}, qr{P-1 has uncommitted work.*src/a\.py}s, 'the reason and the file' );
    $self->eq_or_die( plans_head($self), $before, 'nothing committed' );
    $self->eq_or_die( scalar( AAPP::Tests::plan_entries( $SOLO, 'deviation' ) ), 1, 'no second deviation written' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'status', '--porcelain' )->{out}, '', 'the plan file unchanged' );
    ok_call( $self, amend_in( $self, '.workspace/P1', 'deviation', 'P-1', 'a plain departure' ), 'a deviation closing no task is logged' );
    $self->ok_cmd( 'git', '-C', '.workspace/P1', 'add', 'src/a.py' );
    $self->ok_cmd( 'git', '-C', '.workspace/P1', 'commit', '-qm', 'feat: a', '--no-verify' );
    ok_call( $self, amend_in( $self, '.workspace/P1', 'deviation', 'P-1', 'task', '1.2', 'not needed' ), 'the same deviation after the commit' );
    $self->eq_or_die( AAPP::Tests::plan_value( $SOLO, 'Status' ), '🏁 Implemented', 'turns the plan implemented' );
    return 1;
}

sub test_withdraw_reopens_task
{
    my ($self) = @_;
    seed_solo_and_group( $self, steps => [ '- [ ] Task 1.1: dropped.', '- [ ] Task 1.2: dropped too.' ] );
    ok_call( $self, amend_in( $self, '.workspace/P1', 'deviation', 'P-1', 'task', '1.1', 'not needed' ), 'DEV-1 closes task 1.1' );
    ok_call( $self, amend_in( $self, '.workspace/P1', 'deviation', 'P-1', 'task', '1.2', 'not needed' ), 'DEV-2 closes task 1.2' );
    $self->eq_or_die( AAPP::Tests::plan_value( $SOLO, 'Status' ), '🏁 Implemented', 'every task closed: Implemented' );
    my $r = ok_call( $self, amend_in( $self, '.workspace/P1', 'withdraw', 'P-1', 'DEV-2', 'needed after all' ), 'DEV-2 withdrawn' );
    my $text = AAPP::Tests::plan_text($SOLO);
    $self->true_or_die( $text =~ /^- \[ \] Task 1\.2: dropped too\.$/m, 'task 1.2 open again, its DEV mark gone', $text );
    $self->true_or_die( $text =~ /^- \[-\] Task 1\.1: dropped\. \(DEV-1\)$/m, 'task 1.1 stays closed', $text );
    $self->eq_or_die( AAPP::Tests::plan_value( $SOLO, 'Status' ), '⚡ In Development', 'the plan is back in development' );
    $self->true_or_die( index( $r->{all}, 'task 1.2 reopened' ) >= 0 && index( $r->{all}, 'P-1 is back ⚡ In Development' ) >= 0, 'the message names the task and the switch', $r->{all} );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'status', '--porcelain' )->{out}, '', 'one commit carries it all' );
    return 1;
}

sub test_withdraw_deviation_refusals
{
    my ($self) = @_;
    seed_archived($self);
    ok_call( $self, amend_in( $self, '.workspace/P1', 'deviation', 'P-1', 'adjusted helper' ), 'DEV-1 logged' );
    ok_call( $self, amend_in( $self, '.workspace/P1', 'deviation', 'P-1', 'second' ), 'DEV-2 logged' );
    ok_call( $self, amend_in( $self, '.workspace/P1', 'withdraw', 'P-1', 'DEV-2', 'gone' ), 'DEV-2 withdrawn' );
    ok_call( $self, amend_in( $self, '.workspace/P1', 'request', 'P-1', 'file', 'src/b.py', 'need b' ), 'R1 beside DEV-1' );
    my $before = plans_head($self);
    my @cases  = (
        [ 'a bare number',         '.workspace/P1', [ 'P-1',   '1',     'why' ],  "'1' names no line: withdraw takes R<n>, DEV-<n>" ],
        [ 'an unknown deviation',  '.workspace/P1', [ 'P-1',   'DEV-9', 'why' ],  'has no deviation DEV-9' ],
        [ 'one already withdrawn', '.workspace/P1', [ 'P-1',   'DEV-2', 'again' ], 'only a deviation in force' ],
        [ 'another checkout',      '.',             [ 'P-1',   'DEV-1', 'why' ],  'the checkout whose active plan is P-1' ],
        [ 'no reason',             '.workspace/P1', [ 'P-1',   'DEV-1' ],         'takes one text' ],
        [ 'an archived plan',      '.',             [ 'P-152', 'DEV-1', 'why' ],  "a done plan's deviations stay as they are" ],
    );
    foreach my $case (@cases) {
        my ( $what, $dir, $args, $says ) = @{$case};
        my $r = amend_in( $self, $dir, 'withdraw', @{$args} );
        $self->true_or_die( $r->{exit} != 0 && index( $r->{all}, $says ) >= 0, "$what is refused", $r->{all} );
    }
    $self->eq_or_die( plans_head($self), $before, 'no refusal committed' );
    $self->eq_or_die( request_state( $SOLO, 1 ), 'pending', 'R1 untouched by the bare number' );
    AAPP::Tests::plan_set( $SOLO, Status => '🔷 Frozen' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'P-1 frozen' );
    $before = plans_head($self);
    my $frozen = amend_in( $self, '.workspace/P1', 'withdraw', 'P-1', 'DEV-1', 'why' );
    $self->true_or_die( $frozen->{exit} != 0 && index( $frozen->{all}, 'not ⚡ In Development' ) >= 0, 'any other status is refused', $frozen->{all} );
    $self->eq_or_die( plans_head($self), $before, 'nothing committed' );
    my ($d1) = grep { $_->{n} == 1 } AAPP::Tests::plan_entries( $SOLO, 'deviation' );
    $self->eq_or_die( $d1->{state}, '', 'DEV-1 stays in force' );
    return 1;
}

sub test_amend_group_requests_decisions_and_waits_for
{
    my ($self) = @_;
    seed_solo_and_group($self);
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/m2.py', 'touch m2' ), 'request for a held file recorded' );
    my $app_held = amend_in( $self, '.', 'approve', 'P-10', '1' );
    $self->true_or_die( $app_held->{exit} != 0, 'approve refuses held file' );
    $self->match_or_die( $app_held->{all}, qr/P-3/, 'names holding plan P-3' );

    my $st = amend_in( $self, '.', 'status', 'P-10', 'json' );
    $self->match_or_die( $st->{out}, qr/P-3/, 'status json reports waits_for P-3' );

    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'heading', 'Shared Decisions', 'update shared' ), 'heading request R2 succeeds' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '2' ), 'approve heading R2 succeeds' );
    AAPP::Tests::plan_change( $GROUP, sub { return $_[0]->replace_line( 'Original shared decision.', 'Updated shared decision.' ); } );
    ok_call( $self, amend_in( $self, '.workspace/P2', 'decision', 'P-2', '2', 'aligned shared design' ), 'decision D1 commits' );
    my ($d1) = grep { $_->{k} == 1 } AAPP::Tests::plan_entries( $GROUP, 'decision' );
    $self->eq_or_die( $d1 ? "$d1->{heading} · R$d1->{r} · $d1->{reason}" : '', 'Shared Decisions · R2 · aligned shared design', 'D1 recorded' );
    $self->eq_or_die( request_state( $GROUP, 2 ), 'applied', 'R2 marked applied' );

    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/z.py', 'need z' ), 'R3 recorded' );
    ok_call( $self, amend_in( $self, '.', 'refuse', 'P-10', '3', 'not this way' ), 'R3 refused' );
    $self->eq_or_die( request_state( $GROUP, 3 ), 'refused: not this way', 'R3 marked refused' );
    return 1;
}

sub test_amend_decision_stamps_its_section
{
    my ($self) = @_;
    seed_solo_and_group($self);
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'heading', '## Décision Module 🧩', 'new module' ), 'heading request R1 succeeds' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '1' ), 'approve R1 succeeds' );
    my $fence = join( "\n", '### ARCHITECTURE.md', '````markdown', '## Décision Module 🧩', 'Module text.', '````' );
    AAPP::Tests::plan_change( $GROUP, sub { return $_[0]->replace_line( '### ARCHITECTURE.md', $fence ); } );
    my $dec = ok_call( $self, amend_in( $self, '.workspace/P2', 'decision', 'P-2', '1', 'new module' ), 'decision D1 commits' );
    $self->true_or_die( index( $dec->{err}, 'Wide character' ) < 0, 'no Wide character warning', $dec->{err} );
    my ( undef, $committed ) = AAPP::Git::History::show_many( ['HEAD:current/P10-group.md'], { dir => '.plans' } );
    $self->match_or_die( $committed->{'HEAD:current/P10-group.md'} // '', qr/^<!-- aapp-base: new -->\n````markdown\n## Décision Module 🧩$/m,
        'the committed section carries its base line' );
    $self->eq_or_die( $self->verb_call( 'active', 'P-10' )->{exit}, 0, 'bind checkout to group P-10' );
    ok_call( $self, amend_in( $self, '.', 'request', 'P-10', 'heading', 'Shared Decisions', 'update shared' ), 'heading request from group checkout succeeds' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '2' ), 'approve R2' );
    AAPP::Tests::plan_change( $GROUP, sub { return $_[0]->replace_line( 'Original shared decision.', 'Group updated.' ); } );
    ok_call( $self, amend_in( $self, '.', 'decision', 'P-10', '2', 'sync shared' ), 'decision D2 from group checkout commits' );
    return 1;
}

sub test_amend_withdraw_requests
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $p2 = sub { my ( $action, @rest ) = @_; return amend_in( $self, '.workspace/P2', $action, 'P-2', @rest ); };

    ok_call( $self, $p2->( 'request', 'heading', 'Shared Decisions', 'fix shared' ), 'heading request R1' );
    ok_call( $self, $p2->( 'withdraw', 'R1', 'not needed' ), 'the requester withdraws pending R1' );
    $self->eq_or_die( request_state( $GROUP, 1 ), 'closed · withdrawn: not needed', 'R1 withdrawn with its reason' );

    ok_call( $self, $p2->( 'request', 'file', 'src/x.py', 'need x' ), 'file request R2' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '2' ), 'approve R2' );
    my $other = amend_in( $self, '.workspace/P3', 'withdraw', 'P-3', 'R2', 'mine now' );
    $self->true_or_die( $other->{exit} != 0 && index( $other->{all}, 'P-2 withdraws it' ) >= 0, "another member cannot withdraw P-2's request", $other->{all} );
    ok_call( $self, $p2->( 'withdraw', 'R2', 'done otherwise' ), 'the requester withdraws approved R2' );
    $self->eq_or_die( request_state( $GROUP, 2 ), 'closed · withdrawn: done otherwise', 'R2 withdrawn' );

    ok_call( $self, $p2->( 'request', 'file', 'src/land.py', 'land-now', 'land it' ), 'land-now request R3' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '3', 'land-now' ), 'approve R3 land-now' );
    $self->true_or_die( -f '.plans/current/amend-P10-R3.md' && -d '.workspace/amend-P10-R3', 'R3 mini plan opened' );
    ok_call( $self, $p2->( 'withdraw', 'r3', 'not landing' ), 'withdraw r3' );
    $self->true_or_die( !-e '.plans/current/amend-P10-R3.md' && !-e '.workspace/amend-P10-R3', 'its mini plan and worktree removed' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'status', '--porcelain' )->{out}, '', 'all committed' );

    ok_call( $self, $p2->( 'request', 'file', 'src/y.py', 'need y' ), 'file request R4' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '4' ), 'approve R4' );
    my $commit = $self->in_dir(
        '.workspace/P2',
        sub {
            File::Path::make_path('src');
            AAPP::Tests::write_text( 'src/y.py', "y = 1\n" );
            $self->ok_cmd( 'git', 'add', 'src/y.py' );
            return $self->verb_call( 'commit', 'request', '4', 'feat: y' );
        }
    );
    $self->eq_or_die( $commit->{exit}, 0, 'R4 committed: ' . $commit->{out} . $commit->{err} );
    my $late = $p2->( 'withdraw', 'R4', 'too late' );
    $self->true_or_die( $late->{exit} != 0 && index( $late->{all}, 'R4 is committed' ) >= 0, 'a committed request is not withdrawn', $late->{all} );

    ok_call( $self, amend_in( $self, '.workspace/P3', 'request', 'P-3', 'heading', 'Shared Decisions', 'fix shared' ), 'P-3 heading request R5' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '5' ), 'approve R5' );
    File::Path::make_path('.plans/done');
    $self->ok_cmd( 'git', '-C', '.plans', 'mv', 'current/P3-m2.md', 'done/P3-m2.md' );
    $self->git_or_die( 'archive P-3', AAPP::Git::Index::commit( 'plan(done): archive P-3', { dir => '.plans', hooks => 0 } ) );
    ok_call( $self, amend_in( $self, '.', 'withdraw', 'P-10', 'R5', 'requester archived' ), "an approver withdraws an archived requester's R5" );
    $self->eq_or_die( request_state( $GROUP, 5 ), 'closed · withdrawn: requester archived', 'R5 withdrawn' );
    return 1;
}

sub test_amend_request_refuses_second_open_request
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $p1 = sub { my ( $action, @rest ) = @_; return amend_in( $self, '.workspace/P1', $action, 'P-1', @rest ); };
    ok_call( $self, $p1->( 'request', 'file', 'src/b.py', 'need b' ), 'R1 recorded' );
    my $dup = $p1->( 'request', 'file', 'src/b.py', 'other intent' );
    $self->true_or_die( $dup->{exit} != 0 && index( $dup->{all}, 'R1 holds `src/b.py`' ) >= 0 && index( $dup->{all}, 'aapp amend withdraw P-1 R1' ) >= 0,
        'a second pending request refused, naming R1 and withdraw', $dup->{all} );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-1', '1' ), 'R1 approved' );
    $self->true_or_die( $p1->( 'request', 'file', 'src/b.py', 'other intent' )->{exit} != 0, 'a second request while R1 is approved refused' );
    ok_call( $self, $p1->( 'withdraw', 'R1', 'other intent' ), 'R1 withdrawn by its requester' );
    ok_call( $self, $p1->( 'request', 'file', 'src/b.py', 'other intent' ), 'after the withdrawal a new request is recorded' );
    $self->eq_or_die( request_state( $SOLO, 2 ), 'pending', 'R2 pending' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-1', '2' ), 'R2 approved' );
    my $commit = $self->in_dir(
        '.workspace/P1',
        sub {
            File::Path::make_path('src');
            AAPP::Tests::write_text( 'src/b.py', "b = 1\n" );
            $self->ok_cmd( 'git', 'add', 'src/b.py' );
            return $self->verb_call( 'commit', 'request', '2', 'feat: b' );
        }
    );
    $self->eq_or_die( $commit->{exit}, 0, 'R2 committed: ' . $commit->{out} . $commit->{err} );
    ok_call( $self, $p1->( 'request', 'file', 'src/b.py', 'a further change' ), 'a committed request holds its file no more' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-1', '3' ), 'R3 approved' );
    return 1;
}

sub test_amend_request_refuses_out_of_bounds_file
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $text = AAPP::Tests::read_text($SOLO);
    $text =~ s/^(- \[ \] `src\/a\.py` -> owned\n)/$1\n$AAPP::Doc::Targets::OOB_HEADING\n- [ ] `lib\/` -> excluded\n/m or die "no target line in $SOLO\n";
    AAPP::Tests::write_text( $SOLO, $text );
    $self->git_or_die( 'stage oob', AAPP::Git::Index::stage( ['current/P1-solo.md'], { dir => '.plans' } ) );
    $self->git_or_die( 'commit oob', AAPP::Git::Index::commit( 'plan(refine): P-1 out of bounds', { dir => '.plans', hooks => 0 } ) );
    my $r = amend_in( $self, '.workspace/P1', 'request', 'P-1', 'file', 'lib/docs/x.md', 'need a contract' );
    $self->true_or_die( $r->{exit} != 0 && index( $r->{all}, "`lib/docs/x.md` is under P-1's Out of Bounds 'lib/'" ) >= 0, 'a file under the Out of Bounds refused, naming the entry', $r->{all} );
    $self->eq_or_die( request_state( $SOLO, 1 ), '', 'no request recorded' );
    ok_call( $self, amend_in( $self, '.workspace/P1', 'request', 'P-1', 'file', 'src/b.py', 'need b' ), 'a file outside it is recorded' );
    $self->eq_or_die( request_state( $SOLO, 1 ), 'pending', 'R1 pending' );
    return 1;
}

# Usage     : retarget($self, $M1, 'src/m1.py', 'src/*.py')
# Purpose   : Replaces the path of a fixture plan's Target Files entry and commits the plan.
# Returns   : 1
sub retarget
{
    my ( $self, $file, $from, $to ) = @_;
    my $text = AAPP::Tests::read_text($file);
    $text =~ s/^- \[ \] `\Q$from\E` ->/- [ ] `$to` ->/m or die "no target $from in $file\n";
    AAPP::Tests::write_text( $file, $text );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "retarget $file", '--no-verify' );
    return 1;
}

sub test_request_under_anothers_pattern_waits
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $holder = '.plans/current/P3-m2.md';
    retarget( $self, $holder, 'src/m2.py', 'src/shared/*.py' );
    my $r = ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/shared/x.py', 'need x' ), 'the request is recorded' );
    $self->true_or_die( index( $r->{all}, 'it waits for P-3, which holds the file' ) >= 0, 'waiting for the plan whose pattern covers the file', $r->{all} );
    $self->eq_or_die( request_state( $GROUP, 1 ), 'pending', 'R1 pending' );

    my $told = $self->lib_call( 'plan', 'freed_notice', 'src/shared/*.py' );
    $self->true_or_die( index( $told->{out} . $told->{err}, 'is free' ) < 0, 'not free while P-3 is in development', $told->{out} . $told->{err} );
    AAPP::Tests::plan_set( $holder, Status => '✅ Done' );
    $told = $self->lib_call( 'plan', 'freed_notice', 'src/shared/*.py' );
    $self->true_or_die( index( $told->{out} . $told->{err}, '`src/shared/x.py` is free: R1 (P-2)' ) >= 0, 'the freed pattern names the request it covered', $told->{out} . $told->{err} );
    return 1;
}

sub test_own_pattern_covers_file
{
    my ($self) = @_;
    seed_solo_and_group($self);
    retarget( $self, $SOLO, 'src/a.py', 'src/*.py' );
    my $r = amend_in( $self, '.workspace/P1', 'request', 'P-1', 'file', 'src/b.py', 'need b' );
    $self->true_or_die( $r->{exit} != 0 && index( $r->{all}, "`src/b.py` is already one of P-1's Target Files" ) >= 0, 'a request for a file the own pattern covers is refused', $r->{all} );
    $self->eq_or_die( request_state( $SOLO, 1 ), '', 'no request recorded' );
    ok_call( $self, amend_in( $self, '.workspace/P1', 'deviation', 'P-1', 'file', 'src/b.py', 'b departs' ), 'a deviation naming such a file is taken' );
    my ($dev) = AAPP::Tests::plan_entries( $SOLO, 'deviation' );
    $self->eq_or_die( $dev->{path}, 'src/b.py', 'DEV-1 names the file' );
    return 1;
}

sub test_amend_unchanged_decision_names_withdraw
{
    my ($self) = @_;
    seed_solo_and_group($self);
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'heading', 'Shared Decisions', 'fix shared' ), 'heading request R1' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '1' ), 'R1 approved' );
    my $dec = amend_in( $self, '.workspace/P2', 'decision', 'P-2', '1', 'already done' );
    $self->true_or_die( $dec->{exit} != 0 && index( $dec->{all}, 'it has no changes' ) >= 0 && index( $dec->{all}, 'aapp amend withdraw P-2 R1 "<reason>"' ) >= 0,
        'the refusal names withdraw', $dec->{all} );
    $self->match_or_die( request_state( $GROUP, 1 ), qr/^approved\b/, 'R1 still approved' );
    return 1;
}

sub test_amend_land_now_worktree_and_lease
{
    my ($self) = @_;
    seed_solo_and_group($self);
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/land.py', 'land-now', 'land helper' ), 'land-now request R1 succeeds' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '1', 'land-now' ), 'approve land-now opens mini plan' );
    $self->true_or_die( -d '.workspace/amend-P10-R1',        'amendment worktree created' );
    $self->true_or_die( -f '.plans/current/amend-P10-R1.md', 'amendment mini plan created' );
    return 1;
}

sub test_amend_is_its_own_verb
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $bare = amend_in( $self, '.' );
    $self->eq_or_die( $bare->{exit}, 0, 'a bare aapp amend exits 0' );
    $self->match_or_die( $bare->{out}, qr/aapp amend <word>: request, .*; see 'aapp help amend'/, 'it answers the advisory, naming its actions' );
    my $help = $self->verb_call( 'help', 'amend' );
    $self->eq_or_die( $help->{exit}, 0, 'aapp help amend is known' );
    $self->match_or_die( $help->{out}, qr/^aapp amend request/m, 'it prints the contract' );
    ok_call( $self, amend_in( $self, '.', 'status', 'P-1' ), 'aapp amend status runs' );
    return 1;
}

sub test_member_and_group_id_name_one_ledger
{
    my ($self) = @_;
    seed_solo_and_group($self);
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/x.py', 'need x' ), 'request through P-2' );
    $self->eq_or_die( request_state( $GROUP, 1 ), 'pending', "R1 is in P-10's ledger" );
    $self->eq_or_die( request_state( $M1,    1 ), '',        'and not in P-2' );
    my $by_member = ok_call( $self, amend_in( $self, '.', 'status', 'P-2', 'json' ), 'status through P-2' );
    my $by_group  = ok_call( $self, amend_in( $self, '.', 'status', 'P-10', 'json' ), 'status through P-10' );
    my $ledger = sub {
        my ($out) = @_;
        my ( $rc, $doc ) = AAPP::JSON::decode($out);
        return $rc ? AAPP::JSON::encode( { id => $doc->{id}, requests => $doc->{requests}, decisions => $doc->{decisions} } ) : "not JSON: $out";
    };
    $self->eq_or_die( $ledger->( $by_member->{out} ), $ledger->( $by_group->{out} ), 'both ids answer the same ledger' );
    $self->true_or_die( index( $by_member->{out}, '"id": "P-10"' ) >= 0, "the ledger is P-10's", $by_member->{out} );
    return 1;
}

sub test_lone_plan_uses_own_amendments
{
    my ($self) = @_;
    seed_solo_and_group($self);
    ok_call( $self, amend_in( $self, '.workspace/P1', 'request', 'P-1', 'file', 'src/b.py', 'need b' ), 'request of a lone plan' );
    $self->eq_or_die( request_state( $SOLO, 1 ), 'pending', 'R1 is in its own Amendments' );
    my $text = AAPP::Tests::read_text($SOLO);
    $self->match_or_die( $text, qr/^### Amendments\n(?:.*\n)*?- \*\*R1\*\* /m, 'under ### Amendments' );
    return 1;
}

sub test_group_not_in_current_refused
{
    my ($self) = @_;
    seed_solo_and_group($self);
    AAPP::Tests::plan_write( '.plans/current/P4-stray.md',
        AAPP::Tests::plan_fixture( 'Plan P-4: Stray', [ 'Plan ID' => 'P-4', Status => '⚡ In Development', Base => 'main', Group => 'P-99' ] ) );
    my $r = amend_in( $self, '.', 'status', 'P-4' );
    $self->true_or_die( $r->{exit} != 0 && index( $r->{all}, 'group P-99' ) >= 0, 'a member whose group is gone is refused, naming it', $r->{all} );
    return 1;
}

sub test_deviation_stays_in_own_amendments
{
    my ($self) = @_;
    seed_solo_and_group($self);
    ok_call( $self, amend_in( $self, '.workspace/P2', 'deviation', 'P-2', 'kept the old helper' ), "a member's deviation" );
    my @own   = AAPP::Tests::plan_entries( $M1,    'deviation' );
    my @group = AAPP::Tests::plan_entries( $GROUP, 'deviation' );
    $self->eq_or_die( scalar(@own) . '/' . scalar(@group), '1/0', 'in its own Amendments, not the group ledger' );
    return 1;
}

sub test_heading_refused_for_lone_plan
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $r = amend_in( $self, '.workspace/P1', 'request', 'P-1', 'heading', 'Technical Blueprint', 'change it' );
    $self->true_or_die( $r->{exit} != 0 && index( $r->{all}, 'P-1 is in no group' ) >= 0, 'a heading request of a lone plan is refused', $r->{all} );
    $self->eq_or_die( request_state( $SOLO, 1 ), '', 'nothing recorded' );
    return 1;
}

sub test_requester_is_the_plan_named
{
    my ($self) = @_;
    seed_solo_and_group($self);
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/m9.py', 'need m9' ), 'request through P-2' );
    my ($line) = grep { /^- \*\*R1\*\* / } split( /\n/, AAPP::Tests::read_text($GROUP) );
    $self->match_or_die( $line // '', qr/^- \*\*R1\*\* \S+ · P-2 · `src\/m9\.py` · need m9 — pending$/, 'the line names P-2 as requester, no owner part' );
    return 1;
}

sub test_request_from_another_checkout_refused
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $r = amend_in( $self, '.workspace/P3', 'request', 'P-2', 'file', 'src/x.py', 'for P-2' );
    $self->true_or_die( $r->{exit} != 0 && index( $r->{all}, 'only the checkout whose active plan is P-2 amends it' ) >= 0, "a request outside the requester's checkout is refused", $r->{all} );
    $self->eq_or_die( request_state( $GROUP, 1 ), '', 'nothing recorded' );
    return 1;
}

sub test_for_and_group_tokens_refused
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $before = plans_head($self);
    my $for    = amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/x.py', 'for', 'P-3', 'need x' );
    $self->true_or_die( $for->{exit} != 0 && index( $for->{all}, "see 'aapp help amend'" ) >= 0, "'for' is an unknown word", $for->{all} );
    my $group = amend_in( $self, '.', 'status', 'group', 'P-10' );
    $self->true_or_die( $group->{exit} != 0, "the 'group' token is refused", $group->{all} );
    my $scope = amend_in( $self, '.', 'group', 'P-10', 'status' );
    $self->true_or_die( $scope->{exit} != 0 && index( $scope->{all}, "Unknown amend action 'group'" ) >= 0, "'group' is no action", $scope->{all} );
    $self->eq_or_die( plans_head($self), $before, 'nothing written' );
    return 1;
}

sub test_free_text_last
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $r = amend_in( $self, '.workspace/P1', 'request', 'P-1', 'need b', 'file', 'src/b.py' );
    $self->true_or_die( $r->{exit} != 0 && index( $r->{all}, "'file' comes after a text" ) >= 0, 'the reason before file is refused', $r->{all} );
    $self->eq_or_die( request_state( $SOLO, 1 ), '', 'nothing recorded' );
    return 1;
}

sub test_approve_by_member_or_group_id
{
    my ($self) = @_;
    seed_solo_and_group($self);
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/x.py', 'need x' ), 'R1' );
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/w.py', 'need w' ), 'R2' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-2', '1' ),  'approve through the member id' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '2' ), 'approve through the group id' );
    $self->match_or_die( request_state( $GROUP, 1 ) . ' | ' . request_state( $GROUP, 2 ), qr/^approved \(.*\) \| approved \(.*\)$/, 'both approved in one ledger' );
    return 1;
}

sub test_approve_names_step_and_file
{
    my ($self) = @_;
    seed_solo_and_group($self);
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/x.py', 'need x' ), 'R1' );
    my $r = ok_call( $self, amend_in( $self, '.', 'approve', 'P-2', '1' ), 'approve' );
    $self->match_or_die( $r->{all}, qr/\[ amend:approve \]/,                                                'the tag names the step' );
    $self->match_or_die( $r->{all}, qr/its one commit holds `src\/x\.py` alone, made from P-2's worktree/, 'the hint names the file' );
    $self->match_or_die( $r->{all}, qr/aapp commit request 1 "<msg>"/,                                     'the hint names the command' );
    return 1;
}

sub test_implemented_plan_takes_no_request
{
    my ($self) = @_;
    seed_solo_and_group($self);
    AAPP::Tests::plan_set( $SOLO, Status => '🏁 Implemented' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'P-1 implemented' );
    my $before  = plans_head($self);
    my $refused = amend_in( $self, '.workspace/P1', 'request', 'P-1', 'file', 'src/b.py', 'need b' );
    $self->true_or_die( $refused->{exit} != 0 && index( $refused->{all}, 'takes no new request' ) >= 0, 'an implemented plan takes no request', $refused->{all} );
    $self->eq_or_die( plans_head($self), $before, 'nothing committed' );
    my $held = amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/a.py', 'need a' );
    $self->true_or_die( $held->{exit} != 0 && index( $held->{all}, 'is a Target File of P-1' ) >= 0, 'its targets still count as claims', $held->{all} );
    ok_call( $self, amend_in( $self, '.', 'status', 'P-1' ), 'status still answers' );
    return 1;
}

sub test_status_any_plan_any_status
{
    my ($self) = @_;
    seed_solo_and_group($self);
    AAPP::Tests::plan_write( '.plans/current/P5-draft.md', AAPP::Tests::plan_fixture( 'Plan P-5: Draft', [ 'Plan ID' => 'P-5', Status => '🟣 Under Review' ] ) );
    my $r = ok_call( $self, amend_in( $self, '.', 'status', 'P-5' ), 'status of a plan under review' );
    $self->match_or_die( $r->{out}, qr/Amendments of P-5/, 'it prints its ledger' );
    my $refused = amend_in( $self, '.', 'refuse', 'P-5', '1', 'no' );
    $self->true_or_die( $refused->{exit} != 0 && index( $refused->{all}, 'not ⚡ In Development' ) >= 0, 'any other action needs it in development', $refused->{all} );
    return 1;
}

sub test_number_forms
{
    my ($self) = @_;
    seed_solo_and_group($self);
    ok_call( $self, amend_in( $self, '.workspace/P1', 'request', 'P-1', 'file', 'src/b.py', 'need b' ), 'R1' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-1', 'R1' ), 'R1 approved as R1' );
    my $again = amend_in( $self, '.', 'approve', 'P-1', 'r1' );
    $self->true_or_die( $again->{exit} != 0 && index( $again->{all}, 'R1 is not pending' ) >= 0, 'r1 names the same request', $again->{all} );
    my $bare = amend_in( $self, '.workspace/P1', 'withdraw', 'P-1', '1', 'not needed' );
    $self->true_or_die( $bare->{exit} != 0 && index( $bare->{all}, "'1' names no line: withdraw takes R<n>, DEV-<n>" ) >= 0, 'withdraw refuses a bare number', $bare->{all} );
    ok_call( $self, amend_in( $self, '.workspace/P1', 'withdraw', '1', 'r1', 'not needed' ), 'a bare plan number and r1 name it' );
    $self->eq_or_die( request_state( $SOLO, 1 ), 'closed · withdrawn: not needed', 'R1 withdrawn' );
    my $bad = amend_in( $self, '.', 'approve', 'P-1', 'x1' );
    $self->true_or_die( $bad->{exit} != 0 && index( $bad->{all}, "<n> 'x1' is not accepted" ) >= 0, 'another form is refused', $bad->{all} );
    return 1;
}

sub test_land_now_branch_from_ledger_plan
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $tip = sub { my ($ref) = @_; return $self->ok_cmd( 'git', 'rev-parse', $ref )->{out} =~ s/\s+\z//r; };
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/land.py', 'land-now', 'land it' ), 'group R1' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-2', '1', 'land-now' ), 'approve R1 land-now' );
    $self->eq_or_die( $tip->('amend/P10-R1'), $tip->('feature/group-10'), "a group ledger's request lands on its feature branch" );

    my $base = 'main';
    $self->ok_cmd( 'git', 'branch', $base, 'HEAD' ) if $self->run_cmd( 'git', 'rev-parse', '--verify', '-q', "refs/heads/$base" )->{exit} != 0;
    my $short = $self->ok_cmd( 'git', 'rev-parse', '--short', $base )->{out} =~ s/\s+\z//r;
    AAPP::Tests::plan_change( $SOLO, sub { $_[0]->set_header( 'Base', "`$short` ($base)" ); return 1; } );
    $self->git_or_die( 'stage base',  AAPP::Git::Index::stage( ['current/P1-solo.md'], { dir => '.plans' } ) );
    $self->git_or_die( 'commit base', AAPP::Git::Index::commit( 'plan(refine): P-1 base', { dir => '.plans', hooks => 0 } ) );
    ok_call( $self, amend_in( $self, '.workspace/P1', 'request', 'P-1', 'file', 'src/solo.py', 'land-now', 'land solo' ), 'solo R1' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-1', '1', 'land-now' ), 'approve solo R1 land-now' );
    $self->eq_or_die( $tip->('amend/P1-R1'), $tip->($base), "a lone plan's request lands on its Base's parent" );
    return 1;
}

sub test_land_now_parent_group_lands_on_parent
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $tip = sub { my ($ref) = @_; return $self->ok_cmd( 'git', 'rev-parse', $ref )->{out} =~ s/\s+\z//r; };
    $self->ok_cmd( 'git', 'branch', 'main', 'HEAD' ) if $self->run_cmd( 'git', 'rev-parse', '--verify', '-q', 'refs/heads/main' )->{exit} != 0;
    my $short = $self->ok_cmd( 'git', 'rev-parse', '--short', 'main' )->{out} =~ s/\s+\z//r;
    AAPP::Tests::plan_change( $GROUP, sub { $_[0]->set_header( 'Base', "`$short` (main)" ); $_[0]->set_header( 'Feature Branch', 'none' ); $_[0]->set_header( 'Landing', 'parent' ); return 1; } );
    $self->git_or_die( 'stage group',  AAPP::Git::Index::stage( ['current/P10-group.md'], { dir => '.plans' } ) );
    $self->git_or_die( 'commit group', AAPP::Git::Index::commit( 'plan(refine): P-10 lands on its parent', { dir => '.plans', hooks => 0 } ) );
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/land.py', 'land-now', 'land it' ), 'group R1' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-2', '1', 'land-now' ), 'approve R1 land-now' );
    $self->eq_or_die( $tip->('amend/P10-R1'), $tip->('main'), "a parent group's request lands on its parent" );
    return 1;
}

# The archived plans of the correction fixture.
my $DONE     = '.plans/done/P152-old.md';
my $RELEASED = '.plans/release/v0.9.0/plans/P90-rel.md';

# Usage     : seed_archived($self)
# Purpose   : seed_solo_and_group's plans, and two archived plans: P-152 in done/, a member of group P-10,
#             whose '### Amendments' holds the landing records of R4 and R5; P-90 in release/v0.9.0/plans/.
#             The development branch 'develop' at main.
# Returns   : 1
sub seed_archived
{
    my ($self) = @_;
    seed_solo_and_group($self);
    return seed_archived_plans($self);
}

# Usage     : seed_archived_plans($self)
# Purpose   : seed_archived's archived plans and development branch, on a project seed_solo_and_group made.
# Returns   : 1
sub seed_archived_plans
{
    my ($self) = @_;
    my @done = ( 'Target Issue' => 'none', Status => '✅ Done', Base => 'main' );
    AAPP::Tests::plan_write(
        $DONE,
        AAPP::Tests::plan_fixture(
            'Plan P-152: Old', [ @done, 'Plan ID' => 'P-152', Group => 'P-10' ],
            [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, '- [x] `lib/old.pm` -> shipped', '### Amendments',
                '- R4 2026-11-01 · `lib/x.pm` · first (by P-152, landed `abc1234`)', '- R5 2026-11-02 · `lib/y.pm` · second (by P-152, landed `abc1235`)' ]
        )
    );
    AAPP::Tests::plan_write( $RELEASED, AAPP::Tests::plan_fixture( 'Plan P-90: Released', [ @done, 'Plan ID' => 'P-90' ], [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, '- [x] `README.md` -> shipped' ] ) );
    $self->git_or_die( 'stage archived', AAPP::Git::Index::stage( [ 'done/P152-old.md', 'release/v0.9.0/plans/P90-rel.md' ], { dir => '.plans' } ) );
    $self->git_or_die( 'commit archived', AAPP::Git::Index::commit( 'plan(done): seed archived plans', { dir => '.plans', hooks => 0 } ) );
    $self->ok_cmd( 'git', 'branch', 'develop', 'main' );
    return 1;
}

# Usage     : my @c = corrections_of($file)
# Purpose   : An archived plan's C lines, read through their parser.
# Returns   : List of hash refs (as AAPP::Doc::Ledger::correction_parse).
sub corrections_of
{
    my ($file) = @_;
    return grep {defined} map { AAPP::Doc::Ledger::correction_parse($_) } split( /\n/, AAPP::Tests::read_text($file) );
}

# Usage     : my $line = queue_corrections()
# Purpose   : The lines of the plans queue's '## 🔧 Corrections' section.
# Returns   : The lines joined by newlines; '' without the section.
sub queue_corrections
{
    my $text = AAPP::Tests::read_text('.plans/plans_road_map.md');
    my ($section) = $text =~ /^## 🔧 Corrections\n(.*?)(?=^## |\z)/ms;
    return join( "\n", grep {/^- /} split( /\n/, $section // '' ) );
}

sub test_archived_writes_c_line_and_queue_line
{
    my ($self) = @_;
    seed_archived($self);
    ok_call( $self, amend_in( $self, '.workspace/P1', 'archived', 'P-152', 'file', 'lib/AAPP/Paths.pm', 'file', 't/core/paths.t', 'Paths owns the kit dir' ), 'archived' );
    my @c = corrections_of($DONE);
    $self->eq_or_die( join( '|', map { "C$_->{n} $_->{requester} " . join( ',', @{ $_->{files} } ) . " $_->{reason} $_->{state}" } @c ),
        'C1 P-1 lib/AAPP/Paths.pm,t/core/paths.t Paths owns the kit dir requested', 'the C line in the done/ file' );
    $self->eq_or_die( queue_corrections(), '- `P-152` C1 · by `P-1`', 'its line in the queue' );
    my $last = $self->ok_cmd( 'git', '-C', '.plans', 'show', '--name-only', '--format=%s', 'HEAD' )->{out};
    $self->eq_or_die( $last, "amend(archived): P-152 C1\n\ndone/P152-old.md\nplans_road_map.md\n", 'one commit holds both' );
    return 1;
}

sub test_archived_adds_queue_section_when_missing
{
    my ($self) = @_;
    seed_archived($self);
    my $before = AAPP::Tests::read_text('.plans/plans_road_map.md') =~ s/\n+## 🔧 Corrections\n*\z/\n/r;
    AAPP::Tests::write_text( '.plans/plans_road_map.md', $before );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'a queue seeded before the Corrections section' );
    $self->true_or_die( $before !~ /^## 🔧 Corrections$/m, 'a queue without the Corrections section', $before );
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-90', 'file', 'README.md', 'a path' ), 'archived' );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/plans_road_map.md'), $before . "\n## 🔧 Corrections\n- `P-90` C1 · by —\n", 'the section is added at the end' );
    return 1;
}

sub test_archived_numbers_from_its_file
{
    my ($self) = @_;
    seed_archived($self);
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-152', 'file', 'a.pm', 'one' ), 'C1' );
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-152', 'file', 'b.pm', 'two' ), 'C2' );
    $self->eq_or_die( join( ',', map {"C$_->{n}"} corrections_of($DONE) ), 'C1,C2', 'C numbers count the C lines only, not R4 and R5' );
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-90', 'file', 'c.pm', 'three' ), 'C1 of P-90' );
    $self->eq_or_die( join( ',', map {"C$_->{n}"} corrections_of($RELEASED) ), 'C1', 'each archived plan numbers its own' );
    return 1;
}

sub test_archived_finds_released_plan
{
    my ($self) = @_;
    seed_archived($self);
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-90', 'file', 'README.md', 'a path' ), 'archived P-90' );
    $self->eq_or_die( scalar( corrections_of($RELEASED) ), 1, 'the C line is written in release/v0.9.0/plans/' );
    $self->match_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out}, qr/^amend\(archived\): P-90 C1$/, 'its subject' );
    return 1;
}

sub test_archived_refuses_current_plan
{
    my ($self) = @_;
    seed_archived($self);
    my $head = plans_head($self);
    my $r    = amend_in( $self, '.', 'archived', 'P-1', 'file', 'a.pm', 'reason' );
    $self->eq_or_die( $r->{exit}, 1, 'a plan in current/ is refused' );
    $self->match_or_die( $r->{all}, qr/aapp amend request/, 'naming aapp amend request' );
    $self->eq_or_die( plans_head($self), $head, 'nothing committed' );
    return 1;
}

sub test_archived_refuses_unknown_id
{
    my ($self) = @_;
    seed_archived($self);
    my $head   = plans_head($self);
    my $before = AAPP::Tests::read_text('.plans/plans_road_map.md');
    my $r      = amend_in( $self, '.', 'archived', 'P-999', 'file', 'a.pm', 'reason' );
    $self->eq_or_die( $r->{exit}, 1, 'an unknown id is refused' );
    $self->eq_or_die( plans_head($self), $head, 'nothing committed' );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/plans_road_map.md'), $before, 'nothing written' );
    return 1;
}

sub test_archived_needs_file_and_reason_last
{
    my ($self) = @_;
    seed_archived($self);
    my $head = plans_head($self);
    foreach my $args ( [ 'P-152', 'reason' ], [ 'P-152', 'file', 'a.pm' ], [ 'P-152', 'reason', 'file', 'a.pm' ] ) {
        my $r = amend_in( $self, '.', 'archived', @{$args} );
        $self->eq_or_die( $r->{exit}, 1, "archived @{$args} is refused" );
    }
    $self->eq_or_die( plans_head($self), $head, 'nothing committed' );
    $self->eq_or_die( scalar( corrections_of($DONE) ), 0, 'nothing written' );
    return 1;
}

sub test_archived_requester_dev_plan_or_ad_hoc
{
    my ($self) = @_;
    seed_archived($self);
    ok_call( $self, amend_in( $self, '.workspace/P2', 'archived', 'P-152', 'file', 'a.pm', 'from a member' ), 'from P-2' );
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-152', 'file', 'b.pm', 'ad hoc' ), 'from the main checkout' );
    $self->eq_or_die( join( ',', map { $_->{requester} } corrections_of($DONE) ), 'P-2,—', 'the plan in development, or — ad hoc' );
    $self->eq_or_die( queue_corrections(), "- `P-152` C1 · by `P-2`\n- `P-152` C2 · by —", 'the queue names each requester' );
    return 1;
}

sub test_archived_event_payload
{
    my ($self) = @_;
    seed_archived($self);
    my $r = ok_call( $self, amend_in( $self, '.workspace/P1', 'archived', 'P-152', 'file', 'a.pm', 'file', 'b.pm', 'two files' ), 'archived' );
    my $data = $self->event_or_die( $r, 'amend', 'archived', plan_id => 'P-152', ledger => 'P-152', record => 'correction', record_id => 'C1', by => 'P-1', reason => 'two files', file => 'a.pm, b.pm' );
    $self->true_or_die( !exists $data->{r_num} && !exists $data->{branch} && !exists $data->{landed}, 'no r_num, branch or landed' );
    return 1;
}

sub test_archived_ledger_is_its_own_file
{
    my ($self) = @_;
    seed_archived($self);
    my $group = AAPP::Tests::read_text($GROUP);
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-152', 'file', 'a.pm', 'group in current/' ), 'group in current/' );
    $self->eq_or_die( scalar( corrections_of($DONE) ), 1, 'the C line is in the member\'s own file' );
    $self->eq_or_die( AAPP::Tests::read_text($GROUP), $group, 'never in the group\'s' );
    $self->ok_cmd( 'git', '-C', '.plans', 'mv', 'current/P10-group.md', 'done/P10-group.md' );
    $self->git_or_die( 'commit group archived', AAPP::Git::Index::commit( 'plan(done): archive P-10', { dir => '.plans', hooks => 0 } ) );
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-152', 'file', 'b.pm', 'group archived too' ), 'group archived' );
    $self->eq_or_die( scalar( corrections_of($DONE) ), 2, 'still its own file' );
    $self->eq_or_die( scalar( corrections_of('.plans/done/P10-group.md') ), 0, 'none in the archived group' );
    return 1;
}

sub test_archived_refuses_reason_too_long_for_changelog
{
    my ($self) = @_;
    seed_archived($self);
    $self->ok_cmd( 'git', 'config', 'aapp.changelogMaxLen', '40' );
    my $head = plans_head($self);
    my $r    = amend_in( $self, '.', 'archived', 'P-152', 'file', 'a.pm', 'a reason long enough to pass the limit' );
    $self->eq_or_die( $r->{exit}, 1, 'refused' );
    $self->match_or_die( $r->{all}, qr/aapp\.changelogMaxLen/, 'naming the setting' );
    $self->eq_or_die( plans_head($self), $head, 'nothing committed' );
    $self->eq_or_die( scalar( corrections_of($DONE) ), 0, 'nothing written' );
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-152', 'file', 'a.pm', 'short' ), 'a short reason passes' );
    return 1;
}

sub test_approve_correction_opens_mini_plan
{
    my ($self) = @_;
    seed_archived($self);
    ok_call( $self, amend_in( $self, '.workspace/P1', 'archived', 'P-152', 'file', 'src/a.py', 'file', 'src/b.py', 'two paths' ), 'C1' );
    my $app = ok_call( $self, amend_in( $self, '.', 'approve', 'P-152', '1' ), 'approve C1' );
    my ($c1) = corrections_of($DONE);
    $self->eq_or_die( $c1->{state}, 'approved', 'the C line is approved' );
    my $mp = '.plans/current/amend-P152-C1.md';
    $self->true_or_die( -f $mp && -d '.workspace/amend-P152-C1', 'its mini plan and worktree are open' );
    my $dev = $self->ok_cmd( 'git', 'rev-parse', 'develop' )->{out};
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.workspace/amend-P152-C1', 'rev-parse', 'HEAD' )->{out}, $dev, 'cut from the development branch' );
    my @targets = map { $_->{path} } grep { !$_->{done} } AAPP::Tests::plan_entries( $mp, 'target' );
    $self->eq_or_die( join( ',', @targets ), 'src/a.py,src/b.py', "the correction's paths are its Target Files" );
    $self->match_or_die( $app->{all}, qr/aapp commit request 1 "<msg>"/, 'the message names the commit' );
    my $last = $self->ok_cmd( 'git', '-C', '.plans', 'show', '--name-only', '--format=%s', 'HEAD' )->{out};
    $self->eq_or_die( $last, "amend(approve): P-152 C1\n\ncurrent/amend-P152-C1.md\ndone/P152-old.md\n", 'one commit: the C line and the mini plan' );
    $self->eq_or_die( queue_corrections(), '- `P-152` C1 · by `P-1`', 'the queue line stays' );
    my $again = amend_in( $self, '.', 'approve', 'P-152', '1' );
    $self->eq_or_die( $again->{exit}, 1, 'an approved correction is not approved again' );
    return 1;
}

sub test_approve_number_forms
{
    my ($self) = @_;
    seed_archived($self);
    foreach my $form ( '1', 'C2', 'c3' ) {
        ok_call( $self, amend_in( $self, '.', 'archived', 'P-152', 'file', "src/$form.py", "form $form" ), "a correction for $form" );
    }
    foreach my $form ( '1', 'C2', 'c3' ) {
        ok_call( $self, amend_in( $self, '.', 'approve', 'P-152', $form ), "approve $form" );
    }
    $self->eq_or_die( join( ',', map { "C$_->{n}:$_->{state}" } corrections_of($DONE) ), 'C1:approved,C2:approved,C3:approved', '1, C2 and c3 each approve their correction' );
    foreach my $bad ( 'R1', '1..2', 'all' ) {
        $self->eq_or_die( amend_in( $self, '.', 'approve', 'P-152', $bad )->{exit}, 1, "'$bad' names no correction" );
    }
    return 1;
}

sub test_refuse_correction
{
    my ($self) = @_;
    seed_archived($self);
    ok_call( $self, amend_in( $self, '.workspace/P1', 'archived', 'P-152', 'file', 'src/a.py', 'a fix' ), 'C1' );
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-152', 'file', 'src/b.py', 'another' ), 'C2' );
    ok_call( $self, amend_in( $self, '.', 'refuse', 'P-152', 'C1', 'a new plan instead' ), 'refuse C1' );
    my ($c1) = corrections_of($DONE);
    $self->eq_or_die( $c1->{state}, 'refused · a new plan instead', 'the C line is refused with its reason' );
    $self->eq_or_die( queue_corrections(), '- `P-152` C2 · by —', 'its queue line goes, the other stays' );
    $self->true_or_die( !-e '.plans/current/amend-P152-C1.md' && !-e '.workspace/amend-P152-C1', 'no mini plan is opened' );
    $self->match_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out}, qr/^amend\(refuse\): P-152 C1$/, 'its subject' );
    $self->eq_or_die( amend_in( $self, '.', 'refuse', 'P-152', '1', 'again' )->{exit}, 1, 'a refused correction is not refused again' );
    return 1;
}

sub test_withdraw_correction_drops_mini_plan
{
    my ($self) = @_;
    seed_archived($self);
    ok_call( $self, amend_in( $self, '.workspace/P1', 'archived', 'P-152', 'file', 'src/a.py', 'a fix' ), 'C1' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-152', '1' ), 'approve C1' );
    $self->eq_or_die( amend_in( $self, '.workspace/P2', 'withdraw', 'P-152', 'C1', 'not mine' )->{exit}, 1, 'another plan cannot withdraw P-1\'s correction' );
    ok_call( $self, amend_in( $self, '.workspace/P1', 'withdraw', 'P-152', 'C1', 'done another way' ), 'P-1 withdraws C1' );
    my ($c1) = corrections_of($DONE);
    $self->eq_or_die( $c1->{state}, 'withdrawn · done another way', 'the C line is withdrawn with its reason' );
    $self->eq_or_die( queue_corrections(), '', 'its queue line goes' );
    $self->true_or_die( !-e '.plans/current/amend-P152-C1.md' && !-e '.workspace/amend-P152-C1', 'the mini plan and its worktree go' );
    my $br = $self->ok_cmd( 'git', 'branch', '--list', 'amend/P152-C1' )->{out};
    $self->eq_or_die( $br, '', 'and its branch' );
    my $last = $self->ok_cmd( 'git', '-C', '.plans', 'show', '--name-only', '--format=%s', 'HEAD' )->{out};
    $self->eq_or_die( $last, "amend(withdraw): P-152 C1\n\ncurrent/amend-P152-C1.md\ndone/P152-old.md\nplans_road_map.md\n", 'one commit' );
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-152', 'file', 'src/b.py', 'ad hoc' ), 'C2, ad hoc' );
    ok_call( $self, amend_in( $self, '.', 'withdraw', 'P-152', 'c2', 'not needed' ), 'an ad hoc correction is withdrawn from any checkout' );
    return 1;
}

sub test_amend_status_archived_plan
{
    my ($self) = @_;
    seed_archived($self);
    ok_call( $self, amend_in( $self, '.workspace/P1', 'archived', 'P-152', 'file', 'src/a.py', 'file', 'src/b.py', 'two paths' ), 'C1' );
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-152', 'file', 'src/c.py', 'one path' ), 'C2' );
    ok_call( $self, amend_in( $self, '.', 'refuse', 'P-152', '2', 'not this' ), 'refuse C2' );
    my $st = ok_call( $self, amend_in( $self, '.', 'status', 'P-152' ), 'status' );
    $self->match_or_die( $st->{out}, qr/C1 \S+ · P-1 · `src\/a\.py`, `src\/b\.py` · two paths — requested/, 'C1 with its paths and state' );
    $self->match_or_die( $st->{out}, qr/C2 \S+ · — · `src\/c\.py` · one path — refused · not this/, 'C2 refused' );
    my $json = ok_call( $self, amend_in( $self, '.', 'status', 'P-152', 'json' ), 'status json' );
    my $doc  = AAPP::JSON::decode( $json->{out} );
    $self->eq_or_die( join( '|', map { "$_->{n}:$_->{requester}:" . join( ',', @{ $_->{files} } ) . ":$_->{state}" } @{ $doc->{corrections} } ),
        '1:P-1:src/a.py,src/b.py:requested|2:—:src/c.py:refused · not this', 'json lists the corrections' );
    $self->eq_or_die( $doc->{id}, 'P-152', 'its id' );
    return 1;
}

sub test_correction_subjects
{
    my ($self) = @_;
    seed_archived($self);
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-152', 'file', 'a.pm', 'one' ), 'C1' );
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-152', 'file', 'b.pm', 'two' ), 'C2' );
    ok_call( $self, amend_in( $self, '.', 'approve',  'P-152', '1' ),        'approve C1' );
    ok_call( $self, amend_in( $self, '.', 'refuse',   'P-152', '2', 'no' ),  'refuse C2' );
    ok_call( $self, amend_in( $self, '.', 'withdraw', 'P-152', 'C1', 'off' ), 'withdraw C1' );
    my @subjects = reverse split( /\n/, $self->ok_cmd( 'git', '-C', '.plans', 'log', '-5', '--format=%s' )->{out} );
    $self->eq_or_die( join( "\n", @subjects ),
        join( "\n", 'amend(archived): P-152 C1', 'amend(archived): P-152 C2', 'amend(approve): P-152 C1', 'amend(refuse): P-152 C2', 'amend(withdraw): P-152 C1' ),
        'each subject names the noun, the action, the archived plan and the C number' );
    return 1;
}

sub test_payload_record_per_kind
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $req = ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/x.py', 'need x' ), 'R1' );
    $self->event_or_die( $req, 'amend', 'request', record => 'request', record_id => 'R1' );
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/y.py', 'need y' ), 'R2' );
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/z.py', 'need z' ), 'R3' );
    my $app = ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '1..3' ), 'approve R1..R3' );
    $self->event_or_die( $app, 'amend', 'approve', record => 'request', record_id => 'R1..R3' );
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'heading', 'Shared Decisions', 'fix it' ), 'R4' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '4' ), 'approve R4' );
    AAPP::Tests::plan_change( $GROUP, sub { return $_[0]->replace_line( 'Original shared decision.', 'Corrected shared decision.' ) } );
    my $dec = ok_call( $self, amend_in( $self, '.workspace/P2', 'decision', 'P-10', '4', 'corrected' ), 'D1' );
    $self->event_or_die( $dec, 'amend', 'decision', record => 'decision', record_id => 'D1', answers => 'R4' );
    my $dev = ok_call( $self, amend_in( $self, '.workspace/P2', 'deviation', 'P-2', 'departs' ), 'DEV-1' );
    my $d   = $self->event_or_die( $dev, 'amend', 'deviation', record => 'deviation', record_id => 'DEV-1' );
    $self->true_or_die( !exists $d->{r_num} && !exists $d->{answers} && !exists $d->{branch} && !exists $d->{landed}, 'a deviation has no r_num, answers, branch or landed' );

    seed_archived_plans($self);
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-152', 'file', 'a.pm', 'one' ), 'C1' );
    ok_call( $self, amend_in( $self, '.', 'archived', 'P-152', 'file', 'b.pm', 'two' ), 'C2' );
    my %c = (
        approve  => ok_call( $self, amend_in( $self, '.', 'approve',  'P-152', '1' ),        'approve C1' ),
        refuse   => ok_call( $self, amend_in( $self, '.', 'refuse',   'P-152', '2', 'no' ),  'refuse C2' ),
        withdraw => ok_call( $self, amend_in( $self, '.', 'withdraw', 'P-152', 'C1', 'off' ), 'withdraw C1' ),
    );
    foreach my $action ( sort keys %c ) {
        my $e = $self->event_or_die( $c{$action}, 'amend', $action, plan_id => 'P-152', ledger => 'P-152', record => 'correction', record_id => $action eq 'refuse' ? 'C2' : 'C1' );
        $self->true_or_die( !exists $e->{r_num} && !exists $e->{branch} && !exists $e->{landed}, "a correction's $action has no r_num, branch or landed" );
    }
    return 1;
}

sub test_subjects_and_event
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $flags = Cwd::getcwd() . '/.git';
    my $hook  = "$self->{scratch}/amend-post.sh";
    AAPP::Tests::write_text( $hook, "#!/usr/bin/env bash\ncat > \"$flags/amend-post.json\"\n" );
    chmod( 0755, $hook ) or die "cannot chmod $hook: $!\n";
    my $hashed = ok_call( $self, $self->verb_call( 'hooks', 'hash', $hook, 'event', 'post-amend', 'timeout', '10', 'mode', 'notify' ), 'hooks hash post-amend' );
    my ($row) = grep {/^post-amend\t/} split( /\n/, $hashed->{out} );
    my $registry = '.agents/skills/aapp-hooks/registry.tsv';
    File::Path::make_path( $registry =~ s{/[^/]+\z}{}r );
    AAPP::Tests::write_text( $registry, "$row\n" );

    my $req = ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/x.py', 'need x' ), 'request' );
    my $data = $self->event_or_die( $req, 'amend', 'request', plan_id => 'P-2', ledger => 'P-10', record => 'request', record_id => 'R1', by => 'P-2', reason => 'need x', file => 'src/x.py' );
    $self->eq_or_die( join( ',', grep { exists $data->{$_} } qw(scope subaction target_id owner why r_num) ), '', 'no old fields in the event' );

    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/w.py', 'need w' ), 'R2' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '1..2' ), 'approve R1..R2' );
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/v.py', 'need v' ), 'R3' );
    ok_call( $self, amend_in( $self, '.', 'refuse', 'P-2', '3', 'no' ), 'refuse R3 through the member id, from the checkout holding the hook' );
    my $post = AAPP::Tests::read_text("$flags/amend-post.json");
    foreach my $pair ( [ command => 'amend' ], [ event => 'refuse' ], [ plan_id => 'P-2' ], [ ledger => 'P-10' ], [ record => 'request' ], [ record_id => 'R3' ], [ reason => 'no' ], [ file => 'src/v.py' ] ) {
        $self->true_or_die( AAPP::Tests::json_holds( $post, qq{"$pair->[0]": "$pair->[1]"} ), "post-amend carries $pair->[0]", $post );
    }
    $self->true_or_die( $post =~ /"by": "[^"]+"/,                                   'post-amend carries by', $post );
    $self->true_or_die( $post !~ /"(?:scope|subaction|target_id|owner|why|r_num)":/, 'post-amend has no old fields', $post );
    ok_call( $self, amend_in( $self, '.workspace/P2', 'withdraw', 'P-2', 'R2', 'not needed' ), 'withdraw R2' );
    ok_call( $self, amend_in( $self, '.workspace/P2', 'deviation', 'P-2', 'kept it' ), 'deviation' );
    my @subjects = split( /\n/, $self->ok_cmd( 'git', '-C', '.plans', 'log', '-7', '--format=%s' )->{out} );
    $self->eq_or_die(
        join( "\n", reverse @subjects ),
        join( "\n",
            'amend(request): P-10 R1 from P-2', 'amend(request): P-10 R2 from P-2', 'amend(approve): P-10 R1..R2', 'amend(request): P-10 R3 from P-2',
            'amend(refuse): P-10 R3', 'amend(withdraw): P-10 R2', 'amend(deviation): P-2 DEV-1' ),
        'the subjects name the noun, the action and the ledger (a deviation its plan)'
    );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
