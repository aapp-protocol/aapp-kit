package AAPP::Rebase;

use strict;
use warnings;
use utf8;
use 5.026;

use POSIX ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_LOCK_WAIT STASH_MESSAGE_PREFIX
    STASH_REF_PREFIX STASH_APPLIED_REF_PREFIX STASH_LOCK_NAME);
use AAPP::Logger ();
use AAPP::Paths  ();

# The one place that runs 'git stash' and 'git rebase' on a worktree. It knows nothing of plans or
# issues: callers pass the worktree, the parent and an id they already have (P-118, fix-212, hotfix-212).

# Usage     : my ($rc, $sha) = set_aside($worktree, 'P-118', @paths)
# Purpose   : Sets the worktree's uncommitted and untracked work (only @paths when given) aside as a
#             named stash, pinned by refs/aapp/stash/<id>. Refuses an id whose earlier work is still kept.
# Returns   : (RETURN_OK, $sha), or (RETURN_OK) with nothing to set aside; (RETURN_FAIL) after an [ ERROR ] line.
sub set_aside
{
    my ( $wt, $id, @paths ) = @_;
    my $ref = STASH_REF_PREFIX . $id;
    if ( defined _ref_sha( $wt, $ref ) ) {
        AAPP::Logger::print_msg( 'ERROR', "Work set aside for $id is still kept as $ref; it must be put back first." );
        return (RETURN_FAIL);
    }
    my ( $ok, $changed ) = AAPP::Paths::git_capture( '-C', $wt, 'status', '--porcelain', ( @paths ? ( '--', @paths ) : () ) );
    if ( !$ok ) {
        AAPP::Logger::print_msg( 'ERROR', "Cannot read the state of $wt." );
        return (RETURN_FAIL);
    }
    if ( $changed eq '' ) {
        return (RETURN_OK);
    }
    if ( AAPP::Paths::lock_acquire( STASH_LOCK_NAME, DEFAULT_LOCK_WAIT, 'stash' ) != RETURN_OK ) {
        return (RETURN_FAIL);
    }
    my ( $rc, $sha ) = _push( $wt, $id, $ref, @paths );
    AAPP::Paths::lock_release(STASH_LOCK_NAME);
    return ( $rc, $sha );
}

# Usage     : my $rc = put_back($worktree, 'P-118', 'aapp plan rebase P-118')
# Purpose   : Puts the work set aside for <id> back, by its commit id, and then drops the stash and its
#             ref. A conflict keeps the markers and the stash; called again once they are resolved, it
#             finishes. $again names the command that finishes, for the message.
# Returns   : RETURN_OK (also when nothing is kept); RETURN_FAIL after a [ WARN ] or [ ERROR ] line.
sub put_back
{
    my ( $wt, $id, $again ) = @_;
    my $ref = STASH_REF_PREFIX . $id;
    my $sha = _ref_sha( $wt, $ref );
    if ( !defined $sha ) {
        return RETURN_OK;
    }
    my $applied = STASH_APPLIED_REF_PREFIX . $id;
    if ( defined _ref_sha( $wt, $applied ) ) {
        return _finish( $wt, $id, $sha, $again );
    }
    if ( ( AAPP::Paths::git_capture( '-C', $wt, 'stash', 'apply', '-q', '--index', $sha ) )[0] ) {
        return _drop( $wt, $id, $sha );
    }
    if ( !_unmerged($wt) && ( AAPP::Paths::git_capture( '-C', $wt, 'stash', 'apply', '-q', $sha ) )[0] ) {
        return _drop( $wt, $id, $sha );
    }
    my @files = _unmerged($wt);
    if ( !@files ) {
        AAPP::Logger::print_msg( 'ERROR', "The work set aside for $id could not be put back in $wt; it is kept as $ref." );
        return RETURN_FAIL;
    }
    AAPP::Paths::git_capture( '-C', $wt, 'update-ref', $applied, $sha );
    AAPP::Logger::print_msg( 'WARN', "Putting back the work set aside for $id conflicts in @files; the conflict markers are in $wt and the work is kept as $ref. "
        . 'Resolve them' . ( defined $again ? ", then run '$again' again." : '.' ) );
    return RETURN_FAIL;
}

# Usage     : my $rc = rebase_onto($worktree, 'feature/x', 'P-118', 'aapp plan rebase P-118')
# Purpose   : Rebases the worktree's branch onto the parent, its uncommitted work set aside first and
#             put back after. A rebase that stops is aborted, so the branch is at its tip again, and the
#             conflicting commit and files are named. $again goes to put_back.
# Returns   : RETURN_OK (also when the branch holds the parent's tip); RETURN_FAIL after an [ ERROR ] or [ WARN ] line.
sub rebase_onto
{
    my ( $wt, $parent, $id, $again ) = @_;
    if ( in_progress($wt) ) {
        AAPP::Logger::print_msg( 'ERROR', "An unfinished rebase is in $wt; nothing was changed." );
        return RETURN_FAIL;
    }
    if ( ( AAPP::Paths::git_capture( '-C', $wt, 'merge-base', '--is-ancestor', $parent, 'HEAD' ) )[0] ) {
        return RETURN_OK;
    }
    my ($rc) = set_aside( $wt, $id );
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( !( AAPP::Paths::git_capture( '-C', $wt, 'rebase', '-q', $parent ) )[0] ) {
        my @files = _unmerged($wt);
        my ( undef, $at ) = AAPP::Paths::git_capture( '-C', $wt, 'log', '-1', '--format=%h %s', 'REBASE_HEAD' );
        chomp( $at //= '' );
        AAPP::Paths::git_capture( '-C', $wt, 'rebase', '--abort' );
        AAPP::Logger::print_msg( 'ERROR', "The rebase onto $parent stops" . ( $at ne '' ? " at $at" : '' )
            . ( @files ? " with conflicts in @files" : '' ) . '; it was undone, and the branch is as it was.' );
        put_back( $wt, $id, $again );
        return RETURN_FAIL;
    }
    return put_back( $wt, $id, $again );
}

# Usage     : if ( in_progress($worktree) ) { ... }
# Purpose   : Tells whether a rebase is stopped in the worktree.
# Returns   : 1 or 0.
sub in_progress
{
    my ($wt) = @_;
    my ( $ok, $dir ) = AAPP::Paths::git_capture( '-C', $wt, 'rev-parse', '--absolute-git-dir' );
    chomp $dir;
    if ( !$ok || $dir eq '' ) {
        return 0;
    }
    return ( -d "$dir/rebase-merge" || -d "$dir/rebase-apply" ) ? 1 : 0;
}

# Usage     : my ($rc, $sha) = _push($worktree, $id, $ref, @paths)
# Purpose   : set_aside's work under the stash lock: the push, its commit id read by its exact
#             message (never stash@{0}), and the ref that pins it.
# Returns   : (RETURN_OK, $sha); (RETURN_FAIL) after an [ ERROR ] line.
sub _push
{
    my ( $wt, $id, $ref, @paths ) = @_;
    my $message = STASH_MESSAGE_PREFIX . "-$id-" . POSIX::strftime( '%Y%m%dT%H%M%SZ', gmtime() );
    my ($pushed) = AAPP::Paths::git_capture( '-C', $wt, 'stash', 'push', '-q', '--include-untracked', '-m', $message, ( @paths ? ( '--', @paths ) : () ) );
    my $sha = $pushed ? _stash_entry( $wt, 'message', $message ) : undef;
    if ( !defined $sha ) {
        AAPP::Logger::print_msg( 'ERROR', "Could not set the uncommitted work in $wt aside." );
        return (RETURN_FAIL);
    }
    if ( !( AAPP::Paths::git_capture( '-C', $wt, 'update-ref', $ref, $sha ) )[0] ) {
        AAPP::Logger::print_msg( 'ERROR', "Set the work in $wt aside as stash $sha, but could not pin it as $ref." );
        return (RETURN_FAIL);
    }
    return ( RETURN_OK, $sha );
}

# Usage     : my $rc = _finish($worktree, $id, $sha, $again)
# Purpose   : After a conflicting put-back: once no conflicted file holds a marker, the files are marked
#             resolved (their content kept) and the stash and its refs go.
# Returns   : RETURN_OK; RETURN_FAIL after a [ WARN ] line naming the files still in conflict.
sub _finish
{
    my ( $wt, $id, $sha, $again ) = @_;
    my @files = _unmerged($wt);
    my @open  = grep { _has_markers("$wt/$_") } @files;
    if (@open) {
        AAPP::Logger::print_msg( 'WARN', "Conflict markers remain in @open in $wt; resolve them" . ( defined $again ? ", then run '$again' again." : '.' ) );
        return RETURN_FAIL;
    }
    if ( @files && !( AAPP::Paths::git_capture( '-C', $wt, 'reset', '-q', '--', @files ) )[0] ) {
        AAPP::Logger::print_msg( 'ERROR', "Could not mark @files resolved in $wt." );
        return RETURN_FAIL;
    }
    return _drop( $wt, $id, $sha );
}

# Usage     : my $rc = _drop($worktree, $id, $sha)
# Purpose   : Under the stash lock, drops the stash entry found by its commit id (wherever it now is in the
#             list) and deletes the refs that kept it.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub _drop
{
    my ( $wt, $id, $sha ) = @_;
    if ( AAPP::Paths::lock_acquire( STASH_LOCK_NAME, DEFAULT_LOCK_WAIT, 'stash' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $entry = _stash_entry( $wt, 'sha', $sha );
    my $ok    = defined $entry ? ( AAPP::Paths::git_capture( '-C', $wt, 'stash', 'drop', '-q', $entry ) )[0] : 1;
    AAPP::Paths::lock_release(STASH_LOCK_NAME);
    if ( !$ok ) {
        AAPP::Logger::print_msg( 'ERROR', "The work set aside for $id is back in $wt, but its stash $entry could not be dropped." );
        return RETURN_FAIL;
    }
    foreach my $ref ( STASH_REF_PREFIX . $id, STASH_APPLIED_REF_PREFIX . $id ) {
        AAPP::Paths::git_capture( '-C', $wt, 'update-ref', '-d', $ref ) if defined _ref_sha( $wt, $ref );
    }
    return RETURN_OK;
}

# Usage     : my $found = _stash_entry($worktree, 'message', $text) / _stash_entry($worktree, 'sha', $sha)
# Purpose   : Looks a stash entry up in the list: by its exact message (its commit id is returned), or
#             by its commit id (its current stash@{n} is returned).
# Returns   : The commit id or stash@{n}; undef when no entry matches.
sub _stash_entry
{
    my ( $wt, $by, $want ) = @_;
    my ( $ok, $list ) = AAPP::Paths::git_capture( '-C', $wt, 'stash', 'list', '--format=%gd %H %gs' );
    if ( !$ok ) {
        return;
    }
    foreach my $line ( split( /\n/, $list ) ) {
        my ( $gd, $sha, $gs ) = split( / /, $line, 3 );
        if ( $by eq 'message' && defined $gs && $gs =~ /: \Q$want\E\z/ ) {
            return $sha;
        }
        if ( $by eq 'sha' && defined $sha && $sha eq $want ) {
            return $gd;
        }
    }
    return;
}

# Usage     : my $sha = _ref_sha($worktree, 'refs/aapp/stash/P-118')
# Purpose   : The commit a ref points at.
# Returns   : The commit id, or undef when the ref does not exist.
sub _ref_sha
{
    my ( $wt, $ref ) = @_;
    my ( $ok, $sha ) = AAPP::Paths::git_capture( '-C', $wt, 'rev-parse', '-q', '--verify', $ref );
    chomp $sha;
    return ( $ok && $sha ne '' ) ? $sha : undef;
}

# Usage     : my @files = _unmerged($worktree)
# Purpose   : The files a stopped rebase or a conflicting put-back left in conflict.
# Returns   : List of paths, relative to the worktree.
sub _unmerged
{
    my ($wt) = @_;
    my ( undef, $out ) = AAPP::Paths::git_capture( '-C', $wt, 'diff', '--name-only', '--diff-filter=U' );
    my %seen;
    return grep { $_ ne '' && !$seen{$_}++ } split( /\n/, $out // '' );
}

# Usage     : if ( _has_markers($path) ) { ... }
# Purpose   : Tells whether a file still holds a conflict marker line.
# Returns   : 1 or 0.
sub _has_markers
{
    my ($path) = @_;
    open( my $fh, '<', $path ) or return 0;
    my $text = do { local $/; <$fh> } // '';
    close($fh);
    return $text =~ /^(?:<{7}|>{7})(?: |$)/m ? 1 : 0;
}

1;
