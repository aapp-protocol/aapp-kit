package AAPP::CommitEngine;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Temp ();
use Time::HiRes ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR PLANS_COMMIT_ATTEMPTS PLANS_COMMIT_RETRY_DELAY);
use AAPP::Cache ();
use AAPP::Logger ();
use AAPP::State ();
use AAPP::Git ();
use AAPP::Git::Index ();


# Usage     : my ($rc, $message) = plans_commit('plan(refine): P-12 tick tasks', [{ approved => 1 },] 'current/P12-x.md')
# Purpose   : The one commit engine of the plans worktree: the plan files pass the gate first
#             (AAPP::Lease::commit_leases: every change came through the kit, unless 'approved' by an
#             approved channel), then it stages exactly the paths given, adds the attribution trailers
#             the mode asks for, and commits those paths only, retrying while another process holds
#             the index lock. The committed plan files' recorded hashes follow the commit.
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, $message) when refused (no paths, the gate, strict
#             attribution without identity); (RETURN_ERROR, $message) when git fails, its output in it.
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
    require AAPP::Lease;
    my ( $l_rc, $l_why ) = AAPP::Lease::commit_leases( $plans, $opt, @paths );
    if ( $l_rc != RETURN_OK ) {
        return _not_committed( RETURN_FAIL, $subject, \@paths, $l_why );
    }
    my ($staged) = AAPP::Git::Index::stage( \@paths, { dir => $plans } );
    if ( $staged != RETURN_OK ) {
        return _not_committed( RETURN_ERROR, $subject, \@paths, "Cannot stage in $plans: @paths: " . AAPP::Git::last_error() );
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
    for my $attempt ( 1 .. PLANS_COMMIT_ATTEMPTS ) {
        my ( $status, $sha ) = AAPP::Git::Index::commit( $message, { dir => $plans, paths => \@paths, short => 1 } );
        if ( $status == RETURN_OK ) {
            AAPP::Cache::forget("$plans/$_") for @paths;
            require AAPP::Doc;
            AAPP::Doc::record_text("$plans/$_") for grep { AAPP::Doc::is_plan_rel($_) && -f "$plans/$_" } @paths;
            AAPP::Lease::lease_release( map {"$plans/$_"} @paths );
            _log( 'ok', $subject, \@paths, $sha );
            return ( RETURN_OK, '' );
        }
        my $output = AAPP::Git::last_error();
        if ( $output !~ /index\.lock|Unable to create.*lock/i ) {
            return _not_committed( RETURN_ERROR, $subject, \@paths, $output );
        }
        if ( $attempt == PLANS_COMMIT_ATTEMPTS ) {
            return _not_committed( RETURN_ERROR, $subject, \@paths, 'The .plans index is still locked after ' . PLANS_COMMIT_ATTEMPTS . " attempts.\n   $output" );
        }
        AAPP::Logger::print_msg( RETURN_WARN, "The .plans index is locked; attempt $attempt of " . PLANS_COMMIT_ATTEMPTS . ', waiting.', 1 );
        Time::HiRes::sleep(PLANS_COMMIT_RETRY_DELAY);
    }
    return _not_committed( RETURN_ERROR, $subject, \@paths, 'The .plans index stayed locked.' );
}

# Usage     : return _not_committed($rc, $subject, \@paths, $message)
# Purpose   : Logs a plans commit that did not happen: 'refused' for RETURN_FAIL, else 'error'. Its
#             paths leave the .plans index, the work tree kept.
# Returns   : ($rc, $message).
sub _not_committed
{
    my ( $rc, $subject, $paths, $message ) = @_;
    my $plans = AAPP::State::plans_root();
    my @unstaged = @{$paths} && defined $plans && -d $plans ? AAPP::Git::Index::unstage( $paths, { dir => $plans } ) : ();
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
