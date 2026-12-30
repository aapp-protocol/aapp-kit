package AAPP::T::Core::Git::Index;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/git.md. Run alone: prove -l t/core/git/index.t
# Each test gets its own copy of a repository with one commit of five files; AAPP::Git::Index is called
# in-process and checked against git's own answers.

# Usage     : fixture($self)
# Purpose   : A repository with one commit of a.txt .. e.txt, in the module's fixture directory.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_repo();
    AAPP::Tests::write_text( "$_.txt", "$_\n" ) for qw(a b c d);
    $self->ok_cmd( 'git', 'add', '--', map {"$_.txt"} qw(a b c d) );
    $self->commit_in( '.', 'e.txt', "e\n", 'first' );
    return 1;
}

# Usage     : my @paths = commit_paths($self, 'HEAD')
# Purpose   : The paths a commit changes, from git.
# Returns   : List of paths, sorted.
sub commit_paths
{
    my ( $self, $rev ) = @_;
    my @paths = sort split( /\n/, $self->ok_cmd( 'git', 'show', '--name-only', '--format=', $rev )->{out} );
    return @paths;
}

sub test_commit_lands_paths_and_message
{
    my ($self) = @_;
    require AAPP::Git::Index;
    AAPP::Tests::write_text( $_, "changed\n" ) for qw(a.txt b.txt c.txt);
    my ($rc) = AAPP::Git::Index::stage( [qw(a.txt b.txt c.txt)] );
    $self->eq_or_die( $rc, RETURN_OK, 'staged' );
    my $sha;
    ( $rc, $sha ) = AAPP::Git::Index::commit( "subject line\n\nbody line", { paths => [qw(a.txt b.txt)], hooks => 0 } );
    $self->eq_or_die( $rc, RETURN_OK, 'committed' );
    $self->eq_or_die( $sha, $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r, 'returns the new commit id' );
    $self->eq_or_die( join( ',', commit_paths( $self, 'HEAD' ) ), 'a.txt,b.txt', 'holds exactly the given paths' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'log', '-1', '--format=%B' )->{out} =~ s/\s+\z//r, "subject line\n\nbody line", 'and the message' );
    $self->match_or_die( $self->ok_cmd( 'git', 'diff', '--cached', '--name-only' )->{out}, qr/\Ac\.txt\s*\z/, 'the other staged path stays staged' );
    return 1;
}

sub test_commit_without_hooks
{
    my ($self) = @_;
    require AAPP::Git::Index;
    my $mark = "$self->{scratch}/hook-ran";
    $self->ok_cmd( 'git', 'config', 'core.hooksPath', '.git/hooks' );
    AAPP::Tests::write_text( '.git/hooks/pre-commit', "#!/bin/sh\necho \"\$AAPP_TEST_SEEN\" > '$mark'\necho 'HOOK SAYS NO'\nexit 1\n" );
    chmod( 0755, '.git/hooks/pre-commit' ) or die "chmod: $!";
    AAPP::Tests::write_text( 'a.txt', "changed\n" );
    my ($rc) = AAPP::Git::Index::stage( ['a.txt'] );
    $self->eq_or_die( $rc, RETURN_OK, 'staged' );
    ($rc) = AAPP::Git::Index::commit( 'no hooks', { hooks => 0 } );
    $self->eq_or_die( $rc, RETURN_OK, 'committed with a refusing hook in place' );
    $self->true_or_die( !-e $mark, 'the hook did not run' );
    AAPP::Tests::write_text( 'b.txt', "changed\n" );
    ($rc) = AAPP::Git::Index::stage( ['b.txt'] );
    $self->eq_or_die( $rc, RETURN_OK, 'staged again' );
    ($rc) = AAPP::Git::Index::commit( 'hooks on', { env => { AAPP_TEST_SEEN => 'from env' } } );
    $self->true_or_die( $rc != RETURN_OK && -e $mark, 'with hooks on, the hook runs and refuses' );
    $self->eq_or_die( AAPP::Tests::read_text($mark), "from env\n", 'the hook sees the env given' );
    $self->match_or_die( AAPP::Git::last_error(), qr/HOOK SAYS NO/, 'what the hook printed on stdout is kept for the caller' );
    unlink($mark) or die "unlink: $!";
    my $sha;
    $self->ok_cmd( 'git', 'config', 'commit.gpgsign', 'true' );
    $self->ok_cmd( 'git', 'config', 'gpg.program', '/bin/false' );
    ( $rc, $sha ) = AAPP::Git::Index::commit( 'short id', { hooks => 0, short => 1, sign => 0 } );
    $self->eq_or_die( "$rc $sha", RETURN_OK . ' ' . ( $self->ok_cmd( 'git', 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+\z//r ), 'short returns the short id' );
    ( $rc, $sha ) = AAPP::Git::Index::commit( 'nothing staged', { hooks => 0, sign => 0 } );
    $self->eq_or_die( $rc, RETURN_FAIL, 'nothing to commit fails' );
    ( $rc, $sha ) = AAPP::Git::Index::commit( 'nothing staged', { hooks => 0, sign => 0, nothing_ok => 1, env => { LANG => 'de_DE.UTF-8' } } );
    $self->eq_or_die( "$rc '$sha'", RETURN_OK . " ''", 'with nothing_ok, nothing to commit is done, whatever the locale' );
    my $both = eval { my @r = AAPP::Git::Index::commit( 'both', { hooks => 0, nothing_ok => 1, show => 1 } ); 1 } ? '' : $@;
    $self->match_or_die( $both, qr/'nothing_ok' or 'show', not both/, 'nothing_ok with show dies' );
    AAPP::Tests::write_text( 'd.txt', "id off\n" );
    ($rc) = AAPP::Git::Index::stage( ['d.txt'] );
    ( $rc, $sha ) = AAPP::Git::Index::commit( 'no id asked', { hooks => 0, sign => 0, id => 0 } );
    $self->eq_or_die( "$rc '$sha' " . ( $self->ok_cmd( 'git', 'log', '-1', '--format=%s' )->{out} =~ s/\s+\z//r ), RETURN_OK . " '' no id asked", 'id => 0 commits and returns no id' );
    return 1;
}

sub test_staged_and_changed_paths
{
    my ($self) = @_;
    require AAPP::Git::Index;
    $self->ok_cmd( 'git', 'mv', 'a.txt', 'renamed.txt' );
    $self->ok_cmd( 'git', 'rm', '-q', 'b.txt' );
    AAPP::Tests::write_text( 'c.txt', "staged change\n" );
    $self->ok_cmd( 'git', 'add', 'c.txt' );
    AAPP::Tests::write_text( 'd.txt', "unstaged change\n" );
    unlink('e.txt') or die "unlink: $!";
    AAPP::Tests::write_text( 'new.txt', "untracked\n" );
    my ( $rc, $staged ) = AAPP::Git::Index::staged_paths();
    $self->eq_or_die( "$rc " . join( ',', sort @{$staged} ), RETURN_OK . ' a.txt,b.txt,c.txt,renamed.txt', 'staged paths: the rename both ways, the deletion, the change' );
    my $changed;
    ( $rc, $changed ) = AAPP::Git::Index::changed_paths();
    $self->eq_or_die( "$rc " . join( ',', sort @{$changed} ), RETURN_OK . ' d.txt,e.txt', 'changed paths: the change and the deletion, not the untracked file' );
    my $records;
    ( $rc, $records ) = AAPP::Git::Index::status();
    $self->eq_or_die( $rc, RETURN_OK, 'status answers' );
    my %by_path = map { $_->{path} => $_ } @{$records};
    $self->eq_or_die( "$by_path{'renamed.txt'}{xy} $by_path{'renamed.txt'}{orig}", 'R  a.txt', 'status: a rename names its source' );
    $self->eq_or_die( join( ',', map {"$_=$by_path{$_}{xy}"} qw(b.txt c.txt d.txt e.txt new.txt) ), 'b.txt=D ,c.txt=M ,d.txt= M,e.txt= D,new.txt=??', 'status: each path with its code' );
    ( $rc, $records ) = AAPP::Git::Index::status( { untracked => 0 } );
    $self->true_or_die( !grep( { $_->{path} eq 'new.txt' } @{$records} ), 'status without untracked files' );
    return 1;
}

sub test_diff_text
{
    my ($self) = @_;
    require AAPP::Git::Index;
    AAPP::Tests::write_text( 'a.txt', "staged\n" );
    $self->ok_cmd( 'git', 'add', 'a.txt' );
    AAPP::Tests::write_text( 'b.txt', "unstaged\n" );
    my ( $rc, $diff ) = AAPP::Git::Index::diff_text( { cached => 1, unified => 0 } );
    $self->true_or_die( $rc == RETURN_OK && $diff =~ /^\+staged$/m && $diff !~ /unstaged/, 'cached: the index against HEAD' );
    ( $rc, $diff ) = AAPP::Git::Index::diff_text( {} );
    $self->true_or_die( $diff =~ /^\+unstaged$/m && $diff !~ /^\+staged$/m, 'plain: the work tree against the index' );
    ( $rc, $diff ) = AAPP::Git::Index::diff_text( { against => 'HEAD', paths => ['a.txt'] } );
    $self->true_or_die( $diff =~ /^\+staged$/m && $diff !~ /unstaged/, 'against HEAD, limited to the paths' );
    ( $rc, $diff ) = AAPP::Git::Index::diff_text( { paths => ['c.txt'] } );
    $self->eq_or_die( "$rc '$diff'", RETURN_OK . " ''", 'nothing differs: an empty diff' );
    return 1;
}

sub test_untrack_recursive
{
    my ($self) = @_;
    require AAPP::Git::Index;
    File::Path::make_path('tree/sub');
    AAPP::Tests::write_text( $_, "x\n" ) for qw(tree/one.txt tree/sub/two.txt);
    $self->ok_cmd( 'git', 'add', 'tree' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'a folder' );
    my ($rc) = AAPP::Git::Index::untrack( ['tree'] );
    my ( undef, $yes ) = AAPP::Git::Index::is_tracked('tree/one.txt');
    $self->eq_or_die( "$rc $yes", RETURN_FAIL . ' 1', 'a folder without the option fails, still tracked' );
    ($rc) = AAPP::Git::Index::untrack( [ 'tree', 'none' ], { recursive => 1 } );
    $self->eq_or_die( $rc, RETURN_FAIL, 'a path git does not track fails' );
    ($rc) = AAPP::Git::Index::untrack( [ 'tree', 'none' ], { recursive => 1, missing_ok => 1 } );
    my ( undef, $left ) = AAPP::Git::Index::is_tracked('tree');
    $self->true_or_die( $rc == RETURN_OK && !$left && -f 'tree/one.txt' && -f 'tree/sub/two.txt', 'the folder left the index and stays on disk' );
    my ( undef, $gone ) = AAPP::Git::Index::staged_paths( { paths => ['tree'] } );
    $self->eq_or_die( join( ',', sort @{$gone} ), 'tree/one.txt,tree/sub/two.txt', 'its files are staged as removed' );
    return 1;
}

sub test_index_reads_and_writes
{
    my ($self) = @_;
    require AAPP::Git::Index;
    my ( $rc, $yes ) = AAPP::Git::Index::has_staged();
    $self->eq_or_die( "$rc $yes", RETURN_OK . ' 0', 'nothing staged' );
    ( $rc, $yes ) = AAPP::Git::Index::has_changes();
    $self->eq_or_die( "$rc $yes", RETURN_OK . ' 0', 'a clean tree' );
    AAPP::Tests::write_text( 'loose.txt', "untracked\n" );
    ( undef, $yes ) = AAPP::Git::Index::has_changes();
    my ( undef, $tracked_only ) = AAPP::Git::Index::has_changes( { untracked => 0 } );
    $self->eq_or_die( "$yes $tracked_only", '1 0', 'an untracked file is a change, unless untracked is off' );
    unlink('loose.txt') or die "unlink: $!";
    AAPP::Tests::write_text( 'a.txt', "changed\n" );
    ( undef, $yes ) = AAPP::Git::Index::has_changes( { paths => ['b.txt'] } );
    $self->eq_or_die( $yes, 0, 'a change outside the paths does not count' );
    $self->ok_cmd( 'git', 'add', 'a.txt' );
    ( $rc, $yes ) = AAPP::Git::Index::has_staged();
    $self->eq_or_die( "$rc $yes", RETURN_OK . ' 1', 'something staged' );
    ($rc) = AAPP::Git::Index::unstage( ['a.txt'] );
    $self->true_or_die( $rc == RETURN_OK && AAPP::Tests::read_text('a.txt') eq "changed\n", 'unstaged, the work tree kept' );
    ( undef, $yes ) = AAPP::Git::Index::has_staged();
    $self->eq_or_die( $yes, 0, 'the index is back to HEAD' );
    ($rc) = AAPP::Git::Index::restore_head( ['a.txt'] );
    $self->eq_or_die( "$rc " . AAPP::Tests::read_text('a.txt'), RETURN_OK . " a\n", 'restored as HEAD holds it' );
    my $blob;
    ( $rc, $blob ) = AAPP::Git::Index::hash_file('a.txt');
    $self->eq_or_die( "$rc $blob", RETURN_OK . ' ' . ( $self->ok_cmd( 'git', 'rev-parse', 'HEAD:a.txt' )->{out} =~ s/\s+\z//r ), 'a file\'s blob id' );
    ( $rc, $blob ) = AAPP::Git::Index::hash_file('none.txt');
    $self->eq_or_die( "$rc '$blob'", RETURN_FAIL . " ''", 'a missing file fails' );
    ( $rc, $yes ) = AAPP::Git::Index::is_tracked('a.txt');
    $self->eq_or_die( "$rc $yes", RETURN_OK . ' 1', 'a tracked file' );
    AAPP::Tests::write_text( '.git/info/exclude', "*.ign\n" );
    my ( undef, $ignored ) = AAPP::Git::Index::is_ignored('x.ign');
    ( $rc, $yes ) = AAPP::Git::Index::is_ignored('a.txt');
    $self->eq_or_die( "$ignored $rc $yes", '1 ' . RETURN_OK . ' 0', 'an ignored path, and one that is not' );
    ($rc) = AAPP::Git::Index::untrack( ['c.txt'] );
    ( undef, $yes ) = AAPP::Git::Index::is_tracked('c.txt');
    $self->true_or_die( $rc == RETURN_OK && !$yes && -f 'c.txt', 'untracked, the file kept on disk' );
    $self->ok_cmd( 'git', 'add', 'c.txt' );
    AAPP::Tests::write_text( 'new.txt', "new\n" );
    ( $rc, $yes ) = AAPP::Git::Index::is_tracked('new.txt');
    $self->eq_or_die( "$rc $yes", RETURN_OK . ' 0', 'an untracked file is no failure' );
    my $base = $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
    my $tip  = $self->commit_in( '.', 'b.txt', "two\n", 'tip' );
    my $paths;
    ( $rc, $paths ) = AAPP::Git::Index::diff_paths( $base, $tip );
    $self->eq_or_die( "$rc " . join( ',', @{$paths} ), RETURN_OK . ' b.txt', 'the paths between two commits' );
    my $lines;
    ( $rc, $lines ) = AAPP::Git::Index::changed_lines( $base, $tip );
    $self->eq_or_die( "$rc $lines", RETURN_OK . ' 2', 'lines changed: one deleted, one added' );
    ( $rc, $lines ) = AAPP::Git::Index::changed_lines( $base, $tip, { paths => [ '.', ':(exclude)b.txt' ] } );
    $self->eq_or_die( "$rc $lines", RETURN_OK . ' 0', 'an excluded path does not count' );
    my $sha;
    ( $rc, $sha ) = AAPP::Git::Index::commit_tree( "$tip^{tree}", [$base], "squashed\n" );
    $self->eq_or_die( $rc, RETURN_OK, 'a commit object made' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'log', '-1', '--format=%P %s', $sha )->{out} =~ s/\s+\z//r, "$base squashed", 'with the given parent and message' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r, $tip, 'no branch moved' );
    return 1;
}

sub test_write_tree
{
    my ($self) = @_;
    require AAPP::Git::Index;
    my ( $rc, $tree ) = AAPP::Git::Index::write_tree();
    $self->eq_or_die( "$rc $tree", RETURN_OK . ' ' . ( $self->ok_cmd( 'git', 'rev-parse', 'HEAD^{tree}' )->{out} =~ s/\s+\z//r ), "HEAD's tree with nothing staged" );
    AAPP::Tests::write_text( 'a.txt', "staged\n" );
    $self->ok_cmd( 'git', 'add', 'a.txt' );
    AAPP::Tests::write_text( 'b.txt', "not staged\n" );
    ( $rc, $tree ) = AAPP::Git::Index::write_tree();
    $self->eq_or_die( $rc, RETURN_OK, 'the tree is written' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'show', "$tree:a.txt" )->{out}, "staged\n", 'with what is staged' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'show', "$tree:b.txt" )->{out}, "b\n",      'and nothing else' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'ours' );
    $self->ok_cmd( 'git', 'checkout', '-q', '-f', '-b', 'other', 'HEAD~1' );
    $self->commit_in( '.', 'a.txt', "theirs\n", 'theirs' );
    $self->fail_cmd( 'git', 'merge', '-q', '-' );
    ( $rc, $tree ) = AAPP::Git::Index::write_tree();
    $self->eq_or_die( "$rc '$tree'", RETURN_FAIL . " ''", 'an index with unmerged files has none' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
