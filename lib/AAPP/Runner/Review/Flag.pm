package AAPP::Runner::Review::Flag;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::CommitEngine ();
use AAPP::JSON ();
use AAPP::Logger ();
use AAPP::Review ();
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::Util   ();

# 'flag <id> [ file <path> ] "<finding>"'
our %SPEC = (
    verb     => 'review flag',
    targets  => [ { name => 'id', count => 'one' } ],
    keywords => { file => 'optional' },
    texts    => 1,
);

# Usage     : AAPP::Runner::Review::Flag->run($id, ['file', $path], $finding)
# Purpose   : 'aapp review flag <id> [ file <path> ] "<finding>"': appends a signed finding to the §7 of a
#             plan in development, from any checkout, in one plans commit.
# Returns   : The result: plan_id, finding, file, outside_targets; a refusal on error (RETURN_NOT_FOUND for
#             an unknown plan).
sub run
{
    my ( $class, @args ) = @_;
    if ( @args && $args[-1] =~ /^\s*$/ ) {
        return AAPP::Runner::refusal(q{A finding needs its text: aapp review flag <id> [ file <path> ] "<finding>"});
    }
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    return AAPP::Runner::Plan::outcome( sub { return flag( $parsed->{targets}[0], $parsed->{texts}[0], $parsed->{keywords}{file}, \%data ) }, 'Nothing was flagged.', sub { return \%data } );
}

# Usage     : my $rc = flag($id, $finding, $path, \%data)
# Purpose   : The finding written and committed; %data gets plan_id, finding, file and outside_targets.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line; RETURN_NOT_FOUND for an unknown plan.
sub flag
{
    my ( $id, $text, $path, $data ) = @_;
    my ( $rc, $plan ) = AAPP::Review::plan($id);
    if ( $rc != RETURN_OK ) {
        return $rc;
    }
    if ( AAPP::Review::implementing($plan) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    $text = ( $text // '' ) =~ s/\s+/ /gr =~ s/^ | $//gr;
    if ( $text eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', 'A finding needs its text: aapp review flag <id> [ file <path> ] "<finding>"' );
        return RETURN_FAIL;
    }
    my $n = AAPP::Review::add_finding( $plan, $text, $path );
    if ( !defined $n ) {
        return RETURN_ERROR;
    }
    $rc = AAPP::CommitEngine::plans_commit( "plan(review): $plan->{id} F$n flagged", $plan->{rel} );
    if ( $rc != RETURN_OK ) {
        return $rc;
    }
    my $outside = defined $path && !AAPP::Review::is_target( $plan, $path );
    AAPP::Logger::log_event( 'review', 'flag',
        { plan_id => "$plan->{id}", finding => "F$n", file => $path // '', outside_targets => $outside ? $AAPP::JSON::true : $AAPP::JSON::false } );
    %{$data} = ( plan_id => "$plan->{id}", finding => "F$n", file => $path // '', outside_targets => $outside ? $AAPP::JSON::true : $AAPP::JSON::false );
    AAPP::Logger::print_msg( 'INFO', "F$n flagged on $plan->{id}" . ( $outside ? ": `$path` is outside its Target Files; the fix needs an amendment request." : '.' ) );
    return RETURN_OK;
}

1;
