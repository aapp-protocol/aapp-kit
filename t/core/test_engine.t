package AAPP::T::Core::TestEngine;

use strict;
use warnings;
use utf8;
use 5.026;

use Encode     ();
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

# Actions for the named-results and failure tests.
AAPP::Tests::register_action(
    'A961',
    epoch => 'E0',
    code  => sub {
        my ($self) = @_;
        return { results => { yes => $self->run_cmd('true'), no => $self->run_cmd('false') }, facts => { word => 'kept', n => 2 } };
    }
);
AAPP::Tests::register_action( 'A981', epoch => 'E1', code => sub { $_[0]->action('A961') } );
AAPP::Tests::register_action( 'A971', epoch => 'E0', code => sub { mark_order( $_[0], 'A971', 'engine-failure' ); die "the change broke\n" } );
AAPP::Tests::register_action( 'A972', epoch => 'E0', depends => ['A971'], code => sub { mark_order( $_[0], 'A972', 'engine-failure' ) } );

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

# Usage     : my $r = mark_order($self, 'A911' [, 'engine-failure'])
# Purpose   : An action's change for the replay tests: appends its id to a file in the state folder
#             (engine-order unless named).
# Returns   : The call result of the append.
sub mark_order
{
    my ( $self, $id, $name ) = @_;
    return $self->run_cmd( 'sh', '-c', 'printf "%s\n" "$1" >> "$2"', 'sh', $id, $self->state_dir() . '/' . ( $name // 'engine-order' ) );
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

sub test_action_keeps_named_results_and_facts
{
    my ($self) = @_;
    my $r = $self->action('A961');
    $self->eq_or_die( $r->{results}{yes}{exit} . '|' . $r->{results}{no}{exit}, '0|1', 'each call keeps its own result' );
    my $again = $self->action('A961');
    $self->eq_or_die( join( '|', $again->{results}{yes}{exit}, $again->{results}{no}{exit}, ref( $again->{results}{no}{events} ) ), '0|1|ARRAY', 'the snapshot keeps them' );
    $self->eq_or_die( "$again->{facts}{word}|$again->{facts}{n}", 'kept|2', 'and the facts' );
    my $error = dies_with( sub { $self->run_action( 'A962', sub { { results => { a => 1 } } } ) } );
    $self->match_or_die( $error, qr/action A962: result\(s\) a hold no call result/, 'a named result must be a call result' );
    $error = dies_with( sub { $self->run_action( 'A963', sub { { exit => 0, facts => [] } } ) } );
    $self->match_or_die( $error, qr/action A963: facts must be a hash/, 'facts are a hash' );
    $self->eq_or_die( $self->action('A981')->{facts}{word}, 'kept', 'an action reads another action\'s result under the lock it holds' );
    return 1;
}

sub test_failed_action_stops_its_dependants
{
    my ($self) = @_;
    my $order = $self->state_dir() . '/engine-failure';
    $self->match_or_die( dies_with( sub { $self->action('A972') } ), qr/the change broke/, 'the failure is reported' );
    $self->match_or_die( dies_with( sub { $self->action('A971') } ), qr/action A971 failed earlier: the change broke/, 'a later call fails at once' );
    $self->match_or_die( dies_with( sub { $self->action('A972') } ), qr/action A971 failed earlier/, 'so does a dependant, naming it' );
    $self->eq_or_die( AAPP::Tests::read_text($order), "A971\n", 'nothing ran again, the dependant never' );
    return 1;
}

sub test_pooled_file_runs_its_tests_in_one_copy
{
    my ($self) = @_;
    local %AAPP::Tests::POOLS = ( 'core/pooled' => ['K'] );
    my $t = AAPP::Tests->new();
    $t->{sandbox}  = "$self->{scratch}/pool.$$";
    $t->{prepared} = "$t->{sandbox}/prepared";
    File::Path::make_path("$t->{prepared}/repo");
    my %seen;
    foreach my $key (qw(core/pooled core/unpooled)) {
        my @tests  = map { { index => $_, key => $key, name => $_ == 1 ? 'mark' : 'look', desc => '' } } 1, 2;
        my $result = $t->run_module( { key => $key, package => 'AAPP::T::Core::TestEngine::Probe', tests => \@tests }, {} );
        $seen{$key} = join( ' ', map { $_->{status} } @{ $result->{tests} } );
    }
    $self->eq_or_die( $seen{'core/pooled'},   'pass pass', 'a pooled file\'s second test sees what the first left' );
    $self->eq_or_die( $seen{'core/unpooled'}, 'pass skip', 'any other file\'s test starts from a fresh copy' );
    File::Path::remove_tree( $t->{sandbox} );
    return 1;
}

sub test_state_dir_of_a_pooled_file_is_its_copy
{
    my ($self) = @_;
    $self->eq_or_die( $self->state_dir(), "$self->{sandbox}/state", 'an unpooled file uses the sandbox' );
    local $self->{test} = { key => ( sort keys %AAPP::Tests::POOLS )[0] };
    $self->eq_or_die( $self->state_dir(), "$self->{dir}/.state", 'a pooled file uses its copy' );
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

sub test_settings_choose_the_workers
{
    my ($self) = @_;
    my $workers = sub { my ($opt) = @_; $self->perl_call( {}, 'AAPP::Tests', 'run_workers', $self, $opt // {} ) };
    my $set = sub { $self->ok_cmd( 'git', 'config', @_ ) };
    $set->( 'aapp.testMode', 'linear' );
    $self->eq_or_die( join( ' ', @{ $workers->()->{ret} } ), '1 1 linear', 'linear runs one file at a time' );
    $set->( 'aapp.testMode', 'parallel' );
    $set->( 'aapp.testWorkers', '3' );
    $self->eq_or_die( join( ' ', @{ $workers->()->{ret} } ), '1 3 parallel', 'aapp.testWorkers sets the workers' );
    $self->eq_or_die( join( ' ', @{ $workers->( { jobs => 5 } )->{ret} } ), '1 5 jobs', 'the jobs token wins for one run' );
    $set->( '--unset', 'aapp.testWorkers' );
    my $default = $workers->()->{ret};
    $self->true_or_die( !defined $default->[1] && $default->[2] eq 'parallel', 'unset, parallel and the CPU default left to the run' );
    $set->( 'aapp.testWorkers', '1' );
    my $low = $workers->();
    $self->eq_or_die( $low->{ret}[0], 0, 'one worker in parallel mode is refused' );
    $self->match_or_die( $low->{err}, qr/aapp\.testWorkers is '1'; it must be a whole number of at least 2/, 'naming the key' );
    $set->( '--unset', 'aapp.testWorkers' );
    $set->( 'aapp.testMode', 'fast' );
    my $bad = $workers->();
    $self->eq_or_die( $bad->{ret}[0], 0, 'an unknown mode is refused' );
    $self->match_or_die( $bad->{err}, qr/aapp\.testMode is 'fast'; it must be one of: parallel linear/, 'naming the key and its words' );
    return 1;
}

sub test_core_keeps_its_own_worker
{
    my ($self) = @_;
    my $lane = sub {
        my ( $core, $rest, $busy_core, $busy_rest, $workers ) = @_;
        return AAPP::Tests::next_lane( { core => [ (1) x $core ], rest => [ (1) x $rest ] }, { core => $busy_core, rest => $busy_rest }, $workers ) // 'none';
    };
    $self->eq_or_die( $lane->( 3, 3, 0, 0, 4 ), 'core', 'both waiting: the core starts first' );
    $self->eq_or_die( $lane->( 3, 3, 1, 0, 4 ), 'rest', 'with a core file running, the others take the next worker' );
    $self->eq_or_die( $lane->( 3, 3, 1, 3, 4 ), 'none', 'every worker busy' );
    $self->eq_or_die( $lane->( 3, 5, 1, 2, 4 ), 'rest', 'the others never take the core worker' );
    $self->eq_or_die( $lane->( 3, 0, 1, 2, 4 ), 'none', 'a second core file waits while others still run' );
    $self->eq_or_die( $lane->( 3, 0, 1, 0, 4 ), 'core', 'the core alone uses every worker' );
    $self->eq_or_die( $lane->( 0, 4, 0, 1, 4 ), 'rest', 'the others alone use every worker' );
    $self->eq_or_die( $lane->( 2, 2, 0, 0, 1 ), 'core', 'one worker: the core first' );
    $self->eq_or_die( $lane->( 0, 2, 0, 0, 1 ), 'rest', 'then the others' );
    return 1;
}

sub test_selection_runs_the_core_too
{
    my ($self) = @_;
    my $t = AAPP::Tests->new();
    $self->true_or_die( $t->load_tests(), 'the kit tests load' );
    my @core = grep { $_->{area} eq 'core' } @{ $t->{tests} };
    my $count = sub { my @s = $t->select_tests(@_); return ( scalar( grep { $_->{area} eq 'core' } @s ), scalar( grep { $_->{area} ne 'core' } @s ) ) };
    my ( $core, $rest ) = $count->( { select => ['review'] } );
    $self->eq_or_die( "$core $rest", scalar(@core) . ' ' . ( $rest > 0 ? $rest : 'none' ), 'a verb file brings every core test' );
    ( $core, $rest ) = $count->( { verbs => ['review'], select => [] } );
    $self->eq_or_die( $core, scalar(@core), "'verb review' too" );
    ( $core, $rest ) = $count->( { select => ['output'] } );
    $self->true_or_die( $core < @core && $rest == 0, 'a core file alone brings nothing else', "$core core, $rest others" );
    return 1;
}

# Usage     : my $r = load_with_pools(\%pools)
# Purpose   : Loads the kit's tests with %AAPP::Tests::POOLS set to the given entries, keeping what
#             the load prints on stderr.
# Returns   : { ret => [what load_tests returns], err => the error text }.
sub load_with_pools
{
    my ($pools) = @_;
    local %AAPP::Tests::POOLS = %{$pools};
    my $err = '';
    my $ok;
    {
        local *STDERR;
        open( STDERR, '>:encoding(UTF-8)', \$err ) or die "cannot capture stderr: $!\n";
        $ok = AAPP::Tests->new()->load_tests();
    }
    return { ret => [$ok], err => Encode::decode( 'UTF-8', $err ) };
}

sub test_pools_checked_at_load
{
    my ($self) = @_;
    my $load = sub { load_with_pools(@_) };
    $self->eq_or_die( $load->( { 'core/output' => ['K'] } )->{ret}[0], 1, 'a listed file with a known pool loads' );
    my $file = $load->( { 'core/nosuch' => ['K'] } );
    $self->eq_or_die( $file->{ret}[0], 0, 'a file that does not exist is refused' );
    $self->match_or_die( $file->{err}, qr/%POOLS: 'core\/nosuch' names t\/core\/nosuch\.t, which does not exist.*nothing was run/s, 'loudly' );
    my $pool = $load->( { 'core/output' => [ 'K', 'X' ] } );
    $self->eq_or_die( $pool->{ret}[0], 0, 'an unknown pool is refused' );
    $self->match_or_die( $pool->{err}, qr/'core\/output' names pool 'X'; pools are L S C G I D K/, 'naming the pools' );
    my $none = $load->( { 'core/output' => [] } );
    $self->match_or_die( $none->{err}, qr/'core\/output' must name its pools in a list/, 'an empty list is refused' );
    return 1;
}

sub test_pools_for_takes_the_union
{
    my ($self) = @_;
    local %AAPP::Tests::POOLS = ( 'verb/a' => [ 'K', 'D' ], 'verb/b' => [ 'D', 'I' ] );
    my @mods = map { +{ key => $_ } } qw(verb/a verb/b verb/c);
    $self->eq_or_die( join( ' ', AAPP::Tests::pools_for(@mods) ), 'I D K', 'each pool once, in the seed order' );
    $self->eq_or_die( join( ' ', AAPP::Tests::pools_for( { key => 'verb/c' } ) ), '', 'an unlisted file needs none' );
    return 1;
}

sub test_prepared_copy_is_its_own
{
    my ($self) = @_;
    my ( $from, $to ) = map {"$self->{scratch}/$_.$$"} qw(from to);
    $self->setup_shared_repo( $from, 'D' );
    AAPP::Tests::copy_fixture( $from, $to );
    my $url = $self->ok_cmd( 'git', '-C', "$to/repo", 'remote', 'get-url', 'origin' )->{out} =~ s/\s+\z//r;
    $self->eq_or_die( $url, "$to/origin.git", 'the copy pushes to its own origin' );
    $self->ok_cmd( 'git', '-C', "$to/repo", 'push', '-q', 'origin', 'develop:refs/heads/copy-only' );
    $self->eq_or_die( $self->run_cmd( 'git', '-C', "$from/origin.git", 'rev-parse', '--verify', '-q', 'copy-only' )->{exit}, 1, 'and the first origin stays as it was' );
    File::Path::remove_tree( $from, $to );
    return 1;
}

sub test_build_prepared_once_for_the_selection
{
    my ($self) = @_;
    local %AAPP::Tests::POOLS = ( 'core/output' => ['I'] );
    my $t = AAPP::Tests->new();
    $t->{sandbox} = "$self->{scratch}/run.$$";
    $self->true_or_die( $t->build_prepared( { key => 'core/output' }, { key => 'core/config' } ), 'the build runs' );
    $self->eq_or_die( $t->{prepared}, "$t->{sandbox}/prepared", 'in the sandbox\'s prepared folder' );
    my @src = map { s{.*/}{}r } glob("$t->{prepared}/repo/src/*.py");
    $self->eq_or_die( scalar( grep { !/^i/ } @src ) . ' ' . scalar(@src), '0 12', 'with the selected pools only' );
    my $none = AAPP::Tests->new();
    $none->{sandbox} = "$self->{scratch}/none.$$";
    $self->true_or_die( $none->build_prepared( { key => 'core/config' } ) && !defined $none->{prepared}, 'nothing listed, nothing built' );
    File::Path::remove_tree( $t->{sandbox} );
    return 1;
}

sub test_verb_call_runs_bash_or_perl
{
    my ($self) = @_;
    my $perl = $self->verb_call('review');
    $self->eq_or_die( $perl->{exit}, 0, 'a ported verb runs through its module' );
    $self->match_or_die( "$perl->{out}$perl->{err}", qr/aapp review <word>/, 'and answers as the module does' );
    $self->eq_or_die( $self->verb_call( 'review', 'nosuch' )->{exit}, 1, 'its return value gives the exit' );
    my $bash = $self->verb_call( 'help', 'matrix' );
    $self->eq_or_die( $bash->{exit}, 0, 'a listed verb runs as aapp <verb>' );
    $self->match_or_die( "$bash->{out}$bash->{err}", qr/matrix/, 'with its arguments' );
    {
        local @AAPP::Tests::BASH_VERBS = ('review');
        my $listed = $self->verb_call( 'review', 'nosuch' );
        $self->eq_or_die( $listed->{exit}, 1, 'the list decides the path, not the module' );
    }
    my $error = dies_with( sub { $self->verb_call('nosuch') } );
    $self->match_or_die( $error // '', qr/unknown verb 'nosuch'/, 'an unknown verb dies naming it' );
    return 1;
}

sub test_call_config_is_for_that_call
{
    my ($self) = @_;
    my $set = $self->lib_call( { config => { 'aapp.integrate' => 'ff', 'remote.backup.url' => '/srv/backup.git' } }, 'config', 'get', 'aapp.integrate' );
    $self->eq_or_die( $set->{ret}[0], 'ff', 'the call reads the setting it was given' );
    my $remotes = $self->lib_call( { config => { 'remote.backup.url' => '/srv/backup.git' } }, 'config', 'remotes' );
    $self->eq_or_die( join( ' ', @{ $remotes->{ret} } ), 'backup', 'every reader of the settings sees it' );
    my $after = $self->lib_call( 'config', 'get', 'aapp.integrate' );
    $self->true_or_die( !defined $after->{ret}[0], 'the next call does not', $after->{ret}[0] );
    $self->fail_cmd( 'git', 'config', '--get', 'aapp.integrate' );
    return 1;
}

sub test_ported_events_wait_for_the_port
{
    my ($self) = @_;
    my $ran = 0;
    $self->eq_or_die( $self->ported_events( 'matrix', sub { $ran++; 0 } ), 1, 'a bash verb\'s checks wait' );
    $self->ported_events( 'matrix', sub { $ran++; 0 } );
    $self->eq_or_die( $ran, 0, 'and do not run' );
    $self->eq_or_die( "@{ $self->{pending} }", 'matrix', 'the verb is noted once' );
    $self->eq_or_die( $self->ported_events( 'review', sub { $ran++; 7 } ), 7, 'a ported verb\'s checks run' );
    my $line = AAPP::Tests::tap_line( { index => 3, key => 'core/x', name => 'test_x', desc => 'x', status => 'pass', pending => ['matrix'] } );
    $self->eq_or_die( $line, "ok 3 - x\n# events pending: matrix is still bash\n", 'the TAP line says what waits' );
    @{ $self->{pending} } = ();
    return 1;
}

sub test_json_holds_ignores_colon_spacing
{
    my ($self) = @_;
    my ( $pretty, $compact ) = ( qq{{\n  "kind": "message",\n  "id": "P-1"\n}}, '{"kind":"message","id":"P-1"}' );
    foreach my $json ( $pretty, $compact ) {
        $self->eq_or_die( AAPP::Tests::json_holds( $json, '"kind": "message"' ), 1, 'the spaced fragment is found' );
        $self->eq_or_die( AAPP::Tests::json_holds( $json, '"kind":"message"' ),  1, 'the compact fragment is found' );
        $self->eq_or_die( AAPP::Tests::json_holds( $json, '"kind": "commit"' ),  0, 'another value is not' );
    }
    $self->eq_or_die( AAPP::Tests::json_holds( undef, '"a": 1' ), 0, 'no text holds nothing' );
    return 1;
}

package AAPP::T::Core::TestEngine::Probe;

# The two tests test_pooled_file_runs_its_tests_in_one_copy runs: the first leaves a file in its copy, the
# second passes when it finds it and skips when not.

# Usage     : mark($self)
# Purpose   : Leaves a file in the test's copy.
# Returns   : 1
sub mark { my ($self) = @_; AAPP::Tests::write_text( "$self->{dir}/mark", "left\n" ); return 1; }

# Usage     : look($self)
# Purpose   : Looks for the file mark left.
# Returns   : 1 when found, else a skip.
sub look { my ($self) = @_; return -f "$self->{dir}/mark" ? 1 : $self->skip('a fresh copy'); }

package AAPP::T::Core::TestEngine;

AAPP::Tests::run_file(__FILE__) unless caller;
