package AAPP::Runner::Pickup::Delete;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::HookDispatcher ();
use AAPP::JSON ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::Runner::Pickup ();
use AAPP::Util ();

# 'delete <key>'
our %SPEC = (
    verb    => 'pickup delete',
    targets => [ { name => 'key', count => 'one' } ],
    texts   => 0,
);

# Usage     : AAPP::Runner::Pickup::Delete->run($key)
# Purpose   : Removes an idea, found by exact title or fingerprint-guarded 1-based index, with its detail
#             file, and commits.
# Returns   : The result: the commit and the idea removed; a refusal on error.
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

    my ( $r_rc, $item, $err ) = AAPP::Pickup::resolve_key( $parsed->{targets}[0], $paths->{file}, $paths->{dir} );
    if ( $r_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($err);
    }

    if ( AAPP::Runner::Pickup::gate( 'delete', @args ) != RETURN_OK ) {
        return AAPP::Runner::refusal("The pre-pickup hook refused 'pickup delete'.");
    }

    my @commit_paths = ('pickup.md');
    if ( $item->{file} ne '' && -f "$paths->{dir}/$item->{file}" ) {
        unlink("$paths->{dir}/$item->{file}");
        push @commit_paths, "pickup/$item->{file}";
    }

    my ( $w_rc, $why ) = AAPP::Runner::Pickup::remove_line( $item, $paths );
    if ( $w_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($why);
    }

    my $sha;
    ( $rc, $sha ) = AAPP::Runner::Pickup::commit( 'delete', $item->{title}, @commit_paths );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($sha);
    }

    my $idea = AAPP::Runner::Pickup::idea_data($item);
    AAPP::HookDispatcher::dispatch_hook( 'post-pickup',
        '{"command": "pickup", "event": "delete", "commit": ' . AAPP::JSON::json_str($sha) . ', "idea": ' . AAPP::JSON::encode($idea) . '}' );
    return AAPP::Runner::Pickup::result( "Deleted pickup idea: $item->{title}", AAPP::Runner::Pickup::fields( commit => $sha, idea => $idea ) );
}

1;
