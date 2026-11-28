package AAPP::Runner::Issue::Branch;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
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
    return AAPP::Runner::Issue::outcome( sub { return branch( @{ $parsed->{targets} }, \%data ) }, 'The branch was not set.', sub { return \%data } );
}

# Usage     : my $answer = branch($num, $name, \%data)
# Purpose   : The checks, the Branch cell and its commit.
# Returns   : The result; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub branch
{
    my ( $num, $name, $data ) = @_;
    my $n = AAPP::State::issue_id_body($num);
    if ( !defined $n ) {
        return RETURN_FAIL;
    }
    if ( !defined AAPP::State::ledger_row($n) ) {
        AAPP::Logger::print_msg( 'ERROR', "#$n is not an active issue in ISSUES.md." );
        return RETURN_FAIL;
    }
    if ( !defined AAPP::State::branch_ref($name) ) {
        AAPP::Logger::print_msg( 'ERROR', "Branch '$name' does not exist, here or on a remote; #$n is unchanged." );
        return RETURN_FAIL;
    }
    my $want = AAPP::Issue::issue_branch_cell($name);
    %{$data} = ( id => "#$n", branch => $name, commit => '' );
    if ( ( AAPP::State::ledger_cell( $n, 'branch' ) // '' ) eq $want ) {
        return AAPP::Runner::Issue::result( "#$n already targets '$name'; nothing changed.", $data );
    }
    if ( AAPP::Issue::ledger_set_cell( $n, 'branch', $want ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my $subject = "issue(branch): #$n to $name";
    my ( $mrc, $max ) = AAPP::State::subject_max_len();
    $subject = "issue(branch): #$n" if $mrc == RETURN_OK && length($subject) > $max;
    my $sha = '';
    if ( !AAPP::State::ledger_record_external() ) {
        my $rc;
        ( $rc, $sha ) = AAPP::Issue::commit_ledger_edit($subject);
        if ( $rc != RETURN_OK ) {
            return RETURN_FAIL;
        }
    }
    AAPP::Issue::issue_refine_step($n);
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "branch", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "branch": ' . AAPP::JSON::json_str($name) . ', "commit_sha": ' . AAPP::JSON::json_str($sha) . '}' );
    $data->{commit} = $sha;
    return AAPP::Runner::Issue::result( "#$n targets '$name'" . ( $sha ne '' ? " ($sha)." : '.' ), $data );
}

1;
