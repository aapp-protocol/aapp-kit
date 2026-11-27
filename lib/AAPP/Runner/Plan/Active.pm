package AAPP::Runner::Plan::Active;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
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

# 'active [ <id> | swap | clear ]'
our %SPEC = (
    verb    => 'plan active',
    targets => [ { name => 'id', count => 'optional' } ],
    tokens  => [qw(swap clear)],
    texts   => 0,
);

# Usage     : AAPP::Runner::Plan::Active->run([$id | 'swap' | 'clear'])
# Purpose   : 'aapp plan active': shows this checkout's active plan (or the one plan in development it
#             would find), binds a plan, swaps with the previous one, or clears the buffer.
# Returns   : The result: active, previous, buffer; a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my @given = ( ( defined $parsed->{targets}[0] ? ('<id>') : () ), sort keys %{ $parsed->{tokens} } );
    if ( @given > 1 ) {
        return AAPP::Runner::refusal( 'One of <id>, swap or clear, not ' . join( ' and ', @given ) . "; see 'aapp help plan'" );
    }
    my $buf  = AAPP::State::active_buffer_file();
    my $prev = "$buf.prev";
    my $data = sub { return { active => AAPP::Plan::buffer_value($buf), previous => -f $prev ? AAPP::Plan::buffer_value($prev) : '', buffer => $buf } };
    my $word = $given[0] // '';
    if ( $word eq '' ) {
        # The report prints as it is, unless json.
        if ($AAPP::Runner::global_json) {
            AAPP::Util::call_with_message( sub { return show($buf) } );
        } else {
            show($buf);
        }
        return { rc => RETURN_OK, message => '', data => $data->(), notices => [] };
    }
    my %step = (
        swap   => sub { return swap( $buf, $prev ) },
        clear  => sub { return clear( $buf, $prev ) },
        '<id>' => sub { return bind_plan( $parsed->{targets}[0], $buf ) },
    );
    return AAPP::Runner::Plan::outcome( $step{$word}, 'The active plan buffer was not changed.', $data );
}

# Usage     : my $rc = bind_plan($id, $buffer)
# Purpose   : Binds a plan no other worktree holds.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub bind_plan
{
    my ( $sub, $buf ) = @_;
    my $pf = AAPP::Plan::plan_file( $sub, 'active' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    my $pid    = AAPP::Plan::id_of($pf);
    my $holder = AAPP::Plan::holding_worktree($pid);
    if ( defined $holder ) {
        AAPP::Logger::print_msg( 'ERROR', "[Active Refusal] Plan '$pid' is already bound in worktree '$holder'." );
        return RETURN_FAIL;
    }
    my $was = AAPP::Plan::buffer_value($buf);
    if ( AAPP::Plan::write_active_buffer( $pid, $buf ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    observe( 'set', 'bind', $pid, 'none', $was );
    AAPP::Logger::print_msg( 'NOTICE', "🎯 [Active Buffer] Active execution plan set to '$pid'." );
    AAPP::Plan::say_line( "   Blueprint: $pf", "   Buffer   : $buf", '   Declared Targets:', map {"     • $_"} AAPP::State::plan_target_paths($pf) );
    return RETURN_OK;
}

# Usage     : observe('swap', 'swap', $active, $previous, $before)
# Purpose   : The post-active hook and its event.
# Returns   : RETURN_OK.
sub observe
{
    my ( $action, $event, $active, $previous, $before ) = @_;
    AAPP::Plan::hook( 'post-active', AAPP::Plan::hook_data( command => '"plan"', event => '"active"', action => AAPP::JSON::json_str($action),
        active_plan => AAPP::JSON::json_str($active), previous_plan => AAPP::JSON::json_str($previous) ) );
    AAPP::Logger::log_event( 'active', $event, { active_plan => $active, prev_plan => $before // '', worktree => AAPP::Paths::resolve()->{root} // '' } );
    return RETURN_OK;
}

# Usage     : my $rc = swap($buffer, $prev)
# Purpose   : The previous plan becomes the active one, and the active one the previous.
# Returns   : RETURN_OK.
sub swap
{
    my ( $buf, $prev ) = @_;
    if ( !-f $prev ) {
        AAPP::Logger::print_msg( 'INFO', 'No previous active plan found to swap to.' );
        return RETURN_OK;
    }
    my $was = AAPP::Plan::buffer_value($prev);
    my $cur = AAPP::Plan::buffer_value($buf);
    if ( $was eq '' ) {
        AAPP::Logger::print_msg( 'INFO', 'Previous active plan buffer is empty.' );
        return RETURN_OK;
    }
    if ( $cur ne '' ) {
        _write( $prev, $cur );
    } else {
        unlink($prev);
    }
    _write( $buf, $was );
    observe( 'swap', 'swap', $was, $cur ne '' ? $cur : 'none', $cur );
    AAPP::Logger::print_msg( 'NOTICE', "🔄 [Active Buffer] Swapped active execution plan to '$was' (previous: '" . ( $cur ne '' ? $cur : 'none' ) . "')." );
    return RETURN_OK;
}

# Usage     : my $rc = clear($buffer, $prev)
# Purpose   : Empties the buffer; its plan becomes the previous one (AAPP::Plan::release_buffer).
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line when '<buffer>.prev' cannot be written.
sub clear
{
    my ( $buf, $prev ) = @_;
    if ( !-f $buf ) {
        AAPP::Logger::print_msg( 'INFO', 'Active plan buffer is already empty.' );
        return RETURN_OK;
    }
    my $cur = AAPP::Plan::buffer_value($buf);
    if ( AAPP::Plan::release_buffer($buf) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Active Buffer] Could not write $prev: $!" );
        return RETURN_FAIL;
    }
    observe( 'clear', 'clear', 'none', $cur ne '' ? $cur : 'none', $cur );
    AAPP::Logger::print_msg( 'NOTICE', '🧹 [Active Buffer] Active plan buffer cleared. Reverted to auto-discovery mode.' );
    return RETURN_OK;
}

# Usage     : my $rc = show($buffer)
# Purpose   : The bound plan with its status and targets; else the one plan in development no other
#             worktree holds; else the plans to choose from.
# Returns   : RETURN_OK.
sub show
{
    my ($buf) = @_;
    my $id = AAPP::Plan::buffer_value($buf);
    if ( $id ne '' ) {
        my @out = ( "🎯 Active Plan Buffer: '$id'", "   Buffer File       : $buf" );
        my $num = $id =~ s/^P-//r;
        foreach my $pf ( AAPP::Plan::current_files() ) {
            my $name = File::Basename::basename( $pf, '.md' );
            my $pid  = AAPP::State::plan_id($pf) // '';
            if ( $pid eq $id || $name eq $id || index( $name, "$id-" ) == 0 || index( $name, "P$id-" ) == 0 ) {
                push @out, "   Blueprint File    : $pf", '   Status            : ' . AAPP::Config::plan_status_text($pf), '   Declared Targets  :',
                    map {"     • $_"} AAPP::State::plan_target_paths($pf);
                last;
            }
        }
        AAPP::Plan::say_line(@out);
        return RETURN_OK;
    }
    my @held = AAPP::State::held_plans();
    my @dev  = grep { ( AAPP::Config::plan_status_slug($_) // '' ) eq 'in-development' && !defined AAPP::State::plan_held_by( $_, @held ) } AAPP::Plan::current_files();
    if ( @dev == 1 ) {
        AAPP::Plan::say_line( "🎯 Active Plan Buffer: '" . AAPP::Plan::id_of( $dev[0] ) . "' (auto-discovered in ⚡ In Development)", "   Blueprint File    : $dev[0]",
            '   Declared Targets  :', map {"     • $_"} AAPP::State::plan_target_paths( $dev[0] ) );
        return RETURN_OK;
    }
    if ( @dev > 1 ) {
        AAPP::Plan::say_line( '⚠️  Multiple plans are currently in development:', ( map { '     • ' . File::Basename::basename( $_, '.md' ) } @dev ), "   Run 'aapp plan active <id>' to designate the active execution plan." );
        return RETURN_OK;
    }
    AAPP::Logger::print_msg( 'INFO', 'No active plan in buffer or in development. (Auto-discovery / fail-open mode)' );
    return RETURN_OK;
}

# Usage     : _write($file, $value)
# Purpose   : Writes one value into a buffer file.
# Returns   : 1, or 0 when it cannot be written.
sub _write
{
    my ( $file, $value ) = @_;
    open( my $out, '>', $file ) or return 0;
    print {$out} "$value\n";
    close($out);
    return 1;
}

1;
