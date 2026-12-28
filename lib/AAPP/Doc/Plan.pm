package AAPP::Doc::Plan;

use strict;
use warnings;
use utf8;
use 5.026;

use parent 'AAPP::Doc::Body';

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Doc::Targets ();

# The plan body, read for the types plan, miniplan and amendment (AAPP::Doc::Head reads the document and
# owns its head; AAPP::Doc::Body its sections): the default sections, their order check, and the review
# lines (findings, fixes).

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

# Usage     : my @rows = AAPP::Doc::Plan->section_table()
# Purpose   : The plan's section table (@HEADERS), which AAPP::Doc::Body's section code reads.
# Returns   : The rows.
sub section_table
{
    return @HEADERS;
}

# Usage     : my @types = $doc->checked_types()
# Purpose   : The types the plan's block order check applies to: 'plan', and a document of no type read as
#             a plan.
# Returns   : ('plan', '').
sub checked_types
{
    return ( 'plan', '' );
}

# ------------------------------------------------------------------------------
# The plan's part of the block order check (AAPP::Doc::Body::order_check)
# ------------------------------------------------------------------------------

# Usage     : my @problems = $doc->lines_check()
# Purpose   : The structured lines of the known sections that do not read back through their parsers:
#             Target Files and Out of Bounds entries, findings, fix tasks.
# Returns   : The problems, each "line <n>: <what>".
sub lines_check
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

# Usage     : my @files = required_tests($doc)
# Purpose   : The test files §3's Required Tests checkboxes name (the part before '::'), each once.
# Returns   : List of paths.
sub required_tests
{
    my ($doc) = @_;
    my ( %seen, @tests );
    foreach my $line ( $doc->sub_lines( $REQUIRED_TESTS_HEADING, 1, 'Implementation Steps' ) ) {
        my $box  = AAPP::Doc::Body::checkbox_parse($line) // next;
        my $item = $box->{text};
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

# Usage     : my $box = task_parse('- [-] Task 1.2: gone (DEV-3)')
# Purpose   : One §3 checkbox line: checkbox_parse's answer, the line as it reads (endings aside), the
#             text trimmed, the task number of a 'Task <n.m>:' line, and a dropped box's deviation mark '(DEV-<k>)' apart
#             from its body.
# Returns   : { ticked, dropped, text, line, n, dev, body }, n and dev undef when absent; undef for no
#             checkbox.
sub task_parse
{
    my ($line) = @_;
    my $box = AAPP::Doc::Body::checkbox_parse($line) // return;
    my $text = $box->{text} =~ s/\s+\z//r;
    my ($n) = $text =~ /^Task ([0-9]+\.[0-9]+):/;
    my ( $body, $dev ) = $box->{dropped} && $text =~ /^(.*?)\s*\(DEV-([0-9]+)\)\z/ ? ( $1, $2 + 0 ) : ( $text, undef );
    return { %{$box}, text => $text, line => AAPP::Doc::bare($line), n => $n, dev => $dev, body => $body };
}

# Usage     : my $line = task_render({ ticked, dropped, body, dev })
# Purpose   : A §3 checkbox line: '- [x] ', '- [-] ' or '- [ ] ', its body, and a dropped box's
#             ' (DEV-<k>)'.
# Returns   : The line.
sub task_render
{
    my ($box) = @_;
    my $tick = $box->{ticked} ? 'x' : $box->{dropped} ? '-' : ' ';
    return "- [$tick] $box->{body}" . ( $box->{dropped} && defined $box->{dev} ? " (DEV-$box->{dev})" : '' );
}

# Usage     : my @boxes = task_boxes($doc)
# Purpose   : The checkboxes of §3 (Implementation Steps), each read by task_parse, with whether it is
#             closed: ticked, or dropped with its deviation in force in the plan's '### Amendments'.
# Returns   : List of task_parse's hashes, each with closed.
sub task_boxes
{
    my ($doc) = @_;
    my $list = $doc->section_list('Implementation Steps') // return ();
    my $in_force;
    my @boxes;
    foreach my $line ( AAPP::Doc::Body::body_lines($list) ) {
        my $box    = task_parse($line) // next;
        my $closed = $box->{ticked};
        if ( $box->{dropped} ) {
            if ( !defined $in_force ) {
                require AAPP::Amend;
                $in_force = { map { ( $_->{n} => 1 ) } grep { $_->{state} eq '' } AAPP::Amend::deviations($doc) };
            }
            $closed = defined $box->{dev} && $in_force->{ $box->{dev} } ? 1 : 0;
        }
        push @boxes, { %{$box}, closed => $closed };
    }
    return @boxes;
}

# Usage     : my ($done, $total) = task_counts($doc)
# Purpose   : The checkboxes of §3: how many are closed (task_boxes), and how many there are.
# Returns   : (done, total).
sub task_counts
{
    my ($doc) = @_;
    my @boxes = task_boxes($doc);
    return ( scalar( grep { $_->{closed} } @boxes ), scalar(@boxes) );
}

# Usage     : my @open = open_tasks($doc)
# Purpose   : The §3 checkboxes not closed (task_boxes), their text as written.
# Returns   : List of texts.
sub open_tasks
{
    my ($doc) = @_;
    return map { $_->{text} } grep { !$_->{closed} } task_boxes($doc);
}

# Usage     : my $text = next_task($doc)
# Purpose   : The first open 'Task' checkbox of §3 (task_boxes), its text as written.
# Returns   : The text ('Task 3.3: …'); undef when every task is closed or §3 has none.
sub next_task
{
    my ($doc) = @_;
    foreach my $box ( task_boxes($doc) ) {
        next if $box->{closed} || $box->{text} !~ /^Task\b/;
        return $box->{text};
    }
    return;
}

1;
