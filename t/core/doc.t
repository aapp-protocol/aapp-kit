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
    my ( undef, $short ) = AAPP::Doc->from_text( "# T\nshort\n", $path );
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
    my ($doc) = cut_doc("## A\n```perl\n## in a fence\n```\n## B\n");
    $self->eq_or_die( index_text( $doc->{headers} ), 'A=1 B=2', 'a heading inside a fence starts no block' );
    $self->eq_or_die( shape( $doc->{blocks}[1] ), 'L F3', 'the fence is one item, its lines no selector sees' );
    return 1;
}

# Usage     : my ($doc, $stop_order, $left) = cut_doc($text, $stop)
# Purpose   : A parent document cut by cut_sections from text, with an optional stop line.
# Returns   : The document, what cut_sections returned, and how many lines the raw list kept.
sub cut_doc
{
    my ( $text, $stop ) = @_;
    my @raw = AAPP::Doc::lines_of($text);
    my $doc = bless( { file => '', eol => "\n", blocks => [] }, 'AAPP::Doc' );
    my $at  = $doc->cut_sections( \@raw, $stop );
    return ( $doc, $at, scalar(@raw) );
}

# Usage     : my $shape = shape(\@list)
# Purpose   : A list's items as text: 'L' a line, 'F<n>' a fence item of n lines, '[...]' a sub-block.
# Returns   : The text.
sub shape
{
    my ($list) = @_;
    return join( ' ', map { ref($_) eq 'ARRAY' ? '[' . shape($_) . ']' : ref($_) ? ( $_->{kind} eq 'fence' ? 'F' . scalar( @{ $_->{lines} } ) : '?' ) : 'L' } @{$list} );
}

sub test_fence_closes_only_on_its_own_marker
{
    my ($self) = @_;
    my $text = "# T\n## A\n````markdown\n```perl\n## not a heading\n```\n````\n" . "~~~\n```\n## x\n```\n~~~\n" . "```\n~~~\n## y\n~~~\n```\n## B\n";
    my ( $doc, undef, $left ) = cut_doc($text);
    $self->eq_or_die( index_text( $doc->{headers} ), 'A=1 B=2', 'only the two headings outside fences start blocks' );
    $self->eq_or_die( shape( $doc->{blocks}[1] ), 'L F5 F5 F5', 'each fence holds the other marker and the shorter run as text' );
    $self->eq_or_die( $left, 0, 'the raw list ends empty' );
    $self->eq_or_die( join( '', $doc->lines() ), $text, 'the lines read back as written' );
    my ($indented) = cut_doc("## A\n   ```\n## in\n  ```  \n## B\n    ```\n## C\n");
    $self->eq_or_die( index_text( $indented->{headers} ), 'A=1 B=2 C=3', 'up to three spaces open and close; four open nothing' );
    return 1;
}

sub test_heading_inside_inner_block_cuts_nothing
{
    my ($self) = @_;
    require AAPP::Doc::Plan;
    my ( undef, $doc ) = AAPP::Doc::Plan->from_text( "# T\n## Notes\n````\n```\n## inner\n### inner sub\n```\n````\n### Real\nline\n", '' );
    $self->eq_or_die( join( ' ', $doc->sections() ), 'Notes', 'no block from the inner heading' );
    my ( $list, $index ) = $doc->sub_blocks('Notes');
    $self->eq_or_die( index_text($index), 'Real=2', 'no sub-block from the inner heading' );
    $self->eq_or_die( shape($list), 'L F6 [L L]', 'the fence stays one item before the sub-block' );
    return 1;
}

sub test_unclosed_fence_runs_to_end
{
    my ($self) = @_;
    my ( $doc, undef, $left ) = cut_doc("# T\n## A\n```\n## B\ntext\n");
    $self->eq_or_die( index_text( $doc->{headers} ), 'A=1', 'no heading after an unclosed opener' );
    $self->eq_or_die( shape( $doc->{blocks}[1] ), 'L F3', 'the fence runs to the end' );
    $self->eq_or_die( $left, 0, 'every line taken' );
    return 1;
}

sub test_fence_is_one_item_round_trip
{
    my ($self) = @_;
    require AAPP::Doc::Plan;
    my %cases = (
        'fence-lf.md'   => "# T\n\n## A\n```perl\n## x\n```\ntext ✓\n~~~\n```\n~~~\n## B\n````\n```\n````",
        'fence-crlf.md' => "# T\r\n## A\r\n```\r\n## x\r\n```\r\n## B\r\n",
    );
    foreach my $name ( sort keys %cases ) {
        my $bytes = Encode::encode( 'UTF-8', $cases{$name} );
        my $path  = scratch_file( $self, $name, $bytes );
        my ( undef, $doc ) = AAPP::Doc::Plan->doc_read($path);
        my @fences = grep { ref($_) eq 'HASH' && $_->{kind} eq 'fence' } map { @{$_} } @{ $doc->{blocks} }[ 1 .. $#{ $doc->{blocks} } ];
        $self->eq_or_die( scalar(@fences), $name eq 'fence-lf.md' ? 3 : 1, "$name: each fence one item" );
        $self->eq_or_die( ( $doc->save() )[0], RETURN_OK, "$name saves" );
        $self->eq_or_die( raw($path), $bytes, "$name is byte-identical" );
    }
    return 1;
}

sub test_cut_stops_at_stop_line
{
    my ($self) = @_;
    my $stop = '<!-- STOP -->';
    my ( $doc, $at, $left ) = cut_doc( "# T\n## A\n```\n$stop\n```\n## B\n$stop\n## C\nx\n", $stop );
    $self->eq_or_die( index_text( $doc->{headers} ), 'A=1 B=2', 'a heading after the stop line cuts nothing' );
    $self->eq_or_die( shape( $doc->{blocks}[1] ), 'L F3', 'a stop line inside a fence stops nothing' );
    $self->eq_or_die( $at, 3, 'the stop block order' );
    $self->eq_or_die( join( '', @{ $doc->{blocks}[3] } ), "$stop\n## C\nx\n", 'from the stop line to the end, one block' );
    $self->eq_or_die( $left, 0, 'every line taken' );
    my ( undef, $none ) = cut_doc( "# T\n## A\n", $stop );
    $self->true_or_die( !defined $none, 'no stop line: no stop block' );
    return 1;
}

sub test_default_section_key
{
    my ($self) = @_;
    my ($doc) = cut_doc("# T\n## 📦 6. Change Log & Refinement History\n## Plain\n");
    $self->eq_or_die( index_text( $doc->{headers} ), 'Change Log & Refinement History=1 Plain=2', 'each key is the heading name, glyph and number removed' );
    $self->eq_or_die( $doc->section_key("## 💥 4. Blast Radius\n"), 'Blast Radius', 'the parent key' );
    return 1;
}

sub test_line_number_counts_items
{
    my ($self) = @_;
    require AAPP::Doc::Plan;
    my ( undef, $doc ) = AAPP::Doc::Plan->from_text( "# T\n## Notes\n```\nx\n```\n### Sub\n- [ ] line\n## Next\n", '' );
    $doc->sub_blocks('Notes');
    $self->eq_or_die( $doc->line_number( 1, 1 ),    3, 'the fence item' );
    $self->eq_or_die( $doc->line_number( 1, 2 ),    6, 'the item after a fence item' );
    $self->eq_or_die( $doc->line_number( 1, 2, 1 ), 7, 'a line inside a sub-block' );
    $self->eq_or_die( $doc->line_number( 2, 0 ),    8, 'the next block' );
    return 1;
}

sub test_title_getter_and_setter
{
    my ($self) = @_;
    my ( undef, $doc ) = AAPP::Doc->from_text( "# 🗺️ Plan P-7: Old Name\nbody\n", '' );
    $self->eq_or_die( $doc->title(), '🗺️ Plan P-7: Old Name', "line 1's text" );
    $self->eq_or_die( $doc->title_name(), 'Old Name', 'its name after the type and id' );
    $doc->set_title('🗺️ Plan P-7: New Name');
    $self->eq_or_die( $doc->text(), "# 🗺️ Plan P-7: New Name\nbody\n", 'set_title rewrites line 1, its ending kept' );
    return 1;
}

# The markdown file the heading_section tests read: headings from '#' to '####', fences between them.
our @MARKDOWN = ( '# Title', '## Modules', '### Doc', 'doc text', '#### Detail', 'detail text', '### Plan', 'plan text', '## Flows', 'flow text' );

sub test_heading_section_any_level
{
    my ($self) = @_;
    my $sec = AAPP::Doc::heading_section( \@MARKDOWN, '### Doc' );
    $self->eq_or_die( join( '|', @{$sec} ), '### Doc|doc text|#### Detail|detail text', 'a level-3 section ends at the next level-3 heading' );
    $sec = AAPP::Doc::heading_section( \@MARKDOWN, '#### Detail' );
    $self->eq_or_die( join( '|', @{$sec} ), '#### Detail|detail text', 'a level-4 section ends at a higher heading' );
    $sec = AAPP::Doc::heading_section( \@MARKDOWN, '## Flows' );
    $self->eq_or_die( join( '|', @{$sec} ), '## Flows|flow text', 'the last section runs to the end' );
    $self->true_or_die( !defined AAPP::Doc::heading_section( \@MARKDOWN, '### Absent' ), 'an absent heading gives undef' );
    $self->true_or_die( !defined AAPP::Doc::heading_section( \@MARKDOWN, '## Doc' ), 'the same name at another level is another heading' );
    return 1;
}

sub test_heading_section_skips_fences
{
    my ($self) = @_;
    my @lines = ( '## Modules', '````markdown', '## Modules', '```', '## Flows', '```', '````', 'after', '~~~', '## Flows', '~~~', '## Flows', 'flow text' );
    my $sec = AAPP::Doc::heading_section( \@lines, '## Modules' );
    $self->eq_or_die( scalar( @{$sec} ), 11, 'headings inside the fences neither end nor start the section' );
    $sec = AAPP::Doc::heading_section( \@lines, '## Flows' );
    $self->eq_or_die( join( '|', @{$sec} ), '## Flows|flow text', 'the heading outside the fences is found' );
    return 1;
}

sub test_heading_replace_in_place
{
    my ($self) = @_;
    my @lines = @MARKDOWN;
    $self->eq_or_die( AAPP::Doc::heading_replace( \@lines, '### Doc', [ '### Doc', 'new text' ] ), 1, 'replaced' );
    $self->eq_or_die( join( '|', @lines ), '# Title|## Modules|### Doc|new text|### Plan|plan text|## Flows|flow text', 'the section and its sub-sections replaced, the lines around unchanged' );
    my @twice = ( '## A', 'one', '## A', 'two' );
    AAPP::Doc::heading_replace( \@twice, '## A', ['## A', 'new'] );
    $self->eq_or_die( join( '|', @twice ), '## A|new|## A|two', 'the first section only' );
    my @same = @MARKDOWN;
    $self->eq_or_die( AAPP::Doc::heading_replace( \@same, '### Absent', ['x'] ), 0, 'an absent heading gives 0' );
    $self->eq_or_die( join( '|', @same ), join( '|', @MARKDOWN ), 'and changes nothing' );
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
            AAPP::Lease::lease_release( AAPP::Lease::lease_files() );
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
            AAPP::Lease::lease_release( AAPP::Lease::lease_files() );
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
