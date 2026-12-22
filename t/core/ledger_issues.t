package AAPP::T::Core::LedgerIssues;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Path ();
use POSIX ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK);
use AAPP::Issue ();
use AAPP::Ledger ();
use AAPP::Ledger::Issues ();
use AAPP::State ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/ledger_issues.md. Run alone:
# prove -l t/core/ledger_issues.t
# The fixtures copy rows of the kit's own ledgers (ISSUES.md, the issues archive, a release's issues
# archive, the seed archive without Branch), oldest first; literal expectations on purpose.

our $ACTIVE = <<'END';
# 🐛 Issues: Active Technical Backlog

> **Active Backlog Only:** Every row below is an unresolved defect or gap.

| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status | Branch |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #176 | `Medium` | `CLI` | 2026-10-19 | `lib/cmd_note.sh` | aapp note pull reports success: its failure is hidden by \|\| true. |  | 🟡 `Incubated` |  |
| #301 | `Medium` | `CORE` | 2026-12-12 | `lib/AAPP/Runner/Amend.pm` | 'aapp amend request <pid> heading' records a heading that names no section of the group plan |  | 🟡 `Incubated` |  |
| #303 | `Medium` | `CORE` | 2026-12-13 | `lib/AAPP/CommitEngine.pm` | A failed plans commit rolls the file back but leaves it staged in .plans | [P-9](current/P9-x.md) | 🔵 `Planned` | `feature/cli-grammar-standardization` |
| #310 | `Medium` | `CORE` | 2026-12-15 | `lib/AAPP/Runner/Plan/Done.pm` | done archives a plan with no §3 task ticked |  | Closed |  |
| #312 | `Low` | `CORE` | 2026-12-19 | `lib/AAPP/Plan.pm` | ig_decide reports "has no plan worktree" whenever a plan has no worktree |  | 🟡 `Incubated` |  |
END

our $ARCHIVE = <<'END';
# 🏛️ Master Issue Archive Ledger

| # | Sev | Type | Date Opened | Date Resolved | Target Commit / Release | Plan / Resolution Summary | Branch |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #302 | `Medium` | `CORE` | 2026-12-13 | 2026-12-13 | `06743aa9` | aapp amend request: a committed request no longer holds its file against its own requester's next request | `feature/cli-grammar-standardization` |
| #292 | `High` | `CORE` | 2026-11-25 | 2026-12-18 | `080c1150` | [P-228](P228-fence-items-in-the-document.md) - Fence Items In The Document |  |
| #313 | `Medium` | `CORE` | 2026-12-20 | 2026-12-20 | `7b798d74` | the write guard reads its payload as bytes and decodes UTF-8 itself |  |
END

our $SEED_ARCHIVE = <<'END';
# 🏛️ Master Issue Archive Ledger

| # | Sev | Type | Date Opened | Date Resolved | Target Commit / Release | Plan / Resolution Summary |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #196 | `Medium` | `CORE` | 2026-10-27 | 2026-12-20 |  | Duplicate of #310 |
END

our $RELEASE_ARCHIVE = <<'END';
# 🏛️ Master Issue Archive Ledger

| # | Sev | Type | Date Opened | Date Resolved | Target Commit / Release | Plan / Resolution Summary | Branch |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #36 | `High` | `HOOK` | 2026-09-09 | 2026-09-09 | `9a4f92c` (`v1.0.1`) | Added `sh\|bash\|zsh` and extensionless binaries to `CORE_CODE_REGEX` in `templates/aapp-pre-commit`. |  |
| #140 | `High` | `CORE` | 2026-10-12 | 2026-10-12 | `1ec09ee` | the issue and provider suites set aapp.offlineEnabled false; unblocks P-75 | `feature/issue-tracker` |
| #142 | `Medium` | `CORE` | 2026-10-13 | 2026-10-13 | `8024e43` | an issue closed on the tracker is closed here at once |
END

our $QUEUE = <<'END';
# 🗺️ Issue Work Queue

## 🧱 Plan Blockers

## 📋 Queued
### 🔺 Urgent
### Normal
- [ ] #303 -> A failed plans commit rolls the file back (queued 2026-12-20)
### Low
END

# The ledgers' paths inside a test project.
my $ISSUES   = '.plans/ISSUES.md';
my $ARCHIVED = '.plans/done/000-issues-archive.md';
my $OVERFLOW = '.plans/done/000-issues-archive-overflow.md';
my $RELEASE  = '.plans/release/v0.9.0/000-issues-archive.md';
my $ROADMAP  = '.plans/issues_road_map.md';

# Usage     : project_issues($self)
# Purpose   : An initialised project (hooks off) whose .plans holds the ledger fixtures, committed.
# Returns   : 1.
sub project_issues
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    $self->hookless('.plans');
    reset_ledgers();
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'test: issue ledgers' );
    return 1;
}

# Usage     : reset_ledgers([$active, $archive])
# Purpose   : Writes the fixtures over the project's ledgers (the active and archive text given, else
#             $ACTIVE and $ARCHIVE) and takes the overflow away.
# Returns   : 1.
sub reset_ledgers
{
    my ( $active, $archive ) = @_;
    File::Path::make_path( File::Basename::dirname($RELEASE) );
    AAPP::Tests::write_text( $ISSUES,   $active  // $ACTIVE );
    AAPP::Tests::write_text( $ARCHIVED, $archive // $ARCHIVE );
    AAPP::Tests::write_text( $RELEASE,  $RELEASE_ARCHIVE );
    AAPP::Tests::write_text( $ROADMAP,  $QUEUE );
    unlink($OVERFLOW);
    return 1;
}

# Usage     : my $file = scratch_ledger($self, $name, $text)
# Purpose   : A ledger fixture in the test's scratch folder, for reads.
# Returns   : Its path.
sub scratch_ledger
{
    my ( $self, $name, $text ) = @_;
    my $file = "$self->{scratch}/$name.md";
    AAPP::Tests::write_text( $file, $text );
    return $file;
}

# Usage     : my $why = died(sub { ... })
# Purpose   : What a call died with.
# Returns   : The message, or '' when it did not die.
sub died
{
    my ($code) = @_;
    return eval { $code->(); 1 } ? '' : $@;
}

# Usage     : my $line = line_of(\%cells, @columns)
# Purpose   : The row text AAPP::Ledger writes for cells, in the order of the columns given.
# Returns   : The line.
sub line_of
{
    my ( $cells, @columns ) = @_;
    return '| ' . join( ' | ', map { AAPP::Ledger::cell_render( $cells->{$_} // '' ) } @columns ) . ' |';
}

# Usage     : my $text = fields($hash)
# Purpose   : A hash as one comparable line, its keys sorted.
# Returns   : The text.
sub fields
{
    my ($hash) = @_;
    return join( ' ; ', map {"$_=$hash->{$_}"} sort keys %{$hash} );
}

# Usage     : my $text = sorted($file)
# Purpose   : A file's lines sorted (file order excepted), or '' when it does not exist.
# Returns   : The text.
sub sorted
{
    my ($file) = @_;
    return -e $file ? join( "\n", sort split( /\n/, AAPP::Tests::read_text($file) ) ) : '';
}

# Usage     : my $text = without_branch($ledger)
# Purpose   : A ledger fixture with its table's last column (Branch) taken off.
# Returns   : The text.
sub without_branch
{
    my ($text) = @_;
    return $text =~ s/^(\|.*\|)[^|\n]*\|[ \t]*$/$1/mgr;
}

sub test_rows
{
    my ($self) = @_;
    my $file = scratch_ledger( $self, 'issues', $ACTIVE );
    my @rows = AAPP::Ledger::rows( $file, undef );
    my $i176 = AAPP::Ledger::Issues::active_parse( $rows[0] );
    $self->eq_or_die( fields($i176), 'branch= ; date=2026-10-19 ; id=176 ; link= ; location=`lib/cmd_note.sh` ; sev=Medium ; status=🟡 `Incubated` ; symptom=aapp note pull reports success: its failure is hidden by || true. ; type=CLI', 'an active row parsed, its escaped pipes back to |' );
    my @act = @AAPP::Ledger::Issues::ACTIVE_COLUMNS;
    $self->eq_or_die( line_of( AAPP::Ledger::Issues::active_render($i176), @act ), line_of( $rows[0], @act ), 'render gives back its cells, as the base writes them' );
    my $i303 = AAPP::Ledger::Issues::active_parse( $rows[2] );
    $self->eq_or_die( "$i303->{link}|$i303->{status}|$i303->{branch}", '[P-9](current/P9-x.md)|🔵 `Planned`|feature/cli-grammar-standardization', 'link and status as written, the branch without backticks' );
    $self->eq_or_die( line_of( AAPP::Ledger::Issues::active_render($i303), @act ), line_of( $rows[2], @act ), 'a row naming a branch renders back' );
    my ($a302) = AAPP::Ledger::rows( scratch_ledger( $self, 'archive', $ARCHIVE ), undef );
    my $p302 = AAPP::Ledger::Issues::archive_parse($a302);
    $self->eq_or_die( fields($p302), "branch=feature/cli-grammar-standardization ; commit=06743aa9 ; id=302 ; opened=2026-12-13 ; resolved=2026-12-13 ; sev=Medium ; summary=aapp amend request: a committed request no longer holds its file against its own requester's next request ; type=CORE", 'an archive row parsed' );
    my @arc = ( @AAPP::Ledger::Issues::ARCHIVE_COLUMNS, 'Branch' );
    $self->eq_or_die( line_of( AAPP::Ledger::Issues::archive_render($p302), @arc ), line_of( $a302, @arc ), 'render gives back its cells' );
    my ($a196) = AAPP::Ledger::rows( scratch_ledger( $self, 'seed', $SEED_ARCHIVE ), undef );
    my $p196 = AAPP::Ledger::Issues::parse($a196);
    $self->eq_or_die( "$p196->{commit}|$p196->{branch}|$p196->{summary}", '||Duplicate of #310', 'a table without Branch: parse picks the archive kind, no commit, no branch' );
    $self->eq_or_die( AAPP::Ledger::Issues::parse( $rows[4] )->{status}, '🟡 `Incubated`', 'parse picks the active kind by its Status cell' );
    my %short = %{ $rows[0] };
    delete $short{Location};
    $self->match_or_die( died( sub { AAPP::Ledger::Issues::active_parse( \%short ) } ), qr/^AAPP: the table has no column 'Location'/, 'a row missing a column of its kind: refused' );
    $self->eq_or_die( join( "\n", AAPP::Ledger::Issues::active_table() ), "| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status | Branch |\n| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |", 'the lines of a new active table' );
    $self->eq_or_die( join( "\n", AAPP::Ledger::Issues::archive_table() ), "| # | Sev | Type | Date Opened | Date Resolved | Target Commit / Release | Plan / Resolution Summary |\n| :--- | :--- | :--- | :--- | :--- | :--- | :--- |", 'the lines of a new archive table, no Branch' );
    return 1;
}

sub test_lookups
{
    my ($self) = @_;
    my $file    = scratch_ledger( $self, 'issues',  $ACTIVE );
    my $release = scratch_ledger( $self, 'release', $RELEASE_ARCHIVE );
    $self->eq_or_die( join( ' ', map { $_->{id} } AAPP::Ledger::Issues::issues($file) ), '176 301 303 310 312', 'issues in file order' );
    $self->eq_or_die( join( ' ', map { AAPP::Ledger::Issues::find( $file, $_ )->{id} } '312', '#312', '`#312`' ), '312 312 312', 'find by each written form' );
    $self->eq_or_die( AAPP::Ledger::Issues::find( $file, '#999' ) // 'undef', 'undef', 'find: no row' );
    $self->eq_or_die( join( ' ', AAPP::Ledger::Issues::ids($file) ), '176 301 303 310 312', 'ids of the active ledger' );
    $self->eq_or_die( join( ' ', AAPP::Ledger::Issues::ids($release) ), '36 140 142', 'ids of a release archive (a row missing its Branch cell)' );
    $self->eq_or_die( join( ' ', map { $_->{id} } AAPP::Ledger::Issues::resolved($file) ), '310', 'resolved: the status names no active status' );
    $self->eq_or_die( AAPP::Ledger::Issues::branch_of( $file, '303' ), 'feature/cli-grammar-standardization', 'branch_of' );
    $self->eq_or_die( AAPP::Ledger::Issues::branch_of( $file, '312' ) // 'undef', 'undef', 'branch_of: none named' );
    $self->eq_or_die( AAPP::Ledger::Issues::branch_of( $file, '999' ) // 'undef', 'undef', 'branch_of: no row' );
    $self->eq_or_die( join( ' ', map {"@{$_}"} AAPP::Ledger::Issues::branch_map($release) ), '#140 feature/issue-tracker', 'branch_map' );
    $self->match_or_die( died( sub { AAPP::Ledger::Issues::find( $file, 'not an id' ) } ), qr/^AAPP: Not an issue ID/, 'a malformed id: refused' );
    return 1;
}

sub test_writes
{
    my ($self) = @_;
    project_issues($self);
    reset_ledgers( $ACTIVE, $SEED_ARCHIVE );
    my $new = { id => '314', sev => 'Low', type => 'CORE', date => '2026-12-21', location => '`lib/x.pm`', symptom => 'a | b', link => '', status => '🟡 `Incubated`', branch => '' };
    $self->eq_or_die( $self->lib_call( 'ledger_issues', 'add', $ISSUES, AAPP::Ledger::Issues::active_render($new) )->{ret}[0], RETURN_OK, 'add' );
    $self->eq_or_die( ( split( /\n/, AAPP::Tests::read_text($ISSUES) ) )[-1], '| #314 | `Low` | `CORE` | 2026-12-21 | `lib/x.pm` | a \| b |  | 🟡 `Incubated` |  |', 'add: at the end, the pipe escaped' );
    my $a1 = { id => '200', sev => 'Low', type => 'CLI', opened => '2026-12-01', resolved => '2026-12-02', commit => 'abc1234', summary => 'fixed', branch => '' };
    $self->lib_call( 'ledger_issues', 'add', $ARCHIVED, AAPP::Ledger::Issues::archive_render($a1) );
    $self->eq_or_die( AAPP::Tests::read_text($ARCHIVED), $SEED_ARCHIVE . "| #200 | `Low` | `CLI` | 2026-12-01 | 2026-12-02 | `abc1234` | fixed |\n", 'an empty branch adds no column' );
    $self->lib_call( 'ledger_issues', 'add', $ARCHIVED, AAPP::Ledger::Issues::archive_render( { %{$a1}, id => '201', branch => 'release/1' } ) );
    my $text = AAPP::Tests::read_text($ARCHIVED);
    $self->true_or_die( index( $text, "| Plan / Resolution Summary | Branch |\n| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |\n| #196 | `Medium` | `CORE` | 2026-10-27 | 2026-12-20 |  | Duplicate of #310 |  |\n" ) >= 0, 'a branch adds the column, last', $text );
    $self->true_or_die( $text =~ /\| #201 \|.*\| fixed \| `release\/1` \|\n\z/, 'and the row names it', $text );
    $self->lib_call( 'ledger_issues', 'set_cell', $ISSUES, '312', 'Status', '🔵 `Planned`' );
    $self->eq_or_die( AAPP::Ledger::Issues::find( $ISSUES, '312' )->{status}, '🔵 `Planned`', 'set_cell of Status' );
    reset_ledgers( $ACTIVE, $SEED_ARCHIVE );
    $self->eq_or_die( join( ' ', @{ $self->lib_call( 'ledger_issues', 'set_cell', $ARCHIVED, '196', 'Branch', '' )->{ret} } ), "@{[RETURN_OK]} ", 'set_cell of an empty Branch on a table without it' );
    $self->eq_or_die( AAPP::Tests::read_text($ARCHIVED), $SEED_ARCHIVE, 'writes nothing' );
    $self->lib_call( 'ledger_issues', 'set_cell', $ARCHIVED, '196', 'Branch', '`release/2`' );
    $self->eq_or_die( AAPP::Ledger::Issues::branch_of( $ARCHIVED, '196' ), 'release/2', 'set_cell of a Branch: the column added, the cell written' );
    my $i301 = { %{ AAPP::Ledger::Issues::find( $ISSUES, '301' ) }, status => 'Closed', link => 'done' };
    $self->lib_call( 'ledger_issues', 'replace', $ISSUES, '#301', AAPP::Ledger::Issues::active_render($i301) );
    $self->eq_or_die( fields( AAPP::Ledger::Issues::find( $ISSUES, '301' ) ), fields($i301), 'replace' );
    $self->lib_call( 'ledger_issues', 'drop', $ISSUES, '176' );
    $self->eq_or_die( join( ' ', AAPP::Ledger::Issues::ids($ISSUES) ), '301 303 310 312', 'drop' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger_issues', 'set_cell', $ISSUES, '312', 'Symptom / Problem', 'x' ) } ), qr/AAPP: only the cells .* change \(not 'Symptom \/ Problem'\)/, 'an observation cell: refused' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger_issues', 'set_cell', $ISSUES, '999', 'Status', 'x' ) } ), qr/AAPP: no row of #999/, 'set_cell of an id with no row: refused' );
    $self->match_or_die( died( sub { $self->lib_call( 'ledger_issues', 'drop', $ISSUES, '176' ) } ), qr/AAPP: no row of #176/, 'drop of an id with no row: refused' );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('ledgers') ), 0, 'every lease released' );
    return 1;
}

sub test_archive_and_overflow
{
    my ($self) = @_;
    project_issues($self);
    reset_ledgers( $ACTIVE, $SEED_ARCHIVE );
    $self->eq_or_die( $self->lib_call( 'ledger_issues', 'archive', $ISSUES, $ARCHIVED, '303', { date => '2026-12-21', commit => 'abc1234' } )->{ret}[0], RETURN_OK, 'archive' );
    my $text = AAPP::Tests::read_text($ARCHIVED);
    $self->eq_or_die( ( split( /\n/, $text ) )[-1], '| #303 | `Medium` | `CORE` | 2026-12-13 | 2026-12-21 | `abc1234` | Direct fix (no plan) | `feature/cli-grammar-standardization` |', 'at the end of the archive, with its branch and the default summary of a fix' );
    $self->true_or_die( index( $text, "| Duplicate of #310 |  |\n" ) >= 0, 'the Branch column added', $text );
    $self->eq_or_die( AAPP::Ledger::Issues::find( $ISSUES, '303' ) // 'gone', 'gone', 'taken out of the active table' );
    $self->eq_or_die( AAPP::Tests::read_text($ROADMAP), $QUEUE, 'the work queue untouched' );
    $self->lib_call( 'ledger_issues', 'archive', $ISSUES, $ARCHIVED, '312', { date => '2026-12-21', commit => '' } );
    $self->eq_or_die( ( split( /\n/, AAPP::Tests::read_text($ARCHIVED) ) )[-1], '| #312 | `Low` | `CORE` | 2026-12-19 | 2026-12-21 |  | Closed (no commit) |  |', 'without a commit' );
    $self->lib_call( 'ledger_issues', 'archive', $ISSUES, $ARCHIVED, '301', { date => '2026-12-21', commit => 'def5678', summary => 'a | b' } );
    $self->eq_or_die( AAPP::Ledger::Issues::find( $ARCHIVED, '301' )->{summary}, 'a | b', 'a summary given, its pipe escaped and read back' );
    my $head = join( "\n", ( split( /\n/, AAPP::Tests::read_text($ARCHIVED) ) )[ 0 .. 3 ] ) . "\n";
    $self->lib_call( { config => { 'aapp.issueArchiveMax' => 3 } }, 'ledger_issues', 'archive', $ISSUES, $ARCHIVED, '176', { date => '2026-12-21', commit => '' } );
    $self->eq_or_die( join( ' ', AAPP::Ledger::Issues::ids($ARCHIVED) ), '312 301 176', 'past aapp.issueArchiveMax the archive keeps the newest' );
    $self->eq_or_die( AAPP::Tests::read_text($OVERFLOW), $head . "| #196 | `Medium` | `CORE` | 2026-10-27 | 2026-12-20 |  | Duplicate of #310 |  |\n| #303 | `Medium` | `CORE` | 2026-12-13 | 2026-12-21 | `abc1234` | Direct fix (no plan) | `feature/cli-grammar-standardization` |\n", 'the oldest move to a new overflow with the archive head' );
    $self->lib_call( { config => { 'aapp.issueArchiveMax' => 3 } }, 'ledger_issues', 'archive', $ISSUES, $ARCHIVED, '310', { date => '2026-12-21', commit => '' } );
    $self->eq_or_die( join( ' ', AAPP::Ledger::Issues::ids($OVERFLOW) ), '196 303 312', 'then to the end of the existing one' );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('ledgers') ), 0, 'every lease released' );
    return 1;
}

sub test_reads_match_todays_code
{
    my ($self) = @_;
    project_issues($self);
    foreach my $case ( [ $ISSUES, $ACTIVE, \@AAPP::Ledger::Issues::ACTIVE_COLUMNS, \&AAPP::Ledger::Issues::active_parse, \&AAPP::Ledger::Issues::active_render ], [ $ARCHIVED, $ARCHIVE, [ @AAPP::Ledger::Issues::ARCHIVE_COLUMNS, 'Branch' ], \&AAPP::Ledger::Issues::archive_parse, \&AAPP::Ledger::Issues::archive_render ] ) {
        my ( $file, $text, $columns, $parse, $render ) = @{$case};
        my @lines = grep {/^\| #[0-9]/} split( /\n/, $text );
        my @rows  = AAPP::Ledger::rows( $file, undef );
        foreach my $i ( 0 .. $#lines ) {
            my @old = AAPP::State::split_row( $lines[$i] );
            $self->eq_or_die( join( ' ¦ ', map { $rows[$i]{$_} } @{$columns} ), join( ' ¦ ', @old[ 2 .. $#old - 1 ] ), "the cells split_row gives: $file row $i" );
            $self->eq_or_die( line_of( $render->( $parse->( $rows[$i] ) ), @{$columns} ), $lines[$i], "parse and render give the row back: $file row $i" );
        }
    }
    foreach my $id (qw(176 303 312)) {
        my $old = $self->perl_call( {}, 'AAPP::State', 'ledger_row', $id )->{ret}[0];
        $self->eq_or_die( line_of( AAPP::Ledger::Issues::active_render( AAPP::Ledger::Issues::find( $ISSUES, $id ) ), @AAPP::Ledger::Issues::ACTIVE_COLUMNS ), $old, "find gives the row ledger_row gives: #$id" );
    }
    $self->eq_or_die( join( ' ', AAPP::Ledger::Issues::ids($ISSUES) ), join( ' ', @{ $self->perl_call( {}, 'AAPP::State', 'ledger_ids', 'active' )->{ret} } ), 'ids as ledger_ids: active' );
    foreach my $file ( $ARCHIVED, $RELEASE ) {
        $self->eq_or_die( join( ' ', AAPP::Ledger::Issues::ids($file) ), join( ' ', @{ $self->perl_call( {}, 'AAPP::State', 'ledger_ids', 'archive', $file )->{ret} } ), "ids as ledger_ids: $file" );
    }
    my @old_resolved = map { /^\|\s*#(\d+)/ ? $1 : () } @{ $self->perl_call( {}, 'AAPP::State', 'ledger_resolved_rows' )->{ret} };
    $self->eq_or_die( join( ' ', map { $_->{id} } AAPP::Ledger::Issues::resolved($ISSUES) ), "@old_resolved", 'resolved as ledger_resolved_rows' );
    foreach my $id (qw(303 302 312)) {
        my $new = AAPP::Ledger::Issues::branch_of( $ISSUES, $id ) // AAPP::Ledger::Issues::branch_of( $ARCHIVED, $id ) // 'undef';
        $self->eq_or_die( $new, $self->perl_call( {}, 'AAPP::State', 'ledger_branch', $id )->{ret}[0] // 'undef', "branch_of as ledger_branch: #$id" );
    }
    $self->eq_or_die( join( ' ', map {"@{$_}"} AAPP::Ledger::Issues::branch_map($ISSUES) ), join( ' ', map {"@{$_}"} @{ $self->perl_call( {}, 'AAPP::State', 'ledger_branch_map' )->{ret} } ), 'branch_map as ledger_branch_map' );
    $self->eq_or_die( AAPP::Ledger::Issues::archive_render( AAPP::Ledger::Issues::find( $ARCHIVED, '313' ) )->{'Target Commit / Release'}, $self->perl_call( {}, 'AAPP::State', 'ledger_cell', '313', 'commit', 'archive' )->{ret}[0], 'the commit cell ledger_cell gives' );
    return 1;
}

sub test_writes_match_todays_code
{
    my ($self) = @_;
    project_issues($self);
    my $today  = POSIX::strftime( '%Y-%m-%d', localtime );
    my $status = AAPP::Config::issue_status_render('incubated');
    my $old_row = AAPP::Issue::_new_row( '314', 'Low', 'CORE', '2026-12-21', '`lib/x.pm`', 'a | b', '' );
    my $new_row = AAPP::Ledger::Issues::active_render( { id => '314', sev => 'Low', type => 'CORE', date => '2026-12-21', location => '`lib/x.pm`', symptom => 'a | b', link => '', status => $status, branch => '' } );
    my $i301    = { %{ AAPP::Ledger::Issues::find( $ISSUES, '301' ) }, status => 'Closed', link => 'done' };
    my $max1    = { config => { 'aapp.issueArchiveMax' => 1 } };
    my @cases = (
        [ 'add', 'sorted', [ $ISSUES ], [ {}, 'ledger_add_row', $old_row ], [ {}, 'add', $ISSUES, $new_row ] ],
        [ 'set_cell of Status', 'exact', [ $ISSUES ], [ {}, 'ledger_set_cell', '312', 'status', '🔵 `Planned`' ], [ {}, 'set_cell', $ISSUES, '312', 'Status', '🔵 `Planned`' ] ],
        [ 'set_cell of the link', 'exact', [ $ISSUES ], [ {}, 'ledger_set_cell', '312', 'link', '[P-9](current/P9-x.md)' ], [ {}, 'set_cell', $ISSUES, '312', 'Target Plan / Fix', '[P-9](current/P9-x.md)' ] ],
        [ 'set_cell of a Branch on a table without it', 'exact', [ $ISSUES ], [ {}, 'ledger_set_cell', '312', 'branch', '`release/2`' ], [ {}, 'set_cell', $ISSUES, '312', 'Branch', '`release/2`' ], without_branch($ACTIVE) ],
        [ 'replace', 'exact', [ $ISSUES ], [ {}, 'ledger_replace_row', '301', line_of( AAPP::Ledger::Issues::active_render($i301), @AAPP::Ledger::Issues::ACTIVE_COLUMNS ) ], [ {}, 'replace', $ISSUES, '301', AAPP::Ledger::Issues::active_render($i301) ] ],
        [ 'drop', 'exact', [ $ISSUES ], [ {}, 'ledger_drop_row', '176' ], [ {}, 'drop', $ISSUES, '176' ] ],
        [ 'archive with a branch into a table without it, past the maximum', 'sorted', [ $ISSUES, $ARCHIVED, $OVERFLOW ], [ $max1, 'ledger_archive_row', '303', 'abc1234', '' ], [ $max1, 'archive', $ISSUES, $ARCHIVED, '303', { date => $today, commit => 'abc1234', summary => '' } ], $ACTIVE, $SEED_ARCHIVE ],
        [ 'archive without a commit, a summary with a pipe', 'sorted', [ $ISSUES, $ARCHIVED, $OVERFLOW ], [ {}, 'ledger_archive_row', '312', '', 'a | b' ], [ {}, 'archive', $ISSUES, $ARCHIVED, '312', { date => $today, commit => '', summary => 'a | b' } ] ],
    );
    foreach my $case (@cases) {
        my ( $what, $how, $files, $old, $new, @texts ) = @{$case};
        my $read = $how eq 'sorted' ? \&sorted : sub { -e $_[0] ? AAPP::Tests::read_text( $_[0] ) : '' };
        reset_ledgers(@texts);
        my ( $old_opt, $old_fn, @old_args ) = @{$old};
        $self->perl_call( $old_opt, 'AAPP::Issue', $old_fn, @old_args );
        my @want = map { $read->($_) } @{$files};
        reset_ledgers(@texts);
        my ( $new_opt, $new_fn, @new_args ) = @{$new};
        $self->lib_call( $new_opt, 'ledger_issues', $new_fn, @new_args );
        my @have = map { $read->($_) } @{$files};
        $self->eq_or_die( $have[$_], $want[$_], "$what writes what $old_fn writes: $files->[$_]" ) for 0 .. $#{$files};
    }
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
