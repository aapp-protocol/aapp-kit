package AAPP::T::Verb::Plan::Status;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::JSON  ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/status.t
# Checks only: each reads the snapshot of A002 (t/actions/E0.pm; inventory .plans/pickup/salvage/plan-status.md).

our %NEEDS = map { ( $_ => ['A002'] ) } qw(test_single_plan_lists_targets test_refuses_unknown_plan test_plan_status_lists_requests
    test_member_summary test_plan_in_no_group_summary test_group_summary_and_members test_review_counts test_blocked_plan_issues_line
    test_target_held_by_another_plan test_detail_tokens test_commits_token test_all_token test_token_of_another_kind_refused
    test_json_sections test_archived_plans test_status_needs_a_plan test_targets_by_amendment test_tasks_show_dropped);

# Usage     : my $r = run($self, 'summary')
# Purpose   : One `plan` call of A002; 'all' holds stdout and stderr.
# Returns   : { exit, out, err, all }.
sub run
{
    my ( $self, $name ) = @_;
    my $r = $self->action('A002')->{results}{$name} // die AAPP::Tests::where() . ": A002 has no call '$name'\n";
    return { %{$r}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

# Usage     : my $id = id($self, 'incubating')
# Purpose   : The id A002 drafted under that name.
# Returns   : 'P-<n>'.
sub id { my ( $self, $name ) = @_; return $self->action('A002')->{facts}{$name}; }

# Usage     : my $doc = json($self, 'json')
# Purpose   : An A002 call's JSON document.
# Returns   : The decoded hash.
sub json
{
    my ( $self, $name ) = @_;
    my ( undef, $doc, $why ) = AAPP::JSON::decode( run( $self, $name )->{out} );
    return $doc // die AAPP::Tests::where() . ": $name is no JSON document: " . ( $why // '' ) . "\n";
}

# Usage     : my $yes = has($text, $part)
# Purpose   : Whether the text holds the part literally.
# Returns   : 1 or ''.
sub has { my ( $text, $part ) = @_; return index( $text, $part ) >= 0 ? 1 : ''; }

sub test_single_plan_lists_targets
{
    my ($self) = @_;
    my $sum = run( $self, 'summary' );
    $self->eq_or_die( $sum->{exit}, 0, 'exit', $sum->{all} );
    $self->match_or_die( $sum->{all}, qr/Targets     : 2\b/, 'the summary counts the targets' );
    $self->true_or_die( !has( $sum->{all}, '• src/path/to/file.ext' ), 'no list without the token' );
    my $r = run( $self, 'detail' );
    $self->true_or_die( has( $r->{all}, '• src/path/to/file.ext' ),     'the first target', $r->{all} );
    $self->true_or_die( has( $r->{all}, '• src/path/to/new_file.ext' ), 'the second target' );
    $self->true_or_die( !has( $r->{all}, 'backticked path' ), 'no blockquote prose' );
    return 1;
}

sub test_targets_by_amendment
{
    my ($self) = @_;
    my $out = run( $self, 'member_targets' )->{all};
    $self->match_or_die( $out, qr/Targets     : 2 \+ 1 by amendment/, 'the summary counts the request files apart', $out );
    $self->match_or_die( $out, qr/^     by amendment:\n     • src\/n\.sh \(R4, committed\)$/m, 'a committed request file under its heading, with its state' );
    $self->true_or_die( !has( $out, 'src/m.sh' ), 'a pending request grants no file' );
    my @t   = @{ json( $self, 'member_json' )->{targets} };
    my ($n) = grep { $_->{path} eq 'src/n.sh' } @t;
    $self->eq_or_die( join( ',', map { $_ // 'null' } @{$n}{qw(source request request_state)} ), 'amendment,R4,committed', 'its json entry' );
    $self->eq_or_die( join( ',', map { $_ // 'null' } @{ $t[0] }{qw(source request request_state)} ), 'plan,null,null', 'a Target Files entry' );
    return 1;
}

sub test_refuses_unknown_plan
{
    my ($self) = @_;
    my $r = run( $self, 'unknown' );
    $self->eq_or_die( $r->{exit}, 3, 'exit 3, not found' );
    $self->match_or_die( $r->{all}, qr/No plan P-999: the last plan drafted is P-\d+\.\n?\z/, 'the id above the last drafted, no plan files listed', $r->{all} );
    return 1;
}

sub test_plan_status_lists_requests
{
    my ($self) = @_;
    my $out = run( $self, 'group' )->{all};
    $self->true_or_die( has( $out, '• R1 2026-10-17 · P-9 · `src/a.sh` · needs a · b — pending' ), 'R1 with its state', $out );
    $self->true_or_die( has( $out, '• R2 2026-10-17 · P-9 · § Lifecycle · text — applied' ),      'R2 with its state' );
    $self->true_or_die( has( $out, '• D1 2026-10-17 · § Lifecycle' ), 'D1' );
    my $dev = run( $self, 'deviating' )->{all};
    $self->true_or_die( has( $dev, '• DEV-1 2026-10-18 · `src/b.sh` · kept the old reader' ), 'a plan lists its deviations', $dev );
    $self->true_or_die( has( $dev, '• DEV-2 2026-10-18 · logged by mistake — withdrawn: not a departure' ), 'a withdrawn one with its state', $dev );
    my $sum = run( $self, 'deviating_sum' )->{all};
    $self->match_or_die( $sum, qr/Amendments  : 1 deviation(?:  →|$)/m, 'the summary counts the deviations in force only', $sum );
    return 1;
}

sub test_member_summary
{
    my ($self) = @_;
    my $out = run( $self, 'member' )->{all};
    my $gid = id( $self, 'group' );
    $self->match_or_die( $out, qr/Group       : \Q$gid\E, member 1 of 1/, 'its place in the group', $out );
    $self->match_or_die( $out, qr/Amendments  : 2 requests \(1 pending, 1 committed\); 1 deviation/, 'requests from the group ledger, by state, and its deviation' );
    return 1;
}

sub test_plan_in_no_group_summary
{
    my ($self) = @_;
    my $out = run( $self, 'summary' )->{all};
    $self->true_or_die( !has( $out, 'Group       :' ), 'no group line', $out );
    $self->match_or_die( $out, qr/Questions   : \d+ unresolved  → aapp plan status P-\d+ questions/, 'open questions counted, the token named' );
    $self->match_or_die( $out, qr/Tasks       : 0\/\d+ done; next: Task 1\.1/, 'the task count and the next task' );
    return 1;
}

sub test_group_summary_and_members
{
    my ($self) = @_;
    my $out = run( $self, 'group_summary' )->{all};
    $self->match_or_die( $out, qr/Amendments  : 4 requests \(2 pending, 1 applied, 1 committed\); 1 decision/, 'the group counts its ledger', $out );
    $self->match_or_die( $out, qr/Members     : 1 \(1 under review\)  → aapp plan status P-\d+ members/, 'members counted by status' );
    $self->true_or_die( !has( $out, 'Tasks       :' ), 'no task line for a group' );
    my $list = run( $self, 'group_members' )->{all};
    my $mid  = id( $self, 'member' );
    $self->true_or_die( has( $list, "• 1. $mid — under review" ), 'each member with its status, in order', $list );
    return 1;
}

sub test_review_counts
{
    my ($self) = @_;
    my $out = run( $self, 'review' )->{all};
    $self->true_or_die( has( $out, 'Review      : 2 findings (1 open); fixes 1/2' ), 'findings and fixes counted', $out );
    $self->true_or_die( has( $out, '• **F1** 2026-10-19 · Claude · `src/b.sh` · reads twice — open' ), 'the findings listed' );
    $self->true_or_die( has( $out, '• [x] F2: drop the line' ), 'the fixes listed' );
    return 1;
}

sub test_blocked_plan_issues_line
{
    my ($self) = @_;
    my $out = run( $self, 'blocked' )->{all};
    $self->true_or_die( has( $out, 'Issues      : blocked on #101' ), 'the issues it is blocked on', $out );
    return 1;
}

sub test_target_held_by_another_plan
{
    my ($self) = @_;
    my $holder = id( $self, 'holder' );
    $self->match_or_die( run( $self, 'summary' )->{all}, qr/Targets     : 2; 2 shared with other plans/, 'the overlaps counted' );
    $self->true_or_die( has( run( $self, 'detail' )->{all}, "• src/path/to/file.ext shared with $holder" ), 'the target names the plan in development' );
    return 1;
}

sub test_detail_tokens
{
    my ($self) = @_;
    my $out = run( $self, 'tokens' )->{all};
    $self->match_or_die( $out, qr/Tasks       : 0\/\d+ done.*\n     • \[ \] Task 1\.1/, 'the tasks under their line, with their ticks', $out );
    $self->match_or_die( $out, qr/Questions   : \d+ unresolved\n     • /, 'the questions under their line' );
    $self->true_or_die( has( run( $self, 'deviating' )->{all}, 'Targets' ), 'the other lines stay' );
    my $none = run( $self, 'release' )->{all};
    $self->true_or_die( has( $none, '• [x] Task 1.1: first' ), 'an archived plan lists its tasks', $none );
    return 1;
}

sub test_tasks_show_dropped
{
    my ($self) = @_;
    my $out = run( $self, 'dropped' )->{all};
    $self->true_or_die( has( $out, '• [-] Task 9.1: dropped in force (DEV-1)' ) && has( $out, '• [-] Task 9.2: dropped, withdrawn (DEV-2)' ), 'a dropped task lists as [-]', $out );
    my %t = map { ( $_->{text} => $_ ) } @{ json( $self, 'dropped_json' )->{tasks}{tasks} };
    my $in   = $t{'Task 9.1: dropped in force (DEV-1)'}   // {};
    my $gone = $t{'Task 9.2: dropped, withdrawn (DEV-2)'} // {};
    $self->eq_or_die( ( $in->{done} ? 1 : 0 ) . ( $in->{dropped} ? 1 : 0 ), '11', 'json: dropped with its deviation in force is done' );
    $self->eq_or_die( ( $gone->{done} ? 1 : 0 ) . ( $gone->{dropped} ? 1 : 0 ), '01', 'json: dropped with its deviation withdrawn stays open' );
    return 1;
}

sub test_commits_token
{
    my ($self) = @_;
    my $out  = run( $self, 'tokens' )->{all};
    my $head = id( $self, 'head' );
    $self->match_or_die( $out, qr/Commits     : 2 \(\w+\)\n     • \Q$head\E \S.*\n     • deadbee \(not found\)/, 'sha and subject, in order; a hash git cannot find', $out );
    return 1;
}

sub test_all_token
{
    my ($self) = @_;
    my $out = run( $self, 'all' )->{all};
    $self->true_or_die( has( $out, '• src/path/to/file.ext' ) && has( $out, '• [ ] Task 1.1' ) && has( $out, '• deadbee (not found)' ), 'every list', $out );
    $self->true_or_die( !has( $out, '→ aapp plan status' ), 'no hint for a list shown' );
    return 1;
}

sub test_token_of_another_kind_refused
{
    my ($self) = @_;
    my $r = run( $self, 'members_refused' );
    $self->eq_or_die( $r->{exit}, 1, 'exit', $r->{all} );
    $self->match_or_die( $r->{all}, qr/not a group plan\. Its tokens: tasks, questions, amendments, review, targets, commits, all/, 'the tokens that fit named' );
    return 1;
}

sub test_json_sections
{
    my ($self) = @_;
    my $doc = json( $self, 'json' );
    $self->eq_or_die( $doc->{status}, 'under-review', 'status is the slug' );
    $self->eq_or_die( $doc->{status_label}, 'Under Review', 'status_label is plain' );
    $self->match_or_die( $doc->{title}, qr/^Plan P-\d+: /, 'the title without emoji' );
    $self->match_or_die( $doc->{file}, qr{^\.plans/current/P\d+-incubating\.md\z}, 'file is repo-relative' );
    $self->eq_or_die( join( ',', grep { exists $doc->{$_} } qw(group branch commits issues tasks questions amendments review targets members) ),
        'group,branch,commits,issues,tasks,questions,amendments,review,targets,members', 'every section without a token' );
    $self->eq_or_die( $doc->{commits}{commits}[1]{subject}, undef, 'a hash git cannot find has no subject' );
    my $one = json( $self, 'json_token' );
    $self->true_or_die( exists $one->{tasks} && !exists $one->{targets}, 'with a token only its section' );
    $self->eq_or_die( $one->{tasks}{done}, 0, 'counts are numbers' );
    $self->match_or_die( run( $self, 'json' )->{out}, qr/"commits": \{\s*"mode": "[^"]*",\s*"count": 2,/, 'commits.count a number' );
    $self->match_or_die( run( $self, 'frozen_json' )->{out}, qr/"count": 0,/, 'commits.count a number when the plan has none' );
    return 1;
}

sub test_archived_plans
{
    my ($self) = @_;
    my $done = run( $self, 'done' );
    $self->eq_or_die( $done->{exit}, 0, 'exit', $done->{all} );
    $self->true_or_die( has( $done->{all}, 'Status      : ✅ Done 2026-11-17, landed f8f5b49b' ), 'done/: the status from its ledger row', $done->{all} );
    $self->true_or_die( !has( $done->{all}, 'Branch' ), 'no live-only line' );
    $self->true_or_die( has( run( $self, 'aborted' )->{all}, 'Status      : 🚫 Aborted 2026-11-18: Not needed' ), 'aborted/: date and reason' );
    $self->true_or_die( has( run( $self, 'release' )->{all}, 'Status      : ✅ Done 2026-11-17, landed f8f5b49b in v1.0.0' ), 'a release folder: its release' );
    my $doc = json( $self, 'done_json' );
    $self->eq_or_die( "$doc->{status} $doc->{archived}{where} $doc->{file}", 'done done .plans/done/P90-old-done.md', 'json names where it is' );
    return 1;
}

sub test_status_unreadable_header_refused
{
    my ($self) = @_;
    $self->fresh_repo('status-unreadable-header');
    AAPP::Tests::write_text( '.plans/current/P7-stray.md', "69\n# Plan P-7: Stray\n* **Plan ID:** P-7\n* **Status:** 🟣 Under Review\n" );
    my $r   = $self->verb_call( 'plan', 'status', 'P-7' );
    my $all = ( $r->{out} // '' ) . ( $r->{err} // '' );
    $self->eq_or_die( $r->{exit}, 1, 'exit', $all );
    $self->match_or_die( $all, qr/header of P7-stray\.md is unreadable/, 'the header named' );
    $self->true_or_die( $all !~ /Status      :/, 'no empty report printed', $all );
    return 1;
}

sub test_status_needs_a_plan
{
    my ($self) = @_;
    my $r = run( $self, 'bare' );
    $self->eq_or_die( $r->{exit}, 1, 'exit', $r->{all} );
    $self->match_or_die( $r->{all}, qr/<id> is missing/, 'refused as a missing <id>' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
