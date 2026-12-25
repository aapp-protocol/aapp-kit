package AAPP::Ledger;

use strict;
use warnings;
use utf8;
use 5.026;

use Encode ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Cache ();
use AAPP::Lease ();
use AAPP::State ();
use AAPP::Text ();

# The ledger base (P-166): the rows of a Markdown table under a heading, and the list lines of a
# section, read and written one per call. Plain Perl over the built-in open, no AAPP::Doc layer. It
# knows no ledger type, no path, no column name and no line format: the type modules (AAPP::Ledger::*)
# do. Every write leases the file in the 'ledgers' domain (AAPP::Lease), applies its one change to a
# fresh read and stamps the lease; reads never lease.

# A table's separator line: '| :--- | ---: |'.
my $SEPARATOR = qr/^\s*\|(?:\s*:?-+:?\s*\|)+\s*$/;

# A heading line and its text.
my $HEADING = qr/^#{1,6}\s+(.*?)\s*$/;

# A list line of a section.
my $LIST_LINE = qr/^\s*- /;

# ------------------------------------------------------------------------------
# Reading
# ------------------------------------------------------------------------------

# Usage     : my @rows = rows($file, $heading)
# Purpose   : The rows of the table under a heading (the file's only table when the heading is undef),
#             each a hash by header name, in file order. A missing cell is ''.
# Returns   : The list of hashes; dies on an I/O error, a missing table or a malformed row.
sub rows
{
    my ( $file, $heading ) = @_;
    my @rows;
    each_row( $file, $heading, sub { push @rows, $_[0]; return 1 } );
    return @rows;
}

# Usage     : each_row($file, $heading, sub { my ($row) = @_; ...; return 1 })
# Purpose   : The rows of the table under a heading, one at a time, in file order; the sub returns false
#             to stop.
# Returns   : The number of rows the sub was given; dies as rows does.
sub each_row
{
    my ( $file, $heading, $code ) = @_;
    my ($lines) = _read($file);
    my $t = _table( $lines, $heading, $file );
    my $n = 0;
    foreach my $i ( $t->{first} .. $t->{end} - 1 ) {
        $n++;
        last if !$code->( _row_hash( $t->{columns}, $lines->[$i], $file ) );
    }
    return $n;
}

# Usage     : my @rows = find($file, $heading, 'Plan ID', 'P-12')
# Purpose   : The rows whose cell in a column equals a value, compared as cell_text (backticks and a
#             link's markup taken off).
# Returns   : The list of hashes; dies when the table lacks the column, and as rows does.
sub find
{
    my ( $file, $heading, $name, $value ) = @_;
    my ($lines) = _read($file);
    my $t = _table( $lines, $heading, $file );
    column( $lines->[ $t->{header} ], $name );
    return grep { cell_text( $_->{$name} ) eq $value } map { _row_hash( $t->{columns}, $lines->[$_], $file ) } $t->{first} .. $t->{end} - 1;
}

# Usage     : my $i = column($header_line, 'Plan ID')
# Purpose   : The position of a column in a table's header line, counted from 0.
# Returns   : The position; dies when the header lacks the column.
sub column
{
    my ( $header, $name ) = @_;
    my @names = _cells($header);
    foreach my $i ( 0 .. $#names ) {
        return $i if $names[$i] eq $name;
    }
    die "AAPP: the table has no column '$name' (columns: " . join( ', ', @names ) . ").\n";
}

# Usage     : my $text = cell_text('[`P12-x.md`](P12-x.md)')
# Purpose   : A cell's text: a link's text in place of the link, backticks taken off.
# Returns   : The text.
sub cell_text
{
    my ($cell) = @_;
    return ( $cell // '' ) =~ s/\[([^\]]*)\]\([^)]*\)/$1/gr =~ tr/`//dr;
}

# Usage     : my $target = cell_link('[`P12-x.md`](P12-x.md)')
# Purpose   : The target of the first link in a cell.
# Returns   : The target, or undef when the cell holds no link.
sub cell_link
{
    my ($cell) = @_;
    return ( $cell // '' ) =~ /\[[^\]]*\]\(([^)]*)\)/ ? $1 : undef;
}

# Usage     : my $cell = cell_render('a | b')
# Purpose   : A cell as a row writes it: every '|' not escaped yet escaped as '\|'.
# Returns   : The text.
sub cell_render
{
    my ($text) = @_;
    return ( $text // '' ) =~ s/(?<!\\)\|/\\|/gr;
}

# Usage     : my @lines = lines($file, $heading)
# Purpose   : The list lines ('- …') of the section under a heading, up to the next heading, in file
#             order, as text.
# Returns   : The lines; dies on an I/O error or a missing heading.
sub lines
{
    my ( $file, $heading ) = @_;
    my ($lines) = _read($file);
    my ( $from, $to ) = _section( $lines, $heading, $file );
    return grep { $_ =~ $LIST_LINE } @{$lines}[ $from .. $to - 1 ];
}

# ------------------------------------------------------------------------------
# Writing: one row or one line per call, under the file's lease
# ------------------------------------------------------------------------------

# Usage     : my ( $rc, $message ) = append($file, $heading, { '#' => '#12', Status => 'Open' })
# Purpose   : Adds a row at the end of the table, its cells in header order. When the table ends the
#             file the row is appended with one print; otherwise the file is rewritten.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message) when the lease is refused; dies on an I/O error,
#             a missing table or a cell naming no column.
sub append
{
    my ( $file, $heading, $cells ) = @_;
    return _leased(
        $file,
        sub {
            my ( $lines, $ends_nl ) = @_;
            my $t   = _table( $lines, $heading, $file );
            my $row = _render( $t->{columns}, $cells );
            if ( $t->{end} == @{$lines} ) {
                _append_line( $file, $ends_nl ? $row : "\n$row" );
                return;
            }
            splice( @{$lines}, $t->{end}, 0, $row );
            return $lines;
        }
    );
}

# Usage     : my ( $rc, $message ) = replace($file, $heading, $row, { Status => 'Closed' })
# Purpose   : Rewrites the first row whose cells equal $row's (a hash rows or find gave) with the cells
#             given; the cells not given keep their text.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message) when the lease is refused; dies when no row
#             matches, and as append does.
sub replace
{
    my ( $file, $heading, $row, $cells ) = @_;
    return _leased(
        $file,
        sub {
            my ($lines) = @_;
            my $t = _table( $lines, $heading, $file );
            my $i = _row_index( $lines, $t, $row, $file );
            $lines->[$i] = _render( $t->{columns}, { %{ _row_hash( $t->{columns}, $lines->[$i], $file ) }, %{$cells} } );
            return $lines;
        }
    );
}

# Usage     : my ( $rc, $message ) = remove($file, $heading, $row)
# Purpose   : Takes out the first row whose cells equal $row's (a hash rows or find gave).
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message) when the lease is refused; dies when no row
#             matches, and as append does.
sub remove
{
    my ( $file, $heading, $row ) = @_;
    return _leased(
        $file,
        sub {
            my ($lines) = @_;
            my $t = _table( $lines, $heading, $file );
            splice( @{$lines}, _row_index( $lines, $t, $row, $file ), 1 );
            return $lines;
        }
    );
}

# Usage     : my ( $rc, $message ) = column_add($file, $heading, 'Branch')
# Purpose   : Adds a last column to the table: its name to the header, ':---' to the separator, an
#             empty cell to each row; no other line changes.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message) when the lease is refused; dies when the table
#             has the column already, and as append does.
sub column_add
{
    my ( $file, $heading, $name ) = @_;
    return _leased(
        $file,
        sub {
            my ($lines) = @_;
            my $t = _table( $lines, $heading, $file );
            die "AAPP: the table in $file has a column '$name' already.\n" if grep { $_ eq $name } @{ $t->{columns} };
            $lines->[ $t->{header} ] =~ s/\s+$//;
            $lines->[ $t->{header} ] .= ' ' . cell_render($name) . ' |';
            $lines->[ $t->{header} + 1 ] =~ s/\s+$//;
            $lines->[ $t->{header} + 1 ] .= ' :--- |';
            foreach my $i ( $t->{first} .. $t->{end} - 1 ) {
                $lines->[$i] =~ s/\s+$//;
                $lines->[$i] .= '  |';
            }
            return $lines;
        }
    );
}

# Usage     : my ( $rc, $message ) = line_add($file, $heading, $text [, sub { $_[0] =~ /#12 / }])
# Purpose   : Adds a list line to the section under a heading: just before the first list line the sub
#             matches, else after the section's last list line, else right under the heading.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message) when the lease is refused; dies on an I/O error
#             or a missing heading.
sub line_add
{
    my ( $file, $heading, $text, $before ) = @_;
    return _leased(
        $file,
        sub {
            my ($lines) = @_;
            my ( $from, $to ) = _section( $lines, $heading, $file );
            my @list = grep { $lines->[$_] =~ $LIST_LINE } $from .. $to - 1;
            my ($at) = $before ? grep { $before->( $lines->[$_] ) } @list : ();
            $at //= @list ? $list[-1] + 1 : $from;
            splice( @{$lines}, $at, 0, $text );
            return $lines;
        }
    );
}

# Usage     : my ( $rc, $message ) = line_replace($file, $heading, sub { $_[0] =~ /#12 / }, $text)
# Purpose   : Rewrites the first list line of the section the sub matches.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message) when the lease is refused; dies when no line
#             matches, and as line_add does.
sub line_replace
{
    my ( $file, $heading, $match, $text ) = @_;
    return _leased(
        $file,
        sub {
            my ($lines) = @_;
            $lines->[ _line_index( $lines, $heading, $match, $file ) ] = $text;
            return $lines;
        }
    );
}

# Usage     : my ( $rc, $message ) = line_remove($file, $heading, sub { $_[0] =~ /#12 / })
# Purpose   : Takes out the first list line of the section the sub matches.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message) when the lease is refused; dies when no line
#             matches, and as line_add does.
sub line_remove
{
    my ( $file, $heading, $match ) = @_;
    return _leased(
        $file,
        sub {
            my ($lines) = @_;
            splice( @{$lines}, _line_index( $lines, $heading, $match, $file ), 1 );
            return $lines;
        }
    );
}

# Usage     : my ( $rc, $message ) = rewrite($file, sub { my ($lines) = @_; ...; return \@new })
# Purpose   : A change of a ledger file that is no row or line of its kind (a link rewritten across
#             rows, an id renamed, a section reset), under the file's lease on a fresh read: the code
#             gets the lines and returns the lines to write, or undef to write nothing.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message) when the lease is refused; dies on an I/O error.
sub rewrite
{
    my ( $file, $code ) = @_;
    return _leased( $file, sub { return $code->( $_[0] ) } );
}

# ------------------------------------------------------------------------------
# Internals
# ------------------------------------------------------------------------------

# Usage     : my ( $rc, $message ) = _leased($file, sub { my ($lines, $ends_nl) = @_; ...; return $lines })
# Purpose   : One write under the file's lease in 'ledgers': the lease taken (or held) and checked, the
#             file read fresh, the change applied (the code returns the new lines to write the file
#             with, or undef when it wrote itself), the lease stamped.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message) when the lease is refused.
sub _leased
{
    my ( $file, $code ) = @_;
    my ( $l_rc, $entry ) = AAPP::Lease::lease_checked( 'ledgers', $file );
    return ( RETURN_FAIL, $entry ) if $l_rc != RETURN_OK;
    my ( $lines, $ends_nl ) = _read($file);
    my $out = $code->( $lines, $ends_nl );
    _write( $file, $out, $ends_nl ) if defined $out;
    AAPP::Cache::forget($file);
    AAPP::Lease::lease_stamp($entry);
    return ( RETURN_OK, '' );
}

# Usage     : my ( $lines, $ends_nl ) = _read($file)
# Purpose   : A file's lines without their newlines, and whether its last line ended with one.
# Returns   : (array ref, 1 or 0); dies when it cannot be read.
sub _read
{
    my ($file) = @_;
    open( my $in, '<:encoding(UTF-8)', $file ) or die "System: cannot read $file: $!\n";
    my @lines;
    my $ends_nl = 1;
    while ( defined( my $line = <$in> ) ) {
        $ends_nl = chomp($line);
        push @lines, $line;
    }
    close($in) or die "System: cannot read $file: $!\n";
    return ( \@lines, $ends_nl );
}

# Usage     : _write($file, \@lines, $ends_nl)
# Purpose   : Writes the lines into the file in place (its identity, which its lease is keyed on, kept),
#             ending with a newline when the file did.
# Returns   : 1; dies on an I/O error.
sub _write
{
    my ( $file, $lines, $ends_nl ) = @_;
    my $text = join( "\n", @{$lines} ) . ( $ends_nl && @{$lines} ? "\n" : '' );
    open( my $fh, '+<:raw', $file ) or die "System: cannot write $file: $!\n";
    my $bytes = Encode::encode( 'UTF-8', $text );
    print {$fh} $bytes or die "System: cannot write $file: $!\n";
    truncate( $fh, length($bytes) ) or die "System: cannot write $file: $!\n";
    close($fh) or die "System: cannot write $file: $!\n";
    return 1;
}

# Usage     : _append_line($file, $text)
# Purpose   : Appends one line (and its newline) at the end of the file with one print.
# Returns   : 1; dies on an I/O error.
sub _append_line
{
    my ( $file, $text ) = @_;
    open( my $fh, '>>:encoding(UTF-8)', $file ) or die "System: cannot write $file: $!\n";
    print {$fh} "$text\n" or die "System: cannot write $file: $!\n";
    close($fh) or die "System: cannot write $file: $!\n";
    return 1;
}

# Usage     : my ( $from, $to ) = _section(\@lines, $heading, $file)
# Purpose   : The lines under a heading, up to the next heading of any level (or the end). Headings
#             match by name: a leading emoji, on either side, is decoration (AAPP::Text::heading_name).
# Returns   : (first index after the heading, index of the next heading); dies when the heading is missing.
sub _section
{
    my ( $lines, $heading, $file ) = @_;
    my $want = AAPP::Text::strip_leading_emoji($heading);
    foreach my $i ( 0 .. $#{$lines} ) {
        my ( undef, $name ) = AAPP::Text::heading_name( $lines->[$i] );
        next if !defined $name || $name ne $want;
        my $to = $i + 1;
        $to++ while $to < @{$lines} && $lines->[$to] !~ $HEADING;
        return ( $i + 1, $to );
    }
    die "AAPP: no heading '$heading' in $file.\n";
}

# Usage     : my $t = _table(\@lines, $heading, $file)
# Purpose   : The table under a heading (before the next heading), or the file's only table when the
#             heading is undef: its header, first row and end (one past its last row) and its columns.
# Returns   : { header, first, end, columns }; dies when there is no such table, or several and no heading.
sub _table
{
    my ( $lines, $heading, $file ) = @_;
    my ( $from, $to ) = defined $heading ? _section( $lines, $heading, $file ) : ( 0, scalar @{$lines} );
    my @tables;
    for ( my $i = $from ; $i < $to - 1 ; $i++ ) {
        next if $lines->[$i] !~ /^\s*\|/ || $lines->[ $i + 1 ] !~ $SEPARATOR;
        my $end = $i + 2;
        $end++ while $end < $to && $lines->[$end] =~ /^\s*\|/;
        push @tables, { header => $i, first => $i + 2, end => $end, columns => [ _cells( $lines->[$i] ) ] };
        last if defined $heading;
        $i = $end - 1;
    }
    my $where = defined $heading ? "under '$heading' in $file" : "in $file";
    die "AAPP: no table $where.\n" if !@tables;
    die "AAPP: several tables $where; name the heading.\n" if @tables > 1;
    return $tables[0];
}

# Usage     : my @cells = _cells($line)
# Purpose   : The cells of a table line between its outer '|', trimmed; an escaped '\|' stays in its cell.
# Returns   : The list; dies when the line does not start and end with '|'.
sub _cells
{
    my ($line) = @_;
    my $masked = $line =~ s/\\\|/\x01/gr;
    die "AAPP: malformed table row: $line\n" if $masked !~ /^\s*\|(.*)\|\s*$/;
    return map { s/^[ \t]+|[ \t]+$//gr =~ s/\x01/\\|/gr } split( /\|/, $1, -1 );
}

# Usage     : my $row = _row_hash(\@columns, $line, $file)
# Purpose   : A row as a hash by header name; a cell the row lacks is ''.
# Returns   : The hash; dies when the row has more cells than its header.
sub _row_hash
{
    my ( $columns, $line, $file ) = @_;
    my @cells = _cells($line);
    die "AAPP: a row in $file has more cells than its header: $line\n" if @cells > @{$columns};
    return { map { $columns->[$_] => $cells[$_] // '' } 0 .. $#{$columns} };
}

# Usage     : my $line = _render(\@columns, \%cells)
# Purpose   : A row's text, its cells in header order (cell_render), a missing one empty.
# Returns   : The line; dies when a cell names no column.
sub _render
{
    my ( $columns, $cells ) = @_;
    my %known = map { $_ => 1 } @{$columns};
    foreach my $name ( sort keys %{$cells} ) {
        die "AAPP: the table has no column '$name' (columns: " . join( ', ', @{$columns} ) . ").\n" if !$known{$name};
    }
    return '| ' . join( ' | ', map { cell_render( $cells->{$_} ) } @{$columns} ) . ' |';
}

# Usage     : my $i = _row_index(\@lines, $table, $row, $file)
# Purpose   : The line of the first row whose cells equal the given row's.
# Returns   : The index; dies when no row matches.
sub _row_index
{
    my ( $lines, $t, $row, $file ) = @_;
    my @columns = @{ $t->{columns} };
    foreach my $i ( $t->{first} .. $t->{end} - 1 ) {
        my $have = _row_hash( \@columns, $lines->[$i], $file );
        return $i if !grep { $have->{$_} ne ( $row->{$_} // '' ) } @columns;
    }
    die "AAPP: no such row in $file: " . _render( \@columns, { map { $_ => $row->{$_} } grep { exists $row->{$_} } @columns } ) . "\n";
}

# Usage     : my $i = _line_index(\@lines, $heading, $match, $file)
# Purpose   : The first list line of a section the sub matches.
# Returns   : The index; dies when none does.
sub _line_index
{
    my ( $lines, $heading, $match, $file ) = @_;
    my ( $from, $to ) = _section( $lines, $heading, $file );
    foreach my $i ( $from .. $to - 1 ) {
        return $i if $lines->[$i] =~ $LIST_LINE && $match->( $lines->[$i] );
    }
    die "AAPP: no matching line under '$heading' in $file.\n";
}

1;
