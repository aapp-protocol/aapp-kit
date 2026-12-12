package AAPP::Runner::Commit::Amend;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::MiniPlan                ();
use AAPP::Runner::Commit          ();
use AAPP::Runner::Commit::Request ();

# 'amend [ msg "<msg>" ] [ changelog "<text>" ] [ note "<text>" ] [ agent <A> vendor <V> model <M> ]'
our %SPEC = (
    verb     => 'commit amend',
    targets  => [],
    keywords => { msg => 'optional', changelog => 'optional', note => 'optional', %AAPP::Runner::Commit::IDENTITY },
    texts    => 0,
);

# Usage     : if ( AAPP::Runner::Commit::Amend->stream() ) { ... }
# Purpose   : Declares the run a stream, as the commit noun.
# Returns   : 1
sub stream { return 1; }

# Usage     : AAPP::Runner::Commit::Amend->run( [ msg "<msg>" ], [ changelog "<text>" ], [ note "<text>" ], [ agent <A> vendor <V> model <M> ] )
# Purpose   : 'aapp commit amend': folds the staged change into the last commit, its message kept unless
#             'msg' gives one, and the plan's recorded hash replaced. In an amendment's mini plan it folds
#             the staged fix into the one commit that did not land and lands it again.
# Returns   : The result: plan_id, sha, branch (and record, landed_on in a mini plan); a refusal.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $c ) = AAPP::Runner::Commit::begin( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return $c;
    }
    $c->{amend} = 1;
    my $m = AAPP::MiniPlan::of_name( $c->{pf} );
    if ( defined $m && $m->{kind} eq 'amendment' ) {
        if ( $c->{msg_given} || $c->{changelog} ne '' ) {
            return AAPP::Runner::Commit::answer( $c, RETURN_FAIL,
                "'amend' in an amendment's mini plan folds the staged fix into its one commit and lands it; it takes no 'msg' or 'changelog'$AAPP::Runner::Commit::SEE" );
        }
        return AAPP::Runner::Commit::Request::land_retry( $c, $m );
    }
    return AAPP::Runner::Commit::commit_staged($c);
}

1;
