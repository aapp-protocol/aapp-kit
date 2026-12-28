package AAPP::T::Verb::Review;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path      ();
use AAPP::Doc       ();
use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/review.md. Run alone: prove -l t/verb/review.t

our $UNDER_REVIEW = '.plans/current/P3-draft-me.md';
our $FROZEN       = '.plans/current/P4-frozen-one.md';
our $WIDGET       = '.plans/current/P5-widget.md';
our $ELSEWHERE    = '.plans/current/P6-elsewhere.md';
our $MEMBER       = '.plans/current/P7-member.md';
our $P3_RFC       = '.plans/pickup/scratch/review/p3-draft-me-rfc.md';
our $TOPIC_RFC    = '.plans/pickup/scratch/review/review-topic-rfc.md';

# Usage     : my $text = plan_text($id, $title, $status, $target, fields => [ Group => 'P-1' ], sections => [ [ '## …', @lines ] ])
# Purpose   : A small plan, built through AAPP::Doc::Plan: header (with any extra fields), §1, §2, Target
#             Files, the sections given, §6.
# Returns   : The text.
sub plan_text
{
    my ( $id, $title, $status, $target, %opt ) = @_;
    return AAPP::Tests::plan_fixture(
        "🗺️ Plan P-$id: $title",
        [ 'Plan ID' => "P-$id", Changelog => "Added: $title", Status => $status, Commits => 'none', @{ $opt{fields} // [] } ],
        [ 'Context & Architectural Goal', 'Fixture plan.' ],
        [ 'Technical Blueprint',          'Nothing yet.' ],
        [ 'Blast Radius', '', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => $target, why => 'the change.' } ), '', $AAPP::Doc::Targets::OOB_HEADING ],
        @{ $opt{sections} // [] },
        [ 'Change Log', AAPP::Tests::field_line( '2026-10-28', 'Drafted.' ) ],
    );
}

# Usage     : my $text = file_text($file)
# Purpose   : A file's text as a check reads it: a plan through AAPP::Doc::Plan, an RFC as it is.
# Returns   : The text ('' when the file is missing).
sub file_text
{
    my ($file) = @_;
    return index( $file, '.plans/current/' ) >= 0 ? AAPP::Tests::plan_text($file) : AAPP::Tests::read_text($file);
}

# Usage     : my $f = finding($text, 2)
# Purpose   : Finding F<n> of a plan's Implementation Review section, through its parser.
# Returns   : The finding's hash, or {} when there is none.
sub finding
{
    my ( $text, $n ) = @_;
    my ( undef, $doc ) = AAPP::Doc::Head->from_text( $text, undef );
    my ($f) = grep { $_->{n} == $n } grep {defined} map { AAPP::Doc::Plan::finding_parse($_) } $doc->section_lines('Implementation Review');
    return $f // {};
}

# Usage     : my $t = fix_task($text, 1)
# Purpose   : The fix task of F<n> in a plan's Review Fixes section, through its parser.
# Returns   : The task's hash, or {} when there is none.
sub fix_task
{
    my ( $text, $n ) = @_;
    my ( undef, $doc ) = AAPP::Doc::Head->from_text( $text, undef );
    my ($t) = grep { $_->{n} == $n } grep {defined} map { AAPP::Doc::Plan::fix_parse($_) } $doc->section_lines('Review Fixes');
    return $t // {};
}

# Usage     : my $heading = heading_of($text, 'Implementation Review')
# Purpose   : The heading line of a plan's section, found by name.
# Returns   : The line without its ending, or ''.
sub heading_of
{
    my ( $text, $key ) = @_;
    my $list = ( AAPP::Doc::Head->from_text( $text, undef ) )[1]->section_list($key) or return '';
    return AAPP::Doc::bare( $list->[0] );
}

# Usage     : fixture($self)
# Purpose   : An initialized project with plans in every Status the verb meets, a group whose ledger
#             holds two requests, a pickup topic, P-5 bound to this checkout and an event log.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_project();
    AAPP::Tests::plan_write( $UNDER_REVIEW, plan_text( 3, 'Draft Me',   '🟣 Under Review', 'src/draft.py' ) );
    AAPP::Tests::plan_write( $FROZEN,       plan_text( 4, 'Frozen One', '🔷 Frozen',       'src/frozen.py' ) );
    AAPP::Tests::plan_write( $WIDGET,       plan_text( 5, 'Widget',     '⚡ In Development', 'src/widget.py' ) );
    AAPP::Tests::plan_write( $ELSEWHERE, plan_text( 6, 'Elsewhere', '⚡ In Development', 'src/elsewhere.py', fields => [ Worktree => '.workspace/P6 (plan/P6-elsewhere)' ] ) );
    AAPP::Tests::plan_write( $MEMBER,    plan_text( 7, 'Member',    '⚡ In Development', 'src/member.py',    fields => [ Group    => 'P-1' ] ) );
    my %req = ( date => '2026-10-28', requester => 'P-7', heading => '' );
    AAPP::Tests::plan_write(
        '.plans/current/P1-group.md',
        AAPP::Tests::plan_fixture(
            '🧩 Group Plan P-1: Group',
            [ 'Plan ID' => 'P-1', Status => '⚡ In Development', Members => 'P-7' ],
            [ '## 1. Goal', 'Fixture group.' ],
            [   '## 📋 Amendments Ledger', '', '### Scope Requests',
                AAPP::Doc::Ledger::request_render( { %req, n => 1, path => 'lib/pending.py', summary => 'needs pending', state => 'pending' } ),
                AAPP::Doc::Ledger::request_render( { %req, n => 2, path => 'lib/landed.py',  summary => 'needs landed',  state => 'committed' } ),
                '', '### Decisions'
            ]
        )
    );
    AAPP::Tests::write_text( '.plans/pickup.md', AAPP::Tests::read_text('.plans/pickup.md') . "- [ ] Review Topic: whether the topic needs its own plan\n" );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture plans', '--no-verify' );
    $self->ok_cmd( 'git', 'config', 'aapp.logFile', 'aapp.log' );
    $self->ok_cmd( 'aapp', 'active', 'P-5' );
    return 1;
}

# Usage     : my $r = review($self, @args)
# Purpose   : Runs 'aapp review' (in-process, through AAPP::Runner::Review) with a fixed reviewer identity.
# Returns   : { exit, out, err, events, all }.
sub review
{
    my ( $self, @args ) = @_;
    local $ENV{AAPP_AGENT_NAME} = 'TestAgent';
    my $r = $self->verb_call( 'review', @args );
    $r->{all} = $r->{out} . $r->{err};
    return $r;
}

# Usage     : my $sha = plans_head($self)
# Purpose   : The plans worktree's HEAD, to see whether a step committed.
# Returns   : The hash.
sub plans_head
{
    my ($self) = @_;
    return $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out} =~ s/\s+$//r;
}

# Usage     : refused($self, $r, qr/why/, 'what was refused', $head_before, $file, $text_before)
# Purpose   : Asserts a refusal: exit 1 with the reason, no plans commit, the file unchanged.
# Returns   : 1
sub refused
{
    my ( $self, $r, $why, $what, $head, $file, $before ) = @_;
    $self->eq_or_die( $r->{exit}, 1, "$what exits 1" );
    $self->match_or_die( $r->{all}, $why, "$what names the reason" );
    $self->eq_or_die( plans_head($self), $head, "$what commits nothing" );
    $self->eq_or_die( file_text($file), $before, "$what leaves $file unchanged" ) if defined $file;
    return 1;
}

# Usage     : my $snap = chain($self, $file, [$name, @review_args], { name => $name, args => [...], commit => 1 }, ...)
# Purpose   : Runs review steps one after another and records, per step, its call and the facts its checks
#             read: the plans HEAD before and after, the file's text before and after, and for a step
#             marked commit the last plans commit's subject and files.
# Returns   : { results => { name => call }, facts => { name => { ... } } }.
sub chain
{
    my ( $self, $file, @steps ) = @_;
    my ( %results, %facts );
    foreach my $step (@steps) {
        my ( $name, $args, $commit ) = ref($step) eq 'HASH' ? @{$step}{qw(name args commit)} : ( $step->[0], [ @{$step}[ 1 .. $#{$step} ] ], 0 );
        my %f = ( head_before => plans_head($self), before => file_text($file) );
        $results{$name} = review( $self, @{$args} );
        @f{qw(head_after after)} = ( plans_head($self), file_text($file) );
        if ($commit) {
            $f{subject} = $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out};
            $f{files}   = $self->ok_cmd( 'git', '-C', '.plans', 'show', '--name-only', '--format=', 'HEAD' )->{out};
        }
        $facts{$name} = \%f;
    }
    return { results => \%results, facts => \%facts };
}

# Usage     : my ($r, $f) = step($self, $action, $name)
# Purpose   : One step of a chain action: its call (with its whole output as all) and its facts.
# Returns   : (call, facts).
sub step
{
    my ( $self, $action, $name ) = @_;
    my $snap = $self->action($action);
    my $r    = $snap->{results}{$name} // die "action $action has no step $name\n";
    return ( { %{$r}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) }, $snap->{facts}{$name} );
}

# Usage     : refused_step($self, $action, $name, qr/why/, 'what was refused')
# Purpose   : A chain step that was refused: exit 1 with the reason, no plans commit, the file unchanged.
# Returns   : 1
sub refused_step
{
    my ( $self, $action, $name, $why, $what ) = @_;
    my ( $r, $f ) = step( $self, $action, $name );
    $self->eq_or_die( $r->{exit}, 1, "$what exits 1" );
    $self->match_or_die( $r->{all}, $why, "$what names the reason" );
    $self->eq_or_die( $f->{head_after}, $f->{head_before}, "$what commits nothing" );
    $self->eq_or_die( $f->{after},      $f->{before},      "$what leaves the file unchanged" );
    return 1;
}

# A610: the drafts. P-3 by id, then the three refusals (the RFC exists, an empty slug, a ⚡ plan), then
# the pickup topic by slug.
AAPP::Tests::register_action(
    'A610',
    epoch => 'E0',
    code  => sub {
        my ($self) = @_;
        my $snap = chain( $self, $P3_RFC, [ 'draft', 'draft', 'P-3' ], [ 'again', 'draft', 'P-3' ], [ 'empty', 'draft', '!!!' ], [ 'dev', 'draft', 'P-5' ] );
        $snap->{facts}{dev}{widget_rfc} = -e '.plans/pickup/scratch/review/p5-widget-rfc.md' ? 1 : 0;
        my $topic = chain( $self, $TOPIC_RFC, [ 'topic', 'draft', 'review-topic' ] );
        $snap->{results}{topic} = $topic->{results}{topic};
        $snap->{facts}{topic}   = $topic->{facts}{topic};
        return $snap;
    }
);

# A611: one review of P-5 from its owning checkout. F1 (no file), F2 (inside the targets), F3 (outside);
# a task for F1 and the refusals on the wrong states; then F1 done, F2 and F3 declined. check runs
# before, midway and at the end.
AAPP::Tests::register_action(
    'A611',
    epoch => 'E0',
    code  => sub {
        my ($self) = @_;
        return chain(
            $self, $WIDGET,
            [ 'check0', 'check', 'P-5' ],
            { name => 'flag1', args => [ 'flag', 'P-5', 'the widget leaks a handle' ], commit => 1 },
            [ 'flag2',         'flag', 'P-5', 'file', 'src/widget.py', 'first' ],
            [ 'flag3',         'flag', 'P-5', 'file', 'lib/other.py',  'second' ],
            [ 'fix1',          'fix', 'P-5', 'F1', 'close the handle in finally' ],
            [ 'again',         'fix', 'P-5', 'F1', 'again' ],
            [ 'done_open',     'fix', 'done', 'P-5', 'F2' ],
            [ 'decline_empty', 'fix', 'decline', 'P-5', 'F2', '' ],
            [ 'check1',        'check', 'P-5' ],
            [ 'done1',         'fix', 'done', 'P-5', 'F1' ],
            [ 'decline2',      'fix', 'decline', 'P-5', 'F2', 'by design' ],
            [ 'decline3',      'fix', 'decline', 'P-5', 'F3', 'not needed' ],
            [ 'check2',        'check', 'P-5' ],
        );
    }
);

sub test_bare_lists_words
{
    my ($self) = @_;
    my $r = review($self);
    $self->eq_or_die( $r->{exit}, 0, 'bare review exits 0' );
    $self->match_or_die( $r->{all}, qr/aapp review <word>: draft, flag, fix, check; see 'aapp help review'/, 'bare review names its words and its help' );
    $r = review( $self, 'frob', 'P-5' );
    $self->eq_or_die( $r->{exit}, 1, 'an unknown word exits 1' );
    $self->match_or_die( $r->{all}, qr/frob.*see 'aapp help review'/s, 'an unknown word is refused naming it and the help' );
    return 1;
}

sub test_draft_by_id_writes_rfc
{
    my ($self) = @_;
    my ( $r, $f ) = step( $self, 'A610', 'draft' );
    $self->eq_or_die( $r->{exit}, 0, 'draft <id> exits 0' );
    $self->true_or_die( $f->{after} ne '', 'the RFC is written' );
    $self->match_or_die( $f->{after}, qr/P-3/, 'the RFC names the plan' );
    $self->match_or_die( $f->{after}, qr/^## 1\. Scope & Question.*^## 2\. Current State.*^## 3\. Findings Log.*^## 4\. User Decisions.*^## 5\. Carried Into Plans/ms,
        'the RFC has the template sections' );
    $self->match_or_die( $r->{out}, qr/p3-draft-me-rfc\.md/, 'stdout names the RFC' );
    $self->eq_or_die( $f->{head_after}, $f->{head_before}, 'draft commits nothing' );
    return 1;
}

sub test_draft_by_slug_quotes_pickup_line
{
    my ($self) = @_;
    my ( $r, $f ) = step( $self, 'A610', 'topic' );
    $self->eq_or_die( $r->{exit}, 0, 'draft <slug> exits 0' );
    $self->true_or_die( $f->{after} ne '', 'the RFC is written' );
    my ($scope) = $f->{after} =~ /^## 1\. Scope & Question\n(.*?)^## 2\./ms;
    $self->match_or_die( $scope // '', qr/whether the topic needs its own plan/, '§1 quotes the pickup line' );
    return 1;
}

sub test_draft_refusals
{
    my ($self) = @_;
    $self->eq_or_die( ( step( $self, 'A610', 'draft' ) )[0]{exit}, 0, 'the first draft passes' );
    refused_step( $self, 'A610', 'again', qr/p3-draft-me-rfc\.md/, 'an existing RFC' );
    refused_step( $self, 'A610', 'empty', qr/slug/i,               'an empty slug' );
    refused_step( $self, 'A610', 'dev',   qr/In Development/,      'draft of a ⚡ plan' );
    $self->eq_or_die( ( step( $self, 'A610', 'dev' ) )[1]{widget_rfc}, 0, 'no RFC for the ⚡ plan' );
    return 1;
}

sub test_flag_appends_signed_finding
{
    my ($self) = @_;
    my ( $r, $f ) = step( $self, 'A611', 'flag1' );
    $self->eq_or_die( $r->{exit}, 0, 'flag exits 0' );
    $self->eq_or_die( heading_of( $f->{after}, 'Implementation Review' ), AAPP::Doc::Plan->default_heading('Implementation Review'), '§7 heading written' );
    my $f1 = finding( $f->{after}, 1 );
    $self->eq_or_die( join( ' / ', map { $_ // '' } @{$f1}{qw(reviewer state)} ), 'TestAgent / open', 'F1 is signed and open' );
    $self->match_or_die( $f1->{text} // '', qr/^\d{4}-\d\d-\d\d · TestAgent · the widget leaks a handle$/, 'F1 dated, with its text' );
    $self->eq_or_die( $f->{subject}, "plan(review): P-5 F1 flagged\n", 'one plans commit' );
    $self->eq_or_die( $f->{files},   "current/P5-widget.md\n",          'the commit holds the plan file only' );
    return 1;
}

sub test_flag_numbers_and_marks_outside_targets
{
    my ($self) = @_;
    $self->eq_or_die( ( step( $self, 'A611', $_ ) )[0]{exit}, 0, "$_ exits 0" ) for qw(flag2 flag3);
    my $text = ( step( $self, 'A611', 'flag3' ) )[1]{after};
    my ( $f2, $f3 ) = ( finding( $text, 2 ), finding( $text, 3 ) );
    $self->eq_or_die( join( ' / ', map { $_ // '' } @{$f2}{qw(path outside state)} ), 'src/widget.py / 0 / open', 'the second finding is F2; a file inside the targets is named plainly' );
    $self->match_or_die( $f2->{text} // '', qr/ · first$/, 'F2 with its text' );
    $self->eq_or_die( join( ' / ', map { $_ // '' } @{$f3}{qw(path outside state)} ), 'lib/other.py / 1 / open', 'a file outside the targets is marked' );
    $self->match_or_die( $f3->{text} // '', qr/`lib\/other\.py` \(outside targets: needs an amendment\) · second$/, 'a file outside the targets needs an amendment' );
    return 1;
}

sub test_flag_file_under_pattern
{
    my ($self) = @_;
    my $file = '.plans/current/P9-pattern.md';
    AAPP::Tests::plan_write( $file, plan_text( 9, 'Pattern', '⚡ In Development', 'src/parts/*.py' ) );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'pattern plan', '--no-verify' );
    foreach my $case ( [ 1, 'src/parts/a.py', 0 ], [ 2, 'src/parts/a.sh', 1 ] ) {
        my ( $n, $path, $outside ) = @{$case};
        my $r = review( $self, 'flag', 'P-9', 'file', $path, 'leaks' );
        $self->eq_or_die( $r->{exit}, 0, "$path: flag exits 0: " . $r->{all} );
        my $f = finding( file_text($file), $n );
        $self->eq_or_die( join( ' / ', map { $_ // '' } @{$f}{qw(path outside)} ), "$path / $outside", "$path: outside the targets or not" );
    }
    return 1;
}

sub test_flag_and_fix_refuse_by_status
{
    my ($self) = @_;
    my $head = plans_head($self);
    my $before = file_text($UNDER_REVIEW);
    refused( $self, review( $self, 'flag', 'P-3', 'x' ), qr/design findings go in the plan's RFC/, 'flag on a 🟣 plan', $head, $UNDER_REVIEW, $before );
    refused( $self, review( $self, 'fix', 'P-3', 'F1', 'x' ), qr/design findings go in the plan's RFC/, 'fix on a 🟣 plan', $head, $UNDER_REVIEW, $before );
    $before = file_text($FROZEN);
    refused( $self, review( $self, 'flag', 'P-4', 'x' ), qr/Frozen/, 'flag on a 🔷 plan', $head, $FROZEN, $before );
    refused( $self, review( $self, 'fix', 'P-4', 'F1', 'x' ), qr/Frozen/, 'fix on a 🔷 plan', $head, $FROZEN, $before );
    return 1;
}

sub test_fix_task_plans_finding
{
    my ($self) = @_;
    my ( $r, $f ) = step( $self, 'A611', 'fix1' );
    $self->eq_or_die( $r->{exit}, 0, 'fix exits 0' );
    $self->eq_or_die( heading_of( $f->{after}, 'Review Fixes' ), AAPP::Doc::Plan->default_heading('Review Fixes'), '§8 heading written' );
    my $t1 = fix_task( $f->{after}, 1 );
    $self->eq_or_die( join( ' / ', map { $_ // '' } @{$t1}{qw(done task)} ), '0 / close the handle in finally', 'the task is written' );
    $self->eq_or_die( finding( $f->{after}, 1 )->{state}, 'planned', 'F1 is planned' );
    return 1;
}

sub test_fix_refuses_non_owner
{
    my ($self) = @_;
    review( $self, 'flag', 'P-6', 'found elsewhere' );
    my $head   = plans_head($self);
    my $before = file_text($ELSEWHERE);
    refused( $self, review( $self, 'fix', 'P-6', 'F1', 'a task' ), qr/only \.workspace\/P6 answers its review/, 'fix from a checkout that does not own the plan',
        $head, $ELSEWHERE, $before );
    return 1;
}

sub test_fix_done_and_decline
{
    my ($self) = @_;
    refused_step( $self, 'A611', 'done_open',     qr/F2 is open/,    'fix done on an open finding' );
    refused_step( $self, 'A611', 'decline_empty', qr/reason/,        'fix decline without a reason' );
    refused_step( $self, 'A611', 'again',         qr/F1 is planned/, 'a second task for a planned finding' );
    $self->eq_or_die( ( step( $self, 'A611', 'done1' ) )[0]{exit},    0, 'fix done exits 0' );
    $self->eq_or_die( ( step( $self, 'A611', 'decline2' ) )[0]{exit}, 0, 'fix decline exits 0' );
    my $text = ( step( $self, 'A611', 'decline2' ) )[1]{after};
    $self->eq_or_die( fix_task( $text, 1 )->{done}, 1, 'the task is ticked' );
    $self->eq_or_die( finding( $text, 1 )->{state}, 'done',                 'F1 is done' );
    $self->eq_or_die( finding( $text, 2 )->{state}, 'declined: by design', 'F2 is declined with its reason' );
    $self->true_or_die( !%{ fix_task( $text, 2 ) }, 'a declined finding has no task' );
    return 1;
}

# Usage     : implemented_widget($self)
# Purpose   : P-5 Implemented, its one task ticked and a commit recorded, committed.
# Returns   : 1
sub implemented_widget
{
    my ($self) = @_;
    AAPP::Tests::plan_write(
        $WIDGET,
        AAPP::Tests::plan_fixture(
            '🗺️ Plan P-5: Widget',
            [ 'Plan ID' => 'P-5', Changelog => 'Added: Widget', Status => '🏁 Implemented', Commits => '`abc1234`' ],
            [ 'Context & Architectural Goal', 'Fixture plan.' ],
            [ 'Implementation Steps', '- [x] Task 1.1: a step.' ],
            [ 'Blast Radius', '', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => 'src/widget.py', why => 'the change.' } ) ],
            [ 'Change Log', AAPP::Tests::field_line( '2026-12-26', 'Drafted.' ) ],
        )
    );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: implemented widget', '--no-verify' );
    return 1;
}

sub test_fix_refuses_last_item_uncommitted
{
    my ($self) = @_;
    implemented_widget($self);
    review( $self, 'flag', 'P-5', 'the widget leaks' );
    review( $self, 'flag', 'P-5', 'a second look' );
    review( $self, 'fix', 'P-5', 'F1', 'plug the leak' );
    File::Path::make_path('src');
    AAPP::Tests::write_text( 'src/widget.py', "plugged = True\n" );
    my $r = review( $self, 'fix', 'decline', 'P-5', 'F2', 'by design' );
    $self->eq_or_die( $r->{exit}, 0, 'an answer with another finding open is recorded: ' . $r->{all} );
    my $before = plans_head($self);
    foreach my $form ( [ 'done', 'P-5', 'F1' ], [ 'decline', 'P-5', 'F1', 'by design' ] ) {
        $r = review( $self, 'fix', @{$form} );
        $self->true_or_die( $r->{exit} != 0, "fix $form->[0]: the last answer is refused", $r->{all} );
        $self->match_or_die( $r->{all}, qr{P-5 has uncommitted work.*src/widget\.py}s, "fix $form->[0]: the reason and the file" );
        $self->eq_or_die( plans_head($self), $before, "fix $form->[0]: nothing committed" );
        $self->eq_or_die( finding( file_text($WIDGET), 1 )->{state}, 'planned', "fix $form->[0]: the finding as it was" );
    }
    $self->ok_cmd( 'git', 'add', 'src/widget.py' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'fix: widget', '--no-verify' );
    $r = review( $self, 'fix', 'done', 'P-5', 'F1' );
    $self->eq_or_die( $r->{exit}, 0, 'the same answer after the commit: ' . $r->{all} );
    $self->eq_or_die( AAPP::Tests::plan_value( $WIDGET, 'Status' ), '🏁 Implemented', 'turns the plan implemented' );
    return 1;
}

sub test_review_switches_implemented
{
    my ($self) = @_;
    implemented_widget($self);
    my $status = sub { return AAPP::Tests::text_value( $self->ok_cmd( 'git', '-C', '.plans', 'show', "HEAD:current/P5-widget.md" )->{out}, 'Status' ) // ''; };
    my $r = review( $self, 'flag', 'P-5', 'the widget leaks' );
    $self->eq_or_die( $r->{exit}, 0, 'a finding is flagged on an implemented plan: ' . $r->{all} );
    $self->eq_or_die( $status->(), '⚡ In Development', 'a flag sends it back in its commit' );
    $self->match_or_die( $r->{all}, qr/P-5 is back ⚡ In Development\./, 'the message names it' );
    review( $self, 'fix', 'P-5', 'F1', 'plug the leak' );
    $self->eq_or_die( $status->(), '⚡ In Development', 'a planned finding keeps it in development' );
    $r = review( $self, 'fix', 'done', 'P-5', 'F1' );
    $self->eq_or_die( $status->(), '🏁 Implemented', 'the last fix done turns it implemented' );
    $self->match_or_die( $r->{all}, qr/P-5 is now 🏁 Implemented\./, 'the message names it' );
    review( $self, 'flag', 'P-5', 'a second look' );
    $r = review( $self, 'fix', 'decline', 'P-5', 'F2', 'by design' );
    $self->eq_or_die( $status->(), '🏁 Implemented', 'the last finding declined turns it implemented' );
    return 1;
}

sub test_fix_done_waits_for_amendment
{
    my ($self) = @_;
    $self->ok_cmd( 'aapp', 'active', 'P-7' );
    review( $self, 'flag', 'P-7', 'file', 'lib/pending.py', 'outside one' );
    review( $self, 'flag', 'P-7', 'file', 'lib/landed.py',  'outside two' );
    review( $self, 'flag', 'P-7', 'file', 'lib/none.py',    'outside three' );
    review( $self, 'fix', 'P-7', 'F1', 'write pending (R1)' );
    review( $self, 'fix', 'P-7', 'F2', 'write landed (R2)' );
    review( $self, 'fix', 'P-7', 'F3', 'write it without a request' );
    my $head   = plans_head($self);
    my $before = file_text($MEMBER);
    refused( $self, review( $self, 'fix', 'done', 'P-7', 'F1' ), qr/R1/, 'a pending request', $head, $MEMBER, $before );
    refused( $self, review( $self, 'fix', 'done', 'P-7', 'F3' ), qr/lib\/none\.py/, 'no request named', $head, $MEMBER, $before );
    $self->eq_or_die( review( $self, 'fix', 'done', 'P-7', 'F2' )->{exit}, 0, 'a committed request lets the fix pass' );
    my $t2 = fix_task( file_text($MEMBER), 2 );
    $self->eq_or_die( join( ' / ', map { $_ // '' } @{$t2}{qw(done task)} ), '1 / write landed (R2)', 'F2 ticked' );
    return 1;
}

sub test_check_reports_open_items
{
    my ($self) = @_;
    $self->eq_or_die( ( step( $self, 'A611', 'check0' ) )[0]{exit}, 0, 'no §7: clear' );
    my ($r) = step( $self, 'A611', 'check1' );
    $self->eq_or_die( $r->{exit}, 1, 'open items: exit 1' );
    $self->match_or_die( $r->{all}, qr/F2.*first/s,                     'the open finding is listed' );
    $self->match_or_die( $r->{all}, qr/F1: close the handle in finally/, 'the unticked task is listed' );
    ($r) = step( $self, 'A611', 'check2' );
    $self->eq_or_die( $r->{exit}, 0, 'every finding answered: exit 0' );
    $self->match_or_die( $r->{out}, qr/P-5 clear/, 'check says clear' );
    return 1;
}

sub test_flag_beside_own_numbered_section
{
    my ($self) = @_;
    my $text = plan_text( 8, 'Own', '⚡ In Development', 'src/own.py', sections => [ [ '## 📊 7. Test Rewrite Reference', '- keep me' ] ] );
    AAPP::Tests::plan_write( '.plans/current/P8-own.md', $text );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'own section', '--no-verify' );
    my $r = review( $self, 'flag', 'P-8', 'the reference is stale' );
    $self->eq_or_die( $r->{exit}, 0, 'flag exits 0: ' . $r->{all} );
    my ( undef, $after ) = AAPP::Doc::Plan->plan_read('.plans/current/P8-own.md');
    $self->eq_or_die( join( '', $after->section_lines('Test Rewrite Reference') ), "- keep me\n\n", "the plan's own section is untouched" );
    my $f1 = finding( $after->text(), 1 );
    $self->eq_or_die( $f1->{state} // '', 'open', 'the finding goes under Implementation Review' );
    $self->match_or_die( $f1->{text} // '', qr/ · the reference is stale$/, 'with its text' );
    return 1;
}

sub test_check_reads_decline_with_dash
{
    my ($self) = @_;
    my $text = plan_text(
        9, 'Dash', '⚡ In Development', 'src/dash.py',
        sections => [
            [   'Implementation Review',
                AAPP::Doc::Plan::finding_render( { n => 1, text => '2026-11-16 · TestAgent · `src/dash.py` · a quoted · `x` · part', state => 'declined: not now — later' } ),
                AAPP::Doc::Plan::finding_render( { n => 2, text => '2026-11-16 · TestAgent · still open', state => 'open' } )
            ]
        ]
    );
    AAPP::Tests::plan_write( '.plans/current/P9-dash.md', $text );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'dash findings', '--no-verify' );
    my $r = review( $self, 'check', 'P-9' );
    $self->eq_or_die( $r->{exit}, 1, 'an open finding: exit 1' );
    $self->match_or_die( $r->{all}, qr/F2 open: .*still open/, 'the open finding is listed' );
    $self->true_or_die( $r->{all} !~ /F1/, 'a decline whose reason holds " — " is read as declined, not listed' );
    return 1;
}

sub test_events_are_logged
{
    my ($self) = @_;
    $self->event_or_die( ( step( $self, 'A610', 'draft' ) )[0], 'review', 'draft', target => 'P-3', file => qr/p3-draft-me-rfc\.md$/ );
    $self->event_or_die( ( step( $self, 'A611', 'flag3' ) )[0], 'review', 'flag', plan_id => 'P-5', finding => 'F3', file => 'lib/other.py', outside_targets => 'true' );
    $self->event_or_die( ( step( $self, 'A611', 'fix1' ) )[0],  'review', 'fix',  plan_id => 'P-5', finding => 'F1', action => 'task' );
    return 1;
}

sub test_draft_governance_guidance
{
    my ($self) = @_;
    my %cases = (
        default    => [ undef,        qr/Settle in chat with the user first/ ],
        invalid    => [ 'bogus',      qr/Settle in chat with the user first/ ],
        strict     => [ 'strict',     qr/configured governance orchestrator/ ],
        autonomous => [ 'autonomous', qr/without re-review loops/ ],
    );
    foreach my $name ( sort keys %cases ) {
        my ( $mode, $want ) = @{ $cases{$name} };
        $self->run_isolated( sub {
            $self->ok_cmd( 'git', 'config', 'aapp.governance', $mode ) if defined $mode;
            my $r = $self->verb_call( 'review', 'draft', "gov-$name" );
            $self->eq_or_die( $r->{exit}, 0, "$name draft exits 0: $r->{err}" );
            my $rfc = AAPP::Tests::read_text(".plans/pickup/scratch/review/gov-$name-rfc.md");
            $self->match_or_die( $rfc, qr/Read the plan first/, "$name RFC keeps shared rule" );
            $self->match_or_die( $rfc, $want, "$name RFC has $name guidance" );
            $self->true_or_die( index( $rfc, '{{GOVERNANCE}}' ) < 0, "$name RFC has no raw placeholder" );
        } );
    }
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
