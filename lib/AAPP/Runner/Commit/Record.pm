package AAPP::Runner::Commit::Record;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Implemented    ();
use AAPP::Plan           ();
use AAPP::Runner::Commit ();

# 'record ( <sha> [ <sha> ]... | none )'
our %SPEC = (
    verb    => 'commit record',
    targets => [ { name => 'sha', count => 'one-plus' } ],
    texts   => 0,
);

# Usage     : if ( AAPP::Runner::Commit::Record->stream() ) { ... }
# Purpose   : Declares the run a stream, as the commit noun.
# Returns   : 1
sub stream { return 1; }

# Usage     : AAPP::Runner::Commit::Record->run( <sha> [ <sha> ]... | none )
# Purpose   : 'aapp commit record': replaces the plan's '* **Commits:**' with the commits given, each known
#             and in a branch, or with none, after a rewrite.
# Returns   : The result: plan_id, commits; a refusal.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $c ) = AAPP::Runner::Commit::begin( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return $c;
    }
    my @given = @{ $c->{targets}[0] };
    my @short;
    if ( grep { $_ eq 'none' } @given ) {
        if ( @given > 1 ) {
            return AAPP::Runner::Commit::answer( $c, RETURN_FAIL, "'none' cannot be combined with commit SHAs$AAPP::Runner::Commit::SEE" );
        }
    } else {
        my $v_rc;
        ( $v_rc, @short ) = AAPP::Runner::Commit::verified_shas( \@given );
        if ( $v_rc != RETURN_OK ) {
            return AAPP::Runner::Commit::answer( $c, RETURN_FAIL, $short[0] );
        }
    }
    my ( $i_rc, $why ) = AAPP::Runner::Commit::identity($c);
    if ( $i_rc != RETURN_OK ) {
        return AAPP::Runner::Commit::answer( $c, $i_rc, $why );
    }
    my ( $w_rc, $w_why ) = AAPP::Plan::write_plan_commits( $c->{pf}, @short );
    if ( $w_rc != RETURN_OK ) {
        return AAPP::Runner::Commit::answer( $c, $w_rc, $w_why );
    }
    my $what = @short ? scalar(@short) . ' commit(s)' : 'none';
    my ( $p_rc, $p_why, $change ) = AAPP::Runner::Commit::record_plan( $c, "plan(record): record $what for $c->{pid}" );
    if ( $p_rc != RETURN_OK ) {
        return AAPP::Runner::Commit::answer( $c, $p_rc, "Failed to commit the plan record in the .plans worktree.\n   $p_why" );
    }
    AAPP::Runner::Commit::observed( 'record', $c, '', '', 0 );
    return AAPP::Runner::Commit::answer( $c, RETURN_OK, AAPP::Implemented::note( "$c->{pid} records " . ( @short ? join( ', ', @short ) : 'no commit' ) . '.', $change ), { plan_id => $c->{pid}, commits => \@short } );
}

1;
