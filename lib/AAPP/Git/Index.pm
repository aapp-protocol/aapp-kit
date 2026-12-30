package AAPP::Git::Index;

use strict;
use warnings;
use utf8;
use 5.026;

use Exporter qw(import);
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Git ();

# The work tree and the index: file states, staging and commits. Contract: lib/docs/core/git.md.

our @EXPORT_OK = qw(status staged_paths changed_paths changed_lines diff_text diff_paths hash_file has_changes has_staged is_tracked is_ignored stage unstage
    untrack restore_head commit commit_tree write_tree);

# What 'untracked' may ask of git status.
my %UNTRACKED = ( all => 'all', normal => 'normal', no => 'no', 0 => 'no' );

# Usage     : my @paths = nul_list($text)
# Purpose   : The paths of a -z listing.
# Returns   : List of paths.
sub nul_list
{
    my ($text) = @_;
    return grep { $_ ne '' } split( /\0/, $text );
}

# Usage     : my ($rc, $records) = status({ untracked => 'all', ignored => 1, paths => [...], dir => $wt })
# Purpose   : The state of each changed path, from one git status --porcelain=v1 -z. 'untracked' is
#             'normal' (git's default), 'all' or 0; 'ignored' lists ignored files too.
# Returns   : ($rc, array ref of { xy, path, orig }): 'orig' the source of a rename or copy, else ''.
sub status
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my $untracked = $UNTRACKED{ $opt->{untracked} // 'normal' } // 'normal';
    my @args      = ( 'status', '--porcelain=v1', '-z', "--untracked-files=$untracked" );
    push @args, '--ignored' if $opt->{ignored};
    push @args, '--', @{ $opt->{paths} } if $opt->{paths};
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, @args );
    if ( $code != 0 ) {
        return ( RETURN_FAIL, [] );
    }
    my @fields = split( /\0/, $out );
    my @records;
    while (@fields) {
        my $entry = shift @fields;
        next if length($entry) < 4;
        my %r = ( xy => substr( $entry, 0, 2 ), path => substr( $entry, 3 ), orig => '' );
        # A rename or copy is followed by its source path.
        $r{orig} = shift(@fields) // '' if $r{xy} =~ /[RC]/;
        push @records, \%r;
    }
    return ( RETURN_OK, \@records );
}

# Usage     : my ($rc, $paths) = staged_paths({ paths => [...], dir => $wt })
# Purpose   : The paths the index changes against HEAD, from one git diff --cached; a rename counts as
#             its old and its new path.
# Returns   : ($rc, array ref of paths).
sub staged_paths
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'diff', '--cached', '--name-only', '--no-renames', '-z', '--', @{ $opt->{paths} // [] } );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, $code == 0 ? [ nul_list($out) ] : [] );
}

# Usage     : my ($rc, $paths) = changed_paths({ paths => [...], dir => $wt })
# Purpose   : The tracked paths the work tree changes against the index, deletions included, from one
#             git diff.
# Returns   : ($rc, array ref of paths).
sub changed_paths
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'diff', '--name-only', '--no-renames', '-z', '--', @{ $opt->{paths} // [] } );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, $code == 0 ? [ nul_list($out) ] : [] );
}

# Usage     : my ($rc, $diff) = diff_text({ cached => 1, against => 'HEAD', unified => 0, paths => [...], dir => $wt })
# Purpose   : A diff as text: the index against HEAD ('cached'), or the work tree against the index or
#             against a revision ('against'); 'unified' context lines; 'paths' limits it.
# Returns   : ($rc, string); '' when nothing differs.
sub diff_text
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my @args = ('diff');
    push @args, '--cached' if $opt->{cached};
    push @args, "-U$opt->{unified}" if defined $opt->{unified};
    push @args, $opt->{against} if defined $opt->{against};
    push @args, '--', @{ $opt->{paths} // [] };
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, @args );
    return $code == 0 ? ( RETURN_OK, $out ) : ( RETURN_FAIL, '' );
}

# Usage     : my ($rc) = stage(['a.txt', 'gone.txt'], { all => 1, update => 1, dir => $wt })
# Purpose   : Stages the paths (a deleted one as deleted); 'all' stages every change of the work tree,
#             'update' every change of tracked files.
# Returns   : ($rc, '').
sub stage
{
    AAPP::Git::list_only();
    my ( $paths, $opt ) = @_;
    my @args = ('add');
    push @args, '-A' if $opt->{all};
    push @args, '-u' if $opt->{update};
    push @args, '--', @{ $paths // [] };
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, @args );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc, $yes) = has_changes({ paths => [...], untracked => 0, dir => $wt })
# Purpose   : Whether the work tree or the index holds any change (status takes the same options).
# Returns   : ($rc, 1 or 0); RETURN_FAIL and 0 when git cannot read the state.
sub has_changes
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my ( $rc, $records ) = status($opt);
    return ( $rc, @{$records} ? 1 : 0 );
}

# Usage     : my ($rc, $yes) = has_staged({ paths => [...], dir => $wt })
# Purpose   : Whether the index differs from HEAD.
# Returns   : ($rc, 1 or 0).
sub has_staged
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'diff', '--cached', '--quiet', '--', @{ $opt->{paths} // [] } );
    return ( RETURN_OK, 1 ) if $code == 1;
    return ( RETURN_OK, 0 ) if $code == 0;
    return ( RETURN_FAIL, 0 );
}

# Usage     : my ($rc) = unstage(['current/P12-x.md'], \%opt)
# Purpose   : Drops paths from the index back to HEAD, the work tree kept (no paths: the whole index).
# Returns   : ($rc, '').
sub unstage
{
    AAPP::Git::list_only();
    my ( $paths, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'reset', '-q', ( @{ $paths // [] } ? ( '--', @{$paths} ) : () ) );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc) = untrack(['ISSUES.md'], { recursive => 1, missing_ok => 1, dir => $wt })
# Purpose   : Stops tracking paths (git rm --cached): the files stay on disk. 'recursive' takes a folder
#             with all it holds, else a folder fails; 'missing_ok' passes over a path git does not track.
# Returns   : ($rc, '').
sub untrack
{
    AAPP::Git::list_only();
    my ( $paths, $opt ) = @_;
    my @args = ( 'rm', '-q', '--cached', ( $opt->{recursive} ? ('-r') : () ), ( $opt->{missing_ok} ? ('--ignore-unmatch') : () ) );
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, @args, '--', @{$paths} );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc) = restore_head(['current/P12-x.md'], \%opt)
# Purpose   : Puts paths back as HEAD holds them, in the index and the work tree.
# Returns   : ($rc, '').
sub restore_head
{
    AAPP::Git::list_only();
    my ( $paths, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'checkout', '-q', 'HEAD', '--', @{$paths} );
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc, $yes) = is_tracked('lib/AAPP/Git.pm', \%opt)
# Purpose   : Whether git tracks a path (it is in the index).
# Returns   : ($rc, 1 or 0).
sub is_tracked
{
    AAPP::Git::list_only();
    my ( $path, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'ls-files', '--error-unmatch', '--', $path );
    return ( RETURN_OK, $code == 0 ? 1 : 0 );
}

# Usage     : my ($rc, $yes) = is_ignored('ISSUES.md', { dir => $plans })
# Purpose   : Whether git ignores a path (git check-ignore).
# Returns   : ($rc, 1 or 0); RETURN_FAIL and 0 when git cannot tell (outside a repository).
sub is_ignored
{
    AAPP::Git::list_only();
    my ( $path, $opt ) = @_;
    my ($code) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'check-ignore', '-q', '--', $path );
    return $code > 1 ? ( RETURN_FAIL, 0 ) : ( RETURN_OK, $code == 0 ? 1 : 0 );
}

# Usage     : my ($rc, $n) = changed_lines($from, $to, { paths => ['.', ':(exclude)CHANGELOG.md'], dir => $wt })
# Purpose   : How many lines change between two commits, added plus deleted (binary files count none);
#             'paths' takes git pathspecs, exclusions included.
# Returns   : ($rc, number); RETURN_FAIL and 0 for a missing commit.
sub changed_lines
{
    AAPP::Git::list_only();
    my ( $from, $to, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'diff', '--numstat', $from, $to, '--', @{ $opt->{paths} // [] } );
    if ( $code != 0 ) {
        return ( RETURN_FAIL, 0 );
    }
    my $lines = 0;
    foreach my $row ( split( /\n/, $out ) ) {
        my ( $add, $del ) = split( /\t/, $row );
        $lines += ( $add // '' ) =~ /\A[0-9]+\z/ ? $add : 0;
        $lines += ( $del // '' ) =~ /\A[0-9]+\z/ ? $del : 0;
    }
    return ( RETURN_OK, $lines );
}

# Usage     : my ($rc, $sha) = hash_file('.plans/pickup.md', \%opt)
# Purpose   : The blob id git gives a file's content (git hash-object), nothing written: a fingerprint.
# Returns   : ($rc, string); RETURN_FAIL and '' when the file cannot be read.
sub hash_file
{
    AAPP::Git::list_only();
    my ( $path, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'hash-object', '--', $path );
    return $code == 0 ? ( RETURN_OK, $out =~ s/\s+\z//r ) : ( RETURN_FAIL, '' );
}

# Usage     : my ($rc, $paths) = diff_paths($from, $to, \%opt)
# Purpose   : The paths that differ between two commits.
# Returns   : ($rc, array ref of paths); RETURN_FAIL for a missing commit.
sub diff_paths
{
    AAPP::Git::list_only();
    my ( $from, $to, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'diff', '--name-only', '-z', $from, $to, '--' );
    return $code == 0 ? ( RETURN_OK, [ nul_list($out) ] ) : ( RETURN_FAIL, [] );
}

# Usage     : my ($rc, $sha) = write_tree(\%opt)
# Purpose   : The tree object of the index as it is; in a hook, of the index git commits.
# Returns   : ($rc, string); RETURN_FAIL and '' for an index with unmerged files.
sub write_tree
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'write-tree' );
    return $code == 0 ? ( RETURN_OK, $out =~ s/\s+\z//r ) : ( RETURN_FAIL, '' );
}

# Usage     : my ($rc, $sha) = commit_tree("$tip^{tree}", [$base], $message, { sign => 1, dir => $wt })
# Purpose   : A commit object of a tree with the given parents and message, no branch moved ('sign'
#             signs it).
# Returns   : ($rc, string): the new commit id.
sub commit_tree
{
    AAPP::Git::list_only();
    my ( $tree, $parents, $message, $opt ) = @_;
    my @args = ( 'commit-tree', ( $opt->{sign} ? '-S' : () ), $tree, map { ( '-p', $_ ) } @{ $parents // [] } );
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $opt->{dir}, stdin => $message }, @args, '-F', '-' );
    return $code == 0 ? ( RETURN_OK, $out =~ s/\s+\z//r ) : ( RETURN_FAIL, '' );
}

# Usage     : my ($rc, $sha) = commit($message, { paths => [...], hooks => 0, amend => 1, show => 1, env => {...},
#                                                short => 1, dir => $wt })
# Purpose   : Commits the index ('paths': only those paths), with the message as given. 'hooks => 0'
#             runs no hook; 'show' lets git and its hooks write to the terminal; 'env' is added to the
#             commit's environment (its hooks read it); 'sign => 0' commits unsigned whatever
#             commit.gpgsign says (a local audit trail); 'nothing_ok' takes nothing to commit as done,
#             with no extra question to git; 'id => 0' skips asking for the new commit's id (a caller
#             that does not use it saves a git process). A refused commit keeps all git and its hooks
#             said (the pre-commit hook writes its refusals to stdout) for last_error.
# Returns   : ($rc, string): the new commit id ('short': its short form), '' when 'nothing_ok' found
#             nothing to commit or 'id => 0'; RETURN_FAIL and '' when git or a hook refuses.
sub commit
{
    AAPP::Git::list_only();
    my ( $message, $opt ) = @_;
    # 'show' hands git's words to the terminal, so 'nothing_ok' could never read them.
    die "AAPP: Git::Index::commit takes 'nothing_ok' or 'show', not both\n" if $opt->{nothing_ok} && $opt->{show};
    my @args = ( 'commit', ( $opt->{show} ? () : ('-q') ), '-F', '-' );
    push @args, '--amend' if $opt->{amend};
    push @args, '--', @{ $opt->{paths} } if $opt->{paths};
    # 'nothing_ok' reads git's answer in English, the one way it tells "nothing to commit" apart.
    my %env = ( %{ $opt->{env} // {} }, ( $opt->{nothing_ok} ? ( LC_ALL => 'C' ) : () ) );
    my %run = ( dir => $opt->{dir}, stdin => $message, hooks => $opt->{hooks}, show => $opt->{show}, env => \%env,
        ( defined $opt->{sign} && !$opt->{sign} ? ( config => { 'commit.gpgsign' => 'false' } ) : () ) );
    my ( $code, $out, $err ) = AAPP::Git::run_git( \%run, @args );
    if ( $code != 0 && $opt->{nothing_ok} && "$out$err" =~ /^(?:nothing to commit|nothing added to commit|no changes added to commit)/m ) {
        return ( RETURN_OK, '' );
    }
    if ( $code != 0 ) {
        AAPP::Git::set_error( join( '', $out, $err ) =~ s/\s+\z//r ) if !$opt->{show};
        return ( RETURN_FAIL, '' );
    }
    return ( RETURN_OK, '' ) if exists $opt->{id} && !$opt->{id};
    my ( $rev_code, $sha ) = AAPP::Git::run_git( { dir => $opt->{dir} }, 'rev-parse', ( $opt->{short} ? ('--short') : () ), 'HEAD' );
    return $rev_code == 0 ? ( RETURN_OK, $sha =~ s/\s+\z//r ) : ( RETURN_FAIL, '' );
}

1;
