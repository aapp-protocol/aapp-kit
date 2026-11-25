package AAPP::Runner::Plan;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Plan   ();
use AAPP::Runner ();

# The words of the plan noun, in the order help shows them. They are reserved after 'aapp plan':
# a plan named like one is named by its id.
our @WORDS = qw(draft tdd freeze start freeze-start done active status queue commit rename block unblock closes
    join leave abort restore rebase conflict-check conflict-free);

# The top-level short forms of plan words: 'aapp <short> ...' runs 'aapp plan <word> ...'.
our %SHORT_FORMS = (
    'draft'        => 'draft',
    'tdd'          => 'tdd',
    'freeze'       => 'freeze',
    'start'        => 'start',
    'freeze-start' => 'freeze-start',
    'done'         => 'done',
    'active'       => 'active',
    'plan-status'  => 'status',
);

# Usage     : AAPP::Runner::Plan->run(@args)
# Purpose   : The plan noun: a first parameter that is one of its words goes to the delegate step, and
#             so does any call of more than one parameter (an unknown word is refused there); a lone
#             other parameter (or nothing) is the planning switchboard's query.
# Returns   : The word's answer; RETURN_OK for the switchboard.
sub run
{
    my ( $class, @args ) = @_;
    if ( @args > 1 || ( @args && grep { $_ eq $args[0] } @WORDS ) ) {
        return AAPP::Runner::delegate( 'AAPP::Runner::Plan', 'plan word', \@WORDS, @args );
    }
    return switchboard( $args[0] );
}

# Usage     : if ( is_word('status') ) { ... }
# Purpose   : Tells a reserved plan word.
# Returns   : 1 or 0.
sub is_word
{
    my ($text) = @_;
    return ( defined $text && grep { $_ eq $text } @WORDS ) ? 1 : 0;
}

# Usage     : my $word = short_form('plan-status')
# Purpose   : The plan word a top-level short form stands for.
# Returns   : The word ('status'), or undef for any other text.
sub short_form
{
    my ($text) = @_;
    return defined $text ? $SHORT_FORMS{$text} : undef;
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
