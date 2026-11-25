package AAPP::T::Core::GroupDocs;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/group_docs.md. Run alone: prove -l t/core/group_docs.t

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
# Purpose   : AAPP::GroupDocs::group_docs_stamp on the test's group plan.
# Returns   : { exit, out, err, ret }: ret->[0] the return number.
sub stamp
{
    my ( $self, $key, $doc ) = @_;
    return $self->lib_call( 'group_docs', 'group_docs_stamp', 'group.md', $key, $doc );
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
    $self->eq_or_die( $bases[0], "<!-- aapp-base: $sum -->", 'the replacing fence carries the section checksum' );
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
    $self->match_or_die( $r->{err}, qr/## Modules/, 'the refusal names the section' );
    $self->match_or_die( $r->{err}, qr/'aapp amend decision \S* *<n> "<reason>"'/, 'the refusal names aapp amend decision (the fixture group has no id)' );
    $self->true_or_die( index( $r->{err}, 'aapp plan amend' ) < 0, 'and no old form', $r->{err} );

    files($self);
    stamp( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    AAPP::Tests::write_text( 'ARCH.md', AAPP::Tests::read_text('ARCH.md') . "## Brand New\nsomeone else\n" );
    $before = AAPP::Tests::read_text('ARCH.md');
    ( $rc, undef, $r ) = apply( $self, 'ARCHITECTURE.md', 'ARCH.md' );
    $self->true_or_die( $rc != RETURN_OK, 'an added heading someone else wrote is refused' );
    $self->eq_or_die( AAPP::Tests::read_text('ARCH.md'), $before, 'the file is left as it was' );
    $self->match_or_die( $r->{err}, qr/## Brand New/, 'the refusal names the heading' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
