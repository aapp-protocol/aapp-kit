package AAPP::Doc::Ledger;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc ();

# The amendment lines of a plan's or a group's Amendments Ledger: one parser and one renderer each, by
# index and substr.

# The ledger series a number may name, and whether a series takes ranges and 'all'.
our %LEDGER_SERIES = ( R => { ranges => 1 }, C => { ranges => 0 }, U => { ranges => 0 } );

# What a landing did to a section a refresh line names.
our @REFRESH_CHANGES = ( 'changed', 'removed' );

# Usage     : my $r = request_parse('- **R73** 2026-11-01 · P-125 · `t/x.t` · reason · land now — pending')
# Purpose   : An amendment request: the state after its last ' — ', the target (a backticked path,
#             '§ <heading>' or '—'), the summary with its ' · land now' mark taken off.
# Returns   : { n, date, requester, path, heading, summary, land_now, state }, or undef.
sub request_parse
{
    my ($line) = @_;
    my $bare = AAPP::Doc::bare($line);
    my $dash = rindex( $bare, ' — ' );
    if ( substr( $bare, 0, 5 ) ne '- **R' || $dash < 0 ) {
        return;
    }
    my $state = substr( $bare, $dash + 3 );
    $state =~ s/\s+\z//;
    my $stars = index( $bare, '** ', 5 );
    return if $stars < 6;
    my $n = substr( $bare, 5, $stars - 5 );
    return if $n =~ /[^0-9]/;
    my @parts = split( / · /, substr( $bare, $stars + 3, $dash - $stars - 3 ), 4 );
    return if @parts < 4 || $parts[0] =~ /\s/ || $parts[1] =~ /\s/;
    my %r = ( n => $n + 0, date => $parts[0], requester => $parts[1], path => '', heading => '', land_now => 0, state => $state );
    my $target = $parts[2];
    if ( substr( $target, 0, 1 ) eq '`' && substr( $target, -1 ) eq '`' && length($target) > 2 ) {
        $r{path} = substr( $target, 1, -1 );
    } elsif ( substr( $target, 0, 2 ) eq '§ ' ) {
        $r{heading} = substr( $target, 2 );
    } elsif ( $target ne '—' ) {
        return;
    }
    my $summary = $parts[3];
    if ( length($summary) >= 11 && substr( $summary, -11 ) eq ' · land now' ) {
        $r{land_now} = 1;
        $summary = substr( $summary, 0, -11 );
    }
    $r{summary} = $summary;
    return \%r;
}

# Usage     : my $line = request_render(\%r)
# Purpose   : An amendment request line (without its ending), the form request_parse reads back.
# Returns   : The line.
sub request_render
{
    my ($r) = @_;
    my $target = $r->{path} ne '' ? "`$r->{path}`" : $r->{heading} ne '' ? "§ $r->{heading}" : '—';
    my $line   = "- **R$r->{n}** $r->{date} · $r->{requester} · $target · $r->{summary}";
    $line .= ' · land now' if $r->{land_now};
    return "$line — $r->{state}";
}

# Usage     : my $c = correction_parse('- **C1** 2026-11-23 · P-210 · files 2 · `a.pm`, `b.pm` · reason — requested')
# Purpose   : A correction to an archived plan: the state after its last ' — ', 'files <N>' and exactly N
#             backticked paths joined by ', ', then the reason. A count that does not match fails.
# Returns   : { n, date, requester, files (array ref), reason, state }, or undef.
sub correction_parse
{
    my ($line) = @_;
    my $bare = AAPP::Doc::bare($line);
    my $dash = rindex( $bare, ' — ' );
    if ( substr( $bare, 0, 5 ) ne '- **C' || $dash < 0 ) {
        return;
    }
    my $state = substr( $bare, $dash + 3 );
    $state =~ s/\s+\z//;
    my $stars = index( $bare, '** ', 5 );
    return if $stars < 6 || $state eq '';
    my $n = substr( $bare, 5, $stars - 5 );
    return if $n =~ /[^0-9]/;
    my $body = substr( $bare, $stars + 3, $dash - $stars - 3 );
    my ( $date, $requester, $count, $rest ) = split( / · /, $body, 4 );
    return if !defined $rest || $date =~ /\s/ || $requester =~ /\s/ || $count !~ /^files ([1-9][0-9]*)\z/;
    my $want = $1;
    my ( @files, $at );
    $at = 0;
    foreach my $i ( 1 .. $want ) {
        return if substr( $rest, $at, 1 ) ne '`';
        my $close = index( $rest, '`', $at + 1 );
        return if $close < $at + 2;
        push @files, substr( $rest, $at + 1, $close - $at - 1 );
        $at = $close + 1;
        my $sep = $i < $want ? ', ' : ' · ';
        return if substr( $rest, $at, length($sep) ) ne $sep;
        $at += length($sep);
    }
    my $reason = substr( $rest, $at );
    return if $reason eq '';
    return { n => $n + 0, date => $date, requester => $requester, files => \@files, reason => $reason, state => $state };
}

# Usage     : my $line = correction_render(\%c)
# Purpose   : A correction line with its state, the form correction_parse reads back.
# Returns   : The line.
sub correction_render
{
    my ($c) = @_;
    my @files = @{ $c->{files} };
    return "- **C$c->{n}** $c->{date} · $c->{requester} · files " . scalar(@files) . ' · ' . join( ', ', map {"`$_`"} @files ) . " · $c->{reason} — $c->{state}";
}

# Usage     : my $u = refresh_parse('- **U1** 2026-12-20 · `ARCHITECTURE.md` · § ## Modules · changed by P-9 (`8e6e9dc1`) — open')
# Purpose   : A group ledger's refresh line: the file from the left, the state (last ' — ') and the cause
#             (last ' · ') from the right, so the heading between them may hold both signs.
# Returns   : { n, date, file, heading, change ('changed' or 'removed'), by, commit, state }, or undef.
sub refresh_parse
{
    my ($line) = @_;
    my $bare  = AAPP::Doc::bare($line);
    my $dash  = rindex( $bare, ' — ' );
    my $stars = index( $bare, '** ', 5 );
    return if substr( $bare, 0, 5 ) ne '- **U' || $stars < 6 || $dash < $stars;
    my $n = substr( $bare, 5, $stars - 5 );
    return if $n =~ /[^0-9]/;
    my $state = substr( $bare, $dash + 3 ) =~ s/\s+\z//r;
    my $body  = substr( $bare, $stars + 3, $dash - $stars - 3 );
    my $cut   = rindex( $body, ' · ' );
    my ( $date, $file, $heading ) = split( / · /, substr( $body, 0, $cut < 0 ? 0 : $cut ), 3 );
    return if !defined $heading || $date =~ /\s/ || substr( $heading, 0, 2 ) ne '§ ' || $state eq '';
    return if length($file) < 3 || substr( $file, 0, 1 ) ne '`' || substr( $file, -1 ) ne '`';
    my ( $change, $by, $who, $commit, $more ) = split( / /, substr( $body, $cut + 3 ) );
    return if !defined $commit || defined $more || $by ne 'by' || !grep { $_ eq $change } @REFRESH_CHANGES;
    return if substr( $commit, 0, 2 ) ne '(`' || substr( $commit, -2 ) ne '`)';
    return {
        n       => $n + 0,
        date    => $date,
        file    => substr( $file, 1, -1 ),
        heading => substr( $heading, 2 ),
        change  => $change,
        by      => $who,
        commit  => substr( $commit, 2, -2 ),
        state   => $state
    };
}

# Usage     : my $line = refresh_render(\%u)
# Purpose   : A refresh line (without its ending), the form refresh_parse reads back.
# Returns   : The line.
sub refresh_render
{
    my ($u) = @_;
    return "- **U$u->{n}** $u->{date} · `$u->{file}` · § $u->{heading} · $u->{change} by $u->{by} (`$u->{commit}`) — $u->{state}";
}

# Usage     : my @request_numbers = ledger_number($given, 'R')
# Purpose   : The numbers a ledger argument names, from its text alone: '73', 'R73', 'r73', and for
#             series R a range '73..75' or 'all'. Prints nothing.
# Returns   : The numbers in order, ('all'), or () when the text names none.
sub ledger_number
{
    my ( $given, $series ) = @_;
    my $s = $LEDGER_SERIES{ $series // '' };
    if ( !defined $s || !defined $given ) {
        return ();
    }
    my $mark = '[' . lc($series) . $series . ']?';
    if ( $given =~ /^$mark([1-9][0-9]*)$/ ) {
        return ( $1 + 0 );
    }
    if ( !$s->{ranges} ) {
        return ();
    }
    if ( $given eq 'all' ) {
        return ('all');
    }
    if ( $given =~ /^$mark([1-9][0-9]*)\.\.$mark([1-9][0-9]*)$/ && $1 <= $2 ) {
        return ( $1 .. $2 );
    }
    return ();
}

# Usage     : my $d = decision_parse('- **D4** 2026-11-01 · § Shared Decisions · R70 · reason')
# Purpose   : A group ledger's decision: number, date, heading, the request it answers, reason.
# Returns   : { k, date, heading, r, reason }, or undef.
sub decision_parse
{
    my ($line) = @_;
    my $bare = AAPP::Doc::bare($line);
    if ( substr( $bare, 0, 5 ) ne '- **D' || substr( $bare, 5, 3 ) eq 'EV-' ) {
        return;
    }
    my $stars = index( $bare, '** ', 5 );
    return if $stars < 6;
    my $k = substr( $bare, 5, $stars - 5 );
    return if $k =~ /[^0-9]/;
    my @parts = split( / · /, substr( $bare, $stars + 3 ), 4 );
    return if @parts < 3 || substr( $parts[1], 0, 2 ) ne '§ ';
    my %d = ( k => $k + 0, date => $parts[0], heading => substr( $parts[1], 2 ), r => '' );
    if ( @parts == 4 && substr( $parts[2], 0, 1 ) eq 'R' && substr( $parts[2], 1 ) ne '' && substr( $parts[2], 1 ) !~ /[^0-9]/ ) {
        $d{r}      = substr( $parts[2], 1 );
        $d{reason} = $parts[3];
    } else {
        $d{reason} = join( ' · ', @parts[ 2 .. $#parts ] );
    }
    return \%d;
}

# Usage     : my $line = decision_render(\%d)
# Purpose   : A decision line (without its ending), the form decision_parse reads back.
# Returns   : The line.
sub decision_render
{
    my ($d) = @_;
    return "- **D$d->{k}** $d->{date} · § $d->{heading} · " . ( $d->{r} ne '' ? "R$d->{r} · " : '' ) . $d->{reason};
}

# Usage     : my $n = deviation_number('DEV-2')
# Purpose   : The deviation a ledger number names: 'DEV-<n>', any case.
# Returns   : The number, or undef for anything else.
sub deviation_number
{
    my ($given) = @_;
    return if !defined $given || $given !~ /^dev-([1-9][0-9]*)$/i;
    return $1 + 0;
}

# Usage     : my $d = deviation_parse('- **DEV-2** 2026-11-16 · `lib/x.pm` · why — withdrawn: reason')
# Purpose   : A plan's deviation: number, date, the file it names, why, and its state after ' — '
#             ('' while in force, 'withdrawn: <reason>' once withdrawn).
# Returns   : { n, date, path, why, state }, or undef.
sub deviation_parse
{
    my ($line) = @_;
    my $bare = AAPP::Doc::bare($line);
    if ( substr( $bare, 0, 8 ) ne '- **DEV-' ) {
        return;
    }
    my $stars = index( $bare, '** ', 8 );
    return if $stars < 9;
    my $n = substr( $bare, 8, $stars - 8 );
    return if $n =~ /[^0-9]/;
    my ( $date, $rest ) = split( / · /, substr( $bare, $stars + 3 ), 2 );
    return if !defined $rest;
    my $state = '';
    my $dash  = rindex( $rest, ' — ' );
    if ( $dash >= 0 && substr( $rest, $dash + 3 ) =~ /^withdrawn: / ) {
        $state = substr( $rest, $dash + 3 );
        $rest  = substr( $rest, 0, $dash );
    }
    my %d = ( n => $n + 0, date => $date, path => '', why => $rest, state => $state );
    if ( substr( $rest, 0, 1 ) eq '`' ) {
        my $close = index( $rest, '`', 1 );
        if ( $close > 1 && substr( $rest, $close + 1, 3 ) eq ' · ' ) {
            $d{path} = substr( $rest, 1, $close - 1 );
            $d{why}  = substr( $rest, $close + 4 );
        }
    }
    return \%d;
}

# Usage     : my $line = deviation_render(\%d)
# Purpose   : A deviation line (without its ending), the form deviation_parse reads back.
# Returns   : The line.
sub deviation_render
{
    my ($d) = @_;
    my $state = $d->{state} // '';
    return "- **DEV-$d->{n}** $d->{date} · " . ( $d->{path} ne '' ? "`$d->{path}` · " : '' ) . $d->{why} . ( $state ne '' ? " — $state" : '' );
}

# Usage     : my $r = owner_record_parse('- R5 2026-11-01 · `lib/x.pm` · why (by P-12, landed `abc1234`)')
# Purpose   : An owner's record of a landed amendment under its '### Amendments'.
# Returns   : { n, date, path, summary, requester, sha }, or undef for any other line.
sub owner_record_parse
{
    my ($line) = @_;
    my $bare = AAPP::Doc::bare($line);
    return if substr( $bare, 0, 3 ) ne '- R';
    my $space = index( $bare, ' ', 3 );
    return if $space < 4;
    my $n = substr( $bare, 3, $space - 3 );
    return if $n =~ /[^0-9]/;
    my @parts = split( / · /, substr( $bare, $space + 1 ), 3 );
    return if @parts < 3 || $parts[0] =~ /\s/ || substr( $parts[1], 0, 1 ) ne '`' || substr( $parts[1], -1 ) ne '`';
    my $by = rindex( $parts[2], ' (by ' );
    return if $by < 0 || substr( $parts[2], -2 ) ne '`)';
    my $tail = substr( $parts[2], $by + 5, -1 );
    my $comma = index( $tail, ', landed `' );
    return if $comma < 0;
    my ( $req, $sha ) = ( substr( $tail, 0, $comma ), substr( $tail, $comma + 10, -1 ) );
    return if substr( $req, 0, 2 ) ne 'P-' || substr( $req, 2 ) =~ /[^0-9]/ || $sha eq '' || $sha =~ /[^0-9a-fA-F]/;
    return { n => $n + 0, date => $parts[0], path => substr( $parts[1], 1, -1 ), summary => substr( $parts[2], 0, $by ), requester => $req, sha => $sha };
}

1;
