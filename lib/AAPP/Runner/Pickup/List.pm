package AAPP::Runner::Pickup::List;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::CommitEngine ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_WARN DEFAULT_PICKUP_LIST_CAP);
use AAPP::HookDispatcher ();
use AAPP::Logger ();
use AAPP::Paths ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::Runner::Pickup ();
use AAPP::Util ();

# 'list [ <n> | all ] [ category <cat> ] [ older-than <N>d ] [ sort age ] [ search <text> [ search <text> ]... ]'
our %SPEC = (
    verb     => 'pickup list',
    targets  => [ { name => 'n', count => 'optional', check => sub { return $_[0] =~ /^(?:[0-9]+|all)$/ ? 1 : 0; } } ],
    keywords => { category => 'optional', 'older-than' => 'optional', sort => 'optional', search => 'optional-plus' },
    texts    => 0,
);

# Usage     : AAPP::Runner::Pickup::List->run(@args)
# Purpose   : Lists open ideas with their age, filtered by category, age and search texts, oldest first
#             with 'sort age', and records the content fingerprint index keys are checked against.
# Returns   : The result: total, shown, fingerprint and the items; a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $n   = $parsed->{targets}[0];
    my $cap = !defined $n ? DEFAULT_PICKUP_LIST_CAP : $n eq 'all' ? 0 : int($n);
    my %kw  = %{ $parsed->{keywords} };
    my $older_than;
    if ( defined $kw{'older-than'} ) {
        if ( $kw{'older-than'} !~ /^([0-9]+)d$/ ) {
            return AAPP::Runner::refusal("Invalid older-than duration '$kw{'older-than'}'; expected <N>d; see 'aapp help pickup'");
        }
        $older_than = int($1);
    }
    if ( defined $kw{sort} && $kw{sort} ne 'age' ) {
        return AAPP::Runner::refusal("'sort' takes only 'age', not '$kw{sort}'; see 'aapp help pickup'");
    }
    my $paths;
    ( $rc, $paths ) = AAPP::Runner::Pickup::paths();
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($paths);
    }
    my ( $pulled, $new ) = AAPP::Runner::Pickup::pull('list');
    if ($pulled) {
        my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( "pickup(pull): $new ideas", { approved => 1 }, $AAPP::Paths::PICKUP_FILE );
        AAPP::Logger::print_msg( RETURN_WARN, "The pulled ideas stay uncommitted: $c_why", 1 ) if $c_rc != RETURN_OK;
    }

    my ($all) = AAPP::Pickup::read_pickup( $paths->{file}, $paths->{dir} );
    my $fingerprint = record_fingerprint( $paths->{file} );

    my @searches = map { lc } @{ $kw{search} // [] };
    my @filtered;
    foreach my $item ( @{$all} ) {
        if ( defined $kw{category} && $kw{category} ne '' ) {
            next unless defined $item->{category} && lc( $item->{category} ) eq lc( $kw{category} );
        }
        if ( defined $older_than ) {
            next unless AAPP::Pickup::is_older_than( $item->{date}, $older_than );
        }
        my $text = lc( ( $item->{title} // '' ) . "\n" . ( $item->{description} // '' ) );
        next if grep { index( $text, $_ ) < 0 } @searches;
        push @filtered, $item;
    }
    if ( defined $kw{sort} ) {
        @filtered = sort { $a->{date} cmp $b->{date} } @filtered;
    }

    my $total = scalar(@filtered);
    my @shown = ( $cap > 0 && @filtered > $cap ) ? @filtered[ 0 .. $cap - 1 ] : @filtered;
    my @items;
    foreach my $it (@shown) {
        my $idea = AAPP::Runner::Pickup::fields(
            index        => $it->{index},
            date         => $it->{date},
            age          => AAPP::Pickup::calculate_age( $it->{date} ),
            title        => $it->{title},
            file         => $it->{file},
            category     => $it->{category} // '',
            description  => $it->{description},
            file_missing => $it->{file_missing} ? $AAPP::JSON::true : $AAPP::JSON::false,
        );
        push @items, $idea;
    }
    AAPP::HookDispatcher::dispatch_hook( 'post-pickup', '{"command": "pickup", "event": "list", "shown": ' . scalar(@shown) . ', "total": ' . $total . '}' );
    my $data = AAPP::Runner::Pickup::fields( total => 0 + @filtered, shown => 0 + @shown, fingerprint => $fingerprint, items => \@items );
    return AAPP::Runner::Pickup::result( '', $data, items_view( \@items, $total ) );
}

# Usage     : my $sha = record_fingerprint($pickup_file)
# Purpose   : Records pickup.md's blob hash in the checkout's aapp_pickup_fingerprint buffer, which index
#             keys of edit, delete and draft are checked against.
# Returns   : The hash, or '' when the file is missing.
sub record_fingerprint
{
    my ($file) = @_;
    if ( !-f $file ) {
        return '';
    }
    require AAPP::Git;
    require AAPP::Git::Index;
    my ( $h_ok, $sha ) = AAPP::Git::Index::hash_file($file);
    if ( $h_ok != RETURN_OK ) {
        return '';
    }
    my ( $g_ok, $buffer ) = AAPP::Git::git_path('aapp_pickup_fingerprint');
    if ( $g_ok == RETURN_OK && open( my $fh, '>', $buffer ) ) {
        print {$fh} "$sha\n";
        close($fh);
    }
    return $sha;
}

# Usage     : my $lines = items_view(\@items, $total)
# Purpose   : The terminal list: index, title, category, file and age, then the description.
# Returns   : An array ref of lines.
sub items_view
{
    my ( $items, $total ) = @_;
    if ( !@{$items} ) {
        return ['No open pickup ideas found.'];
    }
    my @lines;
    foreach my $it ( @{$items} ) {
        my $age  = $it->{age} ne ''      ? " ($it->{age})"      : '';
        my $cat  = $it->{category} ne '' ? " [$it->{category}]" : '';
        my $file = $it->{file} ne ''     ? " ($it->{file})"     : '';
        push @lines, sprintf( '  %2d. %s%s%s%s', $it->{index}, $it->{title}, $cat, $file, $age ), "      $it->{description}";
    }
    if ( $total > @{$items} ) {
        my $rest = $total - scalar( @{$items} );
        push @lines, "  ... and $rest more ideas (use 'aapp pickup list all' to see all)";
    }
    return \@lines;
}

1;
