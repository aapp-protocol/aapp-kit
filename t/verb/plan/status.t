package AAPP::T::Verb::Plan::Status;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/status.t
# Checks only: each reads the snapshot of A002 (t/actions/E0.pm; inventory .plans/pickup/salvage/plan-status.md).

our %NEEDS = map { ( $_ => ['A002'] ) } qw(test_overview_buckets_by_status test_single_plan_lists_targets test_refuses_unknown_plan
    test_plan_status_lists_requests);

# Usage     : my $r = run($self, 'overview')
# Purpose   : One `plan status` call of A002; 'all' holds stdout and stderr.
# Returns   : { exit, out, err, all }.
sub run
{
    my ( $self, $name ) = @_;
    my $r = $self->action('A002')->{results}{$name} // die AAPP::Tests::where() . ": A002 has no call '$name'\n";
    return { %{$r}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

# Usage     : my $yes = has($text, $part)
# Purpose   : Whether the text holds the part literally.
# Returns   : 1 or ''.
sub has { my ( $text, $part ) = @_; return index( $text, $part ) >= 0 ? 1 : ''; }

sub test_overview_buckets_by_status
{
    my ($self) = @_;
    my $r = run( $self, 'overview' );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->true_or_die( has( $r->{all}, '🔷 Frozen Backlog : 1' ), 'one frozen', $r->{all} );
    $self->true_or_die( has( $r->{all}, '🟣 Incubator      : 1' ), 'one incubating' );
    $self->true_or_die( has( $r->{all}, '⚡ In Development : 0' ), 'none in development' );
    return 1;
}

sub test_single_plan_lists_targets
{
    my ($self) = @_;
    my $r = run( $self, 'detail' );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->true_or_die( has( $r->{all}, '• src/path/to/file.ext' ),     'the first target', $r->{all} );
    $self->true_or_die( has( $r->{all}, '• src/path/to/new_file.ext' ), 'the second target' );
    $self->true_or_die( !has( $r->{all}, 'backticked path' ), 'no blockquote prose' );
    return 1;
}

sub test_refuses_unknown_plan
{
    my ($self) = @_;
    $self->eq_or_die( run( $self, 'unknown' )->{exit}, 1, 'exit' );
    return 1;
}

sub test_plan_status_lists_requests
{
    my ($self) = @_;
    my $out = run( $self, 'group' )->{all};
    $self->true_or_die( has( $out, 'Requests:' ), 'a Requests heading', $out );
    $self->true_or_die( has( $out, '• R1 2026-10-17 · P-9 · `src/a.sh` · needs a · b — pending' ), 'R1 with its state' );
    $self->true_or_die( has( $out, '• R2 2026-10-17 · P-9 · § Lifecycle · text — applied' ),      'R2 with its state' );
    $self->true_or_die( has( $out, 'Decisions:' ),                    'a Decisions heading' );
    $self->true_or_die( has( $out, '• D1 2026-10-17 · § Lifecycle' ), 'D1' );
    my $dev = run( $self, 'deviating' )->{all};
    $self->true_or_die( has( $dev, 'Deviations:' ), 'a plan lists its deviations', $dev );
    $self->true_or_die( has( $dev, '• DEV-1 2026-10-18 · `src/b.sh` · kept the old reader' ), 'DEV-1' );
    return 1;
}

sub test_status_unreadable_header_refused
{
    my ($self) = @_;
    $self->fresh_repo('status-unreadable-header');
    AAPP::Tests::write_text( '.plans/current/P7-stray.md', "69\n# Plan P-7: Stray\n* **Plan ID:** P-7\n* **Status:** 🟣 Under Review\n" );
    my $r   = $self->verb_call( 'plan', 'status', 'P-7' );
    my $all = ( $r->{out} // '' ) . ( $r->{err} // '' );
    $self->eq_or_die( $r->{exit}, 1, 'exit', $all );
    $self->match_or_die( $all, qr/header of P7-stray\.md is unreadable/, 'the header named' );
    $self->true_or_die( $all !~ /Status      :/, 'no empty report printed', $all );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
