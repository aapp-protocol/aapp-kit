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
use AAPP::State ();

# Usage     : AAPP::Runner::Plan::Status->run([$id])
# Purpose   : 'aapp plan status': one plan's status, open questions and targets, with its amendments (a
#             group its requests and decisions, a plan its deviations and own requests); without an id,
#             the plans in current/ by status. Read-only.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line for an unknown plan.
sub run
{
    my ( $class, $query ) = @_;
    if ( defined $query && $query ne '' ) {
        return plan_report($query);
    }
    return lane_report();
}

# Usage     : my $rc = plan_report('P-12')
# Purpose   : The report of one plan.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub plan_report
{
    my ($query) = @_;
    my $pf = AAPP::Plan::plan_file( $query, 'plan-status' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    my $pid = AAPP::Plan::id_of($pf);
    my @out = ( "📄 Plan: $pid — " . AAPP::Plan::heading_of($pf), '   Status      : ' . AAPP::Config::plan_status_text($pf), "   Blueprint   : $pf" );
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
    AAPP::Plan::say_line(@out);
    return RETURN_OK;
}

# Usage     : my $rc = lane_report()
# Purpose   : The plans in current/ by status: in development, frozen, incubator, and those whose
#             status no registry entry names; then the active plan.
# Returns   : RETURN_OK.
sub lane_report
{
    my $plans = AAPP::State::plans_root();
    my @out   = ('📊 Plan Lane Matrix (.plans/current/)');
    if ( !defined $plans || !-d "$plans/current" ) {
        AAPP::Plan::say_line( @out, '   (no .plans/current directory found)' );
        return RETURN_OK;
    }
    my %bucket = map { $_ => [] } qw(dev frozen incubator unknown);
    foreach my $pf ( AAPP::Plan::current_files() ) {
        my $name = File::Basename::basename($pf);
        if ( $name =~ /^000-/ || AAPP::MiniPlan::is_mini($name) || $name eq 'plan-template.md' ) {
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
        push @out, '', "🎯 Active Execution Buffer: '" . AAPP::Plan::buffer_value($buf) . "'";
    }
    AAPP::Plan::say_line(@out);
    return RETURN_OK;
}

1;
