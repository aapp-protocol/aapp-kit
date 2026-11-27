package AAPP::Runner::Plan::Status;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::MiniPlan ();
use AAPP::Plan  ();
use AAPP::Runner ();
use AAPP::State ();
use AAPP::Util  ();

# 'status [ <id> ]'
our %SPEC = (
    verb    => 'plan status',
    targets => [ { name => 'id', count => 'optional' } ],
    texts   => 0,
);

# Usage     : AAPP::Runner::Plan::Status->run([$id])
# Purpose   : 'aapp plan status': one plan's status, open questions and targets, with its amendments (a
#             group its requests and decisions, a plan its deviations and own requests); without an id,
#             the plans in current/ by status. Read-only; printed unless json.
# Returns   : The result: the lane or the plan; a refusal for an unknown plan or an unreadable header.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $query = $parsed->{targets}[0];
    my ( $r_rc, $out, $data ) = defined $query ? plan_report($query) : lane_report();
    if ( $r_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($out);
    }
    if ( !$AAPP::Runner::global_json ) {
        AAPP::Plan::say_line( @{$out} );
    }
    return { rc => RETURN_OK, message => '', data => $data, notices => [] };
}

# Usage     : my ($rc, \@lines, \%data) = plan_report('P-12')
# Purpose   : The report of one plan; a plan whose first line is not its title has an unreadable header.
# Returns   : (RETURN_OK, the lines, the plan's fields), or (RETURN_FAIL, $message).
sub plan_report
{
    my ($query) = @_;
    my ( $pf, $why ) = AAPP::Util::call_with_message( sub { return AAPP::Plan::plan_file( $query, 'status' ) } );
    if ( !defined $pf ) {
        return ( RETURN_FAIL, $why ne '' ? $why : "No plan '$query' in .plans/current/." );
    }
    my $pid   = AAPP::Plan::id_of($pf);
    my $title = AAPP::Plan::heading_of($pf);
    if ( $title eq '' ) {
        return ( RETURN_FAIL, "The header of " . File::Basename::basename($pf) . " is unreadable: its first line is not its title ('# …')." );
    }
    my $status = AAPP::Config::plan_status_text($pf);
    my @out = ( "📄 Plan: $pid — $title", "   Status      : $status", "   Blueprint   : $pf" );
    my @open = AAPP::Plan::open_questions($pf);
    if (@open) {
        push @out, '   Open Questions: (unresolved)', map {"     • $_"} @open;
    } else {
        push @out, '   Open Questions: All resolved';
    }
    push @out, '   Declared Targets:';
    my @targets = AAPP::State::plan_target_paths($pf);
    push @out, @targets ? map {"     • $_"} @targets : '     (none declared)';
    my $is_group = AAPP::State::is_group_plan($pf);
    my @r = ( $is_group || ( AAPP::State::plan_field( $pf, 'Group' ) // '' ) eq '' ) ? AAPP::State::amend_requests($pf) : ();
    my @d = $is_group ? AAPP::State::amend_decisions($pf) : ();
    my @v = AAPP::State::amend_deviations($pf);
    push @out, '   Requests:', @r ? map { '     • ' . $_->{line} =~ s/^- \*\*(R[0-9]+)\*\* /$1 /r } @r : '     (none)' if $is_group || @r;
    push @out, '   Decisions:',  map { '     • ' . $_->{line} =~ s/^- \*\*(D[0-9]+)\*\* /$1 /r } @d if @d;
    push @out, '   Deviations:', map { '     • ' . $_->{line} =~ s/^- \*\*(DEV-[0-9]+)\*\* /$1 /r } @v if @v;
    my %data = (
        plan_id        => $pid,
        title          => $title,
        status         => $status,
        file           => $pf,
        open_questions => \@open,
        targets        => \@targets,
        requests       => [ map { $_->{line} } @r ],
        decisions      => [ map { $_->{line} } @d ],
        deviations     => [ map { $_->{line} } @v ],
    );
    return ( RETURN_OK, \@out, \%data );
}

# Usage     : my ($rc, \@lines, \%data) = lane_report()
# Purpose   : The plans in current/ by status: in development, frozen, incubator, and those whose
#             status no registry entry names; then the active plan.
# Returns   : (RETURN_OK, the lines, { in_development, frozen, incubator, unrecognized, active }).
sub lane_report
{
    my $plans = AAPP::State::plans_root();
    my @out   = ('📊 Plan Lane Matrix (.plans/current/)');
    my %data  = ( in_development => [], frozen => [], incubator => [], unrecognized => [], active => '' );
    if ( !defined $plans || !-d "$plans/current" ) {
        return ( RETURN_OK, [ @out, '   (no .plans/current directory found)' ], \%data );
    }
    my %bucket = map { $_ => [] } qw(dev frozen incubator unknown);
    foreach my $pf ( AAPP::Plan::current_files() ) {
        my $name = File::Basename::basename($pf);
        if ( $name =~ /^000-/ || AAPP::MiniPlan::is_mini($name) ) {
            next;
        }
        my $entry = AAPP::Plan::id_of($pf) . " ($name)";
        my $slug  = AAPP::Config::plan_status_slug($pf) // '';
        my $key   = $slug eq 'in-development' ? 'dev' : $slug eq 'frozen' ? 'frozen' : $slug eq '' ? 'unknown' : 'incubator';
        push @{ $bucket{$key} }, $entry;
    }
    foreach my $b ( [ 'dev', '⚡ In Development' ], [ 'frozen', '🔷 Frozen Backlog' ], [ 'incubator', '🟣 Incubator     ' ] ) {
        push @out, "   $b->[1] : " . scalar( @{ $bucket{ $b->[0] } } ), map {"      • $_"} @{ $bucket{ $b->[0] } };
    }
    if ( @{ $bucket{unknown} } ) {
        push @out, '   ❓ Unrecognized   : ' . scalar( @{ $bucket{unknown} } ), map( {"      • $_"} @{ $bucket{unknown} } ),
            '      ↳ Status matches no registry entry. Fix the Status line, or declare it',
            "        via 'git config aapp.planState.<slug>'.";
    }
    my $buf = AAPP::State::active_buffer_file();
    if ( defined $buf && -f $buf ) {
        $data{active} = AAPP::Plan::buffer_value($buf);
        push @out, '', "🎯 Active Execution Buffer: '$data{active}'";
    }
    @data{qw(in_development frozen incubator unrecognized)} = @bucket{qw(dev frozen incubator unknown)};
    return ( RETURN_OK, \@out, \%data );
}

1;
