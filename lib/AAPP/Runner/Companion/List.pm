package AAPP::Runner::Companion::List;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Runner            ();
use AAPP::Runner::Companion ();
use AAPP::Util              ();

# 'list'
our %SPEC = (
    verb    => 'companion list',
    targets => [],
    texts   => 0,
);

# Usage     : AAPP::Runner::Companion::List->run()
# Purpose   : 'aapp companion list': each registered companion with its mode, branch and path; as text,
#             one line each.
# Returns   : The result: companions (each name, mode, branch, path); a refusal for an argument.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my @companions;
    foreach my $name ( AAPP::Runner::Companion::names() ) {
        my $path = AAPP::Runner::Companion::git_config("aapp.companion.$name.path");
        push @companions, {
            name   => $name,
            mode   => AAPP::Runner::Companion::git_config("aapp.companion.$name.mode") || 'unknown',
            branch => -d $path ? AAPP::Runner::Companion::metrics($path)->{branch} : 'unknown',
            path   => $path,
        };
    }
    my $data = { companions => \@companions };
    if ( !@companions ) {
        return { rc => RETURN_OK, message => 'No companion repositories registered.', data => $data, notices => [] };
    }
    if ( !$AAPP::Runner::global_json ) {
        printf( "%-14s [%-8s] (%s) %s\n", @{$_}{qw(name mode branch path)} ) foreach @companions;
    }
    return { rc => RETURN_OK, message => '', data => $data, notices => [] };
}

1;
