package AAPP::Doc::Plan;

use strict;
use warnings;
use utf8;
use 5.026;

use parent 'AAPP::Doc';

use AAPP::Text ();

# The kinds a plan document's title names: the start of the level-1 heading's name, glyph removed.
our @KINDS = ( [ 'Group Plan P-', 'group' ], [ 'Plan P-', 'plan' ], [ 'Issue Fix #', 'fix' ], [ 'Amendment ', 'amendment' ] );

# Header fields of each kind, in their order: [ name, type, the field sharing its line ].
# type: 'default' always printed, 'group' when the plan is in a group, 'when-set' only with a value.
our %FIELDS = (
    plan => [
        [ 'Created', 'default', 'Last Refined' ], [ 'Last Refined', 'default' ],
        [ 'Target Issue / Milestone', 'default' ], [ 'Plan ID', 'default' ],
        [ 'Changelog', 'default' ], [ 'Commit Mode', 'default' ], [ 'Changelog Mode', 'default' ],
        [ 'Status', 'default' ], [ 'Aborted', 'when-set', 'Reason' ], [ 'Reason', 'when-set' ],
        [ 'Emergency Hotfixes', 'when-set' ], [ 'Blocked On', 'when-set' ], [ 'Also Closes', 'when-set' ],
        [ 'Base', 'default' ], [ 'Worktree', 'when-set' ], [ 'Group', 'group' ], [ 'Commits', 'default' ],
    ],
    group => [
        [ 'Created', 'default', 'Last Refined' ], [ 'Last Refined', 'default' ], [ 'Plan ID', 'default' ],
        [ 'Changelog', 'default' ], [ 'Commit Mode', 'default' ], [ 'Changelog Mode', 'default' ],
        [ 'Status', 'default' ], [ 'Aborted', 'when-set', 'Reason' ], [ 'Reason', 'when-set' ],
        [ 'Emergency Hotfixes', 'when-set' ], [ 'Blocked On', 'when-set' ], [ 'Also Closes', 'when-set' ],
        [ 'Base', 'default' ], [ 'Worktree', 'when-set' ], [ 'Feature Branch', 'when-set' ],
        [ 'Landing', 'default' ], [ 'Members', 'default' ], [ 'Commits', 'default' ],
    ],
    fix => [
        [ 'Plan ID', 'default' ], [ 'Target Issue / Milestone', 'default' ], [ 'Changelog', 'default' ],
        [ 'Status', 'default' ], [ 'Base', 'when-set' ], [ 'Worktree', 'when-set' ], [ 'Group', 'when-set' ],
        [ 'Commits', 'default' ],
    ],
    amendment => [
        [ 'Plan ID', 'default' ], [ 'Amendment', 'default' ], [ 'Status', 'default' ],
        [ 'Base', 'when-set' ], [ 'Worktree', 'when-set' ], [ 'Commits', 'default' ],
    ],
);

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

# The Blast Radius section's two path lists, as the template and the mini plans write them.
our $TARGETS_HEADING = '### 📂 Target Files (Modifications & Additions)';
our $OOB_HEADING     = '### 🛑 Out of Bounds (Do Not Touch)';

# The protocol block's markers, the custom block's marker and the heading the writer gives it.
our $PROTOCOL_START = '<!-- AAPP-PROTOCOL:START';
our $PROTOCOL_END   = '<!-- AAPP-PROTOCOL:END -->';
our $CUSTOM_MARKER  = '<!-- AAPP-CUSTOM -->';
our $CUSTOM_HEADING = 'Custom project additions';

# The known states at the end of a finding line, and the marks a Target Files entry may carry first.
our @FINDING_STATES = ( 'open', 'planned', 'done', 'declined: ' );
our @TARGET_MARKERS = ( 'NEW FILE', 'MODIFY', 'DELETE', 'ADD', 'REPLACE' );

# A level-2 block is its heading line and every line up to the next level-2 heading. Block 0 is the head
# block: the title line, then field hashes ({ kind => 'field' | 'stray' }) and the protocol entry
# ({ kind => 'protocol', lines }); %{ $doc->{head} } gives each field's position there.

# Usage     : my ($rc, $doc) = AAPP::Doc::Plan->plan_read($file)
# Purpose   : Reads a plan document (any of the four kinds) and cuts it into its blocks.
# Returns   : (RETURN_OK, $doc), or (RETURN_FAIL, $message).
sub plan_read
{
    my ( $class, $file ) = @_;
    return $class->doc_read($file);
}

# Usage     : $doc->cut(\@raw)
# Purpose   : The head block (title, fields, protocol entry), one block per level-2 heading outside a
#             fence, and the custom block from its marker to the end; lines move off the raw list.
# Returns   : 1
sub cut
{
    my ( $self, $raw ) = @_;
    my @inside = AAPP::Doc::fenced($raw);
    my @starts;
    my $custom;
    foreach my $i ( 0 .. $#{$raw} ) {
        next if $inside[$i];
        my $first = substr( $raw->[$i], 0, 1 );
        if ( $first eq '<' && AAPP::Doc::bare( $raw->[$i] ) eq $CUSTOM_MARKER ) {
            $custom = $i;
            last;
        }
        push @starts, $i if $first eq '#' && substr( $raw->[$i], 0, 3 ) eq '## ';
    }
    my @bounds = ( @starts, $custom // scalar( @{$raw} ) );
    my $taken  = 0;
    my @head   = splice( @{$raw}, 0, $bounds[0] );
    $taken += @head;
    $self->{head}    = {};
    $self->{headers} = {};
    $self->{blocks}  = [ $self->_cut_head( \@head ) ];
    foreach my $k ( 0 .. $#starts ) {
        my @section = splice( @{$raw}, 0, $bounds[ $k + 1 ] - $taken );
        $taken += @section;
        push @{ $self->{blocks} }, \@section;
        my $key = $self->section_key( $section[0] );
        $self->{headers}{$key} //= $#{ $self->{blocks} };
    }
    if ( @{$raw} ) {
        push @{ $self->{blocks} }, [ splice( @{$raw}, 0 ) ];
        $self->{custom} = $#{ $self->{blocks} };
    }
    return 1;
}

# Usage     : my $head = $doc->_cut_head(\@lines)
# Purpose   : The head block: the title line, a field hash per line with '*' at index 0, and from the first
#             other line to the end the protocol entry.
# Returns   : The head block's list.
sub _cut_head
{
    my ( $self, $lines ) = @_;
    my @head;
    if ( @{$lines} && substr( $lines->[0], 0, 2 ) eq '# ' ) {
        push @head, shift( @{$lines} );
        $self->{kind} = kind_of_title( $head[0] );
    } else {
        my ($title) = grep { substr( $_, 0, 2 ) eq '# ' } @{$lines};
        $self->{kind} = defined $title ? kind_of_title($title) : undef;
    }
    my $defs = $FIELDS{ $self->{kind} // '' } // [];
    my %join = map { $_->[2] ? ( $_->[0] => $_->[2] ) : () } @{$defs};
    while ( @{$lines} && substr( $lines->[0], 0, 1 ) eq '*' ) {
        my $line = shift( @{$lines} );
        my ( $name, $value ) = field_parse($line);
        if ( !defined $name ) {
            push @head, { kind => 'stray', line => $line };
            next;
        }
        my $partner = $join{$name};
        my $cut     = defined $partner ? index( $value, ' | **' ) : -1;
        if ( $cut >= 0 ) {
            my ( $pname, $pvalue ) = field_parse( '* ' . substr( $value, $cut + 3 ) );
            if ( defined $pname && $pname eq $partner ) {
                push @head, { kind => 'field', name => $name, value => substr( $value, 0, $cut ), line => $line, partner => $partner };
                push @head, { kind => 'field', name => $pname, value => $pvalue, joined => $name };
                next;
            }
        }
        push @head, { kind => 'field', name => $name, value => $value, line => $line };
    }
    if ( @{$lines} ) {
        push @head, { kind => 'protocol', lines => [ splice( @{$lines}, 0 ) ] };
    }
    $self->_index_head( \@head );
    return \@head;
}

# Usage     : $doc->_index_head(\@head)
# Purpose   : Rebuilds %{ $doc->{head} }: each field's name to its position in the head block.
# Returns   : 1
sub _index_head
{
    my ( $self, $head ) = @_;
    %{ $self->{head} } = ();
    foreach my $i ( 0 .. $#{$head} ) {
        my $item = $head->[$i];
        if ( ref($item) && $item->{kind} eq 'field' ) {
            $self->{head}{ $item->{name} } //= $i;
        }
    }
    return 1;
}

# Usage     : my $kind = kind_of_title('# 🗺️ Plan P-163: Plan Document Module')
# Purpose   : The kind a title names: its level-1 heading's name, glyph removed, compared by its start.
# Returns   : 'plan', 'group', 'fix' or 'amendment'; undef for any other title.
sub kind_of_title
{
    my ($line) = @_;
    my ( $level, $name ) = AAPP::Doc::heading($line);
    if ( !defined $level || $level != 1 ) {
        return;
    }
    foreach my $k (@KINDS) {
        return $k->[1] if index( $name, $k->[0] ) == 0;
    }
    return;
}

# Usage     : my ($name, $value) = field_parse('* **Status:** 🟣 Under Review')
# Purpose   : A field line's name and value, by index and substr: the name runs from after '* **' to the
#             first ':**', the value is the rest, trimmed.
# Returns   : (name, value), or () when the line is no field line.
sub field_parse
{
    my ($line) = @_;
    my $bare = AAPP::Doc::bare($line);
    if ( substr( $bare, 0, 4 ) ne '* **' ) {
        return ();
    }
    my $end = index( $bare, ':**', 4 );
    if ( $end < 5 ) {
        return ();
    }
    my $value = substr( $bare, $end + 3 );
    $value =~ s/^\s+//;
    $value =~ s/\s+\z//;
    return ( substr( $bare, 4, $end - 4 ), $value );
}

# Usage     : my $line = field_render('Status', '🟣 Under Review')
# Purpose   : A field line (without its ending), the one form field_parse reads back.
# Returns   : The line.
sub field_render
{
    my ( $name, $value ) = @_;
    return "* **$name:**" . ( defined $value && $value ne '' ? " $value" : '' );
}

# Usage     : my @lines = $doc->render_item($item)
# Purpose   : The lines a head item stands for: a field as read (or rendered once changed, a joined pair
#             on one line), a stray line as read, the protocol entry's lines.
# Returns   : The lines.
sub render_item
{
    my ( $self, $item ) = @_;
    my $kind = $item->{kind};
    if ( $kind eq 'stray' ) {
        return ( $item->{line} );
    }
    if ( $kind eq 'protocol' ) {
        return @{ $item->{lines} };
    }
    if ( $item->{joined} ) {
        return ();
    }
    if ( defined $item->{line} ) {
        return ( $item->{line} );
    }
    my $text = field_render( $item->{name}, $item->{value} );
    if ( $item->{partner} ) {
        my $p = $self->_head_item( $item->{partner} );
        $text .= " | **$item->{partner}:** $p->{value}" if $p;
    }
    return ( $text . $self->{eol} );
}

# ------------------------------------------------------------------------------
# Header fields
# ------------------------------------------------------------------------------

# Usage     : my $item = $doc->_head_item('Status')
# Purpose   : A field's hash in the head block.
# Returns   : The hash, or undef when the field is not there.
sub _head_item
{
    my ( $self, $name ) = @_;
    my $at = $self->{head}{$name};
    return defined $at ? $self->{blocks}[0][$at] : undef;
}

# Usage     : my $kind = $doc->kind()
# Purpose   : The kind the title names.
# Returns   : 'plan', 'group', 'fix', 'amendment', or undef.
sub kind
{
    my ($self) = @_;
    return $self->{kind};
}

# Usage     : my $value = $doc->field('Status')
# Purpose   : A header field's value, as written (trimmed).
# Returns   : The value, or undef when the field is not there.
sub field
{
    my ( $self, $name ) = @_;
    my $item = $self->_head_item($name);
    return $item ? $item->{value} : undef;
}

# Usage     : my @names = $doc->field_names()
# Purpose   : The header fields in their order in the file.
# Returns   : The names.
sub field_names
{
    my ($self) = @_;
    return map { $_->{name} } grep { ref($_) && $_->{kind} eq 'field' } @{ $self->{blocks}[0] };
}

# Usage     : $doc->set_field('Worktree', '.workspace/P163 (plan/P163-x)')
# Purpose   : Sets a header field: replaced in place, or inserted at its place in the kind's order (after
#             the last field before it there); an empty or undefined value removes it.
# Returns   : 1
sub set_field
{
    my ( $self, $name, $value ) = @_;
    my $head = $self->{blocks}[0];
    my $item = $self->_head_item($name);
    if ( !defined $value || $value eq '' ) {
        return 1 if !$item;
        my $pair = $item->{partner} // $item->{joined};
        my @gone = sort { $b <=> $a } grep {defined} ( $self->{head}{$name}, $pair ? $self->{head}{$pair} : undef );
        AAPP::Doc::remove( $head, undef, $_, 1 ) for @gone;
        return $self->_index_head($head);
    }
    if ($item) {
        $item->{value} = $value;
        $self->_dirty($item);
        return 1;
    }
    my $defs = $FIELDS{ $self->{kind} // '' } // [];
    my ($def) = grep { $_->[0] eq $name } @{$defs};
    my $new = { kind => 'field', name => $name, value => $value };
    my ($first) = grep { $_->[2] && $_->[2] eq $name } @{$defs};
    if ( $first && $self->_head_item( $first->[0] ) ) {
        my $p = $self->_head_item( $first->[0] );
        $p->{partner} = $name;
        $new->{joined} = $first->[0];
        $self->_dirty($p);
    }
    if ( $def && $def->[2] ) {
        $new->{partner} = $def->[2];
    }
    AAPP::Doc::insert( $head, undef, $self->_field_slot($name), $new );
    return $self->_index_head($head);
}

# Usage     : $doc->_dirty($item)
# Purpose   : Marks a field changed, so it (and the field sharing its line) renders anew.
# Returns   : 1
sub _dirty
{
    my ( $self, $item ) = @_;
    delete $item->{line};
    if ( $item->{joined} ) {
        my $p = $self->_head_item( $item->{joined} );
        delete $p->{line} if $p;
    }
    return 1;
}

# Usage     : my $at = $doc->_field_slot('Worktree')
# Purpose   : Where a new field goes in the head block: after the last field that comes before it in the
#             kind's order, else after the title (before any custom field or the protocol entry).
# Returns   : The position.
sub _field_slot
{
    my ( $self, $name ) = @_;
    my $head  = $self->{blocks}[0];
    my @order = map { $_->[0] } @{ $FIELDS{ $self->{kind} // '' } // [] };
    my %rank  = map { $order[$_] => $_ } 0 .. $#order;
    my $mine  = $rank{$name} // scalar(@order);
    my $slot  = ( @{$head} && !ref( $head->[0] ) ) ? 1 : 0;
    foreach my $i ( 0 .. $#{$head} ) {
        my $item = $head->[$i];
        next if !ref($item) || $item->{kind} ne 'field';
        my $r = $rank{ $item->{name} };
        $slot = $i + 1 if defined $r && $r < $mine;
    }
    return $slot;
}

# Usage     : my @lines = $doc->protocol_lines()
# Purpose   : The protocol entry's lines, as read.
# Returns   : The lines (none when the head block has no protocol entry).
sub protocol_lines
{
    my ($self) = @_;
    my ($p) = grep { ref($_) && $_->{kind} eq 'protocol' } @{ $self->{blocks}[0] };
    return $p ? @{ $p->{lines} } : ();
}

# Usage     : my $version = $doc->protocol_version()
# Purpose   : The version on the protocol block's start marker.
# Returns   : The version (e.g. 'v0.9.0'), or undef.
sub protocol_version
{
    my ($self) = @_;
    my ($first) = $self->protocol_lines();
    if ( !defined $first || index( $first, $PROTOCOL_START ) != 0 ) {
        return;
    }
    my $rest = substr( AAPP::Doc::bare($first), length($PROTOCOL_START) );
    my $end  = index( $rest, '-->' );
    $rest = substr( $rest, 0, $end ) if $end >= 0;
    $rest =~ s/^\s+//;
    $rest =~ s/\s+\z//;
    return $rest eq '' ? undef : $rest;
}

# Usage     : my ($start, $end, @faults) = marker_pair(\@lines, $what)
# Purpose   : The one protocol marker pair of a list of lines: exactly one start marker and one end
#             marker, the start before the end. $what names the list in a fault ('the plan', 'the template').
# Returns   : (start index, end index) when sound; else (undef, undef, fault texts).
sub marker_pair
{
    my ( $lines, $what ) = @_;
    my @starts = grep { index( AAPP::Doc::bare( $lines->[$_] ), $PROTOCOL_START ) == 0 } 0 .. $#{$lines};
    my @ends   = grep { AAPP::Doc::bare( $lines->[$_] ) eq $PROTOCOL_END } 0 .. $#{$lines};
    my @faults;
    push @faults, "$what has no protocol start marker ($PROTOCOL_START … -->)" if !@starts;
    push @faults, "$what has no protocol end marker ($PROTOCOL_END)"           if !@ends;
    push @faults, "$what has " . scalar(@starts) . ' protocol start markers; keep one' if @starts > 1;
    push @faults, "$what has " . scalar(@ends) . ' protocol end markers; keep one'     if @ends > 1;
    if ( !@faults && $starts[0] > $ends[0] ) {
        push @faults, "$what has its protocol end marker before its start marker";
    }
    return @faults ? ( undef, undef, @faults ) : ( $starts[0], $ends[0] );
}

# Usage     : my @faults = $doc->protocol_fill($template_text)
# Purpose   : The one writer filling the protocol block: everything between the plan's markers becomes
#             the lines between the template's markers, headed by '<!-- AAPP-INVARIANTS <version> -->'
#             from the template's start marker; the plan's markers stay as they are. Both must hold
#             exactly one marker pair. Filling a filled block gives the same plan.
# Returns   : The faults (nothing changed); an empty list when filled.
sub protocol_fill
{
    my ( $self, $template ) = @_;
    my ($entry) = grep { ref($_) && $_->{kind} eq 'protocol' } @{ $self->{blocks}[0] };
    my ( $ps, $pe, @faults ) = marker_pair( $entry ? $entry->{lines} : [], 'the plan' );
    my @tpl = split( /\r?\n/, $template // '', -1 );
    my ( $ts, $te, @tfaults ) = marker_pair( \@tpl, 'the template' );
    push @faults, @tfaults;
    return @faults if @faults;
    my $rest = substr( $tpl[$ts], length($PROTOCOL_START) );
    my $cut  = index( $rest, '-->' );
    $rest = substr( $rest, 0, $cut ) if $cut >= 0;
    $rest =~ s/^\s+|\s+\z//g;
    my $eol = $self->{eol};
    my @inner = ( "<!-- AAPP-INVARIANTS $rest -->$eol", map {"$_$eol"} @tpl[ $ts + 1 .. $te - 1 ] );
    splice( @{ $entry->{lines} }, $ps + 1, $pe - $ps - 1, @inner );
    return ();
}

# Usage     : if ( $doc->protocol_filled() ) { ... }
# Purpose   : Whether the plan's one protocol marker pair holds lines between its markers.
# Returns   : 1 or 0 (also for a missing or broken marker pair).
sub protocol_filled
{
    my ($self) = @_;
    my ($entry) = grep { ref($_) && $_->{kind} eq 'protocol' } @{ $self->{blocks}[0] };
    my ( $ps, $pe, @faults ) = marker_pair( $entry ? $entry->{lines} : [], 'the plan' );
    return ( !@faults && $pe - $ps > 1 ) ? 1 : 0;
}

# Usage     : my @faults = $doc->protocol_empty()
# Purpose   : The one writer emptying the protocol block: the lines between the plan's one marker pair
#             go, the markers stay.
# Returns   : The faults (nothing changed); an empty list when emptied.
sub protocol_empty
{
    my ($self) = @_;
    my ($entry) = grep { ref($_) && $_->{kind} eq 'protocol' } @{ $self->{blocks}[0] };
    my ( $ps, $pe, @faults ) = marker_pair( $entry ? $entry->{lines} : [], 'the plan' );
    return @faults if @faults;
    splice( @{ $entry->{lines} }, $ps + 1, $pe - $ps - 1 );
    return ();
}

# Usage     : my $text = $doc->title()
# Purpose   : The title line without its '# '.
# Returns   : The text, or '' when the document has no title.
sub title
{
    my ($self) = @_;
    my $first = $self->{blocks}[0][0];
    return defined $first && !ref($first) && substr( $first, 0, 2 ) eq '# ' ? substr( AAPP::Doc::bare($first), 2 ) : '';
}

# Usage     : my $name = $doc->title_name()
# Purpose   : The plan's name: the title after the words that name its kind and id ('Plan P-<n>: ').
# Returns   : The name, or '' when the document has no title.
sub title_name
{
    my ($self) = @_;
    my ( undef, $name ) = AAPP::Doc::heading( '# ' . $self->title() );
    $name //= '';
    my $colon = index( $name, ': ' );
    return $colon >= 0 ? substr( $name, $colon + 2 ) : $name;
}

# Usage     : $doc->change_log_add('2026-11-16', 'Plan frozen.')
# Purpose   : '* **<date>:** <text>' right under the Change Log heading (the newest first).
# Returns   : 1, or 0 when the plan has no Change Log.
sub change_log_add
{
    my ( $self, $date, $text ) = @_;
    my $list = $self->section_list('Change Log') or return 0;
    AAPP::Doc::insert( $list, undef, 1, field_render( $date, $text ) . $self->{eol} );
    return 1;
}

# Usage     : my @lines = $doc->open_questions()
# Purpose   : The unchecked questions ('* [ ]') of the Open Questions section, outside code fences.
# Returns   : The lines, without their endings.
sub open_questions
{
    my ($self) = @_;
    my @lines  = $self->section_lines('Open Questions');
    my @inside = AAPP::Doc::fenced( \@lines );
    return map { AAPP::Doc::bare( $lines[$_] ) } grep { !$inside[$_] && ( $lines[$_] =~ s/^\s+//r ) =~ /^\*\s*\[\s\]/ } 0 .. $#lines;
}

# Usage     : my $n = $doc->lock_marked()
# Purpose   : Every '*(Marked: **PROPOSED** …)' note becomes '*(Marked: **LOCKED** — Greenlit for implementation)*'.
# Returns   : How many notes changed.
sub lock_marked
{
    my ($self) = @_;
    my $n = 0;
    foreach my $b ( 1 .. $#{ $self->{blocks} } ) {
        foreach my $line ( @{ $self->{blocks}[$b] } ) {
            next if ref($line);
            $n += $line =~ s/\*\(Marked:\s*\*\*PROPOSED\*\*.*\)/*(Marked: **LOCKED** — Greenlit for implementation)*/;
        }
    }
    return $n;
}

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
    my ( undef, $name ) = AAPP::Doc::heading($line);
    $name //= '';
    foreach my $h (@HEADERS) {
        my $key = $h->[1];
        return $key if $name eq $key || index( $name, "$key " ) == 0;
    }
    return $name;
}

# Usage     : my ($key, $heading) = $doc->section_of_line(42)
# Purpose   : The section a line of the file (1-based) is in: its key and heading line; the head block
#             gives ('header', 'header').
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

# Usage     : my $heading = default_heading('Blast Radius')
# Purpose   : A default section's heading line (without its ending), by its name.
# Returns   : The heading; undef for a name that is no default section.
sub default_heading
{
    my ($key) = @_;
    my ($def) = grep { $_->[1] eq $key } @HEADERS;
    return $def ? $def->[2] : undef;
}

# Usage     : my $order = $doc->section('Implementation Review')
# Purpose   : A section's block order, found by name.
# Returns   : The order, or undef when the section is not there.
sub section
{
    my ( $self, $key ) = @_;
    return $self->{headers}{$key};
}

# Usage     : my @keys = $doc->sections()
# Purpose   : The level-2 sections in their order in the file (by key).
# Returns   : The keys.
sub sections
{
    my ($self) = @_;
    my $last = defined $self->{custom} ? $self->{custom} - 1 : $#{ $self->{blocks} };
    return map { $self->section_key( $self->{blocks}[$_][0] ) } 1 .. $last;
}

# Usage     : my @lines = $doc->section_lines('Change Log')
# Purpose   : A section's lines after its heading, each with its ending.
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

# Usage     : my $ok = $doc->remove_section('Architecture & Codemap')
# Purpose   : Removes a section (its heading and every line up to the next level-2 heading).
# Returns   : 1, or 0 when the section is not there.
sub remove_section
{
    my ( $self, $key ) = @_;
    my $order = $self->section($key) // return 0;
    delete $self->{subs}{ $self->{blocks}[$order] };
    AAPP::Doc::remove( $self->{blocks}, $self->{headers}, $order, 1 );
    $self->{custom}-- if defined $self->{custom} && $self->{custom} > $order;
    return 1;
}

# Usage     : my ($list, $index) = $doc->sub_blocks('Blast Radius')
# Purpose   : Cuts a section into its level-3 sub-blocks (once): the section's list keeps its heading and
#             the lines before the first '### ', then one list per level-3 heading outside a fence; the
#             index gives each sub-block's name (glyph removed) its position.
# Returns   : (the section's list, its index hash), or () when the section is not there.
sub sub_blocks
{
    my ( $self, $key ) = @_;
    my $order = $self->section($key) // return ();
    my $list  = $self->{blocks}[$order];
    if ( $self->{subs}{$list} ) {
        return ( $list, $self->{subs}{$list} );
    }
    my @lines  = @{$list};
    my @inside = AAPP::Doc::fenced( \@lines );
    my ( @out, %index, $cur );
    foreach my $i ( 0 .. $#lines ) {
        my ( $level, $name ) = $inside[$i] ? () : AAPP::Doc::heading( $lines[$i] );
        if ( defined $level && $level == 3 ) {
            $cur = [ $lines[$i] ];
            push @out, $cur;
            $index{$name} //= $#out;
            next;
        }
        if ($cur) {
            push @{$cur}, $lines[$i];
        } else {
            push @out, $lines[$i];
        }
    }
    @{$list} = @out;
    $self->{subs}{$list} = \%index;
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

# Usage     : my $at = _content_end($list)
# Purpose   : Where a list's content ends: after its last line that is neither blank nor a '---' rule
#             (a sub-block's or a section's trailing space and rule stay after what is added).
# Returns   : The position to insert at.
sub _content_end
{
    my ($list) = @_;
    my $at = scalar( @{$list} );
    while ( $at > 1 ) {
        my $item = $list->[ $at - 1 ];
        last if ref($item);
        my $bare = AAPP::Doc::bare($item);
        last if $bare !~ /^\s*$/ && $bare ne '---';
        $at--;
    }
    return $at;
}

# Usage     : my $ok = $doc->sub_append('Blast Radius', 'Target Files', $line)
# Purpose   : Adds a line after the last entry of a level-3 sub-block (found by the start of its name).
# Returns   : 1, or 0 when the section or sub-block is missing.
sub sub_append
{
    my ( $self, $key, $name, $line ) = @_;
    my $sub = $self->sub_block( $key, $name ) or return 0;
    AAPP::Doc::insert( $sub, undef, _content_end($sub), $line . $self->{eol} );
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
    my $host = ref( $list->[-1] ) ? $list->[-1] : $list;
    my @tail = splice( @{$host}, _content_end($host) );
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
# Purpose   : Finds the first line after the head block that reads $old (endings aside) and hands its
#             list and index to the code.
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
# The custom block
# ------------------------------------------------------------------------------

# Usage     : my $rc = $doc->save()
# Purpose   : Moves header fields outside the kind's definition to the custom block, then writes the
#             document (AAPP::Doc::save).
# Returns   : RETURN_OK; RETURN_ERROR after an [ ERROR ] line.
sub save
{
    my ($self) = @_;
    $self->_move_custom_fields();
    return $self->SUPER::save();
}

# Usage     : $doc->_move_custom_fields()
# Purpose   : A field the kind does not define leaves the head block as its raw line and is appended to the
#             custom block (made at the end, its marker and heading first, when missing).
# Returns   : 1
sub _move_custom_fields
{
    my ($self) = @_;
    my $defs = $FIELDS{ $self->{kind} // '' } or return 1;
    my %known = map { $_->[0] => 1 } @{$defs};
    my $head  = $self->{blocks}[0];
    my @moved;
    foreach my $i ( reverse 0 .. $#{$head} ) {
        my $item = $head->[$i];
        next if !ref($item) || $item->{kind} ne 'field' || $known{ $item->{name} };
        unshift @moved, defined $item->{line} ? $item->{line} : field_render( $item->{name}, $item->{value} ) . $self->{eol};
        AAPP::Doc::remove( $head, undef, $i, 1 );
    }
    return 1 if !@moved;
    $self->_index_head($head);
    my $eol = $self->{eol};
    if ( !defined $self->{custom} ) {
        push @{ $self->{blocks} }, [ $CUSTOM_MARKER . $eol, "## $CUSTOM_HEADING" . $eol, $eol ];
        $self->{custom} = $#{ $self->{blocks} };
    }
    my $custom = $self->{blocks}[ $self->{custom} ];
    my ($has_heading) = grep { my ($l) = AAPP::Doc::heading($_); defined $l && $l == 2 } @{$custom}[ 1 .. ( $#{$custom} < 2 ? $#{$custom} : 2 ) ];
    if ( !$has_heading ) {
        AAPP::Doc::insert( $custom, undef, 1, "## $CUSTOM_HEADING" . $eol, $eol );
    }
    AAPP::Doc::append( $custom, @moved );
    return 1;
}

# ------------------------------------------------------------------------------
# The block order check
# ------------------------------------------------------------------------------

# Usage     : my @problems = $doc->order_check()
# Purpose   : The block order check of a plan (kind 'plan' only): one level-1 heading first, kit fields in
#             order and every default one present, no stray line, the protocol block opening with its
#             marker, default sections once each in order, numbers only on default sections, structured
#             lines that parse.
# Returns   : The problems, each "line <n>: <what>"; none for a standard plan or another kind.
sub order_check
{
    my ($self) = @_;
    return () if ( $self->{kind} // '' ) ne 'plan';
    my @problems;
    my $head = $self->{blocks}[0];
    my $note = sub { my ( $order, $i, $what ) = @_; push @problems, 'line ' . $self->line_number( $order, $i ) . ": $what" };
    if ( !@{$head} || ref( $head->[0] ) || substr( $head->[0], 0, 2 ) ne '# ' ) {
        $note->( 0, 0, 'the plan does not open with its level-1 heading' );
    }
    my @defs = @{ $FIELDS{plan} };
    my %rank = map { $defs[$_][0] => $_ } 0 .. $#defs;
    my $last = -1;
    my $pos  = 0;
    foreach my $i ( 0 .. $#{$head} ) {
        my $item = $head->[$i];
        if ( !ref($item) ) {
            $pos++;
            next;
        }
        if ( $item->{kind} eq 'stray' ) {
            $note->( 0, $pos, 'a stray line among the header fields' );
        } elsif ( $item->{kind} eq 'protocol' ) {
            if ( index( $item->{lines}[0], $PROTOCOL_START ) != 0 ) {
                $note->( 0, $pos, "a stray line before the protocol block's start marker" );
            }
        } elsif ( defined $rank{ $item->{name} } ) {
            if ( $rank{ $item->{name} } < $last ) {
                $note->( 0, $pos, "the field '$item->{name}' is out of order" );
            }
            $last = $rank{ $item->{name} } if $rank{ $item->{name} } > $last;
        }
        my @rendered = $self->render_item($item);
        $pos += @rendered;
    }
    if ( !grep { ref($_) && $_->{kind} eq 'protocol' } @{$head} ) {
        $note->( 0, $pos ? $pos - 1 : 0, 'the plan has no protocol block' );
    }
    foreach my $d ( grep { $_->[1] eq 'default' } @defs ) {
        if ( !defined $self->{head}{ $d->[0] } ) {
            $note->( 0, 0, "the field '$d->[0]' is missing" );
        }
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
#             Target Files and Out of Bounds entries, findings, fix tasks, amendment lines.
# Returns   : The problems, each "line <n>: <what>".
sub _lines_check
{
    my ($self) = @_;
    my @problems;
    my @checks = (
        [ 'Blast Radius',          sub { substr( $_[0], 0, 3 ) eq '- [' },      sub { defined target_parse( $_[0] ) },  'a Target Files entry without a backticked path' ],
        [ 'Implementation Review', sub { substr( $_[0], 0, 5 ) eq '- **F' },    sub { defined finding_parse( $_[0] ) }, 'a finding line that does not parse' ],
        [ 'Review Fixes',          sub { substr( $_[0], 0, 3 ) eq '- [' },      sub { defined fix_parse( $_[0] ) },     'a fix task that does not parse' ],
    );
    foreach my $c (@checks) {
        my ( $key, $is, $ok, $what ) = @{$c};
        my $order = $self->section($key) // next;
        my @lines  = $self->_flatten( $self->{blocks}[$order] );
        my @inside = AAPP::Doc::fenced( \@lines );
        foreach my $i ( 0 .. $#lines ) {
            next if $inside[$i];
            my $bare = AAPP::Doc::bare( $lines[$i] );
            if ( $is->($bare) && !$ok->($bare) ) {
                push @problems, 'line ' . $self->line_number( $order, $i ) . ": $what";
            }
        }
    }
    return @problems;
}

# ------------------------------------------------------------------------------
# Line kinds: one parser and one renderer each
# ------------------------------------------------------------------------------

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

# The ledger series a number may name, and whether a series takes ranges and 'all'.
our %LEDGER_SERIES = ( R => { ranges => 1 }, C => { ranges => 0 } );

# Usage     : my @request_numbers = ledger_number($given, 'R')
# Purpose   : The numbers a ledger argument names, from its text alone: '73', 'R73', 'r73', and for
#             series R a range '73..75' or 'all'. Prints nothing.
# Returns   : The numbers in order, ('all'), or () when the text names none.
sub ledger_number
{
    my ( $given, $series ) = @_;
    my $kind = $LEDGER_SERIES{ $series // '' };
    if ( !defined $kind || !defined $given ) {
        return ();
    }
    my $mark = '[' . lc($series) . $series . ']?';
    if ( $given =~ /^$mark([1-9][0-9]*)$/ ) {
        return ( $1 + 0 );
    }
    if ( !$kind->{ranges} ) {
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

# Usage     : my $d = deviation_parse('- **DEV-2** 2026-11-16 · `lib/x.pm` · why')
# Purpose   : A plan's deviation: number, date, the file it names, why.
# Returns   : { n, date, path, why }, or undef.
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
    my %d = ( n => $n + 0, date => $date, path => '', why => $rest );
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
    return "- **DEV-$d->{n}** $d->{date} · " . ( $d->{path} ne '' ? "`$d->{path}` · " : '' ) . $d->{why};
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

# Usage     : my $r = owner_target_parse('- [x] `lib/x.pm` -> R5 (by P-12)')
# Purpose   : An owner's Target Files line for a landed amendment: ticked, its why 'R<n> (by P-<id>)'.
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

# Usage     : my ($ids, $was, $perm) = blocked_on_parse('#12, #PROJ-7 (was ⚡ In Development); hotfix limit reached (#3)')
# Purpose   : The Blocked On field's value: the issue ids, the status before the block ('(was …)') and the
#             permanent mark ('hotfix limit reached …').
# Returns   : (\@ids, was, perm), the last two '' when absent.
sub blocked_on_parse
{
    my ($rest) = @_;
    $rest //= '';
    my ( $was, $perm ) = ( '', '' );
    my $at = index( $rest, 'hotfix limit reached' );
    if ( $at >= 0 ) {
        $perm = substr( $rest, $at );
        $rest = substr( $rest, 0, $at );
    }
    my $open = index( $rest, '(was ' );
    my $close = $open >= 0 ? index( $rest, ')', $open ) : -1;
    if ( $close > $open ) {
        $was  = substr( $rest, $open + 5, $close - $open - 5 );
        $rest = substr( $rest, 0, $open );
    }
    my @ids = grep { /^#(?:[0-9]+|[A-Z][A-Z0-9]*-[0-9]+)$/ } map { tr/ ;//dr } split( /,/, $rest );
    return ( \@ids, $was, $perm );
}

# Usage     : my $value = blocked_on_render(\@ids, $was, $perm)
# Purpose   : The Blocked On field's value, the form blocked_on_parse reads back.
# Returns   : The value.
sub blocked_on_render
{
    my ( $ids, $was, $perm ) = @_;
    my $out = join( ', ', @{$ids} );
    if ( $was ne '' ) {
        $out = $out ne '' ? "$out (was $was)" : "(was $was)";
    }
    if ( $perm ne '' ) {
        $out = $out ne '' ? "$out; $perm" : $perm;
    }
    return $out;
}

# Usage     : my @commits = commits_parse('`8e6e9dc1`, `ab71`')
# Purpose   : The Commits field's list, by its ', ' separators; 'none' is empty; quoted says whether the
#             hash was backticked.
# Returns   : List of { sha, quoted }.
sub commits_parse
{
    my ($value) = @_;
    if ( !defined $value || $value eq '' || $value eq 'none' ) {
        return ();
    }
    return map { _sha_entry($_) } split( /, /, $value );
}

# Usage     : my $value = commits_render(@shas)
# Purpose   : The Commits field's value: each hash backticked, joined by ', '.
# Returns   : The text; 'none' for no hash.
sub commits_render
{
    my (@shas) = @_;
    return @shas ? join( ', ', map {"`$_`"} @shas ) : 'none';
}

# Usage     : my $base = base_parse('`8e6e9dc1` (feature/x)')
# Purpose   : The Base field: the hash the plan started from and the branch it was taken from.
# Returns   : { sha, branch, quoted } (branch '' when none is given); undef for '' or 'none'.
sub base_parse
{
    my ($value) = @_;
    if ( !defined $value || $value eq '' || $value eq 'none' ) {
        return;
    }
    my $open = index( $value, ' (' );
    my ( $sha, $branch ) = $open >= 0 && substr( $value, -1 ) eq ')' ? ( substr( $value, 0, $open ), substr( $value, $open + 2, -1 ) ) : ( $value, '' );
    return { %{ _sha_entry($sha) }, branch => $branch };
}

# Usage     : my $value = base_render($sha, $branch)
# Purpose   : The Base field's value.
# Returns   : '`<sha>` (<branch>)'.
sub base_render
{
    my ( $sha, $branch ) = @_;
    return "`$sha` ($branch)";
}

# Usage     : my $entry = _sha_entry('`8e6e9dc1`')
# Purpose   : One hash as written: backticks removed, and whether it had them.
# Returns   : { sha, quoted }.
sub _sha_entry
{
    my ($sha) = @_;
    my $quoted = length($sha) > 2 && substr( $sha, 0, 1 ) eq '`' && substr( $sha, -1 ) eq '`' ? 1 : 0;
    $sha =~ tr/`//d;
    return { sha => $sha, quoted => $quoted };
}

1;
