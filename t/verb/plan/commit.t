package AAPP::T::Verb::Plan::Commit;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc         ();
use AAPP::Doc::Head   ();
use AAPP::Doc::Targets ();
use AAPP::Tests       ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/commit.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    return 1;
}

# Usage     : my $text = demo_plan(status => '🔷 Frozen', fields => [ Worktree => '.workspace/P1 (plan/P1-demo)' ], own => [ [ '## Architecture & Codemap', '### P-2' ] ], order => [ … ])
# Purpose   : The standard demo plan P-1, built through AAPP::Doc::Plan: extra fields, the plan's own
#             sections after §1, and the default sections in the order given (their standard order else).
# Returns   : The text.
sub demo_plan
{
    my (%opt) = @_;
    my %section = (
        'Context & Architectural Goal' => ['Demo goal.'],
        'Technical Blueprint'          => ['Demo text.'],
        'Implementation Steps'         => ['- [ ] Task 1: demo'],
        'Blast Radius'                 => [ $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => 'src/a.py', why => 'demo' } ) ],
        'Change Log'                   => [ AAPP::Tests::field_line( '2026-11-15', 'Drafted.' ) ],
        '## 7. Own Notes'              => ['- note'],
    );
    my @order = @{ $opt{order} // [ 'Technical Blueprint', 'Implementation Steps', 'Blast Radius', 'Change Log' ] };
    return AAPP::Tests::plan_fixture(
        'Plan P-1: Demo',
        [   Created                    => '2026-11-15',
            'Last Refined'             => '2026-11-15',
            'Target Issue' => 'none',
            'Plan ID'                  => 'P-1',
            Changelog                  => 'Added: demo',
            'Commit Mode'              => 'atomic',
            'Changelog Mode'           => 'plan',
            Status                     => $opt{status} // '📝 Refining',
            Base                       => 'none',
            Group                      => 'none',
            Commits                    => 'none',
            @{ $opt{fields} // [] },
        ],
        [ "$AAPP::Doc::Head::PROTOCOL_START v0.9.0 -->", $AAPP::Doc::Head::PROTOCOL_END ],
        [ 'Context & Architectural Goal', @{ $section{'Context & Architectural Goal'} } ],
        @{ $opt{own} // [] },
        ( map { [ $_, @{ $section{$_} // [] } ] } @order ),
    );
}

sub seed_plan
{
    my ( $self, $name, %opt ) = @_;
    AAPP::Tests::plan_write( ".plans/current/$name", demo_plan(%opt) );
    $self->git_or_die( 'stage plan',  AAPP::Git::Index::stage( ["current/$name"], { dir => '.plans' } ) );
    $self->git_or_die( 'commit plan', AAPP::Git::Index::commit( "plan(draft): $name", { dir => '.plans', hooks => 0 } ) );
    return ".plans/current/$name";
}

# Usage     : edited($pf)
# Purpose   : An agent's edit of a plan: a Change Log line.
# Returns   : The file.
sub edited
{
    my ($pf) = @_;
    return AAPP::Tests::plan_change( $pf, sub { return $_[0]->change_log_add( '2026-11-15', 'edited.' ); } );
}

sub test_commit_refuses_bad_input_and_no_change
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md' );
    my $miss = $self->verb_call( 'plan', 'commit' );
    $self->true_or_die( $miss->{exit} != 0, 'missing args exits non-zero' );

    my $unk = $self->verb_call( 'plan', 'commit', 'P-999', 'msg' );
    $self->true_or_die( $unk->{exit} != 0, 'unknown plan exits non-zero' );
    $self->match_or_die( $unk->{err} . $unk->{out}, qr/No plan P-999/, 'unknown plan named' );

    my $clean = $self->verb_call( 'plan', 'commit', 'P-1', 'no edit' );
    $self->true_or_die( $clean->{exit} != 0, 'unchanged plan exits non-zero' );
    $self->match_or_die( $clean->{out} . $clean->{err}, qr/Nothing to commit/i, 'nothing to commit message' );
    $self->true_or_die( -f $pf, 'plan file remains' );
    return 1;
}

sub test_commit_refuses_overlong_subject
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md' );
    edited($pf);
    my ( undef, $before ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );

    my $long = 'x' x 60;
    my $r    = $self->verb_call( 'plan', 'commit', 'P-1', $long );
    $self->true_or_die( $r->{exit} != 0, 'overlong subject exits non-zero' );
    my ( undef, $after ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $after, $before, 'HEAD unchanged on overlong subject' );

    my $low = $self->verb_call( { config => { 'aapp.subjectMaxLen' => '30' } }, 'plan', 'commit', 'P-1', '1234567890123' );
    $self->true_or_die( $low->{exit} != 0, 'lowered aapp.subjectMaxLen enforced' );
    return 1;
}

sub test_commit_refuses_plan_out_of_order
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md' );
    my @cases = (
        [ 'a default section moved', demo_plan( order => [ 'Implementation Steps', 'Technical Blueprint', 'Blast Radius', 'Change Log' ] ),
            qr/'Technical Blueprint' is out of order|'Implementation Steps' is out of order/ ],
        [ 'a numbered own section', demo_plan( order => [ 'Technical Blueprint', 'Implementation Steps', 'Blast Radius', '## 7. Own Notes', 'Change Log' ] ), qr/'Own Notes' carries the number 7/ ],
    );
    foreach my $c (@cases) {
        my ( $what, $text, $re ) = @{$c};
        AAPP::Tests::plan_hand_edit( $pf, $text );
        my $r = $self->verb_call( 'plan', 'commit', 'P-1', 'hand edit' );
        $self->true_or_die( $r->{exit} != 0, "$what: refused" );
        $self->match_or_die( $r->{out} . $r->{err}, $re, "$what: named" );
    }
    AAPP::Tests::plan_write( $pf, demo_plan() );
    AAPP::Tests::plan_change( $pf, sub { return $_[0]->replace_line( 'Demo text.', 'Demo text, refined.' ); } );
    my $ok = $self->verb_call( 'plan', 'commit', 'P-1', 'standard edit' );
    $self->eq_or_die( $ok->{exit}, 0, 'a standard plan commits: ' . $ok->{err} );
    return 1;
}

sub test_commit_refuses_locked_section_edit
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', status => '🔷 Frozen' );
    AAPP::Tests::plan_change( $pf, sub { return $_[0]->replace_line( 'Demo text.', 'Changed blueprint.' ); } );

    my $r = $self->verb_call( 'plan', 'commit', 'P-1', 'edit blueprint' );
    $self->true_or_die( $r->{exit} != 0, 'locked §2 edit on frozen plan refused' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/Technical Blueprint|locked/i, 'names locked section' );

    my $bf = seed_plan( $self, 'P2-blk.md', status => '🟥 BLOCKED', fields => [ 'Blocked On' => '#10 (was 🔷 Frozen)' ] );
    AAPP::Tests::plan_change( $bf, sub { return $_[0]->replace_line( 'Demo text.', 'Changed blueprint.' ); } );
    my $rb = $self->verb_call( 'plan', 'commit', 'P-2', 'edit blocked frozen' );
    $self->true_or_die( $rb->{exit} != 0, 'locked §2 edit on (was 🔷 Frozen) blocked plan refused' );
    return 1;
}

sub test_commit_refuses_vetoing_pre_refine
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md' );
    edited($pf);
    File::Path::make_path( '.agents/hooks', '.agents/skills/aapp-hooks' );
    my $script = "#!/bin/sh\necho vetoed >&2\nexit 1\n";
    AAPP::Tests::write_text( '.agents/hooks/pre-refine.sh', $script );
    chmod( 0755, '.agents/hooks/pre-refine.sh' );
    require Digest::SHA;
    AAPP::Tests::write_text(
        '.agents/skills/aapp-hooks/registry.tsv',
        "pre-refine\t.agents/hooks/pre-refine.sh\t" . Digest::SHA::sha256_hex($script) . "\t\tgate\n"
    );

    my ( undef, $before ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $r = $self->verb_call( 'plan', 'commit', 'P-1', 'blocked by hook' );
    $self->true_or_die( $r->{exit} != 0, 'vetoing pre-refine exits non-zero' );
    my ( undef, $after ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $after, $before, 'HEAD unchanged when pre-refine vetoes' );
    return 1;
}

sub test_commit_stages_only_plan_and_stamps_group
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-group.md', own => [ [ '## Architecture & Codemap', '### P-2' ] ] );
    AAPP::Tests::write_text( '.plans/pickup.md', "- [ ] Idea: keep unstaged\n" );
    $self->git_or_die( 'stage other', AAPP::Git::Index::stage( ['pickup.md'], { dir => '.plans' } ) );
    AAPP::Tests::plan_change( $pf, sub { return $_[0]->change_log_add( '2026-11-15', 'refined.' ); } );

    $self->enable_log();
    my $r = $self->verb_call( 'plan', 'commit', 'P-1', 'refine group' );
    $self->eq_or_die( $r->{exit}, 0, 'commit succeeds: ' . $r->{err} );
    my ( undef, $subj ) = AAPP::Git::History::message( 'HEAD', { dir => '.plans' } );
    $self->match_or_die( $subj, qr/^plan\(refine\): P-1 refine group/, 'commit subject format' );
    my ( undef, $staged ) = AAPP::Git::Index::staged_paths( { dir => '.plans' } );
    $self->true_or_die( ( grep { $_ eq 'pickup.md' } @$staged ), 'other staged .plans file left untouched' );
    my $ev = $self->event_or_die( $r, 'refine', 'refine' );
    $self->eq_or_die( $ev->{id},        'P-1',  'refine event id' );
    $self->eq_or_die( $ev->{subaction}, 'edit', 'refine event subaction' );
    return 1;
}

sub test_commit_owner_check_across_worktrees
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-dev.md', status => '⚡ In Development' );
    File::Path::make_path('.workspace/P1') if !-d '.workspace/P1';
    $self->git_or_die( 'add plan worktree', AAPP::Git::Worktree::worktree_add( '.workspace/P1', 'plan/P1-dev', { base => 'HEAD' } ) );
    # Bind via the worktree gitdir buffer
    my ( undef, $wt_gd ) = AAPP::Git::git_dir( { dir => '.workspace/P1' } );
    AAPP::Tests::write_text( "$wt_gd/aapp_active_plan", "P-1\n" );

    AAPP::Tests::plan_change( $pf, sub { return $_[0]->replace_line( '- [ ] Task 1: demo', '- [x] Task 1: demo' ); } );

    my $main = $self->verb_call( 'plan', 'commit', 'P-1', 'tick from main' );
    $self->true_or_die( $main->{exit} != 0, 'main checkout refused for ⚡ plan' );
    $self->match_or_die( $main->{out} . $main->{err}, qr/aapp issue log/i, 'refusal points to aapp issue log' );

    my $wt = $self->in_dir( '.workspace/P1', sub { return $self->verb_call( 'plan', 'commit', 'P-1', 'tick from worktree' ); } );
    $self->eq_or_die( $wt->{exit}, 0, 'plan worktree commits tick: ' . $wt->{err} );

    my $gf = AAPP::Tests::plan_write( $self, 'P2-grp.md', { title => '# 🧩 Group Plan P-2: Grp', id => 'P-2', status => '⚡ In Development', members => 'P-3', body => "## 📦 6. Change Log & Refinement History\n" } );
    my $mf = seed_plan( $self, 'P3-mem.md', id => 'P-3', status => '🟣 Under Review', group => 'P-2' );
    edited($gf);
    my $grp_fail = $self->verb_call( 'plan', 'commit', 'P-2', 'note on group' );
    $self->true_or_die( $grp_fail->{exit} != 0, 'unbound checkout refused for ⚡ group plan' );
    AAPP::Tests::plan_change( $mf, sub { return $_[0]->replace_line( 'Demo text.', 'Demo text, refined.' ); } );
    my $mem_ok = $self->verb_call( 'plan', 'commit', 'P-3', 'refine unstarted member' );
    $self->eq_or_die( $mem_ok->{exit}, 0, 'unbound checkout refines unstarted member: ' . $mem_ok->{err} );
    return 1;
}

# Usage     : my $text = checklist($self)
# Purpose   : The kit's refine checklist.
# Returns   : The text.
sub checklist { my ($self) = @_; return AAPP::Tests::read_text("$self->{kit}/templates/checklists/refine-checklist.md"); }

# Usage     : my $text = scratch()
# Purpose   : P-1's scratch file.
# Returns   : Its text; undef when it is missing.
sub scratch { return AAPP::Tests::scratch_read('P-1'); }

# Usage     : notes()
# Purpose   : P-1's scratch file holding an agent's notes.
# Returns   : 1
sub notes
{
    my $f = AAPP::Tests::scratch_file('P-1');
    File::Path::make_path( File::Basename::dirname($f) );
    AAPP::Tests::write_text( $f, "# notes\n" );
    return 1;
}

sub test_refine_round_keeps_checklist
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md' );
    notes();
    AAPP::Tests::plan_change( $pf, sub { return $_[0]->replace_line( 'Demo text.', 'Demo text, refined.' ); } );
    my $r = $self->verb_call( 'plan', 'commit', 'P-1', 'refine blueprint' );
    $self->eq_or_die( $r->{exit}, 0, 'commits: ' . $r->{err} );
    $self->eq_or_die( scratch() // '', "# notes\n", 'a design section changed: the notes kept' );
    return 1;
}

sub test_change_log_commit_keeps_checklist
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md' );
    notes();
    edited($pf);
    my $r = $self->verb_call( 'plan', 'commit', 'P-1', 'change log only' );
    $self->eq_or_die( $r->{exit}, 0, 'commits: ' . $r->{err} );
    $self->eq_or_die( scratch() // '', "# notes\n", 'a Change Log line is no round: the scratch file kept' );
    return 1;
}

sub test_missing_checklist_written
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md' );
    unlink( AAPP::Tests::scratch_file('P-1') );
    edited($pf);
    my $r = $self->verb_call( 'plan', 'commit', 'P-1', 'change log only' );
    $self->eq_or_die( $r->{exit}, 0, 'commits: ' . $r->{err} );
    $self->eq_or_die( scratch() // '', checklist($self), 'a missing checklist written, round or not' );
    return 1;
}

sub test_commit_in_development_keeps_scratch
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-dev.md', status => '⚡ In Development' );
    my ( undef, $gd ) = AAPP::Git::git_dir( { dir => '.' } );
    AAPP::Tests::write_text( "$gd/aapp_active_plan", "P-1\n" );
    unlink( AAPP::Tests::scratch_file('P-1') );
    AAPP::Tests::plan_change( $pf, sub { return $_[0]->replace_line( '- [ ] Task 1: demo', '- [x] Task 1: demo' ); } );
    my $r = $self->verb_call( 'plan', 'commit', 'P-1', 'tick' );
    $self->eq_or_die( $r->{exit}, 0, 'commits: ' . $r->{err} );
    $self->true_or_die( !defined scratch(), 'a plan in development gets no checklist' );
    return 1;
}

sub test_commit_switches_implemented
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-dev.md', status => '⚡ In Development' );
    my ( undef, $gd ) = AAPP::Git::git_dir( { dir => '.' } );
    AAPP::Tests::write_text( "$gd/aapp_active_plan", "P-1\n" );
    my $committed = sub { return AAPP::Tests::text_value( $self->ok_cmd( 'git', '-C', '.plans', 'show', 'HEAD:current/P1-dev.md' )->{out}, 'Status' ) // ''; };
    AAPP::Tests::plan_change( $pf, sub { return $_[0]->replace_line( '- [ ] Task 1: demo', '- [x] Task 1: demo' ); } );
    my $r = $self->verb_call( 'plan', 'commit', 'P-1', 'tick' );
    $self->eq_or_die( $r->{exit}, 0, 'the last tick commits: ' . $r->{err} );
    $self->eq_or_die( $committed->(), '🏁 Implemented', 'the plan turns implemented in the same commit' );
    $self->match_or_die( $r->{out}, qr/P-1 is now 🏁 Implemented\./, 'the message names it' );
    $self->true_or_die( ( grep { $_->{command} eq 'plan' && $_->{event} eq 'implemented' } @{ $r->{events} } ) ? 1 : 0, 'plan.implemented is logged' );

    AAPP::Tests::plan_change( $pf, sub { return $_[0]->replace_line( 'Demo text.', 'Changed blueprint.' ); } );
    my $locked = $self->verb_call( 'plan', 'commit', 'P-1', 'edit blueprint' );
    $self->true_or_die( $locked->{exit} != 0, 'a §2 change of an implemented plan is refused' );
    $self->match_or_die( $locked->{out} . $locked->{err}, qr/P-1 is 🏁 Implemented: only task ticks and Change Log lines change; '## 2\. Technical Blueprint/, 'by the design lock' );
    AAPP::Tests::plan_change( $pf, sub { return $_[0]->replace_line( 'Changed blueprint.', 'Demo text.' ); } );

    AAPP::Tests::plan_change( $pf, sub { return $_[0]->replace_line( '- [x] Task 1: demo', '- [ ] Task 1: demo' ); } );
    my $u = $self->verb_call( 'plan', 'commit', 'P-1', 'untick' );
    $self->eq_or_die( $u->{exit}, 0, 'an untick commits: ' . $u->{err} );
    $self->eq_or_die( $committed->(), '⚡ In Development', 'an untick sends it back in the same commit' );
    $self->match_or_die( $u->{out}, qr/P-1 is back ⚡ In Development\./, 'the message names it' );
    return 1;
}

sub test_plan_commit_records_hash
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md' );
    AAPP::Doc::record_text($pf);
    AAPP::Tests::plan_hand_edit( $pf, AAPP::Tests::plan_text($pf) =~ s/Demo text\./Demo text, by hand./r );
    $self->eq_or_die( join( ' ', AAPP::Doc::write_check('.plans') ), 'current/P1-demo.md', 'the hand edit is a write outside save' );
    my $r = $self->verb_call( 'plan', 'commit', 'P-1', 'blueprint by hand' );
    $self->eq_or_die( $r->{exit}, 0, 'aapp plan commit commits it: ' . $r->{err} );
    $self->eq_or_die( join( ' ', AAPP::Doc::write_check('.plans') ), '', 'the committed text is recorded: no stray write left' );
    return 1;
}

# Usage     : my $file = group_in_development($self)
# Purpose   : Group P-10 in development with members P-11 and P-12 in §3, committed and bound in this
#             checkout (its owner).
# Returns   : The group's file.
sub group_in_development
{
    my ($self) = @_;
    my $file = '.plans/current/P10-grp.md';
    AAPP::Tests::plan_write(
        $file,
        AAPP::Tests::plan_fixture(
            'Group Plan P-10: Grp',
            [ 'Plan ID' => 'P-10', Status => '⚡ In Development', Base => 'none', Members => 'P-11, P-12' ],
            [ '## 1. Goal',              'Goal.' ],
            [ '## 2. Shared Decisions',  '- one decision' ],
            [ '## 3. Members & Order',   '1. **P-11** (`P11-a.md`): the first', '2. **P-12** (`P12-b.md`): the second' ],
            [ '## Architecture & Codemap', '### ARCHITECTURE.md', 'No changes.', '', '### .agents/CODEMAP.md', 'No changes.' ],
            [ 'Blast Radius',            $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => 'ARCHITECTURE.md' } ) ],
            [ '## 📋 Amendments Ledger', '### Scope Requests', '', '### Decisions' ],
            [ 'Change Log',              AAPP::Tests::field_line( '2026-11-15', 'Group drafted.' ) ]
        )
    );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', 'current/P10-grp.md' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture: group in development' );
    AAPP::Tests::write_text( '.git/aapp_active_plan', "P-10\n" );
    return $file;
}

sub test_members_order_commits_while_in_development
{
    my ($self) = @_;
    my $file = group_in_development($self);
    my $text = AAPP::Tests::read_text($file);
    $text =~ s/^1\. \*\*P-11\*\* \(`P11-a\.md`\): the first\n2\. \*\*P-12\*\* \(`P12-b\.md`\): the second$/1. **P-12** (`P12-b.md`): the second\n2. **P-11** (`P11-a.md`): the first/m or die "no member lines\n";
    AAPP::Tests::plan_hand_edit( $file, $text );
    my $r = $self->verb_call( 'plan', 'commit', 'P-10', 'member order' );
    $self->eq_or_die( $r->{exit}, 0, "an in-development group's §3 commits", $r->{out} . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text($file), qr/^1\. \*\*P-12\*\*/m, 'the new order committed' );
    return 1;
}

sub test_shared_decisions_still_locked
{
    my ($self) = @_;
    my $file = group_in_development($self);
    AAPP::Tests::plan_hand_edit( $file, AAPP::Tests::read_text($file) =~ s/^- one decision$/- another decision/mr );
    my $r = $self->verb_call( 'plan', 'commit', 'P-10', 'shared decision' );
    $self->eq_or_die( $r->{exit}, 1, "an in-development group's §2 is refused" );
    $self->match_or_die( $r->{out} . $r->{err}, qr/'## 2\. Shared Decisions' changed/, 'naming the section' );
    return 1;
}

sub test_group_base_lines_record_their_commit
{
    my ($self) = @_;
    AAPP::Tests::write_text( 'ARCHITECTURE.md',    "# Architecture\n\n## Parent Section\nold\n" );
    AAPP::Tests::write_text( '.agents/CODEMAP.md', "# Codemap\n\n## Map Section\nold\n\n## Old Map\ngoes\n" );
    foreach my $at ( [ '.', 'ARCHITECTURE.md' ], [ '.agents', 'CODEMAP.md' ] ) {
        $self->ok_cmd( 'git', '-C', $at->[0], 'add', $at->[1] );
        $self->ok_cmd( 'git', '-C', $at->[0], 'commit', '-qm', "docs: $at->[1]", '--no-verify' );
    }
    my ( $gid, $file, $branch ) = $self->group_drafted( 'bases', 'unfrozen' );
    $self->ok_cmd( 'git', 'config', 'aapp.devBranch', $branch );
    my ( undef, $parent ) = AAPP::Git::Refs::rev($branch);
    my ( undef, $agents ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.agents' } );

    # Uncommitted edits of both files are no base.
    AAPP::Tests::write_text( 'ARCHITECTURE.md',    "# Architecture\n\n## Parent Section\nedited\n" );
    AAPP::Tests::write_text( '.agents/CODEMAP.md', "# Codemap\n\n## Map Section\nedited\n\n## Old Map\nedited\n" );
    my $docs = join( "\n",
        '### ARCHITECTURE.md', '````markdown', '## Parent Section', 'new', '````', '',
        '### .agents/CODEMAP.md', '````markdown', '## Map Section', 'new', '````', '',
        '### Remove', '- `.agents/CODEMAP.md` · § ## Old Map', '' );
    my $drafted = AAPP::Tests::read_text($file);
    $drafted =~ s/^### ARCHITECTURE\.md\n.*?(?=^<!-- AAPP-GROUP-SPEC:END -->)/$docs/ms or die "no docs section in the template\n";
    AAPP::Tests::plan_hand_edit( $file, $drafted =~ s/## Old Map/## Nowhere/r );
    my ( undef, $before ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $r = $self->verb_call( 'plan', 'commit', $gid, 'the sections' );
    $self->true_or_die( $r->{exit} != 0 && index( $r->{out} . $r->{err}, "'## Nowhere' is not in the file" ) >= 0, 'a removal of a missing heading refuses, naming it', $r->{out} . $r->{err} );
    $self->eq_or_die( ( AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } ) )[1], $before, 'nothing committed' );

    AAPP::Tests::plan_hand_edit( $file, $drafted );
    $r = $self->verb_call( 'plan', 'commit', $gid, 'the sections' );
    $self->eq_or_die( $r->{exit}, 0, 'the sections commit', $r->{out} . $r->{err} );
    my $sum = sub { return $self->lib_call( 'group_docs', 'checksum', $_[0] )->{ret}[0] };
    my @want = ( "$parent " . $sum->("## Parent Section\nold\n"), "$agents " . $sum->("## Map Section\nold\n"), "$agents " . $sum->("## Old Map\ngoes\n") );
    my @bases = AAPP::Tests::read_text($file) =~ /^<!-- aapp-base: (.*) -->$/mg;
    $self->eq_or_die( join( "\n", @bases ), join( "\n", @want ), 'each base line records its own branch\'s commit and the committed text' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
