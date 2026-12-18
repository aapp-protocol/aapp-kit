package AAPP::Signals;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(DEBUG_LEVEL RETURN_WARN RETURN_ERROR %EXIT_FOR);
use AAPP::Logger ();

# What an interrupt runs before the process exits, the last added first.
my @cleanups;

# Usage     : AAPP::Signals::install()
# Purpose   : Sets the kit's handlers: HUP, TERM and INT run the cleanups, a Perl warning prints through
#             print_msg, an uncaught error prints its fatal line.
# Returns   : 1
sub install
{
    $SIG{HUP} = $SIG{TERM} = $SIG{INT} = \&cleanup;

    $SIG{__WARN__} = sub
    {
        my $msg = shift;
        chomp($msg);
        AAPP::Logger::print_msg( RETURN_WARN, "[Perl::Warning] $msg", 0 );
    };

    $SIG{__DIE__} = sub
    {
        my $msg = shift;
        return if $^S;

        $msg =~ s/ at .*? line \d+\.?\n?$//s;
        $msg =~ s/\n$//;
        chomp($msg);

        $msg = "[FATAL ERROR]:[Perl] " . $msg if ( $msg !~ /^(?:AAPP|System)/ );
        $msg =~ s/^AAPP[:]?/[FATAL ERROR]:[AAPP]/;
        $msg =~ s/^System[:]?/[FATAL ERROR]:[System]/;

        my ( undef, $filename, $line ) = caller(0);

        my $stack = '';
        if ( DEBUG_LEVEL >= 1 ) {
            $stack = "    Full stack:\n";
            my $i = 0;
            while ( my @info = caller( $i++ ) ) {
                $stack .= "    Called from $info[1] at line $info[2] in subroutine $info[3]\n";
            }
        }

        logger( $msg, $filename, $line, $stack );
    };
    return 1;
}

# Usage     : AAPP::Signals::add_cleanup(sub { ... })
# Purpose   : Adds code an interrupt runs before the process exits.
# Returns   : 1
sub add_cleanup
{
    my ($code) = @_;
    push @cleanups, $code;
    return 1;
}

# Usage     : AAPP::Signals::clear_cleanups()
# Purpose   : Empties the cleanup list.
# Returns   : 1
sub clear_cleanups
{
    @cleanups = ();
    return 1;
}

# Usage     : cleanup()
# Purpose   : The interrupt handler: runs the cleanups, the last added first, and exits with failure.
# Returns   : Does not return.
sub cleanup
{
    $_->() for reverse @cleanups;
    @cleanups = ();
    crash_exit();
    return;
}

# Usage     : crash_exit()
# Purpose   : Ends the process with the exit code of RETURN_ERROR.
# Returns   : Does not return.
sub crash_exit
{
    exit $EXIT_FOR{ RETURN_ERROR() };
}

# Usage     : no_log_file($msg, $file, $line, $stack, $syserr)
# Purpose   : Prints a fatal error to STDERR when no log file is configured.
# Returns   : Does not return.
sub no_log_file
{
    my ( $msg, $file, $line, $stack, $syserr ) = @_;
    my $text = sprintf( "%s (file: %s line: %s)%s", $msg, $file, $line, $syserr ? " ($syserr)" : '' );
    printf STDERR "[ %-6s ] %s\n%s", 'FATAL', $text, $stack;
    crash_exit();
    return;
}

# Usage     : unopened_log_file($syserr)
# Purpose   : Prints a warning when the log file cannot be written, then exits with failure.
# Returns   : Does not return.
sub unopened_log_file
{
    my ($syserr) = @_;
    printf STDERR "[ %-6s ] Could not write to log file %s%s\n", 'WARN', AAPP::Logger::log_file() // '', $syserr ? ": $syserr" : '';
    crash_exit();
    return;
}

# Usage     : print_error_msg($message, $file, $line, $stack)
# Purpose   : Appends the fatal error to the log file and prints it to STDERR, so the agent sees it.
# Returns   : Does not return.
sub print_error_msg
{
    my ( $message, $file, $line, $stack ) = @_;
    my $text = sprintf( "%s (file: %s line: %s)", $message, $file, $line );
    printf STDERR "[ %-6s ] %s\n%s", 'FATAL', $text, $stack;
    unopened_log_file($!) if !AAPP::Logger::log_output( sprintf( "[ %-6s ] %s", 'FATAL', $text . ( $stack ? "\n$stack" : '' ) ) );
    crash_exit();
    return;
}

# Usage     : logger($message, $file, $line, $stack)
# Purpose   : Routes an uncaught fatal error to the configured log file, or to STDERR alone.
# Returns   : undef
sub logger
{
    my ( $message, $file, $line, $stack ) = @_;
    local $! = 0;
    if ( defined AAPP::Logger::log_file() ) {
        print_error_msg( $message, $file, $line, $stack );
    } else {
        no_log_file( $message, $file, $line, $stack, $! );
    }
    return;
}

1;
