package AAPP::Runner::Review::Check;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Logger ();
use AAPP::Review ();
use AAPP::Runner ();
use AAPP::Util   ();

# 'check <id>'
our %SPEC = (
    verb    => 'review check',
    targets => [ { name => 'id', count => 'one' } ],
    texts   => 0,
);

# Usage     : AAPP::Runner::Review::Check->run($id)
# Purpose   : 'aapp review check <id>', read only: lists each open or planned finding and each unticked task.
# Returns   : The result: plan_id, open (the items); RETURN_FAIL with them when items are open; a refusal
#             for an unknown plan (RETURN_NOT_FOUND).
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $p_rc, $why, $notes ) = AAPP::Util::call_with_message( sub { my @r = AAPP::Review::plan( $parsed->{targets}[0] ); return \@r } );
    my ( $found, $plan ) = @{$p_rc};
    if ( $found != RETURN_OK ) {
        return { rc => $found, message => $why ne '' ? $why : "No plan '$parsed->{targets}[0]'.", data => {}, notices => [] };
    }
    my @open = AAPP::Review::gate( $plan->{file} );
    my %data = ( plan_id => "$plan->{id}", open => \@open );
    if ( !@open ) {
        return { rc => RETURN_OK, message => "review check: $plan->{id} clear.", data => \%data, notices => [] };
    }
    my $message = join( "\n   ", "review check: $plan->{id} has " . scalar(@open) . ' open item(s):', map {"  $_"} @open );
    return { rc => RETURN_FAIL, message => $message, data => \%data, notices => [] };
}

1;
