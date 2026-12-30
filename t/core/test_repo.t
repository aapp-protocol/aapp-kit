package AAPP::T::Core::TestRepo;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd        ();
use File::Path ();
use AAPP::Config    ();
use AAPP::Doc       ();
use AAPP::Doc::Plan ();
use AAPP::Tests     ();
use AAPP::TestRepo ();

# Each test_<name> sub is described by its line in lib/docs/core/test_repo.md. Run alone: prove -l t/core/test_repo.t

# The prepared repository takes longer to build than a test's default watchdog allows.
our %TIMEOUT = map { ( $_ => 120 ) } qw(test_plans_queue_empty_and_plans_committed);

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

# Usage     : my $doc = plan($id)
# Purpose   : A seeded plan, read from the copied repository through AAPP::Doc::Plan.
# Returns   : The document.
sub plan
{
    my ($n) = @_;
    my ($seed) = grep { $_->[0] == $n } @AAPP::TestRepo::PLANS;
    return ( AAPP::Doc::Plan->plan_read( 'repo/.plans/current/' . AAPP::TestRepo::plan_file( $n, $seed->[1] ) ) )[1];
}

# Usage     : my @lines = sub_lines($doc, 'Blast Radius', 'Target Files')
# Purpose   : A level-3 sub-block's lines after its heading, without their endings.
# Returns   : The lines (none when the sub-block is missing).
sub sub_lines
{
    my ( $doc, $key, $name ) = @_;
    my $sub = $doc->sub_block( $key, $name ) or return ();
    return map { AAPP::Doc::bare($_) } map { $doc->_flatten($_) } @{$sub}[ 1 .. $#{$sub} ];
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
    $self->eq_or_die( scalar(@AAPP::TestRepo::PLANS), 36, '36 seeded plans' );
    foreach my $seed (@AAPP::TestRepo::PLANS) {
        my ( $n, $pool, $status, $targets ) = @{$seed};
        my $doc = plan($n);
        $self->eq_or_die( $doc->header('Plan ID'), "P-$n", "P-$n names itself" );
        my $slug = $AAPP::TestRepo::STATUS{$status};
        $self->eq_or_die( $doc->header('Status'), AAPP::Config::plan_status_render($slug), "P-$n is " . AAPP::Config::plan_state_field( $slug, 'name' ) );
        my %paths = map { ( ( AAPP::Doc::Targets::target_parse($_) // {} )->{path} // '' ) => 1 } sub_lines( $doc, 'Blast Radius', 'Target Files' );
        $self->true_or_die( $paths{$_}, "P-$n targets $_" ) for @{$targets};
        $self->true_or_die( $doc->text() !~ m{src/path/to/|\[YYYY-MM-DD\]|P-XX}, "P-$n keeps no template placeholder" );
    }
    $self->eq_or_die( plan(9)->header('Members'), 'P-11, P-12, P-13', 'a group lists its members' );
    $self->true_or_die( plan(9)->sub_block( 'Amendments Ledger', 'Scope Requests' ) && plan(9)->sub_block( 'Amendments Ledger', 'Decisions' ), 'a group carries its Amendments Ledger' );
    my ( $ids, $was ) = AAPP::Doc::Head::blocked_on_parse( plan(21)->header('Blocked On') );
    $self->eq_or_die( "@{$ids}", '#3', 'a blocked plan names its issue' );
    $self->eq_or_die( $was, AAPP::Config::plan_status_render( $AAPP::TestRepo::STATUS{frozen} ), 'and the status it had' );
    $self->eq_or_die( plan(23)->header('Target Issue'), '#2', 'a plan made for an issue' );
    $self->eq_or_die( plan(25)->header('Also Closes'), '#5, #6', 'a plan closing more issues' );
    my ($required) = map { AAPP::Doc::Targets::target_parse($_) // () } sub_lines( plan(25), 'Implementation Steps', 'Required Tests' );
    $self->eq_or_die( ( $required // {} )->{path}, 't/mock_d03.t::test_seeded', 'its TDD sections' );
    $self->true_or_die( plan(25)->sub_block( 'Blast Radius', 'Required Test Files' ), 'and its Required Test Files' );
    $self->eq_or_die( plan(53)->header('Emergency Hotfixes'), '#11, #12, #13', 'recorded hotfixes' );
    $self->true_or_die( !defined plan(16)->section('Architecture & Codemap'), 'P-16 lacks its Architecture & Codemap section' );
    $self->true_or_die( defined plan(9)->section('Architecture & Codemap'), 'another group keeps it' );
    $self->eq_or_die( plan(56)->header('Members'), 'P-57, P-59', 'P-56 has two code members' );
    foreach my $part ( [ 'ARCHITECTURE.md', 'Architecture' ], [ '.agents/CODEMAP.md', 'Codemap' ] ) {
        my @lines = sub_lines( plan(56), 'Architecture & Codemap', $part->[0] );
        $self->eq_or_die( join( "\n", @lines[ 0 .. 2 ] ), "<!-- aapp-base: new -->\n````markdown\n## Seed K 56 $part->[1]", "P-56 adds a section to $part->[0]" );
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
    $self->match_or_die( $ledger, qr/^\| #6 \|.*\| [^|]*`Incubated` \| `third\/other` \|$/m, '#6 names its branch' );
    $self->match_or_die( AAPP::Tests::read_text('repo/.plans/done/000-issues-archive.md'), qr/^\| #1 \| `High` \| `CORE` \|/m, '#1 is archived' );
    my $queue = AAPP::Tests::read_text('repo/.plans/issues_road_map.md');
    $self->match_or_die( $queue, qr/^## 🧱 Plan Blockers\n- \[ \] #3 -> .* \(blocks P-21\)$/m, '#3 blocks P-21' );
    $self->match_or_die( $queue, qr/^### Normal\n- \[ \] #2 -> .* \(queued [0-9-]+\)$/m, '#2 is queued at Normal' );
    $self->eq_or_die( git_out( $self, 'config', 'aapp.issueId' ), 9, 'the next issue is #9' );
    $self->eq_or_die( git_out( $self, 'config', 'aapp.planId' ),  34, 'the next plan is P-34' );
    return 1;
}

sub test_plans_queue_empty_and_plans_committed
{
    my ($self) = @_;
    # No board is seeded: the plans queue, where there is one, holds no plan (the schema queues none).
    my $queue = 'repo/.plans/plans_road_map.md';
    if ( -f $queue ) {
        $self->true_or_die( AAPP::Tests::read_text($queue) !~ /^- `P-[0-9]+`/m, 'the plans queue is empty' );
    }
    $self->eq_or_die( git_out( $self, '-C', '.plans', 'status', '--porcelain' ), '', 'the plans worktree is committed' );
    $self->match_or_die( git_out( $self, '-C', '.plans', 'log', '-1', '--format=%s' ), qr/^seed: plans and issues/, 'in one seed commit' );
    return 1;
}

sub test_settings_and_log
{
    my ($self) = @_;
    $self->eq_or_die( git_out( $self, 'config', $_->[0] ), $_->[1], "$_->[0] is $_->[1]" ) for @AAPP::TestRepo::CONFIG;
    $self->eq_or_die( git_out( $self, 'config', 'aapp.logFile' ), 'aapp.log', 'the kit log is on' );
    my $r = $self->in_dir( 'repo', sub { $self->perl_call( {}, 'AAPP::Logger', 'log_event', 'seed', 'check', {} ) } );
    $self->event_or_die( $r, 'seed', 'check' );
    $self->match_or_die( AAPP::Tests::read_text('repo/.git/aapp.log'), qr/ \[ EVENT  \] .*"command":"seed","event":"check"/, 'the event is in repo/.git/aapp.log' );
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
    if ( -f "$repo/.plans/plans_road_map.md" ) {
        $self->true_or_die( AAPP::Tests::read_text("$repo/.plans/plans_road_map.md") !~ /^- `P-[0-9]+`/m, 'the plans queue holds no plan' );
    }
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
