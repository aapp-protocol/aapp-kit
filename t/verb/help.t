package AAPP::T::Verb::Help;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::JSON          ();
use AAPP::Output        ();
use AAPP::Runner::Help  ();
use AAPP::Tests         ();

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
    my $shown = flat( join( ' ', @lines[ 1 .. $#lines ] ) );
    $self->eq_or_die( $r->{exit}, 0,         'exit' );
    $self->eq_or_die( $lines[0],  $synopsis, 'the synopsis' );
    $self->true_or_die( scalar(@ingress) > 0, 'the contract has Ingress lines' );
    $self->eq_or_die( join( "\n", grep { index( $shown, flat($_) ) < 0 } @ingress ), '', 'Ingress lines missing' );
    $self->eq_or_die( join( "\n", grep {/^(?:Failure modes|Tests):$/} @lines ), '', 'no Failure modes or Tests' );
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
    my $r     = run( $self, 'help_commit_full' );
    my @lines = split( /\n/, $r->{all} );
    my $shown = flat( join( ' ', @lines[ 1 .. $#lines ] ) );
    my ( $first, @contract ) = split( /\n/, contract($self) );
    my @headings = map { s/^## //r . ':' } grep {/^## /} @contract;
    my %line     = map { ( $_ => 1 ) } @lines;
    $self->eq_or_die( $r->{exit}, 0,                                'exit' );
    $self->eq_or_die( $lines[0],  'aapp ' . ( $first =~ s/^# //r ), 'the synopsis' );
    $self->eq_or_die( join( "\n", grep { !$line{$_} } @headings ), '', 'headings missing' );
    $self->eq_or_die( join( "\n", grep { /\S/ && !/^## / && index( $shown, flat($_) ) < 0 } @contract ), '', 'contract lines missing' );
    $self->eq_or_die( join( "\n", grep {/`/} @lines ), '', 'no backticks' );
    return 1;
}

sub test_help_flag_full
{
    my ($self) = @_;
    my $r = run( $self, 'flag_full' );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->eq_or_die( $r->{all}, run( $self, 'help_commit_full' )->{all}, 'the same as aapp help commit full' );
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
    $self->match_or_die( $r->{err}, qr/Unknown command 'nosuch'; see 'aapp help'\n?\z/, 'refused by the catalog check' );
    return 1;
}

sub test_catalog_starts_with_legend
{
    my ($self) = @_;
    $self->fresh_repo('help-legend');
    my @sheet  = split( /\n/, AAPP::Tests::read_text("$self->{kit}/CHEATSHEET.md") );
    my $r      = $self->verb_call('help');
    my @blocks = split( /\n\n/, $r->{out} );
    $self->true_or_die( ( grep { $_ eq $AAPP::Runner::Help::LEGEND } @sheet ) == 1, 'CHEATSHEET.md carries the legend line' );
    $self->eq_or_die( flat( $blocks[1] // '' ), flat( AAPP::Runner::Help::plain($AAPP::Runner::Help::LEGEND) ), 'the legend after the usage line' );
    $self->true_or_die( index( $r->{out}, 'Daily Working Loop (Core):' ) > index( $r->{out}, 'Reading a form:' ), 'above the verbs' );
    return 1;
}

sub test_verb_text_wrapped_one_form_per_line
{
    my ($self) = @_;
    $self->fresh_repo('help-wrapped');
    my $width = AAPP::Output::out_width();
    my $first = ( split( /\n/, AAPP::Tests::read_text("$self->{kit}/lib/docs/verbs/issue.md") ) )[0] =~ s/^# //r;
    my $r     = $self->verb_call( 'help', 'issue' );
    my ( $synopsis, @lines ) = split( /\n/, $r->{out} );
    my %line  = map { ( $_ => 1 ) } @lines;
    my @forms = map { s/^\s+|\s+$//gr } split( / \| (?![^\[(]*[\])])/, $first );
    $self->eq_or_die( $synopsis, "aapp $first", 'the synopsis whole' );
    $self->true_or_die( @forms > 1, 'issue has several forms' );
    $self->eq_or_die( join( "\n", grep { !$line{ '  aapp ' . ( /^issue / ? $_ : "issue $_" ) } } @forms ), '', 'forms not on a line of their own' );
    my @text = grep { !/^  aapp issue / } @lines;
    $self->eq_or_die( join( "\n", grep { length($_) > $width && /\S \S/ } @text ), '', 'text lines wider than the width' );
    $self->eq_or_die( join( "\n", grep {/`/} @lines ), '', 'no backticks' );
    return 1;
}

sub test_help_json_document
{
    my ($self) = @_;
    $self->fresh_repo('help-json');
    my @contract = split( /\n/, AAPP::Tests::read_text("$self->{kit}/lib/docs/verbs/commit.md") );
    my ( $in, @ingress );
    foreach my $line (@contract) {
        if ( $line =~ /^## / ) {
            $in = $line =~ /^## Ingress/;
            next;
        }
        push @ingress, $line =~ s/`|\*\*//gr if $in;
    }
    pop(@ingress) while @ingress && $ingress[-1] !~ /\S/;
    my $r = $self->verb_call( 'help', 'commit', 'json' );
    my ( undef, $doc ) = AAPP::JSON::decode( $r->{out} );
    $doc = {} if ref($doc) ne 'HASH';
    $self->eq_or_die( $doc->{command} // '', 'help', 'one document', $r->{out} );
    $self->eq_or_die( $doc->{verb} // '', 'commit', 'the verb' );
    $self->eq_or_die( join( "\n", @{ $doc->{forms} // [] } ), join( "\n", map { "aapp $_" } split( / \| (?=commit )/, $contract[0] =~ s/^# //r =~ s/`//gr ) ), 'its forms' );
    $self->eq_or_die( $doc->{text} // '', join( "\n", @ingress ), 'the text unwrapped' );
    return 1;
}

# Usage     : my $text = flat($text)
# Purpose   : A text as help shows it, compared without its wrapping: backticks and bold marks dropped,
#             spaces squeezed.
# Returns   : The text.
sub flat
{
    my ($text) = @_;
    $text =~ s/`|\*\*//g;
    $text =~ s/\s+/ /g;
    return $text =~ s/^ | $//gr;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
