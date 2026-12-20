package AAPP::T::Verb::Plan::Abort;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/abort.t
# Checks only: each reads the snapshot of its action (t/actions/E6.pm; inventory .plans/pickup/salvage/abort.md).

our %NEEDS = (
    ( map { ( $_ => ['A120'] ) } qw(test_abort_draft_moves_to_aborted test_abort_writes_ledger_row test_abort_frozen_plan
          test_abort_refuses_archived_plan test_abort_refuses_mini_plan test_abort_single_checkout_keeps_commits test_abort_clears_buffers
          test_abort_target_issue_incubated_with_aborted_link test_abort_relinks_other_issue_rows test_abort_blocked_plan_drops_stash_record
          test_abort_dispatches_post_abort test_abort_removes_scratch test_abort_empties_protocol_block
          test_abort_removes_plan_rfc test_abort_keep_review_preserves_rfc) ),
    ( map { ( $_ => ['A121'] ) } qw(test_abort_refuses_dirty_worktree_without_force test_abort_removes_worktree_and_branch test_abort_keep_branch_preserves_ref
          test_abort_refuses_sensitive_ignored_files test_abort_refuses_inside_plan_worktree test_abort_commit_failure_restores) ),
    ( map { ( $_ => ['A122'] ) } qw(test_abort_group_member_unlinked test_abort_group_member_with_commits test_abort_group_needs_confirm
          test_abort_group_aborts_open_members test_abort_group_lists_archived_members test_abort_group_removes_feature_branch
          test_abort_group_rfcs) ),
);

# Usage     : my $c = case($self, 'A120', 'draft')
# Purpose   : One abort case of an action: its facts, with the call's exit and output (all = stdout and stderr).
# Returns   : The facts hash with exit and all.
sub case
{
    my ( $self, $id, $name ) = @_;
    my $snap = $self->action($id);
    my $r    = $snap->{results}{$name} // die AAPP::Tests::where() . ": $id has no call '$name'\n";
    return { %{ $snap->{facts}{$name} // {} }, exit => $r->{exit}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

sub test_abort_removes_scratch
{
    my ($self) = @_;
    my $c = case( $self, 'A120', 'single' );
    $self->true_or_die( $c->{exit} == 0, "$c->{id}: exit 0", $c->{all} );
    $self->true_or_die( $c->{scratch_before}, 'the scratch file was there' );
    $self->true_or_die( !$c->{scratch},       'abort removed it' );
    return 1;
}

sub test_abort_empties_protocol_block
{
    my ($self) = @_;
    my $c = case( $self, 'A120', 'single' );
    $self->true_or_die( $c->{exit} == 0, "$c->{id}: exit 0", $c->{all} );
    $self->true_or_die( $c->{text} =~ /^<!-- AAPP-PROTOCOL:START[^\n]*\n<!-- AAPP-PROTOCOL:END -->$/m, 'markers kept, nothing between them', $c->{text} );
    return 1;
}

# Usage     : my $yes = has($text, $part)
# Purpose   : Whether the text holds the part literally.
# Returns   : 1 or ''.
sub has { my ( $text, $part ) = @_; return index( $text // '', $part ) >= 0 ? 1 : ''; }

# Usage     : my $yes = has_line($text, $line)
# Purpose   : Whether the text holds the line, whole.
# Returns   : 1 or ''.
sub has_line { my ( $text, $line ) = @_; return ( grep { $_ eq $line } split( /\n/, $text // '' ) ) ? 1 : ''; }

# Usage     : aborted($self, $case)
# Purpose   : An abort that succeeded: exit 0, the plan in aborted/ and gone from current/.
# Returns   : 1; dies on the first miss.
sub aborted
{
    my ( $self, $c ) = @_;
    $self->true_or_die( $c->{exit} == 0, "$c->{id}: exit 0", $c->{all} );
    $self->true_or_die( $c->{aborted},  "$c->{id}: in aborted/" );
    $self->true_or_die( !$c->{current}, "$c->{id}: gone from current/" );
    return 1;
}

# Usage     : refused($self, $case)
# Purpose   : An abort refused: exit non-zero, the plan still in current/.
# Returns   : 1; dies on the first miss.
sub refused
{
    my ( $self, $c ) = @_;
    $self->true_or_die( $c->{exit} != 0, "$c->{id}: refused" );
    $self->true_or_die( $c->{current},   "$c->{id}: still in current/" );
    $self->true_or_die( !$c->{aborted},  "$c->{id}: not aborted" );
    return 1;
}

sub test_abort_draft_moves_to_aborted
{
    my ($self) = @_;
    my $c = case( $self, 'A120', 'draft' );
    aborted( $self, $c );
    $self->eq_or_die( AAPP::Tests::text_value( $c->{text}, 'Status' ), '❌ Aborted', 'Aborted' );
    $self->eq_or_die( AAPP::Tests::text_value( $c->{text}, 'Aborted' ) . ' / ' . AAPP::Tests::text_value( $c->{text}, 'Abort Reason' ), "$c->{today} / Wrong | approach", 'the Aborted line' );
    $self->true_or_die( has_line( $c->{text}, AAPP::Tests::field_line( $c->{today}, 'Plan aborted: Wrong | approach' ) ), 'the log line' );
    $self->eq_or_die( $c->{porcelain}, '', 'committed' );
    return 1;
}

sub test_abort_writes_ledger_row
{
    my ($self) = @_;
    my $c = case( $self, 'A120', 'draft' );
    $self->eq_or_die( $c->{had_ledger}, 0, 'no ledger before' );
    $self->true_or_die( has_line( $c->{ledger}, '| Date Aborted | Plan ID | Plan File | Target Issue / Milestone | Reason | Commits |' ), 'the ledger header', $c->{ledger} );
    my ($row) = grep { has( $_, "`$c->{id}`" ) } split( /\n/, $c->{ledger} );
    $self->true_or_die( has( $row, "| $c->{today} | `$c->{id}` | [`$c->{base}`]($c->{base}) |" ), 'the row', $row );
    $self->true_or_die( has( $row, 'Wrong \| approach | none |' ), 'the reason escaped' );
    return 1;
}

sub test_abort_frozen_plan
{
    my ($self) = @_;
    my $c = case( $self, 'A120', 'frozen' );
    aborted( $self, $c );
    $self->eq_or_die( AAPP::Tests::text_value( $c->{text}, 'Abort Reason' ), 'Abandoned', 'the default reason' );
    $self->eq_or_die( $c->{subject}, "plan(abort): archive $c->{id} to aborted/", 'the commit subject' );
    my @files = split( /\n/, $c->{files_norenames} );
    $self->true_or_die( ( grep { $_ eq "aborted/$c->{base}" } @files ) && ( grep { $_ eq "current/$c->{base}" } @files ), 'one commit moves the file', $c->{files_norenames} );
    $self->eq_or_die( $c->{porcelain}, '', 'committed' );
    return 1;
}

sub test_abort_refuses_archived_plan
{
    my ($self) = @_;
    my $c = case( $self, 'A120', 'archived' );
    $self->true_or_die( $c->{exit} != 0, 'refused' );
    $self->true_or_die( $c->{all} =~ /not found/i, 'not found', $c->{all} );
    $self->true_or_die( $c->{head_same}, 'nothing committed' );
    return 1;
}

sub test_abort_refuses_mini_plan
{
    my ($self) = @_;
    my $c = case( $self, 'A120', 'mini' );
    $self->true_or_die( $c->{exit} != 0, 'refused' );
    $self->true_or_die( has( $c->{all}, 'aapp issue abort 21' ), 'pointing to the issue abort', $c->{all} );
    $self->true_or_die( $c->{kept}, 'the mini plan kept' );
    return 1;
}

sub test_abort_single_checkout_keeps_commits
{
    my ($self) = @_;
    my $c = case( $self, 'A120', 'single' );
    aborted( $self, $c );
    $self->true_or_die( $c->{sha} ne '' && $c->{on_head}, 'the commit stays' );
    $self->true_or_die( $c->{file_kept}, 'the file stays' );
    $self->true_or_die( has( $c->{all}, $c->{sha} ), 'the commit listed', $c->{all} );
    my ($row) = grep { has( $_, "`$c->{id}`" ) } split( /\n/, $c->{ledger} );
    $self->true_or_die( has( $row, "`$c->{sha}`" ), 'in the ledger', $row );
    return 1;
}

sub test_abort_clears_buffers
{
    my ($self) = @_;
    my $c = case( $self, 'A120', 'single' );
    $self->eq_or_die( $c->{buf0}, $c->{id}, 'bound before' );
    $self->true_or_die( !defined $c->{buffer} || $c->{buffer} eq '', 'no buffer after' );
    return 1;
}

sub test_abort_target_issue_incubated_with_aborted_link
{
    my ($self) = @_;
    my $c = case( $self, 'A120', 'promoted' );
    aborted( $self, $c );
    $self->true_or_die( has( $c->{row}, "| [$c->{id}](aborted/$c->{base}) | 🟡 `Incubated` |" ), 'Incubated, linking aborted/', $c->{row} );
    $self->eq_or_die( $c->{porcelain}, '', 'committed' );
    $self->true_or_die( ( grep { $_ eq 'ISSUES.md' } @{ $c->{files} } ), 'in the abort commit' );
    return 1;
}

sub test_abort_relinks_other_issue_rows
{
    my ($self) = @_;
    my $c = case( $self, 'A120', 'blocked' );
    aborted( $self, $c );
    $self->true_or_die( has( $c->{issues}, "| blocks [$c->{id}](aborted/$c->{base}) |" ), 'the hotfix row', $c->{issues} );
    $self->true_or_die( has( $c->{roadmap}, "](aborted/$c->{base})" ), 'the road-map line' );
    $self->true_or_die( !has( $c->{issues}, "current/$c->{base}" ) && !has( $c->{roadmap}, "current/$c->{base}" ), 'no link to current/' );
    return 1;
}

sub test_abort_blocked_plan_drops_stash_record
{
    my ($self) = @_;
    my $c = case( $self, 'A120', 'blocked' );
    $self->true_or_die( $c->{stash0} ne '', 'the hotfix stashed' );
    $self->true_or_die( $c->{issues} =~ /^\| #$c->{hn} \|/m, 'the hotfix issue stays' );
    $self->true_or_die( ( grep { $_ eq $c->{stash0} } split( /\n/, $c->{stashes} ) ), 'the stash stays', $c->{stashes} );
    $self->true_or_die( has( $c->{stash_names}, "aapp-rebase-hotfix-$c->{hn}-" ), 'renamed for a rebase', $c->{stash_names} );
    return 1;
}

sub test_abort_dispatches_post_abort
{
    my ($self) = @_;
    my $c = case( $self, 'A120', 'hook' );
    aborted( $self, $c );
    $self->true_or_die( has( $c->{payload}, "\"plan_id\": \"$c->{id}\"" ), 'the plan', $c->{payload} );
    $self->true_or_die( has( $c->{payload}, '"reason": "Hooked"' ), 'the reason' );
    $self->true_or_die( has( $c->{payload}, "\"plan_file\": \"aborted/$c->{base}\"" ), 'the file' );
    return 1;
}

sub test_abort_refuses_dirty_worktree_without_force
{
    my ($self) = @_;
    my $t = case( $self, 'A121', 'tracked' );
    refused( $self, $t );
    $self->true_or_die( has( $t->{all}, 'src/wa.sh' ), 'naming the changed file', $t->{all} );
    my $u = case( $self, 'A121', 'untracked' );
    refused( $self, $u );
    $self->true_or_die( has( $u->{all}, 'untracked.txt' ), 'naming the untracked file', $u->{all} );
    $self->true_or_die( $u->{wt} && $u->{branch}, 'the worktree and branch kept' );
    my $f = case( $self, 'A121', 'force' );
    aborted( $self, $f );
    $self->true_or_die( !$f->{wt}, 'force removes the worktree' );
    return 1;
}

sub test_abort_removes_worktree_and_branch
{
    my ($self) = @_;
    my $c = case( $self, 'A121', 'remove' );
    aborted( $self, $c );
    $self->true_or_die( !$c->{wt} && !$c->{branch} && !$c->{listed}, 'worktree and branch gone' );
    $self->true_or_die( has( $c->{all}, $c->{branch_name} ) && has( $c->{all}, $c->{sha} ), 'the branch and SHA named', $c->{all} );
    return 1;
}

sub test_abort_keep_branch_preserves_ref
{
    my ($self) = @_;
    my $c = case( $self, 'A121', 'keep' );
    aborted( $self, $c );
    $self->true_or_die( !$c->{wt} && $c->{branch}, 'the worktree gone, the branch kept' );
    $self->true_or_die( has( $c->{all}, 'preserved' ), 'said', $c->{all} );
    return 1;
}

sub test_abort_refuses_sensitive_ignored_files
{
    my ($self) = @_;
    my $e = case( $self, 'A121', 'env' );
    refused( $self, $e );
    $self->true_or_die( has( $e->{all}, '.env' ) && has( $e->{all}, 'force-cleanup' ), 'naming .env and force-cleanup', $e->{all} );
    $self->true_or_die( $e->{env_kept}, '.env kept' );
    my $q = case( $self, 'A121', 'quarantine' );
    aborted( $self, $q );
    $self->true_or_die( !$q->{wt}, 'the worktree removed' );
    $self->eq_or_die( $q->{secret}, 'SECRET=1', 'the file quarantined' );
    return 1;
}

sub test_abort_refuses_inside_plan_worktree
{
    my ($self) = @_;
    my $c = case( $self, 'A121', 'inside' );
    refused( $self, $c );
    $self->true_or_die( $c->{wt}, 'the worktree kept' );
    $self->true_or_die( has( $c->{all}, $c->{root} ), 'pointing to the main checkout', $c->{all} );
    return 1;
}

sub test_abort_commit_failure_restores
{
    my ($self) = @_;
    my $c = case( $self, 'A121', 'locked' );
    refused( $self, $c );
    $self->true_or_die( $c->{restored},    'plan, ledger and issues as before' );
    $self->true_or_die( $c->{status_same}, 'the plans index as before' );
    $self->true_or_die( $c->{wt} && $c->{branch}, 'nothing removed' );
    return 1;
}

sub test_abort_group_member_unlinked
{
    my ($self) = @_;
    my $c = case( $self, 'A122', 'member' );
    aborted( $self, $c );
    $self->true_or_die( $c->{listed}, 'listed before' );
    $self->true_or_die( !has( $c->{members}, $c->{id} ), 'dropped from Members', $c->{members} );
    $self->eq_or_die( $c->{porcelain}, '', 'committed' );
    $self->true_or_die( ( grep { $_ eq "current/$c->{group_base}" } @{ $c->{files} } ), 'the group plan in the commit' );
    return 1;
}

sub test_abort_group_member_with_commits
{
    my ($self) = @_;
    my $c = case( $self, 'A122', 'member_commits' );
    aborted( $self, $c );
    $self->true_or_die( $c->{commits} ne 'none', 'it had commits' );
    $self->true_or_die( !$c->{wt} && !$c->{branch}, 'its worktree and branch gone' );
    $self->true_or_die( $c->{feature_same}, 'the feature branch unchanged' );
    $self->true_or_die( !has( $c->{members}, $c->{id} ) && $c->{group_kept}, 'dropped from the group' );
    $self->true_or_die( has( $c->{ledger}, '· § Shared Decisions · approved heading — closed · withdrawn' ), 'its approved heading request withdrawn', $c->{ledger} );
    $self->true_or_die( has( $c->{ledger}, '· § Goal · pending heading — closed · withdrawn' ),             'its pending heading request withdrawn' );
    return 1;
}

sub test_abort_group_needs_confirm
{
    my ($self) = @_;
    my $c = case( $self, 'A122', 'unconfirmed' );
    refused( $self, $c );
    $self->true_or_die( has( $c->{all}, $_ ), "naming $_", $c->{all} ) for @{$c}{qw(m3 m4 m5 feature fbsha)}, 'confirm';
    $self->true_or_die( $c->{m4_current} && $c->{feature_kept} && $c->{m4_wt}, 'nothing changed' );
    $self->true_or_die( $c->{head_same}, 'nothing committed' );
    $self->eq_or_die( $c->{porcelain}, '', 'the plans worktree clean' );
    return 1;
}

sub test_abort_group_aborts_open_members
{
    my ($self) = @_;
    my $c = case( $self, 'A122', 'confirmed' );
    aborted( $self, $c );
    $self->true_or_die( $c->{m4_aborted} && $c->{m5_aborted}, 'the open members aborted' );
    $self->eq_or_die( $c->{subject}, "plan(abort): archive group $c->{id} to aborted/", 'one commit' );
    $self->true_or_die( ( grep { $_ eq "aborted/$c->{base}" } @{ $c->{files} } ) && ( grep { $_ eq "aborted/$c->{m4_base}" } @{ $c->{files} } ), 'holding the group and its members' );
    $self->true_or_die( has( $c->{ledger}, "`$_`" ), "a ledger row for $_" ) for @{$c}{qw(id m4 m5)};
    my ($row) = grep { has( $_, "`$c->{m4}`" ) } split( /\n/, $c->{ledger} );
    $self->true_or_die( has( $row, "Group $c->{id} aborted: Dropped" ), "the member's reason", $row );
    $self->eq_or_die( $c->{porcelain}, '', 'committed' );
    return 1;
}

sub test_abort_group_lists_archived_members
{
    my ($self) = @_;
    my $c = case( $self, 'A122', 'confirmed' );
    $self->true_or_die( $c->{m3_done} && !$c->{m3_aborted}, 'the archived member stays in done/' );
    $self->true_or_die( has( $c->{all}, $c->{m3} ), 'and is named', $c->{all} );
    return 1;
}

sub test_abort_group_removes_feature_branch
{
    my ($self) = @_;
    my $c = case( $self, 'A122', 'confirmed' );
    $self->true_or_die( !$c->{feature_kept} && !$c->{m4_branch} && !$c->{m4_wt}, 'the feature and member branches gone' );
    my $k = case( $self, 'A122', 'keep' );
    aborted( $self, $k );
    $self->true_or_die( $k->{feature_kept} && $k->{m6_branch} && !$k->{m6_wt}, 'kept with keep-branch, the worktree gone' );
    return 1;
}

sub test_abort_removes_plan_rfc
{
    my ($self) = @_;
    my $c = case( $self, 'A120', 'single' );
    $self->true_or_die( $c->{exit} == 0, "$c->{id}: exit 0", $c->{all} );
    $self->true_or_die( $c->{rfc_before}, 'the plan RFC was there' );
    $self->true_or_die( !$c->{rfc},       'abort removed the plan RFC' );
    $self->true_or_die( $c->{other_rfc} && $c->{topic_rfc}, 'other plans and topic RFCs kept' );
    return 1;
}

sub test_abort_keep_review_preserves_rfc
{
    my ($self) = @_;
    my $c = case( $self, 'A120', 'keep_review' );
    aborted( $self, $c );
    $self->true_or_die( !$c->{scratch}, 'scratch file removed' );
    $self->true_or_die( $c->{rfc},       'keep-review preserved the plan RFC' );
    return 1;
}

sub test_abort_group_rfcs
{
    my ($self) = @_;
    my $c = case( $self, 'A122', 'confirmed' );
    $self->true_or_die( !$c->{g_rfc} && !$c->{m4_rfc}, 'group abort removed group and member RFCs' );
    my $k = case( $self, 'A122', 'keep' );
    $self->true_or_die( $k->{g2_rfc} && $k->{m6_rfc}, 'keep-review preserved group and member RFCs' );
    return 1;
}

sub test_abort_parent_group_drops_no_branch
{
    my ($self) = @_;
    $self->fresh_repo('abort-parent');
    my ( $gid, $file, $parent ) = $self->group_drafted( 'abort-parent', 'unfrozen' );
    foreach my $call ( [ 'group', 'landing', $gid, 'parent' ], [ 'plan', 'freeze', $gid ], [ 'group', 'start', $gid, 'base', $parent ] ) {
        my $r = $self->verb_call( @{$call} );
        die AAPP::Tests::where() . ": @{$call} exited $r->{exit}\n" . AAPP::Tests::output_text($r) if $r->{exit} != 0;
    }
    AAPP::Tests::write_text( 'landed.txt', "a member's landed work\n" );
    $self->ok_cmd( 'git', 'add', 'landed.txt' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'feat: a landed member', '--no-verify' );
    my $refs = sub { return join( "\n", grep { !m{^refs/heads/(?:plans|agents|githooks) } } split( /\n/, $self->ok_cmd( 'git', 'for-each-ref', '--format=%(refname) %(objectname)', 'refs/heads/' )->{out} ) ) };
    my $before = $refs->();
    my $r      = $self->verb_call( 'plan', 'abort', $gid, 'confirm' );
    $self->eq_or_die( $r->{exit}, 0, 'the group is aborted: ' . AAPP::Tests::output_text($r) );
    $self->eq_or_die( $refs->(), $before, 'no branch deleted or moved' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'show', "$parent:landed.txt" )->{out}, "a member's landed work\n", "the landed commit stays on the parent" );
    $self->true_or_die( -f ".plans/aborted/" . ( $file =~ s{.*/}{}r ), 'the group archived to aborted/' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
