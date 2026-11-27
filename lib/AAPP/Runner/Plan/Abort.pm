package AAPP::Runner::Plan::Abort;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd            ();
use File::Basename ();
use File::Path     ();
use AAPP::CommitEngine ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR STASH_REF_PREFIX);
use AAPP::Issue  ();
use AAPP::JSON   ();
use AAPP::Logger   ();
use AAPP::MiniPlan ();
use AAPP::Paths    ();
use AAPP::Plan   ();
use AAPP::Rebase ();
use AAPP::State  ();
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::Runner::Plan::Start ();
use AAPP::Util   ();
use AAPP::Git        ();
use AAPP::Git::Index ();
use AAPP::Git::Refs  ();

our $LEDGER = 'aborted/000-aborted-ledger.md';

# The tokens after the plan, by the field of %ab each sets.
our %FLAGS = ( 'keep-branch' => 'keep', 'keep-review' => 'keep_review', force => 'force', 'force-cleanup' => 'forceclean', confirm => 'confirm' );

# 'abort <id> [ keep-branch ] [ keep-review ] [ force ] [ force-cleanup ] [ confirm ] [ reason "<text>" ]'
our %SPEC = (
    verb     => 'plan abort',
    targets  => [ { name => 'id', count => 'one' } ],
    keywords => { reason => 'optional' },
    tokens   => [ sort keys %FLAGS ],
    texts    => 0,
);

# The handle a group abort's summary and question go to while the rest of the output is caught: the
# command's own standard output.
our $ASK_OUT;

# Usage     : AAPP::Runner::Plan::Abort->run($id, [keep-branch], [keep-review], [force], [force-cleanup], [confirm], [reason "<text>"])
# Purpose   : 'aapp plan abort': `done` without the code. The plan (a group with its open members) moves
#             to aborted/ with a ledger row, its issue back to Incubated, in one commit; then its worktree
#             and branch go. Every refusal comes before any change.
# Returns   : The result: plan_id, file, status, branch, commit; a refusal before any change on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %ab = ( reason => $parsed->{keywords}{reason} // 'Abandoned', map { ( $FLAGS{$_} => $parsed->{tokens}{$_} ? 1 : 0 ) } keys %FLAGS );
    if ( $ab{reason} =~ /\n/ ) {
        return AAPP::Runner::refusal('The reason must be a single line.');
    }
    STDOUT->flush();
    open( my $terminal, '>&', \*STDOUT ) or die "System: cannot keep stdout for the abort question: $!\n";
    local $ASK_OUT = $terminal;
    my %data;
    return AAPP::Runner::Plan::outcome( sub { return abort_plan( $parsed->{targets}[0], \%ab, \%data ) }, 'Nothing was aborted.', sub { return \%data } );
}

# Usage     : my $rc = abort_plan($id, \%ab, \%data)
# Purpose   : The checks and the abort; %data gets the aborted plan's fields (lifecycle_data).
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub abort_plan
{
    my ( $query, $abref, $data ) = @_;
    my %ab = %{$abref};
    my $n = $query =~ s/\.md$//r;
    my $mini = AAPP::MiniPlan::of_name($n);
    if ( defined $mini && $mini->{kind} eq 'issue' && defined AAPP::Plan::silently( sub { return AAPP::State::issue_fix_id($n) } ) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Abort Refusal] $n is an issue's mini plan; drop it with 'aapp issue fix $mini->{key} abort'." );
        return RETURN_FAIL;
    }
    if ( defined $mini && $mini->{kind} ne 'issue' ) {
        AAPP::Logger::print_msg( 'ERROR', "[Abort Refusal] $n is the mini plan of $mini->{label}; a plan abort does not drop it." );
        return RETURN_FAIL;
    }
    my $pf = AAPP::Plan::plan_file( $query, 'abort' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    $ab{pf}  = $pf;
    $ab{pid} = AAPP::Plan::id_of($pf);
    if ( gather( \%ab ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    require AAPP::Governance;
    if ( AAPP::Governance::check_gate( 'abort', $ab{pid}, $pf ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $rc = archive( \%ab );
    if ( $rc == RETURN_OK ) {
        my $aborted = AAPP::State::plans_root() . '/aborted/' . File::Basename::basename($pf);
        %{$data} = %{ AAPP::Runner::Plan::lifecycle_data( -f $aborted ? $aborted : $pf ) };
    }
    return $rc;
}

# Usage     : my $rc = gather(\%ab)
# Purpose   : A group's open and archived members and its feature branch; every worktree and issue check;
#             a group abort's summary and confirmation.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line (nothing changed).
sub gather
{
    my ($ab) = @_;
    my $pf = $ab->{pf};
    @{$ab}{qw(group open done fb fb_parent)} = ( 0, [], [], '', '' );
    if ( AAPP::State::is_group_plan($pf) ) {
        $ab->{group} = 1;
        foreach my $m ( AAPP::State::group_members($pf) ) {
            my $mf = AAPP::Plan::member_file($m);
            if ( defined $mf ) {
                push @{ $ab->{open} }, $mf;
            } elsif ( defined AAPP::Plan::member_file( $m, 'done' ) ) {
                push @{ $ab->{done} }, $m;
            }
        }
        my $fb = AAPP::State::group_landing($pf) eq 'parent' ? '' : AAPP::State::plan_field( $pf, 'Feature Branch' ) // '';
        $ab->{fb}        = $fb ne '' && _branch_exists($fb) ? $fb : '';
        $ab->{fb_parent} = AAPP::State::plan_base_branch($pf) // '';
    }
    foreach my $mf ( @{ $ab->{open} }, $pf ) {
        if ( check_worktree( $mf, AAPP::Plan::id_of($mf), $ab ) != RETURN_OK || check_issue($mf) != RETURN_OK ) {
            return RETURN_FAIL;
        }
    }
    if ( !$ab->{group} ) {
        return RETURN_OK;
    }
    my @out = ("⚠️  [Abort] Aborting group $ab->{pid} removes the whole group:");
    foreach my $mf ( @{ $ab->{open} } ) {
        push @out, '   • member ' . AAPP::Plan::id_of($mf) . ' is aborted (commits: ' . ( shas($mf) || 'none' ) . ')';
    }
    my $done = join( ', ', @{ $ab->{done} } );
    if ( $ab->{fb} ne '' ) {
        my $short = AAPP::Plan::short_sha( $ab->{fb} );
        push @out, $ab->{keep} ? "   • feature branch '$ab->{fb}' ($short) is kept (keep-branch)" : "   • feature branch '$ab->{fb}' ($short) is deleted with every commit on it";
        push @out, "   • archived members whose code is on it: $done" if $done ne '';
    } elsif ( $done ne '' ) {
        my $on = AAPP::State::group_landing($pf) eq 'parent' && $ab->{fb_parent} ne '' ? " (their code stays on '$ab->{fb_parent}')" : '';
        push @out, "   • archived members: $done$on";
    }
    if ( $ab->{confirm} || !-t STDIN ) {
        AAPP::Plan::say_line(@out);
    }
    if ( $ab->{confirm} ) {
        return RETURN_OK;
    }
    if ( !-t STDIN ) {
        AAPP::Logger::print_msg( 'ERROR', "[Abort Refusal] A group abort needs a confirmation: answer the prompt on a terminal, or add 'confirm'. Nothing changed." );
        return RETURN_FAIL;
    }
    # The person reads the summary and answers on the terminal, while the rest of the output is caught.
    my $out = $ASK_OUT // \*STDOUT;
    print {$out} map {"$_\n"} @out;
    print {$out} "Abort group $ab->{pid}? [y/N] ";
    $out->flush();
    my $answer = <STDIN> // '';
    chomp $answer;
    if ( $answer ne 'y' && $answer ne 'Y' ) {
        AAPP::Logger::print_msg( 'ERROR', '[Abort Refusal] Nothing changed.' );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

# Usage     : my $text = shas($plan_file)
# Purpose   : The recorded commits as '`a`, `b`'.
# Returns   : The text, '' when none.
sub shas
{
    my ($pf) = @_;
    return join( ', ', map {"`$_`"} AAPP::State::plan_commits($pf) );
}

# Usage     : my $rc = check_worktree($plan_file, 'P-12', \%ab)
# Purpose   : The plan's worktree may be removed: not the one this runs in, clean (or 'force'), no
#             sensitive ignored files (or quarantine on, or 'force-cleanup').
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub check_worktree
{
    my ( $pf, $pid, $ab ) = @_;
    my ( $wt, undef, $rel ) = AAPP::Plan::worktree_abs($pf);
    if ( !defined $wt || !-d $wt ) {
        return RETURN_OK;
    }
    my $here = Cwd::abs_path( AAPP::Paths::resolve()->{root} // '.' ) // '';
    if ( $here eq ( Cwd::abs_path($wt) // '' ) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Abort Refusal] This is ${pid}'s own worktree, which the abort removes; run it from the main checkout: cd " . AAPP::Paths::resolve()->{primary_root} );
        return RETURN_FAIL;
    }
    my ( undef, $dirty ) = AAPP::Git::Index::status( { dir => $wt } );
    if ( @{$dirty} && !$ab->{force} ) {
        AAPP::Logger::print_msg( 'ERROR', "[Abort Refusal] ${pid}'s worktree $rel has uncommitted changes:" );
        AAPP::Logger::print_msg( 'ERROR', "     $_->{xy} $_->{path}" ) foreach @{$dirty};
        AAPP::Logger::print_msg( 'ERROR', "   Commit or stash them, or discard them with: aapp plan abort $pid force" );
        return RETURN_FAIL;
    }
    my @files = AAPP::Plan::ignored_files($wt);
    if ( @files && ( AAPP::Config::get('aapp.quarantineIgnored') // 'false' ) ne 'true' && !$ab->{forceclean} ) {
        AAPP::Logger::print_msg( 'ERROR', "[Abort Refusal] Removing $rel would delete ignored files: @files" );
        AAPP::Logger::print_msg( 'ERROR', '   Back them up, set aapp.quarantineIgnored true, or add: force-cleanup' );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

# Usage     : my $rc = check_issue($plan_file)
# Purpose   : A named Target Issue must exist (as `done` requires).
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub check_issue
{
    my ($pf) = @_;
    my $n = AAPP::Plan::target_issue($pf);
    if ( defined $n && !defined AAPP::State::ledger_locate($n) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Abort Refusal] Target issue #$n is in neither ISSUES.md nor done/000-issues-archive.md." );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

# Usage     : my $rc = archive(\%ab)
# Purpose   : The archive commit (with a snapshot put back on failure), then the buffers, hotfix refs,
#             worktrees, branches and the observers.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub archive
{
    my ($ab)  = @_;
    my $plans = AAPP::State::plans_root();
    my ( $pf, $pid ) = @{$ab}{qw(pf pid)};
    my @keep  = ( ( map { 'current/' . File::Basename::basename($_) } glob("$plans/current/*.md") ), $LEDGER, AAPP::State::ledger_commit_paths( 'issues', 'roadmap' ),
        $AAPP::Plan::QUEUE_FILE );
    my %snap = map { $_ => AAPP::Plan::snapshot("$plans/$_") } grep { -f "$plans/$_" } @keep;
    @{$ab}{qw(paths new dests issues)} = ( [], [], [], [] );
    my $undo = sub {
        my ($unstaged) = @{ $ab->{paths} } ? AAPP::Git::Index::unstage( $ab->{paths}, { dir => $plans } ) : (RETURN_OK);
        AAPP::Logger::print_msg( 'WARN', "[Abort] Could not unstage @{ $ab->{paths} } in $plans: " . AAPP::Git::last_error() ) if $unstaged != RETURN_OK;
        AAPP::Plan::undo_new( @{ $ab->{new} } );
        AAPP::Plan::rollback_files( $plans, \%snap );
        return RETURN_FAIL;
    };
    my @amend_rels;
    my $own_ledger = AAPP::State::ledger_file($pf);
    $ab->{freed} = [ AAPP::State::plan_target_paths($pf), map { $_->{path} } grep { $_->{requester} eq $pid && $_->{path} ne '' } defined $own_ledger ? AAPP::State::amend_requests($own_ledger) : () ];
    if ( !$ab->{group} ) {
        my $rc;
        ( $rc, @amend_rels ) = AAPP::Plan::close_requests( $pf, $pid, 'abort' );
        if ( $rc != RETURN_OK ) {
            return $undo->();
        }
        $ab->{withdrawn} = [ map {"R$_->{n}"} grep { $_->{requester} eq $pid && $_->{state} eq 'closed · withdrawn' } defined $own_ledger ? AAPP::State::amend_requests($own_ledger) : () ];
    }
    foreach my $mf ( @{ $ab->{open} } ) {
        if ( archive_one( $mf, "Group $pid aborted: $ab->{reason}", 1, $ab ) != RETURN_OK ) {
            $undo->();
            AAPP::Logger::print_msg( 'ERROR', '[Abort] Archiving failed; nothing changed.' );
            return RETURN_FAIL;
        }
    }
    if ( archive_one( $pf, $ab->{reason}, 0, $ab ) != RETURN_OK ) {
        $undo->();
        AAPP::Logger::print_msg( 'ERROR', '[Abort] Archiving failed; nothing changed.' );
        return RETURN_FAIL;
    }
    AAPP::Plan::queue_prune($_) foreach map { AAPP::Plan::id_of($_) } @{ $ab->{dests} };
    foreach my $f ( $LEDGER, AAPP::State::ledger_commit_paths( 'issues', 'roadmap' ), $AAPP::Plan::QUEUE_FILE ) {
        my ( undef, $changed ) = AAPP::Git::Index::has_changes( { dir => $plans, paths => [$f] } );
        push @{ $ab->{paths} }, $f if $changed;
    }
    push @{ $ab->{paths} }, @amend_rels;
    my %seen;
    my @paths   = grep { !$seen{$_}++ } @{ $ab->{paths} };
    my $subject = $ab->{group} ? "plan(abort): archive group $pid to aborted/" : "plan(abort): archive $pid to aborted/";
    if ( AAPP::CommitEngine::plans_commit( $subject, @paths ) != RETURN_OK ) {
        $undo->();
        AAPP::Logger::print_msg( 'ERROR', "[Abort] The archive commit failed; the plan and ledgers are restored and no worktree or branch was removed. Run 'aapp plan abort $pid' again." );
        return RETURN_FAIL;
    }
    my $bname = File::Basename::basename($pf);
    AAPP::Logger::print_msg( 'NOTICE', "🗑️  [Abort] Plan '$pid' archived to aborted/$bname." );
    AAPP::Plan::say_line( "   Reason       : $ab->{reason}", "   Ledger       : $plans/$LEDGER" );
    AAPP::Plan::freed_notice( @{ $ab->{freed} } );
    if ( @{ $ab->{issues} } ) {
        AAPP::Plan::say_line( '   Issue        :' . join( '', map {" #$_"} @{ $ab->{issues} } ) . ' back to 🟡 Incubated (not closed)' );
        AAPP::Issue::issue_send_refine($_) foreach @{ $ab->{issues} };
    }
    my @removed;
    foreach my $dest ( @{ $ab->{dests} } ) {
        my $did = AAPP::Plan::id_of($dest);
        AAPP::Plan::clear_buffers( $did, File::Basename::basename($dest) );
        my $scratch = AAPP::Paths::scratch_path($did);
        unlink($scratch) if defined $scratch && -f $scratch;
        AAPP::Paths::remove_plan_rfcs($did) unless $ab->{keep_review};
        drop_hotfix_refs($dest) if !AAPP::State::plan_worktree($dest);
        push @removed, $did if teardown( $dest, $did, $ab );
    }
    if ( $ab->{fb} ne '' ) {
        my $done = join( ', ', @{ $ab->{done} } );
        drop_branch( $ab->{fb}, $done ne '' ? "Code of archived members went with it: $done." : '', $ab->{fb_parent}, $ab );
    }
    if ( @{ $ab->{done} } ) {
        AAPP::Logger::print_msg( 'INFO', '[Abort] Archived members stay in done/ with their ledger rows and closed issues: ' . join( ', ', @{ $ab->{done} } ) . '.' );
    }
    foreach my $dest ( @{ $ab->{dests} } ) {
        my $why = $dest eq "$plans/aborted/$bname" ? $ab->{reason} : "Group $pid aborted: $ab->{reason}";
        observe( $dest, AAPP::Plan::id_of($dest), $why, $ab, \@removed );
    }
    return RETURN_OK;
}

# Usage     : my $rc = archive_one($plan_file, $reason, $in_group_abort, \%ab)
# Purpose   : Moves one plan to aborted/ with its header, Change Log line, ledger row, issue and group
#             edits. No commit: the paths, the files it made and the issues it reopened go to %ab.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub archive_one
{
    my ( $pf, $reason, $in_group, $ab ) = @_;
    my $plans = AAPP::State::plans_root();
    my $bname = File::Basename::basename($pf);
    my $pid   = AAPP::Plan::id_of($pf);
    my $dest  = "$plans/aborted/$bname";
    my $today = AAPP::Plan::today();
    my $empty = AAPP::Runner::Plan::Start::protocol_kind($pf);
    File::Path::make_path( "$plans/aborted", { error => \my $err } );
    if ( AAPP::Plan::plan_move( $pf, $dest ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    push @{ $ab->{new} }, $dest;
    push @{ $ab->{paths} }, "current/$bname", "aborted/$bname";
    push @{ $ab->{dests} }, $dest;
    my $edited = AAPP::Plan::plan_edit(
        $dest,
        sub {
            my ($doc) = @_;
            $doc->set_field( 'Status', '❌ Aborted' ) if defined $doc->field('Status');
            $doc->set_field( 'Aborted', $today );
            $doc->set_field( 'Reason',  $reason );
            $doc->change_log_add( $today, "Plan aborted: $reason" );
            $doc->protocol_empty() if $empty;
            return 1;
        }
    );
    if ( $edited != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my $led = "$plans/$LEDGER";
    if ( !-f $led ) {
        my @head = ( '# 🗑️ Aborted Plans Ledger', '', 'Append-only ledger of plans abandoned with `aapp plan abort`.', '',
            '| Date Aborted | Plan ID | Plan File | Target Issue / Milestone | Reason | Commits |', '| :--- | :--- | :--- | :--- | :--- | :--- |' );
        if ( AAPP::Plan::write_lines( $led, \@head ) != RETURN_OK ) {
            return RETURN_ERROR;
        }
        push @{ $ab->{new} }, $led;
    }
    my $row = "| $today | `$pid` | [`$bname`]($bname) | " . AAPP::Plan::target_cell($dest) . ' | ' . ( $reason =~ s/\|/\\|/gr ) . ' | ' . ( shas($dest) || 'none' ) . ' |';
    if ( AAPP::Plan::archive_ledger_add( $led, $row ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my $issue = AAPP::Plan::target_issue($dest);
    if ( defined $issue && index( AAPP::State::ledger_row($issue) // '', "](current/$bname)" ) >= 0 ) {
        if ( AAPP::Issue::mark_incubated( $issue, "[$pid](aborted/$bname)" ) != RETURN_OK ) {
            return RETURN_ERROR;
        }
        push @{ $ab->{issues} }, $issue;
    }
    if ( !defined AAPP::Plan::ledger_relink( "current/$bname", "aborted/$bname" ) ) {
        return RETURN_ERROR;
    }
    my $grp = AAPP::State::plan_field( $dest, 'Group' ) // '';
    if ( !$in_group && $grp ne '' ) {
        my $gf = AAPP::Plan::member_file($grp);
        if ( defined $gf && AAPP::State::is_group_plan($gf) ) {
            if ( AAPP::Plan::set_member( $gf, $pid, 'remove' ) != RETURN_OK ) {
                return RETURN_ERROR;
            }
            push @{ $ab->{paths} }, 'current/' . File::Basename::basename($gf);
        }
    }
    return RETURN_OK;
}

# Usage     : drop_hotfix_refs($archived_plan_file)
# Purpose   : A blocked plan's work set aside by `hotfix` is never put back: the refs that keep it go,
#             the stashes stay in the list.
# Returns   : RETURN_OK.
sub drop_hotfix_refs
{
    my ($dest) = @_;
    my $line = AAPP::State::plan_field( $dest, 'Blocked On' );
    if ( !defined $line ) {
        return RETURN_OK;
    }
    my ($ids) = AAPP::Issue::blocked_on_parse($line);
    my $root = AAPP::Paths::resolve()->{primary_root};
    foreach my $n ( map { s/^#//r } @{$ids} ) {
        my $ref = STASH_REF_PREFIX . "hotfix-$n";
        my $sha = AAPP::Plan::full_sha( $ref, $root );
        if ( !defined $sha ) {
            next;
        }
        my ($deleted) = AAPP::Git::Refs::delete_ref( $ref, { dir => $root } );
        if ( $deleted != RETURN_OK ) {
            AAPP::Logger::print_msg( 'WARN', "[Abort] Could not delete $ref; delete it with 'git update-ref -d $ref'." );
            next;
        }
        AAPP::Logger::print_msg( 'NOTICE', "📦 [Abort] The work set aside for #$n stays in the stash list as commit $sha; 'aapp issue close $n' no longer puts it back." );
    }
    return RETURN_OK;
}

# Usage     : my $removed = teardown($archived_plan_file, 'P-12', \%ab)
# Purpose   : The plan's worktree and branch, or a note on what stays. A failure warns; the abort stands.
# Returns   : 1 when a worktree was removed, 0 otherwise.
sub teardown
{
    my ( $dest, $pid, $ab ) = @_;
    my ( $wt, $br, $rel ) = AAPP::Plan::worktree_abs($dest);
    if ( !defined $wt ) {
        my $shas = shas($dest);
        if ( $shas ne '' && !AAPP::State::is_group_plan($dest) ) {
            AAPP::Logger::print_msg( 'INFO', "[Abort] $pid has no plan worktree: its commits stay on the branch they were made on, nothing is reverted: $shas" );
            AAPP::Plan::say_line('   Its CHANGELOG.md entry stays too.');
        }
        return 0;
    }
    my $removed = 0;
    if ( -d $wt ) {
        my @files = AAPP::Plan::ignored_files($wt);
        if ( @files && ( AAPP::Config::get('aapp.quarantineIgnored') // '' ) eq 'true' ) {
            my ( $rc, $failed ) = AAPP::Plan::quarantine( $wt, $pid, @files );
            if ( $rc != RETURN_OK ) {
                AAPP::Logger::print_msg( 'WARN', "[Abort] Could not quarantine $failed; the worktree $rel is kept. Remove it with 'git worktree remove --force $rel'." );
                return 0;
            }
        }
        AAPP::Plan::drop_worktree($wt);
        if ( !-d $wt ) {
            AAPP::Logger::print_msg( 'NOTICE', "🧹 [Abort] Removed worktree $rel." );
            $removed = 1;
        }
    }
    drop_branch( $br, '', AAPP::State::plan_base_branch($dest) // '', $ab ) if !AAPP::State::is_group_plan($dest);
    return $removed;
}

# Usage     : drop_branch($branch, $note, $parent, \%ab)
# Purpose   : Deletes a branch with a warning naming its commit ('keep-branch' keeps it); the open issues
#             that targeted it move to its parent.
# Returns   : RETURN_OK.
sub drop_branch
{
    my ( $br, $note, $parent, $ab ) = @_;
    if ( !defined $br || !_branch_exists($br) ) {
        return RETURN_OK;
    }
    if ( $ab->{keep} ) {
        AAPP::Logger::print_msg( 'INFO', "Branch '$br' preserved." );
        return RETURN_OK;
    }
    my $sha = AAPP::Plan::short_sha($br);
    my ($deleted) = AAPP::Git::Refs::branch_delete($br);
    if ( $deleted == RETURN_OK ) {
        AAPP::Logger::print_msg( 'WARN', "[Abort] Deleted branch '$br' (was $sha) with its commits." . ( $note ne '' ? " $note" : '' ) );
        AAPP::Plan::issues_follow_branch( $br, $parent );
    } else {
        AAPP::Logger::print_msg( 'WARN', "[Abort] Could not delete branch '$br'; delete it with 'git branch -D $br'." );
    }
    return RETURN_OK;
}

# Usage     : observe($archived_plan_file, 'P-12', $reason, \%ab, \@removed)
# Purpose   : The post-abort hook and its event.
# Returns   : RETURN_OK.
sub observe
{
    my ( $dest, $pid, $reason, $ab, $removed ) = @_;
    my ( $wt, $br ) = AAPP::Plan::worktree_abs($dest);
    my $data = AAPP::Plan::hook_data( command => '"plan"', event => '"abort"', plan_id => AAPP::JSON::json_str($pid),
        plan_file => AAPP::JSON::json_str( 'aborted/' . File::Basename::basename($dest) ), reason => AAPP::JSON::json_str($reason),
        worktree => AAPP::JSON::json_str( $wt // '' ), branch => AAPP::JSON::json_str( $br // '' ), commits => AAPP::Plan::hook_list( AAPP::State::plan_commits($dest) ) );
    if ( AAPP::Plan::hook( 'post-abort', $data ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'WARN', '[Abort] A post-abort hook failed; the abort stands.' );
    }
    my $n = AAPP::Plan::target_issue($dest);
    AAPP::Logger::log_event( 'plan', 'abort', {
        id               => $pid,
        kind             => AAPP::State::is_group_plan($dest) ? 'group' : 'plan',
        reason           => $reason,
        target_issue     => defined $n ? "#$n" : '',
        keep_branch      => $ab->{keep},
        worktree_removed => ( grep { $_ eq $pid } @{$removed} ) ? 1 : 0,
        aborted_members  => [ map { AAPP::Plan::id_of($_) } @{ $ab->{open} } ],
        withdrawn_requests => $ab->{withdrawn} // [],
    } );
    return RETURN_OK;
}

# Usage     : if ( _branch_exists('feature/x') ) { ... }
# Purpose   : Whether a local branch exists.
# Returns   : 1 or 0.
sub _branch_exists
{
    my ($name) = @_;
    require AAPP::Git::Refs;
    my ( undef, $yes ) = AAPP::Git::Refs::ref_exists("refs/heads/$name");
    return $yes;
}

1;
