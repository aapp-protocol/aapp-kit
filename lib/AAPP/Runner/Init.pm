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
use AAPP::Config   ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL DEFAULT_AI_ATTRIBUTION DEFAULT_AI_CREDITS
    DEFAULT_REMOTE DEFAULT_SYNC_WORKTREES DEFAULT_PULL_STRATEGY DEFAULT_SYNC_STRATEGY DEFAULT_CHANGELOG_MODE
    DEFAULT_COMMIT_MODE DEFAULT_ISSUE_FIX_WAIT DEFAULT_MAX_EMERGENCY_HOTFIXES DEFAULT_PLAN_WORKTREES
    DEFAULT_PLAN_BRANCH DEFAULT_PLAN_WORKTREE DEFAULT_INTEGRATE DEFAULT_INTEGRATE_CLEANUP
    DEFAULT_QUARANTINE_IGNORED DEFAULT_FIRST_PLAN_ID DEFAULT_DEV_BRANCHES DEFAULT_UPSTREAM_URL);
use AAPP::JSON     ();
use AAPP::KitFiles ();
use AAPP::Logger   ();
use AAPP::Paths    ();
use AAPP::Runner   ();
use AAPP::Util     ();
use AAPP::Git           ();
use AAPP::Git::Refs     ();
use AAPP::Git::Index    ();
use AAPP::Git::Worktree ();

# 'init'
our %SPEC = ( verb => 'init', texts => 0 );

# The paths this run wrote, copied, renamed or removed, relative to the repository root: each kit
# worktree commits only its own of them (#275).
my %touched;

# The reason this run stopped, recorded by _fail for the refusal.
my $failure = '';

# Set by _warn: a step went wrong without stopping the run, so its result is a warning.
my $warned = 0;

# Entries the code branch's .gitignore gets: the kit's worktrees and the Claude bridge.
our @IGNORED = ( '.plans/', '.agents/', '.githooks/', '.claude/' );

# The comment above the links in a kit worktree's .gitignore.
our $LINKS_COMMENT = "# Links to the installed kit, made by 'aapp init' on each machine";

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

# The folder a wiring line in .githooks/<hook> finds its engine in: its own (git starts a hook by a
# path with a '/'); no process starts.
our $HOOK_DIR_SH = '"${0%/*}';

# The line a hook outside .githooks runs the engine by: git runs hooks at the top level, and the
# kit's worktrees link .githooks there.
our $WIRING_HINT = '"./.githooks/aapp-pre-commit" || exit 1';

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
#             syncs their seeds and managed documents (P-25 tiers), links the hook engines, installs the
#             wrappers, wires core.hooksPath, seeds the repository settings that are absent, the root anchors, the
#             Claude settings and skills, and the adoption checklist, then prints the summary. Each
#             kit worktree commits only the paths this run wrote or removed (#275).
# Returns   : The result: root, kit_version, paths (written, copied, renamed or removed); a refusal for an
#             argument, a refused repository, or a step that fails.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    %touched = ();
    $failure = '';
    $warned  = 0;
    my ( $c_rc, $c ) = _context();
    if ( $c_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($c);
    }
    chdir( $c->{root} ) or return AAPP::Runner::refusal("Cannot enter $c->{root}: $!");
    _say("Initializing / Syncing Asymmetric Agent Planning Protocol (AAPP v$c->{version})...\n   Repository root: $c->{root}");
    _ignore_kit_folders();
    _plans_phase($c)    or return AAPP::Runner::refusal($failure);
    _agents_phase($c)   or return AAPP::Runner::refusal($failure);
    _githooks_phase($c) or return AAPP::Runner::refusal($failure);
    _wire_hooks_path($c);
    foreach my $wt (qw(.plans .agents)) {
        next if !-d $wt || -e "$wt/.githooks" || -l "$wt/.githooks";
        symlink( '../.githooks', "$wt/.githooks" ) and _touch("$wt/.githooks");
    }
    _seed_settings($c);
    _sync_tier3( 'architecture.md', 'ARCHITECTURE.md', 'Created starter ARCHITECTURE.md at project root.' );
    _sync_tier3( 'changelog.md',    'CHANGELOG.md',    'Created starter CHANGELOG.md at project root.' );
    if ( -f '.githooks/blast-radius-guard' ) {
        _sync_claude_settings($c) or return AAPP::Runner::refusal($failure);
    }
    _sync_skills($c) or return AAPP::Runner::refusal($failure);
    _commit_worktree( '.agents', 'chore: sync universal skills and claude configuration' ) if -e '.agents/.git';
    AAPP::Adoption::sync_adoption_checklist( $c->{root}, "$c->{root}/.plans" );
    my %data;
    AAPP::JSON::set_key( \%data, 'root',    $c->{root} );
    AAPP::JSON::set_key( \%data, 'kit_version', $c->{version} );
    AAPP::JSON::set_key( \%data, 'paths',   [ sort keys %touched ] );
    return { rc => $warned ? RETURN_WARN : RETURN_OK, message => '', data => \%data, view => [ report_view($c) ] };
}

# Usage     : if ( AAPP::Runner::Init->stream() ) { ... }
# Purpose   : Declares the set-up a stream: its progress lines print as they come, to stderr under json.
# Returns   : 1
sub stream { return 1; }

# Usage     : _touch($path, ...)
# Purpose   : Records paths this run wrote, copied, renamed or removed (relative to the repository root).
# Returns   : 1
sub _touch
{
    my (@paths) = @_;
    foreach my $path ( grep { defined $_ && $_ ne '' } @paths ) {
        $touched{$path} = 1;
    }
    return 1;
}

# Usage     : my ($rc, $c_or_message) = _context()
# Purpose   : The repository and kit paths init works with, after the checks that refuse: an
#             uninstalled kit in another repository, the home repository from another folder, a
#             linked worktree, a detached HEAD.
# Returns   : (RETURN_OK, hash ref: root, base, kit (the one links lead to), links, templates, lib,
#             version, branch), or (RETURN_FAIL, $message).
sub _context
{
    my $root = $ENV{REPO_ROOT};
    if ( !defined $root || $root eq '' ) {
        $root = AAPP::Paths::resolve()->{root} // '';
    }
    my $base = $ENV{AAPP_BASE} // AAPP::Paths::kit_dir() // '';
    my $phys_base = Cwd::realpath($base);
    my $phys_root = Cwd::realpath($root);
    if ( !defined $phys_base ) {
        return ( RETURN_FAIL, "Could not resolve physical path for AAPP_BASE: $base" );
    }
    if ( !defined $phys_root ) {
        return ( RETURN_FAIL, "Could not resolve physical path for REPO_ROOT: $root" );
    }
    if ( ( $ENV{AAPP_RUNTIME} // '' ) ne 'installed' && $phys_base ne $phys_root ) {
        return ( RETURN_FAIL, 'AAPP must be installed globally before initializing projects. Run: ./aapp install' );
    }
    my $home = AAPP::Paths::home_dir() // '';
    $home = Cwd::realpath($home) // $home if $home ne '';
    if ( index( "$home/", $phys_root =~ s{/*\z}{/}r ) == 0 && ( Cwd::realpath('.') // '' ) ne $phys_root ) {
        return ( RETURN_FAIL, "The repository '$root' holds your home folder. For a project of its own, run 'git init' in its folder first; to set up '$root' itself, run aapp init there." );
    }
    my $p =AAPP::Paths::resolve();
    my ( $git_dir, $common ) = ( $p->{git_dir} // '', $p->{common_dir} // '' );
    if ( !defined $p->{root} || ( Cwd::realpath( $p->{root} ) // '' ) ne $phys_root ) {
        ( undef, $git_dir ) = AAPP::Git::git_dir( { dir => $root } );
        ( undef, $common )  = AAPP::Git::common_dir( { dir => $root } );
    }
    if ( $git_dir ne '' && $common ne '' && Cwd::realpath($git_dir) ne Cwd::realpath($common) ) {
        return ( RETURN_FAIL, "'$root' is a linked worktree, not the main working tree. Run aapp init from the main working tree root." );
    }
    my $branch = AAPP::Paths::branch_of($root) // '';
    $branch = '' if $branch eq 'HEAD';
    if ( $branch eq '' ) {
        return ( RETURN_FAIL, 'HEAD is detached. Check out a branch before initializing AAPP.' );
    }
    my $kit = AAPP::KitFiles::home_of_links() // $base;
    return ( RETURN_OK, {
        root      => $root,
        base      => $base,
        kit       => $kit,
        links     => [ AAPP::KitFiles::links($kit) ],
        templates => $ENV{AAPP_TEMPLATES} // "$base/templates",
        lib       => $ENV{AAPP_LIB} // "$base/lib",
        version   => $ENV{AAPP_VERSION} // '',
        branch    => $branch,
        notice    => 0,
        non_shell => 0,
    } );
}

# Usage     : my $ok = _fail($text)
# Purpose   : Records why this run stops; the refusal names it.
# Returns   : 0
sub _fail
{
    my ($text) = @_;
    $failure = $text;
    return 0;
}

# Usage     : _say('📝 Added …')
# Purpose   : One step of the run, printed as it happens.
# Returns   : 1
sub _say
{
    my ($text) = @_;
    AAPP::Logger::print_msg( RETURN_OK, $text, 1 );
    return 1;
}

# Usage     : _warn('Could not commit …')
# Purpose   : A step that went wrong without stopping the run; the result is then a warning.
# Returns   : 1
sub _warn
{
    my ($text) = @_;
    AAPP::Logger::print_msg( RETURN_WARN, $text, 1 );
    $warned = 1;
    return 1;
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

# Usage     : my ($ok, $why) = write_text($file, $text [, $append])
# Purpose   : Writes (or appends) UTF-8 text; prints nothing.
# Returns   : (1, ''), or (0, the reason naming the file).
sub write_text
{
    my ( $file, $text, $append ) = @_;
    my $fh;
    if ( !open( $fh, $append ? '>>:encoding(UTF-8)' : '>:encoding(UTF-8)', $file ) || !print( {$fh} $text ) || !close($fh) ) {
        return ( 0, "Cannot write $file: $!" );
    }
    return ( 1, '' );
}

# Usage     : my $ok = write_file($file, $text [, $append])
# Purpose   : write_text that prints why as a failed step when it cannot (for callers outside init).
# Returns   : 1 or 0.
sub write_file
{
    my ( $ok, $why ) = write_text(@_);
    if ( !$ok ) {
        AAPP::Logger::print_msg( RETURN_FAIL, $why, 1 );
    }
    return $ok;
}

# Usage     : my $ok = _write($file, $text [, $append])
# Purpose   : init's own write: write_text with the path recorded; a failure stops the run.
# Returns   : 1, or 0 after _fail.
sub _write
{
    my ( $file, $text, $append ) = @_;
    _touch($file);
    my ( $ok, $why ) = write_text( $file, $text, $append );
    return $ok ? 1 : _fail($why);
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
# Purpose   : Copies a file, setting its mode when given; the destination recorded.
# Returns   : 1, or 0 after _fail.
sub _copy
{
    my ( $src, $dest, $mode ) = @_;
    _touch($dest);
    if ( !File::Copy::copy( $src, $dest ) || ( defined $mode && !chmod( $mode, $dest ) ) ) {
        return _fail("Cannot copy $src to $dest: $!");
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
    return _write( $file, "$sep$line\n", 1 );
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
        _say("Added '$entry' to .gitignore on active code branch.");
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
        _write( $file, "\n# $comment\n$line\n", 1 );
    }
    return 1;
}

# ------------------------------------------------------------------------------
# Worktrees
# ------------------------------------------------------------------------------

# Usage     : my $ok = mount_worktree($branch, $dir)
# Purpose   : Mounts the kit branch at its folder: the local branch, else the remote's (tracked), else
#             a new orphan branch. A plain folder in its place is refused.
# Returns   : 1, or 0 after _fail.
sub mount_worktree
{
    my ( $branch, $dir ) = @_;
    if ( -d $dir && -e "$dir/.git" ) {
        _say("Worktree '$dir' already mounted.");
        return 1;
    }
    if ( -d $dir ) {
        return _fail("'$dir' exists as a normal directory, not an AAPP worktree. Move or remove '$dir' before running aapp init.");
    }
    my ( $rc, $how ) = AAPP::Git::Worktree::mount_orphan( $dir, $branch );
    if ( $rc != RETURN_OK ) {
        return _fail( "Cannot mount '$branch' at '$dir': " . AAPP::Git::last_error() );
    }
    my %said = (
        local  => "Local branch '$branch' exists. Mounted worktree at '$dir'.",
        origin => "Remote branch 'origin/$branch' detected. Mounted and tracking at '$dir'.",
        orphan => "Created isolated '$branch' orphan branch, mounted at '$dir'.",
    );
    _say( $said{$how} ) if $said{$how};
    return 1;
}

# Usage     : _commit_worktree($dir, $message [, \@gone])
# Purpose   : Commits, in a kit worktree, only the paths this run wrote, copied, renamed or removed
#             there (#275), without the hooks: another session's edits stay out. 'gone' names removals
#             staged already, off the disk. The paths leave the record; a failed commit is reported.
# Returns   : 1
sub _commit_worktree
{
    my ( $dir, $message, $gone ) = @_;
    my @mine = sort map { substr( $_, length($dir) + 1 ) } grep { index( $_, "$dir/" ) == 0 } keys %touched;
    delete @touched{ map {"$dir/$_"} @mine };
    my @paths = grep { _stageable( $dir, $_ ) } @mine;
    my ($s_rc) = @paths ? AAPP::Git::Index::stage( \@paths, { all => 1, dir => $dir } ) : (RETURN_OK);
    push @paths, @{ $gone // [] };
    if ( !@paths ) {
        return 1;
    }
    my ( $ok, $staged ) = $s_rc == RETURN_OK ? AAPP::Git::Index::staged_paths( { paths => \@paths, dir => $dir } ) : ( RETURN_FAIL, [] );
    if ( $ok == RETURN_OK && @{$staged} ) {
        ($ok) = AAPP::Git::Index::commit( $message, { dir => $dir, paths => \@paths, hooks => 0, nothing_ok => 1, id => 0 } );
    }
    if ( $ok != RETURN_OK ) {
        _warn( "Could not commit '$dir' ($message); commit it by hand: " . AAPP::Git::last_error() );
    }
    return 1;
}

# Usage     : my $yes = _stageable($dir, $path)
# Purpose   : Whether git can stage a recorded path of a worktree: present and not ignored, or gone
#             but tracked (staged as removed).
# Returns   : 1 or 0.
sub _stageable
{
    my ( $dir, $path ) = @_;
    if ( -e "$dir/$path" || -l "$dir/$path" ) {
        return ( AAPP::Git::Index::is_ignored( $path, { dir => $dir } ) )[1] ? 0 : 1;
    }
    return ( AAPP::Git::Index::is_tracked( $path, { dir => $dir } ) )[1];
}

# Usage     : _drop_copies($dir, $message, @names)
# Purpose   : Readies a kit worktree for links at these names: lists them in its .gitignore (links differ
#             per machine) and takes what git tracks there off its branch. The files leave the disk before
#             the commit, or git would take them back.
# Returns   : 1
sub _drop_copies
{
    my ( $dir, $message, @names ) = @_;
    my $ignore  = "$dir/.gitignore";
    my $text    = -f $ignore ? read_file($ignore) // '' : '';
    my %has     = map { ( $_ => 1 ) } split( /\n/, $text );
    my @missing = grep { !$has{$_} } map {"/$_"} @names;
    if (@missing) {
        my $lead = $text eq '' ? '' : $text =~ /\n\z/ ? "\n" : "\n\n";
        _write( $ignore, $lead . join( "\n", ( $has{$LINKS_COMMENT} ? () : $LINKS_COMMENT ), @missing ) . "\n", 1 );
    }
    my ($rc) = AAPP::Git::Index::untrack( \@names, { recursive => 1, missing_ok => 1, dir => $dir } );
    my $gone = [];
    ( $rc, $gone ) = AAPP::Git::Index::staged_paths( { paths => \@names, dir => $dir } ) if $rc == RETURN_OK;
    if ( $rc != RETURN_OK ) {
        return _warn( "Could not take the kit's copies out of '$dir': " . AAPP::Git::last_error() );
    }
    foreach my $name (@names) {
        AAPP::KitFiles::remove("$dir/$name") if grep { $_ eq $name || index( $_, "$name/" ) == 0 } @{$gone};
    }
    _say("Took the kit's own files off the branch of '$dir'; links to the installed kit replace them.") if @{$gone};
    return _commit_worktree( $dir, $message, $gone );
}

# Usage     : my $ok = _place($path, $target [, $source])
# Purpose   : One link, or its copy (AAPP::KitFiles::place), recorded when it was written.
# Returns   : 1, or 0 after _fail.
sub _place
{
    my ( $path, $target, $source ) = @_;
    my ( $rc, $changed ) = AAPP::KitFiles::place( $path, $target, $source );
    return _fail($changed) if $rc != RETURN_OK;
    _touch($path) if $changed;
    return 1;
}

# ------------------------------------------------------------------------------
# Seed sync (P-25, P-182): tier 2 managed documents, tier 3 project data, from templates/seeds/
# ------------------------------------------------------------------------------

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
        _write( $dest, join( "\n", @out ) );
        _say($message) if defined $message && $message ne '';
    } elsif ($start) {
        _warn("Found unclosed <!-- AAPP-PROTOCOL:START --> marker without matching END marker in $dest.\n   Skipping protocol block replacement to prevent data loss. Please repair markers manually.");
    } else {
        my $sep = ( $text ne '' && $text !~ /\n\z/ ) ? "\n" : '';
        _write( $dest, "$sep\n$block\n\n", 1 );
        _say("Appended AAPP protocol block to existing $dest (custom rules/content preserved).");
    }
    return 1;
}

# Usage     : _sync_tier2($c, $seed, $dest)
# Purpose   : A managed document (tier 2) from templates/seeds/<seed>: copied when absent, else only its
#             protocol block is refreshed; the project's text outside it is kept.
# Returns   : 1
sub _sync_tier2
{
    my ( $c, $seed, $dest ) = @_;
    my ( $s_rc, $src ) = AAPP::Paths::template_path("seeds/$seed");
    if ( $s_rc != RETURN_OK ) {
        return _warn($src);
    }
    if ( !-f $dest ) {
        _copy( $src, $dest ) and _say("Initialized $dest from template.");
        return 1;
    }
    return sync_block( $src, $dest, "Updated AAPP protocol block in $dest to v$c->{version} (custom rules preserved).", $c->{version} );
}

# Usage     : _sync_tier3($seed, $dest [, $message])
# Purpose   : Project data (tier 3) from templates/seeds/<seed>: copied only when absent, never overwritten.
# Returns   : 1
sub _sync_tier3
{
    my ( $seed, $dest, $message ) = @_;
    return 1 if -f $dest;
    my ( $s_rc, $src ) = AAPP::Paths::template_path("seeds/$seed");
    if ( $s_rc != RETURN_OK ) {
        return _warn($src);
    }
    _copy( $src, $dest ) and defined $message and $message ne '' and _say($message);
    return 1;
}

# ------------------------------------------------------------------------------
# Phases
# ------------------------------------------------------------------------------

# Usage     : my $ok = _plans_phase($c)
# Purpose   : The plans worktree: its folders, managed documents and seeds, its .gitignore, one commit.
#             It seeds the plans queue (plans_road_map.md), no state matrix (perl-port-rfc.md §3).
# Returns   : 1, or 0 after _fail.
sub _plans_phase
{
    my ($c) = @_;
    mount_worktree( 'plans', '.plans' ) or return 0;
    File::Path::make_path( map {".plans/$_"} qw(current release done aborted) );
    my $issues = '.plans/' . AAPP::Paths::ledger_rel('issues_ledger');
    if ( -f 'ISSUES.md' && !-f $issues ) {
        rename( 'ISSUES.md', $issues ) and _touch( 'ISSUES.md', $issues ) and _say('Migrated legacy project-root ISSUES.md to .plans/ISSUES.md.');
    }
    _sync_tier2( $c, 'pickup.md',            '.plans/pickup.md' );
    _sync_tier2( $c, 'release_checklist.md', '.plans/release/release_checklist.md' );
    _sync_tier3( 'plans_road_map.md',      '.plans/' . AAPP::Paths::ledger_rel('plans_queue') );
    _sync_tier3( 'issues_road_map.md',     '.plans/' . AAPP::Paths::ledger_rel('issues_queue') );
    _sync_tier3( 'issues.md',              $issues );
    _sync_tier3( 'done-issues-archive.md', '.plans/' . AAPP::Paths::ledger_rel('issues_archive') );
    _sync_tier3( '000-archive-ledger.md',  '.plans/' . AAPP::Paths::ledger_rel('archive_ledger') );
    _sync_tier3( 'adoption.md',            '.plans/adoption.md' );
    if ( !-f '.plans/.gitignore' ) {
        _write( '.plans/.gitignore', join( "\n",
                '# AAPP .plans Worktree Git Ignore', '# Air-gapped local reference store (transcripts, chat dumps, private notes)',
                'pickup/*', '!pickup/.gitkeep', '!pickup/.gitignore', '', '# Local worktree hook dispatcher symlink', '.githooks', '',
                '# Adoption checklist (local setup guide)', 'adoption.md' ) . "\n" );
    } else {
        _ensure_ignore_lines( '.plans/.gitignore', [ 'Local worktree hook dispatcher symlink', '.githooks' ],
            [ 'Adoption checklist (local setup guide)', 'adoption.md' ] );
    }
    require AAPP::Ledger::Issues;
    if ( -f $issues && !AAPP::Ledger::Issues::has_schema($issues) ) {
        _say("Found existing custom .plans/ISSUES.md. Leaving untouched.\n   To adapt to the AAPP Flat Issue Ledger schema, see MANUAL.md and templates/seeds/issues.md.");
    }
    _commit_worktree( '.plans', 'chore: initialize planning state machine structures' );
    return 1;
}

# Usage     : my $ok = _agents_phase($c)
# Purpose   : The agents worktree: the rules, project context and codemap (root copies moved in), its
#             .gitignore, one commit that also drops copies of the kit's skills.
# Returns   : 1, or 0 after _fail.
sub _agents_phase
{
    my ($c) = @_;
    mount_worktree( 'agents', '.agents' ) or return 0;
    foreach my $doc (qw(AGENTS.md CODEMAP.md)) {
        next if !-f $doc || -f ".agents/$doc";
        rename( $doc, ".agents/$doc" ) and _touch( $doc, ".agents/$doc" ) and _say("Migrated legacy project-root $doc to .agents/$doc.");
    }
    _sync_tier2( $c, 'AGENTS.md', '.agents/AGENTS.md' );
    _sync_tier3( 'PROJECT.MD', '.agents/PROJECT.MD' );
    _sync_tier3( 'codemap.md', '.agents/CODEMAP.md' );
    if ( !-f '.agents/.gitignore' ) {
        _write( '.agents/.gitignore', "# Local worktree hook dispatcher symlink\n.githooks\n" );
    } else {
        _ensure_ignore_lines( '.agents/.gitignore', [ 'Local worktree hook dispatcher symlink', '.githooks' ] );
    }
    return _drop_copies( '.agents', 'chore: sync agent behavioral rules and project context',
        map { $_->{path} =~ m{^\.agents/(.+)} ? $1 : () } @{ $c->{links} } );
}

# Usage     : my $ok = _githooks_phase($c)
# Purpose   : The githooks worktree: the wrappers git calls installed, refreshed or wired, in one commit
#             that also drops copies of the hook engines; then a link to each engine of the kit (a kit
#             missing one fails, naming the OS). The engine of 'aapp develop' only when present.
# Returns   : 1, or 0 after _fail.
sub _githooks_phase
{
    my ($c) = @_;
    mount_worktree( 'githooks', '.githooks' ) or return 0;
    my @links   = grep { index( $_->{path}, '.githooks/' ) == 0 } @{ $c->{links} };
    my $develop = ".githooks/$AAPP::KitFiles::DEVELOP_ENGINE";
    if ( -e $develop || -l $develop ) {
        push @links, { path => $develop, target => "$c->{kit}/templates/$AAPP::KitFiles::DEVELOP_ENGINE" };
    }
    foreach my $src ( map { $_->{target} } @links ) {
        if ( !-f $src || !-r $src ) {
            return _fail( "Hook engine missing or unreadable: $src (OS: " . AAPP::Paths::aapp_os()
                    . '). The hooks cannot run without it. Reinstall the kit: git clone ' . DEFAULT_UPSTREAM_URL . ' && ./aapp-kit/aapp install' );
        }
    }
    foreach my $w (@WRAPPERS) {
        _install_wrapper( $c, $w ) or return 0;
    }
    _drop_copies( '.githooks', 'chore: sync version-controlled git hooks',
        ( map { $_->[1] } @AAPP::KitFiles::ENGINES ), $AAPP::KitFiles::DEVELOP_ENGINE );
    foreach my $link (@links) {
        _place( $link->{path}, $link->{target} ) or return 0;
    }
    return 1;
}

# Usage     : my $ok = _install_wrapper($c, $wrapper)
# Purpose   : One hook wrapper: copied when absent; a kit-made one (DEV-1) refreshed from its template,
#             the project's checks below the pre-commit checks line kept; a project's own shell hook
#             that does not run the engine gets the wiring line; another hook is reported.
# Returns   : 1, or 0 after _fail.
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
        _write( $dest, $new ) or return 0;
        chmod( 0755, $dest );
        _say("Refreshed .githooks/$w->{name} from the kit's template.");
        return 1;
    }
    return 1 if index( $text, $w->{engine} ) >= 0;
    if ( $text =~ /\A#!.*sh/ ) {
        _append_line( $dest, '' );
        _write( $dest, "# Wire $w->{label}\n$HOOK_DIR_SH/$w->{engine}\"$w->{args}$w->{fail}\n", 1 ) or return 0;
        chmod( 0755, $dest );
        _say("Wired .githooks/$w->{engine} into existing .githooks/$w->{name}.");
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
    my $path = AAPP::Config::git_get('core.hooksPath') // '';
    $c->{hooks_path} = $path;
    if ( $path eq '' && !-x '.git/hooks/pre-commit' ) {
        my ( $set_rc, $set_msg ) = AAPP::Config::set( 'core.hooksPath', '.githooks' );
        _warn($set_msg) if $set_rc != RETURN_OK;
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
    return AAPP::Config::git_get($key);
}

# Usage     : _seed_settings($c)
# Purpose   : Seeds each repository setting that is absent (an existing value is never changed),
#             /.workspace in info/exclude, the changelog union merge line, and the plan counter.
# Returns   : 1
sub _seed_settings
{
    my ($c) = @_;
    my ($first_remote) = AAPP::Config::remotes();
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
        [ 'aapp.integrateCleanup',    DEFAULT_INTEGRATE_CLEANUP ],
        [ 'aapp.quarantineIgnored',   DEFAULT_QUARANTINE_IGNORED ],
    );
    foreach my $seed (@seeds) {
        my ( $key, $value ) = @{$seed};
        next if ( _git_config($key) // '' ) ne '';
        my ( $set_rc, $set_msg ) = AAPP::Config::set( $key, $value );
        _warn($set_msg) if $set_rc != RETURN_OK;
    }
    my $exclude = AAPP::Paths::exclude_path() // '';
    if ( $exclude ne '' && -d File::Basename::dirname($exclude) && ( read_file($exclude) // '' ) !~ m{^/\.workspace$}m ) {
        _append_line( $exclude, '/.workspace' );
    }
    if ( !-f '.gitattributes' || ( read_file('.gitattributes') // '' ) !~ /^CHANGELOG\.md merge=union$/m ) {
        _append_line( '.gitattributes', 'CHANGELOG.md merge=union' );
        _say("Added 'CHANGELOG.md merge=union' to .gitattributes (keeps both sides of changelog merges).");
    }
    my $plan_id = _git_config('aapp.planId') // '';
    if ( $plan_id !~ /^[0-9]+$/ ) {
        my ( $set_rc, $set_msg ) = AAPP::Config::set( 'aapp.planId', seed_plan_id('.plans') );
        _warn($set_msg) if $set_rc != RETURN_OK;
    }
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
    require AAPP::Ledger::Archive;
    foreach my $ledger ( grep {-f} ( AAPP::Paths::archive_ledger($plans), AAPP::Paths::release_ledgers($plans) ) ) {
        foreach my $id ( AAPP::Ledger::Archive::plan_ids($ledger) ) {
            my ($n) = $id =~ /^P-([0-9]+)$/;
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
# Returns   : 1, or 0 after _fail.
sub _sync_claude_settings
{
    my ($c) = @_;
    my $canon  = '.agents/claude/settings.json';
    my $bridge = '.claude/settings.json';
    File::Path::make_path( '.agents/claude', '.claude' );
    if ( -f $bridge && !-l $bridge ) {
        if ( !-f $canon ) {
            _touch( $bridge, $canon );
            rename( $bridge, $canon ) or return _fail("Cannot move $bridge to $canon: $!");
        } elsif ( !_same( $bridge, $canon ) ) {
            _copy( $bridge, "$canon.bak" ) or return 0;
            _say("Merging diverged .claude/settings.json into canonical (backup: $canon.bak).");
            merge_guard( $canon, $bridge ) or return 0;
            unlink($bridge) and _touch($bridge);
        } else {
            unlink($bridge) and _touch($bridge);
        }
    }
    if ( !-f $canon ) {
        if ( -f "$c->{templates}/claude/settings.json" ) {
            _copy( "$c->{templates}/claude/settings.json", $canon ) or return 0;
        } else {
            _write( $canon, AAPP::JSON::pretty( AAPP::JSON::encode( _guard_settings() ) ) ) or return 0;
        }
        _say("Wrote $canon (bridged to $bridge) - writes outside the Blast Radius are now refused.");
    }
    merge_guard($canon) or return 0;
    if ( ( AAPP::Git::Index::is_tracked($bridge) )[1] ) {
        if ( ( AAPP::Git::Index::untrack( [$bridge] ) )[0] == RETURN_OK ) {
            _say("Untracked $bridge from git index (migrated to $canon; ignored via .gitignore).");
        } else {
            _warn( "Could not untrack $bridge: " . AAPP::Git::last_error() );
        }
    }
    unlink($bridge) if -e $bridge || -l $bridge;
    symlink( "../$canon", $bridge ) and _touch($bridge);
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
# Returns   : 1, or 0 after _fail (an invalid JSON file is left as it is).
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
    return _write( $target_path, AAPP::JSON::pretty( AAPP::JSON::encode($target) ) );
}

# Usage     : my $settings = _load_settings($file)
# Purpose   : A settings file as a hash (absent: empty; not an object: empty).
# Returns   : The hash ref, or undef after _fail when the file is not valid JSON.
sub _load_settings
{
    my ($file) = @_;
    return {} if !defined $file || !-f $file;
    my ( $rc, $d, $why ) = AAPP::JSON::decode_file($file);
    if ( $rc != RETURN_OK ) {
        _fail( "$file is not valid JSON (" . ( $why // 'unreadable' ) . '); fix it, then run aapp init again. It was left as it is.' );
        return;
    }
    return ref($d) eq 'HASH' ? $d : {};
}

# Usage     : _sync_skills($c)
# Purpose   : Links the kit's skills into .agents/skills/, and each from .claude/skills/ (a copy where
#             links do not work). The hook registry is seeded when absent; retired skills and the old
#             hooks skill file are removed.
# Returns   : 1, or 0 after _fail.
sub _sync_skills
{
    my ($c) = @_;
    File::Path::make_path( '.agents/skills/aapp-hooks', '.claude/skills' );
    foreach my $retired (@RETIRED_SKILLS) {
        _remove($_) foreach ( ".agents/skills/$retired", ".claude/skills/$retired" );
    }
    _remove('.agents/skills/aapp-hooks/SKILL.md');
    _remove('.claude/skills/aapp-hooks');
    my ( $seed, $registry ) = map {"$_/skills/aapp-hooks/registry.tsv"} $c->{templates}, '.agents';
    if ( !-f $registry && -f $seed ) {
        _copy( $seed, $registry ) or return 0;
    }
    foreach my $link ( grep { index( $_->{path}, '.agents/' ) == 0 } @{ $c->{links} } ) {
        my $name = File::Basename::basename( $link->{path} );
        _place( $link->{path}, $link->{target} ) or return 0;
        _place( ".claude/skills/$name", "../../$link->{path}", $link->{path} ) or return 0;
    }
    return 1;
}

# Usage     : _remove($path)
# Purpose   : Removes a link, a file or a folder; a path removed is recorded.
# Returns   : 1
sub _remove
{
    my ($path) = @_;
    _touch($path) if AAPP::KitFiles::remove($path);
    return 1;
}

# ------------------------------------------------------------------------------
# Report
# ------------------------------------------------------------------------------

# Usage     : my @lines = report_view($c)
# Purpose   : The closing summary: a foreign hook setup and how to wire the engine, the worktrees,
#             settings and ids, the branch topology, the first-loop guidance, open adoption tasks.
# Returns   : The view's lines.
sub report_view
{
    my ($c) = @_;
    my @lines;
    if ( $c->{notice} ) {
        push @lines, '', 'ℹ️  An existing hook configuration was detected:';
        if ( ( $c->{hooks_path} // '' ) ne '' ) {
            push @lines, "     core.hooksPath is currently set to: '$c->{hooks_path}'";
        } elsif ( -f '.githooks/pre-commit' && $c->{non_shell} ) {
            push @lines, "     Custom non-shell hook detected at '.githooks/pre-commit'";
        } else {
            push @lines, "     Executable hook found at '.git/hooks/pre-commit'";
        }
        push @lines, '   Git config was left untouched. To wire AAPP blast-radius checks into your existing hook,',
            '   add this subprocess call to your pre-commit script:', '', "     $WIRING_HINT", '';
    }
    my @allow = grep { $_ ne '' } AAPP::Config::git_get_all('aapp.allowPath');
    push @lines, '', '✨ Multi-Orphan Worktree Setup Complete!',
        "➡️  Planning workspace:   .plans/    (branch: 'plans')",
        "➡️  Agent rules & ctx:    .agents/   (branch: 'agents')",
        "➡️  Git hooks engine:     .githooks/ (branch: 'githooks')",
        '➡️  Active scratchpad:    .plans/pickup.md',
        '➡️  Plans queue:          .plans/plans_road_map.md',
        '➡️  Release Runbooks:     .plans/release/',
        '➡️  Write-time guard:    .githooks/blast-radius-guard',
        '➡️  Universal Skills:     .agents/skills/ (bridged to .claude/skills/)',
        '➡️  Guard allowlist:      7 built-in + ' . scalar(@allow) . ' from git config (aapp.allowPath)',
        '➡️  AI Attribution:     ' . ( _git_config('aapp.aiAttribution') // DEFAULT_AI_ATTRIBUTION )
        . " (switch via 'aapp ai lax', 'aapp ai strict', 'aapp ai notes', or 'aapp ai none')",
        '➡️  Remote sync:        remote=' . ( _git_config('aapp.remote') // DEFAULT_REMOTE ) . ', strategy=' . ( _git_config('aapp.syncStrategy') // DEFAULT_SYNC_STRATEGY )
        . ', worktrees=' . ( _git_config('aapp.syncWorktrees') // DEFAULT_SYNC_WORKTREES ),
        '➡️  Next plan ID:       P-' . ( _git_config('aapp.planId') // DEFAULT_FIRST_PLAN_ID ) . ' (aapp.planId)';
    my $issue = _git_config('aapp.issueId');
    push @lines, defined $issue ? "➡️  Next issue ID:      #$issue (aapp.issueId)" : "➡️  Next issue ID:      seeded from the ledgers on first 'aapp issue log'";
    my @dev = split( ' ', DEFAULT_DEV_BRANCHES );
    my ( undef, $found ) = AAPP::Git::Refs::refs_present( [ map { ( "refs/heads/$_", "refs/remotes/origin/$_" ) } @dev ] );
    my $dual  = grep { $found->{"refs/heads/$_"} || $found->{"refs/remotes/origin/$_"} } @dev;
    push @lines, $dual ? '➡️  Branch topology:     Dual-Branch (Stable/Edge guard active)' : "➡️  Branch topology:     Trunk-based ($c->{branch})";
    push @lines, '', '🚀 Next Steps — Experience Your First AAPP Loop:',
        '   1. Open your AI agent (Claude Code, Antigravity, Cursor).',
        "   2. Run '/aapp-status' (or 'aapp status') to inspect the 4 pillars.",
        "   3. Run '/aapp-digest Onboarding' to map your codebase into",
        '      .agents/CODEMAP.md, ARCHITECTURE.md, and .agents/PROJECT.MD!';
    my $open = AAPP::Adoption::adoption_open_count("$c->{root}/.plans") // 0;
    push @lines, "📋 $open setup task(s) open: .plans/adoption.md" if $open > 0;
    return @lines;
}

1;
