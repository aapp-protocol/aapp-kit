package AAPP::Runner::Commit::Request;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd        ();
use File::Spec ();
use AAPP::Amend       ();
use AAPP::Attribution ();
use AAPP::CommitEngine ();
use AAPP::Config      ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR);
use AAPP::Doc::Head      ();
use AAPP::Doc::Ledger    ();
use AAPP::Implemented    ();
use AAPP::Logger         ();
use AAPP::MiniPlan       ();
use AAPP::Paths          ();
use AAPP::Plan           ();
use AAPP::Runner::Commit ();
use AAPP::State          ();
use AAPP::Git::History   ();
use AAPP::Git::Index     ();
use AAPP::Git::Refs      ();

# 'request <n> [ note "<text>" ] [ agent <A> vendor <V> model <M> ] "<msg>"'
our %SPEC = (
    verb     => 'commit request',
    targets  => [ { name => 'n', count => 'one', check => sub { return defined $_[0] && $_[0] =~ /^[0-9]+$/ ? 1 : 0 } } ],
    keywords => { note => 'optional', %AAPP::Runner::Commit::IDENTITY },
    texts    => 1,
);

# Usage     : if ( AAPP::Runner::Commit::Request->stream() ) { ... }
# Purpose   : Declares the run a stream, as the commit noun.
# Returns   : 1
sub stream { return 1; }

# Usage     : AAPP::Runner::Commit::Request->run( <n>, [ note "<text>" ], [ agent <A> vendor <V> model <M> ], "<msg>" )
# Purpose   : 'aapp commit request': the one commit of approved ledger line <n> by its requester (P-130).
#             'with done': on the requester's branch, R<n> committed, landing with its done. In R<n>'s
#             amendment mini plan ('land-now') or a correction C<n>'s (P-208), it lands at once.
# Returns   : The result: plan_id, sha, branch, record, landed_on; a refusal.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $c ) = AAPP::Runner::Commit::begin( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return $c;
    }
    $c->{amendment} = $c->{targets}[0];
    my $m = AAPP::MiniPlan::of_name( $c->{pf} );
    if ( defined $m && $m->{type} eq 'amendment' ) {
        return land_now( $c, $m );
    }
    return with_done($c);
}

# Usage     : my $answer = fail(\%c, $message [, $rc])
# Purpose   : A refusal of this form.
# Returns   : The result.
sub fail
{
    my ( $c, $message, $rc ) = @_;
    return AAPP::Runner::Commit::answer( $c, $rc // RETURN_FAIL, $message );
}

# Usage     : my $answer = with_done(\%c)
# Purpose   : R<n>'s commit on the requester's branch, R<n> marked committed; it lands with the
#             requester's done, which finds it by its trailer.
# Returns   : The result.
sub with_done
{
    my ($c) = @_;
    my $lf = AAPP::Amend::ledger_file( AAPP::Doc::Head->plan_doc( $c->{pf} ) );
    if ( defined $lf && $lf ne $c->{pf} ) {
        my ( $u_rc, $u_why ) = AAPP::Plan::refuse_uncommitted( $lf, 'Commit' );
        return fail( $c, $u_why ) if $u_rc != RETURN_OK;
    }
    my ( $r_rc, $r ) = request_of( $c, $lf );
    return fail( $c, $r ) if $r_rc != RETURN_OK;
    if ( $r->{requester} ne $c->{pid} ) {
        return fail( $c, "R$r->{n} was requested by $r->{requester}; only its requester makes its commit." );
    }
    if ( $r->{land_now} ) {
        my $mm = AAPP::MiniPlan::amendment( AAPP::Plan::id_of($lf), $r->{n} );
        return fail( $c, "R$r->{n} lands now: make it in $mm->{wt_rel} and commit there." );
    }
    my ( $s_rc, $s_why ) = staged_only( $r, 1 );
    return fail( $c, $s_why ) if $s_rc != RETURN_OK;
    my ( $c_rc, $written ) = AAPP::Runner::Commit::changelog_sync( $c->{pf}, $c->{pid} );
    return fail( $c, $written ) if $c_rc != RETURN_OK;
    my ( $a_rc, $sha ) = amendment_commit( $c, "R$r->{n}" );
    return fail( $c, $sha, $a_rc ) if $a_rc != RETURN_OK;
    my $rel = File::Spec->abs2rel( $lf, AAPP::State::plans_root() );
    my ( $p_rc, $p_why ) = AAPP::Plan::request_set_state( $lf, $r->{n}, 'committed' );
    ( $p_rc, $p_why ) = AAPP::CommitEngine::plans_commit( "plan(record): R$r->{n} committed for $c->{pid}", $rel ) if $p_rc == RETURN_OK;
    if ( $p_rc != RETURN_OK ) {
        return fail( $c, ( $p_why ne '' ? "$p_why\n   " : '' ) . "R$r->{n}'s commit $sha is made, but the request was not marked; its 'done' still finds it by the trailer.", RETURN_ERROR );
    }
    my $branch = AAPP::Runner::Commit::branch_name();
    AAPP::Runner::Commit::observed( 'amendment', $c, $sha, $branch, $written, owner => $r->{requester} );
    return AAPP::Runner::Commit::answer( $c, RETURN_OK, "R$r->{n} committed ($sha) on $branch; $c->{pid}'s 'done' records it in its plan.",
        { plan_id => $c->{pid}, sha => $sha, branch => $branch, record => "R$r->{n}", landed_on => '' } );
}

# Usage     : my ($rc, $r_or_message) = request_of(\%c, $ledger_file)
# Purpose   : Request R<n> of the ledger, approved and naming a file.
# Returns   : (RETURN_OK, the request as AAPP::Amend::parse_request), or (RETURN_FAIL, $message).
sub request_of
{
    my ( $c, $lf ) = @_;
    my ($r) = defined $lf ? grep { $_->{n} == $c->{amendment} } AAPP::Amend::requests( AAPP::Doc::Head->plan_doc($lf) ) : ();
    if ( !defined $r ) {
        return ( RETURN_FAIL, ( defined $lf ? AAPP::Plan::id_of($lf) : $c->{pid} ) . " has no request R$c->{amendment}." );
    }
    if ( $r->{path} eq '' ) {
        return ( RETURN_FAIL, "R$r->{n} names no file; a correction of the group's text is applied with 'decision'." );
    }
    if ( $r->{state} =~ /^(?:committed|landed|closed)\b/ ) {
        return ( RETURN_FAIL, "R$r->{n} already has its commit ($r->{state}); a further change to `$r->{path}` is a new request." );
    }
    if ( $r->{state} !~ /^approved\b/ ) {
        return ( RETURN_FAIL, "R$r->{n} is not approved ($r->{state})." );
    }
    return ( RETURN_OK, $r );
}

# Usage     : my ($rc, $why) = staged_only($r, $changelog_too)
# Purpose   : R<n>'s commit holds its file only (and CHANGELOG.md when the requester owns it).
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub staged_only
{
    my ( $r, $changelog_too ) = @_;
    if ( !( AAPP::Git::Index::has_staged( { paths => [ $r->{path} ] } ) )[1] ) {
        return ( RETURN_FAIL, "Stage R$r->{n}'s file first: git add $r->{path}" );
    }
    my ( undef, $staged ) = AAPP::Git::Index::staged_paths();
    my @extra = grep { $_ ne $r->{path} && !( $changelog_too && $_ eq 'CHANGELOG.md' ) } @{$staged};
    return @extra ? ( RETURN_FAIL, "R$r->{n}'s commit holds `$r->{path}` only; also staged: @extra" ) : ( RETURN_OK, '' );
}

# Usage     : my ($rc, $sha_or_message) = amendment_commit(\%c, 'R5' | 'C1')
# Purpose   : The git commit of a ledger line, a request or a correction: the message decorated, an
#             'Amendment: <record>' trailer, the note.
# Returns   : (RETURN_OK, the short sha), or (RETURN_FAIL or RETURN_ERROR, $message).
sub amendment_commit
{
    my ( $c, $record ) = @_;
    my ( $i_rc, $i_why ) = AAPP::Runner::Commit::identity($c);
    return ( $i_rc, $i_why ) if $i_rc != RETURN_OK;
    my $tmp = AAPP::Runner::Commit::message_file( $c->{msg} );
    my ( $d_rc, $d_why ) = AAPP::Attribution::attribution_decorate( $tmp, $c->{identity} );
    if ( $d_rc != RETURN_OK ) {
        unlink($tmp);
        return ( $d_rc, $d_why );
    }
    if ( add_trailer( $tmp, "Amendment: $record" ) != RETURN_OK ) {
        unlink($tmp);
        return ( RETURN_FAIL, 'Could not write the Amendment trailer into the commit message.' );
    }
    my ( $ok, $sha ) = AAPP::Git::Index::commit( AAPP::Runner::Commit::read_text($tmp), { show => 1, short => 1, env => { AAPP_COMMIT_HELPER => 1, AAPP_AMENDMENT => $record } } );
    unlink($tmp);
    if ( $ok != RETURN_OK ) {
        return ( RETURN_ERROR, "$record\'s commit was not made; git and its hooks said why above." );
    }
    my ( $n_rc, $n_why ) = AAPP::Runner::Commit::attach_note( $c, $sha );
    if ( $n_rc != RETURN_OK ) {
        return ( $n_rc, $n_why );
    }
    return ( RETURN_OK, $sha );
}

# Usage     : my $rc = add_trailer($path, 'Amendment: R12')
# Purpose   : Adds a trailer to the commit message in a file, as git interpret-trailers places it.
# Returns   : RETURN_OK; RETURN_FAIL when git refuses or the file cannot be written.
sub add_trailer
{
    my ( $path, $trailer ) = @_;
    my ( $rc, $text ) = AAPP::Git::History::add_trailers( AAPP::Runner::Commit::read_text($path), [$trailer] );
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    open( my $out, '>:encoding(UTF-8)', $path ) or return RETURN_FAIL;
    print {$out} $text;
    close($out) or return RETURN_FAIL;
    return RETURN_OK;
}

# Usage     : my $answer = land_now(\%c, $m)
# Purpose   : A ledger line made in its amendment mini plan, in one commit: R<n> ('land-now') lands on
#             the ledger plan's parent, a correction C<k> on the development branch (see correction_commit).
# Returns   : The result.
sub land_now
{
    my ( $c, $m ) = @_;
    my ( $owner_key, $series, $n ) = $m->{key} =~ /^(P[0-9]+)-([RC])([0-9]+)\z/;
    if ( !defined $n || $n != $c->{amendment} ) {
        return fail( $c, "This is the mini plan of $m->{label}; commit it with 'aapp commit request " . ( $n // '<n>' ) . " \"<msg>\"'." );
    }
    if ( $series eq 'C' ) {
        return correction_commit( $c, $m, $owner_key =~ s/^P/P-/r, $n );
    }
    my $lf = AAPP::Plan::member_file( $owner_key =~ s/^P/P-/r );
    return fail( $c, "$m->{label}'s ledger is not in current/." ) if !defined $lf;
    my ( $r_rc, $r ) = request_of( $c, $lf );
    return fail( $c, $r ) if $r_rc != RETURN_OK;
    my ( $s_rc, $s_why ) = staged_only( $r, 0 );
    return fail( $c, $s_why ) if $s_rc != RETURN_OK;
    my ( $a_rc, $sha0 ) = amendment_commit( $c, "R$r->{n}" );
    return fail( $c, $sha0, $a_rc ) if $a_rc != RETURN_OK;
    return land_request( $c, $m, $lf, $r, $sha0 );
}

# Usage     : my $answer = land_retry(\%c, $m)
# Purpose   : 'aapp commit amend' in an amendment mini plan whose one commit did not land (a pre-done veto,
#             a moved branch): the staged fix is folded into that commit, its message kept, and the
#             landing runs again, for a correction and for a 'land-now' request alike.
# Returns   : The result, as land_now.
sub land_retry
{
    my ( $c, $m ) = @_;
    my ( $owner_key, $series, $n ) = $m->{key} =~ /^(P[0-9]+)-([RC])([0-9]+)\z/;
    if ( !defined $n ) {
        return fail( $c, "$m->{label} is no amendment of a ledger line." );
    }
    $c->{amendment} = $n;
    my $pid = $owner_key =~ s/^P/P-/r;
    my ( $lf, $line );
    if ( $series eq 'C' ) {
        $lf = AAPP::Plan::archived_file($pid) // return fail( $c, "$pid is no archived plan; $m->{label} has no ledger." );
        ($line) = grep { $_->{n} == $n } AAPP::Amend::corrections( AAPP::Doc::Head->plan_doc($lf) );
        if ( !defined $line || $line->{state} ne 'committed' ) {
            return fail( $c, "C$n has no commit waiting to land (" . ( defined $line ? $line->{state} : 'no such correction' ) . "); make it with 'aapp commit request $n \"<msg>\"'." );
        }
    } else {
        $lf = AAPP::Plan::member_file($pid) // return fail( $c, "$m->{label}'s ledger is not in current/." );
        ($line) = grep { $_->{n} == $n } AAPP::Amend::requests( AAPP::Doc::Head->plan_doc($lf) );
        my $base = AAPP::Doc::Head::base_parse( AAPP::Doc::Head->plan_doc( $c->{pf} )->header('Base') // '' );
        my ( undef, $ahead ) = defined $base && $base->{sha} ne '' ? AAPP::Git::History::log_lines( { range => "$base->{sha}..HEAD", format => '%h' } ) : ( 0, [] );
        if ( !defined $line || $line->{state} !~ /^approved\b/ || !@{ $ahead // [] } ) {
            return fail( $c, "R$n has no commit waiting to land; make it with 'aapp commit request $n \"<msg>\"'." );
        }
    }
    my $record = "$series$n";
    my ( undef, $staged ) = AAPP::Git::Index::staged_paths();
    my %allowed = map { $_ => 1 } ( $series eq 'C' ? ( @{ $line->{files} }, 'CHANGELOG.md' ) : ( $line->{path} ) );
    my @extra = grep { !$allowed{$_} } @{$staged};
    if (@extra) {
        return fail( $c, "$record\'s commit holds " . join( ', ', map {"`$_`"} sort keys %allowed ) . " only; also staged: @extra" );
    }
    my ( undef, $msg ) = AAPP::Git::History::message('HEAD');
    $c->{msg} = ( split( /\n/, $msg // '' ) )[0] // '';
    if ( @{$staged} ) {
        my ($ok) = AAPP::Git::Index::commit( $msg, { amend => 1, short => 1, env => { AAPP_COMMIT_HELPER => 1, AAPP_AMENDMENT => $record } } );
        return fail( $c, "$record\'s fix was not folded in; git and its hooks said why above.", RETURN_ERROR ) if $ok != RETURN_OK;
    }
    my ( undef, $sha0 ) = AAPP::Git::Refs::short('HEAD');
    return $series eq 'C' ? land_correction( $c, $m, $pid, $lf, $line, $sha0 ) : land_request( $c, $m, $lf, $line, $sha0 );
}

# Usage     : my ($rc, $real, $mp) = leave_worktree(\%c, $m, $sha0, 'R5')
# Purpose   : The landing removes the mini plan's worktree, its .plans link with it: the command goes on
#             from the primary checkout, with the plans worktree by its own path.
# Returns   : (RETURN_OK, the plans worktree's real path, the mini plan file there), or (RETURN_FAIL, $message).
sub leave_worktree
{
    my ( $c, $m, $sha0, $record ) = @_;
    my $plans  = AAPP::State::plans_root();
    my $real   = Cwd::abs_path($plans);
    my $mp_rel = File::Spec->abs2rel( $c->{pf}, $plans );
    if ( !defined $real || !chdir( AAPP::Paths::resolve()->{primary_root} ) ) {
        return ( RETURN_FAIL, "Could not leave $m->{wt_rel} for the primary checkout; $record\'s commit $sha0 stays there." );
    }
    return ( RETURN_OK, $real, "$real/$mp_rel" );
}

# Usage     : my ($rc, $sha_or_message) = landed(\%c, $m, $mp, $parent, 'R5: why', $sha0)
# Purpose   : The mini plan's one commit lands on its parent (AAPP::MiniPlan::land, under the integration
#             lock); a refused landing names what to fix and the retry.
# Returns   : (RETURN_OK, the landed sha), or (RETURN_FAIL, $message).
sub landed
{
    my ( $c, $m, $mp, $parent, $subject, $sha0 ) = @_;
    my ( $rc, $sha ) = AAPP::MiniPlan::land( $m, $mp, $parent, $c->{msg}, $subject );
    if ( $rc != RETURN_OK ) {
        my $record = ( split( /:/, $subject ) )[0];
        return ( RETURN_FAIL, ( ( $sha // '' ) ne '' ? "$sha\n   " : '' ) . "$record\'s commit $sha0 stays in $m->{wt_rel}; fix what is named, then land it with 'aapp commit amend' there." );
    }
    return ( RETURN_OK, $sha );
}

# Usage     : my $answer = land_request(\%c, $m, $ledger_file, $r, $sha0)
# Purpose   : R<n>'s commit, made in its mini plan, lands on the parent under the integration lock; R<n>
#             closes, its owner records it and the mini plan goes, in one plans commit; post-amend reports
#             the landing; the requester is rebased onto the parent, and the plans behind it are named.
# Returns   : The result.
sub land_request
{
    my ( $c, $m, $lf, $r, $sha0 ) = @_;
    my $parent = AAPP::Doc::Head->plan_doc( $c->{pf} )->base_branch() // '';
    my $lf_rel = File::Spec->abs2rel( $lf, AAPP::State::plans_root() );
    my ( $w_rc, $real, $mp ) = leave_worktree( $c, $m, $sha0, "R$r->{n}" );
    return fail( $c, $real ) if $w_rc != RETURN_OK;
    local $AAPP::State::plans_dir = $real;
    my $plans = $real;
    $lf = "$real/$lf_rel";
    my ( $l_rc, $sha ) = landed( $c, $m, $mp, $parent, "R$r->{n}: $r->{summary}", $sha0 );
    return fail( $c, $sha ) if $l_rc != RETURN_OK;
    my $of = $r->{requester} eq AAPP::Plan::id_of($lf) ? $lf : AAPP::Plan::member_file( $r->{requester} ) // AAPP::Plan::archived_file( $r->{requester} );
    my @rels = ( File::Spec->abs2rel( $lf, $plans ), $m->{file_rel} );
    push @rels, File::Spec->abs2rel( $of, $plans ) if defined $of && !AAPP::Plan::same_file( $of, $lf );
    unlink($mp);
    my ( $p_rc, $p_why ) = AAPP::Plan::request_set_state( $lf, $r->{n}, "closed · landed `$sha`" );
    ( $p_rc, $p_why ) = defined $of ? AAPP::Plan::record_in_owner( $of, $r, $sha, $lf ) : ( RETURN_FAIL, "$r->{requester} is in neither current/ nor the archive." )
        if $p_rc == RETURN_OK;
    ( $p_rc, $p_why ) = AAPP::CommitEngine::plans_commit( "plan(record): R$r->{n} landed on $parent", @rels ) if $p_rc == RETURN_OK;
    if ( $p_rc != RETURN_OK ) {
        return fail( $c, ( $p_why ne '' ? "$p_why\n   " : '' ) . "R$r->{n} landed on $parent ($sha), but its records were not committed; record it by hand: R$r->{n} closed · landed `$sha`.", RETURN_ERROR );
    }
    require AAPP::Runner::Amend;
    AAPP::Runner::Amend::report( { action => 'land', id => $r->{requester}, ledger => AAPP::Plan::id_of($lf) },
        { record => 'request', record_id => "R$r->{n}", by => $r->{requester}, reason => $r->{summary}, file => $r->{path}, branch => $parent, landed => $sha } );
    AAPP::Runner::Commit::observed( 'land', $c, $sha, $parent, 0, owner => $r->{requester}, landed_on => $parent );
    rebase_after_landing( $c, $r->{requester}, $parent );
    AAPP::Plan::freed_notice( $r->{path} );
    return AAPP::Runner::Commit::answer( $c, RETURN_OK, "R$r->{n} landed on $parent ($sha); it is closed and recorded in $r->{requester}.",
        { plan_id => $c->{pid}, sha => $sha, branch => $parent, record => "R$r->{n}", landed_on => $parent } );
}

# Usage     : my $answer = correction_commit(\%c, $m, 'P-152', 1)
# Purpose   : Correction C<k> of an archived plan, made in its mini plan: its one commit holds the
#             correction's paths and its own CHANGELOG.md line ('- <reason>, correction C<k> (`P-<n>`)',
#             under '### Fixed'), with an 'Amendment: C<k>' trailer; then it lands (land_correction).
# Returns   : The result.
sub correction_commit
{
    my ( $c, $m, $pid, $k ) = @_;
    my $af = AAPP::Plan::archived_file($pid) // return fail( $c, "$pid is no archived plan; $m->{label} has no ledger." );
    my ($cl) = grep { $_->{n} == $k } AAPP::Amend::corrections( AAPP::Doc::Head->plan_doc($af) );
    if ( !defined $cl ) {
        return fail( $c, "$pid has no correction C$k." );
    }
    if ( $cl->{state} eq 'committed' ) {
        return fail( $c, "C$k has its commit, which did not land; fold a fix in and land it with 'aapp commit amend' here." );
    }
    if ( $cl->{state} ne 'approved' ) {
        return fail( $c, "C$k is not approved ($cl->{state})." );
    }
    my %allowed = map { $_ => 1 } ( @{ $cl->{files} }, 'CHANGELOG.md' );
    my ( undef, $staged ) = AAPP::Git::Index::staged_paths();
    my @extra = grep { !$allowed{$_} } @{$staged};
    if (@extra) {
        return fail( $c, "C$k\'s commit holds " . join( ', ', map {"`$_`"} @{ $cl->{files} } ) . " and CHANGELOG.md only; also staged: @extra" );
    }
    if ( !grep { $allowed{$_} && $_ ne 'CHANGELOG.md' } @{$staged} ) {
        return fail( $c, "Stage C$k\'s files first: git add " . join( ' ', @{ $cl->{files} } ) );
    }
    my $root   = AAPP::Paths::resolve()->{root} // '.';
    my $bullet = AAPP::Plan::correction_bullet( $cl->{reason}, $k, $pid );
    if ( !grep { $_ eq $bullet } @{ AAPP::Plan::read_lines("$root/CHANGELOG.md") // [] } ) {
        my ( $p_rc, $p_why ) = AAPP::Runner::Commit::changelog_put( "$root/CHANGELOG.md", 'Fixed', $bullet, '', "C$k\'s line" );
        return fail( $c, $p_why ) if $p_rc != RETURN_OK;
        AAPP::Logger::print_msg( RETURN_OK, "Wrote C$k\'s line to CHANGELOG.md.", 1 );
    }
    my ( $a_rc, $sha0 ) = amendment_commit( $c, "C$k" );
    return fail( $c, $sha0, $a_rc ) if $a_rc != RETURN_OK;
    return land_correction( $c, $m, $pid, $af, $cl, $sha0 );
}

# Usage     : my $answer = land_correction(\%c, $m, 'P-152', $archived_file, $correction, $sha0)
# Purpose   : C<k>'s commit lands on the development branch (its mini plan's Base) through the pre-done
#             gate, under the integration lock: the C line 'landed `<sha>`', its queue line and the mini plan
#             gone, in one plans commit; post-amend reports it. A refused landing leaves the C line
#             'committed' and the mini plan for the fix-up ('aapp commit amend').
# Returns   : The result.
sub land_correction
{
    my ( $c, $m, $pid, $af, $cl, $sha0 ) = @_;
    my $k      = $cl->{n};
    my $dev    = AAPP::Doc::Head->plan_doc( $c->{pf} )->base_branch() // '';
    my $af_rel = File::Spec->abs2rel( $af, AAPP::State::plans_root() );
    my ( $w_rc, $real, $mp ) = leave_worktree( $c, $m, $sha0, "C$k" );
    return fail( $c, $real ) if $w_rc != RETURN_OK;
    local $AAPP::State::plans_dir = $real;
    $af = "$real/$af_rel";
    my $set = sub {
        my ($state) = @_;
        my $old = $cl->{line};
        my $new = AAPP::Doc::Ledger::correction_render( { %{$cl}, state => $state } );
        my $ok  = 0;
        my ( $e_rc, $e_why ) = AAPP::Plan::plan_edit( $af, sub { return $ok = $_[0]->replace_line( $old, $new ) ? 1 : 0 } );
        return $e_rc != RETURN_OK ? ( RETURN_FAIL, $e_why ) : $ok ? ( RETURN_OK, '' ) : ( RETURN_FAIL, "C${k}'s line is no longer in $af_rel." );
    };
    my ( $l_rc, $sha ) = landed( $c, $m, $mp, $dev, "C$k: $cl->{reason}", $sha0 );
    if ( $l_rc != RETURN_OK ) {
        if ( $cl->{state} ne 'committed' ) {
            my ( $m_rc, $m_why ) = $set->('committed');
            ( $m_rc, $m_why ) = AAPP::CommitEngine::plans_commit( "plan(record): C$k committed for $pid", $af_rel ) if $m_rc == RETURN_OK;
            AAPP::Logger::print_msg( RETURN_WARN, "C${k}'s line could not be marked committed." . ( $m_why ne '' ? "\n   $m_why" : '' ), 1 ) if $m_rc != RETURN_OK;
        }
        return fail( $c, $sha );
    }
    unlink($mp);
    my @open = grep { !( $_->{plan_id} eq $pid && $_->{correction} == $k ) } AAPP::Plan::corrections();
    my ( $p_rc, $p_why ) = $set->("landed `$sha`");
    ( $p_rc, $p_why ) = ( RETURN_FAIL, "Could not write $AAPP::Plan::QUEUE_FILE." ) if $p_rc == RETURN_OK && AAPP::Plan::correction_set(@open) != RETURN_OK;
    ( $p_rc, $p_why ) = AAPP::CommitEngine::plans_commit( "plan(record): C$k landed on $dev", $af_rel, $AAPP::Plan::QUEUE_FILE, $m->{file_rel} ) if $p_rc == RETURN_OK;
    if ( $p_rc != RETURN_OK ) {
        return fail( $c, ( $p_why ne '' ? "$p_why\n   " : '' ) . "C$k landed on $dev ($sha), but its records were not committed; record it by hand: C$k landed `$sha`.", RETURN_ERROR );
    }
    require AAPP::Runner::Amend;
    AAPP::Runner::Amend::report( { action => 'land', id => $pid, ledger => $pid },
        { record => 'correction', record_id => "C$k", by => $cl->{requester}, reason => $cl->{reason}, file => join( ', ', @{ $cl->{files} } ), branch => $dev, landed => $sha } );
    AAPP::Runner::Commit::observed( 'land', $c, $sha, $dev, 0, owner => $pid, landed_on => $dev );
    rebase_after_landing( $c, $cl->{requester}, $dev );
    AAPP::Plan::freed_notice( @{ $cl->{files} } );
    return AAPP::Runner::Commit::answer( $c, RETURN_OK, "C$k landed on $dev ($sha); it is recorded in $pid.",
        { plan_id => $c->{pid}, sha => $sha, branch => $dev, record => "C$k", landed_on => $dev } );
}

# Usage     : rebase_after_landing(\%c, 'P-12', 'feature/x')
# Purpose   : After a landing on the parent: the requester's worktree is rebased onto it (its work set
#             aside and put back); every other plan in development on that parent whose branch lacks the
#             new tip is named, with 'aapp plan rebase <id>'.
# Returns   : 1.
sub rebase_after_landing
{
    my ( $c, $requester, $parent ) = @_;
    require AAPP::Rebase;
    my $ref = AAPP::State::branch_ref($parent);
    my @behind;
    foreach my $pf ( AAPP::Plan::current_files() ) {
        my $doc = AAPP::Doc::Head->plan_doc($pf);
        next if !AAPP::Implemented::holds_targets( $doc->status_slug() // '' ) || AAPP::MiniPlan::is_mini($pf);
        next if ( $doc->base_branch() // '' ) ne $parent;
        my $id = AAPP::Plan::id_of($pf);
        my ( $wt, $br ) = AAPP::Plan::worktree_abs($pf);
        next if !defined $wt || !defined $br || ( AAPP::Git::History::is_ancestor( $ref, $br ) )[1];
        if ( $id eq $requester && -d $wt ) {
            my ( $rb, $rb_why ) = AAPP::Rebase::rebase_onto( $wt, $ref, $id, "aapp plan rebase $id" );
            AAPP::Runner::Commit::warned( $c, $rb_why ) if $rb != RETURN_OK;
            if ( $rb == RETURN_OK ) {
                AAPP::Logger::print_msg( RETURN_OK, "$id rebased onto $parent.", 1 );
                next;
            }
        }
        push @behind, $id;
    }
    AAPP::Logger::print_msg( RETURN_OK, "Rebase onto $parent: " . join( ', ', map {"aapp plan rebase $_"} @behind ), 1 ) if @behind;
    return 1;
}

1;
