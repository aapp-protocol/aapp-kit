package AAPP::T::Core::DocPlan;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Doc::Plan ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/doc_plan.md. Run alone: prove -l t/core/doc_plan.t
# Literal expectations on purpose: this file pins the plan format.

our $PLAN = <<'END';
# 🗺️ Plan P-7: Fixture
* **Created:** 2026-11-01 | **Last Refined:** 2026-11-02
* **Target Issue / Milestone:** none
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

# Usage     : my $doc = plan_doc($text)
# Purpose   : A plan document from fixture text (no file is written until save).
# Returns   : The document.
sub plan_doc
{
    my ($text) = @_;
    return AAPP::Doc::Plan->from_text( $text, '/nonexistent/P7-fixture.md' );
}

# Usage     : my $text = problems($text)
# Purpose   : The block order check's problems for a fixture text, joined by ' | '.
# Returns   : The text ('' for a standard plan).
sub problems
{
    my ($text) = @_;
    return join( ' | ', plan_doc($text)->order_check() );
}

sub test_headings_by_name
{
    my ($self) = @_;
    my $text = $PLAN =~ s/## 📊 Test Rewrite Reference/## 📊 7. Test Rewrite Reference/r;
    my $doc  = plan_doc($text);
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
    my $doc = plan_doc($PLAN);
    my $a   = $doc->sub_block( 'Technical Blueprint',  'Phase 1' );
    my $b   = $doc->sub_block( 'Implementation Steps', 'Phase 1' );
    $self->eq_or_die( $a->[1], "```\n",          "the blueprint's Phase 1" );
    $self->eq_or_die( $b->[1], "- [ ] Task 1.1\n", "the steps' Phase 1" );
    my $t = $doc->sub_block( 'Blast Radius', 'Target Files' );
    $self->eq_or_die( scalar( grep { defined AAPP::Doc::Plan::target_parse($_) } @{$t} ), 2, 'Target Files by the start of its name' );
    $self->eq_or_die( $doc->text(), $PLAN, 'cutting sub-blocks changes no text' );
    return 1;
}

sub test_missing_section_placed_by_headers
{
    my ($self) = @_;
    my $doc = plan_doc( $PLAN . "<!-- AAPP-CUSTOM -->\n## Custom project additions\n* **Owner:** team\n" );
    $doc->add_section('Open Questions');
    $doc->add_section('Implementation Review');
    $self->eq_or_die( join( ' / ', $doc->sections() ), 'Context & Architectural Goal / Technical Blueprint / Implementation Steps / Blast Radius / Test Rewrite Reference / Open Questions / Change Log / Implementation Review', 'placed by @HEADERS' );
    my $fresh = plan_doc( $doc->text() );
    $self->eq_or_die( join( ',', map {"$_=$doc->{headers}{$_}"} sort keys %{ $doc->{headers} } ), join( ',', map {"$_=$fresh->{headers}{$_}"} sort keys %{ $fresh->{headers} } ), 'the index equals a fresh read' );
    $self->match_or_die( $doc->text(), qr/## 🔍 7\. Implementation Review\n\n<!-- AAPP-CUSTOM -->\n/, 'before the custom block' );
    return 1;
}

sub test_sections_added_and_removed_keep_sub_blocks
{
    my ($self) = @_;
    my $doc = plan_doc( $PLAN . "<!-- AAPP-CUSTOM -->\n## Custom project additions\n* **Owner:** team\n" );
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
    my $fresh = plan_doc( $doc->text() );
    $self->eq_or_die( join( ' / ', $fresh->sections() ), 'Context & Architectural Goal / Implementation Steps / Blast Radius / Test Rewrite Reference / Open Questions / Amendments Ledger / Change Log', 'the sections in order' );
    $self->eq_or_die( join( ',', map {"$_=$doc->{headers}{$_}"} sort keys %{ $doc->{headers} } ), join( ',', map {"$_=$fresh->{headers}{$_}"} sort keys %{ $fresh->{headers} } ), 'the index equals a fresh read' );
    $self->eq_or_die( $doc->{custom}, $fresh->{custom}, 'the custom block where a fresh read finds it' );
    $self->eq_or_die( scalar( grep { defined AAPP::Doc::Plan::target_parse($_) } @{ $fresh->sub_block( 'Blast Radius', 'Target Files' ) } ), 3, 'the entry in its sub-block' );
    return 1;
}

sub test_head_block_fields
{
    my ($self) = @_;
    my $doc = plan_doc($PLAN);
    $self->eq_or_die( join( ',', $doc->field_names() ), 'Created,Last Refined,Target Issue / Milestone,Plan ID,Changelog,Commit Mode,Changelog Mode,Status,Base,Commits', 'fields in order' );
    $self->eq_or_die( $doc->field('Last Refined'), '2026-11-02',       'the second field of a shared line' );
    $self->eq_or_die( $doc->field('Status'),       '🟣 Under Review', 'a value as written' );
    $self->eq_or_die( $doc->protocol_version(),    'v0.9.0',           'the protocol version' );
    $doc->set_field( 'Last Refined', '2026-11-16' );
    $doc->set_field( 'Worktree', '.workspace/P7 (plan/P7-fixture)' );
    $doc->set_field( 'Aborted',  '2026-11-16' );
    $doc->set_field( 'Reason',   'superseded' );
    $doc->set_field( 'Base',     '' );
    my $head = join( '', ( split( /(?<=\n)/, $doc->text() ) )[ 0 .. 10 ] );
    $self->eq_or_die( $head, <<'END', 'shared lines joined, new fields in their place, a removed field gone' );
# 🗺️ Plan P-7: Fixture
* **Created:** 2026-11-01 | **Last Refined:** 2026-11-16
* **Target Issue / Milestone:** none
* **Plan ID:** P-7
* **Changelog:** Added: fixture
* **Commit Mode:** atomic
* **Changelog Mode:** plan
* **Status:** 🟣 Under Review
* **Aborted:** 2026-11-16 | **Reason:** superseded
* **Worktree:** .workspace/P7 (plan/P7-fixture)
* **Commits:** none
END
    my $back = plan_doc( $doc->text() );
    $self->eq_or_die( $back->field('Reason'), 'superseded', 'a joined field reads back' );
    return 1;
}

sub test_kind_from_the_title
{
    my ($self) = @_;
    my %titles = ( '# 🗺️ Plan P-1: x' => 'plan', '# 🧩 Group Plan P-2: y' => 'group', '# 🩹 Issue Fix #12' => 'fix', '# 🧩 Amendment P111-R5: z' => 'amendment', '# Notes' => 'none' );
    foreach my $t ( sort keys %titles ) {
        $self->eq_or_die( AAPP::Doc::Plan::kind_of_title("$t\n") // 'none', $titles{$t}, "kind of '$t'" );
    }
    my $mini = "# 🧩 Amendment P111-R5: z\n* **Plan ID:** P111-R5\n* **Amendment:** R5 of P-111\n* **Status:** ⚡ In Development\n* **Commits:** none\n\nnote\n";
    my $doc  = plan_doc($mini);
    $doc->_move_custom_fields();
    $self->eq_or_die( $doc->text(), $mini, "a mini plan's own field stays in its head block" );
    return 1;
}

sub test_custom_block
{
    my ($self) = @_;
    my $text = $PLAN =~ s/(\* \*\*Status:\*\* [^\n]*\n)/$1* **Owner:** platform team\n/r;
    my $doc  = plan_doc($text);
    $doc->_move_custom_fields();
    $doc->add_section('Review Fixes');
    $self->eq_or_die( $doc->field('Owner'), undef, 'the custom field left the head block' );
    $self->match_or_die( $doc->text(), qr/## 🧩 8\. Review Fixes\n\n<!-- AAPP-CUSTOM -->\n## Custom project additions\n\n\* \*\*Owner:\*\* platform team\n\z/, 'moved unchanged under the added marker and heading, after the kit section' );
    return 1;
}

sub test_order_check_rules
{
    my ($self) = @_;
    $self->eq_or_die( problems($PLAN), '', 'a standard plan passes' );
    my @cases = (
        [ sub { "intro\n" . $_[0] },                                                 qr/does not open with its level-1 heading/ ],
        [ sub { $_[0] =~ s/(\* \*\*Base:\*\* none\n)/$1\n/r },                        qr/a stray line before the protocol block's start marker/ ],
        [ sub { $_[0] =~ s/(\* \*\*Base:\*\* none\n)/$1* stray\n/r },                 qr/a stray line among the header fields/ ],
        [ sub { $_[0] =~ s/(\* \*\*Plan ID:\*\* P-7\n)(\* \*\*Changelog:[^\n]*\n)/$2$1/r }, qr/the field 'Changelog' is out of order|the field 'Plan ID' is out of order/ ],
        [ sub { $_[0] =~ s/\* \*\*Base:\*\* none\n//r },                              qr/the field 'Base' is missing/ ],
        [ sub { $_[0] =~ s/\* \*\*Stauts:/\* **Status:/r =~ s/\* \*\*Status:/* **Stauts:/r }, qr/the field 'Status' is missing/ ],
        [ sub { $_[0] =~ s/## 1\. Context/## 1. Context/r =~ s/(## 2\. Technical Blueprint)/## 1. Context & Architectural Goal\n$1/r }, qr/appears twice/ ],
        [ sub { $_[0] =~ s/## 💥 4\./## 💥 5./r },                                    qr/carries the number 5, not 4/ ],
        [ sub { $_[0] =~ s/## 📊 Test Rewrite/## 📊 7. Test Rewrite/r },             qr/the section 'Test Rewrite Reference' carries the number 7 of 'Implementation Review'|'7\. Test Rewrite Reference' carries the number 7/ ],
        [ sub { $_[0] =~ s/(## 2\. Technical Blueprint.*?)(## 🔨 3\.[^\n]*\n### Phase 1\n- \[ \] Task 1\.1\n\n)/$2$1/sr }, qr/out of order/ ],
        [ sub { $_[0] =~ s/- \[ \] `lib\/AAPP\/State\.pm`/- [ ] lib\/AAPP\/State.pm/r }, qr/a Target Files entry without a backticked path/ ],
    );
    foreach my $k ( 0 .. $#cases ) {
        $self->match_or_die( problems( $cases[$k][0]->($PLAN) ), $cases[$k][1], "rule $k refuses its fixture" );
    }
    my $group = $PLAN =~ s/^# 🗺️ Plan P-7/# 🧩 Group Plan P-7/r =~ s/## 💥 4\./## 1./r;
    $self->eq_or_die( problems($group), '', 'a group plan is not checked' );
    $self->eq_or_die( problems("# 🩹 Issue Fix #3\n* **Plan ID:** #3\n\nnote\n"), '', 'a mini plan is not checked' );
    return 1;
}

sub test_line_kinds_round_trip
{
    my ($self) = @_;
    my @lines = (
        [ 'field',     '* **Status:** 🟣 Under Review' ],
        [ 'target',    '- [ ] `NEW FILE` -> `lib/AAPP/Doc.pm` -> The parent: blocks.' ],
        [ 'target',    '- [x] `lib/AAPP/State.pm`' ],
        [ 'finding',   '- **F3** 2026-11-16 · Claude · `lib/x.pm` · text quoting · `x` · here — declined: not now — later' ],
        [ 'finding',   '- **F4** 2026-11-16 · Claude · plain text — open' ],
        [ 'fix',       '- [x] F3: rewrite the parser' ],
        [ 'request',   '- **R73** 2026-11-01 · P-125 · `t/x.t` · why it is needed · for P-111 · land now — approved (user)' ],
        [ 'request',   '- **R74** 2026-11-01 · P-125 · § Shared Decisions · why — pending' ],
        [ 'decision',  '- **D4** 2026-11-01 · § Shared Decisions · R70 · the reason' ],
        [ 'deviation', '- **DEV-2** 2026-11-16 · `lib/x.pm` · why it departs' ],
    );
    foreach my $l (@lines) {
        my ( $kind, $line ) = @{$l};
        no strict 'refs';
        my @parsed = &{"AAPP::Doc::Plan::${kind}_parse"}($line);
        my $back   = $kind eq 'field' ? AAPP::Doc::Plan::field_render(@parsed) : &{"AAPP::Doc::Plan::${kind}_render"}( $parsed[0] );
        $self->eq_or_die( $back, $line, "$kind renders back unchanged" );
    }
    my $f = AAPP::Doc::Plan::finding_parse( $lines[3][1] );
    $self->eq_or_die( "$f->{n}|$f->{state}|$f->{path}", '3|declined: not now — later|lib/x.pm', 'a decline reason may hold " — "' );
    my $r = AAPP::Doc::Plan::request_parse( $lines[6][1] );
    $self->eq_or_die( "$r->{owner}|$r->{land_now}|$r->{summary}", 'P-111|1|why it is needed', 'a request with owner and land now' );
    my @c = AAPP::Doc::Plan::commits_parse('`8e6e9dc1`, `ab71`');
    $self->eq_or_die( join( ' ', map {"$_->{sha}:$_->{quoted}"} @c ), '8e6e9dc1:1 ab71:1', 'commits' );
    $self->eq_or_die( AAPP::Doc::Plan::commits_render( map { $_->{sha} } @c ), '`8e6e9dc1`, `ab71`', 'commits render back unchanged' );
    $self->eq_or_die( AAPP::Doc::Plan::commits_render(), 'none', 'no commit renders none' );
    my $b = AAPP::Doc::Plan::base_parse('`8e6e9dc1` (feature/x)');
    $self->eq_or_die( "$b->{sha}|$b->{branch}", '8e6e9dc1|feature/x', 'base' );
    $self->eq_or_die( AAPP::Doc::Plan::base_render( $b->{sha}, $b->{branch} ), '`8e6e9dc1` (feature/x)', 'base renders back unchanged' );
    return 1;
}

sub test_standard_plan_round_trip
{
    my ($self) = @_;
    my $file = "$self->{scratch}/P7-fixture.md";
    AAPP::Tests::write_text( $file, $PLAN );
    my $doc = AAPP::Doc::Plan->plan_read($file);
    $self->eq_or_die( $doc->save(), RETURN_OK, 'save' );
    $self->eq_or_die( AAPP::Tests::read_text($file), $PLAN, 'byte-identical' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
