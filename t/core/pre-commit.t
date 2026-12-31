package AAPP::T::Core::PreCommit;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Copy ();
use File::Path      ();
use AAPP::Doc::Plan ();
use AAPP::Tests     ();
use AAPP::Hooks::PreCommit ();

# Each test_<name> sub is described by its line in lib/docs/core/pre-commit.md. Run alone: prove -l t/core/pre-commit.t
# Standard fixtures are built through AAPP::Doc::Plan's renderers; the hand-edit inputs (a target line in
# each shape an agent writes, a hand edit to a locked section) stay literal on purpose: they are what the
# hook reads.

our $SECTION4 = '## 💥 4. Blast Radius & System Boundaries';

# A counter that makes every changelog bump and file touch a change.
my $STAMP = 0;

# Usage     : fixture($self)
# Purpose   : The repository every test starts in (see build_repo).
# Returns   : 1
sub fixture { my ($self) = @_; return build_repo($self); }

# Usage     : build_repo($self)
# Purpose   : In the current directory: a repository on main with src/a.py, src/secret.py and CHANGELOG.md
#             committed, and the kit's pre-commit hook with its two libraries in .git/hooks.
# Returns   : 1
sub build_repo
{
    my ($self) = @_;
    $self->init_repo();
    File::Path::make_path( 'src', '.plans/current' );
    AAPP::Tests::write_text( 'src/a.py',      "x=1\n" );
    AAPP::Tests::write_text( 'src/secret.py', "secret=1\n" );
    AAPP::Tests::write_text( 'CHANGELOG.md',  "# CL\n" );
    $self->ok_cmd( 'git', 'add', '-A' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'init' );
    $self->ok_cmd( 'git', 'branch', '-M', 'main' );
    $self->hookless();
    return 1;
}

# Usage     : my $r = hook_call($self)
# Purpose   : Runs AAPP::Hooks::PreCommit on what is staged, in a fork, as git runs the hook before a
#             commit, with the repository's log watched.
# Returns   : The call result; exit is the hook's return value.
sub hook_call
{
    my ($self) = @_;
    watch_log($self);
    my $r = $self->perl_call( {}, 'AAPP::Hooks::PreCommit', 'run', 'AAPP::Hooks::PreCommit' );
    $r->{exit} = $r->{ret}[0] // 1;
    return $r;
}

# Usage     : watch_log($self)
# Purpose   : Watches the log of the repository the test is in, turning it on there the first time.
# Returns   : 1
sub watch_log
{
    my ($self) = @_;
    my $log = ( AAPP::Tests::common_dir_of('.') // '' ) . "/$AAPP::Tests::LOG_FILE_NAME";
    $self->enable_log('.') if !grep { $_ eq $log } @{ $self->{logs} // [] };
    return 1;
}

# Usage     : verb_ok($self, 'active', 'P-20')
# Purpose   : Runs a verb that must succeed.
# Returns   : The call result; dies naming the verb and its output when it fails.
sub verb_ok
{
    my ( $self, @args ) = @_;
    my $r = $self->verb_call(@args);
    $self->true_or_die( $r->{exit} == 0, "aapp @args exits 0", "exit $r->{exit}: $r->{out}$r->{err}" );
    return $r;
}

# Usage     : verb_fails($self, 'pause', 'resume')
# Purpose   : Runs a verb that must fail.
# Returns   : The call result; dies naming the verb when it succeeds.
sub verb_fails
{
    my ( $self, @args ) = @_;
    my $r = $self->verb_call(@args);
    $self->true_or_die( $r->{exit} != 0, "aapp @args fails", $r->{out} . $r->{err} );
    return $r;
}

# Usage     : fresh($self, $name, sub { ... })
# Purpose   : Builds another such repository in ./<name> and runs the code there.
# Returns   : What the code returns.
sub fresh
{
    my ( $self, $name, $code ) = @_;
    my $dir = Cwd::getcwd() . "/$name";
    File::Path::make_path($dir);
    return $self->in_dir( $dir, sub { build_repo($self); $code->() } );
}

# Usage     : plan($name, $body)
# Purpose   : Writes a plan from a §4 body: its leading '* **Field:**' lines go above the §4 heading, as a header.
# Returns   : 1
sub plan
{
    my ( $name, $body ) = @_;
    my ( @header, @rest );
    foreach my $line ( split( /\n/, $body ) ) {
        if ( !@rest && ( $line =~ /^\* \*\*[^*]+:\*\*/ || index( $line, '<!-- AAPP-PROTOCOL:' ) == 0 ) ) {
            push @header, $line;
        } else {
            push @rest, $line;
        }
    }
    return plan_full( $name, join( "\n", @header, $SECTION4, @rest ) . "\n" );
}

# Usage     : plan_full($name, $text)
# Purpose   : Writes a plan as given, as an agent's hand edit leaves it (through AAPP::Doc's save). A text
#             without a title gets a plan title naming its Plan ID; one without protocol lines gets the plan
#             template's, before its first section.
# Returns   : 1
sub plan_full
{
    my ( $name, $text ) = @_;
    if ( substr( $text, 0, 2 ) ne '# ' ) {
        my $id = $text =~ /^\* \*\*Plan ID:\*\* (\S+)/m ? $1 : 'P-0';
        $text = "# 🗺️ Plan $id: Fixture\n$text";
    }
    if ( index( $text, $AAPP::Doc::Head::PROTOCOL_MARK ) < 0 ) {
        my $seed = join( '', map {"$_\n"} AAPP::Tests::protocol_seed('plan') );
        $text =~ s/^(?=## )/$seed/m or $text .= $seed;
    }
    AAPP::Tests::plan_hand_edit( ".plans/current/$name", $text );
    return 1;
}

# Usage     : my $body = radius_body(\@fields, [ $path, $why ], …, oob => [ [ $path, $why ] ])
# Purpose   : A §4 body built through AAPP::Doc::Plan's renderers: header fields, the Target Files and Out
#             of Bounds lists, and an end heading.
# Returns   : The text.
sub radius_body
{
    my ( $fields, $targets, $oob ) = @_;
    my @lines = map { AAPP::Tests::field_line( @{$_} ) } @{$fields};
    push @lines, $AAPP::Doc::Targets::TARGETS_HEADING, map { AAPP::Doc::Targets::target_render( { path => $_->[0], why => $_->[1] } ) } @{$targets};
    push @lines, $AAPP::Doc::Targets::OOB_HEADING, map { AAPP::Doc::Targets::target_render( { path => $_->[0], why => $_->[1] } ) } @{ $oob // [] };
    return join( '', map {"$_\n"} @lines, '## end' );
}

# Usage     : simple_plan($target, $oob)
# Purpose   : A plan without header: one target and, when given, one Out of Bounds file.
# Returns   : 1
sub simple_plan
{
    my ( $target, $oob ) = @_;
    return plan( 'p.md', radius_body( [], [ [ $target, 'target' ] ], defined $oob ? [ [ $oob, 'excluded' ] ] : [] ) );
}

# Usage     : dev_plan($name, $id, $target)
# Purpose   : A plan in development with one target.
# Returns   : 1
sub dev_plan
{
    my ( $name, $id, $target ) = @_;
    return plan( $name, radius_body( [ [ 'Plan ID', $id ], [ 'Status', '⚡ In Development' ] ], [ [ $target, 'target' ] ] ) );
}

# Usage     : append($file, $text)
# Purpose   : Appends text to a file, creating it and its folder.
# Returns   : 1
sub append
{
    my ( $file, $text ) = @_;
    my ($dir) = $file =~ m{^(.*)/};
    File::Path::make_path($dir) if defined $dir;
    AAPP::Tests::write_text( $file, AAPP::Tests::read_text($file) . $text );
    return 1;
}

# Usage     : bump()
# Purpose   : Adds a changelog line.
# Returns   : 1
sub bump { $STAMP++; return append( 'CHANGELOG.md', "- bump $$ $STAMP\n" ); }

# Usage     : my $r = commit_says($self, $label, 'PASS'|'BLOCK', $message, $pattern)
# Purpose   : Commits what is staged; the outcome must match, and the output hold the pattern when given.
# Returns   : The command's result, its streams together in 'all'.
sub commit_says
{
    my ( $self, $label, $want, $message, $pattern ) = @_;
    watch_log($self);
    my $r = $self->commit_with_hooks( { msg => $message } );
    $r->{all} = $r->{out} . $r->{err};
    my $got = $r->{exit} == 0 ? 'PASS' : 'BLOCK';
    $self->true_or_die( $got eq $want, "$label: want $want", "got $got\n$r->{all}" );
    $self->match_or_die( $r->{all}, qr/$pattern/i, "$label: the output" ) if defined $pattern && $pattern ne '';
    return $r;
}

# Usage     : clean($self)
# Purpose   : Drops what is staged and changed, and untracked files outside .plans.
# Returns   : 1
sub clean
{
    my ($self) = @_;
    $self->run_cmd( 'git', 'reset', '-q' );
    $self->run_cmd( 'git', 'checkout', '-q', '.' );
    $self->run_cmd( 'git', 'clean', '-qfd', '-e', '.plans' );
    return 1;
}

# Usage     : stage($self, @files)
# Purpose   : Stages changes to the files (created when missing) with a changelog line.
# Returns   : 1
sub stage
{
    my ( $self, @files ) = @_;
    bump();
    foreach my $file (@files) {
        $STAMP++;
        if ( -e $file ) {
            append( $file, "# touch $STAMP\n" );
        } else {
            append( $file, "x=1\n" );
        }
    }
    $self->run_cmd( 'git', 'add', 'CHANGELOG.md', @files );
    return 1;
}

# Usage     : my $r = check($self, $label, 'PASS'|'BLOCK', @files)
# Purpose   : Stages changes to the files with a changelog line, runs the hook on them, then cleans up.
# Returns   : The hook's call result; dies when the outcome differs.
sub check
{
    my ( $self, $label, $want, @files ) = @_;
    stage( $self, @files );
    my $r   = hook_call($self);
    my $got = $r->{exit} == 0 ? 'PASS' : 'BLOCK';
    clean($self);
    $self->true_or_die( $got eq $want, "$label: want $want", "got $got\n" . join( "\n", grep {/❌|Staged file/} split( /\n/, $r->{out} . $r->{err} ) ) );
    return $r;
}

sub test_spaced_target_path
{
    my ($self) = @_;
    simple_plan('src/my dir/c.py');
    append( 'src/my dir/c.py', "z=1\n" );
    check( $self, 'a spaced target path', 'PASS', 'src/my dir/c.py' );
    return 1;
}

sub test_target_line_parsing
{
    my ($self) = @_;
    plan( 'p.md', <<'EOF' );
### 📂 Target Files (Modifications & Additions)
- [ ] `src/a.py` -> Refactor to use `src/legacy/old.py` helper.
- [ ] NEW FILE -> `src/new_mod.py` -> Fresh helper.
- [ ] `NEW FILE` -> `src/backticked_new.py` -> Fresh component.
- [ ] `MODIFY` -> `src/modified_target.py` -> Modify component.
### 🛑 Out of Bounds (Do Not Touch)
## end
EOF
    append( 'src/legacy/old.py', "w=1\n" );
    check( $self, 'a path named only in prose', 'BLOCK', 'src/legacy/old.py' );
    check( $self, 'the target itself',          'PASS',  'src/a.py' );
    check( $self, 'NEW FILE resolves to the path',             'PASS', 'src/new_mod.py' );
    check( $self, 'a backticked NEW FILE resolves to the path', 'PASS', 'src/backticked_new.py' );
    check( $self, 'a backticked MODIFY resolves to the path',   'PASS', 'src/modified_target.py' );
    return 1;
}

sub test_concurrent_plans_and_shared_docs
{
    my ($self) = @_;
    plan( 'a.md', "### 📂 Target Files (Modifications & Additions)\n- [ ] `src/a.py` -> change a\n### 🛑 Out of Bounds (Do Not Touch)\n- [ ] `src/b.py` -> belongs to plan B\n## end\n" );
    plan( 'b.md', "### 📂 Target Files (Modifications & Additions)\n- [ ] `src/b.py` -> change b\n### 🛑 Out of Bounds (Do Not Touch)\n## end\n" );
    check( $self, 'CHEATSHEET.md is an anchor', 'PASS', 'CHEATSHEET.md' );
    check( $self, 'COOKBOOK.md is an anchor',   'PASS', 'COOKBOOK.md' );
    check( $self, 'docs/ is shared',            'PASS', 'docs/concepts/arch.md' );
    AAPP::Tests::write_text( '.git/aapp_active_plan', "b\n" );
    check( $self, "plan b's target despite plan a's Out of Bounds", 'PASS',  'src/b.py' );
    my $r = check( $self, 'a file in no plan', 'BLOCK', 'src/c.py' );
    $self->event_or_die( $r, 'guard', 'check', decision => 'deny', path => 'src/c.py', reason => 'undeclared_target' );
    unlink('.git/aapp_active_plan') or die "cannot remove the buffer: $!\n";
    check( $self, 'two plans in development, no binding', 'BLOCK', 'src/b.py' );
    return 1;
}

sub test_own_out_of_bounds_wins
{
    my ($self) = @_;
    simple_plan( 'src/', 'src/secret.py' );
    my $r = check( $self, 'own Out of Bounds over a broad target', 'BLOCK', 'src/secret.py' );
    $self->event_or_die( $r, 'guard', 'check', decision => 'deny', path => 'src/secret.py', reason => 'out_of_bounds' );
    $r = check( $self, 'another file under the target', 'PASS', 'src/ok.py' );
    $self->event_or_die( $r, 'guard', 'check', decision => 'allow', path => 'src/ok.py', reason => 'target' );
    return 1;
}

sub test_out_of_bounds_only_plan
{
    my ($self) = @_;
    plan( 'p.md', "### 📂 Target Files (Modifications & Additions)\n### 🛑 Out of Bounds (Do Not Touch)\n- [ ] `src/danger.py` -> strictly excluded\n## end\n" );
    my $r = check( $self, 'Out of Bounds without targets', 'BLOCK', 'src/danger.py' );
    $self->event_or_die( $r, 'guard', 'check', decision => 'deny', path => 'src/danger.py', reason => 'out_of_bounds' );
    $r = check( $self, 'an unrelated file', 'PASS', 'src/unrelated.py' );
    $self->event_or_die( $r, 'guard', 'check', decision => 'allow', path => 'src/unrelated.py', reason => 'oob_only' );
    return 1;
}

sub test_decides_from_text
{
    my ($self) = @_;
    my $text = <<"EOF";
# 🗺️ Plan P-9: text only
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->
$SECTION4
### 📂 Target Files (Modifications & Additions)
- [ ] `src/` -> the code
- [ ] `NEW FILE` -> `lib/new.pm` -> a new module
### 🛑 Out of Bounds (Do Not Touch)
- [ ] `src/secret.py` -> never
## ❓ 5. Open Questions
EOF
    my $outside = "$self->{scratch}/no-repository";
    File::Path::make_path($outside);
    my @staged = ( 'src/a.py', 'src/secret.py', 'lib/new.pm', 'lib/other.pm', 'README.md', '.plans/current/p.md' );
    my $decide = sub {
        my ( $plan, $opt ) = @_;
        my $got = $self->in_dir( $outside, sub { AAPP::Hooks::PreCommit::decide_boundary( $plan, \@staged, $opt ) } );
        return join( ' ', map {"$_->{path}=$_->{decision}:$_->{reason}"} @{$got} );
    };
    $self->eq_or_die( $decide->( $text, {} ),
        'src/a.py=allow:target src/secret.py=deny:out_of_bounds lib/new.pm=allow:target lib/other.pm=deny:undeclared_target README.md=allow:always_allowed .plans/current/p.md=allow:always_allowed',
        'each staged path decided from the plan text alone, with no repository' );
    $self->match_or_die( $decide->( $text, { granted => ['lib/other.pm'] } ), qr{lib/other\.pm=allow:target}, 'a granted path is a target' );
    $self->match_or_die( $decide->( $text, { mini => ['lib/other.pm'] } ), qr{lib/other\.pm=allow:mini}, 'a mini plan\'s path passes' );
    $self->match_or_die( $decide->( $text, { kit_mount => 1 } ), qr{\Asrc/a\.py=allow:kit_mount src/secret\.py=allow:kit_mount}, 'a commit inside a kit mount is not a code commit' );
    my $oob_only = "$SECTION4\n### 📂 Target Files (Modifications & Additions)\n### 🛑 Out of Bounds (Do Not Touch)\n- [ ] `src/secret.py` -> never\n## end\n";
    $self->match_or_die( $decide->( $oob_only, {} ), qr{src/a\.py=allow:oob_only src/secret\.py=deny:out_of_bounds}, 'a plan with Out of Bounds only' );
    return 1;
}

sub test_lock_takes_withdrawn_deviation
{
    my ($self) = @_;
    my $dev  = '- **DEV-1** 2026-12-29 · `src/a.py` · needed';
    my $lock = sub {
        my @docs = map { ( AAPP::Doc::Plan->from_text( "$SECTION4\n### Amendments\n$_\n## end\n", '' ) )[1] } @_;
        return AAPP::Hooks::PreCommit::_lock_amendments_only(@docs);
    };
    $self->eq_or_die( $lock->( $dev, "$dev — withdrawn: not needed" ), 1, 'in force to withdrawn' );
    $self->eq_or_die( $lock->( $dev, '' ), 0, 'taken away' );
    $self->eq_or_die( $lock->( $dev, ( $dev =~ s/needed/other/r ) . ' — withdrawn: no' ), 0, 'reworded while withdrawn' );
    $self->eq_or_die( $lock->( "$dev — withdrawn: no", $dev ), 0, 'back in force' );
    return 1;
}

sub test_blocked_plan_refused
{
    my ($self) = @_;
    plan( 'blocked.md', <<'EOF' );
* **Plan ID:** P-30
* **Status:** 🟥 BLOCKED
* **Blocked On:** BUG-042 (was ⚡ In Development)
### 📂 Target Files (Modifications & Additions)
- [ ] `src/blocked_target.py` -> would be allowed if not blocked
### 🛑 Out of Bounds (Do Not Touch)
## end
EOF
    my $r = check( $self, "a halted blocked plan's target (unbound)", 'BLOCK', 'src/blocked_target.py' );
    $self->event_or_die( $r, 'guard', 'check', decision => 'deny', reason => 'blocked' );
    AAPP::Tests::write_text( '.git/aapp_active_plan', 'P-30' );
    my $rb = check( $self, "bound blocked plan's target", 'BLOCK', 'src/blocked_target.py' );
    $self->event_or_die( $rb, 'guard', 'check', decision => 'deny', reason => 'blocked' );
    unlink('.git/aapp_active_plan');
    return 1;
}

sub test_implemented_plan_refused
{
    my ($self) = @_;
    plan( 'implemented.md', radius_body( [ [ 'Plan ID', 'P-31' ], [ 'Status', '🏁 Implemented' ] ], [ [ 'src/impl_target.py', 'target' ] ] ) );
    my $r = check( $self, "an implemented plan's target (unbound)", 'BLOCK', 'src/impl_target.py' );
    $self->event_or_die( $r, 'guard', 'check', decision => 'deny', reason => 'implemented' );
    AAPP::Tests::write_text( '.git/aapp_active_plan', 'P-31' );
    my $rb = check( $self, "bound implemented plan's target", 'BLOCK', 'src/impl_target.py' );
    $self->event_or_die( $rb, 'guard', 'check', decision => 'deny', reason => 'implemented' );
    $self->true_or_die( index( $rb->{out} . $rb->{err}, 'writes and commits no code' ) >= 0, 'the refusal says why', $rb->{out} . $rb->{err} );
    unlink('.git/aapp_active_plan');
    return 1;
}

sub test_blocked_plan_does_not_block_active_plan
{
    my ($self) = @_;
    plan( 'P30-blocked.md', <<'EOF' );
* **Plan ID:** P-30
* **Status:** 🟥 BLOCKED
* **Blocked On:** #286 (was 🟣 Under Review)
### 📂 Target Files (Modifications & Additions)
- [ ] `src/shared.py` -> blocked plan target
### 🛑 Out of Bounds (Do Not Touch)
## end
EOF
    plan( 'P31-active.md', <<'EOF' );
* **Plan ID:** P-31
* **Status:** ⚡ In Development
### 📂 Target Files (Modifications & Additions)
- [ ] `src/shared.py` -> active plan target
### 🛑 Out of Bounds (Do Not Touch)
## end
EOF
    AAPP::Tests::write_text( '.git/aapp_active_plan', 'P-31' );
    check( $self, 'active plan commits shared target despite pre-start blocked plan', 'PASS', 'src/shared.py' );
    AAPP::Tests::plan_write( '.plans/current/P30-blocked.md', <<'EOF' );
* **Plan ID:** P-30
* **Status:** 🟥 BLOCKED
* **Blocked On:** #286 (was ⚡ In Development)
### 📂 Target Files (Modifications & Additions)
- [ ] `src/shared.py` -> halted plan target
### 🛑 Out of Bounds (Do Not Touch)
## end
EOF
    check( $self, 'active plan commits shared target despite halted blocked plan', 'PASS', 'src/shared.py' );
    unlink('.git/aapp_active_plan');
    return 1;
}

sub test_pre_start_blocked_restricts_nothing
{
    my ($self) = @_;
    plan( 'P32-prestart.md', <<'EOF' );
* **Plan ID:** P-32
* **Status:** 🟥 BLOCKED
* **Blocked On:** #286 (was 🟣 Under Review)
### 📂 Target Files (Modifications & Additions)
- [ ] `src/prestart.py` -> pre-start blocked target
### 🛑 Out of Bounds (Do Not Touch)
## end
EOF
    check( $self, 'pre-start blocked plan restricts no unbound commit', 'PASS', 'src/prestart.py' );
    return 1;
}

sub test_hook_follows_adopter_statuses
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.planState.blocked',        '⛔|Halted|⛔ Halted|40' );
    $self->ok_cmd( 'git', 'config', 'aapp.planState.in-development', '🚧|Building|🚧 Building|30' );
    plan( 'halted.md', "* **Status:** ⛔ Halted\n* **Blocked On:** #1 (was 🚧 Building)\n### 📂 Target Files (Modifications & Additions)\n- [ ] `src/halted_target.py` -> halted\n### 🛑 Out of Bounds (Do Not Touch)\n## end\n" );
    check( $self, 'an adopter blocked status', 'BLOCK', 'src/halted_target.py' );
    unlink('.plans/current/halted.md') or die "cannot remove halted.md: $!\n";
    plan( 'building.md', "* **Plan ID:** P-40\n* **Status:** 🚧 Building\n### 📂 Target Files (Modifications & Additions)\n- [ ] `src/building_target.py` -> building\n### 🛑 Out of Bounds (Do Not Touch)\n## end\n" );
    check( $self, "an adopter in-development plan's target", 'PASS',  'src/building_target.py' );
    check( $self, 'an adopter in-development plan confines', 'BLOCK', 'src/elsewhere.py' );
    return 1;
}

sub test_project_files_not_parsed
{
    my ($self) = @_;
    my %broken = (
        'src/bad.sh'      => "if then\n",
        'src/bad.py'      => "def bad(: pass\n",
        'src/bad.php'     => "<?php function (\n",
        'schema/bad.json' => "{ \"a\": \n",
    );
    foreach my $file ( sort keys %broken ) {
        simple_plan($file);
        append( $file, $broken{$file} );
        check( $self, "a project's broken $file", 'PASS', $file );
    }
    return 1;
}

sub test_project_section_check_refuses
{
    my ($self) = @_;
    $self->git_or_die( 'unset hooksPath', AAPP::Git::Config::config_unset('core.hooksPath') );
    my @files = ( 'src/my dir/run.sh', 'src/café.sh', 'src/a.sh', 'src/z.sh', 'src/a "b".sh' );
    simple_plan('src/**');
    foreach my $hook (qw(aapp-pre-commit pre-commit)) {
        File::Copy::copy( "$self->{kit}/templates/$hook", ".git/hooks/$hook" ) or die "cannot copy $hook: $!\n";
        chmod( 0755, ".git/hooks/$hook" ) or die "cannot chmod $hook: $!\n";
    }
    append( '.git/hooks/pre-commit', <<'EOF' );
staged() {
    spec=$1; shift
    git -c core.quotePath=off diff --cached --name-only --diff-filter=ACMR -- "$spec" |
        while IFS= read -r f; do "$@" "$f" </dev/null || exit 1; done
}
staged '*.sh' sh -n || exit 1
staged '*.sh' sh -c 'cat >/dev/null; ! grep -q BAD "$1"' check || exit 1
EOF
    # Each case: what it shows, the files it stages with their texts, and the refusal (undef: it commits)
    my ( $spaced, $accent, $first, $last, $quoted ) = @files;
    foreach my $case (
        [ 'a broken script in a spaced path',               { $spaced => "if then\n" },                       qr{src/my dir/run\.sh.*syntax error}i ],
        [ 'a valid one',                                    { $spaced => "echo ok\n" },                       undef ],
        [ 'a broken script with an accented letter',        { $accent => "if then\n" },                       qr{src/café\.sh.*syntax error}i ],
        [ 'a valid one with an accented letter',            { $accent => "echo ok\n" },                       undef ],
        [ 'a bad file after one whose check reads input',   { $first => "echo ok\n", $last => "echo BAD\n" }, qr{\A} ],
        [ 'both good',                                      { $first => "echo ok\n", $last => "echo ok\n" },  undef ],
        [ 'a valid script with a quote in its name',        { $quoted => "echo ok\n" },                       qr{a \\"b\\"\.sh} ],
        )
    {
        my ( $label, $texts, $refusal ) = @{$case};
        File::Path::make_path('src/my dir');
        AAPP::Tests::write_text( $_, $texts->{$_} ) foreach sort keys %{$texts};
        bump();
        $self->ok_cmd( 'git', 'add', 'CHANGELOG.md', sort keys %{$texts} );
        my $r = $self->run_cmd( 'git', 'commit', '-m', 'a script' );
        $self->eq_or_die( $r->{exit} == 0 ? 0 : 1, defined $refusal ? 1 : 0, "$label: $r->{out}$r->{err}" );
        $self->match_or_die( $r->{err}, $refusal, "$label: the refusal is the project check" ) if defined $refusal;
        $self->match_or_die( $r->{out} . $r->{err}, qr/Pre-commit checks passed/, "$label: the kit's own checks passed" );
    }
    return 1;
}

sub test_develop_hook_checks_shell
{
    my ($self) = @_;
    foreach my $case ( [ 'scripts/my dir/bad.sh', "if then\n", 1 ], [ 'scripts/bad.bash', "if then\n", 1 ], [ 'scripts/good.sh', "echo ok\n", 0 ] ) {
        my ( $file, $text, $want ) = @{$case};
        append( $file, $text );
        $self->ok_cmd( 'git', 'add', $file );
        my $r = $self->perl_call( {}, 'AAPP::Hooks::PreCommitDevelop', 'run', 'AAPP::Hooks::PreCommitDevelop' );
        clean($self);
        $self->eq_or_die( $r->{ret}[0], $want, "the develop hook on $file" );
        $self->match_or_die( $r->{out} . $r->{err}, qr/Bash Syntax Error in staged kit file: \Q$file\E/, "the refusal of $file" ) if $want;
    }
    return 1;
}

sub test_deleting_out_of_bounds_file_refused
{
    my ($self) = @_;
    simple_plan( 'src/a.py', 'src/secret.py' );
    $self->ok_cmd( 'git', 'rm', '-q', 'src/secret.py' );
    bump();
    $self->ok_cmd( 'git', 'add', 'CHANGELOG.md' );
    commit_says( $self, 'deleting an Out of Bounds file', 'BLOCK', 'delete secret' );
    return 1;
}

sub test_skip_blast_radius_escape
{
    my ($self) = @_;
    simple_plan('src/a.py');
    append( 'src/a.py', "hotfix=1\n" );
    $self->ok_cmd( 'git', 'add', 'src/a.py' );
    local $ENV{SKIP_BLAST_RADIUS} = 1;
    $self->ok_cmd( 'git', 'commit', '-qm', 'emergency hotfix' );
    return 1;
}

sub test_plans_changelog_satisfies_rule
{
    my ($self) = @_;
    unlink('CHANGELOG.md') or die "cannot remove CHANGELOG.md: $!\n";
    $self->ok_cmd( 'git', 'commit', '-qm', 'remove root changelog', '--allow-empty' );
    simple_plan('src/a.py');
    AAPP::Tests::write_text( '.plans/CHANGELOG.md', '' );
    AAPP::Tests::write_text( 'src/a.py',            "x=2\n" );
    $self->ok_cmd( 'git', 'add', 'src/a.py', '.plans/CHANGELOG.md' );
    commit_says( $self, 'a staged .plans/CHANGELOG.md', 'PASS', 'code with .plans changelog' );
    $self->ok_cmd( 'git', 'init', '-q', '.plans' );
    append( '.plans/CHANGELOG.md', "uncommitted changelog entry\n" );
    AAPP::Tests::write_text( 'src/a.py', "x=3\n" );
    $self->ok_cmd( 'git', 'add', 'src/a.py' );
    commit_says( $self, 'a changed .plans worktree changelog', 'PASS', 'code with .plans worktree changelog' );
    File::Path::remove_tree('.plans/.git');
    return 1;
}

sub test_hook_runs_without_exec_bit
{
    my ($self) = @_;
    $self->git_or_die( 'unset hooksPath', AAPP::Git::Config::config_unset('core.hooksPath') );
    simple_plan('src/a.py');
    File::Path::make_path('.githooks');
    File::Copy::copy( "$self->{kit}/templates/aapp-pre-commit", '.githooks/aapp-pre-commit' ) or die "cannot copy the hook: $!\n";
    chmod( 0644, '.githooks/aapp-pre-commit' ) or die "cannot chmod: $!\n";
    File::Copy::copy( "$self->{kit}/templates/pre-commit", '.git/hooks/pre-commit' ) or die "cannot copy the dispatcher: $!\n";
    chmod( 0755, '.git/hooks/pre-commit' ) or die "cannot chmod: $!\n";
    append( 'src/untracked.py', "bad=1\n" );
    bump();
    $self->ok_cmd( 'git', 'add', 'src/untracked.py', 'CHANGELOG.md' );
    my $r = $self->run_cmd( 'git', 'commit', '-m', 'commit untracked' );
    my $all = $r->{out} . $r->{err};
    $self->true_or_die( $r->{exit} != 0, 'a violation without the exec bit: want BLOCK', "got PASS\n$all" );
    $self->match_or_die( $all, qr/\[Blast Radius\] /, 'a violation without the exec bit: the output' );
    return 1;
}

sub test_branch_protection
{
    my ($self) = @_;
    simple_plan('src/a.py');
    check( $self, 'a single-branch repository commits on main', 'PASS', 'src/a.py' );
    $self->ok_cmd( 'git', 'branch', 'develop' );
    AAPP::Tests::write_text( 'src/a.py', "x=11\n" );
    bump();
    $self->ok_cmd( 'git', 'add', 'src/a.py', 'CHANGELOG.md' );
    commit_says( $self, 'main with develop present', 'BLOCK', 'direct to main', q{Direct commits to 'main' are prohibited} );
    clean($self);
    $self->ok_cmd( 'git', 'checkout', '-q', 'develop' );
    check( $self, 'a commit on develop', 'PASS', 'src/a.py' );
    $self->ok_cmd( 'git', 'checkout', '-q', 'main' );
    AAPP::Tests::write_text( 'src/a.py', "x=13\n" );
    bump();
    $self->ok_cmd( 'git', 'add', 'src/a.py', 'CHANGELOG.md' );
    {
        local $ENV{ALLOW_MAIN_COMMIT} = 1;
        $self->ok_cmd( 'git', 'commit', '-qm', 'emergency commit on main' );
    }
    $self->ok_cmd( 'git', 'config', '--bool', 'aapp.protectStable', 'false' );
    AAPP::Tests::write_text( 'src/a.py', "x=14\n" );
    bump();
    $self->ok_cmd( 'git', 'add', 'src/a.py', 'CHANGELOG.md' );
    commit_says( $self, 'aapp.protectStable false', 'PASS', 'commit on main with protectStable=false' );
    fresh(
        $self, 'staging',
        sub {
            $self->ok_cmd( 'git', 'branch', 'staging' );
            $self->ok_cmd( 'git', 'config', 'aapp.devBranch', 'staging' );
            simple_plan('src/a.py');
            AAPP::Tests::write_text( 'src/a.py', "x=15\n" );
            bump();
            $self->ok_cmd( 'git', 'add', 'src/a.py', 'CHANGELOG.md' );
            commit_says( $self, 'aapp.devBranch protects main', 'BLOCK', 'direct to main with staging dev', 'staging' );
            clean($self);
            $self->ok_cmd( 'git', 'checkout', '-q', 'staging' );
            check( $self, 'a commit on the named development branch', 'PASS', 'src/a.py' );
        }
    );
    return 1;
}

sub test_roadmap_auto_prune
{
    my ($self) = @_;
    AAPP::Tests::write_text( '.plans/issues_road_map.md', <<'EOF' );
# 🗺️ Issue Work Queue
> **Role:** Resolved issues are auto-pruned.
## 🧱 Plan Blockers
- [ ] #5 -> Open blocker (blocks P-1)
## 📋 Queued
### 🔺 Urgent
- [x] #2 -> Ticked lowercase
### Normal
- [ ] #1 -> Still open
- [X] #4 -> Ticked uppercase
- [ ] #3 -> Done ✅ Resolved
### Low
EOF
    simple_plan('src/a.py');
    AAPP::Tests::write_text( 'src/a.py', "x=20\n" );
    bump();
    $self->ok_cmd( 'git', 'add', 'src/a.py', 'CHANGELOG.md' );
    commit_says( $self, 'a commit with resolved road map lines', 'PASS', 'commit with resolved issue in roadmap' );
    my $text = AAPP::Tests::read_text('.plans/issues_road_map.md');
    $self->true_or_die( index( $text, $_ ) < 0,  "the ticked line [$_] is pruned", $text ) for '#2 ', '#4 ';
    $self->true_or_die( index( $text, $_ ) >= 0, "the unticked line [$_] is kept", $text ) for '#1 ', '#3 ', '#5 ', 'Resolved issues are auto-pruned';
    return 1;
}

sub test_resolved_issue_row_refused
{
    my ($self) = @_;
    AAPP::Tests::write_text( '.plans/ISSUES.md', <<'EOF' );
# 🐛 Issues: Active Technical Backlog
| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #2 | `Low` | `CLI` | 2026-09-09 | `src/a.py:1` | Symptom naming ✅ and resolved. |  | 🟡 `Incubated` |
EOF
    simple_plan('src/a.py');
    AAPP::Tests::write_text( 'src/a.py', "x=21\n" );
    bump();
    $self->ok_cmd( 'git', 'add', 'src/a.py', 'CHANGELOG.md' );
    commit_says( $self, 'a symptom naming resolved passes', 'PASS', 'symptom with resolved passes' );

    AAPP::Tests::write_text( '.plans/ISSUES.md', <<'EOF' );
# 🐛 Issues: Active Technical Backlog
| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #1 | `Critical` | `SEC` | 2026-09-09 | `src/a.py:1` | Issue symptom. |  | ✅ `Resolved` |
EOF
    AAPP::Tests::write_text( 'src/a.py', "x=22\n" );
    bump();
    $self->ok_cmd( 'git', 'add', 'src/a.py', 'CHANGELOG.md' );
    my $r = commit_says( $self, 'a resolved row in the active ledger', 'BLOCK', 'commit with resolved issue in ISSUES.md', 'Found resolved issue in active' );
    $self->event_or_die( $r, 'health', 'veto', pair => 'pair8', reason => 'resolved_row_in_active_ledger' );
    return 1;
}

sub test_glob_targets
{
    my ($self) = @_;
    plan( 'glob.md', <<'EOF' );
### 📂 Target Files (Modifications & Additions)
- [ ] `src/*.py` -> single segment wildcard
- [ ] `pkg/**/*.go` -> recursive wildcard
- [ ] `scripts/?.sh` -> single character wildcard
- [ ] `migrations/[0-9]*.sql` -> bracket class range
- [ ] `docs/` -> recursive directory prefix
### 🛑 Out of Bounds (Do Not Touch)
- [ ] `src/forbidden_*.py` -> single segment oob wildcard
## end
EOF
    check( $self, @{$_} )
        for [ '* in its directory', 'PASS', 'src/app.py' ], [ '* across directories', 'BLOCK', 'src/deep/nested/app.py' ],
        [ '** at its root', 'PASS', 'pkg/main.go' ], [ '** nested', 'PASS', 'pkg/sub/deep/worker.go' ],
        [ '? one character', 'PASS', 'scripts/a.sh' ], [ '? two characters', 'BLOCK', 'scripts/ab.sh' ],
        [ 'a bracket class digit', 'PASS', 'migrations/001_init.sql' ], [ 'a bracket class non-digit', 'BLOCK', 'migrations/test.sql' ],
        [ 'a directory prefix', 'PASS', 'docs/guide.md' ], [ 'a directory prefix, nested', 'PASS', 'docs/api/v1/spec.md' ],
        [ 'an Out of Bounds wildcard', 'BLOCK', 'src/forbidden_test.py' ];
    return 1;
}

# Usage     : my $base = lock_plan($self, $status)
# Purpose   : Commits plan P-1 with the status, a §2 blueprint, two tasks, §4 and an open question.
# Returns   : The commit's SHA.
sub lock_plan
{
    my ( $self, $status ) = @_;
    plan_full(
        'p.md',
        AAPP::Tests::plan_fixture(
            '🗺️ Plan P-1: Test Plan',
            [ 'Plan ID' => 'P-1', Status => $status ],
            [ 'Context & Architectural Goal', 'Original context.' ],
            [ 'Technical Blueprint',          'Original technical blueprint architecture.' ],
            [ 'Implementation Steps', '- [ ] Task 1.1', '- [ ] Task 1.2' ],
            [   'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => 'src/a.py' } ),
                $AAPP::Doc::Targets::OOB_HEADING, AAPP::Doc::Targets::target_render( { path => 'src/secret.py' } )
            ],
            [ 'Open Questions', '* [ ] Question 1' ],
            [ 'Change Log', AAPP::Tests::field_line( '2026-09-17', 'Initial entry.' ) ]
        )
    );
    my @git = plans_git();
    $self->ok_cmd( @git, 'add', plans_path('p.md') );
    $self->ok_cmd( @git, '-c', 'core.hooksPath=/dev/null', 'commit', '-qm', "add plan with status $status" );
    return $self->ok_cmd( @git, 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
}

# Set by a test that commits inside a real .plans worktree (plans_worktree) instead of the main checkout.
our $IN_PLANS_WORKTREE = 0;

# Usage     : my @git = plans_git()
# Purpose   : The git command where plan files are committed: the main checkout, or inside .plans.
# Returns   : List: 'git' and its arguments.
sub plans_git
{
    return $IN_PLANS_WORKTREE ? ( 'git', '-C', '.plans' ) : ('git');
}

# Usage     : my $path = plans_path('p.md')
# Purpose   : A plan file's path as git stages it where plan files are committed (see plans_git).
# Returns   : The path.
sub plans_path
{
    my ($file) = @_;
    return $IN_PLANS_WORKTREE ? "current/$file" : ".plans/current/$file";
}

# Usage     : plans_worktree($self)
# Purpose   : Turns the fixture's .plans folder into a real .plans worktree on its own orphan branch, as
#             'aapp init' mounts it; plan files are then committed inside it.
# Returns   : 1
sub plans_worktree
{
    my ($self) = @_;
    require AAPP::Git::Worktree;
    File::Path::remove_tree('.plans');
    my ($rc) = AAPP::Git::Worktree::mount_orphan( '.plans', 'plans' );
    $self->true_or_die( $rc == 1, 'the .plans worktree is mounted', AAPP::Git::last_error() );
    File::Path::make_path('.plans/current');
    return 1;
}

# Usage     : plans_commit($self, $base, $label, 'PASS'|'BLOCK', [$file, $from, $to], ...)
# Purpose   : Edits plan files (each regex $from replaced by $to; $from undef appends $to), commits
#             them, checks the outcome, and resets to $base.
# Returns   : 1
sub plans_commit
{
    my ( $self, $base, $label, $want, @edits ) = @_;
    my %files;
    foreach my $edit (@edits) {
        my ( $file, $from, $to ) = @{$edit};
        my $path = ".plans/current/$file";
        my $text = AAPP::Tests::plan_text($path);
        if ( defined $from ) {
            $text =~ s/$from/$to/ or die "$label: no match for $from in $file\n";
        } else {
            $text .= $to;
        }
        AAPP::Tests::plan_hand_edit( $path, $text );
        $files{ plans_path($file) } = 1;
    }
    my @git = plans_git();
    $self->ok_cmd( @git, 'add', sort keys %files );
    my $r   = $IN_PLANS_WORKTREE ? $self->in_dir( '.plans', sub { hook_call($self) } ) : hook_call($self);
    my $got = $r->{exit} == 0 ? 'PASS' : 'BLOCK';
    $self->ok_cmd( @git, 'reset', '-q', $base );
    foreach my $file ( sort keys %files ) {
        my $path = $IN_PLANS_WORKTREE ? ".plans/$file" : $file;
        AAPP::Tests::plan_hand_edit( $path, $self->ok_cmd( @git, 'show', "$base:$file" )->{out} );
    }
    $self->true_or_die( $got eq $want, "$label: want $want", "got $got\n" . join( "\n", grep {/❌|Violation/} split( /\n/, $r->{out} . $r->{err} ) ) );
    return $r;
}

sub test_frozen_design_lock
{
    my ($self) = @_;
    my $base = lock_plan( $self, '🔷 Frozen' );
    plans_commit( $self, $base, 'a tick on a frozen plan',            'PASS', [ 'p.md', qr/- \[ \] Task 1\.1/, '- [x] Task 1.1' ] );
    plans_commit( $self, $base, 'a change log line on a frozen plan', 'PASS', [ 'p.md', undef, "* 2026-09-17: Verified phase 1.\n" ] );
    plans_commit( $self, $base, 'an answered question',               'PASS', [ 'p.md', qr/\* \[ \] Question 1/, '* [x] Question 1: answered' ] );
    my $r = plans_commit( $self, $base, 'a §2 edit on a frozen plan', 'BLOCK', [ 'p.md', qr/Original technical blueprint architecture\./, 'Tampered architecture.' ] );
    $self->event_or_die( $r, 'health', 'veto', pair => 'pair1', file => '.plans/current/p.md', reason => 'frozen_design_lock' );
    plans_commit( $self, $base, 'a §4 edit on a frozen plan',         'BLOCK', [ 'p.md', qr{src/a\.py}, 'src/extra.py' ] );
    plans_commit( $self, $base, 'an unfreeze with the design unchanged', 'PASS', [ 'p.md', qr/🔷 Frozen/, '📝 Refining' ] );
    plans_commit( $self, $base, 'a §2 edit smuggled into an unfreeze', 'BLOCK',
        [ 'p.md', qr/🔷 Frozen/, '📝 Refining' ], [ 'p.md', qr/Original technical blueprint architecture\./, 'Smuggled architecture.' ] );
    $base = lock_plan( $self, '🟣 Under Review' );
    plans_commit( $self, $base, 'a §2 edit on a draft plan', 'PASS', [ 'p.md', qr/Original technical blueprint architecture\./, 'Refined draft architecture.' ] );
    plans_commit( $self, $base, 'a §4 edit on a draft plan', 'PASS', [ 'p.md', qr{src/a\.py}, 'src/draft.py' ] );
    return 1;
}

sub test_design_lock_inside_plans_worktree
{
    my ($self) = @_;
    plans_worktree($self);
    local $IN_PLANS_WORKTREE = 1;
    my $base = lock_plan( $self, '⚡ In Development' );
    plans_commit( $self, $base, 'a tick inside .plans', 'PASS', [ 'p.md', qr/- \[ \] Task 1\.1/, '- [x] Task 1.1' ] );
    my $r = plans_commit( $self, $base, 'a §2 edit inside .plans', 'BLOCK', [ 'p.md', qr/Original technical blueprint architecture\./, 'Tampered architecture.' ] );
    $self->event_or_die( $r, 'health', 'veto', pair => 'pair1', file => 'current/p.md', reason => 'frozen_design_lock' );
    plans_commit( $self, $base, 'a §4 edit inside .plans', 'BLOCK', [ 'p.md', qr{src/a\.py}, 'src/extra.py' ] );
    return 1;
}

sub test_group_and_amendments_lock
{
    my ($self) = @_;
    my $OOB    = $AAPP::Doc::Targets::OOB_HEADING;
    my $target = sub { return AAPP::Doc::Targets::target_render( { path => $_[0] } ); };
    my $log    = [ 'Change Log', AAPP::Tests::field_line( '2026-10-17', 'Initial entry.' ) ];
    plan_full(
        'g.md',
        AAPP::Tests::plan_fixture(
            '🧩 Group Plan P-2: Grp',
            [ 'Plan ID' => 'P-2', Status => '⚡ In Development' ],
            [ '## 1. Goal', 'Group goal.' ],
            [ '## Architecture & Codemap', '### ARCHITECTURE.md', '<!-- aapp-base: new -->', '````markdown', '## Sec One', 'text one', '````' ],
            [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, $target->('ARCHITECTURE.md'), $OOB ],
            [   '## 📋 Amendments Ledger', '### Scope Requests',
                AAPP::Doc::Ledger::request_render( { n => 1, date => '2026-10-17', requester => 'P-3', path => 'src/x.py', heading => '', summary => 'reason', state => 'approved (Dev)' } ),
                '### Decisions'
            ],
            $log
        )
    );
    plan_full(
        'p.md',
        AAPP::Tests::plan_fixture(
            '🗺️ Plan P-4: Solo',
            [ 'Plan ID' => 'P-4', Status => '⚡ In Development' ],
            [ 'Technical Blueprint', 'Solo design.' ],
            [   'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, $target->('src/p.py'), $OOB, '', '### Amendments',
                AAPP::Doc::Ledger::deviation_render( { n => 1, date => '2026-10-17', path => 'src/p.py', why => 'cache moved to a file' } )
            ],
            $log
        )
    );
    $self->ok_cmd( 'git', 'add', '.plans/current/g.md', '.plans/current/p.md' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'group and solo plan' );
    my $base     = $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
    my $section  = [ 'g.md', qr/^text one$/m, 'text two' ];
    my $decision = sub { [ 'g.md', qr/^### Decisions$/m, "### Decisions\n- **D1** 2026-10-17 · § $_[0] · R1 · reason" ] };
    my $oob      = qr/^\Q$OOB\E$/m;
    my $amends   = qr/^### Amendments$/m;
    plans_commit( $self, $base, 'a group section change alone', 'BLOCK', $section );
    plans_commit( $self, $base, 'a group section change with its decision', 'PASS', $section, $decision->('Sec One') );
    plans_commit( $self, $base, 'a decision for another heading', 'BLOCK', $section, $decision->('Other Sec') );
    plans_commit( $self, $base, 'group text outside the section', 'PASS', [ 'g.md', qr/^Group goal\.$/m, 'Group goal, reworded.' ] );
    plans_commit( $self, $base, 'a request added to the group ledger', 'PASS',
        [ 'g.md', qr/^### Decisions$/m, "- **R2** 2026-10-17 · P-3 · `src/y.py` · reason — pending\n### Decisions" ] );
    plans_commit( $self, $base, 'a group request state changed', 'PASS', [ 'g.md', qr/— approved \(Dev\)$/m, '— closed · withdrawn' ] );
    plans_commit( $self, $base, 'a target added to another plan in development', 'BLOCK', [ 'g.md', $oob, "- [ ] `ARCHITECTURE2.md`\n$OOB" ] );
    plans_commit( $self, $base, 'a deviation added', 'PASS', [ 'p.md', $amends, "### Amendments\n- **DEV-2** 2026-10-17 · a design note" ] );
    plans_commit( $self, $base, 'a plan-scope request added', 'PASS', [ 'p.md', $amends, "### Amendments\n- **R1** 2026-10-17 · P-4 · `src/q.py` · reason — pending" ] );
    plans_commit( $self, $base, 'a deviation taken away', 'BLOCK', [ 'p.md', qr/^- \*\*DEV-1\*\* .*\n/m, '' ] );
    plans_commit( $self, $base, "an owner's landed record", 'PASS',
        [ 'p.md', $oob,    "- [x] `src/x.py` -> R1 (by P-3)\n$OOB" ],
        [ 'p.md', $amends, "### Amendments\n- R1 2026-10-17 · `src/x.py` · reason (by P-3, landed `abc1234`)" ] );
    plans_commit( $self, $base, 'a landed target without its record', 'BLOCK', [ 'p.md', $oob, "- [x] `src/x.py` -> R1 (by P-3)\n$OOB" ] );
    my $own = sub { return "### Amendments\n- **R1** 2026-10-17 · P-4 · `src/q.py` · reason — $_[0]" };
    plans_commit( $self, $base, 'a landed target beside its own request line closed landed', 'PASS',
        [ 'p.md', $oob, "- [x] `src/q.py` -> R1 (by P-4)\n$OOB" ], [ 'p.md', $amends, $own->('closed · landed `abc1234`') ] );
    plans_commit( $self, $base, 'a landed target beside its own request line not landed', 'BLOCK',
        [ 'p.md', $oob, "- [x] `src/q.py` -> R1 (by P-4)\n$OOB" ], [ 'p.md', $amends, $own->('committed') ] );
    plans_commit( $self, $base, 'a landed target whose own request names another file', 'BLOCK',
        [ 'p.md', $oob, "- [x] `src/r.py` -> R1 (by P-4)\n$OOB" ], [ 'p.md', $amends, $own->('closed · landed `abc1234`') ] );
    plans_commit( $self, $base, 'a plain target added', 'BLOCK', [ 'p.md', $oob, "- [ ] `src/z.py`\n$OOB" ] );
    plans_commit( $self, $base, 'the blueprint changed', 'BLOCK', [ 'p.md', qr/^Solo design\.$/m, 'Solo design, reworded.' ] );
    return 1;
}

sub test_spec_delimiter_passes_fence_lock
{
    my ($self) = @_;
    plan_full(
        'g.md',
        AAPP::Tests::plan_fixture(
            '🧩 Group Plan P-2: Grp',
            [ 'Plan ID' => 'P-2', Status => '⚡ In Development' ],
            [ '## 1. Goal', 'Group goal.' ],
            [ '## Architecture & Codemap', '### ARCHITECTURE.md', '<!-- aapp-base: new -->', '````markdown', '## Sec One', 'text one', '````' ],
            [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => 'ARCHITECTURE.md' } ), $AAPP::Doc::Targets::OOB_HEADING ],
            [ 'Change Log', AAPP::Tests::field_line( '2026-10-17', 'Initial entry.' ) ]
        )
    );
    $self->ok_cmd( 'git', 'add', '.plans/current/g.md' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'group in development' );
    my $base = $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
    plans_commit( $self, $base, 'the spec delimiter after the fences', 'PASS', [ 'g.md', qr/^text one\n````\n/m, "text one\n````\n\n<!-- AAPP-GROUP-SPEC:END -->\n" ] );
    plans_commit( $self, $base, 'other text after the fences', 'BLOCK', [ 'g.md', qr/^text one\n````\n/m, "text one\n````\n\nstray text\n" ] );
    return 1;
}

# Usage     : my $base = docs_group($self)
# Purpose   : Commits g.md, a group in development: '## Sec One' in both files, '## Map Two' in CODEMAP.md
#             and two '### Remove' lines.
# Returns   : The commit, for plans_commit.
sub docs_group
{
    my ($self) = @_;
    my $base = 'a' x 40 . ' ' . 'b' x 64;
    plan_full(
        'g.md',
        AAPP::Tests::plan_fixture(
            '🧩 Group Plan P-2: Grp',
            [ 'Plan ID' => 'P-2', Status => '⚡ In Development' ],
            [ '## 1. Goal', 'Group goal.' ],
            [   '## Architecture & Codemap',
                '### ARCHITECTURE.md',    "<!-- aapp-base: $base -->", '````markdown', '## Sec One', 'arch text', '````', '',
                '### .agents/CODEMAP.md', '<!-- aapp-base: new -->',   '````markdown', '## Sec One', 'map text',  '````', '', '````markdown', '## Map Two', 'map two', '````', '',
                '### Remove', "<!-- aapp-base: $base -->", '- `ARCHITECTURE.md` · § ## 🧪 Old Part', '- `.agents/CODEMAP.md` · § ## Old Map', '', '<!-- AAPP-GROUP-SPEC:END -->'
            ],
            [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => 'ARCHITECTURE.md' } ), $AAPP::Doc::Targets::OOB_HEADING ],
            [ '## 📋 Amendments Ledger', '### Scope Requests', '', '### Decisions' ],
            [ 'Change Log', AAPP::Tests::field_line( '2026-10-17', 'Initial entry.' ) ]
        )
    );
    $self->ok_cmd( 'git', 'add', '.plans/current/g.md' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'group in development' );
    return $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
}

# Usage     : decided('Sec One')
# Purpose   : The edit of plans_commit that adds a Decisions line naming a heading to g.md.
# Returns   : Array ref [ file, regex, replacement ].
sub decided
{
    my ($heading) = @_;
    return [ 'g.md', qr/^### Decisions$/m, "### Decisions\n- **D1** 2026-10-17 · § $heading · reason" ];
}

sub test_remove_lines_lock
{
    my ($self) = @_;
    my $base   = docs_group($self);
    my $drop   = [ 'g.md', qr/^- `ARCHITECTURE\.md` · § ## 🧪 Old Part\n/m, '' ];
    my $change = [ 'g.md', qr/^(- `ARCHITECTURE\.md` · § )## 🧪 Old Part$/m, '- `ARCHITECTURE.md` · § ## 🧪 Other Part' ];
    my $add    = [ 'g.md', qr/^### Remove$/m, "### Remove\n- `ARCHITECTURE.md` · § ## Third" ];
    plans_commit( $self, $base, 'a removal line deleted', 'BLOCK', $drop );
    plans_commit( $self, $base, 'a removal line deleted with its decision', 'PASS', $drop, decided('🧪 Old Part') );
    plans_commit( $self, $base, 'a removal line changed, one heading decided', 'BLOCK', $change, decided('🧪 Old Part') );
    plans_commit( $self, $base, 'a removal line added', 'BLOCK', $add );
    plans_commit( $self, $base, 'a removal line added with its decision', 'PASS', $add, decided('Third') );
    plans_commit( $self, $base, 'a base line changed', 'PASS', [ 'g.md', qr/^<!-- aapp-base: a{40} b{64} -->(?=\n-)/m, '<!-- aapp-base: ' . 'c' x 40 . ' ' . 'd' x 64 . ' -->' ] );
    my $fence = [ 'g.md', qr/^````markdown\n## Map Two\nmap two\n````\n/m, '' ];
    plans_commit( $self, $base, 'a section deleted', 'BLOCK', $fence );
    plans_commit( $self, $base, 'a section deleted with its decision', 'PASS', $fence, decided('Map Two') );
    return 1;
}

sub test_lock_keys_sections_by_file
{
    my ($self) = @_;
    my $base = docs_group($self);
    my $edit = [ 'g.md', qr/^arch text$/m, 'arch text, changed' ];
    plans_commit( $self, $base, 'the first of two equal headings changed', 'BLOCK', $edit );
    plans_commit( $self, $base, 'the same with its decision', 'PASS', $edit, decided('Sec One') );
    return 1;
}

sub test_no_changes_line_follows_entries
{
    my ($self) = @_;
    my $base = docs_group($self);
    my $last = [ 'g.md', qr/^<!-- aapp-base: a{40} b{64} -->\n````markdown\n## Sec One\narch text\n````$/m, 'No changes.' ];
    plans_commit( $self, $base, 'the last section replaced by No changes.', 'BLOCK', $last );
    plans_commit( $self, $base, 'the same with its decision', 'PASS', $last, decided('Sec One') );
    plans_commit( $self, $base, 'other text in its place', 'BLOCK', [ @{$last}[ 0, 1 ], 'Nothing here.' ], decided('Sec One') );
    plans_commit( $self, $base, 'the Remove list going with its lines', 'PASS',
        [ 'g.md', qr/^### Remove\n.*?(?=^<!-- AAPP-GROUP-SPEC)/ms, '' ],
        [ 'g.md', qr/^### Decisions$/m, "### Decisions\n- **D1** 2026-10-17 · § 🧪 Old Part · reason\n- **D2** 2026-10-17 · § Old Map · reason" ] );
    plans_commit( $self, $base, 'a line the list cannot hold', 'BLOCK', [ 'g.md', qr/^### Remove$/m, "### Remove\n- `README.md` · § ## Third" ], decided('Third') );
    return 1;
}

sub test_active_plan_buffer
{
    my ($self) = @_;
    AAPP::Tests::write_text( 'aapp', '' );
    File::Path::remove_tree('.plans/current');
    AAPP::Tests::write_text( 'src/a.py', "bad=1\n" );
    check( $self, 'a kit repository without .plans/current', 'BLOCK', 'src/a.py' );
    plan( 'p17.md', "* **Plan ID:** P-17\n* **Status:** 🔷 Frozen\n<!-- AAPP-PROTOCOL:START v0.9.0 -->\n<!-- AAPP-PROTOCOL:END -->\n### 📂 Target Files (Modifications & Additions)\n- [ ] `src/p17.py` -> plan 17 target\n### 🛑 Out of Bounds (Do Not Touch)\n## end\n" );
    check( $self, 'a frozen plan restricts nothing', 'PASS', 'src/p17.py' );
    $self->verb_call( 'start', '17' );
    check( $self, 'the started plan commits', 'PASS', 'src/p17.py' );
    verb_ok( $self, 'active', 'clear' );
    check( $self, 'one plan in development is found without a binding', 'PASS', 'src/p17.py' );
    dev_plan( 'p18.md', 'P-18', 'src/p18.py' );
    check( $self, 'two plans in development, no binding', 'BLOCK', 'src/p18.py' );
    verb_ok( $self, 'active', '18' );
    check( $self, 'bound to P-18: its target',     'PASS',  'src/p18.py' );
    check( $self, "bound to P-18: P-17's target", 'BLOCK', 'src/p17.py' );
    verb_ok( $self, 'active', 'swap' );
    check( $self, 'swapped to P-17: its target',     'PASS',  'src/p17.py' );
    check( $self, "swapped to P-17: P-18's target", 'BLOCK', 'src/p18.py' );
    return 1;
}

sub test_portability_paths
{
    my ($self) = @_;
    plan( 'p_port.md',
        "* **Plan ID:** P-30\n* **Status:** ⚡ In Development\n### 📂 Target Files (Modifications & Additions)\n- [ ] `doc.md` -> doc target\n- [ ] `README.md` -> readme target\n### 🛑 Out of Bounds (Do Not Touch)\n## end\n" );
    verb_ok( $self, 'active', '30' );
    foreach my $case (
        [ 'a file:/// URI',          'BLOCK', 'See [doc](file:///home/user/repo/doc.md)' ],
        [ 'a /home/ link',           'BLOCK', 'See [doc](/home/user/repo/doc.md)' ],
        [ 'relative links',          'PASS',  'See [doc](doc.md) and [other](../other.md)' ],
        [ 'file:// named in prose',  'PASS',  'Never use file:// URIs in repository files.' ] )
    {
        AAPP::Tests::write_text( 'doc.md', "$case->[2]\n" );
        bump();
        $self->ok_cmd( 'git', 'add', 'CHANGELOG.md', 'doc.md' );
        commit_says( $self, $case->[0], $case->[1], 't' );
        clean($self);
    }
    return 1;
}

sub test_pause_blocks_code_commits
{
    my ($self) = @_;
    dev_plan( 'p_pause.md', 'P-60', 'src/pause_code.py' );
    AAPP::Tests::write_text( 'src/pause_code.py', "def f(): pass\n" );
    bump();
    $self->ok_cmd( 'git', 'add', 'src/pause_code.py', 'CHANGELOG.md', '.plans' );
    commit_says( $self, 'before pause', 'PASS', 'feat: add pause target' );
    verb_ok( $self, 'pause', 'hold', 'reason', 'focusing on another project' );
    append( 'src/pause_code.py', "def f2(): pass\n" );
    bump();
    $self->ok_cmd( 'git', 'add', 'src/pause_code.py', 'CHANGELOG.md' );
    commit_says( $self, 'code while paused', 'BLOCK', 'feat: modify code while paused', 'Project Circuit Breaker' );
    $self->run_cmd( 'git', 'reset', '-q' );
    $self->run_cmd( 'git', 'checkout', '-q', '.' );
    AAPP::Tests::write_text( '.plans/pickup.md', "new note\n" );
    $self->ok_cmd( 'git', 'add', '.plans/pickup.md' );
    commit_says( $self, 'pickup while paused', 'PASS', 'chore(plans): add note while paused' );
    append( '.agents/AGENTS.md', "rule\n" );
    $self->ok_cmd( 'git', 'add', '.agents/AGENTS.md' );
    commit_says( $self, '.agents while paused', 'BLOCK', 'chore(agents): add rule while paused', 'Project Circuit Breaker' );
    $self->run_cmd( 'git', 'reset', '-q', '.agents/AGENTS.md' );
    File::Path::remove_tree('.agents');
    append( '.plans/done/P01.md', "done plan\n" );
    $self->ok_cmd( 'git', 'add', '.plans/done/P01.md' );
    commit_says( $self, '.plans/done while paused', 'BLOCK', 'chore(plans): archive while paused', 'Project Circuit Breaker' );
    $self->run_cmd( 'git', 'reset', '-q', '.plans/done/P01.md' );
    File::Path::remove_tree('.plans/done');
    verb_ok( $self, 'pause', 'resume' );
    my $merge = $self->ok_cmd( 'git', 'rev-parse', '--git-path', 'MERGE_HEAD' )->{out} =~ s/\s+\z//r;
    AAPP::Tests::write_text( $merge, '' );
    my $refused = verb_fails( $self, 'pause', 'hold', 'reason', 'in-flight test' );
    $self->match_or_die( $refused->{err}, qr/merge in progress/, 'the pause is refused for the merge' );
    unlink($merge) or die "cannot remove $merge: $!\n";
    append( 'src/pause_code.py', "def f3(): pass\n" );
    bump();
    $self->ok_cmd( 'git', 'add', 'src/pause_code.py', 'CHANGELOG.md' );
    commit_says( $self, 'after resume', 'PASS', 'feat: commit after resume' );
    return 1;
}

sub test_pause_inside_plans_worktree
{
    my ($self) = @_;
    plans_worktree($self);
    my $commit_in_plans = sub {
        my ( $label, $file, $want ) = @_;
        append( ".plans/$file", "text\n" );
        $self->ok_cmd( 'git', '-C', '.plans', 'add', '--', $file );
        my $r   = $self->in_dir( '.plans', sub { hook_call($self) } );
        my $got = $r->{exit} == 0 ? 'PASS' : 'BLOCK';
        $self->ok_cmd( 'git', '-C', '.plans', 'rm', '-q', '--cached', '--', $file );
        unlink(".plans/$file") or die "cannot remove .plans/$file: $!\n";
        $self->true_or_die( $got eq $want, "$label, $file: want $want", "got $got\n$r->{out}$r->{err}" );
        return 1;
    };
    verb_ok( $self, 'pause', 'hold', 'reason', 'drafting while paused' );
    $commit_in_plans->( 'while paused', @{$_} ) foreach ( [ 'current/draft.md', 'PASS' ], [ 'pickup.md', 'PASS' ],
        [ 'ISSUES.md', 'PASS' ], [ 'issues/x.md', 'PASS' ], [ 'done/P01.md', 'BLOCK' ] );
    verb_ok( $self, 'pause', 'resume' );
    $commit_in_plans->( 'after resume', 'done/P01.md', 'PASS' );
    AAPP::Tests::write_text( '.plans/PAUSED.md', "# Paused\n" );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', 'PAUSED.md' );
    $self->ok_cmd( 'git', '-C', '.plans', '-c', 'core.hooksPath=/dev/null', 'commit', '-qm', 'shared pause' );
    $commit_in_plans->( 'under a shared pause', 'current/draft.md', 'PASS' );
    $commit_in_plans->( 'under a shared pause', 'done/P01.md',      'BLOCK' );
    return 1;
}

sub test_pause_quarantines_every_worktree
{
    my ($self) = @_;
    my $other = Cwd::getcwd() . '-wt-branch2';
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', $other, '-b', 'branch2' );
    AAPP::Tests::write_text( 'src/dirty_dev.txt',       "dirty develop\n" );
    AAPP::Tests::write_text( "$other/src/dirty_wt.txt", "dirty wt2\n" );
    verb_ok( $self, 'pause', 'hold', 'reason', 'quarantine multi-worktree' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'status', '--porcelain' )->{out},                 '', 'the main checkout is clean' );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', $other, 'status', '--porcelain' )->{out}, '', 'the second worktree is clean' );
    verb_ok( $self, 'pause', 'resume' );
    $self->file_exists_or_die('src/dirty_dev.txt');
    $self->file_exists_or_die("$other/src/dirty_wt.txt");
    $self->ok_cmd( 'git', 'worktree', 'remove', '--force', $other );
    return 1;
}

sub test_resume_conflict_loses_nothing
{
    my ($self) = @_;
    AAPP::Tests::write_text( 'src/conflict.txt', "conflict base\n" );
    $self->ok_cmd( 'git', 'add', 'src/conflict.txt' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'add conflict base', '--no-verify' );
    AAPP::Tests::write_text( 'src/conflict.txt', "modified for stash\n" );
    verb_ok( $self, 'pause', 'hold', 'reason', 'conflict test' );
    AAPP::Tests::write_text( 'src/conflict.txt', "conflicting change while away\n" );
    $self->ok_cmd( 'git', 'commit', '--no-verify', '-qam', 'upstream conflicting commit' );
    verb_fails( $self, 'pause', 'resume' );
    my $common = $self->ok_cmd( 'git', 'rev-parse', '--git-common-dir' )->{out} =~ s/\s+\z//r;
    $self->file_exists_or_die("$common/aapp_paused");
    $self->true_or_die( $self->ok_cmd( 'git', 'stash', 'list' )->{out} ne '', 'the stash is kept' );
    return 1;
}

sub test_commit_finds_system_aapp
{
    my ($self) = @_;
    simple_plan('src/a.py');
    my $empty  = Cwd::getcwd() . '/.git/system_empty_home';
    my $prefix = Cwd::getcwd() . '/.git/system_prefix';
    File::Path::make_path( $empty, "$prefix/bin" );
    my $bin = "$ENV{HOME}/.local/bin";
    my %env = ( HOME => $empty, AAPP_SYSTEM_PREFIX => $prefix, PATH => join( ':', grep { $_ ne $bin } split( /:/, $ENV{PATH} ) ) );
    AAPP::Tests::write_text( 'src/a.py', "x=2\n" );
    bump();
    $self->ok_cmd( 'git', 'add', 'src/a.py', 'CHANGELOG.md' );
    my $hook = sub { return $self->perl_call( { env => \%env }, 'AAPP::Hooks::PreCommit', 'run', 'AAPP::Hooks::PreCommit' ); };
    my $r    = $hook->();
    $self->true_or_die( $r->{ret}[0] != 0, 'no aapp anywhere: refused' );
    $self->match_or_die( $r->{out} . $r->{err}, qr{not found in PATH, ~/\.local/bin or \Q$prefix\E/bin}, 'the refusal names both places' );
    AAPP::Tests::write_text( "$prefix/bin/aapp", "#!/bin/sh\n" );
    chmod( 0755, "$prefix/bin/aapp" ) or die "cannot chmod: $!\n";
    $r = $hook->();
    $self->eq_or_die( $r->{ret}[0], 0, 'aapp in the system bin folder only: passes', $r->{out} . $r->{err} );
    return 1;
}

sub test_runtime_reachability
{
    my ($self) = @_;
    $self->git_or_die( 'unset hooksPath', AAPP::Git::Config::config_unset('core.hooksPath') );
    File::Copy::copy( "$self->{kit}/templates/aapp-pre-commit", '.git/hooks/pre-commit' ) or die "cannot copy the hook: $!\n";
    chmod( 0755, '.git/hooks/pre-commit' ) or die "cannot chmod: $!\n";
    plan( 'p_reach.md', "### 📂 Target Files (Modifications & Additions)\n- [ ] `src/reach.py` -> reachability test\n### 🛑 Out of Bounds (Do Not Touch)\n## end\n" );
    my $empty = Cwd::getcwd() . '/.git/reach_empty_home';
    File::Path::make_path($empty);
    File::Copy::copy( "$ENV{HOME}/.gitconfig", "$empty/.gitconfig" ) or die "cannot copy the git identity: $!\n";
    my $bin   = "$ENV{HOME}/.local/bin";
    my $clean = join( ':', grep { $_ ne $bin } split( /:/, $ENV{PATH} ) );
    my $stage = sub {
        my ( $n, $with_changelog ) = @_;
        AAPP::Tests::write_text( 'src/reach.py', "reach=$n\n" );
        bump() if $with_changelog;
        $self->ok_cmd( 'git', 'add', 'src/reach.py', 'CHANGELOG.md' );
    };
    {
        local $ENV{HOME} = $empty;
        local $ENV{PATH} = $clean;
        $stage->( 1, 1 );
        my $r = $self->fail_cmd( 'git', 'commit', '-m', 'feat: reach neg' );
        $self->match_or_die( $r->{out} . $r->{err}, qr/INSPECTION-ONLY mode/, 'no reachable aapp: inspection-only' );
        clean($self);
        $stage->( 2, 1 );
        local $ENV{SKIP_BLAST_RADIUS} = 1;
        $r = $self->fail_cmd( 'git', 'commit', '-m', 'feat: reach skip' );
        $self->match_or_die( $r->{out} . $r->{err}, qr/INSPECTION-ONLY mode/, 'SKIP_BLAST_RADIUS does not bypass it' );
        clean($self);
    }
    $stage->( 3, 1 );
    $self->ok_cmd( 'git', 'commit', '-qm', 'feat: reach positive' );
    $stage->( 4, 1 );
    {
        local $ENV{PATH} = $clean;
        $self->ok_cmd( 'git', 'commit', '-qm', 'feat: reach fallback' );
    }
    $stage->( 5, 0 );
    {
        local $ENV{HOME} = $empty;
        local $ENV{PATH} = $clean;
        $self->ok_cmd( 'git', 'commit', '--no-verify', '-qm', 'feat: reach native bypass' );
    }
    return 1;
}

sub test_parser_boundaries
{
    my ($self) = @_;
    plan( 'p.md', <<'EOF' );
### 📂 Target Files (Modifications & Additions)
> **Authoring rule:** a quoted `src/quoted.py` in blockquote prose is never a target.
- [ ] `src/a.py` -> allowed
### 📝 Implementation Notes
- `src/notes.py` -> named under a non-target heading
### 🧪 Required Test Files
> Test files that must prove this plan's failure cases.
- `tests/boundary_test.sh`
### 🛑 Out of Bounds (Do Not Touch)
- [ ] `src/secret.py` -> excluded
## end
EOF
    check( $self, 'a blockquote path',              'BLOCK', 'src/quoted.py' );
    check( $self, 'a foreign subsection path',      'BLOCK', 'src/notes.py' );
    check( $self, 'a Required Test Files path',     'PASS',  'tests/boundary_test.sh' );
    check( $self, 'a declared target beside them',  'PASS',  'src/a.py' );
    return 1;
}

sub test_missing_library_refuses_commit
{
    my ($self) = @_;
    fresh(
        $self, 'missing-perl-core',
        sub {
            $self->git_or_die( 'unset hooksPath', AAPP::Git::Config::config_unset('core.hooksPath') );
            File::Copy::copy( "$self->{kit}/templates/aapp-pre-commit", '.git/hooks/pre-commit' ) or die "cannot copy the hook: $!\n";
            chmod( 0755, '.git/hooks/pre-commit' ) or die "cannot chmod: $!\n";
            local $ENV{AAPP_LIB} = '/tmp/nonexistent_aapp_lib';
            plan( 'p.md', "### 📂 Target Files (Modifications & Additions)\n- [ ] `src/a.py` -> allowed\n## end\n" );
            stage( $self, 'src/a.py' );
            $self->fail_cmd( 'git', 'commit', '-m', 't' );
            clean($self);
            my $r = $self->fail_cmd( 'git', 'commit', '--allow-empty', '-m', 't' );
            $self->match_or_die( $r->{out} . $r->{err}, qr/Perl core missing/, 'missing perl core: the refusal names it' );
        }
    );
    return 1;
}

# Usage     : tdd_plan($status, $s3_test, @s4_files)
# Purpose   : A plan with one §3 required test (in $s3_test) and the §4 Required Test Files given.
# Returns   : 1
sub tdd_plan
{
    my ( $status, $s3, @s4 ) = @_;
    my $text = "* **Status:** $status\n## 🔨 3. Implementation Steps & Execution Checklist\n### 🧪 Required Tests (Failure & Boundary Assertions)\n"
        . "- [ ] `${s3}::test_fail` -> asserts error\n"
        . "$SECTION4\n### 📂 Target Files (Modifications & Additions)\n- [ ] `src/a.py`\n### 🧪 Required Test Files\n"
        . join( '', map {"- `$_`\n"} @s4 )
        . "### 🛑 Out of Bounds (Do Not Touch)\n";
    return plan_full( 'tdd.md', $text );
}

sub test_failure_test_declaration
{
    my ($self) = @_;
    plan( 'no_tdd.md', "### 📂 Target Files (Modifications & Additions)\n- [ ] `src/a.py`\n" );
    check( $self, 'a plan without required tests', 'PASS', 'src/a.py' );
    my $tests = sub { AAPP::Tests::write_text( $_, '' ) for @_ };
    foreach my $case (
        [ 's3-not-s4', 'a §3 test not in §4', 'BLOCK', '⚡ In Development', [ 'tests/b_test.py', 'tests/a_test.py' ], [ 'tests/a_test.py', 'tests/b_test.py' ], 'tdd_correspondence' ],
        [ 's4-not-s3', 'a §4 file not in §3', 'BLOCK', '⚡ In Development', [ 'tests/a_test.py', 'tests/a_test.py', 'tests/b_test.py' ], [ 'tests/a_test.py', 'tests/b_test.py' ], 'tdd_correspondence' ],
        [ 'refining', 'a refining plan with unwritten tests', 'PASS', '📝 Refining', [ 'tests/a_test.py', 'tests/a_test.py' ], [] ],
        [ 'missing', 'in development with a missing test file', 'BLOCK', '⚡ In Development', [ 'tests/a_test.py', 'tests/a_test.py' ], [], 'missing_test_file' ] )
    {
        my ( $dir, $label, $want, $status, $plan, $written, $reason ) = @{$case};
        fresh(
            $self, $dir,
            sub {
                tdd_plan( $status, @{$plan} );
                File::Path::make_path('tests');
                $tests->( @{$written} );
                my $r = check( $self, $label, $want, 'src/a.py' );
                $self->event_or_die( $r, 'guard', 'check', decision => 'deny', reason => $reason ) if defined $reason;
            }
        );
    }
    return 1;
}

sub test_reminder_outside_helper_is_warning_only
{
    my ($self) = @_;
    plan_full( 'p_remind.md', <<"EOF" );
# Plan P-12: Reminder Test
* **Plan ID:** P-12
* **Status:** ⚡ In Development
$SECTION4
### 📂 Target Files (Modifications & Additions)
- [ ] `src/a.py`
### 🛑 Out of Bounds (Do Not Touch)
EOF
    AAPP::Tests::write_text( '.git/aapp_active_plan', "P-12\n" );
    bump();
    append( 'src/a.py', "# change\n" );
    $self->ok_cmd( 'git', 'add', 'src/a.py', 'CHANGELOG.md' );
    commit_says( $self, 'a raw commit', 'PASS', 'raw commit', '(record this commit with|aapp commit adopt)' );
    bump();
    append( 'src/a.py', "# change 2\n" );
    $self->ok_cmd( 'git', 'add', 'src/a.py', 'CHANGELOG.md' );
    local $ENV{AAPP_COMMIT_HELPER} = 1;
    my $r = $self->ok_cmd( 'git', 'commit', '-m', 'helper commit' );
    $self->true_or_die( ( $r->{out} . $r->{err} ) !~ /record this commit with|aapp commit adopt/i, "the helper's commit prints no reminder" );
    return 1;
}

sub test_changelog_bullet_rules
{
    my ($self) = @_;
    my $long = '- long bullet: ';
    $long .= 'word ' while length($long) < 350;
    foreach my $case (
        [ 'short',  'a short bullet', 'PASS', '', [ '- short valid bullet within limits' ] ],
        [ 'long',   'a bullet over 300', 'BLOCK', 'Changelog bullet exceeds maximum length', [$long] ],
        [ 'cont',   'an unbulleted continuation', 'BLOCK', 'unbulleted continuation line', [ '- valid bullet', '  unbulleted continuation line that should be refused' ] ] )
    {
        my ( $dir, $label, $want, $pattern, $lines ) = @{$case};
        fresh(
            $self, $dir,
            sub {
                append( 'CHANGELOG.md', join( '', map {"$_\n"} @{$lines} ) );
                $self->ok_cmd( 'git', 'add', 'CHANGELOG.md' );
                commit_says( $self, $label, $want, 'changelog', $pattern );
            }
        );
    }
    $self->ok_cmd( 'git', 'config', 'aapp.changelogMaxLen', '80' );
    append( 'CHANGELOG.md', "- mid length bullet that easily exceeds eighty characters in total length for this test\n" );
    $self->ok_cmd( 'git', 'add', 'CHANGELOG.md' );
    commit_says( $self, 'a bullet over aapp.changelogMaxLen', 'BLOCK', 'custom threshold changelog', 'Changelog bullet exceeds maximum length' );
    return 1;
}

sub test_amendment_commit_names_r_number
{
    my ($self) = @_;
    my $code = sub {
        my ( $label, $want, $env ) = @_;
        $STAMP++;
        append( 'src/a.py', "# touch $STAMP\n" );
        $self->ok_cmd( 'git', 'add', 'src/a.py' );
        watch_log($self);
        my $r = $self->commit_with_hooks( { msg => 't', env => $env } );
        my $got = $r->{exit} == 0 ? 'PASS' : 'BLOCK';
        $self->true_or_die( $got eq $want, "$label: want $want", "got $got\n$r->{out}$r->{err}" );
        $self->run_cmd( 'git', 'reset', '-q' );
        $self->run_cmd( 'git', 'checkout', '-q', '.' );
        return $r;
    };
    plan( 'P8-amend.md',
        "* **Plan ID:** P-8\n* **Status:** ⚡ In Development\n* **Changelog:** Added: Amend thing\n### 📂 Target Files (Modifications & Additions)\n- [ ] `src/a.py` -> change a\n### 🛑 Out of Bounds (Do Not Touch)\n## end\n" );
    AAPP::Tests::write_text( 'CHANGELOG.md', "# Changelog\n\n## [Unreleased]\n\n### Added\n- Other thing (`P-3`)\n" );
    $self->ok_cmd( 'git', 'add', 'CHANGELOG.md' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'changelog without P-8', '--no-verify' );
    $self->ok_cmd( 'git', 'commit', '-q', '--allow-empty', '-m', 'spacer', '--no-verify' );
    $code->( 'an amendment commit, AAPP_AMENDMENT=R5', 'PASS', { AAPP_COMMIT_HELPER => 1, AAPP_AMENDMENT => 'R5' } );
    $code->( 'AAPP_AMENDMENT naming a plan, not R<n>', 'BLOCK', { AAPP_COMMIT_HELPER => 1, AAPP_AMENDMENT => 'P-8' } );
    $code->( 'a correction, AAPP_AMENDMENT=C1, without its changelog line', 'BLOCK', { AAPP_COMMIT_HELPER => 1, AAPP_AMENDMENT => 'C1' } );
    $code->( 'the old owner variable', 'BLOCK', { AAPP_COMMIT_HELPER => 1, AAPP_AMENDMENT_OWNER => 'P-8' } );
    append( 'CHANGELOG.md', "- Amend thing (`P-8`)\n" );
    $self->ok_cmd( 'git', 'add', 'CHANGELOG.md' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'add P-8 entry', '--no-verify' );
    $self->ok_cmd( 'git', 'commit', '-q', '--allow-empty', '-m', 'spacer', '--no-verify' );
    $code->( "the requester's entry is read", 'PASS', { AAPP_COMMIT_HELPER => 1 } );
    unlink('.plans/current/P8-amend.md') or die "cannot remove the plan: $!\n";
    return 1;
}

sub test_plan_declared_changelog_entry
{
    my ($self) = @_;
    my $code = sub {
        my ( $label, $want ) = @_;
        $STAMP++;
        append( 'src/a.py', "# touch $STAMP\n" );
        $self->ok_cmd( 'git', 'add', 'src/a.py' );
        my $r = commit_says( $self, $label, $want, 't' );
        $self->run_cmd( 'git', 'reset', '-q' );
        $self->run_cmd( 'git', 'checkout', '-q', '.' );
        return $r;
    };
    plan( 'P7-entry.md',
        "* **Plan ID:** P-7\n* **Status:** ⚡ In Development\n* **Changelog:** Added: Entry thing\n### 📂 Target Files (Modifications & Additions)\n- [ ] `src/a.py` -> change a\n### 🛑 Out of Bounds (Do Not Touch)\n## end\n" );
    AAPP::Tests::write_text( 'CHANGELOG.md', "# Changelog\n\n## [Unreleased]\n\n### Added\n- Other thing (`P-3`)\n" );
    $self->ok_cmd( 'git', 'add', 'CHANGELOG.md' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'changelog without P-7', '--no-verify' );
    $self->ok_cmd( 'git', 'commit', '-q', '--allow-empty', '-m', 'spacer', '--no-verify' );
    my $r = $code->( 'plan mode, no entry', 'BLOCK' );
    $self->match_or_die( $r->{all}, qr/aapp commit/, "the refusal names 'aapp commit'" );
    append( 'CHANGELOG.md', "- Entry thing (`P-7`)\n" );
    $self->ok_cmd( 'git', 'add', 'CHANGELOG.md' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'add P-7 entry', '--no-verify' );
    $self->ok_cmd( 'git', 'commit', '-q', '--allow-empty', '-m', 'spacer', '--no-verify' );
    $code->( 'plan mode, entry present', 'PASS' );
    $self->ok_cmd( 'git', 'config', 'aapp.changelogMode', 'commit' );
    $code->( 'commit mode, entry present', 'BLOCK' );
    $self->ok_cmd( 'git', 'config', '--unset', 'aapp.changelogMode' );
    unlink('.plans/current/P7-entry.md') or die "cannot remove the plan: $!\n";
    $code->( 'no active plan', 'BLOCK' );
    return 1;
}

sub test_plans_held_by_another_worktree
{
    my ($self) = @_;
    dev_plan( 'p60.md', 'P-60', 'src/held.py' );
    $self->ok_cmd( 'git', 'add', '-A' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'add p60', '--no-verify' );
    my $other = Cwd::getcwd() . '-wt-held';
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', $other, 'HEAD' );
    $self->in_dir( $other, sub { verb_ok( $self, 'active', 'P-60' ) } );
    check( $self, "a held plan's file from an unbound checkout", 'BLOCK', 'src/held.py' );
    check( $self, 'another file from an unbound checkout',      'PASS',  'src/free.py' );
    $self->ok_cmd( 'git', 'worktree', 'remove', '--force', $other );
    return 1;
}

sub test_gitattributes_always_allowed
{
    my ($self) = @_;
    dev_plan( 'p97.md', 'P-97', 'src/other.py' );
    check( $self, '.gitattributes while a plan is in development', 'PASS', '.gitattributes' );
    return 1;
}

sub test_pickup_file_refused
{
    my ($self) = @_;
    my $r = check( $self, 'a file under .plans/pickup/', 'BLOCK', '.plans/pickup/notes.md' );
    $self->match_or_die( $r->{out} . $r->{err}, qr{'\.plans/pickup/notes\.md' is private}, 'the refusal names the file' );
    {
        local $ENV{SKIP_BLAST_RADIUS} = 1;
        check( $self, 'a pickup file with SKIP_BLAST_RADIUS=1', 'BLOCK', '.plans/pickup/notes.md' );
    }
    plans_worktree($self);
    append( '.plans/pickup/notes.md', "private\n" );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-f', 'pickup/notes.md' );
    $r = $self->in_dir( '.plans', sub { hook_call($self) } );
    $self->ok_cmd( 'git', '-C', '.plans', 'reset', '-q' );
    $self->true_or_die( $r->{exit} != 0, 'a pickup file in the .plans worktree is refused', $r->{out} . $r->{err} );
    $self->match_or_die( $r->{out} . $r->{err}, qr{'pickup/notes\.md' is private}, 'the refusal names the worktree path' );
    return 1;
}

sub test_pickup_keep_files_pass
{
    my ($self) = @_;
    check( $self, "the pickup folder's .gitignore and .gitkeep", 'PASS', '.plans/pickup/.gitignore', '.plans/pickup/.gitkeep' );
    return 1;
}

sub test_pickup_deletion_passes
{
    my ($self) = @_;
    append( '.plans/pickup/old.md', "once committed\n" );
    $self->ok_cmd( 'git', 'add', '.plans/pickup/old.md' );
    $self->ok_cmd( 'git', '-c', 'core.hooksPath=/dev/null', 'commit', '-qm', 'a pickup file committed by mistake' );
    $self->ok_cmd( 'git', 'rm', '-q', '--cached', '.plans/pickup/old.md' );
    stage($self);
    my $r = hook_call($self);
    clean($self);
    $self->true_or_die( $r->{exit} == 0, 'a staged deletion under .plans/pickup/ commits', $r->{out} . $r->{err} );
    return 1;
}

# Usage     : my $r = signing_call($self, \%config)
# Purpose   : Sets the git settings given, stages a change and runs the hook; the settings are unset after.
# Returns   : The call result.
sub signing_call
{
    my ( $self, $config ) = @_;
    $self->ok_cmd( 'git', 'config', $_, $config->{$_} ) foreach sort keys %{$config};
    stage( $self, 'src/a.py' );
    my $r = hook_call($self);
    clean($self);
    $self->run_cmd( 'git', 'config', '--unset', $_ ) foreach sort keys %{$config};
    return $r;
}

sub test_signing_required_refuses_unsigned_setting
{
    my ($self) = @_;
    my $r = signing_call( $self, { 'aapp.requireGpgSigning' => 'true', 'commit.gpgsign' => 'false' } );
    $self->true_or_die( $r->{exit} != 0, 'a commit git would not sign is refused', $r->{out} . $r->{err} );
    $self->match_or_die( $r->{out} . $r->{err}, qr/would not be signed, and aapp\.requireGpgSigning requires it: commit\.gpgsign=false in local \S*\.git\/config\. Fix: git config --local --unset commit\.gpgsign\./,
        'naming the key, its value, level, file and the fix' );
    $self->event_or_die( $r, 'signing', 'veto', reason => 'gpgsign_off', scope => 'local' );
    $r = signing_call( $self, { 'aapp.requireGpgSigning' => 'true', 'commit.gpgsign' => 'true' } );
    $self->true_or_die( ( $r->{out} . $r->{err} ) !~ /would not be signed/, 'with commit.gpgsign true it is not refused for signing' );
    return 1;
}

sub test_signing_not_required_runs_nothing
{
    my ($self) = @_;
    my $r = signing_call( $self, { 'commit.gpgsign' => 'false' } );
    $self->true_or_die( ( $r->{out} . $r->{err} ) !~ /sign/i, 'not required: nothing said about signing', $r->{out} . $r->{err} );
    $self->no_event_or_die( $r, 'signing', 'veto' );
    return 1;
}

sub test_signing_refused_under_skip_blast_radius
{
    my ($self) = @_;
    local $ENV{SKIP_BLAST_RADIUS} = 1;
    my $r = signing_call( $self, { 'aapp.requireGpgSigning' => 'true', 'commit.gpgsign' => 'false' } );
    $self->true_or_die( $r->{exit} != 0, 'SKIP_BLAST_RADIUS=1 still refuses an unsigned commit', $r->{out} . $r->{err} );
    $self->match_or_die( $r->{out} . $r->{err}, qr/would not be signed/, 'for signing' );
    return 1;
}

sub test_atomic_commit_mode
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode', 'atomic' );
    my $head = $self->ok_cmd( 'git', 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+\z//r;
    plan_full( 'p51.md',
        "* **Plan ID:** P-51\n* **Status:** ⚡ In Development\n* **Commits:** `$head`\n\n$SECTION4\n### 📂 Target Files (Modifications & Additions)\n- [ ] `src/a.py` -> target\n### 🛑 Out of Bounds (Do Not Touch)\n## end\n" );
    check( $self, 'atomic: a raw commit once the plan has one', 'BLOCK', 'src/a.py' );
    {
        local $ENV{AAPP_COMMIT_HELPER} = 1;
        check( $self, "atomic: the helper's commit", 'PASS', 'src/a.py' );
    }
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode', 'microcommits' );
    check( $self, 'microcommits: a raw commit', 'PASS', 'src/a.py' );
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode', 'atomic' );
    unlink('.plans/current/p51.md') or die "cannot remove the plan: $!\n";
    check( $self, 'atomic with no plan in development', 'PASS', 'src/a.py' );
    return 1;
}

sub test_member_leaves_architecture_to_group
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.commitMode', 'microcommits' );
    my $member = sub {
        my ($group) = @_;
        my $line = $group ne '' ? "* **Group:** $group\n" : '';
        plan_full( 'p71.md',
            "* **Plan ID:** P-71\n* **Status:** ⚡ In Development\n$line$SECTION4\n### 📂 Target Files (Modifications & Additions)\n- [ ] `src/a.py` -> target\n### 🛑 Out of Bounds (Do Not Touch)\n## end\n" );
    };
    $member->('P-70');
    bump();
    append( 'ARCHITECTURE.md', "# arch\n" );
    $self->ok_cmd( 'git', 'add', 'CHANGELOG.md', 'ARCHITECTURE.md' );
    commit_says( $self, 'a member commits ARCHITECTURE.md', 'BLOCK', 't', 'P-70' );
    $self->run_cmd( 'git', 'reset', '-q' );
    $self->run_cmd( 'git', 'checkout', '-q', '.' );
    unlink('ARCHITECTURE.md');
    $member->('');
    check( $self, 'a plan without a group commits ARCHITECTURE.md', 'PASS', 'ARCHITECTURE.md' );
    return 1;
}

sub test_governance_modes_and_gates
{
    my ($self) = @_;
    require AAPP::Governance;

    # 1. Default mode is hitl
    $self->run_cmd( 'git', 'config', '--unset', 'aapp.governance' );
    AAPP::Config::reset();
    my $mode = AAPP::Governance::governance_mode();
    $self->eq_or_die( $mode, 'hitl', 'default governance mode is hitl' );

    # 2. Configured modes
    foreach my $m (qw(strict lax autonomous hitl)) {
        $self->ok_cmd( 'git', 'config', 'aapp.governance', $m );
        AAPP::Config::reset();
        $self->eq_or_die( AAPP::Governance::governance_mode(), $m, "governance mode $m" );
    }

    # 3. Autonomous mode allows without handler
    $self->ok_cmd( 'git', 'config', 'aapp.governance', 'autonomous' );
    $self->run_cmd( 'git', 'config', '--unset', 'aapp.governanceHandler' );
    AAPP::Config::reset();
    my ( $rc, $why ) = AAPP::Governance::check_gate( 'freeze', 'P-99', undef );
    $self->eq_or_die( $rc, AAPP::Constants::RETURN_OK, 'autonomous mode allows freeze without handler' );

    # 4. Strict mode fails closed without handler
    $self->ok_cmd( 'git', 'config', 'aapp.governance', 'strict' );
    AAPP::Config::reset();
    ( $rc, $why ) = AAPP::Governance::check_gate( 'freeze', 'P-99', undef );
    $self->eq_or_die( $rc, AAPP::Constants::RETURN_FAIL, 'strict mode fails closed without handler' );
    $self->match_or_die( $why, qr/requires a configured 'aapp\.governanceHandler'/, 'naming the missing handler' );

    # 5. Lax mode allows without handler
    $self->ok_cmd( 'git', 'config', 'aapp.governance', 'lax' );
    AAPP::Config::reset();
    ( $rc, $why ) = AAPP::Governance::check_gate( 'freeze', 'P-99', undef );
    $self->eq_or_die( $rc, AAPP::Constants::RETURN_OK, 'lax mode allows without handler' );

    # 6. HITL mode allows without handler (collaborative internal)
    $self->ok_cmd( 'git', 'config', 'aapp.governance', 'hitl' );
    AAPP::Config::reset();
    ( $rc, $why ) = AAPP::Governance::check_gate( 'freeze', 'P-99', undef );
    $self->eq_or_die( $rc, AAPP::Constants::RETURN_OK, 'hitl mode allows without handler' );

    # 7. Mock handler execution (approving handler)
    my $approve_script = Cwd::abs_path('mock_approve.sh');
    AAPP::Tests::write_text( $approve_script, "#!/bin/sh\nexit 0\n" );
    chmod( 0755, $approve_script );
    $self->ok_cmd( 'git', 'config', 'aapp.governance', 'strict' );
    $self->ok_cmd( 'git', 'config', 'aapp.governanceHandler', $approve_script );
    AAPP::Config::reset();
    ( $rc, $why ) = AAPP::Governance::check_gate( 'freeze', 'P-99', undef );
    $self->eq_or_die( $rc, AAPP::Constants::RETURN_OK, 'handler exit 0 approved in strict mode' );

    # 8. Mock handler execution (refusing handler with JSON payload)
    my $refuse_script = Cwd::abs_path('mock_refuse.sh');
    AAPP::Tests::write_text( $refuse_script, "#!/bin/sh\necho '{\"approved\":false,\"reason\":\"pending_human_review\",\"prompt_instruction\":\"STOP\"}'\nexit 1\n" );
    chmod( 0755, $refuse_script );
    $self->ok_cmd( 'git', 'config', 'aapp.governanceHandler', $refuse_script );
    AAPP::Config::reset();
    ( $rc, $why ) = AAPP::Governance::check_gate( 'freeze', 'P-99', undef );
    $self->eq_or_die( $rc, AAPP::Constants::RETURN_FAIL, 'handler exit 1 refused in strict mode' );
    $self->match_or_die( $why, qr/\[Governance Gate\] .*refused.*\n.*pending_human_review(?s:.*)STOP/, 'the refusal carries the reason and the directive' );

    # 9. In lax mode, refusing handler emits warning but allows
    $self->ok_cmd( 'git', 'config', 'aapp.governance', 'lax' );
    AAPP::Config::reset();
    ( $rc, $why ) = AAPP::Governance::check_gate( 'freeze', 'P-99', undef );
    $self->eq_or_die( $rc, AAPP::Constants::RETURN_WARN, 'handler exit 1 warned and allowed in lax mode' );
    $self->match_or_die( $why, qr/\[Governance Gate\] .*advisory/, 'with the warning' );

    # 10. Amendment verification with handler
    $self->ok_cmd( 'git', 'config', 'aapp.governanceHandler', $approve_script );
    AAPP::Config::reset();
    my ($v_rc) = AAPP::Governance::verify_amendment( 'P-111', 8, 'valid_token', '## 2. Shared Decisions' );
    $self->eq_or_die( $v_rc, AAPP::Constants::RETURN_OK, 'verify_amendment passes with approving handler' );

    $self->ok_cmd( 'git', 'config', 'aapp.governanceHandler', $refuse_script );
    AAPP::Config::reset();
    my ($v_rc_bad) = AAPP::Governance::verify_amendment( 'P-111', 8, 'bad_token', '## 2. Shared Decisions' );
    $self->eq_or_die( $v_rc_bad, AAPP::Constants::RETURN_FAIL, 'verify_amendment fails with refusing handler' );

    # Clean up mock handlers
    unlink($approve_script);
    unlink($refuse_script);
    $self->run_cmd( 'git', 'config', '--unset', 'aapp.governanceHandler' );
    $self->run_cmd( 'git', 'config', '--unset', 'aapp.governance' );
    AAPP::Config::reset();
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
