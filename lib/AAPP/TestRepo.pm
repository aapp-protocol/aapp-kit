package AAPP::TestRepo;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use POSIX      ();

use AAPP::Config ();
use AAPP::Tests  ();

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

# The 38 seeded plans (schema §2.3): number, pool, status, Target Files, and what else the header holds:
# kind (group | amendments), group, members (a group's, amendments member last), issue (Target Issue),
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
    [ 9,   'G', 'frozen',   [], { kind => 'group', members => [ 11, 12, 13, 10 ] } ],
    [ 10,  'G', 'frozen',   [], { kind => 'amendments', group => 9 } ],
    [ 11,  'G', 'frozen',   ['src/g01.py'], { group => 9 } ],
    [ 12,  'G', 'frozen',   ['src/g02.py'], { group => 9 } ],
    [ 13,  'G', 'frozen',   ['src/g05.py'], { group => 9 } ],
    [ 14,  'G', 'frozen',   [], { kind => 'group', members => [ 18, 15 ] } ],
    [ 15,  'G', 'frozen',   [], { kind => 'amendments', group => 14 } ],
    [ 16,  'G', 'refining', [], { kind => 'group', members => [ 17, 19 ], no_arch => 1 } ],
    [ 17,  'G', 'frozen',   ['src/g06.py'], { group => 16 } ],
    [ 18,  'G', 'frozen',   ['src/g07.py'], { group => 14 } ],
    [ 19,  'G', 'refining', [], { kind => 'amendments', group => 16 } ],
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
    [ 56,  'K', 'frozen',   [], { kind => 'group', members => [ 57, 59, 58 ], docs => 1 } ],
    [ 57,  'K', 'frozen',   ['src/k07.py'], { group => 56 } ],
    [ 58,  'K', 'frozen',   ['src/k08.py'], { kind => 'amendments', group => 56 } ],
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
#             the shared docs, the matrix in sync, the log on, #1 archived) with the source files,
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
    $t->ok_cmd( 'git', 'init', '-q', '.' );
    $t->ok_cmd( 'git', 'symbolic-ref', 'HEAD', "refs/heads/$DEV_BRANCH" );
    seed_pools( $t, $pick );
    AAPP::Tests::write_text( 'README.md', "# Prepared repository\n" );
    $t->ok_cmd( 'git', 'add', '-A' );
    $t->ok_cmd( 'git', 'commit', '-qm', 'C0: prepared repository' );
    $t->ok_cmd( 'git', 'branch', $_ ) for @BRANCHES;
    $t->ok_cmd( 'aapp', 'init' );
    $t->ok_cmd( 'git', 'add', '-A' );
    $t->ok_cmd( 'git', 'commit', '-qm', 'track init files', '--no-verify' );
    $t->ok_cmd( 'git', 'config', $_->[0], $_->[1] ) for @CONFIG;
    $t->ok_cmd( 'git', 'init', '-q', '--bare', "$root/origin.git" );
    $t->ok_cmd( 'git', 'remote', 'add', 'origin', "$root/origin.git" );
    $t->ok_cmd( 'git', 'push', '-q', 'origin', $DEV_BRANCH );
    $t->ok_cmd( 'git', 'push', '-q', 'origin', "$DEV_BRANCH~1:refs/heads/$REMOTE_ONLY" );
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
#             derives the matrix and commits the plans worktree through its hooks.
# Returns   : 1; dies when a step fails.
sub seed_plans_and_issues
{
    my ( $t, $root, $pick ) = @_;
    my $day    = POSIX::strftime( '%Y-%m-%d', localtime );
    my $kit    = "$t->{kit}/templates";
    my @plans  = grep { $pick->{ $_->[1] } } @PLANS;
    my @issues = grep { $pick->{ $_->{pool} } } @ISSUES;
    my %file   = map { ( $_->[0] => plan_file( $_->[0], $_->[1] ) ) } @plans;
    foreach my $plan (@plans) {
        AAPP::Tests::write_text( ".plans/current/$file{ $plan->[0] }", plan_text( $kit, $day, @{$plan} ) );
    }
    my $c0 = $t->ok_cmd( 'git', 'rev-parse', '--short', "$DEV_BRANCH~1" )->{out} =~ s/\s+\z//r;
    AAPP::Tests::write_text( '.plans/ISSUES.md', issues_text( AAPP::Tests::read_text('.plans/ISSUES.md'), $day, \%file, @issues ) );
    AAPP::Tests::write_text( '.plans/done/000-issues-archive.md', archive_text( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), $day, $c0 ) );
    AAPP::Tests::write_text( '.plans/issues_road_map.md', roadmap_text( AAPP::Tests::read_text('.plans/issues_road_map.md'), $day, @issues ) );
    AAPP::Tests::write_text( '.plans/state_matrix.md', empty_roadmap( AAPP::Tests::read_text('.plans/state_matrix.md') ) );
    $t->ok_cmd( 'aapp', 'matrix' );
    $t->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $t->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'seed: plans and issues of the prepared repository' );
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

# Usage     : my $text = plan_text($templates, $day, $n, $pool, $status, \@targets, \%extra)
# Purpose   : A seeded plan written from the kit's own template for its kind (plan, group or
#             amendments member): its id, title, status, header fields, Target Files and no open question.
# Returns   : The file's text; dies on an unknown status.
sub plan_text
{
    my ( $templates, $day, $n, $pool, $status, $targets, $extra ) = @_;
    $extra //= {};
    my $kind     = $extra->{kind} // 'plan';
    my $template = { plan => 'plan-template.md', group => 'group-template.md', amendments => 'amendments-template.md' }->{$kind};
    my $slug     = $STATUS{$status} // die "seed: P-$n has the unknown status '$status'\n";
    my $glyph    = AAPP::Config::plan_status_render($slug) // die "seed: the plan-state registry has no '$slug'\n";
    my $title    = "Seed $pool $n";
    my $text     = AAPP::Tests::read_text("$templates/$template");
    $text =~ s/P-XX/P-$n/g;
    $text =~ s/\[(?:Feature or Refactor Name|Group Name)\]/$title/g;
    $text =~ s/\[YYYY-MM-DD\]/$day/g;
    $text =~ s/^\* \*\*Status:\*\* .*$/* **Status:** $glyph/m;
    $text =~ s/^\* \*\*Target Issue \/ Milestone:\*\* .*$/'* **Target Issue \/ Milestone:** ' . ( $extra->{issue} ? "#$extra->{issue}" : 'none' )/me;
    $text = header_field( $text, 'Group',   "P-$extra->{group}", 'Base' ) if $extra->{group};
    $text = header_field( $text, 'Members', join( ', ', map {"P-$_"} @{ $extra->{members} } ), 'Status' ) if $extra->{members};
    $text = header_field( $text, 'Also Closes', join( ', ', map {"#$_"} @{ $extra->{closes} } ), 'Target Issue / Milestone' ) if $extra->{closes};
    $text = header_field( $text, 'Blocked On', '#' . $extra->{blocked_on} . ' (was ' . AAPP::Config::plan_status_render( $STATUS{frozen} ) . ')', 'Status' ) if $extra->{blocked_on};
    $text = header_field( $text, 'Emergency Hotfixes', join( ', ', map {"#$_"} @{ $extra->{hotfixes} } ), 'Status' ) if $extra->{hotfixes};
    $text = target_files( $text, $targets, $kind );
    $text =~ s/^- \[ \] `src\/(?:core\/critical_module\.ext|auth\/)`.*\n//mg;
    $text =~ s/^\* \[ \] \*\*Question 1:\*\*.*$/*(None — design is fully specified)*/m;
    $text = drop_section( $text, 'Architecture & Codemap' ) if $extra->{no_arch};
    $text = group_docs( $text, $title ) if $extra->{docs};
    $text = tdd_sections( $text, $extra->{tdd} ) if $extra->{tdd};
    return $text;
}

# Usage     : my $text = header_field($text, 'Group', 'P-9', 'Base')
# Purpose   : Sets a header field of a plan text ('* **<field>:** <value>'): replaces the line when the
#             header has it, else writes it after the field named by $after (as the kit's verbs do).
# Returns   : The text; dies when neither line is in the header.
sub header_field
{
    my ( $text, $field, $value, $after ) = @_;
    my $line = "* **$field:** $value";
    return $text if $text =~ s/^\* \*\*\Q$field\E:\*\* .*$/$line/m;
    $text =~ s/^(\* \*\*\Q$after\E:\*\* .*)$/$1\n$line/m or die "seed: no '$after' line to write '$field' after\n";
    return $text;
}

# Usage     : my $text = target_files($text, \@targets, $kind)
# Purpose   : Replaces the template's example Target Files by the plan's; a group keeps its own two.
# Returns   : The text.
sub target_files
{
    my ( $text, $targets, $kind ) = @_;
    return $text if $kind eq 'group';
    my $lines = join( '', map {"- [ ] `$_` -> Seeded target.\n"} @{$targets} );
    $text =~ s/^- \[ \] (?:`NEW FILE` -> )?`src\/path\/to\/[^`]*`.*\n//mg;
    $text =~ s/^(### 📂 Target Files.*\n(?:>.*\n|<!--.*-->\n)*)/$1$lines/m;
    return $text;
}

# Usage     : my $text = drop_section($text, 'Architecture & Codemap')
# Purpose   : Removes a '## <heading>' section up to the next '## ' heading.
# Returns   : The text.
sub drop_section
{
    my ( $text, $heading ) = @_;
    $text =~ s/^## \Q$heading\E\n.*?(?=^## )//ms;
    return $text;
}

# Usage     : my $text = group_docs($text, 'Seed K 56')
# Purpose   : Writes a new section under each file of a group's Architecture & Codemap section
#             ('## <title> Architecture', '## <title> Codemap'), with the base line 'aapp refine' stamps
#             on a section the file does not have yet.
# Returns   : The text; dies when the template has no 'No changes.' under a file.
sub group_docs
{
    my ( $text, $title ) = @_;
    my %part = ( 'ARCHITECTURE.md' => 'Architecture', '.agents/CODEMAP.md' => 'Codemap' );
    foreach my $file ( sort keys %part ) {
        my $fence = "<!-- aapp-base: new -->\n````markdown\n## $title $part{$file}\nSeeded section of $title.\n````";
        $text =~ s/^(### \Q$file\E\n)No changes\.$/$1$fence/m or die "seed: no '$file' section to write\n";
    }
    return $text;
}

# Usage     : my $text = tdd_sections($text, 't/mock_d03.t')
# Purpose   : Adds the TDD sections 'aapp tdd' writes, holding one required test of that file.
# Returns   : The text.
sub tdd_sections
{
    my ( $text, $file ) = @_;
    my $tests = "### 🧪 Required Tests (Failure & Boundary Assertions)\n"
        . "> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`\n\n"
        . "- [ ] `${file}::test_seeded` -> asserts the seeded behaviour\n\n";
    my $files = "### 🧪 Required Test Files\n> Test files that must prove this plan's failure cases. Frozen with the blast radius.\n\n- [ ] `$file` -> Seeded test file.\n\n";
    $text =~ s/^(## 💥 4\.)/$tests---\n\n$1/m;
    $text =~ s/^(### 🛑 Out of Bounds)/$files$1/m;
    return $text;
}

# Usage     : my $text = issues_text($ledger, $day, \%plan_file, @issues)
# Purpose   : The kit's ISSUES.md with its example rows replaced by the given seeded issues, each Status
#             cell written by the issue-state registry.
# Returns   : The text; dies on a status the registry does not know.
sub issues_text
{
    my ( $ledger, $day, $file, @issues ) = @_;
    my @rows;
    foreach my $i (@issues) {
        my $fix    = $i->{plan} ? "[P-$i->{plan}](current/$file->{ $i->{plan} })" : '';
        my $status = AAPP::Config::issue_status_render( $i->{status} ) // die "seed: the issue-state registry has no '$i->{status}'\n";
        push @rows, "| #$i->{n} | `$i->{sev}` | `$i->{type}` | $day | `$i->{at}` | Seeded issue #$i->{n}. | $fix | $status | " . ( $i->{branch} // '' ) . ' |';
    }
    return replace_rows( $ledger, @rows );
}

# Usage     : my $text = archive_text($archive, $day, $sha)
# Purpose   : The kit's issue archive with its example row replaced by #1, resolved by C0.
# Returns   : The text.
sub archive_text
{
    my ( $archive, $day, $sha ) = @_;
    return replace_rows( $archive, "| #1 | `High` | `CORE` | $day | $day | `$sha` | Direct fix (no plan) |" );
}

# Usage     : my $text = replace_rows($ledger, @rows)
# Purpose   : Replaces a ledger table's rows (the lines after its '| :---' line that start '| #<n>') by @rows.
# Returns   : The text; dies when the ledger has no table.
sub replace_rows
{
    my ( $ledger, @rows ) = @_;
    my $body = join( '', map {"$_\n"} @rows );
    $ledger =~ s/^\| #[0-9]+ \|.*\n//mg;
    $ledger =~ s/^(\| :---.*\n)/$1$body/m or die "seed: the ledger has no table\n";
    return $ledger;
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
            my $plan = $1;
            $roadmap =~ s/^(## 🧱 Plan Blockers\n)/$1- [ ] #$i->{n} -> Seeded issue #$i->{n}. (blocks P-$plan)\n/m or die "seed: no Plan Blockers heading\n";
        } else {
            $roadmap =~ s/^(### Normal\n)/$1- [ ] #$i->{n} -> Seeded issue #$i->{n}. (queued $day)\n/m or die "seed: no Normal heading\n";
        }
    }
    return $roadmap;
}

# Usage     : my $text = empty_roadmap($matrix)
# Purpose   : The kit's state matrix without the template's example Roadmap entries (the schema sets
#             no Roadmap; aapp matrix keeps that section as the person wrote it).
# Returns   : The text; dies when the matrix has no Roadmap heading.
sub empty_roadmap
{
    my ($matrix) = @_;
    my ( $start, $length, $heading, $body );
    $matrix =~ /^(## 🚦 Recommended Implementation Roadmap\n)(.*?)(?=^---|^## )/ms
        or die "seed: the state matrix has no Roadmap heading\n";
    ( $start, $length, $heading, $body ) = ( $-[0], $+[0] - $-[0], $1, $2 );
    $body =~ s/^[0-9]+\. .*\n//mg;
    substr( $matrix, $start, $length ) = $heading . $body;
    return $matrix;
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
                $t->ok_cmd( 'git', 'init', '-q', '.' );
                $t->ok_cmd( 'git', 'symbolic-ref', 'HEAD', "refs/heads/$DEV_BRANCH" );
                AAPP::Tests::write_text( 'README.md', "# $name\n" );
                $t->ok_cmd( 'git', 'add', 'README.md' );
                $t->ok_cmd( 'git', 'commit', '-qm', "C0: $name" );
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
            $t->ok_cmd( 'git', 'init', '-q', '.' );
            AAPP::Tests::write_text( 'main.py', "print('edge')\n" );
            $t->ok_cmd( 'git', 'add', 'main.py' );
            $t->ok_cmd( 'git', 'commit', '-qm', 'C0: edge' );
        }
    );
    return 1;
}

1;
