package AAPP::T::Actions::E2;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Path     ();
use POSIX          ();
use AAPP::Config    ();
use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Epoch E2: activation in the single checkout (planWorktrees off), on the action worker's one copy of the
# prepared repository. Inventories: .plans/pickup/salvage/freeze-start.md, active.md.

# Usage     : my $text = buffer($self [, $dir])
# Purpose   : The active buffer of the checkout (or of the worktree at $dir).
# Returns   : Its value; undef when the file is missing.
sub buffer
{
    my ( $self, $dir, $name ) = @_;
    my $path = AAPP::T::Actions::E1::git_out( $self, ( defined $dir ? ( '-C', $dir ) : () ), 'rev-parse', '--path-format=absolute', '--git-path', $name // 'aapp_active_plan' );
    return -f $path ? AAPP::Tests::read_text($path) =~ s/\s+\z//r : undef;
}

# Usage     : my $p = ready_plan($self, 'fs-base', 'l02.py' [, commit => 0])
# Purpose   : Drafts a plan targeting src/<target>, its questions ticked, committed unless commit is 0.
# Returns   : { id, file }.
sub ready_plan
{
    my ( $self, $slug, $target, %opt ) = @_;
    my $id   = AAPP::T::Actions::E0::draft( $self, $slug );
    my $file = AAPP::T::Actions::E0::plan_file($id);
    if ( $opt{commit} // 1 ) {
        AAPP::T::Actions::E0::prep( $self, $id, $target );
    } else {
        AAPP::T::Actions::E0::prep_edit( $id, $target );
    }
    return { id => $id, file => $file };
}

# Usage     : my $status = status_of($text)
# Purpose   : A plan's Status field, read through AAPP::Doc::Plan.
# Returns   : The value, or ''.
sub status_of { my ($text) = @_; return AAPP::Tests::text_value( $text, 'Status' ) // ''; }

# Start in the single checkout (inventory .plans/pickup/salvage/start.md), on the seeded Pool S plans:
# P-1 (src/s01.py, README.md), P-3 (src/s01.py), P-4 (src/s03.py, README.md).

# Usage     : my $c = start_case($self, 'P-3' [, $dir])
# Purpose   : Starts a plan (from $dir when given) and records what the start changed.
# Returns   : { call, id, text, same (the file unchanged), head_same (no plans commit), buffer (after), buffer_same,
#             scratch (the scratch file's text after, undef when missing), scratch_same }.
sub start_case
{
    my ( $self, $id, $dir ) = @_;
    my $file    = AAPP::T::Actions::E0::plan_file($id);
    my $before  = AAPP::Tests::plan_text($file);
    my $sbefore = scratch_text($id);
    my $head   = AAPP::T::Actions::E1::git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' );
    my $buf    = buffer($self) // '';
    my $call   = defined $dir ? $self->in_dir( $dir, sub { $self->verb_call( 'start', $id ) } ) : $self->verb_call( 'start', $id );
    my $text   = AAPP::Tests::plan_text($file);
    my $after  = buffer($self);
    return {
        call        => $call,
        id          => $id,
        text        => $text,
        same        => $text eq $before ? 1 : 0,
        head_same   => AAPP::T::Actions::E1::git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' ) eq $head ? 1 : 0,
        buffer      => $after,
        buffer_same => ( $after // '' ) eq $buf ? 1 : 0,
        scratch      => scratch_text($id),
        scratch_same => ( scratch_text($id) // "\0" ) eq ( $sbefore // "\0" ) ? 1 : 0,
    };
}

# Usage     : my $text = scratch_text('P-3')
# Purpose   : A plan's scratch file's text (AAPP::Tests::scratch_read, the one reader).
# Returns   : Its text; undef when the file is missing.
sub scratch_text { my ($id) = @_; return AAPP::Tests::scratch_read($id); }

# Usage     : scratch_write('P-3', $text)
# Purpose   : Writes a plan's scratch file, as an agent's notes, its folder made when missing.
# Returns   : 1
sub scratch_write
{
    my ( $id, $text ) = @_;
    my $f = AAPP::Tests::scratch_file($id);
    File::Path::make_path( File::Basename::dirname($f) );
    AAPP::Tests::write_text( $f, $text );
    return 1;
}

# Usage     : my $inner = protocol_inner($text)
# Purpose   : The text between a plan's protocol markers (the first pair).
# Returns   : The text; undef when the plan has no marker pair.
sub protocol_inner
{
    my ($text) = @_;
    return $text =~ /^<!-- AAPP-PROTOCOL:START[^\n]*\n(.*?)^<!-- AAPP-PROTOCOL:END -->$/ms ? $1 : undef;
}

# Usage     : my $inner = kit_invariants($kit_dir)
# Purpose   : What start fills between a plan's markers: the invariants' version line, then the lines
#             between the markers of the kit's templates/checklists/execution-invariants.md.
# Returns   : The text.
sub kit_invariants
{
    my ($kit) = @_;
    my $tpl = AAPP::Tests::read_text("$kit/templates/checklists/execution-invariants.md");
    my ($version) = $tpl =~ /<!-- AAPP-PROTOCOL:START (\S+) -->/;
    return "<!-- AAPP-INVARIANTS $version -->\n" . protocol_inner($tpl);
}

# Usage     : my ($results, $facts) = cases(%cases)
# Purpose   : Cases as an action's named calls and their facts (each case less its call).
# Returns   : (\%results, \%facts).
sub cases { my (%c) = @_; return AAPP::T::Actions::E1::split_cases(%c); }

# Usage     : my $id = frozen_plan($self, 'still-draft', [@targets] [, freeze => 0])
# Purpose   : Drafts a plan whose Target Files are the paths given, its questions ticked, frozen unless
#             freeze is 0.
# Returns   : The Plan ID.
sub frozen_plan
{
    my ( $self, $slug, $targets, %opt ) = @_;
    my $id   = AAPP::T::Actions::E0::draft( $self, $slug );
    my $file = AAPP::T::Actions::E0::plan_file($id);
    AAPP::Tests::plan_change( $file, sub { AAPP::T::Actions::E0::targets_to( $_[0], $targets, 'Target.' ); return AAPP::T::Actions::E0::tick_questions( $_[0] ); } );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "prep $id" );
    AAPP::T::Actions::E0::verb_ok( $self, 'freeze', $id ) if $opt{freeze} // 1;
    return $id;
}

AAPP::Tests::register_action(
    'A045',
    epoch => 'E2',
    pools => [ 'L', 'S' ],
    code  => sub {
        my ($self) = @_;
        return AAPP::T::Actions::E1::in_repo(
            $self,
            sub {
                my %c = (
                    unfrozen => start_case( $self, frozen_plan( $self, 'still-draft', ['src/l06.py'], freeze => 0 ) ),
                    planning => start_case( $self, 'P-3', '.plans' ),
                );
                my ( $r, $f ) = cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A046',
    epoch => 'E2',
    pools => ['S'],
    code  => sub {
        my ($self) = @_;
        return AAPP::T::Actions::E1::in_repo(
            $self,
            sub {
                my $sha = AAPP::T::Actions::E1::git_out( $self, 'rev-parse', '--short', 'HEAD' );
                my $br  = AAPP::T::Actions::E1::git_out( $self, 'rev-parse', '--abbrev-ref', 'HEAD' );
                $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'off' );
                my $count = sub { return scalar( () = AAPP::T::Actions::E1::git_out( $self, 'worktree', 'list', '--porcelain' ) =~ /^worktree /mg ); };
                my $before = $count->();
                my ( $r, $f ) = cases( start => start_case( $self, 'P-1' ) );
                $f->{start} = { %{ $f->{start} }, %{ AAPP::T::Actions::E1::plans_head($self) }, sha => $sha, branch => $br, workspace => -e '.workspace/P1' ? 1 : 0,
                    worktrees_before => $before, worktrees => $count->(), setting => AAPP::T::Actions::E1::git_out( $self, 'config', 'aapp.planWorktrees' ) };
                return { results => $r, facts => $f };
            }
        );
    }
);

# HEAD advances (a commit to P-1's src/s01.py), then P-1 is started again.
AAPP::Tests::register_action(
    'A047',
    epoch   => 'E2',
    depends => ['A046'],
    pools   => ['S'],
    code    => sub {
        my ($self) = @_;
        return AAPP::T::Actions::E1::in_repo(
            $self,
            sub {
                AAPP::T::Actions::E0::append( 'src/s01.py', '# advance head' );
                $self->ok_cmd( 'git', 'commit', '-qam', 'advance head', '--no-verify' );
                my $pf = AAPP::T::Actions::E0::plan_file('P-1');
                my $block = sub {
                    my ($inner) = @_;
                    AAPP::Tests::plan_hand_edit( $pf, AAPP::Tests::plan_text($pf) =~ s/^(<!-- AAPP-PROTOCOL:START[^\n]*\n).*?^(<!-- AAPP-PROTOCOL:END -->)$/$1$inner$2/msr );
                    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'protocol block of P-1', '--no-verify' );
                };
                $block->("<!-- AAPP-INVARIANTS v0.0.1 -->\n> 1. Old rule.\n");
                scratch_write( 'P-1', "# notes\n" );
                my %c = ( restart => start_case( $self, 'P-1' ) );
                $block->('');
                unlink( AAPP::Tests::scratch_file('P-1') );
                $c{restart_bare} = start_case( $self, 'P-1' );
                my ( $r, $f ) = cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# Overlap with P-1 in development: P-3 shares the code file src/s01.py; P-4 shares only README.md.
AAPP::Tests::register_action(
    'A048',
    epoch   => 'E2',
    depends => ['A046'],
    pools   => ['S'],
    code    => sub {
        my ($self) = @_;
        return AAPP::T::Actions::E1::in_repo(
            $self,
            sub {
                my %c = ( shared_code => start_case( $self, 'P-3' ) );
                $c{shared_doc} = start_case( $self, 'P-4' );
                AAPP::T::Actions::E0::verb_ok( $self, 'active', 'P-1' );
                my ( $r, $f ) = cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# Pending fixes (P-58, #103): two hand-written blockers, #80 on a plan's code file and #81 on CHANGELOG.md,
# queued, then #80 promoted, the plan started, sent back to Refining, re-frozen, #80 requeued and the plan
# started again. The ledgers are set back after.
AAPP::Tests::register_action(
    'A052',
    epoch => 'E2',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return AAPP::T::Actions::E1::in_repo(
            $self,
            sub {
                my $day      = POSIX::strftime( '%Y-%m-%d', localtime );
                my $issues   = AAPP::Tests::read_text('.plans/ISSUES.md');
                my $roadmap  = AAPP::Tests::read_text('.plans/issues_road_map.md');
                my $incub    = AAPP::Config::issue_status_render('incubated');
                my $planned  = AAPP::Config::issue_status_render('planned');
                my @rows     = ( "| #80 | `High` | `CORE` | $day | `src/l05.py` | Q breaks. |  | $incub |  |", "| #81 | `High` | `CORE` | $day | `CHANGELOG.md` | Log breaks. |  | $incub |  |" );
                my $ledger   = $issues =~ s/(\n\| :---[^\n]*\n)/$1 . join( "\n", @rows ) . "\n"/er;
                my $queue    = $roadmap =~ s/^(## 🧱 Plan Blockers\n)/$1- [ ] #80 -> Q breaks. (blocks P-1)\n- [ ] #81 -> Log breaks. (blocks P-1)\n/mr;
                AAPP::Tests::write_text( '.plans/ISSUES.md', $ledger );
                AAPP::Tests::write_text( '.plans/issues_road_map.md', $queue );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: blockers #80 #81' );
                my $id = frozen_plan( $self, 'queued-a', [ 'src/l05.py', 'CHANGELOG.md', '.agents/CODEMAP.md' ] );
                my %c  = ( pending => start_case( $self, $id ) );

                AAPP::Tests::write_text( '.plans/ISSUES.md', $ledger =~ s/^(\| #80 .*)\Q$incub\E/$1$planned/mr );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'promote #80' );
                $c{promoted} = start_case( $self, $id );

                AAPP::T::Actions::E0::verb_ok( $self, 'active', 'clear' );
                my $file = AAPP::T::Actions::E0::plan_file($id);
                AAPP::T::Actions::E1::set_status( $file, '📝 Refining' );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "re-scope $id" );
                AAPP::T::Actions::E0::verb_ok( $self, 'freeze', $id );
                AAPP::Tests::write_text( '.plans/ISSUES.md', $ledger );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'requeue #80' );
                $c{restart} = start_case( $self, $id );

                AAPP::Tests::write_text( '.plans/ISSUES.md', $issues );
                AAPP::Tests::write_text( '.plans/issues_road_map.md', $roadmap );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: blockers #80 #81 removed' );

                # Blocked On names only a closed issue (#79, in no ledger row): start unblocks it first (#272).
                my $closed = frozen_plan( $self, 'closed-block', ['src/closed_block.py'] );
                my $cf     = AAPP::T::Actions::E0::plan_file($closed);
                AAPP::Tests::plan_change( $cf, sub {
                    $_[0]->set_header( 'Status', AAPP::Config::plan_status_render('blocked') );
                    return $_[0]->set_header( 'Blocked On', AAPP::Doc::Head::blocked_on_render( ['#79'], '🔷 Frozen', '' ) );
                } );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "block $closed on closed #79" );
                $c{closed_block} = start_case( $self, $closed );
                AAPP::T::Actions::E0::verb_ok( $self, 'active', 'P-1' );
                my ( $r, $f ) = cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# The protocol block at start (P-152): a frozen plan whose block holds older invariants, and a frozen
# plan without its marker pair whose scratch file holds notes. Both are taken out of development after.
AAPP::Tests::register_action(
    'A054',
    epoch => 'E2',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return AAPP::T::Actions::E1::in_repo(
            $self,
            sub {
                my $full = frozen_plan( $self, 'full-block', ['src/l07.py'] );
                my $ff   = AAPP::T::Actions::E0::plan_file($full);
                AAPP::Tests::plan_hand_edit( $ff, AAPP::Tests::plan_text($ff) =~ s/(<!-- AAPP-PROTOCOL:START[^\n]*\n)/$1> ### Old invariants\n> 1. Old rule.\n/r );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "old block in $full" );
                my %c = ( full => start_case( $self, $full ) );
                AAPP::T::Actions::E0::verb_ok( $self, 'active', 'clear' );

                my $bare = frozen_plan( $self, 'no-markers', ['src/l08.py'] );
                my $bf   = AAPP::T::Actions::E0::plan_file($bare);
                AAPP::Tests::plan_hand_edit( $bf, AAPP::Tests::plan_text($bf) =~ s/^<!-- AAPP-PROTOCOL:(?:START[^\n]*|END -->)\n//mgr );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "no markers in $bare" );
                scratch_write( $bare, "# notes\n" );
                $c{bare} = start_case( $self, $bare );
                unlink( AAPP::Tests::scratch_file($bare) );

                AAPP::T::Actions::E1::set_status( $ff, '📝 Refining' );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "re-scope $full" );
                unlink( AAPP::Tests::scratch_file($full) );
                AAPP::T::Actions::E0::verb_ok( $self, 'active', 'P-1' );
                my ( $r, $f ) = cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# A linked worktree holds P-1 (removed after; P-1 bound here again).
AAPP::Tests::register_action(
    'A053',
    epoch   => 'E2',
    depends => ['A046'],
    pools   => ['S'],
    code    => sub {
        my ($self) = @_;
        return AAPP::T::Actions::E1::in_repo(
            $self,
            sub {
                my $wt = "$self->{dir}/start_wt";
                $self->ok_cmd( 'git', 'worktree', 'add', '-q', '-b', 'feat/start-wt', $wt );
                AAPP::T::Actions::E0::verb_ok( $self, 'active', 'clear' );
                $self->in_dir( $wt, sub { AAPP::T::Actions::E0::verb_ok( $self, 'active', 'P-1' ) } );
                my ( $r, $f ) = cases( elsewhere => start_case( $self, 'P-1' ) );
                $self->ok_cmd( 'git', 'worktree', 'remove', '--force', $wt );
                $self->ok_cmd( 'git', 'branch', '-D', 'feat/start-wt' );
                AAPP::T::Actions::E0::verb_ok( $self, 'active', 'P-1' );
                return { results => $r, facts => $f };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A049',
    epoch => 'E2',
    pools => [ 'L', 'I' ],
    code  => sub {
        my ($self) = @_;
        return AAPP::T::Actions::E1::in_repo(
            $self,
            sub {
                my ( %r, %f );
                # An open question: refused, the plan and the buffer untouched.
                my $open = AAPP::T::Actions::E0::draft( $self, 'open-questions' );
                my $of   = AAPP::T::Actions::E0::plan_file($open);
                my ( $text, $buf ) = ( AAPP::Tests::plan_text($of), buffer($self) );
                $r{open} = $self->verb_call( 'freeze-start', $open );
                $f{open} = { same => AAPP::Tests::plan_text($of) eq $text ? 1 : 0, buffer_same => ( buffer($self) // '' ) eq ( $buf // '' ) ? 1 : 0 };

                # The happy path, its Base recorded from the checkout's HEAD.
                my $ready = ready_plan( $self, 'ready-plan', 'l01.py' );
                my $sha   = AAPP::T::Actions::E1::git_out( $self, 'rev-parse', '--short', 'HEAD' );
                my $br    = AAPP::T::Actions::E1::git_out( $self, 'rev-parse', '--abbrev-ref', 'HEAD' );
                $r{ready} = $self->verb_call( 'freeze-start', $ready->{id} );
                $text     = AAPP::Tests::plan_text( $ready->{file} );
                $f{ready} = { id => $ready->{id}, text => $text, buffer => buffer($self), sha => $sha, branch => $br, scratch => scratch_text( $ready->{id} ),
                    %{ AAPP::T::Actions::E1::plans_head($self) } };

                # The same plan again, now in development.
                $r{again} = $self->verb_call( 'freeze-start', $ready->{id} );
                $f{again} = { same => AAPP::Tests::plan_text( $ready->{file} ) eq $text ? 1 : 0 };

                # A Target File in a queued Plan Blocker (#3 on src/i01.py, Pool I).
                my $queued = ready_plan( $self, 'fs-queued', 'i01.py' );
                $text = AAPP::Tests::plan_text( $queued->{file} );
                $r{queued} = $self->verb_call( 'freeze-start', $queued->{id} );
                $f{queued} = { same => AAPP::Tests::plan_text( $queued->{file} ) eq $text ? 1 : 0 };

                # Uncommitted plan edits: refused, nothing committed; the edit is dropped after.
                my $unc  = ready_plan( $self, 'fs-uncommitted', 'l04.py', commit => 0 );
                my $head = AAPP::T::Actions::E1::git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' );
                $text = AAPP::Tests::plan_text( $unc->{file} );
                $r{uncommitted} = $self->verb_call( 'freeze-start', $unc->{id} );
                my $after = AAPP::Tests::plan_text( $unc->{file} );
                $f{uncommitted} = { same => $after eq $text ? 1 : 0, head_same => AAPP::T::Actions::E1::git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' ) eq $head ? 1 : 0, status => status_of($after) };
                AAPP::T::Actions::E0::restore_committed( $self, $unc->{file} );

                # With plan worktrees on (set back after): the worktree, its links, Worktree and Base.
                $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'on' );
                my $wt = ready_plan( $self, 'fs-worktree', 'l03.py' );
                $r{worktree} = $self->verb_call( 'freeze-start', $wt->{id} );
                $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'off' );
                my $dir = '.workspace/P' . AAPP::T::Actions::E1::num( $wt->{id} );
                $f{worktree} = { id => $wt->{id}, slug => $wt->{file} =~ s{.*/P[0-9]+-}{}r =~ s/\.md\z//r, text => AAPP::Tests::plan_text( $wt->{file} ), link => -l "$dir/.plans" ? 1 : 0, buffer => -d $dir ? buffer( $self, $dir ) : undef };

                my $blk = ready_plan( $self, 'fs-blocked', 'l05.py' );
                AAPP::Tests::plan_change( $blk->{file}, sub { $_[0]->set_header( 'Status', '🟥 BLOCKED' ); $_[0]->set_header( 'Blocked On', '#10 (was 🟣 Under Review)' ); } );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fs blocked fixture' );
                my $blk_before = AAPP::Tests::plan_text( $blk->{file} );
                $r{blocked} = $self->verb_call( 'freeze-start', $blk->{id} );
                $f{blocked} = { same => AAPP::Tests::plan_text( $blk->{file} ) eq $blk_before ? 1 : 0 };
                return { results => \%r, facts => \%f };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A050',
    epoch => 'E2',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return AAPP::T::Actions::E1::in_repo(
            $self,
            sub {
                my $pa = AAPP::T::Actions::E0::draft( $self, 'plan-a' );
                my $pb = AAPP::T::Actions::E0::draft( $self, 'plan-b' );
                my ( %r, %f );
                $r{bind} = $self->verb_call( 'active', $pa );
                $r{show} = $self->verb_call('active');
                $f{bound} = buffer($self);
                $self->verb_call( 'active', $pb );
                $r{swap} = $self->verb_call( 'active', 'swap' );
                $f{swap}  = { buffer => buffer($self), prev => buffer( $self, undef, 'aapp_active_plan.prev' ) };
                $r{clear} = $self->verb_call( 'active', 'clear' );
                $f{clear} = { buffer => buffer($self), prev => buffer( $self, undef, 'aapp_active_plan.prev' ) };
                $self->verb_call( 'active', $pa );
                $r{unknown} = $self->verb_call( 'active', 'P-999' );
                $f{unknown} = buffer($self);

                # A linked worktree holds plan A (the worktree is removed after).
                my $wt = "$self->{dir}/active_wt";
                $self->ok_cmd( 'git', 'worktree', 'add', '-q', '-b', 'feat/active-wt', $wt );
                $self->verb_call( 'active', 'clear' );
                my $held = $self->in_dir( $wt, sub { $self->verb_call( 'active', $pa ) } );
                $self->verb_call( 'active', 'clear' );
                $r{elsewhere} = $self->verb_call( 'active', $pa );
                $f{elsewhere} = { held => $held->{exit}, buffer => buffer($self) };

                # Plan A in development but held there: not auto-discovered here.
                my $af = AAPP::T::Actions::E0::plan_file($pa);
                AAPP::T::Actions::E1::set_status( $af, '⚡ In Development' );
                $r{discover} = $self->verb_call('active');
                AAPP::T::Actions::E0::restore_committed( $self, $af );
                $self->ok_cmd( 'git', 'worktree', 'remove', '--force', $wt );
                $self->ok_cmd( 'git', 'branch', '-D', 'feat/active-wt' );
                $f{a} = $pa;
                $f{b} = $pb;
                return { results => \%r, facts => \%f };
            }
        );
    }
);

1;
