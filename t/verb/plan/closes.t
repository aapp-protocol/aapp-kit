package AAPP::T::Verb::Plan::Closes;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/closes.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    AAPP::Tests::write_text(
        '.plans/ISSUES.md',
        "| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |\n"
      . "| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |\n"
      . "| #1 | High | CORE | 2026-11-15 | `lib/x.pm` | target issue | [P-1](current/P1-demo.md) | 🔵 Planned |\n"
      . "| #2 | Medium | CORE | 2026-11-15 | `lib/y.pm` | secondary issue | — | 🟠 Incubated |\n"
    );
    AAPP::Tests::write_text(
        '.plans/current/P1-demo.md',
        "# Plan P-1: Demo\n* **Target Issue / Milestone:** #1\n* **Plan ID:** P-1\n* **Status:** ⚡ In Development\n* **Base:** none\n"
    );
    $self->git_or_die( 'stage seed',  AAPP::Git::Index::stage( [ 'ISSUES.md', 'current/P1-demo.md' ], { dir => '.plans' } ) );
    $self->git_or_die( 'commit seed', AAPP::Git::Index::commit( 'plan(draft): seed closes fixture', { dir => '.plans', hooks => 0 } ) );
    return 1;
}

sub test_closes_refusals
{
    my ($self) = @_;
    foreach my $args ( [ 'closes', 'add', 'P-1' ], [ 'closes', 'add', 'P-1', '1' ], [ 'closes', 'add', 'P-1', '999' ], [ 'closes', 'remove', 'P-1', '2' ] ) {
        my $r = $self->verb_call( 'plan', @$args );
        $self->true_or_die( $r->{exit} != 0, "closes @$args refused" );
    }
    return 1;
}

sub test_closes_add_and_remove_without_owner_block
{
    my ($self) = @_;
    my $add = $self->verb_call( 'plan', 'closes', 'add', 'P-1', '2' );
    $self->eq_or_die( $add->{exit}, 0, 'closes add succeeds from main checkout: ' . $add->{err} );
    my $text = AAPP::Tests::read_text('.plans/current/P1-demo.md');
    $self->match_or_die( $text, qr/\*\*Also Closes:\*\*\s+#2/, 'Also Closes lists #2' );

    my $rem = $self->verb_call( 'plan', 'closes', 'remove', 'P-1', '2' );
    $self->eq_or_die( $rem->{exit}, 0, 'closes remove succeeds: ' . $rem->{err} );
    $text = AAPP::Tests::read_text('.plans/current/P1-demo.md');
    $self->true_or_die( $text !~ /#2/, 'Also Closes no longer lists #2' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
