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
use AAPP::State          ();

our $USAGE = 'aapp issue log <sev> <type> "<symptom>" [file <path>]… [branch <name>] [note "<text>"]';

# The severities an issue takes.
our @SEVERITIES = qw(Critical High Medium Low);

# Usage     : AAPP::Runner::Issue::Log->run($sev, $type, $symptom, [file <path>]…, [branch <name>], [note <text>])
# Purpose   : 'aapp issue log': the handler and the one writer of new rows: takes the id, writes the
#             row and commits under the issue lock; then the post-issue hook and the tracker's `do` list.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub run
{
    my ( $class, @args ) = @_;
    if ( @args < 3 ) {
        AAPP::Logger::print_msg( 'ERROR', "Usage: $USAGE" );
        return RETURN_FAIL;
    }
    my ( $sev, $type, $symptom ) = splice( @args, 0, 3 );
    my ( $rc, $opt ) = _options(@args);
    if ( $rc != RETURN_OK ) {
        return $rc;
    }
    if ( !grep { $_ eq $sev } @SEVERITIES ) {
        AAPP::Logger::print_msg( 'ERROR', "Severity '$sev' is not one of " . join( ', ', @SEVERITIES ) . ". Usage: $USAGE" );
        return RETURN_FAIL;
    }
    if ( $type !~ /^[A-Z0-9_-]+$/ ) {
        AAPP::Logger::print_msg( 'ERROR', "Type '$type' is not an uppercase token (CORE, CLI, DOCS, …). Usage: $USAGE" );
        return RETURN_FAIL;
    }
    $symptom = AAPP::Issue::issue_symptom($symptom);
    if ( !defined $symptom ) {
        return RETURN_FAIL;
    }
    if ( $opt->{branch} ne '' && !defined AAPP::State::branch_ref( $opt->{branch} ) ) {
        AAPP::Logger::print_msg( 'ERROR', "Branch '$opt->{branch}' does not exist, here or on a remote." );
        return RETURN_FAIL;
    }
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        AAPP::Logger::print_msg( 'ERROR', ".plans directory not found. Run 'aapp init'." );
        return RETURN_FAIL;
    }
    my $loc = @{ $opt->{files} } ? join( ', ', map {"`$_`"} @{ $opt->{files} } ) : '—';

    if ( AAPP::Issue::issue_lock() != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my ( $l_rc, $n, $offline ) = AAPP::Issue::issue_log_row( $sev, $type, $symptom, $loc, '', $opt->{branch}, $opt->{note} );
    if ( $l_rc != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return $l_rc;
    }
    if ($offline) {
        AAPP::Issue::issue_unlock();
        AAPP::Logger::print_msg( 'NOTICE', "#$n logged (offline): $symptom" );
        return RETURN_OK;
    }
    my @paths = AAPP::State::ledger_commit_paths(qw(issues roadmap));
    if ( @paths && AAPP::CommitEngine::plans_commit( "issue(log): #$n", @paths ) != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return RETURN_ERROR;
    }
    AAPP::Issue::issue_unlock();
    AAPP::Logger::print_msg( 'NOTICE', "#$n logged: $symptom" );
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "log", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "sev": ' . AAPP::JSON::json_str($sev) . ', "type": ' . AAPP::JSON::json_str($type)
        . ', "symptom": ' . AAPP::JSON::json_str($symptom) . ', "branch": ' . AAPP::JSON::json_str( $opt->{branch} )
        . ', "files": [' . join( ', ', map { AAPP::JSON::json_str($_) } @{ $opt->{files} } ) . ']}' );
    if ($AAPP::Issue::PROVIDER_SEEN) {
        AAPP::Issue::provider_run_do();
    }
    return RETURN_OK;
}

# Usage     : my ($rc, $opt) = _options(@tokens)
# Purpose   : Reads the optional tokens: file <path> (repeatable), branch <name>, note "<text>".
# Returns   : (RETURN_OK, {files, branch, note}); (RETURN_FAIL) after an [ ERROR ] line.
sub _options
{
    my (@args) = @_;
    my %opt = ( files => [], branch => '', note => '' );
    while (@args) {
        my $token = shift(@args);
        my $value = shift(@args);
        if ( $token eq 'file' ) {
            if ( !defined $value ) {
                AAPP::Logger::print_msg( 'ERROR', "'file' needs a path." );
                return (RETURN_FAIL);
            }
            push @{ $opt{files} }, $value;
        } elsif ( $token eq 'branch' || $token eq 'note' ) {
            if ( !defined $value || $value eq '' ) {
                AAPP::Logger::print_msg( 'ERROR', $token eq 'branch' ? "'branch' needs a branch name." : "'note' needs a text." );
                return (RETURN_FAIL);
            }
            $opt{$token} = $value;
        } else {
            AAPP::Logger::print_msg( 'ERROR', "Unknown token '$token'. Usage: $USAGE" );
            return (RETURN_FAIL);
        }
    }
    return ( RETURN_OK, \%opt );
}

1;
