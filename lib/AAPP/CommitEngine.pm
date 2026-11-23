package AAPP::CommitEngine;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Temp ();
use Time::HiRes ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR PLANS_COMMIT_ATTEMPTS PLANS_COMMIT_RETRY_DELAY);
use AAPP::Logger ();
use AAPP::State ();
use AAPP::Git ();
use AAPP::Git::Index ();


# Usage     : my $rc = plans_commit('plan(refine): P-12 tick tasks', [{ approved => 1 },] 'current/P12-x.md')
# Purpose   : The one commit engine of the plans worktree: the plan files pass the gate first
#             (AAPP::Plan::commit_leases: every change came through the kit, unless 'approved' by an
#             approved channel), then it stages exactly the paths given, adds the attribution trailers
#             the mode asks for, and commits those paths only, retrying while another process holds
#             the index lock. The committed plan files' recorded hashes follow the commit.
# Returns   : RETURN_OK; RETURN_FAIL when refused (no paths, the gate, strict attribution without
#             identity); RETURN_ERROR when git fails (its output printed).
sub plans_commit
{
    my ( $subject, @paths ) = @_;
    my $opt = ref( $paths[0] ) eq 'HASH' ? shift(@paths) : {};
    if ( !@paths ) {
        AAPP::Logger::print_msg( 'ERROR', 'plans_commit needs at least one path.' );
        AAPP::Logger::log_event( 'commits', 'plans', {
            status  => 'refused',
            subject => "$subject",
            paths   => [],
            sha     => '',
            len     => length( $subject // '' ),
        } );
        return RETURN_FAIL;
    }
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        AAPP::Logger::print_msg( 'ERROR', 'The .plans worktree was not found.' );
        AAPP::Logger::log_event( 'commits', 'plans', {
            status  => 'error',
            subject => "$subject",
            paths   => [ map { "$_" } @paths ],
            sha     => '',
            len     => length( $subject // '' ),
        } );
        return RETURN_ERROR;
    }
    require AAPP::Plan;
    if ( AAPP::Plan::commit_leases( $plans, $opt, @paths ) != RETURN_OK ) {
        AAPP::Logger::log_event( 'commits', 'plans', {
            status  => 'refused',
            subject => "$subject",
            paths   => [ map { "$_" } @paths ],
            sha     => '',
            len     => length( $subject // '' ),
        } );
        return RETURN_FAIL;
    }
    my ($staged) = AAPP::Git::Index::stage( \@paths, { dir => $plans } );
    if ( $staged != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "Cannot stage in $plans: @paths: " . AAPP::Git::last_error() );
        AAPP::Logger::log_event( 'commits', 'plans', {
            status  => 'error',
            subject => "$subject",
            paths   => [ map { "$_" } @paths ],
            sha     => '',
            len     => length( $subject // '' ),
        } );
        return RETURN_ERROR;
    }
    my $msg = File::Temp->new( TEMPLATE => 'aapp-msg-XXXXXX', TMPDIR => 1 );
    binmode( $msg, ':encoding(UTF-8)' );
    print {$msg} "$subject\n";
    close($msg);
    if ( decorate_message( $msg->filename ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', 'Attribution failed: strict mode needs an AI identity (agent, vendor, model).' );
        AAPP::Logger::log_event( 'commits', 'plans', {
            status  => 'refused',
            subject => "$subject",
            paths   => [ map { "$_" } @paths ],
            sha     => '',
            len     => length( $subject // '' ),
        } );
        return RETURN_FAIL;
    }
    my $message = do {
        open( my $in, '<:encoding(UTF-8)', $msg->filename ) or die "AAPP: cannot read the message file: $!\n";
        local $/;
        <$in> // '';
    };
    for my $attempt ( 1 .. PLANS_COMMIT_ATTEMPTS ) {
        my ( $status, $sha ) = AAPP::Git::Index::commit( $message, { dir => $plans, paths => \@paths, short => 1 } );
        my $output = $status == RETURN_OK ? '' : AAPP::Git::last_error() . "\n";
        if ( $status == RETURN_OK ) {
            AAPP::State::forget("$plans/$_") for @paths;
            require AAPP::Doc;
            AAPP::Doc::record_text("$plans/$_") for grep { AAPP::Plan::is_plan_path($_) && -f "$plans/$_" } @paths;
            AAPP::Plan::lease_release( map {"$plans/$_"} @paths );
            AAPP::Logger::log_event( 'commits', 'plans', {
                status  => 'ok',
                subject => "$subject",
                paths   => [ map { "$_" } @paths ],
                sha     => "$sha",
                len     => length( $subject // '' ),
            } );
            return RETURN_OK;
        }
        if ( $output !~ /index\.lock|Unable to create.*lock/i ) {
            print STDERR $output;
            AAPP::Logger::log_event( 'commits', 'plans', {
                status  => 'error',
                subject => "$subject",
                paths   => [ map { "$_" } @paths ],
                sha     => '',
                len     => length( $subject // '' ),
            } );
            return RETURN_ERROR;
        }
        if ( $attempt == PLANS_COMMIT_ATTEMPTS ) {
            AAPP::Logger::print_msg( 'ERROR', 'The .plans index is still locked after ' . PLANS_COMMIT_ATTEMPTS . ' attempts.' );
            print STDERR $output;
            AAPP::Logger::log_event( 'commits', 'plans', {
                status  => 'error',
                subject => "$subject",
                paths   => [ map { "$_" } @paths ],
                sha     => '',
                len     => length( $subject // '' ),
            } );
            return RETURN_ERROR;
        }
        AAPP::Logger::print_msg( 'WARN', "The .plans index is locked; attempt $attempt of " . PLANS_COMMIT_ATTEMPTS . ', waiting.' );
        Time::HiRes::sleep(PLANS_COMMIT_RETRY_DELAY);
    }
    AAPP::Logger::log_event( 'commits', 'plans', {
        status  => 'error',
        subject => "$subject",
        paths   => [ map { "$_" } @paths ],
        sha     => '',
        len     => length( $subject // '' ),
    } );
    return RETURN_ERROR;
}

# Usage     : my $rc = decorate_message($file)
# Purpose   : Adds the AI-Agent/AI-Vendor/AI-Model trailers to a message file as aapp.aiAttribution asks
#             (AAPP::Attribution, the identity from AAPP_AGENT_NAME/VENDOR/MODEL or the worktree's keys).
# Returns   : RETURN_OK, or RETURN_FAIL when strict mode finds no identity.
sub decorate_message
{
    my ($file) = @_;
    require AAPP::Attribution;
    my $identity = AAPP::Attribution::resolve_ai_identity( $ENV{AAPP_AGENT_NAME}, $ENV{AAPP_AGENT_VENDOR}, $ENV{AAPP_AGENT_MODEL} );
    if ( AAPP::Attribution::attribution_decorate( $file, $identity ) != 0 ) {
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

1;
