package AAPP::Runner::Plan::Active;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::Doc::Head    ();
use AAPP::Doc::Targets ();
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::Runner::Plan       ();
use AAPP::Runner::Plan::List ();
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
    my $data = sub {
        my %d;
        AAPP::JSON::set_key( \%d, active   => AAPP::Plan::buffer_value($buf) );
        AAPP::JSON::set_key( \%d, previous => -f $prev ? AAPP::Plan::buffer_value($prev) : '' );
        AAPP::JSON::set_key( \%d, buffer   => AAPP::Runner::Plan::List::repo_rel($buf) );
        return \%d;
    };
    my $word = $given[0] // '';
    if ( $word eq '' ) {
        my ( $view, $message ) = show($buf);
        return { rc => RETURN_OK, message => $message, data => $data->(), view => $view };
    }
    my ( $s_rc, $message ) =
          $word eq 'swap'  ? swap( $buf, $prev )
        : $word eq 'clear' ? clear( $buf, $prev )
        :                    bind_plan( $parsed->{targets}[0], $buf );
    if ( $s_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $s_rc );
    }
    return AAPP::Runner::Plan::result( $message, $data->() );
}

# Usage     : my ( $rc, $message ) = bind_plan($id, $buffer)
# Purpose   : Binds a plan no other worktree holds.
# Returns   : (RETURN_OK, message), or (RETURN_FAIL or RETURN_ERROR, message).
sub bind_plan
{
    my ( $sub, $buf ) = @_;
    my ( $p_rc, $pf ) = AAPP::Plan::plan_file( $sub, 'active' );
    if ( $p_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $pf );
    }
    my $pid    = AAPP::Plan::id_of($pf);
    my $holder = AAPP::Plan::holding_worktree($pid);
    if ( defined $holder ) {
        return ( RETURN_FAIL, "Plan '$pid' is already bound in worktree '$holder'." );
    }
    my $was = AAPP::Plan::buffer_value($buf);
    if ( AAPP::Plan::write_active_buffer( $pid, $buf ) != RETURN_OK ) {
        return ( RETURN_ERROR, "Could not write the active plan buffer $buf or $buf.prev." );
    }
    observe( 'set', 'bind', $pid, 'none', $was );
    return ( RETURN_OK, join( "\n", "Active plan set to '$pid'.", "   Blueprint: $pf", "   Buffer   : $buf", '   Declared Targets:',
        map {"     • $_"} AAPP::Doc::Targets::paths( AAPP::Doc::Head->plan_doc($pf), 'targets' ) ) );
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

# Usage     : my ( $rc, $message ) = swap($buffer, $prev)
# Purpose   : The previous plan becomes the active one, and the active one the previous.
# Returns   : (RETURN_OK, message).
sub swap
{
    my ( $buf, $prev ) = @_;
    if ( !-f $prev ) {
        return ( RETURN_OK, 'No previous active plan found to swap to.' );
    }
    my $was = AAPP::Plan::buffer_value($prev);
    my $cur = AAPP::Plan::buffer_value($buf);
    if ( $was eq '' ) {
        return ( RETURN_OK, 'Previous active plan buffer is empty.' );
    }
    if ( $cur ne '' ) {
        _write( $prev, $cur );
    } else {
        unlink($prev);
    }
    _write( $buf, $was );
    observe( 'swap', 'swap', $was, $cur ne '' ? $cur : 'none', $cur );
    return ( RETURN_OK, "Active plan swapped back to '$was' (previous: '" . ( $cur ne '' ? $cur : 'none' ) . "')." );
}

# Usage     : my ( $rc, $message ) = clear($buffer, $prev)
# Purpose   : Empties the buffer; its plan becomes the previous one (AAPP::Plan::release_buffer).
# Returns   : (RETURN_OK, message), or (RETURN_FAIL, message) when '<buffer>.prev' cannot be written.
sub clear
{
    my ( $buf, $prev ) = @_;
    if ( !-f $buf ) {
        return ( RETURN_OK, 'Active plan buffer is already empty.' );
    }
    my $cur = AAPP::Plan::buffer_value($buf);
    if ( AAPP::Plan::release_buffer($buf) != RETURN_OK ) {
        return ( RETURN_FAIL, "Could not write the previous active plan buffer $prev: $!" );
    }
    observe( 'clear', 'clear', 'none', $cur ne '' ? $cur : 'none', $cur );
    return ( RETURN_OK, 'Active plan buffer cleared; plans are found by auto-discovery again.' );
}

# Usage     : my ( \@view, $message ) = show($buffer)
# Purpose   : The bound plan with its status and targets; else the one plan in development no other
#             worktree holds; else the plans to choose from; else the message that none is bound.
# Returns   : The view lines and the message ('' with a view).
sub show
{
    my ($buf) = @_;
    my $id = AAPP::Plan::buffer_value($buf);
    if ( $id ne '' ) {
        my @out = ( "🎯 Active Plan Buffer: '$id'", "   Buffer File       : $buf" );
        my $num = $id =~ s/^P-//r;
        foreach my $pf ( AAPP::Plan::current_files() ) {
            my $name = File::Basename::basename( $pf, '.md' );
            my $doc  = AAPP::Doc::Head->plan_doc($pf);
            my $pid  = $doc->plan_id() // '';
            if ( $pid eq $id || $name eq $id || index( $name, "$id-" ) == 0 || index( $name, "P$id-" ) == 0 ) {
                push @out, "   Blueprint File    : $pf", '   Status            : ' . ( $doc->header('Status') // '' ), '   Declared Targets  :',
                    map {"     • $_"} AAPP::Doc::Targets::paths( $doc, 'targets' );
                last;
            }
        }
        return ( \@out, '' );
    }
    my @held = AAPP::State::held_plans();
    require AAPP::Implemented;
    my @dev = grep { AAPP::Implemented::holds_targets( $_->status_slug() // '' ) && !defined AAPP::State::plan_held_by( $_, @held ) } map { AAPP::Doc::Head->plan_doc($_) } AAPP::Plan::current_files();
    if ( @dev == 1 ) {
        return ( [ "🎯 Active Plan Buffer: '" . AAPP::Plan::id_of( $dev[0]{file} ) . "' (auto-discovered in ⚡ In Development)", "   Blueprint File    : $dev[0]{file}",
            '   Declared Targets  :', map {"     • $_"} AAPP::Doc::Targets::paths( $dev[0], 'targets' ) ], '' );
    }
    if ( @dev > 1 ) {
        return ( [ '⚠️  Multiple plans are currently in development:', ( map { '     • ' . File::Basename::basename( $_->{file}, '.md' ) } @dev ),
            "   Run 'aapp plan active <id>' to designate the active execution plan." ], '' );
    }
    return ( [], 'No active plan in buffer or in development. (Auto-discovery / fail-open mode)' );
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
