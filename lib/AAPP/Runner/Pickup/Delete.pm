package AAPP::Runner::Pickup::Delete;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();

use AAPP::CommitEngine ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::HookDispatcher ();
use AAPP::JSON ();
use AAPP::Logger ();
use AAPP::Paths ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::State ();

our $USAGE = 'aapp pickup delete "<key>"';

# Usage     : AAPP::Runner::Pickup::Delete->run($key)
# Purpose   : Removes idea by exact title or fingerprint-guarded 1-based index, deletes associated file if present, and commits.
# Returns   : RETURN_OK; RETURN_FAIL on error.
sub run
{
    my ( $class, @args ) = @_;
    my @orig_args = @args;
    my $json = $AAPP::Runner::global_json || grep { $_ eq 'json' } @args;
    @args = grep { $_ ne 'json' } @args;

    if ( !@args ) {
        return _refuse( $json, "Usage: $USAGE" );
    }

    my $key = shift(@args);

    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return _refuse( $json, ".plans directory not found. Run 'aapp init'." );
    }

    my $pickup_file = "$plans/pickup.md";
    my $pickup_dir  = "$plans/pickup";

    my ( $r_rc, $target_item, $err_msg ) = AAPP::Pickup::resolve_key( $key, $pickup_file, $pickup_dir );
    if ( $r_rc != RETURN_OK ) {
        return _refuse( $json, $err_msg );
    }

    # pre-pickup hook gate
    my $pre_rc = AAPP::HookDispatcher::dispatch_hook(
        'pre-pickup',
        '{"command": "pickup", "event": "delete", "args": [' . join( ', ', map { AAPP::JSON::json_str($_) } @orig_args ) . ']}'
    );
    if ( $pre_rc != 0 ) {
        return RETURN_FAIL;
    }

    my @paths_to_commit = ('pickup.md');

    # Delete detail file if present
    if ( $target_item->{file} ne '' ) {
        my $file_path = "$pickup_dir/$target_item->{file}";
        if ( -f $file_path ) {
            unlink $file_path;
            push @paths_to_commit, "pickup/$target_item->{file}";
        }
    }

    # Remove line from pickup.md
    my ( $items, $raw_lines ) = AAPP::Pickup::read_pickup( $pickup_file, $pickup_dir );
    my $target_raw = $target_item->{raw_line};
    my @remaining = grep { $_ ne $target_raw } @$raw_lines;

    if ( open my $pfh, '>:encoding(UTF-8)', $pickup_file ) {
        for my $l (@remaining) {
            print $pfh "$l\n";
        }
        close $pfh;
    } else {
        return _refuse( $json, "Could not write $pickup_file: $!" );
    }

    my $subj = "plan(refine): pickup delete " . $target_item->{title};
    if ( length($subj) > 72 ) {
        $subj = substr( $subj, 0, 69 ) . '...';
    }

    my $c_rc = AAPP::CommitEngine::plans_commit( $subj, @paths_to_commit );
    if ( $c_rc != RETURN_OK ) {
        return RETURN_FAIL;
    }

    my $commit_sha = AAPP::Pickup::last_commit_sha($plans) // '';

    if ($json) {
        my $doc = AAPP::JSON::json_obj(
            command => AAPP::JSON::json_str('pickup'),
            action  => AAPP::JSON::json_str('delete'),
            commit  => AAPP::JSON::json_str($commit_sha),
            deleted => AAPP::JSON::json_obj(
                date        => AAPP::JSON::json_str( $target_item->{date} ),
                title       => AAPP::JSON::json_str( $target_item->{title} ),
                file        => AAPP::JSON::json_str( $target_item->{file} ),
                description => AAPP::JSON::json_str( $target_item->{description} ),
            ),
        );
        print STDOUT "$doc\n";
    } else {
        AAPP::Logger::print_msg( 'NOTICE', "Deleted pickup idea: $target_item->{title}" );
    }

    AAPP::HookDispatcher::dispatch_hook(
        'post-pickup',
        '{"command": "pickup", "event": "delete", "commit": ' . AAPP::JSON::json_str($commit_sha)
          . ', "idea": ' . AAPP::JSON::json_obj(
            date        => AAPP::JSON::json_str( $target_item->{date} ),
            title       => AAPP::JSON::json_str( $target_item->{title} ),
            file        => AAPP::JSON::json_str( $target_item->{file} ),
            description => AAPP::JSON::json_str( $target_item->{description} ),
          ) . '}'
    );

    return RETURN_OK;
}

sub _refuse
{
    my ( $json, $msg ) = @_;
    if ($json) {
        my $doc = AAPP::JSON::json_obj(
            command => AAPP::JSON::json_str('pickup'),
            action  => AAPP::JSON::json_str('delete'),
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
