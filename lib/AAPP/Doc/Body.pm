package AAPP::Doc::Body;

use strict;
use warnings;
use utf8;
use 5.026;

use parent 'AAPP::Doc::Head';

# The document body, under its head (AAPP::Doc::Head): sections by name, their level-3 sub-blocks, and
# line edits in the body, driven by the type's section table. A type's module (AAPP::Doc::Plan,
# AAPP::Doc::Group) declares its table and adds its own lines; a document of no type is read into this
# module, which has no table.

# ------------------------------------------------------------------------------
# The section table
# ------------------------------------------------------------------------------

# Usage     : my @rows = $doc->section_table()  or  AAPP::Doc::Plan->section_table()
# Purpose   : The type's default sections in their order: [ number (undef: none), name (the key it is
#             found by), heading, optional ]. A type's module overrides it.
# Returns   : The rows; none here.
sub section_table
{
    return ();
}

# Usage     : my @types = $doc->checked_types()
# Purpose   : The types the block order check applies to; '' stands for a document of no type. A type's
#             module overrides it; the first names the type in the check's wording.
# Returns   : The types; none here.
sub checked_types
{
    return ();
}

# Usage     : my $key = $doc->section_key('## 📦 6. Change Log & Refinement History')
# Purpose   : The name a section is found by: a default section's name when the heading's name is it or
#             starts with it, else the heading's own name (glyph and number removed).
# Returns   : The key.
sub section_key
{
    my ( $self, $line ) = @_;
    my $name = $self->SUPER::section_key($line);
    foreach my $row ( $self->section_table() ) {
        my $key = $row->[1];
        return $key if $name eq $key || index( $name, "$key " ) == 0;
    }
    return $name;
}

# Usage     : my $heading = AAPP::Doc::Plan->default_heading('Blast Radius')
# Purpose   : A default section's heading line (without its ending), by its name.
# Returns   : The heading; undef for a name that is no default section.
sub default_heading
{
    my ( $class, $key ) = @_;
    my ($row) = grep { $_->[1] eq $key } $class->section_table();
    return $row ? $row->[2] : undef;
}

# Usage     : my $order = $doc->add_section('Implementation Review')
# Purpose   : A default section placed at its row's place in the table (before the first section of a
#             later row, else before the custom block), its heading and a blank line; nothing when it is
#             there.
# Returns   : The section's block order; undef for a name that is no default section.
sub add_section
{
    my ( $self, $key ) = @_;
    my $have = $self->section($key);
    return $have if defined $have;
    my @table = $self->section_table();
    my %rank  = map { $table[$_][1] => $_ } 0 .. $#table;
    return if !defined $rank{$key};
    my $eol  = $self->{eol};
    my $last = defined $self->{custom} ? $self->{custom} : scalar( @{ $self->{blocks} } );
    my $at   = $last;
    foreach my $b ( 1 .. $last - 1 ) {
        my $r = $rank{ $self->section_key( $self->{blocks}[$b][0] ) };
        if ( defined $r && $r > $rank{$key} ) {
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
    AAPP::Doc::insert( $self->{blocks}, $self->{headers}, $at, [ $table[ $rank{$key} ][2] . $eol, $eol ] );
    $self->{custom}++ if defined $self->{custom};
    $self->{headers}{$key} = $at;
    return $at;
}

# Usage     : my @problems = $doc->order_check()
# Purpose   : The block order check: nothing for a type outside checked_types(); else the head check
#             (AAPP::Doc::Head), the section check, and the type's lines_check().
# Returns   : The problems, each "line <n>: <what>"; none for a standard document.
sub order_check
{
    my ($self) = @_;
    my $type = $self->type() // '';
    return () if !grep { $_ eq $type } $self->checked_types();
    return ( $self->head_check(), $self->sections_check(), $self->lines_check() );
}

# Usage     : my @problems = $doc->lines_check()
# Purpose   : The type's structured lines that do not read back through their parsers. A type's module
#             overrides it.
# Returns   : The problems; none here.
sub lines_check
{
    return ();
}

# Usage     : my @problems = $doc->sections_check()
# Purpose   : The section part of the block order check: each default section once, in table order, its
#             number as the table says (none where it has none), the type's own sections without a
#             number, every mandatory section present. Headings inside code fences are text.
# Returns   : The problems, each "line <n>: <what>".
sub sections_check
{
    my ($self) = @_;
    my @problems;
    my $note  = sub { my ( $order, $what ) = @_; push @problems, 'line ' . $self->line_number( $order, 0 ) . ": $what" };
    my $word  = $self->type() // ( $self->checked_types() )[0];
    my @table = $self->section_table();
    my %rank  = map { $table[$_][1] => $_ } 0 .. $#table;
    my %num   = map { defined $_->[0] ? ( $_->[1] => $_->[0] ) : () } @table;
    my %name  = map { defined $_->[0] ? ( $_->[0] => $_->[1] ) : () } @table;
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
            $note->( $b, "the section '$key' carries the number $n of '" . ( $name{$n} // 'no default section' ) . "'; a $word\'s own sections carry no number" );
        }
    }
    foreach my $row ( grep { !$_->[3] } @table ) {
        $note->( 0, "the section '$row->[1]' is missing" ) if !defined $self->section( $row->[1] );
    }
    return @problems;
}

# ------------------------------------------------------------------------------
# Sections by name
# ------------------------------------------------------------------------------

# Usage     : my $order = $doc->section('Implementation Review')
# Purpose   : A section's block order, found by name.
# Returns   : The order, or undef when the section is not there.
sub section
{
    my ( $self, $key ) = @_;
    return $self->{headers}{$key};
}

# Usage     : my @keys = $doc->sections()
# Purpose   : The level-2 sections in their order in the file (by key), the custom section left out.
# Returns   : The keys.
sub sections
{
    my ($self) = @_;
    my $last = defined $self->{custom} ? $self->{custom} - 1 : $#{ $self->{blocks} };
    return map { $self->section_key( $self->{blocks}[$_][0] ) } 1 .. $last;
}

# Usage     : my ($key, $heading) = $doc->section_of_line(42)
# Purpose   : The section a line of the file (1-based) is in: its key and heading line; block 0 gives
#             ('header', 'header').
# Returns   : (key, heading without its ending).
sub section_of_line
{
    my ( $self, $n ) = @_;
    my $count = 0;
    foreach my $b ( 0 .. $#{ $self->{blocks} } ) {
        my @lines = $self->_flatten( $self->{blocks}[$b] );
        $count += @lines;
        next if $count < $n && $b < $#{ $self->{blocks} };
        return ( 'header', 'header' ) if $b == 0;
        my $heading = AAPP::Doc::bare( $lines[0] );
        return ( $self->section_key($heading), $heading );
    }
    return ( 'header', 'header' );
}

# Usage     : my @lines = $doc->section_lines('Change Log')
# Purpose   : A section's lines after its heading, each with its ending (fence items as their lines).
# Returns   : The lines (none when the section is not there).
sub section_lines
{
    my ( $self, $key ) = @_;
    my $order = $self->section($key) // return ();
    my @lines = $self->_flatten( $self->{blocks}[$order] );
    shift @lines;
    return @lines;
}

# Usage     : my $list = $doc->section_list('Change Log')
# Purpose   : A section's own list (its heading line first), for the forms.
# Returns   : The array ref, or undef when the section is not there.
sub section_list
{
    my ( $self, $key ) = @_;
    my $order = $self->section($key) // return;
    return $self->{blocks}[$order];
}

# Usage     : my @lines = $doc->section_text('Implementation Review')
# Purpose   : A section found by name, heading included, lines bare; a heading inside a code fence neither
#             starts nor ends one.
# Returns   : List of lines (none when the document has no such section).
sub section_text
{
    my ( $self, $key ) = @_;
    my $list = $self->section_list($key) // return ();
    return ( AAPP::Doc::bare( $list->[0] ), map { AAPP::Doc::bare($_) } $self->section_lines($key) );
}

# Usage     : my @lines = $doc->sub_lines('Scope Requests' [, $with_note [, $key]])
# Purpose   : The lines under each level-3 heading of that name (glyph removed; with $with_note also the
#             name followed by ' (…)'), up to the next heading, in the section found by $key or in every
#             section before the custom one; heading lines and fence items left out, lines bare.
# Returns   : List of lines.
sub sub_lines
{
    my ( $self, $name, $with_note, $key ) = @_;
    my $last = defined $self->{custom} ? $self->{custom} - 1 : $#{ $self->{blocks} };
    my @orders = defined $key ? grep {defined} $self->section($key) : 1 .. $last;
    my @out;
    foreach my $order (@orders) {
        my $in = 0;
        foreach my $line ( map { AAPP::Doc::bare($_) } body_lines( $self->{blocks}[$order] ) ) {
            my ( $level, $text ) = AAPP::Doc::heading($line);
            if ( defined $level ) {
                $in = $level == 3 && ( $text eq $name || ( $with_note && ( index( $text, "$name (" ) == 0 || index( $text, "$name(" ) == 0 ) ) ) ? 1 : 0;
                next;
            }
            push @out, $line if $in;
        }
    }
    return @out;
}

# Usage     : my $ok = $doc->remove_section('Architecture & Codemap')
# Purpose   : Removes a section (its heading and every line up to the next level-2 heading).
# Returns   : 1, or 0 when the section is not there.
sub remove_section
{
    my ( $self, $key ) = @_;
    my $order = $self->section($key) // return 0;
    AAPP::Doc::remove( $self->{blocks}, $self->{headers}, $order, 1 );
    $self->{custom}-- if defined $self->{custom} && $self->{custom} > $order;
    return 1;
}

# Usage     : my ($list, $index) = $doc->sub_blocks('Blast Radius')
# Purpose   : A section's level-3 sub-blocks, read from its list each call: the list keeps its heading
#             and the items before the first '### ', then one list per level-3 heading (a fence item stays
#             in the sub-block it sits in). A sub-block already cut stands as it is; a '### ' line still
#             in the list is cut here, and a line after a sub-block joins it, as a fresh read nests it.
#             The index gives each sub-block's name (glyph removed) its position.
# Returns   : (the section's list, its index hash), or () when the section is not there.
sub sub_blocks
{
    my ( $self, $key ) = @_;
    my $order = $self->section($key) // return ();
    my $list  = $self->{blocks}[$order];
    my ( @out, %index, $cur );
    foreach my $item ( @{$list} ) {
        my $first = ref($item) eq 'ARRAY' ? $item->[0] : $item;
        my ( $level, $name ) = ref($first) ? () : AAPP::Doc::heading($first);
        if ( defined $level && $level == 3 ) {
            $cur = ref($item) eq 'ARRAY' ? $item : [$item];
            push @out, $cur;
            $index{$name} //= $#out;
            next;
        }
        push @{ $cur // \@out }, $item;
    }
    @{$list} = @out;
    return ( $list, \%index );
}

# Usage     : my $sub = $doc->sub_block('Blast Radius', 'Target Files')
# Purpose   : A level-3 sub-block of a section, found by the start of its name ('Target Files' finds
#             '### 📂 Target Files (Modifications & Additions)').
# Returns   : The sub-block's list (its heading first), or undef.
sub sub_block
{
    my ( $self, $key, $name ) = @_;
    my ( $list, $index ) = $self->sub_blocks($key);
    return if !$list;
    foreach my $n ( sort { $index->{$a} <=> $index->{$b} } keys %{$index} ) {
        return $list->[ $index->{$n} ] if $n eq $name || index( $n, "$name " ) == 0;
    }
    return;
}

# Usage     : my $ok = $doc->sub_append('Blast Radius', 'Target Files', $line)
# Purpose   : Adds a line after the last entry of a level-3 sub-block (found by the start of its name).
# Returns   : 1, or 0 when the section or sub-block is missing.
sub sub_append
{
    my ( $self, $key, $name, $line ) = @_;
    my $sub = $self->sub_block( $key, $name ) or return 0;
    AAPP::Doc::insert( $sub, undef, AAPP::Doc::content_end($sub), $line . $self->{eol} );
    return 1;
}

# Usage     : my $ok = $doc->add_sub('Blast Radius', '### Amendments')
# Purpose   : Adds an empty level-3 sub-block at the end of a section's content (a blank line, its heading);
#             nothing when the section has one of that name.
# Returns   : 1, or 0 when the section is missing.
sub add_sub
{
    my ( $self, $key, $heading ) = @_;
    my ( $list, $index ) = $self->sub_blocks($key);
    return 0 if !$list;
    my ( undef, $name ) = AAPP::Doc::heading($heading);
    return 1 if defined $index->{$name};
    my $eol  = $self->{eol};
    my $host = ref( $list->[-1] ) eq 'ARRAY' ? $list->[-1] : $list;
    my @tail = splice( @{$host}, AAPP::Doc::content_end($host) );
    push @{$host}, $eol;
    AAPP::Doc::append( $list, [ $heading . $eol, @tail ] );
    $index->{$name} = $#{$list};
    return 1;
}

# Usage     : my $order = $doc->add_section_before('## 📋 Amendments Ledger', 'Change Log', @lines)
# Purpose   : A section of the given heading and lines (without endings) placed before the section named
#             (else before the custom block, else at the end); nothing when a section of that name is there.
# Returns   : The section's block order.
sub add_section_before
{
    my ( $self, $heading, $before, @lines ) = @_;
    my $key  = $self->section_key($heading);
    my $have = $self->section($key);
    return $have if defined $have;
    my $at = $self->section($before) // $self->{custom} // scalar( @{ $self->{blocks} } );
    AAPP::Doc::insert( $self->{blocks}, $self->{headers}, $at, [ map { $_ . $self->{eol} } $heading, @lines ] );
    $self->{custom}++ if defined $self->{custom} && $at <= $self->{custom};
    $self->{headers}{$key} = $at;
    return $at;
}

# ------------------------------------------------------------------------------
# The one walk and checkbox lines
# ------------------------------------------------------------------------------

# Usage     : my @lines = AAPP::Doc::Body::body_lines($list)
# Purpose   : The lines of a list in order, descending its sub-blocks (arrays) and skipping its other
#             items (fence items and the other hashes); each line as it stands.
# Returns   : The lines.
sub body_lines
{
    my ($list) = @_;
    return map { ref($_) eq 'ARRAY' ? body_lines($_) : ref($_) ? () : $_ } @{$list};
}

# Usage     : my $box = AAPP::Doc::Body::checkbox_parse('- [x] Task 1.1: the reader')
# Purpose   : A checkbox line: '- [ ]' or '* [ ]' after any indent, ticked by 'x' or 'X'.
# Returns   : { ticked (1 or 0), text (after the box, without its ending) }, or undef for any other line.
sub checkbox_parse
{
    my ($line) = @_;
    my $item = AAPP::Doc::bare($line) =~ s/^\s+//r;
    return if length($item) < 5 || index( '-*', substr( $item, 0, 1 ) ) < 0 || substr( $item, 1, 2 ) ne ' [' || substr( $item, 4, 1 ) ne ']';
    my $tick = substr( $item, 3, 1 );
    return if index( ' xX-', $tick ) < 0;
    return { ticked => index( 'xX', $tick ) >= 0 ? 1 : 0, dropped => $tick eq '-' ? 1 : 0, text => substr( $item, 5 ) =~ s/^ //r };
}

# ------------------------------------------------------------------------------
# Line edits in the body
# ------------------------------------------------------------------------------

# Usage     : my $ok = $doc->replace_line($old, $new)
# Purpose   : Replaces the first line of a section (or sub-block) that reads $old (endings aside) by $new.
# Returns   : 1, or 0 when no line reads $old.
sub replace_line
{
    my ( $self, $old, $new ) = @_;
    return $self->_line_at(
        $old,
        sub {
            my ( $list, $i ) = @_;
            my $end = substr( $list->[$i], length( AAPP::Doc::bare( $list->[$i] ) ) );
            $list->[$i] = $new . ( $end eq '' ? '' : $end );
            return 1;
        }
    );
}

# Usage     : my $ok = $doc->remove_line($old)
# Purpose   : Removes the first line of a section (or sub-block) that reads $old (endings aside).
# Returns   : 1, or 0 when no line reads $old.
sub remove_line
{
    my ( $self, $old ) = @_;
    return $self->_line_at( $old, sub { my ( $list, $i ) = @_; splice( @{$list}, $i, 1 ); return 1; } );
}

# Usage     : my $ok = $doc->_line_at($old, sub { my ($list, $index) = @_; ... })
# Purpose   : Finds the first line after block 0 that reads $old (endings aside), fence items skipped,
#             and hands its list and index to the code.
# Returns   : The code's answer, or 0 when no line reads $old.
sub _line_at
{
    my ( $self, $old, $code ) = @_;
    my $walk;
    $walk = sub {
        my ($list) = @_;
        foreach my $i ( 0 .. $#{$list} ) {
            my $item = $list->[$i];
            if ( ref($item) eq 'ARRAY' ) {
                my $found = $walk->($item);
                return $found if $found;
                next;
            }
            next if ref($item) || AAPP::Doc::bare($item) ne $old;
            return $code->( $list, $i );
        }
        return 0;
    };
    foreach my $b ( 1 .. $#{ $self->{blocks} } ) {
        my $found = $walk->( $self->{blocks}[$b] );
        return $found if $found;
    }
    return 0;
}

# ------------------------------------------------------------------------------
# Sections every type has
# ------------------------------------------------------------------------------

# Usage     : my @lines = $doc->open_questions()
# Purpose   : The unchecked questions (checkbox_parse) of the Open Questions section, fence items skipped.
# Returns   : The lines, without their endings.
sub open_questions
{
    my ($self) = @_;
    my $list = $self->section_list('Open Questions') // return ();
    return map { AAPP::Doc::bare($_) } grep { my $box = checkbox_parse($_); $box && !$box->{ticked} } body_lines($list);
}

# Usage     : $doc->change_log_add('2026-11-16', 'Plan frozen.')
# Purpose   : '* **<date>:** <text>' right under the Change Log heading (the newest first).
# Returns   : 1, or 0 when the document has no Change Log.
sub change_log_add
{
    my ( $self, $date, $text ) = @_;
    my $list = $self->section_list('Change Log') or return 0;
    AAPP::Doc::insert( $list, undef, 1, _change_log_line( $date, $text ) . $self->{eol} );
    return 1;
}

# Usage     : my $line = _change_log_line('2026-11-16', 'Plan frozen.')
# Purpose   : A Change Log line (without its ending).
# Returns   : '* **<date>:** <text>'.
sub _change_log_line
{
    my ( $date, $text ) = @_;
    return "* **$date:** $text";
}

1;
