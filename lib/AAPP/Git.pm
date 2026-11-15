package AAPP::Git;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Spec ();
use IO::Select ();
use POSIX ();
use Fcntl qw(F_GETFL F_SETFL O_NONBLOCK);
use Encode ();
use Exporter qw(import);
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);

# The only code of the kit that starts git. The submodules (AAPP::Git::Config, Refs, History, Index,
# Tree, Worktree, Remote) call run_git and list_only; every other module imports their subs.
# Contract: lib/docs/core/git.md.

our @EXPORT_OK = qw(toplevel git_dir common_dir git_path init_repo last_error);

# The most one write to git's stdin pipe sends: POSIX PIPE_BUF, the size a pipe takes whole.
use constant PIPE_CHUNK => 4096;

my $last_error = '';
my %repo_of;

# Usage     : my ($code, $out, $err) = run_git({ dir => $wt, stdin => $text, env => {...}, hooks => 0, raw => 1, show => 1 }, @args)
# Purpose   : Runs one git command (for the AAPP::Git family only): in 'dir' when given, 'stdin' written
#             to it, 'env' added to its environment, 'hooks => 0' with no hook, 'config' as '-c key=value'
#             settings for this call. stdout and stderr are read
#             apart, as UTF-8 unless 'raw'; with 'show' they go to the terminal as git writes them (a
#             commit's hook messages) and come back empty. A failure keeps its stderr for last_error.
# Returns   : The exit code (-1 when git cannot start), stdout and stderr.
sub run_git
{
    my ( $opt, @args ) = @_;
    my @pre;
    push @pre, '-C', $opt->{dir} if defined $opt->{dir} && $opt->{dir} ne '';
    push @pre, '-c', 'core.hooksPath=' . File::Spec->devnull() if defined $opt->{hooks} && !$opt->{hooks};
    push @pre, map { ( '-c', "$_=$opt->{config}{$_}" ) } sort keys %{ $opt->{config} // {} };
    local @ENV{ keys %{ $opt->{env} // {} } } = values %{ $opt->{env} // {} };
    local $ENV{GIT_TERMINAL_PROMPT} = 0;
    # Plain pipes on the child's descriptors 0, 1 and 2: the parent's STDIN/STDOUT/STDERR are never
    # touched, so a caller that points them at a string (aapp status) keeps them.
    my ( $in_r, $in_w, $out_r, $out_w, $err_r, $err_w );
    if ( !pipe( $in_r, $in_w ) || !pipe( $out_r, $out_w ) || !pipe( $err_r, $err_w ) ) {
        $last_error = "cannot start git: $!";
        return ( -1, '', $last_error );
    }
    if ( $opt->{show} ) {
        STDOUT->flush();
        STDERR->flush();
    }
    my $pid = fork();
    if ( !defined $pid ) {
        $last_error = "cannot start git: $!";
        return ( -1, '', $last_error );
    }
    if ( $pid == 0 ) {
        close($in_w);
        close($out_r);
        close($err_r);
        POSIX::dup2( fileno($in_r), 0 );
        if ( !$opt->{show} ) {
            POSIX::dup2( fileno($out_w), 1 );
            POSIX::dup2( fileno($err_w), 2 );
        }
        { exec( 'git', @pre, @args ) };
        POSIX::_exit(127);
    }
    close($in_r);
    close($out_w);
    close($err_w);
    binmode( $_, ':raw' ) for $in_w, $out_r, $err_r;
    my $pending = defined $opt->{stdin} ? Encode::encode( 'UTF-8', $opt->{stdin} ) : '';
    my $readers = IO::Select->new( $out_r, $err_r );
    my $writers = IO::Select->new();
    if ( $pending ne '' ) {
        # Non-blocking write end, as logsniffer's dispatcher drives its worker: a write takes what the
        # pipe has room for and never waits, so git's output is always read in time.
        my $flags = fcntl( $in_w, F_GETFL, 0 ) || 0;
        fcntl( $in_w, F_SETFL, $flags | O_NONBLOCK );
        $writers->add($in_w);
    } else {
        close($in_w);
    }
    my %text = ( fileno($out_r) => '', fileno($err_r) => '' );
    local $SIG{PIPE} = 'IGNORE';
    # Write stdin and read both outputs together, so neither side can block the other.
    while ( $readers->count() || $writers->count() ) {
        my ( $can_read, $can_write ) = IO::Select::select( $readers, $writers->count() ? $writers : undef, undef );
        foreach my $fh ( @{ $can_write // [] } ) {
            # At most PIPE_BUF per write; what the pipe did not take waits for the next round.
            my $n = syswrite( $fh, $pending, PIPE_CHUNK );
            next if !defined $n && ( $!{EAGAIN} || $!{EWOULDBLOCK} || $!{EINTR} );
            # Written in full, or git stopped reading (EPIPE): stdin is done.
            if ( !defined $n || ( $pending = substr( $pending, $n ) ) eq '' ) {
                $writers->remove($fh);
                close($fh);
            }
        }
        foreach my $fh ( @{ $can_read // [] } ) {
            my $n = sysread( $fh, my $chunk, 65536 );
            # A signal cut the read short: the pipe stays open for the next round.
            next if !defined $n && ( $!{EINTR} || $!{EAGAIN} || $!{EWOULDBLOCK} );
            if ( !$n ) {
                $readers->remove($fh);
                next;
            }
            $text{ fileno($fh) } .= $chunk;
        }
    }
    waitpid( $pid, 0 );
    my $code = $? == -1 ? -1 : $? >> 8;
    my ( $stdout, $stderr ) = @text{ fileno($out_r), fileno($err_r) };
    close($out_r);
    close($err_r);
    if ( !$opt->{raw} ) {
        $stdout = Encode::decode( 'UTF-8', $stdout );
        $stderr = Encode::decode( 'UTF-8', $stderr );
    }
    if ( $code != 0 ) {
        $last_error = $stderr =~ s/\s+\z//r;
    }
    return ( $code, $stdout, $stderr );
}

# Usage     : list_only();   (the first line of every exported sub of the family)
# Purpose   : Refuses a call outside list context: every sub returns ($rc, $value), and a scalar call
#             would lose the code, a void call both; a failure must always be seen.
# Returns   : 1; dies naming the sub and its caller in scalar or void context.
sub list_only
{
    my @frame = caller(1);
    if ( !$frame[5] ) {
        die "$frame[3] returns (\$rc, \$value) and needs list context, at $frame[1] line $frame[2].\n";
    }
    return 1;
}

# Usage     : my $key = dir_key($opt)
# Purpose   : The cache key of a call's directory (the family's caches are per directory).
# Returns   : The absolute directory.
sub dir_key
{
    my ($opt) = @_;
    my $dir = defined $opt && defined $opt->{dir} && $opt->{dir} ne '' ? $opt->{dir} : '.';
    return Cwd::abs_path($dir) // $dir;
}

# Usage     : my $paths = repo_paths($opt)
# Purpose   : The top level, git dir and common dir of a call's directory: one git rev-parse per
#             directory, cached for the process.
# Returns   : Hash ref { top, git_dir, common }, or undef outside a repository.
sub repo_paths
{
    my ($opt) = @_;
    my $key = dir_key($opt);
    return $repo_of{$key} if exists $repo_of{$key};
    my ( $code, $out ) = run_git( { dir => $key }, 'rev-parse', '--show-toplevel', '--absolute-git-dir', '--git-common-dir' );
    my @lines = split( /\n/, $out );
    if ( $code != 0 || @lines != 3 ) {
        return;
    }
    my ( $top, $git_dir, $common ) = @lines;
    # git prints a relative common dir against the directory it ran in.
    $common = File::Spec->rel2abs( $common, $key ) if !File::Spec->file_name_is_absolute($common);
    $common = Cwd::abs_path($common) // $common;
    $repo_of{$key} = { top => $top, git_dir => $git_dir, common => $common };
    return $repo_of{$key};
}

# Usage     : my ($rc, $top) = toplevel(\%opt)
# Purpose   : The work tree's top level.
# Returns   : ($rc, string); RETURN_FAIL and '' outside a repository.
sub toplevel
{
    list_only();
    my $p = repo_paths( $_[0] );
    return $p ? ( RETURN_OK, $p->{top} ) : ( RETURN_FAIL, '' );
}

# Usage     : my ($rc, $dir) = git_dir(\%opt)
# Purpose   : The work tree's absolute git dir (a linked worktree's own one).
# Returns   : ($rc, string); RETURN_FAIL and '' outside a repository.
sub git_dir
{
    list_only();
    my $p = repo_paths( $_[0] );
    return $p ? ( RETURN_OK, $p->{git_dir} ) : ( RETURN_FAIL, '' );
}

# Usage     : my ($rc, $dir) = common_dir(\%opt)
# Purpose   : The repository's absolute common dir, shared by all its worktrees.
# Returns   : ($rc, string); RETURN_FAIL and '' outside a repository.
sub common_dir
{
    list_only();
    my $p = repo_paths( $_[0] );
    return $p ? ( RETURN_OK, $p->{common} ) : ( RETURN_FAIL, '' );
}

# Usage     : my ($rc) = init_repo('.', { bare => 1, branch => 'develop' })
# Purpose   : A new repository in a folder ('bare': with no work tree), its first branch named 'branch'
#             when given (set through HEAD, so any git version takes it).
# Returns   : ($rc, '').
sub init_repo
{
    list_only();
    my ( $dir, $opt ) = @_;
    my ($code) = run_git( {}, 'init', '-q', ( $opt->{bare} ? '--bare' : () ), $dir );
    if ( $code == 0 && defined $opt->{branch} ) {
        ($code) = run_git( { dir => $dir }, 'symbolic-ref', 'HEAD', "refs/heads/$opt->{branch}" );
    }
    delete $repo_of{ dir_key( { dir => $dir } ) };
    return ( $code == 0 ? RETURN_OK : RETURN_FAIL, '' );
}

# Usage     : my ($rc, $path) = git_path('info/exclude', \%opt)
# Purpose   : Where git keeps a file of the repository (git rev-parse --git-path), absolute.
# Returns   : ($rc, string); RETURN_FAIL and '' outside a repository.
sub git_path
{
    list_only();
    my ( $name, $opt ) = @_;
    my $key = dir_key($opt);
    my ( $code, $out ) = run_git( { dir => $key }, 'rev-parse', '--git-path', $name );
    if ( $code != 0 ) {
        return ( RETURN_FAIL, '' );
    }
    my $path = $out =~ s/\n\z//r;
    $path = File::Spec->rel2abs( $path, $key ) if !File::Spec->file_name_is_absolute($path);
    return ( RETURN_OK, $path );
}

# Usage     : AAPP::Git::forget()
# Purpose   : Drops every cached answer of the family (repository paths, configuration lists): for a new
#             run in the same process, as the test harness starts one.
# Returns   : 1
sub forget
{
    %repo_of    = ();
    $last_error = '';
    AAPP::Git::Config::forget() if defined &AAPP::Git::Config::forget;
    return 1;
}

# Usage     : set_error($text)
# Purpose   : Puts back the message of a failed call after the family's own clean-up calls (an abort, a
#             reset), so last_error names what failed (for the AAPP::Git family only).
# Returns   : 1
sub set_error
{
    ($last_error) = @_;
    return 1;
}

# Usage     : my $text = last_error()
# Purpose   : git's message from the last call that failed; runs no git.
# Returns   : The text ('' when none failed yet).
sub last_error
{
    return $last_error;
}

1;
