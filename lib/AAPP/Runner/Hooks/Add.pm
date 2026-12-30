package AAPP::Runner::Hooks::Add;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL DEFAULT_HOOK_TIMEOUT);
use AAPP::Hook          ();
use AAPP::Logger        ();
use AAPP::Runner        ();
use AAPP::Runner::Hooks ();
use AAPP::Util          ();

# 'add [ <path> event <event> [ timeout <seconds> ] [ mode <gate|notify> | local ] ]'
our %SPEC = (
    verb     => 'hooks add',
    targets  => [ { name => 'path', count => 'optional', check => sub { return ( $_[0] // '' ) ne '' ? 1 : 0; } } ],
    keywords => { event => 'optional', timeout => 'optional', mode => 'optional' },
    tokens   => ['local'],
    texts    => 0,
);

# Usage     : AAPP::Runner::Hooks::Add->run([ <path>, 'event', <event>, [ 'timeout', <s> ], [ 'mode', <m> | 'local' ] ])
# Purpose   : 'aapp hooks add': registers a script for an event, in the team's registry (committed) and on
#             this machine; with 'local' on this machine only. Without a path: the team's hooks that this
#             machine lacks or has otherwise.
# Returns   : The result: registered [{ event, path, sha256, timeout, mode }], committed; RETURN_WARN for a
#             script that is not committed; a refusal, which writes nothing.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    return AAPP::Runner::refusal($parsed) if $rc != RETURN_OK;
    ( $rc, my $want ) = _wanted($parsed);
    return AAPP::Runner::refusal("$want; see 'aapp help hooks'") if $rc != RETURN_OK;
    my $why = AAPP::Runner::Hooks::root_missing( 'add', @args );
    return AAPP::Runner::refusal($why) if defined $why;
    ( $rc, my $done ) = AAPP::Hook::register( sub { return $want ? AAPP::Hook::add_hook($want) : AAPP::Hook::add_team_hooks(); } );
    return AAPP::Runner::refusal($done) if $rc != RETURN_OK;

    my @hooks = @{ $done->{put} };
    AAPP::Logger::print_msg( RETURN_WARN, $_, 1 ) foreach @{ $done->{warnings} };
    my $message = @hooks ? join( "\n   ", 'Registered on this machine:', map { sprintf( '%s  %s [%s, %ss]', @{$_}{qw(event path mode timeout)} ) } @hooks ) : "Every hook of the team's registry is registered on this machine.";
    $message .= "\n   Committed in $AAPP::Hook::TEAM_REGISTRY." if $done->{committed};
    return { rc => @{ $done->{warnings} } ? RETURN_WARN : RETURN_OK, message => $message, data => AAPP::Runner::Hooks::change_data( 'registered', \@hooks, $done->{committed} ) };
}

# Usage     : my ($rc, $want) = _wanted($parsed)
# Purpose   : The hook the arguments describe, its defaults filled in.
# Returns   : (RETURN_OK, { path, event, timeout, mode }), undef in its place without a path; or
#             (RETURN_FAIL, $message).
sub _wanted
{
    my ($parsed) = @_;
    my ($path) = @{ $parsed->{targets} };
    my ( $event, $timeout, $mode ) = @{ $parsed->{keywords} }{qw(event timeout mode)};
    my $local = $parsed->{tokens}{local};
    if ( !defined $path ) {
        return ( RETURN_OK, undef ) if !$local && !%{ $parsed->{keywords} };
        return ( RETURN_FAIL, "'hooks add' alone registers the team's hooks; with other words it needs the script's path first" );
    }
    my ( $rc, $why ) = AAPP::Runner::Hooks::event_check($event);
    return ( $rc, $why ) if $rc != RETURN_OK;
    if ( defined $timeout && $timeout !~ /\A[1-9][0-9]*\z/ ) {
        return ( RETURN_FAIL, "The timeout '$timeout' is not a whole number of seconds above 0" );
    }
    if ( defined $mode ) {
        return ( RETURN_FAIL, "'mode' and 'local' exclude each other: a 'local' hook only observes" ) if $local;
        ( $rc, $why ) = AAPP::Util::allow_list( $mode, \@AAPP::Hook::MODES );
        return ( $rc, "The mode $why" ) if $rc != RETURN_OK;
    }
    if ( $local && $event =~ /^on-/ && $event ne 'on-pickup' ) {
        return ( RETURN_FAIL, "A 'local' hook cannot be registered for $event: its hook does the step's work, and that is the team's" );
    }
    $mode = $local ? $AAPP::Hook::LOCAL_MODE : $mode // AAPP::Hook::default_mode($event);
    return ( RETURN_OK, { path => $path, event => $event, timeout => ( $timeout // DEFAULT_HOOK_TIMEOUT ) + 0, mode => $mode } );
}

1;
