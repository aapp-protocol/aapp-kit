package AAPP::T::Verb::Plan::ConflictCheck;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/conflict-check.t
# Checks only: each reads the snapshot of A042 (t/actions/E1.pm; inventory .plans/pickup/salvage/conflict.md).

our %NEEDS = map { ( $_ => ['A042'] ) } qw(test_conflict_check_disjoint_plans_exit_zero test_conflict_check_overlapping_plans_exit_one_and_names_target
    test_conflict_check_exempts_shared_docs test_conflict_check_many_plans_and_group_expands test_conflict_check_needs_two
    test_conflict_check_matches_patterns);

# Usage     : my $r = call($self, 'disjoint')
# Purpose   : One named call of A042; 'all' holds stdout and stderr.
# Returns   : { exit, out, err, all }.
sub call
{
    my ( $self, $name ) = @_;
    my $r = $self->action('A042')->{results}{$name} // die AAPP::Tests::where() . ": A042 has no call '$name'\n";
    return { %{$r}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

# Usage     : my $id = id($self, 'a')
# Purpose   : A042's plan by its letter.
# Returns   : The Plan ID.
sub id { my ( $self, $key ) = @_; return $self->action('A042')->{facts}{id}{$key}; }

# Usage     : my $yes = has($text, $part)
# Purpose   : Whether the text holds the part literally.
# Returns   : 1 or ''.
sub has { my ( $text, $part ) = @_; return index( $text, $part ) >= 0 ? 1 : ''; }

sub test_conflict_check_disjoint_plans_exit_zero
{
    my ($self) = @_;
    my $r = call( $self, 'disjoint' );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->true_or_die( $r->{all} =~ /disjoint/i, 'disjoint', $r->{all} );
    return 1;
}

sub test_conflict_check_overlapping_plans_exit_one_and_names_target
{
    my ($self) = @_;
    my $r = call( $self, 'overlap' );
    $self->eq_or_die( $r->{exit}, 1, 'exit' );
    $self->true_or_die( has( $r->{all}, 'src/cf-a.sh' ) && has( $r->{all}, id( $self, 'a' ) ) && has( $r->{all}, id( $self, 'c' ) ), 'the file and both plans', $r->{all} );
    return 1;
}

sub test_conflict_check_exempts_shared_docs
{
    my ($self) = @_;
    my $r = call( $self, 'shared' );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->true_or_die( has( $r->{all}, 'Shared Doc' ) && has( $r->{all}, 'CHANGELOG.md' ), 'the shared doc noted', $r->{all} );
    return 1;
}

sub test_conflict_check_many_plans_and_group_expands
{
    my ($self) = @_;
    my $many = call( $self, 'many' );
    $self->eq_or_die( $many->{exit}, 1, 'three plans: exit' );
    $self->true_or_die( has( $many->{all}, 'src/cf-a.sh' ), 'the collision named', $many->{all} );
    my $group = call( $self, 'group' );
    $self->eq_or_die( $group->{exit}, 0, 'a group: exit' );
    $self->true_or_die( has( $group->{all}, id( $self, 'm1' ) ) && has( $group->{all}, id( $self, 'm2' ) ), 'its members checked', $group->{all} );
    return 1;
}

sub test_conflict_check_matches_patterns
{
    my ($self) = @_;
    foreach my $case ( [ 'pattern_path', 'src/cg/a.sh' ], [ 'folder_path', 'src/cg/a.sh' ], [ 'pattern_pattern', 'src/cg/*.sh' ] ) {
        my ( $name, $named ) = @{$case};
        my $r = call( $self, $name );
        $self->eq_or_die( $r->{exit}, 1, "$name: exit" );
        $self->true_or_die( has( $r->{all}, ": $named" ), "$name: names $named", $r->{all} );
    }
    my $r = call( $self, 'pattern_disjoint' );
    $self->eq_or_die( $r->{exit}, 0, 'two patterns no path can both match: exit', $r->{all} );
    return 1;
}

sub test_conflict_check_needs_two
{
    my ($self) = @_;
    my $group = call( $self, 'group' );
    $self->eq_or_die( $group->{exit}, 0, 'one group id with two members is checked', $group->{all} );
    $self->fresh_repo('conflict-check-needs-two');
    AAPP::Tests::plan_write( '.plans/current/P1-alone.md', AAPP::Tests::plan_fixture( 'Plan P-1: Alone', [ 'Plan ID' => 'P-1', Status => '🟣 Under Review' ] ) );
    my $one = $self->verb_call( 'plan', 'conflict-check', 'P-1' );
    my $all = AAPP::Tests::output_text($one);
    $self->eq_or_die( $one->{exit}, 1, 'one plain plan id: exit', $all );
    $self->match_or_die( $all, qr/needs two or more plans/, 'refused with needs two or more plans' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
