package AAPP::Runner::Plan::Start;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Doc::Plan ();
use AAPP::CommitEngine ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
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
    return AAPP::Runner::Plan::outcome( sub { return start( $parsed, \%data ) }, 'The plan was not started.', sub { return \%data } );
}

# Usage     : my $rc = start(\%parsed, \%data)
# Purpose   : The checks and the start; a plan blocked only on closed issues is unblocked first, and put
#             back when a check refuses. %data gets the plan's fields (lifecycle_data).
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub start
{
    my ( $parsed, $data ) = @_;
    my $query = $parsed->{targets}[0];
    my $pf    = AAPP::Plan::plan_file( $query, 'start' );
    if ( !defined $pf || AAPP::Plan::refuse_uncommitted( $pf, 'Start' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $before = AAPP::Plan::snapshot($pf) // return RETURN_ERROR;
    my $unblocked = unblock_closed($pf);
    if ( !defined $unblocked ) {
        return RETURN_ERROR;
    }
    my $rc = start_checked( $pf, $query, $parsed->{keywords} );
    if ( $rc != RETURN_OK && $unblocked && ( AAPP::Config::plan_status_slug($pf) // '' ) ne 'in-development' ) {
        AAPP::Plan::plan_rollback( $pf, $before );
    }
    if ( $rc == RETURN_OK ) {
        %{$data} = %{ AAPP::Runner::Plan::lifecycle_data($pf) };
    }
    return $rc;
}

# Usage     : my $done = unblock_closed($plan_file)
# Purpose   : A 🟥 BLOCKED plan whose Blocked On names only closed issues (no permanent hotfix-limit mark)
#             is unblocked: each id leaves, its recorded status comes back (AAPP::Issue::plan_unblock). No
#             commit: the start commits the plan.
# Returns   : 1 when it unblocked the plan, 0 when there was nothing to do; undef after an [ ERROR ] line.
sub unblock_closed
{
    my ($pf) = @_;
    if ( !AAPP::Config::plan_status_is( $pf, 'blocked' ) ) {
        return 0;
    }
    require AAPP::Issue;
    my ( $ids, undef, $perm ) = AAPP::Issue::blocked_on_parse( AAPP::State::plan_field( $pf, 'Blocked On' ) // '' );
    if ( !@{$ids} || $perm ne '' || grep { defined AAPP::State::ledger_row( s/^#//r ) } @{$ids} ) {
        return 0;
    }
    foreach my $id ( @{$ids} ) {
        if ( AAPP::Issue::plan_unblock( $pf, $id ) != RETURN_OK ) {
            AAPP::Logger::print_msg( 'ERROR', '[Start Refusal] Could not unblock ' . File::Basename::basename($pf) . " from $id." );
            return;
        }
    }
    AAPP::State::forget($pf);
    AAPP::Logger::print_msg( 'INFO', '[Start] ' . AAPP::Plan::id_of($pf) . ' unblocked: ' . join( ', ', @{$ids} ) . ( @{$ids} == 1 ? ' is' : ' are' ) . ' closed.' );
    return 1;
}

# Usage     : my $rc = start_checked($plan_file, $query, \%keywords)
# Purpose   : Every check of a start, then its activation (a restart only checks its protocol block).
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub start_checked
{
    my ( $pf, $query, $keywords ) = @_;
    my ( $rc, $wt ) = AAPP::Plan::wt_request( 'Start Refusal', $keywords->{worktree}, $keywords->{branch} );
    if ( $rc != RETURN_OK || AAPP::Plan::refuse_planning_worktree('Start Refusal') != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( !AAPP::Config::plan_status_is( $pf, 'frozen', 'in-development' ) ) {
        AAPP::Logger::print_msg( 'ERROR', '[Start Refusal] Plan is not frozen (current status: ' . AAPP::Config::plan_status_text($pf) . ').' );
        AAPP::Logger::print_msg( 'ERROR', "   Freeze the plan first with 'aapp plan freeze $query' or run 'aapp plan freeze-start $query'." );
        return RETURN_FAIL;
    }
    if ( !defined AAPP::State::plan_base($pf) && AAPP::Plan::member_group_check( $pf, 'Start Refusal', $wt->{mode} ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( AAPP::Plan::activation_gate($pf) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $pid = AAPP::Plan::id_of($pf);
    if ( held_elsewhere( $pid, 'Start Refusal', 'start' ) ) {
        return RETURN_FAIL;
    }
    require AAPP::Governance;
    if ( AAPP::Governance::check_gate( 'start', $pid, $pf ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $data = AAPP::Plan::gate_data( $pf, $pid );
    if ( AAPP::Plan::hook( 'pre-start', $data ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Start Refusal] pre-start hook vetoed activation of plan '$pid'." );
        return RETURN_FAIL;
    }
    if ( where( $pf, $pid, 'Start Refusal', $wt ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    return activate( $pf, $pid, 'Start', 'Plan activated into ⚡ In Development via start.', "plan(start): activate $pid into development", 0, $wt, $data );
}

# Usage     : my $rc = activate($plan_file, 'P-12', 'Start', $log_line, $subject, $freeze, $wt, $gate_json)
# Purpose   : Fills the kit's execution invariants between the plan's protocol markers, starts the plan
#             (in its worktree or here) and writes the execution skeleton into its scratch file; a plan
#             already ⚡ is resumed, its scratch file written only when missing. A start that fails puts
#             the plan back as it was and leaves the scratch file alone.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub activate
{
    my ( $pf, $pid, $label, $log_line, $subject, $freeze, $wt, $data ) = @_;
    my $skeleton = template_text('checklists/execution-scratch.md') // return RETURN_FAIL;
    my $scratch  = AAPP::Paths::scratch_path($pid);
    if ( AAPP::Config::plan_status_is( $pf, 'in-development' ) ) {
        resume( $pf, $pid, $label );
        if ( defined $scratch && !-f $scratch ) {
            scratch_write( $scratch, $skeleton );
        }
        return RETURN_OK;
    }
    my $before = AAPP::Plan::snapshot($pf) // return RETURN_ERROR;
    if ( invariants_fill( $pf, $label ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $filled = AAPP::Plan::snapshot($pf) // return RETURN_ERROR;
    my $rc = $wt->{mode} ? AAPP::Plan::start_in_worktree( $pf, $pid, $label, $log_line, $subject, $freeze, $wt )
        :                  in_place( $pf, $pid, $label, $log_line, $subject, $freeze, $data );
    if ( $rc != RETURN_OK ) {
        if ( ( AAPP::Plan::snapshot($pf) // '' ) eq $filled ) {
            AAPP::Plan::plan_rollback( $pf, $before );
        }
        return $rc;
    }
    if ( defined $scratch ) {
        scratch_write( $scratch, $skeleton );
    }
    return RETURN_OK;
}

# Usage     : my $rc = invariants_fill($plan_file, 'Start')
# Purpose   : The kit's execution invariants (templates/checklists/execution-invariants.md) between the
#             plan's one protocol marker pair; a group or a mini plan takes none. A missing or broken
#             marker pair refuses, naming the fault, the plan unchanged.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub invariants_fill
{
    my ( $pf, $label ) = @_;
    if ( !protocol_kind($pf) ) {
        return RETURN_OK;
    }
    my $text = template_text('checklists/execution-invariants.md') // return RETURN_FAIL;
    my @faults;
    my $rc = AAPP::Plan::plan_edit( $pf, sub {
            my ($doc) = @_;
            @faults = $doc->protocol_fill($text);
            return !@faults;
        } );
    if (@faults) {
        AAPP::Logger::print_msg( 'ERROR', "[$label Refusal] The execution invariants cannot be filled in: $_." ) foreach @faults;
        AAPP::Logger::print_msg( 'ERROR', '   Keep one <!-- AAPP-PROTOCOL:START … --> line and one <!-- AAPP-PROTOCOL:END --> line, in that order, under the header fields.' );
        return RETURN_FAIL;
    }
    return $rc;
}

# Usage     : if ( protocol_kind($plan_file) ) { ... }
# Purpose   : Whether a plan takes the execution invariants: every plan but a group or a mini plan.
# Returns   : 1 or 0 (also when the file cannot be read).
sub protocol_kind
{
    my ($pf) = @_;
    my $doc = AAPP::Doc::Plan->plan_read($pf) // return 0;
    my $kind = $doc->kind() // '';
    return ( $kind eq 'group' || $kind eq 'fix' ) ? 0 : 1;
}

# Usage     : my $text = template_text('checklists/execution-scratch.md')
# Purpose   : A kit template's text, found through AAPP::Paths::template_path.
# Returns   : The text; undef after an [ ERROR ] line.
sub template_text
{
    my ($rel) = @_;
    my $path = AAPP::Paths::template_path($rel) // return;
    my $in;
    if ( !open( $in, '<:encoding(UTF-8)', $path ) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Template] Cannot read $path: $!" );
        return;
    }
    my $text = do { local $/; <$in> };
    close($in);
    return $text;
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
        AAPP::Logger::print_msg( 'WARN', "[Scratch] Cannot write $file: $!" );
    }
    return 1;
}

# Usage     : if ( held_elsewhere('P-12', 'Start Refusal', 'start') ) { ... }
# Purpose   : Refuses a plan another worktree's buffer holds, naming where to resume it.
# Returns   : 1 after the [ ERROR ] lines, 0 when no other worktree holds it.
sub held_elsewhere
{
    my ( $pid, $label, $word ) = @_;
    my $holder = AAPP::Plan::holding_worktree($pid);
    if ( !defined $holder ) {
        return 0;
    }
    AAPP::Logger::print_msg( 'ERROR', "[$label] Plan '$pid' is already bound in worktree '$holder'." );
    AAPP::Logger::print_msg( 'ERROR', "   Resume it there: cd $holder && aapp plan $word $pid" );
    return 1;
}

# Usage     : my $rc = where($plan_file, 'P-12', 'Start Refusal', $wt)
# Purpose   : A plan made for an issue always gets a branch of its own; a plan started before keeps
#             where it lives (a 'worktree' for it is refused).
# Returns   : RETURN_OK with $wt->{mode} settled; RETURN_FAIL after an [ ERROR ] line.
sub where
{
    my ( $pf, $pid, $label, $wt ) = @_;
    if ( !$wt->{mode} && defined AAPP::Plan::made_for_issue($pf) ) {
        $wt->{mode} = 1;
    }
    if ( $wt->{mode} && defined AAPP::State::plan_base($pf) ) {
        if ( $wt->{req_path} ne '' ) {
            AAPP::Logger::print_msg( 'ERROR', "[$label] $pid was started before; its worktree is chosen at its first start." );
            return RETURN_FAIL;
        }
        $wt->{mode} = 0;
    }
    return RETURN_OK;
}

# Usage     : resume($plan_file, 'P-12', 'Start')
# Purpose   : The restart of a plan already ⚡ In Development (#273): the buffer bound here; the plan
#             not written, no commit, no hooks.
# Returns   : RETURN_OK.
sub resume
{
    my ( $pf, $pid, $label ) = @_;
    my $buf = AAPP::State::active_buffer_file();
    AAPP::Plan::write_active_buffer( $pid, $buf );
    AAPP::Logger::log_event( 'start', 'start', { id => $pid, kind => 'plan', worktree => '', branch => '', base_sha => AAPP::State::plan_base($pf) // '', base_branch => '',
        group => AAPP::State::plan_field( $pf, 'Group' ) // '', restarted => 1 } );
    AAPP::Logger::print_msg( 'NOTICE', "⚡ [$label] Plan '$pid' is already ⚡ In Development: continue its work." );
    AAPP::Plan::say_line("   Active Buffer: $buf");
    AAPP::Plan::member_guide($pf);
    return RETURN_OK;
}

# Usage     : my $rc = in_place($plan_file, 'P-12', 'Start', $log_line, $subject, $freeze, $gate_json)
# Purpose   : The start in this checkout: Base from HEAD, the status, the buffer, on-start (a refusal
#             puts the plan and the buffer back), the commit, the observers.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub in_place
{
    my ( $pf, $pid, $label, $log_line, $subject, $freeze, $data ) = @_;
    my $snap = AAPP::Plan::snapshot($pf);
    if ( !defined $snap ) {
        return RETURN_ERROR;
    }
    my $sha = AAPP::Plan::short_sha('HEAD') // 'none';
    my $br  = AAPP::Paths::current_branch() // '';
    $br = 'detached' if $br eq '' || $br eq 'HEAD';
    AAPP::Plan::write_plan_base( $pf, $sha, $br );
    if ( AAPP::Plan::set_status( $pf, 'in-development' ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    AAPP::Plan::lock_marked($pf);
    AAPP::Plan::change_log_add( $pf, $log_line );
    my $buf = AAPP::State::active_buffer_file();
    AAPP::Plan::write_active_buffer( $pid, $buf );
    if ( AAPP::Plan::hook( 'on-start', $data ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[$label Refusal] on-start action delegate failed for '$pid'." );
        AAPP::Plan::plan_rollback( $pf, $snap );
        unlink($buf);
        return RETURN_FAIL;
    }
    my $rel = 'current/' . File::Basename::basename($pf);
    if ( AAPP::CommitEngine::plans_commit( $subject, $rel ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    if ($freeze) {
        require AAPP::Runner::Plan::Freeze;
        AAPP::Runner::Plan::Freeze::observe( $pf, $pid );
    }
    AAPP::Plan::hook( 'post-start', AAPP::Plan::hook_data( command => '"plan"', event => '"start"', plan_id => AAPP::JSON::json_str($pid), plan_file => AAPP::JSON::json_str($rel),
        worktree => '"none"', branch => '"none"' ) );
    AAPP::Logger::log_event( 'start', 'start', { id => $pid, kind => 'plan', worktree => '', branch => $br, base_sha => $sha, base_branch => $br,
        group => AAPP::State::plan_field( $pf, 'Group' ) // '', restarted => 0 } );
    if ($freeze) {
        AAPP::Logger::print_msg( 'NOTICE', "⚡ [$label] Plan '$pid' frozen and activated into ⚡ In Development." );
        AAPP::Plan::say_line("   Blueprint    : $pf");
    } else {
        AAPP::Logger::print_msg( 'NOTICE', "⚡ [$label] Plan '$pid' activated into ⚡ In Development." );
    }
    AAPP::Plan::say_line("   Active Buffer: $buf");
    AAPP::Plan::member_guide($pf);
    return RETURN_OK;
}

1;
