package AAPP::Plan;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd            ();
use File::Basename ();
use File::Copy     ();
use File::Find     ();
use File::Path     ();
use File::Spec     ();
use File::Temp     ();
use Fcntl          ();
use POSIX          ();
use AAPP::Config ();
use AAPP::IssueId ();
use AAPP::Lease ();
use AAPP::Ledger::PlanQueue ();
use AAPP::Amend ();
use AAPP::Doc::Group ();
use AAPP::Doc::Head ();
use AAPP::Doc::Targets ();
use AAPP::Implemented ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR RETURN_NOT_FOUND
    DEFAULT_CHANGELOG_MAX_LEN DEFAULT_MAX_EMERGENCY_HOTFIXES DEFAULT_INTEGRATE DEFAULT_PLAN_BRANCH
    DEFAULT_PLAN_WORKTREE DEFAULT_SUBJECT_MAX_LEN);
use AAPP::Cache  ();
use AAPP::CommitRecord ();
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::State  ();
use AAPP::Util   ();
use AAPP::Git           ();
use AAPP::Git::Refs     ();
use AAPP::Git::History  ();
use AAPP::Git::Index    ();
use AAPP::Git::Tree     ();
use AAPP::Git::Worktree ();

# The shared plan engine: what the plan words and the issue words do to plans and their branches.

# The kit's directories a worktree links to the primary checkout's.
our @KIT_LINKS = qw(.githooks .agents .plans .claude);

# The kit's own worktrees, never a plan's.
our $KIT_WORKTREE_RE = qr{/(?:\.plans|\.agents|\.githooks)$};

# Ignored file names a worktree removal refuses to delete unasked.
our @SENSITIVE_IGNORED = ( qr/^\.env/, qr/\.pem$/, qr/\.key$/, qr/secret/ );

# The values aapp.integrate takes.
our %INTEGRATE_MODES = ( squash => 1, ff => 1, hook => 1, manual => 1 );

# The plan resolver's scopes: current/ by its files, the ledger scopes by their rows; 'all' searches
# current/ and then each ledger scope, in this order.
our @LEDGER_SCOPES = qw(done aborted release);
our @PLAN_SCOPES   = ( 'current', @LEDGER_SCOPES, 'all' );

# A restored plan's doc header: what a run wrote, set to a fresh draft's value (undef removes the line);
# every other value is the plan's intent, kept. 'Status' and 'Last Refined' are rendered by the restore
# itself (Under Review, today), and 'Group' is taken away.
our %RESTORE_RESET = (
    'Status'             => undef,
    'Last Refined'       => undef,
    'Base'               => 'none',
    'Commits'            => 'none',
    'Worktree'           => undef,
    'Aborted'            => undef,
    'Abort Reason'       => undef,
    'Emergency Hotfixes' => undef,
);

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
    require AAPP::MiniPlan;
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
    my $error = AAPP::Doc::Head->plan_doc($file)->{error};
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
        return ( RETURN_FAIL, 'Not inside a Git repository.' );
    }
    my $plans = "$root/.plans";
    if ( !-d $plans ) {
        return ( RETURN_FAIL, "No .plans/ directory in '$root'." );
    }
    if ( !grep { $_ eq $scope } @PLAN_SCOPES ) {
        return ( RETURN_FAIL, "Invalid plan search scope '$scope' (must be " . join( ', ', @PLAN_SCOPES ) . ').' );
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
            return ( RETURN_FAIL, "'$query' is an issue reference, not a plan.$hint" );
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

    my $where_text = _scope_text($scope);
    if ( $query ne '' ) {
        return ( RETURN_NOT_FOUND, _not_found( $query, $where_text ) );
    }
    if ( $verb eq 'freeze' || $verb eq 'done' ) {
        return ( RETURN_FAIL, "Name the plan for '$verb' (in $where_text)." );
    }
    my @files;
    foreach my $where (@order) {
        my ( $rc, $found ) = _scope_plans( $where, $plans );
        if ( $rc != RETURN_OK ) {
            return ( $rc, $found );
        }
        push @files, @{$found};
    }
    if ( @files == 1 ) {
        return ( RETURN_OK, $rel->( $files[0] ) );
    }
    if ( !@files ) {
        return ( RETURN_NOT_FOUND, "No plans in $where_text." );
    }
    return ( RETURN_FAIL, "Several plans in $where_text; name one." );
}

# Usage     : my $text = _scope_text('all')
# Purpose   : Where a scope searches, as a message names it.
# Returns   : The text ('current/, done/, aborted/ or the release ledgers' for all).
sub _scope_text
{
    my ($scope) = @_;
    my %text = ( current => 'current/', done => 'done/', aborted => 'aborted/', release => 'the release ledgers' );
    return $scope eq 'all' ? join( ', ', map { $text{$_} } 'current', 'done', 'aborted' ) . ' or ' . $text{release} : $text{$scope};
}

# Usage     : my $message = _not_found('P-500', 'current/')
# Purpose   : The refusal for a query no scope holds: an id above the last one drafted says so (the
#             aapp.planId counter holds the next id; unset, as in a fresh clone, it is not read); any
#             other names the scopes searched.
# Returns   : The message.
sub _not_found
{
    my ( $query, $where_text ) = @_;
    if ( $query =~ /^(?:[Pp]-?)?0*([0-9]+)\z/ ) {
        my $n = $1;
        my ( $rc, $next ) = defined AAPP::Config::get('aapp.planId') ? AAPP::Util::counter_peek( 'aapp.planId', 'Plan ID', undef ) : (RETURN_FAIL);
        if ( $rc == RETURN_OK && $n >= $next ) {
            return $next > 1 ? "No plan P-$n: the last plan drafted is P-" . ( $next - 1 ) . '.' : "No plan P-$n: no plan has been drafted yet.";
        }
        return "No plan P-$n in $where_text.";
    }
    return "No plan '$query' in $where_text.";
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
            my $id = ( AAPP::Doc::Head->plan_doc($file)->header('Plan ID') // '' ) =~ tr/`//dr;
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
        return ( RETURN_FAIL, "'$query' names several plans: " . join( ', ', map { substr( $_, length($root) + 1 ) } @matches ) );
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
            return ( RETURN_FAIL, "The row of $hits[0]{plan_id} in $at links $hits[0]{link}, which is missing." );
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
        return ( RETURN_FAIL, "Cannot read $ledger: $why" );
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

# ------------------------------------------------------------------------------
# Plan files
# ------------------------------------------------------------------------------

# Usage     : my ( $rc, $file ) = plan_file('P-12', 'freeze')
# Purpose   : The plan a word names, in .plans/current/ (P-12, 12, a file name or a slug part).
# Returns   : (RETURN_OK, the absolute path), or (rc, message).
sub plan_file
{
    my ( $query, $verb, $scope ) = @_;
    $scope //= 'current';
    if ( !defined $query || $query eq '' ) {
        return ( RETURN_FAIL, "You must specify a target plan for '$verb'." );
    }
    my $root = AAPP::Paths::resolve()->{primary_root};
    if ( !defined $root ) {
        return ( RETURN_FAIL, 'Not inside a Git repository.' );
    }
    my ( $rc, $rel ) = resolve_plan_path( $query, $verb, $scope, $root );
    if ( $rc != RETURN_OK ) {
        return ( $rc, $rel );
    }
    if ( File::Spec->file_name_is_absolute($rel) ) {
        return ( RETURN_OK, $rel );
    }
    if ( -f "$root/$rel" ) {
        return ( RETURN_OK, "$root/$rel" );
    }
    return ( RETURN_OK, Cwd::abs_path($rel) );
}

# Usage     : my $id = id_of($plan_file)
# Purpose   : The plan's ID, else its file name without '.md'.
# Returns   : The ID.
sub id_of
{
    my ($pf) = @_;
    my $id = AAPP::Doc::Head->plan_doc($pf)->plan_id();
    if ( defined $id && $id ne '' ) {
        return ( split( /\s+/, $id ) )[0];
    }
    return File::Basename::basename( $pf, '.md' );
}

# Usage     : my $title = title_of($plan_file)
# Purpose   : The plan's name from its title line, without the 'Plan P-<n>:' words.
# Returns   : The name, or '' when the plan has no title line.
sub title_of
{
    my ($pf) = @_;
    my ( $rc, $doc ) = -f $pf ? AAPP::Doc::Head->plan_read($pf) : (RETURN_FAIL);
    return $rc == RETURN_OK ? $doc->title_name() : '';
}

# Usage     : my $heading = heading_of($plan_file)
# Purpose   : The plan's whole title line, without the '# '.
# Returns   : The text, or ''.
sub heading_of
{
    my ($pf) = @_;
    my ( $rc, $doc ) = -f $pf ? AAPP::Doc::Head->plan_read($pf) : (RETURN_FAIL);
    return $rc == RETURN_OK ? $doc->title() : '';
}

# ------------------------------------------------------------------------------
# Plan file writes: the five operations that alone write a plan file (edit, create, move, remove,
# restore), each leasing it in the 'plans' domain through AAPP::Lease.
# ------------------------------------------------------------------------------

# Usage     : if ( is_plan_path('current/P12-x.md') ) { ... }
# Purpose   : Tells a plan file by its path below the plans root: a file directly in current/, done/ or
#             aborted/, other than a ledger (000-*).
# Returns   : 1 or 0.
sub is_plan_path
{
    my ($rel) = @_;
    return AAPP::Doc::is_plan_rel($rel);
}

# Usage     : my ( $rc, $message ) = plan_edit($plan_file, sub { my ($doc) = @_; ...; return 1 })
# Purpose   : Leases the plan, reads it fresh (AAPP::Doc::Head: the module of its type), lets the code
#             change it, and saves it when the code returns true (false: nothing to write; the code
#             re-checks its preconditions on the fresh document).
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL | RETURN_ERROR, message).
sub plan_edit
{
    my ( $pf, $code ) = @_;
    if ( !-f $pf ) {
        return ( RETURN_ERROR, "No plan file $pf." );
    }
    my ( $l_rc, $entry ) = AAPP::Lease::lease_checked( 'plans', $pf );
    return ( $l_rc, $entry ) if $l_rc != RETURN_OK;
    my ( $r_rc, $doc ) = AAPP::Doc::Head->plan_read($pf);
    if ( $r_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $doc );
    }
    if ( !$code->($doc) ) {
        return ( RETURN_OK, '' );
    }
    my ( $rc, $message ) = $doc->save();
    AAPP::Lease::lease_stamp($entry);
    return ( $rc, $rc == RETURN_OK ? '' : $message );
}

# Usage     : my ( $rc, $message ) = plan_create($plan_file, $text)
# Purpose   : Creates a plan file that does not exist (exclusively), leases it and writes the text.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL | RETURN_ERROR, message) (an existing file refuses, and a
#             text the reader refuses).
sub plan_create
{
    my ( $pf, $text ) = @_;
    my ( $d_rc, $doc ) = AAPP::Doc::Head->from_text( $text, $pf );
    return ( RETURN_FAIL, $doc ) if $d_rc != RETURN_OK;
    File::Path::make_path( File::Basename::dirname($pf), { error => \my $err } );
    my $fh;
    if ( !sysopen( $fh, $pf, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_EXCL() ) ) {
        return ( RETURN_ERROR, "Cannot create $pf: $!" );
    }
    close($fh);
    my ( $l_rc, $entry ) = AAPP::Lease::lease( 'plans', $pf );
    if ( $l_rc != RETURN_OK ) {
        unlink($pf);
        return ( $l_rc, $entry );
    }
    $entry->{snapshot} = undef;
    my ( $rc, $message ) = $doc->save();
    AAPP::Lease::lease_stamp($entry);
    return ( $rc, $rc == RETURN_OK ? '' : $message );
}

# Usage     : my ( $rc, $message ) = plan_move($from, $to)
# Purpose   : Leases a plan file and renames it (the identity and the lease go with the file).
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL | RETURN_ERROR, message).
sub plan_move
{
    my ( $from, $to ) = @_;
    my ( $l_rc, $entry ) = AAPP::Lease::lease_checked( 'plans', $from );
    return ( $l_rc, $entry ) if $l_rc != RETURN_OK;
    my ( $m_rc, $m_msg ) = AAPP::Doc::move( $from, $to );
    if ( $m_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $m_msg );
    }
    $entry->{file} = $to;
    AAPP::Lease::lease_stamp($entry);
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = plan_remove($plan_file)
# Purpose   : Leases a plan file and removes it; the lease stays until the commit records the removal.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL | RETURN_ERROR, message).
sub plan_remove
{
    my ($pf) = @_;
    my ( $l_rc, $entry ) = AAPP::Lease::lease_checked( 'plans', $pf );
    return ( $l_rc, $entry ) if $l_rc != RETURN_OK;
    if ( !unlink($pf) ) {
        return ( RETURN_ERROR, "Cannot remove $pf: $!" );
    }
    AAPP::Cache::forget($pf);
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = plan_rollback($plan_file, $bytes)
# Purpose   : A rollback: writes the snapshot back in place under the lease (or removes the file when
#             the snapshot is undef: it did not exist). A file this process removed is written anew and
#             leased under its new identity.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL | RETURN_ERROR, message).
sub plan_rollback
{
    my ( $pf, $bytes ) = @_;
    my $entry = AAPP::Lease::lease_of($pf);
    if ( -e $pf ) {
        if ( !$entry ) {
            my $l_rc;
            ( $l_rc, $entry ) = AAPP::Lease::lease( 'plans', $pf );
            return ( $l_rc, $entry ) if $l_rc != RETURN_OK;
        }
        if ( !defined $bytes ) {
            unlink($pf);
            AAPP::Cache::forget($pf);
            return ( RETURN_OK, '' );
        }
        my ( $w_rc, $w_why ) = AAPP::Lease::snapshot_write( $pf, $bytes );
        return ( $w_rc, $w_why ) if $w_rc != RETURN_OK;
        AAPP::Lease::lease_stamp($entry);
        return ( RETURN_OK, '' );
    }
    if ( !defined $bytes ) {
        return ( RETURN_OK, '' );
    }
    File::Path::make_path( File::Basename::dirname($pf), { error => \my $err } );
    my ( $w_rc, $w_why ) = AAPP::Lease::snapshot_write( $pf, $bytes );
    return ( $w_rc, $w_why ) if $w_rc != RETURN_OK;
    my $snapshot = $entry ? $entry->{snapshot} : $bytes;
    if ($entry) {
        AAPP::Lease::lease_drop($entry);
    }
    my ( $f_rc, $fresh ) = AAPP::Lease::lease( 'plans', $pf );
    return ( $f_rc, $fresh ) if $f_rc != RETURN_OK;
    $fresh->{snapshot} = $snapshot;
    return ( RETURN_OK, '' );
}

# Usage     : my $lines = read_lines($file)
# Purpose   : A text file's lines, without their newlines.
# Returns   : Array ref, or undef when the file cannot be read.
sub read_lines
{
    my ($file) = @_;
    open( my $in, '<:encoding(UTF-8)', $file ) or return;
    my @lines = <$in>;
    close($in);
    chomp(@lines);
    return \@lines;
}

# Usage     : my $rc = write_lines($file, \@lines)
# Purpose   : Writes the lines through a temporary file, one newline each, and forgets the file's cache.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub write_lines
{
    my ( $file, $lines ) = @_;
    my $tmp = "$file.aapp-plan.$$";
    open( my $out, '>:encoding(UTF-8)', $tmp ) or return RETURN_ERROR;
    print {$out} map {"$_\n"} @{$lines};
    if ( !close($out) || !rename( $tmp, $file ) ) {
        unlink($tmp);
        return RETURN_ERROR;
    }
    AAPP::Cache::forget($file);
    return RETURN_OK;
}

# Usage     : my $day = today()
# Purpose   : The date lifecycle lines carry.
# Returns   : 'YYYY-MM-DD'.
sub today
{
    return POSIX::strftime( '%Y-%m-%d', localtime() );
}

# Usage     : my ( $rc, $message ) = change_log_add($plan_file, 'Plan frozen.')
# Purpose   : Adds '* **<today>:** <text>' under the plan's '## 📦 6. Change Log' heading.
# Returns   : plan_edit's (rc, message); RETURN_OK also for a plan without that heading.
sub change_log_add
{
    my ( $pf, $text ) = @_;
    return plan_edit( $pf, sub { $_[0]->change_log_add( today(), $text ) } );
}

# Usage     : my ( $rc, $message ) = set_status($plan_file, 'frozen')
# Purpose   : Writes the plan's Status line from the registry (the saved document stays cached).
# Returns   : AAPP::Config::plan_set_status's (rc, message).
sub set_status
{
    my ( $pf, $slug ) = @_;
    return AAPP::Config::plan_set_status( $pf, $slug );
}

# Usage     : my ( $rc, $message ) = refuse_unless_incubator($plan_file, 'Freeze')
# Purpose   : Freezing and declaring tests start from the incubator: frozen, in-development, implemented, blocked and
#             unrecognised plans are refused, naming the verb that refused; custom statuses count as
#             incubator.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub refuse_unless_incubator
{
    my ( $pf, $label ) = @_;
    my $doc  = AAPP::Doc::Head->plan_doc($pf);
    my $slug = $doc->effective_status();
    if ( $slug eq '' || $slug eq 'frozen' || AAPP::Implemented::holds_targets($slug) || $slug eq 'blocked' ) {
        return ( RETURN_FAIL,
            "Plan is not in the incubator (current status: " . ( $doc->header('Status') // '' ) . ").\n   Only 🟣 Under Review or 📝 Refining plans take '" . lc($label) . "'." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = refuse_uncommitted($plan_file, 'Freeze')
# Purpose   : A verb refuses, before any change, a plan holding edits that did not come through the kit:
#             they would be refused at its plans commit after the change (the gate in commit_leases).
#             A file this process holds is judged by its lease's start; a never-committed plan passes.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub refuse_uncommitted
{
    my ( $pf, $label ) = @_;
    my $name  = File::Basename::basename($pf);
    my $plans = AAPP::State::plans_root();
    # A file this process holds was written by the kit since its lease: its start decides, as at the gate.
    my $entry = AAPP::Lease::lease_of($pf);
    my $edited;
    if ( defined $entry ) {
        $edited = !AAPP::Lease::started_clean( $plans, $entry );
    } else {
        ( undef, $edited ) = AAPP::Git::Index::has_changes( { dir => $plans, untracked => 0, paths => ["current/$name"] } );
    }
    if ($edited) {
        return ( RETURN_FAIL, "$name has uncommitted edits; commit them with 'aapp plan commit " . id_of($pf) . " \"<what changed>\"' first." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = refuse_planning_worktree('Start')
# Purpose   : A plan is started from a code checkout, never from the kit's .plans, .agents or .githooks.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub refuse_planning_worktree
{
    my ($label) = @_;
    my $top = AAPP::Paths::resolve()->{root} // '';
    if ( $top =~ $KIT_WORKTREE_RE ) {
        my $verb = lc( $label =~ s/ Refusal$//r );
        return ( RETURN_FAIL, "Cannot $verb plan from planning worktree '" . File::Basename::basename($top) . "'.\n   Run $verb from a code worktree." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = activation_gate($plan_file)
# Purpose   : A plan does not start on a Target File another plan or an open request holds (shared docs
#             only noted, as a step line), nor, on a first start, on a file a queued plan blocker is
#             about to change.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub activation_gate
{
    my ($pf) = @_;
    my $doc  = AAPP::Doc::Head->plan_doc($pf);
    my @mine = AAPP::Doc::Targets::paths( $doc, 'targets' );
    if ( !@mine ) {
        return ( RETURN_OK, '' );
    }
    my $me    = File::Basename::basename( $pf, '.md' );
    my $me_id = $doc->header('Plan ID') // $me;
    foreach my $t (@mine) {
        foreach my $c ( grep { $_->{plan} ne $me_id } AAPP::Amend::claims_for_path($t) ) {
            my $holder = $c->{via} eq 'request' ? "R$c->{n} of $c->{plan}" : "in-flight plan '$c->{plan}'";
            if ( AAPP::Paths::is_shared_doc($t) || AAPP::Paths::is_shared_doc( $c->{target} ) ) {
                my $both = AAPP::Paths::overlap_name( $t, $c->{target} );
                AAPP::Logger::print_msg( RETURN_OK, "[Shared Doc] $me and $c->{plan} both update '$both' (shared docs never block; see union merge).", 1 );
                next;
            }
            my $entry = $c->{target} eq $t ? '' : " (its '$c->{target}')";
            return ( RETURN_FAIL, "[Activation Gate] Cannot activate $me:\n   Shares Target File '$t' with $holder$entry!\n   Finish $c->{plan} first or isolate on a separate git worktree/branch." );
        }
    }
    my $ledger = AAPP::Paths::issues_ledger();
    if ( !defined $ledger || !-f $ledger || defined( ( $doc->base() )[0] ) ) {
        return ( RETURN_OK, '' );
    }
    require AAPP::Issue;
    foreach my $qid ( AAPP::Issue::queued_blockers() ) {
        foreach my $qf ( AAPP::Issue::location_paths( AAPP::Issue::issue_row($qid) ) ) {
            if ( !AAPP::Paths::is_shared_doc($qf) && AAPP::Paths::match_pattern_list( $qf, @mine ) ) {
                return ( RETURN_FAIL, "[Activation Gate] $qf has a pending fix (#$qid); fix it first ('aapp issue fix next-blocker') or start another plan." );
            }
        }
    }
    return ( RETURN_OK, '' );
}

# Usage     : my @lines = open_questions($plan_file)
# Purpose   : The unchecked '* [ ]' lines of '## ❓ 5. Open Questions'.
# Returns   : List of lines.
sub open_questions
{
    my ($pf) = @_;
    my ( $rc, $doc ) = -f $pf ? AAPP::Doc::Head->plan_read($pf) : (RETURN_FAIL);
    return $rc == RETURN_OK ? $doc->open_questions() : ();
}

# Usage     : my ( $rc, $message ) = write_plan_base($plan_file, 'abc1234', 'develop')
# Purpose   : Records the Base field once: a recorded base (not 'none') is never overwritten.
# Returns   : plan_edit's (rc, message).
sub write_plan_base
{
    my ( $pf, $sha, $branch, $force ) = @_;
    my $cur = ( AAPP::Doc::Head->plan_doc($pf)->header('Base') // '' ) =~ tr/ \t//dr;
    if ( !$force && $cur ne '' && $cur ne 'none' ) {
        return ( RETURN_OK, '' );
    }
    return write_plan_field( $pf, 'Base', AAPP::Doc::Head::base_render( $sha, $branch ) );
}

# Usage     : my ( $rc, $message ) = write_plan_commits($plan_file, @shas)
# Purpose   : Sets the Commits field to the hashes given ('none' for none).
# Returns   : plan_edit's (rc, message).
sub write_plan_commits
{
    my ( $pf, @shas ) = @_;
    return write_plan_field( $pf, 'Commits', AAPP::Doc::Head::commits_render(@shas) );
}

# Usage     : my ( $rc, $message ) = write_plan_worktree($plan_file, '.workspace/P1 (plan/P1-x)')
# Purpose   : Sets the Worktree field.
# Returns   : plan_edit's (rc, message).
sub write_plan_worktree
{
    my ( $pf, $value ) = @_;
    return write_plan_field( $pf, 'Worktree', $value );
}

# Usage     : my $path = worktree_abs($plan_file)
# Purpose   : The plan's recorded worktree as an absolute path, and its branch.
# Returns   : (path, branch, recorded path), or () when the header names none.
sub worktree_abs
{
    my ($pf) = @_;
    my ( $rel, $branch ) = AAPP::Doc::Head->plan_doc($pf)->worktree();
    if ( !defined $rel ) {
        return ();
    }
    return ( AAPP::Paths::abs_path( $rel, AAPP::Paths::resolve()->{primary_root} ), $branch, $rel );
}

# Usage     : my ( $rc, $message ) = changelog_check($plan_file, 'Freeze Refusal')
# Purpose   : The plan's single CHANGELOG.md entry ('* **Changelog:** <Added|Changed|Fixed>: <text>'), its
#             bullet within aapp.changelogMaxLen.
# Returns   : (RETURN_OK, ''), or (rc, message).
sub changelog_check
{
    my ( $pf, $label ) = @_;
    my $doc = AAPP::Doc::Head->plan_doc($pf);
    my ( $section, $text ) = $doc->changelog_decl();
    if ( !defined $section ) {
        return ( RETURN_FAIL,
            "Plan has no valid '* **Changelog:** <Added|Changed|Fixed>: <text>' header line.\n   Declare the plan's single CHANGELOG.md entry, then commit it with 'aapp plan commit'." );
    }
    my $bullet = changelog_bullet( $text, $doc->plan_id() // 'P-?' );
    my ( $rc, $max ) = AAPP::Config::get_int( 'aapp.changelogMaxLen', DEFAULT_CHANGELOG_MAX_LEN, 1 );
    if ( $rc != RETURN_OK ) {
        return ( $rc, $max );
    }
    if ( length($bullet) > $max ) {
        return ( RETURN_FAIL, "Changelog entry is " . length($bullet) . " characters; the limit is $max (aapp.changelogMaxLen)." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my $line = changelog_bullet($text, 'P-12')
# Purpose   : The CHANGELOG.md bullet a plan's entry becomes.
# Returns   : '- <text> (`P-12`)'.
sub changelog_bullet
{
    my ( $text, $pid ) = @_;
    return "- $text (`$pid`)";
}

# Usage     : my $line = correction_bullet('the reason', 1, 'P-152')
# Purpose   : The CHANGELOG.md bullet of a correction to an archived plan, under '### Fixed'; its tag is
#             the archived plan's, as its own entry's.
# Returns   : '- <reason>, correction C<k> (`P-152`)'.
sub correction_bullet
{
    my ( $reason, $k, $pid ) = @_;
    return changelog_bullet( "$reason, correction C$k", $pid );
}

# Usage     : my $text = render_template('plan/{id}-{slug}', 'P-12', 'x', 'repo')
# Purpose   : Fills {id} (P12), {num} (12), {slug} and {repo}.
# Returns   : The text.
sub render_template
{
    my ( $tpl, $pid, $slug, $repo ) = @_;
    my $num = $pid =~ s/^P-//r;
    $tpl =~ s/\{id\}/P$num/g;
    $tpl =~ s/\{num\}/$num/g;
    $tpl =~ s/\{slug\}/$slug/g;
    $tpl =~ s/\{repo\}/$repo/g;
    return $tpl;
}

# Usage     : my ( $rc, $message ) = render_plan($template, $target, 12, $today, $title, $text)
# Purpose   : The plan file from its template: the date, the ID, the title (spliced last, as plain
#             text), the changelog line and the summary paragraph; then the modes it is built under.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub render_plan
{
    my ( $tpl, $target, $num, $day, $title, $text ) = @_;
    my $lines = read_lines($tpl);
    if ( !defined $lines ) {
        return ( RETURN_ERROR, 'Failed to render the plan template.' );
    }
    my @out;
    foreach my $orig ( @{$lines} ) {
        my $line = _replace_all( $orig, '[YYYY-MM-DD]', $day );
        $line = _replace_all( $line, 'P-XX', "P-$num" );
        $line = _replace_all( $line, "Plan P-$num: [Feature or Refactor Name]", "Plan P-$num: $title" );
        $line = _replace_all( $line, '**Changelog:** Changed: [Feature or Refactor Name]', "**Changelog:** Changed: $title" );
        $line = _replace_all( $line, '[Group Name]', $title );
        if ( defined $text && $text ne '' && index( $orig, '*Provide a concise summary of WHAT is being built' ) == 0 ) {
            $line = $text;
        }
        push @out, $line;
    }
    my ( $c_rc, $c_why ) = plan_create( $target, join( '', map {"$_\n"} @out ) );
    if ( $c_rc != RETURN_OK ) {
        return ( RETURN_ERROR, "$c_why\nFailed to render the plan template." );
    }
    my ( $s_rc, $s_why ) = stamp_modes($target);
    if ( $s_rc != RETURN_OK ) {
        return ( RETURN_ERROR, "$s_why\nCould not record the commit and changelog modes." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my $s = _replace_all($text, $pattern, $replacement)
# Purpose   : Replaces every plain-text occurrence; nothing in either string is syntax.
# Returns   : The text.
sub _replace_all
{
    my ( $s, $pat, $rep ) = @_;
    my $out = '';
    while ( ( my $i = index( $s, $pat ) ) >= 0 ) {
        $out .= substr( $s, 0, $i ) . $rep;
        $s = substr( $s, $i + length($pat) );
    }
    return $out . $s;
}

# Usage     : my ( $rc, $message ) = stamp_modes($plan_file, [$sha])
# Purpose   : Records the modes in effect (the Commit Mode and Changelog Mode fields). With <sha>, a
#             changed value adds a dated '<Field> switched to <value> (config) for <sha>.' Change Log line.
# Returns   : plan_edit's (rc, message).
sub stamp_modes
{
    my ( $pf, $sha ) = @_;
    my $cm  = AAPP::Config::commit_mode();
    my $clm = AAPP::Config::changelog_mode();
    return plan_edit(
        $pf,
        sub {
            my ($doc) = @_;
            my %prev = ( 'Commit Mode' => $doc->header('Commit Mode'), 'Changelog Mode' => $doc->header('Changelog Mode') );
            my %now  = ( 'Commit Mode' => $cm, 'Changelog Mode' => $clm );
            foreach my $f ( 'Commit Mode', 'Changelog Mode' ) {
                $doc->set_header( $f, $now{$f} );
                if ( defined $sha && $sha ne '' && defined $prev{$f} && $prev{$f} ne '' && $prev{$f} ne $now{$f} ) {
                    $doc->change_log_add( today(), "$f switched to $now{$f} (config) for $sha." );
                }
            }
            return 1;
        }
    );
}

# ------------------------------------------------------------------------------
# Worktrees and buffers
# ------------------------------------------------------------------------------

# Usage     : my $wt = holding_worktree('P-12')
# Purpose   : Another worktree whose active-plan buffer holds the plan (the current one and the kit's
#             own worktrees are skipped).
# Returns   : The worktree path, or undef.
sub holding_worktree
{
    my ($id) = @_;
    if ( !defined $id || $id eq '' ) {
        return;
    }
    my $here = AAPP::Paths::resolve()->{root} // '';
    foreach my $entry ( _worktrees() ) {
        my $wt = $entry->{path};
        if ( $wt eq $here || $wt =~ $KIT_WORKTREE_RE ) {
            next;
        }
        if ( buffer_holds( buffer_value( buffer_of($wt) ), $id ) ) {
            return $wt;
        }
    }
    return;
}

# Usage     : if ( buffer_holds($held, 'P-12') ) { ... }
# Purpose   : Whether a buffer's value names the plan ('P-12' or '12').
# Returns   : 1 or 0.
sub buffer_holds
{
    my ( $held, $id ) = @_;
    if ( !defined $held || $held eq '' ) {
        return 0;
    }
    my $num = $id =~ s/^P-//r;
    return ( $held eq $id || "P-$held" eq $id || $held eq "P-$num" ) ? 1 : 0;
}

# Usage     : release_buffer($buffer_file)
# Purpose   : Empties an active-plan buffer; the value it held moves to '<buffer>.prev'.
# Returns   : RETURN_OK, or RETURN_ERROR when '<buffer>.prev' cannot be written.
sub release_buffer
{
    my ($buf) = @_;
    my $cur = buffer_value($buf);
    if ( $cur ne '' ) {
        open( my $prev, '>', "$buf.prev" ) or return RETURN_ERROR;
        print {$prev} "$cur\n";
        close($prev);
    }
    unlink($buf);
    return RETURN_OK;
}

# Usage     : my $name = _worktree_name($path)
# Purpose   : A worktree as messages name it: 'the main checkout', its path in the primary checkout, or
#             its absolute path.
# Returns   : The name.
sub _worktree_name
{
    my ($path) = @_;
    my $prim = AAPP::Paths::resolve()->{primary_root};
    if ( $path eq $prim ) {
        return 'the main checkout';
    }
    return index( $path, "$prim/" ) == 0 ? substr( $path, length($prim) + 1 ) : $path;
}

# Usage     : my $file = buffer_of($worktree)
# Purpose   : The worktree's active-plan buffer file.
# Returns   : The absolute path, or undef when the worktree has no git dir.
sub buffer_of
{
    my ($wt) = @_;
    return AAPP::Paths::buffer_path($wt);
}

# Usage     : my $id = buffer_value($file)
# Purpose   : The plan an active-plan buffer holds.
# Returns   : The value without spaces, or '' when the file is missing or empty.
sub buffer_value
{
    my ($file) = @_;
    my $in;
    if ( !defined $file || !open( $in, '<', $file ) ) {
        return '';
    }
    my $v = <$in> // '';
    close($in);
    return $v =~ s/\s//gr;
}

# Usage     : clear_buffers('P-12', 'P12-x.md')
# Purpose   : Unbinds an archived plan: this checkout's buffer when it holds the plan, and the buffer of
#             the worktree that holds it.
# Returns   : RETURN_OK.
sub clear_buffers
{
    my ( $id, $bname ) = @_;
    my $own = AAPP::State::active_buffer_file();
    my $cur = buffer_value($own);
    if ( $cur ne '' && ( $cur eq $id || $cur eq $bname ) ) {
        unlink($own);
    }
    my $holder = holding_worktree($id);
    if ( defined $holder ) {
        my $buf = buffer_of($holder);
        unlink($buf) if defined $buf;
    }
    return RETURN_OK;
}

# Usage     : my @files = ignored_files($worktree)
# Purpose   : Sensitive ignored files a removal would delete ('.env*', '*.pem', '*.key', '*secret*').
# Returns   : List of paths, relative to the worktree.
sub ignored_files
{
    my ($wt) = @_;
    my ( undef, $records ) = AAPP::Git::Index::status( { dir => $wt, ignored => 1, untracked => 'all' } );
    my @files;
    foreach my $r ( @{$records} ) {
        if ( $r->{xy} ne '!!' ) {
            next;
        }
        my $p = $r->{path} =~ s{/$}{}r;
        my $b = $p =~ s{.*/}{}r;
        if ( grep { $b =~ $_ } @SENSITIVE_IGNORED ) {
            push @files, $p;
        }
    }
    return @files;
}

# Usage     : my ($rc, $failed) = quarantine($worktree, 'P-12', @files)
# Purpose   : Copies a worktree's sensitive ignored files into <common-dir>/aapp_quarantine/<id> before
#             the worktree goes; the copy is a step line.
# Returns   : (RETURN_OK), or (RETURN_FAIL, $file) for the file that could not be copied.
sub quarantine
{
    my ( $wt, $id, @files ) = @_;
    my $qdir = AAPP::Paths::resolve()->{common_dir} . "/aapp_quarantine/$id";
    foreach my $f (@files) {
        File::Path::make_path( File::Basename::dirname("$qdir/$f"), { error => \my $err } );
        if ( !File::Copy::copy( "$wt/$f", "$qdir/$f" ) ) {
            return ( RETURN_FAIL, $f );
        }
        my @st = stat("$wt/$f");
        chmod( $st[2] & oct(7777), "$qdir/$f" ) if @st;
    }
    AAPP::Logger::print_msg( RETURN_OK, "[Cleanup] Quarantined ignored files into $qdir: @files", 1 );
    return (RETURN_OK);
}

# Usage     : my $rc = drop_worktree($worktree)
# Purpose   : Removes a worktree and its kit links; a failure is a warning step naming the command to
#             finish.
# Returns   : RETURN_OK, or RETURN_FAIL after the warning step.
sub drop_worktree
{
    my ($wt) = @_;
    foreach my $l (@KIT_LINKS) {
        unlink("$wt/$l") if -l "$wt/$l";
    }
    my ($ok) = AAPP::Git::Worktree::worktree_remove( $wt, { force => 1 } );
    if ( $ok != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "Could not remove '$wt'; remove it with 'git worktree remove --force $wt'.", 1 );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

# Usage     : my $n = made_for_issue($plan_file)
# Purpose   : The issue a plan was made for: its Target Issue names it, and the issue's active row is
#             Planned and links this plan. One side alone is a plan like any other.
# Returns   : The issue id body, or undef.
sub made_for_issue
{
    my ($pf) = @_;
    my $n = AAPP::IssueId::issue_id_at_start( AAPP::Doc::Head->plan_doc($pf)->header('Target Issue') // '' );
    if ( !defined $n || $n eq '' ) {
        return;
    }
    require AAPP::Issue;
    my $issue = AAPP::Issue::issue_active($n);
    if ( !defined $issue || ( AAPP::Config::issue_state_for_cell( $issue->{status} ) // '' ) ne 'planned' ) {
        return;
    }
    my $name = File::Basename::basename($pf);
    if ( index( $issue->{link}, "(current/$name)" ) < 0 ) {
        return;
    }
    return $n;
}

# Usage     : my $n = target_issue($plan_file)
# Purpose   : The issue the plan's '* **Target Issue:**' names.
# Returns   : The id body, or undef.
sub target_issue
{
    my ($pf) = @_;
    my $n = AAPP::IssueId::issue_id_at_start( AAPP::Doc::Head->plan_doc($pf)->header('Target Issue') // '' );
    return defined $n && $n ne '' ? $n : undef;
}

# Usage     : my $text = target_cell($plan_file)
# Purpose   : The plan's Target Issue as a ledger cell: 'None' for none or the placeholder.
# Returns   : The text, '|' escaped.
sub target_cell
{
    my ($pf) = @_;
    my $t = AAPP::Doc::Head->plan_doc($pf)->header('Target Issue') // '';
    $t =~ s/ \*\(.*//;
    if ( $t eq '' || index( $t, '[Issue ID' ) >= 0 ) {
        $t = 'None';
    }
    return $t =~ s/\|/\\|/gr;
}

# ------------------------------------------------------------------------------
# Groups
# ------------------------------------------------------------------------------

# Usage     : my $name = group_owning_branch('feature/x')
# Purpose   : The group plan whose feature branch is <branch>.
# Returns   : Its file name without '.md', or undef.
sub group_owning_branch
{
    my ($branch) = @_;
    foreach my $pf ( current_files() ) {
        my $doc = AAPP::Doc::Head->plan_doc($pf);
        if ( ( $doc->type() // '' ) eq 'group' && ( $doc->header('Feature Branch') // '' ) eq $branch ) {
            return File::Basename::basename( $pf, '.md' );
        }
    }
    return;
}

# Usage     : my $file = member_file('P-12')
# Purpose   : A plan's file in current/ by its number.
# Returns   : The path, or undef.
sub member_file
{
    my ( $id, $dir ) = @_;
    $dir //= 'current';
    my $num = $id =~ s/^P-//r;
    my ($f) = sort glob( AAPP::State::plans_root() . "/$dir/P$num-*.md" );
    return $f;
}

# Usage     : my $file = archived_file('P-12')
# Purpose   : An archived plan's file: in done/, else in the first release/*/plans/ that holds it.
# Returns   : The path, or undef when no archived plan has that id.
sub archived_file
{
    my ($id) = @_;
    if ( !defined AAPP::Util::plan_number( $id // '' ) ) {
        return;
    }
    my $done = member_file( $id, 'done' );
    if ( defined $done ) {
        return $done;
    }
    my $plans = AAPP::State::plans_root();
    foreach my $dir ( sort map { substr( $_, length($plans) + 1 ) } glob("\Q$plans\E/release/*/plans") ) {
        my $file = member_file( $id, $dir );
        return $file if defined $file;
    }
    return;
}

# Usage     : my $ok = _ledger_ready($doc, $which)
# Purpose   : A ledger document has its sections: a group plan the Amendments Ledger with Scope Requests
#             and Decisions (the section before its Change Log), and Refreshes for 'refreshes' only; with
#             'amends', or for any other plan, '### Amendments' at the end of its Blast Radius section.
# Returns   : The section key the ledger line goes in, or undef when the plan has no place for it.
sub _ledger_ready
{
    my ( $doc, $which ) = @_;
    if ( ( $which // '' ) ne 'amends' && ( $doc->type() // '' ) eq 'group' ) {
        my $key = $doc->section_key($AAPP::Amend::LEDGER_HEADING);
        if ( !defined $doc->section($key) ) {
            $doc->add_section_before( $AAPP::Amend::LEDGER_HEADING, 'Change Log', '', '---', '' );
        }
        $doc->add_sub( $key, $_ ) for ( $AAPP::Amend::REQUESTS_HEADING, $AAPP::Amend::DECISIONS_HEADING );
        $doc->add_sub( $key, $AAPP::Amend::REFRESHES_HEADING ) if ( $which // '' ) eq 'refreshes';
        return $key;
    }
    my ($key) = grep { $doc->sub_block( $_, ( AAPP::Doc::heading($AAPP::Amend::AMENDS_HEADING) )[1] ) } $doc->sections();
    return $key if defined $key;
    return $doc->add_sub( 'Blast Radius', $AAPP::Amend::AMENDS_HEADING ) ? 'Blast Radius' : undef;
}

# Usage     : my ( $rc, $message ) = ledger_ensure($ledger_file, ['amends'])
# Purpose   : A ledger has its sections (see _ledger_ready); nothing changes when they are there.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub ledger_ensure
{
    my ( $lf, $which ) = @_;
    my $name = File::Basename::basename($lf);
    return ( RETURN_ERROR, "No ledger file $lf." ) if !-f $lf;
    my ( $b_rc, $before ) = AAPP::Doc::Head->plan_read($lf);
    if ( $b_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $before );
    }
    my $text = $before->text();
    if ( !defined _ledger_ready( $before, $which ) ) {
        return ( RETURN_ERROR, "$name has no place for its ledger sections." );
    }
    if ( $before->text() eq $text ) {
        return ( RETURN_OK, '' );
    }
    my $ready;
    my ( $rc, $why ) = plan_edit( $lf, sub { my ($doc) = @_; my $t = $doc->text(); $ready = _ledger_ready( $doc, $which ); return defined $ready && $doc->text() ne $t } );
    return ( RETURN_ERROR, $why ) if $rc != RETURN_OK;
    return defined $ready ? ( RETURN_OK, '' ) : ( RETURN_ERROR, "$name has no place for its ledger sections." );
}

# Usage     : my ( $rc, $message ) = ledger_append($ledger_file, 'requests' | 'decisions' | 'refreshes' | 'amends', $line)
# Purpose   : Adds a line at the end of a ledger section, the section made first when missing.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub ledger_append
{
    my ( $lf, $which, $line ) = @_;
    my %h3 = (
        requests  => $AAPP::Amend::REQUESTS_HEADING,
        decisions => $AAPP::Amend::DECISIONS_HEADING,
        refreshes => $AAPP::Amend::REFRESHES_HEADING,
        amends    => $AAPP::Amend::AMENDS_HEADING
    );
    my $ok;
    my ( $rc, $why ) = plan_edit(
        $lf,
        sub {
            my ($doc) = @_;
            my $key = _ledger_ready( $doc, $which ) // return 0;
            $ok = $doc->sub_append( $key, ( AAPP::Doc::heading( $h3{$which} ) )[1], $line );
            return $ok;
        }
    );
    return ( RETURN_ERROR, $why ) if $rc != RETURN_OK;
    return $ok ? ( RETURN_OK, '' ) : ( RETURN_ERROR, "Cannot add the line to the $which of " . File::Basename::basename($lf) . '.' );
}

# Usage     : my $name = ledger_lock($ledger_file)
# Purpose   : The lock (AAPP::Paths::lock_acquire) that keeps a ledger's numbering and its commit together.
# Returns   : The lock's name.
sub ledger_lock
{
    my ($lf) = @_;
    return 'amend/' . File::Basename::basename( $lf, '.md' );
}

# Usage     : my $n = ledger_next($ledger_file, 'R' | 'D' | 'U' | 'DEV' | 'C')
# Purpose   : The next number of a ledger's requests, decisions, refresh lines, deviations or corrections
#             (an archived plan's C lines, counted in that one file).
# Returns   : The number.
sub ledger_next
{
    my ( $lf, $kind ) = @_;
    my $doc = AAPP::Doc::Head->plan_doc($lf);
    my @nums = $kind eq 'R' ? map { $_->{n} } AAPP::Amend::requests($doc)
        : $kind eq 'D' ? map { $_->{k} } AAPP::Amend::decisions($doc)
        : $kind eq 'U' ? map { $_->{n} } AAPP::Amend::refreshes($doc)
        : $kind eq 'C' ? map { $_->{n} } AAPP::Amend::corrections($doc)
        :                map { $_->{n} } AAPP::Amend::deviations($doc);
    my ($max) = sort { $b <=> $a } @nums;
    return ( $max // 0 ) + 1;
}

# Usage     : my ( $rc, $message ) = request_set_state($ledger_file, 125, 'committed')
# Purpose   : Rewrites R<n>'s state, the text after its last ' — '.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message) (also when R<n> is not in the ledger).
sub request_set_state
{
    my ( $lf, $n, $state ) = @_;
    my $name = File::Basename::basename($lf);
    my ($r) = grep { $_->{n} == $n } AAPP::Amend::requests( AAPP::Doc::Head->plan_doc($lf) );
    if ( !defined $r ) {
        return ( RETURN_ERROR, "R$n is not in $name." );
    }
    my $new = substr( $r->{line}, 0, rindex( $r->{line}, ' — ' ) ) . " — $state";
    my $ok;
    my ( $rc, $why ) = plan_edit( $lf, sub { $ok = $_[0]->replace_line( $r->{line}, $new ) } );
    return ( RETURN_ERROR, $why ) if $rc != RETURN_OK;
    return $ok ? ( RETURN_OK, '' ) : ( RETURN_ERROR, "R$n could not be set $state in $name." );
}

# Usage     : my ( $rc, $message ) = refresh_close($group_file, 1, 2)
# Purpose   : Sets refresh lines of a group's ledger 'refreshed', by their numbers.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message) when one is not there.
sub refresh_close
{
    my ( $gf, @ns ) = @_;
    my %line = map { ( $_->{n} => $_ ) } AAPP::Amend::refreshes( AAPP::Doc::Head->plan_doc($gf) );
    foreach my $n (@ns) {
        my $u = $line{$n} // return ( RETURN_ERROR, "U$n is not in " . File::Basename::basename($gf) . '.' );
        my $new = AAPP::Doc::Ledger::refresh_render( { %{$u}, state => 'refreshed' } );
        my $ok;
        my ( $rc, $why ) = plan_edit( $gf, sub { $ok = $_[0]->replace_line( $u->{line}, $new ) } );
        return ( RETURN_ERROR, $why ) if $rc != RETURN_OK;
        return ( RETURN_ERROR, "U$n could not be closed in " . File::Basename::basename($gf) . '.' ) if !$ok;
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = target_line_add($plan_file,'- [x] `a.pm` -> R3 (by P-12)')
# Purpose   : Adds a line to §4's '### 📂 Target Files', after its last entry.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message) (also when the plan has no such list).
sub target_line_add
{
    my ( $pf, $entry ) = @_;
    my $ok;
    my ( $rc, $why ) = plan_edit( $pf, sub { $ok = $_[0]->sub_append( 'Blast Radius', 'Target Files', $entry ) } );
    return ( RETURN_ERROR, $why ) if $rc != RETURN_OK;
    return $ok ? ( RETURN_OK, '' ) : ( RETURN_ERROR, File::Basename::basename($pf) . ' has no Target Files list.' );
}

# Usage     : my ( $rc, $message ) = record_in_owner($requester_file, $r, $sha, $ledger_file)
# Purpose   : The requester's record of a landed amendment (its owner): '- [x] `<path>` -> R<n> (by
#             <requester>)' in its Target Files, and, when its ledger is another plan's, '- R<n> <date> ·
#             `<path>` · <summary> (by <requester>, landed `<sha>`)' under its '### Amendments' (its own
#             request line, closed landed, is the record otherwise). An archived requester is written the same way.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub record_in_owner
{
    my ( $of, $r, $sha, $lf ) = @_;
    my ( $t_rc, $t_why ) = target_line_add( $of, "- [x] `$r->{path}` -> R$r->{n} (by $r->{requester})" );
    if ( $t_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $t_why );
    }
    if ( defined $lf && same_file( $of, $lf ) ) {
        return ( RETURN_OK, '' );
    }
    return ledger_append( $of, 'amends', "- R$r->{n} " . today() . " · `$r->{path}` · $r->{summary} (by $r->{requester}, landed `$sha`)" );
}

# Usage     : my $rel = drop_land_now($ledger_file, 73)
# Purpose   : Removes R<n>'s 'land now' amendment mini plan: its worktree and branch, and its file.
# Returns   : The mini plan's path in the plans worktree when there was one, else undef.
sub drop_land_now
{
    my ( $lf, $n ) = @_;
    require AAPP::MiniPlan;
    my $m  = AAPP::MiniPlan::amendment( id_of($lf), $n );
    my $mp = AAPP::State::plans_root() . "/$m->{file_rel}";
    if ( !-f $mp ) {
        return;
    }
    my ( $wt, $mbr ) = worktree_abs($mp);
    AAPP::MiniPlan::drop_worktree( $wt, $mbr ) if defined $wt;
    my ( $r_rc, $r_why ) = plan_remove($mp);
    AAPP::Logger::print_msg( $r_rc, $r_why, 1 ) if $r_rc != RETURN_OK;
    return $m->{file_rel};
}

# Usage     : my ($rc, @rels) = close_requests($plan_file, 'P-12', 'done' | 'abort', $squash_sha, $branch)
# Purpose   : Closes the file and heading requests a plan made, as its done or abort ends them: landed ones
#             stay landed; pending ones are withdrawn; approved ones unused (withdrawn at abort), their
#             'land now' mini plan removed; at done a committed one is found by its 'Amendment: R<n>'
#             trailer on $branch since the plan's Base (or is $squash_sha) and recorded in the plan itself,
#             its requester.
# Returns   : (RETURN_OK, the plans paths changed besides $plan_file), or (RETURN_FAIL, message).
sub close_requests
{
    my ( $pf, $pid, $how, $sq, $br ) = @_;
    my $doc = AAPP::Doc::Head->plan_doc($pf);
    my $lf  = AAPP::Amend::ledger_file($doc);
    if ( !defined $lf ) {
        return (RETURN_OK);
    }
    my $plans  = AAPP::State::plans_root();
    my $ledger = same_file( $lf, $pf ) ? $doc : AAPP::Doc::Head->plan_doc($lf);
    my %rels;
    foreach my $r ( grep { $_->{requester} eq $pid && ( $_->{path} ne '' || $_->{heading} ne '' ) } AAPP::Amend::requests($ledger) ) {
        my $st = $r->{state};
        my $new;
        if ( $st =~ /^landed\b/ ) {
            $new = "closed · $st";
        } elsif ( $st eq 'pending' ) {
            $new = 'closed · withdrawn';
        } elsif ( $st =~ /^approved\b/ ) {
            $new = $how eq 'abort' ? 'closed · withdrawn' : 'closed · unused';
            if ( $r->{land_now} ) {
                my $rel = drop_land_now( $lf, $r->{n} );
                $rels{$rel} = 1 if defined $rel;
            }
        } elsif ( $st eq 'committed' && $how eq 'abort' ) {
            $new = 'closed · withdrawn';
        } elsif ( $st eq 'committed' ) {
            my $sha = $sq // '';
            if ( $sha eq '' ) {
                my $base  = ( $doc->base() )[0];
                my $range = defined $base && ( AAPP::Git::Refs::rev("$base^{commit}") )[0] == RETURN_OK ? "$base..$br" : $br;
                my ( undef, $found ) = AAPP::Git::History::log_lines( { range => $range, format => '%h', grep => "^Amendment: R$r->{n}\$" } );
                $sha = $found->[0];
            }
            if ( ( $sha // '' ) eq '' ) {
                return ( RETURN_FAIL, "R$r->{n} is committed, but no commit with 'Amendment: R$r->{n}' is on '$br'." );
            }
            my ( $o_rc, $o_why ) = record_in_owner( $pf, $r, $sha, $lf );
            if ( $o_rc != RETURN_OK ) {
                return ( RETURN_FAIL, "$o_why\nR$r->{n} could not be recorded in its requester $pid." );
            }
            $new = "closed · landed `$sha`";
        } else {
            next;
        }
        my ( $s_rc, $s_why ) = request_set_state( $lf, $r->{n}, $new );
        if ( $s_rc != RETURN_OK ) {
            return ( RETURN_FAIL, "$s_why\nR$r->{n} could not be closed in " . File::Basename::basename($lf) . '.' );
        }
        $rels{ File::Spec->abs2rel( $lf, $plans ) } = 1 if !same_file( $lf, $pf );
    }
    return ( RETURN_OK, sort keys %rels );
}

# Usage     : if ( member_recorded($group_file) ) { ... }
# Purpose   : Whether adding a member writes the group's R line: 'strict' governance and the group in
#             development.
# Returns   : 1 or 0.
sub member_recorded
{
    my ($gf) = @_;
    require AAPP::Governance;
    return AAPP::Governance::governance_mode() eq 'strict' && AAPP::Implemented::holds_targets($gf) ? 1 : 0;
}

# Usage     : my ($rc, $message) = member_desc_check($text)
# Purpose   : A member's §3 description, in every mode: given, one line, without ' — '. Prints nothing.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub member_desc_check
{
    my ($text) = @_;
    if ( !defined $text || $text =~ /^\s*$/ ) {
        return ( RETURN_FAIL, "A member's description is required: one line, its text in '## 3. Members & Order'." );
    }
    if ( $text =~ /[\n\r]/ || $text =~ / — / ) {
        return ( RETURN_FAIL, "A member's description is one line without ' — '." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $n) = member_record($group_file, 'P-12', $title, $text)
# Purpose   : A plan added to a group in development under 'strict' governance (P-130): the addition
#             passes verify_amendment and the group's ledger gains
#             '- **R<n>** <date> · <group> · — · new member <id> (<title>): <text> — applied'. Under any
#             other mode, or for a group not started, nothing is written.
# Returns   : (RETURN_OK, R number or undef), or (RETURN_FAIL, message).
sub member_record
{
    my ( $gf, $pid, $title, $text ) = @_;
    if ( !member_recorded($gf) ) {
        return ( RETURN_OK, undef );
    }
    my $gid = id_of($gf);
    my $n   = ledger_next( $gf, 'R' );
    my ( $g_rc, $g_why ) = AAPP::Governance::check_gate( 'verify_amendment', $gid, $gf, decision_num => $n, token => 'join', heading => '' );
    if ( $g_rc != RETURN_OK ) {
        return ( RETURN_FAIL, "$g_why Adding $pid to $gid: nothing changed." );
    }
    my $line = "- **R$n** " . today() . " · $gid · — · new member $pid ($title): " . ( $text =~ s/^\s+|\s+$//gr ) . ' — applied';
    my ( $a_rc, $a_why ) = ledger_append( $gf, 'requests', $line );
    if ( $a_rc != RETURN_OK ) {
        return ( RETURN_FAIL, "$a_why\nCould not write ${gid}'s Amendments Ledger." );
    }
    return ( RETURN_OK, $n );
}

# Usage     : freed_notice(@paths)
# Purpose   : After a done, an abort or a landing frees Target Files entries: for each requested file they
#             cover that is no longer held, the pending request with the lowest R number, in any open
#             ledger, is named as approvable.
# Returns   : 1.
sub freed_notice
{
    my (@paths) = @_;
    my %seen;
    foreach my $path ( grep { $_ ne '' && !$seen{$_}++ } @paths ) {
        foreach my $ledger ( AAPP::Amend::open_ledgers() ) {
            my @waiting = sort { $a->{n} <=> $b->{n} } grep { $_->{state} eq 'pending' && AAPP::Paths::patterns_overlap( $_->{path}, $path ) } AAPP::Amend::requests($ledger);
            foreach my $w (@waiting) {
                next if $seen{"request $w->{path}"}++ || AAPP::Amend::claims_for_path( $w->{path} );
                my $id = id_of( $ledger->{file} );
                AAPP::Logger::print_msg( RETURN_OK, "`$w->{path}` is free: R$w->{n} ($w->{requester}) can be approved now: aapp amend approve $id $w->{n}", 1 );
            }
        }
    }
    return 1;
}

# Usage     : my @lines = open_requests($ledger_file)
# Purpose   : The requests still open: pending, approved, or committed and not landed.
# Returns   : List of request lines.
sub open_requests
{
    my ($lf) = @_;
    return map { $_->{line} } grep { $_->{state} eq 'pending' || $_->{state} eq 'committed' || $_->{state} =~ /^approved\b/ } AAPP::Amend::requests( AAPP::Doc::Head->plan_doc($lf) );
}

# Usage     : my ( $rc, $message ) = set_member($group_file, 'P-12', 'remove')
# Purpose   : Takes a plan off the group: its line off '## 3. Members & Order' and its entry off
#             '* **Members:**' (AAPP::Doc::Group). A plan enters a group only through 'aapp group add'.
# Returns   : plan_edit's (rc, message); (RETURN_ERROR, message) for any other $how.
sub set_member
{
    my ( $gf, $id, $how ) = @_;
    if ( ( $how // '' ) ne 'remove' ) {
        return ( RETURN_ERROR, "set_member does not know '" . ( $how // '' ) . "'." );
    }
    return plan_edit(
        $gf,
        sub {
            my ($doc) = @_;
            if ( ( $doc->remove_member($id) )[0] == RETURN_OK ) {
                return 1;
            }
            my @list = grep { $_ ne $id } $doc->header_members();
            return $doc->set_header( 'Members', @list ? join( ', ', @list ) : 'none' );
        }
    );
}

# Usage     : my @files = current_files()
# Purpose   : The plan files in current/ (ledgers '000-*' left out), in plan number order.
# Returns   : List of paths.
sub current_files
{
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans ) {
        return ();
    }
    my @files = AAPP::Util::plan_sort( grep { File::Basename::basename($_) !~ /^000-/ } glob("$plans/current/*.md") );
    return @files;
}

# Usage     : if ( same_file($a, $b) ) { ... }
# Purpose   : Whether two paths name the same plan file (one may run through a worktree's .plans link).
# Returns   : 1 or 0.
sub same_file
{
    my ( $x, $y ) = @_;
    return File::Basename::basename($x) eq File::Basename::basename($y) && File::Basename::basename( File::Basename::dirname($x) ) eq File::Basename::basename( File::Basename::dirname($y) )
        ? 1
        : 0;
}

# ------------------------------------------------------------------------------
# Ledgers the plan words change
# ------------------------------------------------------------------------------

# Usage     : my $count = ledger_relink('current/P1-x.md', 'done/P1-x.md')
# Purpose   : Rewrites '](<old>)' to '](<new>)' in the active rows' Target Plan / Fix cell and in the
#             work queue's lines.
# Returns   : The number of links rewritten; undef when a file cannot be written.
sub ledger_relink
{
    my ( $old, $new ) = @_;
    my ( $o, $n ) = ( "]($old)", "]($new)" );
    my $count = 0;
    require AAPP::Issue;
    foreach my $issue ( AAPP::Issue::ledger_issues( AAPP::Paths::issues_ledger() ) ) {
        my $c = () = $issue->{link} =~ /\Q$o\E/g;
        if ( !$c ) {
            next;
        }
        my ($rc) = AAPP::Issue::ledger_set_cell( $issue->{id}, 'link', _replace_all( $issue->{link}, $o, $n ) );
        return if $rc != RETURN_OK;
        $count += $c;
    }
    my $file = AAPP::Paths::issues_queue();
    if ( defined $file && -f $file ) {
        my $hit    = 0;
        my $change = sub {
            my ($line) = @_;
            my $c = () = $line =~ /\Q$o\E/g;
            $hit += $c;
            return $c ? _replace_all( $line, $o, $n ) : $line;
        };
        my ($rc) = AAPP::Issue::rewrite_files( $change, $file );
        return if $rc != RETURN_OK;
        $count += $hit;
    }
    return $count;
}

# ------------------------------------------------------------------------------
# Plan text edits: the owner check, the refine hooks and the one commit of each edit
# ------------------------------------------------------------------------------

# Usage     : my ( $rc, $message ) = owner_check($plan_file, 'P-12')
# Purpose   : A plan in development, or a group plan in development, is changed only from its
#             owning checkout: its recorded worktree, else the checkout whose buffer holds it; for a
#             group plan, a checkout bound to the group or one of its members. Unstarted members
#             of an in-development group may be refined from any checkout.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message saying what to do instead).
sub owner_check
{
    my ( $pf, $pid ) = @_;
    my $here  = Cwd::abs_path( AAPP::Paths::resolve()->{root} // '.' ) // '';
    my $bound = buffer_value( AAPP::State::active_buffer_file() );
    my ( $grp, $gf ) = ( '', undef );
    my $doc = AAPP::Doc::Head->plan_doc($pf);
    if ( ( $doc->type() // '' ) eq 'group' ) {
        ( $grp, $gf ) = ( $pid, $pf );
    } else {
        $grp = $doc->header('Group') // '';
        if ( $grp ne '' ) {
            my ( $g_rc, $g_file ) = plan_file( $grp, 'refine' );
            $gf = $g_file if $g_rc == RETURN_OK;
        }
    }
    my $owner;
    my $slug = $doc->status_slug() // '';
    if ( AAPP::Implemented::holds_targets($slug) && !( defined $gf && same_file( $gf, $pf ) ) ) {
        my ( $wt, undef, $rel ) = worktree_abs($pf);
        if ( defined $wt ) {
            if ( $here eq ( Cwd::abs_path($wt) // '' ) ) {
                return ( RETURN_OK, '' );
            }
            $owner = "its worktree $rel";
        } else {
            if ( $bound eq $pid ) {
                return ( RETURN_OK, '' );
            }
            $owner = "the checkout whose active plan is $pid";
        }
    } elsif ( defined $gf && same_file( $gf, $pf ) && AAPP::Implemented::holds_targets($slug) ) {
        if ( $bound ne '' && ( $bound eq $grp || grep { $_ eq $bound } $doc->header_members() ) ) {
            return ( RETURN_OK, '' );
        }
        $owner = "a checkout bound to a plan of group $grp (a member's worktree, or 'aapp plan active $grp')";
    } else {
        return ( RETURN_OK, '' );
    }
    return ( RETURN_FAIL,
        "$pid is in development; only $owner amends it.\n   Do not change it from here: tell the developer, log what you found ('aapp issue log'), or add a line to pickup.md ('aapp pickup commit')." );
}

# Usage     : my ( $rc, $message ) = check_subject($subject, $msg)
# Purpose   : A plan edit's message is one line, and the commit subject it makes fits aapp.subjectMaxLen.
# Returns   : (RETURN_OK, ''), or (rc, message).
sub check_subject
{
    my ( $subject, $msg ) = @_;
    if ( $msg =~ /[\n\r]/ ) {
        return ( RETURN_FAIL, 'The message must be a single line (it becomes the commit subject).' );
    }
    my ( $rc, $max ) = AAPP::Config::subject_max_len();
    if ( $rc != RETURN_OK ) {
        return ( $rc, $max );
    }
    if ( length($subject) > $max ) {
        return ( RETURN_FAIL,
            'Commit subject is ' . length($subject) . " characters; the limit is $max (aapp.subjectMaxLen).\n   Shorten the message by " . ( length($subject) - $max ) . " characters: \"$msg\"" );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = edit_event('pre-refine', \%edit, \@files, $commit)
# Purpose   : The pre-refine (gate), on-refine (in the transaction) and post-refine (observer) hooks of a
#             plan edit; %edit names its kind, plan and arguments, and the R-line a strict-mode join wrote
#             (r_num, why). One payload for every kind: plan_id, kind, args, files, r_num, why ('' when
#             none), and commit for post-refine.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message) when a gate or an in-transaction hook refused.
sub edit_event
{
    my ( $ev, $edit, $files, $commit ) = @_;
    my $r_num = defined $edit->{r_num} && $edit->{r_num} ne '' ? "R$edit->{r_num}" : '';
    my @pairs = ( command => '"plan"', event => '"refine"', plan_id => AAPP::JSON::json_str( $edit->{pid} ), kind => AAPP::JSON::json_str( $edit->{kind} ),
        args => hook_list( @{ $edit->{args} } ), files => hook_list( @{ $files // [] } ), r_num => AAPP::JSON::json_str($r_num),
        why => AAPP::JSON::json_str( $r_num ne '' ? $edit->{why} // '' : '' ) );
    push @pairs, commit => AAPP::JSON::json_str( $commit // '' ) if $ev eq 'post-refine';
    my $rc = hook( $ev, hook_data(@pairs) );
    if ( $ev eq 'post-refine' || $rc == RETURN_OK ) {
        return ( RETURN_OK, '' );
    }
    return ( RETURN_FAIL, "The $ev hook refused; nothing committed." );
}

# Usage     : my ($rc, $sha) = edit_commit($subject, \%edit, @paths)
# Purpose   : The plans commit of a plan edit, between on-refine and post-refine, with its event;
#             $edit->{approved} (aapp plan commit) lets the plan's checked hand edits through the gate.
# Returns   : (RETURN_OK, short sha), or (rc, message).
sub edit_commit
{
    my ( $subject, $edit, @paths ) = @_;
    my ( $e_rc, $e_why ) = edit_event( 'on-refine', $edit, \@paths );
    if ( $e_rc != RETURN_OK ) {
        return ( $e_rc, $e_why );
    }
    require AAPP::CommitEngine;
    my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( $subject, { approved => $edit->{approved} ? 1 : 0 }, @paths );
    if ( $c_rc != RETURN_OK ) {
        return ( $c_rc, $c_why );
    }
    my $sha = short_sha( 'HEAD', AAPP::State::plans_root() ) // '';
    edit_event( 'post-refine', $edit, \@paths, $sha );
    AAPP::Logger::log_event( 'refine', 'refine', { target => 'plan', id => $edit->{pid}, subaction => $edit->{sub} // $edit->{kind}, file => $paths[0] } );
    return ( RETURN_OK, $sha );
}

# ------------------------------------------------------------------------------
# The plans queue (.plans/plans_road_map.md): the person's order of plans, written by verbs only.
# ------------------------------------------------------------------------------

our $QUEUE_FILE = AAPP::Paths::ledger_rel('plans_queue');

# The queue's section of open corrections to archived plans, apart from '## 📋 Queued' (P-208).
our $CORRECTIONS_HEADING = '## 🔧 Corrections';

# Usage     : my @entries = queue_entries()
# Purpose   : The queued plans in board order, through AAPP::Ledger::PlanQueue.
# Returns   : List of hash refs { id, title, date, line, level }; empty when there is no queue.
sub queue_entries
{
    my $file = AAPP::Paths::plans_queue( AAPP::State::plans_root() );
    return defined $file ? AAPP::Ledger::PlanQueue::entries($file) : ();
}

# Usage     : my ( $rc, $message ) = queue_set({ id, title, date }, 'normal')
#             my ( $rc, $message ) = queue_set({ id, title, date }, before => 'P-14')
# Purpose   : Puts a plan at the end of a level, or just before another queued plan, through
#             AAPP::Ledger::PlanQueue::set; the queue exists.
# Returns   : What AAPP::Ledger::PlanQueue::set returns.
sub queue_set
{
    my ( $entry, @where ) = @_;
    return AAPP::Ledger::PlanQueue::set( AAPP::Paths::plans_queue( AAPP::State::plans_root() ), $entry, @where );
}

# Usage     : my $changed = queue_prune('P-12')
# Purpose   : Takes a plan's line off the queue (done and abort do, in their own commit).
# Returns   : 1 when the queue changed, 0 otherwise (also without a queue).
sub queue_prune
{
    my ($pid) = @_;
    my $file = AAPP::Paths::plans_queue( AAPP::State::plans_root() );
    if ( !defined $file ) {
        return 0;
    }
    my ( $rc, undef, $changed ) = AAPP::Ledger::PlanQueue::prune( $file, $pid );
    return $rc == RETURN_OK && $changed ? 1 : 0;
}

# Usage     : my @open = corrections()
# Purpose   : The open corrections to archived plans: the lines of the queue's '## 🔧 Corrections'
#             section, '- `P-152` C1 · by `P-210`' (by '—' for one made ad hoc). The one reader.
# Returns   : List of hash refs (plan_id, correction, by); empty without the section or a queue.
sub corrections
{
    my $file = AAPP::Paths::plans_queue( AAPP::State::plans_root() );
    my ( $in, @out );
    foreach my $line ( @{ defined $file ? read_lines($file) // [] : [] } ) {
        if ( $line =~ /^## / ) {
            $in = $line eq $CORRECTIONS_HEADING ? 1 : 0;
            next;
        }
        if ( $in && $line =~ /^- `(P-[0-9]+)` C([0-9]+) · by (?:`(P-[0-9]+)`|(—))\z/ ) {
            push @out, { plan_id => $1, correction => $2 + 0, by => $3 // $4 };
        }
    }
    return @out;
}

# Usage     : my $rc = correction_set(@corrections)
# Purpose   : Rewrites the queue's '## 🔧 Corrections' section with the corrections given (as corrections
#             returns them), the section added at the end when missing. The one writer; the queue exists.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub correction_set
{
    my (@open) = @_;
    my $file = AAPP::Paths::plans_queue( AAPP::State::plans_root() );
    if ( !defined $file || !-f $file ) {
        return RETURN_ERROR;
    }
    my @body = ( $CORRECTIONS_HEADING, map { "- `$_->{plan_id}` C$_->{correction} · by " . ( $_->{by} eq '—' ? '—' : "`$_->{by}`" ) } @open );
    my $change = sub {
        my ($lines) = @_;
        my ( @out, $in, $done );
        foreach my $line ( @{$lines} ) {
            if ( !$done && $line eq $CORRECTIONS_HEADING ) {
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
        push @out, '', @body if !$done;
        return \@out;
    };
    require AAPP::Ledger;
    my ($rc) = eval { AAPP::Ledger::rewrite( $file, $change ) };
    return defined $rc && $rc == RETURN_OK ? RETURN_OK : RETURN_ERROR;
}

# ------------------------------------------------------------------------------
# Conflict analysis: which plans can run at the same time. Two Target Files collide when one path can
# match both; shared docs never collide.
# ------------------------------------------------------------------------------

# Usage     : my @paths = targets($plan_file, 'code' | 'shared')
# Purpose   : The plan's Target Files that are not shared docs, or those that are.
# Returns   : List of paths.
sub targets
{
    my ( $pf, $kind ) = @_;
    my @out;
    foreach my $t ( AAPP::Doc::Targets::paths( AAPP::Doc::Head->plan_doc($pf), 'targets' ) ) {
        my $shared = AAPP::Paths::is_shared_doc($t);
        push @out, $t if ( $kind eq 'shared' ) == ( $shared ? 1 : 0 );
    }
    return @out;
}

# Usage     : my @paths = compare_targets($plan_a, $plan_b)
# Purpose   : Where the plans' non-shared Target Files overlap, each named by AAPP::Paths::overlap_name.
# Returns   : Sorted list; empty when the plans are disjoint.
sub compare_targets
{
    my ( $pa, $pb ) = @_;
    my @theirs = targets( $pb, 'code' );
    my %both;
    foreach my $mine ( targets( $pa, 'code' ) ) {
        $both{$_} = 1 foreach grep {defined} map { AAPP::Paths::overlap_name( $mine, $_ ) } @theirs;
    }
    my @both = sort keys %both;
    return @both;
}

# Usage     : my @files = member_files($group_file)
# Purpose   : The group's members still in current/.
# Returns   : List of paths.
sub member_files
{
    my ($gf) = @_;
    my @out;
    foreach my $m ( AAPP::Doc::Group->group_doc($gf)->header_members() ) {
        my $num = $m =~ s/^P-//r;
        push @out, sort glob( AAPP::State::plans_root() . "/current/P$num-*.md" );
    }
    return @out;
}

# Usage     : my @files = inflight([$except])
# Purpose   : Every plan in current/ in ⚡ In Development (mini plans included).
# Returns   : List of paths.
sub inflight
{
    my ($except) = @_;
    return grep { ( !defined $except || !same_file( $_, $except ) ) && AAPP::Doc::Head->plan_doc($_)->in_flight() } current_files();
}

# Usage     : my $state = conflict_state($plan_file)
# Purpose   : 'done' for an archived plan or one whose Status is named Done, else its status slug.
# Returns   : The slug, or ''.
sub conflict_state
{
    my ($pf) = @_;
    my $doc = AAPP::Doc::Head->plan_doc($pf);
    if ( $pf =~ m{/done/} || ( ( $doc->header('Status') // '' ) =~ s/^[^A-Za-z]*//r ) eq 'Done' ) {
        return 'done';
    }
    return $doc->status_slug() // '';
}

# Usage     : my @waves = waves($group_file)
# Purpose   : The group's pending members in waves: each wave pairwise disjoint, wave 1 also disjoint
#             from every ⚡ plan; members placed in listed order into the first wave they fit.
# Returns   : (\@inflight, \@waves, \@held): waves of plan files; held entries [id, wave, target, other id].
sub waves
{
    my ($gf) = @_;
    my @fly = inflight($gf);
    my @pending = grep { my $s = conflict_state($_); $s ne 'done' && !AAPP::Implemented::holds_targets($s) } member_files($gf);
    my ( @waves, @held );
    foreach my $m (@pending) {
        my ( $w, $why ) = ( 0, undef );
        while (1) {
            my @against = ( $w == 0 ? @fly : (), @{ $waves[$w] // [] } );
            my $hit;
            foreach my $o (@against) {
                my @col = compare_targets( $m, $o );
                if (@col) {
                    $why //= [ $col[0], id_of($o) ];
                    $hit = 1;
                    last;
                }
            }
            if ( !$hit ) {
                push @{ $waves[$w] }, $m;
                push @held, [ id_of($m), $w + 1, @{$why} ] if defined $why;
                last;
            }
            $w++;
        }
    }
    return ( \@fly, \@waves, \@held );
}

# ------------------------------------------------------------------------------
# Hook payloads
# ------------------------------------------------------------------------------

# Usage     : my $json = hook_data(plan_id => AAPP::JSON::json_str('P-1'), ...)
# Purpose   : A hook's payload object, its members written '"key": value', in the order given; the
#             values are JSON already.
# Returns   : The JSON text.
sub hook_data
{
    my (@pairs) = @_;
    my @members;
    while ( @pairs >= 2 ) {
        my $key   = shift(@pairs);
        my $value = shift(@pairs);
        push @members, AAPP::JSON::json_str($key) . ": $value";
    }
    return '{' . join( ', ', @members ) . '}';
}

# Usage     : my $json = hook_list(@texts)
# Purpose   : A list of strings for a hook's payload.
# Returns   : The JSON text ('["a", "b"]').
sub hook_list
{
    my (@texts) = @_;
    return '[' . join( ', ', map { AAPP::JSON::json_str($_) } @texts ) . ']';
}

# Usage     : my $data = pre_done_data(plan_id => $id, plan_file => $pf, type => $type,
#                 commit_hash => $sha, commits => \@shas, worktree => $wt, files => \@files, dir => $dir
#                 [, integrate => $mode ])
# Purpose   : Builds the pre-done (and on-done) hook payload with type ('plan'|'group'|'miniplan'|'amendment'|
#             'correction'), changed files (derived from commits when files is empty) and, given, integrate.
# Returns   : JSON object string.
sub pre_done_data
{
    my (%o) = @_;
    my @files = @{ $o{files} // [] };
    if ( !@files && @{ $o{commits} // [] } ) {
        my %seen;
        foreach my $sha ( @{ $o{commits} } ) {
            my ( $rc, $out ) = AAPP::Git::run_git( { dir => $o{dir} }, 'diff-tree', '--root', '--no-commit-id', '--name-only', '-r', '-z', $sha );
            if ( $rc == 0 ) {
                $seen{$_} = 1 for AAPP::Git::Index::nul_list($out);
            }
        }
        @files = sort keys %seen;
    }
    return hook_data(
        plan_id     => AAPP::JSON::json_str( $o{plan_id} // '' ),
        plan_file   => AAPP::JSON::json_str( $o{plan_file} // '' ),
        type        => AAPP::JSON::json_str( $o{type} // 'plan' ),
        commit_hash => AAPP::JSON::json_str( $o{commit_hash} // '' ),
        commits     => hook_list( @{ $o{commits} // [] } ),
        worktree    => AAPP::JSON::json_str( $o{worktree} // '' ),
        files       => hook_list(@files),
        ( defined $o{integrate} ? ( integrate => AAPP::JSON::json_str( $o{integrate} ) ) : () ),
    );
}

# Usage     : my $rc = hook($event, $json)
# Purpose   : Dispatches a lifecycle hook.
# Returns   : RETURN_OK, or RETURN_FAIL when a gate or handler refused.
sub hook
{
    my ( $event, $json ) = @_;
    require AAPP::HookDispatcher;
    return AAPP::HookDispatcher::dispatch_hook( $event, $json ) == 0 ? RETURN_OK : RETURN_FAIL;
}

# Usage     : my $json = gate_data($plan_file, $plan_id)
# Purpose   : The payload of the pre-freeze, pre-start and on-start gates.
# Returns   : The JSON text.
sub gate_data
{
    my ( $pf, $pid, @extra ) = @_;
    return hook_data(
        plan_id      => AAPP::JSON::json_str($pid),
        plan_file    => AAPP::JSON::json_str($pf),
        target_files => hook_list( AAPP::Doc::Targets::paths( AAPP::Doc::Head->plan_doc($pf), 'targets' ) ),
        @extra
    );
}

# ------------------------------------------------------------------------------
# Plan worktrees: `start` and `freeze-start` create the plan's branch and worktree, all or nothing.
# ------------------------------------------------------------------------------

# Usage     : my ($rc, $wt) = wt_request('Start Refusal', $path, $branch)
# Purpose   : The 'worktree <path>' and 'branch <name>' a start was given (either may be undef); a plan
#             worktree is made when a path is given, aapp.planWorktrees is on, or the start runs in a
#             hosted companion folder, whose own branch carries no plan.
# Returns   : (RETURN_OK, {req_path, req_branch, mode}), or (RETURN_FAIL, message).
sub wt_request
{
    my ( $label, $path, $branch ) = @_;
    my %wt = ( req_path => $path // '', req_branch => $branch // '', mode => 0 );
    if ( $wt{req_path} ne '' || ( AAPP::Config::get('aapp.planWorktrees') // '' ) eq 'on' || in_hosted_companion() ) {
        $wt{mode} = 1;
    } elsif ( $wt{req_branch} ne '' ) {
        return ( RETURN_FAIL, "'branch' needs a plan worktree: set aapp.planWorktrees on, or add 'worktree <path>'." );
    }
    return ( RETURN_OK, \%wt );
}

# Usage     : if ( in_hosted_companion() ) { ... }
# Purpose   : Whether this checkout is a companion worktree a parent project hosts: a folder below
#             .workspace/companion/ of a parent this repository records (aapp.companionParent.<name>.path).
# Returns   : 1 or 0.
sub in_hosted_companion
{
    my $paths = AAPP::Paths::resolve();
    my $root  = $paths->{root} // '';
    if ( $root eq ( $paths->{primary_root} // '' ) ) {
        return 0;
    }
    my @parents = map { AAPP::Config::git_get_all($_) } AAPP::Config::keys_with_prefix('aapp.companionParent.');
    return ( grep { index( $root, "$_/.workspace/companion/" ) == 0 } @parents ) ? 1 : 0;
}

# Usage     : my ( $rc, $message ) = wt_prepare($plan_file, 'P-12', 'Start', $wt)
# Purpose   : The branch and path from aapp.planBranch / aapp.planWorktreePath (or the tokens), and the
#             base: a member's group feature branch, else the development branch, else the default
#             branch. Refuses an existing branch or path. Fills branch, path, base_name, base_ref, base_sha.
# Returns   : (RETURN_OK, ''), or (rc, message).
sub wt_prepare
{
    my ( $pf, $pid, $label, $wt ) = @_;
    my $prim = AAPP::Paths::resolve()->{primary_root};
    my $num  = $pid =~ s/^P-//r;
    my $slug = File::Basename::basename( $pf, '.md' ) =~ s/^P\Q$num\E-//r;
    my $repo = File::Basename::basename($prim);
    my $tpl_b = AAPP::Config::get('aapp.planBranch')       // DEFAULT_PLAN_BRANCH;
    my $tpl_p = AAPP::Config::get('aapp.planWorktreePath') // DEFAULT_PLAN_WORKTREE;
    $wt->{branch} = $wt->{req_branch} ne '' ? $wt->{req_branch} : render_template( $tpl_b, $pid, $slug, $repo );
    $wt->{path} = AAPP::Paths::abs_path( $wt->{req_path} ne '' ? $wt->{req_path} : render_template( $tpl_p, $pid, $slug, $repo ), $prim );
    my ( undef, $valid ) = AAPP::Git::Refs::valid_branch_name( $wt->{branch} );
    if ( !$valid ) {
        return ( RETURN_FAIL, "'$wt->{branch}' is not a valid branch name (aapp.planBranch or 'branch')." );
    }
    if ( ( AAPP::Git::Refs::ref_exists("refs/heads/$wt->{branch}") )[1] ) {
        return ( RETURN_FAIL, "Branch '$wt->{branch}' already exists; a plan worktree never reuses a branch." );
    }
    if ( -e $wt->{path} ) {
        return ( RETURN_FAIL, "Path '$wt->{path}' already exists; a plan worktree never reuses a path." );
    }
    my $grp  = AAPP::Doc::Head->plan_doc($pf)->header('Group') // '';
    my $base = '';
    if ( $grp ne '' ) {
        my ( $g_rc, $gf ) = plan_file( $grp, 'start' );
        if ( $g_rc != RETURN_OK ) {
            return ( $g_rc, $gf );
        }
        $base = AAPP::Doc::Group->group_doc($gf)->landing_branch() // '';
    } else {
        require AAPP::Issue;
        $base = AAPP::Issue::issue_dev_branch() // '';
    }
    $wt->{base_name} = $base;
    $wt->{base_ref}  = $base ne '' ? AAPP::State::branch_ref($base) : undef;
    if ( !defined $wt->{base_ref} ) {
        my $cands = AAPP::Config::get('aapp.devBranch') // 'develop dev development';
        return ( RETURN_FAIL, "No base branch: none of aapp.devBranch ($cands) exists, and no default branch (origin/HEAD, main, master)." );
    }
    $wt->{base_sha} = short_sha( $wt->{base_ref} );
    if ( !defined $wt->{base_sha} ) {
        return ( RETURN_FAIL, "Base branch '$base' does not resolve to a commit." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my $sha = short_sha('develop')
# Purpose   : A ref's abbreviated commit id.
# Returns   : The id, or undef when the ref does not resolve.
sub short_sha
{
    my ( $ref, $dir ) = @_;
    my ( $ok, $sha ) = AAPP::Git::Refs::short( $ref, { dir => $dir } );
    return $ok == RETURN_OK ? $sha : undef;
}

# Usage     : my $sha = full_sha('develop')
# Purpose   : A ref's full commit id.
# Returns   : The id, or undef when the ref does not resolve.
sub full_sha
{
    my ( $ref, $dir ) = @_;
    my ( $ok, $sha ) = AAPP::Git::Refs::rev( $ref, { dir => $dir } );
    return $ok == RETURN_OK ? $sha : undef;
}

# Usage     : if ( _ref_exists('refs/heads/develop') ) { ... }
# Purpose   : Whether a full ref exists (AAPP::Git::Refs::ref_exists, as a yes or no).
# Returns   : 1 or 0.
sub _ref_exists
{
    my ($ref) = @_;
    my ( undef, $yes ) = AAPP::Git::Refs::ref_exists($ref);
    return $yes;
}

# Usage     : foreach my $wt ( _worktrees() ) { ... }
# Purpose   : The repository's worktrees, as AAPP::Git::Worktree lists them.
# Returns   : List of hash refs { path, head, branch, kind }.
sub _worktrees
{
    require AAPP::Git::Worktree;
    my ( undef, $list ) = AAPP::Git::Worktree::worktree_list();
    return @{$list};
}

# Usage     : if ( _is_ancestor($branch, $target) ) { ... }
# Purpose   : Whether the first commit is in the second's history (a missing ref counts as no).
# Returns   : 1 or 0.
sub _is_ancestor
{
    my ( $ancestor, $commit ) = @_;
    my ( undef, $yes ) = AAPP::Git::History::is_ancestor( $ancestor, $commit );
    return $yes;
}

# Usage     : my ( $rc, $message ) = wt_create('P-12', 'Start', $wt)
# Purpose   : The worktree (no upstream), the kit links, and the plan bound in its buffer.
# Returns   : (RETURN_OK, ''), or (rc, message).
sub wt_create
{
    my ( $pid, $label, $wt ) = @_;
    my ($added) = AAPP::Git::Worktree::worktree_add( $wt->{path}, $wt->{branch}, { base => $wt->{base_ref} } );
    if ( $added != RETURN_OK ) {
        return ( RETURN_FAIL, "git worktree add failed for '$wt->{path}': " . AAPP::Git::last_error() );
    }
    $wt->{created} = 1;
    my ( $l_rc, $l_why ) = link_kit( $wt->{path}, $label, $wt->{base_name} );
    if ( $l_rc != RETURN_OK ) {
        return ( $l_rc, $l_why );
    }
    my $buf = buffer_of( $wt->{path} );
    if ( !defined $buf || write_active_buffer( $pid, $buf ) != RETURN_OK ) {
        return ( RETURN_ERROR, "Cannot bind $pid in the active-plan buffer of '$wt->{path}'." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my $rc = wt_locate('P-12', $wt)
# Purpose   : Reads back where the plan's worktree is after on-start (a hook may move or rename it).
# Returns   : RETURN_OK with path and branch set; RETURN_FAIL when no worktree holds the plan.
sub wt_locate
{
    my ( $pid, $wt ) = @_;
    my $holder = holding_worktree($pid);
    if ( !defined $holder ) {
        return RETURN_FAIL;
    }
    my ($entry) = grep { $_->{path} eq $holder && $_->{branch} ne '' } _worktrees();
    if ( !defined $entry ) {
        return RETURN_FAIL;
    }
    ( $wt->{path}, $wt->{branch} ) = ( $holder, $entry->{branch} );
    return RETURN_OK;
}

# Usage     : return wt_fail('Start', 'an on-start hook refused', $wt, $why)
# Purpose   : Removes what this start made (worktree, links, branch, buffer) and puts the plan file back;
#             what could not be undone is a warning step. $why, when given, is the failed step's message.
# Returns   : (RETURN_FAIL, message).
sub wt_fail
{
    my ( $label, $what, $wt, $why ) = @_;
    if ( $wt->{created} ) {
        wt_locate( $wt->{id}, $wt );
        my ($removed) = AAPP::Git::Worktree::worktree_remove( $wt->{path}, { force => 1 } );
        if ( $removed != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, "Could not remove the worktree '$wt->{path}'; remove it with 'git worktree remove --force $wt->{path}'.", 1 );
        }
        my ($deleted) = AAPP::Git::Refs::branch_delete( $wt->{branch} );
        if ( $deleted != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, "Could not delete branch '$wt->{branch}'; delete it with 'git branch -D $wt->{branch}'.", 1 );
        }
    }
    require AAPP::CommitEngine;
    my ( $unstaged, $u_why ) = AAPP::CommitEngine::plans_unstage( [ 'current/' . File::Basename::basename( $wt->{plan_file} ) ] );
    if ( $unstaged != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "Could not unstage the plan in .plans; check 'git -C .plans status'.\n   $u_why", 1 );
    }
    my ( $r_rc, $r_why ) = plan_rollback( $wt->{plan_file}, $wt->{snap} );
    AAPP::Logger::print_msg( RETURN_WARN, $r_why, 1 ) if $r_rc != RETURN_OK;
    my $cause = ( $why // '' ) ne '' ? "\n   $why" : '';
    return ( RETURN_FAIL, "$what; rolled back: no worktree, branch or plan change is left.$cause" );
}

# Usage     : my $bytes = snapshot($file)
# Purpose   : A file's content, to put back after a failed step.
# Returns   : The bytes, or undef when the file cannot be read.
sub snapshot
{
    my ($file) = @_;
    open( my $in, '<:raw', $file ) or return;
    my $bytes = do { local $/; <$in> };
    close($in);
    return $bytes;
}

# Usage     : undo_new(@paths)
# Purpose   : Undoes files a failed step put in place: a plan file this process moved goes back to
#             where its lease began; a plan file it made is removed under its lease; any other is removed.
#             A file that cannot be undone is a warning step.
# Returns   : RETURN_OK.
sub undo_new
{
    my (@paths) = @_;
    foreach my $path ( grep { -e $_ } @paths ) {
        my $entry = AAPP::Lease::lease_of($path);
        my ( $rc, $why ) = ( RETURN_OK, '' );
        if ( $entry && $entry->{origin} ne $path ) {
            ( $rc, $why ) = plan_move( $path, $entry->{origin} );
        } elsif ( $entry || AAPP::Doc::is_plan_file($path) ) {
            ( $rc, $why ) = plan_rollback( $path, undef );
        } else {
            unlink($path);
        }
        AAPP::Logger::print_msg( RETURN_WARN, $why, 1 ) if $rc != RETURN_OK;
    }
    return RETURN_OK;
}

# Usage     : rollback_files($plans_root, { 'current/P12-x.md' => $bytes, … })
# Purpose   : Writes snapshots back: a plan file through plan_rollback (under its lease), a ledger as bytes.
#             A file that cannot be written back is a warning step.
# Returns   : RETURN_OK, or RETURN_ERROR when one could not be written back.
sub rollback_files
{
    my ( $plans, $snap ) = @_;
    my $rc = RETURN_OK;
    foreach my $rel ( sort keys %{$snap} ) {
        my ( $done, $why ) = is_plan_path($rel) ? plan_rollback( "$plans/$rel", $snap->{$rel} ) : restore_file( "$plans/$rel", $snap->{$rel} );
        if ( $done != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, $why, 1 );
            $rc = RETURN_ERROR;
        }
    }
    return $rc;
}

# Usage     : my ( $rc, $message ) = restore_file($file, $bytes)
# Purpose   : Writes a snapshot back.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub restore_file
{
    my ( $file, $bytes ) = @_;
    if ( !defined $bytes ) {
        return ( RETURN_ERROR, "No snapshot of $file to write back." );
    }
    File::Path::make_path( File::Basename::dirname($file), { error => \my $err } );
    open( my $out, '>:raw', $file ) or return ( RETURN_ERROR, "Cannot write $file back: $!" );
    print {$out} $bytes;
    close($out);
    AAPP::Cache::forget($file);
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = session($plan_file, 'P-12', $worktree, $branch)
# Purpose   : aapp.planSession, run detached in the worktree and never waited on (placeholders
#             shell-quoted); without it, the 'cd' to go on. A launch failure only warns.
# Returns   : (RETURN_OK, the line saying where to go on), or (RETURN_WARN, message).
sub session
{
    my ( $pf, $pid, $wt, $branch ) = @_;
    my $tpl = AAPP::Config::get('aapp.planSession') // '';
    if ( $tpl eq '' ) {
        return ( RETURN_OK, "   Next         : cd $wt" );
    }
    my $b    = File::Basename::basename($pf);
    my $num  = $pid =~ s/^P-//r;
    my $slug = ( $b =~ s/\.md$//r ) =~ s/^P\Q$num\E-//r;
    my %val  = ( path => $wt, id => "P$num", branch => $branch, slug => $slug, plan_file => ".plans/current/$b" );
    my $cmd  = $tpl =~ s/\{(path|id|branch|slug|plan_file)\}/_shell_quote($val{$1})/ger;
    my ($first) = $tpl =~ /^([^\s;]*)/;
    if ( system( 'sh', '-c', 'command -v "$1" >/dev/null 2>&1', 'sh', $first ) != 0 ) {
        return ( RETURN_WARN, "[Session] aapp.planSession: '$first' not found; the plan has started. Next: cd $wt" );
    }
    my ( undef, $log ) = AAPP::Git::git_path( 'aapp_session.log', { dir => $wt } );
    my $child = fork();
    if ( !defined $child ) {
        return ( RETURN_WARN, "[Session] aapp.planSession could not be launched; the plan has started. Next: cd $wt" );
    }
    if ( $child == 0 ) {
        # A grandchild runs the session, so nothing waits on it and no zombie is left.
        POSIX::_exit(0) if fork();
        chdir($wt) or POSIX::_exit(1);
        @ENV{qw(AAPP_PLAN_ID AAPP_WORKTREE AAPP_BRANCH AAPP_SLUG AAPP_PLAN_FILE)} = ( $pid, $wt, $branch, $slug, ".plans/current/$b" );
        open( STDIN, '<', File::Spec->devnull );
        open( STDOUT, '>>', $log );
        open( STDERR, '>&', \*STDOUT );
        POSIX::setsid();
        exec( 'bash', '-c', $cmd ) or POSIX::_exit(127);
    }
    waitpid( $child, 0 );
    return ( RETURN_OK, "   Session      : opened via aapp.planSession in $wt (log: $log)" );
}

# Usage     : my $q = _shell_quote($text)
# Purpose   : A text as one shell word.
# Returns   : The quoted text.
sub _shell_quote
{
    my ($s) = @_;
    if ( $s =~ m{^[A-Za-z0-9_./:=@%+,-]+$} ) {
        return $s;
    }
    return "'" . ( $s =~ s/'/'\\''/gr ) . "'";
}

# Usage     : my $line = member_guide($plan_file)
# Purpose   : A group member's start points its agent at the whole group plan.
# Returns   : The guide line, or '' for a plan in no group.
sub member_guide
{
    my ($pf) = @_;
    my $grp = AAPP::Doc::Head->plan_doc($pf)->header('Group') // '';
    my $gf  = $grp ne '' ? member_file($grp) : undef;
    if ( !defined $gf ) {
        return '';
    }
    return "   Guide        : member of group $grp: read its specification before coding: 'aapp group spec $grp', or .plans/current/"
        . File::Basename::basename($gf) . ' up to <!-- AAPP-GROUP-SPEC:END -->.';
}

# Usage     : my ( $rc, $message ) = start_in_worktree($plan_file, 'P-12', 'Start', $log_line, $subject, $freeze, $wt)
# Purpose   : The worktree path of `start` / `freeze-start`: worktree, on-start, the recorded Base,
#             Worktree and Status, the commit, the observers. Any failure from the worktree on rolls
#             everything back. A session that could not be opened is a warning step.
# Returns   : (RETURN_OK, the activation message with its worktree lines), or (rc, message).
sub start_in_worktree
{
    my ( $pf, $pid, $label, $log_line, $subject, $freeze, $wt ) = @_;
    my ( $p_rc, $p_why ) = wt_prepare( $pf, $pid, $label, $wt );
    if ( $p_rc != RETURN_OK ) {
        return ( $p_rc, $p_why );
    }
    my $prim = AAPP::Paths::resolve()->{primary_root};
    if ( ( AAPP::Git::Index::has_changes( { dir => $prim } ) )[1] ) {
        AAPP::Logger::print_msg( RETURN_OK, "Uncommitted changes stay in the primary checkout; the plan worktree starts from $wt->{base_name}.", 1 );
    }
    @{$wt}{qw(plan_file id created snap)} = ( $pf, $pid, 0, snapshot($pf) );
    if ( !defined $wt->{snap} ) {
        return ( RETURN_ERROR, "Cannot read $pf." );
    }
    my ( $c_rc, $c_why ) = wt_create( $pid, $label, $wt );
    if ( $c_rc != RETURN_OK ) {
        return wt_fail( $label, 'the plan worktree could not be set up', $wt, $c_why );
    }
    my $data = gate_data( $pf, $pid, worktree => AAPP::JSON::json_str( $wt->{path} ), branch => AAPP::JSON::json_str( $wt->{branch} ) );
    if ( $freeze && hook( 'on-freeze', $data ) != RETURN_OK ) {
        return wt_fail( $label, 'an on-freeze hook refused', $wt );
    }
    if ( hook( 'on-start', $data ) != RETURN_OK ) {
        return wt_fail( $label, 'an on-start hook refused', $wt );
    }
    if ( wt_locate( $pid, $wt ) != RETURN_OK ) {
        return wt_fail( $label, 'the plan worktree was not found after on-start', $wt );
    }
    my $prim_p = Cwd::abs_path($prim);
    my $wt_p   = Cwd::abs_path( $wt->{path} );
    if ( !defined $prim_p || !defined $wt_p ) {
        return wt_fail( $label, 'the plan worktree path could not be resolved', $wt );
    }
    my $rel = AAPP::Paths::rel_path( $prim_p, $wt_p );
    my ( $b_rc, $b_why ) = write_plan_base( $pf, $wt->{base_sha}, $wt->{base_name} );
    if ( $b_rc != RETURN_OK ) {
        return wt_fail( $label, 'Base could not be recorded', $wt, $b_why );
    }
    my ( $w_rc, $w_why ) = write_plan_worktree( $pf, "$rel ($wt->{branch})" );
    if ( $w_rc != RETURN_OK ) {
        return wt_fail( $label, 'Worktree could not be recorded', $wt, $w_why );
    }
    my ( $t_rc, $t_why ) = set_status( $pf, 'in-development' );
    if ( $t_rc != RETURN_OK ) {
        return wt_fail( $label, 'Status could not be recorded', $wt, $t_why );
    }
    my ( $log_rc, $log_why ) = change_log_add( $pf, $log_line );
    AAPP::Logger::print_msg( RETURN_WARN, $log_why, 1 ) if $log_rc != RETURN_OK;
    require AAPP::CommitEngine;
    my ( $s_rc, $s_why ) = AAPP::CommitEngine::plans_commit( $subject, 'current/' . File::Basename::basename($pf) );
    if ( $s_rc != RETURN_OK ) {
        return wt_fail( $label, 'the start commit failed', $wt, $s_why );
    }
    my $rel_pf = 'current/' . File::Basename::basename($pf);
    if ($freeze) {
        hook( 'post-freeze', hook_data( command => '"plan"', event => '"freeze"', plan_id => AAPP::JSON::json_str($pid), plan_file => AAPP::JSON::json_str($rel_pf) ) );
        my $doc = AAPP::Doc::Head->plan_doc($pf);
        my ( undef, $cl ) = $doc->changelog_decl();
        AAPP::Logger::log_event( 'freeze', 'freeze', { id => $pid, type => 'plan', target_files => [ AAPP::Doc::Targets::paths( $doc, 'targets' ) ], changelog => $cl // '' } );
    }
    hook( 'post-start', hook_data( command => '"plan"', event => '"start"', plan_id => AAPP::JSON::json_str($pid), plan_file => AAPP::JSON::json_str($rel_pf),
        worktree => AAPP::JSON::json_str($wt_p), branch => AAPP::JSON::json_str( $wt->{branch} ) ) );
    AAPP::Logger::log_event( 'start', 'start', {
        id => $pid, kind => 'plan', worktree => $rel, branch => $wt->{branch}, base_sha => $wt->{base_sha}, base_branch => $wt->{base_name},
        group => AAPP::Doc::Head->plan_doc($pf)->header('Group') // '', restarted => 0 } );
    my @lines = (
        "Plan '$pid' activated into ⚡ In Development in its own worktree.",
        "   Worktree     : $wt_p",
        "   Branch       : $wt->{branch} (from $wt->{base_name} `$wt->{base_sha}`, no upstream)",
        member_guide($pf)
    );
    my ( $n_rc, $n_why ) = session( $pf, $pid, $wt_p, $wt->{branch} );
    if ( $n_rc == RETURN_OK ) {
        push @lines, $n_why;
    } else {
        AAPP::Logger::print_msg( $n_rc, $n_why, 1 );
    }
    return ( RETURN_OK, join( "\n", grep { $_ ne '' } @lines ) );
}

# ------------------------------------------------------------------------------
# Groups: start and done
# ------------------------------------------------------------------------------

# Usage     : my ( $rc, $message ) = group_start($group_file, @args)
# Purpose   : Cuts 'feature/<slug>' from the parent (default: the development branch), records Base and
#             Feature Branch; under '* **Landing:** parent' it cuts no branch (_group_start_on_parent). A
#             group writes no code: no worktree, no buffer. Groups do not nest.
# Returns   : (RETURN_OK, the start message), or (rc, message).
sub group_start
{
    my ( $gf, @args ) = @_;
    my $parent = '';
    while (@args) {
        my $t = shift(@args);
        if ( $t ne 'base' ) {
            return ( RETURN_FAIL, "Unknown token '$t'. Usage: <group> [base <branch>]" );
        }
        if ( !@args ) {
            return ( RETURN_FAIL, "'base' needs a branch." );
        }
        $parent = shift(@args);
    }
    my $gid  = id_of($gf);
    my $gdoc = AAPP::Doc::Group->group_doc($gf);
    if ( ( $gdoc->status_slug() // '' ) ne 'frozen' ) {
        return ( RETURN_FAIL, "Group $gid is not 🔷 Frozen; freeze it first." );
    }
    $parent = AAPP::State::dev_branch() // '' if $parent eq '';
    my $ref = $parent ne '' ? AAPP::State::branch_ref($parent) : undef;
    if ( !defined $ref ) {
        return ( RETURN_FAIL, "No branch '" . ( $parent ne '' ? $parent : '<development branch>' ) . "' to start group $gid from." );
    }
    my $owner = group_owning_branch($parent);
    if ( defined $owner ) {
        return ( RETURN_FAIL, "'$parent' is the feature branch of group $owner; groups do not nest." );
    }
    if ( $gdoc->landing() eq 'parent' ) {
        return _group_start_on_parent( $gf, $gid, $parent, $ref );
    }
    my $num  = $gid =~ s/^P-//r;
    my $slug = File::Basename::basename( $gf, '.md' ) =~ s/^P\Q$num\E-//r;
    my $fb   = "feature/$slug";
    if ( ( AAPP::Git::Refs::ref_exists("refs/heads/$fb") )[1] ) {
        return ( RETURN_FAIL, "Branch '$fb' already exists; a group never reuses a branch." );
    }
    my $sha = short_sha($ref);
    if ( !defined $sha || ( AAPP::Git::Refs::branch_create( $fb, $ref ) )[0] != RETURN_OK ) {
        return ( RETURN_FAIL, "Could not create '$fb' from $ref: " . AAPP::Git::last_error() );
    }
    foreach my $step ( [ write_plan_base( $gf, $sha, $parent ) ], [ write_plan_field( $gf, 'Feature Branch', $fb ) ] ) {
        AAPP::Logger::print_msg( RETURN_WARN, $step->[1], 1 ) if $step->[0] != RETURN_OK;
    }
    my ( $c_rc, $c_why ) = _group_start_commit( $gf, $gid, "group(start): $gid on $fb", "Group started: `$fb` from `$parent`." );
    if ( $c_rc != RETURN_OK ) {
        my ($deleted) = AAPP::Git::Refs::branch_delete($fb);
        AAPP::Logger::print_msg( RETURN_WARN, "Could not delete '$fb'; delete it with 'git branch -D $fb'.", 1 ) if $deleted != RETURN_OK;
        return ( $c_rc, $c_why );
    }
    AAPP::Logger::log_event( 'start', 'start', { id => $gid, type => 'group', worktree => '', branch => $fb, base_sha => $sha, base_branch => $parent,
        group => '', restarted => 0 } );
    return ( RETURN_OK, "Group $gid started: $fb from $parent ($sha).\n   Members start from $fb; 'aapp group done $gid' merges it into $parent." );
}

# Usage     : my ( $rc, $message ) = _group_start_on_parent($group_file, 'P-9', 'develop', $ref)
# Purpose   : group_start under '* **Landing:** parent': records Base and goes ⚡ In Development in one
#             commit; no branch is cut, no Feature Branch is written, members start from the parent.
# Returns   : (RETURN_OK, the start message), or (rc, message).
sub _group_start_on_parent
{
    my ( $gf, $gid, $parent, $ref ) = @_;
    my $sha = short_sha($ref);
    if ( !defined $sha ) {
        return ( RETURN_FAIL, "Could not read '$parent': " . AAPP::Git::last_error() );
    }
    my ( $b_rc, $b_why ) = write_plan_base( $gf, $sha, $parent );
    AAPP::Logger::print_msg( RETURN_WARN, $b_why, 1 ) if $b_rc != RETURN_OK;
    my ( $c_rc, $c_why ) = _group_start_commit( $gf, $gid, "group(start): $gid on $parent", "Group started on `$parent`: its members land there." );
    if ( $c_rc != RETURN_OK ) {
        return ( $c_rc, $c_why );
    }
    AAPP::Logger::log_event( 'start', 'start', { id => $gid, type => 'group', worktree => '', branch => $parent, base_sha => $sha, base_branch => $parent,
        group => '', restarted => 0 } );
    return ( RETURN_OK,
        "Group $gid started on $parent ($sha); no feature branch.\n   Members start from $parent and land there one by one; 'aapp group done $gid' writes the group's sections on $parent." );
}

# Usage     : my ( $rc, $message ) = _group_start_commit($group_file, 'P-9', $subject, $log_line)
# Purpose   : A group start's last steps: ⚡ In Development, the Change Log line (a warning step when it
#             cannot be written), the Amendments Ledger, and the one plans commit.
# Returns   : (RETURN_OK, ''), or (rc, message).
sub _group_start_commit
{
    my ( $gf, $gid, $subject, $log_line ) = @_;
    my ( $t_rc, $t_why ) = set_status( $gf, 'in-development' );
    if ( $t_rc != RETURN_OK ) {
        return ( $t_rc, $t_why );
    }
    my ( $l_rc, $l_why ) = change_log_add( $gf, $log_line );
    AAPP::Logger::print_msg( RETURN_WARN, $l_why, 1 ) if $l_rc != RETURN_OK;
    my ( $e_rc, $e_why ) = ledger_ensure($gf);
    if ( $e_rc != RETURN_OK ) {
        return ( $e_rc, $e_why );
    }
    require AAPP::CommitEngine;
    return AAPP::CommitEngine::plans_commit( $subject, 'current/' . File::Basename::basename($gf) );
}

# Usage     : my ( $rc, $message ) = group_stamp($group_file)
# Purpose   : Base lines for the group's sections and removals without one, from the files as committed
#             (group_docs_sources).
# Returns   : AAPP::GroupDocs::group_docs_stamp's (rc, message).
sub group_stamp
{
    my ($gf) = @_;
    require AAPP::GroupDocs;
    my $sources = group_docs_sources($gf);
    foreach my $key (@AAPP::Doc::Group::DOCS_FILES) {
        my ( $rc, $why ) = AAPP::GroupDocs::group_docs_stamp( $gf, $key, @{ $sources->{$key} }{qw(text commit)} );
        return ( $rc, $why ) if $rc != RETURN_OK;
    }
    return ( RETURN_OK, '' );
}

# Usage     : my $sources = group_docs_sources($group_file)
# Purpose   : The files a group's sections belong to, as committed: ARCHITECTURE.md on the group's parent
#             branch (the development branch before start), .agents/CODEMAP.md at the tip of the kit's
#             agents branch. A file not there is an empty text.
# Returns   : Hash ref of file => { text, commit, branch }.
sub group_docs_sources
{
    my ($gf) = @_;
    my $parent = AAPP::Doc::Head->plan_doc($gf)->base_branch() // AAPP::State::dev_branch() // '';
    my $ref    = $parent ne '' ? AAPP::State::branch_ref($parent) : undef;
    my $agents = AAPP::Paths::resolve()->{primary_root} . '/.agents';
    my ( undef, $arch_at ) = defined $ref ? AAPP::Git::Refs::rev("$ref^{commit}") : ( RETURN_FAIL, '' );
    my ( undef, $map_at )  = AAPP::Git::Refs::rev( 'HEAD^{commit}', { dir => $agents } );
    return {
        'ARCHITECTURE.md'    => { text => group_docs_text( 'ARCHITECTURE.md',    $arch_at ) // '', commit => $arch_at, branch => $parent },
        '.agents/CODEMAP.md' => { text => group_docs_text( '.agents/CODEMAP.md', $map_at ) // '',  commit => $map_at,  branch => AAPP::Paths::branch_of($agents) // 'agents' },
    };
}

# Usage     : my $text = group_docs_text('.agents/CODEMAP.md', $commit)
# Purpose   : One of the files of group_docs_sources at a commit of its own repository or branch.
# Returns   : The text, or undef when the commit or the file is not there.
sub group_docs_text
{
    my ( $key, $commit ) = @_;
    return if $commit eq '';
    my $in_agents = $key =~ m{\A\.agents/};
    my $name      = "$commit:" . ( $key =~ s{\A\.agents/}{}r );
    my %opt       = $in_agents ? ( dir => AAPP::Paths::resolve()->{primary_root} . '/.agents' ) : ();
    my ( undef, $blobs ) = AAPP::Git::History::show_many( [$name], \%opt );
    return $blobs->{$name};
}

# Usage     : my ($rc, $doc) = committed_plan($plan_file)
# Purpose   : A plan of current/ as last committed in .plans.
# Returns   : (RETURN_OK, the document); (RETURN_NOT_FOUND, $message) for a plan never committed;
#             (RETURN_FAIL, $message) for a text the reader refuses.
sub committed_plan
{
    my ($pf) = @_;
    my $name = 'HEAD:current/' . File::Basename::basename($pf);
    my ( undef, $blobs ) = AAPP::Git::History::show_many( [$name], { dir => AAPP::State::plans_root() } );
    return ( RETURN_NOT_FOUND, "$pf is not committed." ) if !defined $blobs->{$name};
    return AAPP::Doc::Head->from_text( $blobs->{$name}, $pf );
}

# Usage     : my ( $rc, $message ) = group_done_check($group_file, 'P-9')
# Purpose   : Read-only checks before a group's `done`: members archived, branches valid, feature
#             branch not checked out elsewhere, existing worktree clean on it, and sections applying.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message), nothing changed.
sub group_done_check
{
    my ( $gf, $gid ) = @_;
    require AAPP::GroupDocs;
    my $gdoc = AAPP::Doc::Group->group_doc($gf);
    my @open = grep { defined member_file($_) } $gdoc->header_members();
    if (@open) {
        return ( RETURN_FAIL, "Group $gid has members not archived: @open. Archive them first ('aapp plan done <id>')." );
    }
    my $parent = $gdoc->base_branch();
    my $pref   = defined $parent ? AAPP::State::branch_ref($parent) : undef;
    if ( $gdoc->landing() eq 'parent' ) {
        return _parent_group_done_check( $gf, $gid, $parent, $pref );
    }
    my $fb = $gdoc->header('Feature Branch') // '';
    if ( $fb eq '' || !( AAPP::Git::Refs::ref_exists("refs/heads/$fb") )[1] || !defined $pref ) {
        return ( RETURN_FAIL, "Group $gid: feature branch '$fb' or parent '" . ( $parent // '?' ) . "' not found." );
    }
    my ( $wt, $wt_rel ) = group_worktree_path($gid);
    my @worktrees = _worktrees();
    my ($elsewhere) = grep { $_->{branch} eq $fb && $_->{path} ne $wt } @worktrees;
    if ( defined $elsewhere ) {
        return ( RETURN_FAIL,
                  "Group $gid: '$fb' is checked out in " . _worktree_name( $elsewhere->{path} )
                . "; switch it to another branch there ('git -C $elsewhere->{path} switch $parent'), then run 'aapp group done $gid' again." );
    }
    if ( -d $wt ) {
        if ( ( AAPP::Paths::branch_of($wt) // '' ) ne $fb ) {
            return ( RETURN_FAIL, "$wt_rel exists and is not on '$fb'." );
        }
        if ( ( AAPP::Git::Index::has_changes( { dir => $wt } ) )[1] ) {
            return ( RETURN_FAIL, "The plan's worktree $wt_rel has uncommitted changes; commit or discard them first." );
        }
    }
    return _group_drift_check( $gf, $gid );
}

# Usage     : my ( $rc, $message ) = _parent_group_done_check($group_file, 'P-9', 'develop', $ref)
# Purpose   : group_done_check under '* **Landing:** parent': the parent found, the temporary docs branch
#             and .workspace/P<n> not there yet, and the sections applying on the parent.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message), nothing changed.
sub _parent_group_done_check
{
    my ( $gf, $gid, $parent, $pref ) = @_;
    if ( !defined $pref ) {
        return ( RETURN_FAIL, "Group $gid: parent '" . ( $parent // '?' ) . "' not found." );
    }
    my $br     = group_docs_branch( $gf, $gid );
    my ( $wt, $wt_rel ) = group_worktree_path($gid);
    if ( ( AAPP::Git::Refs::ref_exists("refs/heads/$br") )[1] || -e $wt ) {
        return ( RETURN_FAIL,
            "Group $gid: '$br' or $wt_rel already exists; remove it ('git worktree remove $wt_rel', 'git branch -D $br'), then run 'aapp group done $gid' again." );
    }
    return _group_drift_check( $gf, $gid );
}

# Usage     : my ( $rc, $message ) = _group_drift_check($group_file, 'P-9')
# Purpose   : The group has no open refresh line, .agents/CODEMAP.md no uncommitted change, and the group's
#             sections apply on its parent and its agents branch (group_docs_drift); each fault is a line of
#             the refusal.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub _group_drift_check
{
    my ( $gf, $gid ) = @_;
    my @bad;
    my @open = map {"U$_->{n}"} grep { $_->{open} } AAPP::Amend::refreshes( AAPP::Doc::Head->plan_doc($gf) );
    push @bad, "Group $gid has open refresh lines (" . join( ', ', @open ) . "); run 'aapp group refresh $gid'." if @open;
    my $agents = AAPP::Paths::resolve()->{primary_root} . '/.agents';
    my ( $h_rc, $edited ) = AAPP::Git::Index::has_changes( { dir => $agents, paths => ['CODEMAP.md'] } );
    if ( $h_rc != RETURN_OK ) {
        push @bad, 'Cannot read the state of .agents/CODEMAP.md: ' . AAPP::Git::last_error();
    } elsif ($edited) {
        push @bad, '.agents/CODEMAP.md has uncommitted changes; commit or undo them in .agents first.';
    }
    my ( $d_rc, $drift ) = group_docs_drift($gf);
    push @bad, $d_rc == RETURN_OK ? @{$drift} : "Group $gid: $drift";
    return @bad ? ( RETURN_FAIL, join( "\n", @bad ) ) : ( RETURN_OK, '' );
}

# Usage     : my $branch = group_docs_branch($group_file, 'P-9')
# Purpose   : The temporary branch a 'parent' group's done commits its sections and changelog entry on,
#             named as a plan worktree's branch (aapp.planBranch).
# Returns   : The branch name.
sub group_docs_branch
{
    my ( $gf, $gid ) = @_;
    my $num  = $gid =~ s/^P-//r;
    my $slug = File::Basename::basename( $gf, '.md' ) =~ s/^P\Q$num\E-//r;
    my $repo = File::Basename::basename( AAPP::Paths::resolve()->{primary_root} );
    return render_template( AAPP::Config::get('aapp.planBranch') // DEFAULT_PLAN_BRANCH, $gid, $slug, $repo );
}

# Usage     : my ($rc, $drift) = group_docs_drift($group_file)
# Purpose   : The group's Architecture & Codemap, as committed (a draft never committed: as it is), checked
#             against the files of group_docs_sources (AAPP::GroupDocs::group_docs_check); nothing is written.
# Returns   : (RETURN_OK, \@messages), none when every section applies; (RETURN_FAIL, $message) when the
#             group plan cannot be read.
sub group_docs_drift
{
    my ($gf) = @_;
    require AAPP::GroupDocs;
    my ( $rc, $doc ) = committed_plan($gf);
    ( $rc, $doc ) = AAPP::Doc::Head->plan_read($gf) if $rc == RETURN_NOT_FOUND;
    return ( RETURN_FAIL, $doc ) if $rc != RETURN_OK;
    my $sources = group_docs_sources($gf);
    my ( @drift, %seen );
    foreach my $key (@AAPP::Doc::Group::DOCS_FILES) {
        my ( undef, $message ) = AAPP::GroupDocs::group_docs_check( $doc, $key, $sources->{$key}{text} );
        push @drift, grep { !$seen{$_}++ } split( /\n/, $message );
    }
    return ( RETURN_OK, \@drift );
}

sub _snap_buffer
{
    my ($buf) = @_;
    return undef if !defined $buf;
    my $val  = buffer_value($buf);
    my $prev = -f "$buf.prev" ? buffer_value("$buf.prev") : undef;
    return { buf => $buf, val => $val, prev => $prev };
}

sub _restore_buffer
{
    my ($snap) = @_;
    return if !defined $snap;
    my $buf = $snap->{buf};
    if ( $snap->{val} ne '' ) {
        _write_raw( $buf, "$snap->{val}\n" );
    } else {
        unlink($buf);
    }
    if ( defined $snap->{prev} ) {
        _write_raw( "$buf.prev", "$snap->{prev}\n" );
    } else {
        unlink("$buf.prev");
    }
    return;
}

# Usage     : my ( $rc, $message ) = group_done_prepare($group_file, 'P-9', \%prep)
# Purpose   : Releases other buffers holding the group, ensures .workspace/P<n>, merges the parent
#             in, and writes Worktree and the worktree's buffer; each done is a step line. Fills %prep
#             with the state the rollback needs. A 'parent' group's worktree is new, on a temporary
#             branch cut from the parent (group_docs_branch).
# Returns   : (RETURN_OK, ''), or (rc, message) with %prep kept for the rollback.
sub group_done_prepare
{
    my ( $gf, $gid, $prep ) = @_;
    my $gdoc   = AAPP::Doc::Group->group_doc($gf);
    my $fb     = $gdoc->header('Feature Branch') // '';
    my $parent = $gdoc->base_branch();
    my $pref   = defined $parent ? AAPP::State::branch_ref($parent) : undef;
    my ( $wt, $wt_rel ) = group_worktree_path($gid);
    %{$prep} = (
        wt            => $wt,
        fb            => $fb,
        created_wt    => 0,
        pre_merge_sha => undef,
        prev_worktree => $gdoc->header('Worktree') // '',
        released      => [],
        wt_buf        => undef,
    );
    foreach my $entry ( _worktrees() ) {
        if ( $entry->{path} eq $wt || $entry->{kind} eq 'kit' ) {
            next;
        }
        my $buf = buffer_of( $entry->{path} );
        if ( buffer_holds( buffer_value($buf), $gid ) ) {
            my $snap = _snap_buffer($buf);
            if ( release_buffer($buf) != RETURN_OK ) {
                return ( RETURN_FAIL, "Group $gid: could not release the active-plan buffer of " . _worktree_name( $entry->{path} ) . ": $!" );
            }
            push @{ $prep->{released} }, $snap;
            AAPP::Logger::print_msg( RETURN_OK, "Released group $gid from the active-plan buffer of " . _worktree_name( $entry->{path} ) . '.', 1 );
        }
    }
    if ( $gdoc->landing() eq 'parent' ) {
        $fb = $prep->{fb} = group_docs_branch( $gf, $gid );
        if ( ( AAPP::Git::Worktree::worktree_add( $wt, $fb, { base => $pref } ) )[0] != RETURN_OK ) {
            return ( RETURN_FAIL, "git worktree add failed for '$wt_rel' ($fb from $parent): " . AAPP::Git::last_error() );
        }
        @{$prep}{qw(created_wt created_branch)} = ( 1, 1 );
        my ( $l_rc, $l_why ) = link_kit( $wt, 'Done Refusal', $fb );
        if ( $l_rc != RETURN_OK ) {
            return ( $l_rc, $l_why );
        }
    } else {
        my ( $g_rc, $g_why, $created ) = group_worktree( $gid, $fb, 'Done Refusal' );
        $prep->{created_wt} = $created;
        if ( $g_rc != RETURN_OK ) {
            return ( $g_rc, $g_why );
        }
    }
    $prep->{pre_merge_sha} = full_sha("refs/heads/$fb");
    if ( !( AAPP::Git::History::is_ancestor( $pref, $fb ) )[1] ) {
        my ( $merged, $conflicts ) = _merge_in( $wt, $pref );
        if ( $merged != RETURN_OK ) {
            return ( RETURN_FAIL,
                      "'$parent' does not merge cleanly into '$fb'"
                    . ( @{$conflicts} ? ":\n" . join( '', map {"   $_\n"} @{$conflicts} ) : ".\n" )
                    . "   Merge it with 'aapp group merge $gid' and resolve the conflict there, then run 'aapp group done $gid' again." );
        }
        AAPP::Logger::print_msg( RETURN_OK, "Merged '$parent' into '$fb'.", 1 );
    }
    my ( $w_rc, $w_why ) = write_plan_field( $gf, 'Worktree', "$wt_rel ($fb)" );
    if ( $w_rc != RETURN_OK ) {
        return ( $w_rc, $w_why );
    }
    my $buf = buffer_of($wt);
    $prep->{wt_buf} = _snap_buffer($buf) if !$prep->{created_wt};
    if ( !defined $buf || write_active_buffer( $gid, $buf ) != RETURN_OK ) {
        return ( RETURN_ERROR, "Cannot bind $gid in the active-plan buffer of $wt_rel." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : group_done_rollback($group_file, 'P-9', \%prep)
# Purpose   : Undoes group_done_prepare's branch merge, worktree, Worktree field, released buffers and a
#             temporary branch it cut, when a pre-done gate or post-merge check refuses before archiving.
# Returns   : 1.
sub group_done_rollback
{
    my ( $gf, $gid, $prep ) = @_;
    return 1 if !$prep;
    my ( $wt, $fb ) = @{$prep}{qw(wt fb)};
    if ( defined $prep->{pre_merge_sha} && $prep->{pre_merge_sha} ne '' ) {
        my $cur = full_sha("refs/heads/$fb") // '';
        if ( $cur ne $prep->{pre_merge_sha} ) {
            if ( !$prep->{created_wt} && -d $wt ) {
                AAPP::Git::run_git( { dir => $wt }, 'reset', '--hard', $prep->{pre_merge_sha} );
            } else {
                drop_worktree($wt) if $prep->{created_wt} && -d $wt;
                AAPP::Git::run_git( {}, 'branch', '-f', $fb, $prep->{pre_merge_sha} );
            }
        }
    }
    if ( $prep->{created_wt} && -d $wt ) {
        drop_worktree($wt);
    } elsif ( defined $prep->{wt_buf} ) {
        _restore_buffer( $prep->{wt_buf} );
    }
    if ( $prep->{created_branch} && ( AAPP::Git::Refs::branch_delete($fb) )[0] != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "Could not delete the temporary branch '$fb'; delete it with 'git branch -D $fb'.", 1 );
    }
    if ( -f $gf && ( AAPP::Doc::Head->plan_doc($gf)->header('Worktree') // '' ) ne ( $prep->{prev_worktree} // '' ) ) {
        my ( $w_rc, $w_why ) = write_plan_field( $gf, 'Worktree', $prep->{prev_worktree} // '' );
        AAPP::Logger::print_msg( RETURN_WARN, $w_why, 1 ) if $w_rc != RETURN_OK;
    }
    _restore_buffer($_) for @{ $prep->{released} // [] };
    AAPP::Cache::forget($gf);
    return 1;
}

# Usage     : _write_raw($file, $text)
# Purpose   : Writes text to a file as UTF-8.
# Returns   : 1, or 0 when it cannot be written.
sub _write_raw
{
    my ( $file, $text ) = @_;
    open( my $out, '>:encoding(UTF-8)', $file ) or return 0;
    print {$out} $text // '';
    return close($out) ? 1 : 0;
}

# Usage     : my ( $rc, $message ) = group_done_docs($group_file, 'P-9')
# Purpose   : After the gate: the group's ARCHITECTURE.md sections and its changelog entry, committed in
#             its worktree as the group's recorded commit; each section and the commit are step lines.
#             A refusal restores the worktree.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message), nothing archived.
sub group_done_docs
{
    my ( $gf, $gid ) = @_;
    require AAPP::GroupDocs;
    my ( $wt, $wt_rel ) = group_worktree_path($gid);
    my ( $rc, $report ) = AAPP::GroupDocs::group_docs_apply( $gf, 'ARCHITECTURE.md', "$wt/ARCHITECTURE.md" );
    my $ok = $rc == RETURN_OK;
    if ( !$ok ) {
        AAPP::Logger::print_msg( $rc, $report, 1 );
    } else {
        AAPP::Logger::print_msg( RETURN_OK, "ARCHITECTURE.md $_", 1 ) foreach @{$report};
        my $here = Cwd::getcwd();
        chdir($wt);
        local %AAPP::Paths::paths = ();    # the commit binds the group worktree's buffer, as a run there would
        require AAPP::Runner::Commit;
        my ( $synced, $s_why ) = AAPP::Runner::Commit::changelog_sync( $gf, $gid, $wt );
        $ok = $synced == RETURN_OK;
        AAPP::Logger::print_msg( RETURN_FAIL, $s_why, 1 ) if !$ok;
        if ($ok) {
            my @docs = grep { -f $_ } ( 'ARCHITECTURE.md', 'CHANGELOG.md' );
            my ($staged) = @docs ? AAPP::Git::Index::stage( \@docs ) : (RETURN_OK);
            $ok = $staged == RETURN_OK;
            if ( $ok && ( AAPP::Git::Index::has_staged() )[1] ) {
                require AAPP::Implemented;
                local $ENV{$AAPP::Implemented::DONE_ENV} = '1';    # the group's own done: an implemented group commits its docs
                my $commit = AAPP::Runner::Commit->run("docs: group $gid architecture and changelog");
                $ok = $commit->{rc} == RETURN_OK || $commit->{rc} == RETURN_WARN;
                AAPP::Logger::print_msg( $commit->{rc}, $commit->{message}, 1 ) if $commit->{message} ne '';
            }
        }
        chdir($here);
    }
    if ( !$ok ) {
        if ( ( AAPP::Git::Tree::reset_hard( 'HEAD', { dir => $wt } ) )[0] != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, "Could not restore $wt_rel; run 'git -C $wt_rel reset --hard HEAD'.", 1 );
        }
        return ( RETURN_FAIL,
            "Could not commit the group's ARCHITECTURE.md and changelog in $wt_rel; nothing archived. Run 'aapp group done $gid' again once the cause is fixed." );
    }
    AAPP::Cache::forget($gf);
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = group_done_codemap($group_file, 'P-9')
# Purpose   : After the merge, the group's CODEMAP.md sections and removals land in .agents in one commit,
#             none when the file already holds them; each is a step line.
# Returns   : (RETURN_OK, ''), or (rc, message).
sub group_done_codemap
{
    my ( $gf, $gid ) = @_;
    require AAPP::GroupDocs;
    my $agents = AAPP::Paths::resolve()->{primary_root} . '/.agents';
    my ( $rc, $report ) = AAPP::GroupDocs::group_docs_apply( $gf, '.agents/CODEMAP.md', "$agents/CODEMAP.md" );
    if ( $rc != RETURN_OK ) {
        return ( $rc, "$report\n   $gid is merged, but its CODEMAP.md sections did not apply; update .agents/CODEMAP.md by hand." );
    }
    if ( !@{$report} ) {
        return ( RETURN_OK, '' );
    }
    AAPP::Logger::print_msg( RETURN_OK, ".agents/CODEMAP.md $_", 1 ) foreach @{$report};
    my %map = ( dir => $agents, paths => ['CODEMAP.md'] );
    my ( $c_rc, $changed ) = AAPP::Git::Index::has_changes( \%map );
    if ( $c_rc == RETURN_OK && !$changed ) {
        return ( RETURN_OK, '' );
    }
    my ($staged) = AAPP::Git::Index::stage( $map{paths}, { dir => $agents } );
    my ($committed) = $staged == RETURN_OK ? AAPP::Git::Index::commit( "rules(agents): codemap sections of group $gid", \%map ) : (RETURN_FAIL);
    if ( $committed != RETURN_OK ) {
        return ( RETURN_FAIL, "Could not commit .agents/CODEMAP.md for $gid; commit it by hand." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : group_docs_notify('P-9', 'develop', \%old_tip, \%new_tip)
# Purpose   : After a group landed: every other group in flight gets a refresh line for each section it
#             holds that is stale now and that this landing changed, from each file's tip before and after.
#             ARCHITECTURE.md counts for the groups of the same parent. Each outcome is a step line.
# Returns   : 1; what cannot be written is a warning step, the landing stands.
sub group_docs_notify
{
    my ( $gid, $parent, $old_tip, $new_tip ) = @_;
    require AAPP::GroupDocs;
    my ( %before, %after );
    foreach my $file (@AAPP::Doc::Group::DOCS_FILES) {
        $before{$file} = group_docs_text( $file, $old_tip->{$file} // '' ) // '';
        $after{$file} = { text => group_docs_text( $file, $new_tip->{$file} // '' ) // '' };
    }
    foreach my $gdoc ( grep { ( $_->type() // '' ) eq 'group' && $_->in_flight() } map { AAPP::Doc::Head->plan_doc($_) } current_files() ) {
        my $gf = $gdoc->{file};
        my $id = id_of($gf);
        next if $id eq $gid;
        my ( $rc, $doc ) = committed_plan($gf);
        next if $rc == RETURN_NOT_FOUND;
        if ( $rc != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, "Group $id: its sections could not be compared with the landed ones: $doc", 1 );
            next;
        }
        my $same = ( $gdoc->base_branch() // '' ) eq $parent;
        my @lines;
        foreach my $e ( AAPP::GroupDocs::stale_sections( $doc, \%after ) ) {
            my $file = $e->{file};
            next if $file eq 'ARCHITECTURE.md' && !$same;
            my ( $was, $is ) = map { AAPP::GroupDocs::section_text( $e, $_ ) // '' } $before{$file}, $after{$file}{text};
            next if $was eq $is;
            my $dir = $file eq 'ARCHITECTURE.md' ? undef : AAPP::Paths::resolve()->{primary_root} . '/.agents';
            push @lines, { file => $file, heading => $e->{heading}, change => $e->{why} eq 'gone' ? 'removed' : 'changed', by => $gid, commit => short_sha( $new_tip->{$file}, $dir ) };
        }
        next if !@lines;
        my ( $w_rc, $w_why ) = _refresh_lines_add( $gf, $id, @lines );
        AAPP::Logger::print_msg( $w_rc == RETURN_OK ? RETURN_OK : RETURN_WARN, $w_why, 1 ) if $w_why ne '';
    }
    return 1;
}

# Usage     : my ($rc, $message) = _refresh_lines_add($group_file, 'P-12', { file, heading, change, by, commit }, ...)
# Purpose   : Appends open refresh lines to a group's ledger in one plans commit, under its ledger lock; a
#             section with an open line gets no second one.
# Returns   : (RETURN_OK, $message), '' when every section has its line; (RETURN_FAIL, $message), the group
#             plan as it was.
sub _refresh_lines_add
{
    my ( $gf, $gid, @lines ) = @_;
    my $name = File::Basename::basename($gf);
    my $todo = "its sections changed by $lines[0]{by} (" . join( ', ', map { $_->{heading} } @lines ) . ") got no refresh line; run 'aapp group refresh $gid'.";
    my $lock = ledger_lock($gf);
    my ( $l_rc, $l_why ) = AAPP::Paths::lock_acquire( $lock, undef, "${gid}'s amendments" );
    return ( RETURN_FAIL, "Group $gid: $l_why\n   $todo" ) if $l_rc != RETURN_OK;
    my $done = sub { AAPP::Paths::lock_release($lock); return @_ };

    my ( $c_rc, $edited ) = AAPP::Git::Index::has_changes( { dir => AAPP::State::plans_root(), paths => ["current/$name"] } );
    return $done->( RETURN_FAIL, "Group $gid: its plan has uncommitted changes; $todo" ) if $c_rc != RETURN_OK || $edited;
    AAPP::Cache::forget($gf);
    my %open = map { ( "$_->{file}\0$_->{heading}" => 1 ) } grep { $_->{open} } AAPP::Amend::refreshes( AAPP::Doc::Head->plan_doc($gf) );
    @lines = grep { !$open{"$_->{file}\0$_->{heading}"} } @lines;
    return $done->( RETURN_OK, '' ) if !@lines;

    my $before = snapshot($gf) // return $done->( RETURN_FAIL, "Group $gid: cannot read its plan; $todo" );
    my ( $rc, $why ) = ( RETURN_OK, '' );
    my @added;
    foreach my $u (@lines) {
        my $n = ledger_next( $gf, 'U' );
        ( $rc, $why ) = ledger_append( $gf, 'refreshes', AAPP::Doc::Ledger::refresh_render( { %{$u}, n => $n, date => today(), state => 'open' } ) );
        last if $rc != RETURN_OK;
        push @added, "U$n";
    }
    require AAPP::CommitEngine;
    my $count   = @added > 3 ? "$added[0]..$added[-1]" : join( ', ', @added );
    my $subject = "group(refresh): $count for $gid, $lines[0]{by} landed";
    ( $rc, $why ) = AAPP::CommitEngine::plans_commit( $subject, "current/$name" ) if $rc == RETURN_OK;
    if ( $rc != RETURN_OK ) {
        my ( $unstaged, $u_why ) = AAPP::CommitEngine::plans_unstage( ["current/$name"] );
        AAPP::Logger::print_msg( RETURN_WARN, "Could not unstage current/$name: $u_why", 1 ) if $unstaged != RETURN_OK;
        my ( $r_rc, $r_why ) = plan_rollback( $gf, $before );
        return $done->( RETURN_FAIL, "Group $gid: $todo\n   $why" . ( $r_rc == RETURN_OK ? '' : "\n   $r_why" ) );
    }
    return $done->( RETURN_OK, "Group $gid holds sections $lines[0]{by} changed (" . join( ', ', @added ) . "); run 'aapp group refresh $gid' there." );
}

# Usage     : my ( $rc, $message ) = member_group_check($plan_file, 'Start Refusal', $in_worktree)
# Purpose   : A group member starts only in a plan worktree, once its group is ⚡ In Development.
# Returns   : (RETURN_OK, ''), or (rc, message).
sub member_group_check
{
    my ( $pf, $label, $wt_mode ) = @_;
    my $grp = AAPP::Doc::Head->plan_doc($pf)->header('Group') // '';
    if ( $grp eq '' ) {
        return ( RETURN_OK, '' );
    }
    my ( $g_rc, $gf ) = plan_file( $grp, 'start' );
    if ( $g_rc != RETURN_OK ) {
        return ( $g_rc, $gf );
    }
    if ( ( AAPP::Config::plan_status_slug($gf) // '' ) ne 'in-development' ) {
        return ( RETURN_FAIL, "Its group $grp is not ⚡ In Development; start the group first ('aapp plan start $grp')." );
    }
    if ( !$wt_mode ) {
        return ( RETURN_FAIL, "A member of group $grp needs a plan worktree: set aapp.planWorktrees on, or add 'worktree <path>'." );
    }
    return ( RETURN_OK, '' );
}

# ------------------------------------------------------------------------------
# Integration on `done`: squash / fast-forward / on-integrate, every check before the archive.
# ------------------------------------------------------------------------------

# Usage     : my ($rc, $ig) = ig_new(\%tokens, $target)
# Purpose   : How a `done` was asked to land, from its tokens (squash, ff, hook, no-integrate, no-cleanup,
#             force-cleanup, override-hotfix-cap) and its 'target' branch (undef when not given): at most
#             one landing word, and 'no-integrate' with no 'target'.
# Returns   : (RETURN_OK, \%ig), or (RETURN_FAIL, $message).
sub ig_new
{
    my ( $tokens, $target ) = @_;
    my @landing = grep { $tokens->{$_} } qw(squash ff hook no-integrate);
    if ( @landing > 1 ) {
        return ( RETURN_FAIL, 'One of squash, ff, hook or no-integrate, not ' . join( ' and ', @landing ) . '.' );
    }
    my $strategy = ( grep { $_ ne 'no-integrate' } @landing )[0] // '';
    my %ig = (
        no           => $tokens->{'no-integrate'}        ? 1 : 0,
        strategy     => $strategy,
        target       => $target // '',
        noclean      => $tokens->{'no-cleanup'}          ? 1 : 0,
        forceclean   => $tokens->{'force-cleanup'}       ? 1 : 0,
        override_cap => $tokens->{'override-hotfix-cap'} ? 1 : 0,
        do           => 0,
        mode         => '',
        already      => 0,
    );
    $ig{req} = ( $strategy ne '' || $ig{target} ne '' ) ? 1 : 0;
    if ( $ig{no} && $ig{req} ) {
        return ( RETURN_FAIL, "'no-integrate' cannot be combined with 'target'." );
    }
    return ( RETURN_OK, \%ig );
}

# Usage     : my ( $rc, $message ) = ig_decide($plan_file, $ig)
# Purpose   : Whether this `done` integrates, and how, decided before any other check: 'target' only
#             for a plan in no group; a strategy word, else aapp.integrate; under manual a terminal is
#             asked and anything else refused. Only a plan with its own worktree integrates; a group's
#             landing is set by its own `done`.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub ig_decide
{
    my ( $pf, $ig ) = @_;
    @{$ig}{qw(do mode)} = ( 0, '' );
    my $cfg = AAPP::Config::get('aapp.integrate') // DEFAULT_INTEGRATE;
    if ( !$INTEGRATE_MODES{$cfg} ) {
        return ( RETURN_FAIL, "aapp.integrate is '$cfg'; use squash, ff, hook or manual." );
    }
    my $doc   = AAPP::Doc::Head->plan_doc($pf);
    my $group = ( $doc->type() // '' ) eq 'group';
    if ( $ig->{target} ne '' ) {
        if ($group) {
            return ( RETURN_FAIL, "A group lands in its parent from its Base; 'target' is for a plan in no group." );
        }
        if ( ( $doc->header('Group') // '' ) ne '' ) {
            return ( RETURN_FAIL, "A member lands on its group's feature branch; 'target' is for a plan in no group." );
        }
    }
    if ( $ig->{no} || $group ) {
        return ( RETURN_OK, '' );
    }
    if ( !$doc->worktree() ) {
        if ( $ig->{req} ) {
            return ( RETURN_FAIL, File::Basename::basename( $pf, '.md' ) . ' has no plan worktree: its commits are on the development branch already.' );
        }
        return ( RETURN_OK, '' );
    }
    my $mode = $ig->{strategy} ne '' ? $ig->{strategy} : $cfg;
    if ( $mode eq 'manual' ) {
        my ( $a_rc, $answer ) = ig_ask( id_of($pf) );
        if ( $a_rc != RETURN_OK ) {
            return ( $a_rc, $answer );
        }
        if ( $answer eq 'none' ) {
            $ig->{no} = 1;
            return ( RETURN_OK, '' );
        }
        $mode = $answer;
    }
    @{$ig}{qw(mode do)} = ( $mode, 1 );
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $mode ) = ig_ask('P-12')
# Purpose   : Under aapp.integrate = manual: asks a terminal how to land the plan; without one, refuses
#             naming the words that say it.
# Returns   : (RETURN_OK, 'squash', 'ff', 'hook' or 'none'), or (RETURN_FAIL, message).
sub ig_ask
{
    my ($pid) = @_;
    my ( $rc, $answer ) = AAPP::Logger::ask("Land $pid with: squash / ff / hook / none (archive only)? ");
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL,
            "aapp.integrate is manual: name how to land: 'aapp done $pid squash | ff | hook', or 'aapp done $pid no-integrate' to archive only." );
    }
    if ( $answer ne 'none' && !( $INTEGRATE_MODES{$answer} && $answer ne 'manual' ) ) {
        return ( RETURN_FAIL, "'$answer' is not one of squash, ff, hook or none. Nothing changed." );
    }
    return ( RETURN_OK, $answer );
}

# Usage     : if ( ig_hook_registered() ) { ... }
# Purpose   : An on-integrate handler is registered (the skill registry or aapp.hook.on-integrate).
# Returns   : 1 or 0.
sub ig_hook_registered
{
    my $reg = AAPP::Paths::resolve()->{root} . '/.agents/skills/aapp-hooks/registry.tsv';
    if ( -f $reg && grep {/^on-integrate\t/} @{ read_lines($reg) // [] } ) {
        return 1;
    }
    return ( grep { $_ ne '' } AAPP::Config::git_get_all('aapp.hook.on-integrate') ) ? 1 : 0;
}

# Usage     : my ( $rc, $message ) = ig_preflight($plan_file, 'P-12', $ig)
# Purpose   : Every integration check before any change: the branches, the parent's integration lock
#             (taken here), the hotfix cap, a clean worktree, a registered handler, and a plan branch
#             holding its parent (rebased through AAPP::Rebase with aapp.autoRebase true, as steps).
# Returns   : (RETURN_OK, '') with the lock held; (RETURN_FAIL, message), the lock released.
sub ig_preflight
{
    my ( $pf, $pid, $ig ) = @_;
    my $doc      = AAPP::Doc::Head->plan_doc($pf);
    my $is_group = ( $doc->type() // '' ) eq 'group';
    my ( $wt, $br ) = worktree_abs($pf);
    my $cut_later = 0;
    if ( $is_group && !defined $br ) {
        $cut_later = $doc->landing() eq 'parent' ? 1 : 0;
        $br = $cut_later ? group_docs_branch( $pf, $pid ) : $doc->header('Feature Branch');
        ($wt) = group_worktree_path($pid);
    }
    @{$ig}{qw(wt plan_br already auto_rebased)} = ( $wt, $br, 0, 0 );
    # A 'parent' group's docs branch is cut from the target by group_done_prepare, after these checks.
    if ( !$cut_later && !_ref_exists("refs/heads/$br") ) {
        return ( RETURN_FAIL, "Plan branch '$br' not found; integrate it by hand or archive with 'no-integrate'." );
    }
    my $t = $ig->{target} ne '' ? $ig->{target} : $doc->base_branch();
    if ( !defined $t ) {
        my $hint = $is_group || ( $doc->header('Group') // '' ) ne '' ? '' : "; name one with 'target <branch>'";
        return ( RETURN_FAIL, "No integration target: the plan's Base names no branch$hint." );
    }
    $ig->{target_br} = $t;
    if ( !_ref_exists("refs/heads/$t") ) {
        return ( RETURN_FAIL, "Integration target '$t' is not a local branch; create or fetch it first." );
    }
    # The parent's lock comes before any ancestry check, rebase or change.
    my ( $l_rc, $l_msg ) = AAPP::Paths::lock_acquire( "integrate/$t", undef, "Parent branch '$t'" );
    if ( $l_rc != RETURN_OK ) {
        return ( $l_rc, $l_msg );
    }
    $ig->{locked} = 1;
    _write_raw( AAPP::Paths::lock_path("integrate/$t") . '/info', "Plan $pid (PID $$)\n" );
    my $max = AAPP::Config::get('aapp.maxEmergencyHotfixes') // '';
    $max = DEFAULT_MAX_EMERGENCY_HOTFIXES if $max !~ /^[0-9]+$/;
    my $count = AAPP::State::plan_emergency_hotfix_count($pf);
    if ( $count > $max && !$ig->{override_cap} ) {
        AAPP::Logger::log_event( 'health', 'veto', { pair => 'hotfix_cap', file => $pf, reason => "$count emergency fixes, limit $max" } );
        return ig_release( $ig, RETURN_FAIL,
                  "Integration blocked: plan '$pid' accumulated $count emergency fixes (limit $max).\n"
                . "   Daisy-chaining hotfixes is prohibited without formal re-scoping.\n"
                . "   Requires human sign-off: run 'aapp plan done $pid $ig->{mode} override-hotfix-cap'." );
    }
    if ( -d $wt && ( AAPP::Git::Index::has_changes( { dir => $wt } ) )[1] ) {
        return ig_release( $ig, RETURN_FAIL, "The plan's worktree has uncommitted changes; commit or discard them first." );
    }
    if ( $ig->{mode} eq 'hook' ) {
        if ( !ig_hook_registered() ) {
            return ig_release( $ig, RETURN_FAIL, 'aapp.integrate = hook, but no on-integrate handler is registered.' );
        }
        return ( RETURN_OK, '' );
    }
    if ( _is_ancestor( $br, $t ) || ( AAPP::Git::History::same_tree( $t, $br ) )[1] ) {
        # Integrated already (a retry after a refused cleanup): nothing to merge.
        $ig->{already} = 1;
    } elsif ( !$is_group && !_is_ancestor( $t, $br ) ) {
        if ( ( AAPP::Config::get('aapp.autoRebase') // 'false' ) ne 'true' || !-d $wt ) {
            return ig_release( $ig, RETURN_FAIL, "'$br' does not contain '$t'; rebase it first: aapp plan rebase $pid" );
        }
        AAPP::Logger::print_msg( RETURN_OK, "[Integrate] '$br' diverged from '$t'; attempting automated clean rebase...", 1 );
        require AAPP::Rebase;
        my ( $rb_rc, $rb_why ) = AAPP::Rebase::rebase_onto( $wt, $t, $pid, "aapp plan rebase $pid" );
        if ( $rb_rc != RETURN_OK ) {
            AAPP::Logger::print_msg( $rb_rc, $rb_why, 1 );
            return ig_release( $ig, RETURN_FAIL, "Automated rebase encountered merge conflicts; rebase it first: aapp plan rebase $pid" );
        }
        AAPP::Cache::forget($pf);
        AAPP::Logger::print_msg( RETURN_OK, "[Integrate] Successfully rebased '$br' onto '$t' (0 conflicts).", 1 );
        $ig->{auto_rebased} = 1;
    }
    $ig->{parent_old} = full_sha("refs/heads/$t");
    my $holder = branch_worktree($t);
    if ( defined $holder && ( AAPP::Git::Index::has_changes( { dir => $holder, untracked => 0 } ) )[1] ) {
        return ig_release( $ig, RETURN_FAIL, "The checkout in $holder has uncommitted changes; integration fast-forwards '$t' there." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : return ig_release($ig, RETURN_FAIL, $message)
# Purpose   : Releases the parent's integration lock when this run holds it.
# Returns   : The values given after $ig, as given.
sub ig_release
{
    my ( $ig, @result ) = @_;
    if ( $ig->{locked} ) {
        AAPP::Paths::lock_release("integrate/$ig->{target_br}");
        $ig->{locked} = 0;
    }
    return wantarray ? @result : $result[0];
}

# Usage     : my $text = ig_message($plan_file, 'P-12', $target, $last_commit)
# Purpose   : The squash commit's message: 'feat: <title> (<id>)', the changelog text, the lineage
#             trailers, and the attribution of the plan's last commit.
# Returns   : The message.
sub ig_message
{
    my ( $pf, $pid, $target, $last ) = @_;
    my $title = title_of($pf);
    my ( $m_rc, $max ) = AAPP::Config::subject_max_len();
    if ( $m_rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, $max, 1 );
        $max = DEFAULT_SUBJECT_MAX_LEN;
    }
    my $subject = "feat: $title ($pid)";
    if ( length($subject) > $max ) {
        $subject = 'feat: ' . substr( $title, 0, $max - length($pid) - 13 ) . "... ($pid)";
    }
    my ( undef, $text ) = AAPP::Doc::Head->plan_doc($pf)->changelog_decl();
    my @lines = ($subject);
    push @lines, '', $text if defined $text;
    push @lines, '', "Plan-ID: $pid", "Plan-Parent: $target", 'Base-Branch: ' . ( AAPP::State::dev_branch() // '' );
    my ( undef, $body )     = AAPP::Git::History::message($last);
    my ( undef, $trailers ) = AAPP::Git::History::parse_trailers("$body\n");
    push @lines, grep {/^AI-(?:Agent|Vendor|Model):/} @{$trailers};
    return join( "\n", @lines ) . "\n";
}

# Usage     : my $sq = sq_decide($plan_file, 'P-12', $is_group, $is_issue_plan, $ig)
# Purpose   : Whether the plan is squashed now: where the setup is squash, and for a plan made for an
#             issue whatever the setup; not a group, not one commit of this plan already.
# Returns   : Hash ref {do, br, wt, target, base}.
sub sq_decide
{
    my ( $pf, $pid, $is_group, $is_issue, $ig ) = @_;
    my %sq = ( do => 0 );
    if ($is_group) {
        return \%sq;
    }
    my ( $wt, $br ) = worktree_abs($pf);
    if ( !defined $br || !_ref_exists("refs/heads/$br") ) {
        return \%sq;
    }
    @sq{qw(br wt)} = ( $br, $wt );
    if ( !$is_issue && !( $ig->{do} && $ig->{mode} eq 'squash' ) ) {
        return \%sq;
    }
    if ( $ig->{already} ) {
        return \%sq;
    }
    my $t = $ig->{target_br} // AAPP::Doc::Head->plan_doc($pf)->base_branch();
    if ( !defined $t || !_ref_exists("refs/heads/$t") ) {
        return \%sq;
    }
    my ( undef, $base ) = AAPP::Git::History::merge_base( $t, $br );
    if ( $base eq '' || ( full_sha($br) // '' ) eq $base ) {
        return \%sq;
    }
    @sq{qw(target base)} = ( $t, $base );
    my ( undef, $count ) = AAPP::Git::History::count("$base..$br");
    my ( undef, $last )  = AAPP::Git::History::message($br);
    if ( $count == 1 && grep { $_ eq "Plan-ID: $pid" } split( /\n/, $last ) ) {
        return \%sq;
    }
    $sq{do} = 1;
    return \%sq;
}

# Usage     : my $rc = sq_move($sq, $commit)
# Purpose   : The plan branch points at <commit>; its worktree, whose files are the same, follows.
# Returns   : RETURN_OK, or RETURN_FAIL.
sub sq_move
{
    my ( $sq, $commit ) = @_;
    if ( -d ( $sq->{wt} // '' ) && ( AAPP::Git::Refs::current_branch( { dir => $sq->{wt} } ) )[1] eq $sq->{br} ) {
        my ($moved) = AAPP::Git::Tree::reset_soft( $commit, { dir => $sq->{wt} } );
        return $moved;
    }
    my ($moved) = AAPP::Git::Refs::update_ref( "refs/heads/$sq->{br}", $commit );
    return $moved;
}

# Usage     : my ( $rc, $message ) = sq_run($plan_file, 'P-12', $sq)
# Purpose   : Makes the one commit (the plan's tree on its base, the squash message) and moves the
#             branch to it; the notes follow; the squash is a step line. Sets old and new. A failure
#             leaves the branch as it was.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub sq_run
{
    my ( $pf, $pid, $sq ) = @_;
    $sq->{old} = full_sha("refs/heads/$sq->{br}");
    if ( !defined $sq->{old} ) {
        return ( RETURN_FAIL, "'$sq->{br}' does not resolve to a commit; nothing is archived." );
    }
    my ( $s_rc, $sign ) = AAPP::Config::get_bool( 'commit.gpgsign', 0 );
    if ( $s_rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, $sign, 1 );
        $sign = 0;
    }
    my ( $ok, $new ) = AAPP::Git::Index::commit_tree( "$sq->{old}^{tree}", [ $sq->{base} ], ig_message( $pf, $pid, $sq->{target}, $sq->{old} ), { sign => $sign } );
    if ( $ok != RETURN_OK || sq_move( $sq, $new ) != RETURN_OK ) {
        my $why = AAPP::Git::last_error();
        AAPP::Logger::print_msg( RETURN_WARN, "'$sq->{br}' could not be put back to $sq->{old}.", 1 ) if sq_move( $sq, $sq->{old} ) != RETURN_OK;
        return ( RETURN_FAIL,
            "The plan's commits could not be squashed into one on '$sq->{br}'; the branch is as it was and nothing is archived."
                . ( $why ne '' ? "\n   git: $why" : '' ) );
    }
    $sq->{new} = short_sha($new);
    AAPP::CommitRecord::record_step($new);
    carry_notes( $sq->{old}, $sq->{base}, $new );
    AAPP::Logger::print_msg( RETURN_OK, "[Squash] $sq->{br} is one commit now ($sq->{new}, on " . short_sha( $sq->{base} ) . ').', 1 );
    return ( RETURN_OK, '' );
}

# Usage     : sq_restore($sq)
# Purpose   : The plan branch back at its former tip (the archive failed); a branch it cannot move back
#             is a warning step.
# Returns   : RETURN_OK.
sub sq_restore
{
    my ($sq) = @_;
    if ( defined $sq->{old} && sq_move( $sq, $sq->{old} ) != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "Could not put '$sq->{br}' back at $sq->{old}; do it with 'git branch -f $sq->{br} $sq->{old}'.", 1 );
    }
    return RETURN_OK;
}

# Usage     : my ( $rc, $message ) = sq_correct_records($done_file, 'P-12', $sq)
# Purpose   : An archived plan squashed later names its new commit: its Commits, its archive ledger line
#             and its closed issue's archived row, in one plans commit; the records are a step line.
# Returns   : (RETURN_OK, ''), or (rc, message).
sub sq_correct_records
{
    my ( $pf, $pid, $sq ) = @_;
    my $plans = AAPP::State::plans_root();
    my $bname = File::Basename::basename($pf);
    my $old   = ( AAPP::Doc::Head->plan_doc($pf)->commits() )[-1];
    my ( $w_rc, $w_why ) = write_plan_commits( $pf, $sq->{new} );
    if ( $w_rc != RETURN_OK ) {
        return ( $w_rc, $w_why );
    }
    my @paths  = ("done/$bname");
    my $ledger = AAPP::Paths::archive_ledger($plans);
    require AAPP::Ledger::Archive;
    require AAPP::Ledger::Issues;
    my $row = defined $old && -f $ledger ? eval { AAPP::Ledger::Archive::find_by_id( $ledger, $pid ) } : undef;
    if ( defined $row && $row->{commit} eq $old ) {
        my ( $s_rc, $s_why ) = eval { AAPP::Ledger::Archive::plan_commit_swap( $ledger, $pid, $old, $sq->{new} ) };
        if ( !defined $s_rc || $s_rc != RETURN_OK ) {
            return ( RETURN_ERROR, "Could not name $sq->{new} for $pid in $AAPP::Paths::LEDGER_FILES{archive_ledger}: " . ( $s_why // $@ ) =~ s/\n\z//r );
        }
        push @paths, $AAPP::Paths::LEDGER_FILES{archive_ledger};
    }
    my $n       = target_issue($pf);
    my $archive = AAPP::Paths::issues_archive($plans);
    require AAPP::Issue;
    my $issue = defined $n && defined $old ? eval { AAPP::Issue::ledger_issue( $archive, $n ) } : undef;
    if ( defined $issue && index( $issue->{commit}, $old ) >= 0 ) {
        my ( $c_rc, $c_why ) = eval { AAPP::Ledger::Issues::set_cell( $archive, $n, 'Target Commit / Release', "`$sq->{new}`" ) };
        if ( !defined $c_rc || $c_rc != RETURN_OK ) {
            return ( RETURN_ERROR, "Could not name $sq->{new} in the archived row of #$n: " . ( $c_why // $@ ) =~ s/\n\z//r );
        }
        push @paths, AAPP::Issue::ledger_commit_paths('archive');
    }
    require AAPP::CommitEngine;
    my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( "plan(record): record $sq->{new} for $pid", @paths );
    if ( $c_rc != RETURN_OK ) {
        return ( $c_rc, $c_why );
    }
    AAPP::Logger::print_msg( RETURN_OK, "Records: $pid and its issue name $sq->{new}.", 1 );
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = ig_land_ref($ig)
# Purpose   : Fast-forwards the parent to the plan branch as a compare-and-swap, in its checkout or on the
#             ref alone; a parent that moved meanwhile is refused, and one that did not land what was
#             checked (_landing_check) is put back.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub ig_land_ref
{
    my ($ig) = @_;
    my ( $t, $br ) = @{$ig}{qw(target_br plan_br)};
    my $new    = full_sha("refs/heads/$br");
    my $holder = branch_worktree($t);
    my $moved  = "[Integrate] Target branch '$t' moved concurrently (CAS mismatch); aborting integration.";
    if ( defined $holder ) {
        if ( ( full_sha( 'HEAD', $holder ) // '' ) ne $ig->{parent_old} ) {
            return ( RETURN_FAIL, $moved );
        }
        if ( ( AAPP::Git::Tree::merge( $br, { ff_only => 1, dir => $holder } ) )[0] != RETURN_OK ) {
            return ( RETURN_FAIL, "[Integrate] Could not fast-forward '$t' to '$br' in $holder; aborting integration: " . AAPP::Git::last_error() );
        }
    } elsif ( ( AAPP::Git::Refs::update_ref( "refs/heads/$t", $new, { old => $ig->{parent_old} } ) )[0] != RETURN_OK ) {
        return ( RETURN_FAIL, $moved );
    }
    my ( $c_rc, $c_why ) = _landing_check( $ig, $new );
    if ( $c_rc != RETURN_OK ) {
        ig_rollback_ref($ig);
        return ( RETURN_FAIL, $c_why );
    }
    $ig->{already} = 1;
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = _landing_check($ig, $landed)
# Purpose   : What landed is what 'done' checked ($ig->{tip}): that commit itself, or one commit of its
#             tree on the parent's old tip; the parent branch is at it, and it has its record.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub _landing_check
{
    my ( $ig, $landed ) = @_;
    my ( $t, $tip ) = @{$ig}{qw(target_br tip)};
    my $refused = "[Integrate] The landing on '$t' is refused and undone:";
    if ( ( full_sha("refs/heads/$t") // '' ) ne $landed ) {
        return ( RETURN_FAIL, "$refused the branch is not at " . substr( $landed, 0, 7 ) . '.' );
    }
    if ( $landed ne ( $tip // '' ) ) {
        my ( $o_rc, $object ) = AAPP::Git::History::commit_object($landed);
        my ($tree)  = $object =~ /^tree (\S+)$/m;
        my @parents = ( $object =~ s/\n\n.*//sr ) =~ /^parent (\S+)$/mg;
        my $checked = defined $tip ? full_sha("$tip^{tree}") : undef;
        if ( $o_rc != RETURN_OK || !defined $checked || $tree ne $checked || "@parents" ne $ig->{parent_old} ) {
            return ( RETURN_FAIL, "$refused " . substr( $landed, 0, 7 ) . ' is not the change that was checked' . ( defined $tip ? ' (' . substr( $tip, 0, 7 ) . ')' : '' ) . '.' );
        }
    }
    my ( $a_rc, $a_why ) = AAPP::CommitRecord::add($landed);
    if ( $a_rc != RETURN_OK ) {
        return ( RETURN_FAIL, "$refused $a_why" );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my @hashes = unrecorded_commits($plan_file, $target)
# Purpose   : A plan's commits without a record (AAPP::CommitRecord): those its Commits value lists, and
#             those on its own branch (a group's: its feature branch) that neither its base nor the
#             branch it lands on holds.
# Returns   : Full hashes, a listed one git does not know as it is written; empty without a record.
sub unrecorded_commits
{
    my ( $pf, $target ) = @_;
    my $doc     = AAPP::Doc::Head->plan_doc($pf);
    my @commits = $doc->commits();
    my $br      = ( worktree_abs($pf) )[1] // $doc->header('Feature Branch') // '';
    my ( $base, $parent ) = $doc->base();
    my @held = map {"refs/heads/$_"} grep { defined && $_ ne '' && $_ ne $br && _ref_exists("refs/heads/$_") } ( $parent, $target );
    push @held, $base if defined $base && defined full_sha("$base^{commit}");
    if ( $br ne '' && @held && _ref_exists("refs/heads/$br") ) {
        my ( $rc, $own ) = AAPP::Git::History::revs( "refs/heads/$br", { not => \@held } );
        if ( $rc != RETURN_OK ) {
            die "System: git cannot list the commits of $br: " . AAPP::Git::last_error() . "\n";
        }
        push @commits, @{$own};
    }
    return AAPP::CommitRecord::missing(@commits);
}

# Usage     : ig_rollback_ref($ig)
# Purpose   : The parent back at the tip it had before the fast-forward; a parent it cannot move back is
#             a warning step.
# Returns   : RETURN_OK.
sub ig_rollback_ref
{
    my ($ig) = @_;
    my ( $t, $old ) = @{$ig}{qw(target_br parent_old)};
    if ( !defined $t || !defined $old ) {
        return RETURN_OK;
    }
    my $holder = branch_worktree($t);
    my $back   = RETURN_OK;
    if ( defined $holder ) {
        ($back) = AAPP::Git::Tree::reset_hard( $old, { dir => $holder } );
    } else {
        my $cur = full_sha("refs/heads/$t");
        ($back) = AAPP::Git::Refs::update_ref( "refs/heads/$t", $old, { old => $cur } ) if defined $cur;
    }
    AAPP::Logger::print_msg( RETURN_WARN, "[Integrate] Could not put '$t' back to $old: " . AAPP::Git::last_error(), 1 ) if $back != RETURN_OK;
    return RETURN_OK;
}

# Usage     : my ( $rc, $message ) = ig_run($plan_file, 'P-12', $ig)
# Purpose   : After the archive: hands the branch to on-integrate, or reports the fast-forward (made
#             before the archive, or now on a retry); a group's CODEMAP sections; then the cleanup. Each
#             is a step line; CODEMAP sections that did not apply set codemap_failed and codemap_why.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub ig_run
{
    my ( $pf, $pid, $ig ) = @_;
    my ( $br, $t ) = @{$ig}{qw(plan_br target_br)};
    if ( $ig->{mode} eq 'hook' ) {
        my $data = hook_data( plan_id => AAPP::JSON::json_str($pid), plan_file => AAPP::JSON::json_str($pf), plan_branch => AAPP::JSON::json_str($br),
            target_branch => AAPP::JSON::json_str($t), worktree => AAPP::JSON::json_str( $ig->{wt} ) );
        if ( hook( 'on-integrate', $data ) != RETURN_OK ) {
            return ( RETURN_FAIL, "[Integrate] The on-integrate handler refused; $pid stays archived. Retry: aapp plan done $pid hook" );
        }
        AAPP::Logger::print_msg( RETURN_OK, "[Integrate] $br handed to the on-integrate handler (target $t); the branch and worktree are its to manage.", 1 );
        return ( RETURN_OK, '' );
    }
    if ( !$ig->{already} && !_is_ancestor( $br, $t ) ) {
        my ( $l_rc, $l_why ) = ig_land_ref($ig);
        if ( $l_rc != RETURN_OK ) {
            return ( RETURN_FAIL, "[Integrate] The $ig->{mode} into '$t' failed; $pid stays archived. Retry: aapp plan done $pid $ig->{mode}\n   $l_why" );
        }
    }
    AAPP::Logger::print_msg( RETURN_OK, "[Integrate] $br integrated into $t ($ig->{mode}, " . short_sha($t) . ').', 1 );
    @{$ig}{qw(codemap_failed codemap_why)} = ( 0, '' );
    if ( ( AAPP::Doc::Head->plan_doc($pf)->type() // '' ) eq 'group' ) {
        my $agents  = AAPP::Paths::resolve()->{primary_root} . '/.agents';
        my %old_tip = ( 'ARCHITECTURE.md' => $ig->{parent_old}, '.agents/CODEMAP.md' => full_sha( 'HEAD', $agents ) );
        my ( $m_rc, $m_why ) = group_done_codemap( $pf, $pid );
        @{$ig}{qw(codemap_failed codemap_why)} = ( 1, $m_why ) if $m_rc != RETURN_OK;
        group_docs_notify( $pid, $t, \%old_tip, { 'ARCHITECTURE.md' => full_sha("refs/heads/$t"), '.agents/CODEMAP.md' => full_sha( 'HEAD', $agents ) } );
    }
    if ( $ig->{noclean} || ( AAPP::Config::get('aapp.integrateCleanup') // '' ) eq 'false' ) {
        AAPP::Logger::print_msg( RETURN_OK, '[Cleanup] Worktree and branch kept (cleanup off).', 1 );
        return ( RETURN_OK, '' );
    }
    ig_cleanup( $pid, $ig );
    return ( RETURN_OK, '' );
}

# Usage     : ig_cleanup('P-12', $ig)
# Purpose   : Removes the plan worktree and branch; sensitive ignored files refuse it (the integration
#             stands) unless quarantined or forced. Each outcome is a step line.
# Returns   : RETURN_OK; a cleanup that cannot run is a warning step.
sub ig_cleanup
{
    my ( $pid, $ig ) = @_;
    my ( $wt, $br, $t ) = @{$ig}{qw(wt plan_br target_br)};
    my $prim = AAPP::Paths::resolve()->{primary_root};
    my $rel  = AAPP::Paths::rel_path( $prim, $wt );
    my %at   = ( dir => $prim );
    # 'done' run inside the worktree it removes: the run leaves it first, for its later steps.
    my $cwd = Cwd::getcwd() // '';
    chdir($prim) if index( "$cwd/", "$wt/" ) == 0;
    if ( -d $wt ) {
        my @files = ignored_files($wt);
        if (@files) {
            if ( ( AAPP::Config::get('aapp.quarantineIgnored') // 'false' ) eq 'true' ) {
                my ( $rc, $failed ) = quarantine( $wt, $pid, @files );
                if ( $rc != RETURN_OK ) {
                    AAPP::Logger::print_msg( RETURN_WARN, "[Cleanup] Could not quarantine $failed; the worktree is kept.", 1 );
                    return RETURN_OK;
                }
            } elsif ( !$ig->{forceclean} ) {
                AAPP::Logger::print_msg( RETURN_WARN,
                          "[Cleanup] Removing $rel would delete ignored files: @files\n"
                        . "   The integration stands. Back them up, set aapp.quarantineIgnored true, or run:\n"
                        . "      aapp plan done $pid $ig->{mode} force-cleanup", 1 );
                return RETURN_OK;
            }
        }
        my ($removed) = AAPP::Git::Worktree::worktree_remove( $wt, \%at );
        ($removed) = AAPP::Git::Worktree::worktree_remove( $wt, { %at, force => 1 } ) if $removed != RETURN_OK && @files;
        if ( $removed != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, "[Cleanup] 'git worktree remove $rel' failed; the worktree is kept.", 1 );
            return RETURN_OK;
        }
    }
    # `git branch -d` checks against the current HEAD, not the target: checked here.
    my ( $a_rc, $in ) = AAPP::Git::History::is_ancestor( $br, $t, \%at );
    if ( $a_rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "[Cleanup] Could not check whether '$br' is in '$t': " . AAPP::Git::last_error() . '; the branch is kept.', 1 );
        return RETURN_OK;
    }
    if ( !$in ) {
        my ( undef, $ahead ) = AAPP::Git::History::revs( "$t..$br", \%at );
        my $n = scalar( @{$ahead} );
        AAPP::Logger::print_msg( RETURN_WARN,
                  "[Cleanup] '$br' has $n commit" . ( $n == 1 ? '' : 's' ) . " not in '$t'; the branch is kept so they are not lost.\n"
                . "   See them:  git log --oneline $t..$br\n"
                . "   Drop them: git branch -D $br", 1 );
        return RETURN_OK;
    }
    if ( ( AAPP::Git::Refs::branch_delete( $br, \%at ) )[0] != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "[Cleanup] Could not delete '$br'.", 1 );
        return RETURN_OK;
    }
    AAPP::Logger::print_msg( RETURN_OK, "[Cleanup] Removed worktree $rel and branch $br.", 1 );
    issues_follow_branch( $br, $t );
    return RETURN_OK;
}

# Usage     : issues_follow_branch('plan/P1-x', 'develop')
# Purpose   : The open issues that targeted a branch the kit has just removed target its parent, in one
#             commit; the outcome is a step line.
# Returns   : RETURN_OK; a failure is a warning step.
sub issues_follow_branch
{
    my ( $old, $parent ) = @_;
    if ( !defined $old || $old eq '' || !defined $parent || $parent eq '' ) {
        return RETURN_OK;
    }
    require AAPP::Issue;
    require AAPP::CommitEngine;
    my ( $rc, @ids ) = AAPP::Issue::issue_move_branch( $old, $parent );
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "Could not retarget the issues of '$old'; set them with 'aapp issue branch <num> $parent'.\n   $ids[0]", 1 );
        return RETURN_OK;
    }
    if ( !@ids ) {
        return RETURN_OK;
    }
    my $moved = join( ' ', map {"#$_"} @ids );
    my @paths = AAPP::Issue::ledger_commit_paths('issues');
    my ( $c_rc, $c_why ) = @paths ? AAPP::CommitEngine::plans_commit( 'issue(branch): retarget issues of a removed branch', @paths ) : ( RETURN_OK, '' );
    if ( $c_rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN,
            "$moved now target '$parent' in ISSUES.md, uncommitted; commit with 'aapp issue commit \"<msg>\"'.\n   $c_why", 1 );
        return RETURN_OK;
    }
    AAPP::Logger::print_msg( RETURN_OK, "$moved targeted '$old', which is removed; now '$parent'.", 1 );
    return RETURN_OK;
}

# Usage     : my ( $rc, $message ) = write_plan_field($plan_file, 'Base', $value)
# Purpose   : Sets a doc-header value (AAPP::Doc::Head::set_header); an empty value leaves an optional
#             item out and writes a mandatory one empty.
# Returns   : plan_edit's (rc, message).
sub write_plan_field
{
    my ( $pf, $field, $value ) = @_;
    return plan_edit( $pf, sub { $_[0]->set_header( $field, $value ) } );
}

# Usage     : my $rc = write_active_buffer('#12', $buffer_file)
# Purpose   : Binds a plan in a worktree's active-plan buffer; the value it held moves to '<buffer>.prev'.
# Returns   : RETURN_OK, or RETURN_ERROR when the buffer or '<buffer>.prev' cannot be written.
sub write_active_buffer
{
    my ( $id, $buf ) = @_;
    File::Path::make_path( File::Basename::dirname($buf), { error => \my $err } );
    my $cur = buffer_value($buf);
    if ( $cur ne '' && $cur ne $id && release_buffer($buf) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    open( my $out, '>', $buf ) or return RETURN_ERROR;
    print {$out} "$id\n";
    close($out);
    return RETURN_OK;
}

# Usage     : my ( $rc, $message ) = link_kit($worktree, 'Issue', $branch [, { primary_root => $dir, common_dir => $git }])
# Purpose   : Links .githooks, .agents, .plans and .claude from the primary checkout (this repository's,
#             or the one given) into a worktree (relative links), each and the worktree's top folder
#             listed in info/exclude; a link that is already there is kept.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub link_kit
{
    my ( $wt, $label, $branch, $repository ) = @_;
    my $paths   = $repository // AAPP::Paths::resolve();
    my $prim    = $paths->{primary_root};
    my $exclude = "$paths->{common_dir}/info/exclude";
    File::Path::make_path( File::Basename::dirname($exclude), { error => \my $err } );
    my @want;
    if ( index( $wt, "$prim/" ) == 0 ) {
        my ($top) = split( m{/}, substr( $wt, length($prim) + 1 ) );
        push @want, "/$top" if defined $top && $top ne '';
    }
    push @want, map {"/$_"} @KIT_LINKS;
    my %have;
    if ( open( my $in, '<', $exclude ) ) {
        %have = map { chomp; $_ => 1 } <$in>;
        close($in);
    }
    if ( my @add = grep { !$have{$_} } @want ) {
        open( my $out, '>>', $exclude ) or return ( RETURN_FAIL, "Cannot write $exclude." );
        print {$out} map {"$_\n"} @add;
        close($out);
    }
    foreach my $l (@KIT_LINKS) {
        my $target = AAPP::Paths::rel_path( $wt, "$prim/$l" );
        if ( !-e "$prim/$l" || ( -l "$wt/$l" && readlink("$wt/$l") eq $target ) ) {
            next;
        }
        if ( -e "$wt/$l" || -l "$wt/$l" ) {
            return ( RETURN_FAIL, "Cannot link $l into the worktree: '$branch' already has $l there." );
        }
        if ( !symlink( $target, "$wt/$l" ) ) {
            return ( RETURN_FAIL, "Cannot link $l into the worktree." );
        }
    }
    return ( RETURN_OK, '' );
}

# Usage     : carry_notes($old_tip, $base, $new)
# Purpose   : A squash's git notes: the attribution note (refs/notes/ai) of the last replaced commit, and
#             every replaced commit's refs/notes/commits note in order, onto the one new commit.
# Returns   : RETURN_OK.
sub carry_notes
{
    my ( $old, $base, $new ) = @_;
    my ($copied) = AAPP::Git::History::notes_copy( 'refs/notes/ai', $old, $new, { force => 1 } );
    # A commit with no attribution note fails the copy; only a note that did not follow is reported.
    if ( $copied != RETURN_OK && ( AAPP::Git::History::notes_show( 'refs/notes/ai', $old ) )[1] ne '' ) {
        AAPP::Logger::print_msg( RETURN_WARN, 'Could not carry the attribution note of ' . substr( $old, 0, 7 ) . ' onto ' . substr( $new, 0, 7 ) . '.', 1 );
    }
    my ( undef, $list ) = AAPP::Git::History::revs("$base..$old");
    foreach my $c ( @{$list} ) {
        my ( undef, $text ) = AAPP::Git::History::notes_show( 'refs/notes/commits', $c );
        if ( $text eq '' ) {
            next;
        }
        my ($appended) = AAPP::Git::History::notes_add( 'refs/notes/commits', $new, $text, { append => 1 } );
        if ( $appended != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, 'Could not carry the note of ' . substr( $c, 0, 7 ) . ' onto ' . substr( $new, 0, 7 ) . '.', 1 );
        }
    }
    return RETURN_OK;
}

# Usage     : my ( $wt, $wt_rel ) = group_worktree_path('P-9')
# Purpose   : A group's worktree: .workspace/P<n> in the primary checkout.
# Returns   : (absolute path, path relative to the primary checkout).
sub group_worktree_path
{
    my ($gid) = @_;
    my $rel = '.workspace/P' . ( $gid =~ s/^P-//r );
    return ( AAPP::Paths::resolve()->{primary_root} . "/$rel", $rel );
}

# Usage     : my ( $rc, $message, $created ) = group_worktree('P-9', 'feature/x', 'Done Refusal')
# Purpose   : The group's worktree on its feature branch: added when missing, the kit linked into it
#             either way (a worktree made by hand gets the links it lacks).
# Returns   : (RETURN_OK, '', created 0|1), or (RETURN_FAIL, message, created 0|1).
sub group_worktree
{
    my ( $gid, $fb, $label ) = @_;
    my ( $wt, $wt_rel ) = group_worktree_path($gid);
    my $created = 0;
    if ( !-d $wt ) {
        if ( ( AAPP::Git::Worktree::worktree_add( $wt, $fb ) )[0] != RETURN_OK ) {
            return ( RETURN_FAIL, "git worktree add failed for '$wt_rel': " . AAPP::Git::last_error(), 0 );
        }
        $created = 1;
    }
    my ( $l_rc, $l_why ) = link_kit( $wt, $label, $fb );
    return ( $l_rc, $l_why, $created );
}

# Usage     : my ( $rc, $conflicts ) = group_merge_parent($group_plan_file, { keep => 1 })
# Purpose   : Merges a group's parent branch into its feature branch. Works in the worktree that has the
#             feature branch checked out (only when it is clean), or in a temporary one. A conflict is
#             aborted; with 'keep', one in the worktree holding the branch is left there to resolve.
# Returns   : (RETURN_OK, []) when the feature branch holds its parent; (RETURN_FAIL, the conflicting
#             paths) otherwise, nothing changed unless kept.
sub group_merge_parent
{
    my ( $gf, $opt ) = @_;
    my $gdoc   = AAPP::Doc::Head->plan_doc($gf);
    my $fb     = $gdoc->header('Feature Branch') // '';
    my $parent = $gdoc->base_branch();
    my $has    = $fb ne '' ? _ref_exists("refs/heads/$fb") : 0;
    my $pref   = defined $parent ? AAPP::State::branch_ref($parent) : undef;
    if ( !$has || !defined $pref ) {
        return ( RETURN_FAIL, [] );
    }
    if ( _is_ancestor( $pref, $fb ) ) {
        return ( RETURN_OK, [] );
    }
    my $holder = branch_worktree($fb);
    if ( defined $holder ) {
        my ( $ok, $dirty ) = AAPP::Git::Index::has_changes( { dir => $holder, untracked => 0 } );
        if ( $ok != RETURN_OK || $dirty ) {
            return ( RETURN_FAIL, [] );
        }
        return _merge_in( $holder, $pref, $opt );
    }
    my $tmp = File::Temp::tempdir( 'aapp-group-XXXXXX', TMPDIR => 1 );
    rmdir($tmp);
    my ($added) = AAPP::Git::Worktree::worktree_add( $tmp, $fb );
    if ( $added != RETURN_OK ) {
        return ( RETURN_FAIL, [] );
    }
    my ( $rc, $conflicts ) = _merge_in( $tmp, $pref );
    my ($removed) = AAPP::Git::Worktree::worktree_remove( $tmp, { force => 1 } );
    if ( $removed != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "Could not remove '$tmp'; remove it with 'git worktree remove --force $tmp'.", 1 );
    }
    return ( $rc, $conflicts );
}

# Usage     : my $path = branch_worktree('feature/x')
# Purpose   : The worktree that has a branch checked out.
# Returns   : The path, or undef when none has.
sub branch_worktree
{
    my ($branch) = @_;
    my ($entry) = grep { $_->{branch} eq $branch } _worktrees();
    return defined $entry ? $entry->{path} : undef;
}

# ------------------------------------------------------------------------------
# Restore: an aborted plan back to the Incubator
# ------------------------------------------------------------------------------


# Usage     : my ($rc, $r) = plan_restore('P-12', 'needed after all')
# Purpose   : Moves an aborted plan back to current/ as Under Review, in no group (it rejoins one with
#             'aapp group add'), relinks its issue and drops its aborted ledger row, in one plans commit;
#             every refusal comes first.
# Returns   : (RETURN_OK, {id, file, from, issue}), or (RETURN_FAIL, message).
sub plan_restore
{
    my ( $query, $reason ) = @_;
    my $plans = AAPP::State::plans_root();
    my ( $a_rc, $af ) = plan_file( $query, 'restore', 'aborted' );
    if ( $a_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $af );
    }
    my $bname = File::Basename::basename($af);
    my $pid   = id_of($af);
    my ($slug) = $bname =~ /^P[0-9]+-(.+)\.md$/;
    $slug //= $bname;
    my @busy = grep { id_of($_) eq $pid || File::Basename::basename($_) =~ /^P[0-9]+-\Q$slug\E\.md$/ } current_files();
    if (@busy) {
        return ( RETURN_FAIL, "$pid cannot come back: current/" . File::Basename::basename( $busy[0] ) . ' has its id or slug.' );
    }
    if ( ( AAPP::Doc::Head->plan_doc($af)->type() // '' ) eq 'group' ) {
        return ( RETURN_FAIL, "$pid is a group plan; its members were aborted with it. Restore them one by one." );
    }
    require AAPP::Issue;
    my $issue = target_issue($af);
    $issue = undef if defined $issue && index( ( AAPP::Issue::issue_row($issue) // { link => '' } )->{link}, "](aborted/$bname)" ) < 0;
    my @paths = ( "aborted/$bname", "current/$bname", $AAPP::Paths::LEDGER_FILES{aborted_ledger} );
    push @paths, AAPP::Issue::ledger_commit_paths( 'issues', 'roadmap' ) if defined $issue;
    my ( undef, $dirty ) = AAPP::Git::Index::status( { dir => $plans, paths => \@paths } );
    if ( @{$dirty} ) {
        return ( RETURN_FAIL, "Uncommitted changes in files the restore writes:\n" . join( "\n", map {"   $_->{xy} $_->{path}"} @{$dirty} ) );
    }
    my %snap = map { $_ => snapshot("$plans/$_") } grep { -f "$plans/$_" } @paths;
    my $undo = sub {
        my ($why) = @_;
        if ( -e "$plans/current/$bname" && !-e $af ) {
            my ( $m_rc, $m_why ) = plan_move( "$plans/current/$bname", $af );
            AAPP::Logger::print_msg( RETURN_WARN, $m_why, 1 ) if $m_rc != RETURN_OK;
        }
        rollback_files( $plans, \%snap );
        require AAPP::CommitEngine;
        my ( $unstaged, $u_why ) = AAPP::CommitEngine::plans_unstage( \@paths );
        AAPP::Logger::print_msg( RETURN_WARN, "Could not unstage @paths: $u_why", 1 ) if $unstaged != RETURN_OK;
        return ( RETURN_FAIL, $why );
    };
    my $cf = "$plans/current/$bname";
    my ( $m_rc, $m_why ) = plan_move( $af, $cf );
    if ( $m_rc != RETURN_OK ) {
        return ( $m_rc, "Cannot move aborted/$bname to current/.\n   $m_why" );
    }
    my ( $e_rc, $e_why ) = _restore_edits( $cf, $reason );
    if ( $e_rc == RETURN_OK
        && ( _aborted_drop( AAPP::Paths::aborted_ledger($plans), $bname ) != RETURN_OK
            || ( defined $issue && !defined ledger_relink( "aborted/$bname", "current/$bname" ) ) ) )
    {
        ( $e_rc, $e_why ) = ( RETURN_ERROR, '' );
    }
    if ( $e_rc == RETURN_OK && defined $issue ) {
        ( $e_rc, $e_why ) = AAPP::Issue::mark_planned( $issue, "[$pid](current/$bname)" );
    }
    if ( $e_rc != RETURN_OK ) {
        return $undo->( 'Writing the restore failed; nothing changed.' . ( $e_why ne '' ? "\n   $e_why" : '' ) );
    }
    my ( undef, $states ) = AAPP::Git::Index::status( { dir => $plans, paths => \@paths } );
    my %touched = map { ( $_->{path} => 1, ( $_->{orig} ne '' ? ( $_->{orig} => 1 ) : () ) ) } @{$states};
    my @changed = grep { $touched{$_} } @paths;
    require AAPP::CommitEngine;
    my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( "plan(restore): restore $pid from aborted/", @changed );
    if ( $c_rc != RETURN_OK ) {
        return $undo->("The restore commit failed; the plan is back in aborted/. Run 'aapp plan restore $pid' again.\n   $c_why");
    }
    return ( RETURN_OK, { id => $pid, file => "current/$bname", from => "aborted/$bname", issue => $issue } );
}

# Usage     : my ( $rc, $message ) = _restore_edits($plan_file, $reason)
# Purpose   : The restored plan's doc header as a draft's (the values of %RESTORE_RESET set, the others
#             kept) without its Group, and its change log naming the aborted run's commits.
# Returns   : (RETURN_OK, ''), or (rc, message).
sub _restore_edits
{
    my ( $cf, $reason ) = @_;
    my $status = AAPP::Config::plan_status_render('under-review');
    if ( !defined $status ) {
        return ( RETURN_ERROR, "No status renders as 'under-review'." );
    }
    my $today = today();
    my %value = ( %RESTORE_RESET, 'Status' => $status, 'Last Refined' => $today, 'Group' => undef );
    return plan_edit(
        $cf,
        sub {
            my ($doc) = @_;
            my $commits = $doc->header('Commits') // '';
            $doc->set_header( $_, $value{$_} ) foreach sort keys %value;
            my $earlier = $commits ne '' && $commits ne 'none' ? "; earlier commits: $commits" : '';
            $doc->change_log_add( $today, "Plan restored: $reason$earlier" );
            return 1;
        }
    );
}

# Usage     : my $rc = _aborted_drop($ledger_file, 'P12-x.md')
# Purpose   : Takes the plan's row out of the aborted ledger (AAPP::Ledger::Aborted::drop); its link names
#             a file that moved back.
# Returns   : RETURN_OK (also without a ledger or a row), or RETURN_ERROR.
sub _aborted_drop
{
    my ( $led, $bname ) = @_;
    require AAPP::Ledger::Aborted;
    if ( !-f $led || !grep { $_->{link} eq $bname } AAPP::Ledger::Aborted::plans($led) ) {
        return RETURN_OK;
    }
    my ($rc) = eval { AAPP::Ledger::Aborted::drop( $led, $bname ) };
    return defined $rc && $rc == RETURN_OK ? RETURN_OK : RETURN_ERROR;
}

# Usage     : my ( $rc, $conflicts ) = _merge_in($worktree, $ref, { keep => 1 })
# Purpose   : Merges a ref in a worktree, no hooks, no editor; a conflict is aborted, or kept with 'keep'.
#             The merge commit gets its record; a merge that only moved the branch forward made none.
# Returns   : (RETURN_OK, []), or (RETURN_FAIL, the conflicting paths).
sub _merge_in
{
    my ( $wt, $ref, $opt ) = @_;
    my $before = full_sha( 'HEAD', $wt ) // '';
    my ( $rc, $conflicts ) = AAPP::Git::Tree::merge( $ref, { hooks => 0, dir => $wt, keep => $opt->{keep} } );
    if ( $rc == RETURN_OK ) {
        my $head = full_sha( 'HEAD', $wt ) // '';
        AAPP::CommitRecord::record_step($head) if $head ne $before && $head ne ( full_sha("$ref^{commit}") // '' );
    }
    return ( $rc, $conflicts );
}

1;
