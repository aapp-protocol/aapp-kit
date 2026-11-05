package AAPP::Runner::Plan::ConflictCheck;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::State  ();

# Usage     : AAPP::Runner::Plan::ConflictCheck->run($id, $id, …, ['json'])
# Purpose   : 'aapp plan conflict-check': whether plans can be in development at the same time (a group
#             counts its members): the Target Files each pair shares, shared docs exempt. Read-only.
# Returns   : RETURN_OK when disjoint; RETURN_FAIL on a collision or after an [ ERROR ] line.
sub run
{
    my ( $class, @args ) = @_;
    my $json = $AAPP::Runner::global_json || grep { $_ eq 'json' } @args;
    my @files;
    foreach my $q ( grep { $_ ne 'json' } @args ) {
        my $f = AAPP::Plan::plan_file( $q, 'conflict-check' );
        if ( !defined $f ) {
            return RETURN_FAIL;
        }
        push @files, AAPP::State::is_group_plan($f) ? AAPP::Plan::member_files($f) : $f;
    }
    if ( @files < 2 ) {
        AAPP::Logger::print_msg( 'ERROR', '[Plan] conflict-check needs two or more plans (a group counts its members).' );
        return RETURN_FAIL;
    }
    my @ids = map { AAPP::State::plan_field( $_, 'Plan ID' ) // '' } @files;
    my @cols;
    foreach my $i ( 0 .. $#files ) {
        foreach my $j ( $i + 1 .. $#files ) {
            push @cols, map { [ $ids[$i], $ids[$j], $_ ] } AAPP::Plan::compare_targets( $files[$i], $files[$j] );
        }
    }
    my %count;
    foreach my $f (@files) {
        my %seen;
        $count{$_}++ foreach grep { !$seen{$_}++ } AAPP::Plan::targets( $f, 'shared' );
    }
    my @shared = sort grep { $count{$_} > 1 } keys %count;
    if ($json) {
        my @cj = map { AAPP::Plan::hook_data( plan_a => AAPP::JSON::json_str( $_->[0] ), plan_b => AAPP::JSON::json_str( $_->[1] ), target => AAPP::JSON::json_str( $_->[2] ) ) } @cols;
        print STDOUT AAPP::Plan::hook_data( clean => @cols ? 'false' : 'true', plans => AAPP::Plan::hook_list(@ids), collisions => '[' . join( ', ', @cj ) . ']',
            shared_docs => AAPP::Plan::hook_list(@shared) ), "\n";
    } elsif ( !@cols ) {
        AAPP::Plan::say_line( "✔ Plans @ids are disjoint and can run concurrently.", map {"  ℹ️  [Shared Doc] $_ (exempt; union merge)"} @shared );
    } else {
        AAPP::Plan::say_line( ( map {"✘ Collision between $_->[0] and $_->[1]: $_->[2]"} @cols ), '  These plans cannot be in development at the same time.' );
    }
    return @cols ? RETURN_FAIL : RETURN_OK;
}

1;
