package AAPP::Runner::Hooks::Hash;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Hook   ();
use AAPP::Runner ();
use AAPP::Util   ();

# 'hash <path> [ event <event> ] [ timeout <seconds> ] [ mode <gate|notify> ]'
our %SPEC = (
    verb     => 'hooks hash',
    targets  => [ { name => 'path', count => 'one', check => sub { return ( $_[0] // '' ) ne '' ? 1 : 0 } } ],
    keywords => { event => 'optional', timeout => 'optional', mode => 'optional' },
    texts    => 0,
);

# Usage     : AAPP::Runner::Hooks::Hash->run(<path> [event <e>] [timeout <s>] [mode <m>])
# Purpose   : 'aapp hooks hash': the five-column registry line of a handler, alone on stdout (its title
#             on stderr), so '>> registry.tsv' appends it; a handler that is not executable is a
#             warning notice.
# Returns   : The result: event, path, sha256, timeout, mode, executable, line; a refusal for an argument
#             or a file that is missing.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $path = $parsed->{targets}[0];
    my ( $event, $timeout, $mode ) = @{ $parsed->{keywords} }{qw(event timeout mode)};
    my $pointer = "; see 'aapp help hooks'";
    if ( defined $event && !grep { $_ eq $event } AAPP::Hook::events() ) {
        return AAPP::Runner::refusal( "Unknown event '$event'. Known: " . join( ', ', AAPP::Hook::events() ) . $pointer );
    }
    if ( defined $timeout && $timeout !~ /^[1-9][0-9]*$/ ) {
        return AAPP::Runner::refusal( "The timeout '$timeout' is not a whole number of seconds above 0" . $pointer );
    }
    if ( defined $mode ) {
        my ( $m_rc, $why ) = AAPP::Util::allow_list( $mode, \@AAPP::Hook::MODES );
        if ( $m_rc != RETURN_OK ) {
            return AAPP::Runner::refusal( "The mode $why" . $pointer );
        }
    }
    my ( $h_rc, $data ) = AAPP::Hook::hash_line( $path, $event, $timeout, $mode );
    if ( $h_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($data);
    }
    my @notices;
    if ( !$data->{executable} ) {
        push @notices, [ 'warning', 'Hooks', "File '$path' is not executable. Run 'chmod +x $path'." ];
    }
    if ( !$AAPP::Runner::global_json ) {
        print STDERR "📋 Generated 5-column line for $AAPP::Hook::REGISTRY:\n";
        print "$data->{line}\n";
    }
    return { rc => RETURN_OK, message => '', data => $data, notices => \@notices };
}

1;
