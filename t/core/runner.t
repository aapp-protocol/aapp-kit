package AAPP::T::Core::Runner;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_NOT_FOUND);
use AAPP::JSON ();
use AAPP::Runner ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/runner.md. Run alone: prove -l t/core/runner.t
# The run step and the renderer run in process on arguments and result hashes; only the entry's refusal
# (in an empty repository: outside one an unknown word may be a project's plugin), the help runs and a
# fixture command call a kit in a process, the last two in an empty directory.

# Usage     : my $dir = empty_dir( $self,'name')
# Purpose   : An empty directory outside any repository, under the test's scratch folder.
# Returns   : Its path.
sub empty_dir
{
    my ( $self, $name ) = @_;
    my $dir = "$self->{scratch}/$name.$$";
    File::Path::make_path($dir);
    return $dir;
}

# Usage     : my $r = captured(sub { ... })
# Purpose   : Runs code in process with STDOUT and STDERR caught as UTF-8 text.
# Returns   : { ret, out, err }.
sub captured
{
    my ($code) = @_;
    my ( $out, $err ) = ( '', '' );
    my $ret;
    {
        local *STDOUT;
        local *STDERR;
        open( STDOUT, '>:encoding(UTF-8)', \$out ) or die "cannot catch STDOUT: $!\n";
        open( STDERR, '>:encoding(UTF-8)', \$err ) or die "cannot catch STDERR: $!\n";
        $ret = $code->();
        close(STDOUT);
        close(STDERR);
    }
    utf8::decode($out);
    utf8::decode($err);
    return { ret => $ret, out => $out, err => $err };
}

# Usage     : my $r = kit_run( $self,$dir, @args)
# Purpose   : Runs the sandbox kit's aapp in a directory.
# Returns   : { exit, out, err, all }.
sub kit_run
{
    my ( $self, $dir, @args ) = @_;
    my $r = $self->in_dir( $dir, sub { $self->run_cmd( "$self->{kit}/aapp", @args ) } );
    return { %{$r}, all => $r->{out} . $r->{err} };
}

# Usage     : my $r = fixture_command( $self,$name, $code, @args)
# Purpose   : Writes a command module AAPP::Runner::<Name> in a folder of its own and runs it through
#             AAPP::Runner::run in a process, in an empty directory.
# Returns   : { exit, out, err }.
sub fixture_command
{
    my ( $self, $name, $code, @args ) = @_;
    my $lib = "$self->{scratch}/fixture-lib.$$.$name";
    File::Path::make_path("$lib/AAPP/Runner");
    AAPP::Tests::write_text( "$lib/AAPP/Runner/" . ucfirst($name) . '.pm', "package AAPP::Runner::" . ucfirst($name) . ";\nuse strict;\nuse warnings;\n$code\n1;\n" );
    my $dir = empty_dir( $self,"fixture-$name");
    return $self->in_dir( $dir, sub { $self->run_cmd( $^X, "-I$lib", "-I$self->{kit}/lib", '-MAAPP::Runner', '-e', 'AAPP::Runner::run(@ARGV)', $name, @args ) } );
}

sub test_flags_from_the_end
{
    my ($self) = @_;
    my %want = (
        'a json'       => [ 'a', 1, 0 ],
        'a quiet'      => [ 'a', 0, 1 ],
        'a json quiet' => [ 'a', 1, 1 ],
        'a quiet json' => [ 'a', 1, 1 ],
        'a b'          => [ 'a b', 0, 0 ],
    );
    foreach my $line ( sort keys %want ) {
        my ( $rc, $f ) = AAPP::Runner::read_flags( split( / /, $line ) );
        $self->eq_or_die( $rc, RETURN_OK, "'$line' is read" );
        $self->eq_or_die( join( ' ', @{ $f->{args} } ) . " json=$f->{json} quiet=$f->{quiet}", "$want{$line}[0] json=$want{$line}[1] quiet=$want{$line}[2]", "'$line'" );
    }
    return 1;
}

sub test_flag_not_last_is_an_argument
{
    my ($self) = @_;
    my ( $rc, $f ) = AAPP::Runner::read_flags(qw(release 1.0 json check));
    $self->eq_or_die( $rc, RETURN_OK, 'read' );
    $self->eq_or_die( join( ' ', @{ $f->{args} } ), 'release 1.0 json check', 'a json before another argument stays an argument' );
    $self->eq_or_die( $f->{json}, 0, 'and sets no flag' );
    ( $rc, $f ) = AAPP::Runner::read_flags(qw(test quiet file util));
    $self->eq_or_die( join( ' ', @{ $f->{args} } ), 'test quiet file util', 'the same for quiet' );
    return 1;
}

sub test_flag_twice_refused
{
    my ($self) = @_;
    foreach my $line ( 'a json json', 'a quiet json quiet' ) {
        my ( $rc, $message ) = AAPP::Runner::read_flags( split( / /, $line ) );
        $self->eq_or_die( $rc, RETURN_FAIL, "'$line' is refused" );
        $self->match_or_die( $message, qr/at most once/, 'saying why' );
    }
    return 1;
}

sub test_render_text
{
    my ($self) = @_;
    my $result = { rc => RETURN_OK, message => 'Plan P-7 frozen.', data => {}, notices => [ [ 'info', 'Plans', 'P-8 waits for P-7.' ], [ 'warning', 'Plans', 'P-9 has no tests.' ] ] };
    my $r = captured( sub { local $AAPP::Runner::global_json = 0; local $AAPP::Logger::quiet = 0; AAPP::Runner::render( 'demo', $result ) } );
    $self->eq_or_die( $r->{ret}, RETURN_OK, 'the result rc' );
    $self->match_or_die( $r->{out}, qr/Plan P-7 frozen\./,  'the message' );
    $self->match_or_die( $r->{out}, qr/P-8 waits for P-7\./, 'an info notice' );
    $self->match_or_die( $r->{err}, qr/P-9 has no tests\./,  'a warning notice on stderr' );
    $r = captured( sub { local $AAPP::Runner::global_json = 0; local $AAPP::Logger::quiet = 1; AAPP::Runner::render( 'demo', $result ) } );
    $self->true_or_die( $r->{out} !~ /P-8 waits/ && $r->{out} !~ /frozen/, 'quiet leaves the info lines out', $r->{out} );
    $self->match_or_die( $r->{err}, qr/P-9 has no tests\./, 'quiet keeps the warning' );
    return 1;
}

sub test_render_json_fields_top_level
{
    my ($self) = @_;
    my %data;
    AAPP::JSON::set_key( \%data, 'plan_id', 'P-7' );
    AAPP::JSON::set_key( \%data, 'status',  'frozen' );
    my $r = captured( sub { local $AAPP::Runner::global_json = 1; AAPP::Runner::render( 'plan freeze', { rc => RETURN_OK, message => 'frozen', data => \%data, notices => [] } ) } );
    my ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->eq_or_die( $rc, RETURN_OK, 'one JSON document on stdout', $r->{out} );
    $self->eq_or_die( $doc->{command}, 'plan freeze', 'the envelope names the command' );
    $self->eq_or_die( $doc->{plan_id}, 'P-7',         "the command's fields at the top level" );
    $self->true_or_die( !exists $doc->{message}, 'no message beside fields of its own' );
    $r = captured( sub { local $AAPP::Runner::global_json = 1; AAPP::Runner::render( 'plan rebase', { rc => RETURN_OK, message => 'Rebased.', data => {}, notices => [] } ) } );
    ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->eq_or_die( $doc->{message} // '', 'Rebased.', 'message for a command without fields of its own' );
    return 1;
}

sub test_render_failure_error_document
{
    my ($self) = @_;
    my $r = captured( sub { local $AAPP::Runner::global_json = 1; AAPP::Runner::render( 'demo run', { rc => RETURN_FAIL, message => "Unknown argument 'x'; see 'aapp help demo'", data => {}, notices => [] } ) } );
    $self->eq_or_die( $r->{ret}, RETURN_FAIL, 'the result rc' );
    my ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->eq_or_die( $rc, RETURN_OK, 'the error document on stdout', $r->{out} );
    $self->eq_or_die( $doc->{error}{code}, 'usage', "a refusal pointing to aapp help is a usage error" );
    $self->match_or_die( $r->{err}, qr/Unknown argument 'x'/, 'the message on stderr' );
    $self->eq_or_die( join( ' ', AAPP::JSON::key_order($doc) ), 'version command generated_at repository notices error', 'nothing after error for a refusal' );
    my %data;
    AAPP::JSON::set_key( \%data, 'failed', 2 );
    AAPP::JSON::set_key( \%data, 'failed_tests', ['t/core/a.t'] );
    $r = captured( sub { local $AAPP::Runner::global_json = 1; AAPP::Runner::render( 'test', { rc => RETURN_FAIL, message => '2 test(s) failed in 1 file(s).', data => \%data, notices => [] } ) } );
    ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->eq_or_die( join( ' ', ( AAPP::JSON::key_order($doc) )[ 5 .. 7 ] ), 'error failed failed_tests', "a failed result's own fields follow error" );
    $self->eq_or_die( $doc->{failed}, 2, 'their values' );
    return 1;
}

sub test_unknown_word_json_error_document
{
    my ($self) = @_;
    my $repo = empty_dir( $self, 'unknown' );
    $self->in_dir( $repo, sub { $self->init_repo() } );
    my $r = kit_run( $self, $repo, 'bogus', 'json' );
    $self->eq_or_die( $r->{exit}, 1, 'refused', $r->{all} );
    my ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->eq_or_die( $rc, RETURN_OK, 'the error document on stdout', $r->{out} );
    $self->match_or_die( $doc->{error}{message} // '', qr/Unknown command 'bogus'/, 'naming the word' );
    return 1;
}

sub test_bare_noun_prints_its_help
{
    my ($self) = @_;
    my $want = $self->lib_call( 'runner', 'delegate', 'AAPP::Runner', 'command', [], 'help', 'issue' );
    my $r    = $self->lib_call( 'runner', 'delegate', 'AAPP::Runner::Issue', 'issue word', [qw(log list)] );
    $self->eq_or_die( ref( $r->{ret}[0] ) eq 'HASH' ? $r->{ret}[0]{rc} : 'no result', RETURN_OK, 'a noun without a word returns help\'s result' );
    $self->eq_or_die( $r->{out}, $want->{out}, 'printing what aapp help issue prints' );
    return 1;
}

sub test_trailing_help_at_every_layer
{
    my ($self) = @_;
    my $dir = empty_dir( $self,'help');
    my %want = ( plan => kit_run( $self, $dir, 'help', 'plan' ), issue => kit_run( $self, $dir, 'help', 'issue' ), full => kit_run( $self, $dir, 'help', 'issue', 'full' ) );
    my @errors;
    foreach my $case ( [ plan => qw(plan draft help) ], [ issue => qw(issue log help) ], [ issue => qw(issue log -h) ], [ issue => qw(issue log --help) ], [ full => qw(issue log help full) ], [ full => qw(issue log --help full) ] ) {
        my ( $key, @args ) = @{$case};
        my $r = kit_run( $self, $dir, @args );
        push @errors, "@args (exit $r->{exit})" if $r->{exit} != 0 || $r->{all} ne $want{$key}{all};
    }
    $self->eq_or_die( join( ', ', @errors ), '', 'forms that differ from aapp help <verb>' );
    opendir( my $dh, $dir ) or die "cannot read $dir: $!\n";
    my @written = grep { !/^\.\.?$/ } readdir($dh);
    closedir($dh);
    $self->eq_or_die( join( ',', @written ), '', 'nothing written' );
    return 1;
}

sub test_alias_forwards_to_canonical
{
    my ($self) = @_;
    my $table = "$self->{scratch}/aliases.$$.tsv";
    AAPP::Tests::write_text( $table, "# alias\tcanonical\treason\nold\tstatus\trenamed\nhelp\tstatus\tshadowed\n" );
    my ( $rc, $name ) = AAPP::Runner::canonical_name( 'old', $table );
    $self->eq_or_die( $rc,   RETURN_OK, 'an alias is found' );
    $self->eq_or_die( $name, 'status',  'and forwards to its canonical name' );
    ( $rc, $name ) = AAPP::Runner::canonical_name( 'help', $table );
    $self->eq_or_die( $name, 'help', 'a canonical name is found before the table' );
    ( $rc, $name ) = AAPP::Runner::canonical_name( 'nosuch', $table );
    $self->eq_or_die( $rc, RETURN_FAIL, 'an unknown name is refused' );
    $self->match_or_die( $name, qr/Unknown command 'nosuch'/, 'naming it' );
    return 1;
}

sub test_alias_table_lines_need_reason
{
    my ($self) = @_;
    my $table = "$self->{scratch}/aliases-bad.$$.tsv";
    AAPP::Tests::write_text( $table, "# alias\tcanonical\treason\nold\tstatus\n" );
    my ( $rc, $message ) = AAPP::Runner::alias_table($table);
    $self->eq_or_die( $rc, RETURN_FAIL, 'a line without a reason fails' );
    $self->match_or_die( $message, qr/line 2/, 'naming the line' );
    AAPP::Tests::write_text( $table, "# alias\tcanonical\treason\nold\tnosuch\trenamed\n" );
    ( $rc, $message ) = AAPP::Runner::alias_table($table);
    $self->eq_or_die( $rc, RETURN_FAIL, 'a line naming an unknown canonical name fails' );
    $self->match_or_die( $message, qr/nosuch/, 'naming it' );
    ( $rc, $message ) = AAPP::Runner::alias_table("$self->{kit}/lib/aliases.tsv");
    $self->eq_or_die( $rc, RETURN_OK, "the kit's own table passes", $message );
    return 1;
}

sub test_declared_stream_to_stderr_under_json
{
    my ($self) = @_;
    my $code = <<'END';
use AAPP::Constants qw(RETURN_OK);
sub stream { return 1; }
sub run { print "ok 1 - streamed\n"; return { rc => RETURN_OK, message => 'done', data => { passed => 1 }, notices => [] }; }
END
    my $r = fixture_command( $self, 'streamer', $code, 'json' );
    $self->eq_or_die( $r->{exit}, 0, 'exit', $r->{err} );
    $self->match_or_die( $r->{err}, qr/ok 1 - streamed/, 'the stream on stderr under json' );
    my ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->eq_or_die( $rc, RETURN_OK, 'stdout holds one object', $r->{out} );
    $self->eq_or_die( $doc->{passed}, 1, 'the result at the end' );
    return 1;
}

sub test_bare_number_passes_through
{
    my ($self) = @_;
    my $code = <<'END';
use AAPP::Constants qw(RETURN_NOT_FOUND);
sub run { print "its own output\n"; return RETURN_NOT_FOUND; }
END
    my $r = fixture_command( $self, 'oldstyle', $code );
    $self->eq_or_die( $r->{exit}, 3, 'the bare number gives the exit code' );
    $self->eq_or_die( $r->{out},  "its own output\n", 'its own output unchanged' );
    return 1;
}

sub test_print_msg_non_ascii_no_warning
{
    my ($self) = @_;
    my $r = $self->run_cmd( $^X, "-I$self->{kit}/lib", '-MAAPP::Logger', '-e', 'AAPP::Logger::print_msg("ERROR", "\x{274C} Caf\x{e9} na\x{ef}ve r\x{e9}sum\x{e9}")' );
    $self->true_or_die( $r->{err} !~ /Wide character/, 'no Wide character warning', $r->{err} );
    $self->match_or_die( $r->{err}, qr/Café naïve résumé/, 'the text printed as UTF-8' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
