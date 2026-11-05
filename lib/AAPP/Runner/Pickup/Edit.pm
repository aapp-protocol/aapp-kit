package AAPP::Runner::Pickup::Edit;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Path ();

use AAPP::CommitEngine ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_PICKUP_TITLE_MAX);
use AAPP::HookDispatcher ();
use AAPP::JSON ();
use AAPP::Logger ();
use AAPP::Paths ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::State ();

our $USAGE = 'aapp pickup edit "<key>" "<new title>" "<file>" "<description>"';

# Usage     : AAPP::Runner::Pickup::Edit->run($key, $new_title, $file, $desc)
# Purpose   : Edits idea fields by exact title or fingerprint-guarded 1-based index.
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

    my $key       = shift(@args);
    my $new_title = shift(@args) // '';
    my $new_file  = shift(@args) // '';
    my $new_desc  = shift(@args) // '';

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
        '{"command": "pickup", "event": "edit", "args": [' . join( ', ', map { AAPP::JSON::json_str($_) } @orig_args ) . ']}'
    );
    if ( $pre_rc != 0 ) {
        return RETURN_FAIL;
    }

    my $final_title = $target_item->{title};
    if ( $new_title ne '' ) {
        $new_title =~ s/^\s+|\s+$//g;
        if ( $new_title =~ /:/ ) {
            return _refuse( $json, "New title '$new_title' cannot contain colons." );
        }
        my $max_len = AAPP::Pickup::pickup_title_max();
        if ( length($new_title) > $max_len ) {
            return _refuse( $json, "New title '$new_title' is " . length($new_title) . " characters; at most $max_len (aapp.pickupTitleMax)." );
        }
        if ( lc($new_title) ne lc( $target_item->{title} ) ) {
            my ( $all_items ) = AAPP::Pickup::read_pickup( $pickup_file, $pickup_dir );
            if ( grep { lc( $_->{title} ) eq lc($new_title) } @$all_items ) {
                return _refuse( $json, "An idea with title '$new_title' already exists in pickup.md." );
            }
        }
        $final_title = $new_title;
    }

    my @paths_to_commit = ('pickup.md');
    my $final_file = $target_item->{file};
    if ( lc($new_file) eq 'none' ) {
        # Unlink existing file if present
        if ( $target_item->{file} ne '' ) {
            my $old_path = "$pickup_dir/$target_item->{file}";
            if ( -f $old_path ) {
                unlink $old_path;
                push @paths_to_commit, "pickup/$target_item->{file}";
            }
        }
        $final_file = '';
    } elsif ( $new_file ne '' ) {
        $new_file =~ s/^\s+|\s+$//g;
        if ( !AAPP::Pickup::validate_file_path($new_file) ) {
            return _refuse( $json, "Invalid file path '$new_file': traversal (.. or leading /) is prohibited." );
        }
        if ( $new_file =~ m{^sort/([^/]+)/} ) {
            File::Path::make_path("$pickup_dir/sort/$1");
        }
        $final_file = $new_file;
    }

    my $final_desc = $target_item->{description};
    if ( $new_desc ne '' ) {
        $new_desc =~ s/^\s+|\s+$//g;
        if ( $new_desc =~ /\n/ ) {
            return _refuse( $json, "New description must be a single line without newlines." );
        }
        $final_desc = $new_desc;
    }

    # Replace the matching line in pickup.md
    my ( $items, $raw_lines ) = AAPP::Pickup::read_pickup( $pickup_file, $pickup_dir );
    my $old_raw = $target_item->{raw_line};
    my $new_raw = AAPP::Pickup::format_line(
        $target_item->{date},
        $final_title,
        $final_file,
        $final_desc,
        $target_item->{checked}
    );

    my $found = 0;
    for my $l (@$raw_lines) {
        if ( $l eq $old_raw ) {
            $l = $new_raw;
            $found = 1;
            last;
        }
    }

    unless ($found) {
        return _refuse( $json, "Could not locate original line in $pickup_file." );
    }

    if ( open my $pfh, '>:encoding(UTF-8)', $pickup_file ) {
        for my $l (@$raw_lines) {
            print $pfh "$l\n";
        }
        close $pfh;
    } else {
        return _refuse( $json, "Could not write $pickup_file: $!" );
    }

    my $subj = "plan(refine): pickup edit $final_title";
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
            action  => AAPP::JSON::json_str('edit'),
            commit  => AAPP::JSON::json_str($commit_sha),
            idea    => AAPP::JSON::json_obj(
                date        => AAPP::JSON::json_str( $target_item->{date} ),
                title       => AAPP::JSON::json_str($final_title),
                file        => AAPP::JSON::json_str($final_file),
                description => AAPP::JSON::json_str($final_desc),
            ),
        );
        print STDOUT "$doc\n";
    } else {
        AAPP::Logger::print_msg( 'NOTICE', "Edited pickup idea: $final_title" );
    }

    AAPP::HookDispatcher::dispatch_hook(
        'post-pickup',
        '{"command": "pickup", "event": "edit", "commit": ' . AAPP::JSON::json_str($commit_sha)
          . ', "idea": ' . AAPP::JSON::json_obj(
            date        => AAPP::JSON::json_str( $target_item->{date} ),
            title       => AAPP::JSON::json_str($final_title),
            file        => AAPP::JSON::json_str($final_file),
            description => AAPP::JSON::json_str($final_desc),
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
            action  => AAPP::JSON::json_str('edit'),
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
