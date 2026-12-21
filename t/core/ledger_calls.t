package AAPP::T::Core::LedgerCalls;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/ledger_calls.md. Run alone: prove -l t/core/ledger_calls.t

# Ledger code: splitting a table row on '|', a table separator, a work-queue line, a queue date, a plans-
# queue line. It belongs to the ledger modules (P-166).
our @LEDGER_CODE = (
    [ qr{\bsplit\s*\(\s*/\\\|/}, 'a row split on |' ],
    [ qr/:-{3}|-{3}:/,           'a table separator' ],
    [ qr/\[[ x]\] #\S* -> /,     'a work-queue line' ],
    [ qr/\(queued /,             'a queue date' ],
    [ qr/- `\$\w+` /,            'a plans-queue line' ],
);

# Where ledger code lives: the base, the type modules, the paths.
our $HOME = qr{^lib/AAPP/(?:Ledger\.pm|Ledger/[^/]+\.pm|Paths\.pm)$};

# Lines that split on '|' but read no ledger, as written in the source.
our @NOT_LEDGER = (
    'my @fields = split( /\|/, $tuple, -1 );',               # AAPP::Config: a setting's tuple
    'my ( $agent, $vendor ) = split( /\|/, $line, 2 );',    # aapp ai credits: one credit line
);

# Today's ledger code outside the ledger modules: P-171 moves it onto them and empties this list.
our @ALLOWED = qw(
    lib/AAPP/Health.pm
    lib/AAPP/Issue.pm
    lib/AAPP/Plan.pm
    lib/AAPP/Runner/Plan/Abort.pm
    lib/AAPP/Runner/Plan/Draft.pm
    lib/AAPP/Runner/Plan/Queue.pm
    lib/AAPP/Runner/Release.pm
    lib/AAPP/State.pm
    lib/AAPP/TestRepo.pm
);

# Usage     : my %hits = ledger_code($self)
# Purpose   : The code lines (comments and @NOT_LEDGER skipped) of the kit's modules outside the ledger
#             modules that hold ledger code, by file.
# Returns   : file => [ '<file>:<line>: <what>: <text>' ].
sub ledger_code
{
    my ($self) = @_;
    my %skip = map { $_ => 1 } @NOT_LEDGER;
    my %hits;
    my @files = sort( glob("$self->{kit}/lib/AAPP/*.pm"), glob("$self->{kit}/lib/AAPP/*/*.pm"), glob("$self->{kit}/lib/AAPP/*/*/*.pm") );
    foreach my $rel ( grep { $_ !~ $HOME } map { s{^\Q$self->{kit}\E/}{}r } @files ) {
        my $n = 0;
        foreach my $line ( split( /\n/, AAPP::Tests::read_text("$self->{kit}/$rel") ) ) {
            $n++;
            my $code = $line =~ s/^\s+|\s+$//gr;
            next if $code =~ /^#/ || $skip{ $code =~ s/\s+#.*$//r };
            my ($kind) = map { $_->[1] } grep { $line =~ $_->[0] } @LEDGER_CODE;
            push @{ $hits{$rel} }, "$rel:$n: $kind: $code" if defined $kind;
        }
    }
    return %hits;
}

sub test_ledger_code_only_in_ledger_modules
{
    my ($self) = @_;
    my %hits    = ledger_code($self);
    my %allowed = map { $_ => 1 } @ALLOWED;
    my @found   = map { @{ $hits{$_} } } grep { !$allowed{$_} } sort keys %hits;
    $self->true_or_die( !@found, scalar(@found) . ' line(s) of ledger code outside the ledger modules', join( "\n", @found ) );
    return 1;
}

sub test_allow_list_names_only_callers
{
    my ($self) = @_;
    my %hits  = ledger_code($self);
    my @stale = grep { !$hits{$_} } @ALLOWED;
    $self->true_or_die( !@stale, 'allow-listed files that hold no ledger code: take them off @ALLOWED', join( "\n", @stale ) );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
