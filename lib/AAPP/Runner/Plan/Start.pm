package AAPP::Runner::Plan::Start;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Doc::Head ();
use AAPP::CommitEngine ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::State  ();
use AAPP::Util   ();

# 'start <id> [ worktree <path> [ branch <name> ] ]', the form freeze-start shares.
our %SPEC = (
    verb     => 'plan start',
    targets  => [$AAPP::Runner::Plan::PLAN],
    keywords => { worktree => 'optional', branch => 'optional' },
    texts    => 0,
);

# Usage     : AAPP::Runner::Plan::Start->run($id, [worktree <path> [branch <name>]])
# Purpose   : 'aapp plan start': a 🔷 Frozen plan goes ⚡ In Development, in its own branch and worktree
#             (aapp.planWorktrees, 'worktree', or a plan made for an issue) or in this checkout. Refuses
#             plans held elsewhere or colliding with in-flight work. A group reaches 'aapp group start'
#             through the kind switch of AAPP::Runner::Plan.
# Returns   : The result: plan_id, file, status, branch, commit; a refusal before any change on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    my ( $s_rc, $message ) = start( $parsed, \%data );
    if ( $s_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $s_rc );
    }
    return AAPP::Runner::Plan::result( $message, \%data );
}

# Usage     : my ( $rc, $message ) = start(\%parsed, \%data)
# Purpose   : The checks and the start; a plan blocked only on closed issues is unblocked first, and put
#             back when a check refuses. %data gets the plan's fields (lifecycle_data).
# Returns   : (RETURN_OK, message), or (RETURN_FAIL or RETURN_ERROR, message).
sub start
{
    my ( $parsed, $data ) = @_;
    my $query = $parsed->{targets}[0];
    my ( $p_rc, $pf ) = AAPP::Plan::plan_file( $query, 'start' );
    if ( $p_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $pf );
    }
    my ( $u_rc, $u_why ) = AAPP::Plan::refuse_uncommitted( $pf, 'Start' );
    if ( $u_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $u_why );
    }
    my $before = AAPP::Plan::snapshot($pf);
    if ( !defined $before ) {
        return ( RETURN_ERROR, "Cannot read $pf." );
    }
    my ( $b_rc, $unblocked ) = unblock_closed($pf);
    if ( $b_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $unblocked );
    }
    my ( $rc, $message ) = start_checked( $pf, $query, $parsed->{keywords} );
    if ( $rc != RETURN_OK && $unblocked && ( AAPP::Config::plan_status_slug($pf) // '' ) ne 'in-development' ) {
        rollback( $pf, $before );
    }
    if ( $rc == RETURN_OK ) {
        %{$data} = %{ AAPP::Runner::Plan::lifecycle_data($pf) };
    }
    return ( $rc, $message );
}

# Usage     : my ( $rc, $done ) = unblock_closed($plan_file)
# Purpose   : A 🟥 BLOCKED plan whose Blocked On names only closed issues (no permanent hotfix-limit mark)
#             is unblocked: each id leaves, its recorded status comes back (AAPP::Issue::plan_unblock). No
#             commit: the start commits the plan.
# Returns   : (RETURN_OK, 1) when it unblocked the plan, (RETURN_OK, 0) when there was nothing to do;
#             (RETURN_FAIL, message).
sub unblock_closed
{
    my ($pf) = @_;
    if ( !AAPP::Config::plan_status_is( $pf, 'blocked' ) ) {
        return ( RETURN_OK, 0 );
    }
    require AAPP::Issue;
    my ( $ids, undef, $perm ) = AAPP::Issue::blocked_on_parse( AAPP::Doc::Head->plan_doc($pf)->header('Blocked On') // '' );
    if ( !@{$ids} || $perm ne '' || grep { defined AAPP::Issue::issue_row( s/^#//r ) } @{$ids} ) {
        return ( RETURN_OK, 0 );
    }
    foreach my $id ( @{$ids} ) {
        my ( $u_rc, $u_why ) = AAPP::Issue::plan_unblock( $pf, $id );
        if ( $u_rc != RETURN_OK ) {
            return ( RETURN_FAIL, 'Could not unblock ' . File::Basename::basename($pf) . " from $id.\n   $u_why" );
        }
    }
    AAPP::Logger::print_msg( RETURN_OK, AAPP::Plan::id_of($pf) . ' unblocked: ' . join( ', ', @{$ids} ) . ( @{$ids} == 1 ? ' is' : ' are' ) . ' closed.', 1 );
    return ( RETURN_OK, 1 );
}

# Usage     : my ( $rc, $message ) = start_checked($plan_file, $query, \%keywords)
# Purpose   : Every check of a start, then its activation (a restart only checks its protocol block).
# Returns   : (RETURN_OK, message), or (RETURN_FAIL or RETURN_ERROR, message).
sub start_checked
{
    my ( $pf, $query, $keywords ) = @_;
    my ( $rc, $wt ) = AAPP::Plan::wt_request( 'Start Refusal', $keywords->{worktree}, $keywords->{branch} );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $wt );
    }
    my ( $w_rc, $w_why ) = AAPP::Plan::refuse_planning_worktree('Start Refusal');
    if ( $w_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $w_why );
    }
    if ( !AAPP::Config::plan_status_is( $pf, 'frozen', 'in-development' ) ) {
        return ( RETURN_FAIL, 'Plan is not frozen (current status: ' . AAPP::Config::plan_status_text($pf) . ").\n"
                . "   Freeze the plan first with 'aapp plan freeze $query' or run 'aapp plan freeze-start $query'." );
    }
    if ( !defined( ( AAPP::Doc::Head->plan_doc($pf)->base() )[0] ) ) {
        my ( $m_rc, $m_why ) = AAPP::Plan::member_group_check( $pf, 'Start Refusal', $wt->{mode} );
        if ( $m_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $m_why );
        }
    }
    my ( $a_rc, $a_why ) = AAPP::Plan::activation_gate($pf);
    if ( $a_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $a_why );
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my $held = held_elsewhere( $pid, 'Start Refusal', 'start' );
    if ( $held ne '' ) {
        return ( RETURN_FAIL, $held );
    }
    require AAPP::Governance;
    my ( $g_rc, $g_why ) = AAPP::Governance::check_gate( 'start', $pid, $pf );
    if ( $g_rc == RETURN_FAIL ) {
        return ( RETURN_FAIL, $g_why );
    }
    AAPP::Logger::print_msg( $g_rc, $g_why, 1 );
    my $data = AAPP::Plan::gate_data( $pf, $pid );
    if ( AAPP::Plan::hook( 'pre-start', $data ) != RETURN_OK ) {
        return ( RETURN_FAIL, "pre-start hook vetoed activation of plan '$pid'." );
    }
    my ( $h_rc, $h_why ) = where( $pf, $pid, 'Start Refusal', $wt );
    if ( $h_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $h_why );
    }
    return activate( $pf, $pid, 'Start', 'Plan activated into ⚡ In Development via start.', "plan(start): activate $pid into development", 0, $wt, $data );
}

# Usage     : my ( $rc, $message ) = activate($plan_file, 'P-12', 'Start', $log_line, $subject, $freeze, $wt, $gate_json)
# Purpose   : Fills the kit's execution invariants between the plan's protocol markers, starts the plan
#             (in its worktree or here) and writes the execution skeleton into its scratch file; a plan
#             already ⚡ is resumed, its scratch file written only when missing. A start that fails puts
#             the plan back as it was and leaves the scratch file alone.
# Returns   : (RETURN_OK, message), or (RETURN_FAIL or RETURN_ERROR, message).
sub activate
{
    my ( $pf, $pid, $label, $log_line, $subject, $freeze, $wt, $data ) = @_;
    my ( $k_rc, $skeleton ) = template_text('checklists/execution-scratch.md');
    if ( $k_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $skeleton );
    }
    my $scratch = AAPP::Paths::scratch_path($pid);
    if ( AAPP::Config::plan_status_is( $pf, 'in-development' ) ) {
        my $message = resume( $pf, $pid, $label );
        if ( defined $scratch && !-f $scratch ) {
            scratch_write( $scratch, $skeleton );
        }
        return ( RETURN_OK, $message );
    }
    my $before = AAPP::Plan::snapshot($pf);
    if ( !defined $before ) {
        return ( RETURN_ERROR, "Cannot read $pf." );
    }
    my ( $i_rc, $i_why ) = invariants_fill( $pf, $label );
    if ( $i_rc != RETURN_OK ) {
        return ( $i_rc, $i_why );
    }
    my $filled = AAPP::Plan::snapshot($pf);
    if ( !defined $filled ) {
        return ( RETURN_ERROR, "Cannot read $pf." );
    }
    my ( $rc, $message );
    if ( $wt->{mode} ) {
        ( $rc, $message ) = AAPP::Plan::start_in_worktree( $pf, $pid, $label, $log_line, $subject, $freeze, $wt );
    } else {
        ( $rc, $message ) = in_place( $pf, $pid, $label, $log_line, $subject, $freeze, $data );
    }
    if ( $rc != RETURN_OK ) {
        if ( ( AAPP::Plan::snapshot($pf) // '' ) eq $filled ) {
            rollback( $pf, $before );
        }
        return ( $rc, $message );
    }
    if ( defined $scratch ) {
        scratch_write( $scratch, $skeleton );
    }
    return ( RETURN_OK, $message );
}

# Usage     : my ( $rc, $message ) = invariants_fill($plan_file, 'Start')
# Purpose   : The kit's execution invariants (templates/checklists/execution-invariants.md) between the
#             plan's one protocol marker pair; a group or a mini plan takes none. A missing or broken
#             marker pair refuses, naming the fault, the plan unchanged.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL or RETURN_ERROR, message).
sub invariants_fill
{
    my ( $pf, $label ) = @_;
    if ( !protocol_type($pf) ) {
        return ( RETURN_OK, '' );
    }
    my ( $t_rc, $text ) = template_text('checklists/execution-invariants.md');
    if ( $t_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $text );
    }
    my @faults;
    my ( $rc, $why ) = AAPP::Plan::plan_edit( $pf, sub {
            my ($doc) = @_;
            @faults = $doc->protocol_fill($text);
            return !@faults;
        } );
    if (@faults) {
        return ( RETURN_FAIL, join( "\n", ( map {"The execution invariants cannot be filled in: $_."} @faults ),
            '   Keep one <!-- AAPP-PROTOCOL:START … --> line and one <!-- AAPP-PROTOCOL:END --> line, in that order, under the header fields.' ) );
    }
    return $rc == RETURN_OK ? ( RETURN_OK, '' ) : ( $rc, $why );
}

# Usage     : rollback($plan_file, $bytes)
# Purpose   : Writes the plan's snapshot back after a failed start; a failure is a warning step.
# Returns   : RETURN_OK.
sub rollback
{
    my ( $pf, $bytes ) = @_;
    my ( $rc, $why ) = AAPP::Plan::plan_rollback( $pf, $bytes );
    AAPP::Logger::print_msg( RETURN_WARN, $why, 1 ) if $rc != RETURN_OK;
    return RETURN_OK;
}

# Usage     : if ( protocol_type($plan_file) ) { ... }
# Purpose   : Whether a plan's type takes the execution invariants: every type but a group or an issue
#             fix's mini plan.
# Returns   : 1 or 0 (also when the file cannot be read).
sub protocol_type
{
    my ($pf) = @_;
    my ( $d_rc, $doc ) = AAPP::Doc::Head->plan_read($pf);
    return 0 if $d_rc != RETURN_OK;
    my $type = $doc->type() // '';
    return ( $type eq 'group' || $type eq 'miniplan' ) ? 0 : 1;
}

# Usage     : my ( $rc, $text ) = template_text('checklists/execution-scratch.md')
# Purpose   : A kit template's text, found through AAPP::Paths::template_path.
# Returns   : (RETURN_OK, the text), or (rc, message).
sub template_text
{
    my ($rel) = @_;
    my ( $t_rc, $path ) = AAPP::Paths::template_path($rel);
    if ( $t_rc != RETURN_OK ) {
        return ( $t_rc, $path );
    }
    my $in;
    if ( !open( $in, '<:encoding(UTF-8)', $path ) ) {
        return ( RETURN_ERROR, "[Template] Cannot read $path: $!" );
    }
    my $text = do { local $/; <$in> };
    close($in);
    return ( RETURN_OK, $text );
}

# Usage     : scratch_write($scratch_file, $text)
# Purpose   : Writes a plan's scratch file (local, git-ignored), its folder made when missing; a failure
#             only warns, as the scratch file is a helper.
# Returns   : 1
sub scratch_write
{
    my ( $file, $text ) = @_;
    require File::Path;
    File::Path::make_path( File::Basename::dirname($file), { error => \my $err } );
    my $out;
    if ( !open( $out, '>:encoding(UTF-8)', $file ) || !( print {$out} $text ) || !close($out) ) {
        AAPP::Logger::print_msg( RETURN_WARN, "[Scratch] Cannot write $file: $!", 1 );
    }
    return 1;
}

# Usage     : my $why = held_elsewhere('P-12', 'Start Refusal', 'start')
# Purpose   : Refuses a plan another worktree's buffer holds, naming where to resume it.
# Returns   : The refusal, or '' when no other worktree holds it.
sub held_elsewhere
{
    my ( $pid, $label, $word ) = @_;
    my $holder = AAPP::Plan::holding_worktree($pid);
    if ( !defined $holder ) {
        return '';
    }
    return "Plan '$pid' is already bound in worktree '$holder'.\n   Resume it there: cd $holder && aapp plan $word $pid";
}

# Usage     : my ( $rc, $message ) = where($plan_file, 'P-12', 'Start Refusal', $wt)
# Purpose   : A plan made for an issue always gets a branch of its own; a plan started before keeps
#             where it lives (a 'worktree' for it is refused).
# Returns   : (RETURN_OK, '') with $wt->{mode} settled, or (RETURN_FAIL, message).
sub where
{
    my ( $pf, $pid, $label, $wt ) = @_;
    if ( !$wt->{mode} && defined AAPP::Plan::made_for_issue($pf) ) {
        $wt->{mode} = 1;
    }
    if ( $wt->{mode} && defined( ( AAPP::Doc::Head->plan_doc($pf)->base() )[0] ) ) {
        if ( $wt->{req_path} ne '' ) {
            return ( RETURN_FAIL, "$pid was started before; its worktree is chosen at its first start." );
        }
        $wt->{mode} = 0;
    }
    return ( RETURN_OK, '' );
}

# Usage     : my $message = resume($plan_file, 'P-12', 'Start')
# Purpose   : The restart of a plan already ⚡ In Development (#273): the buffer bound here; the plan
#             not written, no commit, no hooks.
# Returns   : The message.
sub resume
{
    my ( $pf, $pid, $label ) = @_;
    my $buf = AAPP::State::active_buffer_file();
    AAPP::Plan::write_active_buffer( $pid, $buf );
    my $doc = AAPP::Doc::Head->plan_doc($pf);
    AAPP::Logger::log_event( 'start', 'start', { id => $pid, type => 'plan', worktree => '', branch => '', base_sha => ( $doc->base() )[0] // '', base_branch => '',
        group => $doc->header('Group') // '', restarted => 1 } );
    return join( "\n", "Plan '$pid' is already ⚡ In Development: continue its work.", "   Active Buffer: $buf", grep { $_ ne '' } AAPP::Plan::member_guide($pf) );
}

# Usage     : my ( $rc, $message ) = in_place($plan_file, 'P-12', 'Start', $log_line, $subject, $freeze, $gate_json)
# Purpose   : The start in this checkout: Base from HEAD, the status, the buffer, on-start (a refusal
#             puts the plan and the buffer back; a freeze-start runs on-freeze first, the same way), the
#             commit, the observers.
# Returns   : (RETURN_OK, message), or (RETURN_FAIL or RETURN_ERROR, message).
sub in_place
{
    my ( $pf, $pid, $label, $log_line, $subject, $freeze, $data ) = @_;
    my $snap = AAPP::Plan::snapshot($pf);
    if ( !defined $snap ) {
        return ( RETURN_ERROR, "Cannot read $pf." );
    }
    my $sha = AAPP::Plan::short_sha('HEAD') // 'none';
    my $br  = AAPP::Paths::current_branch() // '';
    $br = 'detached' if $br eq '' || $br eq 'HEAD';
    my ( $b_rc, $b_why ) = AAPP::Plan::write_plan_base( $pf, $sha, $br );
    AAPP::Logger::print_msg( RETURN_WARN, $b_why, 1 ) if $b_rc != RETURN_OK;
    my ( $t_rc, $t_why ) = AAPP::Plan::set_status( $pf, 'in-development' );
    if ( $t_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $t_why );
    }
    my ( $log_rc, $log_why ) = AAPP::Plan::change_log_add( $pf, $log_line );
    AAPP::Logger::print_msg( RETURN_WARN, $log_why, 1 ) if $log_rc != RETURN_OK;
    my $buf = AAPP::State::active_buffer_file();
    AAPP::Plan::write_active_buffer( $pid, $buf );
    if ( $freeze && AAPP::Plan::hook( 'on-freeze', $data ) != RETURN_OK ) {
        rollback( $pf, $snap );
        unlink($buf);
        return ( RETURN_FAIL, "on-freeze action delegate failed for '$pid'." );
    }
    if ( AAPP::Plan::hook( 'on-start', $data ) != RETURN_OK ) {
        rollback( $pf, $snap );
        unlink($buf);
        return ( RETURN_FAIL, "on-start action delegate failed for '$pid'." );
    }
    my $rel = 'current/' . File::Basename::basename($pf);
    my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( $subject, $rel );
    if ( $c_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $c_why );
    }
    if ($freeze) {
        require AAPP::Runner::Plan::Freeze;
        AAPP::Runner::Plan::Freeze::observe( $pf, $pid );
    }
    AAPP::Plan::hook( 'post-start', AAPP::Plan::hook_data( command => '"plan"', event => '"start"', plan_id => AAPP::JSON::json_str($pid), plan_file => AAPP::JSON::json_str($rel),
        worktree => '"none"', branch => '"none"' ) );
    AAPP::Logger::log_event( 'start', 'start', { id => $pid, type => 'plan', worktree => '', branch => $br, base_sha => $sha, base_branch => $br,
        group => AAPP::Doc::Head->plan_doc($pf)->header('Group') // '', restarted => 0 } );
    my @lines = $freeze
        ? ( "Plan '$pid' frozen and activated into ⚡ In Development.", "   Blueprint    : $pf" )
        : ("Plan '$pid' activated into ⚡ In Development.");
    return ( RETURN_OK, join( "\n", @lines, "   Active Buffer: $buf", grep { $_ ne '' } AAPP::Plan::member_guide($pf) ) );
}

1;
