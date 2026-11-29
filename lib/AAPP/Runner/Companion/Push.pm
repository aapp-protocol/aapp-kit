package AAPP::Runner::Companion::Push;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Runner            ();
use AAPP::Runner::Companion ();
use AAPP::Util              ();
use AAPP::Git::Remote       ();

# 'push <name>'
our %SPEC = (
    verb    => 'companion push',
    targets => [$AAPP::Runner::Companion::NAME],
    texts   => 0,
);

# Usage     : AAPP::Runner::Companion::Push->run($name)
# Purpose   : 'aapp companion push': pushes a clean companion to its upstream branch, never forced.
# Returns   : The result: name, mode, path; a refusal.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ($name) = @{ $parsed->{targets} };
    my $path = AAPP::Runner::Companion::git_config("aapp.companion.$name.path");
    return AAPP::Runner::refusal("Companion '$name' not found.") if $path eq '' || !-d $path;
    my $m = AAPP::Runner::Companion::metrics($path);
    return AAPP::Runner::refusal("'$name' has $m->{dirty} uncommitted changes; commit or stash before push.") if $m->{dirty} > 0;
    return AAPP::Runner::refusal("'$name' has no configured upstream tracking branch.") if !$m->{upstream};
    my $mode = AAPP::Runner::Companion::git_config("aapp.companion.$name.mode");
    my $data = { name => $name, mode => $mode, path => $path };
    if ( ( AAPP::Git::Remote::push_refs( undef, [], { dir => $path, show => 1 } ) )[0] != RETURN_OK ) {
        return { rc => RETURN_FAIL, message => "Pushing '$name' failed.", data => $data, notices => [] };
    }
    AAPP::Runner::Companion::observed( 'push', $name, $mode, $path, $m );
    return { rc => RETURN_OK, message => "📤 [Companion] Pushed '$name' to its upstream.", data => $data, notices => [] };
}

1;
