package AAPP::Ledger::Issues;

use strict;
use warnings;
use utf8;
use 5.026;

use Fcntl ();
use File::Basename ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK);
use AAPP::IssueId ();
use AAPP::Ledger ();
use AAPP::Ledger::Archive ();
use AAPP::Paths  ();
use AAPP::State  ();

# The issue ledgers (ISSUES.md, done/000-issues-archive.md, a release's issues archive, the archive's
# overflow), a kind of AAPP::Ledger (P-166): the active row and the archive row, one parser and one
# renderer each, the writes and the lookups. Each file is one table, so no heading is named. Rows are
# held oldest first; a new row goes at the end. The Branch column is optional: the first write that
# names a branch adds it, last.

# An active row's columns, in the order a new table has them, and their separator line.
our @ACTIVE_COLUMNS = ( '#', 'Sev', 'Type', 'Date', 'Location', 'Symptom / Problem', 'Target Plan / Fix', 'Status', 'Branch' );
our $ACTIVE_SEPARATOR = '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |';

# An archive row's columns, in the order a new table has them (no Branch until a write names one), and
# their separator line: the observation (as the active row had it), then the resolution.
our @ARCHIVE_COLUMNS = ( '#', 'Sev', 'Type', 'Date Opened', 'Location', 'Symptom / Problem', 'Date Resolved', 'Target Commit / Release', 'Plan / Resolution Summary' );
our $ARCHIVE_SEPARATOR = '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |';

# The optional last column.
our $BRANCH = 'Branch';

# The cells that change over a row's life (set_cell); the observation cells never change.
our @CHANGING = ( 'Target Plan / Fix', 'Status', 'Branch', 'Target Commit / Release' );

# The resolution of an archived row closed without a summary: with a commit, without one.
our $DIRECT_FIX = 'Direct fix (no plan)';
our $NO_COMMIT  = 'Closed (no commit)';

# ------------------------------------------------------------------------------
# Row formats
# ------------------------------------------------------------------------------

# Usage     : my $issue = active_parse($row)
# Purpose   : An active row (a hash by header name, as AAPP::Ledger gives it) as its fields.
# Returns   : { id, sev, type, date, location, symptom, link, status, branch } (id the body, '312';
#             location, link and status as written); dies when the row lacks a column of an active row.
sub active_parse
{
    my ($row) = @_;
    AAPP::Ledger::Archive::row_check( $row, @ACTIVE_COLUMNS[ 0 .. $#ACTIVE_COLUMNS - 1 ] );
    return {
        id       => _id_of($row),
        sev      => AAPP::Ledger::cell_text( $row->{Sev} ),
        type     => AAPP::Ledger::cell_text( $row->{Type} ),
        date     => $row->{Date},
        _observation_parse($row),
        link     => $row->{'Target Plan / Fix'},
        status   => $row->{Status},
        branch   => AAPP::Ledger::cell_text( $row->{$BRANCH} ),
    };
}

# Usage     : my $cells = active_render({ id, sev, type, date, location, symptom, link, status, branch })
# Purpose   : An active row's cells by header name, as AAPP::Ledger writes them.
# Returns   : The hash of cells (Branch '' when no branch is named).
sub active_render
{
    my ($issue) = @_;
    return {
        '#'                 => "#$issue->{id}",
        Sev                 => "`$issue->{sev}`",
        Type                => "`$issue->{type}`",
        Date                => $issue->{date},
        _observation_render($issue),
        'Target Plan / Fix' => $issue->{link} // '',
        Status              => $issue->{status},
        $BRANCH             => _branch_cell( $issue->{branch} ),
    };
}

# Usage     : my $issue = archive_parse($row)
# Purpose   : An archive row (a hash by header name) as its fields.
# Returns   : { id, sev, type, opened, location, symptom, resolved, commit, summary, branch }; dies when
#             the row lacks a column of an archive row.
sub archive_parse
{
    my ($row) = @_;
    AAPP::Ledger::Archive::row_check( $row, @ARCHIVE_COLUMNS );
    return {
        id       => _id_of($row),
        sev      => AAPP::Ledger::cell_text( $row->{Sev} ),
        type     => AAPP::Ledger::cell_text( $row->{Type} ),
        opened   => $row->{'Date Opened'},
        _observation_parse($row),
        resolved => $row->{'Date Resolved'},
        commit   => AAPP::Ledger::cell_text( $row->{'Target Commit / Release'} ),
        summary  => AAPP::Ledger::Archive::cell_plain( $row->{'Plan / Resolution Summary'} ),
        branch   => AAPP::Ledger::cell_text( $row->{$BRANCH} ),
    };
}

# Usage     : my $cells = archive_render({ id, sev, type, opened, location, symptom, resolved, commit, summary, branch })
# Purpose   : An archive row's cells by header name.
# Returns   : The hash of cells (the commit backticked, '' when none; Branch '' when none).
sub archive_render
{
    my ($issue) = @_;
    my $commit = $issue->{commit} // '';
    return {
        '#'                         => "#$issue->{id}",
        Sev                         => "`$issue->{sev}`",
        Type                        => "`$issue->{type}`",
        'Date Opened'               => $issue->{opened},
        _observation_render($issue),
        'Date Resolved'             => $issue->{resolved},
        'Target Commit / Release'   => $commit ne '' ? "`$commit`" : '',
        'Plan / Resolution Summary' => $issue->{summary},
        $BRANCH                     => _branch_cell( $issue->{branch} ),
    };
}

# Usage     : my $issue = parse($row)
# Purpose   : A row as its fields, by the table it is in: an active row when it has a Status cell.
# Returns   : What active_parse or archive_parse returns.
sub parse
{
    my ($row) = @_;
    return exists $row->{Status} ? active_parse($row) : archive_parse($row);
}

# Usage     : my @lines = active_table() / archive_table()
# Purpose   : The header and separator lines of a new table of active or archive rows.
# Returns   : The two lines.
sub active_table
{
    return ( '| ' . join( ' | ', @ACTIVE_COLUMNS ) . ' |', $ACTIVE_SEPARATOR );
}

sub archive_table
{
    return ( '| ' . join( ' | ', @ARCHIVE_COLUMNS ) . ' |', $ARCHIVE_SEPARATOR );
}

# ------------------------------------------------------------------------------
# Lookups
# ------------------------------------------------------------------------------

# Usage     : my @issues = issues($file)
# Purpose   : The rows of an issue ledger, parsed, in file order (oldest first).
# Returns   : The list of parse hashes.
sub issues
{
    my ($file) = @_;
    return map { parse($_) } AAPP::Ledger::rows( $file, undef );
}

# Usage     : my $issue = find($file, '#312')
# Purpose   : The row of an issue id (written as the user may: 312, #312, `#312`).
# Returns   : Its parse hash, or undef; dies on a malformed id.
sub find
{
    my ( $file, $id ) = @_;
    my $row = _row( $file, $id );
    return defined $row ? parse($row) : undef;
}

# Usage     : my @ids = ids($file)
# Purpose   : The issue ids of a ledger, as bodies ('312', 'PROJ-101'), in file order.
# Returns   : The list; a row whose '#' cell is no id is left out.
sub ids
{
    my ($file) = @_;
    my @ids;
    foreach my $row ( AAPP::Ledger::rows( $file, undef ) ) {
        my ( $rc, $body ) = AAPP::IssueId::issue_id_body( AAPP::Ledger::cell_text( $row->{'#'} ) );
        push @ids, $body if $rc == RETURN_OK;
    }
    return @ids;
}

# Usage     : if ( has_schema($file) ) { ... }
# Purpose   : Whether an active issue ledger has one table with every active column but the optional
#             Branch.
# Returns   : 1 or 0; 0 also for a file without a table.
sub has_schema
{
    my ($file) = @_;
    my @need = grep { $_ ne $BRANCH } @ACTIVE_COLUMNS;
    return eval { AAPP::Ledger::find( $file, undef, $_, '' ) foreach @need; 1 } ? 1 : 0;
}

# Usage     : my @issues = resolved($file)
# Purpose   : The active rows whose Status cell names no active issue status (they belong in the archive).
# Returns   : The list of active_parse hashes, in file order; dies when the table has no Status column.
sub resolved
{
    my ($file) = @_;
    my @rows = AAPP::Ledger::rows( $file, undef );
    die "AAPP: $file has no 'Status' column.\n" if @rows && !exists $rows[0]{Status};
    my @found = map { active_parse($_) } grep { !defined AAPP::Config::issue_state_for_cell( $_->{Status} ) } @rows;
    return @found;
}

# Usage     : my $branch = branch_of($file, '#312')
# Purpose   : The branch an issue's row names (no branch named: the development branch is meant).
# Returns   : The branch, or undef when the row names none or there is no such row.
sub branch_of
{
    my ( $file, $id ) = @_;
    my $issue = find( $file, $id );
    return defined $issue && $issue->{branch} ne '' ? $issue->{branch} : undef;
}

# Usage     : my @map = branch_map($file)
# Purpose   : The rows that name a branch.
# Returns   : List of [id, branch] ('#312', 'release/1'), in file order.
sub branch_map
{
    my ($file) = @_;
    my @map = map { [ "#$_->{id}", $_->{branch} ] } grep { $_->{branch} ne '' } issues($file);
    return @map;
}

# ------------------------------------------------------------------------------
# Writes, one row each, under the file's lease
# ------------------------------------------------------------------------------

# Usage     : my ( $rc, $message ) = add($file, active_render($issue))
# Purpose   : Adds a row at the end of the table; a Branch cell naming a branch adds the column first
#             when the table has none.
# Returns   : What AAPP::Ledger::append returns (column_add's when that fails).
sub add
{
    my ( $file, $cells ) = @_;
    my ( $rc, $why, %cells ) = _branch_ready( $file, %{$cells} );
    return ( $rc, $why ) if $rc != RETURN_OK;
    return AAPP::Ledger::append( $file, undef, \%cells );
}

# Usage     : my ( $rc, $message ) = set_cell($file, '#312', 'Status', '🔵 `Planned`')
# Purpose   : One cell of an issue's row that changes over its life (@CHANGING); a Branch naming a branch
#             adds the column first when the table has none, an empty one then writes nothing.
# Returns   : What AAPP::Ledger::replace returns, or (RETURN_OK, '') with nothing to write; dies on a
#             cell not in @CHANGING or when the id has no row.
sub set_cell
{
    my ( $file, $id, $column, $value ) = @_;
    die "AAPP: only the cells " . join( ', ', @CHANGING ) . " of an issue row change (not '$column').\n" if !grep { $_ eq $column } @CHANGING;
    my $row = _row_or_die( $file, $id );
    if ( $column eq $BRANCH && !exists $row->{$BRANCH} ) {
        return ( RETURN_OK, '' ) if ( $value // '' ) eq '';
        my ( $rc, $why ) = AAPP::Ledger::column_add( $file, undef, $BRANCH );
        return ( $rc, $why ) if $rc != RETURN_OK;
        $row = _row_or_die( $file, $id );
    }
    return AAPP::Ledger::replace( $file, undef, $row, { $column => $value // '' } );
}

# Usage     : my ( $rc, $message ) = replace($file, '#312', active_render($issue))
# Purpose   : An issue's row becomes the cells given (a cell not given is empty); no other line changes.
# Returns   : What AAPP::Ledger::replace returns; dies when the id has no row.
sub replace
{
    my ( $file, $id, $cells ) = @_;
    my $row = _row_or_die( $file, $id );
    my ( $rc, $why, %cells ) = _branch_ready( $file, %{$cells} );
    return ( $rc, $why ) if $rc != RETURN_OK;
    $row = _row_or_die( $file, $id ) if exists $cells{$BRANCH} && !exists $row->{$BRANCH};
    return AAPP::Ledger::replace( $file, undef, $row, { ( map { $_ => '' } keys %{$row} ), %cells } );
}

# Usage     : my ( $rc, $message ) = drop($file, '#312')
# Purpose   : Takes an issue's row out, with no trace in the archive (a row a tracker no longer lists).
# Returns   : What AAPP::Ledger::remove returns; dies when the id has no row.
sub drop
{
    my ( $file, $id ) = @_;
    return AAPP::Ledger::remove( $file, undef, _row_or_die( $file, $id ) );
}

# Usage     : my ( $rc, $message ) = archive($active, $archive, '#312', { date, commit, summary })
# Purpose   : Moves an issue from the active table to the end of the archive, with its observation and
#             the branch its row names; the summary defaults to $DIRECT_FIX with a commit, $NO_COMMIT
#             without. Past aapp.issueArchiveMax rows, the oldest move to the end of the overflow (created
#             with the archive's head). The row is added first. The work queue is not touched.
# Returns   : (RETURN_OK, ''), or the first failed write's (rc, message); dies when the id has no active row.
sub archive
{
    my ( $active, $archive, $id, $close ) = @_;
    my $row     = _row_or_die( $active, $id );
    my $issue   = active_parse($row);
    my $commit  = $close->{commit} // '';
    my $summary = $close->{summary} // '';
    my $cells   = archive_render(
        {   %{$issue},
            opened   => $issue->{date},
            resolved => $close->{date},
            commit   => $commit,
            summary  => $summary ne '' ? $summary : $commit ne '' ? $DIRECT_FIX : $NO_COMMIT,
        }
    );
    my ( $rc, $why ) = add( $archive, $cells );
    return ( $rc, $why ) if $rc != RETURN_OK;
    ( $rc, $why ) = AAPP::Ledger::remove( $active, undef, $row );
    return ( $rc, $why ) if $rc != RETURN_OK;
    return _roll_overflow($archive);
}

# ------------------------------------------------------------------------------
# Internals
# ------------------------------------------------------------------------------

# Usage     : my %fields = _observation_parse($row)
# Purpose   : The observation cells of an active or archive row as fields (one cell form for both).
# Returns   : ( location => as written, symptom => its text, pipes unescaped ).
sub _observation_parse
{
    my ($row) = @_;
    return (
        location => $row->{Location},
        symptom  => AAPP::Ledger::Archive::cell_plain( $row->{'Symptom / Problem'} ),
    );
}

# Usage     : my %cells = _observation_render($issue)
# Purpose   : The observation cells of an active or archive row (AAPP::Ledger escapes pipes on write).
# Returns   : ( Location => the location or '', 'Symptom / Problem' => the symptom ).
sub _observation_render
{
    my ($issue) = @_;
    return (
        Location            => $issue->{location} // '',
        'Symptom / Problem' => $issue->{symptom},
    );
}

# Usage     : my ( $rc, $why ) = _roll_overflow($archive)
# Purpose   : Keeps the newest aapp.issueArchiveMax rows in the archive: each older row is added to the
#             overflow, then taken out of the archive, oldest first.
# Returns   : (RETURN_OK, ''), or the first failed write's (rc, message).
sub _roll_overflow
{
    my ($archive) = @_;
    my $max = AAPP::Config::get('aapp.issueArchiveMax') // '';
    return ( RETURN_OK, '' ) if $max !~ /^[0-9]+$/ || $max == 0;
    my @rows = AAPP::Ledger::rows( $archive, undef );
    return ( RETURN_OK, '' ) if @rows <= $max;
    my $overflow = AAPP::Paths::issues_overflow( File::Basename::dirname( File::Basename::dirname($archive) ) );
    _overflow_create( $archive, $overflow ) if !-e $overflow;
    foreach my $row ( @rows[ 0 .. $#rows - $max ] ) {
        my ( $rc, $why ) = add( $overflow, $row );
        return ( $rc, $why ) if $rc != RETURN_OK;
        ( $rc, $why ) = AAPP::Ledger::remove( $archive, undef, $row );
        return ( $rc, $why ) if $rc != RETURN_OK;
    }
    return ( RETURN_OK, '' );
}

# Usage     : _overflow_create($archive, $overflow)
# Purpose   : Creates the overflow with the archive's lines up to its separator (its title and table
#             head), so both have the same columns; a file created meanwhile is left as it is.
# Returns   : 1; dies on an I/O error.
sub _overflow_create
{
    my ( $archive, $overflow ) = @_;
    open( my $in, '<:encoding(UTF-8)', $archive ) or die "System: cannot read $archive: $!\n";
    my @head;
    while ( defined( my $line = <$in> ) ) {
        push @head, $line;
        last if $line =~ /^\s*\|\s*:?-+:?\s*\|/;
    }
    close($in) or die "System: cannot read $archive: $!\n";
    return 1 if !sysopen( my $out, $overflow, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() ) && $!{EEXIST};
    defined $out or die "System: cannot write $overflow: $!\n";
    binmode( $out, ':encoding(UTF-8)' );
    print {$out} @head or die "System: cannot write $overflow: $!\n";
    close($out) or die "System: cannot write $overflow: $!\n";
    return 1;
}

# Usage     : my ( $rc, $why, %cells ) = _branch_ready($file, %cells)
# Purpose   : Makes the table ready for a row's cells: a Branch naming a branch adds the column when the
#             table has none; an empty Branch is left out then.
# Returns   : (RETURN_OK, '', %cells), or column_add's failed (rc, message).
sub _branch_ready
{
    my ( $file, %cells ) = @_;
    return ( RETURN_OK, '', %cells ) if !exists $cells{$BRANCH} || _has_branch($file);
    if ( ( $cells{$BRANCH} // '' ) eq '' ) {
        delete $cells{$BRANCH};
        return ( RETURN_OK, '', %cells );
    }
    my ( $rc, $why ) = AAPP::Ledger::column_add( $file, undef, $BRANCH );
    return ( $rc, $why, %cells );
}

# Usage     : if ( _has_branch($file) ) { ... }
# Purpose   : Tells whether the file's table has the Branch column.
# Returns   : 1 or 0; dies as AAPP::Ledger::find does, a missing Branch column aside.
sub _has_branch
{
    my ($file) = @_;
    return 1 if eval { AAPP::Ledger::find( $file, undef, $BRANCH, '' ); 1 };
    die $@ if $@ !~ /^AAPP: the table has no column '\Q$BRANCH\E'/;
    return 0;
}

# Usage     : my $row = _row($file, '#312')
# Purpose   : The raw row (hash by header name) of an issue id.
# Returns   : The hash, or undef; dies on a malformed id.
sub _row
{
    my ( $file, $id ) = @_;
    my ( $rc, $want ) = AAPP::IssueId::issue_id_normalize($id);
    die "AAPP: $want\n" if $rc != RETURN_OK;
    my $found;
    AAPP::Ledger::each_row(
        $file, undef,
        sub {
            my ( $r_rc, $have ) = AAPP::IssueId::issue_id_normalize( AAPP::Ledger::cell_text( $_[0]{'#'} ) );
            $found = $_[0] if $r_rc == RETURN_OK && $have eq $want;
            return !defined $found;
        }
    );
    return $found;
}

# Usage     : my $row = _row_or_die($file, '#312')
# Purpose   : _row, refusing an id with no row.
# Returns   : The hash; dies when there is none.
sub _row_or_die
{
    my ( $file, $id ) = @_;
    my $row = _row( $file, $id );
    die "AAPP: no row of " . ( AAPP::IssueId::issue_id_normalize($id) )[1] . " in $file.\n" if !defined $row;
    return $row;
}

# Usage     : my $body = _id_of($row)
# Purpose   : The id body of a row's '#' cell ('#312' and '`#312`' give 312).
# Returns   : The body; dies when the cell holds no id.
sub _id_of
{
    my ($row) = @_;
    my ( $rc, $body ) = AAPP::IssueId::issue_id_body( AAPP::Ledger::cell_text( $row->{'#'} ) );
    die "AAPP: $body\n" if $rc != RETURN_OK;
    return $body;
}

# Usage     : my $cell = _branch_cell('release/1')
# Purpose   : What the Branch cell holds for a branch: backticked, '' for none.
# Returns   : The cell.
sub _branch_cell
{
    my ($branch) = @_;
    return defined $branch && $branch ne '' ? "`$branch`" : '';
}

1;
