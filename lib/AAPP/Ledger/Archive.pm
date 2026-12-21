package AAPP::Ledger::Archive;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK);
use AAPP::Ledger ();
use AAPP::Paths  ();

# The archive ledger (done/000-archive-ledger.md) and each release's ledger (release/<tag>/
# 000-archive-ledger.md), a kind of AAPP::Ledger (P-166): the plan row and the release row, one parser
# and one renderer each, the tables they live in and the lookups. Rows are held oldest first; a new row
# goes at the end of its table.

# The archive ledger's two tables, by heading.
our $SHIPPED    = '🏷️ Shipped Releases';
our $UNRELEASED = '⚡ Current Unreleased Cycle';

# A plan row's columns, in the order a new table has them, and their separator line.
our @PLAN_COLUMNS = ( 'Date Completed', 'Plan ID', 'Plan File', 'Target Issue', 'Verification Commit', 'Impact Summary (Repo-Relative)' );
our $PLAN_SEPARATOR = '| :--- | :--- | :--- | :--- | :--- | :--- |';

# A release row's columns, in the order a new table has them, and their separator line.
our @RELEASE_COLUMNS = ( 'Release', 'Release Date', 'Tag Ledger', 'Plans', 'Issues', 'Verification Commit', 'Impact Summary' );
our $RELEASE_SEPARATOR = '| :--- | :--- | :--- | :---: | :---: | :--- | :--- |';

# ------------------------------------------------------------------------------
# Row formats
# ------------------------------------------------------------------------------

# Usage     : my $plan = plan_row_parse($row)
# Purpose   : A plan row (a hash by header name, as AAPP::Ledger gives it) as its fields.
# Returns   : { date, plan_id, file, link, target_issue, commit, summary }; dies when the row lacks a
#             column of a plan row.
sub plan_row_parse
{
    my ($row) = @_;
    row_check( $row, @PLAN_COLUMNS );
    my $file = $row->{'Plan File'};
    return {
        date         => $row->{'Date Completed'},
        plan_id      => AAPP::Ledger::cell_text( $row->{'Plan ID'} ),
        file         => AAPP::Ledger::cell_text($file),
        link         => AAPP::Ledger::cell_link($file) // AAPP::Ledger::cell_text($file),
        target_issue => cell_plain( $row->{'Target Issue'} ),
        commit       => AAPP::Ledger::cell_text( $row->{'Verification Commit'} ),
        summary      => cell_plain( $row->{'Impact Summary (Repo-Relative)'} ),
    };
}

# Usage     : my $cells = plan_row_render({ date, plan_id, file, link, target_issue, commit, summary })
# Purpose   : A plan row's cells by header name, as AAPP::Ledger writes them; the link is the file name
#             unless given ('plans/<file>' in a release's ledger).
# Returns   : The hash of cells.
sub plan_row_render
{
    my ($plan) = @_;
    return {
        'Date Completed'                 => $plan->{date},
        'Plan ID'                        => "`$plan->{plan_id}`",
        'Plan File'                      => "[`$plan->{file}`](" . ( $plan->{link} // $plan->{file} ) . ')',
        'Target Issue'                   => $plan->{target_issue},
        'Verification Commit'            => "`$plan->{commit}`",
        'Impact Summary (Repo-Relative)' => $plan->{summary},
    };
}

# Usage     : my $release = release_row_parse($row)
# Purpose   : A release row (a hash by header name) as its fields.
# Returns   : { tag, date, ledger, plans, issues, commit, summary }; dies when the row lacks a column of a
#             release row.
sub release_row_parse
{
    my ($row) = @_;
    row_check( $row, @RELEASE_COLUMNS );
    return {
        tag     => AAPP::Ledger::cell_text( $row->{Release} ),
        date    => $row->{'Release Date'},
        ledger  => AAPP::Ledger::cell_link( $row->{'Tag Ledger'} ) // '',
        plans   => $row->{Plans},
        issues  => $row->{Issues},
        commit  => AAPP::Ledger::cell_text( $row->{'Verification Commit'} ),
        summary => cell_plain( $row->{'Impact Summary'} ),
    };
}

# Usage     : my $cells = release_row_render({ tag, date, plans, issues, commit [, summary] })
# Purpose   : A release row's cells by header name; the tag ledger link from AAPP::Paths, relative to the
#             archive ledger; the summary 'Release milestone <tag>' unless given.
# Returns   : The hash of cells.
sub release_row_render
{
    my ($release) = @_;
    my $tag = $release->{tag};
    return {
        Release               => "`$tag`",
        'Release Date'        => $release->{date},
        'Tag Ledger'          => "[`$tag Ledger`](.." . AAPP::Paths::release_ledger( $tag, '' ) . ')',
        Plans                 => $release->{plans},
        Issues                => $release->{issues},
        'Verification Commit' => "`$release->{commit}`",
        'Impact Summary'      => $release->{summary} // "Release milestone $tag",
    };
}

# Usage     : my @lines = plan_table()
# Purpose   : The header and separator lines of a new table of plan rows.
# Returns   : The two lines.
sub plan_table
{
    return ( '| ' . join( ' | ', @PLAN_COLUMNS ) . ' |', $PLAN_SEPARATOR );
}

# Usage     : my @lines = release_table()
# Purpose   : The header and separator lines of a new Shipped Releases table.
# Returns   : The two lines.
sub release_table
{
    return ( '| ' . join( ' | ', @RELEASE_COLUMNS ) . ' |', $RELEASE_SEPARATOR );
}

# ------------------------------------------------------------------------------
# Writes, one row each, under the file's lease
# ------------------------------------------------------------------------------

# Usage     : my ( $rc, $message ) = plan_add($file, { date, plan_id, file, ... })
# Purpose   : Adds a plan row at the end of its table: Current Unreleased Cycle in the archive ledger,
#             the only table in a release's ledger.
# Returns   : What AAPP::Ledger::append returns.
sub plan_add
{
    my ( $file, $plan ) = @_;
    return AAPP::Ledger::append( $file, _plan_heading($file), plan_row_render($plan) );
}

# Usage     : my ( $rc, $message ) = plan_commit_swap($file, 'P-12', $old_sha, $new_sha)
# Purpose   : The plan's row names the commit that took the recorded one's place (a later squash).
# Returns   : What AAPP::Ledger::replace returns; dies when no row has the id, or its commit is not $old.
sub plan_commit_swap
{
    my ( $file, $pid, $old, $new ) = @_;
    my $row = _plan_row( $file, $pid );
    my $was = AAPP::Ledger::cell_text( $row->{'Verification Commit'} );
    die "AAPP: the row of $pid in $file names commit $was, not $old.\n" if $was ne $old;
    return AAPP::Ledger::replace( $file, _plan_heading($file), $row, { 'Verification Commit' => "`$new`" } );
}

# Usage     : my ( $rc, $message ) = release_add($file, { tag, date, plans, issues, commit })
# Purpose   : Adds a release row at the end of Shipped Releases.
# Returns   : What AAPP::Ledger::append returns.
sub release_add
{
    my ( $file, $release ) = @_;
    return AAPP::Ledger::append( $file, $SHIPPED, release_row_render($release) );
}

# Usage     : my ( $rc, $message ) = unreleased_clear($file)
# Purpose   : Empties Current Unreleased Cycle (a release took its plans), one row per write.
# Returns   : (RETURN_OK, ''), or the first failed write's (rc, message).
sub unreleased_clear
{
    my ($file) = @_;
    foreach my $row ( AAPP::Ledger::rows( $file, $UNRELEASED ) ) {
        my ( $rc, $why ) = AAPP::Ledger::remove( $file, $UNRELEASED, $row );
        return ( $rc, $why ) if $rc != RETURN_OK;
    }
    return ( RETURN_OK, '' );
}

# ------------------------------------------------------------------------------
# Lookups
# ------------------------------------------------------------------------------

# Usage     : my @plans = plans($file)
# Purpose   : The plan rows of a ledger, parsed, in file order (oldest first).
# Returns   : The list of plan_row_parse hashes.
sub plans
{
    my ($file) = @_;
    return map { plan_row_parse($_) } AAPP::Ledger::rows( $file, _plan_heading($file) );
}

# Usage     : my $plan = find_by_id($file, 'P-12')
# Purpose   : The plan row whose Plan ID is the id.
# Returns   : Its plan_row_parse hash, or undef.
sub find_by_id
{
    my ( $file, $pid ) = @_;
    my ($row) = AAPP::Ledger::find( $file, _plan_heading($file), 'Plan ID', $pid );
    return defined $row ? plan_row_parse($row) : undef;
}

# Usage     : my @plans = find_by_slug($file, 'ledger-base')
# Purpose   : The plan rows whose linked file's stem is the slug (a file name's '.md' ignored); when none
#             is, those whose stem holds it.
# Returns   : The list of plan_row_parse hashes, in file order.
sub find_by_slug
{
    my ( $file, $slug ) = @_;
    return slug_match( $slug, plans($file) );
}

# Usage     : my @ids = plan_ids($file)
# Purpose   : The plan ids of a ledger's plan rows (for the next free plan id).
# Returns   : The ids ('P-12'), in file order.
sub plan_ids
{
    my ($file) = @_;
    return map { $_->{plan_id} } plans($file);
}

# Usage     : my @releases = releases($file)
# Purpose   : The release rows of the archive ledger's Shipped Releases, newest first.
# Returns   : The list of release_row_parse hashes.
sub releases
{
    my ($file) = @_;
    my @releases = reverse map { release_row_parse($_) } AAPP::Ledger::rows( $file, $SHIPPED );
    return @releases;
}

# Usage     : my @hits = slug_match('ledger-base', @parsed_rows)
# Purpose   : The rows whose linked file's stem is the slug (a '.md' on it ignored), else those whose stem
#             holds it. The one slug rule of the plan ledgers (AAPP::Ledger::Aborted uses it too).
# Returns   : The matching rows, in the order given.
sub slug_match
{
    my ( $slug, @rows ) = @_;
    $slug =~ s/\.md\z//;
    my @stems = map { File::Basename::basename( $_->{link}, '.md' ) } @rows;
    my @exact = grep { $stems[$_] eq $slug } 0 .. $#rows;
    my @hits  = @exact ? @exact : grep { index( $stems[$_], $slug ) >= 0 } 0 .. $#rows;
    my @found = @rows[@hits];
    return @found;
}

# ------------------------------------------------------------------------------
# Internals
# ------------------------------------------------------------------------------

# Usage     : my $heading = _plan_heading($file)
# Purpose   : The heading of a ledger's plan rows: Current Unreleased Cycle in the archive ledger (as
#             AAPP::Paths names it for the file's plans root), none in a release's ledger (its only table).
# Returns   : The heading, or undef.
sub _plan_heading
{
    my ($file) = @_;
    my $plans = File::Basename::dirname( File::Basename::dirname($file) );
    return $file eq AAPP::Paths::archive_ledger($plans) ? $UNRELEASED : undef;
}

# Usage     : my $row = _plan_row($file, 'P-12')
# Purpose   : The raw row (hash by header name) of a plan id.
# Returns   : The hash; dies when no row has the id.
sub _plan_row
{
    my ( $file, $pid ) = @_;
    my ($row) = AAPP::Ledger::find( $file, _plan_heading($file), 'Plan ID', $pid );
    die "AAPP: no row of $pid in $file.\n" if !defined $row;
    return $row;
}

# Usage     : row_check($row, @columns)
# Purpose   : Refuses a row whose table lacks a column the row kind needs, naming it. Shared by the plan
#             ledgers (AAPP::Ledger::Aborted uses it too).
# Returns   : 1; dies otherwise.
sub row_check
{
    my ( $row, @columns ) = @_;
    foreach my $name (@columns) {
        die "AAPP: the table has no column '$name' (columns: " . join( ', ', sort keys %{$row} ) . ").\n" if !exists $row->{$name};
    }
    return 1;
}

# Usage     : my $text = cell_plain('a \| b')
# Purpose   : A free-text cell's text: an escaped '\|' back to '|' (AAPP::Ledger escapes it on write).
#             Shared by the plan ledgers.
# Returns   : The text.
sub cell_plain
{
    my ($cell) = @_;
    return $cell =~ s/\\\|/|/gr;
}

1;
