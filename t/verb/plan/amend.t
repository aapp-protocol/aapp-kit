package AAPP::T::Verb::Plan::Amend;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/amend.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    return 1;
}

sub seed_solo_and_group
{
    my ($self) = @_;
    my $radius = sub {
        my ( $path, $why ) = @_;
        return [ 'Blast Radius', $AAPP::Doc::Plan::TARGETS_HEADING, AAPP::Doc::Plan::target_render( { path => $path, why => $why } ) ];
    };
    my @dev = ( 'Target Issue / Milestone' => 'none' );
    AAPP::Tests::plan_write( '.plans/current/P1-solo.md',
        AAPP::Tests::plan_fixture( 'Plan P-1: Solo', [ @dev, 'Plan ID' => 'P-1', Status => '⚡ In Development', Base => 'main' ], [ 'Technical Blueprint', 'Solo text.' ], $radius->( 'src/a.py', 'owned' ) ) );
    AAPP::Tests::plan_write(
        '.plans/current/P10-group.md',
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

sub test_amend_refusals
{
    my ($self) = @_;
    seed_solo_and_group($self);
    foreach my $args (
        [ 'amend' ],
        [ 'amend', 'P-1', 'bogus' ],
        [ 'amend', 'P-10', 'request', 'why', 'file', 'src/x.py' ],
        [ 'amend', 'group', 'P-1', 'status' ],
        [ 'amend', 'P-2', 'request', 'why', 'file', 'src/x.py' ],
        [ 'amend', 'P-1', 'deviation', 'outside file', 'file', 'src/other.py' ],
    ) {
        my $r = $self->in_dir( '.workspace/P1', sub { return $self->verb_call( 'plan', @$args ); } );
        $self->true_or_die( $r->{exit} != 0, "amend @$args refused" );
    }

    my $bad_cfg = $self->in_dir(
        '.workspace/P1',
        sub { return $self->verb_call( { config => { 'aapp.amendmentApprovalRequired' => 'maybe' } }, 'plan', 'amend', 'P-1', 'request', 'need b', 'file', 'src/b.py' ); }
    );
    $self->true_or_die( $bad_cfg->{exit} != 0, 'invalid aapp.amendmentApprovalRequired refused' );
    $self->match_or_die( $bad_cfg->{out} . $bad_cfg->{err}, qr/amendmentApprovalRequired/, 'names config key' );

    my $held_self = $self->in_dir(
        '.workspace/P1',
        sub { return $self->verb_call( 'plan', 'amend', 'P-1', 'request', 'already mine', 'file', 'src/a.py' ); }
    );
    $self->true_or_die( $held_self->{exit} != 0, 'file already in requester Target Files refused' );
    return 1;
}

sub test_amend_deviation_and_solo_requests
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $dev = $self->in_dir(
        '.workspace/P1',
        sub { return $self->verb_call( 'plan', 'amend', 'P-1', 'deviation', 'adjusted helper', 'file', 'src/a.py' ); }
    );
    $self->eq_or_die( $dev->{exit}, 0, 'deviation succeeds: ' . $dev->{err} );
    my ($dev1) = grep { $_->{n} == 1 } AAPP::Tests::plan_entries( '.plans/current/P1-solo.md', 'deviation' );
    $self->eq_or_die( $dev1 ? "$dev1->{path} · $dev1->{why}" : '', 'src/a.py · adjusted helper', 'DEV-1 logged' );

    my $req1 = $self->in_dir(
        '.workspace/P1',
        sub { return $self->verb_call( 'plan', 'amend', 'P-1', 'request', 'need b', 'file', 'src/b.py' ); }
    );
    $self->eq_or_die( $req1->{exit}, 0, 'solo request R1 succeeds: ' . $req1->{err} );
    my $ref = $self->verb_call( 'plan', 'amend', 'P-1', 'refuse', '1', 'not needed' );
    $self->eq_or_die( $ref->{exit}, 0, 'refuse R1 succeeds: ' . $ref->{err} );
    $self->eq_or_die( request_state( '.plans/current/P1-solo.md', 1 ), 'refused: not needed', 'R1 marked refused' );

    my $auto = $self->in_dir(
        '.workspace/P1',
        sub { return $self->verb_call( { config => { 'aapp.amendmentApprovalRequired' => 'false' } }, 'plan', 'amend', 'P-1', 'request', 'auto c', 'file', 'src/c.py' ); }
    );
    $self->eq_or_die( $auto->{exit}, 0, 'auto-approved R2 succeeds: ' . $auto->{err} );
    $self->eq_or_die( request_state( '.plans/current/P1-solo.md', 2 ), 'approved (auto)', 'R2 approved (auto)' );

    my $st = $self->verb_call( 'plan', 'amend', 'P-1', 'status', 'json' );
    $self->eq_or_die( $st->{exit}, 0, 'status json succeeds' );
    $self->true_or_die( AAPP::Tests::json_holds( $st->{out}, '"id": "P-1"' ), 'status json carries plan id' );
    return 1;
}

sub test_amend_group_requests_decisions_and_waits_for
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $req_held = $self->in_dir(
        '.workspace/P2',
        sub { return $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'request', 'touch m2', 'file', 'src/m2.py' ); }
    );
    $self->eq_or_die( $req_held->{exit}, 0, 'group request for held file recorded: ' . $req_held->{err} );
    my $app_held = $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'approve', '1' );
    $self->true_or_die( $app_held->{exit} != 0, 'approve refuses held file' );
    $self->match_or_die( $app_held->{out} . $app_held->{err}, qr/P-3/, 'names holding plan P-3' );

    my $st = $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'status', 'json' );
    $self->match_or_die( $st->{out}, qr/P-3/, 'status json reports waits_for P-3' );

    my $req_h = $self->in_dir(
        '.workspace/P2',
        sub { return $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'request', 'update shared', 'heading', 'Shared Decisions' ); }
    );
    $self->eq_or_die( $req_h->{exit}, 0, 'heading request R2 succeeds: ' . $req_h->{err} );
    my $app_h = $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'approve', '2' );
    $self->eq_or_die( $app_h->{exit}, 0, 'approve heading R2 succeeds: ' . $app_h->{err} );

    AAPP::Tests::plan_change( '.plans/current/P10-group.md', sub { return $_[0]->replace_line( 'Original shared decision.', 'Updated shared decision.' ); } );

    my $dec = $self->in_dir(
        '.workspace/P2',
        sub { return $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'decision', '2', 'aligned shared design' ); }
    );
    $self->eq_or_die( $dec->{exit}, 0, 'decision D1 commits: ' . $dec->{err} );
    my ($d1) = grep { $_->{k} == 1 } AAPP::Tests::plan_entries( '.plans/current/P10-group.md', 'decision' );
    $self->eq_or_die( $d1 ? "$d1->{heading} · R$d1->{r} · $d1->{reason}" : '', 'Shared Decisions · R2 · aligned shared design', 'D1 recorded' );
    $self->eq_or_die( request_state( '.plans/current/P10-group.md', 2 ), 'applied', 'R2 marked applied' );
    return 1;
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

sub test_amend_decision_stamps_its_section
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $req = $self->in_dir(
        '.workspace/P2',
        sub { return $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'request', 'new module', 'heading', '## Décision Module 🧩' ); }
    );
    $self->eq_or_die( $req->{exit}, 0, 'heading request R1 succeeds: ' . $req->{err} );
    my $app = $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'approve', '1' );
    $self->eq_or_die( $app->{exit}, 0, 'approve R1 succeeds: ' . $app->{err} );
    my $fence = join( "\n", '### ARCHITECTURE.md', '````markdown', '## Décision Module 🧩', 'Module text.', '````' );
    AAPP::Tests::plan_change( '.plans/current/P10-group.md', sub { return $_[0]->replace_line( '### ARCHITECTURE.md', $fence ); } );
    my $dec = $self->in_dir( '.workspace/P2', sub { return $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'decision', '1', 'new module' ); } );
    $self->eq_or_die( $dec->{exit}, 0, 'decision D1 commits: ' . $dec->{out} . $dec->{err} );
    $self->true_or_die( index( $dec->{err}, 'Wide character' ) < 0, 'no Wide character warning', $dec->{err} );
    my ( undef, $committed ) = AAPP::Git::History::show_many( ['HEAD:current/P10-group.md'], { dir => '.plans' } );
    $self->match_or_die( $committed->{'HEAD:current/P10-group.md'} // '', qr/^<!-- aapp-base: new -->\n````markdown\n## Décision Module 🧩$/m,
        'the committed section carries its base line' );
    $self->eq_or_die( $self->verb_call( 'active', 'P-10' )->{exit}, 0, 'bind checkout to group P-10' );
    my $greq = $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'request', 'update shared', 'heading', 'Shared Decisions' );
    $self->eq_or_die( $greq->{exit}, 0, 'heading request from group checkout succeeds: ' . $greq->{err} );
    $self->eq_or_die( $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'approve', '2' )->{exit}, 0, 'approve R2' );
    AAPP::Tests::plan_change( '.plans/current/P10-group.md', sub { return $_[0]->replace_line( 'Original shared decision.', 'Group updated.' ); } );
    my $gdec = $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'decision', '2', 'sync shared' );
    $self->eq_or_die( $gdec->{exit}, 0, 'decision D2 from group checkout commits: ' . $gdec->{out} . $gdec->{err} );
    return 1;
}

sub test_amend_withdraw_requests
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $lf = '.plans/current/P10-group.md';
    my $p2 = sub { my @args = @_; return $self->in_dir( '.workspace/P2', sub { return $self->verb_call( 'plan', 'amend', 'group', 'P-10', @args ); } ); };
    my $ok = sub { my ( $r, $what ) = @_; $self->eq_or_die( $r->{exit}, 0, "$what: " . $r->{out} . $r->{err} ); };

    $ok->( $p2->( 'request', 'fix shared', 'heading', 'Shared Decisions' ), 'heading request R1' );
    $ok->( $p2->( 'withdraw', '1', 'not needed' ), 'the requester withdraws pending R1' );
    $self->eq_or_die( request_state( $lf, 1 ), 'closed · withdrawn: not needed', 'R1 withdrawn with its why' );

    $ok->( $p2->( 'request', 'need x', 'file', 'src/x.py' ), 'file request R2' );
    $ok->( $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'approve', '2' ), 'approve R2' );
    my $other = $self->in_dir( '.workspace/P3', sub { return $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'withdraw', '2', 'mine now' ); } );
    $self->true_or_die( $other->{exit} != 0 && index( $other->{out} . $other->{err}, "P-2 withdraws it" ) >= 0, "another member cannot withdraw P-2's request", $other->{out} . $other->{err} );
    $ok->( $p2->( 'withdraw', 'R2', 'done otherwise' ), 'the requester withdraws approved R2' );
    $self->eq_or_die( request_state( $lf, 2 ), 'closed · withdrawn: done otherwise', 'R2 withdrawn' );

    $ok->( $p2->( 'request', 'land it', 'file', 'src/land.py', 'land', 'now' ), 'land now request R3' );
    $ok->( $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'approve', '3', 'land', 'now' ), 'approve R3 land now' );
    $self->true_or_die( -f '.plans/current/amend-P10-R3.md' && -d '.workspace/amend-P10-R3', 'R3 mini plan opened' );
    $ok->( $p2->( 'withdraw', '3', 'not landing' ), 'withdraw R3' );
    $self->true_or_die( !-e '.plans/current/amend-P10-R3.md' && !-e '.workspace/amend-P10-R3', 'its mini plan and worktree removed' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'status', '--porcelain' )->{out}, '', 'all committed' );

    $ok->( $p2->( 'request', 'need y', 'file', 'src/y.py' ), 'file request R4' );
    $ok->( $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'approve', '4' ), 'approve R4' );
    my $commit = $self->in_dir(
        '.workspace/P2',
        sub {
            File::Path::make_path('src');
            AAPP::Tests::write_text( 'src/y.py', "y = 1\n" );
            $self->ok_cmd( 'git', 'add', 'src/y.py' );
            return $self->verb_call( 'commit', 'feat: y', 'amendment', '4' );
        }
    );
    $ok->( $commit, 'R4 committed' );
    my $late = $p2->( 'withdraw', '4', 'too late' );
    $self->true_or_die( $late->{exit} != 0 && index( $late->{out} . $late->{err}, 'R4 is committed' ) >= 0, 'a committed request is not withdrawn', $late->{out} . $late->{err} );

    my $p3 = $self->in_dir( '.workspace/P3', sub { return $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'request', 'fix shared', 'heading', 'Shared Decisions' ); } );
    $ok->( $p3, 'P-3 heading request R5' );
    $ok->( $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'approve', '5' ), 'approve R5' );
    File::Path::make_path('.plans/done');
    $self->ok_cmd( 'git', '-C', '.plans', 'mv', 'current/P3-m2.md', 'done/P3-m2.md' );
    $self->git_or_die( 'archive P-3', AAPP::Git::Index::commit( 'plan(done): archive P-3', { dir => '.plans', hooks => 0 } ) );
    $ok->( $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'withdraw', '5', 'requester archived' ), 'an approver withdraws an archived requester\'s R5' );
    $self->eq_or_die( request_state( $lf, 5 ), 'closed · withdrawn: requester archived', 'R5 withdrawn' );
    return 1;
}

sub test_amend_request_refuses_second_open_request
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $p1 = sub { my @args = @_; return $self->in_dir( '.workspace/P1', sub { return $self->verb_call( 'plan', 'amend', 'P-1', @args ); } ); };
    $self->eq_or_die( $p1->( 'request', 'need b', 'file', 'src/b.py' )->{exit}, 0, 'R1 recorded' );
    my $dup = $p1->( 'request', 'other intent', 'file', 'src/b.py' );
    $self->true_or_die( $dup->{exit} != 0 && index( $dup->{out} . $dup->{err}, 'R1 holds `src/b.py`' ) >= 0 && index( $dup->{out} . $dup->{err}, 'withdraw 1' ) >= 0,
        'a second pending request refused, naming R1 and withdraw', $dup->{out} . $dup->{err} );
    $self->eq_or_die( $self->verb_call( 'plan', 'amend', 'P-1', 'approve', '1' )->{exit}, 0, 'R1 approved' );
    $self->true_or_die( $p1->( 'request', 'other intent', 'file', 'src/b.py' )->{exit} != 0, 'a second request while R1 is approved refused' );
    $self->eq_or_die( $p1->( 'withdraw', '1', 'other intent' )->{exit}, 0, 'R1 withdrawn by its requester' );
    my $again = $p1->( 'request', 'other intent', 'file', 'src/b.py' );
    $self->eq_or_die( $again->{exit}, 0, 'after the withdrawal a new request is recorded: ' . $again->{err} );
    $self->eq_or_die( request_state( '.plans/current/P1-solo.md', 2 ), 'pending', 'R2 pending' );
    $self->eq_or_die( $self->verb_call( 'plan', 'amend', 'P-1', 'approve', '2' )->{exit}, 0, 'R2 approved' );
    my $commit = $self->in_dir(
        '.workspace/P1',
        sub {
            File::Path::make_path('src');
            AAPP::Tests::write_text( 'src/b.py', "b = 1\n" );
            $self->ok_cmd( 'git', 'add', 'src/b.py' );
            return $self->verb_call( 'commit', 'feat: b', 'amendment', '2' );
        }
    );
    $self->eq_or_die( $commit->{exit}, 0, 'R2 committed: ' . $commit->{err} );
    my $next = $p1->( 'request', 'a further change', 'file', 'src/b.py' );
    $self->eq_or_die( $next->{exit}, 0, 'a committed request holds its file no more: ' . $next->{out} . $next->{err} );
    $self->eq_or_die( request_state( '.plans/current/P1-solo.md', 3 ), 'pending', 'R3 pending' );
    return 1;
}

sub test_amend_request_refuses_out_of_bounds_file
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $file = '.plans/current/P1-solo.md';
    my $text = AAPP::Tests::read_text($file);
    $text =~ s/^(- \[ \] `src\/a\.py` -> owned\n)/$1\n$AAPP::Doc::Plan::OOB_HEADING\n- [ ] `lib\/` -> excluded\n/m or die "no target line in $file\n";
    AAPP::Tests::write_text( $file, $text );
    $self->git_or_die( 'stage oob', AAPP::Git::Index::stage( ['current/P1-solo.md'], { dir => '.plans' } ) );
    $self->git_or_die( 'commit oob', AAPP::Git::Index::commit( 'plan(refine): P-1 out of bounds', { dir => '.plans', hooks => 0 } ) );
    my $p1 = sub { my @args = @_; return $self->in_dir( '.workspace/P1', sub { return $self->verb_call( 'plan', 'amend', 'P-1', @args ); } ); };
    my $r   = $p1->( 'request', 'need a contract', 'file', 'lib/docs/x.md' );
    my $all = $r->{out} . $r->{err};
    $self->true_or_die( $r->{exit} != 0 && index( $all, "`lib/docs/x.md` is under P-1's Out of Bounds 'lib/'" ) >= 0, 'a file under the Out of Bounds refused, naming the entry', $all );
    $self->eq_or_die( request_state( $file, 1 ), '', 'no request recorded' );
    my $ok = $p1->( 'request', 'need b', 'file', 'src/b.py' );
    $self->eq_or_die( $ok->{exit}, 0, 'a file outside it is recorded: ' . $ok->{err} );
    $self->eq_or_die( request_state( $file, 1 ), 'pending', 'R1 pending' );
    return 1;
}

sub test_amend_unchanged_decision_names_withdraw
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $req = $self->in_dir( '.workspace/P2', sub { return $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'request', 'fix shared', 'heading', 'Shared Decisions' ); } );
    $self->eq_or_die( $req->{exit}, 0, 'heading request R1: ' . $req->{err} );
    $self->eq_or_die( $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'approve', '1' )->{exit}, 0, 'R1 approved' );
    my $dec = $self->in_dir( '.workspace/P2', sub { return $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'decision', '1', 'already done' ); } );
    my $all = $dec->{out} . $dec->{err};
    $self->true_or_die( $dec->{exit} != 0 && index( $all, 'it has no changes' ) >= 0 && index( $all, 'aapp plan amend group P-10 withdraw 1 "<why>"' ) >= 0,
        'the refusal names withdraw', $all );
    $self->match_or_die( request_state( '.plans/current/P10-group.md', 1 ), qr/^approved\b/, 'R1 still approved' );
    return 1;
}

sub test_amend_land_now_worktree_and_lease
{
    my ($self) = @_;
    seed_solo_and_group($self);
    my $req = $self->in_dir(
        '.workspace/P2',
        sub { return $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'request', 'land helper', 'file', 'src/land.py', 'land', 'now' ); }
    );
    $self->eq_or_die( $req->{exit}, 0, 'land now request R1 succeeds: ' . $req->{err} );

    my $app = $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'approve', '1', 'land', 'now' );
    $self->eq_or_die( $app->{exit}, 0, 'approve land now opens mini plan: ' . $app->{err} );
    $self->true_or_die( -d '.workspace/amend-P10-R1', 'amendment worktree created' );
    $self->true_or_die( -f '.plans/current/amend-P10-R1.md', 'amendment mini plan created' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
