package AAPP::T::Verb::Plan::Start;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/start.t
# Checks only: each reads the snapshot of its action (t/actions/E2.pm; inventory .plans/pickup/salvage/start.md).

our %NEEDS = (
    ( map { ( $_ => ['A045'] ) } qw(test_refuses_unfrozen_plan test_refuses_from_planning_worktree) ),
    ( map { ( $_ => ['A046'] ) } qw(test_activates_frozen_plan test_records_base_sha_and_branch) ),
    test_restart_keeps_first_base => [ 'A046', 'A047' ],
    ( map { ( $_ => ['A047'] ) } qw(test_restart_keeps_filled_block_and_scratch test_restart_writes_missing_scratch_only test_restart_in_development_writes_nothing) ),
    test_start_unblocks_when_issues_closed => ['A052'],
    ( map { ( $_ => ['A048'] ) } qw(test_refuses_shared_target test_shared_docs_do_not_block_start test_shared_code_file_still_blocks_start) ),
    ( map { ( $_ => ['A052'] ) } qw(test_refuses_target_with_pending_fix test_starts_once_blocker_promoted_shared_docs_never_gate
          test_restart_of_started_plan_not_gated_by_blocker) ),
    test_refuses_plan_bound_in_other_worktree => ['A053'],
    test_worktree_off_changes_nothing         => ['A046'],
    ( map { ( $_ => ['A060'] ) } qw(test_worktree_start_creates_branch_links_and_records test_worktree_start_refuses_existing_branch_or_path
          test_worktree_start_dirty_primary_only_notice test_worktree_tokens_override_templates) ),
    ( map { ( $_ => ['A082'] ) } qw(test_worktree_on_start_rename_is_recorded test_worktree_failing_on_start_rolls_back test_worktree_failing_link_or_commit_rolls_back
          test_start_refuses_dirty_plan) ),
    ( map { ( $_ => ['A083'] ) } qw(test_worktree_session_runs_detached_with_placeholders test_worktree_session_failure_only_warns
          test_worktree_base_remote_only_no_track test_worktree_base_falls_back_to_default_branch test_worktree_refuses_without_base_branch) ),
    ( map { ( $_ => ['A071'] ) } qw(test_member_start_branches_from_feature_branch test_member_start_refuses_unstarted_group test_member_start_points_at_group_guide) ),
    ( map { ( $_ => ['A046'] ) } qw(test_start_fills_invariants test_start_writes_execution_skeleton) ),
    ( map { ( $_ => ['A054'] ) } qw(test_start_replaces_a_full_block test_start_refuses_plan_without_markers test_refused_start_keeps_scratch) ),
);

# Usage     : filled($self, $case)
# Purpose   : The case's plan holds one marker pair with the kit's invariants between, its start marker as drafted.
# Returns   : 1; dies on the first miss.
sub filled
{
    my ( $self, $c ) = @_;
    $self->eq_or_die( scalar( () = $c->{text} =~ /^<!-- AAPP-PROTOCOL:START /mg ), 1, "$c->{id}: one start marker" );
    $self->eq_or_die( scalar( () = $c->{text} =~ /^<!-- AAPP-PROTOCOL:END -->$/mg ), 1, "$c->{id}: one end marker" );
    my $inner = AAPP::T::Actions::E2::protocol_inner( $c->{text} ) // '';
    $self->eq_or_die( $inner, AAPP::T::Actions::E2::kit_invariants( $self->{kit} ), "$c->{id}: the kit's invariants between the markers" );
    $self->true_or_die( has( $inner, '**Project Rules**' ), "$c->{id}: ending with the Project Rules item" );
    return 1;
}

sub test_start_fills_invariants
{
    my ($self) = @_;
    my $c = case( $self, 'A046', 'start' );
    started( $self, $c );
    filled( $self, $c );
    return 1;
}

sub test_start_writes_execution_skeleton
{
    my ($self) = @_;
    my $c = case( $self, 'A046', 'start' );
    started( $self, $c );
    $self->eq_or_die( $c->{scratch} // '', AAPP::Tests::read_text("$self->{kit}/templates/checklists/execution-scratch.md"), 'the scratch file holds the execution skeleton' );
    $self->true_or_die( has( $c->{scratch} // '', '## Handoff State' ), 'its Handoff State section' );
    return 1;
}

sub test_start_replaces_a_full_block
{
    my ($self) = @_;
    my $c = case( $self, 'A054', 'full' );
    started( $self, $c );
    filled( $self, $c );
    $self->true_or_die( !has( $c->{text}, 'Old rule.' ), 'the older invariants replaced', $c->{text} );
    return 1;
}

sub test_start_refuses_plan_without_markers
{
    my ($self) = @_;
    my $c = case( $self, 'A054', 'bare' );
    refused( $self, $c );
    $self->true_or_die( has( $c->{all}, 'no protocol marker' ), 'naming the missing marker', $c->{all} );
    $self->true_or_die( $c->{head_same},   'nothing committed' );
    $self->true_or_die( $c->{buffer_same}, 'the buffer unchanged' );
    return 1;
}

sub test_refused_start_keeps_scratch
{
    my ($self) = @_;
    my $c = case( $self, 'A054', 'bare' );
    refused( $self, $c );
    $self->true_or_die( $c->{scratch_same}, 'the scratch file as it was', $c->{scratch} // '(missing)' );
    return 1;
}

# Usage     : my $c = case($self, 'A048', 'shared_code')
# Purpose   : One start case of an action: its facts, with the call's exit and output (all = stdout and stderr).
# Returns   : { exit, all, id, text, same, head_same, buffer, buffer_same, ... }.
sub case
{
    my ( $self, $id, $name ) = @_;
    my $snap = $self->action($id);
    my $r    = $snap->{results}{$name} // die AAPP::Tests::where() . ": $id has no call '$name'\n";
    return { %{ $snap->{facts}{$name} }, exit => $r->{exit}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

# Usage     : my $yes = has($text, $part)
# Purpose   : Whether the text holds the part literally.
# Returns   : 1 or ''.
sub has { my ( $text, $part ) = @_; return index( $text, $part ) >= 0 ? 1 : ''; }

# Usage     : started($self, $case)
# Purpose   : A start that succeeded: exit 0 and the plan In Development.
# Returns   : 1; dies on the first miss.
sub started
{
    my ( $self, $c ) = @_;
    $self->true_or_die( $c->{exit} == 0, "$c->{id}: exit 0", $c->{all} );
    $self->eq_or_die( value_of( $c, 'Status' ), '⚡ In Development', "$c->{id}: in development" );
    return 1;
}

# Usage     : refused($self, $case)
# Purpose   : A start refused with exit 1, the plan unchanged.
# Returns   : 1; dies on the first miss.
sub refused
{
    my ( $self, $c ) = @_;
    $self->true_or_die( $c->{exit} == 1, "$c->{id}: exit 1", $c->{all} );
    $self->true_or_die( $c->{same}, "$c->{id}: the plan unchanged" );
    return 1;
}

# Usage     : my $value = value_of($case, 'Base')
# Purpose   : A header field of the case's plan text, read through AAPP::Doc::Plan.
# Returns   : The value, or ''.
sub value_of { my ( $c, $field ) = @_; return AAPP::Tests::text_value( $c->{text}, $field ) // ''; }

# Usage     : my $base = base_of($case)
# Purpose   : The plan's Base entry, through its parser.
# Returns   : { sha, branch }, or {}.
sub base_of { my ($c) = @_; return AAPP::Doc::Head::base_parse( value_of( $c, 'Base' ) ) // {}; }

sub test_activates_frozen_plan
{
    my ($self) = @_;
    my $c = case( $self, 'A046', 'start' );
    started( $self, $c );
    $self->eq_or_die( $c->{buffer}, 'P-1', 'the buffer' );
    $self->true_or_die( has( $c->{text}, 'Plan activated into ⚡ In Development via start.' ), 'the changelog line' );
    $self->eq_or_die( $c->{subject},   'plan(start): activate P-1 into development', 'the commit subject' );
    $self->eq_or_die( $c->{porcelain}, '', 'committed' );
    return 1;
}

sub test_refuses_unfrozen_plan { my ($self) = @_; return refused( $self, case( $self, 'A045', 'unfrozen' ) ); }

sub test_refuses_shared_target
{
    my ($self) = @_;
    my $c = case( $self, 'A048', 'shared_code' );
    refused( $self, $c );
    $self->true_or_die( has( $c->{all}, 'Activation Gate' ), 'at the Activation Gate', $c->{all} );
    $self->true_or_die( $c->{buffer_same}, 'the buffer unchanged' );
    return 1;
}

sub test_records_base_sha_and_branch
{
    my ($self) = @_;
    my $c = case( $self, 'A046', 'start' );
    $self->eq_or_die( value_of( $c, 'Base' ), "`$c->{sha}` ($c->{branch})", 'the Base line' );
    return 1;
}

sub test_refuses_from_planning_worktree
{
    my ($self) = @_;
    my $c = case( $self, 'A045', 'planning' );
    refused( $self, $c );
    $self->eq_or_die( value_of( $c, 'Status' ), '🔷 Frozen', 'still frozen' );
    $self->true_or_die( $c->{buffer_same}, 'no buffer bound' );
    return 1;
}

sub test_restart_keeps_first_base
{
    my ($self) = @_;
    my $first = case( $self, 'A046', 'start' );
    my $again = case( $self, 'A047', 'restart' );
    $self->eq_or_die( $again->{exit}, 0, 'exit' );
    $self->eq_or_die( value_of( $again, 'Base' ), "`$first->{sha}` ($first->{branch})", 'the first Base kept' );
    return 1;
}

sub test_restart_keeps_filled_block_and_scratch
{
    my ($self) = @_;
    my $c = case( $self, 'A047', 'restart' );
    $self->eq_or_die( $c->{exit}, 0, 'exit', $c->{all} );
    $self->eq_or_die( AAPP::T::Actions::E2::protocol_inner( $c->{text} ) // '', "<!-- AAPP-INVARIANTS v0.0.1 -->\n> 1. Old rule.\n", 'the filled block kept' );
    $self->eq_or_die( $c->{scratch} // '', "# notes\n", 'the scratch file kept' );
    return 1;
}

sub test_restart_writes_missing_scratch_only
{
    my ($self) = @_;
    my $c = case( $self, 'A047', 'restart_bare' );
    $self->eq_or_die( $c->{exit}, 0, 'exit', $c->{all} );
    $self->true_or_die( $c->{same},      'the plan text unchanged: the empty block not filled' );
    $self->true_or_die( $c->{head_same}, 'the plans HEAD unchanged: no commit' );
    $self->eq_or_die( $c->{scratch} // '', AAPP::Tests::read_text("$self->{kit}/templates/checklists/execution-scratch.md"), 'the missing scratch file written' );
    return 1;
}

sub test_restart_in_development_writes_nothing
{
    my ($self) = @_;
    my $c = case( $self, 'A047', 'restart' );
    $self->eq_or_die( $c->{exit}, 0, 'exit', $c->{all} );
    $self->true_or_die( $c->{same},      'the plan text unchanged: no change-log line' );
    $self->true_or_die( $c->{head_same}, 'the plans HEAD unchanged: no commit' );
    return 1;
}

sub test_start_unblocks_when_issues_closed
{
    my ($self) = @_;
    my $c = case( $self, 'A052', 'closed_block' );
    started( $self, $c );
    $self->eq_or_die( value_of( $c, 'Blocked On' ), '', 'Blocked On gone' );
    $self->true_or_die( has( $c->{all}, 'unblocked' ), 'the unblock named', $c->{all} );
    return 1;
}

sub test_refuses_plan_bound_in_other_worktree
{
    my ($self) = @_;
    my $c = case( $self, 'A053', 'elsewhere' );
    refused( $self, $c );
    $self->true_or_die( $c->{all} =~ /bound|worktree/i, 'naming the worktree', $c->{all} );
    $self->true_or_die( $c->{buffer_same}, 'the buffer unchanged' );
    return 1;
}

sub test_refuses_target_with_pending_fix
{
    my ($self) = @_;
    my $c = case( $self, 'A052', 'pending' );
    refused( $self, $c );
    $self->true_or_die( has( $c->{all}, 'src/l05.py has a pending fix (#80)' ), 'naming the code file fix', $c->{all} );
    $self->true_or_die( !has( $c->{all}, '#81' ), 'the shared doc fix not named' );
    $self->true_or_die( $c->{head_same},   'nothing committed' );
    $self->true_or_die( $c->{buffer_same}, 'the buffer unchanged' );
    return 1;
}

sub test_starts_once_blocker_promoted_shared_docs_never_gate { my ($self) = @_; return started( $self, case( $self, 'A052', 'promoted' ) ); }

sub test_restart_of_started_plan_not_gated_by_blocker
{
    my ($self) = @_;
    my $c = case( $self, 'A052', 'restart' );
    started( $self, $c );
    $self->true_or_die( !has( $c->{all}, 'pending fix' ), 'no pending-fix gate', $c->{all} );
    return 1;
}

sub test_shared_docs_do_not_block_start
{
    my ($self) = @_;
    my $c = case( $self, 'A048', 'shared_doc' );
    started( $self, $c );
    $self->true_or_die( has( $c->{all}, 'Shared Doc' ), 'the Shared Doc notice', $c->{all} );
    $self->true_or_die( has( $c->{all}, 'README.md' ),  'naming the doc' );
    return 1;
}

sub test_implemented_plan_still_holds_its_targets
{
    my ($self) = @_;
    $self->fresh_repo('start-implemented-holds');
    my $done = AAPP::T::Actions::E0::draft( $self, 'finished' );
    AAPP::T::Actions::E0::prep( $self, $done, 'a.py' );
    AAPP::T::Actions::E0::verb_ok( $self, 'freeze-start', $done );
    AAPP::Tests::plan_set( AAPP::T::Actions::E0::plan_file($done), Status => '🏁 Implemented' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "$done implemented" );
    AAPP::T::Actions::E0::verb_ok( $self, 'active', 'clear' );
    my $next = AAPP::T::Actions::E0::draft( $self, 'next-one' );
    AAPP::T::Actions::E0::prep( $self, $next, 'a.py' );
    AAPP::T::Actions::E0::verb_ok( $self, 'freeze', $next );
    my $r   = $self->verb_call( 'start', $next );
    my $all = AAPP::Tests::output_text($r);
    $self->eq_or_die( $r->{exit}, 1, 'a target an implemented plan holds refuses the start', $all );
    $self->match_or_die( $all, qr/Activation Gate/, 'at the Activation Gate', $all );
    $self->match_or_die( $all, qr{src/a\.py}, 'naming the file', $all );
    return 1;
}

sub test_shared_code_file_still_blocks_start
{
    my ($self) = @_;
    my $c = case( $self, 'A048', 'shared_code' );
    refused( $self, $c );
    $self->true_or_die( has( $c->{all}, 'Activation Gate' ), 'at the Activation Gate', $c->{all} );
    $self->true_or_die( has( $c->{all}, 'src/s01.py' ),      'naming the file' );
    return 1;
}

sub test_pattern_target_blocks_start
{
    my ($self) = @_;
    $self->fresh_repo('start-pattern-target');
    my $holder = AAPP::T::Actions::E0::draft( $self, 'holder' );
    AAPP::T::Actions::E0::prep( $self, $holder, '*.py' );
    AAPP::T::Actions::E0::verb_ok( $self, 'freeze-start', $holder );
    AAPP::T::Actions::E0::verb_ok( $self, 'active',       'clear' );
    my $next = AAPP::T::Actions::E0::draft( $self, 'next-one' );
    AAPP::T::Actions::E0::prep( $self, $next, 'a.py' );
    AAPP::T::Actions::E0::verb_ok( $self, 'freeze', $next );
    my $r   = $self->verb_call( 'start', $next );
    my $all = AAPP::Tests::output_text($r);
    $self->eq_or_die( $r->{exit}, 1, 'a file under another plan\'s pattern refuses the start', $all );
    $self->true_or_die( has( $all, "Shares Target File 'src/a.py' with in-flight plan '$holder' (its 'src/*.py')!" ), 'both entries named', $all );
    return 1;
}

sub test_pending_fix_under_pattern_blocks_start
{
    my ($self) = @_;
    $self->fresh_repo('start-pattern-pending-fix');
    my $incub  = AAPP::Config::issue_status_render('incubated');
    my $row    = "| #80 | `High` | `CORE` | 2026-09-01 | `src/l05.py` | Q breaks. |  | $incub |  |\n";
    my $issues = AAPP::Tests::read_text('.plans/ISSUES.md')          =~ s/(\n\| :---[^\n]*\n)/$1$row/r;
    my $queue  = AAPP::Tests::read_text('.plans/issues_road_map.md') =~ s/^(## 🧱 Plan Blockers\n)/$1- [ ] #80 -> Q breaks. (blocks P-1)\n/mr;
    AAPP::Tests::write_text( '.plans/ISSUES.md',          $issues );
    AAPP::Tests::write_text( '.plans/issues_road_map.md', $queue );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: blocker #80' );
    my $id = AAPP::T::Actions::E0::draft( $self, 'by-pattern' );
    AAPP::T::Actions::E0::prep( $self, $id, '*.py' );
    AAPP::T::Actions::E0::verb_ok( $self, 'freeze', $id );
    my $r   = $self->verb_call( 'start', $id );
    my $all = AAPP::Tests::output_text($r);
    $self->eq_or_die( $r->{exit}, 1, 'a pending fix under the plan\'s pattern refuses the start', $all );
    $self->true_or_die( has( $all, 'src/l05.py has a pending fix (#80)' ), 'naming the file and its fix', $all );
    return 1;
}

# Usage     : rolled_back($self, $case)
# Purpose   : A worktree start that failed and left no worktree, branch, plans commit or plan change.
# Returns   : 1; dies on the first miss.
sub test_start_refuses_dirty_plan
{
    my ($self) = @_;
    my $c = case( $self, 'A082', 'dirty' );
    rolled_back( $self, $c );
    $self->true_or_die( has( $c->{all}, "has uncommitted edits; commit them with 'aapp plan commit $c->{id}" ), 'naming aapp plan commit', $c->{all} );
    return 1;
}

sub rolled_back
{
    my ( $self, $c ) = @_;
    $self->true_or_die( $c->{exit} != 0, "$c->{id}: refused" );
    $self->true_or_die( !$c->{dir_exists},    'no worktree' );
    $self->true_or_die( !$c->{branch_exists}, 'no branch' );
    $self->true_or_die( $c->{same},           'the plan as it was, uncommitted edits kept' );
    $self->true_or_die( $c->{head_same},      'no plans commit' );
    $self->true_or_die( $c->{buffer_same},    'the main buffer unchanged' );
    return 1;
}

sub test_worktree_start_creates_branch_links_and_records
{
    my ($self) = @_;
    my $c = case( $self, 'A060', 'alpha' );
    started( $self, $c );
    $self->eq_or_die( $c->{wt_branch}, $c->{branch},  'the templated branch' );
    $self->eq_or_die( $c->{wt_head},   $c->{dev_sha}, 'cut from develop' );
    $self->true_or_die( !$c->{upstream}, 'no upstream' );
    foreach my $link (qw(.githooks .agents .plans .claude)) {
        $self->true_or_die( $c->{links}{$link} ne '' && $c->{links}{$link} !~ m{^/}, "$link a relative link", $c->{links}{$link} );
        $self->true_or_die( $c->{exclude} =~ /^\Q\/$link\E$/m, "/$link excluded" );
    }
    $self->true_or_die( $c->{exclude} =~ m{^/\.workspace$}m, '/.workspace excluded' );
    $self->eq_or_die( $c->{wt_status}, '',        'a clean worktree' );
    $self->eq_or_die( $c->{wt_buffer}, $c->{id}, 'bound in the worktree' );
    $self->true_or_die( $c->{buffer_same}, 'the main buffer unchanged' );
    $self->eq_or_die( value_of( $c, 'Worktree' ), "$c->{path} ($c->{branch})", 'the Worktree line' );
    $self->eq_or_die( value_of( $c, 'Base' ),     "`$c->{dev_sha}` (develop)", 'the Base line' );
    $self->true_or_die( has( $c->{all}, $c->{path} ), 'the output names the worktree', $c->{all} );
    return 1;
}

sub test_worktree_start_refuses_existing_branch_or_path
{
    my ($self) = @_;
    foreach my $name (qw(existing_branch existing_path)) {
        my $c = case( $self, 'A060', $name );
        $self->true_or_die( $c->{exit} != 0, "$name: refused" );
        $self->true_or_die( $c->{all} =~ /exists/i, "$name: naming what exists", $c->{all} );
        $self->true_or_die( $c->{same},        "$name: the plan unchanged" );
        $self->true_or_die( $c->{buffer_same}, "$name: the buffer unchanged" );
    }
    return 1;
}

sub test_worktree_start_dirty_primary_only_notice
{
    my ($self) = @_;
    my $c = case( $self, 'A060', 'dirty' );
    $self->true_or_die( $c->{exit} == 0, 'exit 0', $c->{all} );
    $self->true_or_die( $c->{all} =~ /uncommitted changes stay in the primary/i, 'the notice', $c->{all} );
    return 1;
}

sub test_worktree_tokens_override_templates
{
    my ($self) = @_;
    my $c = case( $self, 'A060', 'tokens' );
    $self->true_or_die( $c->{exit} == 0, 'exit 0', $c->{all} );
    $self->eq_or_die( $c->{custom}, 'feat/gamma', 'the worktree on the named branch' );
    $self->eq_or_die( value_of( $c, 'Worktree' ), '../custom-gamma (feat/gamma)', 'the Worktree line' );
    return 1;
}

sub test_worktree_off_changes_nothing
{
    my ($self) = @_;
    my $c = case( $self, 'A046', 'start' );
    $self->eq_or_die( $c->{setting}, 'off', 'planWorktrees' );
    started( $self, $c );
    $self->eq_or_die( value_of( $c, 'Worktree' ), '', 'no Worktree line' );
    $self->eq_or_die( $c->{worktrees}, $c->{worktrees_before}, 'no worktree added' );
    $self->eq_or_die( $c->{buffer},    'P-1', 'bound in the checkout' );
    return 1;
}

sub test_worktree_on_start_rename_is_recorded
{
    my ($self) = @_;
    my $c = case( $self, 'A082', 'rename' );
    $self->true_or_die( $c->{exit} == 0, 'exit 0', $c->{all} );
    $self->true_or_die( $c->{moved},       'the worktree moved' );
    $self->true_or_die( !$c->{dir_exists}, 'none at the old path' );
    $self->eq_or_die( value_of( $c, 'Worktree' ), ".workspace/P$c->{n}-moved (team/plan/P$c->{n}-$c->{slug})", 'the Worktree line' );
    $self->true_or_die( has( $c->{all}, $c->{abs} ), 'the output names the moved worktree', $c->{all} );
    return 1;
}

sub test_worktree_failing_on_start_rolls_back { my ($self) = @_; return rolled_back( $self, case( $self, 'A082', 'on_start' ) ); }

sub test_worktree_failing_link_or_commit_rolls_back
{
    my ($self) = @_;
    my $link = case( $self, 'A082', 'link' );
    rolled_back( $self, $link );
    $self->true_or_die( has( $link->{all}, '.claude' ), 'naming the link', $link->{all} );
    return rolled_back( $self, case( $self, 'A082', 'commit' ) );
}

sub test_worktree_session_runs_detached_with_placeholders
{
    my ($self) = @_;
    my $c = case( $self, 'A083', 'session' );
    $self->true_or_die( $c->{exit} == 0, 'exit 0', $c->{all} );
    $self->eq_or_die( $c->{early}, 0,          'start did not wait for the session' );
    $self->eq_or_die( $c->{line},  $c->{want}, 'the placeholders and environment' );
    return 1;
}

sub test_worktree_session_failure_only_warns
{
    my ($self) = @_;
    my $c = case( $self, 'A083', 'no_session' );
    $self->true_or_die( $c->{exit} == 0, 'exit 0', $c->{all} );
    $self->true_or_die( $c->{all} =~ /session/i, 'a warning', $c->{all} );
    $self->true_or_die( has( $c->{all}, 'cd ' ), 'how to enter the worktree' );
    return 1;
}

sub test_worktree_base_remote_only_no_track
{
    my ($self) = @_;
    my $c = case( $self, 'A083', 'remote_only' );
    $self->true_or_die( $c->{exit} == 0, 'exit 0', $c->{all} );
    $self->eq_or_die( $c->{plan_sha}, $c->{remote_sha}, 'cut from the remote branch' );
    $self->true_or_die( !$c->{upstream}, 'tracking nothing' );
    $self->true_or_die( base_of($c)->{quoted} && base_of($c)->{branch} eq 'remote-only/dev', 'the Base line', value_of( $c, 'Base' ) );
    return 1;
}

sub test_worktree_base_falls_back_to_default_branch
{
    my ($self) = @_;
    my $c = case( $self, 'A083', 'default' );
    $self->true_or_die( $c->{exit} == 0, 'exit 0', $c->{all} );
    $self->true_or_die( base_of($c)->{quoted} && base_of($c)->{branch} eq 'main', 'the Base on main', value_of( $c, 'Base' ) );
    return 1;
}

sub test_worktree_refuses_without_base_branch
{
    my ($self) = @_;
    my $c = case( $self, 'A083', 'no_base' );
    $self->true_or_die( $c->{exit} != 0, 'refused' );
    $self->true_or_die( $c->{all} =~ /base branch/i, 'naming the base branch', $c->{all} );
    $self->true_or_die( $c->{same}, 'the plan unchanged' );
    return 1;
}

sub test_member_start_branches_from_feature_branch
{
    my ($self) = @_;
    my $c = case( $self, 'A071', 'member' );
    started( $self, $c );
    $self->eq_or_die( $c->{wt_head}, $c->{group_sha}, 'cut at the feature branch' );
    $self->true_or_die( base_of($c)->{sha} eq $c->{group_sha} && index( base_of($c)->{branch}, 'feature/' ) == 0, 'the Base on the feature branch', value_of( $c, 'Base' ) );
    $self->eq_or_die( value_of( $c, 'Group' ), 'P-9', 'the Group line' );
    return 1;
}

sub test_member_start_refuses_unstarted_group
{
    my ($self) = @_;
    my $c = case( $self, 'A071', 'unstarted' );
    $self->true_or_die( $c->{exit} != 0, 'refused' );
    $self->true_or_die( has( $c->{all}, 'P-16' ), 'naming the group', $c->{all} );
    $self->true_or_die( $c->{same},        'the plan unchanged' );
    $self->true_or_die( !$c->{dir_exists}, 'no worktree' );
    return 1;
}

sub test_member_start_points_at_group_guide
{
    my ($self) = @_;
    my $c    = case( $self, 'A071', 'member' );
    my $file = $c->{group_file} =~ s{^\.plans/}{}r;
    $self->true_or_die(
        has( $c->{all}, "Guide        : member of group P-9: read its specification before coding: 'aapp group spec P-9', or .plans/$file up to <!-- AAPP-GROUP-SPEC:END -->." ),
        'the Guide line', $c->{all} );
    return 1;
}

sub test_plan_start_switches_group
{
    my ($self) = @_;
    $self->fresh_repo('plan-start-group');
    my ( $gid, $file, $branch ) = $self->group_drafted('switch-start');
    my $r = $self->verb_call( 'plan', 'start', $gid, 'base', $branch );
    $self->eq_or_die( $r->{exit}, 0, 'aapp plan start <gid> runs', AAPP::Tests::output_text($r) );
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Feature Branch' ), 'feature/switch-start', "group start's feature branch" );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out} =~ s/\s+\z//r, "group(start): $gid on feature/switch-start", "group start's commit" );
    $self->eq_or_die( scalar( grep { $_->{command} eq 'start' && $_->{event} eq 'start' && ( $_->{data}{type} // '' ) eq 'group' } @{ $r->{events} } ), 1, 'its one start event, of a group' );
    return 1;
}

sub test_switch_refuses_malformed_and_unknown_id
{
    my ($self) = @_;
    $self->fresh_repo('switch-ids');
    my $bad = $self->verb_call( 'plan', 'start', 'no-such-slug' );
    $self->eq_or_die( $bad->{exit}, 1, 'a malformed id is refused' );
    $self->match_or_die( AAPP::Tests::output_text($bad), qr/'no-such-slug' is no plan id/, 'by the switch' );
    my $unknown = $self->verb_call( 'plan', 'start', 'P-999' );
    $self->eq_or_die( $unknown->{exit}, 1, 'an unknown id is refused' );
    $self->match_or_die( AAPP::Tests::output_text($unknown), qr/No plan P-999 in \.plans\/current\//, 'by the switch' );
    return 1;
}

# Usage     : my ($gid, $member_file, $parent) = parent_member($self, $start_group)
# Purpose   : In a fresh repository with plan worktrees on: a group under '* **Landing:** parent', frozen
#             (and started on the current branch when $start_group), and a frozen member P-90 of it.
# Returns   : The group's id, the member's file and the parent branch.
sub parent_member
{
    my ( $self, $start_group ) = @_;
    $self->fresh_repo( $start_group ? 'parent-member' : 'parent-unstarted' );
    $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'on' );
    my ( $gid, undef, $parent ) = $self->group_drafted( 'landing-parent', 'unfrozen' );
    foreach my $call ( [ 'group', 'landing', $gid, 'parent' ], [ 'plan', 'freeze', $gid ], $start_group ? [ 'group', 'start', $gid, 'base', $parent ] : () ) {
        my $r = $self->verb_call( @{$call} );
        die AAPP::Tests::where() . ": @{$call} exited $r->{exit}\n" . AAPP::Tests::output_text($r) if $r->{exit} != 0;
    }
    my $file = '.plans/current/P90-member.md';
    AAPP::Tests::plan_write(
        $file,
        AAPP::Tests::plan_fixture(
            'Plan P-90: Member',
            [ 'Target Issue' => 'none', 'Plan ID' => 'P-90', Status => '🔷 Frozen', Base => 'none', Group => $gid ],
            [ '<!-- AAPP-PROTOCOL:START v0.9.0 -->', '<!-- AAPP-PROTOCOL:END -->' ],
            [ 'Technical Blueprint', 'Member text.' ],
            [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => 'src/member.py', why => 'the member' } ) ]
        )
    );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture: a member of a parent group' );
    return ( $gid, $file, $parent );
}

sub test_parent_member_start_branches_from_parent
{
    my ($self) = @_;
    my ( $gid, $file, $parent ) = parent_member( $self, 1 );
    my $sha = $self->ok_cmd( 'git', 'rev-parse', '--short', $parent )->{out} =~ s/\s+\z//r;
    my $r   = $self->verb_call( 'plan', 'start', 'P-90' );
    $self->eq_or_die( $r->{exit}, 0, 'the member starts: ' . AAPP::Tests::output_text($r) );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.workspace/P90', 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+\z//r, $sha, "its worktree cut at the parent's tip" );
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Base' ), "`$sha` ($parent)", 'its Base records the parent' );
    return 1;
}

sub test_parent_member_start_refuses_unstarted_group
{
    my ($self) = @_;
    my ( $gid, $file ) = parent_member( $self, 0 );
    my $before = AAPP::Tests::read_text($file);
    my $r      = $self->verb_call( 'plan', 'start', 'P-90' );
    $self->true_or_die( $r->{exit} != 0, 'refused' );
    $self->match_or_die( AAPP::Tests::output_text($r), qr/\Q$gid\E/, 'naming the group' );
    $self->eq_or_die( AAPP::Tests::read_text($file), $before, 'the member unchanged' );
    $self->true_or_die( !-d '.workspace/P90', 'no worktree' );
    return 1;
}

sub test_start_in_hosted_companion_makes_worktree
{
    my ($self) = @_;
    $self->fresh_repo('hosted-start');
    my $comp   = Cwd::getcwd();
    my $parent = "$self->{scratch}/hosted-start-parent";
    my $hosted = "$parent/.workspace/companion/here";
    $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'off' );
    $self->ok_cmd( 'git', 'config', 'aapp.companionParent.hosted-start-parent.path', $parent );
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', '-b', 'companion/hosted-start-parent', $hosted );
    symlink( "$comp/.plans", "$hosted/.plans" ) or die "cannot link .plans: $!\n";
    foreach my $case ( [ 'start-one', 'start' ], [ 'start-two', 'freeze-start' ] ) {
        my ( $slug, $word ) = @{$case};
        my $id = AAPP::T::Actions::E0::draft( $self, $slug );
        AAPP::T::Actions::E0::prep( $self, $id, "$slug.sh" );
        AAPP::T::Actions::E0::verb_ok( $self, 'freeze', $id ) if $word eq 'start';
        $self->in_dir( $hosted, sub { AAPP::T::Actions::E0::verb_ok( $self, $word, $id ); } );
        my $wt = '.workspace/P' . ( $id =~ s/^P-//r );
        $self->true_or_die( -f "$comp/$wt/.git", "$word from the hosted folder makes a plan worktree under the companion's primary checkout" );
        $self->match_or_die( AAPP::Tests::plan_value( AAPP::T::Actions::E0::plan_file($id), 'Worktree' ) // '', qr{^\Q$wt\E \(}, 'and records it' );
    }
    my $id = AAPP::T::Actions::E0::draft( $self, 'start-three' );
    AAPP::T::Actions::E0::prep( $self, $id, 'start-three.sh' );
    AAPP::T::Actions::E0::verb_ok( $self, 'freeze-start', $id );
    $self->true_or_die( !-e '.workspace/P' . ( $id =~ s/^P-//r ), 'from the primary checkout the setting still decides' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
