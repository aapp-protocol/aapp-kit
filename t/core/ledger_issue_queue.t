package AAPP::T::Core::LedgerIssueQueue;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Ledger::IssueQueue ();
use AAPP::State ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/ledger_issue_queue.md. Run alone:
# prove -l t/core/ledger_issue_queue.t
# The fixture copies the kit's own work queue (its head, Plan Blockers, the Queued levels), with lines as
# `aapp issue hotfix` and `aapp issue queue` write them; literal expectations on purpose.

our $QUEUE = <<'END';
# 🗺️ Issue Work Queue

> **Role:** The issues that may be worked on, and nothing else.

---

## 🧱 Plan Blockers
- [ ] #305 -> Signals module asks twice (blocks P-233)
- [x] #300 -> A ticked blocker (blocks P-230)

## 📋 Queued
### 🔺 Urgent
- [ ] #311 -> note stage warns on load (queued 2026-12-18)
### Normal
- [ ] #310 -> done archives a plan with no §3 task ticked: only Required Tests boxes and review tasks are checked (queued 2026-12-20)
- [ ] #303 -> A failed plans commit rolls the file back but leaves it staged in .plans (queued 2026-12-20)
### Low
END

# The queue's path inside a test project.
my $ROADMAP = '.plans/issues_road_map.md';

# Usage     : my $file = scratch_queue($self [, $text])
# Purpose   : A work queue in the test's scratch folder, for reads.
# Returns   : Its path.
sub scratch_queue
{
    my ( $self, $text ) = @_;
    my $file = "$self->{scratch}/issues_road_map.md";
    AAPP::Tests::write_text( $file, $text // $QUEUE );
    return $file;
}

# Usage     : project_queue($self)
# Purpose   : An initialised project (hooks off) whose .plans holds the queue fixture, committed.
# Returns   : 1.
sub project_queue
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    $self->hookless('.plans');
    AAPP::Tests::write_text( $ROADMAP, $QUEUE );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', 'issues_road_map.md' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'test: issue queue' );
    return 1;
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
# Purpose   : The open queued lines as one comparable line: level:id each, in board order.
# Returns   : The text.
sub board
{
    my ($file) = @_;
    return join( ' ', map {"$_->{level}:$_->{id}"} AAPP::Ledger::IssueQueue::queued($file) );
}

# Usage     : my $text = fields($hash)
# Purpose   : A hash as one comparable line, its keys sorted.
# Returns   : The text.
sub fields
{
    my ($hash) = @_;
    return join( ' ; ', map {"$_=$hash->{$_}"} sort keys %{$hash} );
}

sub test_lines
{
    my ($self) = @_;
    my $b = AAPP::Ledger::IssueQueue::blocker_parse('- [ ] #305 -> Signals module asks twice (blocks P-233)');
    $self->eq_or_die( fields($b), 'done=0 ; id=305 ; line=- [ ] #305 -> Signals module asks twice (blocks P-233) ; plan=P-233 ; text=Signals module asks twice', 'a blocker line parsed' );
    $self->eq_or_die( AAPP::Ledger::IssueQueue::blocker_render($b), $b->{line}, 'render gives back the line' );
    my $q = AAPP::Ledger::IssueQueue::queued_parse('- [ ] #303 -> A (queued) commit (queued 2026-12-20)');
    $self->eq_or_die( "$q->{id}|$q->{text}|$q->{date}|$q->{done}", '303|A (queued) commit|2026-12-20|0', 'a queued line parsed: the date is the last "(queued …)"' );
    $self->eq_or_die( AAPP::Ledger::IssueQueue::queued_render($q), $q->{line}, 'render gives back the line' );
    $self->eq_or_die( AAPP::Ledger::IssueQueue::blocker_parse('- [x] #300 -> A ticked blocker (blocks P-230)')->{done}, 1, 'a ticked line is done' );
    $self->eq_or_die( AAPP::Ledger::IssueQueue::queued_parse('  - [X] #PROJ-7 -> upper case')->{done} . ' ' . AAPP::Ledger::IssueQueue::queued_parse('  - [X] #PROJ-7 -> upper case')->{id}, '1 PROJ-7', 'an indented line, a capital X, a tracker key' );
    my $n = AAPP::Ledger::IssueQueue::queued_parse('- [ ] #12 -> No date');
    $self->eq_or_die( "$n->{text}|$n->{date}", 'No date|', 'a line without a date' );
    $self->match_or_die( died( sub { AAPP::Ledger::IssueQueue::queued_parse('- `P-12` a plan') } ), qr/^AAPP: malformed issue queue line/, 'a plans queue line: refused' );
    $self->match_or_die( died( sub { AAPP::Ledger::IssueQueue::queued_parse('- [ ] no id here') } ), qr/^AAPP: malformed issue queue line/, 'a line naming no issue: refused' );
    $self->match_or_die( died( sub { AAPP::Ledger::IssueQueue::queued_parse('- [?] #12 -> x') } ), qr/^AAPP: malformed issue queue line/, 'a box neither open nor ticked: refused' );
    return 1;
}

sub test_lookups
{
    my ($self) = @_;
    my $file = scratch_queue($self);
    $self->eq_or_die( join( ' ', map { "$_->{id}:$_->{plan}" } AAPP::Ledger::IssueQueue::blockers($file) ), '305:P-233', 'blockers: the open lines' );
    $self->eq_or_die( board($file), 'urgent:311 normal:310 normal:303', 'queued: the levels in turn, the lines of each in file order' );
    $self->eq_or_die( AAPP::Ledger::IssueQueue::level_of( $file, '#303' ), 'normal', 'level_of' );
    $self->eq_or_die( AAPP::Ledger::IssueQueue::level_of( $file, '305' ) // 'undef', 'undef', 'level_of: a blocker is not queued' );
    $self->eq_or_die( AAPP::Ledger::IssueQueue::date_of( $file, '311' ), '2026-12-18', 'date_of' );
    $self->eq_or_die( AAPP::Ledger::IssueQueue::date_of( $file, '999' ) // 'undef', 'undef', 'date_of: not queued' );
    $self->eq_or_die( join( ',', AAPP::Ledger::IssueQueue::sections($file) ), '🧱 Plan Blockers,📋 Queued,🔺 Urgent,Normal,Low', 'sections, in board order' );
    $self->eq_or_die( join( ',', AAPP::Ledger::IssueQueue::sections( scratch_queue( $self, $QUEUE =~ s/### 🔺 Urgent\n.*\n//r ) ) ), '🧱 Plan Blockers,📋 Queued,Normal,Low', 'sections: a missing one left out' );
    $self->eq_or_die( join( ' ', AAPP::Ledger::IssueQueue::done_ids( scratch_queue($self) ) ), '300', 'done_ids' );
    my $none = "$self->{scratch}/no_queue.md";
    $self->eq_or_die( scalar( AAPP::Ledger::IssueQueue::queued($none) ) + scalar( AAPP::Ledger::IssueQueue::blockers($none) ) + scalar( AAPP::Ledger::IssueQueue::sections($none) ), 0, 'a queue file not there yet is an empty queue' );
    $self->match_or_die( died( sub { AAPP::Ledger::IssueQueue::queued( scratch_queue( $self, $QUEUE =~ s/### Low\n//r ) ) } ), qr/^AAPP: no heading 'Low'/, 'a level heading missing: refused' );
    return 1;
}

sub test_writes
{
    my ($self) = @_;
    project_queue($self);
    $self->eq_or_die( $self->lib_call( 'ledger_issue_queue', 'blocker_add', $ROADMAP, { id => '314', text => 'x', plan => 'P-12' } )->{ret}[0], RETURN_OK, 'blocker_add' );
    $self->true_or_die( index( AAPP::Tests::read_text($ROADMAP), "- [x] #300 -> A ticked blocker (blocks P-230)\n- [ ] #314 -> x (blocks P-12)\n\n## 📋 Queued" ) >= 0, 'at the end of Plan Blockers' );
    $self->lib_call( 'ledger_issue_queue', 'queue_add', $ROADMAP, { id => '315', text => 'y', date => '2026-12-21' }, 'low' );
    $self->true_or_die( AAPP::Tests::read_text($ROADMAP) =~ /### Low\n- \[ \] #315 -> y \(queued 2026-12-21\)\n\z/, 'queue_add: at the end of the level' );
    $self->lib_call( 'ledger_issue_queue', 'queue_add', $ROADMAP, { id => '316', text => 'z', date => '2026-12-21' }, 'normal' );
    $self->eq_or_die( board($ROADMAP), 'urgent:311 normal:310 normal:303 normal:316 low:315', 'the newest last in its level' );
    $self->lib_call( 'ledger_issue_queue', 'queue_set', $ROADMAP, '310', 'normal' );
    $self->eq_or_die( board($ROADMAP), 'urgent:311 normal:303 normal:316 normal:310 low:315', 'queue_set within a level: to its end' );
    $self->lib_call( 'ledger_issue_queue', 'queue_set', $ROADMAP, '#303', 'urgent' );
    $self->eq_or_die( board($ROADMAP), 'urgent:311 urgent:303 normal:316 normal:310 low:315', 'queue_set across levels' );
    $self->true_or_die( index( AAPP::Tests::read_text($ROADMAP), "- [ ] #303 -> A failed plans commit rolls the file back but leaves it staged in .plans (queued 2026-12-20)\n### Normal" ) >= 0, 'its line text kept' );
    my @prunes = map { join( ' ', @{ $self->lib_call( 'ledger_issue_queue', 'prune', $ROADMAP, $_ )->{ret} } ) } qw(305 300 316 999);
    $self->eq_or_die( join( ' | ', @prunes ), "@{[RETURN_OK]}  1 | @{[RETURN_OK]}  1 | @{[RETURN_OK]}  1 | @{[RETURN_OK]}  0", 'prune of a blocker, a ticked line, a queued line: changed; of none: no change' );
    $self->eq_or_die( join( ' ', map { $_->{id} } AAPP::Ledger::IssueQueue::blockers($ROADMAP) ) . ' / ' . board($ROADMAP), '314 / urgent:311 urgent:303 normal:310 low:315', 'pruned lines gone' );
    $self->true_or_die( index( AAPP::Tests::read_text($ROADMAP), "> **Role:** The issues that may be worked on, and nothing else.\n\n---\n" ) >= 0, 'the head kept' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger_issue_queue', 'queue_add', $ROADMAP, { id => '320', text => 'x', date => 'd' }, 'top' ) } ), qr/AAPP: no issue queue level 'top'/, 'an unknown level: refused' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger_issue_queue', 'queue_add', $ROADMAP, { id => '311', text => 'x', date => 'd' }, 'low' ) } ), qr/AAPP: #311 is queued already \(urgent\)/, 'an issue queued already: refused' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger_issue_queue', 'queue_set', $ROADMAP, '999', 'low' ) } ), qr/AAPP: #999 is not queued/, 'queue_set of an issue not queued: refused' );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('ledgers') ), 0, 'every lease released' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
