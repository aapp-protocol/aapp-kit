package AAPP::Runner::Group::Add;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Doc::Head ();
use AAPP::Implemented ();
use AAPP::JSON ();
use AAPP::Plan ();
use AAPP::Runner ();
use AAPP::Runner::Group ();
use AAPP::State ();
use AAPP::Util ();

# 'add <gid> <pid> ( top | last | before <id> | after <id> ) "<text>"'
our %SPEC = (
    verb     => 'group add',
    targets  => [ $AAPP::Runner::Group::GROUP_ID, { name => 'pid', count => 'one', check => sub { return defined AAPP::Util::plan_number( $_[0] ) ? 1 : 0 } } ],
    keywords => { before => 'optional', after => 'optional' },
    tokens   => [qw(top last)],
    texts    => 1,
);

# Usage     : my @keys = AAPP::Runner::Group::Add->payload_keys()
# Purpose   : The result fields post-group and the group log event carry for 'add'.
# Returns   : The keys, in their order.
sub payload_keys
{
    return qw(group plan_id position r_num text);
}

# Usage     : AAPP::Runner::Group::Add->run($gid, $pid, $position..., $text)
# Purpose   : An existing plan not started joins the group at a position of '## 3. Members & Order', the
#             text its description; its Group field, the group's Members field and §3 change in one commit
#             (leaving the group it was in). Into a group in development under 'strict' governance the
#             group's ledger records it.
# Returns   : The result: group, plan_id, position, r_num, text and the new order; a refusal before any
#             write on error; already a member: nothing changes.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $where, $anchor, $why ) = position( $parsed->{keywords}, $parsed->{tokens} );
    if ( !defined $where ) {
        return AAPP::Runner::refusal("$why; see 'aapp help group'");
    }
    my $text = $parsed->{texts}[0];
    my ( $d_rc, $d_why ) = AAPP::Plan::member_desc_check($text);
    if ( $d_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($d_why);
    }
    my ( $g_rc, $gf, $gdoc ) = AAPP::Runner::Group::group_doc( $parsed->{targets}[0] );
    if ( $g_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $gf, $g_rc );
    }
    my $gid = AAPP::Plan::id_of($gf);
    my $pid = 'P-' . AAPP::Util::plan_number( $parsed->{targets}[1] );
    my $pf  = AAPP::Plan::member_file($pid);
    if ( !defined $pf ) {
        return AAPP::Runner::refusal("No plan $pid in .plans/current/; draft it first ('aapp draft <slug>').");
    }
    my $pdoc = AAPP::Doc::Head->plan_doc($pf);
    if ( ( $pdoc->type() // '' ) eq 'group' ) {
        return AAPP::Runner::refusal("$pid is a group plan; groups do not nest.");
    }
    if ( $pdoc->in_flight() ) {
        return AAPP::Runner::refusal("$pid is already started; its group can no longer change.");
    }
    my $cur = $pdoc->header('Group') // '';
    if ( $cur eq $gid && grep { $_->{id} eq $pid } $gdoc->members_order() ) {
        return AAPP::Runner::Group::result( "$pid is already in $gid; nothing changed.", fields( $gid, $pid, '', '', $text, $gdoc ) );
    }
    my $file = File::Basename::basename($pf);
    my ( $p_rc, $p_why ) = $gdoc->add_member( $pid, $file, $where, $anchor, $text );
    if ( $p_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($p_why);
    }
    my $shown = join( ' ', grep { defined } $where, $anchor );
    my %edit  = ( kind => 'group', sub => 'add', pid => $pid, args => [ 'add', $gid, $shown ] );
    my ( $e_rc, $e_why ) = AAPP::Plan::edit_event( 'pre-refine', \%edit );
    if ( $e_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($e_why);
    }
    my ( $r_rc, $n ) = AAPP::Plan::member_record( $gf, $pid, AAPP::Plan::title_of($pf), $text );
    if ( $r_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($n);
    }
    @edit{qw(r_num why)} = ( $n, $text );
    my @paths = ( "current/$file", 'current/' . File::Basename::basename($gf) );
    my $old;
    if ( $cur ne '' && $cur ne 'none' && $cur ne $gid ) {
        $old = AAPP::Plan::member_file($cur);
        if ( defined $old ) {
            my ( $s_rc, $s_why ) = AAPP::Plan::set_member( $old, $pid, 'remove' );
            return AAPP::Runner::refusal("$s_why\n$cur could not be updated.") if $s_rc != RETURN_OK;
            push @paths, 'current/' . File::Basename::basename($old);
        }
    }
    my ( $f_rc, $f_why ) = AAPP::Plan::write_plan_field( $pf, 'Group', $gid );
    if ( $f_rc != RETURN_OK ) {
        return AAPP::Runner::refusal("$f_why\n$pid could not be written.");
    }
    my $doc_after;
    my ( $w_rc, $w_why ) = AAPP::Plan::plan_edit(
        $gf,
        sub {
            my ($doc) = @_;
            my ($ok) = $doc->add_member( $pid, $file, $where, $anchor, $text );
            $doc_after = $doc;
            return $ok == RETURN_OK ? 1 : 0;
        }
    );
    if ( $w_rc != RETURN_OK ) {
        return AAPP::Runner::refusal("$w_why\n$gid could not be written.");
    }
    my @changes = grep {defined} map { AAPP::Implemented::implemented_sync( $_, 'group add' ) } grep {defined} $gf, $old;
    my ( $c_rc, $c_why ) = AAPP::Plan::edit_commit( "group(add): $pid to $gid", \%edit, @paths );
    if ( $c_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($c_why);
    }
    my $message = "$pid added to $gid ($shown).";
    foreach my $change (@changes) {
        AAPP::Implemented::dispatch($change);
        $message = AAPP::Implemented::note( $message, $change );
    }
    return AAPP::Runner::Group::result( $message, fields( $gid, $pid, $shown, defined $n ? "R$n" : '', $text, $doc_after // $gdoc ) );
}

# Usage     : my ($where, $anchor, $why) = position(\%keywords, \%tokens)
# Purpose   : The one position given: 'top', 'last', 'before <id>' or 'after <id>' (the id normalised to P-<n>).
# Returns   : ($where, $anchor), or (undef, undef, $why) when none or more than one is given.
sub position
{
    my ( $keywords, $tokens ) = @_;
    my @given = ( ( map { [ $_, undef ] } grep { $tokens->{$_} } qw(top last) ), ( map { [ $_, $keywords->{$_} ] } grep { defined $keywords->{$_} } qw(before after) ) );
    if ( @given != 1 ) {
        return ( undef, undef, 'Give one position: top, last, before <id> or after <id>' );
    }
    my ( $where, $anchor ) = @{ $given[0] };
    if ( defined $anchor ) {
        my $num = AAPP::Util::plan_number($anchor);
        return ( undef, undef, "'$where' takes a plan id, not '$anchor'" ) if !defined $num;
        $anchor = "P-$num";
    }
    return ( $where, $anchor );
}

# Usage     : my $data = fields($gid, $pid, $position, $r_num, $text, $group_doc)
# Purpose   : The result of a membership change: the payload fields, then the group's §3 order.
# Returns   : An ordered hash.
sub fields
{
    my ( $gid, $pid, $position, $r_num, $text, $doc ) = @_;
    my %data;
    AAPP::JSON::set_key( \%data, 'group',    $gid );
    AAPP::JSON::set_key( \%data, 'plan_id',  $pid );
    AAPP::JSON::set_key( \%data, 'position', $position );
    AAPP::JSON::set_key( \%data, 'r_num',    $r_num );
    AAPP::JSON::set_key( \%data, 'text',     $text );
    AAPP::JSON::set_key( \%data, 'order',    [ map { $_->{id} } $doc->members_order() ] );
    return \%data;
}

1;
