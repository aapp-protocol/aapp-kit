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

our %NEEDS = map { ( $_ => ['A004'] ) } qw(test_help_verb_is_short test_help_names_full test_help_verb_full
    test_help_unknown_verb);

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
    my $shown = flat( $r->{all} );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->eq_or_die( shown_forms( $r->{all} ), contract_forms( 'commit', $contract[0] ), 'opens with its forms' );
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
    my $shown = flat( $r->{all} );
    my ( $first, @contract ) = split( /\n/, contract($self) );
    my @headings = map { s/^## //r . ':' } grep {/^## /} @contract;
    my %line     = map { ( $_ => 1 ) } @lines;
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->eq_or_die( shown_forms( $r->{all} ), contract_forms( 'commit', $first ), 'opens with its forms' );
    $self->eq_or_die( join( "\n", grep { !$line{$_} } @headings ), '', 'headings missing' );
    $self->eq_or_die( join( "\n", grep { /\S/ && !/^## / && index( $shown, flat($_) ) < 0 } @contract ), '', 'contract lines missing' );
    $self->eq_or_die( join( "\n", grep {/`/} @lines ), '', 'no backticks' );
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
    my $first = ( split( /\n/, AAPP::Tests::read_text("$self->{kit}/lib/docs/verbs/issue.md") ) )[0];
    my $r     = $self->verb_call( 'help', 'issue' );
    my @lines = split( /\n/, $r->{out} );
    my $forms = contract_forms( 'issue', $first );
    $self->true_or_die( $forms =~ /\n/, 'issue has several forms' );
    $self->eq_or_die( shown_forms( $r->{out} ), $forms, 'opens with each form once, from column 0' );
    $self->true_or_die( index( $r->{out}, $first =~ s/^# //r ) < 0, 'the line of all forms is not printed' );
    $self->eq_or_die( join( "\n", too_wide( $width, @lines ) ), '', 'lines wider than the width' );
    $self->eq_or_die( join( "\n", grep {/`/} @lines ), '', 'no backticks' );
    return 1;
}

sub test_every_verb_fits_width
{
    my ($self) = @_;
    $self->fresh_repo('help-widths');
    my $width = AAPP::Output::out_width();
    my @wide;
    foreach my $verb ( map { $_->[0] } catalog($self) ) {
        foreach my $args ( [$verb], [ $verb, 'full' ] ) {
            my $r = $self->verb_call( 'help', @{$args} );
            $self->eq_or_die( $r->{exit}, 0, "aapp help @{$args}" );
            push @wide, map {"@{$args}: $_"} too_wide( $width, split( /\n/, $r->{out} ) );
        }
    }
    $self->eq_or_die( join( "\n", @wide ), '', 'lines wider than the width' );
    return 1;
}

sub test_catalog_wrapped
{
    my ($self) = @_;
    $self->fresh_repo('help-catalog');
    my $width = AAPP::Output::out_width();
    my $r     = $self->verb_call('help');
    $self->eq_or_die( join( "\n", too_wide( $width, split( /\n/, $r->{out} ) ) ), '', 'lines wider than the default width' );
    $self->ok_cmd( 'git', 'config', 'aapp.statusOutputWidth', 60 );
    my $narrow = $self->verb_call('help')->{out} =~ s/^Examples:.*//msr;
    $self->eq_or_die( join( "\n", too_wide( 60, split( /\n/, $narrow ) ) ), '', 'lines wider than 60' );
    my $shown = $narrow =~ s/\n {17}(?=\S)/ /gr;
    $self->eq_or_die( join( "\n", grep { index( $shown, $_ ) < 0 } map { sprintf( "\n  %-14s %s\n", @{$_} ) } catalog($self) ), '', 'each description whole, hanging at column 17' );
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

# Usage     : my @rows = catalog($self)
# Purpose   : The verbs of lib/verbs.tsv the catalog lists, in the file's order.
# Returns   : A list of [ verb, description ].
sub catalog
{
    my ($self) = @_;
    my @rows = map { [ split( /\t/, $_, -1 ) ] } grep { /\S/ && !/^#/ } split( /\n/, AAPP::Tests::read_text("$self->{kit}/lib/verbs.tsv") );
    return map { [ @{$_}[ 0, 3 ] ] } @rows;
}

# Usage     : my @wide = too_wide($width, @lines)
# Purpose   : The lines longer than the width; one long word alone on its line is allowed.
# Returns   : The lines.
sub too_wide
{
    my ( $width, @lines ) = @_;
    return grep { length($_) > $width && /\S \S/ } @lines;
}

# Usage     : my $forms = contract_forms('issue', '# issue log <sev> … | hotfix …')
# Purpose   : The forms a contract's first line holds, as help names them.
# Returns   : One form per line.
sub contract_forms
{
    my ( $verb, $first ) = @_;
    my @forms = split( / \| (?![^\[(]*[\])])/, flat( $first =~ s/^# //r ) );
    return join( "\n", map { /^\Q$verb\E(?: |$)/ ? "aapp $_" : "aapp $verb $_" } @forms );
}

# Usage     : my $forms = shown_forms($out)
# Purpose   : The forms a verb's help opens with, up to its first empty line: a form starts in column 0,
#             a line indented 4 spaces goes on with it.
# Returns   : One form per line.
sub shown_forms
{
    my ($out) = @_;
    my ($block) = split( /\n\n/, $out );
    return $block =~ s/\n {4}(?=\S)/ /gr;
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
