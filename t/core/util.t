package AAPP::T::Core::Util;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Util ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/util.md. Run alone: prove -l t/core/util.t
# Text class (P-159): every test calls AAPP::Util directly on arguments; no repository, no git, no sandbox.
# The counter tests are the exception: each makes a repository of its own for its setting.

# The spec most tests read against: one target, keywords of each count, two tokens, one text.
our %SPEC = (
    verb     => 'demo run',
    targets  => [ { name => 'id', count => 'one' } ],
    keywords => { reason => 'optional', file => 'optional-plus', owner => 'one', tag => 'one-plus' },
    tokens   => [qw(force keep-branch)],
    texts    => 1,
);

# Usage     : my ($rc, $value) = read_args(\%spec, @args)
# Purpose   : AAPP::Util::args_read with quiet unset, whatever an earlier test set.
# Returns   : args_read's answer.
sub read_args
{
    my ( $spec, @args ) = @_;
    local $AAPP::Runner::global_quiet = 0;
    return AAPP::Util::args_read( $spec, @args );
}

# Usage     : my $parsed = accepted( $self,\%spec, @args)
# Purpose   : Reads arguments that must be accepted.
# Returns   : The parsed hash; dies naming the refusal.
sub accepted
{
    my ( $self, $spec, @args ) = @_;
    my ( $rc, $value ) = read_args( $spec, @args );
    $self->eq_or_die( $rc, RETURN_OK, "accepted: @args" . ( $rc == RETURN_OK ? '' : " ($value)" ) );
    return $value;
}

# Usage     : my $message = refused( $self,\%spec, qr/why/, @args)
# Purpose   : Reads arguments that must be refused, with a message naming why and ending with the help pointer.
# Returns   : The message.
sub refused
{
    my ( $self, $spec, $why, @args ) = @_;
    my ( $rc, $message ) = read_args( $spec, @args );
    $self->eq_or_die( $rc, RETURN_FAIL, "refused: @args" );
    $self->match_or_die( $message, $why, "the refusal of '@args' says why" );
    my $verb = ( split( / /, $spec->{verb} ) )[0];
    $self->match_or_die( $message, qr/see 'aapp help \Q$verb\E'$/, "the refusal of '@args' ends with the help pointer" );
    return $message;
}

sub test_args_read_keywords_and_tokens
{
    my ($self) = @_;
    my $p = accepted( $self, \%SPEC, 'P-7', 'force', 'owner', 'P-2', 'file', 'a.pm', 'tag', 'x', 'file', 'b.pm', 'keep-branch', 'the text' );
    $self->eq_or_die( $p->{targets}[0],                       'P-7',      'the target' );
    $self->eq_or_die( $p->{keywords}{owner},                  'P-2',      'a one keyword holds its value' );
    $self->eq_or_die( join( ',', @{ $p->{keywords}{file} } ), 'a.pm,b.pm', 'a -plus keyword holds a list in order' );
    $self->eq_or_die( join( ',', @{ $p->{keywords}{tag} } ),  'x',        'a one-plus keyword given once' );
    $self->true_or_die( !exists $p->{keywords}{reason}, 'an optional keyword not given is absent' );
    $self->eq_or_die( join( ',', sort keys %{ $p->{tokens} } ), 'force,keep-branch', 'the tokens set' );
    $self->eq_or_die( join( '|', @{ $p->{texts} } ),           'the text',          'the text' );
    my %none = ( verb => 'demo none', keywords => { reason => 'optional' }, tokens => ['force'], texts => 0 );
    $p = accepted( $self, \%none, 'reason', 'r', 'force' );
    $self->eq_or_die( scalar( @{ $p->{texts} } ), 0, 'no text' );
    my %two = ( verb => 'demo two', texts => 2 );
    $p = accepted( $self, \%two, 'title', 'description' );
    $self->eq_or_die( join( '|', @{ $p->{texts} } ), 'title|description', 'two texts in order' );
    return 1;
}

sub test_args_read_targets_by_count
{
    my ($self) = @_;
    my %one = ( verb => 'demo one', targets => [ { name => 'a', count => 'one' }, { name => 'b', count => 'one' } ], tokens => ['force'] );
    my $p   = accepted( $self, \%one, 'x', 'y', 'force' );
    $self->eq_or_die( join( ',', @{ $p->{targets} } ), 'x,y', 'two one targets in order, before the token' );
    refused( $self, \%one, qr/<b>/, 'x' );
    my %opt = ( verb => 'demo opt', targets => [ { name => 'remote', count => 'optional' } ], tokens => ['hook'] );
    $p = accepted( $self, \%opt, 'hook' );
    $self->true_or_die( !defined $p->{targets}[0], 'an optional target not given' );
    $p = accepted( $self, \%opt, 'origin', 'hook' );
    $self->eq_or_die( $p->{targets}[0], 'origin', 'an optional target given' );
    my %plus = ( verb => 'demo plus', targets => [ { name => 'sha', count => 'one-plus' } ], texts => 0 );
    $p = accepted( $self, \%plus, 'a1', 'b2', 'c3' );
    $self->eq_or_die( join( ',', @{ $p->{targets}[0] } ), 'a1,b2,c3', 'a one-plus target is a list' );
    refused( $self, \%plus, qr/<sha>/ );
    my %any = ( verb => 'demo any', targets => [ { name => 'id', count => 'optional-plus' } ], texts => 1 );
    $p = accepted( $self, \%any, 'the text' );
    $self->eq_or_die( scalar( @{ $p->{targets}[0] } ), 0, 'an optional-plus target may be empty; the text is kept' );
    $p = accepted( $self, \%any, 'P-1', 'P-2', 'the text' );
    $self->eq_or_die( join( ',', @{ $p->{targets}[0] } ), 'P-1,P-2', 'an optional-plus target leaves the text' );
    return 1;
}

sub test_args_read_target_check_refused
{
    my ($self) = @_;
    my $called = 0;
    my $check  = sub {
        my ($given) = @_;
        $called++;
        print "NOISE ON STDOUT\n";
        print STDERR "NOISE ON STDERR\n";
        return $given =~ /^P-[0-9]+$/ ? ( RETURN_OK, uc $given ) : ( RETURN_FAIL, 'not a plan id' );
    };
    my %spec = ( verb => 'demo check', targets => [ { name => 'plan-id', count => 'one', check => $check } ] );
    my $r    = $self->lib_call( 'util', 'args_read', \%spec, 'bogus' );
    $self->eq_or_die( $r->{ret}[0], RETURN_FAIL, 'a target its check refuses is refused' );
    $self->match_or_die( $r->{ret}[1], qr/<plan-id> 'bogus'/, 'the refusal names the target and the value' );
    $self->eq_or_die( $r->{out} . $r->{err}, '', 'the check is called silent' );
    my $p = accepted( $self, \%spec, 'P-3' );
    $self->eq_or_die( $p->{targets}[0], 'P-3', 'an accepted target' );
    $self->true_or_die( $called >= 1, 'the check was called' );
    my %word = ( verb => 'demo word', targets => [ { name => 'type', count => 'one', check => sub { AAPP::Util::snake_word( $_[0], [qw(CORE CLI)], 32 ) } } ] );
    $p = accepted( $self, \%word, 'cli' );
    $self->eq_or_die( $p->{targets}[0], 'CLI', "a check's second value replaces the target (the allowed spelling)" );
    return 1;
}

sub test_args_read_spec_last_target_only
{
    my ($self) = @_;
    foreach my $count (qw(optional one-plus optional-plus)) {
        my %spec = ( verb => 'demo spec', targets => [ { name => 'a', count => $count }, { name => 'b', count => 'one' } ] );
        my ( $rc, $message ) = read_args( \%spec, 'x', 'y' );
        $self->eq_or_die( $rc, RETURN_FAIL, "a $count target before another is refused" );
        $self->match_or_die( $message, qr/only the last target/, "the spec refusal for $count says why" );
    }
    my %bad = ( verb => 'demo spec', keywords => { reason => 'sometimes' } );
    my ( $rc, $message ) = read_args( \%bad, 'reason', 'x' );
    $self->eq_or_die( $rc, RETURN_FAIL, 'an unknown count is refused' );
    return 1;
}

sub test_args_read_keyword_takes_next
{
    my ($self) = @_;
    my $p = accepted( $self, \%SPEC, 'P-7', 'owner', 'force', 'tag', 'file', 'the text' );
    $self->eq_or_die( $p->{keywords}{owner},             'force', 'a keyword value equal to a token stays the value' );
    $self->eq_or_die( join( ',', @{ $p->{keywords}{tag} } ), 'file',  'a keyword value equal to a keyword stays the value' );
    $self->true_or_die( !exists $p->{tokens}{force}, 'the token is not set' );
    return 1;
}

sub test_args_read_word_is_word
{
    my ($self) = @_;
    refused( $self, \%SPEC, qr/text/, 'P-7', 'owner', 'P-2', 'tag', 'x', 'force' );
    my %spec = ( verb => 'demo word', tokens => ['force'], texts => 1 );
    refused( $self, \%spec, qr/text/, 'force' );
    return 1;
}

sub test_args_read_unknown_refuses_all
{
    my ($self) = @_;
    my $m = refused( $self, \%SPEC, qr/'bogus'/, 'P-7', 'force', 'bogus', 'owner', 'P-2', 'tag', 'x', 'the text' );
    my %none = ( verb => 'demo none', tokens => ['force'] );
    refused( $self, \%none, qr/[Uu]nknown argument 'bogus'/, 'force', 'bogus' );
    return 1;
}

sub test_args_read_refusals
{
    my ($self) = @_;
    refused( $self, \%SPEC, qr/'reason' needs a value/,   'P-7', 'owner', 'P-2', 'tag', 'x', 'reason' );
    refused( $self, \%SPEC, qr/'reason' needs a value/,   'P-7', 'owner', 'P-2', 'tag', 'x', 'reason', '', 'text' );
    refused( $self, \%SPEC, qr/'reason' .*at most once/,  'P-7', 'owner', 'P-2', 'tag', 'x', 'reason', 'a', 'reason', 'b', 'text' );
    refused( $self, \%SPEC, qr/'owner' is required/,      'P-7', 'tag', 'x', 'text' );
    refused( $self, \%SPEC, qr/'tag' is required/,        'P-7', 'owner', 'P-2', 'text' );
    refused( $self, \%SPEC, qr/'force' comes after a text/, 'P-7', 'owner', 'P-2', 'tag', 'x', 'text', 'force' );
    refused( $self, \%SPEC, qr/'owner' comes after a text/, 'P-7', 'tag', 'x', 'text', 'owner', 'P-2' );
    refused( $self, \%SPEC, qr/one text/,                 'P-7', 'owner', 'P-2', 'tag', 'x' );
    refused( $self, \%SPEC, qr/one text/,                 'P-7', 'owner', 'P-2', 'tag', 'x', 'a', 'b' );
    refused( $self, \%SPEC, qr/empty text/,               'P-7', 'owner', 'P-2', 'tag', 'x', '' );
    refused( $self, \%SPEC, qr/<id>/,                     'owner', 'P-2', 'tag', 'x', 'text' );
    return 1;
}

sub test_args_read_prints_nothing
{
    my ($self) = @_;
    my $r = $self->lib_call( 'util', 'args_read', \%SPEC, 'P-7', 'bogus' );
    $self->eq_or_die( $r->{ret}[0], RETURN_FAIL, 'refused' );
    $self->true_or_die( defined $r->{ret}[1] && $r->{ret}[1] ne '', 'with its message' );
    $self->eq_or_die( $r->{out} . $r->{err}, '', 'nothing printed' );
    return 1;
}

sub test_args_read_quiet_by_spec
{
    my ($self) = @_;
    my %loud  = ( verb => 'demo loud', texts => 0 );
    my %quiet = ( verb => 'demo quiet', texts => 0, quiet => 1 );
    local $AAPP::Runner::global_quiet = 1;
    my ( $rc, $message ) = AAPP::Util::args_read( \%loud );
    $self->eq_or_die( $rc, RETURN_FAIL, 'quiet is refused when the spec does not take it' );
    $self->match_or_die( $message, qr/'quiet'.*see 'aapp help demo'$/, 'naming quiet' );
    ($rc) = AAPP::Util::args_read( \%quiet );
    $self->eq_or_die( $rc, RETURN_OK, 'quiet is taken when the spec takes it' );
    return 1;
}

sub test_snake_word_list_and_text
{
    my ($self) = @_;
    my @types = qw(CORE CLI DOCS);
    my ( $rc, $spelling ) = AAPP::Util::snake_word( 'cli', \@types, 32 );
    $self->eq_or_die( $rc,       RETURN_OK, 'a list matched regardless of case' );
    $self->eq_or_die( $spelling, 'CLI',     "the list's spelling returned" );
    ( $rc, $spelling ) = AAPP::Util::snake_word( 'HIGH', 'High', 10 );
    $self->eq_or_die( $rc,       RETURN_OK, 'a single text matched regardless of case' );
    $self->eq_or_die( $spelling, 'High',    "the text's spelling returned" );
    ( $rc, $spelling ) = AAPP::Util::snake_word( 'net', \@types, 32 );
    $self->eq_or_die( $rc, RETURN_FAIL, 'a word off the list is refused' );
    $self->match_or_die( $spelling, qr/CORE, CLI, DOCS/, 'naming the allowed words' );
    return 1;
}

sub test_snake_word_refusals
{
    my ($self) = @_;
    foreach my $given ( 'a-b', 'a b', '', 'x' x 33 ) {
        my ( $rc, $message ) = AAPP::Util::snake_word( $given, ['x' x 33], 32 );
        $self->eq_or_die( $rc, RETURN_FAIL, "'$given' is refused" );
        $self->true_or_die( defined $message && $message ne '', "with a message for '$given'" );
    }
    return 1;
}

sub test_allow_list_exact
{
    my ($self) = @_;
    my @severities = qw(Critical High Medium Low);
    my ( $rc, $value ) = AAPP::Util::allow_list( 'High', \@severities );
    $self->eq_or_die( $rc,    RETURN_OK, 'a word of the list is accepted' );
    $self->eq_or_die( $value, 'High',    'and returned as given' );
    foreach my $given ( 'high', 'HIGH', ' High', 'Hi', '', undef ) {
        my $shown = $given // 'undef';
        ( $rc, $value ) = AAPP::Util::allow_list( $given, \@severities );
        $self->eq_or_die( $rc, RETURN_FAIL, "'$shown' is refused: no case folding, no pattern" );
        $self->match_or_die( $value, qr/Critical, High, Medium, Low/, "naming the allowed words for '$shown'" );
    }
    return 1;
}

sub test_plan_number_bare
{
    my ($self) = @_;
    foreach my $given ( '128', 'P-128', 'P128', 'p128', 'P-0128', 'P128-slug.md', '.plans/current/P128-slug.md' ) {
        $self->eq_or_die( AAPP::Util::plan_number($given) // 'none', 128, "'$given' gives 128" );
    }
    foreach my $given ( '#128', '128x', '' ) {
        $self->eq_or_die( AAPP::Util::plan_number($given) // 'none', 'none', "'$given' gives none" );
    }
    return 1;
}

# Usage     : my $r = in_repo($self, sub { ... })
# Purpose   : Runs a counter test in a repository of its own (the other tests here need none).
# Returns   : What the sub returns.
sub in_repo
{
    my ( $self, $code ) = @_;
    File::Path::make_path('counter_repo');
    return $self->in_dir( 'counter_repo', sub { $self->init_repo(); return $code->() } );
}

sub test_counter_peek_and_claim
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $get = sub { $self->run_cmd( 'git', 'config', '--get', 'aapp.testId' )->{out} =~ s/\s+$//r };
            $self->eq_or_die( "@{ $self->lib_call( 'util', 'counter_peek', 'aapp.testId', 'Test ID' )->{ret} }", RETURN_OK . ' 1', 'unset without a seeder: 1' );
            $self->ok_cmd( 'git', 'config', 'aapp.testId', '25' );
            $self->eq_or_die( $self->lib_call( 'util', 'counter_peek', 'aapp.testId', 'Test ID' )->{ret}[1], 25, 'peek reads the setting' );
            $self->eq_or_die( $get->(), '25', 'and leaves it' );
            $self->eq_or_die( $self->lib_call( 'util', 'counter_claim', 'aapp.testId', 'Test ID' )->{ret}[1], 25, 'claim gives the value' );
            $self->eq_or_die( $get->(), '26', 'and stores the next one' );
            return 1;
        }
    );
    return 1;
}

sub test_counter_seed_and_refusal
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $seeder = sub { return ( RETURN_OK, 40 ) };
            $self->eq_or_die( $self->perl_call( {}, 'AAPP::Util', 'counter_claim', 'aapp.testId', 'Test ID', $seeder )->{ret}[1], 40, 'unset: the seeder gives the first' );
            $self->eq_or_die( $self->run_cmd( 'git', 'config', '--get', 'aapp.testId' )->{out} =~ s/\s+$//r, '41', 'the next is stored' );
            $self->ok_cmd( 'git', 'config', 'aapp.testId', 'corrupt' );
            my $ret = $self->lib_call( 'util', 'counter_claim', 'aapp.testId', 'Test ID' )->{ret};
            $self->true_or_die( $ret->[0] != RETURN_OK && $ret->[1] =~ /not an integer: 'corrupt'/, 'a value that is not a whole number is refused', "@{$ret}" );
            $self->eq_or_die( $self->run_cmd( 'git', 'config', '--get', 'aapp.testId' )->{out} =~ s/\s+$//r, 'corrupt', 'and left as it is' );
            return 1;
        }
    );
    return 1;
}

sub test_counter_past
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $past = sub { $self->lib_call( 'util', 'counter_past', 'aapp.testId', $_[0] ); return $self->run_cmd( 'git', 'config', '--get', 'aapp.testId' )->{out} =~ s/\s+$//r };
            $self->eq_or_die( $past->(88), '89', 'unset: the id plus one' );
            $self->eq_or_die( $past->(89), '90', 'at the id: the id plus one' );
            $self->eq_or_die( $past->(50), '90', 'a higher counter stays' );
            $self->ok_cmd( 'git', 'config', 'aapp.testId', 'corrupt' );
            $self->eq_or_die( $past->(7), '8', 'not a whole number: the id plus one' );
            return 1;
        }
    );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
