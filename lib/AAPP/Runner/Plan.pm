package AAPP::Runner::Plan;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::Runner::Group ();
use AAPP::Util   ();

# A plan target: its id (P-<n>, <n>), file name or slug, resolved by the command (AAPP::Plan::plan_file).
our $PLAN = { name => 'id', count => 'one' };

# An issue target: an issue's id without the '#', a number or a tracker's key (AAPP::State::issue_id_body).
our $ISSUE = { name => 'num', count => 'one', check => \&issue_check };

# 'plan [ <id> ]'
our %SPEC = (
    verb    => 'plan',
    targets => [ { name => 'id', count => 'optional' } ],
    texts   => 0,
);

# The words of the plan noun, in the order help shows them. They are reserved after 'aapp plan':
# a plan named like one is named by its id.
our @WORDS = qw(draft tdd freeze start freeze-start done active status queue commit rename block unblock closes
    abort restore rebase conflict-check conflict-free);

# The words that resolve by kind: a group goes to its 'group' word, a plan to its own module.
our %KIND_WORDS = ( start => 'start', 'freeze-start' => 'start', done => 'done' );

# Usage     : AAPP::Runner::Plan->run(@args)
# Purpose   : The plan noun: a first parameter that is one of its words goes to the delegate step, and
#             so does any call of more than one parameter (an unknown word is refused there); a lone
#             other parameter (or nothing) is the planning switchboard's: a plan, refused when it names
#             none in current/.
# Returns   : The word's answer; the switchboard's result.
sub run
{
    my ( $class, @args ) = @_;
    if ( @args > 1 && exists $KIND_WORDS{ $args[0] } ) {
        return kind_switch(@args);
    }
    if ( @args > 1 || ( @args && grep { $_ eq $args[0] } @WORDS ) ) {
        return AAPP::Runner::delegate( 'AAPP::Runner::Plan', 'plan word', \@WORDS, @args );
    }
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $query = $parsed->{targets}[0];
    my $pid;
    if ( defined $query ) {
        my $pf = AAPP::Plan::plan_file_quiet( $query, 'plan' );
        if ( !defined $pf ) {
            return AAPP::Runner::refusal("No plan '$query' in .plans/current/; see 'aapp help plan'");
        }
        $pid = AAPP::Plan::id_of($pf);
    }
    return switchboard($pid);
}

# Usage     : my $ok = issue_check('101')
# Purpose   : The check of an issue target: an issue's id without the '#' (AAPP::State::issue_id_body).
# Returns   : 1 or 0.
sub issue_check
{
    my ($given) = @_;
    require AAPP::State;
    return defined AAPP::State::issue_id_body($given) ? 1 : 0;
}

# Usage     : return outcome(sub { ... }, 'Nothing changed.' [, sub { \%data }])
# Purpose   : A command's answer from engine steps that print their own lines (AAPP::Util::call_with_message):
#             a result the code returns gains the caught lines as notices; a bare RETURN_OK takes the
#             first caught line as its message and the data the third argument gives; any other number
#             is a failure, its [ ERROR ] lines (else the fallback) the message, its number the rc.
# Returns   : The result.
sub outcome
{
    my ( $code, $fallback, $data ) = @_;
    my ( $answer, $why, $notes ) = AAPP::Util::call_with_message($code);
    my @notices = map { [ 'info', 'plan', $_ ] } @{ $notes // [] };
    if ( ref($answer) eq 'HASH' ) {
        unshift @{ $answer->{notices} }, @notices;
        $answer->{data} //= {};
        return $answer;
    }
    if ( defined $answer && $answer == RETURN_OK ) {
        my $first = shift(@notices);
        return { rc => RETURN_OK, message => $first ? $first->[2] : '', data => $data ? $data->() : {}, notices => \@notices };
    }
    return { rc => defined $answer ? $answer : RETURN_FAIL, message => $why ne '' ? $why : $fallback, data => {}, notices => \@notices };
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
    AAPP::State::forget($pf);
    my $plans = AAPP::State::plans_root() // '';
    my ( undef, $branch ) = -f $pf ? AAPP::State::plan_worktree($pf) : ();
    my ( undef, $sha ) = $plans ne '' ? AAPP::Git::Refs::rev( 'HEAD', { dir => $plans } ) : ();
    return {
        plan_id => AAPP::Plan::id_of($pf),
        file    => index( $pf, "$plans/" ) == 0 ? substr( $pf, length($plans) + 1 ) : $pf,
        status  => -f $pf ? AAPP::Config::plan_status_text($pf) : '',
        branch  => $branch // '',
        commit  => $sha // '',
    };
}

# Usage     : return result($message, \%data [, @notices])
# Purpose   : A plan command's result after a change: its message, its fields, its info lines.
# Returns   : The result.
sub result
{
    my ( $message, $data, @notices ) = @_;
    return { rc => RETURN_OK, message => $message, data => $data // {}, notices => [ map { [ 'info', 'plan', $_ ] } @notices ] };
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

# Usage     : my $result = switchboard([$pid])
# Purpose   : The planning switchboard: the commands that inspect, bind, plan and abandon plans; with a
#             plan, the commands for it first. Printed unless json.
# Returns   : The result: plan_id ('' without one).
sub switchboard
{
    my ($pid) = @_;
    my @lines = ( '🗺️  AAPP Planning Switchboard', '--------------------------------------------------' );
    if ( defined $pid ) {
        push @lines, "ℹ️  To inspect plan status: aapp plan status $pid", "ℹ️  To set execution buffer: aapp plan active $pid",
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
        '  aapp plan conflict-check <id> [ <id> ]...  Can these plans run at the same time? (a group id counts as its members)',
        "  aapp plan conflict-free [ <id> ]           Free to start now, against <id>, or a group's waves",
        '',
        'To abandon a plan:',
        "  aapp plan abort <id> [ reason \"<text>\" ]    Archive it to aborted/; its worktree and branch go, its issue stays",
        "  aapp plan restore <id> [ reason \"<text>\" ]  Bring it back from aborted/ as Under Review",
        '',
        'To draft or execute blueprints:',
        "  Use '/plan <idea>' or '/aapp-plan <idea>' in your AI agent chat.";
    if ( !$AAPP::Runner::global_json ) {
        AAPP::Plan::say_line(@lines);
    }
    return { rc => RETURN_OK, message => '', data => { plan_id => $pid // '' }, notices => [] };
}

1;
