package AAPP::Runner::Init;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd            ();
use File::Basename ();
use File::Copy     ();
use File::Path     ();
use AAPP::Adoption ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_TEMPLATE_SYNC DEFAULT_AI_ATTRIBUTION DEFAULT_AI_CREDITS
    DEFAULT_REMOTE DEFAULT_SYNC_WORKTREES DEFAULT_PULL_STRATEGY DEFAULT_SYNC_STRATEGY DEFAULT_CHANGELOG_MODE
    DEFAULT_COMMIT_MODE DEFAULT_ISSUE_FIX_WAIT DEFAULT_MAX_EMERGENCY_HOTFIXES DEFAULT_PLAN_WORKTREES
    DEFAULT_PLAN_BRANCH DEFAULT_PLAN_WORKTREE DEFAULT_INTEGRATE DEFAULT_INTEGRATE_TARGET DEFAULT_INTEGRATE_CLEANUP
    DEFAULT_QUARANTINE_IGNORED DEFAULT_FIRST_PLAN_ID DEFAULT_DEV_BRANCHES DEFAULT_UPSTREAM_URL);
use AAPP::JSON  ();
use AAPP::Paths ();

# The template sync modes (P-25); anything else reads as the default.
our @SYNC_MODES = qw(safe strict manual);

# Entries the code branch's .gitignore gets: the kit's worktrees and the Claude bridge.
our @IGNORED = ( '.plans/', '.agents/', '.githooks/', '.claude/' );

# The hook engines copied byte for byte from templates/ into .githooks/ (source => installed name).
our @ENGINES = (
    [ 'aapp-pre-commit',       'aapp-pre-commit' ],
    [ 'blast-radius-guard.sh', 'blast-radius-guard' ],
    [ 'aapp-commit-msg',       'aapp-commit-msg' ],
    [ 'aapp-post-commit',      'aapp-post-commit' ],
    [ 'aapp-post-rewrite',     'aapp-post-rewrite' ],
);

# The hook wrappers git calls, the engine each runs, the line wiring it into a project's own hook,
# and whether a hook that is not a shell script is reported (P-34, P-54).
our @WRAPPERS = (
    { name => 'pre-commit',   engine => 'aapp-pre-commit',   args => '',       fail => ' || exit 1', notice => 1, label => 'AAPP Blast Radius Engine' },
    { name => 'commit-msg',   engine => 'aapp-commit-msg',   args => ' "$@"',  fail => ' || exit 1', notice => 1, label => 'AAPP Commit-Msg Engine' },
    { name => 'post-commit',  engine => 'aapp-post-commit',  args => ' "$@"',  fail => '',           notice => 0, label => 'AAPP Post-Commit Engine' },
    { name => 'post-rewrite', engine => 'aapp-post-rewrite', args => ' "$@"',  fail => '',           notice => 0, label => 'AAPP Post-Rewrite Engine (stdin: the old/new SHA pairs)' },
);

# A wrapper the kit wrote carries this line (DEV-1): it is refreshed from its template.
our $KIT_WRAPPER_RE = qr/^# Git .+ Hook \(Project Master Entrypoint\)$/m;

# The line of templates/pre-commit after which a project adds its own checks; they are kept.
our $PROJECT_CHECKS_RE = qr/^# 2\. Project-Specific Checks\b.*$/m;

# The path a hook wiring line resolves the primary checkout's .githooks by.
our $HOOK_DIR_SH = '"$(cd "$(git rev-parse --git-common-dir 2>/dev/null || echo .git)/.." && pwd)/.githooks';

# The protocol block markers of a managed document.
our $BLOCK_START_RE = qr/^[ \t]*<!-- AAPP-PROTOCOL:START/m;
our $BLOCK_END_RE   = qr/^[ \t]*<!-- AAPP-PROTOCOL:END -->/m;

# Skills init no longer ships; removed on every sync.
our @RETIRED_SKILLS = qw(aapp-freeze-start aapp-active);

# The blast radius guard as Claude Code calls it, and the tools it guards.
our $GUARD_COMMAND = '${CLAUDE_PROJECT_DIR}/.githooks/blast-radius-guard';
our $GUARD_MATCHER = 'Write|Edit|MultiEdit|NotebookEdit';

# Usage     : AAPP::Runner::Init->run()
# Purpose   : 'aapp init': mounts the plans, agents and githooks worktrees on their orphan branches,
#             syncs their templates (P-25 tiers), installs the hook engines and wrappers, wires
#             core.hooksPath, seeds the repository settings that are absent, the root anchors, the
#             Claude settings and skills, and the adoption checklist, then prints the summary.
# Returns   : RETURN_OK; RETURN_FAIL when refused or a step fails.
sub run
{
    my ( $class, @args ) = @_;
    if (@args) {
        print "❌ Error: Unknown option '$args[0]'.\nUsage: aapp init\n";
        return RETURN_FAIL;
    }
    my $c = _context() // return RETURN_FAIL;
    chdir( $c->{root} ) or return _fail("Cannot enter $c->{root}: $!");
    print "🚀 Initializing / Syncing Asymmetric Agent Planning Protocol (AAPP v$c->{version})...\n📍 Repository root: $c->{root}\n";
    _ignore_kit_folders();
    _plans_phase($c)    or return RETURN_FAIL;
    _agents_phase($c)   or return RETURN_FAIL;
    _githooks_phase($c) or return RETURN_FAIL;
    _wire_hooks_path($c);
    foreach my $wt (qw(.plans .agents)) {
        symlink( '../.githooks', "$wt/.githooks" ) if -d $wt && !-e "$wt/.githooks" && !-l "$wt/.githooks";
    }
    _seed_settings($c);
    _sync_tier3( "$c->{templates}/architecture.md", 'ARCHITECTURE.md', '🏛️  Created starter ARCHITECTURE.md at project root.' );
    _sync_tier3( "$c->{templates}/changelog.md",    'CHANGELOG.md',    '📜 Created starter CHANGELOG.md at project root.' );
    _sync_claude_settings($c) or return RETURN_FAIL if -f '.githooks/blast-radius-guard';
    _sync_skills($c);
    _commit_worktree( '.agents', 'chore: sync universal skills and claude configuration' ) if -e '.agents/.git';
    AAPP::Adoption::sync_adoption_checklist( $c->{root}, "$c->{root}/.plans" );
    _report($c);
    return RETURN_OK;
}

# Usage     : my $c = _context()
# Purpose   : The repository and kit paths init works with, after the checks that refuse: an
#             uninstalled kit initializing another repository, a linked worktree, a detached HEAD.
# Returns   : Hash ref (root, base, templates, lib, version, branch), or undef after an error line.
sub _context
{
    my $root = $ENV{REPO_ROOT};
    if ( !defined $root || $root eq '' ) {
        my ( $ok, $top ) = AAPP::Paths::git_capture( 'rev-parse', '--show-toplevel' );
        chomp $top;
        $root = $ok ? $top : '';
    }
    my $base = $ENV{AAPP_BASE} // AAPP::Paths::kit_dir() // '';
    my $phys_base = Cwd::realpath($base);
    my $phys_root = Cwd::realpath($root);
    if ( !defined $phys_base ) {
        print STDERR "❌ Error: Could not resolve physical path for AAPP_BASE: $base\n";
        return;
    }
    if ( !defined $phys_root ) {
        print STDERR "❌ Error: Could not resolve physical path for REPO_ROOT: $root\n";
        return;
    }
    if ( ( $ENV{AAPP_RUNTIME} // '' ) ne 'installed' && $phys_base ne $phys_root ) {
        print STDERR "❌ Error: AAPP must be installed globally before initializing projects.\n   Run: ./aapp install\n";
        return;
    }
    my ( undef, $git_dir ) = AAPP::Paths::git_capture( '-C', $root, 'rev-parse', '--absolute-git-dir' );
    my ( undef, $common )  = AAPP::Paths::git_capture( '-C', $root, 'rev-parse', '--path-format=absolute', '--git-common-dir' );
    chomp( $git_dir, $common );
    if ( $git_dir ne '' && $common ne '' && Cwd::realpath($git_dir) ne Cwd::realpath($common) ) {
        print "❌ Error: '$root' is a linked worktree, not the main working tree.\n   Run this script from the main working tree root.\n";
        return;
    }
    my ( undef, $branch ) = AAPP::Paths::git_capture( '-C', $root, 'branch', '--show-current' );
    chomp $branch;
    if ( $branch eq '' ) {
        print "❌ Error: HEAD is detached. Check out a branch before initializing AAPP.\n";
        return;
    }
    return {
        root      => $root,
        base      => $base,
        templates => $ENV{AAPP_TEMPLATES} // "$base/templates",
        lib       => $ENV{AAPP_LIB} // "$base/lib",
        version   => $ENV{AAPP_VERSION} // '',
        branch    => $branch,
        notice    => 0,
        non_shell => 0,
    };
}

# Usage     : my $ok = _fail($text)
# Purpose   : Prints an error line.
# Returns   : 0
sub _fail
{
    my ($text) = @_;
    print STDERR "❌ [Init Error] $text\n";
    return 0;
}

# ------------------------------------------------------------------------------
# Files
# ------------------------------------------------------------------------------

# Usage     : my $text = read_file($file)
# Purpose   : A file's text as UTF-8.
# Returns   : The text, or undef when it cannot be read.
sub read_file
{
    my ($file) = @_;
    open( my $fh, '<:encoding(UTF-8)', $file ) or return;
    local $/;
    my $text = <$fh>;
    close($fh);
    return $text // '';
}

# Usage     : my $ok = write_file($file, $text [, $append])
# Purpose   : Writes (or appends) UTF-8 text; says so on stderr when it cannot.
# Returns   : 1 or 0.
sub write_file
{
    my ( $file, $text, $append ) = @_;
    my $fh;
    if ( !open( $fh, $append ? '>>:encoding(UTF-8)' : '>:encoding(UTF-8)', $file ) || !print( {$fh} $text ) || !close($fh) ) {
        print STDERR "❌ Cannot write $file: $!\n";
        return 0;
    }
    return 1;
}

# Usage     : my $same = _same($a, $b)
# Purpose   : Tells whether two files hold the same bytes.
# Returns   : 1 or 0.
sub _same
{
    my ( $a, $b ) = @_;
    require File::Compare;
    return File::Compare::compare( $a, $b ) == 0 ? 1 : 0;
}

# Usage     : my $ok = _copy($src, $dest [, $mode])
# Purpose   : Copies a file, setting its mode when given; says so on stderr when it cannot.
# Returns   : 1 or 0.
sub _copy
{
    my ( $src, $dest, $mode ) = @_;
    if ( !File::Copy::copy( $src, $dest ) || ( defined $mode && !chmod( $mode, $dest ) ) ) {
        print STDERR "❌ [Init Error] Cannot copy $src to $dest: $!\n";
        return 0;
    }
    return 1;
}

# Usage     : _append_line($file, $line)
# Purpose   : Appends a line, first ending the file's last line when it lacks a newline.
# Returns   : 1 or 0.
sub _append_line
{
    my ( $file, $line ) = @_;
    my $text = -f $file ? read_file($file) // '' : '';
    my $sep  = ( $text ne '' && $text !~ /\n\z/ ) ? "\n" : '';
    return write_file( $file, "$sep$line\n", 1 );
}

# Usage     : _ignore_kit_folders()
# Purpose   : Adds the kit's folders to the code branch's .gitignore, each once.
# Returns   : 1
sub _ignore_kit_folders
{
    foreach my $entry (@IGNORED) {
        my $text = -f '.gitignore' ? read_file('.gitignore') // '' : '';
        next if $text =~ /^\Q$entry\E$/m;
        _append_line( '.gitignore', $entry );
        print "📝 Added '$entry' to .gitignore on active code branch.\n";
    }
    return 1;
}

# Usage     : my $ok = _ensure_ignore_lines($file, [$comment, $line], ...)
# Purpose   : Adds each line missing from an ignore file, under its comment.
# Returns   : 1
sub _ensure_ignore_lines
{
    my ( $file, @pairs ) = @_;
    foreach my $pair (@pairs) {
        my ( $comment, $line ) = @{$pair};
        my $text = read_file($file) // '';
        next if $text =~ /^\Q$line\E$/m;
        write_file( $file, "\n# $comment\n$line\n", 1 );
    }
    return 1;
}

# ------------------------------------------------------------------------------
# Worktrees
# ------------------------------------------------------------------------------

# Usage     : my $ok = mount_worktree($branch, $dir)
# Purpose   : Mounts the kit branch at its folder: the local branch, else the remote's (tracked), else
#             a new orphan branch. A plain folder in its place is refused.
# Returns   : 1, or 0 after an error line.
sub mount_worktree
{
    my ( $branch, $dir ) = @_;
    if ( -d $dir && -e "$dir/.git" ) {
        print "ℹ️  Worktree '$dir' already mounted.\n";
        return 1;
    }
    if ( -d $dir ) {
        print "❌ Error: '$dir' exists as a normal directory, not an AAPP worktree.\n   Move or remove '$dir' before running aapp init.\n";
        return 0;
    }
    my @add;
    if ( ( AAPP::Paths::git_capture( 'show-ref', '--quiet', "refs/heads/$branch" ) )[0] ) {
        print "ℹ️  Local branch '$branch' exists. Mounting worktree at '$dir'...\n";
        @add = ( $dir, $branch );
    } elsif ( ( AAPP::Paths::git_capture( 'show-ref', '--quiet', "refs/remotes/origin/$branch" ) )[0] ) {
        print "🌐 Remote branch 'origin/$branch' detected. Mounting and tracking at '$dir'...\n";
        @add = ( '--track', '-b', $branch, $dir, "origin/$branch" );
    } else {
        print "📦 Creating isolated '$branch' orphan branch...\n";
        if ( _git_has_orphan_worktrees() ) {
            @add = ( '--orphan', '-b', $branch, $dir );
        } else {
            my ( undef, $tree ) = AAPP::Paths::git_capture( 'hash-object', '-t', 'tree', '/dev/null' );
            chomp $tree;
            my ( $ok, $commit ) = AAPP::Paths::git_capture( 'commit-tree', $tree, '-m', "chore: initialize orphan $branch branch" );
            chomp $commit;
            if ( !$ok || !( AAPP::Paths::git_capture( 'branch', $branch, $commit ) )[0] ) {
                return _fail("Cannot create the orphan branch '$branch'.");
            }
            @add = ( $dir, $branch );
        }
    }
    if ( system( 'git', 'worktree', 'add', '--quiet', @add ) != 0 ) {
        return _fail("Cannot mount '$branch' at '$dir'.");
    }
    return 1;
}

# Usage     : if ( _git_has_orphan_worktrees() ) { ... }
# Purpose   : Tells whether this git's 'worktree add' takes --orphan (git 2.42 and later).
# Returns   : 1 or 0.
sub _git_has_orphan_worktrees
{
    my $help = `git worktree add -h 2>&1` // '';
    return index( $help, '--orphan' ) >= 0 ? 1 : 0;
}

# Usage     : _commit_worktree($dir, $message)
# Purpose   : Commits everything in a kit worktree when anything changed (or it has no commit yet),
#             without the hooks; says so when the commit fails.
# Returns   : 1
sub _commit_worktree
{
    my ( $dir, $message ) = @_;
    AAPP::Paths::git_capture( '-C', $dir, 'add', '.' );
    my $has_head = ( AAPP::Paths::git_capture( '-C', $dir, 'rev-parse', '--verify', 'HEAD' ) )[0];
    my $changed  = !$has_head || system( 'git', '-C', $dir, 'diff-index', '--quiet', 'HEAD', '--' ) != 0;
    return 1 if !$changed;
    if ( !( AAPP::Paths::git_capture( '-C', $dir, 'commit', '-m', $message, '--no-verify', '--quiet' ) )[0] ) {
        print STDERR "⚠️  [Init] Could not commit '$dir' ($message); commit it by hand.\n";
    }
    return 1;
}

# ------------------------------------------------------------------------------
# Template sync (P-25): tier 1 templates, tier 2 hybrids, tier 3 project data
# ------------------------------------------------------------------------------

# Usage     : my $mode = sync_mode()
# Purpose   : aapp.templateSync: safe, strict or manual; anything else is the default.
# Returns   : The mode.
sub sync_mode
{
    my ( $ok, $mode ) = AAPP::Paths::git_capture( 'config', '--get', 'aapp.templateSync' );
    chomp $mode;
    return ( $ok && grep { $_ eq $mode } @SYNC_MODES ) ? $mode : DEFAULT_TEMPLATE_SYNC;
}

# Usage     : my ($start, $end) = block_marks($text)
# Purpose   : Whether a text holds a protocol block's START and END markers.
# Returns   : (1|0, 1|0).
sub block_marks
{
    my ($text) = @_;
    return ( ( $text =~ $BLOCK_START_RE ? 1 : 0 ), ( $text =~ $BLOCK_END_RE ? 1 : 0 ) );
}

# Usage     : my $block = protocol_block($template_text, $version)
# Purpose   : A template's protocol block, its START marker stamped with the kit's version.
# Returns   : The block's lines joined by newlines (no trailing newline), or '' when there is none.
sub protocol_block
{
    my ( $text, $version ) = @_;
    my ( $in, @out ) = (0);
    foreach my $line ( split( /\n/, $text ) ) {
        if ( $line =~ /$BLOCK_START_RE/ ) {
            $in = 1;
            push @out, "<!-- AAPP-PROTOCOL:START v$version -->";
            next;
        }
        if ( $line =~ /$BLOCK_END_RE/ ) {
            push @out, '<!-- AAPP-PROTOCOL:END -->' if $in;
            $in = 0;
            next;
        }
        push @out, $line if $in;
    }
    return join( "\n", @out );
}

# Usage     : sync_block($src, $dest, $message, $version)
# Purpose   : Puts the template's protocol block into a document: replaces its block, or appends one
#             to a document without markers; an unclosed START marker leaves the file as it is.
# Returns   : 1
sub sync_block
{
    my ( $src, $dest, $message, $version ) = @_;
    return 1 if !-f $src || !-f $dest || _same( $src, $dest );
    my $block = protocol_block( read_file($src) // '', $version );
    return 1 if $block eq '';
    my $text = read_file($dest) // return 1;
    my ( $start, $end ) = block_marks($text);
    if ( $start && $end ) {
        my ( $in, @out ) = (0);
        foreach my $line ( split( /\n/, $text, -1 ) ) {
            if ( $line =~ /$BLOCK_START_RE/ ) { $in = 1; push @out, $block; next; }
            if ( $line =~ /$BLOCK_END_RE/ )   { $in = 0; next; }
            push @out, $line if !$in;
        }
        write_file( $dest, join( "\n", @out ) );
        print "$message\n" if defined $message && $message ne '';
    } elsif ($start) {
        print "⚠️  Warning: Found unclosed <!-- AAPP-PROTOCOL:START --> marker without matching END marker in $dest.\n";
        print "   Skipping protocol block replacement to prevent data loss. Please repair markers manually.\n";
    } else {
        my $sep = ( $text ne '' && $text !~ /\n\z/ ) ? "\n" : '';
        write_file( $dest, "$sep\n$block\n\n", 1 );
        print "➕ Appended AAPP protocol block to existing $dest (custom rules/content preserved).\n";
    }
    return 1;
}

# Usage     : _sync_tier1($c, $src, $dest)
# Purpose   : A kit template (tier 1): copied when absent; in safe mode a diverged copy is kept and the
#             new template written beside it as .new, in strict mode overwritten, in manual mode kept;
#             a copy whose protocol block matches the template's markers gets its block updated.
# Returns   : 1
sub _sync_tier1
{
    my ( $c, $src, $dest ) = @_;
    return _seed( $src, $dest ) if !-f $dest;
    my $mode = sync_mode();
    return 1 if $mode eq 'manual' || _same( $src, $dest );
    my ( $ds, $de ) = block_marks( read_file($dest) // '' );
    my ( $ss, $se ) = block_marks( read_file($src)  // '' );
    if ( $ds && $de && $ss && $se ) {
        return sync_block( $src, $dest, "🔄 Updated protocol block in $dest to v$c->{version} (custom template sections preserved).", $c->{version} );
    }
    if ( $ds && !$de ) {
        print "⚠️  Warning: Found unclosed <!-- AAPP-PROTOCOL:START --> marker without matching END marker in $dest.\n";
        print "   Skipping protocol update to prevent data loss. Please repair markers manually.\n";
        return 1;
    }
    if ( $mode eq 'strict' ) {
        _copy( $src, $dest ) and print "🔄 [strict] Overwrote diverged template $dest with upstream template.\n";
    } else {
        _copy( $src, "$dest.new" ) and print "⚠️  Template drift in $dest: preserved existing file; wrote updated template to $dest.new.\n";
    }
    return 1;
}

# Usage     : _sync_tier2($c, $src, $dest)
# Purpose   : A hybrid document (tier 2): copied when absent, else its protocol block is synced; kept
#             as it is in manual mode.
# Returns   : 1
sub _sync_tier2
{
    my ( $c, $src, $dest ) = @_;
    return _seed( $src, $dest ) if !-f $dest;
    return 1 if sync_mode() eq 'manual';
    return sync_block( $src, $dest, "🔄 Updated AAPP protocol block in $dest to v$c->{version} (custom rules preserved).", $c->{version} );
}

# Usage     : _seed($src, $dest)
# Purpose   : Copies a template to an absent file and says so.
# Returns   : 1
sub _seed
{
    my ( $src, $dest ) = @_;
    _copy( $src, $dest ) and print "📄 Initialized $dest from template.\n" if -f $src;
    return 1;
}

# Usage     : _sync_tier3($src, $dest [, $message])
# Purpose   : Project data (tier 3): copied only when absent, never overwritten.
# Returns   : 1
sub _sync_tier3
{
    my ( $src, $dest, $message ) = @_;
    return 1 if -f $dest || !-f $src;
    _copy( $src, $dest ) and defined $message and $message ne '' and print "$message\n";
    return 1;
}

# ------------------------------------------------------------------------------
# Phases
# ------------------------------------------------------------------------------

# Usage     : my $ok = _plans_phase($c)
# Purpose   : The plans worktree: its folders, templates and data files, its .gitignore, one commit.
#             It seeds the plans queue (plans_road_map.md), no state matrix (perl-port-rfc.md §3).
# Returns   : 1, or 0 after an error line.
sub _plans_phase
{
    my ($c) = @_;
    my $t = $c->{templates};
    mount_worktree( 'plans', '.plans' ) or return 0;
    File::Path::make_path( map {".plans/$_"} qw(current release done aborted) );
    if ( -f 'ISSUES.md' && !-f '.plans/ISSUES.md' ) {
        rename( 'ISSUES.md', '.plans/ISSUES.md' ) and print "📦 Migrated legacy project-root ISSUES.md to .plans/ISSUES.md.\n";
    }
    _sync_tier2( $c, "$t/pickup.md", '.plans/pickup.md' );
    _sync_tier3( "$t/plans_road_map.md",  '.plans/plans_road_map.md' );
    _sync_tier3( "$t/issues_road_map.md", '.plans/issues_road_map.md' );
    _sync_tier1( $c, "$t/plan-template.md",     '.plans/plan-template.md' );
    _sync_tier1( $c, "$t/release_checklist.md", '.plans/release/release_checklist.md' );
    _sync_tier3( "$t/issues.md",               '.plans/ISSUES.md' );
    _sync_tier3( "$t/done-issues-archive.md",  '.plans/done/000-issues-archive.md' );
    _sync_tier3( "$t/000-archive-ledger.md",   '.plans/done/000-archive-ledger.md' );
    _sync_tier3( "$t/adoption.md",             '.plans/adoption.md' );
    if ( !-f '.plans/.gitignore' ) {
        write_file( '.plans/.gitignore', join( "\n",
                '# AAPP .plans Worktree Git Ignore', '# Air-gapped local reference store (transcripts, chat dumps, private notes)',
                'pickup/*', '!pickup/.gitkeep', '!pickup/.gitignore', '', '# Local worktree hook dispatcher symlink', '.githooks', '',
                '# Template drift buffers (safe sync)', '*.new', '', '# Adoption checklist (local setup guide)', 'adoption.md' ) . "\n" );
    } else {
        _ensure_ignore_lines( '.plans/.gitignore', [ 'Template drift buffers (safe sync)', '*.new' ],
            [ 'Local worktree hook dispatcher symlink', '.githooks' ], [ 'Adoption checklist (local setup guide)', 'adoption.md' ] );
    }
    if ( -f '.plans/ISSUES.md' && ( read_file('.plans/ISSUES.md') // '' ) !~ /\|[ \t]*(?:#|Issue ID)[ \t]*\|/ ) {
        print "ℹ️  Found existing custom .plans/ISSUES.md. Leaving untouched.\n   To adapt to the AAPP Flat Issue Ledger schema, see MANUAL.md and templates/issues.md.\n";
    }
    _commit_worktree( '.plans', 'chore: initialize planning state machine structures' );
    return 1;
}

# Usage     : my $ok = _agents_phase($c)
# Purpose   : The agents worktree: the rules, project context and codemap (root copies moved in), its
#             .gitignore, one commit.
# Returns   : 1, or 0 after an error line.
sub _agents_phase
{
    my ($c) = @_;
    my $t = $c->{templates};
    mount_worktree( 'agents', '.agents' ) or return 0;
    foreach my $doc (qw(AGENTS.md CODEMAP.md)) {
        next if !-f $doc || -f ".agents/$doc";
        rename( $doc, ".agents/$doc" ) and print "📦 Migrated legacy project-root $doc to .agents/$doc.\n";
    }
    _sync_tier2( $c, "$t/AGENTS.md", '.agents/AGENTS.md' );
    _sync_tier3( "$t/PROJECT.MD", '.agents/PROJECT.MD' );
    _sync_tier3( "$t/codemap.md", '.agents/CODEMAP.md' );
    if ( !-f '.agents/.gitignore' ) {
        write_file( '.agents/.gitignore', "# Local worktree hook dispatcher symlink\n.githooks\n" );
    } else {
        _ensure_ignore_lines( '.agents/.gitignore', [ 'Local worktree hook dispatcher symlink', '.githooks' ] );
    }
    _commit_worktree( '.agents', 'chore: sync agent behavioral rules and project context' );
    return 1;
}

# Usage     : my $ok = _githooks_phase($c)
# Purpose   : The githooks worktree: the hook engines copied from the kit (a kit missing one fails,
#             naming the OS), the wrappers git calls installed, refreshed or wired, one commit. No
#             library is copied: the engines load the installed kit's Perl modules (P-116).
# Returns   : 1, or 0 after an error line.
sub _githooks_phase
{
    my ($c) = @_;
    mount_worktree( 'githooks', '.githooks' ) or return 0;
    foreach my $pair (@ENGINES) {
        my ( $src, $name ) = ( "$c->{templates}/$pair->[0]", ".githooks/$pair->[1]" );
        if ( !-f $src || !-r $src ) {
            print STDERR "❌ [Init Error] Hook engine missing or unreadable: $src\n";
            print STDERR "   Detected OS : " . AAPP::Paths::aapp_os() . "\n";
            print STDERR "   The hooks cannot run without it. Reinstall the kit:\n";
            print STDERR "     git clone " . DEFAULT_UPSTREAM_URL . " && ./aapp-kit/aapp install\n";
            return 0;
        }
        _copy( $src, $name, 0755 ) or return 0;
    }
    foreach my $w (@WRAPPERS) {
        _install_wrapper( $c, $w ) or return 0;
    }
    _commit_worktree( '.githooks', 'chore: sync version-controlled git hooks' );
    return 1;
}

# Usage     : my $ok = _install_wrapper($c, $wrapper)
# Purpose   : One hook wrapper: copied when absent; a kit-made one (DEV-1) refreshed from its template,
#             the project's checks below the pre-commit checks line kept; a project's own shell hook
#             that does not run the engine gets the wiring line; another hook is reported.
# Returns   : 1, or 0 after an error line.
sub _install_wrapper
{
    my ( $c, $w ) = @_;
    my $src  = "$c->{templates}/$w->{name}";
    my $dest = ".githooks/$w->{name}";
    return 1 if !-f $src;
    return _copy( $src, $dest, 0755 ) if !-f $dest;
    my $text = read_file($dest) // return _fail("Cannot read $dest.");
    if ( $text =~ $KIT_WRAPPER_RE ) {
        my $new = refreshed_wrapper( read_file($src) // '', $text );
        return 1 if $new eq $text;
        write_file( $dest, $new ) or return 0;
        chmod( 0755, $dest );
        print "🔄 Refreshed .githooks/$w->{name} from the kit's template.\n";
        return 1;
    }
    return 1 if index( $text, $w->{engine} ) >= 0;
    if ( $text =~ /\A#!.*sh/ ) {
        _append_line( $dest, '' );
        write_file( $dest, "# Wire $w->{label}\n$HOOK_DIR_SH/$w->{engine}\"$w->{args}$w->{fail}\n", 1 ) or return 0;
        chmod( 0755, $dest );
        print "🛡️  Wired .githooks/$w->{engine} into existing .githooks/$w->{name}.\n";
    } elsif ( $w->{notice} ) {
        $c->{non_shell} = 1;
    }
    return 1;
}

# Usage     : my $text = refreshed_wrapper($template_text, $old_text)
# Purpose   : The template, with what a project added below its own project-checks line kept.
# Returns   : The new wrapper text.
sub refreshed_wrapper
{
    my ( $template, $old ) = @_;
    return $template if $template !~ $PROJECT_CHECKS_RE || $old !~ $PROJECT_CHECKS_RE;
    my ($head)  = $template =~ /\A(.*?$PROJECT_CHECKS_RE\n?)/s;
    my ($own)   = $old =~ /$PROJECT_CHECKS_RE\n?(.*)\z/s;
    my ($stock) = $template =~ /$PROJECT_CHECKS_RE\n?(.*)\z/s;
    return $head . ( ( $own // '' ) =~ /\S/ ? $own : $stock // '' );
}

# Usage     : _wire_hooks_path($c)
# Purpose   : Sets core.hooksPath to .githooks when unset and no native pre-commit runs; a foreign
#             hooks path or native hook is left alone and reported at the end.
# Returns   : 1
sub _wire_hooks_path
{
    my ($c) = @_;
    my ( undef, $path ) = AAPP::Paths::git_capture( 'config', '--get', 'core.hooksPath' );
    chomp $path;
    $c->{hooks_path} = $path;
    if ( $path eq '' && !-x '.git/hooks/pre-commit' ) {
        AAPP::Paths::git_capture( 'config', 'core.hooksPath', '.githooks' );
        $c->{notice} = 1 if $c->{non_shell};
    } elsif ( $path eq '.githooks' ) {
        $c->{notice} = 1 if $c->{non_shell};
    } else {
        $c->{notice} = 1;
    }
    return 1;
}

# ------------------------------------------------------------------------------
# Settings
# ------------------------------------------------------------------------------

# Usage     : my $value = _git_config($key)
# Purpose   : A git setting as git reads it (any level).
# Returns   : The value, or undef when unset.
sub _git_config
{
    my ($key) = @_;
    my ( $ok, $value ) = AAPP::Paths::git_capture( 'config', '--get', $key );
    chomp $value;
    return $ok ? $value : undef;
}

# Usage     : _seed_settings($c)
# Purpose   : Seeds each repository setting that is absent (an existing value is never changed),
#             /.workspace in info/exclude, the changelog union merge line, and the plan counter.
# Returns   : 1
sub _seed_settings
{
    my ($c) = @_;
    my ( undef, $remotes ) = AAPP::Paths::git_capture( 'remote' );
    my ($first_remote) = grep { $_ ne '' } split( /\n/, $remotes // '' );
    my $registry = '.agents/skills/aapp-hooks/registry.tsv';
    my $on_sync  = -f $registry && ( read_file($registry) // '' ) =~ /^[ \t]*on-sync(?:[ \t]|$)/m;
    my @seeds = (
        [ 'aapp.aiAttribution',       DEFAULT_AI_ATTRIBUTION ],
        [ 'aapp.aiCredits',           DEFAULT_AI_CREDITS ],
        [ 'aapp.remote',              $first_remote // DEFAULT_REMOTE ],
        [ 'aapp.syncWorktrees',       DEFAULT_SYNC_WORKTREES ],
        [ 'aapp.pullStrategy',        DEFAULT_PULL_STRATEGY ],
        [ 'aapp.syncStrategy',        $on_sync ? 'hook' : DEFAULT_SYNC_STRATEGY ],
        [ 'aapp.changelogMode',       DEFAULT_CHANGELOG_MODE ],
        [ 'aapp.commitMode',          DEFAULT_COMMIT_MODE ],
        [ 'aapp.issueFixWait',        DEFAULT_ISSUE_FIX_WAIT ],
        [ 'aapp.maxEmergencyHotfixes', DEFAULT_MAX_EMERGENCY_HOTFIXES ],
        [ 'aapp.planWorktrees',       DEFAULT_PLAN_WORKTREES ],
        [ 'aapp.planBranch',          DEFAULT_PLAN_BRANCH ],
        [ 'aapp.planWorktreePath',    DEFAULT_PLAN_WORKTREE ],
        [ 'aapp.integrate',           DEFAULT_INTEGRATE ],
        [ 'aapp.integrateTarget',     DEFAULT_INTEGRATE_TARGET ],
        [ 'aapp.integrateCleanup',    DEFAULT_INTEGRATE_CLEANUP ],
        [ 'aapp.quarantineIgnored',   DEFAULT_QUARANTINE_IGNORED ],
    );
    foreach my $seed (@seeds) {
        my ( $key, $value ) = @{$seed};
        next if defined _git_config($key) && _git_config($key) ne '';
        AAPP::Paths::git_capture( 'config', $key, $value );
    }
    my ( undef, $exclude ) = AAPP::Paths::git_capture( 'rev-parse', '--git-path', 'info/exclude' );
    chomp $exclude;
    if ( $exclude ne '' && -d File::Basename::dirname($exclude) && ( read_file($exclude) // '' ) !~ m{^/\.workspace$}m ) {
        _append_line( $exclude, '/.workspace' );
    }
    if ( !-f '.gitattributes' || ( read_file('.gitattributes') // '' ) !~ /^CHANGELOG\.md merge=union$/m ) {
        _append_line( '.gitattributes', 'CHANGELOG.md merge=union' );
        print "ℹ️  Added 'CHANGELOG.md merge=union' to .gitattributes (keeps both sides of changelog merges).\n";
    }
    my $plan_id = _git_config('aapp.planId') // '';
    AAPP::Paths::git_capture( 'config', 'aapp.planId', seed_plan_id('.plans') ) if $plan_id !~ /^[0-9]+$/;
    return 1;
}

# Usage     : my $n = seed_plan_id($plans_dir)
# Purpose   : The next free plan number: one past the highest in the plan files of current/, done/,
#             aborted/ and the release bundles, and in the archive ledgers (which keep the ids of
#             pruned files); DEFAULT_FIRST_PLAN_ID for a project with none.
# Returns   : The number.
sub seed_plan_id
{
    my ($plans) = @_;
    my $max   = DEFAULT_FIRST_PLAN_ID - 1;
    my @files = map { glob("\Q$plans\E/$_/[Pp][0-9]*.md") } qw(current done aborted);
    push @files, glob("\Q$plans\E/release/*/plans/[Pp][0-9]*.md");
    foreach my $file (@files) {
        my ($n) = File::Basename::basename($file) =~ /^[Pp]([0-9]+)/;
        $max = $n + 0 if defined $n && $n > $max;
    }
    foreach my $ledger ( grep {-f} ( "$plans/done/000-archive-ledger.md", glob("\Q$plans\E/release/*/000-archive-ledger.md") ) ) {
        foreach my $line ( split( /\n/, read_file($ledger) // '' ) ) {
            my ($n) = $line =~ /`P-([0-9]+)/;
            $max = $n + 0 if defined $n && $n > $max;
        }
    }
    return $max + 1;
}

# ------------------------------------------------------------------------------
# Claude settings and skills
# ------------------------------------------------------------------------------

# Usage     : my $ok = _sync_claude_settings($c)
# Purpose   : Keeps the Claude settings in .agents/claude/settings.json, bridged by a link from
#             .claude/settings.json: a real bridge file is moved or merged in (backup .bak), the
#             template seeds an absent file, the guard hook is merged in, the bridge leaves git's
#             index, and the link is made (a copy where links do not work).
# Returns   : 1, or 0 after an error line.
sub _sync_claude_settings
{
    my ($c) = @_;
    my $canon  = '.agents/claude/settings.json';
    my $bridge = '.claude/settings.json';
    File::Path::make_path( '.agents/claude', '.claude' );
    if ( -f $bridge && !-l $bridge ) {
        if ( !-f $canon ) {
            rename( $bridge, $canon ) or return _fail("Cannot move $bridge to $canon: $!");
        } elsif ( !_same( $bridge, $canon ) ) {
            _copy( $bridge, "$canon.bak" ) or return 0;
            print "ℹ️  Merging diverged .claude/settings.json into canonical (backup: $canon.bak).\n";
            merge_guard( $canon, $bridge ) or return 0;
            unlink($bridge);
        } else {
            unlink($bridge);
        }
    }
    if ( !-f $canon ) {
        if ( -f "$c->{templates}/claude/settings.json" ) {
            _copy( "$c->{templates}/claude/settings.json", $canon ) or return 0;
        } else {
            write_file( $canon, AAPP::JSON::pretty( AAPP::JSON::encode( _guard_settings() ) ) ) or return 0;
        }
        print "🛡️  Wrote $canon (bridged to $bridge) - writes outside the Blast Radius are now refused.\n";
    }
    merge_guard($canon) or return 0;
    if ( ( AAPP::Paths::git_capture( 'ls-files', '--error-unmatch', $bridge ) )[0] ) {
        AAPP::Paths::git_capture( 'rm', '--cached', $bridge );
        print "ℹ️  Untracked $bridge from git index (migrated to $canon; ignored via .gitignore).\n";
    }
    unlink($bridge) if -e $bridge || -l $bridge;
    symlink( "../$canon", $bridge );
    if ( !-s $bridge || ( read_file($bridge) // '' ) !~ /blast-radius-guard/ ) {
        unlink($bridge);
        _copy( $canon, $bridge ) or return 0;
    }
    return 1;
}

# Usage     : my $settings = _guard_settings()
# Purpose   : Claude settings holding only the guard hook.
# Returns   : Hash ref (key order kept).
sub _guard_settings
{
    my $hook = {};
    AAPP::JSON::set_key( $hook, 'type',    'command' );
    AAPP::JSON::set_key( $hook, 'command', $GUARD_COMMAND );
    my $entry = {};
    AAPP::JSON::set_key( $entry, 'matcher', $GUARD_MATCHER );
    AAPP::JSON::set_key( $entry, 'hooks',   [$hook] );
    my $hooks = {};
    AAPP::JSON::set_key( $hooks, 'PreToolUse', [$entry] );
    my $settings = {};
    AAPP::JSON::set_key( $settings, 'hooks', $hooks );
    return $settings;
}

# Usage     : my $ok = merge_guard($target [, $source])
# Purpose   : Merges a second settings file into the target (its keys, sub-keys and list items the
#             target lacks), then makes sure the guard hook is in PreToolUse, its matcher covering
#             MultiEdit; key order is kept, the file written 2-space pretty.
# Returns   : 1, or 0 after an error line (an invalid JSON file is left as it is).
sub merge_guard
{
    my ( $target_path, $source_path ) = @_;
    my $target = _load_settings($target_path) // return 0;
    if ( defined $source_path && -f $source_path ) {
        my $source = _load_settings($source_path) // return 0;
        foreach my $k ( AAPP::JSON::key_order($source) ) {
            my $v = $source->{$k};
            if ( !exists $target->{$k} ) { AAPP::JSON::set_key( $target, $k, $v ); next; }
            next if ref($v) ne 'HASH' || ref( $target->{$k} ) ne 'HASH';
            foreach my $sk ( AAPP::JSON::key_order($v) ) {
                my $sv = $v->{$sk};
                if ( !exists $target->{$k}{$sk} ) { AAPP::JSON::set_key( $target->{$k}, $sk, $sv ); next; }
                next if ref($sv) ne 'ARRAY' || ref( $target->{$k}{$sk} ) ne 'ARRAY';
                foreach my $item ( @{$sv} ) {
                    push @{ $target->{$k}{$sk} }, $item if !grep { AAPP::JSON::same_data( $_, $item ) } @{ $target->{$k}{$sk} };
                }
            }
        }
    }
    AAPP::JSON::set_key( $target, 'hooks', {} ) if ref( $target->{hooks} ) ne 'HASH';
    AAPP::JSON::set_key( $target->{hooks}, 'PreToolUse', [] ) if ref( $target->{hooks}{PreToolUse} ) ne 'ARRAY';
    my $found = 0;
    ENTRY: foreach my $entry ( @{ $target->{hooks}{PreToolUse} } ) {
        next if ref($entry) ne 'HASH' || ref( $entry->{hooks} ) ne 'ARRAY';
        foreach my $h ( @{ $entry->{hooks} } ) {
            next if ref($h) ne 'HASH' || ( $h->{command} // '' ) ne $GUARD_COMMAND;
            $found = 1;
            $entry->{matcher} = $GUARD_MATCHER if defined $entry->{matcher} && !ref( $entry->{matcher} ) && index( $entry->{matcher}, 'MultiEdit' ) < 0;
            last ENTRY;
        }
    }
    push @{ $target->{hooks}{PreToolUse} }, _guard_settings()->{hooks}{PreToolUse}[0] if !$found;
    File::Path::make_path( File::Basename::dirname($target_path) );
    return write_file( $target_path, AAPP::JSON::pretty( AAPP::JSON::encode($target) ) );
}

# Usage     : my $settings = _load_settings($file)
# Purpose   : A settings file as a hash (absent: empty; not an object: empty).
# Returns   : The hash ref, or undef after an error line when the file is not valid JSON.
sub _load_settings
{
    my ($file) = @_;
    return {} if !defined $file || !-f $file;
    my ( $rc, $d, $why ) = AAPP::JSON::decode_file($file);
    if ( $rc != RETURN_OK ) {
        print STDERR "❌ [Init] $file is not valid JSON (" . ( $why // 'unreadable' ) . "); fix it, then run aapp init again. It was left as it is.\n";
        return;
    }
    return ref($d) eq 'HASH' ? $d : {};
}

# Usage     : _sync_skills($c)
# Purpose   : Installs the kit's skills into .agents/skills/ (a skill's own registry.tsv kept) and
#             links each one with a SKILL.md from .claude/skills/ (a copy where links do not work);
#             retired skills and the old hooks skill file are removed.
# Returns   : 1
sub _sync_skills
{
    my ($c) = @_;
    my $from = "$c->{templates}/skills";
    return 1 if !-d $from;
    File::Path::make_path( '.agents/skills', '.claude/skills' );
    foreach my $retired (@RETIRED_SKILLS) {
        File::Path::remove_tree( ".agents/skills/$retired", ".claude/skills/$retired" );
    }
    unlink('.agents/skills/aapp-hooks/SKILL.md');
    _remove('.claude/skills/aapp-hooks');
    my @skills = grep {-d} ( "$from/aapp", sort( glob("\Q$from\E/aapp-*") ), "$from/plan" );
    foreach my $dir (@skills) {
        my $name  = File::Basename::basename($dir);
        my $dest  = ".agents/skills/$name";
        my $saved = $name eq 'aapp-hooks' && -f "$dest/registry.tsv" ? read_file("$dest/registry.tsv") : undef;
        File::Path::remove_tree($dest);
        require AAPP::Runner::Install;
        AAPP::Runner::Install::copy_tree( $dir, $dest ) or print STDERR "⚠️  [Init] Could not copy the skill $name completely.\n";
        write_file( "$dest/registry.tsv", $saved ) if defined $saved;
        my $link = ".claude/skills/$name";
        _remove($link);
        next if !-f "$dir/SKILL.md";
        symlink( "../../.agents/skills/$name", $link );
        if ( !-e "$link/SKILL.md" ) {
            _remove($link);
            AAPP::Runner::Install::copy_tree( $dest, $link ) or print STDERR "⚠️  [Init] Could not copy the skill $name into .claude/skills/.\n";
        }
    }
    return 1;
}

# Usage     : _remove($path)
# Purpose   : Removes a link, a file or a folder.
# Returns   : 1
sub _remove
{
    my ($path) = @_;
    if ( -l $path || -f $path ) { unlink($path); }
    elsif ( -d $path ) { File::Path::remove_tree($path); }
    return 1;
}

# ------------------------------------------------------------------------------
# Report
# ------------------------------------------------------------------------------

# Usage     : _report($c)
# Purpose   : The closing summary: a foreign hook setup and how to wire the engine, the worktrees,
#             settings and ids, the branch topology, the first-loop guidance, open adoption tasks.
# Returns   : 1
sub _report
{
    my ($c) = @_;
    if ( $c->{notice} ) {
        print "\nℹ️  An existing hook configuration was detected:\n";
        if ( ( $c->{hooks_path} // '' ) ne '' ) {
            print "     core.hooksPath is currently set to: '$c->{hooks_path}'\n";
        } elsif ( -f '.githooks/pre-commit' && $c->{non_shell} ) {
            print "     Custom non-shell hook detected at '.githooks/pre-commit'\n";
        } else {
            print "     Executable hook found at '.git/hooks/pre-commit'\n";
        }
        print "   Git config was left untouched. To wire AAPP blast-radius checks into your existing hook,\n";
        print "   add this subprocess call to your pre-commit script:\n\n";
        print "     \"\$(cd \"\$(git rev-parse --git-common-dir 2>/dev/null || echo .git)/..\" && pwd)/.githooks/aapp-pre-commit\" || exit 1\n\n";
    }
    my @allow = grep { $_ ne '' } split( /\n/, ( AAPP::Paths::git_capture( 'config', '--get-all', 'aapp.allowPath' ) )[1] // '' );
    print "\n✨ Multi-Orphan Worktree Setup Complete!\n";
    print "➡️  Planning workspace:   .plans/    (branch: 'plans')\n";
    print "➡️  Agent rules & ctx:    .agents/   (branch: 'agents')\n";
    print "➡️  Git hooks engine:     .githooks/ (branch: 'githooks')\n";
    print "➡️  Active scratchpad:    .plans/pickup.md\n";
    print "➡️  Plans queue:          .plans/plans_road_map.md\n";
    print "➡️  Release Runbooks:     .plans/release/\n";
    print "➡️  Write-time guard:    .githooks/blast-radius-guard\n";
    print "➡️  Universal Skills:     .agents/skills/ (bridged to .claude/skills/)\n";
    print "➡️  Guard allowlist:      7 built-in + " . scalar(@allow) . " from git config (aapp.allowPath)\n";
    print "➡️  AI Attribution:     " . ( _git_config('aapp.aiAttribution') // DEFAULT_AI_ATTRIBUTION )
        . " (switch via 'aapp ai lax', 'aapp ai strict', 'aapp ai notes', or 'aapp ai none')\n";
    print "➡️  Remote sync:        remote=" . ( _git_config('aapp.remote') // DEFAULT_REMOTE ) . ', strategy=' . ( _git_config('aapp.syncStrategy') // DEFAULT_SYNC_STRATEGY )
        . ', worktrees=' . ( _git_config('aapp.syncWorktrees') // DEFAULT_SYNC_WORKTREES ) . "\n";
    print "➡️  Next plan ID:       P-" . ( _git_config('aapp.planId') // DEFAULT_FIRST_PLAN_ID ) . " (aapp.planId)\n";
    my $issue = _git_config('aapp.issueId');
    print defined $issue ? "➡️  Next issue ID:      #$issue (aapp.issueId)\n" : "➡️  Next issue ID:      seeded from the ledgers on first 'aapp issue log'\n";
    my $dual = grep {
        ( AAPP::Paths::git_capture( 'show-ref', '--verify', '--quiet', "refs/heads/$_" ) )[0]
            || ( AAPP::Paths::git_capture( 'show-ref', '--verify', '--quiet', "refs/remotes/origin/$_" ) )[0]
    } split( ' ', DEFAULT_DEV_BRANCHES );
    print $dual ? "➡️  Branch topology:     Dual-Branch (Stable/Edge guard active)\n" : "➡️  Branch topology:     Trunk-based ($c->{branch})\n";
    print "\n🚀 Next Steps — Experience Your First AAPP Loop:\n";
    print "   1. Open your AI agent (Claude Code, Antigravity, Cursor).\n";
    print "   2. Run '/aapp-status' (or 'aapp status') to inspect the 4 pillars.\n";
    print "   3. Run '/aapp-digest Onboarding' to map your codebase into\n";
    print "      .agents/CODEMAP.md, ARCHITECTURE.md, and .agents/PROJECT.MD!\n";
    my $open = AAPP::Adoption::adoption_open_count("$c->{root}/.plans") // 0;
    print "📋 $open setup task(s) open: .plans/adoption.md\n" if $open > 0;
    return 1;
}

1;
