package AAPP::Pause;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Spec     ();
use POSIX          ();
use AAPP::CommitEngine ();
use AAPP::Config       ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_PAUSE_REASON);
use AAPP::Health ();
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Plan   ();
use AAPP::Rebase ();
use AAPP::Runner::Init ();

# The pause snapshot, in the repository's common git dir, and the team-wide marker in .plans.
our $SNAPSHOT_NAME = 'aapp_paused';
our $MARKER_NAME   = 'PAUSED.md';

# The name the snapshot gives the primary checkout.
our $PRIMARY_NAME = 'develop';

# Operations in progress that refuse a pause: [git path, is a folder, name].
our @IN_FLIGHT = (
    [ 'MERGE_HEAD',       0, 'merge in progress' ],
    [ 'rebase-merge',     1, 'rebase in progress' ],
    [ 'rebase-apply',     1, 'rebase-apply in progress' ],
    [ 'CHERRY_PICK_HEAD', 0, 'cherry-pick in progress' ],
    [ 'REVERT_HEAD',      0, 'revert in progress' ],
);

# The command that finishes a resume after a conflict.
our $AGAIN = 'aapp pause resume';

# The command that shows the pause.
our $STATUS = 'aapp pause status';

# Usage     : my $code = AAPP::Pause::pause(@args)
# Purpose   : 'aapp pause [shared] [<reason>…]': refuses during a merge, rebase, cherry-pick or revert;
#             sets each worktree's uncommitted work aside (AAPP::Rebase, id pause-<branch>), putting back
#             what it set aside when one fails; with shared, commits .plans/PAUSED.md; writes the snapshot.
#             Already paused, it says since when and why, and changes nothing.
# Returns   : RETURN_OK; RETURN_FAIL when refused.
sub pause
{
    my (@args) = @_;
    my ( $shared, @words ) = (0);
    foreach my $arg (@args) {
        if ( $arg eq 'help' || $arg eq '-h' || $arg eq '--help' ) {
            help();
            return RETURN_OK;
        }
        $arg eq 'shared' ? ( $shared = 1 ) : push( @words, $arg );
    }
    my $reason = @words ? join( ' ', @words ) : DEFAULT_PAUSE_REASON;
    my $p      = _paths();
    if ( is_paused($p) ) {
        my ( $since, $why ) = paused_since($p);
        print "ℹ️  Already paused since $since: $why. Details: $STATUS\n";
        return RETURN_OK;
    }
    my @trees = worktrees($p);
    foreach my $wt (@trees) {
        my $op = in_flight($wt) // next;
        print STDERR "❌ [Pause Refusal] Cannot pause while a $op in worktree '$wt'.\n   Please complete or abort the operation before pausing.\n";
        return RETURN_FAIL;
    }
    my ( @state, @stashes );
    foreach my $wt (@trees) {
        my $branch = _git1( $wt, 'branch', '--show-current' ) || 'detached';
        push @state, {
            name     => _name( $p, $wt ),
            path     => $wt,
            head     => _git1( $wt, 'rev-parse', 'HEAD' ),
            staged   => [ _lines( $wt, 'diff', '--name-only', '--cached' ) ],
            unstaged => [ _lines( $wt, 'diff', '--name-only' ) ],
        };
        my $id = 'pause-' . ( $branch eq 'detached' ? 'detached-' . File::Basename::basename($wt) : $branch );
        my ( $rc, $sha ) = AAPP::Rebase::set_aside( $wt, $id );
        if ( $rc != RETURN_OK ) {
            print STDERR "❌ [Pause Refusal] Failed to set the work in worktree '$wt' aside.\n";
            _roll_back( \@stashes );
            return RETURN_FAIL;
        }
        push @stashes, { worktree => $wt, branch => $branch, sha => $sha, tag => $id } if defined $sha;
    }
    my $now  = POSIX::strftime( '%Y-%m-%dT%H:%M:%SZ', gmtime() );
    my $user = AAPP::Config::get('user.name') // getpwuid($<) // 'developer';
    # The marker is committed before the snapshot exists: the commit gate refuses while paused.
    if ( $shared && defined $p->{plans} ) {
        AAPP::Runner::Init::write_file( "$p->{plans}/$MARKER_NAME",
            "# 🛑 PROJECT PAUSED (Circuit Breaker Active)\n* **Status:** PAUSED\n* **Timestamp:** $now\n* **Initiator:** $user\n* **Reason:** $reason\n\n"
                . "All codebase modifications and commits are frozen across all worktrees.\nTo resume normal operations, run:\n```bash\n$AGAIN\n```\n" )
            or return _undo( \@stashes );
        if ( AAPP::CommitEngine::plans_commit( "chore(pause): project paused - $reason", $MARKER_NAME ) != RETURN_OK ) {
            print STDERR "⚠️  [Pause] Could not commit .plans/$MARKER_NAME; the team does not see the pause until it is committed.\n";
        }
    }
    my $doc = AAPP::JSON::json_obj(
        paused    => 'true',
        timestamp => AAPP::JSON::json_str($now),
        reason    => AAPP::JSON::json_str($reason),
        user      => AAPP::JSON::json_str($user),
        shared    => AAPP::JSON::json_bool($shared),
        snapshot  => AAPP::JSON::json_obj(
            worktrees => AAPP::JSON::json_obj( map {
                    $_->{name} => AAPP::JSON::json_obj(
                        path           => AAPP::JSON::json_str( $_->{path} ),
                        head_sha       => AAPP::JSON::json_str( $_->{head} ),
                        staged_files   => AAPP::JSON::json_strlist( @{ $_->{staged} } ),
                        unstaged_files => AAPP::JSON::json_strlist( @{ $_->{unstaged} } ),
                    )
            } @state ),
            stashes => AAPP::JSON::json_list( map { my $s = $_; AAPP::JSON::json_obj( map { $_ => AAPP::JSON::json_str( $s->{$_} ) } qw(worktree branch sha tag) ) } @stashes ),
        ),
    );
    AAPP::Runner::Init::write_file( $p->{snapshot}, AAPP::JSON::pretty($doc) ) or return _undo( \@stashes );
    print "🛑 [Project Circuit Breaker] Project is now PAUSED.\n   Reason  : $reason\n",
        '   Scope   : ' . ( $shared ? 'Team-Wide (shared via .plans/PAUSED.md)' : "Repo-Wide ($p->{snapshot})" ) . "\n",
        '   Stashes : ' . scalar(@stashes) . " worktree(s) quarantined into SHA-addressed stashes\n",
        ( map { '     • ' . File::Basename::basename( $_->{worktree} ) . ": $_->{tag} (" . substr( $_->{sha}, 0, 8 ) . ")\n" } @stashes ),
        "   All codebase modifications and commits are strictly refused.\n   To resume: $AGAIN\n";
    AAPP::Logger::log_event( 'pause', 'pause', {
        stashes           => [ map { $_->{sha} } @stashes ],
        quarantined_files => [ map { @{ $_->{staged} }, @{ $_->{unstaged} } } @state ],
        status            => 'paused',
    } );
    _observe( 'post-pause', event => AAPP::JSON::json_str('pause'), reason => AAPP::JSON::json_str($reason), shared => AAPP::JSON::json_bool($shared) );
    return RETURN_OK;
}

# Usage     : my $code = AAPP::Pause::resume()
# Purpose   : 'aapp pause resume': names each worktree whose HEAD moved while paused, puts each
#             entry set aside back (a conflict keeps markers, entry and pause; running it again finishes),
#             lists the files that were staged, checks planning health, and lifts the pause: the snapshot
#             goes, and a .plans/PAUSED.md removal is committed.
# Returns   : RETURN_OK; RETURN_FAIL for an unreadable snapshot or a put-back that conflicts.
sub resume
{
    my $p = _paths();
    if ( !is_paused($p) ) {
        print "ℹ️  Project is already active (not paused).\n";
        return RETURN_OK;
    }
    print "🔄 [Project Circuit Breaker] Initiating resumption sequence...\n";
    my $doc = {};
    if ( -f $p->{snapshot} ) {
        my ( $rc, $d, $why ) = AAPP::JSON::decode_file( $p->{snapshot} );
        if ( $rc != 1 || ref($d) ne 'HASH' ) {
            print STDERR "❌ [Resume] Cannot read the pause snapshot $p->{snapshot}: " . ( $why // 'not a JSON object' )
                . ". Nothing was restored; fix or remove the file, then run $AGAIN again.\n";
            return RETURN_FAIL;
        }
        $doc = $d;
    }
    my $snap    = ref( $doc->{snapshot} ) eq 'HASH' ? $doc->{snapshot} : {};
    my $trees   = ref( $snap->{worktrees} ) eq 'HASH' ? $snap->{worktrees} : {};
    my @stashes = ref( $snap->{stashes} ) eq 'ARRAY' ? @{ $snap->{stashes} } : ();
    my $drift   = 0;
    foreach my $name ( AAPP::JSON::key_order($trees) ) {
        my $w    = $trees->{$name};
        my $want = $w->{head_sha} // '';
        next if !-d ( $w->{path} // '' ) || $want eq '';
        my $now = _git1( $w->{path}, 'rev-parse', 'HEAD' );
        next if $now eq '' || $now eq $want;
        print "⚠️  [Forensic Drift Notice] Worktree '$name' moved while project was paused:\n     Expected : " . substr( $want, 0, 8 ) . "\n     Current  : " . substr( $now, 0, 8 ) . "\n";
        $drift = 1;
    }
    my @restored;
    foreach my $s (@stashes) {
        my $wt = $s->{worktree} // '';
        next if !-d $wt;
        print '   Restoring quarantined stash for ' . File::Basename::basename($wt) . ' (' . substr( $s->{sha} // '', 0, 8 ) . ")...\n";
        if ( AAPP::Rebase::put_back( $wt, $s->{tag} // '', $AGAIN ) != RETURN_OK ) {
            print STDERR "\n❌ [Resume Refusal] The work set aside for worktree '$wt' could not be put back.\n",
                "   Stash commit : " . ( $s->{sha} // '' ) . ' (' . ( $s->{tag} // '' ) . ")\n",
                "   The stash entry has been PRESERVED in git stash list (No-Loss Guarantee).\n",
                "   The project REMAINS PAUSED to protect repository integrity.\n",
                "   Please resolve conflicts manually in '$wt', then re-run '$AGAIN'.\n";
            return RETURN_FAIL;
        }
        push @restored, $s->{sha} // '';
    }
    foreach my $name ( AAPP::JSON::key_order($trees) ) {
        my @staged = ref( $trees->{$name}{staged_files} ) eq 'ARRAY' ? @{ $trees->{$name}{staged_files} } : ();
        next if !@staged;
        print "   ℹ️  Note: The following files were staged in '$name' prior to pause:\n", ( map {"     • $_\n"} @staged ), "     (Restored as unstaged for review)\n";
    }
    print "   Verifying planning health integrity...\n";
    print "⚠️  [Resume Warning] Planning health check reported integrity warnings.\n" if _quiet_health( $p->{root} ) > 0;
    unlink( $p->{snapshot} ) if -f $p->{snapshot};
    if ( defined $p->{plans} && -f "$p->{plans}/$MARKER_NAME" ) {
        unlink("$p->{plans}/$MARKER_NAME");
        if ( AAPP::CommitEngine::plans_commit( 'chore(resume): project resumed', $MARKER_NAME ) != RETURN_OK ) {
            print STDERR "⚠️  [Resume] Could not commit the removal of .plans/$MARKER_NAME; commit it by hand.\n";
        }
    }
    print "\n✨ [Project Resumed] Emergency brake disengaged. Full velocity restored.\n";
    print '   Restored : ' . scalar(@restored) . " worktree stash(es)\n" if @restored;
    print "   Drift    : 0 foreign changes detected while paused\n" if !$drift;
    print "   Status   : Active\n";
    AAPP::Logger::log_event( 'resume', 'resume', { restored_stashes => \@restored, drift_detected => $drift, status => 'resumed' } );
    _observe( 'post-resume', event => AAPP::JSON::json_str('resume'), restored_count => AAPP::JSON::json_num( scalar @restored ), drift_found => AAPP::JSON::json_num($drift) );
    return RETURN_OK;
}

# Usage     : my $code = AAPP::Pause::status()
# Purpose   : 'aapp pause status': the pause (inspect) when paused, else that the project is active.
# Returns   : RETURN_OK
sub status
{
    my $p = _paths();
    return inspect($p) if is_paused($p);
    print "ℹ️  Project is active (not paused).\n";
    return RETURN_OK;
}

# Usage     : my ($since, $reason) = paused_since($p)
# Purpose   : When and why the project was paused: from the snapshot, else from .plans/PAUSED.md.
# Returns   : The time and the reason ('unknown' and 'unspecified' when not recorded).
sub paused_since
{
    my ($p) = @_;
    my ( $since, $why );
    if ( -f $p->{snapshot} ) {
        my ( $rc, $d ) = AAPP::JSON::decode_file( $p->{snapshot} );
        ( $since, $why ) = @{$d}{qw(timestamp reason)} if $rc == 1 && ref($d) eq 'HASH';
    } elsif ( defined $p->{plans} && open( my $fh, '<:encoding(UTF-8)', "$p->{plans}/$MARKER_NAME" ) ) {
        while ( my $line = <$fh> ) {
            $since = $1 if $line =~ /^\* \*\*Timestamp:\*\*\s*(.*?)\s*$/;
            $why   = $1 if $line =~ /^\* \*\*Reason:\*\*\s*(.*?)\s*$/;
        }
        close($fh);
    }
    return ( $since // 'unknown', $why // 'unspecified' );
}

# Usage     : inspect($p)
# Purpose   : Prints the pause: reason, time and user, the entries set aside and each worktree's HEAD
#             and staged/unstaged counts; or the team-wide marker.
# Returns   : RETURN_OK
sub inspect
{
    my ($p) = @_;
    print "🛑 Project Status: PAUSED\n--------------------------------------------------\n";
    if ( -f $p->{snapshot} ) {
        my ( $rc, $d, $why ) = AAPP::JSON::decode_file( $p->{snapshot} );
        if ( $rc != 1 || ref($d) ne 'HASH' ) {
            print '   (Failed to parse snapshot: ' . ( $why // 'not a JSON object' ) . ")\n";
        } else {
            my $snap    = ref( $d->{snapshot} ) eq 'HASH' ? $d->{snapshot} : {};
            my @stashes = ref( $snap->{stashes} ) eq 'ARRAY' ? @{ $snap->{stashes} } : ();
            print '   Reason  : ' . ( $d->{reason} // 'unspecified' ) . "\n", '   Paused  : ' . ( $d->{timestamp} // 'unknown' ) . ' by ' . ( $d->{user} // 'unknown' ) . "\n",
                '   Stashes : ' . scalar(@stashes) . " worktree(s) quarantined\n";
            printf( "     • %s: %s (%s)\n", $_->{worktree} // '', $_->{tag} // '', substr( $_->{sha} // '', 0, 8 ) ) foreach @stashes;
            my $trees = ref( $snap->{worktrees} ) eq 'HASH' ? $snap->{worktrees} : {};
            my @names = AAPP::JSON::key_order($trees);
            print "   Worktrees Monitored:\n" if @names;
            foreach my $name (@names) {
                my $w = $trees->{$name};
                my @details;
                foreach my $kind (qw(staged unstaged)) {
                    my $list = $w->{"${kind}_files"};
                    push @details, scalar(@$list) . " $kind" if ref($list) eq 'ARRAY' && @$list;
                }
                printf( "     • %s @ %s%s\n", $name, substr( $w->{head_sha} // '', 0, 8 ), @details ? ' (' . join( ', ', @details ) . ')' : '' );
            }
        }
    } elsif ( defined $p->{plans} && -f "$p->{plans}/$MARKER_NAME" ) {
        print "   Scope   : Team-Wide (Shared in .plans/PAUSED.md)\n";
        open( my $fh, '<:encoding(UTF-8)', "$p->{plans}/$MARKER_NAME" ) or return RETURN_OK;
        print "   $_" while <$fh>;
        close($fh);
    }
    print "\nTo resume project velocity: $AGAIN\n";
    return RETURN_OK;
}

# Usage     : if ( is_paused($p) ) { ... }
# Purpose   : Whether the snapshot or the team-wide marker exists.
# Returns   : 1 or 0.
sub is_paused
{
    my ($p) = @_;
    return ( -f $p->{snapshot} || ( defined $p->{plans} && -f "$p->{plans}/$MARKER_NAME" ) ) ? 1 : 0;
}

# Usage     : my @dirs = worktrees($p)
# Purpose   : Every worktree of the repository that is on disk, sorted; the checkout alone when git
#             lists none.
# Returns   : List of paths.
sub worktrees
{
    my ($p) = @_;
    my ( undef, $out ) = AAPP::Paths::git_capture( 'worktree', 'list', '--porcelain' );
    my %seen;
    my @dirs = grep { -d $_ && !$seen{$_}++ } map { /^worktree\s+(.*)$/ ? $1 : () } split( /\n/, $out // '' );
    return @dirs ? sort(@dirs) : ( $p->{root} );
}

# Usage     : my $op = in_flight($worktree)
# Purpose   : The git operation stopped in a worktree, if any.
# Returns   : Its name ('merge in progress', ...), or undef.
sub in_flight
{
    my ($wt) = @_;
    foreach my $op (@IN_FLIGHT) {
        my $path = _git1( $wt, 'rev-parse', '--git-path', $op->[0] );
        next if $path eq '';
        $path = "$wt/$path" if $path !~ m{^/};
        return $op->[2] if $op->[1] ? -d $path : -f $path;
    }
    return;
}

# Usage     : help()
# Purpose   : Prints the usage of 'aapp pause'.
# Returns   : 1
sub help
{
    print "Usage: aapp pause [shared] [reason] | aapp pause status | aapp pause resume\n\n",
        "Engage the Project Emergency Brake & Multi-Worktree State Preserver.\n",
        "Quarantines uncommitted code per-worktree into SHA-addressed stashes\nand locks all codebase modifications.\n\n",
        "Arguments:\n  shared      Commit pause marker to .plans/PAUSED.md for remote team freeze\n  [reason]    Explanation for pausing operations\n",
        "  status      Show whether the project is paused, and the pause\n  resume      Lift the pause and put the work set aside back\n\n",
        "Examples:\n  aapp pause \"switching to project-2\"\n  aapp pause shared \"DB schema migration in progress\"\n  $STATUS\n  $AGAIN\n";
    return 1;
}

# Usage     : my $p = _paths()
# Purpose   : The checkout, the primary checkout, the plans folder and the snapshot path.
# Returns   : { root, primary, plans (or undef), snapshot }
sub _paths
{
    my $r = AAPP::Paths::resolve();
    return {
        root     => $r->{root},
        primary  => $r->{primary_root},
        plans    => $r->{plans_dir},
        snapshot => ( $r->{common_dir} // "$r->{root}/.git" ) . "/$SNAPSHOT_NAME",
    };
}

# Usage     : my $name = _name($p, $worktree)
# Purpose   : A worktree's name in the snapshot: 'develop' for the checkout or the primary one, else its
#             folder name.
# Returns   : The name.
sub _name
{
    my ( $p, $wt ) = @_;
    return ( $wt eq ( $p->{root} // '' ) || $wt eq ( $p->{primary} // '' ) ) ? $PRIMARY_NAME : File::Basename::basename($wt);
}

# Usage     : _roll_back(\@stashes)
# Purpose   : Puts back what a failing pause already set aside.
# Returns   : 1
sub _roll_back
{
    my ($stashes) = @_;
    print STDERR "⚠️  [Pause Rollback] Putting back the work already set aside...\n" if @$stashes;
    foreach my $s (@$stashes) {
        print STDERR "   Putting back $s->{sha} in '$s->{worktree}'...\n";
        AAPP::Rebase::put_back( $s->{worktree}, $s->{tag}, $AGAIN );
    }
    return 1;
}

# Usage     : return _undo(\@stashes)
# Purpose   : A pause that failed after setting work aside: puts it back.
# Returns   : RETURN_FAIL
sub _undo
{
    my ($stashes) = @_;
    _roll_back($stashes);
    return RETURN_FAIL;
}

# Usage     : my $n = _quiet_health($root)
# Purpose   : Runs the planning health checks without their output.
# Returns   : The number of violations.
sub _quiet_health
{
    my ($root) = @_;
    open( my $out, '>&', \*STDOUT ) or return 0;
    open( my $err, '>&', \*STDERR ) or return 0;
    open( STDOUT, '>', File::Spec->devnull() );
    open( STDERR, '>', File::Spec->devnull() );
    my $n = eval { AAPP::Health::check_planning_health($root) } // 1;
    open( STDOUT, '>&', $out );
    open( STDERR, '>&', $err );
    return $n;
}

# Usage     : _observe($event, %data)
# Purpose   : Dispatches a pause observer hook with its data (values already JSON); a failure warns.
# Returns   : 1
sub _observe
{
    my ( $event, %data ) = @_;
    my $json = AAPP::Plan::hook_data( command => AAPP::JSON::json_str('pause'), map { $_ => $data{$_} } grep { exists $data{$_} } qw(event reason shared restored_count drift_found) );
    AAPP::Logger::print_msg( 'WARN', "[Pause] A $event hook failed; the step stands." ) if AAPP::Plan::hook( $event, $json ) != RETURN_OK;
    return 1;
}

# Usage     : my $text = _git1($worktree, @args)
# Purpose   : The first line of a git command's output in a worktree.
# Returns   : The line, or '' when git fails.
sub _git1
{
    my ( $wt, @args ) = @_;
    my ( $ok, $out ) = AAPP::Paths::git_capture( '-C', $wt, @args );
    return $ok ? ( split( /\n/, $out // '' ) )[0] // '' : '';
}

# Usage     : my @lines = _lines($worktree, @args)
# Purpose   : A git command's output lines in a worktree.
# Returns   : The non-empty lines.
sub _lines
{
    my ( $wt, @args ) = @_;
    my ( undef, $out ) = AAPP::Paths::git_capture( '-C', $wt, @args );
    return grep { $_ ne '' } split( /\n/, $out // '' );
}

1;
