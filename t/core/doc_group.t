package AAPP::T::Core::DocGroup;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Doc::Group ();
use AAPP::Doc::Head ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/doc_group.md. Run alone: prove -l t/core/doc_group.t
# Literal expectations on purpose: this file pins the group plan format.

our $GROUP = <<'END';
# 🧩 Group Plan P-40: Fixture Group
* **Created:** 2026-11-01
* **Last Refined:** 2026-11-02
* **Plan ID:** P-40
* **Changelog:** Added: fixture group
* **Commit Mode:** atomic
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Landing:** feature
* **Members:** P-41, P-42
* **Commits:** none
<!-- AAPP-PROTOCOL v0.9.0 -->

---

## 1. Goal
- the goal

## 2. Shared Decisions
- a decision

## 3. Members & Order
Members run in order.

1. **P-41** (`P41-reader.md`): the reader
2. **P-42** (`P42-writer.md`): the writer

## Architecture & Codemap
### ARCHITECTURE.md
No changes.

### .agents/CODEMAP.md
No changes.

<!-- AAPP-GROUP-SPEC:END -->

---

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `ARCHITECTURE.md` -> Sections.

### 🛑 Out of Bounds (Do Not Touch)

---

## ❓ 5. Open Questions (Optional / Gate)
* [x] **Question 1:** settled.

---

## 📋 Amendments Ledger

### Scope Requests
- **R1** 2026-11-03 · P-41 · `lib/x.pm` · a file — approved

### Decisions
- **D1** 2026-11-04 · § 2. Shared Decisions · R1 · a decision recorded

---

## 📦 6. Change Log & Refinement History
* **2026-11-01:** Group drafted.
END

# Usage     : my $doc = group_doc($text)
# Purpose   : A group document from fixture text (no file is written until save); dies when the read fails.
# Returns   : The document.
sub group_doc
{
    my ($text) = @_;
    my ( $rc, $doc ) = AAPP::Doc::Group->from_text( $text, '/nonexistent/P40-fixture-group.md' );
    die "fixture read failed: $doc\n" if $rc != RETURN_OK;
    return $doc;
}

# Usage     : my $text = members_text($doc)
# Purpose   : The member lines of a document's '## 3. Members & Order' and its Members field, one text.
# Returns   : The text.
sub members_text
{
    my ($doc) = @_;
    my @lines = grep { /^[0-9]+\. \*\*P-/ } map { AAPP::Doc::bare($_) } $doc->chapter('members_order');
    return join( "\n", @lines, 'Members: ' . $doc->header('Members') ) . "\n";
}

sub test_type_from_title
{
    my ($self) = @_;
    $self->eq_or_die( group_doc($GROUP)->type(), 'group', 'a title starting Group Plan P- is the group type' );
    $self->eq_or_die( AAPP::Doc::Head::type_of_title("# 🗺️ Plan P-7: x\n"), 'plan', 'Plan P- is not' );
    return 1;
}

sub test_head_fields_in_definition_order
{
    my ($self) = @_;
    my $doc = group_doc($GROUP);
    $doc->set_header( 'Landing',        'parent' );
    $doc->set_header( 'Feature Branch', 'feature/fixture-group' );
    $self->eq_or_die( join( ',', $doc->header() ), 'Created,Last Refined,Plan ID,Changelog,Commit Mode,Changelog Mode,Status,Base,Feature Branch,Landing,Members,Commits', 'the group items in the declared order' );
    $self->match_or_die( $doc->text(), qr/\* \*\*Base:\*\* none\n\* \*\*Feature Branch:\*\* feature\/fixture-group\n\* \*\*Landing:\*\* parent\n\* \*\*Members:\*\* P-41, P-42\n\* \*\*Commits:\*\* none\n<!-- AAPP-PROTOCOL v0\.9\.0 -->\n/, 'rendered in that order, the protocol block last' );
    return 1;
}

sub test_landing_field_parses_and_renders
{
    my ($self) = @_;
    my $text = $GROUP =~ s/\* \*\*Landing:\*\* feature\n/* **Landing:** parent\n/r;
    my $doc  = group_doc($text);
    $self->eq_or_die( $doc->header('Landing'), 'parent', 'the Landing value reads back' );
    $self->eq_or_die( join( ',', ( $doc->header() )[ 7 .. 9 ] ), 'Base,Landing,Members', 'an item after Base' );
    $self->eq_or_die( $doc->text(), $text, 'a round trip writes the same bytes' );
    $doc->set_header( 'Landing', 'feature' );
    $self->match_or_die( $doc->text(), qr/\* \*\*Base:\*\* none\n\* \*\*Landing:\*\* feature\n\* \*\*Members:\*\*/, 'a new value renders in place' );
    return 1;
}

sub test_landing_missing_written_empty
{
    my ($self) = @_;
    my $doc = group_doc( $GROUP =~ s/\* \*\*Landing:\*\* feature\n//r );
    $self->true_or_die( !defined $doc->header('Landing'), 'a group without the line reads no value' );
    $self->eq_or_die( $doc->text(), $GROUP =~ s/\* \*\*Landing:\*\* feature\n/* **Landing:**\n/r, 'save writes the mandatory item empty' );
    $self->eq_or_die( join( '|', $doc->order_check() ), '', 'an empty Landing passes the block check' );
    return 1;
}

sub test_landing_unknown_value_refused
{
    my ($self) = @_;
    my $at = sub { $GROUP =~ s/(\* \*\*Landing:\*\* )feature\n/$1$_[0]\n/r };
    $self->eq_or_die( join( '|', group_doc( $at->('parent') )->order_check() ),  '', 'parent passes' );
    $self->eq_or_die( join( '|', group_doc( $at->('feature') )->order_check() ), '', 'feature passes' );
    $self->eq_or_die( join( '|', group_doc( $at->('Parent') )->order_check() ), "line 10: the Landing value 'Parent' is not one of: feature, parent", 'any other value is refused, naming both values' );
    return 1;
}

sub test_chapters_by_name
{
    my ($self) = @_;
    my $doc = group_doc($GROUP);
    my %first = (
        goal                 => '- the goal',
        decisions            => '- a decision',
        members_order        => 'Members run in order.',
        architecture_codemap => '### ARCHITECTURE.md',
        blast_radius         => '### 📂 Target Files (Modifications & Additions)',
        open_questions       => '* [x] **Question 1:** settled.',
        ledger               => '### Scope Requests',
        change_log           => '* **2026-11-01:** Group drafted.',
    );
    foreach my $name ( sort keys %first ) {
        my ($line) = grep { /\S/ } map { AAPP::Doc::bare($_) } $doc->chapter($name);
        $self->eq_or_die( $line, $first{$name}, "the chapter '$name' found by name" );
    }
    $self->eq_or_die( AAPP::Doc::bare( ( $doc->chapter('header') )[0] ), '# 🧩 Group Plan P-40: Fixture Group', 'the header chapter is the head block' );
    return 1;
}

sub test_members_order_records
{
    my ($self) = @_;
    my @m = group_doc($GROUP)->members_order();
    $self->eq_or_die( scalar(@m), 2, 'two members' );
    $self->eq_or_die( join( '|', map { "$_->{order},$_->{id},$_->{number},$_->{slug},$_->{description}" } @m ), '1,P-41,41,reader,the reader|2,P-42,42,writer,the writer', 'order, id, number, slug and description' );
    return 1;
}

sub test_add_member_positions
{
    my ($self) = @_;
    my @cases = (
        [ [ 'top' ],            "1. **P-43** (`P43-new.md`): the new one\n2. **P-41** (`P41-reader.md`): the reader\n3. **P-42** (`P42-writer.md`): the writer\nMembers: P-43, P-41, P-42\n" ],
        [ [ 'last' ],           "1. **P-41** (`P41-reader.md`): the reader\n2. **P-42** (`P42-writer.md`): the writer\n3. **P-43** (`P43-new.md`): the new one\nMembers: P-41, P-42, P-43\n" ],
        [ [ 'before', 'P-42' ], "1. **P-41** (`P41-reader.md`): the reader\n2. **P-43** (`P43-new.md`): the new one\n3. **P-42** (`P42-writer.md`): the writer\nMembers: P-41, P-43, P-42\n" ],
        [ [ 'after', 'P-41' ],  "1. **P-41** (`P41-reader.md`): the reader\n2. **P-43** (`P43-new.md`): the new one\n3. **P-42** (`P42-writer.md`): the writer\nMembers: P-41, P-43, P-42\n" ],
    );
    foreach my $c (@cases) {
        my $doc = group_doc($GROUP);
        my ( $rc, $msg ) = $doc->add_member( 'P-43', 'P43-new.md', @{ $c->[0] }[ 0, 1 ], 'the new one' );
        $self->eq_or_die( $rc, RETURN_OK, "@{ $c->[0] }: placed", $msg );
        $self->eq_or_die( members_text($doc), $c->[1], "@{ $c->[0] }: §3 renumbered and the header synced" );
    }
    my $doc = group_doc($GROUP);
    my ( $rc, $msg ) = $doc->add_member( 'P-43', 'P43-new.md', 'after', 'P-99', 'x' );
    $self->eq_or_die( $rc, RETURN_FAIL, 'an anchor outside the group is refused' );
    $self->eq_or_die( $msg, 'P-99 is not a member of the group', 'and named' );
    ( $rc, $msg ) = $doc->add_member( 'P-41', 'P41-reader.md', 'last', undef, 'x' );
    $self->eq_or_die( $msg, 'P-41 is already a member of the group', 'a member is not added twice' );
    $self->eq_or_die( $doc->text(), $GROUP, 'the refusals changed nothing' );
    my $empty = group_doc( $GROUP =~ s/\n1\. \*\*P-41.*?\n2\. \*\*P-42[^\n]*\n//sr =~ s/P-41, P-42/none/r );
    ( $rc, $msg ) = $empty->add_member( 'P-43', 'P43-new.md', 'top', undef, 'the first' );
    $self->match_or_die( $empty->text(), qr/Members run in order\.\n1\. \*\*P-43\*\* \(`P43-new\.md`\): the first\n\n## Architecture/, 'the first member goes after the section text' );
    return 1;
}

sub test_reorder_renumbers
{
    my ($self) = @_;
    my $doc = group_doc($GROUP);
    my ( $rc, $msg ) = $doc->reorder_member( 'P-42', 'top' );
    $self->eq_or_die( $rc, RETURN_OK, 'moved', $msg );
    $self->eq_or_die( members_text($doc), "1. **P-42** (`P42-writer.md`): the writer\n2. **P-41** (`P41-reader.md`): the reader\nMembers: P-42, P-41\n", 'renumbered, the header synced' );
    ( $rc, $msg ) = $doc->reorder_member( 'P-42', 'after', 'P-41' );
    $self->eq_or_die( members_text($doc), "1. **P-41** (`P41-reader.md`): the reader\n2. **P-42** (`P42-writer.md`): the writer\nMembers: P-41, P-42\n", 'moved back after its anchor' );
    ( $rc, $msg ) = $doc->reorder_member( 'P-42', 'before', 'P-99' );
    $self->eq_or_die( $rc, RETURN_FAIL, 'an unknown anchor is refused' );
    $self->eq_or_die( members_text($doc), "1. **P-41** (`P41-reader.md`): the reader\n2. **P-42** (`P42-writer.md`): the writer\nMembers: P-41, P-42\n", 'and the order kept' );
    ( $rc, $msg ) = $doc->remove_member('P-41');
    $self->eq_or_die( members_text($doc), "1. **P-42** (`P42-writer.md`): the writer\nMembers: P-42\n", 'a removed member leaves both, the rest renumbered' );
    return 1;
}

sub test_sync_members_header
{
    my ($self) = @_;
    my $doc = group_doc( $GROUP =~ s/\* \*\*Members:\*\* P-41, P-42/* **Members:** P-42/r );
    $self->eq_or_die( join( ',', $doc->header_members() ), 'P-42', 'the header as written' );
    $doc->sync_members();
    $self->eq_or_die( $doc->header('Members'), 'P-41, P-42', '* **Members:** follows §3' );
    return 1;
}

sub test_fixed_forms_without_regex
{
    my ($self) = @_;
    my $m = AAPP::Doc::Group::member_parse('12. **P-7** (`P7-a-b.md`): text with: colons and **stars**');
    $self->eq_or_die( "$m->{n}|$m->{id}|$m->{file}|$m->{slug}|$m->{description}", '12|P-7|P7-a-b.md|a-b|text with: colons and **stars**', 'a member line on its separators' );
    $self->eq_or_die( AAPP::Doc::Group::member_render($m), '12. **P-7** (`P7-a-b.md`): text with: colons and **stars**', 'rendered back unchanged' );
    my $bare = AAPP::Doc::Group::member_parse('3. **P-9**: no file');
    $self->eq_or_die( "$bare->{id}|$bare->{file}|$bare->{description}", 'P-9||no file', 'the file part is optional' );
    my $noted = AAPP::Doc::Group::member_parse('14. **P-20** (`P20-last.md`, `📝 Refining` until its turn): the last');
    $self->eq_or_die( "$noted->{file}|$noted->{description}", 'P20-last.md|the last', 'a bracket with a note: its first backticked part is the file' );
    my $doc_noted = group_doc( $GROUP =~ s/\(`P42-writer\.md`\)/(`P42-writer.md`, kept note)/r );
    $doc_noted->reorder_member( 'P-42', 'top' );
    $self->match_or_die( $doc_noted->text(), qr/^1\. \*\*P-42\*\* \(`P42-writer\.md`, kept note\): the writer$/m, 'renumbering keeps the rest of the line' );
    foreach my $line ( 'x. **P-7**: a', '1. **P-x**: a', '1. **P-7** text', '- **P-7**: a', '| 1 | P-7 |' ) {
        $self->eq_or_die( AAPP::Doc::Group::member_parse($line) // 'none', 'none', "no member line: '$line'" );
    }
    my $doc = group_doc($GROUP);
    $self->eq_or_die( join( ',', $doc->header_members() ), 'P-41,P-42', 'the Members field on its commas' );
    $self->eq_or_die( join( '|', $doc->decision_lines() ), '- **D1** 2026-11-04 · § 2. Shared Decisions · R1 · a decision recorded', 'decision lines through their parser' );
    return 1;
}

sub test_block_order_rules
{
    my ($self) = @_;
    my $problems = sub { join( ' | ', group_doc( $_[0] )->order_check() ) };
    $self->eq_or_die( $problems->($GROUP), '', 'a standard group plan passes' );
    my @cases = (
        [ sub { $_[0] =~ s/(## 2\. Shared Decisions\n- a decision\n\n)(## 3\. Members & Order\n.*?)(## Architecture)/$2$1$3/sr }, qr/the section 'Shared Decisions' is out of order/ ],
        [ sub { $_[0] =~ s/(## 1\. Goal\n)/$1\n## 1. Goal\n/r },                                                              qr/the section 'Goal' appears twice/ ],
        [ sub { $_[0] =~ s/## 3\. Members & Order/## 4. Members & Order/r },                                                    qr/the section 'Members & Order' carries the number 4, not 3/ ],
        [ sub { $_[0] =~ s/## Architecture & Codemap/## 3. Architecture & Codemap/r },                                          qr/the section 'Architecture & Codemap' carries the number 3; it carries none/ ],
        [ sub { $_[0] =~ s/(## Architecture & Codemap)/## 7. Rollout\n- own\n\n$1/r },                                          qr/the section 'Rollout' carries the number 7 of 'no default section'; a group's own sections carry no number/ ],
        [ sub { $_[0] =~ s/## 📋 Amendments Ledger\n.*?(## 📦)/$1/sr },                                                         qr/the section 'Amendments Ledger' is missing/ ],
    );
    foreach my $k ( 0 .. $#cases ) {
        $self->match_or_die( $problems->( $cases[$k][0]->($GROUP) ), $cases[$k][1], "rule $k refuses its fixture" );
    }
    my $fenced = $GROUP =~ s/(### ARCHITECTURE\.md\n)No changes\.\n/$1````markdown\n## 1. Goal\n````\n/r;
    $self->eq_or_die( $problems->($fenced), '', 'a heading inside a fence is text' );
    $self->eq_or_die( join( ' | ', AAPP::Doc::Group::order_check( group_doc( $GROUP =~ s/^# 🧩 Group Plan P-40/# 🗺️ Plan P-40/r ) ) ), '', 'another type is not checked by the group rules' );
    return 1;
}

sub test_nested_fences
{
    my ($self) = @_;
    my $fence = "````markdown\n## Modules\n```perl\n## not a section\n### nor a sub-block\n```\n````\n";
    my $text  = $GROUP =~ s/(### ARCHITECTURE\.md\n)No changes\.\n/$1$fence/r;
    my $doc   = group_doc($text);
    $self->eq_or_die( join( ' / ', $doc->sections() ), join( ' / ', group_doc($GROUP)->sections() ), 'no section from inside the fence' );
    my $list = $doc->section_list('Architecture & Codemap');
    my @fences = grep { ref($_) eq 'HASH' && $_->{kind} eq 'fence' } @{$list};
    $self->eq_or_die( scalar(@fences) . ' ' . scalar( @{ $fences[0]{lines} } ), '1 7', 'the four-backtick fence is one item, the inner block inside it' );
    $self->eq_or_die( join( ' | ', $doc->order_check() ), '', 'the group still passes its order check' );
    my ( undef, $spec ) = $doc->render_spec();
    $self->true_or_die( index( $spec, $fence ) > 0 && index( $spec, 'AAPP-GROUP-SPEC:END' ) < 0, 'the spec holds the fence and stops at the delimiter', $spec );
    $self->eq_or_die( $doc->text(), $text, 'read back as written' );
    return 1;
}

# Usage     : my $text = docs_group()
# Purpose   : The fixture group with a section of each file taken over and two sections listed for removal.
# Returns   : The text.
sub docs_group
{
    my $docs = <<'END';
### ARCHITECTURE.md
<!-- aapp-base: 1111111111111111111111111111111111111111 aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa -->
````markdown
## Modules
the modules
````

````markdown
## 🧪 Added
new text
````

### .agents/CODEMAP.md
No changes.

### Remove
*The sections this group removes.*
<!-- aapp-base: 2222222222222222222222222222222222222222 bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb -->
- `ARCHITECTURE.md` · § ## Old · Part
- `.agents/CODEMAP.md` · § ### 🧪 Runner (`lib/x.pm`)

END
    return $GROUP =~ s/### ARCHITECTURE\.md\nNo changes\.\n\n### \.agents\/CODEMAP\.md\nNo changes\.\n\n/$docs/r;
}

sub test_docs_sections_by_file
{
    my ($self) = @_;
    my $doc = group_doc( docs_group() );
    my @s   = $doc->docs_sections('ARCHITECTURE.md');
    $self->eq_or_die( join( '|', map { $_->{heading} } @s ), '## Modules|## 🧪 Added', 'the sections under their file' );
    $self->eq_or_die( join( '/', @{ $s[0]{lines} } ), '## Modules/the modules', 'a section\'s text, without its fence' );
    $self->eq_or_die( $s[0]{base}, ( '1' x 40 ) . ' ' . ( 'a' x 64 ), 'its base' );
    $self->eq_or_die( $s[1]{base}, '', 'a section without a base line has none' );
    $self->eq_or_die( scalar( $doc->docs_sections('.agents/CODEMAP.md') ), 0, 'No changes. gives no section' );
    my $old = group_doc( docs_group() =~ s/1{40} a{64}/@{[ 'a' x 64 ]}/r );
    $self->eq_or_die( ( $old->docs_sections('ARCHITECTURE.md') )[0]{base}, '', 'a base line that does not parse counts as none' );
    return 1;
}

sub test_docs_removals_parse
{
    my ($self) = @_;
    my ( $removals, $unread ) = group_doc( docs_group() )->docs_removals();
    $self->eq_or_die( join( '|', map {"$_->{file}=$_->{heading}"} @{$removals} ), 'ARCHITECTURE.md=## Old · Part|.agents/CODEMAP.md=### 🧪 Runner (`lib/x.pm`)', 'each line\'s file and heading, its separators and backticks kept' );
    $self->eq_or_die( join( '|', map { $_->{base} } @{$removals} ), ( '2' x 40 ) . ' ' . ( 'b' x 64 ) . '|', 'the base line above each' );
    $self->eq_or_die( scalar( @{$unread} ), 0, 'the explanation is no unreadable line' );
    foreach my $line ( '- `CODEMAP.md` · § ## Old', '- `ARCHITECTURE.md` · § Old', '- `ARCHITECTURE.md` · `## Old`', '- ARCHITECTURE.md ## Old', 'ARCHITECTURE.md' ) {
        ( $removals, $unread ) = group_doc( docs_group() =~ s/^- `ARCHITECTURE\.md` · § ## Old · Part$/$line/mr )->docs_removals();
        $self->eq_or_die( scalar( @{$removals} ) . ' ' . join( '|', @{$unread} ), "1 $line", "given as unreadable: $line" );
    }
    return 1;
}

sub test_set_docs_base_writes_above
{
    my ($self) = @_;
    my $doc  = group_doc( docs_group() );
    my $base = ( '3' x 40 ) . ' ' . ( 'c' x 64 );
    $self->true_or_die( $doc->set_docs_base( 'ARCHITECTURE.md', '## Modules', $base ), 'a base line replaced' );
    $self->true_or_die( $doc->set_docs_base( 'ARCHITECTURE.md', '## 🧪 Added', 'new' ), 'one added above a section' );
    $self->true_or_die( $doc->set_docs_base( '.agents/CODEMAP.md', '### 🧪 Runner (`lib/x.pm`)', $base ), 'and above a removal line' );
    $self->true_or_die( !$doc->set_docs_base( 'ARCHITECTURE.md', '## Elsewhere', $base ), 'an entry not there is told' );
    my $want = docs_group() =~ s/1{40} a{64}/$base/r =~ s/(````markdown\n## 🧪 Added)/<!-- aapp-base: new -->\n$1/r =~ s/(- `\.agents\/CODEMAP\.md` · § )/<!-- aapp-base: $base -->\n$1/r;
    $self->eq_or_die( $doc->text(), $want, 'the rest byte-identical' );
    return 1;
}

sub test_set_docs_section_replaces_fence_body
{
    my ($self) = @_;
    my $doc = group_doc( docs_group() );
    $self->true_or_die( $doc->set_docs_section( 'ARCHITECTURE.md', '## Modules', [ '## Modules', 'merged', '' ] ), 'the section is written' );
    $self->eq_or_die( $doc->text(), docs_group() =~ s/the modules\n/merged\n\n/r, 'inside its fence, the rest byte-identical' );
    $doc->set_docs_section( 'ARCHITECTURE.md', '## Modules', [ '## Modules', '````', 'x', '````' ] );
    my $again = group_doc( $doc->text() );
    $self->eq_or_die( join( '/', @{ ( $again->docs_sections('ARCHITECTURE.md') )[0]{lines} } ), '## Modules/````/x/````', 'a text holding the fence\'s own marker stays one section' );
    $self->true_or_die( !$doc->set_docs_section( 'ARCHITECTURE.md', '## Elsewhere', ['x'] ), 'a section not there is told' );
    return 1;
}

sub test_render_spec_stops_at_delimiter
{
    my ($self) = @_;
    my $doc = group_doc( $GROUP =~ s/### Decisions\n- \*\*D1\*\*[^\n]*\n/### Decisions\n/r );
    my ( $rc, $text ) = $doc->render_spec();
    $self->eq_or_die( $rc, RETURN_OK, 'rendered' );
    $self->true_or_die( index( $text, '### .agents/CODEMAP.md' ) > 0, 'the specification up to the delimiter', $text );
    foreach my $after ( 'AAPP-GROUP-SPEC:END', 'Blast Radius', 'Amendments Ledger', 'Approved Decisions' ) {
        $self->true_or_die( index( $text, $after ) < 0, "nothing after the delimiter: no '$after'", $text );
    }
    ( $rc, $text ) = group_doc( $GROUP =~ s/<!-- AAPP-GROUP-SPEC:END -->\n//r )->render_spec();
    $self->eq_or_die( $rc,   RETURN_FAIL,                                                   'no delimiter refuses' );
    $self->eq_or_die( $text, 'the group plan has no <!-- AAPP-GROUP-SPEC:END --> line', 'naming it' );
    return 1;
}

sub test_render_spec_appends_decisions
{
    my ($self) = @_;
    my ( $rc, $text ) = group_doc($GROUP)->render_spec();
    $self->match_or_die( $text, qr/No changes\.\n\n## Approved Decisions\n- \*\*D1\*\* 2026-11-04 · § 2\. Shared Decisions · R1 · a decision recorded\n\z/, 'the D lines follow the specification' );
    $self->true_or_die( index( $text, '**R1**' ) < 0,         'no request line', $text );
    $self->true_or_die( index( $text, 'Group drafted' ) < 0, 'no change log',   $text );
    my ( undef, $data ) = group_doc($GROUP)->spec_data();
    $self->eq_or_die( join( '|', $data->{goal}, $data->{shared_decisions}, scalar( @{ $data->{members} } ), $data->{decisions}[0]{k} ), '- the goal|- a decision|2|1', 'the same as data' );
    return 1;
}

sub test_group_landing_and_branch
{
    my ($self) = @_;
    my ( undef, $feature ) = AAPP::Doc::Head->from_text( $GROUP =~ s/\* \*\*Landing:\*\* feature\n//r =~ s/(\* \*\*Members:)/* **Feature Branch:** feature\/p40\n$1/r, '' );
    $self->eq_or_die( $feature->landing(),        'feature',     'no Landing value: feature' );
    $self->eq_or_die( $feature->landing_branch(), 'feature/p40', 'under feature: its Feature Branch' );
    my ( undef, $parent ) = AAPP::Doc::Head->from_text( $GROUP =~ s/(\* \*\*Landing:\*\*) feature/$1 parent/r =~ s/(\* \*\*Base:\*\*) none/$1 `abc123` (develop)/r, '' );
    $self->eq_or_die( $parent->landing(),        'parent',  'Landing parent' );
    $self->eq_or_die( $parent->landing_branch(), 'develop', 'under parent: the branch its Base records' );
    my ( undef, $unstarted ) = AAPP::Doc::Head->from_text( $GROUP, '' );
    $self->eq_or_die( $unstarted->landing_branch() // 'undef', 'undef', 'not started: no branch' );
    return 1;
}

sub test_plan_type
{
    my ($self) = @_;
    my %files = (
        "$self->{scratch}/P40-fixture-group.md" => [ $GROUP,                                                       'group' ],
        "$self->{scratch}/P7-plain.md"          => [ "# 🗺️ Plan P-7: Plain\n* **Plan ID:** P-7\n<!-- AAPP-PROTOCOL v0.9.0 -->\n",        'plan' ],
        "$self->{scratch}/fix-12.md"            => [ "# 🩹 Issue Fix #12\n* **Plan ID:** #12\n<!-- AAPP-PROTOCOL v0.9.0 -->\n",           'miniplan' ],
        "$self->{scratch}/amend-P40-R3.md"      => [ "# 🧩 Amendment R3 (P-40): x\n* **Plan ID:** P40-R3\n<!-- AAPP-PROTOCOL v0.9.0 -->\n", 'amendment' ],
    );
    foreach my $file ( sort keys %files ) {
        AAPP::Tests::write_text( $file, $files{$file}[0] );
        $self->eq_or_die( AAPP::Doc::Head->plan_doc($file)->type() // 'undef', $files{$file}[1], ( $file =~ s{.*/}{}r ) . ": its type" );
    }
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
