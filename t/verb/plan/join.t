package AAPP::T::Verb::Plan::Join;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd             ();
use File::Path      ();
use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/join.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    my @plan = ( 'Target Issue / Milestone' => 'none' );
    AAPP::Tests::plan_write( '.plans/current/P1-solo.md',
        AAPP::Tests::plan_fixture( 'Plan P-1: Solo Plan', [ @plan, 'Plan ID' => 'P-1', Status => '📝 Refining', Base => 'none' ] ) );
    AAPP::Tests::plan_write( '.plans/current/P2-started.md',
        AAPP::Tests::plan_fixture( 'Plan P-2: Started', [ @plan, 'Plan ID' => 'P-2', Status => '⚡ In Development', Base => 'none', Group => 'none' ] ) );
    AAPP::Tests::plan_write( '.plans/current/P10-group.md',
        AAPP::Tests::plan_fixture( 'Group Plan P-10: Group', [ 'Plan ID' => 'P-10', Status => '⚡ In Development', Base => 'none', Members => 'none' ], ['## 📋 Amendments Ledger'] ) );
    AAPP::Tests::plan_write( '.plans/current/P11-other-group.md',
        AAPP::Tests::plan_fixture( 'Group Plan P-11: Other Group', [ 'Plan ID' => 'P-11', Status => '📝 Refining', Base => 'none', Members => 'none' ] ) );
    $self->git_or_die(
        'stage seed',
        AAPP::Git::Index::stage( [ 'current/P1-solo.md', 'current/P2-started.md', 'current/P10-group.md', 'current/P11-other-group.md' ], { dir => '.plans' } )
    );
    $self->git_or_die( 'commit seed', AAPP::Git::Index::commit( 'plan(draft): seed join fixture', { dir => '.plans', hooks => 0 } ) );
    return 1;
}

sub test_join_refusals
{
    my ($self) = @_;
    foreach my $args ( [ 'join', 'P-1' ], [ 'join', 'P-10', 'P-11' ], [ 'join', 'P-2', 'P-10' ] ) {
        my $r = $self->verb_call( 'plan', @$args );
        $self->true_or_die( $r->{exit} != 0, "join @$args refused" );
    }
    my $strict = $self->verb_call( { config => { 'aapp.governance' => 'strict' } }, 'plan', 'join', 'P-1', 'P-10' );
    $self->true_or_die( $strict->{exit} != 0, 'strict join into in-dev group requires why' );
    return 1;
}

sub test_join_updates_group_and_strict_why
{
    my ($self) = @_;
    my $r = $self->verb_call( { config => { 'aapp.governance' => 'strict' } }, 'plan', 'join', 'P-1', 'P-10', 'why', 'needed in group' );
    $self->eq_or_die( $r->{exit}, 0, 'join succeeds: ' . $r->{err} );
    $self->eq_or_die( AAPP::Tests::plan_value( '.plans/current/P1-solo.md', 'Group' ), 'P-10', 'plan Group set' );
    $self->eq_or_die( AAPP::Tests::plan_value( '.plans/current/P10-group.md', 'Members' ), 'P-1', 'group Members lists P-1' );
    my @ledger = AAPP::Doc::Plan->plan_read('.plans/current/P10-group.md')->section_lines('Amendments Ledger');
    my ($join) = grep { index( $_, 'new member P-1' ) >= 0 } @ledger;
    $self->true_or_die( defined $join && ( AAPP::Doc::Plan::request_parse($join) // {} )->{state} eq 'applied', 'join recorded in ledger' );

    my ( undef, $before ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $noop = $self->verb_call( 'plan', 'join', 'P-1', 'P-10' );
    $self->eq_or_die( $noop->{exit}, 0, 'duplicate join is exit 0' );
    my ( undef, $after ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $after, $before, 'duplicate join creates no commit' );
    return 1;
}

sub test_join_pre_start_blocked_allowed
{
    my ($self) = @_;
    my $pf = '.plans/current/P1-solo.md';
    AAPP::Tests::plan_set( $pf, 'Status', '🟥 BLOCKED' );
    AAPP::Tests::plan_change( $pf, sub { return $_[0]->set_field( 'Blocked On', '#10 (was 🟣 Under Review)' ); } );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'block P-1 pre-start' );
    my $ok = $self->verb_call( { config => { 'aapp.governance' => 'lax' } }, 'plan', 'join', 'P-1', 'P-10' );
    $self->eq_or_die( $ok->{exit}, 0, 'pre-start blocked plan can join: ' . $ok->{err} );

    AAPP::Tests::plan_change( $pf, sub { return $_[0]->set_field( 'Blocked On', '#10 (was ⚡ In Development)' ); } );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'block P-1 halted' );
    my $bad = $self->verb_call( 'plan', 'join', 'P-1', 'none' );
    $self->true_or_die( $bad->{exit} != 0, 'halted (was ⚡) blocked plan refused by join' );
    return 1;
}

sub test_strict_join_reports_r_num
{
    my ($self) = @_;
    my $kept    = Cwd::getcwd() . '/.git/join-post.json';
    my $handler = "$self->{scratch}/join-post.sh";
    AAPP::Tests::write_text( $handler, "#!/bin/sh\ncat > '$kept'\n" );
    chmod( 0755, $handler ) or die "cannot chmod $handler: $!\n";
    my $out = $self->verb_call( 'hook-hash', $handler, 'post-refine', '10', 'notify' )->{out};
    File::Path::make_path('.agents/skills/aapp-hooks');
    AAPP::Tests::write_text( '.agents/skills/aapp-hooks/registry.tsv', join( '', map {"$_\n"} grep {/^post-refine\t/} split( /\n/, $out ) ) );
    my $r = $self->verb_call( { config => { 'aapp.governance' => 'strict' } }, 'plan', 'join', 'P-1', 'P-10', 'why', 'for the payload' );
    $self->eq_or_die( $r->{exit}, 0, 'join succeeds', $r->{out} . $r->{err} );
    my @ledger = AAPP::Doc::Plan->plan_read('.plans/current/P10-group.md')->section_lines('Amendments Ledger');
    my ($line) = grep { index( $_, 'new member P-1' ) >= 0 } @ledger;
    my $n       = ( AAPP::Doc::Plan::request_parse( $line // '' ) // {} )->{n} // 0;
    my $payload = AAPP::Tests::read_text($kept);
    $self->true_or_die( $n > 0, 'the join wrote its R-line', join( "\n", @ledger ) );
    $self->true_or_die( AAPP::Tests::json_holds( $payload, qq{"r_num": "R$n"} ),           'post-refine names the R-line', $payload );
    $self->true_or_die( AAPP::Tests::json_holds( $payload, '"why": "for the payload"' ), 'and its why',                  $payload );
    $self->true_or_die( AAPP::Tests::json_holds( $payload, '"kind": "group"' ),          'kind group',                   $payload );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
