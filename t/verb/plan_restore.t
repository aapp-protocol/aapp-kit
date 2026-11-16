package AAPP::T::Verb::PlanRestore;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: prove -l t/verb/plan_restore.t

# Usage     : fixture($self)
# Purpose   : A git repository with the kit initialized and its .plans worktree.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_project();
    return 1;
}

# Usage     : exits_ok($self, $r, 'restore exits 0')
# Purpose   : The call exited 0; else dies showing its output.
# Returns   : 1
sub exits_ok
{
    my ( $self, $r, $label ) = @_;
    $self->true_or_die( $r->{exit} == 0, $label, "exit $r->{exit}: $r->{out}$r->{err}" );
    return 1;
}

# Usage     : my ($id, $rel) = drafted($self, 'restore-me', @tokens)
# Purpose   : Drafts a plan through 'aapp plan draft'.
# Returns   : The plan's id and its file under .plans/ ('current/P1-restore-me.md').
sub drafted
{
    my ( $self, $slug, @tokens ) = @_;
    my $r = $self->verb_call( 'plan', 'draft', $slug, @tokens );
    exits_ok( $self, $r, "draft $slug exits 0" );
    my ($file) = glob(".plans/current/P*-$slug.md");
    $self->true_or_die( defined $file, "draft $slug writes its plan" );
    my ($n) = $file =~ m{/P([0-9]+)-};
    return ( "P-$n", $file =~ s{^\.plans/}{}r );
}

# Usage     : aborted($self, 'P-1', @tokens)
# Purpose   : Aborts a plan through 'aapp plan abort'.
# Returns   : 1
sub aborted
{
    my ( $self, $id, @tokens ) = @_;
    my $r = $self->verb_call( 'plan', 'abort', $id, @tokens );
    exits_ok( $self, $r, "abort $id exits 0" );
    return 1;
}

# Usage     : my $text = plans_text($self, 'current/P1-x.md')
# Purpose   : A file of the .plans worktree.
# Returns   : Its text.
sub plans_text { my ( $self, $rel ) = @_; return AAPP::Tests::read_text(".plans/$rel"); }

# Usage     : my $subject = last_subject($self)
# Purpose   : The subject of the plans worktree's last commit.
# Returns   : The subject.
sub last_subject { my ($self) = @_; return $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out} =~ s/\s+\z//r; }

sub test_restore_returns_plan_to_incubator
{
    my ($self) = @_;
    my ( $id, $rel ) = drafted( $self, 'restore-me' );
    my $name = $rel =~ s{^current/}{}r;
    aborted( $self, $id, 'reason', 'too early' );
    my $r = $self->verb_call( 'plan', 'restore', $id, 'reason', 'needed after all' );
    exits_ok( $self, $r, 'restore exits 0' );
    $self->true_or_die( -f ".plans/current/$name" && !-e ".plans/aborted/$name", 'the plan moves back to current/' );
    my $doc = AAPP::Doc::Plan->plan_read(".plans/current/$name");
    $self->eq_or_die( $doc->field('Status'), '🟣 Under Review', 'its status is Under Review' );
    $self->true_or_die( !defined $doc->field('Aborted'), 'its Aborted line is gone' );
    my @log = map { [ AAPP::Doc::Plan::field_parse($_) ] } $doc->section_lines('Change Log');
    $self->true_or_die( ( grep { ( $_->[1] // '' ) eq 'Plan restored: needed after all' } @log ), 'its change log names the reason' );
    $self->true_or_die( index( plans_text( $self, 'aborted/000-aborted-ledger.md' ), "`$id`" ) < 0, 'the aborted ledger row is removed' );
    $self->eq_or_die( last_subject($self), "plan(restore): restore $id from aborted/", 'one restore commit' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'status', '--porcelain' )->{out}, '', 'nothing left uncommitted' );
    $self->event_or_die( $r, 'plan', 'restore', id => $id, reason => 'needed after all', restored_from => "aborted/$name" );
    return 1;
}

sub test_restore_refusals
{
    my ($self) = @_;
    my $r = $self->verb_call( 'plan', 'restore', 'P-999' );
    $self->eq_or_die( $r->{exit}, 1, 'an id not in aborted/ is refused' );
    my ( $id, $rel ) = drafted( $self, 'twice' );
    aborted( $self, $id );
    drafted( $self, 'twice' );
    my $head = last_subject($self);
    $r = $self->verb_call( 'plan', 'restore', $id );
    $self->eq_or_die( $r->{exit}, 1, 'a plan whose slug is in current/ again is refused' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/twice/, 'naming the plan in the way' );
    $self->eq_or_die( last_subject($self), $head, 'and nothing is committed' );
    $r = $self->verb_call( 'plan', 'restore', $id, 'colour', 'blue' );
    $self->eq_or_die( $r->{exit}, 1, 'an unknown token is refused' );
    $self->no_event_or_die( $r, 'plan', 'restore' );
    return 1;
}

sub test_restore_relinks_issue
{
    my ($self) = @_;
    my $r = $self->verb_call( 'issue', 'log', 'Medium', 'BUG', 'the parser drops lines' );
    exits_ok( $self, $r, 'the issue is logged' );
    my ($n) = ( $r->{out} . $r->{err} ) =~ /#([0-9]+) logged/;
    my ( $id, $rel ) = drafted( $self, 'parser-fix', 'issue', $n );
    my $name = $rel =~ s{^current/}{}r;
    aborted( $self, $id );
    $self->match_or_die( plans_text( $self, 'ISSUES.md' ), qr/\Q](aborted\/$name)\E.*Incubated/, 'the abort sent the issue back to Incubated' );
    $r = $self->verb_call( 'plan', 'restore', $id );
    exits_ok( $self, $r, 'restore exits 0' );
    my ($row) = grep {/^\| #$n /} split( /\n/, plans_text( $self, 'ISSUES.md' ) );
    $self->match_or_die( $row // '', qr/\Q[$id](current\/$name)\E/, 'the issue links the plan in current/ again' );
    $self->match_or_die( $row // '', qr/`Planned`/,                 'and is Planned' );
    return 1;
}

sub test_restore_group_membership
{
    my ($self) = @_;
    my ($gid) = drafted( $self, 'the-group', 'group' );
    my ( $mid, $mrel ) = drafted( $self, 'the-member', 'group', $gid );
    my $gname = ( glob('.plans/current/P*-the-group.md') )[0] =~ s{^\.plans/}{}r;
    aborted( $self, $mid );
    my $r = $self->verb_call( 'plan', 'restore', $mid );
    exits_ok( $self, $r, 'the member is restored' );
    $self->true_or_die( ( grep { $_ eq $mid } split( /, /, AAPP::Tests::plan_value( ".plans/$gname", 'Members' ) // '' ) ), 'and is in its group again' );
    aborted( $self, $gid, 'confirm' );
    $r = $self->verb_call( 'plan', 'restore', $gid );
    $self->eq_or_die( $r->{exit}, 1, 'an aborted group plan is refused' );
    $r = $self->verb_call( 'plan', 'restore', $mid );
    $self->eq_or_die( $r->{exit}, 1, 'a member of a group that is not active is refused' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/group none/, "naming 'group none'" );
    $r = $self->verb_call( 'plan', 'restore', $mid, 'group', 'none' );
    exits_ok( $self, $r, "with 'group none' it is restored" );
    $self->true_or_die( !defined AAPP::Tests::plan_value( ".plans/$mrel", 'Group' ), 'outside any group' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
