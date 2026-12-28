package AAPP::Amend;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Doc ();
use AAPP::Doc::Body ();
use AAPP::Doc::Head ();
use AAPP::Doc::Ledger ();
use AAPP::Doc::Targets ();
use AAPP::Implemented ();
use AAPP::MiniPlan ();
use AAPP::Paths ();
use AAPP::State ();

# The amendment requests across plans (P-130, P-205): a group plan keeps its ledger under
# '## 📋 Amendments Ledger' ('### Scope Requests', '### Decisions', '### Refreshes'); every plan keeps its
# deviations, and a plan in no group its own file requests, under '### Amendments' at the end of its §4.
# Each line is parsed by AAPP::Doc::Ledger; this module gathers the rows of the documents it is given, or
# of the plans in current/, and returns them.

our $LEDGER_HEADING    = '## 📋 Amendments Ledger';
our $REQUESTS_HEADING  = '### Scope Requests';
our $DECISIONS_HEADING = '### Decisions';
our $REFRESHES_HEADING = '### Refreshes';
our $AMENDS_HEADING    = '### Amendments';

# The section of a group plan its ledger is, by name.
my $LEDGER_KEY = 'Amendments Ledger';

# A request state that holds its file against every other plan.
our $HOLDING_STATE = qr/^(?:approved\b|committed$|landed\b)/;

# Usage     : my @lines = _lines($doc, '### Scope Requests', $in_ledger)
# Purpose   : The lines under a level-3 heading: inside a group's ledger section, or in any section.
# Returns   : List of lines.
sub _lines
{
    my ( $doc, $heading, $in_ledger ) = @_;
    my $name = ( AAPP::Doc::heading($heading) )[1];
    return $doc->sub_lines( $name, 0, $in_ledger ? $LEDGER_KEY : undef );
}

# Usage     : my $ledger = ledger_file($doc)
# Purpose   : Where a plan's file requests are kept: its group plan's ledger (a group plan keeps its own),
#             or, for a plan in no group, the plan itself.
# Returns   : The ledger's plan file, or undef when the plan's group is not in current/.
sub ledger_file
{
    my ($doc) = @_;
    if ( ( $doc->type() // '' ) eq 'group' ) {
        return $doc->{file};
    }
    my $gid = $doc->header('Group') // '';
    if ( $gid !~ /^P-([0-9]+)$/ ) {
        return $doc->{file};
    }
    my $root = AAPP::State::plans_root();
    my ($gf) = defined $root ? sort glob("$root/current/P$1-*.md") : ();
    return $gf;
}

# Usage     : my $r = parse_request($line)
# Purpose   : A request line (AAPP::Doc::Ledger::request_parse), with the line itself.
# Returns   : Hash ref (n, date, requester, path, heading, summary, owner, land_now, state, line), or
#             undef for any other line.
sub parse_request
{
    my ($line) = @_;
    my $r = AAPP::Doc::Ledger::request_parse( $line // '' ) // return;
    $r->{line} = $line;
    return $r;
}

# Usage     : my @requests = requests($ledger_doc)
# Purpose   : The file and heading requests a ledger keeps, in order: a group plan's '### Scope Requests',
#             a plan's own R lines under '### Amendments'.
# Returns   : List of hash refs (as parse_request).
sub requests
{
    my ($doc) = @_;
    my @lines = ( $doc->type() // '' ) eq 'group' ? _lines( $doc, $REQUESTS_HEADING, 1 ) : _lines( $doc, $AMENDS_HEADING, 0 );
    return grep {defined} map { parse_request($_) } @lines;
}

# Usage     : my @corrections = corrections($archived_plan_doc)
# Purpose   : An archived plan's corrections: its C lines under '### Amendments'
#             (AAPP::Doc::Ledger::correction_parse), each with the line itself.
# Returns   : List of hash refs (n, date, requester, files, reason, state, line).
sub corrections
{
    my ($doc) = @_;
    my @out;
    foreach my $line ( _lines( $doc, $AMENDS_HEADING, 0 ) ) {
        my $c = AAPP::Doc::Ledger::correction_parse($line) // next;
        push @out, { %{$c}, line => $line };
    }
    return @out;
}

# Usage     : my @decisions = decisions($group_doc)
# Purpose   : A group ledger's decisions: '- **D<k>** <date> · § <heading> · [R<n> · ]<reason>'.
# Returns   : List of hash refs (k, date, heading, r, reason, line).
sub decisions
{
    my ($doc) = @_;
    my @out;
    foreach my $line ( _lines( $doc, $DECISIONS_HEADING, 1 ) ) {
        my $d = AAPP::Doc::Ledger::decision_parse($line) // next;
        push @out, { %{$d}, line => $line };
    }
    return @out;
}

# Usage     : my @refreshes = refreshes($group_doc)
# Purpose   : A group ledger's refresh lines (AAPP::Doc::Ledger::refresh_parse), each with the line itself
#             and whether it is open.
# Returns   : List of hash refs (n, date, file, heading, change, by, commit, state, open, line).
sub refreshes
{
    my ($doc) = @_;
    my @out;
    foreach my $line ( _lines( $doc, $REFRESHES_HEADING, 1 ) ) {
        my $u = AAPP::Doc::Ledger::refresh_parse($line) // next;
        push @out, { %{$u}, open => $u->{state} eq 'open' ? 1 : 0, line => $line };
    }
    return @out;
}

# Usage     : my @deviations = deviations($plan_doc)
# Purpose   : A plan's deviations: '- **DEV-<n>** <date> · [`<path>` · ]<why>[ — withdrawn: <reason>]'
#             under '### Amendments'.
# Returns   : List of hash refs (n, date, path, why, state: '' while in force, line).
sub deviations
{
    my ($doc) = @_;
    my @out;
    foreach my $line ( _lines( $doc, $AMENDS_HEADING, 0 ) ) {
        my $d = AAPP::Doc::Ledger::deviation_parse($line) // next;
        push @out, { %{$d}, line => $line };
    }
    return @out;
}

# Usage     : my @docs = _current_docs()
# Purpose   : The plans in current/ (registers left out), each read once.
# Returns   : List of documents, by file name.
sub _current_docs
{
    my $root = AAPP::State::plans_root() // return ();
    return map { AAPP::Doc::Head->plan_doc($_) } grep { File::Basename::basename($_) !~ /^000-/ } sort glob("$root/current/*.md");
}

# Usage     : my @ledgers = open_ledgers([@docs])
# Purpose   : Every ledger that can hold a file now: the group plans and the plans in no group in current/
#             (mini plans left out); from the documents given, else read here.
# Returns   : List of documents.
sub open_ledgers
{
    my @docs = @_ ? @_ : _current_docs();
    return grep { !AAPP::MiniPlan::is_mini( $_->{file} ) && ( ( $_->type() // '' ) eq 'group' || ( $_->header('Group') // '' ) eq '' ) } @docs;
}

# Usage     : my @claims = claims_for_path($path)
# Purpose   : The one reader of claims: who holds a Target Files entry, by overlap. A plan in development or
#             implemented holds its Target Files, a landed amendment's record ('-> R<n> (by …)') excepted; a
#             request holds its file while approved, committed or landed, read from the ledger's states.
# Returns   : List of hash refs (plan, target (the holder's entry), via 'target' | 'request', n, state,
#             ledger), one per overlapping entry, a plan's identical entry first.
sub claims_for_path
{
    my ($path) = @_;
    if ( !defined $path || $path eq '' ) {
        return ();
    }
    my @docs = _current_docs();
    my @claims;
    foreach my $doc (@docs) {
        if ( ( $doc->type() // '' ) eq 'group' || !AAPP::Implemented::holds_targets( $doc->status_slug() // '' ) ) {
            next;
        }
        my @held = grep { AAPP::Paths::patterns_overlap( $_, $path ) } AAPP::Doc::Targets::paths( $doc, 'targets' );
        if ( !@held ) {
            next;
        }
        my %landed = map { $_->{path} => 1 } grep { $_ && $_->{done} && $_->{why} =~ /^R[0-9]+ \(by / }
            map { scalar AAPP::Doc::Targets::target_parse($_) } map { AAPP::Doc::Body::body_lines( $doc->section_list($_) ) } $doc->sections();
        my $id = $doc->header('Plan ID') // File::Basename::basename( $doc->{file}, '.md' );
        foreach my $entry ( ( grep { $_ eq $path } @held ), ( grep { $_ ne $path } @held ) ) {
            if ( !$landed{$entry} ) {
                push @claims, { plan => $id, target => $entry, via => 'target', n => '', state => '', ledger => '' };
            }
        }
    }
    foreach my $ledger ( open_ledgers(@docs) ) {
        foreach my $r ( grep { $_->{state} =~ $HOLDING_STATE && AAPP::Paths::patterns_overlap( $_->{path}, $path ) } requests($ledger) ) {
            push @claims, { plan => $r->{requester}, target => $r->{path}, via => 'request', n => $r->{n}, state => $r->{state}, ledger => $ledger->{file} };
        }
    }
    return @claims;
}

# Usage     : my @holders = request_holders($request)
# Purpose   : Who holds a request's file now, apart from its requester: plans in development that declare
#             it and other requests not closed. Read when shown, never written into the line.
# Returns   : List of texts ('R<n> (P-<id>)' or 'P-<id>'), each once.
sub request_holders
{
    my ($r) = @_;
    if ( ( $r->{path} // '' ) eq '' ) {
        return ();
    }
    my %seen;
    return grep { !$seen{$_}++ } map { $_->{via} eq 'request' ? "R$_->{n} ($_->{plan})" : $_->{plan} } grep { $_->{plan} ne $r->{requester} } claims_for_path( $r->{path} );
}

# Usage     : my @paths = granted_paths($plan_doc)
# Purpose   : The files a plan may write by its approved requests not yet committed (one commit each); a
#             'land-now' request is made in its own mini plan, never in the requester's checkout.
# Returns   : List of paths.
sub granted_paths
{
    my ($doc) = @_;
    my $id = $doc->header('Plan ID') // '';
    my $lf = ledger_file($doc);
    if ( $id eq '' || !defined $lf ) {
        return ();
    }
    my $ledger = $lf eq ( $doc->{file} // '' ) ? $doc : AAPP::Doc::Head->plan_doc($lf);
    return map { $_->{path} } grep { $_->{requester} eq $id && $_->{path} ne '' && !$_->{land_now} && $_->{state} =~ /^approved\b/ } requests($ledger);
}

1;
