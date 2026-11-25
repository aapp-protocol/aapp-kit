package AAPP::T::Verb::Commit;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc::Plan ();
use AAPP::Tests     ();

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
    my $cl           = exists $opt{changelog} ? $opt{changelog} : 'Added: demo feature';
    my @radius       = ( $AAPP::Doc::Plan::TARGETS_HEADING, map { AAPP::Doc::Plan::target_render( { path => $_, why => 'demo' } ) } 'src/a.py', 'src/b.py' );
    push @radius, '', '### Amendments', map { request($_) } @{ $opt{amends} } if $opt{amends};
    my $body = AAPP::Tests::plan_fixture(
        "$title_prefix $id: Demo",
        [   Created                    => '2026-11-15',
            'Last Refined'             => '2026-11-15',
            ( $opt{is_group} ? () : ( 'Target Issue / Milestone' => $issue ) ),
            'Plan ID'        => $id,
            Changelog        => $cl,
            'Commit Mode'    => $cm,
            'Changelog Mode' => $clm,
            Status           => $status,
            Base             => $opt{base} || 'none',
            ( $opt{group} ? ( Group => $opt{group} ) : () ),
            Commits => $opt{commits} // 'none',
            @{ $opt{fields} // [] },
        ],
        ( $opt{is_group} ? () : [ '<!-- AAPP-PROTOCOL:START v0.9.0 -->', '<!-- AAPP-PROTOCOL:END -->' ] ),
        [ 'Technical Blueprint', 'Demo.' ],
        [ 'Blast Radius', @radius ],
        ( $opt{requests} ? [ '## 📋 Amendments Ledger', '### Scope Requests', map { request($_) } @{ $opt{requests} } ] : () ),
        [ 'Change Log', AAPP::Tests::field_line( '2026-11-15', 'Started.' ) ],
    );
    AAPP::Tests::plan_write( ".plans/current/$file", $body );
    $self->git_or_die( 'stage plan',  AAPP::Git::Index::stage( ["current/$file"], { dir => '.plans' } ) );
    $self->git_or_die( 'commit plan', AAPP::Git::Index::commit( "plan(start): $id", { dir => '.plans', hooks => 0 } ) );
    return ".plans/current/$file";
} ## end sub seed_plan

# Usage     : my @commits = commits_of($file)
# Purpose   : A plan's Commits entries, through AAPP::Doc::Plan (none when the field says none).
# Returns   : The { sha, branch, quoted } hashes.
sub commits_of { my ($file) = @_; return AAPP::Doc::Plan::commits_parse( AAPP::Tests::plan_value( $file, 'Commits' ) // '' ); }

# Usage     : my $state = req_state($file, 1)
# Purpose   : The state of request R<n> in a plan, through its parser.
# Returns   : The state; '' when the plan has no such request.
sub req_state { my ( $file, $n ) = @_; my ($r) = grep { $_->{n} == $n } AAPP::Tests::plan_entries( $file, 'request' ); return $r ? $r->{state} : ''; }

# Usage     : my @n = owner_records($file)
# Purpose   : The request numbers an owner plan records as landed under its '### Amendments'.
# Returns   : The numbers.
sub owner_records { my ($file) = @_; return map { $_->{n} } grep {defined} map { AAPP::Doc::Plan::owner_record_parse($_) } split( /\n/, AAPP::Tests::plan_text($file) ); }

# Usage     : my $line = request([ 1, 'P-2', 'src/x.py', 'need x', 'approved (human)', 'P-10' ])
# Purpose   : An amendment request line, rendered by AAPP::Doc::Plan (dated 2026-11-15; land now when a
#             seventh element is true).
# Returns   : The line.
sub request
{
    my ($r) = @_;
    my ( $n, $requester, $path, $summary, $state, $owner, $land ) = @{$r};
    return AAPP::Doc::Plan::request_render(
        { n => $n, date => '2026-11-15', requester => $requester, path => $path, heading => '', summary => $summary, state => $state, owner => $owner // $requester, land_now => $land ? 1 : 0 } );
}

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

sub test_records_sha
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );

    my $r = $self->verb_call( 'commit', 'feat: add a.py' );
    $self->eq_or_die( $r->{exit}, 0, 'commit succeeds: ' . $r->{err} );
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Commits' ), "`$sha`", 'SHA recorded in header, no branch' );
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

sub test_commit_refuses_dirty_plan_first
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my $text = AAPP::Tests::plan_text($pf) . "* **2026-11-23:** a note by hand.\n";
    AAPP::Tests::plan_hand_edit( $pf, $text );
    my ( undef, $before ) = AAPP::Git::Refs::rev('HEAD');
    my $r = $self->verb_call( 'commit', 'feat: add a.py' );
    $self->true_or_die( $r->{exit} != 0, 'refused', $r->{err} );
    $self->true_or_die( index( $r->{out} . $r->{err}, "P1-demo.md has uncommitted edits; commit them with 'aapp plan commit P-1" ) >= 0, 'naming aapp plan commit', $r->{out} . $r->{err} );
    my ( undef, $after ) = AAPP::Git::Refs::rev('HEAD');
    $self->eq_or_die( $after, $before, 'no code commit made' );
    $self->eq_or_die( AAPP::Tests::plan_text($pf), $text, 'the plan as it was' );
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
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    $self->true_or_die( ( grep { $_->{sha} eq $sha } commits_of($pf) ), 'recorded by its SHA' );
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
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Commits' ), 'none', 'header unchanged' );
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
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Commits' ), 'none', 'header unchanged' );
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
    my %sha = map { ( $_->{sha} => 1 ) } commits_of($pf);
    $self->true_or_die( !$sha{$old} && $sha{$new}, 'old SHA replaced by new SHA' );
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

    $self->true_or_die( scalar( my @c1 = commits_of($pf1) ), 'P-1 recorded' );
    $self->true_or_die( scalar( my @c2 = commits_of($pf2) ), 'P-2 recorded' );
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
    $self->true_or_die( ( grep { $_->{sha} eq $short && $_->{branch} ne '' } commits_of($pf) ), 'adopted SHA and branch recorded' );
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
    $self->eq_or_die( scalar( grep { $_->{sha} eq $sha } commits_of($pf) ), 1, 'SHA not duplicated' );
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

    AAPP::Tests::plan_set( $pf, Changelog => 'Added: reworded entry' );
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
    $self->eq_or_die( AAPP::Tests::plan_value( $pf1, 'Commits' ), 'none', 'held P-1 untouched' );
    $self->true_or_die( scalar( my @c2 = commits_of($pf2) ), 'free P-2 recorded commit' );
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
    my @shas = commits_of($pf);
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
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Commit Mode' ),    'atomic', 'Commit Mode stamped' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Changelog Mode' ), 'plan',   'Changelog Mode stamped' );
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
    my @log = AAPP::Doc::Plan->plan_read($pf)->section_lines('Change Log');
    $self->true_or_die( ( grep { index( $_, 'microcommits' ) >= 0 } @log ), 'switch to microcommits logged in §6' );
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
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Changelog' ), 'Fixed: null deref', 'recorded in mini plan' );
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
    $self->match_or_die( $r->{out} . $r->{err}, qr/aapp plan commit/, 'points at aapp plan commit' );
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
        amends      => [ [ 1, 'P-1', 'src/extra.py', 'need extra', 'approved (human)' ] ]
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
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Commits' ), 'none', 'plan Commits untouched' );
    $self->match_or_die( req_state( $pf, 1 ), qr/committed/, 'R1 marked committed' );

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
    seed_plan( $self, 'P1-demo.md', 'P-1', amends => [ [ 1, 'P-1', 'src/extra.py', 'need extra', 'approved (human)' ] ] );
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
        fields   => [ 'Feature Branch' => 'feature/g10', Members => 'P-2' ],
        requests => [ [ 1, 'P-2', 'src/shared.py', 'for P-10 · need shared', 'approved (human)' ] ]
    );
    seed_plan( $self, 'P2-m.md', 'P-2', group => 'P-10', base => 'feature/g10', fields => [ Worktree => '.workspace/P2 (plan/P2)' ] );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P2', AAPP::Git::Worktree::worktree_add( '.workspace/P2', 'plan/P2', { base => 'feature/g10' } ) );
    bind_plan( $self, 'P-2', '.workspace/P2' );

    my ( undef, $feat_before ) = AAPP::Git::Refs::rev('feature/g10');
    stage_code( $self, 'src/shared.py', "s=1\n", '.workspace/P2' );
    my $r = $self->in_dir( '.workspace/P2', sub { return $self->verb_call( 'commit', 'feat: R1 for group', 'amendment', '1' ); } );
    $self->eq_or_die( $r->{exit}, 0, 'group amendment commit on requester branch succeeds: ' . $r->{err} );
    my ( undef, $feat_after ) = AAPP::Git::Refs::rev('feature/g10');
    $self->eq_or_die( $feat_after, $feat_before, 'feature branch unchanged until done' );
    $self->match_or_die( req_state( $pg, 1 ), qr/committed/, 'group ledger R1 marked committed' );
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
        fields   => [ 'Feature Branch' => 'feature/g10', Members => 'P-2' ],
        requests => [ [ 1, 'P-2', 'src/land.py', 'land helper', 'pending', 'P-10', 1 ] ]
    );
    seed_plan( $self, 'P2-m.md', 'P-2', group => 'P-10', base => "`$feat0` (feature/g10)", fields => [ Worktree => '.workspace/P2 (plan/P2)' ] );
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
    $self->match_or_die( req_state( $pg, 1 ), qr/^closed · landed/, 'group ledger R1 closed landed' );
    $self->true_or_die( index( AAPP::Tests::plan_text($pg), AAPP::Doc::Plan::target_render( { done => 1, path => 'src/land.py', why => 'R1 (by P-2)' } ) ) >= 0, 'group plan records file -> R1 (by P-2)' );
    $self->true_or_die( ( grep { $_ == 1 } owner_records($pg) ), 'group plan records R1 under ### Amendments' );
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
    AAPP::Tests::plan_write(
        '.plans/done/P5-arch.md',
        AAPP::Tests::plan_fixture(
            'Plan P-5: Archived',
            [ 'Plan ID' => 'P-5', Status => '✅ Done', Group => 'P-10', Commits => 'none' ],
            [ 'Blast Radius', $AAPP::Doc::Plan::TARGETS_HEADING, AAPP::Doc::Plan::target_render( { done => 1, path => 'src/old.py', why => 'old' } ) ]
        )
    );
    $self->git_or_die( 'stage arch',  AAPP::Git::Index::stage( ['done/P5-arch.md'], { dir => '.plans' } ) );
    $self->git_or_die( 'commit arch', AAPP::Git::Index::commit( 'plan(done): P-5', { dir => '.plans', hooks => 0 } ) );

    my $pg = seed_plan(
        $self, 'P10-group.md', 'P-10',
        is_group => 1,
        fields   => [ 'Feature Branch' => 'feature/g10', Members => 'P-2, P-5' ],
        requests => [ [ 3, 'P-2', 'src/g.py', 'need g', 'approved (human)', 'P-10' ], [ 5, 'P-2', 'src/arch.py', 'need arch', 'approved (human)', 'P-5' ] ]
    );
    seed_plan( $self, 'P2-m.md', 'P-2', group => 'P-10', base => 'feature/g10', fields => [ Worktree => '.workspace/P2 (plan/P2)' ] );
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

    my $done = $self->verb_call( 'plan', 'done', 'P-2', 'no-integrate' );
    $self->eq_or_die( $done->{exit}, 0, 'done P-2 lands amendments: ' . $done->{err} );
    $self->eq_or_die( AAPP::Tests::plan_value( '.plans/done/P5-arch.md', 'Status' ), '✅ Done', 'archived plan stays Done' );
    $self->true_or_die( ( grep { $_ == 5 } owner_records('.plans/done/P5-arch.md') ), 'R5 recorded in archived owner P5-arch.md' );
    $self->match_or_die( req_state( $pg, 3 ), qr/^closed · landed/, 'R3 closed landed' );
    $self->match_or_die( req_state( $pg, 5 ), qr/^closed · landed/, 'R5 closed landed' );
    $self->true_or_die( ( grep { $_ == 3 } owner_records($pg) ), 'R3 recorded in group owner P10-group.md' );
    $self->eq_or_die( AAPP::Tests::plan_value( '.plans/done/P2-m.md', 'Status' ), '✅ Done', 'member P2 archived' );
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
        fields   => [ 'Feature Branch' => 'feature/g10', Members => 'P-2' ],
        requests => [ [ 1, 'P-2', 'src/open.py', 'still open', 'pending' ] ]
    );
    seed_plan( $self, 'P2-m.md', 'P-2', group => 'P-10', base => 'feature/g10', fields => [ Worktree => '.workspace/P2 (plan/P2)' ] );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P2', AAPP::Git::Worktree::worktree_add( '.workspace/P2', 'plan/P2', { base => 'feature/g10' } ) );
    bind_plan( $self, 'P-2', '.workspace/P2' );

    my $r = $self->verb_call( 'plan', 'done', 'P-10' );
    $self->true_or_die( $r->{exit} != 0, 'group done refuses open request' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/R1/, 'lists open request R1' );

    stage_code( $self, 'src/a.py', "a=1\n", '.workspace/P2' );
    my $c2 = $self->in_dir( '.workspace/P2', sub { return $self->verb_call( 'commit', 'feat: P2 main' ); } );
    $self->eq_or_die( $c2->{exit}, 0, 'P2 commit succeeds: ' . $c2->{err} );
    my $d2 = $self->verb_call( 'plan', 'done', 'P-2', 'no-integrate' );
    $self->eq_or_die( $d2->{exit}, 0, 'member P2 done succeeds: ' . $d2->{err} );
    $self->match_or_die( req_state( $pg, 1 ), qr/^closed · withdrawn/, 'member done withdraws its pending request R1' );
    return 1;
} ## end sub test_amend_group_done_refuses_open_requests

sub test_record_replaces_commits
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1', commits => '`deadbeef` (main)' );
    bind_plan( $self, 'P-1' );
    File::Path::make_path('src');
    my $s1 = $self->commit_in( '.', 'src/a.py', "a=1\n", 'first' );
    my $s2 = $self->commit_in( '.', 'src/b.py', "b=1\n", 'second' );
    my ( undef, $sh1 ) = AAPP::Git::Refs::short($s1);
    my ( undef, $sh2 ) = AAPP::Git::Refs::short($s2);

    $self->true_or_die( $self->verb_call( 'commit', 'record' )->{exit} != 0, 'record without args refuses' );
    $self->true_or_die( $self->verb_call( 'commit', 'record', 'badbeef' )->{exit} != 0, 'record with unknown SHA refuses' );
    $self->true_or_die( $self->verb_call( 'commit', 'record', 'none', $sh1 )->{exit} != 0, 'record none with SHA refuses' );

    my $r = $self->verb_call( 'commit', 'record', $sh1, $sh2, $sh1 );
    $self->eq_or_die( $r->{exit}, 0, 'record succeeds: ' . $r->{err} );
    $self->true_or_die( index( $r->{out} . $r->{err}, 'Adopt Warning' ) < 0, 'record prints no adopt warning', $r->{out} . $r->{err} );
    my @got = map { $_->{sha} } commits_of($pf);
    $self->eq_or_die( join( ',', @got ), "$sh1,$sh2", 'record replaces stale SHA and deduplicates' );

    my $rn = $self->verb_call( 'commit', 'record', 'none' );
    $self->eq_or_die( $rn->{exit}, 0, 'record none succeeds: ' . $rn->{err} );
    my @cleared = commits_of($pf);
    $self->eq_or_die( scalar(@cleared), 0, 'record none clears recorded commits' );
    return 1;
}

sub test_land_now_runs_pre_done_gate
{
    my ($self) = @_;
    wire_pre_commit($self);
    $self->ok_cmd( 'git', 'branch', 'feature/g10', 'HEAD' );
    my ( undef, $feat0 ) = AAPP::Git::Refs::short('feature/g10');
    my $pg = seed_plan(
        $self, 'P10-group.md', 'P-10',
        is_group => 1,
        fields   => [ 'Feature Branch' => 'feature/g10', Members => 'P-2' ],
        requests => [ [ 1, 'P-2', 'src/shared.py', 'update shared', 'pending', 'P-10', 1 ] ]
    );
    seed_plan( $self, 'P2-m.md', 'P-2', group => 'P-10', base => "`$feat0` (feature/g10)", fields => [ Worktree => '.workspace/P2 (plan/P2)' ] );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P2', AAPP::Git::Worktree::worktree_add( '.workspace/P2', 'plan/P2', { base => 'feature/g10' } ) );
    bind_plan( $self, 'P-2', '.workspace/P2' );
    $self->eq_or_die( $self->verb_call( 'plan', 'amend', 'group', 'P-10', 'approve', '1', 'land', 'now' )->{exit}, 0, 'approve land now opens mini plan' );

    my $cap  = Cwd::getcwd() . '/.git/predone-amend.json';
    my $veto = Cwd::getcwd() . '/.git/predone-amend-veto';
    File::Path::make_path('.agents/hooks');
    AAPP::Tests::write_text( '.agents/hooks/amend-gate.sh', "#!/usr/bin/env bash\ncat > '$cap'\n[ ! -f '$veto' ]\n" );
    chmod( 0755, '.agents/hooks/amend-gate.sh' );
    my $hh = $self->verb_call( 'hook-hash', '.agents/hooks/amend-gate.sh', 'pre-done', '10', 'gate' );
    AAPP::Tests::write_text( '.agents/skills/aapp-hooks/registry.tsv', $hh->{out} );

    my $fb_before = $self->ok_cmd( 'git', 'rev-parse', 'feature/g10' )->{out} =~ s/\s+\z//r;
    AAPP::Tests::write_text( $veto, '1' );
    stage_code( $self, 'src/shared.py', "x=1\n", '.workspace/amend-P10-R1' );
    my $r1 = $self->in_dir( '.workspace/amend-P10-R1', sub { return $self->verb_call( 'commit', 'fix shared', 'amendment', '1' ); } );
    $self->true_or_die( $r1->{exit} != 0, 'pre-done veto blocks land-now commit landing' );
    my $payload = AAPP::Tests::read_text($cap);
    $self->match_or_die( $payload, qr/"type":\s*"amendment"/, 'pre-done payload carries type amendment' );
    $self->match_or_die( $payload, qr/"files":\s*\[[^\]]*"src\/shared\.py"/, 'pre-done payload carries changed file' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'rev-parse', 'feature/g10' )->{out} =~ s/\s+\z//r, $fb_before, 'feature branch untouched on veto' );

    unlink($veto);
    my $r2 = $self->in_dir( '.workspace/amend-P10-R1', sub { return $self->verb_call( 'commit', 'amend' ); } );
    $self->eq_or_die( $r2->{exit}, 0, 'amend retry lands when pre-done passes: ' . $r2->{err} );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
