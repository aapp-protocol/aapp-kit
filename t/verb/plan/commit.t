package AAPP::T::Verb::Plan::Commit;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/commit.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    return 1;
}

sub seed_plan
{
    my ( $self, $name, $status, $extra ) = @_;
    $status //= '📝 Refining';
    $extra  //= '';
    my ( $xhead, $xbody ) = $extra =~ /^((?:\* \*\*[^\n]*\n)*)\n?(.*)$/s;
    my $body = <<"EOF";
# Plan P-1: Demo
* **Created:** 2026-11-15 | **Last Refined:** 2026-11-15
* **Target Issue / Milestone:** none
* **Plan ID:** P-1
* **Changelog:** Added: demo
* **Commit Mode:** atomic
* **Changelog Mode:** plan
* **Status:** $status
* **Base:** none
* **Group:** none
* **Commits:** none
$xhead<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->

## 1. Context & Architectural Goal
Demo goal.

$xbody
## 2. Technical Blueprint
Demo text.

## 3. Implementation Steps & Execution Checklist
- [ ] Task 1: demo

## 4. Blast Radius & System Boundaries
### 📂 Target Files (Modifications & Additions)
- [ ] `src/a.py` -> demo

## 6. Change Log & Refinement History
* **2026-11-15:** Drafted.
EOF
    AAPP::Tests::write_text( ".plans/current/$name", $body );
    $self->git_or_die( 'stage plan',  AAPP::Git::Index::stage( ["current/$name"], { dir => '.plans' } ) );
    $self->git_or_die( 'commit plan', AAPP::Git::Index::commit( "plan(draft): $name", { dir => '.plans', hooks => 0 } ) );
    return ".plans/current/$name";
}

sub test_commit_refuses_bad_input_and_no_change
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md' );
    my $miss = $self->verb_call( 'plan', 'commit' );
    $self->true_or_die( $miss->{exit} != 0, 'missing args exits non-zero' );

    my $unk = $self->verb_call( 'plan', 'commit', 'P-999', 'msg' );
    $self->true_or_die( $unk->{exit} != 0, 'unknown plan exits non-zero' );
    $self->match_or_die( $unk->{err} . $unk->{out}, qr/not found/i, 'unknown plan named' );

    my $clean = $self->verb_call( 'plan', 'commit', 'P-1', 'no edit' );
    $self->true_or_die( $clean->{exit} != 0, 'unchanged plan exits non-zero' );
    $self->match_or_die( $clean->{out} . $clean->{err}, qr/Nothing to commit/i, 'nothing to commit message' );
    $self->true_or_die( -f $pf, 'plan file remains' );
    return 1;
}

sub test_commit_refuses_overlong_subject
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md' );
    AAPP::Tests::write_text( $pf, AAPP::Tests::read_text($pf) . "* **2026-11-15:** edited.\n" );
    my ( undef, $before ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );

    my $long = 'x' x 60;
    my $r    = $self->verb_call( 'plan', 'commit', 'P-1', $long );
    $self->true_or_die( $r->{exit} != 0, 'overlong subject exits non-zero' );
    my ( undef, $after ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $after, $before, 'HEAD unchanged on overlong subject' );

    my $low = $self->verb_call( { config => { 'aapp.subjectMaxLen' => '30' } }, 'plan', 'commit', 'P-1', '1234567890123' );
    $self->true_or_die( $low->{exit} != 0, 'lowered aapp.subjectMaxLen enforced' );
    return 1;
}

sub test_commit_refuses_plan_out_of_order
{
    my ($self) = @_;
    my $pf   = seed_plan( $self, 'P1-demo.md' );
    my $base = AAPP::Tests::read_text($pf);
    my @cases = (
        [ 'a default section moved',  $base =~ s/(## 2\. Technical Blueprint\nDemo text\.\n\n)(## 3\.[^\n]*\n- \[ \] Task 1: demo\n\n)/$2$1/r, qr/'Technical Blueprint' is out of order|'Implementation Steps' is out of order/ ],
        [ 'a numbered own section',   $base =~ s/(## 6\.)/## 7. Own Notes\n- note\n\n$1/r,                                             qr/'Own Notes' carries the number 7/ ],
        [ 'a kit field out of place', $base =~ s/(\* \*\*Plan ID:\*\* P-1\n)(\* \*\*Changelog:[^\n]*\n)/$2$1/r,                         qr/the field '[^']+' is out of order/ ],
    );
    foreach my $c (@cases) {
        my ( $what, $text, $re ) = @{$c};
        AAPP::Tests::write_text( $pf, $text );
        my $r = $self->verb_call( 'plan', 'commit', 'P-1', 'hand edit' );
        $self->true_or_die( $r->{exit} != 0, "$what: refused" );
        $self->match_or_die( $r->{out} . $r->{err}, $re, "$what: named" );
    }
    AAPP::Tests::write_text( $pf, $base =~ s/Demo text\./Demo text, refined./r );
    my $ok = $self->verb_call( 'plan', 'commit', 'P-1', 'standard edit' );
    $self->eq_or_die( $ok->{exit}, 0, 'a standard plan commits: ' . $ok->{err} );
    return 1;
}

sub test_commit_refuses_locked_section_edit
{
    my ($self) = @_;
    my $pf   = seed_plan( $self, 'P1-demo.md', '🔷 Frozen' );
    my $text = AAPP::Tests::read_text($pf);
    $text =~ s/Demo text\./Changed blueprint./;
    AAPP::Tests::write_text( $pf, $text );

    my $r = $self->verb_call( 'plan', 'commit', 'P-1', 'edit blueprint' );
    $self->true_or_die( $r->{exit} != 0, 'locked §2 edit on frozen plan refused' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/Technical Blueprint|locked/i, 'names locked section' );
    return 1;
}

sub test_commit_refuses_vetoing_pre_refine
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md' );
    AAPP::Tests::write_text( $pf, AAPP::Tests::read_text($pf) . "* **2026-11-15:** edited.\n" );
    File::Path::make_path( '.agents/hooks', '.agents/skills/aapp-hooks' );
    my $script = "#!/bin/sh\necho vetoed >&2\nexit 1\n";
    AAPP::Tests::write_text( '.agents/hooks/pre-refine.sh', $script );
    chmod( 0755, '.agents/hooks/pre-refine.sh' );
    require Digest::SHA;
    AAPP::Tests::write_text(
        '.agents/skills/aapp-hooks/registry.tsv',
        "pre-refine\t.agents/hooks/pre-refine.sh\t" . Digest::SHA::sha256_hex($script) . "\t\tgate\n"
    );

    my ( undef, $before ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $r = $self->verb_call( 'plan', 'commit', 'P-1', 'blocked by hook' );
    $self->true_or_die( $r->{exit} != 0, 'vetoing pre-refine exits non-zero' );
    my ( undef, $after ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $after, $before, 'HEAD unchanged when pre-refine vetoes' );
    return 1;
}

sub test_commit_stages_only_plan_and_stamps_group
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-group.md', '📝 Refining', "* **Members:** P-2\n\n## Architecture & Codemap\n### P-2\n" );
    AAPP::Tests::write_text( '.plans/pickup.md', "- [ ] Idea: keep unstaged\n" );
    $self->git_or_die( 'stage other', AAPP::Git::Index::stage( ['pickup.md'], { dir => '.plans' } ) );
    AAPP::Tests::write_text( $pf, AAPP::Tests::read_text($pf) . "* **2026-11-15:** refined.\n" );

    $self->enable_log();
    my $r = $self->verb_call( 'plan', 'commit', 'P-1', 'refine group' );
    $self->eq_or_die( $r->{exit}, 0, 'commit succeeds: ' . $r->{err} );
    my ( undef, $subj ) = AAPP::Git::History::message( 'HEAD', { dir => '.plans' } );
    $self->match_or_die( $subj, qr/^plan\(refine\): P-1 refine group/, 'commit subject format' );
    my ( undef, $staged ) = AAPP::Git::Index::staged_paths( { dir => '.plans' } );
    $self->true_or_die( ( grep { $_ eq 'pickup.md' } @$staged ), 'other staged .plans file left untouched' );
    my $ev = $self->event_or_die( $r, 'refine', 'refine' );
    $self->eq_or_die( $ev->{id},        'P-1',  'refine event id' );
    $self->eq_or_die( $ev->{subaction}, 'edit', 'refine event subaction' );
    return 1;
}

sub test_commit_owner_check_across_worktrees
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-dev.md', '⚡ In Development' );
    File::Path::make_path('.workspace/P1') if !-d '.workspace/P1';
    $self->git_or_die( 'add plan worktree', AAPP::Git::Worktree::worktree_add( '.workspace/P1', 'plan/P1-dev', { base => 'HEAD' } ) );
    # Bind via the worktree gitdir buffer
    my ( undef, $wt_gd ) = AAPP::Git::git_dir( { dir => '.workspace/P1' } );
    AAPP::Tests::write_text( "$wt_gd/aapp_active_plan", "P-1\n" );

    my $text = AAPP::Tests::read_text($pf);
    $text =~ s/- \[ \] Task 1: demo/- [x] Task 1: demo/;
    AAPP::Tests::write_text( $pf, $text );

    my $main = $self->verb_call( 'plan', 'commit', 'P-1', 'tick from main' );
    $self->true_or_die( $main->{exit} != 0, 'main checkout refused for ⚡ plan' );
    $self->match_or_die( $main->{out} . $main->{err}, qr/aapp issue log/i, 'refusal points to aapp issue log' );

    my $wt = $self->in_dir( '.workspace/P1', sub { return $self->verb_call( 'plan', 'commit', 'P-1', 'tick from worktree' ); } );
    $self->eq_or_die( $wt->{exit}, 0, 'plan worktree commits tick: ' . $wt->{err} );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
