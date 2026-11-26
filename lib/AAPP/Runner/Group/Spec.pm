package AAPP::Runner::Group::Spec;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::JSON ();
use AAPP::Runner ();
use AAPP::Runner::Group ();
use AAPP::Util ();

# 'spec <gid>'
our %SPEC = (
    verb    => 'group spec',
    targets => [$AAPP::Runner::Group::GROUP_ID],
    texts   => 0,
);

# Usage     : AAPP::Runner::Group::Spec->run($gid)
# Purpose   : The group's specification: everything above its delimiter, then its ledger's decisions;
#             no request line and no change log. As text it prints the specification itself.
# Returns   : The result: goal, shared_decisions, members, architecture_and_codemap, decisions; a refusal
#             for a group without the delimiter.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $g_rc, $file, $doc ) = AAPP::Runner::Group::group_doc( $parsed->{targets}[0] );
    if ( $g_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($file);
    }
    my ( $s_rc, $text ) = $doc->render_spec();
    if ( $s_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( ( $doc->field('Plan ID') // '' ) . ": $text" );
    }
    my ( undef, $spec ) = $doc->spec_data();
    my %data;
    AAPP::JSON::set_key( \%data, 'group', $doc->field('Plan ID') // '' );
    foreach my $key (qw(goal shared_decisions members architecture_and_codemap)) {
        AAPP::JSON::set_key( \%data, $key, $spec->{$key} );
    }
    AAPP::JSON::set_key( \%data, 'decisions', [ map { decision_data($_) } @{ $spec->{decisions} } ] );
    if ( !$AAPP::Runner::global_json ) {
        print $text;
    }
    return AAPP::Runner::Group::result( '', \%data );
}

# Usage     : my $d = decision_data(\%decision)
# Purpose   : A decision as the result gives it, in a fixed key order.
# Returns   : An ordered hash.
sub decision_data
{
    my ($d) = @_;
    my %out;
    AAPP::JSON::set_key( \%out, $_, $d->{$_} // '' ) foreach qw(k date heading r reason);
    return \%out;
}

1;
