package AAPP::T::Core::Implemented;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use File::Copy  ();
use File::Path  ();
use AAPP::Doc::Ledger  ();
use AAPP::Doc::Targets ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/implemented.md. Run alone: prove -l t/core/implemented.t
# Each test starts from its own copy of an initialized project.

# Usage     : fixture($self)
# Purpose   : An initialized project.
# Returns   : 1
sub fixture { my ($self) = @_; return $self->init_project(); }

# Usage     : my @ret = call($self, 'implemented_ready', $file)
# Purpose   : An AAPP::Implemented function, run in a fork of the test in the project (the cwd).
# Returns   : The call's result: { exit, out, err, ret, events }.
sub call
{
    my ( $self, $function, @args ) = @_;
    return $self->perl_call( {}, 'AAPP::Implemented', $function, @args );
}

# Usage     : my $ready = ready($self, $file)
# Purpose   : implemented_ready on a plan file.
# Returns   : 1 or 0.
sub ready { my ( $self, $file ) = @_; return call( $self, 'implemented_ready', $file )->{ret}[0]; }

# Usage     : my $file = plan($self, $name, \@tasks, findings => [...], fixes => [...], status => '…', commits => '…', targets => [...], amends => [...], fields => [...])
# Purpose   : A plan in current/ with the §3 tasks given ('x' ticked, ' ' not), §7 findings and §8 fix
#             tasks as written, and one recorded commit unless commits says otherwise; Target Files and
#             '### Amendments' lines when given, and further header fields.
# Returns   : The file, relative to the project.
sub plan
{
    my ( $self, $name, $tasks, %opt ) = @_;
    my ($n) = $name =~ /^(?:P|fix-)(\d+)/;
    my $id = "P-$n";
    my $file = ".plans/current/$name.md";
    AAPP::Tests::plan_write(
        $file,
        AAPP::Tests::plan_fixture(
            "🗺️ Plan $id: Fixture",
            [ 'Plan ID' => $id, Status => $opt{status} // '⚡ In Development', Commits => $opt{commits} // '`abc1234`', @{ $opt{fields} // [] } ],
            [ 'Context & Architectural Goal', 'Fixture plan.' ],
            [ 'Implementation Steps', map { "- [$tasks->[$_]] Task 1." . ( $_ + 1 ) . ': a step.' } 0 .. $#{$tasks} ],
            (   $opt{targets}
                ? [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, ( map { AAPP::Doc::Targets::target_render( { path => $_, why => 'the change.' } ) } @{ $opt{targets} } ),
                    ( $opt{amends} ? ( '', '### Amendments', @{ $opt{amends} } ) : () ) ]
                : () ),
            ( $opt{findings} ? [ 'Implementation Review', @{ $opt{findings} } ] : () ),
            ( $opt{fixes}    ? [ 'Review Fixes',          @{ $opt{fixes} } ]    : () ),
            [ 'Change Log', AAPP::Tests::field_line( '2026-12-26', 'Drafted.' ) ],
        )
    );
    return $file;
}

# Usage     : my $line = finding_line(1, 'open')
# Purpose   : A §7 finding line in a state.
# Returns   : The line.
sub finding_line { my ( $n, $state ) = @_; return "- **F$n** 2026-12-26 · Reviewer · a finding — $state"; }

# Usage     : my ($gid, $gfile, @member_files) = group($self, 2)
# Purpose   : A group drafted with n members added, all in current/.
# Returns   : The group's id and file, then the members' files.
sub group
{
    my ( $self, $count ) = @_;
    my $next = sub { return 'P-' . ( $self->ok_cmd( 'git', 'config', 'aapp.planId' )->{out} =~ s/\s+$//r ); };
    my $gid = $next->();
    $self->ok_cmd( 'aapp', 'group', 'draft', 'the-group' );
    my @files;
    foreach my $i ( 1 .. $count ) {
        my $mid = $next->();
        $self->ok_cmd( 'aapp', 'draft', "member-$i" );
        $self->ok_cmd( 'aapp', 'group', 'add', $gid, $mid, 'last', "member $i" );
        push @files, ( glob( '.plans/current/P' . ( $mid =~ s/^P-//r ) . '-*.md' ) )[0];
    }
    my ($gfile) = glob( '.plans/current/P' . ( $gid =~ s/^P-//r ) . '-*.md' );
    return ( $gid, $gfile, @files );
}

# Usage     : archive($file)
# Purpose   : Moves a member's file to done/, as an archive leaves it.
# Returns   : 1
sub archive
{
    my ($file) = @_;
    File::Path::make_path('.plans/done');
    File::Copy::move( $file, '.plans/done/' . ( $file =~ s{.*/}{}r ) ) or die "cannot move $file: $!\n";
    return 1;
}

sub test_ready_plans
{
    my ($self) = @_;
    $self->eq_or_die( ready( $self, plan( $self, 'P1-all-ticked', [ 'x', 'x' ] ) ),  1, 'every task ticked' );
    $self->eq_or_die( ready( $self, plan( $self, 'P2-one-unticked', [ 'x', ' ' ] ) ), 0, 'a task unticked' );
    $self->eq_or_die( ready( $self, plan( $self, 'P3-no-task', [] ) ),               0, 'no §3 task' );
    $self->eq_or_die( ready( $self, plan( $self, 'fix-9', ['x'] ) ),                 0, 'a mini plan never' );
    return 1;
}

sub test_ready_atomic_needs_commit
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode', 'atomic' );
    my ( undef, $gfile, $m1 ) = group( $self, 1 );
    archive($m1);
    $self->eq_or_die( ready( $self, $gfile ), 1, 'a group plan needs no commit of its own' );
    $self->eq_or_die( ready( $self, plan( $self, 'P11-no-commit', ['x'], commits => 'none' ) ), 0, 'atomic, no commit recorded' );
    $self->eq_or_die( ready( $self, plan( $self, 'P12-committed', ['x'] ) ),                    1, 'atomic, its commit recorded' );
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode', 'microcommits' );
    $self->eq_or_die( ready( $self, plan( $self, 'P13-micro', ['x'], commits => 'none' ) ), 1, 'microcommits, no commit recorded' );
    return 1;
}

sub test_ready_review_items
{
    my ($self) = @_;
    my @all = ( 'x', 'x' );
    $self->eq_or_die( ready( $self, plan( $self, 'P1-open', \@all, findings => [ finding_line( 1, 'open' ) ] ) ), 0, 'an open finding' );
    $self->eq_or_die( ready( $self, plan( $self, 'P2-planned', \@all, findings => [ finding_line( 1, 'planned' ) ], fixes => ['- [ ] F1: rewrite it.'] ) ),
        0, 'a planned finding, its fix unticked' );
    $self->eq_or_die( ready( $self, plan( $self, 'P3-unticked', \@all, findings => [ finding_line( 1, 'done' ) ], fixes => ['- [ ] F1: rewrite it.'] ) ),
        0, 'a fix unticked' );
    $self->eq_or_die( ready( $self, plan( $self, 'P4-declined', \@all, findings => [ finding_line( 1, 'declined: by design' ), finding_line( 2, 'done' ) ], fixes => ['- [x] F2: rewrite it.'] ) ),
        1, 'a declined finding and a done one are settled' );
    return 1;
}

sub test_ready_groups
{
    my ($self) = @_;
    my ( undef, $empty ) = group( $self, 0 );
    $self->eq_or_die( ready( $self, $empty ), 0, 'a group with no member' );
    my ( undef, $gfile, $m1, $m2 ) = group( $self, 2 );
    AAPP::Tests::plan_set( $m1, Status => '🏁 Implemented' );
    archive($m2);
    $self->eq_or_die( ready( $self, $gfile ), 0, 'a member in current/, implemented, keeps its group open' );
    archive($m1);
    $self->eq_or_die( ready( $self, $gfile ), 1, 'every member archived' );
    return 1;
}

sub test_sync_both_ways
{
    my ($self) = @_;
    my $file = plan( $self, 'P1-switch', [ 'x', 'x' ] );
    my $r = call( $self, 'implemented_sync', $file, 'plan commit' );
    $self->eq_or_die( $r->{ret}[0]{event} // '', 'implemented', 'a ready plan in development turns implemented' );
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Status' ), '🏁 Implemented', 'its Status line' );
    my ($ev) = grep { $_->{command} eq 'plan' && $_->{event} eq 'implemented' } @{ $r->{events} };
    $self->eq_or_die( join( ',', map { $ev->{data}{$_} // '' } qw(plan_id trigger) ), 'P-1,plan commit', 'plan.implemented with its plan and trigger' );
    $self->eq_or_die( scalar( @{ call( $self, 'implemented_sync', $file, 'plan commit' )->{ret} } ), 0, 'nothing changes twice' );
    plan( $self, 'P1-switch', [ 'x', ' ' ], status => '🏁 Implemented' );
    $r = call( $self, 'implemented_sync', $file, 'plan commit' );
    $self->eq_or_die( $r->{ret}[0]{event} // '', 'reopened', 'an untick sends it back' );
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Status' ), '⚡ In Development', 'its Status line' );
    $self->true_or_die( ( grep { $_->{event} eq 'reopened' } @{ $r->{events} } ) ? 1 : 0, 'plan.reopened is logged' );
    my $frozen = plan( $self, 'P2-frozen', ['x'], status => '🔷 Frozen' );
    $self->eq_or_die( scalar( @{ call( $self, 'implemented_sync', $frozen, 'plan commit' )->{ret} } ), 0, 'a plan in any other status is left alone' );
    return 1;
}

sub test_holds_and_writes
{
    my ($self) = @_;
    my $file = plan( $self, 'P1-held', ['x'], status => '🏁 Implemented' );
    my @r = map { call( $self, @{$_} )->{ret}[0] } [ 'holds_targets', $file ], [ 'may_write', $file ], [ 'holds_targets', 'in-development' ], [ 'may_write', 'in-development' ],
        [ 'holds_targets', 'frozen' ];
    $self->eq_or_die( join( ',', @r ), '1,0,1,1,0', 'implemented holds but does not write; in development does both; frozen neither' );
    return 1;
}

# Usage     : my $files = work($self, $file [, 'shared'])
# Purpose   : uncommitted_work on a plan file: its own files, or those in a kit worktree.
# Returns   : Its return code and files, joined with ' '.
sub work { my ( $self, $file, $where ) = @_; return join( ' ', @{ call( $self, 'uncommitted_work', $file, $where // 'own' )->{ret} } ); }

sub test_uncommitted_work
{
    my ($self) = @_;
    $self->hookless();
    foreach my $f (qw(changed staged gone clean)) {
        $self->commit_in( '.', "$f.txt", "one\n", "add $f" );
    }
    $self->ok_cmd( 'git', '-C', '.agents', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.agents', 'commit', '-q', '--allow-empty', '--no-verify', '-m', 'fixture: rules' );
    my @targets = qw(changed.txt staged.txt gone.txt new/file.txt clean.txt .agents/CODEMAP.md);
    my %req     = ( date => '2026-12-28', requester => 'P-1', heading => '', summary => 'needed', land_now => 0 );
    my $file    = plan( $self, 'P1-work', ['x'],
        targets => \@targets,
        amends  => [ AAPP::Doc::Ledger::request_render( { %req, n => 1, path => 'granted.txt', state => 'approved (human)' } ), AAPP::Doc::Ledger::request_render( { %req, n => 2, path => 'pending.txt', state => 'pending' } ) ] );
    $self->eq_or_die( work( $self, $file ), RETURN_OK, 'everything committed: no file' );
    $self->eq_or_die( work( $self, $file, 'shared' ), RETURN_OK, 'nor a shared one' );

    AAPP::Tests::write_text( 'changed.txt', "two\n" );
    AAPP::Tests::write_text( 'staged.txt',  "two\n" );
    $self->ok_cmd( 'git', 'add', 'staged.txt' );
    unlink('gone.txt');
    File::Path::make_path('new');
    AAPP::Tests::write_text( $_, "new\n" ) for qw(new/file.txt outside.txt granted.txt pending.txt);
    AAPP::Tests::write_text( '.agents/CODEMAP.md', "# Changed\n" );
    $self->eq_or_die( work( $self, $file ), join( ' ', RETURN_OK, qw(changed.txt gone.txt granted.txt new/file.txt staged.txt) ),
        'changed, staged, deleted and new targets, and an approved request; nothing else' );
    $self->eq_or_die( work( $self, $file, 'shared' ), RETURN_OK . ' .agents/CODEMAP.md', 'the file in .agents, apart from them' );

    $self->ok_cmd( 'git', 'worktree', 'add', '-q', '.workspace/P2', '-b', 'plan/P2-tree', 'HEAD' );
    my $tree = plan( $self, 'P2-tree', ['x'], targets => ['changed.txt'], fields => [ Worktree => '.workspace/P2 (plan/P2-tree)' ] );
    $self->eq_or_die( work( $self, $tree ), RETURN_OK, 'a plan with a worktree is read there, not in the main checkout' );
    AAPP::Tests::write_text( '.workspace/P2/changed.txt', "three\n" );
    $self->eq_or_die( work( $self, $tree ), RETURN_OK . ' changed.txt', 'its own uncommitted change' );

    my ( undef, $gfile ) = group( $self, 0 );
    $self->eq_or_die( work( $self, $gfile ), RETURN_OK, 'a group plan is not checked' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
