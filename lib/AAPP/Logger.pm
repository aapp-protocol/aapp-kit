package AAPP::Logger;

use strict;
use warnings;
use utf8;
use 5.026;

use POSIX ();
use Fcntl qw(:flock);
use AAPP::Constants qw(LOG_KEY VERBOSITY_KEY DEFAULT_VERBOSITY RETURN_OK RETURN_WARN RETURN_FAIL %EXIT_FOR);
use AAPP::Config ();
use AAPP::Paths ();

our $verbosity = DEFAULT_VERBOSITY;
our $to_stderr = 0;
our $command   = '';
our @EVENTS    = ();
our $SEQ       = 0;
our $HAVE_JSON;

# Usage     : AAPP::Logger::log_event('commits', 'plans', { subject => $subj, paths => \@paths, sha => $sha })
# Purpose   : Records a structured event with seq, pid, UTC timestamp (AAPP::JSON::utc_now), command,
#             event, and data in @EVENTS, and appends an [EVENT] JSON line via AAPP::JSON::json_obj + encode
#             to log_file() when aapp.logFile is configured.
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
    my $fh;
    if ( !open( $fh, '>>:encoding(UTF-8)', $file ) ) {
        die "System: Cannot append to '$file': $!\n";
    }
    flock( $fh, LOCK_EX );
    printf {$fh} "%s [EVENT] %s\n", $stamp, $json;
    flock( $fh, LOCK_UN );
    close($fh) or die "System: Cannot close '$file': $!\n";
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
    log_output($line);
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
# Purpose   : Appends the time, then the printed line, to the log file when aapp.logFile is set.
#             The log holds no emoji: symbols and their joiners are dropped, letters of every language kept.
# Returns   : 1, or 0 when the log file cannot be written.
sub log_output
{
    my ($line) = @_;
    my $file = log_file() // return 1;
    my $text = $line =~ s/[\p{So}\x{200D}\x{20E3}\x{FE0E}\x{FE0F}]//gr;
    $text =~ s/ {2,}/ /g;
    open( my $fh, '>>:encoding(UTF-8)', $file ) or return 0;
    printf {$fh} "%s %s\n", POSIX::strftime( '%Y-%m-%d %H:%M:%S', localtime ), $text;
    close($fh) or return 0;
    return 1;
}

# Usage     : my $file = AAPP::Logger::log_file()
# Purpose   : Resolves aapp.logFile; a relative path is taken from the repository's common git dir.
# Returns   : Absolute path, or undef when no log file is configured.
sub log_file
{
    my $file = AAPP::Config::get(LOG_KEY);
    return if !defined $file || $file eq '';
    return $file if $file =~ m{^/};
    my $common = AAPP::Paths::resolve()->{common_dir} // return;
    return "$common/$file";
}

1;
