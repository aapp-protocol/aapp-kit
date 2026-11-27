package AAPP::Runner::Plan::Commit;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Doc::Plan ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Plan   ();
use AAPP::State  ();
use AAPP::Git::Index ();
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::Runner::Plan::Start ();
use AAPP::Util   ();

# 'commit <id> "<what changed>"'
our %SPEC = (
    verb    => 'plan commit',
    targets => [$AAPP::Runner::Plan::PLAN],
    texts   => 1,
);

# Usage     : AAPP::Runner::Plan::Commit->run($id, "<what changed>")
# Purpose   : 'aapp plan commit': commits an edit of a plan's text as 'plan(refine): <id> <what changed>',
#             from the plan's owning checkout (a code change is committed with 'aapp commit'). A frozen or
#             in-development plan takes only task ticks and Change Log lines. A group plan's new sections
#             get their base lines first.
# Returns   : The result: plan_id, commit; a refusal before any change on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    return AAPP::Runner::Plan::outcome( sub { return commit_edit( $parsed->{targets}[0], $parsed->{texts}[0], \%data ) }, 'Nothing was committed.', sub { return \%data } );
}

# Usage     : my $rc = commit_edit($id, "<what changed>", \%data)
# Purpose   : The checks and the plans commit; %data gets plan_id and commit.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub commit_edit
{
    my ( $query, $msg, $data ) = @_;
    my $pf = AAPP::Plan::plan_file( $query, 'commit' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my %edit = ( kind => 'message', sub => 'edit', pid => $pid, args => [$msg], approved => 1 );
    if ( AAPP::Plan::owner_check( $pf, $pid ) != RETURN_OK || AAPP::Plan::edit_event( 'pre-refine', \%edit ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    require AAPP::Health;
    if ( AAPP::Health::check_plan_block_order( $pf, 'Plan' ) ) {
        return RETURN_FAIL;
    }
    my $subject = "plan(refine): $pid $msg";
    if ( AAPP::Plan::check_subject( $subject, $msg ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $rel   = 'current/' . File::Basename::basename($pf);
    my $plans = AAPP::State::plans_root();
    my ( undef, $changed ) = AAPP::Git::Index::has_changes( { dir => $plans, paths => [$rel] } );
    if ( !$changed ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] Nothing to commit: $rel has no changes." );
        return RETURN_FAIL;
    }
    my $eff = AAPP::State::effective_status($pf);
    if ( $eff eq 'frozen' || $eff eq 'in-development' ) {
        my $section = locked_change( $plans, $rel, $pf );
        if ( defined $section ) {
            AAPP::Logger::print_msg( 'ERROR', "[Plan] $pid is " . AAPP::Config::plan_status_text($pf) . ": only task ticks and Change Log lines change; '$section' changed." );
            return RETURN_FAIL;
        }
    }
    if ( AAPP::State::is_group_plan($pf) && AAPP::Plan::group_stamp($pf) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my ( $rc, $sha ) = AAPP::Plan::edit_commit( $subject, \%edit, $rel );
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    checklist_after( $pf, $pid );
    %{$data} = ( plan_id => $pid, commit => $sha );
    AAPP::Logger::print_msg( 'NOTICE', "📝 [Plan] $pid committed ($sha): $msg" );
    return RETURN_OK;
}

# Usage     : my $section = locked_change($plans_dir, 'current/P1-x.md', $plan_file)
# Purpose   : The first change to the plan since its last commit that is neither a task tick ('[ ]' <->
#             '[x]' on the same line), nor a line added under '## 📦 6. Change Log', nor, in a group plan,
#             a change of '## 3. Members & Order' (its member list is edited directly, #220).
# Returns   : The heading of the section it is in, or undef when every change is allowed.
sub locked_change
{
    my ( $plans, $rel, $pf ) = @_;
    my $doc = AAPP::Doc::Plan->plan_read($pf) // return 'header';
    my $group = ( $doc->kind() // '' ) eq 'group' ? 1 : 0;
    my ( @minus, @plus, $at );
    my $check = sub {
        my ( $key, $where ) = $doc->section_of_line( $at // 1 );
        if ( @minus && @minus == @plus && !grep { !ticks( $minus[$_], $plus[$_] ) } 0 .. $#minus ) {
            return;
        }
        if ( !@minus && $key eq 'Change Log' ) {
            return;
        }
        if ( $group && $key eq 'Members & Order' ) {
            return;
        }
        return $where;
    };
    my ( undef, $diff ) = AAPP::Git::Index::diff_text( { dir => $plans, against => 'HEAD', unified => 0, paths => [$rel] } );
    foreach my $line ( split( /\n/, $diff ) ) {
        if ( $line =~ /^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@/ ) {
            if ( defined $at ) {
                my $bad = $check->();
                return $bad if defined $bad;
            }
            $at    = $1;
            @minus = ();
            @plus  = ();
        } elsif ( defined $at && $line =~ /^-(.*)$/s && $line !~ /^--- / ) {
            push @minus, $1;
        } elsif ( defined $at && $line =~ /^\+(.*)$/s && $line !~ /^\+\+\+ / ) {
            push @plus, $1;
        }
    }
    return defined $at ? $check->() : undef;
}

# Usage     : checklist_after($plan_file, 'P-12')
# Purpose   : After a plan commit or an offline sync, before start: the refine checklist written into the
#             plan's scratch file when the file is missing; an existing file (the agent's notes) is never
#             touched, nor a plan that started. A failure only warns, as the scratch file is a helper.
# Returns   : 1
sub checklist_after
{
    my ( $pf, $pid ) = @_;
    if ( !AAPP::Config::plan_status_is( $pf, 'under-review', 'refining', 'frozen' ) ) {
        return 1;
    }
    my $scratch = AAPP::Paths::scratch_path($pid) // return 1;
    if ( -f $scratch ) {
        return 1;
    }
    require AAPP::Runner::Plan::Draft;
    my $text = AAPP::Runner::Plan::Start::template_text($AAPP::Runner::Plan::Draft::CHECKLIST) // return 1;
    AAPP::Runner::Plan::Start::scratch_write( $scratch, $text );
    return 1;
}

# Usage     : if ( ticks($old, $new) ) { ... }
# Purpose   : Whether two lines differ only in a check box being ticked or unticked.
# Returns   : 1 or 0.
sub ticks
{
    my ( $old, $new ) = @_;
    my $at = index( $old, '[' );
    return 0 if $at < 1 || index( $new, '[' ) != $at || substr( $old, 0, $at ) ne substr( $new, 0, $at );
    my $lead = substr( $old, 0, $at ) =~ s/\s//gr;
    return 0 if ( $lead ne '-' && $lead ne '*' ) || substr( $old, $at + 2, 1 ) ne ']' || substr( $new, $at + 2, 1 ) ne ']';
    return 0 if index( ' xX', substr( $old, $at + 1, 1 ) ) < 0 || index( ' xX', substr( $new, $at + 1, 1 ) ) < 0;
    return substr( $old, $at + 3 ) eq substr( $new, $at + 3 ) ? 1 : 0;
}

1;
