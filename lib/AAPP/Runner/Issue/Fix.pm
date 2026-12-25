package AAPP::Runner::Issue::Fix;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR DEFAULT_ISSUE_FIX_WAIT);
use AAPP::CommitEngine   ();
use AAPP::Config         ();
use AAPP::Doc::Group     ();
use AAPP::Doc::Head      ();
use AAPP::HookDispatcher ();
use AAPP::Issue          ();
use AAPP::JSON           ();
use AAPP::Logger         ();
use AAPP::MiniPlan       ();
use AAPP::Paths          ();
use AAPP::Plan           ();
use AAPP::Runner         ();
use AAPP::Runner::Issue  ();
use AAPP::State          ();
use AAPP::Util           ();
use AAPP::Git::Refs      ();
use AAPP::Git::Index     ();

# 'fix ( <num> | next-blocker ) [ file <path> [ file <path> ]... ] [ group <gid> ] [ force ] [ reason "<text>" ]'.
our %SPEC = (
    verb    => 'issue fix',
    targets => [
        {   name  => 'num',
            count => 'one',
            check => sub { return $_[0] eq 'next-blocker' || AAPP::IssueId::issue_id_valid( $_[0] ) ? 1 : 0; }
        },
    ],
    keywords => { file => 'optional-plus', group => 'optional', reason => 'optional' },
    tokens   => ['force'],
    texts    => 0,
);

# Usage     : AAPP::Runner::Issue::Fix->run(<num> | next-blocker, [file <path>]..., [group <gid>], [force], [reason <text>])
# Purpose   : 'aapp issue fix': opens the fix of a queued issue (or the next one: the provider's pick,
#             else the first plan blocker, else the first queued) in .workspace/fix-<n> on fix/<n>, cut
#             from the branch it lands on, with a mini plan; one fix at a time. On an open fix, `file`
#             adds files. `reason` is the one reason for the files declared outside the issue's Location.
# Returns   : The result: the issue, its mini plan and worktree, the hand-over as its view; a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $p_rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $p_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $reason = $parsed->{keywords}{reason} // '';
    my @given  = @{ $parsed->{keywords}{file} // [] };
    if ( $reason ne '' && !@given ) {
        return AAPP::Runner::refusal("'reason' is the reason for the files declared with 'file'; see 'aapp help issue'");
    }
    if ( $reason =~ /\n/ ) {
        return AAPP::Runner::refusal('The reason must be a single line.');
    }
    my %opt = (
        files  => [ map { [ $_, $reason ] } @given ],
        group  => $parsed->{keywords}{group},
        force  => $parsed->{tokens}{force} ? 1 : 0,
        reason => $reason,
    );
    my ( %data, @view );
    my ( $rc, $message ) = fix( $parsed->{targets}[0], \%opt, \%data, \@view );
    if ( $rc != RETURN_OK && $rc != RETURN_WARN ) {
        return AAPP::Runner::refusal( $message, $rc );
    }
    return { %{ AAPP::Runner::Issue::result( $message, \%data ) }, rc => $rc, view => \@view };
}

# Usage     : my ($rc, $message) = fix($num_or_next, \%opt, \%data, \@view)
# Purpose   : The checks, then the files added to an open fix or a new fix opened; %data gets the fix's
#             fields, @view the issue's hand-over.
# Returns   : (RETURN_OK, $message); (RETURN_WARN, $message) when a field of the mini plan was not kept;
#             (RETURN_FAIL or RETURN_ERROR, $message).
sub fix
{
    my ( $sub, $opt, $data, $view ) = @_;
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return ( RETURN_FAIL, ".plans directory not found. Run 'aapp init'." );
    }
    my $here = AAPP::Issue::plan_of_this_worktree($plans);
    if ( defined $here ) {
        my $pid  = ( AAPP::Doc::Head->plan_doc($here)->header('Plan ID') // File::Basename::basename( $here, '.md' ) ) =~ s/\s.*//r;
        my $prim = AAPP::Paths::resolve()->{primary_root};
        return ( RETURN_FAIL, "This is the plan worktree of $pid; issue fixes are made in the main checkout: cd $prim. "
            . "A blocking bug here: 'aapp issue hotfix file <path> \"<symptom>\"', then stop." );
    }
    my $n;
    if ( $sub ne 'next-blocker' ) {
        ( my $b_rc, $n ) = AAPP::IssueId::issue_id_body($sub);
        if ( $b_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $n );
        }
        if ( AAPP::Issue::enter_offline($n) != RETURN_OK ) {
            return ( RETURN_FAIL, "#$n is staged offline and the offline ledgers were not found; no fix was opened." );
        }
    }
    my ( $gfile, $gbr );
    if ( defined $opt->{group} ) {
        if ( !defined $n ) {
            return ( RETURN_FAIL, "'group' needs an issue number: aapp issue fix <num> group <group>." );
        }
        my $g_rc;
        ( $g_rc, $gfile, $gbr ) = _group_branch( $opt->{group} );
        if ( $g_rc != RETURN_OK ) {
            return ( $g_rc, $gfile );
        }
    }
    if ( defined $n && -f "$plans/" . AAPP::MiniPlan::mini( 'issue', $n )->{file_rel} ) {
        return _add_files( $plans, $n, $opt, $data );
    }
    if ( defined $n && !grep { $_ eq $n } AAPP::Issue::queue_blocker_ids(), AAPP::Issue::queue_ids() ) {
        return ( RETURN_FAIL, "#$n is not queued for work. A person queues it with 'aapp issue queue $n'." );
    }
    return _open( $plans, $n, $opt, $gfile, $gbr, $data, $view );
}

# Usage     : _note_reason($n, $opt, @paths)
# Purpose   : The one reason for the files declared, mirrored to the issue as one note.
# Returns   : Nothing.
sub _note_reason
{
    my ( $n, $opt, @paths ) = @_;
    if ( $opt->{reason} ne '' && @paths ) {
        AAPP::Issue::keep_text( $n, 'note', 'file ' . join( ', ', @paths ) . ": $opt->{reason}" );
    }
    return;
}

# Usage     : my ($rc, $gfile, $branch) = _group_branch($query)
# Purpose   : A group plan in development and its landing branch (AAPP::Doc::Group landing_branch: its feature
#             branch, or its parent); any other plan refuses.
# Returns   : (RETURN_OK, file, branch), or (rc, $message).
sub _group_branch
{
    my ($query) = @_;
    my ( $rc, $rel ) = AAPP::Plan::resolve_plan_path( $query, 'group' );
    if ( $rc != RETURN_OK ) {
        return ( $rc, $rel );
    }
    my $gf = AAPP::Paths::resolve()->{root} . "/$rel";
    my $doc = AAPP::Doc::Head->plan_doc($gf);
    if ( ( $doc->type() // '' ) ne 'group' ) {
        return ( RETURN_FAIL, File::Basename::basename( $gf, '.md' ) . ' is not a group plan.' );
    }
    my $fb = AAPP::Doc::Group->group_doc($gf)->landing_branch() // '';
    my $has = $fb ne '' ? ( AAPP::Git::Refs::ref_exists("refs/heads/$fb") )[1] : 0;
    if ( ( $doc->status_slug() // '' ) ne 'in-development' || !$has ) {
        return ( RETURN_FAIL, 'Group ' . ( $doc->header('Plan ID') // '' ) . ' is not ⚡ In Development with a landing branch.' );
    }
    return ( RETURN_OK, $gf, $fb );
}

# Usage     : my ($rc, $message) = _check_declared($n, \@loc_paths, @files)
# Purpose   : A file outside the issue's Location needs a reason; a protected file is refused.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub _check_declared
{
    my ( $n, $loc, @files ) = @_;
    my %in_loc = map { $_ => 1 } @{$loc};
    foreach my $f (@files) {
        my ( $p_rc, $p_why ) = AAPP::Issue::check_protected( $f->[0] );
        if ( $p_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $p_why );
        }
        if ( !$in_loc{ $f->[0] } && $f->[1] eq '' ) {
            return ( RETURN_FAIL, "Declaring '$f->[0]' outside #${n}'s Location requires a reason: aapp issue fix $n file $f->[0] reason \"<text>\"." );
        }
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $message) = _check_files($plans, $n, $opt, @paths)
# Purpose   : A fix's files are in no kit worktree and collide with no plan in development (unless forced).
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub _check_files
{
    my ( $plans, $n, $opt, @paths ) = @_;
    my ( $rc, $why ) = AAPP::Issue::check_kit_worktree( $n, @paths );
    if ( $rc == RETURN_OK ) {
        ( $rc, $why ) = AAPP::Issue::check_collisions( $plans, $n, $opt->{force}, @paths );
    }
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $why );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $message) = _add_files($plans, $n, $opt, \%data)
# Purpose   : Adds the files given to #<n>'s open mini plan, keeping its entries, commits, Base, Worktree
#             and Group; the reason becomes a note. A field not kept is a warning step.
# Returns   : (RETURN_OK or RETURN_WARN, $message); (RETURN_FAIL or RETURN_ERROR, $message).
sub _add_files
{
    my ( $plans, $n, $opt, $data ) = @_;
    my @files = @{ $opt->{files} };
    if ( !@files ) {
        return ( RETURN_FAIL, "#$n is already being fixed; add files with 'file <path>'." );
    }
    my $issue = AAPP::Issue::issue_row($n);
    if ( !defined $issue ) {
        return ( RETURN_FAIL, "#$n is not an active issue in ISSUES.md." );
    }
    my @loc = AAPP::Issue::location_paths($issue);
    my ( $d_rc, $d_why ) = _check_declared( $n, \@loc, @files );
    if ( $d_rc == RETURN_OK ) {
        ( $d_rc, $d_why ) = _check_files( $plans, $n, $opt, map { $_->[0] } @files );
    }
    if ( $d_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $d_why );
    }
    my $m       = AAPP::MiniPlan::mini( 'issue', $n );
    my $mp      = "$plans/$m->{file_rel}";
    my @entries = AAPP::MiniPlan::entries($mp);
    my %have    = map { ( split( /\t/, $_ ) )[0] => 1 } @entries;
    foreach my $f (@files) {
        if ( !$have{ $f->[0] }++ ) {
            push @entries, $f->[1] ne '' ? "$f->[0]\t$f->[1]" : $f->[0];
        }
    }
    _note_reason( $n, $opt, map { $_->[0] } @files );
    my $mdoc    = AAPP::Doc::Head->plan_doc($mp);
    my $cl      = ( $mdoc->header('Changelog') // '' ) =~ s/^Fixed: ?//r;
    my %keep    = map { $_ => $mdoc->header($_) } qw(Commits Base Worktree Group);
    my ( $w_rc, $w_why ) = AAPP::Issue::write_mini( $plans, $n, $cl, @entries );
    if ( $w_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $w_why );
    }
    my $final = RETURN_OK;
    foreach my $field (qw(Commits Base Worktree Group)) {
        next if $field ne 'Commits' && !defined $keep{$field};
        my ( $f_rc, $f_why ) = AAPP::Plan::write_plan_field( $mp, $field, $keep{$field} // 'none' );
        if ( $f_rc != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, $f_why, 1 );
            $final = RETURN_WARN;
        }
    }
    my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( "fix(files): #$n", $m->{file_rel} );
    if ( $c_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $c_why );
    }
    %{$data} = ( id => "#$n", mini_plan => $m->{file_rel}, worktree => $keep{Worktree} // $m->{wt_rel}, files => [ map { $_->[0] } @files ] );
    return ( $final, "#$n: files added (" . join( ' ', map { $_->[0] } @files ) . ').' );
}

# Usage     : my ($rc, $message) = _open($plans, $n, $opt, $gfile, $gbr, \%data, \@view)
# Purpose   : Waits while another fix is open (aapp.issueFixWait), claims the issue under the issue lock,
#             finds the branch it lands on, cuts the worktree and commits the mini plan.
# Returns   : What _start returns; (RETURN_FAIL, $message) before it.
sub _open
{
    my ( $plans, $n, $opt, $gfile, $gbr, $data, $view ) = @_;
    my $limit = AAPP::Config::get('aapp.issueFixWait') // '';
    $limit = DEFAULT_ISSUE_FIX_WAIT if $limit !~ /^[0-9]+$/;
    $limit *= 60;
    my ( $waited, $step ) = ( 0, 2 );
    my ( @entries, @bare, $fixbr, $asked_branch, $gone );
    my $asked = 0;
    while (1) {
        my $open = AAPP::Issue::open_mini($plans);
        if ( defined $open ) {
            if ( $waited < $limit ) {
                AAPP::Logger::print_msg( RETURN_OK, "#$open is being fixed; waiting ${step}s…", 1 );
                sleep($step);
                $waited += $step;
                $step++;
                next;
            }
            return ( RETURN_FAIL, "#$open is still being fixed; retry later." );
        }
        my ( $k_rc, $k_why ) = AAPP::Issue::issue_lock();
        if ( $k_rc != RETURN_OK ) {
            return ( RETURN_FAIL, $k_why );
        }
        if ( defined AAPP::Issue::open_mini($plans) ) {
            AAPP::Issue::issue_unlock();
            next;
        }
        if ( !defined $n ) {
            my $x_rc;
            ( $x_rc, $n ) = _next($plans);
            if ( $x_rc != RETURN_OK ) {
                AAPP::Issue::issue_unlock();
                return ( RETURN_FAIL, $n );
            }
        }
        if ( !@bare ) {
            my $issue = AAPP::Issue::issue_row($n);
            if ( !defined $issue ) {
                AAPP::Issue::issue_unlock();
                return ( RETURN_FAIL, "#$n is not an active issue in ISSUES.md." );
            }
            my @loc = AAPP::Issue::location_paths($issue);
            @bare    = @loc;
            @entries = @loc;
            my ( $d_rc, $d_why ) = _check_declared( $n, \@loc, @{ $opt->{files} } );
            if ( $d_rc != RETURN_OK ) {
                AAPP::Issue::issue_unlock();
                return ( RETURN_FAIL, $d_why );
            }
            my %have = map { $_ => 1 } @bare;
            foreach my $f ( @{ $opt->{files} } ) {
                if ( !$have{ $f->[0] }++ ) {
                    push @bare, $f->[0];
                    push @entries, $f->[1] ne '' ? "$f->[0]\t$f->[1]" : $f->[0];
                }
            }
            if ( !@bare ) {
                AAPP::Issue::issue_unlock();
                return ( RETURN_FAIL, "No files known for #$n: give them with 'file <path>'." );
            }
            ( $d_rc, $d_why ) = _check_files( $plans, $n, $opt, @bare );
            if ( $d_rc != RETURN_OK ) {
                AAPP::Issue::issue_unlock();
                return ( RETURN_FAIL, $d_why );
            }
            _note_reason( $n, $opt, map { $_->[0] } @{ $opt->{files} } );
        }
        if ( defined $gbr ) {
            ( $fixbr, $gone ) = ( $gbr, '' );
        } else {
            my $branch;
            ( $branch, $gone ) = AAPP::Issue::issue_branch_state($n);
            if ( !$asked && ( ( AAPP::Issue::issue_active($n) // { branch => '' } )->{branch} eq '' || $gone ne '' ) ) {
                my $a_rc;
                ( $a_rc, $asked_branch ) = AAPP::Issue::issue_ask_branch( $n, @bare );
                if ( $a_rc != RETURN_OK ) {
                    AAPP::Issue::issue_unlock();
                    return ( RETURN_FAIL, $asked_branch );
                }
                $asked = 1;
            }
            $fixbr = ( $asked_branch // '' ) ne '' ? $asked_branch : $branch;
        }
        if ( ( $fixbr // '' ) eq '' ) {
            $fixbr = AAPP::Issue::issue_dev_branch();
        }
        if ( ( $fixbr // '' ) eq '' ) {
            ( undef, $fixbr ) = AAPP::Git::Refs::current_branch();
        }
        last;
    }
    return _start( $plans, $n, $fixbr, $gone, $gfile, $gbr, $asked_branch, \@entries, \@bare, $data, $view );
}

# Usage     : my ($rc, $n) = _next($plans)
# Purpose   : The issue `next-blocker` takes: the provider's pick when one is installed (a refusal
#             refuses; `declined` leaves it to the queue), else the first plan blocker, else the first queued.
# Returns   : (RETURN_OK, the id body), or (RETURN_FAIL, $message).
sub _next
{
    my ($plans) = @_;
    if ( defined AAPP::Issue::provider_entry() ) {
        if ( AAPP::Issue::issue_provider( 'next-blocker', '' ) != RETURN_OK ) {
            return ( RETURN_FAIL, 'The aapp-issue-tracker provider refused next-blocker; not claiming locally.' );
        }
        if ( ( $AAPP::Issue::LAST{status} // '' ) ne 'declined' ) {
            my $raw = $AAPP::Issue::LAST{response}{id};
            AAPP::Issue::provider_drop();
            if ( !defined $raw || ref($raw) || $raw eq '' ) {
                return ( RETURN_FAIL, "Provider must print {\"id\": ...} for next-blocker." );
            }
            my ( $b_rc, $body ) = AAPP::IssueId::issue_id_body($raw);
            if ( $b_rc != RETURN_OK ) {
                return ( RETURN_FAIL, $body );
            }
            return ( RETURN_OK, $body );
        }
    }
    my ($n) = ( AAPP::Issue::queued_blockers(), AAPP::Issue::queued_work() );
    if ( !defined $n ) {
        return ( RETURN_FAIL, 'Nothing is queued for work (🧱 Plan Blockers and 📋 Queued in issues_road_map.md are empty).' );
    }
    return ( RETURN_OK, $n );
}

# Usage     : my ($rc, $message) = _start($plans, $n, $fixbr, $gone, $gfile, $gbr, $asked_branch, \@entries, \@bare, \%data, \@view)
# Purpose   : Opens the fix's mini plan (AAPP::MiniPlan::open_plan), records the branch in the row when
#             it changed, adds the Group field, commits, and hands the issue over (@view). Releases the
#             issue lock; a failure removes the worktree.
# Returns   : (RETURN_OK or RETURN_WARN, $message); (RETURN_ERROR, $message).
sub _start
{
    my ( $plans, $n, $fixbr, $gone, $gfile, $gbr, $asked_branch, $entries, $bare, $data, $view ) = @_;
    my $m   = AAPP::MiniPlan::mini( 'issue', $n );
    my $mp  = "$plans/$m->{file_rel}";
    my ( $o_rc, $gwt ) = AAPP::MiniPlan::open_plan( $plans, $m, $fixbr, 'Issue', AAPP::Issue::mini_head( $n, '' ), @{$entries} );
    if ( $o_rc != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return ( RETURN_ERROR, $gwt );
    }
    my $branch_now = ( $asked_branch // '' ) ne '' ? $asked_branch : $fixbr;
    my ( $s_rc, $s_why ) = AAPP::Issue::issue_clear_gone_branch( $n, $branch_now, $gone );
    my $want = defined $gbr ? $gbr : $asked_branch // '';
    if ( $s_rc == RETURN_OK && $want ne '' ) {
        ( $s_rc, $s_why ) = AAPP::Issue::ledger_set_cell( $n, 'branch', AAPP::Issue::issue_branch_cell($want) );
    }
    if ( $s_rc != RETURN_OK ) {
        unlink($mp);
        AAPP::MiniPlan::drop_worktree( $gwt, $m->{branch} );
        AAPP::Issue::issue_unlock();
        return ( RETURN_ERROR, $s_why );
    }
    my @paths = ( $m->{file_rel} );
    foreach my $lp ( AAPP::Issue::ledger_commit_paths('issues') ) {
        my ( undef, $changed ) = AAPP::Git::Index::has_changes( { dir => $plans, paths => [$lp] } );
        push @paths, $lp if $changed;
    }
    my $owner = '';
    if ( defined $gfile ) {
        $owner = AAPP::Doc::Head->plan_doc($gfile)->header('Plan ID') // '';
    } else {
        my ($gd) = grep { ( $_->type() // '' ) eq 'group' && ( $_->header('Feature Branch') // '' ) eq $fixbr }
            map { AAPP::Doc::Head->plan_doc("$plans/current/$_") } _plan_names($plans);
        $owner = defined $gd ? $gd->header('Plan ID') // '' : '';
    }
    my $final = RETURN_OK;
    if ( $owner ne '' ) {
        my ( $g_rc, $g_why ) = AAPP::Plan::write_plan_field( $mp, 'Group', $owner );
        if ( $g_rc != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, $g_why, 1 );
            $final = RETURN_WARN;
        }
    }
    my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( "fix(start): #$n", @paths );
    if ( $c_rc != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return ( RETURN_ERROR, $c_why );
    }
    AAPP::Issue::issue_unlock();
    my $message = "Fixing #$n" . ( $owner ne '' ? " for group $owner" : '' )
        . " in $m->{wt_rel} ($m->{branch} from $fixbr, files: @{$bare}). Work and 'aapp commit' there; '$m->{retry}' lands it on $fixbr as one commit.";
    AAPP::Issue::group_hint( $plans, @{$bare} ) if $owner eq '';
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "fix", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "worktree": ' . AAPP::JSON::json_str($gwt) . ', "branch": ' . AAPP::JSON::json_str( $m->{branch} ) . '}' );
    @{$view} = AAPP::Issue::fix_handover($n);
    %{$data} = ( id => "#$n", mini_plan => $m->{file_rel}, worktree => $m->{wt_rel}, branch => $m->{branch}, lands_on => $fixbr, group => $owner, files => [ @{$bare} ] );
    return ( $final, $message );
}

# Usage     : my @names = _plan_names($plans)
# Purpose   : The file names in current/.
# Returns   : List of names.
sub _plan_names
{
    my ($plans) = @_;
    opendir( my $dh, "$plans/current" ) or return ();
    my @names = grep {/\.md\z/} readdir($dh);
    closedir($dh);
    return @names;
}

1;
