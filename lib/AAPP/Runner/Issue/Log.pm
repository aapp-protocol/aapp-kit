package AAPP::Runner::Issue::Log;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::CommitEngine   ();
use AAPP::HookDispatcher ();
use AAPP::Issue          ();
use AAPP::JSON           ();
use AAPP::Logger         ();
use AAPP::Runner         ();
use AAPP::Runner::Issue  ();
use AAPP::State          ();
use AAPP::Util           ();

# 'log <sev> <type> [ file <path> [ file <path> ]... ] [ branch <name> ] [ note "<text>" ] "<symptom>"'.
our %SPEC = (
    verb     => 'issue log',
    targets  => [ { name => 'sev', count => 'one' }, { name => 'type', count => 'one' } ],
    keywords => { file => 'optional-plus', branch => 'optional', note => 'optional' },
    texts    => 1,
);

# Usage     : AAPP::Runner::Issue::Log->run($sev, $type, [file <path>]..., [branch <name>], [note <text>], $symptom)
# Purpose   : 'aapp issue log': the handler and the one writer of new rows: takes the id, writes the
#             row and commits under the issue lock; then the post-issue hook and the tracker's `do` list.
# Returns   : The result: the issue logged (id, sev, type, symptom, location, branch, offline); a refusal
#             on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $sev, $type ) = @{ $parsed->{targets} };
    my ( $f_rc, $why ) = AAPP::Issue::issue_fields( $sev, $type );
    if ( $f_rc != RETURN_OK ) {
        return AAPP::Runner::refusal("$why; see 'aapp help issue'");
    }
    my %opt = (
        files  => $parsed->{keywords}{file} // [],
        branch => $parsed->{keywords}{branch} // '',
        note   => $parsed->{keywords}{note} // '',
    );
    my %data;
    ( $rc, my $message ) = log_issue( $sev, $type, $parsed->{texts}[0], \%opt, \%data );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $rc );
    }
    return AAPP::Runner::Issue::result( $message, \%data );
}

# Usage     : my ($rc, $message) = log_issue($sev, $type, $symptom, \%opt, \%data)
# Purpose   : The symptom and branch checks, the row and its commit; %data gets the issue's fields.
# Returns   : (RETURN_OK, $message); (RETURN_FAIL or RETURN_ERROR, $message).
sub log_issue
{
    my ( $sev, $type, $text, $opt, $data ) = @_;
    my ( $s_rc, $symptom ) = AAPP::Issue::issue_symptom($text);
    if ( $s_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $symptom );
    }
    if ( $opt->{branch} ne '' && !defined AAPP::State::branch_ref( $opt->{branch} ) ) {
        return ( RETURN_FAIL, "Branch '$opt->{branch}' does not exist, here or on a remote." );
    }
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return ( RETURN_FAIL, ".plans directory not found. Run 'aapp init'." );
    }
    my $loc = @{ $opt->{files} } ? join( ', ', map {"`$_`"} @{ $opt->{files} } ) : '—';

    my ( $k_rc, $k_why ) = AAPP::Issue::issue_lock();
    if ( $k_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $k_why );
    }
    my ( $l_rc, $n, $offline ) = AAPP::Issue::issue_log_row( $sev, $type, $symptom, $loc, '', $opt->{branch}, $opt->{note} );
    if ( $l_rc != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return ( $l_rc, $n );
    }
    %{$data} = ( id => "#$n", sev => $sev, type => $type, symptom => $symptom, files => $opt->{files}, branch => $opt->{branch}, offline => $offline ? 1 : 0 );
    if ($offline) {
        AAPP::Issue::issue_unlock();
        return ( RETURN_OK, "#$n logged (offline): $symptom" );
    }
    my @paths = AAPP::Issue::ledger_commit_paths(qw(issues roadmap));
    my ( $c_rc, $c_why ) = @paths ? AAPP::CommitEngine::plans_commit( "issue(log): #$n", @paths ) : ( RETURN_OK, '' );
    if ( $c_rc != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return ( RETURN_ERROR, $c_why );
    }
    AAPP::Issue::issue_unlock();
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "log", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "sev": ' . AAPP::JSON::json_str($sev) . ', "type": ' . AAPP::JSON::json_str($type)
        . ', "symptom": ' . AAPP::JSON::json_str($symptom) . ', "branch": ' . AAPP::JSON::json_str( $opt->{branch} )
        . ', "files": [' . join( ', ', map { AAPP::JSON::json_str($_) } @{ $opt->{files} } ) . ']}' );
    if ($AAPP::Issue::PROVIDER_SEEN) {
        AAPP::Issue::provider_run_do();
    }
    return ( RETURN_OK, "#$n logged: $symptom" );
}

1;
