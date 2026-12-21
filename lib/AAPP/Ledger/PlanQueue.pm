package AAPP::Ledger::PlanQueue;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Ledger ();

# The plans queue (plans_road_map.md), a kind of AAPP::Ledger over its list sections (P-166): the line
# '- `P-<id>` <title> (queued <date>)', one parser and one renderer, and its levels, each a heading under
# '## 📋 Queued'. Inside a level the order of the lines is the person's. A queue file that does not exist
# yet is an empty queue to the readers; the writers need it (`aapp plan queue` seeds it).

# The levels, in board order, and their headings.
our @LEVELS  = qw(top normal low);
our %HEADING = ( top => '🔺 Top', normal => 'Normal', low => 'Low' );

# The line's parts around its title.
my $QUEUED = ' (queued ';

# ------------------------------------------------------------------------------
# Line format
# ------------------------------------------------------------------------------

# Usage     : my $entry = line_parse('- `P-12` Ledger base (queued 2026-12-21)')
# Purpose   : A queue line as its fields; the line's text kept as 'line'.
# Returns   : { id, title, date, line } ('' for a date the line lacks); dies on a line that names no plan
#             id.
sub line_parse
{
    my ($line) = @_;
    my $open  = index( $line, '- `P-' );
    my $close = $open >= 0 ? index( $line, '`', $open + 3 ) : -1;
    die "AAPP: malformed plans queue line: $line\n" if $open < 0 || $close < 0 || substr( $line, 0, $open ) =~ /\S/;
    my $id   = substr( $line, $open + 3, $close - $open - 3 );
    my $rest = substr( $line, $close + 1 ) =~ s/^ //r;
    die "AAPP: malformed plans queue line: $line\n" if $id !~ /\AP-[0-9]+\z/;
    my $at = rindex( $rest, $QUEUED );
    my ( $title, $date ) = ( $rest, '' );
    if ( $at >= 0 && substr( $rest, -1 ) eq ')' ) {
        ( $title, $date ) = ( substr( $rest, 0, $at ), substr( $rest, $at + length($QUEUED), -1 ) );
    }
    return { id => $id, title => $title, date => $date, line => $line };
}

# Usage     : my $line = line_render({ id, title, date })
# Purpose   : A queue line's text.
# Returns   : The line.
sub line_render
{
    my ($entry) = @_;
    return "- `$entry->{id}` $entry->{title}$QUEUED$entry->{date})";
}

# ------------------------------------------------------------------------------
# Lookups
# ------------------------------------------------------------------------------

# Usage     : my @entries = entries($file)
# Purpose   : The queued plans in board order: the levels in turn, the lines of each in file order.
# Returns   : The list of line_parse hashes, each with its 'level'; empty when the file does not exist.
sub entries
{
    my ($file) = @_;
    my @entries;
    return @entries if !-e $file;
    foreach my $level (@LEVELS) {
        push @entries, map { +{ %{ line_parse($_) }, level => $level } } AAPP::Ledger::lines( $file, $HEADING{$level} );
    }
    return @entries;
}

# Usage     : my $level = level_of($file, 'P-12')
# Purpose   : The level a plan is queued at.
# Returns   : 'top', 'normal' or 'low'; undef when it is not queued.
sub level_of
{
    my ( $file, $pid ) = @_;
    my ($entry) = grep { $_->{id} eq $pid } entries($file);
    return defined $entry ? $entry->{level} : undef;
}

# ------------------------------------------------------------------------------
# Writes, one line each, under the file's lease
# ------------------------------------------------------------------------------

# Usage     : my ( $rc, $message ) = set($file, { id, title, date }, 'normal')
#             my ( $rc, $message ) = set($file, { id, title, date }, before => 'P-14')
# Purpose   : Puts a plan at the end of a level, or just before another queued plan (at that plan's
#             level). A plan already queued keeps its line text and moves: its line is taken out, then
#             added (two writes); title and date are used only for a new line.
# Returns   : (RETURN_OK, ''), or a failed write's (rc, message); dies on an unknown level, a plan before
#             itself or before a plan not queued.
sub set
{
    my ( $file, $entry, @where ) = @_;
    my $pid  = $entry->{id};
    my @all  = entries($file);
    my ($old) = grep { $_->{id} eq $pid } @all;
    my ( $level, $before );
    if ( @where == 2 && $where[0] eq 'before' ) {
        $before = $where[1];
        die "AAPP: $pid cannot be queued before itself.\n" if $before eq $pid;
        my ($at) = grep { $_->{id} eq $before } @all;
        die "AAPP: $before is not queued in $file.\n" if !defined $at;
        $level = $at->{level};
    } else {
        $level = $where[0] // '';
        die "AAPP: no plans queue level '$level' (one of @LEVELS).\n" if !exists $HEADING{$level};
    }
    my $line = defined $old ? $old->{line} : line_render($entry);
    if ( defined $old ) {
        my ( $rc, $why ) = remove( $file, $pid );
        return ( $rc, $why ) if $rc != RETURN_OK;
    }
    return AAPP::Ledger::line_add( $file, $HEADING{$level}, $line, defined $before ? _is($before) : undef );
}

# Usage     : my ( $rc, $message ) = remove($file, 'P-12')
# Purpose   : Takes a plan's line off the queue.
# Returns   : What AAPP::Ledger::line_remove returns; dies when the plan is not queued.
sub remove
{
    my ( $file, $pid ) = @_;
    my $level = level_of( $file, $pid );
    die "AAPP: $pid is not queued in $file.\n" if !defined $level;
    return AAPP::Ledger::line_remove( $file, $HEADING{$level}, _is($pid) );
}

# Usage     : my ( $rc, $message, $changed ) = prune($file, 'P-12')
# Purpose   : Takes a plan's line off the queue when it is there (done and abort do, in their commit).
# Returns   : (RETURN_OK, '', 0) when it is not queued (or there is no queue); else remove's (rc, message)
#             and 1.
sub prune
{
    my ( $file, $pid ) = @_;
    return ( RETURN_OK, '', 0 ) if !defined level_of( $file, $pid );
    return ( remove( $file, $pid ), 1 );
}

# Usage     : my $match = _is('P-12')
# Purpose   : The line matcher AAPP::Ledger takes: the line of a plan id.
# Returns   : The sub.
sub _is
{
    my ($pid) = @_;
    return sub { line_parse( $_[0] )->{id} eq $pid };
}

1;
