package AAPP::Runner::Hooks;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Hook   ();
use AAPP::Runner ();

# The words of 'aapp hooks'.
our @WORDS = qw(list events test hash);

# The text of each hook state in 'hooks list'.
our %BADGE = (
    valid          => '✅ VALID',
    inert_sample   => '⚠️  INERT SAMPLE',
    missing        => '❌ MISSING',
    not_executable => '❌ NOT EXECUTABLE',
    sha_mismatch   => '⚠️  SHA MISMATCH',
);

# Usage     : AAPP::Runner::Hooks->run( ( list | events | test | hash ) …)
# Purpose   : The hooks noun: reads its first parameter and runs AAPP::Runner::Hooks::<Word>; a bare noun
#             answers the advisory.
# Returns   : The word's result; a refusal for an unknown word.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::delegate( 'AAPP::Runner::Hooks', 'hooks word', \@WORDS, @args );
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
# Purpose   : 'hooks list' as text: the registered hooks with their mode, timeout and state, the git
#             config overrides, the catalog when none is registered, and the hook samples.
# Returns   : The view's lines.
sub list_view
{
    my ($data) = @_;
    my @lines = ("🪝 AAPP Lifecycle Hooks ($data->{registry})");
    foreach my $hook ( @{ $data->{hooks} } ) {
        my $timeout = $hook->{timeout};    # a copy: printing must not turn the data's number into a string
        push @lines, sprintf( '  • %-12s -> %-45s [%s, %ss] (%s)', $hook->{event}, $hook->{path}, $hook->{mode}, $timeout, $BADGE{ $hook->{state} } );
    }
    if ( @{ $data->{local} } ) {
        push @lines, '', '🔧 Local Clone Overrides (git config aapp.hook.*, mode=notify)';
        if ( $data->{local_disabled} ) {
            push @lines, '  ⚠️  Local hooks disabled via git config aapp.allowLocalHooks false (CI confinement)';
        }
        foreach my $hook ( @{ $data->{local} } ) {
            push @lines, sprintf( '  • %-12s -> %-45s [notify, git config] (%s)', $hook->{event}, $hook->{path}, $BADGE{ $hook->{state} } );
        }
    }
    if ( !@{ $data->{hooks} } && !@{ $data->{local} } ) {
        push @lines, '  ℹ️  No lifecycle hooks registered in registry.tsv or git config.', '';
        push @lines, catalog_view( [ AAPP::Hook::catalog() ] );
    }
    push @lines, '';
    push @lines, samples_view( $data->{samples}, 'Hook', "cp \"$data->{samples}{dir}/<file>\" .githooks/ && aapp hooks hash ..." );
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
