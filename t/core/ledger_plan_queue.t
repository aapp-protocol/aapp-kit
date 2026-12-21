package AAPP::T::Core::LedgerPlanQueue;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Ledger::PlanQueue ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/ledger_plan_queue.md. Run alone:
# prove -l t/core/ledger_plan_queue.t
# The fixture copies the kit's own plans queue (its head, the Queued levels, the Corrections section),
# with lines as `aapp plan queue` writes them; literal expectations on purpose.

our $QUEUE = <<'END';
# 🗺️ Plans Queue

> **Role:** The order in which plans are taken up.
>
> **Rule for Agents:** Never queue a plan yourself: the order is the person's call. Read it with `aapp status`.

---

## 📋 Queued
### 🔺 Top
- `P-20` Ledger Switch (queued 2026-12-01)
### Normal
- `P-12` Plan Ledgers (queued 2026-12-02)
- `P-14` Issue Ledgers (queued 2026-12-03)
### Low

## 🔧 Corrections
- `P-152` C1 · by `P-210`
END

# Usage     : my $file = scratch_queue($self [, $text])
# Purpose   : A plans queue in the test's scratch folder, for reads.
# Returns   : Its path.
sub scratch_queue
{
    my ( $self, $text ) = @_;
    my $file = "$self->{scratch}/plans_road_map.md";
    AAPP::Tests::write_text( $file, $text // $QUEUE );
    return $file;
}

# Usage     : my $file = project_queue($self)
# Purpose   : An initialised project (hooks off) whose .plans holds the queue fixture, committed.
# Returns   : Its path, relative to the project.
sub project_queue
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    $self->hookless('.plans');
    my $file = '.plans/plans_road_map.md';
    AAPP::Tests::write_text( $file, $QUEUE );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', 'plans_road_map.md' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'test: plans queue' );
    return $file;
}

# Usage     : my $why = died(sub { ... })
# Purpose   : What a call died with.
# Returns   : The message, or '' when it did not die.
sub died
{
    my ($code) = @_;
    return eval { $code->(); 1 } ? '' : $@;
}

# Usage     : my $text = board($file)
# Purpose   : The queue as one comparable line: level:id each, in board order.
# Returns   : The text.
sub board
{
    my ($file) = @_;
    return join( ' ', map {"$_->{level}:$_->{id}"} AAPP::Ledger::PlanQueue::entries($file) );
}

sub test_lines
{
    my ($self) = @_;
    my $e = AAPP::Ledger::PlanQueue::line_parse('- `P-12` Plan Ledgers (queued 2026-12-02)');
    $self->eq_or_die( "$e->{id}|$e->{title}|$e->{date}", 'P-12|Plan Ledgers|2026-12-02', 'a line parsed into its fields' );
    $self->eq_or_die( AAPP::Ledger::PlanQueue::line_render($e), $e->{line}, 'render gives back the line' );
    my $t = AAPP::Ledger::PlanQueue::line_parse('- `P-7` A (queued) title (queued 2026-11-01)');
    $self->eq_or_die( "$t->{title}|$t->{date}", 'A (queued) title|2026-11-01', 'the date is the last "(queued …)"' );
    my $n = AAPP::Ledger::PlanQueue::line_parse('- `P-8` No date');
    $self->eq_or_die( "$n->{title}|$n->{date}", 'No date|', 'a line without a date' );
    $self->match_or_die( died( sub { AAPP::Ledger::PlanQueue::line_parse('- P-8 no backticks') } ), qr/^AAPP: malformed plans queue line/, 'a line naming no plan id: refused' );
    $self->match_or_die( died( sub { AAPP::Ledger::PlanQueue::line_parse('- `#310` an issue') } ), qr/^AAPP: malformed plans queue line/, 'an issue line: refused' );
    return 1;
}

sub test_entries
{
    my ($self) = @_;
    my $file = scratch_queue($self);
    $self->eq_or_die( board($file), 'top:P-20 normal:P-12 normal:P-14', 'entries: the levels in turn, the lines of each in file order' );
    $self->eq_or_die( ( AAPP::Ledger::PlanQueue::entries($file) )[1]{line}, '- `P-12` Plan Ledgers (queued 2026-12-02)', 'each with its line text' );
    $self->eq_or_die( AAPP::Ledger::PlanQueue::level_of( $file, 'P-14' ), 'normal', 'level_of' );
    $self->eq_or_die( AAPP::Ledger::PlanQueue::level_of( $file, 'P-99' ) // 'undef', 'undef', 'level_of: not queued' );
    my $none = "$self->{scratch}/no_queue.md";
    $self->eq_or_die( scalar( AAPP::Ledger::PlanQueue::entries($none) ), 0, 'a queue file not there yet is an empty queue' );
    $self->match_or_die( died( sub { AAPP::Ledger::PlanQueue::entries( scratch_queue( $self, $QUEUE =~ s/### Low\n//r ) ) } ), qr/^AAPP: no heading 'Low'/, 'a level heading missing: refused' );
    return 1;
}

sub test_writes
{
    my ($self) = @_;
    my $file = project_queue($self);
    my $new  = { id => 'P-30', title => 'New Plan', date => '2026-12-21' };
    $self->eq_or_die( $self->lib_call( 'ledger_plan_queue', 'set', $file, $new, 'low' )->{ret}[0], RETURN_OK, 'set at a level' );
    $self->true_or_die( index( AAPP::Tests::read_text($file), "### Low\n- `P-30` New Plan (queued 2026-12-21)\n\n## 🔧" ) >= 0, 'a new line rendered under its level' );
    $self->lib_call( 'ledger_plan_queue', 'set', $file, { id => 'P-31', title => 'Other', date => '2026-12-21' }, before => 'P-14' );
    $self->eq_or_die( board($file), 'top:P-20 normal:P-12 normal:P-31 normal:P-14 low:P-30', 'set before a plan: at its level, just before it' );
    $self->lib_call( 'ledger_plan_queue', 'set', $file, { id => 'P-12', title => 'ignored', date => 'x' }, 'top' );
    $self->eq_or_die( board($file), 'top:P-20 top:P-12 normal:P-31 normal:P-14 low:P-30', 'a queued plan moves to the end of the level' );
    $self->eq_or_die( AAPP::Ledger::PlanQueue::line_parse( ( AAPP::Ledger::PlanQueue::entries($file) )[1]{line} )->{title}, 'Plan Ledgers', 'keeping its line text' );
    $self->lib_call( 'ledger_plan_queue', 'set', $file, { id => 'P-30' }, before => 'P-20' );
    $self->eq_or_die( board($file), 'top:P-30 top:P-20 top:P-12 normal:P-31 normal:P-14', 'moved before a plan of another level' );
    $self->lib_call( 'ledger_plan_queue', 'remove', $file, 'P-31' );
    $self->eq_or_die( board($file), 'top:P-30 top:P-20 top:P-12 normal:P-14', 'remove' );
    $self->eq_or_die( join( ' ', @{ $self->lib_call( 'ledger_plan_queue', 'prune', $file, 'P-14' )->{ret} } ), "@{[RETURN_OK]}  1", 'prune of a queued plan: changed' );
    $self->eq_or_die( join( ' ', @{ $self->lib_call( 'ledger_plan_queue', 'prune', $file, 'P-14' )->{ret} } ), "@{[RETURN_OK]}  0", 'prune of a plan not queued: no change' );
    $self->true_or_die( index( AAPP::Tests::read_text($file), "## 🔧 Corrections\n- `P-152` C1 · by `P-210`\n" ) >= 0, 'the Corrections section is kept' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger_plan_queue', 'set', $file, $new, 'urgent' ) } ), qr/AAPP: no plans queue level 'urgent'/, 'an unknown level: refused' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger_plan_queue', 'set', $file, $new, before => 'P-30' ) } ), qr/AAPP: P-30 cannot be queued before itself/, 'before itself: refused' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger_plan_queue', 'set', $file, $new, before => 'P-99' ) } ), qr/AAPP: P-99 is not queued/, 'before a plan not queued: refused' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger_plan_queue', 'remove', $file, 'P-99' ) } ), qr/AAPP: P-99 is not queued/, 'remove of a plan not queued: refused' );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('ledgers') ), 0, 'every lease released' );
    return 1;
}

sub test_matches_todays_code
{
    my ($self) = @_;
    my $file = project_queue($self);
    my @old  = @{ $self->perl_call( {}, 'AAPP::Plan', 'queue_entries' )->{ret} };
    $self->eq_or_die( join( ' | ', map {"$_->{level} $_->{line} $_->{id}"} AAPP::Ledger::PlanQueue::entries($file) ), join( ' | ', map {"@{$_}"} @old ), 'entries give the levels, lines and ids queue_entries gives, in its order (the order status shows)' );
    my $line = '- `P-30` New Plan (queued 2026-12-21)';
    my @cases = (
        [ 'a new plan at a level', sub { my @e = @_; return ( @e, [ 'low', $line, 'P-30' ] ) }, [ { id => 'P-30', title => 'New Plan', date => '2026-12-21' }, 'low' ] ],
        [ 'a queued plan moved to a level', sub { my @e = @_; my ($m) = grep { $_->[2] eq 'P-12' } @e; return ( ( grep { $_->[2] ne 'P-12' } @e ), [ 'top', $m->[1], 'P-12' ] ) }, [ { id => 'P-12' }, 'top' ] ],
        [ 'a new plan before another', sub { my @e = @_; my ($at) = grep { $e[$_][2] eq 'P-14' } 0 .. $#e; splice( @e, $at, 0, [ 'normal', $line, 'P-30' ] ); return @e }, [ { id => 'P-30', title => 'New Plan', date => '2026-12-21' }, before => 'P-14' ] ],
        [ 'a queued plan moved before one of another level', sub { my @e = @_; my ($m) = grep { $_->[2] eq 'P-14' } @e; my @k = grep { $_->[2] ne 'P-14' } @e; my ($at) = grep { $k[$_][2] eq 'P-20' } 0 .. $#k; splice( @k, $at, 0, [ 'top', $m->[1], 'P-14' ] ); return @k }, [ { id => 'P-14' }, before => 'P-20' ] ],
    );
    foreach my $case (@cases) {
        my ( $what, $order, $args ) = @{$case};
        AAPP::Tests::write_text( $file, $QUEUE );
        $self->perl_call( {}, 'AAPP::Plan', 'queue_set', $order->(@old) );
        my $want = AAPP::Tests::read_text($file);
        AAPP::Tests::write_text( $file, $QUEUE );
        $self->lib_call( 'ledger_plan_queue', 'set', $file, @{$args} );
        $self->eq_or_die( AAPP::Tests::read_text($file), $want, "set writes what queue_set writes: $what" );
    }
    foreach my $pid (qw(P-14 P-99)) {
        AAPP::Tests::write_text( $file, $QUEUE );
        my $old_changed = $self->perl_call( {}, 'AAPP::Plan', 'queue_prune', $pid )->{ret}[0];
        my $want        = AAPP::Tests::read_text($file);
        AAPP::Tests::write_text( $file, $QUEUE );
        my $new_changed = $self->lib_call( 'ledger_plan_queue', 'prune', $file, $pid )->{ret}[2];
        $self->eq_or_die( "$new_changed " . AAPP::Tests::read_text($file), "$old_changed $want", "prune writes and answers what queue_prune does: $pid" );
    }
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
