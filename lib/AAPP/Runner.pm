package AAPP::Runner;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(DEBUG_LEVEL RETURN_OK RETURN_WARN RETURN_ERROR RETURN_FAIL %EXIT_FOR DEFAULT_VERB);
use AAPP::Logger ();

our $return = RETURN_OK;
our @args;
our @words;
our $global_json  = 0;
our $global_quiet = 0;
our @cleanups;

# Usage     : init_signals()
# Purpose   : Registers signal handlers (HUP, TERM, INT) and error hooks (__WARN__, __DIE__).
# Returns   : undef
sub init_signals
{
    $SIG{HUP} = $SIG{TERM} = $SIG{INT} = \&cleanup;

    $SIG{__WARN__} = sub
    {
        my $msg = shift;
        chomp($msg);
        AAPP::Logger::log_output( sprintf( "[ %-6s ] [Perl::Warning] %s", 'WARN', $msg ) );
        printf STDERR "[ %-6s ] %s\n", 'WARN', $msg;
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
    return;
}

# Usage     : exit_code()
# Purpose   : Maps $return status value to OS process exit code and terminates execution.
#             A value not declared in AAPP::Constants is itself a crash.
# Returns   : Does not return (calls exit).
sub exit_code
{
    die( "AAPP: undeclared return value '" . ( $return // 'undef' ) . "'" ) if !defined $return || !exists $EXIT_FOR{$return};
    exit $EXIT_FOR{$return};
}

# Usage     : return_on_error()
# Purpose   : Sets return status to RETURN_ERROR and exits with failure.
# Returns   : Does not return.
sub return_on_error
{
    $return = RETURN_ERROR;
    exit_code();
    return;
}

# Usage     : cleanup()
# Purpose   : Runs the registered cleanups (temporary files, child process groups) on termination signals.
# Returns   : Does not return (exits with failure).
sub cleanup
{
    $_->() for reverse @cleanups;
    @cleanups = ();
    return_on_error();
    return;
}

# Usage     : no_log_file($msg, $file, $line, $stack, $syserr)
# Purpose   : Prints a fatal error to STDERR when no log file is configured.
# Returns   : Does not return.
sub no_log_file
{
    my ( $msg, $file, $line, $stack, $syserr ) = @_;
    my $text = sprintf( "%s (file: %s line: %s)%s", $msg, $file, $line, $syserr ? " ($syserr)" : '' );
    printf STDERR "[ %-6s ] %s\n%s", 'FATAL', $text, $stack;
    return_on_error();
    return;
}

# Usage     : unopened_log_file($syserr)
# Purpose   : Prints a warning when the log file cannot be written, then exits with failure.
# Returns   : Does not return.
sub unopened_log_file
{
    my ($syserr) = @_;
    printf STDERR "[ %-6s ] Could not write to log file %s%s\n", 'WARN', AAPP::Logger::log_file() // '', $syserr ? ": $syserr" : '';
    return_on_error();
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
    return_on_error();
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

# Usage     : AAPP::Runner::run(@run_args)
# Purpose   : CLI entry point: installs the handlers, runs the command through call() and exits with
#             its return number.
# Returns   : Does not return.
sub run
{
    my (@run_args) = @_;
    init_signals();
    $return = call(@run_args);
    exit_code();
    return;
}

# Usage     : my $rc = AAPP::Runner::call(@run_args)
# Purpose   : Takes the trailing flags (json, quiet), hands the first parameter to delegate() under
#             AAPP::Runner, and renders what the command returns.
# Returns   : The return number.
sub call
{
    my (@run_args) = @_;
    @words = ();
    $AAPP::Logger::command = 'aapp';
    my ( $rc, $flags ) = read_flags(@run_args);
    if ( $rc == RETURN_OK ) {
        ( $rc, $flags ) = set_flags($flags);
    }
    if ( $rc != RETURN_OK ) {
        return render( 'aapp', refusal($flags) );
    }
    @args = @{ $flags->{args} };
    if ( !@args ) {
        push @args, DEFAULT_VERB;
    }
    return finish( delegate( 'AAPP::Runner', 'command', [], @args ) );
}

# Usage     : my $rc = AAPP::Runner::call_module('AAPP::Runner::Status', @args)
# Purpose   : Runs one command module as the dispatcher would after its words: the trailing flags taken,
#             its result rendered (what a test calls in place of the whole entry).
# Returns   : The return number.
sub call_module
{
    my ( $module, @run_args ) = @_;
    require( ( $module =~ s{::}{/}gr ) . '.pm' );
    @words = split( / /, name_of($module) );
    $AAPP::Logger::command = join( ':', @words );
    my ( $rc, $flags ) = read_flags(@run_args);
    if ( $rc == RETURN_OK ) {
        ( $rc, $flags ) = set_flags($flags);
    }
    if ( $rc != RETURN_OK ) {
        return render( name_of($module), refusal($flags) );
    }
    return finish( run_module( $module, @{ $flags->{args} } ) );
}

# Usage     : my ($rc, $flags) = AAPP::Runner::read_flags(@args)
# Purpose   : Takes json and quiet from the end of the arguments only, in either order, each at most once.
# Returns   : (RETURN_OK, { args, json, quiet }), or (RETURN_FAIL, $message) for a flag given twice.
sub read_flags
{
    my (@given) = @_;
    my %flags = ( json => 0, quiet => 0 );
    while ( @given && ( $given[-1] eq 'json' || $given[-1] eq 'quiet' ) ) {
        my $flag = pop(@given);
        if ( $flags{$flag} ) {
            return ( RETURN_FAIL, "'$flag' is given more than once; it is taken at most once, at the end; see 'aapp help'" );
        }
        $flags{$flag} = 1;
    }
    return ( RETURN_OK, { %flags, args => \@given } );
}

# Usage     : my ($rc, $flags) = set_flags($flags)
# Purpose   : Sets the global flags read_flags found and the run's verbosity in AAPP::Logger: 0 under
#             quiet, else aapp.verbosity; under json every message line goes to stderr. What is wrong
#             with the settings (AAPP::Config::check) is said once, as a step's line.
# Returns   : (RETURN_OK, $flags), or (RETURN_FAIL, $message) for an aapp.verbosity it cannot take.
sub set_flags
{
    my ($flags) = @_;
    $global_json                = $flags->{json};
    $global_quiet               = $flags->{quiet};
    $AAPP::Logger::to_stderr    = $global_json;
    my ( $rc, $level ) = AAPP::Logger::verbosity_setting();
    if ( $rc != RETURN_OK ) {
        return ( $rc, $level );
    }
    $AAPP::Logger::verbosity = $global_quiet ? 0 : $level;
    AAPP::Logger::print_msg( AAPP::Config::check(), 1 );
    return ( RETURN_OK, $flags );
}

# Usage     : return refusal($message [, $rc])
# Purpose   : The result of a refusal: RETURN_FAIL unless the failing step's rc is given.
# Returns   : { rc, message, data => {} }.
sub refusal
{
    my ( $message, $rc ) = @_;
    return { rc => $rc // RETURN_FAIL, message => $message, data => {} };
}

# Usage     : my $rc = finish($answer)
# Purpose   : Renders what a command returned; anything but a result is a defect of the command, refused
#             naming it.
# Returns   : The return number.
sub finish
{
    my ($answer) = @_;
    my $command = join( ' ', @words ) || 'aapp';
    if ( ref($answer) ne 'HASH' ) {
        return render( $command, { rc => RETURN_ERROR, message => "'$command' returned no result; it is a defect of the command", data => {} } );
    }
    return render( $command, $answer );
}

# Usage     : return AAPP::Runner::advisory('issue', qw(log list))
# Purpose   : The one answer of a bare noun: its words and its help, one line.
# Returns   : { rc => RETURN_OK, message, data => {} }.
sub advisory
{
    my ( $noun, @known ) = @_;
    return { rc => RETURN_OK, message => "aapp $noun <word>: " . join( ', ', @known ) . "; see 'aapp help $noun'", data => {} };
}

# Usage     : my $rc = AAPP::Runner::render('plan freeze', $result)
# Purpose   : Renders a command's result: as text, its view as it is, then its message at level 0 through
#             AAPP::Logger::print_msg; under json, one document on stdout with its state, the error document
#             on failure (the result's own fields after error) with the message also on stderr.
# Returns   : The result's return number.
sub render
{
    my ( $command, $result ) = @_;
    my $rc      = $result->{rc};
    my $message = $result->{message} // '';
    if ( !defined $rc || !exists $EXIT_FOR{$rc} ) {
        die( "AAPP: '$command' returned an undeclared rc '" . ( $rc // 'undef' ) . "'" );
    }
    if ($global_json) {
        require AAPP::JSON;
        if ( $rc == RETURN_OK || $rc == RETURN_WARN ) {
            print STDOUT AAPP::JSON::result_document( $command, $result );
        } else {
            print STDOUT AAPP::JSON::error_document( $command, $message, $result->{data} );
            AAPP::Logger::print_msg( $rc, $message, 0 );
        }
        return $rc;
    }
    if ( @{ $result->{view} // [] } ) {
        AAPP::Logger::utf8_layer( \*STDOUT );
        print STDOUT map { "$_\n" } @{ $result->{view} };
    }
    AAPP::Logger::print_msg( $rc, $message, 0 );
    return $rc;
}

# Usage     : my $answer = AAPP::Runner::delegate('AAPP::Runner::Review', 'review word', \@words, @args)
# Purpose   : The one dispatch step of every CLI layer: reads one parameter, loads <namespace>::<Name>
#             ('freeze-start' -> FreezeStart) and runs it with the rest. A noun given no word answers the
#             advisory; an unknown word is refused, naming the words; a module that fails to load is a crash.
# Returns   : The module's result; the advisory for a bare noun; a refusal for an unknown word.
sub delegate
{
    my ( $namespace, $label, $known_words, @rest ) = @_;
    my $word = shift(@rest);
    if ( !defined $word ) {
        return advisory( noun_of($namespace), @{$known_words} ? @{$known_words} : layer_words($namespace) );
    }
    word_add($word);
    my $module =$word =~ /^[a-z][a-z0-9-]*$/ ? join( '', map { ucfirst } split( /-/, $word ) ) : '';
    my $file   = ( $namespace =~ s{::}{/}gr ) . "/$module.pm";
    my $found  = $module ne '' && eval { require $file; 1 };
    if ($found) {
        return run_module( "${namespace}::$module", @rest );
    }
    if ( $module ne '' && $@ !~ /^Can't locate \Q$file\E in \@INC/ ) {
        die $@;
    }
    if ( $namespace eq 'AAPP::Runner' ) {
        return refusal("Unknown command '$word'; see 'aapp help'");
    }
    my @known = @{$known_words} ? @{$known_words} : layer_words($namespace);
    return refusal( "Unknown $label '$word'. Known: " . join( ', ', @known ) . "; see 'aapp help " . noun_of($namespace) . "'" );
}

# Usage     : AAPP::Runner::word_add('approve')
# Purpose   : Adds one command word: the words read so far and the Logger's tag ('amend:approve').
# Returns   : 1.
sub word_add
{
    my ($word) = @_;
    push @words, $word;
    $AAPP::Logger::command = join( ':', @words );
    return 1;
}

# Usage     : my $answer = run_module('AAPP::Runner::Test', @args)
# Purpose   : Runs a loaded command module; one that declares a stream (a 'stream' sub returning true)
#             prints it to stderr under json, so stdout holds the one result document.
# Returns   : What the module's run returns.
sub run_module
{
    my ( $module, @rest ) = @_;
    if ( !$global_json || !$module->can('stream') || !$module->stream() ) {
        return $module->run(@rest);
    }
    STDOUT->flush();
    open( my $saved, '>&', \*STDOUT ) or die "System: cannot keep stdout for a stream: $!\n";
    open( STDOUT, '>&', \*STDERR ) or die "System: cannot send a stream to stderr: $!\n";
    my @answer = eval { $module->run(@rest) };
    my $error  = $@;
    STDOUT->flush();
    open( STDOUT, '>&', $saved ) or die "System: cannot restore stdout after a stream: $!\n";
    binmode( STDOUT, ':utf8' );
    die $error if $error;
    return $answer[0];
}

# Usage     : my $name = name_of('AAPP::Runner::Issue::List')
# Purpose   : A command module's words as aapp help names them ('issue list'; FreezeStart -> freeze-start).
# Returns   : The words.
sub name_of
{
    my ($module) = @_;
    my @parts = split( /::/, $module =~ s/^AAPP::Runner:://r );
    return join( ' ', map { lc( $_ =~ s/(?<=[a-z0-9])([A-Z])/-$1/gr ) } @parts );
}

# Usage     : my $noun = noun_of('AAPP::Runner::Issue')
# Purpose   : The command a layer belongs to, its help topic.
# Returns   : The command's word ('help' for the top layer).
sub noun_of
{
    my ($namespace) = @_;
    if ( $namespace eq 'AAPP::Runner' ) {
        return DEFAULT_VERB;
    }
    return ( split( / /, name_of($namespace) ) )[0];
}

# Usage     : my ($rc, $name) = AAPP::Runner::canonical_name('update' [, $table])
# Purpose   : The one lookup of a command's name: a command with its module first, then the alias table
#             (lib/aliases.tsv), which forwards.
# Returns   : (RETURN_OK, the canonical name, its words joined by a space), or (RETURN_FAIL, $message).
sub canonical_name
{
    my ( $word, $table ) = @_;
    if ( command_exists($word) ) {
        return ( RETURN_OK, $word );
    }
    my ( $rc, $map ) = alias_table( $table // alias_table_path() );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $map );
    }
    if ( exists $map->{$word} ) {
        return ( RETURN_OK, $map->{$word} );
    }
    return ( RETURN_FAIL, "Unknown command '$word'; see 'aapp help'" );
}

# Usage     : my ($rc, $map) = AAPP::Runner::alias_table($path)
# Purpose   : Reads the alias table: alias<TAB>canonical<TAB>reason per line, # lines and blank lines
#             left out; every line needs its reason and a canonical command that exists.
# Returns   : (RETURN_OK, { alias => canonical }), or (RETURN_FAIL, $message) naming the line.
sub alias_table
{
    my ($path) = @_;
    my %map;
    open( my $fh, '<:encoding(UTF-8)', $path ) or return ( RETURN_FAIL, "Cannot read the alias table $path: $!" );
    my $n = 0;
    while ( my $line = <$fh> ) {
        $n++;
        chomp($line);
        if ( $line =~ /^\s*(?:#|$)/ ) {
            next;
        }
        my @fields = split( /\t/, $line, -1 );
        if ( @fields != 3 || grep { $_ eq '' } @fields ) {
            close($fh);
            return ( RETURN_FAIL, "$path line $n: an alias line is alias<TAB>canonical<TAB>reason, each given" );
        }
        my ( $alias, $canonical ) = @fields;
        if ( !command_exists( ( split( / /, $canonical ) )[0] ) ) {
            close($fh);
            return ( RETURN_FAIL, "$path line $n: '$alias' names the unknown command '$canonical'" );
        }
        $map{$alias} = $canonical;
    }
    close($fh);
    return ( RETURN_OK, \%map );
}

# Usage     : my $path = alias_table_path()
# Purpose   : The kit's alias table, lib/aliases.tsv beside the AAPP modules this process loaded.
# Returns   : The path.
sub alias_table_path
{
    my $lib = $INC{'AAPP/Runner.pm'} =~ s{/AAPP/Runner\.pm$}{}r;
    return "$lib/aliases.tsv";
}

# Usage     : if (command_exists('status')) { ... }
# Purpose   : Tells whether a word is a command: lib/AAPP/Runner/<Name>.pm on the module path.
# Returns   : 1 or 0.
sub command_exists
{
    my ($word) = @_;
    if ( !defined $word || $word !~ /^[a-z][a-z0-9-]*$/ ) {
        return 0;
    }
    my $file = 'AAPP/Runner/' . join( '', map { ucfirst } split( /-/, $word ) ) . '.pm';
    foreach my $base (@INC) {
        if ( !ref($base) && -f "$base/$file" ) {
            return 1;
        }
    }
    return 0;
}

# Usage     : my @words = AAPP::Runner::layer_words('AAPP::Runner::Review')
# Purpose   : The words a layer offers: one per module in its folder ('FreezeStart.pm' -> 'freeze-start').
# Returns   : The words, sorted.
sub layer_words
{
    my ($namespace) = @_;
    my $dir = $namespace =~ s{::}{/}gr;
    my %seen;
    foreach my $base (@INC) {
        if ( ref($base) || !opendir( my $dh, "$base/$dir" ) ) {
            next;
        } else {
            foreach my $entry ( readdir($dh) ) {
                if ( $entry =~ /^([A-Z][A-Za-z0-9]*)\.pm$/ ) {
                    $seen{ lc( $1 =~ s/(?<=[a-z0-9])([A-Z])/-$1/gr ) } = 1;
                }
            }
            closedir($dh);
        }
    }
    return sort keys %seen;
}

1;
