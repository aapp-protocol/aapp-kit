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
            AAPP::Tests::plan_fixture( "Plan P-$n: " . ucfirst($slug), [ 'Target Issue' => 'none', 'Plan ID' => "P-$n", Status => $status->{"P-$n"} // $st, @{$extra}, Group => 'P-10' ], [ 'Technical Blueprint', 'Text.' ] ) );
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
            [ 'Blast Radius',               $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => 'ARCHITECTURE.md' } ) ],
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

sub test_unknown_group_not_found
{
    my ($self) = @_;
    seed_group($self);
    my $j = group( $self, 'info', 'P-999', 'json' );
    my ( undef, $doc ) = AAPP::JSON::decode( $j->{out} );
    $self->eq_or_die( $j->{exit}, 3, 'group info of no plan exits 3', $j->{all} );
    $self->eq_or_die( ( $doc // {} )->{error}{code} // '', 'not-found', 'its error code is not-found', $j->{out} );
    my $c = group( $self, 'check', 'P-999' );
    $self->eq_or_die( $c->{exit}, 3, 'group check of no plan exits 3', $c->{all} );
    $self->match_or_die( $c->{all}, qr/No plan P-999/, 'naming the plan' );
    return 1;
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

# Usage     : my %kinds = findings($self, [$gid])
# Purpose   : The findings of 'group check <gid> json' (P-10 by default), by kind, each kind's texts joined by ' | '.
# Returns   : The hash.
sub findings
{
    my ( $self, $gid ) = @_;
    my $r = group( $self, 'check', $gid // 'P-10', 'json' );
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
        AAPP::Tests::plan_fixture( 'Plan P-7: Stray', [ 'Target Issue' => 'none', 'Plan ID' => 'P-7', Status => '🟣 Under Review', Group => 'P-10' ], [ 'Technical Blueprint', 'Text.' ] ) );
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
    seed_group( $self, {}, { arch => [ '### ARCHITECTURE.md', '<!-- aapp-base: ' . ( 'a' x 40 ) . ' ' . ( '0' x 64 ) . ' -->', '````markdown', '## Gone Section', 'text', '````', '', '### .agents/CODEMAP.md', 'No changes.' ] } );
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

sub test_check_reads_implemented_group
{
    my ($self) = @_;
    seed_group( $self, { 'P-3' => '🏁 Implemented' } );
    AAPP::Tests::plan_set( $GROUP, Status => '🏁 Implemented' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: group implemented' );
    my %f = findings($self);
    $self->match_or_die( $f{branch} // '', qr/feature branch 'feature\/pipeline' does not exist/, 'an implemented feature group still needs its feature branch' );
    $self->match_or_die( $f{open} // '', qr/P-3 is not done \(Implemented\)/, 'an implemented member is not done yet' );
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
    my @plan = ( 'Target Issue' => 'none', Base => 'none' );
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
    $self->true_or_die( defined $line && ( AAPP::Doc::Ledger::request_parse($line) // {} )->{state} eq 'applied', 'the strict record in the ledger', join( '', @ledger ) );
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
my $n       = ( AAPP::Doc::Ledger::request_parse( $line // '' ) // {} )->{n} // 0;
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
    AAPP::Tests::plan_change( $pf, sub { return $_[0]->set_header( 'Blocked On', '#10 (was 🟣 Under Review)' ); } );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'block P-1 pre-start' );
    my $ok = group( $self, 'add', 'P-10', 'P-1', 'last', 'blocked but not started' );
    $self->eq_or_die( $ok->{exit}, 0, 'a pre-start blocked plan is added', $ok->{all} );
    AAPP::Tests::plan_change( '.plans/current/P3-three.md', sub { $_[0]->set_header( 'Status', '🟥 BLOCKED' ); return $_[0]->set_header( 'Blocked On', '#10 (was ⚡ In Development)' ); } );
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

sub test_membership_switches_implemented
{
    my ($self) = @_;
    seed_membership($self);
    File::Path::make_path('.plans/done');
    $self->ok_cmd( 'git', '-C', '.plans', 'mv', 'current/P4-four.md', 'done/P4-four.md' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'P-4 archived' );
    my $status = sub { return AAPP::Tests::text_value( $self->ok_cmd( 'git', '-C', '.plans', 'show', "HEAD:current/$_[0]" )->{out}, 'Status' ) // ''; };
    my $r = group( $self, 'remove', 'P-10', 'P-3' );
    $self->eq_or_die( $status->('P10-group.md'), '🏁 Implemented', 'removing the last open member turns the group implemented in its commit' );
    $self->match_or_die( $r->{all}, qr/P-10 is now 🏁 Implemented\./, 'the message names it' );
    $r = group( $self, 'add', 'P-10', 'P-3', 'last', 'the third again' );
    $self->eq_or_die( $status->('P10-group.md'), '⚡ In Development', 'a new member sends it back' );
    $self->match_or_die( $r->{all}, qr/P-10 is back ⚡ In Development\./, 'the message names it' );
    $r = group( $self, 'add', 'P-11', 'P-3', 'last', 'moved on' );
    $self->eq_or_die( $status->('P10-group.md'), '🏁 Implemented', 'moving its last open member out turns the old group implemented' );
    $self->eq_or_die( $status->('P11-other.md'), '📝 Refining', 'a group not in development is left alone' );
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
    my ( undef, $doc ) = AAPP::Doc::Head->from_text( $f->{text}, undef );
    $self->eq_or_die( $doc->type() . ' ' . $doc->title_name(), 'group Auth Rework', 'the group heading' );
    $self->true_or_die( !defined $doc->header('Feature Branch'), 'no feature branch' );
    $self->eq_or_die( $doc->header('Members'),        'none', 'no members' );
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
    $self->match_or_die( $f->{text}, qr/^\* \*\*Base:\*\* none\n\* \*\*Landing:\*\* feature\n\* \*\*Members:\*\* none\n/m, 'the draft writes Landing feature after Base' );
    return 1;
}

sub test_draft_group_carries_its_ledger
{
    my ($self) = @_;
    my $f     = facts( $self, 'A015' );
    my ( undef, $doc ) = AAPP::Doc::Head->from_text( $f->{text}, undef );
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
    $self->match_or_die( $text, qr/^## Architecture & Codemap\n.*?^### \.agents\/CODEMAP\.md\nNo changes\.\n\n### Remove\n\*[^\n]+\*\n\n<!-- AAPP-GROUP-SPEC:END -->\n\n---\n\n## 💥 4\./ms, 'an empty Remove list, then the delimiter, close Architecture & Codemap' );
    foreach my $command ( 'aapp group start', 'aapp group add', 'aapp group done', 'aapp group spec', 'aapp group refresh' ) {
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
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Feature Branch' ), undef, 'no Feature Branch' );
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
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Feature Branch' ), undef, 'no feature branch recorded' );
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
    $self->true_or_die( ( grep { $_->{command} eq 'done' && $_->{event} eq 'done' && ( $_->{data}{type} // '' ) eq 'group' } @{ $r->{events} } ) ? 1 : 0, 'the done event of a group' );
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
    $self->true_or_die( ( AAPP::Doc::Head->from_text( $c->{text}, undef ) )[1]->sub_block( 'Amendments Ledger', 'Scope Requests' ), 'the group plan carries its ledger' );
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

sub test_merge_accepts_implemented_group
{
    my ($self) = @_;
    my $g = merging_group( $self, 'mimpl' );
    AAPP::Tests::plan_set( $g->{file},                    Status => '🏁 Implemented' );
    AAPP::Tests::plan_set( '.plans/current/P90-member.md', Status => '🏁 Implemented' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: group and member implemented' );
    commit_on( $self, $g->{parent}, 'parent.txt', "p\n" );
    my $r = group( $self, 'merge', $g->{gid} );
    $self->eq_or_die( $r->{exit}, 0, 'an implemented group merges', $r->{all} );
    $self->eq_or_die( holds( $self, $g->{parent}, $g->{feature} ), 1, 'the feature branch holds its parent' );
    $self->match_or_die( $r->{all}, qr/aapp plan rebase P-90/, 'the implemented member is named' );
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

sub test_merge_refuses_staged_markers
{
    my ($self) = @_;
    my $g = merging_group( $self, 'mmark' );
    commit_on( $self, $g->{feature}, 'c.txt', "feature\n" );
    commit_on( $self, $g->{parent},  'c.txt', "parent\n" );
    group( $self, 'merge', $g->{gid} );
    $self->ok_cmd( 'git', '-C', $g->{wt}, 'add', 'c.txt' );
    my $r = group( $self, 'merge', $g->{gid} );
    $self->true_or_die( $r->{exit} != 0, 'staged markers are refused', $r->{all} );
    $self->match_or_die( $r->{all}, qr/still has conflict markers in staged files:\n\s+c\.txt \(line 1\)$/m, 'naming the file and the line' );
    AAPP::Tests::write_text( "$g->{wt}/c.txt", "both\n" );
    $r = group( $self, 'merge', $g->{gid} );
    $self->true_or_die( $r->{exit} != 0, 'corrected on disk but not staged again: refused', $r->{all} );
    $self->eq_or_die( $self->run_cmd( 'git', '-C', $g->{wt}, 'rev-parse', '-q', '--verify', 'MERGE_HEAD' )->{exit}, 0, 'the merge still waits' );
    $self->ok_cmd( 'git', '-C', $g->{wt}, 'add', 'c.txt' );
    $r = group( $self, 'merge', $g->{gid} );
    $self->eq_or_die( $r->{exit}, 0, 'staged again: the merge is committed', $r->{all} );
    $self->eq_or_die( $self->ok_cmd( 'git', 'show', "$g->{feature}:c.txt" )->{out}, "both\n", 'with the resolution' );
    return 1;
}

sub test_refresh_line_makes_missing_ledger
{
    my ($self) = @_;
    seed_group($self);
    my $read = sub { return AAPP::Tests::plan_text($GROUP) };
    AAPP::Tests::plan_hand_edit( $GROUP, $read->() =~ s/^## 📋 Amendments Ledger\n.*?(?=^## )//msr );
    require AAPP::Doc::Ledger;
    my $line = sub { return AAPP::Doc::Ledger::refresh_render( { n => $_[0], date => '2026-12-20', file => 'ARCHITECTURE.md', heading => '## Modules', change => 'changed', by => 'P-9', commit => '8e6e9dc1', state => 'open' } ) };
    my $next = sub { return $self->perl_call( {}, 'AAPP::Plan', 'ledger_next', $GROUP, 'U' )->{ret}[0] };
    $self->eq_or_die( $next->(), 1, 'the first number' );
    $self->perl_call( {}, 'AAPP::Plan', 'ledger_append', $GROUP, 'refreshes', $line->(1) );
    $self->match_or_die( $read->(), qr/^## 📋 Amendments Ledger\n.*^### Refreshes\n- \*\*U1\*\* [^\n]* — open\n/ms, 'the ledger and its Refreshes are made' );
    $self->eq_or_die( $next->(), 2, 'the next number' );
    $self->perl_call( {}, 'AAPP::Plan', 'refresh_close', $GROUP, 1 );
    $self->match_or_die( $read->(), qr/^- \*\*U1\*\* [^\n]* — refreshed$/m, 'a line is closed by its number' );
    AAPP::Tests::plan_hand_edit( $GROUP, $read->() =~ s/^### Refreshes\n[^\n]*\n//mr );
    $self->perl_call( {}, 'AAPP::Plan', 'ledger_append', $GROUP, 'decisions', '- **D9** 2026-12-20 · § Goal · a reason' );
    $self->true_or_die( index( $read->(), '### Refreshes' ) < 0, 'a decision never adds Refreshes' );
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

# ------------------------------------------------------------------------------
# Sections held by groups in development, and their refresh
# ------------------------------------------------------------------------------

# The files the groups of these tests take sections from.
our $ARCH = "# Architecture\n\n## Shared Part\nline one\nline two\nline three\nline four\nline five\n\n### Inner\ninner\n\n## 🧪 Old Part\nold\n\n## Quiet\nquiet\nquiet two\nquiet three\nquiet four\n";
our $MAP  = "# Codemap\n\n## Map Part\nmap\n\n## Old Map\nold map\n";

# Usage     : docs_files($self)
# Purpose   : ARCHITECTURE.md committed on the branch the repository is on (its development branch) and
#             .agents/CODEMAP.md on the agents branch; plan worktrees on.
# Returns   : 1
sub docs_files
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'on' );
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode',    'microcommits' );
    $self->ok_cmd( 'git', 'config', 'aapp.devBranch',     branch_here($self) );
    AAPP::Tests::write_text( 'CHANGELOG.md', "# Changelog\n\n## [Unreleased]\n" ) if !-e 'CHANGELOG.md';
    $self->ok_cmd( 'git', 'add', 'CHANGELOG.md' );
    arch_commit( $self, $ARCH );
    map_commit( $self, $MAP );
    return 1;
}

# Usage     : arch_commit($self, $text)  /  map_commit($self, $text)
# Purpose   : ARCHITECTURE.md committed on the branch the repository is on, or CODEMAP.md in .agents.
# Returns   : The short id of the commit.
sub arch_commit { my ( $self, $text ) = @_; return file_commit( $self, '.',       'ARCHITECTURE.md', $text ); }
sub map_commit  { my ( $self, $text ) = @_; return file_commit( $self, '.agents', 'CODEMAP.md',      $text ); }

sub file_commit
{
    my ( $self, $dir, $file, $text ) = @_;
    AAPP::Tests::write_text( "$dir/$file", $text );
    $self->ok_cmd( 'git', '-C', $dir, 'add', $file );
    $self->ok_cmd( 'git', '-C', $dir, 'commit', '-qm', "fixture: $file", '--no-verify' );
    return short_id( $self, $dir );
}

sub short_id { my ( $self, $dir, $ref ) = @_; return $self->ok_cmd( 'git', '-C', $dir, 'rev-parse', '--short', $ref // 'HEAD' )->{out} =~ s/\s+\z//r; }

# Usage     : my ($gid, $file) = docs_group($self, 'holder', { arch => [$section, ...], map => [...], remove => [...] }, %opt)
# Purpose   : A group holding these sections and '### Remove' lines, stamped by 'aapp plan commit' and
#             started on the branch the repository is on, bound to this checkout ('parent' lands there;
#             'base' another parent; 'frozen' is not started).
# Returns   : Its id and its file; dies when a step fails.
sub docs_group
{
    my ( $self, $slug, $docs, %opt ) = @_;
    my $must = sub { my ( $what, $r ) = @_; die AAPP::Tests::where() . ": $what of $slug exited $r->{exit}\n" . AAPP::Tests::output_text($r) if $r->{exit} != 0; return 1 };
    my ( $gid, $file ) = $self->group_drafted( $slug, 'unfrozen' );
    my $part = sub { my @s = @{ $_[0] // [] }; return @s ? join( '', map {"````markdown\n$_````\n\n"} @s ) : "No changes.\n\n" };
    my $text = "### ARCHITECTURE.md\n" . $part->( $docs->{arch} ) . "### .agents/CODEMAP.md\n" . $part->( $docs->{map} );
    $text .= join( "\n", '### Remove', @{ $docs->{remove} }, '', '' ) if $docs->{remove};
    AAPP::Tests::plan_hand_edit( $file, AAPP::Tests::read_text($file) =~ s/^### ARCHITECTURE\.md\n.*?(?=^<!-- AAPP-GROUP-SPEC:END -->)/$text/msr );
    $must->( 'plan commit', $self->verb_call( 'plan', 'commit', $gid, 'the sections' ) );
    $must->( 'landing', $self->verb_call( 'group', 'landing', $gid, 'parent' ) ) if $opt{parent};
    $must->( 'freeze',  $self->verb_call( 'plan', 'freeze', $gid ) );
    if ( !$opt{frozen} ) {
        $must->( 'start', $self->verb_call( 'group', 'start', $gid, 'base', $opt{base} // branch_here($self) ) );
        $must->( 'binding', $self->verb_call( 'plan', 'active', $gid ) );
    }
    return ( $gid, $file );
}

# Usage     : my ($gid, $file) = lander($self [, \%docs])
# Purpose   : A group landing on its parent that replaces '## Shared Part' (its subsection too) and
#             '## Map Part' and removes '## 🧪 Old Part', bound to this checkout.
# Returns   : Its id and its file.
sub lander
{
    my ( $self, $docs ) = @_;
    $docs //= {
        arch   => [ ( $ARCH =~ /^(## Shared Part\n.*?)(?=^## )/ms )[0] =~ s/^line one$/line one, landed/mr =~ s/^inner$/inner, landed/mr ],
        map    => ["## Map Part\nmap, landed\n\n"],
        remove => ['- `ARCHITECTURE.md` · § ## Old Part'],
    };
    return docs_group( $self, 'lander', $docs, parent => 1 );
}

# Usage     : my @lines = u_lines($file)
# Purpose   : The refresh lines of a group plan, without their dates.
# Returns   : The lines.
sub u_lines { my ($file) = @_; return map { s/^(- \*\*U[0-9]+\*\* )[0-9-]+ · /$1/r } grep {/^- \*\*U[0-9]+\*\*/} split( /\n/, AAPP::Tests::read_text($file) ); }

sub test_done_writes_refresh_lines
{
    my ($self) = @_;
    docs_files($self);
    my ( undef, $hf ) = docs_group( $self, 'holder',
        { arch => [ "### Inner\ninner, ours\n\n", "## 🧪 Old Part\nold, ours\n\n", "## Quiet\nquiet, ours\n" ], map => ["## Map Part\nmap, ours\n\n"] } );
    my ( undef, $ff ) = docs_group( $self, 'icy', { arch => ["### Inner\ninner, theirs\n\n"] }, frozen => 1 );
    my ( $gid, $file ) = lander($self);
    my $before = scalar( subjects($self) );
    my $r      = group( $self, 'done', $gid );
    $self->eq_or_die( $r->{exit}, 0, 'landed', $r->{all} );
    my ( $arch, $map ) = ( short_id( $self, '.' ), short_id( $self, '.agents' ) );
    $self->eq_or_die(
        join( "\n", u_lines($hf) ),
        join( "\n",
            "- **U1** `ARCHITECTURE.md` · § ### Inner · changed by $gid (`$arch`) — open",
            "- **U2** `ARCHITECTURE.md` · § ## 🧪 Old Part · removed by $gid (`$arch`) — open",
            "- **U3** `.agents/CODEMAP.md` · § ## Map Part · changed by $gid (`$map`) — open" ),
        'a line per held section the landing changed, with its file\'s commit', $r->{all}
    );
    $self->eq_or_die( join( "\n", u_lines($ff) ), '', 'a group not in development gets none' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'status', '--porcelain' )->{out}, '', 'committed' );
    $self->eq_or_die( scalar( grep {/^group\(refresh\): U1, U2, U3 /} subjects($self) ), 1, 'in one commit' );
    $self->match_or_die( $r->{all}, qr/aapp group refresh P-[0-9]+/, 'the group to refresh is named' );
    return 1;
}

sub test_done_refresh_lines_same_parent_only
{
    my ($self) = @_;
    docs_files($self);
    $self->ok_cmd( 'git', 'branch', 'other' );
    my ( undef, $hf ) = docs_group( $self, 'holder', { arch => ["### Inner\ninner, ours\n\n"], map => ["## Map Part\nmap, ours\n\n"] }, base => 'other' );
    my ($gid) = lander($self);
    my $r = group( $self, 'done', $gid );
    $self->eq_or_die( $r->{exit}, 0, 'landed', $r->{all} );
    $self->match_or_die( join( "\n", u_lines($hf) ), qr/\A- \*\*U1\*\* `\.agents\/CODEMAP\.md` · § ## Map Part[^\n]*\z/, 'the codemap section only: its parent did not move', $r->{all} );
    return 1;
}

sub test_done_no_line_for_older_drift
{
    my ($self) = @_;
    docs_files($self);
    my ( undef, $hf ) = docs_group( $self, 'holder', { arch => ["## Quiet\nquiet, ours\n"], map => ["## Map Part\nmap, ours\n\n"] } );
    arch_commit( $self, $ARCH =~ s/^quiet$/quiet, edited by someone/mr );
    map_commit( $self, $MAP =~ s/^map$/map, edited by someone/mr );
    my ($gid) = lander( $self, { arch => [ ( $ARCH =~ /^(## Shared Part\n.*?)(?=^## )/ms )[0] =~ s/^line one$/line one, landed/mr ] } );
    my $r = group( $self, 'done', $gid );
    $self->eq_or_die( $r->{exit}, 0, 'landed', $r->{all} );
    $self->eq_or_die( join( "\n", u_lines($hf) ), '', 'sections stale before the landing get no line' );
    return 1;
}

sub test_done_refresh_lines_once
{
    my ($self) = @_;
    docs_files($self);
    my ( undef, $hf ) = docs_group( $self, 'holder', { arch => ["### Inner\ninner, ours\n\n"], remove => ['- `ARCHITECTURE.md` · § ## Old Part'] } );
    my $open = '- **U4** 2026-12-01 · `ARCHITECTURE.md` · § ### Inner · changed by P-900 (`1234567`) — open';
    $self->perl_call( {}, 'AAPP::Plan', 'ledger_append', $hf, 'refreshes', $open );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: an open refresh line' );
    my ($gid) = lander($self);
    my $r = group( $self, 'done', $gid );
    $self->eq_or_die( $r->{exit}, 0, 'landed', $r->{all} );
    $self->eq_or_die( join( "\n", u_lines($hf) ), $open =~ s/2026-12-01 · //r, 'no second line for an open one, none for a removal both make' );
    return 1;
}

# Usage     : my $lock = held_lock($self, $group_file)
# Purpose   : The ledger lock of a group plan, held by a live process that is not the command's.
# Returns   : The lock's path.
sub held_lock
{
    my ( $self, $file ) = @_;
    my $name = ( $file =~ m{([^/]+)\.md\z} )[0];
    my $lock = $self->perl_call( {}, 'AAPP::Paths', 'lock_path', "amend/$name" )->{ret}[0];
    File::Path::make_path($lock);
    AAPP::Tests::write_text( "$lock/pid", getppid() . "\n" );
    $self->ok_cmd( 'git', 'config', 'aapp.lockWait', '0' );
    return $lock;
}

sub test_done_stands_when_other_group_is_busy
{
    my ($self) = @_;
    docs_files($self);
    my ( $h1, $edited ) = docs_group( $self, 'edited', { arch => ["### Inner\ninner, ours\n\n"] } );
    my ( $h2, $locked ) = docs_group( $self, 'locked', { arch => ["### Inner\ninner, theirs\n\n"] } );
    my ($gid) = lander($self);
    my $text = AAPP::Tests::read_text($edited) . "an uncommitted line\n";
    AAPP::Tests::plan_hand_edit( $edited, $text );
    held_lock( $self, $locked );
    my $r = group( $self, 'done', $gid );
    $self->eq_or_die( $r->{exit}, 0, 'the landing stands', $r->{all} );
    $self->match_or_die( $r->{all}, qr/\Q$h1\E[^\n]*uncommitted/, 'the group with uncommitted changes is told' );
    $self->match_or_die( $r->{all}, qr/\Q$h2\E[^\n]*lock/, 'the locked one too' );
    $self->eq_or_die( AAPP::Tests::read_text($edited), $text, 'the edit untouched' );
    $self->eq_or_die( join( "\n", u_lines($locked) ), '', 'no line under a held lock' );
    return 1;
}

sub test_done_failed_leaves_no_refresh_line
{
    my ($self) = @_;
    docs_files($self);
    my ( undef, $hf ) = docs_group( $self, 'holder', { arch => ["### Inner\ninner, ours\n\n"] } );
    my ($gid) = lander($self);
    my $before = AAPP::Tests::read_text($hf);
    register( $self, 'pre-done', 'gate', 1 );
    my $r = group( $self, 'done', $gid );
    $self->true_or_die( $r->{exit} != 0, 'the gate refuses', $r->{all} );
    $self->eq_or_die( AAPP::Tests::read_text($hf), $before, 'the other group plan is untouched' );
    return 1;
}

sub test_done_refused_while_refresh_open
{
    my ($self) = @_;
    docs_files($self);
    my ( $gid, $file ) = lander($self);
    $self->perl_call( {}, 'AAPP::Plan', 'ledger_append', $file, 'refreshes', '- **U1** 2026-12-01 · `ARCHITECTURE.md` · § ## Quiet · changed by P-900 (`1234567`) — open' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: an open refresh line' );
    my $at = short_id( $self, '.' );
    my $r = group( $self, 'done', $gid );
    $self->true_or_die( $r->{exit} != 0, 'an open refresh line refuses', $r->{all} );
    $self->match_or_die( $r->{all}, qr/U1.*aapp group refresh \Q$gid\E/s, 'naming it and the command' );
    $self->perl_call( {}, 'AAPP::Plan', 'refresh_close', $file, 1 );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: the refresh line closed' );
    $at = arch_commit( $self, $ARCH =~ s/^line five$/line five, meanwhile/mr );
    $r = group( $self, 'done', $gid );
    $self->true_or_die( $r->{exit} != 0, 'a stale section refuses', $r->{all} );
    $self->match_or_die( $r->{all}, qr/'## Shared Part' changed in the file.*aapp group refresh \Q$gid\E/, 'naming it and the command' );
    $self->eq_or_die( short_id( $self, '.' ), $at, 'nothing landed' );
    return 1;
}

sub test_done_refused_on_uncommitted_codemap
{
    my ($self) = @_;
    docs_files($self);
    my ($gid) = lander($self);
    my $at = short_id( $self, '.' );
    AAPP::Tests::write_text( '.agents/CODEMAP.md', "$MAP\nan edit\n" );
    my $r = group( $self, 'done', $gid );
    $self->true_or_die( $r->{exit} != 0, 'refused', $r->{all} );
    $self->match_or_die( $r->{all}, qr/\.agents\/CODEMAP\.md has uncommitted changes/, 'naming the file' );
    $self->eq_or_die( short_id( $self, '.' ), $at, 'nothing landed' );
    $self->eq_or_die( AAPP::Tests::read_text('.agents/CODEMAP.md'), "$MAP\nan edit\n", 'the edit untouched' );
    return 1;
}

sub test_done_codemap_nothing_to_commit
{
    my ($self) = @_;
    docs_files($self);
    my ($gid) = lander( $self, { remove => ['- `.agents/CODEMAP.md` · § ## Old Map'] } );
    my $at = map_commit( $self, $MAP =~ s/^## Old Map\nold map\n//mr );
    my $r  = group( $self, 'done', $gid );
    $self->eq_or_die( $r->{exit}, 0, 'landed', $r->{all} );
    $self->match_or_die( $r->{all}, qr/already gone: ## Old Map/, 'the removal is told as gone' );
    $self->true_or_die( $r->{all} !~ /by hand/, 'no error', $r->{all} );
    $self->eq_or_die( short_id( $self, '.agents' ), $at, 'no commit on the agents branch' );
    return 1;
}

sub test_group_done_refuses_unrecorded
{
    my ($self) = @_;
    docs_files($self);
    my $dev = branch_here($self);
    foreach my $case ( [ 'branch', 'P-901', '.git/tmp-wt' ], [ 'worktree', 'P-902', '' ] ) {
        my ( $where, $member, $wt ) = @{$case};
        my ( $gid, $file ) = $self->group_drafted("unrecorded-$where");
        my $r = group( $self, 'start', $gid, 'base', $dev );
        $self->eq_or_die( $r->{exit}, 0, "$where: started: $r->{all}" );
        $wt = '.workspace/' . ( $gid =~ s/-//r ) if $wt eq '';
        $self->ok_cmd( 'git', 'worktree', 'add', '-q', $wt, AAPP::Tests::plan_value( $file, 'Feature Branch' ) =~ s/`//gr );
        my $sha = $self->commit_in( $wt, 'feature.txt', "$where\n", "feat: $where" );
        $self->ok_cmd( 'git', 'worktree', 'remove', '--force', $wt ) if $where eq 'branch';

        # The change is a member's, archived.
        my $targets = [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => 'feature.txt', why => 'demo' } ) ];
        AAPP::Tests::plan_write( '.plans/done/' . ( $member =~ s/-//r ) . '-member.md',
            AAPP::Tests::plan_fixture( "Plan $member: Member", [ 'Plan ID' => $member, Status => '✅ Done', Group => $gid ], $targets ) );
        AAPP::Tests::plan_set( $file, Members => $member );
        $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
        $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture: a member', '--no-verify' );

        AAPP::Tests::write_text( '.git/aapp-commits', "started 1000000000\n" . $self->ok_cmd( 'git', 'rev-list', $dev )->{out} );
        $r = group( $self, 'done', $gid );
        $self->eq_or_die( $r->{exit}, 1, "$where: refused: $r->{all}" );
        my $short = $self->ok_cmd( 'git', 'rev-parse', '--short', $sha )->{out} =~ s/\s+\z//r;
        my ($line) = $r->{all} =~ /Check and record them: aapp (commit adopt [^\n]*)/;
        $self->eq_or_die( $line, "commit adopt $short plan $gid", "$where: the command names it: $r->{all}" );
        $self->true_or_die( -f $file, "$where: not archived" );
        $r = $self->verb_call( split( / /, $line ) );
        $self->eq_or_die( $r->{exit}, 0, "$where: recorded: " . AAPP::Tests::output_text($r) );
        $r = group( $self, 'done', $gid );
        $self->eq_or_die( $r->{exit}, 0, "$where: then done passes: $r->{all}" );
        $self->true_or_die( !-f $file, "$where: archived" );
    }
    return 1;
}

# Usage     : my $text = arch_part('Shared Part', 'line one' => 'line one, ours', ...)
# Purpose   : A level-2 section of $ARCH with whole lines replaced.
# Returns   : The section's text.
sub arch_part
{
    my ( $name, %swap ) = @_;
    my ($text) = $ARCH =~ /^(## (?:🧪 )?\Q$name\E\n.*?)(?=^## |\z)/ms;
    return swapped( $text, %swap );
}

sub swapped { my ( $text, %swap ) = @_; foreach my $l ( keys %swap ) { $text =~ s/^\Q$l\E$/$swap{$l}/m or die "no line '$l'\n" } return $text; }

# Usage     : hand_edit($file, qr/.../, $new)
# Purpose   : One edit of a plan by hand, uncommitted.
# Returns   : The plan's new text; dies when the pattern is not there.
sub hand_edit
{
    my ( $file, $from, $to ) = @_;
    my $text = AAPP::Tests::read_text($file);
    $text =~ s/$from/$to/ or die AAPP::Tests::where() . ": no match of $from\n";
    AAPP::Tests::plan_hand_edit( $file, $text );
    return $text;
}

# Usage     : u_open($self, $file, 'ARCHITECTURE.md', '## Quiet', ...)
# Purpose   : Committed open refresh lines of a group, one per file and heading, changed by P-900.
# Returns   : 1
sub u_open
{
    my ( $self, $file, @pairs ) = @_;
    while ( my ( $doc, $heading ) = splice( @pairs, 0, 2 ) ) {
        my $n = $self->perl_call( {}, 'AAPP::Plan', 'ledger_next', $file, 'U' )->{ret}[0];
        $self->perl_call( {}, 'AAPP::Plan', 'ledger_append', $file, 'refreshes', "- **U$n** 2026-12-01 · `$doc` · § $heading · changed by P-900 (`1234567`) — open" );
    }
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: open refresh lines' );
    return 1;
}

# Usage     : my @decisions = d_lines($file)
# Purpose   : The decision lines of a group plan, without their dates.
# Returns   : The lines.
sub d_lines { my ($file) = @_; return map { s/^(- \*\*D[0-9]+\*\* )[0-9-]+ · /$1/r } grep {/^- \*\*D[0-9]+\*\*/} split( /\n/, AAPP::Tests::read_text($file) ); }

sub plans_tip { my ($self) = @_; return short_id( $self, '.plans' ); }
sub plans_dirty { my ($self) = @_; return $self->ok_cmd( 'git', '-C', '.plans', 'status', '--porcelain' )->{out}; }

# Usage     : my $r = refreshed($self, $gid, 'label')  /  my $r = waits($self, $gid, 'label', qr/.../)
# Purpose   : 'aapp group refresh' that commits (one commit, nothing left uncommitted), or that refuses with
#             the pattern and commits nothing.
# Returns   : The call's result.
sub refreshed
{
    my ( $self, $gid, $label ) = @_;
    my $count = scalar( subjects($self) );
    my $r     = group( $self, 'refresh', $gid );
    $self->eq_or_die( $r->{exit}, 0, "$label: refreshed", $r->{all} );
    $self->eq_or_die( scalar( subjects($self) ), $count + 1, "$label: in one commit" );
    $self->eq_or_die( plans_dirty($self), '', "$label: nothing left uncommitted" );
    return $r;
}

sub waits
{
    my ( $self, $gid, $label, $pattern ) = @_;
    my $tip = plans_tip($self);
    my $r   = group( $self, 'refresh', $gid );
    $self->true_or_die( $r->{exit} != 0, "$label: refused", $r->{all} );
    $self->match_or_die( $r->{all}, $pattern, "$label: told" );
    $self->eq_or_die( plans_tip($self), $tip, "$label: nothing committed" );
    return $r;
}

sub test_check_reports_refresh_and_stale_base
{
    my ($self) = @_;
    docs_files($self);
    my ( $gid, $file ) = docs_group( $self, 'holder', { arch => ["## Quiet\nquiet, ours\n"] } );
    my %f = findings( $self, $gid );
    $self->eq_or_die( ( $f{drift} // '' ) . ( $f{refresh} // '' ), '', 'neither before the parent moves' );
    arch_commit( $self, swapped( $ARCH, 'quiet' => 'quiet, theirs' ) );
    u_open( $self, $file, '.agents/CODEMAP.md' => '## Map Part' );
    %f = findings( $self, $gid );
    $self->match_or_die( $f{drift} // '', qr/'## Quiet' changed in the file.*aapp group refresh \Q$gid\E/, 'a change of the parent its feature branch does not hold yet' );
    $self->eq_or_die( $f{refresh}, "U1 is open: `.agents/CODEMAP.md` § ## Map Part, changed by P-900; run 'aapp group refresh $gid'", 'the open refresh line' );
    return 1;
}

sub test_refresh_clean_merge
{
    my ($self) = @_;
    docs_files($self);
    my ( $hid, $hf ) = docs_group( $self, 'holder', { arch => [ arch_part( 'Shared Part', 'line five' => 'line five, ours' ) ] } );
    my ($gid) = lander($self);
    my $r = group( $self, 'done', $gid );
    $self->eq_or_die( $r->{exit}, 0, 'another group landed', $r->{all} );
    $self->verb_call( 'plan', 'active', $hid );
    $self->ok_cmd( 'git', 'config', 'core.hooksPath', Cwd::getcwd() . '/.githooks' );
    my $before = AAPP::Tests::read_text($hf);
    hand_edit( $hf, qr/^line five, ours$/m, 'line five, smuggled' );
    my $direct = $self->run_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'a design edit' );
    $self->match_or_die( $direct->{out} . $direct->{err}, qr/Design Lock/, 'the installed hooks refuse a design edit without its decision' );
    $self->ok_cmd( 'git', '-C', '.plans', 'reset', '-q' );
    AAPP::Tests::plan_hand_edit( $hf, $before );

    refreshed( $self, $hid, 'a section changed elsewhere' );
    my $text = AAPP::Tests::read_text($hf);
    $self->match_or_die( $text, qr/^line one, landed\nline two\nline three\nline four\nline five, ours\n\n### Inner\ninner, landed\n/m, 'both changes are in the section' );
    my $full = $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
    $self->match_or_die( $text, qr/^<!-- aapp-base: $full [0-9a-f]{64} -->\n````markdown\n## Shared Part$/m, 'its base line is the parent as it is now' );
    $self->eq_or_die( join( '|', d_lines($hf) ), "- **D1** § Shared Part · refreshed: changed by $gid", 'one Decisions line, naming who changed it' );
    $self->match_or_die( join( '|', u_lines($hf) ), qr/\A- \*\*U1\*\* [^|]* — refreshed\z/, 'the refresh line closed' );
    $self->true_or_die( index( group( $self, 'check', $hid )->{all}, '[drift]' ) < 0, 'no section is stale any more' );
    return 1;
}

sub test_refresh_without_line
{
    my ($self) = @_;
    docs_files($self);
    my ( $gid, $file ) = docs_group( $self, 'holder', { arch => [ arch_part( 'Old Part', 'old' => 'old' ) . "ours\n" ], map => ["## Map Part\nmap\nsecond, ours\n\n"] } );
    my $at = arch_commit( $self, $ARCH =~ s/^## 🧪 Old Part$/## 🧪 Old Part\nabove, theirs/mr );
    refreshed( $self, $gid, 'a section no landing announced' );
    my $branch = branch_here($self);
    $self->eq_or_die( join( '|', d_lines($file) ), "- **D1** § 🧪 Old Part · refreshed from $branch (`$at`)", 'its Decisions line names the branch and the commit' );
    $self->match_or_die( AAPP::Tests::read_text($file), qr/^## 🧪 Old Part\nabove, theirs\nold\n\nours$/m, 'merged' );
    return 1;
}

# Usage     : my ($gid, $file) = conflict_scene($self)
# Purpose   : A group holding '## Shared Part' and '## Quiet', both changed on the parent: the first in the
#             line the group changed, the second elsewhere.
# Returns   : Its id and its file.
sub conflict_scene
{
    my ($self) = @_;
    docs_files($self);
    my ( $gid, $file ) = docs_group( $self, 'holder', { arch => [ arch_part( 'Shared Part', 'line one' => 'line one, ours' ), arch_part( 'Quiet', 'quiet' => 'quiet, ours' ) ] } );
    arch_commit( $self, swapped( $ARCH, 'line one' => 'line one, theirs', 'quiet four' => 'quiet four, theirs' ) );
    return ( $gid, $file );
}

my $CONFLICT = qr/^<<<<<<< [^\n]*\nline one, ours\n(?:\|\|\|\|\|\|\| .*?)?=======\nline one, theirs\n>>>>>>> [^\n]*$/ms;

sub test_refresh_conflict_then_resolved
{
    my ($self) = @_;
    my ( $gid, $file ) = conflict_scene($self);
    waits( $self, $gid, 'a conflict', qr/'## Shared Part' has conflict markers/ );
    my $text = AAPP::Tests::read_text($file);
    $self->match_or_die( $text, $CONFLICT, 'the markers are in the group plan' );
    $self->match_or_die( $text, qr/^quiet, ours\nquiet two\nquiet three\nquiet four, theirs$/m, 'the clean section merged beside it' );
    waits( $self, $gid, 'markers left', qr/'## Shared Part' has conflict markers/ );
    $self->eq_or_die( AAPP::Tests::read_text($file), $text, 'and the plan unchanged by it' );
    hand_edit( $file, $CONFLICT, 'line one, ours and theirs' );
    refreshed( $self, $gid, 'the conflict settled' );
    $self->eq_or_die( join( '|', map {/§ ([^·]*) ·/} d_lines($file) ), 'Shared Part|Quiet', 'a Decisions line for each' );
    return 1;
}

sub test_refresh_parent_moves_meanwhile
{
    my ($self) = @_;
    my ( $gid, $file ) = conflict_scene($self);
    waits( $self, $gid, 'a conflict', qr/'## Shared Part'/ );
    my $text = AAPP::Tests::read_text($file);
    arch_commit( $self, swapped( $ARCH, 'line one' => 'line one, theirs', 'quiet four' => 'quiet four, theirs', 'line four' => 'line four, later' ) );
    waits( $self, $gid, 'the parent moved, markers left', qr/'## Shared Part' has conflict markers/ );
    $self->eq_or_die( AAPP::Tests::read_text($file), $text, 'nothing is merged on top of markers' );
    hand_edit( $file, $CONFLICT, 'line one, settled' );
    refreshed( $self, $gid, 'settled after the parent moved' );
    $self->match_or_die( AAPP::Tests::read_text($file), qr/^line one, settled\nline two\nline three\nline four, later\n/m, 'the later change is merged in too' );
    return 1;
}

sub test_refresh_removed_section
{
    my ($self) = @_;
    docs_files($self);
    my ( $gid, $file ) = docs_group( $self, 'holder', { arch => [ "## 🧪 Old Part\nold, ours\n\n", "## Quiet\nquiet, ours\n" ] } );
    arch_commit( $self, $ARCH =~ s/^## 🧪 Old Part\n.*\z//msr );
    u_open( $self, $file, 'ARCHITECTURE.md' => '## 🧪 Old Part', 'ARCHITECTURE.md' => '## Quiet' );
    my $before = AAPP::Tests::read_text($file);
    my $r = waits( $self, $gid, 'sections removed from the file', qr/'## 🧪 Old Part' is no longer in the file.*'## Quiet' is no longer in the file/s );
    $self->eq_or_die( AAPP::Tests::read_text($file), $before, 'the plan unchanged' );
    hand_edit( $file, qr/^<!-- aapp-base: [^\n]*\n(?=````markdown\n## 🧪 Old Part$)/m, '' );
    hand_edit( $file, qr/^<!-- aapp-base: [^\n]*\n````markdown\n## Quiet\n.*?^````\n/ms, '' );
    refreshed( $self, $gid, 'one kept, one dropped' );
    my $text = AAPP::Tests::read_text($file);
    $self->match_or_die( $text, qr/^<!-- aapp-base: new -->\n````markdown\n## 🧪 Old Part$/m, 'the kept one is a new section' );
    $self->eq_or_die( join( '|', map {/§ (.*)/} d_lines($file) ), 'Quiet · refreshed: changed by P-900', 'the dropped one has its Decisions line' );
    $self->eq_or_die( scalar( grep {/ — refreshed$/} u_lines($file) ), 2, 'both refresh lines closed' );
    return 1;
}

sub test_refresh_stale_removal_confirmed
{
    my ($self) = @_;
    docs_files($self);
    my ( $gid, $file ) = docs_group( $self, 'holder', { remove => [ '- `ARCHITECTURE.md` · § ## 🧪 Old Part', '- `ARCHITECTURE.md` · § ## Quiet' ] } );
    my $full = sub { return $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r };
    my $was  = $full->();
    arch_commit( $self, swapped( $ARCH, 'old' => 'old, rewritten', 'quiet' => 'quiet, rewritten' ) );
    waits( $self, $gid, 'changed sections to be removed', qr/'## 🧪 Old Part' is to be removed, but changed.*'## Quiet' is to be removed/s );
    $self->eq_or_die( plans_dirty($self), '', 'nothing stamped' );
    hand_edit( $file, qr/^<!-- aapp-base: [^\n]*\n(?=- `ARCHITECTURE\.md` · § ## 🧪 Old Part$)/m, '' );
    hand_edit( $file, qr/^<!-- aapp-base: [^\n]*\n- `ARCHITECTURE\.md` · § ## Quiet\n/m, '' );
    refreshed( $self, $gid, 'one confirmed, one kept' );
    my ( $text, $now ) = ( AAPP::Tests::read_text($file), $full->() );
    $self->match_or_die( $text, qr/^<!-- aapp-base: $now [0-9a-f]{64} -->\n- `ARCHITECTURE\.md` · § ## 🧪 Old Part$/m, 'the confirmed removal has its new base line' );
    $self->eq_or_die( join( '|', map {/§ ([^·]*) ·/} d_lines($file) ), 'Quiet', 'the deleted line has its Decisions line' );
    return 1;
}

sub test_refresh_unreachable_base_refused
{
    my ($self) = @_;
    docs_files($self);
    my ( $gid, $file ) = docs_group( $self, 'holder', { arch => [ arch_part( 'Shared Part', 'line five' => 'line five, ours' ) ] } );
    my $gone = 'd' x 40;
    hand_edit( $file, qr/^(<!-- aapp-base: )[0-9a-f]{40} (?=[0-9a-f]{64} -->$)/m, "<!-- aapp-base: $gone " );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: a base commit git cannot find' );
    arch_commit( $self, swapped( $ARCH, 'line one' => 'line one, theirs' ) );
    waits( $self, $gid, 'an unreachable base', qr/'## Shared Part' changed, and the text at its base commit cannot be read/ );
    hand_edit( $file, qr/^<!-- aapp-base: $gone [^\n]*\n/m, '' );
    refreshed( $self, $gid, 'the base line deleted' );
    $self->match_or_die( AAPP::Tests::read_text($file), qr/^<!-- aapp-base: (?!$gone)[0-9a-f]{40} [0-9a-f]{64} -->\n````markdown\n## Shared Part$/m, 'stamped anew' );
    return 1;
}

sub test_refresh_other_edit_refused
{
    my ($self) = @_;
    docs_files($self);
    my ( $gid, $file ) = docs_group( $self, 'holder', { arch => [ arch_part( 'Shared Part', 'line five' => 'line five, ours' ), "## Quiet\nquiet, ours\n" ] } );
    arch_commit( $self, swapped( $ARCH, 'line one' => 'line one, theirs' ) );
    my $committed = AAPP::Tests::read_text($file);
    my $quiet     = qr/^<!-- aapp-base: [^\n]*\n(````markdown\n## Quiet\nquiet, ours)$/m;
    my @edits     = (
        [ 'another section',                qr/^quiet, ours$/m,                  'quiet, edited',                     qr/'## Quiet' of ARCHITECTURE\.md/ ],
        [ 'its base line deleted',          $quiet,                              "````markdown\n## Quiet\nquiet, ours",   qr/'## Quiet' of ARCHITECTURE\.md/ ],
        [ 'its text and base line changed', $quiet,                              "````markdown\n## Quiet\nquiet, edited", qr/'## Quiet' of ARCHITECTURE\.md/ ],
        [ 'a new removal', qr/(?=^<!-- AAPP-GROUP-SPEC:END -->)/m, "### Remove\n- `ARCHITECTURE.md` · § ## 🧪 Old Part\n", qr/'## 🧪 Old Part' of/ ],
        [ 'the header',                     qr/^\* \*\*Landing:\*\* feature$/m,  '* **Landing:** parent',             qr/the header/ ],
        [ 'the goal',                       qr/^(## 1\. Goal)$/m,                "## 1. Goal\nanother goal",          qr/## 1\. Goal/ ],
        [ 'the members',                    qr/^(## 3\. Members & Order[^\n]*)$/m, "## 3. Members & Order\nanother line", qr/## 3\. Members/ ],
        [ 'the questions',                  qr/^\* \[x\] \*\*Question 1:\*\*/m,  '* [ ] **Question 1:**',             qr/Open Questions/ ],
    );
    foreach my $e (@edits) {
        AAPP::Tests::plan_hand_edit( $file, $committed );
        my $edited = hand_edit( $file, $e->[1], $e->[2] );
        waits( $self, $gid, $e->[0], $e->[3] );
        $self->eq_or_die( AAPP::Tests::read_text($file), $edited, "$e->[0]: nothing written" );
    }
    return 1;
}

sub test_refresh_closes_settled_lines
{
    my ($self) = @_;
    docs_files($self);
    my ( $gid, $file ) = docs_group( $self, 'holder', { arch => ["## Quiet\nquiet, ours\n"] } );
    my $r = group( $self, 'refresh', $gid );
    $self->eq_or_die( $r->{exit}, 0, 'nothing stale: no refusal', $r->{all} );
    $self->match_or_die( $r->{all}, qr/nothing to refresh/, 'told' );
    u_open( $self, $file, 'ARCHITECTURE.md' => '## Quiet', '.agents/CODEMAP.md' => '## Map Part' );
    refreshed( $self, $gid, 'lines already settled' );
    $self->eq_or_die( scalar( grep {/ — refreshed$/} u_lines($file) ), 2, 'a section that matches again, and one no longer held, are closed' );
    $self->eq_or_die( join( '|', d_lines($file) ), '', 'no Decisions line' );
    return 1;
}

sub test_refresh_owner_and_lock
{
    my ($self) = @_;
    docs_files($self);
    my ( $gid, $file ) = docs_group( $self, 'holder', { arch => [ arch_part( 'Shared Part', 'line five' => 'line five, ours' ) ] } );
    arch_commit( $self, swapped( $ARCH, 'line one' => 'line one, theirs' ) );
    my $bound = AAPP::Tests::read_text('.git/aapp_active_plan');
    unlink('.git/aapp_active_plan');
    waits( $self, $gid, 'a checkout not bound to the group', qr/only a checkout bound to a plan of group \Q$gid\E/ );
    AAPP::Tests::write_text( '.git/aapp_active_plan', $bound );
    my $lock = held_lock( $self, $file );
    waits( $self, $gid, 'a held ledger lock', qr/lock is still held/ );
    $self->eq_or_die( plans_dirty($self), '', 'nothing written' );
    File::Path::remove_tree($lock);
    refreshed( $self, $gid, 'the lock released' );
    return 1;
}

sub test_refresh_before_start_refused
{
    my ($self) = @_;
    docs_files($self);
    my ($gid) = docs_group( $self, 'icy', { arch => ["## Quiet\nquiet, ours\n"] }, frozen => 1 );
    waits( $self, $gid, 'a frozen group', qr/Frozen.*aapp plan commit \Q$gid\E/s );
    return 1;
}

sub test_refresh_json_and_events
{
    my ($self) = @_;
    $self->enable_log( Cwd::getcwd() );
    my ( $gid, $file ) = conflict_scene($self);
    u_open( $self, $file, 'ARCHITECTURE.md' => '## Quiet' );
    my $pre  = register( $self, 'pre-group',  'gate' );
    my $post = register( $self, 'post-group', 'notify' );
    my $read = sub { my ( undef, $d ) = AAPP::JSON::decode( $_[0] ); return $d };
    my $list = sub { return join( '|', map {"$_->{file} $_->{heading}"} @{ $_[0] } ) };

    my $r = $self->verb_call( 'group', 'refresh', $gid, 'json' );
    $self->true_or_die( $r->{exit} != 0, 'waiting: refused' );
    my $d = $read->( $r->{out} =~ /\S/ ? $r->{out} : $r->{err} );
    $self->eq_or_die( $list->( $d->{waiting} ), 'ARCHITECTURE.md ## Shared Part', 'the error document names what waits', $r->{out} . $r->{err} );
    $self->true_or_die( !-e $post, 'no post-group for a refusal' );

    hand_edit( $file, $CONFLICT, 'line one, settled' );
    $r = $self->verb_call( 'group', 'refresh', $gid, 'json' );
    $self->eq_or_die( $r->{exit}, 0, 'settled', $r->{out} . $r->{err} );
    $d = $read->( $r->{out} );
    $self->eq_or_die( $d->{group}, $gid, 'the group' );
    $self->eq_or_die( $list->( $d->{refreshed} ), 'ARCHITECTURE.md ## Shared Part|ARCHITECTURE.md ## Quiet', 'the sections refreshed' );
    $self->eq_or_die( join( '|', @{ $d->{closed} } ), 'U1', 'the lines closed' );
    $self->eq_or_die( $d->{commit}, plans_tip($self), 'the commit' );
    my $payload = AAPP::Tests::read_text($post);
    $self->true_or_die( AAPP::Tests::json_holds( AAPP::Tests::read_text($pre), '"event": "refresh"' ), 'pre-group carries the word' );
    $self->true_or_die( AAPP::Tests::json_holds( $payload, '"group": "' . $gid . '"' ) && AAPP::Tests::json_holds( $payload, '"commit": "' . $d->{commit} . '"' ), 'post-group carries the group and the commit', $payload );
    $self->event_or_die( $r, 'group', 'refresh' );

    $d = $read->( $self->verb_call( 'group', 'refresh', $gid, 'json' )->{out} );
    $self->eq_or_die( $d->{commit} . scalar( @{ $d->{refreshed} } ), '0', 'nothing to do: an empty commit and no section' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
