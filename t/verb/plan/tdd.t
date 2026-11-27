package AAPP::T::Verb::Plan::Tdd;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/tdd.t
# Checks only: each reads the snapshot of its action (t/actions/E1.pm; inventory .plans/pickup/salvage/tdd.md).

our %NEEDS = (
    test_auto_scaffolds_new_slug => ['A020'],
    ( map { ( $_ => ['A022'] ) } qw(test_refuses_unknown_plan test_refuses_outside_repo) ),
    ( map { ( $_ => ['A021'] ) } qw(test_injects_tdd_sections test_refuses_already_injected test_injection_commit_accepted_while_refining) ),
    test_freeze_refuses_empty_tdd_sections         => ['A023'],
    test_freeze_refuses_mismatch                   => ['A024'],
    test_freeze_tolerates_unwritten_matching_tests => ['A025'],
    ( map { ( $_ => ['A107'] ) } qw(test_done_refuses_unticked_tests test_done_refuses_missing_test_file_on_disk test_done_refuses_untracked_test_file
          test_done_succeeds_and_records_ledger_badge) ),
);

# Usage     : refused_kept($self, 'unticked')
# Purpose   : A done of A107's TDD plan refused, the plan still in current/.
# Returns   : 1; dies on the first miss.
sub refused_kept
{
    my ( $self, $name, $why ) = @_;
    my $r = call( $self, 'A107', $name );
    $self->true_or_die( $r->{exit} != 0, "$name: refused", AAPP::Tests::output_text($r) );
    $self->true_or_die( index( AAPP::Tests::output_text($r), $why ) >= 0, "$name: $why", AAPP::Tests::output_text($r) );
    $self->true_or_die( $self->action('A107')->{facts}{$name}{current}, "$name: the plan kept" );
    return 1;
}

# Usage     : my $r = call($self, 'A021', 'first')
# Purpose   : One named call of an action.
# Returns   : { exit, out, err }.
sub call { my ( $self, $id, $name ) = @_; return $self->action($id)->{results}{$name} // die AAPP::Tests::where() . ": $id has no call '$name'\n"; }

# Usage     : check_sections($self, $text, $subject, $id)
# Purpose   : The plan holds both TDD headings and the last plans commit declares its failure tests.
# Returns   : 1; dies on the first miss.
sub check_sections
{
    my ( $self, $text, $subject, $id ) = @_;
    my $doc = AAPP::Doc::Plan->from_text( $text, undef );
    $self->true_or_die( $doc->sub_block( 'Implementation Steps', 'Required Tests' ),  'the Required Tests heading' );
    $self->true_or_die( $doc->sub_block( 'Blast Radius',         'Required Test Files' ), 'the Required Test Files heading' );
    $self->true_or_die( index( $subject, "plan(refine): declare failure tests for $id" ) >= 0, 'the commit subject', $subject );
    return 1;
}

sub test_auto_scaffolds_new_slug
{
    my ($self) = @_;
    my $f = $self->action('A020')->{facts};
    $self->eq_or_die( call( $self, 'A020', 'tdd' )->{exit}, 0, 'exit' );
    $self->true_or_die( $f->{file} ne '', 'a plan drafted' );
    return check_sections( $self, $f->{text}, $f->{subject}, $f->{id} );
}

sub test_refuses_unknown_plan
{
    my ($self) = @_;
    $self->eq_or_die( call( $self, 'A022', 'unknown' )->{exit}, 1, 'exit' );
    return 1;
}

sub test_tdd_refusal_names_tdd
{
    my ($self) = @_;
    $self->fresh_repo('tdd-refusal-names-tdd');
    AAPP::Tests::plan_write( '.plans/current/P1-frozen.md',
        AAPP::Tests::plan_fixture( 'Plan P-1: Frozen', [ 'Target Issue / Milestone' => 'none', 'Plan ID' => 'P-1', Status => '🔷 Frozen', Base => 'none' ] ) );
    my $r   = $self->verb_call( 'plan', 'tdd', 'P-1' );
    my $all = AAPP::Tests::output_text($r);
    $self->eq_or_die( $r->{exit}, 1, 'exit', $all );
    $self->match_or_die( $all, qr/plans take 'tdd'/, 'the refusal names tdd' );
    $self->true_or_die( $all !~ /can be frozen/, 'never "can be frozen"', $all );
    return 1;
}

sub test_refuses_outside_repo
{
    my ($self) = @_;
    $self->true_or_die( call( $self, 'A022', 'outside' )->{exit} != 0, 'refused outside a repository' );
    return 1;
}

sub test_injects_tdd_sections
{
    my ($self) = @_;
    my $f = $self->action('A021')->{facts};
    $self->eq_or_die( call( $self, 'A021', 'first' )->{exit}, 0, 'exit' );
    return check_sections( $self, $f->{text}, $f->{subject}, $f->{id} );
}

sub test_refuses_already_injected
{
    my ($self) = @_;
    $self->eq_or_die( call( $self, 'A021', 'again' )->{exit}, 1, 'exit' );
    $self->true_or_die( $self->action('A021')->{facts}{same}, 'the plan unchanged' );
    return 1;
}

sub test_injection_commit_accepted_while_refining
{
    my ($self) = @_;
    $self->eq_or_die( $self->action('A021')->{facts}{porcelain}, '', 'the plans worktree clean' );
    return 1;
}

sub test_freeze_refuses_empty_tdd_sections
{
    my ($self) = @_;
    my $r = call( $self, 'A023', 'freeze' );
    $self->true_or_die( $r->{exit} != 0, 'refused' );
    $self->true_or_die( index( AAPP::Tests::output_text($r), 'declares no test files' ) >= 0, 'for the empty sections', AAPP::Tests::output_text($r) );
    return 1;
}

sub test_freeze_refuses_mismatch
{
    my ($self) = @_;
    my $r = call( $self, 'A024', 'freeze' );
    $self->true_or_die( $r->{exit} != 0, 'refused' );
    $self->true_or_die( index( AAPP::Tests::output_text($r), "§3 names test file 'tests/test_x.sh', which §4" ) >= 0, 'for the mismatch', AAPP::Tests::output_text($r) );
    return 1;
}

sub test_freeze_tolerates_unwritten_matching_tests
{
    my ($self) = @_;
    my $r = call( $self, 'A025', 'freeze' );
    $self->true_or_die( $r->{exit} == 0, 'exit 0', AAPP::Tests::output_text($r) );
    $self->true_or_die( index( $self->action('A025')->{facts}{text}, '🔷 Frozen' ) >= 0, 'frozen' );
    return 1;
}

sub test_done_refuses_unticked_tests { my ($self) = @_; return refused_kept( $self, 'unticked', 'unticked test assertions' ); }

sub test_done_refuses_missing_test_file_on_disk { my ($self) = @_; return refused_kept( $self, 'missing', 'is missing from disk' ); }

sub test_done_refuses_untracked_test_file { my ($self) = @_; return refused_kept( $self, 'untracked', 'is not tracked in Git' ); }

sub test_done_succeeds_and_records_ledger_badge
{
    my ($self) = @_;
    my $r = call( $self, 'A107', 'tdd' );
    my $f = $self->action('A107')->{facts}{tdd};
    $self->true_or_die( $r->{exit} == 0, 'exit 0', AAPP::Tests::output_text($r) );
    $self->true_or_die( $f->{archived}, 'archived' );
    $self->true_or_die( index( $f->{row} // '', 'tdd (1/1)' ) >= 0, 'the tdd badge', $f->{row} );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
