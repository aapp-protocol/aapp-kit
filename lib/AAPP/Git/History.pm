package AAPP::Git::History;

use strict;
use warnings;
use utf8;
use 5.026;

use Exporter qw(import);
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Git ();

# Log, ancestry and notes. Contract: lib/docs/core/git.md.

our @EXPORT_OK = qw(merge_base is_ancestor notes_add notes_show notes_copy notes_merge show_many missing_commits commit_paths own_paths commit_object message
    log_lines count ahead_behind revs same_tree parse_trailers add_trailers);

# Usage     : my ($rc, $sha) = merge_base('develop', 'plan/P160-git', \%opt)
# Purpose   : The best common ancestor of two commits.
# Returns   : ($rc, string); RETURN_FAIL and '' when they share none or a ref is missing.
sub merge_base
{
    AAPP::Git::list_only();
    my ( $first, $second, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'merge-base', $first, $second );
    if ( $code != 0 ) {
        return ( RETURN_FAIL, '' );
    }
    return ( RETURN_OK, $out =~ s/\s+\z//r );
}

# Usage     : my ($rc, $yes) = is_ancestor('develop', 'plan/P160-git', \%opt)
# Purpose   : Whether the first commit is an ancestor of the second (or the same commit).
# Returns   : ($rc, 1 or 0); RETURN_FAIL when a ref is missing.
sub is_ancestor
{
    AAPP::Git::list_only();
    my ( $ancestor, $commit, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'merge-base', '--is-ancestor', $ancestor, $commit );
    return ( RETURN_OK, 1 ) if $code == 0;
    return ( RETURN_OK, 0 ) if $code == 1;
    return ( RETURN_FAIL, 0 );
}

# Usage     : my ($rc, $text) = message('HEAD', \%opt)
# Purpose   : A commit's full message.
# Returns   : ($rc, string, its last newline removed); RETURN_FAIL and '' for a missing commit.
sub message
{
    AAPP::Git::list_only();
    my ( $rev, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'log', '-1', '--format=%B', $rev, '--' );
    return $code == 0 ? ( RETURN_OK, $out =~ s/\n+\z//r ) : ( RETURN_FAIL, '' );
}

# Usage     : my ($rc, $lines) = log_lines({ range => 'develop..HEAD', format => '%h %s', grep => '^Amendment: R12$',
#                                            reverse => 1, first_parent => 1, all => 1, max => 15, paths => [...], dir => $wt })
#             my ($rc, $lines) = log_lines({ revs => [$sha, ...], no_walk => 1, format => '%h %s' })
# Purpose   : One line per commit of a range (or of every ref with 'all'), in the given format; 'patch'
#             adds each commit's changed lines (no context, merges against each parent), 'date' the
#             format of %ad. 'revs' with 'no_walk' reads just those commits, in the order given.
# Returns   : ($rc, array ref of lines); RETURN_FAIL and [] for a bad range.
sub log_lines
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my @args = ( 'log', '--format=' . ( $opt->{format} // '%H' ) );
    push @args, '-m', '-p', '--unified=0' if $opt->{patch};
    push @args, "--date=$opt->{date}" if defined $opt->{date};
    push @args, "--grep=$opt->{grep}" if defined $opt->{grep};
    push @args, '--reverse'      if $opt->{reverse};
    push @args, '--first-parent' if $opt->{first_parent};
    push @args, '--all'          if $opt->{all};
    push @args, "-n$opt->{max}"  if $opt->{max};
    push @args, '--no-walk=unsorted' if $opt->{no_walk};
    push @args, $opt->{range} if defined $opt->{range};
    push @args, @{ $opt->{revs} // [] };
    push @args, '--', @{ $opt->{paths} // [] };
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, @args );
    return $code == 0 ? ( RETURN_OK, [ split( /\n/, $out ) ] ) : ( RETURN_FAIL, [] );
}

# Usage     : my ($rc, $n) = count('develop..plan/P160-git', \%opt)
# Purpose   : How many commits a range holds.
# Returns   : ($rc, number); RETURN_FAIL and 0 for a bad range.
sub count
{
    AAPP::Git::list_only();
    my ( $range, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'rev-list', '--count', $range, '--' );
    return $code == 0 ? ( RETURN_OK, 0 + ( $out =~ s/\s+\z//r ) ) : ( RETURN_FAIL, 0 );
}

# Usage     : my ($rc, $counts) = ahead_behind('HEAD', '@{u}', \%opt)
# Purpose   : How many commits the first holds that the second does not, and the other way round.
# Returns   : ($rc, array ref [ahead, behind]); RETURN_FAIL and [0, 0] for a missing ref.
sub ahead_behind
{
    AAPP::Git::list_only();
    my ( $mine, $theirs, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'rev-list', '--left-right', '--count', "$mine...$theirs", '--' );
    return $code == 0 && $out =~ /(\d+)\s+(\d+)/ ? ( RETURN_OK, [ $1 + 0, $2 + 0 ] ) : ( RETURN_FAIL, [ 0, 0 ] );
}

# Usage     : my ($rc, $shas) = revs('develop..plan/P160-git', { not => ['main'], dir => $wt })
# Purpose   : The commits of a range, oldest first; 'not' leaves out what those commits hold.
# Returns   : ($rc, array ref of full commit ids).
sub revs
{
    AAPP::Git::list_only();
    my ( $range, $opt ) = @_;
    my @not = @{ $opt->{not} // [] };
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'rev-list', '--reverse', $range, ( @not ? ( '--not', @not ) : () ), '--' );
    return $code == 0 ? ( RETURN_OK, [ grep { $_ ne '' } split( /\n/, $out ) ] ) : ( RETURN_FAIL, [] );
}

# Usage     : my ($rc, $shas) = local_only('develop', \%opt)
# Purpose   : A branch's commits that no remote-tracking ref holds (git rev-list <branch> --not --remotes).
# Returns   : ($rc, array ref of full commit ids, newest first); RETURN_FAIL and [] for a missing branch.
sub local_only
{
    AAPP::Git::list_only();
    my ( $branch, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'rev-list', "refs/heads/$branch", '--not', '--remotes', '--' );
    return $code == 0 ? ( RETURN_OK, [ grep { $_ ne '' } split( /\n/, $out ) ] ) : ( RETURN_FAIL, [] );
}

# Usage     : my ($rc, $same) = same_tree('develop', 'plan/P160-git', { paths => [...], dir => $wt })
# Purpose   : Whether two commits hold the same files ('paths': those paths only).
# Returns   : ($rc, 1 or 0); RETURN_FAIL for a missing commit.
sub same_tree
{
    AAPP::Git::list_only();
    my ( $first, $second, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'diff', '--quiet', $first, $second, '--', @{ $opt->{paths} // [] } );
    return ( RETURN_OK, 1 ) if $code == 0;
    return ( RETURN_OK, 0 ) if $code == 1;
    return ( RETURN_FAIL, 0 );
}

# Usage     : my ($rc, $trailers) = parse_trailers($message)
# Purpose   : The trailers of a commit message, as git reads them (git interpret-trailers --parse).
# Returns   : ($rc, array ref of 'Key: value' lines).
sub parse_trailers
{
    AAPP::Git::list_only();
    my ($message) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { stdin => $message }, 'interpret-trailers', '--parse' );
    return $code == 0 ? ( RETURN_OK, [ grep { $_ ne '' } split( /\n/, $out ) ] ) : ( RETURN_FAIL, [] );
}

# Usage     : my ($rc, $message) = add_trailers($message, ['Amendment: R12'])
# Purpose   : A commit message with trailers added, as git interpret-trailers writes them.
# Returns   : ($rc, string); RETURN_FAIL and the message unchanged when git refuses.
sub add_trailers
{
    AAPP::Git::list_only();
    my ( $message, $trailers ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { stdin => $message }, 'interpret-trailers', map { ( '--trailer', $_ ) } @{ $trailers // [] } );
    return $code == 0 ? ( RETURN_OK, $out ) : ( RETURN_FAIL, $message );
}

# Usage     : my ($rc) = notes_merge('refs/notes/ai', 'refs/notes/remote/origin/ai', { strategy => 'union', show => 1 })
# Purpose   : Merges another notes ref into a notes ref ('strategy' as git notes merge -s takes; none: git's
#             default, which stops on a conflict for the user to resolve); 'show' lets git write to the terminal.
# Returns   : ($rc, ''); RETURN_FAIL on a conflict or a refused merge.
sub notes_merge
{
    AAPP::Git::list_only();
    my ( $ref, $theirs, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir}, show => $opt->{show} },
        'notes', "--ref=$ref", 'merge', ( defined $opt->{strategy} ? ( '-s', $opt->{strategy} ) : () ), $theirs );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc) = notes_copy('refs/notes/ai', $old, $new, { force => 1, dir => $wt })
# Purpose   : Copies a commit's note under a notes ref onto another commit ('force' replaces one there).
# Returns   : ($rc, ''); RETURN_FAIL when the first commit has no note.
sub notes_copy
{
    AAPP::Git::list_only();
    my ( $ref, $from, $to, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'notes', "--ref=$ref", 'copy', ( $opt->{force} ? '-f' : () ), $from, $to );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc) = notes_add('refs/notes/aapp', $sha, $text, { force => 1, append => 1, dir => $wt })
# Purpose   : Writes a note on a commit under the given notes ref; 'force' replaces a note already there,
#             'append' adds the text to it.
# Returns   : ($rc, ''); RETURN_FAIL when the commit has a note and neither 'force' nor 'append' is given.
sub notes_add
{
    AAPP::Git::list_only();
    my ( $ref, $commit, $text, $opt ) = @_;
    my @how = $opt->{append} ? ('append') : ( 'add', ( $opt->{force} ? '-f' : () ) );
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir}, stdin => $text }, 'notes', "--ref=$ref", @how, '-F', '-', $commit );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc, $blobs) = show_many([':CHANGELOG.md', 'HEAD:README.md'], \%opt)
# Purpose   : The contents of several objects ('<rev>:<path>', ':<path>' for the index) through one git
#             cat-file --batch, read as UTF-8.
# Returns   : ($rc, hash ref: name => text); a name git cannot find is left out.
sub show_many
{
    AAPP::Git::list_only();
    my ( $names, $opt ) = @_;
    my @asked = grep { index( $_, "\n" ) < 0 } @{ $names // [] };
    my %blobs;
    if ( !@asked ) {
        return ( RETURN_OK, \%blobs );
    }
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir}, stdin => join( '', map {"$_\n"} @asked ), raw => 1 }, 'cat-file', '--batch' );
    if ( $code != 0 ) {
        return ( RETURN_FAIL, \%blobs );
    }
    require Encode;
    my $at = 0;
    foreach my $name (@asked) {
        my $nl = index( $out, "\n", $at );
        last if $nl < 0;
        my $header = substr( $out, $at, $nl - $at );
        $at = $nl + 1;
        # '<name> missing' (or ambiguous) carries no content.
        next if $header !~ /\A\S+ \S+ (\d+)\z/;
        my $size = $1;
        $blobs{$name} = Encode::decode( 'UTF-8', substr( $out, $at, $size ) );
        $at += $size + 1;
    }
    return ( RETURN_OK, \%blobs );
}

# Usage     : my ($rc, $missing) = missing_commits(['0a1b2c3', 'deadbee'], \%opt)
# Purpose   : The hashes that name no commit, asked in one git cat-file --batch-check.
# Returns   : ($rc, array ref of hashes, in the order given); RETURN_FAIL and [] when git cannot run.
sub missing_commits
{
    AAPP::Git::list_only();
    my ( $shas, $opt ) = @_;
    my @asked = grep { index( $_, "\n" ) < 0 } @{ $shas // [] };
    if ( !@asked ) {
        return ( RETURN_OK, [] );
    }
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir}, stdin => join( '', map {"$_^{commit}\n"} @asked ) }, 'cat-file', '--batch-check' );
    if ( $code != 0 ) {
        return ( RETURN_FAIL, [] );
    }
    my @answers = split( /\n/, $out );
    my @missing;
    foreach my $i ( 0 .. $#asked ) {
        my $answer = $answers[$i] // 'missing';
        push @missing, $asked[$i] if $answer =~ /missing\z/ || $answer !~ / commit /;
    }
    return ( RETURN_OK, \@missing );
}

# Usage     : my ($rc, $paths) = commit_paths('HEAD', \%opt)
# Purpose   : The paths a commit changes.
# Returns   : ($rc, array ref of paths); RETURN_FAIL and [] for a missing commit.
sub commit_paths
{
    AAPP::Git::list_only();
    my ( $rev, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'log', '-1', '--no-renames', '--name-only', '-z', '--format=', $rev, '--' );
    return $code == 0 ? ( RETURN_OK, [ grep { $_ ne '' && $_ ne "\n" } map { s/\A\n//r } split( /\0/, $out ) ] ) : ( RETURN_FAIL, [] );
}

# Usage     : my ($rc, $paths) = own_paths('HEAD', \%opt)
# Purpose   : The paths a commit changes itself: of a merge, those that differ from every parent; what it
#             brought in is not named. A rename counts as its old and its new path.
# Returns   : ($rc, array ref of paths); RETURN_FAIL and [] for a missing commit.
sub own_paths
{
    AAPP::Git::list_only();
    my ( $rev, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'diff-tree', '--cc', '--root', '-r', '--no-commit-id', '--no-renames', '--name-only', '-z', $rev, '--' );
    return $code == 0 ? ( RETURN_OK, [ grep { $_ ne '' } split( /\0/, $out ) ] ) : ( RETURN_FAIL, [] );
}

# Usage     : my ($rc, $text) = commit_object('HEAD', \%opt)
# Purpose   : A commit object as git stores it (headers, a blank line, the message): git cat-file commit.
# Returns   : ($rc, string); RETURN_FAIL and '' for a missing commit.
sub commit_object
{
    AAPP::Git::list_only();
    my ( $rev, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'cat-file', 'commit', $rev );
    return $code == 0 ? ( RETURN_OK, $out ) : ( RETURN_FAIL, '' );
}

# Usage     : my ($rc, $text) = notes_show('refs/notes/aapp', $sha, \%opt)
# Purpose   : The note on a commit under the given notes ref.
# Returns   : ($rc, string); '' when the commit has no note; RETURN_FAIL for a missing commit.
sub notes_show
{
    AAPP::Git::list_only();
    my ( $ref, $commit, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'log', '-1', '--no-walk', "--notes=$ref", '--format=%N', $commit, '--' );
    if ( $code != 0 ) {
        return ( RETURN_FAIL, '' );
    }
    return ( RETURN_OK, $out =~ s/\s+\z//r );
}

1;
