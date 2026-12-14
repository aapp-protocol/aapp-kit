package AAPP::LockBroker;

use strict;
use warnings;
use utf8;
use 5.026;

use Digest::SHA ();
use Errno ();
use File::Path ();
use Time::HiRes ();
use AAPP::Constants qw(RETURN_WARN);

# A gatekeeper for files: it leases a file to one process, from its first write to its commit, and
# knows nothing else. It never writes the files it guards; it reads them only to hash them. Core Perl
# only: no kit module.
#
# One lock list per domain, a text file the caller names. One line per locked file, identity first:
#   <dev>:<ino> · <token> · <size> · <mtime> · <hash> · <start> · <pid> · <started> · <acquired> · <folder> · <command>
# <hash> is the file's SHA-256 after its holder's last write, <start> its SHA-256 when it was locked.

our $SEP          = ' · ';
our $FIELDS       = 11;
our $GUARD_WAIT   = 10;      # seconds to wait for a list's guard
our $GUARD_STALE  = 30;      # a guard older than this was left by a dead process
our $GUARD_STEP   = 0.005;
our $FIRST_STEP   = 0.2;     # the first wait step for a held file, growing by itself up to $MAX_STEP
our $MAX_STEP     = 2;
our @NAMES        = qw(identity token size mtime hash start pid started acquired folder command);

# Usage     : my $id = identity($file)
# Purpose   : A file's identity, '<dev>:<ino>', read with one stat.
# Returns   : The identity; undef when the file cannot be stat-ed or the file system gives no inode.
sub identity
{
    my ($file) = @_;
    my @st = stat($file);
    if ( !@st || !$st[1] ) {
        return;
    }
    return "$st[0]:$st[1]";
}

# Usage     : my $line = render(\%entry)
# Purpose   : A lock line from its fields.
# Returns   : The line, without its newline.
sub render
{
    my ($e) = @_;
    return join( $SEP, map { $e->{$_} // '' } @NAMES );
}

# Usage     : my $entry = parse($line)
# Purpose   : A lock line's fields (the command, last, may hold anything).
# Returns   : Hash ref; undef for a line that is not a lock line.
sub parse
{
    my ($line) = @_;
    my @f = split( /\Q$SEP\E/, $line, $FIELDS );
    if ( @f != $FIELDS || $f[0] !~ /^[0-9]+:[0-9]+$/ ) {
        return;
    }
    my %e;
    @e{@NAMES} = @f;
    return \%e;
}

# Usage     : my $i = find(\@lines, '64768:1234')
# Purpose   : The line of an identity: a prefix test on each line, stopping at the first match.
# Returns   : Its index, or undef.
sub find
{
    my ( $lines, $id ) = @_;
    my $prefix = $id . $SEP;
    foreach my $i ( 0 .. $#{$lines} ) {
        if ( index( $lines->[$i], $prefix ) == 0 ) {
            return $i;
        }
    }
    return;
}

# Usage     : my ($ok, $why) = with_list($list, sub { my ($lines) = @_; ...; return $changed })
# Purpose   : Runs code on a list's lines under its guard (a '<list>.guard' directory only one process
#             can make); writes the lines back when the code returns true.
# Returns   : (1, the code's second return value) ; (0, $why) when the list cannot be guarded or used.
sub with_list
{
    my ( $list, $code ) = @_;
    my $guard = "$list.guard";
    my $dir   = $list =~ m{^(.*)/[^/]*$} ? $1 : '.';
    if ( !-d $dir && !eval { File::Path::make_path($dir); 1 } ) {
        return ( 0, "cannot create $dir: $!" );
    }
    my $start = Time::HiRes::time();
    while ( !mkdir($guard) ) {
        if ( $! != Errno::EEXIST ) {
            return ( 0, "cannot guard $list: $!" );
        }
        my $mtime = ( stat($guard) )[9];
        if ( defined $mtime && time() - $mtime >= $GUARD_STALE ) {
            rmdir($guard);
            next;
        }
        if ( Time::HiRes::time() - $start >= $GUARD_WAIT ) {
            return ( 0, "the guard of $list is held" );
        }
        Time::HiRes::sleep($GUARD_STEP);
    }
    my @result = eval { _on_lines( $list, $code ) };
    my $error  = $@;
    rmdir($guard);
    if ($error) {
        return ( 0, $error =~ s/\s+\z//r );
    }
    return @result;
}

# Usage     : my ($ok, $value) = _on_lines($list, $code)
# Purpose   : with_list's body under the guard: read the lines, run the code, write them back.
# Returns   : (1, $value); dies naming the list when it cannot be read or written.
sub _on_lines
{
    my ( $list, $code ) = @_;
    my @lines;
    if ( -e $list ) {
        open( my $in, '<:encoding(UTF-8)', $list ) or die "cannot read $list: $!\n";
        @lines = grep { $_ ne '' } map { s/\r?\n\z//r } <$in>;
        close($in);
    }
    my ( $changed, $value ) = $code->( \@lines );
    if ($changed) {
        my $tmp = "$list.tmp.$$";
        open( my $out, '>:encoding(UTF-8)', $tmp ) or die "cannot write $list: $!\n";
        print {$out} map {"$_\n"} @lines;
        close($out) or die "cannot write $list: $!\n";
        rename( $tmp, $list ) or die "cannot write $list: $!\n";
    }
    return ( 1, $value );
}

# Usage     : my ($answer, $value) = lock($list, $file, $wait, { command => 'aapp plan commit', max_age => 3600, recover => sub { my ($file) = @_; ... }, notice => sub { my ($text) = @_; ... } })
# Purpose   : Leases a file to this process. A line of this process returns its token at once; a stale
#             line (holder gone, PID reused, older than max_age) runs recover on the file and goes; a
#             live holder is waited for up to $wait seconds, in growing steps, each with a notice (by
#             default a step's warning through AAPP::Logger::print_msg).
# Returns   : ('token', $token); ('timeout', 'PID <pid> (<command>)'); ('denied', $why).
sub lock
{
    my ( $list, $file, $wait, $opt ) = @_;
    $opt //= {};
    my $notice = $opt->{notice} // sub { require AAPP::Logger; AAPP::Logger::print_msg( RETURN_WARN, $_[0], 1 ) };
    my ( $waited, $step ) = ( 0, $FIRST_STEP );
    while (1) {
        my $id = identity($file);
        if ( !defined $id ) {
            return ( 'denied', -e $file ? "$file has no inode on this file system" : "cannot stat $file: $!" );
        }
        my ( $ok, $got ) = with_list( $list, sub { return _try_lock( $_[0], $id, $file, $opt ) } );
        if ( !$ok ) {
            return ( 'denied', $got );
        }
        if ( $got->{token} ) {
            if ( $got->{stale} ) {
                return _recovered( $list, $file, $got, $opt );
            }
            return ( 'token', $got->{token} );
        }
        my $holder = "PID $got->{pid} ($got->{command})";
        if ( $waited >= $wait ) {
            return ( 'timeout', $holder );
        }
        my $nap = $step > $wait - $waited ? $wait - $waited : $step;
        $notice->( sprintf( '%s is held by %s; waiting %.1fs (elapsed %.1fs).', $file, $holder, $nap, $waited ) );
        Time::HiRes::sleep($nap);
        $waited += $nap;
        $step = $step * 1.5 > $MAX_STEP ? $MAX_STEP : $step * 1.5;
    }
}

# Usage     : my ($changed, $got) = _try_lock(\@lines, $id, $file, $opt)
# Purpose   : lock's step under the guard: this process's line, a free or stale file (a new line), or
#             the live holder.
# Returns   : (changed, { token, stale (the stale line) } | { pid, command }).
sub _try_lock
{
    my ( $lines, $id, $file, $opt ) = @_;
    my $i = find( $lines, $id );
    my $stale;
    if ( defined $i ) {
        my $e = parse( $lines->[$i] );
        if ( $e->{pid} == $$ ) {
            return ( 0, { token => $e->{token} } );
        }
        if ( !is_stale( $e, $opt->{max_age} ) ) {
            return ( 0, { pid => $e->{pid}, command => $e->{command} } );
        }
        $stale = $e;
        splice( @{$lines}, $i, 1 );
    }
    my %e = ( identity => $id, token => new_token(), pid => $$, started => start_time($$) // '', acquired => time(), command => $opt->{command} // $0 );
    _state( \%e, $file );
    $e{start} = $e{hash};
    push @{$lines}, render( \%e );
    return ( 1, { token => $e{token}, stale => $stale } );
}

# Usage     : my ($answer, $value) = _recovered($list, $file, $got, $opt)
# Purpose   : After a stale line was replaced by this process's own: the caller's recovery runs on the
#             file, and the line follows the file's identity (a restore may write a new file).
# Returns   : ('token', $token); ('denied', $why) when the file is gone after recovery.
sub _recovered
{
    my ( $list, $file, $got, $opt ) = @_;
    my $old = $got->{stale}{identity};
    if ( $opt->{recover} ) {
        $opt->{recover}->( $file, $got->{stale} );
    }
    my $id = identity($file);
    my ( $ok, $why ) = with_list(
        $list,
        sub {
            my ($lines) = @_;
            my $i = find( $lines, $old ) // return ( 0, 'line gone' );
            if ( !defined $id ) {
                splice( @{$lines}, $i, 1 );
                return ( 1, 'removed' );
            }
            my $e = parse( $lines->[$i] );
            $e->{identity} = $id;
            _state( $e, $file );
            $e->{start} = $e->{hash};
            $lines->[$i] = render($e);
            return ( 1, '' );
        }
    );
    if ( !$ok ) {
        return ( 'denied', $why );
    }
    if ( $why eq 'removed' ) {
        return ( 'denied', "$file was left by a holder that is gone, and was removed" );
    }
    return ( 'token', $got->{token} );
}

# Usage     : my ($ok, $why) = check($list, $file, $token [, { state => 0 }])
# Purpose   : Whether the token holds the file, and (unless state => 0) whether the file's size, mtime
#             and content hash are those recorded at its holder's last write.
# Returns   : (1); (0, $why).
sub check
{
    my ( $list, $file, $token, $opt ) = @_;
    my $id = identity($file) // return ( 0, "cannot stat $file" );
    my ( $ok, $why ) = with_list(
        $list,
        sub {
            my ($lines) = @_;
            my $i = find( $lines, $id ) // return ( 0, "$file is not locked" );
            my $e = parse( $lines->[$i] );
            if ( $e->{token} ne $token ) {
                return ( 0, "$file is locked by PID $e->{pid} ($e->{command})" );
            }
            if ( ( $opt->{state} // 1 ) ) {
                my ( $size, $mtime ) = file_state($file);
                if ( $size ne $e->{size} || $mtime ne $e->{mtime} || file_hash($file) ne $e->{hash} ) {
                    return ( 0, "$file was changed outside its lock" );
                }
            }
            return ( 0, '' );
        }
    );
    if ( !$ok ) {
        return ( 0, $why );
    }
    return $why eq '' ? (1) : ( 0, $why );
}

# Usage     : my $ok = stamp($list, $file, $token)
# Purpose   : Records the file's present size, mtime, content hash and folder on the holder's line,
#             after its write (the start hash stays as it was when the file was locked).
# Returns   : 1; 0 when the token does not hold the file.
sub stamp
{
    my ( $list, $file, $token ) = @_;
    my $id = identity($file) // return 0;
    my ( $ok, $done ) = with_list(
        $list,
        sub {
            my ($lines) = @_;
            my $i = find( $lines, $id ) // return ( 0, 0 );
            my $e = parse( $lines->[$i] );
            return ( 0, 0 ) if $e->{token} ne $token;
            _state( $e, $file );
            $lines->[$i] = render($e);
            return ( 1, 1 );
        }
    );
    return $ok && $done ? 1 : 0;
}

# Usage     : my ($state, $pid, $command) = status($list, $file)
# Purpose   : Whether a file is locked, and by whom.
# Returns   : ('free'); ('locked', $pid, $command); ('denied', $why).
sub status
{
    my ( $list, $file ) = @_;
    my $id = identity($file) // return ( 'denied', "cannot stat $file" );
    my ( $ok, $e ) = with_list( $list, sub { my $i = find( $_[0], $id ); return ( 0, defined $i ? parse( $_[0][$i] ) : undef ) } );
    if ( !$ok ) {
        return ( 'denied', $e );
    }
    return defined $e ? ( 'locked', $e->{pid}, $e->{command} ) : ('free');
}

# Usage     : my $entry = line_of($list, $identity)
# Purpose   : The line of an identity, as fields (for a lent lease's check).
# Returns   : Hash ref, or undef when there is none or the list cannot be read.
sub line_of
{
    my ( $list, $id ) = @_;
    my ( $ok, $e ) = with_list( $list, sub { my $i = find( $_[0], $id ); return ( 0, defined $i ? parse( $_[0][$i] ) : undef ) } );
    return $ok ? $e : undef;
}

# Usage     : my $ok = release($list, $identity, $token)
# Purpose   : Removes the identity's line when the token matches (the file may be gone).
# Returns   : 1 when removed; 0 otherwise.
sub release
{
    my ( $list, $id, $token ) = @_;
    my ( $ok, $done ) = with_list(
        $list,
        sub {
            my ($lines) = @_;
            my $i = find( $lines, $id ) // return ( 0, 0 );
            return ( 0, 0 ) if parse( $lines->[$i] )->{token} ne $token;
            splice( @{$lines}, $i, 1 );
            return ( 1, 1 );
        }
    );
    return $ok && $done ? 1 : 0;
}

# Usage     : my $ok = refresh($list, $identity, $token)
# Purpose   : Sets the line's acquired time to now (the maximum age counts from a hook hand-over).
# Returns   : 1; 0 when the token does not hold the identity.
sub refresh
{
    my ( $list, $id, $token ) = @_;
    my ( $ok, $done ) = with_list(
        $list,
        sub {
            my ($lines) = @_;
            my $i = find( $lines, $id ) // return ( 0, 0 );
            my $e = parse( $lines->[$i] );
            return ( 0, 0 ) if $e->{token} ne $token;
            $e->{acquired} = time();
            $lines->[$i] = render($e);
            return ( 1, 1 );
        }
    );
    return $ok && $done ? 1 : 0;
}

# Usage     : if ( is_stale(\%entry, $max_age) ) { ... }
# Purpose   : A line whose holder is gone (kill 0 fails, not with EPERM), whose PID now names another
#             process (another start time), or older than $max_age seconds (when given).
# Returns   : 1 or 0.
sub is_stale
{
    my ( $e, $max_age ) = @_;
    if ( !alive( $e->{pid} ) ) {
        return 1;
    }
    if ( $e->{started} ne '' ) {
        my $now = start_time( $e->{pid} );
        if ( defined $now && $now ne $e->{started} ) {
            return 1;
        }
    }
    if ( defined $max_age && $max_age ne '' && time() - $e->{acquired} >= $max_age ) {
        return 1;
    }
    return 0;
}

# Usage     : if ( alive($pid) ) { ... }
# Purpose   : A process lives: kill 0 succeeds, or fails with EPERM (it belongs to another user).
# Returns   : 1 or 0.
sub alive
{
    my ($pid) = @_;
    if ( !defined $pid || $pid !~ /^[0-9]+$/ || $pid == 0 ) {
        return 0;
    }
    if ( kill( 0, $pid ) ) {
        return 1;
    }
    return $! == Errno::EPERM ? 1 : 0;
}

# Usage     : my $started = start_time($pid)
# Purpose   : When a process started, from the system: /proc/<pid>/stat field 22 (Linux), else
#             'ps -o lstart=' (macOS, the BSDs).
# Returns   : The start time as text; undef when it cannot be read.
sub start_time
{
    my ($pid) = @_;
    if ( -r "/proc/$pid/stat" ) {
        open( my $fh, '<', "/proc/$pid/stat" ) or return;
        my $text = do { local $/; <$fh> } // '';
        close($fh);
        # Field 2 (the command) is in parentheses and may hold spaces: count from after it.
        my ($rest) = $text =~ /\)\s(.*)$/s or return;
        my @f = split( ' ', $rest );
        return $f[19];
    }
    if ( -d '/proc' && -e '/proc/self/stat' ) {
        return;
    }
    my $out = qx(ps -o lstart= -p $pid 2>/dev/null) // '';
    $out =~ s/^\s+|\s+$//g;
    return $out eq '' ? undef : $out;
}

# Usage     : my ($size, $mtime) = file_state($file)
# Purpose   : A file's byte size and sub-second modification time.
# Returns   : Both as text ('' when the file cannot be stat-ed).
sub file_state
{
    my ($file) = @_;
    my @st = Time::HiRes::stat($file);
    if ( !@st ) {
        return ( '', '' );
    }
    return ( $st[7], sprintf( '%.6f', $st[9] ) );
}

# Usage     : my $hash = file_hash($file)
# Purpose   : A file's SHA-256, over its bytes.
# Returns   : The hex digest ('' when the file cannot be read).
sub file_hash
{
    my ($file) = @_;
    open( my $fh, '<:raw', $file ) or return '';
    my $sha = Digest::SHA->new(256);
    $sha->addfile($fh);
    close($fh);
    return $sha->hexdigest;
}

# Usage     : my $token = new_token()
# Purpose   : A random, unique token for a granted lock.
# Returns   : The token (hex).
sub new_token
{
    my $bytes = '';
    if ( open( my $fh, '<:raw', '/dev/urandom' ) ) {
        read( $fh, $bytes, 16 );
        close($fh);
    }
    if ( length($bytes) < 16 ) {
        $bytes = join( '', map { chr( int( rand(256) ) ) } 1 .. 16 );
    }
    return unpack( 'H*', $bytes ) . sprintf( '%x%x', $$, int( Time::HiRes::time() * 1e6 ) );
}

# Usage     : _state(\%entry, $file)
# Purpose   : Sets an entry's size, mtime, content hash and folder from the file.
# Returns   : The entry.
sub _state
{
    my ( $e, $file ) = @_;
    @{$e}{qw(size mtime)} = file_state($file);
    $e->{hash} = file_hash($file);
    $e->{folder} = $file =~ m{^(.*)/[^/]*$} ? $1 : '.';
    return $e;
}

1;
