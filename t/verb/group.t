package AAPP::T::Verb::Group;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd             ();
use File::Path      ();
use AAPP::Doc::Plan ();
use AAPP::JSON      ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/group.md. Run alone: perl -Ilib t/verb/group.t

# The group of the fixture.
my $GROUP = '.plans/current/P10-pipeline.md';

# The tests that read an action's snapshot (t/actions/E1.pm).
our %NEEDS = (
    ( map { ( $_ => ['A015'] ) } qw(test_group_draft_writes_refine_checklist test_draft_group_scaffolds_group_plan test_draft_writes_landing_feature test_draft_group_carries_its_ledger) ),
    ( map { ( $_ => ['A070'] ) } qw(test_group_start_cuts_feature_branch_from_parent test_group_start_refuses_missing_branch test_group_start_provisions_no_worktree) ),
    test_groups_do_not_nest => ['A072'],
);

# Usage     : my $c = case($self, 'A070', 'develop')
# Purpose   : A start case of an action: its facts with the call's exit and its whole output.
# Returns   : The hash.
sub case
{
    my ( $self, $id, $name ) = @_;
    my $snap = $self->action($id);
    my $r    = $snap->{results}{$name} // die AAPP::Tests::where() . ": $id has no call '$name'\n";
    return { %{ $snap->{facts}{$name} }, exit => $r->{exit}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

# Usage     : started($self, $case)  /  my $v = value_of($case, 'Base')
# Purpose   : A start case that succeeded (exit 0, in development); a header field of the case's plan text.
# Returns   : 1 / the value ('' when absent).
sub started
{
    my ( $self, $c ) = @_;
    $self->true_or_die( $c->{exit} == 0, "$c->{id}: exit 0", $c->{all} );
    $self->eq_or_die( value_of( $c, 'Status' ), '⚡ In Development', "$c->{id}: in development" );
    return 1;
}

sub value_of { my ( $c, $field ) = @_; return AAPP::Tests::text_value( $c->{text}, $field ) // ''; }

# Usage     : my $facts = facts($self, 'A015')  /  my $r = call($self, 'A015', 'draft')
# Purpose   : An action's facts, or one named call of it ('all' holds stdout and stderr).
# Returns   : The hash.
sub facts { my ( $self, $id ) = @_; return $self->action($id)->{facts}; }

sub call
{
    my ( $self, $id, $name ) = @_;
    my $r = $self->action($id)->{results}{$name} // die AAPP::Tests::where() . ": $id has no call '$name'\n";
    return { %{$r}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    return 1;
}

# Usage     : seed_group($self [, \%status [, \%opt]])
# Purpose   : Group P-10 with five members in §3 order: P-2 done (done/), P-3 in development in its
#             worktree, P-4 blocked on #7, P-5 under review, P-6 released (release/v1.0.0/plans/); the
#             Status of a member may be given in its place. %opt: members (the Members field), arch (the
#             Architecture & Codemap lines), requests (more request lines), no_delimiter, landing (the
#             Landing field; 'parent' records Feature Branch none).
# Returns   : 1
sub seed_group
{
    my ( $self, $status, $opt ) = @_;
    $status //= {};
    $opt    //= {};
    my @members = (
        [ 2, 'reader',  'done',                    '✅ Done',             [ Commits => '`abc12345`' ], 'the reader' ],
        [ 3, 'writer',  'current',                 '⚡ In Development',   [ Worktree => '.workspace/P3 (plan/P3-writer)' ], 'the writer' ],
        [ 4, 'blocked', 'current',                 '🟥 BLOCKED',          [ 'Blocked On' => '#7 (was 🔷 Frozen)' ], 'the blocked one' ],
        [ 5, 'pending', 'current',                 '🟣 Under Review',     [], 'the pending one' ],
        [ 6, 'shipped', 'release/v1.0.0/plans',    '✅ Done',             [ Commits => '`def67890`' ], 'the shipped one' ],
    );
    my @lines = ( 'Members run in order.', '' );
    foreach my $m (@members) {
        my ( $n, $slug, $dir, $st, $extra, $desc ) = @{$m};
        push @lines, scalar( grep { $_->[0] <= $n } @members ) . ". **P-$n** (`P$n-$slug.md`): $desc";
        AAPP::Tests::plan_write( ".plans/$dir/P$n-$slug.md",
            AAPP::Tests::plan_fixture( "Plan P-$n: " . ucfirst($slug), [ 'Target Issue / Milestone' => 'none', 'Plan ID' => "P-$n", Status => $status->{"P-$n"} // $st, @{$extra}, Group => 'P-10' ], [ 'Technical Blueprint', 'Text.' ] ) );
    }
    AAPP::Tests::plan_write(
        $GROUP,
        AAPP::Tests::plan_fixture(
            'Group Plan P-10: Pipeline',
            [   'Plan ID' => 'P-10', Status => '⚡ In Development', Base => '`aaaa1111` (main)',
                'Feature Branch' => ( ( $opt->{landing} // '' ) eq 'parent' ? 'none' : 'feature/pipeline' ),
                ( defined $opt->{landing} ? ( Landing => $opt->{landing} ) : () ),
                Members => $opt->{members} // 'P-2, P-3, P-4, P-5, P-6'
            ],
            [ '## 1. Goal',                 'The goal.' ],
            [ '## 2. Shared Decisions',     'A decision.' ],
            [ '## 3. Members & Order',      @lines ],
            [   '## Architecture & Codemap', @{ $opt->{arch} // [ '### ARCHITECTURE.md', 'No changes.', '', '### .agents/CODEMAP.md', 'No changes.' ] },
                $opt->{no_delimiter} ? () : ( '', '<!-- AAPP-GROUP-SPEC:END -->' )
            ],
            [ 'Blast Radius',               $AAPP::Doc::Plan::TARGETS_HEADING, AAPP::Doc::Plan::target_render( { path => 'ARCHITECTURE.md' } ) ],
            [   '## 📋 Amendments Ledger', '### Scope Requests', '- **R1** 2026-11-03 · P-3 · `src/x.py` · a file — approved (Dev)', @{ $opt->{requests} // [] },
                '', '### Decisions', '- **D1** 2026-11-04 · § 2. Shared Decisions · R1 · a decision recorded'
            ],
            [ 'Change Log',                 '* **2026-11-01:** Group drafted.' ]
        )
    );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'plan(draft): seed group fixture' );
    return 1;
}

# Usage     : my $r = group($self, @args)
# Purpose   : 'aapp group …' through the dispatcher, with 'all' (stdout and stderr together).
# Returns   : The call's result.
sub group
{
    my ( $self, @args ) = @_;
    my $r = $self->verb_call( 'group', @args );
    $r->{all} = ( $r->{out} // '' ) . ( $r->{err} // '' );
    return $r;
}

sub test_bare_group_runs_info
{
    my ($self) = @_;
    seed_group($self);
    my $bare = group( $self, 'P-10' );
    my $info = group( $self, 'info', 'P-10' );
    $self->eq_or_die( $bare->{exit}, 0, 'the bare group id runs', $bare->{all} );
    $self->eq_or_die( $bare->{out}, $info->{out}, 'the same board as group info' );
    my $help = group($self);
    $self->eq_or_die( $help->{exit}, 0, 'a bare noun exits 0' );
    $self->match_or_die( $help->{out}, qr/aapp group <word>: info, .*; see 'aapp help group'/, 'it answers the advisory' );
    return 1;
}

sub test_info_board_order_and_tails
{
    my ($self) = @_;
    seed_group($self);
    my $r = group( $self, 'P-10' );
    my @rows = grep { /^\s+[0-9]+\. / } split( /\n/, $r->{out} );
    $self->eq_or_die( join( ',', map { /(P-[0-9]+)/ ? $1 : '?' } @rows ), 'P-2,P-3,P-4,P-5,P-6', 'rows in §3 order', $r->{out} );
    $self->match_or_die( $rows[0], qr/Done\s+reader\s+done\/ abc12345$/,                        'done: archive folder and commit' );
    $self->match_or_die( $rows[1], qr/In Development\s+writer\s+\.workspace\/P3$/,              'in development: its worktree' );
    $self->match_or_die( $rows[2], qr/BLOCKED\s+blocked\s+blocked on #7$/,                      'blocked: the blocking issue' );
    $self->match_or_die( $rows[3], qr/Under Review\s+pending\s+current\/$/,                     'under review: current/' );
    $self->match_or_die( $r->{out}, qr/Progress: 2\/5 members completed \(40%\)/,               'the progress' );
    $self->match_or_die( $r->{out}, qr/Next in pipeline: P-5 \(pending\)/,                      'the next member' );
    return 1;
}

sub test_info_status_by_name_not_glyph
{
    my ($self) = @_;
    seed_group( $self, { 'P-3' => '🟢 In Development', 'P-5' => 'Under Review' } );
    my $r = group( $self, 'P-10', 'json' );
    my ( undef, $doc ) = AAPP::JSON::decode( $r->{out} );
    my %status = map { ( $_->{id} => "$_->{status}|$_->{tail}" ) } @{ $doc->{members} };
    $self->eq_or_die( $status{'P-3'}, 'In Development|.workspace/P3', 'another glyph changes nothing', $r->{out} );
    $self->eq_or_die( $status{'P-5'}, 'Under Review|current/',        'no glyph changes nothing' );
    $self->eq_or_die( $doc->{next}, 'P-5', 'the next member read by name' );
    return 1;
}

sub test_info_finds_done_and_released_members
{
    my ($self) = @_;
    seed_group($self);
    my ( undef, $doc ) = AAPP::JSON::decode( group( $self, 'P-10', 'json' )->{out} );
    my %where = map { ( $_->{id} => $_->{location} ) } @{ $doc->{members} };
    $self->eq_or_die( "$where{'P-2'}|$where{'P-6'}", 'done|release/v1.0.0', 'found in done/ and release/*/plans/' );
    $self->eq_or_die( "$doc->{done}/$doc->{total}", '2/5', 'and counted' );
    return 1;
}

sub test_info_verbose_shows_descriptions
{
    my ($self) = @_;
    seed_group($self);
    my $plain   = group( $self, 'P-10' )->{out};
    my $verbose = group( $self, 'info', 'P-10', 'verbose' )->{out};
    $self->true_or_die( index( $plain, 'the writer' ) < 0, 'no description without verbose', $plain );
    $self->match_or_die( $verbose, qr/P-3 .*\n\s+the writer\n/, 'verbose adds each description under its row' );
    return 1;
}

sub test_next_names_first_unstarted
{
    my ($self) = @_;
    seed_group($self);
    my $r = group( $self, 'next', 'P-10' );
    $self->eq_or_die( $r->{exit}, 0, 'next runs', $r->{all} );
    $self->match_or_die( $r->{all}, qr/Next in P-10: P-5 \(pending\), Under Review\./, 'the first member not started and not blocked' );
    return 1;
}

sub test_next_none_left
{
    my ($self) = @_;
    seed_group( $self, { 'P-4' => '✅ Done', 'P-5' => '⚡ In Development' } );
    my $r = group( $self, 'next', 'P-10' );
    $self->eq_or_die( $r->{exit}, 0, 'next runs', $r->{all} );
    $self->match_or_die( $r->{all}, qr/No member of P-10 is left to start\./, 'says when none is left' );
    my ( undef, $doc ) = AAPP::JSON::decode( group( $self, 'next', 'P-10', 'json' )->{out} );
    $self->eq_or_die( $doc->{next}, '', 'and gives no member' );
    return 1;
}

# Usage     : my %kinds = findings($self, @args)
# Purpose   : The findings of 'group check P-10 json', by kind, each kind's texts joined by ' | '.
# Returns   : The hash.
sub findings
{
    my ($self) = @_;
    my $r = group( $self, 'check', 'P-10', 'json' );
    my ( undef, $doc ) = AAPP::JSON::decode( $r->{out} );
    die "check gave no document: $r->{all}\n" if ref($doc) ne 'HASH';
    my %kinds;
    push @{ $kinds{ $_->{kind} } }, $_->{text} foreach @{ $doc->{findings} };
    return map { ( $_ => join( ' | ', @{ $kinds{$_} } ) ) } keys %kinds;
}

sub test_check_header_order_mismatch
{
    my ($self) = @_;
    seed_group( $self, {}, { members => 'P-3, P-2, P-4, P-5, P-6' } );
    my %f = findings($self);
    $self->eq_or_die( $f{members}, '* **Members:** lists P-3, P-2, P-4, P-5, P-6; §3 orders P-2, P-3, P-4, P-5, P-6', 'the header and §3 out of step' );
    return 1;
}

sub test_check_orphans
{
    my ($self) = @_;
    seed_group( $self, { 'P-5' => '🟣 Under Review' } );
    AAPP::Tests::plan_write( '.plans/current/P7-stray.md',
        AAPP::Tests::plan_fixture( 'Plan P-7: Stray', [ 'Target Issue / Milestone' => 'none', 'Plan ID' => 'P-7', Status => '🟣 Under Review', Group => 'P-10' ], [ 'Technical Blueprint', 'Text.' ] ) );
    my $p5 = AAPP::Tests::read_text('.plans/current/P5-pending.md') =~ s/\* \*\*Group:\*\* P-10/* **Group:** P-99/r;
    AAPP::Tests::plan_hand_edit( '.plans/current/P5-pending.md', $p5 );
    my %f = findings($self);
    $self->match_or_die( $f{orphan}, qr/P-5 is in the roster but does not name P-10 in its Group field/, 'a member not naming the group back' );
    $self->match_or_die( $f{orphan}, qr/P-7 names P-10 in its Group field but is not in its roster/,       'a plan naming the group outside its roster' );
    return 1;
}

sub test_check_dangling_leases
{
    my ($self) = @_;
    seed_group( $self, {}, { requests => [ '- **R2** 2026-11-05 · P-2 · `src/y.py` · left open — approved (Dev)' ] } );
    my %f = findings($self);
    $self->eq_or_die( $f{lease}, 'R2 of archived P-2 still holds `src/y.py` (approved)', "an archived member's open file request; an open member's is no finding" );
    return 1;
}

sub test_check_pre_done_readiness
{
    my ($self) = @_;
    seed_group( $self, {}, { arch => [ '### ARCHITECTURE.md', '<!-- aapp-base: 0000 -->', '````markdown', '## Gone Section', 'text', '````', '', '### .agents/CODEMAP.md', 'No changes.' ] } );
    my %f = findings($self);
    $self->eq_or_die( $f{open}, 'P-3 is not done (In Development) | P-4 is not done (BLOCKED) | P-5 is not done (Under Review)', 'the members not done' );
    $self->match_or_die( $f{drift} // '', qr/ARCHITECTURE\.md: '## Gone Section' is no longer in the file/, 'a section the file no longer holds' );
    return 1;
}

sub test_info_shows_landing_branch
{
    my ($self) = @_;
    seed_group($self);
    $self->match_or_die( group( $self, 'P-10' )->{out}, qr/^   Landing: feature, on feature\/pipeline$/m, 'a feature group names its feature branch' );
    seed_group( $self, {}, { landing => 'parent' } );
    my $r = group( $self, 'P-10' );
    $self->match_or_die( $r->{out}, qr/^   Landing: parent, on main$/m, 'a parent group names its parent', $r->{out} );
    my ( undef, $doc ) = AAPP::JSON::decode( group( $self, 'P-10', 'json' )->{out} );
    $self->eq_or_die( join( ',', map { $doc->{$_} // '<undef>' } qw(landing landing_branch feature_branch) ), 'parent,main,none', 'the JSON names the landing and its branch' );
    return 1;
}

sub test_check_parent_group_has_no_branch_finding
{
    my ($self) = @_;
    seed_group($self);
    my %f = findings($self);
    $self->match_or_die( $f{branch} // '', qr/feature branch 'feature\/pipeline' does not exist/, 'a feature group without its feature branch is reported' );
    seed_group( $self, {}, { landing => 'parent' } );
    %f = findings($self);
    $self->true_or_die( !defined $f{branch}, 'a parent group has no missing feature branch finding', join( ' | ', %f ) );
    return 1;
}

sub test_list_shows_landing
{
    my ($self) = @_;
    seed_group( $self, {}, { landing => 'parent' } );
    archived_group( $self, 'done', 'P-20', 'Old Group' );
    my $r = group( $self, 'list', 'all' );
    $self->match_or_die( $r->{out}, qr/^P-10\s+In Development\s+parent\s+2\/5\s+Pipeline$/m, 'a parent group shows parent', $r->{out} );
    $self->match_or_die( $r->{out}, qr/^P-20\s+Done\s+feature\s+0\/0\s+Old Group \[done\]$/m, 'a group without the field shows feature' );
    my ( undef, $doc ) = AAPP::JSON::decode( group( $self, 'list', 'json' )->{out} );
    $self->eq_or_die( join( ',', map { "$_->{id}=$_->{landing}" } @{ $doc->{groups} } ), 'P-10=parent', 'each group carries its landing' );
    return 1;
}

sub test_spec_suppresses_requests_and_change_log
{
    my ($self) = @_;
    seed_group($self);
    my $r = group( $self, 'spec', 'P-10' );
    $self->eq_or_die( $r->{exit}, 0, 'spec runs', $r->{all} );
    $self->match_or_die( $r->{out}, qr/^## 1\. Goal\nThe goal\./m, 'the specification' );
    $self->match_or_die( $r->{out}, qr/## Approved Decisions\n- \*\*D1\*\* 2026-11-04 · § 2\. Shared Decisions · R1 · a decision recorded\n\z/, 'then the D lines' );
    foreach my $absent ( '**R1**', 'Group drafted', 'Blast Radius', 'AAPP-GROUP-SPEC:END' ) {
        $self->true_or_die( index( $r->{out}, $absent ) < 0, "no '$absent'", $r->{out} );
    }
    return 1;
}

sub test_spec_json_envelope
{
    my ($self) = @_;
    seed_group($self);
    my ( undef, $doc ) = AAPP::JSON::decode( group( $self, 'spec', 'P-10', 'json' )->{out} );
    $self->eq_or_die( join( ',', grep { exists $doc->{$_} } qw(goal shared_decisions members architecture_and_codemap decisions) ), 'goal,shared_decisions,members,architecture_and_codemap,decisions', 'the five fields' );
    $self->eq_or_die( "$doc->{goal}|$doc->{shared_decisions}|" . scalar( @{ $doc->{members} } ) . "|$doc->{decisions}[0]{k}", 'The goal.|A decision.|5|1', 'their values' );
    return 1;
}

sub test_spec_refuses_missing_delimiter
{
    my ($self) = @_;
    seed_group( $self, {}, { no_delimiter => 1 } );
    my $r = group( $self, 'spec', 'P-10' );
    $self->eq_or_die( $r->{exit}, 1, 'refused' );
    $self->match_or_die( $r->{all}, qr/P-10: the group plan has no <!-- AAPP-GROUP-SPEC:END --> line/, 'the delimiter named' );
    return 1;
}

# Usage     : archived_group('done', 'P-20', 'Old Group')
# Purpose   : A finished group plan in an archive folder, committed.
# Returns   : 1
sub archived_group
{
    my ( $self, $dir, $id, $title ) = @_;
    my $n = $id =~ s/^P-//r;
    AAPP::Tests::plan_write( ".plans/$dir/P$n-" . lc( $title =~ s/ /-/gr ) . '.md',
        AAPP::Tests::plan_fixture( "Group Plan $id: $title", [ 'Plan ID' => $id, Status => '✅ Done', 'Feature Branch' => 'none', Members => 'none' ], [ '## 1. Goal', 'Old.' ] ) );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', "archive $id" );
    return 1;
}

sub test_list_current_groups
{
    my ($self) = @_;
    seed_group($self);
    archived_group( $self, 'done', 'P-20', 'Old Group' );
    my $r = group( $self, 'list' );
    $self->eq_or_die( $r->{exit}, 0, 'list runs', $r->{all} );
    $self->match_or_die( $r->{out}, qr/^P-10\s+In Development\s+feature\s+2\/5\s+Pipeline$/m, 'the group in current/ with its progress' );
    $self->true_or_die( index( $r->{out}, 'P-20' ) < 0, 'no archived group', $r->{out} );
    return 1;
}

sub test_list_all_with_release_tags
{
    my ($self) = @_;
    seed_group($self);
    archived_group( $self, 'done',                 'P-20', 'Old Group' );
    archived_group( $self, 'release/v1.0.0/plans', 'P-21', 'Shipped Group' );
    my $r = group( $self, 'list', 'all' );
    $self->match_or_die( $r->{out}, qr/^P-20\s+Done\s+feature\s+0\/0\s+Old Group \[done\]$/m,          'done/ added' );
    $self->match_or_die( $r->{out}, qr/^P-21\s+Done\s+feature\s+0\/0\s+Shipped Group \[v1\.0\.0\]$/m, 'a released group tagged with its release' );
    return 1;
}

# Usage     : seed_membership($self)
# Purpose   : P-1 (📝, no group), P-2 (⚡), group P-10 in development with members P-3 (📝) and P-4 (📝) in
#             §3, and group P-11 (📝, no members), committed.
# Returns   : 1
sub seed_membership
{
    my ($self) = @_;
    my @plan = ( 'Target Issue / Milestone' => 'none', Base => 'none' );
    my $plan = sub {
        my ( $n, $slug, $status, @more ) = @_;
        AAPP::Tests::plan_write( ".plans/current/P$n-$slug.md", AAPP::Tests::plan_fixture( "Plan P-$n: " . ucfirst($slug), [ @plan, 'Plan ID' => "P-$n", Status => $status, @more ] ) );
    };
    $plan->( 1, 'solo',    '📝 Refining' );
    $plan->( 2, 'started', '⚡ In Development' );
    $plan->( 3, 'three',   '📝 Refining', Group => 'P-10' );
    $plan->( 4, 'four',    '📝 Refining', Group => 'P-10' );
    my $group = sub {
        my ( $n, $slug, $status, $members, @order ) = @_;
        AAPP::Tests::plan_write(
            ".plans/current/P$n-$slug.md",
            AAPP::Tests::plan_fixture(
                "Group Plan P-$n: " . ucfirst($slug),
                [ 'Plan ID' => "P-$n", Status => $status, Base => 'none', Members => $members ],
                [ '## 1. Goal',              'Goal.' ],
                [ '## 3. Members & Order',   'Members in order.', '', @order ],
                [ '## 📋 Amendments Ledger', '### Scope Requests', '', '### Decisions' ]
            )
        );
    };
    $group->( 10, 'group', '⚡ In Development', 'P-3, P-4', '1. **P-3** (`P3-three.md`): the third', '2. **P-4** (`P4-four.md`): the fourth' );
    $group->( 11, 'other', '📝 Refining', 'none' );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'plan(draft): seed membership fixture' );
    return 1;
}

# Usage     : my $sha = plans_head($self)
# Purpose   : The plans worktree's HEAD.
# Returns   : The hash.
sub plans_head
{
    my ($self) = @_;
    return $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
}

# Usage     : my $text = order_of($self, 'P10-group.md')
# Purpose   : A group's member lines of §3 and its Members field, one text.
# Returns   : The text.
sub order_of
{
    my ( $self, $name ) = @_;
    my $text  = AAPP::Tests::read_text(".plans/current/$name");
    my @lines = grep { /^[0-9]+\. \*\*P-/ } split( /\n/, $text );
    return join( "\n", @lines, 'Members: ' . ( AAPP::Tests::text_value( $text, 'Members' ) // '' ) ) . "\n";
}

# Usage     : my $kept = register($self, 'post-group', 'notify' [, $exit])
# Purpose   : Registers a handler for the event that keeps its payload in the checkout's .git (and exits
#             with $exit, 0 by default).
# Returns   : The file the payload is kept in.
sub register
{
    my ( $self, $event, $mode, $exit ) = @_;
    my $kept    = Cwd::getcwd() . "/.git/$event.json";
    my $handler = "$self->{scratch}/$event.sh";
    AAPP::Tests::write_text( $handler, "#!/bin/sh\ncat > '$kept'\nexit " . ( $exit // 0 ) . "\n" );
    chmod( 0755, $handler ) or die "cannot chmod $handler: $!\n";
    my $out = $self->verb_call( 'hooks', 'hash', $handler, 'event', $event, 'timeout', '10', 'mode', $mode )->{out};
    File::Path::make_path('.agents/skills/aapp-hooks');
    my $registry = '.agents/skills/aapp-hooks/registry.tsv';
    my $lines    = -f $registry ? AAPP::Tests::read_text($registry) : '';
    AAPP::Tests::write_text( $registry, $lines . join( '', map {"$_\n"} grep {/^\Q$event\E\t/} split( /\n/, $out ) ) );
    return $kept;
}

sub test_add_refusals
{
    my ($self) = @_;
    seed_membership($self);
    my $before = plans_head($self);
    foreach my $args ( [ 'add', 'P-10' ], [ 'add', 'P-10', 'P-1', 'last' ], [ 'add', 'P-10', 'P-11', 'last', 'a group' ], [ 'add', 'P-10', 'P-2', 'last', 'started' ], [ 'add', 'P-1', 'P-2', 'last', 'no group' ] ) {
        my $r = group( $self, @$args );
        $self->true_or_die( $r->{exit} != 0, "group @$args refused", $r->{all} );
    }
    $self->eq_or_die( plans_head($self), $before, 'nothing committed' );
    return 1;
}

sub test_add_updates_header_and_order
{
    my ($self) = @_;
    seed_membership($self);
    my $r = $self->verb_call( { config => { 'aapp.governance' => 'strict' } }, 'group', 'add', 'P-10', 'P-1', 'last', 'needed in group' );
    $self->eq_or_die( $r->{exit}, 0, 'add succeeds', $r->{out} . $r->{err} );
    $self->eq_or_die( AAPP::Tests::plan_value( '.plans/current/P1-solo.md', 'Group' ), 'P-10', 'the plan names its group' );
    $self->eq_or_die( order_of( $self, 'P10-group.md' ), "1. **P-3** (`P3-three.md`): the third\n2. **P-4** (`P4-four.md`): the fourth\n3. **P-1** (`P1-solo.md`): needed in group\nMembers: P-3, P-4, P-1\n", 'header and §3 updated' );
    my @ledger = ( AAPP::Doc::Plan->plan_read('.plans/current/P10-group.md') )[1]->section_lines('Amendments Ledger');
    my ($line) = grep { index( $_, 'new member P-1' ) >= 0 } @ledger;
    $self->true_or_die( defined $line && ( AAPP::Doc::Plan::request_parse($line) // {} )->{state} eq 'applied', 'the strict record in the ledger', join( '', @ledger ) );
    $self->match_or_die( $line // '', qr/new member P-1 \(Solo\): needed in group — applied/, 'its text the description' );
    my $before = plans_head($self);
    my $again  = group( $self, 'add', 'P-10', 'P-1', 'last', 'needed in group' );
    $self->eq_or_die( $again->{exit}, 0, 'a repeat is exit 0' );
    $self->eq_or_die( plans_head($self), $before, 'and creates no commit' );
    return 1;
}

sub test_strict_add_reports_r_num
{
    my ($self) = @_;
    seed_membership($self);
    my $kept = register( $self, 'post-refine', 'notify' );
    my $r    = $self->verb_call( { config => { 'aapp.governance' => 'strict' } }, 'group', 'add', 'P-10', 'P-1', 'top', 'for the payload' );
    $self->eq_or_die( $r->{exit}, 0, 'add succeeds', $r->{out} . $r->{err} );
    my ($line) = grep { index( $_, 'new member P-1' ) >= 0 } ( AAPP::Doc::Plan->plan_read('.plans/current/P10-group.md') )[1]->section_lines('Amendments Ledger');
my $n       = ( AAPP::Doc::Plan::request_parse( $line // '' ) // {} )->{n} // 0;
    my $payload = AAPP::Tests::read_text($kept);
    $self->true_or_die( $n > 0, 'the addition wrote its R line' );
    $self->true_or_die( AAPP::Tests::json_holds( $payload, qq{"r_num": "R$n"} ),           'post-refine names the R line', $payload );
    $self->true_or_die( AAPP::Tests::json_holds( $payload, '"why": "for the payload"' ), 'and its text',                  $payload );
    $self->true_or_die( AAPP::Tests::json_holds( $payload, '"kind": "group"' ),          'kind group',                    $payload );
    return 1;
}

sub test_add_pre_start_blocked_allowed
{
    my ($self) = @_;
    seed_membership($self);
    my $pf = '.plans/current/P1-solo.md';
    AAPP::Tests::plan_set( $pf, 'Status', '🟥 BLOCKED' );
    AAPP::Tests::plan_change( $pf, sub { return $_[0]->set_field( 'Blocked On', '#10 (was 🟣 Under Review)' ); } );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'block P-1 pre-start' );
    my $ok = group( $self, 'add', 'P-10', 'P-1', 'last', 'blocked but not started' );
    $self->eq_or_die( $ok->{exit}, 0, 'a pre-start blocked plan is added', $ok->{all} );
    AAPP::Tests::plan_change( '.plans/current/P3-three.md', sub { $_[0]->set_field( 'Status', '🟥 BLOCKED' ); return $_[0]->set_field( 'Blocked On', '#10 (was ⚡ In Development)' ); } );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'block P-3 halted' );
    my $bad = group( $self, 'remove', 'P-10', 'P-3' );
    $self->true_or_die( $bad->{exit} != 0, 'a halted (was ⚡) blocked plan is refused', $bad->{all} );
    return 1;
}

sub test_remove_refuses_started_and_removes_membership
{
    my ($self) = @_;
    seed_membership($self);
    AAPP::Tests::plan_set( '.plans/current/P4-four.md', 'Status', '⚡ In Development' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'P-4 started' );
    my $bad = group( $self, 'remove', 'P-10', 'P-4' );
    $self->true_or_die( $bad->{exit} != 0, 'a started member cannot leave the group', $bad->{all} );
    my $r = group( $self, 'remove', 'P-10', 'P-3' );
    $self->eq_or_die( $r->{exit}, 0, 'remove succeeds', $r->{all} );
    $self->eq_or_die( AAPP::Tests::plan_value( '.plans/current/P3-three.md', 'Group' ) // 'none', 'none', "the plan's Group cleared" );
    $self->eq_or_die( order_of( $self, 'P10-group.md' ), "1. **P-4** (`P4-four.md`): the fourth\nMembers: P-4\n", 'its §3 line and Members entry gone, the rest renumbered' );
    $self->match_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out}, qr/^group\(remove\): P-3 from P-10$/, 'one commit' );
    my $before = plans_head($self);
    my $again  = group( $self, 'remove', 'P-10', 'P-3' );
    $self->eq_or_die( $again->{exit}, 0, 'removing a plan not in the group is exit 0' );
    $self->eq_or_die( plans_head($self), $before, 'and creates no commit' );
    return 1;
}

sub test_add_positions_keep_header_and_order_in_sync
{
    my ($self) = @_;
    seed_membership($self);
    my %want = (
        'top'          => 'P-1, P-3, P-4',
        'last'         => 'P-3, P-4, P-1',
        'before P-4'   => 'P-3, P-1, P-4',
        'after P-3'    => 'P-3, P-1, P-4',
    );
    my $base = plans_head($self);
    foreach my $pos ( sort keys %want ) {
        my $r = group( $self, 'add', 'P-10', 'P-1', split( / /, $pos ), 'the solo plan' );
        $self->eq_or_die( $r->{exit}, 0, "$pos: added", $r->{all} );
        my $text = AAPP::Tests::read_text('.plans/current/P10-group.md');
        my @ids  = map { /\*\*(P-[0-9]+)\*\*/ ? $1 : () } grep { /^[0-9]+\. \*\*P-/ } split( /\n/, $text );
        $self->eq_or_die( join( ', ', @ids ), $want{$pos}, "$pos: §3 order" );
        $self->eq_or_die( AAPP::Tests::text_value( $text, 'Members' ), $want{$pos}, "$pos: the header follows" );
        my $files = $self->ok_cmd( 'git', '-C', '.plans', 'show', '--name-only', '--format=%s', 'HEAD' )->{out};
        $self->match_or_die( $files, qr/^group\(add\): P-1 to P-10\n\ncurrent\/P1-solo\.md\ncurrent\/P10-group\.md\n\z/, "$pos: one commit, the plan and the group" );
        $self->ok_cmd( 'git', '-C', '.plans', 'reset', '-q', '--hard', $base );
    }
    return 1;
}

sub test_add_refuses_missing_or_dashed_text
{
    my ($self) = @_;
    seed_membership($self);
    my $before = plans_head($self);
    foreach my $text ( undef, '', '   ', 'one — two' ) {
        my $r = group( $self, 'add', 'P-10', 'P-1', 'last', defined $text ? $text : () );
        $self->eq_or_die( $r->{exit}, 1, 'refused: ' . ( $text // 'no text' ) );
    }
    $self->eq_or_die( plans_head($self), $before, 'before any write' );
    $self->eq_or_die( AAPP::Tests::plan_value( '.plans/current/P1-solo.md', 'Group' ) // 'none', 'none', 'the plan unchanged' );
    return 1;
}

sub test_add_refuses_a_slug
{
    my ($self) = @_;
    seed_membership($self);
    my $r = group( $self, 'add', 'P-10', 'solo', 'last', 'by slug' );
    $self->eq_or_die( $r->{exit}, 1, 'a slug is refused' );
    $self->eq_or_die( group( $self, 'add', 'P-10', 'P-99', 'last', 'unknown' )->{exit}, 1, 'an unknown plan id is refused' );
    return 1;
}

sub test_add_payload
{
    my ($self) = @_;
    seed_membership($self);
    my $kept = register( $self, 'post-group', 'notify' );
    my $r    = group( $self, 'add', 'P-10', 'P-1', 'before', 'P-4', 'the payload one' );
    $self->eq_or_die( $r->{exit}, 0, 'added', $r->{all} );
    my $payload = AAPP::Tests::read_text($kept);
    foreach my $pair ( '"command": "group"', '"event": "add"', '"group": "P-10"', '"plan_id": "P-1"', '"position": "before P-4"', '"r_num": ""', '"text": "the payload one"' ) {
        $self->true_or_die( AAPP::Tests::json_holds( $payload, $pair ), "post-group holds $pair", $payload );
    }
    return 1;
}

sub test_order_moves_member
{
    my ($self) = @_;
    seed_membership($self);
    my $r = group( $self, 'order', 'P-10', 'P-4', 'top' );
    $self->eq_or_die( $r->{exit}, 0, 'moved', $r->{all} );
    $self->eq_or_die( order_of( $self, 'P10-group.md' ), "1. **P-4** (`P4-four.md`): the fourth\n2. **P-3** (`P3-three.md`): the third\nMembers: P-4, P-3\n", 'renumbered, the header synced' );
    $self->match_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out}, qr/^group\(order\): P-4 in P-10$/, 'its commit' );
    $self->eq_or_die( group( $self, 'order', 'P-10', 'P-1', 'top' )->{exit}, 1, 'a plan not in §3 is refused' );
    my $before = plans_head($self);
    $self->eq_or_die( group( $self, 'order', 'P-10', 'P-4', 'top' )->{exit}, 0, 'a move that changes nothing is exit 0' );
    $self->eq_or_die( plans_head($self), $before, 'and commits nothing' );
    return 1;
}

sub test_noun_events_and_log
{
    my ($self) = @_;
    seed_membership($self);
    $self->enable_log( Cwd::getcwd() );
    my $veto   = register( $self, 'pre-group', 'gate', 1 );
    my $before = plans_head($self);
    my $r      = group( $self, 'add', 'P-10', 'P-1', 'last', 'vetoed' );
    $self->eq_or_die( $r->{exit}, 1, 'a pre-group veto refuses', $r->{all} );
    $self->eq_or_die( plans_head($self), $before, 'and writes nothing' );
    AAPP::Tests::write_text( '.agents/skills/aapp-hooks/registry.tsv', '' );
    my $post = register( $self, 'post-group', 'notify' );
    foreach my $word ( [ 'info', 'P-10' ], [ 'next', 'P-10' ], [ 'list' ] ) {
        my $call = group( $self, @$word );
        $self->eq_or_die( $call->{exit}, 0, "group @$word runs", $call->{all} );
        $self->true_or_die( AAPP::Tests::json_holds( AAPP::Tests::read_text($post), qq{"event": "$word->[0]"} ), "post-group fires for $word->[0]" );
        $self->event_or_die( $call, 'group', $word->[0] );
    }
    return 1;
}

# Usage     : seed_landing($self)
# Purpose   : seed_membership's plans, and groups P-12 (🟣, Landing feature), P-13 (🔷, Landing feature)
#             and P-14 (📝, no Landing field), each with Feature Branch none, committed.
# Returns   : 1
sub seed_landing
{
    my ($self) = @_;
    seed_membership($self);
    foreach my $g ( [ 12, 'review', '🟣 Under Review', 'feature' ], [ 13, 'frozen', '🔷 Frozen', 'feature' ], [ 14, 'refining', '📝 Refining', undef ] ) {
        my ( $n, $slug, $status, $landing ) = @{$g};
        AAPP::Tests::plan_write(
            ".plans/current/P$n-$slug.md",
            AAPP::Tests::plan_fixture(
                "Group Plan P-$n: " . ucfirst($slug),
                [ 'Plan ID' => "P-$n", Status => $status, Base => 'none', 'Feature Branch' => 'none', ( defined $landing ? ( Landing => $landing ) : () ), Members => 'none' ],
                [ '## 1. Goal',              'Goal.' ],
                [ '## 3. Members & Order',   'Members in order.' ],
                [ '## 📋 Amendments Ledger', '### Scope Requests', '', '### Decisions' ]
            )
        );
    }
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'plan(draft): seed landing fixture' );
    return 1;
}

sub test_landing_sets_parent_and_commits
{
    my ($self) = @_;
    seed_landing($self);
    my $r = group( $self, 'landing', 'P-12', 'parent' );
    $self->eq_or_die( $r->{exit}, 0, 'set', $r->{all} );
    $self->eq_or_die( AAPP::Tests::text_value( AAPP::Tests::read_text('.plans/current/P12-review.md'), 'Landing' ), 'parent', 'the field holds parent' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out}, "group(landing): P-12 parent\n", 'its commit' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'show', '--name-only', '--format=', 'HEAD' )->{out}, "current/P12-review.md\n", 'the commit holds the group plan alone' );
    return 1;
}

sub test_landing_allowed_while_refining
{
    my ($self) = @_;
    seed_landing($self);
    my $r = group( $self, 'landing', 'P-14', 'parent' );
    $self->eq_or_die( $r->{exit}, 0, 'a group 📝 Refining is accepted', $r->{all} );
    return 1;
}

sub test_landing_refused_from_frozen
{
    my ($self) = @_;
    seed_landing($self);
    foreach my $g ( [ 'P-13', 'P13-frozen.md' ], [ 'P-10', 'P10-group.md' ] ) {
        my $before = AAPP::Tests::read_text(".plans/current/$g->[1]");
        my $r      = group( $self, 'landing', $g->[0], 'parent' );
        $self->eq_or_die( $r->{exit}, 1, "$g->[0] refused", $r->{all} );
        $self->match_or_die( $r->{all}, qr/Refining/, 'the message names going back to Refining' );
        $self->eq_or_die( AAPP::Tests::read_text(".plans/current/$g->[1]"), $before, 'the plan unchanged' );
    }
    return 1;
}

sub test_landing_refuses_non_group
{
    my ($self) = @_;
    seed_landing($self);
    my $before = plans_head($self);
    foreach my $pid ( 'P-1', 'P-3' ) {
        my $r = group( $self, 'landing', $pid, 'parent' );
        $self->eq_or_die( $r->{exit}, 1, "$pid is no group plan", $r->{all} );
    }
    $self->eq_or_die( plans_head($self), $before, 'nothing changes' );
    $self->true_or_die( AAPP::Tests::read_text('.plans/current/P1-solo.md') !~ /Landing/, 'no field written' );
    return 1;
}

sub test_landing_refuses_unknown_value
{
    my ($self) = @_;
    seed_landing($self);
    my $before = plans_head($self);
    foreach my $args ( [ 'P-12', 'sideways' ], ['P-12'], [ 'P-12', 'feature', 'parent' ] ) {
        my $r = group( $self, 'landing', @{$args} );
        $self->eq_or_die( $r->{exit}, 1, "landing @{$args} refused", $r->{all} );
        $self->match_or_die( $r->{all}, qr/feature.*parent/s, 'both values named' );
    }
    $self->eq_or_die( plans_head($self), $before, 'nothing changes' );
    return 1;
}

sub test_landing_inserts_missing_field
{
    my ($self) = @_;
    seed_landing($self);
    $self->eq_or_die( group( $self, 'landing', 'P-14', 'parent' )->{exit}, 0, 'set' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/current/P14-refining.md'), qr/^\* \*\*Feature Branch:\*\* none\n\* \*\*Landing:\*\* parent\n\* \*\*Members:\*\* none\n/m, 'the field inserted after Feature Branch' );
    return 1;
}

sub test_landing_same_value_no_commit
{
    my ($self) = @_;
    seed_landing($self);
    my $before = plans_head($self);
    my $r      = group( $self, 'landing', 'P-12', 'feature' );
    $self->eq_or_die( $r->{exit}, 0, 'the value already set is exit 0', $r->{all} );
    $self->match_or_die( $r->{all}, qr/already/, 'a notice says so' );
    $self->eq_or_die( plans_head($self), $before, 'no commit' );
    return 1;
}

sub test_landing_fires_noun_events
{
    my ($self) = @_;
    seed_landing($self);
    $self->enable_log( Cwd::getcwd() );
    register( $self, 'pre-group', 'gate', 1 );
    my $before = plans_head($self);
    $self->eq_or_die( group( $self, 'landing', 'P-12', 'parent' )->{exit}, 1, 'a pre-group veto refuses' );
    $self->eq_or_die( plans_head($self), $before, 'and writes nothing' );
    $self->true_or_die( AAPP::Tests::read_text('.plans/current/P12-review.md') =~ /\* \*\*Landing:\*\* feature\n/, 'the field unchanged' );
    AAPP::Tests::write_text( '.agents/skills/aapp-hooks/registry.tsv', '' );
    my $post = register( $self, 'post-group', 'notify' );
    my $call = group( $self, 'landing', 'P-12', 'parent' );
    $self->eq_or_die( $call->{exit}, 0, 'set', $call->{all} );
    my $payload = AAPP::Tests::read_text($post);
    $self->true_or_die( AAPP::Tests::json_holds( $payload, '"event": "landing"' ) && AAPP::Tests::json_holds( $payload, '"group": "P-12"' ) && AAPP::Tests::json_holds( $payload, '"landing": "parent"' ), 'post-group carries landing, the group and the value', $payload );
    $self->event_or_die( $call, 'group', 'landing' );
    return 1;
}

sub test_group_draft_writes_refine_checklist
{
    my ($self) = @_;
    my $f = facts( $self, 'A015' );
    $self->eq_or_die( $f->{scratch} // '', AAPP::Tests::read_text("$self->{kit}/templates/checklists/refine-checklist.md"), "$f->{id}: the group plan's scratch file holds the refine checklist" );
    return 1;
}

sub test_draft_group_scaffolds_group_plan
{
    my ($self) = @_;
    my $f = facts( $self, 'A015' );
    my ($n) = $f->{id} =~ /([0-9]+)/;
    $self->eq_or_die( call( $self, 'A015', 'draft' )->{exit}, 0, 'exit' );
    my $doc = AAPP::Doc::Plan->from_text( $f->{text}, undef );
    $self->eq_or_die( $doc->kind() . ' ' . $doc->title_name(), 'group Auth Rework', 'the group heading' );
    $self->eq_or_die( $doc->field('Feature Branch'), 'none', 'no feature branch' );
    $self->eq_or_die( $doc->field('Members'),        'none', 'no members' );
    $self->true_or_die( defined $doc->section('Architecture & Codemap'), 'the Architecture & Codemap section' );
    $self->eq_or_die( join( "\n", grep {/P-XX|\[YYYY-MM-DD\]|\[Group Name\]/} split( /\n/, $f->{text} ) ), '', 'no placeholder' );
    $self->eq_or_die( ( $f->{next} =~ /([0-9]+)/ )[0], $n + 1, 'one Plan ID taken' );
    $self->eq_or_die( $f->{porcelain}, '', 'committed' );
    return 1;
}

sub test_draft_writes_landing_feature
{
    my ($self) = @_;
    my $f = facts( $self, 'A015' );
    $self->match_or_die( $f->{text}, qr/^\* \*\*Feature Branch:\*\* none\n\* \*\*Landing:\*\* feature\n\* \*\*Members:\*\* none\n/m, 'the draft writes Landing feature after Feature Branch' );
    return 1;
}

sub test_draft_group_carries_its_ledger
{
    my ($self) = @_;
    my $f     = facts( $self, 'A015' );
    my $doc   = AAPP::Doc::Plan->from_text( $f->{text}, undef );
    my @keys  = $doc->sections();
    my %at    = map { $keys[$_] => $_ } reverse 0 .. $#keys;
    my $order = defined $at{'Amendments Ledger'} && defined $at{'Change Log'} && $at{'Amendments Ledger'} < $at{'Change Log'};
    $self->true_or_die( $order && $doc->sub_block( 'Amendments Ledger', 'Scope Requests' ) && $doc->sub_block( 'Amendments Ledger', 'Decisions' ), 'the ledger with requests and decisions before §6' );
    $self->eq_or_die( $f->{amendments_files}, 0, 'no amendments member' );
    $self->eq_or_die( join( ' ', @{ $f->{files} } ), "current/$f->{file}", 'the commit holds the group plan alone' );
    return 1;
}

sub test_template_delimiter_and_commands
{
    my ($self) = @_;
    my $r = group( $self, 'draft', 'spec-shape' );
    $self->eq_or_die( $r->{exit}, 0, 'group draft runs', $r->{all} );
    my ($file) = glob('.plans/current/P*-spec-shape.md');
    my $text = AAPP::Tests::read_text($file);
    $self->match_or_die( $text, qr/^## Architecture & Codemap\n.*?^### \.agents\/CODEMAP\.md\nNo changes\.\n\n<!-- AAPP-GROUP-SPEC:END -->\n\n---\n\n## 💥 4\./ms, 'the delimiter right after Architecture & Codemap' );
    foreach my $command ( 'aapp group start', 'aapp group add', 'aapp group done', 'aapp group spec' ) {
        $self->true_or_die( index( $text, $command ) >= 0, "the comment names '$command'", $text );
    }
    $self->match_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out}, qr/^group\(draft\): scaffold P-[0-9]+ spec-shape$/, 'its commit subject' );
    return 1;
}

sub test_draft_has_no_group_token
{
    my ($self) = @_;
    seed_membership($self);
    my $before = plans_head($self);
    foreach my $args ( [ 'm-new', 'group', 'P-10' ], [ 'g-new', 'group' ] ) {
        my $r = $self->verb_call( 'draft', @$args );
        $self->eq_or_die( $r->{exit}, 1, "draft @$args refused" );
        $self->match_or_die( $r->{out} . $r->{err}, qr/Unknown argument|takes/, 'as an unknown argument' );
    }
    $self->eq_or_die( plans_head($self), $before, 'nothing drafted' );
    return 1;
}

# Usage     : my ($gid, $file) = frozen_group($self, 'gx' [, 'unfrozen'])
# Purpose   : A group drafted with 'aapp group draft', its question ticked and committed, and frozen
#             (unless 'unfrozen').
# Returns   : The group's id and its file.
sub frozen_group
{
    my ( $self, $slug, $unfrozen ) = @_;
    my ( $gid, $file ) = $self->group_drafted( $slug, $unfrozen );
    return ( $gid, $file );
}

# Usage     : my $branch = branch_here($self)
# Purpose   : The branch the test repository is on, the parent a group is started from.
# Returns   : The name.
sub branch_here { my ($self) = @_; require AAPP::Paths; return AAPP::Paths::branch_of( Cwd::getcwd() ) // ''; }

# Usage     : my @subjects = subjects($self)
# Purpose   : The plans worktree's commit subjects, newest first.
# Returns   : The subjects.
sub subjects { my ($self) = @_; return split( /\n/, $self->ok_cmd( 'git', '-C', '.plans', 'log', '--format=%s' )->{out} ); }

# Usage     : my ($gid, $file) = parent_frozen($self, 'pg')
# Purpose   : A group drafted, set to '* **Landing:** parent' and frozen.
# Returns   : The group's id and its file.
sub parent_frozen
{
    my ( $self, $slug ) = @_;
    my ( $gid, $file ) = $self->group_drafted( $slug, 'unfrozen' );
    my $l = group( $self, 'landing', $gid, 'parent' );
    die AAPP::Tests::where() . ": landing $gid exited $l->{exit}\n$l->{all}" if $l->{exit} != 0;
    my $f = $self->verb_call( 'plan', 'freeze', $gid );
    die AAPP::Tests::where() . ": freeze $gid exited $f->{exit}\n" . AAPP::Tests::output_text($f) if $f->{exit} != 0;
    return ( $gid, $file );
}

sub test_group_without_landing_starts_as_feature
{
    my ($self) = @_;
    my ( $gid, $file ) = $self->group_drafted( 'no-landing', 'unfrozen' );
    AAPP::Tests::plan_hand_edit( $file, AAPP::Tests::read_text($file) =~ s/^\* \*\*Landing:\*\* feature\n//mr );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: a group without Landing' );
    $self->eq_or_die( $self->verb_call( 'plan', 'freeze', $gid )->{exit}, 0, 'frozen' );
    my $r = group( $self, 'start', $gid, 'base', branch_here($self) );
    $self->eq_or_die( $r->{exit}, 0, 'started', $r->{all} );
    $self->eq_or_die( $self->run_cmd( 'git', 'rev-parse', '--verify', '-q', 'feature/no-landing' )->{exit}, 0, 'feature/<slug> is cut' );
    return 1;
}

sub test_parent_group_start_cuts_no_branch
{
    my ($self) = @_;
    my ( $gid, $file ) = parent_frozen( $self, 'parent-start' );
    my $parent = branch_here($self);
    my $sha    = $self->ok_cmd( 'git', 'rev-parse', '--short', $parent )->{out} =~ s/\s+\z//r;
    my $paths  = sub { return join( "\n", grep {/^worktree /} split( /\n/, $self->ok_cmd( 'git', 'worktree', 'list', '--porcelain' )->{out} ) ) };
    my $wts    = $paths->();
    my $r      = group( $self, 'start', $gid, 'base', $parent );
    $self->eq_or_die( $r->{exit}, 0, 'started', $r->{all} );
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Base' ), "`$sha` ($parent)", 'Base records the parent' );
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Feature Branch' ), 'none', 'Feature Branch none' );
    $self->true_or_die( $self->run_cmd( 'git', 'rev-parse', '--verify', '-q', 'feature/parent-start' )->{exit} != 0, 'no feature branch cut' );
    $self->eq_or_die( $paths->(), $wts, 'no worktree' );
    $self->eq_or_die( ( subjects($self) )[0], "group(start): $gid on $parent", 'its commit names the parent' );
    return 1;
}

sub test_parent_group_start_refuses_missing_parent
{
    my ($self) = @_;
    my ( $gid, $file ) = parent_frozen( $self, 'parent-missing' );
    my $before = AAPP::Tests::read_text($file);
    my $r      = group( $self, 'start', $gid, 'base', 'no-such-branch' );
    $self->eq_or_die( $r->{exit}, 1, 'refused', $r->{all} );
    $self->match_or_die( $r->{all}, qr/no-such-branch/, 'naming the branch' );
    $self->eq_or_die( AAPP::Tests::read_text($file), $before, 'the group unchanged' );
    return 1;
}

sub test_group_starts_beside_parent_group
{
    my ($self) = @_;
    my $parent = branch_here($self);
    my ($pg) = parent_frozen( $self, 'beside-parent' );
    $self->eq_or_die( group( $self, 'start', $pg, 'base', $parent )->{exit}, 0, 'the parent group started' );
    my ($fg) = frozen_group( $self, 'beside-feature' );
    my $r = group( $self, 'start', $fg, 'base', $parent );
    $self->eq_or_die( $r->{exit}, 0, 'another group starts from the same branch', $r->{all} );
    $self->eq_or_die( $self->run_cmd( 'git', 'rev-parse', '--verify', '-q', 'feature/beside-feature' )->{exit}, 0, 'its feature branch cut' );
    return 1;
}

sub test_short_start_parent_group
{
    my ($self) = @_;
    my ( $gid, $file ) = parent_frozen( $self, 'short-parent' );
    my $parent = branch_here($self);
    my $r      = $self->verb_call( 'start', $gid, 'base', $parent );
    $self->eq_or_die( $r->{exit}, 0, 'aapp start <gid> runs', AAPP::Tests::output_text($r) );
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Feature Branch' ), 'none', 'no feature branch recorded' );
    $self->true_or_die( $self->run_cmd( 'git', 'rev-parse', '--verify', '-q', 'feature/short-parent' )->{exit} != 0, 'no branch cut' );
    $self->eq_or_die( ( subjects($self) )[0], "group(start): $gid on $parent", "group start's commit" );
    return 1;
}

sub test_group_start_refuses_plain_plan
{
    my ($self) = @_;
    seed_membership($self);
    my $r = group( $self, 'start', 'P-1' );
    $self->eq_or_die( $r->{exit}, 1, 'refused' );
    $self->match_or_die( $r->{all}, qr/P-1 is not a group plan; run 'aapp plan start P-1'/, 'naming aapp plan start' );
    return 1;
}

sub test_group_done_refuses_plain_plan
{
    my ($self) = @_;
    seed_membership($self);
    my $r = group( $self, 'done', 'P-2' );
    $self->eq_or_die( $r->{exit}, 1, 'refused' );
    $self->match_or_die( $r->{all}, qr/P-2 is not a group plan; run 'aapp plan done P-2'/, 'naming aapp plan done' );
    return 1;
}

sub test_short_start_resolves_group
{
    my ($self) = @_;
    my ( $gid, $file ) = frozen_group( $self, 'short-start' );
    my $r = $self->verb_call( 'start', $gid, 'base', branch_here($self) );
    $self->eq_or_die( $r->{exit}, 0, 'aapp start <gid> runs', AAPP::Tests::output_text($r) );
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Feature Branch' ), 'feature/short-start', 'the feature branch recorded' );
    $self->eq_or_die( ( subjects($self) )[0], "group(start): $gid on feature/short-start", "group start's commit" );
    $self->eq_or_die( $self->run_cmd( 'git', 'rev-parse', '--verify', '-q', 'feature/short-start' )->{exit}, 0, 'the branch is cut' );
    return 1;
}

sub test_short_freeze_start_resolves_group
{
    my ($self) = @_;
    my ( $gid, $file ) = frozen_group( $self, 'short-fs', 'unfrozen' );
    my $r = $self->verb_call( 'freeze-start', $gid, 'base', branch_here($self) );
    $self->eq_or_die( $r->{exit}, 0, 'aapp freeze-start <gid> runs', AAPP::Tests::output_text($r) );
    my @s = subjects($self);
    $self->match_or_die( $s[1], qr/^plan\(freeze\):/,                    'frozen first' );
    $self->eq_or_die( $s[0], "group(start): $gid on feature/short-fs", 'then started by group start' );
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Status' ), '⚡ In Development', 'in development' );
    return 1;
}

sub test_short_done_resolves_group
{
    my ($self) = @_;
    my ( $gid, $file ) = frozen_group( $self, 'short-done' );
    $self->eq_or_die( $self->verb_call( 'group', 'start', $gid, 'base', branch_here($self) )->{exit}, 0, 'started' );
    my $r = $self->verb_call( 'done', $gid );
    $self->eq_or_die( $r->{exit}, 0, 'aapp done <gid> runs', AAPP::Tests::output_text($r) );
    $self->true_or_die( !-f $file && scalar( glob('.plans/done/P*-short-done.md') ), 'archived to done/' );
    $self->eq_or_die( ( grep {/^group\(done\): archive \Q$gid\E to done\/$/} subjects($self) )[0] // '', "group(done): archive $gid to done/", "group done's archive commit" );
    $self->true_or_die( ( grep { $_->{command} eq 'done' && $_->{event} eq 'done' && ( $_->{data}{kind} // '' ) eq 'group' } @{ $r->{events} } ) ? 1 : 0, 'the done event of a group' );
    return 1;
}

sub test_short_forms_run_in_process
{
    my ($self) = @_;
    my ($gid) = frozen_group( $self, 'in-process' );
    my $start = $self->verb_call( 'start', $gid, 'base', branch_here($self) );
    my $done  = $self->verb_call( 'done', $gid );
    $self->eq_or_die( "$start->{exit}/$done->{exit}", '0/0', 'both run', AAPP::Tests::output_text($start) . AAPP::Tests::output_text($done) );
    $self->eq_or_die( scalar( grep { $_->{command} eq 'start' && $_->{event} eq 'start' } @{ $start->{events} } ), 1, 'one start event' );
    $self->eq_or_die( scalar( grep { $_->{command} eq 'done' && $_->{event} eq 'done' } @{ $done->{events} } ),    1, 'one done event' );
    $self->eq_or_die( scalar( grep { $_->{pid} != $start->{events}[0]{pid} } @{ $start->{events} } ), 0, 'every start event from the one process' );
    return 1;
}

sub test_commit_subjects
{
    my ($self) = @_;
    my ( $pid, $other ) = map { 'P-' . ( $self->ok_cmd( 'git', 'config', 'aapp.planId' )->{out} =~ s/\s+\z//r ) . ( $self->verb_call( 'draft', "subjects-$_" )->{exit} ? 'x' : '' ) } qw(one two);
    my ( $gid, $file ) = frozen_group( $self, 'subjects', 'unfrozen' );
    foreach my $call ( [ 'add', $gid, $other, 'last', 'the second plan' ], [ 'add', $gid, $pid, 'last', 'the solo plan' ], [ 'order', $gid, $pid, 'top' ], [ 'remove', $gid, $pid ], [ 'remove', $gid, $other ] ) {
        my $r = group( $self, @$call );
        $self->eq_or_die( $r->{exit}, 0, "group @$call", $r->{all} );
    }
    $self->verb_call( 'plan', 'freeze', $gid );
    $self->eq_or_die( group( $self, 'start', $gid, 'base', branch_here($self) )->{exit}, 0, 'started' );
    $self->eq_or_die( group( $self, 'done', $gid )->{exit}, 0, 'done' );
    my %want = (
        draft  => qr/^group\(draft\): scaffold \Q$gid\E subjects$/,
        add    => qr/^group\(add\): \Q$pid\E to \Q$gid\E$/,
        order  => qr/^group\(order\): \Q$pid\E in \Q$gid\E$/,
        remove => qr/^group\(remove\): \Q$pid\E from \Q$gid\E$/,
        start  => qr/^group\(start\): \Q$gid\E on feature\/subjects$/,
        done   => qr/^group\(done\): archive \Q$gid\E to done\/$/,
    );
    my @s = subjects($self);
    foreach my $event ( sort keys %want ) {
        $self->true_or_die( ( grep { $_ =~ $want{$event} } @s ) ? 1 : 0, "the $event subject", join( "\n", @s[ 0 .. 10 ] ) );
    }
    return 1;
}

sub test_group_start_cuts_feature_branch_from_parent
{
    my ($self) = @_;
    my $c = case( $self, 'A070', 'develop' );
    started( $self, $c );
    $self->eq_or_die( $c->{feature},     "feature/$c->{slug}", 'the feature branch' );
    $self->eq_or_die( $c->{feature_sha}, $c->{parent_sha},     'cut at develop' );
    $self->eq_or_die( value_of( $c, 'Base' ), "`$c->{parent_sha}` (develop)", 'the Base line' );
    $self->eq_or_die( $c->{worktrees}, $c->{worktrees_before}, 'no worktree' );
    $self->true_or_die( $c->{buffer_same}, 'none bound in the main checkout' );
    my $b = case( $self, 'A070', 'base' );
    started( $self, $b );
    $self->eq_or_die( $b->{feature_sha}, $b->{parent_sha}, 'cut at module/auth' );
    $self->eq_or_die( value_of( $b, 'Base' ), "`$b->{parent_sha}` (module/auth)", 'the Base line' );
    return 1;
}

sub test_group_start_refuses_missing_branch
{
    my ($self) = @_;
    my $c = case( $self, 'A070', 'missing' );
    $self->true_or_die( $c->{exit} != 0, 'refused' );
    $self->true_or_die( !$c->{branch_made}, 'no feature branch' );
    $self->true_or_die( $c->{same},         'the plan unchanged' );
    return 1;
}

sub test_group_start_provisions_no_worktree
{
    my ($self) = @_;
    my $c = case( $self, 'A070', 'develop' );
    $self->eq_or_die( $c->{worktrees},        $c->{worktrees_before}, 'no worktree' );
    $self->eq_or_die( $c->{amendments_files}, 0,                      'no amendments member' );
    $self->true_or_die( AAPP::Doc::Plan->from_text( $c->{text}, undef )->sub_block( 'Amendments Ledger', 'Scope Requests' ), 'the group plan carries its ledger' );
    return 1;
}

sub test_groups_do_not_nest
{
    my ($self) = @_;
    my $c = case( $self, 'A072', 'nested' );
    $self->true_or_die( $c->{exit} != 0, 'a group from a feature branch: refused' );
    $self->true_or_die( !$c->{branch_made}, 'no feature branch' );
    $self->true_or_die( $c->{same},         'the plan unchanged' );
    my $j = case( $self, 'A072', 'join' );
    $self->true_or_die( $j->{exit} != 0, 'a group joining a group: refused' );
    $self->true_or_die( $j->{same}, 'the plan unchanged' );
    $self->true_or_die( !( grep { $_ eq $j->{id} } split( /, /, AAPP::Tests::text_value( $j->{group_text}, 'Members' ) // '' ) ), 'not a member' );
    return 1;
}

# Usage     : my $g = merging_group($self, 'mg')
# Purpose   : A feature group started from the branch the repository is on, with a member P-90 in
#             development (listed in the Members field).
# Returns   : { gid, file, parent, feature, wt }; dies when a step fails.
sub merging_group
{
    my ( $self, $slug ) = @_;
    my ( $gid, $file, $parent ) = $self->group_drafted($slug);
    my $s = group( $self, 'start', $gid, 'base', $parent );
    die AAPP::Tests::where() . ": start $gid exited $s->{exit}\n$s->{all}" if $s->{exit} != 0;
    AAPP::Tests::plan_write( '.plans/current/P90-member.md',
        AAPP::Tests::plan_fixture( 'Plan P-90: Member', [ 'Plan ID' => 'P-90', Status => '⚡ In Development', Group => $gid ], [ 'Technical Blueprint', 'Text.' ] ) );
    AAPP::Tests::plan_hand_edit( $file, AAPP::Tests::read_text($file) =~ s/^(\* \*\*Members:\*\*).*$/$1 P-90/mr );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture: member P-90 in development' );
    my ($n) = $gid =~ /([0-9]+)/;
    return { gid => $gid, file => $file, parent => $parent, feature => "feature/$slug", wt => Cwd::getcwd() . "/.workspace/P$n" };
}

# Usage     : commit_on($self, $branch, $path, $text)
# Purpose   : One commit on a branch, made in the main checkout, which returns to the branch it was on.
# Returns   : 1
sub commit_on
{
    my ( $self, $branch, $path, $text ) = @_;
    my $here = branch_here($self);
    $self->ok_cmd( 'git', 'switch', '-q', $branch ) if $branch ne $here;
    AAPP::Tests::write_text( $path, $text );
    $self->ok_cmd( 'git', 'add', $path );
    $self->ok_cmd( 'git', 'commit', '-qm', "fixture: $path on $branch" );
    $self->ok_cmd( 'git', 'switch', '-q', $here ) if $branch ne $here;
    return 1;
}

sub holds { my ( $self, $ancestor, $branch ) = @_; return $self->run_cmd( 'git', 'merge-base', '--is-ancestor', $ancestor, $branch )->{exit} == 0 ? 1 : 0; }

sub test_merge_clean_brings_parent
{
    my ($self) = @_;
    my $g = merging_group( $self, 'mclean' );
    commit_on( $self, $g->{parent}, 'parent.txt', "p\n" );
    my $r = group( $self, 'merge', $g->{gid} );
    $self->eq_or_die( $r->{exit}, 0, 'merged', $r->{all} );
    $self->match_or_die( $r->{all}, qr/Merged '\Q$g->{parent}\E' into '\Q$g->{feature}\E'/, 'the message names both branches' );
    $self->eq_or_die( holds( $self, $g->{parent}, $g->{feature} ), 1, 'the feature branch holds its parent' );
    $self->match_or_die( $r->{all}, qr/aapp plan rebase P-90/, 'the member in development is named' );
    foreach my $l ( grep { -e $_ } qw(.githooks .agents .plans .claude) ) {
        $self->true_or_die( -l "$g->{wt}/$l", "$l linked into the group worktree" );
    }
    my $again = group( $self, 'merge', $g->{gid} );
    $self->eq_or_die( $again->{exit}, 0, 'a second run passes', $again->{all} );
    $self->match_or_die( $again->{all}, qr/nothing to merge/, 'and says nothing to merge' );
    return 1;
}

sub test_merge_conflict_kept_then_finished
{
    my ($self) = @_;
    my $g = merging_group( $self, 'mconf' );
    commit_on( $self, $g->{feature}, 'c.txt', "feature\n" );
    commit_on( $self, $g->{parent},  'c.txt', "parent\n" );
    my $r = group( $self, 'merge', $g->{gid} );
    $self->true_or_die( $r->{exit} != 0, 'a conflict is refused', $r->{all} );
    $self->match_or_die( $r->{all}, qr/^\s+c\.txt$/m, 'the conflicted file is named' );
    $self->eq_or_die( $self->run_cmd( 'git', '-C', $g->{wt}, 'rev-parse', '-q', '--verify', 'MERGE_HEAD' )->{exit}, 0, 'the merge waits in the group worktree' );
    my $still = group( $self, 'merge', $g->{gid} );
    $self->true_or_die( $still->{exit} != 0, 'unmerged files are refused', $still->{all} );
    $self->match_or_die( $still->{all}, qr/still has unmerged files:\n\s+c\.txt$/m, 'naming them' );
    AAPP::Tests::write_text( "$g->{wt}/c.txt", "both\n" );
    $self->ok_cmd( 'git', '-C', $g->{wt}, 'add', 'c.txt' );
    my $done = group( $self, 'merge', $g->{gid} );
    $self->eq_or_die( $done->{exit}, 0, 'resolved: the merge is committed', $done->{all} );
    $self->eq_or_die( holds( $self, $g->{parent}, $g->{feature} ), 1, 'the feature branch holds its parent' );
    $self->true_or_die( $self->run_cmd( 'git', '-C', $g->{wt}, 'rev-parse', '-q', '--verify', 'MERGE_HEAD' )->{exit} != 0, 'no merge left in progress' );
    return 1;
}

sub test_merge_refusals
{
    my ($self) = @_;
    my $plain = $self->verb_call( 'plan', 'draft', 'plain' );
    die AAPP::Tests::where() . ": draft exited $plain->{exit}\n" if $plain->{exit} != 0;
    my ($pn) = glob('.plans/current/P*-plain.md') =~ m{/P([0-9]+)-};
    my $r = group( $self, 'merge', "P-$pn" );
    $self->true_or_die( $r->{exit} != 0, 'a plan that is no group: refused', $r->{all} );
    my ($frozen) = $self->group_drafted('mfrozen');
    $r = group( $self, 'merge', $frozen );
    $self->true_or_die( $r->{exit} != 0, 'a group not in development: refused', $r->{all} );
    $self->match_or_die( $r->{all}, qr/only a group in development/, 'naming why' );
    my ($pg) = parent_frozen( $self, 'mparent' );
    my $s = group( $self, 'start', $pg, 'base', branch_here($self) );
    die AAPP::Tests::where() . ": start $pg exited $s->{exit}\n$s->{all}" if $s->{exit} != 0;
    $r = group( $self, 'merge', $pg );
    $self->true_or_die( $r->{exit} != 0, 'a parent group: refused', $r->{all} );
    $self->match_or_die( $r->{all}, qr/no feature branch/, 'naming why' );
    my $g = merging_group( $self, 'mdirty' );
    $self->eq_or_die( group( $self, 'merge', $g->{gid} )->{exit}, 0, 'the group worktree made' );
    my ($tracked) = split( /\n/, $self->ok_cmd( 'git', '-C', $g->{wt}, 'ls-files' )->{out} );
    AAPP::Tests::write_text( "$g->{wt}/$tracked", "changed\n" );
    commit_on( $self, $g->{parent}, 'parent.txt', "p\n" );
    my $before = $self->ok_cmd( 'git', 'rev-parse', $g->{feature} )->{out};
    $r = group( $self, 'merge', $g->{gid} );
    $self->true_or_die( $r->{exit} != 0, 'uncommitted changes in the worktree: refused', $r->{all} );
    $self->match_or_die( $r->{all}, qr/uncommitted changes/, 'naming them' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'rev-parse', $g->{feature} )->{out}, $before, 'the feature branch unchanged' );
    return 1;
}


AAPP::Tests::run_file(__FILE__) unless caller;

1;
