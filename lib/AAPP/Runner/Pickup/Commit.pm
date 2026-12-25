package AAPP::Runner::Pickup::Commit;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::HookDispatcher ();
use AAPP::JSON ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::Runner::Pickup ();
use AAPP::State ();
use AAPP::Util ();

# 'commit "<msg>"'
our %SPEC = (
    verb  => 'pickup commit',
    texts => 1,
);

# Usage     : AAPP::Runner::Pickup::Commit->run($msg)
# Purpose   : Checks hand edits of .plans/pickup.md (every line's 4 fields, title length, no duplicate)
#             and commits them with the changed files under .plans/pickup/.
# Returns   : The result: the commit and its paths; a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $msg = $parsed->{texts}[0] =~ s/^\s+|\s+$//gr;
    if ( $msg eq '' ) {
        return AAPP::Runner::refusal("Commit message cannot be empty; see 'aapp help pickup'");
    }
    my $paths;
    ( $rc, $paths ) = AAPP::Runner::Pickup::paths();
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($paths);
    }
    if ( !-f $paths->{file} ) {
        return AAPP::Runner::refusal("File $paths->{file} not found.");
    }

    my $why;
    ( $rc, $why ) = check_lines($paths);
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($why);
    }

    require AAPP::Git::Index;
    my ( $st_ok, $records ) = AAPP::Git::Index::status( { dir => $paths->{plans}, paths => [ 'pickup.md', 'pickup/' ] } );
    if ( $st_ok != RETURN_OK || !@{$records} ) {
        return AAPP::Runner::refusal("Nothing to commit: .plans/pickup.md and .plans/pickup/ have no changes.");
    }
    my @commit_paths = ('pickup.md');
    foreach my $p ( map { $_->{path} } @{$records} ) {
        push @commit_paths, $p unless grep { $_ eq $p } @commit_paths;
    }

    my ( $m_rc, $max ) = AAPP::Config::subject_max_len();
    my $subject = "pickup(commit): $msg";
    if ( $m_rc == RETURN_OK && length($subject) > $max ) {
        return AAPP::Runner::refusal( "Commit subject '$subject' exceeds $max characters (" . length($subject) . ")." );
    }

    if ( AAPP::Runner::Pickup::gate( 'commit', @args ) != RETURN_OK ) {
        return AAPP::Runner::refusal("The pre-pickup hook refused 'pickup commit'.");
    }

    my $sha;
    ( $rc, $sha ) = AAPP::Runner::Pickup::commit( 'commit', $msg, { approved => 1 }, @commit_paths );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($sha);
    }

    AAPP::HookDispatcher::dispatch_hook( 'post-pickup',
        '{"command": "pickup", "event": "commit", "commit": ' . AAPP::JSON::json_str($sha) . ', "message": ' . AAPP::JSON::json_str($msg) . '}' );
    return AAPP::Runner::Pickup::result( "Committed pickup edits ($sha): $msg", AAPP::Runner::Pickup::fields( commit => $sha, paths => \@commit_paths ) );
}

# Usage     : my ($rc, $why) = check_lines($paths)
# Purpose   : Every checkbox line of pickup.md parses into its 4 fields, with a title within
#             aapp.pickupTitleMax that no other line has.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) naming the line.
sub check_lines
{
    my ($paths) = @_;
    my $fh;
    if ( !open( $fh, '<:encoding(UTF-8)', $paths->{file} ) ) {
        return ( RETURN_FAIL, "Cannot read $paths->{file}: $!" );
    }
    my @lines = <$fh>;
    close($fh);
    my %seen;
    my ( $m_rc, $max ) = AAPP::Pickup::pickup_title_max();
    if ( $m_rc != RETURN_OK ) {
        return ( $m_rc, $max );
    }
    foreach my $n ( 1 .. @lines ) {
        my $line = $lines[ $n - 1 ] =~ s/\n\z//r;
        next if $line !~ /^\s*-\s*\[[ xX]\]/;
        my $parsed = AAPP::Pickup::parse_line( $line, $paths->{dir} );
        if ( !$parsed ) {
            return ( RETURN_FAIL, "Line $n in pickup.md is malformed; expected 4 fields: - [ ] <Date> : <Title> : <file> : <description>" );
        }
        if ( length( $parsed->{title} ) > $max ) {
            return ( RETURN_FAIL, "Line $n: title '$parsed->{title}' is " . length( $parsed->{title} ) . " characters; at most $max (aapp.pickupTitleMax)." );
        }
        if ( $seen{ lc( $parsed->{title} ) }++ ) {
            return ( RETURN_FAIL, "Line $n: duplicate title '$parsed->{title}' found in pickup.md." );
        }
    }
    return ( RETURN_OK, '' );
}

1;
