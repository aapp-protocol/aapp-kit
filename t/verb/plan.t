package AAPP::T::Verb::Plan;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan.t
# Checks only: each reads the snapshot of A003 (t/actions/E0.pm). The words are in t/verb/plan/.
# Classes (P-159): test_prints_switchboard TEXT; test_changes_nothing TEXT + git state.

our %NEEDS = map { ( $_ => ['A003'] ) } qw(test_prints_switchboard test_changes_nothing test_plan_unknown_id_refused);

# Usage     : my $r = call($self, 'switchboard')
# Purpose   : One named call of A003; 'all' holds stdout and stderr.
# Returns   : { exit, out, err, all }.
sub call
{
    my ( $self, $name ) = @_;
    my $r = $self->action('A003')->{results}{$name} // die AAPP::Tests::where() . ": A003 has no call '$name'\n";
    return { %{$r}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

sub test_prints_switchboard
{
    my ($self) = @_;
    my $r = call( $self, 'switchboard' );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->true_or_die( $r->{all} =~ /aapp plan status/, 'names plan status', $r->{all} );
    return 1;
}

sub test_plan_unknown_id_refused
{
    my ($self) = @_;
    my $r = call( $self, 'unknown' );
    $self->eq_or_die( $r->{exit}, 1, 'exit', $r->{all} );
    $self->match_or_die( $r->{all}, qr/No plan 'P-999'/, 'the refusal names the id' );
    $self->true_or_die( $r->{all} !~ /To inspect plan status|Planning Switchboard/, 'no hints printed', $r->{all} );
    $self->eq_or_die( $self->action('A003')->{facts}{same}, 1, 'nothing changed' );
    return 1;
}

sub test_changes_nothing
{
    my ($self) = @_;
    my $r = call( $self, 'query' );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->eq_or_die( $self->action('A003')->{facts}{same}, 1, 'the trees and the plans worktree are unchanged' );
    return 1;
}

sub test_plan_status_short_form_gone
{
    my ($self) = @_;
    $self->fresh_repo('plan-status-gone');
    my $gone = $self->run_aapp('plan-status');
    $self->eq_or_die( $gone->{exit}, 1, 'aapp plan-status is refused' );
    $self->match_or_die( ( $gone->{out} // '' ) . ( $gone->{err} // '' ), qr/Unknown command 'plan-status'/, 'as an unknown command' );
    my $kept = $self->run_aapp( 'plan', 'status' );
    $self->eq_or_die( $kept->{exit}, 0, 'aapp plan status runs', ( $kept->{out} // '' ) . ( $kept->{err} // '' ) );
    my $alias = $self->run_aapp( 'draft', 'through-the-alias' );
    $self->eq_or_die( $alias->{exit}, 0, 'aapp draft runs plan draft through lib/aliases.tsv', ( $alias->{out} // '' ) . ( $alias->{err} // '' ) );
    $self->true_or_die( scalar( glob('.plans/current/P*-through-the-alias.md') ), 'the plan drafted' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
