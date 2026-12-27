package AAPP::T::Core::DocLedger;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc::Ledger ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/doc_ledger.md. Run alone: prove -l t/core/doc_ledger.t
# Literal expectations on purpose: this file pins the amendment line formats.

sub test_amendment_lines_round_trip
{
    my ($self) = @_;
    my @lines = (
        [ 'request',    '- **R73** 2026-11-01 · P-125 · `t/x.t` · why it is needed · land now — approved (user)' ],
        [ 'request',    '- **R74** 2026-11-01 · P-125 · § Shared Decisions · why — pending' ],
        [ 'decision',   '- **D4** 2026-11-01 · § Shared Decisions · R70 · the reason' ],
        [ 'deviation',  '- **DEV-2** 2026-11-16 · `lib/x.pm` · why it departs' ],
        [ 'correction', '- **C1** 2026-11-23 · P-210 · files 2 · `lib/AAPP/Paths.pm`, `t/core/paths.t` · the reason — requested' ],
    );
    foreach my $l (@lines) {
        my ( $type, $line ) = @{$l};
        no strict 'refs';
        my $parsed = &{"AAPP::Doc::Ledger::${type}_parse"}($line);
        $self->true_or_die( defined $parsed, "a $type line parses", $line );
        $self->eq_or_die( &{"AAPP::Doc::Ledger::${type}_render"}($parsed), $line, "a $type line renders back unchanged" );
    }
    $self->true_or_die( !defined AAPP::Doc::Ledger::request_parse( $lines[4][1] ), 'a correction line is no request' );
    $self->true_or_die( !defined AAPP::Doc::Ledger::correction_parse( $lines[0][1] ), 'a request line is no correction' );
    my $o = AAPP::Doc::Ledger::owner_record_parse('- R73 2026-11-02 · `lib/x.pm` · why it is needed (by P-125, landed `8e6e9dc1`)');
    $self->eq_or_die( $o ? "$o->{n}|$o->{path}|$o->{requester}|$o->{sha}" : 'none', '73|lib/x.pm|P-125|8e6e9dc1', 'an owner record line parses' );
    return 1;
}

sub test_deviation_state
{
    my ($self) = @_;
    my $force = '- **DEV-2** 2026-11-16 · `lib/x.pm` · why it departs';
    my $gone  = "$force — withdrawn: rejected by the developer";
    my $d     = AAPP::Doc::Ledger::deviation_parse($force);
    $self->eq_or_die( "$d->{why}|$d->{state}", 'why it departs|', 'a deviation with no state is in force' );
    my $w = AAPP::Doc::Ledger::deviation_parse($gone);
    $self->eq_or_die( "$w->{n}|$w->{path}|$w->{why}|$w->{state}", '2|lib/x.pm|why it departs|withdrawn: rejected by the developer', 'a withdrawn deviation keeps its why' );
    $self->eq_or_die( AAPP::Doc::Ledger::deviation_render($w), $gone, 'it renders back unchanged' );
    $self->eq_or_die( AAPP::Doc::Ledger::deviation_render( { %{$d}, state => 'withdrawn: obsolete' } ), "$force — withdrawn: obsolete", 'a state is written after its why' );
    my $plain = AAPP::Doc::Ledger::deviation_parse('- **DEV-3** 2026-11-16 · why — not a state');
    $self->eq_or_die( "$plain->{why}|$plain->{state}", 'why — not a state|', 'only withdrawn: is a state' );
    $self->eq_or_die( join( ',', map { AAPP::Doc::Ledger::deviation_number($_) // 'none' } qw(DEV-2 dev-2 Dev-12 2 R2 DEV-0 DEV-) ), '2,2,12,none,none,none,none', 'DEV-<n> in any case names a deviation' );
    return 1;
}

sub test_correction_line_round_trip
{
    my ($self) = @_;
    my $line = '- **C1** 2026-11-23 · P-210 · files 3 · `lib/AAPP/Paths.pm`, `t/core/paths.t`, `ARCHITECTURE.md` · Paths.pm owns the kit dir — requested';
    my $c    = AAPP::Doc::Ledger::correction_parse($line);
    $self->true_or_die( defined $c, 'a correction line parses', $line );
    $self->eq_or_die( join( '|', $c->{n}, $c->{date}, $c->{requester}, join( ',', @{ $c->{files} } ), $c->{reason}, $c->{state} ),
        '1|2026-11-23|P-210|lib/AAPP/Paths.pm,t/core/paths.t,ARCHITECTURE.md|Paths.pm owns the kit dir|requested', 'its fields' );
    $self->eq_or_die( AAPP::Doc::Ledger::correction_render($c), $line, 'it renders back byte-identical' );
    my $adhoc = '- **C12** 2026-11-24 · — · files 1 · `README.md` · a path — approved';
    my $a     = AAPP::Doc::Ledger::correction_parse($adhoc);
    $self->eq_or_die( "$a->{n}|$a->{requester}|" . scalar( @{ $a->{files} } ), '12|—|1', 'an ad hoc correction with one file' );
    $self->eq_or_die( AAPP::Doc::Ledger::correction_render($a), $adhoc, 'and back' );
    return 1;
}

sub test_refresh_line_round_trip
{
    my ($self) = @_;
    my @lines = (
        '- **U1** 2026-12-20 · `ARCHITECTURE.md` · § ## Modules · changed by P-9 (`8e6e9dc1`) — open',
        '- **U12** 2026-12-20 · `.agents/CODEMAP.md` · § ### 🧪 Runner (`lib/x.pm`) · removed by P-9 (`8e6e9dc1`) — refreshed',
        '- **U3** 2026-12-20 · `ARCHITECTURE.md` · § ## One · Two — Three · changed by P-10 (`8e6e9dc1`) — open',
    );
    my @want = ( '1|ARCHITECTURE.md|## Modules|changed|P-9|8e6e9dc1|open', '12|.agents/CODEMAP.md|### 🧪 Runner (`lib/x.pm`)|removed|P-9|8e6e9dc1|refreshed', '3|ARCHITECTURE.md|## One · Two — Three|changed|P-10|8e6e9dc1|open' );
    foreach my $i ( 0 .. $#lines ) {
        my $u = AAPP::Doc::Ledger::refresh_parse( $lines[$i] );
        $self->eq_or_die( $u ? join( '|', @{$u}{qw(n file heading change by commit state)} ) : 'none', $want[$i], "line $i parses" );
        $self->eq_or_die( AAPP::Doc::Ledger::refresh_render($u), $lines[$i], "line $i renders back unchanged" );
    }
    foreach my $bad ( '- **R1** 2026-12-20 · `ARCHITECTURE.md` · § ## M · changed by P-9 (`8e6e9dc1`) — open', '- **U1** 2026-12-20 · `ARCHITECTURE.md` · § ## M — open', '- **U1** 2026-12-20 · `ARCHITECTURE.md` · § ## M · changed by P-9 (`8e6e9dc1`)' ) {
        $self->true_or_die( !defined AAPP::Doc::Ledger::refresh_parse($bad), 'no refresh line', $bad );
    }
    $self->eq_or_die( join( ',', AAPP::Doc::Ledger::ledger_number( 'U4', 'U' ), AAPP::Doc::Ledger::ledger_number( '1..2', 'U' ) ), '4', 'the series is U, without ranges' );
    return 1;
}

sub test_correction_count_mismatch_fails
{
    my ($self) = @_;
    my %lines = (
        'two paths for files 3'  => '- **C1** 2026-11-23 · P-210 · files 3 · `a.pm`, `b.pm` · reason — requested',
        'four paths for files 3' => '- **C1** 2026-11-23 · P-210 · files 3 · `a.pm`, `b.pm`, `c.pm`, `d.pm` · reason — requested',
        'files 0'                => '- **C1** 2026-11-23 · P-210 · files 0 · reason — requested',
        'no files part'          => '- **C1** 2026-11-23 · P-210 · `a.pm` · reason — requested',
        'no state'               => '- **C1** 2026-11-23 · P-210 · files 1 · `a.pm` · reason',
        'no reason'              => '- **C1** 2026-11-23 · P-210 · files 1 · `a.pm` — requested',
    );
    foreach my $name ( sort keys %lines ) {
        $self->true_or_die( !defined AAPP::Doc::Ledger::correction_parse( $lines{$name} ), "$name does not parse", $lines{$name} );
    }
    return 1;
}

sub test_correction_states
{
    my ($self) = @_;
    foreach my $state ( 'requested', 'approved', 'committed', 'landed `5f3e9b1`', 'refused · not a correction', 'withdrawn · done another way' ) {
        my $line = "- **C2** 2026-11-23 · — · files 1 · `a.pm` · reason — $state";
        my $c    = AAPP::Doc::Ledger::correction_parse($line);
        $self->eq_or_die( defined $c ? $c->{state} : '<undef>', $state, "state '$state' parses" );
        $self->eq_or_die( AAPP::Doc::Ledger::correction_render($c), $line, "state '$state' renders back" );
    }
    return 1;
}

sub test_correction_backticks_in_reason
{
    my ($self) = @_;
    my $line = '- **C3** 2026-11-23 · P-210 · files 2 · `a.pm`, `b.pm` · move `kit_dir` to `Paths` — requested';
    my $c    = AAPP::Doc::Ledger::correction_parse($line);
    $self->eq_or_die( join( ',', @{ $c->{files} } ) . "|$c->{reason}", 'a.pm,b.pm|move `kit_dir` to `Paths`', 'the reason keeps its backticks, the paths stay two' );
    $self->eq_or_die( AAPP::Doc::Ledger::correction_render($c), $line, 'and renders back' );
    return 1;
}

sub test_ledger_number_forms
{
    my ($self) = @_;
    my $forms = sub {
        my ( $series, @given ) = @_;
        my $printed = '';
        my @answers;
        {
            local *STDOUT;
            local *STDERR;
            open( STDOUT, '>', \$printed ) or die "cannot catch stdout: $!\n";
            open( STDERR, '>>', \$printed ) or die "cannot catch stderr: $!\n";
            @answers = map { join( ',', AAPP::Doc::Ledger::ledger_number( $_, $series ) ) } @given;
        }
        $self->eq_or_die( $printed, '', "ledger_number prints nothing for series $series" );
        return join( ' | ', @answers );
    };
    $self->eq_or_die( $forms->( 'R', qw(73 R73 r73 73..75 R3..r5 all) ), '73 | 73 | 73 | 73,74,75 | 3,4,5 | all', 'the forms of series R' );
    $self->eq_or_die( $forms->( 'C', qw(1 C1 c1) ), '1 | 1 | 1', 'the forms of series C' );
    $self->eq_or_die( $forms->( 'R', '0', '5..3', 'x1', 'C1', 'R-1', '', ' 7' ), ' |  |  |  |  |  | ', 'anything else names no request' );
    $self->eq_or_die( $forms->( 'C', '1..2', 'all', 'R1' ), ' |  | ', 'series C takes no range, no all, no R' );
    $self->eq_or_die( $forms->( 'X', '1' ), '', 'an unknown series names nothing' );
    return 1;
}

sub test_request_line_has_no_owner_part
{
    my ($self) = @_;
    my $line = '- **R5** 2026-11-01 · P-125 · `t/x.t` · keep it · for P-111 — pending';
    my $r    = AAPP::Doc::Ledger::request_parse($line);
    $self->eq_or_die( $r->{summary}, 'keep it · for P-111', "'· for P-111' is part of the summary" );
    $self->true_or_die( !exists $r->{owner}, 'the request has no owner key' );
    $self->eq_or_die( AAPP::Doc::Ledger::request_render($r), $line, 'it renders back as read' );
    $self->eq_or_die( AAPP::Doc::Ledger::request_render( { %{$r}, summary => 'keep it', owner => 'P-111' } ), '- **R5** 2026-11-01 · P-125 · `t/x.t` · keep it — pending', 'an owner given is never written' );
    my $q = AAPP::Doc::Ledger::request_parse('- **R73** 2026-11-01 · P-125 · `t/x.t` · why it is needed · land now — approved (user)');
    $self->eq_or_die( "$q->{requester}|$q->{land_now}|$q->{summary}", 'P-125|1|why it is needed', 'a request with its requester and land now' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
