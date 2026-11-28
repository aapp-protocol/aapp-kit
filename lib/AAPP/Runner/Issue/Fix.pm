package AAPP::Runner::Issue::Fix;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR DEFAULT_ISSUE_FIX_WAIT);
use AAPP::CommitEngine   ();
use AAPP::Config         ();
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
            check => sub { return $_[0] eq 'next-blocker' || defined AAPP::State::issue_id_body( $_[0] ) ? 1 : 0; }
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
# Returns   : The result: the issue, its mini plan and worktree; a refusal on error.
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
    my %data;
    return AAPP::Runner::Issue::outcome( sub { return fix( $parsed->{targets}[0], \%opt, \%data ) }, 'No fix was opened.', sub { return \%data } );
}

# Usage     : my $answer = fix($num_or_next, \%opt, \%data)
# Purpose   : The checks, then the files added to an open fix or a new fix opened.
# Returns   : The result; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub fix
{
    my ( $sub, $opt, $data ) = @_;
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        AAPP::Logger::print_msg( 'ERROR', ".plans directory not found. Run 'aapp init'." );
        return RETURN_FAIL;
    }
    my $here = AAPP::Issue::plan_of_this_worktree($plans);
    if ( defined $here ) {
        my $pid  = ( AAPP::State::plan_field( $here, 'Plan ID' ) // File::Basename::basename( $here, '.md' ) ) =~ s/\s.*//r;
        my $prim = AAPP::Paths::resolve()->{primary_root};
        AAPP::Logger::print_msg( 'ERROR', "This is the plan worktree of $pid; issue fixes are made in the main checkout: cd $prim. "
            . "A blocking bug here: 'aapp issue hotfix file <path> \"<symptom>\"', then stop." );
        return RETURN_FAIL;
    }
    my $n;
    if ( $sub ne 'next-blocker' ) {
        $n = AAPP::State::issue_id_body($sub);
        if ( !defined $n || AAPP::Issue::enter_offline($n) != RETURN_OK ) {
            return RETURN_FAIL;
        }
    }
    my ( $gfile, $gbr );
    if ( defined $opt->{group} ) {
        if ( !defined $n ) {
            AAPP::Logger::print_msg( 'ERROR', "'group' needs an issue number: aapp issue fix <num> group <group>." );
            return RETURN_FAIL;
        }
        ( $gfile, $gbr ) = _group_branch( $opt->{group} );
        if ( !defined $gbr ) {
            return RETURN_FAIL;
        }
    }
    if ( defined $n && -f "$plans/" . AAPP::MiniPlan::mini( 'issue', $n )->{file_rel} ) {
        return _add_files( $plans, $n, $opt, $data );
    }
    if ( defined $n && !grep { $_ eq $n } AAPP::State::roadmap_blockers(), AAPP::State::roadmap_queued() ) {
        AAPP::Logger::print_msg( 'ERROR', "#$n is not queued for work. A person queues it with 'aapp issue queue $n'." );
        return RETURN_FAIL;
    }
    return _open( $plans, $n, $opt, $gfile, $gbr, $data );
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

# Usage     : my ($gfile, $branch) = _group_branch($query)
# Purpose   : A group plan in development and its landing branch (AAPP::State::group_branch: its feature
#             branch, or its parent); any other plan refuses.
# Returns   : (file, branch), or () after an [ ERROR ] line.
sub _group_branch
{
    my ($query) = @_;
    my ( $rc, $rel ) = AAPP::State::resolve_plan_path( $query, 'group' );
    if ( $rc != RETURN_OK ) {
        return ();
    }
    my $gf = AAPP::Paths::resolve()->{root} . "/$rel";
    if ( !AAPP::State::is_group_plan($gf) ) {
        AAPP::Logger::print_msg( 'ERROR', File::Basename::basename( $gf, '.md' ) . ' is not a group plan.' );
        return ();
    }
    my $fb = AAPP::State::group_branch($gf) // '';
    my $has = $fb ne '' ? ( AAPP::Git::Refs::ref_exists("refs/heads/$fb") )[1] : 0;
    if ( ( AAPP::Config::plan_status_slug($gf) // '' ) ne 'in-development' || !$has ) {
        AAPP::Logger::print_msg( 'ERROR', 'Group ' . ( AAPP::State::plan_field( $gf, 'Plan ID' ) // '' ) . ' is not ⚡ In Development with a landing branch.' );
        return ();
    }
    return ( $gf, $fb );
}

# Usage     : my $rc = _check_declared($n, \@loc_paths, @files)
# Purpose   : A file outside the issue's Location needs a reason; a protected file is refused.
# Returns   : RETURN_OK, or RETURN_FAIL after an [ ERROR ] line.
sub _check_declared
{
    my ( $n, $loc, @files ) = @_;
    my %in_loc = map { $_ => 1 } @{$loc};
    foreach my $f (@files) {
        if ( AAPP::Issue::check_protected( $f->[0] ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        if ( !$in_loc{ $f->[0] } && $f->[1] eq '' ) {
            AAPP::Logger::print_msg( 'ERROR', "Declaring '$f->[0]' outside #${n}'s Location requires a reason: aapp issue fix $n file $f->[0] reason \"<text>\"." );
            return RETURN_FAIL;
        }
    }
    return RETURN_OK;
}

# Usage     : my $answer = _add_files($plans, $n, $opt, \%data)
# Purpose   : Adds the files given to #<n>'s open mini plan, keeping its entries, commits, Base, Worktree
#             and Group; the reason becomes a note.
# Returns   : The result; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub _add_files
{
    my ( $plans, $n, $opt, $data ) = @_;
    my @files = @{ $opt->{files} };
    if ( !@files ) {
        AAPP::Logger::print_msg( 'ERROR', "#$n is already being fixed; add files with 'file <path>'." );
        return RETURN_FAIL;
    }
    my $row = AAPP::State::ledger_row($n);
    if ( !defined $row ) {
        return RETURN_FAIL;
    }
    my @loc = AAPP::Issue::location_paths($row);
    if ( _check_declared( $n, \@loc, @files ) != RETURN_OK
        || AAPP::Issue::check_kit_worktree( $n, map { $_->[0] } @files ) != RETURN_OK
        || AAPP::Issue::check_collisions( $plans, $n, $opt->{force}, map { $_->[0] } @files ) != RETURN_OK ) {
        return RETURN_FAIL;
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
    my $cl      = ( AAPP::State::plan_field( $mp, 'Changelog' ) // '' ) =~ s/^Fixed: ?//r;
    my %keep    = map { $_ => AAPP::State::plan_field( $mp, $_ ) } qw(Commits Base Worktree Group);
    if ( AAPP::Issue::write_mini( $plans, $n, $cl, @entries ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    AAPP::Plan::write_plan_field( $mp, 'Commits', $keep{Commits} // 'none', 'Status' );
    AAPP::Plan::write_plan_field( $mp, 'Base', $keep{Base}, 'Status' )         if defined $keep{Base};
    AAPP::Plan::write_plan_field( $mp, 'Worktree', $keep{Worktree}, defined $keep{Base} ? 'Base' : 'Status' ) if defined $keep{Worktree};
    AAPP::Plan::write_plan_field( $mp, 'Group', $keep{Group}, 'Worktree' )     if defined $keep{Group};
    if ( AAPP::CommitEngine::plans_commit( "fix(files): #$n", $m->{file_rel} ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    %{$data} = ( id => "#$n", mini_plan => $m->{file_rel}, worktree => $keep{Worktree} // $m->{wt_rel}, files => [ map { $_->[0] } @files ] );
    return AAPP::Runner::Issue::result( "#$n: files added (" . join( ' ', map { $_->[0] } @files ) . ').', $data );
}

# Usage     : my $answer = _open($plans, $n, $opt, $gfile, $gbr, \%data)
# Purpose   : Waits while another fix is open (aapp.issueFixWait), claims the issue under the issue lock,
#             finds the branch it lands on, cuts the worktree and commits the mini plan.
# Returns   : The result; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub _open
{
    my ( $plans, $n, $opt, $gfile, $gbr, $data ) = @_;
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
                AAPP::Logger::print_msg( 'WARN', "#$open is being fixed; waiting ${step}s…" );
                sleep($step);
                $waited += $step;
                $step++;
                next;
            }
            AAPP::Logger::print_msg( 'ERROR', "#$open is still being fixed; retry later." );
            return RETURN_FAIL;
        }
        if ( AAPP::Issue::issue_lock() != RETURN_OK ) {
            return RETURN_FAIL;
        }
        if ( defined AAPP::Issue::open_mini($plans) ) {
            AAPP::Issue::issue_unlock();
            next;
        }
        if ( !defined $n ) {
            $n = _next($plans);
            if ( !defined $n ) {
                AAPP::Issue::issue_unlock();
                return RETURN_FAIL;
            }
        }
        if ( !@bare ) {
            my $row = AAPP::State::ledger_row($n);
            if ( !defined $row ) {
                AAPP::Issue::issue_unlock();
                AAPP::Logger::print_msg( 'ERROR', "#$n is not an active issue in ISSUES.md." );
                return RETURN_FAIL;
            }
            my @loc = AAPP::Issue::location_paths($row);
            @bare    = @loc;
            @entries = @loc;
            if ( _check_declared( $n, \@loc, @{ $opt->{files} } ) != RETURN_OK ) {
                AAPP::Issue::issue_unlock();
                return RETURN_FAIL;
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
                AAPP::Logger::print_msg( 'ERROR', "No files known for #$n: give them with 'file <path>'." );
                return RETURN_FAIL;
            }
            if ( AAPP::Issue::check_kit_worktree( $n, @bare ) != RETURN_OK
                || AAPP::Issue::check_collisions( $plans, $n, $opt->{force}, @bare ) != RETURN_OK ) {
                AAPP::Issue::issue_unlock();
                return RETURN_FAIL;
            }
            _note_reason( $n, $opt, map { $_->[0] } @{ $opt->{files} } );
        }
        if ( defined $gbr ) {
            ( $fixbr, $gone ) = ( $gbr, '' );
        } else {
            my $branch;
            ( $branch, $gone ) = AAPP::Issue::issue_branch_state($n);
            if ( !$asked && ( ( AAPP::State::ledger_cell( $n, 'branch' ) // '' ) eq '' || $gone ne '' ) ) {
                my $a_rc;
                ( $a_rc, $asked_branch ) = AAPP::Issue::issue_ask_branch( $n, @bare );
                if ( $a_rc != RETURN_OK ) {
                    AAPP::Issue::issue_unlock();
                    return RETURN_FAIL;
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
    return _start( $plans, $n, $fixbr, $gone, $gfile, $gbr, $asked_branch, \@entries, \@bare, $data );
}

# Usage     : my $n = _next($plans)
# Purpose   : The issue `next-blocker` takes: the provider's pick when one is installed (a refusal
#             refuses; `declined` leaves it to the queue), else the first plan blocker, else the first queued.
# Returns   : The id body, or undef after an [ ERROR ] line.
sub _next
{
    my ($plans) = @_;
    if ( defined AAPP::Issue::provider_entry() ) {
        if ( AAPP::Issue::issue_provider( 'next-blocker', '' ) != RETURN_OK ) {
            AAPP::Logger::print_msg( 'ERROR', 'The aapp-issue-tracker provider refused next-blocker; not claiming locally.' );
            return;
        }
        if ( ( $AAPP::Issue::LAST{status} // '' ) ne 'declined' ) {
            my $raw = $AAPP::Issue::LAST{response}{id};
            AAPP::Issue::provider_drop();
            if ( !defined $raw || ref($raw) || $raw eq '' ) {
                AAPP::Logger::print_msg( 'ERROR', 'Provider must print {"id": ...} for next-blocker.' );
                return;
            }
            return AAPP::State::issue_id_body($raw);
        }
    }
    my ($n) = ( AAPP::Issue::queued_blockers(), AAPP::Issue::queued_work() );
    if ( !defined $n ) {
        AAPP::Logger::print_msg( 'ERROR', 'Nothing is queued for work (🧱 Plan Blockers and 📋 Queued in issues_road_map.md are empty).' );
    }
    return $n;
}

# Usage     : my $answer = _start($plans, $n, $fixbr, $gone, $gfile, $gbr, $asked_branch, \@entries, \@bare, \%data)
# Purpose   : Opens the fix's mini plan (AAPP::MiniPlan::open_plan), records the branch in the row when
#             it changed, adds the Group field, commits, and hands the issue over.
# Returns   : The result; RETURN_ERROR after an [ ERROR ] line, the worktree removed. Releases the issue lock.
sub _start
{
    my ( $plans, $n, $fixbr, $gone, $gfile, $gbr, $asked_branch, $entries, $bare, $data ) = @_;
    my $m   = AAPP::MiniPlan::mini( 'issue', $n );
    my $mp  = "$plans/$m->{file_rel}";
    my $gwt = AAPP::MiniPlan::open_plan( $plans, $m, $fixbr, 'Issue', AAPP::Issue::mini_head( $n, '' ), @{$entries} );
    if ( !defined $gwt ) {
        AAPP::Issue::issue_unlock();
        return RETURN_ERROR;
    }
    my $branch_now = ( $asked_branch // '' ) ne '' ? $asked_branch : $fixbr;
    my $ok = AAPP::Issue::issue_clear_gone_branch( $n, $branch_now, $gone ) == RETURN_OK;
    if ( $ok && defined $gbr ) {
        $ok = AAPP::Issue::ledger_set_cell( $n, 'branch', AAPP::Issue::issue_branch_cell($gbr) ) == RETURN_OK;
    } elsif ( $ok && ( $asked_branch // '' ) ne '' ) {
        $ok = AAPP::Issue::ledger_set_cell( $n, 'branch', AAPP::Issue::issue_branch_cell($asked_branch) ) == RETURN_OK;
    }
    if ( !$ok ) {
        unlink($mp);
        AAPP::MiniPlan::drop_worktree( $gwt, $m->{branch} );
        AAPP::Issue::issue_unlock();
        return RETURN_ERROR;
    }
    my @paths = ( $m->{file_rel} );
    foreach my $lp ( AAPP::State::ledger_commit_paths('issues') ) {
        my ( undef, $changed ) = AAPP::Git::Index::has_changes( { dir => $plans, paths => [$lp] } );
        push @paths, $lp if $changed;
    }
    my $owner = '';
    if ( defined $gfile ) {
        $owner = AAPP::State::plan_field( $gfile, 'Plan ID' ) // '';
    } else {
        my ($gf) = grep { AAPP::State::is_group_plan($_) && ( AAPP::State::plan_field( $_, 'Feature Branch' ) // '' ) eq $fixbr }
            map {"$plans/current/$_"} _plan_names($plans);
        $owner = defined $gf ? AAPP::State::plan_field( $gf, 'Plan ID' ) // '' : '';
    }
    AAPP::Plan::write_plan_field( $mp, 'Group', $owner, 'Worktree' ) if $owner ne '';
    if ( AAPP::CommitEngine::plans_commit( "fix(start): #$n", @paths ) != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return RETURN_ERROR;
    }
    AAPP::Issue::issue_unlock();
    my $message = "Fixing #$n" . ( $owner ne '' ? " for group $owner" : '' )
        . " in $m->{wt_rel} ($m->{branch} from $fixbr, files: @{$bare}). Work and 'aapp commit' there; '$m->{retry}' lands it on $fixbr as one commit.";
    AAPP::Issue::group_hint( $plans, @{$bare} ) if $owner eq '';
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "fix", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "worktree": ' . AAPP::JSON::json_str($gwt) . ', "branch": ' . AAPP::JSON::json_str( $m->{branch} ) . '}' );
    AAPP::Issue::fix_handover($n);
    %{$data} = ( id => "#$n", mini_plan => $m->{file_rel}, worktree => $m->{wt_rel}, branch => $m->{branch}, lands_on => $fixbr, group => $owner, files => [ @{$bare} ] );
    return AAPP::Runner::Issue::result( $message, $data );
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
