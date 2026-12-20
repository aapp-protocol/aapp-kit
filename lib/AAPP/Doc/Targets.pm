package AAPP::Doc::Targets;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc ();

# The Blast Radius lines of every plan document (Target Files, Out of Bounds): one parser and one
# renderer each, by index and substr.

# The Blast Radius section's two path lists, as the template and the mini plans write them.
our $TARGETS_HEADING = '### 📂 Target Files (Modifications & Additions)';
our $OOB_HEADING     = '### 🛑 Out of Bounds (Do Not Touch)';

# The marks a Target Files entry may carry before its path.
our @TARGET_MARKERS = ( 'NEW FILE', 'MODIFY', 'DELETE', 'ADD', 'REPLACE' );

# Usage     : my $path = target_path('- [ ] `NEW FILE` -> `lib/AAPP/Doc.pm` -> The parent.')
# Purpose   : The path a line of a §4 path list names: after optional spaces, '- ' and a check box, the
#             first backticked word that is no marker (`NEW FILE`, …); the rest is prose.
# Returns   : The path, or undef when the line names none.
sub target_path
{
    my ($line) = @_;
    my $rest = AAPP::Doc::bare($line);
    $rest =~ s/^\s+//;
    $rest = substr( $rest, 2 ) if substr( $rest, 0, 2 ) eq '- ';
    $rest = substr( $rest, 4 ) if substr( $rest, 0, 1 ) eq '[' && substr( $rest, 2, 2 ) eq '] ';
    my %mark = map { $_ => 1 } @TARGET_MARKERS;
    while (1) {
        my $open  = index( $rest, '`' );
        my $close = $open >= 0 ? index( $rest, '`', $open + 1 ) : -1;
        return if $close < 0;
        my $word = substr( $rest, $open + 1, $close - $open - 1 );
        return $word if !$mark{$word};
        $rest = substr( $rest, $close + 1 );
    }
}

# Usage     : my $e = target_parse('- [ ] `NEW FILE` -> `lib/AAPP/Doc.pm` -> The parent.')
# Purpose   : A Target Files (or Out of Bounds) entry: the first backticked path after the check box, a
#             marker such as `NEW FILE` skipped; the rest is prose.
# Returns   : { path, marker, done, why }, or undef when the line names no path.
sub target_parse
{
    my ($line) = @_;
    return if ref($line);
    my $bare = AAPP::Doc::bare($line);
    if ( substr( $bare, 0, 3 ) ne '- [' || substr( $bare, 4, 2 ) ne '] ' ) {
        return;
    }
    my $done = substr( $bare, 3, 1 ) eq ' ' ? 0 : 1;
    my $rest = substr( $bare, 6 );
    my %mark = map { $_ => 1 } @TARGET_MARKERS;
    my $marker;
    while (1) {
        my $open  = index( $rest, '`' );
        my $close = $open >= 0 ? index( $rest, '`', $open + 1 ) : -1;
        return if $close < 0;
        my $path = substr( $rest, $open + 1, $close - $open - 1 );
        $rest = substr( $rest, $close + 1 );
        if ( $mark{$path} ) {
            $marker = $path;
            next;
        }
        my $why = $rest;
        $why =~ s/^\s*->\s*//;
        return { path => $path, marker => $marker, done => $done, why => $why };
    }
}

# Usage     : my $line = target_render({ path => 'lib/x.pm', why => 'why', marker => 'NEW FILE' })
# Purpose   : A Target Files entry (without its ending), the form target_parse reads back.
# Returns   : The line.
sub target_render
{
    my ($e) = @_;
    my $line = '- [' . ( $e->{done} ? 'x' : ' ' ) . '] ';
    $line .= "`$e->{marker}` -> " if defined $e->{marker};
    $line .= "`$e->{path}`";
    $line .= " -> $e->{why}" if defined $e->{why} && $e->{why} ne '';
    return $line;
}

# Usage     : my $t = owner_target_parse('- [x] `lib/x.pm` -> R73 (by P-125)')
# Purpose   : A ticked Target Files line an owner wrote for a landed request.
# Returns   : { path, n, requester }, or undef for any other line.
sub owner_target_parse
{
    my ($line) = @_;
    my $e = target_parse($line) // return;
    return if !$e->{done} || substr( $e->{why}, 0, 1 ) ne 'R' || substr( $e->{why}, -1 ) ne ')';
    my $by = index( $e->{why}, ' (by P-' );
    return if $by < 2;
    my ( $n, $req ) = ( substr( $e->{why}, 1, $by - 1 ), substr( $e->{why}, $by + 5, -1 ) );
    return if $n =~ /[^0-9]/ || substr( $req, 2 ) eq '' || substr( $req, 2 ) =~ /[^0-9]/;
    return { path => $e->{path}, n => $n + 0, requester => $req };
}

1;
