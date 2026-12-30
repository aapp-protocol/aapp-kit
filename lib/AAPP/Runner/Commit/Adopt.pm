package AAPP::Runner::Commit::Adopt;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Amend          ();
use AAPP::CommitRecord   ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Doc::Head ();
use AAPP::Git            ();
use AAPP::Git::History   ();
use AAPP::Git::Refs      ();
use AAPP::Implemented    ();
use AAPP::Plan           ();
use AAPP::Runner         ();
use AAPP::Runner::Commit ();
use AAPP::State          ();
use AAPP::Util           ();

# 'adopt <sha> [ <sha> ]... [ plan <id> ]'
our %SPEC = (
    verb     => 'commit adopt',
    targets  => [ { name => 'sha', count => 'one-plus' } ],
    keywords => { plan => 'optional' },
    texts    => 0,
);

# Usage     : if ( AAPP::Runner::Commit::Adopt->stream() ) { ... }
# Purpose   : Declares the run a stream, as the commit noun.
# Returns   : 1
sub stream { return 1; }

# Usage     : AAPP::Runner::Commit::Adopt->run( <sha> [ <sha> ]... [ plan <id> ] )
# Purpose   : 'aapp commit adopt': checks the commits that have no record against the plan's Target Files
#             and records them (AAPP::CommitRecord), then lists commits made without the helper in the
#             plan's '* **Commits:**'. With 'plan' the check and the record only, for any plan.
# Returns   : The result: plan_id, commits; a refusal for an unknown, unreachable or refused commit.
sub run
{
    my ( $class, @args ) = @_;
    my ( $a_rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $a_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    if ( defined $parsed->{keywords}{plan} ) {
        return _for_plan( $parsed->{keywords}{plan}, $parsed->{targets}[0] );
    }
    my ( $rc, $c ) = AAPP::Runner::Commit::begin( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return $c;
    }
    my ( $i_rc, $why ) = AAPP::Runner::Commit::identity($c);
    if ( $i_rc != RETURN_OK ) {
        return AAPP::Runner::Commit::answer( $c, $i_rc, $why );
    }
    my ( $v_rc, @short ) = AAPP::Runner::Commit::verified_shas( $c->{targets}[0] );
    if ( $v_rc != RETURN_OK ) {
        return AAPP::Runner::Commit::answer( $c, RETURN_FAIL, $short[0] );
    }
    my ( $k_rc, $k_why ) = _check_and_record( $c->{pf}, $c->{pid}, @short );
    if ( $k_rc != RETURN_OK ) {
        return AAPP::Runner::Commit::answer( $c, $k_rc, $k_why );
    }
    AAPP::Runner::Commit::warned( $c, 'Adopted commits did not pass through the aapp commit helper; attribution was not completed.' );
    my @have = AAPP::Doc::Head->plan_doc( $c->{pf} )->commits();
    my %had  = map { ( $_ => 1 ) } @have;
    my @new  = grep { !$had{$_} } @short;
    if ( !@new ) {
        AAPP::Runner::Commit::observed( 'adopt', $c, '', '', 0 );
        return AAPP::Runner::Commit::answer( $c, RETURN_OK, "$c->{pid} already records every commit given.", { plan_id => $c->{pid}, commits => \@have } );
    }
    push @have, @new;
    my ( $w_rc, $w_why ) = AAPP::Plan::write_plan_commits( $c->{pf}, @have );
    if ( $w_rc != RETURN_OK ) {
        return AAPP::Runner::Commit::answer( $c, $w_rc, $w_why );
    }
    my ( $p_rc, $p_why, $change ) = AAPP::Runner::Commit::record_plan( $c, 'plan(record): adopt ' . scalar(@new) . " commit(s) for $c->{pid}" );
    if ( $p_rc != RETURN_OK ) {
        return AAPP::Runner::Commit::answer( $c, $p_rc, "Failed to commit the plan record in the .plans worktree.\n   $p_why" );
    }
    AAPP::Runner::Commit::observed( 'adopt', $c, '', '', 0 );
    return AAPP::Runner::Commit::answer( $c, RETURN_OK, AAPP::Implemented::note( 'Adopted ' . join( ', ', @new ) . " into $c->{pid}.", $change ), { plan_id => $c->{pid}, commits => \@have } );
}

# Usage     : return _for_plan('P-12', \@shas)
# Purpose   : 'adopt … plan <id>': the check and the record for a plan in current/ or archived, whatever
#             its status and wherever it is bound; its file stays as it is.
# Returns   : The result: plan_id, commits (the ones given); a refusal.
sub _for_plan
{
    my ( $query, $given ) = @_;
    my ( $rc, $pf ) = AAPP::Plan::plan_file( $query, 'commit adopt' );
    if ( $rc != RETURN_OK ) {
        my $archived = AAPP::Plan::archived_file($query);
        if ( !defined $archived ) {
            return AAPP::Runner::refusal( $pf, $rc );
        }
        $pf = $archived;
    }
    my ( $v_rc, @short ) = AAPP::Runner::Commit::verified_shas($given);
    if ( $v_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $short[0] );
    }
    my $pid = AAPP::Plan::id_of($pf);
    my ( $k_rc, $k_why, $n ) = _check_and_record( $pf, $pid, @short );
    if ( $k_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $k_why, $k_rc );
    }
    my $said = $n ? 'Checked and recorded ' . join( ', ', @short ) . " for $pid." : 'Nothing to check: no commit given lacks a record.';
    return { rc => RETURN_OK, message => $said, data => { plan_id => $pid, commits => \@short } };
}

# Usage     : my ( $rc, $why, $count ) = _check_and_record($plan_file, 'P-12', @shas)
# Purpose   : Checks every commit without a record against the plan's Target Files, as pre-commit decides,
#             and records them once all pass.
# Returns   : (RETURN_OK, '', how many were recorded); (RETURN_FAIL, message naming the files), nothing recorded.
sub _check_and_record
{
    my ( $pf, $pid, @shas ) = @_;
    my @unchecked = AAPP::CommitRecord::missing(@shas);
    return ( RETURN_OK, '', 0 ) if !@unchecked;
    require AAPP::Hooks::PreCommit;
    my @bounds = _bounds($pf);
    my @refused;
    foreach my $sha (@unchecked) {
        my ( $rc, $paths ) = AAPP::Git::History::own_paths($sha);
        if ( $rc != RETURN_OK ) {
            return ( RETURN_FAIL, "Cannot read the files of $sha: " . AAPP::Git::last_error() );
        }
        my %allowed;
        foreach my $bound (@bounds) {
            my $decisions = AAPP::Hooks::PreCommit::decide_boundary( $bound->{text}, $paths, { granted => $bound->{granted} } );
            $allowed{ $_->{path} } = 1 foreach grep { $_->{decision} eq 'allow' } @{$decisions};
        }
        my ( undef, $short ) = AAPP::Git::Refs::short($sha);
        push @refused, map {"     $short: $_"} grep { !$allowed{$_} } @{$paths};
    }
    if (@refused) {
        return ( RETURN_FAIL, join( "\n", "Outside the Target Files of $pid; nothing is recorded:", @refused,
                "   Take the change out of the commit, or have the file approved: aapp amend request $pid file <path> \"<reason>\"." ) );
    }
    my ( $r_rc, $r_why ) = AAPP::CommitRecord::add(@unchecked);
    return ( $r_rc, $r_why, scalar(@unchecked) );
}

# Usage     : my @bounds = _bounds($plan_file)
# Purpose   : The plans whose Target Files decide: the plan itself; of a group, all its members, in
#             current/ or archived, any of which may allow a file. The first allows only the paths every
#             plan may write.
# Returns   : List of { text, granted }; dies when a plan cannot be read.
sub _bounds
{
    my ($pf) = @_;
    my $doc   = AAPP::Doc::Head->plan_doc($pf);
    my @files = ($pf);
    if ( ( $doc->type() // '' ) eq 'group' ) {
        @files = grep {defined} map { AAPP::Plan::member_file($_) // AAPP::Plan::archived_file($_) } $doc->header_members();
    }
    my @bounds = ( { text => '', granted => [] } );
    foreach my $file (@files) {
        my $text = AAPP::Plan::snapshot($file) // die "System: cannot read $file: $!\n";
        utf8::decode($text);
        push @bounds, { text => $text, granted => [ AAPP::Amend::granted_paths( AAPP::Doc::Head->plan_doc($file) ) ] };
    }
    return @bounds;
}

1;
