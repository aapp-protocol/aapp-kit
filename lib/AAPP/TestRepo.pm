package AAPP::TestRepo;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Copy ();
use File::Path ();
use POSIX      ();

use AAPP::Config    ();
use AAPP::Doc       ();
use AAPP::Doc::Head ();
use AAPP::Doc::Targets ();
use AAPP::Lease ();
use AAPP::Ledger::IssueQueue ();
use AAPP::Ledger::Issues ();
use AAPP::Paths     ();
use AAPP::Tests     ();
use AAPP::Git         ();
use AAPP::Git::Config ();
use AAPP::Git::Refs   ();
use AAPP::Git::Index  ();
use AAPP::Git::Remote ();

# The prepared repository of the test suites (.plans/pickup/perl-port-single-repo-schema.md §2): built
# once, under a root folder, by setup_shared_repo. Every list below is that schema's, in its order.

# Pools: the letter, the number of source files src/<letter>01.py .. src/<letter><nn>.py (lowercase). A
# pool also owns the plans and issues that name it; no pool refers to another, so any of them can be
# seeded alone.
our @POOLS = ( [ 'L', 8 ], [ 'S', 8 ], [ 'C', 6 ], [ 'G', 8 ], [ 'I', 12 ], [ 'D', 16 ], [ 'K', 12 ] );

# Branches cut from C0 and kept here; the one pushed to origin only, then deleted here.
our @BRANCHES       = qw(module/auth third/other);
our $REMOTE_ONLY    = 'remote-only/dev';
our $DEV_BRANCH     = 'develop';
our $NEXT_PLAN_ID   = 34;
our $NEXT_ISSUE_ID  = 9;

# Repository settings at E0 (schema §3, Epoch E0).
our @CONFIG = (
    [ 'aapp.planWorktrees',  'off' ],
    [ 'aapp.aiAttribution',  'lax' ],
    [ 'aapp.commitMode',     'atomic' ],
    [ 'aapp.changelogMode',  'plan' ],
    [ 'aapp.integrate',      'squash' ],
    [ 'aapp.issueFixWait',   '0' ],
    [ 'aapp.planId',         $NEXT_PLAN_ID ],
    [ 'aapp.issueId',        $NEXT_ISSUE_ID ],
);

# Plan statuses by their seed word: the slug of the kit's plan-state registry (AAPP::Config), which
# renders the Status text.
our %STATUS = ( review => 'under-review', refining => 'refining', frozen => 'frozen', blocked => 'blocked' );

# The seeded plans (schema §2.3): number, pool, status, Target Files, and what else the header holds:
# type (group), group, members (a group's), issue (Target Issue),
# closes (Also Closes), blocked_on, hotfixes (Emergency Hotfixes), tdd (a required test file),
# no_arch (a group without its Architecture & Codemap section), docs (a group with one new section
# for ARCHITECTURE.md and one for .agents/CODEMAP.md).
our @PLANS = (
    [ 1,   'S', 'frozen',   [ 'src/s01.py', 'README.md' ] ],
    [ 3,   'S', 'frozen',   ['src/s01.py'] ],
    [ 4,   'S', 'frozen',   [ 'src/s03.py', 'README.md' ] ],
    [ 5,   'S', 'refining', ['src/s04.py'] ],
    [ 6,   'S', 'refining', ['src/s05.py'] ],
    [ 7,   'C', 'frozen',   [ 'src/c01.py', 'src/c02.py' ] ],
    [ 8,   'C', 'frozen',   ['src/c03.py'] ],
    [ 9,   'G', 'frozen',   [], { type => 'group', members => [ 11, 12, 13 ] } ],
    [ 11,  'G', 'frozen',   ['src/g01.py'], { group => 9 } ],
    [ 12,  'G', 'frozen',   ['src/g02.py'], { group => 9 } ],
    [ 13,  'G', 'frozen',   ['src/g05.py'], { group => 9 } ],
    [ 14,  'G', 'frozen',   [], { type => 'group', members => [18] } ],
    [ 16,  'G', 'refining', [], { type => 'group', members => [17], no_arch => 1 } ],
    [ 17,  'G', 'frozen',   ['src/g06.py'], { group => 16 } ],
    [ 18,  'G', 'frozen',   ['src/g07.py'], { group => 14 } ],
    [ 21,  'I', 'blocked',  ['src/i01.py'], { blocked_on => 3 } ],
    [ 22,  'I', 'frozen',   ['src/i02.py'] ],
    [ 23,  'D', 'frozen',   ['src/d01.py'], { issue => 2 } ],
    [ 24,  'D', 'blocked',  ['src/d02.py'], { blocked_on => 2 } ],
    [ 25,  'D', 'frozen',   ['src/d03.py'], { tdd => 't/mock_d03.t', closes => [ 5, 6 ] } ],
    [ 27,  'D', 'frozen',   ['src/d05.py'], { issue => 7 } ],
    [ 28,  'D', 'frozen',   ['src/d06.py'] ],
    [ 280, 'D', 'review',   ['src/d12.py'] ],
    [ 31,  'D', 'frozen',   ['src/d09.py'], { issue => 4 } ],
    [ 33,  'D', 'frozen',   ['src/d11.py'] ],
    [ 50,  'K', 'frozen',   ['src/k01.py'] ],
    [ 51,  'K', 'frozen',   ['src/k02.py'] ],
    [ 52,  'K', 'frozen',   [ 'src/k03.py', 'src/k05.py' ] ],
    [ 53,  'K', 'frozen',   ['src/k04.py'], { hotfixes => [ 11, 12, 13 ] } ],
    [ 54,  'K', 'frozen',   ['src/k10.py'] ],
    [ 55,  'K', 'frozen',   ['src/k06.py'] ],
    [ 56,  'K', 'frozen',   [], { type => 'group', members => [ 57, 59 ], docs => 1 } ],
    [ 57,  'K', 'frozen',   ['src/k07.py'], { group => 56 } ],
    [ 59,  'K', 'frozen',   ['src/k09.py'], { group => 56 } ],
    [ 60,  'K', 'frozen',   ['src/k13.py'] ],
    [ 61, 'K', 'frozen',   [ 'src/k11.py', 'src/k12.py' ] ],
);

# The seeded issues (schema §2.4): number, pool, severity, type, Location, status (a slug of the
# issue-state registry, AAPP::Config), plan (Target Plan / Fix), branch, and where the work queue lists
# it (normal | blocks <plan>). #1, archived and resolved by C0, belongs to every repository.
our @ISSUES = (
    { n => 2, pool => 'D', sev => 'High',   type => 'CORE', at => 'src/d01.py',       status => 'planned',   plan => 23, queue => 'normal' },
    { n => 3, pool => 'I', sev => 'High',   type => 'CORE', at => 'src/i01.py:10-20', status => 'incubated', queue => 'blocks 21' },
    { n => 4, pool => 'D', sev => 'Medium', type => 'CORE', at => 'src/d09.py',       status => 'planned',   plan => 31 },
    { n => 5, pool => 'D', sev => 'Medium', type => 'CORE', at => 'src/d03.py',       status => 'incubated' },
    { n => 6, pool => 'D', sev => 'Medium', type => 'CORE', at => 'src/d03.py',       status => 'incubated', branch => 'third/other' },
    { n => 7, pool => 'D', sev => 'Medium', type => 'CORE', at => 'src/d05.py',       status => 'planned',   plan => 27 },
    { n => 8, pool => 'I', sev => 'Low',    type => 'CORE', at => 'src/i03.py',       status => 'incubated' },
);

# Throwaway folders for the bootstrap edge cases: one outside any repository, one repository without ledgers.
our @EDGES = qw(non_repo empty_ledgers);

# Usage     : my $repo = AAPP::TestRepo::setup_shared_repo($tests, $root [, @pools])
# Purpose   : Builds the prepared repository under $root: repo/ (develop at C0, the kit initialized,
#             the shared docs, the plans queue, the log on, #1 archived) with the source files,
#             plans and issues of the pools named ('D', 'I', ...; all seven when none is), the
#             remotes origin.git, comp-non-aapp and comp-aapp, and edges/.
# Returns   : The repository's absolute path; dies on an unknown pool or naming the step that failed.
sub setup_shared_repo
{
    my ( $t, $root, @pools ) = @_;
    my %known = map { ( $_->[0] => 1 ) } @POOLS;
    @pools = map { $_->[0] } @POOLS if !@pools;
    my @unknown = grep { !$known{$_} } @pools;
    die 'seed: unknown pool(s) ' . join( ', ', @unknown ) . '; pools are ' . join( ' ', sort keys %known ) . "\n" if @unknown;
    my %pick = map { ( $_ => 1 ) } @pools;
    my $repo = "$root/repo";
    File::Path::make_path( $repo, "$root/edges" );
    $t->in_dir( $repo, sub { seed_code( $t, $root, \%pick ) } );
    $t->enable_log($repo);
    $t->in_dir( $repo, sub { seed_plans_and_issues( $t, $root, \%pick ) } );
    seed_companions( $t, $root );
    seed_edges( $t, $root );
    return $repo;
}

# Usage     : seed_code($tests, $root, \%pools)
# Purpose   : In the repository folder: C0 on develop with the pools' files and README.md, the kit
#             initialized and its files committed, the branches, the settings and origin.
# Returns   : 1; dies when a step fails.
sub seed_code
{
    my ( $t, $root, $pick ) = @_;
    $t->git_or_die( 'seed: repository', AAPP::Git::init_repo( '.', { branch => $DEV_BRANCH } ) );
    seed_pools( $t, $pick );
    AAPP::Tests::write_text( 'README.md', "# Prepared repository\n" );
    $t->git_or_die( 'seed: stage C0', AAPP::Git::Index::stage( [], { all => 1 } ) );
    $t->git_or_die( 'seed: commit C0', AAPP::Git::Index::commit( 'C0: prepared repository', { id => 0 } ) );
    $t->git_or_die( "seed: branch $_", AAPP::Git::Refs::branch_create( $_, 'HEAD' ) ) for @BRANCHES;
    $t->ok_cmd( 'aapp', 'init' );
    $t->git_or_die( 'seed: stage init files', AAPP::Git::Index::stage( [], { all => 1 } ) );
    $t->git_or_die( 'seed: commit init files', AAPP::Git::Index::commit( 'track init files', { hooks => 0, id => 0 } ) );
    $t->git_or_die( "seed: setting $_->[0]", AAPP::Git::Config::config_set( $_->[0], $_->[1] ) ) for @CONFIG;
    $t->git_or_die( 'seed: origin', AAPP::Git::init_repo( "$root/origin.git", { bare => 1 } ) );
    $t->git_or_die( 'seed: remote origin', AAPP::Git::Remote::remote_add( 'origin', "$root/origin.git" ) );
    $t->git_or_die( "seed: push $DEV_BRANCH", AAPP::Git::Remote::push_refs( 'origin', [$DEV_BRANCH] ) );
    $t->git_or_die( "seed: push $REMOTE_ONLY", AAPP::Git::Remote::push_refs( 'origin', ["$DEV_BRANCH~1:refs/heads/$REMOTE_ONLY"] ) );
    return 1;
}

# Usage     : seed_pools($tests, \%pools)
# Purpose   : Writes the source files of the pools named, src/<letter><nn>.py, each naming itself.
# Returns   : 1
sub seed_pools
{
    my ( $t, $pick ) = @_;
    File::Path::make_path('src');
    foreach my $pool ( grep { $pick->{ $_->[0] } } @POOLS ) {
        my ( $letter, $count ) = ( lc( $pool->[0] ), $pool->[1] );
        AAPP::Tests::write_text( sprintf( 'src/%s%02d.py', $letter, $_ ), sprintf( "# src/%s%02d.py\n", $letter, $_ ) ) for 1 .. $count;
    }
    return 1;
}

# Usage     : seed_plans_and_issues($tests, $root, \%pools)
# Purpose   : In the repository folder: writes the plans and issues of the pools named (#1 always),
#             seeds the empty plans queue in place of a board and commits the plans worktree through its hooks.
# Returns   : 1; dies when a step fails.
sub seed_plans_and_issues
{
    my ( $t, $root, $pick ) = @_;
    my $day    = POSIX::strftime( '%Y-%m-%d', localtime );
    local $ENV{AAPP_TEMPLATES} = "$t->{kit}/templates";
    my @plans  = grep { $pick->{ $_->[1] } } @PLANS;
    my @issues = grep { $pick->{ $_->{pool} } } @ISSUES;
    my %file   = map { ( $_->[0] => plan_file( $_->[0], $_->[1] ) ) } @plans;
    foreach my $plan (@plans) {
        AAPP::Tests::plan_write( ".plans/current/$file{ $plan->[0] }", plan_text( $day, @{$plan} ) );
    }
    my $c0 = $t->git_or_die( 'seed: C0', AAPP::Git::Refs::short("$DEV_BRANCH~1") );
    seed_issue_rows( $day, $c0, \%file, @issues );
    AAPP::Tests::write_text( '.plans/issues_road_map.md', roadmap_text( AAPP::Tests::read_text('.plans/issues_road_map.md'), $day, @issues ) );
    # The plans queue, holding no plan (the schema queues none).
    my ( $q_rc, $queue ) = AAPP::Paths::template_path('seeds/plans_road_map.md');
    die "seed: no plans queue seed: $queue\n" if $q_rc != AAPP::Constants::RETURN_OK;
    File::Copy::copy( $queue, '.plans/plans_road_map.md' ) or die "seed: cannot copy the plans queue: $!\n";
    $t->git_or_die( 'seed: stage plans', AAPP::Git::Index::stage( [], { all => 1, dir => '.plans' } ) );
    $t->git_or_die( 'seed: commit plans', AAPP::Git::Index::commit( 'seed: plans and issues of the prepared repository', { dir => '.plans', id => 0 } ) );
    return 1;
}

# Usage     : my $name = plan_file(280, 'D')
# Purpose   : A seeded plan's file name in .plans/current/.
# Returns   : 'P<n>-seed-<pool>-<n>.md'.
sub plan_file
{
    my ( $n, $pool ) = @_;
    return "P$n-seed-" . lc($pool) . "-$n.md";
}

# Usage     : my $text = plan_text($day, $n, $pool, $status, \@targets, \%extra)
# Purpose   : A seeded plan written from the kit's own template for its type (plan or group), found
#             through AAPP::Paths::template_path: its id, title, status, doc-header values, Target Files
#             and no open question.
# Returns   : The file's text; dies on an unknown status or a missing template.
sub plan_text
{
    my ( $day, $n, $pool, $status, $targets, $extra ) = @_;
    $extra //= {};
    my $type     = $extra->{type} // 'plan';
    my $template = $AAPP::Tests::TYPE_TEMPLATE{$type};
    my $slug     = $STATUS{$status} // die "seed: P-$n has the unknown status '$status'\n";
    my $glyph    = AAPP::Config::plan_status_render($slug) // die "seed: the plan-state registry has no '$slug'\n";
    my $title    = "Seed $pool $n";
    my ( $t_rc, $path ) = AAPP::Paths::template_path($template);
    die "seed: no template $template: $path\n" if $t_rc != AAPP::Constants::RETURN_OK;
    my $text     = AAPP::Tests::read_text($path);
    # The template's placeholders, filled as 'aapp draft' fills them.
    $text =~ s/P-XX/P-$n/g;
    $text =~ s/\[(?:Feature or Refactor Name|Group Name)\]/$title/g;
    $text =~ s/\[YYYY-MM-DD\]/$day/g;
    my ( $d_rc, $doc ) = AAPP::Doc::Head->from_text( $text, undef );
    die "seed: $template is refused: $doc\n" if $d_rc != AAPP::Constants::RETURN_OK;
    $doc->set_header( 'Status', $glyph );
    $doc->set_header( 'Target Issue', $extra->{issue} ? "#$extra->{issue}" : 'none' );
    $doc->set_header( 'Group',   "P-$extra->{group}" ) if $extra->{group};
    $doc->set_header( 'Members', join( ', ', map {"P-$_"} @{ $extra->{members} } ) ) if $extra->{members};
    $doc->set_header( 'Also Closes', join( ', ', map {"#$_"} @{ $extra->{closes} } ) ) if $extra->{closes};
    $doc->set_header( 'Blocked On', AAPP::Doc::Head::blocked_on_render( ["#$extra->{blocked_on}"], AAPP::Config::plan_status_render( $STATUS{frozen} ), '' ) ) if $extra->{blocked_on};
    $doc->set_header( 'Emergency Hotfixes', join( ', ', map {"#$_"} @{ $extra->{hotfixes} } ) ) if $extra->{hotfixes};
    target_files( $doc, $targets ) if $type ne 'group';
    no_open_question($doc);
    $doc->remove_section('Architecture & Codemap') if $extra->{no_arch};
    group_docs( $doc, $title ) if $extra->{docs};
    tdd_sections( $doc, $extra->{tdd} ) if $extra->{tdd};
    return $doc->text();
}

# The template's example entries of the Blast Radius path lists, by the path each names.
our %EXAMPLE_PATHS = ( 'Target Files' => ['src/path/to/'], 'Out of Bounds' => [ 'src/core/critical_module.ext', 'src/auth/' ] );

# Usage     : drop_examples($doc, 'Target Files')
# Purpose   : Removes the template's example entries from a Blast Radius path list.
# Returns   : The sub-block's list, or undef when the plan has none.
sub drop_examples
{
    my ( $doc, $name ) = @_;
    my $sub = $doc->sub_block( 'Blast Radius', $name ) or return;
    foreach my $i ( reverse 1 .. $#{$sub} ) {
        my $path = AAPP::Doc::Targets::target_path( $sub->[$i] ) // next;
        AAPP::Doc::remove( $sub, undef, $i, 1 ) if grep { index( $path, $_ ) == 0 } @{ $EXAMPLE_PATHS{$name} };
    }
    return $sub;
}

# Usage     : target_files($doc, \@targets)
# Purpose   : Replaces the template's example Target Files and Out of Bounds entries by the plan's targets.
# Returns   : 1
sub target_files
{
    my ( $doc, $targets ) = @_;
    drop_examples( $doc, 'Out of Bounds' );
    drop_examples( $doc, 'Target Files' ) or return 1;
    $doc->sub_append( 'Blast Radius', 'Target Files', AAPP::Doc::Targets::target_render( { path => $_, why => 'Seeded target.' } ) ) foreach @{$targets};
    return 1;
}

# Usage     : no_open_question($doc)
# Purpose   : The template's example question becomes the note of a design with none open.
# Returns   : 1
sub no_open_question
{
    my ($doc) = @_;
    my $list = $doc->section_list('Open Questions') or return 1;
    foreach my $i ( 1 .. $#{$list} ) {
        next if ref( $list->[$i] ) || index( $list->[$i], '* [ ] **Question 1:**' ) != 0;
        AAPP::Doc::replace( $list, undef, $i, 1, "*(None — design is fully specified)*\n" );
        last;
    }
    return 1;
}

# Usage     : group_docs($doc, 'Seed K 56')
# Purpose   : Writes a new section under each file of a group's Architecture & Codemap section
#             ('## <title> Architecture', '## <title> Codemap'), with the base line 'aapp plan commit' stamps
#             on a section the file does not have yet.
# Returns   : 1; dies when the template has no 'No changes.' under a file.
sub group_docs
{
    my ( $doc, $title ) = @_;
    my %part = ( 'ARCHITECTURE.md' => 'Architecture', '.agents/CODEMAP.md' => 'Codemap' );
    foreach my $file ( sort keys %part ) {
        my $sub = $doc->sub_block( 'Architecture & Codemap', $file ) // die "seed: no '$file' section to write\n";
        my ($at) = grep { !ref( $sub->[$_] ) && AAPP::Doc::bare( $sub->[$_] ) eq 'No changes.' } 1 .. $#{$sub};
        die "seed: no '$file' section to write\n" if !defined $at;
        my @fence = ( '<!-- aapp-base: new -->', '````markdown', "## $title $part{$file}", "Seeded section of $title.", '````' );
        AAPP::Doc::replace( $sub, undef, $at, 1, map {"$_\n"} @fence );
    }
    return 1;
}

# Usage     : tdd_sections($doc, 't/mock_d03.t')
# Purpose   : Adds the TDD sections 'aapp tdd' writes (its inject), holding one required test of that file.
# Returns   : 1
sub tdd_sections
{
    my ( $doc, $file ) = @_;
    require AAPP::Runner::Plan::Tdd;
    AAPP::Runner::Plan::Tdd::inject($doc);
    $doc->sub_append( 'Implementation Steps', 'Required Tests', AAPP::Doc::Targets::target_render( { path => "${file}::test_seeded", why => 'asserts the seeded behaviour' } ) );
    $doc->sub_append( 'Blast Radius', 'Required Test Files', AAPP::Doc::Targets::target_render( { path => $file, why => 'Seeded test file.' } ) );
    return 1;
}

# Usage     : seed_issue_rows($day, $c0, \%plan_file, @issues)
# Purpose   : The issue ledgers' rows through AAPP::Ledger::Issues: #1 archived, resolved by C0, then the
#             given issues active, each Status cell written by the issue-state registry. The writes'
#             leases are released, as a library call's are.
# Returns   : 1; dies on a status the registry does not know or a refused write.
sub seed_issue_rows
{
    my ( $day, $c0, $file, @issues ) = @_;
    my ( $active, $archive ) = ( '.plans/ISSUES.md', '.plans/done/000-issues-archive.md' );
    my $open = AAPP::Config::issue_status_render('incubated') // die "seed: the issue-state registry has no 'incubated'\n";
    my @writes = (
        sub { AAPP::Ledger::Issues::add( $active, AAPP::Ledger::Issues::active_render( { id => 1, sev => 'High', type => 'CORE', date => $day, location => '', symptom => 'Seeded issue #1.', status => $open } ) ) },
        sub { AAPP::Ledger::Issues::archive( $active, $archive, '1', { date => $day, commit => $c0, summary => $AAPP::Ledger::Issues::DIRECT_FIX } ) },
    );
    foreach my $i (@issues) {
        my $status = AAPP::Config::issue_status_render( $i->{status} ) // die "seed: the issue-state registry has no '$i->{status}'\n";
        my $fix    = $i->{plan} ? "[P-$i->{plan}](current/$file->{ $i->{plan} })" : '';
        push @writes, sub {
            AAPP::Ledger::Issues::add( $active,
                AAPP::Ledger::Issues::active_render( { id => $i->{n}, sev => $i->{sev}, type => $i->{type}, date => $day, location => "`$i->{at}`", symptom => "Seeded issue #$i->{n}.", link => $fix, status => $status, branch => $i->{branch} } ) );
        };
    }
    foreach my $write (@writes) {
        my ( $rc, $why ) = $write->();
        die "seed: $why\n" if $rc != AAPP::Constants::RETURN_OK;
    }
    AAPP::Lease::lease_release( AAPP::Lease::lease_files() );
    return 1;
}

# Usage     : my $text = roadmap_text($roadmap, $day, @issues)
# Purpose   : The kit's work queue with the given issues where they are listed (#3 under Plan
#             Blockers, #2 queued at Normal).
# Returns   : The text; dies when a heading is missing.
sub roadmap_text
{
    my ( $roadmap, $day, @issues ) = @_;
    foreach my $i ( grep { $_->{queue} } @issues ) {
        if ( $i->{queue} =~ /^blocks ([0-9]+)$/ ) {
            my $line = AAPP::Ledger::IssueQueue::blocker_render( { id => $i->{n}, text => "Seeded issue #$i->{n}.", plan => "P-$1" } );
            $roadmap =~ s/^(## 🧱 Plan Blockers\n)/$1$line\n/m or die "seed: no Plan Blockers heading\n";
        } else {
            my $line = AAPP::Ledger::IssueQueue::queued_render( { id => $i->{n}, text => "Seeded issue #$i->{n}.", date => $day } );
            $roadmap =~ s/^(### Normal\n)/$1$line\n/m or die "seed: no Normal heading\n";
        }
    }
    return $roadmap;
}

# Usage     : seed_companions($tests, $root)
# Purpose   : The companion repositories: comp-non-aapp (a plain repository with one commit) and
#             comp-aapp (the same, with the kit initialized).
# Returns   : 1; dies when a step fails.
sub seed_companions
{
    my ( $t, $root ) = @_;
    foreach my $name (qw(comp-non-aapp comp-aapp)) {
        my $dir = "$root/$name";
        File::Path::make_path($dir);
        $t->in_dir(
            $dir,
            sub {
                $t->git_or_die( "seed: $name", AAPP::Git::init_repo( '.', { branch => $DEV_BRANCH } ) );
                AAPP::Tests::write_text( 'README.md', "# $name\n" );
                $t->git_or_die( "seed: stage $name", AAPP::Git::Index::stage( ['README.md'] ) );
                $t->git_or_die( "seed: commit $name", AAPP::Git::Index::commit( "C0: $name", { id => 0 } ) );
                $t->ok_cmd( 'aapp', 'init' ) if $name eq 'comp-aapp';
            }
        );
    }
    return 1;
}

# Usage     : seed_edges($tests, $root)
# Purpose   : edges/non_repo (a folder in no repository) and edges/empty_ledgers (a repository with one
#             commit and no kit ledgers).
# Returns   : 1; dies when a step fails.
sub seed_edges
{
    my ( $t, $root ) = @_;
    File::Path::make_path( map {"$root/edges/$_"} @EDGES );
    $t->in_dir(
        "$root/edges/empty_ledgers",
        sub {
            $t->git_or_die( 'seed: edge', AAPP::Git::init_repo('.') );
            AAPP::Tests::write_text( 'main.py', "print('edge')\n" );
            $t->git_or_die( 'seed: stage edge', AAPP::Git::Index::stage( ['main.py'] ) );
            $t->git_or_die( 'seed: commit edge', AAPP::Git::Index::commit( 'C0: edge', { id => 0 } ) );
        }
    );
    return 1;
}

1;
