package AAPP::Runner::Plan::Commit;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL);
use AAPP::Doc::Head ();
use AAPP::Implemented ();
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
    my ( $c_rc, $message ) = commit_edit( $parsed->{targets}[0], $parsed->{texts}[0], \%data );
    if ( $c_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $c_rc );
    }
    return AAPP::Runner::Plan::result( $message, \%data );
}

# Usage     : my ( $rc, $message ) = commit_edit($id, "<what changed>", \%data)
# Purpose   : The checks and the plans commit; %data gets plan_id and commit.
# Returns   : (RETURN_OK, message), or (RETURN_FAIL, message).
sub commit_edit
{
    my ( $query, $msg, $data ) = @_;
    my ( $p_rc, $pf ) = AAPP::Plan::plan_file( $query, 'commit' );
    if ( $p_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $pf );
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my %edit = ( kind => 'message', sub => 'edit', pid => $pid, args => [$msg], approved => 1 );
    my ( $w_rc, $w_why ) = AAPP::Plan::owner_check( $pf, $pid );
    if ( $w_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $w_why );
    }
    my ( $e_rc, $e_why ) = AAPP::Plan::edit_event( 'pre-refine', \%edit );
    if ( $e_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $e_why );
    }
    require AAPP::Health;
    my ( $o_rc, $o_why ) = AAPP::Health::check_plan_block_order($pf);
    if ( $o_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $o_why );
    }
    my $subject = "plan(refine): $pid $msg";
    my ( $s_rc, $s_why ) = AAPP::Plan::check_subject( $subject, $msg );
    if ( $s_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $s_why );
    }
    my $rel   = 'current/' . File::Basename::basename($pf);
    my $plans = AAPP::State::plans_root();
    my ( undef, $changed ) = AAPP::Git::Index::has_changes( { dir => $plans, paths => [$rel] } );
    if ( !$changed ) {
        return ( RETURN_FAIL, "Nothing to commit: $rel has no changes." );
    }
    my $doc = AAPP::Doc::Head->plan_doc($pf);
    my $eff = $doc->effective_status();
    if ( $eff eq 'frozen' || $eff eq 'in-development' || $eff eq 'implemented' ) {
        my ( $section, $entry ) = locked_change( $plans, $rel, $pf, $eff ne 'implemented' );
        if ( defined $section ) {
            my $open = 'only task ticks' . ( $eff eq 'implemented' ? ' and Change Log lines' : ", Change Log lines and the 'Changelog:' entry" ) . ' change';
            return ( RETURN_FAIL, "$pid is " . AAPP::Config::plan_status_text($pf) . ": $open; '$section' changed." );
        }
        my ( $c_rc, $c_why ) = $entry ? AAPP::Plan::changelog_check( $pf, 'Commit Refusal' ) : ( RETURN_OK, '' );
        if ( $c_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $c_why );
        }
    }
    my $early = AAPP::Implemented::closing_refusal($pf);
    if ( defined $early ) {
        return ( RETURN_FAIL, $early );
    }
    if ( ( $doc->type() // '' ) eq 'group' ) {
        my ( $g_rc, $g_why ) = AAPP::Plan::group_stamp($pf);
        if ( $g_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $g_why );
        }
    }
    my $change = AAPP::Implemented::implemented_sync( $pf, 'plan commit' );
    my ( $rc, $sha ) = AAPP::Plan::edit_commit( $subject, \%edit, $rel );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $sha );
    }
    AAPP::Implemented::dispatch($change);
    checklist_after( $pf, $pid );
    %{$data} = ( plan_id => $pid, commit => $sha );
    return ( RETURN_OK, AAPP::Implemented::note( "$pid committed ($sha): $msg", $change ) );
}

# Usage     : my ($section, $entry) = locked_change($plans_dir, 'current/P1-x.md', $plan_file, 1)
# Purpose   : The first change since the plan's last commit that is no task tick, no line added under
#             '## 📦 6. Change Log', no change of a group's '## 3. Members & Order' (#220) and, when the
#             last argument is true, no rewording of the '* **Changelog:**' line (#349).
# Returns   : (its section's heading, or undef when all are allowed; 1 when that line was reworded).
sub locked_change
{
    my ( $plans, $rel, $pf, $may_reword ) = @_;
    my ( $d_rc, $doc ) = AAPP::Doc::Head->plan_read($pf);
    return 'header' if $d_rc != RETURN_OK;
    my $group = ( $doc->type() // '' ) eq 'group' ? 1 : 0;
    my ( @minus, @plus, $at, $entry );
    my $check = sub {
        my ( $key, $where ) = $doc->section_of_line( $at // 1 );
        if ( @minus && @minus == @plus && !grep { !ticks( $minus[$_], $plus[$_] ) } 0 .. $#minus ) {
            return;
        }
        if ( $may_reword && $key eq 'header' && @minus == 1 && @plus == 1 && !grep { index( $_, '* **Changelog:**' ) != 0 } @minus, @plus ) {
            $entry = 1;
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
    my $last = defined $at ? $check->() : undef;
    return ( $last, $entry );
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
    my ( $t_rc, $text ) = AAPP::Runner::Plan::Start::template_text($AAPP::Runner::Plan::Draft::CHECKLIST);
    if ( $t_rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, $text, 1 );
        return 1;
    }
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
