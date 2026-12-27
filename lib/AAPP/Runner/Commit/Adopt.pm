package AAPP::Runner::Commit::Adopt;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Doc::Head ();
use AAPP::Implemented    ();
use AAPP::Plan           ();
use AAPP::Runner::Commit ();
use AAPP::State          ();

# 'adopt <sha> [ <sha> ]...'
our %SPEC = (
    verb    => 'commit adopt',
    targets => [ { name => 'sha', count => 'one-plus' } ],
    texts   => 0,
);

# Usage     : if ( AAPP::Runner::Commit::Adopt->stream() ) { ... }
# Purpose   : Declares the run a stream, as the commit noun.
# Returns   : 1
sub stream { return 1; }

# Usage     : AAPP::Runner::Commit::Adopt->run( <sha> [ <sha> ]... )
# Purpose   : 'aapp commit adopt': records commits made without the helper in the plan's '* **Commits:**',
#             with a warning that their attribution was not completed.
# Returns   : The result: plan_id, commits; a refusal for an unknown or unreachable commit.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $c ) = AAPP::Runner::Commit::begin( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return $c;
    }
    my ( $i_rc, $why ) = AAPP::Runner::Commit::identity($c);
    if ( $i_rc != RETURN_OK ) {
        return AAPP::Runner::Commit::answer( $c, $i_rc, $why );
    }
    my ( $v_rc, @short ) = AAPP::Runner::Commit::verified_shas( $c->{targets}[0] );
    if ( $v_rc != RETURN_OK ) {
        return AAPP::Runner::Commit::answer( $c, RETURN_FAIL, $short[0] );
    }
    AAPP::Runner::Commit::warned( $c, 'Adopted commits did not pass through the aapp commit helper; attribution was not completed.' );
    my @have = AAPP::Doc::Head->plan_doc( $c->{pf} )->commits();
    my %had  = map { ( $_ => 1 ) } @have;
    my @new  = grep { !$had{$_} } @short;
    if ( !@new ) {
        AAPP::Runner::Commit::observed( 'adopt', $c, '', '', 0 );
        return AAPP::Runner::Commit::answer( $c, RETURN_OK, "$c->{pid} already records every commit given.", { plan_id => $c->{pid}, commits => \@have } );
    }
    push @have, @new;
    my ( $w_rc, $w_why ) = AAPP::Plan::write_plan_commits( $c->{pf}, @have );
    if ( $w_rc != RETURN_OK ) {
        return AAPP::Runner::Commit::answer( $c, $w_rc, $w_why );
    }
    my ( $p_rc, $p_why, $change ) = AAPP::Runner::Commit::record_plan( $c, 'plan(record): adopt ' . scalar(@new) . " commit(s) for $c->{pid}" );
    if ( $p_rc != RETURN_OK ) {
        return AAPP::Runner::Commit::answer( $c, $p_rc, "Failed to commit the plan record in the .plans worktree.\n   $p_why" );
    }
    AAPP::Runner::Commit::observed( 'adopt', $c, '', '', 0 );
    return AAPP::Runner::Commit::answer( $c, RETURN_OK, AAPP::Implemented::note( 'Adopted ' . join( ', ', @new ) . " into $c->{pid}.", $change ), { plan_id => $c->{pid}, commits => \@have } );
}

1;
