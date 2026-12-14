package AAPP::Runner::Pickup::Edit;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::HookDispatcher ();
use AAPP::JSON ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::Runner::Pickup ();
use AAPP::Util ();

# 'edit <key> [ file <path> ] "<title>" "<description>"'
our %SPEC = (
    verb     => 'pickup edit',
    targets  => [ { name => 'key', count => 'one' } ],
    keywords => { file => 'optional' },
    texts    => 2,
);

# Usage     : AAPP::Runner::Pickup::Edit->run($key, [file => $path,] $title, $description)
# Purpose   : Replaces an idea's title and description, found by exact title or fingerprint-guarded
#             1-based index; 'file <path>' replaces its file ('file none' removes it), else it stays.
# Returns   : The result: the commit and the idea as written; a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $key, $new_file ) = ( $parsed->{targets}[0], $parsed->{keywords}{file} );
    my ( $new_title, $new_desc ) = map { s/^\s+|\s+$//gr } @{ $parsed->{texts} };
    my $paths;
    ( $rc, $paths ) = AAPP::Runner::Pickup::paths();
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($paths);
    }

    my ( $r_rc, $item, $err ) = AAPP::Pickup::resolve_key( $key, $paths->{file}, $paths->{dir} );
    if ( $r_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($err);
    }

    if ( $new_title eq '' || $new_desc eq '' ) {
        return AAPP::Runner::refusal("A title and a description are required; see 'aapp help pickup'");
    }
    if ( $new_title =~ /:/ ) {
        return AAPP::Runner::refusal("New title '$new_title' cannot contain colons.");
    }
    my ( $m_rc, $max_len ) = AAPP::Pickup::pickup_title_max();
    if ( $m_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($max_len);
    }
    if ( length($new_title) > $max_len ) {
        return AAPP::Runner::refusal( "New title '$new_title' is " . length($new_title) . " characters; at most $max_len (aapp.pickupTitleMax)." );
    }
    if ( lc($new_title) ne lc( $item->{title} ) ) {
        my ($all) = AAPP::Pickup::read_pickup( $paths->{file}, $paths->{dir} );
        if ( grep { lc( $_->{title} ) eq lc($new_title) } @{$all} ) {
            return AAPP::Runner::refusal("An idea with title '$new_title' already exists in pickup.md.");
        }
    }
    if ( $new_desc =~ /\n/ ) {
        return AAPP::Runner::refusal("New description must be a single line without newlines.");
    }
    if ( defined $new_file ) {
        $new_file =~ s/^\s+|\s+$//g;
        if ( lc($new_file) ne 'none' && !AAPP::Pickup::validate_file_path($new_file) ) {
            return AAPP::Runner::refusal("Invalid file path '$new_file': traversal (.. or leading /) is prohibited.");
        }
    }

    if ( AAPP::Runner::Pickup::gate( 'edit', @args ) != RETURN_OK ) {
        return AAPP::Runner::refusal("The pre-pickup hook refused 'pickup edit'.");
    }

    my @commit_paths = ('pickup.md');
    my $final_file   = $item->{file};
    if ( defined $new_file && lc($new_file) eq 'none' ) {
        if ( $item->{file} ne '' && -f "$paths->{dir}/$item->{file}" ) {
            unlink("$paths->{dir}/$item->{file}");
            push @commit_paths, "pickup/$item->{file}";
        }
        $final_file = '';
    } elsif ( defined $new_file ) {
        if ( $new_file =~ m{^sort/([^/]+)/} ) {
            File::Path::make_path("$paths->{dir}/sort/$1");
        }
        $final_file = $new_file;
    }

    my ( undef, $raw_lines ) = AAPP::Pickup::read_pickup( $paths->{file}, $paths->{dir} );
    my $new_raw = AAPP::Pickup::format_line( $item->{date}, $new_title, $final_file, $new_desc, $item->{checked} );
    my $found   = 0;
    foreach my $line ( @{$raw_lines} ) {
        if ( $line eq $item->{raw_line} ) {
            $line  = $new_raw;
            $found = 1;
            last;
        }
    }
    if ( !$found ) {
        return AAPP::Runner::refusal("Could not locate original line in $paths->{file}.");
    }
    my ( $w_rc, $why ) = AAPP::Runner::Pickup::write_lines( $paths, $raw_lines );
    if ( $w_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($why);
    }

    my $sha;
    ( $rc, $sha ) = AAPP::Runner::Pickup::commit( 'edit', $new_title, @commit_paths );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($sha);
    }

    my $idea = AAPP::Runner::Pickup::idea_data( { date => $item->{date}, title => $new_title, file => $final_file, description => $new_desc } );
    AAPP::HookDispatcher::dispatch_hook( 'post-pickup',
        '{"command": "pickup", "event": "edit", "commit": ' . AAPP::JSON::json_str($sha) . ', "idea": ' . AAPP::JSON::encode($idea) . '}' );
    return AAPP::Runner::Pickup::result( "Edited pickup idea: $new_title", AAPP::Runner::Pickup::fields( commit => $sha, idea => $idea ) );
}

1;
