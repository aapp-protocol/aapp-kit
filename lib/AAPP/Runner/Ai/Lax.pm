package AAPP::Runner::Ai::Lax;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Runner::Ai ();

# Usage     : AAPP::Runner::Ai::Lax->run()
# Purpose   : 'aapp ai lax': trailers are checked when present; human commits pass.
# Returns   : The result: mode, ai_notes, credits; a refusal.
sub run
{
    my ( $class, @args ) = @_;
    my $refused = AAPP::Runner::Ai::no_arguments( 'ai lax', @args );
    return $refused if defined $refused;
    return AAPP::Runner::Ai::write_settings(
        [ [ 'aapp.aiAttribution', 'lax' ] ],
        'mode',
        [ "✅ Switched AI attribution to 'lax' mode.", '   Commits with AI trailers will be validated; human commits pass freely.',
            '   Semantic emailless trailers:', @AAPP::Runner::Ai::TRAILERS, '   Synthetic email addresses in Co-authored-by: are prohibited.' ]
    );
}

1;
