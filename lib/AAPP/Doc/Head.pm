package AAPP::Doc::Head;

use strict;
use warnings;
use utf8;
use 5.026;

use parent 'AAPP::Doc';

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Util ();

# The one reader of plan documents, and the document's head. Line 1 (the title) gives the document's type
# and the module that reads it; the lines under the title are the doc header, owned here; the protocol
# marker ends it. The body is AAPP::Doc::Body's and its type's module's. Read with
# AAPP::Doc::Head->plan_read($file) or from_text($text, $file).

# The types a title names: [ the start of its name (glyph removed), the type, the module reading it ].
our @TYPES = (
    [ 'Group Plan P-', 'group',     'AAPP::Doc::Group' ],
    [ 'Plan P-',       'plan',      'AAPP::Doc::Plan' ],
    [ 'Issue Fix #',   'miniplan',  'AAPP::Doc::Plan' ],
    [ 'Amendment ',    'amendment', 'AAPP::Doc::Plan' ],
);

# The doc header of the four types, in its one order: [ name, plan, group, miniplan, amendment ], each
# type's mark 'M' (mandatory: always written), 'O' (optional: written with a value) or '' (not part).
my @DOC_HEADER = (
    [ 'Created',            'M', 'M', '',  '' ],
    [ 'Last Refined',       'M', 'M', '',  '' ],
    [ 'Target Issue',       'M', '',  'M', '' ],
    [ 'Milestone',          'O', 'O', '',  '' ],
    [ 'Plan ID',            'M', 'M', 'M', 'M' ],
    [ 'Amendment',          '',  '',  '',  'M' ],
    [ 'Changelog',          'M', 'M', 'M', '' ],
    [ 'Commit Mode',        'M', 'M', '',  '' ],
    [ 'Changelog Mode',     'M', 'M', '',  '' ],
    [ 'Status',             'M', 'M', 'M', 'M' ],
    [ 'Aborted',            'O', 'O', '',  '' ],
    [ 'Abort Reason',       'O', 'O', '',  '' ],
    [ 'Emergency Hotfixes', 'O', 'O', '',  '' ],
    [ 'Blocked On',         'O', 'O', '',  '' ],
    [ 'Also Closes',        'O', 'O', '',  '' ],
    [ 'Base',               'M', 'M', 'O', 'O' ],
    [ 'Worktree',           'O', 'O', 'O', 'O' ],
    [ 'Group',              'O', '',  'O', '' ],
    [ 'Feature Branch',     '',  'O', '',  '' ],
    [ 'Landing',            '',  'M', '',  '' ],
    [ 'Members',            '',  'M', '',  '' ],
    [ 'Commits',            'M', 'M', 'M', 'M' ],
);

# The column of each type in @DOC_HEADER.
my %TYPE_COLUMN = ( plan => 1, group => 2, miniplan => 3, amendment => 4 );

# The protocol marker every typed document carries after its doc header, and the plan's marker pair.
our $PROTOCOL_MARK  = '<!-- AAPP-PROTOCOL';
our $PROTOCOL_START = '<!-- AAPP-PROTOCOL:START';
our $PROTOCOL_END   = '<!-- AAPP-PROTOCOL:END -->';

# The values of a group's '* **Landing:**' field: where its members start and land.
our @LANDINGS = ( 'feature', 'parent' );

# The custom section's marker and the heading the reader gives it.
our $CUSTOM_MARKER  = '<!-- AAPP-CUSTOM -->';
our $CUSTOM_HEADING = 'Custom project additions';

# Block 0 holds the title line, the doc header item ({ kind => 'header' }, rendered from the values), the
# protocol item ({ kind => 'protocol', lines }: the first marker line through the last one before the
# first '## ') and the lines after it up to the first '## '.

# Usage     : my ($rc, $doc) = AAPP::Doc::Head->plan_read($file)
# Purpose   : Reads a plan document into the module its title names, cut into its blocks.
# Returns   : (RETURN_OK, $doc), or (RETURN_FAIL, $message).
sub plan_read
{
    my ( $class, $file ) = @_;
    return $class->doc_read($file);
}

# Usage     : my $module = AAPP::Doc::Head->type_module($first_line)
# Purpose   : The module that reads a document, by its title's type (loaded here, when needed); for a
#             title of no type the module called, or AAPP::Doc::Body when that is this head module (a
#             document has a body even without a type).
# Returns   : The module name.
sub type_module
{
    my ( $class, $first ) = @_;
    my $type   = type_of_title($first);
    my $module = $class;
    if ( defined $type ) {
        my ($row) = grep { $_->[1] eq $type } @TYPES;
        $module = $row->[2];
    } elsif ( $class eq __PACKAGE__ ) {
        $module = 'AAPP::Doc::Body';
    } else {
        return $class;
    }
    ( my $path = "$module.pm" ) =~ s{::}{/}g;
    require $path;
    return $module;
}

# Usage     : my $type = type_of_title('# 🗺️ Plan P-163: Plan Document Module')
# Purpose   : The type a title names: its level-1 heading's name, glyph removed, compared by its start.
# Returns   : 'plan', 'group', 'miniplan' or 'amendment'; undef for any other line.
sub type_of_title
{
    my ($line) = @_;
    return if !defined $line || ref($line);
    my ( $level, $name ) = AAPP::Doc::heading($line);
    if ( !defined $level || $level != 1 ) {
        return;
    }
    foreach my $t (@TYPES) {
        return $t->[1] if index( $name, $t->[0] ) == 0;
    }
    return;
}

# Usage     : my $type = $doc->type()
# Purpose   : The type the title names.
# Returns   : 'plan', 'group', 'miniplan', 'amendment', or undef.
sub type
{
    my ($self) = @_;
    return $self->{type};
}

# Usage     : my ($rc, $message) = $doc->cut(\@raw)
# Purpose   : The title, the doc header up to the protocol marker, then the body cut by sections (the
#             custom marker ends the cut). Unknown doc-header lines and lines before the marker go first
#             into the custom section. A document of no type is cut by sections alone.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) when a typed document has no protocol marker.
sub cut
{
    my ( $self, $raw ) = @_;
    $self->{type}       = type_of_title( $raw->[0] );
    $self->{doc_header} = {};
    if ( !defined $self->{type} ) {
        $self->_cut_body($raw);
        return ( RETURN_OK, '' );
    }
    my $title = shift( @{$raw} );
    my @head;
    while ( @{$raw} && substr( $raw->[0], 0, 4 ) eq '* **' ) {
        push @head, shift( @{$raw} );
    }
    my $mark;
    foreach my $i ( 0 .. $#{$raw} ) {
        last if substr( $raw->[$i], 0, 3 ) eq '## ';
        if ( index( $raw->[$i], $PROTOCOL_MARK ) == 0 ) {
            $mark = $i;
            last;
        }
    }
    if ( !defined $mark ) {
        my $where = $self->{file} // '';
        return ( RETURN_FAIL, "[Doc] " . ( $where ne '' ? "$where: " : '' ) . "no protocol marker (a line starting $PROTOCOL_MARK) after the doc header." );
    }
    my @stray = splice( @{$raw}, 0, $mark );
    my $last  = 0;
    foreach my $i ( 1 .. $#{$raw} ) {
        last if substr( $raw->[$i], 0, 3 ) eq '## ';
        $last = $i if index( $raw->[$i], $PROTOCOL_MARK ) == 0;
    }
    my $protocol = { kind => 'protocol', lines => [ splice( @{$raw}, 0, $last + 1 ) ] };
    my $col      = $TYPE_COLUMN{ $self->{type} };
    my %mine     = map { $_->[$col] ne '' ? ( $_->[0] => 1 ) : () } @DOC_HEADER;
    my @unknown;
    foreach my $line (@head) {
        my ( $name, $value ) = _field_parse($line);
        if ( defined $name && $mine{$name} && !exists $self->{doc_header}{$name} ) {
            $self->{doc_header}{$name} = $value;
            next;
        }
        push @unknown, $line;
    }
    $self->_cut_body($raw);
    unshift @{ $self->{blocks}[0] }, $title, { kind => 'header' }, $protocol;
    $self->_custom_front( grep { AAPP::Doc::bare($_) !~ /^\s*$/ } @unknown, @stray );
    return ( RETURN_OK, '' );
}

# Usage     : $doc->_cut_body(\@raw)
# Purpose   : The body cut by sections, the custom marker ending the cut; records the custom block's order.
# Returns   : 1
sub _cut_body
{
    my ( $self, $raw ) = @_;
    my $custom = $self->cut_sections( $raw, $CUSTOM_MARKER );
    $self->{custom} = $custom if defined $custom;
    return 1;
}

# Usage     : $doc->_custom_front(@lines)
# Purpose   : Puts lines first in the custom section, right after its heading, in order; the section is
#             made at the end when missing (a blank line before it).
# Returns   : 1
sub _custom_front
{
    my ( $self, @lines ) = @_;
    return 1 if !@lines;
    my $eol = $self->{eol};
    @lines = map { substr( $_, -1 ) eq "\n" ? $_ : $_ . $eol } @lines;
    if ( !defined $self->{custom} ) {
        my $prev = $self->{blocks}[-1];
        while ( ref( $prev->[-1] ) eq 'ARRAY' ) {
            $prev = $prev->[-1];
        }
        if ( @{$prev} && !ref( $prev->[-1] ) && AAPP::Doc::bare( $prev->[-1] ) ne '' ) {
            $prev->[-1] .= $eol if substr( $prev->[-1], -1 ) ne "\n";
            push @{$prev}, $eol;
        }
        push @{ $self->{blocks} }, [ $CUSTOM_MARKER . $eol, "## $CUSTOM_HEADING" . $eol ];
        $self->{custom} = $#{ $self->{blocks} };
    }
    my $custom = $self->{blocks}[ $self->{custom} ];
    my ($at) = grep { !ref( $custom->[$_] ) && substr( $custom->[$_], 0, 3 ) eq '## ' } 0 .. $#{$custom};
    if ( !defined $at ) {
        AAPP::Doc::insert( $custom, undef, 1, "## $CUSTOM_HEADING" . $eol );
        $at = 1;
    }
    AAPP::Doc::insert( $custom, undef, $at + 1, @lines );
    return 1;
}

# Usage     : my @lines = $doc->render_item($item)
# Purpose   : The lines an item of block 0 stands for: the doc header's lines, the protocol lines; a
#             fence item as read.
# Returns   : The lines.
sub render_item
{
    my ( $self, $item ) = @_;
    my $kind = $item->{kind};
    if ( $kind eq 'header' ) {
        return $self->_header_lines();
    }
    if ( $kind eq 'protocol' ) {
        return @{ $item->{lines} };
    }
    return $self->SUPER::render_item($item);
}

# ------------------------------------------------------------------------------
# The doc header
# ------------------------------------------------------------------------------

# Usage     : my ($name, $value) = _field_parse('* **Status:** 🟣 Under Review')
# Purpose   : A doc-header line's name and value: the name from after '* **' to the first ':**', the
#             value the rest, trimmed.
# Returns   : (name, value), or () for any other line.
sub _field_parse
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

# Usage     : my $line = _field_render('Status', '🟣 Under Review')
# Purpose   : A doc-header line (without its ending), the form _field_parse reads back.
# Returns   : The line.
sub _field_render
{
    my ( $name, $value ) = @_;
    return "* **$name:**" . ( defined $value && $value ne '' ? " $value" : '' );
}

# Usage     : my @items = $doc->_items()
# Purpose   : The doc-header items of the document's type, in declared order: [ name, mark ].
# Returns   : The items (none for a document of no type).
sub _items
{
    my ($self) = @_;
    my $col = $TYPE_COLUMN{ $self->{type} // '' } // return ();
    return map { $_->[$col] ne '' ? [ $_->[0], $_->[$col] ] : () } @DOC_HEADER;
}

# Usage     : my $value = $doc->header('Status')   /   my @names = $doc->header()
# Purpose   : A doc-header value; without a name, the names that have a value, in declared order.
# Returns   : The value (undef when it has none), or the names.
sub header
{
    my ( $self, $name ) = @_;
    if ( !defined $name ) {
        return map { $_->[0] } grep { defined $self->{doc_header}{ $_->[0] } } $self->_items();
    }
    return $self->{doc_header}{$name};
}

# Usage     : $doc->set_header('Worktree', '.workspace/P163 (plan/P163-x)')
# Purpose   : Sets a doc-header value; undef takes it away (a mandatory item is then written empty).
# Returns   : 1, or 0 for a name that is no item of the document's type.
sub set_header
{
    my ( $self, $name, $value ) = @_;
    return 0 if !grep { $_->[0] eq $name } $self->_items();
    if ( !defined $value ) {
        delete $self->{doc_header}{$name};
        return 1;
    }
    $self->{doc_header}{$name} = $value;
    return 1;
}

# ------------------------------------------------------------------------------
# Header facts: what the doc header's values say
# ------------------------------------------------------------------------------

# Usage     : my $doc = AAPP::Doc::Head->plan_doc($file)
# Purpose   : A plan read once, for the caller to hold and pass on: the document, or an empty one (no
#             type, no values) for a missing file; an unreadable one carries {error}, the reader's message.
# Returns   : The document.
sub plan_doc
{
    my ( $class, $file ) = @_;
    my ( $rc, $doc ) = defined $file && -f $file ? $class->plan_read($file) : ( RETURN_FAIL, undef );
    return $doc if $rc == RETURN_OK;
    my ( undef, $empty ) = AAPP::Doc::Head->from_text( '', $file );
    $empty->{error} = $doc if defined $doc;
    return $empty;
}

# Usage     : my $id = $doc->plan_id()
# Purpose   : The plan's ID from its Plan ID value, else from a 'P<n>-' file name.
# Returns   : 'P-<n>' (or the Plan ID as written), or undef when neither gives one.
sub plan_id
{
    my ($self) = @_;
    my $id = ( $self->header('Plan ID') // '' ) =~ tr/`//dr;
    return $id if $id ne '';
    my $name = ( $self->{file} // '' ) =~ s{.*/}{}r;
    return $name =~ /^[pP]([0-9]+)-/ ? "P-$1" : undef;
}

# Usage     : my $slug = $doc->status_slug()
# Purpose   : The registry slug of the Status value, matched by the status name (AAPP::Config).
# Returns   : The slug, or undef when the value is missing or names no known status.
sub status_slug
{
    my ($self) = @_;
    my $value = $self->header('Status') // '';
    return if $value eq '';
    require AAPP::Config;
    return AAPP::Config::plan_state_for_status($value);
}

# Usage     : my $slug = $doc->effective_status()
# Purpose   : For a blocked plan, the status slug its Blocked On value records under '(was …)';
#             otherwise the plan's own status slug.
# Returns   : The slug, or ''.
sub effective_status
{
    my ($self) = @_;
    my $slug = $self->status_slug() // '';
    return $slug if $slug ne 'blocked';
    my ( undef, $was ) = blocked_on_parse( $self->header('Blocked On') );
    return $slug if ( $was // '' ) eq '';
    require AAPP::Config;
    my $was_slug = AAPP::Config::plan_state_for_status($was);
    return defined $was_slug && $was_slug ne '' ? $was_slug : $slug;
}

# Usage     : if ( $doc->in_flight() ) { ... }
# Purpose   : Whether the plan is in flight: in development or implemented (AAPP::Implemented::holds_targets),
#             or blocked with either recorded under '(was …)'.
# Returns   : 1 or 0.
sub in_flight
{
    my ($self) = @_;
    require AAPP::Implemented;
    return AAPP::Implemented::holds_targets( $self->effective_status() );
}

# Usage     : my ($sha, $branch) = $doc->base()
# Purpose   : The Base value's parts: the backticked hash the plan started from and its branch.
# Returns   : (sha, branch), each undef when absent.
sub base
{
    my ($self) = @_;
    my $entry = base_parse( $self->header('Base') );
    if ( !$entry || !$entry->{quoted} || $entry->{sha} =~ /[^0-9a-fA-F]/ ) {
        return ( undef, undef );
    }
    return ( $entry->{sha}, $entry->{branch} eq '' ? undef : $entry->{branch} );
}

# Usage     : my $branch = $doc->base_branch()
# Purpose   : The plan's parent branch, named in its Base value.
# Returns   : The branch, or undef for a plan never started or started detached.
sub base_branch
{
    my ($self) = @_;
    my $branch = ( $self->base() )[1];
    return defined $branch && $branch ne 'detached' ? $branch : undef;
}

# Usage     : my @shas = $doc->commits()
# Purpose   : The commits the Commits value records: the hash of each backticked entry.
# Returns   : List of hashes; empty for 'none' or no value.
sub commits
{
    my ($self) = @_;
    return grep { $_ ne '' && !/[^0-9a-fA-F]/ } map { $_->{quoted} ? $_->{sha} : '' } commits_parse( $self->header('Commits') );
}

# Usage     : my ($path, $branch) = $doc->worktree()
# Purpose   : The plan's worktree from its Worktree value '<path> (<branch>)'; the path is relative to the
#             primary checkout.
# Returns   : (path, branch), or () when the value names none.
sub worktree
{
    my ($self) = @_;
    my $value = $self->header('Worktree') // return ();
    my $open = rindex( $value, ' (' );
    return () if $open < 1 || substr( $value, -1 ) ne ')';
    return ( substr( $value, 0, $open ), substr( $value, $open + 2, -1 ) );
}

# Usage     : my @ids = $doc->also_closes()
# Purpose   : The further issues the plan closes, from its Also Closes value.
# Returns   : List of ids ('#<n>').
sub also_closes
{
    my ($self) = @_;
    require AAPP::IssueId;
    return AAPP::IssueId::issue_id_refs( $self->header('Also Closes') // '' );
}

# Usage     : my @ids = $doc->emergency_hotfixes()
# Purpose   : The issues the Emergency Hotfixes value names.
# Returns   : List of ids ('#<n>').
sub emergency_hotfixes
{
    my ($self) = @_;
    require AAPP::IssueId;
    return AAPP::IssueId::issue_id_refs( $self->header('Emergency Hotfixes') // '' );
}

# Usage     : my ($section, $text) = $doc->changelog_decl()
# Purpose   : The plan's declared CHANGELOG entry: '<Added|Changed|Fixed>: <text>'.
# Returns   : (section, text), or () when the value is missing or malformed.
sub changelog_decl
{
    my ($self) = @_;
    my $value = $self->header('Changelog') // return ();
    return $value =~ /^(Added|Changed|Fixed):\s*(.+)$/ ? ( $1, $2 ) : ();
}

# Usage     : my @ids = $doc->header_members()
# Purpose   : The IDs a group's '* **Members:**' value lists, in their order.
# Returns   : List of 'P-<n>'.
sub header_members
{
    my ($self) = @_;
    my $value = $self->header('Members') // '';
    return grep { $_ ne '' && $_ ne 'none' } map { s/^\s+//r =~ s/\s+\z//r } split( /,/, $value );
}

# Usage     : my $landing = $doc->landing()
# Purpose   : Where a group's members start and land: its Landing value, or the first of @LANDINGS
#             ('feature') when it has none.
# Returns   : 'feature' or 'parent'.
sub landing
{
    my ($self) = @_;
    my $value = $self->header('Landing') // '';
    return $value ne '' ? $value : $LANDINGS[0];
}

# Usage     : my $branch = $doc->landing_branch()
# Purpose   : The branch a group's members start from and land on: its Feature Branch under 'feature',
#             its parent (the branch its Base records) under 'parent'.
# Returns   : The branch, or undef while the group has none (not started, or Feature Branch none).
sub landing_branch
{
    my ($self) = @_;
    return $self->base_branch() if $self->landing() eq 'parent';
    my $fb = $self->header('Feature Branch') // '';
    return $fb ne '' && $fb ne 'none' ? $fb : undef;
}

# ------------------------------------------------------------------------------
# The head check
# ------------------------------------------------------------------------------

# Usage     : my @problems = $doc->head_check()
# Purpose   : The head part of the block order check: the title opens the document; a plan's protocol
#             block opens with its start marker; a group's Landing value is one of @LANDINGS. The doc
#             header is in order by its reader.
# Returns   : The problems, each "line <n>: <what>".
sub head_check
{
    my ($self) = @_;
    my @problems;
    my $head = $self->{blocks}[0];
    my $note = sub { my ( $i, $what ) = @_; push @problems, 'line ' . $self->line_number( 0, $i ) . ": $what" };
    if ( !@{$head} || ref( $head->[0] ) || substr( $head->[0], 0, 2 ) ne '# ' ) {
        $note->( 0, 'the document does not open with its level-1 heading' );
    }
    my $type = $self->type() // '';
    my ($p) = grep { ref( $head->[$_] ) eq 'HASH' && $head->[$_]{kind} eq 'protocol' } 0 .. $#{$head};
    if ( ( $type eq 'plan' || $type eq '' ) && defined $p && index( $head->[$p]{lines}[0], $PROTOCOL_START ) != 0 ) {
        $note->( $p, "the protocol block does not open with its start marker ($PROTOCOL_START … -->)" );
    }
    my $landing = $type eq 'group' ? $self->header('Landing') // '' : '';
    if ( $landing ne '' ) {
        my ( $ok, $why ) = AAPP::Util::allow_list( $landing, \@LANDINGS );
        if ( $ok != RETURN_OK ) {
            my @lines = $self->lines();
            my ($at) = grep { index( $lines[$_], '* **Landing:**' ) == 0 } 0 .. $#lines;
            push @problems, 'line ' . ( $at + 1 ) . ": the Landing value $why";
        }
    }
    return @problems;
}

# Usage     : my @lines = $doc->doc_header_lines()
# Purpose   : The doc header's lines for save: each item of the type in declared order (a mandatory one
#             always, an optional one only with a value), then the protocol lines.
# Returns   : The lines, each with its ending.
sub doc_header_lines
{
    my ($self) = @_;
    return ( $self->_header_lines(), $self->protocol_lines() );
}

# Usage     : my @lines = $doc->_header_lines()
# Purpose   : The doc header's own lines, by the write rule of doc_header_lines.
# Returns   : The lines, each with its ending.
sub _header_lines
{
    my ($self) = @_;
    my @lines;
    foreach my $item ( $self->_items() ) {
        my ( $name, $mark ) = @{$item};
        my $value = $self->{doc_header}{$name};
        next if $mark eq 'O' && ( !defined $value || $value eq '' );
        push @lines, _field_render( $name, $value ) . $self->{eol};
    }
    return @lines;
}

# ------------------------------------------------------------------------------
# Value forms of the doc header
# ------------------------------------------------------------------------------

# Usage     : my ($ids, $was, $perm) = blocked_on_parse('#12, #PROJ-7 (was ⚡ In Development); hotfix limit reached (#3)')
# Purpose   : The Blocked On value: the issue ids, the status before the block ('(was …)') and the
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
# Purpose   : The Blocked On value, the form blocked_on_parse reads back.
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
# Purpose   : The Commits value's list, by its ', ' separators; 'none' is empty; quoted says whether the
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
# Purpose   : The Commits value: each hash backticked, joined by ', '.
# Returns   : The text; 'none' for no hash.
sub commits_render
{
    my (@shas) = @_;
    return @shas ? join( ', ', map {"`$_`"} @shas ) : 'none';
}

# Usage     : my $base = base_parse('`8e6e9dc1` (feature/x)')
# Purpose   : The Base value: the hash the plan started from and the branch it was taken from.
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
# Purpose   : The Base value.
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

# ------------------------------------------------------------------------------
# The protocol block
# ------------------------------------------------------------------------------

# Usage     : my $item = $doc->_protocol()
# Purpose   : The protocol item of block 0.
# Returns   : The item, or undef.
sub _protocol
{
    my ($self) = @_;
    my ($p) = grep { ref($_) eq 'HASH' && $_->{kind} eq 'protocol' } @{ $self->{blocks}[0] // [] };
    return $p;
}

# Usage     : my @lines = $doc->protocol_lines()
# Purpose   : The protocol item's lines, as read.
# Returns   : The lines (none for a document of no type).
sub protocol_lines
{
    my ($self) = @_;
    my $p = $self->_protocol();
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
    my $entry = $self->_protocol();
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
    my $entry = $self->_protocol();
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
    my $entry = $self->_protocol();
    my ( $ps, $pe, @faults ) = marker_pair( $entry ? $entry->{lines} : [], 'the plan' );
    return @faults if @faults;
    splice( @{ $entry->{lines} }, $ps + 1, $pe - $ps - 1 );
    return ();
}

1;
