package AAPP::T::Core::DocBody;

use strict;
use warnings;
use utf8;
use 5.026;

use Storable ();
use AAPP::Constants qw(RETURN_OK);
use AAPP::Doc::Head ();
use AAPP::Doc::Plan ();
use AAPP::Doc::Group ();
use AAPP::Doc::Targets ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/doc_body.md. Run alone: prove -l t/core/doc_body.t
# In-process on fixture text: the body's sections, sub-blocks and line edits.

# A plan with every section kind the body tests walk: a fence, level-3 sub-blocks, an own section.
our $FULL = <<'END';
# 🗺️ Plan P-7: Fixture
* **Created:** 2026-11-01
* **Last Refined:** 2026-11-02
* **Target Issue:** none
* **Plan ID:** P-7
* **Changelog:** Added: fixture
* **Commit Mode:** atomic
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Base:** none
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
> invariants
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
- goal

## 2. Technical Blueprint
### Phase 1
```
## not a section
```

## 🔨 3. Implementation Steps & Execution Checklist
### Phase 1
- [ ] Task 1.1

## 💥 4. Blast Radius & System Boundaries
### 📂 Target Files (Modifications & Additions)
- [ ] `NEW FILE` -> `lib/AAPP/Doc.pm` -> The parent.
- [ ] `lib/AAPP/State.pm` -> Accessors.

### 🛑 Out of Bounds (Do Not Touch)
- [ ] `lib/AAPP/Git.pm` -> git stays.

## 📊 Test Rewrite Reference
- reference

## 📦 6. Change Log & Refinement History
* **2026-11-01:** Drafted.
END

# Usage     : my $doc = doc($text)
# Purpose   : A document read from fixture text by the one reader; dies when the read fails.
# Returns   : The document.
sub doc
{
    my ($text) = @_;
    my ( $rc, $doc ) = AAPP::Doc::Head->from_text( $text, '/nonexistent/P7-fixture.md' );
    die "fixture read failed: $doc\n" if $rc != RETURN_OK;
    return $doc;
}

sub test_headings_by_name
{
    my ($self) = @_;
    my $text = $FULL =~ s/## 📊 Test Rewrite Reference/## 📊 7. Test Rewrite Reference/r;
    my $doc  = doc($text);
    $self->eq_or_die( join( ' / ', $doc->sections() ), 'Context & Architectural Goal / Technical Blueprint / Implementation Steps / Blast Radius / Test Rewrite Reference / Change Log', 'sections by name' );
    $self->true_or_die( !defined $doc->section('Implementation Review'), 'an own numbered section is not Implementation Review' );
    $doc->add_section('Implementation Review');
    $self->eq_or_die( join( '', $doc->section_lines('Test Rewrite Reference') ), "- reference\n\n", 'the own section keeps its lines' );
    $self->eq_or_die( join( '', $doc->section_lines('Implementation Review') ), "\n", 'Implementation Review is its own section' );
    $self->eq_or_die( join( '', $doc->section_lines('Change Log') ), "* **2026-11-01:** Drafted.\n\n", 'a default section by name; a blank line before the section added after it' );
    return 1;
}

sub test_level3_inside_their_section
{
    my ($self) = @_;
    my $doc = doc($FULL);
    my $a   = $doc->sub_block( 'Technical Blueprint',  'Phase 1' );
    my $b   = $doc->sub_block( 'Implementation Steps', 'Phase 1' );
    $self->eq_or_die( $a->[1]{lines}[0], "```\n", "the blueprint's Phase 1, its fence one item" );
    $self->eq_or_die( $b->[1], "- [ ] Task 1.1\n", "the steps' Phase 1" );
    my $t = $doc->sub_block( 'Blast Radius', 'Target Files' );
    $self->eq_or_die( scalar( grep { defined AAPP::Doc::Targets::target_parse($_) } @{$t} ), 2, 'Target Files by the start of its name' );
    $self->eq_or_die( $doc->text(), $FULL, 'cutting sub-blocks changes no text' );
    return 1;
}

sub test_sections_added_and_removed_keep_sub_blocks
{
    my ($self) = @_;
    my $doc = doc( $FULL . "<!-- AAPP-CUSTOM -->\n## Custom project additions\n* **Owner:** team\n" );
    $self->eq_or_die( AAPP::Doc::Plan->default_heading('Change Log'), '## 📦 6. Change Log & Refinement History', 'a default heading by name' );
    $self->true_or_die( !defined AAPP::Doc::Plan->default_heading('Test Rewrite Reference'), 'none for a plan\'s own section' );
    my $targets = $doc->sub_block( 'Blast Radius', 'Target Files' );
    $doc->add_section('Open Questions');
    $doc->add_section_before( '## 📋 Amendments Ledger', 'Change Log' );
    $self->true_or_die( $doc->sub_block( 'Blast Radius', 'Target Files' ) == $targets, 'a sub-block cut before a section is added stays found' );
    $self->eq_or_die( $doc->remove_section('Technical Blueprint'), 1, 'a section removed' );
    $self->eq_or_die( $doc->remove_section('Technical Blueprint'), 0, 'a missing one is not' );
    $self->true_or_die( $doc->sub_block( 'Blast Radius', 'Target Files' ) == $targets, 'and after one is removed' );
    $doc->sub_append( 'Blast Radius', 'Target Files', '- [ ] `lib/x.pm` -> added.' );
    my $fresh = doc( $doc->text() );
    $self->eq_or_die( join( ' / ', $fresh->sections() ), 'Context & Architectural Goal / Implementation Steps / Blast Radius / Test Rewrite Reference / Open Questions / Amendments Ledger / Change Log', 'the sections in order' );
    $self->eq_or_die( join( ',', map {"$_=$doc->{headers}{$_}"} sort keys %{ $doc->{headers} } ), join( ',', map {"$_=$fresh->{headers}{$_}"} sort keys %{ $fresh->{headers} } ), 'the index equals a fresh read' );
    $self->eq_or_die( $doc->{custom}, $fresh->{custom}, 'the custom block where a fresh read finds it' );
    $self->eq_or_die( scalar( grep { defined AAPP::Doc::Targets::target_parse($_) } @{ $fresh->sub_block( 'Blast Radius', 'Target Files' ) } ), 3, 'the entry in its sub-block' );
    return 1;
}

sub test_sub_blocks_keep_fence_items
{
    my ($self) = @_;
    my $fence = "```text\n### 🛑 Out of Bounds (Do Not Touch)\n- [ ] `lib/x.pm` -> inside a fence.\n```\n";
    my $text  = $FULL =~ s/(- \[ \] `lib\/AAPP\/State\.pm` -> Accessors\.\n)/$1$fence/r;
    my $doc   = doc($text);
    my ( $list, $index ) = $doc->sub_blocks('Blast Radius');
    $self->eq_or_die( join( ' ', map {"$_=$index->{$_}"} sort keys %{$index} ), 'Out of Bounds (Do Not Touch)=2 Target Files (Modifications & Additions)=1', 'the heading in the fence opens no sub-block' );
    my $t = $doc->sub_block( 'Blast Radius', 'Target Files' );
    $self->eq_or_die( scalar( grep { ref($_) eq 'HASH' && $_->{kind} eq 'fence' } @{$t} ), 1, 'the fence item stays inside its sub-block' );
    $self->eq_or_die( scalar( grep { !ref($_) && defined AAPP::Doc::Targets::target_parse($_) } @{$t} ), 2, 'its entries are the two outside the fence' );
    $self->eq_or_die( $doc->text(), $text, 'cutting sub-blocks changes no text' );
    return 1;
}

sub test_open_questions_skip_fences
{
    my ($self) = @_;
    my $open = "## ❓ 5. Open Questions (Optional / Gate)\n* [ ] **Question 1:** open.\n```markdown\n* [ ] **Question 2:** an example.\n```\n* [x] **Question 3:** settled.\n\n";
    my $doc  = doc( $FULL =~ s/(## 📊 Test Rewrite Reference)/$open$1/r );
    $self->eq_or_die( join( ' | ', $doc->open_questions() ), '* [ ] **Question 1:** open.', 'only the unchecked question outside the fence' );
    return 1;
}

sub test_missing_section_placed_by_headers
{
    my ($self) = @_;
    my $doc = doc( $FULL . "<!-- AAPP-CUSTOM -->\n## Custom project additions\n* **Owner:** team\n" );
    $doc->add_section('Open Questions');
    $doc->add_section('Implementation Review');
    $self->eq_or_die( join( ' / ', $doc->sections() ), 'Context & Architectural Goal / Technical Blueprint / Implementation Steps / Blast Radius / Test Rewrite Reference / Open Questions / Change Log / Implementation Review', 'placed by @HEADERS' );
    my $fresh = doc( $doc->text() );
    $self->eq_or_die( join( ',', map {"$_=$doc->{headers}{$_}"} sort keys %{ $doc->{headers} } ), join( ',', map {"$_=$fresh->{headers}{$_}"} sort keys %{ $fresh->{headers} } ), 'the index equals a fresh read' );
    $self->match_or_die( $doc->text(), qr/## 🔍 7\. Implementation Review\n\n<!-- AAPP-CUSTOM -->\n/, 'before the custom block' );
    return 1;
}

# The head of a plan with no doc header, for the section_text fixtures.
our $HEAD = "# 🗺️ Plan P-99: Test\n<!-- AAPP-PROTOCOL:START v0.9.0 -->\n<!-- AAPP-PROTOCOL:END -->\n";

sub test_extract_plan_section
{
    my ($self) = @_;
    my $s = doc( $HEAD . join( "\n", '## 🔨 3. Steps', '- s3', '## 💥 4. Blast Radius', '### 📂 Target Files', '- [ ] `src/a.py`', '## ❓ 5. Questions', '- s5' ) . "\n" );
    $self->eq_or_die( join( "\n", $s->section_text('Blast Radius') ), join( "\n", '## 💥 4. Blast Radius', '### 📂 Target Files', '- [ ] `src/a.py`' ), 'section 4' );
    my $f = doc( $HEAD . join( "\n", '## 2. Decisions', '- d', '## 4. Docs', '```markdown', '## ⚙️ 2. Codemap', '- c', '```', '## 5. Q' ) . "\n" );
    $self->eq_or_die( join( "\n", $f->section_text('Decisions') ), join( "\n", '## 2. Decisions', '- d' ), 'a fenced heading is not section 2' );
    $self->eq_or_die( join( "\n", $f->section_text('Docs') ), join( "\n", '## 4. Docs', '```markdown', '## ⚙️ 2. Codemap', '- c', '```' ), 'a fenced heading does not end section 4' );
    return 1;
}

sub test_section_table_drives_both_types
{
    my ($self) = @_;
    $self->eq_or_die( AAPP::Doc::Plan->section_key('## 📦 6. Change Log & Refinement History'), 'Change Log', 'a plan heading to its key by the plan table' );
    $self->eq_or_die( AAPP::Doc::Group->section_key('## 3. Members & Order'), 'Members & Order', 'a group heading to its key by the group table' );
    $self->eq_or_die( AAPP::Doc::Plan->section_key('## 3. Members & Order'), 'Members & Order', 'a name of no plan row is the heading\'s own name' );
    $self->eq_or_die( AAPP::Doc::Group->default_heading('Amendments Ledger'), '## 📋 Amendments Ledger', 'a group default heading' );
    $self->true_or_die( !defined AAPP::Doc::Plan->default_heading('Amendments Ledger'), 'none from the plan table' );
    $self->true_or_die( !defined AAPP::Doc::Body->default_heading('Change Log'), 'none for a document of no type' );
    my $g = doc("# 🧩 Group Plan P-40: G\n<!-- AAPP-PROTOCOL v0.9.0 -->\n## 1. Goal\n- g\n\n## 📦 6. Change Log & Refinement History\n- c\n");
    $self->eq_or_die( ref($g), 'AAPP::Doc::Group', 'the group fixture reads as a group' );
    $g->add_section('Members & Order');
    $g->add_section('Amendments Ledger');
    $self->eq_or_die( join( ' / ', $g->sections() ), 'Goal / Members & Order / Amendments Ledger / Change Log', 'group sections placed by the group table' );
    my $p = doc($FULL);
    $self->true_or_die( !defined $p->add_section('Amendments Ledger'), 'a group section is no plan default section' );
    return 1;
}

sub test_sub_blocks_survive_a_copy
{
    my ($self) = @_;
    my $doc = doc($FULL);
    $doc->sub_blocks('Blast Radius');
    $doc->add_sub( 'Blast Radius', '### Amendments' );
    my $copy = Storable::dclone($doc);
    $self->true_or_die( defined $copy->sub_block( 'Blast Radius', 'Target Files' ), 'the copy finds Target Files' );
    $self->true_or_die( defined $copy->sub_block( 'Blast Radius', 'Amendments' ),   'the copy finds the added sub-block' );
    $self->eq_or_die( $copy->sub_append( 'Blast Radius', 'Amendments', '- R1 request' ), 1, 'sub_append into the copy succeeds' );
    $self->eq_or_die( $copy->text(), doc( $copy->text() )->text(), 'the copy saves what a fresh read gives' );
    $self->match_or_die( $copy->text(), qr/### Amendments\n- R1 request\n/, 'the line lands in its sub-block' );
    $self->true_or_die( $doc->text() !~ /R1 request/, 'the original is untouched' );
    return 1;
}

sub test_sub_blocks_index_from_the_list
{
    my ($self) = @_;
    my $doc = doc($FULL);
    my ( $list, $first ) = $doc->sub_blocks('Blast Radius');
    my $size = scalar @{$list};
    my ( undef, $second ) = $doc->sub_blocks('Blast Radius');
    $self->eq_or_die( join( ',', map {"$_=$second->{$_}"} sort keys %{$second} ), join( ',', map {"$_=$first->{$_}"} sort keys %{$first} ), 'the same index twice' );
    $self->eq_or_die( scalar @{$list}, $size, 'a section already nested is not nested again' );
    $self->true_or_die( !exists $doc->{subs}, 'no memo is kept on the document' );
    return 1;
}

# A group plan whose ledger, open questions and blast radius the nesting tests edit.
our $GROUP = <<'END';
# 🧩 Group Plan P-40: Fixture Group
* **Plan ID:** P-40
* **Landing:** feature
* **Members:** P-41
<!-- AAPP-PROTOCOL v0.9.0 -->

## 1. Goal
- the goal

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `ARCHITECTURE.md` -> Sections.

## ❓ 5. Open Questions (Optional / Gate)
* [ ] **Question 1:** open.
* [x] **Question 2:** settled.

## 📋 Amendments Ledger

### Scope Requests
- **R1** 2026-11-03 · P-41 · `lib/x.pm` · a file — approved

## 📦 6. Change Log & Refinement History
* **2026-11-01:** Drafted.
END

sub test_nested_section_reads_as_parsed
{
    my ($self) = @_;
    require AAPP::Amend;
    my $g = doc($GROUP);
    $g->sub_append( 'Amendments Ledger', 'Scope Requests', '- **R2** 2026-11-05 · P-41 · `lib/y.pm` · another file — approved' );
    $g->add_sub( 'Blast Radius', '### Required Test Files' );
    $g->sub_append( 'Blast Radius', 'Required Test Files', '- [ ] `t/x.t` -> the test.' );
    $g->add_sub( 'Open Questions', '### More' );
    $g->sub_append( 'Open Questions', 'More', '* [ ] **Question 3:** nested.' );
    my $fresh = doc( $g->text() );
    my %read = (
        sub_lines       => sub { join( ' | ', $_[0]->sub_lines( 'Scope Requests', 0, 'Amendments Ledger' ) ) },
        open_questions  => sub { join( ' | ', $_[0]->open_questions() ) },
        requests        => sub { join( ' | ', map { $_->{n} } AAPP::Amend::requests( $_[0] ) ) },
        task_counts     => sub { join( '/', AAPP::Doc::Plan::task_counts( $_[0] ) ) },
        required_files  => sub { AAPP::Doc::Targets::has_required_test_files( $_[0] ) },
    );
    foreach my $name ( sort keys %read ) {
        $self->eq_or_die( $read{$name}->($g), $read{$name}->($fresh), "$name reads the edited document as a fresh read" );
    }
    $self->eq_or_die( $read{requests}->($g),       '1 | 2', 'both requests are read' );
    $self->eq_or_die( $read{required_files}->($g), 1,         'the added Required Test Files is found' );
    $self->eq_or_die( scalar( () = $g->open_questions() ), 2, 'the nested question is listed' );
    return 1;
}

sub test_body_lines_walk
{
    my ($self) = @_;
    my $list = [ "## A\n", "- a\n", { kind => 'fence', lines => [ "```\n", "- in\n", "```\n" ] }, [ "### B\n", "- b\n", { kind => 'fence', lines => ["x\n"] }, "- c\n" ] ];
    $self->eq_or_die( join( '', AAPP::Doc::Body::body_lines($list) ), "## A\n- a\n### B\n- b\n- c\n", 'sub-blocks descended, fence items skipped, lines as they stand' );
    return 1;
}

sub test_checkbox_parse
{
    my ($self) = @_;
    my %want = ( "- [ ] open\n" => '0 open', '- [x] done' => '1 done', '  - [X] upper' => '1 upper', '* [ ] **Question 1:** q' => '0 **Question 1:** q' );
    foreach my $line ( sort keys %want ) {
        my $box = AAPP::Doc::Body::checkbox_parse($line);
        $self->eq_or_die( $box ? "$box->{ticked} $box->{text}" : 'undef', $want{$line}, "'$line' parses" );
    }
    foreach my $line ( '- plain', '-[ ] no space', '- [y] other', '[ ] bare', '' ) {
        $self->true_or_die( !defined AAPP::Doc::Body::checkbox_parse($line), "'$line' is no checkbox" );
    }
    return 1;
}

sub test_checkbox_dropped
{
    my ($self) = @_;
    my %want = ( '- [-] Task 1.2: gone (DEV-1)' => '0 1 Task 1.2: gone (DEV-1)', '- [x] done' => '1 0 done', '- [ ] open' => '0 0 open' );
    foreach my $line ( sort keys %want ) {
        my $box = AAPP::Doc::Body::checkbox_parse($line);
        $self->eq_or_die( $box ? "$box->{ticked} $box->{dropped} $box->{text}" : 'undef', $want{$line}, "'$line' parses" );
    }
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
