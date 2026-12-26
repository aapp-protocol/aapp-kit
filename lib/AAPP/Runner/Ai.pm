package AAPP::Runner::Ai;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Attribution ();
use AAPP::Config      ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_ERROR);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Runner ();
use AAPP::Util   ();

# The words of 'aapp ai'.
our @WORDS = qw(status none lax strict notes credits);

# The trailer lines every mode message shows.
our @TRAILERS = ( '     AI-Agent: <Agent Name>', '     AI-Vendor: <Vendor Name>', '     AI-Model: <Model ID>' );

# Usage     : AAPP::Runner::Ai->run( ( status | none | lax | strict | notes | credits ) …)
# Purpose   : The ai noun: reads its first parameter and runs AAPP::Runner::Ai::<Word>; a bare noun answers
#             the advisory. The words show or set the AI attribution mode, the AI notes switch and the README
#             credits block.
# Returns   : The word's result; a refusal for an unknown word.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::delegate( 'AAPP::Runner::Ai', 'ai word', \@WORDS, @args );
}

# Usage     : my $value = setting('aapp.aiNotes', 'false')
# Purpose   : A setting as the layered config resolves it, its default when unset.
# Returns   : The value.
sub setting { my ( $key, $default ) = @_; return AAPP::Config::get($key) // $default; }

# Usage     : my $mode = mode()
# Purpose   : The attribution mode, through AAPP::Attribution::mode_setting.
# Returns   : The mode.
sub mode { return AAPP::Attribution::mode_setting(); }

# Usage     : my $data = settings()
# Purpose   : The attribution settings as they now are.
# Returns   : { mode, ai_notes, credits }, the two switches AAPP::JSON booleans.
sub settings
{
    my $on = sub { return setting( $_[0], 'false' ) eq 'true' ? $AAPP::JSON::true : $AAPP::JSON::false; };
    my %data;
    AAPP::JSON::set_key( \%data, mode     => mode() );
    AAPP::JSON::set_key( \%data, ai_notes => $on->('aapp.aiNotes') );
    AAPP::JSON::set_key( \%data, credits  => $on->('aapp.aiCredits') );
    return \%data;
}

# Usage     : my $answer = write_settings(\@pairs, $event, \@said [, $credits_updated])
# Purpose   : Writes repository settings in order, then the ai event and its post-ai-mode hook with the
#             settings as they now are.
# Returns   : The result: mode, ai_notes, credits; RETURN_ERROR naming the setting that cannot be written.
sub write_settings
{
    my ( $pairs, $event, $said, $credits ) = @_;
    foreach my $pair ( @{$pairs} ) {
        my ( $rc, $message ) = AAPP::Config::set( @{$pair} );
        if ( $rc != RETURN_OK ) {
            return { rc => $rc, message => $message, data => settings() };
        }
    }
    my $answer = changed( $event, $credits );
    return { rc => $answer, message => join( "\n   ", @{$said} ), data => settings() };
}

# Usage     : my $rc = changed($event, $credits_updated)
# Purpose   : The ai event and its post-ai-mode hook, with the settings as they now are; a failed hook
#             is a warning step.
# Returns   : RETURN_OK, or RETURN_WARN when the hook failed.
sub changed
{
    my ( $event, $credits ) = @_;
    my %data = ( mode => mode(), ai_notes => setting( 'aapp.aiNotes', 'false' ), credits_updated => $credits ? 1 : 0 );
    AAPP::Logger::log_event( 'ai', $event, \%data );
    require AAPP::Plan;
    my $json = AAPP::Plan::hook_data( command => '"ai"', event => AAPP::JSON::json_str($event), mode => AAPP::JSON::json_str( $data{mode} ),
        ai_notes => AAPP::JSON::json_str( $data{ai_notes} ), credits_updated => $data{credits_updated} );
    if ( AAPP::Plan::hook( 'post-ai-mode', $json ) != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, 'A post-ai-mode hook failed; the setting stands.', 1 );
        return RETURN_WARN;
    }
    return RETURN_OK;
}

# Usage     : my $answer = no_arguments($verb, @args)
# Purpose   : The reading of a word that takes no arguments.
# Returns   : undef when there are none, else the refusal naming the argument.
sub no_arguments
{
    my ( $verb, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( { verb => $verb, targets => [], texts => 0 }, @args );
    return $rc == RETURN_OK ? undef : AAPP::Runner::refusal($parsed);
}

# Usage     : my $name = identity('Claude Code', 'Anthropic')
# Purpose   : A contributor's display name: the aliases applied, then normalized.
# Returns   : The name.
sub identity
{
    my ( $agent, $vendor ) = @_;
    return AAPP::Attribution::normalize_agent_identity( AAPP::Attribution::apply_agent_aliases($agent), $vendor );
}

1;
