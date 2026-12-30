package AAPP::CommitRecord;

use strict;
use warnings;
use utf8;
use 5.026;

use Fcntl qw(:flock);
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL);
use AAPP::Git ();
use AAPP::Git::History  ();
use AAPP::Git::Index    ();
use AAPP::Git::Worktree ();
use AAPP::Logger ();
use AAPP::Paths  ();

# The hashes of the commits that passed the kit's checks. Contract: lib/docs/core/commit_record.md.

# The record, in the common git dir, and the mark of a commit under way, in the worktree's git dir.
our $FILE = 'aapp-commits';
our $MARK = 'aapp-commit-mark';

# Usage     : my $file = file()
# Purpose   : Where the record is, one for all worktrees of the clone.
# Returns   : The path, or undef outside a repository.
sub file
{
    my $common = AAPP::Paths::resolve()->{common_dir} // return;
    return AAPP::Paths::path_bytes("$common/$FILE");
}

# Usage     : if ( on_code_branch() ) { ... }
# Purpose   : Whether this checkout holds code: any but the kit's own worktrees, whose commits are not recorded.
# Returns   : 1 or 0.
sub on_code_branch
{
    my $paths = AAPP::Paths::resolve();
    return 0 if !defined $paths->{root};
    return AAPP::Git::Worktree::is_kit_mount( $paths->{root}, $paths->{primary_root} ) ? 0 : 1;
}

# Usage     : my ($rc, $why) = start()
# Purpose   : Starts the record: its first line is the time, and what is older counts as recorded. One
#             that exists is left as it is.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub start
{
    my $file = file() // return ( RETURN_FAIL, 'Not inside a Git repository.' );
    return ( RETURN_OK, '' ) if -s $file;
    my $new = !-e $file;
    sysopen( my $fh, $file, Fcntl::O_WRONLY() | Fcntl::O_APPEND() | Fcntl::O_CREAT() ) or return _failed($file);
    _share( $file, $fh ) if $new;
    flock( $fh, LOCK_EX ) or return _failed($file);
    if ( !-s $fh ) {
        my $line = 'started ' . time() . "\n";
        return _failed($file) if ( syswrite( $fh, $line ) // 0 ) != length($line);
    }
    return close($fh) ? ( RETURN_OK, '' ) : _failed($file);
}

# Usage     : my ($rc, $why) = add($hash, ...)
# Purpose   : Adds full commit hashes to the record, each once. Without a record it does nothing: only
#             post-commit starts one.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub add
{
    my (@hashes) = @_;
    my $file = file();
    return ( RETURN_OK, '' ) if !@hashes || !defined $file || !-s $file;
    my ($bad) = grep { !/\A[0-9a-f]{40,64}\z/ } @hashes;
    die "AAPP: CommitRecord::add takes full hashes, not '$bad'\n" if defined $bad;
    open( my $fh, '+>>', $file ) or return _failed($file);
    flock( $fh, LOCK_EX ) or return _failed($file);
    my ( undef, $has ) = _read($fh);
    my $lines = join( '', map {"$_\n"} grep { !$has->{$_}++ } @hashes );
    if ( $lines ne '' ) {
        return _failed($file) if ( syswrite( $fh, $lines ) // 0 ) != length($lines);
    }
    return close($fh) ? ( RETURN_OK, '' ) : _failed($file);
}

# Usage     : if ( has($hash) ) { ... }
# Purpose   : Whether a commit counts as recorded (missing() asked of one).
# Returns   : 1 or 0.
sub has { my ($hash) = @_; return missing($hash) ? 0 : 1; }

# Usage     : my @unchecked = missing($commit, ...)
# Purpose   : The commits given that have no record. One committed in the second the record started, or
#             before, counts as recorded; without a record none is missing; an unknown commit is.
# Returns   : Their full hashes in the order given, each once; an unknown one as given.
sub missing
{
    my (@commits) = @_;
    my $file = file();
    return () if !@commits || !defined $file || !-s $file;
    open( my $fh, '<', $file ) or die "System: cannot read $file: $!\n";
    flock( $fh, LOCK_SH ) or die "System: cannot lock $file: $!\n";
    my ( $started, $has ) = _read($fh);
    close($fh);
    my %seen;
    my @asked = grep { !$seen{$_}++ && !$has->{$_} } @commits;
    return () if !@asked;
    my ( $rc, $unknown ) = AAPP::Git::History::missing_commits( \@asked );
    die 'System: git cannot read the commits: ' . AAPP::Git::last_error() . "\n" if $rc != RETURN_OK;
    my %unknown = map { ( $_ => 1 ) } @{$unknown};
    my @known = grep { !$unknown{$_} } @asked;
    my $lines = [];
    if (@known) {
        ( $rc, $lines ) = AAPP::Git::History::log_lines( { revs => \@known, no_walk => 1, format => '%H %ct' } );
        die 'System: git cannot read the commits: ' . AAPP::Git::last_error() . "\n" if $rc != RETURN_OK;
    }
    my @missing;
    foreach my $line ( @{$lines} ) {
        my ( $hash, $when ) = split( / /, $line );
        push @missing, $hash if !$has->{$hash} && $when > $started;
    }
    return ( @missing, @{$unknown} );
}

# Usage     : carry([$old, $new], ...)
# Purpose   : After a rebase: a new commit is recorded when every commit it was made of was, and it
#             touches no file outside theirs (a conflict may have been resolved in it).
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub carry
{
    my (@pairs) = @_;
    my $file = file();
    return ( RETURN_OK, '' ) if !defined $file || !-s $file;
    my ( %from, @order );
    foreach my $pair (@pairs) {
        my ( $old, $new ) = @{$pair};
        push @order, $new if !$from{$new};
        push @{ $from{$new} }, $old;
    }
    my %missing = map { ( $_ => 1 ) } missing( map { $_->[0] } @pairs );
    my @carried;
    foreach my $new (@order) {
        next if grep { $missing{$_} } @{ $from{$new} };
        my %theirs = map { ( $_ => 1 ) } map { @{ _paths_of($_) } } @{ $from{$new} };
        push @carried, $new if !grep { !$theirs{$_} } @{ _paths_of($new) };
    }
    return add(@carried);
}

# Usage     : record_step($hash, ...)
# Purpose   : add() for a commit the kit made itself; a record it cannot write is a warning step.
# Returns   : 1
sub record_step
{
    my (@hashes) = @_;
    my ( $rc, $why ) = add(@hashes);
    AAPP::Logger::print_msg( RETURN_WARN, $why, 1 ) if $rc != RETURN_OK;
    return 1;
}

# Usage     : mark_clear()
# Purpose   : Takes this worktree's mark away.
# Returns   : 1
sub mark_clear
{
    my $file = _mark_file() // return 1;
    unlink($file);
    return 1;
}

# Usage     : mark_checked()
# Purpose   : pre-commit passed: the mark of the commit under way, on a code branch. A mark that cannot
#             be written leaves the commit without a record.
# Returns   : 1
sub mark_checked { return on_code_branch() ? _mark_write('') : 1; }

# Usage     : mark_tree()
# Purpose   : commit-msg passed: adds the index tree to the mark. Without a mark it writes none, since
#             pre-commit did not run.
# Returns   : 1
sub mark_tree
{
    my $file = _mark_file();
    return 1 if !defined $file || !-f $file;
    my ( $rc, $tree ) = AAPP::Git::Index::write_tree();
    return $rc == RETURN_OK ? _mark_write($tree) : mark_clear();
}

# Usage     : my $tree = mark_take()
# Purpose   : The tree the checks passed for, the mark taken away.
# Returns   : The tree's hash, or '' without a complete mark.
sub mark_take
{
    my $file = _mark_file() // return '';
    open( my $fh, '<', $file ) or return '';
    my $line = <$fh> // '';
    close($fh);
    unlink($file);
    return $line =~ /\Achecked ([0-9a-f]{40,64})\n\z/ ? $1 : '';
}

# Usage     : my $paths = _paths_of($hash)
# Purpose   : The files a commit changes itself.
# Returns   : Array ref of paths; dies when git cannot read the commit.
sub _paths_of
{
    my ($hash) = @_;
    my ( $rc, $paths ) = AAPP::Git::History::own_paths($hash);
    die "System: git cannot read $hash: " . AAPP::Git::last_error() . "\n" if $rc != RETURN_OK;
    return $paths;
}

# Usage     : my $file = _mark_file()
# Purpose   : Where this worktree's mark is.
# Returns   : The path, or undef outside a repository.
sub _mark_file
{
    my $dir = AAPP::Paths::resolve()->{git_dir} // return;
    return AAPP::Paths::path_bytes("$dir/$MARK");
}

# Usage     : _mark_write($tree)
# Purpose   : Writes the mark: 'checked', and the tree once it is known.
# Returns   : 1
sub _mark_write
{
    my ($tree) = @_;
    my $file = _mark_file() // return 1;
    my $ok = open( my $fh, '>', $file );
    $ok = print {$fh} 'checked' . ( $tree ne '' ? " $tree" : '' ) . "\n" if $ok;
    $ok = close($fh) if $ok;
    AAPP::Logger::print_msg( RETURN_WARN, "Cannot write $file: $!; this commit gets no record.", 1 ) if !$ok;
    return 1;
}

# Usage     : my ($started, \%has) = _read($fh)
# Purpose   : Reads an open record from its start: the time it was started, and its hashes.
# Returns   : (epoch seconds, hash ref); dies on a record without its first line.
sub _read
{
    my ($fh) = @_;
    seek( $fh, 0, 0 );
    my $first = <$fh> // '';
    my ($started) = $first =~ /\Astarted ([0-9]+)\n\z/;
    die "System: the commit record $FILE does not begin with its start time\n" if !defined $started;
    my %has;
    while ( my $line = <$fh> ) {
        chomp($line);
        $has{$line} = 1;
    }
    return ( $started, \%has );
}

# Usage     : _share($file, $fh)
# Purpose   : Gives a new record the access core.sharedRepository gives git's own files.
# Returns   : 1
sub _share
{
    my ( $file, $fh ) = @_;
    my $shared = lc( AAPP::Config::git_get('core.sharedRepository') // '' );
    my $mode   = ( stat($fh) )[2] & 07777;
    if ( $shared =~ /\A0[0-7]{3}\z/ ) {
        $mode = oct($shared) & 0666;
    } elsif ( $shared =~ /\A(?:group|true|yes|on|1)\z/ ) {
        $mode |= 0660;
    } elsif ( $shared =~ /\A(?:all|world|everybody|2)\z/ ) {
        $mode |= 0664;
    } else {
        return 1;
    }
    AAPP::Logger::print_msg( RETURN_WARN, "Cannot share $file with the repository's group: $!", 1 ) if !chmod( $mode, $fh );
    return 1;
}

# Usage     : return _failed($file)
# Purpose   : The answer for a record that cannot be written.
# Returns   : (RETURN_FAIL, $message).
sub _failed
{
    my ($file) = @_;
    return ( RETURN_FAIL, "Cannot write the commit record $file: $!" );
}

1;
