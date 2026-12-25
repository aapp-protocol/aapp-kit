package AAPP::T::Core::DocTargets;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc::Head ();
use AAPP::Doc::Targets ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/doc_targets.md. Run alone: prove -l t/core/doc_targets.t
# Literal expectations on purpose: this file pins the Blast Radius line formats.

sub test_target_lines_round_trip
{
    my ($self) = @_;
    foreach my $line ( '- [ ] `NEW FILE` -> `lib/AAPP/Doc.pm` -> The parent: blocks.', '- [x] `lib/AAPP/State.pm`', '- [ ] `lib/AAPP/Git.pm` -> git stays.' ) {
        my $t = AAPP::Doc::Targets::target_parse($line);
        $self->true_or_die( defined $t, 'a Target Files or Out of Bounds line parses', $line );
        $self->eq_or_die( AAPP::Doc::Targets::target_render($t), $line, 'and renders back unchanged' );
    }
    $self->eq_or_die( AAPP::Doc::Targets::target_path('- [ ] `NEW FILE` -> `lib/AAPP/Doc.pm` -> The parent.'), 'lib/AAPP/Doc.pm', 'the path after a marker' );
    my $o = AAPP::Doc::Targets::owner_target_parse('- [x] `lib/x.pm` -> R73 (by P-125)');
    $self->eq_or_die( $o ? "$o->{n}|$o->{path}|$o->{requester}" : 'none', '73|lib/x.pm|P-125', "an owner's landed target line parses" );
    $self->true_or_die( index( $AAPP::Doc::Targets::TARGETS_HEADING, 'Target Files' ) > 0 && index( $AAPP::Doc::Targets::OOB_HEADING, 'Out of Bounds' ) > 0, 'the two headings' );
    return 1;
}

# The title and protocol marker pair every fixture plan opens with.
our $HEAD = "# 🗺️ Plan P-99: Test\n<!-- AAPP-PROTOCOL:START v0.9.0 -->\n<!-- AAPP-PROTOCOL:END -->\n";

# The plan texts below stay literal on purpose: each is the hand-written shape the path lists must handle.

# Usage     : my $file = plan4($name, $body)
# Purpose   : A plan whose §4 holds $body, between a §3 and a §5 heading.
# Returns   : The file name.
sub plan4
{
    my ( $name, $body ) = @_;
    AAPP::Tests::plan_hand_edit( $name, "$HEAD## 🔨 3. Implementation Steps\n## 💥 4. Blast Radius & System Boundaries\n$body## ❓ 5. Open Questions\n" );
    return $name;
}

# Usage     : my $text = paths('targets', $file)
# Purpose   : The paths a plan file's path list of that mode gives (AAPP::Doc::Targets::paths), one per line.
# Returns   : The text.
sub paths
{
    my ( $mode, $file ) = @_;
    return join( "\n", AAPP::Doc::Targets::paths( AAPP::Doc::Head->plan_doc($file), $mode ) );
}

sub test_blockquote_not_parsed
{
    my ($self) = @_;
    my $f = plan4( 'blockquote.md', <<'EOF' );
### 📂 Target Files (Modifications & Additions)
> **Authoring rule:** the first `backticked path` on a line is the target.
>   - `src/quoted.py` indented quote
- [ ] `src/a.py` -> real target
EOF
    $self->eq_or_die( paths( 'targets', $f ), 'src/a.py', 'targets' );
    return 1;
}

sub test_foreign_subsection_ends_region
{
    my ($self) = @_;
    my $f = plan4( 'foreign.md', <<'EOF' );
### 📂 Target Files (Modifications & Additions)
- [ ] `src/a.py` -> real target
### 📝 Implementation Notes
- `src/notes.py` -> not a target
#### 🔎 Deeper Note
- `src/deeper.py` -> not a target
### 🛑 Out of Bounds (Do Not Touch)
- [ ] `src/secret.py` -> vetoed
EOF
    $self->eq_or_die( paths( 'targets', $f ), 'src/a.py', 'targets' );
    return 1;
}

sub test_foreign_heading_after_oob
{
    my ($self) = @_;
    my $f = plan4( 'heading_after_oob.md', <<'EOF' );
### 📂 Target Files (Modifications & Additions)
- [ ] `src/a.py` -> real target
### 🛑 Out of Bounds (Do Not Touch)
- [ ] `src/secret.py` -> vetoed
### 📝 Notes
- [ ] `src/notes.py` -> neither
EOF
    $self->eq_or_die( paths( 'targets', $f ), 'src/a.py',      'targets' );
    $self->eq_or_die( paths( 'oob',     $f ), 'src/secret.py', 'out of bounds' );
    return 1;
}

sub test_required_test_files_is_parsed
{
    my ($self) = @_;
    my $f = plan4( 'required_files.md', <<'EOF' );
### 📂 Target Files (Modifications & Additions)
- [ ] `src/a.py` -> real target
### 🧪 Required Test Files
> Test files that must prove this plan's failure cases.
- `tests/a_test.sh`
- [x] `tests/b_test.sh`
### 🛑 Out of Bounds (Do Not Touch)
EOF
    $self->eq_or_die( paths( 'targets', $f ), "src/a.py\ntests/a_test.sh\ntests/b_test.sh", 'targets' );
    return 1;
}

sub test_required_tests_checklist_not_parsed
{
    my ($self) = @_;
    my $f = plan4( 'required_tests.md', <<'EOF' );
### 🧪 Required Tests (Failure & Boundary Assertions)
- [ ] `tests/a_test.sh::test_x` -> asserts x
### 🧪 Required Test Filesxyz
- `tests/near_miss.sh`
### 📂 Target Files (Modifications & Additions)
- [ ] `src/a.py` -> real target
EOF
    $self->eq_or_die( paths( 'targets', $f ), 'src/a.py', 'targets' );
    return 1;
}

sub test_new_file_marker_skipped
{
    my ($self) = @_;
    my $f = plan4( 'markers.md', <<'EOF' );
### 📂 Target Files (Modifications & Additions)
- [ ] `NEW FILE` -> `src/new.py` -> created
- [x] `MODIFY` -> `src/mod.py` -> ticked and modified
- [ ] `DELETE` -> `src/gone.py` -> removed
- [ ] `ADD` -> `src/add.py` -> added
- [ ] `REPLACE` -> `src/rep.py` -> replaced
- [X] `src/plain.py` -> ticked plain target
EOF
    $self->eq_or_die( paths( 'targets', $f ), "src/new.py\nsrc/mod.py\nsrc/gone.py\nsrc/add.py\nsrc/rep.py\nsrc/plain.py", 'targets' );
    return 1;
}

sub test_fenced_example_not_parsed
{
    my ($self) = @_;
    my $f = plan4( 'fenced.md', <<'EOF' );
### 📂 Target Files (Modifications & Additions)
- [ ] `src/a.py` -> real target
### 📝 Example For Authors
```markdown
### 🧪 Required Test Files
- `src/test/kotlin/AuthTest.kt`
```
EOF
    $self->eq_or_die( paths( 'targets', $f ), 'src/a.py', 'targets' );
    return 1;
}

sub test_heading_outside_section4_not_parsed
{
    my ($self) = @_;
    AAPP::Tests::plan_hand_edit( 'outside4.md', $HEAD . <<'EOF' );
## 2. Technical Blueprint
### 🧪 Required Test Files
- `tests/example_in_s2.sh`
### 📂 Target Files (Modifications & Additions)
- [ ] `src/example_in_s2.py`
## 💥 4. Blast Radius & System Boundaries
### 📂 Target Files (Modifications & Additions)
- [ ] `src/a.py` -> real target
## ❓ 5. Open Questions
### 📂 Target Files (Modifications & Additions)
- [ ] `src/after_s4.py`
EOF
    $self->eq_or_die( paths( 'targets', 'outside4.md' ), 'src/a.py', 'targets' );
    return 1;
}

sub test_oob_paths_parsed
{
    my ($self) = @_;
    my $f = plan4( 'oob.md', <<'EOF' );
### 📂 Target Files (Modifications & Additions)
- [ ] `src/a.py` -> real target
### 🛑 Out of Bounds (Do Not Touch)
> Quoted `src/quoted_oob.py` is prose.
- [ ] `src/secret.py` -> vetoed
- [ ] `.githooks/*` -> vetoed glob
### 📝 Later Notes
- `src/not_oob.py`
EOF
    $self->eq_or_die( paths( 'oob', $f ), "src/secret.py\n.githooks/*", 'out of bounds' );
    return 1;
}

sub test_parse_required_test_files
{
    my ($self) = @_;
    my $f = plan4( 'req_tests.md', <<'EOF' );
### 📂 Target Files (Modifications & Additions)
- [ ] `src/a.py`
### 🧪 Required Test Files
> Test files that prove this plan's failure cases.
- `tests/a_test.py`
- `tests/b_test.py`
### 🛑 Out of Bounds (Do Not Touch)
- [ ] `tests/secret_test.py`
EOF
    $self->eq_or_die( paths( 'req_files', $f ), "tests/a_test.py\ntests/b_test.py", 'required test files' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
