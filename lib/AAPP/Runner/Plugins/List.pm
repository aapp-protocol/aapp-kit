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
    return { rc => RETURN_OK, message => '', data => $data, view => [ list_view($data) ] };
}

# Usage     : my @lines = list_view($data)
# Purpose   : 'plugins list' as text: the kit plugins (a counter's fallback setting under one that is not
#             active or reserved), the project's own plugins (a reserved aapp- prefix warned), the samples.
# Returns   : The view's lines.
sub list_view
{
    my ($data) = @_;
    my @lines = ( '🔌 AAPP Action Plugins & Extension Points (.agents/skills/)', '', '  Kit Plugins (reserved names, from the kit registry):' );
    foreach my $plugin ( @{ $data->{kit} } ) {
        my $note = ( $plugin->{planned} ne '' && $plugin->{installed} ) ? " — reserved for $plugin->{planned}; may be replaced" : '';
        push @lines, sprintf( '    • %-18s %-24s -> %s%s', $plugin->{name}, "[$plugin->{role}]", $STATUS{ $plugin->{state} }->($plugin), $note );
        if ( $plugin->{state} ne 'active' && $plugin->{state} ne 'reserved' && $plugin->{counter} ne '' ) {
            my $value = $plugin->{counter_value};    # a copy: printing must not turn the data's number into a string
            push @lines, sprintf( '      %-18s (Fallback Active: local git config %s = %s)', '', $plugin->{counter}, $value );
        }
    }
    push @lines, '', '==========================', '', '  Your Plugins (installed in .agents/skills/, not managed by the kit):';
    foreach my $plugin ( @{ $data->{own} } ) {
        push @lines, sprintf( "    • %-18s -> %s (executable via 'aapp %s')", $plugin->{name}, $plugin->{path}, $plugin->{name} );
        if ( $plugin->{reserved_prefix} ) {
            push @lines, "      ⚠️ $plugin->{name} uses the reserved aapp- prefix but is not a kit plugin.",
                '         A future kit release may claim this name and replace or shadow it; rename it.';
        }
    }
    push @lines, '    ℹ️  No plugins of your own installed.' if !@{ $data->{own} };
    push @lines, '';
    push @lines, AAPP::Runner::Hooks::samples_view( $data->{samples}, 'Plugin', "cp -r \"$data->{samples}{dir}/<name>\" \"$data->{skills}/\"" );
    return @lines;
}

1;
