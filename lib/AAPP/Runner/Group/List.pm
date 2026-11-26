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
            my $doc   = AAPP::Doc::Group->plan_read($pf) // next;
            my @board = AAPP::Runner::Group::member_board($doc);
            my %g;
            AAPP::JSON::set_key( \%g, 'id',       $doc->field('Plan ID') // '' );
            AAPP::JSON::set_key( \%g, 'title',    $doc->title_name() // '' );
            AAPP::JSON::set_key( \%g, 'status',   AAPP::Runner::Group::status_name( $doc->field('Status') ) );
            AAPP::JSON::set_key( \%g, 'landing',  AAPP::State::group_landing($pf) );
            AAPP::JSON::set_key( \%g, 'location', $dir =~ s{/plans\z}{}r );
            AAPP::JSON::set_key( \%g, 'release',  $dir =~ m{^release/([^/]+)/plans\z} ? $1 : '' );
            AAPP::JSON::set_key( \%g, 'done',     scalar( grep { $_->{status_name} eq 'Done' } @board ) );
            AAPP::JSON::set_key( \%g, 'total',    scalar(@board) );
            push @groups, \%g;
        }
    }
    if ( !$AAPP::Runner::global_json ) {
        foreach my $g (@groups) {
            printf( "%-6s %-15s %-7s %s/%s  %s%s\n", $g->{id}, $g->{status}, $g->{landing}, $g->{done}, $g->{total}, $g->{title}, $g->{release} ne '' ? " [$g->{release}]" : $g->{location} ne 'current' ? " [$g->{location}]" : '' );
        }
    }
    my %data;
    AAPP::JSON::set_key( \%data, 'groups', \@groups );
    return AAPP::Runner::Group::result( @groups ? '' : 'No group plans found.', \%data );
}

1;
