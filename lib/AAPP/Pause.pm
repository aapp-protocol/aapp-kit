package AAPP::Pause;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use POSIX          ();
use AAPP::CommitEngine ();
use AAPP::Config       ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL DEFAULT_PAUSE_REASON);
use AAPP::Health ();
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Plan   ();
use AAPP::Rebase ();
use AAPP::Runner::Init ();
use AAPP::Git::Refs     ();
use AAPP::Git::Index    ();
use AAPP::Git::Worktree ();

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

# Usage     : my ($rc, $data_or_message) = AAPP::Pause::hold($shared, $reason)
# Purpose   : Engages the brake: refuses during a merge, rebase, cherry-pick or revert; sets each
#             worktree's uncommitted work aside (AAPP::Rebase, id pause-<branch>), putting back what it set
#             aside when one fails; with $shared, commits .plans/PAUSED.md; writes the snapshot. Already
#             paused, it changes nothing. Prints nothing on success.
# Returns   : (RETURN_OK, { already_paused, reason, shared, paused_at, user, stashes }), or (RETURN_FAIL, $message).
sub hold
{
    my ( $shared, $reason ) = @_;
    $shared = $shared ? 1 : 0;
    $reason //= DEFAULT_PAUSE_REASON;
    my $p = _paths();
    if ( is_paused($p) ) {
        my ($state) = pause_state($p);
        return ( RETURN_OK, _hold_data( 1, @{$state}{qw(reason shared paused_at user)}, [] ) );
    }
    my @trees = worktrees($p);
    foreach my $wt (@trees) {
        my $op = in_flight($wt);
        if ( defined $op ) {
            return ( RETURN_FAIL, "Cannot pause while a $op in worktree '$wt'; complete or abort it first." );
        }
    }
    my ( @state, @stashes );
    foreach my $wt (@trees) {
        my $branch = AAPP::Paths::branch_of($wt) // '';
        $branch = 'detached' if $branch eq '' || $branch eq 'HEAD';
        push @state, {
            name     => _name( $p, $wt ),
            path     => $wt,
            head     => ( AAPP::Git::Refs::rev( 'HEAD', { dir => $wt } ) )[1],
            staged   => ( AAPP::Git::Index::staged_paths( { dir => $wt } ) )[1],
            unstaged => ( AAPP::Git::Index::changed_paths( { dir => $wt } ) )[1],
        };
        my $id = 'pause-' . ( $branch eq 'detached' ? 'detached-' . File::Basename::basename($wt) : $branch );
        my ( $rc, $sha ) = AAPP::Rebase::set_aside( $wt, $id );
        if ( $rc != RETURN_OK ) {
            _roll_back( \@stashes );
            return ( RETURN_FAIL, "$sha\n   Failed to set the work in worktree '$wt' aside; the work already set aside is back." );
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
            or return _undo( \@stashes, "Cannot write .plans/$MARKER_NAME; nothing is paused." );
        my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( "chore(pause): project paused - $reason", $MARKER_NAME );
        if ( $c_rc != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, $c_why, 1 );
            AAPP::Logger::print_msg( RETURN_WARN, "[Pause] Could not commit .plans/$MARKER_NAME; the team does not see the pause until it is committed.", 1 );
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
    AAPP::Runner::Init::write_file( $p->{snapshot}, AAPP::JSON::pretty($doc) ) or return _undo( \@stashes, "Cannot write the pause snapshot $p->{snapshot}; nothing is paused." );
    AAPP::Logger::log_event( 'pause', 'pause', {
        stashes           => [ map { $_->{sha} } @stashes ],
        quarantined_files => [ map { @{ $_->{staged} }, @{ $_->{unstaged} } } @state ],
        status            => 'paused',
    } );
    _observe( 'post-pause', event => AAPP::JSON::json_str('pause'), reason => AAPP::JSON::json_str($reason), shared => AAPP::JSON::json_bool($shared) );
    return ( RETURN_OK, _hold_data( 0, $reason, $shared, $now, $user, [ map { stash_data( $p, $_ ) } @stashes ] ) );
}

# Usage     : my ($rc, $data_or_message) = AAPP::Pause::resume()
# Purpose   : Lifts the brake: finds each worktree whose HEAD moved while paused, puts each entry set aside
#             back (a conflict keeps markers, entry and pause; running it again finishes), checks planning
#             health, and removes the snapshot; a .plans/PAUSED.md removal is committed. Not paused, it
#             changes nothing. Prints nothing on success.
# Returns   : (RETURN_OK, { resumed, drift, restored, staged, health_violations }), or (RETURN_FAIL, $message)
#             for an unreadable snapshot or a put-back that conflicts.
sub resume
{
    my $p = _paths();
    if ( !is_paused($p) ) {
        return ( RETURN_OK, _resume_data( 0, [], [], [], 0 ) );
    }
    my $doc = {};
    if ( -f $p->{snapshot} ) {
        my ( $rc, $d, $why ) = AAPP::JSON::decode_file( $p->{snapshot} );
        if ( $rc != 1 || ref($d) ne 'HASH' ) {
            return ( RETURN_FAIL, "Cannot read the pause snapshot $p->{snapshot}: " . ( $why // 'not a JSON object' )
                    . ". Nothing was restored; fix or remove the file, then run '$AGAIN' again." );
        }
        $doc = $d;
    }
    my $snap    = ref( $doc->{snapshot} ) eq 'HASH' ? $doc->{snapshot} : {};
    my $trees   = ref( $snap->{worktrees} ) eq 'HASH' ? $snap->{worktrees} : {};
    my @stashes = ref( $snap->{stashes} ) eq 'ARRAY' ? @{ $snap->{stashes} } : ();
    my @drift;
    foreach my $name ( AAPP::JSON::key_order($trees) ) {
        my $w    = $trees->{$name};
        my $want = $w->{head_sha} // '';
        next if !-d ( $w->{path} // '' ) || $want eq '';
        my ( undef, $now ) = AAPP::Git::Refs::rev( 'HEAD', { dir => $w->{path} } );
        next if $now eq '' || $now eq $want;
        push @drift, _ordered( worktree => $name, expected => $want, current => $now );
    }
    my @restored;
    foreach my $s (@stashes) {
        my $wt = $s->{worktree} // '';
        next if !-d $wt;
        my ( $b_rc, $b_why ) = AAPP::Rebase::put_back( $wt, $s->{tag} // '', $AGAIN );
        if ( $b_rc != RETURN_OK ) {
            return ( RETURN_FAIL, "$b_why\n   The work set aside for worktree '$wt' could not be put back (stash " . ( $s->{sha} // '' ) . ', ' . ( $s->{tag} // '' )
                    . "). The entry is kept and the project stays paused; resolve the conflicts in '$wt', then run '$AGAIN' again." );
        }
        push @restored, stash_data( $p, $s );
    }
    my @staged;
    foreach my $name ( AAPP::JSON::key_order($trees) ) {
        my @files = ref( $trees->{$name}{staged_files} ) eq 'ARRAY' ? @{ $trees->{$name}{staged_files} } : ();
        push @staged, _ordered( worktree => $name, files => \@files ) if @files;
    }
    my $violations = _quiet_health( $p->{root} );
    unlink( $p->{snapshot} ) if -f $p->{snapshot};
    if ( defined $p->{plans} && -f "$p->{plans}/$MARKER_NAME" ) {
        unlink("$p->{plans}/$MARKER_NAME");
        my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( 'chore(resume): project resumed', $MARKER_NAME );
        if ( $c_rc != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, $c_why, 1 );
            AAPP::Logger::print_msg( RETURN_WARN, "[Resume] Could not commit the removal of .plans/$MARKER_NAME; commit it by hand.", 1 );
        }
    }
    my $drift = @drift ? 1 : 0;
    AAPP::Logger::log_event( 'resume', 'resume', { restored_stashes => [ map { $_->{sha} } @restored ], drift_detected => $drift, status => 'resumed' } );
    _observe( 'post-resume', event => AAPP::JSON::json_str('resume'), restored_count => AAPP::JSON::json_num( scalar @restored ), drift_found => AAPP::JSON::json_num($drift) );
    return ( RETURN_OK, _resume_data( 1, \@drift, \@restored, \@staged, $violations ) );
}

# Usage     : my ($state, $problem) = AAPP::Pause::pause_state($p)
# Purpose   : The pause as it stands: from the snapshot, else from the team-wide marker .plans/PAUSED.md;
#             each worktree the snapshot monitors with its HEAD and staged/unstaged files.
# Returns   : ({ paused, shared, reason, paused_at, user, stashes, worktrees }, $problem): $problem names an
#             unreadable snapshot, else ''.
sub pause_state
{
    my ($p) = @_;
    $p //= _paths();
    my $marker = defined $p->{plans} ? "$p->{plans}/$MARKER_NAME" : '';
    my %found  = ( paused => 0, shared => ( $marker ne '' && -f $marker ) ? 1 : 0 );
    my ( @stashes, @trees, $problem );
    if ( -f $p->{snapshot} ) {
        $found{paused} = 1;
        my ( $rc, $d, $why ) = AAPP::JSON::decode_file( $p->{snapshot} );
        if ( $rc != 1 || ref($d) ne 'HASH' ) {
            $problem = "Cannot read the pause snapshot $p->{snapshot}: " . ( $why // 'not a JSON object' );
        } else {
            @found{qw(reason paused_at user)} = @{$d}{qw(reason timestamp user)};
            my $snap = ref( $d->{snapshot} ) eq 'HASH' ? $d->{snapshot} : {};
            @stashes = map { stash_data( $p, $_ ) } ref( $snap->{stashes} ) eq 'ARRAY' ? @{ $snap->{stashes} } : ();
            my $monitored = ref( $snap->{worktrees} ) eq 'HASH' ? $snap->{worktrees} : {};
            foreach my $name ( AAPP::JSON::key_order($monitored) ) {
                my $w = $monitored->{$name};
                push @trees, _ordered(
                    name     => $name,
                    head     => $w->{head_sha} // '',
                    staged   => ref( $w->{staged_files} ) eq 'ARRAY'   ? $w->{staged_files}   : [],
                    unstaged => ref( $w->{unstaged_files} ) eq 'ARRAY' ? $w->{unstaged_files} : [],
                );
            }
        }
    }
    if ( $found{shared} ) {
        $found{paused} = 1;
        if ( !defined $found{reason} && open( my $fh, '<:encoding(UTF-8)', $marker ) ) {
            while ( my $line = <$fh> ) {
                $found{paused_at} = $1 if $line =~ /^\* \*\*Timestamp:\*\*\s*(.*?)\s*$/;
                $found{reason}    = $1 if $line =~ /^\* \*\*Reason:\*\*\s*(.*?)\s*$/;
                $found{user}      = $1 if $line =~ /^\* \*\*Initiator:\*\*\s*(.*?)\s*$/;
            }
            close($fh);
        }
    }
    my $state = _ordered(
        paused    => $found{paused} ? $AAPP::JSON::true : $AAPP::JSON::false,
        shared    => $found{shared} ? $AAPP::JSON::true : $AAPP::JSON::false,
        reason    => $found{reason},
        paused_at => $found{paused_at},
        user      => $found{user},
        stashes   => \@stashes,
        worktrees => \@trees,
    );
    return ( $state, $problem // '' );
}

# Usage     : my $entry = stash_data($p, $snapshot_stash)
# Purpose   : One entry set aside as a result gives it: its worktree relative to the checkout ('.' for
#             the checkout itself), branch, stash commit and tag.
# Returns   : An ordered hash { worktree, branch, sha, tag }.
sub stash_data
{
    my ( $p, $s ) = @_;
    my $wt = $s->{worktree} // '';
    return _ordered(
        worktree => $wt ne '' ? AAPP::Paths::rel_path( $p->{root}, $wt ) : '.',
        branch   => $s->{branch},
        sha      => $s->{sha} // '',
        tag      => $s->{tag} // '',
    );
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
    my %seen;
    my ( undef, $listed ) = AAPP::Git::Worktree::worktree_list();
    my @dirs = grep { -d $_ && !$seen{$_}++ } map { $_->{path} } @{$listed};
    return @dirs ? sort(@dirs) : ( $p->{root} );
}

# Usage     : my $op = in_flight($worktree)
# Purpose   : The git operation stopped in a worktree, if any.
# Returns   : Its name ('merge in progress', ...), or undef.
sub in_flight
{
    my ($wt) = @_;
    my $dir = AAPP::Paths::git_dir_of($wt) // return;
    foreach my $op (@IN_FLIGHT) {
        my $path = "$dir/$op->[0]";
        return $op->[2] if $op->[1] ? -d $path : -f $path;
    }
    return;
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

# Usage     : my $hash = _ordered(key => $value, ...)
# Purpose   : A hash whose keys keep the order given, as the result's JSON prints them.
# Returns   : The hash reference.
sub _ordered
{
    my (@pairs) = @_;
    my %hash;
    while (@pairs) {
        my ( $key, $value ) = splice( @pairs, 0, 2 );
        AAPP::JSON::set_key( \%hash, $key, $value );
    }
    return \%hash;
}

# Usage     : my $data = _hold_data($already, $reason, $shared, $paused_at, $user, \@stashes)
# Purpose   : The values 'pause hold' returns.
# Returns   : An ordered hash { already_paused, reason, shared, paused_at, user, stashes }.
sub _hold_data
{
    my ( $already, $reason, $shared, $paused_at, $user, $stashes ) = @_;
    return _ordered(
        already_paused => $already ? $AAPP::JSON::true : $AAPP::JSON::false,
        reason         => $reason,
        shared         => $shared ? $AAPP::JSON::true : $AAPP::JSON::false,
        paused_at      => $paused_at,
        user           => $user,
        stashes        => $stashes,
    );
}

# Usage     : my $data = _resume_data($resumed, \@drift, \@restored, \@staged, $violations)
# Purpose   : The values 'pause resume' returns.
# Returns   : An ordered hash { resumed, drift, restored, staged, health_violations }.
sub _resume_data
{
    my ( $resumed, $drift, $restored, $staged, $violations ) = @_;
    return _ordered(
        resumed           => $resumed ? $AAPP::JSON::true : $AAPP::JSON::false,
        drift             => $drift,
        restored          => $restored,
        staged            => $staged,
        health_violations => $violations,
    );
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
    foreach my $s (@$stashes) {
        AAPP::Logger::print_msg( RETURN_WARN, "[Pause] Putting back $s->{sha} in '$s->{worktree}'.", 1 );
        my ( $b_rc, $b_why ) = AAPP::Rebase::put_back( $s->{worktree}, $s->{tag}, $AGAIN );
        AAPP::Logger::print_msg( RETURN_WARN, $b_why, 1 ) if $b_rc != RETURN_OK;
    }
    return 1;
}

# Usage     : return _undo(\@stashes, $message)
# Purpose   : A pause that failed after setting work aside: puts it back.
# Returns   : (RETURN_FAIL, $message)
sub _undo
{
    my ( $stashes, $message ) = @_;
    _roll_back($stashes);
    return ( RETURN_FAIL, $message );
}

# Usage     : my $n = _quiet_health($root)
# Purpose   : The number of planning violations (AAPP::Health::planning_violations); 1 when it cannot count.
# Returns   : The number of violations.
sub _quiet_health
{
    my ($root) = @_;
    my ( $rc, $n ) = eval { AAPP::Health::planning_violations($root) };
    return ( $rc // RETURN_FAIL ) == RETURN_OK ? $n : 1;
}

# Usage     : _observe($event, %data)
# Purpose   : Dispatches a pause observer hook with its data (values already JSON); a failure warns.
# Returns   : 1
sub _observe
{
    my ( $event, %data ) = @_;
    my $json = AAPP::Plan::hook_data( command => AAPP::JSON::json_str('pause'), map { $_ => $data{$_} } grep { exists $data{$_} } qw(event reason shared restored_count drift_found) );
    AAPP::Logger::print_msg( RETURN_WARN, "[Pause] A $event hook failed; the step stands.", 1 ) if AAPP::Plan::hook( $event, $json ) != RETURN_OK;
    return 1;
}

1;
