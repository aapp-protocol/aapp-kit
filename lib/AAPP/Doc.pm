package AAPP::Doc;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use Digest::SHA ();
use Encode ();
use File::Basename ();
use File::Path ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR);
use AAPP::Cache ();
use AAPP::Logger ();
use AAPP::Paths ();
use AAPP::Text ();

# The characters a code fence is made of, and how many of one open it.
our @FENCE_CHARS = ( '`', '~' );
our $FENCE_MIN   = 3;

# A document is held as blocks, each block its own list; a kind (AAPP::Doc::Plan, …) says where to cut
# and how a non-line item renders. Nothing here knows what the lines say.

# Usage     : my ($rc, $doc) = AAPP::Doc->doc_read($file)
# Purpose   : Reads a UTF-8 file and lets the kind cut it into blocks; a document kept for the same text
#             and of the module this reader gives (AAPP::Cache) is reused unparsed. Malformed UTF-8 refuses.
# Returns   : (RETURN_OK, $doc), or (RETURN_FAIL, $message) when the file cannot be read.
sub doc_read
{
    my ( $class, $file ) = @_;
    my ( $rc, $text ) = _slurp($file);
    if ( $rc != RETURN_OK ) {
        return ( $rc, $text );
    }
    my $kept = AAPP::Cache::doc_cached( $file, $text );
    if ( defined $kept && ref($kept) eq $class->type_module( _first_line($text) ) ) {
        return ( RETURN_OK, $kept );
    }
    my ( $f_rc, $doc ) = $class->from_text( $text, $file );
    if ( $f_rc == RETURN_OK ) {
        AAPP::Cache::doc_keep( $file, $text, $doc );
    }
    return ( $f_rc, $doc );
}

# Usage     : my $line = _first_line($text)
# Purpose   : A text's first line with its ending, as lines_of gives it.
# Returns   : The line, or undef for an empty text.
sub _first_line
{
    my ($text) = @_;
    if ( $text eq '' ) {
        return;
    }
    my $nl = index( $text, "\n" );
    return $nl < 0 ? $text : substr( $text, 0, $nl + 1 );
}

# Usage     : my $module = $class->type_module($first_line)
# Purpose   : The module that reads a document, from its first line. The parent reads every document with
#             the module called; AAPP::Doc::Head maps a title to its type's module.
# Returns   : The module name.
sub type_module
{
    my ( $class, $first ) = @_;
    return $class;
}

# Usage     : my @lines = lines_of($text)
# Purpose   : A text's lines, each with its ending, cut at each "\n" by index (a last line without one
#             stays as it is).
# Returns   : The lines.
sub lines_of
{
    my ($text) = @_;
    my @lines;
    my $pos = 0;
    my $len = length($text);
    while ( $pos < $len ) {
        my $nl = index( $text, "\n", $pos );
        if ( $nl < 0 ) {
            push @lines, substr( $text, $pos );
            last;
        }
        push @lines, substr( $text, $pos, $nl - $pos + 1 );
        $pos = $nl + 1;
    }
    return @lines;
}

# Usage     : my ($rc, $doc) = AAPP::Doc::Head->from_text($text, $file)
# Purpose   : A document from text in memory: blessed into the module its first line names
#             (type_module) and cut by it; $file is where save writes.
# Returns   : (RETURN_OK, $doc), or (RETURN_FAIL, $message) when the module refuses the text.
sub from_text
{
    my ( $class, $text, $file ) = @_;
    my @raw    = lines_of($text);
    my $module = $class->type_module( $raw[0] );
    my $doc    = bless( { file => $file, eol => _eol( $raw[0] ), blocks => [] }, $module );
    my ( $rc, $why ) = $doc->cut( \@raw );
    return ( $rc, $why ) if $rc != RETURN_OK;
    return ( RETURN_OK, $doc );
}

# Usage     : my ($rc, $text) = _slurp($file)
# Purpose   : The decoded text of a file; malformed UTF-8 is refused, never replaced.
# Returns   : (RETURN_OK, $text), or (RETURN_FAIL, $message).
sub _slurp
{
    my ($file) = @_;
    my $fh;
    if ( !open( $fh, '<:raw', $file ) ) {
        return ( RETURN_FAIL, "[Doc] Cannot read $file: $!" );
    }
    my $bytes = do { local $/; <$fh> };
    close($fh);
    my $text = eval { Encode::decode( 'UTF-8', $bytes // '', Encode::FB_CROAK ) };
    if ( !defined $text ) {
        return ( RETURN_FAIL, "[Doc] $file is not valid UTF-8." );
    }
    return ( RETURN_OK, $text );
}

# Usage     : my $eol = _eol($first_line)
# Purpose   : The line ending a document uses, taken from its first line; "\n" when it has none.
# Returns   : "\r\n" or "\n".
sub _eol
{
    my ($line) = @_;
    if ( defined $line && length($line) >= 2 && substr( $line, -2 ) eq "\r\n" ) {
        return "\r\n";
    }
    return "\n";
}

# Usage     : my ($rc, $message) = $doc->cut(\@raw)
# Purpose   : The parent's cut: every line in one block. A module overrides it.
# Returns   : (RETURN_OK, ''); a module's cut gives (RETURN_FAIL, $message) for text it refuses.
sub cut
{
    my ( $self, $raw ) = @_;
    push @{ $self->{blocks} }, [ splice( @{$raw}, 0 ) ];
    return ( RETURN_OK, '' );
}

# Usage     : my $text = $doc->title()
# Purpose   : The title: line 1's text after its '# '.
# Returns   : The text, or '' when the document has no title.
sub title
{
    my ($self) = @_;
    my $first = $self->{blocks}[0][0];
    return defined $first && !ref($first) && substr( $first, 0, 2 ) eq '# ' ? substr( bare($first), 2 ) : '';
}

# Usage     : $doc->set_title('🗺️ Plan P-7: New Name')
# Purpose   : Rewrites line 1 as '# <text>', its ending kept (the document's ending when it had no title).
# Returns   : 1
sub set_title
{
    my ( $self, $text ) = @_;
    my $first = $self->{blocks}[0][0];
    if ( defined $first && !ref($first) && substr( $first, 0, 2 ) eq '# ' ) {
        $self->{blocks}[0][0] = "# $text" . substr( $first, length( bare($first) ) );
        return 1;
    }
    unshift @{ $self->{blocks}[0] }, "# $text" . $self->{eol};
    return 1;
}

# Usage     : my $name = $doc->title_name()
# Purpose   : The document's name: the title after the words that name its type and id ('Plan P-<n>: ').
# Returns   : The name, or '' when the document has no title.
sub title_name
{
    my ($self) = @_;
    my ( undef, $name ) = heading( '# ' . $self->title() );
    $name //= '';
    my $colon = index( $name, ': ' );
    return $colon >= 0 ? substr( $name, $colon + 2 ) : $name;
}

# Usage     : my $stop_order = $doc->cut_sections(\@raw, $stop)
# Purpose   : Moves the raw list's lines into blocks: the head lines up to the first '## ' outside a
#             fence, one block per such heading (each fence in it one item), and from the stop line
#             (outside a fence) to the end one block, uncut. Keys come from section_key.
# Returns   : The stop block's order, or undef when no stop line was met.
sub cut_sections
{
    my ( $self, $raw, $stop ) = @_;
    my @head;
    my $block = \@head;
    my ( $marker, $item, $stop_order );
    $self->{blocks}  = [ \@head ];
    $self->{headers} = {};
    while ( @{$raw} ) {
        my $line = shift( @{$raw} );
        if ( defined $marker ) {
            push @{ $item ? $item->{lines} : $block }, $line;
            if ( _fence_closes( $marker, $line ) ) {
                undef $marker;
                undef $item;
            }
            next;
        }
        if ( defined $stop && bare($line) eq $stop ) {
            push @{ $self->{blocks} }, [ $line, splice( @{$raw}, 0 ) ];
            $stop_order = $#{ $self->{blocks} };
            last;
        }
        if ( substr( $line, 0, 3 ) eq '## ' ) {
            $block = [$line];
            push @{ $self->{blocks} }, $block;
            $self->{headers}{ $self->section_key($line) } //= $#{ $self->{blocks} };
            next;
        }
        $marker = _fence_open($line);
        if ( defined $marker && $block != \@head ) {
            $item = { kind => 'fence', lines => [$line] };
            push @{$block}, $item;
            next;
        }
        push @{$block}, $line;
    }
    return $stop_order;
}

# Usage     : my $marker = _fence_open($line)
# Purpose   : Whether a line opens a code fence: up to three spaces, then $FENCE_MIN or more of one
#             fence character; the rest of the line is the opener's.
# Returns   : The run of fence characters, or undef.
sub _fence_open
{
    my ($line) = @_;
    foreach my $c (@FENCE_CHARS) {
        my $q = quotemeta($c);
        return $1 if $line =~ /\A {0,3}((?:$q){$FENCE_MIN,})/;
    }
    return;
}

# Usage     : if ( _fence_closes($marker, $line) ) { ... }
# Purpose   : Whether a line closes the fence its opener's run started: up to three spaces, the same
#             character at least as many times, then only spaces.
# Returns   : 1 or 0.
sub _fence_closes
{
    my ( $marker, $line ) = @_;
    my $q = quotemeta( substr( $marker, 0, 1 ) );
    my $n = length($marker);
    return bare($line) =~ /\A {0,3}(?:$q){$n,} *\z/ ? 1 : 0;
}

# Usage     : my $key = $doc->section_key('## 📦 6. Change Log & Refinement History')
# Purpose   : The name a block is found by: the heading's own name (glyph and number removed). A type
#             with default sections overrides it.
# Returns   : The key ('' for a line that is no heading).
sub section_key
{
    my ( $self, $line ) = @_;
    my ( undef, $name ) = heading($line);
    return $name // '';
}

# Usage     : my @lines = $doc->render_item($hash)
# Purpose   : The lines a non-line item of a block stands for: a fence item's lines as read. A kind
#             that keeps other hashes in a block overrides it and passes fence items here.
# Returns   : The lines; dies on an item it does not render.
sub render_item
{
    my ( $self, $item ) = @_;
    if ( $item->{kind} eq 'fence' ) {
        return @{ $item->{lines} };
    }
    die "AAPP: " . ref($self) . " holds an item it cannot render\n";
}

# Usage     : my @lines = $doc->lines()
# Purpose   : Every line of the document in order, depth first, each with its ending.
# Returns   : The lines.
sub lines
{
    my ($self) = @_;
    return map { $self->_flatten($_) } @{ $self->{blocks} };
}

# Usage     : my @lines = $doc->_flatten($node)
# Purpose   : A block, a sub-block, an item or a line as lines.
# Returns   : The lines.
sub _flatten
{
    my ( $self, $node ) = @_;
    my $kind = ref($node);
    if ( $kind eq 'ARRAY' ) {
        return map { $self->_flatten($_) } @{$node};
    }
    if ( $kind eq '' ) {
        return ($node);
    }
    return $self->render_item($node);
}

# Usage     : my $text = $doc->text()
# Purpose   : The document as one text.
# Returns   : The text.
sub text
{
    my ($self) = @_;
    return join( '', $self->lines() );
}

# ------------------------------------------------------------------------------
# The forms: one list and its index hash, at any depth
# ------------------------------------------------------------------------------

# Usage     : index_move(\%index, $at, $delta)
# Purpose   : Adds $delta to every value of the hash at or above $at; knows nothing of what the keys
#             or values stand for.
# Returns   : 1
sub index_move
{
    my ( $index, $at, $delta ) = @_;
    if ( !$delta ) {
        return 1;
    }
    foreach my $key ( keys %{$index} ) {
        if ( $index->{$key} >= $at ) {
            $index->{$key} += $delta;
        }
    }
    return 1;
}

# Usage     : my $delta = replace(\@list, \%index, $at, $n, @items)
# Purpose   : Replaces $n items of a list from $at with @items: the keys that pointed into the replaced
#             range leave the index, then the index moves by the change in length.
# Returns   : The change in length.
sub replace
{
    my ( $list, $index, $at, $n, @items ) = @_;
    if ( $at < 0 || $at > @{$list} || $n < 0 || $at + $n > @{$list} ) {
        die "AAPP: a form outside its list (at $at, $n of " . scalar( @{$list} ) . ")\n";
    }
    if ( $index && $n ) {
        foreach my $key ( keys %{$index} ) {
            if ( $index->{$key} >= $at && $index->{$key} < $at + $n ) {
                delete $index->{$key};
            }
        }
    }
    splice( @{$list}, $at, $n, @items );
    my $delta = @items - $n;
    if ($index) {
        index_move( $index, $at, $delta );
    }
    return $delta;
}

# Usage     : insert(\@list, \%index, $at, @items)
# Purpose   : Inserts items at a position; the index moves by their number.
# Returns   : The number inserted.
sub insert
{
    my ( $list, $index, $at, @items ) = @_;
    return replace( $list, $index, $at, 0, @items );
}

# Usage     : append(\@list, @items)
# Purpose   : Appends items at the end of a list; no index value is at or above the end.
# Returns   : The number appended.
sub append
{
    my ( $list, @items ) = @_;
    push @{$list}, @items;
    return scalar(@items);
}

# Usage     : my $at = content_end($list)
# Purpose   : Where a list's content ends: after its last item that is neither a blank line nor a '---'
#             rule (a section's or a sub-block's trailing space and rule stay after what is added).
# Returns   : The position to insert at.
sub content_end
{
    my ($list) = @_;
    my $at = scalar( @{$list} );
    while ( $at > 1 ) {
        my $item = $list->[ $at - 1 ];
        last if ref($item);
        my $bare = bare($item);
        last if $bare !~ /^\s*$/ && $bare ne '---';
        $at--;
    }
    return $at;
}

# Usage     : remove(\@list, \%index, $at, $n)
# Purpose   : Deletes a range: its keys leave the index first, then the index moves back.
# Returns   : The (negative) change in length.
sub remove
{
    my ( $list, $index, $at, $n ) = @_;
    return replace( $list, $index, $at, $n );
}

# Usage     : my $n = $doc->line_number($order, $i, $j, ...)
# Purpose   : The file line an item starts on, counted when needed: the lines of the blocks before
#             $order, of the first $i items of the block, and, inside its sub-block $i, of its first $j.
# Returns   : The 1-based number.
sub line_number
{
    my ( $self, $order, @at ) = @_;
    my $n = 0;
    foreach my $b ( 0 .. $order - 1 ) {
        my @lines = $self->_flatten( $self->{blocks}[$b] );
        $n += @lines;
    }
    my $list = $self->{blocks}[$order];
    foreach my $i (@at) {
        foreach my $k ( 0 .. $i - 1 ) {
            my @lines = $self->_flatten( $list->[$k] );
            $n += @lines;
        }
        $list = $list->[$i];
    }
    return $n + 1;
}

# ------------------------------------------------------------------------------
# Markdown selectors
# ------------------------------------------------------------------------------

# Usage     : my $bare = bare('## Goal' . "\n")
# Purpose   : A line without its ending.
# Returns   : The line.
sub bare
{
    my ($line) = @_;
    chop($line) if substr( $line, -1 ) eq "\n";
    chop($line) if substr( $line, -1 ) eq "\r";
    return $line;
}

# Usage     : my ($level, $name) = heading('## 📦 6. Change Log & Refinement History')
# Purpose   : A heading's level and its name: the glyph and a leading '<n>.' removed, trailing spaces
#             trimmed. The number is presentation.
# Returns   : (level, name), or () when the line is no heading.
sub heading
{
    my ($line) = @_;
    my $text  = bare($line);
    my $level = 0;
    while ( $level < length($text) && substr( $text, $level, 1 ) eq '#' ) {
        $level++;
    }
    if ( $level < 1 || $level > 6 || substr( $text, $level, 1 ) ne ' ' ) {
        return ();
    }
    my $name = AAPP::Text::strip_leading_emoji( substr( $text, $level + 1 ) );
    my $dot  = index( $name, '. ' );
    if ( $dot > 0 && substr( $name, 0, $dot ) !~ /[^0-9]/ ) {
        $name = substr( $name, $dot + 2 );
    }
    $name =~ s/\s+\z//;
    return ( $level, $name );
}

# Usage     : my $n = heading_number('## 📦 6. Change Log')
# Purpose   : The number a heading carries before its name.
# Returns   : The number, or undef when it has none or the line is no heading.
sub heading_number
{
    my ($line) = @_;
    my $text  = bare($line);
    my $space = index( $text, ' ' );
    if ( $space < 1 || substr( $text, 0, 1 ) ne '#' ) {
        return;
    }
    my $rest = AAPP::Text::strip_leading_emoji( substr( $text, $space + 1 ) );
    my $dot  = index( $rest, '. ' );
    if ( $dot > 0 && substr( $rest, 0, $dot ) !~ /[^0-9]/ ) {
        return substr( $rest, 0, $dot ) + 0;
    }
    return;
}

# Usage     : if ( is_list_line($line) ) { ... }
# Purpose   : Whether a line is a list item: '- ' or '* ' at its start.
# Returns   : 1 or 0.
sub is_list_line
{
    my ($line) = @_;
    my $two = substr( $line, 0, 2 );
    return ( $two eq '- ' || $two eq '* ' ) ? 1 : 0;
}

# Usage     : my $lines = heading_section(\@lines, '### Doc')
# Purpose   : The section of any markdown file under that exact heading (outside fences): its heading line
#             up to the next heading of the same or a higher level.
# Returns   : Array ref of the lines as given, or undef when the heading is absent.
sub heading_section
{
    my ( $lines, $heading ) = @_;
    my ( $start, $end ) = _heading_range( $lines, $heading );
    return if !defined $start;
    return [ @{$lines}[ $start .. $end - 1 ] ];
}

# Usage     : my $done = heading_replace(\@lines, '### Doc', \@body)
# Purpose   : Splices @body in place of the first section under that heading (its heading line included).
# Returns   : 1, or 0 when the heading is absent (the lines unchanged).
sub heading_replace
{
    my ( $lines, $heading, $body ) = @_;
    my ( $start, $end ) = _heading_range( $lines, $heading );
    return 0 if !defined $start;
    splice( @{$lines}, $start, $end - $start, @{$body} );
    return 1;
}

# Usage     : my ($start, $end) = _heading_range(\@lines, '### Doc')
# Purpose   : Where the first section under that exact heading lies, on the fence rule: headings inside a
#             fence neither start nor end one.
# Returns   : (its heading's position, the position after its last line), or () when the heading is absent.
sub _heading_range
{
    my ( $lines, $heading ) = @_;
    my $want = bare($heading);
    my ($level) = heading($want);
    return () if !defined $level;
    my ( $marker, $start );
    foreach my $i ( 0 .. $#{$lines} ) {
        my $line = $lines->[$i];
        if ( defined $marker ) {
            undef $marker if _fence_closes( $marker, $line );
            next;
        }
        $marker = _fence_open($line);
        next if defined $marker;
        my ($l) = heading($line);
        next if !defined $l;
        if ( defined $start ) {
            return ( $start, $i ) if $l <= $level;
            next;
        }
        $start = $i if bare($line) eq $want;
    }
    return defined $start ? ( $start, scalar( @{$lines} ) ) : ();
}

# ------------------------------------------------------------------------------
# Writing
# ------------------------------------------------------------------------------

# Usage     : my $rc = $doc->save()
# Purpose   : Writes the blocks back in order, depth first, into the file itself (read-write, then cut
#             to length: the file keeps its inode); records the written text's hash for a file under the plans root.
#             A plan file (current/, done/, aborted/ of a plans root) is refused, by a die, unless this
#             process holds its lease (AAPP::Plan::plan_edit and the other operations). The cache
#             (AAPP::Cache) drops the file's lines and keeps this document as written; a failed write drops both.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, $message) when the file cannot be written.
sub save
{
    my ($self) = @_;
    my $file = $self->{file};
    if ( is_plan_file($file) && !( defined &AAPP::Lease::lease_held && AAPP::Lease::lease_held($file) ) ) {
        die "AAPP: $file is a plan file and is written only under its lock, through AAPP::Plan's operations.\n";
    }
    my $text  = $self->text();
    my $bytes = Encode::encode( 'UTF-8', $text );
    my $fh;
    AAPP::Cache::forget($file);
    # In place: the file keeps its identity (device and inode), which its lock is keyed on.
    if ( !open( $fh, -e $file ? '+<:raw' : '>:raw', $file ) ) {
        return ( RETURN_ERROR, "[Doc] Cannot write $file: $!" );
    }
    if ( !( print {$fh} $bytes ) || !truncate( $fh, length($bytes) ) || !close($fh) ) {
        return ( RETURN_ERROR, "[Doc] Cannot write $file: $!" );
    }
    _record_hash( $file, Digest::SHA::sha256_hex($bytes) );
    AAPP::Cache::doc_keep( $file, $text, $self );
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $message) = AAPP::Doc::move($from, $to)
# Purpose   : Renames a document to a new path (the same inode) and carries its recorded hash with it.
#             A move across file systems is refused, never copied.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, $message).
sub move
{
    my ( $from, $to ) = @_;
    my $dir = File::Basename::dirname($to);
    if ( !-d $dir ) {
        File::Path::make_path($dir);
    }
    if ( !rename( $from, $to ) ) {
        my $why = $!{EXDEV} ? 'they are on different file systems, and a document is moved by rename only' : $!;
        return ( RETURN_ERROR, "[Doc] Cannot move $from to $to: $why" );
    }
    my $old = _hash_file($from);
    if ( defined $old && -f $old ) {
        my $hash = _read_hash($old);
        unlink($old);
        _record_hash( $to, $hash ) if defined $hash;
    }
    AAPP::Cache::forget($from);
    AAPP::Cache::forget($to);
    return ( RETURN_OK, '' );
}

# ------------------------------------------------------------------------------
# The write check
# ------------------------------------------------------------------------------

# Usage     : my ($root, $rel) = plans_rel($file)
# Purpose   : A file's plans root (the '.plans' folder its path runs through, else AAPP::State's plans
#             root) and its path below it.
# Returns   : ($root, $rel); () for a file outside a plans root.
sub plans_rel
{
    my ($file) = @_;
    my $dir = Cwd::realpath( File::Basename::dirname($file) );
    if ( !defined $dir ) {
        return;
    }
    my $abs  = $dir . '/' . File::Basename::basename($file);
    my $at   = rindex( $abs, '/.plans/' );
    my $root = $at >= 0 ? substr( $abs, 0, $at + 7 ) : undef;
    if ( !defined $root ) {
        require AAPP::State;
        my $plans = AAPP::State::plans_root();
        $root = defined $plans && $plans ne '' ? Cwd::realpath($plans) : undef;
    }
    if ( !defined $root || index( $abs, "$root/" ) != 0 ) {
        return;
    }
    return ( $root, substr( $abs, length($root) + 1 ) );
}

# Usage     : if ( is_plan_rel('current/P12-x.md') ) { ... }
# Purpose   : Tells a plan file by its path below the plans root: a file directly in current/, done/ or
#             aborted/, other than a ledger (000-*).
# Returns   : 1 or 0.
sub is_plan_rel
{
    my ($rel) = @_;
    return $rel =~ m{^(?:current|done|aborted)/(?!000-)[^/]+\.md\z} ? 1 : 0;
}

# Usage     : if ( is_plan_file($file) ) { ... }
# Purpose   : Tells a plan file by its path: in a plan document folder of its plans root.
# Returns   : 1 or 0.
sub is_plan_file
{
    my ($file) = @_;
    my ( undef, $rel ) = plans_rel($file);
    return defined $rel && is_plan_rel($rel) ? 1 : 0;
}

# Usage     : my $path = _hash_file($file)
# Purpose   : Where a document's hash is recorded: its path below its plans root, under that root's hash store.
# Returns   : The path, or undef for a file outside a plans root.
sub _hash_file
{
    my ($file) = @_;
    my ( $root, $rel ) = plans_rel($file);
    if ( !defined $root ) {
        return;
    }
    return AAPP::Paths::doc_hash_dir($root) . "/$rel.sha256";
}

# Usage     : _record_hash($file, $hash)
# Purpose   : Records the hash of the text save wrote, for a file under the plans root.
# Returns   : undef
sub _record_hash
{
    my ( $file, $hash ) = @_;
    my $store = _hash_file($file) // return;
    _write_hash( $store, $hash );
    return;
}

# Usage     : _write_hash($store, $hash)
# Purpose   : Writes a hash into a store file, its folder made when missing.
# Returns   : undef
sub _write_hash
{
    my ( $store, $hash ) = @_;
    my $dir = File::Basename::dirname($store);
    if ( !-d $dir ) {
        File::Path::make_path($dir);
    }
    my $fh;
    if ( open( $fh, '>', $store ) ) {
        print {$fh} "$hash\n";
        close($fh);
    }
    return;
}

# Usage     : my $hash = _file_sha($file)
# Purpose   : The SHA-256 of a file's bytes on disk.
# Returns   : The hex digest; undef when the file cannot be read.
sub _file_sha
{
    my ($file) = @_;
    my $fh;
    if ( !open( $fh, '<:raw', $file ) ) {
        return;
    }
    my $bytes = do { local $/; <$fh> };
    close($fh);
    return Digest::SHA::sha256_hex( $bytes // '' );
}

# Usage     : my $hash = _read_hash($store)
# Purpose   : A recorded hash.
# Returns   : The hash, or undef when none is recorded.
sub _read_hash
{
    my ($store) = @_;
    my $fh;
    if ( !open( $fh, '<', $store ) ) {
        return;
    }
    my $hash = <$fh>;
    close($fh);
    return defined $hash ? bare($hash) : undef;
}

# Usage     : record_text($file)
# Purpose   : Records the hash of a file as it is on disk (a committed plan, a test fixture written
#             outside save).
# Returns   : undef
sub record_text
{
    my ($file) = @_;
    my $hash = _file_sha($file) // return;
    _record_hash( $file, $hash );
    return;
}

# Usage     : my @changed = write_check($plans_dir)
# Purpose   : Hashes each plan file in current/ that has a recorded hash and compares the two; a
#             mismatch means a write outside save. A file with no record is not judged.
# Returns   : The paths (relative to the plans root) written outside save, sorted.
sub write_check
{
    my ($plans) = @_;
    my @changed;
    foreach my $file ( sort glob("\Q$plans\E/current/*.md") ) {
        my $store = _hash_file($file) // next;
        my $want  = _read_hash($store) // next;
        my $have  = _file_sha($file) // next;
        if ( $have ne $want ) {
            push @changed, substr( $file, length($plans) + 1 );
        }
    }
    return @changed;
}

# Usage     : my @lines = write_check_report($plans_dir, { event => $e, plan => $p, test => $t, log => $file, quiet => 1 })
# Purpose   : The write check's one report, for the hook handler and the test sandbox: each plan written
#             outside save as a warning on STDERR (unless quiet) and a line appended to the log (the given
#             one, else doc_gate_log); the hash warned about is kept apart ('<store>.warned'), so a stray
#             write warns once and the recorded hash still means the last kit write or commit. Never refuses.
# Returns   : The report lines.
sub write_check_report
{
    my ( $plans, $o ) = @_;
    my @stray = write_check($plans);
    return () if !@stray;
    require POSIX;
    my $stamp = POSIX::strftime( '%Y-%m-%d %H:%M:%S', localtime );
    my @lines;
    foreach my $rel (@stray) {
        # The hash warned about is kept apart from the recorded one (the last kit write or commit):
        # the same stray write warns once, and the record keeps its meaning.
        my $file   = "$plans/$rel";
        my $warned = ( _hash_file($file) // next ) . '.warned';
        my $now    = _file_sha($file) // next;
        next if ( _read_hash($warned) // '' ) eq $now;
        my $line = "$stamp " . ( $o->{event} || 'check' ) . ": $rel written outside AAPP::Doc::save";
        $line .= " (plan $o->{plan})" if ( $o->{plan} // '' ) ne '';
        $line .= " [test $o->{test}]" if ( $o->{test} // '' ) ne '';
        push @lines, $line;
        AAPP::Logger::print_msg( RETURN_WARN, "[Doc Write Check] $line", 1 ) if !$o->{quiet};
        _write_hash( $warned, $now );
    }
    return () if !@lines;
    my $log = $o->{log} || AAPP::Paths::doc_gate_log($plans);
    if ( open( my $fh, '>>:encoding(UTF-8)', $log ) ) {
        print {$fh} map {"$_\n"} @lines;
        close($fh);
    }
    return @lines;
}

1;
