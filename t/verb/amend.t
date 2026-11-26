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

# Usage     : seed_solo_and_group($self)
# Purpose   : A lone plan P-1 and group P-10 with members P-2 and P-3, each in development; P-1, P-2 and
#             P-3 in their own worktrees, bound there.
# Returns   : 1
sub seed_solo_and_group
{
    my ($self) = @_;
    my $radius = sub {
        my ( $path, $why ) = @_;
        return [ 'Blast Radius', $AAPP::Doc::Plan::TARGETS_HEADING, AAPP::Doc::Plan::target_render( { path => $path, why => $why } ) ];
    };
    my @dev = ( 'Target Issue / Milestone' => 'none' );
    AAPP::Tests::plan_write( $SOLO,
        AAPP::Tests::plan_fixture( 'Plan P-1: Solo', [ @dev, 'Plan ID' => 'P-1', Status => '⚡ In Development', Base => 'main' ], [ 'Technical Blueprint', 'Solo text.' ], $radius->( 'src/a.py', 'owned' ) ) );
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
    ok_call( $self, $p2->( 'withdraw', '1', 'not needed' ), 'the requester withdraws pending R1' );
    $self->eq_or_die( request_state( $GROUP, 1 ), 'closed · withdrawn: not needed', 'R1 withdrawn with its reason' );

    ok_call( $self, $p2->( 'request', 'file', 'src/x.py', 'need x' ), 'file request R2' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '2' ), 'approve R2' );
    my $other = amend_in( $self, '.workspace/P3', 'withdraw', 'P-3', '2', 'mine now' );
    $self->true_or_die( $other->{exit} != 0 && index( $other->{all}, 'P-2 withdraws it' ) >= 0, "another member cannot withdraw P-2's request", $other->{all} );
    ok_call( $self, $p2->( 'withdraw', 'R2', 'done otherwise' ), 'the requester withdraws approved R2' );
    $self->eq_or_die( request_state( $GROUP, 2 ), 'closed · withdrawn: done otherwise', 'R2 withdrawn' );

    ok_call( $self, $p2->( 'request', 'file', 'src/land.py', 'land-now', 'land it' ), 'land-now request R3' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '3', 'land-now' ), 'approve R3 land-now' );
    $self->true_or_die( -f '.plans/current/amend-P10-R3.md' && -d '.workspace/amend-P10-R3', 'R3 mini plan opened' );
    ok_call( $self, $p2->( 'withdraw', '3', 'not landing' ), 'withdraw R3' );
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
            return $self->verb_call( 'commit', 'feat: y', 'amendment', '4' );
        }
    );
    $self->eq_or_die( $commit->{exit}, 0, 'R4 committed: ' . $commit->{out} . $commit->{err} );
    my $late = $p2->( 'withdraw', '4', 'too late' );
    $self->true_or_die( $late->{exit} != 0 && index( $late->{all}, 'R4 is committed' ) >= 0, 'a committed request is not withdrawn', $late->{all} );

    ok_call( $self, amend_in( $self, '.workspace/P3', 'request', 'P-3', 'heading', 'Shared Decisions', 'fix shared' ), 'P-3 heading request R5' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '5' ), 'approve R5' );
    File::Path::make_path('.plans/done');
    $self->ok_cmd( 'git', '-C', '.plans', 'mv', 'current/P3-m2.md', 'done/P3-m2.md' );
    $self->git_or_die( 'archive P-3', AAPP::Git::Index::commit( 'plan(done): archive P-3', { dir => '.plans', hooks => 0 } ) );
    ok_call( $self, amend_in( $self, '.', 'withdraw', 'P-10', '5', 'requester archived' ), "an approver withdraws an archived requester's R5" );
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
    $self->true_or_die( $dup->{exit} != 0 && index( $dup->{all}, 'R1 holds `src/b.py`' ) >= 0 && index( $dup->{all}, 'aapp amend withdraw P-1 1' ) >= 0,
        'a second pending request refused, naming R1 and withdraw', $dup->{all} );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-1', '1' ), 'R1 approved' );
    $self->true_or_die( $p1->( 'request', 'file', 'src/b.py', 'other intent' )->{exit} != 0, 'a second request while R1 is approved refused' );
    ok_call( $self, $p1->( 'withdraw', '1', 'other intent' ), 'R1 withdrawn by its requester' );
    ok_call( $self, $p1->( 'request', 'file', 'src/b.py', 'other intent' ), 'after the withdrawal a new request is recorded' );
    $self->eq_or_die( request_state( $SOLO, 2 ), 'pending', 'R2 pending' );
    return 1;
}

sub test_amend_request_refuses_out_of_bounds_file
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $text = AAPP::Tests::read_text($SOLO);
    $text =~ s/^(- \[ \] `src\/a\.py` -> owned\n)/$1\n$AAPP::Doc::Plan::OOB_HEADING\n- [ ] `lib\/` -> excluded\n/m or die "no target line in $SOLO\n";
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

sub test_amend_unchanged_decision_names_withdraw
{
    my ($self) = @_;
    seed_solo_and_group($self);
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'heading', 'Shared Decisions', 'fix shared' ), 'heading request R1' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '1' ), 'R1 approved' );
    my $dec = amend_in( $self, '.workspace/P2', 'decision', 'P-2', '1', 'already done' );
    $self->true_or_die( $dec->{exit} != 0 && index( $dec->{all}, 'it has no changes' ) >= 0 && index( $dec->{all}, 'aapp amend withdraw P-2 1 "<reason>"' ) >= 0,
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
    $self->eq_or_die( $bare->{exit}, 0, 'a bare aapp amend prints its help' );
    $self->match_or_die( $bare->{out}, qr/amend request <pid>/, 'the help names the forms' );
    my $old = $self->verb_call( 'plan', 'amend', 'P-1', 'status' );
    $self->true_or_die( $old->{exit} != 0 && index( $old->{out} . $old->{err}, "Unknown plan word 'amend'" ) >= 0, 'aapp plan amend is an unknown word', $old->{out} . $old->{err} );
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
    ok_call( $self, amend_in( $self, '.workspace/P1', 'withdraw', 'P-1', '1', 'not needed' ), '1 names it too' );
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
    AAPP::Tests::plan_change( $SOLO, sub { $_[0]->set_field( 'Base', "`$short` ($base)" ); return 1; } );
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
    AAPP::Tests::plan_change( $GROUP, sub { $_[0]->set_field( 'Base', "`$short` (main)" ); $_[0]->set_field( 'Feature Branch', 'none' ); $_[0]->set_field( 'Landing', 'parent' ); return 1; } );
    $self->git_or_die( 'stage group',  AAPP::Git::Index::stage( ['current/P10-group.md'], { dir => '.plans' } ) );
    $self->git_or_die( 'commit group', AAPP::Git::Index::commit( 'plan(refine): P-10 lands on its parent', { dir => '.plans', hooks => 0 } ) );
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/land.py', 'land-now', 'land it' ), 'group R1' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-2', '1', 'land-now' ), 'approve R1 land-now' );
    $self->eq_or_die( $tip->('amend/P10-R1'), $tip->('main'), "a parent group's request lands on its parent" );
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
    my $hashed = ok_call( $self, $self->verb_call( 'hook-hash', $hook, 'post-amend', '10', 'notify' ), 'hook-hash post-amend' );
    my ($row) = grep {/^post-amend\t/} split( /\n/, $hashed->{out} );
    my $registry = '.agents/skills/aapp-hooks/registry.tsv';
    File::Path::make_path( $registry =~ s{/[^/]+\z}{}r );
    AAPP::Tests::write_text( $registry, "$row\n" );

    my $req = ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/x.py', 'need x' ), 'request' );
    my $data = $self->event_or_die( $req, 'amend', 'request', plan_id => 'P-2', ledger => 'P-10', r_num => 'R1', by => 'P-2', reason => 'need x', file => 'src/x.py' );
    $self->eq_or_die( join( ',', grep { exists $data->{$_} } qw(scope subaction target_id owner why) ), '', 'no old fields in the event' );

    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/w.py', 'need w' ), 'R2' );
    ok_call( $self, amend_in( $self, '.', 'approve', 'P-10', '1..2' ), 'approve R1..R2' );
    ok_call( $self, amend_in( $self, '.workspace/P2', 'request', 'P-2', 'file', 'src/v.py', 'need v' ), 'R3' );
    ok_call( $self, amend_in( $self, '.', 'refuse', 'P-2', '3', 'no' ), 'refuse R3 through the member id, from the checkout holding the hook' );
    my $post = AAPP::Tests::read_text("$flags/amend-post.json");
    foreach my $pair ( [ command => 'amend' ], [ event => 'refuse' ], [ plan_id => 'P-2' ], [ ledger => 'P-10' ], [ r_num => 'R3' ], [ reason => 'no' ], [ file => 'src/v.py' ] ) {
        $self->true_or_die( AAPP::Tests::json_holds( $post, qq{"$pair->[0]": "$pair->[1]"} ), "post-amend carries $pair->[0]", $post );
    }
    $self->true_or_die( $post =~ /"by": "[^"]+"/,                                   'post-amend carries by', $post );
    $self->true_or_die( $post !~ /"(?:scope|subaction|target_id|owner|why)":/, 'post-amend has no old fields', $post );
    ok_call( $self, amend_in( $self, '.workspace/P2', 'withdraw', 'P-2', '2', 'not needed' ), 'withdraw R2' );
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
