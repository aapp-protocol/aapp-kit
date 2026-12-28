package AAPP::Runner::Companion::Status;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Runner            ();
use AAPP::Runner::Companion ();
use AAPP::Util              ();

# 'status [ <name> ]'
our %SPEC = (
    verb    => 'companion status',
    targets => [ { %{$AAPP::Runner::Companion::NAME}, count => 'optional' } ],
    texts   => 0,
);

# Usage     : AAPP::Runner::Companion::Status->run( [ $name ] )
# Purpose   : 'aapp companion status': each companion's branch, ahead/behind its upstream, uncommitted
#             count and last fetch, read offline; as text, one line each.
# Returns   : The result: companions (each name, mode, path, missing, branch, ahead, behind, dirty,
#             fetched); a refusal for an unknown name.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $target = $parsed->{targets}[0];
    my @names  = AAPP::Runner::Companion::names();
    if ( defined $target ) {
        return AAPP::Runner::refusal("Companion '$target' not found.") if AAPP::Runner::Companion::git_config("aapp.companion.$target.path") eq '';
        @names = ($target);
    }
    if ( !@names ) {
        return { rc => RETURN_OK, message => "No companion repositories registered. Run 'aapp companion add' to register one.", data => { companions => [] } };
    }
    my @companions = map { companion_state($_) } @names;
    return { rc => RETURN_OK, message => '', data => { companions => \@companions }, view => [ map { line_view($_) } @companions ] };
}

# Usage     : my $c = companion_state($name)
# Purpose   : One companion's state for 'aapp companion status': read, then its status event and hook.
# Returns   : What companion_read gives.
sub companion_state
{
    my ($name) = @_;
    my $c = companion_read($name);
    AAPP::Runner::Companion::observed( 'status', $name, $c->{mode}, $c->{path}, $c ) if !$c->{missing};
    return $c;
}

# Usage     : my $c = companion_read($name)
# Purpose   : One companion's state, its metrics read offline; no event, no hook ('aapp status' reads it).
# Returns   : { name, mode, path, missing, branch, ahead, behind, dirty, fetched }
sub companion_read
{
    my ($name) = @_;
    my $path = AAPP::Runner::Companion::git_config("aapp.companion.$name.path");
    my $mode = AAPP::Runner::Companion::git_config("aapp.companion.$name.mode") || 'unknown';
    if ( !AAPP::Runner::Companion::present($path) ) {
        return { name => $name, mode => $mode, path => $path, missing => 1, branch => '', ahead => 0, behind => 0, dirty => 0, fetched => '' };
    }
    my $m = AAPP::Runner::Companion::metrics( $path, AAPP::Runner::Companion::landing_ref($name) );
    return {
        name    => $name,
        mode    => $mode,
        path    => $path,
        missing => 0,
        branch  => $m->{branch},
        ahead   => $m->{ahead},
        behind  => $m->{behind},
        dirty   => $m->{dirty},
        fetched => AAPP::Runner::Companion::fetched_at($path),
    };
}

# Usage     : my $line = line_view($c)
# Purpose   : One companion's state as a line: missing, or branch, ahead, behind, dirty, last fetch.
# Returns   : The line.
sub line_view
{
    my ($c) = @_;
    if ( $c->{missing} ) {
        return sprintf( '  • %-14s [%s] missing at %s', $c->{name}, $c->{mode}, $c->{path} );
    }
    return sprintf( '  • %-14s [%s] (%s) -> ahead: %d, behind: %d, dirty: %d%s',
        $c->{name}, $c->{mode}, $c->{branch}, $c->{ahead}, $c->{behind}, $c->{dirty}, $c->{fetched} eq '' ? '' : " (fetched: $c->{fetched})" );
}

1;
