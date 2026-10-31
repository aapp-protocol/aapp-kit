package AAPP::T::Core::TestRepo;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd        ();
use File::Path ();
use AAPP::Config   ();
use AAPP::Tests    ();
use AAPP::TestRepo ();

# Each test_<name> sub is described by its line in lib/docs/core/test_repo.md. Run alone: prove -l t/core/test_repo.t

# The prepared repository takes longer to build than a test's default watchdog allows.
our %TIMEOUT = map { ( $_ => 120 ) } qw(test_matrix_in_sync_and_plans_committed);

# Usage     : fixture($self)
# Purpose   : The prepared repository, built once under the fixture folder.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->setup_shared_repo( Cwd::getcwd() );
    return 1;
}

# Usage     : my $text = git_out($self, @args)
# Purpose   : A git command's output in the copied repository, without its final whitespace.
# Returns   : The text.
sub git_out
{
    my ( $self, @args ) = @_;
    return $self->ok_cmd( 'git', '-C', 'repo', @args )->{out} =~ s/\s+\z//r;
}

# Usage     : my $text = plan($id)
# Purpose   : A seeded plan's text, read from the copied repository.
# Returns   : The text.
sub plan
{
    my ($n) = @_;
    my ($seed) = grep { $_->[0] == $n } @AAPP::TestRepo::PLANS;
    return AAPP::Tests::read_text( 'repo/.plans/current/' . AAPP::TestRepo::plan_file( $n, $seed->[1] ) );
}

sub test_branches_and_remotes
{
    my ($self) = @_;
    $self->eq_or_die( git_out( $self, 'symbolic-ref', '--short', 'HEAD' ), 'develop', 'develop is checked out' );
    my $c0 = git_out( $self, 'rev-parse', 'develop~1' );
    $self->eq_or_die( git_out( $self, 'rev-parse', $_ ), $c0, "$_ is cut from C0" ) for @AAPP::TestRepo::BRANCHES;
    my $remote = git_out( $self, 'ls-remote', '--heads', 'origin' );
    $self->match_or_die( $remote, qr{refs/heads/develop$}m, 'origin holds develop' );
    $self->match_or_die( $remote, qr{^\Q$c0\E\trefs/heads/remote-only/dev$}m, 'and remote-only/dev at C0' );
    $self->eq_or_die( $self->run_cmd( 'git', '-C', 'repo', 'rev-parse', '--verify', '-q', 'refs/heads/remote-only/dev' )->{exit}, 1, 'remote-only/dev is not a local branch' );
    return 1;
}

sub test_pools_and_shared_docs
{
    my ($self) = @_;
    foreach my $pool (@AAPP::TestRepo::POOLS) {
        my ( $letter, $count ) = ( lc( $pool->[0] ), $pool->[1] );
        my @files = glob("repo/src/$letter*.py");
        $self->eq_or_die( scalar(@files), $count, "pool $letter has $count files" );
    }
    $self->file_exists_or_die("repo/$_") for qw(README.md CHANGELOG.md ARCHITECTURE.md .agents/CODEMAP.md);
    $self->eq_or_die( git_out( $self, 'status', '--porcelain' ), '', 'the code checkout is clean' );
    return 1;
}

sub test_seeds_the_plans
{
    my ($self) = @_;
    my @files = glob('repo/.plans/current/*.md');
    $self->eq_or_die( scalar(@files), scalar(@AAPP::TestRepo::PLANS), 'one file per seeded plan, nothing else' );
    $self->eq_or_die( scalar(@AAPP::TestRepo::PLANS), 40, '40 seeded plans' );
    foreach my $seed (@AAPP::TestRepo::PLANS) {
        my ( $n, $pool, $status, $targets ) = @{$seed};
        my $text = plan($n);
        $self->match_or_die( $text, qr/^\* \*\*Plan ID:\*\* P-$n$/m, "P-$n names itself" );
        my $name = AAPP::Config::plan_state_field( $AAPP::TestRepo::STATUS{$status}, 'name' );
        $self->match_or_die( $text, qr/^\* \*\*Status:\*\* .*\b\Q$name\E$/m, "P-$n is $name" );
        $self->match_or_die( $text, qr/^- \[ \] `\Q$_\E` -> /m, "P-$n targets $_" ) for @{$targets};
        $self->true_or_die( $text !~ m{src/path/to/|\[YYYY-MM-DD\]|P-XX}, "P-$n keeps no template placeholder" );
    }
    $self->match_or_die( plan(9),  qr/^\* \*\*Members:\*\* P-11, P-12, P-13, P-10$/m, 'a group lists its members, amendments last' );
    $self->match_or_die( plan(10), qr/^\* \*\*Kind:\*\* amendments\n.*^\* \*\*Group:\*\* P-9\n/ms, 'an amendments member of its group' );
    $self->match_or_die( plan(21), qr/^\* \*\*Blocked On:\*\* #3 \(was .*\bFrozen\)$/m, 'a blocked plan names its issue' );
    $self->match_or_die( plan(23), qr/^\* \*\*Target Issue \/ Milestone:\*\* #2$/m, 'a plan made for an issue' );
    $self->match_or_die( plan(25), qr/^\* \*\*Also Closes:\*\* #5, #6\n.*### 🧪 Required Tests.*`t\/mock_d03\.t::test_seeded`.*### 🧪 Required Test Files/ms, 'closes and TDD sections' );
    $self->match_or_die( plan(53), qr/^\* \*\*Emergency Hotfixes:\*\* #11, #12, #13$/m, 'recorded hotfixes' );
    $self->true_or_die( plan(16) !~ /^## Architecture & Codemap/m, 'P-16 lacks its Architecture & Codemap section' );
    $self->match_or_die( plan(9), qr/^## Architecture & Codemap/m, 'another group keeps it' );
    $self->match_or_die( plan(56), qr/^\* \*\*Members:\*\* P-57, P-59, P-58$/m, 'P-56 has two code members' );
    foreach my $part ( [ 'ARCHITECTURE.md', 'Architecture' ], [ '.agents/CODEMAP.md', 'Codemap' ] ) {
        $self->match_or_die( plan(56), qr/^### \Q$part->[0]\E\n<!-- aapp-base: new -->\n````markdown\n## Seed K 56 $part->[1]\n/m,
            "P-56 adds a section to $part->[0]" );
    }
    return 1;
}

sub test_seeds_issues_and_queue
{
    my ($self) = @_;
    my $ledger = AAPP::Tests::read_text('repo/.plans/ISSUES.md');
    my @rows   = $ledger =~ /^\| (#[0-9]+) \|/mg;
    $self->eq_or_die( "@rows", '#2 #3 #4 #5 #6 #7 #8', 'active issues #2..#8 in order' );
    $self->match_or_die( $ledger, qr/^\| #2 \|.*\| \[P-23\]\(current\/P23-seed-d-23\.md\) \| [^|]*`Planned` \|  \|$/m, '#2 is planned for P-23' );
    $self->match_or_die( $ledger, qr/^\| #6 \|.*\| [^|]*`Incubated` \| third\/other \|$/m, '#6 names its branch' );
    $self->match_or_die( AAPP::Tests::read_text('repo/.plans/done/000-issues-archive.md'), qr/^\| #1 \| `High` \| `CORE` \|/m, '#1 is archived' );
    my $queue = AAPP::Tests::read_text('repo/.plans/issues_road_map.md');
    $self->match_or_die( $queue, qr/^## 🧱 Plan Blockers\n- \[ \] #3 -> .* \(blocks P-21\)$/m, '#3 blocks P-21' );
    $self->match_or_die( $queue, qr/^### Normal\n- \[ \] #2 -> .* \(queued [0-9-]+\)$/m, '#2 is queued at Normal' );
    $self->eq_or_die( git_out( $self, 'config', 'aapp.issueId' ), 9, 'the next issue is #9' );
    $self->eq_or_die( git_out( $self, 'config', 'aapp.planId' ),  34, 'the next plan is P-34' );
    return 1;
}

sub test_matrix_in_sync_and_plans_committed
{
    my ($self) = @_;
    my $r = $self->in_dir( 'repo', sub { $self->run_aapp( 'matrix', 'check' ) } );
    $self->eq_or_die( $r->{exit}, 0, 'aapp matrix check finds the matrix in sync' . AAPP::Tests::output_text($r) );
    my $matrix = AAPP::Tests::read_text('repo/.plans/state_matrix.md');
    $self->true_or_die( $matrix =~ /^## 🚦 Recommended Implementation Roadmap\n(.*?)^(?:---|## )/ms && $1 !~ /^[0-9]+\. /m, 'the Roadmap is empty' );
    my @linked = $matrix =~ m{\]\(current/([^)]+)\)}g;
    $self->true_or_die( -f "repo/.plans/current/$_", "the matrix links $_, a seeded plan" ) for @linked;
    $self->eq_or_die( git_out( $self, '-C', '.plans', 'status', '--porcelain' ), '', 'the plans worktree is committed' );
    $self->match_or_die( git_out( $self, '-C', '.plans', 'log', '-1', '--format=%s' ), qr/^seed: plans and issues/, 'in one seed commit' );
    return 1;
}

sub test_settings_and_log
{
    my ($self) = @_;
    $self->eq_or_die( git_out( $self, 'config', $_->[0] ), $_->[1], "$_->[0] is $_->[1]" ) for @AAPP::TestRepo::CONFIG;
    $self->eq_or_die( git_out( $self, 'config', 'aapp.perlLogFile' ), 'aapp.log', 'the kit log is on' );
    my $r = $self->in_dir( 'repo', sub { $self->perl_call( {}, 'AAPP::Logger', 'log_event', 'seed', 'check', {} ) } );
    $self->event_or_die( $r, 'seed', 'check' );
    $self->match_or_die( AAPP::Tests::read_text('repo/.git/aapp.log'), qr/ \[EVENT\] .*"command":"seed","event":"check"/, 'the event is in repo/.git/aapp.log' );
    return 1;
}

sub test_seeds_one_pool_only
{
    my ($self) = @_;
    my $root = "$self->{scratch}/pool-d.$$";
    my $repo = $self->setup_shared_repo( $root, 'D' );
    my @src  = map { s{.*/}{}r } glob("$repo/src/*.py");
    $self->eq_or_die( join( ' ', grep { !/^d/ } @src ), '', 'only Pool D source files' );
    $self->eq_or_die( scalar(@src), 16, 'all sixteen of them' );
    my @plans = sort { $a <=> $b } map { /\/P([0-9]+)-/ ? $1 : () } glob("$repo/.plans/current/*.md");
    my @want  = sort { $a <=> $b } map { $_->[0] } grep { $_->[1] eq 'D' } @AAPP::TestRepo::PLANS;
    $self->eq_or_die( "@plans", "@want", 'only the Pool D plans' );
    my @rows = AAPP::Tests::read_text("$repo/.plans/ISSUES.md") =~ /^\| (#[0-9]+) \|/mg;
    $self->eq_or_die( "@rows", '#2 #4 #5 #6 #7', 'only the Pool D issues' );
    $self->match_or_die( AAPP::Tests::read_text("$repo/.plans/done/000-issues-archive.md"), qr/^\| #1 \|/m, '#1 is archived in every repository' );
    my $queue = AAPP::Tests::read_text("$repo/.plans/issues_road_map.md");
    $self->true_or_die( $queue !~ /#3 ->/ && $queue =~ /^- \[ \] #2 -> /m, 'the queue holds #2, not the Pool I blocker #3' );
    my $r = $self->in_dir( $repo, sub { $self->run_aapp( 'matrix', 'check' ) } );
    $self->eq_or_die( $r->{exit}, 0, 'the matrix is in sync' . AAPP::Tests::output_text($r) );
    my $bad = eval { AAPP::TestRepo::setup_shared_repo( $self, "$self->{scratch}/none.$$", 'X' ); 1 } ? '' : $@;
    $self->match_or_die( $bad, qr/unknown pool\(s\) X; pools are C D G I K L S/, 'an unknown pool is refused, naming the pools' );
    File::Path::remove_tree($root);
    return 1;
}

sub test_companions_and_edges
{
    my ($self) = @_;
    $self->eq_or_die( $self->run_cmd( 'git', '-C', 'comp-non-aapp', 'rev-parse', 'HEAD' )->{exit}, 0, 'comp-non-aapp is a repository with a commit' );
    $self->true_or_die( !-e 'comp-non-aapp/.plans', 'without the kit' );
    $self->file_exists_or_die('comp-aapp/.plans/ISSUES.md');
    $self->true_or_die( -d 'edges/non_repo' && !defined AAPP::Tests::common_dir_of('edges/non_repo'), 'edges/non_repo lies in no repository' );
    $self->eq_or_die( $self->run_cmd( 'git', '-C', 'edges/empty_ledgers', 'rev-parse', 'HEAD' )->{exit}, 0, 'edges/empty_ledgers is a repository' );
    $self->true_or_die( !-e 'edges/empty_ledgers/.plans', 'without ledgers' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
