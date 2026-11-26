package AAPP::Runner::Group::Start;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Plan ();
use AAPP::Runner ();
use AAPP::Runner::Group ();
use AAPP::State ();
use AAPP::Util ();

# 'start <gid> [ base <branch> ]'
our %SPEC = (
    verb     => 'group start',
    targets  => [$AAPP::Runner::Group::GROUP_ID],
    keywords => { base => 'optional' },
    texts    => 0,
);

# Usage     : AAPP::Runner::Group::Start->run($gid [, base <branch>])
# Purpose   : 'aapp group start': a frozen group cuts 'feature/<slug>' from its parent branch (the
#             development branch, or 'base'), records Base and Feature Branch and goes ⚡ In Development in
#             one commit 'group(start): <gid> on <branch>'; no worktree. Under '* **Landing:** parent' no
#             branch is cut and <branch> is the parent. A plan that is no group is refused, naming
#             'aapp plan start'.
# Returns   : The result: group, branch, parent, base_sha; a refusal before any change on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $query = $parsed->{targets}[0];
    my ( $g_rc, $gf ) = group_or_refusal( $query, 'start' );
    if ( $g_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($gf);
    }
    my @base = defined $parsed->{keywords}{base} ? ( 'base', $parsed->{keywords}{base} ) : ();
    my ( $s_rc, $why, $notes ) = AAPP::Util::call_with_message( sub { return AAPP::Plan::group_start( $gf, @base ) } );
    if ( $s_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $why ne '' ? $why : 'The group was not started.' );
    }
    AAPP::State::forget($gf);
    my %data = (
        group    => AAPP::Plan::id_of($gf),
        branch   => AAPP::State::group_branch($gf) // '',
        parent   => AAPP::State::plan_base_branch($gf) // '',
        base_sha => AAPP::State::plan_base($gf) // '',
    );
    my ( $message, @rest ) = @{ $notes // [] };
    return AAPP::Runner::Group::result( $message // "Group $data{group} started.", \%data, @rest );
}

# Usage     : my ($rc, $file_or_message) = group_or_refusal('P-12', 'start')
# Purpose   : The group plan an id names in current/; a plan that is no group names 'aapp plan <word>'.
# Returns   : (RETURN_OK, $file), or (RETURN_FAIL, $message).
sub group_or_refusal
{
    my ( $query, $word ) = @_;
    my $num  = AAPP::Util::plan_number($query);
    my $file = defined $num ? AAPP::Plan::member_file("P-$num") : undef;
    if ( !defined $file ) {
        return ( RETURN_FAIL, "No plan '$query' in .plans/current/." );
    }
    if ( !AAPP::State::is_group_plan($file) ) {
        return ( RETURN_FAIL, "P-$num is not a group plan; run 'aapp plan $word P-$num'." );
    }
    return ( RETURN_OK, $file );
}

1;
