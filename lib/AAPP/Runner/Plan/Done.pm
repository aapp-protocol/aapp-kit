package AAPP::Runner::Plan::Done;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::CommitEngine ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::Issue  ();
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::State  ();
use AAPP::Util   ();
use AAPP::Git          ();
use AAPP::Git::Refs    ();
use AAPP::Git::History ();
use AAPP::Git::Index   ();

# 'done <id> [ squash | ff | hook | no-integrate ] [ target <branch> ] [ no-cleanup ] [ force-cleanup ]
# [ override-hotfix-cap ]'
our %SPEC = (
    verb     => 'plan done',
    targets  => [$AAPP::Runner::Plan::PLAN],
    keywords => { target => 'optional' },
    tokens   => [qw(squash ff hook no-integrate no-cleanup force-cleanup override-hotfix-cap)],
    texts    => 0,
);

# Usage     : AAPP::Runner::Plan::Done->run($id, [squash|ff|hook|no-integrate] [target <b>] [no-cleanup]
#             [force-cleanup] [override-hotfix-cap])
# Purpose   : 'aapp plan done': archives an implemented plan to done/ with its ledger row, closes its
#             issues, and integrates its branch (squash / fast-forward / handler) with every check made
#             first; on an archived plan it retries the integration. A group reaches 'aapp group done'
#             through the kind switch of AAPP::Runner::Plan. The landing question under manual goes to
#             the terminal while the rest of the output is caught.
# Returns   : The result: plan_id, file, status, branch, commit; a refusal before any change on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $ig;
    ( $rc, $ig ) = AAPP::Plan::ig_new( $parsed->{tokens}, $parsed->{keywords}{target} );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal("$ig See 'aapp help plan'");
    }
    my $query = $parsed->{targets}[0];
    STDOUT->flush();
    open( my $terminal, '>&', \*STDOUT ) or die "System: cannot keep stdout for the landing question: $!\n";
    local $AAPP::Plan::ASK_OUT = $terminal;
    my %data;
    return AAPP::Runner::Plan::outcome( sub { return done_steps( $query, $ig, {}, \%data ) }, 'The plan was not archived.', sub { return \%data } );
}

# Usage     : my $rc = done_flow($id, \@args, \%kind)
# Purpose   : A 'done' from another runner (AAPP::Runner::Group::Done): its words read by the plan's
#             spec, then the steps.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub done_flow
{
    my ( $query, $args, $kind ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, $query, @{$args} );
    my $ig = $parsed;
    ( $rc, $ig ) = AAPP::Plan::ig_new( $parsed->{tokens}, $parsed->{keywords}{target} ) if $rc == RETURN_OK;
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] $ig" );
        return RETURN_FAIL;
    }
    return done_steps( $query, $ig, $kind, {} );
}

# Usage     : my $rc = done_steps($id, \%ig, \%kind, \%data)
# Purpose   : The steps both 'done's share: the landing mode, the status, protocol, worktree, TDD,
#             commits and governance checks, the landing's preflight, the archive and the integration.
#             %kind is empty for a plan; AAPP::Runner::Group::Done gives a group's steps: group (1),
#             landing (sets the landing), checks, prepare, commits, docs, requests, rollback. %data gets
#             the archived plan's fields (lifecycle_data).
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub done_steps
{
    my ( $query, $ig, $kind, $data ) = @_;
    my $rc;
    if ( !$ig->{no} && defined $query && $query ne '' && !defined AAPP::Plan::plan_file_quiet( $query, 'done' ) ) {
        my $df = AAPP::Plan::plan_file_quiet( $query, 'done', 'done' );
        if ( defined $df ) {
            $rc = standalone( $df, $ig );
            %{$data} = %{ AAPP::Runner::Plan::lifecycle_data($df) } if $rc == RETURN_OK;
            return $rc;
        }
    }
    my $pf = AAPP::Plan::plan_file( $query, 'done' );
    if ( !defined $pf || AAPP::Plan::refuse_uncommitted( $pf, 'Done' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    # How the plan lands is settled first: a question waiting for a person holds no check or lock.
    if ( AAPP::Plan::ig_decide( $pf, $ig ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( ( AAPP::Config::plan_status_slug($pf) // '' ) ne 'in-development' ) {
        AAPP::Logger::print_msg( 'ERROR', '[Done Refusal] Plan is not ⚡ In Development (current status: ' . AAPP::Config::plan_status_text($pf) . ').' );
        AAPP::Logger::print_msg( 'ERROR', "   Start it with 'aapp plan start $query' and implement it before archiving." );
        return RETURN_FAIL;
    }
    my %d = ( pf => $pf, pid => AAPP::Plan::id_of($pf), ig => $ig, group => $kind->{group} ? 1 : 0, kind => $kind );
    if ( protocol_check($pf) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( $kind->{checks} && $kind->{checks}->( \%d ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    @d{qw(wt wt_br wt_rel)} = AAPP::Plan::worktree_abs($pf);
    if ( defined $d{wt} && -d $d{wt} && ( AAPP::Git::Index::has_changes( { dir => $d{wt} } ) )[1] ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] The plan's worktree $d{wt_rel} has uncommitted changes; commit or discard them first." );
        return RETURN_FAIL;
    }
    if ( tdd_gate( \%d ) != RETURN_OK || commits_gate( \%d ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    require AAPP::Governance;
    if ( AAPP::Governance::check_gate( 'done', $d{pid}, $pf ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    $kind->{landing}->($ig) if $kind->{landing};
    if ( $ig->{do} ) {
        if ( AAPP::Plan::ig_preflight( $pf, $d{pid}, $ig ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        if ( $ig->{auto_rebased} ) {
            AAPP::State::forget($pf);
            read_commits( \%d );
        }
    }
    if ( $kind->{prepare} && $kind->{prepare}->( \%d ) != RETURN_OK ) {
        $kind->{rollback}->( \%d ) if $kind->{rollback};
        return AAPP::Plan::ig_release( $ig, RETURN_FAIL );
    }
    my $result = archive( \%d );
    if ( $result != RETURN_OK && $kind->{rollback} && -f $pf ) {
        $kind->{rollback}->( \%d );
    }
    $rc = AAPP::Plan::ig_release( $ig, $result );
    if ( $rc == RETURN_OK ) {
        my $archived = AAPP::Plan::archived_file( $d{pid} );
        %{$data} = %{ AAPP::Runner::Plan::lifecycle_data( $archived // $pf ) };
    }
    return $rc;
}

# Usage     : my $rc = protocol_check($plan_file)
# Purpose   : A plan (not a group or a mini plan) is archived only with one sound protocol marker pair,
#             which the archive empties; a missing or broken pair refuses, naming the fault.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub protocol_check
{
    my ($pf) = @_;
    require AAPP::Runner::Plan::Start;
    if ( !AAPP::Runner::Plan::Start::protocol_kind($pf) ) {
        return RETURN_OK;
    }
    my $doc = AAPP::Doc::Plan->plan_read($pf) // return RETURN_ERROR;
    my @faults = $doc->protocol_empty();
    if ( !@faults ) {
        return RETURN_OK;
    }
    AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] The protocol block cannot be emptied: $_." ) foreach @faults;
    AAPP::Logger::print_msg( 'ERROR', '   Keep one <!-- AAPP-PROTOCOL:START … --> line and one <!-- AAPP-PROTOCOL:END --> line, in that order, under the header fields.' );
    return RETURN_FAIL;
}

# Usage     : my $rc = tdd_gate(\%d)
# Purpose   : A plan with Required Test Files is archived only with every Required Tests box ticked
#             (at least one) and every test file on disk and tracked where its code lives.
# Returns   : RETURN_OK with the badge set; RETURN_FAIL after an [ ERROR ] line.
sub tdd_gate
{
    my ($d) = @_;
    my $pf = $d->{pf};
    $d->{badge} = '';
    if ( !AAPP::State::plan_has_required_test_files($pf) ) {
        return RETURN_OK;
    }
    my ( $open, $ticked ) = required_ticks($pf);
    if ( @{$open} ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Plan has unticked test assertions under '### 🧪 Required Tests':" );
        AAPP::Logger::print_msg( 'ERROR', "     $_" ) foreach @{$open};
        AAPP::Logger::print_msg( 'ERROR', '   All required test assertions must be verified and checked off ([x]) before archiving.' );
        return RETURN_FAIL;
    }
    if ( !$ticked ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Plan declares '### 🧪 Required Test Files' but has 0 completed test assertions under '### 🧪 Required Tests'." );
        return RETURN_FAIL;
    }
    my $paths = AAPP::Paths::resolve();
    my $root  = defined $d->{wt} && -d $d->{wt} ? $d->{wt} : $paths->{root};
    foreach my $f ( AAPP::State::plan_required_test_files($pf) ) {
        if ( !-f "$root/$f" && !-f "$paths->{primary_root}/$f" && !-f $f ) {
            AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Required test file '$f' is missing from disk." );
            return RETURN_FAIL;
        }
        if ( !( AAPP::Git::Index::is_tracked( $f, { dir => $root } ) )[1] && !( AAPP::Git::Index::is_tracked( $f, { dir => $paths->{primary_root} } ) )[1] ) {
            AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Required test file '$f' is not tracked in Git." );
            return RETURN_FAIL;
        }
    }
    $d->{badge} = "tdd ($ticked/$ticked)";
    return RETURN_OK;
}

# Usage     : my ($open, $ticked) = required_ticks($plan_file)
# Purpose   : The boxes of §3's '### 🧪 Required Tests' (fenced blocks skipped).
# Returns   : (\@unticked_lines, $ticked_count).
sub required_ticks
{
    my ($pf) = @_;
    my $ticked = 0;
    my @open;
    my $doc = -f $pf ? AAPP::Doc::Plan->plan_read($pf) : undef;
    my $sub = $doc ? $doc->sub_block( 'Implementation Steps', 'Required Tests' ) : undef;
    my @lines  = $sub ? map { AAPP::Doc::bare($_) } $doc->_flatten($sub) : ();
    my @inside = AAPP::Doc::fenced( \@lines );
    foreach my $i ( 1 .. $#lines ) {
        next if $inside[$i];
        my $item = $lines[$i] =~ s/^\s+//r;
        next if substr( $item, 0, 3 ) ne '- [' || substr( $item, 4, 1 ) ne ']';
        my $tick = substr( $item, 3, 1 );
        push @open, $lines[$i] if $tick eq ' ';
        $ticked++ if $tick eq 'x' || $tick eq 'X';
    }
    return ( \@open, $ticked );
}

# Usage     : read_commits(\%d)
# Purpose   : The recorded commits and the one the archive names (the last; else HEAD).
# Returns   : 1.
sub read_commits
{
    my ($d) = @_;
    my @shas = AAPP::State::plan_commits( $d->{pf} );
    $d->{commits} = \@shas;
    $d->{sha}     = @shas ? $shas[-1] : ( AAPP::Git::Refs::short( 'HEAD', { len => 7 } ) )[1] || '0000000';
    $d->{kind}{commits}->($d) if $d->{kind} && $d->{kind}{commits};
    return 1;
}

# Usage     : my $rc = commits_gate(\%d)
# Purpose   : A plan (not a group) records its commits, and each is in a branch
#             or a tag; without any, the commits touching its Target Files are offered.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub commits_gate
{
    my ($d) = @_;
    my $root = AAPP::Paths::resolve()->{root};
    read_commits($d);
    my @shas = AAPP::State::plan_commits( $d->{pf} );
    if ( !@shas && !$d->{group} ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Plan '$d->{pid}' has no recorded commits under '* **Commits:**'." );
        my @targets = AAPP::State::plan_target_paths( $d->{pf} );
        if (@targets) {
            my $base  = AAPP::State::plan_base( $d->{pf} );
            my $range = defined $base ? "$base..HEAD" : 'HEAD';
            my ( undef, $log ) = AAPP::Git::History::log_lines( { range => $range, format => '%h %s', paths => \@targets, dir => $root } );
            my @cand = @{$log}[ 0 .. 4 ];
            @cand = grep { defined && $_ ne '' } @cand;
            if (@cand) {
                AAPP::Logger::print_msg( 'ERROR', '   Candidate implementation commits touching target files:' );
                AAPP::Logger::print_msg( 'ERROR', "     • $_" ) foreach @cand;
            }
        }
        AAPP::Logger::print_msg( 'ERROR', "   Record implementation commits with 'aapp commit adopt <sha>' before archiving." );
        return RETURN_FAIL;
    }
    foreach my $sha (@shas) {
        my ($is_commit) = AAPP::Git::Refs::rev( "$sha^{commit}", { dir => $root } );
        if ( $is_commit != RETURN_OK ) {
            AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Recorded commit '$sha' not found in repository." );
            return RETURN_FAIL;
        }
        my ( undef, $holders ) = AAPP::Git::Refs::refs_containing( $sha, [ 'refs/heads/', 'refs/tags/' ], { dir => $root } );
        if ( !@{$holders} ) {
            AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Recorded commit '$sha' is not reachable from any branch or tag." );
            AAPP::Logger::print_msg( 'ERROR', '   Ensure the commit belongs to a branch before archiving.' );
            return RETURN_FAIL;
        }
    }
    return RETURN_OK;
}

# Usage     : my $rc = archive(\%d)
# Purpose   : From pre-done on: the group's docs commit, the squash and the parent's fast-forward, the
#             move to done/ with its ledger row and closed issues in one commit (a failure puts it all
#             back), then the integration and cleanup.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub archive
{
    my ($d)   = @_;
    my $pf    = $d->{pf};
    my $pid   = $d->{pid};
    my $ig    = $d->{ig};
    my $plans = AAPP::State::plans_root();
    my $files;
    if ( $ig->{do} && defined $ig->{target_br} && defined $ig->{plan_br} ) {
        ( undef, $files ) = AAPP::Git::Index::diff_paths( $ig->{target_br}, $ig->{plan_br} );
    }
    my $data = AAPP::Plan::pre_done_data(
        plan_id     => $pid,
        plan_file   => $pf,
        type        => ( $d->{group} ? 'group' : 'plan' ),
        commit_hash => $d->{sha},
        commits     => $d->{commits},
        worktree    => $d->{wt} // '',
        files       => $files,
        dir         => ( defined $d->{wt} && -d $d->{wt} ? $d->{wt} : undef ),
    );
    if ( AAPP::Plan::hook( 'pre-done', $data ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] pre-done hook vetoed archiving of plan '$pid'." );
        return RETURN_FAIL;
    }
    if ( $d->{kind}{docs} && $d->{kind}{docs}->($d) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $bname = File::Basename::basename($pf);
    my $done  = "$plans/done/$bname";
    my $close = AAPP::Plan::target_issue($pf);
    my $where = '';
    if ( defined $close ) {
        $where = AAPP::State::ledger_locate($close) // '';
        if ( $where eq '' ) {
            AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Target issue #$close is in neither ISSUES.md nor done/000-issues-archive.md." );
            return RETURN_FAIL;
        }
    }
    my $sq = AAPP::Plan::sq_decide( $pf, $pid, $d->{group}, defined AAPP::Plan::made_for_issue($pf) ? 1 : 0, $ig );
    my $recorded;
    if ( $sq->{do} ) {
        if ( AAPP::Plan::sq_run( $pf, $pid, $sq ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        $recorded = AAPP::Doc::Plan::commits_render( $sq->{new} );
        @{$d}{qw(sha commits)} = ( $sq->{new}, [ $sq->{new} ] );
    }
    my $landed = 0;
    if ( $ig->{do} && !$ig->{already} && $ig->{mode} ne 'hook' ) {
        if ( AAPP::Plan::ig_land_ref($ig) != RETURN_OK ) {
            AAPP::Plan::sq_restore($sq) if $sq->{do};
            return RETURN_FAIL;
        }
        $landed = 1;
    }
    # What the archive changes, kept until its commit lands; a failure puts it back.
    my @keep = ( ( map { 'current/' . File::Basename::basename($_) } glob("$plans/current/*.md") ), 'done/000-archive-ledger.md', AAPP::State::ledger_commit_paths(),
        $AAPP::Plan::QUEUE_FILE );
    my %snap = map { $_ => AAPP::Plan::snapshot("$plans/$_") } grep { -f "$plans/$_" } @keep;
    my $undo = sub {
        my ($unstaged) = AAPP::Git::Index::unstage( [], { dir => $plans } );
        AAPP::Logger::print_msg( 'WARN', "Could not unstage the plans worktree: " . AAPP::Git::last_error() ) if $unstaged != RETURN_OK;
        AAPP::Plan::undo_new($done);
        AAPP::Plan::rollback_files( $plans, \%snap );
        AAPP::Plan::sq_restore($sq)       if $sq->{do};
        AAPP::Plan::ig_rollback_ref($ig) if $landed;
        return RETURN_FAIL;
    };
    my $empty = AAPP::Runner::Plan::Start::protocol_kind($pf);
    if ( AAPP::Plan::plan_move( $pf, $done ) != RETURN_OK ) {
        return $undo->();
    }
    AAPP::Plan::plan_edit(
        $done,
        sub {
            my ($doc) = @_;
            $doc->set_field( 'Status', '✅ Done' ) if defined $doc->field('Status');
            $doc->set_field( 'Commits', $recorded ) if defined $recorded;
            $doc->protocol_empty() if $empty;
            return 1;
        }
    );
    my $br = $d->{wt_br} // AAPP::Paths::current_branch() // '';
    my ( $arc, @amend_rels ) = AAPP::Plan::close_requests( $done, $pid, 'done', $sq->{do} ? $sq->{new} : '', $br );
    if ( $arc != RETURN_OK ) {
        return $undo->();
    }
    if ( $d->{kind}{requests} ) {
        my $keep = sub { my ($rel) = @_; $snap{$rel} //= AAPP::Plan::snapshot("$plans/$rel") if -f "$plans/$rel"; return 1; };
        my ( $rrc, @rels ) = $d->{kind}{requests}->( $done, $keep );
        if ( $rrc != RETURN_OK ) {
            return $undo->();
        }
        push @amend_rels, grep { $_ ne "done/$bname" } @rels;
    }
    my $own_ledger   = AAPP::State::ledger_file($done);
    my @own_requests = defined $own_ledger ? grep { $_->{requester} eq $pid && ( $_->{path} ne '' || $_->{heading} ne '' ) } AAPP::State::amend_requests($own_ledger) : ();
    AAPP::State::forget($done);
    AAPP::Plan::change_log_add( $done, 'Plan implementation completed and archived to done/.' );
    my $ledger = "$plans/done/000-archive-ledger.md";
    my $title  = AAPP::Plan::title_of($done);
    if ( -f $ledger ) {
        my $summary = $title ne '' ? $title : 'None';
        $summary .= " ($d->{badge})" if $d->{badge} ne '';
        $summary =~ s/\|/\\|/g;
        my $row = '| ' . AAPP::Plan::today() . " | `$pid` | [`$bname`]($bname) | " . AAPP::Plan::target_cell($done) . " | `$d->{sha}` | $summary |";
        if ( AAPP::Plan::archive_ledger_add( $ledger, $row ) == RETURN_ERROR ) {
            return $undo->();
        }
    }
    my $summary = "[$pid]($bname) - $title";
    my ( @closed, @notes, @unblocked, @skipped );
    my $payload;
    if ( $where eq 'active' ) {
        $payload = AAPP::Issue::issue_payload($close);
        if ( AAPP::Issue::ledger_archive_row( $close, $d->{sha}, $summary ) != RETURN_OK ) {
            return $undo->();
        }
        push @unblocked, AAPP::Issue::unblock_plans( $close, $d->{sha} );
    }
    my $parent = AAPP::State::plan_base_branch($done) // '';
    foreach my $an ( map { s/^#//r } AAPP::State::plan_also_closes($done) ) {
        if ( !defined AAPP::State::ledger_row($an) ) {
            push @notes, "   Also closes : #$an is already archived; skipped.";
            push @skipped, "#$an";
            next;
        }
        my $ab = AAPP::Issue::issue_branch($an) // '';
        if ( $ab ne '' && $ab ne $parent && !( AAPP::Git::History::is_ancestor( $d->{sha}, $ab ) )[1] ) {
            push @notes, "   Also closes : #$an stays open: its branch '$ab' does not hold `$d->{sha}`; 'aapp issue close $an' once it does.";
            push @skipped, "#$an";
            next;
        }
        my $ap = AAPP::Issue::issue_payload($an);
        if ( AAPP::Issue::ledger_archive_row( $an, $d->{sha}, $summary ) != RETURN_OK ) {
            return $undo->();
        }
        push @unblocked, AAPP::Issue::unblock_plans( $an, $d->{sha} );
        push @closed, [ $an, $ap ];
    }
    my $relinked = AAPP::Plan::ledger_relink( "current/$bname", "done/$bname" );
    if ( !defined $relinked ) {
        return $undo->();
    }
    my @paths = ( "current/$bname", "done/$bname" );
    push @paths, @amend_rels;
    push @paths, 'done/000-archive-ledger.md' if -f $ledger;
    if ( $where eq 'active' || @closed ) {
        push @paths, AAPP::State::ledger_commit_paths(), @unblocked;
    } elsif ($relinked) {
        push @paths, AAPP::State::ledger_commit_paths( 'issues', 'roadmap' );
    }
    push @paths, $AAPP::Plan::QUEUE_FILE if AAPP::Plan::queue_prune($pid);
    my %seen;
    @paths = grep { !$seen{$_}++ } @paths;
    my $noun = $d->{kind}{noun} // 'plan';
    if ( AAPP::CommitEngine::plans_commit( "$noun(done): archive $pid to done/", @paths ) != RETURN_OK ) {
        $undo->();
        AAPP::Logger::print_msg( 'ERROR', "[Done] The archive commit failed; the plan and ledgers are restored. Run 'aapp $noun done $pid' again." );
        return RETURN_FAIL;
    }
    AAPP::Plan::clear_buffers( $pid, $bname );
    my $scratch = AAPP::Paths::scratch_path($pid);
    unlink($scratch) if defined $scratch && -f $scratch;
    AAPP::Paths::remove_plan_rfcs($pid);
    if ( $where eq 'active' ) {
        AAPP::Issue::issue_notify_close( $close, $d->{sha}, $summary, $pid, $payload );
        AAPP::Plan::say_line("   Issue closed : #$close -> done/000-issues-archive.md");
    }
    foreach my $c (@closed) {
        AAPP::Issue::issue_notify_close( $c->[0], $d->{sha}, $summary, $pid, $c->[1] );
        AAPP::Plan::say_line("   Also closes : #$c->[0] -> done/000-issues-archive.md");
    }
    AAPP::Plan::say_line(@notes);
    AAPP::Plan::hook( 'post-done', AAPP::Plan::hook_data( command => '"plan"', event => '"done"', plan_id => AAPP::JSON::json_str($pid),
        plan_file => AAPP::JSON::json_str("done/$bname"), commit_hash => AAPP::JSON::json_str( $d->{sha} ), commits => AAPP::Plan::hook_list( @{ $d->{commits} } ),
        worktree => AAPP::JSON::json_str( $d->{wt_rel} // 'none' ) ) );
    my $event = sub {
        AAPP::Logger::log_event( 'done', 'done', {
            id               => $pid,
            kind             => $d->{group} ? 'group' : 'plan',
            integrate        => $ig->{do} ? $ig->{mode} : defined $d->{wt} ? 'manual' : 'direct',
            recorded_sha     => $d->{sha},
            parent_branch    => $ig->{target_br} // $parent,
            worktree_removed => ( defined $d->{wt} && !-d $d->{wt} ) ? '1' : '0',
            closed_issues    => [ ( $where eq 'active' ? ("#$close") : () ), map {"#$_->[0]"} @closed ],
            skipped_issues   => [@skipped],
            unblocked_plans  => [@unblocked],
            tdd_badge        => $d->{badge},
            closed_requests  => [ map {"R$_->{n}"} grep { $_->{state} =~ /^closed\b/ } @own_requests ],
        } );
    };
    AAPP::Logger::print_msg( 'NOTICE', "🏛️  [Done] Plan '$pid' archived to done/$bname." );
    AAPP::Plan::say_line( "   Commit SHA   : $d->{sha}", "   Ledger       : $ledger" );
    AAPP::Plan::freed_notice( AAPP::State::plan_target_paths($done), map { $_->{path} } grep { $_->{path} ne '' } @own_requests );
    if ( $ig->{do} ) {
        my $ran = AAPP::Plan::ig_run( $done, $pid, $ig );
        $event->();
        if ( $ran != RETURN_OK ) {
            return RETURN_FAIL;
        }
        AAPP::Issue::issue_bring_fix_to_groups( $close, $d->{sha} ) if $where eq 'active';
        if ( AAPP::Issue::issue_unblock_landed(1) != RETURN_OK ) {
            AAPP::Logger::print_msg( 'WARN', "[Done] Could not check the plans waiting for a fix; 'aapp status' does it." );
        }
        return $ig->{codemap_failed} ? RETURN_FAIL : RETURN_OK;
    }
    $event->();
    if ( defined $d->{wt} ) {
        AAPP::Plan::say_line( "   Worktree     : $d->{wt_rel} ($d->{wt_br}) is kept. Integrate with: aapp plan done $pid squash | ff | hook", '   Or by hand, after integrating the branch:',
            "      git worktree remove $d->{wt_rel}   # also deletes ignored files there (local env files, build output)",
            "      git branch -D $d->{wt_br}   # after a squash merge, where -d refuses" );
    }
    return RETURN_OK;
}

# Usage     : my $rc = standalone($done_file, $ig)
# Purpose   : 'aapp plan done <id>' on an archived plan (archived only, a refused handler or a refused
#             cleanup): the checks, the squash with the records corrected, the integration.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub standalone
{
    my ( $pf, $ig ) = @_;
    my $pid = AAPP::Plan::id_of($pf);
    $ig->{req} = 1;
    if ( AAPP::Plan::ig_decide( $pf, $ig ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( $ig->{no} ) {
        AAPP::Plan::say_line("$pid stays archived; nothing landed.");
        return RETURN_OK;
    }
    if ( AAPP::Plan::ig_preflight( $pf, $pid, $ig ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( $ig->{auto_rebased} ) {
        my ( undef, $tip )   = AAPP::Git::Refs::short( $ig->{plan_br}, { len => 7 } );
        my ( undef, $files ) = defined $ig->{target_br} ? AAPP::Git::Index::diff_paths( $ig->{target_br}, $ig->{plan_br} ) : ( RETURN_OK, [] );
        my $data = AAPP::Plan::pre_done_data(
            plan_id     => $pid,
            plan_file   => $pf,
            type        => ( AAPP::State::is_group_plan($pf) ? 'group' : 'plan' ),
            commit_hash => $tip // '',
            commits     => [],
            worktree    => $ig->{wt} // '',
            files       => $files,
        );
        if ( AAPP::Plan::hook( 'pre-done', $data ) != RETURN_OK ) {
            AAPP::Logger::print_msg( 'ERROR', '[Integrate] pre-done hook vetoed integration after rebase.' );
            return AAPP::Plan::ig_release( $ig, RETURN_FAIL );
        }
    }
    my $sq = AAPP::Plan::sq_decide( $pf, $pid, AAPP::State::is_group_plan($pf) ? 1 : 0, 0, $ig );
    if ( $sq->{do} && AAPP::Plan::sq_run( $pf, $pid, $sq ) != RETURN_OK ) {
        return AAPP::Plan::ig_release( $ig, RETURN_FAIL );
    }
    if ( AAPP::Plan::ig_run( $pf, $pid, $ig ) != RETURN_OK ) {
        AAPP::Plan::sq_restore($sq) if $sq->{do};
        return AAPP::Plan::ig_release( $ig, RETURN_FAIL );
    }
    if ( $sq->{do} && AAPP::Plan::sq_correct_records( $pf, $pid, $sq ) != RETURN_OK ) {
        return AAPP::Plan::ig_release( $ig, RETURN_FAIL );
    }
    if ( AAPP::Issue::issue_unblock_landed(1) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'WARN', "[Done] Could not check the plans waiting for a fix; 'aapp status' does it." );
    }
    AAPP::Logger::log_event( 'done', 'done', { id => $pid, kind => AAPP::State::is_group_plan($pf) ? 'group' : 'plan', integrate => $ig->{mode},
        recorded_sha => $sq->{do} ? $sq->{new} : '', parent_branch => $ig->{target_br},
        worktree_removed => ( defined $ig->{wt} && $ig->{wt} ne '' && !-d $ig->{wt} ) ? '1' : '0' } );
    return AAPP::Plan::ig_release( $ig, $ig->{codemap_failed} ? RETURN_FAIL : RETURN_OK );
}

1;
