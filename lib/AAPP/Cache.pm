package AAPP::Cache;

use strict;
use warnings;
use utf8;
use 5.026;

use Storable ();

# What one aapp call keeps of the files it reads: each document as parsed, reused while its file's text
# is unchanged, and the lines of text files read through file_lines. Core Perl only: no kit module, so
# every module may use it. Callers get copies; nothing here reads a document's lines.

our %docs;
our %files;

# ------------------------------------------------------------------------------
# Parsed documents: reused while the file's text is unchanged
# ------------------------------------------------------------------------------

# Usage     : my $doc = doc_cached($file, $text)
# Purpose   : The document kept for a file when it was kept from this same text: a copy, so a change
#             in memory never reaches the next read.
# Returns   : The copy, or undef when nothing is kept or the text differs.
sub doc_cached
{
    my ( $file, $text ) = @_;
    my $kept = $docs{$file};
    if ( !defined $kept || $kept->{text} ne $text ) {
        return;
    }
    return Storable::dclone( $kept->{doc} );
}

# Usage     : doc_keep($file, $text, $doc)
# Purpose   : Keeps a copy of a document with the text it was read from or saved as.
# Returns   : undef
sub doc_keep
{
    my ( $file, $text, $doc ) = @_;
    $docs{$file} = { text => $text, doc => Storable::dclone($doc) };
    return;
}

# ------------------------------------------------------------------------------
# File lines: read once per call, dropped by forget
# ------------------------------------------------------------------------------

# Usage     : my $lines = file_lines($path)
# Purpose   : The lines of a text file (without newlines), read once per call as UTF-8 and kept until
#             forget($path).
# Returns   : Array ref, or undef when the file does not exist or cannot be read.
sub file_lines
{
    my ($path) = @_;
    if ( exists $files{$path} ) {
        return $files{$path};
    }
    my $fh;
    if ( !-f $path || !open( $fh, '<:encoding(UTF-8)', $path ) ) {
        return;
    }
    my @lines = <$fh>;
    close($fh);
    chomp(@lines);
    $files{$path} = \@lines;
    return \@lines;
}

# Usage     : forget($path)
# Purpose   : Drops a file's kept lines and document after a writer changed it, so the next read sees
#             the change.
# Returns   : undef
sub forget
{
    my ($path) = @_;
    delete $files{$path};
    delete $docs{$path};
    return;
}

# Usage     : forget_all()
# Purpose   : Drops everything kept, as a new call starts.
# Returns   : undef
sub forget_all
{
    %files = ();
    %docs  = ();
    return;
}

1;
