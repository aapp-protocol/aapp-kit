package AAPP::Doc::Group;

use strict;
use warnings;
use utf8;
use 5.026;

use parent 'AAPP::Doc::Head';

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Doc::Ledger ();
use AAPP::Util ();

# A group plan's default sections in their order: [ number (undef: none), name (the key it is found by),
# heading, optional ].
our @SECTIONS = (
    [ 1,     'Goal',                   '## 1. Goal',                                0 ],
    [ 2,     'Shared Decisions',       '## 2. Shared Decisions',                    0 ],
    [ 3,     'Members & Order',        '## 3. Members & Order',                     0 ],
    [ undef, 'Architecture & Codemap', '## Architecture & Codemap',                 0 ],
    [ 4,     'Blast Radius',           '## 💥 4. Blast Radius & System Boundaries', 0 ],
    [ 5,     'Open Questions',         '## ❓ 5. Open Questions (Optional / Gate)',  1 ],
    [ undef, 'Amendments Ledger',      '## 📋 Amendments Ledger',                   0 ],
    [ 6,     'Change Log',             '## 📦 6. Change Log & Refinement History',  0 ],
);

# The chapters of a group plan by name, each the section it reads.
our %CHAPTERS = (
    goal                 => 'Goal',
    decisions            => 'Shared Decisions',
    members_order        => 'Members & Order',
    architecture_codemap => 'Architecture & Codemap',
    blast_radius         => 'Blast Radius',
    open_questions       => 'Open Questions',
    ledger               => 'Amendments Ledger',
    change_log           => 'Change Log',
);

# The line that ends a group plan's specification, and the positions a member is placed at.
our $SPEC_END  = '<!-- AAPP-GROUP-SPEC:END -->';
our @POSITIONS = ( 'top', 'last', 'before', 'after' );

# '## Architecture & Codemap': the files whose sections a group takes over or removes, the subsection of
# the removals, and the base line above an entry.
our @DOCS_FILES  = ( 'ARCHITECTURE.md', '.agents/CODEMAP.md' );
our $REMOVE_NAME = 'Remove';
our $BASE_OPEN   = '<!-- aapp-base: ';
our $BASE_CLOSE  = ' -->';

# The values of a group's '* **Landing:**' field: where its members start and land.
our @LANDINGS = ( 'feature', 'parent' );

# The group body over AAPP::Doc::Head, which reads the document and owns its doc header and sections by
# name; it adds the group's own sections, its members and its specification. Read with
# AAPP::Doc::Head->plan_read($file) or from_text($text, $file).

# Usage     : my $key = $doc->section_key('## 3. Members & Order')
# Purpose   : The name a section is found by: a group default section's name when the heading's name is
#             it or starts with it, else the heading's own name (glyph and number removed).
# Returns   : The key.
sub section_key
{
    my ( $self, $line ) = @_;
    my $name = AAPP::Doc::section_key( $self, $line );
    foreach my $s (@SECTIONS) {
        my $key = $s->[1];
        return $key if $name eq $key || index( $name, "$key " ) == 0;
    }
    return $name;
}

# Usage     : my @lines = $doc->chapter('members_order')
# Purpose   : A chapter's lines after its heading, each with its ending; 'header' gives the title and the
#             doc header.
# Returns   : The lines (none for a missing section); dies on an unknown chapter name.
sub chapter
{
    my ( $self, $name ) = @_;
    if ( $name eq 'header' ) {
        return ( '# ' . $self->title() . $self->{eol}, $self->doc_header_lines() );
    }
    my $key = $CHAPTERS{$name} // die "AAPP: no group chapter '$name'\n";
    return $self->section_lines($key);
}

# ------------------------------------------------------------------------------
# Members & Order
# ------------------------------------------------------------------------------

# Usage     : my $m = member_parse('1. **P-156** (`P156-x.md`): the reader')
# Purpose   : A member line of '## 3. Members & Order', by index and substr: its number, '**P-<n>**', a
#             bracket (optional) whose first backticked part is its file, ': ' and its text.
# Returns   : { n, id, number, file, slug, description }, or undef for any other line.
sub member_parse
{
    my ($line) = @_;
    my $bare = AAPP::Doc::bare($line);
    my $dot  = index( $bare, '. **P-' );
    if ( $dot < 1 || substr( $bare, 0, $dot ) =~ /[^0-9]/ ) {
        return;
    }
    my $from  = $dot + 4;
    my $stars = index( $bare, '**', $from );
    return if $stars < 0;
    my $id     = substr( $bare, $from, $stars - $from );
    my $number = substr( $id, 2 );
    return if $number eq '' || $number =~ /[^0-9]/;
    my $rest = substr( $bare, $stars + 2 );
    my $file = '';
    if ( substr( $rest, 0, 2 ) eq ' (' ) {
        my $end = index( $rest, '): ', 2 );
        return if $end < 0;
        my $inside = substr( $rest, 2, $end - 2 );
        my $open   = index( $inside, '`' );
        my $close  = $open >= 0 ? index( $inside, '`', $open + 1 ) : -1;
        $file = $close > $open ? substr( $inside, $open + 1, $close - $open - 1 ) : '';
        $rest = substr( $rest, $end + 1 );
    }
    return if substr( $rest, 0, 2 ) ne ': ';
    my $slug = $file;
    $slug =~ s/\.md\z//;
    my $cut = index( $slug, '-' );
    $slug = $cut > 0 ? substr( $slug, $cut + 1 ) : '';
    return { n => substr( $bare, 0, $dot ) + 0, id => $id, number => $number + 0, file => $file, slug => $slug, description => substr( $rest, 2 ) };
}

# Usage     : my $line = member_render(\%m)
# Purpose   : A member line (without its ending), the form member_parse reads back.
# Returns   : The line.
sub member_render
{
    my ($m) = @_;
    return "$m->{n}. **$m->{id}**" . ( ( $m->{file} // '' ) ne '' ? " (`$m->{file}`)" : '' ) . ": $m->{description}";
}

# Usage     : my @at = $doc->_member_slots()
# Purpose   : The positions of the member lines in '## 3. Members & Order', in order.
# Returns   : The positions in the section's list (none when the section is missing).
sub _member_slots
{
    my ($self) = @_;
    my $list = $self->section_list('Members & Order') // return ();
    return grep { !ref( $list->[$_] ) && defined member_parse( $list->[$_] ) } 1 .. $#{$list};
}

# Usage     : my @members = $doc->members_order()
# Purpose   : The members of '## 3. Members & Order' in their order, each with its position (order).
# Returns   : List of { order, n, id, number, file, slug, description }.
sub members_order
{
    my ($self) = @_;
    my $list = $self->section_list('Members & Order') // return ();
    my $k    = 0;
    return map { { %{ member_parse( $list->[$_] ) }, order => ++$k } } $self->_member_slots();
}

# Usage     : my $doc = AAPP::Doc::Group->group_doc($file)
# Purpose   : A group plan's document; a missing file, or a plan of another type, reads as an empty group
#             document, whose answers are the defaults.
# Returns   : The document.
sub group_doc
{
    my ( $class, $file ) = @_;
    my $doc = $class->plan_doc($file);
    return $doc if $doc->isa($class);
    my ( undef, $empty ) = $class->from_text( '', $file );
    return $empty;
}

# Usage     : my @ids = $doc->header_members()
# Purpose   : The IDs the '* **Members:**' field lists, in their order.
# Returns   : List of 'P-<n>'.
sub header_members
{
    my ($self) = @_;
    my $value = $self->header('Members') // '';
    return grep { $_ ne '' && $_ ne 'none' } map { s/^\s+//r =~ s/\s+\z//r } split( /,/, $value );
}

# Usage     : my $landing = $doc->landing()
# Purpose   : Where the group's members start and land: its Landing value, or the first of @LANDINGS
#             ('feature') when it has none.
# Returns   : 'feature' or 'parent'.
sub landing
{
    my ($self) = @_;
    my $value = $self->header('Landing') // '';
    return $value ne '' ? $value : $LANDINGS[0];
}

# Usage     : my $branch = $doc->landing_branch()
# Purpose   : The branch the group's members start from and land on: its Feature Branch under 'feature',
#             its parent (the branch its Base records) under 'parent'.
# Returns   : The branch, or undef while the group has none (not started, or Feature Branch none).
sub landing_branch
{
    my ($self) = @_;
    return $self->base_branch() if $self->landing() eq 'parent';
    my $fb = $self->header('Feature Branch') // '';
    return $fb ne '' && $fb ne 'none' ? $fb : undef;
}

# Usage     : $doc->sync_members()
# Purpose   : Sets '* **Members:**' to the IDs of '## 3. Members & Order' in their order ('none' when
#             there is none).
# Returns   : 1
sub sync_members
{
    my ($self) = @_;
    my @ids = map { $_->{id} } $self->members_order();
    $self->set_header( 'Members', @ids ? join( ', ', @ids ) : 'none' );
    return 1;
}

# Usage     : $doc->_renumber()
# Purpose   : Gives every member line its position as its number, the rest of each line unchanged.
# Returns   : 1
sub _renumber
{
    my ($self) = @_;
    my $list = $self->section_list('Members & Order') // return 1;
    my $k    = 0;
    foreach my $at ( $self->_member_slots() ) {
        my $line = $list->[$at];
        $list->[$at] = ++$k . substr( $line, index( $line, '. **P-' ) );
    }
    return 1;
}

# Usage     : my ($rc, $at_or_message) = $doc->_slot_for('before', 'P-12')
# Purpose   : Where a member line goes in '## 3. Members & Order': before or after a member, first or
#             last (after the section's text when it has no member yet).
# Returns   : (RETURN_OK, $position) or (RETURN_FAIL, $message).
sub _slot_for
{
    my ( $self, $where, $anchor ) = @_;
    my $list = $self->section_list('Members & Order') // return ( RETURN_FAIL, "the group has no '## 3. Members & Order' section" );
    my @slots = $self->_member_slots();
    if ( $where eq 'before' || $where eq 'after' ) {
        my ($at) = grep { member_parse( $list->[$_] )->{id} eq ( $anchor // '' ) } @slots;
        return ( RETURN_FAIL, ( $anchor // '' ) . ' is not a member of the group' ) if !defined $at;
        return ( RETURN_OK, $where eq 'before' ? $at : $at + 1 );
    }
    if ( !@slots ) {
        return ( RETURN_OK, AAPP::Doc::content_end($list) );
    }
    return ( RETURN_OK, $where eq 'top' ? $slots[0] : $slots[-1] + 1 );
}

# Usage     : my ($rc, $message) = $doc->add_member('P-12', 'P12-x.md', 'after', 'P-9', 'the reader')
# Purpose   : Places a new member line in '## 3. Members & Order' (top, last, before or after a member),
#             renumbers the members and syncs '* **Members:**'.
# Returns   : (RETURN_OK, '') or (RETURN_FAIL, $message), the document unchanged on a refusal.
sub add_member
{
    my ( $self, $pid, $file, $where, $anchor, $text ) = @_;
    if ( grep { $_->{id} eq $pid } $self->members_order() ) {
        return ( RETURN_FAIL, "$pid is already a member of the group" );
    }
    my ( $rc, $at ) = $self->_slot_for( $where, $anchor );
    return ( $rc, $at ) if $rc != RETURN_OK;
    my $list = $self->section_list('Members & Order');
    AAPP::Doc::insert( $list, undef, $at, member_render( { n => 0, id => $pid, file => $file, description => $text } ) . $self->{eol} );
    $self->_renumber();
    $self->sync_members();
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $message) = $doc->reorder_member('P-12', 'top')
# Purpose   : Moves a member line to a new position (top, last, before or after another member),
#             renumbers the members and syncs '* **Members:**'.
# Returns   : (RETURN_OK, '') or (RETURN_FAIL, $message), the document unchanged on a refusal.
sub reorder_member
{
    my ( $self, $pid, $where, $anchor ) = @_;
    if ( defined $anchor && $anchor eq $pid ) {
        return ( RETURN_FAIL, "$pid cannot be placed $where itself" );
    }
    my $list = $self->section_list('Members & Order') // return ( RETURN_FAIL, "the group has no '## 3. Members & Order' section" );
    my ($from) = grep { member_parse( $list->[$_] )->{id} eq $pid } $self->_member_slots();
    return ( RETURN_FAIL, "$pid is not a member of the group" ) if !defined $from;
    my ( $rc, $check ) = $self->_slot_for( $where, $anchor );
    return ( $rc, $check ) if $rc != RETURN_OK;
    my $line = $list->[$from];
    AAPP::Doc::remove( $list, undef, $from, 1 );
    my ( undef, $at ) = $self->_slot_for( $where, $anchor );
    AAPP::Doc::insert( $list, undef, $at, $line );
    $self->_renumber();
    $self->sync_members();
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $message) = $doc->remove_member('P-12')
# Purpose   : Takes a member line out of '## 3. Members & Order', renumbers the members and syncs
#             '* **Members:**'.
# Returns   : (RETURN_OK, '') or (RETURN_FAIL, $message).
sub remove_member
{
    my ( $self, $pid ) = @_;
    my $list = $self->section_list('Members & Order') // return ( RETURN_FAIL, "the group has no '## 3. Members & Order' section" );
    my ($at) = grep { member_parse( $list->[$_] )->{id} eq $pid } $self->_member_slots();
    return ( RETURN_FAIL, "$pid is not a member of the group" ) if !defined $at;
    AAPP::Doc::remove( $list, undef, $at, 1 );
    $self->_renumber();
    $self->sync_members();
    return ( RETURN_OK, '' );
}

# ------------------------------------------------------------------------------
# Architecture & Codemap
# ------------------------------------------------------------------------------

# Usage     : my ($commit, $checksum) = base_parse($base)
# Purpose   : A base line's value '<commit> <checksum>': a full or shortened commit id and a sha256.
# Returns   : Both, or () for 'new' and any other text.
sub base_parse
{
    my ($base) = @_;
    my ( $commit, $sum, $more ) = split( / /, $base );
    return () if !defined $sum || defined $more || length($commit) < 7 || length($sum) != 64 || "$commit$sum" =~ /[^0-9a-f]/;
    return ( $commit, $sum );
}

# Usage     : my ($file, $heading) = removal_parse('- `ARCHITECTURE.md` · § ## Old Part')
# Purpose   : A line of the '### Remove' list on its first separator: a file of @DOCS_FILES in backticks,
#             then the heading with its '#' marks, whatever signs it holds.
# Returns   : Both, or () for any other line.
sub removal_parse
{
    my ($line) = @_;
    my $bare = AAPP::Doc::bare($line) =~ s/\s+\z//r;
    my $cut  = index( $bare, '` · § ' );
    return () if substr( $bare, 0, 3 ) ne '- `' || $cut < 4;
    my $file    = substr( $bare, 3, $cut - 3 );
    my $heading = substr( $bare, $cut + 6 );
    return () if !defined( ( AAPP::Doc::heading($heading) )[0] ) || !grep { $_ eq $file } @DOCS_FILES;
    return ( $file, $heading );
}

# Usage     : my @entries = $doc->_docs_entries()
# Purpose   : The entries of '## Architecture & Codemap': each fenced section under its '### <file>' and
#             each line under '### Remove', with the base line above it. Under '### Remove' blank lines,
#             comments, rules, emphasised text and 'No changes.' are no entries.
# Returns   : ({ type ('section', 'removal' or 'unread'), file, heading, base, base_at, at }, ...): the
#             positions are the section list's, base_at undef without a base line.
sub _docs_entries
{
    my ($self) = @_;
    my $list = $self->section_list('Architecture & Codemap') // return ();
    my ( $under, $base, $base_at ) = ( '', '' );
    my @entries;
    foreach my $i ( 1 .. $#{$list} ) {
        my $item = $list->[$i];
        my $entry;
        if ( ref($item) ) {
            my $first = AAPP::Doc::bare( $item->{lines}[1] // '' );
            $entry = $under eq $REMOVE_NAME ? { type => 'unread', file => '', heading => AAPP::Doc::bare( $item->{lines}[0] ) } : { type => 'section', file => $under, heading => $first };
        } else {
            my $line = AAPP::Doc::bare($item) =~ s/\s+\z//r;
            my ( $level, $name ) = AAPP::Doc::heading($line);
            if ( defined $level && $level == 3 ) {
                ( $under, $base, $base_at ) = ( $name, '', undef );
            } elsif ( index( $line, $BASE_OPEN ) == 0 && substr( $line, -length($BASE_CLOSE) ) eq $BASE_CLOSE ) {
                $base    = substr( $line, length($BASE_OPEN), -length($BASE_CLOSE) );
                $base    = '' if $base ne 'new' && !base_parse($base);
                $base_at = $i;
            } elsif ( $under eq $REMOVE_NAME && $line =~ /\S/ && $line !~ /^(?:<!--|---\z|\*[^ ]|No changes\.\z)/ ) {
                my ( $file, $heading ) = removal_parse($line);
                $entry = defined $file ? { type => 'removal', file => $file, heading => $heading } : { type => 'unread', file => '', heading => $line };
            }
        }
        next if !$entry;
        push @entries, { %{$entry}, base => $base, base_at => $base_at, at => $i };
        ( $base, $base_at ) = ( '', undef );
    }
    return @entries;
}

# Usage     : my @sections = $doc->docs_sections('ARCHITECTURE.md')
# Purpose   : The fenced sections a group takes over in a file, in their order.
# Returns   : ({ heading, lines, base }, ...): the lines inside the fence without their endings, its
#             heading line the first; base '<commit> <checksum>', 'new', or '' without a readable base line.
sub docs_sections
{
    my ( $self, $file ) = @_;
    my $list = $self->section_list('Architecture & Codemap') // return ();
    my @sections;
    foreach my $e ( grep { $_->{type} eq 'section' && $_->{file} eq $file } $self->_docs_entries() ) {
        my @lines = map { AAPP::Doc::bare($_) } @{ $list->[ $e->{at} ]{lines} };
        push @sections, { heading => $e->{heading}, lines => [ @lines[ 1 .. $#lines - 1 ] ], base => $e->{base} };
    }
    return @sections;
}

# Usage     : my ($removals, $unread) = $doc->docs_removals()
# Purpose   : The '### Remove' list: the sections a group removes, and the lines there it cannot read.
# Returns   : (array ref of { file, heading, base }, array ref of lines).
sub docs_removals
{
    my ($self) = @_;
    my @entries  = $self->_docs_entries();
    my @removals = map { +{ file => $_->{file}, heading => $_->{heading}, base => $_->{base} } } grep { $_->{type} eq 'removal' } @entries;
    return ( \@removals, [ map { $_->{heading} } grep { $_->{type} eq 'unread' } @entries ] );
}

# Usage     : my ($entries, $outside) = $doc->docs_split()
# Purpose   : '## Architecture & Codemap' as its entries and the text around them. Base lines, the
#             specification delimiter, 'No changes.', the '### Remove' heading and blank lines are neither.
# Returns   : (hash ref of "<file>\0<heading>" => { type, file, heading, text, base }, array ref of lines);
#             the texts of two entries under one key are joined.
sub docs_split
{
    my ($self) = @_;
    my $list = $self->section_list('Architecture & Codemap') // return ( {}, [] );
    my %at = map { $_->{at} => $_ } grep { $_->{type} ne 'unread' } $self->_docs_entries();
    my ( %entries, @outside );
    foreach my $i ( 1 .. $#{$list} ) {
        my @lines = map { AAPP::Doc::bare($_) } $self->_flatten( $list->[$i] );
        if ( my $e = $at{$i} ) {
            my $key  = "$e->{file}\0$e->{heading}";
            my $text = join( "\n", $e->{type} eq 'section' ? @lines[ 1 .. $#lines - 1 ] : @lines );
            $text = "$entries{$key}{text}\n$text" if $entries{$key};
            $entries{$key} = { type => $e->{type}, file => $e->{file}, heading => $e->{heading}, base => $e->{base}, text => $text };
            next;
        }
        foreach my $line ( grep {/\S/} @lines ) {
            next if index( $line, $BASE_OPEN ) == 0 || $line eq $SPEC_END || $line =~ /\ANo changes\.\s*\z/;
            my ( $level, $name ) = AAPP::Doc::heading($line);
            next if defined $level && $level == 3 && $name eq $REMOVE_NAME;
            push @outside, $line;
        }
    }
    return ( \%entries, \@outside );
}

# Usage     : my @parts = $doc->parts_beside_docs()
# Purpose   : The document's parts as text, to compare two states of it: the title with the header, then
#             each section; '## Architecture & Codemap' holds its lines outside the entries only (docs_split).
# Returns   : ([ 'the header' or the heading line, $text ], ...) in their order.
sub parts_beside_docs
{
    my ($self) = @_;
    my ( $head, @sections ) = @{ $self->{blocks} };
    my @texts = map { [ AAPP::Doc::bare( $_->[0] ), join( '', $self->_flatten($_) ) ] } @sections;
    my $docs  = $self->section_list('Architecture & Codemap');
    foreach my $i ( 0 .. $#sections ) {
        next if !$docs || $sections[$i] != $docs;
        $texts[$i][1] = join( "\n", @{ ( $self->docs_split() )[1] } );
    }
    my @lines = $self->lines();
    my $count = 0;
    $count += scalar( $self->_flatten($_) ) for @sections;
    return ( [ 'the header', join( '', @lines[ 0 .. $#lines - $count ] ) ], @texts );
}

# Usage     : my $ok = $doc->set_docs_base('ARCHITECTURE.md', '## Modules', 'new')
# Purpose   : Writes the base line above a section or a '### Remove' line, in place of the one it has.
# Returns   : 1, or 0 when the group holds no such entry.
sub set_docs_base
{
    my ( $self, $file, $heading, $base ) = @_;
    my ($e) = grep { $_->{type} ne 'unread' && $_->{file} eq $file && $_->{heading} eq $heading } $self->_docs_entries();
    return 0 if !$e;
    my $list = $self->section_list('Architecture & Codemap');
    my ( $at, $n ) = defined $e->{base_at} ? ( $e->{base_at}, 1 ) : ( $e->{at}, 0 );
    AAPP::Doc::replace( $list, undef, $at, $n, $BASE_OPEN . $base . $BASE_CLOSE . $self->{eol} );
    return 1;
}

# Usage     : my $ok = $doc->set_docs_section('ARCHITECTURE.md', '## Modules', \@lines)
# Purpose   : Writes a section's text inside its fence; the fence grows when a line of the text would
#             close it.
# Returns   : 1, or 0 when the group holds no such section.
sub set_docs_section
{
    my ( $self, $file, $heading, $lines ) = @_;
    my ($e) = grep { $_->{type} eq 'section' && $_->{file} eq $file && $_->{heading} eq $heading } $self->_docs_entries();
    return 0 if !$e;
    my $item = $self->section_list('Architecture & Codemap')->[ $e->{at} ];
    my ( $open, $close ) = @{ $item->{lines} }[ 0, -1 ];
    my $char  = substr( $open, 0, 1 );
    my $width = sub { return length( ( $_[0] =~ /^\s*(\Q$char\E*)/ )[0] ) };
    my ($longest) = sort { $b <=> $a } 0, map { $width->($_) } @{$lines};
    my $grow = $longest - $width->($open) + 1;
    ( $open, $close ) = map { $char x $grow . $_ } $open, $close if $longest >= $AAPP::Doc::FENCE_MIN && $grow > 0;
    $item->{lines} = [ $open, ( map { AAPP::Doc::bare($_) . $self->{eol} } @{$lines} ), $close ];
    return 1;
}

# ------------------------------------------------------------------------------
# The specification
# ------------------------------------------------------------------------------

# Usage     : my @lines = $doc->_spec_lines()
# Purpose   : The lines from the title up to the specification delimiter (a line of a block, never inside
#             a fence item), the delimiter left out.
# Returns   : The lines, or undef when the document has no delimiter.
sub _spec_lines
{
    my ($self) = @_;
    my @before;
    foreach my $item ( map { ref($_) eq 'ARRAY' ? @{$_} : $_ } map { @{$_} } @{ $self->{blocks} } ) {
        return \@before if !ref($item) && AAPP::Doc::bare($item) eq $SPEC_END;
        push @before, $self->_flatten($item);
    }
    return;
}

# Usage     : my @lines = $doc->decision_lines()
# Purpose   : The decision lines of the '## 📋 Amendments Ledger' section's '### Decisions'.
# Returns   : The lines, without their endings.
sub decision_lines
{
    my ($self) = @_;
    my $sub = $self->sub_block( 'Amendments Ledger', 'Decisions' ) // return ();
    return grep { defined AAPP::Doc::Ledger::decision_parse($_) } map { AAPP::Doc::bare($_) } $self->_flatten($sub);
}

# Usage     : my ($rc, $text_or_message) = $doc->render_spec()
# Purpose   : The group's specification: everything above the delimiter, then '## Approved Decisions'
#             with the ledger's decision lines when it has any; no request line and no change log.
# Returns   : (RETURN_OK, $text) or (RETURN_FAIL, $message) when the delimiter is missing.
sub render_spec
{
    my ($self) = @_;
    my $spec = $self->_spec_lines() // return ( RETURN_FAIL, "the group plan has no $SPEC_END line" );
    my $text = join( '', @{$spec} );
    my @d    = $self->decision_lines();
    if (@d) {
        my $eol = $self->{eol};
        $text =~ s/\s+\z//;
        $text .= "$eol$eol## Approved Decisions$eol" . join( '', map { "$_$eol" } @d );
    }
    return ( RETURN_OK, $text );
}

# Usage     : my ($rc, $data_or_message) = $doc->spec_data()
# Purpose   : The specification as data: goal, shared decisions, members, the Architecture & Codemap
#             text and the ledger's decisions.
# Returns   : (RETURN_OK, \%data) or (RETURN_FAIL, $message) when the delimiter is missing.
sub spec_data
{
    my ($self) = @_;
    $self->_spec_lines() // return ( RETURN_FAIL, "the group plan has no $SPEC_END line" );
    my $text = sub { my $t = join( '', grep { AAPP::Doc::bare($_) ne $SPEC_END } $self->chapter( $_[0] ) ); $t =~ s/\A\s+//; $t =~ s/[\s-]+\z//; return $t };
    my %data = (
        goal                     => $text->('goal'),
        shared_decisions         => $text->('decisions'),
        members                  => [ map { { order => $_->{order}, id => $_->{id}, file => $_->{file}, description => $_->{description} } } $self->members_order() ],
        architecture_and_codemap => $text->('architecture_codemap'),
        decisions                => [ map { AAPP::Doc::Ledger::decision_parse($_) } $self->decision_lines() ],
    );
    return ( RETURN_OK, \%data );
}

# ------------------------------------------------------------------------------
# The block order check
# ------------------------------------------------------------------------------

# Usage     : my @problems = $doc->order_check()
# Purpose   : The block order check of a group plan: its default sections once each, in their order, the
#             required ones present; a numbered level-2 heading carries its default section's name; the
#             group's own sections carry no number; a Landing field holds a value of @LANDINGS. Headings
#             inside code fences are text.
# Returns   : The problems, each "line <n>: <what>"; none for a standard group plan.
sub order_check
{
    my ($self) = @_;
    return () if ( $self->{type} // '' ) ne 'group';
    my @problems;
    my $landing = $self->header('Landing');
    my ( $ok, $why ) = defined $landing && $landing ne '' ? AAPP::Util::allow_list( $landing, \@LANDINGS ) : (RETURN_OK);
    if ( $ok != RETURN_OK ) {
        my @lines = $self->lines();
        my ($at) = grep { index( $lines[$_], '* **Landing:**' ) == 0 } 0 .. $#lines;
        push @problems, 'line ' . ( $at + 1 ) . ": the Landing value $why";
    }
    my $note = sub { my ( $order, $what ) = @_; push @problems, 'line ' . $self->line_number( $order, 0 ) . ": $what" };
    my %rank = map { $SECTIONS[$_][1] => $_ } 0 .. $#SECTIONS;
    my %num  = map { defined $_->[0] ? ( $_->[1] => $_->[0] ) : () } @SECTIONS;
    my %name = map { defined $_->[0] ? ( $_->[0] => $_->[1] ) : () } @SECTIONS;
    my %seen;
    my $prev = -1;
    my $end  = defined $self->{custom} ? $self->{custom} - 1 : $#{ $self->{blocks} };
    foreach my $b ( 1 .. $end ) {
        my $line = $self->{blocks}[$b][0];
        my $key  = $self->section_key($line);
        my $n    = AAPP::Doc::heading_number($line);
        if ( defined $rank{$key} ) {
            $note->( $b, "the section '$key' appears twice" ) if $seen{$key}++;
            $note->( $b, "the section '$key' is out of order" ) if $rank{$key} < $prev;
            $prev = $rank{$key} if $rank{$key} > $prev;
            if ( defined $n && ( $num{$key} // -1 ) != $n ) {
                $note->( $b, "the section '$key' carries the number $n" . ( defined $num{$key} ? ", not $num{$key}" : '; it carries none' ) );
            }
        } elsif ( defined $n ) {
            $note->( $b, "the section '$key' carries the number $n of '" . ( $name{$n} // 'no default section' ) . "'; a group's own sections carry no number" );
        }
    }
    foreach my $s ( grep { !$_->[3] } @SECTIONS ) {
        if ( !defined $self->section( $s->[1] ) ) {
            $note->( 0, "the section '$s->[1]' is missing" );
        }
    }
    return @problems;
}

1;
