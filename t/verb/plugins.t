package AAPP::T::Verb::Plugins;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::JSON  ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plugins.md. Run alone: perl -Ilib t/verb/plugins.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    return 1;
}

sub test_plugins_list
{
    my ($self) = @_;
    File::Path::make_path('.agents/skills/my-tool');
    AAPP::Tests::write_text( '.agents/skills/my-tool/run', "#!/bin/sh\necho tool\n" );
    chmod( 0755, '.agents/skills/my-tool/run' ) or die "cannot chmod the plugin: $!\n";
    my $r = $self->verb_call( 'plugins', 'list' );
    $self->eq_or_die( $r->{exit}, 0, "plugins list exits 0: $r->{err}" );
    $self->match_or_die( $r->{out}, qr/Kit Plugins.*\n\s+• aapp-planid /, "the kit's reserved plugins" );
    $self->match_or_die( $r->{out}, qr/Your Plugins.*\n\s+• my-tool\s+-> \.agents\/skills\/my-tool\/run \(executable via 'aapp my-tool'\)/, 'your own' );
    $self->match_or_die( $r->{out}, qr/Plugin Samples|Reference Samples/, 'the samples' );
    my $j = $self->verb_call( 'plugins', 'list', 'json' );
    $self->eq_or_die( $j->{exit}, 0, "plugins list json exits 0: $j->{err}" );
    my ( $rc, $doc ) = AAPP::JSON::decode( $j->{out} );
    $self->true_or_die( $rc && ref($doc) eq 'HASH', 'one JSON document', $j->{out} );
    $self->true_or_die( ( grep { $_->{name} eq 'aapp-planid' } @{ $doc->{kit} // [] } ) ? 1 : 0, 'the kit plugins in the data', $j->{out} );
    $self->eq_or_die( join( ',', map {"$_->{name}:$_->{path}"} @{ $doc->{own} // [] } ), 'my-tool:.agents/skills/my-tool/run', 'your own in the data' );
    $self->true_or_die( ref( $doc->{samples} ) eq 'HASH', 'the samples in the data' );
    $self->ok_cmd( 'git', 'config', 'aapp.planId', '42' );
    my $n = $self->verb_call( 'plugins', 'list', 'json' );
    $self->match_or_die( $n->{out}, qr/"counter": "aapp\.planId",\s*"counter_value": 42\b/, 'a counter value is a number', $n->{out} );
    return 1;
}

sub test_plugins_bare_advisory
{
    my ($self) = @_;
    my $r = $self->verb_call('plugins');
    $self->eq_or_die( $r->{exit}, 0, 'a bare plugins exits 0' );
    $self->match_or_die( $r->{out}, qr/aapp plugins <word>: list; see 'aapp help plugins'/, 'it answers the advisory' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
