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
use AAPP::State          ();

our $USAGE = 'aapp issue fix next-blocker | <num> [file <path> ["<why>"]]… [group <group>] [force] | <num> abort [force]';

# Usage     : AAPP::Runner::Issue::Fix->run(next-blocker | <num>, [file <path> [<why>]]…, [group <g>], [force])
# Purpose   : 'aapp issue fix': opens the fix of a queued issue (or the next one: the provider's pick,
#             else the first plan blocker, else the first queued) in .workspace/fix-<n> on fix/<n>, cut
#             from the branch it lands on, with a mini plan; one fix at a time. On an open fix, `file`
#             adds files; `abort` drops a fix with nothing recorded.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub run
{
    my ( $class, $sub, @args ) = @_;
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
            . "A blocking bug here: 'aapp issue hotfix \"<text>\" file <path>…', then stop." );
        return RETURN_FAIL;
    }
    if ( !defined $sub || $sub eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', "Usage: $USAGE" );
        return RETURN_FAIL;
    }
    my $n;
    if ( $sub ne 'next-blocker' ) {
        $n = AAPP::State::issue_id_body($sub);
        if ( !defined $n || AAPP::Issue::enter_offline($n) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        if ( ( $args[0] // '' ) eq 'abort' ) {
            return AAPP::Issue::fix_abort( $plans, $n, ( $args[1] // '' ) eq 'force' );
        }
    }
    my ( $rc, $opt ) = _options(@args);
    if ( $rc != RETURN_OK ) {
        return $rc;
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
        return _add_files( $plans, $n, $opt );
    }
    if ( defined $n && !grep { $_ eq $n } AAPP::State::roadmap_blockers(), AAPP::State::roadmap_queued() ) {
        AAPP::Logger::print_msg( 'ERROR', "#$n is not queued for work. A person queues it with 'aapp issue queue $n'." );
        return RETURN_FAIL;
    }
    return _open( $plans, $n, $opt, $gfile, $gbr );
}

# Usage     : my ($rc, $opt) = _options(@tokens)
# Purpose   : Reads file <path> [<why>] (repeatable), group <group>, force.
# Returns   : (RETURN_OK, {files => [[path, why]], group, force}); (RETURN_FAIL) after an [ ERROR ] line.
sub _options
{
    my (@args) = @_;
    my %opt = ( files => [], group => undef, force => 0 );
    while (@args) {
        my $token = shift(@args);
        if ( $token eq 'file' ) {
            if ( !@args ) {
                AAPP::Logger::print_msg( 'ERROR', "'file' needs a path." );
                return (RETURN_FAIL);
            }
            my $path = shift(@args);
            my $why  = @args && $args[0] !~ /^(?:file|group|force)$/ ? shift(@args) : '';
            push @{ $opt{files} }, [ $path, $why ];
        } elsif ( $token eq 'group' ) {
            if ( !@args ) {
                AAPP::Logger::print_msg( 'ERROR', "'group' needs a group plan." );
                return (RETURN_FAIL);
            }
            $opt{group} = shift(@args);
        } elsif ( $token eq 'force' ) {
            $opt{force} = 1;
        } else {
            AAPP::Logger::print_msg( 'ERROR', "Unknown token '$token'." );
            return (RETURN_FAIL);
        }
    }
    return ( RETURN_OK, \%opt );
}

# Usage     : my ($gfile, $branch) = _group_branch($query)
# Purpose   : A group plan in development and its feature branch; any other plan refuses.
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
    my $fb = AAPP::State::plan_field( $gf, 'Feature Branch' ) // '';
    my ($has) = $fb ne '' ? AAPP::Paths::git_capture( 'show-ref', '--verify', '--quiet', "refs/heads/$fb" ) : (0);
    if ( ( AAPP::Config::plan_status_slug($gf) // '' ) ne 'in-development' || !$has ) {
        AAPP::Logger::print_msg( 'ERROR', 'Group ' . ( AAPP::State::plan_field( $gf, 'Plan ID' ) // '' ) . ' is not ⚡ In Development with a feature branch.' );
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
            AAPP::Logger::print_msg( 'ERROR', "Declaring '$f->[0]' outside #${n}'s Location requires a reason: aapp issue fix $n file $f->[0] \"<why>\"." );
            return RETURN_FAIL;
        }
    }
    return RETURN_OK;
}

# Usage     : my $rc = _add_files($plans, $n, $opt)
# Purpose   : Adds the files given to #<n>'s open mini plan, keeping its entries, commits, Base, Worktree
#             and Group; a reason becomes a note.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub _add_files
{
    my ( $plans, $n, $opt ) = @_;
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
        if ( $f->[1] ne '' ) {
            AAPP::Issue::keep_text( $n, 'note', "file $f->[0]: $f->[1]" );
        }
    }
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
    AAPP::Logger::print_msg( 'NOTICE', "#$n: files added (" . join( ' ', map { $_->[0] } @files ) . ').' );
    return RETURN_OK;
}

# Usage     : my $rc = _open($plans, $n, $opt, $gfile, $gbr)
# Purpose   : Waits while another fix is open (aapp.issueFixWait), claims the issue under the issue lock,
#             finds the branch it lands on, cuts the worktree and commits the mini plan.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub _open
{
    my ( $plans, $n, $opt, $gfile, $gbr ) = @_;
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
            if ( AAPP::Issue::check_collisions( $plans, $n, $opt->{force}, @bare ) != RETURN_OK ) {
                AAPP::Issue::issue_unlock();
                return RETURN_FAIL;
            }
            AAPP::Issue::keep_text( $n, 'note', "file $_->[0]: $_->[1]" ) foreach grep { $_->[1] ne '' } @{ $opt->{files} };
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
            my ( $h_ok, $head ) = AAPP::Paths::git_capture( 'rev-parse', '--abbrev-ref', 'HEAD' );
            $fixbr = $h_ok ? $head =~ s/\s+\z//r : '';
        }
        last;
    }
    return _start( $plans, $n, $fixbr, $gone, $gfile, $gbr, $asked_branch, \@entries, \@bare );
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

# Usage     : my $rc = _start($plans, $n, $fixbr, $gone, $gfile, $gbr, $asked_branch, \@entries, \@bare)
# Purpose   : Cuts the fix's worktree, records the branch in the row when it changed, writes the mini
#             plan (Base, Worktree, Group), binds it in the worktree, commits, and hands the issue over.
# Returns   : RETURN_OK; RETURN_ERROR after an [ ERROR ] line. Releases the issue lock.
sub _start
{
    my ( $plans, $n, $fixbr, $gone, $gfile, $gbr, $asked_branch, $entries, $bare ) = @_;
    my $m   = AAPP::MiniPlan::mini( 'issue', $n );
    my $gwt = AAPP::MiniPlan::worktree( $m, $fixbr, 'Issue' );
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
        AAPP::Issue::issue_unlock();
        return RETURN_ERROR;
    }
    my @paths = ( $m->{file_rel} );
    foreach my $lp ( AAPP::State::ledger_commit_paths('issues') ) {
        my ( undef, $st ) = AAPP::Paths::git_capture( '-C', $plans, 'status', '--porcelain', '--', $lp );
        push @paths, $lp if $st ne '';
    }
    my $mp = "$plans/$m->{file_rel}";
    AAPP::Issue::write_mini( $plans, $n, '', @{$entries} );
    my ( undef, $short ) = AAPP::Paths::git_capture( 'rev-parse', '--short', $m->{branch} );
    chomp $short;
    AAPP::Plan::write_plan_field( $mp, 'Base', "`$short` ($fixbr)", 'Status' );
    AAPP::Plan::write_plan_field( $mp, 'Worktree', "$m->{wt_rel} ($m->{branch})", 'Base' );
    my $owner = '';
    if ( defined $gfile ) {
        $owner = AAPP::State::plan_field( $gfile, 'Plan ID' ) // '';
    } else {
        my ($gf) = grep { AAPP::State::is_group_plan($_) && ( AAPP::State::plan_field( $_, 'Feature Branch' ) // '' ) eq $fixbr }
            map {"$plans/current/$_"} _plan_names($plans);
        $owner = defined $gf ? AAPP::State::plan_field( $gf, 'Plan ID' ) // '' : '';
    }
    AAPP::Plan::write_plan_field( $mp, 'Group', $owner, 'Worktree' ) if $owner ne '';
    my ( undef, $gbuf ) = AAPP::Paths::git_capture( '-C', $gwt, 'rev-parse', '--git-path', 'aapp_active_plan' );
    chomp $gbuf;
    $gbuf = "$gwt/$gbuf" if $gbuf !~ m{^/};
    AAPP::Plan::write_active_buffer( "#$n", $gbuf );
    if ( AAPP::CommitEngine::plans_commit( "fix(start): #$n", @paths ) != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return RETURN_ERROR;
    }
    AAPP::Issue::issue_unlock();
    AAPP::Logger::print_msg( 'NOTICE', "Fixing #$n" . ( $owner ne '' ? " for group $owner" : '' )
        . " in $m->{wt_rel} ($m->{branch} from $fixbr, files: @{$bare}). Work and 'aapp commit' there; '$m->{retry}' lands it on $fixbr as one commit." );
    AAPP::Issue::group_hint( $plans, @{$bare} ) if $owner eq '';
    AAPP::HookDispatcher::dispatch_hook( 'post-issue', '{"command": "issue", "event": "fix", "issue_id": ' . AAPP::JSON::json_str("#$n")
        . ', "worktree": ' . AAPP::JSON::json_str($gwt) . ', "branch": ' . AAPP::JSON::json_str( $m->{branch} ) . '}' );
    AAPP::Issue::fix_handover($n);
    return RETURN_OK;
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
