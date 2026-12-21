package AAPP::Ledger::Aborted;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Ledger          ();
use AAPP::Ledger::Archive ();

# The aborted ledger (aborted/000-aborted-ledger.md), a kind of AAPP::Ledger (P-166): its row, one
# parser and one renderer, and its lookups. Its only table holds the rows oldest first; a new row goes at
# the end.

# The row's columns, in the order a new table has them, and their separator line.
our @COLUMNS   = ( 'Date Aborted', 'Plan ID', 'Plan File', 'Target Issue', 'Reason', 'Commits' );
our $SEPARATOR = '| :--- | :--- | :--- | :--- | :--- | :--- |';

# ------------------------------------------------------------------------------
# Row format
# ------------------------------------------------------------------------------

# Usage     : my $plan = row_parse($row)
# Purpose   : An aborted row (a hash by header name, as AAPP::Ledger gives it) as its fields.
# Returns   : { date, plan_id, file, link, target_issue, reason, commits => [sha, ...] }; dies when the row
#             lacks a column.
sub row_parse
{
    my ($row) = @_;
    AAPP::Ledger::Archive::row_check( $row, @COLUMNS );
    my $file    = $row->{'Plan File'};
    my $commits = $row->{Commits};
    return {
        date         => $row->{'Date Aborted'},
        plan_id      => AAPP::Ledger::cell_text( $row->{'Plan ID'} ),
        file         => AAPP::Ledger::cell_text($file),
        link         => AAPP::Ledger::cell_link($file) // AAPP::Ledger::cell_text($file),
        target_issue => AAPP::Ledger::Archive::cell_plain( $row->{'Target Issue'} ),
        reason       => AAPP::Ledger::Archive::cell_plain( $row->{Reason} ),
        commits      => [ $commits eq 'none' ? () : map { AAPP::Ledger::cell_text($_) } split( /,\s*/, $commits ) ],
    };
}

# Usage     : my $cells = row_render({ date, plan_id, file, target_issue, reason, commits => [...] })
# Purpose   : An aborted row's cells by header name, as AAPP::Ledger writes them; no commits is 'none'.
# Returns   : The hash of cells.
sub row_render
{
    my ($plan) = @_;
    my @commits = @{ $plan->{commits} // [] };
    return {
        'Date Aborted' => $plan->{date},
        'Plan ID'      => "`$plan->{plan_id}`",
        'Plan File'    => "[`$plan->{file}`](" . ( $plan->{link} // $plan->{file} ) . ')',
        'Target Issue' => $plan->{target_issue},
        Reason         => $plan->{reason},
        Commits        => @commits ? join( ', ', map {"`$_`"} @commits ) : 'none',
    };
}

# Usage     : my @lines = table()
# Purpose   : The header and separator lines of a new aborted table.
# Returns   : The two lines.
sub table
{
    return ( '| ' . join( ' | ', @COLUMNS ) . ' |', $SEPARATOR );
}

# ------------------------------------------------------------------------------
# Writes, one row each, under the file's lease
# ------------------------------------------------------------------------------

# Usage     : my ( $rc, $message ) = add($file, { date, plan_id, file, ... })
# Purpose   : Adds an aborted row at the end of the table.
# Returns   : What AAPP::Ledger::append returns.
sub add
{
    my ( $file, $plan ) = @_;
    return AAPP::Ledger::append( $file, undef, row_render($plan) );
}

# Usage     : my ( $rc, $message ) = drop($file, 'P12-x.md')
# Purpose   : Takes out the row whose plan file link names the file (restore moved it back).
# Returns   : What AAPP::Ledger::remove returns; dies when no row links the file.
sub drop
{
    my ( $file, $name ) = @_;
    my ($row) = AAPP::Ledger::find( $file, undef, 'Plan File', $name );
    die "AAPP: no row of $name in $file.\n" if !defined $row;
    return AAPP::Ledger::remove( $file, undef, $row );
}

# ------------------------------------------------------------------------------
# Lookups
# ------------------------------------------------------------------------------

# Usage     : my @plans = plans($file)
# Purpose   : The aborted rows, parsed, in file order (oldest first).
# Returns   : The list of row_parse hashes.
sub plans
{
    my ($file) = @_;
    return map { row_parse($_) } AAPP::Ledger::rows($file);
}

# Usage     : my $plan = find_by_id($file, 'P-12')
# Purpose   : The aborted row whose Plan ID is the id.
# Returns   : Its row_parse hash, or undef.
sub find_by_id
{
    my ( $file, $pid ) = @_;
    my ($row) = AAPP::Ledger::find( $file, undef, 'Plan ID', $pid );
    return defined $row ? row_parse($row) : undef;
}

# Usage     : my @plans = find_by_slug($file, 'ledger-base')
# Purpose   : The aborted rows whose linked file's stem is the slug, else those whose stem holds it
#             (AAPP::Ledger::Archive::slug_match).
# Returns   : The list of row_parse hashes, in file order.
sub find_by_slug
{
    my ( $file, $slug ) = @_;
    return AAPP::Ledger::Archive::slug_match( $slug, plans($file) );
}

1;
