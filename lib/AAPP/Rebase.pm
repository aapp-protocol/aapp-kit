package AAPP::Rebase;

use strict;
use warnings;
use utf8;
use 5.026;

use POSIX ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL STASH_MESSAGE_PREFIX
    STASH_REF_PREFIX STASH_APPLIED_REF_PREFIX STASH_LOCK_NAME REBASE_CLASH_COMMITS);
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Git    ();
use AAPP::Git::Refs    ();
use AAPP::Git::History ();
use AAPP::Git::Index   ();
use AAPP::Git::Tree    ();

# The one place that runs 'git stash' and 'git rebase' on a worktree. It knows nothing of plans or
# issues: callers pass the worktree, the parent and an id they already have (P-118, fix-212, hotfix-212).

# Usage     : my ($rc, $sha) = set_aside($worktree, 'P-118', @paths)
# Purpose   : Sets the worktree's uncommitted and untracked work (only @paths when given) aside as a
#             named stash, pinned by refs/aapp/stash/<id>. Refuses an id whose earlier work is still kept.
# Returns   : (RETURN_OK, $sha), or (RETURN_OK, undef) with nothing to set aside; (RETURN_FAIL, $message).
sub set_aside
{
    my ( $wt, $id, @paths ) = @_;
    my $ref = STASH_REF_PREFIX . $id;
    if ( defined _ref_sha( $wt, $ref ) ) {
        return ( RETURN_FAIL, "Work set aside for $id is still kept as $ref; it must be put back first." );
    }
    my ( $ok, $changed ) = AAPP::Git::Index::status( { dir => $wt, ( @paths ? ( paths => \@paths ) : () ) } );
    if ( $ok != RETURN_OK ) {
        return ( RETURN_FAIL, "Cannot read the state of $wt." );
    }
    if ( !@{$changed} ) {
        return ( RETURN_OK, undef );
    }
    my ( $l_rc, $l_msg ) = AAPP::Paths::lock_acquire( STASH_LOCK_NAME, undef, 'stash' );
    if ( $l_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $l_msg );
    }
    my ( $rc, $sha ) = _push( $wt, $id, $ref, @paths );
    AAPP::Paths::lock_release(STASH_LOCK_NAME);
    return ( $rc, $sha );
}

# Usage     : my ($rc, $message) = put_back($worktree, 'P-118', 'aapp plan rebase P-118')
# Purpose   : Puts the work set aside for <id> back, by its commit id, and then drops the stash and its
#             ref. A conflict keeps the markers and the stash; called again once they are resolved, it
#             finishes. $again names the command that finishes, for the message.
# Returns   : (RETURN_OK, '') (also when nothing is kept); (RETURN_FAIL, $message).
sub put_back
{
    my ( $wt, $id, $again ) = @_;
    my $ref = STASH_REF_PREFIX . $id;
    my $sha = _ref_sha( $wt, $ref );
    if ( !defined $sha ) {
        return ( RETURN_OK, '' );
    }
    my $applied = STASH_APPLIED_REF_PREFIX . $id;
    if ( defined _ref_sha( $wt, $applied ) ) {
        return _finish( $wt, $id, $sha, $again );
    }
    my ($applied_rc) = AAPP::Git::Tree::stash_apply( $sha, { index => 1, dir => $wt } );
    if ( $applied_rc == RETURN_OK ) {
        return _drop( $wt, $id, $sha );
    }
    if ( !_unmerged($wt) ) {
        ($applied_rc) = AAPP::Git::Tree::stash_apply( $sha, { dir => $wt } );
        return _drop( $wt, $id, $sha ) if $applied_rc == RETURN_OK;
    }
    my @files = _unmerged($wt);
    if ( !@files ) {
        return ( RETURN_FAIL, "The work set aside for $id could not be put back in $wt; it is kept as $ref." );
    }
    my ($pinned) = AAPP::Git::Refs::update_ref( $applied, $sha, { dir => $wt } );
    AAPP::Logger::print_msg( RETURN_WARN, "Could not record the conflicting put-back as $applied: " . AAPP::Git::last_error(), 1 ) if $pinned != RETURN_OK;
    return ( RETURN_FAIL, "Putting back the work set aside for $id conflicts in @files; the conflict markers are in $wt and the work is kept as $ref. "
        . 'Resolve them' . ( defined $again ? ", then run '$again' again." : '.' ) );
}

# Usage     : my ($rc, $message) = rebase_onto($worktree, 'feature/x', 'P-118', 'aapp plan rebase P-118', { keep => 1 })
# Purpose   : Rebases the worktree's branch onto the parent, its uncommitted work set aside first and
#             put back after. A conflict is undone, the branch at its tip and the work back; with 'keep'
#             it waits in the worktree, the work still set aside, for resume or give_up.
# Returns   : (RETURN_OK, '') (also when the branch holds the parent's tip); (RETURN_FAIL, $message).
sub rebase_onto
{
    my ( $wt, $parent, $id, $again, $opt ) = @_;
    if ( in_progress($wt) ) {
        return ( RETURN_FAIL, "An unfinished rebase is in $wt; nothing was changed." );
    }
    my ( $a_rc, $holds ) = AAPP::Git::History::is_ancestor( $parent, 'HEAD', { dir => $wt } );
    if ( $a_rc == RETURN_OK && $holds ) {
        return ( RETURN_OK, '' );
    }
    my ( $rc, $sha ) = set_aside( $wt, $id );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $sha );
    }
    my ( $r_rc, $stop ) = AAPP::Git::Tree::rebase( $parent, { keep => $opt->{keep}, dir => $wt } );
    if ( $r_rc != RETURN_OK ) {
        my @files = @{ $stop->{conflicts} };
        if ( $opt->{keep} && @files ) {
            return ( RETURN_FAIL, _waits( $wt, $parent, $stop, $again ) );
        }
        my $at    = $stop->{stopped};
        my $clash = _clash_commits( $wt, $parent, $stop );
        my $why   = "The rebase onto $parent stops" . ( $at ne '' ? " at $at" : '' ) . ( @files ? " with conflicts in @files" : '' ) . '; it was undone, and the branch is as it was.'
            . join( '', map {"\n     $_$clash->{$_}"} grep { $clash->{$_} ne '' } @files );
        my ( $p_rc, $p_why ) = put_back( $wt, $id, $again );
        return ( RETURN_FAIL, $p_rc == RETURN_OK ? $why : "$why\n   $p_why" );
    }
    return put_back( $wt, $id, $again );
}

# Usage     : my ($rc, $message) = resume($worktree, 'feature/x', 'P-118', 'aapp plan rebase P-118')
# Purpose   : Goes on with the rebase that waits in the worktree once every file is staged with no
#             conflict marker left, then puts the work set aside back. The next conflict waits the same way.
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, $message), the rebase or the put-back still waiting.
sub resume
{
    my ( $wt, $parent, $id, $again ) = @_;
    my @files = _unmerged($wt);
    if (@files) {
        return ( RETURN_FAIL, 'The rebase in ' . _shown($wt) . " still has unmerged files:\n" . join( '', map {"     $_\n"} @files ) . _way_on($again) );
    }
    my ( $m_rc, $marked ) = AAPP::Git::Tree::staged_markers( { dir => $wt } );
    if ( $m_rc != RETURN_OK ) {
        return ( RETURN_FAIL, 'The staged files in ' . _shown($wt) . ' could not be checked for conflict markers: ' . AAPP::Git::last_error() );
    }
    if ( @{$marked} ) {
        return ( RETURN_FAIL, 'The rebase in ' . _shown($wt) . " still has conflict markers in staged files:\n"
                . join( '', map { "     $_->{path} (" . AAPP::Git::Tree::lines_label( @{ $_->{lines} } ) . ")\n" } @{$marked} ) . _way_on($again) );
    }
    my ( $rc, $stop ) = AAPP::Git::Tree::rebase_continue( { dir => $wt } );
    if ( $rc == RETURN_OK ) {
        return put_back( $wt, $id, $again );
    }
    if ( @{ $stop->{conflicts} } ) {
        return ( RETURN_FAIL, _waits( $wt, $parent, $stop, $again ) );
    }
    return ( RETURN_FAIL, 'The rebase in ' . _shown($wt) . ' cannot go on and still waits: ' . ( AAPP::Git::last_error() =~ s/\n/\n   /gr )
            . "\n   Settle that there, then run '$again' again, or '$again abort' to undo the rebase." );
}

# Usage     : my ($rc, $message) = give_up($worktree, 'P-118', 'aapp plan rebase P-118')
# Purpose   : Undoes the rebase that waits in the worktree: the branch is at its tip again and the work
#             set aside is put back.
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, $message).
sub give_up
{
    my ( $wt, $id, $again ) = @_;
    my ($rc) = AAPP::Git::Tree::rebase_abort( { dir => $wt } );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, 'The rebase in ' . _shown($wt) . ' could not be undone: ' . AAPP::Git::last_error() );
    }
    return put_back( $wt, $id, $again );
}

# Usage     : if ( in_progress($worktree) ) { ... }
# Purpose   : Tells whether a rebase is stopped in the worktree.
# Returns   : 1 or 0.
sub in_progress
{
    my ($wt) = @_;
    my ( $ok, $dir ) = AAPP::Git::git_dir( { dir => $wt } );
    if ( $ok != RETURN_OK ) {
        return 0;
    }
    return ( -d "$dir/rebase-merge" || -d "$dir/rebase-apply" ) ? 1 : 0;
}

# Usage     : my $message = _waits($worktree, $parent, $stop, $again)
# Purpose   : The message of a conflict that waits: the worktree, the stopping commit, each file with its
#             marker lines and the parent's commits on it, and the commands that finish or undo.
# Returns   : The text.
sub _waits
{
    my ( $wt, $parent, $stop, $again ) = @_;
    my $clash = _clash_commits( $wt, $parent, $stop );
    my $text  = 'The rebase of ' . _rebased_branch($wt) . " onto $parent waits in " . _shown($wt) . ", at $stop->{stopped}:\n";
    foreach my $file ( @{ $stop->{conflicts} } ) {
        my @lines = _marker_lines("$wt/$file");
        my $where = @lines ? AAPP::Git::Tree::lines_label(@lines) : 'no markers: deleted or binary';
        $text .= "     $file ($where)$clash->{$file}\n";
    }
    return $text . _way_on($again);
}

# Usage     : my $text = _way_on('aapp plan rebase P-118')
# Purpose   : What to do with a rebase that waits on unmerged files.
# Returns   : The text's two lines.
sub _way_on
{
    my ($again) = @_;
    return "   Resolve these files there and 'git add' (or 'git rm') them; do not commit.\n"
        . "   Then run '$again' again, or '$again abort' to undo the rebase.";
}

# Usage     : my $clash = _clash_commits($worktree, $parent, $stop)
# Purpose   : Per conflicting file, the parent's commits on it since the stopping commit's fork, newest
#             first, at most REBASE_CLASH_COMMITS and how many more.
# Returns   : Hash ref: file to its indented lines, each led by a newline; '' when none is known.
sub _clash_commits
{
    my ( $wt, $parent, $stop ) = @_;
    my %clash = map { $_ => '' } @{ $stop->{conflicts} };
    if ( !%clash || $stop->{commit} eq '' ) {
        return \%clash;
    }
    my ( $rc, $fork ) = AAPP::Git::History::merge_base( $stop->{commit}, $parent, { dir => $wt } );
    if ( $rc != RETURN_OK ) {
        return \%clash;
    }
    foreach my $file ( keys %clash ) {
        my ( undef, $log ) = AAPP::Git::History::log_lines( { range => "$fork..$parent", format => '%h %s', paths => [":(literal)$file"], dir => $wt } );
        my @shown = splice( @{$log}, 0, REBASE_CLASH_COMMITS );
        push @shown, 'and ' . scalar( @{$log} ) . ' more' if @{$log};
        $clash{$file} = join( '', map {"\n        $_"} @shown );
    }
    return \%clash;
}

# Usage     : my $branch = _rebased_branch($worktree)
# Purpose   : The branch a waiting rebase moves, from git's own state (HEAD is detached meanwhile).
# Returns   : The branch name; 'the branch' when git names none.
sub _rebased_branch
{
    my ($wt) = @_;
    my ( undef, $dir ) = AAPP::Git::git_dir( { dir => $wt } );
    open( my $fh, '<:encoding(UTF-8)', "$dir/rebase-merge/head-name" ) or return 'the branch';
    my $name = <$fh> // '';
    close($fh);
    $name =~ s/\s+\z//;
    return $name =~ s{^refs/heads/}{} ? $name : 'the branch';
}

# Usage     : my $shown = _shown($worktree)
# Purpose   : A worktree's path for a message: from the primary checkout when it is below it.
# Returns   : The path.
sub _shown
{
    my ($wt) = @_;
    my $primary = AAPP::Paths::resolve()->{primary_root};
    return index( $wt, "$primary/" ) == 0 ? substr( $wt, length($primary) + 1 ) : $wt;
}

# Usage     : my ($rc, $sha) = _push($worktree, $id, $ref, @paths)
# Purpose   : set_aside's work under the stash lock: the push, its commit id read by its exact
#             message (never stash@{0}), and the ref that pins it.
# Returns   : (RETURN_OK, $sha); (RETURN_FAIL, $message).
sub _push
{
    my ( $wt, $id, $ref, @paths ) = @_;
    my $message = STASH_MESSAGE_PREFIX . "-$id-" . POSIX::strftime( '%Y%m%dT%H%M%SZ', gmtime() );
    my ( $pushed, $sha ) = AAPP::Git::Tree::stash_push( $message, { dir => $wt, ( @paths ? ( paths => \@paths ) : () ) } );
    if ( $pushed != RETURN_OK || $sha eq '' ) {
        return ( RETURN_FAIL, "Could not set the uncommitted work in $wt aside." );
    }
    my ($pinned) = AAPP::Git::Refs::update_ref( $ref, $sha, { dir => $wt } );
    if ( $pinned != RETURN_OK ) {
        return ( RETURN_FAIL, "Set the work in $wt aside as stash $sha, but could not pin it as $ref." );
    }
    return ( RETURN_OK, $sha );
}

# Usage     : my ($rc, $message) = _finish($worktree, $id, $sha, $again)
# Purpose   : After a conflicting put-back: once no conflicted file holds a marker, the files are marked
#             resolved (their content kept) and the stash and its refs go.
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, $message) naming the files still in conflict.
sub _finish
{
    my ( $wt, $id, $sha, $again ) = @_;
    my @files = _unmerged($wt);
    my @open  = grep { my @lines = _marker_lines("$wt/$_"); scalar(@lines) } @files;
    if (@open) {
        return ( RETURN_FAIL, "Conflict markers remain in @open in $wt; resolve them" . ( defined $again ? ", then run '$again' again." : '.' ) );
    }
    if (@files) {
        my ($resolved) = AAPP::Git::Index::unstage( \@files, { dir => $wt } );
        if ( $resolved != RETURN_OK ) {
            return ( RETURN_FAIL, "Could not mark @files resolved in $wt." );
        }
    }
    return _drop( $wt, $id, $sha );
}

# Usage     : my ($rc, $message) = _drop($worktree, $id, $sha)
# Purpose   : Under the stash lock, drops the stash entry found by its commit id (wherever it now is in the
#             list) and deletes the refs that kept it; a ref left behind is a warning step.
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, $message).
sub _drop
{
    my ( $wt, $id, $sha ) = @_;
    my ( $l_rc, $l_msg ) = AAPP::Paths::lock_acquire( STASH_LOCK_NAME, undef, 'stash' );
    if ( $l_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $l_msg );
    }
    my ($ok) = AAPP::Git::Tree::stash_drop( $sha, { missing_ok => 1, dir => $wt } );
    AAPP::Paths::lock_release(STASH_LOCK_NAME);
    if ( $ok != RETURN_OK ) {
        return ( RETURN_FAIL, "The work set aside for $id is back in $wt, but its stash $sha could not be dropped." );
    }
    foreach my $ref ( STASH_REF_PREFIX . $id, STASH_APPLIED_REF_PREFIX . $id ) {
        my ($deleted) = AAPP::Git::Refs::delete_ref( $ref, { dir => $wt } );
        AAPP::Logger::print_msg( RETURN_WARN, "Could not delete $ref: " . AAPP::Git::last_error(), 1 ) if $deleted != RETURN_OK;
    }
    return ( RETURN_OK, '' );
}

# Usage     : my $sha = _ref_sha($worktree, 'refs/aapp/stash/P-118')
# Purpose   : The commit a ref points at.
# Returns   : The commit id, or undef when the ref does not exist.
sub _ref_sha
{
    my ( $wt, $ref ) = @_;
    my ( $ok, $sha ) = AAPP::Git::Refs::rev( $ref, { dir => $wt } );
    return $ok == RETURN_OK ? $sha : undef;
}

# Usage     : my @files = _unmerged($worktree)
# Purpose   : The files a stopped rebase or a conflicting put-back left in conflict.
# Returns   : List of paths, relative to the worktree.
sub _unmerged
{
    my ($wt) = @_;
    my ( undef, $paths ) = AAPP::Git::Tree::conflicted_paths( { dir => $wt } );
    my %seen;
    return grep { !$seen{$_}++ } @{$paths};
}

# Usage     : my @lines = _marker_lines($path)
# Purpose   : Where a file's conflicts open: the numbers of its '<<<<<<<' lines.
# Returns   : List of line numbers; empty without one, or when the file is not there.
sub _marker_lines
{
    my ($path) = @_;
    open( my $fh, '<', $path ) or return ();
    my $text = do { local $/; <$fh> } // '';
    close($fh);
    return AAPP::Git::Tree::marker_lines($text);
}

1;
