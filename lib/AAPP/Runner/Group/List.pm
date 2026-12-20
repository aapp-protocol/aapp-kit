package AAPP::Runner::Group::List;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Doc::Group ();
use AAPP::JSON ();
use AAPP::Runner ();
use AAPP::Runner::Group ();
use AAPP::State ();
use AAPP::Util ();

# 'list [ all ]'
our %SPEC = (
    verb   => 'group list',
    tokens => ['all'],
    texts  => 0,
);

# Usage     : AAPP::Runner::Group::List->run(['all'])
# Purpose   : The group plans in current/; with 'all' also those in done/ and release/*/plans/, a
#             released one tagged with its release.
# Returns   : The result: groups ({ id, title, status, landing, location, release, done, total }); a
#             refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return AAPP::Runner::refusal(".plans directory not found. Run 'aapp init'.");
    }
    my @dirs = ('current');
    if ( $parsed->{tokens}{all} ) {
        push @dirs, 'done', sort map { substr( $_, length($plans) + 1 ) } glob("\Q$plans\E/release/*/plans");
    }
    my @groups;
    foreach my $dir (@dirs) {
        foreach my $pf ( AAPP::Util::plan_sort( glob("\Q$plans\E/$dir/P*.md") ) ) {
            next if !AAPP::State::is_group_plan($pf);
            my ( $d_rc, $doc ) = AAPP::Doc::Group->plan_read($pf);
            next if $d_rc != RETURN_OK;
            my @board = AAPP::Runner::Group::member_board($doc);
            my %g;
            AAPP::JSON::set_key( \%g, 'id',       $doc->header('Plan ID') // '' );
            AAPP::JSON::set_key( \%g, 'title',    $doc->title_name() // '' );
            AAPP::JSON::set_key( \%g, 'status',   AAPP::Runner::Group::status_name( $doc->header('Status') ) );
            AAPP::JSON::set_key( \%g, 'landing',  AAPP::State::group_landing($pf) );
            AAPP::JSON::set_key( \%g, 'location', $dir =~ s{/plans\z}{}r );
            AAPP::JSON::set_key( \%g, 'release',  $dir =~ m{^release/([^/]+)/plans\z} ? $1 : '' );
            AAPP::JSON::set_key( \%g, 'done',     scalar( grep { $_->{status_name} eq 'Done' } @board ) );
            AAPP::JSON::set_key( \%g, 'total',    scalar(@board) );
            push @groups, \%g;
        }
    }
    my @view = map {
        sprintf( '%-6s %-15s %-7s %s/%s  %s%s', $_->{id}, $_->{status}, $_->{landing}, $_->{done}, $_->{total}, $_->{title},
            $_->{release} ne '' ? " [$_->{release}]" : $_->{location} ne 'current' ? " [$_->{location}]" : '' )
    } @groups;
    my %data;
    AAPP::JSON::set_key( \%data, 'groups', \@groups );
    return { %{ AAPP::Runner::Group::result( @groups ? '' : 'No group plans found.', \%data ) }, view => \@view };
}

1;
