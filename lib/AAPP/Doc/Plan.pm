package AAPP::Doc::Plan;

use strict;
use warnings;
use utf8;
use 5.026;

use parent 'AAPP::Doc::Head';

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Doc::Targets ();

# The plan body, read for the types plan, miniplan and amendment (AAPP::Doc::Head reads the document and
# owns its doc header): the default sections, their order check, and the review lines (findings, fixes).

# A plan's default sections in their order: [ number, name (the key it is found by), heading, optional ].
our @HEADERS = (
    [ 1, 'Context & Architectural Goal', '## 1. Context & Architectural Goal',                  0 ],
    [ 2, 'Technical Blueprint',          '## 2. Technical Blueprint',                           0 ],
    [ 3, 'Implementation Steps',         '## 🔨 3. Implementation Steps & Execution Checklist', 0 ],
    [ 4, 'Blast Radius',                 '## 💥 4. Blast Radius & System Boundaries',           0 ],
    [ 5, 'Open Questions',               '## ❓ 5. Open Questions (Optional / Gate)',            1 ],
    [ 6, 'Change Log',                   '## 📦 6. Change Log & Refinement History',            0 ],
    [ 7, 'Implementation Review',        '## 🔍 7. Implementation Review',                      1 ],
    [ 8, 'Review Fixes',                 '## 🧩 8. Review Fixes',                               1 ],
);

# The level-3 block of §3 whose checkboxes name the required tests.
our $REQUIRED_TESTS_HEADING = 'Required Tests';

# The known states at the end of a finding line.
our @FINDING_STATES = ( 'open', 'planned', 'done', 'declined: ' );

# ------------------------------------------------------------------------------
# Sections
# ------------------------------------------------------------------------------

# Usage     : my $key = $doc->section_key('## 📦 6. Change Log & Refinement History')
# Purpose   : The name a section is found by: a default section's name when the heading's name is it or
#             starts with it, else the heading's own name (glyph and number removed).
# Returns   : The key.
sub section_key
{
    my ( $self, $line ) = @_;
    my $name = AAPP::Doc::section_key( $self, $line );
    foreach my $h (@HEADERS) {
        my $key = $h->[1];
        return $key if $name eq $key || index( $name, "$key " ) == 0;
    }
    return $name;
}

# Usage     : my $heading = default_heading('Blast Radius')
# Purpose   : A default section's heading line (without its ending), by its name.
# Returns   : The heading; undef for a name that is no default section.
sub default_heading
{
    my ($key) = @_;
    my ($def) = grep { $_->[1] eq $key } @HEADERS;
    return $def ? $def->[2] : undef;
}

# Usage     : my $order = $doc->add_section('Implementation Review')
# Purpose   : A default section placed at its place by @HEADERS (before the first section with a higher
#             number, else before the custom block), its heading and a blank line; nothing when it is there.
# Returns   : The section's block order; undef for a name that is no default section.
sub add_section
{
    my ( $self, $key ) = @_;
    my $have = $self->section($key);
    return $have if defined $have;
    my ($def) = grep { $_->[1] eq $key } @HEADERS;
    return if !$def;
    my $eol = $self->{eol};
    my %num = map { $_->[1] => $_->[0] } @HEADERS;
    my $last = defined $self->{custom} ? $self->{custom} : scalar( @{ $self->{blocks} } );
    my $at   = $last;
    foreach my $b ( 1 .. $last - 1 ) {
        my $n = $num{ $self->section_key( $self->{blocks}[$b][0] ) };
        if ( defined $n && $n > $def->[0] ) {
            $at = $b;
            last;
        }
    }
    my $prev = $self->{blocks}[ $at - 1 ];
    while ( ref( $prev->[-1] ) eq 'ARRAY' ) {
        $prev = $prev->[-1];
    }
    if ( !ref( $prev->[-1] ) && AAPP::Doc::bare( $prev->[-1] // '' ) ne '' ) {
        AAPP::Doc::append( $prev, $eol );
    }
    AAPP::Doc::insert( $self->{blocks}, $self->{headers}, $at, [ $def->[2] . $eol, $eol ] );
    $self->{custom}++ if defined $self->{custom};
    $self->{headers}{$key} = $at;
    return $at;
}

# ------------------------------------------------------------------------------
# The block order check
# ------------------------------------------------------------------------------

# Usage     : my @problems = $doc->order_check()
# Purpose   : The block order check of a plan (type 'plan', or a document of no type read as a plan): the
#             title first, the protocol block opening with its start marker, default sections once each in
#             order, numbers only on default sections, structured lines that parse. The doc header is in
#             order by its reader.
# Returns   : The problems, each "line <n>: <what>"; none for a standard plan or another type.
sub order_check
{
    my ($self) = @_;
    return () if defined $self->{type} && $self->{type} ne 'plan';
    my @problems;
    my $head = $self->{blocks}[0];
    my $note = sub { my ( $order, $i, $what ) = @_; push @problems, 'line ' . $self->line_number( $order, $i ) . ": $what" };
    if ( !@{$head} || ref( $head->[0] ) || substr( $head->[0], 0, 2 ) ne '# ' ) {
        $note->( 0, 0, 'the plan does not open with its level-1 heading' );
    }
    my ($p) = grep { ref( $head->[$_] ) eq 'HASH' && $head->[$_]{kind} eq 'protocol' } 0 .. $#{$head};
    if ( defined $p && index( $head->[$p]{lines}[0], $AAPP::Doc::Head::PROTOCOL_START ) != 0 ) {
        $note->( 0, $p, "the protocol block does not open with its start marker ($AAPP::Doc::Head::PROTOCOL_START … -->)" );
    }
    my %num  = map { $_->[1] => $_->[0] } @HEADERS;
    my %name = map { $_->[0] => $_->[1] } @HEADERS;
    my %seen;
    my $prev = 0;
    my $end  = defined $self->{custom} ? $self->{custom} - 1 : $#{ $self->{blocks} };
    foreach my $b ( 1 .. $end ) {
        my $line = $self->{blocks}[$b][0];
        my $key  = $self->section_key($line);
        my $n    = AAPP::Doc::heading_number($line);
        if ( defined $num{$key} ) {
            $note->( $b, 0, "the section '$key' appears twice" ) if $seen{$key}++;
            $note->( $b, 0, "the section '$key' is out of order" ) if $num{$key} < $prev;
            $prev = $num{$key} if $num{$key} > $prev;
            if ( defined $n && $n != $num{$key} ) {
                $note->( $b, 0, "the section '$key' carries the number $n, not $num{$key}" );
            }
        } elsif ( defined $n ) {
            $note->( $b, 0, "the section '$key' carries the number $n of '" . ( $name{$n} // 'no default section' ) . "'; a plan's own sections carry no number" );
        }
    }
    foreach my $d ( grep { !$_->[3] } @HEADERS ) {
        if ( !defined $self->section( $d->[1] ) ) {
            $note->( 0, 0, "the section '$d->[1]' is missing" );
        }
    }
    push @problems, $self->_lines_check();
    return @problems;
}

# Usage     : my @problems = $doc->_lines_check()
# Purpose   : The structured lines of the known sections that do not read back through their parsers:
#             Target Files and Out of Bounds entries, findings, fix tasks.
# Returns   : The problems, each "line <n>: <what>".
sub _lines_check
{
    my ($self) = @_;
    my @problems;
    my @checks = (
        [ 'Blast Radius',          sub { substr( $_[0], 0, 3 ) eq '- [' },   sub { defined AAPP::Doc::Targets::target_parse( $_[0] ) }, 'a Target Files entry without a backticked path' ],
        [ 'Implementation Review', sub { substr( $_[0], 0, 5 ) eq '- **F' }, sub { defined finding_parse( $_[0] ) },                    'a finding line that does not parse' ],
        [ 'Review Fixes',          sub { substr( $_[0], 0, 3 ) eq '- [' },   sub { defined fix_parse( $_[0] ) },                        'a fix task that does not parse' ],
    );
    foreach my $c (@checks) {
        my ( $key, $is, $ok, $what ) = @{$c};
        my $order = $self->section($key) // next;
        my $list  = $self->{blocks}[$order];
        foreach my $i ( 0 .. $#{$list} ) {
            my $item = $list->[$i];
            my @at   = ref($item) eq 'ARRAY' ? map { [ $i, $_ ] } 0 .. $#{$item} : ( [$i] );
            foreach my $path (@at) {
                my $line = @{$path} > 1 ? $item->[ $path->[1] ] : $item;
                next if ref($line);
                my $bare = AAPP::Doc::bare($line);
                if ( $is->($bare) && !$ok->($bare) ) {
                    push @problems, 'line ' . $self->line_number( $order, @{$path} ) . ": $what";
                }
            }
        }
    }
    return @problems;
}

# ------------------------------------------------------------------------------
# Review lines: one parser and one renderer each
# ------------------------------------------------------------------------------

# Usage     : my $f = finding_parse('- **F3** 2026-11-16 · Claude · `lib/x.pm` · text — open')
# Purpose   : A finding: its number, the state matched from the known states at the end of the line (after
#             its last ' — ' that starts one), its file from the slot the verb writes; a decline reason may
#             hold ' — '.
# Returns   : { n, date, reviewer, path, outside, text, state }, or undef.
sub finding_parse
{
    my ($line) = @_;
    my $bare = AAPP::Doc::bare($line);
    if ( substr( $bare, 0, 5 ) ne '- **F' ) {
        return;
    }
    my $stars = index( $bare, '** ', 5 );
    return if $stars < 6;
    my $n = substr( $bare, 5, $stars - 5 );
    return if $n eq '' || $n =~ /[^0-9]/;
    my $body = substr( $bare, $stars + 3 );
    my ( $text, $state );
    my $at = length($body);
    while ( ( $at = rindex( $body, ' — ', $at - 1 ) ) >= 0 ) {
        my $tail = substr( $body, $at + 3 );
        if ( grep { $tail eq $_ || ( substr( $_, -2 ) eq ': ' && index( $tail, $_ ) == 0 ) } @FINDING_STATES ) {
            ( $text, $state ) = ( substr( $body, 0, $at ), $tail );
        }
        last if $at == 0;
    }
    return if !defined $state;
    my @parts = split( / · /, $text, 4 );
    my %f = ( n => $n + 0, date => $parts[0], reviewer => $parts[1] // '', path => undef, outside => 0, text => $text, state => $state );
    if ( @parts >= 4 && substr( $parts[2], 0, 1 ) eq '`' ) {
        my $close = index( $parts[2], '`', 1 );
        if ( $close > 1 ) {
            $f{path}    = substr( $parts[2], 1, $close - 1 );
            $f{outside} = length( $parts[2] ) > $close + 1 ? 1 : 0;
        }
    }
    return \%f;
}

# Usage     : my $line = finding_render({ n => 3, text => '2026-11-16 · Claude · text', state => 'open' })
# Purpose   : A finding line (without its ending), the form finding_parse reads back.
# Returns   : The line.
sub finding_render
{
    my ($f) = @_;
    return "- **F$f->{n}** $f->{text} — $f->{state}";
}

# Usage     : my $t = fix_parse('- [ ] F3: rewrite the parser')
# Purpose   : A fix task of §8: its finding number, tick and task.
# Returns   : { n, done, task }, or undef.
sub fix_parse
{
    my ($line) = @_;
    my $bare = AAPP::Doc::bare($line);
    if ( substr( $bare, 0, 3 ) ne '- [' || substr( $bare, 4, 3 ) ne '] F' ) {
        return;
    }
    my $colon = index( $bare, ': ', 7 );
    return if $colon < 8;
    my $n = substr( $bare, 7, $colon - 7 );
    return if $n =~ /[^0-9]/;
    my $tick = substr( $bare, 3, 1 );
    return if $tick ne ' ' && $tick ne 'x' && $tick ne 'X';
    return { n => $n + 0, done => $tick eq ' ' ? 0 : 1, task => substr( $bare, $colon + 2 ) };
}

# Usage     : my $line = fix_render({ n => 3, done => 0, task => 'rewrite the parser' })
# Purpose   : A fix task line (without its ending), the form fix_parse reads back.
# Returns   : The line.
sub fix_render
{
    my ($t) = @_;
    return '- [' . ( $t->{done} ? 'x' : ' ' ) . "] F$t->{n}: $t->{task}";
}

# ------------------------------------------------------------------------------
# What a document's sections say (functions over a document of any type)
# ------------------------------------------------------------------------------

# Usage     : my @lines = section_text($doc, 'Implementation Review')
# Purpose   : A section found by name (its document type's key), heading included, lines bare; a heading
#             inside a code fence neither starts nor ends one.
# Returns   : List of lines (none when the document has no such section).
sub section_text
{
    my ( $doc, $key ) = @_;
    my $list = $doc->section_list($key) // return ();
    return ( AAPP::Doc::bare( $list->[0] ), map { AAPP::Doc::bare($_) } $doc->section_lines($key) );
}

# Usage     : my @files = required_tests($doc)
# Purpose   : The test files §3's Required Tests checkboxes name (the part before '::'), each once.
# Returns   : List of paths.
sub required_tests
{
    my ($doc) = @_;
    my ( %seen, @tests );
    foreach my $line ( $doc->sub_lines( $REQUIRED_TESTS_HEADING, 1, 'Implementation Steps' ) ) {
        my $item = $line =~ s/^\s+//r;
        next if substr( $item, 0, 3 ) ne '- [' || substr( $item, 4, 1 ) ne ']' || index( ' xX', substr( $item, 3, 1 ) ) < 0;
        $item = substr( $item, 5 );
        my $arrow = index( $item, '->' );
        $item = substr( $item, 0, $arrow ) if $arrow >= 0;
        my $open  = index( $item, '`' );
        my $close = $open >= 0 ? index( $item, '`', $open + 1 ) : -1;
        $item = substr( $item, $open + 1, $close - $open - 1 ) if $close > $open;
        my $colons = index( $item, '::' );
        $item = substr( $item, 0, $colons ) if $colons >= 0;
        $item =~ tr/ \t//d;
        push @tests, $item if $item ne '' && !$seen{$item}++;
    }
    return @tests;
}

# Usage     : my ($rc, $message) = tdd_correspondence($doc)
# Purpose   : For a document that declares Required Test Files: §3's tests and §4's files must name the
#             same files, both ways. One without the heading passes.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) naming the first mismatch.
sub tdd_correspondence
{
    my ($doc) = @_;
    if ( !AAPP::Doc::Targets::has_required_test_files($doc) ) {
        return ( RETURN_OK, '' );
    }
    my @files = AAPP::Doc::Targets::paths( $doc, 'req_files' );
    my @tests = required_tests($doc);
    if ( !@files ) {
        return ( RETURN_FAIL, "The plan carries 'Required Test Files' but declares no test files." );
    }
    if ( !@tests ) {
        return ( RETURN_FAIL, "The plan carries 'Required Test Files' but §3 'Required Tests' names no test." );
    }
    my %file_set = map { $_ => 1 } @files;
    my %test_set = map { $_ => 1 } @tests;
    foreach my $test (@tests) {
        if ( !$file_set{$test} ) {
            return ( RETURN_FAIL, "§3 names test file '$test', which §4 'Required Test Files' does not declare." );
        }
    }
    foreach my $declared (@files) {
        if ( !$test_set{$declared} ) {
            return ( RETURN_FAIL, "§4 declares test file '$declared', which no §3 'Required Tests' line names." );
        }
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($done, $total) = task_counts($doc)
# Purpose   : The checkboxes of §3 (Implementation Steps): how many are ticked, and how many there are.
# Returns   : (done, total).
sub task_counts
{
    my ($doc) = @_;
    my ( $done, $total ) = ( 0, 0 );
    my $list = $doc->section_list('Implementation Steps') // return ( 0, 0 );
    foreach my $line ( map { AAPP::Doc::bare($_) } grep { !ref($_) } @{$list}[ 1 .. $#{$list} ] ) {
        my $item = $line =~ s/^\s+//r;
        next if substr( $item, 0, 3 ) ne '- [' || substr( $item, 4, 1 ) ne ']';
        my $tick = substr( $item, 3, 1 );
        next if index( ' xX', $tick ) < 0;
        $total++;
        $done++ if $tick ne ' ';
    }
    return ( $done, $total );
}

1;
