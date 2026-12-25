package AAPP::T::Core::Paths;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd            ();
use File::Basename ();
use File::Path     ();
use AAPP::Tests    ();

# Each test_<name> sub is described by its line in lib/docs/core/paths.md. Run alone: prove -l t/core/paths.t

# Usage     : fixture($self)
# Purpose   : A repository on main with one commit and a develop branch.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_repo();
    $self->ok_cmd( 'git', 'branch', '-M', 'main' );
    AAPP::Tests::write_text( 'a.txt', "one\n" );
    $self->ok_cmd( 'git', 'add', 'a.txt' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'initial commit' );
    $self->ok_cmd( 'git', 'branch', 'develop' );
    return 1;
}

# Usage     : my $wt = side_worktree($self)
# Purpose   : A linked worktree of the test's repository on a new branch 'side', in the scratch folder.
# Returns   : Its path.
sub side_worktree
{
    my ($self) = @_;
    my $wt = "$self->{scratch}/wt-" . File::Basename::basename( Cwd::getcwd() );
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', '-b', 'side', $wt );
    return $wt;
}

# Usage     : my $path = git_path($self, $dir, @args)
# Purpose   : What git rev-parse answers in a folder, as a real path.
# Returns   : The path.
sub git_path
{
    my ( $self, $dir, @args ) = @_;
    my $out = $self->ok_cmd( 'git', '-C', $dir, 'rev-parse', '--path-format=absolute', @args )->{out} =~ s/\n\z//r;
    return Cwd::realpath($out) // $out;
}

# Usage     : my $path = real($path)
# Purpose   : A path with its links resolved; a file that does not exist yet keeps its folder resolved.
# Returns   : The path.
sub real
{
    my ($path) = @_;
    return '' if !defined $path;
    return Cwd::realpath($path) // ( ( Cwd::realpath( $path =~ s{/[^/]+\z}{}r ) // '' ) . ( $path =~ m{(/[^/]+)\z} )[0] );
}

sub test_paths_derived_without_git
{
    my ($self) = @_;
    my $wt   = side_worktree($self);
    my $here = Cwd::getcwd();
    $self->eq_or_die( real( $self->lib_call( 'paths', 'git_dir_of', $wt )->{ret}[0] ), git_path( $self, $wt, '--git-dir' ), 'a linked worktree\'s git dir' );
    $self->eq_or_die( real( $self->lib_call( 'paths', 'git_dir_of', $here )->{ret}[0] ), git_path( $self, $here, '--git-dir' ), 'this checkout\'s git dir' );
    $self->eq_or_die( real( $self->lib_call( 'paths', 'buffer_path', $wt )->{ret}[0] ), real( git_path( $self, $wt, '--git-path', 'aapp_active_plan' ) ),
        'a worktree\'s buffer is where git puts it' );
    $self->eq_or_die( real( $self->lib_call( 'paths', 'buffer_path' )->{ret}[0] ), real( git_path( $self, $here, '--git-path', 'aapp_active_plan' ) ),
        'this checkout\'s buffer by default' );
    $self->eq_or_die( real( $self->lib_call( 'paths', 'exclude_path' )->{ret}[0] ), real( git_path( $self, $wt, '--git-path', 'info/exclude' ) ),
        'info/exclude is the shared one' );
    $self->true_or_die( !defined $self->lib_call( 'paths', 'git_dir_of', $self->{scratch} )->{ret}[0], 'a folder without .git has none' );
    return 1;
}

sub test_branch_read_from_head
{
    my ($self) = @_;
    my $wt = side_worktree($self);
    $self->eq_or_die( $self->lib_call( 'paths', 'current_branch' )->{ret}[0], 'main', 'this checkout\'s branch' );
    $self->eq_or_die( $self->lib_call( 'paths', 'branch_of', $wt )->{ret}[0], 'side', 'another worktree\'s branch' );
    $self->ok_cmd( 'git', '-C', $wt, 'checkout', '-q', '--detach' );
    $self->eq_or_die( $self->lib_call( 'paths', 'branch_of', $wt )->{ret}[0], 'HEAD', 'a detached worktree reads HEAD' );
    my $unborn = "$self->{scratch}/unborn";
    $self->ok_cmd( 'git', 'init', '-q', $unborn );
    $self->ok_cmd( 'git', '-C', $unborn, 'symbolic-ref', 'HEAD', 'refs/heads/trunk' );
    my $r = $self->in_dir( $unborn, sub { $self->lib_call( 'paths', 'current_branch' ) } );
    $self->eq_or_die( $r->{ret}[0], 'trunk', 'a branch without commits still has its name' );
    return 1;
}

sub test_refs_present_in_one_call
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'update-ref', 'refs/remotes/origin/develop', 'HEAD' );
    $self->ok_cmd( 'git', 'update-ref', 'refs/remotes/up/release', 'HEAD' );
    $self->ok_cmd( 'git', 'update-ref', 'refs/remotes/up/release-2', 'HEAD' );
    my @asked = ( 'refs/heads/develop', 'refs/heads/dev', 'refs/heads/main', 'refs/remotes/*/release', 'refs/remotes/*/nothing' );
    my $found = $self->perl_call( {}, 'AAPP::Git::Refs', 'refs_present', \@asked )->{ret}[1];
    $self->eq_or_die( join( ' ', map { $found->{$_} } @asked[ 0 .. 2 ] ), '1 0 1', 'each full ref, a prefix of another is not one' );
    $self->eq_or_die( join( ' ', @{ $found->{'refs/remotes/*/release'} } ), 'refs/remotes/up/release', 'a * stands for one remote' );
    $self->eq_or_die( scalar @{ $found->{'refs/remotes/*/nothing'} }, 0, 'and finds none when none matches' );
    $self->eq_or_die( $self->perl_call( {}, 'AAPP::Git::Refs', 'ref_exists', 'refs/remotes/origin/develop' )->{ret}[1], 1, 'ref_exists for one ref' );
    $self->eq_or_die( $self->lib_call( 'state', 'branch_ref', 'release' )->{ret}[0], 'up/release', 'branch_ref falls back to a remote one' );
    return 1;
}

sub test_worktrees_listed_once
{
    my ($self) = @_;
    $self->ok_cmd( 'git', '-C', side_worktree($self), 'checkout', '-q', '--detach' );
    my @wts = @{ $self->perl_call( {}, 'AAPP::Git::Worktree', 'worktree_list' )->{ret}[1] };
    $self->eq_or_die( scalar @wts, 2, 'both worktrees' );
    $self->eq_or_die( real( $wts[0]{path} ), real( Cwd::getcwd() ), 'the main one first' );
    $self->eq_or_die( $wts[0]{branch}, 'main', 'with its branch' );
    $self->eq_or_die( $wts[1]{branch}, '', 'a detached one has none' );
    $self->match_or_die( $wts[1]{head}, qr/^[0-9a-f]{40}$/, 'but its commit' );
    return 1;
}

sub test_git_show_many_reads_objects
{
    my ($self) = @_;
    AAPP::Tests::write_text( 'a.txt', "two é\n" );
    AAPP::Tests::write_text( 'b c.txt', "spaced\n" );
    $self->ok_cmd( 'git', 'add', 'a.txt', 'b c.txt' );
    my $blobs = $self->perl_call( {}, 'AAPP::Git::History', 'show_many', [ ':a.txt', 'HEAD:a.txt', ':b c.txt', ':missing.txt' ] )->{ret}[1];
    $self->eq_or_die( $blobs->{':a.txt'}, "two é\n", 'the staged text, as UTF-8' );
    $self->eq_or_die( $blobs->{'HEAD:a.txt'}, "one\n", 'the committed text' );
    $self->eq_or_die( $blobs->{':b c.txt'}, "spaced\n", 'a name with a space' );
    $self->true_or_die( !exists $blobs->{':missing.txt'}, 'an object git cannot find is left out' );
    return 1;
}

sub test_kit_worktree_of_path
{
    my ($self) = @_;
    File::Path::make_path('.agents');
    my $at = sub { return $self->lib_call( 'paths', 'kit_worktree', $_[0] )->{ret}[0] };
    $self->eq_or_die( real( $at->('.agents/CODEMAP.md') ), real( Cwd::getcwd() . '/.agents' ), 'a path in .agents lies in its worktree' );
    $self->true_or_die( !defined $at->('lib/AAPP/Paths.pm'), 'a code path lies in none' );
    $self->true_or_die( !defined $at->('.githooks/pre-commit'), 'an absent worktree gives none' );
    $self->true_or_die( !defined $at->('.agentsx/a.md'), 'a folder named like one is not one' );
    return 1;
}

sub test_kit_dir_resolves_link
{
    my ($self) = @_;
    my $kit  = "$self->{scratch}/linked-kit";
    my $data = "$self->{scratch}/linked-data";
    File::Path::make_path( "$kit/lib/AAPP", $data );
    AAPP::Tests::write_text( "$kit/lib/AAPP/JSON.pm", "1;\n" );
    symlink( $kit, "$data/aapp-kit" ) or die "cannot link $data/aapp-kit: $!\n";
    my $got = $self->lib_call( { env => { XDG_DATA_HOME => $data, AAPP_LIB => '' } }, 'paths', 'kit_dir' )->{ret}[0];
    $self->eq_or_die( $got, Cwd::realpath($kit), 'the installed kit is its real path, not the link' );
    return 1;
}

sub test_template_path_reads_kit_only
{
    my ($self) = @_;
    my $home = "$self->{scratch}/tpl-home";
    my $kit  = "$self->{scratch}/tpl-kit";
    File::Path::make_path( "$home/documents", "$kit/lib/AAPP", "$kit/templates/documents", 'templates/documents' );
    AAPP::Tests::write_text( "$home/documents/plan-template.md",          "home\n" );
    AAPP::Tests::write_text( "$kit/lib/AAPP/JSON.pm",                     "1;\n" );
    AAPP::Tests::write_text( "$kit/templates/documents/plan-template.md", "kit\n" );
    AAPP::Tests::write_text( 'templates/documents/rfc-template.md',       "checkout\n" );
    my $at = sub {
        my ( $rc, $path ) = @{ $self->lib_call( { env => $_[0] }, 'paths', 'template_path', $_[1] )->{ret} };
        return $rc == AAPP::Constants::RETURN_OK ? $path : undef;
    };
    $self->eq_or_die( $at->( { AAPP_TEMPLATES => $home }, 'documents/plan-template.md' ), "$home/documents/plan-template.md", 'AAPP_TEMPLATES is the home when set' );
    $self->eq_or_die( $at->( { AAPP_TEMPLATES => '', AAPP_LIB => "$kit/lib" }, 'documents/plan-template.md' ),
        Cwd::realpath($kit) . '/templates/documents/plan-template.md', 'else the kit\'s templates/' );
    $self->true_or_die( !defined $at->( { AAPP_TEMPLATES => '', AAPP_LIB => "$kit/lib" }, 'documents/rfc-template.md' ),
        'a template only in the checkout\'s templates/ is not found' );
    return 1;
}

sub test_template_path_missing_refuses
{
    my ($self) = @_;
    my $home = "$self->{scratch}/tpl-empty";
    File::Path::make_path($home);
    my $r = $self->lib_call( { env => { AAPP_TEMPLATES => $home } }, 'paths', 'template_path', 'documents/none.md' );
    $self->eq_or_die( $r->{ret}[0], AAPP::Constants::RETURN_FAIL, 'a missing template gives no path' );
    $self->match_or_die( $r->{ret}[1], qr{\Q$home/documents/none.md\E not found.*aapp install}, 'the refusal names the path and aapp install' );
    $self->eq_or_die( $r->{out} . $r->{err}, '', 'nothing printed' );
    return 1;
}

sub test_scratch_path
{
    my ($self) = @_;
    $self->true_or_die( !defined $self->lib_call( 'paths', 'scratch_path', 'P-12' )->{ret}[0], 'no plans worktree: no path' );
    File::Path::make_path('.plans');
    my $plans = $self->lib_call( 'paths', 'resolve' )->{ret}[0]{plans_dir} // '';
    $self->true_or_die( $plans ne '', 'the plans worktree resolves' );
    $self->eq_or_die( $self->lib_call( 'paths', 'scratch_path', 'P-12' )->{ret}[0], "$plans/pickup/scratch/P-12.md", 'this repository\'s plans worktree' );
    $self->eq_or_die( $self->lib_call( 'paths', 'scratch_path', 'P-12', '/x/.plans' )->{ret}[0], '/x/.plans/pickup/scratch/P-12.md', 'the plans worktree given' );
    return 1;
}

sub test_review_rfc_dir
{
    my ($self) = @_;
    $self->true_or_die( !defined $self->lib_call( 'paths', 'review_rfc_dir' )->{ret}[0], 'no plans worktree: no path' );
    File::Path::make_path('.plans');
    my $plans = $self->lib_call( 'paths', 'resolve' )->{ret}[0]{plans_dir} // '';
    $self->true_or_die( $plans ne '', 'the plans worktree resolves' );
    $self->eq_or_die( $self->lib_call( 'paths', 'review_rfc_dir' )->{ret}[0], "$plans/pickup/scratch/review", 'this repository\'s plans worktree' );
    $self->eq_or_die( $self->lib_call( 'paths', 'review_rfc_dir', '/x/.plans' )->{ret}[0], '/x/.plans/pickup/scratch/review', 'the plans worktree given' );
    return 1;
}

sub test_issue_ledger_places
{
    my ($self) = @_;
    File::Path::make_path( '.plans/done', '.plans/release/v1.0.0', 'sub' );
    AAPP::Tests::write_text( $_, '' ) for map {".plans/$_"} qw(ISSUES.md done/000-issues-archive.md done/000-issues-archive-overflow.md release/v1.0.0/000-issues-archive.md);
    my $plans = $self->lib_call( 'paths', 'resolve' )->{ret}[0]{plans_dir} // '';
    $self->eq_or_die( $self->in_dir( 'sub', sub { $self->lib_call( 'paths', 'issues_ledger' )->{ret}[0] } ), "$plans/ISSUES.md", 'from a subdirectory: the plans worktree' );
    $self->eq_or_die( $self->lib_call( 'paths', 'ledger_rel', 'issues_queue' )->{ret}[0], 'issues_road_map.md', 'ledger_rel: the path inside the plans worktree' );
    my $env = { env => { AAPP_LEDGER_ISSUES => '/x/ISSUES.md' } };
    $self->eq_or_die( $self->lib_call( $env, 'paths', 'issues_ledger', '/y/.plans' )->{ret}[0], '/x/ISSUES.md', 'a file the caller names wins, the plans worktree given too' );
    $self->eq_or_die( $self->lib_call( $env, 'paths', 'issues_archive' )->{ret}[0], "$plans/done/000-issues-archive.md", 'each override is its own ledger\'s' );
    my @files = map { s{^\Q$plans\E/}{}r } @{ $self->lib_call( 'paths', 'issues_archive_files' )->{ret} };
    $self->eq_or_die( "@files", 'done/000-issues-archive.md done/000-issues-archive-overflow.md release/v1.0.0/000-issues-archive.md', 'issues_archive_files: the archive, its overflow, the release bundles\'' );
    $self->eq_or_die( $self->lib_call( 'paths', 'offline_mounted' )->{ret}[0], 0, 'no .offline worktree: not mounted' );
    $self->true_or_die( !defined $self->lib_call( 'paths', 'offline_ledger', 'issues_ledger' )->{ret}[0], 'not mounted: no offline ledger' );
    File::Path::make_path('.offline');
    AAPP::Tests::write_text( '.offline/.git', "gitdir: x\n" );
    my $offline = Cwd::getcwd() . '/.offline';
    $self->eq_or_die( $self->lib_call( 'paths', 'offline_mounted' )->{ret}[0], 1, 'a .offline worktree: mounted' );
    $self->eq_or_die( $self->lib_call( 'paths', 'offline_ledger', 'issues_archive' )->{ret}[0], "$offline/done/000-issues-archive.md", 'offline_ledger: its path there' );
    my $r = $self->run_cmd( $self->kit_command('AAPP::Paths::ledger_use_offline(); print join(" ", AAPP::Paths::issues_ledger(), AAPP::Paths::issues_queue(), $ENV{AAPP_LEDGER_OFFLINE});') );
    $self->eq_or_die( $r->{out}, "$offline/ISSUES.md $offline/issues_road_map.md 1", 'ledger_use_offline: the accessors give the offline ledgers from then on: ' . $r->{err} );
    return 1;
}

sub test_ledger_paths
{
    my ($self) = @_;
    $self->true_or_die( !defined $self->lib_call( 'paths', 'issues_ledger' )->{ret}[0], 'no plans worktree: no path' );
    File::Path::make_path('.plans');
    my $plans = $self->lib_call( 'paths', 'resolve' )->{ret}[0]{plans_dir} // '';
    my %want  = (
        archive_ledger  => 'done/000-archive-ledger.md',
        aborted_ledger  => 'aborted/000-aborted-ledger.md',
        issues_ledger   => 'ISSUES.md',
        issues_archive  => 'done/000-issues-archive.md',
        issues_overflow => 'done/000-issues-archive-overflow.md',
        plans_queue     => 'plans_road_map.md',
        issues_queue    => 'issues_road_map.md',
    );
    foreach my $name ( sort keys %want ) {
        $self->eq_or_die( $self->lib_call( 'paths', $name )->{ret}[0], "$plans/$want{$name}", "$name in this repository's plans worktree" );
        $self->eq_or_die( $self->lib_call( 'paths', $name, '/x/.plans' )->{ret}[0], "/x/.plans/$want{$name}", "$name in the plans worktree given" );
    }
    $self->eq_or_die( $self->lib_call( 'paths', 'release_ledger', 'v0.9.0', '/x/.plans' )->{ret}[0], '/x/.plans/release/v0.9.0/000-archive-ledger.md', 'release_ledger of a tag' );
    $self->eq_or_die( $self->lib_call( 'paths', 'release_issues_archive', 'v0.9.0', '/x/.plans' )->{ret}[0], '/x/.plans/release/v0.9.0/000-issues-archive.md', 'release_issues_archive of a tag' );
    foreach my $tag (qw(v0.9.0 v0.10.0 v0.9.1 v1.0.0 nightly)) {
        File::Path::make_path(".plans/release/$tag");
        AAPP::Tests::write_text( ".plans/release/$tag/000-archive-ledger.md", "# $tag\n" );
    }
    File::Path::make_path('.plans/release/v2.0.0');
    my @tags = map { m{/release/([^/]+)/} ? $1 : $_ } @{ $self->lib_call( 'paths', 'release_ledgers' )->{ret} };
    $self->eq_or_die( "@tags", 'v1.0.0 v0.10.0 v0.9.1 v0.9.0 nightly', 'release_ledgers: those that exist, newest first by version number, a tag with no digits last' );
    my $died = eval { $self->lib_call( 'paths', 'ledger_file', 'pickup' ); 1 } ? '' : $@;
    $self->match_or_die( $died, qr/AAPP: no ledger 'pickup'/, 'a name that is no ledger dies' );
    return 1;
}

sub test_remove_plan_rfcs
{
    my ($self) = @_;
    $self->eq_or_die( $self->lib_call( 'paths', 'remove_plan_rfcs', 'P-12' )->{ret}[0], 0, 'no plans worktree: 0 removed' );
    my $dir = '.plans/pickup/scratch/review';
    $self->eq_or_die( $self->lib_call( 'paths', 'remove_plan_rfcs', 'P-12', '.plans' )->{ret}[0], 0, 'missing dir: 0 removed' );
    File::Path::make_path($dir);
    for my $name (qw(p12-first-rfc.md p12-second-rfc.md p120-other-rfc.md topic-rfc.md notes.txt)) {
        open my $fh, '>', "$dir/$name" or die $!;
        close $fh;
    }
    $self->eq_or_die( $self->lib_call( 'paths', 'remove_plan_rfcs', 'P-12', '.plans' )->{ret}[0], 2, 'removed two RFCs for P-12' );
    $self->true_or_die( !-e "$dir/p12-first-rfc.md" && !-e "$dir/p12-second-rfc.md", 'P-12 RFCs gone' );
    $self->true_or_die( -e "$dir/p120-other-rfc.md" && -e "$dir/topic-rfc.md" && -e "$dir/notes.txt", 'adjacent plan, topic RFC and notes kept' );
    return 1;
}

sub test_lock_wait_reads_config
{
    my ($self) = @_;
    $self->eq_or_die( $self->lib_call( 'paths', 'lock_wait' )->{ret}[0], 60, 'no setting: 60 seconds' );
    $self->eq_or_die( $self->lib_call( { config => { 'aapp.lockWait' => '7' } }, 'paths', 'lock_wait' )->{ret}[0], 7, 'aapp.lockWait sets it' );
    $self->eq_or_die( $self->lib_call( { config => { 'aapp.lockWait' => '0' } }, 'paths', 'lock_wait' )->{ret}[0], 0, 'zero is a wait of none' );
    $self->eq_or_die( $self->lib_call( { config => { 'aapp.lockWait' => 'soon' } }, 'paths', 'lock_wait' )->{ret}[0], 60, 'a value that is no number: the default' );
    return 1;
}

# Usage     : my $lock = held_by($self, $name, $pid)
# Purpose   : A named lock written as held by the PID.
# Returns   : Its folder.
sub held_by
{
    my ( $self, $name, $pid ) = @_;
    my $lock = $self->lib_call( 'paths', 'lock_path', $name )->{ret}[0];
    File::Path::make_path($lock);
    AAPP::Tests::write_text( "$lock/pid", "$pid\n" );
    return $lock;
}

sub test_lock_refusal_names_lock_wait
{
    my ($self) = @_;
    my $lock = held_by( $self, 'test/held', getppid() );
    my $r = $self->lib_call( { config => { 'aapp.lockWait' => '0' } }, 'paths', 'lock_acquire', 'test/held', undef, 'Test' );
    File::Path::remove_tree($lock);
    $self->eq_or_die( $r->{ret}[0], AAPP::Constants::RETURN_FAIL, 'a held lock is refused at the limit' );
    $self->true_or_die( index( $r->{ret}[1], "raise the limit with 'git config aapp.lockWait <seconds>'" ) >= 0, 'naming aapp.lockWait', $r->{ret}[1] );
    $self->true_or_die( index( $r->{ret}[1], 'limit 0s' ) >= 0, 'with the wait it read', $r->{ret}[1] );
    return 1;
}

sub test_eperm_holder_alive
{
    my ($self) = @_;
    $self->eq_or_die( $self->lib_call( 'paths', 'holder_alive', 1 )->{ret}[0], 1, 'PID 1 lives, though kill 0 fails with EPERM for another user' );
    my $lock = held_by( $self, 'test/eperm', 1 );
    my $held = $self->lib_call( 'paths', 'lock_held', 'test/eperm' )->{ret}[0];
    File::Path::remove_tree($lock);
    $self->eq_or_die( $held, 1, 'a lock held by such a process stays held' );
    return 1;
}

sub test_lock_max_age_outlives_issue_fix_wait
{
    my ($self) = @_;
    $self->eq_or_die( $self->lib_call( 'paths', 'lock_max_age' )->{ret}[0], 3600, 'the default fix wait (5 min) is shorter: LOCK_MAX_AGE' );
    $self->eq_or_die( $self->lib_call( { config => { 'aapp.issueFixWait' => '90' } }, 'paths', 'lock_max_age' )->{ret}[0], 90 * 60 + 300, 'a 90-minute fix wait plus the margin' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
