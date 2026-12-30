package AAPP::T::Core::Git::History;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/git.md. Run alone: prove -l t/core/git/history.t
# Each test gets its own copy of a repository with one commit; AAPP::Git::History is called in-process.

# Usage     : fixture($self)
# Purpose   : A repository with one commit, in the module's fixture directory.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_repo();
    $self->commit_in( '.', 'a.txt', "a\n", 'first' );
    return 1;
}

sub test_notes_add
{
    my ($self) = @_;
    require AAPP::Git::History;
    my $ref  = 'refs/notes/aapp-test';
    my $head = $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
    my ( $rc, $text ) = AAPP::Git::History::notes_show( $ref, $head );
    $self->eq_or_die( "$rc '$text'", RETURN_OK . " ''", 'no note yet is an empty answer' );
    ($rc) = AAPP::Git::History::notes_add( $ref, $head, "first note\nsecond line" );
    $self->eq_or_die( $rc, RETURN_OK, 'note added' );
    ( $rc, $text ) = AAPP::Git::History::notes_show( $ref, $head );
    $self->eq_or_die( "$rc $text", RETURN_OK . " first note\nsecond line", 'read back' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'notes', "--ref=$ref", 'show', $head )->{out} =~ s/\s+\z//r, "first note\nsecond line", 'on the given ref' );
    ($rc) = AAPP::Git::History::notes_add( $ref, $head, 'again' );
    $self->eq_or_die( $rc, RETURN_FAIL, 'a second note without force fails' );
    ($rc) = AAPP::Git::History::notes_add( $ref, $head, 'replaced', { force => 1 } );
    ( $rc, $text ) = AAPP::Git::History::notes_show( $ref, $head );
    $self->eq_or_die( "$rc $text", RETURN_OK . ' replaced', 'force replaces it' );
    return 1;
}

sub test_notes_append
{
    my ($self) = @_;
    require AAPP::Git::History;
    my $ref  = 'refs/notes/aapp-test';
    my $head = $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
    my ($rc) = AAPP::Git::History::notes_add( $ref, $head, 'one', { append => 1 } );
    $self->eq_or_die( $rc, RETURN_OK, 'append without a note adds one' );
    ($rc) = AAPP::Git::History::notes_add( $ref, $head, 'two', { append => 1 } );
    $self->eq_or_die( $rc, RETURN_OK, 'append to a note' );
    my $text;
    ( $rc, $text ) = AAPP::Git::History::notes_show( $ref, $head );
    $self->eq_or_die( $text, "one\n\ntwo", 'both texts, in order' );
    my ($added) = AAPP::Git::History::notes_add( 'refs/notes/aapp-other', $head, 'three' );
    ($rc) = AAPP::Git::History::notes_merge( $ref, 'refs/notes/aapp-other', { strategy => 'union' } );
    ( undef, $text ) = AAPP::Git::History::notes_show( $ref, $head );
    $self->eq_or_die( "$added $rc $text", RETURN_OK . ' ' . RETURN_OK . " one\n\ntwo\n\nthree", 'another notes ref merged in by union' );
    return 1;
}

sub test_show_many_and_commit_reads
{
    my ($self) = @_;
    require AAPP::Git::History;
    $self->commit_in( '.', 'b.txt', "bé\n", 'second' );
    AAPP::Tests::write_text( 'a.txt', "staged ä\n" );
    $self->ok_cmd( 'git', 'add', 'a.txt' );
    my ( $rc, $blobs ) = AAPP::Git::History::show_many( [ ':a.txt', 'HEAD:a.txt', 'HEAD:b.txt', 'HEAD:none.txt', ':none.txt' ] );
    $self->eq_or_die( $rc, RETURN_OK, 'show_many answers' );
    $self->eq_or_die( join( '|', map {"$_=$blobs->{$_}"} sort keys %{$blobs} ), ":a.txt=staged ä\n|HEAD:a.txt=a\n|HEAD:b.txt=bé\n", 'the index and committed texts, as UTF-8; missing names left out' );
    my $paths;
    ( $rc, $paths ) = AAPP::Git::History::commit_paths('HEAD');
    $self->eq_or_die( "$rc " . join( ',', @{$paths} ), RETURN_OK . ' b.txt', 'the paths a commit changes' );
    ( $rc, $paths ) = AAPP::Git::History::commit_paths('none');
    $self->eq_or_die( $rc, RETURN_FAIL, 'a missing commit fails' );
    my $object;
    ( $rc, $object ) = AAPP::Git::History::commit_object('HEAD');
    $self->match_or_die( $object, qr/\Atree [0-9a-f]+\n.*\n\nsecond\n\z/s, 'the commit object: headers, a blank line, the message' );
    my $head = $self->ok_cmd( 'git', 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+\z//r;
    my $tree = $self->ok_cmd( 'git', 'rev-parse', 'HEAD^{tree}' )->{out} =~ s/\s+\z//r;
    my $missing;
    ( $rc, $missing ) = AAPP::Git::History::missing_commits( [ $head, '0000000', $tree ] );
    $self->eq_or_die( "$rc " . join( ',', @{$missing} ), RETURN_OK . " 0000000,$tree", 'the hashes that name no commit, a tree among them' );
    return 1;
}

sub test_log_reads
{
    my ($self) = @_;
    require AAPP::Git::History;
    my $first = $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
    $self->commit_in( '.', 'b.txt', "b\n", "second\n\nbody\n\nAmendment: R7" );
    my $third = $self->commit_in( '.', 'c.txt', "c\n", 'third' );
    my ( $rc, $text ) = AAPP::Git::History::message('HEAD~1');
    $self->eq_or_die( "$rc $text", RETURN_OK . " second\n\nbody\n\nAmendment: R7", 'a full message' );
    my $lines;
    ( $rc, $lines ) = AAPP::Git::History::log_lines( { range => "$first..HEAD", format => '%s', reverse => 1 } );
    $self->eq_or_die( join( ',', @{$lines} ), 'second,third', 'one line per commit, oldest first' );
    ( $rc, $lines ) = AAPP::Git::History::log_lines( { range => "$first..HEAD", format => '%s', grep => '^Amendment: R7$' } );
    $self->eq_or_die( join( ',', @{$lines} ), 'second', 'grep on the message' );
    ( $rc, $lines ) = AAPP::Git::History::log_lines( { format => '%s', paths => ['c.txt'] } );
    $self->eq_or_die( join( ',', @{$lines} ), 'third', 'limited to paths' );
    ( $rc, $lines ) = AAPP::Git::History::log_lines( { revs => [ $third, $first ], no_walk => 1, format => '%s' } );
    $self->eq_or_die( join( ',', @{$lines} ), 'third,first', 'no_walk: the commits given, in their order, no history walked' );
    ( $rc, $lines ) = AAPP::Git::History::log_lines( { format => 'commit %ad', date => 'short', patch => 1, max => 1, paths => ['c.txt'] } );
    $self->true_or_die( $lines->[0] =~ /\Acommit \d{4}-\d\d-\d\d\z/ && ( grep { $_ eq '+c' } @{$lines} ) && !grep { $_ eq ' c' } @{$lines},
        'with patch and date: the commit line, then its added lines and no context', join( '|', @{$lines} ) );
    my $n;
    ( $rc, $n ) = AAPP::Git::History::count("$first..HEAD");
    $self->eq_or_die( "$rc $n", RETURN_OK . ' 2', 'count' );
    my $counts;
    ( $rc, $counts ) = AAPP::Git::History::ahead_behind( 'HEAD', $first );
    $self->eq_or_die( "$rc @{$counts}", RETURN_OK . ' 2 0', 'ahead and behind' );
    my $revs;
    ( $rc, $revs ) = AAPP::Git::History::revs("$first..HEAD");
    $self->eq_or_die( "$rc $revs->[1]", RETURN_OK . " $third", 'revs, oldest first' );
    my $same;
    ( $rc, $same ) = AAPP::Git::History::same_tree( 'HEAD', 'HEAD~1' );
    $self->eq_or_die( "$rc $same", RETURN_OK . ' 0', 'different trees' );
    ( $rc, $same ) = AAPP::Git::History::same_tree( 'HEAD', 'HEAD~1', { paths => ['b.txt'] } );
    $self->eq_or_die( "$rc $same", RETURN_OK . ' 1', 'the same for the paths given' );
    $self->ok_cmd( 'git', '-c', 'core.hooksPath=/dev/null', 'commit', '-q', '--allow-empty', '-m', 'empty' );
    ( $rc, $same ) = AAPP::Git::History::same_tree( 'HEAD', 'HEAD~1' );
    $self->eq_or_die( "$rc $same", RETURN_OK . ' 1', 'the same tree' );
    my $trailers;
    ( $rc, $trailers ) = AAPP::Git::History::parse_trailers("subject\n\nbody\n\nAI-Agent: Claude\nAmendment: R7\n");
    $self->eq_or_die( "$rc " . join( '|', @{$trailers} ), RETURN_OK . ' AI-Agent: Claude|Amendment: R7', 'the trailers, as git reads them' );
    my $added;
    ( $rc, $added ) = AAPP::Git::History::add_trailers( "subject\n\nbody\n\nAI-Agent: Claude\n", ['Amendment: R9'] );
    $self->eq_or_die( "$rc $added", RETURN_OK . " subject\n\nbody\n\nAI-Agent: Claude\nAmendment: R9\n", 'a trailer added to the trailer block' );
    my ($ok) = AAPP::Git::History::notes_add( 'refs/notes/aapp-test', $first, 'carried' );
    ($rc) = AAPP::Git::History::notes_copy( 'refs/notes/aapp-test', $first, $third );
    ( undef, $text ) = AAPP::Git::History::notes_show( 'refs/notes/aapp-test', $third );
    $self->eq_or_die( "$ok $rc $text", RETURN_OK . ' ' . RETURN_OK . ' carried', 'a note copied onto another commit' );
    ($rc) = AAPP::Git::History::notes_copy( 'refs/notes/aapp-test', $third, $first );
    $self->eq_or_die( $rc, RETURN_FAIL, 'onto a commit that has a note, without force, fails' );
    return 1;
}

sub test_local_only
{
    my ($self) = @_;
    require AAPP::Git::History;
    require AAPP::Git::Refs;
    my ( undef, $branch ) = AAPP::Git::Refs::current_branch();
    my ( $rc, $shas ) = AAPP::Git::History::local_only($branch);
    $self->eq_or_die( "$rc " . scalar( @{$shas} ), RETURN_OK . ' 1', 'without a remote every commit is local only' );
    $self->ok_cmd( 'git', 'update-ref', "refs/remotes/origin/$branch", 'HEAD' );
    my $second = $self->commit_in( '.', 'b.txt', "b\n", 'second' );
    ( $rc, $shas ) = AAPP::Git::History::local_only($branch);
    $self->eq_or_die( join( ' ', @{$shas} ), $second, 'only the commit no remote-tracking ref holds' );
    ( $rc, $shas ) = AAPP::Git::History::local_only('no-such-branch');
    $self->eq_or_die( "$rc " . scalar( @{$shas} ), RETURN_FAIL . ' 0', 'a missing branch is a failure' );
    return 1;
}

sub test_merge_own_files
{
    my ($self) = @_;
    require AAPP::Git::History;
    my $own = sub { my ( $rc, $paths ) = AAPP::Git::History::own_paths( $_[0] ); return "$rc " . join( ',', sort @{$paths} ); };
    $self->eq_or_die( $own->('HEAD'), RETURN_OK . ' a.txt', 'a first commit: its files' );
    $self->ok_cmd( 'git', 'checkout', '-q', '-b', 'side' );
    $self->ok_cmd( 'git', 'mv', 'a.txt', 'new b.txt' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'renamed' );
    $self->eq_or_die( $own->('HEAD'), RETURN_OK . ' a.txt,new b.txt', 'a rename: both paths' );
    $self->ok_cmd( 'git', 'checkout', '-q', '-' );
    my $before = $self->commit_in( '.', 'c.txt', "c\n", 'on the parent' );
    $self->ok_cmd( 'git', 'merge', '-q', '-m', 'clean', 'side' );
    $self->eq_or_die( $own->('HEAD'), RETURN_OK . ' ', 'a clean merge: none' );
    $self->ok_cmd( 'git', 'reset', '-q', '--hard', $before );
    $self->ok_cmd( 'git', 'merge', '-q', '--no-commit', 'side' );
    AAPP::Tests::write_text( 'c.txt', "changed in the merge\n" );
    AAPP::Tests::write_text( 'd.txt', "new in the merge\n" );
    $self->ok_cmd( 'git', 'add', 'c.txt', 'd.txt' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'with changes of its own' );
    $self->eq_or_die( $own->('HEAD'), RETURN_OK . ' c.txt,d.txt', 'a merge with changes of its own: those' );
    $self->eq_or_die( $own->( 'dead' x 10 ), RETURN_FAIL . ' ', 'a missing commit is a failure' );
    my ( $rc, $shas ) = AAPP::Git::History::revs( 'HEAD', { not => ['side'] } );
    $self->eq_or_die( "$rc " . scalar( @{$shas} ), RETURN_OK . ' 2', "revs with 'not' leaves out what the side holds" );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
