package AAPP::T::Verb::Commit;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/commit.md. Run alone: perl -Ilib t/verb/commit.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    AAPP::Tests::write_text( 'CHANGELOG.md', "# Changelog\n\n## [Unreleased]\n" );
    $self->git_or_die( 'stage cl',  AAPP::Git::Index::stage( ['CHANGELOG.md'] ) );
    $self->git_or_die( 'commit cl', AAPP::Git::Index::commit( 'chore: add changelog', { hooks => 0 } ) );
    return 1;
}

sub seed_plan
{
    my ( $self, $file, $id, %opt ) = @_;
    my $title_prefix = $opt{is_group} ? 'Group Plan' : 'Plan';
    my $issue        = $opt{issue}          // 'none';
    my $status       = $opt{status}         // '⚡ In Development';
    my $cm           = $opt{commit_mode}    // 'atomic';
    my $clm          = $opt{changelog_mode} // 'plan';
    my $cl           = exists $opt{changelog} ? $opt{changelog}              : 'Added: demo feature';
    my $group        = $opt{group}            ? "* **Group:** $opt{group}\n" : '';
    my $base         = $opt{base}             ? "* **Base:** $opt{base}\n"   : "* **Base:** none\n";
    my $commits      = $opt{commits} // 'none';
    my $extra        = $opt{extra}   // '';
    my $amends       = $opt{amends}  // '';
    my $body         = <<"EOF";
# $title_prefix $id: Demo
* **Created:** 2026-11-15 | **Last Refined:** 2026-11-15
* **Target Issue / Milestone:** $issue
* **Plan ID:** $id
* **Changelog:** $cl
* **Commit Mode:** $cm
* **Changelog Mode:** $clm
* **Status:** $status
$base$group* **Commits:** $commits
$extra
## 2. Technical Blueprint
Demo.

## 4. Blast Radius & System Boundaries
### 📂 Target Files (Modifications & Additions)
- [ ] `src/a.py` -> demo
- [ ] `src/b.py` -> demo
$amends
## 6. Change Log & Refinement History
* **2026-11-15:** Started.
EOF
    AAPP::Tests::write_text( ".plans/current/$file", $body );
    $self->git_or_die( 'stage plan',  AAPP::Git::Index::stage( ["current/$file"], { dir => '.plans' } ) );
    $self->git_or_die( 'commit plan', AAPP::Git::Index::commit( "plan(start): $id", { dir => '.plans', hooks => 0 } ) );
    return ".plans/current/$file";
} ## end sub seed_plan

sub bind_plan
{
    my ( $self, $id, $dir ) = @_;
    my ( undef, $gd ) = AAPP::Git::git_dir( defined $dir ? { dir => $dir } : {} );
    AAPP::Tests::write_text( "$gd/aapp_active_plan", "$id\n" );
}

sub stage_code
{
    my ( $self, $file, $content, $dir ) = @_;
    $dir //= '.';
    File::Path::make_path("$dir/src") if $file =~ m{^src/} && !-d "$dir/src";
    AAPP::Tests::write_text( "$dir/$file", $content );
    $self->git_or_die( "stage $file", AAPP::Git::Index::stage( [$file], { dir => $dir } ) );
}

sub test_records_sha_and_branch
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );

    my $r = $self->verb_call( 'commit', 'feat: add a.py' );
    $self->eq_or_die( $r->{exit}, 0, 'commit succeeds: ' . $r->{err} );
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    my $text = AAPP::Tests::read_text($pf);
    $self->match_or_die( $text, qr/\*\*Commits:\*\*.*`?\Q$sha\E`?\s*\(/, 'SHA and branch recorded in header' );
    return 1;
}

sub test_plan_commit_is_pathspec_limited
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    AAPP::Tests::write_text( '.plans/pickup.md', "- [ ] Idea: keep staged\n" );
    $self->git_or_die( 'stage pickup', AAPP::Git::Index::stage( ['pickup.md'], { dir => '.plans' } ) );

    stage_code( $self, 'src/a.py', "a=1\n" );
    my $r = $self->verb_call( 'commit', 'feat: add a.py' );
    $self->eq_or_die( $r->{exit}, 0, 'commit succeeds: ' . $r->{err} );
    my ( undef, $staged ) = AAPP::Git::Index::staged_paths( { dir => '.plans' } );
    $self->true_or_die( ( grep { $_ eq 'pickup.md' } @$staged ), 'other staged .plans file not swept in' );
    return 1;
}

sub test_refuses_without_active_plan
{
    my ($self) = @_;
    stage_code( $self, 'src/a.py', "a=1\n" );
    my ( undef, $before ) = AAPP::Git::Refs::rev('HEAD');
    my $r = $self->verb_call( 'commit', 'feat: no plan' );
    $self->true_or_die( $r->{exit} != 0, 'refuses without active plan' );
    my ( undef, $after ) = AAPP::Git::Refs::rev('HEAD');
    $self->eq_or_die( $after, $before, 'no commit created' );
    return 1;
}

sub test_preflight_fails_before_code_commit
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my ( undef, $before ) = AAPP::Git::Refs::rev('HEAD');
    my $r = $self->verb_call( { config => { 'aapp.aiAttribution' => 'strict' } }, 'commit', 'feat: strict missing id' );
    $self->true_or_die( $r->{exit} != 0, 'strict without identity exits 1' );
    my ( undef, $after ) = AAPP::Git::Refs::rev('HEAD');
    $self->eq_or_die( $after, $before, 'code commit not made on preflight fail' );
    return 1;
}

sub test_detached_head_recorded
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    $self->ok_cmd( 'git', 'checkout', '-q', '--detach', 'HEAD' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my $r = $self->verb_call( 'commit', 'feat: detached' );
    $self->eq_or_die( $r->{exit}, 0, 'detached commit succeeds: ' . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text($pf), qr/\(detached\)/, 'recorded as (detached)' );
    return 1;
}

sub test_refuses_nothing_staged
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    my ( undef, $before ) = AAPP::Git::Refs::rev('HEAD');
    my $r = $self->verb_call( 'commit', 'feat: empty' );
    $self->true_or_die( $r->{exit} != 0, 'empty index refused' );
    my ( undef, $after ) = AAPP::Git::Refs::rev('HEAD');
    $self->eq_or_die( $after, $before, 'no commit' );
    $self->match_or_die( AAPP::Tests::read_text($pf), qr/\*\*Commits:\*\*\s+none/, 'header unchanged' );
    return 1;
}

sub wire_pre_commit
{
    my ($self) = @_;
    $self->git_or_die( 'unset hooksPath', AAPP::Git::Config::config_unset('core.hooksPath') );
    File::Copy::copy( "$self->{kit}/templates/aapp-pre-commit", '.git/hooks/pre-commit' ) or die $!;
    chmod( 0755, '.git/hooks/pre-commit' );
    return 1;
}

sub test_rejected_commit_records_nothing
{
    my ($self) = @_;
    wire_pre_commit($self);
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/out_of_bounds.py', "bad=1\n" );
    my $r = $self->verb_call( 'commit', 'feat: out of bounds' );
    $self->true_or_die( $r->{exit} != 0, 'refusing hook exits non-zero' );
    $self->match_or_die( AAPP::Tests::read_text($pf), qr/\*\*Commits:\*\*\s+none/, 'header unchanged' );
    return 1;
}

sub test_amend_replaces_recorded_sha
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    $self->verb_call( 'commit', 'feat: v1' );
    my ( undef, $old ) = AAPP::Git::Refs::short('HEAD');

    stage_code( $self, 'src/a.py', "a=2\n" );
    my $r = $self->verb_call( 'commit', 'amend', 'feat: v2' );
    $self->eq_or_die( $r->{exit}, 0, 'amend succeeds: ' . $r->{err} );
    my ( undef, $new ) = AAPP::Git::Refs::short('HEAD');
    my $text = AAPP::Tests::read_text($pf);
    $self->true_or_die( $text !~ /\Q$old\E/ && $text =~ /\Q$new\E/, 'old SHA replaced by new SHA' );
    return 1;
} ## end sub test_amend_replaces_recorded_sha

sub test_strict_attributes_both_commits
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my $r = $self->verb_call( { config => { 'aapp.aiAttribution' => 'strict' } },
        'commit', 'feat: strict', 'agent', 'Antigravity', 'vendor', 'Google', 'model', 'gemini-3.1-pro' );
    $self->eq_or_die( $r->{exit}, 0, 'strict commit succeeds: ' . $r->{err} );
    my ( undef, $cmsg ) = AAPP::Git::History::message('HEAD');
    my ( undef, $pmsg ) = AAPP::Git::History::message( 'HEAD', { dir => '.plans' } );
    $self->match_or_die( $cmsg, qr/AI-Agent:\s*Antigravity/, 'trailer on code commit' );
    $self->match_or_die( $pmsg, qr/AI-Agent:\s*Antigravity/, 'trailer on plan commit' );
    return 1;
}

sub test_lax_human_commit_needs_no_identity
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my $r = $self->verb_call( { config => { 'aapp.aiAttribution' => 'lax' } }, 'commit', 'feat: human' );
    $self->eq_or_die( $r->{exit}, 0, 'lax without identity succeeds: ' . $r->{err} );
    my ( undef, $cmsg ) = AAPP::Git::History::message('HEAD');
    $self->true_or_die( $cmsg !~ /AI-Agent:/, 'no trailers added' );
    return 1;
}

sub test_note_token_attached_in_notes_mode
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my $r = $self->verb_call( { config => { 'aapp.aiAttribution' => 'notes' } },
        'commit', 'feat: noted', 'agent', 'Antigravity', 'vendor', 'Google', 'model', 'gemini-3.1-pro' );
    $self->eq_or_die( $r->{exit}, 0, 'notes mode commit succeeds: ' . $r->{err} );
    my $n = $self->ok_cmd( 'git', 'notes', '--ref=refs/notes/ai', 'show', 'HEAD' );
    $self->match_or_die( $n->{out}, qr/AI-Agent:\s*Antigravity/, 'AI note attached' );
    return 1;
}

sub test_linked_worktree_records_its_own_plan
{
    my ($self) = @_;
    my $pf1    = seed_plan( $self, 'P1-one.md', 'P-1' );
    my $pf2    = seed_plan( $self, 'P2-two.md', 'P-2' );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P2', AAPP::Git::Worktree::worktree_add( '.workspace/P2', 'plan/P2', { base => 'HEAD' } ) );
    bind_plan( $self, 'P-1' );
    bind_plan( $self, 'P-2', '.workspace/P2' );

    stage_code( $self, 'src/a.py', "a=1\n" );
    $self->verb_call( 'commit', 'feat: main plan' );
    stage_code( $self, 'src/b.py', "b=1\n", '.workspace/P2' );
    $self->in_dir( '.workspace/P2', sub { return $self->verb_call( 'commit', 'feat: wt plan' ); } );

    $self->true_or_die( AAPP::Tests::read_text($pf1) !~ /\*\*Commits:\*\*\s+none/, 'P-1 recorded' );
    $self->true_or_die( AAPP::Tests::read_text($pf2) !~ /\*\*Commits:\*\*\s+none/, 'P-2 recorded' );
    return 1;
} ## end sub test_linked_worktree_records_its_own_plan

sub test_adopt_records_existing_commit
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    File::Path::make_path('src');
    my $sha = $self->commit_in( '.', 'src/a.py', "a=1\n", 'raw commit' );
    my $r   = $self->verb_call( 'commit', 'adopt', $sha );
    $self->eq_or_die( $r->{exit}, 0, 'adopt succeeds: ' . $r->{err} );
    my ( undef, $short ) = AAPP::Git::Refs::short($sha);
    $self->match_or_die( AAPP::Tests::read_text($pf), qr/\Q$short\E`?\s*\([^)]+\)/, 'adopted SHA and branch recorded' );
    $self->match_or_die( $r->{out} . $r->{err},       qr/warn|adopt/i,              'adopt prints warning' );
    return 1;
}

sub test_adopt_refuses_unknown_sha
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    my $r = $self->verb_call( 'commit', 'adopt', 'deadbeef' );
    $self->true_or_die( $r->{exit} != 0, 'unknown SHA exits non-zero' );
    return 1;
}

sub test_adopt_skips_recorded_sha
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    $self->verb_call( 'commit', 'feat: first' );
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    my $r = $self->verb_call( 'commit', 'adopt', $sha );
    $self->eq_or_die( $r->{exit}, 0, 'adopt existing is ok' );
    my $count =()= ( AAPP::Tests::read_text($pf) =~ /\Q$sha\E/g );
    $self->eq_or_die( $count, 1, 'SHA not duplicated' );
    return 1;
}

sub test_first_code_commit_writes_declared_entry
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1', changelog => 'Added: shiny widget' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my $r = $self->verb_call( 'commit', 'feat: widget' );
    $self->eq_or_die( $r->{exit}, 0, 'commit succeeds: ' . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text('CHANGELOG.md'), qr/### Added\n- shiny widget/, 'declared entry written to CHANGELOG.md' );
    return 1;
}

sub test_later_commit_leaves_changelog_alone
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1', commit_mode => 'microcommits', changelog => 'Added: shiny widget' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    $self->verb_call( { config => { 'aapp.commitMode' => 'microcommits' } }, 'commit', 'feat: first' );
    my $cl_before = AAPP::Tests::read_text('CHANGELOG.md');

    stage_code( $self, 'src/b.py', "b=1\n" );
    my $r = $self->verb_call( { config => { 'aapp.commitMode' => 'microcommits' } }, 'commit', 'feat: second' );
    $self->eq_or_die( $r->{exit},                             0,          'second commit succeeds: ' . $r->{err} );
    $self->eq_or_die( AAPP::Tests::read_text('CHANGELOG.md'), $cl_before, 'CHANGELOG.md unchanged on second commit' );
    return 1;
}

sub test_reworded_declaration_replaces_the_line
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1', commit_mode => 'microcommits', changelog => 'Added: original entry' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    $self->verb_call( 'commit', 'feat: first' );

    my $text = AAPP::Tests::read_text($pf);
    $text =~ s/Added: original entry/Added: reworded entry/;
    AAPP::Tests::write_text( $pf, $text );
    $self->git_or_die( 'stage reword',  AAPP::Git::Index::stage( ['current/P1-demo.md'], { dir => '.plans' } ) );
    $self->git_or_die( 'commit reword', AAPP::Git::Index::commit( 'plan(refine): P-1 reword changelog', { dir => '.plans', hooks => 0 } ) );

    stage_code( $self, 'src/b.py', "b=1\n" );
    my $r = $self->verb_call( 'commit', 'amend', 'feat: reworded' );
    $self->eq_or_die( $r->{exit}, 0, 'amend succeeds: ' . $r->{err} );
    my $cl = AAPP::Tests::read_text('CHANGELOG.md');
    $self->true_or_die( $cl !~ /original entry/ && $cl =~ /reworded entry/, 'reworded entry replaces old line' );
    return 1;
} ## end sub test_reworded_declaration_replaces_the_line

sub test_commit_discovery_skips_plan_held_elsewhere
{
    my ($self) = @_;
    my $pf1    = seed_plan( $self, 'P1-held.md', 'P-1' );
    my $pf2    = seed_plan( $self, 'P2-free.md', 'P-2' );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P1', AAPP::Git::Worktree::worktree_add( '.workspace/P1', 'plan/P1', { base => 'HEAD' } ) );
    bind_plan( $self, 'P-1', '.workspace/P1' );

    stage_code( $self, 'src/a.py', "a=1\n" );
    my $r = $self->verb_call( 'commit', 'feat: auto discover P-2' );
    $self->eq_or_die( $r->{exit}, 0, 'auto discovery selects P-2: ' . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text($pf1), qr/\*\*Commits:\*\*\s+none/, 'held P-1 untouched' );
    $self->true_or_die( AAPP::Tests::read_text($pf2) !~ /\*\*Commits:\*\*\s+none/, 'free P-2 recorded commit' );
    return 1;
} ## end sub test_commit_discovery_skips_plan_held_elsewhere

sub test_atomic_refuses_second_commit
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1', commit_mode => 'atomic' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    $self->verb_call( 'commit', 'feat: first' );

    stage_code( $self, 'src/b.py', "b=1\n" );
    my $r = $self->verb_call( 'commit', 'feat: second' );
    $self->true_or_die( $r->{exit} != 0, 'atomic refuses second commit' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/amend/i, 'prints amend hint' );
    return 1;
}

sub test_atomic_amend_keeps_one_commit
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1', commit_mode => 'atomic' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    $self->verb_call( 'commit', 'feat: first' );
    stage_code( $self, 'src/b.py', "b=1\n" );
    my $r = $self->verb_call( 'commit', 'amend', 'feat: amended' );
    $self->eq_or_die( $r->{exit}, 0, 'atomic amend succeeds: ' . $r->{err} );
    my ($line) = ( AAPP::Tests::read_text($pf) =~ /\*\*Commits:\*\*\s*(.+)/ );
    my @shas = split( /,\s*/, $line // '' );
    $self->eq_or_die( scalar(@shas), 1, 'plan keeps exactly one commit' );
    return 1;
}

sub test_commit_stamps_modes
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    $self->verb_call( 'commit', 'feat: stamp' );
    my $text = AAPP::Tests::read_text($pf);
    $self->match_or_die( $text, qr/\*\*Commit Mode:\*\*\s+atomic/,  'Commit Mode stamped' );
    $self->match_or_die( $text, qr/\*\*Changelog Mode:\*\*\s+plan/, 'Changelog Mode stamped' );
    return 1;
}

sub test_microcommits_allows_and_switch_is_logged
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1', commit_mode => 'atomic' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    $self->verb_call( 'commit', 'feat: one' );
    stage_code( $self, 'src/b.py', "b=1\n" );
    my $r = $self->verb_call( { config => { 'aapp.commitMode' => 'microcommits' } }, 'commit', 'feat: two' );
    $self->eq_or_die( $r->{exit}, 0, 'microcommits allows second commit: ' . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text($pf), qr/microcommits/, 'switch to microcommits logged in §6' );
    return 1;
}

sub test_mini_plan_commit_refuses_empty_changelog
{
    my ($self) = @_;
    seed_plan( $self, 'fix-1.md', '#1', issue => '#1', changelog => '' );
    bind_plan( $self, '#1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my ( undef, $before ) = AAPP::Git::Refs::rev('HEAD');
    my $r = $self->verb_call( 'commit', 'fix: empty cl' );
    $self->true_or_die( $r->{exit} != 0, 'mini plan without changelog refused' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/changelog/i, 'names changelog token' );
    my ( undef, $after ) = AAPP::Git::Refs::rev('HEAD');
    $self->eq_or_die( $after, $before, 'nothing committed on empty changelog refusal' );
    return 1;
}

sub test_mini_plan_commit_writes_supplied_entry
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'fix-1.md', '#1', issue => '#1', changelog => '' );
    bind_plan( $self, '#1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my $r = $self->verb_call( 'commit', 'fix: bug', 'changelog', 'null deref' );
    $self->eq_or_die( $r->{exit}, 0, 'mini plan commit with changelog succeeds: ' . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text($pf),            qr/Fixed: null deref/,       'recorded in mini plan' );
    $self->match_or_die( AAPP::Tests::read_text('CHANGELOG.md'), qr/### Fixed\n- null deref/, 'written to CHANGELOG.md' );
    return 1;
}

sub test_mini_plan_commit_retry_after_refusal_takes_changelog
{
    my ($self) = @_;
    seed_plan( $self, 'fix-1.md', '#1', issue => '#1', changelog => '' );
    bind_plan( $self, '#1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my $bad = $self->verb_call( 'commit', 'fix: missing cl' );
    $self->true_or_die( $bad->{exit} != 0, 'first attempt refused' );

    my $ok = $self->verb_call( 'commit', 'fix: retry', 'changelog', 'retry entry' );
    $self->eq_or_die( $ok->{exit}, 0, 'retry succeeds: ' . $ok->{err} );
    my $cl      = AAPP::Tests::read_text('CHANGELOG.md');
    my $bullets =()= ( $cl =~ /^- retry entry/gm );
    $self->eq_or_die( $bullets, 1, 'exactly one retry bullet written' );
    return 1;
} ## end sub test_mini_plan_commit_retry_after_refusal_takes_changelog

sub test_mini_plan_commit_refuses_changelog_after_first_commit
{
    my ($self) = @_;
    seed_plan( $self, 'fix-1.md', '#1', issue => '#1', commit_mode => 'microcommits', changelog => 'Fixed: first' );
    bind_plan( $self, '#1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    $self->verb_call( { config => { 'aapp.commitMode' => 'microcommits' } }, 'commit', 'fix: first' );

    stage_code( $self, 'src/b.py', "b=1\n" );
    my ( undef, $before ) = AAPP::Git::Refs::rev('HEAD');
    my $r = $self->verb_call( { config => { 'aapp.commitMode' => 'microcommits' } }, 'commit', 'fix: second', 'changelog', 'extra' );
    $self->true_or_die( $r->{exit} != 0, 'changelog after first commit refused' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/aapp refine/, 'points at aapp refine' );
    my ( undef, $after ) = AAPP::Git::Refs::rev('HEAD');
    $self->eq_or_die( $after, $before, 'nothing committed after refusal' );
    return 1;
} ## end sub test_mini_plan_commit_refuses_changelog_after_first_commit

sub test_note_token_attached_in_none_mode
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my $r = $self->verb_call( { config => { 'aapp.aiAttribution' => 'none' } }, 'commit', 'feat: note none', 'note', 'why chosen' );
    $self->eq_or_die( $r->{exit}, 0, 'note in none mode succeeds: ' . $r->{err} );
    my ( undef, $cmsg ) = AAPP::Git::History::message('HEAD');
    $self->true_or_die( $cmsg !~ /AI-Agent:/, 'no trailer in none mode' );
    my $n = $self->ok_cmd( 'git', 'notes', '--ref=refs/notes/commits', 'show', 'HEAD' );
    $self->match_or_die( $n->{out}, qr/why chosen/, 'note attached to refs/notes/commits' );
    return 1;
}

sub test_note_token_attached_in_strict_mode
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my $r = $self->verb_call(
        { config => { 'aapp.aiAttribution' => 'strict' } },
        'commit', 'feat: note strict',
        'agent',  'Antigravity', 'vendor', 'Google', 'model', 'gemini-3.1-pro', 'note', 'strict why'
    );
    $self->eq_or_die( $r->{exit}, 0, 'note in strict mode succeeds: ' . $r->{err} );
    my $n = $self->ok_cmd( 'git', 'notes', '--ref=refs/notes/ai', 'show', 'HEAD' );
    $self->match_or_die( $n->{out}, qr/strict why/, 'note attached to refs/notes/ai' );
    return 1;
} ## end sub test_note_token_attached_in_strict_mode

sub test_amend_commit_for_itself
{
    my ($self) = @_;
    wire_pre_commit($self);
    my $pf = seed_plan(
        $self, 'P1-demo.md', 'P-1',
        commit_mode => 'atomic',
        amends      => "\n### Amendments\n- **R1** 2026-11-15 · P-1 · `src/extra.py` · need extra — approved (human)\n"
    );
    bind_plan( $self, 'P-1' );
    my $wg_before = $self->perl_call( { stdin => "src/extra.py\n" }, 'AAPP::Hooks::WriteGuard', 'run', 'AAPP::Hooks::WriteGuard' );
    $self->eq_or_die( $wg_before->{exit}, 0, 'write guard allows src/extra.py while R1 holds it' );
    stage_code( $self, 'src/extra.py', "e=1\n" );
    my $r = $self->verb_call( 'commit', 'feat: amend R1', 'amendment', '1' );
    $self->eq_or_die( $r->{exit}, 0, 'amendment commit passes real pre-commit: ' . $r->{err} );
    my $held = $self->ok_cmd( 'git', 'show', '--name-only', '--format=', 'HEAD' )->{out};
    $self->match_or_die( $held, qr/\bsrc\/extra\.py\b/, 'amendment commit holds src/extra.py' );
    my ( undef, $msg ) = AAPP::Git::History::message('HEAD');
    $self->match_or_die( $msg,                        qr/Amendment:\s*R1/,         'carries Amendment: R1 trailer' );
    $self->match_or_die( AAPP::Tests::read_text($pf), qr/\*\*Commits:\*\*\s+none/, 'plan Commits untouched' );
    $self->match_or_die( AAPP::Tests::read_text($pf), qr/\*\*R1\*\*.*committed/,   'R1 marked committed' );

    stage_code( $self, 'src/a.py', "a=1\n" );
    AAPP::Tests::write_text( 'CHANGELOG.md', "# Changelog\n\n## [Unreleased]\n\n### Added\n- Demo\n" );
    $self->git_or_die( 'stage cl', AAPP::Git::Index::stage( ['CHANGELOG.md'] ) );
    my $first = $self->verb_call( 'commit', 'feat: plan first' );
    $self->eq_or_die( $first->{exit}, 0, 'plan own first commit passes real pre-commit: ' . $first->{out} . $first->{err} );
    return 1;
} ## end sub test_amend_commit_for_itself

sub test_amend_commit_takes_its_file_once
{
    my ($self) = @_;
    wire_pre_commit($self);
    seed_plan( $self, 'P1-demo.md', 'P-1', amends => "\n### Amendments\n- **R1** 2026-11-15 · P-1 · `src/extra.py` · need extra — approved (human)\n" );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/extra.py', "e=1\n" );
    stage_code( $self, 'src/a.py',     "a=1\n" );
    my $bad = $self->verb_call( 'commit', 'feat: two files', 'amendment', '1' );
    $self->true_or_die( $bad->{exit} != 0, 'extra staged file refused' );
    $self->match_or_die( $bad->{out} . $bad->{err}, qr/src\/a\.py/, 'names extra file' );

    $self->ok_cmd( 'git', 'reset', '-q', 'HEAD', '--', 'src/a.py' );
    my $ok = $self->verb_call( 'commit', 'feat: R1 once', 'amendment', '1' );
    $self->eq_or_die( $ok->{exit}, 0, 'single-file R1 succeeds: ' . $ok->{err} );

    stage_code( $self, 'src/extra.py', "e=2\n" );
    my $twice = $self->verb_call( 'commit', 'feat: R1 twice', 'amendment', '1' );
    $self->true_or_die( $twice->{exit} != 0, 'second commit of same request refused' );
    my $wg = $self->perl_call( { stdin => "src/extra.py\n" }, 'AAPP::Hooks::WriteGuard', 'run', 'AAPP::Hooks::WriteGuard' );
    $self->true_or_die( $wg->{exit} != 0, 'write guard refuses src/extra.py after R1 committed' );
    return 1;
} ## end sub test_amend_commit_takes_its_file_once

sub test_amend_commit_for_another_plan_waits_for_done
{
    my ($self) = @_;
    wire_pre_commit($self);
    $self->ok_cmd( 'git', 'branch', 'feature/g10', 'HEAD' );
    my $pg = seed_plan(
        $self, 'P10-group.md', 'P-10',
        is_group => 1,
        extra    =>
            "* **Feature Branch:** feature/g10\n* **Members:** P-2\n\n## 📋 Amendments Ledger\n### Scope Requests\n- **R1** 2026-11-15 · P-2 · `src/shared.py` · for P-10 · need shared — approved (human)\n"
    );
    seed_plan( $self, 'P2-m.md', 'P-2', group => 'P-10', base => 'feature/g10', extra => "* **Worktree:** .workspace/P2 (plan/P2)\n" );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P2', AAPP::Git::Worktree::worktree_add( '.workspace/P2', 'plan/P2', { base => 'feature/g10' } ) );
    bind_plan( $self, 'P-2', '.workspace/P2' );

    my ( undef, $feat_before ) = AAPP::Git::Refs::rev('feature/g10');
    stage_code( $self, 'src/shared.py', "s=1\n", '.workspace/P2' );
    my $r = $self->in_dir( '.workspace/P2', sub { return $self->verb_call( 'commit', 'feat: R1 for group', 'amendment', '1' ); } );
    $self->eq_or_die( $r->{exit}, 0, 'group amendment commit on requester branch succeeds: ' . $r->{err} );
    my ( undef, $feat_after ) = AAPP::Git::Refs::rev('feature/g10');
    $self->eq_or_die( $feat_after, $feat_before, 'feature branch unchanged until done' );
    $self->match_or_die( AAPP::Tests::read_text($pg), qr/\*\*R1\*\*.*committed/, 'group ledger R1 marked committed' );
    return 1;
} ## end sub test_amend_commit_for_another_plan_waits_for_done

sub test_amend_land_now_lands_through_its_mini_plan
{
    my ($self) = @_;
    wire_pre_commit($self);
    $self->ok_cmd( 'git', 'branch', 'feature/g10', 'HEAD' );
    my ( undef, $feat0 ) = AAPP::Git::Refs::short('feature/g10');
    my $pg = seed_plan(
        $self, 'P10-group.md', 'P-10',
        is_group => 1,
        extra    =>
            "* **Feature Branch:** feature/g10\n* **Members:** P-2\n\n## 📋 Amendments Ledger\n### Scope Requests\n- **R1** 2026-11-15 · P-2 · `src/land.py` · land helper · for P-10 · land now — pending\n"
    );
    seed_plan( $self, 'P2-m.md', 'P-2', group => 'P-10', base => "`$feat0` (feature/g10)", extra => "* **Worktree:** .workspace/P2 (plan/P2)\n" );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P2', AAPP::Git::Worktree::worktree_add( '.workspace/P2', 'plan/P2', { base => 'feature/g10' } ) );
    bind_plan( $self, 'P-2', '.workspace/P2' );

    my $app = $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'approve', '1', 'land', 'now' );
    $self->eq_or_die( $app->{exit}, 0, 'approve land now opens mini plan: ' . $app->{err} );
    $self->true_or_die( -d '.workspace/amend-P10-R1', 'amendment mini-plan worktree exists' );

    stage_code( $self, 'src/land.py', "l=1\n", '.workspace/P2' );
    my $wrong_wt = $self->in_dir( '.workspace/P2', sub { return $self->verb_call( 'commit', 'feat: wrong wt', 'amendment', '1' ); } );
    $self->true_or_die( $wrong_wt->{exit} != 0, 'commit from requester worktree refused for land now' );
    $self->ok_cmd( 'git', '-C', '.workspace/P2', 'reset', '-q', 'HEAD', 'src/land.py' );
    unlink('.workspace/P2/src/land.py');

    stage_code( $self, 'src/land.py', "l=1\n", '.workspace/amend-P10-R1' );
    my $land = $self->in_dir( '.workspace/amend-P10-R1', sub { return $self->verb_call( 'commit', 'feat: land R1', 'amendment', '1' ); } );
    $self->eq_or_die( $land->{exit}, 0, 'land now commit in mini plan succeeds: ' . $land->{err} );
    $self->true_or_die( !-d '.workspace/amend-P10-R1',        'mini-plan worktree removed after landing' );
    $self->true_or_die( !-f '.plans/current/amend-P10-R1.md', 'mini-plan file removed after landing' );
    my $pg_txt = AAPP::Tests::read_text($pg);
    $self->match_or_die( $pg_txt, qr/\*\*R1\*\*.*closed · landed/,              'group ledger R1 closed landed' );
    $self->match_or_die( $pg_txt, qr/- \[x\] `src\/land\.py` -> R1 \(by P-2\)/, 'group plan records file -> R1 (by P-2)' );
    $self->match_or_die( $pg_txt, qr/### Amendments[\s\S]*R1/,                  'group plan records R1 under ### Amendments' );
    my ( undef, $feat_msg ) = AAPP::Git::run_git( {}, 'log', '-1', '--format=%B', 'feature/g10' );
    $self->match_or_die( $feat_msg // '', qr/Amendment:\s*R1/, 'feature/g10 commit carries Amendment: R1' );
    my ( undef, $feat_file ) = AAPP::Git::run_git( {}, 'show', 'feature/g10:src/land.py' );
    $self->match_or_die( $feat_file // '', qr/l=1/, 'feature/g10 received src/land.py' );
    $self->true_or_die( -f '.workspace/P2/src/land.py', 'P2 worktree rebased onto feature/g10 with src/land.py' );
    my ( undef, $feat_sha ) = AAPP::Git::Refs::rev('feature/g10');
    my ( undef, $p2_sha )   = AAPP::Git::Refs::rev( 'HEAD', { dir => '.workspace/P2' } );
    $self->ok_cmd( 'git', 'merge-base', '--is-ancestor', $feat_sha, $p2_sha );
    return 1;
} ## end sub test_amend_land_now_lands_through_its_mini_plan

sub test_amend_commit_for_an_archived_plan
{
    my ($self) = @_;
    wire_pre_commit($self);
    $self->ok_cmd( 'git', 'branch', 'feature/g10', 'HEAD' );
    AAPP::Tests::write_text( '.plans/done/P5-arch.md',
        "# Plan P-5: Archived\n* **Plan ID:** P-5\n* **Status:** ✅ Done\n* **Group:** P-10\n* **Commits:** none\n\n## 4. Blast Radius & System Boundaries\n### 📂 Target Files (Modifications & Additions)\n- [x] `src/old.py` -> old\n"
    );
    $self->git_or_die( 'stage arch',  AAPP::Git::Index::stage( ['done/P5-arch.md'], { dir => '.plans' } ) );
    $self->git_or_die( 'commit arch', AAPP::Git::Index::commit( 'plan(done): P-5', { dir => '.plans', hooks => 0 } ) );

    my $pg = seed_plan(
        $self, 'P10-group.md', 'P-10',
        is_group => 1,
        extra    => "* **Feature Branch:** feature/g10\n* **Members:** P-2, P-5\n\n## 📋 Amendments Ledger\n### Scope Requests\n"
            . "- **R3** 2026-11-15 · P-2 · `src/g.py` · need g · for P-10 — approved (human)\n"
            . "- **R5** 2026-11-15 · P-2 · `src/arch.py` · need arch · for P-5 — approved (human)\n"
    );
    seed_plan( $self, 'P2-m.md', 'P-2', group => 'P-10', base => 'feature/g10', extra => "* **Worktree:** .workspace/P2 (plan/P2)\n" );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P2', AAPP::Git::Worktree::worktree_add( '.workspace/P2', 'plan/P2', { base => 'feature/g10' } ) );
    bind_plan( $self, 'P-2', '.workspace/P2' );

    stage_code( $self, 'src/a.py', "a=1\n", '.workspace/P2' );
    my $cm = $self->in_dir( '.workspace/P2', sub { return $self->verb_call( 'commit', 'feat: P2 main' ); } );
    $self->eq_or_die( $cm->{exit}, 0, 'P2 main commit succeeds: ' . $cm->{err} );
    stage_code( $self, 'src/g.py', "g=1\n", '.workspace/P2' );
    my $c3 = $self->in_dir( '.workspace/P2', sub { return $self->verb_call( 'commit', 'feat: R3', 'amendment', '3' ); } );
    $self->eq_or_die( $c3->{exit}, 0, 'R3 commit succeeds: ' . $c3->{err} );
    stage_code( $self, 'src/arch.py', "ar=1\n", '.workspace/P2' );
    my $c5 = $self->in_dir( '.workspace/P2', sub { return $self->verb_call( 'commit', 'feat: R5', 'amendment', '5' ); } );
    $self->eq_or_die( $c5->{exit}, 0, 'R5 commit succeeds: ' . $c5->{err} );

    my $done = $self->verb_call( 'plan', 'done', 'P-2' );
    $self->eq_or_die( $done->{exit}, 0, 'done P-2 lands amendments: ' . $done->{err} );
    my $p5_txt = AAPP::Tests::read_text('.plans/done/P5-arch.md');
    my $pg_txt = AAPP::Tests::read_text($pg);
    my $p2_txt = AAPP::Tests::read_text('.plans/done/P2-m.md');
    $self->match_or_die( $p5_txt, qr/\*\*Status:\*\*\s+✅ Done/,    'archived plan stays Done' );
    $self->match_or_die( $p5_txt, qr/### Amendments[\s\S]*R5/,     'R5 recorded in archived owner P5-arch.md' );
    $self->match_or_die( $pg_txt, qr/\*\*R3\*\*.*closed · landed/, 'R3 closed landed' );
    $self->match_or_die( $pg_txt, qr/\*\*R5\*\*.*closed · landed/, 'R5 closed landed' );
    $self->match_or_die( $pg_txt, qr/### Amendments[\s\S]*R3/,     'R3 recorded in group owner P10-group.md' );
    $self->match_or_die( $p2_txt, qr/\*\*Status:\*\*\s+✅ Done/,    'member P2 archived' );
    return 1;
} ## end sub test_amend_commit_for_an_archived_plan

sub test_amend_group_done_refuses_open_requests
{
    my ($self) = @_;
    wire_pre_commit($self);
    $self->ok_cmd( 'git', 'branch', 'feature/g10', 'HEAD' );
    my $pg = seed_plan(
        $self, 'P10-group.md', 'P-10',
        is_group => 1,
        base     => 'main',
        commits  => '`abc1234` (feature/g10)',
        extra    =>
            "* **Feature Branch:** feature/g10\n* **Members:** P-2\n\n## 📋 Amendments Ledger\n### Scope Requests\n- **R1** 2026-11-15 · P-2 · `src/open.py` · still open — pending\n"
    );
    seed_plan( $self, 'P2-m.md', 'P-2', group => 'P-10', base => 'feature/g10', extra => "* **Worktree:** .workspace/P2 (plan/P2)\n" );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P2', AAPP::Git::Worktree::worktree_add( '.workspace/P2', 'plan/P2', { base => 'feature/g10' } ) );
    bind_plan( $self, 'P-2', '.workspace/P2' );

    my $r = $self->verb_call( 'plan', 'done', 'P-10' );
    $self->true_or_die( $r->{exit} != 0, 'group done refuses open request' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/R1/, 'lists open request R1' );

    stage_code( $self, 'src/a.py', "a=1\n", '.workspace/P2' );
    my $c2 = $self->in_dir( '.workspace/P2', sub { return $self->verb_call( 'commit', 'feat: P2 main' ); } );
    $self->eq_or_die( $c2->{exit}, 0, 'P2 commit succeeds: ' . $c2->{err} );
    my $d2 = $self->verb_call( 'plan', 'done', 'P-2' );
    $self->eq_or_die( $d2->{exit}, 0, 'member P2 done succeeds: ' . $d2->{err} );
    $self->match_or_die( AAPP::Tests::read_text($pg), qr/\*\*R1\*\*.*closed · withdrawn/, 'member done withdraws its pending request R1' );
    return 1;
} ## end sub test_amend_group_done_refuses_open_requests

AAPP::Tests::run_file(__FILE__) unless caller;
