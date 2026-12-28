package AAPP::T::Actions::E0;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd         ();
use File::Basename  ();
use File::Path      ();
use AAPP::Doc       ();
use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Epoch E0: read-only captures, and the status scenarios (P-134 DEV-1): edge copies of one initialised
# project, each with its own content, where `status` runs in-process and its output becomes the facts.
# Inventory: .plans/pickup/salvage/status.md.

our $ISSUES_HEADER = '| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |';
our $ISSUES_RULE   = '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |';
our $LONG_SYMPTOM  = 'First symptom, queued urgently, with a long text that runs well past the width of a narrow terminal pane to show wrapping.';

# Usage     : my $dir = edge($self, 'A200')
# Purpose   : A status scenario's folder in the action worker's copy, named by its action (a word in the
#             path would show in the briefing's paths).
# Returns   : The path.
sub edge { my ( $self, $id ) = @_; return "$self->{dir}/e/$id"; }

# Usage     : my $r = scenario($self, 'adoption-open', sub { ... return { results => ..., facts => ... } })
# Purpose   : Copies the base project (A200) into the running action's folder and runs the code there,
#             with the issue notes kept beside it. The name only says what the scenario holds.
# Returns   : What the code returns.
sub scenario
{
    my ( $self, $name, $code ) = @_;
    my $dir = edge( $self, $self->{action_id} );
    AAPP::Tests::copy_fixture( edge( $self, 'A200' ), $dir );
    local $ENV{AAPP_STATE_DIR} = "$dir.state";
    return $self->in_dir( $dir, sub { $code->() } );
}

# Usage     : my $r = status($self, @args)
# Purpose   : aapp status, in-process.
# Returns   : The call result.
sub status { my ( $self, @args ) = @_; return $self->verb_call( 'status', @args ); }

# Usage     : my $id = draft($self, $slug [, 'group' [, $group_id]] | @args)
# Purpose   : Drafts a plan and names the id it claimed: ($slug, 'group') a group plan through 'group draft',
#             ($slug, 'group', $gid) a plan through 'draft' then placed last in the group through 'group add'.
# Returns   : 'P-<n>'; dies when a call fails.
sub draft
{
    my ( $self, @args ) = @_;
    my $id = 'P-' . ( $self->ok_cmd( 'git', 'config', 'aapp.planId' )->{out} =~ s/\s+\z//r );
    my ( $slug, $kind, $gid ) = @args;
    if ( ( $kind // '' ) ne 'group' ) {
        verb_ok( $self, 'draft', @args );
    } elsif ( !defined $gid ) {
        verb_ok( $self, 'group', 'draft', $slug );
    } else {
        verb_ok( $self, 'draft', $slug );
        verb_ok( $self, 'group', 'add', $gid, $id, 'last', "the $slug member" );
    }
    return $id;
}

# Usage     : my $r = verb_ok($self, 'freeze', 'P-3')
# Purpose   : A verb that must succeed, in-process.
# Returns   : The call result; dies naming the verb and its output when it fails.
sub verb_ok
{
    my ( $self, @args ) = @_;
    AAPP::Tests::tasks_ticked( $args[1] ) if $args[0] eq 'done';
    my $r = $self->verb_call(@args);
    die AAPP::Tests::where() . ": aapp @args exited $r->{exit}\n" . AAPP::Tests::output_text($r) if $r->{exit} != 0;
    return $r;
}

# Usage     : my $file = plan_file($id)
# Purpose   : A plan's file in .plans/current.
# Returns   : The path; dies when there is none.
sub plan_file
{
    my ($id) = @_;
    my ($n) = $id =~ /([0-9]+)/;
    my ($file) = glob(".plans/current/P$n-*.md");
    die AAPP::Tests::where() . ": no plan file for $id\n" if !defined $file;
    return $file;
}

# Usage     : prep($self, $id, $target)
# Purpose   : Points a drafted plan's example target at src/<target>, drops the second, ticks its
#             questions, and commits the plans worktree.
# Returns   : 1
sub prep
{
    my ( $self, $id, $target ) = @_;
    prep_edit( $id, $target );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "prep $id" );
    return 1;
}

# Usage     : prep_edit($id [, $target])
# Purpose   : prep's edit alone, uncommitted: the example target at src/<target>, the second dropped,
#             the questions ticked.
# Returns   : 1
sub prep_edit
{
    my ( $id, $target ) = @_;
    AAPP::Tests::plan_change(
        plan_file($id),
        sub {
            my ($doc) = @_;
            targets_to( $doc, ["src/$target"] ) if defined $target;
            return tick_questions($doc);
        }
    );
    return 1;
}

# Usage     : targets_to($doc, ['src/a.sh'], 'Target.' [, 'src/a_b.sh'])
# Purpose   : The template's example Target Files entries replaced by entries for the paths given (with
#             the why given, else the example's own); its NEW FILE entry is dropped, or points at $new.
#             Through the Target Files parser and renderer.
# Returns   : 1
sub targets_to
{
    my ( $doc, $paths, $why, $new ) = @_;
    my $sub = $doc->sub_block( 'Blast Radius', 'Target Files' ) or return 1;
    my %to = ( 'src/path/to/file.ext' => $paths, 'src/path/to/new_file.ext' => [ $new // () ] );
    foreach my $i ( reverse 1 .. $#{$sub} ) {
        my $e = AAPP::Doc::Targets::target_parse( $sub->[$i] ) // next;
        next if !$to{ $e->{path} };
        my @rows = map { AAPP::Doc::Targets::target_render( { %{$e}, path => $_, why => $why // $e->{why} } ) . "\n" } @{ $to{ $e->{path} } };
        AAPP::Doc::replace( $sub, undef, $i, 1, @rows );
    }
    return 1;
}

# Usage     : tick_questions($doc)
# Purpose   : Ticks every '* [ ] **Question' line of the Open Questions section (AAPP::Tests::tick_boxes).
# Returns   : 1
sub tick_questions { my ($doc) = @_; AAPP::Tests::tick_boxes( $doc, 'Open Questions', '* [ ] **Question' ); return 1; }

# Usage     : restore_committed($self, $file)
# Purpose   : Sets a plan file back to its text in the plans worktree's HEAD, through AAPP::Doc's save
#             (in place of a 'git checkout' that would write it behind the document modules).
# Returns   : 1
sub restore_committed
{
    my ( $self, $file ) = @_;
    my $rel = substr( $file, index( $file, '.plans/' ) + 7 );
    AAPP::Tests::plan_hand_edit( $file, $self->ok_cmd( 'git', '-C', '.plans', 'show', "HEAD:$rel" )->{out} );
    return 1;
}

# Usage     : plan_section_add($file, '## 📋 Amendments Ledger', @lines)
# Purpose   : Adds a section of the plan's own (heading and lines) before its custom block, through
#             AAPP::Doc::Plan, as a hand edit would put it at the end.
# Returns   : 1
sub plan_section_add
{
    my ( $file, $heading, @lines ) = @_;
    AAPP::Tests::plan_change( $file, sub { return defined $_[0]->add_section_before( $heading, '', @lines ); } );
    return 1;
}

# Usage     : insert_after($file, $line, @new)
# Purpose   : Inserts lines after the first line equal to $line.
# Returns   : 1; dies when the line is missing.
sub insert_after
{
    my ( $file, $line, @new ) = @_;
    my $text = AAPP::Tests::read_text($file);
    my $add  = join( '', map {"$_\n"} @new );
    $text =~ s/^\Q$line\E\n/$line\n$add/m or die AAPP::Tests::where() . ": '$line' not in $file\n";
    AAPP::Tests::write_text( $file, $text );
    return 1;
}

# Usage     : append($file, @lines)
# Purpose   : Appends lines to a file.
# Returns   : 1
sub append { my ( $file, @lines ) = @_; AAPP::Tests::write_text( $file, AAPP::Tests::read_text($file) . join( '', map {"$_\n"} @lines ) ); return 1; }

# Usage     : cl_add($self, $section, $entry)
# Purpose   : Adds the entry under the section of [Unreleased] in CHANGELOG.md and commits it.
# Returns   : 1
sub cl_add
{
    my ( $self, $section, $entry ) = @_;
    insert_after( 'CHANGELOG.md', "### $section", "- $entry" );
    $self->ok_cmd( 'git', 'add', 'CHANGELOG.md' );
    $self->ok_cmd( 'git', 'commit', '-qm', "docs: $entry", '--no-verify' );
    return 1;
}

# Usage     : thirty_added($self)
# Purpose   : Thirty entries under Added, committed at once.
# Returns   : 1
sub thirty_added
{
    my ($self) = @_;
    insert_after( 'CHANGELOG.md', '### Added', map { sprintf( '- Added entry %02d.', $_ ) } 1 .. 30 );
    $self->ok_cmd( 'git', 'add', 'CHANGELOG.md' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'docs: thirty entries', '--no-verify' );
    return 1;
}

# Usage     : new_idea(@lines)
# Purpose   : Puts pickup lines right under the New Ideas heading.
# Returns   : 1
sub new_idea { my (@lines) = @_; insert_after( '.plans/pickup.md', '## 🆕 New Ideas / Prompt Inputs', @lines ); return 1; }

# Usage     : my $text = words($stem, $n)
# Purpose   : $n numbered words: '<stem>01 <stem>02 …'.
# Returns   : The text.
sub words { my ( $stem, $n ) = @_; return join( ' ', map { sprintf( '%s%02d', $stem, $_ ) } 1 .. $n ); }

# Usage     : pillar_fixture($self)
# Purpose   : A changelog with entries in two sections, three issues (#1 queued urgent, #2 queued normal,
#             #3 not queued) and two more pickup ideas.
# Returns   : 1
sub pillar_fixture
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.issueFixWait',   '0' );
    $self->ok_cmd( 'git', 'config', 'aapp.offlineEnabled', 'false' );
    insert_after( 'CHANGELOG.md', '- Initial project architecture and foundation.',
        '- A second added entry that is long enough to show how the briefing prints a long changelog line today.' );
    insert_after( 'CHANGELOG.md', '### Fixed', '- A fixed entry.' );
    $self->ok_cmd( 'git', 'add', 'CHANGELOG.md' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'docs: changelog fixture', '--no-verify' );
    AAPP::Tests::write_text(
        '.plans/ISSUES.md',
        join( '',
            map {"$_\n"} '# Issues',
            '',
            $ISSUES_HEADER,
            $ISSUES_RULE,
            "| #1 | `Medium` | `CLI` | 2026-10-01 | `src/a.sh` | $LONG_SYMPTOM |  | 🟡 `Incubated` |",
            '| #2 | `Low` | `CORE` | 2026-10-02 | `src/b.sh` | Second symptom, queued. |  | 🟡 `Incubated` |',
            '| #3 | `High` | `HOOK` | 2026-10-03 | `src/c.sh` | Third symptom, not queued. |  | 🟡 `Incubated` |' )
    );
    AAPP::Tests::write_text(
        '.plans/issues_road_map.md',
        join( '',
            map {"$_\n"} '# 🗺️ Issue Work Queue',
            '', '## 🧱 Plan Blockers', '', '## 📋 Queued', '', '### 🔺 Urgent',
            "- [ ] #1 -> $LONG_SYMPTOM (queued 2026-10-04)",
            '', '### Normal', '- [ ] #2 -> Second symptom, queued. (queued 2026-10-05)',
            '', '### Low' )
    );
    append( '.plans/pickup.md',
        '- [ ] Fixture Idea: an idea with a text long enough to pass the width of a narrow terminal pane when printed whole on one line.',
        '- [ ] Second Idea: short.' );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture', '--no-verify' );
    $self->ok_cmd( 'git', 'config', 'aapp.issueId', '10' );
    return 1;
}

# Usage     : my $id = worktree_plan($self, $slug, $target)
# Purpose   : With plan worktrees on (and a develop branch), drafts a plan and freeze-starts it in its worktree.
# Returns   : Its id.
sub worktree_plan
{
    my ( $self, $slug, $target ) = @_;
    $self->ok_cmd( 'git', 'branch', 'develop' );
    $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'on' );
    my $id = draft( $self, $slug );
    prep( $self, $id, $target );
    verb_ok( $self, 'freeze-start', $id );
    return $id;
}

# Usage     : archived_fixture()
# Purpose   : Three archived plans and their ledger rows: P-90 in done/, P-91 in aborted/, P-92 in the
#             v1.0.0 release folder (two §3 tasks, one ticked).
# Returns   : 1
sub archived_fixture
{
    my $plan = sub {
        my ( $file, $id, $title, @body ) = @_;
        File::Path::make_path( File::Basename::dirname($file) );
        AAPP::Tests::write_text( $file, join( '', map {"$_\n"} "# 🗺️ Plan $id: $title", AAPP::Tests::field_line( 'Plan ID', $id ),
            AAPP::Tests::field_line( 'Status', '✅ Done' ), AAPP::Tests::field_line( 'Commits', '`abc12345`' ), AAPP::Tests::protocol_seed('plan'), '', @body ) );
    };
    my $row = sub { my ( $id, $link ) = @_; return "| 2026-11-17 | `$id` | [`" . ( $link =~ s{.*/}{}r ) . "`]($link) | none | `f8f5b49b` | A plan |"; };
    $plan->( '.plans/done/P90-old-done.md', 'P-90', 'Old Done' );
    my $ledger = '.plans/done/000-archive-ledger.md';
    AAPP::Tests::write_text( $ledger, AAPP::Tests::read_text($ledger) =~ s/(## ⚡ Current Unreleased Cycle\n(?:\|[^\n]*\n){2})/$1 . $row->( 'P-90', 'P90-old-done.md' ) . "\n"/er );
    $plan->( '.plans/aborted/P91-dropped.md', 'P-91', 'Dropped' );
    AAPP::Tests::write_text( '.plans/aborted/000-aborted-ledger.md', join( "\n",
        '# 🗑️ Aborted Plans Ledger', '', '| Date Aborted | Plan ID | Plan File | Target Issue | Reason | Commits |',
        '| :--- | :--- | :--- | :--- | :--- | :--- |', '| 2026-11-18 | `P-91` | [`P91-dropped.md`](P91-dropped.md) | none | Not needed | none |', '' ) );
    $plan->( '.plans/release/v1.0.0/plans/P92-released.md', 'P-92', 'Released', '## 🔨 3. Implementation Steps & Execution Checklist', '- [x] Task 1.1: first', '- [ ] Task 1.2: second' );
    AAPP::Tests::write_text( '.plans/release/v1.0.0/000-archive-ledger.md', join( "\n",
        '# 🏛️ Archival Ledger (v1.0.0)', '', '| Date Completed | Plan ID | Plan File | Target Issue | Verification Commit | Impact Summary (Repo-Relative) |',
        '| :--- | :--- | :--- | :--- | :--- | :--- |', $row->( 'P-92', 'plans/P92-released.md' ), '' ) );
    return 1;
}

# Usage     : track_init_files($self)
# Purpose   : Commits what init left untracked (and ignores .env), so worktree starts find a clean checkout.
# Returns   : 1
sub track_init_files
{
    my ($self) = @_;
    append( '.gitignore', '.env' );
    $self->ok_cmd( 'git', 'add', '-A' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'track init files', '--no-verify' );
    return 1;
}

AAPP::Tests::register_action(
    'A200',
    epoch => 'E0',
    code  => sub {
        my ($self) = @_;
        my $dir = edge( $self, 'A200' );
        File::Path::make_path($dir);
        local $ENV{AAPP_STATE_DIR} = "$dir.state";
        return $self->in_dir(
            $dir,
            sub {
                $self->init_project();
                my ( $u, $first );
                foreach my $line ( split( /\n/, AAPP::Tests::read_text('CHANGELOG.md') ) ) {
                    if ( $line =~ /^## / ) {
                        last if $u;
                        $u = $line =~ /^## \[Unreleased\]/;
                        next;
                    }
                    if ( $u && $line =~ /^- (.*)$/ ) {
                        $first = $1;
                        last;
                    }
                }
                return {
                    results => {
                        full       => status($self),
                        short      => status( $self, 'short' ),
                        short_json => status( $self, 'short', 'json' ),
                        json       => status( $self, 'json' ),
                    },
                    facts => {
                        unreleased_first   => $first,
                        changelog_untracked => $self->run_cmd( 'git', 'log', '-1', '--', 'CHANGELOG.md' )->{out} eq '' ? 1 : 0,
                    },
                };
            }
        );
    }
);

# Help: every CLI form once, on a copy of the base project, through the CLI (run_aapp). Inventory:
# .plans/pickup/salvage/help.md.
AAPP::Tests::register_action(
    'A004',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'help',
            sub {
                my %r = (
                    help_commit      => $self->run_aapp( 'help', 'commit' ),
                    help_commit_full => $self->run_aapp( 'help', 'commit', 'full' ),
                    help_nosuch      => $self->run_aapp( 'help', 'nosuch' ),
                );
                return { results => \%r, facts => {} };
            }
        );
    }
);

# The bare `plan` noun: the switchboard, and `plan <id>` leaving every tree as it was.
AAPP::Tests::register_action(
    'A003',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'plan-noun',
            sub {
                my $id = draft( $self, 'noun-plan' );
                archived_fixture();
                $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'archived fixture' );
                my $snap = sub {
                    return join( "\n", map { $self->run_cmd( 'git', @{$_} )->{out} } [ 'status', '--porcelain', '--ignored' ], [ '-C', '.plans', 'status', '--porcelain' ],
                        [ '-C', '.plans', 'rev-parse', 'HEAD' ] );
                };
                my $before = $snap->();
                my %r      = (
                    switchboard => $self->verb_call('plan'),
                    query       => $self->verb_call( 'plan', $id ),
                    unknown     => $self->verb_call( 'plan', 'P-999' ),
                    archived    => $self->verb_call( 'plan', 'P-90' ),
                    near        => $self->verb_call( 'plan', 'statuss' ),
                    extra       => $self->verb_call( 'plan', $id, 'extra' ),
                );
                return { results => \%r, facts => { same => $snap->() eq $before ? 1 : 0 } };
            }
        );
    }
);

# Plan status: the overview and a plan's detail on two drafted plans (one frozen), then a group with a
# ledger and a plan with a deviation, written as the verbs write them. Inventory:
# .plans/pickup/salvage/plan-status.md.
AAPP::Tests::register_action(
    'A002',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'plan-status',
            sub {
                my $incubating = draft( $self, 'incubating' );
                my $frozen     = draft( $self, 'frozen-one' );
                prep( $self, $frozen );
                verb_ok( $self, 'freeze', $frozen );
                my $group = draft( $self, 'ledger', 'group' );
                my %req = ( date => '2026-10-17', requester => 'P-9', path => '', heading => '' );
                AAPP::Tests::plan_change(
                    plan_file($group),
                    sub {
                        my ($doc) = @_;
                        my @r = (
                            [ 'Scope Requests', AAPP::Doc::Ledger::request_render( { %req, n => 1, path => 'src/a.sh', summary => 'needs a · b', state => 'pending' } ) ],
                            [ 'Scope Requests', AAPP::Doc::Ledger::request_render( { %req, n => 2, heading => 'Lifecycle', summary => 'text', state => 'applied' } ) ],
                            [ 'Decisions', AAPP::Doc::Ledger::decision_render( { k => 1, date => '2026-10-17', heading => 'Lifecycle', r => 2, reason => 'landing changed' } ) ],
                        );
                        $doc->sub_append( 'Amendments Ledger', @{$_} ) or die "no ledger sub-block '$_->[0]'\n" foreach @r;
                        return 1;
                    }
                );
                my $plan = draft( $self, 'deviating' );
                AAPP::Tests::plan_change(
                    plan_file($plan),
                    sub {
                        my ($doc) = @_;
                        my $steps = $doc->section_list('Implementation Steps') or die "no §3\n";
                        AAPP::Doc::insert( $steps, undef, AAPP::Doc::content_end($steps), "- [-] Task 9.1: dropped in force (DEV-1)\n", "- [-] Task 9.2: dropped, withdrawn (DEV-2)\n" );
                        $doc->add_sub( 'Blast Radius', '### Amendments' );
                        $doc->sub_append( 'Blast Radius', 'Amendments',
                            AAPP::Doc::Ledger::deviation_render( { n => 1, date => '2026-10-18', path => 'src/b.sh', why => 'kept the old reader' } ) );
                        return $doc->sub_append( 'Blast Radius', 'Amendments',
                            AAPP::Doc::Ledger::deviation_render( { n => 2, date => '2026-10-18', path => '', why => 'logged by mistake', state => 'withdrawn: not a departure' } ) );
                    }
                );
                append( plan_file($plan), '', '## 🔍 7. Implementation Review',
                    AAPP::Doc::Plan::finding_render( { n => 1, text => '2026-10-19 · Claude · `src/b.sh` · reads twice', state => 'open' } ),
                    AAPP::Doc::Plan::finding_render( { n => 2, text => '2026-10-19 · Claude · a stale line', state => 'done' } ),
                    '', '## 🧩 8. Review Fixes', AAPP::Doc::Plan::fix_render( { n => 1, done => 0, task => 'read once' } ),
                    AAPP::Doc::Plan::fix_render( { n => 2, done => 1, task => 'drop the line' } ) );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'ledger fixture' );
                my $member = draft( $self, 'member-one', 'group', $group );
                AAPP::Tests::plan_change(
                    plan_file($group),
                    sub {
                        my ($doc) = @_;
                        $doc->sub_append( 'Amendments Ledger', 'Scope Requests',
                            AAPP::Doc::Ledger::request_render( { %req, requester => $member, n => 3, path => 'src/m.sh', summary => 'needs m', state => 'pending' } ) );
                        return $doc->sub_append( 'Amendments Ledger', 'Scope Requests',
                            AAPP::Doc::Ledger::request_render( { %req, requester => $member, n => 4, path => 'src/n.sh', summary => 'needs n', state => 'committed' } ) );
                    }
                );
                AAPP::Tests::plan_change(
                    plan_file($member),
                    sub {
                        my ($doc) = @_;
                        $doc->add_sub( 'Blast Radius', '### Amendments' );
                        return $doc->sub_append( 'Blast Radius', 'Amendments',
                            AAPP::Doc::Ledger::deviation_render( { n => 1, date => '2026-10-18', path => 'src/c.sh', why => 'kept the member reader' } ) );
                    }
                );
                my $holder = draft( $self, 'holder' );
                AAPP::Tests::plan_set( plan_file($holder), Status => '⚡ In Development' );
                my $stuck = draft( $self, 'stuck' );
                AAPP::Tests::plan_set( plan_file($stuck), Status => '🟥 BLOCKED', 'Blocked On' => '#101 (was 🟣 Under Review)' );
                $self->ok_cmd( 'git', 'config', 'aapp.planState.awaiting-review', '👀|Awaiting Review|👀 Awaiting External Review|35' );
                my $waiting = draft( $self, 'waiting' );
                AAPP::Tests::plan_set( plan_file($waiting), Status => '👀 Awaiting Review' );
                my $head = $self->ok_cmd( 'git', 'rev-parse', '--short=8', 'HEAD' )->{out} =~ s/\s+\z//r;
                AAPP::Tests::plan_set( plan_file($incubating), Commits => "`$head`, `deadbee`", Base => "`$head` (main)" );
                $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'status fixture' );
                verb_ok( $self, 'plan', 'queue', $frozen, 'top' );
                verb_ok( $self, 'plan', 'queue', $plan );
                verb_ok( $self, 'plan', 'queue', $incubating );
                archived_fixture();
                $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'archived fixture' );
                my $call = sub { return $self->verb_call( 'plan', @_ ) };
                my %ids = ( incubating => $incubating, frozen => $frozen, group => $group, member => $member, deviating => $plan, holder => $holder, stuck => $stuck, waiting => $waiting, head => $head );
                my %r = (
                    overview        => $call->('list'),
                    overview_json   => $call->( 'list', 'json' ),
                    queue           => $call->( 'list', 'queue' ),
                    queue_json      => $call->( 'list', 'queue', 'json' ),
                    bare            => $call->('status'),
                    summary         => $call->( 'status', $incubating ),
                    detail          => $call->( 'status', $incubating, 'targets' ),
                    tokens          => $call->( 'status', $incubating, 'tasks', 'questions', 'commits' ),
                    all             => $call->( 'status', $incubating, 'all' ),
                    json            => $call->( 'status', $incubating, 'json' ),
                    json_token      => $call->( 'status', $incubating, 'tasks', 'json' ),
                    frozen_json     => $call->( 'status', $frozen, 'commits', 'json' ),
                    members_refused => $call->( 'status', $incubating, 'members' ),
                    unknown         => $call->( 'status', 'P-999' ),
                    group           => $call->( 'status', $group, 'amendments' ),
                    group_summary   => $call->( 'status', $group ),
                    group_members   => $call->( 'status', $group, 'members' ),
                    member          => $call->( 'status', $member ),
                    member_targets  => $call->( 'status', $member, 'targets' ),
                    member_json     => $call->( 'status', $member, 'targets', 'json' ),
                    deviating       => $call->( 'status', $plan, 'amendments' ),
                    deviating_sum   => $call->( 'status', $plan ),
                    dropped         => $call->( 'status', $plan, 'tasks' ),
                    dropped_json    => $call->( 'status', $plan, 'tasks', 'json' ),
                    review          => $call->( 'status', $plan, 'review' ),
                    blocked         => $call->( 'status', $stuck ),
                    done            => $call->( 'status', 'P-90' ),
                    done_json       => $call->( 'status', 'P-90', 'json' ),
                    aborted         => $call->( 'status', 'P-91' ),
                    release         => $call->( 'status', 'P-92', 'tasks' ),
                );
                return { results => \%r, facts => \%ids };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A201',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'adoption-open',
            sub {
                AAPP::Tests::write_text( '.plans/adoption.md',
                    "# 📋 Adoption Checklist\n- [ ] `[TEST-TASK]` Test open task → MANUAL: Overview\n- [x] `[DONE-TASK]` Done task → MANUAL: Overview\n" );
                return { results => { full => status($self) } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A202',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'adoption-none',
            sub {
                AAPP::Tests::write_text( '.plans/adoption.md',
                    "# 📋 Adoption Checklist\n- [x] `[TEST-TASK]` Test open task → MANUAL: Overview\n- [x] `[DONE-TASK]` Done task → MANUAL: Overview\n" );
                return { results => { full => status($self) } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A203',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'group',
            sub {
                my $gid = draft( $self, 'grouped', 'group' );
                my $mid = draft( $self, 'in-group', 'group', $gid );
                return { results => { full => status($self) }, facts => { group => $gid, member => $mid } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A204',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'worktree',
            sub {
                track_init_files($self);
                my $id   = worktree_plan( $self, 'shown-wt', 'shown.py' );
                my $file = plan_file($id) =~ s{^.*/}{}r;
                return { results => { full => status($self) }, facts => { id => $id, file => $file } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A205',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario( $self, 'pillars', sub { pillar_fixture($self); return { results => { full => status($self) } }; } );
    }
);

AAPP::Tests::register_action(
    'A206',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'width',
            sub {
                pillar_fixture($self);
                track_init_files($self);
                $self->ok_cmd( 'git', 'config', 'aapp.planWorktreePath', '.workspace/a-long-plan-folder-{id}' );
                my $id = worktree_plan( $self, 'wide-plan', 'wide.py' );
                $self->ok_cmd( 'git', 'config', 'aapp.statusOutputWidth', '60' );
                return { results => { full => status($self) }, facts => { id => $id } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A207',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'pickup-records',
            sub {
                File::Path::make_path('.plans/pickup');
                AAPP::Tests::write_text( '.plans/pickup/kept.md', "notes\n" );
                append( '.plans/pickup.md',
                    '- [ ] Config CLI (`aapp config: set`): manage keys',
                    '- [ ] an entry left without a title',
                    '- [ ] Linked Idea: see `.plans/pickup/kept.md` and `.plans/pickup/gone.md`.' );
                return { results => { json => status( $self, 'json' ) } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A208',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'thirty',
            sub {
                thirty_added($self);
                my $thirty = status($self);
                cl_add( $self, 'Fixed', 'A fix that landed last.' );
                return { results => { thirty => $thirty, after_fix => status($self) } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A209',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'newest-first',
            sub {
                cl_add( $self, 'Added',   'Entry one.' );
                cl_add( $self, 'Fixed',   'Entry two.' );
                cl_add( $self, 'Changed', 'Entry three.' );
                return { results => { full => status($self) } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A210',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'removed',
            sub {
                cl_add( $self, 'Fixed', 'Removed later.' );
                cl_add( $self, 'Fixed', 'Worded first.' );
                AAPP::Tests::write_text( 'CHANGELOG.md', AAPP::Tests::read_text('CHANGELOG.md') =~ s/^- Removed later\.\n//mr );
                $self->ok_cmd( 'git', 'commit', '-qam', 'docs: drop an entry', '--no-verify' );
                AAPP::Tests::write_text( 'CHANGELOG.md', AAPP::Tests::read_text('CHANGELOG.md') =~ s/^- Worded first\.$/- Worded again./mr );
                $self->ok_cmd( 'git', 'commit', '-qam', 'docs: reword', '--no-verify' );
                return { results => { full => status($self) } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A211',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario( $self, 'wrapped', sub { cl_add( $self, 'Changed', words( 'lengthy', 40 ) ); return { results => { full => status($self) } }; } );
    }
);

AAPP::Tests::register_action(
    'A212',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'history',
            sub {
                $self->ok_cmd( 'git', 'add', 'CHANGELOG.md' );
                $self->ok_cmd( 'git', 'commit', '-qm', 'docs: track the changelog', '--no-verify' );
                cl_add( $self, 'Fixed', 'Tagged entry (P-7)' );
                my $sha = $self->ok_cmd( 'git', 'log', '-1', '--format=%H %ad', '--date=short' )->{out} =~ s/\s+\z//r;
                my ( $full, $day ) = split( / /, $sha );
                return { results => { json => status( $self, 'json' ) }, facts => { sha => $full, day => $day } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A213',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario( $self, 'pickup-capped', sub { append( '.plans/pickup.md', map {"- [ ] Idea $_: text $_."} 1 .. 6 ); return { results => { full => status($self) } }; } );
    }
);

AAPP::Tests::register_action(
    'A214',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario( $self, 'pickup-bounded', sub { new_idea( '- [ ] Large Idea: ' . words( 'detail', 90 ) ); return { results => { full => status($self) } }; } );
    }
);

AAPP::Tests::register_action(
    'A215',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'pickup-title',
            sub {
                $self->ok_cmd( 'git', 'config', 'aapp.pickupTitleMax', '150' );
                new_idea( '- [ ] ' . words( 'Titleword', 14 ) . ': short text.' );
                return { results => { full => status($self) } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A216',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'pickup-files',
            sub {
                File::Path::make_path('.plans/pickup');
                AAPP::Tests::write_text( '.plans/pickup/linked-notes.md', "notes\n" );
                new_idea( '- [ ] Linked Idea: see `.plans/pickup/linked-notes.md`.', '- [ ] an idea without a title' );
                return { results => { full => status($self) } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A217',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'limits',
            sub {
                cl_add( $self, 'Added', "Entry $_." ) for 1 .. 3;
                append( '.plans/pickup.md', map { "- [ ] Idea $_: " . words( 'detail', 90 ) } 1 .. 3 );
                $self->ok_cmd( 'git', 'config', 'aapp.statusItemsMax', '2' );
                $self->ok_cmd( 'git', 'config', 'aapp.statusTextMax',  '50' );
                my $capped = status($self);
                $self->ok_cmd( 'git', 'config', 'aapp.statusItemsMax', 'many' );
                my $word = status($self);
                $self->ok_cmd( 'git', 'config', '--unset', 'aapp.statusItemsMax' );
                $self->ok_cmd( 'git', 'config', 'aapp.statusTextMax', '0' );
                return { results => { capped => $capped, items_word => $word, text_zero => status($self) } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A218',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'amendments',
            sub {
                track_init_files($self);
                $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'on' );
                $self->ok_cmd( 'git', 'config', 'aapp.commitMode',    'microcommits' );
                my $gid = draft( $self, 'amg', 'group' );
                prep( $self, $gid );
                verb_ok( $self, 'freeze', $gid );
                my $branch = $self->ok_cmd( 'git', 'rev-parse', '--abbrev-ref', 'HEAD' )->{out} =~ s/\s+\z//r;
                verb_ok( $self, 'start', $gid, 'base', $branch );
                my $mid = draft( $self, 'amg-m', 'group', $gid );
                prep( $self, $mid, 'amg-m.sh' );
                verb_ok( $self, 'freeze-start', $mid );
                my $wt     = Cwd::getcwd() . '/.workspace/P' . ( $mid =~ s/^P-//r );
                my $member = $self->in_dir(
                    $wt,
                    sub {
                        verb_ok( $self, 'amend', 'request', $mid, 'file', 'src/helper.sh', 'helper' );
                        return status($self);
                    }
                );
                return { results => { full => status($self), json => status( $self, 'json' ), member => $member }, facts => { group => $gid, member => $mid } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A219',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'progress',
            sub {
                track_init_files($self);
                $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'on' );
                AAPP::Tests::plan_write(
                    '.plans/current/P1-sample.md',
                    AAPP::Tests::plan_fixture(
                        '🗺️ Plan P-1: Sample Plan',
                        [ 'Plan ID' => 'P-1', Status => '⚡ In Development' ],
                        [ '## 2. Blueprint', 'Some text with - [ ] not in section 3.' ],
                        [ 'Implementation Steps', '- [ ] Task 1', '- [x] Task 2', '- [X] Task 3', '- [ ] Task 4', '- [ ] Task 5' ],
                        [ '## 💥 4. Blast Radius', '- [x] file1.sh', '- [ ] file2.sh' ],
                        [ '## ❓ 5. Open Questions', '* [ ] Question 1' ]
                    )
                );
                AAPP::Tests::plan_write(
                    '.plans/current/P2-group.md',
                    AAPP::Tests::plan_fixture(
                        '🧩 Group Plan P-2: Sample Group',
                        [ 'Plan ID' => 'P-2', Members => 'P-10, P-11, P-12', Status => '🟣 Under Review' ],
                        [ '## 3. Tasks', '- [ ] should not count for group' ]
                    )
                );
                File::Path::make_path('.plans/done');
                AAPP::Tests::plan_write( $_, '' )
                    for qw(.plans/done/P10-member-ten.md .plans/current/P11-member-eleven.md .plans/done/P12-member-twelve.md .plans/current/P12-member-twelve.md);
                AAPP::Tests::plan_write( '.plans/current/P3-review.md',
                    AAPP::Tests::plan_fixture( '🗺️ Plan P-3: Under Review Plan', [ 'Plan ID' => 'P-3', Status => '🟣 Under Review' ], [ '## 3. Implementation Steps', '- [ ] Task 1', '- [ ] Task 2' ] ) );
                AAPP::Tests::plan_write( '.plans/current/P4-notasks.md',
                    AAPP::Tests::plan_fixture( '🗺️ Plan P-4: No Tasks', [ 'Plan ID' => 'P-4', Status => '⚡ In Development' ], [ '## 1. Context', 'No tasks section.' ] ) );
                my %p = map { ( "p$_" => $self->lib_call( 'state', 'plan_progress', glob(".plans/current/P$_-*.md") ) ) } 1, 2, 4;
                return { results => { %p, full => status($self), json => status( $self, 'json' ) } };
            }
        );
    }
);

# Signing required while commits here would not be signed, with an unsigned local commit (P-148).
AAPP::Tests::register_action(
    'A220',
    epoch   => 'E0',
    depends => ['A200'],
    code    => sub {
        my ($self) = @_;
        return scenario(
            $self,
            'signing',
            sub {
                $self->ok_cmd( 'git', 'config', 'commit.gpgsign', 'false' );
                $self->commit_in( '.', 'unsigned.txt', "u\n", 'unsigned work' );
                $self->ok_cmd( 'git', 'config', 'aapp.requireGpgSigning', 'true' );
                my %r = ( full => status($self), short => status( $self, 'short' ), plans => status( $self, 'plans' ) );
                $self->ok_cmd( 'git', 'config', 'aapp.requireGpgSigning', 'false' );
                $r{off} = status($self);
                return { results => \%r };
            }
        );
    }
);

1;
