package AAPP::T::Verb::Plan::Freeze;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/freeze.md. Run alone: perl -Ilib t/verb/plan/freeze.t
# Checks only: each reads the snapshot of its action (t/actions/E1.pm; inventory .plans/pickup/salvage/freeze.md).

our %NEEDS = (
    ( map { ( $_ => ['A037'] ) } qw(test_refuses_unresolved_questions test_refuses_without_target_files test_refuses_unknown_plan
          test_freeze_refuses_bad_changelog_declaration test_refuses_uncommitted_plan_edits test_refuses_plan_out_of_order) ),
    ( map { ( $_ => ['A038'] ) } qw(test_freezes_and_commits test_refuses_non_incubator_plan test_human_freeze_commits_in_lax
          test_freeze_accepts_valid_changelog_declaration) ),
    test_commit_failure_is_loud                            => ['A039'],
    test_group_freeze_refuses_missing_architecture_section => ['A041'],
);

# Usage     : my $r = call($self, 'A037', 'no_targets')
# Purpose   : One named call of an action; 'all' holds stdout and stderr.
# Returns   : { exit, out, err, all }.
sub call
{
    my ( $self, $id, $name ) = @_;
    my $r = $self->action($id)->{results}{$name} // die AAPP::Tests::where() . ": $id has no call '$name'\n";
    return { %{$r}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

# Usage     : refused_unchanged($self, 'A037', 'no_targets')
# Purpose   : A freeze case refused with exit 1 and its plan left as it was.
# Returns   : 1; dies on the first miss.
sub refused_unchanged
{
    my ( $self, $id, $name ) = @_;
    my $r = call( $self, $id, $name );
    $self->true_or_die( $r->{exit} == 1, "$name: exit 1", $r->{all} );
    $self->true_or_die( $self->action($id)->{facts}{$name}{same}, "$name: the plan unchanged" );
    return 1;
}

# Usage     : frozen($self, 'A038', 'ready')
# Purpose   : A freeze case that succeeded: exit 0 and the plan Frozen.
# Returns   : 1; dies on the first miss.
sub frozen
{
    my ( $self, $id, $name ) = @_;
    my $r = call( $self, $id, $name );
    $self->true_or_die( $r->{exit} == 0, "$name: exit 0", $r->{all} );
    $self->true_or_die( index( $self->action($id)->{facts}{$name}{status}, '🔷 Frozen' ) >= 0, "$name: frozen" );
    return 1;
}

sub test_freezes_and_commits
{
    my ($self) = @_;
    my $f = $self->action('A038')->{facts};
    frozen( $self, 'A038', 'ready' );
    $self->true_or_die( index( $f->{ready}{text}, 'Plan locked and frozen into 🔷 Frozen via freeze.' ) >= 0, 'the changelog line' );
    $self->eq_or_die( $f->{subject},   "plan(freeze): lock blast radius and greenlight $f->{ready}{id}", 'the commit subject' );
    $self->eq_or_die( $f->{porcelain}, '', 'committed' );
    return 1;
}

sub test_refuses_unresolved_questions
{
    my ($self) = @_;
    refused_unchanged( $self, 'A037', 'open_questions' );
    $self->true_or_die( index( call( $self, 'A037', 'open_questions' )->{all}, 'unresolved open questions' ) >= 0, 'for the open question' );
    return 1;
}

sub test_refuses_without_target_files
{
    my ($self) = @_;
    refused_unchanged( $self, 'A037', 'no_targets' );
    $self->true_or_die( index( call( $self, 'A037', 'no_targets' )->{all}, 'declares no Target Files' ) >= 0, 'for the empty Target Files' );
    return 1;
}

sub test_refuses_unknown_plan
{
    my ($self) = @_;
    $self->eq_or_die( call( $self, 'A037', 'unknown' )->{exit}, 1, 'exit' );
    return 1;
}

sub test_refuses_non_incubator_plan
{
    my ($self) = @_;
    $self->eq_or_die( call( $self, 'A038', 'again' )->{exit}, 1, 'exit' );
    $self->true_or_die( $self->action('A038')->{facts}{again_same}, 'the plan unchanged' );
    return 1;
}

sub test_commit_failure_is_loud
{
    my ($self) = @_;
    my $r = call( $self, 'A039', 'freeze' );
    $self->true_or_die( $r->{exit} != 0, 'exit non-zero' );
    $self->true_or_die( $r->{all} =~ /refusing|failed|error/i, 'says why', $r->{all} );
    return 1;
}

sub test_human_freeze_commits_in_lax
{
    my ($self) = @_;
    $self->eq_or_die( $self->action('A038')->{facts}{ai}, 'lax', 'aiAttribution' );
    return frozen( $self, 'A038', 'ready' );
}

sub test_freeze_refuses_bad_changelog_declaration
{
    my ($self) = @_;
    my $f = $self->action('A037')->{facts};
    foreach my $name (qw(cl_missing cl_bad cl_long)) {
        $self->eq_or_die( call( $self, 'A037', $name )->{exit}, 1, "$name: exit" );
        $self->true_or_die( index( $f->{$name}{status}, 'Frozen' ) < 0, "$name: not frozen" );
    }
    return 1;
}

sub test_freeze_accepts_valid_changelog_declaration { my ($self) = @_; return frozen( $self, 'A038', 'cl_ok' ); }

sub test_refuses_plan_out_of_order
{
    my ($self) = @_;
    refused_unchanged( $self, 'A037', 'out_of_order' );
    $self->match_or_die( call( $self, 'A037', 'out_of_order' )->{all}, qr/'Technical Blueprint' carries the number 5, not 2/, 'names the misnumbered section' );
    return 1;
}

sub test_refuses_uncommitted_plan_edits
{
    my ($self) = @_;
    my $f = $self->action('A037')->{facts}{uncommitted};
    refused_unchanged( $self, 'A037', 'uncommitted' );
    $self->true_or_die( call( $self, 'A037', 'uncommitted' )->{all} =~ /aapp (?:refine|plan commit)/, 'names the commit verb' );
    $self->true_or_die( $f->{head_same}, 'nothing committed' );
    $self->true_or_die( index( $f->{status}, 'Frozen' ) < 0, 'not frozen' );
    return 1;
}

sub test_group_freeze_refuses_missing_architecture_section
{
    my ($self) = @_;
    my $without = call( $self, 'A041', 'without' );
    $self->true_or_die( $without->{exit} != 0, 'without the section: refused' );
    $self->true_or_die( index( $without->{all}, 'Architecture & Codemap' ) >= 0, 'naming the section', $without->{all} );
    my $with = call( $self, 'A041', 'with' );
    $self->true_or_die( $with->{exit} == 0, 'with No changes.: exit 0', $with->{all} );
    $self->true_or_die( index( $self->action('A041')->{facts}{status}, '🔷 Frozen' ) >= 0, 'frozen' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
