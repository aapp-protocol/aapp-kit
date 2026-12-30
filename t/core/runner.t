package AAPP::T::Core::Runner;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Find ();
use File::Path ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR RETURN_DENY RETURN_NOT_FOUND LOG_KEY VERBOSITY_KEY %EXIT_FOR);
use AAPP::Config ();
use AAPP::JSON ();
use AAPP::Logger ();
use AAPP::Runner ();
use AAPP::Tests ();

# The modules that print for every command: the one printer, the renderer, the crash report, and the
# test engine's TAP stream.
our %PRINTERS = map { ( $_ => 1 ) } qw(lib/AAPP/Logger.pm lib/AAPP/Runner.pm lib/AAPP/Signals.pm lib/AAPP/Tests.pm);

# Each test_<name> sub is described by its line in lib/docs/core/runner.md. Run alone: prove -l t/core/runner.t
# The run step and the renderer run in process on arguments and result hashes; only the entry's refusal
# (in an empty repository: outside one an unknown word may be a project's plugin), the help runs and a
# fixture command call a kit in a process, the last two in an empty directory.

# Usage     : my $dir = empty_dir( $self,'name')
# Purpose   : An empty directory outside any repository, under the test's scratch folder.
# Returns   : Its path.
sub empty_dir
{
    my ( $self, $name ) = @_;
    my $dir = "$self->{scratch}/$name.$$";
    File::Path::make_path($dir);
    return $dir;
}

# Usage     : log_to($file)
# Purpose   : Has this process log to a file anywhere, as a user's main.conf may name it, until
#             AAPP::Config::reset.
# Returns   : 1
sub log_to
{
    my ($file) = @_;
    AAPP::Config::override( LOG_KEY() => $file );
    $AAPP::Config::config_source{ AAPP::Config::canonical_key(LOG_KEY) } = 'user:global';
    return 1;
}

# Usage     : my $r = captured(sub { ... })
# Purpose   : Runs code in process with STDOUT and STDERR caught as UTF-8 text.
# Returns   : { ret, out, err }.
sub captured
{
    my ($code) = @_;
    my ( $out, $err ) = ( '', '' );
    my $ret;
    {
        local *STDOUT;
        local *STDERR;
        open( STDOUT, '>:encoding(UTF-8)', \$out ) or die "cannot catch STDOUT: $!\n";
        open( STDERR, '>:encoding(UTF-8)', \$err ) or die "cannot catch STDERR: $!\n";
        $ret = $code->();
        close(STDOUT);
        close(STDERR);
    }
    utf8::decode($out);
    utf8::decode($err);
    return { ret => $ret, out => $out, err => $err };
}

# Usage     : my $r = kit_run( $self,$dir, @args)
# Purpose   : Runs the sandbox kit's aapp in a directory.
# Returns   : { exit, out, err, all }.
sub kit_run
{
    my ( $self, $dir, @args ) = @_;
    my $r = $self->in_dir( $dir, sub { $self->run_cmd( "$self->{kit}/aapp", @args ) } );
    return { %{$r}, all => $r->{out} . $r->{err} };
}

# Usage     : my $r = fixture_command( $self,$name, $code, @args)
# Purpose   : Writes a command module AAPP::Runner::<Name> in a folder of its own and runs it through
#             AAPP::Runner::run in a process, in an empty directory.
# Returns   : { exit, out, err }.
sub fixture_command
{
    my ( $self, $name, $code, @args ) = @_;
    my $lib = "$self->{scratch}/fixture-lib.$$.$name";
    File::Path::make_path("$lib/AAPP/Runner");
    AAPP::Tests::write_text( "$lib/AAPP/Runner/" . ucfirst($name) . '.pm', "package AAPP::Runner::" . ucfirst($name) . ";\nuse strict;\nuse warnings;\n$code\n1;\n" );
    my $dir = empty_dir( $self,"fixture-$name");
    return $self->in_dir( $dir, sub { $self->run_cmd( $^X, "-I$lib", "-I$self->{kit}/lib", '-MAAPP::Runner', '-e', 'AAPP::Runner::run(@ARGV)', $name, @args ) } );
}

# Usage     : my $r = demo_run($self, $verbosity, @args)
# Purpose   : Runs 'aapp demo freeze' through AAPP::Runner::run in a process, in a repository with
#             aapp.verbosity set (undef leaves it unset). Its word prints a step line at level 1, and with
#             'warn' a warning, returning RETURN_WARN.
# Returns   : { exit, out, err }.
sub demo_run
{
    my ( $self, $verbosity, @args ) = @_;
    my $lib = "$self->{scratch}/demo-lib.$$";
    if ( !-d "$lib/AAPP/Runner/Demo" ) {
        File::Path::make_path("$lib/AAPP/Runner/Demo");
        AAPP::Tests::write_text( "$lib/AAPP/Runner/Demo.pm", <<'END' );
package AAPP::Runner::Demo;
use strict;
use warnings;
use AAPP::Runner ();
sub run { my ( $class, @args ) = @_; return AAPP::Runner::delegate( 'AAPP::Runner::Demo', 'demo word', [], @args ); }
1;
END
        AAPP::Tests::write_text( "$lib/AAPP/Runner/Demo/Freeze.pm", <<'END' );
package AAPP::Runner::Demo::Freeze;
use strict;
use warnings;
use AAPP::Constants qw(RETURN_OK RETURN_WARN);
use AAPP::Logger ();
sub run
{
    my ( $class, @args ) = @_;
    AAPP::Logger::print_msg( RETURN_OK, 'step one done', 1 );
    if ( @args && $args[0] eq 'warn' ) {
        AAPP::Logger::print_msg( RETURN_WARN, 'step two warned', 1 );
        return { rc => RETURN_WARN, message => 'Frozen, with a warning.', data => {} };
    }
    return { rc => RETURN_OK, message => 'Frozen.', data => {} };
}
1;
END
    }
    my $dir = empty_dir( $self, 'demo' );
    return $self->in_dir(
        $dir,
        sub {
            $self->init_repo() if !-d '.git';
            if ( defined $verbosity ) {
                $self->ok_cmd( 'git', 'config', VERBOSITY_KEY, $verbosity );
            } else {
                $self->run_cmd( 'git', 'config', '--unset', VERBOSITY_KEY );
            }
            return $self->run_cmd( $^X, "-I$lib", "-I$self->{kit}/lib", '-MAAPP::Runner', '-e', 'AAPP::Runner::run(@ARGV)', 'demo', 'freeze', @args );
        }
    );
}

# Usage     : my $r = printed(sub { ... }, verbosity => 1, command => 'demo:freeze')
# Purpose   : Runs code in process with AAPP::Logger's run settings given (verbosity 1, no command, lines
#             by their tag's stream by default) and its output caught.
# Returns   : { ret, out, err }.
sub printed
{
    my ( $code, %set ) = @_;
    local $AAPP::Logger::verbosity = $set{verbosity} // 1;
    local $AAPP::Logger::command   = $set{command}   // '';
    local $AAPP::Logger::to_stderr = $set{to_stderr} // 0;
    return captured($code);
}

# Usage     : my $r = asked($self, $terminal, $typed, sub { AAPP::Logger::ask(...) }, verbosity => 0)
# Purpose   : Runs a question in process as on a terminal (or not), the typed text on standard input,
#             with the log file set and Logger's run settings as printed() takes them.
# Returns   : { ret => [ what the code returned ], out, err, log, rest => the input left unread }.
sub asked
{
    my ( $self, $terminal, $typed, $code, %set ) = @_;
    my $log = "$self->{scratch}/ask-log.$$." . ++$self->{asked};
    log_to($log);
    my ( @ret, $rest );
    my $r = do {
        no warnings 'redefine';
        local *AAPP::Logger::terminal = sub { return $terminal };
        local *STDIN;
        open( STDIN, '<', \$typed ) or die "cannot give standard input: $!\n";
        my $p = printed( sub { @ret = $code->(); return 1 }, %set );
        $rest = do { local $/; <STDIN> } // '';
        $p;
    };
    AAPP::Config::reset();
    return { %{$r}, ret => \@ret, log => -f $log ? AAPP::Tests::read_text($log) : '', rest => $rest };
}

# Usage     : my @hits = printing_lines($path)
# Purpose   : The lines of a module that print to STDOUT or STDERR (print, printf, say not given a file
#             handle variable) or name a tag in a print_msg call; comments, POD, __END__ and the words of
#             double-quoted text left out.
# Returns   : "<line>: <text>" per hit.
sub printing_lines
{
    my ($path) = @_;
    my @hits;
    my ( $pod, $n ) = ( 0, 0 );
    foreach my $line ( split( /\n/, AAPP::Tests::read_text($path) ) ) {
        $n++;
        if ( $line =~ /^__(?:END|DATA)__/ ) {
            last;
        }
        if ( $line =~ /^=(\w+)/ ) {
            $pod = $1 ne 'cut';
            next;
        }
        if ( $pod || $line =~ /^\s*#/ ) {
            next;
        }
        if ( $line =~ /print_msg\(\s*['"](?:ERROR|WARN|NOTICE|INFO|FATAL)['"]/ ) {
            push @hits, "$n: $line";
            next;
        }
        my $code = $line =~ s/"(?:[^"\\]|\\.)*"/""/gr;
        while ( $code =~ /(?<![\w:>\$&"'-])(?:print|printf|say)\b\s*\(?\s*(.{0,40})/g ) {
            my $rest = $1;
            if ( $rest =~ /^\{\s*\$/ || $rest =~ /^\$\w+\s+(?![-+*\/.,;?:=x<>|&]|eq\b|ne\b)\S/ ) {
                next;
            }
            push @hits, "$n: $line";
        }
    }
    return @hits;
}

# Usage     : my @files = kit_files($kit)
# Purpose   : The kit's Perl code: the aapp entry and every module under lib/, as paths from the kit.
# Returns   : The paths, sorted.
sub kit_files
{
    my ($kit) = @_;
    my @files = ('aapp');
    File::Find::find( { no_chdir => 1, wanted => sub { push @files, substr( $File::Find::name, length($kit) + 1 ) if /\.pm$/ } }, "$kit/lib" );
    return sort @files;
}

# Usage     : my @lines = code_lines($path)
# Purpose   : The numbered code lines of a file: comments, POD and what follows __END__ left out.
# Returns   : [ $n, $line ] per code line.
sub code_lines
{
    my ($path) = @_;
    my @lines;
    my ( $pod, $n ) = ( 0, 0 );
    foreach my $line ( split( /\n/, AAPP::Tests::read_text($path) ) ) {
        $n++;
        last if $line =~ /^__(?:END|DATA)__/;
        if ( $line =~ /^=(\w+)/ ) {
            $pod = $1 ne 'cut';
            next;
        }
        next if $pod || $line =~ /^\s*#/;
        push @lines, [ $n, $line ];
    }
    return @lines;
}

# The characters a message may not hold: emoji and pictographs, and the variation selector after them.
our $ICON = qr/[\x{1F000}-\x{1FAFF}\x{2600}-\x{27BF}\x{2B00}-\x{2BFF}\x{2300}-\x{23FF}\x{2139}\x{FE0F}]/;

# A string literal given as a message: the text after print_msg's rc, hook_refuse, refusal, message =>
# or a return number and its comma, a first argument of join included.
our $MESSAGE_LITERAL = qr/(?:print_msg\(\s*[^,]+,|hook_refuse\(|refusal\(|message\s*=>|RETURN_\w+(?:\(\s*\))?\s*,)\s*(?:join\(\s*"\\n"\s*,\s*)?(["'])((?:(?!\1)[^\\]|\\.)*)\1/;

# The hook names and the outcome words a message prefix may not repeat (the line's command and tag say
# them), and the prefixes naming a command, a hook or a subject the message text names itself.
our %HOOK_NAMES    = map { ( $_ => 1 ) } qw(pre-commit commit-msg post-commit post-rewrite pre-commit-develop write-guard);
our %OUTCOME_WORDS = map { ( $_ => 1 ) } qw(refusal refused error violation notice warning reminder);
our %NAMED_PREFIXES = map { ( $_ => 1 ) } ( 'AAPP Guard', 'Plan Switchboard', 'Project Resumed', 'Active Buffer', 'Integration Block', 'Release Pre-Flight', 'Release Rollback', 'Pre-Commit Quarantine' );

# Usage     : my %words = command_words($kit)
# Purpose   : The command words: the verbs of lib/verbs.tsv and the word runners' file names
#             (FreezeStart read as freeze-start), lower case.
# Returns   : A set of words.
sub command_words
{
    my ($kit) = @_;
    my %words;
    foreach my $line ( split( /\n/, AAPP::Tests::read_text("$kit/lib/verbs.tsv") ) ) {
        $words{$1} = 1 if $line =~ /^([a-z][\w-]*)\t/;
    }
    File::Find::find( { no_chdir => 1, wanted => sub { $words{ lc( $1 =~ s/(?<=[a-z])(?=[A-Z])/-/gr ) } = 1 if m{/Runner/\w+/(\w+)\.pm$} } }, "$kit/lib/AAPP/Runner" );
    return %words;
}

# Usage     : my $repeats = prefix_repeats(\%commands, $prefix)
# Purpose   : Whether a message prefix only repeats the line: all its words command words (a plural
#             included), hook names or outcome words, its last word an outcome word, its first word a
#             hook name or aapp, or a prefix naming a command, a hook or a subject in other words.
# Returns   : 1 or 0.
sub prefix_repeats
{
    my ( $commands, $prefix ) = @_;
    return 1 if $NAMED_PREFIXES{$prefix};
    my @words = map { lc } split( / /, $prefix );
    return 1 if $OUTCOME_WORDS{ $words[-1] } || $HOOK_NAMES{ $words[0] } || $words[0] eq 'aapp';
    my @own = grep { !( $commands->{$_} || $commands->{ s/s$//r } || $HOOK_NAMES{$_} || $OUTCOME_WORDS{$_} ) } @words;
    return @own ? 0 : 1;
}

sub test_messages_without_icons
{
    my ($self) = @_;
    my $kit = $self->{kit};
    my $config = AAPP::Tests::read_text("$kit/lib/AAPP/Config.pm");
    my @labels = $config =~ /^\s*\[\s*'[a-z-]+',\s*'[^']+',\s*'([^']+)'/mg;
    my ($roadmap) = AAPP::Tests::read_text("$kit/lib/AAPP/Issue.pm") =~ /^\s*roadmap\s*=>\s*\[(.*)\]/m;
    push @labels, ( $roadmap // '' ) =~ /'#+ $ICON+\s*([^']+)'/g;
    my $status = join( '|', map { quotemeta } @labels );
    my @hits;
    foreach my $file ( kit_files($kit) ) {
        foreach my $code ( code_lines("$kit/$file") ) {
            my ( $n, $line ) = @$code;
            while ( $line =~ /$MESSAGE_LITERAL/g ) {
                my $text = $2 =~ s/$ICON+\s*(?=$status)//gr;
                push @hits, "$file:$n: $line" if $text =~ $ICON;
            }
        }
    }
    $self->eq_or_die( join( "\n", @hits ), '', 'no message literal holds an icon (a glyph before a status or road map heading name is data)' );
    return 1;
}

sub test_messages_without_repeated_prefix
{
    my ($self) = @_;
    my $kit = $self->{kit};
    my %commands = command_words($kit);
    my @hits;
    foreach my $file ( kit_files($kit) ) {
        foreach my $code ( code_lines("$kit/$file") ) {
            my ( $n, $line ) = @$code;
            while ( $line =~ /(["'])(?:\\n|\s|$ICON)*\[([A-Z][\w-]*(?: [\w-]+)*)\] /g ) {
                push @hits, "$file:$n: [$2]" if prefix_repeats( \%commands, $2 );
            }
            push @hits, "$file:$n: [\$label]" if $line =~ /["']\[\$label\b[^\]]*\] /;
        }
    }
    $self->eq_or_die( join( "\n", @hits ), '', 'no message starts with a prefix repeating the command, the hook or the outcome' );
    return 1;
}

sub test_flags_from_the_end
{
    my ($self) = @_;
    my %want = (
        'a json'       => [ 'a', 1, 0 ],
        'a quiet'      => [ 'a', 0, 1 ],
        'a json quiet' => [ 'a', 1, 1 ],
        'a quiet json' => [ 'a', 1, 1 ],
        'a b'          => [ 'a b', 0, 0 ],
    );
    foreach my $line ( sort keys %want ) {
        my ( $rc, $f ) = AAPP::Runner::read_flags( split( / /, $line ) );
        $self->eq_or_die( $rc, RETURN_OK, "'$line' is read" );
        $self->eq_or_die( join( ' ', @{ $f->{args} } ) . " json=$f->{json} quiet=$f->{quiet}", "$want{$line}[0] json=$want{$line}[1] quiet=$want{$line}[2]", "'$line'" );
    }
    return 1;
}

sub test_flag_not_last_is_an_argument
{
    my ($self) = @_;
    my ( $rc, $f ) = AAPP::Runner::read_flags(qw(release 1.0 json check));
    $self->eq_or_die( $rc, RETURN_OK, 'read' );
    $self->eq_or_die( join( ' ', @{ $f->{args} } ), 'release 1.0 json check', 'a json before another argument stays an argument' );
    $self->eq_or_die( $f->{json}, 0, 'and sets no flag' );
    ( $rc, $f ) = AAPP::Runner::read_flags(qw(test quiet file util));
    $self->eq_or_die( join( ' ', @{ $f->{args} } ), 'test quiet file util', 'the same for quiet' );
    return 1;
}

sub test_flag_twice_refused
{
    my ($self) = @_;
    foreach my $line ( 'a json json', 'a quiet json quiet' ) {
        my ( $rc, $message ) = AAPP::Runner::read_flags( split( / /, $line ) );
        $self->eq_or_die( $rc, RETURN_FAIL, "'$line' is refused" );
        $self->match_or_die( $message, qr/at most once/, 'saying why' );
    }
    return 1;
}

sub test_render_text
{
    my ($self) = @_;
    my $result = { rc => RETURN_OK, message => 'Plan P-7 frozen.', data => {}, view => ['Plan P-7'] };
    foreach my $level ( 0, 1 ) {
        my $r = printed( sub { local $AAPP::Runner::global_json = 0; AAPP::Runner::render( 'demo', $result ) }, verbosity => $level );
        $self->eq_or_die( $r->{ret}, RETURN_OK, 'the result rc' );
        $self->eq_or_die( $r->{out}, "Plan P-7\n[ NOTICE ] Plan P-7 frozen.\n", "at verbosity $level: the view, then the message at level 0" );
    }
    my $r = printed( sub { local $AAPP::Runner::global_json = 0; AAPP::Runner::render( 'demo', { rc => RETURN_FAIL, message => 'Refused.', data => {} } ) }, verbosity => 0 );
    $self->eq_or_die( $r->{err}, "[ ERROR  ] Refused.\n", 'a refusal on stderr' );
    return 1;
}

sub test_tag_from_rc
{
    my ($self) = @_;
    my @cases = ( [ RETURN_FAIL, 0, 'ERROR', 'err' ], [ RETURN_ERROR, 1, 'ERROR', 'err' ], [ RETURN_DENY, 0, 'ERROR', 'err' ], [ RETURN_NOT_FOUND, 1, 'ERROR', 'err' ],
        [ RETURN_WARN, 1, 'WARN', 'err' ], [ RETURN_OK, 0, 'NOTICE', 'out' ], [ RETURN_OK, 1, 'INFO', 'out' ] );
    foreach my $case (@cases) {
        my ( $rc, $level, $tag, $stream ) = @{$case};
        my $r = printed( sub { AAPP::Logger::print_msg( $rc, 'said', $level ) } );
        $self->eq_or_die( $r->{$stream}, sprintf( "[ %-6s ] said\n", $tag ), "rc $rc at level $level prints $tag on std$stream" );
    }
    $self->eq_or_die( $EXIT_FOR{ RETURN_WARN() }, 0, 'RETURN_WARN exits 0' );
    my $died = !eval { AAPP::Logger::print_msg( 7, 'said', 0 ); 1 };
    $self->true_or_die( $died, 'an undeclared rc is a defect' );
    return 1;
}

sub test_line_names_command
{
    my ($self) = @_;
    my $r = demo_run( $self, undef );
    $self->eq_or_die( $r->{exit}, 0, 'demo freeze runs', $r->{err} );
    $self->eq_or_die( $r->{out}, "[ INFO   ] [ demo:freeze ] step one done\n[ NOTICE ] [ demo:freeze ] Frozen.\n", 'its step and its final message name the command' );
    $r = printed( sub { AAPP::Logger::hook_start('commit-msg'); AAPP::Logger::hook_refuse( 'Subject too long.', 'Shorten it.' ) } );
    $self->eq_or_die( $r->{err}, "[ ERROR  ] [ commit-msg ] Subject too long.\n   Shorten it.\n", 'a hook\'s refusal names the hook', $r->{err} );
    return 1;
}

sub test_log_line_time_then_line
{
    my ($self) = @_;
    my $log = "$self->{scratch}/runner-log.$$";
    log_to($log);
    my $r = printed( sub { AAPP::Logger::print_msg( RETURN_OK, "\x{2705} Plan P-7 frozen.", 0 ) }, command => 'plan:freeze' );
    AAPP::Config::reset();
    my @lines = split( /\n/, AAPP::Tests::read_text($log) );
    $self->eq_or_die( scalar(@lines), 1, 'a message is logged once', join( "\n", @lines ) );
    $self->match_or_die( $lines[0] // '', qr/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ \S+ \S+ $$ \[ NOTICE \] \[ plan:freeze \] Plan P-7 frozen\.$/, 'time, repository, user and process, then the printed line, without emoji' );
    return 1;
}

sub test_verbosity_levels
{
    my ($self) = @_;
    my $log = "$self->{scratch}/verbosity-log.$$";
    log_to($log);
    foreach my $verbosity ( 0, 1 ) {
        my $r = printed( sub { AAPP::Logger::print_msg( RETURN_OK, "a step at $verbosity", 1 ); AAPP::Logger::print_msg( RETURN_OK, "the end at $verbosity", 0 ) }, verbosity => $verbosity );
        my $want = ( $verbosity ? "[ INFO   ] a step at 1\n" : '' ) . "[ NOTICE ] the end at $verbosity\n";
        $self->eq_or_die( $r->{out}, $want, "verbosity $verbosity prints" . ( $verbosity ? ' both levels' : ' level 0 only' ) );
    }
    my $logged = AAPP::Tests::read_text($log);
    $self->true_or_die( $logged !~ /a step at 0/ && $logged =~ /a step at 1/ && $logged =~ /the end at 0/, 'and logs the same', $logged );
    AAPP::Config::reset();
    my ( $rc, $level ) = AAPP::Logger::verbosity_setting();
    $self->eq_or_die( "$rc $level", RETURN_OK . ' 1', 'unset is 1' );
    AAPP::Config::override( VERBOSITY_KEY() => '2' );
    ( $rc, $level ) = AAPP::Logger::verbosity_setting();
    AAPP::Config::reset();
    $self->eq_or_die( $rc, RETURN_FAIL, 'another value is refused' );
    $self->match_or_die( $level, qr/aapp\.verbosity is '2'/, 'naming the setting' );
    return 1;
}

sub test_quiet_is_verbosity_zero
{
    my ($self) = @_;
    my $r = demo_run( $self, '1', 'quiet' );
    $self->eq_or_die( $r->{exit}, 0, 'demo freeze quiet runs', $r->{err} );
    $self->eq_or_die( $r->{out}, "[ NOTICE ] [ demo:freeze ] Frozen.\n", 'the final message and no step line, under aapp.verbosity 1' );
    return 1;
}

sub test_json_step_lines_to_stderr
{
    my ($self) = @_;
    my $r = demo_run( $self, undef, 'warn', 'json' );
    $self->eq_or_die( $r->{exit}, 0, 'a run that warned exits 0', $r->{err} );
    my ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->eq_or_die( $rc, RETURN_OK, 'stdout holds one document', $r->{out} );
    $self->eq_or_die( $doc->{state}, 'warning', 'its state says it warned' );
    $self->eq_or_die( $r->{err}, "[ INFO   ] [ demo:freeze ] step one done\n[ WARN   ] [ demo:freeze ] step two warned\n", 'the step lines, the warning among them, on stderr' );
    return 1;
}

sub test_render_prints_view
{
    my ($self) = @_;
    my $result = { rc => RETURN_OK, message => '', data => {}, view => [ 'Board', '  • P-7' ] };
    my $r = printed( sub { local $AAPP::Runner::global_json = 0; AAPP::Runner::render( 'demo', $result ) } );
    $self->eq_or_die( $r->{out}, "Board\n  • P-7\n", 'the view as it is, no tag' );
    $r = printed( sub { local $AAPP::Runner::global_json = 1; AAPP::Runner::render( 'demo', $result ) }, to_stderr => 1 );
    my ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->eq_or_die( $rc, RETURN_OK, 'under json one document', $r->{out} );
    $self->true_or_die( !exists $doc->{view} && index( $r->{out} . $r->{err}, 'Board' ) < 0, 'the view left out' );
    return 1;
}

sub test_one_printer_scan
{
    my ($self) = @_;
    my $kit = $self->{kit};
    my @errors;
    foreach my $file ( kit_files($kit) ) {
        if ( $PRINTERS{$file} ) {
            next;
        }
        my @hits = printing_lines("$kit/$file");
        if (@hits) {
            push @errors, "$file prints for itself:\n  " . join( "\n  ", @hits );
        }
    }
    $self->true_or_die( !@errors, 'only AAPP::Logger, AAPP::Runner, AAPP::Signals and AAPP::Tests print', join( "\n", @errors ) );
    return 1;
}

sub test_render_json_fields_top_level
{
    my ($self) = @_;
    my %data;
    AAPP::JSON::set_key( \%data, 'plan_id', 'P-7' );
    AAPP::JSON::set_key( \%data, 'status',  'frozen' );
    my $r = captured( sub { local $AAPP::Runner::global_json = 1; AAPP::Runner::render( 'plan freeze', { rc => RETURN_OK, message => 'frozen', data => \%data } ) } );
    my ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->eq_or_die( $rc, RETURN_OK, 'one JSON document on stdout', $r->{out} );
    $self->eq_or_die( $doc->{command}, 'plan freeze', 'the envelope names the command' );
    $self->eq_or_die( $doc->{plan_id}, 'P-7',         "the command's fields at the top level" );
    $self->true_or_die( !exists $doc->{message}, 'no message beside fields of its own' );
    $r = captured( sub { local $AAPP::Runner::global_json = 1; AAPP::Runner::render( 'plan rebase', { rc => RETURN_OK, message => 'Rebased.', data => {} } ) } );
    ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->eq_or_die( $doc->{message} // '', 'Rebased.', 'message for a command without fields of its own' );
    return 1;
}

sub test_render_failure_error_document
{
    my ($self) = @_;
    my $r = captured( sub { local $AAPP::Runner::global_json = 1; AAPP::Runner::render( 'demo run', { rc => RETURN_FAIL, message => "Unknown argument 'x'; see 'aapp help demo'", data => {} } ) } );
    $self->eq_or_die( $r->{ret}, RETURN_FAIL, 'the result rc' );
    my ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->eq_or_die( $rc, RETURN_OK, 'the error document on stdout', $r->{out} );
    $self->eq_or_die( $doc->{error}{code}, 'usage', "a refusal pointing to aapp help is a usage error" );
    $self->true_or_die( $r->{err} !~ /Unknown argument 'x'/, 'no copy of the message on stderr', $r->{err} );
    $self->eq_or_die( join( ' ', AAPP::JSON::key_order($doc) ), 'version command generated_at repository state error', 'nothing after error for a refusal' );
    my %data;
    AAPP::JSON::set_key( \%data, 'failed', 2 );
    AAPP::JSON::set_key( \%data, 'failed_tests', ['t/core/a.t'] );
    $r = captured( sub { local $AAPP::Runner::global_json = 1; AAPP::Runner::render( 'test', { rc => RETURN_FAIL, message => '2 test(s) failed in 1 file(s).', data => \%data } ) } );
    ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->eq_or_die( join( ' ', ( AAPP::JSON::key_order($doc) )[ 5 .. 7 ] ), 'error failed failed_tests', "a failed result's own fields follow error" );
    $self->eq_or_die( $doc->{failed}, 2, 'their values' );
    return 1;
}

sub test_unknown_word_json_error_document
{
    my ($self) = @_;
    my $repo = empty_dir( $self, 'unknown' );
    $self->in_dir( $repo, sub { $self->init_repo() } );
    my $r = kit_run( $self, $repo, 'bogus', 'json' );
    $self->eq_or_die( $r->{exit}, 1, 'refused', $r->{all} );
    my ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->eq_or_die( $rc, RETURN_OK, 'the error document on stdout', $r->{out} );
    $self->match_or_die( $doc->{error}{message} // '', qr/Unknown command 'bogus'/, 'naming the word' );
    return 1;
}

sub test_bare_noun_answers_advisory
{
    my ($self) = @_;
    my $r = $self->lib_call( 'runner', 'delegate', 'AAPP::Runner::Issue', 'issue word', [qw(log list)] );
    my $result = ref( $r->{ret}[0] ) eq 'HASH' ? $r->{ret}[0] : { rc => 'no result', message => '' };
    $self->eq_or_die( $result->{rc},      RETURN_OK,                                            'a noun without a word answers rc OK' );
    $self->eq_or_die( $result->{message}, "aapp issue <word>: log, list; see 'aapp help issue'", 'the advisory names its words and its help' );
    $self->eq_or_die( $r->{out}, '', 'nothing else printed' );
    return 1;
}

sub test_last_help_is_an_argument
{
    my ($self) = @_;
    my $repo = empty_dir( $self, 'lasthelp' );
    $self->in_dir( $repo, sub { $self->init_repo() } );
    my $r = kit_run( $self, $repo, qw(hooks list help) );
    $self->eq_or_die( $r->{exit}, 1, 'a last help is refused', $r->{all} );
    $self->match_or_die( $r->{all}, qr/'help'.*see 'aapp help hooks'/s, "naming help, ending see 'aapp help hooks'" );
    my $want = kit_run( $self, $repo, 'help' );
    foreach my $word (qw(-h --help)) {
        my $h = kit_run( $self, $repo, $word );
        $self->eq_or_die( $h->{exit}, 0, "aapp $word exits 0", $h->{all} );
        $self->eq_or_die( $h->{all}, $want->{all}, "aapp $word prints the catalog" );
    }
    return 1;
}

sub test_alias_forwards_to_canonical
{
    my ($self) = @_;
    my $table = "$self->{scratch}/aliases.$$.tsv";
    AAPP::Tests::write_text( $table, "# alias\tcanonical\treason\nold\tstatus\trenamed\nhelp\tstatus\tshadowed\n" );
    my ( $rc, $name ) = AAPP::Runner::canonical_name( 'old', $table );
    $self->eq_or_die( $rc,   RETURN_OK, 'an alias is found' );
    $self->eq_or_die( $name, 'status',  'and forwards to its canonical name' );
    ( $rc, $name ) = AAPP::Runner::canonical_name( 'help', $table );
    $self->eq_or_die( $name, 'help', 'a canonical name is found before the table' );
    ( $rc, $name ) = AAPP::Runner::canonical_name( 'nosuch', $table );
    $self->eq_or_die( $rc, RETURN_FAIL, 'an unknown name is refused' );
    $self->match_or_die( $name, qr/Unknown command 'nosuch'/, 'naming it' );
    return 1;
}

sub test_alias_table_lines_need_reason
{
    my ($self) = @_;
    my $table = "$self->{scratch}/aliases-bad.$$.tsv";
    AAPP::Tests::write_text( $table, "# alias\tcanonical\treason\nold\tstatus\n" );
    my ( $rc, $message ) = AAPP::Runner::alias_table($table);
    $self->eq_or_die( $rc, RETURN_FAIL, 'a line without a reason fails' );
    $self->match_or_die( $message, qr/line 2/, 'naming the line' );
    AAPP::Tests::write_text( $table, "# alias\tcanonical\treason\nold\tnosuch\trenamed\n" );
    ( $rc, $message ) = AAPP::Runner::alias_table($table);
    $self->eq_or_die( $rc, RETURN_FAIL, 'a line naming an unknown canonical name fails' );
    $self->match_or_die( $message, qr/nosuch/, 'naming it' );
    ( $rc, $message ) = AAPP::Runner::alias_table("$self->{kit}/lib/aliases.tsv");
    $self->eq_or_die( $rc, RETURN_OK, "the kit's own table passes", $message );
    return 1;
}

sub test_declared_stream_to_stderr_under_json
{
    my ($self) = @_;
    my $code = <<'END';
use AAPP::Constants qw(RETURN_OK);
sub stream { return 1; }
sub run { print "ok 1 - streamed\n"; return { rc => RETURN_OK, message => 'done', data => { passed => 1 } }; }
END
    my $r = fixture_command( $self, 'streamer', $code, 'json' );
    $self->eq_or_die( $r->{exit}, 0, 'exit', $r->{err} );
    $self->match_or_die( $r->{err}, qr/ok 1 - streamed/, 'the stream on stderr under json' );
    my ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->eq_or_die( $rc, RETURN_OK, 'stdout holds one object', $r->{out} );
    $self->eq_or_die( $doc->{passed}, 1, 'the result at the end' );
    return 1;
}

sub test_bare_number_refused
{
    my ($self) = @_;
    my $code = <<'END';
use AAPP::Constants qw(RETURN_NOT_FOUND);
sub run { return RETURN_NOT_FOUND; }
END
    my $r = fixture_command( $self, 'oldstyle', $code );
    $self->eq_or_die( $r->{exit}, 1, 'a bare number is refused, exit 1', $r->{err} );
    $self->match_or_die( $r->{err}, qr/\[ ERROR\s*\].*'oldstyle' returned no result/, 'naming the command' );
    return 1;
}

sub test_print_msg_non_ascii_no_warning
{
    my ($self) = @_;
    my $r = $self->run_cmd( $^X, "-I$self->{kit}/lib", '-MAAPP::Logger', '-e', 'AAPP::Logger::print_msg(0, "\x{274C} Caf\x{e9} na\x{ef}ve r\x{e9}sum\x{e9}", 0)' );
    $self->true_or_die( $r->{err} !~ /Wide character/, 'no Wide character warning', $r->{err} );
    $self->match_or_die( $r->{err}, qr/Café naïve résumé/, 'the text printed as UTF-8' );
    return 1;
}

sub test_ask_prints_view_and_question
{
    my ($self) = @_;
    my $r = asked( $self, 1, "  ff \n", sub { AAPP::Logger::ask( 'Land P-7 with: squash / ff? ', 'line one', 'line two' ) } );
    $self->eq_or_die( $r->{out}, "line one\nline two\nLand P-7 with: squash / ff? ", 'the view, then the question, untagged on stdout', $r->{err} );
    $self->eq_or_die( join( ' ', @{ $r->{ret} } ), RETURN_OK . ' ff', 'the answer, trimmed' );
    $self->eq_or_die( $r->{log}, '', 'nothing is logged' );
    return 1;
}

sub test_ask_without_terminal
{
    my ($self) = @_;
    foreach my $call ( [ 'ask', sub { AAPP::Logger::ask( 'Name? ', 'a view' ) } ], [ 'confirm', sub { AAPP::Logger::confirm( 'Go?', 0, 'a view' ) } ] ) {
        my $r = asked( $self, 0, "y\n", $call->[1] );
        $self->eq_or_die( join( ' ', @{ $r->{ret} } ), RETURN_FAIL . ' ', "$call->[0] refuses without a terminal" );
        $self->eq_or_die( $r->{out} . $r->{err}, '', 'printing nothing' );
        $self->eq_or_die( $r->{rest}, "y\n", 'and reading nothing' );
    }
    return 1;
}

sub test_ask_under_json_to_stderr
{
    my ($self) = @_;
    my $r = asked( $self, 1, "n\n", sub { AAPP::Logger::confirm( 'Go?', 0, 'a view' ) }, to_stderr => 1 );
    $self->eq_or_die( $r->{out}, '', 'stdout holds no prompt' );
    $self->eq_or_die( $r->{err}, "a view\nGo? [y/N] ", 'the view and the question on stderr' );
    return 1;
}

sub test_ask_at_verbosity_zero
{
    my ($self) = @_;
    my $r = asked( $self, 1, "x\n", sub { AAPP::Logger::ask( 'Name? ', 'a view' ) }, verbosity => 0 );
    $self->eq_or_die( $r->{out}, "a view\nName? ", 'the view and the question print at verbosity 0' );
    return 1;
}

sub test_confirm_letters_and_default
{
    my ($self) = @_;
    my %hint = ( 0 => 'Go? [y/N] ', 1 => 'Go? [Y/n] ' );
    foreach my $default ( 0, 1 ) {
        my %want = ( "y\n" => 1, "Y\n" => 1, " y \n" => 1, "n\n" => 0, "N\n" => 0, "\n" => $default, '' => $default, "yes\n" => 0, "x\n" => 0 );
        foreach my $typed ( sort keys %want ) {
            my $r = asked( $self, 1, $typed, sub { AAPP::Logger::confirm( 'Go?', $default ) } );
            $self->eq_or_die( $r->{out}, $hint{$default}, "default $default shows its hint" );
            $self->eq_or_die( join( ' ', @{ $r->{ret} } ), RETURN_OK . " $want{$typed}", "default $default: '" . ( $typed =~ s/\n/\\n/r ) . "' answers $want{$typed}" );
        }
    }
    return 1;
}

sub test_one_terminal_check
{
    my ($self) = @_;
    my $kit = $self->{kit};
    my @hits;
    foreach my $file ( kit_files($kit) ) {
        next if $file eq 'lib/AAPP/Logger.pm';
        my $n = 0;
        foreach my $line ( split( /\n/, AAPP::Tests::read_text("$kit/$file") ) ) {
            $n++;
            push @hits, "$file:$n: $line" if $line !~ /^\s*#/ && $line =~ /-t\s+\*?STDIN\b/;
        }
    }
    $self->eq_or_die( join( "\n", @hits ), '', 'only AAPP::Logger::terminal asks whether a person can answer' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
