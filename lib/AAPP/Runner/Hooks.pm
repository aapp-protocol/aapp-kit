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

# Usage     : print_catalog(\@groups)
# Purpose   : The lifecycle events catalog as text: each group's title and its events.
# Returns   : 1
sub print_catalog
{
    my ($groups) = @_;
    print "📋 Supported Lifecycle Events Catalog (Pre/On/Post Timing Taxonomy):\n\n";
    foreach my $i ( 0 .. $#{$groups} ) {
        print "\n" if $i;
        print "  $groups->[$i]{title}\n";
        printf( "     • %-21s %s\n", $_->{event}, $_->{description} ) foreach @{ $groups->[$i]{events} };
    }
    return 1;
}

# Usage     : print_list($data)
# Purpose   : 'hooks list' as text: the registered hooks with their mode, timeout and state, the git
#             config overrides, the catalog when none is registered, and the hook samples.
# Returns   : 1
sub print_list
{
    my ($data) = @_;
    print "🪝 AAPP Lifecycle Hooks ($data->{registry})\n";
    foreach my $hook ( @{ $data->{hooks} } ) {
        printf( "  • %-12s -> %-45s [%s, %ss] (%s)\n", $hook->{event}, $hook->{path}, $hook->{mode}, $hook->{timeout}, $BADGE{ $hook->{state} } );
    }
    if ( @{ $data->{local} } ) {
        print "\n🔧 Local Clone Overrides (git config aapp.hook.*, mode=notify)\n";
        if ( $data->{local_disabled} ) {
            print "  ⚠️  Local hooks disabled via git config aapp.allowLocalHooks false (CI confinement)\n";
        }
        foreach my $hook ( @{ $data->{local} } ) {
            printf( "  • %-12s -> %-45s [notify, git config] (%s)\n", $hook->{event}, $hook->{path}, $BADGE{ $hook->{state} } );
        }
    }
    if ( !@{ $data->{hooks} } && !@{ $data->{local} } ) {
        print "  ℹ️  No lifecycle hooks registered in registry.tsv or git config.\n\n";
        print_catalog( [ AAPP::Hook::catalog() ] );
    }
    print "\n";
    print_samples( $data->{samples}, 'Hook', "cp \"$data->{samples}{dir}/<file>\" .githooks/ && aapp hooks hash ..." );
    return 1;
}

# Usage     : print_samples($samples, 'Hook', $adopt)
# Purpose   : The samples block of 'hooks list' and 'plugins list': the samples on disk and how to adopt
#             one, or where they are documented.
# Returns   : 1
sub print_samples
{
    my ( $samples, $label, $adopt ) = @_;
    if ( $samples->{dir} ne '' ) {
        my @names = @{ $samples->{names} };
        if (@names) {
            print "  📦 Available $label Samples (" . scalar(@names) . "):\n", "    • Location:  $samples->{location}\n",
                '    • Available: ' . join( ', ', @names ) . "\n", "    • To adopt:  $adopt\n";
        }
        return 1;
    }
    print "  📦 Reference Samples:\n    • Documented in MANUAL.md and at:\n      $samples->{url}\n",
        "    • Install globally to retain local samples: 'aapp install'\n";
    return 1;
}

1;
