package AAPP::Runner::Plan;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::Runner::Group ();

# The words of the plan noun, in the order help shows them. They are reserved after 'aapp plan':
# a plan named like one is named by its id.
our @WORDS = qw(draft tdd freeze start freeze-start done active status queue commit rename block unblock closes
    abort restore rebase conflict-check conflict-free);

# The words that resolve by kind: a group goes to its 'group' word, a plan to its own module.
our %KIND_WORDS = ( start => 'start', 'freeze-start' => 'start', done => 'done' );

# Usage     : AAPP::Runner::Plan->run(@args)
# Purpose   : The plan noun: a first parameter that is one of its words goes to the delegate step, and
#             so does any call of more than one parameter (an unknown word is refused there); a lone
#             other parameter (or nothing) is the planning switchboard's query.
# Returns   : The word's answer; RETURN_OK for the switchboard.
sub run
{
    my ( $class, @args ) = @_;
    if ( @args > 1 && exists $KIND_WORDS{ $args[0] } ) {
        return kind_switch(@args);
    }
    if ( @args > 1 || ( @args && grep { $_ eq $args[0] } @WORDS ) ) {
        return AAPP::Runner::delegate( 'AAPP::Runner::Plan', 'plan word', \@WORDS, @args );
    }
    return switchboard( $args[0] );
}

# Usage     : my $answer = kind_switch('start', 'P-12', @rest)
# Purpose   : The one switch in front of 'start', 'freeze-start' and 'done': a mini plan's name is refused
#             naming the command that lands it; then the id's form (AAPP::Util::plan_number), the file in
#             current/ (for 'done' also an archived plan, its landing retried by Plan::Done), the kind
#             (AAPP::State::plan_kind), and the delegate, in process: a group's 'group' word (frozen first
#             for 'freeze-start'), else the plan word's module.
# Returns   : The delegate's answer; a refusal for a mini plan, a malformed id or an unknown plan.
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
    my $file = AAPP::Plan::plan_file_quiet( $query, $word );
    if ( !defined $file ) {
        if ( $word eq 'done' && defined AAPP::Plan::plan_file_quiet( $query, $word, 'done' ) ) {
            return AAPP::Runner::delegate( 'AAPP::Runner::Plan', 'plan word', \@WORDS, $word, $query, @rest );
        }
        return AAPP::Runner::refusal("No plan P-$num in .plans/current/.");
    }
    my $kind = AAPP::State::plan_kind($file);
    if ( $kind eq 'group' ) {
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

# Usage     : switchboard($query)
# Purpose   : The planning switchboard: the commands that inspect, bind, plan and abandon plans; with a
#             query, the commands for that plan first.
# Returns   : RETURN_OK.
sub switchboard
{
    my ($query) = @_;
    my @lines = ( '🗺️  AAPP Planning Switchboard', '--------------------------------------------------' );
    if ( defined $query && $query ne '' ) {
        push @lines, "ℹ️  To inspect plan status: aapp plan status $query", "ℹ️  To set execution buffer: aapp plan active $query",
            "ℹ️  To draft a blueprint: use '/plan <idea>' in chat", '';
    }
    push @lines,
        'To inspect plans:',
        '  aapp status plans                  The plan board',
        '  aapp plan status <plan-id>         Inspect a plan: status, open questions, targets',
        '',
        'To manage the execution buffer:',
        '  aapp plan active <plan-id>         Set the active plan for guard enforcement',
        '  aapp plan active swap              Swap the active plan with the previous one',
        '  aapp plan active clear             Clear the buffer (back to auto-discovery)',
        '',
        'To plan concurrent work:',
        '  aapp plan conflict-check <id> <id>…    Can these plans run at the same time?',
        "  aapp plan conflict-free [<id>|<group>] Free to start now, against <id>, or a group's waves",
        '',
        'To abandon a plan:',
        "  aapp plan abort <id> [reason \"<text>\"]  Archive it to aborted/; its worktree and branch go, its issue stays",
        "  aapp plan restore <id> [reason \"<text>\"] Bring it back from aborted/ as Under Review",
        '',
        'To draft or execute blueprints:',
        "  Use '/plan <idea>' or '/aapp-plan <idea>' in your AI agent chat.";
    AAPP::Plan::say_line(@lines);
    return RETURN_OK;
}

1;
