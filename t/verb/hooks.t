package AAPP::T::Verb::Hooks;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd        ();
use File::Path ();
use AAPP::JSON  ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/hooks.md. Run alone: perl -Ilib t/verb/hooks.t

our $REGISTRY = '.agents/skills/aapp-hooks/registry.tsv';

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    return 1;
}

# Usage     : my $path = handler($self, $name, $body)
# Purpose   : An executable handler in the scratch folder.
# Returns   : Its absolute path.
sub handler
{
    my ( $self, $name, $body ) = @_;
    my $path = "$self->{scratch}/$name";
    AAPP::Tests::write_text( $path, $body );
    chmod( 0755, $path ) or die "cannot chmod $path: $!\n";
    return $path;
}

# Usage     : my $line = registered_line($self, $path, $event, $mode)
# Purpose   : Registers a handler through 'hooks hash' (its other registrations removed).
# Returns   : The registry line.
sub registered_line
{
    my ( $self, $path, $event, $mode ) = @_;
    my $r = $self->verb_call( 'hooks', 'hash', $path, 'event', $event, 'timeout', '10', 'mode', $mode );
    $self->eq_or_die( $r->{exit}, 0, "hooks hash $event exits 0: $r->{err}" );
    my ($line) = grep {/^\Q$event\E\t/} split( /\n/, $r->{out} );
    File::Path::make_path( $REGISTRY =~ s{/[^/]+\z}{}r );
    AAPP::Tests::write_text( $REGISTRY, "$line\n" );
    return $line;
}

sub test_hooks_bare_advisory
{
    my ($self) = @_;
    my $r = $self->verb_call('hooks');
    $self->eq_or_die( $r->{exit}, 0, 'a bare hooks exits 0' );
    $self->match_or_die( $r->{out}, qr/aapp hooks <word>: .*\bhash\b.*; see 'aapp help hooks'/, 'it answers the advisory, naming its words' );
    return 1;
}

sub test_hooks_list_states
{
    my ($self) = @_;
    my $ok      = handler( $self, 'ok.sh',   "#!/bin/sh\nexit 0\n" );
    my $line    = registered_line( $self, $ok, 'pre-freeze', 'gate' );
    my $missing = join( "\t", 'post-done', '.agents/hooks/gone.sh', 'sha256:' . ( '0' x 64 ), '', '' );
    AAPP::Tests::write_text( $REGISTRY, "$line\n$missing\n" );
    $self->ok_cmd( 'git', 'config', '--add', 'aapp.hook.post-start', $ok );
    my $r = $self->verb_call( 'hooks', 'list' );
    $self->eq_or_die( $r->{exit}, 0, "hooks list exits 0: $r->{err}" );
    $self->match_or_die( $r->{out}, qr/pre-freeze\s+->\s+\Q$ok\E\s+\[gate, 10s\] \(✅ VALID\)/, 'a valid hook with its mode and timeout' );
    $self->match_or_die( $r->{out}, qr/post-done\s+->\s+\.agents\/hooks\/gone\.sh\s+\[notify, 10s\] \(❌ MISSING\)/, 'a missing one, its blank mode notify for post-*' );
    $self->match_or_die( $r->{out}, qr/Local Clone Overrides.*\n.*post-start\s+->\s+\Q$ok\E/, 'the local override' );
    $self->match_or_die( $r->{out}, qr/Hook Samples|Reference Samples/, 'the samples' );
    my $j = $self->verb_call( 'hooks', 'list', 'json' );
    $self->eq_or_die( $j->{exit}, 0, "hooks list json exits 0: $j->{err}" );
    my ( $rc, $doc ) = AAPP::JSON::decode( $j->{out} );
    $self->true_or_die( $rc && ref($doc) eq 'HASH', 'one JSON document', $j->{out} );
    my @hooks = @{ $doc->{hooks} // [] };
    $self->eq_or_die( join( ',', map {"$_->{event}:$_->{mode}:$_->{timeout}:$_->{state}"} @hooks ), 'pre-freeze:gate:10:valid,post-done:notify:10:missing', 'the hooks in the data' );
    $self->match_or_die( $j->{out}, qr/"timeout": 10,/, 'timeout is a number', $j->{out} );
    $self->eq_or_die( join( ',', map {"$_->{event}:$_->{state}"} @{ $doc->{local} // [] } ), 'post-start:valid', 'the local overrides in the data' );
    $self->true_or_die( ref( $doc->{samples} ) eq 'HASH', 'the samples in the data' );
    return 1;
}

sub test_hooks_test_sets_dry_run
{
    my ($self) = @_;
    my $seen = "$self->{scratch}/seen";
    my $h    = handler( $self, 'dry.sh', "#!/bin/sh\ncat > '$seen.json'\necho \"DRY=\${AAPP_DRY_RUN:-unset}\" > '$seen.env'\nexit 0\n" );
    registered_line( $self, $h, 'pre-start', 'gate' );
    my $r = $self->verb_call( 'hooks', 'test', 'pre-start', 'P-7' );
    $self->eq_or_die( $r->{exit}, 0, "hooks test exits 0: $r->{err}" );
    $self->true_or_die( AAPP::Tests::json_holds( AAPP::Tests::read_text("$seen.json"), '"dry_run": true' ), 'the payload carries dry_run', AAPP::Tests::read_text("$seen.json") );
    $self->eq_or_die( AAPP::Tests::read_text("$seen.env"), "DRY=1\n", 'AAPP_DRY_RUN=1 in its environment' );
    $self->match_or_die( "$r->{out}$r->{err}", qr/Handlers ran with dry_run set; a handler that ignores it acts for real\./, 'the command says it' );
    my $j = $self->verb_call( 'hooks', 'test', 'pre-start', 'json' );
    my ( $rc, $doc ) = AAPP::JSON::decode( $j->{out} );
    $self->true_or_die( $rc && ref($doc) eq 'HASH', 'under json one document', $j->{out} );
    $self->eq_or_die( join( ',', map {"$_->{source}:$_->{mode}:$_->{status}"} @{ $doc->{handlers} // [] } ), 'registry:gate:ok', 'the handlers in the data' );
    return 1;
}

sub test_hooks_test_unknown_event_refused
{
    my ($self) = @_;
    my $r = $self->verb_call( 'hooks', 'test', 'pre-nothing' );
    $self->eq_or_die( $r->{exit}, 1, 'an event outside the catalog is refused' );
    $self->match_or_die( "$r->{out}$r->{err}", qr/<event> 'pre-nothing' is not accepted; see 'aapp help hooks'/, 'by its check' );
    return 1;
}

sub test_hooks_status_switch_events
{
    my ($self) = @_;
    my $seen = "$self->{scratch}/switch";
    my $h    = handler( $self, 'switch.sh', "#!/bin/sh\ncat >> '$seen.json'\nexit 0\n" );
    my @lines = map { registered_line( $self, $h, $_, 'notify' ) } qw(post-implemented post-reopened);
    AAPP::Tests::write_text( $REGISTRY, join( '', map {"$_\n"} @lines ) );
    foreach my $event (qw(post-implemented post-reopened)) {
        my $r = $self->verb_call( 'hooks', 'test', $event, 'P-7' );
        $self->eq_or_die( $r->{exit}, 0, "$event is in the catalog: $r->{out}$r->{err}" );
    }
    my $list = $self->verb_call( 'hooks', 'list' );
    $self->match_or_die( $list->{out}, qr/post-implemented\s+->.*\n.*post-reopened\s+->/, 'both listed', $list->{out} );
    return 1;
}

sub test_hooks_hash_keywords
{
    my ($self) = @_;
    my $h   = handler( $self, 'h.sh', "#!/bin/sh\nexit 0\n" );
    my $sha = Digest::SHA->new(256)->addfile( $h, 'b' )->hexdigest;
    my $r   = $self->verb_call( 'hooks', 'hash', $h, 'event', 'pre-freeze', 'timeout', '30', 'mode', 'gate' );
    $self->eq_or_die( $r->{exit}, 0, "hooks hash exits 0: $r->{err}" );
    $self->match_or_die( $r->{out}, qr/^pre-freeze\t\Q$h\E\tsha256:$sha\t30\tgate$/m, 'the five-column line' );
    $r = $self->verb_call( 'hooks', 'hash', $h, 'pre-freeze', '30', 'gate' );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /Unknown argument 'pre-freeze'/, 'positional values after the path are refused', "$r->{out}$r->{err}" );
    $r = $self->verb_call( 'hooks', 'hash', $h, 'mode', 'block' );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /'block' is not one of: gate, notify/, 'a mode outside gate notify is refused', "$r->{out}$r->{err}" );
    $r = $self->verb_call( 'hooks', 'hash', $h, 'timeout', '0' );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /timeout '0'/, 'a timeout of 0 is refused', "$r->{out}$r->{err}" );
    $r = $self->verb_call( 'hooks', 'hash', $h, 'event', 'post-done' );
    $self->match_or_die( $r->{out}, qr/^post-done\t\Q$h\E\tsha256:$sha\t10\tnotify$/m, 'event post-done without mode writes notify' );
    return 1;
}

require Digest::SHA;

AAPP::Tests::run_file(__FILE__) unless caller;
