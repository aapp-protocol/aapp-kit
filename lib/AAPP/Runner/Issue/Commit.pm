package AAPP::Runner::Issue::Commit;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::HookDispatcher ();
use AAPP::Issue          ();
use AAPP::JSON           ();
use AAPP::Logger         ();
use AAPP::State          ();

our $USAGE = 'aapp issue commit "<msg>"';

# Usage     : AAPP::Runner::Issue::Commit->run($msg)
# Purpose   : 'aapp issue commit': commits hand edits of existing rows in ISSUES.md and the work queue
#             as 'issue(triage): <msg>', after the ledger checks (a row is never added here); each row
#             that changed is a `refine` step for the tracker. Where the tracker keeps the record there is
#             nothing to commit.
# Returns   : RETURN_OK, or RETURN_FAIL after an [ ERROR ] line.
sub run
{
    my ( $class, $msg, @rest ) = @_;
    if ( !defined $msg || $msg eq '' || @rest ) {
        AAPP::Logger::print_msg( 'ERROR', "Usage: $USAGE" );
        return RETURN_FAIL;
    }
    my $subject = "issue(triage): $msg";
    if ( AAPP::Issue::check_subject( $subject, $msg ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( AAPP::State::ledger_record_external() ) {
        AAPP::Logger::print_msg( 'ERROR', "The tracker keeps the issues: change them there, or here with 'aapp issue branch <num> <name>' or 'aapp issue note <num> \"<text>\"'." );
        return RETURN_FAIL;
    }
    my ( $rc, $sha, @ids ) = AAPP::Issue::commit_ledger_edit($subject);
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( $sha eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', 'Nothing to commit: ' . join( ' ', AAPP::State::ledger_commit_paths(qw(issues roadmap)) ) . ' unchanged.' );
        return RETURN_FAIL;
    }
    AAPP::Logger::print_msg( 'NOTICE', "issues committed ($sha): $msg" );
    AAPP::Issue::issue_refine_step($_) foreach @ids;
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "commit", "issue_ids": ['
        . join( ', ', map { AAPP::JSON::json_str("#$_") } @ids ) . '], "commit_sha": ' . AAPP::JSON::json_str($sha) . '}' );
    return RETURN_OK;
}

1;
