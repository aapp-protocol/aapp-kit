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
use AAPP::Runner         ();
use AAPP::Runner::Issue  ();
use AAPP::State          ();
use AAPP::Util           ();

# 'commit "<msg>"'.
our %SPEC = (
    verb  => 'issue commit',
    texts => 1,
);

# Usage     : AAPP::Runner::Issue::Commit->run($msg)
# Purpose   : 'aapp issue commit': commits hand edits of existing rows in ISSUES.md and the work queue
#             as 'issue(triage): <msg>', after the ledger checks (a row is never added here); each row
#             that changed is a `refine` step for the tracker. Where the tracker keeps the record there is
#             nothing to commit.
# Returns   : The result: the commit and the issues it changed; a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    ( $rc, my $message ) = triage( $parsed->{texts}[0], \%data );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $rc );
    }
    return AAPP::Runner::Issue::result( $message, \%data );
}

# Usage     : my ($rc, $message) = triage($msg, \%data)
# Purpose   : The subject check, the ledger checks and the commit, then the refine steps; %data gets
#             commit and issues.
# Returns   : (RETURN_OK, $message); (RETURN_FAIL, $message).
sub triage
{
    my ( $msg, $data ) = @_;
    my $subject = "issue(triage): $msg";
    my ( $s_rc, $s_why ) = AAPP::Issue::check_subject( $subject, $msg );
    if ( $s_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $s_why );
    }
    if ( AAPP::State::ledger_record_external() ) {
        return ( RETURN_FAIL, "The tracker keeps the issues: change them there, or here with 'aapp issue branch <num> <name>' or 'aapp issue note <num> \"<text>\"'." );
    }
    my ( $rc, $sha, @ids ) = AAPP::Issue::commit_ledger_edit($subject);
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $sha );
    }
    if ( $sha eq '' ) {
        return ( RETURN_FAIL, 'Nothing to commit: ' . join( ' ', AAPP::State::ledger_commit_paths(qw(issues roadmap)) ) . ' unchanged.' );
    }
    AAPP::Issue::issue_refine_step($_) foreach @ids;
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "commit", "issue_ids": ['
        . join( ', ', map { AAPP::JSON::json_str("#$_") } @ids ) . '], "commit_sha": ' . AAPP::JSON::json_str($sha) . '}' );
    %{$data} = ( commit => $sha, issues => [ map {"#$_"} @ids ] );
    return ( RETURN_OK, "issues committed ($sha): $msg" );
}

1;
