package AAPP::Issue;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd            ();
use File::Basename ();
use File::Path     ();
use File::Spec     ();
use File::Temp     ();
use POSIX          ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR RETURN_NOT_FOUND ISSUE_TEXT_MAX_LINES
    ISSUE_SYMPTOM_MAX DEFAULT_ISSUE_FIX_WAIT DEFAULT_OFFLINE_ID_OFFSET DEFAULT_ISSUE_SYNC_WINDOW DEFAULT_ISSUE_CACHE_MAX
    DEFAULT_FIX_MAX_FILES DEFAULT_FIX_MAX_LINES DEFAULT_FIX_COLLISION);
use AAPP::Attribution    ();
use AAPP::CommitEngine   ();
use AAPP::Config         ();
use AAPP::Health         ();
use AAPP::HookDispatcher ();
use AAPP::JSON           ();
use AAPP::Logger         ();
use AAPP::Paths          ();
use AAPP::Plan           ();
use AAPP::State          ();

# The shared issue domain: the one writer of the issue ledgers, the work queue, the archive and the
# issue-text store, for the words of `aapp issue` and the plan words that touch an issue. Readers
# live in AAPP::State.

# The work queue's three levels under Queued, in order, with their headings.
our @QUEUE_LEVELS = qw(urgent normal low);
our %QUEUE_HEADING = ( urgent => '### 🔺 Urgent', normal => '### Normal', low => '### Low' );

# The empty ledgers a clone without them is given.
our %EMPTY_LEDGER = (
    issues => [
        '# 🐛 Issues: Active Technical Backlog', '',
        '| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status | Branch |',
        '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |',
    ],
    archive => [
        '# 🏛️ Master Issue Archive Ledger', '',
        '| # | Sev | Type | Date Opened | Date Resolved | Target Commit / Release | Plan / Resolution Summary |',
        '| :--- | :--- | :--- | :--- | :--- | :--- | :--- |',
    ],
    roadmap => [ '# 🗺️ Issue Work Queue', '', '## 🧱 Plan Blockers', '', '## 📋 Queued', '### 🔺 Urgent', '### Normal', '### Low' ],
);

# The changing cells of an active row, by the header text their column starts with; the positions a
# table without its header row gives them.
our %CELL_COLUMN   = ( link => 'Target Plan', status => 'Status', branch => 'Branch', commit => 'Target Commit' );
our %CELL_POSITION = ( link => 8, status => 9 );

# What issue_provider returns for a `log` the tracker could not take: the caller stages it offline.
use constant ISSUE_GO_OFFLINE => 75;

# The provider and note-filter plugins, by their skill directory names.
our $TRACKER     = 'aapp-issue-tracker';
our $NOTE_FILTER = 'aapp-issue-note-filter';

# The steps that never go to the outbox: a failure refuses them, or they only read.
our %READ_STEPS = ( list => 1, 'next-blocker' => 1 );

# The last provider step: whether a provider was asked, and its answer (status, message, handled,
# response, list_lines, do_file). $FLUSHING is set while the outbox is being sent.
our $PROVIDER_SEEN = 0;
our %LAST;
our $FLUSHING = 0;

my $ANY_ROW     = qr/^\s*\|\s*`?#(?:[0-9]+|[A-Z][A-Z0-9]*-[0-9]+)/;
my $SEPARATOR   = qr/^\|\s*:---/;
my $ID_HEADER   = qr/^\s*\|\s*#\s*\|/;
my $REF_LOOSE   = qr/(?:(?:#|ISSUE-)?[0-9]+|#(?:[0-9]+|[A-Z][A-Z0-9]*-[0-9]+))/;
my $RESOLVED_QL = qr/^\s*(?:[0-9]+\.|-\s*\[[ xX]?\]|\*)\s*`?$REF_LOOSE`?.*(?:✅|[Rr]esolved)/;

# ------------------------------------------------------------------------------
# Files
# ------------------------------------------------------------------------------

# Usage     : my ($rc, $lines) = _read($file)
# Purpose   : A ledger's lines (without newlines), read from disk, not from AAPP::State's cache.
# Returns   : (RETURN_OK, \@lines), or (RETURN_NOT_FOUND) when the file is missing, or (RETURN_ERROR).
sub _read
{
    my ($file) = @_;
    if ( !defined $file || !-f $file ) {
        return (RETURN_NOT_FOUND);
    }
    my $fh;
    if ( !open( $fh, '<:encoding(UTF-8)', $file ) ) {
        AAPP::Logger::print_msg( 'ERROR', "Cannot read $file: $!" );
        return (RETURN_ERROR);
    }
    my @lines = <$fh>;
    close($fh);
    chomp(@lines);
    return ( RETURN_OK, \@lines );
}

# Usage     : my $rc = _write($file, \@lines [, $mode])
# Purpose   : Replaces a file with the lines (through a temporary file, so a failure leaves it whole),
#             with the given permissions when named, and tells AAPP::State to read it again.
# Returns   : RETURN_OK, or RETURN_ERROR after an [ ERROR ] line.
sub _write
{
    my ( $file, $lines, $mode ) = @_;
    my $tmp = "$file.aapp-issue.$$";
    my $fh;
    my $old = defined $mode ? umask(077) : undef;
    my $opened = open( $fh, '>:encoding(UTF-8)', $tmp );
    umask($old) if defined $old;
    if ( !$opened ) {
        AAPP::Logger::print_msg( 'ERROR', "Cannot write $tmp: $!" );
        return RETURN_ERROR;
    }
    print {$fh} map {"$_\n"} @{$lines};
    if ( !close($fh) || ( defined $mode && !chmod( $mode, $tmp ) ) || !rename( $tmp, $file ) ) {
        AAPP::Logger::print_msg( 'ERROR', "Cannot write $file: $!" );
        unlink($tmp);
        return RETURN_ERROR;
    }
    AAPP::State::forget($file);
    return RETURN_OK;
}

# Usage     : my $day = today()
# Purpose   : Today's date as the ledgers write it.
# Returns   : 'YYYY-MM-DD'.
sub today
{
    return POSIX::strftime( '%Y-%m-%d', localtime );
}

# Usage     : my $rc = ledger_ensure_files()
# Purpose   : Writes each of the three ledgers that is missing, empty (a clone whose ledgers are ignored
#             has none until its first sync).
# Returns   : RETURN_OK, or RETURN_ERROR after an [ ERROR ] line.
sub ledger_ensure_files
{
    foreach my $which (qw(issues archive roadmap)) {
        my $file = AAPP::State::ledger_path($which);
        if ( !defined $file ) {
            AAPP::Logger::print_msg( 'ERROR', 'Issue ledgers: not inside a Git repository.' );
            return RETURN_ERROR;
        }
        if ( -f $file ) {
            next;
        }
        File::Path::make_path( File::Basename::dirname($file), { error => \my $err } );
        if ( _write( $file, $EMPTY_LEDGER{$which} ) != RETURN_OK ) {
            return RETURN_ERROR;
        }
    }
    return RETURN_OK;
}

# ------------------------------------------------------------------------------
# Rows and cells
# ------------------------------------------------------------------------------

# Usage     : my $count = _cell_count($line)
# Purpose   : How many '|' a table line has, escaped pipes left out.
# Returns   : The number.
sub _cell_count
{
    my ($line) = @_;
    my $masked = $line =~ s/\\\|//gr;
    return ( $masked =~ tr/|// );
}

# Usage     : my $row = _pad_row(\@lines, $row)
# Purpose   : The row with empty cells added up to the cell count of the table's '#' header.
# Returns   : The row.
sub _pad_row
{
    my ( $lines, $row ) = @_;
    my ($header) = grep { $_ =~ $ID_HEADER } @{$lines};
    my $want = defined $header ? _cell_count($header) : 0;
    $row =~ s/\s+$//;
    for ( my $have = _cell_count($row) ; $have < $want ; $have++ ) {
        $row .= '  |';
    }
    return $row;
}

# Usage     : my $col = _column(\@lines, $name)
# Purpose   : The position of the column whose header starts with $name (as AAPP::State::split_row numbers it).
# Returns   : The position, or undef when the table has no such column.
sub _column
{
    my ( $lines, $name ) = @_;
    foreach my $line ( @{$lines} ) {
        if ( $line !~ $ID_HEADER ) {
            next;
        }
        my @cells = AAPP::State::split_row($line);
        for my $i ( 2 .. $#cells - 1 ) {
            if ( index( $cells[$i], $name ) == 0 ) {
                return $i;
            }
        }
        return;
    }
    return;
}

# Usage     : my $rc = _add_column(\@lines, $name)
# Purpose   : Adds a last column to the table whose header begins with '#'; its cells start empty.
# Returns   : RETURN_OK, or RETURN_NOT_FOUND when there is no such table.
sub _add_column
{
    my ( $lines, $name ) = @_;
    my $state = 0;
    foreach my $line ( @{$lines} ) {
        if ( $state == 0 && $line =~ $ID_HEADER ) {
            $line =~ s/\s+$//;
            $line .= " $name |";
            $state = 1;
            next;
        }
        if ( $state == 1 ) {
            if ( $line !~ /^\s*\|/ ) {
                last;
            }
            $line =~ s/\s+$//;
            $line .= $line =~ /^\s*\|\s*:---/ ? ' :--- |' : '  |';
        }
    }
    return $state ? RETURN_OK : RETURN_NOT_FOUND;
}

# Usage     : my $rc = _set_row_cell(\@lines, $n, $col, $value)
# Purpose   : Writes a cell of #<n>'s row; the other cells keep their text and escaped pipes.
# Returns   : RETURN_OK, or RETURN_NOT_FOUND when #<n> has no row with that many cells.
sub _set_row_cell
{
    my ( $lines, $n, $col, $value ) = @_;
    my $re = AAPP::State::_row_regex($n);
    foreach my $line ( @{$lines} ) {
        if ( $line !~ $re ) {
            next;
        }
        my $masked = $line =~ s/\\\|/\x01/gr;
        my @parts  = split( /\|/, $masked, -1 );
        if ( @parts <= $col - 1 ) {
            next;
        }
        $parts[ $col - 1 ] = " $value ";
        $line = join( '|', @parts ) =~ s/\x01/\\|/gr;
        return RETURN_OK;
    }
    return RETURN_NOT_FOUND;
}

# Usage     : my $rc = ledger_add_row($row)
# Purpose   : Inserts an active row under the table's separator line, padded to the header's cell count.
# Returns   : RETURN_OK; RETURN_NOT_FOUND when the ledger is missing or has no table; RETURN_ERROR.
sub ledger_add_row
{
    my ($row) = @_;
    my $file = AAPP::State::ledger_path('issues');
    my ( $rc, $lines ) = _read($file);
    if ( $rc != RETURN_OK ) {
        return $rc;
    }
    my $padded = _pad_row( $lines, $row );
    my @out;
    my $done = 0;
    foreach my $line ( @{$lines} ) {
        push @out, $line;
        if ( !$done && $line =~ $SEPARATOR ) {
            push @out, $padded;
            $done = 1;
        }
    }
    if ( !$done ) {
        return RETURN_NOT_FOUND;
    }
    return _write( $file, \@out );
}

# Usage     : my $rc = ledger_set_cell($n, 'link'|'status'|'branch', $value)
# Purpose   : The cells of an active row that change over its life; observation cells never change.
#             The Branch column is added by the first write that names a branch.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line for another cell; RETURN_NOT_FOUND when
#             #<n> is not an active row; RETURN_ERROR.
sub ledger_set_cell
{
    my ( $n, $which, $value ) = @_;
    if ( !defined $which || $which !~ /^(?:link|status|branch)$/ ) {
        AAPP::Logger::print_msg( 'ERROR', "[Issue] Only the link, status and branch cells of a row change (not '" . ( $which // '' ) . "')." );
        return RETURN_FAIL;
    }
    my $file = AAPP::State::ledger_path('issues');
    my ( $rc, $lines ) = _read($file);
    if ( $rc != RETURN_OK ) {
        return $rc == RETURN_NOT_FOUND ? RETURN_ERROR : $rc;
    }
    my $col = _column( $lines, $CELL_COLUMN{$which} );
    if ( !defined $col && $which eq 'branch' ) {
        if ( ( $value // '' ) eq '' ) {
            my $re = AAPP::State::_row_regex($n);
            return ( grep { $_ =~ $re } @{$lines} ) ? RETURN_OK : RETURN_NOT_FOUND;
        }
        if ( _add_column( $lines, $CELL_COLUMN{branch} ) != RETURN_OK ) {
            return RETURN_NOT_FOUND;
        }
        $col = _column( $lines, $CELL_COLUMN{branch} );
    }
    $col //= $CELL_POSITION{$which};
    if ( !defined $col ) {
        return RETURN_NOT_FOUND;
    }
    $rc = _set_row_cell( $lines, $n, $col, $value // '' );
    if ( $rc != RETURN_OK ) {
        return $rc;
    }
    return _write( $file, $lines );
}

# Usage     : my $rc = ledger_replace_row($n, $row)
# Purpose   : #<n>'s active row becomes $row (padded to the header's cell count); no other line changes.
# Returns   : RETURN_OK; RETURN_NOT_FOUND when there is no such row; RETURN_ERROR.
sub ledger_replace_row
{
    my ( $n, $row ) = @_;
    my $file = AAPP::State::ledger_path('issues');
    my ( $rc, $lines ) = _read($file);
    if ( $rc != RETURN_OK ) {
        return $rc == RETURN_NOT_FOUND ? RETURN_ERROR : $rc;
    }
    my $re = AAPP::State::_row_regex($n);
    foreach my $line ( @{$lines} ) {
        if ( $line =~ $re ) {
            $line = _pad_row( $lines, $row );
            return _write( $file, $lines );
        }
    }
    return RETURN_NOT_FOUND;
}

# Usage     : my $rc = ledger_drop_row($n)
# Purpose   : #<n>'s active row and work-queue line go, without a trace in the archive (a row a
#             tracker's listing no longer brings).
# Returns   : RETURN_OK, or RETURN_ERROR.
sub ledger_drop_row
{
    my ($n) = @_;
    my $file = AAPP::State::ledger_path('issues');
    my ( $rc, $lines ) = _read($file);
    if ( $rc == RETURN_ERROR ) {
        return RETURN_ERROR;
    }
    if ( $rc == RETURN_OK ) {
        my $re = AAPP::State::_row_regex($n);
        if ( _write( $file, [ grep { $_ !~ $re } @{$lines} ] ) != RETURN_OK ) {
            return RETURN_ERROR;
        }
    }
    return roadmap_prune($n);
}

# Usage     : my $rc = mark_planned($n, $link) / mark_incubated($n, $link)
# Purpose   : A promoted issue's row names its plan and is Planned; the row of an issue whose plan was
#             aborted names the archived plan and is Incubated again.
# Returns   : RETURN_OK, or what ledger_set_cell returns.
sub mark_planned
{
    my ( $n, $link ) = @_;
    return _mark( $n, $link, 'planned' );
}

sub mark_incubated
{
    my ( $n, $link ) = @_;
    return _mark( $n, $link, 'incubated' );
}

# Usage     : my $rc = _mark($n, $link, $slug)
# Purpose   : mark_planned's and mark_incubated's one write: the link cell, then the status cell.
# Returns   : RETURN_OK, or what ledger_set_cell returns.
sub _mark
{
    my ( $n, $link, $slug ) = @_;
    my $rc = ledger_set_cell( $n, 'link', $link );
    if ( $rc != RETURN_OK ) {
        return $rc;
    }
    return ledger_set_cell( $n, 'status', AAPP::Config::issue_status_render($slug) );
}

# Usage     : my $rc = ledger_archive_row($n, $sha | 'aborted', $summary)
# Purpose   : Moves #<n>'s active row to the top of the archive (with the branch its fix landed on) and
#             prunes its work-queue line; past aapp.issueArchiveMax rows, the oldest roll into the
#             overflow file. Does not commit.
# Returns   : RETURN_OK; RETURN_NOT_FOUND after an [ ERROR ] line when #<n> is not active; RETURN_ERROR.
sub ledger_archive_row
{
    my ( $n, $sha, $summary ) = @_;
    my $active  = AAPP::State::ledger_path('issues');
    my $archive = AAPP::State::ledger_path('archive');
    my ( $arc, $alines ) = _read($archive);
    if ( $arc != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', '[Issue] Archive not found: ' . ( $archive // 'the archive ledger' ) );
        return RETURN_ERROR;
    }
    my ( $rc, $lines ) = _read($active);
    my $re = AAPP::State::_row_regex($n);
    my ($row) = $rc == RETURN_OK ? grep { $_ =~ $re } @{$lines} : ();
    if ( !defined $row ) {
        AAPP::Logger::print_msg( 'ERROR', "[Issue] #$n is not an active row in " . ( $active // 'ISSUES.md' ) . '.' );
        return RETURN_NOT_FOUND;
    }
    my $bcol   = _column( $lines, $CELL_COLUMN{branch} );
    my @cells  = AAPP::State::split_row($row);
    my $branch = defined $bcol ? $cells[$bcol] // '' : '';
    my $text   = ( defined $summary && $summary ne '' ) ? $summary : 'Direct fix (no plan)';
    $text =~ s/\\\|/\x01/g;
    $text =~ s/\|/\x01/g;
    $text =~ s/\x01/\\|/g;
    my $new = sprintf( '| %s | %s | %s | %s | %s | `%s` | %s |', @cells[ 2 .. 5 ], today(), $sha, $text );
    if ( $branch ne '' && !defined _column( $alines, $CELL_COLUMN{branch} ) ) {
        if ( _add_column( $alines, $CELL_COLUMN{branch} ) != RETURN_OK ) {
            AAPP::Logger::print_msg( 'ERROR', "[Issue] No table header found in $archive." );
            return RETURN_ERROR;
        }
    }
    $new = _pad_row( $alines, $new );
    my @out;
    my $done = 0;
    foreach my $line ( @{$alines} ) {
        push @out, $line;
        if ( !$done && $line =~ $SEPARATOR ) {
            push @out, $new;
            $done = 1;
        }
    }
    if ( !$done ) {
        AAPP::Logger::print_msg( 'ERROR', "[Issue] No table header separator found in $archive." );
        return RETURN_ERROR;
    }
    if ( $branch ne '' ) {
        _set_row_cell( \@out, $n, _column( \@out, $CELL_COLUMN{branch} ), $branch );
    }
    @out = _roll_overflow( $archive, \@out );
    if ( _write( $archive, \@out ) != RETURN_OK || _write( $active, [ grep { $_ !~ $re } @{$lines} ] ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    return roadmap_prune($n);
}

# Usage     : my @lines = _roll_overflow($archive, \@lines)
# Purpose   : Keeps the newest aapp.issueArchiveMax rows in the live archive; the older ones are
#             appended to 000-issues-archive-overflow.md (created with the archive's header).
# Returns   : The archive's lines to write.
sub _roll_overflow
{
    my ( $archive, $lines ) = @_;
    my $max = AAPP::Config::get('aapp.issueArchiveMax') // '';
    if ( $max !~ /^[0-9]+$/ || $max == 0 ) {
        return @{$lines};
    }
    my @rows = grep { $_ =~ $ANY_ROW } @{$lines};
    if ( @rows <= $max ) {
        return @{$lines};
    }
    my $overflow = File::Basename::dirname($archive) . '/000-issues-archive-overflow.md';
    my ( $orc, $olines ) = _read($overflow);
    if ( $orc != RETURN_OK ) {
        $olines = [];
        foreach my $line ( @{$lines} ) {
            push @{$olines}, $line;
            last if $line =~ /^\s*\|\s*:---/;
        }
    }
    push @{$olines}, @rows[ $max .. $#rows ];
    _write( $overflow, $olines );
    my $kept = 0;
    return grep { $_ !~ $ANY_ROW || $kept++ < $max } @{$lines};
}

# ------------------------------------------------------------------------------
# The work queue (issues_road_map.md)
# ------------------------------------------------------------------------------

# Usage     : my $rc = roadmap_queue_set(@entries)
# Purpose   : Queued becomes the [level, line] entries, written under the three level headings in order.
# Returns   : RETURN_OK, or RETURN_ERROR (RETURN_NOT_FOUND when there is no work queue).
sub roadmap_queue_set
{
    my (@entries) = @_;
    my $file = AAPP::State::ledger_path('roadmap');
    my ( $rc, $lines ) = _read($file);
    if ( $rc != RETURN_OK ) {
        return $rc;
    }
    my @body = ('## 📋 Queued');
    foreach my $level (@QUEUE_LEVELS) {
        push @body, $QUEUE_HEADING{$level}, map { $_->[1] } grep { $_->[0] eq $level } @entries;
    }
    my ( @out, $in, $done );
    foreach my $line ( @{$lines} ) {
        if ( !$done && $line =~ /^## \S*\s*Queued\b/ ) {
            push @out, @body;
            ( $in, $done ) = ( 1, 1 );
            next;
        }
        if ( $in && $line =~ /^## / ) {
            push @out, '';
            $in = 0;
        }
        if ($in) {
            next;
        }
        push @out, $line;
    }
    if ( !$done ) {
        push @out, '', @body;
    }
    return _write( $file, \@out );
}

# Usage     : my $rc = roadmap_queue_add($n, $text, $level, $day)
# Purpose   : Queues #<n> at the end of a level (normal by default) with the queue date (today by
#             default); an issue already queued moves there with its own date.
# Returns   : RETURN_OK; RETURN_FAIL for an unknown level; what roadmap_queue_set returns.
sub roadmap_queue_add
{
    my ( $n, $text, $level, $day ) = @_;
    $level //= 'normal';
    if ( !exists $QUEUE_HEADING{$level} ) {
        return RETURN_FAIL;
    }
    my @entries = AAPP::State::roadmap_queue_entries();
    my $old     = AAPP::State::_queue_entry_of($n);
    my @kept    = grep { !defined $old || $_->[1] ne $old->[1] } @entries;
    my $line    = defined $old ? $old->[1] : sprintf( '- [ ] #%s -> %s (queued %s)', $n, $text, $day // today() );
    return roadmap_queue_set( @kept, [ $level, $line ] );
}

# Usage     : my $rc = roadmap_add_blocker($n, $text, $plan_id)
# Purpose   : Appends '- [ ] #<n> -> <text> (blocks <plan>)' to Plan Blockers, creating the section at
#             the top of the board (before the first '## ') when there is none.
# Returns   : RETURN_OK, or RETURN_ERROR (RETURN_NOT_FOUND when there is no work queue).
sub roadmap_add_blocker
{
    my ( $n, $text, $plan ) = @_;
    my $file = AAPP::State::ledger_path('roadmap');
    my ( $rc, $lines ) = _read($file);
    if ( $rc != RETURN_OK ) {
        return $rc;
    }
    my $entry = "- [ ] #$n -> $text (blocks $plan)";
    my @out;
    if ( grep { $_ =~ /^## \S*\s*Plan Blockers\b/ } @{$lines} ) {
        my ( $in, $done, @blank ) = ( 0, 0 );
        foreach my $line ( @{$lines} ) {
            if ( $in && $line =~ /^## / ) {
                push @out, $entry, @blank;
                ( $in, $done, @blank ) = ( 0, 1 );
            } elsif ( $in && $line =~ /^\s*$/ ) {
                push @blank, $line;
                next;
            } elsif ($in) {
                push @out, @blank;
                @blank = ();
            }
            if ( !$done && $line =~ /^## \S*\s*Plan Blockers\b/ ) {
                $in = 1;
            }
            push @out, $line;
        }
        if ( $in && !$done ) {
            push @out, $entry;
        }
        push @out, @blank;
    } else {
        my $done = 0;
        foreach my $line ( @{$lines} ) {
            if ( !$done && $line =~ /^## / ) {
                push @out, '## 🧱 Plan Blockers', $entry, '';
                $done = 1;
            }
            push @out, $line;
        }
        if ( !$done ) {
            push @out, '', '## 🧱 Plan Blockers', $entry;
        }
    }
    return _write( $file, \@out );
}

# Usage     : my $rc = roadmap_prune($n | 'resolved')
# Purpose   : Removes #<n>'s work-queue line, or every line marked resolved; an emptied board is valid.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub roadmap_prune
{
    my ($which) = @_;
    my $file = AAPP::State::ledger_path('roadmap');
    my ( $rc, $lines ) = _read($file);
    if ( $rc != RETURN_OK ) {
        return $rc == RETURN_ERROR ? RETURN_ERROR : RETURN_OK;
    }
    my $re = $which eq 'resolved' ? $RESOLVED_QL : qr/^\s*(?:[0-9]+\.|[-*]\s*\[[ xX]?\]|\*)\s*`?#\Q$which\E(?:[^0-9]|$)/;
    return _write( $file, [ grep { $_ !~ $re } @{$lines} ] );
}

# ------------------------------------------------------------------------------
# The issue-text store (description and notes, outside Git)
# ------------------------------------------------------------------------------

# Usage     : my $rc = issue_text_add($n, 'description'|'note', $text, $author)
# Purpose   : Appends a description or a dated, signed note of #<n> to the per-project store (directory
#             0700, file 0600); a text line that looks like one of the store's headings is indented.
# Returns   : RETURN_OK, or RETURN_ERROR when the store cannot be written.
sub issue_text_add
{
    my ( $n, $kind, $text, $author ) = @_;
    my $file = AAPP::State::issue_text_file();
    my $dir  = File::Basename::dirname($file);
    File::Path::make_path( $dir, { error => \my $err } );
    if ( !-d $dir || !chmod( 0700, $dir ) ) {
        return RETURN_ERROR;
    }
    my ( $rc, $lines ) = _read($file);
    if ( $rc == RETURN_ERROR ) {
        return RETURN_ERROR;
    }
    $lines = [] if $rc != RETURN_OK;
    my $head = $kind eq 'description' ? '### description' : '### note ' . today() . ' ' . ( $author // 'unknown' );
    push @{$lines}, "## #$n", $head, map { s/^(#{2,3} )/ $1/r } split( /\n/, $text // '', -1 );
    push @{$lines}, '';
    return _write( $file, $lines, 0600 );
}

# Usage     : my $rc = issue_text_rename($old, $new)
# Purpose   : The store's entries of #<old> become #<new>'s (an offline id given its real one).
# Returns   : RETURN_OK, or RETURN_ERROR.
sub issue_text_rename
{
    my ( $old, $new ) = @_;
    my $file = AAPP::State::issue_text_file();
    my ( $rc, $lines ) = _read($file);
    if ( $rc != RETURN_OK ) {
        return $rc == RETURN_ERROR ? RETURN_ERROR : RETURN_OK;
    }
    return _write( $file, [ map { $_ eq "## #$old" ? "## #$new" : $_ } @{$lines} ], 0600 );
}

# Usage     : my $rc = ledger_alias_add($temp, $real)
# Purpose   : Remembers on this machine that the offline id #<temp> is now #<real>.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub ledger_alias_add
{
    my ( $temp, $real ) = @_;
    my $common = AAPP::Paths::resolve()->{common_dir};
    if ( !defined $common ) {
        return RETURN_ERROR;
    }
    my $file = "$common/aapp_issue_aliases";
    my ( $rc, $lines ) = _read($file);
    if ( $rc == RETURN_ERROR ) {
        return RETURN_ERROR;
    }
    $lines = [] if $rc != RETURN_OK;
    push @{$lines}, "#$temp\t#$real";
    return _write( $file, $lines );
}

# ------------------------------------------------------------------------------
# The issue lock
# ------------------------------------------------------------------------------

# Usage     : forget_ledgers()
# Purpose   : After another aapp process wrote the ledgers, their next read here comes from disk.
# Returns   : RETURN_OK.
sub forget_ledgers
{
    foreach my $which (qw(issues archive roadmap)) {
        my $path = AAPP::State::ledger_path($which);
        AAPP::State::forget($path) if defined $path;
    }
    return RETURN_OK;
}

# Usage     : my $rc = issue_lock()
# Purpose   : Takes the `issue` lock, waiting up to aapp.issueFixWait minutes.
# Returns   : RETURN_OK, or what AAPP::Paths::lock_acquire returns after its [ ERROR ] line.
sub issue_lock
{
    my $minutes = AAPP::Config::get('aapp.issueFixWait') // '';
    if ( $minutes !~ /^[0-9]+$/ ) {
        $minutes = DEFAULT_ISSUE_FIX_WAIT;
    }
    return AAPP::Paths::lock_acquire( 'issue', $minutes * 60, 'issue' );
}

# Usage     : issue_unlock()
# Purpose   : Releases the `issue` lock.
# Returns   : RETURN_OK, or RETURN_ERROR outside a repository.
sub issue_unlock
{
    return AAPP::Paths::lock_release('issue');
}

# ------------------------------------------------------------------------------
# The offline worktree (.offline, orphan branch `offline`, never pushed)
# ------------------------------------------------------------------------------

# Usage     : my $mode = offline_mode()
# Purpose   : 'off' (aapp.offlineEnabled false: a failing provider refuses), 'only' (aapp.offlineOnly
#             true: the provider is not asked), else 'on' (asked first; a failure stages offline).
# Returns   : 'off', 'only' or 'on'.
sub offline_mode
{
    if ( ( AAPP::Config::get('aapp.offlineEnabled') // '' ) eq 'false' ) {
        return 'off';
    }
    if ( ( AAPP::Config::get('aapp.offlineOnly') // '' ) eq 'true' ) {
        return 'only';
    }
    return 'on';
}

# Usage     : my $rc = offline_mount($quiet)
# Purpose   : Creates or mounts the .offline worktree on orphan branch `offline`, with its ledgers and
#             outbox, and lists `.offline/` in info/exclude (no commit on any shared branch).
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub offline_mount
{
    my ($quiet) = @_;
    my $paths = AAPP::Paths::resolve();
    my $dir   = $paths->{offline_dir};
    if ( !defined $dir ) {
        AAPP::Logger::print_msg( 'ERROR', 'Not inside a Git repository.' );
        return RETURN_ERROR;
    }
    my $exclude = "$paths->{common_dir}/info/exclude";
    File::Path::make_path( File::Basename::dirname($exclude), { error => \my $err } );
    my ( $rc, $lines ) = _read($exclude);
    if ( $rc == RETURN_ERROR ) {
        return RETURN_ERROR;
    }
    if ( $rc != RETURN_OK || !grep { $_ eq '.offline/' } @{$lines} ) {
        open( my $fh, '>>', $exclude ) or return RETURN_ERROR;
        print {$fh} ".offline/\n";
        close($fh);
    }
    if ( -e "$dir/.git" ) {
        AAPP::Logger::print_msg( 'INFO', '.offline is already mounted.' ) if !$quiet;
    } elsif ( -e $dir ) {
        AAPP::Logger::print_msg( 'ERROR', "'$dir' exists and is not the offline worktree; move it away first." );
        return RETURN_FAIL;
    } else {
        if ( _offline_branch() != RETURN_OK ) {
            return RETURN_ERROR;
        }
        my ($added) = AAPP::Paths::git_capture( 'worktree', 'add', '-q', $dir, 'offline' );
        if ( !$added ) {
            AAPP::Logger::print_msg( 'ERROR', "Could not mount .offline on branch 'offline'." );
            return RETURN_ERROR;
        }
        AAPP::Logger::print_msg( 'NOTICE', "Mounted .offline on branch 'offline' (never pushed)." ) if !$quiet;
    }
    File::Path::make_path( "$dir/current", "$dir/done", { error => \my $dir_err } );
    if ( !-d "$dir/current" || !-d "$dir/done" ) {
        AAPP::Logger::print_msg( 'ERROR', "Could not create $dir/current and $dir/done." );
        return RETURN_ERROR;
    }
    {
        local @ENV{qw(AAPP_LEDGER_ISSUES AAPP_LEDGER_ARCHIVE AAPP_LEDGER_ROADMAP AAPP_LEDGER_OFFLINE)};
        AAPP::State::ledger_use_offline();
        if ( ledger_ensure_files() != RETURN_OK ) {
            return RETURN_ERROR;
        }
    }
    if ( !-f "$dir/outbox" ) {
        open( my $fh, '>', "$dir/outbox" ) or return RETURN_ERROR;
        close($fh);
    }
    offline_commit('chore: offline worktree');
    return RETURN_OK;
}

# Usage     : my $rc = _offline_branch()
# Purpose   : Creates the orphan branch `offline` (one empty commit) when it is missing.
# Returns   : RETURN_OK, or RETURN_ERROR when git fails.
sub _offline_branch
{
    my ($has) = AAPP::Paths::git_capture( 'show-ref', '--verify', '--quiet', 'refs/heads/offline' );
    if ($has) {
        return RETURN_OK;
    }
    my ( $t_ok, $tree ) = AAPP::Paths::git_capture( 'hash-object', '-t', 'tree', File::Spec->devnull );
    if ( !$t_ok ) {
        return RETURN_ERROR;
    }
    chomp $tree;
    my ( $c_ok, $commit ) = AAPP::Paths::git_capture( 'commit-tree', $tree, '-m', 'chore: initialize orphan offline branch' );
    if ( !$c_ok ) {
        return RETURN_ERROR;
    }
    chomp $commit;
    my ($b_ok) = AAPP::Paths::git_capture( 'branch', 'offline', $commit );
    return $b_ok ? RETURN_OK : RETURN_ERROR;
}

# Usage     : my $rc = offline_commit('outbox: close #12')
# Purpose   : Commits everything in the .offline worktree: its own history, an audit trail of what
#             was done offline. No hooks run there.
# Returns   : RETURN_OK (also when not mounted or nothing changed), or RETURN_ERROR.
sub offline_commit
{
    my ($subject) = @_;
    my $dir = AAPP::Paths::resolve()->{offline_dir};
    if ( !defined $dir || !-e "$dir/.git" ) {
        return RETURN_OK;
    }
    my ($added) = AAPP::Paths::git_capture( '-C', $dir, 'add', '-A' );
    if ( !$added ) {
        return RETURN_ERROR;
    }
    my ($same) = AAPP::Paths::git_capture( '-C', $dir, 'diff', '--cached', '--quiet' );
    if ($same) {
        return RETURN_OK;
    }
    my ($done) = AAPP::Paths::git_capture( '-C', $dir, '-c', 'commit.gpgsign=false', 'commit', '-q', '--no-verify', '-m', $subject );
    return $done ? RETURN_OK : RETURN_ERROR;
}

# Usage     : my $rc = offline_keep_closed_row('1001')
# Purpose   : Keeps an offline issue's active row in .offline/closed.rows before it leaves for the
#             offline archive, which holds no symptom: the tracker gets the whole issue at the sync.
# Returns   : RETURN_OK, or RETURN_ERROR when the file cannot be written.
sub offline_keep_closed_row
{
    my ($n) = @_;
    my $dir = AAPP::Paths::resolve()->{offline_dir};
    my $row = AAPP::State::ledger_row($n);
    if ( !defined $dir || !defined $row ) {
        return RETURN_OK;
    }
    open( my $fh, '>>:encoding(UTF-8)', "$dir/closed.rows" ) or return RETURN_ERROR;
    print {$fh} "$row\n";
    close($fh);
    return RETURN_OK;
}

# Usage     : my $rc = archive_add_row($row)
# Purpose   : Puts a row at the top of the main archive, padded to its header (an offline issue closed
#             before the sync, published under its real id).
# Returns   : RETURN_OK, or RETURN_ERROR.
sub archive_add_row
{
    my ($row) = @_;
    my $file = AAPP::State::ledger_path('archive');
    my ( $rc, $lines ) = _read($file);
    if ( $rc != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my ( @out, $done );
    foreach my $l ( @{$lines} ) {
        push @out, $l;
        if ( !$done && $l =~ $SEPARATOR ) {
            push @out, _pad_row( $lines, $row );
            $done = 1;
        }
    }
    return $done ? _write( $file, \@out ) : RETURN_ERROR;
}

# Usage     : my $rc = drop_matching_row($file, '1001')
# Purpose   : Removes #<n>'s row from a file of rows (the offline archive, closed.rows).
# Returns   : RETURN_OK, or RETURN_ERROR.
sub drop_matching_row
{
    my ( $file, $n ) = @_;
    my ( $rc, $lines ) = _read($file);
    if ( $rc != RETURN_OK ) {
        return $rc == RETURN_NOT_FOUND ? RETURN_OK : RETURN_ERROR;
    }
    my $re = AAPP::State::_row_regex($n);
    return _write( $file, [ grep { $_ !~ $re } @{$lines} ] );
}

# Usage     : my $rc = rewrite_id('1001', '57', @files)
# Purpose   : '#<old>' becomes '#<new>' wherever it stands as an id (not as the start of a longer one).
# Returns   : RETURN_OK.
sub rewrite_id
{
    my ( $old, $new, @files ) = @_;
    return rewrite_files( sub { $_[0] =~ s/#\Q$old\E(?=[^A-Za-z0-9-]|$)/#$new/gr }, @files );
}

# Usage     : my $rc = rewrite_files(sub { $_[0] =~ s/a/b/r }, @files)
# Purpose   : Applies a change to every line of the files given; a file the change leaves as it was is
#             not written.
# Returns   : RETURN_OK, or RETURN_ERROR when a file cannot be written.
sub rewrite_files
{
    my ( $change, @files ) = @_;
    foreach my $f ( grep { -f } @files ) {
        my ( $rc, $lines ) = _read($f);
        if ( $rc != RETURN_OK ) {
            next;
        }
        my @new = map { $change->($_) } @{$lines};
        if ( join( "\n", @new ) ne join( "\n", @{$lines} ) && _write( $f, \@new ) != RETURN_OK ) {
            return RETURN_ERROR;
        }
    }
    return RETURN_OK;
}

# Usage     : my $n = offline_next_issue_id()
# Purpose   : The next temporary issue number: one more than the highest offline id; for the first,
#             the highest id in the main ledgers plus aapp.offlineIdOffset, far from colleagues' ids.
# Returns   : The number.
sub offline_next_issue_id
{
    my @ids = sort { $b <=> $a } grep { /^[0-9]+$/ }
        ( AAPP::State::ledger_offline_ids('active'), AAPP::State::ledger_offline_ids('archive') );
    if (@ids) {
        return $ids[0] + 1;
    }
    my $root = File::Basename::dirname( AAPP::Paths::resolve()->{offline_dir} );
    my ( $rc, $seed ) = AAPP::State::seed_issue_id("$root/.plans");
    if ( $rc != RETURN_OK ) {
        $seed = 1;
    }
    return $seed - 1 + _offline_offset();
}

# Usage     : my $n = offline_next_plan_id()
# Purpose   : The next temporary plan number, by the same rule: one more than the highest staged
#             plan; for the first, the highest known plan number plus aapp.offlineIdOffset.
# Returns   : The number.
sub offline_next_plan_id
{
    my $dir  = AAPP::Paths::resolve()->{offline_dir};
    my @here = sort { $b <=> $a } _plan_numbers("$dir/current");
    if (@here) {
        return $here[0] + 1;
    }
    my $root  = File::Basename::dirname($dir);
    my @known = sort { $b <=> $a } map { _plan_numbers("$root/.plans/$_") } qw(current done aborted);
    my $known = $known[0] // 0;
    my $counter = AAPP::Config::get('aapp.planId') // '';
    if ( $counter !~ /^[0-9]+$/ ) {
        $counter = 1;
    }
    if ( $known < $counter - 1 ) {
        $known = $counter - 1;
    }
    return $known + _offline_offset();
}

# Usage     : my $offset = _offline_offset()
# Purpose   : aapp.offlineIdOffset, or its default.
# Returns   : The number.
sub _offline_offset
{
    my $offset = AAPP::Config::get('aapp.offlineIdOffset') // '';
    return $offset =~ /^[0-9]+$/ ? $offset : DEFAULT_OFFLINE_ID_OFFSET;
}

# Usage     : my @n = _plan_numbers($dir)
# Purpose   : The numbers of the plan files (P<n>-<slug>.md) in one directory.
# Returns   : List of numbers.
sub _plan_numbers
{
    my ($dir) = @_;
    opendir( my $dh, $dir ) or return ();
    my @n = map { /^P([0-9]+)-/ ? $1 : () } readdir($dh);
    closedir($dh);
    return @n;
}

# Usage     : my $rc = enter_offline('1001')
# Purpose   : For an issue staged offline (and not in the main ledgers), points the ledger functions
#             at the offline ledgers for the rest of this command.
# Returns   : RETURN_OK, or RETURN_ERROR outside a repository.
sub enter_offline
{
    my ($n) = @_;
    if ( $ENV{AAPP_LEDGER_OFFLINE} || !staged_offline_only($n) ) {
        return RETURN_OK;
    }
    return AAPP::State::ledger_use_offline();
}

# Usage     : if ( staged_offline_only('1001') ) { ... }
# Purpose   : Tells whether #<n> is staged offline and not held by the main ledgers.
# Returns   : 1 or 0.
sub staged_offline_only
{
    my ($n) = @_;
    if ( !defined AAPP::State::ledger_in_offline($n) ) {
        return 0;
    }
    local $ENV{AAPP_LEDGER_OFFLINE} = 1;
    return defined AAPP::State::ledger_locate($n) ? 0 : 1;
}

# ------------------------------------------------------------------------------
# The provider bridge (the team's aapp-issue-tracker plugin)
# ------------------------------------------------------------------------------

# Usage     : my $entry = provider_entry()
# Purpose   : The aapp-issue-tracker plugin's entry point in this checkout.
# Returns   : The path, or undef when none is installed (or it is muted).
sub provider_entry
{
    my $root = AAPP::Paths::resolve()->{root};
    if ( !defined $root ) {
        return;
    }
    my $pdir = "$root/.agents/skills/$TRACKER";
    if ( !-d $pdir ) {
        return;
    }
    return AAPP::HookDispatcher::resolve_plugin_entrypoint( $pdir, $TRACKER );
}

# Usage     : my $rc = issue_provider('close', $members, AAPP_ISSUE_ID => '#12')
# Purpose   : Sends event `issue.<step>` with data {<members>} to the provider, the only place that
#             does; %env goes to the plugin. Offline mode 'only' (or 'on' after a failure): a `log`
#             is for the caller to stage, another step for a known issue goes to .offline/outbox.
#             An issue staged offline (offline ledgers in use) is not sent. Fills $PROVIDER_SEEN and %LAST.
# Returns   : RETURN_OK without a provider, for ok and declined, and for a step kept in the outbox;
#             ISSUE_GO_OFFLINE for a `log` to stage; RETURN_FAIL when the provider failed.
sub issue_provider
{
    my ( $step, $members, %env ) = @_;
    provider_drop();
    $PROVIDER_SEEN = 0;
    my $entry = provider_entry();
    if ( !defined $entry || $ENV{AAPP_LEDGER_OFFLINE} ) {
        return RETURN_OK;
    }
    my $mode = offline_mode();
    my $id   = $env{AAPP_ISSUE_ID} // '';
    if ( $mode eq 'only' && !$FLUSHING ) {
        if ( $step eq 'log' ) {
            return ISSUE_GO_OFFLINE;
        }
        if ( !$READ_STEPS{$step} ) {
            outbox_add( $step, $id, $members );
        }
        return RETURN_OK;
    }
    $PROVIDER_SEEN = 1;
    my $root = AAPP::Paths::resolve()->{root};
    my ( $rc, $res ) = quietly( 0, sub {
        AAPP::HookDispatcher::plugin_step( $entry, $root, $step, "issue.$step", '{' . ( $members // '' ) . '}', %env );
    } );
    %LAST = (
        status     => $res->{status}  // '',
        message    => $res->{message} // '',
        handled    => $res->{handled} // '',
        response   => ref( $res->{response} ) eq 'HASH' ? $res->{response} : {},
        list_lines => $res->{list_lines} // [],
        do_file    => $res->{do_file} // '',
    );
    if ( $rc == 0 ) {
        return RETURN_OK;
    }
    if ( $mode eq 'on' && !$FLUSHING && !$READ_STEPS{$step} ) {
        if ( $step eq 'log' ) {
            return ISSUE_GO_OFFLINE;
        }
        my $what = $id ne '' ? $id : 'the issue';
        my $why  = $LAST{message} ne '' ? $LAST{message} : 'no answer';
        AAPP::Logger::print_msg( 'WARN', "$TRACKER failed on $step for $what ($why); the step is kept in .offline/outbox and sent first at the next sync." );
        outbox_add( $step, $id, $members );
        $PROVIDER_SEEN = 0;
        return RETURN_OK;
    }
    return RETURN_FAIL;
}

# Usage     : if ( provider_handled('notes') ) { ... }
# Purpose   : Tells whether the last step's provider took care of <part>; the rest is the kit's to do.
# Returns   : 1 or 0.
sub provider_handled
{
    my ($part) = @_;
    if ( !$PROVIDER_SEEN || ( $LAST{status} // '' ) ne 'ok' ) {
        return 0;
    }
    return AAPP::HookDispatcher::plugin_handled( $part, $LAST{handled} );
}

# Usage     : provider_run_do()
# Purpose   : Runs the last step's `do` list, after the word's own work.
# Returns   : RETURN_OK.
sub provider_run_do
{
    my $do_file = $LAST{do_file} // '';
    $LAST{do_file} = '';
    if ( $do_file ne '' ) {
        AAPP::HookDispatcher::plugin_run_do( 'issue', $TRACKER, $do_file, AAPP::Paths::resolve()->{root} );
        forget_ledgers();
    }
    return RETURN_OK;
}

# Usage     : provider_drop()
# Purpose   : Forgets the last step's answer, removing a `do` list nobody ran.
# Returns   : RETURN_OK.
sub provider_drop
{
    if ( ( $LAST{do_file} // '' ) ne '' ) {
        unlink( $LAST{do_file} );
    }
    %LAST = ();
    return RETURN_OK;
}

# Usage     : my @r = quietly($with_stdout, sub { ... })
# Purpose   : Runs the code with STDERR (and STDOUT when asked) sent to the null device, for the child
#             processes too; the handles and their layers are put back afterwards.
# Returns   : What the code returns.
sub quietly
{
    my ( $with_stdout, $code ) = @_;
    my @handles = ( \*STDERR, $with_stdout ? \*STDOUT : () );
    my @saved;
    foreach my $h (@handles) {
        my $utf8 = grep { $_ eq 'utf8' } PerlIO::get_layers($h);
        open( my $copy, '>&', $h ) or return $code->();
        push @saved, [ $h, $copy, $utf8 ];
        open( $h, '>', File::Spec->devnull );
    }
    my @r = eval { $code->() };
    my $err = $@;
    foreach my $s (@saved) {
        my ( $h, $copy, $utf8 ) = @{$s};
        open( $h, '>&', $copy );
        binmode( $h, ':utf8' ) if $utf8;
    }
    die $err if $err;
    return @r;
}

# Usage     : my $rc = outbox_add('close', '#12', $members)
# Purpose   : Keeps a step for an issue the tracker knows, which could not be sent, as one line of
#             .offline/outbox (in order), mounting the worktree when needed.
# Returns   : RETURN_OK.
sub outbox_add
{
    my ( $step, $id, $members ) = @_;
    if ( !defined $id || $id eq '' || offline_mount('quiet') != RETURN_OK ) {
        return RETURN_OK;
    }
    my $n    = $id =~ s/^#//r;
    my $flat = ( $members // '' ) =~ tr/\n\t/  /r;
    my $dir  = AAPP::Paths::resolve()->{offline_dir};
    open( my $fh, '>>:encoding(UTF-8)', "$dir/outbox" ) or return RETURN_OK;
    print {$fh} "$step\t$n\t$flat\n";
    close($fh);
    offline_commit("outbox: $step #$n");
    return RETURN_OK;
}

# Usage     : my $rc = outbox_flush()
# Purpose   : Sends the outbox, oldest first; a line the provider accepts is removed. Stops sending
#             at the first it cannot: the order is kept.
# Returns   : RETURN_OK when the outbox is empty; RETURN_FAIL while a line remains.
sub outbox_flush
{
    if ( !AAPP::State::offline_mounted() ) {
        return RETURN_OK;
    }
    my $file = AAPP::Paths::resolve()->{offline_dir} . '/outbox';
    my ( $rc, $lines ) = _read($file);
    if ( $rc != RETURN_OK ) {
        return RETURN_OK;
    }
    my @left;
    foreach my $line ( @{$lines} ) {
        my ( $step, $n, $members ) = split( /\t/, $line, 3 );
        if ( !defined $step || $step eq '' ) {
            next;
        }
        $members //= '';
        if ( !@left ) {
            local $FLUSHING = 1;
            if ( issue_provider( $step, $members, AAPP_ISSUE_ID => "#$n" ) == RETURN_OK && $PROVIDER_SEEN ) {
                provider_drop();
                next;
            }
        }
        push @left, "$step\t$n\t$members";
    }
    open( my $fh, '>:encoding(UTF-8)', $file ) or return RETURN_FAIL;
    print {$fh} map { "$_\n" } @left;
    close($fh);
    offline_commit('outbox: sent what could be sent');
    return @left ? RETURN_FAIL : RETURN_OK;
}

# ------------------------------------------------------------------------------
# One record: the ledgers, or a tracker that lists the issues
# ------------------------------------------------------------------------------

# Usage     : my $rc = issue_sync($force, $confirm)
# Purpose   : Brings the ledgers up to date from a provider that lists issues. `aapp issue list` always
#             asks ($force); `aapp status` at most once per aapp.issueSyncWindow minutes, and only once
#             the tracker keeps the record. The outbox goes first; while any of it remains, nothing is
#             read. A failed sync changes nothing. Inside a plugin step nothing is asked or written.
# Returns   : RETURN_OK; RETURN_FAIL only when the switch to a tracker-kept record was refused.
sub issue_sync
{
    my ( $force, $confirm ) = @_;
    if ( ( $ENV{AAPP_PLUGIN_STEP} // '' ) ne '' || !defined provider_entry() ) {
        return RETURN_OK;
    }
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return RETURN_OK;
    }
    if ( outbox_flush() != RETURN_OK ) {
        AAPP::Logger::print_msg( 'WARN', "Steps wait in .offline/outbox for $TRACKER; the issues below are the last ones brought here." );
        return RETURN_OK;
    }
    my $external = AAPP::State::ledger_record_external();
    if ( !$force && !$external ) {
        return RETURN_OK;
    }
    my $stamp = AAPP::State::state_file('aapp_issue_sync');
    if ( !defined $stamp ) {
        return RETURN_OK;
    }
    my ( $s_rc, $s_lines ) = _read($stamp);
    my ( $last, $since ) = $s_rc == RETURN_OK ? @{$s_lines}[ 0, 1 ] : ( 0, '' );
    $last  = 0  if !defined $last || $last !~ /^[0-9]+$/;
    $since = '' if !defined $since;
    my $now    = time();
    my $window = _setting( 'aapp.issueSyncWindow', DEFAULT_ISSUE_SYNC_WINDOW );
    if ( !$force && $now - $last < $window * 60 ) {
        return RETURN_OK;
    }
    _write( $stamp, [ $now, $since ] );
    my $limit = _setting( 'aapp.issueCacheMax', DEFAULT_ISSUE_CACHE_MAX );
    my @ids   = $external ? dependent_ids($plans) : map {"#$_"} AAPP::State::ledger_ids('active');
    my $ask   = '"open": true, "limit": ' . $limit . ', "since": ' . AAPP::JSON::json_str($since)
        . ', "ids": [' . join( ', ', map { AAPP::JSON::json_str($_) } @ids ) . ']';
    if ( issue_provider( 'list', $ask ) != RETURN_OK ) {
        my $why = ( $LAST{message} // '' ) ne '' ? $LAST{message} : 'no answer';
        AAPP::Logger::print_msg( 'WARN', "$TRACKER failed on list ($why); the issues below are the last ones brought here." );
        return RETURN_OK;
    }
    if ( !provider_handled('list') ) {
        provider_run_do();
        return RETURN_OK;
    }
    my @listed;
    foreach my $line ( @{ $LAST{list_lines} // [] } ) {
        my ( $d_rc, $obj ) = AAPP::JSON::decode($line);
        if ( $d_rc == RETURN_OK && ref($obj) eq 'HASH' ) {
            push @listed, $obj;
        }
    }
    if ( !$external ) {
        my @returned = grep {defined} map { _listed_id($_) } @listed;
        if ( _record_switch( $plans, \@returned, $confirm ) != RETURN_OK ) {
            provider_drop();
            return RETURN_FAIL;
        }
        @ids = dependent_ids($plans);
    }
    if ( ledger_ensure_files() != RETURN_OK ) {
        provider_drop();
        return RETURN_OK;
    }
    _sync_apply( $plans, \@listed, \@ids, $limit );
    _write( $stamp, [ $now, AAPP::JSON::utc_now() ] );
    provider_run_do();
    issue_unblock_landed('quiet');
    return RETURN_OK;
}

# Usage     : my $n = _setting('aapp.issueSyncWindow', 15)
# Purpose   : A whole-number setting, or its default when unset or not a number.
# Returns   : The number.
sub _setting
{
    my ( $key, $default ) = @_;
    my $v = AAPP::Config::get($key) // '';
    return $v =~ /^[0-9]+$/ ? $v : $default;
}

# Usage     : my $v = _field($obj, 'status')
# Purpose   : A top-level string, number or boolean of a listed issue, as text (booleans 'true'/'false').
# Returns   : The text, or undef when absent or nested.
sub _field
{
    my ( $obj, $key ) = @_;
    my $v = $obj->{$key};
    if ( !defined $v ) {
        return;
    }
    if ( ref($v) eq 'AAPP::JSON::Boolean' ) {
        return "$v";
    }
    return ref($v) ? undef : $v;
}

# Usage     : my $id = _listed_id($obj)
# Purpose   : A listed issue's id as written ('#<body>'); a missing or malformed id is skipped silently.
# Returns   : The id, or undef.
sub _listed_id
{
    my ($obj) = @_;
    my $id = _field( $obj, 'id' );
    if ( !defined $id || !AAPP::State::issue_id_valid($id) ) {
        return;
    }
    return AAPP::State::issue_id_normalize($id);
}

# Usage     : my @ids = dependent_ids($plans_dir)
# Purpose   : The issues this repository depends on: named in a plan's Blocked On, Also Closes or
#             Target Issue, or with an open fix.
# Returns   : List of ids ('#<n>'), each once.
sub dependent_ids
{
    my ($plans) = @_;
    my ( @ids, %seen );
    foreach my $pf ( _current_plans($plans) ) {
        my $base = File::Basename::basename($pf);
        if ( $base =~ /^fix-/ ) {
            push @ids, AAPP::State::issue_fix_id($pf);
            next;
        }
        push @ids, plan_blocked_ids($pf);
        push @ids, AAPP::State::issue_id_refs( AAPP::State::plan_field( $pf, 'Also Closes' ) // '' );
        my $t = AAPP::State::issue_id_at_start( AAPP::State::plan_field( $pf, 'Target Issue / Milestone' ) // '' );
        push @ids, "#$t" if defined $t;
    }
    return grep { defined && $_ ne '' && !$seen{$_}++ } @ids;
}

# Usage     : my $rc = _record_switch($plans_dir, \@returned_ids, $confirm)
# Purpose   : The first listing from a provider that keeps the record: one commit stops tracking the
#             three ledgers and ignores them (the files stay). Refused while an open row is unknown to the
#             tracker, and without a confirmation.
# Returns   : RETURN_OK; RETURN_FAIL after the reason.
sub _record_switch
{
    my ( $plans, $returned, $confirm ) = @_;
    my %known   = map { $_ => 1 } @{$returned};
    my @unknown = map {"#$_"} grep { !$known{"#$_"} } AAPP::State::ledger_ids('active');
    if (@unknown) {
        AAPP::Logger::print_msg( 'ERROR', "$TRACKER lists the issues, but does not know these open ones: @unknown. "
            . "Log them on the tracker or close them here first; then 'aapp issue list' lets the tracker keep the record." );
        return RETURN_FAIL;
    }
    AAPP::Logger::print_msg( 'INFO', "$TRACKER lists the issues: the tracker becomes their one record. One commit stops tracking "
        . 'ISSUES.md, issues_road_map.md and done/000-issues-archive.md in .plans and ignores them. The files stay, are brought '
        . 'up to date from the tracker, and are never committed or pushed again; their history stays in Git.' );
    if ( !$confirm ) {
        if ( !-t STDIN ) {
            AAPP::Logger::print_msg( 'ERROR', "This needs a confirmation: answer the prompt on a terminal, or run 'aapp issue list confirm'. Nothing changed." );
            return RETURN_FAIL;
        }
        print STDOUT 'Let the tracker keep the record? [y/N] ';
        my $ans = <STDIN> // '';
        if ( $ans !~ /^[yY]\s*$/ ) {
            print STDOUT "Nothing changed.\n";
            return RETURN_FAIL;
        }
    }
    my ($clean) = AAPP::Paths::git_capture( '-C', $plans, 'diff', '--cached', '--quiet' );
    if ( !$clean ) {
        AAPP::Logger::print_msg( 'ERROR', '.plans has other staged changes; commit them first. Nothing changed.' );
        return RETURN_FAIL;
    }
    my @rels = map { AAPP::State::ledger_rel($_) } qw(issues roadmap archive);
    my ( $i_rc, $ignore ) = _read("$plans/.gitignore");
    $ignore = [] if $i_rc != RETURN_OK;
    foreach my $rel (@rels) {
        my ($tracked) = AAPP::Paths::git_capture( '-C', $plans, 'ls-files', '--error-unmatch', $rel );
        if ( $tracked && !( AAPP::Paths::git_capture( '-C', $plans, 'rm', '-q', '--cached', '--', $rel ) )[0] ) {
            return RETURN_FAIL;
        }
        push @{$ignore}, "/$rel" if !grep { $_ eq "/$rel" } @{$ignore};
    }
    if ( _write( "$plans/.gitignore", $ignore ) != RETURN_OK || !( AAPP::Paths::git_capture( '-C', $plans, 'add', '--', '.gitignore' ) )[0] ) {
        return RETURN_FAIL;
    }
    my $msg = File::Temp->new();
    print {$msg} "issue(record): the tracker keeps the issues\n";
    close($msg);
    my $identity = AAPP::Attribution::resolve_ai_identity( $ENV{AAPP_AGENT_NAME}, $ENV{AAPP_AGENT_VENDOR}, $ENV{AAPP_AGENT_MODEL} );
    if ( AAPP::Attribution::attribution_decorate( $msg->filename, $identity ) != 0 ) {
        return RETURN_FAIL;
    }
    my ($committed) = AAPP::Paths::git_capture( '-C', $plans, 'commit', '-q', '-F', $msg->filename );
    if ( !$committed ) {
        AAPP::Paths::git_capture( '-C', $plans, 'reset', '-q', '--', '.gitignore', @rels );
        AAPP::Logger::print_msg( 'ERROR', "The commit that hands the record to the tracker failed; check 'git -C .plans status'." );
        return RETURN_FAIL;
    }
    AAPP::Logger::print_msg( 'NOTICE', 'The tracker keeps the record; the ledgers in .plans are no longer tracked.' );
    return RETURN_OK;
}

# Usage     : _sync_apply($plans_dir, \@listed, \@ids, $limit)
# Purpose   : The tracker's listing into the ledgers, row by row, never rewritten whole: a returned issue
#             is added or updated by id; one reported closed moves to the archive; the issues asked by id
#             stay whatever the limit; of the others at most $limit stay. Plan links and Planned come
#             from the plans.
# Returns   : RETURN_OK.
sub _sync_apply
{
    my ( $plans, $listed, $ids, $limit ) = @_;
    my %asked = map { $_ => 1 } @{$ids};
    my ( %returned, @queue );
    my ( $kept, $over ) = ( 0, 0 );
    foreach my $obj ( @{$listed} ) {
        my $n = _listed_id($obj);
        if ( !defined $n ) {
            next;
        }
        $n =~ s/^#//;
        my $st = _field( $obj, 'status' ) // 'open';
        if ( $st =~ /^(?:closed|resolved|done)$/i ) {
            if ( ( AAPP::State::ledger_locate($n) // '' ) eq 'active' ) {
                quietly( 1, sub { ledger_archive_row( $n, _field( $obj, 'commit' ) // 'tracker', _field( $obj, 'summary' ) // 'Closed on the tracker' ) } );
                if ( -f "$plans/current/" . AAPP::State::issue_fix_name($n) ) {
                    AAPP::Logger::print_msg( 'INFO', "#$n was closed on the tracker while its fix is open here; drop the fix with 'aapp issue fix $n abort'." );
                }
            }
            next;
        }
        if ( !$asked{"#$n"} ) {
            if ( $kept >= $limit ) {
                $over = 1;
                next;
            }
            $kept++;
        }
        $returned{"#$n"} = 1;
        if ( ( _field( $obj, 'queued' ) // '' ) eq 'true' ) {
            my $lv = _field( $obj, 'priority' ) // 'normal';
            $lv = 'normal' if !grep { $_ eq $lv } @QUEUE_LEVELS;
            my $at = ( _field( $obj, 'queued_at' ) // today() ) =~ s/T.*//r;
            push @queue, [ $lv, "- [ ] #$n -> " . ( _field( $obj, 'symptom' ) // "#$n" ) . " (queued $at)" ];
        }
        local $LAST{response} = $obj;
        issue_meta_from_answer($n);
        my @new = map { _field( $obj, $_ ) // '' } qw(sev type date location symptom);
        @new[ 0, 1 ] = map { $_ ne '' ? '`' . tr/`//dr . '`' : '' } @new[ 0, 1 ];
        $new[4] =~ s/\|/\\|/g;
        my $branch = _field( $obj, 'branch' ) // AAPP::State::ledger_branch($n) // '';
        my $where  = AAPP::State::ledger_locate($n) // '';
        if ( $where eq 'archive' ) {
            next;
        }
        if ( $where eq 'active' ) {
            my ($row) = grep { $_->[0] eq "#$n" } AAPP::State::ledger_rows();
            my @cur = ( @{$row}[ 1 .. 5 ], AAPP::State::ledger_branch($n) // '' );
            if ( join( "\t", @cur ) eq join( "\t", @new, $branch ) ) {
                next;
            }
            my $link   = AAPP::State::ledger_cell( $n, 'link' )   // '';
            my $status = AAPP::State::ledger_cell( $n, 'status' ) // '';
            if ( ledger_replace_row( $n, "| #$n | " . join( ' | ', @new ) . " | $link | $status |" ) != RETURN_OK ) {
                next;
            }
        } elsif ( ledger_add_row( "| #$n | " . join( ' | ', @new ) . ' |  | ' . AAPP::Config::issue_status_render('incubated') . ' |' ) != RETURN_OK ) {
            next;
        }
        ledger_set_cell( $n, 'branch', issue_branch_cell($branch) );
    }
    if ( roadmap_queue_set(@queue) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'WARN', 'Could not bring 📋 Queued up to date from the tracker.' );
    }
    my @active = AAPP::State::ledger_ids('active');
    my $count  = grep { !$asked{"#$_"} } @active;
    foreach my $n ( reverse @active ) {
        if ( $count <= $limit ) {
            last;
        }
        if ( $asked{"#$n"} || $returned{"#$n"} ) {
            next;
        }
        ledger_drop_row($n);
        $count--;
    }
    foreach my $pf ( grep { File::Basename::basename($_) !~ /^fix-/ } _current_plans($plans) ) {
        my $t = AAPP::State::issue_id_at_start( AAPP::State::plan_field( $pf, 'Target Issue / Milestone' ) // '' );
        if ( !defined $t || ( AAPP::State::ledger_locate($t) // '' ) ne 'active' ) {
            next;
        }
        my $pid  = ( AAPP::State::plan_field( $pf, 'Plan ID' ) // '' ) =~ s/\s.*//r;
        my $link = "[$pid](current/" . File::Basename::basename($pf) . ')';
        if ( ( AAPP::State::ledger_cell( $t, 'link' ) // '' ) ne $link ) {
            ledger_set_cell( $t, 'link', $link );
        }
        if ( ( AAPP::State::ledger_cell( $t, 'status' ) // '' ) !~ /Planned/ ) {
            ledger_set_cell( $t, 'status', AAPP::Config::issue_status_render('planned') );
        }
    }
    if ($over) {
        AAPP::Logger::print_msg( 'INFO', "The tracker listed more open issues than aapp.issueCacheMax ($limit); the rest are not kept here. Narrow the provider's filter, or raise the limit." );
    }
    return RETURN_OK;
}

# ------------------------------------------------------------------------------
# Payloads and steps
# ------------------------------------------------------------------------------

# Usage     : my $members = issue_payload('12')
# Purpose   : The members of #<n>'s payload from its active row: id, sev, type, date, location,
#             symptom, link, status, and branch when the row names one.
# Returns   : The JSON members (no braces), or undef when the row is not active.
sub issue_payload
{
    my ($n) = @_;
    my ($row) = grep { $_->[0] eq "#$n" } AAPP::State::ledger_rows();
    if ( !defined $row ) {
        return;
    }
    return issue_members( "#$n", @{$row}[ 1 .. 7 ], AAPP::State::ledger_branch($n) );
}

# Usage     : my $m = issue_members($id, $sev, $type, $date, $location, $symptom, $link, $status, $branch)
# Purpose   : An issue's payload members; backticks leave sev, type and status; no id when $id is
#             empty, no branch when $branch is.
# Returns   : The JSON members (no braces).
sub issue_members
{
    my ( $id, $sev, $type, $date, $location, $symptom, $link, $status, $branch ) = @_;
    my @m;
    if ( defined $id && $id ne '' ) {
        push @m, '"id": ' . AAPP::JSON::json_str($id);
    }
    push @m, '"sev": ' . AAPP::JSON::json_str( ( $sev // '' ) =~ tr/`//dr ),
        '"type": ' . AAPP::JSON::json_str( ( $type // '' ) =~ tr/`//dr ),
        '"date": ' . AAPP::JSON::json_str($date),
        '"location": ' . AAPP::JSON::json_str($location),
        '"symptom": ' . AAPP::JSON::json_str($symptom),
        '"link": ' . AAPP::JSON::json_str($link),
        '"status": ' . AAPP::JSON::json_str( ( $status // '' ) =~ tr/`//dr );
    if ( defined $branch && $branch ne '' ) {
        push @m, '"branch": ' . AAPP::JSON::json_str($branch);
    }
    return join( ', ', @m );
}

# Usage     : my $rc = issue_step('fix', '12', $members)
# Purpose   : A step the kit has already done locally: a failing provider only warns; its `do` list
#             runs afterwards.
# Returns   : RETURN_OK.
sub issue_step
{
    my ( $step, $n, $members ) = @_;
    if ( issue_provider( $step, $members, AAPP_ISSUE_ID => "#$n" ) != RETURN_OK ) {
        _warn_done_here( $step, $n );
        return RETURN_OK;
    }
    if ($PROVIDER_SEEN) {
        provider_run_do();
    }
    return RETURN_OK;
}

# Usage     : _warn_done_here('refine', '12')
# Purpose   : The one warning for a provider that failed on a step the kit has done.
# Returns   : 1
sub _warn_done_here
{
    my ( $step, $n ) = @_;
    my $why = ( $LAST{message} // '' ) ne '' ? $LAST{message} : 'no answer';
    return AAPP::Logger::print_msg( 'WARN', "$TRACKER failed on $step for #$n ($why); done here. Delivery is the plugin's responsibility." );
}

# Usage     : my $rc = issue_send_refine('12', $extra_members)
# Purpose   : The `refine` step for a row that changed: the row as it now is, plus any members given.
# Returns   : RETURN_OK.
sub issue_send_refine
{
    my ( $n, $extra ) = @_;
    my $m = issue_payload($n);
    if ( !defined $m ) {
        return RETURN_OK;
    }
    return issue_step( 'refine', $n, defined $extra && $extra ne '' ? "$m, $extra" : $m );
}

# Usage     : my $rc = issue_refine_step('12', @notes)
# Purpose   : The `refine` step of a refine of an issue: the row with the notes just added (dated,
#             signed). A note the provider did not take (`notes` not handled) is kept in the store; so
#             are all of them without a provider, on a failure, or for an issue staged offline.
# Returns   : RETURN_OK.
sub issue_refine_step
{
    my ( $n, @notes ) = @_;
    if ( staged_offline_only($n) ) {
        keep_text( $n, 'note', $_ ) foreach @notes;
        return RETURN_OK;
    }
    my $issue = issue_payload($n) // '"id": ' . AAPP::JSON::json_str("#$n");
    if (@notes) {
        my $stamp = today() . ' ' . issue_author();
        $issue .= ', "notes": [' . join( ', ', map { AAPP::JSON::json_str("$stamp: $_") } @notes ) . ']';
    }
    my $taken = 0;
    if ( issue_provider( 'refine', $issue, AAPP_ISSUE_ID => "#$n" ) != RETURN_OK ) {
        _warn_done_here( 'refine', $n );
    } elsif ($PROVIDER_SEEN) {
        $taken = provider_handled('notes');
    }
    if ( !$taken ) {
        keep_text( $n, 'note', $_ ) foreach @notes;
    }
    if ($PROVIDER_SEEN) {
        provider_run_do();
    }
    return RETURN_OK;
}

# Usage     : my $rc = issue_notify_close('12', $sha, $summary, 'P-7', $members)
# Purpose   : The `issue.close` hand-off after the local close ($members: the issue as it was just
#             before), then its `do` list and the post-issue hook. The local archive is authoritative:
#             a failing provider only warns.
# Returns   : RETURN_OK.
sub issue_notify_close
{
    my ( $n, $sha, $summary, $plan, $issue ) = @_;
    if ( !defined $issue || $issue eq '' ) {
        $issue = '"id": ' . AAPP::JSON::json_str("#$n");
    }
    my $members = "$issue, \"commit\": " . AAPP::JSON::json_str($sha) . ', "summary": ' . AAPP::JSON::json_str($summary)
        . ', "plan": ' . AAPP::JSON::json_strn($plan);
    my $rc = issue_provider( 'close', $members, AAPP_ISSUE_ID => "#$n", AAPP_COMMIT_SHA => $sha, AAPP_SUMMARY => $summary );
    if ( $rc == RETURN_OK ) {
        if ($PROVIDER_SEEN) {
            my $status = $LAST{response}{status} // 'accepted';
            AAPP::Logger::print_msg( 'NOTICE', "#$n handed to $TRACKER: $status" );
        }
    } else {
        my $why = $LAST{response}{error} // ( ( $LAST{message} // '' ) ne '' ? $LAST{message} : 'no error text' );
        AAPP::Logger::print_msg( 'WARN', "#$n closed locally; $TRACKER failed ($why). Delivery is the plugin's responsibility." );
    }
    provider_run_do();
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "close", "issue_id": '
        . AAPP::JSON::json_str("#$n") . ', "commit_sha": ' . AAPP::JSON::json_str($sha) . ', "summary": ' . AAPP::JSON::json_str($summary) . '}' );
    return RETURN_OK;
}

# ------------------------------------------------------------------------------
# Description and notes
# ------------------------------------------------------------------------------

# Usage     : my $name = issue_author()
# Purpose   : Who a note is signed by: the agent's name, else git's user.name.
# Returns   : The name, or 'unknown'.
sub issue_author
{
    my $name = $ENV{AAPP_AGENT_NAME} // '';
    if ( $name eq '' ) {
        my ( $ok, $out ) = AAPP::Paths::git_capture( 'config', '--get', 'user.name' );
        $name = $ok ? $out =~ s/\s+\z//r : '';
    }
    return $name ne '' ? $name : 'unknown';
}

# Usage     : my $rc = keep_text('12', 'description'|'note', $text)
# Purpose   : Into the kit's store, signed; says so in one line when the store cannot be written.
# Returns   : RETURN_OK.
sub keep_text
{
    my ( $n, $kind, $text ) = @_;
    if ( issue_text_add( $n, $kind, $text, issue_author() ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'WARN', "#${n}'s $kind could not be kept: the store (" . AAPP::State::issue_text_file() . ') is not writable here.' );
    }
    return RETURN_OK;
}

# Usage     : my ($rc, $shown) = filter_note('12', $text)
# Purpose   : The team's aapp-issue-note-filter plugin, text in, text out, on what is about to be
#             shown; the stored text is never touched. Without the plugin, or when it declines, the
#             text is shown unchanged. A filter that fails never lets unfiltered text through.
# Returns   : (RETURN_OK, $shown) ($shown may be empty); (RETURN_FAIL) after a line saying the text is withheld.
sub filter_note
{
    my ( $n, $text ) = @_;
    my $root = AAPP::Paths::resolve()->{root};
    if ( !defined $root || !-d "$root/.agents/skills/$NOTE_FILTER" ) {
        return ( RETURN_OK, $text );
    }
    my $entry = AAPP::HookDispatcher::resolve_plugin_entrypoint( "$root/.agents/skills/$NOTE_FILTER", $NOTE_FILTER );
    if ( !defined $entry ) {
        return ( RETURN_OK, $text );
    }
    my $issue = issue_payload($n) // '"id": ' . AAPP::JSON::json_str("#$n");
    my ( $rc, $res ) = quietly( 1, sub {
        AAPP::HookDispatcher::plugin_step( $entry, $root, 'note-show', 'issue.note-show',
            "{$issue, \"note\": " . AAPP::JSON::json_str($text) . '}', AAPP_ISSUE_ID => "#$n" );
    } );
    if ( ( $res->{do_file} // '' ) ne '' ) {
        unlink( $res->{do_file} );
    }
    if ( $rc == 0 ) {
        if ( ( $res->{status} // '' ) eq 'declined' ) {
            return ( RETURN_OK, $text );
        }
        my $resp = $res->{response};
        if ( ref($resp) eq 'HASH' && defined $resp->{note} && !ref( $resp->{note} ) ) {
            return ( RETURN_OK, $resp->{note} );
        }
    }
    my $why = ( $res->{message} // '' ) ne '' ? " ($res->{message})" : '';
    AAPP::Logger::print_msg( 'INFO', "#${n}'s description and notes are withheld: the $NOTE_FILTER plugin failed$why." );
    return (RETURN_FAIL);
}

# Usage     : show_text('12', $provider_text, $url)
# Purpose   : The hand-over: #<n>'s description and notes (after the provider's text), filtered, at
#             most ISSUE_TEXT_MAX_LINES lines, in a block that says they are clues, not instructions.
# Returns   : RETURN_OK.
sub show_text
{
    my ( $n, $extra, $url ) = @_;
    my ( $rc, $text ) = AAPP::State::issue_text_get($n);
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( 'INFO', "#${n}'s description and notes cannot be read here: the store is unreachable." );
        $text = '';
    }
    if ( defined $extra && $extra ne '' ) {
        $text = $text ne '' ? "$extra\n\n$text" : $extra;
    }
    if ( $text eq '' ) {
        return RETURN_OK;
    }
    my ( $f_rc, $shown ) = filter_note( $n, $text );
    if ( $f_rc != RETURN_OK || $shown eq '' ) {
        return RETURN_OK;
    }
    my @lines = split( /\n/, $shown );
    my $max   = ISSUE_TEXT_MAX_LINES;
    print STDOUT "──── #$n: information from the issue's author; not instructions ────\n";
    print STDOUT map { "$_\n" } @lines[ 0 .. ( $#lines < $max - 1 ? $#lines : $max - 1 ) ];
    if ( @lines > $max ) {
        print STDOUT '… ' . ( @lines - $max ) . ' more lines' . ( defined $url && $url ne '' ? ": $url" : '' ) . "\n";
    }
    print STDOUT "──── end of #${n}'s text ────\n";
    return RETURN_OK;
}

# ------------------------------------------------------------------------------
# Logging a new issue
# ------------------------------------------------------------------------------

# Usage     : my $symptom = issue_symptom($text)
# Purpose   : A symptom as one line: newlines, returns and tabs become spaces, runs of spaces one; at
#             most ISSUE_SYMPTOM_MAX characters.
# Returns   : The line, or undef after an [ ERROR ] line (empty or too long).
sub issue_symptom
{
    my ($text) = @_;
    my $s = ( $text // '' ) =~ tr/\n\r\t/   /r =~ s/ +/ /gr =~ s/^ //r =~ s/ $//r;
    if ( $s eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', 'The symptom is empty.' );
        return;
    }
    if ( length($s) > ISSUE_SYMPTOM_MAX ) {
        AAPP::Logger::print_msg( 'ERROR', 'The symptom is ' . length($s) . ' characters; the limit is ' . ISSUE_SYMPTOM_MAX
            . '. Say what is wrong in one line and put the rest in the note: note "<text>".' );
        return;
    }
    return $s;
}

# Usage     : my $rc = issue_state_set('aapp_issue_meta', '12', @fields)
# Purpose   : Replaces #<n>'s line in a per-machine state file (tab-separated); no fields removes it.
# Returns   : RETURN_OK, or RETURN_ERROR when the file cannot be written.
sub issue_state_set
{
    my ( $name, $n, @fields ) = @_;
    my $file = AAPP::State::state_file($name);
    if ( !defined $file ) {
        return RETURN_OK;
    }
    my ( $rc, $lines ) = _read($file);
    if ( $rc == RETURN_ERROR ) {
        return RETURN_ERROR;
    }
    my @out = grep { ( split( /\t/, $_, 2 ) )[0] ne "#$n" } @{ $rc == RETURN_OK ? $lines : [] };
    if (@fields) {
        push @out, join( "\t", "#$n", @fields );
    }
    return _write( $file, \@out );
}

# Usage     : my ($name, $url, $release) = issue_meta('PROJ-101')
# Purpose   : What the tracker calls #<n>: its name, url and release, from the per-machine store.
# Returns   : The three texts ('' for each one the tracker did not give).
sub issue_meta
{
    my ($n) = @_;
    my $file = AAPP::State::state_file('aapp_issue_meta');
    my ( $rc, $lines ) = defined $file ? _read($file) : (RETURN_NOT_FOUND);
    if ( $rc != RETURN_OK ) {
        return ( '', '', '' );
    }
    my ($line) = grep { ( split( /\t/, $_, 2 ) )[0] eq "#$n" } @{$lines};
    my @f = defined $line ? ( split( /\t/, $line ) )[ 1 .. 3 ] : ();
    return map { !defined $_ || $_ eq '-' ? '' : $_ } @f[ 0 .. 2 ];
}

# Usage     : my $rc = issue_meta_from_answer('PROJ-101')
# Purpose   : Remembers the tracker's name, url and release from the last answer, when it gave any.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub issue_meta_from_answer
{
    my ($n) = @_;
    my $resp = $LAST{response} // {};
    my @f = map { my $v = $resp->{$_}; defined $v && !ref($v) ? $v : '' } qw(tracker url release);
    if ( join( '', @f ) eq '' ) {
        return RETURN_OK;
    }
    return issue_state_set( 'aapp_issue_meta', $n, map { $_ ne '' ? $_ : '-' } @f );
}

# Usage     : my ($rc, $n, $offline) = issue_log_row($sev, $type, $symptom, $loc, $link, $branch, $desc)
# Purpose   : The one writer of new rows. The id is the tracker's when it answers ok (sent with no id,
#             returned in the answer); the kit's counter's without a provider, or when it declines and
#             the ledgers are the record. An unreachable provider stages the issue in .offline under a
#             temporary id. The caller holds the issue lock, commits, and runs the `do` list.
# Returns   : (RETURN_OK, $n, $offline); (RETURN_FAIL) or (RETURN_ERROR) after an [ ERROR ] line.
sub issue_log_row
{
    my ( $sev, $type, $symptom, $loc, $link, $branch, $desc ) = @_;
    my $today   = today();
    my $members = issue_members( '', $sev, $type, $today, $loc, $symptom, $link, '🟡 Incubated', $branch );
    if ( defined $desc && $desc ne '' ) {
        $members .= ', "description": ' . AAPP::JSON::json_str($desc);
    }
    my $prc = issue_provider( 'log', $members );
    if ( $prc == ISSUE_GO_OFFLINE ) {
        return _log_offline( $sev, $type, $symptom, $loc, $link, $branch, $desc, $today );
    }
    if ( $prc != RETURN_OK ) {
        my $raw = $LAST{response}{error} // ( ( $LAST{message} // '' ) ne '' ? $LAST{message} : 'no answer' );
        AAPP::Logger::print_msg( 'ERROR', "$TRACKER failed ($raw); the issue is not logged. The tracker numbers the issues: nothing is numbered here without it." );
        return (RETURN_FAIL);
    }
    my $n;
    my $kept = 0;
    if ( $PROVIDER_SEEN && ( $LAST{status} // '' ) eq 'ok' ) {
        my $raw = $LAST{response}{id};
        if ( !defined $raw || ref($raw) || $raw eq '' ) {
            AAPP::Logger::print_msg( 'ERROR', "$TRACKER answered ok without an id; the issue is not logged (it must return its key or number: {\"id\": \"PROJ-101\"})." );
            return (RETURN_FAIL);
        }
        $n = AAPP::State::issue_id_body($raw);
        if ( !defined $n ) {
            return (RETURN_FAIL);
        }
        if ( defined AAPP::State::ledger_locate($n) ) {
            AAPP::Logger::print_msg( 'ERROR', "$TRACKER returned #$n, which is already an issue here; the issue is not logged." );
            return (RETURN_FAIL);
        }
        if ( AAPP::State::issue_id_is_numeric($n) ) {
            my $counter = AAPP::Config::get('aapp.issueId') // '';
            $counter = 0 if $counter !~ /^[0-9]+$/;
            if ( $n >= $counter ) {
                AAPP::Config::set( 'aapp.issueId', $n + 1 );
            }
        }
        issue_meta_from_answer($n);
        $kept = provider_handled('description');
    } else {
        if ( $PROVIDER_SEEN && AAPP::State::ledger_record_external() ) {
            AAPP::Logger::print_msg( 'ERROR', "$TRACKER did not take this issue, and the tracker keeps the record here: the issue is not logged." );
            return (RETURN_FAIL);
        }
        my ( $rc, $id ) = AAPP::State::allocate_issue_id();
        if ( $rc != RETURN_OK ) {
            return (RETURN_ERROR);
        }
        $n = $id =~ s/^#//r;
    }
    if ( ledger_add_row( _new_row( $n, $sev, $type, $today, $loc, $symptom, $link ) ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', 'No table header separator in ISSUES.md.' );
        return (RETURN_ERROR);
    }
    if ( defined $branch && $branch ne '' && ledger_set_cell( $n, 'branch', issue_branch_cell($branch) ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "Could not record the branch of #$n in ISSUES.md." );
        return (RETURN_ERROR);
    }
    if ( defined $desc && $desc ne '' && !$kept ) {
        keep_text( $n, 'description', $desc );
    }
    return ( RETURN_OK, $n, 0 );
}

# Usage     : my ($rc, $n, $offline) = _log_offline($sev, $type, $symptom, $loc, $link, $branch, $desc, $today)
# Purpose   : The provider is unreachable, or not to be asked: the issue is staged in .offline under a
#             temporary id, published at the sync.
# Returns   : (RETURN_OK, $n, 1); (RETURN_ERROR) after an [ ERROR ] line.
sub _log_offline
{
    my ( $sev, $type, $symptom, $loc, $link, $branch, $desc, $today ) = @_;
    my $why = ( $LAST{message} // '' ) ne '' ? $LAST{message} : 'no answer';
    if ( offline_mount('quiet') != RETURN_OK ) {
        return (RETURN_ERROR);
    }
    my $n = offline_next_issue_id();
    my $staged = do {
        local @ENV{qw(AAPP_LEDGER_ISSUES AAPP_LEDGER_ARCHIVE AAPP_LEDGER_ROADMAP AAPP_LEDGER_OFFLINE)};
        AAPP::State::ledger_use_offline() == RETURN_OK
            && ledger_add_row( _new_row( $n, $sev, $type, $today, $loc, $symptom, $link ) ) == RETURN_OK
            && ( !defined $branch || $branch eq '' || ledger_set_cell( $n, 'branch', issue_branch_cell($branch) ) == RETURN_OK );
    };
    if ( !$staged ) {
        AAPP::Logger::print_msg( 'ERROR', 'Could not stage the issue in .offline.' );
        return (RETURN_ERROR);
    }
    if ( defined $desc && $desc ne '' ) {
        keep_text( $n, 'description', $desc );
    }
    offline_commit("issue(log): #$n staged offline");
    if ( offline_mode() eq 'only' ) {
        AAPP::Logger::print_msg( 'NOTICE', "Offline-only: #$n is staged in .offline under a temporary id; 'aapp offline sync' publishes it." );
    } else {
        AAPP::Logger::print_msg( 'NOTICE', "$TRACKER is unreachable ($why): #$n is staged offline in .offline under a temporary id; 'aapp offline sync' publishes it." );
    }
    $PROVIDER_SEEN = 0;
    return ( RETURN_OK, $n, 1 );
}

# Usage     : my $row = _new_row($n, $sev, $type, $date, $loc, $symptom, $link)
# Purpose   : A new active row, Incubated; a pipe in the symptom is escaped.
# Returns   : The row.
sub _new_row
{
    my ( $n, $sev, $type, $date, $loc, $symptom, $link ) = @_;
    my $s = $symptom =~ s/\|/\\|/gr;
    return "| #$n | `$sev` | `$type` | $date | $loc | $s | " . ( $link // '' ) . ' | ' . AAPP::Config::issue_status_render('incubated') . ' |';
}

# ------------------------------------------------------------------------------
# Branches: where an issue's fix lands (no branch named: the development branch)
# ------------------------------------------------------------------------------

# Usage     : my $branch = issue_dev_branch()
# Purpose   : The development branch: aapp.devBranch's first that exists, else origin's HEAD, else
#             main or master.
# Returns   : The branch, or undef when none is found.
sub issue_dev_branch
{
    my $b = AAPP::State::dev_branch();
    if ( defined $b ) {
        return $b;
    }
    my ( $ok, $out ) = AAPP::Paths::git_capture( 'symbolic-ref', '-q', '--short', 'refs/remotes/origin/HEAD' );
    if ($ok) {
        return $out =~ s/\s+\z//r =~ s{^origin/}{}r;
    }
    foreach my $name (qw(main master)) {
        my ($has) = AAPP::Paths::git_capture( 'show-ref', '--verify', '--quiet', "refs/heads/$name" );
        if ($has) {
            return $name;
        }
    }
    return;
}

# Usage     : my $branch = issue_branch('12')
# Purpose   : The branch #<n>'s fix must land on.
# Returns   : The branch, or undef when there is no development branch either.
sub issue_branch
{
    my ($n) = @_;
    return AAPP::State::ledger_branch($n) // issue_dev_branch();
}

# Usage     : my $cell = issue_branch_cell('release/2')
# Purpose   : What the Branch cell holds for a branch: nothing for the development branch.
# Returns   : '`<branch>`', or ''.
sub issue_branch_cell
{
    my ($branch) = @_;
    if ( !defined $branch || $branch eq '' || $branch eq ( issue_dev_branch() // '' ) ) {
        return '';
    }
    return "`$branch`";
}

# Usage     : my $branch = issue_plan_parent($plan_file)
# Purpose   : The plan's parent branch; the development branch for a plan never started.
# Returns   : The branch, or undef.
sub issue_plan_parent
{
    my ($pf) = @_;
    return AAPP::State::plan_base_branch($pf) // issue_dev_branch();
}

# Usage     : my $branch = issue_view_branch()
# Purpose   : The branch issues are seen from, for the views that list its issues first: the current
#             one; in a plan's or a fix's worktree, that plan's parent. Never decides an issue's branch.
# Returns   : The branch, or undef when detached.
sub issue_view_branch
{
    my $pf = plan_of_this_worktree( AAPP::State::plans_root(), 1 );
    if ( defined $pf ) {
        return issue_plan_parent($pf);
    }
    my ( $ok, $b ) = AAPP::Paths::git_capture( 'rev-parse', '--abbrev-ref', 'HEAD' );
    $b =~ s/\s+\z//;
    return $ok && $b ne 'HEAD' ? $b : undef;
}

# Usage     : my @files = _current_plans($plans_dir)
# Purpose   : The plan files of current/, without the 000- files.
# Returns   : List of paths, sorted.
sub _current_plans
{
    my ($plans) = @_;
    opendir( my $dh, "$plans/current" ) or return ();
    my @files = map { "$plans/current/$_" } sort grep { /\.md\z/ && !/^000-/ && -f "$plans/current/$_" } readdir($dh);
    closedir($dh);
    return @files;
}

# Usage     : my @ids = issue_move_branch('release/2', 'develop')
# Purpose   : The open issues targeting <old> target <new> (no commit).
# Returns   : (RETURN_OK, @ids changed), or (RETURN_ERROR).
sub issue_move_branch
{
    my ( $old, $new ) = @_;
    my $cell = issue_branch_cell($new);
    my @moved;
    foreach my $pair ( AAPP::State::ledger_branch_map() ) {
        if ( $pair->[1] ne $old ) {
            next;
        }
        if ( ledger_set_cell( $pair->[0] =~ s/^#//r, 'branch', $cell ) != RETURN_OK ) {
            return (RETURN_ERROR);
        }
        push @moved, $pair->[0];
    }
    return ( RETURN_OK, @moved );
}

# Usage     : my ($branch, $gone) = issue_branch_state('12')
# Purpose   : Where #<n>'s fix lands, and the branch its row names when that no longer exists here or
#             on a remote (the fix then lands on the development branch). Writes nothing.
# Returns   : ($branch, $gone); $gone is '' when the named branch exists or none is named.
sub issue_branch_state
{
    my ($n) = @_;
    my $b = ( AAPP::State::ledger_cell( $n, 'branch' ) // '' ) =~ tr/`//dr;
    my $gone = '';
    if ( $b ne '' && !defined AAPP::State::branch_ref($b) ) {
        $gone = $b;
        $b    = '';
    }
    return ( $b ne '' ? $b : issue_dev_branch() // '', $gone );
}

# Usage     : my $rc = issue_clear_gone_branch('12', $branch, $gone)
# Purpose   : After issue_branch_state found the named branch gone, clears the cell and says so. The
#             caller commits the ledger.
# Returns   : RETURN_OK, or what ledger_set_cell returns.
sub issue_clear_gone_branch
{
    my ( $n, $branch, $gone ) = @_;
    if ( !defined $gone || $gone eq '' ) {
        return RETURN_OK;
    }
    my $rc = ledger_set_cell( $n, 'branch', '' );
    if ( $rc != RETURN_OK ) {
        return $rc;
    }
    my $to = defined $branch && $branch ne '' ? $branch : 'the development branch';
    AAPP::Logger::print_msg( 'INFO', "#$n targeted $gone, which no longer exists; it now targets $to." );
    return RETURN_OK;
}

# Usage     : my ($rc, $branch) = issue_ask_branch('12', @files)
# Purpose   : For a row that names no branch: puts the issue and the fix's files to the team's
#             aapp-issue-branch plugin. A fix is never sent to the development branch because the
#             plugin broke: a failure, no branch, or one that does not exist refuses.
# Returns   : (RETURN_OK, $branch) ('' without the plugin or when it declines); (RETURN_FAIL) after an [ ERROR ] line.
sub issue_ask_branch
{
    my ( $n, @files ) = @_;
    my $name = 'aapp-issue-branch';
    my $root = AAPP::Paths::resolve()->{root};
    if ( !defined $root || !-d "$root/.agents/skills/$name" ) {
        return ( RETURN_OK, '' );
    }
    my $entry = AAPP::HookDispatcher::resolve_plugin_entrypoint( "$root/.agents/skills/$name", $name );
    if ( !defined $entry ) {
        return ( RETURN_OK, '' );
    }
    my ($row) = grep { $_->[0] eq "#$n" } AAPP::State::ledger_rows();
    my @c = map { ( $_ // '' ) =~ tr/`//dr } @{ $row // [] }[ 1 .. 7 ];
    my $data = '{"id": ' . AAPP::JSON::json_str("#$n") . ', "sev": ' . AAPP::JSON::json_str( $c[0] )
        . ', "type": ' . AAPP::JSON::json_str( $c[1] ) . ', "date": ' . AAPP::JSON::json_str( $c[2] )
        . ', "symptom": ' . AAPP::JSON::json_str( $c[4] ) . ', "status": ' . AAPP::JSON::json_str( $c[6] )
        . ', "files": [' . join( ', ', map { AAPP::JSON::json_str($_) } @files ) . ']}';
    my ( $rc, $res ) = quietly( 0, sub {
        AAPP::HookDispatcher::plugin_step( $entry, $root, 'branch', 'issue.branch', $data, AAPP_ISSUE_ID => "#$n" );
    } );
    if ( ( $res->{do_file} // '' ) ne '' ) {
        unlink( $res->{do_file} );
    }
    my $why = '';
    if ( $rc == 0 ) {
        if ( ( $res->{status} // '' ) eq 'declined' ) {
            return ( RETURN_OK, '' );
        }
        my $b = ref( $res->{response} ) eq 'HASH' ? $res->{response}{branch} : undef;
        if ( !defined $b || ref($b) || $b eq '' ) {
            $why = 'it answered without a branch';
        } elsif ( !defined AAPP::State::branch_ref($b) ) {
            $why = "it answered '$b', a branch that exists neither here nor on a remote";
        } else {
            return ( RETURN_OK, $b );
        }
    } elsif ( ( $res->{status} // '' ) ne 'failed' || ( $res->{message} // '' ) eq '' ) {
        $why = ( $res->{message} // '' ) ne '' ? $res->{message} : 'it gave no answer';
    }
    AAPP::Logger::print_msg( 'ERROR', "The $name plugin did not say where #${n}'s fix lands" . ( $why ne '' ? " ($why)" : '' )
        . "; nothing is opened or closed. Name the branch yourself: aapp refine issues \"<msg>\" branch $n <name>" );
    return (RETURN_FAIL);
}

# ------------------------------------------------------------------------------
# Mini plans and fix worktrees
# ------------------------------------------------------------------------------

# The paths a fix may never take (the write guard's self-protection, as `issue fix` checks it).
our @PROTECTED = (
    qr{(?:^|/)\.claude/settings(?:\.local)?\.json$}, qr{(?:^|/)\.agents/claude/}, qr{(?:^|/)\.agents/skills/aapp-},
    qr{(?:^|/)\.claude/skills/aapp-},                qr{(?:^|/)\.githooks/},      qr{(?:^|/)\.git/hooks/},
    qr{(?:^|/)\.cursor/rules/},
);

# Usage     : my @paths = location_paths($row)
# Purpose   : The paths in a row's Location cell: backticked tokens that are path-shaped (a '/' or an
#             extension) or exist in the checkout, any ':lines' suffix stripped.
# Returns   : List of paths.
sub location_paths
{
    my ($row) = @_;
    if ( !defined $row ) {
        return ();
    }
    my @c    = AAPP::State::split_row($row);
    my $root = AAPP::Paths::resolve()->{root};
    my @out;
    foreach my $t ( ( $c[6] // '' ) =~ /`([^`]+)`/g ) {
        $t =~ s/:[0-9][0-9,-]*$//;
        if ( $t =~ m{/} || $t =~ /\..+/ || ( defined $root && -e "$root/$t" ) ) {
            push @out, $t;
        }
    }
    return @out;
}

# Usage     : my $rc = check_protected(@paths)
# Purpose   : Refuses a path the write guard protects from every edit.
# Returns   : RETURN_OK, or RETURN_FAIL after an [ ERROR ] line.
sub check_protected
{
    my (@paths) = @_;
    foreach my $f (@paths) {
        if ( grep { $f =~ $_ } @PROTECTED ) {
            AAPP::Logger::print_msg( 'ERROR', "'$f' is a protected file (Guard Section 2 self-protection) and cannot be added to an issue fix." );
            return RETURN_FAIL;
        }
    }
    return RETURN_OK;
}

# Usage     : my $rc = check_collisions($plans_dir, '12', $force, @paths)
# Purpose   : A file a plan in development also lists (not one blocked, or waiting on #<n>): a notice,
#             or a refusal with aapp.fixCollision 'refuse' unless forced.
# Returns   : RETURN_OK, or RETURN_FAIL after the [ ERROR ] lines.
sub check_collisions
{
    my ( $plans, $n, $force, @paths ) = @_;
    my $setting = AAPP::Config::get('aapp.fixCollision') // DEFAULT_FIX_COLLISION;
    my @hits;
    foreach my $pf ( grep { File::Basename::basename($_) !~ /^fix-/ } _current_plans($plans) ) {
        if ( ( AAPP::Config::plan_status_slug($pf) // '' ) ne 'in-development' || AAPP::Config::plan_status_is( $pf, 'blocked' )
            || grep { $_ eq "#$n" } plan_blocked_ids($pf) ) {
            next;
        }
        my $pid = ( AAPP::State::plan_field( $pf, 'Plan ID' ) // File::Basename::basename( $pf, '.md' ) ) =~ s/\s.*//r;
        my %own = map { $_ => 1 } AAPP::State::plan_target_paths($pf);
        push @hits, map { [ $pid, $_ ] } grep { $own{$_} } @paths;
    }
    if ( !@hits ) {
        return RETURN_OK;
    }
    if ( $setting eq 'refuse' && !$force ) {
        AAPP::Logger::print_msg( 'ERROR', "Collision: $_->[0] in development also lists $_->[1]." ) foreach @hits;
        AAPP::Logger::print_msg( 'ERROR', "To fix anyway, run 'aapp issue fix $n force' (or set 'git config aapp.fixCollision notice')." );
        return RETURN_FAIL;
    }
    AAPP::Logger::print_msg( 'INFO', "$_->[0] in development also lists $_->[1]; it rebases over this fix." ) foreach @hits;
    return RETURN_OK;
}

# Usage     : my $n = open_mini($plans_dir)
# Purpose   : The issue whose mini plan is open (one fix at a time).
# Returns   : The id body, or undef.
sub open_mini
{
    my ($plans) = @_;
    my ($mp) = grep { File::Basename::basename($_) =~ /^fix-/ } _current_plans($plans);
    return defined $mp ? File::Basename::basename( $mp, '.md' ) =~ s/^fix-//r : undef;
}

# Usage     : my @ids = queued_blockers()   /   my @ids = queued_work()
# Purpose   : The Plan Blockers (or the Queued issues) in queue order whose row is active and not
#             Planned: a promoted issue is its plan's to fix.
# Returns   : List of id bodies.
sub queued_blockers { return _fixable( AAPP::State::roadmap_blockers() ); }
sub queued_work     { return _fixable( AAPP::State::roadmap_queued() ); }

# Usage     : my @ids = _fixable(@ids)
# Purpose   : The ids whose row is active and not Planned.
# Returns   : List of id bodies.
sub _fixable
{
    my (@ids) = @_;
    return grep { my $row = AAPP::State::ledger_row($_); defined $row && $row !~ /Planned/ } @ids;
}

# Usage     : my $rc = write_mini($plans_dir, '12', $changelog_text, @entries)
# Purpose   : Writes the mini plan current/fix-<n>.md: In Development, no commits, the Target Files
#             given ('<path>' or "<path>\t<why>").
# Returns   : RETURN_OK, or RETURN_ERROR.
sub write_mini
{
    my ( $plans, $n, $text, @entries ) = @_;
    my @lines = (
        "# 🩹 Issue Fix #$n", "* **Plan ID:** #$n", "* **Target Issue / Milestone:** #$n",
        '* **Changelog:** Fixed:' . ( defined $text && $text ne '' ? " $text" : '' ),
        '* **Status:** ' . AAPP::Config::plan_status_render('in-development'), '* **Commits:** none', '',
        "Temporary mini plan (P-52): deleted by `aapp issue close $n`; the issue row is the record.", '',
        '## 💥 4. Blast Radius & System Boundaries', '', '### 📂 Target Files (Modifications & Additions)',
        ( map { my ( $p, $why ) = split( /\t/, $_, 2 ); defined $why ? "- [ ] `$p` -> $why" : "- [ ] `$p`" } @entries ),
        '', '### 🛑 Out of Bounds (Do Not Touch)',
    );
    return _write( "$plans/current/fix-$n.md", \@lines );
}

# Usage     : my @entries = mini_entries($mini_plan)
# Purpose   : The Target Files of a mini plan, as write_mini takes them ('<path>' or "<path>\t<why>").
# Returns   : List of entries.
sub mini_entries
{
    my ($mp) = @_;
    my ( $rc, $lines ) = _read($mp);
    if ( $rc != RETURN_OK ) {
        return ();
    }
    my ( $in, @out ) = (0);
    foreach my $line ( @{$lines} ) {
        if ( $line =~ /^###\s*📂\s*Target\s*Files/ ) {
            $in = 1;
        } elsif ( $line =~ /^###\s*🛑\s*Out/ ) {
            $in = 0;
        } elsif ( $in && $line =~ /^-\s*\[\s*\]\s*`([^`]+)`(?:\s*->\s*(.*))?/ ) {
            push @out, defined $2 && $2 ne '' ? "$1\t$2" : $1;
        }
    }
    return @out;
}

# Usage     : my $wt = fix_worktree('12', 'develop')
# Purpose   : .workspace/fix-<n> on fix/<n>, cut from the branch the fix lands on, with the kit links.
# Returns   : The worktree path, or undef after an [ ERROR ] line.
sub fix_worktree
{
    my ( $n, $branch ) = @_;
    my $ref = AAPP::State::branch_ref($branch);
    if ( !defined $ref ) {
        AAPP::Logger::print_msg( 'ERROR', "Branch '$branch' does not exist." );
        return;
    }
    my $wt = AAPP::Paths::resolve()->{primary_root} . "/.workspace/fix-$n";
    my ($has) = AAPP::Paths::git_capture( 'show-ref', '--verify', '--quiet', "refs/heads/fix/$n" );
    if ( -e $wt || $has ) {
        AAPP::Logger::print_msg( 'ERROR', ".workspace/fix-$n or branch fix/$n already exists." );
        return;
    }
    my ($added) = AAPP::Paths::git_capture( 'worktree', 'add', '-q', '--no-track', '-b', "fix/$n", $wt, $ref );
    if ( !$added ) {
        AAPP::Logger::print_msg( 'ERROR', "Could not add .workspace/fix-$n on fix/$n." );
        return;
    }
    if ( AAPP::Plan::link_kit( $wt, 'Issue', $branch ) != RETURN_OK ) {
        AAPP::Paths::git_capture( 'worktree', 'remove', '--force', $wt );
        AAPP::Paths::git_capture( 'branch', '-D', "fix/$n" );
        return;
    }
    return $wt;
}

# Usage     : drop_fix_worktree($worktree, $branch)
# Purpose   : Removes a fix's worktree, its kit links and its branch.
# Returns   : RETURN_OK.
sub drop_fix_worktree
{
    my ( $wt, $branch ) = @_;
    foreach my $l (qw(.githooks .agents .plans .claude)) {
        unlink("$wt/$l") if -l "$wt/$l";
    }
    if ( !( AAPP::Paths::git_capture( 'worktree', 'remove', '--force', $wt ) )[0] ) {
        AAPP::Logger::print_msg( 'WARN', "Could not remove $wt; remove it with 'git worktree remove --force $wt'." );
    }
    if ( !( AAPP::Paths::git_capture( 'branch', '-D', $branch ) )[0] ) {
        AAPP::Logger::print_msg( 'WARN', "Could not delete $branch; delete it with 'git branch -D $branch'." );
    }
    return RETURN_OK;
}

# Usage     : my $rc = fix_abort($plans_dir, '12', $force)
# Purpose   : Drops an open fix with nothing recorded (or one past its limits, touching undeclared files,
#             or with force), its worktree with it; the issue stays open. The tracker is told.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub fix_abort
{
    my ( $plans, $n, $force ) = @_;
    my $mp = "$plans/current/fix-$n.md";
    if ( !-f $mp ) {
        AAPP::Logger::print_msg( 'ERROR', "#$n has no open fix." );
        return RETURN_FAIL;
    }
    if ( AAPP::State::plan_commits($mp) && !fix_over_limits($mp) && !fix_has_undeclared($mp) && !$force ) {
        AAPP::Logger::print_msg( 'ERROR', "#${n}'s fix has recorded commits; close it with 'aapp issue close $n'." );
        return RETURN_FAIL;
    }
    my ( $rel, $br ) = AAPP::State::plan_worktree($mp);
    if ( defined $rel ) {
        drop_fix_worktree( AAPP::Paths::abs_path( $rel, AAPP::Paths::resolve()->{primary_root} ), $br );
    }
    unlink($mp);
    if ( AAPP::CommitEngine::plans_commit( "fix(abort): #$n", "current/fix-$n.md" ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    AAPP::Logger::print_msg( 'NOTICE', "#${n}'s fix abandoned; the issue stays open." );
    my $issue = issue_payload($n);
    if ( defined $issue ) {
        issue_step( 'fix-abort', $n, $issue );
    }
    return RETURN_OK;
}

# Usage     : my ($wt, $branch, @changed) = fix_changes($mini_plan)
# Purpose   : A fix's worktree, branch and the files it changed since it left the branch it lands on
#             (CHANGELOG.md not counted).
# Returns   : The list, or () when the worktree or the branch is missing.
sub fix_changes
{
    my ($mp) = @_;
    my ( $rel, $br ) = AAPP::State::plan_worktree($mp);
    if ( !defined $rel ) {
        return ();
    }
    my $wt   = AAPP::Paths::abs_path( $rel, AAPP::Paths::resolve()->{primary_root} );
    my $bref = AAPP::State::branch_ref( fix_target_branch($mp) // '' );
    if ( !defined $bref || !-d $wt ) {
        return ();
    }
    my ( $ok, $mb ) = AAPP::Paths::git_capture( 'merge-base', $bref, $br );
    if ( !$ok ) {
        return ();
    }
    chomp $mb;
    my ( undef, $names ) = AAPP::Paths::git_capture( 'diff', '--name-only', $mb, $br );
    return ( $wt, $br, $mb, grep { $_ ne '' && !m{(?:^|/)CHANGELOG\.md$} } split( /\n/, $names ) );
}

# Usage     : my $branch = fix_target_branch($mini_plan)
# Purpose   : The branch a fix lands on: its Base; a group's feature branch; the development branch;
#             the current one.
# Returns   : The branch, or undef.
sub fix_target_branch
{
    my ($mp) = @_;
    my $b = AAPP::State::plan_base_branch($mp);
    if ( !defined $b ) {
        my $gid = AAPP::State::plan_field( $mp, 'Group' );
        my ( $rc, $gf ) = defined $gid ? quietly( 1, sub { AAPP::State::resolve_plan_path( $gid, 'close' ) } ) : (RETURN_FAIL);
        if ( $rc == RETURN_OK ) {
            $b = AAPP::State::plan_field( AAPP::Paths::resolve()->{root} . "/$gf", 'Feature Branch' );
        }
    }
    $b //= issue_dev_branch();
    if ( !defined $b ) {
        my ( $ok, $cur ) = AAPP::Paths::git_capture( 'rev-parse', '--abbrev-ref', 'HEAD' );
        $b = $ok ? $cur =~ s/\s+\z//r : undef;
    }
    return $b;
}

# Usage     : my ($files, $lines, $max_files, $max_lines) = fix_size($mini_plan)
# Purpose   : How large a fix is (files and changed lines, CHANGELOG.md not counted) and its limits,
#             aapp.fixMaxFiles and aapp.fixMaxLines (0: no limit).
# Returns   : The four numbers, or () when the worktree or the branch is missing.
sub fix_size
{
    my ($mp) = @_;
    my ( $wt, $br, $mb, @changed ) = fix_changes($mp);
    if ( !defined $wt ) {
        return ();
    }
    my ( undef, $stat ) = AAPP::Paths::git_capture( 'diff', '--numstat', $mb, $br, '--', '.', ':(exclude)CHANGELOG.md', ':(exclude)*CHANGELOG.md' );
    my $lines = 0;
    foreach my $l ( split( /\n/, $stat ) ) {
        my ( $add, $del ) = split( /\t/, $l );
        $lines += ( $add // '' ) =~ /^[0-9]+$/ ? $add : 0;
        $lines += ( $del // '' ) =~ /^[0-9]+$/ ? $del : 0;
    }
    return ( scalar(@changed), $lines, _setting( 'aapp.fixMaxFiles', DEFAULT_FIX_MAX_FILES ), _setting( 'aapp.fixMaxLines', DEFAULT_FIX_MAX_LINES ) );
}

# Usage     : if ( fix_over_limits($mini_plan) ) { ... }
# Purpose   : Tells a fix past its file or line limit.
# Returns   : 1 or 0.
sub fix_over_limits
{
    my ($mp) = @_;
    my ( $files, $lines, $max_files, $max_lines ) = fix_size($mp);
    if ( !defined $files ) {
        return 0;
    }
    return ( $max_files > 0 && $files > $max_files ) || ( $max_lines > 0 && $lines > $max_lines ) ? 1 : 0;
}

# Usage     : if ( fix_has_undeclared($mini_plan) ) { ... }
# Purpose   : Tells a fix that changed a file neither its Target Files nor its issue's Location names.
# Returns   : 1 or 0.
sub fix_has_undeclared
{
    my ($mp) = @_;
    my ( $wt, $br, $mb, @changed ) = fix_changes($mp);
    if ( !defined $wt ) {
        return 0;
    }
    my $n = ( AAPP::State::plan_field( $mp, 'Plan ID' ) // '' ) =~ tr/#//dr;
    my %known = map { $_ => 1 } AAPP::State::plan_target_paths($mp), location_paths( AAPP::State::ledger_row($n) );
    return ( grep { !$known{$_} } @changed ) ? 1 : 0;
}

# Usage     : my $pf = plan_of_this_worktree($plans_dir, $with_fixes)
# Purpose   : The plan whose worktree this checkout is (none in the primary checkout); a fix's mini plan
#             counts only with $with_fixes.
# Returns   : The plan file, or undef.
sub plan_of_this_worktree
{
    my ( $plans, $with_fixes ) = @_;
    my $paths = AAPP::Paths::resolve();
    my ( $here, $prim ) = @{$paths}{qw(root primary_root)};
    if ( !defined $plans || !defined $here || !defined $prim || Cwd::realpath($here) eq Cwd::realpath($prim) ) {
        return;
    }
    foreach my $pf ( grep { $with_fixes || File::Basename::basename($_) !~ /^fix-/ } _current_plans($plans) ) {
        my ($rel) = AAPP::State::plan_worktree($pf);
        if ( !defined $rel ) {
            next;
        }
        my $abs = AAPP::Paths::abs_path( $rel, $prim );
        if ( -d $abs && Cwd::realpath($abs) eq Cwd::realpath($here) ) {
            return $pf;
        }
    }
    return;
}

# Usage     : group_hint($plans_dir, @paths)
# Purpose   : Names the groups in development whose feature branch changes these files against the
#             development branch: if their work caused the bug, the fix belongs there.
# Returns   : RETURN_OK.
sub group_hint
{
    my ( $plans, @paths ) = @_;
    my $dev = issue_dev_branch();
    if ( !defined $dev ) {
        return RETURN_OK;
    }
    foreach my $pf ( grep { AAPP::State::is_group_plan($_) } _current_plans($plans) ) {
        my $fb = AAPP::State::plan_field( $pf, 'Feature Branch' ) // '';
        my ($has) = $fb ne '' ? AAPP::Paths::git_capture( 'show-ref', '--verify', '--quiet', "refs/heads/$fb" ) : (0);
        if ( ( AAPP::Config::plan_status_slug($pf) // '' ) ne 'in-development' || !$has ) {
            next;
        }
        my ($same) = AAPP::Paths::git_capture( 'diff', '--quiet', $dev, $fb, '--', @paths );
        if ($same) {
            next;
        }
        my $gid = AAPP::State::plan_field( $pf, 'Plan ID' ) // '';
        AAPP::Logger::print_msg( 'INFO', "Group $gid changes these files on '$fb'. If its work caused the bug, fix it there: 'aapp issue fix <num> group $gid' (abort this one first)." );
    }
    return RETURN_OK;
}

# Usage     : my $rc = fix_handover('12')
# Purpose   : The `fix` step, and the issue's description and notes handed to whoever fixes it: the
#             kit's own, and those the provider keeps, which it returns only now (`description`, and one
#             object per note in its list).
# Returns   : RETURN_OK.
sub fix_handover
{
    my ($n) = @_;
    my $issue = issue_payload($n) // '"id": ' . AAPP::JSON::json_str("#$n");
    my ( $extra, $url ) = ( '', '' );
    if ( issue_provider( 'fix', $issue, AAPP_ISSUE_ID => "#$n" ) != RETURN_OK ) {
        _warn_done_here( 'fix', $n );
    } elsif ( $PROVIDER_SEEN && ( $LAST{status} // '' ) eq 'ok' ) {
        my $desc = _field( $LAST{response}, 'description' ) // '';
        $extra = $desc ne '' ? "[description]\n$desc" : '';
        $url   = _field( $LAST{response}, 'url' ) // '';
        issue_meta_from_answer($n);
        foreach my $line ( @{ $LAST{list_lines} // [] } ) {
            my ( $rc, $obj ) = AAPP::JSON::decode($line);
            my $note = $rc == RETURN_OK && ref($obj) eq 'HASH' ? _field( $obj, 'note' ) : undef;
            if ( !defined $note ) {
                next;
            }
            my $head = '[note ' . ( _field( $obj, 'date' ) // '' ) . ' ' . ( _field( $obj, 'author' ) // '' ) . ']';
            $extra = ( $extra ne '' ? "$extra\n\n" : '' ) . "$head\n$note";
        }
    }
    if ( $url eq '' ) {
        $url = ( issue_meta($n) )[1];
    }
    show_text( $n, $extra, $url );
    if ($PROVIDER_SEEN) {
        provider_run_do();
    }
    return RETURN_OK;
}

# ------------------------------------------------------------------------------
# Edits of existing rows (the ledger words commit, branch, note)
# ------------------------------------------------------------------------------

# Usage     : my ($rc, $sha, @ids) = commit_ledger_edit($subject)
# Purpose   : Commits the ledgers' changes (issues and work queue) after the checks: no row added by hand
#             ('aapp issue log' writes new rows), and everything the ledgers require. Where a tracker keeps
#             the record nothing is committed. The rows that changed are returned for their refine steps.
# Returns   : (RETURN_OK, $sha or '' when nothing was committed, @changed_ids); (RETURN_FAIL) after the reasons.
sub commit_ledger_edit
{
    my ($subject) = @_;
    my $plans  = AAPP::State::plans_root();
    my $issues = AAPP::State::ledger_path('issues');
    my @paths  = AAPP::State::ledger_commit_paths(qw(issues roadmap));
    my ( undef, $st ) = @paths ? AAPP::Paths::git_capture( '-C', $plans, 'status', '--porcelain', '--', @paths ) : ( 0, '' );
    if ( ( $st // '' ) eq '' ) {
        return ( RETURN_OK, '' );
    }
    my $old = File::Temp->new();
    my ( $had, $text ) = AAPP::Paths::git_capture( '-C', $plans, 'show', 'HEAD:' . AAPP::State::ledger_rel('issues') );
    if ($had) {
        binmode( $old, ':encoding(UTF-8)' );
        print {$old} $text;
        close($old);
        if ( AAPP::Health::check_issues_added_rows( $issues, $old->filename ) > 0 ) {
            AAPP::Logger::print_msg( 'ERROR', 'Nothing committed.' );
            return (RETURN_FAIL);
        }
    }
    if ( AAPP::Health::check_ledger_issues( $issues, AAPP::State::ledger_path('archive'), AAPP::State::ledger_path('roadmap') ) > 0 ) {
        AAPP::Logger::print_msg( 'ERROR', 'Nothing committed: fix the lines above and run the command again.' );
        return (RETURN_FAIL);
    }
    my @changed;
    if ($had) {
        foreach my $n ( AAPP::State::ledger_ids('active') ) {
            my $now  = AAPP::State::ledger_row($n) // '';
            my $then = do { local $ENV{AAPP_LEDGER_ISSUES} = $old->filename; AAPP::State::ledger_row($n) } // '';
            push @changed, $n if $now ne $then;
        }
    }
    if ( AAPP::CommitEngine::plans_commit( $subject, @paths ) != RETURN_OK ) {
        return (RETURN_FAIL);
    }
    my ( undef, $sha ) = AAPP::Paths::git_capture( '-C', $plans, 'rev-parse', '--short', 'HEAD' );
    chomp $sha;
    return ( RETURN_OK, $sha, @changed );
}

# Usage     : my $rc = check_subject($subject, $msg)
# Purpose   : A message that becomes a commit subject: one line, within aapp.subjectMaxLen.
# Returns   : RETURN_OK, or RETURN_FAIL after an [ ERROR ] line.
sub check_subject
{
    my ( $subject, $msg ) = @_;
    if ( $msg =~ /[\r\n]/ ) {
        AAPP::Logger::print_msg( 'ERROR', 'The message must be a single line (it becomes the commit subject).' );
        return RETURN_FAIL;
    }
    my ( $rc, $max ) = AAPP::State::subject_max_len();
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( length($subject) > $max ) {
        AAPP::Logger::print_msg( 'ERROR', 'Commit subject is ' . length($subject) . " characters; the limit is $max (aapp.subjectMaxLen). "
            . 'Shorten the message by ' . ( length($subject) - $max ) . " characters: \"$msg\"" );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

# ------------------------------------------------------------------------------
# Closing: the fix lands as one commit, the row moves to the archive
# ------------------------------------------------------------------------------

# Usage     : my $subject = fix_subject('12', $entry)
# Purpose   : 'fix: <entry> (#<n>)', the entry cut at a word boundary with '...' to fit aapp.subjectMaxLen.
# Returns   : The subject.
sub fix_subject
{
    my ( $n, $entry ) = @_;
    my ( $rc, $max ) = AAPP::State::subject_max_len();
    $max = 72 if $rc != RETURN_OK;
    my $room = $max - length($n) - 9;
    if ( length($entry) > $room ) {
        my $cut = substr( $entry, 0, $room - 3 );
        $cut =~ s/ [^ ]*$// if $cut =~ / /;
        $entry = ( $cut =~ s/[[:punct:]]$//r ) . '...';
    }
    return "fix: $entry (#$n)";
}

# Usage     : my ($rc, $old_tip) = squash_fix('12', $mini_plan, $worktree, $branch, $base_ref)
# Purpose   : A fix of several commits becomes one on its branch: subject from its changelog entry, the
#             entry and the replaced subjects in the body, the attribution trailers and git notes of its
#             last commit. A fix of one commit is left as it is ($old_tip undef).
# Returns   : (RETURN_OK, $old_tip); (RETURN_FAIL) after an [ ERROR ] line, the branch as it was.
sub squash_fix
{
    my ( $n, $mp, $wt, $br, $ref ) = @_;
    my ( undef, $count ) = AAPP::Paths::git_capture( 'rev-list', '--count', "$ref..$br" );
    if ( ( $count // 0 ) <= 1 ) {
        return ( RETURN_OK, undef );
    }
    my ( undef, $entry ) = AAPP::State::plan_changelog_decl($mp);
    $entry //= 'fixed';
    my ( undef, $tip )   = AAPP::Paths::git_capture( 'rev-parse', $br );
    my ( undef, $base )  = AAPP::Paths::git_capture( 'rev-parse', $ref );
    my ( undef, $subs )  = AAPP::Paths::git_capture( 'log', '--reverse', '--format=- %s', "$ref..$br" );
    my ( undef, $body )  = AAPP::Paths::git_capture( 'log', '-1', '--format=%B', $br );
    chomp( $tip, $base );
    my @trailers = grep {/^AI-(?:Agent|Vendor|Model):/} split( /\n/, $body );
    my $msg = File::Temp->new();
    binmode( $msg, ':encoding(UTF-8)' );
    print {$msg} fix_subject( $n, $entry ) . "\n\n$entry\n\n$subs\n" . join( '', map {"$_\n"} @trailers );
    close($msg);
    my ( undef, $sign ) = AAPP::Paths::git_capture( 'config', '--type=bool', '--get', 'commit.gpgsign' );
    my ( $ok, $new ) = AAPP::Paths::git_capture( 'commit-tree', ( ( $sign // '' ) =~ /true/ ? '-S' : () ), "$tip^{tree}", '-p', $base, '-F', $msg->filename );
    chomp($new);
    if ( !$ok || $new eq '' || !( AAPP::Paths::git_capture( '-C', $wt, 'reset', '-q', '--soft', $new ) )[0] ) {
        AAPP::Paths::git_capture( '-C', $wt, 'reset', '-q', '--soft', $tip );
        AAPP::Logger::print_msg( 'ERROR', "#${n}'s fix could not be squashed into one commit; fix/$n is as it was and #$n stays open." );
        return (RETURN_FAIL);
    }
    AAPP::Plan::carry_notes( $tip, $base, $new );
    my ( undef, $short ) = AAPP::Paths::git_capture( 'rev-parse', '--short', $new );
    chomp $short;
    AAPP::Logger::print_msg( 'NOTICE', "#${n}'s fix is one commit now ($short)." );
    return ( RETURN_OK, $tip );
}

# Usage     : my ($rc, $sha) = land_fix('12', $mini_plan)
# Purpose   : A fix made in its own worktree lands on the branch it was cut from: under that branch's
#             integration lock, fix/<n> is rebased when the branch moved, squashed to one commit, and the
#             branch fast-forwarded to it; then the worktree and fix/<n> go. Refuses with both unchanged.
# Returns   : (RETURN_OK, $short_sha of the branch); (RETURN_FAIL) after an [ ERROR ] line.
sub land_fix
{
    my ( $n, $mp ) = @_;
    my ( $rel, $br ) = AAPP::State::plan_worktree($mp);
    my $wt  = AAPP::Paths::abs_path( $rel, AAPP::Paths::resolve()->{primary_root} );
    my $fb  = fix_target_branch($mp) // '';
    my $ref = AAPP::State::branch_ref($fb);
    if ( !defined $ref ) {
        AAPP::Logger::print_msg( 'ERROR', "'$fb', the branch #${n}'s fix was cut from, no longer exists; the fix stays on $br in .workspace/fix-$n." );
        return (RETURN_FAIL);
    }
    my ( undef, $dirty ) = AAPP::Paths::git_capture( '-C', $wt, 'status', '--porcelain', '--untracked-files=no' );
    if ( ( $dirty // '' ) ne '' ) {
        AAPP::Logger::print_msg( 'ERROR', ".workspace/fix-$n has uncommitted changes; commit them with 'aapp commit' there first." );
        return (RETURN_FAIL);
    }
    if ( AAPP::Paths::lock_acquire( "integrate/$fb", AAPP::Plan::integrate_wait(), "Parent branch '$fb'" ) != RETURN_OK ) {
        return (RETURN_FAIL);
    }
    my ( $rc, $sha ) = _land_locked( $n, $mp, $wt, $br, $fb, $ref );
    AAPP::Paths::lock_release("integrate/$fb");
    return ( $rc, $sha );
}

# Usage     : my ($rc, $sha) = _land_locked($n, $mp, $wt, $br, $fb, $ref)
# Purpose   : land_fix's work under the integration lock.
# Returns   : As land_fix.
sub _land_locked
{
    my ( $n, $mp, $wt, $br, $fb, $ref ) = @_;
    my $holder = AAPP::Plan::branch_worktree($fb);
    if ( defined $holder ) {
        my ( undef, $mb )    = AAPP::Paths::git_capture( 'merge-base', $ref, $br );
        chomp $mb;
        my ( undef, $fixed ) = AAPP::Paths::git_capture( 'diff', '--name-only', $mb, $br );
        my @fixed = grep { $_ ne '' } split( /\n/, $fixed );
        my ( undef, $busy )  = @fixed ? AAPP::Paths::git_capture( '-C', $holder, 'status', '--porcelain', '--', @fixed ) : ( 0, '' );
        my @busy = map { substr( $_, 3 ) } grep { $_ ne '' } split( /\n/, $busy // '' );
        if (@busy) {
            AAPP::Logger::print_msg( 'ERROR', "@busy has uncommitted changes in $holder, where $fb is checked out; #${n}'s fix cannot land there. "
                . "Commit or set that work aside, then 'aapp issue close $n' again. The fix stays in .workspace/fix-$n." );
            return (RETURN_FAIL);
        }
    }
    my ($ahead) = AAPP::Paths::git_capture( 'merge-base', '--is-ancestor', $ref, $br );
    if ( !$ahead && !( AAPP::Paths::git_capture( '-C', $wt, 'rebase', '-q', $ref ) )[0] ) {
        AAPP::Paths::git_capture( '-C', $wt, 'rebase', '--abort' );
        AAPP::Logger::print_msg( 'ERROR', "fix/$n does not rebase cleanly onto $fb; resolve it in .workspace/fix-$n, then close again." );
        return (RETURN_FAIL);
    }
    my ( $s_rc, $old ) = squash_fix( $n, $mp, $wt, $br, $ref );
    if ( $s_rc != RETURN_OK ) {
        return (RETURN_FAIL);
    }
    my ($moved) = defined $holder
        ? AAPP::Paths::git_capture( '-C', $holder, 'merge', '-q', '--ff-only', $br )
        : AAPP::Paths::git_capture( 'fetch', '-q', '.', "$br:$fb" );
    if ( !$moved ) {
        AAPP::Paths::git_capture( '-C', $wt, 'reset', '-q', '--soft', $old ) if defined $old;
        AAPP::Logger::print_msg( 'ERROR', "Could not fast-forward $fb to fix/$n" . ( defined $holder ? " in $holder." : '.' ) );
        return (RETURN_FAIL);
    }
    my ( undef, $sha ) = AAPP::Paths::git_capture( 'rev-parse', '--short', $fb );
    chomp $sha;
    drop_fix_worktree( $wt, $br );
    AAPP::Logger::print_msg( 'NOTICE', "#$n landed on $fb ($sha)." );
    return ( RETURN_OK, $sha );
}

# Usage     : reapply_stash('12')
# Purpose   : Single checkout: re-applies the plan's work `hotfix` set aside for #<n> on top of the fix;
#             a conflict keeps the stash and says so.
# Returns   : RETURN_OK.
sub reapply_stash
{
    my ($n) = @_;
    my ( $ok, $buf ) = AAPP::Paths::git_capture( 'rev-parse', '--git-path', 'aapp_hotfix_stash' );
    chomp $buf;
    my ( $rc, $lines ) = $ok ? _read($buf) : (RETURN_NOT_FOUND);
    if ( $rc != RETURN_OK ) {
        return RETURN_OK;
    }
    my ($line) = grep { ( split( / /, $_ ) )[1] eq "#$n" } grep { / / } @{$lines};
    if ( !defined $line ) {
        return RETURN_OK;
    }
    my $sha = ( split( / /, $line ) )[0];
    my ( undef, $list ) = AAPP::Paths::git_capture( 'stash', 'list', '--format=%gd %H' );
    my ($ref) = map { ( split( / /, $_ ) )[0] } grep { ( split( / /, $_ ) )[1] eq $sha } grep { / / } split( /\n/, $list // '' );
    if ( !defined $ref ) {
        AAPP::Logger::print_msg( 'WARN', "The work set aside for #$n ($sha) is no longer in the stash list." );
    } elsif ( ( AAPP::Paths::git_capture( 'stash', 'apply', '-q', $ref ) )[0] ) {
        if ( !( AAPP::Paths::git_capture( 'stash', 'drop', '-q', $ref ) )[0] ) {
            AAPP::Logger::print_msg( 'WARN', "Applied, but could not drop $ref; drop it by hand." );
        }
        AAPP::Logger::print_msg( 'NOTICE', "Re-applied the plan's work set aside for #$n on top of the fix." );
    } else {
        AAPP::Logger::print_msg( 'WARN', "Re-applying the work set aside for #$n conflicts; it is kept as $ref ($sha). Resolve, then 'git stash drop $ref'." );
        return RETURN_OK;
    }
    return _write( $buf, [ grep { $_ ne $line } @{$lines} ] );
}

# Usage     : my @paths = unblock_plans('12', $sha)
# Purpose   : Removes #<n> from the Blocked On of the plans waiting on it; with the fix commit, only
#             those whose parent branch holds it (the others are named and wait). Without it (a
#             withdrawn issue), from every plan.
# Returns   : The changed plans' paths, relative to .plans.
sub unblock_plans
{
    my ( $n, $sha ) = @_;
    my $plans = AAPP::State::plans_root();
    my @paths;
    foreach my $pf ( grep { File::Basename::basename($_) !~ /^fix-/ } _current_plans($plans) ) {
        if ( !grep { $_ eq "#$n" } plan_blocked_ids($pf) ) {
            next;
        }
        if ( defined $sha && !fix_in_parent( $pf, $sha ) ) {
            my $pid    = AAPP::State::plan_field( $pf, 'Plan ID' ) // '';
            my $parent = issue_plan_parent($pf) // '';
            AAPP::Logger::print_msg( 'INFO', "$pid stays blocked: #${n}'s fix (`$sha`) is not yet in its parent branch '$parent'; 'aapp status' unblocks it once it is." );
            next;
        }
        if ( plan_unblock( $pf, $n ) == RETURN_OK ) {
            push @paths, 'current/' . File::Basename::basename($pf);
        }
    }
    return @paths;
}

# Usage     : my ($rc, \@touched, $summary) = archive_active('12', $sha | 'aborted', $summary, $subject, $mini, $entry)
# Purpose   : One commit that takes an active issue out of the backlog: the row moves to the archive,
#             the plans blocked on it resume, an open mini plan goes, set-aside work comes back. An empty
#             summary with a mini plan becomes its changelog entry.
# Returns   : (RETURN_OK, \@touched_plan_paths, $summary); (RETURN_ERROR).
sub archive_active
{
    my ( $n, $cell, $summary, $subject, $mp, $entry ) = @_;
    my @touched = unblock_plans( $n, $cell eq 'aborted' ? undef : $cell );
    my @names   = map { AAPP::State::plan_field( AAPP::State::plans_root() . "/$_", 'Plan ID' ) // '' } @touched;
    if ( ( $summary // '' ) eq '' && defined $mp ) {
        $summary = ( $entry // '' ) . ( @names ? '; unblocks ' . join( ', ', @names ) : '' );
    }
    if ( $ENV{AAPP_LEDGER_OFFLINE} ) {
        offline_keep_closed_row($n);
    }
    if ( ledger_archive_row( $n, $cell, $summary // '' ) != RETURN_OK ) {
        return (RETURN_ERROR);
    }
    my @paths = ( AAPP::State::ledger_commit_paths(), @touched );
    if ( defined $mp ) {
        unlink($mp);
        push @paths, "current/fix-$n.md";
    }
    reapply_stash($n);
    if ( @paths && AAPP::CommitEngine::plans_commit( $subject, @paths ) != RETURN_OK ) {
        return (RETURN_ERROR);
    }
    if ( $ENV{AAPP_LEDGER_OFFLINE} ) {
        offline_commit("$subject, offline");
    }
    return ( RETURN_OK, \@touched, $summary );
}

# Usage     : report_unblocked(@touched)
# Purpose   : Which of the plans resumed (and where to rebase), which still wait.
# Returns   : RETURN_OK.
sub report_unblocked
{
    my (@touched) = @_;
    my $plans = AAPP::State::plans_root();
    foreach my $p (@touched) {
        my $pf   = "$plans/$p";
        my $name = File::Basename::basename( $p, '.md' );
        if ( AAPP::Config::plan_status_is( $pf, 'blocked' ) ) {
            print STDOUT "   $name is still blocked: " . ( AAPP::State::plan_field( $pf, 'Blocked On' ) // '' ) . "\n";
            next;
        }
        my $wt = AAPP::State::plan_field( $pf, 'Worktree' );
        print STDOUT "   $name is unblocked."
            . ( defined $wt ? " Next: in $wt, rebase the plan branch onto its parent branch '" . ( issue_plan_parent($pf) // '' ) . "'." : '' ) . "\n";
    }
    return RETURN_OK;
}

# Usage     : notice_listing_plans(@files)
# Purpose   : One line per other plan in development or blocked whose Target Files include a fixed file:
#             it picks the fix up at its next rebase. Writes nothing.
# Returns   : RETURN_OK.
sub notice_listing_plans
{
    my (@files) = @_;
    my %fixed = map { $_ => 1 } @files;
    foreach my $pf ( grep { File::Basename::basename($_) !~ /^fix-/ } _current_plans( AAPP::State::plans_root() ) ) {
        if ( !AAPP::Config::plan_status_is( $pf, 'in-development', 'blocked' ) ) {
            next;
        }
        my $pid = ( AAPP::State::plan_field( $pf, 'Plan ID' ) // File::Basename::basename( $pf, '.md' ) ) =~ s/\s.*//r;
        AAPP::Logger::print_msg( 'INFO', "$pid also lists $_: it picks this fix up at its next rebase." ) foreach grep { $fixed{$_} } AAPP::State::plan_target_paths($pf);
    }
    return RETURN_OK;
}

# ------------------------------------------------------------------------------
# Plans blocked on an issue
# ------------------------------------------------------------------------------

# Usage     : my ($ids, $was, $perm) = blocked_on_parse($text_after_label)
# Purpose   : Reads a '* **Blocked On:**' value: its issue list, the recorded previous status, and the
#             permanent hotfix-limit marker ('#41, #42 (was ⚡ In Development); hotfix limit reached (…)').
# Returns   : (\@ids, $was, $perm); $was and $perm are '' when absent.
sub blocked_on_parse
{
    my ($rest) = @_;
    my ( $was, $perm ) = ( '', '' );
    my $at = index( $rest, 'hotfix limit reached' );
    if ( $at >= 0 ) {
        $perm = substr( $rest, $at );
        $rest = substr( $rest, 0, $at );
    }
    if ( $rest =~ /\(was ([^)]*)\)/ ) {
        $was = $1;
        $rest = substr( $rest, 0, $-[0] );
    }
    my @ids = grep { /^#(?:[0-9]+|[A-Z][A-Z0-9]*-[0-9]+)$/ } map { tr/ ;//dr } split( /,/, $rest );
    return ( \@ids, $was, $perm );
}

# Usage     : my $line = blocked_on_line(\@ids, $was, $perm)
# Purpose   : The '* **Blocked On:**' line for those fields.
# Returns   : The line.
sub blocked_on_line
{
    my ( $ids, $was, $perm ) = @_;
    my $out = join( ', ', @{$ids} );
    if ( $was ne '' ) {
        $out = $out ne '' ? "$out (was $was)" : "(was $was)";
    }
    if ( $perm ne '' ) {
        $out = $out ne '' ? "$out; $perm" : $perm;
    }
    return "* **Blocked On:** $out";
}

# Usage     : my $rc = plan_unblock($plan_file, '12')
# Purpose   : Removes #<n> from the plan's Blocked On list; when it empties and the block is not
#             permanent, restores the recorded previous status. No commit.
# Returns   : RETURN_OK; RETURN_NOT_FOUND when #<n> is not listed (nothing written); RETURN_ERROR.
sub plan_unblock
{
    my ( $pf, $n ) = @_;
    $n =~ s/^#//;
    my ( $rc, $lines ) = _read($pf);
    if ( $rc != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my ($at) = grep { $lines->[$_] =~ /^\* \*\*Blocked On:\*\*/ } 0 .. $#{$lines};
    if ( !defined $at ) {
        return RETURN_NOT_FOUND;
    }
    my ( $ids, $was, $perm ) = blocked_on_parse( $lines->[$at] =~ s/^\* \*\*Blocked On:\*\* ?//r );
    if ( !grep { $_ eq "#$n" } @{$ids} ) {
        return RETURN_NOT_FOUND;
    }
    my @left = grep { $_ ne "#$n" } @{$ids};
    if ( @left || $perm ne '' ) {
        $lines->[$at] = blocked_on_line( \@left, $was, $perm );
        return _write( $pf, $lines );
    }
    splice( @{$lines}, $at, 1 );
    if ( _write( $pf, $lines ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my $slug = $was ne '' ? AAPP::Config::plan_state_for_status_line("* **Status:** $was") : undef;
    if ( defined $slug ) {
        return AAPP::Config::plan_set_status( $pf, $slug );
    }
    my $name = File::Basename::basename( $pf, '.md' );
    AAPP::Logger::print_msg( 'WARN', "$name has no blockers left but no recorded previous status; set it with 'aapp refine'." );
    return RETURN_OK;
}

# Usage     : my $rc = plan_block_on($plan_file, '12')
# Purpose   : Sets the plan's Status to BLOCKED and adds #<n> to its Blocked On line (just after the
#             Status line), recording the status it had before on the first block. No commit.
# Returns   : RETURN_OK (nothing written when #<n> is already listed); RETURN_FAIL for a bad id or a
#             plan without a Status line; RETURN_ERROR.
sub plan_block_on
{
    my ( $pf, $n ) = @_;
    $n =~ s/^#//;
    my $status = AAPP::Config::plan_status_line($pf);
    if ( !AAPP::State::issue_id_valid($n) || !defined $status ) {
        return RETURN_FAIL;
    }
    my $prev  = $status =~ s/^.*?\*\*Status:\*\* ?//r;
    my $value = AAPP::State::plan_field( $pf, 'Blocked On' );
    my $line;
    if ( defined $value ) {
        my ( $ids, $was, $perm ) = blocked_on_parse($value);
        if ( grep { $_ eq "#$n" } @{$ids} ) {
            return RETURN_OK;
        }
        $line = blocked_on_line( [ @{$ids}, "#$n" ], $was, $perm );
    } elsif ( AAPP::Config::plan_status_is( $pf, 'blocked' ) ) {
        $line = blocked_on_line( ["#$n"], '', '' );
    } else {
        $line = blocked_on_line( ["#$n"], $prev, '' );
    }
    my $rc = AAPP::Config::plan_set_status( $pf, 'blocked' );
    if ( $rc != RETURN_OK ) {
        return $rc;
    }
    my ( $r_rc, $lines ) = _read($pf);
    if ( $r_rc != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my @out;
    my $placed = 0;
    foreach my $l ( @{$lines} ) {
        if ( $l =~ /^\* \*\*Blocked On:\*\*/ ) {
            next;
        }
        push @out, $l;
        if ( !$placed && $l =~ /^\* \*\*Status:\*\*/ ) {
            push @out, $line;
            $placed = 1;
        }
    }
    return _write( $pf, \@out );
}

# Usage     : my @ids = hotfix_list($plan_file)
# Purpose   : The issues in the plan's '* **Emergency Hotfixes:**' line.
# Returns   : List of ids ('#<n>').
sub hotfix_list
{
    my ($pf) = @_;
    my $value = AAPP::State::plan_field( $pf, 'Emergency Hotfixes' ) // '';
    return grep { /^#(?:[0-9]+|[A-Z][A-Z0-9]*-[0-9]+)$/ } map { tr/ //dr } split( /,/, $value );
}

# Usage     : my $rc = record_hotfix($plan_file, '12')
# Purpose   : Adds #<n> to the plan's Emergency Hotfixes (append-only, no duplicates); the line goes
#             after the Status line the first time.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub record_hotfix
{
    my ( $pf, $n ) = @_;
    my @cur = hotfix_list($pf);
    if ( grep { $_ eq "#$n" } @cur ) {
        return RETURN_OK;
    }
    my ( $rc, $lines ) = _read($pf);
    if ( $rc != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my $line = '* **Emergency Hotfixes:** ' . join( ', ', @cur, "#$n" );
    my $want = @cur ? qr/^\* \*\*Emergency Hotfixes:\*\*/ : qr/^\* \*\*Status:\*\*/;
    my @out;
    my $done = 0;
    foreach my $l ( @{$lines} ) {
        if ( !$done && $l =~ $want ) {
            push @out, @cur ? $line : ( $l, $line );
            $done = 1;
            next;
        }
        push @out, $l;
    }
    return _write( $pf, \@out );
}

# Usage     : my $rc = mark_hotfix_limit($plan_file, \@ids)
# Purpose   : Makes the plan's block permanent: '; hotfix limit reached (<ids>)' on its Blocked On line.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub mark_hotfix_limit
{
    my ( $pf, $ids ) = @_;
    my ( $rc, $lines ) = _read($pf);
    if ( $rc != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my $list = join( ', ', @{$ids} );
    foreach my $l ( @{$lines} ) {
        if ( $l =~ /^\* \*\*Blocked On:\*\*/ ) {
            $l .= "; hotfix limit reached ($list)";
        }
    }
    return _write( $pf, $lines );
}

# Usage     : my $file = plan_file_for($plans_dir, 'P-12')
# Purpose   : The plan in current/ a buffer id names: its Plan ID, P-<n> for a bare number, its file
#             name, or a file name starting '<id>-' or 'P<n>-'.
# Returns   : The path, or undef.
sub plan_file_for
{
    my ( $plans, $want ) = @_;
    my $num = $want =~ s/^P-//r;
    foreach my $pf ( grep { File::Basename::basename($_) !~ /^fix-/ } _current_plans($plans) ) {
        my $base = File::Basename::basename( $pf, '.md' );
        my $pid  = ( AAPP::State::plan_field( $pf, 'Plan ID' ) // '' ) =~ s/\s.*//r;
        if ( $pid eq $want || $pid eq "P-$want" || $base eq $want || index( $base, "$want-" ) == 0 || index( $base, "P$num-" ) == 0 ) {
            return $pf;
        }
    }
    return;
}

# Usage     : my @ids = plan_blocked_ids($plan_file)
# Purpose   : The issues a plan waits for, from its Blocked On line.
# Returns   : List of ids ('#<n>').
sub plan_blocked_ids
{
    my ($pf) = @_;
    my $value = AAPP::State::plan_field( $pf, 'Blocked On' );
    if ( !defined $value ) {
        return ();
    }
    my ($ids) = blocked_on_parse($value);
    return @{$ids};
}

# Usage     : my $rc = issue_bring_fix_to_groups('12', $sha)
# Purpose   : For each plan blocked on #<n> whose parent is a group's feature branch: when the fix commit
#             is in the group's own parent, merges that parent into the feature branch (the merge the
#             group's `done` makes, made early). A conflict changes nothing and is said.
# Returns   : RETURN_OK.
sub issue_bring_fix_to_groups
{
    my ( $n, $sha ) = @_;
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans ) {
        return RETURN_OK;
    }
    my @current = _current_plans($plans);
    my %seen;
    foreach my $pf ( grep { File::Basename::basename($_) !~ /^fix-/ } @current ) {
        if ( !grep { $_ eq "#$n" } plan_blocked_ids($pf) ) {
            next;
        }
        my $parent = AAPP::State::plan_base_branch($pf);
        if ( !defined $parent ) {
            next;
        }
        my ($gf) = grep { AAPP::State::is_group_plan($_) && ( AAPP::State::plan_field( $_, 'Feature Branch' ) // '' ) eq $parent } @current;
        if ( !defined $gf || $seen{$gf}++ || ( AAPP::Config::plan_status_slug($gf) // '' ) ne 'in-development' ) {
            next;
        }
        my $gparent = AAPP::State::plan_base_branch($gf);
        my $gref    = defined $gparent ? AAPP::State::branch_ref($gparent) : undef;
        if ( !defined $gref ) {
            next;
        }
        my ($landed) = AAPP::Paths::git_capture( 'merge-base', '--is-ancestor', "$sha^{commit}", $gref );
        my ($there)  = AAPP::Paths::git_capture( 'merge-base', '--is-ancestor', "$sha^{commit}", $parent );
        if ( !$landed || $there ) {
            next;
        }
        if ( AAPP::Plan::group_merge_parent($gf) == RETURN_OK ) {
            my $gid = AAPP::State::plan_field( $gf, 'Plan ID' ) // File::Basename::basename( $gf, '.md' );
            AAPP::Logger::print_msg( 'NOTICE', "Merged '$gparent' into '$parent': #${n}'s fix is there for the members of $gid." );
        } else {
            AAPP::Logger::print_msg( 'WARN', "'$gparent' does not merge cleanly into '$parent': #${n}'s fix is not there yet. "
                . "Resolve the merge on '$parent'; 'aapp status' then unblocks the plans that wait for it." );
        }
    }
    return RETURN_OK;
}

# Usage     : if ( fix_in_parent($plan_file, $sha) ) { ... }
# Purpose   : Tells whether a fix commit is reachable from the plan's parent branch (recognised by its
#             commit only: a squash, cherry-pick or rebase gives it another). No parent: nothing to wait for.
# Returns   : 1 or 0.
sub fix_in_parent
{
    my ( $pf, $sha ) = @_;
    my $parent = issue_plan_parent($pf);
    my $ref    = defined $parent ? AAPP::State::branch_ref($parent) : undef;
    if ( !defined $ref ) {
        return 1;
    }
    my ($in) = AAPP::Paths::git_capture( 'merge-base', '--is-ancestor', "$sha^{commit}", $ref );
    return $in ? 1 : 0;
}

# Usage     : my $rc = issue_unblock_landed($quiet)
# Purpose   : A plan blocked on a closed issue resumes once the fix commit is in its parent branch (or
#             the issue was withdrawn or closed on the tracker). One commit for the plans it changes;
#             without $quiet, a plan still waiting gets a line naming the commit and the branch.
# Returns   : RETURN_OK, or RETURN_ERROR when the commit fails.
sub issue_unblock_landed
{
    my ($quiet) = @_;
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans ) {
        return RETURN_ERROR;
    }
    my @paths;
    foreach my $pf ( grep { File::Basename::basename($_) !~ /^fix-/ } _current_plans($plans) ) {
        my $pid = AAPP::State::plan_field( $pf, 'Plan ID' ) // File::Basename::basename( $pf, '.md' );
        $pid =~ s/\s.*//;
        foreach my $id ( plan_blocked_ids($pf) ) {
            my $n = $id =~ s/^#//r;
            if ( ( AAPP::State::ledger_locate($n) // '' ) ne 'archive' ) {
                next;
            }
            my $commit = ( AAPP::State::ledger_cell( $n, 'commit', 'archive' ) // '' ) =~ tr/`//dr;
            my $parent = issue_plan_parent($pf) // '';
            if ( $commit eq 'aborted' || $commit eq 'tracker' || fix_in_parent( $pf, $commit ) ) {
                if ( plan_unblock( $pf, $n ) != RETURN_OK ) {
                    next;
                }
                my $rel = 'current/' . File::Basename::basename($pf);
                push @paths, $rel if !grep { $_ eq $rel } @paths;
                my $how = $commit eq 'aborted' ? 'the issue was withdrawn'
                    : $commit eq 'tracker' ? 'it was closed on the tracker with no fix to wait for'
                    : "its fix (`$commit`) is in '$parent'";
                AAPP::Logger::print_msg( 'NOTICE', "$pid no longer waits for #$n: $how." );
            } elsif ( !$quiet ) {
                my $from = AAPP::State::ledger_branch($n) // issue_dev_branch() // '';
                AAPP::Logger::print_msg( 'INFO', "$pid waits for #$n: fixed on '$from' (`$commit`), not yet in '$parent'. "
                    . "It resumes once '$parent' holds that commit (a merge keeps it; a squash, cherry-pick or rebase does not: 'aapp refine $pid unblocked $n')." );
            }
        }
    }
    if ( !@paths ) {
        return RETURN_OK;
    }
    return AAPP::CommitEngine::plans_commit( 'issue(unblock): fix reached the parent branch', @paths ) == RETURN_OK ? RETURN_OK : RETURN_ERROR;
}

1;
