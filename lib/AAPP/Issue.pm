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
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR RETURN_NOT_FOUND ISSUE_TEXT_MAX_LINES DEFAULT_SUBJECT_MAX_LEN
    ISSUE_SYMPTOM_MAX DEFAULT_ISSUE_FIX_WAIT DEFAULT_OFFLINE_ID_OFFSET DEFAULT_ISSUE_SYNC_WINDOW DEFAULT_ISSUE_CACHE_MAX
    DEFAULT_FIX_MAX_FILES DEFAULT_FIX_MAX_LINES DEFAULT_FIX_COLLISION ISSUE_SEVERITIES ISSUE_TYPE_MAX_LEN STATE_HOME_DEFAULT DEFAULT_REMOTE);
use AAPP::Attribution    ();
use AAPP::Cache          ();
use AAPP::CommitEngine   ();
use AAPP::IssueId        ();
use AAPP::Config         ();
use AAPP::Doc::Group     ();
use AAPP::Doc::Head      ();
use AAPP::Doc::Targets   ();
use AAPP::Health         ();
use AAPP::HookDispatcher ();
use AAPP::Implemented    ();
use AAPP::JSON           ();
use AAPP::Lease          ();
use AAPP::Ledger         ();
use AAPP::Ledger::Issues ();
use AAPP::Ledger::IssueQueue ();
use AAPP::Logger         ();
use AAPP::MiniPlan       ();
use AAPP::Paths          ();
use AAPP::Plan           ();
use AAPP::Rebase         ();
use AAPP::State          ();
use AAPP::Util           ();
use AAPP::Git            ();
use AAPP::Git::Refs      ();
use AAPP::Git::History   ();
use AAPP::Git::Index     ();
use AAPP::Git::Worktree  ();

# The shared issue domain: the issue lookups across the ledgers and the one writer of the issue
# ledgers, the work queue, the archive and the issue-text store, for the words of `aapp issue` and the
# plan words that touch an issue. Every issue ledger is read and written through AAPP::Ledger::Issues.

# The empty ledgers a clone without them is given.
our %EMPTY_LEDGER = (
    issues  => [ '# 🐛 Issues: Active Technical Backlog', '', AAPP::Ledger::Issues::active_table() ],
    archive => [ '# 🏛️ Master Issue Archive Ledger',       '', AAPP::Ledger::Issues::archive_table() ],
    roadmap => [ '# 🗺️ Issue Work Queue', '', '## 🧱 Plan Blockers', '', '## 📋 Queued', '### 🔺 Urgent', '### Normal', '### Low' ],
);

# The changing cells of an active row, by the header of their column.
our %CELL_COLUMN = ( link => 'Target Plan / Fix', status => 'Status', branch => 'Branch' );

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

# ------------------------------------------------------------------------------
# Files
# ------------------------------------------------------------------------------

# Usage     : my ($rc, $lines) = _read($file)
# Purpose   : A ledger's lines (without newlines), read from disk, not from AAPP::State's cache.
# Returns   : (RETURN_OK, \@lines), (RETURN_NOT_FOUND, '') when the file is missing, or (RETURN_ERROR, message).
sub _read
{
    my ($file) = @_;
    if ( !defined $file || !-f $file ) {
        return ( RETURN_NOT_FOUND, '' );
    }
    my $fh;
    if ( !open( $fh, '<:encoding(UTF-8)', $file ) ) {
        return ( RETURN_ERROR, "Cannot read $file: $!" );
    }
    my @lines = <$fh>;
    close($fh);
    chomp(@lines);
    return ( RETURN_OK, \@lines );
}

# Usage     : my ( $rc, $message ) = _write($file, \@lines [, $mode])
# Purpose   : Replaces a file with the lines (through a temporary file, so a failure leaves it whole),
#             with the given permissions when named, and tells AAPP::State to read it again.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub _write
{
    my ( $file, $lines, $mode ) = @_;
    my $tmp = "$file.aapp-issue.$$";
    my $fh;
    my $old = defined $mode ? umask(077) : undef;
    my $opened = open( $fh, '>:encoding(UTF-8)', $tmp );
    umask($old) if defined $old;
    if ( !$opened ) {
        return ( RETURN_ERROR, "Cannot write $tmp: $!" );
    }
    print {$fh} map {"$_\n"} @{$lines};
    if ( !close($fh) || ( defined $mode && !chmod( $mode, $tmp ) ) || !rename( $tmp, $file ) ) {
        my $why = "Cannot write $file: $!";
        unlink($tmp);
        return ( RETURN_ERROR, $why );
    }
    AAPP::Cache::forget($file);
    return ( RETURN_OK, '' );
}

# Usage     : my $message = _missing($file)
# Purpose   : The message for a ledger that is not there.
# Returns   : The message.
sub _missing
{
    my ($file) = @_;
    return 'Ledger not found: ' . ( $file // 'not inside a Git repository' ) . '.';
}

# Usage     : my $day = today()
# Purpose   : Today's date as the ledgers write it.
# Returns   : 'YYYY-MM-DD'.
sub today
{
    return POSIX::strftime( '%Y-%m-%d', localtime );
}

# Usage     : my ( $rc, $message ) = ledger_ensure_files()
# Purpose   : Writes each of the three ledgers that is missing, empty (a clone whose ledgers are ignored
#             has none until its first sync).
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub ledger_ensure_files
{
    foreach my $which (qw(issues archive roadmap)) {
        my $file = AAPP::Paths::ledger_file( $AAPP::Paths::ISSUE_LEDGERS{$which} );
        if ( !defined $file ) {
            return ( RETURN_ERROR, 'Issue ledgers: not inside a Git repository.' );
        }
        if ( -f $file ) {
            next;
        }
        File::Path::make_path( File::Basename::dirname($file), { error => \my $err } );
        my ( $rc, $why ) = _write( $file, $EMPTY_LEDGER{$which} );
        if ( $rc != RETURN_OK ) {
            return ( $rc, $why );
        }
    }
    return ( RETURN_OK, '' );
}

# ------------------------------------------------------------------------------
# Lookups: every issue ledger is read through AAPP::Ledger::Issues
# ------------------------------------------------------------------------------

# Usage     : my @issues = ledger_issues($file)
# Purpose   : The parsed rows of one issue ledger, in file order; none when the file is not there.
# Returns   : The list of AAPP::Ledger::Issues parse hashes.
sub ledger_issues
{
    my ($file) = @_;
    return () if !defined $file || !-f $file;
    return AAPP::Ledger::Issues::issues($file);
}

# Usage     : my $issue = ledger_issue($file, '46')
# Purpose   : The parsed row of an issue id in one issue ledger.
# Returns   : The parse hash, or undef when the file or the row is not there.
sub ledger_issue
{
    my ( $file, $n ) = @_;
    return if !defined $file || !-f $file;
    return AAPP::Ledger::Issues::find( $file, $n );
}

# Usage     : my @ids = ledger_issue_ids($file)
# Purpose   : The issue ids of one issue ledger, as bodies, in file order; none when the file is not there.
# Returns   : The list.
sub ledger_issue_ids
{
    my ($file) = @_;
    return () if !defined $file || !-f $file;
    return AAPP::Ledger::Issues::ids($file);
}

# Usage     : my $issue = issue_active('46')
# Purpose   : #<n>'s row in the active ledger (the offline one while it is in use).
# Returns   : The parse hash, or undef.
sub issue_active
{
    my ($n) = @_;
    return ledger_issue( AAPP::Paths::issues_ledger(), $n );
}

# Usage     : my $issue = issue_archived('46')
# Purpose   : #<n>'s row in the archive: the live one, its overflow files, the release bundles' archives.
# Returns   : The parse hash, or undef.
sub issue_archived
{
    my ($n) = @_;
    foreach my $file ( AAPP::Paths::issues_archive_files() ) {
        my $issue = ledger_issue( $file, $n );
        return $issue if defined $issue;
    }
    return;
}

# Usage     : my @ids = active_ids() / archive_ids()
# Purpose   : The ids of the active ledger, or of every archive file (live, overflow, release bundles),
#             as bodies in file order.
# Returns   : The list.
sub active_ids
{
    return ledger_issue_ids( AAPP::Paths::issues_ledger() );
}

sub archive_ids
{
    return map { ledger_issue_ids($_) } AAPP::Paths::issues_archive_files();
}

# Usage     : my $issue = issue_row('46')
# Purpose   : #<n>'s active row: in the active ledger; else one staged offline; else the row of the id a
#             former offline id now has.
# Returns   : The parse hash, or undef when there is none.
sub issue_row
{
    my ($n) = @_;
    my $issue = issue_active($n);
    return $issue if defined $issue || $ENV{AAPP_LEDGER_OFFLINE};
    $issue = ledger_issue( AAPP::Paths::offline_ledger('issues_ledger'), $n );
    return $issue if defined $issue;
    my $real = _alias($n);
    return if !defined $real || $real eq $n;
    return issue_row($real);
}

# Usage     : my $where = issue_locate('46')
# Purpose   : Where an issue's row is: the active ledger, the archive (with its overflow and release
#             files), staged offline, or under the id a former offline id now has.
# Returns   : 'active', 'archive', or undef.
sub issue_locate
{
    my ($n) = @_;
    return 'active'  if defined issue_active($n);
    return 'archive' if defined issue_archived($n);
    return           if $ENV{AAPP_LEDGER_OFFLINE};
    my $offline = _offline_where($n);
    return $offline if defined $offline;
    my $real = _alias($n);
    return defined $real && $real ne $n ? issue_locate($real) : undef;
}

# Usage     : my $where = _offline_where('46')
# Purpose   : Where an issue staged offline is.
# Returns   : 'active', 'archive', or undef.
sub _offline_where
{
    my ($n) = @_;
    return 'active'  if defined ledger_issue( AAPP::Paths::offline_ledger('issues_ledger'),  $n );
    return 'archive' if defined ledger_issue( AAPP::Paths::offline_ledger('issues_archive'), $n );
    return;
}

# Usage     : my $real = _alias('900001')
# Purpose   : The id an issue has now when <n> is the temporary id it was logged under offline: from
#             its archive row ('logged offline as #<n>'), else this machine's alias list.
# Returns   : The id body, or undef when <n> is no former offline id.
sub _alias
{
    my ($n) = @_;
    my ($hit) = grep { $_->{summary} =~ /logged offline as #\Q$n\E(?:[^A-Za-z0-9-]|$)/ } ledger_issues( AAPP::Paths::issues_archive() );
    return $hit->{id} if defined $hit;
    my $common = AAPP::Paths::resolve()->{common_dir};
    return if !defined $common;
    my ( $rc, $lines ) = _read("$common/aapp_issue_aliases");
    return if $rc != RETURN_OK;
    my $real;
    foreach my $line ( @{$lines} ) {
        my ( $from, $to ) = split( /\t/, $line );
        $real = $to if defined $to && $from eq "#$n";
    }
    return if !defined $real;
    $real =~ s/^#//;
    return $real ne '' ? $real : undef;
}

# Usage     : my $branch = issue_named_branch('46')
# Purpose   : The branch #<n>'s row names, active or in the live archive.
# Returns   : The branch, or undef when none is named (the development branch is meant).
sub issue_named_branch
{
    my ($n) = @_;
    foreach my $file ( AAPP::Paths::issues_ledger(), AAPP::Paths::issues_archive() ) {
        my $issue = ledger_issue( $file, $n );
        return $issue->{branch} if defined $issue && $issue->{branch} ne '';
    }
    return;
}

# Usage     : my @map = issue_branch_map()
# Purpose   : The active rows that name a branch.
# Returns   : List of [id, branch] ('#312', 'release/1').
sub issue_branch_map
{
    my $file = AAPP::Paths::issues_ledger();
    return () if !defined $file || !-f $file;
    return AAPP::Ledger::Issues::branch_map($file);
}

# Usage     : my @issues = offline_issues()
# Purpose   : The active rows staged offline; none while the offline ledgers are in use.
# Returns   : The list of parse hashes.
sub offline_issues
{
    return () if $ENV{AAPP_LEDGER_OFFLINE};
    return ledger_issues( AAPP::Paths::offline_ledger('issues_ledger') );
}

# Usage     : my @ids = offline_ids('active'|'archive')
# Purpose   : The ids staged offline, active or archived, as bodies in file order.
# Returns   : The list.
sub offline_ids
{
    my ($which) = @_;
    return ledger_issue_ids( AAPP::Paths::offline_ledger( $which eq 'archive' ? 'issues_archive' : 'issues_ledger' ) );
}

# Usage     : my $line = issue_line($issue)
# Purpose   : An active row as one line, its cells as the ledger writes them (the Branch cell only when
#             a branch is named).
# Returns   : The line.
sub issue_line
{
    my ($issue) = @_;
    my $cells = AAPP::Ledger::Issues::active_render($issue);
    my @names = @AAPP::Ledger::Issues::ACTIVE_COLUMNS;
    pop @names if $cells->{$AAPP::Ledger::Issues::BRANCH} eq '';
    return '| ' . join( ' | ', map { AAPP::Ledger::cell_render( $cells->{$_} ) } @names ) . ' |';
}

# Usage     : if ( ledger_record_external() ) { ... }
# Purpose   : Tells whether a tracker keeps the record: the ledgers are in place but ignored by Git.
# Returns   : 1 when ignored, 0 otherwise.
sub ledger_record_external
{
    my $file = AAPP::Paths::issues_ledger();
    if ( !defined $file ) {
        return 0;
    }
    my $rel = AAPP::Paths::ledger_rel('issues_ledger');
    my $dir = $file =~ s{/\Q$rel\E$}{}r;
    my ( undef, $ignored ) = AAPP::Git::Index::is_ignored( $rel, { dir => $dir } );
    return $ignored ? 1 : 0;
}

# Usage     : my @paths = ledger_commit_paths('issues', 'archive')
# Purpose   : The named ledgers (all three by default) that exist and Git tracks, relative to the plans
#             worktree, for a plans commit; none while the offline ledgers are in use.
# Returns   : List of relative paths.
sub ledger_commit_paths
{
    my (@which) = @_;
    if ( $ENV{AAPP_LEDGER_OFFLINE} ) {
        return ();
    }
    if ( !@which ) {
        @which = qw(issues archive roadmap);
    }
    my @paths;
    foreach my $name (@which) {
        my $file = AAPP::Paths::ledger_file( $AAPP::Paths::ISSUE_LEDGERS{$name} );
        my $rel  = AAPP::Paths::ledger_rel( $AAPP::Paths::ISSUE_LEDGERS{$name} );
        if ( !defined $file || !-f $file ) {
            next;
        }
        my $dir = substr( $file, 0, length($file) - length($rel) - 1 );
        my ( undef, $ignored ) = AAPP::Git::Index::is_ignored( $rel, { dir => $dir } );
        if ($ignored) {
            next;
        }
        push @paths, $rel;
        if ( $name eq 'archive' ) {
            my $done = $file =~ s{/[^/]*$}{}r;
            push @paths, map { 'done/' . ( $_ =~ s{.*/}{}r ) } grep { -f } sort glob("\Q$done\E/000-issues-archive-*.md");
        }
    }
    return @paths;
}

# ------------------------------------------------------------------------------
# Records: what status and issue list show
# ------------------------------------------------------------------------------

# Usage     : my @records = issue_records(@ids)
# Purpose   : One record per active issue (the active ledger in recorded order, then those staged
#             offline), or the ids given, in that order. Fields as AAPP::Output::ISSUE_FIELDS names them.
# Returns   : List of hash refs.
sub issue_records
{
    my (@wanted) = @_;
    my %queue;
    foreach my $entry ( queue_entries() ) {
        $queue{"#$entry->{id}"} //= [ $entry->{level}, $entry->{date} ];
    }
    my %blocker = map { ( "#$_" => 1 ) } queue_blocker_ids();
    my %branch  = map { ( $_->[0] => $_->[1] ) } issue_branch_map();
    my %meta    = _issue_meta();
    my $counted = issue_notes_counted();
    my %counts  = $counted ? issue_text_counts() : ();

    my %records;
    my @order;
    my @sources = ( ( map { [ $_, 'local' ] } ledger_issues( AAPP::Paths::issues_ledger() ) ), ( map { [ $_, 'offline' ] } offline_issues() ) );
    foreach my $source (@sources) {
        my ( $issue, $where ) = @{$source};
        my $id = "#$issue->{id}";
        if ( exists $records{$id} ) {
            next;
        }
        my $st = $issue->{status} =~ s/`//gr;
        $st =~ s/^[^A-Za-z]*//;
        $st = lc $st;
        $st =~ s/ /-/g;
        my ( $plan, $blocks ) = ( '', '' );
        if ( $issue->{link} =~ /\[(P-[0-9]+)\]/ ) {
            $plan = $1;
        }
        if ( $plan ne '' && $issue->{link} =~ /^blocks / ) {
            ( $blocks, $plan ) = ( $plan, '' );
        }
        my ( $qsec, $qlv, $qd ) = ( '', '', '' );
        if ( $blocker{$id} ) {
            $qsec = 'blockers';
        } elsif ( exists $queue{$id} ) {
            ( $qsec, $qlv, $qd ) = ( 'queued', @{ $queue{$id} } );
        }
        my $m = $meta{$id} // [ '', '', '' ];
        $records{$id} = {
            id              => $id,
            severity        => lc $issue->{sev},
            type            => $issue->{type},
            status          => $st,
            logged          => $issue->{date},
            location        => $issue->{location},
            symptom         => $issue->{symptom},
            plan            => $plan,
            blocks          => $blocks,
            queue_section   => $qsec,
            queue_level     => $qlv,
            queued          => $qd,
            branch          => $branch{$id} // '',
            offline         => $where eq 'offline' ? 1 : 0,
            tracker_name    => $m->[0],
            tracker_url     => $m->[1],
            tracker_release => $m->[2],
            notes           => $counted ? ( $counts{$id} // 0 ) : '',
        };
        push @order, $id;
    }
    if (@wanted) {
        my @ids = map { /^#/ ? $_ : "#$_" } @wanted;
        return map { $records{$_} } grep { exists $records{$_} } @ids;
    }
    return map { $records{$_} } @order;
}

# Usage     : my %meta = _issue_meta()
# Purpose   : The tracker names a provider gave (the per-machine aapp_issue_meta file: id, name, url, release; '-' empty).
# Returns   : Hash of '#<n>' => [name, url, release].
sub _issue_meta
{
    my $file = AAPP::Paths::state_file('aapp_issue_meta');
    my %meta;
    if ( !defined $file ) {
        return %meta;
    }
    my ( $rc, $lines ) = _read($file);
    if ( $rc != RETURN_OK ) {
        return %meta;
    }
    foreach my $line ( @{$lines} ) {
        my @f = split( /\t/, $line, -1 );
        if ( @f < 1 || $f[0] eq '' ) {
            next;
        }
        $meta{ $f[0] } = [ map { ( !defined $_ || $_ eq '-' ) ? '' : $_ } @f[ 1 .. 3 ] ];
    }
    return %meta;
}

# Usage     : my @sorted = records_by_branch(\@records, $current, $dev, $fill)
# Purpose   : Once any issue names a branch, the records whose branch (their own, or $dev) is $current
#             come first; with $fill, a record naming no branch shows $dev. Otherwise unchanged.
# Returns   : The records, as new hash refs.
sub records_by_branch
{
    my ( $records, $current, $dev, $fill ) = @_;
    my @copies = map { { %{$_} } } @{$records};
    if ( !issue_branch_map() ) {
        return @copies;
    }
    my ( @first, @rest );
    foreach my $r (@copies) {
        my $b = $r->{branch} eq '' ? ( $dev // '' ) : $r->{branch};
        if ($fill) {
            $r->{branch} = $b;
        }
        if ( $b eq ( $current // '' ) ) {
            push @first, $r;
        } else {
            push @rest, $r;
        }
    }
    return ( @first, @rest );
}

# ------------------------------------------------------------------------------
# Rows
# ------------------------------------------------------------------------------

# Usage     : _keep(@files)
# Purpose   : After a write to a ledger no plans commit takes (one staged offline, or one a tracker
#             keeps), its lease ends with the write kept.
# Returns   : 1.
sub _keep
{
    my (@files) = @_;
    my $plans    = AAPP::State::plans_root();
    my $external = ledger_record_external();
    foreach my $file ( grep { defined && -e } @files ) {
        if ( $external || !defined $plans || index( $file, "$plans/" ) != 0 ) {
            AAPP::Lease::lease_release($file);
        }
    }
    return 1;
}

# Usage     : my ( $rc, $message ) = _ledger_write(\@files, sub { AAPP::Ledger::Issues::add(...) })
# Purpose   : One write of issue ledgers through AAPP::Ledger::Issues: a refusal it dies with becomes a
#             message; the files no plans commit takes keep the write (_keep).
# Returns   : What the write returns, or (RETURN_ERROR, message) when it died.
sub _ledger_write
{
    my ( $files, $code ) = @_;
    my ( $rc, $why ) = eval { $code->() };
    if ( !defined $rc ) {
        return ( RETURN_ERROR, ( $@ || 'the ledger write failed' ) =~ s/^AAPP: //r =~ s/\n\z//r );
    }
    _keep( @{$files} ) if $rc == RETURN_OK;
    return ( $rc, $why );
}

# Usage     : my ( $rc, $message ) = ledger_add_row({ id, sev, type, date, location, symptom, link, status, branch })
# Purpose   : Adds an active row at the end of the table, Incubated when no status is given.
# Returns   : (RETURN_OK, ''); (RETURN_NOT_FOUND, message) when the ledger is missing; (RETURN_ERROR, message).
sub ledger_add_row
{
    my ($issue) = @_;
    my $file = AAPP::Paths::issues_ledger();
    if ( !defined $file || !-f $file ) {
        return ( RETURN_NOT_FOUND, _missing($file) );
    }
    my %fields = ( status => AAPP::Config::issue_status_render('incubated'), %{$issue} );
    return _ledger_write( [$file], sub { AAPP::Ledger::Issues::add( $file, AAPP::Ledger::Issues::active_render( \%fields ) ) } );
}

# Usage     : my ( $rc, $message ) = ledger_set_cell($n, 'link'|'status'|'branch', $value)
# Purpose   : The cells of an active row that change over its life, as written; observation cells never
#             change. The Branch column is added by the first write that names a branch.
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, message) for another cell; (RETURN_NOT_FOUND, message) when
#             #<n> is not an active row; (RETURN_ERROR, message).
sub ledger_set_cell
{
    my ( $n, $which, $value ) = @_;
    if ( !defined $which || !exists $CELL_COLUMN{$which} ) {
        return ( RETURN_FAIL, "Only the link, status and branch cells of a row change (not '" . ( $which // '' ) . "')." );
    }
    my $file = AAPP::Paths::issues_ledger();
    if ( !defined $file || !-f $file ) {
        return ( RETURN_ERROR, _missing($file) );
    }
    if ( !defined ledger_issue( $file, $n ) ) {
        return ( RETURN_NOT_FOUND, "#$n is not an active row in ISSUES.md." );
    }
    return _ledger_write( [$file], sub { AAPP::Ledger::Issues::set_cell( $file, $n, $CELL_COLUMN{$which}, $value // '' ) } );
}

# Usage     : my ( $rc, $message ) = ledger_replace_row($n, { id, sev, type, date, location, symptom, link, status, branch })
# Purpose   : #<n>'s active row becomes the fields given; no other line changes.
# Returns   : (RETURN_OK, ''); (RETURN_NOT_FOUND, message) when there is no such row; (RETURN_ERROR, message).
sub ledger_replace_row
{
    my ( $n, $issue ) = @_;
    my $file = AAPP::Paths::issues_ledger();
    if ( !defined $file || !-f $file ) {
        return ( RETURN_ERROR, _missing($file) );
    }
    if ( !defined ledger_issue( $file, $n ) ) {
        return ( RETURN_NOT_FOUND, "#$n is not an active row in ISSUES.md." );
    }
    return _ledger_write( [$file], sub { AAPP::Ledger::Issues::replace( $file, $n, AAPP::Ledger::Issues::active_render($issue) ) } );
}

# Usage     : my ( $rc, $message ) = ledger_drop_row($n)
# Purpose   : #<n>'s active row and work-queue line go, without a trace in the archive (a row a
#             tracker's listing no longer brings).
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub ledger_drop_row
{
    my ($n) = @_;
    my $file = AAPP::Paths::issues_ledger();
    if ( defined ledger_issue( $file, $n ) ) {
        my ( $w_rc, $w_why ) = _ledger_write( [$file], sub { AAPP::Ledger::Issues::drop( $file, $n ) } );
        if ( $w_rc != RETURN_OK ) {
            return ( RETURN_ERROR, $w_why );
        }
    }
    return roadmap_prune($n);
}

# Usage     : my ( $rc, $message ) = mark_planned($n, $link) / mark_incubated($n, $link)
# Purpose   : A promoted issue's row names its plan and is Planned; the row of an issue whose plan was
#             aborted names the archived plan and is Incubated again.
# Returns   : (RETURN_OK, ''), or what ledger_set_cell returns.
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

# Usage     : my ( $rc, $message ) = _mark($n, $link, $slug)
# Purpose   : mark_planned's and mark_incubated's one write: the link cell, then the status cell.
# Returns   : (RETURN_OK, ''), or what ledger_set_cell returns.
sub _mark
{
    my ( $n, $link, $slug ) = @_;
    my ( $rc, $why ) = ledger_set_cell( $n, 'link', $link );
    if ( $rc != RETURN_OK ) {
        return ( $rc, $why );
    }
    return ledger_set_cell( $n, 'status', AAPP::Config::issue_status_render($slug) );
}

# Usage     : my ( $rc, $message ) = ledger_archive_row($n, $sha | 'aborted', $summary)
# Purpose   : Moves #<n>'s active row to the end of the archive (with the branch its fix landed on) and
#             prunes its work-queue line; past aapp.issueArchiveMax rows, the oldest move to the
#             overflow file. Does not commit.
# Returns   : (RETURN_OK, ''); (RETURN_NOT_FOUND, message) when #<n> is not active; (RETURN_ERROR, message).
sub ledger_archive_row
{
    my ( $n, $sha, $summary ) = @_;
    my $active  = AAPP::Paths::issues_ledger();
    my $archive = AAPP::Paths::issues_archive();
    if ( !defined $archive || !-f $archive ) {
        return ( RETURN_ERROR, 'Archive not found: ' . ( $archive // 'the archive ledger' ) );
    }
    if ( !defined ledger_issue( $active, $n ) ) {
        return ( RETURN_NOT_FOUND, "#$n is not an active row in " . ( $active // 'ISSUES.md' ) . '.' );
    }
    my $overflow = AAPP::Paths::issues_overflow( File::Basename::dirname( File::Basename::dirname($archive) ) );
    my ( $rc, $why ) = _ledger_write(
        [ $active, $archive, $overflow ],
        sub { AAPP::Ledger::Issues::archive( $active, $archive, $n, { date => today(), commit => $sha, summary => $summary // '' } ) }
    );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_ERROR, $why );
    }
    return roadmap_prune($n);
}

# ------------------------------------------------------------------------------
# The work queue (issues_road_map.md)
# ------------------------------------------------------------------------------

# Usage     : my @entries = queue_entries()
# Purpose   : The open queued lines of the work queue in board order, through AAPP::Ledger::IssueQueue. A
#             queue it cannot read gives none: Health's check_roadmap_sections names the fault.
# Returns   : The list of queued hashes { id, text, date, done, line, level }.
sub queue_entries
{
    my $file = AAPP::Paths::issues_queue();
    return () if !defined $file;
    my @entries = eval { AAPP::Ledger::IssueQueue::queued($file) };
    return @entries;
}

# Usage     : my @ids = queue_ids()   /   my @ids = queue_blocker_ids()
# Purpose   : The ids queued under Queued in board order (or under Plan Blockers in file order, an issue
#             blocking several plans once per line); none from a queue that cannot be read.
# Returns   : List of id bodies.
sub queue_ids { return map { $_->{id} } queue_entries(); }

sub queue_blocker_ids
{
    my $file = AAPP::Paths::issues_queue();
    return () if !defined $file;
    my @entries = eval { AAPP::Ledger::IssueQueue::blockers($file) };
    return map { $_->{id} } @entries;
}

# Usage     : my $level = queue_level('46')   /   my $date = queue_date('46')
# Purpose   : The level #<n> is queued at, or the date its line carries.
# Returns   : 'urgent', 'normal' or 'low' (or the date); undef when it is not queued (or has no date).
sub queue_level
{
    my ($n) = @_;
    my ($entry) = grep { $_->{id} eq $n } queue_entries();
    return defined $entry ? $entry->{level} : undef;
}

sub queue_date
{
    my ($n) = @_;
    my ($entry) = grep { $_->{id} eq $n } queue_entries();
    return defined $entry && $entry->{date} ne '' ? $entry->{date} : undef;
}

# Usage     : my ( $rc, $message ) = roadmap_queue_add($n, $text, $level, $day)
# Purpose   : Queues #<n> at the end of a level (normal by default) with the queue date (today by
#             default); an issue already queued moves there with its own line.
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, message) for an unknown level; (RETURN_NOT_FOUND, message)
#             without a work queue; (RETURN_ERROR, message) when it cannot be written.
sub roadmap_queue_add
{
    my ( $n, $text, $level, $day ) = @_;
    $level //= 'normal';
    if ( !exists $AAPP::Ledger::IssueQueue::HEADING{$level} ) {
        return ( RETURN_FAIL, "Unknown queue level '$level'." );
    }
    return _queue_write(
        sub {
            my ($file) = @_;
            return AAPP::Ledger::IssueQueue::queue_set( $file, $n, $level ) if defined AAPP::Ledger::IssueQueue::level_of( $file, $n );
            return AAPP::Ledger::IssueQueue::queue_add( $file, { id => $n, text => $text, date => $day // today() }, $level );
        }
    );
}

# Usage     : my ( $rc, $message ) = roadmap_add_blocker($n, $text, $plan_id)
# Purpose   : Appends '- [ ] #<n> -> <text> (blocks <plan>)' to Plan Blockers.
# Returns   : (RETURN_OK, ''); (RETURN_NOT_FOUND, message) without a work queue; (RETURN_ERROR, message)
#             when it cannot be written.
sub roadmap_add_blocker
{
    my ( $n, $text, $plan ) = @_;
    return _queue_write( sub { return AAPP::Ledger::IssueQueue::blocker_add( $_[0], { id => $n, text => $text, plan => $plan } ) } );
}

# Usage     : my ( $rc, $message ) = roadmap_prune($n | 'resolved', [$file])
# Purpose   : Removes every work-queue line of #<n>, or of each issue whose line is ticked; an emptied
#             board is valid.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message); a missing work queue changes nothing.
sub roadmap_prune
{
    my ( $which, $file ) = @_;
    $file //= AAPP::Paths::issues_queue();
    return ( RETURN_OK, '' ) if !defined $file || !-f $file;
    return _queue_write(
        sub {
            my @ids = $which eq 'resolved' ? AAPP::Ledger::IssueQueue::done_ids( $_[0] ) : ($which);
            foreach my $id (@ids) {
                my ( $rc, $why ) = AAPP::Ledger::IssueQueue::prune( $_[0], $id );
                return ( $rc, $why ) if $rc != RETURN_OK;
            }
            return ( RETURN_OK, '' );
        },
        $file
    );
}

# Usage     : my ( $rc, $message ) = _queue_write(sub { my ($file) = @_; ...; return ( $rc, $message ) } [, $file])
# Purpose   : Runs a write of AAPP::Ledger::IssueQueue on the work queue, its refusal (a missing heading,
#             a malformed line) as a message; a queue no plans commit takes keeps the write (_keep).
# Returns   : What the write returns; (RETURN_NOT_FOUND, message) without the file; (RETURN_ERROR,
#             message) when the write dies.
sub _queue_write
{
    my ( $code, $file ) = @_;
    $file //= AAPP::Paths::issues_queue();
    return ( RETURN_NOT_FOUND, _missing($file) ) if !defined $file || !-f $file;
    my @r = eval { $code->($file) };
    my $died = @r ? undef : $@;
    _keep($file);
    return ( RETURN_ERROR, $died =~ s/^AAPP: //r =~ s/\n\z//r ) if defined $died;
    return @r[ 0, 1 ];
}

# ------------------------------------------------------------------------------
# The issue-text store (description and notes, outside Git)
# ------------------------------------------------------------------------------

# Usage     : my $path = issue_text_file()
# Purpose   : The project's issue text store: <state dir>/aapp/<key>/issues-data.md, the key from the
#             remote URL, or the checkout's folder name without a remote.
# Returns   : The path (it may not exist).
sub issue_text_file
{
    my $base = $ENV{AAPP_STATE_DIR} // $ENV{XDG_STATE_HOME} // ( ( $ENV{HOME} // '' ) . '/' . STATE_HOME_DEFAULT );
    my $name = AAPP::Config::get('aapp.remote') // DEFAULT_REMOTE;
    my $url = AAPP::Config::remote_url($name) // '';
    my $key;
    if ( $url ne '' ) {
        $key = $url;
        $key =~ s{^[a-z+]+://}{};
        $key =~ s{^[^/@]*@}{};
        $key =~ s{\.git$}{};
    } else {
        my $primary = AAPP::Paths::resolve()->{primary_root} // '';
        $key = $primary =~ s{.*/}{}r;
    }
    {
        use bytes;
        $key =~ s/[^A-Za-z0-9._-]/-/g;
    }
    $key =~ s/-+/-/g;
    $key =~ s/^-//;
    $key =~ s/-$//;
    if ( $key eq '' ) {
        $key = 'project';
    }
    return "$base/aapp/$key/issues-data.md";
}

# Usage     : my ($rc, $text) = issue_text_get('46')
# Purpose   : The description and notes of #<n>, in the order written, each under a '[...]' line naming it.
# Returns   : (RETURN_OK, $text) ('' when there is none), or (RETURN_ERROR, undef) when the store cannot be read.
sub issue_text_get
{
    my ($n) = @_;
    my $file = issue_text_file();
    if ( !-e $file ) {
        return ( RETURN_OK, '' );
    }
    my $lines = AAPP::Cache::file_lines($file);
    if ( !defined $lines ) {
        return ( RETURN_ERROR, undef );
    }
    my $on   = 0;
    my $seen = 0;
    my $held = 0;
    my @out;
    foreach my $line ( @{$lines} ) {
        if ( $line =~ /^## #/ ) {
            $on = $line eq "## #$n" ? 1 : 0;
            next;
        }
        if ( !$on ) {
            next;
        }
        if ( $line =~ /^### (.*)$/ ) {
            if ($seen) {
                push @out, '';
            }
            push @out, "[$1]";
            $seen = 1;
            $held = 0;
            next;
        }
        if ( $line =~ /^\s*$/ ) {
            $held++;
            next;
        }
        while ( $held > 0 ) {
            push @out, '';
            $held--;
        }
        push @out, $line =~ /^ ###? / ? substr( $line, 1 ) : $line;
    }
    if ( !@out ) {
        return ( RETURN_OK, '' );
    }
    return ( RETURN_OK, join( "\n", @out ) . "\n" );
}

# Usage     : my %counts = issue_text_counts()
# Purpose   : How many entries (description and notes) the store holds per issue; no text is read out.
# Returns   : Hash of '#<n>' => count.
sub issue_text_counts
{
    my $file = issue_text_file();
    my %counts;
    my $id = '';
    foreach my $line ( @{ AAPP::Cache::file_lines($file) // [] } ) {
        if ( $line =~ /^## (#.*)$/ ) {
            $id = $1;
            next;
        }
        if ( $line =~ /^### / && $id ne '' ) {
            $counts{$id}++;
        }
    }
    return %counts;
}

# Usage     : if ( issue_notes_counted() ) { ... }
# Purpose   : Tells whether the kit's store holds every description and note: no aapp-issue-tracker provider is installed.
# Returns   : 1 when counted here, 0 otherwise.
sub issue_notes_counted
{
    my $root = AAPP::Paths::resolve()->{root} // '.';
    return -d "$root/.agents/skills/aapp-issue-tracker" ? 0 : 1;
}

# Usage     : my ( $rc, $message ) = issue_text_add($n, 'description'|'note', $text, $author)
# Purpose   : Appends a description or a dated, signed note of #<n> to the per-project store (directory
#             0700, file 0600); a text line that looks like one of the store's headings is indented.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message) when the store cannot be written.
sub issue_text_add
{
    my ( $n, $kind, $text, $author ) = @_;
    my $file = issue_text_file();
    my $dir  = File::Basename::dirname($file);
    File::Path::make_path( $dir, { error => \my $err } );
    if ( !-d $dir || !chmod( 0700, $dir ) ) {
        return ( RETURN_ERROR, "Cannot create $dir." );
    }
    my ( $rc, $lines ) = _read($file);
    if ( $rc == RETURN_ERROR ) {
        return ( $rc, $lines );
    }
    $lines = [] if $rc != RETURN_OK;
    my $head = $kind eq 'description' ? '### description' : '### note ' . today() . ' ' . ( $author // 'unknown' );
    push @{$lines}, "## #$n", $head, map { s/^(#{2,3} )/ $1/r } split( /\n/, $text // '', -1 );
    push @{$lines}, '';
    return _write( $file, $lines, 0600 );
}

# Usage     : my ( $rc, $message ) = issue_text_rename($old, $new)
# Purpose   : The store's entries of #<old> become #<new>'s (an offline id given its real one).
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub issue_text_rename
{
    my ( $old, $new ) = @_;
    my $file = issue_text_file();
    my ( $rc, $lines ) = _read($file);
    if ( $rc != RETURN_OK ) {
        return $rc == RETURN_ERROR ? ( $rc, $lines ) : ( RETURN_OK, '' );
    }
    return _write( $file, [ map { $_ eq "## #$old" ? "## #$new" : $_ } @{$lines} ], 0600 );
}

# Usage     : my ( $rc, $message ) = ledger_alias_add($temp, $real)
# Purpose   : Remembers on this machine that the offline id #<temp> is now #<real>.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub ledger_alias_add
{
    my ( $temp, $real ) = @_;
    my $common = AAPP::Paths::resolve()->{common_dir};
    if ( !defined $common ) {
        return ( RETURN_ERROR, 'Not inside a Git repository.' );
    }
    my $file = "$common/aapp_issue_aliases";
    my ( $rc, $lines ) = _read($file);
    if ( $rc == RETURN_ERROR ) {
        return ( $rc, $lines );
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
        my $path = AAPP::Paths::ledger_file( $AAPP::Paths::ISSUE_LEDGERS{$which} );
        AAPP::Cache::forget($path) if defined $path;
    }
    return RETURN_OK;
}

# Usage     : my ( $rc, $message ) = issue_lock()
# Purpose   : Takes the `issue` lock, waiting up to aapp.issueFixWait minutes.
# Returns   : What AAPP::Paths::lock_acquire returns.
sub issue_lock
{
    my $minutes = AAPP::Config::get('aapp.issueFixWait') // '';
    if ( $minutes !~ /^[0-9]+$/ ) {
        $minutes = DEFAULT_ISSUE_FIX_WAIT;
    }
    return AAPP::Paths::lock_acquire( 'issue', $minutes * 60, 'issue', 'aapp.issueFixWait' );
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

# Usage     : my ( $rc, $message ) = offline_mount($quiet)
# Purpose   : Creates or mounts the .offline worktree on orphan branch `offline`, with its ledgers and
#             outbox, and lists `.offline/` in info/exclude (no commit on any shared branch).
# Returns   : (RETURN_OK, what was done; '' when $quiet), or (RETURN_FAIL or RETURN_ERROR, message).
sub offline_mount
{
    my ($quiet) = @_;
    my $paths = AAPP::Paths::resolve();
    my $dir   = $paths->{offline_dir};
    if ( !defined $dir ) {
        return ( RETURN_ERROR, 'Not inside a Git repository.' );
    }
    my $exclude = "$paths->{common_dir}/info/exclude";
    File::Path::make_path( File::Basename::dirname($exclude), { error => \my $err } );
    my ( $rc, $lines ) = _read($exclude);
    if ( $rc == RETURN_ERROR ) {
        return ( $rc, $lines );
    }
    if ( $rc != RETURN_OK || !grep { $_ eq '.offline/' } @{$lines} ) {
        open( my $fh, '>>', $exclude ) or return ( RETURN_ERROR, "Cannot write $exclude: $!" );
        print {$fh} ".offline/\n";
        close($fh);
    }
    my $said = '.offline is already mounted.';
    if ( -e "$dir/.git" ) {
        # Mounted before: nothing to add.
    } elsif ( -e $dir ) {
        return ( RETURN_FAIL, "'$dir' exists and is not the offline worktree; move it away first." );
    } else {
        # The kit mount on its orphan branch `offline`, created when missing.
        my ($added) = AAPP::Git::Worktree::mount_orphan( '.offline', 'offline' );
        if ( $added != RETURN_OK ) {
            return ( RETURN_ERROR, "Could not mount .offline on branch 'offline': " . AAPP::Git::last_error() );
        }
        $said = "Mounted .offline on branch 'offline' (never pushed).";
    }
    File::Path::make_path( "$dir/current", "$dir/done", { error => \my $dir_err } );
    if ( !-d "$dir/current" || !-d "$dir/done" ) {
        return ( RETURN_ERROR, "Could not create $dir/current and $dir/done." );
    }
    {
        local @ENV{qw(AAPP_LEDGER_ISSUES AAPP_LEDGER_ARCHIVE AAPP_LEDGER_ROADMAP AAPP_LEDGER_OFFLINE)};
        AAPP::Paths::ledger_use_offline();
        my ( $e_rc, $e_why ) = ledger_ensure_files();
        if ( $e_rc != RETURN_OK ) {
            return ( $e_rc, $e_why );
        }
    }
    if ( !-f "$dir/outbox" ) {
        open( my $fh, '>', "$dir/outbox" ) or return ( RETURN_ERROR, "Cannot write $dir/outbox: $!" );
        close($fh);
    }
    offline_commit('chore: offline worktree');
    return ( RETURN_OK, $quiet ? '' : $said );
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
    my ($added) = AAPP::Git::Index::stage( [], { all => 1, dir => $dir } );
    if ( $added != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my ($done) = AAPP::Git::Index::commit( $subject, { dir => $dir, hooks => 0, sign => 0, nothing_ok => 1, id => 0 } );
    return $done == RETURN_OK ? RETURN_OK : RETURN_ERROR;
}

# Usage     : my $rc = offline_keep_closed_row('1001')
# Purpose   : Keeps an offline issue's active row in .offline/closed.rows before it leaves for the
#             offline archive: the tracker gets the whole active row at the sync.
# Returns   : RETURN_OK, or RETURN_ERROR when the file cannot be written.
sub offline_keep_closed_row
{
    my ($n) = @_;
    my $dir   = AAPP::Paths::resolve()->{offline_dir};
    my $issue = issue_row($n);
    if ( !defined $dir || !defined $issue ) {
        return RETURN_OK;
    }
    my $file = "$dir/closed.rows";
    if ( !-f $file ) {
        my ( $w_rc, $w_why ) = _write( $file, [ '# Issues closed offline', '', AAPP::Ledger::Issues::active_table() ] );
        return RETURN_ERROR if $w_rc != RETURN_OK;
    }
    my ($rc) = _ledger_write( [$file], sub { AAPP::Ledger::Issues::add( $file, AAPP::Ledger::Issues::active_render($issue) ) } );
    return $rc == RETURN_OK ? RETURN_OK : RETURN_ERROR;
}

# Usage     : my ( $rc, $message ) = archive_add_row({ id, sev, type, opened, location, symptom, resolved, commit, summary })
# Purpose   : Adds a row at the end of the main archive (an offline issue closed before the sync,
#             published under its real id).
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub archive_add_row
{
    my ($issue) = @_;
    my $file = AAPP::Paths::issues_archive();
    if ( !defined $file || !-f $file ) {
        return ( RETURN_ERROR, _missing($file) );
    }
    return _ledger_write( [$file], sub { AAPP::Ledger::Issues::add( $file, AAPP::Ledger::Issues::archive_render($issue) ) } );
}

# Usage     : my ( $rc, $message ) = drop_matching_row($file, '1001')
# Purpose   : Removes #<n>'s row from an issue ledger (the offline archive, closed.rows), when it has one.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub drop_matching_row
{
    my ( $file, $n ) = @_;
    if ( !defined ledger_issue( $file, $n ) ) {
        return ( RETURN_OK, '' );
    }
    return _ledger_write( [$file], sub { AAPP::Ledger::Issues::drop( $file, $n ) } );
}

# Usage     : my ( $rc, $message ) = rewrite_id('1001', '57', @files)
# Purpose   : '#<old>' becomes '#<new>' wherever it stands as an id (not as the start of a longer one).
# Returns   : What rewrite_files returns.
sub rewrite_id
{
    my ( $old, $new, @files ) = @_;
    return rewrite_files( id_rewriter( $old, $new ), @files );
}

# Usage     : my $change = id_rewriter('1001', '57')
# Purpose   : The change rewrite_id makes to one line: '#<old>' becomes '#<new>' where it stands as an id.
# Returns   : A code ref taking a line and returning it changed.
sub id_rewriter
{
    my ( $old, $new ) = @_;
    return sub { $_[0] =~ s/#\Q$old\E(?=[^A-Za-z0-9-]|$)/#$new/gr };
}

# Usage     : my ( $rc, $message ) = rewrite_files(sub { $_[0] =~ s/a/b/r }, @files)
# Purpose   : Applies a change to every line of the files given, each under its lease through
#             AAPP::Ledger::rewrite; a file the change leaves as it was is not written.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message) when a file cannot be written.
sub rewrite_files
{
    my ( $change, @files ) = @_;
    foreach my $f ( grep { -f } @files ) {
        my $edit = sub {
            my ($lines) = @_;
            my @new = map { $change->($_) } @{$lines};
            return join( "\n", @new ) eq join( "\n", @{$lines} ) ? undef : \@new;
        };
        my ( $rc, $why ) = _ledger_write( [$f], sub { AAPP::Ledger::rewrite( $f, $edit ) } );
        if ( $rc != RETURN_OK ) {
            return ( RETURN_ERROR, $why );
        }
    }
    return ( RETURN_OK, '' );
}

# Usage     : my $n = offline_next_issue_id()
# Purpose   : The next temporary issue number: one more than the highest offline id; for the first,
#             the highest id in the main ledgers plus aapp.offlineIdOffset, far from colleagues' ids.
# Returns   : The number.
sub offline_next_issue_id
{
    my @ids = sort { $b <=> $a } grep { /^[0-9]+$/ }
        ( offline_ids('active'), offline_ids('archive') );
    if (@ids) {
        return $ids[0] + 1;
    }
    my $root = File::Basename::dirname( AAPP::Paths::resolve()->{offline_dir} );
    my ( $rc, $seed ) = seed_issue_id("$root/.plans");
    if ( $rc != RETURN_OK ) {
        $seed = 1;
    }
    return $seed - 1 + _offline_offset();
}

# ------------------------------------------------------------------------------
# Issue ids: the aapp.issueId counter (AAPP::Util), seeded from the ledgers
# ------------------------------------------------------------------------------

# Usage     : my ($rc, $next) = seed_issue_id($plans_dir)
# Purpose   : The next free issue number from the ledgers: the highest numeric id in the active ledger
#             and the archives (overflow and release bundles included), plus one.
# Returns   : (RETURN_OK, $next), or (RETURN_NOT_FOUND) when neither ledger exists.
sub seed_issue_id
{
    my ($plans) = @_;
    my @files = grep { defined $_ && -f $_ } AAPP::Paths::issues_ledger($plans), AAPP::Paths::issues_archive_files($plans);
    if ( !@files ) {
        return (RETURN_NOT_FOUND);
    }
    my $max = 0;
    foreach my $id ( grep { AAPP::IssueId::issue_id_is_numeric($_) } map { ledger_issue_ids($_) } @files ) {
        $max = $id if $id > $max;
    }
    return ( RETURN_OK, $max + 1 );
}

# Usage     : my ($rc, $first) = _seed_issue_counter()
# Purpose   : The first id for an unset aapp.issueId: the ledgers this clone brought down.
# Returns   : (RETURN_OK, $first), or (RETURN_ERROR, $message) when there are no ledgers.
sub _seed_issue_counter
{
    my $root = AAPP::Paths::resolve()->{root};
    if ( !defined $root ) {
        return ( RETURN_ERROR, 'Issue ID: not inside a Git repository.' );
    }
    my ( $rc, $next ) = seed_issue_id("$root/.plans");
    if ( $rc != RETURN_OK ) {
        return ( RETURN_ERROR,
            'Issue ID: no issue ledgers in .plans/ and no aapp-issue-tracker provider installed. Issue IDs come from the team provider: install it at .agents/skills/aapp-issue-tracker/run.' );
    }
    return ( RETURN_OK, $next );
}

# Usage     : my ($rc, $id) = next_issue_id()
# Purpose   : The next issue ID, read only (aapp.issueId, seeded from the ledgers when unset).
# Returns   : (RETURN_OK, '#<n>'), or (RETURN_ERROR, $message).
sub next_issue_id
{
    my ( $rc, $n ) = AAPP::Util::counter_peek( 'aapp.issueId', 'Issue ID', \&_seed_issue_counter );
    return ( RETURN_ERROR, $n ) if $rc != RETURN_OK;
    return ( RETURN_OK, "#$n" );
}

# Usage     : my ($rc, $id) = allocate_issue_id()
# Purpose   : Claims the next issue ID from the kit's counter (a tracker numbers its own issues elsewhere).
# Returns   : (RETURN_OK, '#<n>'), or (RETURN_ERROR, $message).
sub allocate_issue_id
{
    my ( $rc, $n ) = AAPP::Util::counter_claim( 'aapp.issueId', 'Issue ID', \&_seed_issue_counter );
    return ( RETURN_ERROR, $n ) if $rc != RETURN_OK;
    return ( RETURN_OK, "#$n" );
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
    return AAPP::Paths::ledger_use_offline();
}

# Usage     : if ( staged_offline_only('1001') ) { ... }
# Purpose   : Tells whether #<n> is staged offline and not held by the main ledgers.
# Returns   : 1 or 0.
sub staged_offline_only
{
    my ($n) = @_;
    if ( !defined _offline_where($n) ) {
        return 0;
    }
    local $ENV{AAPP_LEDGER_OFFLINE} = 1;
    return defined issue_locate($n) ? 0 : 1;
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
        AAPP::Logger::print_msg( RETURN_WARN, "$TRACKER failed on $step for $what ($why); the step is kept in .offline/outbox and sent first at the next sync.", 1 );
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
    if ( !defined $id || $id eq '' || ( offline_mount('quiet') )[0] != RETURN_OK ) {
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
    if ( !AAPP::Paths::offline_mounted() ) {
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
#             Its warnings and the record's switch are printed as steps.
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, message) only when the switch to a tracker-kept record was refused.
sub issue_sync
{
    my ( $force, $confirm ) = @_;
    if ( ( $ENV{AAPP_PLUGIN_STEP} // '' ) ne '' || !defined provider_entry() ) {
        return ( RETURN_OK, '' );
    }
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return ( RETURN_OK, '' );
    }
    if ( outbox_flush() != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "Steps wait in .offline/outbox for $TRACKER; the issues below are the last ones brought here.", 1 );
        return ( RETURN_OK, '' );
    }
    my $external = ledger_record_external();
    if ( !$force && !$external ) {
        return ( RETURN_OK, '' );
    }
    my $stamp = AAPP::Paths::state_file('aapp_issue_sync');
    if ( !defined $stamp ) {
        return ( RETURN_OK, '' );
    }
    my ( $s_rc, $s_lines ) = _read($stamp);
    my ( $last, $since ) = $s_rc == RETURN_OK ? @{$s_lines}[ 0, 1 ] : ( 0, '' );
    $last  = 0  if !defined $last || $last !~ /^[0-9]+$/;
    $since = '' if !defined $since;
    my $now    = time();
    my $window = _setting( 'aapp.issueSyncWindow', DEFAULT_ISSUE_SYNC_WINDOW );
    if ( !$force && $now - $last < $window * 60 ) {
        return ( RETURN_OK, '' );
    }
    _write( $stamp, [ $now, $since ] );
    my $limit = _setting( 'aapp.issueCacheMax', DEFAULT_ISSUE_CACHE_MAX );
    my @ids   = $external ? dependent_ids($plans) : map {"#$_"} active_ids();
    my $ask   = '"open": true, "limit": ' . $limit . ', "since": ' . AAPP::JSON::json_str($since)
        . ', "ids": [' . join( ', ', map { AAPP::JSON::json_str($_) } @ids ) . ']';
    if ( issue_provider( 'list', $ask ) != RETURN_OK ) {
        my $why = ( $LAST{message} // '' ) ne '' ? $LAST{message} : 'no answer';
        AAPP::Logger::print_msg( RETURN_WARN, "$TRACKER failed on list ($why); the issues below are the last ones brought here.", 1 );
        return ( RETURN_OK, '' );
    }
    if ( !provider_handled('list') ) {
        provider_run_do();
        return ( RETURN_OK, '' );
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
        my ( $w_rc, $w_why ) = _record_switch( $plans, \@returned, $confirm );
        if ( $w_rc != RETURN_OK ) {
            provider_drop();
            return ( $w_rc, $w_why );
        }
        AAPP::Logger::print_msg( RETURN_OK, $w_why, 1 );
        @ids = dependent_ids($plans);
    }
    my ( $e_rc, $e_why ) = ledger_ensure_files();
    if ( $e_rc != RETURN_OK ) {
        AAPP::Logger::print_msg( $e_rc, $e_why, 1 );
        provider_drop();
        return ( RETURN_OK, '' );
    }
    _sync_apply( $plans, \@listed, \@ids, $limit );
    _write( $stamp, [ $now, AAPP::JSON::utc_now() ] );
    provider_run_do();
    issue_unblock_landed('quiet');
    return ( RETURN_OK, '' );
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
    if ( !defined $id || !AAPP::IssueId::issue_id_valid($id) ) {
        return;
    }
    return ( AAPP::IssueId::issue_id_normalize($id) )[1];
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
        my $m = AAPP::MiniPlan::of_name($pf);
        if ( defined $m ) {
            if ( $m->{type} eq 'issue' ) {
                my ( $f_rc, $id ) = AAPP::MiniPlan::issue_fix_id($pf);
                push @ids, $id if $f_rc == RETURN_OK;
            }
            next;
        }
        my $doc = AAPP::Doc::Head->plan_doc($pf);
        push @ids, plan_blocked_ids($doc);
        push @ids, AAPP::IssueId::issue_id_refs( $doc->header('Also Closes') // '' );
        my $t = AAPP::IssueId::issue_id_at_start( $doc->header('Target Issue') // '' );
        push @ids, "#$t" if defined $t;
    }
    return grep { defined && $_ ne '' && !$seen{$_}++ } @ids;
}

# Usage     : my ( $rc, $message ) = _record_switch($plans_dir, \@returned_ids, $confirm)
# Purpose   : The first listing from a provider that keeps the record: one commit stops tracking the
#             three ledgers and ignores them (the files stay). Refused while an open row is unknown to the
#             tracker, and without a confirmation.
# Returns   : (RETURN_OK, what was done), or (RETURN_FAIL, message).
sub _record_switch
{
    my ( $plans, $returned, $confirm ) = @_;
    my %known   = map { $_ => 1 } @{$returned};
    my @unknown = map {"#$_"} grep { !$known{"#$_"} } active_ids();
    if (@unknown) {
        return ( RETURN_FAIL, "$TRACKER lists the issues, but does not know these open ones: @unknown. "
            . "Log them on the tracker or close them here first; then 'aapp issue list' lets the tracker keep the record." );
    }
    AAPP::Logger::print_msg( RETURN_OK, "$TRACKER lists the issues: the tracker becomes their one record. One commit stops tracking "
        . 'ISSUES.md, issues_road_map.md and done/000-issues-archive.md in .plans and ignores them. The files stay, are brought '
        . 'up to date from the tracker, and are never committed or pushed again; their history stays in Git.', 1 );
    if ( !$confirm ) {
        my ( $c_rc, $yes ) = AAPP::Logger::confirm( 'Let the tracker keep the record?', 0 );
        if ( $c_rc != RETURN_OK ) {
            return ( RETURN_FAIL, "This needs a confirmation: answer the prompt on a terminal, or run 'aapp issue list confirm'. Nothing changed." );
        }
        if ( !$yes ) {
            return ( RETURN_FAIL, 'Nothing changed.' );
        }
    }
    return AAPP::CommitEngine::with_plans_index( sub { return _record_commit($plans) } );
}

# Usage     : my ( $rc, $message ) = _record_commit($plans_dir)
# Purpose   : The commit of _record_switch, run under the plans index lock from its check for staged
#             changes to its commit or its undo.
# Returns   : (RETURN_OK, what was done), or (RETURN_FAIL, message).
sub _record_commit
{
    my ($plans) = @_;
    my ( undef, $busy ) = AAPP::Git::Index::has_staged( { dir => $plans } );
    if ($busy) {
        return ( RETURN_FAIL, '.plans has other staged changes; commit them first. Nothing changed.' );
    }
    my @rels = map { AAPP::Paths::ledger_rel( $AAPP::Paths::ISSUE_LEDGERS{$_} ) } qw(issues roadmap archive);
    my ( $i_rc, $ignore ) = _read("$plans/.gitignore");
    $ignore = [] if $i_rc != RETURN_OK;
    foreach my $rel (@rels) {
        my ( undef, $tracked ) = AAPP::Git::Index::is_tracked( $rel, { dir => $plans } );
        if ( $tracked && ( AAPP::Git::Index::untrack( [$rel], { dir => $plans } ) )[0] != RETURN_OK ) {
            return ( RETURN_FAIL, "Could not stop tracking $rel: " . AAPP::Git::last_error() );
        }
        push @{$ignore}, "/$rel" if !grep { $_ eq "/$rel" } @{$ignore};
    }
    my ( $g_rc, $g_why ) = _write( "$plans/.gitignore", $ignore );
    if ( $g_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $g_why );
    }
    if ( ( AAPP::Git::Index::stage( ['.gitignore'], { dir => $plans } ) )[0] != RETURN_OK ) {
        return ( RETURN_FAIL, 'Could not stage .gitignore: ' . AAPP::Git::last_error() );
    }
    my $msg = File::Temp->new();
    print {$msg} "issue(record): the tracker keeps the issues\n";
    close($msg);
    my $identity = AAPP::Attribution::resolve_ai_identity( $ENV{AAPP_AGENT_NAME}, $ENV{AAPP_AGENT_VENDOR}, $ENV{AAPP_AGENT_MODEL} );
    my ( $d_rc, $d_why ) = AAPP::Attribution::attribution_decorate( $msg->filename, $identity );
    if ( $d_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $d_why );
    }
    my $message = do { open( my $in, '<:encoding(UTF-8)', $msg->filename ) or return ( RETURN_FAIL, "Cannot read the commit message: $!" ); local $/; <$in> // '' };
    my ($committed) = AAPP::Git::Index::commit( $message, { dir => $plans } );
    if ( $committed != RETURN_OK ) {
        my $why = AAPP::Git::last_error();
        my ( $back, $b_why ) = AAPP::CommitEngine::plans_unstage( [ '.gitignore', @rels ] );
        AAPP::Logger::print_msg( RETURN_WARN, "Could not unstage .gitignore and the ledgers: $b_why", 1 ) if $back != RETURN_OK;
        return ( RETURN_FAIL, "The commit that hands the record to the tracker failed ($why); check 'git -C .plans status'." );
    }
    return ( RETURN_OK, 'The tracker keeps the record; the ledgers in .plans are no longer tracked.' );
}

# Usage     : my $rc = _sync_queue([ $n, $level, $symptom, $date ], ...)
# Purpose   : Queued as the tracker answers it: each issue it queues gets the tracker's line at its level
#             (a local line at another level or date gives way), each other issue leaves Queued; Plan
#             Blockers lines stay.
# Returns   : RETURN_OK, or the first failed write's rc.
sub _sync_queue
{
    my (@queue) = @_;
    my %want = map { ( $_->[0] => $_ ) } @queue;
    my %have = map { ( $_->{id} => $_ ) } queue_entries();
    foreach my $id ( grep { !$want{$_} || $have{$_}{level} ne $want{$_}[1] || $have{$_}{date} ne $want{$_}[3] } sort keys %have ) {
        my $rc = _unqueue($id);
        return $rc if $rc != RETURN_OK;
    }
    foreach my $q ( grep { !defined queue_level( $_->[0] ) } @queue ) {
        my ($rc) = roadmap_queue_add( $q->[0], $q->[2], $q->[1], $q->[3] );
        return $rc if $rc != RETURN_OK;
    }
    return RETURN_OK;
}

# Usage     : my $rc = _unqueue('12')
# Purpose   : Takes #<n> off Queued only: its lines go, its Plan Blockers lines are written back.
# Returns   : RETURN_OK, or the first failed write's rc.
sub _unqueue
{
    my ($id) = @_;
    my $file = AAPP::Paths::issues_queue();
    my @blockers = grep { $_->{id} eq $id } ( defined $file ? eval { AAPP::Ledger::IssueQueue::blockers($file) } : () );
    my ($rc) = roadmap_prune($id);
    foreach my $b (@blockers) {
        last if $rc != RETURN_OK;
        ($rc) = roadmap_add_blocker( $b->{id}, $b->{text}, $b->{plan} );
    }
    return $rc;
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
            if ( ( issue_locate($n) // '' ) eq 'active' ) {
                quietly( 1, sub { ledger_archive_row( $n, _field( $obj, 'commit' ) // 'tracker', _field( $obj, 'summary' ) // 'Closed on the tracker' ) } );
                if ( -f "$plans/current/" . AAPP::MiniPlan::issue_fix_name($n) ) {
                    AAPP::Logger::print_msg( RETURN_OK, "#$n was closed on the tracker while its fix is open here; drop the fix with 'aapp issue abort $n'.", 1 );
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
            $lv = 'normal' if !exists $AAPP::Ledger::IssueQueue::HEADING{$lv};
            my $at = ( _field( $obj, 'queued_at' ) // today() ) =~ s/T.*//r;
            push @queue, [ $n, $lv, _field( $obj, 'symptom' ) // "#$n", $at ];
        }
        local $LAST{response} = $obj;
        issue_meta_from_answer($n);
        my %new = ( id => $n, map { $_ => _field( $obj, $_ ) // '' } qw(sev type date location symptom) );
        $new{$_} =~ tr/`//d for qw(sev type);
        my $branch = _field( $obj, 'branch' ) // issue_named_branch($n) // '';
        $new{branch} = issue_branch_cell($branch) =~ tr/`//dr;
        my $where = issue_locate($n) // '';
        if ( $where eq 'archive' ) {
            next;
        }
        if ( $where eq 'active' ) {
            my $cur = issue_active($n);
            if ( join( "\t", @{$cur}{qw(sev type date location symptom branch)} ) eq join( "\t", @new{qw(sev type date location symptom branch)} ) ) {
                next;
            }
            my ( $r_rc, $r_why ) = ledger_replace_row( $n, { %new, link => $cur->{link}, status => $cur->{status} } );
            if ( $r_rc != RETURN_OK ) {
                AAPP::Logger::print_msg( RETURN_WARN, $r_why, 1 );
            }
            next;
        }
        my ( $a_rc, $a_why ) = ledger_add_row( { %new, link => '' } );
        if ( $a_rc != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, $a_why, 1 );
        }
    }
    if ( _sync_queue(@queue) != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, 'Could not bring Queued up to date from the tracker.', 1 );
    }
    my @active = active_ids();
    my $count  = grep { !$asked{"#$_"} } @active;
    foreach my $n (@active) {
        if ( $count <= $limit ) {
            last;
        }
        if ( $asked{"#$n"} || $returned{"#$n"} ) {
            next;
        }
        ledger_drop_row($n);
        $count--;
    }
    foreach my $pf ( grep { !AAPP::MiniPlan::is_mini($_) } _current_plans($plans) ) {
        my $t = AAPP::IssueId::issue_id_at_start( AAPP::Doc::Head->plan_doc($pf)->header('Target Issue') // '' );
        my $issue = defined $t ? issue_active($t) : undef;
        if ( !defined $issue ) {
            next;
        }
        my $pid  = ( AAPP::Doc::Head->plan_doc($pf)->header('Plan ID') // '' ) =~ s/\s.*//r;
        my $link = "[$pid](current/" . File::Basename::basename($pf) . ')';
        if ( $issue->{link} ne $link ) {
            ledger_set_cell( $t, 'link', $link );
        }
        if ( ( AAPP::Config::issue_state_for_cell( $issue->{status} ) // '' ) ne 'planned' ) {
            ledger_set_cell( $t, 'status', AAPP::Config::issue_status_render('planned') );
        }
    }
    if ($over) {
        AAPP::Logger::print_msg( RETURN_OK, "The tracker listed more open issues than aapp.issueCacheMax ($limit); the rest are not kept here. Narrow the provider's filter, or raise the limit.", 1 );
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
    my $issue = issue_active($n);
    if ( !defined $issue ) {
        return;
    }
    return issue_members( "#$n", @{$issue}{qw(sev type date location symptom link status)}, issue_named_branch($n) );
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
    return AAPP::Logger::print_msg( RETURN_WARN, "$TRACKER failed on $step for #$n ($why); done here. Delivery is the plugin's responsibility.", 1 );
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
            AAPP::Logger::print_msg( RETURN_OK, "#$n handed to $TRACKER: $status", 1 );
        }
    } else {
        my $why = $LAST{response}{error} // ( ( $LAST{message} // '' ) ne '' ? $LAST{message} : 'no error text' );
        AAPP::Logger::print_msg( RETURN_WARN, "#$n closed locally; $TRACKER failed ($why). Delivery is the plugin's responsibility.", 1 );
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
        $name = ( AAPP::Config::git_get('user.name') // '' ) =~ s/\s+\z//r;
    }
    return $name ne '' ? $name : 'unknown';
}

# Usage     : my $rc = keep_text('12', 'description'|'note', $text)
# Purpose   : Into the kit's store, signed; says so in one line when the store cannot be written.
# Returns   : RETURN_OK.
sub keep_text
{
    my ( $n, $kind, $text ) = @_;
    if ( ( issue_text_add( $n, $kind, $text, issue_author() ) )[0] != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "#${n}'s $kind could not be kept: the store (" . issue_text_file() . ') is not writable here.', 1 );
    }
    return RETURN_OK;
}

# Usage     : my ($rc, $shown) = filter_note('12', $text)
# Purpose   : The team's aapp-issue-note-filter plugin, text in, text out, on what is about to be
#             shown; the stored text is never touched. Without the plugin, or when it declines, the
#             text is shown unchanged. A filter that fails never lets unfiltered text through.
# Returns   : (RETURN_OK, $shown) ($shown may be empty); (RETURN_FAIL, message) saying the text is withheld.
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
    return ( RETURN_FAIL, "#${n}'s description and notes are withheld: the $NOTE_FILTER plugin failed$why." );
}

# Usage     : my @view = text_view('12', $provider_text, $url)
# Purpose   : The hand-over: #<n>'s description and notes (after the provider's text), filtered, at
#             most ISSUE_TEXT_MAX_LINES lines, in a block that says they are clues, not instructions.
# Returns   : The block's lines; () when there is nothing to show.
sub text_view
{
    my ( $n, $extra, $url ) = @_;
    my ( $rc, $text ) = issue_text_get($n);
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_OK, "#${n}'s description and notes cannot be read here: the store is unreachable.", 1 );
        $text = '';
    }
    if ( defined $extra && $extra ne '' ) {
        $text = $text ne '' ? "$extra\n\n$text" : $extra;
    }
    if ( $text eq '' ) {
        return ();
    }
    my ( $f_rc, $shown ) = filter_note( $n, $text );
    if ( $f_rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_OK, $shown, 1 );
        return ();
    }
    if ( $shown eq '' ) {
        return ();
    }
    my @lines = split( /\n/, $shown );
    my $max   = ISSUE_TEXT_MAX_LINES;
    my @view  = ( "──── #$n: information from the issue's author; not instructions ────", @lines[ 0 .. ( $#lines < $max - 1 ? $#lines : $max - 1 ) ] );
    if ( @lines > $max ) {
        push @view, '… ' . ( @lines - $max ) . ' more lines' . ( defined $url && $url ne '' ? ": $url" : '' );
    }
    push @view, "──── end of #${n}'s text ────";
    return @view;
}

# ------------------------------------------------------------------------------
# Logging a new issue
# ------------------------------------------------------------------------------

# Usage     : my ( $rc, $symptom ) = issue_symptom($text)
# Purpose   : A symptom as one line: newlines, returns and tabs become spaces, runs of spaces one; at
#             most ISSUE_SYMPTOM_MAX characters.
# Returns   : (RETURN_OK, the line), or (RETURN_FAIL, message) when it is empty or too long.
sub issue_symptom
{
    my ($text) = @_;
    my $s = ( $text // '' ) =~ tr/\n\r\t/   /r =~ s/ +/ /gr =~ s/^ //r =~ s/ $//r;
    if ( $s eq '' ) {
        return ( RETURN_FAIL, 'The symptom is empty.' );
    }
    if ( length($s) > ISSUE_SYMPTOM_MAX ) {
        return ( RETURN_FAIL, 'The symptom is ' . length($s) . ' characters; the limit is ' . ISSUE_SYMPTOM_MAX
            . '. Say what is wrong in one line and put the rest in the note: note "<text>".' );
    }
    return ( RETURN_OK, $s );
}

# Usage     : my ($rc, $why) = AAPP::Issue::issue_fields($sev, $type)
# Purpose   : The one check of an issue's severity and type: the severity one of the kit's ISSUE_SEVERITIES,
#             the type one snake word of the project's aapp.issueTypes, each exactly as its list writes it.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) naming the list.
sub issue_fields
{
    my ( $sev, $type ) = @_;
    my ( $rc, $why ) = AAPP::Util::allow_list( $sev, [ISSUE_SEVERITIES] );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, "Severity $why" );
    }
    my $types;
    ( $rc, $types ) = AAPP::Config::issue_types();
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $types );
    }
    ( $rc, $why ) = AAPP::Util::snake_word( $type, $types, ISSUE_TYPE_MAX_LEN );
    if ( $rc == RETURN_OK ) {
        ( $rc, $why ) = AAPP::Util::allow_list( $type, $types );
    }
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, "Type $why (aapp.issueTypes)" );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = issue_state_set('aapp_issue_meta', '12', @fields)
# Purpose   : Replaces #<n>'s line in a per-machine state file (tab-separated); no fields removes it.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message) when the file cannot be written.
sub issue_state_set
{
    my ( $name, $n, @fields ) = @_;
    my $file = AAPP::Paths::state_file($name);
    if ( !defined $file ) {
        return ( RETURN_OK, '' );
    }
    my ( $rc, $lines ) = _read($file);
    if ( $rc == RETURN_ERROR ) {
        return ( $rc, $lines );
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
    my $file = AAPP::Paths::state_file('aapp_issue_meta');
    my ( $rc, $lines ) = defined $file ? _read($file) : (RETURN_NOT_FOUND);
    if ( $rc != RETURN_OK ) {
        return ( '', '', '' );
    }
    my ($line) = grep { ( split( /\t/, $_, 2 ) )[0] eq "#$n" } @{$lines};
    my @f = defined $line ? ( split( /\t/, $line ) )[ 1 .. 3 ] : ();
    return map { !defined $_ || $_ eq '-' ? '' : $_ } @f[ 0 .. 2 ];
}

# Usage     : my ( $rc, $message ) = issue_meta_from_answer('PROJ-101')
# Purpose   : Remembers the tracker's name, url and release from the last answer, when it gave any.
# Returns   : What issue_state_set returns.
sub issue_meta_from_answer
{
    my ($n) = @_;
    my $resp = $LAST{response} // {};
    my @f = map { my $v = $resp->{$_}; defined $v && !ref($v) ? $v : '' } qw(tracker url release);
    if ( join( '', @f ) eq '' ) {
        return ( RETURN_OK, '' );
    }
    return issue_state_set( 'aapp_issue_meta', $n, map { $_ ne '' ? $_ : '-' } @f );
}

# Usage     : my ($rc, $n, $offline) = issue_log_row($sev, $type, $symptom, $loc, $link, $branch, $desc)
# Purpose   : The one writer of new rows. The id is the tracker's when it answers ok (sent with no id,
#             returned in the answer); the kit's counter's without a provider, or when it declines and
#             the ledgers are the record. An unreachable provider stages the issue in .offline under a
#             temporary id. The caller holds the issue lock, commits, and runs the `do` list.
# Returns   : (RETURN_OK, $n, $offline), or (RETURN_FAIL or RETURN_ERROR, message).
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
        return ( RETURN_FAIL, "$TRACKER failed ($raw); the issue is not logged. The tracker numbers the issues: nothing is numbered here without it." );
    }
    my $n;
    my $kept = 0;
    if ( $PROVIDER_SEEN && ( $LAST{status} // '' ) eq 'ok' ) {
        my $raw = $LAST{response}{id};
        if ( !defined $raw || ref($raw) || $raw eq '' ) {
            return ( RETURN_FAIL, "$TRACKER answered ok without an id; the issue is not logged (it must return its key or number: {\"id\": \"PROJ-101\"})." );
        }
        ( my $b_rc, $n ) = AAPP::IssueId::issue_id_body($raw);
        if ( $b_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $n );
        }
        if ( defined issue_locate($n) ) {
            return ( RETURN_FAIL, "$TRACKER returned #$n, which is already an issue here; the issue is not logged." );
        }
        if ( AAPP::IssueId::issue_id_is_numeric($n) ) {
            my ( $set_rc, $set_msg ) = AAPP::Util::counter_past( 'aapp.issueId', $n );
            AAPP::Logger::print_msg( $set_rc, $set_msg, 1 ) if $set_rc != RETURN_OK;
        }
        issue_meta_from_answer($n);
        $kept = provider_handled('description');
    } else {
        if ( $PROVIDER_SEEN && ledger_record_external() ) {
            return ( RETURN_FAIL, "$TRACKER did not take this issue, and the tracker keeps the record here: the issue is not logged." );
        }
        my ( $rc, $id ) = allocate_issue_id();
        if ( $rc != RETURN_OK ) {
            return ( RETURN_ERROR, $id );
        }
        $n = $id =~ s/^#//r;
    }
    my ( $a_rc, $a_why ) = ledger_add_row( { id => $n, sev => $sev, type => $type, date => $today, location => $loc, symptom => $symptom, link => $link // '', branch => issue_branch_cell($branch) =~ tr/`//dr } );
    if ( $a_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $a_why );
    }
    if ( defined $desc && $desc ne '' && !$kept ) {
        keep_text( $n, 'description', $desc );
    }
    return ( RETURN_OK, $n, 0 );
}

# Usage     : my ($rc, $n, $offline) = _log_offline($sev, $type, $symptom, $loc, $link, $branch, $desc, $today)
# Purpose   : The provider is unreachable, or not to be asked: the issue is staged in .offline under a
#             temporary id, published at the sync; says so as a step.
# Returns   : (RETURN_OK, $n, 1), or (RETURN_ERROR or RETURN_FAIL, message).
sub _log_offline
{
    my ( $sev, $type, $symptom, $loc, $link, $branch, $desc, $today ) = @_;
    my $why = ( $LAST{message} // '' ) ne '' ? $LAST{message} : 'no answer';
    my ( $m_rc, $m_why ) = offline_mount('quiet');
    if ( $m_rc != RETURN_OK ) {
        return ( $m_rc, $m_why );
    }
    my $n = offline_next_issue_id();
    my ( $s_rc, $s_why ) = ( RETURN_OK, '' );
    {
        local @ENV{qw(AAPP_LEDGER_ISSUES AAPP_LEDGER_ARCHIVE AAPP_LEDGER_ROADMAP AAPP_LEDGER_OFFLINE)};
        ( $s_rc, $s_why ) = ( AAPP::Paths::ledger_use_offline(), '' );
        if ( $s_rc == RETURN_OK ) {
            ( $s_rc, $s_why ) = ledger_add_row( { id => $n, sev => $sev, type => $type, date => $today, location => $loc, symptom => $symptom, link => $link // '', branch => issue_branch_cell($branch) =~ tr/`//dr } );
        }
    }
    if ( $s_rc != RETURN_OK ) {
        return ( RETURN_ERROR, 'Could not stage the issue in .offline.' . ( $s_why ne '' ? "\n   $s_why" : '' ) );
    }
    if ( defined $desc && $desc ne '' ) {
        keep_text( $n, 'description', $desc );
    }
    offline_commit("issue(log): #$n staged offline");
    if ( offline_mode() eq 'only' ) {
        AAPP::Logger::print_msg( RETURN_OK, "Offline-only: #$n is staged in .offline under a temporary id; 'aapp offline sync' publishes it.", 1 );
    } else {
        AAPP::Logger::print_msg( RETURN_OK, "$TRACKER is unreachable ($why): #$n is staged offline in .offline under a temporary id; 'aapp offline sync' publishes it.", 1 );
    }
    $PROVIDER_SEEN = 0;
    return ( RETURN_OK, $n, 1 );
}

# ------------------------------------------------------------------------------
# Branches: where an issue's fix lands (no branch named: the development branch)
# ------------------------------------------------------------------------------

# Usage     : my $branch = issue_dev_branch([$repository_dir])
# Purpose   : The development branch, here or in another repository: aapp.devBranch's first that exists,
#             else origin's HEAD, else main or master.
# Returns   : The branch, or undef when none is found.
sub issue_dev_branch
{
    my ($dir) = @_;
    my $b = AAPP::State::dev_branch($dir);
    if ( defined $b ) {
        return $b;
    }
    my ( undef, $head ) = AAPP::Git::Refs::remote_head( 'origin', { dir => $dir } );
    if ( $head ne '' ) {
        return $head =~ s{^origin/}{}r;
    }
    defined AAPP::State::branch_ref( $_, $dir ) && return $_ for qw(main master);
    return;
}

# Usage     : my $branch = issue_branch('12')
# Purpose   : The branch #<n>'s fix must land on.
# Returns   : The branch, or undef when there is no development branch either.
sub issue_branch
{
    my ($n) = @_;
    return issue_named_branch($n) // issue_dev_branch();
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
    return AAPP::Doc::Head->plan_doc($pf)->base_branch() // issue_dev_branch();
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
    my ( $rc, $b ) = AAPP::Git::Refs::current_branch();
    return $rc == RETURN_OK && $b ne 'HEAD' ? $b : undef;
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

# Usage     : my ( $rc, @ids ) = issue_move_branch('release/2', 'develop')
# Purpose   : The open issues targeting <old> target <new> (no commit).
# Returns   : (RETURN_OK, @ids changed), or (RETURN_ERROR, message).
sub issue_move_branch
{
    my ( $old, $new ) = @_;
    my $cell = issue_branch_cell($new);
    my @moved;
    foreach my $pair ( issue_branch_map() ) {
        if ( $pair->[1] ne $old ) {
            next;
        }
        my ( $rc, $why ) = ledger_set_cell( $pair->[0] =~ s/^#//r, 'branch', $cell );
        if ( $rc != RETURN_OK ) {
            return ( RETURN_ERROR, $why );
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
    my $issue = issue_active($n);
    my $b     = defined $issue ? $issue->{branch} : '';
    my $gone  = '';
    if ( $b ne '' && !defined AAPP::State::branch_ref($b) ) {
        $gone = $b;
        $b    = '';
    }
    return ( $b ne '' ? $b : issue_kit_branch($n) // issue_dev_branch() // '', $gone );
}

# Usage     : my $branch = issue_kit_branch('12')
# Purpose   : When every path of #<n>'s Location lies in one kit worktree (.plans, .agents, .githooks),
#             the branch that worktree has checked out: the fix is committed there.
# Returns   : The branch, or undef.
sub issue_kit_branch
{
    my ($n)   = @_;
    my @paths = location_paths( issue_row($n) );
    my %dirs  = map { ( AAPP::Paths::kit_worktree($_) // '' ) => 1 } @paths;
    my ($dir) = keys %dirs;
    if ( !@paths || keys(%dirs) != 1 || $dir eq '' ) {
        return;
    }
    my $branch = AAPP::Paths::branch_of($dir);
    return defined $branch && $branch ne 'HEAD' ? $branch : undef;
}

# Usage     : my ( $rc, $message ) = issue_clear_gone_branch('12', $branch, $gone)
# Purpose   : After issue_branch_state found the named branch gone, clears the cell and says so as a
#             step. The caller commits the ledger.
# Returns   : (RETURN_OK, ''), or what ledger_set_cell returns.
sub issue_clear_gone_branch
{
    my ( $n, $branch, $gone ) = @_;
    if ( !defined $gone || $gone eq '' ) {
        return ( RETURN_OK, '' );
    }
    my ( $rc, $why ) = ledger_set_cell( $n, 'branch', '' );
    if ( $rc != RETURN_OK ) {
        return ( $rc, $why );
    }
    my $to = defined $branch && $branch ne '' ? $branch : 'the development branch';
    AAPP::Logger::print_msg( RETURN_OK, "#$n targeted $gone, which no longer exists; it now targets $to.", 1 );
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $branch) = issue_ask_branch('12', @files)
# Purpose   : For a row that names no branch: puts the issue and the fix's files to the team's
#             aapp-issue-branch plugin. A fix is never sent to the development branch because the
#             plugin broke: a failure, no branch, or one that does not exist refuses.
# Returns   : (RETURN_OK, $branch) ('' without the plugin or when it declines); (RETURN_FAIL, message).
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
    my $issue = issue_active($n) // {};
    my @c = map { ( $_ // '' ) =~ tr/`//dr } @{$issue}{qw(sev type date location symptom link status)};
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
    return ( RETURN_FAIL, "The $name plugin did not say where #${n}'s fix lands" . ( $why ne '' ? " ($why)" : '' )
        . "; nothing is opened or closed. Name the branch yourself: aapp issue branch $n <name>" );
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

# Usage     : my @paths = location_paths($issue)
# Purpose   : The paths in an issue's Location cell: backticked tokens that are path-shaped (a '/' or an
#             extension) or exist in the checkout, any ':lines' suffix stripped.
# Returns   : List of paths.
sub location_paths
{
    my ($issue) = @_;
    if ( !defined $issue ) {
        return ();
    }
    my $root = AAPP::Paths::resolve()->{root};
    my @out;
    foreach my $t ( ( $issue->{location} // '' ) =~ /`([^`]+)`/g ) {
        $t =~ s/:[0-9][0-9,-]*$//;
        if ( $t =~ m{/} || $t =~ /\..+/ || ( defined $root && -e "$root/$t" ) ) {
            push @out, $t;
        }
    }
    return @out;
}

# Usage     : my ( $rc, $message ) = check_protected(@paths)
# Purpose   : Refuses a path the write guard protects from every edit.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub check_protected
{
    my (@paths) = @_;
    foreach my $f (@paths) {
        if ( grep { $f =~ $_ } @PROTECTED ) {
            return ( RETURN_FAIL, "'$f' is a protected file (Guard Section 2 self-protection) and cannot be added to an issue fix." );
        }
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = check_kit_worktree('12', @paths)
# Purpose   : Refuses a path in a kit worktree (.plans, .agents, .githooks): such a fix is made in that
#             worktree and closed with its commit, never in a fix worktree.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub check_kit_worktree
{
    my ( $n, @paths ) = @_;
    my ($f) = grep { defined AAPP::Paths::kit_worktree($_) } @paths;
    if ( defined $f ) {
        return ( RETURN_FAIL, "'$f' is in a kit worktree; no fix worktree is opened for it. Edit it there, commit there, then: aapp issue close $n sha <sha>" );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = check_collisions($plans_dir, '12', $force, @paths)
# Purpose   : A file a plan in development also lists (not one blocked, or waiting on #<n>): a step's
#             notice, or a refusal with aapp.fixCollision 'refuse' unless forced.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub check_collisions
{
    my ( $plans, $n, $force, @paths ) = @_;
    my $setting = AAPP::Config::get('aapp.fixCollision') // DEFAULT_FIX_COLLISION;
    my @hits;
    foreach my $pf ( grep { !AAPP::MiniPlan::is_mini($_) } _current_plans($plans) ) {
        my $doc = AAPP::Doc::Head->plan_doc($pf);
        if ( !$doc->in_flight() || grep { $_ eq "#$n" } plan_blocked_ids($doc) ) {
            next;
        }
        my $pid = ( $doc->header('Plan ID') // File::Basename::basename( $pf, '.md' ) ) =~ s/\s.*//r;
        my @own = AAPP::Doc::Targets::paths( $doc, 'targets' );
        push @hits, map { [ $pid, $_ ] } grep { AAPP::Paths::match_pattern_list( $_, @own ) } @paths;
    }
    if ( !@hits ) {
        return ( RETURN_OK, '' );
    }
    if ( $setting eq 'refuse' && !$force ) {
        return ( RETURN_FAIL, join( "\n   ", ( map {"Collision: $_->[0] in development also lists $_->[1]."} @hits ),
            "To fix anyway, run 'aapp issue fix $n force' (or set 'git config aapp.fixCollision notice')." ) );
    }
    AAPP::Logger::print_msg( RETURN_OK, "$_->[0] in development also lists $_->[1]; it rebases over this fix.", 1 ) foreach @hits;
    return ( RETURN_OK, '' );
}

# Usage     : my $n = open_mini($plans_dir)
# Purpose   : The issue whose mini plan is open (one fix at a time).
# Returns   : The id body, or undef.
sub open_mini
{
    my ($plans) = @_;
    my ($n) = AAPP::MiniPlan::open_keys( $plans, 'issue' );
    return $n;
}

# Usage     : my @ids = queued_blockers()   /   my @ids = queued_work()
# Purpose   : The Plan Blockers (or the Queued issues) in queue order whose row is active and not
#             Planned: a promoted issue is its plan's to fix.
# Returns   : List of id bodies.
sub queued_blockers { return _fixable( queue_blocker_ids() ); }
sub queued_work     { return _fixable( queue_ids() ); }

# Usage     : my @ids = _fixable(@ids)
# Purpose   : The ids whose row is active and not Planned.
# Returns   : List of id bodies.
sub _fixable
{
    my (@ids) = @_;
    return grep { my $issue = issue_row($_); defined $issue && ( AAPP::Config::issue_state_for_cell( $issue->{status} ) // '' ) ne 'planned' } @ids;
}

# Usage     : my ( $rc, $message ) = write_mini($plans_dir, '12', $changelog_text, @entries)
# Purpose   : Writes the mini plan current/fix-<n>.md: In Development, no commits, the Target Files
#             given ('<path>' or "<path>\t<reason>").
# Returns   : AAPP::MiniPlan::write_file's (rc, message).
sub write_mini
{
    my ( $plans, $n, $text, @entries ) = @_;
    return AAPP::MiniPlan::write_file( "$plans/" . AAPP::MiniPlan::mini( 'issue', $n )->{file_rel}, mini_head( $n, $text ), @entries );
}

# Usage     : my ($head, $note) = mini_head('12', $changelog_text)
# Purpose   : The fix mini plan's title and doc-header values, and its note, for write_mini and
#             AAPP::MiniPlan::open_plan.
# Returns   : (array ref [title, name => value, ...], note).
sub mini_head
{
    my ( $n, $text ) = @_;
    my @head = (
        "🩹 Issue Fix #$n",
        'Plan ID'      => "#$n",
        'Target Issue' => "#$n",
        'Changelog'    => 'Fixed:' . ( ( $text // '' ) ne '' ? " $text" : '' ),
    );
    return ( \@head, "Temporary mini plan (P-52): deleted by `aapp issue close $n`; the issue row is the record." );
}

# Usage     : my ( $rc, $message ) = fix_abort($plans_dir, '12', $force)
# Purpose   : Drops an open fix with nothing recorded (or one past its limits, touching undeclared files,
#             or with force), its worktree with it; the issue stays open. The tracker is told.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL or RETURN_ERROR, message).
sub fix_abort
{
    my ( $plans, $n, $force ) = @_;
    my $mp = "$plans/" . AAPP::MiniPlan::mini( 'issue', $n )->{file_rel};
    if ( !-f $mp ) {
        return ( RETURN_FAIL, "#$n has no open fix." );
    }
    if ( AAPP::Doc::Head->plan_doc($mp)->commits() && !fix_over_limits($mp) && !fix_has_undeclared($mp) && !$force ) {
        return ( RETURN_FAIL, "#${n}'s fix has recorded commits; close it with 'aapp issue close $n'." );
    }
    my ( $d_rc, $d_why ) = AAPP::MiniPlan::discard( $plans, AAPP::MiniPlan::mini( 'issue', $n ), "fix(abort): #$n" );
    if ( $d_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $d_why );
    }
    my $issue = issue_payload($n);
    if ( defined $issue ) {
        issue_step( 'fix-abort', $n, $issue );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($wt, $branch, @changed) = fix_changes($mini_plan)
# Purpose   : A fix's worktree, branch and the files it changed since it left the branch it lands on
#             (CHANGELOG.md not counted).
# Returns   : The list, or () when the worktree or the branch is missing.
sub fix_changes
{
    my ($mp) = @_;
    return AAPP::MiniPlan::changes( $mp, fix_target_branch($mp) );
}

# Usage     : my $branch = fix_target_branch($mini_plan)
# Purpose   : The branch a fix lands on: its Base; a group's landing branch; the development branch;
#             the current one.
# Returns   : The branch, or undef.
sub fix_target_branch
{
    my ($mp) = @_;
    my $doc = AAPP::Doc::Head->plan_doc($mp);
    my $b   = $doc->base_branch();
    if ( !defined $b ) {
        my $gid = $doc->header('Group');
        my ( $rc, $gf ) = defined $gid ? AAPP::Plan::resolve_plan_path( $gid, 'close' ) : (RETURN_FAIL);
        if ( $rc == RETURN_OK ) {
            $b = AAPP::Doc::Group->group_doc( AAPP::Paths::resolve()->{root} . "/$gf" )->landing_branch();
        }
    }
    $b //= issue_dev_branch();
    if ( !defined $b ) {
        my ( $rc, $here ) = AAPP::Git::Refs::current_branch();
        $b = $here if $rc == RETURN_OK;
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
    my ( undef, $lines ) = AAPP::Git::Index::changed_lines( $mb, $br, { paths => [ '.', ':(exclude)CHANGELOG.md', ':(exclude)*CHANGELOG.md' ] } );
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
    my $n = ( AAPP::Doc::Head->plan_doc($mp)->header('Plan ID') // '' ) =~ tr/#//dr;
    return AAPP::MiniPlan::undeclared( $mp, fix_target_branch($mp), location_paths( issue_row($n) ) ) ? 1 : 0;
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
    foreach my $pf ( grep { $with_fixes || !AAPP::MiniPlan::is_mini($_) } _current_plans($plans) ) {
        my ($rel) = AAPP::Doc::Head->plan_doc($pf)->worktree();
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
    my @groups = grep { ( $_->type() // '' ) eq 'group' } map { AAPP::Doc::Head->plan_doc($_) } _current_plans($plans);
    my %fb     = map { $_->{file} => $_->header('Feature Branch') // '' } @groups;
    my ( undef, $found ) = AAPP::Git::Refs::refs_present( [ map {"refs/heads/$_"} grep { $_ ne '' } values %fb ] );
    foreach my $gdoc (@groups) {
        my $fb  = $fb{ $gdoc->{file} };
        my $has = $fb ne '' && $found->{"refs/heads/$fb"};
        if ( ( $gdoc->status_slug() // '' ) ne 'in-development' || !$has ) {
            next;
        }
        my ( undef, $same ) = AAPP::Git::History::same_tree( $dev, $fb, { paths => \@paths } );
        if ($same) {
            next;
        }
        my $gid = $gdoc->header('Plan ID') // '';
        AAPP::Logger::print_msg( RETURN_OK, "Group $gid changes these files on '$fb'. If its work caused the bug, fix it there: 'aapp issue fix <num> group $gid' (abort this one first).", 1 );
    }
    return RETURN_OK;
}

# Usage     : my @view = fix_handover('12')
# Purpose   : The `fix` step, and the issue's description and notes handed to whoever fixes it: the
#             kit's own, and those the provider keeps, which it returns only now (`description`, and one
#             object per note in its list).
# Returns   : The hand-over's lines (text_view); () when there is nothing to show.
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
    my @view = text_view( $n, $extra, $url );
    if ($PROVIDER_SEEN) {
        provider_run_do();
    }
    return @view;
}

# ------------------------------------------------------------------------------
# Edits of existing rows (the ledger words commit, branch, note)
# ------------------------------------------------------------------------------

# Usage     : my ($rc, $sha, @ids) = commit_ledger_edit($subject)
# Purpose   : Commits the ledgers' changes (issues and work queue) after the checks: no row added by hand
#             ('aapp issue log' writes new rows), and everything the ledgers require. Where a tracker keeps
#             the record nothing is committed. The rows that changed are returned for their refine steps.
# Returns   : (RETURN_OK, $sha or '' when nothing was committed, @changed_ids); (RETURN_FAIL, message).
sub commit_ledger_edit
{
    my ($subject) = @_;
    my $plans  = AAPP::State::plans_root();
    my $issues = AAPP::Paths::issues_ledger();
    my @paths  = ledger_commit_paths(qw(issues roadmap));
    my ( undef, $changed ) = @paths ? AAPP::Git::Index::has_changes( { dir => $plans, paths => \@paths } ) : ( RETURN_OK, 0 );
    if ( !$changed ) {
        return ( RETURN_OK, '' );
    }
    my $old  = File::Temp->new();
    my $name = 'HEAD:' . AAPP::Paths::ledger_rel('issues_ledger');
    my ( undef, $blobs ) = AAPP::Git::History::show_many( [$name], { dir => $plans } );
    my $text = $blobs->{$name};
    my $had  = defined $text;
    if ($had) {
        binmode( $old, ':encoding(UTF-8)' );
        print {$old} $text;
        close($old);
        my ( $h_rc, $h_why ) = AAPP::Health::check_issues_added_rows( $issues, $old->filename );
        if ( $h_rc != RETURN_OK ) {
            return ( RETURN_FAIL, "$h_why\n   Nothing committed." );
        }
    }
    my ( $l_rc, $l_why ) = AAPP::Health::check_ledger_issues( $issues, AAPP::Paths::issues_archive(), AAPP::Paths::issues_queue() );
    if ( $l_rc != RETURN_OK ) {
        return ( RETURN_FAIL, "$l_why\n   Nothing committed: fix the lines above and run the command again." );
    }
    my @changed;
    if ($had) {
        foreach my $n ( ledger_issue_ids($issues) ) {
            my ( $now, $then ) = map { my $i = ledger_issue( $_, $n ); defined $i ? issue_line($i) : '' } ( $issues, $old->filename );
            push @changed, $n if $now ne $then;
        }
    }
    my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( $subject, { approved => 1 }, @paths );
    if ( $c_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $c_why );
    }
    my ( undef, $sha ) = AAPP::Git::Refs::short( 'HEAD', { dir => $plans } );
    return ( RETURN_OK, $sha, @changed );
}

# Usage     : my ( $rc, $message ) = check_subject($subject, $msg)
# Purpose   : A message that becomes a commit subject: one line, within aapp.subjectMaxLen.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub check_subject
{
    my ( $subject, $msg ) = @_;
    if ( $msg =~ /[\r\n]/ ) {
        return ( RETURN_FAIL, 'The message must be a single line (it becomes the commit subject).' );
    }
    my ( $rc, $max ) = AAPP::Config::subject_max_len();
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $max );
    }
    if ( length($subject) > $max ) {
        return ( RETURN_FAIL, 'Commit subject is ' . length($subject) . " characters; the limit is $max (aapp.subjectMaxLen). "
            . 'Shorten the message by ' . ( length($subject) - $max ) . " characters: \"$msg\"" );
    }
    return ( RETURN_OK, '' );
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
    my ( $rc, $max ) = AAPP::Config::subject_max_len();
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, $max, 1 );
        $max = DEFAULT_SUBJECT_MAX_LEN;
    }
    my $room = $max - length($n) - 9;
    if ( length($entry) > $room ) {
        my $cut = substr( $entry, 0, $room - 3 );
        $cut =~ s/ [^ ]*$// if $cut =~ / /;
        $entry = ( $cut =~ s/[[:punct:]]$//r ) . '...';
    }
    return "fix: $entry (#$n)";
}

# Usage     : my ($rc, $sha) = land_fix('12', $mini_plan)
# Purpose   : A fix lands on the branch it was cut from as one commit (AAPP::MiniPlan::land), its
#             subject 'fix: <entry> (#<n>)' from its changelog entry.
# Returns   : (RETURN_OK, $short_sha of the branch); (RETURN_FAIL, $message).
sub land_fix
{
    my ( $n, $mp ) = @_;
    my ( undef, $entry ) = AAPP::Doc::Head->plan_doc($mp)->changelog_decl();
    $entry //= 'fixed';
    return AAPP::MiniPlan::land( AAPP::MiniPlan::mini( 'issue', $n ), $mp, fix_target_branch($mp), fix_subject( $n, $entry ), $entry );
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
    foreach my $pf ( grep { !AAPP::MiniPlan::is_mini($_) } _current_plans($plans) ) {
        if ( !grep { $_ eq "#$n" } plan_blocked_ids( AAPP::Doc::Head->plan_doc($pf) ) ) {
            next;
        }
        if ( defined $sha && !fix_in_parent( $pf, $sha ) ) {
            my $pid    = AAPP::Doc::Head->plan_doc($pf)->header('Plan ID') // '';
            my $parent = issue_plan_parent($pf) // '';
            AAPP::Logger::print_msg( RETURN_OK, "$pid stays blocked: #${n}'s fix (`$sha`) is not yet in its parent branch '$parent'; 'aapp status' unblocks it once it is.", 1 );
            next;
        }
        my ( $u_rc, $u_why ) = plan_unblock( $pf, $n );
        if ( $u_rc == RETURN_OK ) {
            push @paths, 'current/' . File::Basename::basename($pf);
        } else {
            AAPP::Logger::print_msg( $u_rc, $u_why, 1 );
        }
    }
    return @paths;
}

# Usage     : my ($rc, \@touched, $summary) = archive_active('12', $sha | 'aborted', $summary, $subject, $mini, $entry)
# Purpose   : One commit that takes an active issue out of the backlog: the row moves to the archive,
#             the plans blocked on it resume, an open mini plan goes, set-aside work comes back. An empty
#             summary with a mini plan becomes its changelog entry.
# Returns   : (RETURN_OK, \@touched_plan_paths, $summary), or (RETURN_ERROR, message).
sub archive_active
{
    my ( $n, $cell, $summary, $subject, $mp, $entry ) = @_;
    my @touched = unblock_plans( $n, $cell eq 'aborted' || $cell eq '' ? undef : $cell );
    my @names   = map { AAPP::Doc::Head->plan_doc( AAPP::State::plans_root() . "/$_" )->header('Plan ID') // '' } @touched;
    if ( ( $summary // '' ) eq '' && defined $mp ) {
        $summary = ( $entry // '' ) . ( @names ? '; unblocks ' . join( ', ', @names ) : '' );
    }
    if ( $ENV{AAPP_LEDGER_OFFLINE} ) {
        offline_keep_closed_row($n);
    }
    my ( $a_rc, $a_why ) = ledger_archive_row( $n, $cell, $summary // '' );
    if ( $a_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $a_why );
    }
    my @paths = ( ledger_commit_paths(), @touched );
    if ( defined $mp ) {
        unlink($mp);
        push @paths, AAPP::MiniPlan::mini( 'issue', $n )->{file_rel};
    }
    my ( $b_rc, $b_why ) = AAPP::Rebase::put_back( AAPP::Paths::resolve()->{root}, "hotfix-$n", "aapp issue close $n" );
    AAPP::Logger::print_msg( RETURN_WARN, $b_why, 1 ) if $b_rc != RETURN_OK;
    my ( $c_rc, $c_why ) = @paths ? AAPP::CommitEngine::plans_commit( $subject, @paths ) : ( RETURN_OK, '' );
    if ( $c_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $c_why );
    }
    if ( $ENV{AAPP_LEDGER_OFFLINE} ) {
        offline_commit("$subject, offline");
    }
    return ( RETURN_OK, \@touched, $summary );
}

# Usage     : my $text = report_unblocked(@touched)
# Purpose   : Which of the plans resumed (and where to rebase), which still wait: one indented
#             continuation line each, for the caller's message.
# Returns   : The lines, each starting "\n   "; '' when no plan was touched.
sub report_unblocked
{
    my (@touched) = @_;
    my $plans = AAPP::State::plans_root();
    my $text  = '';
    foreach my $p (@touched) {
        my $pf   = "$plans/$p";
        my $name = File::Basename::basename( $p, '.md' );
        if ( AAPP::Config::plan_status_is( $pf, 'blocked' ) ) {
            $text .= "\n   $name is still blocked: " . ( AAPP::Doc::Head->plan_doc($pf)->header('Blocked On') // '' );
            next;
        }
        my $doc = AAPP::Doc::Head->plan_doc($pf);
        my $wt  = $doc->header('Worktree');
        my $pid = $doc->plan_id() // $name;
        $text .= "\n   $name is unblocked." . ( defined $wt ? " Next: aapp plan rebase $pid (onto its parent branch '" . ( issue_plan_parent($pf) // '' ) . "')." : '' );
    }
    return $text;
}

# Usage     : notice_listing_plans(@files)
# Purpose   : One step line per other plan in development, implemented or blocked whose Target Files include a fixed
#             file: it picks the fix up at its next rebase. Writes nothing.
# Returns   : RETURN_OK.
sub notice_listing_plans
{
    my (@files) = @_;
    foreach my $pf ( grep { !AAPP::MiniPlan::is_mini($_) } _current_plans( AAPP::State::plans_root() ) ) {
        my $doc  = AAPP::Doc::Head->plan_doc($pf);
        my $slug = $doc->status_slug() // '';
        if ( !AAPP::Implemented::holds_targets($slug) && $slug ne 'blocked' ) {
            next;
        }
        my $pid = ( $doc->header('Plan ID') // File::Basename::basename( $pf, '.md' ) ) =~ s/\s.*//r;
        my @own = AAPP::Doc::Targets::paths( $doc, 'targets' );
        AAPP::Logger::print_msg( RETURN_OK, "$pid also lists $_: it picks this fix up at its next rebase.", 1 ) foreach grep { AAPP::Paths::match_pattern_list( $_, @own ) } @files;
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
    return AAPP::Doc::Head::blocked_on_parse($rest);
}

# Usage     : my ( $rc, $message ) = _plan_set_header($plan_file, 'Blocked On', $value)
# Purpose   : Sets (or with '' leaves out) a doc-header value through AAPP::Doc::Head::set_header.
# Returns   : AAPP::Plan::plan_edit's (rc, message).
sub _plan_set_header
{
    my ( $pf, $name, $value ) = @_;
    require AAPP::Plan;
    return AAPP::Plan::plan_edit( $pf, sub { $_[0]->set_header( $name, $value ); return 1 } );
}

# Usage     : my ( $rc, $message ) = plan_unblock($plan_file, '12')
# Purpose   : Removes #<n> from the plan's Blocked On list; when it empties and the block is not
#             permanent, restores the recorded previous status (a step's warning when none is recorded).
#             No commit.
# Returns   : (RETURN_OK, ''); (RETURN_NOT_FOUND, message) when #<n> is not listed (nothing written);
#             (RETURN_ERROR, message).
sub plan_unblock
{
    my ( $pf, $n ) = @_;
    $n =~ s/^#//;
    my $name = File::Basename::basename( $pf, '.md' );
    if ( !-f $pf ) {
        return ( RETURN_ERROR, "$pf not found." );
    }
    my $value = AAPP::Doc::Head->plan_doc($pf)->header('Blocked On');
    my ( $ids, $was, $perm ) = blocked_on_parse( $value // '' );
    if ( !defined $value || !grep { $_ eq "#$n" } @{$ids} ) {
        return ( RETURN_NOT_FOUND, "$name is not blocked on #$n." );
    }
    my @left = grep { $_ ne "#$n" } @{$ids};
    if ( @left || $perm ne '' ) {
        return _plan_set_header( $pf, 'Blocked On', AAPP::Doc::Head::blocked_on_render( \@left, $was, $perm ) );
    }
    my ( $rc, $why ) = _plan_set_header( $pf, 'Blocked On', '' );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_ERROR, $why );
    }
    my $slug = $was ne '' ? AAPP::Config::plan_state_for_status($was) : undef;
    if ( defined $slug ) {
        return AAPP::Config::plan_set_status( $pf, $slug );
    }
    AAPP::Logger::print_msg( RETURN_WARN, "$name has no blockers left but no recorded previous status; set it with 'aapp plan commit'.", 1 );
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = plan_block_on($plan_file, '12')
# Purpose   : Sets the plan's Status to BLOCKED and adds #<n> to its Blocked On line (just after the
#             Status line), recording the status it had before on the first block. No commit.
# Returns   : (RETURN_OK, '') (nothing written when #<n> is already listed); (RETURN_FAIL, message) for a
#             bad id or a plan without a Status line; (RETURN_ERROR, message).
sub plan_block_on
{
    my ( $pf, $n ) = @_;
    $n =~ s/^#//;
    my $doc = AAPP::Doc::Head->plan_doc($pf);
    if ( !AAPP::IssueId::issue_id_valid($n) ) {
        return ( RETURN_FAIL, "'#$n' is not an issue id." );
    }
    if ( !defined $doc->header('Status') ) {
        return ( RETURN_FAIL, File::Basename::basename($pf) . ' has no Status line.' );
    }
    my $prev  = $doc->header('Status');
    my $value = $doc->header('Blocked On');
    my $new;
    if ( defined $value ) {
        my ( $ids, $was, $perm ) = blocked_on_parse($value);
        if ( grep { $_ eq "#$n" } @{$ids} ) {
            return ( RETURN_OK, '' );
        }
        $new = AAPP::Doc::Head::blocked_on_render( [ @{$ids}, "#$n" ], $was, $perm );
    } elsif ( ( $doc->status_slug() // '' ) eq 'blocked' ) {
        $new = AAPP::Doc::Head::blocked_on_render( ["#$n"], '', '' );
    } else {
        $new = AAPP::Doc::Head::blocked_on_render( ["#$n"], $prev, '' );
    }
    my ( $rc, $message ) = AAPP::Config::plan_set_status( $pf, 'blocked' );
    if ( $rc != RETURN_OK ) {
        return ( $rc, $message );
    }
    return _plan_set_header( $pf, 'Blocked On', $new );
}

# Usage     : my @ids = hotfix_list($plan_file)
# Purpose   : The issues in the plan's '* **Emergency Hotfixes:**' line.
# Returns   : List of ids ('#<n>').
sub hotfix_list
{
    my ($pf) = @_;
    my $value = AAPP::Doc::Head->plan_doc($pf)->header('Emergency Hotfixes') // '';
    return grep { /^#(?:[0-9]+|[A-Z][A-Z0-9]*-[0-9]+)$/ } map { tr/ //dr } split( /,/, $value );
}

# Usage     : my ( $rc, $message ) = record_hotfix($plan_file, '12')
# Purpose   : Adds #<n> to the plan's Emergency Hotfixes (append-only, no duplicates); the line goes
#             after the Status line the first time.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub record_hotfix
{
    my ( $pf, $n ) = @_;
    my @cur = hotfix_list($pf);
    if ( grep { $_ eq "#$n" } @cur ) {
        return ( RETURN_OK, '' );
    }
    return _plan_set_header( $pf, 'Emergency Hotfixes', join( ', ', @cur, "#$n" ) );
}

# Usage     : my ( $rc, $message ) = mark_hotfix_limit($plan_file, \@ids)
# Purpose   : Makes the plan's block permanent: '; hotfix limit reached (<ids>)' on its Blocked On line.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub mark_hotfix_limit
{
    my ( $pf, $ids ) = @_;
    my $value = AAPP::Doc::Head->plan_doc($pf)->header('Blocked On');
    return ( RETURN_OK, '' ) if !defined $value;
    return _plan_set_header( $pf, 'Blocked On', "$value; hotfix limit reached (" . join( ', ', @{$ids} ) . ')' );
}

# Usage     : my $file = plan_file_for($plans_dir, 'P-12')
# Purpose   : The plan in current/ a buffer id names: its Plan ID, P-<n> for a bare number, its file
#             name, or a file name starting '<id>-' or 'P<n>-'.
# Returns   : The path, or undef.
sub plan_file_for
{
    my ( $plans, $want ) = @_;
    my $num = $want =~ s/^P-//r;
    foreach my $pf ( grep { !AAPP::MiniPlan::is_mini($_) } _current_plans($plans) ) {
        my $base = File::Basename::basename( $pf, '.md' );
        my $pid  = ( AAPP::Doc::Head->plan_doc($pf)->header('Plan ID') // '' ) =~ s/\s.*//r;
        if ( $pid eq $want || $pid eq "P-$want" || $base eq $want || index( $base, "$want-" ) == 0 || index( $base, "P$num-" ) == 0 ) {
            return $pf;
        }
    }
    return;
}

# Usage     : my @ids = plan_blocked_ids($plan_doc)
# Purpose   : The issues a plan waits for, from its Blocked On line.
# Returns   : List of ids ('#<n>').
sub plan_blocked_ids
{
    my ($doc) = @_;
    my $value = $doc->header('Blocked On');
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
    foreach my $pf ( grep { !AAPP::MiniPlan::is_mini($_) } @current ) {
        my $doc = AAPP::Doc::Head->plan_doc($pf);
        if ( !grep { $_ eq "#$n" } plan_blocked_ids($doc) ) {
            next;
        }
        my $parent = $doc->base_branch();
        if ( !defined $parent ) {
            next;
        }
        my ($gdoc) = grep { ( $_->type() // '' ) eq 'group' && ( $_->header('Feature Branch') // '' ) eq $parent } map { AAPP::Doc::Head->plan_doc($_) } @current;
        my $gf = defined $gdoc ? $gdoc->{file} : undef;
        if ( !defined $gf || $seen{$gf}++ || ( $gdoc->status_slug() // '' ) ne 'in-development' ) {
            next;
        }
        my $gparent = $gdoc->base_branch();
        my $gref    = defined $gparent ? AAPP::State::branch_ref($gparent) : undef;
        if ( !defined $gref ) {
            next;
        }
        my ( undef, $landed ) = AAPP::Git::History::is_ancestor( "$sha^{commit}", $gref );
        my ( undef, $there )  = AAPP::Git::History::is_ancestor( "$sha^{commit}", $parent );
        if ( !$landed || $there ) {
            next;
        }
        my ($merged) = AAPP::Plan::group_merge_parent($gf);
        my $gid = AAPP::Doc::Head->plan_doc($gf)->header('Plan ID') // File::Basename::basename( $gf, '.md' );
        if ( $merged == RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_OK, "Merged '$gparent' into '$parent': #${n}'s fix is there for the members of $gid.", 1 );
        } else {
            AAPP::Logger::print_msg( RETURN_WARN, "'$gparent' does not merge cleanly into '$parent': #${n}'s fix is not there yet. "
                . "Merge it with 'aapp group merge $gid' and resolve the conflict there; 'aapp status' then unblocks the plans that wait for it.", 1 );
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
    my ( undef, $in ) = AAPP::Git::History::is_ancestor( "$sha^{commit}", $ref );
    return $in;
}

# Usage     : my ( $rc, $message ) = issue_unblock_landed($quiet)
# Purpose   : A plan blocked on a closed issue resumes once the fix commit is in its parent branch (or
#             the issue was withdrawn or closed on the tracker). One commit for the plans it changes;
#             each plan resumed is a step's line, and without $quiet so is each plan still waiting,
#             naming the commit and the branch.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message) when the commit fails.
sub issue_unblock_landed
{
    my ($quiet) = @_;
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans ) {
        return ( RETURN_ERROR, 'Not inside a Git repository.' );
    }
    my @paths;
    foreach my $pf ( grep { !AAPP::MiniPlan::is_mini($_) } _current_plans($plans) ) {
        my $doc = AAPP::Doc::Head->plan_doc($pf);
        my $pid = $doc->header('Plan ID') // File::Basename::basename( $pf, '.md' );
        $pid =~ s/\s.*//;
        foreach my $id ( plan_blocked_ids($doc) ) {
            my $n = $id =~ s/^#//r;
            if ( ( issue_locate($n) // '' ) ne 'archive' ) {
                next;
            }
            my $commit = ( issue_archived($n) // { commit => '' } )->{commit};
            my $parent = issue_plan_parent($pf) // '';
            if ( $commit eq 'aborted' || $commit eq 'tracker' || fix_in_parent( $pf, $commit ) ) {
                my ( $u_rc, $u_why ) = plan_unblock( $pf, $n );
                if ( $u_rc != RETURN_OK ) {
                    AAPP::Logger::print_msg( $u_rc, $u_why, 1 );
                    next;
                }
                my $rel = 'current/' . File::Basename::basename($pf);
                push @paths, $rel if !grep { $_ eq $rel } @paths;
                my $how = $commit eq 'aborted' ? 'the issue was withdrawn'
                    : $commit eq 'tracker' ? 'it was closed on the tracker with no fix to wait for'
                    : "its fix (`$commit`) is in '$parent'";
                AAPP::Logger::print_msg( RETURN_OK, "$pid no longer waits for #$n: $how.", 1 );
            } elsif ( !$quiet ) {
                my $from = issue_named_branch($n) // issue_dev_branch() // '';
                AAPP::Logger::print_msg( RETURN_OK, "$pid waits for #$n: fixed on '$from' (`$commit`), not yet in '$parent'. "
                    . "It resumes once '$parent' holds that commit (a merge keeps it; a squash, cherry-pick or rebase does not: 'aapp plan unblock $pid $n').", 1 );
            }
        }
    }
    if ( !@paths ) {
        return ( RETURN_OK, '' );
    }
    my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( 'issue(unblock): fix reached the parent branch', @paths );
    if ( $c_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $c_why );
    }
    return ( RETURN_OK, '' );
}

1;
