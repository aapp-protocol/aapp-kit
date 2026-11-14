package AAPP::T::Verb::Help;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/help.md. Run alone: perl -Ilib t/verb/help.t
# Checks only: each reads the snapshot of A004 (t/actions/E0.pm; inventory .plans/pickup/salvage/help.md).

our %NEEDS = map { ( $_ => ['A004'] ) } qw(test_help_verb_is_short test_help_names_full test_help_verb_full test_help_flag_full
    test_help_after_verb test_help_after_verb_without_contract test_help_unknown_verb);

# Usage     : my $text = contract($self)
# Purpose   : The commit contract the help prints, without its final newlines.
# Returns   : The text.
sub contract { my ($self) = @_; return AAPP::Tests::read_text("$self->{kit}/lib/docs/verbs/commit.md") =~ s/\n+\z//r; }

# Usage     : my $r = run($self, 'help_commit')
# Purpose   : One aapp run of A004; 'all' holds stdout and stderr without their final newlines.
# Returns   : { exit, out, err, all }.
sub run
{
    my ( $self, $name ) = @_;
    my $r = $self->action('A004')->{results}{$name} // die AAPP::Tests::where() . ": A004 has no run '$name'\n";
    return { %{$r}, all => ( ( $r->{out} // '' ) . ( $r->{err} // '' ) ) =~ s/\n+\z//r };
}

sub test_help_verb_is_short
{
    my ($self) = @_;
    my @contract = split( /\n/, contract($self) );
    my $synopsis = 'aapp ' . ( $contract[0] =~ s/^# //r );
    my ( $in, @ingress );
    foreach my $line (@contract) {
        if ( $line =~ /^## / ) {
            $in = $line =~ /^## Ingress/;
            next;
        }
        push @ingress, $line if $in && $line =~ /\S/;
    }
    my $r     = run( $self, 'help_commit' );
    my @lines = split( /\n/, $r->{all} );
    my %shown = map { $_ => 1 } @lines;
    $self->eq_or_die( $r->{exit}, 0,         'exit' );
    $self->eq_or_die( $lines[0],  $synopsis, 'the synopsis' );
    $self->true_or_die( scalar(@ingress) > 0, 'the contract has Ingress lines' );
    $self->eq_or_die( join( "\n", grep { !$shown{$_} } @ingress ), '', 'Ingress lines missing' );
    $self->eq_or_die( join( "\n", grep {/^## (?:Failure modes|Tests)/} @lines ), '', 'no Failure modes or Tests' );
    return 1;
}

sub test_help_names_full
{
    my ($self) = @_;
    my @lines = split( /\n/, run( $self, 'help_commit' )->{all} );
    $self->match_or_die( $lines[-1], qr/aapp help commit full/, 'the last line' );
    return 1;
}

sub test_help_verb_full
{
    my ($self) = @_;
    my $r = run( $self, 'help_commit_full' );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->eq_or_die( $r->{all}, contract($self), 'the whole contract' );
    return 1;
}

sub test_help_flag_full
{
    my ($self) = @_;
    my $r = run( $self, 'flag_full' );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->eq_or_die( $r->{all}, contract($self), 'the whole contract' );
    return 1;
}

sub test_help_after_verb
{
    my ($self) = @_;
    my @errors;
    foreach my $verb (qw(tdd draft issue commit)) {
        my $want = run( $self, "help_$verb" )->{all};
        foreach my $flag (qw(help -h --help)) {
            my $r = run( $self, "${verb}_$flag" );
            push @errors, "$verb $flag (exit $r->{exit})" if $r->{exit} != 0 || $r->{all} ne $want;
        }
    }
    my $f = $self->action('A004')->{facts};
    $self->eq_or_die( join( ', ', @errors ), '', 'forms that differ from aapp help <verb>' );
    $self->eq_or_die( $f->{plans_after}, $f->{plans_before}, 'no new plan' );
    $self->eq_or_die( $f->{head_after},  $f->{head_before},  'no new plans commit' );
    return 1;
}

sub test_help_after_verb_without_contract
{
    my ($self) = @_;
    my $r = run( $self, 'pause_help' );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->eq_or_die( $r->{all}, run( $self, 'help_pause' )->{all}, 'the same as aapp help pause' );
    $self->true_or_die( index( $r->{all}, 'aapp pause' ) >= 0, 'it names aapp pause', $r->{all} );
    $self->true_or_die( !$self->action('A004')->{facts}{paused}, 'the repository is not paused' );
    return 1;
}

sub test_help_unknown_verb
{
    my ($self) = @_;
    my $r = run( $self, 'help_nosuch' );
    $self->eq_or_die( $r->{exit}, 1, 'exit' );
    $self->true_or_die( index( $r->{all}, 'aapp help' ) >= 0, 'it names aapp help', $r->{all} );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
