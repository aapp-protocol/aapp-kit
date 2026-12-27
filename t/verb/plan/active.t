package AAPP::T::Verb::Plan::Active;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/active.t
# Checks only: each reads the snapshot of A050 (t/actions/E2.pm; inventory .plans/pickup/salvage/active.md).

our %NEEDS = map { ( $_ => ['A050'] ) } qw(test_bind_then_show test_swap_exchanges_previous test_clear_empties_buffer test_refuses_unknown_plan
    test_refuses_plan_bound_in_other_worktree test_discovery_skips_plan_held_elsewhere);

# Usage     : my $r = call($self, 'bind')
# Purpose   : One named call of A050; 'all' holds stdout and stderr.
# Returns   : { exit, out, err, all }.
sub call
{
    my ( $self, $name ) = @_;
    my $r = $self->action('A050')->{results}{$name} // die AAPP::Tests::where() . ": A050 has no call '$name'\n";
    return { %{$r}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

# Usage     : my $f = facts($self)
# Purpose   : A050's facts.
# Returns   : The hash.
sub facts { my ($self) = @_; return $self->action('A050')->{facts}; }

sub test_bind_then_show
{
    my ($self) = @_;
    my $f    = facts($self);
    my $show = call( $self, 'show' )->{all};
    $self->eq_or_die( call( $self, 'bind' )->{exit}, 0, 'exit' );
    $self->eq_or_die( $f->{bound}, $f->{a}, 'the buffer' );
    $self->true_or_die( index( $show, "'$f->{a}'" ) >= 0,             'show names the plan', $show );
    $self->true_or_die( index( $show, '• src/path/to/file.ext' ) >= 0, 'and its Target Files' );
    return 1;
}

sub test_swap_exchanges_previous
{
    my ($self) = @_;
    my $f = facts($self);
    $self->eq_or_die( call( $self, 'swap' )->{exit}, 0, 'exit' );
    $self->eq_or_die( $f->{swap}{buffer}, $f->{a}, 'the first plan back' );
    $self->eq_or_die( $f->{swap}{prev},   $f->{b}, 'the second as previous' );
    return 1;
}

sub test_clear_empties_buffer
{
    my ($self) = @_;
    my $f = facts($self);
    $self->eq_or_die( call( $self, 'clear' )->{exit}, 0, 'exit' );
    $self->true_or_die( !defined $f->{clear}{buffer}, 'the buffer file removed' );
    $self->eq_or_die( $f->{clear}{prev}, $f->{a}, 'the value kept as previous' );
    return 1;
}

sub test_refuses_unknown_plan
{
    my ($self) = @_;
    my $f = facts($self);
    $self->eq_or_die( call( $self, 'unknown' )->{exit}, 1, 'exit' );
    $self->eq_or_die( $f->{unknown}, $f->{a}, 'the buffer unchanged' );
    return 1;
}

sub test_refuses_plan_bound_in_other_worktree
{
    my ($self) = @_;
    my $f = facts($self);
    my $r = call( $self, 'elsewhere' );
    $self->eq_or_die( $f->{elsewhere}{held}, 0, 'the linked worktree bound it' );
    $self->eq_or_die( $r->{exit}, 1, 'exit' );
    $self->true_or_die( $r->{all} =~ /bound|worktree/i, 'naming the worktree', $r->{all} );
    $self->true_or_die( !defined $f->{elsewhere}{buffer}, 'the buffer unchanged' );
    return 1;
}

sub test_discovery_skips_plan_held_elsewhere
{
    my ($self) = @_;
    my $f   = facts($self);
    my $out = call( $self, 'discover' )->{all};
    my $n   = $f->{a} =~ s/^P-//r;
    $self->true_or_die( index( $out, "P$n-" ) < 0, 'the held plan neither discovered nor offered', $out );
    return 1;
}

sub test_discovery_finds_implemented_plan
{
    my ($self) = @_;
    $self->fresh_repo('active-implemented');
    AAPP::Tests::plan_write( '.plans/current/P7-impl.md', AAPP::Tests::plan_fixture( 'Plan P-7: Impl', [ 'Plan ID' => 'P-7', Status => '🏁 Implemented', Base => 'main' ] ) );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture: P-7 implemented' );
    my $r   = $self->verb_call( 'plan', 'active' );
    my $out = AAPP::Tests::output_text($r);
    $self->eq_or_die( $r->{exit}, 0, 'exit', $out );
    $self->true_or_die( index( $out, "Active Plan Buffer: 'P-7'" ) >= 0 || index( $out, "Active Plan Buffer: 'P7-impl'" ) >= 0, 'a lone implemented plan is auto-discovered', $out );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
