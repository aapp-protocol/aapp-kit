package AAPP::Runner::Ai::Strict;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Runner::Ai ();

# Usage     : AAPP::Runner::Ai::Strict->run()
# Purpose   : 'aapp ai strict': every commit needs the trailers.
# Returns   : The result: mode, ai_notes, credits; a refusal.
sub run
{
    my ( $class, @args ) = @_;
    my $refused = AAPP::Runner::Ai::no_arguments( 'ai strict', @args );
    return $refused if defined $refused;
    return AAPP::Runner::Ai::write_settings(
        [ [ 'aapp.aiAttribution', 'strict' ] ],
        'mode',
        [ "✅ Switched AI attribution to 'strict' mode.", '   Every commit will require valid semantic emailless trailers:',
            @AAPP::Runner::Ai::TRAILERS, '   Synthetic email addresses in Co-authored-by: are prohibited.' ]
    );
}

1;
