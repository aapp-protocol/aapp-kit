package AAPP::Runner::Plan::Restore;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Issue  ();
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::State  ();
use AAPP::Util   ();

our $DEFAULT_REASON = 'Restored from aborted archive';

# 'restore <id> [ reason "<text>" ]'
our %SPEC = (
    verb     => 'plan restore',
    targets  => [ { name => 'id', count => 'one' } ],
    keywords => { reason => 'optional' },
    texts    => 0,
);

# Usage     : AAPP::Runner::Plan::Restore->run($id [, reason "<text>"])
# Purpose   : 'aapp plan restore': abort's inverse. An aborted plan goes back to current/ as Under Review,
#             in no group (it rejoins one with 'aapp group add'), its issue Planned again, in one commit.
#             Every refusal comes before any change.
# Returns   : The result: plan_id, file, restored_from, reason, issue; a refusal before any change on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $reason = $parsed->{keywords}{reason} // $DEFAULT_REASON;
    if ( $reason =~ /\n/ || $reason =~ /^\s*$/ ) {
        return AAPP::Runner::refusal('The reason is one line of text.');
    }
    my $r;
    my ( $p_rc, $why, $notes ) = AAPP::Util::call_with_message( sub { my @x = AAPP::Plan::plan_restore( $parsed->{targets}[0], $reason ); $r = $x[1]; return $x[0] } );
    if ( $p_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $why ne '' ? $why : 'Nothing was restored.' );
    }
    return report( $r, $reason, $notes );
}

# Usage     : my $result = report($r, $reason, \@notes)
# Purpose   : After the commit: the issue's tracker step, the post-restore hook and the plan.restore event;
#             the summary as the result.
# Returns   : The result.
sub report
{
    my ( $r, $reason, $notes ) = @_;
    my @notices = @{ $notes // [] };
    push @notices, "Reason: $reason";
    push @notices, "Issue: #$r->{issue} back to 🔵 Planned" if defined $r->{issue};
    push @notices, "Next: refine it, then 'aapp plan freeze $r->{id}'; to rejoin a group, 'aapp group add <gid> $r->{id} <position> \"<text>\"'; queueing it is a person's decision";
    AAPP::Issue::issue_send_refine( $r->{issue} ) if defined $r->{issue};
    my $data = AAPP::Plan::hook_data( command => '"plan"', event => '"restore"', plan_id => AAPP::JSON::json_str( $r->{id} ),
        plan_file => AAPP::JSON::json_str( $r->{file} ), reason => AAPP::JSON::json_str($reason) );
    my ( $h_rc, $h_why ) = AAPP::Util::call_with_message( sub { return AAPP::Plan::hook( 'post-restore', $data ) } );
    push @notices, 'A post-restore hook failed; the restore stands.' if $h_rc != RETURN_OK;
    my ($slug) = $r->{file} =~ m{/P[0-9]+-(.+)\.md$};
    AAPP::Logger::log_event( 'plan', 'restore', { id => $r->{id}, slug => $slug // '', restored_from => $r->{from}, reason => $reason } );
    my %out;
    AAPP::JSON::set_key( \%out, 'plan_id',       $r->{id} );
    AAPP::JSON::set_key( \%out, 'file',          $r->{file} );
    AAPP::JSON::set_key( \%out, 'restored_from', $r->{from} );
    AAPP::JSON::set_key( \%out, 'reason',        $reason );
    AAPP::JSON::set_key( \%out, 'issue',         defined $r->{issue} ? "#$r->{issue}" : '' );
    return { rc => RETURN_OK, message => "♻️  [Restore] Plan '$r->{id}' restored to $r->{file} as Under Review.", data => \%out, notices => [ map { [ 'info', 'restore', $_ ] } @notices ] };
}

1;
