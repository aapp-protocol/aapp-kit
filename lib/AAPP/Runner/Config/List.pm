package AAPP::Runner::Config::List;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Config    ();
use AAPP::Constants qw(RETURN_OK);
use AAPP::Runner    ();
use AAPP::Runner::Config ();
use AAPP::Settings  ();
use AAPP::Util      ();

# 'list [ all ]'
our %SPEC = ( verb => 'config list', targets => [], tokens => ['all'], texts => 0 );

# Usage     : AAPP::Runner::Config::List->run( [ 'all' ] )
# Purpose   : 'aapp config list': every setting that is set, with where it comes from; 'all' adds the
#             others with their defaults.
# Returns   : The result: settings [{ key, values, source, default, unread }]; a refusal for settings that
#             cannot be read.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    return AAPP::Runner::refusal($parsed) if $rc != RETURN_OK;
    ( $rc, my $why ) = AAPP::Config::load();
    return AAPP::Runner::refusal($why) if $rc != RETURN_OK;

    my ( @rows, @view );
    foreach my $name ( _names() ) {
        my $row = AAPP::Runner::Config::row($name);
        my $set = @{ $row->{values} } || @{ $row->{unread} };
        next if !$set && !$parsed->{tokens}{all};
        push @rows, $row;
        push @view, map { "$name = $_  (" . AAPP::Runner::Config::level_text( $row->{source} ) . ')' } @{ $row->{values} };
        push @view, defined $row->{default} ? "$name = $row->{default}  (default)" : "$name  (not set)" if !@{ $row->{values} };
        foreach my $level ( @{ $row->{unread} } ) {
            push @view, map { "   not read: $_ (" . AAPP::Runner::Config::level_text( $level->{source} ) . ')' } @{ $level->{values} };
        }
    }
    return { rc => RETURN_OK, message => @rows ? '' : 'No setting is set.', data => { settings => \@rows }, view => \@view };
}

# Usage     : my @names = _names()
# Purpose   : Every setting in the table's order, those with a name in angle brackets as this repository
#             has them.
# Returns   : List of keys.
sub _names
{
    my @names;
    foreach my $name ( AAPP::Settings::names() ) {
        if ( $name !~ /<[a-z]+>/ ) {
            push @names, $name;
            next;
        }
        my ( $before, $after ) = map { AAPP::Config::canonical_key($_) } split( /<[a-z]+>/, $name, 2 );
        push @names, map { AAPP::Settings::find($_)->{name} } grep { /\A\Q$before\E[^.]+\Q$after\E\z/i } AAPP::Config::keys_with_prefix($before);
    }
    return @names;
}

1;
