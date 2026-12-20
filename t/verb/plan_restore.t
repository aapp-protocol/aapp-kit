package AAPP::T::Verb::PlanRestore;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc::Head ();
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

# Usage     : my $entry = log_entry('* **2026-12-18:** Plan restored.')
# Purpose   : A change-log line's date and text.
# Returns   : [ date, text ], or [] for any other line.
sub log_entry { my ($line) = @_; return [ AAPP::Doc::bare($line) =~ /^\* \*\*([^:]+):\*\* (.*)$/ ]; }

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
    my ( undef, $doc ) = AAPP::Doc::Head->plan_read(".plans/current/$name");
    $self->eq_or_die( $doc->header('Status'), '🟣 Under Review', 'its status is Under Review' );
    $self->true_or_die( !defined $doc->header('Aborted'), 'its Aborted line is gone' );
    my @log = map { log_entry($_) } $doc->section_lines('Change Log');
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
    my $r = $self->verb_call( 'issue', 'log', 'Medium', 'CORE', 'the parser drops lines' );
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

# Usage     : my ($gid, $gname) = group_with_member($self, $mid)
# Purpose   : A group drafted through 'aapp group draft' with the plan added through 'aapp group add'.
# Returns   : The group's id and its file under .plans/.
sub group_with_member
{
    my ( $self, $mid ) = @_;
    exits_ok( $self, $self->verb_call( 'group', 'draft', 'the-group' ), 'group drafted' );
    my $gname = ( glob('.plans/current/P*-the-group.md') )[0] =~ s{^\.plans/}{}r;
    my ($n) = $gname =~ m{/P([0-9]+)-};
    exits_ok( $self, $self->verb_call( 'group', 'add', "P-$n", $mid, 'last', 'the member' ), 'member added' );
    return ( "P-$n", $gname );
}

sub test_restore_comes_back_bare
{
    my ($self) = @_;
    my ( $mid, $mrel ) = drafted( $self, 'the-member' );
    my ( $gid, $gname ) = group_with_member( $self, $mid );
    aborted( $self, $mid );
    $self->true_or_die( !( grep { $_ eq $mid } split( /, /, AAPP::Tests::plan_value( ".plans/$gname", 'Members' ) // '' ) ), 'the abort took it off its group' );
    my $r = $self->verb_call( 'plan', 'restore', $mid );
    exits_ok( $self, $r, 'the member is restored' );
    $self->true_or_die( !defined AAPP::Tests::plan_value( ".plans/$mrel", 'Group' ), 'with no Group field' );
    $self->true_or_die( !( grep { $_ eq $mid } split( /, /, AAPP::Tests::plan_value( ".plans/$gname", 'Members' ) // '' ) ), 'and not in its old group' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/aapp group add <gid> \Q$mid\E/, 'naming how to rejoin' );
    aborted( $self, $gid, 'confirm' );
    $r = $self->verb_call( 'plan', 'restore', $gid );
    $self->eq_or_die( $r->{exit}, 1, 'an aborted group plan is refused' );
    return 1;
}

sub test_restore_has_no_group_token
{
    my ($self) = @_;
    my ($mid) = drafted( $self, 'the-member' );
    aborted( $self, $mid );
    my $before = $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out};
    foreach my $tokens ( [ 'group', 'P-9' ], [ 'group', 'none' ] ) {
        my $r = $self->verb_call( 'plan', 'restore', $mid, @$tokens );
        $self->eq_or_die( $r->{exit}, 1, "restore @$tokens refused" );
        $self->match_or_die( $r->{out} . $r->{err}, qr/Unknown argument 'group'|'group'/, 'as an unknown argument' );
    }
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'rev-parse', 'HEAD' )->{out}, $before, 'nothing restored' );
    return 1;
}

# Usage     : aborted_header($self, 'P1-x.md', "* **Owner:** someone\n")
# Purpose   : Adds header lines to an aborted plan after its Commits line, and commits them.
# Returns   : 1
sub aborted_header
{
    my ( $self, $name, $lines ) = @_;
    my $file = ".plans/aborted/$name";
    my $text = AAPP::Tests::read_text($file);
    $text =~ s/^(\* \*\*Commits:\*\* .*\n)/$1$lines/m or die "no Commits line in $file\n";
    AAPP::Tests::write_text( $file, $text );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "fixture: header of $name" );
    return 1;
}

sub test_restore_resets_start_fields
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'on' );
    my ( $id, $rel ) = drafted( $self, 'started-once' );
    my $name = $rel =~ s{^current/}{}r;
    my $text = plans_text( $self, $rel ) =~ s/^\* \[ \] \*\*Question 1:\*\*/* [x] **Question 1:**/mr;
    AAPP::Tests::write_text( ".plans/$rel", $text );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: question ticked' );
    exits_ok( $self, $self->verb_call( 'plan', 'freeze-start', $id ), 'the first start exits 0' );
    $self->true_or_die( defined AAPP::Tests::plan_value( ".plans/$rel", 'Worktree' ), 'the first start records a worktree' );
    aborted( $self, $id, 'reason', 'redraft' );
    exits_ok( $self, $self->verb_call( 'plan', 'restore', $id ), 'restore exits 0' );
    my ( undef, $doc ) = AAPP::Doc::Head->plan_read(".plans/current/$name");
    $self->eq_or_die( $doc->header('Status'),  '🟣 Under Review', 'Status is Under Review' );
    $self->eq_or_die( $doc->header('Base'),    'none',            'Base is none' );
    $self->eq_or_die( $doc->header('Commits'), 'none',            'Commits is none' );
    $self->true_or_die( !defined $doc->header($_), "no $_ line" ) foreach ( 'Worktree', 'Aborted', 'Abort Reason' );
    my $r = $self->verb_call( 'plan', 'freeze-start', $id );
    exits_ok( $self, $r, 'the next start exits 0' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/in its own worktree/, 'it makes a plan worktree again' );
    $self->match_or_die( AAPP::Tests::plan_value( ".plans/current/$name", 'Worktree' ) // '', qr{\.workspace/}, 'and records it' );
    return 1;
}

sub test_restore_walks_the_whole_header
{
    my ($self) = @_;
    my ( $id, $rel ) = drafted( $self, 'many-fields' );
    my $name = $rel =~ s{^current/}{}r;
    aborted( $self, $id );
    aborted_header( $self, $name, "* **Emergency Hotfixes:** #5\n* **Blocked On:** #7\n* **Also Closes:** #8\n* **Owner:** someone\n" );
    my $r = $self->verb_call( 'plan', 'restore', $id );
    exits_ok( $self, $r, 'restore exits 0' );
    my ( undef, $doc ) = AAPP::Doc::Head->plan_read(".plans/current/$name");
    $self->true_or_die( !defined $doc->header('Emergency Hotfixes'), 'the run\'s hotfixes are removed' );
    $self->eq_or_die( $doc->header('Blocked On'),  '#7', 'Blocked On is kept' );
    $self->eq_or_die( $doc->header('Also Closes'), '#8', 'Also Closes is kept' );
    my $text = plans_text( $self, "current/$name" );
    $self->match_or_die( $text, qr/^## \Q$AAPP::Doc::Head::CUSTOM_HEADING\E\n(?:.*\n)*?\* \*\*Owner:\*\* someone$/m, 'an unknown doc-header line is kept under the custom section' );
    return 1;
}

sub test_restore_names_earlier_commits
{
    my ($self) = @_;
    my ( $id, $rel ) = drafted( $self, 'with-commits' );
    my $name = $rel =~ s{^current/}{}r;
    aborted( $self, $id );
    my $file = ".plans/aborted/$name";
    AAPP::Tests::write_text( $file, AAPP::Tests::read_text($file) =~ s/^\* \*\*Commits:\*\* .*$/* **Commits:** `abc1234`, `def5678`/mr );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: recorded commits' );
    exits_ok( $self, $self->verb_call( 'plan', 'restore', $id, 'reason', 'back' ), 'restore exits 0' );
    my ( undef, $doc ) = AAPP::Doc::Head->plan_read(".plans/current/$name");
    my @log = map { log_entry($_) } $doc->section_lines('Change Log');
    $self->true_or_die( ( grep { ( $_->[1] // '' ) eq 'Plan restored: back; earlier commits: `abc1234`, `def5678`' } @log ), 'the change log names the earlier commits',
        join( "\n", map { $_->[1] // '' } @log ) );
    $self->eq_or_die( $doc->header('Commits'), 'none', 'Commits is none' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
