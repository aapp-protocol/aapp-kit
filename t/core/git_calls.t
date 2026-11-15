package AAPP::T::Core::GitCalls;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/git_calls.md. Run alone: prove -l t/core/git_calls.t

# Git questions the kit answers without asking git (P-155): each has its accessor.
our @BANNED = (
    [ qr/^config --(?:get|bool)/,                 'a setting (AAPP::Config::get, git_get)' ],
    [ qr/^show-ref\b/,                            'a ref (AAPP::Git::Refs::refs_present, ref_exists)' ],
    [ qr/^stripspace\b/,                          'stripping a message (AAPP::Runner::Note::stripspace_bytes)' ],
    [ qr/^rev-parse --git-path aapp_active_plan/, 'the buffer path (AAPP::Paths::buffer_path)' ],
    [ qr/^rev-parse --abbrev-ref HEAD$/,          'the branch (AAPP::Paths::current_branch, branch_of)' ],
    [ qr/^branch --show-current$/,                'the branch (AAPP::Paths::current_branch, branch_of)' ],
    [ qr/^remote(?: get-url .*)?$/,               'the remotes (AAPP::Config::remotes, remote_url)' ],
);

# Git commands that only read: the same one twice in a run asks a question already answered.
our $READ_ONLY = qr/^(?:rev-parse|for-each-ref|status|diff|cat-file|symbolic-ref|config --list|ls-files|worktree list|show|log|merge-base|check-ignore)\b/;

# Usage     : fixture($self)
# Purpose   : A repository with one commit, on a work branch (no branch protection applies).
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_repo();
    File::Path::make_path('src');
    AAPP::Tests::write_text( 'src/a.py',     "x = 1\n" );
    AAPP::Tests::write_text( 'CHANGELOG.md', "# Changelog\n" );
    $self->ok_cmd( 'git', 'add', '-A' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'init' );
    $self->ok_cmd( 'git', 'checkout', '-qb', 'work' );
    return 1;
}

# Usage     : my ($n, $r) = counted($self, sub { ... })
# Purpose   : Runs test code with a git shim first on PATH that counts every git process started.
# Returns   : (the number of git starts, what the code returned).
sub counted
{
    my ( $self, $code ) = @_;
    my $shim = "$self->{scratch}/git-shim";
    my $log  = "$self->{scratch}/git-calls";
    my $git  = AAPP::Tests::which('git') // die "git is not on PATH\n";
    if ( !-x "$shim/git" ) {
        File::Path::make_path($shim);
        AAPP::Tests::write_text( "$shim/git", "#!/bin/sh\necho \"\$*\" >> \"\$COUNT_GIT_CALLS\"\nexec '$git' \"\$@\"\n" );
        chmod( 0755, "$shim/git" ) or die "cannot make the shim executable: $!\n";
    }
    AAPP::Tests::write_text( $log, '' );
    local $ENV{PATH}            = "$shim:$ENV{PATH}";
    local $ENV{COUNT_GIT_CALLS} = $log;
    my $r = $code->();
    my @calls = grep { $_ ne '' } split( /\n/, AAPP::Tests::read_text($log) );
    return ( scalar @calls, $r, join( "\n", @calls ) );
}

# Usage     : asks_once($self, 'pre-commit', $calls)
# Purpose   : Dies naming the run and its git calls when one asks git what an accessor answers, or asks
#             the same read-only question twice. A '-C <dir>' prefix is read as part of the question.
# Returns   : 1
sub asks_once
{
    my ( $self, $name, $calls ) = @_;
    my %seen;
    foreach my $call ( split( /\n/, $calls ) ) {
        my $cmd = $call =~ s/^(?:-C \S+ )+//r;
        foreach my $ban (@BANNED) {
            $self->true_or_die( $cmd !~ $ban->[0], "$name asks git for $ban->[1]: git $call", $calls );
        }
        next if $cmd !~ $READ_ONLY;
        $self->true_or_die( !$seen{$call}++, "$name asks the same question twice: git $call", $calls );
    }
    return 1;
}

# Usage     : my $n = pre_commit_calls($self, $files)
# Purpose   : Stages a change to CHANGELOG.md and $files new source files, and counts the pre-commit hook's git starts.
# Returns   : (count, calls).
sub pre_commit_calls
{
    my ( $self, $files ) = @_;
    AAPP::Tests::write_text( "src/new$_.py", "y = $_\n" ) for 1 .. $files;
    AAPP::Tests::write_text( 'CHANGELOG.md', "# Changelog\n\n- Added: $files files\n" );
    $self->ok_cmd( 'git', 'add', '-A' );
    my ( $n, $r, $calls ) = counted( $self, sub { $self->perl_call( {}, 'AAPP::Hooks::PreCommit', 'run', 'AAPP::Hooks::PreCommit' ) } );
    $self->eq_or_die( $r->{ret}[0], 0, 'the hook allows the commit', $r->{out} . $r->{err} );
    $self->ok_cmd( 'git', 'commit', '-qm', "add $files", '--no-verify' );
    return ( $n, $calls );
}

sub test_pre_commit_asks_once_per_question
{
    my ($self) = @_;
    my ( $one,  $calls1 ) = pre_commit_calls( $self, 1 );
    my ( $five, $calls5 ) = pre_commit_calls( $self, 5 );
    asks_once( $self, 'pre-commit', $calls5 );
    $self->eq_or_die( $five, $one, 'five staged files cost what one does', $calls5 );
    return 1;
}

sub test_commit_msg_and_post_commit
{
    my ($self) = @_;
    AAPP::Tests::write_text( 'msg', "feat: a change\n\n# a comment git strips\n" );
    my ( $n, $r, $calls ) = counted( $self, sub { $self->perl_call( {}, 'AAPP::Hooks::CommitMsg', 'run', 'AAPP::Hooks::CommitMsg', 'msg' ) } );
    $self->eq_or_die( $r->{ret}[0], 0, 'the message passes', $r->{out} . $r->{err} );
    asks_once( $self, 'commit-msg', $calls );
    ( $n, $r, $calls ) = counted( $self, sub { $self->perl_call( {}, 'AAPP::Hooks::PostCommit', 'run', 'AAPP::Hooks::PostCommit' ) } );
    asks_once( $self, 'post-commit', $calls );
    return 1;
}

sub test_write_guard_inside_the_checkout
{
    my ($self) = @_;
    my ( $n, $r, $calls ) = counted( $self, sub { $self->perl_call( {}, 'AAPP::Hooks::WriteGuard', 'run', 'AAPP::Hooks::WriteGuard', 'src/a.py' ) } );
    asks_once( $self, 'the write guard', $calls );
    $self->true_or_die( $calls !~ /^(?:-C \S+ )?rev-parse --git-common-dir --show-toplevel/m, 'no rev-parse for a target in this checkout', $calls );
    return 1;
}

sub test_init_of_a_new_repository
{
    my ($self) = @_;
    my $dir = "$self->{scratch}/fresh";
    $self->ok_cmd( 'git', 'init', '-q', '-b', 'main', $dir );
    my ( $n, $r, $calls ) = counted( $self, sub { $self->in_dir( $dir, sub { $self->verb_call('init') } ) } );
    $self->eq_or_die( $r->{exit}, 0, 'init succeeds', $r->{out} . $r->{err} );
    asks_once( $self, "init", $calls );
    return 1;
}

# The banned forms as they are written in Perl source: argument lists and command strings.
our @BANNED_SOURCE = (
    qr/'config',\s*'--(?:get|bool)/,
    qr/'show-ref'/,
    qr/'stripspace'/,
    qr/'--git-path',\s*'aapp_active_plan'/,
    qr/'--abbrev-ref',\s*'HEAD'/,
    qr/'branch',\s*'--show-current'/,
    qr/'remote',\s*'get-url'/,
    qr/'remote'\s*\)/,
    qr/\bgit (?:config --get|show-ref|stripspace)\b/,
);

# Usage     : my @files = kit_modules($self)
# Purpose   : The kit's Perl modules under lib/AAPP/, as paths relative to the kit.
# Returns   : List of paths.
sub kit_modules
{
    my ($self) = @_;
    my @files = sort( glob("$self->{kit}/lib/AAPP/*.pm"), glob("$self->{kit}/lib/AAPP/*/*.pm"), glob("$self->{kit}/lib/AAPP/*/*/*.pm") );
    return map { s{^\Q$self->{kit}\E/}{}r } @files;
}

# Usage     : my @found = matching_lines($self, \@patterns, @files)
# Purpose   : The code lines (comments skipped) of kit files that match one of the patterns.
# Returns   : List of '<file>:<line>: <text>'.
sub matching_lines
{
    my ( $self, $patterns, @files ) = @_;
    my @found;
    foreach my $rel (@files) {
        my $n = 0;
        foreach my $line ( split( /\n/, AAPP::Tests::read_text("$self->{kit}/$rel") ) ) {
            $n++;
            next if $line =~ /^\s*#/;
            push @found, "$rel:$n: " . ( $line =~ s/^\s+//r ) if grep { $line =~ $_ } @{$patterns};
        }
    }
    return @found;
}

sub test_no_module_asks_banned_questions
{
    my ($self) = @_;
    my @found = matching_lines( $self, \@BANNED_SOURCE, kit_modules($self) );
    $self->true_or_die( !@found, scalar(@found) . ' line(s) ask git what an accessor answers', join( "\n", @found ) );
    return 1;
}

# The ways Perl source starts git: the old helper, system/exec, a pipe open or open2/open3, backticks.
our @GIT_START = (
    qr/\bgit_capture\b/,
    qr/\b(?:system|exec)\s*\(?\s*(?:\{[^}]*\}\s*)?\(?\s*["']git["']/,
    qr/\bopen[23]?\s*\(.*["']git["']/,
    qr/["']-\|["']\s*,\s*["']git["']/,
    qr/(?:=|\(|\breturn)\s*`\s*git\b/,
    qr/\bqx\s*[{(\[\/|!]\s*git\b/,
);

sub test_git_only_in_git_module
{
    my ($self) = @_;
    my @files = ( ( grep { !m{^lib/AAPP/Git(?:\.pm|/)} } kit_modules($self) ), 'aapp' );
    my @found = matching_lines( $self, \@GIT_START, @files );
    $self->true_or_die( !@found, scalar(@found) . ' line(s) start git outside AAPP::Git', join( "\n", @found ) );
    return 1;
}

# A git command in a shell line: git as a word at the start of a command.
our $SHELL_GIT = qr/(?:^|[;&|(`]|\$\(|\bthen|\bdo|\belse)\s*git\s/;

sub test_no_git_in_bash
{
    my ($self) = @_;
    my @wrappers = grep { -f "$self->{kit}/$_" } map {"templates/$_"} qw(pre-commit commit-msg post-commit post-rewrite);
    $self->eq_or_die( scalar(@wrappers), 4, 'the four hook wrappers are there' );
    my @found = matching_lines( $self, [$SHELL_GIT], @wrappers );
    $self->true_or_die( !@found, scalar(@found) . ' line(s) of a hook wrapper run git', join( "\n", @found ) );
    $self->match_or_die( AAPP::Tests::read_text("$self->{kit}/aapp"), qr/\A#!\/usr\/bin\/env perl\n/, 'the aapp entry is Perl' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
