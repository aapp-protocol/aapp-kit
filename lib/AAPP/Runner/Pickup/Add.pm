package AAPP::Runner::Pickup::Add;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Path ();

use AAPP::Constants qw(RETURN_OK RETURN_FAIL PICKUP_DATE_REGEX);
use AAPP::HookDispatcher ();
use AAPP::JSON ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::Runner::Pickup ();
use AAPP::Util ();

# The two forms: an idea from the command line, or ideas from JSON on stdin.
our %SPEC = (
    verb     => 'pickup add',
    keywords => { file => 'optional' },
    texts    => 2,
);
our %SPEC_STDIN = (
    verb   => 'pickup add',
    tokens => ['stdin'],
    texts  => 0,
);

# Usage     : AAPP::Runner::Pickup::Add->run(@args)
# Purpose   : Adds one idea from 'add [ file <path> ] "<title>" "<description>"', or one or several from
#             strict JSON on stdin ('add stdin'), and commits them.
# Returns   : The result: the commit and the ideas added; a refusal on validation or hook refusal.
sub run
{
    my ( $class, @args ) = @_;
    my $stdin = @args && $args[0] eq 'stdin';
    my ( $rc, $parsed ) = AAPP::Util::args_read( $stdin ? \%SPEC_STDIN : \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $paths;
    ( $rc, $paths ) = AAPP::Runner::Pickup::paths();
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($paths);
    }
    File::Path::make_path( $paths->{dir} ) unless -d $paths->{dir};

    my ($existing) = AAPP::Pickup::read_pickup( $paths->{file}, $paths->{dir} );
    my %seen_titles = map { lc( $_->{title} ) => 1 } @{$existing};

    my $ideas;
    if ($stdin) {
        ( $rc, $ideas ) = stdin_ideas();
    } else {
        $ideas = [ { title => $parsed->{texts}[0], file => $parsed->{keywords}{file} // '', description => $parsed->{texts}[1] } ];
    }
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($ideas);
    }
    foreach my $idea ( @{$ideas} ) {
        my ( $v_rc, $why ) = validate_idea( $idea, \%seen_titles );
        if ( $v_rc != RETURN_OK ) {
            return AAPP::Runner::refusal($why);
        }
    }

    if ( AAPP::Runner::Pickup::gate( 'add', @args ) != RETURN_OK ) {
        return AAPP::Runner::refusal("The pre-pickup hook refused 'pickup add'.");
    }

    my @lines;
    foreach my $idea ( @{$ideas} ) {
        my ( $w_rc, $why ) = place_idea( $idea, $paths->{dir} );
        if ( $w_rc != RETURN_OK ) {
            return AAPP::Runner::refusal($why);
        }
        push @lines, AAPP::Pickup::format_line( $idea->{date}, $idea->{title}, $idea->{file}, $idea->{description}, 0 );
    }

    my $pfh;
    if ( !open( $pfh, '>>:encoding(UTF-8)', $paths->{file} ) ) {
        return AAPP::Runner::refusal("Could not append to $paths->{file}: $!");
    }
    print {$pfh} map { "$_\n" } @lines;
    close($pfh);

    my $text = @{$ideas} == 1 ? $ideas->[0]{title} : scalar( @{$ideas} ) . ' ideas';
    my $sha;
    ( $rc, $sha ) = AAPP::Runner::Pickup::commit( 'add', $text, 'pickup.md' );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($sha);
    }

    my @added = map { AAPP::Runner::Pickup::idea_data($_) } @{$ideas};
    foreach my $idea (@added) {
        AAPP::HookDispatcher::dispatch_hook( 'post-pickup',
            '{"command": "pickup", "event": "add", "commit": ' . AAPP::JSON::json_str($sha) . ', "idea": ' . AAPP::JSON::encode($idea) . '}' );
    }
    my $message = @added == 1 ? "Added pickup idea: $added[0]{title}" : 'Added ' . scalar(@added) . ' pickup ideas: ' . join( ', ', map { $_->{title} } @added );
    return AAPP::Runner::Pickup::result( $message, AAPP::Runner::Pickup::fields( commit => $sha, ideas => \@added ) );
}

# Usage     : my ($rc, $ideas) = stdin_ideas()
# Purpose   : Reads one idea object, or a list of them, as strict JSON from stdin.
# Returns   : (RETURN_OK, \@ideas), or (RETURN_FAIL, $message).
sub stdin_ideas
{
    my $input = do { local $/; <STDIN> };
    if ( !defined $input || $input =~ /^\s*$/ ) {
        return ( RETURN_FAIL, "No JSON input received on stdin." );
    }
    my ( $j_rc, $decoded ) = AAPP::JSON::decode($input);
    if ( $j_rc != RETURN_OK || !$decoded ) {
        return ( RETURN_FAIL, "Invalid JSON input on stdin: strictly JSON format required." );
    }
    my @ideas = ref($decoded) eq 'ARRAY' ? @{$decoded} : ($decoded);
    if ( grep { ref($_) ne 'HASH' } @ideas ) {
        return ( RETURN_FAIL, "JSON input must be an object or array of objects." );
    }
    return ( RETURN_OK, \@ideas );
}

# Usage     : my ($rc, $why) = validate_idea($idea, \%seen_titles)
# Purpose   : Checks and trims an idea's fields: a title without colons within aapp.pickupTitleMax and not
#             taken, a one-line description, a file inside .plans/pickup/, a date YYYY-MM-DD.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub validate_idea
{
    my ( $idea, $seen ) = @_;

    my $title = $idea->{title};
    if ( !defined $title || $title =~ /^\s*$/ ) {
        return ( RETURN_FAIL, "Idea title is required." );
    }
    $title =~ s/^\s+|\s+$//g;
    $idea->{title} = $title;
    if ( $title =~ /:/ ) {
        return ( RETURN_FAIL, "Title '$title' cannot contain colons." );
    }
    my ( $m_rc, $max_len ) = AAPP::Pickup::pickup_title_max();
    if ( $m_rc != RETURN_OK ) {
        return ( $m_rc, $max_len );
    }
    if ( length($title) > $max_len ) {
        return ( RETURN_FAIL, "Title '$title' is " . length($title) . " characters; at most $max_len (aapp.pickupTitleMax)." );
    }
    if ( $seen->{ lc($title) } ) {
        return ( RETURN_FAIL, "An idea with title '$title' already exists in pickup.md." );
    }
    $seen->{ lc($title) } = 1;

    my $desc = $idea->{description};
    if ( !defined $desc || $desc =~ /^\s*$/ ) {
        return ( RETURN_FAIL, "Idea description is required." );
    }
    $desc =~ s/^\s+|\s+$//g;
    if ( $desc =~ /\n/ ) {
        return ( RETURN_FAIL, "Idea description must be a single line without newlines." );
    }
    $idea->{description} = $desc;

    my $file = $idea->{file} // '';
    $file =~ s/^\s+|\s+$//g;
    $idea->{file} = $file;
    if ( $file ne '' && !AAPP::Pickup::validate_file_path($file) ) {
        return ( RETURN_FAIL, "Invalid file path '$file': traversal (.. or leading /) is prohibited." );
    }

    if ( defined $idea->{date} && $idea->{date} !~ PICKUP_DATE_REGEX ) {
        return ( RETURN_FAIL, "Invalid date format '$idea->{date}'; expected YYYY-MM-DD." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $why) = place_idea($idea, $pickup_dir)
# Purpose   : Settles an idea's date and file: a category puts the file under sort/<category>/; content
#             given is written to the file; a sort/<category>/ folder named is created.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) when the file cannot be written.
sub place_idea
{
    my ( $idea, $pickup_dir ) = @_;
    $idea->{date} //= AAPP::Pickup::today_utc();
    my $file = $idea->{file} // '';
    my $cat  = $idea->{category} // '';
    if ( $cat ne '' && $file ne '' && $file !~ m{^sort/} ) {
        $file = "sort/$cat/$file";
    }
    $idea->{file} = $file;
    if ( defined $idea->{content} && $file ne '' ) {
        my $target = "$pickup_dir/$file";
        my $parent = File::Basename::dirname($target);
        File::Path::make_path($parent) unless -d $parent;
        my $cfh;
        if ( !open( $cfh, '>:encoding(UTF-8)', $target ) ) {
            return ( RETURN_FAIL, "Could not write detail file '$target': $!" );
        }
        print {$cfh} $idea->{content};
        close($cfh);
    } elsif ( $file =~ m{^sort/([^/]+)/} ) {
        File::Path::make_path("$pickup_dir/sort/$1");
    }
    return ( RETURN_OK, '' );
}

1;
