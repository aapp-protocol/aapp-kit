package AAPP::Pickup;

use strict;
use warnings;
use utf8;
use 5.026;
use Time::Piece;
use File::Spec;
use File::Basename ();

use Exporter 'import';

use AAPP::Constants qw(
    AAPP_PICKUP_SORT_DIR
    PICKUP_DATE_REGEX
    DEFAULT_PICKUP_TITLE_MAX
    MIN_PICKUP_TITLE_MAX
    RETURN_OK
    RETURN_FAIL
);
use AAPP::Cache ();
use AAPP::Config ();

our @EXPORT_OK = qw(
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
    resolve_key
);

# Usage     : my ($rc, $max) = pickup_title_max()
# Purpose   : Maximum characters for a pickup title (aapp.pickupTitleMax).
# Returns   : (RETURN_OK, $max), or (RETURN_FAIL, $message) naming the key.
sub pickup_title_max {
    return AAPP::Config::get_int( 'aapp.pickupTitleMax', DEFAULT_PICKUP_TITLE_MAX, MIN_PICKUP_TITLE_MAX );
}

# Usage     : my $today = today_utc([$epoch])
# Purpose   : Returns current UTC date string YYYY-MM-DD.
sub today_utc {
    my ($epoch) = @_;
    $epoch //= time();
    return gmtime($epoch)->strftime('%Y-%m-%d');
}

# Usage     : my $valid = validate_file_path($path)
# Purpose   : Verifies that a relative file path does not contain traversal ('..' or leading '/').
sub validate_file_path {
    my ($file) = @_;
    return 1 if !defined $file || $file eq '';
    return 0 if $file =~ m{(?:^|[/\\])\.\.(?:[/\\]|$)};
    return 0 if $file =~ m{^[/\\]};
    return 1;
}

# Usage     : my $path = resolve_file($file, $pickup_dir)
# Purpose   : Resolves relative path inside pickup directory safely, rejecting traversal.
sub resolve_file {
    my ( $file, $pickup_dir ) = @_;
    return '' if !defined $file || $file eq '';
    return undef if !validate_file_path($file);
    return "$pickup_dir/$file";
}

# Usage     : my $age_str = calculate_age($date_str, [$now_epoch])
# Purpose   : Returns relative age string: 'today', '1d ago', '14d ago', etc.
sub calculate_age {
    my ( $date_str, $now_epoch ) = @_;
    return '' if !defined $date_str || $date_str !~ PICKUP_DATE_REGEX;
    $now_epoch //= time();

    my $t = eval { Time::Piece->strptime( $date_str, '%Y-%m-%d' ) };
    return '' if !$t;

    my $diff_seconds = $now_epoch - $t->epoch;
    my $days = int( $diff_seconds / 86400 );
    return 'today' if $days <= 0;
    return "${days}d ago";
}

# Usage     : my $older = is_older_than($date_str, $days_limit, [$now_epoch])
# Purpose   : Returns 1 if date is strictly older than $days_limit days.
sub is_older_than {
    my ( $date_str, $days_limit, $now_epoch ) = @_;
    return 0 if !defined $date_str || $date_str !~ PICKUP_DATE_REGEX;
    $now_epoch //= time();

    my $t = eval { Time::Piece->strptime( $date_str, '%Y-%m-%d' ) };
    return 0 if !$t;

    my $diff_seconds = $now_epoch - $t->epoch;
    my $days = int( $diff_seconds / 86400 );
    return $days > $days_limit ? 1 : 0;
}

# Usage     : my $entry = parse_line($line, [$pickup_dir])
# Purpose   : Parses a 4-field line split on the first 3 colons by position:
#             - [ ] <Date> : <Title> : <file> : <description>
sub parse_line {
    my ( $line, $pickup_dir ) = @_;
    return undef if !defined $line;

    # Must start with checkbox marker
    return undef unless $line =~ /^\s*-\s*\[([ xX])\]\s+(.*)$/;
    my $checked = ( $1 eq ' ' ? 0 : 1 );
    my $rest    = $2;

    # Split on first three colons by position
    my $c1 = index( $rest, ':' );
    return undef if $c1 < 0;
    my $c2 = index( $rest, ':', $c1 + 1 );
    return undef if $c2 < 0;
    my $c3 = index( $rest, ':', $c2 + 1 );
    return undef if $c3 < 0;

    my $date  = substr( $rest, 0, $c1 );
    my $title = substr( $rest, $c1 + 1, $c2 - $c1 - 1 );
    my $file  = substr( $rest, $c2 + 1, $c3 - $c2 - 1 );
    my $desc  = substr( $rest, $c3 + 1 );

    # Trim leading and trailing whitespace
    $date  =~ s/^\s+|\s+$//g;
    $title =~ s/^\s+|\s+$//g;
    $file  =~ s/^\s+|\s+$//g;
    $desc  =~ s/^\s+|\s+$//g;

    # Validation
    return undef unless $date =~ PICKUP_DATE_REGEX;
    return undef if $title eq '';
    return undef if $desc eq '';

    # Validate file path against traversal
    return undef unless validate_file_path($file);

    # Category extraction from file path if under sort/
    my $category = '';
    if ( $file =~ m{^sort/([^/]+)/} ) {
        $category = $1;
    }

    my $file_missing = 0;
    if ( defined $pickup_dir && $file ne '' ) {
        my $full_path = "$pickup_dir/$file";
        $file_missing = -f $full_path ? 0 : 1;
    }

    return {
        checked      => $checked,
        date         => $date,
        title        => $title,
        file         => $file,
        description  => $desc,
        category     => $category,
        file_missing => $file_missing,
    };
}

# Usage     : my $line = format_line($entry) or format_line($date, $title, $file, $desc, [$checked])
# Purpose   : Formats a 4-field pickup line: '- [ ] <Date> : <Title> : <file> : <description>'
sub format_line {
    my $arg = shift;
    my ( $date, $title, $file, $desc, $checked );
    if ( ref $arg eq 'HASH' ) {
        $date    = $arg->{date} // today_utc();
        $title   = $arg->{title} // '';
        $file    = $arg->{file} // '';
        $desc    = $arg->{description} // '';
        $checked = $arg->{checked} // 0;
    }
    else {
        $date    = $arg // today_utc();
        $title   = shift // '';
        $file    = shift // '';
        $desc    = shift // '';
        $checked = shift // 0;
    }

    my $box = $checked ? '[x]' : '[ ]';
    return "- $box $date : $title : $file : $desc";
}

# Usage     : my @categories = scan_categories($pickup_dir, [\@items])
# Purpose   : Scans .plans/pickup/sort/ and counts ideas per category.
sub scan_categories {
    my ( $pickup_dir, $items ) = @_;
    my %counts;

    # Scan directory if exists
    my $sort_dir = "$pickup_dir/sort";
    if ( -d $sort_dir ) {
        if ( opendir my $dh, $sort_dir ) {
            while ( my $entry = readdir $dh ) {
                next if $entry =~ /^\./;
                if ( -d "$sort_dir/$entry" ) {
                    $counts{$entry} //= 0;
                }
            }
            closedir $dh;
        }
    }

    # Count from items if provided
    if ( defined $items && ref $items eq 'ARRAY' ) {
        foreach my $it (@$items) {
            if ( defined $it->{category} && $it->{category} ne '' ) {
                $counts{ $it->{category} }++;
            }
        }
    }

    my @res;
    foreach my $cat ( sort keys %counts ) {
        push @res, {
            category => $cat,
            count    => $counts{$cat},
        };
    }
    return @res;
}

# Usage     : my ($items, $raw_lines) = read_pickup($pickup_file, [$pickup_dir])
# Purpose   : Reads pickup.md and returns arrayref of parsed entries with 1-based index.
sub read_pickup {
    my ( $pickup_file, $pickup_dir ) = @_;
    return ( [], [] ) unless defined $pickup_file && -f $pickup_file;

    open my $fh, '<', $pickup_file or return ( [], [] );
    binmode $fh, ':encoding(UTF-8)';
    my @lines = <$fh>;
    close $fh;

    my @items;
    my $index = 1;
    for my $line (@lines) {
        chomp $line;
        my $parsed = parse_line( $line, $pickup_dir );
        if ($parsed) {
            $parsed->{index}    = $index++;
            $parsed->{raw_line} = $line;
            push @items, $parsed;
        }
    }

    return ( \@items, \@lines );
}

# Usage     : my ( $rc, $message ) = write_pickup($pickup_file, sub { my ($lines) = @_; ...; return \@new })
# Purpose   : The one writer of pickup.md: under its lease in 'ledgers', the change gets the file's lines
#             as read now (none for a file not there yet) and returns the lines to write, or undef to
#             write nothing.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message) when the lease is refused or the file cannot be
#             written.
sub write_pickup {
    my ( $pickup_file, $change ) = @_;
    require AAPP::Lease;
    require AAPP::State;
    my ( $l_rc, $entry ) = AAPP::Lease::lease_checked( 'ledgers', $pickup_file );
    return ( RETURN_FAIL, $entry ) if $l_rc != RETURN_OK;
    my ( undef, $lines ) = read_pickup($pickup_file);
    my $out = $change->( [ @{$lines} ] );
    if ( defined $out ) {
        my $fh;
        open( $fh, '>:encoding(UTF-8)', $pickup_file ) or return ( RETURN_FAIL, "Could not write $pickup_file: $!" );
        print {$fh} map {"$_\n"} @{$out};
        close($fh) or return ( RETURN_FAIL, "Could not write $pickup_file: $!" );
        AAPP::Cache::forget($pickup_file);
    }
    AAPP::Lease::lease_stamp($entry);
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $item, $err) = resolve_key($key, $pickup_file, $pickup_dir)
# Purpose   : Resolves <key> as an exact title or fingerprint-guarded 1-based index.
sub resolve_key
{
    my ( $key, $pickup_file, $pickup_dir ) = @_;
    require AAPP::Paths;
    my ( $items, $raw_lines ) = read_pickup( $pickup_file, $pickup_dir );

    if ( $key =~ /^[0-9]+$/ ) {
        my $target_idx = int($key);
        require AAPP::Git;
        require AAPP::Git::Index;
        my ( $g_ok, $buf_path ) = AAPP::Git::git_path('aapp_pickup_fingerprint');
        if ( $g_ok != RETURN_OK || !-f $buf_path ) {
            return ( RETURN_FAIL, undef, "List fingerprint buffer not found. Run 'aapp pickup list' first to verify indices." );
        }
        my $recorded_sha = do {
            open my $fh, '<', $buf_path;
            my $line = <$fh>;
            close $fh if $fh;
            $line =~ s/\s+$// if defined $line;
            $line // '';
        };
        my ( undef, $current_sha ) = AAPP::Git::Index::hash_file($pickup_file);

        if ( $recorded_sha eq '' || $current_sha ne $recorded_sha ) {
            return ( RETURN_FAIL, undef, ".plans/pickup.md changed since last listing (fingerprint mismatch). Run 'aapp pickup list' to refresh indices." );
        }

        my ($matched) = grep { $_->{index} == $target_idx } @$items;
        if ( !$matched ) {
            return ( RETURN_FAIL, undef, "Index $target_idx is out of range (1.." . scalar(@$items) . "). Run 'aapp pickup list'." );
        }
        return ( RETURN_OK, $matched, '' );
    } else {
        my ($matched) = grep { lc( $_->{title} ) eq lc($key) } @$items;
        if ( !$matched ) {
            return ( RETURN_FAIL, undef, "No pickup idea matches exact title '$key'. Substring matching is only for 'list'." );
        }
        return ( RETURN_OK, $matched, '' );
    }
}

# Usage     : my $sha = AAPP::Pickup::last_commit_sha($dir)
# Purpose   : Reads short HEAD SHA of the given repository or worktree.
# Returns   : Short SHA string or empty string.
sub last_commit_sha
{
    my ($dir) = @_;
    $dir //= AAPP::State::plans_root();
    return "" if !defined $dir || !-d $dir;
    require AAPP::Git::Refs;
    my ( undef, $sha ) = AAPP::Git::Refs::short( 'HEAD', { dir => $dir } );
    return $sha;
}

1;
