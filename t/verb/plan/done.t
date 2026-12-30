package AAPP::T::Verb::Plan::Done;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd            ();
use File::Basename ();
use File::Path     ();
use AAPP::Doc::Plan ();
use AAPP::Doc::Targets ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/done.t
# Checks only: each reads the snapshot of its action (t/actions/E6.pm; inventory .plans/pickup/salvage/done.md).

our %NEEDS = (
    ( map { ( $_ => ['A100'] ) } qw(test_refuses_unknown_plan test_refuses_plan_not_in_development test_refuses_empty_commit_list
          test_refuses_unreachable_commit test_detached_commit_needs_a_branch test_pre_done_veto_blocks_archive test_done_refuses_dirty_plan
          test_failed_archive_commit_restores_and_retry_archives) ),
    ( map { ( $_ => ['A101'] ) } qw(test_archives_and_commits test_ledger_row_populated test_done_repairs_issue_links) ),
    ( map { ( $_ => ['A102'] ) } qw(test_matrix_row_removed_exactly test_ledger_uses_recorded_commit test_commit_takes_only_its_paths) ),
    test_accepts_commit_on_deleted_branch => ['A105'],
    ( map { ( $_ => ['A106'] ) } qw(test_done_closes_the_requests test_done_records_own_amendment_in_the_squash test_group_done_returns_requests
          test_return_finds_released_requester test_return_rides_in_archive_commit test_archived_file_order) ),
    ( map { ( $_ => ['A107'] ) } qw(test_done_refuses_dirty_plan_worktree test_done_from_primary_clears_holding_buffer_and_advises
          test_done_from_plan_worktree_archives test_done_finds_test_files_in_plan_worktree test_pre_done_payload_names_plan_worktree
          test_pre_done_payload_worktree_empty_in_single_checkout) ),
    ( map { ( $_ => ['A108'] ) } qw(test_recorded_commit_is_on_parent test_one_commit_fast_forwarded test_issue_row_names_parent_commit
          test_provider_gets_parent_commit test_waiting_plan_is_unblocked) ),
    ( map { ( $_ => ['A109'] ) } qw(test_attribution_is_the_last_commit test_notes_follow_the_squash test_failed_squash_restores_branch) ),
    ( map { ( $_ => ['A110'] ) } qw(test_ff_mode_keeps_every_commit test_issue_plan_squashed_in_ff_mode test_issue_plan_needs_both_sides) ),
    ( map { ( $_ => ['A111'] ) } qw(test_issue_plan_squashed_under_manual test_later_integration_corrects_records) ),
    test_issue_plan_gets_its_own_branch => ['A112'],
    ( map { ( $_ => ['A113'] ) } qw(test_refine_closes_lists_the_issue test_refine_closes_refusals test_refine_closes_remove test_listed_row_is_untouched
          test_done_archives_listed_issues test_done_unblocks_and_notifies test_plan_not_squashed_for_listed_issue test_already_archived_is_skipped
          test_issue_on_another_branch_stays_open) ),
    ( map { ( $_ => ['A101'] ) } qw(test_done_empties_protocol_block test_done_removes_scratch test_done_removes_plan_rfc) ),
    ( map { ( $_ => ['A114'] ) } qw(test_done_refuses_broken_block test_done_refuses_plan_without_markers) ),
);

# Usage     : refused_kept($self, $case)
# Purpose   : A done refused before archiving: exit 1, the plan in current/ unchanged, not in done/.
# Returns   : 1; dies on the first miss.
sub refused_kept
{
    my ( $self, $c ) = @_;
    $self->true_or_die( $c->{exit} == 1, "$c->{id}: exit 1", $c->{all} );
    $self->true_or_die( $c->{same} && !$c->{archived}, "$c->{id}: still in current/, unchanged" );
    return 1;
}

sub test_done_refuses_released_plan
{
    my ($self) = @_;
    $self->fresh_repo('done-released');
    File::Path::make_path('.plans/release/v1.0.0/plans');
    AAPP::Tests::plan_write( '.plans/release/v1.0.0/plans/P5-shipped.md',
        AAPP::Tests::plan_fixture( 'Plan P-5: Shipped', [ 'Plan ID' => 'P-5', Status => '✅ Done', Base => 'none' ] ) );
    AAPP::Tests::write_text( '.plans/release/v1.0.0/000-archive-ledger.md', join( "\n",
        '# 🏛️ Archival Ledger (v1.0.0)', '',
        '| Date Completed | Plan ID | Plan File | Target Issue | Verification Commit | Impact Summary (Repo-Relative) |',
        '| :--- | :--- | :--- | :--- | :--- | :--- |', '| 2026-12-01 | `P-5` | [`P5-shipped.md`](plans/P5-shipped.md) | none | `abc1234` | Shipped |', '' ) );
    my $r   = $self->verb_call( 'plan', 'done', 'P-5' );
    my $all = AAPP::Tests::output_text($r);
    $self->eq_or_die( $r->{exit}, 1, 'a released plan: exit 1', $all );
    $self->match_or_die( $all, qr/Plan P-5 has already shipped in v1\.0\.0; done has nothing left to do\./, 'naming its release', $all );
    $r   = $self->verb_call( 'plan', 'done', 'P-6' );
    $all = AAPP::Tests::output_text($r);
    $self->match_or_die( $all, qr{No plan P-6 in \.plans/current/\.}, 'a plan found nowhere: as before', $all );
    return 1;
}

sub test_done_integrate_words_one_of
{
    my ($self) = @_;
    $self->fresh_repo('done-integrate-words');
    AAPP::Tests::plan_write( '.plans/current/P1-draft.md', AAPP::Tests::plan_fixture( 'Plan P-1: Draft', [ 'Plan ID' => 'P-1', Status => '🟣 Under Review', Base => 'none' ] ) );
    foreach my $pair ( [qw(squash ff)], [qw(ff hook)], [qw(hook no-integrate)], [qw(squash no-integrate)] ) {
        my $r   = $self->verb_call( 'plan', 'done', 'P-1', @{$pair} );
        my $all = AAPP::Tests::output_text($r);
        $self->eq_or_die( $r->{exit}, 1, "@$pair: exit", $all );
        $self->match_or_die( $all, qr/One of squash, ff, hook or no-integrate, not \Q$pair->[0] and $pair->[1]\E/, "@$pair: refused" );
        $self->true_or_die( $all !~ /In Development/, "@$pair: before the status check", $all );
    }
    return 1;
}

sub test_last_member_done_turns_group_implemented
{
    my ($self) = @_;
    $self->fresh_repo('done-group-implemented');
    $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'on' );
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode',    'microcommits' );
    my $gid = AAPP::T::Actions::E0::draft( $self, 'gi', 'group' );
    AAPP::T::Actions::E0::prep( $self, $gid );
    AAPP::T::Actions::E0::verb_ok( $self, 'freeze', $gid );
    AAPP::T::Actions::E0::verb_ok( $self, 'start', $gid, 'base', $self->ok_cmd( 'git', 'rev-parse', '--abbrev-ref', 'HEAD' )->{out} =~ s/\s+\z//r );
    my $gfile  = AAPP::T::Actions::E0::plan_file($gid);
    my $member = sub {
        my ($slug) = @_;
        my $id = AAPP::T::Actions::E0::draft( $self, $slug, 'group', $gid );
        AAPP::T::Actions::E0::prep( $self, $id, "$slug.sh" );
        AAPP::T::Actions::E0::verb_ok( $self, 'freeze-start', $id );
        $self->in_dir(
            '.workspace/P' . ( $id =~ s/^P-//r ),
            sub {
                File::Path::make_path('src');
                AAPP::Tests::write_text( "src/$slug.sh", "v=1\n" );
                $self->ok_cmd( 'git', 'add', "src/$slug.sh" );
                AAPP::T::Actions::E0::verb_ok( $self, 'commit', "feat: $slug" );
            }
        );
        return $id;
    };
    my $m1 = $member->('gi-one');
    my $m2 = $member->('gi-two');
    my $grel   = $gfile =~ s{^\.plans/}{}r;
    my $status = sub { return AAPP::Tests::text_value( $self->ok_cmd( 'git', '-C', '.plans', 'show', "HEAD:$grel" )->{out}, 'Status' ) // ''; };
    my $r = AAPP::T::Actions::E0::verb_ok( $self, 'done', $m1, 'no-integrate' );
    $self->eq_or_die( $status->(), '⚡ In Development', 'a member still in current/ keeps the group in development' );
    $r = AAPP::T::Actions::E0::verb_ok( $self, 'done', $m2, 'no-integrate' );
    $self->eq_or_die( $status->(), '🏁 Implemented', 'the last member archived turns the group implemented' );
    my $files = $self->ok_cmd( 'git', '-C', '.plans', 'show', '--name-only', '--format=%s', 'HEAD' )->{out};
    $self->match_or_die( $files, qr/^plan\(done\): archive \Q$m2\E to done\/\n(?:.*\n)*\Q$grel\E$/m, 'in the archive commit', $files );
    $self->match_or_die( AAPP::Tests::output_text($r), qr/Group\s+: \Q$gid\E is now 🏁 Implemented\./, 'the message names it' );
    return 1;
}

sub test_done_archives_implemented_plan
{
    my ($self) = @_;
    $self->fresh_repo('done-implemented');
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode', 'microcommits' );
    my $id = AAPP::T::Actions::E0::worktree_plan( $self, 'impl', 'impl.sh' );
    $self->in_dir(
        '.workspace/P' . ( $id =~ s/^P-//r ),
        sub {
            File::Path::make_path('src');
            AAPP::Tests::write_text( 'src/impl.sh', "v=1\n" );
            $self->ok_cmd( 'git', 'add', 'src/impl.sh' );
            AAPP::T::Actions::E0::verb_ok( $self, 'commit', 'feat: impl' );
        }
    );
    my $pf = AAPP::T::Actions::E0::plan_file($id);
    AAPP::Tests::plan_set( $pf, Status => '🏁 Implemented' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "$id implemented" );
    AAPP::T::Actions::E0::verb_ok( $self, 'done', $id, 'no-integrate' );
    my $done = 'done/' . File::Basename::basename($pf);
    $self->eq_or_die( AAPP::Tests::text_value( $self->ok_cmd( 'git', '-C', '.plans', 'show', "HEAD:$done" )->{out}, 'Status' ), '✅ Done', 'an implemented plan archives' );
    return 1;
}

sub test_done_warns_uncommitted_targets
{
    my ($self) = @_;
    $self->fresh_repo('done-warns');
    $self->ok_cmd( 'git', '-C', '.agents', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.agents', 'commit', '-q', '--allow-empty', '-m', 'fixture: rules' );
    foreach my $case ( [ 'clean', 0 ], [ 'dirty', 1 ] ) {
        my ( $slug, $dirty ) = @{$case};
        my $id = AAPP::T::Actions::E0::draft( $self, $slug );
        AAPP::T::Actions::E0::prep( $self, $id, "$slug.sh" );
        my $pf = AAPP::T::Actions::E0::plan_file($id);
        my $codemap = AAPP::Doc::Targets::target_render( { path => '.agents/CODEMAP.md', why => 'its entry.' } );
        AAPP::Tests::plan_hand_edit( $pf, AAPP::Tests::read_text($pf) =~ s{^(- \[ \] `src/\Q$slug\E\.sh`[^\n]*\n)}{$1$codemap\n}mr );
        $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "$id targets" );
        AAPP::T::Actions::E0::verb_ok( $self, 'freeze-start', $id );
        File::Path::make_path('src');
        AAPP::Tests::write_text( "src/$slug.sh", "v=1\n" );
        $self->ok_cmd( 'git', 'add', "src/$slug.sh" );
        AAPP::T::Actions::E0::verb_ok( $self, 'commit', "feat: $slug" );
        if ($dirty) {
            AAPP::Tests::write_text( "src/$slug.sh",       "v=2\n" );
            AAPP::Tests::write_text( '.agents/CODEMAP.md', "# Changed\n" );
        }
        my $r   = AAPP::T::Actions::E0::verb_ok( $self, 'done', $id );
        my $all = $r->{out} . $r->{err};
        $self->true_or_die( -f '.plans/done/' . File::Basename::basename($pf), "$slug: the plan is archived" );
        if ($dirty) {
            $self->match_or_die( $all, qr{\Q$id\E has uncommitted work[^\n]*\n[^\n]*src/dirty\.sh}, 'a warning names the code file' );
            $self->match_or_die( $all, qr{shared files.*\.agents/CODEMAP\.md.*another session}s, 'another the file in .agents, as perhaps another session\'s' );
        } else {
            $self->true_or_die( $all !~ /uncommitted work|shared files/, 'no warning when all is committed', $all );
        }
    }
    return 1;
}

sub test_done_records_own_request_once
{
    my ($self) = @_;
    $self->fresh_repo('done-own-request');
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode', 'microcommits' );
    my $id = AAPP::T::Actions::E0::worktree_plan( $self, 'solo', 'solo.sh' );
    my $wt = '.workspace/P' . ( $id =~ s/^P-//r );
    $self->in_dir( $wt, sub { AAPP::T::Actions::E0::verb_ok( $self, 'amend', 'request', $id, 'file', 'src/extra.sh', 'needs extra' ); } );
    AAPP::T::Actions::E0::verb_ok( $self, 'amend', 'approve', $id, 'R1' );
    $self->in_dir(
        $wt,
        sub {
            File::Path::make_path('src');
            AAPP::Tests::write_text( 'src/solo.sh',  "v=1\n" );
            AAPP::Tests::write_text( 'src/extra.sh', "x=1\n" );
            $self->ok_cmd( 'git', 'add', 'src/solo.sh' );
            AAPP::T::Actions::E0::verb_ok( $self, 'commit', 'feat: solo' );
            $self->ok_cmd( 'git', 'add', 'src/extra.sh' );
            AAPP::T::Actions::E0::verb_ok( $self, 'commit', 'request', '1', 'feat: extra' );
        }
    );
    my $pf = AAPP::T::Actions::E0::plan_file($id);
    AAPP::T::Actions::E0::verb_ok( $self, 'done', $id, 'no-integrate' );
    my $text = $self->ok_cmd( 'git', '-C', '.plans', 'show', 'HEAD:done/' . File::Basename::basename($pf) )->{out};
    my @r1 = grep { /^- (?:\*\*)?R1\b/ } split( /\n/, $text );
    $self->eq_or_die( scalar(@r1), 1, 'one ### Amendments line for R1', $text );
    $self->match_or_die( $r1[0], qr/· needs extra — closed · landed `[0-9a-f]+`$/, 'its own request line is the record' );
    $self->true_or_die( !( grep { defined AAPP::Doc::Ledger::owner_record_parse($_) } split( /\n/, $text ) ), 'no owner record line', $text );
    $self->true_or_die( has( $text, AAPP::Doc::Targets::target_render( { done => 1, path => 'src/extra.sh', why => "R1 (by $id)" } ) ), 'its Target Files line', $text );
    return 1;
}

sub test_done_refuses_open_tasks
{
    my ($self) = @_;
    my ( $id, $pf ) = done_ready( $self, 'open-tasks', open => 1 );
    my $plans = $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out};
    my $r     = $self->verb_call( 'done', $id, 'no-integrate' );
    my $all   = $r->{out} . $r->{err};
    $self->true_or_die( $r->{exit} != 0 && has( $all, 'Plan has open §3 tasks:' ), 'done is refused', $all );
    my $first = AAPP::Doc::Plan::next_task( AAPP::Doc::Head->plan_doc($pf) );
    $self->true_or_die( has( $all, "     $first" ), 'each open task listed', $all );
    $self->true_or_die( has( $all, "'aapp amend deviation $id task <n.m> \"<reason>\"'" ), 'naming the way to close a dropped task', $all );
    $self->true_or_die( -f $pf, 'still in current/' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out}, $plans, 'nothing committed' );

    my ($n) = $first =~ /^Task ([0-9]+\.[0-9]+):/;
    $self->in_dir( '.workspace/P' . ( $id =~ s/^P-//r ), sub { AAPP::T::Actions::E0::verb_ok( $self, 'amend', 'deviation', $id, 'task', $n, 'not needed' ) } );
    AAPP::Tests::tasks_ticked($id);
    AAPP::T::Actions::E0::verb_ok( $self, 'done', $id, 'no-integrate' );
    $self->true_or_die( !-f $pf, 'a deviation-closed task passes: archived' );
    return 1;
}

# Usage     : my ($id, $pf) = done_ready($self, $name [, open => 1])
# Purpose   : A fresh project with a plan in its own worktree (from develop), one recorded commit and
#             its tasks ticked (open: left as they are): ready for done.
# Returns   : The plan id and its file.
sub done_ready
{
    my ( $self, $name, %opt ) = @_;
    $self->fresh_repo($name);
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode', 'microcommits' );
    my $id = AAPP::T::Actions::E0::worktree_plan( $self, $name, "$name.sh" );
    $self->in_dir(
        '.workspace/P' . ( $id =~ s/^P-//r ),
        sub {
            File::Path::make_path('src');
            AAPP::Tests::write_text( "src/$name.sh", "v=1\n" );
            $self->ok_cmd( 'git', 'add', "src/$name.sh" );
            AAPP::T::Actions::E0::verb_ok( $self, 'commit', "feat: $name" );
        }
    );
    AAPP::Tests::tasks_ticked($id) if !$opt{open};
    return ( $id, AAPP::T::Actions::E0::plan_file($id) );
}

# Usage     : record_all($self, @leave_out)
# Purpose   : A commit record begun in 2001 that holds every commit of the repository but the ones given.
# Returns   : 1
sub record_all
{
    my ( $self, @not ) = @_;
    my %not = map { ( $_ => 1 ) } @not;
    my @all = grep { !$not{$_} } split( /\n/, $self->ok_cmd( 'git', 'rev-list', '--all' )->{out} );
    AAPP::Tests::write_text( '.git/aapp-commits', join( '', map {"$_\n"} 'started 1000000000', @all ) );
    return 1;
}

# Usage     : my $sha = hash_of($self, 'develop' [, 'short'])
# Purpose   : The hash of a revision, in full or as git shortens it.
# Returns   : The hash.
sub hash_of { my ( $self, $rev, $short ) = @_; return $self->ok_cmd( 'git', 'rev-parse', ( $short ? '--short' : () ), $rev )->{out} =~ s/\s+\z//r; }

# Usage     : my $wt = wt_dir($id)  /  my $branch = plan_branch($self, $id)
# Purpose   : A plan's worktree, and the branch it holds.
# Returns   : The path / the name.
sub wt_dir { my ($id) = @_; return '.workspace/P' . ( $id =~ s/^P-//r ); }
sub plan_branch { my ( $self, $id ) = @_; return $self->ok_cmd( 'git', '-C', wt_dir($id), 'rev-parse', '--abbrev-ref', 'HEAD' )->{out} =~ s/\s+\z//r; }

# Usage     : refused_then_adopted($self, $id, $sha, 'what' [, @done_arguments])
# Purpose   : 'done' is refused, naming that commit alone, with plans and develop unchanged; the command
#             it names then records the commit.
# Returns   : 1
sub refused_then_adopted
{
    my ( $self, $id, $sha, $what, @args ) = @_;
    my $short  = hash_of( $self, $sha, 'short' );
    my $now    = sub { return $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out} . hash_of( $self, 'develop' ); };
    my $before = $now->();
    my $r      = $self->verb_call( 'plan', 'done', $id, @args );
    my $all    = AAPP::Tests::output_text($r);
    $self->eq_or_die( $r->{exit}, 1, "$what: refused: $all" );
    my ($line) = $all =~ /Check and record them: aapp (commit adopt [^\n]*)/;
    $self->eq_or_die( $line, "commit adopt $short plan $id", "$what: the command names the commit alone: $all" );
    $self->true_or_die( has( $all, "$id has commits that did not pass the kit's checks in this clone:" ), "$what: says why", $all );
    $self->eq_or_die( $now->(), $before, "$what: nothing changed" );
    $r = $self->verb_call( split( / /, $line ) );
    $self->eq_or_die( $r->{exit}, 0, "$what: the command it names passes: " . AAPP::Tests::output_text($r) );
    return 1;
}

sub test_done_refuses_unrecorded
{
    my ($self) = @_;
    my ( $id, $pf ) = done_ready( $self, 'unrecorded' );
    my $wt     = wt_dir($id);
    my $listed = hash_of( $self, plan_branch( $self, $id ) );
    record_all( $self, $listed );
    refused_then_adopted( $self, $id, $listed, 'a listed commit', 'squash' );
    my $own = $self->commit_in( $wt, 'src/unrecorded.sh', "v=2\n", 'feat: not listed' );
    refused_then_adopted( $self, $id, $own, "an unlisted commit on the plan's branch", 'squash' );

    # A side branch merged into the plan's brings its commit; the parent's commits are not the plan's.
    $self->ok_cmd( 'git', '-C', $wt, 'checkout', '-qb', 'side' );
    my $side = $self->commit_in( $wt, 'src/unrecorded.sh', "v=3\n", 'feat: on a side branch' );
    $self->ok_cmd( 'git', '-C', $wt, 'checkout', '-q', '-' );
    $self->ok_cmd( 'git', '-C', $wt, 'merge', '-q', '--no-ff', '-m', 'merge side', 'side' );
    record_all( $self, $side );
    refused_then_adopted( $self, $id, $side, 'a commit of a side branch merged in', 'squash' );
    $self->ok_cmd( 'git', 'checkout', '-q', 'develop' );
    $self->commit_in( '.', 'other.txt', "theirs\n", 'docs: by another' );
    $self->ok_cmd( 'git', '-C', $wt, 'merge', '-q', '-m', 'merge develop', 'develop' );
    refused_then_adopted( $self, $id, hash_of( $self, plan_branch( $self, $id ) ), "a merge of the parent, the parent's own commit not named", 'squash' );
    my $r = $self->verb_call( 'plan', 'done', $id, 'squash' );
    $self->eq_or_die( $r->{exit}, 0, 'then done passes: ' . AAPP::Tests::output_text($r) );
    $self->true_or_die( !-f $pf, 'the plan is archived' );
    return 1;
}

sub test_done_checks_landing
{
    my ($self) = @_;
    foreach my $mode (qw(squash ff)) {
        my ($id) = done_ready( $self, "land-$mode" );
        $self->commit_in( wt_dir($id), "src/land-$mode.sh", "v=2\n", 'feat: second' );
        record_all($self);
        my $r = $self->verb_call( 'plan', 'done', $id, $mode );
        $self->eq_or_die( $r->{exit}, 0, "$mode lands: " . AAPP::Tests::output_text($r) );
        $self->eq_or_die( $self->ok_cmd( 'git', 'show', "develop:src/land-$mode.sh" )->{out}, "v=2\n", "$mode: the change is on develop" );
        my $tip = hash_of( $self, 'develop' );
        $self->match_or_die( AAPP::Tests::read_text('.git/aapp-commits'), qr/^$tip$/m, "$mode: what landed is recorded" );
    }

    # Another change than the one checked is on the branch when it lands: develop free, then checked out.
    my ($id) = done_ready( $self, 'land-other' );
    my $br   = plan_branch( $self, $id );
    my $tip  = hash_of( $self, $br );
    my $old  = hash_of( $self, 'develop' );
    my $land = sub {
        my ( $what, $checked ) = @_;
        my $at = hash_of( $self, $br );
        my $r  = $self->perl_call( {}, 'AAPP::Plan', 'ig_land_ref', { target_br => 'develop', plan_br => $br, parent_old => $old, tip => $checked } );
        $self->match_or_die( $r->{ret}[1], qr/The landing on 'develop' is refused and undone: [0-9a-f]{7} is not the change that was checked/, "$what is refused" );
        $self->eq_or_die( hash_of( $self, 'develop' ) . ' ' . hash_of( $self, $br ), "$old $at", "$what: both branches where they were" );
        return 1;
    };
    $land->( 'another tree', $old );
    my $onto = $self->ok_cmd( 'git', 'commit-tree', "$tip^{tree}", '-p', $tip, '-m', 'another parent' )->{out} =~ s/\s+\z//r;
    $self->ok_cmd( 'git', '-C', wt_dir($id), 'reset', '-q', '--soft', $onto );
    $self->ok_cmd( 'git', 'checkout', '-q', 'develop' );
    $land->( 'another parent', $tip );
    $self->true_or_die( !-e 'src/land-other.sh', "develop's checkout is back too" );
    return 1;
}

sub test_done_checks_later_landing
{
    my ($self) = @_;
    my ($id) = done_ready( $self, 'later' );
    AAPP::T::Actions::E0::verb_ok( $self, 'done', $id, 'no-integrate' );
    my $br  = plan_branch( $self, $id );
    my $tip = hash_of( $self, $br );
    record_all( $self, $tip );

    # The parent moved: the branch is checked before it is rebased, and after.
    $self->ok_cmd( 'git', 'config', 'aapp.autoRebase', 'true' );
    $self->ok_cmd( 'git', 'checkout', '-q', 'develop' );
    $self->commit_in( '.', 'other.txt', "theirs\n", 'docs: by another' );
    refused_then_adopted( $self, $id, $tip, 'an archived plan landed later', 'ff' );
    $self->eq_or_die( hash_of( $self, $br ), $tip, 'not rebased while a commit is refused' );

    # Rebased here without the hooks that carry the record.
    my $r  = $self->verb_call( 'plan', 'done', $id, 'ff' );
    my $new = hash_of( $self, $br );
    $self->true_or_die( $r->{exit} == 1 && $new ne $tip, 'rebased, then refused', AAPP::Tests::output_text($r) );
    refused_then_adopted( $self, $id, $new, 'after the rebase, no lock left', 'ff' );

    # It lands; its cleanup is refused for an ignored file, and the retry passes.
    AAPP::Tests::write_text( '.git/info/exclude', AAPP::Tests::read_text('.git/info/exclude') . "/.env\n" );
    AAPP::Tests::write_text( wt_dir($id) . '/.env', "KEY=1\n" );
    $r = $self->verb_call( 'plan', 'done', $id, 'ff' );
    $self->eq_or_die( $r->{exit}, 0, 'then it lands: ' . AAPP::Tests::output_text($r) );
    $self->eq_or_die( hash_of( $self, 'develop' ), $new, 'on develop' );
    $self->true_or_die( -d wt_dir($id), 'its worktree is kept' );
    $r = $self->verb_call( 'plan', 'done', $id, 'ff', 'force-cleanup' );
    $self->eq_or_die( $r->{exit}, 0, 'the retry passes: ' . AAPP::Tests::output_text($r) );
    $self->true_or_die( !-d wt_dir($id), 'and cleans up' );
    return 1;
}

sub test_on_done_refusal_restores_archive
{
    my ($self) = @_;
    my ( $id, $pf ) = done_ready( $self, 'odrefuse' );
    $self->register_hook( 'on-done', 'exit 1' );
    my $plans_head = $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out};
    my $dev_head   = $self->ok_cmd( 'git', 'rev-parse', 'develop' )->{out};
    my $ledger     = AAPP::Tests::read_text('.plans/done/000-archive-ledger.md');
    my $r          = $self->verb_call( 'done', $id, 'ff' );
    my $all        = AAPP::Tests::output_text($r);
    $self->true_or_die( $r->{exit} != 0, 'a refusing on-done refuses the done', $all );
    $self->match_or_die( $all, qr/on-done action delegate failed for '\Q$id\E'/, 'naming the delegate' );
    $self->true_or_die( -f $pf, 'the plan is back in current/' );
    $self->true_or_die( !-e '.plans/done/' . File::Basename::basename($pf), 'nothing in done/' );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/done/000-archive-ledger.md'), $ledger, 'the archive ledger unchanged' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out}, $plans_head, 'no plans commit' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'rev-parse', 'develop' )->{out}, $dev_head, 'the branch not landed' );
    return 1;
}

sub test_on_done_runs_before_archive
{
    my ($self) = @_;
    my ( $id, $pf ) = done_ready( $self, 'odshape' );
    AAPP::Tests::write_text( '.plans/notes.md', "notes\n" );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', 'notes.md' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture: notes', '--no-verify' );
    my $seen = Cwd::getcwd() . '/.git/on-done-seen';
    my $code = 'my $in = do { local $/; <STDIN> }; my ($f) = $in =~ /"plan_file"\s*:\s*"([^"]+)"/ or exit 2;'
        . ' my ($c) = $in =~ /"commit_hash"\s*:\s*"([^"]*)"/; my ($i) = $in =~ /"integrate"\s*:\s*"([^"]*)"/;'
        . " open( my \$o, '>', '$seen' ) or exit 3; print {\$o} ( -f \$f ? 'current' : 'gone' ), \" \$i \$c\\n\"; close(\$o);"
        . ' my $root = AAPP::State::plans_root(); open( my $n, ">>", "$root/notes.md" ) or exit 4; print {$n} "written by on-done\n"; close($n);';
    $self->register_hook( 'on-done', $self->kit_line($code) );
    my $r = $self->verb_call( 'done', $id, 'ff' );
    $self->true_or_die( $r->{exit} == 0, 'the done lands', AAPP::Tests::output_text($r) );
    my ( $where, $mode, $sha ) = split( ' ', AAPP::Tests::read_text($seen) );
    $self->eq_or_die( $where, 'current', 'the handler sees the plan still in current/' );
    $self->true_or_die( ( $mode // '' ) ne '' && ( $sha // '' ) ne '', 'with the integration mode and the landed commit', AAPP::Tests::read_text($seen) );
    $self->true_or_die( $self->run_cmd( 'git', 'merge-base', '--is-ancestor', $sha, 'develop' )->{exit} == 0, 'that commit is on develop: landed before on-done' );
    $self->match_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'show', 'HEAD:notes.md' )->{out}, qr/written by on-done/, "the handler's edit is in the done commit" );
    $self->match_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out}, qr/^plan\(done\): archive \Q$id\E/, 'that commit is the done commit' );
    return 1;
}

sub test_done_empties_protocol_block
{
    my ($self) = @_;
    my $c = case( $self, 'A101', 'done' );
    ok_exit( $self, $c );
    $self->true_or_die( ( AAPP::T::Actions::E2::protocol_inner( $c->{text_before} ) // '' ) ne '', 'the started plan held the invariants' );
    $self->eq_or_die( AAPP::T::Actions::E2::protocol_inner( $c->{done_text} ), '', 'the archived plan keeps its markers with nothing between', $c->{done_text} );
    return 1;
}

sub test_done_removes_scratch
{
    my ($self) = @_;
    my $c = case( $self, 'A101', 'done' );
    ok_exit( $self, $c );
    $self->true_or_die( $c->{scratch_before}, 'the scratch file was there' );
    $self->true_or_die( !$c->{scratch},       'done removed it' );
    return 1;
}

sub test_done_removes_plan_rfc
{
    my ($self) = @_;
    my $c = case( $self, 'A101', 'done' );
    ok_exit( $self, $c );
    $self->true_or_die( $c->{rfc_before}, 'the plan RFC was there' );
    $self->true_or_die( !$c->{rfc},       'done removed the plan RFC' );
    $self->true_or_die( $c->{other_rfc} && $c->{topic_rfc}, 'other plans and topic RFCs kept' );
    return 1;
}

sub test_done_refuses_broken_block
{
    my ($self) = @_;
    my $c = case( $self, 'A114', 'broken' );
    refused_kept( $self, $c );
    $self->true_or_die( has( $c->{all}, '2 protocol start markers; keep one' ), 'naming the doubled start marker', $c->{all} );
    return 1;
}

sub test_done_refuses_plan_without_markers
{
    my ($self) = @_;
    my $c = case( $self, 'A114', 'bare' );
    refused_kept( $self, $c );
    $self->true_or_die( has( $c->{all}, 'no protocol marker' ), 'naming the missing marker', $c->{all} );
    return 1;
}

# Usage     : ok_exit($self, $case)
# Purpose   : The case's call exited 0.
# Returns   : 1; dies naming its output otherwise.
sub ok_exit { my ( $self, $c ) = @_; $self->true_or_die( $c->{exit} == 0, "$c->{id}: exit 0", $c->{all} ); return 1; }

# Usage     : my @lines = lines($text)
# Purpose   : A text's lines.
# Returns   : The list.
sub lines { my ($text) = @_; return split( /\n/, $text // '' ); }

# Usage     : my $c = case($self, 'A100', 'empty')
# Purpose   : One done case of an action: its facts, with the call's exit and output (all = stdout and stderr).
# Returns   : The facts hash with exit and all.
sub case
{
    my ( $self, $id, $name ) = @_;
    my $snap = $self->action($id);
    my $r    = $snap->{results}{$name} // die AAPP::Tests::where() . ": $id has no call '$name'\n";
    return { %{ $snap->{facts}{$name} // {} }, exit => $r->{exit}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

# Usage     : my $yes = has($text, $part)
# Purpose   : Whether the text holds the part literally.
# Returns   : 1 or ''.
sub has { my ( $text, $part ) = @_; return index( $text // '', $part ) >= 0 ? 1 : ''; }

# Usage     : archived($self, $case)
# Purpose   : A done that succeeded: exit 0, the plan in done/ and gone from current/.
# Returns   : 1; dies on the first miss.
sub archived
{
    my ( $self, $c ) = @_;
    $self->true_or_die( $c->{exit} == 0, "$c->{id}: exit 0", $c->{all} );
    $self->true_or_die( $c->{archived}, "$c->{id}: in done/" );
    $self->true_or_die( !$c->{current}, "$c->{id}: gone from current/" );
    return 1;
}

# Usage     : kept($self, $case)
# Purpose   : A done refused with exit 1, the plan still in current/ and not archived.
# Returns   : 1; dies on the first miss.
sub kept
{
    my ( $self, $c ) = @_;
    $self->true_or_die( $c->{exit} == 1, "$c->{id}: exit 1", $c->{all} );
    $self->true_or_die( $c->{current},   "$c->{id}: still in current/" );
    $self->true_or_die( !$c->{archived}, "$c->{id}: not archived" );
    return 1;
}

sub test_archives_and_commits
{
    my ($self) = @_;
    my $c = case( $self, 'A101', 'done' );
    archived( $self, $c );
    $self->eq_or_die( AAPP::Tests::text_value( $c->{done_text}, 'Status' ), '✅ Done', 'Done' );
    $self->true_or_die( !defined $c->{buffer}, 'the buffer cleared' );
    $self->true_or_die( index( $c->{subject}, "plan(done): archive $c->{id} " ) == 0, 'the commit subject', $c->{subject} );
    $self->eq_or_die( $c->{porcelain}, '', 'committed' );
    return 1;
}

sub test_ledger_row_populated
{
    my ($self) = @_;
    my $c = case( $self, 'A101', 'done' );
    $self->eq_or_die( $c->{row_issue}, '#42', 'the Target Issue' );
    $self->true_or_die( $c->{row_summary} ne '', 'an Impact Summary' );
    return 1;
}

sub test_refuses_unknown_plan
{
    my ($self) = @_;
    my $c = case( $self, 'A100', 'unknown' );
    $self->eq_or_die( $c->{exit},  1, 'exit' );
    $self->eq_or_die( $c->{moved}, 0, 'nothing moves' );
    return 1;
}

sub test_refuses_plan_not_in_development { my ($self) = @_; return kept( $self, case( $self, 'A100', 'not_started' ) ); }

sub test_matrix_row_removed_exactly
{
    my ($self) = @_;
    my $c = case( $self, 'A102', 'done' );
    archived( $self, $c );
    $self->eq_or_die( $c->{long_current}, 1, 'P-280 untouched' );
    return 1;
}

sub test_ledger_uses_recorded_commit
{
    my ($self) = @_;
    my $c = case( $self, 'A102', 'done' );
    $self->true_or_die( has( $c->{row}, "`$c->{sha}`" ), 'the recorded commit', $c->{row} );
    return 1;
}

sub test_refuses_empty_commit_list
{
    my ($self) = @_;
    my $c = case( $self, 'A100', 'empty' );
    kept( $self, $c );
    $self->true_or_die( $c->{all} =~ /No commits|adopt/i, 'the candidates and the repair command', $c->{all} );
    return 1;
}

sub test_refuses_unreachable_commit
{
    my ($self) = @_;
    my $c = case( $self, 'A100', 'unreachable' );
    kept( $self, $c );
    $self->true_or_die( has( $c->{all}, $c->{sha} ), 'naming the commit', $c->{all} );
    return 1;
}

sub test_accepts_commit_on_deleted_branch { my ($self) = @_; return archived( $self, case( $self, 'A105', 'deleted' ) ); }

sub test_detached_commit_needs_a_branch
{
    my ($self) = @_;
    my $c = case( $self, 'A100', 'detached' );
    kept( $self, $c );
    $self->true_or_die( has( $c->{all}, $c->{sha} ), 'naming the commit', $c->{all} );
    return archived( $self, case( $self, 'A100', 'contained' ) );
}

sub test_commit_takes_only_its_paths
{
    my ($self) = @_;
    $self->eq_or_die( case( $self, 'A102', 'done' )->{staged}, 'staged_outside.txt', 'the other staged file left staged' );
    return 1;
}

sub test_pre_done_veto_blocks_archive
{
    my ($self) = @_;
    my $c = case( $self, 'A100', 'veto' );
    kept( $self, $c );
    $self->true_or_die( $c->{all} =~ /pre-done/, 'refused by the pre-done handler', $c->{all} );
    return 1;
}

sub test_done_refuses_dirty_plan
{
    my ($self) = @_;
    my $c = case( $self, 'A100', 'dirty' );
    refused_kept( $self, $c );
    $self->true_or_die( has( $c->{all}, "has uncommitted edits; commit them with 'aapp plan commit $c->{id}" ), 'naming aapp plan commit', $c->{all} );
    return 1;
}

sub test_done_repairs_issue_links
{
    my ($self) = @_;
    my $c = case( $self, 'A101', 'done' );
    $self->true_or_die( has( $c->{issue_row}, "| [$c->{id}](done/$c->{base}) |" ), 'the link points at done/', $c->{issue_row} );
    $self->true_or_die( !has( $c->{issue_row}, "](current/$c->{base})" ), 'no link to current/' );
    $self->true_or_die( ( grep { $_ eq 'ISSUES.md' } @{ $c->{files} } ), 'in the archive commit', "@{ $c->{files} }" );
    return 1;
}

sub test_failed_archive_commit_restores_and_retry_archives
{
    my ($self) = @_;
    my $c = case( $self, 'A100', 'locked' );
    $self->true_or_die( $c->{exit} != 0, 'the locked commit fails' );
    $self->true_or_die( $c->{restored},    'plan, ledger and issues as before' );
    $self->true_or_die( $c->{status_same}, 'the plans index as before' );
    $self->true_or_die( !$c->{archived},   'not archived' );
    my $retry = case( $self, 'A100', 'retry' );
    archived( $self, $retry );
    $self->true_or_die( index( $retry->{subject}, "plan(done): archive $retry->{id} " ) == 0, 'the retry commits', $retry->{subject} );
    return 1;
}

sub test_done_closes_the_requests
{
    my ($self) = @_;
    my $c = case( $self, 'A106', 'ff' );
    $self->true_or_die( $c->{exit} == 0, 'exit 0', $c->{all} );
    $self->true_or_die( $c->{s1} ne '', 'R1 committed on the feature branch' );
    $self->true_or_die( has( $c->{ledger}, "· own helper — closed · landed `$c->{s1}`" ),     'its own: landed with its commit', $c->{ledger} );
    $self->true_or_die( has( $c->{ledger}, '· never used — closed · unused' ),               'unused approval' );
    $self->true_or_die( has( $c->{ledger}, "· shared — closed · landed `$c->{s3}`" ), 'its second: landed' );
    $self->true_or_die( !has( $c->{ledger}, '· for ' ), 'no request line names an owner', $c->{ledger} );
    $self->true_or_die( has( $c->{ledger}, '· still pending — closed · withdrawn' ),          'pending: withdrawn' );
    $self->true_or_die( has( $c->{ledger}, '· § Shared Decisions · heading unused — closed · unused' ), 'an approved heading request never applied: unused' );
    $self->true_or_die( has( $c->{ledger}, '· § Goal · heading pending — closed · withdrawn' ),          'a pending heading request: withdrawn' );
    $self->true_or_die( has( $c->{done_text}, AAPP::Doc::Targets::target_render( { done => 1, path => 'src/own.sh', why => "R1 (by $c->{id})" } ) ), 'recorded in the archived plan' );
    my ($record) = grep {defined} map { AAPP::Doc::Ledger::owner_record_parse($_) } split( /\n/, $c->{done_text} );
    $self->eq_or_die( $record ? "$record->{path} · $record->{summary} · $record->{requester} · $record->{sha}" : '', "src/own.sh · own helper · $c->{id} · $c->{s1}", 'its amendment line' );
    $self->true_or_die( has( $c->{done_text}, AAPP::Doc::Targets::target_render( { done => 1, path => 'src/shared.sh', why => "R3 (by $c->{id})" } ) ), 'its second recorded in the plan too' );
    my $commits = AAPP::Tests::text_value( $c->{done_text}, 'Commits' ) // '';
    $self->true_or_die( !( grep { $_->{sha} eq $c->{s1} } AAPP::Doc::Head::commits_parse($commits) ), 'not in Commits:', $commits );
    return 1;
}

sub test_group_done_returns_requests
{
    my ($self) = @_;
    my $c = case( $self, 'A106', 'group' );
    $self->true_or_die( $c->{exit} == 0, 'the group is done', $c->{all} );
    my @file_lines = grep { /^- \*\*R[0-9]+\*\* \S+ · P-[0-9]+ · `/ } lines( $c->{group_text} );
    $self->eq_or_die( join( "\n", @file_lines ), '', 'no file request line stays on the group', $c->{group_text} );
    $self->true_or_die( has( $c->{ledger_before}, '· own helper — closed · landed' ), 'a landed line was on the group before' );
    $self->true_or_die( !has( $c->{group_text}, '· own helper' ), 'the landed line left the group' );
    $self->true_or_die( has( $c->{m1_text}, "· $c->{m1} · `src/unused.sh` · never used — closed · unused" ), 'the unused one is appended to its requester', $c->{m1_text} );
    $self->true_or_die( has( $c->{m1_text}, "· $c->{m1} · `src/pend.sh` · still pending — closed · withdrawn" ), 'the withdrawn one too', $c->{m1_text} );
    $self->true_or_die( !has( $c->{m1_text}, '- **R1** ' ), 'the landed one is not appended again (its record stands)', $c->{m1_text} );
    $self->true_or_die( has( $c->{group_text}, '· § Shared Decisions · heading unused — closed · unused' ), 'a heading request stays on the group' );
    $self->true_or_die( has( $c->{group_text}, '· § Goal · heading pending — closed · withdrawn' ),        'every heading request stays' );
    return 1;
}

sub test_return_finds_released_requester
{
    my ($self) = @_;
    my $c = case( $self, 'A106', 'group' );
    $self->true_or_die( $c->{exit} == 0, 'the group is done', $c->{all} );
    $self->true_or_die( has( $c->{m2_text}, "· $c->{m2} · `src/nope.sh` · not wanted — refused: another way" ), "a requester in $c->{m2_rel} receives its line", $c->{m2_text} );
    return 1;
}

sub test_return_rides_in_archive_commit
{
    my ($self) = @_;
    my $c     = case( $self, 'A106', 'group' );
    my %files = map { $_ => 1 } lines( $c->{archive_files} );
    $self->true_or_die( $files{ $c->{m2_rel} }, 'the released requester is written in the archive commit', $c->{archive_files} );
    my ($m1_done) = grep { m{^done/P[0-9]+-ga-one\.md$} } keys %files;
    $self->true_or_die( defined $m1_done, 'the archived requester too', $c->{archive_files} );
    $self->true_or_die( ( grep { m{^done/P[0-9]+-ga\.md$} } keys %files ) ? 1 : 0, 'with the group plan', $c->{archive_files} );
    return 1;
}

sub test_archived_file_order
{
    my ($self) = @_;
    my $c = case( $self, 'A106', 'archived' );
    $self->eq_or_die( $c->{m1},      $c->{m1_rel},   'a plan in done/' );
    $self->eq_or_die( $c->{m2},      $c->{m2_rel},   'a plan in release/*/plans/' );
    $self->eq_or_die( $c->{both},    $c->{twin_rel}, 'done/ comes first' );
    $self->eq_or_die( $c->{unknown}, 'undef',        'an unknown id names none' );
    return 1;
}

sub test_done_records_own_amendment_in_the_squash
{
    my ($self) = @_;
    my $c = case( $self, 'A106', 'squash' );
    $self->true_or_die( $c->{exit} == 0, 'exit 0', $c->{all} );
    $self->true_or_die( has( $c->{ledger}, "· own two — closed · landed `$c->{s2}`" ), 'landed with the squash commit', $c->{ledger} );
    $self->true_or_die( has( $c->{done_text}, "· own two (by $c->{id}, landed `$c->{s2}`)" ), 'recorded in the archived plan' );
    $self->true_or_die( ( grep { $_ eq 'src/own2.sh' } split( /\n/, $c->{files} ) ), 'in the squash commit', $c->{files} );
    return 1;
}

sub test_done_refuses_dirty_plan_worktree
{
    my ($self) = @_;
    my $c = case( $self, 'A107', 'dirty' );
    $self->true_or_die( $c->{exit} != 0, 'refused' );
    $self->true_or_die( $c->{all} =~ /uncommitted/i, 'naming the uncommitted changes', $c->{all} );
    $self->true_or_die( $c->{current}, 'still in current/' );
    return 1;
}

sub test_done_from_primary_clears_holding_buffer_and_advises
{
    my ($self) = @_;
    my $c = case( $self, 'A107', 'primary' );
    archived( $self, $c );
    $self->eq_or_die( AAPP::Tests::text_value( $c->{done_text}, 'Worktree' ), ".workspace/P$c->{n} (plan/P$c->{n}-dwa)", 'the Worktree line kept' );
    $self->eq_or_die( $c->{wt_buffer}, '', "the worktree's buffer cleared" );
    $self->true_or_die( $c->{wt_kept}, 'the worktree kept' );
    $self->true_or_die( has( $c->{all}, "git worktree remove .workspace/P$c->{n}" ), 'the removal advice', $c->{all} );
    $self->true_or_die( $c->{all} =~ /ignored files/i,                              'the ignored-files note' );
    $self->true_or_die( has( $c->{all}, "git branch -D plan/P$c->{n}-dwa" ),        'the branch advice' );
    return 1;
}

sub test_done_from_plan_worktree_archives { my ($self) = @_; return archived( $self, case( $self, 'A107', 'inside' ) ); }

sub test_done_finds_test_files_in_plan_worktree
{
    my ($self) = @_;
    my $c = case( $self, 'A107', 'wt_tdd' );
    archived( $self, $c );
    $self->true_or_die( !$c->{in_primary}, 'the test file only in the worktree' );
    return 1;
}

sub test_pre_done_payload_names_plan_worktree
{
    my ($self) = @_;
    my $c = case( $self, 'A107', 'payload' );
    archived( $self, $c );
    $self->eq_or_die( $c->{payload}, "\"worktree\": \"$c->{wt_abs}\"", 'the payload' );
    $self->eq_or_die( $c->{cwd},     $c->{wt_abs},                   'the test gate ran there' );
    return 1;
}

sub test_pre_done_payload_worktree_empty_in_single_checkout
{
    my ($self) = @_;
    my $c = case( $self, 'A107', 'single' );
    archived( $self, $c );
    $self->eq_or_die( $c->{payload}, '"worktree": ""', 'the payload' );
    $self->eq_or_die( $c->{cwd},     $c->{root},      'the test gate ran in the repository root' );
    return 1;
}

sub test_recorded_commit_is_on_parent
{
    my ($self) = @_;
    my $c = case( $self, 'A108', 'alpha' );
    ok_exit( $self, $c );
    $self->eq_or_die( $c->{ledger},  $c->{tip},                'the ledger line names the parent tip' );
    $self->eq_or_die( $c->{commits}, "`$c->{tip}`", 'Commits: names it' );
    return 1;
}

sub test_one_commit_fast_forwarded
{
    my ($self) = @_;
    my $c   = case( $self, 'A108', 'alpha' );
    my @msg = lines( $c->{msg} );
    $self->eq_or_die( $c->{count}, 1, 'one commit on the parent' );
    $self->true_or_die( ( grep { $_ eq "Plan-ID: $c->{id}" } @msg ), 'the squash message names the plan', $c->{msg} );
    $self->true_or_die( ( grep { $_ eq 'Plan-Parent: develop' } @msg ), 'and its parent' );
    $self->true_or_die( $c->{branch} ne '' && $c->{branch_gone}, 'the plan branch gone' );
    $self->true_or_die( $c->{wt_gone}, 'the worktree gone' );
    $self->eq_or_die( $c->{content}, 'v=2',     'the last content landed' );
    $self->eq_or_die( $c->{head},    'develop', 'the checkout on its branch' );
    return 1;
}

sub test_issue_row_names_parent_commit
{
    my ($self) = @_;
    my $c = case( $self, 'A108', 'beta' );
    ok_exit( $self, $c );
    $self->eq_or_die( $c->{row}, $c->{tip}, 'the archived row names the parent tip' );
    $self->true_or_die( $c->{row_on_dev}, 'on the parent' );
    return 1;
}

sub test_provider_gets_parent_commit
{
    my ($self) = @_;
    my $c = case( $self, 'A108', 'beta' );
    $self->true_or_die( has( $c->{sent}, "\"commit\": \"$c->{tip}\"" ), 'issue.close carries the commit', $c->{sent} );
    return 1;
}

sub test_waiting_plan_is_unblocked
{
    my ($self) = @_;
    my $c = case( $self, 'A108', 'beta' );
    $self->eq_or_die( $c->{blocked0}, 1, 'the plan waited' );
    $self->true_or_die( !defined AAPP::Tests::text_value( $c->{waiter_text}, 'Blocked On' ), 'no longer waiting' );
    $self->eq_or_die( AAPP::Tests::text_value( $c->{waiter_text}, 'Status' ), '⚡ In Development', 'in development again' );
    return 1;
}

sub test_attribution_is_the_last_commit
{
    my ($self) = @_;
    my $c   = case( $self, 'A109', 'gamma' );
    my @msg = lines( $c->{msg} );
    ok_exit( $self, $c );
    $self->true_or_die( ( grep { $_ eq 'AI-Agent: Last Bot' } @msg ), "the last commit's agent", $c->{msg} );
    $self->true_or_die( ( grep { $_ eq 'AI-Model: two' } @msg ), "the last commit's model" );
    $self->eq_or_die( scalar( grep {/^AI-Agent:/} @msg ), 1, 'one agent' );
    $self->true_or_die( !has( $c->{msg}, 'Runner' ), "not the runner's" );
    my $d = case( $self, 'A109', 'delta' );
    ok_exit( $self, $d );
    $self->true_or_die( ( grep { $_ eq "Plan-ID: $d->{id}" } lines( $d->{msg} ) ), 'the squash commit', $d->{msg} );
    $self->true_or_die( !grep( {/^AI-/} lines( $d->{msg} ) ), 'no trailers when the last commit has none' );
    return 1;
}

sub test_notes_follow_the_squash
{
    my ($self) = @_;
    my $c = case( $self, 'A109', 'omicron' );
    ok_exit( $self, $c );
    $self->true_or_die( ( grep { $_ eq "Plan-ID: $c->{id}" } lines( $c->{msg} ) ), 'the squash commit', $c->{msg} );
    $self->true_or_die( has( $c->{ai}, 'Last Bot' ) && !has( $c->{ai}, 'First Bot' ), "the last commit's ai note", $c->{ai} );
    $self->true_or_die( has( $c->{commits}, 'first audit' ) && has( $c->{commits}, 'second audit' ), "every commit's note", $c->{commits} );
    return 1;
}

sub test_failed_squash_restores_branch
{
    my ($self) = @_;
    my $c = case( $self, 'A109', 'failed' );
    $self->true_or_die( $c->{exit} != 0, 'refused' );
    $self->true_or_die( $c->{tip_same},   'the plan branch at its tip' );
    $self->true_or_die( $c->{dev_same},   'the parent unchanged' );
    $self->true_or_die( $c->{current},    'not archived' );
    $self->true_or_die( $c->{plans_same}, 'no plans commit' );
    $self->eq_or_die( $c->{wt_status}, '', 'the worktree clean' );
    return 1;
}

sub test_ff_mode_keeps_every_commit
{
    my ($self) = @_;
    my $c = case( $self, 'A110', 'zeta' );
    ok_exit( $self, $c );
    $self->true_or_die( $c->{f1_on_dev} && $c->{dev_is_f2}, 'both commits on the parent, the same SHAs' );
    $self->eq_or_die( $c->{count},  2,        'two commits' );
    $self->eq_or_die( $c->{ledger}, $c->{f2}, 'the ledger names the last' );
    return 1;
}

sub test_issue_plan_squashed_in_ff_mode
{
    my ($self) = @_;
    my $c = case( $self, 'A110', 'eta' );
    ok_exit( $self, $c );
    $self->eq_or_die( $c->{count},  1,         'one commit' );
    $self->eq_or_die( $c->{row},    $c->{tip}, 'the issue row names it' );
    $self->eq_or_die( $c->{ledger}, $c->{tip}, 'the ledger names it' );
    $self->true_or_die( ( grep { $_ eq "Plan-ID: $c->{id}" } lines( $c->{msg} ) ), 'the squash message' );
    return 1;
}

sub test_issue_plan_needs_both_sides
{
    my ($self) = @_;
    my $c = case( $self, 'A110', 'theta' );
    ok_exit( $self, $c );
    $self->eq_or_die( $c->{count}, 2, 'not squashed' );
    $self->true_or_die( $c->{dev_is_h2}, 'the same SHAs' );
    $self->eq_or_die( $c->{row}, $c->{h2}, 'the issue row names the last' );
    return 1;
}

sub test_issue_plan_squashed_under_manual
{
    my ($self) = @_;
    my $c = case( $self, 'A111', 'iota' );
    ok_exit( $self, $c );
    $self->true_or_die( $c->{dev_same}, 'the parent unchanged' );
    $self->eq_or_die( $c->{count},  1,         'one commit on the kept branch' );
    $self->eq_or_die( $c->{row},    $c->{tip}, 'the issue row names it' );
    $self->eq_or_die( $c->{ledger}, $c->{tip}, 'the ledger names it' );
    $self->true_or_die( $c->{wt_kept}, 'the worktree kept' );
    $self->true_or_die( ( grep { $_ eq "Plan-ID: $c->{id}" } lines( $c->{msg} ) ), 'the squash message' );
    return 1;
}

sub test_later_integration_corrects_records
{
    my ($self) = @_;
    my $c = case( $self, 'A111', 'later' );
    ok_exit( $self, $c );
    $self->eq_or_die( $c->{old_row},     $c->{k2},                'before: the branch tip' );
    $self->eq_or_die( $c->{count},       1,                       'one commit on the parent' );
    $self->eq_or_die( $c->{ledger},      $c->{tip},               'the ledger corrected' );
    $self->eq_or_die( $c->{row},         $c->{tip},               'the issue row corrected' );
    $self->eq_or_die( $c->{commits},     "`$c->{tip}`",           'Commits: corrected' );
    $self->eq_or_die( $c->{plans_count}, 1,                       'one plans commit' );
    $self->eq_or_die( $c->{porcelain},   '',                      'committed' );
    return 1;
}

sub test_issue_plan_gets_its_own_branch
{
    my ($self) = @_;
    my $c = case( $self, 'A112', 'issue_plan' );
    ok_exit( $self, $c );
    $self->true_or_die( $c->{wt} && $c->{branch} ne '', 'its worktree and branch' );
    $self->true_or_die( has( $c->{all}, $c->{wt_abs} ), 'the path named', $c->{all} );
    $self->true_or_die( defined AAPP::Tests::text_value( $c->{text}, 'Worktree' ), 'the Worktree field' );
    my $o = case( $self, 'A112', 'other' );
    ok_exit( $self, $o );
    $self->true_or_die( !$o->{wt} && $o->{branch} eq '', 'another plan gets none' );
    return 1;
}

sub test_refine_closes_lists_the_issue
{
    my ($self) = @_;
    my $c = case( $self, 'A113', 'add' );
    ok_exit( $self, $c );
    $self->eq_or_die( $c->{files}, "current/$c->{base}", 'a commit holding only the plan' );
    my $d = case( $self, 'A113', 'add2' );
    ok_exit( $self, $d );
    $self->eq_or_die( $d->{also}, "#$d->{n1}, #$d->{n2}", 'the second appended' );
    return 1;
}

sub test_refine_closes_refusals
{
    my ($self) = @_;
    $self->true_or_die( case( $self, 'A113', $_ )->{exit} != 0, "$_: refused" ) for qw(unknown archived own);
    my $c = case( $self, 'A113', 'listed' );
    $self->true_or_die( $c->{head_after_refusals}, 'the refusals commit nothing' );
    $self->true_or_die( $c->{also_same},           'the list unchanged' );
    $self->eq_or_die( $c->{q_also}, '', 'the own Target Issue not listed' );
    ok_exit( $self, $c );
    $self->true_or_die( $c->{head_same}, 'an issue already listed commits nothing' );
    return 1;
}

sub test_refine_closes_remove
{
    my ($self) = @_;
    $self->eq_or_die( case( $self, 'A113', 'remove' )->{also}, '#' . case( $self, 'A113', 'remove' )->{n1}, 'one taken off' );
    $self->true_or_die( case( $self, 'A113', 'remove_last' )->{line_gone}, 'the line goes with the last' );
    $self->true_or_die( case( $self, 'A113', 'remove_none' )->{exit} != 0, 'an issue not listed: refused' );
    return 1;
}

sub test_listed_row_is_untouched
{
    my ($self) = @_;
    $self->true_or_die( case( $self, 'A113', 'remove_none' )->{row_same}, "the row's status and link kept" );
    return 1;
}

sub test_done_archives_listed_issues
{
    my ($self) = @_;
    my $c = case( $self, 'A113', 'done' );
    ok_exit( $self, $c );
    $self->eq_or_die( $c->{a1}, $c->{tip}, 'the first archived with the commit' );
    $self->eq_or_die( $c->{a2}, $c->{tip}, 'the second archived with the commit' );
    $self->true_or_die( has( $c->{a1_row}, "[$c->{id}](" ), 'the summary links the plan', $c->{a1_row} );
    $self->true_or_die( $c->{row1} eq '' && $c->{row2} eq '', 'gone from the ledger' );
    $self->true_or_die( has( $c->{archived_in}, "plan(done): archive $c->{id}" ), "in the plan's archive commit", $c->{archived_in} );
    return 1;
}

sub test_done_unblocks_and_notifies
{
    my ($self) = @_;
    my $c    = case( $self, 'A113', 'done' );
    my @sent = @{ $c->{sent} };
    $self->true_or_die( !defined AAPP::Tests::text_value( $c->{waiter_text}, 'Blocked On' ), 'the waiting plan resumes' );
    $self->true_or_die( scalar( grep { has( $_, "\"commit\": \"$c->{tip}\"" ) } @sent ) >= 2, 'issue.close with the commit for each', join( "\n", @sent ) );
    $self->true_or_die( ( grep { has( $_, "\"id\": \"#$c->{n1}\"" ) } @sent ), 'the first sent' );
    $self->true_or_die( ( grep { has( $_, "\"id\": \"#$c->{n2}\"" ) } @sent ), 'the second sent' );
    return 1;
}

sub test_plan_not_squashed_for_listed_issue
{
    my ($self) = @_;
    my $c = case( $self, 'A113', 'done' );
    $self->eq_or_die( $c->{count}, 2, 'every commit' );
    $self->true_or_die( $c->{c1_on_dev} && $c->{dev_is_c2}, 'the same SHAs' );
    return 1;
}

sub test_already_archived_is_skipped
{
    my ($self) = @_;
    my $c = case( $self, 'A113', 'left' );
    ok_exit( $self, $c );
    $self->true_or_die( ( grep { has( $_, "#$c->{n5}" ) && /archived/i } lines( $c->{all} ) ), 'a line skipping it', $c->{all} );
    return 1;
}

sub test_issue_on_another_branch_stays_open
{
    my ($self) = @_;
    my $c = case( $self, 'A113', 'left' );
    ok_exit( $self, $c );
    $self->true_or_die( $c->{row6} ne '', 'still open' );
    $self->true_or_die( ( grep { has( $_, "#$c->{n6}" ) && has( $_, 'core' ) } lines( $c->{all} ) ), 'a line naming the branch', $c->{all} );
    return 1;
}

sub test_plan_done_switches_group
{
    my ($self) = @_;
    $self->fresh_repo('plan-done-group');
    my ( $gid, $file, $branch ) = $self->group_drafted('switch-done');
    $self->eq_or_die( $self->verb_call( 'group', 'start', $gid, 'base', $branch )->{exit}, 0, 'started' );
    my $r = $self->verb_call( 'plan', 'done', $gid );
    $self->eq_or_die( $r->{exit}, 0, 'aapp plan done <gid> runs', AAPP::Tests::output_text($r) );
    $self->true_or_die( !-f $file && scalar( glob('.plans/done/P*-switch-done.md') ), 'archived to done/' );
    $self->match_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'log', '--format=%s' )->{out}, qr/^group\(done\): archive \Q$gid\E to done\/$/m, "group done's archive commit" );
    $self->eq_or_die( scalar( grep { $_->{command} eq 'done' && $_->{event} eq 'done' && ( $_->{data}{type} // '' ) eq 'group' } @{ $r->{events} } ), 1, 'its one done event, of a group' );
    return 1;
}

sub test_switch_refuses_mini_plan_naming_its_command
{
    my ($self) = @_;
    $self->fresh_repo('switch-mini');
    my $r = $self->verb_call( 'plan', 'done', 'fix-12' );
    $self->eq_or_die( $r->{exit}, 1, 'a mini plan is refused' );
    $self->match_or_die( AAPP::Tests::output_text($r), qr/fix-12 is a mini plan; it lands with 'aapp issue close 12'/, 'naming its command' );
    return 1;
}

sub test_short_done_resolves_plan
{
    my ($self) = @_;
    $self->fresh_repo('short-done-plan');
    my $pid = 'P-' . ( $self->ok_cmd( 'git', 'config', 'aapp.planId' )->{out} =~ s/\s+\z//r );
    $self->eq_or_die( $self->verb_call( 'draft', 'a-plain-plan' )->{exit}, 0, 'drafted' );
    my $r = $self->verb_call( 'done', $pid );
    $self->eq_or_die( $r->{exit}, 1, 'refused' );
    $self->match_or_die( AAPP::Tests::output_text($r), qr/Plan is not ⚡ In Development/, "by plan done's own check: a plan reaches 'plan done'" );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
