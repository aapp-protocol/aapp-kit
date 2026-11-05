package AAPP::Runner::Pickup::Add;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Path ();

use AAPP::CommitEngine ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_PICKUP_TITLE_MAX PICKUP_DATE_REGEX);
use AAPP::HookDispatcher ();
use AAPP::JSON ();
use AAPP::Logger ();
use AAPP::Paths ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::State ();

our $USAGE = 'aapp pickup add "<title>" "<file>" "<description>" | aapp pickup add stdin [json]';

# Usage     : AAPP::Runner::Pickup::Add->run(@args)
# Purpose   : Adds one idea via positional CLI arguments, or single/batch ideas via strict stdin JSON.
# Returns   : RETURN_OK; RETURN_FAIL on validation or hook refusal.
sub run
{
    my ( $class, @args ) = @_;
    my @orig_args = @args;
    my $json = $AAPP::Runner::global_json || grep { $_ eq 'json' } @args;
    @args = grep { $_ ne 'json' } @args;

    if ( !@args ) {
        return _refuse( $json, "Usage: $USAGE" );
    }

    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return _refuse( $json, ".plans directory not found. Run 'aapp init'." );
    }

    my $pickup_file = "$plans/pickup.md";
    my $pickup_dir  = "$plans/pickup";
    File::Path::make_path($pickup_dir) unless -d $pickup_dir;

    my ( $existing_items, $raw_lines ) = AAPP::Pickup::read_pickup( $pickup_file, $pickup_dir );
    my %seen_titles = map { lc( $_->{title} ) => 1 } @$existing_items;

    my @ideas_to_add;

    if ( $args[0] eq 'stdin' ) {
        my $input = do { local $/; <STDIN> };
        if ( !defined $input || $input =~ /^\s*$/ ) {
            return _refuse( $json, "No JSON input received on stdin." );
        }
        my ( $j_rc, $decoded ) = AAPP::JSON::decode($input); $decoded = undef if $j_rc != RETURN_OK;
        if ( !$decoded ) {
            return _refuse( $json, "Invalid JSON input on stdin: strictly JSON format required." );
        }
        my @raw_list = ref($decoded) eq 'ARRAY' ? @$decoded : ($decoded);
        for my $raw (@raw_list) {
            if ( ref($raw) ne 'HASH' ) {
                return _refuse( $json, "JSON input must be an object or array of objects." );
            }
            my $v_rc = _validate_idea( $raw, \%seen_titles, $json );
            return $v_rc if $v_rc != RETURN_OK;
            push @ideas_to_add, $raw;
        }
    } else {
        if ( @args < 3 ) {
            return _refuse( $json, "Usage: $USAGE" );
        }
        my ( $title, $file, $desc ) = splice( @args, 0, 3 );
        my $idea = {
            title       => $title,
            file        => $file,
            description => $desc,
        };
        my $v_rc = _validate_idea( $idea, \%seen_titles, $json );
        return $v_rc if $v_rc != RETURN_OK;
        push @ideas_to_add, $idea;
    }

    # pre-pickup hook gate
    my $pre_rc = AAPP::HookDispatcher::dispatch_hook(
        'pre-pickup',
        '{"command": "pickup", "event": "add", "args": [' . join( ', ', map { AAPP::JSON::json_str($_) } @orig_args ) . ']}'
    );
    if ( $pre_rc != 0 ) {
        return RETURN_FAIL;
    }

    my @paths_to_commit = ('pickup.md');
    my @new_lines;

    for my $idea (@ideas_to_add) {
        my $date = $idea->{date} // AAPP::Pickup::today_utc();
        my $file = $idea->{file} // '';
        my $cat  = $idea->{category} // '';

        if ( $cat ne '' && $file ne '' && $file !~ m{^sort/} ) {
            $file = "sort/$cat/$file";
        }

        # If content provided, write file
        if ( defined $idea->{content} && $file ne '' ) {
            my $target_path = "$pickup_dir/$file";
            my $parent_dir  = File::Basename::dirname($target_path);
            File::Path::make_path($parent_dir) unless -d $parent_dir;

            if ( open my $cfh, '>:encoding(UTF-8)', $target_path ) {
                print $cfh $idea->{content};
                close $cfh;
                
            } else {
                return _refuse( $json, "Could not write detail file '$target_path': $!" );
            }
        } elsif ( $file ne '' ) {
            # Ensure sort/<cat> folder exists if path points to it
            if ( $file =~ m{^sort/([^/]+)/} ) {
                File::Path::make_path("$pickup_dir/sort/$1");
            }
        }

        $idea->{date} = $date;
        $idea->{file} = $file;
        my $line = AAPP::Pickup::format_line( $date, $idea->{title}, $file, $idea->{description}, 0 );
        push @new_lines, $line;
    }

    # Append lines to pickup.md
    if ( open my $pfh, '>>:encoding(UTF-8)', $pickup_file ) {
        for my $l (@new_lines) {
            print $pfh "$l\n";
        }
        close $pfh;
    } else {
        return _refuse( $json, "Could not append to $pickup_file: $!" );
    }

    # Commit in .plans worktree
    my $subj;
    if ( @ideas_to_add == 1 ) {
        $subj = "plan(refine): pickup add " . $ideas_to_add[0]->{title};
    } else {
        $subj = "plan(refine): pickup add batch (" . scalar(@ideas_to_add) . " ideas)";
    }
    # Enforce subject max len
    if ( length($subj) > 72 ) {
        $subj = substr( $subj, 0, 69 ) . '...';
    }

    my $c_rc = AAPP::CommitEngine::plans_commit( $subj, @paths_to_commit );
    if ( $c_rc != RETURN_OK ) {
        return RETURN_FAIL;
    }

    my $commit_sha = AAPP::Pickup::last_commit_sha($plans) // '';

    # Output and post-pickup hook
    if ($json) {
        my @json_added;
        for my $it (@ideas_to_add) {
            push @json_added, AAPP::JSON::json_obj(
                date        => AAPP::JSON::json_str( $it->{date} ),
                title       => AAPP::JSON::json_str( $it->{title} ),
                file        => AAPP::JSON::json_str( $it->{file} ),
                description => AAPP::JSON::json_str( $it->{description} ),
            );
        }
        my $doc = AAPP::JSON::json_obj(
            command => AAPP::JSON::json_str('pickup'),
            action  => AAPP::JSON::json_str('add'),
            commit  => AAPP::JSON::json_str($commit_sha),
            count   => AAPP::JSON::json_num( scalar(@ideas_to_add) ),
            added   => AAPP::JSON::json_list(@json_added),
        );
        print STDOUT "$doc\n";
    } else {
        for my $it (@ideas_to_add) {
            AAPP::Logger::print_msg( 'NOTICE', "Added pickup idea: $it->{title}" );
        }
    }

    for my $it (@ideas_to_add) {
        AAPP::HookDispatcher::dispatch_hook(
            'post-pickup',
            '{"command": "pickup", "event": "add", "commit": ' . AAPP::JSON::json_str($commit_sha)
              . ', "idea": ' . AAPP::JSON::json_obj(
                date        => AAPP::JSON::json_str( $it->{date} ),
                title       => AAPP::JSON::json_str( $it->{title} ),
                file        => AAPP::JSON::json_str( $it->{file} ),
                description => AAPP::JSON::json_str( $it->{description} ),
              ) . '}'
        );
    }

    return RETURN_OK;
}

sub _validate_idea
{
    my ( $idea, $seen, $json ) = @_;

    my $title = $idea->{title};
    if ( !defined $title || $title =~ /^\s*$/ ) {
        return _refuse( $json, "Idea title is required." );
    }
    $title =~ s/^\s+|\s+$//g;
    $idea->{title} = $title;

    if ( $title =~ /:/ ) {
        return _refuse( $json, "Title '$title' cannot contain colons." );
    }

    my $max_len = AAPP::Pickup::pickup_title_max();
    if ( length($title) > $max_len ) {
        return _refuse( $json, "Title '$title' is " . length($title) . " characters; at most $max_len (aapp.pickupTitleMax)." );
    }

    if ( $seen->{ lc($title) } ) {
        return _refuse( $json, "An idea with title '$title' already exists in pickup.md." );
    }
    $seen->{ lc($title) } = 1;

    my $desc = $idea->{description};
    if ( !defined $desc || $desc =~ /^\s*$/ ) {
        return _refuse( $json, "Idea description is required." );
    }
    $desc =~ s/^\s+|\s+$//g;
    if ( $desc =~ /\n/ ) {
        return _refuse( $json, "Idea description must be a single line without newlines." );
    }
    $idea->{description} = $desc;

    my $file = $idea->{file} // '';
    $file =~ s/^\s+|\s+$//g;
    $idea->{file} = $file;

    if ( $file ne '' && !AAPP::Pickup::validate_file_path($file) ) {
        return _refuse( $json, "Invalid file path '$file': traversal (.. or leading /) is prohibited." );
    }

    if ( defined $idea->{date} && $idea->{date} !~ PICKUP_DATE_REGEX ) {
        return _refuse( $json, "Invalid date format '$idea->{date}'; expected YYYY-MM-DD." );
    }

    return RETURN_OK;
}

sub _refuse
{
    my ( $json, $msg ) = @_;
    if ($json) {
        my $doc = AAPP::JSON::json_obj(
            command => AAPP::JSON::json_str('pickup'),
            action  => AAPP::JSON::json_str('add'),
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
