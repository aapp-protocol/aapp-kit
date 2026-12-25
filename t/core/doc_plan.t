package AAPP::T::Core::DocPlan;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Doc::Head ();
use AAPP::Doc::Plan ();
use AAPP::Doc::Targets ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/doc_plan.md. Run alone: prove -l t/core/doc_plan.t
# Literal expectations on purpose: this file pins the plan format.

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
# Purpose   : A plan document from fixture text (no file is written until save); dies when the read fails.
# Returns   : The document.
sub plan_doc
{
    my ($text) = @_;
    my ( $rc, $doc ) = AAPP::Doc::Plan->from_text( $text, '/nonexistent/P7-fixture.md' );
    die "fixture read failed: $doc\n" if $rc != RETURN_OK;
    return $doc;
}

# Usage     : my $text = problems($text)
# Purpose   : The block order check's problems for a fixture text, joined by ' | '.
# Returns   : The text ('' for a standard plan).
sub problems
{
    my ($text) = @_;
    return join( ' | ', plan_doc($text)->order_check() );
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
    $self->eq_or_die( scalar( grep { !ref($_) && defined AAPP::Doc::Targets::target_parse($_) } @{$t} ), 2, 'its entries are the two outside the fence' );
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

sub test_order_check_rules
{
    my ($self) = @_;
    $self->eq_or_die( problems($PLAN), '', 'a standard plan passes' );
    my @cases = (
        [ sub { "intro\n" . $_[0] },                                                 qr/does not open with its level-1 heading/ ],
        [ sub { $_[0] =~ s/<!-- AAPP-PROTOCOL:START v0\.9\.0 -->\n> invariants\n<!-- AAPP-PROTOCOL:END -->/<!-- AAPP-PROTOCOL v0.9.0 -->/r }, qr/the protocol block does not open with its start marker/ ],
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
    $self->eq_or_die( join( ' | ', AAPP::Doc::Plan::order_check( plan_doc($group) ) ), '', 'a group plan is not checked by the plan rules' );
    $self->eq_or_die( problems("# 🩹 Issue Fix #3\n* **Plan ID:** #3\n<!-- AAPP-PROTOCOL v0.9.0 -->\n\nnote\n"), '', 'a mini plan is not checked' );
    return 1;
}

sub test_line_kinds_round_trip
{
    my ($self) = @_;
    my @lines = (
        [ 'finding', '- **F3** 2026-11-16 · Claude · `lib/x.pm` · text quoting · `x` · here — declined: not now — later' ],
        [ 'finding', '- **F4** 2026-11-16 · Claude · plain text — open' ],
        [ 'fix',     '- [x] F3: rewrite the parser' ],
    );
    foreach my $l (@lines) {
        my ( $kind, $line ) = @{$l};
        no strict 'refs';
        my $parsed = &{"AAPP::Doc::Plan::${kind}_parse"}($line);
        $self->eq_or_die( &{"AAPP::Doc::Plan::${kind}_render"}($parsed), $line, "$kind renders back unchanged" );
    }
    my $f = AAPP::Doc::Plan::finding_parse( $lines[0][1] );
    $self->eq_or_die( "$f->{n}|$f->{state}|$f->{path}", '3|declined: not now — later|lib/x.pm', 'a decline reason may hold " — "' );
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
# What a plan's sections say (hand-written shapes, kept literal on purpose)
# ------------------------------------------------------------------------------

# The title and protocol marker pair these fixture plans open with.
our $HEAD = "# 🗺️ Plan P-99: Test\n<!-- AAPP-PROTOCOL:START v0.9.0 -->\n<!-- AAPP-PROTOCOL:END -->\n";

# Usage     : my $doc = file_doc($file)
# Purpose   : A fixture plan file read as the commands read it (AAPP::Doc::Head->plan_doc).
# Returns   : The document.
sub file_doc
{
    my ($file) = @_;
    return AAPP::Doc::Head->plan_doc($file);
}

sub test_parse_required_tests
{
    my ($self) = @_;
    AAPP::Tests::plan_hand_edit( 'plan_tests.md', $HEAD . <<'EOF' );
## 🔨 3. Implementation Steps & Execution Checklist
### 🧪 Required Tests (Failure & Boundary Assertions)
- [ ] `tests/a_test.py::test_fail_early` -> asserts exit 1
- [x] `tests/b_test.py::test_boundary` -> asserts clean boundary
- [ ] tests/c_test.py::test_unbackticked -> asserts clean error
### Phase 1: Implementation
- [ ] Task 1.1: Do something
## 💥 4. Blast Radius & System Boundaries
EOF
    $self->eq_or_die( join( "\n", AAPP::Doc::Plan::required_tests( file_doc('plan_tests.md') ) ), "tests/a_test.py\ntests/b_test.py\ntests/c_test.py", 'required tests' );
    return 1;
}

sub test_validate_tdd_correspondence_matches
{
    my ($self) = @_;
    AAPP::Tests::plan_hand_edit( 'tdd_valid.md', $HEAD . <<'EOF' );
## 🔨 3. Implementation Steps & Execution Checklist
### 🧪 Required Tests (Failure & Boundary Assertions)
- [ ] `tests/a_test.py::test_fail_early` -> asserts exit 1
- [x] `tests/b_test.py::test_boundary` -> asserts clean boundary
## 💥 4. Blast Radius & System Boundaries
### 📂 Target Files (Modifications & Additions)
- [ ] `src/a.py`
### 🧪 Required Test Files
- `tests/a_test.py`
- `tests/b_test.py`
EOF
    $self->eq_or_die( ( AAPP::Doc::Plan::tdd_correspondence( file_doc('tdd_valid.md') ) )[0], RETURN_OK, 'matching §3/§4 pass' );
    $self->eq_or_die( AAPP::Doc::Targets::has_required_test_files( file_doc('tdd_valid.md') ), 1, 'the plan declares test files' );
    return 1;
}

sub test_validate_tdd_correspondence_opted_out
{
    my ($self) = @_;
    AAPP::Tests::plan_hand_edit( 'tdd_opt_out.md', $HEAD . <<'EOF' );
## 🔨 3. Implementation Steps & Execution Checklist
## 💥 4. Blast Radius & System Boundaries
### 📂 Target Files (Modifications & Additions)
- [ ] `src/a.py`
EOF
    $self->eq_or_die( ( AAPP::Doc::Plan::tdd_correspondence( file_doc('tdd_opt_out.md') ) )[0], RETURN_OK, 'an opted-out plan passes' );
    $self->eq_or_die( AAPP::Doc::Targets::has_required_test_files( file_doc('tdd_opt_out.md') ), 0, 'it declares no test files' );
    return 1;
}

sub test_extract_plan_section
{
    my ($self) = @_;
    AAPP::Tests::plan_hand_edit( 's.md', $HEAD . join( "\n", '## 🔨 3. Steps', '- s3', '## 💥 4. Blast Radius', '### 📂 Target Files', '- [ ] `src/a.py`', '## ❓ 5. Questions', '- s5' ) . "\n" );
    $self->eq_or_die( join( "\n", AAPP::Doc::Plan::section_text( file_doc('s.md'), 'Blast Radius' ) ),
        join( "\n", '## 💥 4. Blast Radius', '### 📂 Target Files', '- [ ] `src/a.py`' ), 'section 4' );
    AAPP::Tests::plan_hand_edit( 'f.md', $HEAD . join( "\n", '## 2. Decisions', '- d', '## 4. Docs', '```markdown', '## ⚙️ 2. Codemap', '- c', '```', '## 5. Q' ) . "\n" );
    $self->eq_or_die( join( "\n", AAPP::Doc::Plan::section_text( file_doc('f.md'), 'Decisions' ) ), join( "\n", '## 2. Decisions', '- d' ),
        'a fenced heading is not section 2' );
    $self->eq_or_die( join( "\n", AAPP::Doc::Plan::section_text( file_doc('f.md'), 'Docs' ) ),
        join( "\n", '## 4. Docs', '```markdown', '## ⚙️ 2. Codemap', '- c', '```' ), 'a fenced heading does not end section 4' );
    return 1;
}

# ------------------------------------------------------------------------------
# The plan operations under their lease (P-180; the lease table is AAPP::Lease's, t/core/lease.t). Each
# test runs in a project of its own; a "command" is a Perl process on the sandbox kit's AAPP::Plan.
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

# Usage     : my $text = set_header($field, $value)
# Purpose   : Perl code that sets a doc-header value of the fixture plan through plan_edit.
# Returns   : The code.
sub set_header
{
    my ( $field, $value ) = @_;
    return "(AAPP::Plan::plan_edit('$LEASE_FILE', sub { \$_[0]->set_header('$field', '$value'); 1 }))[0] == RETURN_OK or die \"edit failed\\n\";";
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
    my $r = $self->kit_run( "my \$seen = ''; my (\$rc) = AAPP::Plan::plan_edit('$LEASE_FILE', sub { \$seen = \$_[0]->text() =~ /changed meanwhile/ ? 'fresh' : 'stale'; return 0 }); print \"\$rc \$seen\\n\";" );
    $self->eq_or_die( $r->{out}, "1 fresh\n", 'the code reads the plan fresh and writes nothing (OK)', $r->{all} );
    $self->eq_or_die( AAPP::Tests::read_text($LEASE_FILE), $before, 'the plan is as it was' );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('plans') ), 0, 'and no lock is left' );
    return 1;
}

sub test_hand_edit_commit_waits_for_holder
{
    my ($self) = @_;
    project($self);
    AAPP::Tests::plan_hand_edit( $LEASE_FILE, $PLAN =~ s/- goal/- goal edited by hand/r );
    my $ready  = "$self->{scratch}/holder-ready-$$";
    my $holder = $self->kit_start( "(AAPP::Lease::lease('plans', '$LEASE_FILE'))[0] == RETURN_OK or die \"no lease\\n\"; open(my \$f, '>', '$ready'); close(\$f); sleep 2;", $ready );
    my $t0 = time();
    my $r  = $self->kit_run( "(AAPP::CommitEngine::plans_commit('test: hand edit', { approved => 1 }, 'current/P7-fixture.md'))[0] == RETURN_OK or die \"commit failed\\n\";" );
    my $took = time() - $t0;
    waitpid( $holder, 0 );
    $self->eq_or_die( $r->{exit}, 0, 'the hand edit is committed', $r->{all} );
    $self->true_or_die( index( $r->{all}, 'is held by PID' ) >= 0 && $took >= 1, 'once the holder let go', "${took}s: $r->{all}" );
    $self->true_or_die( index( $self->ok_cmd( 'git', '-C', '.plans', 'show', 'HEAD' )->{out}, '+- goal edited by hand' ) >= 0, 'as it was found' );
    return 1;
}

sub test_moved_plan_checked_at_origin
{
    my ($self) = @_;
    project($self);
    AAPP::Tests::plan_hand_edit( $LEASE_FILE, $PLAN =~ s/- goal/- goal edited by hand/r );
    File::Path::make_path('.plans/done');
    my $head = $self->plans_head();
    my $r    = $self->kit_run(
        "(AAPP::Plan::plan_move('$LEASE_FILE', '.plans/done/P7-fixture.md'))[0] == RETURN_OK or exit 3; " . AAPP::Tests::plans_commit_code( 'test: move', 'current/P7-fixture.md', 'done/P7-fixture.md' ) );
    $self->eq_or_die( $r->{exit}, 4, 'the move commit is refused', $r->{all} );
    $self->true_or_die( index( $r->{all}, 'done/P7-fixture.md has uncommitted edits' ) >= 0, 'checked against its origin', $r->{all} );
    $self->eq_or_die( $self->plans_head(), $head, 'nothing committed' );
    return 1;
}

sub test_hand_edit_during_command_refused
{
    my ($self) = @_;
    project($self);
    my $head = $self->plans_head();
    my $swap = "my \@st = Time::HiRes::stat('$LEASE_FILE'); my \$t = do { local(\@ARGV, \$/) = '$LEASE_FILE'; <> }; \$t =~ s/\\* \\*\\*Base:\\*\\* kit/* **Base:** kiT/ or exit 5;"
        . " open(my \$o, '>', '$LEASE_FILE') or exit 6; print {\$o} \$t; close(\$o); Time::HiRes::utime(\$st[8], \$st[9], '$LEASE_FILE');";
    my $r = $self->kit_run( "require Time::HiRes; " . set_header( 'Base', 'kit' ) . " $swap " . AAPP::Tests::plans_commit_code( 'test: kit', 'current/P7-fixture.md' ) );
    $self->eq_or_die( $r->{exit}, 4, 'the commit is refused', $r->{all} );
    $self->true_or_die( index( $r->{all}, 'changed outside its lock' ) >= 0, 'a same-size, same-mtime edit after the kit wrote is caught', $r->{all} );
    $self->eq_or_die( $self->plans_head(), $head, 'nothing committed' );
    return 1;
}

sub test_killed_holder_recovered_from_git
{
    my ($self) = @_;
    project($self);
    my $ready  = "$self->{scratch}/killed-ready-$$";
    my $holder = $self->kit_start( set_header( 'Base', 'abandoned' ) . " open(my \$f, '>', '$ready'); close(\$f); sleep 60;", $ready );
    kill( 'KILL', $holder );
    waitpid( $holder, 0 );
    $self->true_or_die( index( AAPP::Tests::read_text($LEASE_FILE), 'abandoned' ) >= 0, 'the killed holder left its write' );
    my $r = $self->kit_run( set_header( 'Commits', 'next' ) . ' AAPP::Lease::lease_release(AAPP::Lease::lease_files());' );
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
    my $holder = $self->kit_start( "(AAPP::Plan::plan_create('$made', \"# Plan P-8: Made\\n<!-- AAPP-PROTOCOL v0.9.0 -->\\n\"))[0] == RETURN_OK or die \"create failed\\n\"; open(my \$f, '>', '$ready'); close(\$f); sleep 60;", $ready );
    kill( 'KILL', $holder );
    waitpid( $holder, 0 );
    $self->true_or_die( -e $made, 'the killed holder left the file it made' );
    my $r = $self->kit_run( "my (\$e) = AAPP::Lease::lease('plans', '$made'); print \$e == RETURN_OK ? \"leased\\n\" : \"refused\\n\";" );
    $self->eq_or_die( $r->{out}, "refused\n", 'the next lock finds it abandoned', $r->{all} );
    $self->true_or_die( index( $r->{all}, 'never committed; removed' ) >= 0, 'and removes it, never committed', $r->{all} );
    $self->true_or_die( !-e $made, 'the file is gone, not restored from git' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
