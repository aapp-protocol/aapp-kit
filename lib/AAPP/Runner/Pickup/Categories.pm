package AAPP::Runner::Pickup::Categories;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::HookDispatcher ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::Runner::Pickup ();
use AAPP::Util ();

# 'categories'
our %SPEC = (
    verb  => 'pickup categories',
    texts => 0,
);

# Usage     : AAPP::Runner::Pickup::Categories->run(@args)
# Purpose   : Scans .plans/pickup/sort/ and lists the categories found with their idea counts.
# Returns   : The result: total and the categories; a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $paths;
    ( $rc, $paths ) = AAPP::Runner::Pickup::paths();
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($paths);
    }

    my ($items) = AAPP::Pickup::read_pickup( $paths->{file}, $paths->{dir} );
    my @cats = map { AAPP::Runner::Pickup::fields( category => $_->{category}, count => 0 + $_->{count} ) }
      AAPP::Pickup::scan_categories( $paths->{dir}, $items );

    if ( !$AAPP::Runner::global_json ) {
        if ( !@cats ) {
            print STDOUT "No pickup categories discovered under sort/.\n";
        } else {
            print STDOUT "Discovered pickup categories (under .plans/pickup/sort/):\n";
            foreach my $c (@cats) {
                print STDOUT sprintf( "  - %-15s (%d %s)\n", $c->{category}, $c->{count}, $c->{count} == 1 ? 'idea' : 'ideas' );
            }
        }
    }

    AAPP::HookDispatcher::dispatch_hook( 'post-pickup', '{"command": "pickup", "event": "categories", "total_categories": ' . scalar(@cats) . '}' );
    return AAPP::Runner::Pickup::result( '', AAPP::Runner::Pickup::fields( total => 0 + @cats, categories => \@cats ) );
}

1;
