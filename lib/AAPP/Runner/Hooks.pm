package AAPP::Runner::Hooks;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Hook   ();
use AAPP::JSON   ();
use AAPP::Paths  ();
use AAPP::Runner ();

# The words of 'aapp hooks'.
our @WORDS = qw(list events test add remove);

# The text of each hook state in 'hooks list'.
our %BADGE = (
    valid          => '✅ VALID',
    inert_sample   => '⚠️  INERT SAMPLE',
    missing        => '❌ MISSING',
    not_executable => '❌ NOT EXECUTABLE',
    sha_mismatch   => '⚠️  SHA MISMATCH',
);

# Usage     : AAPP::Runner::Hooks->run( ( list | events | test | add | remove ) …)
# Purpose   : The hooks noun: reads its first parameter and runs AAPP::Runner::Hooks::<Word>; a bare noun
#             answers the advisory.
# Returns   : The word's result; a refusal for an unknown word.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::delegate( 'AAPP::Runner::Hooks', 'hooks word', \@WORDS, @args );
}

# Usage     : my ($rc, $why) = event_check($event)
# Purpose   : The event 'add' and 'remove' are given: it is needed, and one of the catalog.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub event_check
{
    my ($event) = @_;
    return ( RETURN_FAIL, "A script is registered for an event: <path> event <event>" ) if !defined $event;
    return ( RETURN_OK, '' ) if grep { $_ eq $event } AAPP::Hook::events();
    return ( RETURN_FAIL, "Unknown event '$event'. Known: " . join( ', ', AAPP::Hook::events() ) );
}

# Usage     : my $why = root_missing('add', @args)
# Purpose   : On a system install 'add' and 'remove' are root's: why this user is refused, with the full
#             line to run.
# Returns   : The sentence, or undef when the command may go on.
sub root_missing
{
    my (@words) = @_;
    return if !AAPP::Paths::system_installed();
    require AAPP::SystemInstall;
    return if $AAPP::SystemInstall::SYS{euid}->() == 0;
    return "On a system install the hooks of a machine are changed by root only. Run: " . AAPP::Hook::command_text(@words);
}

# Usage     : my $data = change_data('registered', \@hooks, $committed)
# Purpose   : The data of 'add' and 'remove': the hooks under the word given, and whether the team's
#             registry was committed.
# Returns   : Hash ref.
sub change_data
{
    my ( $word, $hooks, $committed ) = @_;
    my @rows;
    foreach my $hook ( @{$hooks} ) {
        my %row;
        AAPP::JSON::set_key( \%row, $_->[0], $hook->{ $_->[1] } )
            foreach grep { defined $hook->{ $_->[1] } } [ event => 'event' ], [ path => 'path' ], [ sha256 => 'hash' ], [ timeout => 'timeout' ], [ mode => 'mode' ];
        push @rows, \%row;
    }
    my %data;
    AAPP::JSON::set_key( \%data, $word,       \@rows );
    AAPP::JSON::set_key( \%data, 'committed', $committed ? $AAPP::JSON::true : $AAPP::JSON::false );
    return \%data;
}

# Usage     : my @lines = catalog_view(\@groups)
# Purpose   : The lifecycle events catalog as text: each group's title and its events.
# Returns   : The view's lines.
sub catalog_view
{
    my ($groups) = @_;
    my @lines = ( '📋 Supported Lifecycle Events Catalog (Pre/On/Post Timing Taxonomy):', '' );
    foreach my $i ( 0 .. $#{$groups} ) {
        push @lines, '' if $i;
        push @lines, "  $groups->[$i]{title}";
        push @lines, map { sprintf( '     • %-21s %s', $_->{event}, $_->{description} ) } @{ $groups->[$i]{events} };
    }
    return @lines;
}

# Usage     : my @lines = list_view($data)
# Purpose   : 'hooks list' as text: the registered hooks with their mode, timeout and state, the catalog
#             when none is registered, and the hook samples.
# Returns   : The view's lines.
sub list_view
{
    my ($data) = @_;
    my @lines = ("🪝 AAPP Lifecycle Hooks ($data->{registry})");
    foreach my $hook ( @{ $data->{hooks} } ) {
        my $timeout = $hook->{timeout};    # a copy: printing must not turn the data's number into a string
        push @lines, sprintf( '  • %-12s -> %-45s [%s, %ss] (%s)', $hook->{event}, $hook->{path}, $hook->{mode}, $timeout, $BADGE{ $hook->{state} } );
    }
    if ( $data->{local_disabled} && grep { $_->{mode} eq $AAPP::Hook::LOCAL_MODE } @{ $data->{hooks} } ) {
        push @lines, "  ⚠️  Hooks of mode 'local' do not run: $AAPP::Hook::ALLOW_LOCAL_KEY is false";
    }
    if ( !@{ $data->{hooks} } ) {
        push @lines, '  ℹ️  No lifecycle hooks are registered on this machine.', '';
        push @lines, catalog_view( [ AAPP::Hook::catalog() ] );
    }
    push @lines, '';
    push @lines, samples_view( $data->{samples}, 'Hook',
        "cp \"$data->{samples}{dir}/<file>\" .agents/hooks/<name> && " . AAPP::Hook::command_text(qw(add .agents/hooks/<name> event <event>)) );
    return @lines;
}

# Usage     : my @lines = samples_view($samples, 'Hook', $adopt)
# Purpose   : The samples block of 'hooks list' and 'plugins list': the samples on disk and how to adopt
#             one, or where they are documented.
# Returns   : The view's lines.
sub samples_view
{
    my ( $samples, $label, $adopt ) = @_;
    if ( $samples->{dir} ne '' ) {
        my @names = @{ $samples->{names} };
        return () if !@names;
        return ( "  📦 Available $label Samples (" . scalar(@names) . '):', "    • Location:  $samples->{location}", '    • Available: ' . join( ', ', @names ), "    • To adopt:  $adopt" );
    }
    return ( '  📦 Reference Samples:', '    • Documented in MANUAL.md and at:', "      $samples->{url}", "    • Install globally to retain local samples: 'aapp install'" );
}

1;
