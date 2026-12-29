package AAPP::Runner::Group::Refresh;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::CommitEngine ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL);
use AAPP::Amend ();
use AAPP::Doc::Head ();
use AAPP::Doc::Ledger ();
use AAPP::Git::Index ();
use AAPP::GroupDocs ();
use AAPP::Logger ();
use AAPP::JSON ();
use AAPP::Paths ();
use AAPP::Plan ();
use AAPP::Runner ();
use AAPP::Runner::Group ();
use AAPP::State ();
use AAPP::Util ();

# 'refresh <gid>'
our %SPEC = (
    verb    => 'group refresh',
    targets => [$AAPP::Runner::Group::GROUP_ID],
    texts   => 0,
);

# Usage     : my @keys = AAPP::Runner::Group::Refresh->payload_keys()
# Purpose   : The result fields post-group and the group log event carry for 'refresh'.
# Returns   : The keys, in their order.
sub payload_keys
{
    return qw(group commit);
}

# Usage     : AAPP::Runner::Group::Refresh->run($gid)
# Purpose   : 'aapp group refresh': brings the sections and removals of a group in development that its
#             files changed since up to date, under the group's ledger lock: merged, or left in the plan
#             for the person, uncommitted; once all are settled, one plans commit closes the refresh lines.
# Returns   : The result: group, refreshed, closed, commit; a refusal, with the waiting entries as data
#             when there are any.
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
    my $gid = AAPP::Plan::id_of($gf);
    if ( !$gdoc->in_flight() ) {
        my $status = AAPP::Runner::Group::status_name( $gdoc->header('Status') );
        return AAPP::Runner::refusal( "$gid is $status; only a group in development is refreshed.\n"
                . "   Before its start, update the section, delete its base line and run 'aapp plan commit $gid \"<what changed>\"'"
                . ( $status eq 'Frozen' ? ', its status back to 📝 Refining first.' : '.' ) );
    }
    my ( $o_rc, $o_why ) = AAPP::Plan::owner_check( $gf, $gid );
    if ( $o_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($o_why);
    }
    my $lock = AAPP::Plan::ledger_lock($gf);
    my ( $l_rc, $l_why ) = AAPP::Paths::lock_acquire( $lock, undef, "${gid}'s amendments" );
    if ( $l_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($l_why);
    }
    my $result = _refresh( $gf, $gid );
    AAPP::Paths::lock_release($lock);
    return $result;
}

# Usage     : return _refresh($group_file, 'P-9')
# Purpose   : The refresh itself, the lock held: the stale entries are those of the committed plan, read
#             and settled in the plan on disk (AAPP::GroupDocs::group_docs_refresh).
# Returns   : The result, or a refusal.
sub _refresh
{
    my ( $gf, $gid ) = @_;
    my $name = File::Basename::basename($gf);
    my ( $c_rc, $committed ) = AAPP::Plan::committed_plan($gf);
    return AAPP::Runner::refusal($committed) if $c_rc != RETURN_OK;
    my $sources = AAPP::Plan::group_docs_sources($gf);
    foreach my $file ( sort keys %{$sources} ) {
        next if $sources->{$file}{commit} ne '';
        return AAPP::Runner::refusal("$gid: $file cannot be read: its branch '$sources->{$file}{branch}' is not found.");
    }
    my $before = AAPP::Plan::snapshot($gf) // return AAPP::Runner::refusal("Cannot read $name.");
    my ( $rc, $done, $left );
    my ( $w_rc, $w_why ) = AAPP::Plan::plan_edit(
        $gf,
        sub {
            my ($doc) = @_;
            my $text = $doc->text();
            ( $rc, $done ) = AAPP::GroupDocs::group_docs_refresh( $committed, $doc, $sources, \&AAPP::Plan::group_docs_text );
            return 0 if $rc != RETURN_OK;
            $left = { map { ( "$_->{file}\0$_->{heading}" => 1 ) } AAPP::GroupDocs::stale_sections( $doc, $sources ) };
            return $doc->text() ne $text;
        }
    );
    return AAPP::Runner::refusal($w_why) if $w_rc != RETURN_OK;
    return AAPP::Runner::refusal( $done, $rc ) if $rc != RETURN_OK;
    if ( @{ $done->{waiting} } ) {
        # The merged texts are the person's to settle: the lease goes, or the exit would take them back.
        AAPP::Lease::lease_release($gf);
        my %data;
        AAPP::JSON::set_key( \%data, 'group', $gid );
        AAPP::JSON::set_key( \%data, 'waiting', _entries( @{ $done->{waiting} } ) );
        my $message = join( "\n", "$gid: these sections wait for you; nothing is committed:", ( map {"   $_->{text}"} @{ $done->{waiting} } ), "   Settle them in .plans/current/$name, then run 'aapp group refresh $gid' again." );
        return { rc => RETURN_FAIL, message => $message, data => \%data };
    }
    my @open = grep { $_->{open} } AAPP::Amend::refreshes( AAPP::Doc::Head->plan_doc($gf) );
    return _commit( $gf, $gid, $before, $sources, $done->{settled}, \@open, [ grep { !$left->{"$_->{file}\0$_->{heading}"} } @open ] );
}

# Usage     : return _commit($group_file, $gid, $snapshot, \%sources, \@settled, \@open, \@close)
# Purpose   : Every stale entry settled: a Decisions line for each changed one, the refresh lines closed,
#             and the one plans commit. A step that fails puts the group plan back as it was.
# Returns   : The result, or a refusal.
sub _commit
{
    my ( $gf, $gid, $before, $sources, $settled, $open, $close ) = @_;
    my $name  = File::Basename::basename($gf);
    my $plans = AAPP::State::plans_root();
    my ( $rc, $why ) = ( RETURN_OK, '' );
    foreach my $s ( grep { $_->{changed} } @{$settled} ) {
        my $src    = $sources->{ $s->{file} };
        my ($u)    = grep { $_->{file} eq $s->{file} && $_->{heading} eq $s->{heading} } @{$open};
        my $dir    = $s->{file} eq 'ARCHITECTURE.md' ? undef : AAPP::Paths::resolve()->{primary_root} . '/.agents';
        my $reason = $u ? "refreshed: $u->{change} by $u->{by}" : "refreshed from $src->{branch} (`" . ( AAPP::Plan::short_sha( $src->{commit}, $dir ) // $src->{commit} ) . '`)';
        my $line   = AAPP::Doc::Ledger::decision_render(
            { k => AAPP::Plan::ledger_next( $gf, 'D' ), date => AAPP::Plan::today(), heading => $s->{heading} =~ s/\A#+\s*//r, r => '', reason => $reason } );
        ( $rc, $why ) = AAPP::Plan::ledger_append( $gf, 'decisions', $line );
        last if $rc != RETURN_OK;
    }
    ( $rc, $why ) = AAPP::Plan::refresh_close( $gf, map { $_->{n} } @{$close} ) if $rc == RETURN_OK;
    my $changed;
    ( undef, $changed ) = AAPP::Git::Index::has_changes( { dir => $plans, paths => ["current/$name"] } ) if $rc == RETURN_OK;
    my %data;
    AAPP::JSON::set_key( \%data, 'group',     $gid );
    AAPP::JSON::set_key( \%data, 'refreshed', _entries( @{$settled} ) );
    AAPP::JSON::set_key( \%data, 'closed',    [ map {"U$_->{n}"} @{$close} ] );
    AAPP::JSON::set_key( \%data, 'commit',    '' );
    if ( $rc == RETURN_OK && !$changed ) {
        return AAPP::Runner::Group::result( "$gid: nothing to refresh.", \%data );
    }
    my $count = scalar( @{$settled} );
    my $what  = "$count section" . ( $count == 1 ? '' : 's' ) . ( @{$close} ? ', ' . scalar( @{$close} ) . ' line' . ( @{$close} == 1 ? '' : 's' ) . ' closed' : '' );
    ( $rc, $why ) = AAPP::CommitEngine::plans_commit( "group(refresh): $gid $what", { approved => 1 }, "current/$name" ) if $rc == RETURN_OK;
    if ( $rc != RETURN_OK ) {
        my ( $unstaged, $u_why ) = AAPP::CommitEngine::plans_unstage( ["current/$name"] );
        AAPP::Logger::print_msg( RETURN_WARN, "Could not unstage current/$name: $u_why", 1 ) if $unstaged != RETURN_OK;
        my ( $r_rc, $r_why ) = AAPP::Plan::plan_rollback( $gf, $before );
        return AAPP::Runner::refusal( "Could not commit the refresh of $gid; nothing committed" . ( $r_rc == RETURN_OK ? ", $name as it was" : ". $r_why" ) . ".\n   $why" );
    }
    my $sha = AAPP::Plan::short_sha( 'HEAD', $plans ) // '';
    AAPP::JSON::set_key( \%data, 'commit', $sha );
    return AAPP::Runner::Group::result( "$gid refreshed ($sha): $what.", \%data );
}

# Usage     : my $list = _entries(@settled)
# Purpose   : Entries as the JSON document gives them.
# Returns   : Array ref of { file, heading }.
sub _entries
{
    my (@entries) = @_;
    my @list;
    foreach my $e (@entries) {
        my %row;
        AAPP::JSON::set_key( \%row, $_, $e->{$_} ) for qw(file heading);
        push @list, \%row;
    }
    return \@list;
}

1;
