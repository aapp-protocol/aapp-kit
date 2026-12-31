package AAPP::T::Core::Settings;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Find      ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Settings  ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/core/settings.md. Run alone: prove -l t/core/settings.t

# What looks like a setting in the code and is none: a prefix, a key whose last part is a variable.
our %NO_SETTING = map { $_ => 1 } qw(aapp.internal aapp.log aapp.hook aapp.companion aapp.companion.<>.<> aapp.companionparent aapp.planstate);

# Usage     : my %found = keys_in($text)
# Purpose   : The aapp.* keys a text names, in lower case, a name in angle brackets or a variable as '<>'.
# Returns   : A hash: key => as written.
sub keys_in
{
    my ($text) = @_;
    my %found;
    while ( $text =~ /\b(aapp\.[A-Za-z]+(?:\.(?:<[a-z]+>|\$_|\$\{?[a-z_>{}-]+\}?|[A-Za-z]+))*)/g ) {
        my $key = $1;
        $found{ lc( $key =~ s/<[a-z]+>|\$[^.]+/<>/gr ) } = $key;
    }
    return %found;
}

sub test_table_covers_every_key
{
    my ($self) = @_;
    my $kit   = $self->{kit};
    my %table = map { lc( $_ =~ s/<[a-z]+>/<>/r ) => 1 } AAPP::Settings::names();
    $self->eq_or_die( scalar( keys %table ), scalar( my @names = AAPP::Settings::names() ), 'no key stands twice' );

    my %matrix;
    foreach my $line ( split( /\n/, AAPP::Tests::read_text("$kit/docs/reference/03-configuration-matrix.md") ) ) {
        %matrix = ( %matrix, keys_in($line) ) if $line =~ /^### `aapp\./;
    }
    $self->true_or_die( keys %matrix > 50, 'the reference is read' );
    $self->eq_or_die( join( ' ', grep { !$table{$_} } sort keys %matrix ), '', 'every key of the reference is in the table' );
    $self->eq_or_die( join( ' ', grep { !$matrix{$_} } sort keys %table ), '', 'and every key of the table in the reference' );

    my %read;
    File::Find::find( sub { %read = ( %read, map { $_ => 1 } grep { /./ } _quoted_keys( AAPP::Tests::read_text($_) ) ) if /\.pm\z/; }, "$kit/lib/AAPP" );
    $self->true_or_die( keys %read > 40, 'the code is read' );
    $self->eq_or_die( join( ' ', grep { !$table{$_} && !$NO_SETTING{$_} } sort keys %read ), '', 'every key the code quotes is in the table' );
    return 1;
}

# Usage     : my @keys = _quoted_keys($text)
# Purpose   : The aapp.* keys that stand whole in quotes in code, comments left out.
# Returns   : List of keys, in lower case.
sub _quoted_keys
{
    my ($text) = @_;
    my $code = join( "\n", grep { !/^\s*#/ } split( /\n/, $text ) );
    my @keys;
    while ( $code =~ /(['"])(aapp\.[^'"\s]+)\1/g ) {
        my %one = keys_in($2);
        push @keys, map { s/\.\z//r } keys %one;
    }
    return @keys;
}

sub test_value_types
{
    my ($self) = @_;
    my %takes = (
        protectStable    => [ [qw(true false)],               [qw(yes 1 TRUE)], qr/true or false/ ],
        fixMaxFiles      => [ [qw(0 3 25)],                   [qw(-1 3.5 many)], qr/a whole number\z/ ],
        governanceTimeout => [ [qw(1 30)],                    [qw(0 ten)], qr/a whole number of at least 1\z/ ],
        integrate        => [ [qw(squash ff hook manual)],    [qw(merge Squash)], qr/one of squash, ff, hook, manual/ ],
        governance       => [ [qw(hitl strict lax autonomous)], [qw(none)], qr/one of hitl, strict, lax, autonomous/ ],
        testCommand      => [ [ 'make "all"; true # x', '' ], [ "a\nb", "a\tb" ], qr/one line of text/ ],
    );
    foreach my $key ( sort keys %takes ) {
        my ( $good, $bad, $said ) = @{ $takes{$key} };
        foreach my $value ( @{$good} ) {
            my ( $rc, $setting ) = AAPP::Settings::check( $key, $value );
            $self->eq_or_die( $rc, RETURN_OK, "$key takes '$value'" );
            $self->eq_or_die( $setting->{name}, "aapp.$key", 'and its full name comes back' );
        }
        foreach my $value ( '', @{$bad} ) {
            next if $value eq '' && $key eq 'testCommand';
            my ( $rc, $why ) = AAPP::Settings::check( $key, $value );
            $self->eq_or_die( $rc, RETURN_FAIL, "$key refuses '$value'" );
            $self->match_or_die( $why, qr/^aapp\.$key .*$said/s, 'naming the key and what it takes' );
        }
    }
    my ( $rc, $why ) = AAPP::Settings::check('integrat');
    $self->eq_or_die( "$rc $why", RETURN_FAIL . " Unknown setting 'integrat'", 'an unknown key is refused' );
    $self->eq_or_die( ( AAPP::Settings::check('AAPP.Companion.My-lib.PATH') )[1]{name}, 'aapp.companion.My-lib.path', 'case does not count, but in the name of a companion' );
    $self->true_or_die( !AAPP::Settings::find($_), "'$_' is no setting" ) foreach 'companion.path', 'integrate.x', 'aapp.', 'planState';
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
