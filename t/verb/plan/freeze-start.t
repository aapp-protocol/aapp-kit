package AAPP::T::Verb::Plan::FreezeStart;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd        ();
use File::Path ();
use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/freeze-start.t
# Checks only: each reads the snapshot of A049 (t/actions/E2.pm; inventory .plans/pickup/salvage/freeze-start.md).

our %NEEDS = map { ( $_ => ['A049'] ) } qw(test_freezes_and_activates test_refuses_unresolved_questions test_refuses_non_incubator_plan
    test_records_base_sha_and_branch test_refuses_target_with_pending_fix test_worktree_freeze_start_creates_and_records test_refuses_uncommitted_plan_edits test_freeze_start_fills_invariants
    test_freeze_start_refuses_blocked_plan);

# Usage     : my $r = call($self, 'ready')
# Purpose   : One named call of A049; 'all' holds stdout and stderr.
# Returns   : { exit, out, err, all }.
sub call
{
    my ( $self, $name ) = @_;
    my $r = $self->action('A049')->{results}{$name} // die AAPP::Tests::where() . ": A049 has no call '$name'\n";
    return { %{$r}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

# Usage     : my $f = facts($self, 'ready')
# Purpose   : The facts of one A049 case.
# Returns   : The hash.
sub facts { my ( $self, $name ) = @_; return $self->action('A049')->{facts}{$name}; }

# Usage     : my $yes = has_line($text, $line)
# Purpose   : Whether the text holds the line, whole.
# Returns   : 1 or ''.
sub has_line { my ( $text, $line ) = @_; return ( grep { $_ eq $line } split( /\n/, $text ) ) ? 1 : ''; }

sub test_freeze_start_fills_invariants
{
    my ($self) = @_;
    my $f = facts( $self, 'ready' );
    my $r = call( $self, 'ready' );
    $self->true_or_die( $r->{exit} == 0, 'exit 0', $r->{all} );
    $self->eq_or_die( AAPP::T::Actions::E2::protocol_inner( $f->{text} ) // '', AAPP::T::Actions::E2::kit_invariants( $self->{kit} ), "the kit's invariants between the markers" );
    $self->eq_or_die( $f->{scratch} // '', AAPP::Tests::read_text("$self->{kit}/templates/checklists/execution-scratch.md"), 'the scratch file holds the execution skeleton' );
    return 1;
}

sub test_freezes_and_activates
{
    my ($self) = @_;
    my $f = facts( $self, 'ready' );
    my $r = call( $self, 'ready' );
    $self->true_or_die( $r->{exit} == 0, 'exit 0', $r->{all} );
    $self->true_or_die( has_line( $f->{text}, AAPP::Tests::field_line( 'Status', '⚡ In Development' ) ), 'in development' );
    $self->eq_or_die( $f->{buffer}, $f->{id}, 'the buffer' );
    $self->true_or_die( index( $f->{text}, 'Plan frozen and activated into ⚡ In Development via freeze-start.' ) >= 0, 'the changelog line' );
    $self->eq_or_die( $f->{subject},   "plan(start): freeze and activate $f->{id} into development", 'the commit subject' );
    $self->eq_or_die( $f->{porcelain}, '', 'committed' );
    return 1;
}

sub test_refuses_unresolved_questions
{
    my ($self) = @_;
    my $f = facts( $self, 'open' );
    $self->eq_or_die( call( $self, 'open' )->{exit}, 1, 'exit' );
    $self->true_or_die( $f->{same},        'the plan unchanged' );
    $self->true_or_die( $f->{buffer_same}, 'the buffer untouched' );
    return 1;
}

sub test_refuses_non_incubator_plan
{
    my ($self) = @_;
    $self->eq_or_die( call( $self, 'again' )->{exit}, 1, 'exit' );
    $self->true_or_die( facts( $self, 'again' )->{same}, 'the plan unchanged' );
    return 1;
}

sub test_records_base_sha_and_branch
{
    my ($self) = @_;
    my $f = facts( $self, 'ready' );
    my $base = AAPP::Tests::field_line( 'Base', "`$f->{sha}` ($f->{branch})" );
    $self->true_or_die( has_line( $f->{text}, $base ), 'the Base line', $base );
    return 1;
}

sub test_refuses_target_with_pending_fix
{
    my ($self) = @_;
    my $r = call( $self, 'queued' );
    $self->eq_or_die( $r->{exit}, 1, 'exit' );
    $self->true_or_die( index( $r->{all}, 'src/i01.py has a pending fix (#3)' ) >= 0, 'naming the fix', $r->{all} );
    $self->true_or_die( facts( $self, 'queued' )->{same}, 'the plan unchanged' );
    return 1;
}

sub test_worktree_freeze_start_creates_and_records
{
    my ($self) = @_;
    my $f = facts( $self, 'worktree' );
    my $n = $f->{id} =~ s/^P-//r;
    my $r = call( $self, 'worktree' );
    $self->true_or_die( $r->{exit} == 0, 'exit 0', $r->{all} );
    $self->true_or_die( $f->{link}, 'the .plans link in the worktree' );
    $self->true_or_die( has_line( $f->{text}, AAPP::Tests::field_line( 'Worktree', ".workspace/P$n (plan/P$n-$f->{slug})" ) ), 'the Worktree line' );
    my $base = AAPP::Doc::Head::base_parse( ( AAPP::Doc::Head->from_text( $f->{text}, undef ) )[1]->header('Base') // '' );
    $self->eq_or_die( ( $base // {} )->{branch}, 'develop', 'the Base on develop' );
    $self->eq_or_die( $f->{buffer}, $f->{id}, 'bound in the worktree' );
    return 1;
}

sub test_refuses_uncommitted_plan_edits
{
    my ($self) = @_;
    my $f = facts( $self, 'uncommitted' );
    my $r = call( $self, 'uncommitted' );
    $self->eq_or_die( $r->{exit}, 1, 'exit' );
    $self->true_or_die( $r->{all} =~ /aapp plan commit/, 'names the commit verb', $r->{all} );
    $self->true_or_die( $f->{same},      'the plan unchanged' );
    $self->true_or_die( $f->{head_same}, 'nothing committed' );
    $self->eq_or_die( $f->{status}, '🟣 Under Review', 'still under review' );
    return 1;
}

sub test_freeze_start_refuses_blocked_plan
{
    my ($self) = @_;
    my $f = facts( $self, 'blocked' );
    my $r = call( $self, 'blocked' );
    $self->eq_or_die( $r->{exit}, 1, 'exit 1' );
    $self->true_or_die( has_line( $r->{all}, '#10' ) || index( $r->{all}, '#10' ) >= 0, 'names the blocker', $r->{all} );
    $self->true_or_die( $f->{same}, 'plan untouched' );
    return 1;
}

sub test_plan_freeze_start_switches_group
{
    my ($self) = @_;
    $self->fresh_repo('plan-freeze-start-group');
    my ( $gid, $file, $branch ) = $self->group_drafted( 'switch-fs', 'unfrozen' );
    my $r = $self->verb_call( 'plan', 'freeze-start', $gid, 'base', $branch );
    $self->eq_or_die( $r->{exit}, 0, 'aapp plan freeze-start <gid> runs', AAPP::Tests::output_text($r) );
    my @s = split( /\n/, $self->ok_cmd( 'git', '-C', '.plans', 'log', '-2', '--format=%s' )->{out} );
    $self->match_or_die( $s[1] // '', qr/^plan\(freeze\):/, 'the group frozen first' );
    $self->eq_or_die( $s[0], "group(start): $gid on feature/switch-fs", 'then started by group start' );
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Status' ), '⚡ In Development', 'in development' );
    return 1;
}

# Usage     : my ($id, $file) = ready_plan($self, $name)
# Purpose   : A fresh project in the scratch folder <name>, hooks off, with a drafted plan whose one
#             Target File is src/a.py and whose question is ticked, committed: ready to freeze-start.
# Returns   : The plan id and its file.
sub ready_plan
{
    my ( $self, $name ) = @_;
    my $dir = "$self->{scratch}/$name";
    File::Path::make_path($dir);
    chdir($dir) or die "cannot enter $dir: $!\n";
    $self->init_project();
    $self->hookless();
    my $id = 'P-' . ( $self->ok_cmd( 'git', 'config', 'aapp.planId' )->{out} =~ s/\s+\z//r );
    $self->true_or_die( $self->verb_call( 'draft', $name )->{exit} == 0, "$name drafted" );
    my ($file) = glob(".plans/current/P*-$name.md");
    my $text = AAPP::Tests::read_text($file);
    $text =~ s/^- \[ \] `src\/path\/to\/file\.ext` -> .*$/- [ ] `src\/a.py` -> the target/m;
    $text =~ s/^- \[ \] `NEW FILE` -> .*\n//m;
    $text =~ s/^\* \[ \] \*\*Question 1:\*\*/* [x] **Question 1:**/m;
    AAPP::Tests::write_text( $file, $text );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "fixture: $name" );
    return ( $id, $file );
}

sub test_on_freeze_refusal_starts_nothing
{
    my ($self) = @_;
    foreach my $mode (qw(off on)) {
        my ( $id, $file ) = ready_plan( $self, "on-freeze-start-$mode" );
        $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', $mode );
        my $marker = Cwd::getcwd() . '/.git/on-start-ran';
        my $start  = $self->register_hook( 'on-start', "touch '$marker'" );
        my $freeze = $self->register_hook( 'on-freeze', 'exit 1' );
        AAPP::Tests::write_registry( AAPP::Tests::registry_line( 'on-freeze', $freeze, 30, 'gate' ) . AAPP::Tests::registry_line( 'on-start', $start, 30, 'gate' ) );
        my $head = $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out};
        my $r    = $self->verb_call( 'freeze-start', $id );
        my $all  = AAPP::Tests::output_text($r);
        $self->true_or_die( $r->{exit} != 0, "worktrees $mode: a refusing on-freeze refuses the freeze-start", $all );
        $self->match_or_die( $all, qr/on-freeze/, "worktrees $mode: naming on-freeze" );
        $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Status' ), '🟣 Under Review', "worktrees $mode: no lock" );
        $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out}, $head, "worktrees $mode: no commit" );
        $self->true_or_die( !-e $marker, "worktrees $mode: on-start did not run" );
        $self->true_or_die( !glob('.workspace/*'), "worktrees $mode: no plan worktree" );
    }
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
