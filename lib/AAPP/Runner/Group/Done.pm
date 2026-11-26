package AAPP::Runner::Group::Done;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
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
    my ( $d_rc, $why, $notes ) = AAPP::Util::call_with_message( sub { return AAPP::Runner::Plan::Done::done_flow( $query, [], kind() ) } );
    if ( $d_rc != RETURN_OK ) {
        return { rc => RETURN_FAIL, message => $why ne '' ? $why : 'The group was not archived.', data => {}, notices => [ map { [ 'info', 'group', $_ ] } @{ $notes // [] } ] };
    }
    my ( $message, @rest ) = @{ $notes // [] };
    return AAPP::Runner::Group::result( $message // 'Group archived.', { group => AAPP::Plan::id_of($gf) }, @rest );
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
        docs     => sub { my ($d) = @_; return RETURN_FAIL if AAPP::Plan::group_done_docs( $d->{pf}, $d->{pid} ) != RETURN_OK; AAPP::Runner::Plan::Done::read_commits($d); return RETURN_OK },
        requests => \&requests,
    };
}

# Usage     : my $rc = checks(\%d)
# Purpose   : No request open in the group's ledger, then group_done_check (members archived, branches,
#             the feature branch not checked out elsewhere, the sections applying).
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub checks
{
    my ($d) = @_;
    my @open = AAPP::Plan::open_requests( $d->{pf} );
    if (@open) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Requests still open in $d->{pid}'s Amendments Ledger; refuse each, or let its requester's 'done' close it:" );
        AAPP::Logger::print_msg( 'ERROR', "   $_" ) foreach @open;
        return RETURN_FAIL;
    }
    return AAPP::Plan::group_done_check( $d->{pf}, $d->{pid} );
}

# Usage     : my $rc = prepare(\%d)
# Purpose   : group_done_prepare (the worktree on the feature branch, the parent merged in), then the
#             worktree and the commit read again.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line ($d->{prep} kept for the rollback).
sub prepare
{
    my ($d) = @_;
    my $rc;
    ( $rc, $d->{prep} ) = AAPP::Plan::group_done_prepare( $d->{pf}, $d->{pid} );
    return RETURN_FAIL if $rc != RETURN_OK;
    AAPP::State::forget( $d->{pf} );
    @{$d}{qw(wt wt_br wt_rel)} = AAPP::Plan::worktree_abs( $d->{pf} );
    AAPP::Runner::Plan::Done::read_commits($d);
    return RETURN_OK;
}

# Usage     : tip(\%d)
# Purpose   : A group's commit: the tip of its worktree, else of its feature branch.
# Returns   : 1
sub tip
{
    my ($d) = @_;
    my $has_wt = defined $d->{wt} && -d $d->{wt};
    my $ref    = $has_wt ? 'HEAD' : ( AAPP::State::plan_field( $d->{pf}, 'Feature Branch' ) // 'HEAD' );
    my %opt    = ( len => 7 );
    $opt{dir} = $d->{wt} if $has_wt;
    my ( undef, $sha ) = AAPP::Git::Refs::short( $ref, \%opt );
    @{$d}{qw(sha commits)} = ( $sha, [$sha] );
    return 1;
}

# Usage     : my ($rc, @rels) = requests($done_file, $keep)
# Purpose   : The group's file requests return to their plans (AAPP::Runner::Amend::return_requests),
#             each file kept by $keep for the archive's rollback.
# Returns   : (RETURN_OK, the plans paths written); (RETURN_FAIL) after an [ ERROR ] line.
sub requests
{
    my ( $done, $keep ) = @_;
    require AAPP::Runner::Amend;
    my ( $rc, $rels, $told ) = AAPP::Runner::Amend::return_requests( $done, $keep );
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] $_" ) foreach @{$told};
        return (RETURN_FAIL);
    }
    AAPP::Logger::print_msg( 'NOTICE', "🧩 [Done] $_" ) foreach @{$told};
    return ( RETURN_OK, @{$rels} );
}

1;
