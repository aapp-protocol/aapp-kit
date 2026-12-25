package AAPP::Runner::Issue::Branch;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR);
use AAPP::HookDispatcher ();
use AAPP::Issue          ();
use AAPP::JSON           ();
use AAPP::Logger         ();
use AAPP::Runner         ();
use AAPP::Runner::Issue  ();
use AAPP::State          ();
use AAPP::Util           ();

# 'branch <num> <name>'.
our %SPEC = (
    verb    => 'issue branch',
    targets => [ $AAPP::Runner::Issue::ISSUE, { name => 'name', count => 'one' } ],
    texts   => 0,
);

# Usage     : AAPP::Runner::Issue::Branch->run($num, $name)
# Purpose   : 'aapp issue branch': names the branch #<num>'s fix lands on (the development branch leaves
#             the cell empty), commits the ledger, and sends the row's `refine` step.
# Returns   : The result: the issue, the branch, the commit ('' when nothing changed); a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    ( $rc, my $message ) = branch( @{ $parsed->{targets} }, \%data );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $rc );
    }
    return AAPP::Runner::Issue::result( $message, \%data );
}

# Usage     : my ($rc, $message) = branch($num, $name, \%data)
# Purpose   : The checks, the Branch cell and its commit; %data gets id, branch and commit.
# Returns   : (RETURN_OK, $message); (RETURN_FAIL or RETURN_ERROR, $message).
sub branch
{
    my ( $num, $name, $data ) = @_;
    my ( $b_rc, $n ) = AAPP::IssueId::issue_id_body($num);
    if ( $b_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $n );
    }
    if ( !defined AAPP::Issue::issue_row($n) ) {
        return ( RETURN_FAIL, "#$n is not an active issue in ISSUES.md." );
    }
    if ( !defined AAPP::State::branch_ref($name) ) {
        return ( RETURN_FAIL, "Branch '$name' does not exist, here or on a remote; #$n is unchanged." );
    }
    my $want = AAPP::Issue::issue_branch_cell($name);
    %{$data} = ( id => "#$n", branch => $name, commit => '' );
    if ( ( AAPP::Issue::issue_active($n) // { branch => '' } )->{branch} eq $want =~ tr/`//dr ) {
        return ( RETURN_OK, "#$n already targets '$name'; nothing changed." );
    }
    my ( $s_rc, $s_why ) = AAPP::Issue::ledger_set_cell( $n, 'branch', $want );
    if ( $s_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $s_why );
    }
    my $subject = "issue(branch): #$n to $name";
    my ( $mrc, $max ) = AAPP::Config::subject_max_len();
    AAPP::Logger::print_msg( RETURN_WARN, $max, 1 ) if $mrc != RETURN_OK;
    $subject = "issue(branch): #$n" if $mrc == RETURN_OK && length($subject) > $max;
    my $sha = '';
    if ( !AAPP::Issue::ledger_record_external() ) {
        my $rc;
        ( $rc, $sha ) = AAPP::Issue::commit_ledger_edit($subject);
        if ( $rc != RETURN_OK ) {
            return ( RETURN_FAIL, $sha );
        }
    }
    AAPP::Issue::issue_refine_step($n);
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "branch", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "branch": ' . AAPP::JSON::json_str($name) . ', "commit_sha": ' . AAPP::JSON::json_str($sha) . '}' );
    $data->{commit} = $sha;
    return ( RETURN_OK, "#$n targets '$name'" . ( $sha ne '' ? " ($sha)." : '.' ) );
}

1;
