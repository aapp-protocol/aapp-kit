package AAPP::T::Core::DocHead;

use strict;
use warnings;
use utf8;
use 5.026;

use Encode ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Doc::Head ();
use AAPP::Doc::Plan ();
use AAPP::Doc::Targets ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/doc_head.md. Run alone: prove -l t/core/doc_head.t
# Literal expectations on purpose: this file pins the doc header format.

our $PLAN = <<'END';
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
<!-- AAPP-PROTOCOL:END -->

---

## 1. Context & Architectural Goal
- goal

## 📦 6. Change Log & Refinement History
* **2026-11-01:** Drafted.
END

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
* **Members:** P-41
* **Commits:** none
<!-- AAPP-PROTOCOL v0.9.0 -->

---

## 1. Goal
- the goal
END

our $MINI = <<'END';
# 🩹 Issue Fix #221
* **Target Issue:** #221
* **Plan ID:** #221
* **Changelog:** Fixed: a fix
* **Status:** ⚡ In Development
* **Commits:** none
<!-- AAPP-PROTOCOL v0.9.0 -->

A note.

## 💥 4. Blast Radius & System Boundaries

### 📂 Target Files (Modifications & Additions)
- [ ] `src/x.txt`
END

our $AMEND = <<'END';
# 🧩 Amendment R3 (P-7): a summary
* **Plan ID:** amend-P7-R3
* **Amendment:** R3 of P-7 (by P-8)
* **Status:** ⚡ In Development
* **Commits:** none
<!-- AAPP-PROTOCOL v0.9.0 -->

A note.
END

# A plan with every default section kind the section tests walk: a fence, level-3 sub-blocks, an own section.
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
# Purpose   : A document read from fixture text; dies when the read fails.
# Returns   : The document.
sub doc
{
    my ($text) = @_;
    my ( $rc, $doc ) = AAPP::Doc::Head->from_text( $text, '/nonexistent/fixture.md' );
    die "fixture read failed: $doc\n" if $rc != RETURN_OK;
    return $doc;
}

sub test_reader_blesses_by_type
{
    my ($self) = @_;
    my %want = ( $PLAN => 'AAPP::Doc::Plan plan', $GROUP => 'AAPP::Doc::Group group', $MINI => 'AAPP::Doc::Plan miniplan', $AMEND => 'AAPP::Doc::Plan amendment' );
    foreach my $text ( sort keys %want ) {
        my $d = doc($text);
        $self->eq_or_die( ref($d) . ' ' . $d->type(), $want{$text}, "the title gives $want{$text}" );
    }
    my $other = doc( "# Notes\n* **Plan ID:** x\n<!-- AAPP-PROTOCOL v0.9.0 -->\n" );
    $self->eq_or_die( ref($other) . ' ' . ( $other->type() // 'none' ), 'AAPP::Doc::Head none', 'an unknown title: the header module, no type' );
    return 1;
}

sub test_group_read_loads_no_plan_body
{
    my ($self) = @_;
    my $file = "$self->{scratch}/P40-group.md";
    AAPP::Tests::write_text( $file, $GROUP );
    my $code = 'use AAPP::Doc::Head; my ($rc, $d) = AAPP::Doc::Head->plan_read($ARGV[0]); print ref($d), " ", ( $INC{"AAPP/Doc/Plan.pm"} ? "plan loaded" : "no plan body" );';
    my $r = $self->run_cmd( $^X, "-I$self->{kit}/lib", '-e', $code, $file );
    $self->eq_or_die( $r->{out}, 'AAPP::Doc::Group no plan body', 'a group read loads no plan body' );
    return 1;
}

sub test_missing_marker_is_malformed
{
    my ($self) = @_;
    my $text = $PLAN =~ s/<!-- AAPP-PROTOCOL:START v0\.9\.0 -->\n<!-- AAPP-PROTOCOL:END -->\n//r;
    my ( $rc, $why ) = AAPP::Doc::Head->from_text( $text, '/nonexistent/P7-fixture.md' );
    $self->eq_or_die( $rc, RETURN_FAIL, 'a document without its protocol marker is refused' );
    $self->match_or_die( $why, qr/protocol marker/, 'naming the marker', $why );
    my $file = "$self->{scratch}/P7-broken.md";
    AAPP::Tests::write_text( $file, $text );
    my $r = $self->run_cmd( $^X, "-I$self->{kit}/lib", '-e', 'use AAPP::Constants qw(RETURN_OK); use AAPP::Doc::Head; use AAPP::Logger; my ($rc, $why) = AAPP::Doc::Head->plan_read($ARGV[0]); AAPP::Logger::print_msg($rc, $why, 0) if $rc != RETURN_OK; exit($rc == RETURN_OK ? 0 : 1);', $file );
    $self->match_or_die( $r->{out} . $r->{err}, qr/\[ ERROR\s*\]/, 'read from a file it gives an [ ERROR ] line', $r->{out} . $r->{err} );
    return 1;
}

sub test_stray_lines_go_to_custom
{
    my ($self) = @_;
    my $text = $PLAN =~ s/(\* \*\*Base:\*\* none\n)/$1* **Owner:** team-a\n/r;
    $text =~ s/(\* \*\*Commits:\*\* none\n)/$1\na stray line\n\n/;
    my $d = doc($text);
    $self->true_or_die( !defined $d->header('Owner'), 'an unknown doc-header line is no header value' );
    my $custom = $d->{blocks}[ $d->{custom} ];
    my @lines = map { AAPP::Doc::bare($_) } @{$custom};
    $self->eq_or_die( join( ' | ', @lines ), "$AAPP::Doc::Head::CUSTOM_MARKER | ## $AAPP::Doc::Head::CUSTOM_HEADING | * **Owner:** team-a | a stray line", 'both go first into the custom section, in order, empty lines dropped' );
    return 1;
}

sub test_header_getter_and_setter
{
    my ($self) = @_;
    my $d = doc($PLAN);
    $self->eq_or_die( $d->header('Status'), '🟣 Under Review', 'the getter gives a value' );
    $self->eq_or_die( join( ',', $d->header() ), 'Created,Last Refined,Target Issue,Plan ID,Changelog,Commit Mode,Changelog Mode,Status,Base,Commits', 'the names present, in declared order' );
    $d->set_header( 'Worktree', '.workspace/P7 (plan/P7-fixture)' );
    $d->set_header( 'Status',   '⚡ In Development' );
    $self->eq_or_die( $d->header('Status'), '⚡ In Development', 'the setter sets a value' );
    $self->eq_or_die( join( ',', $d->header() ), 'Created,Last Refined,Target Issue,Plan ID,Changelog,Commit Mode,Changelog Mode,Status,Base,Worktree,Commits', 'a new value takes its declared place' );
    return 1;
}

sub test_header_facts
{
    my ($self) = @_;
    my $blocked = $PLAN =~ s/🟣 Under Review/🟥 BLOCKED/r =~ s/(\* \*\*Base:\*\*) none/* **Blocked On:** #12 (was ⚡ In Development)\n* **Also Closes:** #3, #4\n$1 `abc123` (develop)/r;
    my $d = doc($blocked);
    $self->eq_or_die( $d->status_slug(),      'blocked',        'the status slug' );
    $self->eq_or_die( $d->effective_status(), 'in-development', 'a blocked plan: the status it was in' );
    $self->eq_or_die( $d->in_flight(),        1,                'so it is in flight' );
    $self->eq_or_die( join( ',', $d->also_closes() ), '#3,#4', 'the Also Closes list' );
    $self->eq_or_die( join( ',', $d->changelog_decl() ), 'Added,fixture', 'the declared changelog entry' );
    $self->eq_or_die( join( ',', map { $_ // 'undef' } $d->base() ), 'abc123,develop', 'the Base parts' );
    $self->eq_or_die( $d->base_branch(), 'develop', 'the parent branch' );
    $self->eq_or_die( $d->plan_id(),     'P-7',     'the plan id' );
    my $dev = doc( $PLAN =~ s/🟣 Under Review/⚡ In Development/r );
    $self->eq_or_die( $dev->in_flight(), 1, 'a plan in development is in flight' );
    my $frozen = doc( $PLAN =~ s/🟣 Under Review/🔷 Frozen/r );
    $self->eq_or_die( $frozen->effective_status(), 'frozen', 'a frozen plan: its own status' );
    $self->eq_or_die( $frozen->in_flight(),        0,        'not in flight' );
    $self->eq_or_die( scalar( $frozen->also_closes() ), 0, 'no Also Closes: none' );
    $self->eq_or_die( ( $frozen->base() )[0] // 'undef', 'undef', 'Base none: no hash' );
    my $empty = AAPP::Doc::Head->plan_doc('/nonexistent/P9-missing.md');
    $self->eq_or_die( $empty->header('Status') // 'undef', 'undef', 'a missing file: an empty document' );
    $self->eq_or_die( $empty->plan_id(), 'P-9', 'whose plan id comes from the file name' );
    return 1;
}

sub test_parse_plan_commits
{
    my ($self) = @_;
    my ( $title, $markers ) = ( "# 🗺️ Plan P-99: Test", "<!-- AAPP-PROTOCOL:START v0.9.0 -->\n<!-- AAPP-PROTOCOL:END -->\n" );
    my $commits = sub { return AAPP::Tests::plan_hand_edit( 'c.md', join( '', map {"$_\n"} $title, @_ ) . $markers ); };
    $commits->( AAPP::Tests::field_line( 'Status', '⚡ In Development' ), AAPP::Tests::field_line( 'Commits', '`bca7d9a`, `8c0c103`, `1a2b3c4`' ) );
    $self->eq_or_die( join( "\n", AAPP::Doc::Head->plan_doc('c.md')->commits() ), "bca7d9a\n8c0c103\n1a2b3c4", 'three commits' );
    $commits->( AAPP::Tests::field_line( 'Commits', 'none' ) );
    $self->eq_or_die( join( "\n", AAPP::Doc::Head->plan_doc('c.md')->commits() ), '', 'none' );
    $commits->( AAPP::Tests::field_line( 'Commits', 'bca7d9a, `8c0c103`, just prose' ) );
    $self->eq_or_die( join( "\n", AAPP::Doc::Head->plan_doc('c.md')->commits() ), '8c0c103', 'a backticked hash counts; an unbackticked one and prose give nothing' );
    return 1;
}

sub test_doc_header_lines_write_rule
{
    my ($self) = @_;
    my $d = doc($PLAN);
    $d->set_header( 'Target Issue', undef );
    $d->set_header( 'Base', undef );
    $d->set_header( 'Aborted',      '2026-11-03' );
    $d->set_header( 'Abort Reason', 'superseded' );
    my @lines = map { AAPP::Doc::bare($_) } $d->doc_header_lines();
    $self->eq_or_die(
        join( "\n", @lines ),
        join( "\n",
            '* **Created:** 2026-11-01', '* **Last Refined:** 2026-11-02', '* **Target Issue:**', '* **Plan ID:** P-7',
            '* **Changelog:** Added: fixture', '* **Commit Mode:** atomic', '* **Changelog Mode:** plan', '* **Status:** 🟣 Under Review',
            '* **Aborted:** 2026-11-03', '* **Abort Reason:** superseded', '* **Base:**', '* **Commits:** none',
            '<!-- AAPP-PROTOCOL:START v0.9.0 -->', '<!-- AAPP-PROTOCOL:END -->' ),
        'a mandatory item without a value written empty, optional ones only with a value, one line each, in declared order, then the protocol lines'
    );
    return 1;
}

sub test_save_writes_only
{
    my ($self) = @_;
    my %cases = ( 'P7-plan.md' => $PLAN, 'P40-group.md' => $GROUP, 'fix-221.md' => $MINI, 'amend-P7-R3.md' => $AMEND );
    foreach my $name ( sort keys %cases ) {
        my $path = "$self->{scratch}/$name";
        AAPP::Tests::write_text( $path, $cases{$name} );
        my ( $rc, $d ) = AAPP::Doc::Head->plan_read($path);
        $self->eq_or_die( $rc, RETURN_OK, "$name reads" );
        $self->eq_or_die( ( $d->save() )[0], RETURN_OK, "$name saves" );
        $self->eq_or_die( AAPP::Tests::read_text($path), $cases{$name}, "$name is byte-identical" );
    }
    return 1;
}

sub test_head_block_fields
{
    my ($self) = @_;
    my $d = doc($FULL);
    $self->eq_or_die( $d->header('Last Refined'), '2026-11-02',       'Last Refined on its own line' );
    $self->eq_or_die( $d->header('Status'),       '🟣 Under Review', 'a value as written' );
    $self->eq_or_die( $d->protocol_version(),     'v0.9.0',           'the protocol version' );
    $d->set_header( 'Last Refined', '2026-11-16' );
    $d->set_header( 'Worktree',     '.workspace/P7 (plan/P7-fixture)' );
    $d->set_header( 'Aborted',      '2026-11-16' );
    $d->set_header( 'Abort Reason', 'superseded' );
    $d->set_header( 'Base',         undef );
    my $head = join( '', ( split( /(?<=\n)/, $d->text() ) )[ 0 .. 14 ] );
    $self->eq_or_die( $head, <<'END', 'one line per item, new values in their declared place, a mandatory item taken away written empty' );
# 🗺️ Plan P-7: Fixture
* **Created:** 2026-11-01
* **Last Refined:** 2026-11-16
* **Target Issue:** none
* **Plan ID:** P-7
* **Changelog:** Added: fixture
* **Commit Mode:** atomic
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Aborted:** 2026-11-16
* **Abort Reason:** superseded
* **Base:**
* **Worktree:** .workspace/P7 (plan/P7-fixture)
* **Commits:** none
<!-- AAPP-PROTOCOL:START v0.9.0 -->
END
    $self->eq_or_die( doc( $d->text() )->header('Abort Reason'), 'superseded', 'a new value reads back' );
    $self->eq_or_die( $d->set_header( 'Landing', 'parent' ), 0, 'an item of another type is refused' );
    return 1;
}

sub test_type_from_the_title
{
    my ($self) = @_;
    my %titles = ( '# 🗺️ Plan P-1: x' => 'plan', '# 🧩 Group Plan P-2: y' => 'group', '# 🩹 Issue Fix #12' => 'miniplan', '# 🧩 Amendment R5 (P-111): z' => 'amendment', '# Notes' => 'none' );
    foreach my $t ( sort keys %titles ) {
        $self->eq_or_die( AAPP::Doc::Head::type_of_title("$t\n") // 'none', $titles{$t}, "type of '$t'" );
    }
    my $d = doc($AMEND);
    $self->eq_or_die( $d->header('Amendment'), 'R3 of P-7 (by P-8)', "an amendment's own item is in its doc header" );
    $self->eq_or_die( $d->text(), $AMEND, 'and stays there on save' );
    return 1;
}

sub test_header_values_round_trip
{
    my ($self) = @_;
    my @c = AAPP::Doc::Head::commits_parse('`8e6e9dc1`, `ab71`');
    $self->eq_or_die( join( ' ', map {"$_->{sha}:$_->{quoted}"} @c ), '8e6e9dc1:1 ab71:1', 'commits' );
    $self->eq_or_die( AAPP::Doc::Head::commits_render( map { $_->{sha} } @c ), '`8e6e9dc1`, `ab71`', 'commits render back unchanged' );
    $self->eq_or_die( AAPP::Doc::Head::commits_render(), 'none', 'no commit renders none' );
    my $b = AAPP::Doc::Head::base_parse('`8e6e9dc1` (feature/x)');
    $self->eq_or_die( "$b->{sha}|$b->{branch}", '8e6e9dc1|feature/x', 'base' );
    $self->eq_or_die( AAPP::Doc::Head::base_render( $b->{sha}, $b->{branch} ), '`8e6e9dc1` (feature/x)', 'base renders back unchanged' );
    my $value = '#12, #PROJ-7 (was ⚡ In Development); hotfix limit reached (#3)';
    my ( $ids, $was, $perm ) = AAPP::Doc::Head::blocked_on_parse($value);
    $self->eq_or_die( join( '|', "@{$ids}", $was, $perm ), '#12 #PROJ-7|⚡ In Development|hotfix limit reached (#3)', 'Blocked On' );
    $self->eq_or_die( AAPP::Doc::Head::blocked_on_render( $ids, $was, $perm ), $value, 'Blocked On renders back unchanged' );
    my $d = doc($PLAN);
    $d->set_header( 'Blocked On', $value );
    $self->eq_or_die( doc( $d->text() )->header('Blocked On'), $value, 'a doc-header line reads back its value' );
    return 1;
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
    $self->eq_or_die( AAPP::Doc::Plan::default_heading('Change Log'), '## 📦 6. Change Log & Refinement History', 'a default heading by name' );
    $self->true_or_die( !defined AAPP::Doc::Plan::default_heading('Test Rewrite Reference'), 'none for a plan\'s own section' );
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

sub test_custom_block
{
    my ($self) = @_;
    my $text = $FULL =~ s/(\* \*\*Status:\*\* [^\n]*\n)/$1* **Owner:** platform team\n/r;
    my $doc  = doc($text);
    $doc->add_section('Review Fixes');
    $self->eq_or_die( $doc->header('Owner'), undef, 'the unknown line is no doc-header value' );
    $self->match_or_die( $doc->text(), qr/## 🧩 8\. Review Fixes\n\n<!-- AAPP-CUSTOM -->\n## Custom project additions\n\* \*\*Owner:\*\* platform team\n\z/, 'moved unchanged under the added marker and heading, after the kit section' );
    return 1;
}

# The invariants template of the protocol tests: its own version, two inner lines.
our $INVARIANTS = "<!-- AAPP-PROTOCOL:START v1.2.3 -->\n> ### Invariants\n> 1. One rule.\n<!-- AAPP-PROTOCOL:END -->\n";

# Usage     : my $text = filled($text)
# Purpose   : A fixture text after protocol_fill with $INVARIANTS (dies on a fault).
# Returns   : The text.
sub filled
{
    my ($text) = @_;
    my $d      = doc($text);
    my @faults = $d->protocol_fill($INVARIANTS);
    die "fill refused: @faults\n" if @faults;
    return $d->text();
}

# Usage     : my $block = block_of($text)
# Purpose   : The lines from the protocol start marker to its end marker, both included.
# Returns   : The block's text.
sub block_of { my ($text) = @_; return $text =~ /(<!-- AAPP-PROTOCOL:START.*?<!-- AAPP-PROTOCOL:END -->\n)/s ? $1 : ''; }

sub test_protocol_fill_replaces_exactly
{
    my ($self) = @_;
    my $after = filled($FULL);
    $self->eq_or_die( block_of($after), "<!-- AAPP-PROTOCOL:START v0.9.0 -->\n<!-- AAPP-INVARIANTS v1.2.3 -->\n> ### Invariants\n> 1. One rule.\n<!-- AAPP-PROTOCOL:END -->\n",
        'the lines between the template\'s markers replace the plan\'s, the plan\'s markers kept' );
    $self->eq_or_die( scalar( () = $after =~ /AAPP-PROTOCOL:START/g ), 1, 'one start marker after the fill' );
    $self->eq_or_die( scalar( () = $after =~ /AAPP-PROTOCOL:END/g ),   1, 'one end marker after the fill' );
    $self->true_or_die( index( $after, '> invariants' ) < 0, 'the old block content is gone' );
    my $outside = sub { my ($t) = @_; $t =~ s/<!-- AAPP-PROTOCOL:START.*?<!-- AAPP-PROTOCOL:END -->\n//s; return $t };
    $self->eq_or_die( $outside->($after), $outside->($FULL), 'nothing outside the block changes' );
    return 1;
}

sub test_protocol_fill_writes_version_line
{
    my ($self) = @_;
    my @lines = split( /\n/, block_of( filled($FULL) ) );
    $self->eq_or_die( $lines[1], '<!-- AAPP-INVARIANTS v1.2.3 -->', 'the first injected line names the template marker\'s version' );
    $self->eq_or_die( $lines[0], '<!-- AAPP-PROTOCOL:START v0.9.0 -->', 'the plan\'s own marker keeps its version' );
    return 1;
}

sub test_protocol_fill_is_idempotent
{
    my ($self) = @_;
    my $once = filled($FULL);
    $self->eq_or_die( filled($once), $once, 'a second fill gives a byte-identical plan' );
    return 1;
}

sub test_protocol_refuses_missing_duplicate_or_misordered_markers
{
    my ($self) = @_;
    my $start = "<!-- AAPP-PROTOCOL:START v0.9.0 -->\n";
    my $end   = "<!-- AAPP-PROTOCOL:END -->\n";
    my %case  = (
        'no protocol start marker'                    => $FULL =~ s/\Q$start\E//r,
        'no protocol end marker'                      => $FULL =~ s/\Q$end\E//r,
        '2 protocol start markers'                    => $FULL =~ s/\Q$end\E/$end$start> again\n$end/r,
        '2 protocol end markers'                      => $FULL =~ s/\Q$end\E/$end$end/r,
        'protocol end marker before its start marker' => $FULL =~ s/\Q$start\E> invariants\n\Q$end\E/$end> invariants\n$start/r,
    );
    foreach my $fault ( sort keys %case ) {
        my $d      = doc( $case{$fault} );
        my $before = $d->text();
        my @fill   = $d->protocol_fill($INVARIANTS);
        my @empty  = doc( $case{$fault} )->protocol_empty();
        $self->true_or_die( ( grep { index( $_, $fault ) >= 0 } @fill ),  "fill names: $fault",  "@fill" );
        $self->true_or_die( ( grep { index( $_, $fault ) >= 0 } @empty ), "empty names: $fault", "@empty" );
        $self->eq_or_die( $d->text(), $before, "the plan is unchanged: $fault" );
    }
    my @tpl = doc($FULL)->protocol_fill("> no markers\n");
    $self->true_or_die( ( grep { index( $_, 'the template has no protocol start marker' ) >= 0 } @tpl ), 'a template without markers is refused', "@tpl" );
    return 1;
}

sub test_protocol_empty_keeps_markers
{
    my ($self) = @_;
    my $d = doc( filled($FULL) );
    my @faults = $d->protocol_empty();
    $self->eq_or_die( "@faults", '', 'emptied without a fault' );
    $self->eq_or_die( block_of( $d->text() ), "<!-- AAPP-PROTOCOL:START v0.9.0 -->\n<!-- AAPP-PROTOCOL:END -->\n", 'the two markers stay with nothing between' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
