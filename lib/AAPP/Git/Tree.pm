package AAPP::Git::Tree;

use strict;
use warnings;
use utf8;
use 5.026;

use Exporter qw(import);
use File::Temp ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Git ();
use AAPP::Git::History ();

# The most conflicts git merge-file's exit code counts; above it the code is a failure.
use constant MERGE_FILE_MAX => 127;

# Moving a work tree: stash, merge, squash, rebase. A merge, squash or rebase that conflicts is undone,
# so no operation is left in progress; only a merge or rebase asked to 'keep' its conflict stays, to be
# resolved and concluded with merge_continue or rebase_continue. Contract: lib/docs/core/git.md.

our @EXPORT_OK = qw(stash_push stash_apply stash_drop merge merge_file merging merge_continue squash rebase rebase_continue rebase_abort
    checkout reset_hard reset_soft conflicted_paths staged_markers marker_lines lines_label);

# Usage     : my @entries = stash_entries($opt)
# Purpose   : The stash list: each entry's position, commit id and subject.
# Returns   : List of [ 'stash@{n}', commit, subject ]; empty when there is none.
sub stash_entries
{
    my ($opt) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'stash', 'list', '--format=%gd%x00%H%x00%gs' );
    return () if $code != 0;
    return map { [ split( /\0/, $_, 3 ) ] } grep { $_ ne '' } split( /\n/, $out );
}

# Usage     : my $paths = conflicted($opt)
# Purpose   : The paths left in conflict in the work tree.
# Returns   : Array ref of paths.
sub conflicted
{
    my ($opt) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'diff', '--name-only', '--diff-filter=U', '-z' );
    return [ grep { $_ ne '' } split( /\0/, $out ) ];
}

# Usage     : my ($rc, $paths) = conflicted_paths(\%opt)
# Purpose   : The paths left in conflict in the work tree (after a stash apply that stopped).
# Returns   : ($rc, array ref of paths).
sub conflicted_paths
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    return ( RETURN_OK, conflicted($opt) );
}

# Usage     : my @lines = marker_lines($text)
# Purpose   : Where a text's conflicts open: the numbers of its '<<<<<<<' lines.
# Returns   : List of line numbers; empty without one.
sub marker_lines
{
    my ($text) = @_;
    my ( $n, @lines ) = (0);
    foreach my $line ( split( /\n/, $text ) ) {
        $n++;
        push @lines, $n if $line =~ /^<{7}(?: |\r?$)/;
    }
    return @lines;
}

# Usage     : my $label = lines_label( marker_lines($text) )
# Purpose   : Line numbers for a message.
# Returns   : 'line 7' or 'lines 2, 19'.
sub lines_label
{
    my (@lines) = @_;
    return ( @lines > 1 ? 'lines ' : 'line ' ) . join( ', ', @lines );
}

# Usage     : my ($rc, $files) = staged_markers({ dir => $wt })
# Purpose   : The files that conflicted (the index's resolve-undo record, kept by git add and git rm)
#             and whose staged content still opens a conflict.
# Returns   : ($rc, array ref of { path, lines => [numbers] }).
sub staged_markers
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    # --full-name: paths from the top, as ':<path>' reads them.
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'ls-files', '--resolve-undo', '--full-name', '-z' );
    if ( $code != 0 ) {
        return ( RETURN_FAIL, [] );
    }
    # '<mode> <blob> <stage>\t<path>', once per side.
    my %seen;
    my @paths = grep { !$seen{$_}++ } map { s/\A[^\t]*\t//r } grep { $_ ne '' } split( /\0/, $out );
    my ( $rc, $staged ) = AAPP::Git::History::show_many( [ map {":$_"} @paths ], { dir => $opt->{dir} } );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, [] );
    }
    my @files = map { +{ path => $_, lines => [ marker_lines( $staged->{":$_"} // '' ) ] } } @paths;
    return ( RETURN_OK, [ grep { @{ $_->{lines} } } @files ] );
}

# Usage     : my ($rc) = checkout('main', { force => 1, show => 1, dir => $wt })
# Purpose   : Checks out a branch or commit (undef: puts the work tree back as HEAD holds it, with
#             'force'); 'force' drops local changes in the way; 'show' lets git write to the terminal.
# Returns   : ($rc, '').
sub checkout
{
    AAPP::Git::list_only();
    my ( $rev, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir}, show => $opt->{show} },
        'checkout', ( $opt->{show} ? () : ('-q') ), ( $opt->{force} ? '-f' : () ), ( defined $rev ? $rev : () ) );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc) = reset_hard('HEAD', \%opt)
# Purpose   : Moves the checked-out branch, index and work tree to a commit, dropping local changes.
# Returns   : ($rc, '').
sub reset_hard
{
    AAPP::Git::list_only();
    my ( $rev, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'reset', '-q', '--hard', $rev );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc) = reset_soft($commit, \%opt)
# Purpose   : Moves the checked-out branch to a commit, index and work tree unchanged.
# Returns   : ($rc, '').
sub reset_soft
{
    AAPP::Git::list_only();
    my ( $rev, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'reset', '-q', '--soft', $rev );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc, $sha) = stash_push('aapp-rebase-P160-<stamp>', { paths => [...], dir => $wt })
# Purpose   : Sets the uncommitted work aside (untracked files too; 'paths' limits it) and takes the new
#             entry, the newest, when it carries the message; an older entry with the same message is
#             never taken for it.
# Returns   : ($rc, string): the stash commit id, '' when there was nothing to set aside.
sub stash_push
{
    AAPP::Git::list_only();
    my ( $message, $opt ) = @_;
    my @args = ( 'stash', 'push', '--include-untracked', '-m', $message );
    push @args, '--', @{ $opt->{paths} } if $opt->{paths};
    # Git says "nothing to set aside" only in words, read in English.
    my ( $code, $out, $err ) = AAPP::Git::run_git( { dir => $opt->{dir}, env => { LC_ALL => 'C' } }, @args );
    if ( $code != 0 ) {
        return ( RETURN_FAIL, '' );
    }
    return ( RETURN_OK, '' ) if "$out$err" =~ /^No local changes to save/m;
    my ($newest) = stash_entries($opt);
    return ( RETURN_OK, $newest && $newest->[2] =~ /: \Q$message\E\z/ ? $newest->[1] : '' );
}

# Usage     : my ($rc) = stash_apply($sha, { index => 1, dir => $wt })
# Purpose   : Applies a stash entry by its commit id ('index' restores the index too); the entry stays.
# Returns   : ($rc, ''); RETURN_FAIL on a conflict or a missing entry.
sub stash_apply
{
    AAPP::Git::list_only();
    my ( $commit, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'stash', 'apply', '-q', ( $opt->{index} ? '--index' : () ), $commit );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc) = stash_drop($sha, { missing_ok => 1, dir => $wt })
# Purpose   : Drops the stash entry whose commit id is given, wherever it stands in the list.
# Returns   : ($rc, ''); RETURN_FAIL when no entry has that id, unless 'missing_ok'.
sub stash_drop
{
    AAPP::Git::list_only();
    my ( $commit, $opt ) = @_;
    my ($entry) = grep { $_->[1] eq $commit } stash_entries($opt);
    if ( !$entry ) {
        return ( RETURN_OK, '' ) if $opt->{missing_ok};
        AAPP::Git::set_error("no stash entry has the commit $commit");
        return ( RETURN_FAIL, '' );
    }
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'stash', 'drop', '-q', $entry->[0] );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc, $conflicts) = merge('develop', { ff_only => 1, keep => 1, hooks => 0, env => {...}, show => 1, dir => $wt })
# Purpose   : Merges a branch into the checked-out one ('ff_only': only a fast-forward); a conflict is
#             aborted, or with 'keep' left in progress to resolve. 'env' goes to git and its hooks;
#             'show' lets git write to the terminal.
# Returns   : ($rc, array ref of the conflicting paths; [] on success or when no fast-forward is possible).
sub merge
{
    AAPP::Git::list_only();
    my ( $branch, $opt ) = @_;
    my %run = ( dir => $opt->{dir}, hooks => $opt->{hooks}, env => $opt->{env}, show => $opt->{show} );
    my ($code) = AAPP::Git::run_git( \%run, 'merge', ( $opt->{show} ? () : ('-q') ), '--no-edit', ( $opt->{ff_only} ? '--ff-only' : () ), $branch );
    if ( $code == 0 ) {
        return ( RETURN_OK, [] );
    }
    my $error     = AAPP::Git::last_error();
    my $conflicts = conflicted($opt);
    AAPP::Git::run_git( { dir => $opt->{dir} }, 'merge', '--abort' ) if _in_merge($opt) && !( $opt->{keep} && @{$conflicts} );
    AAPP::Git::set_error($error);
    return ( RETURN_FAIL, $conflicts );
}

# Usage     : my ($rc, $merged) = merge_file($ours, $base, $theirs, { labels => ['P-9', 'base', 'develop'] })
# Purpose   : Merges three texts with git merge-file, no repository file touched; a conflict stays in the
#             text between markers that carry the labels (ours, base, theirs).
# Returns   : ($rc, hash ref { text, conflicts => <number> }); RETURN_FAIL, '' and 0 when git cannot merge.
sub merge_file
{
    AAPP::Git::list_only();
    my ( $ours, $base, $theirs, $opt ) = @_;
    my $dir = File::Temp->newdir( 'aapp-merge-XXXXXX', TMPDIR => 1 );
    my @files;
    foreach my $side ( [ 'ours', $ours ], [ 'base', $base ], [ 'theirs', $theirs ] ) {
        my $file = "$dir/$side->[0]";
        push @files, $file;
        my $open = open( my $fh, '>:encoding(UTF-8)', $file );
        if ( !$open || !print( {$fh} $side->[1] ) || !close($fh) ) {
            AAPP::Git::set_error("cannot write $file: $!");
            return ( RETURN_FAIL, { text => '', conflicts => 0 } );
        }
    }
    my @labels = map { ( '-L', $_ ) } @{ $opt->{labels} // [] };
    my ( $code, $out ) = AAPP::Git::run_git( { config => { 'merge.conflictStyle' => 'merge' } }, 'merge-file', '-p', @labels, @files );
    if ( $code < 0 || $code > MERGE_FILE_MAX ) {
        return ( RETURN_FAIL, { text => '', conflicts => 0 } );
    }
    return ( RETURN_OK, { text => $out, conflicts => $code } );
}

# Usage     : my $yes = _in_merge($opt)
# Purpose   : Whether a merge is in progress in the work tree (git's MERGE_HEAD is there).
# Returns   : 1 or 0.
sub _in_merge
{
    my ($opt) = @_;
    my $paths = AAPP::Git::repo_paths($opt);
    return $paths && -e "$paths->{git_dir}/MERGE_HEAD" ? 1 : 0;
}

# Usage     : my ($rc, $yes) = merging({ dir => $wt })
# Purpose   : Whether a merge is in progress in the work tree, left by merge's 'keep'.
# Returns   : (RETURN_OK, 1 or 0).
sub merging
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    return ( RETURN_OK, _in_merge($opt) );
}

# Usage     : my ($rc) = merge_continue({ hooks => 0, dir => $wt })
# Purpose   : Concludes a merge in progress whose conflicts are resolved and staged, with git's own
#             message, no editor.
# Returns   : ($rc, '').
sub merge_continue
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir}, hooks => $opt->{hooks}, env => { GIT_EDITOR => 'true' } }, 'merge', '--continue' );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc, $sha) = squash('fix/212', 'fix: the change (#212)', { hooks => 0, dir => $wt })
# Purpose   : One commit on the checked-out branch holding the changes of another; a conflict is undone.
# Returns   : ($rc, string): the new commit id; RETURN_FAIL and '' on a conflict.
sub squash
{
    AAPP::Git::list_only();
    my ( $branch, $message, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'merge', '-q', '--squash', $branch );
    if ( $code != 0 ) {
        my $error = AAPP::Git::last_error();
        AAPP::Git::run_git( { dir => $opt->{dir} }, 'reset', '-q', '--merge' );
        AAPP::Git::set_error($error);
        return ( RETURN_FAIL, '' );
    }
    require AAPP::Git::Index;
    my ( $rc, $sha ) = AAPP::Git::Index::commit( $message, { dir => $opt->{dir}, hooks => $opt->{hooks} } );
    if ( $rc != RETURN_OK ) {
        my $error = AAPP::Git::last_error();
        AAPP::Git::run_git( { dir => $opt->{dir} }, 'reset', '-q', '--merge' );
        AAPP::Git::set_error($error);
    }
    return ( $rc, $sha );
}

# Usage     : my ($rc, $stop) = rebase('develop', { keep => 1, hooks => 0, dir => $wt })
# Purpose   : Rebases the checked-out branch onto another; a rebase that stops is aborted, so the branch
#             is at its tip again, or with 'keep' left in progress when files conflict.
# Returns   : ($rc, hash ref { conflicts => [paths], stopped => '<short id> <subject>', commit => full id
#             of the commit it stopped at }); all empty on success.
sub rebase
{
    AAPP::Git::list_only();
    my ( $onto, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir}, hooks => $opt->{hooks} }, 'rebase', '-q', $onto );
    if ( $code == 0 ) {
        return ( RETURN_OK, { conflicts => [], stopped => '', commit => '' } );
    }
    my $error = AAPP::Git::last_error();
    my $stop  = _rebase_stop($opt);
    AAPP::Git::run_git( { dir => $opt->{dir} }, 'rebase', '--abort' ) if !( $opt->{keep} && @{ $stop->{conflicts} } );
    AAPP::Git::set_error($error);
    return ( RETURN_FAIL, $stop );
}

# Usage     : my ($rc, $stop) = rebase_continue({ hooks => 0, dir => $wt })
# Purpose   : Goes on with a rebase in progress whose conflicts are resolved and staged, with git's own
#             messages, no editor; it stops at the next conflict and never aborts.
# Returns   : As rebase; RETURN_FAIL with no conflicts when git cannot go on (last_error says why).
sub rebase_continue
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir}, hooks => $opt->{hooks}, env => { GIT_EDITOR => 'true' } }, 'rebase', '--continue' );
    if ( $code == 0 ) {
        return ( RETURN_OK, { conflicts => [], stopped => '', commit => '' } );
    }
    # git tells of unstaged changes on stdout.
    my $error = AAPP::Git::last_error();
    $error = $out =~ s/\s+\z//r if $error eq '';
    my $stop  = _rebase_stop($opt);
    AAPP::Git::set_error($error);
    return ( RETURN_FAIL, $stop );
}

# Usage     : my ($rc) = rebase_abort({ dir => $wt })
# Purpose   : Undoes a rebase in progress: the branch is checked out at its tip again.
# Returns   : ($rc, ''); RETURN_FAIL when no rebase is in progress.
sub rebase_abort
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'rebase', '--abort' );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my $stop = _rebase_stop($opt)
# Purpose   : Where a stopped rebase is, read before any abort: its conflicting paths and git's REBASE_HEAD.
# Returns   : Hash ref { conflicts, stopped, commit }; stopped and commit '' when git names no commit.
sub _rebase_stop
{
    my ($opt) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'log', '-1', '--format=%H%n%h %s', 'REBASE_HEAD', '--' );
    my ( $commit, $stopped ) = $code == 0 ? split( /\n/, $out ) : ( '', '' );
    return { conflicts => conflicted($opt), stopped => $stopped, commit => $commit };
}

1;
