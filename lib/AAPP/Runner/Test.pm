package AAPP::Runner::Test;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Paths ();
use AAPP::Runner ();
use AAPP::Tests ();
use AAPP::Util ();

# A test name or selector: any argument but an empty one; AAPP::Tests::select_tests decides what matches.
my $NAME_CHECK = sub { return ( $_[0] // '' ) ne '' ? 1 : 0 };

# The modifiers every form takes after its names.
my %MODIFIERS = ( tokens => [qw(list strict bail)], keywords => { jobs => 'optional' }, quiet => 1, texts => 0 );

# 'test [ <selector> [ <selector> ]... ] [ list ] [ strict ] [ bail ] [ jobs <n> ]'
our %SPEC = ( verb => 'test', targets => [ { name => 'selector', count => 'optional-plus', check => $NAME_CHECK } ], %MODIFIERS );

# 'test verb [ <name> [ <name> ]... ] …' and 'test file <name> [ <name> ]... …'
our %WORD_SPEC = (
    verb => { verb => 'test verb', targets => [ { name => 'name', count => 'optional-plus', check => $NAME_CHECK } ], %MODIFIERS },
    file => { verb => 'test file', targets => [ { name => 'name', count => 'one-plus',      check => $NAME_CHECK } ], %MODIFIERS },
);

# Usage     : if ( AAPP::Runner::Test->stream() ) { ... }
# Purpose   : Declares the run a stream: each file's TAP lines print as it ends, to stderr under json.
# Returns   : 1
sub stream { return 1; }

# Usage     : AAPP::Runner::Test->run([ verb | file ] [ <name>... ] [ list ] [ strict ] [ bail ] [ jobs <n> ])
# Purpose   : 'aapp test': runs the kit's Perl test files under t/ (never the current repository's)
#             through AAPP::Tests, then gives the run's counts.
# Returns   : The result: the summary's message and its counts, failed and skipped tests (the listed tests
#             under 'list'); rc RETURN_FAIL when a test failed; a refusal when nothing ran.
sub run
{
    my ( $class, @args ) = @_;
    my $word = ( @args && exists $WORD_SPEC{ $args[0] } ) ? shift(@args) : '';
    my ( $rc, $parsed ) = AAPP::Util::args_read( $word ne '' ? $WORD_SPEC{$word} : \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $jobs = $parsed->{keywords}{jobs};
    if ( defined $jobs && $jobs !~ /^[1-9][0-9]*$/ ) {
        return AAPP::Runner::refusal("'jobs' needs a positive number, not '$jobs'; see 'aapp help test'");
    }
    my $kit = $ENV{AAPP_BASE} || AAPP::Paths::kit_dir();
    if ( !-d "$kit/t" ) {
        return AAPP::Runner::refusal("[Test Runner] No test directory '$kit/t'.");
    }
    my %opt = ( select => [], ( map { ( $_ => $parsed->{tokens}{$_} ? 1 : 0 ) } qw(list strict bail) ), quiet => $AAPP::Runner::global_quiet ? 1 : 0 );
    $opt{jobs} = $jobs if defined $jobs;
    my $names = $parsed->{targets}[0];
    if ( $word eq 'verb' ) {
        $opt{verbs} = $names;
    } elsif ( $word eq 'file' ) {
        $opt{files} = $names;
    } else {
        $opt{select} = $names;
    }
    my ( $run_rc, $summary ) = do {
        local $AAPP::Logger::quiet = 0;
        AAPP::Tests->new( kit => $kit )->run_cli( \%opt );
    };
    if ( ref($summary) ne 'HASH' ) {
        return AAPP::Runner::refusal($summary);
    }
    my $message = delete( $summary->{message} ) // '';
    return { rc => $run_rc, message => $message, data => $summary, notices => [] };
}

1;
