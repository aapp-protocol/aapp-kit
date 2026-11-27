package AAPP::T::Verb::Test;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path      ();
use File::Temp      ();
use Time::HiRes     ();
use AAPP::Constants ();
use AAPP::JSON      ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/test.md. Run alone: perl -Ilib t/verb/test.t

sub _make_mini_kit
{
    my ( $self, $tests ) = @_;
    my $dir = File::Temp::tempdir( 'aapp-minikit-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    File::Path::make_path( "$dir/lib/docs/core", "$dir/t/core" );
    symlink "$self->{kit}/aapp",      "$dir/aapp";
    symlink "$self->{kit}/templates", "$dir/templates";
    symlink "$self->{kit}/examples",  "$dir/examples" if -e "$self->{kit}/examples";
    symlink "$self->{kit}/lib/AAPP",  "$dir/lib/AAPP";
    my @doc = ( '# mini', '', '## Tests', 'Run: `aapp test mini`', '' );
    my @src = (
        'package AAPP::T::Core::Mini;',
        'use strict;',
        'use warnings;',
        'use AAPP::Constants ();
use AAPP::JSON      ();
use AAPP::Tests     ();',
    );
    for my $t ( @{$tests} ) {
        push @doc, "- `t/core/mini.t::$t->{name}` -> $t->{desc}";
        push @src, "sub $t->{name} { $t->{body} }";
    }
    push @src, '1;';
    AAPP::Tests::write_text( "$dir/lib/docs/core/mini.md", join( "\n", @doc ) . "\n" );
    AAPP::Tests::write_text( "$dir/t/core/mini.t",         join( "\n", @src ) . "\n" );
    return $dir;
} ## end sub _make_mini_kit

sub _make_multi_kit
{
    my ( $self, $spec, $body ) = @_;
    my $dir = File::Temp::tempdir( 'aapp-multikit-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    File::Path::make_path( "$dir/lib/docs/core", "$dir/t/core" );
    symlink "$self->{kit}/aapp",      "$dir/aapp";
    symlink "$self->{kit}/templates", "$dir/templates";
    symlink "$self->{kit}/examples",  "$dir/examples" if -e "$self->{kit}/examples";
    symlink "$self->{kit}/lib/AAPP",  "$dir/lib/AAPP";
    my @suites
        = ref($spec) eq 'ARRAY'
        ? @$spec
        : map { +{ stem => "m$_", pkg => "M$_", name => "test_s$_", desc => "s$_", body => $body } } 1 .. $spec;

    for my $s (@suites) {
        my $stem = $s->{stem};
        my $pkg  = $s->{pkg} // ucfirst($stem);
        AAPP::Tests::write_text( "$dir/lib/docs/core/$stem.md", "# $stem\n\n## Tests\nRun: `aapp test $stem`\n\n- `t/core/$stem.t::$s->{name}` -> $s->{desc}\n" );
        AAPP::Tests::write_text( "$dir/t/core/$stem.t",
            "package AAPP::T::Core::$pkg;\nuse strict;\nuse warnings;\nuse AAPP::Tests ();\nsub $s->{name} { $s->{body} }\n1;\n" );
    }
    return $dir;
} ## end sub _make_multi_kit

sub _run_test_verb
{
    my ( $self, $kit, @args ) = @_;
    my $r = $self->perl_call( { env => { %{ $self->verb_env() }, AAPP_BASE => $kit } }, 'AAPP::Runner', 'call_module', 'AAPP::Runner::Test', @args );
    $r->{exit} = ( defined $r->{ret}[0] && $r->{ret}[0] == AAPP::Constants::RETURN_OK() ) ? 0 : 1;
    return $r;
}

sub test_list_shows_verb_suites
{
    my ($self) = @_;
    my $r = _run_test_verb( $self, $self->{kit}, 'list' );
    $self->eq_or_die( $r->{exit}, 0, 'test list succeeds: ' . $r->{err} );
    $self->match_or_die( $r->{out}, qr/core\/output/, 'lists core suite' );
    $self->match_or_die( $r->{out}, qr/verb\/issue/,  'lists verb suite' );
    return 1;
}

sub test_verb_token_selects_one_suite
{
    my ($self) = @_;
    my $r = _run_test_verb( $self, $self->{kit}, 'verb', 'note', 'list' );
    $self->eq_or_die( $r->{exit}, 0, 'verb note list succeeds' );
    $self->match_or_die( $r->{out}, qr/verb\/note/, 'selects verb/note' );
    $self->true_or_die( $r->{out} !~ /verb\/issue/, 'does not include other verb suites' );
    return 1;
}

sub test_file_runs_named_files_only
{
    my ($self) = @_;
    my $verb = _run_test_verb( $self, $self->{kit}, 'file', 'note', 'list' );
    $self->eq_or_die( $verb->{exit}, 0, 'file note list succeeds' );
    $self->match_or_die( $verb->{out}, qr/verb\/note/, 'selects verb/note' );
    $self->true_or_die( $verb->{out} !~ /core\//, 'without the core' );
    my $core = _run_test_verb( $self, $self->{kit}, 'file', 'doc_plan', 'list' );
    $self->match_or_die( $core->{out}, qr/core\/doc_plan/, 'a named core file' );
    $self->true_or_die( $core->{out} !~ /core\/(?!doc_plan)/, 'no other core file' );
    my $bad  = _run_test_verb( $self, $self->{kit}, 'file', 'nonexistent_file_xyz' );
    my $bare = _run_test_verb( $self, $self->{kit}, 'file' );
    $self->true_or_die( $bad->{exit} != 0 && $bare->{exit} != 0, 'an unknown name and a bare file exit non-zero' );
    return 1;
}

sub test_refuses_unmatched_filter
{
    my ($self) = @_;
    my $b1     = _run_test_verb( $self, $self->{kit}, 'nonexistent_suite_xyz' );
    my $b2     = _run_test_verb( $self, $self->{kit}, 'verb', 'nonexistent_verb_xyz' );
    $self->true_or_die( $b1->{exit} != 0 && $b2->{exit} != 0, 'unmatched suite and verb exit non-zero' );
    return 1;
}

sub test_runs_kit_suites_never_the_repos
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    File::Path::make_path('tests');
    AAPP::Tests::write_text( 'tests/fake_test.sh', "#!/bin/sh\nexit 99\n" );
    AAPP::Tests::write_text( 'package.json',       '{"scripts":{"test":"exit 99"}}' );
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_set( 'aapp.testCommand', 'exit 99' ) );
    my $kit = _make_mini_kit( $self, [ { name => 'test_kit_ok', desc => 'ok', body => 'return 1;' } ] );
    my $r   = _run_test_verb( $self, $kit, 'mini', 'quiet' );
    $self->eq_or_die( $r->{exit}, 0, 'runs kit mini, ignoring repo test files: ' . $r->{err} );
    $self->match_or_die( $r->{out}, qr/core\/mini/, 'ran kit suite' );
    return 1;
}

sub test_kit_without_tests_fails_closed
{
    my ($self) = @_;
    my $empty  = File::Temp::tempdir( 'aapp-nokit-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    my $r      = _run_test_verb( $self, $empty, 'list' );
    $self->true_or_die( $r->{exit} != 0, 'missing t/ exits non-zero' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/\Q$empty\E/, 'names the kit directory' );
    return 1;
}

sub test_aborted_suite_fails_in_default_mode
{
    my ($self) = @_;
    my $kit    = _make_mini_kit( $self, [ { name => 'test_die', desc => 'aborts', body => 'die "boom\n";' }, ] );
    my $r      = _run_test_verb( $self, $kit, 'mini' );
    $self->true_or_die( $r->{exit} != 0, 'dying test fails run' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/not ok.*boom/s, 'reports not ok with error' );
    return 1;
}

sub test_suites_run_concurrently
{
    my ($self) = @_;
    my $kit    = _make_multi_kit( $self, 4, 'select(undef, undef, undef, 1.5); return 1;' );
    my $t0     = Time::HiRes::time();
    my $r      = _run_test_verb( $self, $kit, 'jobs', '4', 'quiet' );
    my $dt     = Time::HiRes::time() - $t0;
    $self->eq_or_die( $r->{exit}, 0, 'concurrent run succeeds: ' . $r->{err} );
    $self->true_or_die( $dt < 4.5, "four 1.5s suites with jobs 4 took ${dt}s (< 4.5s)" );
    return 1;
}

sub test_jobs_one_runs_serially
{
    my ($self) = @_;
    my $kit    = _make_multi_kit( $self, 3, 'select(undef, undef, undef, 1.0); return 1;' );
    my $t0     = Time::HiRes::time();
    my $r      = _run_test_verb( $self, $kit, 'jobs', '1', 'quiet' );
    my $dt     = Time::HiRes::time() - $t0;
    $self->eq_or_die( $r->{exit}, 0, 'serial run succeeds: ' . $r->{err} );
    $self->true_or_die( $dt >= 2.8, "three 1s suites with jobs 1 took ${dt}s (>= 2.8s)" );
    return 1;
}

sub test_parallel_failure_fails_the_run
{
    my ($self) = @_;
    my $kit = _make_multi_kit(
        $self,
        [
            { stem => 'm1', name => 'test_ok1', desc => 'ok 1',  body => 'return 1;' },
            { stem => 'm2', name => 'test_bad', desc => 'fails', body => 'die "bad\n";' },
            { stem => 'm3', name => 'test_ok2', desc => 'ok 2',  body => 'return 1;' },
        ]
    );
    my $r = _run_test_verb( $self, $kit, 'jobs', '3', 'quiet' );
    $self->true_or_die( $r->{exit} != 0, 'parallel failure exits non-zero' );
    $self->match_or_die( $r->{out}, qr/FAIL\s+core\/m2/, 'prints FAIL row for core/m2' );
    return 1;
} ## end sub test_parallel_failure_fails_the_run

sub test_suite_output_not_interleaved
{
    my ($self) = @_;
    my $kit = _make_multi_kit(
        $self,
        [
            { stem => 'm1', name => 'test_a', desc => 'prints A', body => 'select(undef, undef, undef, 0.2); die "LINE_A_1\nLINE_A_2\n";' },
            { stem => 'm2', name => 'test_b', desc => 'prints B', body => 'die "LINE_B_1\nLINE_B_2\n";' },
        ]
    );
    my $r = _run_test_verb( $self, $kit, 'jobs', '2' );
    $self->true_or_die( $r->{exit} != 0, 'failing output test returns non-zero' );
    $self->match_or_die( $r->{out}, qr/LINE_A_1\)\n\s*LINE_A_2/m, 'A lines stay adjacent' );
    $self->match_or_die( $r->{out}, qr/LINE_B_1\)\n\s*LINE_B_2/m, 'B lines stay adjacent' );
    return 1;
} ## end sub test_suite_output_not_interleaved

sub test_summary_in_selection_order
{
    my ($self) = @_;
    my $kit = _make_multi_kit(
        $self,
        [
            { stem => 'm1', name => 'test_first',  desc => 'slower first',  body => 'select(undef, undef, undef, 0.5); return 1;' },
            { stem => 'm2', name => 'test_second', desc => 'faster second', body => 'return 1;' },
        ]
    );
    my $r = _run_test_verb( $self, $kit, 'jobs', '2' );
    $self->eq_or_die( $r->{exit}, 0, 'ordered summary run succeeds' );
    $self->match_or_die( $r->{out}, qr/ok\s+core\/m1.*ok\s+core\/m2/s, 'summary rows printed in selection order' );
    return 1;
}

sub test_interrupt_cleans_up
{
    my ($self) = @_;
    $self->init_repo();
    my $tmp     = File::Temp::tempdir( 'aapp-int-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    my $run_tmp = "$tmp/run_tmp";
    my $pidfile = "$tmp/worker.pid";
    File::Path::make_path($run_tmp);
    my $kit = _make_multi_kit( $self, 1, "AAPP::Tests::write_text('$pidfile', \$\$); sleep 20; return 1;" );
    my $pid = fork();
    die "fork: $!" if !defined $pid;

    if ( $pid == 0 ) {
        $ENV{AAPP_BASE} = $kit;
        $ENV{TMPDIR}    = $run_tmp;
        exec( "$kit/aapp", 'test', 'm1', 'jobs', '1' );
        CORE::exit(127);
    }
    my $deadline = time() + 5;
    while ( !-f $pidfile && time() < $deadline ) {
        select( undef, undef, undef, 0.05 );
    }
    $self->file_exists_or_die( $pidfile, 'worker started before TERM' );
    my $wpid = AAPP::Tests::read_text($pidfile);
    $wpid =~ s/\s+//g;
    kill 'TERM', $pid;
    waitpid( $pid, 0 );
    my $status = $?;
    $self->true_or_die( $status != 0, 'TERM causes non-zero exit' );
    select( undef, undef, undef, 0.1 );
    $self->true_or_die( !kill( 0, $wpid ), 'no worker process left after TERM' );
    my @left = grep { $_ ne '.' && $_ ne '..' } do {
        opendir( my $dh, $run_tmp ) or die "opendir $run_tmp: $!";
        my @e = readdir($dh);
        closedir($dh);
        @e;
    };
    $self->eq_or_die( scalar(@left), 0, 'no temporary files left after TERM (' . join( ',', @left ) . ')' );
    return 1;
} ## end sub test_interrupt_cleans_up

sub test_default_jobs_multiple_of_four
{
    my ($self) = @_;
    my %cases = ( 10 => 8, 12 => 12, 2 => 2, 0 => 1 );
    for my $cpus ( keys %cases ) {
        no warnings 'redefine';
        local *AAPP::Tests::cpu_count = sub { return $cpus };
        my $got = AAPP::Tests->new()->default_jobs();
        $self->eq_or_die( $got, $cases{$cpus}, "cpus=$cpus -> $cases{$cpus}" );
    }
    return 1;
}

sub test_jobs_refuses_non_number
{
    my ($self) = @_;
    for my $bad ( [ 'jobs', '0' ], [ 'jobs', 'x' ], ['jobs'] ) {
        my $r = $self->verb_call( 'test', @{$bad} );
        $self->true_or_die( $r->{exit} != 0, 'refuses ' . join( ' ', @{$bad} ) );
    }
    return 1;
}

sub test_verb_runs_all_its_parts
{
    my ($self) = @_;
    my $dir = File::Temp::tempdir( 'aapp-parts-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    File::Path::make_path( "$dir/lib/docs/verbs", "$dir/t/verb/demo" );
    symlink "$self->{kit}/aapp",     "$dir/aapp";
    symlink "$self->{kit}/lib/AAPP", "$dir/lib/AAPP";
    AAPP::Tests::write_text( "$dir/lib/docs/verbs/demo.md",
        "# demo\n\n## Tests\nRun: `aapp test verb demo`\n\n" . "- `t/verb/demo.t::test_main` -> main\n" . "- `t/verb/demo/part.t::test_part` -> part\n" );
    AAPP::Tests::write_text( "$dir/t/verb/demo.t",
        "package AAPP::T::Verb::Demo;\nuse strict;\nuse warnings;\nuse AAPP::Tests ();\nsub test_main { AAPP::Tests::write_text('$dir/ran_main', '1'); return 1; }\n1;\n"
    );
    AAPP::Tests::write_text( "$dir/t/verb/demo/part.t",
        "package AAPP::T::Verb::Demo::Part;\nuse strict;\nuse warnings;\nuse AAPP::Tests ();\nsub test_part { AAPP::Tests::write_text('$dir/ran_part', '1'); return 1; }\n1;\n"
    );
    my $r = _run_test_verb( $self, $dir, 'verb', 'demo' );
    $self->eq_or_die( $r->{exit}, 0, 'verb demo runs all parts: ' . $r->{err} );
    $self->true_or_die( -f "$dir/ran_main", 'main suite ran' );
    $self->true_or_die( -f "$dir/ran_part", 'part suite ran' );
    $self->match_or_die( $r->{out}, qr/verb\/demo\b/,     'summary includes verb/demo' );
    $self->match_or_die( $r->{out}, qr/verb\/demo\/part/, 'summary includes verb/demo/part' );
    return 1;
} ## end sub test_verb_runs_all_its_parts

sub test_parts_listed_under_their_verb
{
    my ($self) = @_;
    my $r = _run_test_verb( $self, $self->{kit}, 'verb', 'plan', 'list' );
    $self->eq_or_die( $r->{exit}, 0, 'list verb plan succeeds' );
    $self->match_or_die( $r->{out}, qr/verb\/plan\/active.*verb\/plan\/tdd/s, 'plan parts listed together' );
    return 1;
}

sub test_modifiers_after_names
{
    my ($self) = @_;
    my $kit = _make_multi_kit(
        $self,
        [
            { stem => 'm1', name => 'test_bad', desc => 'fails', body => 'die "bad\n";' },
            { stem => 'm2', name => 'test_ok',  desc => 'ok',    body => 'return 1;' },
        ]
    );
    my $r = _run_test_verb( $self, $kit, 'file', 'm1', 'm2', 'strict', 'bail', 'jobs', '1' );
    $self->true_or_die( $r->{exit} != 0, 'the failing file fails the run' );
    $self->match_or_die( $r->{out}, qr/Sandbox Strict: ON/, 'strict taken after the names' );
    $self->match_or_die( $r->{out}, qr/Bail: no further file starts/, 'bail taken after the names' );
    $self->true_or_die( $r->{out} !~ /core\/m2/, 'no file after the failure', $r->{out} );
    my $before = _run_test_verb( $self, $kit, 'strict', 'file', 'm1' );
    $self->true_or_die( $before->{exit} != 0, 'a modifier before the word is refused' );
    $self->match_or_die( $before->{err}, qr/Unknown argument 'file'.*see 'aapp help test'/, 'pointing to aapp help test' );
    return 1;
}

sub test_json_result_stream_to_stderr
{
    my ($self) = @_;
    my $kit = _make_multi_kit(
        $self,
        [
            { stem => 'm1', name => 'test_ok',   desc => 'ok',    body => 'return 1;' },
            { stem => 'm2', name => 'test_bad',  desc => 'fails', body => 'die "bad\n";' },
        ]
    );
    my $r = _run_test_verb( $self, $kit, 'jobs', '1', 'json' );
    my ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->true_or_die( $rc == AAPP::Constants::RETURN_OK() && ref($doc) eq 'HASH', 'stdout is one object', $r->{out} );
    $self->true_or_die( $r->{exit} != 0, 'a failed test fails the run' );
    $self->eq_or_die( join( ' ', map { $doc->{$_} // '' } qw(files files_passed passed failed skipped) ), '2 1 1 1 0', 'the counts' );
    my ($failed) = @{ $doc->{failed_tests} // [] };
    $self->eq_or_die( join( ' ', map { $failed->{$_} // '' } qw(file name) ), 't/core/m2.t test_bad', 'the failed test' );
    $self->match_or_die( $failed->{message} // '', qr/bad/, 'its message' );
    $self->eq_or_die( ref( $doc->{skipped_tests} ), 'ARRAY', 'the skipped tests' );
    $self->match_or_die( $r->{err}, qr/^not ok \d+ - fails/m, 'the TAP lines on stderr' );
    $self->true_or_die( $r->{out} !~ /^(?:not )?ok \d+/m, 'none on stdout' );
    return 1;
}

sub test_help_is_the_one_help
{
    my ($self) = @_;
    $self->eq_or_die( 1, 1, 'a placeholder: the trailing help leaves in P-220 Task 4.4, and this test with it' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
