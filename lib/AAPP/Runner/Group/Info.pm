package AAPP::Runner::Group::Info;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::JSON ();
use AAPP::Runner ();
use AAPP::Runner::Group ();
use AAPP::State ();
use AAPP::Util ();

# 'info <gid> [ verbose ]'
our %SPEC = (
    verb    => 'group info',
    targets => [$AAPP::Runner::Group::GROUP_ID],
    tokens  => ['verbose'],
    texts   => 0,
);

# Usage     : AAPP::Runner::Group::Info->run($gid [, 'verbose'])
# Purpose   : The Member Execution Pipeline board: the group's header, its progress, a row per member in
#             §3 order (status read by name, tail), the next member; 'verbose' adds each description.
# Returns   : The result: group, title, status, feature_branch, landing, landing_branch, done, total,
#             members, next; a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $g_rc, $file, $doc ) = AAPP::Runner::Group::group_doc( $parsed->{targets}[0] );
    if ( $g_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($file);
    }
    my @board = AAPP::Runner::Group::member_board($doc);
    my $done  = grep { $_->{status_name} eq 'Done' } @board;
    my $next  = AAPP::Runner::Group::next_member(@board);
    my $id    = $doc->header('Plan ID') // '';
    my %data;
    AAPP::JSON::set_key( \%data, 'group',          $id );
    AAPP::JSON::set_key( \%data, 'title',          $doc->title_name() // '' );
    AAPP::JSON::set_key( \%data, 'status',         $doc->header('Status') // '' );
    AAPP::JSON::set_key( \%data, 'feature_branch', $doc->header('Feature Branch') // 'none' );
    AAPP::JSON::set_key( \%data, 'landing',        AAPP::State::group_landing($file) );
    AAPP::JSON::set_key( \%data, 'landing_branch', AAPP::State::group_branch($file) // 'none' );
    AAPP::JSON::set_key( \%data, 'done',           $done );
    AAPP::JSON::set_key( \%data, 'total',          scalar(@board) );
    AAPP::JSON::set_key( \%data, 'members',        [ map { row_data($_) } @board ] );
    AAPP::JSON::set_key( \%data, 'next',           $next ? $next->{id} : '' );
    return { %{ AAPP::Runner::Group::result( '', \%data ) }, view => [ board_view( \%data, \@board, $next, $parsed->{tokens}{verbose} ) ] };
}

# Usage     : my $row = row_data(\%row)
# Purpose   : A board row as the result gives it, in a fixed key order.
# Returns   : An ordered hash.
sub row_data
{
    my ($row) = @_;
    my %out;
    foreach my $key (qw(order id number slug title status location description tail)) {
        AAPP::JSON::set_key( \%out, $key, $key eq 'status' ? $row->{status_name} : $row->{$key} );
    }
    return \%out;
}

# Usage     : my @view = board_view(\%data, \@board, $next, $verbose)
# Purpose   : The board as text: the group line, its branch and progress, a row per member, the next one.
# Returns   : The lines.
sub board_view
{
    my ( $data, $board, $next, $verbose ) = @_;
    my $total = $data->{total};
    my $pct   = $total ? int( 100 * $data->{done} / $total + 0.5 ) : 0;
    my ( $width, $slugs ) = ( 0, 0 );
    foreach my $row ( @{$board} ) {
        $width = length( $row->{status_name} ) if length( $row->{status_name} ) > $width;
        $slugs = length( $row->{slug} )        if length( $row->{slug} ) > $slugs;
    }
    my @view = (
        "🧩 Group $data->{group}: $data->{title}  ($data->{status})",
        "   Landing: $data->{landing}, on $data->{landing_branch}",
        "   Progress: $data->{done}/$total members completed ($pct%)", '',
    );
    foreach my $row ( @{$board} ) {
        my $glyph = substr( $row->{status}, 0, length( $row->{status} ) - length( $row->{status_name} ) ) =~ s/\s+\z//r;
        push @view, sprintf( "  %2d. %s %-6s %-*s  %-*s  %s", $row->{order}, $glyph eq '' ? '•' : $glyph, $row->{id}, $width, $row->{status_name}, $slugs, $row->{slug}, $row->{tail} );
        push @view, "        $row->{description}" if $verbose && $row->{description} ne '';
    }
    push @view, '', $next ? "➡️  Next in pipeline: $next->{id} ($next->{slug})" : '➡️  Next in pipeline: none left';
    return @view;
}

1;
