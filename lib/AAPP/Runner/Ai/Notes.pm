package AAPP::Runner::Ai::Notes;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Runner     ();
use AAPP::Runner::Ai ();
use AAPP::Util       ();

# 'notes [ on | off ]'
our %SPEC = (
    verb    => 'ai notes',
    targets => [],
    tokens  => [qw(on off)],
    texts   => 0,
);

# Usage     : AAPP::Runner::Ai::Notes->run( [ on | off ] )
# Purpose   : 'aapp ai notes': alone, switches to notes mode (the AI notes on); 'on' / 'off' toggle the AI
#             notes beside any mode.
# Returns   : The result: mode, ai_notes, credits; a refusal.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %t = %{ $parsed->{tokens} };
    if ( $t{on} && $t{off} ) {
        return AAPP::Runner::refusal("'on' and 'off' are one choice: give one; see 'aapp help ai'");
    }
    if ( $t{on} ) {
        return AAPP::Runner::Ai::write_settings( [ [ 'aapp.aiNotes', 'true' ] ],
            'notes', [ '✅ AI Git Notes enabled (aapp.aiNotes=true).', '   AI commits will record audit traces to refs/notes/ai in parallel with commit attribution.' ] );
    }
    if ( $t{off} ) {
        return AAPP::Runner::Ai::write_settings( [ [ 'aapp.aiNotes', 'false' ] ],
            'notes', [ '✅ AI Git Notes disabled (aapp.aiNotes=false).', "   Notes will only be attached when explicitly requested via 'aapp commit note \"<text>\" \"<msg>\"'." ] );
    }
    return AAPP::Runner::Ai::write_settings(
        [ [ 'aapp.aiAttribution', 'notes' ], [ 'aapp.aiNotes', 'true' ] ],
        'notes',
        [ "✅ Switched AI attribution to 'notes' mode.", '   Commit messages will remain pristine and human-only (private-first).',
            '   Attribution metadata will be attached via Git Notes (refs/notes/ai).', '   👉 To enable commit trailers alongside notes, run: aapp ai lax OR aapp ai strict' ]
    );
}

1;
