package AAPP::T::Core::Pickup;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd        ();
use File::Path ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Tests ();
use AAPP::Pickup qw(
    parse_line
    format_line
    today_utc
    calculate_age
    is_older_than
    resolve_file
    validate_file_path
    scan_categories
    read_pickup
    write_pickup
    pickup_title_max
);

# Each test_<name> sub is described by its line in lib/docs/core/pickup.md. Run alone: prove -l t/core/pickup.t

# Usage     : fixture($self)
# Purpose   : Initializes an empty git repository in the sandbox.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    return $self->init_repo();
}

sub test_parse_valid_lines
{
    my ($self) = @_;

    # Top-level note
    my $line1 = "- [ ] 2026-11-04 : Sample Title : note.md : This is a description";
    my $p1 = parse_line($line1);
    $self->true_or_die( defined $p1, 'parsed line1' );
    $self->eq_or_die( $p1->{checked}, 0, 'line1 unchecked' );
    $self->eq_or_die( $p1->{date}, '2026-11-04', 'line1 date' );
    $self->eq_or_die( $p1->{title}, 'Sample Title', 'line1 title' );
    $self->eq_or_die( $p1->{file}, 'note.md', 'line1 file' );
    $self->eq_or_die( $p1->{description}, 'This is a description', 'line1 description' );
    $self->eq_or_die( $p1->{category}, '', 'line1 category empty' );

    # Categorized file under sort/
    my $line2 = "- [x] 2026-10-27 : OAuth Token Refresh : sort/auth/token.md : Grace period tokens with : colon in text";
    my $p2 = parse_line($line2);
    $self->true_or_die( defined $p2, 'parsed line2' );
    $self->eq_or_die( $p2->{checked}, 1, 'line2 checked' );
    $self->eq_or_die( $p2->{date}, '2026-10-27', 'line2 date' );
    $self->eq_or_die( $p2->{title}, 'OAuth Token Refresh', 'line2 title' );
    $self->eq_or_die( $p2->{file}, 'sort/auth/token.md', 'line2 file' );
    $self->eq_or_die( $p2->{description}, 'Grace period tokens with : colon in text', 'line2 description preserved with colons' );
    $self->eq_or_die( $p2->{category}, 'auth', 'line2 category extracted' );

    # No detail file (empty file cell)
    my $line3 = "- [ ] 2026-11-01 : Quick Idea :  : Pure description line";
    my $p3 = parse_line($line3);
    $self->true_or_die( defined $p3, 'parsed line3' );
    $self->eq_or_die( $p3->{file}, '', 'line3 empty file' );
    $self->eq_or_die( $p3->{title}, 'Quick Idea', 'line3 title' );
    $self->eq_or_die( $p3->{description}, 'Pure description line', 'line3 description' );

    return 1;
}

sub test_parse_rejects_malformed
{
    my ($self) = @_;

    # Missing checkbox
    $self->true_or_die( !defined parse_line("2026-11-04 : Title : file.md : desc"), 'rejects line without checkbox' );

    # Fewer than 3 colons
    $self->true_or_die( !defined parse_line("- [ ] 2026-11-04 : Title : desc"), 'rejects line with only 2 colons' );
    $self->true_or_die( !defined parse_line("- [ ] Title only"), 'rejects line without colons' );

    # Malformed date
    $self->true_or_die( !defined parse_line("- [ ] 26-11-04 : Title : file.md : desc"), 'rejects invalid date format' );
    $self->true_or_die( !defined parse_line("- [ ] not-a-date : Title : file.md : desc"), 'rejects non-numeric date' );

    # Empty title or description
    $self->true_or_die( !defined parse_line("- [ ] 2026-11-04 :  : file.md : desc"), 'rejects empty title' );
    $self->true_or_die( !defined parse_line("- [ ] 2026-11-04 : Title : file.md :  "), 'rejects empty description' );

    return 1;
}

sub test_format_line
{
    my ($self) = @_;

    my $entry = {
        checked     => 0,
        date        => '2026-11-04',
        title       => 'Test Idea',
        file        => 'sort/cli/idea.md',
        description => 'CLI idea description',
    };
    my $formatted = format_line($entry);
    $self->eq_or_die( $formatted, '- [ ] 2026-11-04 : Test Idea : sort/cli/idea.md : CLI idea description', 'format_line from hashref' );

    my $formatted_args = format_line( '2026-11-02', 'Arg Title', '', 'Arg description', 1 );
    $self->eq_or_die( $formatted_args, '- [x] 2026-11-02 : Arg Title :  : Arg description', 'format_line from arguments' );

    return 1;
}

sub test_path_traversal_guard
{
    my ($self) = @_;

    $self->true_or_die( !validate_file_path('../outside.md'), 'rejects .. path traversal' );
    $self->true_or_die( !validate_file_path('sort/../../secret.txt'), 'rejects nested .. traversal' );
    $self->true_or_die( !validate_file_path('/etc/passwd'), 'rejects leading slash' );
    $self->true_or_die( validate_file_path('sort/auth/token.md'), 'accepts valid relative path' );
    $self->true_or_die( validate_file_path('note.md'), 'accepts valid file basename' );
    $self->true_or_die( validate_file_path(''), 'accepts empty file' );

    my $resolved_bad = resolve_file('../outside.md', '/sandbox/.plans/pickup');
    $self->true_or_die( !defined $resolved_bad, 'resolve_file returns undef for traversal' );

    my $resolved_good = resolve_file('note.md', '/sandbox/.plans/pickup');
    $self->eq_or_die( $resolved_good, '/sandbox/.plans/pickup/note.md', 'resolve_file returns full path' );

    return 1;
}

sub test_date_and_age_calculations
{
    my ($self) = @_;

    # Fixed base time: 2026-11-04 12:00:00 UTC (epoch 1793793600)
    my $now = 1793793600;

    $self->eq_or_die( calculate_age('2026-11-04', $now), 'today', 'same day is today' );
    $self->eq_or_die( calculate_age('2026-11-03', $now), '1d ago', '1 day earlier is 1d ago' );
    $self->eq_or_die( calculate_age('2026-10-21', $now), '14d ago', '14 days earlier is 14d ago' );

    $self->true_or_die( is_older_than('2026-10-21', 7, $now), '14d is older than 7d' );
    $self->true_or_die( !is_older_than('2026-11-03', 7, $now), '1d is not older than 7d' );
    $self->true_or_die( !is_older_than('2026-11-04', 0, $now), 'today is not older than 0d' );

    return 1;
}

sub test_category_discovery
{
    my ($self) = @_;

    my $pickup_dir = "$self->{scratch}/pickup_test";
    File::Path::make_path("$pickup_dir/sort/auth");
    File::Path::make_path("$pickup_dir/sort/cli");
    File::Path::make_path("$pickup_dir/sort/empty_cat");

    my @items = (
        { category => 'auth' },
        { category => 'auth' },
        { category => 'cli' },
    );

    my @cats = scan_categories($pickup_dir, \@items);
    $self->eq_or_die( scalar(@cats), 3, 'found 3 categories' );
    $self->eq_or_die( $cats[0]{category}, 'auth', 'first cat auth' );
    $self->eq_or_die( $cats[0]{count}, 2, 'auth count 2' );
    $self->eq_or_die( $cats[1]{category}, 'cli', 'second cat cli' );
    $self->eq_or_die( $cats[1]{count}, 1, 'cli count 1' );
    $self->eq_or_die( $cats[2]{category}, 'empty_cat', 'third cat empty_cat' );
    $self->eq_or_die( $cats[2]{count}, 0, 'empty_cat count 0' );

    return 1;
}

sub test_writes_leased_on_a_fresh_read
{
    my ($self) = @_;
    File::Path::make_path('.plans/pickup');
    my $file  = Cwd::getcwd() . '/.plans/pickup.md';
    my @ideas = map { format_line( '2026-12-01', "Idea $_", '', "About $_", 0 ) } qw(A B);
    AAPP::Tests::write_text( $file, join( '', map {"$_\n"} @ideas ) );
    my ($items) = read_pickup($file);
    my $other = format_line( '2026-12-02', 'Idea C', '', 'Added meanwhile', 0 );
    AAPP::Tests::write_text( $file, AAPP::Tests::read_text($file) . "$other\n" );
    my $r = $self->perl_call( {}, 'AAPP::Runner::Pickup', 'remove_line', $items->[0], { file => $file, dir => '.plans/pickup' } );
    $self->eq_or_die( $r->{ret}[0], RETURN_OK, 'remove_line writes: ' . $r->{err} );
    $self->eq_or_die( AAPP::Tests::read_text($file), "$ideas[1]\n$other\n", 'the line read earlier goes; the line another writer added meanwhile stays' );
    my $mark = sub { my ($lines) = @_; require AAPP::Lease; return [ @{$lines}, 'leased: ' . ( AAPP::Lease::lease_of($file) ? 1 : 0 ) ] };
    $self->lib_call( 'pickup', 'write_pickup', $file, $mark );
    $self->match_or_die( AAPP::Tests::read_text($file), qr/^leased: 1\n\z/m, 'the change runs under the file\'s lease in ledgers' );
    my $before = AAPP::Tests::read_text($file);
    $self->lib_call( 'pickup', 'write_pickup', $file, sub { return } );
    $self->eq_or_die( AAPP::Tests::read_text($file), $before, 'a change that returns nothing writes nothing' );
    $self->eq_or_die( scalar( AAPP::Tests::lock_lines('ledgers') ), 0, 'every lease released' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
