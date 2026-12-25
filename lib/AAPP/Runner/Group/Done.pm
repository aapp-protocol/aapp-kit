package AAPP::Runner::Group::Done;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL);
use AAPP::Cache ();
use AAPP::Doc::Head ();
use AAPP::Git::Refs ();
use AAPP::Logger ();
use AAPP::Plan ();
use AAPP::Runner ();
use AAPP::Runner::Group ();
use AAPP::Runner::Group::Start ();
use AAPP::Runner::Plan::Done ();
use AAPP::State ();
use AAPP::Util ();

# 'done <gid>'
our %SPEC = (
    verb    => 'group done',
    targets => [$AAPP::Runner::Group::GROUP_ID],
    texts   => 0,
);

# Usage     : AAPP::Runner::Group::Done->run($gid)
# Purpose   : 'aapp group done': every member archived and no request open, the requests returned to
#             their plans, the gate on the feature branch, the sections applied, the group archived and
#             the feature branch fast-forwarded into the parent; a 'parent' group's sections are committed
#             on a temporary branch cut from the parent, which is fast-forwarded the same way. The steps a
#             plan's 'done' shares are AAPP::Runner::Plan::Done::done_flow's. A plan that is no group is
#             refused, naming 'aapp plan done'.
# Returns   : The result; a refusal before any change on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $query = $parsed->{targets}[0];
    my ( $g_rc, $gf ) = AAPP::Runner::Group::Start::group_or_refusal( $query, 'done' );
    if ( $g_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($gf);
    }
    my ( $d_rc, $message ) = AAPP::Runner::Plan::Done::done_flow( $query, [], kind() );
    if ( $d_rc != RETURN_OK && $d_rc != RETURN_WARN ) {
        return AAPP::Runner::refusal( $message, $d_rc );
    }
    return { %{ AAPP::Runner::Group::result( $message, { group => AAPP::Plan::id_of($gf) } ) }, rc => $d_rc };
}

# Usage     : my $kind = kind()
# Purpose   : A group's steps in done_flow: it always fast-forwards its parent; its ledger has no open
#             request and every member is archived (group_done_check); its worktree on the feature branch
#             is prepared (the parent merged in) and rolled back on a failure; its commit is the branch
#             tip; its sections are committed before the archive; its file requests return to their plans.
# Returns   : The hash of steps.
sub kind
{
    return {
        group    => 1,
        noun     => 'group',
        landing  => sub { my ($ig) = @_; @{$ig}{qw(do mode)} = ( 1, 'ff' ); return 1 },
        checks   => \&checks,
        prepare  => \&prepare,
        rollback => sub { my ($d) = @_; AAPP::Plan::group_done_rollback( $d->{pf}, $d->{pid}, $d->{prep} ); return 1 },
        commits  => \&tip,
        docs     => \&docs,
        requests => \&requests,
    };
}

# Usage     : my ( $rc, $message ) = checks(\%d)
# Purpose   : No request open in the group's ledger, then group_done_check (members archived, branches,
#             the feature branch not checked out elsewhere, the sections applying).
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub checks
{
    my ($d) = @_;
    my @open = AAPP::Plan::open_requests( $d->{pf} );
    if (@open) {
        return ( RETURN_FAIL,
            join( "\n   ", "Requests still open in $d->{pid}'s Amendments Ledger; refuse each, or let its requester's 'done' close it:", @open ) );
    }
    my ( $rc, $why ) = AAPP::Plan::group_done_check( $d->{pf}, $d->{pid} );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $why );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = prepare(\%d)
# Purpose   : group_done_prepare (the worktree on the feature branch, the parent merged in), then the
#             worktree and the commit read again.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message) ($d->{prep} kept for the rollback).
sub prepare
{
    my ($d) = @_;
    $d->{prep} = {};
    my ( $rc, $why ) = AAPP::Plan::group_done_prepare( $d->{pf}, $d->{pid}, $d->{prep} );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $why );
    }
    AAPP::Cache::forget( $d->{pf} );
    @{$d}{qw(wt wt_br wt_rel)} = AAPP::Plan::worktree_abs( $d->{pf} );
    AAPP::Runner::Plan::Done::read_commits($d);
    return ( RETURN_OK, '' );
}

# Usage     : my ( $rc, $message ) = docs(\%d)
# Purpose   : group_done_docs (the group's sections and changelog entry committed in its worktree),
#             then the commit read again.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub docs
{
    my ($d) = @_;
    my ( $rc, $why ) = AAPP::Plan::group_done_docs( $d->{pf}, $d->{pid} );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $why );
    }
    AAPP::Runner::Plan::Done::read_commits($d);
    return ( RETURN_OK, '' );
}

# Usage     : tip(\%d)
# Purpose   : A group's commit: the tip of its worktree, else of its feature branch.
# Returns   : 1
sub tip
{
    my ($d) = @_;
    my $has_wt = defined $d->{wt} && -d $d->{wt};
    my $ref    = $has_wt ? 'HEAD' : ( AAPP::Doc::Head->plan_doc( $d->{pf} )->header('Feature Branch') // 'HEAD' );
    my %opt    = ( len => 7 );
    $opt{dir} = $d->{wt} if $has_wt;
    my ( undef, $sha ) = AAPP::Git::Refs::short( $ref, \%opt );
    @{$d}{qw(sha commits)} = ( $sha, [$sha] );
    return 1;
}

# Usage     : my ($rc, @rels) = requests($done_file, $keep)
# Purpose   : The group's file requests return to their plans (AAPP::Runner::Amend::return_requests),
#             each file kept by $keep for the archive's rollback.
# Returns   : (RETURN_OK, the plans paths written), or (RETURN_FAIL, message).
sub requests
{
    my ( $done, $keep ) = @_;
    require AAPP::Runner::Amend;
    my ( $rc, $rels, $told ) = AAPP::Runner::Amend::return_requests( $done, $keep );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, join( "\n", @{$told} ) );
    }
    AAPP::Logger::print_msg( RETURN_OK, $_, 1 ) foreach @{$told};
    return ( RETURN_OK, @{$rels} );
}

1;
