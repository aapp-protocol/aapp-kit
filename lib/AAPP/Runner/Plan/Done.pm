package AAPP::Runner::Plan::Done;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::CommitEngine ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR);
use AAPP::Amend ();
use AAPP::Cache ();
use AAPP::Doc::Body ();
use AAPP::Doc::Head ();
use AAPP::Doc::Plan ();
use AAPP::Doc::Targets ();
use AAPP::Implemented ();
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
#             the terminal.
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
    my %data;
    my ( $d_rc, $message ) = done_steps( $query, $ig, {}, \%data );
    if ( $d_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $d_rc );
    }
    return AAPP::Runner::Plan::result( $message, \%data );
}

# Usage     : my ( $rc, $message ) = done_flow($id, \@args, \%kind)
# Purpose   : A 'done' from another runner (AAPP::Runner::Group::Done): its words read by the plan's
#             spec, then the steps.
# Returns   : (RETURN_OK, message), or (RETURN_FAIL or RETURN_ERROR, message).
sub done_flow
{
    my ( $query, $args, $kind ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, $query, @{$args} );
    my $ig = $parsed;
    ( $rc, $ig ) = AAPP::Plan::ig_new( $parsed->{tokens}, $parsed->{keywords}{target} ) if $rc == RETURN_OK;
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $ig );
    }
    return done_steps( $query, $ig, $kind, {} );
}

# Usage     : my ( $rc, $message ) = done_steps($id, \%ig, \%kind, \%data)
# Purpose   : The steps both 'done's share: the landing mode, the status, protocol, worktree, TDD,
#             commits and governance checks, the landing's preflight, the archive and the integration.
#             %kind is empty for a plan; AAPP::Runner::Group::Done gives a group's steps: group (1),
#             landing (sets the landing), checks, prepare, commits, docs, requests, rollback (each
#             returning (rc, message)). %data gets the archived plan's fields (lifecycle_data).
# Returns   : (RETURN_OK, message), or (RETURN_FAIL or RETURN_ERROR, message).
sub done_steps
{
    my ( $query, $ig, $kind, $data ) = @_;
    if ( !$ig->{no} && defined $query && $query ne '' && ( AAPP::Plan::plan_file( $query, 'done' ) )[0] != RETURN_OK ) {
        my ( $d_rc, $df ) = AAPP::Plan::plan_file( $query, 'done', 'done' );
        if ( $d_rc == RETURN_OK ) {
            my ( $s_rc, $s_why ) = standalone( $df, $ig );
            %{$data} = %{ AAPP::Runner::Plan::lifecycle_data($df) } if $s_rc == RETURN_OK;
            return ( $s_rc, $s_why );
        }
    }
    my ( $p_rc, $pf ) = AAPP::Plan::plan_file( $query, 'done' );
    if ( $p_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $pf );
    }
    my ( $u_rc, $u_why ) = AAPP::Plan::refuse_uncommitted( $pf, 'Done' );
    if ( $u_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $u_why );
    }
    # How the plan lands is settled first: a question waiting for a person holds no check or lock.
    my ( $i_rc, $i_why ) = AAPP::Plan::ig_decide( $pf, $ig );
    if ( $i_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $i_why );
    }
    if ( !AAPP::Implemented::holds_targets( AAPP::Doc::Head->plan_doc($pf)->status_slug() // '' ) ) {
        return ( RETURN_FAIL, 'Plan is not ⚡ In Development or 🏁 Implemented (current status: ' . AAPP::Config::plan_status_text($pf) . ").\n"
                . "   Start it with 'aapp plan start $query' and implement it before archiving." );
    }
    my %d = ( pf => $pf, pid => AAPP::Plan::id_of($pf), ig => $ig, group => $kind->{group} ? 1 : 0, kind => $kind );
    my ( $c_rc, $c_why ) = protocol_check($pf);
    if ( $c_rc != RETURN_OK ) {
        return ( $c_rc, $c_why );
    }
    if ( $kind->{checks} ) {
        my ( $k_rc, $k_why ) = $kind->{checks}->( \%d );
        if ( $k_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $k_why );
        }
    }
    @d{qw(wt wt_br wt_rel)} = AAPP::Plan::worktree_abs($pf);
    if ( defined $d{wt} && -d $d{wt} && ( AAPP::Git::Index::has_changes( { dir => $d{wt} } ) )[1] ) {
        return ( RETURN_FAIL, "The plan's worktree $d{wt_rel} has uncommitted changes; commit or discard them first." );
    }
    AAPP::Implemented::warn_shared($pf);
    my ( $w_rc, @work ) = AAPP::Implemented::uncommitted_work( $pf, 'own' );
    if (@work) {
        my $left = $w_rc == RETURN_OK ? AAPP::Implemented::work_text( $pf, 'done leaves these files as they are', @work ) : $work[0];
        AAPP::Logger::print_msg( RETURN_WARN, $left, 1 );
    }
    foreach my $gate ( \&tdd_gate, \&tasks_gate, \&commits_gate, \&record_gate ) {
        my ( $t_rc, $t_why ) = $gate->( \%d );
        if ( $t_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $t_why );
        }
    }
    require AAPP::Governance;
    my ( $g_rc, $g_why ) = AAPP::Governance::check_gate( 'done', $d{pid}, $pf );
    if ( $g_rc == RETURN_FAIL ) {
        return ( RETURN_FAIL, $g_why );
    }
    AAPP::Logger::print_msg( $g_rc, $g_why, 1 );
    $kind->{landing}->($ig) if $kind->{landing};
    if ( $ig->{do} ) {
        my ( $f_rc, $f_why ) = AAPP::Plan::ig_preflight( $pf, $d{pid}, $ig );
        if ( $f_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $f_why );
        }
        if ( $ig->{auto_rebased} ) {
            AAPP::Cache::forget($pf);
            read_commits( \%d );
        }
        # Again under the parent's lock: the branch may have been rebased, or have moved.
        $ig->{tip} = AAPP::Plan::full_sha("refs/heads/$ig->{plan_br}");
        my ( $n_rc, $n_why ) = record_gate( \%d );
        if ( $n_rc != RETURN_OK ) {
            return AAPP::Plan::ig_release( $ig, RETURN_FAIL, $n_why );
        }
    }
    if ( $kind->{prepare} ) {
        my ( $r_rc, $r_why ) = $kind->{prepare}->( \%d );
        if ( $r_rc != RETURN_OK ) {
            $kind->{rollback}->( \%d ) if $kind->{rollback};
            return AAPP::Plan::ig_release( $ig, RETURN_FAIL, $r_why );
        }
    }
    my ( $rc, $message ) = archive( \%d );
    if ( $rc != RETURN_OK && $kind->{rollback} && -f $pf ) {
        $kind->{rollback}->( \%d );
    }
    AAPP::Plan::ig_release($ig);
    if ( $rc == RETURN_OK ) {
        my $archived = AAPP::Plan::archived_file( $d{pid} );
        %{$data} = %{ AAPP::Runner::Plan::lifecycle_data( $archived // $pf ) };
    }
    return ( $rc, $message );
}

# Usage     : my ( $rc, $message ) = protocol_check($plan_file)
# Purpose   : A plan (not a group or a mini plan) is archived only with one sound protocol marker pair,
#             which the archive empties; a missing or broken pair refuses, naming the fault.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL or RETURN_ERROR, message).
sub protocol_check
{
    my ($pf) = @_;
    require AAPP::Runner::Plan::Start;
    if ( !AAPP::Runner::Plan::Start::protocol_type($pf) ) {
        return ( RETURN_OK, '' );
    }
    my ( $d_rc, $doc ) = AAPP::Doc::Head->plan_read($pf);
    if ( $d_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $doc );
    }
    my @faults = $doc->protocol_empty();
    if ( !@faults ) {
        return ( RETURN_OK, '' );
    }
    return ( RETURN_FAIL, join( "\n", ( map {"The protocol block cannot be emptied: $_."} @faults ),
        '   Keep one <!-- AAPP-PROTOCOL:START … --> line and one <!-- AAPP-PROTOCOL:END --> line, in that order, under the header fields.' ) );
}

# Usage     : my ( $rc, $message ) = tdd_gate(\%d)
# Purpose   : A plan with Required Test Files is archived only with every Required Tests box ticked
#             (at least one) and every test file on disk and tracked where its code lives.
# Returns   : (RETURN_OK, '') with the badge set, or (RETURN_FAIL, message).
sub tdd_gate
{
    my ($d) = @_;
    my $pf = $d->{pf};
    $d->{badge} = '';
    my $doc = AAPP::Doc::Head->plan_doc($pf);
    if ( !AAPP::Doc::Targets::has_required_test_files($doc) ) {
        return ( RETURN_OK, '' );
    }
    my ( $open, $ticked ) = required_ticks($pf);
    if ( @{$open} ) {
        return ( RETURN_FAIL, join( "\n", "Plan has unticked test assertions under 'Required Tests':", ( map {"     $_"} @{$open} ),
            '   All required test assertions must be verified and checked off ([x]) before archiving.' ) );
    }
    if ( !$ticked ) {
        return ( RETURN_FAIL, "Plan declares 'Required Test Files' but has 0 completed test assertions under 'Required Tests'." );
    }
    my $paths = AAPP::Paths::resolve();
    my $root  = defined $d->{wt} && -d $d->{wt} ? $d->{wt} : $paths->{root};
    foreach my $f ( AAPP::Doc::Targets::paths( $doc, 'req_files' ) ) {
        if ( !-f "$root/$f" && !-f "$paths->{primary_root}/$f" && !-f $f ) {
            return ( RETURN_FAIL, "Required test file '$f' is missing from disk." );
        }
        if ( !( AAPP::Git::Index::is_tracked( $f, { dir => $root } ) )[1] && !( AAPP::Git::Index::is_tracked( $f, { dir => $paths->{primary_root} } ) )[1] ) {
            return ( RETURN_FAIL, "Required test file '$f' is not tracked in Git." );
        }
    }
    $d->{badge} = "tdd ($ticked/$ticked)";
    return ( RETURN_OK, '' );
}

# Usage     : my ($open, $ticked) = required_ticks($plan_file)
# Purpose   : The boxes of §3's '### 🧪 Required Tests' (fence items skipped).
# Returns   : (\@unticked_lines, $ticked_count).
sub required_ticks
{
    my ($pf) = @_;
    my $ticked = 0;
    my @open;
    my ( $d_rc, $doc ) = -f $pf ? AAPP::Doc::Head->plan_read($pf) : (RETURN_FAIL);
    my $sub   = $d_rc == RETURN_OK ? $doc->sub_block( 'Implementation Steps', 'Required Tests' ) : undef;
    my @lines = $sub ? map { AAPP::Doc::bare($_) } AAPP::Doc::Body::body_lines($sub) : ();
    foreach my $line (@lines) {
        my $box = AAPP::Doc::Body::checkbox_parse($line) // next;
        push @open, $line if !$box->{ticked};
        $ticked++ if $box->{ticked};
    }
    return ( \@open, $ticked );
}

# Usage     : read_commits(\%d)
# Purpose   : The recorded commits and the one the archive names (the last; else HEAD).
# Returns   : 1.
sub read_commits
{
    my ($d) = @_;
    my @shas = AAPP::Doc::Head->plan_doc( $d->{pf} )->commits();
    $d->{commits} = \@shas;
    $d->{sha}     = @shas ? $shas[-1] : ( AAPP::Git::Refs::short( 'HEAD', { len => 7 } ) )[1] || '0000000';
    $d->{kind}{commits}->($d) if $d->{kind} && $d->{kind}{commits};
    return 1;
}

# Usage     : my ( $rc, $message ) = tasks_gate(\%d)
# Purpose   : A plan (not a group plan) is archived only with every §3 task closed: ticked, or dropped
#             by a deviation in force (AAPP::Doc::Plan::open_tasks).
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) listing the open tasks and the ways to close them.
sub tasks_gate
{
    my ($d) = @_;
    return ( RETURN_OK, '' ) if $d->{group};
    my @open = AAPP::Doc::Plan::open_tasks( AAPP::Doc::Head->plan_doc( $d->{pf} ) );
    return ( RETURN_OK, '' ) if !@open;
    return ( RETURN_FAIL, join( "\n", 'Plan has open §3 tasks:', ( map {"     $_"} @open ),
            "   Tick each finished task (aapp plan commit), or close a dropped one with 'aapp amend deviation $d->{pid} task <n.m> \"<reason>\"'." ) );
}

# Usage     : my ( $rc, $message ) = commits_gate(\%d)
# Purpose   : A plan (not a group) records its commits, and each is in a branch
#             or a tag; without any, the commits touching its Target Files are offered.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub commits_gate
{
    my ($d) = @_;
    my $root = AAPP::Paths::resolve()->{root};
    read_commits($d);
    my $doc  = AAPP::Doc::Head->plan_doc( $d->{pf} );
    my @shas = $doc->commits();
    if ( !@shas && !$d->{group} ) {
        my @lines = ("Plan '$d->{pid}' has no recorded commits under '* **Commits:**'.");
        my @targets = AAPP::Doc::Targets::paths( $doc, 'targets' );
        if (@targets) {
            my $base  = ( $doc->base() )[0];
            my $range = defined $base ? "$base..HEAD" : 'HEAD';
            my ( undef, $log ) = AAPP::Git::History::log_lines( { range => $range, format => '%h %s', paths => \@targets, dir => $root } );
            my @cand = @{$log}[ 0 .. 4 ];
            @cand = grep { defined && $_ ne '' } @cand;
            push @lines, '   Candidate implementation commits touching target files:', map {"     • $_"} @cand if @cand;
        }
        return ( RETURN_FAIL, join( "\n", @lines, "   Record implementation commits with 'aapp commit adopt <sha>' before archiving." ) );
    }
    foreach my $sha (@shas) {
        my ($is_commit) = AAPP::Git::Refs::rev( "$sha^{commit}", { dir => $root } );
        if ( $is_commit != RETURN_OK ) {
            return ( RETURN_FAIL, "Recorded commit '$sha' not found in repository." );
        }
        my ( undef, $holders ) = AAPP::Git::Refs::refs_containing( $sha, [ 'refs/heads/', 'refs/tags/' ], { dir => $root } );
        if ( !@{$holders} ) {
            return ( RETURN_FAIL, "Recorded commit '$sha' is not reachable from any branch or tag.\n   Ensure the commit belongs to a branch before archiving." );
        }
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = record_gate(\%d)
# Purpose   : Every commit of the plan has its record: it passed the kit's checks (AAPP::CommitRecord).
#             Reads pf, pid and ig of %d.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message) naming the commits and the command that checks them.
sub record_gate
{
    my ($d) = @_;
    my @missing = AAPP::Plan::unrecorded_commits( $d->{pf}, $d->{ig}{target_br} // $d->{ig}{target} );
    return ( RETURN_OK, '' ) if !@missing;
    my ( $l_rc, $lines ) = AAPP::Git::History::log_lines( { revs => \@missing, no_walk => 1, format => '%h %s' } );
    my @shown = $l_rc == RETURN_OK ? @{$lines} : @missing;
    my $shas  = join( ' ', map { ( split( / /, $_ ) )[0] } @shown );
    return ( RETURN_FAIL, join( "\n", "$d->{pid} has commits that did not pass the kit's checks in this clone:", ( map {"     $_"} @shown ),
            "   Check and record them: aapp commit adopt $shas plan $d->{pid}" ) );
}

# Usage     : my ( $rc, $message ) = archive(\%d)
# Purpose   : From pre-done on: the group's docs commit, the squash and the parent's fast-forward, the
#             move to done/ with its ledger row and closed issues in one commit (a failure puts it all
#             back), then the integration and cleanup.
# Returns   : (RETURN_OK, message), or (RETURN_FAIL or RETURN_ERROR, message).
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
        return ( RETURN_FAIL, "pre-done hook vetoed archiving of plan '$pid'." );
    }
    if ( $d->{kind}{docs} ) {
        my ( $k_rc, $k_why ) = $d->{kind}{docs}->($d);
        if ( $k_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $k_why );
        }
        $ig->{tip} = AAPP::Plan::full_sha("refs/heads/$ig->{plan_br}");
    }
    my $bname = File::Basename::basename($pf);
    my $done  = "$plans/done/$bname";
    my $close = AAPP::Plan::target_issue($pf);
    my $where = '';
    if ( defined $close ) {
        $where = AAPP::Issue::issue_locate($close) // '';
        if ( $where eq '' ) {
            return ( RETURN_FAIL, "Target issue #$close is in neither ISSUES.md nor done/000-issues-archive.md." );
        }
    }
    my $sq = AAPP::Plan::sq_decide( $pf, $pid, $d->{group}, defined AAPP::Plan::made_for_issue($pf) ? 1 : 0, $ig );
    my $recorded;
    if ( $sq->{do} ) {
        my ( $s_rc, $s_why ) = AAPP::Plan::sq_run( $pf, $pid, $sq );
        if ( $s_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $s_why );
        }
        $recorded = AAPP::Doc::Head::commits_render( $sq->{new} );
        @{$d}{qw(sha commits)} = ( $sq->{new}, [ $sq->{new} ] );
    }
    my $landed = 0;
    if ( $ig->{do} && !$ig->{already} && $ig->{mode} ne 'hook' ) {
        my ( $l_rc, $l_why ) = AAPP::Plan::ig_land_ref($ig);
        if ( $l_rc != RETURN_OK ) {
            AAPP::Plan::sq_restore($sq) if $sq->{do};
            return ( RETURN_FAIL, $l_why );
        }
        $landed = 1;
    }
    # What the archive changes, kept until its commit lands; a failure puts it back.
    my @keep = ( ( map { 'current/' . File::Basename::basename($_) } glob("$plans/current/*.md") ), AAPP::Paths::ledger_rel('archive_ledger'), AAPP::Issue::ledger_commit_paths(),
        $AAPP::Plan::QUEUE_FILE );
    my %snap = map { $_ => AAPP::Plan::snapshot("$plans/$_") } grep { -f "$plans/$_" } @keep;
    my $undo = sub {
        my ($why) = @_;
        my ( $unstaged, $u_why ) = AAPP::CommitEngine::plans_unstage( [] );
        AAPP::Logger::print_msg( RETURN_WARN, "Could not unstage the plans worktree: $u_why", 1 ) if $unstaged != RETURN_OK;
        AAPP::Plan::undo_new($done);
        AAPP::Plan::rollback_files( $plans, \%snap );
        AAPP::Plan::sq_restore($sq)       if $sq->{do};
        AAPP::Plan::ig_rollback_ref($ig) if $landed;
        return ( RETURN_FAIL, $why );
    };
    # on-done: after the landing, before every archive write; the handler may do any of the work itself,
    # and the tracked files it changes in the plans worktree join the done commit.
    my ( undef, $dirty_before ) = AAPP::Git::Index::status( { dir => $plans, untracked => 0 } );
    my $ig_word = $ig->{do} ? $ig->{mode} : defined $d->{wt} ? 'manual' : 'direct';
    my $on_data = AAPP::Plan::pre_done_data(
        plan_id     => $pid,
        plan_file   => $pf,
        type        => ( $d->{group} ? 'group' : 'plan' ),
        commit_hash => $d->{sha},
        commits     => $d->{commits},
        worktree    => $d->{wt} // '',
        files       => $files,
        dir         => ( defined $d->{wt} && -d $d->{wt} ? $d->{wt} : undef ),
        integrate   => $ig_word,
    );
    if ( AAPP::Plan::hook( 'on-done', $on_data ) != RETURN_OK ) {
        return $undo->("on-done action delegate failed for '$pid'; the plan and ledgers are restored.");
    }
    my ( undef, $dirty_after ) = AAPP::Git::Index::status( { dir => $plans, untracked => 0 } );
    my %was_dirty = map { $_->{path} => 1 } @{ $dirty_before // [] };
    my @handler_paths = grep { !$was_dirty{$_} } map { $_->{path} } @{ $dirty_after // [] };
    my $empty = AAPP::Runner::Plan::Start::protocol_type($pf);
    my ( $m_rc, $m_why ) = AAPP::Plan::plan_move( $pf, $done );
    if ( $m_rc != RETURN_OK ) {
        return $undo->($m_why);
    }
    my ( $e_rc, $e_why ) = AAPP::Plan::plan_edit(
        $done,
        sub {
            my ($doc) = @_;
            $doc->set_header( 'Status', '✅ Done' );
            $doc->set_header( 'Commits', $recorded ) if defined $recorded;
            $doc->protocol_empty() if $empty;
            return 1;
        }
    );
    AAPP::Logger::print_msg( RETURN_WARN, $e_why, 1 ) if $e_rc != RETURN_OK;
    my $br = $d->{wt_br} // AAPP::Paths::current_branch() // '';
    my ( $arc, @amend_rels ) = AAPP::Plan::close_requests( $done, $pid, 'done', $sq->{do} ? $sq->{new} : '', $br );
    if ( $arc != RETURN_OK ) {
        return $undo->( $amend_rels[0] );
    }
    if ( $d->{kind}{requests} ) {
        my $keep = sub { my ($rel) = @_; $snap{$rel} //= AAPP::Plan::snapshot("$plans/$rel") if -f "$plans/$rel"; return 1; };
        my ( $rrc, @rels ) = $d->{kind}{requests}->( $done, $keep );
        if ( $rrc != RETURN_OK ) {
            return $undo->( $rels[0] );
        }
        push @amend_rels, grep { $_ ne "done/$bname" } @rels;
    }
    AAPP::Cache::forget($done);
    my $ddoc         = AAPP::Doc::Head->plan_doc($done);
    my $own_ledger   = AAPP::Amend::ledger_file($ddoc);
    my @own_requests = defined $own_ledger ? grep { $_->{requester} eq $pid && ( $_->{path} ne '' || $_->{heading} ne '' ) } AAPP::Amend::requests( AAPP::Doc::Head->plan_doc($own_ledger) ) : ();
    my ( $l_rc, $l_why ) = AAPP::Plan::change_log_add( $done, 'Plan implementation completed and archived to done/.' );
    AAPP::Logger::print_msg( RETURN_WARN, $l_why, 1 ) if $l_rc != RETURN_OK;
    my $ledger = AAPP::Paths::archive_ledger($plans);
    my $title  = AAPP::Plan::title_of($done);
    if ( -f $ledger ) {
        my $summary = $title ne '' ? $title : 'None';
        $summary .= " ($d->{badge})" if $d->{badge} ne '';
        require AAPP::Ledger::Archive;
        my $plan = { date => AAPP::Plan::today(), plan_id => $pid, file => $bname, target_issue => AAPP::Plan::target_cell($done), commit => $d->{sha}, summary => $summary };
        my ( $a_rc, $a_why ) = eval { AAPP::Ledger::Archive::plan_add( $ledger, $plan ) };
        if ( !defined $a_rc || $a_rc != RETURN_OK ) {
            return $undo->( "Could not add $pid to $ledger: " . ( $a_why // $@ ) =~ s/\n\z//r );
        }
    }
    my $summary = "[$pid]($bname) - $title";
    my ( @closed, @notes, @unblocked, @skipped );
    my $payload;
    if ( $where eq 'active' ) {
        $payload = AAPP::Issue::issue_payload($close);
        my ( $a_rc, $a_why ) = AAPP::Issue::ledger_archive_row( $close, $d->{sha}, $summary );
        if ( $a_rc != RETURN_OK ) {
            return $undo->($a_why);
        }
        push @unblocked, AAPP::Issue::unblock_plans( $close, $d->{sha} );
    }
    my $parent = $ddoc->base_branch() // '';
    foreach my $an ( map { s/^#//r } $ddoc->also_closes() ) {
        if ( !defined AAPP::Issue::issue_row($an) ) {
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
        my ( $a_rc, $a_why ) = AAPP::Issue::ledger_archive_row( $an, $d->{sha}, $summary );
        if ( $a_rc != RETURN_OK ) {
            return $undo->($a_why);
        }
        push @unblocked, AAPP::Issue::unblock_plans( $an, $d->{sha} );
        push @closed, [ $an, $ap ];
    }
    my $relinked = AAPP::Plan::ledger_relink( "current/$bname", "done/$bname" );
    if ( !defined $relinked ) {
        return $undo->("Could not write the issue links to done/$bname.");
    }
    my @paths = ( "current/$bname", "done/$bname" );
    push @paths, @amend_rels, @handler_paths;
    push @paths, AAPP::Paths::ledger_rel('archive_ledger') if -f $ledger;
    if ( $where eq 'active' || @closed ) {
        push @paths, AAPP::Issue::ledger_commit_paths(), @unblocked;
    } elsif ($relinked) {
        push @paths, AAPP::Issue::ledger_commit_paths( 'issues', 'roadmap' );
    }
    push @paths, $AAPP::Plan::QUEUE_FILE if AAPP::Plan::queue_prune($pid);
    my $group_change;
    if ( defined $own_ledger && $own_ledger ne $done ) {
        $group_change = AAPP::Implemented::implemented_sync( $own_ledger, 'done' );
        push @paths, 'current/' . File::Basename::basename($own_ledger) if defined $group_change;
    }
    my %seen;
    @paths = grep { !$seen{$_}++ } @paths;
    my $noun = $d->{kind}{noun} // 'plan';
    my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( "$noun(done): archive $pid to done/", @paths );
    if ( $c_rc != RETURN_OK ) {
        return $undo->("The archive commit failed; the plan and ledgers are restored. Run 'aapp $noun done $pid' again.\n   $c_why");
    }
    AAPP::Plan::clear_buffers( $pid, $bname );
    my $scratch = AAPP::Paths::scratch_path($pid);
    unlink($scratch) if defined $scratch && -f $scratch;
    AAPP::Paths::remove_plan_rfcs($pid);
    my @lines = ( "Plan '$pid' archived to done/$bname.", "   Commit SHA   : $d->{sha}", "   Ledger       : $ledger" );
    if ( defined $group_change ) {
        AAPP::Implemented::dispatch($group_change);
        push @lines, "   Group        : $group_change->{plan_id} is now $group_change->{status}.";
    }
    if ( $where eq 'active' ) {
        AAPP::Issue::issue_notify_close( $close, $d->{sha}, $summary, $pid, $payload );
        push @lines, "   Issue closed : #$close -> done/000-issues-archive.md";
    }
    foreach my $c (@closed) {
        AAPP::Issue::issue_notify_close( $c->[0], $d->{sha}, $summary, $pid, $c->[1] );
        push @lines, "   Also closes : #$c->[0] -> done/000-issues-archive.md";
    }
    push @lines, @notes;
    AAPP::Plan::hook( 'post-done', AAPP::Plan::hook_data( command => '"plan"', event => '"done"', plan_id => AAPP::JSON::json_str($pid),
        plan_file => AAPP::JSON::json_str("done/$bname"), commit_hash => AAPP::JSON::json_str( $d->{sha} ), commits => AAPP::Plan::hook_list( @{ $d->{commits} } ),
        worktree => AAPP::JSON::json_str( $d->{wt_rel} // 'none' ) ) );
    my $event = sub {
        AAPP::Logger::log_event( 'done', 'done', {
            id               => $pid,
            type             => $d->{group} ? 'group' : 'plan',
            integrate        => $ig_word,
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
    AAPP::Plan::freed_notice( AAPP::Doc::Targets::paths( $ddoc, 'targets' ), map { $_->{path} } grep { $_->{path} ne '' } @own_requests );
    if ( $ig->{do} ) {
        my ( $ran, $r_why ) = AAPP::Plan::ig_run( $done, $pid, $ig );
        $event->();
        if ( $ran == RETURN_OK ) {
            AAPP::Issue::issue_bring_fix_to_groups( $close, $d->{sha} ) if $where eq 'active';
            unblock_landed();
        }
        my ( $cm_rc, $cm_why ) = $ran == RETURN_OK ? codemap_outcome($ig) : ( RETURN_FAIL, $r_why );
        if ( $cm_rc != RETURN_OK ) {
            # The archive stands: its lines print as a step, the landing's refusal is the message.
            AAPP::Logger::print_msg( RETURN_OK, join( "\n", @lines ), 1 );
            return ( RETURN_FAIL, $cm_why );
        }
        return ( RETURN_OK, join( "\n", @lines ) );
    }
    $event->();
    if ( defined $d->{wt} ) {
        push @lines, "   Worktree     : $d->{wt_rel} ($d->{wt_br}) is kept. Integrate with: aapp plan done $pid squash | ff | hook", '   Or by hand, after integrating the branch:',
            "      git worktree remove $d->{wt_rel}   # also deletes ignored files there (local env files, build output)",
            "      git branch -D $d->{wt_br}   # after a squash merge, where -d refuses";
    }
    return ( RETURN_OK, join( "\n", @lines ) );
}

# Usage     : my ( $rc, $message ) = standalone($done_file, $ig)
# Purpose   : 'aapp plan done <id>' on an archived plan (archived only, a refused handler or a refused
#             cleanup): the checks, the squash with the records corrected, the integration.
# Returns   : (RETURN_OK, message), or (RETURN_FAIL, message).
sub standalone
{
    my ( $pf, $ig ) = @_;
    my $pid  = AAPP::Plan::id_of($pf);
    my $type = ( AAPP::Doc::Head->plan_doc($pf)->type() // '' ) eq 'group' ? 'group' : 'plan';
    $ig->{req} = 1;
    my ( $i_rc, $i_why ) = AAPP::Plan::ig_decide( $pf, $ig );
    if ( $i_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $i_why );
    }
    if ( $ig->{no} ) {
        return ( RETURN_OK, "$pid stays archived; nothing landed." );
    }
    # Before the preflight, which may rebase: afterwards no branch holds a refused commit to adopt.
    my ( $n_rc, $n_why ) = record_gate( { pf => $pf, pid => $pid, ig => $ig } );
    if ( $n_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $n_why );
    }
    my ( $f_rc, $f_why ) = AAPP::Plan::ig_preflight( $pf, $pid, $ig );
    if ( $f_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $f_why );
    }
    $ig->{tip} = AAPP::Plan::full_sha("refs/heads/$ig->{plan_br}");
    ( $n_rc, $n_why ) = record_gate( { pf => $pf, pid => $pid, ig => $ig } );
    if ( $n_rc != RETURN_OK ) {
        return AAPP::Plan::ig_release( $ig, RETURN_FAIL, $n_why );
    }
    if ( $ig->{auto_rebased} ) {
        my ( undef, $tip )   = AAPP::Git::Refs::short( $ig->{plan_br}, { len => 7 } );
        my ( undef, $files ) = defined $ig->{target_br} ? AAPP::Git::Index::diff_paths( $ig->{target_br}, $ig->{plan_br} ) : ( RETURN_OK, [] );
        my $data = AAPP::Plan::pre_done_data(
            plan_id     => $pid,
            plan_file   => $pf,
            type        => $type,
            commit_hash => $tip // '',
            commits     => [],
            worktree    => $ig->{wt} // '',
            files       => $files,
        );
        if ( AAPP::Plan::hook( 'pre-done', $data ) != RETURN_OK ) {
            return AAPP::Plan::ig_release( $ig, RETURN_FAIL, '[Integrate] pre-done hook vetoed integration after rebase.' );
        }
    }
    my $sq = AAPP::Plan::sq_decide( $pf, $pid, $type eq 'group' ? 1 : 0, 0, $ig );
    if ( $sq->{do} ) {
        my ( $s_rc, $s_why ) = AAPP::Plan::sq_run( $pf, $pid, $sq );
        if ( $s_rc != RETURN_OK ) {
            return AAPP::Plan::ig_release( $ig, RETURN_FAIL, $s_why );
        }
    }
    my ( $r_rc, $r_why ) = AAPP::Plan::ig_run( $pf, $pid, $ig );
    if ( $r_rc != RETURN_OK ) {
        AAPP::Plan::sq_restore($sq) if $sq->{do};
        return AAPP::Plan::ig_release( $ig, RETURN_FAIL, $r_why );
    }
    if ( $sq->{do} ) {
        my ( $c_rc, $c_why ) = AAPP::Plan::sq_correct_records( $pf, $pid, $sq );
        if ( $c_rc != RETURN_OK ) {
            return AAPP::Plan::ig_release( $ig, RETURN_FAIL, $c_why );
        }
    }
    unblock_landed();
    AAPP::Logger::log_event( 'done', 'done', { id => $pid, type => $type, integrate => $ig->{mode},
        recorded_sha => $sq->{do} ? $sq->{new} : '', parent_branch => $ig->{target_br},
        worktree_removed => ( defined $ig->{wt} && $ig->{wt} ne '' && !-d $ig->{wt} ) ? '1' : '0' } );
    my ( $cm_rc, $cm_why ) = codemap_outcome($ig);
    return AAPP::Plan::ig_release( $ig, $cm_rc == RETURN_OK ? ( RETURN_OK, "Plan '$pid' integrated ($ig->{mode})." ) : ( RETURN_FAIL, $cm_why ) );
}

# Usage     : unblock_landed()
# Purpose   : The plans waiting for a fix that has landed resume; a failure is a step's warning.
# Returns   : RETURN_OK.
sub unblock_landed
{
    my ( $rc, $why ) = AAPP::Issue::issue_unblock_landed(1);
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "Could not check the plans waiting for a fix; 'aapp status' does it.\n   $why", 1 );
    }
    return RETURN_OK;
}

# Usage     : my ( $rc, $message ) = codemap_outcome($ig)
# Purpose   : An integrated group whose CODEMAP sections did not apply ends in their refusal.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub codemap_outcome
{
    my ($ig) = @_;
    if ( $ig->{codemap_failed} ) {
        return ( RETURN_FAIL, $ig->{codemap_why} );
    }
    return ( RETURN_OK, '' );
}

1;
