package AAPP::Tests;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd            ();
use Encode         ();
use File::Basename ();
use File::Copy     ();
use File::Find     ();
use File::Path     ();
use File::Spec     ();
use File::Temp     ();
use IO::Handle     ();
use POSIX          ();
use Storable       ();
use Time::HiRes    ();

use Fcntl qw(:flock SEEK_SET);

use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR TEST_WATCHDOG_SECONDS TEST_STOP_GRACE_SECONDS
    TEST_JOBS_STEP TEST_SANDBOX_PREFIX TEST_GIT_NAME TEST_GIT_EMAIL TEST_DEFAULT_BRANCH TEST_RECAP_LINES LOG_KEY
    TEST_MODE_KEY TEST_WORKERS_KEY DEFAULT_TEST_MODE TEST_MIN_WORKERS KIT_DIR_NAME %EXIT_FOR);
use AAPP::JSON        ();
use AAPP::Logger      ();
use AAPP::Paths       ();
use AAPP::Runner      ();
use AAPP::Signals     ();
use AAPP::Git         ();
use AAPP::Git::Config ();
use AAPP::Git::Index  ();
use AAPP::Doc::Head   ();

# The kit's test folder, as in any Perl project: t/<area>/<name>.t.
our $TEST_DIR = 't';

# Test areas: the selection word, its folder under t/, and the contracts naming its tests.
our @AREAS = ( [ 'core', 'core', 'lib/docs/core' ], [ 'verb', 'verb', 'lib/docs/verbs' ] );

# Libraries for lib_call: each a Perl module, called in a fork of the test process.
our %LIBRARIES = (
    util            => 'AAPP::Util',
    cache           => 'AAPP::Cache',
    runner          => 'AAPP::Runner',
    config          => 'AAPP::Config',
    paths           => 'AAPP::Paths',
    kit_files       => 'AAPP::KitFiles',
    system_install  => 'AAPP::SystemInstall',
    text            => 'AAPP::Text',
    json            => 'AAPP::JSON',
    output          => 'AAPP::Output',
    state           => 'AAPP::State',
    plan            => 'AAPP::Plan',
    issue           => 'AAPP::Issue',
    issue_id        => 'AAPP::IssueId',
    mini_plan       => 'AAPP::MiniPlan',
    commit_engine   => 'AAPP::CommitEngine',
    rebase          => 'AAPP::Rebase',
    health          => 'AAPP::Health',
    pickup          => 'AAPP::Pickup',
    hook_dispatcher => 'AAPP::HookDispatcher',
    attribution     => 'AAPP::Attribution',
    group_docs      => 'AAPP::GroupDocs',
    doc             => 'AAPP::Doc',
    doc_head        => 'AAPP::Doc::Head',
    doc_body        => 'AAPP::Doc::Body',
    doc_targets     => 'AAPP::Doc::Targets',
    doc_ledger      => 'AAPP::Doc::Ledger',
    doc_plan        => 'AAPP::Doc::Plan',
    doc_group       => 'AAPP::Doc::Group',
    lease              => 'AAPP::Lease',
    ledger             => 'AAPP::Ledger',
    ledger_archive     => 'AAPP::Ledger::Archive',
    ledger_aborted     => 'AAPP::Ledger::Aborted',
    ledger_plan_queue  => 'AAPP::Ledger::PlanQueue',
    ledger_issues      => 'AAPP::Ledger::Issues',
    ledger_issue_queue => 'AAPP::Ledger::IssueQueue',
);

# The kit's template for each document type, under the templates' home (AAPP::Paths::template_path).
our %TYPE_TEMPLATE = (
    plan      => 'documents/plan-template.md',
    group     => 'documents/group-template.md',
    miniplan  => 'documents/miniplan-template.md',
    amendment => 'documents/amendment-template.md',
);

# Kit parts installed into a sandbox kit, next to the aapp executable: what an install ships (no tests).
our @KIT_PARTS = qw(lib templates examples);

# The log file name a test repository gets (aapp.logFile, in its common git dir); calls slice it.
our $LOG_FILE_NAME = 'aapp.log';

# The folder of a sandbox holding one snapshot per action run, A<nnn>.json.
our $STATE_DIR_NAME = 'state';

# The folder of a pooled file's copy of the prepared repository holding that copy's action snapshots.
our $POOL_STATE_DIR_NAME = '.state';

# The parts of a call result an action snapshot keeps.
our @SNAPSHOT_CALL_KEYS = qw(exit out err ret events log_lines);

# The folder of the action modules, one per epoch: t/actions/E<n>.pm, package AAPP::T::Actions::E<n>.
our $ACTIONS_FOLDER = 'actions';

# The sandbox folder of the action worker's snapshots, which the checks of %NEEDS files wait for.
our $ACTIONS_DIR_NAME = 'actions';

# The marker the action worker leaves there when it has run every action it was given.
our $ACTIONS_DONE = '.done';

# How often a waiting check looks for its action's snapshot, in seconds.
our $ACTION_POLL_SECONDS = 0.05;

# The kit this module belongs to, resolved when it loads: a test that changes directory later still finds
# it, also when the module was loaded through a relative -Ilib.
our $KIT_ROOT = Cwd::abs_path( File::Basename::dirname( Cwd::abs_path(__FILE__) ) . '/../..' );

# The epochs of the prepared repository, in their order: an action depends only on actions of its
# epoch or an earlier one.
our @EPOCHS = qw(E0 E1 E2 E3 E4 E5 E6 E7);

# Registered actions: id => { epoch, depends, code }. Test modules register theirs when loaded.
our %ACTIONS;

# The pools of the prepared repository (AAPP::TestRepo) each test file needs, by '<area>/<file>'. The
# run builds the union of the selected files' pools once; each listed file starts from a copy of it
# (prepared_repo), which all its tests share. A file not listed keeps its own fixture. Checked when the
# tests load.
our %POOLS = (
    'core/hooks'          => ['K'],
    'core/integrate'      => ['K'],
    'core/rebase'         => ['K'],
    'core/worktree_hooks' => ['K'],
    'verb/pickup'         => ['L'],
);

# The folder of a sandbox holding the run's prepared repository (repo/, origin.git, comp-*, edges/).
our $PREPARED_DIR_NAME = 'prepared';

# Environment a test never inherits from its caller (a git hook, an aapp run).
our @ENV_DROP_PREFIXES = qw(GIT_ AAPP_);

# Kit variables outside those prefixes that the kit and the bash suites read before the current directory.
our @ENV_DROP_NAMES = qw(REPO_ROOT PLANS_DIR);

# The words aapp.testMode takes: parallel runs files on several workers, linear on one.
our @TEST_MODES = qw(parallel linear);

# The summary line's title; the test gate prints from this line to the end.
our $SUMMARY_TITLE = 'Test Summary';

my $RULE = '=' x 60;

# Usage     : AAPP::Tests::run_file(__FILE__) unless caller;   (the last line of a t/<area>/<name>.t)
# Purpose   : Runs one test file alone, as 'prove -l t/' or 'perl -Ilib t/core/output.t' does: its tests
#             in contract order, numbered 1..N after a TAP plan, the recap as TAP comments.
# Returns   : Does not return.
sub run_file
{
    my ($file) = @_;
    AAPP::Signals::install();
    binmode( $_, ':encoding(UTF-8)' ) for \*STDOUT, \*STDERR;
    STDOUT->autoflush(1);
    STDERR->autoflush(1);

    # 'perl -Ilib t/...' puts a relative lib on @INC; tests change directory, so it is made absolute first.
    @INC = map { ref($_) || File::Spec->file_name_is_absolute($_) ? $_ : File::Spec->rel2abs($_) } @INC;
    my $self = __PACKAGE__->new();
    $self->{tap} = 1;
    $AAPP::Runner::return = RETURN_FAIL;

    # The file runs as the program already: load_tests must not compile it a second time.
    my $abs = Cwd::abs_path($file);
    $INC{$abs} = $abs;
    if ( $self->load_tests() ) {
        my $n     = 0;
        my @tests = map { +{ %{$_}, index => ++$n } } grep { Cwd::abs_path( $_->{file} ) eq $abs } @{ $self->{tests} };
        if (@tests) {
            $AAPP::Runner::return = $self->run_tests( { jobs => 1 }, @tests );
            AAPP::Logger::print_msg( $AAPP::Runner::return == RETURN_OK ? RETURN_OK : RETURN_FAIL, $self->{summary}{message}, 0 ) if $self->{summary};
        } else {
            AAPP::Logger::print_msg( RETURN_FAIL, "No contract names a test of $file.", 0 );
        }
    }

    # A run stopped before its plan says why in TAP's own words, so prove shows it.
    print "Bail out! $file: see the [ ERROR ] lines above.\n" if $AAPP::Runner::return != RETURN_OK && !$self->{planned};
    AAPP::Runner::exit_code();
    return;
} ## end sub run_file

# Usage     : my $tests = AAPP::Tests->new()
# Purpose   : The harness object: the kit it tests, and the state of one run. Each test gets it as $self.
# Returns   : The object.
sub new
{
    my ( $class, %opt ) = @_;
    return bless { kit => $opt{kit} || $ENV{AAPP_BASE} || $KIT_ROOT, owner => $$, live => {}, counter => 0 }, $class;
}

# Usage     : my ($rc, $summary_or_message) = $tests->run_cli(\%opt)
# Purpose   : Checks every contract against its module both ways, then lists or runs the tests the
#             options select (select, verbs, files; strict, quiet, bail, list, jobs).
# Returns   : (RETURN_OK, $summary) when every selected test passed or was skipped, (RETURN_FAIL, $summary)
#             when one failed; (RETURN_FAIL, $message) when nothing ran ('' after the [ ERROR ] lines of a
#             contract check).
sub run_cli
{
    my ( $self, $opt ) = @_;
    if ( $^O eq 'MSWin32' ) {
        return ( RETURN_FAIL, 'aapp test needs a POSIX Perl (fork and process groups): run it from Git Bash, WSL, Linux, macOS or BSD.' );
    }
    $self->load_tests() or return ( RETURN_FAIL, '' );
    my @selected = $self->select_tests($opt);
    if ( !@selected ) {
        return ( RETURN_FAIL, $self->{refusal} );
    }
    if ( $opt->{list} ) {
        print_list(@selected);
        return ( RETURN_OK, { listed => [ map { "$TEST_DIR/$_->{key}.t::$_->{name}" } @selected ] } );
    }
    my $rc = $self->run_tests( $opt, @selected );
    return ( $rc, $self->{summary} // {} );
}

# Usage     : $tests->load_tests() or return RETURN_FAIL
# Purpose   : Reads every contract's '## Tests' lines naming t/<area>/<name>.t::test_<name>, loads
#             each test file, and checks both ways: every listed test is a sub, every test_ sub is listed.
# Returns   : 1, or 0 after an [ ERROR ] line per mismatch.
sub load_tests
{
    my ($self) = @_;
    my ( @tests, @errors, %listed, %file_order );
    foreach my $area (@AREAS) {
        my ( $word, $folder, $docs ) = @{$area};
        foreach my $contract ( sort glob("$self->{kit}/$docs/*.md") ) {
            my $rel = "$docs/" . File::Basename::basename($contract);
            foreach my $entry ( contract_tests($contract) ) {
                my ( $entry_folder, $stem, $name, $desc ) = @{$entry};
                my $ident = "$TEST_DIR/$entry_folder/$stem.t::$name";
                if ( $entry_folder ne $folder ) {
                    push @errors, "$rel: '$ident' is not a file of $TEST_DIR/$folder/";
                    next;
                }
                if ( $listed{$ident}++ ) {
                    push @errors, "$rel: '$ident' is listed twice";
                    next;
                }
                $file_order{"$folder/$stem"} //= scalar keys %file_order;
                push @tests, { area => $word, folder => $folder, module => $stem, name => $name, desc => $desc, contract => $rel };
            }
        } ## end foreach my $contract ( sort...)
    } ## end foreach my $area (@AREAS)
    push @errors, $self->load_actions();
    my %package_of;
    foreach my $area (@AREAS) {
        my ( $word, $folder, $docs ) = @{$area};
        foreach my $file ( sort( glob("$self->{kit}/$TEST_DIR/$folder/*.t"), glob("$self->{kit}/$TEST_DIR/$folder/*/*.t") ) ) {
            my $stem    = substr( $file, length("$self->{kit}/$TEST_DIR/$folder/") ) =~ s/\.t$//r;
            my $rel     = "$TEST_DIR/$folder/$stem.t";
            my $package = test_package( $folder, $stem );
            my $loaded  = eval { require $file; 1 };
            if ( !$loaded ) {
                push @errors, "$rel does not load: " . ( $@ =~ s/\s+$//r );
                next;
            }
            if ( !package_stash($package) ) {
                push @errors, "$rel does not declare package $package";
                next;
            }
            $package_of{"$folder/$stem"} = $package;
            foreach my $sub ( test_subs($package) ) {
                push @errors, "${rel}::$sub is named by no contract ($docs/)" if !$listed{"${rel}::$sub"};
            }
        } ## end foreach my $file ( sort( glob...))
    } ## end foreach my $area (@AREAS)
    foreach my $test (@tests) {
        my $key     = "$test->{folder}/$test->{module}";
        my $package = $package_of{$key};
        if ( !defined $package ) {
            push @errors, "$test->{contract}: names $TEST_DIR/$key.t, which does not exist";
            next;
        }
        if ( !$package->can( $test->{name} ) ) {
            push @errors, "$test->{contract}: '$test->{name}' is not a sub of $TEST_DIR/$key.t";
            next;
        }
        $test->{package} = $package;
        $test->{key}     = $key;
        $test->{file}    = "$self->{kit}/$TEST_DIR/$key.t";
        if ( my $needs = package_needs($package) ) {
            $test->{needs_file} = 1;
            $test->{needs}      = $needs->{ $test->{name} } if $needs->{ $test->{name} };
        }
    } ## end foreach my $test (@tests)
    push @errors, $self->pool_errors( \%package_of );
    push @errors, needs_errors( \%package_of );
    if (@errors) {
        AAPP::Logger::print_msg( RETURN_FAIL, $_, 1 ) for @errors;
        AAPP::Logger::print_msg( RETURN_FAIL, 'Contracts and test files disagree; nothing was run.', 1 );
        return 0;
    }
    my $n       = 0;
    my @ordered = map { $_->[1] } sort { $a->[0] <=> $b->[0] } map { [ $file_order{ $_->{key} }, $_ ] } @tests;
    $_->{index}    = ++$n for @ordered;
    $self->{tests} = \@ordered;
    return 1;
} ## end sub load_tests

# Usage     : my @errors = $tests->load_actions()
# Purpose   : Loads the action modules, t/actions/E<n>.pm in epoch order, before the test files: each
#             registers its epoch's actions (register_action), which any test file's checks may need.
# Returns   : One line per module that does not load or does not declare AAPP::T::Actions::<name>.
sub load_actions
{
    my ($self) = @_;
    my @errors;
    foreach my $file ( sort glob("$self->{kit}/$TEST_DIR/$ACTIONS_FOLDER/*.pm") ) {
        my $stem = File::Basename::basename( $file, '.pm' );
        my $rel  = "$TEST_DIR/$ACTIONS_FOLDER/$stem.pm";
        if ( !eval { require $file; 1 } ) {
            push @errors, "$rel does not load: " . ( $@ =~ s/\s+$//r );
            next;
        }
        push @errors, "$rel does not declare package AAPP::T::Actions::$stem" if !package_stash("AAPP::T::Actions::$stem");
    }
    return @errors;
}

# Usage     : my $needs = package_needs('AAPP::T::Verb::Plan::Done')
# Purpose   : A test file's %NEEDS: for each check, the actions whose snapshots it reads.
# Returns   : The hash ref, or undef when the file declares none.
sub package_needs
{
    my ($package) = @_;
    my $glob = ( package_stash($package) // {} )->{NEEDS};
    return defined $glob && *{$glob}{HASH} && %{ *{$glob}{HASH} } ? *{$glob}{HASH} : undef;
}

# Usage     : my @errors = needs_errors(\%package_of)
# Purpose   : Checks each file's %NEEDS: every key a test of the file, every value a list of registered
#             actions; a file in %POOLS runs its own actions and declares none.
# Returns   : One line per fault.
sub needs_errors
{
    my ($package_of) = @_;
    my @errors;
    foreach my $key ( sort keys %{$package_of} ) {
        my $package = $package_of->{$key};
        my $needs   = package_needs($package) // next;
        my $at      = "$TEST_DIR/$key.t %NEEDS";
        if ( $POOLS{$key} ) {
            push @errors, "$at: a file in \%POOLS runs its own actions; it declares no %NEEDS";
            next;
        }
        foreach my $name ( sort keys %{$needs} ) {
            if ( $name !~ /^test_\w+$/ || !$package->can($name) ) {
                push @errors, "$at: '$name' is not a test of the file";
                next;
            }
            my $ids = $needs->{$name};
            if ( ref($ids) ne 'ARRAY' || !@{$ids} ) {
                push @errors, "$at: '$name' must name its actions in a list";
                next;
            }
            push @errors, map { "$at: '$name' needs $_, which no action module registers" } grep { !$ACTIONS{$_} } @{$ids};
        }
    } ## end foreach my $key ( sort keys...)
    return @errors;
} ## end sub needs_errors

# Usage     : my @ids = needed_actions(@tests)
# Purpose   : The actions the selected checks need (%NEEDS) and every action those depend on, each once,
#             in epoch order (then id order).
# Returns   : The action ids.
sub needed_actions
{
    my (@tests) = @_;
    my %need;
    my @todo = map { @{ $_->{needs} // [] } } @tests;
    while (@todo) {
        my $id = shift @todo;
        next if $need{$id}++;
        push @todo, @{ ( $ACTIONS{$id} // {} )->{depends} // [] };
    }
    my %rank = map  { ( $EPOCHS[$_] => $_ ) } 0 .. $#EPOCHS;
    my @ids  = sort { ( $rank{ $ACTIONS{$a}{epoch} } <=> $rank{ $ACTIONS{$b}{epoch} } ) || $a cmp $b } grep { $ACTIONS{$_} } keys %need;
    return @ids;
}

# Usage     : my @errors = pool_errors(\%package_of)
# Purpose   : Checks %POOLS: each entry names a test file that exists ('<area>/<file>') and only pools
#             AAPP::TestRepo knows.
# Returns   : One line per fault.
sub pool_errors
{
    my ( $self, $package_of ) = @_;
    return if !%POOLS || $self->{kit} ne $KIT_ROOT;
    require AAPP::TestRepo;
    my %known = map { ( $_->[0] => 1 ) } @AAPP::TestRepo::POOLS;
    my $names = join( ' ', map { $_->[0] } @AAPP::TestRepo::POOLS );
    my @errors;
    foreach my $key ( sort keys %POOLS ) {
        if ( !$package_of->{$key} ) {
            push @errors, "AAPP::Tests %POOLS: '$key' names $TEST_DIR/$key.t, which does not exist";
            next;
        }
        my $pools = $POOLS{$key};
        if ( $package_of->{$key}->can('own_sandbox') ) {
            push @errors, "AAPP::Tests %POOLS: '$key' asks for its own sandbox; a prepared repository is copied from the run's sandbox";
            next;
        }
        if ( ref($pools) ne 'ARRAY' || !@{$pools} ) {
            push @errors, "AAPP::Tests %POOLS: '$key' must name its pools in a list (pools are $names)";
            next;
        }
        push @errors, map { "AAPP::Tests %POOLS: '$key' names pool '$_'; pools are $names" } grep { !$known{$_} } @{$pools};
    } ## end foreach my $key ( sort keys...)
    return @errors;
} ## end sub pool_errors

# Usage     : my @pools = pools_for(@modules)
# Purpose   : The pools the given test modules need together (%POOLS, or a module's own 'pools' list,
#             as the action worker's), each once, in AAPP::TestRepo order.
# Returns   : The pool letters; empty when none of them is listed.
sub pools_for
{
    my (@modules) = @_;
    my %need = map { ( $_ => 1 ) } map { @{ $_->{pools} // $POOLS{ $_->{key} } // [] } } @modules;
    return if !%need;
    require AAPP::TestRepo;
    return grep { $need{$_} } map { $_->[0] } @AAPP::TestRepo::POOLS;
}

# Usage     : my $package = test_package('core', 'pre-commit')
# Purpose   : The package a test file declares: AAPP::T::<Area>::<Name>, each part of the file name
#             capitalised ('pre-commit' -> 'PreCommit', 'done.worktree' -> 'DoneWorktree'); a file in a
#             subfolder adds the folder ('plan/freeze-start' -> AAPP::T::Verb::Plan::FreezeStart).
# Returns   : The package name.
sub test_package
{
    my ( $folder, $stem ) = @_;
    return 'AAPP::T::' . ucfirst($folder) . '::' . join(
        '::',
        map {
            join( '', map { ucfirst } split( /[^A-Za-z0-9]+/, $_ ) )
        } split( m{/}, $stem )
    );
}

# Usage     : my @entries = contract_tests($contract_file)
# Purpose   : The '## Tests' lines of one contract that name a Perl test file in t/.
# Returns   : A list of [area folder, file name without .t, test name, description].
sub contract_tests
{
    my ($file) = @_;
    open( my $fh, '<:encoding(UTF-8)', $file ) or die "AAPP: cannot read $file: $!\n";
    my ( $in_tests, @entries );
    while ( my $line = <$fh> ) {
        chomp($line);
        if ( $line =~ /^## / ) {
            $in_tests = $line =~ /^## Tests\s*$/;
            next;
        }
        if ( $in_tests && $line =~ m{^- `\Q$TEST_DIR\E/(\w+)/([\w.-]+(?:/[\w.-]+)?)\.t::(test_\w+)` -> (.+)$} ) {
            push @entries, [ $1, $2, $3, $4 ];
        }
    }
    close($fh);
    return @entries;
} ## end sub contract_tests

# Usage     : my @names = test_subs('AAPP::Core::Output')
# Purpose   : The test_<name> subs a test module defines.
# Returns   : The sub names, sorted.
sub test_subs
{
    my ($package) = @_;
    my $stash     = package_stash($package) // {};
    my @names     = sort grep { /^test_\w+$/ && $package->can($_) } keys %{$stash};
    return @names;
}

# Usage     : my $stash = package_stash('AAPP::Core::Output')
# Purpose   : A package's symbol table, reached through %main:: one name part at a time.
# Returns   : A hash reference, or undef when the package does not exist.
sub package_stash
{
    my ($package) = @_;
    my $stash = \%main::;
    foreach my $part ( split( /::/, $package ) ) {
        my $glob = $stash->{"${part}::"} // return;
        $stash = *{$glob}{HASH} // return;
    }
    return $stash;
}

# Usage     : my @tests = $tests->select_tests($opt)
# Purpose   : The tests the selectors name, in list order: an area, a module, a list number, or text
#             in a test's name or description; or the verb modules 'verb' names. A selection holding
#             any test outside the core holds every core test too.
# Returns   : The selected tests; empty when none matches, the reason in $tests->{refusal}.
sub select_tests
{
    my ( $self, $opt ) = @_;
    $self->{refusal} = '';
    my @all = @{ $self->{tests} };
    my %picked;
    if ( defined $opt->{verbs} ) {
        my @verb = grep { $_->{area} eq 'verb' } @all;
        if ( !@{ $opt->{verbs} } ) {
            $picked{ $_->{index} } = 1 for @verb;
        }
        foreach my $name ( @{ $opt->{verbs} } ) {
            my @match = grep { module_matches( $_->{module}, $name ) } @verb;
            if ( !@match ) {
                $self->{refusal} = "No verb file for '$name' ($TEST_DIR/verb/).";
                return;
            }
            $picked{ $_->{index} } = 1 for @match;
        }
    } elsif ( defined $opt->{files} ) {
        foreach my $name ( @{ $opt->{files} } ) {
            my @match = grep { module_matches( $_->{module}, $name ) } @all;
            if ( !@match ) {
                $self->{refusal} = "No test file for '$name' ($TEST_DIR/). See: aapp test list";
                return;
            }
            $picked{ $_->{index} } = 1 for @match;
        }

        # The named files and nothing else: a core file when it is named, never the whole core (D9 aside).
        return grep { $picked{ $_->{index} } } @all;
    } elsif ( !@{ $opt->{select} } ) {
        $picked{ $_->{index} } = 1 for @all;
    }
    my %area = map { $_->[0] => 1 } @AREAS;
    foreach my $token ( @{ $opt->{select} } ) {
        my @match;
        if ( $area{$token} ) {
            @match = grep { $_->{area} eq $token } @all;
        } elsif ( my @module = grep { module_matches( $_->{module}, $token ) } @all ) {
            @match = @module;
        } elsif ( $token =~ /^[0-9]+$/ ) {
            @match = grep { $_->{index} == $token } @all;
        } else {
            @match = grep { index( lc( $_->{name} ), lc($token) ) >= 0 || index( lc( $_->{desc} ), lc($token) ) >= 0 } @all;
        }
        if ( !@match ) {
            $self->{refusal} = "No test matches '$token'. See: aapp test list";
            return;
        }
        $picked{ $_->{index} } = 1 for @match;
    } ## end foreach my $token ( @{ $opt...})

    # Other files test code the core tests share: a run of any of them runs the whole core too (D9).
    if ( grep { $picked{ $_->{index} } && $_->{area} ne 'core' } @all ) {
        $picked{ $_->{index} } = 1 for grep { $_->{area} eq 'core' } @all;
    }
    my @selected = grep { $picked{ $_->{index} } } @all;
    if ( !@selected ) {
        $self->{refusal} = "No tests selected: no contract names a $TEST_DIR/ file of this selection.";
    }
    return @selected;
} ## end sub select_tests

# Usage     : if ( module_matches('plan/done', 'plan') ) { ... }
# Purpose   : Whether a selector names a test file: its name compared loosely (squash), or the folder
#             it is in ('plan' names every t/verb/plan/<word>.t).
# Returns   : 1 or ''.
sub module_matches
{
    my ( $module, $name ) = @_;
    return squash($module) eq squash($name) || index( lc($module), lc($name) . '/' ) == 0 ? 1 : '';
}

# Usage     : my $key = squash('pre-commit')
# Purpose   : A module or verb name compared loosely: lowercase, letters and digits only.
# Returns   : The squashed name.
sub squash
{
    my ($name) = @_;
    return lc($name) =~ s/[^a-z0-9]//gr;
}

# Usage     : print_list(@tests)
# Purpose   : Prints the tests by module, each with its list number and description.
# Returns   : 1
sub print_list
{
    my (@tests) = @_;
    my $module = '';
    foreach my $test (@tests) {
        if ( $test->{key} ne $module ) {
            $module = $test->{key};
            print "  $module\n";
        }
        printf "  %5d  %s -> %s\n", $test->{index}, $test->{name}, $test->{desc};
    }
    printf "  %d test(s) in %d file(s)\n", scalar(@tests), scalar( modules(@tests) );
    return 1;
}

# Usage     : my @modules = modules(@tests)
# Purpose   : Groups tests by their module, keeping the order.
# Returns   : A list of { key, package, tests => [...] }.
sub modules
{
    my (@tests) = @_;
    my ( @modules, %at );
    foreach my $test (@tests) {
        if ( !defined $at{ $test->{key} } ) {
            push @modules, { key => $test->{key}, package => $test->{package}, tests => [] };
            $at{ $test->{key} } = $#modules;
        }
        push @{ $modules[ $at{ $test->{key} } ]{tests} }, $test;
    }
    return @modules;
}

# Usage     : my $rc = $tests->run_tests($opt, @tests)
# Purpose   : Builds the run's sandbox, runs one worker per module (up to 'jobs' at once, each in its
#             own process group), prints each module's results as it ends, then the summary and recap.
# Returns   : RETURN_OK when nothing failed, RETURN_FAIL otherwise.
sub run_tests
{
    my ( $self, $opt, @tests ) = @_;
    my @modules = modules(@tests);
    my $wall0   = Time::HiRes::time();
    my @cpu0    = times();

    # Read before the sandbox replaces HOME: the developer's own settings choose the workers.
    my ( $rc, $jobs, $mode ) = $self->run_workers($opt);
    return RETURN_FAIL if $rc != RETURN_OK;
    AAPP::Signals::add_cleanup( sub { $self->stop_live(); $self->remove_sandbox(); } );
    $self->make_sandbox() or return RETURN_ERROR;
    if ( $opt->{strict} ) {
        $ENV{AAPP_TEST_SANDBOX_STRICT} = 1;
    }
    $jobs //= $self->default_jobs();
    $jobs = @modules if $jobs > @modules;
    my @actions      = needed_actions(@tests);
    my @action_pools = map { @{ $ACTIONS{$_}{pools} } } @actions;
    $self->build_prepared( @modules, @action_pools ? { key => 'actions', pools => \@action_pools } : () ) or return RETURN_FAIL;

    if ( $self->{tap} ) {
        print '1..' . scalar(@tests) . "\n";
        $self->{planned} = 1;
    }
    print "$RULE\n";
    print "  AAPP Perl Test Engine\n";
    print "  Kit tests: $self->{kit}/$TEST_DIR\n";
    printf "  Execution: %d tests in %d files | Workers: %d (%s) | Sandbox Strict: %s\n", scalar(@tests), scalar(@modules), $jobs,
        $mode, $opt->{strict} ? 'ON' : 'OFF';
    print "$RULE\n";

    my %queue = ( core => [ grep { is_core($_) } @modules ], rest => [ grep { !is_core($_) } @modules ] );
    my ( %running, %row_for, $actions_row, @failed, @skipped );
    my %count = ( pass => 0, fail => 0, skip => 0 );
    my ( $modules_passed, $stop ) = ( 0, 0 );

    # The actions the checks need run once, on a worker of their own beside the files' workers.
    my $actions_pid = @actions ? $self->start_actions( \@actions ) : undef;
    if ( @actions && !defined $actions_pid ) {
        $stop        = 1;
        $actions_row = '  FAIL  actions                      cannot start the action worker';
    }
    while ( @{ $queue{core} } || @{ $queue{rest} } || %running || $actions_pid ) {
        while ( !$stop ) {
            my %busy = ( core => scalar( grep { is_core($_) } values %running ) );
            $busy{rest} = keys(%running) - $busy{core};
            my $lane   = next_lane( \%queue, \%busy, $jobs ) // last;
            my $module = shift @{ $queue{$lane} };
            my $pid    = $self->start_worker( $module, $opt );
            if ( !defined $pid ) {
                $stop = 1;
                $row_for{ $module->{key} } = sprintf( '  FAIL  %-28s cannot start a worker', $module->{key} );
                last;
            }
            $running{$pid} = $module;
        }
        last if !%running && !$actions_pid;
        my $pid = waitpid( -1, 0 );
        if ( $actions_pid && $pid == $actions_pid ) {
            my $status = $?;
            delete $self->{live}{$pid};
            kill 'KILL', -$pid;
            undef $actions_pid;
            $actions_row = $self->actions_row( scalar(@actions), $status );
            print "$actions_row\n" if $opt->{quiet};
            next;
        }
        next if $pid <= 0 || !$running{$pid};
        my $status = $?;
        my $module = delete $running{$pid};
        delete $self->{live}{$pid};
        kill 'KILL', -$pid;
        my $result = $self->worker_result( $module, $status );

        my %n = ( pass => 0, fail => 0, skip => 0 );
        foreach my $r ( @{ $result->{tests} } ) {
            $n{ $r->{status} }++;
            push @failed,  $r if $r->{status} eq 'fail';
            push @skipped, $r if $r->{status} eq 'skip';
            print tap_line($r) if !$opt->{quiet};
        }
        $count{$_} += $n{$_} for keys %n;
        my $ok  = !$n{fail} && !$result->{error};
        my $row = sprintf(
            '  %-4s  %-28s (%d passed, %d failed, %d skipped) [%.1fs]',
            $ok ? 'ok' : 'FAIL',
            $module->{key}, $n{pass}, $n{fail}, $n{skip}, $result->{secs} // 0
        );
        $row .= " - $result->{error}" if $result->{error};
        $row_for{ $module->{key} } = $row;
        print "$row\n" if $opt->{quiet};
        if ($ok) {
            $modules_passed++;
        } elsif ( $opt->{bail} && !$stop ) {
            $stop = 1;
            AAPP::Logger::print_msg( RETURN_OK, 'Bail: no further file starts after this failure; running ones finish.', 1 );
        }
    } ## end while ( @{ $queue{core} }...)

    my @cpu1 = times();
    my $cpu  = 0;
    $cpu += $cpu1[$_] - $cpu0[$_] for 0 .. 3;
    my $wall = Time::HiRes::time() - $wall0;

    print "\n$RULE\n";
    printf "  %s: %d/%d files passed (%d passed, %d failed, %d skipped) in %.1fs wall, %.1fs cpu\n", $SUMMARY_TITLE, $modules_passed,
        scalar(@modules), $count{pass}, $count{fail}, $count{skip}, $wall, $cpu;
    print "$RULE\n";
    if ( !$opt->{quiet} ) {
        for my $m (@modules) {
            print "$row_for{$m->{key}}\n" if defined $row_for{ $m->{key} };
        }
        print "$actions_row\n" if defined $actions_row;
    }
    if (@failed) {
        print "  Failed tests:\n";
        foreach my $r ( sort { $a->{index} <=> $b->{index} } @failed ) {

            # Under a TAP plan the recap is comments: a second 'not ok N' would count twice.
            print $self->{tap} ? tap_line($r) =~ s/^/# /gmr : tap_line($r);
        }
    }
    $self->remove_sandbox();
    $self->{summary} = run_summary( scalar(@modules), $modules_passed, \%count, \@failed, \@skipped );
    return $modules_passed == @modules ? RETURN_OK : RETURN_FAIL;
} ## end sub run_tests

# Usage     : my $summary = run_summary($files, $files_passed, \%count, \@failed, \@skipped)
# Purpose   : A run's outcome as aapp test's result gives it: the line that says it, the counts, each
#             failed test with its message, each skipped one with its reason.
# Returns   : An ordered hash: message, files, files_passed, passed, failed, skipped, failed_tests,
#             skipped_tests.
sub run_summary
{
    my ( $files, $files_passed, $count, $failed, $skipped ) = @_;
    my $message = $files_passed == $files ? 'All tests passed.' : sprintf( '%d test(s) failed in %d file(s).', $count->{fail}, $files - $files_passed );
    my %summary;
    AAPP::JSON::set_key( \%summary, 'message',       $message );
    AAPP::JSON::set_key( \%summary, 'files',         0 + $files );
    AAPP::JSON::set_key( \%summary, 'files_passed',  0 + $files_passed );
    AAPP::JSON::set_key( \%summary, 'passed',        0 + $count->{pass} );
    AAPP::JSON::set_key( \%summary, 'failed',        0 + $count->{fail} );
    AAPP::JSON::set_key( \%summary, 'skipped',       0 + $count->{skip} );
    AAPP::JSON::set_key( \%summary, 'failed_tests',  [ map { test_record( $_, 'message', $_->{error} // 'failed' ) } sort { $a->{index} <=> $b->{index} } @{$failed} ] );
    AAPP::JSON::set_key( \%summary, 'skipped_tests', [ map { test_record( $_, 'reason',  $_->{reason} // '' ) } sort { $a->{index} <=> $b->{index} } @{$skipped} ] );
    return \%summary;
}

# Usage     : my $record = test_record($result, 'message', $text)
# Purpose   : One test of a run's summary: its file, its name and one more field.
# Returns   : An ordered hash: file, name, and the field.
sub test_record
{
    my ( $r, $field, $text ) = @_;
    my %record;
    AAPP::JSON::set_key( \%record, 'file',  "$TEST_DIR/$r->{key}.t" );
    AAPP::JSON::set_key( \%record, 'name',  $r->{name} );
    AAPP::JSON::set_key( \%record, $field, $text );
    return \%record;
}

# Usage     : $tests->build_prepared(@modules) or return RETURN_FAIL
# Purpose   : Before the workers start: builds the prepared repository once, in the sandbox's
#             $PREPARED_DIR_NAME folder, with the pools the modules need together; in a child under
#             the watchdog, so no cache of the build reaches the workers.
# Returns   : 1 (also when no module needs one), or 0 after an [ ERROR ] line.
sub build_prepared
{
    my ( $self, @modules ) = @_;
    my @pools   = pools_for(@modules) or return 1;
    my $root    = "$self->{sandbox}/$PREPARED_DIR_NAME";
    my $scratch = "$self->{sandbox}/run";
    File::Path::make_path( $root, $scratch );
    my $r = $self->run_isolated( sub { $_[0]->setup_shared_repo( $root, @pools ); 1 }, $root, $scratch, TEST_WATCHDOG_SECONDS );
    if ( $r->{status} ne 'pass' ) {
        AAPP::Logger::print_msg( RETURN_ERROR, "The prepared repository (pools @pools) could not be built: " . ( $r->{error} // 'no result' ), 1 );
        return 0;
    }
    $self->{prepared} = $root;
    return 1;
}

# Usage     : my $repo = $self->prepared_repo()
# Purpose   : In a test of a file listed in %POOLS: the prepared repository in the file's one copy, which
#             all its tests share. In an action the action worker runs: its one copy, which all actions share.
# Returns   : Its absolute path; dies naming the test line when the file has no prepared repository, and
#             in a check of a file with %NEEDS, which reads its actions' snapshots, never the repository.
sub prepared_repo
{
    my ($self) = @_;
    return "$self->{dir}/repo"                                                             if $self->{in_actions};
    die where() . ": a check reads its actions' snapshots (\%NEEDS), not the repository\n" if $self->{test}{needs_file};
    my $key = $self->{test}{key} // '';
    die where() . ": $key has no prepared repository: list its pools in \%AAPP::Tests::POOLS\n" if !$POOLS{$key};
    return "$self->{dir}/repo";
}

# Usage     : my ($rc, $workers, $mode) = $tests->run_workers($opt)
# Purpose   : How many files run at once: the 'jobs <n>' token, else aapp.testMode (linear: one) and
#             aapp.testWorkers. Unset, the caller takes default_jobs (it needs the sandbox).
# Returns   : (RETURN_OK, $workers or undef, $mode), or (RETURN_FAIL) after an [ ERROR ] line naming the key.
sub run_workers
{
    my ( $self, $opt ) = @_;
    return ( RETURN_OK, $opt->{jobs}, 'jobs' ) if defined $opt->{jobs};
    my $set  = $self->read_settings() // return (RETURN_FAIL);
    my $mode = $set->{mode}           // DEFAULT_TEST_MODE;
    if ( !grep { $_ eq $mode } @TEST_MODES ) {
        AAPP::Logger::print_msg( RETURN_FAIL, TEST_MODE_KEY . " is '$mode'; it must be one of: @TEST_MODES.", 1 );
        return (RETURN_FAIL);
    }
    return ( RETURN_OK, 1,               $mode ) if $mode eq 'linear';
    return ( RETURN_OK, $set->{workers}, $mode );
}

# Usage     : my $set = $tests->read_settings()
# Purpose   : Reads aapp.testMode and aapp.testWorkers through AAPP::Config in a forked child, so
#             the runner keeps no configuration or path cache for its test processes to inherit.
# Returns   : { mode, workers } (undef when unset), or undef after the child's [ ERROR ] line.
sub read_settings
{
    my ($self) = @_;
    my ( $fh, $file ) = File::Temp::tempfile( TEST_SANDBOX_PREFIX . '-settings-XXXXXX', TMPDIR => 1, UNLINK => 1 );
    close($fh);
    my $pid = fork();
    if ( !defined $pid ) {
        AAPP::Logger::print_msg( RETURN_ERROR, "Cannot fork to read the test settings: $!", 1 );
        return;
    }
    if ( $pid == 0 ) {
        my %r;
        my $read = eval {
            require AAPP::Config;
            $r{mode} = AAPP::Config::get(TEST_MODE_KEY);
            my ( $rc, $workers ) = AAPP::Config::get_int( TEST_WORKERS_KEY, undef, TEST_MIN_WORKERS );
            $r{ok} = $rc == RETURN_OK;
            $r{ $r{ok} ? 'workers' : 'message' } = $workers;
            1;
        };
        AAPP::Logger::print_msg( RETURN_ERROR, "Cannot read the test settings: $@", 1 ) if !$read;
        Storable::nstore( \%r, $file );
        POSIX::_exit(0);
    }
    waitpid( $pid, 0 );
    my $r = eval { Storable::retrieve($file) } // {};
    unlink($file);
    AAPP::Logger::print_msg( RETURN_FAIL, $r->{message}, 1 ) if defined $r->{message};
    return $r->{ok} ? $r : undef;
} ## end sub read_settings

# Usage     : my $yes = is_core($module)
# Purpose   : Whether a test module is one of the core files (t/core/).
# Returns   : 1 or ''.
sub is_core
{
    my ($module) = @_;
    return index( $module->{key}, 'core/' ) == 0 ? 1 : '';
}

# Usage     : my $lane = next_lane(\%queue, \%busy, $workers)
# Purpose   : Which queue ('core' or 'rest') starts the next file. With files of both waiting or
#             running, the core keeps one worker of its own, one file after another, and the other
#             files share the rest; alone, either uses every worker. One worker runs the core first.
# Returns   : 'core', 'rest', or undef when nothing may start now.
sub next_lane
{
    my ( $queue, $busy, $workers ) = @_;
    my $running = $busy->{core} + $busy->{rest};
    return if $running >= $workers;
    my %left  = map { ( $_ => scalar( @{ $queue->{$_} } ) ) } qw(core rest);
    my $split = $workers > 1 && ( $left{core} || $busy->{core} ) && ( $left{rest} || $busy->{rest} );
    if ( !$split ) {
        return $left{core} ? 'core' : $left{rest} ? 'rest' : undef;
    }
    return 'core' if $left{core} && !$busy->{core};
    return 'rest' if $left{rest} && $busy->{rest} < $workers - 1;
    return;
}

# Usage     : print tap_line($result)
# Purpose   : One test's result as a TAP line, an error indented below it.
# Returns   : The text, ending with a newline.
sub tap_line
{
    my ($r) = @_;
    my $where = "$r->{key}::$r->{name}";
    if ( $r->{status} eq 'pass' ) {
        return "ok $r->{index} - $r->{desc}\n";
    }
    if ( $r->{status} eq 'skip' ) {
        return "ok $r->{index} - $r->{desc} # SKIP $r->{reason}\n";
    }
    my @lines = split( /\n/, $r->{error} // 'failed' );
    my $first = shift(@lines) // 'failed';
    my $text  = "not ok $r->{index} - $r->{desc} ($where) (Error: $first)\n";
    $text .= join( '', map { "      $_\n" } @lines );
    return $text;
} ## end sub tap_line

# Usage     : my $pid = $tests->start_worker($module, $opt)
# Purpose   : Forks the worker that runs one module's tests in its own process group; its results go
#             to a file the parent reads when it ends.
# Returns   : The worker's PID (its process group), or undef after an [ ERROR ] line.
sub start_worker
{
    my ( $self, $module, $opt ) = @_;
    my $file = "$self->{sandbox}/run/" . ( $module->{key} =~ s{/}{-}gr ) . '.result';
    $module->{result_file} = $file;
    my $pid = fork();
    if ( !defined $pid ) {
        AAPP::Logger::print_msg( RETURN_ERROR, "Cannot start a worker for $module->{key}: $!", 1 );
        return;
    }
    if ( $pid == 0 ) {
        POSIX::setpgid( 0, 0 );
        AAPP::Signals::clear_cleanups();
        AAPP::Signals::add_cleanup( sub { $self->stop_live() } );
        $self->{live} = {};
        fresh_process();
        my $result = $self->run_module( $module, $opt );
        Storable::nstore( $result, $file );
        POSIX::_exit(0);
    }

    # Set by both sides, so the group exists before either uses it; the second call may find it set.
    POSIX::setpgid( $pid, $pid );
    $self->{live}{$pid} = 1;
    return $pid;
} ## end sub start_worker

# Usage     : my $pid = $tests->start_actions(\@ids)
# Purpose   : Forks the action worker in its own process group: it runs the given actions (run_actions),
#             and its summary goes to a file the parent reads when it ends.
# Returns   : The worker's PID, or undef after an [ ERROR ] line.
sub start_actions
{
    my ( $self, $ids ) = @_;
    my $file = "$self->{sandbox}/run/actions.result";
    $self->{actions_result} = $file;
    File::Path::make_path("$self->{sandbox}/run");
    my $pid = fork();
    if ( !defined $pid ) {
        AAPP::Logger::print_msg( RETURN_ERROR, "Cannot start the action worker: $!", 1 );
        return;
    }
    if ( $pid == 0 ) {
        POSIX::setpgid( 0, 0 );
        AAPP::Signals::clear_cleanups();
        AAPP::Signals::add_cleanup( sub { $self->stop_live() } );
        $self->{live} = {};
        fresh_process();
        Storable::nstore( $self->run_actions($ids), $file );
        POSIX::_exit(0);
    }
    POSIX::setpgid( $pid, $pid );
    $self->{live}{$pid} = 1;
    return $pid;
} ## end sub start_actions

# Usage     : my $summary = $tests->run_actions(\@ids)
# Purpose   : The action worker's work: on one copy of the run's prepared repository, runs each action
#             once, in the order given (epoch order), each in a child under the watchdog, writing its
#             snapshot to the sandbox's actions folder; an action that fails, or whose prerequisite
#             failed, gets a failure snapshot naming why. Then leaves the done marker.
# Returns   : { secs, ran, failed => [ids] }.
sub run_actions
{
    my ( $self, $ids ) = @_;
    my $t0   = Time::HiRes::time();
    my $dir  = $self->actions_dir();
    my $work = "$self->{sandbox}/work/actions";
    my $copy = "$work/copy";
    File::Path::make_path("$work/scratch");
    my $error;
    if ( $self->{prepared} ) {
        $error = "prepared repository copy failed: $@" if !eval { copy_fixture( $self->{prepared}, $copy ); 1 };
    } else {
        File::Path::make_path($copy);
    }
    local $self->{in_actions} = 1;
    my @failed;
    foreach my $id ( @{$ids} ) {
        my $snap = "$dir/$id.json";
        if ( !defined $error && !-f $snap ) {
            my $r = $self->run_isolated( sub { $_[0]{action_lock} = 1; $_[0]->replay( $id, {} ); 1 }, $copy, "$work/scratch", TEST_WATCHDOG_SECONDS );
            if ( $r->{status} ne 'pass' && !-f $snap ) {
                write_snapshot( $snap,
                    AAPP::JSON::json_obj( id => AAPP::JSON::json_str($id), failed => AAPP::JSON::json_str( ( split( /\n/, $r->{error} // 'failed' ) )[0] ) ) );
            }
        } elsif ( defined $error ) {
            write_snapshot( $snap, AAPP::JSON::json_obj( id => AAPP::JSON::json_str($id), failed => AAPP::JSON::json_str($error) ) );
        }
        my ( $rc, $data ) = AAPP::JSON::decode_file($snap);
        push @failed, $id if $rc != RETURN_OK || defined $data->{failed};
    }
    write_text( "$dir/$ACTIONS_DONE", '' );
    return { secs => Time::HiRes::time() - $t0, ran => scalar( @{$ids} ), failed => \@failed };
} ## end sub run_actions

# Usage     : my $row = $tests->actions_row($count, $wait_status)
# Purpose   : The summary row of the action worker, from its summary file.
# Returns   : The row text.
sub actions_row
{
    my ( $self, $count, $status ) = @_;
    my $file = $self->{actions_result};
    if ( !-f $file ) {
        return sprintf( '  FAIL  %-28s the worker ended (%s) without results', 'actions', wait_text($status) );
    }
    my $r      = Storable::retrieve($file);
    my @failed = @{ $r->{failed} };
    return sprintf(
        '  %-4s  %-28s (%d run, %d failed%s) [%.1fs]',
        @failed ? 'FAIL' : 'ok',
        'actions',       $r->{ran} - @failed,
        scalar(@failed), @failed ? ': ' . join( ' ', @failed ) : '',
        $r->{secs}
    );
} ## end sub actions_row

# Usage     : my $result = $tests->worker_result($module, $wait_status)
# Purpose   : Reads a finished worker's results; a worker that left none fails each of its tests.
# Returns   : { tests => [...], secs, error }.
sub worker_result
{
    my ( $self, $module, $status ) = @_;
    my $file = $module->{result_file};
    if ( -f $file ) {
        return Storable::retrieve($file);
    }
    my $why = 'the worker ended (' . wait_text($status) . ') without results';
    return { secs => 0, error => $why, tests => [ map { result_of( $_, 'fail', error => $why ) } @{ $module->{tests} } ] };
}

# Usage     : my $text = wait_text($?)
# Purpose   : A wait status in words.
# Returns   : 'exit N' or 'signal N'.
sub wait_text
{
    my ($status) = @_;
    return $status & 127 ? 'signal ' . ( $status & 127 ) : 'exit ' . ( $status >> 8 );
}

# Usage     : my $r = result_of($test, 'fail', error => $text)
# Purpose   : One test's result record.
# Returns   : The record.
sub result_of
{
    my ( $test, $status, %extra ) = @_;
    return { ( map { $_ => $test->{$_} } qw(index key name desc) ), status => $status, %extra };
}

# Usage     : my $result = $tests->run_module($module, $opt)
# Purpose   : In the worker: builds the module's fixture once (in its own sandbox when the module asks for
#             one; from a copy of the run's prepared repository when %POOLS lists it), then runs each
#             test under the watchdog: a pooled module's tests one after another in that one copy (its
#             actions run once and share their snapshots), any other module's each in a fresh copy.
# Returns   : { tests => [...], secs, error }.
sub run_module
{
    my ( $self, $module, $opt ) = @_;
    my $t0      = Time::HiRes::time();
    my $package = $module->{package};
    my $base    = "$self->{sandbox}/work/" . ( $module->{key} =~ s{/}{-}gr );
    File::Path::make_path("$base/scratch");
    if ( $package->can('own_sandbox') && $package->own_sandbox() ) {
        $self->{shared_sandbox} = $self->{sandbox};
        $self->make_sandbox() or return { secs => 0, error => 'own sandbox failed', tests => [] };
    }
    my $fixture = "$base/fixture";
    File::Path::make_path($fixture);
    my @results;
    my $fixture_error;
    my $pooled = $POOLS{ $module->{key} } ? 1 : 0;
    $self->{scratch} = "$base/scratch";
    if ($pooled) {
        my $copied = eval { copy_fixture( $self->{prepared}, $fixture ); 1 };
        $fixture_error = "prepared repository copy failed: $@" if !$copied;
    }
    if ( !defined $fixture_error && $package->can('fixture') ) {
        my $r = $self->run_isolated( $package->can('fixture'), $fixture, "$base/scratch", TEST_WATCHDOG_SECONDS );
        $fixture_error = "fixture failed: $r->{error}" if $r->{status} ne 'pass';
    }
    foreach my $test ( @{ $module->{tests} } ) {
        if ( defined $fixture_error ) {
            push @results, result_of( $test, 'fail', error => $fixture_error );
            next;
        }
        my $dir = $pooled ? $fixture : "$base/t$test->{index}";
        if ( !$pooled ) {
            my $copied = eval { copy_fixture( $fixture, $dir ); 1 };
            if ( !$copied ) {
                push @results, result_of( $test, 'fail', error => "fixture copy failed: $@" );
                next;
            }
        }
        my $timeout = test_timeout( $package, $test->{name} );
        $self->{test} = $test;
        $self->wait_for_snapshots( @{ $test->{needs} // [] } ) if $test->{needs_file};
        my $r = $self->run_isolated( $package->can( $test->{name} ), $dir, "$base/scratch", $timeout );
        push @results, result_of( $test, $r->{status}, error => $r->{error}, reason => $r->{reason} );
        File::Path::remove_tree($dir) if !$pooled;
        last                          if $opt->{bail} && $r->{status} eq 'fail';
    } ## end foreach my $test ( @{ $module...})
    if ( $self->{shared_sandbox} ) {
        $self->remove_sandbox();
    }
    return { secs => Time::HiRes::time() - $t0, tests => \@results };
} ## end sub run_module

# Usage     : my $seconds = test_timeout($package, 'test_name')
# Purpose   : A test's watchdog: the module's %TIMEOUT entry, else the harness default.
# Returns   : Seconds.
sub test_timeout
{
    my ( $package, $name ) = @_;
    my $glob = ( package_stash($package) // {} )->{TIMEOUT};
    my $own  = defined $glob && *{$glob}{HASH} ? *{$glob}{HASH}->{$name} : undef;
    return defined $own ? $own : TEST_WATCHDOG_SECONDS;
}

# Usage     : my $r = $tests->run_isolated($code, $dir, $scratch, $timeout)
# Purpose   : Runs $code->($self) in a child of its own process group, in $dir, under a $timeout
#             watchdog. A timeout or an interrupt kills the whole group, so no git or aapp child survives.
# Returns   : { status => 'pass'|'fail'|'skip', error, reason }.
sub run_isolated
{
    my ( $self, $code, $dir, $scratch, $timeout ) = @_;
    my $n           = ++$self->{counter};
    my $result_file = "$scratch/result.$n";
    my $output_file = "$scratch/output.$n";
    my $pid         = fork();
    if ( !defined $pid ) {
        return { status => 'fail', error => "cannot fork: $!" };
    }
    if ( $pid == 0 ) {
        POSIX::setpgid( 0, 0 );
        AAPP::Signals::clear_cleanups();
        $SIG{$_} = 'DEFAULT' for qw(INT TERM HUP ALRM);
        open( STDIN,  '<',  File::Spec->devnull() ) or POSIX::_exit(126);
        open( STDOUT, '>',  $output_file )          or POSIX::_exit(126);
        open( STDERR, '>&', \*STDOUT )              or POSIX::_exit(126);
        STDOUT->autoflush(1);
        STDERR->autoflush(1);
        $self->{dir}     = $dir;
        $self->{scratch} = $scratch;
        my %r;

        if ( !chdir($dir) ) {
            %r = ( status => 'fail', error => "cannot enter $dir: $!" );
        } else {
            my $ret = eval { $code->($self) };
            my $err = $@;
            if ( $err ne '' ) {
                %r = ( status => 'fail', error => $err =~ s/\s+$//r );
            } elsif ( ref($ret) eq 'SCALAR' ) {
                %r = ( status => 'skip', reason => ${$ret} );
            } elsif ( defined $ret && !ref($ret) && $ret eq '1' ) {
                %r = ( status => 'pass' );
            } else {
                %r = ( status => 'fail', error => 'the test returned ' . ( defined $ret ? "'$ret'" : 'nothing' ) . ' instead of 1' );
            }
        }
        Storable::nstore( \%r, $result_file );
        exit 0;
    } ## end if ( $pid == 0 )
    POSIX::setpgid( $pid, $pid );
    $self->{live}{$pid} = 1;
    my $timed_out = 0;
    {
        local $SIG{ALRM} = sub { $timed_out = 1; kill 'TERM', -$pid; kill 'KILL', -$pid; };
        alarm($timeout);
        waitpid( $pid, 0 );
        alarm(0);
    }
    my $status = $?;
    delete $self->{live}{$pid};
    kill 'KILL', -$pid;
    my $output = read_text($output_file);
    unlink($output_file);
    my $r;
    if ($timed_out) {
        $r = { status => 'fail', error => "timed out after ${timeout}s; the watchdog killed its process group" };
    } elsif ( -f $result_file ) {
        $r = Storable::retrieve($result_file);
    } else {
        $r = { status => 'fail', error => 'the test process ended (' . wait_text($status) . ') without a result' };
    }
    unlink($result_file);
    if ( $r->{status} eq 'fail' && $output ne '' ) {
        my @lines = split( /\n/, $output );
        splice( @lines, 0, @lines - TEST_RECAP_LINES ) if @lines > TEST_RECAP_LINES;
        $r->{error} .= "\noutput:\n" . join( "\n", @lines );
    }
    return $r;
} ## end sub run_isolated

# Usage     : $tests->stop_live()
# Purpose   : Stops the process group of every running worker or test: TERM, up to TEST_STOP_GRACE_SECONDS
#             for each to end (a worker then stops its own test's group), then KILL for what is left.
# Returns   : 1
sub stop_live
{
    my ($self) = @_;
    my @pids = keys %{ $self->{live} };
    kill 'TERM', -$_ for @pids;
    my %left  = map { $_ => 1 } @pids;
    my $until = Time::HiRes::time() + TEST_STOP_GRACE_SECONDS;
    while ( %left && Time::HiRes::time() < $until ) {
        foreach my $pid ( keys %left ) {
            delete $left{$pid} if waitpid( $pid, POSIX::WNOHANG() ) != 0;
        }
        Time::HiRes::sleep(0.05) if %left;
    }
    kill 'KILL', -$_ for @pids;
    $self->{live} = {};
    return 1;
} ## end sub stop_live

# Usage     : $tests->make_sandbox() or return RETURN_ERROR
# Purpose   : One disposable home with an installed kit (HOME/.local/bin/aapp, HOME/.local/share/aapp-kit)
#             and the developer's git identity, gpg signing off; the environment points into it.
# Returns   : 1, or 0 after an [ ERROR ] line.
sub make_sandbox
{
    my ($self) = @_;
    my $root = Cwd::abs_path( File::Temp::tempdir( TEST_SANDBOX_PREFIX . '-XXXXXX', TMPDIR => 1, CLEANUP => 0 ) );
    $self->{sandbox} = $root;
    if ( index( "$root/", "$self->{kit}/" ) == 0 ) {
        AAPP::Logger::print_msg( RETURN_FAIL, "The sandbox $root lies inside the kit checkout; set TMPDIR elsewhere.", 1 );
        return 0;
    }
    my $name   = git_global('user.name')          // TEST_GIT_NAME;
    my $email  = git_global('user.email')         // TEST_GIT_EMAIL;
    my $branch = git_global('init.defaultBranch') // TEST_DEFAULT_BRANCH;
    my $home   = "$root/home";
    my $bin    = "$home/.local/bin";
    my $share  = "$home/.local/share";
    File::Path::make_path( $bin, "$share/aapp-kit", "$home/.config", "$home/.local/state", "$root/run", "$root/work" );
    write_text( "$home/.gitconfig",
        "[user]\n\tname = $name\n\temail = $email\n[commit]\n\tgpgsign = false\n[tag]\n\tgpgsign = false\n[init]\n\tdefaultBranch = $branch\n" );
    my $installed = eval {
        File::Copy::copy( "$self->{kit}/aapp", "$bin/aapp" ) or die "cannot copy aapp: $!\n";
        chmod( 0755, "$bin/aapp" )                           or die "cannot make aapp executable: $!\n";
        copy_tree( "$self->{kit}/$_", "$share/aapp-kit/$_" ) for @KIT_PARTS;
        1;
    };
    if ( !$installed ) {
        AAPP::Logger::print_msg( RETURN_ERROR, "Cannot install the kit into the sandbox: $@", 1 );
        return 0;
    }
    foreach my $key ( keys %ENV ) {
        delete $ENV{$key} if grep { index( $key, $_ ) == 0 } @ENV_DROP_PREFIXES;
    }
    delete @ENV{@ENV_DROP_NAMES};
    my @path = grep { $_ ne '' && !-x "$_/aapp" } split( /:/, $ENV{PATH} // '' );

    # The perl running the tests comes first, so a 'perl' a test starts is that one, not a version
    # manager's shim (a shell script starting dozens of processes per run).
    my $perl_dir = File::Basename::dirname($^X);
    unshift @path, $perl_dir if -x "$perl_dir/perl";
    $ENV{HOME}                = $home;
    $ENV{XDG_DATA_HOME}       = $share;
    $ENV{XDG_CONFIG_HOME}     = "$home/.config";
    $ENV{XDG_STATE_HOME}      = "$home/.local/state";
    $ENV{GIT_CONFIG_NOSYSTEM} = 1;
    # The system main.conf too stays the developer's: a sandbox reads its own (empty) folder.
    $ENV{AAPP_SYS_CONF_DIR} = "$root/etc/aapp";
    # So does a system install of the kit: a sandbox has a place of its own, with no kit in it.
    $ENV{AAPP_SYSTEM_PREFIX} = "$root/usr/local";
    $ENV{AAPP_SYS_LOG_DIR}   = "$root/var/log/aapp";
    $ENV{PATH}                = join( ':', $bin, @path );
    my $found = which('aapp') // '';

    if ( $found ne "$bin/aapp" ) {
        AAPP::Logger::print_msg( RETURN_FAIL, "aapp resolves to '$found', not the sandbox's $bin/aapp; nothing was run.", 1 );
        return 0;
    }
    return 1;
} ## end sub make_sandbox

# Usage     : $tests->remove_sandbox()
# Purpose   : Removes the current sandbox (in the process that made it) and returns to the shared one.
# Returns   : 1
sub remove_sandbox
{
    my ($self) = @_;
    my $root = $self->{sandbox};
    if ( defined $root && -d $root && ( $$ == $self->{owner} || $self->{shared_sandbox} ) ) {
        chdir('/');
        File::Path::remove_tree($root);
    }
    $self->{sandbox} = delete $self->{shared_sandbox};
    return 1;
}

# Usage     : my $value = git_global('user.name')
# Purpose   : A setting of the developer's global git configuration, read before the sandbox replaces HOME.
# Returns   : The value, or undef when unset or empty.
sub git_global
{
    my ($key) = @_;
    require AAPP::Git::Config;
    my ( undef, $value ) = AAPP::Git::Config::config_get( $key, { scope => 'global' } );
    return $value ne '' ? $value : undef;
}

# Usage     : my $path = which('aapp')
# Purpose   : The first executable of that name on PATH (':'-separated: the harness runs on POSIX Perls only).
# Returns   : Its path, or undef.
sub which
{
    my ($name) = @_;
    foreach my $dir ( split( /:/, $ENV{PATH} // '' ) ) {
        return "$dir/$name" if $dir ne '' && -f "$dir/$name" && -x _;
    }
    return;
}

# Usage     : my $n = $tests->default_jobs()
# Purpose   : The CPU count rounded down to a multiple of TEST_JOBS_STEP (below it, the CPU count);
#             an unreadable count runs one module at a time, with a notice.
# Returns   : The number of workers.
sub default_jobs
{
    my ($self) = @_;
    my $n = $self->cpu_count();
    if ( !$n ) {
        AAPP::Logger::print_msg( RETURN_WARN, "CPU count unreadable; running files one at a time (set 'jobs <n>' to override).", 1 );
        return 1;
    }
    return $n >= TEST_JOBS_STEP ? int( $n / TEST_JOBS_STEP ) * TEST_JOBS_STEP : $n;
}

# Usage     : my $n = $tests->cpu_count()
# Purpose   : The online CPUs: getconf (Linux, macOS, BSD), else sysctl (macOS, BSD), else
#             NUMBER_OF_PROCESSORS (Windows shells).
# Returns   : The count, or 0 when none of them answers.
sub cpu_count
{
    my ($self) = @_;
    foreach my $cmd ( [ 'getconf', '_NPROCESSORS_ONLN' ], [ 'sysctl', '-n', 'hw.ncpu' ] ) {
        next if !defined which( $cmd->[0] );
        my $r = $self->run_cmd( { scratch => "$self->{sandbox}/run" }, @{$cmd} );
        my $n = $r->{out} =~ s/\s+$//r;
        return $n if $r->{exit} == 0 && $n =~ /^[1-9][0-9]*$/;
    }
    my $env = $ENV{NUMBER_OF_PROCESSORS} // '';
    return $env =~ /^[1-9][0-9]*$/ ? $env : 0;
}

# Usage     : copy_fixture($from, $to)
# Purpose   : Copies a module's fixture into a test's directory and points its worktree files at the
#             copy: every .git/worktrees/*/gitdir, every file named .git that holds a 'gitdir:' line,
#             and every repository's .git/config (a remote such as origin.git beside it). The lock lists
#             (aapp-locker/) stay behind: a line of the fixture's builder, gone by now, would make the
#             first verb recover its file from git.
# Returns   : 1; dies when the copy fails.
sub copy_fixture
{
    my ( $from, $to ) = @_;
    copy_tree( $from, $to, ['aapp-locker'] );
    foreach my $file ( pointer_files($to) ) {
        my $text = read_text($file);
        $text =~ s/\Q$from\E/$to/g;
        write_text( $file, $text );
    }
    return 1;
}

# Usage     : my @files = pointer_files($root)
# Purpose   : The files under a directory that may name its absolute path: a repository's
#             .git/config and .git/worktrees/*/gitdir, and each linked worktree's .git file (a file,
#             not a folder, starting 'gitdir:').
# Returns   : The absolute paths.
sub pointer_files
{
    my ($root) = @_;
    my @files;
    File::Find::find(
        {
            no_chdir => 1,
            wanted   => sub
            {
                my $name = $_;
                my $base = File::Basename::basename($name);
                if ( $base eq '.git' && -d $name ) {
                    push @files, grep { -f } "$name/config", glob("\Q$name\E/worktrees/*/gitdir");
                    $File::Find::prune = 1;
                } elsif ( $base eq '.git' && -f $name && read_text($name) =~ /^gitdir:/ ) {
                    push @files, $name;
                }
            },
        },
        $root
    );
    return @files;
} ## end sub pointer_files

# Usage     : copy_tree($from, $to [, ['aapp-locker']])
# Purpose   : Copies a directory tree, keeping file modes and symbolic links as links; folders of the
#             names given are left out.
# Returns   : 1; dies when an entry cannot be copied.
sub copy_tree
{
    my ( $from, $to, $skip ) = @_;
    my %skip = map { ( $_ => 1 ) } @{ $skip // [] };
    File::Path::make_path($to);
    File::Find::find(
        {
            no_chdir => 1,
            wanted   => sub
            {
                my $src = $File::Find::name;
                return if $src eq $from;
                if ( $skip{ File::Basename::basename($src) } && -d $src ) {
                    $File::Find::prune = 1;
                    return;
                }
                my $dst = $to . substr( $src, length($from) );
                if ( -l $src ) {
                    symlink( readlink($src), $dst ) or die "cannot link $dst: $!\n";
                } elsif ( -d $src ) {
                    mkdir($dst) or die "cannot make $dst: $!\n";
                } else {
                    File::Copy::copy( $src, $dst )               or die "cannot copy $src: $!\n";
                    chmod( ( stat($src) )[2] & oct(7777), $dst ) or die "cannot set the mode of $dst: $!\n";
                }
            },
        },
        $from
    );
    return 1;
} ## end sub copy_tree

# Usage     : if (json_holds($json, '"kind": "message"')) { ... }
# Purpose   : Whether JSON text holds a fragment, pretty or compact: both are compared without the space
#             after a key's colon.
# Returns   : 1 or 0.
sub json_holds
{
    my ( $json, $fragment ) = @_;
    return index( ( $json // '' ) =~ s/":\s+/":/gr, $fragment =~ s/":\s+/":/gr ) >= 0 ? 1 : 0;
}

# Usage     : my $text = read_text($file)
# Purpose   : A file's content as text (UTF-8; a malformed byte becomes a replacement character).
# Returns   : The text; '' when the file is missing.
sub read_text
{
    my ($file) = @_;
    open( my $fh, '<:raw', $file ) or return '';
    my $bytes = do { local $/; <$fh> }
        // '';
    close($fh);
    return Encode::decode( 'UTF-8', $bytes );
}

# Usage     : write_text($file, $text)
# Purpose   : Writes text to a file as UTF-8 (a plan goes through plan_write, plan_hand_edit or plan_change).
# Returns   : 1; dies when the file cannot be written.
sub write_text
{
    my ( $file, $text ) = @_;
    open( my $fh, '>:encoding(UTF-8)', $file ) or die "cannot write $file: $!\n";
    print {$fh} $text;
    close($fh) or die "cannot write $file: $!\n";
    return 1;
}

# Usage     : my $text = plan_fixture('Plan P-1: Demo', [ 'Plan ID' => 'P-1', Status => '🔷 Frozen' ], [ 'Blast Radius', @lines ], …)
# Purpose   : A document's text built through AAPP::Doc::Head: its title, the protocol marker (an array
#             whose first line is a comment, '<!-- AAPP-PROTOCOL…', else the marker of the type's template),
#             its doc-header values set, then one section per array: a default section's name (its heading
#             from the definition) or a '## ' heading of the document's own, and its lines.
# Returns   : The text; dies on a name that is no doc-header item of the type (a test of a malformed
#             doc header writes its text with plan_hand_edit).
sub plan_fixture
{
    my ( $title, $fields, @sections ) = @_;
    require AAPP::Doc::Head;
    require AAPP::Doc::Plan;
    my ($given) = grep { index( $_->[0], '<!--' ) == 0 } @sections;
    @sections = grep { index( $_->[0], '<!--' ) != 0 } @sections;
    my @protocol = $given ? @{$given} : protocol_seed( AAPP::Doc::Head::type_of_title("# $title") );
    my ( $rc, $doc ) = AAPP::Doc::Head->from_text( join( '', map {"$_\n"} "# $title", @protocol ), undef );
    die "plan fixture '$title' is refused: $doc\n" if $rc != RETURN_OK;
    my @pairs = @{ $fields // [] };
    while ( my ( $name, $value ) = splice( @pairs, 0, 2 ) ) {
        $doc->set_header( $name, $value ) or die "plan fixture '$title': '$name' is no doc-header item of its type\n";
    }
    my $text = $doc->text();
    foreach my $section (@sections) {
        my ( $key, @lines ) = @{$section};
        my $heading = AAPP::Doc::Plan->default_heading($key) // $key;
        $text .= join( '', map {"$_\n"} '', $heading, @lines );
    }
    return $text;
}

# Usage     : my @lines = protocol_seed('plan')
# Purpose   : The protocol marker lines of a type's template (%TYPE_TEMPLATE): the version line, or the
#             start marker through the end marker.
# Returns   : The lines, without endings; none for no type; dies when the template has no marker.
sub protocol_seed
{
    my ($type) = @_;
    return () if !defined $type;
    require AAPP::Doc::Head;
    my ( $rc, $path ) = AAPP::Paths::template_path( $TYPE_TEMPLATE{$type} );
    die "no template for $type: $path\n" if $rc != RETURN_OK;
    my @lines = split( /\r?\n/, read_text($path) );
    my ($at) = grep { index( $lines[$_], $AAPP::Doc::Head::PROTOCOL_MARK ) == 0 } 0 .. $#lines;
    die "$path has no protocol marker\n" if !defined $at;
    return $lines[$at] if index( $lines[$at], $AAPP::Doc::Head::PROTOCOL_START ) != 0;
    my ($end) = grep { $lines[$_] eq $AAPP::Doc::Head::PROTOCOL_END } $at .. $#lines;
    die "$path has no protocol end marker\n" if !defined $end;
    return @lines[ $at .. $end ];
}

# Usage     : plan_write('.plans/current/P1-demo.md', $text)
# Purpose   : Writes a plan fixture through AAPP::Doc::Head's save (an unknown doc-header line goes to the
#             custom section, as the kit writes it); a plan file through AAPP::Plan's operations
#             (plan_create, or plan_edit when it exists), its lease released at once: a fixture is no command.
# Returns   : The file; dies when it cannot be written.
sub plan_write
{
    my ( $file, $text ) = @_;
    require AAPP::Doc::Head;
    require AAPP::Plan;
    File::Path::make_path( File::Basename::dirname($file) );
    my ( $d_rc, $doc ) = AAPP::Doc::Head->from_text( $text, $file );
    die "cannot write $file: $doc\n" if $d_rc != RETURN_OK;
    if ( !AAPP::Doc::is_plan_file($file) ) {
        my ( $rc, $message ) = $doc->save();
        $rc == RETURN_OK or die "cannot write $file: $message\n";
        return $file;
    }
    my ( $rc, $why ) = -e $file ? AAPP::Plan::plan_edit( $file, sub { %{ $_[0] } = %{$doc}; return 1 } ) : AAPP::Plan::plan_create( $file, $text );
    AAPP::Lease::lease_release($file);
    $rc == RETURN_OK or die "cannot write $file: $why\n";
    return $file;
}

# Usage     : my $file = scratch_file('P-3')
# Purpose   : A plan's scratch file in the sandbox, through the one accessor (AAPP::Paths::scratch_path
#             on the sandbox's .plans).
# Returns   : The path, relative to the sandbox.
sub scratch_file { my ($id) = @_; return AAPP::Paths::scratch_path( $id, '.plans' ); }

# Usage     : my $text = scratch_read('P-3')
# Purpose   : A plan's scratch file's text.
# Returns   : The text; undef when the file is missing.
sub scratch_read { my ($id) = @_; my $f = scratch_file($id); return -f $f ? read_text($f) : undef; }

# Usage     : $self->fresh_repo('group-switch')
# Purpose   : A test of its own repository: a folder under the test's scratch, entered, an initialized
#             project in it without hooks.
# Returns   : 1
sub fresh_repo
{
    my ( $self, $name ) = @_;
    my $dir = "$self->{scratch}/$name";
    File::Path::make_path($dir);
    chdir($dir) or die where() . ": cannot enter $dir: $!\n";
    $self->init_project();
    $self->hookless();
    return 1;
}

# Usage     : my ($gid, $file, $branch) = $self->group_drafted('gx' [, 'unfrozen'])
# Purpose   : In the current test repository, a group drafted with 'aapp group draft', its question ticked
#             and committed, and frozen (unless 'unfrozen'); the branch the repository is on, its parent.
# Returns   : The group's id, its file and the branch; dies when a step fails.
sub group_drafted
{
    my ( $self, $slug, $unfrozen ) = @_;
    my $r = $self->verb_call( 'group', 'draft', $slug );
    die where() . ": group draft $slug exited $r->{exit}\n" . output_text($r) if $r->{exit} != 0;
    my ($file) = glob(".plans/current/P*-$slug.md");
    my ($n)    = $file =~ m{/P([0-9]+)-};
    plan_hand_edit( $file, read_text($file) =~ s/^\* \[ \] \*\*Question 1:\*\*/* [x] **Question 1:**/mr );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "fixture: $slug ready" );
    if ( !$unfrozen ) {
        my $f = $self->verb_call( 'plan', 'freeze', "P-$n" );
        die where() . ": freeze P-$n exited $f->{exit}\n" . output_text($f) if $f->{exit} != 0;
    }
    require AAPP::Paths;
    return ( "P-$n", $file, AAPP::Paths::branch_of( Cwd::getcwd() ) // '' );
}

# Usage     : plan_hand_edit('.plans/current/P1-demo.md', $text)
# Purpose   : Writes a plan as an agent's hand edit would leave it, the text exactly as given (a plan out of
#             order, a malformed line): the bytes straight to the file, no save and no lock.
# Returns   : The file; dies when it cannot be written.
sub plan_hand_edit
{
    my ( $file, $text ) = @_;
    File::Path::make_path( File::Basename::dirname($file) );
    open( my $out, '>:encoding(UTF-8)', $file ) or die "cannot write $file: $!\n";
    print {$out} $text;
    close($out) or die "cannot write $file: $!\n";
    return $file;
}

# Usage     : plan_change($file, sub { my ($doc) = @_; $doc->set_header('Status', '⚡ In Development'); 1 })
# Purpose   : Edits a plan fixture through AAPP::Plan::plan_edit (read, the code, save), its lease
#             released at once.
# Returns   : The file; dies when it cannot be read or written.
sub plan_change
{
    my ( $file, $code ) = @_;
    require AAPP::Plan;
    my ( $rc, $why ) = AAPP::Plan::plan_edit( $file, $code );
    AAPP::Lease::lease_release($file);
    $rc == RETURN_OK or die "cannot edit $file: $why\n";
    return $file;
}

# Usage     : my $n = tick_boxes($doc, 'Open Questions', '* [ ] **Question')
# Purpose   : Ticks every line of a section of a plan document (unsaved) that begins with the unticked
#             prefix given ('[ ]' becomes '[x]').
# Returns   : How many it ticked.
sub tick_boxes
{
    my ( $doc, $section, $prefix ) = @_;
    my $list = $doc->section_list($section) or return 0;
    my $n = 0;
    foreach my $i ( 1 .. $#{$list} ) {
        next if ref( $list->[$i] ) || index( $list->[$i], $prefix ) != 0;
        AAPP::Doc::replace( $list, undef, $i, 1, substr( $list->[$i], 0, 3 ) . 'x' . substr( $list->[$i], 4 ) );
        $n++;
    }
    return $n;
}

# Usage     : my $n = tick_tasks($doc)
# Purpose   : Ticks every unticked '- [ ] Task' line of a plan document's §3 (tick_boxes).
# Returns   : How many it ticked.
sub tick_tasks { my ($doc) = @_; return tick_boxes( $doc, 'Implementation Steps', '- [ ] Task' ); }

# Usage     : tasks_ticked('P-12')
# Purpose   : Before a test's done: ticks the plan's open tasks (tick_tasks) in current/ and commits that
#             file alone in the plans worktree, unsigned and without hooks. A plan with nothing to tick,
#             a group plan or an id that names no plan in current/ is left alone; a plan file with an
#             uncommitted edit dies (tick before the edit).
# Returns   : 1 when it ticked a task, else 0.
sub tasks_ticked
{
    my ($id) = @_;
    my ($n) = ( $id // '' ) =~ /^P-?([0-9]+)\z/ or return 0;
    my ($file) = glob(".plans/current/P$n-*.md");
    return 0 if !defined $file || read_text($file) !~ /^- \[ \] Task/m || ( AAPP::Doc::Head->plan_doc($file)->type() // '' ) eq 'group';
    my $rel = 'current/' . File::Basename::basename($file);
    my ( undef, $dirty ) = AAPP::Git::Index::has_changes( { dir => '.plans', paths => [$rel] } );
    die where() . ": P-$n has an uncommitted edit; tick its tasks before the edit\n" if $dirty;
    plan_change( $file, sub { tick_tasks( $_[0] ); return 1; } );
    my ($s_rc) = AAPP::Git::Index::stage( [$rel], { dir => '.plans' } );
    my ($c_rc) = AAPP::Git::Index::commit( "test: tick P-$n tasks", { dir => '.plans', paths => [$rel], hooks => 0, sign => 0 } );
    die where() . ": cannot commit the ticks of P-$n: " . ( AAPP::Git::last_error() // '' ) . "\n" if $s_rc != RETURN_OK || $c_rc != RETURN_OK;
    return 1;
}

# Usage     : plan_set($file, Status => '⚡ In Development', Commits => '`abc1234`', …)
# Purpose   : Sets a document's doc-header values through AAPP::Doc::Head (undef takes one away).
# Returns   : The file; dies when it cannot be read or written, or on a name that is no item of its type.
sub plan_set
{
    my ( $file, @pairs ) = @_;
    return plan_change(
        $file,
        sub {
            my ($doc) = @_;
            my @p = @pairs;
            while ( my ( $name, $value ) = splice( @p, 0, 2 ) ) {
                $doc->set_header( $name, $value ) or die "$file: '$name' is no doc-header item of its type\n";
            }
            return 1;
        }
    );
}

# Usage     : my $value = plan_value($file, 'Status')
# Purpose   : A document's doc-header value, read through AAPP::Doc::Head.
# Returns   : The value; undef when the file or value is missing.
sub plan_value
{
    my ( $file, $name ) = @_;
    require AAPP::Doc::Head;
    return if !-f $file;
    my ( $rc, $doc ) = AAPP::Doc::Head->plan_read($file);
    return if $rc != RETURN_OK;
    return $doc->header($name);
}

# Usage     : my $text = plan_text($file)
# Purpose   : A document's text, read through AAPP::Doc::Head (as a test keeps it to compare or assert on).
# Returns   : The text; '' when the file is missing or refused.
sub plan_text
{
    my ($file) = @_;
    require AAPP::Doc::Head;
    return '' if !defined $file || !-f $file;
    my ( $rc, $doc ) = AAPP::Doc::Head->plan_read($file);
    return '' if $rc != RETURN_OK;
    return $doc->text();
}

# Usage     : my $value = text_value($plan_text, 'Status')
# Purpose   : A doc-header value of a document's text (as a test captured it), read through AAPP::Doc::Head.
# Returns   : The value; undef when the value is missing or the text is refused.
sub text_value
{
    my ( $text, $name ) = @_;
    require AAPP::Doc::Head;
    my ( $rc, $doc ) = AAPP::Doc::Head->from_text( $text // '', undef );
    return if $rc != RETURN_OK;
    return $doc->header($name);
}

# The module whose parser reads each line kind plan_entries takes.
my %ENTRY_MODULE = (
    target    => 'AAPP::Doc::Targets',
    request   => 'AAPP::Doc::Ledger',
    decision  => 'AAPP::Doc::Ledger',
    deviation => 'AAPP::Doc::Ledger',
    finding   => 'AAPP::Doc::Plan',
    fix       => 'AAPP::Doc::Plan',
);

# Usage     : my @requests = plan_entries($file, 'request')
# Purpose   : Every line of a plan that a line kind reads ('target', 'finding', 'fix', 'request',
#             'decision', 'deviation'), parsed by that kind's parser in its module (%ENTRY_MODULE).
# Returns   : The parsed hashes, in file order; none when the file is missing.
sub plan_entries
{
    my ( $file, $kind ) = @_;
    my $module = $ENTRY_MODULE{$kind} // die "no line kind '$kind'\n";
    ( my $path = "$module.pm" ) =~ s{::}{/}g;
    require $path;
    require AAPP::Doc::Head;
    return () if !-f $file;
    my $parse = $module->can("${kind}_parse") or die "no parser ${module}::${kind}_parse\n";
    my ( $rc, $doc ) = AAPP::Doc::Head->plan_read($file);
    return () if $rc != RETURN_OK;
    return grep {defined} map { $parse->($_) } $doc->lines();
}

# Usage     : my $line = field_line('Status', '❌ Aborted')   /   field_line('2026-11-15', 'Drafted.')
# Purpose   : A '* **name:** value' line as a plan holds it (a doc-header item, a change-log entry), for
#             fixtures and assertions.
# Returns   : The line, without its ending.
sub field_line
{
    my ( $name, $value ) = @_;
    return "* **$name:**" . ( defined $value && $value ne '' ? " $value" : '' );
}

# ---------------------------------------------------------
# Helpers for test modules ($self in a test_ sub)
# ---------------------------------------------------------

# Usage     : my $where = where()
# Purpose   : The test file line that called a helper (the first caller outside AAPP::Tests).
# Returns   : 't/<area>/<name>.t:<line>'.
sub where
{
    my $i = 0;
    while ( my @frame = caller( $i++ ) ) {
        next if $frame[0] eq __PACKAGE__;
        my $file = $frame[1] =~ s{^.*/(\Q$TEST_DIR\E/[^/]+/[^/]+\.t)$}{$1}r;
        return "$file:$frame[2]";
    }
    return 'unknown';
}

# Usage     : my $r = $self->run_cmd([{ stdin => $text },] @command)
# Purpose   : Runs a command in the test's directory (in the test's process group), stdin empty unless given.
# Returns   : { exit, out, err, events, log_lines }: the exit code (128 + signal when killed), the
#             decoded output, and what the call (its hooks included) wrote to the sliced logs.
sub run_cmd
{
    my ( $self, @cmd ) = @_;
    my $opt     = ref( $cmd[0] ) eq 'HASH' ? shift(@cmd) : {};
    my $scratch = $opt->{scratch} // $self->{scratch};
    my $n       = ++$self->{counter};
    my ( $in, $out, $err ) = map { "$scratch/cmd.$$.$n.$_" } qw(in out err);
    write_text( $in, $opt->{stdin} // '' );
    my $marks = $self->log_marks();
    my $pid   = fork();
    die where() . ": cannot fork for '$cmd[0]': $!\n" if !defined $pid;

    if ( $pid == 0 ) {
        open( STDIN,  '<', $in )  or POSIX::_exit(126);
        open( STDOUT, '>', $out ) or POSIX::_exit(126);
        open( STDERR, '>', $err ) or POSIX::_exit(126);
        { exec { $cmd[0] } @cmd };
        print STDERR "cannot run '$cmd[0]': $!\n";
        POSIX::_exit(127);
    }
    waitpid( $pid, 0 );
    my $status = $?;
    my %r      = ( exit => $status & 127 ? 128 + ( $status & 127 ) : $status >> 8, out => read_text($out), err => read_text($err) );
    unlink( $in, $out, $err );
    @r{qw(events log_lines)} = $self->log_slice( $marks, [] );
    return \%r;
} ## end sub run_cmd

# Usage     : my $path = $self->enable_log($dir)
# Purpose   : Turns the kit's log on in the repository at $dir (aapp.logFile = $LOG_FILE_NAME, in its
#             common git dir) and watches that log, so every later call of this test slices it too,
#             from whichever directory the call runs in.
# Returns   : The log file's absolute path; dies when $dir is not in a git repository.
sub enable_log
{
    my ( $self, $dir ) = @_;
    my $common = common_dir_of($dir) // die where() . ": enable_log: $dir is not in a git repository\n";
    $self->git_or_die( 'enable_log', AAPP::Git::Config::config_set( LOG_KEY, $LOG_FILE_NAME, { dir => $dir } ) );
    my $path = "$common/$LOG_FILE_NAME";
    push @{ $self->{logs} }, $path if !grep { $_ eq $path } @{ $self->{logs} // [] };
    return $path;
}

# Usage     : my $common = common_dir_of($dir)
# Purpose   : The common git dir of the repository holding $dir, found on disk without running git: the
#             nearest .git folder, or a linked worktree's .git file followed to its commondir.
# Returns   : The absolute path, or undef when $dir is in no repository.
sub common_dir_of
{
    my ($dir) = @_;
    my $at = Cwd::abs_path($dir) // return;
    while (1) {
        my $git = "$at/.git";
        return $git if -d $git;
        if ( -f $git ) {
            my ($gitdir) = read_text($git) =~ /^gitdir:\s*(.+?)\s*$/m;
            return if !defined $gitdir;
            $gitdir = "$at/$gitdir" if $gitdir !~ m{^/};
            my ($common) = read_text("$gitdir/commondir") =~ /^(.+?)\s*$/;
            return Cwd::abs_path($gitdir) if !defined $common;
            return Cwd::abs_path( $common =~ m{^/} ? $common : "$gitdir/$common" );
        }
        return if $at eq '/';
        $at = File::Basename::dirname($at);
    }
} ## end sub common_dir_of

# Usage     : my @paths = $self->log_paths()
# Purpose   : The logs a call is sliced against: the log of the repository holding the working
#             directory, and every log enable_log watches.
# Returns   : Absolute paths, each once.
sub log_paths
{
    my ($self) = @_;
    my @paths  = @{ $self->{logs} // [] };
    my $common = common_dir_of('.');
    unshift @paths, "$common/$LOG_FILE_NAME" if defined $common;
    my %seen;
    return grep { !$seen{$_}++ } @paths;
}

# Usage     : my $marks = $self->log_marks()
# Purpose   : Each log's size before a call, so the call's own lines can be read after it.
# Returns   : { path => byte size } (0 for a log not written yet).
sub log_marks
{
    my ($self) = @_;
    return { map { ( $_ => ( -s $_ ) // 0 ) } $self->log_paths() };
}

# Usage     : my ($events, $lines) = $self->log_slice($marks, \@in_memory_events)
# Purpose   : Reads what each log gained since log_marks: EVENT lines decoded into events, every
#             line kept as written. Events a forked call returned in memory are added when the log
#             does not hold them already (same pid and seq).
# Returns   : (\@events, \@log_lines); dies naming the log when an EVENT line is not valid JSON.
sub log_slice
{
    my ( $self, $marks, $memory ) = @_;
    my ( @events, @lines, %seen );
    foreach my $path ( sort keys %{$marks} ) {
        next if !-f $path;
        open( my $fh, '<:raw', $path )         or die where() . ": cannot read $path: $!\n";
        seek( $fh, $marks->{$path}, SEEK_SET ) or die where() . ": cannot seek in $path: $!\n";
        my $bytes = do { local $/; <$fh> }
            // '';
        close($fh);
        foreach my $line ( split( /\n/, Encode::decode( 'UTF-8', $bytes ) ) ) {
            push @lines, $line;
            next if $line !~ /^(?:\S+ ){4}\[ EVENT  \] (.*)$/;
            my ( $rc, $event, $why ) = AAPP::JSON::decode($1);
            die where() . ": $path: an EVENT line is not valid JSON ($why): $line\n" if $rc != RETURN_OK;
            $seen{"$event->{pid}:$event->{seq}"} = 1;
            push @events, $event;
        }
    } ## end foreach my $path ( sort keys...)
    push @events, grep { !$seen{"$_->{pid}:$_->{seq}"} } @{$memory};
    return ( \@events, \@lines );
} ## end sub log_slice

# Usage     : my $env = $self->verb_env()
# Purpose   : What the dispatcher exports for a verb of the sandbox's installed kit (its base, lib and
#             templates, the installed runtime, the version in its aapp and the folder of that aapp), so a
#             verb run through its module sees what 'aapp <verb>' sees; REPO_ROOT is set at the call.
# Returns   : Hash ref of environment variables.
sub verb_env
{
    my ($self)  = @_;
    my $base    = ( $ENV{XDG_DATA_HOME} // '' ) . '/' . KIT_DIR_NAME;
    my $aapp    = which('aapp') // "$self->{kit}/aapp";
    my $version = read_text("$self->{kit}/aapp") =~ /^AAPP_VERSION="([^"]*)"$/m ? $1 : '';
    return {
        AAPP_BASE       => $base,
        AAPP_LIB        => "$base/lib",
        AAPP_TEMPLATES  => "$base/templates",
        AAPP_RUNTIME    => 'installed',
        AAPP_VERSION    => $version,
        AAPP_SCRIPT_DIR => File::Basename::dirname($aapp),
    };
}

# Usage     : my $r = $self->run_aapp(@args)
# Purpose   : Runs the sandbox's aapp with the arguments.
# Returns   : { exit, out, err, events, log_lines }, as run_cmd.
sub run_aapp
{
    my ( $self, @args ) = @_;
    my $opt = ref( $args[0] ) eq 'HASH' ? shift(@args) : {};
    return $self->run_cmd( $opt, 'aapp', @args );
}

# Usage     : my $r = $self->verb_call([{ stdin => $text },] $verb, @args)
# Purpose   : Runs a verb through its module in a fork, as the dispatcher runs it after its words
#             (AAPP::Runner::call_module: the trailing flags taken, a result rendered); an alias of
#             lib/aliases.tsv runs as its canonical command ('start' as 'plan start'). A verb with no
#             module dies.
# Returns   : { exit, out, err, events, log_lines }; the return number gives the exit.
sub verb_call
{
    my ( $self, @call ) = @_;
    my $opt = ref( $call[0] ) eq 'HASH' ? shift(@call) : {};
    my ( $verb, @args ) = @call;
    die where() . ": verb_call: no verb given\n" if !defined $verb;
    require AAPP::Runner;
    my ( $named, $name ) = AAPP::Runner::canonical_name($verb);
    if ( $named == RETURN_OK && $name ne $verb ) {
        my @words = split( / /, $name );
        ( $verb, @args ) = ( @words, @args );
    }
    my $module = $verb =~ /^[a-z][a-z0-9-]*$/ ? 'AAPP::Runner::' . join( '', map { ucfirst } split( /-/, $verb ) ) : '';
    my $found  = $module ne '' && grep { -f "$_/" . ( $module =~ s{::}{/}gr ) . '.pm' } @INC;
    die where() . ": verb_call: unknown verb '$verb': no module of AAPP::Runner\n" if !$found;
    require AAPP::Runner;
    my $r  = $self->perl_call( { %$opt, env => $self->verb_env(), release_leases => 0 }, 'AAPP::Runner', 'call_module', $module, @args );
    my $rc = $r->{ret}[0];
    die where() . ": verb_call: $module->run returned an undeclared value\n" if !defined $rc || !exists $EXIT_FOR{$rc};
    $r->{exit} = $EXIT_FOR{$rc};
    return $r;
} ## end sub verb_call

# Usage     : my $r = $self->ok_cmd(@command)
# Purpose   : Runs a command that must succeed; dies naming the test line, the command, its exit and output.
# Returns   : { exit, out, err }.
sub ok_cmd
{
    my ( $self, @cmd ) = @_;
    my $r = $self->run_cmd(@cmd);
    die where() . ': `' . cmd_text(@cmd) . "` exited $r->{exit}\n" . output_text($r) if $r->{exit} != 0;
    return $r;
}

# Usage     : my $r = $self->fail_cmd(@command)
# Purpose   : Runs a command that must fail; dies naming the test line and the command when it succeeds.
# Returns   : { exit, out, err }.
sub fail_cmd
{
    my ( $self, @cmd ) = @_;
    my $r = $self->run_cmd(@cmd);
    die where() . ': `' . cmd_text(@cmd) . "` succeeded but must fail\n" . output_text($r) if $r->{exit} == 0;
    return $r;
}

# Usage     : $self->eq_or_die($got, $want, 'what is compared')
# Purpose   : Dies naming the test line, the label and both values when they differ.
# Returns   : 1
sub eq_or_die
{
    my ( $self, $got, $want, $label ) = @_;
    my ( $g, $w ) = map { defined $_ ? $_ : '(undef)' } ( $got, $want );
    die where() . ": $label: want [$w] got [$g]\n" if $g ne $w;
    return 1;
}

# Usage     : $self->match_or_die($got, qr/.../, 'what is matched')
# Purpose   : Dies naming the test line, the label, the pattern and the text when it does not match.
# Returns   : 1
sub match_or_die
{
    my ( $self, $got, $re, $label ) = @_;
    my $text = defined $got ? $got : '(undef)';
    die where() . ": $label: [$text] does not match $re\n" if $text !~ $re;
    return 1;
}

# Usage     : $self->true_or_die($condition, 'what must hold', $detail)
# Purpose   : Dies naming the test line, the label and an optional detail when the condition is false.
# Returns   : 1
sub true_or_die
{
    my ( $self, $condition, $label, $detail ) = @_;
    die where() . ": $label" . ( defined $detail ? ": $detail" : '' ) . "\n" if !$condition;
    return 1;
}

# Usage     : $self->file_exists_or_die('path/in/the/test')
# Purpose   : Dies naming the test line when the file does not exist.
# Returns   : 1
sub file_exists_or_die
{
    my ( $self, $path ) = @_;
    die where() . ": file '$path' does not exist\n" if !-e $path;
    return 1;
}

# Usage     : my $data = $self->event_or_die($r, 'commits', 'plans', subject => qr/^plan/, paths => ['a.md'])
# Purpose   : Finds the call's last event with that command and event whose data holds every key expected:
#             a string compared as text, a qr// matched, a list as many items each compared the same way.
#             None: dies naming the test line, the last one's first mismatch and the call's events.
# Returns   : The event's data hashref.
sub event_or_die
{
    my ( $self, $r, $command, $event, %want ) = @_;
    my @hits = grep { $_->{command} eq $command && $_->{event} eq $event } @{ $r->{events} // [] };
    die where() . ": no event $command.$event\n" . events_text($r) if !@hits;

    # A call may record several such events (a plugin's step, then a hook): the last one that holds
    # every field wanted is the one; when none does, the last one's first mismatch is named.
    foreach my $hit ( reverse @hits ) {
        my $data = $hit->{data} // {};
        return $data if !grep { defined data_mismatch( $data->{$_}, $want{$_} ) } keys %want;
    }
    my $data = $hits[-1]{data} // {};
    foreach my $key ( sort keys %want ) {
        my $why = data_mismatch( $data->{$key}, $want{$key} );
        die where() . ": event $command.$event: data '$key' $why\n" . events_text($r) if defined $why;
    }
    return $data;
} ## end sub event_or_die

# Usage     : $self->no_event_or_die($r, 'commits', 'plans')
# Purpose   : Dies naming the test line and the event's data when the call recorded an event with that
#             command and event (a refused call that must not have reached it).
# Returns   : 1
sub no_event_or_die
{
    my ( $self, $r, $command, $event ) = @_;
    my ($hit) = grep { $_->{command} eq $command && $_->{event} eq $event } @{ $r->{events} // [] };
    die where() . ": event $command.$event was recorded: " . AAPP::JSON::encode( $hit->{data} ) . "\n" if defined $hit;
    return 1;
}

# Usage     : $self->log_match_or_die($r, 'ERROR', qr/aapp\.pickupTitleMax/, 'the refusal is logged')
# Purpose   : Dies naming the test line, the label and the call's log lines when no line it logged
#             under that tag ('[ ERROR ] [ <command> ] ...') has text matching the pattern.
# Returns   : 1
sub log_match_or_die
{
    my ( $self, $r, $tag, $re, $label ) = @_;
    my @lines = @{ $r->{log_lines} // [] };
    return 1                                       if grep { /^(?:\S+ ){4}\[ \Q$tag\E *\] (?:\[ [^\]]+ \] )?(.*)$/ && $1 =~ $re } @lines;
    splice( @lines, 0, @lines - TEST_RECAP_LINES ) if @lines > TEST_RECAP_LINES;
    my $text = @lines ? join( '', map { "  $_\n" } @lines ) : "  (none)\n";
    die where() . ": $label: no [$tag] line matches $re\nlog lines:\n$text";
}

# Usage     : my $why = data_mismatch($got, $want)
# Purpose   : Compares one event data value with what a test expects (text, qr//, or a list of those).
# Returns   : undef when it holds, else the reason.
sub data_mismatch
{
    my ( $got, $want ) = @_;
    my $shown = defined $got ? ( ref($got) && ref($got) ne 'AAPP::JSON::Boolean' ? AAPP::JSON::encode($got) : "$got" ) : '(undef)';
    if ( ref($want) eq 'ARRAY' ) {
        return "is [$shown], not a list"                                                       if ref($got) ne 'ARRAY';
        return "has " . scalar( @{$got} ) . ' items, want ' . scalar( @{$want} ) . " [$shown]" if @{$got} != @{$want};
        foreach my $i ( 0 .. $#{$want} ) {
            my $why = data_mismatch( $got->[$i], $want->[$i] );
            return "item $i $why" if defined $why;
        }
        return;
    }
    return "is [$shown], not text" if !defined $got || ( ref($got) && ref($got) ne 'AAPP::JSON::Boolean' );
    if ( ref($want) eq 'Regexp' ) {
        return "[$shown] does not match $want" if "$got" !~ $want;
        return;
    }
    return "want [$want] got [$shown]" if "$got" ne $want;
    return;
} ## end sub data_mismatch

# Usage     : my $text = events_text($r)
# Purpose   : A call's events for a failure message, one 'command.event data' line each, at most
#             TEST_RECAP_LINES.
# Returns   : The text, ending with a newline.
sub events_text
{
    my ($r) = @_;
    my @events = @{ $r->{events} // [] };
    return "recorded events: (none)\n"               if !@events;
    splice( @events, 0, @events - TEST_RECAP_LINES ) if @events > TEST_RECAP_LINES;
    return "recorded events:\n" . join( '', map { "  $_->{command}.$_->{event} " . AAPP::JSON::encode( $_->{data} ) . "\n" } @events );
}

# Usage     : AAPP::Tests::register_action('A010', epoch => 'E1', depends => ['A005'], pools => ['L'], code => sub { my ($self) = @_; ... })
# Purpose   : Declares an action of the prepared repository: its epoch, the actions it needs first (of
#             its epoch or an earlier one), the pools its repository needs (for the action worker) and
#             the code that makes its one change, returning a call's result. An action module
#             (t/actions/E<n>.pm) or a test module registers its actions when it is loaded.
# Returns   : 1; dies on a malformed or repeated declaration.
sub register_action
{
    my ( $id, %spec ) = @_;
    my $what = 'register_action(' . ( $id // '' ) . ')';
    die "$what: an action id is A<nnn>\n"               if !defined $id || $id !~ /^A[0-9]{3,}$/;
    die "$what: already registered\n"                   if exists $ACTIONS{$id};
    die "$what: epoch must be one of @EPOCHS\n"         if !defined $spec{epoch} || !grep { $_ eq $spec{epoch} } @EPOCHS;
    die "$what: code must be a sub\n"                   if ref( $spec{code} ) ne 'CODE';
    die "$what: depends must be a list of action ids\n" if defined $spec{depends} && ref( $spec{depends} ) ne 'ARRAY';
    die "$what: pools must be a list of pool letters\n" if defined $spec{pools}   && ref( $spec{pools} ) ne 'ARRAY';
    die "$what: unknown key(s) " . join( ', ', sort grep { !/^(?:epoch|depends|code|pools)$/ } keys %spec ) . "\n"
        if grep { !/^(?:epoch|depends|code|pools)$/ } keys %spec;
    $ACTIONS{$id} = { epoch => $spec{epoch}, depends => [ @{ $spec{depends} // [] } ], code => $spec{code}, pools => [ @{ $spec{pools} // [] } ] };
    return 1;
}

# Usage     : my $r = $self->action('A010')
# Purpose   : The result of a registered action in this sandbox: its prerequisites first, in their
#             order, then the action itself, each run once (a later call reads its snapshot instead).
#             A partial run so replays only the chain its checks depend on. Runs under the state
#             folder's action lock, so two workers never change the repository at once; called from
#             an action's code, it runs under the lock already held. In a check of a file with %NEEDS,
#             it waits for the action worker's snapshot instead (await_action).
# Returns   : The action's result (see run_action); dies when an action is unknown, depends on a later
#             epoch or on itself, or its code failed, now or earlier.
sub action
{
    my ( $self, $id ) = @_;
    return $self->await_action($id) if $self->{test}{needs_file} && !$self->{in_actions};
    return $self->replay( $id, {} ) if $self->{action_lock};
    my $dir = $self->state_dir();
    open( my $lock, '>>', "$dir/.lock" ) or die where() . ": cannot open the action lock in $dir: $!\n";
    flock( $lock, LOCK_EX )              or die where() . ": cannot take the action lock in $dir: $!\n";
    local $self->{action_lock} = 1;
    my $r     = eval { $self->replay( $id, {} ) };
    my $error = $@;
    close($lock);
    die $error if $error;
    return $r;
}

# Usage     : my $r = $self->await_action('A051')
# Purpose   : In a check of a file with %NEEDS: waits for the action worker's snapshot of an action the
#             check's %NEEDS entry names, under the check's watchdog, and reads it.
# Returns   : The snapshot; dies when the check does not name the action, when the action failed (or a
#             prerequisite did), or when the worker ended without running it.
sub await_action
{
    my ( $self, $id ) = @_;
    my $name = $self->{test}{name} // 'this check';
    die where() . ": $name reads action $id, which its %NEEDS entry does not name\n" if !grep { $_ eq $id } @{ $self->{test}{needs} // [] };
    $self->wait_for_snapshots($id);
    my $file = $self->actions_dir() . "/$id.json";
    die where() . ": action $id was not run: the action worker ended without its snapshot\n" if !-f $file;
    my ( $rc, $data, $why ) = AAPP::JSON::decode_file($file);
    die where() . ": action $id: cannot read its snapshot $file: $why\n" if $rc != RETURN_OK;
    die where() . ": action $id failed: $data->{failed}\n"               if defined $data->{failed};
    return $data;
}

# Usage     : $self->wait_for_snapshots(@ids)
# Purpose   : Waits until each action's snapshot exists, or the action worker has ended. The worker calls
#             it before a check's watchdog starts, so the wait is not counted: an action has its own.
# Returns   : 1
sub wait_for_snapshots
{
    my ( $self, @ids ) = @_;
    my $dir = $self->actions_dir();
    while ( grep { !-f "$dir/$_.json" } @ids ) {
        last if -f "$dir/$ACTIONS_DONE";
        Time::HiRes::sleep($ACTION_POLL_SECONDS);
    }
    return 1;
}

# Usage     : my $dir = $self->actions_dir()
# Purpose   : The sandbox folder the action worker writes its snapshots to, made when missing.
# Returns   : Its absolute path.
sub actions_dir
{
    my ($self) = @_;
    my $dir = "$self->{sandbox}/$ACTIONS_DIR_NAME";
    File::Path::make_path($dir) if !-d $dir;
    return $dir;
}

# Usage     : write_snapshot($file, $json)
# Purpose   : Writes a snapshot whole or not at all (a temporary file renamed into place), so a check
#             waiting for it never reads half of one.
# Returns   : 1; dies when it cannot be written.
sub write_snapshot
{
    my ( $file, $json ) = @_;
    write_text( "$file.tmp", $json );
    rename( "$file.tmp", $file ) or die "cannot write $file: $!\n";
    return 1;
}

# Usage     : my $r = $self->replay($id, \%visiting)
# Purpose   : action's walk: runs an action's prerequisites, then the action, unless its snapshot exists.
# Returns   : The action's result; dies as action does.
sub replay
{
    my ( $self, $id, $visiting ) = @_;
    my $spec = $ACTIONS{$id} // die where() . ": action $id is not registered\n";
    die where() . ": action $id depends on itself\n" if $visiting->{$id};
    local $visiting->{$id} = 1;
    my %rank = map { ( $EPOCHS[$_] => $_ ) } 0 .. $#EPOCHS;
    foreach my $need ( @{ $spec->{depends} } ) {
        my $before = $ACTIONS{$need} // die where() . ": action $id depends on $need, which is not registered\n";
        die where() . ": action $id ($spec->{epoch}) depends on $need of the later epoch $before->{epoch}\n"
            if $rank{ $before->{epoch} } > $rank{ $spec->{epoch} };
        $self->replay( $need, $visiting );
    }
    my $file = $self->state_dir() . "/$id.json";
    if ( -f $file ) {
        my ( $rc, $data, $why ) = AAPP::JSON::decode_file($file);
        die where() . ": action $id: cannot read its snapshot $file: $why\n" if $rc != RETURN_OK;
        die "action $id failed earlier: $data->{failed}\n"                   if defined $data->{failed};
        return $data;
    }
    return $self->run_action( $id, $spec->{code} );
} ## end sub replay

# Usage     : my $r = $self->run_action('A010', sub { my ($self) = @_; return $self->lib_call(...) })
# Purpose   : Runs an action's code and writes its snapshot <state_dir>/<id>.json. The code returns a
#             call result, or { results => { name => call result, ... } } for several calls; either
#             may carry facts => { ... }, what its checks read, taken right after the calls.
# Returns   : The result; dies when the code dies or returns neither form, after writing a failure
#             snapshot ({ id, failed }) that stops every later call of the action and its dependants.
sub run_action
{
    my ( $self, $id, $code ) = @_;
    local $self->{action_id} = $id;
    my $r     = eval { $code->($self) };
    my $error = $@ ne '' ? $@ =~ s/\s+$//r : action_result_error( $id, $r );
    my $file  = $self->state_dir() . "/$id.json";
    if ( $error ne '' ) {
        write_snapshot( $file, AAPP::JSON::json_obj( id => AAPP::JSON::json_str($id), failed => AAPP::JSON::json_str($error) ) );
        die "$error\n";
    }
    my @parts = ( id => AAPP::JSON::json_str($id) );
    push @parts, map { ( $_ => AAPP::JSON::encode( $r->{$_} ) ) } grep { exists $r->{$_} } @SNAPSHOT_CALL_KEYS;
    if ( exists $r->{results} ) {
        my %results;
        foreach my $name ( keys %{ $r->{results} } ) {
            my $call = $r->{results}{$name};
            $results{$name} = { map { ( $_ => $call->{$_} ) } grep { exists $call->{$_} } @SNAPSHOT_CALL_KEYS };
        }
        push @parts, results => AAPP::JSON::encode( \%results );
    }
    push @parts, facts => AAPP::JSON::encode( $r->{facts} ) if exists $r->{facts};
    write_snapshot( $file, AAPP::JSON::json_obj(@parts) );
    return $r;
} ## end sub run_action

# Usage     : my $error = action_result_error($id, $r)
# Purpose   : run_action's check of what an action's code returned: a call result (exit) or named call
#             results (results), with facts, when given, as a hash.
# Returns   : '' when the form is right, else the error text.
sub action_result_error
{
    my ( $id, $r ) = @_;
    my $at = where() . ": action $id";
    return "$at returned no call result" if ref($r) ne 'HASH' || ( !exists $r->{exit} && !exists $r->{results} );
    if ( exists $r->{results} ) {
        return "$at: results must be a hash of call results" if ref( $r->{results} ) ne 'HASH';
        my @bad = grep { ref( $r->{results}{$_} ) ne 'HASH' || !exists $r->{results}{$_}{exit} } sort keys %{ $r->{results} };
        return "$at: result(s) " . join( ', ', @bad ) . ' hold no call result' if @bad;
    }
    return "$at: facts must be a hash" if exists $r->{facts} && ref( $r->{facts} ) ne 'HASH';
    return '';
}

# Usage     : my $dir = $self->state_dir()
# Purpose   : The folder of action snapshots, made when missing: the action worker's (actions_dir) for
#             it and for the checks of a file with %NEEDS; in a test of a file listed in %POOLS, its copy
#             of the prepared repository's ($POOL_STATE_DIR_NAME); else the sandbox's.
# Returns   : Its absolute path.
sub state_dir
{
    my ($self) = @_;
    return $self->actions_dir() if $self->{in_actions} || $self->{test}{needs_file};
    my $dir = $POOLS{ $self->{test}{key} // '' } ? "$self->{dir}/$POOL_STATE_DIR_NAME" : "$self->{sandbox}/$STATE_DIR_NAME";
    File::Path::make_path($dir) if !-d $dir;
    return $dir;
}

# Usage     : return $self->skip('why this test cannot run here')
# Purpose   : Marks the test as skipped, printed as 'ok N - <description> # SKIP <reason>'.
# Returns   : A reference to the reason.
sub skip
{
    my ( $self, $reason ) = @_;
    my $text = defined $reason && $reason ne '' ? $reason : 'no reason given';
    return \$text;
}

# Usage     : $self->in_dir($dir, sub { ... })
# Purpose   : Runs test code with $dir as the working directory (a second clone, a fix worktree), then
#             returns to the directory it was in.
# Returns   : What the code returns; dies with the code's error, after returning.
sub in_dir
{
    my ( $self, $dir, $code ) = @_;
    my $back = Cwd::getcwd();
    chdir($dir) or die where() . ": cannot enter $dir: $!\n";
    my @r     = eval { $code->() };
    my $error = $@;
    chdir($back) or die where() . ": cannot return to $back: $!\n";
    die $error if $error;
    return wantarray ? @r : $r[0];
}

# Usage     : my @cmd = $self->kit_command($perl)
# Purpose   : The argument list that runs Perl code as a command of the sandbox kit (AAPP::Plan,
#             AAPP::CommitEngine and RETURN_OK loaded, STDOUT UTF-8), for run_cmd or exec.
# Returns   : The list.
sub kit_command
{
    my ( $self, $perl ) = @_;
    return ( $^X, "-I$self->{kit}/lib", '-MAAPP::Plan', '-MAAPP::CommitEngine', '-MAAPP::Constants=RETURN_OK', '-e', "binmode(STDOUT, ':encoding(UTF-8)'); $perl" );
}

# Usage     : my $r = $self->kit_run($perl)
# Purpose   : Runs Perl code as a command of the sandbox kit (kit_command) and waits for it.
# Returns   : { exit, out, err, all }.
sub kit_run
{
    my ( $self, $perl ) = @_;
    my $r = $self->run_cmd( $self->kit_command($perl) );
    $r->{all} = $r->{out} . $r->{err};
    return $r;
}

# Usage     : my $pid = $self->kit_start($perl, $ready)
# Purpose   : Starts Perl code as a command of the sandbox kit in the background (output in "$ready.out")
#             and waits up to 30s until it writes the file $ready; dies when it never does.
# Returns   : Its PID.
sub kit_start
{
    my ( $self, $perl, $ready ) = @_;
    my @cmd = $self->kit_command($perl);
    my $pid = fork() // die "cannot fork: $!\n";
    if ( $pid == 0 ) {
        open( STDOUT, '>', "$ready.out" ) or POSIX::_exit(126);
        open( STDERR, '>&', \*STDOUT )   or POSIX::_exit(126);
        exec {$^X} @cmd or POSIX::_exit(127);
    }
    my $until = time() + 30;
    select( undef, undef, undef, 0.05 ) while !-e $ready && time() < $until && waitpid( $pid, 1 ) == 0;
    die "the command never got ready:\n" . read_text("$ready.out") if !-e $ready;
    return $pid;
}

# Usage     : my @lines = lock_lines('plans')
# Purpose   : The lines of the project's lock list of a lease domain (.git/aapp-locker/<domain>).
# Returns   : The lines.
sub lock_lines
{
    my ($domain) = @_;
    return grep { $_ ne '' } split( /\n/, read_text(".git/aapp-locker/$domain") );
}

# Usage     : my $head = $self->plans_head()
# Purpose   : The plans worktree's HEAD.
# Returns   : The commit id.
sub plans_head
{
    my ($self) = @_;
    return $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out};
}

# Usage     : my $code = plans_commit_code('test: kit', 'current/P7-fixture.md')
# Purpose   : Perl code for kit_run that commits the paths in the plans worktree and prints the commit's
#             message; a refused commit exits 4.
# Returns   : The code.
sub plans_commit_code
{
    my ( $subject, @paths ) = @_;
    my $list = join( ', ', map {"'$_'"} @paths );
    return "my (\$c_rc, \$c_why) = AAPP::CommitEngine::plans_commit('$subject', $list); print \"\$c_why\\n\"; \$c_rc == RETURN_OK or exit 4;";
}

# Usage     : my $r = $self->lib_call([{ stdin => $text },] 'text', 'out_wrap', $text, 2, 8, 60)
# Purpose   : Calls a kit library function the way %LIBRARIES says: the module's function in a fork of the
#             test process (fresh caches, as in a new aapp run); stdin is empty unless given.
# Returns   : { exit, out, err, ret, events, log_lines }: ret holds the function's return list. Dies when
#             the library is unknown or the function dies.
sub lib_call
{
    my ( $self, @call ) = @_;
    my $opt = ref( $call[0] ) eq 'HASH' ? shift(@call) : {};
    my ( $library, $function, @args ) = @call;
    my $target = $LIBRARIES{$library};
    die where() . ": lib_call: unknown library '$library' (see \%AAPP::Tests::LIBRARIES)\n" if !defined $target;
    return $self->perl_call( $opt, $target, $function, @args );
}

# Usage     : fresh_process()
# Purpose   : Starts a forked child as a new aapp process starts: the run settings at their defaults and no
#             cache of what the parent read (paths, settings, files).
# Returns   : 1
sub fresh_process
{
    $AAPP::Logger::verbosity = AAPP::Constants::DEFAULT_VERBOSITY;
    $AAPP::Logger::to_stderr = 0;
    $AAPP::Logger::command   = '';
    {
        no warnings 'once';
        $AAPP::Runner::global_json  = 0;
        $AAPP::Runner::global_quiet = 0;
    }
    %AAPP::Paths::paths      = ();
    %AAPP::Paths::held_locks = ();
    AAPP::Git::forget()   if defined &AAPP::Git::forget;
    AAPP::Config::reset() if defined &AAPP::Config::reset;
    AAPP::Cache::forget_all() if defined &AAPP::Cache::forget_all;
    %AAPP::Adoption::init_files_changed = ();
    return 1;
}

# Usage     : my $r = $self->perl_call({ stdin => $text, config => { 'aapp.docs' => 'false' } }, 'AAPP::Text', 'out_wrap', @args)
# Purpose   : lib_call's Perl side: the function runs in a forked child with its output captured and
#             its stdin read from the given text as UTF-8 (as 'perl -CSA' gives an aapp run); config
#             sets settings for that call only (AAPP::Config::override, no git). The events it records
#             in memory join those the sliced logs gained. A library call is no command: the plan files
#             it wrote stay and its leases are released when it returns (release_leases => 0, as
#             verb_call gives, leaves them to the command's own commit or exit).
# Returns   : { exit, out, err, ret, events, log_lines }; dies when the function does not exist or dies.
sub perl_call
{
    my ( $self, $opt, $package, $function, @args ) = @_;
    my $n = ++$self->{counter};
    my ( $in, $out, $err, $ret ) = map { "$self->{scratch}/call.$$.$n.$_" } qw(in out err ret);
    write_text( $in, $opt->{stdin} // '' );
    my $marks = $self->log_marks();
    my $pid   = fork();
    die where() . ": cannot fork for ${package}::$function: $!\n" if !defined $pid;
    if ( $pid == 0 ) {
        open( STDIN,  '<:encoding(UTF-8)', $in )  or POSIX::_exit(126);
        open( STDOUT, '>',                 $out ) or POSIX::_exit(126);
        open( STDERR, '>',                 $err ) or POSIX::_exit(126);
        binmode( $_, ':encoding(UTF-8)' ) for \*STDOUT, \*STDERR;
        my %r;
        AAPP::Logger::clear_events();
        fresh_process();
        my $done = eval {
            if ( $opt->{env} ) {
                @ENV{ keys %{ $opt->{env} } } = values %{ $opt->{env} };
                my ( $ok, $top ) = AAPP::Git::toplevel();
                $ENV{REPO_ROOT} = $top if $ok == RETURN_OK;
            }
            require( ( $package =~ s{::}{/}gr ) . '.pm' );
            my $code = $package->can($function) or die "${package}::$function does not exist\n";
            AAPP::Config::override( %{ $opt->{config} } ) if $opt->{config};
            $r{ret} = [ $code->(@args) ];
            # A library call is no command: what it wrote stays, its leases released (a verb's are not).
            AAPP::Lease::lease_release( AAPP::Lease::lease_files() ) if ( $opt->{release_leases} // 1 ) && defined &AAPP::Lease::lease_files;
            1;
        };
        $r{died}   = $@ if !$done;
        $r{events} = [@AAPP::Logger::EVENTS];
        STDOUT->flush();
        STDERR->flush();
        Storable::nstore( \%r, $ret );
        exit 0;
    } ## end if ( $pid == 0 )
    waitpid( $pid, 0 );
    my $status = $?;
    my %r      = ( exit => $status & 127 ? 128 + ( $status & 127 ) : $status >> 8, out => read_text($out), err => read_text($err), ret => [] );
    my $got    = -f $ret ? Storable::retrieve($ret) : {};
    unlink( $in, $out, $err, $ret );
    die where() . ": ${package}::$function died: $got->{died}" if defined $got->{died};
    $r{ret} = $got->{ret} // [];
    @r{qw(events log_lines)} = $self->log_slice( $marks, $got->{events} // [] );
    return \%r;
} ## end sub perl_call

# Usage     : $self->init_repo()
# Purpose   : A fixture step: an empty git repository in the current directory.
# Returns   : 1; dies when git fails.
sub init_repo
{
    my ($self) = @_;
    $self->git_or_die( 'init_repo', AAPP::Git::init_repo('.') );
    return 1;
}

# Usage     : my $value = $self->git_or_die('what it sets up', AAPP::Git::Index::commit(...))
# Purpose   : Test setup through AAPP::Git: the value of a call that must succeed.
# Returns   : The call's value; dies naming the step, where it was called and git's message when it fails.
sub git_or_die
{
    my ( $self, $what, $rc, $value ) = @_;
    die where() . ": $what: git failed: " . AAPP::Git::last_error() . "\n" if $rc != RETURN_OK;
    return $value;
}

# Usage     : my $sha = $self->commit_in('.', 'a.txt', "text\n", 'message')
# Purpose   : Test setup: writes a file in a work tree and commits it there, the kit's hooks left out.
# Returns   : The new commit id; dies when git fails.
sub commit_in
{
    my ( $self, $wt, $file, $text, $message ) = @_;
    write_text( "$wt/$file", $text );
    $self->git_or_die( "commit_in stage $file", AAPP::Git::Index::stage( [$file], { dir => $wt } ) );
    return $self->git_or_die( "commit_in commit $file", AAPP::Git::Index::commit( $message, { dir => $wt, hooks => 0 } ) );
}

# Usage     : $self->hookless([$dir])
# Purpose   : Turns off git hooks in a test repository by setting core.hooksPath to the null device;
#             linked worktrees share the repository config.
# Returns   : 1; dies when git config fails.
sub hookless
{
    my ( $self, $dir ) = @_;
    $self->git_or_die( 'hookless', AAPP::Git::Config::config_set( 'core.hooksPath', File::Spec->devnull(), { dir => $dir } ) );
    return 1;
}

# Usage     : my $path = $self->register_hook($event, $body, $mode)
# Purpose   : Writes a shell handler (a /bin/sh script of $body) under .git and makes it the project's
#             only registered hook, for $event in $mode (default gate), 30 seconds.
# Returns   : The handler's path.
sub register_hook
{
    my ( $self, $event, $body, $mode ) = @_;
    my $common = common_dir_of('.') // die where() . ": register_hook: not in a git repository\n";
    my $path   = "$common/hook-$event.sh";
    write_text( $path, "#!/bin/sh\n$body\n" );
    chmod( 0755, $path ) or die where() . ": cannot chmod $path: $!\n";
    write_registry( registry_line( $event, $path, 30, $mode // 'gate' ) );
    return $path;
}

# Usage     : my $line = registry_line($event, $path, $timeout, $mode [, @more])
# Purpose   : A registry line of a script, its hash taken from the file now; a relative path is read from
#             the current directory.
# Returns   : The line, with its newline.
sub registry_line
{
    my ( $event, $path, $timeout, $mode, @more ) = @_;
    require AAPP::HookDispatcher;
    my $hash = AAPP::HookDispatcher::compute_file_sha256($path) // die where() . ": registry_line: cannot read $path\n";
    return join( "\t", $event, $path, "sha256:$hash", $timeout, $mode, @more ) . "\n";
}

# Usage     : my $file = registry_place([$dir])
# Purpose   : The sandbox machine's hook registry of the repository at $dir (default the current one), as
#             AAPP::Hook::registry_file gives it there.
# Returns   : The path; dies outside a repository.
sub registry_place
{
    my ($dir) = @_;
    require AAPP::Hook;
    my $back = Cwd::getcwd();
    chdir( $dir // '.' ) or die where() . ": registry_place: cannot enter $dir: $!\n";
    local %ENV = %ENV;
    delete @ENV{qw(REPO_ROOT AAPP_REPO_ROOT)};
    local %AAPP::Paths::paths = ();    # the repository at $dir, as a run there would see it
    my $file = AAPP::Hook::registry_file();
    chdir($back) or die where() . ": registry_place: cannot return to $back: $!\n";
    return $file // die where() . ": registry_place: no repository at " . ( $dir // '.' ) . "\n";
}

# Usage     : my $text = registry_text([$dir])
# Purpose   : What the sandbox machine's hook registry of a repository holds, to put it back later.
# Returns   : The text; '' without a registry.
sub registry_text
{
    my $file = registry_place(@_);
    return -f $file ? read_text($file) : '';
}

# Usage     : my $file = write_registry($text [, $dir])
# Purpose   : Makes $text the sandbox machine's hook registry of a repository; '' leaves no hook.
# Returns   : The file's path.
sub write_registry
{
    my ( $text, $dir ) = @_;
    my $file = registry_place($dir);
    File::Path::make_path( File::Basename::dirname($file) );
    write_text( $file, $text );
    return $file;
}

# Usage     : $self->fake_signer([$dir])
# Purpose   : Signs the repository's commits with a stand-in for gpg (gpg.program: a script that writes a
#             dummy signature) and turns commit.gpgsign on, so signing tests need no key.
# Returns   : 1; dies when git config fails.
sub fake_signer
{
    my ( $self, $dir ) = @_;
    my $path = "$self->{scratch}/fake-gpg.sh";
    write_text( $path, "#!/bin/sh\ncat >/dev/null\necho '[GNUPG:] SIG_CREATED D 1 8 00 0 FAKE' >&2\n"
        . "printf '%s\\n' '-----BEGIN PGP SIGNATURE-----' '' 'ZmFrZQ==' '-----END PGP SIGNATURE-----'\n" );
    chmod( 0755, $path ) or die where() . ": cannot chmod $path: $!\n";
    foreach my $pair ( [ 'gpg.program', $path ], [ 'user.signingkey', 'FAKE' ], [ 'commit.gpgsign', 'true' ] ) {
        $self->git_or_die( "fake_signer $pair->[0]", AAPP::Git::Config::config_set( @{$pair}, { dir => $dir } ) );
    }
    return 1;
}

# Usage     : my $line = $self->kit_line($perl)
# Purpose   : A shell line that runs Perl code as a command of the sandbox kit (kit_command), for a handler.
# Returns   : The line.
sub kit_line
{
    my ( $self, $perl ) = @_;
    return join( ' ', map { "'" . s/'/'\\''/gr . "'" } $self->kit_command($perl) );
}

# Usage     : my $r = $self->commit_with_hooks({ msg => $m, paths => [...], amend => 0, env => {...}, config => {...}, dir => $wt })
# Purpose   : Runs PreCommit, CommitMsg, git commit (hooks off), PostCommit, and (for amend) PostRewrite
#             in-process through perl_call (hooks compiled once in the parent).
# Returns   : { exit, out, err, phase, sha, events, log_lines }.
sub commit_with_hooks
{
    my ( $self, $opt ) = @_;
    require AAPP::Hooks::PreCommit;
    require AAPP::Hooks::CommitMsg;
    require AAPP::Hooks::PostCommit;
    require AAPP::Hooks::PostRewrite;
    require AAPP::Git::Refs;

    my $dir    = $opt->{dir};
    my $gitopt = defined $dir ? { dir => $dir } : {};
    if ( $opt->{paths} && @{ $opt->{paths} } ) {
        $self->git_or_die( 'commit_with_hooks stage', AAPP::Git::Index::stage( $opt->{paths}, $gitopt ) );
    }
    my $old_sha = $opt->{amend} ? ( AAPP::Git::Refs::rev( 'HEAD', $gitopt ) )[1] : '';

    my $call_opt = { env => $opt->{env}, config => $opt->{config} };
    my $pc       = $self->perl_call( $call_opt, 'AAPP::Hooks::PreCommit', 'run', 'AAPP::Hooks::PreCommit' );
    my $pc_rc    = $pc->{ret}[0] // 1;
    if ( $pc_rc != 0 ) {
        return { exit => $pc_rc, out => $pc->{out}, err => $pc->{err}, phase => 'pre-commit', events => $pc->{events}, log_lines => $pc->{log_lines} };
    }

    my $msg      = $opt->{msg} // '';
    my $msg_file = "$self->{scratch}/commit_msg.$$." . ( ++$self->{counter} );
    write_text( $msg_file, $msg );
    my $cm    = $self->perl_call( $call_opt, 'AAPP::Hooks::CommitMsg', 'run', 'AAPP::Hooks::CommitMsg', $msg_file );
    my $cm_rc = $cm->{ret}[0] // 1;
    unlink($msg_file);
    my $out = $pc->{out} . $cm->{out};
    my $err = $pc->{err} . $cm->{err};

    if ( $cm_rc != 0 ) {
        return {
            exit      => $cm_rc,
            out       => $out,
            err       => $err,
            phase     => 'commit-msg',
            events    => [ @{ $pc->{events} },    @{ $cm->{events} } ],
            log_lines => [ @{ $pc->{log_lines} }, @{ $cm->{log_lines} } ]
        };
    }

    my ( $ok, $sha ) = AAPP::Git::Index::commit( $msg, { amend => $opt->{amend}, hooks => 0, ( defined $dir ? ( dir => $dir ) : () ) } );
    if ( $ok != RETURN_OK ) {
        return {
            exit      => 1,
            out       => $out,
            err       => $err . AAPP::Git::last_error() . "\n",
            phase     => 'commit',
            events    => [ @{ $pc->{events} },    @{ $cm->{events} } ],
            log_lines => [ @{ $pc->{log_lines} }, @{ $cm->{log_lines} } ]
        };
    }

    my $post = $self->perl_call( $call_opt, 'AAPP::Hooks::PostCommit', 'run', 'AAPP::Hooks::PostCommit' );
    $out .= $post->{out};
    $err .= $post->{err};
    my @events = ( @{ $pc->{events} },    @{ $cm->{events} },    @{ $post->{events} } );
    my @lines  = ( @{ $pc->{log_lines} }, @{ $cm->{log_lines} }, @{ $post->{log_lines} } );
    my $rc     = $post->{ret}[0] // 0;

    if ( $opt->{amend} && $old_sha ne '' && $rc == 0 ) {
        my ( undef, $new_sha ) = AAPP::Git::Refs::rev( 'HEAD', $gitopt );
        my $pr = $self->perl_call( { %{$call_opt}, stdin => "$old_sha $new_sha\n" }, 'AAPP::Hooks::PostRewrite', 'run', 'AAPP::Hooks::PostRewrite', 'amend' );
        $out .= $pr->{out};
        $err .= $pr->{err};
        push @events, @{ $pr->{events} };
        push @lines,  @{ $pr->{log_lines} };
        $rc = $pr->{ret}[0] // 0;
    }

    return { exit => $rc, out => $out, err => $err, sha => $sha, phase => 'done', events => \@events, log_lines => \@lines };
} ## end sub commit_with_hooks

# Usage     : my $repo = $self->setup_shared_repo([$root [, @pools]])
# Purpose   : Builds the prepared repository (AAPP::TestRepo) under $root, the sandbox by default, with
#             the pools named ('D', 'I', ...; all when none is), and records it as the run's shared
#             repository.
# Returns   : The repository's absolute path; dies when a step fails.
sub setup_shared_repo
{
    my ( $self, $root, @pools ) = @_;
    require AAPP::TestRepo;
    $self->{shared_repo} = AAPP::TestRepo::setup_shared_repo( $self, $root // $self->{sandbox}, @pools );
    return $self->{shared_repo};
}

# Usage     : $self->init_project()
# Purpose   : A fixture step: a git repository with one commit and the kit initialized (aapp init).
# Returns   : 1; dies when a step fails.
sub init_project
{
    my ($self) = @_;
    $self->init_repo();
    $self->commit_in( '.', 'main.py', "print('hello')\n", 'initial commit' );
    $self->ok_cmd( 'aapp', 'init' );
    return 1;
}

# Usage     : my $text = cmd_text(@command)
# Purpose   : A command as one readable line.
# Returns   : The text.
sub cmd_text
{
    my (@cmd) = @_;
    return join( ' ', map { /^[\w.\/:=@+-]+$/ ? $_ : "'" . s/'/'\\''/gr . "'" } @cmd );
}

# Usage     : my $text = output_text($r)
# Purpose   : A command's output for a failure message: stdout and stderr, at most TEST_RECAP_LINES lines each.
# Returns   : The text, ending with a newline, or '' when there was none.
sub output_text
{
    my ($r) = @_;
    my $text = '';
    foreach my $stream (qw(out err)) {
        my @lines = split( /\n/, $r->{$stream} // '' );
        next                                           if !@lines;
        splice( @lines, 0, @lines - TEST_RECAP_LINES ) if @lines > TEST_RECAP_LINES;
        $text .= "$stream:\n" . join( '', map { "  $_\n" } @lines );
    }
    return $text;
}

1;
