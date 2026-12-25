package AAPP::T::Core::Cache;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Cache ();
use AAPP::Doc ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/cache.md. Run alone: prove -l t/core/cache.t
# In-process on files in the scratch folder (no repository): documents are read with the parent reader,
# AAPP::Doc, whose every parse goes through AAPP::Doc::from_text.

# Usage     : my $path = scratch_file($self, 'name', $text)
# Purpose   : Writes a UTF-8 text to a file in the scratch folder.
# Returns   : The path.
sub scratch_file
{
    my ( $self, $name, $text ) = @_;
    my $path = "$self->{scratch}/$name";
    open( my $fh, '>:encoding(UTF-8)', $path ) or die "cannot write $path: $!\n";
    print {$fh} $text;
    close($fh);
    return $path;
}

# Usage     : my ($doc, $parsed) = read_counted($path)
# Purpose   : AAPP::Doc->doc_read of a file, counting the parses it made.
# Returns   : The document (dies when the read fails) and the number of parses.
sub read_counted
{
    my ($path) = @_;
    my $parsed = 0;
    my $orig   = \&AAPP::Doc::from_text;
    no warnings 'redefine';
    local *AAPP::Doc::from_text = sub { $parsed++; return $orig->(@_) };
    my ( $rc, $doc ) = AAPP::Doc->doc_read($path);
    die "cannot read $path: $doc\n" if $rc != RETURN_OK;
    return ( $doc, $parsed );
}

sub test_doc_reused_while_text_unchanged
{
    my ($self) = @_;
    my $path = scratch_file( $self, 'a.md', "# A\n\nline\n" );
    my ( $first,  $n1 ) = read_counted($path);
    my ( $second, $n2 ) = read_counted($path);
    $self->eq_or_die( "$n1|$n2",       '1|0',          'the first read parses, the second reuses' );
    $self->eq_or_die( $second->text(), $first->text(), 'the reused document is the same text' );
    return 1;
}

sub test_doc_reparsed_after_outside_change
{
    my ($self) = @_;
    my $path = scratch_file( $self, 'b.md', "# B\n\none\n" );
    read_counted($path);
    scratch_file( $self, 'b.md', "# B\n\ntwo\n" );
    my ( $doc, $n ) = read_counted($path);
    $self->eq_or_die( $n,           1,                'a file changed outside save is parsed again' );
    $self->eq_or_die( $doc->text(), "# B\n\ntwo\n", 'the new text is read' );
    return 1;
}

sub test_doc_copy_isolated
{
    my ($self) = @_;
    my $path = scratch_file( $self, 'c.md', "# C\n" );
    my ($doc) = read_counted($path);
    AAPP::Doc::append( $doc->{blocks}[0], "never saved\n" );
    my ( $again, $n ) = read_counted($path);
    $self->eq_or_die( $again->text(), "# C\n", 'a change in memory does not reach the next read' );
    $self->eq_or_die( $n,             0,       'and the next read still needs no parse' );
    return 1;
}

sub test_save_writes_through
{
    my ($self) = @_;
    my $path = scratch_file( $self, 'd.md', "# D\n" );
    my ($doc) = read_counted($path);
    AAPP::Doc::append( $doc->{blocks}[0], "added\n" );
    my ($rc) = $doc->save();
    $self->eq_or_die( $rc, RETURN_OK, 'the save writes' );
    my ( $again, $n ) = read_counted($path);
    $self->eq_or_die( $n,             0,             'the read after save needs no parse' );
    $self->eq_or_die( $again->text(), "# D\nadded\n", 'and gives the document as written' );
    return 1;
}

sub test_forget_drops_document
{
    my ($self) = @_;
    my $path = scratch_file( $self, 'e.md', "# E\n" );
    read_counted($path);
    AAPP::Cache::forget($path);
    my ( undef, $n ) = read_counted($path);
    $self->eq_or_die( $n, 1, 'after forget the next read parses again' );
    return 1;
}

sub test_file_lines_cached
{
    my ($self) = @_;
    my $path = scratch_file( $self, 'f.txt', "one\ntwo\n" );
    $self->eq_or_die( join( '|', @{ AAPP::Cache::file_lines($path) } ), 'one|two', 'the lines, without newlines' );
    scratch_file( $self, 'f.txt', "three\n" );
    $self->eq_or_die( join( '|', @{ AAPP::Cache::file_lines($path) } ), 'one|two', 'read once until forget' );
    AAPP::Cache::forget($path);
    $self->eq_or_die( join( '|', @{ AAPP::Cache::file_lines($path) } ), 'three', 'forget makes the next read see the change' );
    $self->true_or_die( !defined AAPP::Cache::file_lines("$self->{scratch}/missing.txt"), 'undef for a missing file' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
