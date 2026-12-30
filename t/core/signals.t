package AAPP::T::Core::Signals;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Find ();
use File::Path ();
use AAPP::Constants qw(RETURN_ERROR LOG_KEY %EXIT_FOR);
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/signals.md. Run alone: prove -l t/core/signals.t
# The handlers are process-wide, so each test runs its code in a perl process of its own, in an empty
# repository whose aapp.logFile is set.

# The hook modules: each installs the handlers after hook_start.
our @HOOKS = map {"lib/AAPP/Hooks/$_.pm"} qw(PreCommit CommitMsg PostCommit PostRewrite PreCommitDevelop WriteGuard);

# Usage     : my $r = sig_run($self, $name, $code)
# Purpose   : Runs Perl code with AAPP::Signals loaded in a process, in an empty repository of its own
#             with aapp.logFile set.
# Returns   : { exit, out, err, log }: the log file's text ('' when nothing was logged).
sub sig_run
{
    my ( $self, $name, $code ) = @_;
    my $dir = "$self->{scratch}/signals-$name.$$";
    File::Path::make_path($dir);
    my $log = "$dir/.git/aapp.log";
    my $r   = $self->in_dir(
        $dir,
        sub {
            $self->init_repo();
            $self->ok_cmd( 'git', 'config', LOG_KEY, $log );
            return $self->run_cmd( $^X, "-I$self->{kit}/lib", '-MAAPP::Signals', '-MAAPP::Logger', '-e', $code );
        }
    );
    return { %{$r}, log => -f $log ? AAPP::Tests::read_text($log) : '' };
}

# Usage     : my @lines = logged($r, qr/.../)
# Purpose   : The log lines of a run that match a pattern.
# Returns   : The lines.
sub logged
{
    my ( $r, $re ) = @_;
    return grep {/$re/} split( /\n/, $r->{log} );
}

# Usage     : my @files = kit_modules($self)
# Purpose   : The kit's Perl files: aapp and every module under lib/, relative to the kit.
# Returns   : The paths, sorted.
sub kit_modules
{
    my ($self) = @_;
    my $kit = $self->{kit};
    my @files = ('aapp');
    File::Find::find( { no_chdir => 1, wanted => sub { push @files, substr( $File::Find::name, length($kit) + 1 ) if /\.pm$/ } }, "$kit/lib" );
    return sort @files;
}

sub test_warn_through_print_msg
{
    my ($self) = @_;
    my $r = sig_run( $self, 'warn', 'AAPP::Signals::install(); $AAPP::Logger::command = "demo"; $AAPP::Logger::verbosity = 0; warn "careful\n"; exit 0;' );
    $self->eq_or_die( $r->{exit}, 0, 'a warning does not stop the run', $r->{err} );
    $self->eq_or_die( $r->{err}, "[ WARN   ] [ demo ] [Perl::Warning] careful\n", 'the warning prints through print_msg, naming the command, at verbosity 0' );
    my @lines = logged( $r, qr/\[Perl::Warning\] careful/ );
    $self->eq_or_die( scalar(@lines), 1, 'and is logged once', $r->{log} );
    $self->match_or_die( $lines[0], qr/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ \S+ \S+ \d+ \[ WARN   \] \[ demo \] \[Perl::Warning\] careful$/, 'as the printed line' );
    return 1;
}

sub test_warn_handler_no_loop
{
    my ($self) = @_;
    my $code = 'AAPP::Signals::install(); my $n = 0; no warnings "redefine"; *AAPP::Logger::print_msg = sub { $n++; warn "inner\n"; return 1 };'
        . ' warn "outer\n"; print "calls=$n\n"; exit 0;';
    my $r = sig_run( $self, 'loop', $code );
    $self->eq_or_die( $r->{exit}, 0, 'the run goes on', $r->{err} );
    $self->eq_or_die( $r->{out}, "calls=1\n", 'the handler ran once' );
    $self->eq_or_die( $r->{err}, "inner\n", 'the inner warning prints as Perl prints it' );
    return 1;
}

sub test_hook_warning_names_hook
{
    my ($self) = @_;
    my $r = sig_run( $self, 'hook', 'AAPP::Logger::hook_start("pre-commit"); AAPP::Signals::install(); warn "odd\n"; exit 0;' );
    $self->match_or_die( $r->{err}, qr/^\[ WARN   \] \[ pre-commit \] \[Perl::Warning\] odd$/m, 'the warning names the hook', $r->{err} );
    $self->eq_or_die( scalar( logged( $r, qr/\[ pre-commit \] \[Perl::Warning\] odd/ ) ), 1, 'and is logged', $r->{log} );
    return 1;
}

sub test_die_prints_fatal_line
{
    my ($self) = @_;
    my $r = sig_run( $self, 'die', 'AAPP::Signals::install(); die "AAPP: broken\n";' );
    $self->eq_or_die( $r->{exit}, $EXIT_FOR{ RETURN_ERROR() }, "exits with RETURN_ERROR's code", $r->{err} );
    $self->match_or_die( $r->{err}, qr/^\[ FATAL  \] \[FATAL ERROR\]:\[AAPP\] broken \(file: \S+ line: \d+\)$/m, 'the fatal line on stderr' );
    $self->eq_or_die( scalar( logged( $r, qr/\[ FATAL  \] \[FATAL ERROR\]:\[AAPP\] broken/ ) ), 1, 'and in the log', $r->{log} );
    my $caught = sig_run( $self, 'eval', 'AAPP::Signals::install(); eval { die "AAPP: inside\n" }; print "caught: $@"; exit 0;' );
    $self->eq_or_die( "$caught->{exit} $caught->{out}", "0 caught: AAPP: inside\n", 'a die inside an eval is left to the eval', $caught->{err} );
    return 1;
}

sub test_interrupt_runs_cleanups
{
    my ($self) = @_;
    my $code = '$| = 1; AAPP::Signals::install(); AAPP::Signals::add_cleanup(sub { print "first\n" }); AAPP::Signals::add_cleanup(sub { print "second\n" });'
        . ' kill "TERM", $$; sleep 5; print "not reached\n";';
    my $r = sig_run( $self, 'term', $code );
    $self->eq_or_die( $r->{out}, "second\nfirst\n", 'the cleanups ran, last added first', $r->{err} );
    $self->eq_or_die( $r->{exit}, $EXIT_FOR{ RETURN_ERROR() }, "exits with RETURN_ERROR's code" );
    return 1;
}

sub test_cleanups_add_and_clear
{
    my ($self) = @_;
    my $code = '$| = 1; AAPP::Signals::install(); AAPP::Signals::add_cleanup(sub { print "a\n" }); AAPP::Signals::clear_cleanups();'
        . ' AAPP::Signals::add_cleanup(sub { print "b\n" }); kill "TERM", $$; sleep 5;';
    my $r = sig_run( $self, 'clear', $code );
    $self->eq_or_die( $r->{out}, "b\n", 'clear_cleanups emptied the list, add_cleanup appended', $r->{err} );
    my @named;
    foreach my $file ( kit_modules($self) ) {
        my $n = 0;
        foreach my $line ( split( /\n/, AAPP::Tests::read_text("$self->{kit}/$file") ) ) {
            $n++;
            push @named, "$file:$n: $line" if $line =~ /\@(?:\w+::)+cleanups\b/;
        }
    }
    $self->eq_or_die( join( "\n", @named ), '', 'no module names the cleanup list' );
    return 1;
}

sub test_every_entry_installs
{
    my ($self) = @_;
    my @missing;
    foreach my $file ( 'lib/AAPP/Runner.pm', 'lib/AAPP/Tests.pm', @HOOKS ) {
        push @missing, $file if AAPP::Tests::read_text("$self->{kit}/$file") !~ /AAPP::Signals::install\(\)/;
    }
    $self->eq_or_die( join( ', ', @missing ), '', 'every entry installs the handlers' );
    my @setters;
    foreach my $file ( kit_modules($self) ) {
        next if $file eq 'lib/AAPP/Signals.pm';
        my $n = 0;
        foreach my $line ( split( /\n/, AAPP::Tests::read_text("$self->{kit}/$file") ) ) {
            $n++;
            push @setters, "$file:$n: $line" if $line !~ /^\s*#/ && $line =~ /\$SIG\{\s*['"]?__(?:WARN|DIE)__/;
        }
    }
    $self->eq_or_die( join( "\n", @setters ), '', 'no warn or die handler is set outside AAPP::Signals' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
