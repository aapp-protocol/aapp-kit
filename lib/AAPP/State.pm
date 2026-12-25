package AAPP::State;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Find     ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR RETURN_NOT_FOUND DEFAULT_COMMIT_MODE
    DEFAULT_CHANGELOG_MODE DEFAULT_SUBJECT_MAX_LEN MIN_SUBJECT_MAX_LEN DEFAULT_DEV_BRANCHES
    DEFAULT_REMOTE STATE_HOME_DEFAULT);
use AAPP::Config ();
use AAPP::Util ();
use AAPP::Doc::Head ();
use AAPP::Doc::Ledger ();
use AAPP::Doc::Targets ();
use AAPP::IssueId ();
use AAPP::Logger ();
use AAPP::MiniPlan ();
use AAPP::Paths ();

our %files;
our %plan_views;
our $plans_dir;

# §4 headings that list paths, by what they grant; matched by name, emoji decorative.
our %SECTION_HEADINGS = (
    targets   => [ 'Target Files', 'Required Test Files' ],
    oob       => ['Out of Bounds'],
    req_files => ['Required Test Files'],
);
our $REQUIRED_FILES_HEADING = 'Required Test Files';
our $REQUIRED_TESTS_HEADING = 'Required Tests';

# Words before a Target Files path that are not the path (AAPP::Doc::Targets' list).
our @ACTION_MARKERS = @AAPP::Doc::Targets::TARGET_MARKERS;

my @SHARED_DOCS = qw(CHANGELOG.md README.md MANUAL.md CHEATSHEET.md COOKBOOK.md CODEMAP.md ARCHITECTURE.md ISSUES.md);

# The plan resolver's scopes: current/ by its files, the ledger scopes by their rows; 'all' searches
# current/ and then each ledger scope, in this order.
our @LEDGER_SCOPES = qw(done aborted release);
our @PLAN_SCOPES   = ( 'current', @LEDGER_SCOPES, 'all' );

# ------------------------------------------------------------------------------
# Files: read once per process, decoded as UTF-8
# ------------------------------------------------------------------------------

# Usage     : my $lines = file_lines($path)
# Purpose   : The lines of a text file (without newlines), read once per process and cached.
# Returns   : Array ref, or undef when the file does not exist or cannot be read.
sub file_lines
{
    my ($path) = @_;
    if ( exists $files{$path} ) {
        return $files{$path};
    }
    my $fh;
    if ( !-f $path || !open( $fh, '<:encoding(UTF-8)', $path ) ) {
        return;
    }
    my @lines = <$fh>;
    close($fh);
    chomp(@lines);
    $files{$path} = \@lines;
    return \@lines;
}

# Usage     : forget($path)
# Purpose   : Drops a cached file (and a plan's view) after a writer changed it, so the next read sees
#             the change.
# Returns   : undef
sub forget
{
    my ($path) = @_;
    delete $files{$path};
    delete $plan_views{$path};
    return;
}

# Usage     : my $dir = plans_root()
# Purpose   : The plans worktree this process reads: $AAPP::State::plans_dir when a caller set it, else Paths.
# Returns   : The directory, or undef when there is none.
sub plans_root
{
    if ( defined $plans_dir ) {
        return $plans_dir;
    }
    return AAPP::Paths::resolve()->{plans_dir};
}

# ------------------------------------------------------------------------------
# Plan files
# ------------------------------------------------------------------------------

# Usage     : my $view = _view($plan_file)
# Purpose   : What this process read of a plan, once (AAPP::Doc::Head): its type, doc header values
#             and sections (key, heading, lines), lines without their endings.
#             The document itself is not kept; forget drops the view.
# Returns   : The view; an empty one for a missing file, one carrying error (Doc's message) for an
#             unreadable one.
sub _view
{
    my ($file) = @_;
    if ( exists $plan_views{$file} ) {
        return $plan_views{$file};
    }
    my %view = ( type => undef, fields => {}, sections => [] );
    if ( defined $file && -f $file ) {
        my ( $d_rc, $doc ) = AAPP::Doc::Head->plan_read($file);
        if ( $d_rc != RETURN_OK ) {
            $view{error} = $doc;
        }
        else {
            $view{type}   = $doc->type();
            $view{fields} = { map { ( $_ => $doc->header($_) ) } $doc->header() };
            $view{sections} = _section_views($doc);
        }
    }
    $plan_views{$file} = \%view;
    return \%view;
}

# Usage     : my $sections = _section_views($doc)
# Purpose   : A plan document's sections before its custom block, each { key, heading, lines }: its lines
#             without their endings, each fence item kept as the item.
# Returns   : Array ref of the sections, in order.
sub _section_views
{
    my ($doc) = @_;
    my @sections;
    my $last = defined $doc->{custom} ? $doc->{custom} - 1 : $#{ $doc->{blocks} };
    foreach my $b ( 1 .. $last ) {
        my @lines = map { ref($_) ? $_ : AAPP::Doc::bare($_) } @{ $doc->{blocks}[$b] };
        my $heading = shift @lines;
        push @sections, { key => $doc->section_key($heading), heading => $heading, lines => \@lines };
    }
    return \@sections;
}

# Usage     : my $value = plan_field($plan_file, 'Also Closes')
# Purpose   : A doc header item's value (AAPP::Doc::Head::header).
# Returns   : The value, or undef when the doc header has no value for it.
sub plan_field
{
    my ( $file, $field ) = @_;
    return _view($file)->{fields}{$field};
}

# Usage     : my $id = plan_id($plan_file)
# Purpose   : The plan's ID from its Plan ID field, else from a 'P<n>-' file name.
# Returns   : 'P-<n>', or undef when neither gives one.
sub plan_id
{
    my ($file) = @_;
    my $id = ( plan_field( $file, 'Plan ID' ) // '' ) =~ tr/`//dr;
    if ( $id ne '' ) {
        return $id;
    }
    my $name = $file =~ s{.*/}{}r;
    if ( $name =~ /^[pP]([0-9]+)-/ ) {
        return "P-$1";
    }
    return;
}

# Usage     : my $slug = effective_status($plan_file)
# Purpose   : For a blocked plan, the status slug recorded under '(was ...)' in Blocked On; otherwise
#             the plan's own status slug.
# Returns   : Status slug string, or ''.
sub effective_status
{
    my ($file) = @_;
    my $slug = AAPP::Config::plan_status_slug($file) // '';
    return $slug unless $slug eq 'blocked';
    my $raw = plan_field( $file, 'Blocked On' );
    return $slug unless defined $raw && $raw ne '';
    my ( undef, $was ) = AAPP::Doc::Head::blocked_on_parse($raw);
    $was //= '';
    return $slug unless $was ne '';
    my $was_slug = AAPP::Config::plan_state_for_status($was);
    return ( defined $was_slug && $was_slug ne '' ) ? $was_slug : $slug;
}

# Usage     : if ( is_in_flight($plan_file) ) { ... }
# Purpose   : Whether a plan is in flight: ⚡ In Development, or 🟥 BLOCKED with (was ⚡ In Development).
# Returns   : 1 or 0.
sub is_in_flight
{
    my ($file) = @_;
    return ( effective_status($file) // '' ) eq 'in-development' ? 1 : 0;
}

# Usage     : if ( is_group_plan($plan_file) ) { ... }
# Purpose   : Tells a group plan by its title ('Group Plan P-<n>: …').
# Returns   : 1 for a group plan, 0 otherwise.
sub is_group_plan
{
    my ($file) = @_;
    return ( _view($file)->{type} // '' ) eq 'group' ? 1 : 0;
}

# Usage     : my $landing = group_landing($group_file)
# Purpose   : Where a group's members start and land: its '* **Landing:**' value, or the first value of
#             AAPP::Doc::Group's @LANDINGS ('feature') when the field is missing.
# Returns   : 'feature' or 'parent'.
sub group_landing
{
    my ($file) = @_;
    require AAPP::Doc::Group;
    my $value = plan_field( $file, 'Landing' ) // '';
    return $value ne '' ? $value : $AAPP::Doc::Group::LANDINGS[0];
}

# Usage     : my $branch = group_branch($group_file)
# Purpose   : The branch a group's members start from and land on: its Feature Branch under 'feature',
#             its parent (the branch its Base records) under 'parent'.
# Returns   : The branch, or undef while the group has none (not started, or Feature Branch none).
sub group_branch
{
    my ($file) = @_;
    if ( group_landing($file) eq 'parent' ) {
        return plan_base_branch($file);
    }
    my $fb = plan_field( $file, 'Feature Branch' ) // '';
    return $fb ne '' && $fb ne 'none' ? $fb : undef;
}

# Usage     : my $kind = plan_kind($plan_file)
# Purpose   : The kind a plan file is, for the commands that resolve by kind: 'mini' from its file name
#             (AAPP::MiniPlan::is_mini), 'group' from its title (its document type), else 'plan'.
# Returns   : 'mini', 'group' or 'plan'.
sub plan_kind
{
    my ($file) = @_;
    require AAPP::MiniPlan;
    if ( AAPP::MiniPlan::is_mini($file) ) {
        return 'mini';
    }
    return is_group_plan($file) ? 'group' : 'plan';
}

# Usage     : my @shas = plan_commits($plan_file)
# Purpose   : The commits the header records: the hash of each Commits entry.
# Returns   : List of hashes; empty for 'none' or no field.
sub plan_commits
{
    my ($file) = @_;
    return grep { $_ ne '' && !/[^0-9a-fA-F]/ } map { $_->{quoted} ? $_->{sha} : '' } AAPP::Doc::Head::commits_parse( plan_field( $file, 'Commits' ) );
}

# Usage     : my ($sha, $branch) = _base_parts($plan_file)
# Purpose   : The Base field's parts: '`<sha>` (<branch>)'.
# Returns   : (sha, branch), each undef when absent.
sub _base_parts
{
    my ($file) = @_;
    my $entry = AAPP::Doc::Head::base_parse( plan_field( $file, 'Base' ) );
    if ( !$entry || !$entry->{quoted} || $entry->{sha} =~ /[^0-9a-fA-F]/ ) {
        return ( undef, undef );
    }
    return ( $entry->{sha}, $entry->{branch} eq '' ? undef : $entry->{branch} );
}

# Usage     : my $sha = plan_base($plan_file)
# Purpose   : The commit the plan was started from, as its Base field records it.
# Returns   : The SHA, or undef for a plan never started.
sub plan_base
{
    my ($file) = @_;
    return ( _base_parts($file) )[0];
}

# Usage     : my $branch = plan_base_branch($plan_file)
# Purpose   : The plan's parent branch, named in its Base field.
# Returns   : The branch, or undef for a plan never started or started detached.
sub plan_base_branch
{
    my ($file) = @_;
    my $branch = ( _base_parts($file) )[1];
    return defined $branch && $branch ne 'detached' ? $branch : undef;
}

# Usage     : my ($path, $branch) = plan_worktree($plan_file)
# Purpose   : The plan's worktree from its Worktree field '<path> (<branch>)'; the path is relative to the
#             primary checkout.
# Returns   : (path, branch), or () when the header names none.
sub plan_worktree
{
    my ($file) = @_;
    my $value = plan_field( $file, 'Worktree' ) // return ();
    my $open  = rindex( $value, ' (' );
    if ( $open < 1 || substr( $value, -1 ) ne ')' ) {
        return ();
    }
    return ( substr( $value, 0, $open ), substr( $value, $open + 2, -1 ) );
}

# Usage     : my $n = plan_emergency_hotfix_count($plan_file)
# Purpose   : How many issues the header's Emergency Hotfixes field names.
# Returns   : The count.
sub plan_emergency_hotfix_count
{
    my ($file) = @_;
    my @ids = AAPP::IssueId::issue_id_refs( plan_field( $file, 'Emergency Hotfixes' ) // '' );
    return scalar(@ids);
}

# Usage     : my @ids = plan_also_closes($plan_file)
# Purpose   : The further issues a plan closes, from '* **Also Closes:**'.
# Returns   : List of ids ('#<n>').
sub plan_also_closes
{
    my ($file) = @_;
    my $value = plan_field( $file, 'Also Closes' );
    if ( !defined $value ) {
        return ();
    }
    return AAPP::IssueId::issue_id_refs($value);
}

# Usage     : my @ids = group_members($group_file)
# Purpose   : The member IDs a group plan lists in '* **Members:**'.
# Returns   : List of 'P-<n>'.
sub group_members
{
    my ($file) = @_;
    my $value = plan_field( $file, 'Members' ) // '';
    my @members;
    foreach my $item ( split( /,/, $value ) ) {
        $item =~ s/^\s+//;
        $item =~ s/\s+$//;
        if ( $item =~ /^P-[0-9]+$/ ) {
            push @members, $item;
        }
    }
    return @members;
}

# ------------------------------------------------------------------------------
# Amendments (P-130): a group plan keeps its ledger under '## 📋 Amendments Ledger'
# ('### Scope Requests', '### Decisions'); every plan keeps its deviations, and a plan
# in no group its own file requests, under '### Amendments' at the end of its §4.
# ------------------------------------------------------------------------------

our $LEDGER_HEADING    = '## 📋 Amendments Ledger';
our $REQUESTS_HEADING  = '### Scope Requests';
our $DECISIONS_HEADING = '### Decisions';
our $REFRESHES_HEADING = '### Refreshes';
our $AMENDS_HEADING    = '### Amendments';

# A request state that holds its file against every other plan.
our $HOLDING_STATE = qr/^(?:approved\b|committed$|landed\b)/;

# Usage     : my $ledger = ledger_file($plan_file)
# Purpose   : Where a plan's file requests are kept: its group plan's ledger (a group plan keeps its
#             own), or, for a plan in no group, the plan itself.
# Returns   : The ledger's plan file, or undef when the plan's group is not in current/.
sub ledger_file
{
    my ($pf) = @_;
    if ( is_group_plan($pf) ) {
        return $pf;
    }
    my $gid = plan_field( $pf, 'Group' ) // '';
    if ( $gid !~ /^P-([0-9]+)$/ ) {
        return $pf;
    }
    my $root = plans_root();
    my ($gf) = defined $root ? sort glob("$root/current/P$1-*.md") : ();
    return $gf;
}

# Usage     : my @lines = _subsection_lines($file, $h2, $h3)
# Purpose   : The lines under a '###' heading, inside the '##' section named (or anywhere when $h2 is
#             undef), up to the next heading of the same or a higher level; fenced blocks are skipped.
# Returns   : List of lines.
sub _subsection_lines
{
    my ( $file, $h2, $h3 ) = @_;
    my $want2 = defined $h2 ? ( AAPP::Doc::heading($h2) )[1] : undef;
    my $want3 = ( AAPP::Doc::heading($h3) )[1];
    my @out;
    foreach my $s ( @{ _view($file)->{sections} } ) {
        next if defined $want2 && ( AAPP::Doc::heading( $s->{heading} ) )[1] ne $want2;
        push @out, _sub_lines( $s->{lines}, $want3 );
    }
    return @out;
}

# Usage     : my @lines = _sub_lines(\@section_lines, 'Scope Requests' [, $with_note])
# Purpose   : The lines under the level-3 heading of that name (glyph removed; with $with_note also the name
#             followed by ' (…)') in a section's lines, up to the next heading; fence items are left out.
# Returns   : List of lines.
sub _sub_lines
{
    my ( $lines, $name, $with_note ) = @_;
    my ( $in, @out );
    foreach my $line ( grep { !ref($_) } @{$lines} ) {
        my ( $level, $text ) = AAPP::Doc::heading($line);
        if ( defined $level ) {
            $in = $level == 3 && ( $text eq $name || ( $with_note && ( index( $text, "$name (" ) == 0 || index( $text, "$name(" ) == 0 ) ) ) ? 1 : 0;
            next;
        }
        push @out, $line if $in;
    }
    return @out;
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

# Usage     : my @requests = amend_requests($ledger_file)
# Purpose   : The file and heading requests a ledger keeps, in order: a group plan's '### Scope
#             Requests', a plan's own R lines under '### Amendments'.
# Returns   : List of hash refs (as parse_request).
sub amend_requests
{
    my ($lf) = @_;
    my @lines = is_group_plan($lf) ? _subsection_lines( $lf, $LEDGER_HEADING, $REQUESTS_HEADING ) : _subsection_lines( $lf, undef, $AMENDS_HEADING );
    return grep {defined} map { parse_request($_) } @lines;
}

# Usage     : my @corrections = amend_corrections($archived_plan_file)
# Purpose   : An archived plan's corrections: its C lines under '### Amendments'
#             (AAPP::Doc::Ledger::correction_parse), each with the line itself.
# Returns   : List of hash refs (n, date, requester, files, reason, state, line).
sub amend_corrections
{
    my ($pf) = @_;
    my @out;
    foreach my $line ( _subsection_lines( $pf, undef, $AMENDS_HEADING ) ) {
        my $c = AAPP::Doc::Ledger::correction_parse($line) // next;
        push @out, { %{$c}, line => $line };
    }
    return @out;
}

# Usage     : my @decisions = amend_decisions($group_file)
# Purpose   : A group ledger's decisions: '- **D<k>** <date> · § <heading> · [R<n> · ]<reason>'.
# Returns   : List of hash refs (k, date, heading, r, reason, line).
sub amend_decisions
{
    my ($gf) = @_;
    my @out;
    foreach my $line ( _subsection_lines( $gf, $LEDGER_HEADING, $DECISIONS_HEADING ) ) {
        my $d = AAPP::Doc::Ledger::decision_parse($line) // next;
        push @out, { %{$d}, line => $line };
    }
    return @out;
}

# Usage     : my @refreshes = amend_refreshes($group_file)
# Purpose   : A group ledger's refresh lines (AAPP::Doc::Ledger::refresh_parse), each with the line itself
#             and whether it is open.
# Returns   : List of hash refs (n, date, file, heading, change, by, commit, state, open, line).
sub amend_refreshes
{
    my ($gf) = @_;
    my @out;
    foreach my $line ( _subsection_lines( $gf, $LEDGER_HEADING, $REFRESHES_HEADING ) ) {
        my $u = AAPP::Doc::Ledger::refresh_parse($line) // next;
        push @out, { %{$u}, open => $u->{state} eq 'open' ? 1 : 0, line => $line };
    }
    return @out;
}

# Usage     : my @deviations = amend_deviations($plan_file)
# Purpose   : A plan's deviations: '- **DEV-<n>** <date> · [`<path>` · ]<why>' under '### Amendments'.
# Returns   : List of hash refs (n, date, path, why, line).
sub amend_deviations
{
    my ($pf) = @_;
    my @out;
    foreach my $line ( _subsection_lines( $pf, undef, $AMENDS_HEADING ) ) {
        my $d = AAPP::Doc::Ledger::deviation_parse($line) // next;
        push @out, { %{$d}, line => $line };
    }
    return @out;
}

# Usage     : my @ledgers = open_ledgers()
# Purpose   : Every ledger that can hold a file now: the group plans and the plans in no group in
#             current/ (registers and mini plans left out).
# Returns   : List of plan files.
sub open_ledgers
{
    my $root = plans_root();
    if ( !defined $root ) {
        return ();
    }
    my @files = grep { File::Basename::basename($_) !~ /^000-/ && !AAPP::MiniPlan::is_mini($_) } sort glob("$root/current/*.md");
    return grep { is_group_plan($_) || ( plan_field( $_, 'Group' ) // '' ) eq '' } @files;
}

# Usage     : my @claims = claims_for_path($path)
# Purpose   : The one reader of claims: who holds a file. A plan in development (mini plans too) holds
#             its Target Files (an owner's record of a landed amendment, '-> R<n> (by …)', is history);
#             a request holds its file for its requester while it is approved, committed or landed, until
#             it is closed. Read from ledger states, never from a ledger's Target Files lines.
# Returns   : List of hash refs (plan, via 'target' | 'request', n, state, ledger).
sub claims_for_path
{
    my ($path) = @_;
    my $root = plans_root();
    if ( !defined $root || !defined $path || $path eq '' ) {
        return ();
    }
    my @claims;
    foreach my $pf ( grep { File::Basename::basename($_) !~ /^000-/ } sort glob("$root/current/*.md") ) {
        if ( is_group_plan($pf) || ( AAPP::Config::plan_status_slug($pf) // '' ) ne 'in-development' ) {
            next;
        }
        my $landed = grep { my $e = AAPP::Doc::Targets::target_parse($_); $e && $e->{done} && $e->{path} eq $path && $e->{why} =~ /^R[0-9]+ \(by / } grep { !ref($_) } map { @{ $_->{lines} } } @{ _view($pf)->{sections} };
        if ( grep { $_ eq $path } plan_target_paths($pf) and !$landed ) {
            my $id = plan_field( $pf, 'Plan ID' ) // File::Basename::basename( $pf, '.md' );
            push @claims, { plan => $id, via => 'target', n => '', state => '', ledger => '' };
        }
    }
    foreach my $lf ( open_ledgers() ) {
        foreach my $r ( grep { $_->{path} eq $path && $_->{state} =~ $HOLDING_STATE } amend_requests($lf) ) {
            push @claims, { plan => $r->{requester}, via => 'request', n => $r->{n}, state => $r->{state}, ledger => $lf };
        }
    }
    return @claims;
}

# Usage     : my @holders = request_holders($request)
# Purpose   : Who holds a request's file now, apart from its requester: plans in development that
#             declare it and other requests not closed. Read when shown, never written into the line.
# Returns   : List of texts ('R<n> (P-<id>)' or 'P-<id>').
sub request_holders
{
    my ($r) = @_;
    if ( ( $r->{path} // '' ) eq '' ) {
        return ();
    }
    return map { $_->{via} eq 'request' ? "R$_->{n} ($_->{plan})" : $_->{plan} } grep { $_->{plan} ne $r->{requester} } claims_for_path( $r->{path} );
}

# Usage     : my @paths = granted_paths($plan_file)
# Purpose   : The files a plan may write by its approved requests not yet committed (one commit each);
#             a 'land-now' request is made in its own mini plan, never in the requester's checkout.
# Returns   : List of paths.
sub granted_paths
{
    my ($pf) = @_;
    my $id = plan_field( $pf, 'Plan ID' ) // '';
    my $lf = ledger_file($pf);
    if ( $id eq '' || !defined $lf ) {
        return ();
    }
    return map { $_->{path} } grep { $_->{requester} eq $id && $_->{path} ne '' && !$_->{land_now} && $_->{state} =~ /^approved\b/ } amend_requests($lf);
}

# Usage     : my ($section, $text) = plan_changelog_decl($plan_file)
# Purpose   : The plan's declared CHANGELOG entry: '* **Changelog:** <Added|Changed|Fixed>: <text>'.
# Returns   : (section, text), or () when the line is missing or malformed.
sub plan_changelog_decl
{
    my ($file) = @_;
    my $value = plan_field( $file, 'Changelog' ) // return ();
    if ( $value =~ /^(Added|Changed|Fixed):\s*(.+)$/ ) {
        return ( $1, $2 );
    }
    return ();
}

# Usage     : my @paths = _section_paths($plan_file, 'targets')
# Purpose   : The backticked paths listed under §4's headings: 'targets' (Target Files and Required
#             Test Files), 'oob' (Out of Bounds) or 'req_files' (Required Test Files). Headings match by
#             name, emoji decorative; fenced blocks and '>' lines are never read; any other heading ends a list.
# Returns   : List of paths, in order.
sub _section_paths
{
    my ( $file, $mode ) = @_;
    return _paths_in( _view($file)->{sections}, $mode );
}

# Usage     : my @paths = text_section_paths($plan_text, 'targets')
# Purpose   : _section_paths for a plan given as text (a staged or committed version, a test's plan); a
#             text of no type is cut with the plan body's section names.
# Returns   : List of paths, in order; none for a text the reader refuses.
sub text_section_paths
{
    my ( $text, $mode ) = @_;
    require AAPP::Doc::Plan;
    my ( $rc, $doc ) = AAPP::Doc::Plan->from_text( $text // '', '' );
    return () if $rc != RETURN_OK;
    return _paths_in( _section_views($doc), $mode );
}

# Usage     : my @paths = _paths_in(\@sections, 'targets')
# Purpose   : The one reader of §4's path lists: in the Blast Radius section, the level-3 blocks the mode
#             names (by name, or by name and a '(…)' after it), each line's path (AAPP::Doc::Targets::target_path);
#             quoted lines ('>') and fenced lines are left out.
# Returns   : List of paths, in order.
sub _paths_in
{
    my ( $sections, $mode ) = @_;
    my @names = @{ $SECTION_HEADINGS{$mode} };
    my @paths;
    foreach my $s ( grep { $_->{key} eq 'Blast Radius' } @{$sections} ) {
        foreach my $name (@names) {
            foreach my $line ( _sub_lines( $s->{lines}, $name, 1 ) ) {
                next if substr( $line =~ s/^\s+//r, 0, 1 ) eq '>';
                my $path = AAPP::Doc::Targets::target_path($line);
                push @paths, $path if defined $path;
            }
        }
    }
    return @paths;
}

# Usage     : my @paths = plan_target_paths($plan_file)
# Purpose   : The paths a plan may write: §4's Target Files and Required Test Files.
# Returns   : List of paths.
sub plan_target_paths
{
    my ($file) = @_;
    return _section_paths( $file, 'targets' );
}

# Usage     : my @paths = plan_oob_paths($plan_file)
# Purpose   : The paths §4's Out of Bounds vetoes.
# Returns   : List of paths.
sub plan_oob_paths
{
    my ($file) = @_;
    return _section_paths( $file, 'oob' );
}

# Usage     : my @pairs = oob_covered($plan_file, @paths)
# Purpose   : The paths the plan's Out of Bounds covers, matched as the write guard matches them
#             (AAPP::Paths::match_pattern_list), each with the first entry covering it.
# Returns   : List of [ $path, $entry ] pairs; empty when none is covered.
sub oob_covered
{
    my ( $file, @paths ) = @_;
    my @oob = plan_oob_paths($file);
    my @pairs;
    foreach my $path (@paths) {
        my ($entry) = grep { AAPP::Paths::match_pattern_list( $path, $_ ) } @oob;
        push @pairs, [ $path, $entry ] if defined $entry;
    }
    return @pairs;
}

# Usage     : my @paths = plan_required_test_files($plan_file)
# Purpose   : The test files §4's Required Test Files declares.
# Returns   : List of paths.
sub plan_required_test_files
{
    my ($file) = @_;
    return _section_paths( $file, 'req_files' );
}

# Usage     : if ( plan_has_required_test_files($plan_file) ) { ... }
# Purpose   : Tells whether §4 carries a Required Test Files heading.
# Returns   : 1 when it does, 0 otherwise.
sub plan_has_required_test_files
{
    my ($file) = @_;
    foreach my $s ( grep { $_->{key} eq 'Blast Radius' } @{ _view($file)->{sections} } ) {
        foreach my $line ( grep { !ref($_) } @{ $s->{lines} } ) {
            my ( $level, $name ) = AAPP::Doc::heading($line);
            if ( defined $level && $level == 3 && ( $name eq $REQUIRED_FILES_HEADING || index( $name, "$REQUIRED_FILES_HEADING (" ) == 0 ) ) {
                return 1;
            }
        }
    }
    return 0;
}

# Usage     : my @files = plan_required_tests($plan_file)
# Purpose   : The test files §3's Required Tests checkboxes name (the part before '::'), each once.
# Returns   : List of paths.
sub plan_required_tests
{
    my ($file) = @_;
    my %seen;
    my @tests;
    foreach my $s ( grep { $_->{key} eq 'Implementation Steps' } @{ _view($file)->{sections} } ) {
        foreach my $line ( _sub_lines( $s->{lines}, $REQUIRED_TESTS_HEADING, 1 ) ) {
            my $item = $line =~ s/^\s+//r;
            next if substr( $item, 0, 3 ) ne '- [' || substr( $item, 4, 1 ) ne ']' || index( ' xX', substr( $item, 3, 1 ) ) < 0;
            $item = substr( $item, 5 );
            my $arrow = index( $item, '->' );
            $item = substr( $item, 0, $arrow ) if $arrow >= 0;
            my $open  = index( $item, '`' );
            my $close = $open >= 0 ? index( $item, '`', $open + 1 ) : -1;
            $item = substr( $item, $open + 1, $close - $open - 1 ) if $close > $open;
            my $colons = index( $item, '::' );
            $item = substr( $item, 0, $colons ) if $colons >= 0;
            $item =~ tr/ \t//d;
            push @tests, $item if $item ne '' && !$seen{$item}++;
        }
    }
    return @tests;
}

# Usage     : my ($rc, $message) = plan_tdd_correspondence($plan_file)
# Purpose   : For a plan that declares Required Test Files: §3's tests and §4's files must name the
#             same files, both ways. A plan without the heading passes.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) naming the first mismatch.
sub plan_tdd_correspondence
{
    my ($file) = @_;
    if ( !plan_has_required_test_files($file) ) {
        return ( RETURN_OK, '' );
    }
    my @files = plan_required_test_files($file);
    my @tests = plan_required_tests($file);
    if ( !@files ) {
        return ( RETURN_FAIL, "The plan carries 'Required Test Files' but declares no test files." );
    }
    if ( !@tests ) {
        return ( RETURN_FAIL, "The plan carries 'Required Test Files' but §3 'Required Tests' names no test." );
    }
    my %file_set = map { $_ => 1 } @files;
    my %test_set = map { $_ => 1 } @tests;
    foreach my $test (@tests) {
        if ( !$file_set{$test} ) {
            return ( RETURN_FAIL, "§3 names test file '$test', which §4 'Required Test Files' does not declare." );
        }
    }
    foreach my $declared (@files) {
        if ( !$test_set{$declared} ) {
            return ( RETURN_FAIL, "§4 declares test file '$declared', which no §3 'Required Tests' line names." );
        }
    }
    return ( RETURN_OK, '' );
}

# Usage     : my @lines = plan_section($plan_file, 'Implementation Review')
# Purpose   : A section found by name (its document type's key), heading included; a heading inside a code
#             fence neither starts nor ends one.
# Returns   : List of lines (none when the plan has no such section).
sub plan_section
{
    my ( $file, $key ) = @_;
    my ($s) = grep { $_->{key} eq $key } @{ _view($file)->{sections} };
    return $s ? ( $s->{heading}, map { ref($_) ? map { AAPP::Doc::bare($_) } @{ $_->{lines} } : $_ } @{ $s->{lines} } ) : ();
}

# Usage     : my ($done, $total, $unit) = plan_progress($plan_file)
# Purpose   : A plan's progress: §3 checkboxes ('tasks'), or for a group its members archived ('members').
# Returns   : (done, total, unit), or () when nothing counts.
sub plan_progress
{
    my ($file) = @_;
    if ( !-f $file ) {
        return ();
    }
    if ( is_group_plan($file) ) {
        my @members = group_members($file);
        if ( !@members ) {
            return ();
        }
        my $dir = $file =~ m{^(.*)/[^/]*$} ? $1 : '.';
        my ( $done_dir, $current_dir ) = ( "$dir/../done", $dir );
        if ( !-d $done_dir ) {
            ( $done_dir, $current_dir ) = -d '.plans/done' ? ( '.plans/done', '.plans/current' ) : ( 'done', 'current' );
        }
        my $done = 0;
        foreach my $member (@members) {
            my $num     = $member =~ s/^P-//r;
            my @in_done = ( glob("\Q$done_dir\E/P$num-*.md"), glob("\Q$done_dir\E/P$num.md") );
            my @in_curr = ( glob("\Q$current_dir\E/P$num-*.md"), glob("\Q$current_dir\E/P$num.md") );
            if ( ( grep { -f } @in_done ) && !( grep { -f } @in_curr ) ) {
                $done++;
            }
        }
        return ( $done, scalar(@members), 'members' );
    }
    my $total = 0;
    my $done  = 0;
    foreach my $s ( grep { $_->{key} eq 'Implementation Steps' } @{ _view($file)->{sections} } ) {
        foreach my $line ( grep { !ref($_) } @{ $s->{lines} } ) {
            my $item = $line =~ s/^\s+//r;
            next if substr( $item, 0, 3 ) ne '- [' || substr( $item, 4, 1 ) ne ']';
            my $tick = substr( $item, 3, 1 );
            next if index( ' xX', $tick ) < 0;
            $total++;
            $done++ if $tick ne ' ';
        }
    }
    if ( $total == 0 ) {
        return ();
    }
    return ( $done, $total, 'tasks' );
}

# Usage     : my @files = current_plans()
# Purpose   : The plan files in .plans/current/ (not the 000- registers), sorted by name.
# Returns   : List of paths.
sub current_plans
{
    my $root = plans_root();
    if ( !defined $root ) {
        return ();
    }
    my @plans = AAPP::Util::plan_sort( grep { -f $_ && $_ !~ m{/000-[^/]*$} } glob("\Q$root\E/current/*.md") );
    return @plans;
}

# ------------------------------------------------------------------------------
# Settings read for plans
# ------------------------------------------------------------------------------

# Usage     : my $mode = commit_mode()
# Purpose   : 'microcommits' when aapp.commitMode says so, else 'atomic'.
# Returns   : The mode.
sub commit_mode
{
    my $mode = AAPP::Config::get('aapp.commitMode') // DEFAULT_COMMIT_MODE;
    return $mode eq 'microcommits' ? 'microcommits' : 'atomic';
}

# Usage     : my $mode = plan_commit_mode($plan_file)
# Purpose   : The commit mode a plan is built under: commit_mode() (one setting for every plan).
# Returns   : The mode.
sub plan_commit_mode
{
    return commit_mode();
}

# Usage     : my $mode = changelog_mode()
# Purpose   : 'commit' when aapp.changelogMode says so, else 'plan'.
# Returns   : The mode.
sub changelog_mode
{
    my $mode = AAPP::Config::get('aapp.changelogMode') // DEFAULT_CHANGELOG_MODE;
    return $mode eq 'commit' ? 'commit' : 'plan';
}

# Usage     : my ($rc, $max) = subject_max_len()
# Purpose   : The most characters a commit subject may have: aapp.subjectMaxLen, default 72, at least 1.
# Returns   : (RETURN_OK, $max), or (RETURN_FAIL, $message) naming the key.
sub subject_max_len
{
    return AAPP::Config::get_int( 'aapp.subjectMaxLen', DEFAULT_SUBJECT_MAX_LEN, MIN_SUBJECT_MAX_LEN );
}

# Usage     : my $ref = branch_ref('develop')
# Purpose   : The ref to branch from for a name: the local branch, else the first remote-tracking one.
# Returns   : The ref, or undef when neither exists.
sub branch_ref
{
    my ($name) = @_;
    if ( !defined $name || $name eq '' ) {
        return;
    }
    require AAPP::Git::Refs;
    my ( undef, $found ) = AAPP::Git::Refs::refs_present( [ "refs/heads/$name", "refs/remotes/*/$name" ] );
    if ( $found->{"refs/heads/$name"} ) {
        return $name;
    }
    my ($remote) = @{ $found->{"refs/remotes/*/$name"} // [] };
    return defined $remote ? $remote =~ s{^refs/remotes/}{}r : undef;
}

# Usage     : my $branch = dev_branch()
# Purpose   : The first aapp.devBranch candidate (default 'develop dev development') that exists.
# Returns   : The branch, or undef when none does.
sub dev_branch
{
    my $candidates = AAPP::Config::get('aapp.devBranch') // DEFAULT_DEV_BRANCHES;
    foreach my $name ( split( ' ', $candidates ) ) {
        if ( defined branch_ref($name) ) {
            return $name;
        }
    }
    return;
}

# Usage     : my $branch = integrate_target($plan_file)
# Purpose   : The branch a plan integrates into: the parent branch its Base names.
# Returns   : The branch, or undef when the Base names none (or 'detached').
sub integrate_target
{
    my ($file) = @_;
    my $target = plan_base_branch($file);
    if ( !defined $target || $target eq '' || $target eq 'detached' ) {
        return;
    }
    return $target;
}

# Usage     : if ( is_shared_doc($path) ) { ... }
# Purpose   : Tells a shared document (any file under docs/, or a kit document such as README.md).
# Returns   : 1 for a shared document, 0 otherwise.
sub is_shared_doc
{
    my ($path) = @_;
    if ( $path =~ m{^docs/} || $path =~ m{/docs/} ) {
        return 1;
    }
    my $base = $path =~ s{.*/}{}r;
    if ( grep { $_ eq $base } @SHARED_DOCS ) {
        return 1;
    }
    return 0;
}

# ------------------------------------------------------------------------------
# Active plan buffers
# ------------------------------------------------------------------------------

# Usage     : my $id = _read_buffer($path)
# Purpose   : The plan a buffer file names, whitespace removed.
# Returns   : The text, or undef when the file is absent or empty.
sub _read_buffer
{
    my ($path) = @_;
    my $fh;
    if ( !defined $path || !-f $path || !open( $fh, '<:encoding(UTF-8)', $path ) ) {
        return;
    }
    my $text = do { local $/; <$fh> } // '';
    close($fh);
    $text =~ s/\s//g;
    if ( $text eq '' ) {
        return;
    }
    return $text;
}

# Usage     : my $file = active_buffer_file()
# Purpose   : The active-plan buffer of this checkout.
# Returns   : The path (it may not exist), or undef outside a repository.
sub active_buffer_file
{
    return AAPP::Paths::buffer_path();
}

# Usage     : my $id = active_plan_id()
# Purpose   : The plan this checkout's buffer names.
# Returns   : The text written in the buffer, or undef when none is set.
sub active_plan_id
{
    return _read_buffer( active_buffer_file() );
}

# Usage     : my @held = held_plans()
# Purpose   : The plans held by the buffers of OTHER worktrees of this repository (the kit's own
#             worktrees and vanished ones skipped). "Other" is judged from this checkout.
# Returns   : List of [plan text, worktree path].
sub held_plans
{
    my $root = AAPP::Paths::resolve()->{root};
    if ( !defined $root ) {
        return ();
    }
    my @held;
    require AAPP::Git::Worktree;
    my ( undef, $list ) = AAPP::Git::Worktree::worktree_list();
    foreach my $wt ( @{$list} ) {
        my $path = $wt->{path};
        if ( $path eq $root || $path =~ m{/\.(?:plans|agents|githooks)$} || !-d $path ) {
            next;
        }
        my $id = _read_buffer( AAPP::Paths::buffer_path($path) );
        if ( defined $id ) {
            push @held, [ $id, $path ];
        }
    }
    return @held;
}

# Usage     : my $worktree = plan_held_by($plan_file, @held)
# Purpose   : The worktree holding a plan, matched by Plan ID or file name as buffers write them.
# Returns   : The worktree path, or undef when no other worktree holds it.
sub plan_held_by
{
    my ( $file, @held ) = @_;
    if ( !@held || !-f $file ) {
        return;
    }
    my $pid = ( plan_field( $file, 'Plan ID' ) // '' ) =~ tr/`//dr;
    $pid = undef if $pid eq '';
    my $base = $file =~ s{.*/}{}r;
    $base =~ s/\.md$//;
    foreach my $entry (@held) {
        my ( $h, $worktree ) = @{$entry};
        if ( defined $pid && ( $h eq $pid || "P-$h" eq $pid ) ) {
            return $worktree;
        }
        my $num = $h =~ s/^P-//r;
        if ( $h eq $base || index( $base, "$h-" ) == 0 || index( $base, "P$num-" ) == 0 ) {
            return $worktree;
        }
    }
    return;
}

# Usage     : my ($rc, $body) = issue_id_body($text)
# Purpose   : AAPP::IssueId::issue_id_body, for AAPP::Ledger::IssueQueue, which calls it here.
# Returns   : What AAPP::IssueId::issue_id_body returns.
sub issue_id_body { return AAPP::IssueId::issue_id_body(@_); }

# ------------------------------------------------------------------------------
# Issue text store (description and notes, outside Git) and per-machine state
# ------------------------------------------------------------------------------

# Usage     : my $path = state_file('aapp_issue_meta')
# Purpose   : A per-machine state file beside the repository's Git data, shared by every worktree.
# Returns   : The path, or undef outside a repository.
sub state_file
{
    my ($name) = @_;
    my $common = AAPP::Paths::resolve()->{common_dir};
    if ( !defined $common ) {
        return;
    }
    return "$common/$name";
}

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
    my $lines = file_lines($file);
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
    foreach my $line ( @{ file_lines($file) // [] } ) {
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

# ------------------------------------------------------------------------------
# Plan ID allocation (the aapp.planId counter, AAPP::Util)
# ------------------------------------------------------------------------------

# Usage     : my ($rc, $id) = _allocate_id($key, $prefix, $plugin, $label, $seeder, $event)
# Purpose   : Claims the next id from a counter and stores the increment. An installed provider
#             plugin takes precedence via the plugin protocol (action=allocate, event=$event).
# Returns   : (RETURN_OK, $id), or (RETURN_ERROR, $message).
sub _allocate_id
{
    my ( $key, $prefix, $plugin, $label, $seeder, $event ) = @_;
    my $root = AAPP::Paths::resolve()->{root};
    if ( !defined $root ) {
        return ( RETURN_ERROR, "$label: not inside a Git repository." );
    }
    if ( defined $plugin && $plugin ne '' && -d "$root/.agents/skills/$plugin" ) {
        require AAPP::HookDispatcher;
        my $pdir  = "$root/.agents/skills/$plugin";
        my $entry = AAPP::HookDispatcher::resolve_plugin_entrypoint( $pdir, $plugin );
        if ( defined $entry && -f $entry ) {
            my $ev = $event // 'plan.allocate';
            my ( $rc, $stdout, $stderr ) = AAPP::HookDispatcher::run_action_plugin( $entry, $root, 'allocate', $ev, '{}' );
            require AAPP::JSON;
            if ( $rc != 0 ) {
                my ( $p_ok, $d ) = AAPP::JSON::decode( $stdout // '' );
                my $err_msg = ( $p_ok && ref($d) eq 'HASH' && defined $d->{error} && $d->{error} ne '' ) ? $d->{error} : 'no error text';
                return ( RETURN_ERROR, "$label: Provider plugin failed ($err_msg); refusing to allocate locally." );
            }
            my ( $j_ok, $res ) = AAPP::JSON::decode( $stdout // '' );
            if ( !$j_ok || ref($res) ne 'HASH' || !defined $res->{id} || $res->{id} eq '' ) {
                my $clean_out = ( $stdout // '' ) =~ s/\r?\n\z//r;
                return ( RETURN_ERROR, "$label: Provider must print {\"id\": ...} (got: '$clean_out')" );
            }
            my ( $norm_rc, $norm_id );
            if ( $prefix eq 'P-' ) {
                ( $norm_rc, $norm_id ) = normalize_plan_id( $res->{id} );
            } else {
                ( $norm_rc, $norm_id ) = ( RETURN_OK, "$prefix$res->{id}" );
            }
            if ( $norm_rc != RETURN_OK ) {
                return ( RETURN_ERROR, $norm_id );
            }
            # Ratchet the local counter past the issued id so the fallback never regresses
            my $issued = $norm_id =~ s/^\Q$prefix\E//r;
            if ( $issued =~ /^[0-9]+$/ ) {
                my ( $set_rc, $set_msg ) = AAPP::Util::counter_past( $key, $issued );
                AAPP::Logger::print_msg( $set_rc, $set_msg, 1 ) if $set_rc != RETURN_OK;
            }
            return ( RETURN_OK, $norm_id );
        }
    }
    my ( $rc, $cur ) = AAPP::Util::counter_claim( $key, $label, $seeder );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_ERROR, $cur );
    }
    return ( RETURN_OK, "$prefix$cur" );
}

# Usage     : my ($rc, $id) = next_plan_id()
# Purpose   : The next plan ID, read only (aapp.planId, 1 when unset).
# Returns   : (RETURN_OK, 'P-<n>'), or (RETURN_ERROR, $message).
sub next_plan_id
{
    my ( $rc, $n ) = AAPP::Util::counter_peek( 'aapp.planId', 'Plan ID', undef );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_ERROR, $n );
    }
    return ( RETURN_OK, "P-$n" );
}

# Usage     : my ($rc, $id) = allocate_plan_id()
# Purpose   : Claims the next plan ID (aapp.planId).
# Returns   : (RETURN_OK, 'P-<n>'), or (RETURN_ERROR, $message).
sub allocate_plan_id
{
    return _allocate_id( 'aapp.planId', 'P-', 'aapp-planid', 'Plan ID', undef, 'plan.allocate' );
}

# Usage     : my ($rc, $id) = normalize_plan_id('P-42')
# Purpose   : A provider's plan id as 'P-<n>'; anything but an integer is refused.
# Returns   : (RETURN_OK, 'P-<n>'), or (RETURN_FAIL, $message).
sub normalize_plan_id
{
    my ($raw) = @_;
    my $n = ( $raw // '' ) =~ s/^P-//r;
    if ( $n !~ /^[0-9]+$/ ) {
        return ( RETURN_FAIL, "Plan ID: the provider must return an integer id (got: '" . ( $raw // '' ) . "')." );
    }
    return ( RETURN_OK, "P-$n" );
}

# ------------------------------------------------------------------------------
# Plan resolver: P-9, 9, a file name or a slug to one plan file
# ------------------------------------------------------------------------------

# Usage     : my @files = _scope_files(@dirs)
# Purpose   : The plan files under the search directories (recursive), registers and mini plans left out.
# Returns   : List of paths.
sub _scope_files
{
    my (@dirs) = @_;
    my @found;
    foreach my $dir ( grep { -d } @dirs ) {
        File::Find::find(
            {
                no_chdir => 1,
                wanted   => sub {
                    my $name = $_ =~ s{.*/}{}r;
                    if ( -f $_ && $name =~ /\.md$/ && $name !~ /^000-/ && !AAPP::MiniPlan::is_mini($name) ) {
                        push @found, $_;
                    }
                },
            },
            $dir
        );
    }
    my @sorted = sort @found;
    return @sorted;
}

# Usage     : my $re = _name_glob($pattern)
# Purpose   : A file-name glob (* ? [..]) as an anchored regex, as find -name reads it.
# Returns   : A compiled regex.
sub _name_glob
{
    my ($glob) = @_;
    my $re = join( '', map { $_ eq '*' ? '.*' : $_ eq '?' ? '.' : $_ =~ /^\[/ ? $_ : quotemeta($_) } $glob =~ /(\[[^\]]*\]|\*|\?|.)/gs );
    return qr/^$re$/s;
}

# Usage     : my ($rc, $path) = resolve_plan_path($query, $verb, $scope, $root)
# Purpose   : Resolves a plan reference: a path, a file name, P-9 / p9 / 9, or a slug, in a scope:
#             current/ (by its files), done, aborted or release (by the ledgers' rows), or all (current/,
#             then each ledger). An empty query picks the only plan for read-only verbs; '#9' is refused
#             as an issue. The plan found is read once; an unreadable one is refused before anything
#             else reads it.
# Returns   : (RETURN_OK, path relative to the checkout), or (RETURN_NOT_FOUND or RETURN_FAIL, $message).
sub resolve_plan_path
{
    my ( $query, $verb, $scope, $root ) = @_;
    $root //= AAPP::Paths::resolve()->{root};
    my ( $rc, $path ) = _find_plan_path( $query, $verb, $scope, $root );
    if ( $rc != RETURN_OK ) {
        return ( $rc, $path );
    }
    my $file = -f "$root/$path" ? "$root/$path" : $path;
    my $error = _view($file)->{error};
    if ( defined $error ) {
        return ( RETURN_FAIL, $error );
    }
    return ( RETURN_OK, $path );
}

# Usage     : my ($rc, $path) = _find_plan_path($query, $verb, $scope, $root)
# Purpose   : The plan file a reference names (see resolve_plan_path), without reading it: the first scope
#             of the order that finds it wins.
# Returns   : (RETURN_OK, path relative to the checkout), or (RETURN_NOT_FOUND or RETURN_FAIL, $message).
sub _find_plan_path
{
    my ( $query, $verb, $scope, $root ) = @_;
    $query //= '';
    $verb  //= 'inspect';
    $scope //= 'current';
    if ( !defined $root ) {
        return ( RETURN_FAIL, 'Plan resolver: not inside a Git repository.' );
    }
    my $plans = "$root/.plans";
    if ( !-d $plans ) {
        return ( RETURN_FAIL, "Plan resolver: .plans/ directory not found in '$root'." );
    }
    if ( !grep { $_ eq $scope } @PLAN_SCOPES ) {
        return ( RETURN_FAIL, "Plan resolver: invalid search scope '$scope' (must be " . join( ', ', @PLAN_SCOPES ) . ').' );
    }
    my @order = $scope eq 'all' ? ( 'current', @LEDGER_SCOPES ) : ($scope);
    my $rel   = sub { my ($p) = @_; return index( $p, "$root/" ) == 0 ? substr( $p, length($root) + 1 ) : $p };

    if ( $query ne '' && -f $query ) {
        return ( RETURN_OK, $rel->($query) );
    }
    if ( $query =~ /^#/ ) {
        my ( $b_rc, $body ) = AAPP::IssueId::issue_id_body($query);
        if ( $b_rc == RETURN_OK && "#$body" eq $query ) {
            my $hint = AAPP::IssueId::issue_id_is_numeric($query) ? ' Did you mean ' . ( 'P-' . substr( $query, 1 ) ) . '?' : '';
            return ( RETURN_FAIL, "Plan resolver: '$query' is an issue reference, not a plan.$hint" );
        }
    }
    if ( $query ne '' ) {
        foreach my $where (@order) {
            my ( $rc, $found ) = $where eq 'current' ? _find_in_current( $query, $plans ) : _find_in_ledgers( $query, $where, $plans );
            if ( $rc == RETURN_OK ) {
                return ( RETURN_OK, $rel->($found) );
            }
            if ( $rc != RETURN_NOT_FOUND ) {
                return ( $rc, $found );
            }
        }
    }

    my @files;
    foreach my $where (@order) {
        my ( $rc, $found ) = _scope_plans( $where, $plans );
        if ( $rc != RETURN_OK ) {
            return ( $rc, $found );
        }
        push @files, @{$found};
    }
    my %seen;
    my @names = grep { !$seen{$_}++ } sort map { File::Basename::basename($_) } @files;
    my $avail = @names ? join( ', ', @names ) : '(none)';
    if ( $query ne '' ) {
        return ( RETURN_NOT_FOUND, "Plan resolver: plan '$query' not found. Plans in $scope/: $avail" );
    }
    if ( $verb eq 'freeze' || $verb eq 'done' ) {
        return ( RETURN_FAIL, "Plan resolver: name the plan for '$verb'. Plans in $scope/: $avail" );
    }
    if ( @files == 1 ) {
        return ( RETURN_OK, $rel->( $files[0] ) );
    }
    if ( !@files ) {
        return ( RETURN_NOT_FOUND, "Plan resolver: no blueprints found in $scope/." );
    }
    return ( RETURN_FAIL, "Plan resolver: several blueprints in $scope/; name one: $avail" );
}

# Usage     : my ($rc, $file) = _find_in_current($query, $plans)
# Purpose   : The plan in current/ a query names: a file name (or a glob of one), P-9 / p9 / 9 by the file
#             name or its Plan ID, else a slug part of one file name.
# Returns   : (RETURN_OK, path), (RETURN_NOT_FOUND), or (RETURN_FAIL, $message) when it is ambiguous.
sub _find_in_current
{
    my ( $query, $plans ) = @_;
    my $dir = "$plans/current";
    if ( -f "$dir/$query" ) {
        return ( RETURN_OK, "$dir/$query" );
    }
    my @files = _scope_files($dir);
    my $glob  = _name_glob($query);
    my ($named) = grep { ( $_ =~ s{.*/}{}r ) =~ $glob } @files;
    if ( defined $named ) {
        return ( RETURN_OK, $named );
    }
    my $num = AAPP::Util::plan_number($query);
    my @matches;
    if ( defined $num ) {
        foreach my $file (@files) {
            my $name = $file =~ s{.*/}{}r;
            if ( $name =~ /^[pP]0*\Q$num\E-/ ) {
                push @matches, $file;
                next;
            }
            my $id = ( plan_field( $file, 'Plan ID' ) // '' ) =~ tr/`//dr;
            if ( substr( $id, 0, 2 ) eq 'P-' && substr( $id, 2 ) ne '' && substr( $id, 2 ) !~ /[^0-9]/ && substr( $id, 2 ) == $num ) {
                push @matches, $file;
            }
        }
    }
    if ( !@matches ) {
        my $lower = lc $query;
        @matches = grep { index( lc( $_ =~ s{.*/}{}r ), $lower ) >= 0 } @files;
    }
    if ( !@matches ) {
        return (RETURN_NOT_FOUND);
    }
    if ( @matches > 1 ) {
        my $root = File::Basename::dirname($plans);
        return ( RETURN_FAIL, "Plan resolver: '$query' is ambiguous: " . join( ', ', map { substr( $_, length($root) + 1 ) } @matches ) );
    }
    return ( RETURN_OK, $matches[0] );
}

# Usage     : my ($rc, $file) = _find_in_ledgers($query, 'done', $plans)
# Purpose   : The plan a ledger scope's rows name: P-9 / p9 / 9 against the Plan ID cell, else a file name
#             or stem against the linked file's stem (exact first, then part of it); the first matching
#             row in the ledgers' order wins (a release's ledgers newest first).
# Returns   : (RETURN_OK, the linked file), (RETURN_NOT_FOUND), or (RETURN_FAIL, $message) for a row whose
#             file is missing or a ledger that cannot be read.
sub _find_in_ledgers
{
    my ( $query, $scope, $plans ) = @_;
    my $num = AAPP::Util::plan_number($query);
    foreach my $ledger ( _scope_ledgers( $scope, $plans ) ) {
        my @hits;
        if ( defined $num ) {
            my ( $rc, $rows ) = _ledger_call( $scope, $ledger, 'find_by_id', "P-$num" );
            if ( $rc != RETURN_OK ) {
                return ( $rc, $rows );
            }
            @hits = grep {defined} @{$rows};
        }
        if ( !@hits ) {
            my ( $rc, $rows ) = _ledger_call( $scope, $ledger, 'find_by_slug', File::Basename::basename($query) );
            if ( $rc != RETURN_OK ) {
                return ( $rc, $rows );
            }
            @hits = @{$rows};
        }
        if ( !@hits ) {
            next;
        }
        my $file = _linked_file( $ledger, $hits[0] );
        if ( !-f $file ) {
            my $at = substr( $ledger, length( File::Basename::dirname($plans) ) + 1 );
            return ( RETURN_FAIL, "Plan resolver: the row of $hits[0]{plan_id} in $at links $hits[0]{link}, which is missing." );
        }
        return ( RETURN_OK, $file );
    }
    return (RETURN_NOT_FOUND);
}

# Usage     : my ($rc, $files) = _scope_plans('done', $plans)
# Purpose   : The plan files a scope holds: current/'s files; a ledger scope's rows' linked files.
# Returns   : (RETURN_OK, [paths]), or (RETURN_FAIL, $message) for a ledger that cannot be read.
sub _scope_plans
{
    my ( $scope, $plans ) = @_;
    if ( $scope eq 'current' ) {
        return ( RETURN_OK, [ _scope_files("$plans/current") ] );
    }
    my @files;
    foreach my $ledger ( _scope_ledgers( $scope, $plans ) ) {
        my ( $rc, $rows ) = _ledger_call( $scope, $ledger, 'plans' );
        if ( $rc != RETURN_OK ) {
            return ( $rc, $rows );
        }
        push @files, map { _linked_file( $ledger, $_ ) } @{$rows};
    }
    return ( RETURN_OK, \@files );
}

# Usage     : my @ledgers = _scope_ledgers('release', $plans)
# Purpose   : The ledgers of a ledger scope that exist: done the archive ledger, aborted the aborted
#             ledger, release each release's ledger, newest first.
# Returns   : List of paths.
sub _scope_ledgers
{
    my ( $scope, $plans ) = @_;
    my @ledgers =
          $scope eq 'done'    ? AAPP::Paths::archive_ledger($plans)
        : $scope eq 'aborted' ? AAPP::Paths::aborted_ledger($plans)
        :                       AAPP::Paths::release_ledgers($plans);
    return grep { defined && -f } @ledgers;
}

# Usage     : my ($rc, $rows) = _ledger_call('aborted', $ledger, 'find_by_slug', 'ledger-base')
# Purpose   : A lookup of a ledger's type module (AAPP::Ledger::Aborted for the aborted ledger, else
#             AAPP::Ledger::Archive) on the ledger; a ledger the module refuses is refused, naming it.
# Returns   : (RETURN_OK, [what the lookup returns]), or (RETURN_FAIL, $message).
sub _ledger_call
{
    my ( $scope, $ledger, $name, @args ) = @_;
    require AAPP::Ledger::Archive;
    require AAPP::Ledger::Aborted;
    my $lookup = ( $scope eq 'aborted' ? 'AAPP::Ledger::Aborted' : 'AAPP::Ledger::Archive' )->can($name);
    my @rows = eval { $lookup->( $ledger, @args ) };
    if ( my $why = $@ ) {
        chomp($why);
        return ( RETURN_FAIL, "Plan resolver: cannot read $ledger: $why" );
    }
    return ( RETURN_OK, \@rows );
}

# Usage     : my $file = _linked_file($ledger, $row)
# Purpose   : The plan file a ledger row links, beside its ledger.
# Returns   : The path.
sub _linked_file
{
    my ( $ledger, $row ) = @_;
    return File::Basename::dirname($ledger) . "/$row->{link}";
}

1;
