package AAPP::CommitEngine;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Temp ();
use Time::HiRes ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR PLANS_COMMIT_ATTEMPTS PLANS_COMMIT_RETRY_DELAY PLANS_INDEX_LOCK
    PLANS_INDEX_FIRST_STEP);
use AAPP::Cache ();
use AAPP::Logger ();
use AAPP::Paths ();
use AAPP::State ();
use AAPP::Git ();
use AAPP::Git::Index ();


# Set while this process runs code under the index lock: a nested call runs under the outer one's.
our $in_index = 0;

# Usage     : my ($rc, $message) = plans_commit('plan(refine): P-12 tick tasks', [{ approved => 1 },] 'current/P12-x.md')
# Purpose   : The one commit engine of the plans worktree: the plan files pass the gate first
#             (AAPP::Lease::commit_leases: every change came through the kit, unless 'approved' by an
#             approved channel), the attribution trailers the mode asks for are added, then exactly the
#             paths given are staged and committed under the index lock. The paths' leases end with it.
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, $message) when refused (no paths, the gate, strict
#             attribution without identity, the index lock held at the limit); (RETURN_ERROR, $message)
#             when git fails, its output in it.
sub plans_commit
{
    my ( $subject, @paths ) = @_;
    my $opt = ref( $paths[0] ) eq 'HASH' ? shift(@paths) : {};
    if ( !@paths ) {
        return _not_committed( RETURN_FAIL, $subject, [], 'plans_commit needs at least one path.' );
    }
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return _not_committed( RETURN_ERROR, $subject, \@paths, 'The .plans worktree was not found.' );
    }
    # The leases come first: they may wait for another command, which must find the index free.
    require AAPP::Lease;
    my ( $l_rc, $l_why ) = AAPP::Lease::commit_leases( $plans, $opt, @paths );
    if ( $l_rc != RETURN_OK ) {
        return _not_committed( RETURN_FAIL, $subject, \@paths, $l_why );
    }
    my $msg = File::Temp->new( TEMPLATE => 'aapp-msg-XXXXXX', TMPDIR => 1 );
    binmode( $msg, ':encoding(UTF-8)' );
    print {$msg} "$subject\n";
    close($msg);
    my ( $d_rc, $d_why ) = decorate_message( $msg->filename );
    if ( $d_rc != RETURN_OK ) {
        return _not_committed( RETURN_FAIL, $subject, \@paths, $d_why );
    }
    my $message = do {
        open( my $in, '<:encoding(UTF-8)', $msg->filename ) or die "AAPP: cannot read the message file: $!\n";
        local $/;
        <$in> // '';
    };
    my ( $rc, $got ) = with_plans_index( sub { return _stage_and_commit( $plans, $message, \@paths ) } );
    if ( $rc == RETURN_OK ) {
        AAPP::Cache::forget("$plans/$_") for @paths;
        AAPP::Lease::lease_release( map {"$plans/$_"} @paths );
    }
    # What a git hook changed in the files still leased is this command's to commit or roll back.
    AAPP::Lease::leases_back();
    if ( $rc != RETURN_OK ) {
        return _not_committed( $rc, $subject, \@paths, $got );
    }
    _log( 'ok', $subject, \@paths, $got );
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $sha) = _stage_and_commit($plans, $message, \@paths)
# Purpose   : Stages and commits the paths, under the index lock; the commit's git hooks are lent this
#             command's file leases. On failure the paths are unstaged, the work tree kept.
# Returns   : (RETURN_OK, the short commit id), or (RETURN_ERROR, $message).
sub _stage_and_commit
{
    my ( $plans, $message, $paths ) = @_;
    my ( $s_rc, $s_out ) = _index_step( sub { return AAPP::Git::Index::stage( $paths, { dir => $plans } ) } );
    if ( $s_rc != RETURN_OK ) {
        plans_unstage($paths);
        return ( RETURN_ERROR, "Cannot stage in $plans: @{$paths}: $s_out" );
    }
    my %env;
    if ( my @records = AAPP::Lease::lease_records() ) {
        $env{AAPP_LOCK_LEASES} = AAPP::Lease::lease_records_json(@records);
        utf8::encode( $env{AAPP_LOCK_LEASES} ) if utf8::is_utf8( $env{AAPP_LOCK_LEASES} );
    }
    my ( $c_rc, $sha ) = _index_step( sub { return AAPP::Git::Index::commit( $message, { dir => $plans, paths => $paths, short => 1, env => \%env } ) } );
    if ( $c_rc != RETURN_OK ) {
        plans_unstage($paths);
        return ( RETURN_ERROR, $sha );
    }
    return ( RETURN_OK, $sha );
}

# Usage     : my ($rc, $value) = _index_step(sub { return AAPP::Git::Index::stage(...) })
# Purpose   : One git step on the plans index, tried again while git's own index.lock exists: a person's
#             git or an editor holds it, which asks for no kit lock.
# Returns   : (RETURN_OK, the step's value), or (RETURN_ERROR, git's output).
sub _index_step
{
    my ($step) = @_;
    my $output = '';
    for my $attempt ( 1 .. PLANS_COMMIT_ATTEMPTS ) {
        my ( $rc, $value ) = $step->();
        if ( $rc == RETURN_OK ) {
            return ( RETURN_OK, $value );
        }
        $output = AAPP::Git::last_error();
        if ( $output !~ /index\.lock|Unable to create.*lock/i ) {
            return ( RETURN_ERROR, $output );
        }
        last if $attempt == PLANS_COMMIT_ATTEMPTS;
        AAPP::Logger::print_msg( RETURN_WARN, "The .plans index is locked; attempt $attempt of " . PLANS_COMMIT_ATTEMPTS . ', waiting.', 1 );
        Time::HiRes::sleep(PLANS_COMMIT_RETRY_DELAY);
    }
    return ( RETURN_ERROR, 'The .plans index is still locked after ' . PLANS_COMMIT_ATTEMPTS . " attempts.\n   $output" );
}

# Usage     : my ($rc, $value) = with_plans_index(sub { ...; return (RETURN_OK, $value) })
# Purpose   : Runs code that writes the index of the plans worktree, one command at a time. The innermost
#             lock: the code takes no lease and no other named lock. An aapp in a git hook of a commit made
#             here cannot queue behind it, so it is lent the lock (AAPP_PLANS_INDEX_LENDER) and runs at once.
# Returns   : What the code returns (its error is passed on, the lock let go); (RETURN_FAIL, $message), the
#             code not run, when the lock cannot be taken.
sub with_plans_index
{
    my ($code) = @_;
    if ( $in_index || AAPP::Paths::lock_lent(PLANS_INDEX_LOCK) ) {
        return $code->();
    }
    my ( $l_rc, $l_why ) = AAPP::Paths::lock_acquire( PLANS_INDEX_LOCK, undef, '.plans index', undef, PLANS_INDEX_FIRST_STEP );
    if ( $l_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $l_why );
    }
    local $in_index = 1;
    local $ENV{AAPP_PLANS_INDEX_LENDER} = $$;
    my @got;
    my $ok    = eval { @got = $code->(); 1 };
    my $error = $@;
    AAPP::Paths::lock_release(PLANS_INDEX_LOCK);
    if ( !$ok ) {
        die $error;
    }
    return @got;
}

# Usage     : my ($rc, $message) = plans_unstage(['current/P12-x.md'])
# Purpose   : Drops paths from the plans index back to HEAD, the work tree kept (no paths: the whole
#             index). With nothing staged there is no lock to wait for.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub plans_unstage
{
    my ($paths) = @_;
    my $plans = AAPP::State::plans_root();
    my ( $rc, $staged ) = AAPP::Git::Index::has_staged( { dir => $plans, paths => $paths } );
    if ( $rc == RETURN_OK && !$staged ) {
        return ( RETURN_OK, '' );
    }
    return with_plans_index(
        sub {
            my ($done) = AAPP::Git::Index::unstage( $paths, { dir => $plans } );
            return $done == RETURN_OK ? ( RETURN_OK, '' ) : ( RETURN_FAIL, AAPP::Git::last_error() );
        }
    );
}

# Usage     : return _not_committed($rc, $subject, \@paths, $message)
# Purpose   : Logs a plans commit that did not happen: 'refused' for RETURN_FAIL, else 'error'. Its
#             paths leave the .plans index, the work tree kept.
# Returns   : ($rc, $message).
sub _not_committed
{
    my ( $rc, $subject, $paths, $message ) = @_;
    my $plans = AAPP::State::plans_root();
    plans_unstage($paths) if @{$paths} && defined $plans && -d $plans;
    _log( $rc == RETURN_FAIL ? 'refused' : 'error', $subject, $paths, '' );
    return ( $rc, $message );
}

# Usage     : _log($status, $subject, \@paths, $sha)
# Purpose   : The commits log event of one plans commit.
# Returns   : 1
sub _log
{
    my ( $status, $subject, $paths, $sha ) = @_;
    AAPP::Logger::log_event( 'commits', 'plans', {
        status  => $status,
        subject => "$subject",
        paths   => [ map {"$_"} @{$paths} ],
        sha     => "$sha",
        len     => length( $subject // '' ),
    } );
    return 1;
}

# Usage     : my ($rc, $message) = decorate_message($file)
# Purpose   : Adds the AI-Agent/AI-Vendor/AI-Model trailers to a message file as aapp.aiAttribution asks
#             (AAPP::Attribution, the identity from AAPP_AGENT_NAME/VENDOR/MODEL or the worktree's keys).
# Returns   : (RETURN_OK, ''), or Attribution's (rc, $message): strict mode finds no identity, or the file
#             cannot be written.
sub decorate_message
{
    my ($file) = @_;
    require AAPP::Attribution;
    my $identity = AAPP::Attribution::resolve_ai_identity( $ENV{AAPP_AGENT_NAME}, $ENV{AAPP_AGENT_VENDOR}, $ENV{AAPP_AGENT_MODEL} );
    return AAPP::Attribution::attribution_decorate( $file, $identity );
}

1;
