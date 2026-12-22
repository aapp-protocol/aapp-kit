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
use AAPP::Logger ();
use AAPP::MiniPlan ();
use AAPP::Paths ();
use AAPP::Text ();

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

# The work queue's sections (issues_road_map.md), matched by name, emoji decorative.
our $ROADMAP_BLOCKERS = 'Plan Blockers';
our $ROADMAP_QUEUED   = 'Queued';
our @QUEUE_LEVELS     = qw(Urgent Normal Low);

my $LEVEL_RE  = join( '|', map { quotemeta } @QUEUE_LEVELS );

my $ID_BODY      = qr/(?:[0-9]+|[A-Z][A-Z0-9]*-[0-9]+)/;
my $REF_LOOSE    = qr/(?:(?:#|ISSUE-)?[0-9]+|#$ID_BODY)/;
my $ROW_RE       = qr/^\s*\|\s*`?#$ID_BODY/;
my $ROADMAP_OPEN = qr/^\s*(?:[0-9]+\.|-\s*\[[ ]?\]|\*)\s*`?$REF_LOOSE/;
my $CHECKBOX     = qr/^\s*-\s*\[[ ]?\]\s*/;

my %LEDGER_REL = (
    issues  => 'ISSUES.md',
    archive => 'done/000-issues-archive.md',
    roadmap => 'issues_road_map.md',
);
my %LEDGER_ENV = (
    issues  => 'AAPP_LEDGER_ISSUES',
    archive => 'AAPP_LEDGER_ARCHIVE',
    roadmap => 'AAPP_LEDGER_ROADMAP',
);
my %COLUMN = (
    link   => 'Target Plan',
    status => 'Status',
    branch => 'Branch',
    commit => 'Target Commit',
);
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
    my @ids = issue_id_refs( plan_field( $file, 'Emergency Hotfixes' ) // '' );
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
    return issue_id_refs($value);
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

# ------------------------------------------------------------------------------
# Issue IDs: the one definition of what an id is
# ------------------------------------------------------------------------------

# Usage     : my $body = _id_body($text)
# Purpose   : An id's body, normalised (46, #46, `#046`, ISSUE-46 give 46; proj-101 gives PROJ-101).
# Returns   : The body, or undef for anything else.
sub _id_body
{
    my ($raw) = @_;
    my $n = ( $raw // '' ) =~ s/`//gr;
    $n =~ s/^#//;
    my $num = $n =~ s/^(?:ISSUE|issue)-//r;
    if ( $num =~ /^[0-9]+$/ ) {
        return 0 + $num;
    }
    $n = uc $n;
    if ( $n =~ /^[A-Z][A-Z0-9]*-[0-9]+$/ ) {
        return $n;
    }
    return;
}

# Usage     : my ($rc, $body) = issue_id_body($text)
# Purpose   : An id's body, as _id_body gives it; anything else is refused naming the forms.
# Returns   : (RETURN_OK, $body), or (RETURN_FAIL, $message).
sub issue_id_body
{
    my ($raw) = @_;
    my $body = _id_body($raw);
    if ( !defined $body ) {
        return ( RETURN_FAIL, "Not an issue ID: '" . ( $raw // '' ) . "' (use a number or a tracker's key, e.g. 46 or PROJ-101)." );
    }
    return ( RETURN_OK, $body );
}

# Usage     : my ($rc, $id) = issue_id_normalize($text)
# Purpose   : An id as it is written: '#<body>'.
# Returns   : (RETURN_OK, $id), or (RETURN_FAIL, $message).
sub issue_id_normalize
{
    my ($raw) = @_;
    my ( $rc, $body ) = issue_id_body($raw);
    if ( $rc != RETURN_OK ) {
        return ( $rc, $body );
    }
    return ( RETURN_OK, "#$body" );
}

# Usage     : if ( issue_id_valid($text) ) { ... }
# Purpose   : Tells one well-formed id, with or without '#'; prints nothing.
# Returns   : 1 when valid, 0 otherwise.
sub issue_id_valid
{
    my ($raw) = @_;
    return defined _id_body($raw) ? 1 : 0;
}

# Usage     : if ( issue_id_is_numeric($id) ) { ... }
# Purpose   : Tells an id the kit's counter could have issued (digits only).
# Returns   : 1 when numeric, 0 otherwise.
sub issue_id_is_numeric
{
    my ($id) = @_;
    my $body = ( $id // '' ) =~ s/^#//r;
    return $body =~ /^[0-9]+$/ ? 1 : 0;
}

# Usage     : my @ids = issue_id_refs($text)
# Purpose   : The ids written in a text, in order. An id starts at a '#' not preceded by '#', a letter
#             or a digit, and must not run on into a letter or digit (headings and hex tokens are not ids).
# Returns   : List of ids ('#<body>').
sub issue_id_refs
{
    my ($text) = @_;
    my @ids;
    foreach my $line ( split( /\n/, $text // '' ) ) {
        while ( $line =~ /#$ID_BODY/g ) {
            my $end   = pos($line);
            my $start = $-[0];
            my $id    = substr( $line, $start, $end - $start );
            my $prev  = $start > 0 ? substr( $line, $start - 1, 1 ) : '';
            my $next  = substr( $line, $end, 1 );
            if ( $prev !~ /[#A-Za-z0-9]/ && $next !~ /[A-Za-z0-9]/ ) {
                push @ids, $id;
            }
        }
    }
    return @ids;
}

# Usage     : my $body = issue_id_at_start($text)
# Purpose   : The body of the id a text begins with (after blanks), as a Target Issue value does.
# Returns   : The body, or undef when the text begins otherwise.
sub issue_id_at_start
{
    my ($text) = @_;
    my $t = ( $text // '' ) =~ s/^\s+//r;
    if ( $t !~ /^#/ ) {
        return;
    }
    my ($first) = issue_id_refs($t);
    if ( !defined $first || index( $t, $first ) != 0 ) {
        return;
    }
    return substr( $first, 1 );
}

# Usage     : my @bodies = issue_id_sort(@bodies)
# Purpose   : Id bodies sorted and unique: numbers by value, then keys by name and number.
# Returns   : The sorted list.
sub issue_id_sort
{
    my (@bodies) = @_;
    my %seen;
    my @unique = grep { !$seen{$_}++ } @bodies;
    my @sorted = sort { _id_sort_key($a) cmp _id_sort_key($b) } @unique;
    return @sorted;
}

# Usage     : my $key = _id_sort_key($body)
# Purpose   : A text that sorts numbers by value before keys by name and number.
# Returns   : The sort key.
sub _id_sort_key
{
    my ($body) = @_;
    if ( $body =~ /^[0-9]+$/ ) {
        return sprintf( "0\t%020d", $body );
    }
    my ( $key, $num ) = $body =~ /^(.*)-([0-9]+)$/;
    return sprintf( "1\t%s\t%020d", $key, $num );
}

# Usage     : my $name = issue_fix_name('#46')
# Purpose   : The file name of an issue's mini plan (AAPP::MiniPlan names it).
# Returns   : 'fix-<body>.md'.
sub issue_fix_name
{
    my ($id) = @_;
    return AAPP::MiniPlan::mini( 'issue', $id =~ s/^#//r )->{name} . '.md';
}

# Usage     : my ($rc, $id) = issue_fix_id('current/fix-46.md')
# Purpose   : The id an issue's mini plan file name stands for.
# Returns   : (RETURN_OK, '#<body>'), or (RETURN_FAIL, $message).
sub issue_fix_id
{
    my ($name) = @_;
    my $m = AAPP::MiniPlan::of_name($name);
    my $body = defined $m && $m->{type} eq 'issue' ? $m->{key} : $name =~ s{.*/}{}r =~ s/\.md$//r;
    return issue_id_normalize($body);
}

# ------------------------------------------------------------------------------
# Issue ledgers: ISSUES.md, done/000-issues-archive.md, issues_road_map.md
# ------------------------------------------------------------------------------

# Usage     : my $rel = ledger_rel('archive')
# Purpose   : A ledger's path inside the plans worktree.
# Returns   : The relative path, or undef for an unknown ledger.
sub ledger_rel
{
    my ($which) = @_;
    return $LEDGER_REL{$which};
}

# Usage     : my $path = ledger_path('issues', $root)
# Purpose   : A ledger's path: a caller's AAPP_LEDGER_* override, else <root> alone when given, else the
#             plans worktree, then <checkout>/.plans/, then <checkout>/. When the file is nowhere, where it would be.
# Returns   : The path, or undef with no place to look.
sub ledger_path
{
    my ( $which, $root ) = @_;
    my $rel = $LEDGER_REL{$which};
    if ( !defined $rel ) {
        return;
    }
    my $given = $ENV{ $LEDGER_ENV{$which} };
    if ( defined $given && $given ne '' ) {
        return $given;
    }
    if ( defined $root && $root ne '' ) {
        if ( -f "$root/.plans/$rel" ) {
            return "$root/.plans/$rel";
        }
        if ( -f "$root/$rel" ) {
            return "$root/$rel";
        }
        return "$root/.plans/$rel";
    }
    my $plans = plans_root();
    if ( defined $plans && -f "$plans/$rel" ) {
        return "$plans/$rel";
    }
    my $checkout = AAPP::Paths::resolve()->{root};
    if ( defined $checkout && -f "$checkout/.plans/$rel" ) {
        return "$checkout/.plans/$rel";
    }
    if ( defined $checkout && -f "$checkout/$rel" ) {
        return "$checkout/$rel";
    }
    if ( defined $plans ) {
        return "$plans/$rel";
    }
    if ( defined $checkout ) {
        return "$checkout/.plans/$rel";
    }
    return;
}

# Usage     : my @files = ledger_archive_files($root)
# Purpose   : Every archive ledger: the live one, its overflow files, and the release bundles' archives.
# Returns   : List of paths that exist.
sub ledger_archive_files
{
    my ($root) = @_;
    my $file = ledger_path( 'archive', $root );
    if ( !defined $file ) {
        return ();
    }
    my @files;
    if ( -f $file ) {
        push @files, $file;
    }
    my $dir = $file =~ s{/[^/]*$}{}r;
    push @files, grep { -f } sort glob("\Q$dir\E/000-issues-archive-*.md");
    my $plans = $dir =~ s{/[^/]*$}{}r;
    push @files, grep { -f } sort glob("\Q$plans\E/release/*/000-issues-archive.md");
    return @files;
}

# Usage     : my @lines = ledger_table('archive', $root)
# Purpose   : A ledger as written; for the archive also the rows of its overflow and release files.
# Returns   : List of lines.
sub ledger_table
{
    my ( $which, $root ) = @_;
    my $file = ledger_path( $which, $root );
    my @lines;
    if ( defined $file && -f $file ) {
        push @lines, @{ file_lines($file) // [] };
    }
    if ( $which eq 'archive' && defined $file ) {
        my @all = ledger_archive_files($root);
        foreach my $extra ( grep { $_ ne $file } @all ) {
            push @lines, grep { $_ =~ $ROW_RE } @{ file_lines($extra) // [] };
        }
    }
    return @lines;
}

# Usage     : my @cells = split_row($line)
# Purpose   : The parts of a table row between '|', numbered as awk numbers them: [1] is the text
#             before the first '|', [2] the first cell, the last one the text after the last '|'.
#             Escaped pipes stay inside their cell; every part is trimmed.
# Returns   : List of parts, [0] unused.
sub split_row
{
    my ($line) = @_;
    my $masked = $line =~ s/\\\|/\x01/gr;
    my @parts  = split( /\|/, $masked, -1 );
    foreach my $part (@parts) {
        $part =~ s/^[ \t]+|[ \t]+$//g;
        $part =~ s/\x01/\\|/g;
    }
    return ( '', @parts );
}

# Usage     : my $col = ledger_column($file, 'Branch')
# Purpose   : The position of the column whose header starts with a name, in the table whose header begins with '#'.
# Returns   : The cell index (as split_row numbers it), or undef when the table has no such column.
sub ledger_column
{
    my ( $file, $name ) = @_;
    foreach my $line ( @{ file_lines($file) // [] } ) {
        if ( $line !~ /^\s*\|\s*#\s*\|/ ) {
            next;
        }
        my @cells = split_row($line);
        for my $i ( 2 .. $#cells - 1 ) {
            if ( index( $cells[$i], $name ) == 0 ) {
                return $i;
            }
        }
        return;
    }
    return;
}

# Usage     : my $re = _row_regex('46')
# Purpose   : The pattern of the ledger row whose first cell is #<n>.
# Returns   : A compiled regex.
sub _row_regex
{
    my ($n) = @_;
    return qr/^\s*\|\s*`?#\Q$n\E`?\s*\|/;
}

# Usage     : my $line = _first_match($file, $re)
# Purpose   : The first line of a file that matches a pattern.
# Returns   : The line, or undef.
sub _first_match
{
    my ( $file, $re ) = @_;
    if ( !defined $file ) {
        return;
    }
    foreach my $line ( @{ file_lines($file) // [] } ) {
        if ( $line =~ $re ) {
            return $line;
        }
    }
    return;
}

# Usage     : my $row = ledger_row('46')
# Purpose   : The active row of #<n> as written; else one staged offline; else the row of the id a
#             former offline id now has.
# Returns   : The line, or undef when there is none.
sub ledger_row
{
    my ($n) = @_;
    my $re  = _row_regex($n);
    my $row = _first_match( ledger_path('issues'), $re );
    if ( defined $row ) {
        return $row;
    }
    if ( $ENV{AAPP_LEDGER_OFFLINE} ) {
        return;
    }
    $row = _first_match( offline_ledger_path('issues'), $re );
    if ( defined $row ) {
        return $row;
    }
    my $real = ledger_alias($n);
    if ( !defined $real || $real eq $n ) {
        return;
    }
    return ledger_row($real);
}

# Usage     : my @lines = ledger_row_lines($status)
# Purpose   : Every active row as written, in file order; with $status, the rows whose Status cell contains it.
# Returns   : List of lines.
sub ledger_row_lines
{
    my ($status) = @_;
    my $file = ledger_path('issues');
    if ( !defined $file || !-f $file ) {
        return ();
    }
    my @rows = grep { $_ =~ $ROW_RE } @{ file_lines($file) // [] };
    if ( !defined $status || $status eq '' ) {
        return @rows;
    }
    my $col = ledger_column( $file, 'Status' ) // 9;
    return grep { my @c = split_row($_); index( $c[$col] // '', $status ) >= 0 } @rows;
}

# Usage     : my @rows = ledger_rows($status, $file)
# Purpose   : The active rows as cells: [id, sev, type, date, location, symptom, link, status, 'local'];
#             with $status, the rows whose Status cell contains it. $file defaults to the issues ledger.
# Returns   : List of array refs.
sub ledger_rows
{
    my ( $status, $file, $source ) = @_;
    $file   //= ledger_path('issues');
    $source //= 'local';
    if ( !defined $file || !-f $file ) {
        return ();
    }
    my @rows;
    foreach my $line ( @{ file_lines($file) // [] } ) {
        if ( $line !~ $ROW_RE ) {
            next;
        }
        my @c = split_row($line);
        if ( $#c < 10 ) {
            next;
        }
        if ( defined $status && $status ne '' && index( $c[9], $status ) < 0 ) {
            next;
        }
        my $id = $c[2] =~ s/`//gr;
        push @rows, [ $id, @c[ 3 .. 9 ], $source ];
    }
    return @rows;
}

# Usage     : my $slug = row_status($line, $file)
# Purpose   : The issue status slug of an active ledger row from its Status cell, by name.
# Returns   : Status slug, or undef when the Status cell names no active issue status; dies if Status column is missing.
sub row_status
{
    my ( $line, $file, $col ) = @_;
    if ( !defined $col ) {
        $col = ledger_column( $file, 'Status' );
        die "AAPP: $file has no 'Status' column\n" if !defined $col;
    }
    my @cells = split_row($line);
    return AAPP::Config::issue_state_for_cell( $cells[$col] );
}

# Usage     : my @lines = ledger_resolved_rows([$file])
# Purpose   : Rows left in the active ledger whose Status cell names no active status (they belong in the archive).
# Returns   : List of lines; dies if the ledger has no 'Status' column.
sub ledger_resolved_rows
{
    my ($file) = @_;
    $file //= ledger_path('issues');
    if ( !defined $file || !-f $file ) {
        return ();
    }
    my $lines = file_lines($file) // [];
    my @rows  = grep { $_ =~ $ROW_RE } @{$lines};
    return () if !@rows && !grep { /^\s*\|\s*#\s*\|/ } @{$lines};
    my $col = ledger_column( $file, 'Status' );
    die "AAPP: $file has no 'Status' column\n" if !defined $col;
    return grep { !defined row_status( $_, $file, $col ) } @rows;
}

# Usage     : my @ids = ledger_ids('archive')
# Purpose   : The issue ids of one ledger (active, archive with its overflow and release files, or roadmap),
#             bare and in file order: '#12', '`#012`' and 'ISSUE-12' all give 12.
# Returns   : List of id bodies.
sub ledger_ids
{
    my ( $which, $file ) = @_;
    my %ledger = ( active => 'issues', archive => 'archive', roadmap => 'roadmap' );
    if ( !exists $ledger{$which} ) {
        return ();
    }
    my @scan;
    if ( defined $file ) {
        @scan = ($file);
    } elsif ( $which eq 'archive' ) {
        @scan = ledger_archive_files();
    } else {
        my $path = ledger_path( $ledger{$which} );
        @scan = defined $path && -f $path ? ($path) : ();
    }
    my @texts;
    foreach my $path (@scan) {
        foreach my $line ( @{ file_lines($path) // [] } ) {
            if ( $which eq 'roadmap' ) {
                if ( $line =~ s/^\s*(?:[0-9]+\.|-\s*\[[ xX]?\]|\*)\s*// ) {
                    push @texts, $line;
                }
            } elsif ( $line =~ /^\s*\|/ ) {
                my @parts = split( /\|/, $line, -1 );
                push @texts, $parts[1] // '';
            }
        }
    }
    my @ids;
    foreach my $text (@texts) {
        $text =~ s/^[ \t]+//;
        if ( $text !~ /^(`?$REF_LOOSE)/ ) {
            next;
        }
        my $id       = $1 =~ s/`//gr;
        my $had_hash = $id =~ s/^#// ? 1 : 0;
        my $num      = $id =~ s/^ISSUE-//r;
        if ( $num =~ /^[0-9]+$/ ) {
            push @ids, 0 + $num;
        } elsif ($had_hash) {
            push @ids, $id;
        }
    }
    return @ids;
}

# Usage     : my $where = ledger_locate('46')
# Purpose   : Where an issue's row is: the active ledger, the archive (with overflow and release
#             files), staged offline, or under the id a former offline id now has.
# Returns   : 'active', 'archive', or undef.
sub ledger_locate
{
    my ($n) = @_;
    my $re = _row_regex($n);
    if ( defined _first_match( ledger_path('issues'), $re ) ) {
        return 'active';
    }
    foreach my $file ( ledger_archive_files() ) {
        if ( defined _first_match( $file, $re ) ) {
            return 'archive';
        }
    }
    if ( $ENV{AAPP_LEDGER_OFFLINE} ) {
        return;
    }
    my $offline = ledger_in_offline($n);
    if ( defined $offline ) {
        return $offline;
    }
    my $real = ledger_alias($n);
    if ( defined $real && $real ne $n ) {
        return ledger_locate($real);
    }
    return;
}

# Usage     : my $value = ledger_cell('46', 'branch', 'issues')
# Purpose   : One cell of #<n>'s row (link, status, branch or commit), in the issues or archive ledger.
# Returns   : The cell as written, or undef when there is no such row or column.
sub ledger_cell
{
    my ( $n, $column, $which ) = @_;
    my $name = $COLUMN{$column};
    if ( !defined $name ) {
        return;
    }
    my $file = ledger_path( $which // 'issues' );
    if ( !defined $file || !-f $file ) {
        return;
    }
    my $col = ledger_column( $file, $name );
    if ( !defined $col ) {
        return;
    }
    my $row = _first_match( $file, qr/^\s*\|\s*`?#\Q$n\E`?\s*\|/ );
    if ( !defined $row ) {
        return;
    }
    my @c = split_row($row);
    return $c[$col];
}

# Usage     : my $branch = ledger_branch('46')
# Purpose   : The branch #<n>'s row names, active or archived.
# Returns   : The branch, or undef when none is named (the development branch is meant).
sub ledger_branch
{
    my ($n) = @_;
    my $branch = ledger_cell( $n, 'branch', 'issues' );
    if ( !defined $branch || $branch eq '' ) {
        $branch = ledger_cell( $n, 'branch', 'archive' );
    }
    if ( !defined $branch || $branch eq '' ) {
        return;
    }
    return $branch =~ s/`//gr;
}

# Usage     : my @map = ledger_branch_map()
# Purpose   : The active rows that name a branch.
# Returns   : List of [id, branch].
sub ledger_branch_map
{
    my $file = ledger_path('issues');
    if ( !defined $file || !-f $file ) {
        return ();
    }
    my $col = ledger_column( $file, 'Branch' );
    if ( !defined $col ) {
        return ();
    }
    my @map;
    foreach my $line ( @{ file_lines($file) // [] } ) {
        if ( $line !~ $ROW_RE ) {
            next;
        }
        my @c      = split_row($line);
        my $id     = $c[2] =~ s/[ \t`]//gr;
        my $branch = ( $c[$col] // '' ) =~ s/[ \t`]//gr;
        if ( $branch ne '' ) {
            push @map, [ $id, $branch ];
        }
    }
    return @map;
}

# Usage     : if ( ledger_record_external() ) { ... }
# Purpose   : Tells whether a tracker keeps the record: the ledgers are in place but ignored by Git.
# Returns   : 1 when ignored, 0 otherwise.
sub ledger_record_external
{
    my $file = ledger_path('issues');
    if ( !defined $file ) {
        return 0;
    }
    my $dir = $file =~ s{/ISSUES\.md$}{}r;
    require AAPP::Git::Index;
    my ( undef, $ignored ) = AAPP::Git::Index::is_ignored( 'ISSUES.md', { dir => $dir } );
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
        my $file = ledger_path($name);
        my $rel  = $LEDGER_REL{$name};
        if ( !defined $file || !-f $file ) {
            next;
        }
        my $dir = substr( $file, 0, length($file) - length($rel) - 1 );
        require AAPP::Git::Index;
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
# The work queue: issues_road_map.md
# ------------------------------------------------------------------------------

# Usage     : my $done = queue_line_done($line)
# Purpose   : True when a work-queue line carries a ticked checkbox ('- [x]' or '- [X]').
# Returns   : 1 or 0.
sub queue_line_done
{
    my ($line) = @_;
    return 0 if !defined $line;
    my $i   = 0;
    my $len = length($line);
    while ( $i < $len && ( substr( $line, $i, 1 ) eq ' ' || substr( $line, $i, 1 ) eq "\t" ) ) {
        $i++;
    }
    return 0 if $i + 5 > $len;
    my $prefix = substr( $line, $i, 5 );
    return 0 if $prefix ne '- [x]' && $prefix ne '- [X]';
    return 1 if $i + 5 == $len;
    my $next = substr( $line, $i + 5, 1 );
    return ( $next eq ' ' || $next eq "\t" ) ? 1 : 0;
}

# Usage     : my @lines = roadmap_entries($cap)
# Purpose   : The road map's open lines in file order (placeholder and ticked lines left out), at most $cap.
# Returns   : List of lines.
sub roadmap_entries
{
    my ($cap) = @_;
    my $file = ledger_path('roadmap');
    if ( !defined $file || !-f $file ) {
        return ();
    }
    my @open = grep { $_ =~ $ROADMAP_OPEN && index( $_, '[Feature or Problem Title]' ) < 0 && !queue_line_done($_) }
        @{ file_lines($file) // [] };
    if ( defined $cap && $cap ne '' && @open > $cap ) {
        @open = @open[ 0 .. $cap - 1 ];
    }
    return @open;
}

# Usage     : my $name = _roadmap_heading($line)
# Purpose   : The name of a road-map heading of the given level, emoji decorative.
# Returns   : The name, or undef when the line is not such a heading.
sub _roadmap_heading
{
    my ( $line, $want ) = @_;
    my ( $level, $name ) = AAPP::Text::heading_name($line);
    if ( !defined $level || $level != $want ) {
        return;
    }
    return $name;
}

# Usage     : my @entries = roadmap_queue_entries()
# Purpose   : Every queued line under 'Queued', with its level ('Urgent', 'Normal', 'Low'; normal by default).
# Returns   : List of [level, line].
sub roadmap_queue_entries
{
    my $file = ledger_path('roadmap');
    if ( !defined $file || !-f $file ) {
        return ();
    }
    my $queued = 0;
    my $level  = 'normal';
    my @entries;
    foreach my $line ( @{ file_lines($file) // [] } ) {
        my $h2 = _roadmap_heading( $line, 2 );
        if ( defined $h2 ) {
            $queued = $h2 =~ /^\Q$ROADMAP_QUEUED\E\b/ ? 1 : 0;
            $level  = 'normal';
            next;
        }
        if ( !$queued ) {
            next;
        }
        my $h3 = _roadmap_heading( $line, 3 );
        if ( defined $h3 ) {
            if ( $h3 =~ /^($LEVEL_RE)\b/ ) {
                $level = lc $1;
            }
            next;
        }
        if ( $line =~ /^\s*-\s*\[[ ]?\]/ ) {
            push @entries, [ $level, $line ];
        }
    }
    return @entries;
}

# Usage     : my $entry = _queue_entry_of('46')
# Purpose   : The queue entry whose first word after the checkbox is #<n>.
# Returns   : [level, line], or undef when #<n> is not queued.
sub _queue_entry_of
{
    my ($n) = @_;
    foreach my $entry ( roadmap_queue_entries() ) {
        my $text = $entry->[1] =~ s/$CHECKBOX//r;
        my ($word) = split( ' ', $text );
        if ( defined $word && $word eq "#$n" ) {
            return $entry;
        }
    }
    return;
}

# Usage     : my $level = roadmap_queue_level('46')
# Purpose   : The level #<n> is queued at.
# Returns   : 'urgent', 'normal' or 'low', or undef when it is not queued.
sub roadmap_queue_level
{
    my ($n) = @_;
    my $entry = _queue_entry_of($n);
    if ( !defined $entry ) {
        return;
    }
    return $entry->[0];
}

# Usage     : my $date = roadmap_queue_date('46')
# Purpose   : The date #<n> was queued, from its '(queued <date>)' mark.
# Returns   : The date, or undef when it is not queued or carries no date.
sub roadmap_queue_date
{
    my ($n) = @_;
    my $entry = _queue_entry_of($n);
    if ( !defined $entry || $entry->[1] !~ /\(queued ([0-9-]+)\)/ ) {
        return;
    }
    return $1;
}

# Usage     : my @ids = _roadmap_section_ids('Plan Blockers')
# Purpose   : The open issue ids of the road-map section with that name, in order.
# Returns   : List of id bodies.
sub _roadmap_section_ids
{
    my ($want) = @_;
    my $file = ledger_path('roadmap');
    if ( !defined $file || !-f $file ) {
        return ();
    }
    my $on = 0;
    my @ids;
    foreach my $line ( @{ file_lines($file) // [] } ) {
        my $h2 = _roadmap_heading( $line, 2 );
        if ( defined $h2 ) {
            $on = index( $h2, $want ) == 0 ? 1 : 0;
            next;
        }
        if ( $on && $line =~ /${CHECKBOX}#($ID_BODY)/ ) {
            push @ids, $1;
        }
    }
    return @ids;
}

# Usage     : my @ids = roadmap_blockers()
# Purpose   : The issues queued under 'Plan Blockers', in order.
# Returns   : List of id bodies.
sub roadmap_blockers
{
    return _roadmap_section_ids($ROADMAP_BLOCKERS);
}

# Usage     : my @ids = roadmap_queued()
# Purpose   : The issues under 'Queued', in order.
# Returns   : List of id bodies.
sub roadmap_queued
{
    my @ids;
    foreach my $entry ( roadmap_queue_entries() ) {
        if ( $entry->[1] =~ /${CHECKBOX}#($ID_BODY)/ ) {
            push @ids, $1;
        }
    }
    return @ids;
}

# Usage     : my @lines = roadmap_sections()
# Purpose   : The '## ' and '### ' headings of the work queue, as written.
# Returns   : List of lines.
sub roadmap_sections
{
    my $file = ledger_path('roadmap');
    if ( !defined $file || !-f $file ) {
        return ();
    }
    return grep { /^###? / } @{ file_lines($file) // [] };
}

# ------------------------------------------------------------------------------
# Offline ledgers (the .offline worktree)
# ------------------------------------------------------------------------------

# Usage     : if ( offline_mounted() ) { ... }
# Purpose   : Tells whether the .offline worktree is there.
# Returns   : 1 when mounted, 0 otherwise.
sub offline_mounted
{
    my $dir = AAPP::Paths::resolve()->{offline_dir};
    return defined $dir && -e "$dir/.git" ? 1 : 0;
}

# Usage     : my $path = offline_ledger_path('issues')
# Purpose   : A ledger's path in the .offline worktree.
# Returns   : The path, or undef when the worktree is not mounted.
sub offline_ledger_path
{
    my ($which) = @_;
    if ( !offline_mounted() || !defined $LEDGER_REL{$which} ) {
        return;
    }
    return AAPP::Paths::resolve()->{offline_dir} . "/$LEDGER_REL{$which}";
}

# Usage     : my $where = ledger_in_offline('46')
# Purpose   : Where an issue staged offline is.
# Returns   : 'active', 'archive', or undef.
sub ledger_in_offline
{
    my ($n) = @_;
    my $re = _row_regex($n);
    if ( defined _first_match( offline_ledger_path('issues'), $re ) ) {
        return 'active';
    }
    if ( defined _first_match( offline_ledger_path('archive'), $re ) ) {
        return 'archive';
    }
    return;
}

# Usage     : my $rc = ledger_use_offline()
# Purpose   : From here on, in this process and its children, the ledger functions use the offline ledgers.
# Returns   : RETURN_OK, or RETURN_ERROR outside a repository.
sub ledger_use_offline
{
    my $dir = AAPP::Paths::resolve()->{offline_dir};
    if ( !defined $dir ) {
        return RETURN_ERROR;
    }
    $ENV{AAPP_LEDGER_ISSUES}  = "$dir/ISSUES.md";
    $ENV{AAPP_LEDGER_ARCHIVE} = "$dir/done/000-issues-archive.md";
    $ENV{AAPP_LEDGER_ROADMAP} = "$dir/issues_road_map.md";
    $ENV{AAPP_LEDGER_OFFLINE} = 1;
    return RETURN_OK;
}

# Usage     : my @rows = ledger_offline_rows($status)
# Purpose   : The active rows staged offline, as ledger_rows gives rows, their source 'offline'.
# Returns   : List of array refs.
sub ledger_offline_rows
{
    my ($status) = @_;
    if ( $ENV{AAPP_LEDGER_OFFLINE} ) {
        return ();
    }
    my $file = offline_ledger_path('issues');
    if ( !defined $file || !-f $file ) {
        return ();
    }
    return ledger_rows( $status, $file, 'offline' );
}

# Usage     : my @ids = ledger_offline_ids('active')
# Purpose   : The ids staged offline (active or archive), bodies in file order.
# Returns   : List of id bodies.
sub ledger_offline_ids
{
    my ($which) = @_;
    my $ledger = $which eq 'archive' ? 'archive' : 'issues';
    my $file   = offline_ledger_path($ledger);
    if ( !defined $file || !-f $file ) {
        return ();
    }
    return ledger_ids( $which eq 'archive' ? 'archive' : 'active', $file );
}

# Usage     : my $real = ledger_alias('900001')
# Purpose   : The id an issue has now when <n> is the temporary id it was logged under offline: from
#             its archive row ('logged offline as #<n>'), else this machine's alias list.
# Returns   : The id body, or undef when <n> is no former offline id.
sub ledger_alias
{
    my ($n) = @_;
    my $hit = _first_match( ledger_path('archive'), qr/logged offline as #\Q$n\E(?:[^A-Za-z0-9-]|$)/ );
    if ( defined $hit ) {
        my @c  = split( /\|/, $hit, -1 );
        my $id = ( $c[1] // '' ) =~ s/[ \t`#]//gr;
        if ( $id ne '' ) {
            return $id;
        }
    }
    my $common = AAPP::Paths::resolve()->{common_dir};
    if ( !defined $common ) {
        return;
    }
    my $real;
    foreach my $line ( @{ file_lines("$common/aapp_issue_aliases") // [] } ) {
        my ( $from, $to ) = split( /\t/, $line );
        if ( defined $to && $from eq "#$n" ) {
            $real = $to;
        }
    }
    if ( !defined $real ) {
        return;
    }
    $real =~ s/^#//;
    if ( $real eq '' ) {
        return;
    }
    return $real;
}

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
# Issue records: what status and issue list show
# ------------------------------------------------------------------------------

# Usage     : my @records = issue_records(@ids)
# Purpose   : One record per active issue (the active ledger in recorded order, then those staged
#             offline), or the ids given, in that order. Fields as AAPP::Output::ISSUE_FIELDS names them.
# Returns   : List of hash refs.
sub issue_records
{
    my (@wanted) = @_;
    my %queue;
    foreach my $entry ( roadmap_queue_entries() ) {
        my ( $level, $line ) = @{$entry};
        my $id   = $line =~ /(#[A-Za-z0-9-]+)/            ? $1 : '';
        my $date = $line =~ /\(queued ([0-9-]+)\)/        ? $1 : '';
        if ( $id ne '' && !exists $queue{$id} ) {
            $queue{$id} = [ $level, $date ];
        }
    }
    my %blocker  = map { ( "#$_" => 1 ) } roadmap_blockers();
    my %branch   = map { ( $_->[0] => $_->[1] ) } ledger_branch_map();
    my %meta     = _issue_meta();
    my $counted  = issue_notes_counted();
    my %counts   = $counted ? issue_text_counts() : ();

    my %records;
    my @order;
    foreach my $row ( ledger_rows(), ledger_offline_rows() ) {
        my ( $id, $sev, $type, $logged, $location, $symptom, $link, $status, $source ) = @{$row};
        if ( exists $records{$id} ) {
            next;
        }
        my $st = $status =~ s/`//gr;
        $st =~ s/^[^A-Za-z]*//;
        $st = lc $st;
        $st =~ s/ /-/g;
        my ( $plan, $blocks ) = ( '', '' );
        if ( $link =~ /\[(P-[0-9]+)\]/ ) {
            $plan = $1;
        }
        if ( $plan ne '' && $link =~ /^blocks / ) {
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
            severity        => lc( $sev =~ s/`//gr ),
            type            => $type =~ s/`//gr,
            status          => $st,
            logged          => $logged,
            location        => $location,
            symptom         => $symptom,
            plan            => $plan,
            blocks          => $blocks,
            queue_section   => $qsec,
            queue_level     => $qlv,
            queued          => $qd,
            branch          => $branch{$id} // '',
            offline         => $source eq 'offline' ? 1 : 0,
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
    my $file = state_file('aapp_issue_meta');
    my %meta;
    if ( !defined $file ) {
        return %meta;
    }
    foreach my $line ( @{ file_lines($file) // [] } ) {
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
    if ( !ledger_branch_map() ) {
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
# Plan and issue ID allocation (git config counters)
# ------------------------------------------------------------------------------

# Usage     : my ($rc, $next) = seed_issue_id($plans_dir)
# Purpose   : The next free issue number from the ledgers: the highest id in the active ledger and
#             the archive, plus one; template example rows (YYYY-MM-DD) are skipped.
# Returns   : (RETURN_OK, $next), or (RETURN_NOT_FOUND) when neither ledger exists.
sub seed_issue_id
{
    my ($plans) = @_;
    my $root = $plans =~ s{/?\.plans$}{}r;
    if ( $root eq '' ) {
        $root = '.';
    }
    my $max   = 0;
    my $found = 0;
    foreach my $which (qw(issues archive)) {
        my $file = ledger_path( $which, $root );
        foreach my $line ( ledger_table( $which, $root ) ) {
            if ( index( $line, 'YYYY-MM-DD' ) >= 0 ) {
                next;
            }
            if ( $line =~ /^\|  ?#([0-9]+)/ ) {
                $found = 1;
                if ( $1 > $max ) {
                    $max = $1;
                }
            }
        }
        if ( defined $file && -f $file ) {
            $found = 1;
        }
    }
    if ( !$found ) {
        return (RETURN_NOT_FOUND);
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

# Usage     : my $value = _counter_setting('aapp.issueId')
# Purpose   : A counter's setting as git holds it now: another process may have moved it since this one
#             read its settings, so it is never taken from AAPP::Config's cache.
# Returns   : The value, or undef when unset.
sub _counter_setting
{
    my ($key) = @_;
    require AAPP::Git::Config;
    my ( $rc, $value ) = AAPP::Git::Config::config_get( $key, { fresh => 1 } );
    return $rc == RETURN_OK && $value ne '' ? $value : undef;
}

# Usage     : my ($rc, $current) = _counter($key, $label, $seeder)
# Purpose   : A counter's current value: the setting, the seeder's answer when unset (1 without one).
# Returns   : (RETURN_OK, $n), or (RETURN_ERROR, $message) when the setting is not a whole number.
sub _counter
{
    my ( $key, $label, $seeder ) = @_;
    my $cur = _counter_setting($key);
    if ( !defined $cur || $cur eq '' ) {
        if ( defined $seeder ) {
            return $seeder->();
        }
        return ( RETURN_OK, 1 );
    }
    if ( $cur !~ /^[0-9]+$/ ) {
        my $hint = defined $seeder ? "Run 'git config --unset $key' to reseed from the ledgers." : "Run 'aapp init' to reseed.";
        return ( RETURN_ERROR, "$label: $key is not an integer: '$cur'. $hint" );
    }
    return ( RETURN_OK, $cur );
}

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
                my $cur = _counter_setting($key);
                $cur = 0 if !defined $cur || $cur !~ /^[0-9]+$/;
                if ( $issued >= $cur ) {
                    my ( $set_rc, $set_msg ) = AAPP::Config::set( $key, $issued + 1 );
                    AAPP::Logger::print_msg( $set_rc, $set_msg, 1 ) if $set_rc != RETURN_OK;
                }
            }
            return ( RETURN_OK, $norm_id );
        }
    }
    my ( $rc, $cur ) = _counter( $key, $label, $seeder );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_ERROR, $cur );
    }
    my ( $set_rc, $set_msg ) = AAPP::Config::set( $key, $cur + 1 );
    if ( $set_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $set_msg );
    }
    return ( RETURN_OK, "$prefix$cur" );
}

# Usage     : my ($rc, $id) = next_plan_id()
# Purpose   : The next plan ID, read only (aapp.planId, 1 when unset).
# Returns   : (RETURN_OK, 'P-<n>'), or (RETURN_ERROR, $message).
sub next_plan_id
{
    my ( $rc, $n ) = _counter( 'aapp.planId', 'Plan ID', undef );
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

# Usage     : my ($rc, $id) = next_issue_id()
# Purpose   : The next issue ID, read only (aapp.issueId, seeded from the ledgers when unset).
# Returns   : (RETURN_OK, '#<n>'), or (RETURN_ERROR, $message).
sub next_issue_id
{
    my ( $rc, $n ) = _counter( 'aapp.issueId', 'Issue ID', \&_seed_issue_counter );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_ERROR, $n );
    }
    return ( RETURN_OK, "#$n" );
}

# Usage     : my ($rc, $id) = allocate_issue_id()
# Purpose   : Claims the next issue ID from the kit's counter (a tracker numbers its own issues elsewhere).
# Returns   : (RETURN_OK, '#<n>'), or (RETURN_ERROR, $message).
sub allocate_issue_id
{
    return _allocate_id( 'aapp.issueId', '#', undef, 'Issue ID', \&_seed_issue_counter );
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
        my $body = _id_body($query);
        if ( defined $body && "#$body" eq $query ) {
            my $hint = issue_id_is_numeric($query) ? ' Did you mean ' . ( 'P-' . substr( $query, 1 ) ) . '?' : '';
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
