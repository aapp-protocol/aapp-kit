package AAPP::T::Core::WriteGuard;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Copy ();
use File::Path ();
use AAPP::Doc::Plan ();
use AAPP::JSON      ();
use AAPP::Tests     ();
use AAPP::Hooks::WriteGuard ();

# Each test_<name> sub is described by its line in lib/docs/core/write-guard.md. Run alone: prove -l t/core/write-guard.t
# Standard fixtures are built through AAPP::Doc::Plan's renderers; the hand-edit inputs (statuses, notes and
# path lines as an agent writes them) stay literal on purpose: they are what the guard reads.

our $SECTION4 = '## 💥 4. Blast Radius & System Boundaries';

# Usage     : fixture($self)
# Purpose   : A repository with src/a.py and the three doc anchors committed, and the guard's files in .githooks.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_repo();
    File::Path::make_path( 'src', '.plans/current', '.agents', '.githooks' );
    AAPP::Tests::write_text( 'src/a.py',        "x=1\n" );
    AAPP::Tests::write_text( 'CHANGELOG.md',    "# CL\n" );
    AAPP::Tests::write_text( 'CODEMAP.md',      "# CM\n" );
    AAPP::Tests::write_text( 'ARCHITECTURE.md', "# AR\n" );
    $self->ok_cmd( 'git', 'add', '-A' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'init' );
    File::Copy::copy( "$self->{kit}/templates/blast-radius-guard.sh", '.githooks/blast-radius-guard' ) or die "cannot copy the guard: $!\n";
    chmod( 0755, '.githooks/blast-radius-guard' ) or die "cannot chmod the guard: $!\n";
    return 1;
}

# Usage     : my $guard = guard_path($self)
# Purpose   : The kit's guard hook entry, run as an agent runs it.
# Returns   : The path.
sub guard_path { my ($self) = @_; return "$self->{kit}/templates/blast-radius-guard.sh"; }

# Usage     : my $r = guard_call($self, [{ stdin => $json },] @args)
# Purpose   : Runs AAPP::Hooks::WriteGuard in a fork, with the test's log watched.
# Returns   : The call result: exit 0 allows, 2 denies; events hold its guard.check.
sub guard_call
{
    my ( $self, @args ) = @_;
    my $opt = ref( $args[0] ) eq 'HASH' ? shift(@args) : {};
    $self->enable_log('.') if !@{ $self->{logs} // [] };
    return $self->perl_call( $opt, 'AAPP::Hooks::WriteGuard', 'run', 'AAPP::Hooks::WriteGuard', @args );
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

# Usage     : plan($name, $body)
# Purpose   : Writes a plan from a §4 body: a plan title naming its Plan ID, its leading '* **Field:**'
#             lines above the §4 heading as its doc header, then its protocol marker pair (the body's own
#             when it has one).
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
    my ($id) = map { /^\* \*\*Plan ID:\*\* (\S+)/ ? $1 : () } @header;
    my @marker = ( grep { index( $_, '<!-- AAPP-PROTOCOL:' ) == 0 } @header ) ? () : ( '<!-- AAPP-PROTOCOL:START v0.9.0 -->', '<!-- AAPP-PROTOCOL:END -->' );
    AAPP::Tests::plan_hand_edit( ".plans/current/$name", join( "\n", '# 🗺️ Plan ' . ( $id // 'P-0' ) . ': Fixture', @header, @marker, $SECTION4, @rest ) . "\n" );
    return 1;
}

# Usage     : my $body = radius_body(\@fields, [ [ $path, $why, $marker ] ], [ [ $path, $why ] ])
# Purpose   : A §4 body built through AAPP::Doc::Plan's renderers: header fields, the Target Files and Out
#             of Bounds lists, and an end heading.
# Returns   : The text.
sub radius_body
{
    my ( $fields, $targets, $oob ) = @_;
    my $entry = sub { return AAPP::Doc::Targets::target_render( { path => $_[0][0], why => $_[0][1], ( defined $_[0][2] ? ( marker => $_[0][2] ) : () ) } ); };
    my @lines = map { AAPP::Tests::field_line( @{$_} ) } @{$fields};
    push @lines, $AAPP::Doc::Targets::TARGETS_HEADING, map { $entry->($_) } @{$targets};
    push @lines, $AAPP::Doc::Targets::OOB_HEADING,     map { $entry->($_) } @{ $oob // [] };
    return join( '', map {"$_\n"} @lines, '## end' );
}

# Usage     : my $json = payload($tool, $path, $content)
# Purpose   : A PreToolUse payload naming the tool and file (and content when given).
# Returns   : The JSON text.
sub payload
{
    my ( $tool, $path, $content ) = @_;
    my $input = '"file_path": ' . AAPP::JSON::json_str($path) . ( defined $content ? ', "content": ' . AAPP::JSON::json_str($content) : '' );
    return '{"tool_name": ' . AAPP::JSON::json_str($tool) . ', "tool_input": {' . $input . "}}\n";
}

# Usage     : my $rc = json_rc($self, $tool, $path)
# Purpose   : The guard's exit for a JSON payload.
# Returns   : The exit code.
sub json_rc { my ( $self, $tool, $path ) = @_; return guard_call( $self, { stdin => payload( $tool, $path ) } )->{exit}; }

# Usage     : decision($self, $label, 'ALLOW'|'DENY', $path [, $reason])
# Purpose   : The guard decides the same for the path by command line and by an Edit payload with the absolute
#             path. A denial records guard.check deny (with the reason, when given); an allowance records no
#             denial, and its reason when given.
# Returns   : 1; dies naming both decisions, or the event, when either differs.
sub decision
{
    my ( $self, $label, $want, $path, $reason ) = @_;
    my $abs = $path =~ m{^/} ? $path : Cwd::getcwd() . "/$path";
    foreach my $r ( guard_call( $self, $path ), guard_call( $self, { stdin => payload( 'Edit', $abs ) } ) ) {
        my $got = $r->{exit} == 0 ? 'ALLOW' : $r->{exit} == 2 ? 'DENY' : "exit $r->{exit}";
        $self->true_or_die( $got eq $want, "$label: want $want", "got $got: $r->{err}" );
        my @checks = grep { $_->{command} eq 'guard' && $_->{event} eq 'check' } @{ $r->{events} };
        if ( $want eq 'DENY' || defined $reason ) {
            $self->event_or_die( $r, 'guard', 'check', decision => lc($want), ( defined $reason ? ( reason => $reason ) : () ) );
        } else {
            $self->true_or_die( !grep( { $_->{data}{decision} ne 'allow' } @checks ), "$label: no guard.check denial", AAPP::JSON::encode( [ map { $_->{data} } @checks ] ) );
        }
    }
    return 1;
}

# Usage     : decisions($self, [$label, $want, $path], ...)
# Purpose   : Several decisions in a row.
# Returns   : 1
sub decisions { my ( $self, @rows ) = @_; decision( $self, @{$_} ) for @rows; return 1; }

# Usage     : simple_plan()
# Purpose   : A plan without header: three targets, src/secret.py out of bounds.
# Returns   : 1
sub simple_plan
{
    return plan( 'p.md',
        radius_body( [], [ [ 'src/a.py', 'allowed' ], [ 'src/new_mod.py', 'allowed with backticks', 'NEW FILE' ], [ 'src/my dir/b.py', 'allowed with spaces' ] ], [ [ 'src/secret.py', 'excluded' ] ] ) );
}

# Usage     : forbidden_plan()
# Purpose   : A plan without targets whose Out of Bounds names src/forbidden.py.
# Returns   : 1
sub forbidden_plan
{
    return plan( 'p.md', radius_body( [], [], [ [ 'src/forbidden.py', 'denied' ] ] ) );
}

# Usage     : dev_plan($name, $id, $target, $oob)
# Purpose   : A plan in development with one target and, when given, one Out of Bounds file.
# Returns   : 1
sub dev_plan
{
    my ( $name, $id, $target, $oob ) = @_;
    return plan( $name, radius_body( [ [ 'Plan ID', $id ], [ 'Status', '⚡ In Development' ] ], [ [ $target, 'target' ] ], defined $oob ? [ [ $oob, 'excluded' ] ] : [] ) );
}

sub test_targets_and_shared_docs_decide
{
    my ($self) = @_;
    simple_plan();
    decisions(
        $self,
        [ 'declared target',                    'ALLOW', 'src/a.py', 'target' ],
        [ 'backticked new target',              'ALLOW', 'src/new_mod.py' ],
        [ 'file no plan targets',               'DENY',  'src/untracked.py' ],
        [ 'out of bounds',                      'DENY',  'src/secret.py', 'out_of_bounds' ],
        [ 'path named only in prose',           'DENY',  'src/prose.py' ],
        [ 'agent may write plans',              'ALLOW', '.plans/current/new.md' ],
        [ 'agent may write its rules',          'ALLOW', '.agents/AGENTS.md' ],
        [ 'invariant anchor',                   'ALLOW', 'CHANGELOG.md' ],
        [ 'invariant anchor CHEATSHEET.md',     'ALLOW', 'CHEATSHEET.md' ],
        [ 'invariant anchor COOKBOOK.md',       'ALLOW', 'COOKBOOK.md' ],
        [ 'shared documentation docs/concepts', 'ALLOW', 'docs/concepts/01-test.md' ],
        [ 'shared documentation docs/recipes',  'ALLOW', 'docs/recipes/workflow.md' ],
        [ 'second stray file',                  'DENY',  'src/other.py' ],
    );
    return 1;
}

sub test_self_protection
{
    my ($self) = @_;
    simple_plan();
    decisions(
        $self,
        [ 'settings that wire up the hook',      'DENY',  '.claude/settings.json', 'self_protection' ],
        [ 'local settings override',             'DENY',  '.claude/settings.local.json' ],
        [ 'canonical claude settings',           'DENY',  '.agents/claude/settings.json' ],
        [ 'canonical aapp governance skill',     'DENY',  '.agents/skills/aapp-freeze/SKILL.md' ],
        [ 'bridged aapp governance skill',       'DENY',  '.claude/skills/aapp-freeze/SKILL.md' ],
        [ 'canonical plan governance skill',     'DENY',  '.agents/skills/plan/SKILL.md' ],
        [ 'bridged plan governance skill',       'DENY',  '.claude/skills/plan/SKILL.md' ],
        [ 'canonical start skill',               'DENY',  '.agents/skills/aapp/SKILL.md', 'self_protection' ],
        [ 'bridged start skill',                 'DENY',  '.claude/skills/aapp/SKILL.md', 'self_protection' ],
        [ 'user custom skill allowed',           'ALLOW', '.agents/skills/custom-deploy/SKILL.md' ],
        [ 'the commit-time hook',                'DENY',  '.githooks/pre-commit' ],
        [ 'the namespaced commit-time hook',     'DENY',  '.githooks/aapp-pre-commit' ],
        [ 'the guard itself',                    'DENY',  '.githooks/blast-radius-guard', 'self_protection' ],
        [ 'raw git hooks dir',                   'DENY',  '.git/hooks/pre-commit' ],
        [ "another agent's rule file",           'DENY',  '.cursor/rules/aapp.mdc' ],
        [ 'plans still writable',                'ALLOW', '.plans/plans_road_map.md' ],
        [ 'agent rules still writable',          'ALLOW', '.agents/PROJECT.MD' ],
    );
    return 1;
}

sub test_self_protection_in_mounted_worktrees
{
    my ($self) = @_;
    simple_plan();
    File::Path::remove_tree( '.agents', '.githooks' );
    foreach my $name (qw(agents githooks)) {
        $self->ok_cmd( 'git', 'branch', '-q', "$name-wt" );
        $self->ok_cmd( 'git', 'worktree', 'add', '-q', ".$name", "$name-wt" );
    }
    my @rows = (
        [ 'mounted: a hook',               'DENY',  '.githooks/pre-commit', 'self_protection' ],
        [ 'mounted: the guard',            'DENY',  '.githooks/blast-radius-guard', 'self_protection' ],
        [ 'mounted: a kit skill',          'DENY',  '.agents/skills/aapp-done/SKILL.md', 'self_protection' ],
        [ 'mounted: the claude settings',  'DENY',  '.agents/claude/settings.json', 'self_protection' ],
        [ 'mounted: the project rules',    'ALLOW', '.agents/PROJECT.MD' ],
        [ 'mounted: the codemap',          'ALLOW', '.agents/CODEMAP.md' ],
        [ "mounted: the project's skill",  'ALLOW', '.agents/skills/custom-deploy/SKILL.md' ],
    );
    decisions( $self, @rows );
    $self->in_dir( '.agents', sub { decision( $self, 'from inside .agents: a kit skill', 'DENY', 'skills/aapp-done/SKILL.md', 'self_protection' ); } );
    return 1;
}

sub test_home_kit_refused
{
    my ($self) = @_;
    simple_plan();
    my $repo = Cwd::getcwd();
    my $data = "$self->{scratch}/data";
    File::Path::make_path("$data/aapp-kit/lib");
    local $ENV{XDG_DATA_HOME} = $data;
    decisions(
        $self,
        [ 'the home kit',                 'DENY',  "$data/aapp-kit/lib/AAPP/Paths.pm", 'self_protection' ],
        [ 'a folder only named like it',  'ALLOW', "$data/aapp-kit-notes/a.md", 'external_allow' ],
    );
    link_to( 'src/kit', "$data/aapp-kit" );
    decision( $self, 'through a link into the home kit', 'DENY', 'src/kit/lib/x.pm', 'self_protection' );
    File::Path::remove_tree("$data/aapp-kit");
    link_to( "$data/aapp-kit", $repo );
    decisions(
        $self,
        [ 'a checkout linked by develop: a target',          'ALLOW', "$data/aapp-kit/src/a.py", 'target' ],
        [ 'a checkout linked by develop: an undeclared file', 'DENY', "$data/aapp-kit/src/other.py", 'out_of_bounds' ],
        [ 'the checkout itself: a target',                   'ALLOW', 'src/a.py', 'target' ],
    );
    return 1;
}

sub test_settings_folders_refused
{
    my ($self) = @_;
    simple_plan();
    my $user   = "$ENV{XDG_CONFIG_HOME}/aapp";
    my $system = $ENV{AAPP_SYS_CONF_DIR};
    File::Path::make_path( "$user/hooks", "$system/hooks", "$self->{scratch}/plain" );
    $self->ok_cmd( 'git', 'config', '--add', 'aapp.allowPath', $system );
    link_to( "$ENV{XDG_CONFIG_HOME}/other", $user );
    my @rows = (
        [ "the user's hook registry",        'DENY',  "$user/hooks/project.0a1b2c.tsv", 'self_protection' ],
        [ "the user's main.conf",            'DENY',  "$user/main.conf",                'self_protection' ],
        [ "the system's hook registry",      'DENY',  "$system/hooks/project.0a1b2c.tsv", 'self_protection' ],
        [ 'through a link',                  'DENY',  "$ENV{XDG_CONFIG_HOME}/other/main.conf", 'self_protection' ],
        [ "another program's settings",      'ALLOW', "$ENV{XDG_CONFIG_HOME}/tool/main.conf", 'external_allow' ],
        [ 'a folder only named like it',     'ALLOW', "$ENV{XDG_CONFIG_HOME}/aapp-notes/a.md", 'external_allow' ],
    );
    decisions( $self, @rows );
    # Without a repository no test log is watched: the exit code decides
    $self->in_dir( "$self->{scratch}/plain", sub {
        foreach my $row (@rows) {
            my $r = $self->run_cmd( guard_path($self), $row->[2] );
            $self->eq_or_die( $r->{exit}, $row->[1] eq 'DENY' ? 2 : 0, "outside a repository: $row->[0]: $r->{err}" );
        }
    } );
    return 1;
}

sub test_active_buffer_picks_the_plan
{
    my ($self) = @_;
    dev_plan( 'a.md', 'P-1', 'src/a.py', 'src/b.py' );
    dev_plan( 'b.md', 'P-2', 'src/b.py' );
    AAPP::Tests::write_text( '.git/aapp_active_plan', "P-2\n" );
    decision( $self, 'P-2 bound: its target allowed, P-1 exclusion ignored', 'ALLOW', 'src/b.py' );
    decision( $self, "P-2 bound: P-1's target denied",                      'DENY',  'src/a.py' );
    AAPP::Tests::write_text( '.git/aapp_active_plan', "P-1\n" );
    decision( $self, 'P-1 bound: its target allowed',      'ALLOW', 'src/a.py' );
    decision( $self, 'P-1 bound: its exclusion enforced', 'DENY',  'src/b.py' );
    unlink('.git/aapp_active_plan') or die "cannot remove the buffer: $!\n";
    decision( $self, 'two plans in development, no binding', 'DENY', 'src/b.py', 'multiple_dev' );
    return 1;
}

sub test_blocked_plan_grants_nothing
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
    decision( $self, 'unbound write to halted plan denied', 'DENY', 'src/blocked_target.py', 'blocked' );
    AAPP::Tests::write_text( '.git/aapp_active_plan', 'P-30' );
    decision( $self, 'bound blocked plan target denied', 'DENY', 'src/blocked_target.py', 'blocked' );
    unlink('.git/aapp_active_plan');
    return 1;
}

sub test_implemented_plan_writes_nothing
{
    my ($self) = @_;
    plan( 'implemented.md', radius_body( [ [ 'Plan ID', 'P-31' ], [ 'Status', '🏁 Implemented' ] ], [ [ 'src/impl_target.py', 'target' ] ] ) );
    decision( $self, 'unbound write to an implemented plan denied', 'DENY', 'src/impl_target.py', 'implemented' );
    AAPP::Tests::write_text( '.git/aapp_active_plan', 'P-31' );
    decision( $self, 'bound implemented plan target denied', 'DENY', 'src/impl_target.py', 'implemented' );
    unlink('.git/aapp_active_plan');
    $self->ok_cmd( 'git', 'add', '-A' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'add implemented plan' );
    my $other = Cwd::getcwd() . '-wt-impl';
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', $other, 'HEAD' );
    $self->in_dir( $other, sub { verb_ok( $self, 'plan', 'active', 'P-31' ); } );
    decision( $self, 'its targets stay held for other checkouts', 'DENY', 'src/impl_target.py', 'held' );
    $self->ok_cmd( 'git', 'worktree', 'remove', '--force', $other );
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
    decision( $self, 'active plan writes shared target despite pre-start blocked plan', 'ALLOW', 'src/shared.py' );
    plan( 'P30-blocked.md', <<'EOF' );
* **Plan ID:** P-30
* **Status:** 🟥 BLOCKED
* **Blocked On:** #286 (was ⚡ In Development)
### 📂 Target Files (Modifications & Additions)
- [ ] `src/shared.py` -> halted plan target
### 🛑 Out of Bounds (Do Not Touch)
## end
EOF
    decision( $self, 'active plan writes shared target despite halted blocked plan', 'ALLOW', 'src/shared.py' );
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
    decision( $self, 'pre-start blocked plan restricts no unbound write', 'ALLOW', 'src/prestart.py' );
    return 1;
}

sub test_guard_follows_adopter_statuses
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.planState.blocked',        '⛔|Halted|⛔ Halted|40' );
    $self->ok_cmd( 'git', 'config', 'aapp.planState.in-development', '🚧|Building|🚧 Building|30' );
    plan( 'halted.md', <<'EOF' );
* **Status:** ⛔ Halted
* **Blocked On:** #1 (was 🚧 Building)
### 📂 Target Files (Modifications & Additions)
- [ ] `src/halted_target.py` -> would be allowed if not halted
### 🛑 Out of Bounds (Do Not Touch)
## end
EOF
    decision( $self, 'adopter blocked status', 'DENY', 'src/halted_target.py' );
    unlink('.plans/current/halted.md') or die "cannot remove halted.md: $!\n";
    plan( 'building.md', <<'EOF' );
* **Plan ID:** P-40
* **Status:** 🚧 Building
### 📂 Target Files (Modifications & Additions)
- [ ] `src/building_target.py` -> the plan in development
### 🛑 Out of Bounds (Do Not Touch)
## end
EOF
    decision( $self, "adopter in-development plan's target", 'ALLOW', 'src/building_target.py' );
    decision( $self, 'adopter in-development plan confines', 'DENY',  'src/elsewhere.py' );
    return 1;
}

sub test_fails_open_on_bad_input
{
    my ($self) = @_;
    decision( $self, 'no active plans',                       'ALLOW', 'src/any.py' );
    decision( $self, 'self-protection holds with no plans',  'DENY',  '.githooks/blast-radius-guard' );
    foreach my $input ( [ 'garbage stdin', "garbage json\n" ], [ 'empty object', "{}\n" ],
        [ 'non-file tool', qq({"tool_name":"Read","tool_input":{"file_path":"a.py"}}\n) ], [ 'empty stdin', '' ] ) {
        $self->eq_or_die( guard_call( $self, { stdin => $input->[1] } )->{exit}, 0, "$input->[0] is allowed" );
    }
    local $ENV{SKIP_BLAST_RADIUS} = 1;
    $self->eq_or_die( guard_call( $self, 'src/forbidden.py' )->{exit}, 0, 'SKIP_BLAST_RADIUS=1 lets the write through' );
    return 1;
}

sub test_deny_payload_schema
{
    my ($self) = @_;
    forbidden_plan();
    $self->enable_log('.');
    my $r = $self->run_cmd( { stdin => payload( 'Write', Cwd::getcwd() . '/src/forbidden.py' ) }, guard_path($self) );
    $self->event_or_die( $r, 'guard', 'check', decision => 'deny', path => 'src/forbidden.py', reason => 'out_of_bounds' );
    my ( $rc, $d, $why ) = AAPP::JSON::decode( $r->{out} );
    $self->true_or_die( defined $d && ref($d) eq 'HASH', 'the decision is a JSON object', $why // $r->{out} );
    my $hso = $d->{hookSpecificOutput} // {};
    $self->eq_or_die( $d->{decision} // '', 'deny', 'decision deny' );
    $self->true_or_die( ( $d->{reason} // '' ) ne '', 'a reason' );
    $self->eq_or_die( $hso->{hookEventName}            // '', 'PreToolUse', 'the event name' );
    $self->eq_or_die( $hso->{permissionDecision}       // '', 'deny',       'the permission decision' );
    $self->eq_or_die( $hso->{permissionDecisionReason} // '', $d->{reason}, 'the same reason' );
    $self->match_or_die( $r->{err}, qr/\[ write-guard \] \[Blast Radius\] /, 'stderr names the hook and the blast radius' );
    return 1;
}

sub test_large_payload_denied
{
    my ($self) = @_;
    forbidden_plan();
    my $r = guard_call( $self, { stdin => payload( 'Write', Cwd::getcwd() . '/src/forbidden.py', 'x' x 350000 ) } );
    $self->eq_or_die( $r->{exit}, 2, 'a payload over 300 KB is denied' );
    $self->event_or_die( $r, 'guard', 'check', decision => 'deny', path => 'src/forbidden.py', reason => 'out_of_bounds' );
    return 1;
}

sub test_latin1_byte_payload_decides
{
    my ($self) = @_;
    forbidden_plan();
    my $file = "$self->{scratch}/latin1.json";
    open( my $fh, '>:raw', $file ) or die "cannot write $file: $!\n";
    print {$fh} payload( 'Write', Cwd::getcwd() . '/src/forbidden.py', "a \xA7 b" );
    close($fh);
    my $r = $self->run_cmd( 'sh', '-c', '"$0" < "$1"', guard_path($self), $file );
    $self->eq_or_die( $r->{exit}, 2, "a bare Latin-1 byte is decided, not a crash: $r->{err}" );
    return 1;
}

sub test_external_paths_and_precedence
{
    my ($self) = @_;
    plan( 'p.md', <<'EOF' );
### 📂 Target Files (Modifications & Additions)
- [ ] `src/a.py` -> allowed
### 🛑 Out of Bounds (Do Not Touch)
- [ ] `src/forbidden.py` -> forbidden
## end
EOF
    my $home = $ENV{HOME};
    my $repo = Cwd::getcwd();
    my $custom = "$self->{scratch}/custom_external";
    File::Path::make_path($custom);
    $self->ok_cmd( 'git', 'config', '--add', 'aapp.allowPath', $custom );
    decisions(
        $self,
        [ 'claude memory path allowlisted',       'ALLOW', "$home/.claude/projects/test/memory/note.md" ],
        [ 'antigravity brain path allowlisted',   'ALLOW', "$home/.gemini/antigravity-ide/brain/test.md" ],
        [ 'temp scratchpad allowlisted',          'ALLOW', '/tmp/scratchpad_aapp_test.txt', 'external_allow' ],
        [ 'aapp.allowPath',                       'ALLOW', "$custom/notes.md", 'external_allow' ],
        [ 'external path without allowlist entry', 'DENY', '/var/data/arbitrary/file.txt', 'out_of_bounds' ],
        [ 'claude settings win over the allowlist',   'DENY', "$home/.claude/settings.json" ],
        [ 'governance skill wins over the allowlist', 'DENY', "$home/.claude/skills/aapp-done/SKILL.md" ],
        [ 'git config wins over the allowlist',       'DENY', "$repo/.git/config" ],
    );
    $self->ok_cmd( 'git', 'config', '--add', 'aapp.allowPath', $home );
    decisions(
        $self,
        [ 'ssh keys denied with HOME allowed',  'DENY', "$home/.ssh/authorized_keys", 'hard_deny' ],
        [ 'shell rc denied with HOME allowed',  'DENY', "$home/.bashrc" ],
        [ 'local bin denied with HOME allowed', 'DENY', "$home/.local/bin/evil_script" ],
        [ 'traversal into the repository closed', 'DENY', "/tmp/..$repo/src/forbidden.py" ],
    );
    $self->eq_or_die( json_rc( $self, 'MultiEdit', "$repo/src/forbidden.py" ), 2, 'MultiEdit out of bounds is denied' );
    $self->eq_or_die( json_rc( $self, 'MultiEdit', "$repo/src/a.py" ),         0, 'MultiEdit on a target is allowed' );
    return 1;
}

sub test_companion_without_guard
{
    my ($self) = @_;
    simple_plan();
    my $comp = '/var/data/companion';    # no folder below /tmp, which the allowlist holds
    my $repo = Cwd::realpath( Cwd::getcwd() );
    local $ENV{AAPP_SYS_CONF_DIR}  = "$self->{scratch}/etc";
    local $ENV{AAPP_SYSTEM_PREFIX} = "$self->{scratch}/usr";
    $self->ok_cmd( 'git', 'config', 'aapp.companion.other.path', $comp );
    decision( $self, 'on a home install', 'ALLOW', "$comp/a.txt", 'companion' );

    File::Path::make_path( "$ENV{AAPP_SYSTEM_PREFIX}/share/aapp-kit/lib/AAPP", $ENV{AAPP_SYS_CONF_DIR} );
    AAPP::Tests::write_text( "$ENV{AAPP_SYSTEM_PREFIX}/share/aapp-kit/lib/AAPP/JSON.pm", "1;\n" );
    my $settings = "[aapp]\nlogFile = $self->{logs}[0]\n";
    AAPP::Tests::write_text( "$ENV{AAPP_SYS_CONF_DIR}/main.conf", $settings );
    $self->ok_cmd( 'git', 'config', 'aapp.allowPath', $comp );
    decision( $self, 'on a system install, whatever the project allows', 'DENY', "$comp/a.txt", 'out_of_bounds' );
    AAPP::Tests::write_text( "$ENV{AAPP_SYS_CONF_DIR}/main.conf", $settings . "[aapp \"repo:$repo\"]\nallowPath = $comp\n" );
    decision( $self, "once the system's file allows its folder", 'ALLOW', "$comp/a.txt", 'external_allow' );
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
    decisions(
        $self,
        [ '* matches in its directory',          'ALLOW', 'src/app.py' ],
        [ '* does not cross directories',        'DENY',  'src/deep/nested/app.py' ],
        [ '** matches at its root',              'ALLOW', 'pkg/main.go' ],
        [ '** matches nested directories',       'ALLOW', 'pkg/sub/deep/worker.go' ],
        [ '? matches one character',             'ALLOW', 'scripts/a.sh' ],
        [ '? rejects two characters',            'DENY',  'scripts/ab.sh' ],
        [ 'a bracket class matches a digit',     'ALLOW', 'migrations/001_init.sql' ],
        [ 'a range matches a digit inside it',   'ALLOW', 'migrations/5_x.sql' ],
        [ 'a bracket class rejects a non-digit', 'DENY',  'migrations/test.sql' ],
        [ 'a directory prefix matches its files', 'ALLOW', 'docs/guide.md' ],
        [ 'and nested files',                    'ALLOW', 'docs/api/v1/spec.md' ],
        [ 'an Out of Bounds wildcard blocks',    'DENY',  'src/forbidden_test.py' ],
    );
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
    decisions(
        $self,
        [ 'blockquote path',                     'DENY',  'src/quoted.py' ],
        [ 'foreign subsection path',             'DENY',  'src/notes.py' ],
        [ 'Required Test Files path',            'ALLOW', 'tests/boundary_test.sh' ],
        [ 'a declared target beside them',       'ALLOW', 'src/a.py' ],
    );
    return 1;
}

sub test_only_in_development_plans_grant
{
    my ($self) = @_;
    plan( 'frozen.md', <<'EOF' );
* **Plan ID:** P-10
* **Status:** 🔷 Frozen
### 📂 Target Files (Modifications & Additions)
- [ ] `src/frozen_target.py` -> in backlog, not in dev
### 🛑 Out of Bounds (Do Not Touch)
## end
EOF
    decision( $self, 'a frozen plan alone restricts nothing', 'ALLOW', 'src/frozen_target.py' );
    dev_plan( 'active.md', 'P-11', 'src/active_target.py' );
    decision( $self, "the plan in development's target",            'ALLOW', 'src/active_target.py' );
    decision( $self, "the frozen plan's target beside it is denied", 'DENY',  'src/frozen_target.py' );
    unlink('.plans/current/active.md') or die "cannot remove active.md: $!\n";
    plan( 'legacy.md', <<'EOF' );
* **Plan ID:** P-11
* **Status:** 🟠 In Development
### 📂 Target Files (Modifications & Additions)
- [ ] `src/legacy_target.py` -> legacy in flight
### 🛑 Out of Bounds (Do Not Touch)
## end
EOF
    dev_plan( 'dev.md', 'P-12', 'src/dev_target.py' );
    decision( $self, 'a retired status grants nothing', 'DENY', 'src/legacy_target.py' );
    return 1;
}

sub test_active_verb_switches_plan
{
    my ($self) = @_;
    dev_plan( 'p1.md', 'P-20', 'src/p1_target.py' );
    dev_plan( 'p2.md', 'P-21', 'src/p2_target.py' );
    verb_ok( $self, 'active', 'P-20' );
    decision( $self, 'P-20 bound: its target allowed',    'ALLOW', 'src/p1_target.py' );
    decision( $self, "P-20 bound: P-21's target denied", 'DENY',  'src/p2_target.py' );
    verb_ok( $self, 'active', 'P-21' );
    decision( $self, 'P-21 bound: its target allowed',    'ALLOW', 'src/p2_target.py' );
    decision( $self, "P-21 bound: P-20's target denied", 'DENY',  'src/p1_target.py' );
    verb_ok( $self, 'active', 'swap' );
    decision( $self, 'swap returns to P-20',             'ALLOW', 'src/p1_target.py' );
    decision( $self, "swap: P-21's target denied again", 'DENY',  'src/p2_target.py' );
    verb_ok( $self, 'active', 'clear' );
    decision( $self, 'clear: two plans in development, no binding', 'DENY', 'src/p1_target.py' );
    return 1;
}

sub test_freeze_start_grants_at_once
{
    my ($self) = @_;
    plan( 'draft.md', <<'EOF' );
* **Plan ID:** P-30
* **Changelog:** Added: Fast feature
* **Status:** 📝 Refining
<!-- AAPP-PROTOCOL:START v0.9.0 -->
<!-- AAPP-PROTOCOL:END -->
### 📂 Target Files (Modifications & Additions)
- [ ] `src/fast_feature.py` -> feature target
### 🛑 Out of Bounds (Do Not Touch)
## ❓ 5. Open Questions
* [x] Question 1 resolved
## 📦 6. Change Log
EOF
    verb_ok( $self, 'freeze-start', 'P-30' );
    decision( $self, 'its target is allowed at once', 'ALLOW', 'src/fast_feature.py' );
    decision( $self, 'an undeclared file is denied',  'DENY',  'src/other.py' );
    return 1;
}

sub test_linked_worktree_and_held_plans
{
    my ($self) = @_;
    dev_plan( 'p_wt.md', 'P-40', 'src/wt_target.py' );
    $self->ok_cmd( 'git', 'add', '-A' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'add wt plan' );
    my $other = Cwd::getcwd() . '-wt-agent2';
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', $other, 'HEAD' );
    $self->in_dir(
        $other,
        sub {
            verb_ok( $self, 'plan', 'P-40' );
            decision( $self, "a linked worktree reads the primary's plans", 'ALLOW', 'src/wt_target.py' );
            decision( $self, 'and denies an undeclared file',               'DENY',  'src/secret_wt.py' );
            verb_ok( $self, 'active', 'P-40' );
        }
    );
    decision( $self, 'an unbound checkout refuses a plan held elsewhere', 'DENY',  'src/wt_target.py', 'held' );
    decision( $self, 'and does not adopt it',                             'ALLOW', 'src/free_main.py' );
    $self->ok_cmd( 'git', 'worktree', 'remove', '--force', $other );
    return 1;
}

sub test_workspace_worktree_reads_its_buffer
{
    my ($self) = @_;
    dev_plan( 'p_ws1.md', 'P-41', 'src/deep/ws_one.py', 'src/deep/ws_two.py' );
    dev_plan( 'p_ws2.md', 'P-42', 'src/deep/ws_two.py', 'src/deep/ws_one.py' );
    dev_plan( 'p_ws3.md', 'P-43', 'src/deep/ws_three.py' );
    File::Path::make_path('src/deep');
    AAPP::Tests::write_text( 'src/deep/ws_one.py', "x=1\n" );
    AAPP::Tests::write_text( 'src/deep/ws_two.py', "x=2\n" );
    $self->ok_cmd( 'git', 'add', '-A' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'add ws plans' );
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', '.workspace/P41', 'HEAD' );
    my $gitdir = $self->ok_cmd( 'git', '-C', '.workspace/P41', 'rev-parse', '--absolute-git-dir' )->{out} =~ s/\s+\z//r;
    AAPP::Tests::write_text( "$gitdir/aapp_active_plan", "P-41\n" );
    AAPP::Tests::write_text( '.git/aapp_active_plan',   "P-42\n" );
    $self->in_dir(
        '.workspace/P41',
        sub {
            decision( $self, 'workspace worktree: its own target in a subdirectory', 'ALLOW', 'src/deep/ws_one.py' );
            decision( $self, "workspace worktree: the other plan's target",           'DENY',  'src/deep/ws_two.py' );
        }
    );
    decision( $self, 'primary: its own target in a subdirectory', 'ALLOW', 'src/deep/ws_two.py' );
    decision( $self, "primary: the other plan's target",           'DENY',  'src/deep/ws_one.py' );
    $self->ok_cmd( 'git', 'worktree', 'remove', '--force', '.workspace/P41' );
    return 1;
}

sub test_plans_as_linked_worktree
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'branch', '-q', 'plans-wt' );
    File::Path::remove_tree('.plans');
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', '.plans', 'plans-wt' );
    dev_plan( 'p84.md', 'P-84', 'src/feature.py' );
    $self->in_dir(
        '.plans',
        sub {
            decision( $self, 'inside .plans: a relative planning write', 'ALLOW', 'current/notes.md' );
            decision( $self, 'inside .plans: ISSUES.md',                 'ALLOW', 'ISSUES.md' );
        }
    );
    decision( $self, 'primary: code outside the plan is still denied', 'DENY', 'src/other.py' );
    return 1;
}

sub test_pause_blocks_code_writes
{
    my ($self) = @_;
    plan( 'p_pause.md', <<'EOF' );
* **Plan ID:** P-50
* **Status:** ⚡ In Development
### 📂 Target Files (Modifications & Additions)
- [ ] `src/paused_target.py` -> target file
### 🛑 Out of Bounds (Do Not Touch)
EOF
    verb_ok( $self, 'active', 'P-50' );
    decision( $self, 'before pause: the target', 'ALLOW', 'src/paused_target.py' );
    verb_ok( $self, 'pause', 'hold', 'reason', 'away on vacation' );
    decisions(
        $self,
        [ 'paused: the target',               'DENY',  'src/paused_target.py', 'circuit_breaker' ],
        [ 'paused: an untracked file',        'DENY',  'src/random.py' ],
        [ 'paused: README.md',                'DENY',  'README.md' ],
        [ 'paused: ISSUES.md',                'ALLOW', '.plans/ISSUES.md' ],
        [ 'paused: the road map',             'ALLOW', '.plans/issues_road_map.md' ],
        [ 'paused: pickup',                   'ALLOW', '.plans/pickup.md' ],
        [ 'paused: a pickup file',            'ALLOW', '.plans/pickup/note.md' ],
        [ 'paused: a current plan',           'ALLOW', '.plans/current/P99.md' ],
        [ 'paused: done/',                    'DENY',  '.plans/done/000-archive-ledger.md' ],
        [ 'paused: aborted/',                 'DENY',  '.plans/aborted/P99.md' ],
        [ 'paused: agent rules',              'DENY',  '.agents/AGENTS.md' ],
        [ 'paused: the codemap',              'DENY',  '.agents/CODEMAP.md' ],
        [ 'paused: an external scratch file', 'ALLOW', '/tmp/scratch.txt' ],
    );
    verb_ok( $self, 'pause', 'resume' );
    decision( $self, 'after resume: the target', 'ALLOW', 'src/paused_target.py' );
    return 1;
}

# Usage     : link_to($name, $file)
# Purpose   : A symbolic link; what it names may not exist.
# Returns   : 1; dies when it cannot be made.
sub link_to { my ( $name, $file ) = @_; symlink( $file, $name ) or die "cannot link $name: $!\n"; return 1; }

sub test_links_decide_by_real_file
{
    my ($self) = @_;
    # An existing folder outside every allowlist entry; nothing is written there.
    my $outside = '/usr/share';
    plan( 'p.md', radius_body( [],
        [ map { [ $_, 'target' ] } qw(src/a.py src/link_out.py src/link_oob.py src/link_dangling.py src/out/ src/loop.py src/link_ssh.py) ],
        [ [ 'src/secret.py', 'excluded' ] ] ) );
    link_to( 'src/link_target.py',   'a.py' );
    link_to( 'src/link_oob.py',      'secret.py' );
    link_to( 'src/link_plain.py',    'other.py' );
    link_to( 'src/link_out.py',      "$outside/file.py" );
    link_to( 'src/link_dangling.py', '/var/data/none/file.py' );
    link_to( 'src/out',              $outside );
    link_to( 'src/loop.py',          'loop.py' );
    link_to( 'src/link_ssh.py',      "$ENV{HOME}/.ssh/authorized_keys" );
    link_to( 'src/link_tmp.py',      '/tmp/scratchpad_aapp_test.py' );
    File::Path::make_path( 'docs', '.agents/skills/aapp-done', '.claude' );
    link_to( 'docs/page.md',   '../src/secret.py' );
    link_to( '.claude/skills', '../.agents/skills' );
    decisions(
        $self,
        [ 'a link to a target',                       'ALLOW', 'src/link_target.py', 'target' ],
        [ 'a link to an Out of Bounds file',          'DENY',  'src/link_oob.py', 'out_of_bounds' ],
        [ 'a link to an undeclared file',             'DENY',  'src/link_plain.py', 'out_of_bounds' ],
        [ 'a shared doc linked to Out of Bounds',     'DENY',  'docs/page.md', 'out_of_bounds' ],
        [ 'a target linked outside',                  'DENY',  'src/link_out.py', 'out_of_bounds' ],
        [ 'a target linked to a missing file outside', 'DENY', 'src/link_dangling.py', 'out_of_bounds' ],
        [ 'a file in a target folder linked outside', 'DENY',  'src/out/new/file.py', 'out_of_bounds' ],
        [ 'a link into an allowlisted folder',        'ALLOW', 'src/link_tmp.py', 'external_allow' ],
        [ 'a link to a credentials file',             'DENY',  'src/link_ssh.py', 'hard_deny' ],
        [ 'a loop',                                   'DENY',  'src/loop.py', 'out_of_bounds' ],
        [ 'a governance skill bridged by a link',     'DENY',  '.claude/skills/aapp-done/SKILL.md', 'self_protection' ],
    );
    my $r = guard_call( $self, 'src/link_out.py' );
    $self->true_or_die( index( $r->{err}, "File 'src/link_out.py' (a link to '$outside/file.py') is outside repository" ) >= 0, 'the denial names both paths', $r->{err} );
    $r = guard_call( $self, 'src/other.py' );
    $self->true_or_die( index( $r->{err}, 'a link to' ) < 0, 'a plain path is named alone', $r->{err} );
    return 1;
}

sub test_linked_roots_still_match
{
    my ($self) = @_;
    simple_plan();
    my $repo = Cwd::realpath( Cwd::getcwd() );
    my $via  = "$self->{scratch}/repo-link";
    link_to( $via, $repo );
    decisions(
        $self,
        [ 'through a linked root: a target',         'ALLOW', "$via/src/a.py", 'target' ],
        [ 'through a linked root: Out of Bounds',    'DENY',  "$via/src/secret.py", 'out_of_bounds' ],
        [ 'through a linked root: a plan',           'ALLOW', "$via/.plans/current/new.md" ],
        [ 'through a linked root: a hook',           'DENY',  "$via/.githooks/pre-commit", 'self_protection' ],
        [ 'a folder not on the allowlist yet',       'DENY',  '/var/data/allowed/note.md', 'out_of_bounds' ],
    );
    my $allowed = "$self->{scratch}/allow-link";
    link_to( $allowed, '/var/data/allowed' );
    $self->ok_cmd( 'git', 'config', '--add', 'aapp.allowPath', $allowed );
    decisions(
        $self,
        [ 'an allowPath link, by its own name',      'ALLOW', "$allowed/note.md", 'external_allow' ],
        [ 'an allowPath link, by the folder it names', 'ALLOW', '/var/data/allowed/note.md', 'external_allow' ],
    );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
