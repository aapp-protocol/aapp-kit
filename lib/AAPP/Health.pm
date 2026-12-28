package AAPP::Health;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL);
use AAPP::Cache ();
use AAPP::Config ();
use AAPP::Doc::Head ();
use AAPP::Doc::Targets ();
use AAPP::Git ();
use AAPP::IssueId ();
use AAPP::Ledger::IssueQueue ();
use AAPP::Ledger::Issues ();
use AAPP::MiniPlan ();
use AAPP::Paths ();
use AAPP::State ();
use AAPP::Text ();
use AAPP::Util ();

my $ID_BODY      = qr/(?:[0-9]+|[A-Z][A-Z0-9]*-[0-9]+)/;
my $REF_PREFIXED = qr/(?:(?:#|ISSUE-)[0-9]+|#$ID_BODY)/;

# How long a recorded commit hash may be, in hex digits (Pair 6).
our $SHA_MIN_LEN = 7;
our $SHA_MAX_LEN = 40;

# Paths the write guard protects; a plan may not list them as Target Files (Pair 5).
our @SELF_PROTECTED = (
    [ qr{(?:^|/)\.claude/settings(?:\.local)?\.json$|(?:^|/)\.agents/claude/|(?:^|/)\.agents/skills/aapp-|(?:^|/)\.claude/skills/aapp-}, 'Tampering with AAPP core configuration or governance skills is strictly prohibited. Move it to Out of Bounds and edit templates/ instead.' ],
    [ qr{(?:^|/)\.githooks/|(?:^|/)\.git/hooks/}, 'Tampering with the AAPP git hooks engine is strictly prohibited. Move it to Out of Bounds.' ],
    [ qr{(?:^|/)\.cursor/rules/}, 'Tampering with agent rule files (.cursor/rules/) is strictly prohibited. Move it to Out of Bounds.' ],
);

# Usage     : my ($rc, $root) = repo_root($explicit)
# Purpose   : The repository the checks look at: the one given, else this checkout.
# Returns   : (RETURN_OK, the path), or (RETURN_FAIL, $message) outside a repository.
sub repo_root
{
    my ($explicit) = @_;
    if ( defined $explicit && $explicit ne '' ) {
        return ( RETURN_OK, $explicit );
    }
    my $root = AAPP::Paths::resolve()->{root};
    if ( !defined $root ) {
        return ( RETURN_FAIL, '[Planning Health] Not inside a Git repository.' );
    }
    return ( RETURN_OK, $root );
}

# Usage     : return _answer(\@errors, \@warnings, \@notes)
# Purpose   : A check's lists as its answer: errors refuse, warnings warn, notes only inform; one line each.
# Returns   : (RETURN_FAIL | RETURN_WARN | RETURN_OK, the lines joined, errors first).
sub _answer
{
    my ( $errors, $warnings, $notes ) = @_;
    my $text = join( "\n   ", @{$errors}, @{ $warnings // [] }, @{ $notes // [] } );
    return ( RETURN_FAIL, $text ) if @{$errors};
    return ( RETURN_WARN, $text ) if @{ $warnings // [] };
    return ( RETURN_OK, $text );
}

# Usage     : my $file = find_file('pickup', $root)
# Purpose   : Where a planning file is: the issue ledgers (issues, archive, roadmap), pickup, the
#             archive ledger ('ledger') or the changelog.
# Returns   : The path of an existing file, or undef.
sub find_file
{
    my ( $name, $root ) = @_;
    my @candidates;
    if ( exists $AAPP::Paths::ISSUE_LEDGERS{$name} ) {
        @candidates = ( AAPP::Paths::ledger_file( $AAPP::Paths::ISSUE_LEDGERS{$name}, "$root/.plans" ), AAPP::Paths::ledger_file( $AAPP::Paths::ISSUE_LEDGERS{$name}, $root ) );
    } elsif ( $name eq 'pickup' ) {
        @candidates = ( "$root/.plans/pickup.md", "$root/pickup.md" );
    } elsif ( $name eq 'ledger' ) {
        @candidates = ( AAPP::Paths::archive_ledger("$root/.plans"), AAPP::Paths::archive_ledger($root) );
    } elsif ( $name eq 'changelog' ) {
        @candidates = ( "$root/CHANGELOG.md", "$root/.plans/CHANGELOG.md" );
    }
    foreach my $file (@candidates) {
        if ( defined $file && -f $file ) {
            return $file;
        }
    }
    return;
}

# Usage     : my @files = _archive_files($archive_file, $issues_file)
# Purpose   : The archive ledger given, then every other archive (overflow, release bundles) of the
#             repository the two files belong to.
# Returns   : List of existing paths, each once.
sub _archive_files
{
    my ( $archive_file, $issues_file ) = @_;
    my @files;
    if ( defined $archive_file && -f $archive_file ) {
        push @files, $archive_file;
    }
    my $root;
    foreach my $file ( $archive_file, $issues_file ) {
        if ( !defined $file ) {
            next;
        }
        if ( $file =~ m{^(.*)/\.plans/} ) {
            $root = $1;
            last;
        }
        if ( $file =~ m{^\.plans/} ) {
            $root = '.';
            last;
        }
    }
    $root //= AAPP::Paths::resolve()->{root};
    if ( defined $root ) {
        foreach my $file ( AAPP::Paths::issues_archive_files("$root/.plans") ) {
            if ( !grep { $_ eq $file } @files ) {
                push @files, $file;
            }
        }
    }
    return @files;
}

# Usage     : my @issues = _issues($issues_file)
# Purpose   : An active ledger's rows as AAPP::Ledger::Issues parses them, newest first. A file whose
#             table cannot be read gives none: check_issues_table names its fault.
# Returns   : The list of parse hashes.
sub _issues
{
    my ($file) = @_;
    return () if !defined $file || !-f $file;
    my @issues = eval { AAPP::Ledger::Issues::issues($file) };
    return reverse @issues;
}

# Usage     : my @ids = _ids($file)
# Purpose   : The issue ids of an issue ledger (active or archive), as bodies newest first, repeats kept.
#             A file whose table cannot be read gives none: check_issues_table names its fault.
# Returns   : The list.
sub _ids
{
    my ($file) = @_;
    return () if !defined $file || !-f $file;
    my @ids = eval { AAPP::Ledger::Issues::ids($file) };
    return reverse @ids;
}

# Usage     : my ($rc, $message) = check_pair1_disjointness($issues_file, $archive_file)
# Purpose   : Pair 1: no resolved row left in the active ledger, and no id in both the active ledger and an archive.
# Returns   : As _answer: one line per violation.
sub check_pair1_disjointness { return _answer( _pair1(@_) ) }

sub _pair1
{
    my ( $issues_file, $archive_file ) = @_;
    my @errors;
    if ( !defined $issues_file || !-f $issues_file ) {
        return ( \@errors );
    }
    if ( eval { AAPP::Ledger::Issues::resolved($issues_file) } ) {
        push @errors, "[Pair 1 Invariant] Found resolved issue in active $issues_file. The Relocation Invariant requires resolved rows to be moved to .plans/done/000-issues-archive.md: a physical row relocation, never an in-place status badge.";
    }
    my %active = map { ( $_ => 1 ) } _ids($issues_file);
    foreach my $archive ( _archive_files( $archive_file, $issues_file ) ) {
        my %seen;
        my @shared = sort grep { $active{$_} && !$seen{$_}++ } _ids($archive);
        push @errors, map {"[Pair 1 Collision] Issue #$_ exists in both active $issues_file and $archive!"} @shared;
    }
    return ( \@errors );
}

# Usage     : my ($rc, $message) = check_pair2_referential_integrity($roadmap_file, $issues_file)
# Purpose   : Pair 2: every issue on the work queue is in the active ledger.
# Returns   : As _answer: one line per drifted entry.
sub check_pair2_referential_integrity { return _answer( _pair2(@_) ) }

sub _pair2
{
    my ( $roadmap_file, $issues_file ) = @_;
    my @errors;
    if ( !defined $roadmap_file || !-f $roadmap_file || !defined $issues_file || !-f $issues_file ) {
        return ( \@errors );
    }
    my %active = map { ( $_ => 1 ) } _ids($issues_file);

    # A work queue missing a section gives no ids: check_roadmap_sections names its fault.
    my @queue = eval {
        ( map { $_->{id} } AAPP::Ledger::IssueQueue::blockers($roadmap_file), AAPP::Ledger::IssueQueue::queued($roadmap_file) ),
            AAPP::Ledger::IssueQueue::done_ids($roadmap_file);
    };
    foreach my $id ( AAPP::IssueId::issue_id_sort(@queue) ) {
        if ( !$active{$id} ) {
            push @errors, "[Roadmap Drift] #$id is on the work queue but missing from $issues_file.";
        }
    }
    return ( \@errors );
}

# Usage     : my ($rc, $message) = check_roadmap_sections($roadmap_file)
# Purpose   : The work queue holds only 'Plan Blockers' and 'Queued' with its levels Urgent, Normal and Low;
#             headings are compared by name, emoji decorative.
# Returns   : As _answer: one line per foreign heading.
sub check_roadmap_sections { return _answer( _roadmap_sections(@_) ) }

sub _roadmap_sections
{
    my ($roadmap_file) = @_;
    my @errors;
    if ( !defined $roadmap_file || !-f $roadmap_file ) {
        return ( \@errors );
    }
    my $name     = $roadmap_file =~ s{.*/}{}r;
    my $blockers = AAPP::Text::strip_leading_emoji($AAPP::Ledger::IssueQueue::BLOCKERS);
    my $queued   = AAPP::Text::strip_leading_emoji($AAPP::Ledger::IssueQueue::QUEUED);
    my @levels   = map { AAPP::Text::strip_leading_emoji( $AAPP::Ledger::IssueQueue::HEADING{$_} ) } @AAPP::Ledger::IssueQueue::LEVELS;
    foreach my $heading ( grep {/^###? /} @{ AAPP::Cache::file_lines($roadmap_file) // [] } ) {
        my ( $level, $text ) = AAPP::Text::heading_name($heading);
        my $allowed = ( $level == 2 && ( $text eq $blockers || $text eq $queued ) ) || ( $level == 3 && grep { $text eq $_ } @levels );
        if ( !$allowed ) {
            my $level_list = join( ', ', map {"'$_'"} @levels );
            push @errors, "[Work Queue] '$heading' is not a section of $name: it holds only '$blockers' and '$queued' with its levels $level_list. Issues stay in ISSUES.md; queue one with 'aapp issue queue <num> [urgent | low]'.";
        }
    }
    return ( \@errors );
}

# Usage     : my ($rc, $message) = check_pair3_pickup_routing($pickup_file, $issues_file, $archive_file)
# Purpose   : Pair 3: warns about a pickup entry whose title names an issue already logged or archived.
# Returns   : As _answer: warnings only.
sub check_pair3_pickup_routing { return _answer( _pair3(@_) ) }

sub _pair3
{
    my ( $pickup_file, $issues_file, $archive_file ) = @_;
    my @warnings;
    if ( !defined $pickup_file || !-f $pickup_file ) {
        return ( [], \@warnings );
    }
    my %known;
    if ( defined $issues_file && -f $issues_file ) {
        $known{$_} = 1 for _ids($issues_file);
    }
    if ( defined $archive_file && -f $archive_file ) {
        $known{$_} = 1 for _ids($archive_file);
    }
    my $bullet = qr/^\s*(?:[0-9]+\.|-\s*\[[ xX]?\]|\*)\s*(?:\*\*)?[\p{Alnum}\s]*(?:\p{S}\x{FE0F}?)?\s*$REF_PREFIXED/;
    foreach my $line ( @{ AAPP::Cache::file_lines($pickup_file) // [] } ) {
        if ( $line !~ $bullet ) {
            next;
        }
        my $title = ( split( /:/, $line, 2 ) )[0];
        while ( $title =~ /($REF_PREFIXED)/g ) {
            my $raw  = $1 =~ s/ //gr;
            my ( $b_rc, $body ) = AAPP::IssueId::issue_id_body($raw);
            if ( $b_rc == RETURN_OK && $known{$body} ) {
                push @warnings, "[Pickup Routing] Issue #$body is already logged in ISSUES.md or archive, but still drafted as an unworked note in $pickup_file.";
            }
        }
    }
    return ( [], \@warnings );
}

# Usage     : my ($rc, $message) = check_taxonomy_and_schema($issues_file)
# Purpose   : Each active row's Severity and Type through AAPP::Issue::issue_fields: a row off the lists (a
#             tracker's, an old row, a type removed from the list) is a warning, never an error.
# Returns   : As _answer: warnings only.
sub check_taxonomy_and_schema { return _answer( _taxonomy(@_) ) }

sub _taxonomy
{
    my ($issues_file) = @_;
    my @warnings;
    if ( !defined $issues_file || !-f $issues_file ) {
        return ( [], \@warnings );
    }
    require AAPP::Issue;
    foreach my $issue ( _issues($issues_file) ) {
        my ( $sev, $type ) = map { ( $_ // '' ) =~ s/\s//gr } @{$issue}{qw(sev type)};
        if ( $sev eq '' && $type eq '' ) {
            next;
        }
        my ( $rc, $why ) = AAPP::Issue::issue_fields( $sev, $type );
        if ( $rc != RETURN_OK ) {
            push @warnings, "[Schema] Issue #$issue->{id}: $why";
        }
    }
    return ( [], \@warnings );
}

# Usage     : my @plans = _plans_in($dir, $skip_fix)
# Purpose   : The plan files directly in a folder (not 000- registers; not mini plans when asked), sorted.
# Returns   : List of paths.
sub _plans_in
{
    my ( $dir, $skip_fix ) = @_;
    my @plans = AAPP::Util::plan_sort( grep { -f $_ && $_ !~ m{/000-[^/]*$} && !( $skip_fix && AAPP::MiniPlan::is_mini($_) ) } glob("\Q$dir\E/*.md") );
    return @plans;
}

# Usage     : my ($rc, $message) = check_pair4_plan_id_integrity($root)
# Purpose   : Pair 4: in current/, a header Plan ID agrees with the file name's P<n>, and no two plans share an id.
# Returns   : As _answer: one line per violation.
sub check_pair4_plan_id_integrity { return _answer( _pair4(@_) ) }

sub _pair4
{
    my ($root) = @_;
    my ( $r_rc, $r ) = repo_root($root);
    return ( [$r] ) if $r_rc != RETURN_OK;
    my $dir = "$r/.plans/current";
    my @errors;
    if ( !-d $dir ) {
        return ( \@errors );
    }
    my %seen;
    my $norm = sub { my ($id) = @_; return $id =~ s/^[pP]-?0*//r };
    foreach my $plan ( _plans_in( $dir, 1 ) ) {
        my $name   = $plan =~ s{.*/}{}r;
        my $header = ( AAPP::Doc::Head->plan_doc($plan)->header('Plan ID') // '' ) =~ tr/`//dr;
        my $from_name = $name =~ /^[pP]([0-9]+)-/ ? "P-$1" : undef;
        my $id = ( defined $header && $header ne '' ) ? $header : $from_name;
        if ( !defined $id ) {
            next;
        }
        if ( defined $header && $header ne '' && defined $from_name && $norm->($header) ne $norm->($from_name) ) {
            push @errors, "[Pair 4] Plan '$name' header ID ($header) does not match filename prefix ($from_name)!";
        }
        my $key = $norm->($id);
        if ( exists $seen{$key} ) {
            push @errors, "[Pair 4] Duplicate Plan ID '$id' detected in '$name' and '$seen{$key}'!";
            next;
        }
        $seen{$key} = $name;
    }
    return ( \@errors );
}

# Usage     : my ($rc, $message) = check_plan_block_order($plan_file)
# Purpose   : The block order check of one plan (order_check of the module its type names; a title of no
#             type is checked as a plan): each problem a line naming the plan, its line and what is wrong.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub check_plan_block_order
{
    my ($pf) = @_;
    require AAPP::Doc::Plan;
    return ( RETURN_FAIL, "No plan file $pf." ) if !-f $pf;
    my ( $d_rc, $doc ) = AAPP::Doc::Plan->plan_read($pf);
    if ( $d_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $doc );
    }
    my @problems = $doc->order_check();
    if ( !@problems ) {
        return ( RETURN_OK, '' );
    }
    my $name = $pf =~ s{.*/}{}r;
    return ( RETURN_FAIL, join( "\n", ( map {"$name $_"} @problems ), '   A plan keeps its title, doc header, protocol block and default sections in the template\'s order; fix the lines named.' ) );
}

# Usage     : my ($rc, $message) = check_pair8_issue_id_integrity($issues_file, $archive_file)
# Purpose   : Pair 8: no id appears twice within the active ledger, nor within one archive file.
# Returns   : As _answer: one line per repeated id.
sub check_pair8_issue_id_integrity { return _answer( _pair8(@_) ) }

sub _pair8
{
    my ( $issues_file, $archive_file ) = @_;
    my @errors;
    if ( defined $issues_file && -f $issues_file ) {
        push @errors, map {"[Pair 8] Issue #$_ appears more than once in active $issues_file!"} _repeated( _ids($issues_file) );
    }
    foreach my $archive ( _archive_files( $archive_file, $issues_file ) ) {
        push @errors, map {"[Pair 8] Issue #$_ appears more than once in archive $archive!"} _repeated( _ids($archive) );
    }
    return ( \@errors );
}

# Usage     : my @ids = _repeated(@ids)
# Purpose   : The ids that occur more than once, in id order.
# Returns   : List of ids.
sub _repeated
{
    my (@ids) = @_;
    my %count;
    $count{$_}++ for @ids;
    return AAPP::IssueId::issue_id_sort( grep { $count{$_} > 1 } keys %count );
}

# Usage     : my ($rc, $message) = check_pair5_target_files_self_protection($root)
# Purpose   : Pair 5: no plan in current/ lists a file the write guard protects (kit settings, skills,
#             hooks, agent rules) under a Target Files heading.
# Returns   : As _answer: one line per violation.
sub check_pair5_target_files_self_protection { return _answer( _pair5(@_) ) }

sub _pair5
{
    my ($root) = @_;
    my ( $r_rc, $r ) = repo_root($root);
    return ( [$r] ) if $r_rc != RETURN_OK;
    my $dir = "$r/.plans/current";
    my @errors;
    if ( !-d $dir ) {
        return ( \@errors );
    }
    foreach my $plan ( _plans_in( $dir, 0 ) ) {
        my $name = $plan =~ s{.*/}{}r;
        foreach my $target ( AAPP::Doc::Targets::paths( AAPP::Doc::Head->plan_doc($plan), 'targets' ) ) {
            foreach my $rule (@SELF_PROTECTED) {
                if ( $target =~ $rule->[0] ) {
                    push @errors, "[Pair 5] Plan '$name' declares Target File '$target' which violates Guard Section 2 self-protection! $rule->[1]";
                    last;
                }
            }
        }
    }
    return ( \@errors );
}

# Usage     : my @shas = file_commit_shas($file)
# Purpose   : The commit hashes a Markdown file records: backticked hex of 7-40 characters, and bare hex
#             words of 7-40 characters that mix digits and letters (or are 40 long). Lowercased, sorted, unique.
# Returns   : List of hashes.
sub file_commit_shas
{
    my ($file) = @_;
    my %found;
    foreach my $line ( @{ AAPP::Cache::file_lines($file) // [] } ) {
        while ( $line =~ /`([0-9a-fA-F]{$SHA_MIN_LEN,$SHA_MAX_LEN})`/g ) {
            $found{ lc $1 } = 1;
        }
        foreach my $word ( split( /[^0-9a-zA-Z]/, $line ) ) {
            my $len = length($word);
            if ( $len < $SHA_MIN_LEN || $len > $SHA_MAX_LEN || $word !~ /^[0-9a-fA-F]+$/ ) {
                next;
            }
            if ( $len == $SHA_MAX_LEN || ( $word =~ /[0-9]/ && $word =~ /[a-fA-F]/ ) ) {
                $found{ lc $word } = 1;
            }
        }
    }
    my @shas = sort keys %found;
    return @shas;
}

# Usage     : my @missing = _missing_commits($root, @shas)
# Purpose   : The hashes git cannot resolve to a commit, asked in one git cat-file --batch-check run.
# Returns   : List of hashes, in the order given.
sub _missing_commits
{
    my ( $root, @shas ) = @_;
    if ( !@shas ) {
        return ();
    }
    require AAPP::Git::History;
    my ( $rc, $missing ) = AAPP::Git::History::missing_commits( \@shas, { dir => $root } );
    return $rc == RETURN_OK ? @{$missing} : @shas;
}

# Usage     : my ($rc, $message) = check_pair6_recorded_sha_integrity($root)
# Purpose   : Pair 6: every commit hash the archive ledgers, release ledgers, issue ledgers and changelogs
#             record exists in git.
# Returns   : As _answer: one line per unresolved hash.
sub check_pair6_recorded_sha_integrity { return _answer( _pair6(@_) ) }

sub _pair6
{
    my ($given) = @_;
    my ( $r_rc, $root ) = repo_root($given);
    return ( [$root] ) if $r_rc != RETURN_OK;
    my @errors;
    my ($is_repo) = AAPP::Git::git_dir( { dir => $root } );
    if ( $is_repo != RETURN_OK ) {
        return ( \@errors );
    }
    my @scan = (
        find_file( 'ledger', $root ),
        find_file( 'archive', $root ),
        AAPP::Paths::issues_archive_files("$root/.plans"),
        AAPP::Paths::release_ledgers("$root/.plans"),
        find_file( 'issues', $root ),
        "$root/CHANGELOG.md",
        "$root/.plans/CHANGELOG.md",
    );
    my %seen;
    my @files = grep { defined $_ && -f $_ && !$seen{$_}++ } @scan;
    foreach my $file (@files) {
        my $name = $file =~ s{.*/}{}r;
        foreach my $sha ( _missing_commits( $root, file_commit_shas($file) ) ) {
            push @errors, "[Pair 6] Recorded commit SHA '$sha' in $name cannot be resolved in git! File: $file. Every commit hash recorded in archival ledgers, issues, and changelogs must exist in git.";
        }
    }
    return ( \@errors );
}

# Usage     : my ($rc, $message) = check_pair7_inflight_boundary_collision($root)
# Purpose   : Pair 7: plans In Development share no Target File (shared documents excepted, noted only).
# Returns   : As _answer: one line per collision, the shared documents as notes.
sub check_pair7_inflight_boundary_collision { return _answer( _pair7(@_) ) }

sub _pair7
{
    my ($given) = @_;
    my ( $r_rc, $root ) = repo_root($given);
    return ( [$root] ) if $r_rc != RETURN_OK;
    my ( @errors, @notes );
    my $dir = "$root/.plans/current";
    if ( !-d $dir && -d "$root/current" ) {
        $dir = "$root/current";
    }
    if ( !-d $dir ) {
        return ( \@errors );
    }
    require AAPP::Implemented;
    my @dev = grep { AAPP::Implemented::holds_targets($_) } _plans_in( $dir, 0 );
    if ( @dev < 2 ) {
        return ( \@errors );
    }
    my $id_of = sub {
        my ($plan) = @_;
        foreach my $line ( @{ AAPP::Cache::file_lines($plan) // [] } ) {
            if ( $line =~ /^\s*\*\s*\*\*Plan ID:\*\*\s*(\S+)/ ) {
                return $1;
            }
        }
        return ( $plan =~ s{.*/}{}r ) =~ s/\.md$//r;
    };
    for my $i ( 0 .. $#dev ) {
        my @a  = AAPP::Doc::Targets::paths( AAPP::Doc::Head->plan_doc( $dev[$i] ), 'targets' );
        my $ia = $id_of->( $dev[$i] );
        for my $j ( $i + 1 .. $#dev ) {
            my @b  = AAPP::Doc::Targets::paths( AAPP::Doc::Head->plan_doc( $dev[$j] ), 'targets' );
            my $ib = $id_of->( $dev[$j] );
            my %seen;
            foreach my $ta (@a) {
                foreach my $tb (@b) {
                    my $both = AAPP::Paths::overlap_name( $ta, $tb );
                    if ( !defined $both || $seen{$both}++ ) {
                        next;
                    }
                    if ( AAPP::Paths::is_shared_doc($ta) || AAPP::Paths::is_shared_doc($tb) ) {
                        push @notes, "[Shared Doc] Plans '$ia' and '$ib' both update '$both' (shared docs never block; see union merge).";
                        next;
                    }
                    my ( $na, $nb ) = map { $_ =~ s{.*/}{}r } ( $dev[$i], $dev[$j] );
                    push @errors, "[Pair 7] In-Flight Blueprint Collision! Plan '$ia' ($na) and plan '$ib' ($nb) both target '$both'. In-flight plans in the same workspace cannot share target files: isolate them on separate worktrees/branches, or finish $ia first.";
                }
            }
        }
    }
    return ( \@errors, [], \@notes );
}

# Usage     : my ($rc, $message) = check_issues_table_shape($issues_file)
# Purpose   : The issues table is one unbroken table, every row with as many cells as the header (8 at least).
# Returns   : As _answer: one line per problem.
sub check_issues_table_shape { return _answer( _table_shape(@_) ) }

sub _table_shape
{
    my ($issues_file) = @_;
    my @errors;
    if ( !defined $issues_file || !-f $issues_file ) {
        return ( \@errors );
    }
    my ( $started, $gap, $want ) = ( 0, 0, 0 );
    my $n = 0;
    foreach my $line ( @{ AAPP::Cache::file_lines($issues_file) // [] } ) {
        $n++;
        if ( $line =~ /^\s*\|/ ) {
            if ( $started && $gap ) {
                push @errors, "[Issues Table] Line $n: an empty line splits the table (line $gap); remove it.";
            }
            ( $started, $gap ) = ( 1, 0 );
            my $cells = ( () = ( $line =~ s/\\\|//gr ) =~ /\|/g ) - 1;
            if ( !$want ) {
                $want = $cells > 8 ? $cells : 8;
            }
            if ( $cells != $want ) {
                push @errors, "[Issues Table] Line $n has $cells cells; every row needs $want.";
            }
            next;
        }
        if ( $started && $line =~ /^\s*$/ ) {
            if ( !$gap ) {
                $gap = $n;
            }
            next;
        }
        if ($started) {
            ( $started, $gap ) = ( 0, 0 );
        }
    }
    return ( \@errors );
}

# Usage     : my ($rc, $message) = check_issues_added_rows($issues_file, $committed_issues_file)
# Purpose   : No row is added by hand: every id in the ledger was already in the committed one ('aapp issue log' writes new rows).
# Returns   : As _answer: one line per hand-added row.
sub check_issues_added_rows { return _answer( _added_rows(@_) ) }

sub _added_rows
{
    my ( $issues_file, $old_file ) = @_;
    my @errors;
    if ( !defined $issues_file || !-f $issues_file || !defined $old_file || !-f $old_file ) {
        return ( \@errors );
    }
    my %known = map { ( $_ => 1 ) } _ids($old_file);
    foreach my $id ( AAPP::IssueId::issue_id_sort( _ids($issues_file) ) ) {
        if ( $known{$id} ) {
            next;
        }
        push @errors, "[Issue Row] #$id was added by hand; log an issue with 'aapp issue log <sev> <type> [ file <path> [ file <path> ]... ] \"<symptom>\"', which numbers it and writes the row.";
    }
    return ( \@errors );
}

# Usage     : my ($rc, $message) = check_fix_cells($issues_file)
# Purpose   : A row's Target Plan / Fix cell is empty or a plan link a verb wrote ('[P-n](…)', 'blocks [P-n](…)').
# Returns   : As _answer: one line per cell holding anything else.
sub check_fix_cells { return _answer( _fix_cells(@_) ) }

sub _fix_cells
{
    my ($issues_file) = @_;
    my @errors;
    if ( !defined $issues_file || !-f $issues_file ) {
        return ( \@errors );
    }
    foreach my $issue ( _issues($issues_file) ) {
        my $cell = $issue->{link} // '';
        my $id   = "#$issue->{id}";
        if ( $cell ne '' && $cell !~ /^(?:blocks )?\[P-[0-9]+\]\([^)]*\)$/ ) {
            push @errors, "[Fix Cell] $id: the Target Plan / Fix cell holds \"$cell\"; leave it empty (the fix writes its changelog entry) or a plan link written by a verb.";
        }
    }
    return ( \@errors );
}

# Usage     : my ($rc, $message) = check_ledger_issues($issues_file, $archive_file, $roadmap_file)
# Purpose   : Everything 'aapp issue commit' requires before it commits a hand-made ledger edit.
# Returns   : As _answer: every problem of every check, one line each.
sub check_ledger_issues
{
    my ( $issues_file, $archive_file, $roadmap_file ) = @_;
    my @errors = map { @{ ( $_->() )[0] } } (
        sub { _table_shape($issues_file) },
        sub { _fix_cells($issues_file) },
        sub { _pair1( $issues_file, $archive_file ) },
        sub { _pair8( $issues_file, $archive_file ) },
        sub { _pair2( $roadmap_file, $issues_file ) },
        sub { _roadmap_sections($roadmap_file) },
    );
    return _answer( \@errors );
}

# Usage     : my ($rc, $total) = planning_violations($root)
# Purpose   : The number of planning violations check_planning_health finds, without its message.
# Returns   : (RETURN_OK, the total), or (RETURN_FAIL, $message) outside a repository.
sub planning_violations
{
    my ($given) = @_;
    my ( $r_rc, $root ) = repo_root($given);
    return ( $r_rc, $root ) if $r_rc != RETURN_OK;
    my ($errors) = _planning($root);
    return ( RETURN_OK, scalar @{$errors} );
}

# Usage     : my ($rc, $message) = check_planning_health($root)
# Purpose   : Runs every planning check (Pairs 1-8, fix cells, schema) over a repository and says the result.
# Returns   : (RETURN_OK, the result) or (RETURN_WARN, …) with warnings only; (RETURN_FAIL, every problem and
#             the number of violations).
sub check_planning_health
{
    my ($given) = @_;
    my ( $r_rc, $root ) = repo_root($given);
    return ( $r_rc, $root ) if $r_rc != RETURN_OK;
    my ( $errors, $others ) = _planning($root);
    my $total = scalar @{$errors};
    my $result = $total == 0 ? 'Planning health: all integrity checks passed.' : "Planning health: found $total integrity violation(s).";
    my $rc = $total ? RETURN_FAIL : ( grep { $_->[0] eq 'warning' } @{$others} ) ? RETURN_WARN : RETURN_OK;
    return ( $rc, join( "\n   ", "Checking planning health of $root.", @{$errors}, ( map { $_->[1] } @{$others} ), $result ) );
}

# Usage     : my (\@errors, \@others) = _planning($root)
# Purpose   : Every planning check over the repository: the violations, and the warnings and notes as
#             ['warning' | 'note', $line].
# Returns   : The two lists.
sub _planning
{
    my ($root) = @_;
    my $issues  = find_file( 'issues',  $root );
    my $archive = find_file( 'archive', $root );
    my $roadmap = find_file( 'roadmap', $root );
    my $pickup  = find_file( 'pickup',  $root );
    my ( @errors, @others );
    foreach my $found (
        [ _pair1( $issues, $archive ) ],
        [ _pair2( $roadmap, $issues ) ],
        [ _roadmap_sections($roadmap) ],
        [ _pair3( $pickup, $issues, $archive ) ],
        [ _pair4($root) ],
        [ _pair5($root) ],
        [ _pair6($root) ],
        [ _pair7($root) ],
        [ _pair8( $issues, $archive ) ],
        [ _fix_cells($issues) ],
        [ _taxonomy($issues) ],
        )
    {
        my ( $e, $w, $n ) = @{$found};
        push @errors, @{$e};
        push @others, ( map { [ 'warning', $_ ] } @{ $w // [] } ), ( map { [ 'note', $_ ] } @{ $n // [] } );
    }
    return ( \@errors, \@others );
}

1;
