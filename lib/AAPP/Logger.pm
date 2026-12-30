package AAPP::Logger;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Basename ();
use POSIX ();
use Fcntl qw(:flock);
use AAPP::Constants qw(LOG_KEY VERBOSITY_KEY DEFAULT_VERBOSITY RETURN_OK RETURN_WARN RETURN_FAIL %EXIT_FOR SYSTEM_LOG_FILE SYSTEM_GROUP);
use AAPP::Config ();
use AAPP::Paths ();

our $verbosity = DEFAULT_VERBOSITY;
our $to_stderr = 0;
our $command   = '';
our @EVENTS    = ();
our $SEQ       = 0;
our $HAVE_JSON;

# Whether the warning about the log itself was given, and the name of the user, read once.
our $warned = 0;
our $user;

# Usage     : AAPP::Logger::log_event('commits', 'plans', { subject => $subj, paths => \@paths, sha => $sha })
# Purpose   : Records a structured event with seq, pid, UTC timestamp (AAPP::JSON::utc_now), command,
#             event, and data in @EVENTS, and appends it as JSON behind the tag [ EVENT  ] to log_file(),
#             when there is one. A log that cannot be written is a warning, once.
# Returns   : 1
sub log_event
{
    my ( $command, $event, $data ) = @_;
    $data //= {};
    $HAVE_JSON //= do { require AAPP::JSON; 1 };
    my $stamp    = AAPP::JSON::utc_now();
    my $seq      = ++$SEQ;
    my $pid      = $$;
    my $enc_data = AAPP::JSON::encode( $data );
    my ( $rc, $decoded ) = AAPP::JSON::decode( $enc_data );
    my $snapshot = ( $rc && defined $decoded ) ? $decoded : { %$data };
    my $record   = {
        timestamp => $stamp,
        seq       => $seq,
        pid       => $pid,
        command   => $command,
        event     => $event,
        data      => $snapshot,
    };
    push @EVENTS, $record;
    my $file = log_file() // return 1;
    my $json = AAPP::JSON::json_obj(
        timestamp => AAPP::JSON::json_str( $stamp ),
        seq       => AAPP::JSON::json_num( $seq ),
        pid       => AAPP::JSON::json_num( $pid ),
        command   => AAPP::JSON::json_str( $command ),
        event     => AAPP::JSON::json_str( $event ),
        data      => $enc_data,
    );
    _append( $file, log_entry( $stamp, sprintf( '[ %-6s ] %s', 'EVENT', $json ) ) ) or _warn_not_written();
    return 1;
}

# Usage     : AAPP::Logger::clear_events()
# Purpose   : Clears the in-memory event registry.
# Returns   : 1
sub clear_events
{
    @EVENTS = ();
    $SEQ    = 0;
    return 1;
}

# Usage     : AAPP::Logger::print_msg($rc, $message, $level)
# Purpose   : The one printer of a message: [ TAG ] [ <command> ] <message>, the tag from the rc, printed
#             and logged when $level (0 the final message, 1 a step) is within $verbosity. ERROR and WARN go
#             to STDERR, NOTICE and INFO to STDOUT; every line to STDERR under json ($to_stderr).
# Returns   : 1
sub print_msg
{
    my ( $rc, $message, $level ) = @_;
    my $tag = tag_of( $rc, $level );
    if ( !defined $message || $message eq '' || $level > $verbosity ) {
        return 1;
    }
    my $line = message_line( $tag, $message );
    my $fh   = ( $to_stderr || $tag eq 'ERROR' || $tag eq 'WARN' ) ? \*STDERR : \*STDOUT;
    utf8_layer($fh);
    print {$fh} "$line\n";
    log_output($line) or _warn_not_written();
    return 1;
}

# Usage     : my $tag = tag_of($rc, $level)
# Purpose   : The tag a return number prints with: ERROR for a failure, WARN for RETURN_WARN, NOTICE at
#             level 0 and INFO at level 1 for RETURN_OK. An undeclared rc or level is a defect: it dies.
# Returns   : The tag.
sub tag_of
{
    my ( $rc, $level ) = @_;
    if ( !defined $rc || !exists $EXIT_FOR{$rc} ) {
        die( "AAPP: print_msg was given the undeclared rc '" . ( $rc // 'undef' ) . "'" );
    }
    if ( !defined $level || ( $level ne '0' && $level ne '1' ) ) {
        die( "AAPP: print_msg was given the level '" . ( $level // 'undef' ) . "'; it takes 0 or 1" );
    }
    if ( $rc == RETURN_OK ) {
        return $level == 0 ? 'NOTICE' : 'INFO';
    }
    if ( $rc == RETURN_WARN ) {
        return 'WARN';
    }
    return 'ERROR';
}

# Usage     : my $line = message_line('NOTICE', 'Plan P-7 frozen.')
# Purpose   : The printed line: the tag, then the command running ($command, when one is), then the text.
# Returns   : The line.
sub message_line
{
    my ( $tag, $message ) = @_;
    my $where = $command ne '' ? "[ $command ] " : '';
    return sprintf( "[ %-6s ] %s%s", $tag, $where, $message );
}

# Usage     : my ($rc, $level) = AAPP::Logger::verbosity_setting()
# Purpose   : Reads aapp.verbosity: 0 prints and logs the final message only, 1 every step too.
# Returns   : (RETURN_OK, 0 or 1), DEFAULT_VERBOSITY when unset; (RETURN_FAIL, $message) for another value.
sub verbosity_setting
{
    my $v = AAPP::Config::get(VERBOSITY_KEY);
    if ( !defined $v ) {
        return ( RETURN_OK, DEFAULT_VERBOSITY );
    }
    if ( $v ne '0' && $v ne '1' ) {
        return ( RETURN_FAIL, VERBOSITY_KEY . " is '$v'; it takes 0 or 1." );
    }
    return ( RETURN_OK, $v );
}

# Usage     : AAPP::Logger::hook_start('pre-commit')
# Purpose   : A hook's run begins: its lines name the hook, aapp.verbosity sets what prints (a value it
#             cannot take is a warning step and the default stands), and what is wrong with the settings
#             (AAPP::Config::check) is said once, as a step's line.
# Returns   : 1
sub hook_start
{
    my ($name) = @_;
    $command = $name;
    my ( $rc, $level ) = verbosity_setting();
    if ( $rc != RETURN_OK ) {
        print_msg( RETURN_WARN, $level, 1 );
    } else {
        $verbosity = $level;
    }
    print_msg( AAPP::Config::check(), 1 );
    return 1;
}

# Usage     : return AAPP::Logger::hook_refuse('[Pre-Commit] …', @lines)
# Purpose   : A hook's refusal as its final message: the first line, then the others indented under it.
# Returns   : 1, the hook's exit code.
sub hook_refuse
{
    my ( $first, @rest ) = @_;
    print_msg( RETURN_FAIL, join( "\n", $first, map {"   $_"} @rest ), 0 );
    return 1;
}

# Usage     : if ( AAPP::Logger::terminal() ) { ... }
# Purpose   : Tells whether a person can answer on standard input.
# Returns   : 1 or 0.
sub terminal
{
    return -t STDIN ? 1 : 0;
}

# Usage     : my ( $rc, $answer ) = AAPP::Logger::ask('Enter plan title or slug: ', @view)
# Purpose   : Asks a person: the view lines, then the question as given, untagged on STDOUT (STDERR
#             under json) at any verbosity, then one line read. Nothing is logged.
# Returns   : (RETURN_OK, the answer trimmed, '' at end of input); (RETURN_FAIL, '') without a terminal.
sub ask
{
    my ( $question, @view ) = @_;
    if ( !terminal() ) {
        return ( RETURN_FAIL, '' );
    }
    my $fh = $to_stderr ? \*STDERR : \*STDOUT;
    utf8_layer($fh);
    print {$fh} map {"$_\n"} @view;
    print {$fh} $question;
    $fh->flush();
    my $answer = <STDIN> // '';
    $answer =~ s/^\s+|\s+$//g;
    return ( RETURN_OK, $answer );
}

# Usage     : my ( $rc, $yes ) = AAPP::Logger::confirm('Abort group P-9?', 0, @view)
# Purpose   : A yes/no question: the hint after it shows the default's letter capitalised ([Y/n] for
#             yes, [y/N] for no). y or Y is yes, n or N no, a bare Enter the default, anything else no.
# Returns   : (RETURN_OK, 1 or 0); (RETURN_FAIL, '') without a terminal.
sub confirm
{
    my ( $question, $default, @view ) = @_;
    my ( $rc, $answer ) = ask( $question . ( $default ? ' [Y/n] ' : ' [y/N] ' ), @view );
    if ( $rc != RETURN_OK ) {
        return ( $rc, '' );
    }
    if ( $answer eq '' ) {
        return ( RETURN_OK, $default ? 1 : 0 );
    }
    return ( RETURN_OK, $answer =~ /^y$/i ? 1 : 0 );
}

# Usage     : utf8_layer(\*STDERR)
# Purpose   : Gives an output handle a UTF-8 layer when it has none, so a non-ASCII message prints
#             without a 'Wide character' warning in a library call as in a command (#280).
# Returns   : 1
sub utf8_layer
{
    my ($fh) = @_;
    if ( !grep { /^(?:utf8|encoding)/ } PerlIO::get_layers( $fh, output => 1 ) ) {
        binmode( $fh, ':encoding(UTF-8)' );
    }
    return 1;
}

# Usage     : AAPP::Logger::log_output($line)
# Purpose   : Appends a printed line to the log file, when there is one, as one entry (log_entry). The log
#             holds no emoji: symbols and their joiners are dropped, letters of every language kept.
# Returns   : 1, or 0 when the log file cannot be written ($! says why).
sub log_output
{
    my ($line) = @_;
    my $file = log_file() // return 1;
    my $text = $line =~ s/[\p{So}\x{200D}\x{20E3}\x{FE0E}\x{FE0F}]+ *//gr;
    require AAPP::JSON;
    return _append( $file, log_entry( AAPP::JSON::utc_now(), $text ) );
}

# Usage     : my $entry = log_entry($stamp, '[ NOTICE ] [ plan:commit ] P-268 committed')
# Purpose   : One entry of the log: time (UTC), repository, user and process, none holding a space, then
#             the text; a line break in the text is written as \n, so an entry is one line.
# Returns   : The entry, without its line end.
sub log_entry
{
    my ( $stamp, $text ) = @_;
    $user //= ( eval { getpwuid($>) } // $> ) =~ s/\s/-/gr;
    $text =~ s/\s+\z//;
    $text =~ s/\r?\n/\\n/g;
    $text =~ s/\r/\\r/g;
    return join( ' ', $stamp, AAPP::Paths::repository_name(), $user, $$, $text );
}

# Usage     : _append($file, $entry) or …
# Purpose   : Adds one entry to the log in a single write, under a lock on the open file, so writers do not
#             mix; the file is opened for each entry. A link in its place is not opened.
# Returns   : 1, or 0 with $! set.
sub _append
{
    my ( $file, $entry ) = @_;
    if ( -l $file ) {
        $! = POSIX::ELOOP();
        return 0;
    }
    my $nofollow = eval { Fcntl::O_NOFOLLOW() } // 0;
    sysopen( my $fh, $file, Fcntl::O_WRONLY() | Fcntl::O_APPEND() | Fcntl::O_CREAT() | $nofollow ) or return 0;
    my $bytes = "$entry\n";
    utf8::encode($bytes);
    flock( $fh, LOCK_EX ) or return 0;
    my $written = syswrite( $fh, $bytes );
    return 0 if !defined $written || $written != length($bytes);
    return close($fh) ? 1 : 0;
}

# Usage     : AAPP::Logger::log_file()
# Purpose   : Where the log goes. On a system install: the system's one file, or what the system main.conf
#             names. On a home install aapp.logFile: a main.conf names any path, git config one in the git
#             folder. A relative path is taken from the repository's common git dir.
# Returns   : Absolute path; undef without a log, and for a command that changes the system kit as root
#             ($AAPP::Config::system_only).
sub log_file
{
    return if $AAPP::Config::system_only;
    my $file  = AAPP::Config::get(LOG_KEY);
    my $level = AAPP::Config::source(LOG_KEY) // '';
    if ( $level !~ /^system:/ && AAPP::Paths::system_installed() ) {
        return AAPP::Paths::sys_log_dir() . '/' . SYSTEM_LOG_FILE;
    }
    return if !defined $file || $file eq '';
    if ( $file !~ m{^/} ) {
        my $common = AAPP::Paths::resolve()->{common_dir} // return;
        $file = "$common/$file";
    }
    $file = AAPP::Paths::path_bytes($file);
    return $file if $level =~ /^(?:system|user):/ || _in_git_dir($file);
    _warn_once( LOG_KEY . " names $file, which is not in the repository's git folder; only a main.conf may name another place. Nothing is logged." );
    return;
}

# Usage     : if ( _in_git_dir($file) ) { ... }
# Purpose   : Whether a file lies in the repository's common git dir, by the real path of its folder.
# Returns   : 1 or 0.
sub _in_git_dir
{
    my ($file) = @_;
    my ( $dir, $top ) = map { defined $_ ? Cwd::realpath( AAPP::Paths::path_bytes($_) ) : undef } File::Basename::dirname($file), AAPP::Paths::resolve()->{common_dir};
    return defined $dir && defined $top && index( "$dir/", "$top/" ) == 0 ? 1 : 0;
}

# Usage     : _warn_not_written()
# Purpose   : Says that the log cannot be written ($!), on a system install naming the group that writes it.
# Returns   : 1
sub _warn_not_written
{
    my $why   = "$!";
    my $group = AAPP::Paths::system_installed() ? " Members of the group '" . SYSTEM_GROUP . "' write it." : '';
    return _warn_once( 'Cannot write the log ' . ( log_file() // '' ) . " ($why); nothing is logged.$group" );
}

# Usage     : _warn_once($text)
# Purpose   : A warning about the log itself, on STDERR alone, the first time only: the command goes on.
# Returns   : 1
sub _warn_once
{
    my ($text) = @_;
    return 1 if $warned++;
    utf8_layer( \*STDERR );
    print {*STDERR} message_line( 'WARN', $text ) . "\n";
    return 1;
}

1;
