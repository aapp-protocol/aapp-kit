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
    my @radius       = ( $AAPP::Doc::Targets::TARGETS_HEADING, map { AAPP::Doc::Targets::target_render( { path => $_, why => 'demo' } ) } 'src/a.py', 'src/b.py' );
    push @radius, '', '### Amendments', map { request($_) } @{ $opt{amends} } if $opt{amends};
    my $mini         = substr( $id, 0, 1 ) eq '#' ? 'miniplan' : index( $id, 'amend-' ) == 0 ? 'amendment' : '';
    my $title        = $mini eq 'miniplan' ? "🩹 Issue Fix $id" : $mini eq 'amendment' ? "🧩 Amendment $id: Demo" : "$title_prefix $id: Demo";
    my $body = AAPP::Tests::plan_fixture(
        $title,
        [   ( $mini ? () : ( Created => '2026-11-15', 'Last Refined' => '2026-11-15' ) ),
            ( $opt{is_group} || $mini eq 'amendment' ? () : ( 'Target Issue' => $issue ) ),
            'Plan ID' => $id,
            ( $mini eq 'amendment' ? ( Amendment => 'R1 of P-10' ) : ( Changelog => $cl ) ),
            ( $mini ? () : ( 'Commit Mode' => $cm, 'Changelog Mode' => $clm ) ),
            Status => $status,
            Base   => $opt{base} || 'none',
            ( $opt{group} ? ( Group => $opt{group} ) : () ),
            Commits => $opt{commits} // 'none',
            @{ $opt{fields} // [] },
        ],
        ( $opt{is_group} || $mini ? () : [ '<!-- AAPP-PROTOCOL:START v0.9.0 -->', '<!-- AAPP-PROTOCOL:END -->' ] ),
        [ 'Technical Blueprint', 'Demo.' ],
        ( $opt{steps} ? [ 'Implementation Steps', @{ $opt{steps} } ] : () ),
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
sub commits_of { my ($file) = @_; return AAPP::Doc::Head::commits_parse( AAPP::Tests::plan_value( $file, 'Commits' ) // '' ); }

# Usage     : my $state = req_state($file, 1)
# Purpose   : The state of request R<n> in a plan, through its parser.
# Returns   : The state; '' when the plan has no such request.
sub req_state { my ( $file, $n ) = @_; my ($r) = grep { $_->{n} == $n } AAPP::Tests::plan_entries( $file, 'request' ); return $r ? $r->{state} : ''; }

# Usage     : my @n = owner_records($file)
# Purpose   : The request numbers an owner plan records as landed under its '### Amendments'.
# Returns   : The numbers.
sub owner_records { my ($file) = @_; return map { $_->{n} } grep {defined} map { AAPP::Doc::Ledger::owner_record_parse($_) } split( /\n/, AAPP::Tests::plan_text($file) ); }

# Usage     : my $line = request([ 1, 'P-2', 'src/x.py', 'need x', 'approved (human)', 1 ])
# Purpose   : An amendment request line, rendered by AAPP::Doc::Plan (dated 2026-11-15; land now when a
#             sixth element is true).
# Returns   : The line.
sub request
{
    my ($r) = @_;
    my ( $n, $requester, $path, $summary, $state, $land ) = @{$r};
    return AAPP::Doc::Ledger::request_render(
        { n => $n, date => '2026-11-15', requester => $requester, path => $path, heading => '', summary => $summary, state => $state, land_now => $land ? 1 : 0 } );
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
    my $r = $self->verb_call( 'commit', 'amend', 'msg', 'feat: v2' );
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
        'commit', 'agent', 'Antigravity', 'vendor', 'Google', 'model', 'gemini-3.1-pro', 'feat: strict' );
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
        'commit', 'agent', 'Antigravity', 'vendor', 'Google', 'model', 'gemini-3.1-pro', 'feat: noted' );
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
    my $r = $self->verb_call( 'commit', 'amend', 'msg', 'feat: reworded' );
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
    my $r = $self->verb_call( 'commit', 'amend', 'msg', 'feat: amended' );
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
    my $r = $self->verb_call( 'commit', 'changelog', 'null deref', 'fix: bug' );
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

    my $ok = $self->verb_call( 'commit', 'changelog', 'retry entry', 'fix: retry' );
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
    my $r = $self->verb_call( { config => { 'aapp.commitMode' => 'microcommits' } }, 'commit', 'changelog', 'extra', 'fix: second' );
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
    my $r = $self->verb_call( { config => { 'aapp.aiAttribution' => 'none' } }, 'commit', 'note', 'why chosen', 'feat: note none' );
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
        'commit', 'note', 'strict why', 'agent', 'Antigravity', 'vendor', 'Google', 'model', 'gemini-3.1-pro', 'feat: note strict'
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
    my $r = $self->verb_call( 'commit', 'request', '1', 'feat: amend R1' );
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

sub test_commit_turns_atomic_plan_implemented
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode', 'atomic' );
    my $status = sub { return AAPP::Tests::text_value( $self->ok_cmd( 'git', '-C', '.plans', 'show', "HEAD:current/$_[0]" )->{out}, 'Status' ) // ''; };
    seed_plan( $self, 'P1-demo.md', 'P-1', steps => ['- [x] Task 1.1: a step.'] );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my $r = $self->verb_call( 'commit', 'feat: add a.py' );
    $self->eq_or_die( $r->{exit}, 0, 'every task ticked, no commit yet: the plan is still in development and commits: ' . $r->{err} );
    $self->eq_or_die( $status->('P1-demo.md'), '🏁 Implemented', 'its plan(record) commit carries Implemented' );
    $self->match_or_die( $r->{out}, qr/P-1 is now 🏁 Implemented\./, 'the message names it' );
    my ($ev) = grep { $_->{command} eq 'plan' && $_->{event} eq 'implemented' } @{ $r->{events} };
    $self->eq_or_die( ( $ev // {} )->{data}{trigger} // '', 'commit', 'plan.implemented with trigger commit' );
    return 1;
}

sub test_adopt_turns_atomic_plan_implemented
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode', 'atomic' );
    seed_plan( $self, 'P1-demo.md', 'P-1', steps => ['- [x] Task 1.1: a step.'] );
    bind_plan( $self, 'P-1' );
    File::Path::make_path('src');
    my $sha = $self->commit_in( '.', 'src/a.py', "a=1\n", 'raw commit' );
    my $r   = $self->verb_call( 'commit', 'adopt', $sha );
    $self->eq_or_die( $r->{exit}, 0, 'adopt succeeds: ' . $r->{err} );
    my $status = AAPP::Tests::text_value( $self->ok_cmd( 'git', '-C', '.plans', 'show', 'HEAD:current/P1-demo.md' )->{out}, 'Status' ) // '';
    $self->eq_or_die( $status, '🏁 Implemented', 'its plan(record) commit carries Implemented' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/P-1 is now 🏁 Implemented\./, 'the message names it' );
    return 1;
}

sub test_implemented_plan_commits_no_code
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1', status => '🏁 Implemented', amends => [ [ 1, 'P-1', 'src/extra.py', 'need extra', 'approved (human)' ] ] );
    bind_plan( $self, 'P-1' );
    my ( undef, $before ) = AAPP::Git::Refs::rev('HEAD');
    stage_code( $self, 'src/a.py', "a=1\n" );
    my $r = $self->verb_call( 'commit', 'feat: after the last tick' );
    $self->eq_or_die( $r->{exit}, 1, 'a code commit of an implemented plan is refused' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/is 🏁 Implemented: it writes and commits no code\. Untick a §3 task \(aapp plan commit\) or flag a review finding/, 'naming the way back' );
    $self->ok_cmd( 'git', 'reset', '-q' );
    stage_code( $self, 'src/extra.py', "e=1\n" );
    my $q = $self->verb_call( 'commit', 'request', '1', 'feat: amend R1' );
    $self->eq_or_die( $q->{exit}, 1, 'an amendment commit is refused too' );
    $self->match_or_die( $q->{out} . $q->{err}, qr/it writes and commits no code/, 'with the same reason' );
    my ( undef, $after ) = AAPP::Git::Refs::rev('HEAD');
    $self->eq_or_die( $after, $before, 'nothing committed' );
    return 1;
}

sub test_amend_commit_takes_its_file_once
{
    my ($self) = @_;
    wire_pre_commit($self);
    seed_plan( $self, 'P1-demo.md', 'P-1', amends => [ [ 1, 'P-1', 'src/extra.py', 'need extra', 'approved (human)' ] ] );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/extra.py', "e=1\n" );
    stage_code( $self, 'src/a.py',     "a=1\n" );
    my $bad = $self->verb_call( 'commit', 'request', '1', 'feat: two files' );
    $self->true_or_die( $bad->{exit} != 0, 'extra staged file refused' );
    $self->match_or_die( $bad->{out} . $bad->{err}, qr/src\/a\.py/, 'names extra file' );

    $self->ok_cmd( 'git', 'reset', '-q', 'HEAD', '--', 'src/a.py' );
    my $ok = $self->verb_call( 'commit', 'request', '1', 'feat: R1 once' );
    $self->eq_or_die( $ok->{exit}, 0, 'single-file R1 succeeds: ' . $ok->{err} );

    stage_code( $self, 'src/extra.py', "e=2\n" );
    my $twice = $self->verb_call( 'commit', 'request', '1', 'feat: R1 twice' );
    $self->true_or_die( $twice->{exit} != 0, 'second commit of same request refused' );
    my $wg = $self->perl_call( { stdin => "src/extra.py\n" }, 'AAPP::Hooks::WriteGuard', 'run', 'AAPP::Hooks::WriteGuard' );
    $self->true_or_die( $wg->{exit} != 0, 'write guard refuses src/extra.py after R1 committed' );
    return 1;
} ## end sub test_amend_commit_takes_its_file_once

sub test_request_file_commits_alone
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1', amends => [ [ 1, 'P-1', 'src/extra.py', 'need extra', 'approved (human)' ] ] );
    bind_plan( $self, 'P-1' );
    stage_code( $self, $_, "x=1\n" ) for qw(src/extra.py src/a.py);
    my $try = sub { my $r = $self->verb_call( 'commit', @_ ); return "$r->{exit} $r->{out}$r->{err}"; };
    $self->match_or_die( $try->('feat: both'), qr/^1 .*`src\/extra\.py`.*aapp commit request/s, 'a plain commit refuses the file' );
    $self->ok_cmd( 'git', 'reset', '-q', 'HEAD', '--', 'src/a.py' );
    $self->match_or_die( $try->( 'request', '1', 'feat: R1' ), qr/^0 /, 'its own commit takes it' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    $self->match_or_die( $try->('amend'), qr/^1 .*R1's/s, 'amend leaves that commit alone' );
    return 1;
}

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
        requests => [ [ 1, 'P-2', 'src/land.py', 'land helper', 'pending', 1 ] ]
    );
    seed_plan( $self, 'P2-m.md', 'P-2', group => 'P-10', base => "`$feat0` (feature/g10)", fields => [ Worktree => '.workspace/P2 (plan/P2)' ] );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P2', AAPP::Git::Worktree::worktree_add( '.workspace/P2', 'plan/P2', { base => 'feature/g10' } ) );
    bind_plan( $self, 'P-2', '.workspace/P2' );

    my $app = $self->verb_call( 'amend', 'approve', 'P-10', '1', 'land-now' );
    $self->eq_or_die( $app->{exit}, 0, 'approve land-now opens mini plan: ' . $app->{out} . $app->{err} );
    $self->true_or_die( -d '.workspace/amend-P10-R1', 'amendment mini-plan worktree exists' );

    stage_code( $self, 'src/land.py', "l=1\n", '.workspace/P2' );
    my $wrong_wt = $self->in_dir( '.workspace/P2', sub { return $self->verb_call( 'commit', 'request', '1', 'feat: wrong wt' ); } );
    $self->true_or_die( $wrong_wt->{exit} != 0, 'commit from requester worktree refused for land now' );
    $self->ok_cmd( 'git', '-C', '.workspace/P2', 'reset', '-q', 'HEAD', 'src/land.py' );
    unlink('.workspace/P2/src/land.py');

    stage_code( $self, 'src/land.py', "l=1\n", '.workspace/amend-P10-R1' );
    my $land = $self->in_dir( '.workspace/amend-P10-R1', sub { return $self->verb_call( 'commit', 'request', '1', 'feat: land R1' ); } );
    $self->eq_or_die( $land->{exit}, 0, 'land now commit in mini plan succeeds: ' . $land->{err} );
    $self->true_or_die( !-d '.workspace/amend-P10-R1',        'mini-plan worktree removed after landing' );
    $self->true_or_die( !-f '.plans/current/amend-P10-R1.md', 'mini-plan file removed after landing' );
    $self->match_or_die( req_state( $pg, 1 ), qr/^closed · landed/, 'group ledger R1 closed landed' );
    my $p2 = '.plans/current/P2-m.md';
    $self->true_or_die( index( AAPP::Tests::plan_text($p2), AAPP::Doc::Targets::target_render( { done => 1, path => 'src/land.py', why => 'R1 (by P-2)' } ) ) >= 0, 'its requester records file -> R1 (by P-2)' );
    $self->true_or_die( ( grep { $_ == 1 } owner_records($p2) ), 'its requester records R1 under ### Amendments' );
    $self->true_or_die( !( grep { $_ == 1 } owner_records($pg) ), 'the group plan records none' );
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
        requests => [ [ 1, 'P-2', 'src/shared.py', 'update shared', 'pending', 1 ] ]
    );
    seed_plan( $self, 'P2-m.md', 'P-2', group => 'P-10', base => "`$feat0` (feature/g10)", fields => [ Worktree => '.workspace/P2 (plan/P2)' ] );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P2', AAPP::Git::Worktree::worktree_add( '.workspace/P2', 'plan/P2', { base => 'feature/g10' } ) );
    bind_plan( $self, 'P-2', '.workspace/P2' );
    $self->eq_or_die( $self->verb_call( 'amend', 'approve', 'P-10', '1', 'land-now' )->{exit}, 0, 'approve land-now opens mini plan' );

    my $cap  = Cwd::getcwd() . '/.git/predone-amend.json';
    my $veto = Cwd::getcwd() . '/.git/predone-amend-veto';
    File::Path::make_path('.agents/hooks');
    AAPP::Tests::write_text( '.agents/hooks/amend-gate.sh', "#!/usr/bin/env bash\ncat > '$cap'\n[ ! -f '$veto' ]\n" );
    chmod( 0755, '.agents/hooks/amend-gate.sh' );
    my $hh = $self->verb_call( 'hooks', 'hash', '.agents/hooks/amend-gate.sh', 'event', 'pre-done', 'timeout', '10', 'mode', 'gate' );
    AAPP::Tests::write_text( '.agents/skills/aapp-hooks/registry.tsv', $hh->{out} );

    my $fb_before = $self->ok_cmd( 'git', 'rev-parse', 'feature/g10' )->{out} =~ s/\s+\z//r;
    AAPP::Tests::write_text( $veto, '1' );
    stage_code( $self, 'src/shared.py', "x=1\n", '.workspace/amend-P10-R1' );
    my $r1 = $self->in_dir( '.workspace/amend-P10-R1', sub { return $self->verb_call( 'commit', 'request', '1', 'fix shared' ); } );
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

# The correction fixture: archived plan P-152, its mini plan's worktree.
my $DONE = '.plans/done/P152-old.md';
my $CWT  = '.workspace/amend-P152-C1';

# Usage     : seed_correction($self)
# Purpose   : Archived plan P-152 (in done/) with its released CHANGELOG.md entry, the development branch
#             'develop', and its correction C1 for src/fix.py requested and approved through the verbs:
#             its mini plan open in .workspace/amend-P152-C1, cut from develop.
# Returns   : 1
sub seed_correction
{
    my ($self) = @_;
    wire_pre_commit($self);
    AAPP::Tests::write_text( 'CHANGELOG.md', "# Changelog\n\n## [Unreleased]\n\n## [v0.9.0]\n### Added\n- old feature (`P-152`)\n" );
    $self->git_or_die( 'stage cl',  AAPP::Git::Index::stage( ['CHANGELOG.md'] ) );
    $self->git_or_die( 'commit cl', AAPP::Git::Index::commit( 'chore: release v0.9.0', { hooks => 0 } ) );
    AAPP::Tests::plan_write(
        $DONE,
        AAPP::Tests::plan_fixture(
            'Plan P-152: Old', [ 'Target Issue' => 'none', 'Plan ID' => 'P-152', Status => '✅ Done', Base => 'main' ],
            [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, '- [x] `src/fix.py` -> shipped' ]
        )
    );
    $self->git_or_die( 'stage done',  AAPP::Git::Index::stage( ['done/P152-old.md'], { dir => '.plans' } ) );
    $self->git_or_die( 'commit done', AAPP::Git::Index::commit( 'plan(done): seed P-152', { dir => '.plans', hooks => 0 } ) );
    $self->ok_cmd( 'git', 'branch', 'develop', 'HEAD' );
    my $req = $self->verb_call( 'amend', 'archived', 'P-152', 'file', 'src/fix.py', 'fix the path' );
    $self->eq_or_die( $req->{exit}, 0, 'C1 requested: ' . $req->{err} );
    my $app = $self->verb_call( 'amend', 'approve', 'P-152', '1' );
    $self->eq_or_die( $app->{exit}, 0, 'C1 approved: ' . $app->{err} );
    $self->true_or_die( -d $CWT, 'its mini plan is open' );
    return 1;
}

# Usage     : my $state = c_state()
# Purpose   : The state of P-152's correction C1, read through its parser.
# Returns   : The state; '' when there is no C1.
sub c_state
{
    my ($c) = grep { $_->{n} == 1 } grep {defined} map { AAPP::Doc::Ledger::correction_parse($_) } split( /\n/, AAPP::Tests::read_text($DONE) );
    return $c ? $c->{state} : '';
}

# Usage     : my $r = commit_in($self, $dir, @args)
# Purpose   : 'aapp commit …' run from a checkout.
# Returns   : The call's result.
sub commit_in
{
    my ( $self, $dir, @args ) = @_;
    return $self->in_dir( $dir, sub { return $self->verb_call( 'commit', @args ); } );
}

# Usage     : my $veto = gate($self)
# Purpose   : A registered pre-done gate that writes its payload to .git/predone.json and vetoes while
#             the file it returns exists.
# Returns   : The veto file's path.
sub gate
{
    my ($self) = @_;
    my $cap  = Cwd::getcwd() . '/.git/predone.json';
    my $veto = Cwd::getcwd() . '/.git/predone-veto';
    File::Path::make_path('.agents/hooks');
    AAPP::Tests::write_text( '.agents/hooks/gate.sh', "#!/usr/bin/env bash\ncat > '$cap'\n[ ! -f '$veto' ]\n" );
    chmod( 0755, '.agents/hooks/gate.sh' );
    my $hh = $self->verb_call( 'hooks', 'hash', '.agents/hooks/gate.sh', 'event', 'pre-done', 'timeout', '10', 'mode', 'gate' );
    AAPP::Tests::write_text( '.agents/skills/aapp-hooks/registry.tsv', $hh->{out} );
    return $veto;
}

sub test_correction_commit_lands_on_dev_branch
{
    my ($self) = @_;
    seed_correction($self);
    my $before = AAPP::Tests::read_text($DONE);
    stage_code( $self, 'src/fix.py', "fixed=1\n", $CWT );
    my $r = commit_in( $self, $CWT, 'request', '1', 'fix: the path' );
    $self->eq_or_die( $r->{exit}, 0, 'the correction commits and lands: ' . $r->{err} );
    my $dev = $self->ok_cmd( 'git', 'rev-parse', '--short', 'develop' )->{out} =~ s/\s+\z//r;
    $self->match_or_die( $self->ok_cmd( 'git', 'show', 'develop:src/fix.py' )->{out}, qr/fixed=1/, 'develop holds the fix' );
    $self->match_or_die( $self->ok_cmd( 'git', 'log', '-1', '--format=%B', 'develop' )->{out}, qr/^Amendment: C1$/m, 'its commit carries Amendment: C1' );
    $self->match_or_die( c_state(), qr/^landed `\Q$dev\E/, 'the C line is landed with its sha' );
    $self->true_or_die( index( AAPP::Tests::read_text('.plans/plans_road_map.md'), '`P-152` C1' ) < 0, 'its queue line goes' );
    $self->true_or_die( !-e '.plans/current/amend-P152-C1.md' && !-d $CWT, 'its mini plan and worktree go' );
    my @added = grep { index( $before, $_ ) < 0 } split( /\n/, AAPP::Tests::read_text($DONE) );
    $self->eq_or_die( scalar(@added), 1, 'no other line is added to the archived plan', join( "\n", @added ) );
    return 1;
}

sub test_correction_commit_writes_its_changelog_line
{
    my ($self) = @_;
    seed_correction($self);
    stage_code( $self, 'src/fix.py', "fixed=1\n", $CWT );
    my $r = commit_in( $self, $CWT, 'request', '1', 'fix: the path' );
    $self->eq_or_die( $r->{exit}, 0, 'the correction lands: ' . $r->{err} );
    my $cl = $self->ok_cmd( 'git', 'show', 'develop:CHANGELOG.md' )->{out};
    $self->eq_or_die( $cl, "# Changelog\n\n## [Unreleased]\n\n### Fixed\n- fix the path, correction C1 (`P-152`)\n\n## [v0.9.0]\n### Added\n- old feature (`P-152`)\n",
        'its line under Unreleased / Fixed; the released entry unchanged' );
    return 1;
}

sub test_correction_commit_refuses_other_files
{
    my ($self) = @_;
    seed_correction($self);
    stage_code( $self, 'src/fix.py',   "fixed=1\n", $CWT );
    stage_code( $self, 'src/other.py', "o=1\n",     $CWT );
    my $r = commit_in( $self, $CWT, 'request', '1', 'fix: too much' );
    $self->eq_or_die( $r->{exit}, 1, 'a staged file outside the correction is refused' );
    $self->match_or_die( $r->{err}, qr/src\/other\.py/, 'naming it' );
    $self->eq_or_die( c_state(), 'approved', 'nothing recorded' );
    return 1;
}

sub test_correction_landing_vetoed_by_pre_done
{
    my ($self) = @_;
    seed_correction($self);
    my $veto = gate($self);
    AAPP::Tests::write_text( $veto, '1' );
    my $dev0 = $self->ok_cmd( 'git', 'rev-parse', 'develop' )->{out};
    stage_code( $self, 'src/fix.py', "fixed=1\n", $CWT );
    my $r = commit_in( $self, $CWT, 'request', '1', 'fix: the path' );
    $self->eq_or_die( $r->{exit}, 1, 'a veto lands nothing' );
    my $payload = AAPP::Tests::read_text( Cwd::getcwd() . '/.git/predone.json' );
    $self->match_or_die( $payload, qr/"type":\s*"correction"/, 'the gate is told the type correction' );
    $self->match_or_die( $payload, qr/"files":\s*\[[^\]]*"src\/fix\.py"/, 'and the changed files' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'rev-parse', 'develop' )->{out}, $dev0, 'develop is unchanged' );
    $self->eq_or_die( c_state(), 'committed', 'the C line is committed' );
    $self->true_or_die( -f '.plans/current/amend-P152-C1.md' && -d $CWT, 'the mini plan stays for the fix-up' );
    $self->match_or_die( $r->{err}, qr/aapp commit amend/, 'naming the retry' );
    return 1;
}

sub test_correction_refused_when_file_moved
{
    my ($self) = @_;
    seed_correction($self);
    $self->ok_cmd( 'git', 'switch', '-q', 'develop' );
    stage_code( $self, 'src/fix.py', "moved=1\n" );
    $self->git_or_die( 'develop moves', AAPP::Git::Index::commit( 'feat: moved meanwhile', { hooks => 0 } ) );
    $self->ok_cmd( 'git', 'switch', '-q', 'main' );
    my $dev0 = $self->ok_cmd( 'git', 'rev-parse', 'develop' )->{out};
    stage_code( $self, 'src/fix.py', "fixed=1\n", $CWT );
    my $r = commit_in( $self, $CWT, 'request', '1', 'fix: the path' );
    $self->eq_or_die( $r->{exit}, 1, 'a path changed on develop meanwhile is refused' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'rev-parse', 'develop' )->{out}, $dev0, 'develop keeps its own change' );
    $self->true_or_die( c_state() ne '' && c_state() !~ /^landed/, 'the correction is not landed' );
    return 1;
}

sub test_correction_landing_reports_post_amend
{
    my ($self) = @_;
    seed_correction($self);
    stage_code( $self, 'src/fix.py', "fixed=1\n", $CWT );
    my $r = commit_in( $self, $CWT, 'request', '1', 'fix: the path' );
    $self->eq_or_die( $r->{exit}, 0, 'the correction lands: ' . $r->{err} );
    my $dev  = $self->ok_cmd( 'git', 'rev-parse', '--short', 'develop' )->{out} =~ s/\s+\z//r;
    my $plan = $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+\z//r;
    $self->event_or_die( $r, 'amend', 'land', plan_id => 'P-152', ledger => 'P-152', record => 'correction', record_id => 'C1', by => '—', reason => 'fix the path', file => 'src/fix.py',
        branch => 'develop', landed => $dev );
    $self->match_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out}, qr/^plan\(record\): C1 landed on develop$/, "the plans commit records it ($plan)" );
    return 1;
}

sub test_land_now_reports_post_amend
{
    my ($self) = @_;
    wire_pre_commit($self);
    $self->ok_cmd( 'git', 'branch', 'feature/g10', 'HEAD' );
    my ( undef, $feat0 ) = AAPP::Git::Refs::short('feature/g10');
    seed_plan( $self, 'P10-group.md', 'P-10', is_group => 1, fields => [ 'Feature Branch' => 'feature/g10', Members => 'P-2' ], requests => [ [ 1, 'P-2', 'src/land.py', 'land helper', 'pending', 1 ] ] );
    seed_plan( $self, 'P2-m.md', 'P-2', group => 'P-10', base => "`$feat0` (feature/g10)", fields => [ Worktree => '.workspace/P2 (plan/P2)' ] );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P2', AAPP::Git::Worktree::worktree_add( '.workspace/P2', 'plan/P2', { base => 'feature/g10' } ) );
    bind_plan( $self, 'P-2', '.workspace/P2' );
    $self->eq_or_die( $self->verb_call( 'amend', 'approve', 'P-10', '1', 'land-now' )->{exit}, 0, 'approve land-now' );
    stage_code( $self, 'src/land.py', "l=1\n", '.workspace/amend-P10-R1' );
    my $r = commit_in( $self, '.workspace/amend-P10-R1', 'request', '1', 'feat: land R1' );
    $self->eq_or_die( $r->{exit}, 0, 'R1 lands: ' . $r->{err} );
    my $feat = $self->ok_cmd( 'git', 'rev-parse', '--short', 'feature/g10' )->{out} =~ s/\s+\z//r;
    $self->event_or_die( $r, 'amend', 'land', plan_id => 'P-2', ledger => 'P-10', record => 'request', record_id => 'R1', by => 'P-2', reason => 'land helper', file => 'src/land.py',
        branch => 'feature/g10', landed => $feat );
    return 1;
}

sub test_land_now_lone_plan_records_once
{
    my ($self) = @_;
    wire_pre_commit($self);
    my ( undef, $main0 ) = AAPP::Git::Refs::short('main');
    my $pf = seed_plan( $self, 'P1-solo.md', 'P-1', base => "`$main0` (main)", fields => [ Worktree => '.workspace/P1 (plan/P1)' ], amends => [ [ 1, 'P-1', 'src/land.py', 'land helper', 'pending', 1 ] ] );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P1', AAPP::Git::Worktree::worktree_add( '.workspace/P1', 'plan/P1', { base => 'main' } ) );
    bind_plan( $self, 'P-1', '.workspace/P1' );
    $self->eq_or_die( $self->verb_call( 'amend', 'approve', 'P-1', 'R1', 'land-now' )->{exit}, 0, 'approve land-now' );
    stage_code( $self, 'src/land.py', "l=1\n", '.workspace/amend-P1-R1' );
    my $r = commit_in( $self, '.workspace/amend-P1-R1', 'request', '1', 'feat: land R1' );
    $self->eq_or_die( $r->{exit}, 0, 'R1 lands and its records commit: ' . $r->{out} . $r->{err} );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'status', '--porcelain' )->{out}, '', 'the records are committed' );
    $self->match_or_die( req_state( $pf, 1 ), qr/^closed · landed `[0-9a-f]+`$/, 'its own request line is the record' );
    my @r1 = grep { /^- (?:\*\*)?R1\b/ } split( /\n/, AAPP::Tests::plan_text($pf) );
    $self->eq_or_die( scalar(@r1), 1, 'one ### Amendments line for R1', join( "\n", @r1 ) );
    $self->eq_or_die( join( ',', owner_records($pf) ), '', 'no owner record line' );
    $self->true_or_die( index( AAPP::Tests::plan_text($pf), AAPP::Doc::Targets::target_render( { done => 1, path => 'src/land.py', why => 'R1 (by P-1)' } ) ) >= 0, 'its Target Files line', AAPP::Tests::plan_text($pf) );
    return 1;
}

sub test_vetoed_landing_retries_with_commit_amend
{
    my ($self) = @_;
    seed_correction($self);
    my $veto = gate($self);
    AAPP::Tests::write_text( $veto, '1' );
    stage_code( $self, 'src/fix.py', "fixed=1\n", $CWT );
    $self->eq_or_die( commit_in( $self, $CWT, 'request', '1', 'fix: the path' )->{exit}, 1, 'the first landing is vetoed' );
    unlink($veto);
    stage_code( $self, 'src/fix.py', "fixed=2\n", $CWT );
    my $dev0 = $self->ok_cmd( 'git', 'rev-parse', 'develop' )->{out} =~ s/\s+\z//r;
    my $r    = commit_in( $self, $CWT, 'amend' );
    $self->eq_or_die( $r->{exit}, 0, 'commit amend folds the fix in and lands: ' . $r->{err} );
    $self->eq_or_die( $self->ok_cmd( 'git', 'rev-list', '--count', "$dev0..develop" )->{out}, "1\n", 'one commit on develop' );
    $self->match_or_die( $self->ok_cmd( 'git', 'show', 'develop:src/fix.py' )->{out}, qr/fixed=2/, 'holding the fix-up' );
    $self->match_or_die( c_state(), qr/^landed `/, 'the C line is landed' );
    $self->true_or_die( !-e '.plans/current/amend-P152-C1.md' && !-d $CWT, 'the mini plan is gone' );

    $self->ok_cmd( 'git', 'branch', 'feature/g10', 'main' );
    my ( undef, $feat0 ) = AAPP::Git::Refs::short('feature/g10');
    my $pg = seed_plan( $self, 'P10-group.md', 'P-10', is_group => 1, fields => [ 'Feature Branch' => 'feature/g10', Members => 'P-2' ], requests => [ [ 1, 'P-2', 'src/land.py', 'land helper', 'pending', 1 ] ] );
    seed_plan( $self, 'P2-m.md', 'P-2', group => 'P-10', base => "`$feat0` (feature/g10)", fields => [ Worktree => '.workspace/P2 (plan/P2)' ] );
    $self->git_or_die( 'wt P2', AAPP::Git::Worktree::worktree_add( '.workspace/P2', 'plan/P2', { base => 'feature/g10' } ) );
    bind_plan( $self, 'P-2', '.workspace/P2' );
    $self->eq_or_die( $self->verb_call( 'amend', 'approve', 'P-10', '1', 'land-now' )->{exit}, 0, 'approve R1 land-now' );
    AAPP::Tests::write_text( $veto, '1' );
    stage_code( $self, 'src/land.py', "l=1\n", '.workspace/amend-P10-R1' );
    $self->eq_or_die( commit_in( $self, '.workspace/amend-P10-R1', 'request', '1', 'feat: land R1' )->{exit}, 1, "R1's landing is vetoed" );
    unlink($veto);
    stage_code( $self, 'src/land.py', "l=2\n", '.workspace/amend-P10-R1' );
    my $f0 = $self->ok_cmd( 'git', 'rev-parse', 'feature/g10' )->{out} =~ s/\s+\z//r;
    my $r2 = commit_in( $self, '.workspace/amend-P10-R1', 'amend' );
    $self->eq_or_die( $r2->{exit}, 0, "R1's commit amend lands: " . $r2->{err} );
    $self->eq_or_die( $self->ok_cmd( 'git', 'rev-list', '--count', "$f0..feature/g10" )->{out}, "1\n", 'one commit on the feature branch' );
    $self->match_or_die( $self->ok_cmd( 'git', 'show', 'feature/g10:src/land.py' )->{out}, qr/l=2/, 'holding the fix-up' );
    $self->match_or_die( req_state( $pg, 1 ), qr/^closed · landed/, 'R1 is closed landed' );
    return 1;
}

# Usage     : my $same = unchanged($self, sub { ... })
# Purpose   : Runs a call and tells whether HEAD and the plans worktree's HEAD stayed where they were.
# Returns   : (1 or 0, the call's answer).
sub unchanged
{
    my ( $self, $code ) = @_;
    my ( undef, $head )  = AAPP::Git::Refs::rev('HEAD');
    my ( undef, $plans ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $r = $code->();
    AAPP::Git::forget();
    my ( undef, $head2 )  = AAPP::Git::Refs::rev('HEAD');
    my ( undef, $plans2 ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    return ( $head eq $head2 && $plans eq $plans2 ? 1 : 0, $r );
}

sub test_commit_message_last
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1', commit_mode => 'microcommits' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my ( $same, $bad ) = unchanged( $self, sub { return $self->verb_call( 'commit', 'feat: late note', 'note', 'n' ) } );
    $self->true_or_die( $bad->{exit} != 0 && $same, 'a message before an option is refused before any write', $bad->{err} );
    $self->match_or_die( $bad->{err}, qr/comes after a text/, 'naming the order' );
    my $r = $self->verb_call( 'commit', 'agent', 'A', 'note', 'first', 'model', 'M', 'vendor', 'V', 'feat: any order' );
    $self->eq_or_die( $r->{exit}, 0, 'options in any order before the message: ' . $r->{err} );
    $self->match_or_die( $self->ok_cmd( 'git', 'log', '-1', '--format=%s' )->{out}, qr/^feat: any order$/, 'the last text is the message' );
    my $help = $self->verb_call('commit');
    $self->eq_or_die( $help->{exit}, 0, 'a bare commit exits 0' );
    $self->match_or_die( $help->{out}, qr/aapp commit <word>: .*\brequest\b.*; see 'aapp help commit'/, 'and answers the advisory' );
    return 1;
}

sub test_commit_attribution_keywords_together
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    foreach my $form ( [ 'commit', 'agent', 'A', 'feat: x' ], [ 'commit', 'amend', 'agent', 'A', 'model', 'M' ], [ 'commit', 'request', '1', 'vendor', 'V', 'feat: x' ] ) {
        my ( $same, $r ) = unchanged( $self, sub { return $self->verb_call( @{$form} ) } );
        $self->true_or_die( $r->{exit} != 0 && $same, "@{$form}: refused before any write", $r->{err} );
        $self->match_or_die( $r->{err}, qr/agent, vendor and model come together/, "@{$form}: naming the rule" );
    }
    return 1;
}

sub test_commit_json_document
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my $r = $self->verb_call( 'commit', 'feat: json', 'json' );
    $self->eq_or_die( $r->{exit}, 0, 'commit json exits 0: ' . $r->{err} );
    my ( $ok, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->true_or_die( $ok, 'stdout holds one document', $r->{out} );
    my ( undef, $sha )    = AAPP::Git::Refs::short('HEAD');
    my ( undef, $branch ) = AAPP::Git::Refs::current_branch();
    $self->eq_or_die( join( ' ', map { $doc->{$_} // '' } qw(plan_id sha branch) ), "P-1 $sha $branch", 'plan_id, sha and branch' );
    $self->match_or_die( $r->{err}, qr/feat: json/, "git's own lines on stderr" );
    return 1;
}

sub test_request_number_then_message
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1', amends => [ [ 1, 'P-1', 'src/extra.py', 'need extra', 'approved (human)' ] ] );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/extra.py', "x=1\n" );
    my %refused = (
        'a message before the number' => [ 'request', 'feat: R1', '1' ],
        'the word amendment'          => [ 'feat: R1', 'amendment', '1' ],
        'changelog'                   => [ 'request', '1', 'changelog', 'c', 'feat: R1' ],
    );
    foreach my $name ( sort keys %refused ) {
        my ( $same, $r ) = unchanged( $self, sub { return $self->verb_call( 'commit', @{ $refused{$name} } ) } );
        $self->true_or_die( $r->{exit} != 0 && $same, "$name: refused before any write", $r->{err} );
    }
    my $r = $self->verb_call( 'commit', 'request', '1', 'feat: R1' );
    $self->eq_or_die( $r->{exit}, 0, 'request <n> before the message: ' . $r->{err} );
    $self->match_or_die( req_state( $pf, 1 ), qr/^committed/, 'R1 committed' );
    return 1;
}

sub test_amend_keeps_message
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    $self->verb_call( 'commit', 'feat: kept' );
    my $count = $self->ok_cmd( 'git', 'rev-list', '--count', 'HEAD' )->{out};
    stage_code( $self, 'src/a.py', "a=2\n" );
    my $r = $self->verb_call( 'commit', 'amend' );
    $self->eq_or_die( $r->{exit}, 0, 'amend without msg: ' . $r->{err} );
    $self->match_or_die( $self->ok_cmd( 'git', 'log', '-1', '--format=%s' )->{out}, qr/^feat: kept$/, 'the message is kept' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'rev-list', '--count', 'HEAD' )->{out}, $count, 'the last commit amended, none added' );
    return 1;
}

sub test_amend_msg_keyword
{
    my ($self) = @_;
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    $self->verb_call( 'commit', 'feat: first' );
    stage_code( $self, 'src/a.py', "a=2\n" );
    my ( $same, $bad ) = unchanged( $self, sub { return $self->verb_call( 'commit', 'amend', 'feat: bare' ) } );
    $self->true_or_die( $bad->{exit} != 0 && $same, 'a bare text is refused', $bad->{err} );
    my $r = $self->verb_call( { config => { 'aapp.aiAttribution' => 'lax' } }, 'commit', 'amend', 'msg', 'feat: second', 'note', 'why', 'agent', 'A', 'vendor', 'V', 'model', 'M' );
    $self->eq_or_die( $r->{exit}, 0, 'msg, note and the attribution: ' . $r->{err} );
    my $body = $self->ok_cmd( 'git', 'log', '-1', '--format=%B' )->{out};
    $self->match_or_die( $body, qr/^feat: second$/m,   'msg replaces the message' );
    $self->match_or_die( $body, qr/^AI-Agent: A$/m,    'the attribution is taken' );
    $self->match_or_die( $self->ok_cmd( 'git', 'notes', '--ref=refs/notes/ai', 'show', 'HEAD' )->{out}, qr/why/, 'the note is taken' );
    return 1;
}

sub test_adopt_one_or_more
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    File::Path::make_path('src');
    my @sha = map { ( AAPP::Git::Refs::short( $self->commit_in( '.', "src/$_.py", "$_=1\n", "raw $_" ) ) )[1] } qw(a b c);
    my $one = $self->verb_call( 'commit', 'adopt', $sha[0], 'json' );
    $self->eq_or_die( $one->{exit}, 0, 'one hash: ' . $one->{err} );
    my ( undef, $doc ) = AAPP::JSON::decode( $one->{out} );
    $self->eq_or_die( join( ' ', @{ $doc->{commits} // [] } ), $sha[0], 'commits in the document' );
    my $more = $self->verb_call( 'commit', 'adopt', @sha[ 1, 2 ] );
    $self->eq_or_die( $more->{exit}, 0, 'several hashes: ' . $more->{err} );
    $self->eq_or_die( join( ' ', map { $_->{sha} } commits_of($pf) ), "@sha", 'all three recorded in order' );
    my ( $same, $none ) = unchanged( $self, sub { return $self->verb_call( 'commit', 'adopt' ) } );
    $self->true_or_die( $none->{exit} != 0 && $same, 'none is refused', $none->{err} );
    return 1;
}

# Usage     : record_all($self)  /  my $n = in_record($self, @hashes)
# Purpose   : A commit record begun in 2001 with every commit made so far; how many of the hashes it holds.
# Returns   : 1 / the count.
sub record_all { my ($self) = @_; AAPP::Tests::write_text( '.git/aapp-commits', "started 1000000000\n" . $self->ok_cmd( 'git', 'rev-list', '--all' )->{out} ); return 1; }

sub in_record
{
    my ( $self, @hashes ) = @_;
    my %has = map { ( $_ => 1 ) } split( /\n/, AAPP::Tests::read_text('.git/aapp-commits') );
    return scalar( grep { $has{$_} } @hashes );
}

sub test_adopt_checks_unrecorded
{
    my ($self) = @_;
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    File::Path::make_path('src');
    record_all($self);
    my $adopt = sub { my $r = $self->verb_call( 'commit', 'adopt', @_ ); return { %{$r}, all => AAPP::Tests::output_text($r) }; };

    my $in = $self->commit_in( '.', 'src/a.py', "a=1\n", 'inside' );
    my $r  = $adopt->($in);
    $self->eq_or_die( "$r->{exit} " . in_record( $self, $in ), '0 1', "inside the plan: adopted and recorded: $r->{all}" );
    $self->eq_or_die( scalar( my @c = commits_of($pf) ), 1, 'and listed' );
    my $good  = $self->commit_in( '.', 'src/b.py', "b=1\n", 'inside too' );
    my $bad   = $self->commit_in( '.', 'src/x.py', "x=1\n", 'outside' );
    my $short = $self->ok_cmd( 'git', 'rev-parse', '--short', $bad )->{out} =~ s/\s+\z//r;
    $r = $adopt->( $good, $bad );
    $self->eq_or_die( "$r->{exit} " . in_record( $self, $good, $bad ), '1 0', 'one outside of several: refused, none recorded' );
    $self->match_or_die( $r->{all}, qr/Outside the Target Files of P-1; nothing is recorded:\n\s+\Q$short\E: src\/x\.py/, 'naming the commit and the file' );
    $self->eq_or_die( scalar( @c = commits_of($pf) ), 1, 'nor listed' );

    # Listed already, but without a record: checked all the same.
    $self->perl_call( {}, 'AAPP::Plan', 'write_plan_commits', $pf, $short );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: the outside commit listed' );
    $self->eq_or_die( $adopt->($bad)->{exit}, 1, 'a listed commit is checked too' );

    # Of a merge, what it changes itself counts.
    my $main = $self->ok_cmd( 'git', 'rev-parse', '--abbrev-ref', 'HEAD' )->{out} =~ s/\s+\z//r;
    $self->ok_cmd( 'git', 'checkout', '-qb', 'work' );
    my $work = $self->commit_in( '.', 'src/a.py', "a=2\n", 'on the branch' );
    $self->ok_cmd( 'git', 'checkout', '-q', $main );
    $self->commit_in( '.', 'theirs.txt', "t\n", "the parent's" );
    $self->ok_cmd( 'git', 'checkout', '-q', 'work' );
    $self->ok_cmd( 'git', 'merge', '-q', '-m', 'clean', $main );
    $r = $adopt->( $self->ok_cmd( 'git', 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+\z//r );
    $self->eq_or_die( $r->{exit}, 0, "a clean merge from the parent passes: $r->{all}" );
    $self->ok_cmd( 'git', 'reset', '-q', '--hard', $work );
    $self->ok_cmd( 'git', 'merge', '-q', '--no-commit', $main );
    AAPP::Tests::write_text( 'extra.txt', "e\n" );
    $self->ok_cmd( 'git', 'add', 'extra.txt' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'with a change of its own' );
    $r = $adopt->( $self->ok_cmd( 'git', 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+\z//r );
    $self->eq_or_die( $r->{exit}, 1, 'a merge with a file of its own outside refuses' );
    $self->match_or_die( $r->{all}, qr/: extra\.txt$/m, 'naming that file' );
    $self->true_or_die( index( $r->{all}, 'theirs.txt' ) < 0, "not the parent's", $r->{all} );
    return 1;
}

sub test_adopt_for_any_plan
{
    my ($self) = @_;
    File::Path::make_path('src');
    record_all($self);
    my %plan = (
        'P-21' => seed_plan( $self, 'P21-implemented.md', 'P-21', status => '🏁 Implemented' ),
        'P-22' => seed_plan( $self, 'P22-bound.md',       'P-22' ),
        'P-23' => seed_plan( $self, 'P23-archived.md',    'P-23', status => '✅ Done' ),
        'P-24' => seed_plan( $self, 'P24-group.md',       'P-24', is_group => 1, fields => [ Members => 'P-22' ] ),
    );
    $self->ok_cmd( 'git', '-C', '.plans', 'mv', 'current/P23-archived.md', 'done/P23-archived.md' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture: archived' );
    $plan{'P-23'} = '.plans/done/P23-archived.md';
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', '--detach', '.workspace/P22' );
    bind_plan( $self, 'P-22', '.workspace/P22' );
    foreach my $id ( sort keys %plan ) {
        my $text    = AAPP::Tests::read_text( $plan{$id} );
        my $inside  = $self->commit_in( '.', 'src/a.py', "for $id\n", "inside $id" );
        my $outside = $self->commit_in( '.', 'src/x.py', "for $id\n", "outside $id" );
        my $r       = $self->verb_call( 'commit', 'adopt', $inside, 'plan', $id );
        $self->eq_or_die( "$r->{exit} " . in_record( $self, $inside ), '0 1', "$id: recorded: " . AAPP::Tests::output_text($r) );
        $r = $self->verb_call( 'commit', 'adopt', $outside, 'plan', $id );
        $self->eq_or_die( "$r->{exit} " . in_record( $self, $outside ), '1 0', "$id: a file outside refuses" );
        $self->eq_or_die( AAPP::Tests::read_text( $plan{$id} ), $text, "$id: its file is unchanged" );
    }
    my $r = $self->verb_call( 'commit', 'adopt', 'HEAD~1', 'plan', 'P-99' );
    $self->eq_or_die( $r->{exit}, 3, 'an unknown plan is not found' );
    $self->match_or_die( AAPP::Tests::output_text($r), qr/P-99/, 'naming it' );
    return 1;
}

sub test_hints_name_message_last
{
    my ($self) = @_;
    seed_plan( $self, 'P10-grp.md', 'P-10', requests => [ [ 1, 'P-2', 'src/x.py', 'need x', 'approved (human)', 1 ] ] );
    seed_plan( $self, 'amend-P10-R1.md', 'amend-P10-R1' );
    bind_plan( $self, 'amend-P10-R1' );
    my $retry = $self->verb_call( 'commit', 'amend' );
    $self->true_or_die( $retry->{exit} != 0, 'a land retry without a waiting commit is refused', $retry->{err} );
    $self->match_or_die( $retry->{err}, qr/aapp commit request 1 "<msg>"/, 'naming the request commit' );
    seed_plan( $self, 'fix-1.md', '#1', issue => '#1', changelog => '' );
    bind_plan( $self, '#1' );
    stage_code( $self, 'src/a.py', "a=1\n" );
    my $fix = $self->verb_call( 'commit', 'fix: empty cl' );
    $self->match_or_die( $fix->{err}, qr/aapp commit changelog "<what the fix changed>" "fix: empty cl"/, 'the fix names changelog before its message' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
