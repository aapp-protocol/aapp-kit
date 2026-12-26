package AAPP::Runner::Plan::List;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Basename ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK);
use AAPP::Doc::Head ();
use AAPP::JSON ();
use AAPP::Ledger::PlanQueue ();
use AAPP::MiniPlan ();
use AAPP::Paths ();
use AAPP::Plan  ();
use AAPP::Runner ();
use AAPP::State ();
use AAPP::Text  ();
use AAPP::Util  ();

# 'list [ queue ]'
our %SPEC = (
    verb    => 'plan list',
    targets => [],
    tokens  => ['queue'],
    texts   => 0,
);

# Usage     : AAPP::Runner::Plan::List->run([queue])
# Purpose   : 'aapp plan list': the plans in current/ in lanes taken from the status registry, in rank
#             order, each lane's queued plans first in queue order; 'queue' lists the plans queue alone,
#             by level, in the order of development. Read-only; printed unless json.
# Returns   : The result: the lanes, or the queue's levels.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $out, $data ) = $parsed->{tokens}{queue} ? queue_report() : lane_report();
    return { rc => RETURN_OK, message => '', data => $data, view => $out };
}

# Usage     : my (\@lines, \%data) = lane_report()
# Purpose   : The plans in current/ (registers and mini plans left out) in one lane per registry heading,
#             in rank order, then Unrecognized when a Status names no entry; inside a lane the queued
#             plans first, by level and queue order, then the rest in id order; then the active plan.
# Returns   : (the lines, { lanes, unrecognized, active }).
sub lane_report
{
    my %queued = queue_index();
    my %plans_of;
    my @unknown;
    foreach my $pf ( AAPP::Plan::current_files() ) {
        next if AAPP::MiniPlan::is_mini( File::Basename::basename($pf) );
        my $plan = plan_entry( $pf, \%queued );
        if ( defined $plan->{status} ) {
            push @{ $plans_of{ $plan->{status} } }, $plan;
        } else {
            push @unknown, $plan;
        }
    }
    my $order = sub {
        my @sorted = sort { ( $queued{ $a->{id} }{rank} // 1e9 ) <=> ( $queued{ $b->{id} }{rank} // 1e9 ) } @_;
        return @sorted;
    };
    my @out = ('📊 Plans (.plans/current/)');
    my @lanes;
    foreach my $heading ( AAPP::Config::plan_state_sections() ) {
        my @slugs = AAPP::Config::plan_state_slugs($heading);
        my @plans = $order->( map { @{ $plans_of{$_} // [] } } @slugs );
        push @out, '', "$heading : " . scalar(@plans), map { plan_line( $_, @slugs > 1 ) } @plans;
        my %lane;
        AAPP::JSON::set_key( \%lane, heading  => AAPP::Text::strip_leading_emoji($heading) );
        AAPP::JSON::set_key( \%lane, statuses => \@slugs );
        AAPP::JSON::set_key( \%lane, plans    => [ map { plan_json($_) } @plans ] );
        push @lanes, \%lane;
    }
    if (@unknown) {
        push @out, '', '❓ Unrecognized : ' . scalar(@unknown), map( { plan_line( $_, 1 ) } @unknown ),
            '      ↳ Status matches no registry entry. Fix the Status line, or declare it',
            "        via 'git config aapp.planState.<slug>'.";
    }
    my %data;
    AAPP::JSON::set_key( \%data, lanes        => \@lanes );
    AAPP::JSON::set_key( \%data, unrecognized => [ map { plan_json($_) } @unknown ] );
    AAPP::JSON::set_key( \%data, active       => active_plan() );
    push @out, '', "🎯 Active Execution Buffer: '$data{active}'" if $data{active} ne '';
    return ( \@out, \%data );
}

# Usage     : my (\@lines, \%data) = queue_report()
# Purpose   : The plans queue by level (Top, Normal, Low), each level's lines in their queue order, with
#             each plan's title, status and queued date; an empty level is '(none)'.
# Returns   : (the lines, { levels }).
sub queue_report
{
    my @entries = AAPP::Plan::queue_entries();
    my @out     = ('🗺️ Plans queue');
    my @levels;
    foreach my $level (@AAPP::Ledger::PlanQueue::LEVELS) {
        my @in = grep { $_->{level} eq $level } @entries;
        push @out, $AAPP::Ledger::PlanQueue::HEADING{$level};
        my @plans;
        foreach my $e (@in) {
            my ( $rc, $pf ) = AAPP::Plan::plan_file( $e->{id}, 'list' );
            my $slug = $rc == RETURN_OK ? AAPP::Doc::Head->plan_doc($pf)->status_slug() : undef;
            my $text = $rc == RETURN_OK ? AAPP::Config::plan_status_text($pf) : '';
            push @out, "   • $e->{id} $e->{title}" . ( $text ne '' ? "   $text" : '' ) . ( $e->{date} ne '' ? "   queued $e->{date}" : '' );
            my %p;
            AAPP::JSON::set_key( \%p, id           => $e->{id} );
            AAPP::JSON::set_key( \%p, title        => $e->{title} );
            AAPP::JSON::set_key( \%p, file         => $rc == RETURN_OK ? repo_rel($pf) : undef );
            AAPP::JSON::set_key( \%p, status       => $slug );
            AAPP::JSON::set_key( \%p, status_label => defined $slug ? AAPP::Config::plan_state_field( $slug, 'name' ) : undef );
            AAPP::JSON::set_key( \%p, queued       => $e->{date} ne '' ? $e->{date} : undef );
            push @plans, \%p;
        }
        push @out, '   (none)' if !@in;
        my %l;
        AAPP::JSON::set_key( \%l, level => $level );
        AAPP::JSON::set_key( \%l, plans => \@plans );
        push @levels, \%l;
    }
    my %data;
    AAPP::JSON::set_key( \%data, levels => \@levels );
    return ( \@out, \%data );
}

# Usage     : my %queued = queue_index()
# Purpose   : Each queued plan's place: its rank in the queue's board order, its level and date.
# Returns   : Hash of id => { rank, level, date }.
sub queue_index
{
    my $rank = 0;
    return map { ( $_->{id} => { rank => $rank++, level => $_->{level}, date => $_->{date} } ) } AAPP::Plan::queue_entries();
}

# Usage     : my $plan = plan_entry($plan_file, \%queued)
# Purpose   : What a lane shows of a plan: id, file, status (slug and text), queue place, worktree, the
#             issues it is blocked on, and from its header its type, group and branches.
# Returns   : Hash ref { id, name, file, status, text, queue, worktree, blocked_on, type, group, branch,
#             base_branch, landing_branch }.
sub plan_entry
{
    my ( $pf, $queued ) = @_;
    my $doc  = AAPP::Doc::Head->plan_doc($pf);
    my $id   = $doc->plan_id() // AAPP::Plan::id_of($pf);
    my ( $wt, $wt_branch ) = $doc->worktree();
    my ($blocked) = AAPP::Doc::Head::blocked_on_parse( $doc->header('Blocked On') // '' );
    my %entry = (
        id         => $id,
        name       => File::Basename::basename($pf),
        file       => repo_rel($pf),
        status     => $doc->status_slug(),
        text       => AAPP::Config::plan_status_text($pf),
        queue      => $queued->{$id},
        worktree   => $wt,
        blocked_on => $blocked,
    );
    return { %entry, branches( $doc, $wt_branch ) };
}

# Usage     : my %fields = branches($doc, $worktree_branch)
# Purpose   : A plan's type, group and branches, read from its header: its own branch (the worktree's, a
#             group plan's Feature Branch), the branch it was cut from (Base), and where it lands (a
#             member: its group's landing branch; any other plan: its Base branch).
# Returns   : ( type, group, branch, base_branch, landing_branch ); undef for what the header lacks.
sub branches
{
    my ( $doc, $wt_branch ) = @_;
    my $type  = $doc->type() // 'plan';
    my $gid   = $doc->header('Group') // '';
    my $base  = $doc->base_branch();
    my %f     = ( type => $type, group => undef, branch => $wt_branch, base_branch => $base, landing_branch => $base );
    if ( $type eq 'group' ) {
        my $fb = $doc->header('Feature Branch') // '';
        $f{branch} = $fb ne '' && $fb ne 'none' ? $fb : undef;
    } elsif ( $type eq 'plan' && $gid =~ /^P-[0-9]+\z/ ) {
        require AAPP::Amend;
        my $gf = AAPP::Amend::ledger_file($doc);
        @f{qw(type group)} = ( 'member', $gid );
        $f{landing_branch} = defined $gf ? AAPP::Doc::Head->plan_doc($gf)->landing_branch() : undef;
    }
    return %f;
}

# Usage     : my $line = plan_line($plan, $with_status)
# Purpose   : A plan's line in its lane: id and file; its status when the lane holds several; its queue
#             level and date; its worktree; the issues it is blocked on.
# Returns   : The line.
sub plan_line
{
    my ( $p, $with_status ) = @_;
    my $line = "   • $p->{id} ($p->{name})";
    $line .= "  $p->{text}" if $with_status && $p->{text} ne '';
    my @notes;
    push @notes, ucfirst( $p->{queue}{level} ) . ( $p->{queue}{date} ne '' ? ", queued $p->{queue}{date}" : '' ) if defined $p->{queue};
    push @notes, 'blocked on ' . join( ', ', @{ $p->{blocked_on} } ) if @{ $p->{blocked_on} };
    $line .= ' — ' . join( '; ', @notes ) if @notes;
    $line .= " → $p->{worktree}" if defined $p->{worktree};
    return $line;
}

# Usage     : my $obj = plan_json($plan)
# Purpose   : A lane's plan as json: id, file, status, status_label, queue, blocked_on, worktree (undef
#             without one), type, group, branch, base_branch, landing_branch.
# Returns   : Hash ref, keys in order.
sub plan_json
{
    my ($p) = @_;
    my %o;
    AAPP::JSON::set_key( \%o, id           => $p->{id} );
    AAPP::JSON::set_key( \%o, file         => $p->{file} );
    AAPP::JSON::set_key( \%o, status       => $p->{status} );
    AAPP::JSON::set_key( \%o, status_label => defined $p->{status} ? AAPP::Config::plan_state_field( $p->{status}, 'name' ) : AAPP::Text::strip_leading_emoji( $p->{text} ) );
    my $q;
    if ( defined $p->{queue} ) {
        $q = {};
        AAPP::JSON::set_key( $q, level  => $p->{queue}{level} );
        AAPP::JSON::set_key( $q, queued => $p->{queue}{date} ne '' ? $p->{queue}{date} : undef );
    }
    AAPP::JSON::set_key( \%o, queue      => $q );
    AAPP::JSON::set_key( \%o, blocked_on => $p->{blocked_on} );
    AAPP::JSON::set_key( \%o, worktree   => $p->{worktree} );
    AAPP::JSON::set_key( \%o, $_ => $p->{$_} ) for qw(type group branch base_branch landing_branch);
    return \%o;
}

# Usage     : my $rel = repo_rel($path)
# Purpose   : A plan file's path relative to the primary checkout, its links resolved (a plan worktree's
#             .plans links the checkout's), as json gives paths.
# Returns   : The relative path; the path as given without a checkout.
sub repo_rel
{
    my ($path) = @_;
    my $root = AAPP::Paths::resolve()->{primary_root};
    return defined $root ? AAPP::Paths::rel_path( $root, Cwd::abs_path($path) // $path ) : $path;
}

# Usage     : my $value = active_plan()
# Purpose   : The active execution buffer's value.
# Returns   : The value; '' when the buffer is empty or missing.
sub active_plan
{
    my $buf = AAPP::State::active_buffer_file();
    return defined $buf && -f $buf ? AAPP::Plan::buffer_value($buf) // '' : '';
}

1;
