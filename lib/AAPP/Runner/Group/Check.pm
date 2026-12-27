package AAPP::Runner::Group::Check;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_WARN);
use AAPP::Amend ();
use AAPP::Doc::Head ();
use AAPP::Implemented ();
use AAPP::JSON ();
use AAPP::Plan ();
use AAPP::Runner ();
use AAPP::Runner::Group ();
use AAPP::State ();
use AAPP::Util ();

# 'check <gid>'
our %SPEC = (
    verb    => 'group check',
    targets => [$AAPP::Runner::Group::GROUP_ID],
    texts   => 0,
);

# The request states that still hold a file.
our @OPEN_STATES = qw(pending approved committed);

# Usage     : AAPP::Runner::Group::Check->run($gid)
# Purpose   : The group's integrity: '* **Members:**' against §3, plans naming the group outside its roster
#             and members not naming it back, open file requests of archived members, a 'feature' group
#             without its branch, and readiness for 'done' (open members, changed sections, open refresh
#             lines). Each finding is a warning, a line of the view.
# Returns   : The result: group and findings ({ kind, text }), RETURN_WARN when there are findings; a
#             refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $g_rc, $file, $doc ) = AAPP::Runner::Group::group_doc( $parsed->{targets}[0] );
    if ( $g_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $file, $g_rc );
    }
    my $gid = $doc->header('Plan ID') // '';
    my @findings;
    my $add = sub { my ( $kind, $text ) = @_; my %f; AAPP::JSON::set_key( \%f, 'kind', $kind ); AAPP::JSON::set_key( \%f, 'text', $text ); push @findings, \%f };

    my @order  = map { $_->{id} } $doc->members_order();
    my @header = $doc->header_members();
    if ( join( ',', @order ) ne join( ',', @header ) ) {
        $add->( 'members', '* **Members:** lists ' . ( join( ', ', @header ) || 'none' ) . '; §3 orders ' . ( join( ', ', @order ) || 'none' ) );
    }
    my %roster = map { ( $_ => 1 ) } @order, @header;
    foreach my $pf ( AAPP::Plan::current_files() ) {
        my $pdoc = AAPP::Doc::Head->plan_doc($pf);
        my $id   = $pdoc->plan_id() // next;
        next if $id eq $gid;
        my $claims = ( $pdoc->header('Group') // '' ) eq $gid;
        if ( $claims && !$roster{$id} ) {
            $add->( 'orphan', "$id names $gid in its Group field but is not in its roster" );
        } elsif ( !$claims && $roster{$id} ) {
            $add->( 'orphan', "$id is in the roster but does not name $gid in its Group field" );
        }
    }
    foreach my $r ( AAPP::Amend::requests($doc) ) {
        next if ( $r->{path} // '' ) eq '';
        my $state = ( split( / /, $r->{state} // '' ) )[0] // '';
        next if !grep { $_ eq $state } @OPEN_STATES;
        next if defined AAPP::Plan::member_file( $r->{requester} );
        $add->( 'lease', "R$r->{n} of archived $r->{requester} still holds `$r->{path}` ($state)" );
    }
    my @board = AAPP::Runner::Group::member_board($doc);
    foreach my $row ( grep { $_->{status_name} ne 'Done' } @board ) {
        $add->( 'open', "$row->{id} is not done ($row->{status_name})" );
    }
    my $lb = $doc->landing_branch();
    if ( $doc->landing() eq 'feature' && AAPP::Implemented::holds_targets( $doc->status_slug() // '' ) ) {
        if ( !defined $lb || !defined AAPP::State::branch_ref($lb) ) {
            $add->( 'branch', 'its feature branch ' . ( defined $lb ? "'$lb' does not exist" : 'is not recorded' ) );
        }
    }
    my ( $d_rc, $drift ) = AAPP::Plan::group_docs_drift($file);
    if ( $d_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($drift);
    }
    $add->( 'drift', $_ ) foreach @{$drift};
    foreach my $u ( grep { $_->{open} } AAPP::Amend::refreshes($doc) ) {
        $add->( 'refresh', "U$u->{n} is open: `$u->{file}` § $u->{heading}, $u->{change} by $u->{by}; run 'aapp group refresh $gid'" );
    }

    my %data;
    AAPP::JSON::set_key( \%data, 'group',    $gid );
    AAPP::JSON::set_key( \%data, 'findings', \@findings );
    if ( !@findings ) {
        return AAPP::Runner::Group::result( "Group $gid: no findings.", \%data );
    }
    my $result = AAPP::Runner::Group::result( "Group $gid: " . scalar(@findings) . ' finding(s).', \%data );
    return { %{$result}, rc => RETURN_WARN, view => [ map {"  [$_->{kind}] $_->{text}"} @findings ] };
}

1;
