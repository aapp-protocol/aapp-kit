package AAPP::T::Core::TestEngine;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Constants qw(RETURN_OK);
use AAPP::JSON  ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/test_engine.md. Run alone: prove -l t/core/test_engine.t

# Actions for the replay tests: each appends its id to a file in the sandbox's state folder.
foreach my $spec ( [ 'A911', 'E0', [] ], [ 'A912', 'E1', ['A911'] ], [ 'A913', 'E1', [ 'A911', 'A912' ] ] ) {
    my ( $id, $epoch, $depends ) = @{$spec};
    AAPP::Tests::register_action( $id, epoch => $epoch, depends => $depends, code => sub { mark_order( $_[0], $id ) } );
}
AAPP::Tests::register_action( 'A921', epoch => 'E0', depends => ['A922'], code => sub { $_[0]->run_cmd('true') } );
AAPP::Tests::register_action( 'A922', epoch => 'E2', code => sub { $_[0]->run_cmd('true') } );
AAPP::Tests::register_action( 'A931', epoch => 'E1', depends => ['A932'], code => sub { $_[0]->run_cmd('true') } );
AAPP::Tests::register_action( 'A932', epoch => 'E1', depends => ['A931'], code => sub { $_[0]->run_cmd('true') } );
AAPP::Tests::register_action( 'A941', epoch => 'E1', depends => ['A999'], code => sub { $_[0]->run_cmd('true') } );

# Usage     : fixture($self)
# Purpose   : A git repository with one commit.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_repo();
    AAPP::Tests::write_text( 'main.py', "print('hello')\n" );
    $self->ok_cmd( 'git', 'add', 'main.py' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'initial commit' );
    return 1;
}

# Usage     : my $r = mark_order($self, 'A911')
# Purpose   : An action's change for the replay tests: appends its id to state/engine-order.
# Returns   : The call result of the append.
sub mark_order
{
    my ( $self, $id ) = @_;
    return $self->run_cmd( 'sh', '-c', 'printf "%s\n" "$1" >> "$2"', 'sh', $id, $self->state_dir() . '/engine-order' );
}

# Usage     : my $r = log_event($self, 'demo', 'one', { id => 'P-1' })
# Purpose   : Records one event through AAPP::Logger in a forked call.
# Returns   : The call result.
sub log_event
{
    my ( $self, @args ) = @_;
    return $self->perl_call( {}, 'AAPP::Logger', 'log_event', @args );
}

# Usage     : my $r = fake_events(['demo', 'one', { id => 'P-1' }], ...)
# Purpose   : A call result holding the given events, for the assertion tests.
# Returns   : The result hashref.
sub fake_events
{
    my (@events) = @_;
    return { exit => 0, events => [ map { +{ command => $_->[0], event => $_->[1], data => $_->[2] } } @events ], log_lines => [] };
}

# Usage     : my $error = dies_with(sub { ... })
# Purpose   : Runs code that must die.
# Returns   : The error text, or undef when the code did not die.
sub dies_with
{
    my ($code) = @_;
    return eval { $code->(); 1 } ? undef : $@;
}

sub test_slice_reads_only_the_call
{
    my ($self) = @_;
    my $log = $self->enable_log('.');
    log_event( $self, 'demo', 'before', {} );
    my $r = log_event( $self, 'demo', 'one', { id => 'P-1' } );
    $self->eq_or_die( scalar( @{ $r->{events} } ), 1, 'events of the call only' );
    $self->eq_or_die( $r->{events}[0]{event}, 'one', 'the call\'s event' );
    $self->eq_or_die( $r->{events}[0]{data}{id}, 'P-1', 'its data' );
    $self->eq_or_die( scalar( @{ $r->{log_lines} } ), 1, 'log lines of the call only' );
    $self->match_or_die( $r->{log_lines}[0], qr/ \[EVENT\] \{/, 'the line as written' );
    $self->match_or_die( AAPP::Tests::read_text($log), qr/"before".*\n.*"one"/s, 'both lines are in the log' );
    return 1;
}

sub test_slice_counts_fork_events_once
{
    my ($self) = @_;
    my $off = log_event( $self, 'demo', 'memory', {} );
    $self->eq_or_die( scalar( @{ $off->{events} } ), 1, 'without a log the forked call\'s event is returned from memory' );
    $self->eq_or_die( scalar( @{ $off->{log_lines} } ), 0, 'and no log line' );
    $self->enable_log('.');
    my $on = log_event( $self, 'demo', 'both', {} );
    $self->eq_or_die( scalar( @{ $on->{events} } ), 1, 'an event both in the log and in memory is counted once' );
    return 1;
}

sub test_slice_reads_a_watched_repository
{
    my ($self) = @_;
    my $other = "$self->{scratch}/other.$$";
    File::Path::make_path($other);
    $self->in_dir( $other, sub { $self->init_repo() } );
    $self->enable_log($other);
    my $r = $self->run_cmd( 'perl', "-I$self->{kit}/lib", '-MAAPP::Logger', '-e', 'chdir(shift) or die; AAPP::Logger::log_event("demo", "elsewhere", {})', $other );
    $self->eq_or_die( $r->{exit}, 0, 'the command ran' . ( $r->{err} ne '' ? ": $r->{err}" : '' ) );
    $self->event_or_die( $r, 'demo', 'elsewhere' );
    File::Path::remove_tree($other);
    return 1;
}

sub test_bad_event_line_fails_closed
{
    my ($self) = @_;
    my $log   = $self->enable_log('.');
    my $marks = $self->log_marks();
    open( my $fh, '>>', $log ) or die "cannot append to $log: $!\n";
    print {$fh} "2026-10-28T00:00:00Z [EVENT] {not json\n";
    close($fh);
    my $error = dies_with( sub { $self->log_slice( $marks, [] ) } );
    $self->true_or_die( defined $error, 'a malformed [EVENT] line dies' );
    $self->match_or_die( $error, qr/aapp\.log: an \[EVENT\] line is not valid JSON/, 'naming the log' );
    return 1;
}

sub test_event_or_die_checks_data
{
    my ($self) = @_;
    my $r = fake_events( [ 'commits', 'plans', { subject => 'plan(refine): x', paths => [ 'a.md', 'b.md' ], ok => $AAPP::JSON::true } ],
        [ 'commits', 'plans', { subject => 'second' } ] );
    my $data = $self->event_or_die( $r, 'commits', 'plans', subject => 'second' );
    $self->eq_or_die( $data->{subject}, 'second', 'the last matching event is checked and returned' );
    $r->{events} = [ $r->{events}[0] ];
    $self->event_or_die( $r, 'commits', 'plans', subject => qr/^plan\(/, paths => [ 'a.md', qr/^b/ ], ok => 'true' );
    my $text = dies_with( sub { $self->event_or_die( $r, 'commits', 'plans', subject => 'other' ) } );
    $self->match_or_die( $text, qr/data 'subject' want \[other\] got \[plan\(refine\): x\]/, 'a text mismatch names the key' );
    my $list = dies_with( sub { $self->event_or_die( $r, 'commits', 'plans', paths => ['a.md'] ) } );
    $self->match_or_die( $list, qr/data 'paths' has 2 items, want 1/, 'a list of another length' );
    my $none = dies_with( sub { $self->event_or_die( $r, 'guard', 'check' ) } );
    $self->match_or_die( $none, qr/test_engine\.t:\d+: no event guard\.check\nrecorded events:\n  commits\.plans /, 'a missing event names the test line and lists the events' );
    return 1;
}

sub test_no_event_or_die
{
    my ($self) = @_;
    my $r = fake_events( [ 'guard', 'check', { decision => 'deny' } ] );
    $self->no_event_or_die( $r, 'commits', 'plans' );
    my $error = dies_with( sub { $self->no_event_or_die( $r, 'guard', 'check' ) } );
    $self->match_or_die( $error, qr/event guard\.check was recorded: \{"decision":"deny"\}/, 'a recorded event dies with its data' );
    return 1;
}

sub test_log_match_or_die
{
    my ($self) = @_;
    $self->enable_log('.');
    my $r = $self->perl_call( {}, 'AAPP::Logger', 'print_msg', 'ERROR', 'aapp.pickupTitleMax is not a number' );
    $self->log_match_or_die( $r, 'ERROR', qr/aapp\.pickupTitleMax/, 'the refusal is logged' );
    my $error = dies_with( sub { $self->log_match_or_die( $r, 'WARN', qr/pickupTitleMax/, 'a warning' ) } );
    $self->match_or_die( $error, qr/a warning: no \[WARN\] line matches .*\nlog lines:\n  .*\[ERROR\] aapp\.pickupTitleMax/s, 'a miss lists the lines' );
    return 1;
}

sub test_run_action_writes_snapshot
{
    my ($self) = @_;
    my $r = $self->run_action( 'A901', sub { $_[0]->run_cmd( 'sh', '-c', 'echo out; echo err >&2; exit 3' ) } );
    $self->eq_or_die( $r->{exit}, 3, 'the result is returned' );
    my ( $rc, $snap ) = AAPP::JSON::decode_file( $self->state_dir() . '/A901.json' );
    $self->eq_or_die( $rc, RETURN_OK, 'the snapshot is JSON' );
    $self->eq_or_die( join( '|', $snap->{id}, $snap->{exit}, $snap->{out}, $snap->{err} ), "A901|3|out\n|err\n", 'id, exit and output' );
    $self->eq_or_die( ref( $snap->{events} ) . ref( $snap->{log_lines} ), 'ARRAYARRAY', 'events and log lines' );
    my $error = dies_with( sub { $self->run_action( 'A902', sub { 1 } ) } );
    $self->match_or_die( $error, qr/action A902 returned no call result/, 'code must return a call result' );
    return 1;
}

sub test_action_replays_prerequisites_once
{
    my ($self) = @_;
    my $order = $self->state_dir() . '/engine-order';
    my $r     = $self->action('A913');
    $self->eq_or_die( $r->{exit}, 0, 'the action ran' );
    $self->eq_or_die( AAPP::Tests::read_text($order), "A911\nA912\nA913\n", 'prerequisites first, each once' );
    my $again = $self->action('A913');
    $self->eq_or_die( AAPP::Tests::read_text($order), "A911\nA912\nA913\n", 'a second call runs nothing' );
    $self->eq_or_die( $again->{exit}, 0, 'and reads the snapshot' );
    return 1;
}

sub test_action_refuses_bad_chains
{
    my ($self) = @_;
    $self->match_or_die( dies_with( sub { $self->action('A921') } ), qr/A921 \(E0\) depends on A922 of the later epoch E2/, 'a later epoch' );
    $self->match_or_die( dies_with( sub { $self->action('A931') } ), qr/action A931 depends on itself/,                   'a cycle' );
    $self->match_or_die( dies_with( sub { $self->action('A941') } ), qr/depends on A999, which is not registered/,        'an unknown prerequisite' );
    $self->match_or_die( dies_with( sub { $self->action('A998') } ), qr/action A998 is not registered/,                   'an unknown action' );
    my $register = sub { my @args = @_; dies_with( sub { AAPP::Tests::register_action(@args) } ) };
    $self->match_or_die( $register->( 'B1', epoch => 'E0', code => sub { } ), qr/an action id is A<nnn>/, 'a malformed id' );
    $self->match_or_die( $register->( 'A911', epoch => 'E0', code => sub { } ), qr/already registered/, 'a repeated id' );
    $self->match_or_die( $register->( 'A951', epoch => 'E9', code => sub { } ), qr/epoch must be one of E0/, 'an unknown epoch' );
    $self->match_or_die( $register->( 'A951', epoch => 'E0', code => sub { }, pool => 'L' ), qr/unknown key\(s\) pool/, 'an unknown key' );
    return 1;
}

sub test_copy_fixture_rewrites_every_pointer
{
    my ($self) = @_;
    my $from = "$self->{scratch}/from.$$";
    my $to   = "$self->{scratch}/to.$$";
    File::Path::make_path($from);
    $self->in_dir(
        $from,
        sub {
            fixture($self);
            $self->ok_cmd( 'git', 'worktree', 'add', '-q', '-b', 'side', '.workspace/side' );
            $self->ok_cmd( 'git', 'worktree', 'add', '-q', '--detach', 'nested/deep' );
        }
    );
    AAPP::Tests::copy_fixture( $from, $to );
    File::Path::remove_tree($from);
    foreach my $wt ( '.workspace/side', 'nested/deep' ) {
        $self->match_or_die( AAPP::Tests::read_text("$to/$wt/.git"), qr/^gitdir: \Q$to\E\/\.git\/worktrees\//, "$wt points into the copy" );
        $self->ok_cmd( 'git', '-C', "$to/$wt", 'status', '--short' );
    }
    my @gitdirs = glob("\Q$to\E/.git/worktrees/*/gitdir");
    $self->eq_or_die( scalar(@gitdirs), 2, 'both worktree records' );
    $self->match_or_die( AAPP::Tests::read_text($_), qr/^\Q$to\E\//, "$_ points into the copy" ) for @gitdirs;
    File::Path::remove_tree($to);
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
