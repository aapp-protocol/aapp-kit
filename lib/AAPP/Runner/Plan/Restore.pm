package AAPP::Runner::Plan::Restore;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Issue  ();
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::State  ();

our $USAGE          = 'aapp plan restore <id> [reason "<text>"] [group <group-id> | group none]';
our $DEFAULT_REASON = 'Restored from aborted archive';

# Usage     : AAPP::Runner::Plan::Restore->run($id, [reason "<text>"], [group <group-id> | group none])
# Purpose   : 'aapp plan restore': abort's inverse. An aborted plan goes back to current/ as Under Review,
#             in its group, its issue Planned again, in one commit. Every refusal comes before any change.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub run
{
    my ( $class, $query, @args ) = @_;
    my %opt = ( reason => $DEFAULT_REASON, group => undef );
    while (@args) {
        my $t = shift(@args);
        if ( ( $t eq 'reason' || $t eq 'group' ) && @args && $args[0] ne '' ) {
            $opt{$t} = shift(@args);
            next;
        }
        my $why = ( $t eq 'reason' || $t eq 'group' ) ? "'$t' needs a value" : "Unknown token '$t'";
        AAPP::Logger::print_msg( 'ERROR', "[Restore Refusal] $why. Usage: $USAGE" );
        return RETURN_FAIL;
    }
    if ( !defined $query || $query eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', "[Restore Refusal] Usage: $USAGE" );
        return RETURN_FAIL;
    }
    if ( $opt{reason} =~ /\n/ ) {
        AAPP::Logger::print_msg( 'ERROR', '[Restore Refusal] The reason must be a single line.' );
        return RETURN_FAIL;
    }
    my ( $rc, $r ) = AAPP::Plan::plan_restore( $query, $opt{reason}, $opt{group} );
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    report( $r, $opt{reason} );
    return RETURN_OK;
}

# Usage     : report($r, $reason)
# Purpose   : After the commit: the summary, the issue's tracker step, the post-restore hook and the
#             plan.restore event.
# Returns   : 1
sub report
{
    my ( $r, $reason ) = @_;
    my $plans = AAPP::State::plans_root();
    AAPP::Logger::print_msg( 'NOTICE', "♻️  [Restore] Plan '$r->{id}' restored to $r->{file} as Under Review." );
    my @lines = ( "   Reason       : $reason", '   Group        : ' . ( $r->{group} ne '' ? $r->{group} : 'none' ) );
    push @lines, "   Issue        : #$r->{issue} back to 🔵 Planned" if defined $r->{issue};
    push @lines, "   Next         : refine it, then 'aapp plan freeze $r->{id}'; queueing it is a person's decision";
    AAPP::Plan::say_line(@lines);
    AAPP::Issue::issue_send_refine( $r->{issue} ) if defined $r->{issue};
    my $data = AAPP::Plan::hook_data( command => '"plan"', event => '"restore"', plan_id => AAPP::JSON::json_str( $r->{id} ),
        plan_file => AAPP::JSON::json_str( $r->{file} ), reason => AAPP::JSON::json_str($reason), group => AAPP::JSON::json_str( $r->{group} ) );
    if ( AAPP::Plan::hook( 'post-restore', $data ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'WARN', '[Restore] A post-restore hook failed; the restore stands.' );
    }
    my ($slug) = $r->{file} =~ m{/P[0-9]+-(.+)\.md$};
    AAPP::Logger::log_event( 'plan', 'restore', {
        id            => $r->{id},
        slug          => $slug // '',
        restored_from => $r->{from},
        reason        => $reason,
        group         => $r->{group},
    } );
    return 1;
}

1;
