package AAPP::T::Core::DocPlan;

use strict;
use warnings;
use utf8;
use 5.026;

use POSIX ();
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
    $self->eq_or_die( $a->[1]{lines}[0], "```\n", "the blueprint's Phase 1, its fence one item" );
    $self->eq_or_die( $b->[1], "- [ ] Task 1.1\n", "the steps' Phase 1" );
    my $t = $doc->sub_block( 'Blast Radius', 'Target Files' );
    $self->eq_or_die( scalar( grep { defined AAPP::Doc::Plan::target_parse($_) } @{$t} ), 2, 'Target Files by the start of its name' );
    $self->eq_or_die( $doc->text(), $PLAN, 'cutting sub-blocks changes no text' );
    return 1;
}

sub test_sub_blocks_keep_fence_items
{
    my ($self) = @_;
    my $fence = "```text\n### 🛑 Out of Bounds (Do Not Touch)\n- [ ] `lib/x.pm` -> inside a fence.\n```\n";
    my $text  = $PLAN =~ s/(- \[ \] `lib\/AAPP\/State\.pm` -> Accessors\.\n)/$1$fence/r;
    my $doc   = plan_doc($text);
    my ( $list, $index ) = $doc->sub_blocks('Blast Radius');
    $self->eq_or_die( join( ' ', map {"$_=$index->{$_}"} sort keys %{$index} ), 'Out of Bounds (Do Not Touch)=2 Target Files (Modifications & Additions)=1', 'the heading in the fence opens no sub-block' );
    my $t = $doc->sub_block( 'Blast Radius', 'Target Files' );
    $self->eq_or_die( scalar( grep { ref($_) eq 'HASH' && $_->{kind} eq 'fence' } @{$t} ), 1, 'the fence item stays inside its sub-block' );
    $self->eq_or_die( scalar( grep { !ref($_) && defined AAPP::Doc::Plan::target_parse($_) } @{$t} ), 2, 'its entries are the two outside the fence' );
    $self->eq_or_die( $doc->text(), $text, 'cutting sub-blocks changes no text' );
    return 1;
}

sub test_open_questions_skip_fences
{
    my ($self) = @_;
    my $open = "## ❓ 5. Open Questions (Optional / Gate)\n* [ ] **Question 1:** open.\n```markdown\n* [ ] **Question 2:** an example.\n```\n* [x] **Question 3:** settled.\n\n";
    my $doc  = plan_doc( $PLAN =~ s/(## 📊 Test Rewrite Reference)/$open$1/r );
    $self->eq_or_die( join( ' | ', $doc->open_questions() ), '* [ ] **Question 1:** open.', 'only the unchecked question outside the fence' );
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

# The invariants template of the protocol tests: its own version, two inner lines.
our $INVARIANTS = "<!-- AAPP-PROTOCOL:START v1.2.3 -->\n> ### Invariants\n> 1. One rule.\n<!-- AAPP-PROTOCOL:END -->\n";

# Usage     : my $text = filled($text)
# Purpose   : A fixture text after protocol_fill with $INVARIANTS (dies on a fault).
# Returns   : The text.
sub filled
{
    my ($text) = @_;
    my $doc    = plan_doc($text);
    my @faults = $doc->protocol_fill($INVARIANTS);
    die "fill refused: @faults\n" if @faults;
    return $doc->text();
}

# Usage     : my $block = block_of($text)
# Purpose   : The lines from the protocol start marker to its end marker, both included.
# Returns   : The block's text.
sub block_of { my ($text) = @_; return $text =~ /(<!-- AAPP-PROTOCOL:START.*?<!-- AAPP-PROTOCOL:END -->\n)/s ? $1 : ''; }

sub test_protocol_fill_replaces_exactly
{
    my ($self) = @_;
    my $after = filled($PLAN);
    $self->eq_or_die( block_of($after), "<!-- AAPP-PROTOCOL:START v0.9.0 -->\n<!-- AAPP-INVARIANTS v1.2.3 -->\n> ### Invariants\n> 1. One rule.\n<!-- AAPP-PROTOCOL:END -->\n",
        'the lines between the template\'s markers replace the plan\'s, the plan\'s markers kept' );
    $self->eq_or_die( scalar( () = $after =~ /AAPP-PROTOCOL:START/g ), 1, 'one start marker after the fill' );
    $self->eq_or_die( scalar( () = $after =~ /AAPP-PROTOCOL:END/g ),   1, 'one end marker after the fill' );
    $self->true_or_die( index( $after, '> invariants' ) < 0, 'the old block content is gone' );
    my $outside = sub { my ($t) = @_; $t =~ s/<!-- AAPP-PROTOCOL:START.*?<!-- AAPP-PROTOCOL:END -->\n//s; return $t };
    $self->eq_or_die( $outside->($after), $outside->($PLAN), 'nothing outside the block changes' );
    return 1;
}

sub test_protocol_fill_writes_version_line
{
    my ($self) = @_;
    my @lines = split( /\n/, block_of( filled($PLAN) ) );
    $self->eq_or_die( $lines[1], '<!-- AAPP-INVARIANTS v1.2.3 -->', 'the first injected line names the template marker\'s version' );
    $self->eq_or_die( $lines[0], '<!-- AAPP-PROTOCOL:START v0.9.0 -->', 'the plan\'s own marker keeps its version' );
    return 1;
}

sub test_protocol_fill_is_idempotent
{
    my ($self) = @_;
    my $once = filled($PLAN);
    $self->eq_or_die( filled($once), $once, 'a second fill gives a byte-identical plan' );
    return 1;
}

sub test_protocol_refuses_missing_duplicate_or_misordered_markers
{
    my ($self) = @_;
    my $start = "<!-- AAPP-PROTOCOL:START v0.9.0 -->\n";
    my $end   = "<!-- AAPP-PROTOCOL:END -->\n";
    my %case  = (
        'no protocol start marker'                      => $PLAN =~ s/\Q$start\E//r,
        'no protocol end marker'                        => $PLAN =~ s/\Q$end\E//r,
        '2 protocol start markers'                      => $PLAN =~ s/\Q$end\E/$end$start> again\n$end/r,
        '2 protocol end markers'                        => $PLAN =~ s/\Q$end\E/$end$end/r,
        'protocol end marker before its start marker'   => $PLAN =~ s/\Q$start\E> invariants\n\Q$end\E/$end> invariants\n$start/r,
    );
    foreach my $fault ( sort keys %case ) {
        my $doc    = plan_doc( $case{$fault} );
        my $before = $doc->text();
        my @fill   = $doc->protocol_fill($INVARIANTS);
        my @empty  = plan_doc( $case{$fault} )->protocol_empty();
        $self->true_or_die( ( grep { index( $_, $fault ) >= 0 } @fill ),  "fill names: $fault",  "@fill" );
        $self->true_or_die( ( grep { index( $_, $fault ) >= 0 } @empty ), "empty names: $fault", "@empty" );
        $self->eq_or_die( $doc->text(), $before, "the plan is unchanged: $fault" );
    }
    my @tpl = plan_doc($PLAN)->protocol_fill("> no markers\n");
    $self->true_or_die( ( grep { index( $_, 'the template has no protocol start marker' ) >= 0 } @tpl ), 'a template without markers is refused', "@tpl" );
    return 1;
}

sub test_protocol_empty_keeps_markers
{
    my ($self) = @_;
    my $doc = plan_doc( filled($PLAN) );
    my @faults = $doc->protocol_empty();
    $self->eq_or_die( "@faults", '', 'emptied without a fault' );
    $self->eq_or_die( block_of( $doc->text() ), "<!-- AAPP-PROTOCOL:START v0.9.0 -->\n<!-- AAPP-PROTOCOL:END -->\n", 'the two markers stay with nothing between' );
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
        [ 'request',   '- **R73** 2026-11-01 · P-125 · `t/x.t` · why it is needed · land now — approved (user)' ],
        [ 'request',   '- **R74** 2026-11-01 · P-125 · § Shared Decisions · why — pending' ],
        [ 'decision',  '- **D4** 2026-11-01 · § Shared Decisions · R70 · the reason' ],
        [ 'deviation', '- **DEV-2** 2026-11-16 · `lib/x.pm` · why it departs' ],
        [ 'correction', '- **C1** 2026-11-23 · P-210 · files 2 · `lib/AAPP/Paths.pm`, `t/core/paths.t` · the reason — requested' ],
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
    $self->eq_or_die( "$r->{requester}|$r->{land_now}|$r->{summary}", 'P-125|1|why it is needed', 'a request with its requester and land now' );
    $self->true_or_die( !defined AAPP::Doc::Plan::request_parse( $lines[10][1] ), 'a correction line is no request' );
    $self->true_or_die( !defined AAPP::Doc::Plan::correction_parse( $lines[6][1] ), 'a request line is no correction' );
    my @c = AAPP::Doc::Plan::commits_parse('`8e6e9dc1`, `ab71`');
    $self->eq_or_die( join( ' ', map {"$_->{sha}:$_->{quoted}"} @c ), '8e6e9dc1:1 ab71:1', 'commits' );
    $self->eq_or_die( AAPP::Doc::Plan::commits_render( map { $_->{sha} } @c ), '`8e6e9dc1`, `ab71`', 'commits render back unchanged' );
    $self->eq_or_die( AAPP::Doc::Plan::commits_render(), 'none', 'no commit renders none' );
    my $b = AAPP::Doc::Plan::base_parse('`8e6e9dc1` (feature/x)');
    $self->eq_or_die( "$b->{sha}|$b->{branch}", '8e6e9dc1|feature/x', 'base' );
    $self->eq_or_die( AAPP::Doc::Plan::base_render( $b->{sha}, $b->{branch} ), '`8e6e9dc1` (feature/x)', 'base renders back unchanged' );
    return 1;
}

sub test_correction_line_round_trip
{
    my ($self) = @_;
    my $line = '- **C1** 2026-11-23 · P-210 · files 3 · `lib/AAPP/Paths.pm`, `t/core/paths.t`, `ARCHITECTURE.md` · Paths.pm owns the kit dir — requested';
    my $c    = AAPP::Doc::Plan::correction_parse($line);
    $self->true_or_die( defined $c, 'a correction line parses', $line );
    $self->eq_or_die( join( '|', $c->{n}, $c->{date}, $c->{requester}, join( ',', @{ $c->{files} } ), $c->{reason}, $c->{state} ),
        '1|2026-11-23|P-210|lib/AAPP/Paths.pm,t/core/paths.t,ARCHITECTURE.md|Paths.pm owns the kit dir|requested', 'its fields' );
    $self->eq_or_die( AAPP::Doc::Plan::correction_render($c), $line, 'it renders back byte-identical' );
    my $adhoc = '- **C12** 2026-11-24 · — · files 1 · `README.md` · a path — approved';
    my $a     = AAPP::Doc::Plan::correction_parse($adhoc);
    $self->eq_or_die( "$a->{n}|$a->{requester}|" . scalar( @{ $a->{files} } ), '12|—|1', 'an ad hoc correction with one file' );
    $self->eq_or_die( AAPP::Doc::Plan::correction_render($a), $adhoc, 'and back' );
    return 1;
}

sub test_correction_count_mismatch_fails
{
    my ($self) = @_;
    my %lines = (
        'two paths for files 3'  => '- **C1** 2026-11-23 · P-210 · files 3 · `a.pm`, `b.pm` · reason — requested',
        'four paths for files 3' => '- **C1** 2026-11-23 · P-210 · files 3 · `a.pm`, `b.pm`, `c.pm`, `d.pm` · reason — requested',
        'files 0'                => '- **C1** 2026-11-23 · P-210 · files 0 · reason — requested',
        'no files part'          => '- **C1** 2026-11-23 · P-210 · `a.pm` · reason — requested',
        'no state'               => '- **C1** 2026-11-23 · P-210 · files 1 · `a.pm` · reason',
        'no reason'              => '- **C1** 2026-11-23 · P-210 · files 1 · `a.pm` — requested',
    );
    foreach my $name ( sort keys %lines ) {
        $self->true_or_die( !defined AAPP::Doc::Plan::correction_parse( $lines{$name} ), "$name does not parse", $lines{$name} );
    }
    return 1;
}

sub test_correction_states
{
    my ($self) = @_;
    foreach my $state ( 'requested', 'approved', 'committed', 'landed `5f3e9b1`', 'refused · not a correction', 'withdrawn · done another way' ) {
        my $line = "- **C2** 2026-11-23 · — · files 1 · `a.pm` · reason — $state";
        my $c    = AAPP::Doc::Plan::correction_parse($line);
        $self->eq_or_die( defined $c ? $c->{state} : '<undef>', $state, "state '$state' parses" );
        $self->eq_or_die( AAPP::Doc::Plan::correction_render($c), $line, "state '$state' renders back" );
    }
    return 1;
}

sub test_correction_backticks_in_reason
{
    my ($self) = @_;
    my $line = '- **C3** 2026-11-23 · P-210 · files 2 · `a.pm`, `b.pm` · move `kit_dir` to `Paths` — requested';
    my $c    = AAPP::Doc::Plan::correction_parse($line);
    $self->eq_or_die( join( ',', @{ $c->{files} } ) . "|$c->{reason}", 'a.pm,b.pm|move `kit_dir` to `Paths`', 'the reason keeps its backticks, the paths stay two' );
    $self->eq_or_die( AAPP::Doc::Plan::correction_render($c), $line, 'and renders back' );
    return 1;
}

sub test_ledger_number_forms
{
    my ($self) = @_;
    my $forms = sub {
        my ( $series, @given ) = @_;
        my $printed = '';
        my @answers;
        {
            local *STDOUT;
            local *STDERR;
            open( STDOUT, '>', \$printed ) or die "cannot catch stdout: $!\n";
            open( STDERR, '>>', \$printed ) or die "cannot catch stderr: $!\n";
            @answers = map { join( ',', AAPP::Doc::Plan::ledger_number( $_, $series ) ) } @given;
        }
        $self->eq_or_die( $printed, '', "ledger_number prints nothing for series $series" );
        return join( ' | ', @answers );
    };
    $self->eq_or_die( $forms->( 'R', qw(73 R73 r73 73..75 R3..r5 all) ), '73 | 73 | 73 | 73,74,75 | 3,4,5 | all', 'the forms of series R' );
    $self->eq_or_die( $forms->( 'C', qw(1 C1 c1) ), '1 | 1 | 1', 'the forms of series C' );
    $self->eq_or_die( $forms->( 'R', '0', '5..3', 'x1', 'C1', 'R-1', '', ' 7' ), ' |  |  |  |  |  | ', 'anything else names no request' );
    $self->eq_or_die( $forms->( 'C', '1..2', 'all', 'R1' ), ' |  | ', 'series C takes no range, no all, no R' );
    $self->eq_or_die( $forms->( 'X', '1' ), '', 'an unknown series names nothing' );
    return 1;
}

sub test_request_line_has_no_owner_part
{
    my ($self) = @_;
    my $line = '- **R5** 2026-11-01 · P-125 · `t/x.t` · keep it · for P-111 — pending';
    my $r    = AAPP::Doc::Plan::request_parse($line);
    $self->eq_or_die( $r->{summary}, 'keep it · for P-111', "'· for P-111' is part of the summary" );
    $self->true_or_die( !exists $r->{owner}, 'the request has no owner key' );
    $self->eq_or_die( AAPP::Doc::Plan::request_render($r), $line, 'it renders back as read' );
    $self->eq_or_die( AAPP::Doc::Plan::request_render( { %{$r}, summary => 'keep it', owner => 'P-111' } ), '- **R5** 2026-11-01 · P-125 · `t/x.t` · keep it — pending', 'an owner given is never written' );
    return 1;
}

sub test_standard_plan_round_trip
{
    my ($self) = @_;
    my $file = "$self->{scratch}/P7-fixture.md";
    AAPP::Tests::write_text( $file, $PLAN );
    my ( undef, $doc ) = AAPP::Doc::Plan->plan_read($file);
    $self->eq_or_die( ( $doc->save() )[0], RETURN_OK, 'save' );
    $self->eq_or_die( AAPP::Tests::read_text($file), $PLAN, 'byte-identical' );
    return 1;
}

# ------------------------------------------------------------------------------
# The lease (P-180): plan files written under a lock from the first write to the commit. Each test runs
# in a project of its own; a "command" is a Perl process on the sandbox kit's AAPP::Plan.
# ------------------------------------------------------------------------------

our $LEASE_FILE = '.plans/current/P7-fixture.md';

# Usage     : project($self)
# Purpose   : An initialised project (hooks off) with the fixture plan committed in .plans.
# Returns   : 1
sub project
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    $self->hookless('.plans');
    AAPP::Tests::plan_hand_edit( $LEASE_FILE, $PLAN );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', 'current/P7-fixture.md' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'test: fixture plan' );
    return 1;
}

# Usage     : my $code = command($perl)
# Purpose   : The argument list that runs Perl code as a command of the sandbox kit, in the test's project.
# Returns   : The list.
sub command
{
    my ( $self, $perl ) = @_;
    return $self->kit_command($perl);
}

# Usage     : my $r = run_command($self, $perl)
# Purpose   : Runs Perl code as a command and waits for it.
# Returns   : { exit, out, err, all }.
sub run_command
{
    my ( $self, $perl ) = @_;
    my $r = $self->run_cmd( command( $self, $perl ) );
    $r->{all} = $r->{out} . $r->{err};
    return $r;
}

# Usage     : my $pid = start_command($self, $perl, $ready)
# Purpose   : Starts Perl code as a command in the background and waits until it writes the file $ready.
# Returns   : Its PID.
sub start_command
{
    my ( $self, $perl, $ready ) = @_;
    my @cmd = command( $self, $perl );
    my $pid = fork() // die "cannot fork: $!\n";
    if ( $pid == 0 ) {
        open( STDOUT, '>', "$ready.out" ) or POSIX::_exit(126);
        open( STDERR, '>&', \*STDOUT )   or POSIX::_exit(126);
        exec {$^X} @cmd or POSIX::_exit(127);
    }
    my $until = time() + 30;
    select( undef, undef, undef, 0.05 ) while !-e $ready && time() < $until && waitpid( $pid, 1 ) == 0;
    die "the command never got ready:\n" . AAPP::Tests::read_text("$ready.out") if !-e $ready;
    return $pid;
}

# Usage     : my @lines = lock_lines()
# Purpose   : The lines of the project's plan lock list.
# Returns   : The lines.
sub lock_lines
{
    return grep { $_ ne '' } split( /\n/, AAPP::Tests::read_text('.git/aapp-locker/plans') );
}

# Usage     : my $text = set_field($field, $value)
# Purpose   : Perl code that sets a header field of the fixture plan through plan_edit.
# Returns   : The code.
sub set_field
{
    my ( $field, $value ) = @_;
    return "(AAPP::Plan::plan_edit('$LEASE_FILE', sub { \$_[0]->set_field('$field', '$value'); 1 }))[0] == RETURN_OK or die \"edit failed\\n\";";
}

sub test_save_outside_lease_dies
{
    my ($self) = @_;
    project($self);
    require AAPP::Plan;
    local %AAPP::Paths::paths = ();
    my $died = eval { ( AAPP::Doc::Plan->plan_read($LEASE_FILE) )[1]->save(); 1 } ? '' : $@;
    $self->true_or_die( index( $died, 'written only under its lock' ) >= 0, 'AAPP::Doc::Plan save of a plan file without a lease dies', $died );
    $died = eval { ( AAPP::Doc->doc_read($LEASE_FILE) )[1]->save(); 1 } ? '' : $@;
    $self->true_or_die( index( $died, 'written only under its lock' ) >= 0, 'so does the base class save', $died );
    AAPP::Tests::write_text( '.plans/note.md', "# Note\n" );
    $self->eq_or_die( ( ( AAPP::Doc->doc_read('.plans/note.md') )[1]->save() )[0], RETURN_OK, 'a file outside the plan folders saves' );
    $self->eq_or_die( AAPP::Tests::read_text($LEASE_FILE), $PLAN, 'the plan is untouched' );
    return 1;
}

sub test_plan_edit_stale_precondition_writes_nothing
{
    my ($self) = @_;
    project($self);
    AAPP::Tests::plan_hand_edit( $LEASE_FILE, $PLAN =~ s/- goal/- goal changed meanwhile/r );
    my $before = AAPP::Tests::read_text($LEASE_FILE);
    my $r = run_command( $self, "my \$seen = ''; my (\$rc) = AAPP::Plan::plan_edit('$LEASE_FILE', sub { \$seen = \$_[0]->text() =~ /changed meanwhile/ ? 'fresh' : 'stale'; return 0 }); print \"\$rc \$seen\\n\";" );
    $self->eq_or_die( $r->{out}, "1 fresh\n", 'the code reads the plan fresh and writes nothing (OK)', $r->{all} );
    $self->eq_or_die( AAPP::Tests::read_text($LEASE_FILE), $before, 'the plan is as it was' );
    $self->eq_or_die( scalar( lock_lines() ), 0, 'and no lock is left' );
    return 1;
}

sub test_two_writers_land_in_separate_commits
{
    my ($self) = @_;
    project($self);
    my $ready = "$self->{scratch}/first-ready-$$";
    my $first = start_command( $self, set_field( 'Base', 'first' ) . " open(my \$f, '>', '$ready'); close(\$f); sleep 2; (AAPP::CommitEngine::plans_commit('test: first', 'current/P7-fixture.md'))[0] == RETURN_OK or die \"commit failed\\n\";", $ready );
    my $second = run_command( $self, set_field( 'Commits', 'second' ) . " (AAPP::CommitEngine::plans_commit('test: second', 'current/P7-fixture.md'))[0] == RETURN_OK or die \"commit failed\\n\";" );
    waitpid( $first, 0 );
    $self->eq_or_die( $? >> 8, 0, 'the first writer commits', AAPP::Tests::read_text("$ready.out") );
    $self->eq_or_die( $second->{exit}, 0, 'the second writer commits after it', $second->{all} );
    $self->true_or_die( index( $second->{all}, 'is held by PID' ) >= 0, 'having waited for the first', $second->{all} );
    my $one = $self->ok_cmd( 'git', '-C', '.plans', 'show', '-U0', '--format=%s', 'HEAD~1' )->{out};
    my $two = $self->ok_cmd( 'git', '-C', '.plans', 'show', '-U0', '--format=%s', 'HEAD' )->{out};
    $self->true_or_die( $one =~ /^test: first/ && $one =~ /\+\* \*\*Base:\*\* first/ && $one !~ /second/, 'the first commit holds only its own change', $one );
    $self->true_or_die( $two =~ /^test: second/ && $two =~ /\+\* \*\*Commits:\*\* second/ && $two !~ /\+.*first/, 'the second commit holds only its own', $two );
    $self->eq_or_die( scalar( lock_lines() ), 0, 'both locks are released' );
    return 1;
}

sub test_hand_edit_commit_waits_for_holder
{
    my ($self) = @_;
    project($self);
    AAPP::Tests::plan_hand_edit( $LEASE_FILE, $PLAN =~ s/- goal/- goal edited by hand/r );
    my $ready  = "$self->{scratch}/holder-ready-$$";
    my $holder = start_command( $self, "(AAPP::Plan::lease('$LEASE_FILE'))[0] == RETURN_OK or die \"no lease\\n\"; open(my \$f, '>', '$ready'); close(\$f); sleep 2;", $ready );
    my $t0 = time();
    my $r  = run_command( $self, "(AAPP::CommitEngine::plans_commit('test: hand edit', { approved => 1 }, 'current/P7-fixture.md'))[0] == RETURN_OK or die \"commit failed\\n\";" );
    my $took = time() - $t0;
    waitpid( $holder, 0 );
    $self->eq_or_die( $r->{exit}, 0, 'the hand edit is committed', $r->{all} );
    $self->true_or_die( index( $r->{all}, 'is held by PID' ) >= 0 && $took >= 1, 'once the holder let go', "${took}s: $r->{all}" );
    $self->true_or_die( index( $self->ok_cmd( 'git', '-C', '.plans', 'show', 'HEAD' )->{out}, '+- goal edited by hand' ) >= 0, 'as it was found' );
    return 1;
}

# Usage     : my $code = commit_or_exit('test: kit', 'current/P7-fixture.md')
# Purpose   : Perl code that commits the paths in the plans worktree and prints the commit's message;
#             a refused commit exits 4.
# Returns   : The code.
sub commit_or_exit
{
    my ( $subject, @paths ) = @_;
    my $list = join( ', ', map {"'$_'"} @paths );
    return "my (\$c_rc, \$c_why) = AAPP::CommitEngine::plans_commit('$subject', $list); print \"\$c_why\\n\"; \$c_rc == RETURN_OK or exit 4;";
}

# Usage     : my $head = plans_head($self)
# Purpose   : The plans worktree's HEAD.
# Returns   : The commit id.
sub plans_head { my ($self) = @_; return $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out}; }

sub test_kit_commit_refuses_hand_edit
{
    my ($self) = @_;
    project($self);
    AAPP::Tests::plan_hand_edit( $LEASE_FILE, $PLAN =~ s/- goal/- goal edited by hand/r );
    my $head = plans_head($self);
    my $r    = run_command( $self, set_field( 'Base', 'kit' ) . ' ' . commit_or_exit( 'test: kit', 'current/P7-fixture.md' ) );
    $self->true_or_die( $r->{exit} != 0, 'the kit commit is refused', $r->{all} );
    $self->true_or_die( index( $r->{all}, "current/P7-fixture.md has uncommitted edits; commit them with 'aapp plan commit P-7" ) >= 0, 'naming the file and aapp plan commit', $r->{all} );
    $self->eq_or_die( plans_head($self), $head, 'nothing committed' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'diff', '--cached', '--name-only' )->{out}, '', 'nothing staged' );
    return 1;
}

sub test_moved_plan_checked_at_origin
{
    my ($self) = @_;
    project($self);
    AAPP::Tests::plan_hand_edit( $LEASE_FILE, $PLAN =~ s/- goal/- goal edited by hand/r );
    File::Path::make_path('.plans/done');
    my $head = plans_head($self);
    my $r    = run_command( $self,
        "(AAPP::Plan::plan_move('$LEASE_FILE', '.plans/done/P7-fixture.md'))[0] == RETURN_OK or exit 3; " . commit_or_exit( 'test: move', 'current/P7-fixture.md', 'done/P7-fixture.md' ) );
    $self->eq_or_die( $r->{exit}, 4, 'the move commit is refused', $r->{all} );
    $self->true_or_die( index( $r->{all}, 'done/P7-fixture.md has uncommitted edits' ) >= 0, 'checked against its origin', $r->{all} );
    $self->eq_or_die( plans_head($self), $head, 'nothing committed' );
    return 1;
}

sub test_hand_edit_during_command_refused
{
    my ($self) = @_;
    project($self);
    my $head = plans_head($self);
    my $swap = "my \@st = Time::HiRes::stat('$LEASE_FILE'); my \$t = do { local(\@ARGV, \$/) = '$LEASE_FILE'; <> }; \$t =~ s/\\* \\*\\*Base:\\*\\* kit/* **Base:** kiT/ or exit 5;"
        . " open(my \$o, '>', '$LEASE_FILE') or exit 6; print {\$o} \$t; close(\$o); Time::HiRes::utime(\$st[8], \$st[9], '$LEASE_FILE');";
    my $r = run_command( $self, "require Time::HiRes; " . set_field( 'Base', 'kit' ) . " $swap " . commit_or_exit( 'test: kit', 'current/P7-fixture.md' ) );
    $self->eq_or_die( $r->{exit}, 4, 'the commit is refused', $r->{all} );
    $self->true_or_die( index( $r->{all}, 'changed outside its lock' ) >= 0, 'a same-size, same-mtime edit after the kit wrote is caught', $r->{all} );
    $self->eq_or_die( plans_head($self), $head, 'nothing committed' );
    return 1;
}

sub test_foreign_write_inside_lease_refused
{
    my ($self) = @_;
    project($self);
    my $r = run_command( $self,
        set_field( 'Base', 'mine' ) . " open(my \$f, '>>', '$LEASE_FILE'); print {\$f} \"by someone else\\n\"; close(\$f); my (\$rc, \$why) = AAPP::Plan::plan_edit('$LEASE_FILE', sub { \$_[0]->set_field('Commits', 'more'); 1 }); print \"rc=\$rc \$why\\n\";" );
    $self->true_or_die( index( $r->{out}, 'rc=' . AAPP::Constants::RETURN_FAIL() ) >= 0, 'the holder\'s next write is refused', $r->{all} );
    $self->true_or_die( index( $r->{all}, 'P7-fixture.md was changed outside its lock' ) >= 0, 'naming the file', $r->{all} );
    return 1;
}

sub test_end_restores_and_releases
{
    my ($self) = @_;
    project($self);
    my $r = run_command( $self, set_field( 'Base', 'written' ) . ' die "boom\n";' );
    $self->true_or_die( $r->{exit} != 0, 'the command dies after its write', $r->{all} );
    $self->eq_or_die( AAPP::Tests::read_text($LEASE_FILE), $PLAN, 'the plan is as before the command' );
    $self->eq_or_die( scalar( lock_lines() ), 0, 'and its lock is released' );
    return 1;
}

sub test_forked_child_leaves_parent_leases
{
    my ($self) = @_;
    project($self);
    my $r = run_command( $self,
        set_field( 'Base', 'parent' ) . " my \$pid = fork(); if (!\$pid) { exit 0 } waitpid(\$pid, 0); my \$text = do { local(\@ARGV, \$/) = '$LEASE_FILE'; <> }; my (\$ok) = AAPP::LockBroker::check(AAPP::Plan::lease_list(), '$LEASE_FILE', AAPP::Plan::lease_of('$LEASE_FILE')->{token}); print( (\$text =~ /Base:\\*\\* parent/ ? 'kept' : 'lost') . \" \$ok\\n\" ); AAPP::CommitEngine::plans_commit('test: parent', 'current/P7-fixture.md');" );
    $self->eq_or_die( $r->{out}, "kept 1\n", 'after a child exits normally the parent\'s write and lease stand', $r->{all} );
    return 1;
}

sub test_killed_holder_recovered_from_git
{
    my ($self) = @_;
    project($self);
    my $ready  = "$self->{scratch}/killed-ready-$$";
    my $holder = start_command( $self, set_field( 'Base', 'abandoned' ) . " open(my \$f, '>', '$ready'); close(\$f); sleep 60;", $ready );
    kill( 'KILL', $holder );
    waitpid( $holder, 0 );
    $self->true_or_die( index( AAPP::Tests::read_text($LEASE_FILE), 'abandoned' ) >= 0, 'the killed holder left its write' );
    my $r = run_command( $self, set_field( 'Commits', 'next' ) . ' AAPP::Plan::lease_release(AAPP::Plan::lease_files());' );
    $self->eq_or_die( $r->{exit}, 0, 'the next command gets the file', $r->{all} );
    $self->true_or_die( index( $r->{all}, 'restored from its last commit' ) >= 0, 'saying it recovered it', $r->{all} );
    my $text = AAPP::Tests::read_text($LEASE_FILE);
    $self->true_or_die( index( $text, 'abandoned' ) < 0 && index( $text, '**Commits:** next' ) >= 0, 'the abandoned write is gone, the new one made', $text );
    return 1;
}

sub test_killed_create_recovered_by_unlink
{
    my ($self) = @_;
    project($self);
    my $made   = '.plans/current/P8-made.md';
    my $ready  = "$self->{scratch}/made-ready-$$";
    my $holder = start_command( $self, "(AAPP::Plan::plan_create('$made', \"# Plan P-8: Made\\n\"))[0] == RETURN_OK or die \"create failed\\n\"; open(my \$f, '>', '$ready'); close(\$f); sleep 60;", $ready );
    kill( 'KILL', $holder );
    waitpid( $holder, 0 );
    $self->true_or_die( -e $made, 'the killed holder left the file it made' );
    my $r = run_command( $self, "my (\$e) = AAPP::Plan::lease('$made'); print \$e == RETURN_OK ? \"leased\\n\" : \"refused\\n\";" );
    $self->eq_or_die( $r->{out}, "refused\n", 'the next lock finds it abandoned', $r->{all} );
    $self->true_or_die( index( $r->{all}, 'never committed; removed' ) >= 0, 'and removes it, never committed', $r->{all} );
    $self->true_or_die( !-e $made, 'the file is gone, not restored from git' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
