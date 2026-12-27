package AAPP::T::Verb::Plan::ConflictFree;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::JSON  ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/conflict-free.t
# Checks only: each reads the snapshot of A042 (t/actions/E1.pm; inventory .plans/pickup/salvage/conflict.md).

our %NEEDS = map { ( $_ => ['A042'] ) } qw(test_conflict_free_against_active_in_flight_plans test_conflict_free_with_reference_plan
    test_conflict_free_group_orders_members_in_waves test_group_waves_respect_in_flight_plans test_group_waves_filters_done_and_inflight_members
    test_conflict_subcommands_json_token_output test_conflict_free_blocked_plans);

# Usage     : my $r = call($self, 'waves')
# Purpose   : One named call of A042; 'all' holds stdout and stderr.
# Returns   : { exit, out, err, all }.
sub call
{
    my ( $self, $name ) = @_;
    my $r = $self->action('A042')->{results}{$name} // die AAPP::Tests::where() . ": A042 has no call '$name'\n";
    return { %{$r}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

# Usage     : my $id = id($self, 'a')
# Purpose   : A042's plan by its letter.
# Returns   : The Plan ID.
sub id { my ( $self, $key ) = @_; return $self->action('A042')->{facts}{id}{$key}; }

# Usage     : my $yes = has($text, $part)
# Purpose   : Whether the text holds the part literally.
# Returns   : 1 or ''.
sub has { my ( $text, $part ) = @_; return index( $text // '', $part ) >= 0 ? 1 : ''; }

# Usage     : my $text = section($out, qr/Conflict-Free/, qr/Conflicting/)
# Purpose   : The lines after the first line matching $from, up to the next matching $to.
# Returns   : The lines, joined.
sub section
{
    my ( $out, $from, $to ) = @_;
    my ( $in, @lines ) = (0);
    foreach my $line ( split( /\n/, $out ) ) {
        if ( $line =~ $from ) { $in = 1; next; }
        $in = 0 if defined $to && $line =~ $to;
        push @lines, $line if $in;
    }
    return join( "\n", @lines );
}

# Usage     : my $line = wave($out, 1)
# Purpose   : The output's 'Wave <n>' line.
# Returns   : The line, or ''.
sub wave { my ( $out, $n ) = @_; return ( grep {/^\s*Wave $n\b/} split( /\n/, $out ) )[0] // ''; }

# Usage     : my $yes = line_with($out, @parts)
# Purpose   : Whether one line of the output holds every part.
# Returns   : 1 or ''.
sub line_with
{
    my ( $out, @parts ) = @_;
    foreach my $line ( split( /\n/, $out ) ) {
        return 1 if !grep { !has( $line, $_ ) } @parts;
    }
    return '';
}

sub test_conflict_free_against_active_in_flight_plans
{
    my ($self) = @_;
    my $r = call( $self, 'in_flight' );
    my ( $pa, $pb, $pc ) = map { id( $self, $_ ) } qw(a b c);
    my $free = section( $r->{all}, qr/Conflict-Free/, qr/Conflicting/ );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->true_or_die( has( $free, $pb ), 'the disjoint plan free', $r->{all} );
    $self->true_or_die( !has( $free, "$pc:" ), 'the colliding plan not free' );
    $self->true_or_die( line_with( section( $r->{all}, qr/Conflicting/ ), $pc, 'src/cf-a.sh', $pa ), 'it names the file and the plan in flight' );
    return 1;
}

sub test_conflict_free_with_reference_plan
{
    my ($self) = @_;
    my $r = call( $self, 'reference' );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->true_or_die( has( section( $r->{all}, qr/Compatible/, qr/Incompatible/ ), id( $self, 'b' ) ), 'compatible', $r->{all} );
    $self->true_or_die( line_with( section( $r->{all}, qr/Incompatible/ ), id( $self, 'c' ), 'src/cf-a.sh' ), 'incompatible, naming the file' );
    return 1;
}

sub test_conflict_free_group_orders_members_in_waves
{
    my ($self) = @_;
    my $r = call( $self, 'waves' );
    my ( $x, $y, $z ) = map { id( $self, $_ ) } qw(x y z);
    my ( $w1, $w2 ) = ( wave( $r->{all}, 1 ), wave( $r->{all}, 2 ) );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->true_or_die( has( $w1, $x ) && has( $w1, $z ) && !has( $w1, $y ), 'wave 1', $r->{all} );
    $self->true_or_die( has( $w2, $y ), 'wave 2' );
    $self->true_or_die( line_with( $r->{all}, $y, 'src/cf-x.sh', $x ), 'the held-back member names the file and member' );
    return 1;
}

sub test_group_waves_respect_in_flight_plans
{
    my ($self) = @_;
    my $r = call( $self, 'waves_in_flight' );
    my ( $z, $o ) = map { id( $self, $_ ) } qw(z o);
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->true_or_die( !has( wave( $r->{all}, 1 ), $z ) && has( wave( $r->{all}, 2 ), $z ), 'wave 2 for the member colliding with the plan in flight', $r->{all} );
    $self->true_or_die( line_with( $r->{all}, $z, 'src/cf-z.sh', $o ), 'naming the file and the plan' );
    return 1;
}

sub test_group_waves_filters_done_and_inflight_members
{
    my ($self) = @_;
    my $r = call( $self, 'waves_filtered' );
    my ( $p, $q, $rr, $s ) = map { id( $self, $_ ) } qw(p q r s);
    my $waves = join( "\n", map { s/  \(.*//r } grep {/^\s*Wave /} split( /\n/, $r->{all} ) );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->true_or_die( !has( $waves, $p ) && !has( $waves, $q ), 'archived and in-flight members in no wave', $r->{all} );
    $self->true_or_die( has( wave( $r->{all}, 1 ), $s ) && !has( wave( $r->{all}, 1 ), $rr ) && has( wave( $r->{all}, 2 ), $rr ), 'the waves' );
    $self->true_or_die( line_with( $r->{all}, $rr, $q ), 'the held-back member names the member in flight' );
    return 1;
}

sub test_conflict_subcommands_json_token_output
{
    my ($self) = @_;
    my %want = ( json_disjoint => 0, json_overlap => 1, json_group => 0, json_free => 0 );
    my %doc;
    foreach my $name ( sort keys %want ) {
        my $r = call( $self, $name );
        $self->eq_or_die( $r->{exit}, $want{$name}, "$name: exit" );
        my ( $rc, $doc, $why ) = AAPP::JSON::decode( $r->{out} );
        $self->true_or_die( ref($doc) eq 'HASH', "$name: valid JSON", $why // $r->{out} );
        $doc{$name} = $r->{out};
    }
    $self->true_or_die( $doc{json_disjoint} =~ /"clean": true/,  'clean' );
    $self->true_or_die( $doc{json_overlap} =~ /"clean": false/ && has( $doc{json_overlap}, '"target": "src/cf-a.sh"' ), 'the collision' );
    $self->true_or_die( has( $doc{json_group}, '"waves"' ) && has( $doc{json_group}, '"group": "' . id( $self, 'g2' ) . '"' ), 'the waves' );
    $self->true_or_die( has( $doc{json_free}, '"conflict_free"' ), 'the conflict-free list' );
    return 1;
}

sub test_conflict_free_blocked_plans
{
    my ($self) = @_;
    my $r = call( $self, 'blocked' );
    my ( $pa, $pb, $pc ) = map { id( $self, $_ ) } qw(a b c);
    my $free = section( $r->{all}, qr/Conflict-Free/, qr/Conflicting/ );
    $self->eq_or_die( $r->{exit}, 0, 'exit' );
    $self->true_or_die( has( $free, "$pb (blocked)" ), 'pre-start blocked plan stays candidate marked (blocked)', $r->{all} );
    $self->true_or_die( line_with( section( $r->{all}, qr/Conflicting/ ), $pc, 'src/cf-a.sh', $pa ), 'halted (was ⚡) plan blocks overlapping candidate' );
    return 1;
}

sub test_conflict_free_counts_implemented_plans
{
    my ($self) = @_;
    $self->fresh_repo('conflict-free-implemented');
    my $held = AAPP::T::Actions::E0::draft( $self, 'held' );
    AAPP::T::Actions::E0::prep( $self, $held, 'h.py' );
    AAPP::T::Actions::E0::verb_ok( $self, 'freeze-start', $held );
    AAPP::Tests::plan_set( AAPP::T::Actions::E0::plan_file($held), Status => '🏁 Implemented' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "$held implemented" );
    my $wait = AAPP::T::Actions::E0::draft( $self, 'waiting' );
    AAPP::T::Actions::E0::prep( $self, $wait, 'h.py' );
    my $r   = $self->verb_call( 'plan', 'conflict-free' );
    my $all = AAPP::Tests::output_text($r);
    $self->true_or_die( line_with( section( $all, qr/Conflicting/ ), $wait, 'src/h.py', $held ), 'a plan sharing a file with an implemented plan is conflicting', $all );
    $self->true_or_die( !has( section( $all, qr/Conflict-Free/, qr/Conflicting/ ), $held ), 'the implemented plan is in flight, no candidate', $all );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
