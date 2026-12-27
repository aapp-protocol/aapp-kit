package AAPP::T::Core::GroupDocs;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Doc::Head ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/group_docs.md. Run alone: prove -l t/core/group_docs.t

# The commit the tests stamp from.
our $COMMIT = 'c' x 40;

our $ARCH = <<'EOF';
# Arch
## Intro
intro
## Modules
old
### Old Sub
old sub
## Tail
tail
EOF

our $GROUP = <<'EOF';
# 🧩 Group Plan P-9: Grp
<!-- AAPP-PROTOCOL v0.9.0 -->
## Architecture & Codemap
### ARCHITECTURE.md
````markdown
## Modules
new modules
### New Sub
new sub
````
````markdown
## Brand New
added
````
### .agents/CODEMAP.md
No changes.
## 5. Open Questions
EOF

# Usage     : files($self)
# Purpose   : The target file and a group plan with one replaced and one new section, in the test's directory.
# Returns   : 1
sub files
{
    my ($self) = @_;
    AAPP::Tests::write_text( 'ARCH.md',  $ARCH );
    AAPP::Tests::plan_hand_edit( 'group.md', $GROUP );
    return 1;
}

# Usage     : my $r = stamp($self, $key, $doc)
# Purpose   : AAPP::GroupDocs::group_docs_stamp on the test's group plan, from the file's text at $COMMIT.
# Returns   : { exit, out, err, ret }: ret->[0] the return number.
sub stamp
{
    my ( $self, $key, $doc ) = @_;
    return $self->lib_call( 'group_docs', 'group_docs_stamp', 'group.md', $key, AAPP::Tests::read_text($doc), $COMMIT );
}

# Usage     : my ($rc, \@report, $r) = apply($self, $key, $doc)
# Purpose   : AAPP::GroupDocs::group_docs_apply on the test's group plan.
# Returns   : The return number, the report lines and the whole call result.
sub apply
{
    my ( $self, $key, $doc ) = @_;
    my $r = $self->lib_call( 'group_docs', 'group_docs_apply', 'group.md', $key, $doc );
    return ( $r->{ret}[0], $r->{ret}[1] // [], $r );
}

sub test_base_lines_recorded_for_new_sections
{
    my ($self) = @_;
    files($self);
    my $r   = stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    my $sum = $self->lib_call( 'group_docs', 'checksum', "## Modules\nold\n### Old Sub\nold sub\n" )->{ret}[0];
    my @bases = grep {/aapp-base:/} split( /\n/, AAPP::Tests::plan_text('group.md') );
    $self->eq_or_die( $r->{ret}[0], RETURN_OK, 'stamp returns OK' );
    $self->eq_or_die( $bases[0], "<!-- aapp-base: $COMMIT $sum -->", 'the replacing fence carries the section checksum' );
    $self->eq_or_die( $bases[1], '<!-- aapp-base: new -->',  'the added fence carries new' );
    my $stamped = AAPP::Tests::plan_text('group.md');
    stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->eq_or_die( AAPP::Tests::plan_text('group.md'), $stamped, 'stamping again changes nothing' );
    return 1;
}

sub test_apply_replaces_adds_and_reports
{
    my ($self) = @_;
    files($self);
    stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    my $want = "# Arch\n## Intro\nintro\n## Modules\nnew modules\n### New Sub\nnew sub\n## Tail\ntail\n## Brand New\nadded\n";
    my ( $rc, $report ) = apply( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->eq_or_die( $rc, RETURN_OK, 'apply returns OK' );
    $self->eq_or_die( AAPP::Tests::read_text('ARCH.md'), $want, 'the applied file' );
    $self->eq_or_die( join( '|', @{$report} ), 'replaced: ## Modules|added: ## Brand New', 'the replaced and the added section are reported' );
    ( $rc, $report ) = apply( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->eq_or_die( $rc, RETURN_OK, 'reapply returns OK' );
    $self->eq_or_die( AAPP::Tests::read_text('ARCH.md'), $want, 'the file after applying again' );
    $self->eq_or_die( join( '|', @{$report} ), 'unchanged: ## Modules|unchanged: ## Brand New', 'applied sections are reported unchanged' );
    return 1;
}

sub test_no_changes_leaves_files_untouched
{
    my ($self) = @_;
    files($self);
    AAPP::Tests::write_text( 'MAP.md', "# Map\n## A\na\n" );
    my ( $rc, $report, $r ) = apply( $self, '.agents/CODEMAP.md', 'MAP.md' );
    $self->eq_or_die( $rc, RETURN_OK, 'apply returns OK' );
    $self->eq_or_die( AAPP::Tests::read_text('MAP.md'), "# Map\n## A\na\n", 'the file is untouched' );
    $self->eq_or_die( join( '|', @{$report} ) . $r->{out} . $r->{err}, '', 'nothing is reported' );
    return 1;
}

sub test_changed_section_refuses
{
    my ($self) = @_;
    files($self);
    stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    AAPP::Tests::write_text( 'ARCH.md', AAPP::Tests::read_text('ARCH.md') =~ s/^old$/old, edited meanwhile/mr );
    my $before = AAPP::Tests::read_text('ARCH.md');
    my ( $rc, undef, $r ) = apply( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->true_or_die( $rc != RETURN_OK, 'a section changed since its base line is refused' );
    $self->eq_or_die( AAPP::Tests::read_text('ARCH.md'), $before, 'the file is left as it was' );
    $self->match_or_die( $r->{ret}[1], qr/## Modules/, 'the refusal names the section' );
    $self->match_or_die( $r->{ret}[1], qr/'aapp plan commit/, 'the refusal names the command (the fixture group has not started)' );

    files($self);
    stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    AAPP::Tests::write_text( 'ARCH.md', AAPP::Tests::read_text('ARCH.md') . "## Brand New\nsomeone else\n" );
    $before = AAPP::Tests::read_text('ARCH.md');
    ( $rc, undef, $r ) = apply( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->true_or_die( $rc != RETURN_OK, 'an added heading someone else wrote is refused' );
    $self->eq_or_die( AAPP::Tests::read_text('ARCH.md'), $before, 'the file is left as it was' );
    $self->match_or_die( $r->{ret}[1], qr/## Brand New/, 'the refusal names the heading' );
    return 1;
}

sub test_base_line_records_commit
{
    my ($self) = @_;
    files($self);
    stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    my $sum   = $self->lib_call( 'group_docs', 'checksum', "## Modules\nold\n### Old Sub\nold sub\n" )->{ret}[0];
    my @bases = grep {/aapp-base:/} split( /\n/, AAPP::Tests::plan_text('group.md') );
    $self->eq_or_die( join( '|', @bases ), "<!-- aapp-base: $COMMIT $sum -->|<!-- aapp-base: new -->", 'the commit and the checksum above a taken-over section, new above an added one' );
    return 1;
}

# Usage     : removing($self, @lines)
# Purpose   : The files of files(), the group plan with a '### Remove' list of the lines given.
# Returns   : 1
sub removing
{
    my ( $self, @lines ) = @_;
    AAPP::Tests::write_text( 'ARCH.md', $ARCH );
    my $list = join( "\n", '### Remove', @lines, '' );
    AAPP::Tests::plan_hand_edit( 'group.md', $GROUP =~ s/^(?=## 5\. Open)/$list/mr );
    return 1;
}

sub test_removal_stamped_and_applied
{
    my ($self) = @_;
    removing( $self, '- `ARCHITECTURE.md` · § ## Intro' );
    AAPP::Tests::write_text( 'ARCH.md', $ARCH =~ s/^intro$/intro\n### Inside\ninside/mr );
    my $r = stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->eq_or_die( $r->{ret}[0], RETURN_OK, 'stamped', $r->{ret}[1] );
    $self->match_or_die( AAPP::Tests::plan_text('group.md'), qr/^<!-- aapp-base: $COMMIT [0-9a-f]{64} -->\n- `ARCHITECTURE\.md` · § ## Intro$/m, 'a base line above the removal' );
    my ( $rc, $report ) = apply( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->eq_or_die( $rc,          RETURN_OK,           'applied' );
    $self->eq_or_die( $report->[0], 'removed: ## Intro', 'reported first' );
    $self->eq_or_die( AAPP::Tests::read_text('ARCH.md'), "# Arch\n## Modules\nnew modules\n### New Sub\nnew sub\n## Tail\ntail\n## Brand New\nadded\n", 'the section is gone with its subsections' );
    return 1;
}

sub test_removal_refused_when_changed
{
    my ($self) = @_;
    removing( $self, '- `ARCHITECTURE.md` · § ## Intro' );
    stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    my $edited = $ARCH =~ s/^intro$/intro, rewritten/mr;
    AAPP::Tests::write_text( 'ARCH.md', $edited );
    my ( $rc, undef, $r ) = apply( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->eq_or_die( $rc, RETURN_FAIL, 'refused' );
    $self->match_or_die( $r->{ret}[1], qr/'## Intro' changed in the file/, 'the section named' );
    $self->eq_or_die( AAPP::Tests::read_text('ARCH.md'), $edited, 'the file is left as it was' );
    return 1;
}

sub test_removal_absent_is_notice
{
    my ($self) = @_;
    removing( $self, '- `ARCHITECTURE.md` · § ## Intro' );
    stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    AAPP::Tests::write_text( 'ARCH.md', $ARCH =~ s/^## Intro\nintro\n//mr );
    my ( $rc, $report ) = apply( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->eq_or_die( $rc,          RETURN_OK,                'applied' );
    $self->eq_or_die( $report->[0], 'already gone: ## Intro', 'a section already gone is told' );
    return 1;
}

# Usage     : stamp_refused($self, $what, $pattern, @lines)
# Purpose   : Stamping a group plan with these '### Remove' lines refuses with the pattern, the plan unchanged.
# Returns   : 1
sub stamp_refused
{
    my ( $self, $what, $pattern, @lines ) = @_;
    removing( $self, @lines );
    my $before = AAPP::Tests::plan_text('group.md');
    my $r      = stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->eq_or_die( $r->{ret}[0], RETURN_FAIL, "$what: refused" );
    $self->match_or_die( $r->{ret}[1], $pattern, "$what: named" );
    $self->eq_or_die( AAPP::Tests::plan_text('group.md'), $before, "$what: nothing stamped" );
    return 1;
}

sub test_removal_of_missing_heading_refused
{
    my ($self) = @_;
    stamp_refused( $self, 'a missing heading', qr/'## Nowhere' is not in the file/, '- `ARCHITECTURE.md` · § ## Nowhere' );
    local $ARCH = $ARCH . "## 1. Twin\na\n## 🧪 Twin\nb\n";
    stamp_refused( $self, 'a heading held twice', qr/'## Twin' names more than one heading/, '- `ARCHITECTURE.md` · § ## Twin' );
    return 1;
}

sub test_removal_matched_by_name
{
    my ($self) = @_;
    local $ARCH = $ARCH . "## 🧪 4. Runner (`lib/x.pm`)\nrun\n### Deep\ndeep\n";
    removing( $self, '- `ARCHITECTURE.md` · § ## Runner (`lib/x.pm`)' );
    stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    my ( $rc, $report ) = apply( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->eq_or_die( $report->[0], 'removed: ## 🧪 4. Runner (`lib/x.pm`)', 'found by its name whatever its glyph and number' );
    stamp_refused( $self, 'another level', qr/'## Deep' is not in the file/, '- `ARCHITECTURE.md` · § ## Deep' );
    local $ARCH = $ARCH . "## Twin\na\n## 🧪 Twin\nb\n";
    removing( $self, '- `ARCHITECTURE.md` · § ## Twin' );
    stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    ( $rc, $report ) = apply( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->eq_or_die( $report->[0], 'removed: ## Twin', 'the exact heading line first' );
    return 1;
}

sub test_unreadable_removal_refused
{
    my ($self) = @_;
    stamp_refused( $self, 'an unknown file', qr/cannot read '- `CODEMAP\.md` · § ## Intro'/, '- `CODEMAP.md` · § ## Intro' );
    return 1;
}

sub test_rename_by_glyph_or_number
{
    my ($self) = @_;
    local $ARCH  = $ARCH . "## 2. Runner\nrun\n";
    local $GROUP = $GROUP =~ s/^## Brand New$/## 🔬 3. Runner/mr;
    removing( $self, '- `ARCHITECTURE.md` · § ## 2. Runner' );
    my $r = stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->eq_or_die( $r->{ret}[0], RETURN_OK, 'a new glyph or number is a rename, not the same heading', $r->{ret}[1] );
    my ( $rc, $report ) = apply( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->eq_or_die( join( '|', @{$report} ), 'removed: ## 2. Runner|replaced: ## Modules|added: ## 🔬 3. Runner', 'the removal first' );
    my $once = AAPP::Tests::read_text('ARCH.md');
    ( $rc, $report ) = apply( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->eq_or_die( join( '|', @{$report} ), 'already gone: ## 2. Runner|unchanged: ## Modules|unchanged: ## 🔬 3. Runner', 'applying again removes nothing new' );
    $self->eq_or_die( AAPP::Tests::read_text('ARCH.md'), $once, 'the file after applying again' );
    return 1;
}

sub test_removals_only_file_applied
{
    my ($self) = @_;
    removing( $self, '- `.agents/CODEMAP.md` · § ## A' );
    AAPP::Tests::write_text( 'MAP.md', "# Map\n## A\na\n## B\nb\n" );
    stamp( $self, '.agents/CODEMAP.md', 'MAP.md' );
    my ( $rc, $report ) = apply( $self, '.agents/CODEMAP.md', 'MAP.md' );
    $self->eq_or_die( join( '|', @{$report} ), 'removed: ## A', 'applied under No changes.' );
    $self->eq_or_die( AAPP::Tests::read_text('MAP.md'), "# Map\n## B\nb\n", 'the file' );
    return 1;
}

sub test_one_section_one_fate
{
    my ($self) = @_;
    stamp_refused( $self, 'taken over and removed', qr/'## Modules' is both taken over and removed/, '- `ARCHITECTURE.md` · § ## Modules' );
    stamp_refused( $self, 'a removal inside a taken-over section', qr/'### Old Sub' lies inside '## Modules'/, '- `ARCHITECTURE.md` · § ### Old Sub' );
    {
        local $GROUP = $GROUP =~ s/^## Modules$/### Old Sub/mr;
        stamp_refused( $self, 'a taken-over section inside a removed one', qr/'### Old Sub' lies inside '## Modules'/, '- `ARCHITECTURE.md` · § ## Modules' );
    }
    local $GROUP = $GROUP =~ s/^## Brand New$/### Old Sub/mr;
    stamp_refused( $self, 'a taken-over section inside another', qr/'### Old Sub' lies inside '## Modules'/ );
    return 1;
}

sub test_unparsed_base_line_restamped
{
    my ($self) = @_;
    files($self);
    AAPP::Tests::plan_hand_edit( 'group.md', $GROUP =~ s/^(````markdown\n## Modules)/<!-- aapp-base: 0000 -->\n$1/mr );
    stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    my @bases = grep {/aapp-base:/} split( /\n/, AAPP::Tests::plan_text('group.md') );
    $self->eq_or_die( scalar(@bases), 2, 'one base line per section' );
    $self->match_or_die( $bases[0], qr/^<!-- aapp-base: $COMMIT [0-9a-f]{64} -->$/, 'the unreadable one replaced' );
    return 1;
}

sub test_held_headings
{
    my ($self) = @_;
    removing( $self, '- `.agents/CODEMAP.md` · § ### 🧪 Runner', '- `ARCHITECTURE.md` · § ## 2. Intro' );
    require AAPP::GroupDocs;
    my ( $rc, $doc ) = AAPP::Doc::Head->plan_read('group.md');
    my @held = map {"$_->{file}|$_->{level}|$_->{name}"} AAPP::GroupDocs::held_sections($doc);
    $self->eq_or_die( join( ' / ', @held ), 'ARCHITECTURE.md|2|Modules / ARCHITECTURE.md|2|Brand New / .agents/CODEMAP.md|3|Runner / ARCHITECTURE.md|2|Intro', 'its sections and its removals, by file, level and name' );
    return 1;
}

sub test_refusal_names_command_by_status
{
    my ($self) = @_;
    my %want = (
        '⚡ In Development' => qr/run 'aapp group refresh P-9'\.$/,
        '🏁 Implemented'    => qr/run 'aapp group refresh P-9'\.$/,
        '🔷 Frozen'         => qr/'aapp plan commit P-9 "<what changed>"'.*Refining/,
        '🟣 Under Review'   => qr/'aapp plan commit P-9 "<what changed>"'\.$/,
    );
    foreach my $status ( sort keys %want ) {
        local $GROUP = $GROUP =~ s/^(?=<!-- AAPP-PROTOCOL)/* **Plan ID:** P-9\n* **Status:** $status\n/mr;
        files($self);
        my ( undef, undef, $r ) = apply( $self, 'ARCHITECTURE.md', 'ARCH.md' );
        my @lines = split( /\n/, $r->{ret}[1] );
        $self->eq_or_die( scalar(@lines), 2, "$status: one message per section without a base line" );
        $self->match_or_die( $lines[1], qr/'## Brand New' has no base line; run 'aapp plan commit P-9/, "$status: naming the command" );
        stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
        AAPP::Tests::write_text( 'ARCH.md', $ARCH =~ s/^old$/old, edited/mr );
        ( undef, undef, $r ) = apply( $self, 'ARCHITECTURE.md', 'ARCH.md' );
        $self->match_or_die( $r->{ret}[1], $want{$status}, "$status: the command that brings a stale section up to date" );
    }
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
