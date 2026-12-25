package AAPP::IssueId;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);

# The body of an issue id: a number, or a tracker's key (PROJ-101).
our $ID_BODY = qr/(?:[0-9]+|[A-Z][A-Z0-9]*-[0-9]+)/;

# Usage     : my $body = _id_body($text)
# Purpose   : An id's body, normalised (46, #46, `#046`, ISSUE-46 give 46; proj-101 gives PROJ-101).
# Returns   : The body, or undef for anything else.
sub _id_body
{
    my ($raw) = @_;
    my $n = ( $raw // '' ) =~ s/`//gr;
    $n =~ s/^#//;
    my $num = $n =~ s/^(?:ISSUE|issue)-//r;
    if ( $num =~ /^[0-9]+$/ ) {
        return 0 + $num;
    }
    $n = uc $n;
    if ( $n =~ /^[A-Z][A-Z0-9]*-[0-9]+$/ ) {
        return $n;
    }
    return;
}

# Usage     : my ($rc, $body) = issue_id_body($text)
# Purpose   : An id's body, as _id_body gives it; anything else is refused naming the forms.
# Returns   : (RETURN_OK, $body), or (RETURN_FAIL, $message).
sub issue_id_body
{
    my ($raw) = @_;
    my $body = _id_body($raw);
    if ( !defined $body ) {
        return ( RETURN_FAIL, "Not an issue ID: '" . ( $raw // '' ) . "' (use a number or a tracker's key, e.g. 46 or PROJ-101)." );
    }
    return ( RETURN_OK, $body );
}

# Usage     : my ($rc, $id) = issue_id_normalize($text)
# Purpose   : An id as it is written: '#<body>'.
# Returns   : (RETURN_OK, $id), or (RETURN_FAIL, $message).
sub issue_id_normalize
{
    my ($raw) = @_;
    my ( $rc, $body ) = issue_id_body($raw);
    if ( $rc != RETURN_OK ) {
        return ( $rc, $body );
    }
    return ( RETURN_OK, "#$body" );
}

# Usage     : if ( issue_id_valid($text) ) { ... }
# Purpose   : Tells one well-formed id, with or without '#'; prints nothing.
# Returns   : 1 when valid, 0 otherwise.
sub issue_id_valid
{
    my ($raw) = @_;
    return defined _id_body($raw) ? 1 : 0;
}

# Usage     : if ( issue_id_is_numeric($id) ) { ... }
# Purpose   : Tells an id the kit's counter could have issued (digits only).
# Returns   : 1 when numeric, 0 otherwise.
sub issue_id_is_numeric
{
    my ($id) = @_;
    my $body = ( $id // '' ) =~ s/^#//r;
    return $body =~ /^[0-9]+$/ ? 1 : 0;
}

# Usage     : my @ids = issue_id_refs($text)
# Purpose   : The ids written in a text, in order. An id starts at a '#' not preceded by '#', a letter
#             or a digit, and must not run on into a letter or digit (headings and hex tokens are not ids).
# Returns   : List of ids ('#<body>').
sub issue_id_refs
{
    my ($text) = @_;
    my @ids;
    foreach my $line ( split( /\n/, $text // '' ) ) {
        while ( $line =~ /#$ID_BODY/g ) {
            my $end   = pos($line);
            my $start = $-[0];
            my $id    = substr( $line, $start, $end - $start );
            my $prev  = $start > 0 ? substr( $line, $start - 1, 1 ) : '';
            my $next  = substr( $line, $end, 1 );
            if ( $prev !~ /[#A-Za-z0-9]/ && $next !~ /[A-Za-z0-9]/ ) {
                push @ids, $id;
            }
        }
    }
    return @ids;
}

# Usage     : my $body = issue_id_at_start($text)
# Purpose   : The body of the id a text begins with (after blanks), as a Target Issue value does.
# Returns   : The body, or undef when the text begins otherwise.
sub issue_id_at_start
{
    my ($text) = @_;
    my $t = ( $text // '' ) =~ s/^\s+//r;
    if ( $t !~ /^#/ ) {
        return;
    }
    my ($first) = issue_id_refs($t);
    if ( !defined $first || index( $t, $first ) != 0 ) {
        return;
    }
    return substr( $first, 1 );
}

# Usage     : my @bodies = issue_id_sort(@bodies)
# Purpose   : Id bodies sorted and unique: numbers by value, then keys by name and number.
# Returns   : The sorted list.
sub issue_id_sort
{
    my (@bodies) = @_;
    my %seen;
    my @unique = grep { !$seen{$_}++ } @bodies;
    my @sorted = sort { _id_sort_key($a) cmp _id_sort_key($b) } @unique;
    return @sorted;
}

# Usage     : my $key = _id_sort_key($body)
# Purpose   : A text that sorts numbers by value before keys by name and number.
# Returns   : The sort key.
sub _id_sort_key
{
    my ($body) = @_;
    if ( $body =~ /^[0-9]+$/ ) {
        return sprintf( "0\t%020d", $body );
    }
    my ( $key, $num ) = $body =~ /^(.*)-([0-9]+)$/;
    return sprintf( "1\t%s\t%020d", $key, $num );
}

1;
