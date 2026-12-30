package AAPP::Runner::Group::Merge;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::CommitRecord ();
use AAPP::Config ();
use AAPP::Git ();
use AAPP::Git::History ();
use AAPP::Git::Index ();
use AAPP::Git::Refs ();
use AAPP::Git::Tree ();
use AAPP::Implemented ();
use AAPP::Logger ();
use AAPP::Plan ();
use AAPP::Runner ();
use AAPP::Runner::Group ();
use AAPP::State ();
use AAPP::Util ();

# 'merge <gid>'
our %SPEC = (
    verb    => 'group merge',
    targets => [$AAPP::Runner::Group::GROUP_ID],
    texts   => 0,
);

# Usage     : my @keys = AAPP::Runner::Group::Merge->payload_keys()
# Purpose   : The result fields post-group and the group log event carry for 'merge'.
# Returns   : The keys, in their order.
sub payload_keys
{
    return qw(group parent feature);
}

# Usage     : AAPP::Runner::Group::Merge->run($gid)
# Purpose   : 'aapp group merge': brings a group's parent into its feature branch, in .workspace/P<n>
#             (made, or the kit linked into it). A conflict stays there to resolve; run again once the
#             files are resolved and staged, it concludes the merge. The members in development are
#             named, each to rebase onto the feature branch.
# Returns   : The result: group, parent, feature; a refusal on error, nothing changed but a kept conflict.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $g_rc, $gf, $gdoc ) = AAPP::Runner::Group::group_doc( $parsed->{targets}[0] );
    if ( $g_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $gf, $g_rc );
    }
    my $gid    = AAPP::Plan::id_of($gf);
    my $status = AAPP::Runner::Group::status_name( $gdoc->header('Status') );
    if ( !AAPP::Implemented::holds_targets($gf) ) {
        return AAPP::Runner::refusal("$gid is $status; only a group in development or implemented takes its parent.");
    }
    if ( $gdoc->landing() eq 'parent' ) {
        return AAPP::Runner::refusal("$gid lands on its parent; it has no feature branch to merge into.");
    }
    my $fb     = $gdoc->header('Feature Branch') // '';
    my $parent = $gdoc->base_branch();
    my $pref   = defined $parent ? AAPP::State::branch_ref($parent) : undef;
    if ( $fb eq '' || !( AAPP::Git::Refs::ref_exists("refs/heads/$fb") )[1] ) {
        return AAPP::Runner::refusal("$gid: feature branch '$fb' not found.");
    }
    if ( !defined $pref ) {
        return AAPP::Runner::refusal( "$gid: parent '" . ( $parent // 'none' ) . "' not found." );
    }
    my ( $wt, $wt_rel ) = AAPP::Plan::group_worktree_path($gid);
    my $holder = AAPP::Plan::branch_worktree($fb);
    if ( defined $holder && $holder ne $wt ) {
        return AAPP::Runner::refusal("'$fb' is checked out in $holder; switch it to another branch there ('git -C $holder switch $parent'), then run 'aapp group merge $gid' again.");
    }
    my ( $w_rc, $w_why ) = AAPP::Plan::group_worktree( $gid, $fb, 'Group' );
    if ( $w_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($w_why);
    }
    my %data = ( group => $gid, parent => $parent, feature => $fb );
    my ( undef, $merging ) = AAPP::Git::Tree::merging( { dir => $wt } );
    if ($merging) {
        return _conclude( $gid, $wt, $wt_rel, \%data, $gdoc );
    }
    my ( undef, $dirty ) = AAPP::Git::Index::has_changes( { dir => $wt, untracked => 0 } );
    if ($dirty) {
        return AAPP::Runner::refusal("$wt_rel has uncommitted changes; commit or discard them, then run 'aapp group merge $gid' again.");
    }
    if ( ( AAPP::Git::History::is_ancestor( $pref, $fb ) )[1] ) {
        return AAPP::Runner::Group::result( "'$fb' already holds '$parent'; nothing to merge.", \%data );
    }
    my ( $m_rc, $conflicts ) = AAPP::Plan::group_merge_parent( $gf, { keep => 1 } );
    if ( $m_rc != RETURN_OK && @{$conflicts} ) {
        return AAPP::Runner::refusal( "'$parent' does not merge cleanly into '$fb'; the merge waits in $wt_rel:\n"
                . join( '', map {"   $_\n"} @{$conflicts} )
                . "   Resolve these files there, 'git add' them, then run 'aapp group merge $gid' again." );
    }
    if ( $m_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( "'$parent' could not be merged into '$fb': " . AAPP::Git::last_error() );
    }
    return _merged( $gid, $fb, $parent, \%data, $gdoc );
}

# Usage     : return _conclude($gid, $wt, $wt_rel, \%data, $gdoc)
# Purpose   : A merge left in progress: refused while files are unmerged or staged with conflict markers,
#             else committed (no hooks) and recorded.
# Returns   : The result, or a refusal.
sub _conclude
{
    my ( $gid, $wt, $wt_rel, $data, $gdoc ) = @_;
    my ( undef, $left ) = AAPP::Git::Tree::conflicted_paths( { dir => $wt } );
    if ( @{$left} ) {
        return AAPP::Runner::refusal( "The merge in $wt_rel still has unmerged files:\n"
                . join( '', map {"   $_\n"} @{$left} )
                . "   Resolve them, 'git add' them, then run 'aapp group merge $gid' again." );
    }
    my ( $m_rc, $marked ) = AAPP::Git::Tree::staged_markers( { dir => $wt } );
    if ( $m_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( "The staged files in $wt_rel could not be checked for conflict markers: " . AAPP::Git::last_error() );
    }
    if ( @{$marked} ) {
        return AAPP::Runner::refusal( "The merge in $wt_rel still has conflict markers in staged files:\n"
                . join( '', map { "   $_->{path} (" . AAPP::Git::Tree::lines_label( @{ $_->{lines} } ) . ")\n" } @{$marked} )
                . "   Resolve them, 'git add' them, then run 'aapp group merge $gid' again." );
    }
    my ($c_rc) = AAPP::Git::Tree::merge_continue( { dir => $wt, hooks => 0 } );
    if ( $c_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( "The merge in $wt_rel could not be committed: " . AAPP::Git::last_error() );
    }
    AAPP::CommitRecord::record_step( ( AAPP::Git::Refs::rev( 'HEAD', { dir => $wt } ) )[1] );
    return _merged( $gid, $data->{feature}, $data->{parent}, $data, $gdoc );
}

# Usage     : return _merged($gid, $fb, $parent, \%data, $gdoc)
# Purpose   : A merge made: a step names each member in development to rebase; the result names the tip.
# Returns   : The result.
sub _merged
{
    my ( $gid, $fb, $parent, $data, $gdoc ) = @_;
    my @rebase = map { $_->{id} }
        grep { AAPP::Implemented::holds_targets( AAPP::Config::plan_state_for_status( $_->{status} ) // '' ) && $_->{location} eq 'current' } AAPP::Runner::Group::member_board($gdoc);
    if (@rebase) {
        AAPP::Logger::print_msg( RETURN_OK, "Rebase the members in development onto '$fb':\n" . join( "\n", map {"   aapp plan rebase $_"} @rebase ), 1 );
    }
    return AAPP::Runner::Group::result( "Merged '$parent' into '$fb' (" . ( AAPP::Plan::short_sha($fb) // '' ) . ').', $data );
}

1;
