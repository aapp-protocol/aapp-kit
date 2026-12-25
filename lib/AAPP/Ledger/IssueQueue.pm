package AAPP::Ledger::IssueQueue;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::IssueId ();
use AAPP::Ledger  ();

# The issue work queue (issues_road_map.md), a kind of AAPP::Ledger over its list sections (P-166): the
# blocker line '- [ ] #<n> -> <text> (blocks P-<id>)' under 🧱 Plan Blockers and the queued line
# '- [ ] #<n> -> <symptom> (queued <date>)' under a level of 📋 Queued, one parser and one renderer each.
# A ticked line ('- [x]') is done. Inside a level the oldest line comes first. A queue file that does not
# exist yet is an empty queue to the readers; the writers need it (`aapp init` seeds it).

# The sections, by heading: the plan blockers, the queued issues and their levels in board order.
our $BLOCKERS = '🧱 Plan Blockers';
our $QUEUED   = '📋 Queued';
our @LEVELS   = qw(urgent normal low);
our %HEADING  = ( urgent => '🔺 Urgent', normal => 'Normal', low => 'Low' );

# The parts of a line around its text.
my $ARROW  = ' -> ';
my $BLOCKS = ' (blocks ';
my $QUEUE  = ' (queued ';

# ------------------------------------------------------------------------------
# Line formats
# ------------------------------------------------------------------------------

# Usage     : my $entry = blocker_parse('- [ ] #12 -> text (blocks P-30)')
# Purpose   : A blocker line as its fields; the line's text kept as 'line'.
# Returns   : { id, text, plan, done, line } (id the body, '12'; plan '' when the line names none); dies
#             on a line that is no checkbox line of an issue.
sub blocker_parse
{
    my ($line) = @_;
    my $entry = _split($line);
    ( $entry->{text}, $entry->{plan} ) = _tail( $entry->{text}, $BLOCKS );
    return $entry;
}

# Usage     : my $line = blocker_render({ id, text, plan })
# Purpose   : A blocker line's text, open.
# Returns   : The line.
sub blocker_render
{
    my ($entry) = @_;
    return "- [ ] #$entry->{id}$ARROW$entry->{text}$BLOCKS$entry->{plan})";
}

# Usage     : my $entry = queued_parse('- [ ] #12 -> symptom (queued 2026-12-20)')
# Purpose   : A queued line as its fields; the line's text kept as 'line'.
# Returns   : { id, text, date, done, line } ('' for a date the line lacks); dies as blocker_parse does.
sub queued_parse
{
    my ($line) = @_;
    my $entry = _split($line);
    ( $entry->{text}, $entry->{date} ) = _tail( $entry->{text}, $QUEUE );
    return $entry;
}

# Usage     : my $line = queued_render({ id, text, date })
# Purpose   : A queued line's text, open.
# Returns   : The line.
sub queued_render
{
    my ($entry) = @_;
    return "- [ ] #$entry->{id}$ARROW$entry->{text}$QUEUE$entry->{date})";
}

# ------------------------------------------------------------------------------
# Lookups
# ------------------------------------------------------------------------------

# Usage     : my @entries = blockers($file)
# Purpose   : The open blocker lines, in file order.
# Returns   : The list of blocker_parse hashes; empty when the file does not exist.
sub blockers
{
    my ($file) = @_;
    my @entries;
    return @entries if !-e $file;
    @entries = grep { !$_->{done} } map { blocker_parse($_) } AAPP::Ledger::lines( $file, $BLOCKERS );
    return @entries;
}

# Usage     : my @entries = queued($file)
# Purpose   : The open queued lines in board order: the levels in turn, the lines of each in file order.
# Returns   : The list of queued_parse hashes, each with its 'level'; empty when the file does not exist.
sub queued
{
    my ($file) = @_;
    my @entries;
    return @entries if !-e $file;
    foreach my $level (@LEVELS) {
        push @entries, map { +{ %{$_}, level => $level } } grep { !$_->{done} } map { queued_parse($_) } AAPP::Ledger::lines( $file, $HEADING{$level} );
    }
    return @entries;
}

# Usage     : my $level = level_of($file, '12')
# Purpose   : The level an issue is queued at.
# Returns   : 'urgent', 'normal' or 'low'; undef when it is not queued.
sub level_of
{
    my ( $file, $id ) = @_;
    my $entry = _queued_entry( $file, $id );
    return defined $entry ? $entry->{level} : undef;
}

# Usage     : my $date = date_of($file, '12')
# Purpose   : The date an issue was queued, from its '(queued <date>)'.
# Returns   : The date; undef when it is not queued or its line carries no date.
sub date_of
{
    my ( $file, $id ) = @_;
    my $entry = _queued_entry( $file, $id );
    return defined $entry && $entry->{date} ne '' ? $entry->{date} : undef;
}

# Usage     : my @headings = sections($file)
# Purpose   : The queue's own headings the file has, in board order (for the health check).
# Returns   : The headings' text; empty when the file does not exist.
sub sections
{
    my ($file) = @_;
    my @found;
    return @found if !-e $file;
    foreach my $heading ( $BLOCKERS, $QUEUED, map { $HEADING{$_} } @LEVELS ) {
        if ( eval { AAPP::Ledger::lines( $file, $heading ); 1 } ) {
            push @found, $heading;
            next;
        }
        die $@ if $@ !~ /^AAPP: no heading /;
    }
    return @found;
}

# Usage     : my @ids = done_ids($file)
# Purpose   : The issues whose line is ticked, in board order (blockers first).
# Returns   : The ids; empty when the file does not exist.
sub done_ids
{
    my ($file) = @_;
    my @ids;
    return @ids if !-e $file;
    @ids = map { $_->{id} } grep { $_->{done} } map { _split($_) } map { AAPP::Ledger::lines( $file, $_ ) } $BLOCKERS, map { $HEADING{$_} } @LEVELS;
    return @ids;
}

# ------------------------------------------------------------------------------
# Writes, one line each, under the file's lease
# ------------------------------------------------------------------------------

# Usage     : my ( $rc, $message ) = blocker_add($file, { id, text, plan })
# Purpose   : Adds a blocker line at the end of Plan Blockers (an issue may block several plans).
# Returns   : What AAPP::Ledger::line_add returns.
sub blocker_add
{
    my ( $file, $entry ) = @_;
    return AAPP::Ledger::line_add( $file, $BLOCKERS, blocker_render($entry) );
}

# Usage     : my ( $rc, $message ) = queue_add($file, { id, text, date }, 'normal')
# Purpose   : Queues an issue at the end of a level.
# Returns   : What AAPP::Ledger::line_add returns; dies on an unknown level or an issue queued already.
sub queue_add
{
    my ( $file, $entry, $level ) = @_;
    _level_check($level);
    my $at = level_of( $file, $entry->{id} );
    die "AAPP: #$entry->{id} is queued already ($at) in $file.\n" if defined $at;
    return AAPP::Ledger::line_add( $file, $HEADING{$level}, queued_render($entry) );
}

# Usage     : my ( $rc, $message ) = queue_set($file, '12', 'urgent')
# Purpose   : Moves a queued issue to the end of a level with its line text (its date kept): the line is
#             taken out, then added (two writes).
# Returns   : (RETURN_OK, ''), or a failed write's (rc, message); dies on an unknown level or an issue not
#             queued.
sub queue_set
{
    my ( $file, $id, $level ) = @_;
    _level_check($level);
    my $entry = _queued_entry( $file, $id );
    die "AAPP: #$id is not queued in $file.\n" if !defined $entry;
    my ( $rc, $why ) = AAPP::Ledger::line_remove( $file, $HEADING{ $entry->{level} }, _is($id) );
    return ( $rc, $why ) if $rc != RETURN_OK;
    return AAPP::Ledger::line_add( $file, $HEADING{$level}, $entry->{line} );
}

# Usage     : my ( $rc, $message, $changed ) = prune($file, '12')
# Purpose   : Takes every line of an issue off the queue, open or ticked, blockers and levels alike (its
#             fix closed it), one line per write.
# Returns   : (RETURN_OK, '', 0) when it has no line (or there is no queue); else (RETURN_OK, '', 1), or
#             the first failed write's (rc, message, 1).
sub prune
{
    my ( $file, $id ) = @_;
    my $changed = 0;
    return ( RETURN_OK, '', $changed ) if !-e $file;
    foreach my $heading ( $BLOCKERS, map { $HEADING{$_} } @LEVELS ) {
        foreach ( grep { _is($id)->($_) } AAPP::Ledger::lines( $file, $heading ) ) {
            my ( $rc, $why ) = AAPP::Ledger::line_remove( $file, $heading, _is($id) );
            return ( $rc, $why, 1 ) if $rc != RETURN_OK;
            $changed = 1;
        }
    }
    return ( RETURN_OK, '', $changed );
}

# ------------------------------------------------------------------------------
# Internals
# ------------------------------------------------------------------------------

# Usage     : my $entry = _split('- [x] #12 -> text (queued 2026-12-20)')
# Purpose   : The parts every queue line has: its checkbox, its issue id and the text after the arrow.
# Returns   : { id, text, done, line }; dies on a line that is no checkbox line of an issue.
sub _split
{
    my ($line) = @_;
    my $open  = index( $line, '- [' );
    my $close = $open >= 0 ? index( $line, ']', $open + 3 ) : -1;
    die "AAPP: malformed issue queue line: $line\n" if $open < 0 || $close < 0 || substr( $line, 0, $open ) =~ /\S/;
    my $mark = substr( $line, $open + 3, $close - $open - 3 );
    die "AAPP: malformed issue queue line: $line\n" if ( $mark ne '' && $mark ne ' ' && lc $mark ne 'x' ) || substr( $line, $close + 1, 1 ) !~ /\A[ \t]\z/;
    my $rest = substr( $line, $close + 1 ) =~ s/^[ \t]+//r;
    my $end  = index( $rest, ' ' );
    my $word = $end >= 0 ? substr( $rest, 0, $end ) : $rest;
    die "AAPP: malformed issue queue line: $line\n" if substr( $word, 0, 1 ) ne '#';
    my ( $rc, $id ) = AAPP::IssueId::issue_id_body($word);
    die "AAPP: malformed issue queue line: $line\n" if $rc != RETURN_OK;
    my $text = $end >= 0 ? substr( $rest, $end ) : '';
    $text = index( $text, $ARROW ) == 0 ? substr( $text, length $ARROW ) : $text =~ s/^ //r;
    return { id => $id, text => $text, done => lc $mark eq 'x' ? 1 : 0, line => $line };
}

# Usage     : my ( $text, $value ) = _tail('text (queued 2026-12-20)', ' (queued ')
# Purpose   : A line's text split at its last '<mark><value>)'.
# Returns   : (text, value), or (the text, '') when it does not end so.
sub _tail
{
    my ( $text, $mark ) = @_;
    my $at = rindex( $text, $mark );
    return ( $text, '' ) if $at < 0 || substr( $text, -1 ) ne ')';
    return ( substr( $text, 0, $at ), substr( $text, $at + length($mark), -1 ) );
}

# Usage     : my $entry = _queued_entry($file, '12')
# Purpose   : The open queued line of an issue.
# Returns   : Its queued hash with its level, or undef.
sub _queued_entry
{
    my ( $file, $id ) = @_;
    my $body = _body($id);
    my ($entry) = grep { $_->{id} eq $body } queued($file);
    return $entry;
}

# Usage     : my $match = _is('12')
# Purpose   : The line matcher AAPP::Ledger takes: a line of an issue id, open or ticked.
# Returns   : The sub.
sub _is
{
    my ($id) = @_;
    my $body = _body($id);
    return sub { _split( $_[0] )->{id} eq $body };
}

# Usage     : my $body = _body('#12')
# Purpose   : An id as the user may write it (12, #12), as its body.
# Returns   : The body; dies on a malformed id.
sub _body
{
    my ($id) = @_;
    my ( $rc, $body ) = AAPP::IssueId::issue_id_body($id);
    die "AAPP: $body\n" if $rc != RETURN_OK;
    return $body;
}

# Usage     : _level_check('urgent')
# Purpose   : Refuses a level the queue does not have.
# Returns   : 1; dies otherwise.
sub _level_check
{
    my ($level) = @_;
    die "AAPP: no issue queue level '" . ( $level // '' ) . "' (one of @LEVELS).\n" if !exists $HEADING{ $level // '' };
    return 1;
}

1;
