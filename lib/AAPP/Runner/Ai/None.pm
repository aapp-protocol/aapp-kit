package AAPP::Runner::Ai::None;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Runner::Ai ();

# Usage     : AAPP::Runner::Ai::None->run()
# Purpose   : 'aapp ai none': turns AI attribution and the credits footer off.
# Returns   : The result: mode, ai_notes, credits; a refusal.
sub run
{
    my ( $class, @args ) = @_;
    my $refused = AAPP::Runner::Ai::no_arguments( 'ai none', @args );
    return $refused if defined $refused;
    return AAPP::Runner::Ai::write_settings( [ [ 'aapp.aiAttribution', 'none' ], [ 'aapp.aiCredits', 'false' ] ],
        'mode', [ '✅ AI attribution disabled (mode: none).', '   Pure human commit authoring; no AI trailers or git notes required.' ] );
}

1;
