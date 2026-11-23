package AAPP::T::Core::LockBroker;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path  ();
use POSIX       ();
use Time::HiRes ();
use AAPP::Tests ();
use AAPP::LockBroker ();

# Each test_<name> sub is described by its line in lib/docs/core/lock_broker.md. Run alone: prove -l t/core/lock_broker.t
# The broker is plain Perl: the tests call it in the test process, and fork a second process where one is needed.

# Usage     : my ($list, $file) = place($self, 'name')
# Purpose   : A fresh folder in the scratch space with a lock list path and one file to lock.
# Returns   : (list path, file path).
sub place
{
    my ( $self, $name ) = @_;
    my $dir = "$self->{scratch}/lb-$name-$$";
    File::Path::remove_tree($dir);
    File::Path::make_path("$dir/files");
    AAPP::Tests::write_text( "$dir/files/plan.md", "text\n" );
    return ( "$dir/locker/plans", "$dir/files/plan.md" );
}

# Usage     : my @lines = lines($list)
# Purpose   : A lock list's lines.
# Returns   : The lines ('' list when the file is missing).
sub lines
{
    my ($list) = @_;
    return () if !-f $list;
    return grep { $_ ne '' } split( /\n/, AAPP::Tests::read_text($list) );
}

# Usage     : write_line($list, %fields)
# Purpose   : Writes one lock line by hand (a holder of another process).
# Returns   : 1
sub write_line
{
    my ( $list, %e ) = @_;
    File::Path::make_path( $list =~ s{/[^/]*\z}{}r );
    AAPP::Tests::write_text( $list, AAPP::LockBroker::render( { token => 'other', size => '', mtime => '', folder => '.', command => 'holder', started => '', acquired => time(), %e } ) . "\n" );
    return 1;
}

# Usage     : my $pid = dead_pid()
# Purpose   : The PID of a process that has exited.
# Returns   : The PID.
sub dead_pid
{
    my $pid = fork() // die "cannot fork: $!\n";
    POSIX::_exit(0) if $pid == 0;
    waitpid( $pid, 0 );
    return $pid;
}

# Usage     : my $pid = holder($file_ready, $list, $file, $seconds)
# Purpose   : A child process that locks the file as 'holder-cmd', touches $file_ready, and holds the
#             lock for $seconds.
# Returns   : The child's PID, once it holds the lock.
sub holder
{
    my ( $ready, $list, $file, $seconds ) = @_;
    my $pid = fork() // die "cannot fork: $!\n";
    if ( $pid == 0 ) {
        my ( $answer ) = AAPP::LockBroker::lock( $list, $file, 0, { command => 'holder-cmd' } );
        AAPP::Tests::write_text( $ready, $answer );
        Time::HiRes::sleep($seconds);
        POSIX::_exit(0);
    }
    my $until = time() + 10;
    Time::HiRes::sleep(0.02) while !-s $ready && time() < $until;
    return $pid;
}

sub test_lookup_by_identity_prefix
{
    my ($self) = @_;
    my @lines = map { AAPP::LockBroker::render( { identity => $_, token => "t$_", pid => 1, command => 'c' } ) } qw(1:100 1:10 2:1 1:1 3:1);
    $self->eq_or_die( AAPP::LockBroker::find( \@lines, '1:1' ),  3, 'the identity 1:1 is found, not 1:100 or 1:10 that it prefixes' );
    $self->eq_or_die( AAPP::LockBroker::find( \@lines, '1:10' ), 1, 'the identity 1:10 is found' );
    $self->true_or_die( !defined AAPP::LockBroker::find( \@lines, '9:9' ), 'an unknown identity is not found' );
    my $e = AAPP::LockBroker::parse( $lines[3] );
    $self->eq_or_die( $e->{identity} . '/' . $e->{token}, '1:1/t1:1', 'a line parses back, identity first' );
    $self->true_or_die( !defined AAPP::LockBroker::parse('not a lock line'), 'another line is not a lock line' );
    return 1;
}

sub test_list_guard_concurrent_changes
{
    my ($self) = @_;
    my ($list) = place( $self, 'guard' );
    my @kids;
    foreach my $k ( 1 .. 3 ) {
        my $pid = fork() // die "cannot fork: $!\n";
        if ( $pid == 0 ) {
            foreach my $n ( 1 .. 25 ) {
                my ($ok) = AAPP::LockBroker::with_list( $list, sub { push @{ $_[0] }, AAPP::LockBroker::render( { identity => "$k:$n", token => 'x', pid => $$, command => 'c' } ); return ( 1, 1 ) } );
                POSIX::_exit(1) if !$ok;
            }
            POSIX::_exit(0);
        }
        push @kids, $pid;
    }
    my $failed = 0;
    foreach my $pid (@kids) { waitpid( $pid, 0 ); $failed++ if $? != 0; }
    $self->eq_or_die( $failed, 0, 'every process got the guard' );
    $self->eq_or_die( scalar( lines($list) ), 75, 'every change landed: no process overwrote another' );
    $self->true_or_die( !-e "$list.guard", 'the guard is gone' );
    return 1;
}

sub test_lock_grants_a_token
{
    my ($self) = @_;
    my ( $list, $file ) = place( $self, 'grant' );
    my ( $answer, $token ) = AAPP::LockBroker::lock( $list, $file, 0, { command => 'aapp plan commit' } );
    $self->eq_or_die( $answer, 'token', 'a free file is granted' );
    $self->true_or_die( length($token) >= 32, 'with a random token', $token );
    my @l = lines($list);
    $self->eq_or_die( scalar(@l), 1, 'one line is recorded' );
    my $id = AAPP::LockBroker::identity($file);
    $self->eq_or_die( index( $l[0], "$id · $token · " ), 0, 'identity first, then the token', $l[0] );
    my $e = AAPP::LockBroker::parse( $l[0] );
    $self->eq_or_die( $e->{pid},     $$,                 'the holder PID' );
    $self->eq_or_die( $e->{command}, 'aapp plan commit', 'its command' );
    $self->eq_or_die( $e->{size},    5,                  'the file size' );
    return 1;
}

sub test_lock_waits_then_times_out_naming_holder
{
    my ($self) = @_;
    my ( $list, $file ) = place( $self, 'wait' );
    my $ready = "$self->{scratch}/lb-ready-$$";
    unlink($ready);
    my $pid = holder( $ready, $list, $file, 5 );
    my @notices;
    my $t0 = Time::HiRes::time();
    my ( $answer, $who ) = AAPP::LockBroker::lock( $list, $file, 1, { command => 'second', notice => sub { push @notices, $_[0] } } );
    my $took = Time::HiRes::time() - $t0;
    kill( 'TERM', $pid );
    waitpid( $pid, 0 );
    $self->eq_or_die( $answer, 'timeout', 'a live holder makes the second wait and time out' );
    $self->eq_or_die( $who, "PID $pid (holder-cmd)", 'naming the holder' );
    $self->true_or_die( $took >= 1 && $took < 3, 'at the limit', $took );
    $self->true_or_die( @notices >= 1 && index( $notices[0], "held by PID $pid (holder-cmd); waiting" ) >= 0, 'with a waiting notice', join( "\n", @notices ) );
    return 1;
}

sub test_lock_reentrant_in_process
{
    my ($self) = @_;
    my ( $list, $file ) = place( $self, 'again' );
    my ( undef, $one ) = AAPP::LockBroker::lock( $list, $file, 0 );
    my ( $answer, $two ) = AAPP::LockBroker::lock( $list, $file, 0 );
    $self->eq_or_die( $answer, 'token', 'the holder locks again at once' );
    $self->eq_or_die( $two,    $one,    'with its own token' );
    $self->eq_or_die( scalar( lines($list) ), 1, 'still one line' );
    return 1;
}

sub test_stale_dead_holder_recovered
{
    my ($self) = @_;
    my ( $list, $file ) = place( $self, 'dead' );
    my $gone = dead_pid();
    write_line( $list, identity => AAPP::LockBroker::identity($file), pid => $gone );
    my @recovered;
    my ( $answer, $token ) = AAPP::LockBroker::lock( $list, $file, 0, { recover => sub { push @recovered, $_[0] } } );
    $self->eq_or_die( $answer, 'token', 'a gone holder does not keep the file' );
    $self->eq_or_die( "@recovered", $file, 'the recovery runs on the file' );
    my @l = lines($list);
    $self->eq_or_die( scalar(@l), 1, 'the stale line is replaced' );
    $self->eq_or_die( AAPP::LockBroker::parse( $l[0] )->{token}, $token, 'by this process\'s line' );
    return 1;
}

sub test_stale_reused_pid_recovered
{
    my ($self) = @_;
    my ( $list, $file ) = place( $self, 'reused' );
    my $live = getppid();
    if ( !defined AAPP::LockBroker::start_time($live) ) {
        $self->true_or_die( 1, 'no start time on this system: the other rules apply' );
        return 1;
    }
    write_line( $list, identity => AAPP::LockBroker::identity($file), pid => $live, started => 'another-start' );
    my $recovered = 0;
    my ($answer) = AAPP::LockBroker::lock( $list, $file, 0, { recover => sub { $recovered++ } } );
    $self->eq_or_die( $answer,    'token', 'a live PID with another start time is no longer the holder' );
    $self->eq_or_die( $recovered, 1,       'the file is recovered' );
    return 1;
}

sub test_stale_max_age_recovered
{
    my ($self) = @_;
    my ( $list, $file ) = place( $self, 'age' );
    my $live = getppid();
    write_line( $list, identity => AAPP::LockBroker::identity($file), pid => $live, started => AAPP::LockBroker::start_time($live) // '', acquired => time() - 100 );
    my ($answer) = AAPP::LockBroker::lock( $list, $file, 0, { max_age => 50, recover => sub { } } );
    $self->eq_or_die( $answer, 'token', 'a line older than the maximum age is stale' );
    return 1;
}

sub test_live_holder_kept
{
    my ($self) = @_;
    my ( $list, $file ) = place( $self, 'live' );
    my $live = getppid();
    write_line( $list, identity => AAPP::LockBroker::identity($file), pid => $live, started => AAPP::LockBroker::start_time($live) // '', acquired => time() - 10 );
    my $recovered = 0;
    my ( $answer, $who ) = AAPP::LockBroker::lock( $list, $file, 0, { max_age => 3600, recover => sub { $recovered++ } } );
    $self->eq_or_die( $answer,    'timeout',             'a live holder within the age keeps the file' );
    $self->eq_or_die( $who,       "PID $live (holder)", 'naming it' );
    $self->eq_or_die( $recovered, 0,                     'nothing is recovered' );
    return 1;
}

sub test_check_refuses_wrong_token_and_changed_state
{
    my ($self) = @_;
    my ( $list, $file ) = place( $self, 'check' );
    my ( undef, $token ) = AAPP::LockBroker::lock( $list, $file, 0 );
    my ($ok) = AAPP::LockBroker::check( $list, $file, $token );
    $self->eq_or_die( $ok, 1, 'the holder\'s token passes' );
    my ( $bad, $why ) = AAPP::LockBroker::check( $list, $file, 'wrong' );
    $self->eq_or_die( $bad, 0, 'a wrong token fails' );
    $self->true_or_die( index( $why, "locked by PID $$" ) >= 0, 'naming the holder', $why );
    AAPP::Tests::write_text( $file, "text and more\n" );
    ( $ok, $why ) = AAPP::LockBroker::check( $list, $file, $token );
    $self->eq_or_die( $ok, 0, 'a changed size fails' );
    $self->true_or_die( index( $why, 'changed outside its lock' ) >= 0, 'saying so', $why );
    ($ok) = AAPP::LockBroker::check( $list, $file, $token, { state => 0 } );
    $self->eq_or_die( $ok, 1, 'the state test can be skipped (a lent lease)' );
    $self->eq_or_die( AAPP::LockBroker::stamp( $list, $file, $token ), 1, 'the holder stamps its write' );
    ($ok) = AAPP::LockBroker::check( $list, $file, $token );
    $self->eq_or_die( $ok, 1, 'and passes again' );
    my $mtime = ( stat($file) )[9];
    utime( $mtime + 7, $mtime + 7, $file );
    ($ok) = AAPP::LockBroker::check( $list, $file, $token );
    $self->eq_or_die( $ok, 0, 'a changed mtime with the same size fails' );
    return 1;
}

sub test_check_compares_content
{
    my ($self) = @_;
    my ( $list, $file ) = place( $self, 'content' );
    my $at_lock = AAPP::LockBroker::file_hash($file);
    my ( undef, $token ) = AAPP::LockBroker::lock( $list, $file, 0 );
    my $line = AAPP::LockBroker::line_of( $list, AAPP::LockBroker::identity($file) );
    $self->eq_or_die( $line->{start}, $at_lock, 'the line holds the start hash from lock' );
    $self->eq_or_die( $line->{hash},  $at_lock, 'and the last-write hash' );
    AAPP::Tests::write_text( $file, "tex2\n" );
    $self->eq_or_die( AAPP::LockBroker::stamp( $list, $file, $token ), 1, 'the holder stamps its write' );
    $line = AAPP::LockBroker::line_of( $list, AAPP::LockBroker::identity($file) );
    $self->eq_or_die( $line->{start}, $at_lock, 'the start hash stays as it was at lock' );
    my ( $size, $mtime ) = ( -s $file, ( Time::HiRes::stat($file) )[9] );
    AAPP::Tests::write_text( $file, "tex3\n" );
    Time::HiRes::utime( $mtime, $mtime, $file );
    $self->eq_or_die( -s $file, $size, 'the same size' );
    my ( $ok, $why ) = AAPP::LockBroker::check( $list, $file, $token );
    $self->eq_or_die( $ok, 0, 'other content with the same size and mtime fails' );
    $self->true_or_die( index( $why // '', 'changed outside its lock' ) >= 0, 'saying so', $why );
    return 1;
}

sub test_release_by_identity_after_removal
{
    my ($self) = @_;
    my ( $list, $file ) = place( $self, 'release' );
    my ( undef, $token ) = AAPP::LockBroker::lock( $list, $file, 0 );
    my $id = AAPP::LockBroker::identity($file);
    unlink($file);
    $self->eq_or_die( AAPP::LockBroker::release( $list, $id, 'wrong' ), 0, 'a wrong token releases nothing' );
    $self->eq_or_die( scalar( lines($list) ), 1, 'the line stays' );
    $self->eq_or_die( AAPP::LockBroker::release( $list, $id, $token ), 1, 'the holder releases by identity, the file gone' );
    $self->eq_or_die( scalar( lines($list) ), 0, 'the list is empty' );
    return 1;
}

sub test_refresh_resets_age
{
    my ($self) = @_;
    my ( $list, $file ) = place( $self, 'refresh' );
    my $id = AAPP::LockBroker::identity($file);
    write_line( $list, identity => $id, pid => $$, token => 'mine', acquired => time() - 500 );
    $self->eq_or_die( AAPP::LockBroker::refresh( $list, $id, 'mine' ), 1, 'the holder refreshes' );
    my $e = AAPP::LockBroker::parse( ( lines($list) )[0] );
    $self->true_or_die( time() - $e->{acquired} <= 2, 'acquired is now', $e->{acquired} );
    $self->eq_or_die( AAPP::LockBroker::refresh( $list, $id, 'other' ), 0, 'another token does not' );
    return 1;
}

sub test_access_denied_no_inode_or_list
{
    my ($self) = @_;
    my ( $list, $file ) = place( $self, 'denied' );
    my ( $answer, $why ) = AAPP::LockBroker::lock( $list, "$file.missing", 0 );
    $self->eq_or_die( $answer, 'denied', 'a missing file is denied' );
    $self->true_or_die( index( $why, 'cannot stat' ) >= 0, 'saying why', $why );
    {
        no warnings 'redefine';
        local *AAPP::LockBroker::identity = sub { return };
        ( $answer, $why ) = AAPP::LockBroker::lock( $list, $file, 0 );
    }
    $self->eq_or_die( $answer, 'denied', 'a file system without inodes is denied' );
    $self->true_or_die( index( $why, 'no inode' ) >= 0, 'saying why', $why );
    if ( $> == 0 ) {
        $self->true_or_die( 1, 'root writes anywhere: the unwritable list is not testable' );
        return 1;
    }
    my $locker = $list =~ s{/[^/]*\z}{}r;
    File::Path::make_path($locker);
    chmod( 0555, $locker ) or die "cannot chmod $locker: $!\n";
    ( $answer, $why ) = AAPP::LockBroker::lock( $list, $file, 0 );
    chmod( 0755, $locker );
    $self->eq_or_die( $answer, 'denied', 'a list that cannot be guarded is denied' );
    $self->true_or_die( index( $why, 'cannot guard' ) >= 0, 'saying why', $why );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
