package AAPP::Runner::Pickup::List;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_PICKUP_LIST_CAP);
use AAPP::HookDispatcher ();
use AAPP::JSON ();
use AAPP::Logger ();
use AAPP::Paths ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::State ();

our $USAGE = 'aapp pickup list [<n> | all] [category <cat>] [older-than <N>d] [sort age] [json]';

# Usage     : AAPP::Runner::Pickup::List->run(@args)
# Purpose   : Lists open ideas with age, category filtering, fragment search, sorting, and fingerprint recording.
# Returns   : RETURN_OK; RETURN_FAIL on error.
sub run
{
    my ( $class, @args ) = @_;
    my $json = $AAPP::Runner::global_json || grep { $_ eq 'json' } @args;

    my $cap        = DEFAULT_PICKUP_LIST_CAP;
    my $category   = undef;
    my $older_than = undef;
    my $sort_age   = 0;
    my @fragments;

    while (@args) {
        my $token = shift(@args);
        next if $token eq 'json';

        if ( $token eq 'all' ) {
            $cap = 0;
        } elsif ( $token =~ /^[0-9]+$/ ) {
            $cap = int($token);
        } elsif ( $token eq 'category' ) {
            if ( !@args ) {
                return _refuse( $json, "Option 'category' requires a category name. Usage: $USAGE" );
            }
            $category = shift(@args);
        } elsif ( $token =~ /^older-than$/ ) {
            if ( !@args ) {
                return _refuse( $json, "Option 'older-than' requires a duration like 14d. Usage: $USAGE" );
            }
            my $val = shift(@args);
            if ( $val =~ /^([0-9]+)d$/ ) {
                $older_than = int($1);
            } else {
                return _refuse( $json, "Invalid older-than duration '$val'; expected <N>d. Usage: $USAGE" );
            }
        } elsif ( $token =~ /^older-than:([0-9]+)d$/ || $token =~ /^older-than=([0-9]+)d$/ ) {
            $older_than = int($1);
        } elsif ( $token eq 'sort' ) {
            if ( !@args || $args[0] ne 'age' ) {
                return _refuse( $json, "Option 'sort' currently supports only 'age'. Usage: $USAGE" );
            }
            shift(@args);
            $sort_age = 1;
        } else {
            push @fragments, $token;
        }
    }

    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return _refuse( $json, ".plans directory not found. Run 'aapp init'." );
    }

    my $pickup_file = "$plans/pickup.md";
    my $pickup_dir  = "$plans/pickup";

    my ( $all_items, $raw_lines ) = AAPP::Pickup::read_pickup( $pickup_file, $pickup_dir );

    # Record content fingerprint in checkout buffer $(git rev-parse --git-path aapp_pickup_fingerprint)
    my $blob_sha = '';
    if ( -f $pickup_file ) {
        my ( $h_ok, $h_out ) = AAPP::Paths::git_capture( 'hash-object', $pickup_file );
        if ($h_ok) {
            $blob_sha = $h_out =~ s/\s+$//r;
            my ( $g_ok, $buf_path ) = AAPP::Paths::git_capture( 'rev-parse', '--git-path', 'aapp_pickup_fingerprint' );
            if ($g_ok) {
                $buf_path =~ s/\s+$//;
                if ( open my $fh, '>', $buf_path ) {
                    print $fh "$blob_sha\n";
                    close $fh;
                }
            }
        }
    }

    # Filter items
    my @filtered;
    for my $item (@$all_items) {
        if ( defined $category && $category ne '' ) {
            next unless defined $item->{category} && lc( $item->{category} ) eq lc($category);
        }
        if ( defined $older_than ) {
            next unless AAPP::Pickup::is_older_than( $item->{date}, $older_than );
        }
        if (@fragments) {
            my $match = 1;
            for my $frag (@fragments) {
                my $q = lc($frag);
                my $in_title = index( lc( $item->{title} // '' ), $q ) >= 0;
                my $in_desc  = index( lc( $item->{description} // '' ), $q ) >= 0;
                unless ( $in_title || $in_desc ) {
                    $match = 0;
                    last;
                }
            }
            next unless $match;
        }
        push @filtered, $item;
    }

    # Sort if requested
    if ($sort_age) {
        # Oldest first (chronological order)
        @filtered = sort { $a->{date} cmp $b->{date} } @filtered;
    }

    my $total = scalar(@filtered);
    my @shown = ( $cap > 0 && @filtered > $cap ) ? @filtered[ 0 .. $cap - 1 ] : @filtered;

    if ($json) {
        my @json_items;
        for my $it (@shown) {
            my $age = AAPP::Pickup::calculate_age( $it->{date} );
            push @json_items, AAPP::JSON::json_obj(
                index        => AAPP::JSON::json_num( $it->{index} ),
                date         => AAPP::JSON::json_str( $it->{date} ),
                age          => AAPP::JSON::json_str($age),
                title        => AAPP::JSON::json_str( $it->{title} ),
                file         => AAPP::JSON::json_str( $it->{file} ),
                category     => AAPP::JSON::json_str( $it->{category} ),
                description  => AAPP::JSON::json_str( $it->{description} ),
                file_missing => AAPP::JSON::json_bool( $it->{file_missing} ),
            );
        }
        my $doc = AAPP::JSON::json_obj(
            command     => AAPP::JSON::json_str('pickup'),
            action      => AAPP::JSON::json_str('list'),
            total       => AAPP::JSON::json_num($total),
            shown       => AAPP::JSON::json_num( scalar(@shown) ),
            fingerprint => AAPP::JSON::json_str($blob_sha),
            items       => AAPP::JSON::json_list(@json_items),
        );
        print STDOUT "$doc\n";
    } else {
        if ( !@shown ) {
            print STDOUT "No open pickup ideas found.\n";
        } else {
            for my $it (@shown) {
                my $age = AAPP::Pickup::calculate_age( $it->{date} );
                my $age_str = $age ne '' ? " ($age)" : '';
                my $cat_str = $it->{category} ne '' ? " [$it->{category}]" : '';
                my $file_str = $it->{file} ne '' ? " ($it->{file})" : '';
                print STDOUT sprintf( "  %2d. %s%s%s%s\n", $it->{index}, $it->{title}, $cat_str, $file_str, $age_str );
                print STDOUT sprintf( "      %s\n", $it->{description} );
            }
            if ( $total > @shown ) {
                my $rem = $total - scalar(@shown);
                print STDOUT "  ... and $rem more ideas (use 'aapp pickup list all' to see all)\n";
            }
        }
    }

    AAPP::HookDispatcher::dispatch_hook( 'post-pickup',
        '{"command": "pickup", "event": "list", "shown": ' . scalar(@shown) . ', "total": ' . $total . '}' );

    return RETURN_OK;
}

sub _refuse
{
    my ( $json, $msg ) = @_;
    if ($json) {
        my $doc = AAPP::JSON::json_obj(
            command => AAPP::JSON::json_str('pickup'),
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
