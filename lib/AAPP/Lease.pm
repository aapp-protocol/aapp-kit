package AAPP::Lease;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd            ();
use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR LOCK_AGE_MARGIN);
use AAPP::Cache      ();
use AAPP::Doc        ();
use AAPP::Git        ();
use AAPP::Git::History ();
use AAPP::JSON       ();
use AAPP::LockBroker ();
use AAPP::Logger     ();
use AAPP::Paths      ();
use AAPP::State      ();

# The one lease table (P-180): a file is leased to one command from its first write to its plans
# commit, through AAPP::LockBroker, one lock list per domain. Plan files lease in 'plans', ledger files
# in 'ledgers'.

# The lease domains: each a lock list <git common dir>/aapp-locker/<domain>.
our @DOMAINS = qw(plans ledgers);
my %DOMAIN = map { $_ => 1 } @DOMAINS;

# This process's leases: identity => { id, domain, token, file, snapshot (the bytes when the lease
# began, undef when the file did not exist), owner (the PID that took it), lent (a lease lent by a
# hook's verb), lender, adopted (a lent file's SHA-256 when this process took the loan) }.
our %LEASES;

# Usage     : my $list = lease_list('plans')
# Purpose   : A domain's lock list: <git common dir>/aapp-locker/<domain>.
# Returns   : The path, or undef outside a repository; dies on a domain not in @DOMAINS.
sub lease_list
{
    my ($domain) = @_;
    die "AAPP: unknown lease domain '" . ( $domain // '' ) . "' (one of @DOMAINS).\n" if !defined $domain || !$DOMAIN{$domain};
    my $common = AAPP::Paths::resolve()->{common_dir} // return;
    return "$common/aapp-locker/$domain";
}

# Usage     : my ( $rc, $message ) = commit_leases($plans_root, { approved => 1 }, @paths)
# Purpose   : Before a plans commit, the gate: every plan file and ledger file (AAPP::Paths::is_ledger_rel)
#             among the paths is held by this process, unchanged since its holder's last write (content
#             included); a file not leased yet is leased first (plans or ledgers), waiting while another
#             command holds it. Unless approved (aapp plan commit, amend decision, aapp issue commit,
#             aapp pickup commit: hand edits their own checks let through), the file was clean when its
#             lease was taken: its start hash is its committed version's (at its origin, for a moved
#             plan; a file never committed passes). A removed file needs its lease only.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub commit_leases
{
    my ( $plans, $opt, @paths ) = @_;
    foreach my $rel (@paths) {
        my $domain = AAPP::Doc::is_plan_rel($rel) ? 'plans' : AAPP::Paths::is_ledger_rel($rel) ? 'ledgers' : next;
        my $file   = "$plans/$rel";
        my $entry  = lease_of($file);
        if ( !-e $file ) {
            next;
        }
        if ( !$entry ) {
            my $l_rc;
            ( $l_rc, $entry ) = lease( $domain, $file );
            return ( $l_rc, $entry ) if $l_rc != RETURN_OK;
        }
        my ( $c_rc, $c_why ) = lease_check($entry);
        if ( $c_rc != RETURN_OK ) {
            return ( $c_rc, $c_why );
        }
        if ( !$opt->{approved} && !started_clean( $plans, $entry ) ) {
            return ( RETURN_FAIL, "$rel has uncommitted edits; " . _clean_hint( $rel, $file ) );
        }
    }
    return ( RETURN_OK, '' );
}

# Usage     : my $hint = _clean_hint('ISSUES.md', $file)
# Purpose   : How a file with hand edits gets committed (its approved channel) or put back.
# Returns   : The hint.
sub _clean_hint
{
    my ( $rel, $file ) = @_;
    if ( AAPP::Doc::is_plan_rel($rel) ) {
        require AAPP::Plan;
        return "commit them with 'aapp plan commit " . AAPP::Plan::id_of($file) . " \"<what changed>\"' first.";
    }
    return "commit them with 'aapp pickup commit \"<what changed>\"' first." if $rel eq $AAPP::Paths::PICKUP_FILE;
    return "commit them with 'aapp issue commit \"<what changed>\"' first."
        if grep { $rel eq AAPP::Paths::ledger_rel($_) } qw(issues_ledger issues_queue);
    return "put them back with 'git -C .plans restore -- $rel' first: a verb writes this file.";
}

# Usage     : if ( started_clean($plans_root, $lease_entry) ) { ... }
# Purpose   : Whether a leased file held its committed version when its lease was taken: the start hash
#             on its lock line against HEAD:<origin> in the plans worktree. A lent file is clean too when it
#             held its committed version when this process took the loan (the lender has just committed it).
#             A file with no committed version (a new draft) is clean.
# Returns   : 1 or 0.
sub started_clean
{
    my ( $plans, $entry ) = @_;
    my $line = AAPP::LockBroker::line_of( lease_list( $entry->{domain} ), $entry->{id} ) // return 0;
    my ( undef, $orel ) = AAPP::Doc::plans_rel( $entry->{origin} // $entry->{file} );
    return 0 if !defined $orel;
    my ( $rc, $blobs ) = AAPP::Git::History::show_many( ["HEAD:$orel"], { dir => $plans } );
    return 0 if $rc != RETURN_OK;
    my $committed = $blobs->{"HEAD:$orel"};
    return 1 if !defined $committed;
    require Digest::SHA;
    require Encode;
    my $hash = Digest::SHA::sha256_hex( Encode::encode( 'UTF-8', $committed ) );
    return ( grep { $hash eq ( $_ // '' ) } $line->{start}, $entry->{adopted} ) ? 1 : 0;
}

# Usage     : my $entry = lease_of($file)
# Purpose   : This process's lease on a file, in any domain: by its identity, else by its path (a
#             removed file, or the path a moved file left).
# Returns   : The entry, or undef.
sub lease_of
{
    my ($file) = @_;
    my $id = AAPP::LockBroker::identity($file);
    if ( defined $id && $LEASES{$id} ) {
        return $LEASES{$id};
    }
    my $abs = _abs_file($file);
    my ($entry) = grep { _abs_file( $_->{file} ) eq $abs } values %LEASES;
    ($entry) = grep { _abs_file( $_->{origin} ) eq $abs } values %LEASES if !$entry;
    return $entry;
}

# Usage     : if ( lease_held($file) ) { ... }
# Purpose   : Whether this process holds a lease on the file (its own or one lent to it).
# Returns   : 1 or 0.
sub lease_held
{
    my ($file) = @_;
    return defined lease_of($file) ? 1 : 0;
}

# Usage     : my ( $rc, $entry ) = lease('plans', $file)
# Purpose   : Leases a file to this process in a domain (or returns the lease it holds), waiting up to
#             AAPP::Paths::lock_wait for another holder; a stale holder's file is recovered from git
#             first. In 'plans', a file outside a plans root's plan folders is free: no list guards it.
# Returns   : (RETURN_OK, the lease entry), or (RETURN_FAIL, message).
sub lease
{
    my ( $domain, $file ) = @_;
    my $list = lease_list($domain);
    if ( $domain eq 'plans' && !AAPP::Doc::is_plan_file($file) ) {
        return ( RETURN_OK, { free => 1, domain => $domain, file => $file, origin => $file, snapshot => snapshot_read($file) } );
    }
    my $entry = lease_of($file);
    if ($entry) {
        if ( $entry->{lent} ) {
            my ( $a_rc, $a_why ) = lent_alive($entry);
            return ( $a_rc, $a_why ) if $a_rc != RETURN_OK;
        }
        return ( RETURN_OK, $entry );
    }
    if ( !defined $list ) {
        return ( RETURN_FAIL, "[Lock] Cannot lock $file: not in a git repository." );
    }
    my ( $answer, $value ) = AAPP::LockBroker::lock(
        $list, $file,
        AAPP::Paths::lock_wait(),
        {   command => lease_command(),
            max_age => AAPP::Paths::lock_max_age(),
            recover => \&lease_recover,
            notice  => sub { AAPP::Logger::print_msg( RETURN_WARN, "[Lock] $_[0]", 1 ) },
        }
    );
    if ( $answer eq 'timeout' ) {
        my $loan = AAPP::Paths::loan_note();
        return ( RETURN_FAIL, "[Lock] $file is held by $value. $loan" ) if $loan ne '';
        return ( RETURN_FAIL, "[Lock] $file is held by $value; waited " . AAPP::Paths::lock_wait() . "s. Retry when it finishes, or raise the limit with 'git config aapp.lockWait <seconds>'." );
    }
    if ( $answer ne 'token' ) {
        return ( RETURN_FAIL, "[Lock] Cannot lock $file: $value" );
    }
    my $id = AAPP::LockBroker::identity($file);
    $LEASES{$id} = { id => $id, domain => $domain, token => $value, file => $file, origin => $file, snapshot => snapshot_read($file), owner => $$, lent => 0 };
    return ( RETURN_OK, $LEASES{$id} );
}

# Usage     : my ( $rc, $message ) = lent_alive($entry)
# Purpose   : A lease lent to this process (a hook's aapp) still stands: its token is on the file's line
#             and the lender lives. A lent lease that ended is refused, never replaced by a lock.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub lent_alive
{
    my ($entry) = @_;
    my $line = AAPP::LockBroker::line_of( lease_list( $entry->{domain} ), $entry->{id} );
    if ( !$line || $line->{token} ne $entry->{token} || !AAPP::LockBroker::alive( $entry->{lender} ) ) {
        return ( RETURN_FAIL, "[Lock] The lease on $entry->{file} lent by PID $entry->{lender} has ended; nothing was written." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my $text = lease_command()
# Purpose   : How a lease names its holder: the command line of this process.
# Returns   : The text.
sub lease_command
{
    return join( ' ', 'aapp', @ARGV ) =~ s/\s+/ /gr;
}

# Usage     : lease_recover($file, $stale_line)
# Purpose   : The recovery of a gone holder's file: restored from its last commit when tracked, removed
#             when not (made or moved there by that holder). The restore writes the plans index, so it runs
#             under its lock; when it fails, the file stays as it is and the commit gate refuses it.
# Returns   : undef
sub lease_recover
{
    my ($file) = @_;
    my $dir  = File::Basename::dirname($file);
    my $name = File::Basename::basename($file);
    my ($tracked) = AAPP::Git::run_git( { dir => $dir }, 'ls-files', '--error-unmatch', '--', $name );
    if ( $tracked == 0 ) {
        require AAPP::CommitEngine;
        my ( $rc, $why ) = AAPP::CommitEngine::with_plans_index(
            sub {
                my ($code) = AAPP::Git::run_git( { dir => $dir }, 'restore', '--staged', '--worktree', '--', $name );
                return $code == 0 ? ( RETURN_OK, '' ) : ( RETURN_FAIL, AAPP::Git::last_error() );
            }
        );
        AAPP::Logger::print_msg( RETURN_WARN, "[Lock] $file was left by a command that is gone; " . ( $rc == RETURN_OK ? 'restored from its last commit.' : "it could not be restored: $why" ), 1 );
    } else {
        AAPP::Logger::print_msg( RETURN_WARN, "[Lock] $file was left by a command that is gone and was never committed; removed.", 1 );
        unlink($file);
    }
    AAPP::Cache::forget($file);
    return;
}

# Usage     : my ( $rc, $message ) = lease_check($entry)
# Purpose   : The entry's token still holds its file, unchanged since its last stamp (a lent lease skips
#             the state test: every change to it while lent is the hook's).
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub lease_check
{
    my ($entry) = @_;
    return ( RETURN_OK, '' ) if $entry->{free};
    my ( $ok, $why ) = AAPP::LockBroker::check( lease_list( $entry->{domain} ), $entry->{file}, $entry->{token}, { state => $entry->{lent} ? 0 : 1 } );
    if ( !$ok ) {
        return ( RETURN_FAIL, "[Lock] $why." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $entry ) = lease_checked('plans', $file)
# Purpose   : The lease on a file in a domain, taken or held, its token checked (lease, then
#             lease_check).
# Returns   : (RETURN_OK, the lease entry), or (RETURN_FAIL, message).
sub lease_checked
{
    my ( $domain, $file ) = @_;
    my ( $rc, $entry ) = lease( $domain, $file );
    return ( $rc, $entry ) if $rc != RETURN_OK;
    my ( $c_rc, $c_why ) = lease_check($entry);
    return ( $c_rc, $c_why ) if $c_rc != RETURN_OK;
    return ( RETURN_OK, $entry );
}

# Usage     : lease_stamp($entry)
# Purpose   : Records the file's state after this process's write.
# Returns   : RETURN_OK.
sub lease_stamp
{
    my ($entry) = @_;
    AAPP::LockBroker::stamp( lease_list( $entry->{domain} ), $entry->{file}, $entry->{token} ) if !$entry->{free};
    return RETURN_OK;
}

# Usage     : lease_drop($entry)
# Purpose   : Ends a lease: its line leaves its domain's lock list and the entry leaves the table.
# Returns   : undef
sub lease_drop
{
    my ($entry) = @_;
    AAPP::LockBroker::release( lease_list( $entry->{domain} ), $entry->{id}, $entry->{token} );
    delete $LEASES{ $entry->{id} };
    return;
}

# Usage     : lease_release(@files)
# Purpose   : Releases this process's own leases on the files, in any domain (a lent lease stays the
#             lender's).
# Returns   : The number released.
sub lease_release
{
    my (@files) = @_;
    my $n = 0;
    foreach my $file (@files) {
        my $entry = lease_of($file) // next;
        next if $entry->{lent} || $entry->{owner} != $$;
        lease_drop($entry);
        $n++;
    }
    return $n;
}

# Usage     : my @files = lease_files()
# Purpose   : The files this process holds its own leases on, in every domain.
# Returns   : The paths.
sub lease_files
{
    return map { $_->{file} } grep { !$_->{lent} && $_->{owner} == $$ } values %LEASES;
}

# Usage     : my $bytes = snapshot_read($file)
# Purpose   : A file's bytes, as a lease keeps them to restore.
# Returns   : The bytes; undef when it cannot be read.
sub snapshot_read
{
    my ($file) = @_;
    open( my $in, '<:raw', $file ) or return;
    my $bytes = do { local $/; <$in> } // '';
    close($in);
    return $bytes;
}

# Usage     : my ( $rc, $message ) = snapshot_write($file, $bytes)
# Purpose   : Writes a snapshot's bytes into a file in place (the inode kept), cutting it to their length.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, message).
sub snapshot_write
{
    my ( $file, $bytes ) = @_;
    my $fh;
    if ( !open( $fh, -e $file ? '+<:raw' : '>:raw', $file ) || !( print {$fh} $bytes ) || !truncate( $fh, length($bytes) ) || !close($fh) ) {
        return ( RETURN_ERROR, "Cannot write $file: $!" );
    }
    AAPP::Cache::forget($file);
    return ( RETURN_OK, '' );
}

# Usage     : my $abs = _abs_file($file)
# Purpose   : A file's path with its folder resolved (the file itself may be gone).
# Returns   : The path.
sub _abs_file
{
    my ($file) = @_;
    my $dir = Cwd::realpath( File::Basename::dirname($file) ) // File::Basename::dirname($file);
    return $dir . '/' . File::Basename::basename($file);
}

# Usage     : my @records = lease_records()
# Purpose   : The envelope of this process's leases, one record each (its own and those lent to it):
#             domain, identity, token, path, size, mtime, lender.
# Returns   : List of hash refs (empty when no lease is held).
sub lease_records
{
    my @records;
    foreach my $entry ( sort { $a->{id} cmp $b->{id} } values %LEASES ) {
        my ( $size, $mtime ) = AAPP::LockBroker::file_state( $entry->{file} );
        push @records, { domain => $entry->{domain}, identity => $entry->{id}, token => $entry->{token}, path => _abs_file( $entry->{file} ), size => $size, mtime => $mtime, lender => $entry->{lent} ? $entry->{lender} : $$ };
    }
    return @records;
}

# Usage     : my $json = lease_records_json(@records)
# Purpose   : The envelope as JSON (a list of objects): the payload's 'locks' and AAPP_LOCK_LEASES.
# Returns   : The JSON text.
sub lease_records_json
{
    my (@records) = @_;
    my @keys = qw(domain identity token path size mtime lender);
    return '[' . join( ', ', map { my $r = $_; '{' . join( ', ', map { AAPP::JSON::json_str($_) . ': ' . AAPP::JSON::json_str( $r->{$_} // '' ) } @keys ) . '}' } @records ) . ']';
}

# Usage     : my @records = lease_records_parse($json)
# Purpose   : The envelope back from its JSON: the records of a known domain.
# Returns   : List of hash refs; empty when the text is no list of records.
sub lease_records_parse
{
    my ($json) = @_;
    my ( $ok, $list ) = AAPP::JSON::decode( $json // '' );
    return () if !$ok || ref($list) ne 'ARRAY';
    return grep { ref($_) eq 'HASH' && $DOMAIN{ $_->{domain} // '' } && ( $_->{identity} // '' ) =~ /^[0-9]+:[0-9]+$/ } @{$list};
}

# Usage     : adopt_lent()
# Purpose   : In an aapp a hook runs: takes the leases its verb lent (AAPP_LOCK_LEASES) into the lease
#             table as lent, and removes the variable so nothing this process starts inherits it.
# Returns   : The number adopted.
sub adopt_lent
{
    my $json = delete $ENV{AAPP_LOCK_LEASES} // return 0;
    my $n = 0;
    foreach my $r ( lease_records_parse($json) ) {
        next if $LEASES{ $r->{identity} };
        $LEASES{ $r->{identity} } = { id => $r->{identity}, domain => $r->{domain}, token => $r->{token}, file => $r->{path}, origin => $r->{path}, snapshot => undef, owner => $r->{lender}, lent => 1, lender => $r->{lender},
            adopted => AAPP::LockBroker::file_hash( $r->{path} ) };
        $n++;
    }
    return $n;
}

# Usage     : my ($json, $timeout) = leases_lend($timeout)
# Purpose   : Before a hook call while leases are held: each lease refreshed (its age counts from the
#             hand-over), the hook's timeout capped below AAPP::Paths::lock_max_age (a notice when a
#             configured timeout is lowered).
# Returns   : (the envelope's JSON, the timeout); (undef, $timeout) when no lease is held.
sub leases_lend
{
    my ($timeout) = @_;
    my @records = lease_records();
    return ( undef, $timeout ) if !@records;
    AAPP::LockBroker::refresh( lease_list( $_->{domain} ), $_->{id}, $_->{token} ) foreach grep { !$_->{lent} } values %LEASES;
    my $cap = AAPP::Paths::lock_max_age() - LOCK_AGE_MARGIN;
    if ( $timeout =~ /^[0-9]+$/ && $timeout > $cap ) {
        AAPP::Logger::print_msg( RETURN_OK, "[Lock] The hook's timeout is lowered from ${timeout}s to ${cap}s while it holds the verb's locks.", 1 );
        $timeout = $cap;
    }
    return ( lease_records_json(@records), $timeout );
}

# Usage     : leases_back()
# Purpose   : After a hook returns: every leased file is read fresh and its present state stamped as
#             this process's own again (what the hook changed is the verb's to commit or roll back).
# Returns   : undef
sub leases_back
{
    foreach my $entry ( grep { !$_->{lent} && -e $_->{file} } values %LEASES ) {
        AAPP::Cache::forget( $entry->{file} );
        lease_stamp($entry);
    }
    return;
}

# Usage     : leases_end()
# Purpose   : At exit: every lease this process still owns (no commit took it) is restored to its
#             snapshot and released, so none of its writes rides along in another command's commit. A
#             lent lease, or one a parent process took, is left alone.
# Returns   : undef
sub leases_end
{
    return if !defined AAPP::Paths::resolve()->{common_dir};
    foreach my $entry ( values %LEASES ) {
        next if $entry->{lent} || $entry->{owner} != $$;
        if ( $entry->{file} ne $entry->{origin} && -e $entry->{file} ) {
            if ( defined $entry->{snapshot} ) {
                rename( $entry->{file}, $entry->{origin} );
            } else {
                unlink( $entry->{file} );
            }
        }
        if ( defined $entry->{snapshot} ) {
            snapshot_write( $entry->{origin}, $entry->{snapshot} );
        } elsif ( -e $entry->{origin} ) {
            unlink( $entry->{origin} );
        }
        lease_drop($entry);
    }
    return;
}

END {
    my $status = $?;
    leases_end() if %LEASES;
    $? = $status;
}

# An aapp run by a hook takes the leases its verb lent before anything writes.
adopt_lent() if defined $ENV{AAPP_LOCK_LEASES};

1;
