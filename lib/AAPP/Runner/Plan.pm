package AAPP::Runner::Plan;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_NOT_FOUND);
use AAPP::Cache  ();
use AAPP::Doc::Head ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::Runner::Group ();
use AAPP::Util   ();

# A plan target: its id (P-<n>, <n>), file name or slug, resolved by the command (AAPP::Plan::plan_file).
our $PLAN = { name => 'id', count => 'one' };

# An issue target: an issue's id without the '#', a number or a tracker's key (AAPP::IssueId::issue_id_valid).
our $ISSUE = { name => 'num', count => 'one', check => \&issue_check };

# 'plan [ <id> ]'
our %SPEC = (
    verb    => 'plan',
    targets => [ { name => 'id', count => 'optional' } ],
    texts   => 0,
);

# The words of the plan noun, in the order help shows them. They are reserved after 'aapp plan':
# a plan named like one is named by its id.
our @WORDS = qw(draft tdd freeze start freeze-start done active status list queue commit rename block unblock closes
    abort restore rebase conflict-check conflict-free);

# The words that resolve by kind: a group goes to its 'group' word, a plan to its own module.
our %KIND_WORDS = ( start => 'start', 'freeze-start' => 'start', done => 'done' );

# Usage     : AAPP::Runner::Plan->run(@args)
# Purpose   : The plan noun: a first parameter that is one of its words goes to the delegate step; any
#             other is a plan, live or archived, for the switchboard; a query naming no plan and no word
#             is refused with the words, and a plan followed by more is refused naming what was not taken.
# Returns   : The word's answer; the switchboard's result.
sub run
{
    my ( $class, @args ) = @_;
    if ( @args > 1 && exists $KIND_WORDS{ $args[0] } ) {
        return kind_switch(@args);
    }
    if ( @args && grep { $_ eq $args[0] } @WORDS ) {
        return AAPP::Runner::delegate( 'AAPP::Runner::Plan', 'plan word', \@WORDS, @args );
    }
    if ( @args > 1 ) {
        my ( $p_rc, $pf ) = AAPP::Plan::plan_file( $args[0], 'plan', 'all' );
        return refuse_query( $args[0] ) if $p_rc != RETURN_OK;
        my $pid = AAPP::Plan::id_of($pf);
        return AAPP::Runner::refusal( "'aapp plan $pid' takes nothing after the plan; '" . join( ' ', @args[ 1 .. $#args ] ) . "' is not taken. Its words come first: aapp plan status $pid" );
    }
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $query = $parsed->{targets}[0];
    my ( $pid, $live );
    if ( defined $query ) {
        my ( $p_rc, $pf ) = AAPP::Plan::plan_file( $query, 'plan', 'all' );
        return refuse_query($query) if $p_rc != RETURN_OK;
        $pid  = AAPP::Plan::id_of($pf);
        $live = ( grep { AAPP::Plan::same_file( $_, $pf ) } AAPP::Plan::current_files() ) ? 1 : 0;
    }
    return switchboard( $pid, $live );
}

# Usage     : return refuse_query('stauts')
# Purpose   : The refusal of a query that names no plan and no plan word: the words, and the one it is
#             close to.
# Returns   : The refusal.
sub refuse_query
{
    my ($query) = @_;
    my $near = near_word($query);
    return AAPP::Runner::refusal( "No plan or plan word '$query'." . ( defined $near ? " Did you mean '$near'?" : '' ) . ' Plan words: ' . join( ', ', @WORDS ) . "; see 'aapp help plan'" );
}

# Usage     : my $word = near_word('freez')
# Purpose   : The plan word a query is close to: one it begins (two letters or more), or one a single
#             letter added, dropped or changed away.
# Returns   : The word, or undef when none is close.
sub near_word
{
    my ($query) = @_;
    return if !defined $query || length($query) < 2;
    foreach my $word (@WORDS) {
        return $word if index( $word, $query ) == 0;
    }
    foreach my $word (@WORDS) {
        my ( $a, $b ) = length($query) <= length($word) ? ( $query, $word ) : ( $word, $query );
        next if length($b) - length($a) > 1;
        my $i = 0;
        $i++ while $i < length($a) && substr( $a, $i, 1 ) eq substr( $b, $i, 1 );
        my $skip = length($a) == length($b) ? 1 : 0;
        return $word if substr( $a, $i + $skip ) eq substr( $b, $i + 1 );
    }
    return;
}

# Usage     : my $ok = issue_check('101')
# Purpose   : The check of an issue target: an issue's id without the '#' (AAPP::IssueId::issue_id_valid).
# Returns   : 1 or 0.
sub issue_check
{
    my ($given) = @_;
    require AAPP::State;
    return AAPP::IssueId::issue_id_valid($given);
}

# Usage     : my $data = lifecycle_data($plan_file)
# Purpose   : The fields a lifecycle command reports of its plan after its change: id, file (under the
#             plans root), status, the plan branch ('' without a worktree), the plans commit made.
# Returns   : { plan_id, file, status, branch, commit }.
sub lifecycle_data
{
    my ($pf) = @_;
    require AAPP::Config;
    require AAPP::Git::Refs;
    require AAPP::State;
    AAPP::Cache::forget($pf);
    my $plans = AAPP::State::plans_root() // '';
    my ( undef, $branch ) = -f $pf ? AAPP::Doc::Head->plan_doc($pf)->worktree() : ();
    my ( undef, $sha ) = $plans ne '' ? AAPP::Git::Refs::rev( 'HEAD', { dir => $plans } ) : ();
    return {
        plan_id => AAPP::Plan::id_of($pf),
        file    => index( $pf, "$plans/" ) == 0 ? substr( $pf, length($plans) + 1 ) : $pf,
        status  => -f $pf ? AAPP::Config::plan_status_text($pf) : '',
        branch  => $branch // '',
        commit  => $sha // '',
    };
}

# Usage     : return result($message, \%data)
# Purpose   : A plan command's result after a change: its message and its fields.
# Returns   : The result.
sub result
{
    my ( $message, $data ) = @_;
    return { rc => RETURN_OK, message => $message, data => $data // {} };
}

# Usage     : my $answer = kind_switch('start', 'P-12', @rest)
# Purpose   : The one switch in front of 'start', 'freeze-start' and 'done': a mini plan's name is refused
#             naming the command that lands it; then the id's form (AAPP::Util::plan_number), the file in
#             current/ (for 'done' also an archived plan, its landing retried by Plan::Done; a released
#             plan is refused, naming its release), the kind
#             (the document's type), and the delegate, in process: a group's 'group' word (frozen first
#             for 'freeze-start'), else the plan word's module.
# Returns   : The delegate's answer; a refusal for a mini plan, a malformed id or an unknown plan, or the
#             resolver's message for a plan it refuses (one the reader refuses included).
sub kind_switch
{
    my ( $word, $query, @rest ) = @_;
    require AAPP::MiniPlan;
    require AAPP::State;
    require AAPP::Util;
    if ( my $mini = AAPP::MiniPlan::of_name($query) ) {
        return AAPP::Runner::refusal("$query is a mini plan; it lands with '$mini->{retry}', not 'aapp plan $word'.");
    }
    my $num = AAPP::Util::plan_number($query);
    if ( !defined $num || $query =~ m{/} ) {
        return AAPP::Runner::refusal("'$query' is no plan id (P-<n>, <n> or its file name); see 'aapp help plan'");
    }
    my ( $f_rc, $file ) = AAPP::Plan::plan_file( $query, $word );
    if ( $f_rc != RETURN_OK ) {
        if ( $word eq 'done' && $f_rc == RETURN_NOT_FOUND ) {
            my ( $d_rc, $archived ) = AAPP::Plan::plan_file( $query, $word, 'done' );
            if ( $d_rc == RETURN_OK ) {
                return AAPP::Runner::delegate( 'AAPP::Runner::Plan', 'plan word', \@WORDS, $word, $query, @rest );
            }
            return AAPP::Runner::refusal($archived) if $d_rc != RETURN_NOT_FOUND;
            my ( $r_rc, $shipped ) = AAPP::Plan::plan_file( $query, $word, 'release' );
            if ( $r_rc == RETURN_OK ) {
                my ($tag) = $shipped =~ m{/release/([^/]+)/plans/};
                return AAPP::Runner::refusal("Plan P-$num has already shipped in $tag; done has nothing left to do.");
            }
            return AAPP::Runner::refusal($shipped) if $r_rc != RETURN_NOT_FOUND;
        }
        return AAPP::Runner::refusal( $f_rc == RETURN_NOT_FOUND ? "No plan P-$num in .plans/current/." : $file );
    }
    if ( ( AAPP::Doc::Head->plan_doc($file)->type() // '' ) eq 'group' ) {
        if ( $word eq 'freeze-start' ) {
            require AAPP::Runner::Plan::Freeze;
            my $frozen = AAPP::Runner::finish( AAPP::Runner::Plan::Freeze->run($query) );
            return $frozen if $frozen != RETURN_OK;
        }
        require AAPP::Runner::Group;
        return AAPP::Runner::delegate( 'AAPP::Runner::Group', 'group word', \@AAPP::Runner::Group::WORDS, $KIND_WORDS{$word}, $query, @rest );
    }
    return AAPP::Runner::delegate( 'AAPP::Runner::Plan', 'plan word', \@WORDS, $word, $query, @rest );
}

# Usage     : if ( is_word('status') ) { ... }
# Purpose   : Tells a reserved plan word.
# Returns   : 1 or 0.
sub is_word
{
    my ($text) = @_;
    return ( defined $text && grep { $_ eq $text } @WORDS ) ? 1 : 0;
}

# Usage     : my $result = switchboard([$pid, $live])
# Purpose   : The planning switchboard: the commands that inspect, bind, plan and abandon plans; with a
#             plan, the commands for it first, as its view (an archived plan the status hint only).
# Returns   : The result: plan_id ('' without one).
sub switchboard
{
    my ( $pid, $live ) = @_;
    my @lines = ( '🗺️  AAPP Planning Switchboard', '--------------------------------------------------' );
    if ( defined $pid ) {
        push @lines, "ℹ️  To inspect plan status: aapp plan status $pid";
        push @lines, "ℹ️  To set execution buffer: aapp plan active $pid" if $live;
        push @lines, "ℹ️  To draft a blueprint: use '/plan <idea>' in chat", '';
    }
    push @lines,
        'To inspect plans:',
        '  aapp plan list                     The plans by status, queued first',
        '  aapp plan list queue               The plans queue, in the order of development',
        '  aapp plan status <plan-id>         One plan: its summary; a token lists its detail',
        '',
        'To manage the execution buffer:',
        '  aapp plan active <plan-id>         Set the active plan for guard enforcement',
        '  aapp plan active swap              Swap the active plan with the previous one',
        '  aapp plan active clear             Clear the buffer (back to auto-discovery)',
        '',
        'To plan concurrent work:',
        '  aapp plan conflict-check <id> [ <id> ]...  Can these plans run at the same time? (a group id counts as its members)',
        "  aapp plan conflict-free [ <id> ]           Free to start now, against <id>, or a group's waves",
        '',
        'To abandon a plan:',
        "  aapp plan abort <id> [ reason \"<text>\" ]    Archive it to aborted/; its worktree and branch go, its issue stays",
        "  aapp plan restore <id> [ reason \"<text>\" ]  Bring it back from aborted/ as Under Review",
        '',
        'To draft or execute blueprints:',
        "  Use '/plan <idea>' or '/aapp-plan <idea>' in your AI agent chat.";
    return { rc => RETURN_OK, message => '', data => { plan_id => $pid // '' }, view => \@lines };
}

1;
