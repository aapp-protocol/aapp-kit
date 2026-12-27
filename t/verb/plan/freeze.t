package AAPP::T::Verb::Plan::Freeze;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/freeze.t
# Checks only: each reads the snapshot of its action (t/actions/E1.pm; inventory .plans/pickup/salvage/freeze.md).

our %NEEDS = (
    ( map { ( $_ => ['A037'] ) } qw(test_refuses_unresolved_questions test_refuses_without_target_files test_refuses_unknown_plan
          test_freeze_refuses_bad_changelog_declaration test_refuses_uncommitted_plan_edits test_refuses_plan_out_of_order) ),
    ( map { ( $_ => ['A038'] ) } qw(test_freezes_and_commits test_refuses_non_incubator_plan test_human_freeze_commits_in_lax
          test_freeze_accepts_valid_changelog_declaration test_freeze_pre_start_blocked_plan) ),
    test_commit_failure_is_loud                            => ['A039'],
    test_group_freeze_refuses_missing_architecture_section => ['A041'],
);

# Usage     : my $r = call($self, 'A037', 'no_targets')
# Purpose   : One named call of an action; 'all' holds stdout and stderr.
# Returns   : { exit, out, err, all }.
sub call
{
    my ( $self, $id, $name ) = @_;
    my $r = $self->action($id)->{results}{$name} // die AAPP::Tests::where() . ": $id has no call '$name'\n";
    return { %{$r}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

# Usage     : refused_unchanged($self, 'A037', 'no_targets')
# Purpose   : A freeze case refused with exit 1 and its plan left as it was.
# Returns   : 1; dies on the first miss.
sub refused_unchanged
{
    my ( $self, $id, $name ) = @_;
    my $r = call( $self, $id, $name );
    $self->true_or_die( $r->{exit} == 1, "$name: exit 1", $r->{all} );
    $self->true_or_die( $self->action($id)->{facts}{$name}{same}, "$name: the plan unchanged" );
    return 1;
}

# Usage     : frozen($self, 'A038', 'ready')
# Purpose   : A freeze case that succeeded: exit 0 and the plan Frozen.
# Returns   : 1; dies on the first miss.
sub frozen
{
    my ( $self, $id, $name ) = @_;
    my $r = call( $self, $id, $name );
    $self->true_or_die( $r->{exit} == 0, "$name: exit 0", $r->{all} );
    $self->true_or_die( index( $self->action($id)->{facts}{$name}{status}, '🔷 Frozen' ) >= 0, "$name: frozen" );
    return 1;
}

sub test_freezes_and_commits
{
    my ($self) = @_;
    my $f = $self->action('A038')->{facts};
    frozen( $self, 'A038', 'ready' );
    $self->true_or_die( index( $f->{ready}{text}, 'Plan locked and frozen into 🔷 Frozen via freeze.' ) >= 0, 'the changelog line' );
    $self->eq_or_die( $f->{subject},   "plan(freeze): lock blast radius and greenlight $f->{ready}{id}", 'the commit subject' );
    $self->eq_or_die( $f->{porcelain}, '', 'committed' );
    return 1;
}

sub test_refuses_unresolved_questions
{
    my ($self) = @_;
    refused_unchanged( $self, 'A037', 'open_questions' );
    $self->true_or_die( index( call( $self, 'A037', 'open_questions' )->{all}, 'unresolved open questions' ) >= 0, 'for the open question' );
    return 1;
}

sub test_refuses_without_target_files
{
    my ($self) = @_;
    refused_unchanged( $self, 'A037', 'no_targets' );
    $self->true_or_die( index( call( $self, 'A037', 'no_targets' )->{all}, 'declares no Target Files' ) >= 0, 'for the empty Target Files' );
    return 1;
}

sub test_refuses_unknown_plan
{
    my ($self) = @_;
    $self->eq_or_die( call( $self, 'A037', 'unknown' )->{exit}, 1, 'exit' );
    return 1;
}

sub test_refuses_non_incubator_plan
{
    my ($self) = @_;
    $self->eq_or_die( call( $self, 'A038', 'again' )->{exit}, 1, 'exit' );
    $self->true_or_die( $self->action('A038')->{facts}{again_same}, 'the plan unchanged' );
    return 1;
}

sub test_commit_failure_is_loud
{
    my ($self) = @_;
    my $r = call( $self, 'A039', 'freeze' );
    $self->true_or_die( $r->{exit} != 0, 'exit non-zero' );
    $self->true_or_die( $r->{all} =~ /refusing|failed|error/i, 'says why', $r->{all} );
    return 1;
}

sub test_human_freeze_commits_in_lax
{
    my ($self) = @_;
    $self->eq_or_die( $self->action('A038')->{facts}{ai}, 'lax', 'aiAttribution' );
    return frozen( $self, 'A038', 'ready' );
}

sub test_freeze_refuses_bad_changelog_declaration
{
    my ($self) = @_;
    my $f = $self->action('A037')->{facts};
    foreach my $name (qw(cl_missing cl_bad cl_long)) {
        $self->eq_or_die( call( $self, 'A037', $name )->{exit}, 1, "$name: exit" );
        $self->true_or_die( index( $f->{$name}{status}, 'Frozen' ) < 0, "$name: not frozen" );
    }
    return 1;
}

sub test_freeze_accepts_valid_changelog_declaration { my ($self) = @_; return frozen( $self, 'A038', 'cl_ok' ); }

sub test_freeze_pre_start_blocked_plan
{
    my ($self) = @_;
    my $r = call( $self, 'A038', 'blocked_pre' );
    my $f = $self->action('A038')->{facts}{blocked_pre};
    $self->eq_or_die( $r->{exit}, 0, 'pre-start blocked plan freezes', $r->{all} );
    $self->true_or_die( index( $f->{status}, 'BLOCKED' ) >= 0, 'stays BLOCKED', $f->{status} );
    $self->true_or_die( index( $f->{blocked_on}, '(was 🔷 Frozen)' ) >= 0, 'Blocked On records (was 🔷 Frozen)', $f->{blocked_on} );
    my $rh = call( $self, 'A038', 'blocked_halted' );
    $self->true_or_die( $rh->{exit} != 0, 'halted (was ⚡) blocked plan refused by freeze' );
    return 1;
}

sub test_refuses_plan_out_of_order
{
    my ($self) = @_;
    refused_unchanged( $self, 'A037', 'out_of_order' );
    $self->match_or_die( call( $self, 'A037', 'out_of_order' )->{all}, qr/'Technical Blueprint' carries the number 5, not 2/, 'names the misnumbered section' );
    return 1;
}

sub test_refuses_uncommitted_plan_edits
{
    my ($self) = @_;
    my $f = $self->action('A037')->{facts}{uncommitted};
    refused_unchanged( $self, 'A037', 'uncommitted' );
    $self->true_or_die( call( $self, 'A037', 'uncommitted' )->{all} =~ /aapp plan commit/, 'names the commit verb' );
    $self->true_or_die( $f->{head_same}, 'nothing committed' );
    $self->true_or_die( index( $f->{status}, 'Frozen' ) < 0, 'not frozen' );
    return 1;
}

sub test_group_freeze_refuses_missing_architecture_section
{
    my ($self) = @_;
    my $without = call( $self, 'A041', 'without' );
    $self->true_or_die( $without->{exit} != 0, 'without the section: refused' );
    $self->true_or_die( index( $without->{all}, 'Architecture & Codemap' ) >= 0, 'naming the section', $without->{all} );
    my $with = call( $self, 'A041', 'with' );
    $self->true_or_die( $with->{exit} == 0, 'with No changes.: exit 0', $with->{all} );
    $self->true_or_die( index( $self->action('A041')->{facts}{status}, '🔷 Frozen' ) >= 0, 'frozen' );
    return 1;
}

# Usage     : my ($id, $file) = radius_plan($self, $slug, $target, @oob)
# Purpose   : Drafts a plan whose §4 holds one Target File and the Out of Bounds entries given, its
#             question ticked, and commits it: ready to freeze but for what §4 holds.
# Returns   : The plan id and its file.
sub radius_plan
{
    my ( $self, $slug, $target, @oob ) = @_;
    my $id = 'P-' . ( $self->ok_cmd( 'git', 'config', 'aapp.planId' )->{out} =~ s/\s+\z//r );
    $self->true_or_die( $self->verb_call( 'draft', $slug )->{exit} == 0, "$slug drafted" );
    my ($file) = glob(".plans/current/P*-$slug.md");
    my $text = AAPP::Tests::read_text($file);
    $text =~ s/^- \[ \] `src\/path\/to\/file\.ext` -> .*$/- [ ] `$target` -> the target/m;
    $text =~ s/^- \[ \] `NEW FILE` -> .*\n//m;
    $text =~ s/^- \[ \] `src\/core\/critical_module\.ext` -> .*\n//m;
    my $oob = join( '', map {"- [ ] `$_` -> excluded\n"} @oob );
    $text =~ s/^- \[ \] `src\/auth\/` -> .*\n/$oob/m;
    $text =~ s/^\* \[ \] \*\*Question 1:\*\*/* [x] **Question 1:**/m;
    AAPP::Tests::write_text( $file, $text );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "fixture: $slug" );
    return ( $id, $file );
}

sub test_refuses_target_under_out_of_bounds
{
    my ($self) = @_;
    my $dir = "$self->{scratch}/oob-freeze";
    File::Path::make_path($dir);
    chdir($dir) or die "cannot enter $dir: $!\n";
    $self->init_project();
    $self->hookless();
    my ( $id, $file ) = radius_plan( $self, 'under-oob', 'lib/docs/x.md', 'lib/' );
    my $r   = $self->verb_call( 'freeze', $id );
    my $all = AAPP::Tests::output_text($r);
    $self->true_or_die( $r->{exit} == 1, 'a Target File under its Out of Bounds is refused', $all );
    $self->match_or_die( $all, qr/Target File 'lib\/docs\/x\.md' is under Out of Bounds 'lib\/'/, 'naming both' );
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Status' ), '🟣 Under Review', 'the plan stays in the incubator' );
    my ( $narrow, $narrow_file ) = radius_plan( $self, 'narrowing', 'src/', 'src/secret.py' );
    $r = $self->verb_call( 'freeze', $narrow );
    $self->true_or_die( $r->{exit} == 0, 'a broad Target with a narrower Out of Bounds freezes', AAPP::Tests::output_text($r) );
    $self->eq_or_die( AAPP::Tests::plan_value( $narrow_file, 'Status' ), '🔷 Frozen', 'frozen' );
    return 1;
}

sub test_group_freeze_refuses_block_order
{
    my ($self) = @_;
    my $dir = "$self->{scratch}/group-order-freeze";
    File::Path::make_path($dir);
    chdir($dir) or die "cannot enter $dir: $!\n";
    $self->init_project();
    $self->hookless();
    my $id = 'P-' . ( $self->ok_cmd( 'git', 'config', 'aapp.planId' )->{out} =~ s/\s+\z//r );
    $self->true_or_die( $self->verb_call( 'group', 'draft', 'grp-order' )->{exit} == 0, 'group drafted' );
    my ($file) = glob('.plans/current/P*-grp-order.md');
    my $text = AAPP::Tests::read_text($file);
    $text =~ s/(## 1\. Goal\n.*?\n)(## 2\. Shared Decisions\n.*?\n)(## 3\.)/$2$1$3/s;
    $text =~ s/^\* \[ \] \*\*Question 1:\*\*/* [x] **Question 1:**/m;
    AAPP::Tests::write_text( $file, $text );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: goal after shared decisions' );
    my $r   = $self->verb_call( 'freeze', $id );
    my $all = AAPP::Tests::output_text($r);
    $self->true_or_die( $r->{exit} == 1, 'a group with misordered default sections is refused', $all );
    $self->match_or_die( $all, qr/the section 'Goal' is out of order/, 'naming the section' );
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Status' ), '🟣 Under Review', 'the group stays in the incubator' );
    return 1;
}

# Usage     : my ($id, $file) = hooked_plan($self, $name)
# Purpose   : A fresh project in the scratch folder <name>, hooks off, with a plan ready to freeze.
# Returns   : The plan id and its file.
sub hooked_plan
{
    my ( $self, $name ) = @_;
    my $dir = "$self->{scratch}/$name";
    File::Path::make_path($dir);
    chdir($dir) or die "cannot enter $dir: $!\n";
    $self->init_project();
    $self->hookless();
    return radius_plan( $self, $name, 'src/a.py' );
}

sub test_on_freeze_refusal_restores_plan
{
    my ($self) = @_;
    my ( $id, $file ) = hooked_plan( $self, 'on-freeze-refuses' );
    $self->register_hook( 'on-freeze', 'exit 1' );
    my $head = $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out};
    my $r    = $self->verb_call( 'freeze', $id );
    my $all  = AAPP::Tests::output_text($r);
    $self->true_or_die( $r->{exit} != 0, 'a refusing on-freeze refuses the freeze', $all );
    $self->match_or_die( $all, qr/on-freeze action delegate failed for '\Q$id\E'/, 'naming the delegate' );
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Status' ), '🟣 Under Review', 'the plan is not frozen' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out}, $head, 'nothing committed' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'status', '--porcelain' )->{out}, '', 'the plan file restored' );
    return 1;
}

sub test_on_freeze_runs_before_commit
{
    my ($self) = @_;
    my ( $id, $file ) = hooked_plan( $self, 'on-freeze-shapes' );
    my $code = 'my $in = do { local $/; <STDIN> }; my ($f) = $in =~ /"plan_file"\s*:\s*"([^"]+)"/ or exit 2;'
        . ' ( AAPP::Plan::plan_edit( $f, sub { $_[0]->change_log_add( "2026-12-27", "shaped by on-freeze" ) } ) )[0] == RETURN_OK or exit 3;';
    $self->register_hook( 'on-freeze', $self->kit_line($code) );
    my $r = $self->verb_call( 'freeze', $id );
    $self->true_or_die( $r->{exit} == 0, 'the freeze commits', AAPP::Tests::output_text($r) );
    my $rel = $file =~ s{^\.plans/}{}r;
    $self->match_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'show', "HEAD:$rel" )->{out}, qr/shaped by on-freeze/, "the handler's edit is in the freeze commit" );
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Status' ), '🔷 Frozen', 'frozen' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'status', '--porcelain' )->{out}, '', 'nothing left uncommitted' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
