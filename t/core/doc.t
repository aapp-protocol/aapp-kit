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
    my ( undef, $doc ) = AAPP::Doc->doc_read($path);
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
        my ( undef, $doc ) = AAPP::Doc->doc_read($path);
        $self->eq_or_die( ( $doc->save() )[0], RETURN_OK, "$name saves" );
        $self->eq_or_die( raw($path),   $bytes,    "$name is byte-identical" );
    }
    return 1;
}

sub test_save_writes_in_place
{
    my ($self) = @_;
    my $path   = scratch_file( $self, 'inplace.md', "# T\nlonger text that the save cuts away\n" );
    my $before = ( stat($path) )[1];
    my $short  = AAPP::Doc->from_text( "# T\nshort\n", $path );
    $self->eq_or_die( ( $short->save() )[0], RETURN_OK, 'save' );
    $self->eq_or_die( raw($path), "# T\nshort\n", 'the new text is written and the old tail cut away' );
    $self->eq_or_die( ( stat($path) )[1], $before, 'the file keeps its inode' );
    my @left = glob("\Q$self->{scratch}\E/inplace.md.*");
    $self->eq_or_die( scalar(@left), 0, 'no temporary file is made' );
    return 1;
}

sub test_move_keeps_inode
{
    my ($self) = @_;
    my $path   = scratch_file( $self, 'moving.md', "# M\n" );
    my $before = ( stat($path) )[1];
    my $to     = "$self->{scratch}/moved/moving.md";
    $self->eq_or_die( ( AAPP::Doc::move( $path, $to ) )[0], RETURN_OK, 'move' );
    $self->eq_or_die( ( stat($to) )[1], $before, 'the moved file is the same file (its inode)' );
    $self->true_or_die( !-e $path, 'and is gone from its old path' );
    return 1;
}

sub test_move_across_filesystems_refused
{
    my ($self) = @_;
    my $path = scratch_file( $self, 'far.md', "# F\n" );
    my $dev  = ( stat($path) )[0];
    my ($other) = grep { -d $_ && -w $_ && ( stat($_) )[0] != $dev } ( '/dev/shm', '/tmp', $ENV{HOME} // '' );
    if ( !defined $other ) {
        $self->true_or_die( 1, 'no second writable file system here: nothing to cross' );
        return 1;
    }
    my $to = "$other/aapp-doc-move-$$/far.md";
    my ($rc) = AAPP::Doc::move( $path, $to );
    my $copied = -e $to;
    File::Path::remove_tree("$other/aapp-doc-move-$$");
    $self->true_or_die( $rc != RETURN_OK, 'a move across file systems is refused' );
    $self->true_or_die( !$copied,   'nothing is copied' );
    $self->true_or_die( -e $path,   'the file stays where it was' );
    return 1;
}

sub test_malformed_utf8_refused
{
    my ($self) = @_;
    my $path = scratch_file( $self, 'bad.md', "# T\n\xff\xfe broken\n" );
    my ( $rc, $message ) = AAPP::Doc->doc_read($path);
    $self->true_or_die( $rc != RETURN_OK, 'a malformed file is refused' );
    $self->match_or_die( $message, qr/is not valid UTF-8/, 'with its message' );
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

# Usage     : in_repo($self, $dir, sub { ... })
# Purpose   : Runs code in a new git repository at $dir (its common dir holds the plan lock list), the
#             paths resolved there; the leases the code took are released afterwards, as a command's commit would.
# Returns   : 1
sub in_repo
{
    my ( $self, $dir, $code ) = @_;
    require AAPP::Plan;
    File::Path::make_path($dir);
    $self->git_or_die( 'init', AAPP::Git::init_repo($dir) );
    $self->in_dir(
        $dir,
        sub {
            local %AAPP::Paths::paths = ();
            $code->();
            AAPP::Plan::lease_release( AAPP::Plan::lease_files() );
        }
    );
    return 1;
}

sub test_hash_recorded_and_moved
{
    my ($self) = @_;
    my $plans = "$self->{scratch}/hashrepo/plans";
    in_repo(
        $self,
        "$self->{scratch}/hashrepo",
        sub {
            File::Path::make_path( "$plans/current", "$plans/done" );
            local $AAPP::State::plans_dir = $plans;
            my $path = "$plans/current/P1-x.md";
            $self->eq_or_die( ( AAPP::Plan::plan_create( $path, "# P\n" ) )[0], RETURN_OK, 'plan_create' );
            my $store = AAPP::Paths::doc_hash_dir($plans);
            $self->file_exists_or_die("$store/current/P1-x.md.sha256");
            my $outside = scratch_file( $self, 'outside.md', "# O\n" );
            ( AAPP::Doc->doc_read($outside) )[1]->save();
            $self->eq_or_die( scalar( () = glob("\Q$store\E/*/outside.md.sha256") ), 0, 'no record outside the plans root' );
            my $inode = ( stat($path) )[1];
            $self->eq_or_die( ( AAPP::Plan::plan_move( $path, "$plans/done/P1-x.md" ) )[0], RETURN_OK, 'plan_move' );
            $self->eq_or_die( ( stat("$plans/done/P1-x.md") )[1], $inode, 'the moved plan keeps its inode' );
            $self->file_exists_or_die("$store/done/P1-x.md.sha256");
            $self->true_or_die( !-e "$store/current/P1-x.md.sha256", 'the old record is gone' );
        }
    );
    return 1;
}

sub test_write_check_names_outside_writes
{
    my ($self) = @_;
    my $plans = "$self->{scratch}/checkrepo/check";
    in_repo(
        $self,
        "$self->{scratch}/checkrepo",
        sub {
            File::Path::make_path("$plans/current");
            local $AAPP::State::plans_dir = $plans;
            AAPP::Tests::write_text( "$plans/current/$_.md", "# $_\n" ) for qw(P1-a P2-b P3-c);
            AAPP::Plan::plan_edit( "$plans/current/$_.md", sub {1} ) for qw(P1-a P2-b);
            AAPP::Plan::lease_release( AAPP::Plan::lease_files() );
            AAPP::Tests::write_text( "$plans/current/P2-b.md", "# changed by hand\n" );
            $self->eq_or_die( join( ' ', AAPP::Doc::write_check($plans) ), 'current/P2-b.md', 'only the plan written outside save' );
        }
    );
    return 1;
}

sub test_write_check_report_warns_once
{
    my ($self) = @_;
    my $plans = "$self->{scratch}/report/.plans";
    File::Path::make_path("$plans/current");
    my $path = "$plans/current/P1-a.md";
    AAPP::Tests::write_text( $path, "# P\n" );
    in_repo( $self, "$self->{scratch}/report", sub { AAPP::Plan::plan_edit( $path, sub {1} ) } );
    open( my $fh, '>', $path ) or die "cannot write $path: $!\n";
    print {$fh} "# by hand\n";
    close($fh);
    my $log   = "$self->{scratch}/report.log";
    my @first = AAPP::Doc::write_check_report( $plans, { event => 'post-refine', test => 't/x.t::test_y', log => $log, quiet => 1 } );
    $self->match_or_die( $first[0] // '', qr/post-refine: current\/P1-a\.md written outside AAPP::Doc::save \[test t\/x\.t::test_y\]$/, 'the report names event, plan and test' );
    $self->match_or_die( AAPP::Tests::read_text($log), qr/current\/P1-a\.md written outside/, 'appended to the log' );
    my @again = AAPP::Doc::write_check_report( $plans, { log => $log, quiet => 1 } );
    $self->eq_or_die( scalar(@again), 0, 'warned once: the warned hash is kept' );
    return 1;
}

sub test_write_check_report_keeps_recorded_hash
{
    my ($self) = @_;
    my $plans = "$self->{scratch}/keep/.plans";
    File::Path::make_path("$plans/current");
    my $path = "$plans/current/P1-a.md";
    AAPP::Tests::write_text( $path, "# P\n" );
    in_repo( $self, "$self->{scratch}/keep", sub { AAPP::Plan::plan_edit( $path, sub {1} ) } );
    AAPP::Tests::write_text( $path, "# by hand\n" );
    my $log = "$self->{scratch}/keep.log";
    my @first = AAPP::Doc::write_check_report( $plans, { log => $log, quiet => 1 } );
    $self->eq_or_die( scalar(@first), 1, 'the stray write warns' );
    $self->eq_or_die( join( ' ', AAPP::Doc::write_check($plans) ), 'current/P1-a.md', 'the recorded hash is unchanged: the plan is still written outside save' );
    AAPP::Tests::write_text( $path, "# by hand, again\n" );
    my @second = AAPP::Doc::write_check_report( $plans, { log => $log, quiet => 1 } );
    $self->eq_or_die( scalar(@second), 1, 'another stray write warns again' );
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
