package AAPP::T::Core::Doc;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Constants qw(RETURN_OK);
use AAPP::Doc ();
use AAPP::Logger ();
use AAPP::State ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/doc.md. Run alone: prove -l t/core/doc.t
# The forms and rules run in-process on fixture lines and files in the scratch folder (no repository).

# Usage     : my $text = index_text(\%index)
# Purpose   : An index hash as sorted 'key=value' text, for comparing.
# Returns   : The text.
sub index_text
{
    my ($index) = @_;
    return join( ' ', map {"$_=$index->{$_}"} sort keys %{$index} );
}

# Usage     : my %index = scan(\@list)
# Purpose   : A fresh index of a list: each item starting with 'h' to its position.
# Returns   : The hash.
sub scan
{
    my ($list) = @_;
    return map { ( !ref( $list->[$_] ) && substr( $list->[$_], 0, 1 ) eq 'h' ) ? ( $list->[$_] => $_ ) : () } 0 .. $#{$list};
}

# Usage     : my $path = scratch_file($self, 'name', $bytes)
# Purpose   : Writes raw bytes to a file in the scratch folder.
# Returns   : The path.
sub scratch_file
{
    my ( $self, $name, $bytes ) = @_;
    my $path = "$self->{scratch}/$name";
    open( my $fh, '>:raw', $path ) or die "cannot write $path: $!\n";
    print {$fh} $bytes;
    close($fh);
    return $path;
}

# Usage     : my $bytes = raw($path)
# Purpose   : A file's bytes.
# Returns   : The bytes ('' when unreadable).
sub raw
{
    my ($path) = @_;
    open( my $fh, '<:raw', $path ) or return '';
    my $bytes = do { local $/; <$fh> };
    close($fh);
    return $bytes // '';
}

sub test_forms_move_the_index
{
    my ($self) = @_;
    my @list  = qw(a h1 b h2 c h3);
    my %index = scan( \@list );
    AAPP::Doc::insert( \@list, \%index, 2, 'x', 'y' );
    $self->eq_or_die( "@list",              'a h1 x y b h2 c h3', 'insert splices the list' );
    $self->eq_or_die( index_text( \%index ), 'h1=1 h2=5 h3=7',    'insert moves values at or above its point only' );
    AAPP::Doc::replace( \@list, \%index, 5, 1, 'h9', 'z' );
    $self->eq_or_die( "@list",              'a h1 x y b h9 z c h3', 'replace splices the list' );
    $self->eq_or_die( index_text( \%index ), 'h1=1 h3=8',            'a replaced key leaves the index' );
    AAPP::Doc::remove( \@list, \%index, 0, 2 );
    $self->eq_or_die( "@list",              'x y b h9 z c h3', 'remove splices the list' );
    $self->eq_or_die( index_text( \%index ), 'h3=6',            'a removed key leaves, the others move back' );
    AAPP::Doc::append( \@list, 'end' );
    $self->eq_or_die( $list[-1], 'end', 'append adds at the end' );
    my %plain = ( k => 3, j => 2 );
    AAPP::Doc::index_move( \%plain, 3, 4 );
    $self->eq_or_die( index_text( \%plain ), 'j=2 k=7', 'index_move: >= its point only' );
    my @outer = ( 'h0', [qw(a h1 b)], 'h2' );
    my %sub   = scan( $outer[1] );
    AAPP::Doc::insert( $outer[1], \%sub, 0, 'n' );
    $self->eq_or_die( "@{ $outer[1] }",   'n a h1 b', 'a sub-list takes the same form' );
    $self->eq_or_die( index_text( \%sub ), 'h1=2',     'the sub-list index moves' );
    $self->eq_or_die( "$outer[0] $outer[2]", 'h0 h2', 'the outer list is untouched' );
    return 1;
}

sub test_index_equals_fresh_scan
{
    my ($self) = @_;
    my @list  = map { $_ % 3 ? "l$_" : "h$_" } 0 .. 20;
    my @other = qw(o1 o2);
    my %index = scan( \@list );
    my @forms = (
        sub { AAPP::Doc::insert( \@list, \%index, 4, 'hx', 'l' ); $index{hx} = 4 },
        sub { AAPP::Doc::remove( \@list, \%index, 0, 3 ) },
        sub { AAPP::Doc::replace( \@list, \%index, 2, 4, 'hy' ); $index{hy} = 2 },
        sub { my $at = scalar(@list); AAPP::Doc::insert( \@list, \%index, $at, 'hz' ); $index{hz} = $at },
        sub { AAPP::Doc::remove( \@list, \%index, 5, 1 ) },
    );
    foreach my $k ( 0 .. $#forms ) {
        $forms[$k]->();
        my %fresh = scan( \@list );
        $self->eq_or_die( index_text( \%index ), index_text( \%fresh ), "form $k: the index equals a fresh scan" );
    }
    $self->eq_or_die( "@other", 'o1 o2', 'another list is untouched' );
    return 1;
}

sub test_read_keeps_no_raw_list
{
    my ($self) = @_;
    my $path = scratch_file( $self, 'keep.md', "# T\nline\n" );
    my $doc  = AAPP::Doc->doc_read($path);
    $self->eq_or_die( join( ' ', sort keys %{$doc} ), 'blocks eol file', 'the document holds file, eol and blocks only' );
    $self->eq_or_die( join( '', $doc->lines() ), "# T\nline\n", 'its lines are the file lines' );
    return 1;
}

sub test_round_trip_byte_identical
{
    my ($self) = @_;
    my %cases = ( 'lf.md' => "# T\n\n## A\ntext ✓\n", 'none.md' => "# T\n## A\nno final newline", 'crlf.md' => "# T\r\n## A\r\ntext\r\n" );
    foreach my $name ( sort keys %cases ) {
        my $bytes = Encode::encode( 'UTF-8', $cases{$name} );
        my $path  = scratch_file( $self, $name, $bytes );
        my $doc   = AAPP::Doc->doc_read($path);
        $self->eq_or_die( $doc->save(), RETURN_OK, "$name saves" );
        $self->eq_or_die( raw($path),   $bytes,    "$name is byte-identical" );
    }
    return 1;
}

sub test_save_renames_a_temporary_file
{
    my ($self) = @_;
    my $path   = scratch_file( $self, 'atomic.md', "# T\n" );
    my $before = ( stat($path) )[1];
    my $doc    = AAPP::Doc->doc_read($path);
    AAPP::Doc::append( $doc->{blocks}[0], "added\n" );
    $self->eq_or_die( $doc->save(), RETURN_OK, 'save' );
    $self->eq_or_die( raw($path), "# T\nadded\n", 'the change is written' );
    $self->true_or_die( ( stat($path) )[1] != $before, 'a rename put a new file in place' );
    my @left = glob("\Q$self->{scratch}\E/atomic.md.aapp-doc.*");
    $self->eq_or_die( scalar(@left), 0, 'no temporary file is left' );
    return 1;
}

sub test_malformed_utf8_refused
{
    my ($self) = @_;
    my $path = scratch_file( $self, 'bad.md', "# T\n\xff\xfe broken\n" );
    local $AAPP::Logger::quiet = 1;
    my $doc = AAPP::Doc->doc_read($path);
    $self->true_or_die( !defined $doc, 'a malformed file is refused' );
    return 1;
}

sub test_selectors_skip_fences
{
    my ($self) = @_;
    my @h = AAPP::Doc::heading("## 📦 6. Change Log & Refinement History\n");
    $self->eq_or_die( "@h", '2 Change Log & Refinement History', 'level and name, glyph and number removed' );
    $self->eq_or_die( AAPP::Doc::heading_number("## 💥 4. Blast Radius\n"), 4, 'the number' );
    $self->true_or_die( !defined AAPP::Doc::heading_number("## Architecture & Codemap\n"), 'no number' );
    $self->eq_or_die( scalar( () = AAPP::Doc::heading("##tight\n") ), 0, 'no space: no heading' );
    $self->eq_or_die( AAPP::Doc::is_list_line("- item\n") . AAPP::Doc::is_list_line("* item\n") . AAPP::Doc::is_list_line("text\n"), '110', 'list lines' );
    my @lines = ( "## A\n", "```perl\n", "## in a fence\n", "```\n", "## B\n" );
    $self->eq_or_die( join( '', AAPP::Doc::fenced( \@lines ) ), '01110', 'fence lines and their contents are fenced' );
    return 1;
}

sub test_hash_recorded_and_moved
{
    my ($self) = @_;
    my $plans = "$self->{scratch}/plans";
    File::Path::make_path( "$plans/current", "$plans/done" );
    local $AAPP::State::plans_dir = $plans;
    my $path = "$plans/current/P1-x.md";
    AAPP::Tests::write_text( $path, "# P\n" );
    my $doc = AAPP::Doc->doc_read($path);
    $doc->save();
    my $store = AAPP::Paths::doc_hash_dir($plans);
    $self->file_exists_or_die("$store/current/P1-x.md.sha256");
    my $outside = scratch_file( $self, 'outside.md', "# O\n" );
    AAPP::Doc->doc_read($outside)->save();
    $self->eq_or_die( scalar( () = glob("\Q$store\E/*/outside.md.sha256") ), 0, 'no record outside the plans root' );
    $self->eq_or_die( AAPP::Doc::move( $path, "$plans/done/P1-x.md" ), RETURN_OK, 'move' );
    $self->file_exists_or_die("$store/done/P1-x.md.sha256");
    $self->true_or_die( !-e "$store/current/P1-x.md.sha256", 'the old record is gone' );
    return 1;
}

sub test_write_check_names_outside_writes
{
    my ($self) = @_;
    my $plans = "$self->{scratch}/check";
    File::Path::make_path("$plans/current");
    local $AAPP::State::plans_dir = $plans;
    AAPP::Tests::write_text( "$plans/current/$_.md", "# $_\n" ) for qw(P1-a P2-b P3-c);
    AAPP::Doc->doc_read("$plans/current/$_.md")->save() for qw(P1-a P2-b);
    AAPP::Tests::write_text( "$plans/current/P2-b.md", "# changed by hand\n" );
    $self->eq_or_die( join( ' ', AAPP::Doc::write_check($plans) ), 'current/P2-b.md', 'only the plan written outside save' );
    return 1;
}

sub test_write_check_report_warns_once
{
    my ($self) = @_;
    my $plans = "$self->{scratch}/report/.plans";
    File::Path::make_path("$plans/current");
    my $path = "$plans/current/P1-a.md";
    AAPP::Tests::write_text( $path, "# P\n" );
    AAPP::Doc->doc_read($path)->save();
    open( my $fh, '>', $path ) or die "cannot write $path: $!\n";
    print {$fh} "# by hand\n";
    close($fh);
    my $log   = "$self->{scratch}/report.log";
    my @first = AAPP::Doc::write_check_report( $plans, { event => 'post-refine', test => 't/x.t::test_y', log => $log, quiet => 1 } );
    $self->match_or_die( $first[0] // '', qr/post-refine: current\/P1-a\.md written outside AAPP::Doc::save \[test t\/x\.t::test_y\]$/, 'the report names event, plan and test' );
    $self->match_or_die( AAPP::Tests::read_text($log), qr/current\/P1-a\.md written outside/, 'appended to the log' );
    my @again = AAPP::Doc::write_check_report( $plans, { log => $log, quiet => 1 } );
    $self->eq_or_die( scalar(@again), 0, 'warned once: the hash is recorded' );
    return 1;
}

sub test_handler_warns_never_refuses
{
    my ($self) = @_;
    my $repo = "$self->{scratch}/handler";
    File::Path::make_path("$repo/.plans/current");
    $self->git_or_die( 'init', AAPP::Git::init_repo($repo) );
    my $path = "$repo/.plans/current/P1-a.md";
    open( my $fh, '>', $path ) or die "cannot write $path: $!\n";
    print {$fh} "# P\n";
    close($fh);
    my $handler = "$self->{kit}/examples/hooks/doc-write-check.sample";
    my $log     = "$self->{scratch}/handler.log";
    my $run     = sub { local $ENV{AAPP_DOC_GATE_LOG} = $log; local $ENV{AAPP_EVENT} = 'post-commit'; my $out = `cd '$repo' && '$handler' 2>&1`; return ( $? >> 8, $out ) };
    my ( $rc, $out ) = $run->();
    $self->eq_or_die( "$rc|$out", '0|', 'a plan with no record: silent' );
    AAPP::Doc::record_text($path);
    open( $fh, '>>', $path ) or die "cannot write $path: $!\n";
    print {$fh} "by hand\n";
    close($fh);
    ( $rc, $out ) = $run->();
    $self->eq_or_die( $rc, 0, 'never refuses' );
    $self->match_or_die( $out, qr/\[Doc Write Check\] .*post-commit: current\/P1-a\.md written outside/, 'a loud warning naming the verb' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
