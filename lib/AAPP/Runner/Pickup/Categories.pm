package AAPP::Runner::Pickup::Categories;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::HookDispatcher ();
use AAPP::JSON ();
use AAPP::Logger ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::State ();

our $USAGE = 'aapp pickup categories [json]';

# Usage     : AAPP::Runner::Pickup::Categories->run(@args)
# Purpose   : Scans .plans/pickup/sort/ and lists discovered categories and idea counts.
# Returns   : RETURN_OK; RETURN_FAIL on error.
sub run
{
    my ( $class, @args ) = @_;
    my $json = $AAPP::Runner::global_json || grep { $_ eq 'json' } @args;

    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return _refuse( $json, ".plans directory not found. Run 'aapp init'." );
    }

    my $pickup_file = "$plans/pickup.md";
    my $pickup_dir  = "$plans/pickup";

    my ( $items ) = AAPP::Pickup::read_pickup( $pickup_file, $pickup_dir );
    my @cats = AAPP::Pickup::scan_categories( $pickup_dir, $items );

    if ($json) {
        my @json_cats;
        for my $c (@cats) {
            push @json_cats, AAPP::JSON::json_obj(
                category => AAPP::JSON::json_str( $c->{category} ),
                count    => AAPP::JSON::json_num( $c->{count} ),
            );
        }
        my $doc = AAPP::JSON::json_obj(
            command    => AAPP::JSON::json_str('pickup'),
            action     => AAPP::JSON::json_str('categories'),
            total      => AAPP::JSON::json_num( scalar(@cats) ),
            categories => AAPP::JSON::json_list(@json_cats),
        );
        print STDOUT "$doc\n";
    } else {
        if ( !@cats ) {
            print STDOUT "No pickup categories discovered under sort/.\n";
        } else {
            print STDOUT "Discovered pickup categories (under .plans/pickup/sort/):\n";
            for my $c (@cats) {
                my $plur = $c->{count} == 1 ? 'idea' : 'ideas';
                print STDOUT sprintf( "  - %-15s (%d %s)\n", $c->{category}, $c->{count}, $plur );
            }
        }
    }

    AAPP::HookDispatcher::dispatch_hook(
        'post-pickup',
        '{"command": "pickup", "event": "categories", "total_categories": ' . scalar(@cats) . '}'
    );

    return RETURN_OK;
}

sub _refuse
{
    my ( $json, $msg ) = @_;
    if ($json) {
        my $doc = AAPP::JSON::json_obj(
            command => AAPP::JSON::json_str('pickup'),
            action  => AAPP::JSON::json_str('categories'),
            status  => AAPP::JSON::json_str('refused'),
            error   => AAPP::JSON::json_str($msg),
        );
        print STDOUT "$doc\n";
    } else {
        AAPP::Logger::print_msg( 'ERROR', $msg );
    }
    return RETURN_FAIL;
}

1;
