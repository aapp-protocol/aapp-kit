package AAPP::Runner::Pickup::Commit;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::CommitEngine ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_PICKUP_TITLE_MAX DEFAULT_SUBJECT_MAX_LEN);
use AAPP::HookDispatcher ();
use AAPP::JSON ();
use AAPP::Logger ();
use AAPP::Paths ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::State ();

our $USAGE = 'aapp pickup commit "<msg>"';

# Usage     : AAPP::Runner::Pickup::Commit->run($msg)
# Purpose   : Validates manual edits to .plans/pickup.md (all 4 cells valid) and commits. Sole successor to refine pickup.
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

    my $msg = shift(@args);
    $msg =~ s/^\s+|\s+$//g;
    if ( $msg eq '' ) {
        return _refuse( $json, "Commit message cannot be empty. Usage: $USAGE" );
    }

    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return _refuse( $json, ".plans directory not found. Run 'aapp init'." );
    }

    my $pickup_file = "$plans/pickup.md";
    my $pickup_dir  = "$plans/pickup";

    unless ( -f $pickup_file ) {
        return _refuse( $json, "File $pickup_file not found." );
    }

    # Validate all lines in pickup.md
    open my $fh, '<:encoding(UTF-8)', $pickup_file or return _refuse( $json, "Cannot read $pickup_file: $!" );
    my @lines = <$fh>;
    close $fh;

    my %seen_titles;
    my $line_num = 0;
    my $max_title_len = AAPP::Pickup::pickup_title_max();

    for my $line (@lines) {
        $line_num++;
        chomp $line;
        next if $line =~ /^\s*$/ || $line =~ /^#/;

        if ( $line =~ /^\s*-\s*\[([ xX])\]/ ) {
            my $parsed = AAPP::Pickup::parse_line( $line, $pickup_dir );
            unless ($parsed) {
                return _refuse( $json, "Line $line_num in pickup.md is malformed; expected 4 fields: - [ ] <Date> : <Title> : <file> : <description>" );
            }
            if ( length( $parsed->{title} ) > $max_title_len ) {
                return _refuse( $json, "Line $line_num: title '$parsed->{title}' is " . length( $parsed->{title} ) . " characters; at most $max_title_len (aapp.pickupTitleMax)." );
            }
            if ( $seen_titles{ lc( $parsed->{title} ) } ) {
                return _refuse( $json, "Line $line_num: duplicate title '$parsed->{title}' found in pickup.md." );
            }
            $seen_titles{ lc( $parsed->{title} ) } = 1;
        }
    }

    # Check git status of pickup.md and pickup/
    my ( $st_ok, $status_out ) = AAPP::Paths::git_capture( '-C', $plans, 'status', '--porcelain', '--', 'pickup.md', 'pickup/' );
    $status_out =~ s/^\s+|\s+$//g if $st_ok;
    if ( !$st_ok || $status_out eq '' ) {
        return _refuse( $json, "Nothing to commit: .plans/pickup.md and .plans/pickup/ have no changes." );
    }

    # Parse modified paths
    my @paths_to_commit = ('pickup.md');
    for my $s_line ( split( /\n/, $status_out ) ) {
        if ( $s_line =~ /^[ MADRCU?]{2}\s+(.*)$/ ) {
            my $p = $1;
            push @paths_to_commit, $p unless grep { $_ eq $p } @paths_to_commit;
        }
    }

    my $subject = "plan(refine): pickup $msg";
    if ( length($subject) > DEFAULT_SUBJECT_MAX_LEN ) {
        return _refuse( $json, "Commit subject '$subject' exceeds 72 characters (" . length($subject) . ")." );
    }

    # pre-pickup hook gate
    my $pre_rc = AAPP::HookDispatcher::dispatch_hook(
        'pre-pickup',
        '{"command": "pickup", "event": "commit", "args": [' . join( ', ', map { AAPP::JSON::json_str($_) } @orig_args ) . ']}'
    );
    if ( $pre_rc != 0 ) {
        return RETURN_FAIL;
    }

    my $c_rc = AAPP::CommitEngine::plans_commit( $subject, @paths_to_commit );
    if ( $c_rc != RETURN_OK ) {
        return RETURN_FAIL;
    }

    my $commit_sha = AAPP::Pickup::last_commit_sha($plans) // '';

    if ($json) {
        my $doc = AAPP::JSON::json_obj(
            command => AAPP::JSON::json_str('pickup'),
            action  => AAPP::JSON::json_str('commit'),
            commit  => AAPP::JSON::json_str($commit_sha),
            message => AAPP::JSON::json_str($msg),
            paths   => AAPP::JSON::json_list( map { AAPP::JSON::json_str($_) } @paths_to_commit ),
        );
        print STDOUT "$doc\n";
    } else {
        AAPP::Logger::print_msg( 'NOTICE', "Committed pickup edits ($commit_sha): $msg" );
    }

    AAPP::HookDispatcher::dispatch_hook(
        'post-pickup',
        '{"command": "pickup", "event": "commit", "commit": ' . AAPP::JSON::json_str($commit_sha)
          . ', "message": ' . AAPP::JSON::json_str($msg) . '}'
    );

    return RETURN_OK;
}

sub _refuse
{
    my ( $json, $msg ) = @_;
    if ($json) {
        my $doc = AAPP::JSON::json_obj(
            command => AAPP::JSON::json_str('pickup'),
            action  => AAPP::JSON::json_str('commit'),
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
