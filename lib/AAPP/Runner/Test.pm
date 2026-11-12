package AAPP::Runner::Test;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Path     ();
use File::Spec     ();
use File::Temp     ();
use POSIX          ();
use Time::HiRes    ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL TEST_SANDBOX_PREFIX);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::Tests  ();

# The rules of the banner, the summary and a failed suite's output.
our $RULE      = '=' x 60;
our $THIN_RULE = '-' x 60;
our $BOX_RULE  = '─' x 60;

# The exit codes of a run stopped by INT and by TERM.
our %SIGNAL_EXIT = ( INT => 130, TERM => 143 );

# How long the scheduler sleeps while every running suite is busy, in seconds.
our $POLL = 0.1;

# Usage     : AAPP::Runner::Test->run([list] [strict] [quiet] [bail] [jobs <n>] [help] [verb [name…] | suite…])
# Purpose   : 'aapp test': runs the kit's own bash suites (tests/*_test.sh, tests/verbs/*.sh with their
#             parts), never the repository's (#92): up to the job count at once ('jobs <n>', else
#             aapp.testMode and aapp.testWorkers, else the CPU count), each in its own process group with
#             its output kept apart, the summary in selection order. INT or TERM stops every suite.
# Returns   : RETURN_OK when every selected suite passed; RETURN_FAIL otherwise.
sub run
{
    my ( $class, @args ) = @_;
    my $kit  = $ENV{AAPP_BASE} // '';
    my $dir  = "$kit/tests";
    my %opt  = ( verb => 0, filters => [], names => [] );
    while (@args) {
        my $arg = shift(@args);
        if ( $arg eq 'help' ) {
            help();
            return RETURN_OK;
        }
        if ( grep { $_ eq $arg } qw(list strict bail quiet verb) ) {
            $opt{$arg} = 1;
        } elsif ( $arg eq 'jobs' ) {
            my $n = shift(@args) // '';
            if ( $n !~ /^[1-9][0-9]*$/ ) {
                print STDERR "❌ [Test Runner] 'jobs' needs a positive number: aapp test jobs <n>.\n";
                return RETURN_FAIL;
            }
            $opt{jobs} = $n;
        } else {
            push @{ $opt{ $opt{verb} ? 'names' : 'filters' } }, $arg;
        }
    }
    $opt{quiet} = 1 if $AAPP::Runner::global_quiet;
    if ( !-d $dir ) {
        print STDERR "❌ [Test Runner] The kit at '$kit' has no 'tests/' directory; reinstall it with 'aapp install'.\n";
        return RETURN_FAIL;
    }
    $ENV{AAPP_TEST_SANDBOX_STRICT} = 1 if $opt{strict};
    my @flat  = sort glob("$dir/*_test.sh");
    my @verbs = map {"$_.sh"} sort map { s/\.sh$//r } glob("$dir/verbs/*.sh");
    if ( !@flat && !@verbs ) {
        print "ℹ️  No test suites found in '$dir'.\n";
        return RETURN_OK;
    }
    my @selected = select_suites( \%opt, $dir, \@flat, \@verbs ) or return RETURN_FAIL;
    return list_suites( $dir, @selected ) if $opt{list};
    my $tests = AAPP::Tests->new();
    my ( $rc, $jobs ) = $tests->run_workers( \%opt );
    return RETURN_FAIL if $rc != RETURN_OK;
    my $work = File::Temp::tempdir( TEST_SANDBOX_PREFIX . '-XXXXXX', TMPDIR => 1 );
    if ( !defined $jobs ) {
        File::Path::make_path("$work/run");
        local $tests->{sandbox} = $work;
        $jobs = $tests->default_jobs();
    }
    print "$RULE\n  🧪 AAPP Unified Test Runner\n  📍 Kit suites: $dir\n",
        '  🎯 Execution:  ' . scalar(@selected) . " suites selected | Jobs: $jobs | Sandbox Strict: " . ( ( $ENV{AAPP_TEST_SANDBOX_STRICT} // 0 ) eq '1' ? 'ON' : 'OFF' ) . "\n$RULE\n\n";
    my $result = run_suites( \%opt, $kit, $dir, $work, $jobs, @selected );
    File::Path::remove_tree($work);
    my %sum = %$result;
    print "\n$RULE\n  📊 Test Summary: $sum{passed}/" . scalar(@selected) . " suites passed ($sum{asserts_passed} passed, $sum{asserts_failed} failed) in $sum{seconds}s\n$RULE\n";
    print map {"$_\n"} @{ $sum{rows} }, $THIN_RULE if !$opt{quiet};
    print $sum{failed} ? "  ❌ $sum{failed} test suite(s) failed.\n" : "  🎉 All test suites passed cleanly!\n";
    my $mode = $opt{verb} ? 'verb' : @{ $opt{filters} } ? 'core' : 'all';
    AAPP::Logger::log_event( 'test', 'suite', {
        mode => $mode, jobs => $jobs + 0, total => scalar(@selected), passed => $sum{passed}, failed => $sum{failed}, duration_ms => $sum{ms},
    } );
    my $json = AAPP::Plan::hook_data( command => '"test"', event => '"suite"', mode => AAPP::JSON::json_str($mode),
        map { $_ => AAPP::JSON::json_num( $sum{$_} ) } qw(passed failed) );
    AAPP::Logger::print_msg( 'WARN', '[Test] A post-test hook failed; the run stands.' ) if AAPP::Plan::hook( 'post-test', $json ) != RETURN_OK;
    return $sum{failed} ? RETURN_FAIL : RETURN_OK;
}

# Usage     : my @suites = select_suites(\%opt, $dir, \@flat, \@verbs)
# Purpose   : The suites to run: with 'verb', the named verb suites with their parts (all without names);
#             else the flat suites matching a filter by file name, stem or substring (all of both sets
#             without filters).
# Returns   : The suite paths; empty after an error line.
sub select_suites
{
    my ( $opt, $dir, $flat, $verbs ) = @_;
    my @filters = @{ $opt->{filters} };
    my @out;
    if ( $opt->{verb} ) {
        if (@filters) {
            print STDERR "❌ [Test Runner] 'verb' selects verb suites only; flat suite names cannot follow it.\n";
            return;
        }
        foreach my $name ( @{ $opt->{names} } ) {
            if ( !-f "$dir/verbs/$name.sh" ) {
                print STDERR "❌ [Test Runner] No verb suite 'tests/verbs/$name.sh'.\n   Run 'aapp test list' to view available suites.\n";
                return;
            }
            push @out, "$dir/verbs/$name.sh", grep {-f} sort glob("$dir/verbs/$name.*.sh");
        }
        @out = @$verbs if !@{ $opt->{names} };
        print STDERR "❌ [Test Runner] No verb suites found in '$dir/verbs'.\n" if !@out;
        return @out;
    }
    return ( @$flat, @$verbs ) if !@filters;
    foreach my $suite (@$flat) {
        my $base = File::Basename::basename($suite);
        my $stem = $base =~ s/_test\.sh$//r;
        push @out, $suite if grep { $_ eq $base || $_ eq $stem || index( $base, $_ ) >= 0 } @filters;
    }
    if ( !@out ) {
        print "❌ [Test Runner] No test suites matched filter: @filters\n   Run 'aapp test list' to view available suites.\n";
    }
    return @out;
}

# Usage     : list_suites($dir, @suites)
# Purpose   : 'list': each suite with its description line; a verb's parts indented under it.
# Returns   : RETURN_OK
sub list_suites
{
    my ( $dir, @suites ) = @_;
    print "$RULE\n  📋 Available AAPP Test Suites (" . scalar(@suites) . " found)\n  📍 Directory: $dir\n$RULE\n";
    foreach my $suite (@suites) {
        my $label = label( $dir, $suite );
        if ( $label =~ m{^verb/.*\.} ) {
            print "      ↳ $label\n";
            next;
        }
        my $desc = '';
        if ( open( my $fh, '<:encoding(UTF-8)', $suite ) ) {
            while ( my $line = <$fh> ) {
                if ( $line =~ /^#\s*((?:Tests:|Automated).*?)\s*$/ ) {
                    $desc = $1;
                    last;
                }
            }
            close($fh);
        }
        printf( "  • \033[1m%-24s\033[0m%s\n", $label, $desc eq '' ? '' : " $desc" );
    }
    print "\n👉 Run all:              aapp test\n👉 Run specific suite:   aapp test <name>\n👉 Run one verb suite:   aapp test verb <verb>\n";
    return RETURN_OK;
}

# Usage     : my $label = label($dir, $suite)
# Purpose   : A suite's name in the output: verb/<name> for a verb suite, else its file name.
# Returns   : The label.
sub label
{
    my ( $dir, $suite ) = @_;
    return index( $suite, "$dir/verbs/" ) == 0 ? 'verb/' . File::Basename::basename($suite) =~ s/\.sh$//r : File::Basename::basename($suite);
}

# Usage     : my $sum = run_suites(\%opt, $kit, $dir, $work, $jobs, @suites)
# Purpose   : Runs the suites, up to $jobs at once, each 'bash <suite>' from the kit's root in its own
#             process group with its output in $work; prints a finished suite's output whole (quiet: its
#             row); with bail, starts no suite after a failure. INT or TERM stops them all and exits.
# Returns   : { passed, failed, asserts_passed, asserts_failed, seconds, ms, rows }
sub run_suites
{
    my ( $opt, $kit, $dir, $work, $jobs, @suites ) = @_;
    my $t0 = Time::HiRes::time();
    my %sum = ( passed => 0, failed => 0, asserts_passed => 0, asserts_failed => 0, rows => [] );
    my %running;
    my ( $next, $stop ) = ( 0, 0 );
    local $SIG{INT}  = sub { _stop( \%running, $work ); exit $SIGNAL_EXIT{INT}; };
    local $SIG{TERM} = sub { _stop( \%running, $work ); exit $SIGNAL_EXIT{TERM}; };
    while ( $next < @suites || %running ) {
        while ( !$stop && $next < @suites && keys(%running) < $jobs ) {
            my $pid = _start( $kit, $suites[$next], "$work/$next.out" );
            $running{$pid} = { i => $next, t0 => time() };
            $next++;
        }
        last if $stop && !%running;
        my $pid = waitpid( -1, POSIX::WNOHANG() );
        if ( $pid <= 0 || !$running{$pid} ) {
            Time::HiRes::sleep($POLL);
            next;
        }
        my $rc  = $? & 127 ? 128 + ( $? & 127 ) : $? >> 8;
        my $run = delete $running{$pid};
        my $i   = $run->{i};
        my $out = AAPP::Tests::read_text("$work/$i.out");
        print $out =~ /\n\z/ || $out eq '' ? $out : "$out\n" if !$opt->{quiet};
        my ( $pass, $fail ) = counts( $out, $rc );
        $sum{asserts_passed} += $pass;
        $sum{asserts_failed} += $fail;
        my $label = label( $dir, $suites[$i] );
        my $secs  = time() - $run->{t0};
        if ( $rc == 0 && $fail == 0 ) {
            $sum{passed}++;
            $sum{rows}[$i] = sprintf( "  \033[32m✔\033[0m %-26s (%d passed, %d failed) [%ds]", $label, $pass, $fail, $secs );
            print "$sum{rows}[$i]\n" if $opt->{quiet};
            next;
        }
        $sum{failed}++;
        $sum{rows}[$i] = sprintf( "  \033[31m✘\033[0m %-26s (%d passed, %d failed) [%ds] - FAILED (exit %d)", $label, $pass, $fail, $secs, $rc );
        print "$sum{rows}[$i]\n$BOX_RULE\n$out" . ( $out =~ /\n\z/ ? '' : "\n" ) . "$BOX_RULE\n" if $opt->{quiet};
        if ( $opt->{bail} && !$stop ) {
            print "\n🛑 [Bail] No further suites start after this failure; running ones finish.\n";
            $stop = 1;
        }
    }
    $sum{rows} = [ grep {defined} @{ $sum{rows} } ];
    my $secs = Time::HiRes::time() - $t0;
    $sum{seconds} = int($secs);
    $sum{ms}      = int( $secs * 1000 );
    return \%sum;
}

# Usage     : my ($passed, $failed) = counts($output, $exit)
# Purpose   : A suite's assertion counts from its output (colour codes removed): 'Results: N passed, M
#             failed', 'Passed: N … Failed: M', 'N passed … M failed' or 'passed=N … failed=M'; without
#             any, one pass or one failure by its exit.
# Returns   : The two counts.
sub counts
{
    my ( $out, $rc ) = @_;
    my $text = $out =~ s/\e\[[0-9;]*m//gr;
    foreach my $re ( qr/Results:\s*([0-9]+)\s*passed,\s*([0-9]+)\s*failed/, qr/Passed:\s*([0-9]+).*Failed:\s*([0-9]+)/s,
        qr/([0-9]+)\s*passed.*?([0-9]+)\s*failed/s, qr/passed=([0-9]+).*failed=([0-9]+)/s )
    {
        return ( $1, $2 ) if $text =~ $re;
    }
    return $rc == 0 ? ( 1, 0 ) : ( 0, 1 );
}

# Usage     : my $pid = _start($kit, $suite, $file)
# Purpose   : Starts 'bash <suite>' from the kit's root in a process group of its own, its output in $file.
# Returns   : The child's pid.
sub _start
{
    my ( $kit, $suite, $file ) = @_;
    my $pid = fork() // die "System: Cannot fork for $suite: $!\n";
    return $pid if $pid;
    POSIX::setpgid( 0, 0 );
    $SIG{INT} = $SIG{TERM} = 'DEFAULT';
    open( STDIN, '<', File::Spec->devnull() );
    open( STDOUT, '>', $file ) or POSIX::_exit(126);
    open( STDERR, '>&', \*STDOUT ) or POSIX::_exit(126);
    chdir($kit) or POSIX::_exit(126);
    { exec( 'bash', $suite ) };
    POSIX::_exit(127);
}

# Usage     : _stop(\%running, $work)
# Purpose   : Stops the running suites with everything they started, and removes the run's files.
# Returns   : 1
sub _stop
{
    my ( $running, $work ) = @_;
    foreach my $pid ( keys %$running ) {
        kill( 'TERM', -$pid ) or kill( 'TERM', $pid );
    }
    waitpid( $_, 0 ) foreach keys %$running;
    %$running = ();
    File::Path::remove_tree($work);
    return 1;
}

# Usage     : help()
# Purpose   : Prints the usage of 'aapp test'.
# Returns   : 1
sub help
{
    print <<'EOF';
Usage: aapp test [modifier] [suite-name...]
       aapp test [modifier] verb [verb-name...]

Run automated test suites across kit components with consolidated aggregation.

Modifiers (bare-word tokens; zero double-dash flags):
  (default)          Run all discovered test suites with standard output
  list               List all discovered test suites without running them
  strict             Enforce fail-closed sandbox containment (AAPP_TEST_SANDBOX_STRICT=1)
  quiet              Quiet output: suppress assertion stream, report suite status only
  bail               Start no further suite after the first failing one
  jobs <n>           Run up to <n> suites at once; default: aapp.testMode and
                     aapp.testWorkers, else the CPU count rounded down to a
                     multiple of 4 (below 4 CPUs, the CPU count); 'jobs 1' is serial
  help               Display this help text
  verb [name...]     Run contract-derived verb suites (tests/verbs/<name>.sh);
                     all of them when no name is given

Arguments:
  [suite-name...]    Specific test suite name or prefix to run (e.g. 'hooks', 'guard')
                     If omitted, every 'tests/*_test.sh' suite and every
                     'tests/verbs/*.sh' verb suite is executed.

Examples:
  aapp test                  Run all test suites
  aapp test hooks            Run only tests/hooks_test.sh
  aapp test strict           Run all suites with strict sandbox verification
  aapp test strict hooks     Run hooks suite with strict sandbox verification
  aapp test list             List all available test suites
  aapp test verb draft       Run only tests/verbs/draft.sh
  aapp test verb             Run every verb suite
  aapp test quiet            Run all suites with compact progress
  aapp test bail             Run suites and stop on the first failure
  aapp test jobs 1           Run suites one at a time
EOF
    return 1;
}

1;
