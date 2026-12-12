package AAPP::Runner::Plugins::List;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Hook          ();
use AAPP::Runner        ();
use AAPP::Runner::Hooks ();
use AAPP::Util          ();

# The text of each kit plugin state in 'plugins list'.
our %STATUS = (
    active           => sub { "$_[0]{path} (ACTIVE)" },
    configured       => sub { ".agents/skills/$_[0]{name}/ (CONFIGURED BUT NOT EXECUTABLE)" },
    reserved         => sub { "RESERVED (planned, $_[0]{planned})" },
    sample_available => sub { "NOT INSTALLED (SAMPLE AVAILABLE in $_[0]{sample_location})" },
    not_installed    => sub {'NOT INSTALLED'},
);

# 'list'
our %SPEC = ( verb => 'plugins list', targets => [], texts => 0 );

# Usage     : AAPP::Runner::Plugins::List->run()
# Purpose   : 'aapp plugins list': the kit's reserved plugins and their states, the project's own plugins,
#             and the plugin samples; as text, the list.
# Returns   : The result: skills, kit, own, samples; a refusal for an argument or a missing kit registry.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $p_rc, $data ) = AAPP::Hook::plugin_list();
    if ( $p_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($data);
    }
    if ( !$AAPP::Runner::global_json ) {
        print_list($data);
    }
    return { rc => RETURN_OK, message => '', data => $data, notices => [] };
}

# Usage     : print_list($data)
# Purpose   : 'plugins list' as text: the kit plugins (a counter's fallback setting under one that is not
#             active or reserved), the project's own plugins (a reserved aapp- prefix warned), the samples.
# Returns   : 1
sub print_list
{
    my ($data) = @_;
    print "🔌 AAPP Action Plugins & Extension Points (.agents/skills/)\n\n  Kit Plugins (reserved names, from the kit registry):\n";
    foreach my $plugin ( @{ $data->{kit} } ) {
        my $note = ( $plugin->{planned} ne '' && $plugin->{installed} ) ? " — reserved for $plugin->{planned}; may be replaced" : '';
        printf( "    • %-18s %-24s -> %s%s\n", $plugin->{name}, "[$plugin->{role}]", $STATUS{ $plugin->{state} }->($plugin), $note );
        if ( $plugin->{state} ne 'active' && $plugin->{state} ne 'reserved' && $plugin->{counter} ne '' ) {
            printf( "      %-18s (Fallback Active: local git config %s = %s)\n", '', $plugin->{counter}, $plugin->{counter_value} );
        }
    }
    print "\n==========================\n\n  Your Plugins (installed in .agents/skills/, not managed by the kit):\n";
    foreach my $plugin ( @{ $data->{own} } ) {
        printf( "    • %-18s -> %s (executable via 'aapp %s')\n", $plugin->{name}, $plugin->{path}, $plugin->{name} );
        if ( $plugin->{reserved_prefix} ) {
            print "      ⚠️ $plugin->{name} uses the reserved aapp- prefix but is not a kit plugin.\n",
                "         A future kit release may claim this name and replace or shadow it; rename it.\n";
        }
    }
    print "    ℹ️  No plugins of your own installed.\n" if !@{ $data->{own} };
    print "\n";
    AAPP::Runner::Hooks::print_samples( $data->{samples}, 'Plugin', "cp -r \"$data->{samples}{dir}/<name>\" \"$data->{skills}/\"" );
    return 1;
}

1;
