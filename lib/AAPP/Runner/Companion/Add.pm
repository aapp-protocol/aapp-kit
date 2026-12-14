package AAPP::Runner::Companion::Add;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Logger            ();
use AAPP::Paths             ();
use AAPP::Runner            ();
use AAPP::Runner::Companion ();
use AAPP::Util              ();
use AAPP::Git               ();
use AAPP::Git::Remote       ();
use AAPP::Git::Worktree     ();

# 'add <name> ( <path> [ worktree ] | <url> )'
our %SPEC = (
    verb    => 'companion add',
    targets => [ $AAPP::Runner::Companion::NAME, { name => 'path-or-url', count => 'one', check => sub { return ( $_[0] // '' ) ne '' ? 1 : 0; } } ],
    tokens  => ['worktree'],
    texts   => 0,
);

# What add says for each topology.
our %SAID = ( checkout => "🔗 [Companion] Registered '%s' (checkout) at %s.", worktree => "🌳 [Companion] Created worktree for '%s' at %s.", clone => "📦 [Companion] Cloned '%s' into %s." );

# Usage     : AAPP::Runner::Companion::Add->run( $name, $path_or_url, [ 'worktree' ] )
# Purpose   : 'aapp companion add': registers an existing checkout where it is, makes a worktree of a
#             non-AAPP repository, or clones a URL, under .workspace/companion/<name>; records path and
#             mode and allows the path.
# Returns   : The result: name, mode, path; a refusal.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $name, $source ) = @{ $parsed->{targets} };
    my $existing = AAPP::Runner::Companion::git_config("aapp.companion.$name.path");
    return AAPP::Runner::refusal("Companion '$name' is already registered at '$existing'.") if $existing ne '';
    my $mode = $parsed->{tokens}{worktree} ? 'worktree' : ( $source =~ $AAPP::Runner::Companion::URL_RE || ( $source =~ /\.git$/ && !-d $source ) ) ? 'clone' : 'checkout';
    if ( $mode ne 'clone' && !AAPP::Runner::Companion::is_repository($source) ) {
        return AAPP::Runner::refusal("Path '$source' is not a valid Git repository.");
    }
    my ( $p_rc, $path ) = place( $name, $source, $mode );
    if ( $p_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($path);
    }
    foreach my $said ( [ AAPP::Config::set( "aapp.companion.$name.path", $path ) ], [ AAPP::Config::set( "aapp.companion.$name.mode", $mode ) ], [ AAPP::Config::add( 'aapp.allowPath', $path ) ] ) {
        AAPP::Logger::print_msg( @{$said}, 1 ) if $said->[0] != RETURN_OK;
    }
    my $answer = AAPP::Runner::Companion::observed( 'add', $name, $mode, $path );
    return { rc => $answer, message => sprintf( $SAID{$mode}, $name, $path ), data => { name => $name, mode => $mode, path => $path } };
}

# Usage     : my ($rc, $path_or_refusal) = place($name, $source, $mode)
# Purpose   : Where the companion lives: a checkout where it is; a worktree of the source, or a clone of
#             it, made under .workspace/companion/<name>. An AAPP source is refused as a worktree.
# Returns   : (RETURN_OK, the absolute path), or (RETURN_FAIL, the refusal).
sub place
{
    my ( $name, $source, $mode ) = @_;
    if ( $mode eq 'checkout' ) {
        return ( RETURN_OK, AAPP::Paths::abs_path($source) );
    }
    my $path = AAPP::Paths::abs_path("$AAPP::Runner::Companion::HOME_DIR/$name");
    if ( $mode eq 'worktree' ) {
        my $from = AAPP::Paths::abs_path($source);
        if ( -f "$from/aapp" || -d "$from/.agents" || -d "$from/.plans" ) {
            return ( RETURN_FAIL,
                "$source uses AAPP. Raw worktrees lack linked kit hooks. Start the plan in $source ('aapp start <id>') and register its worktree here: 'aapp companion add $name <path-to-worktree>'." );
        }
        return ( RETURN_FAIL, "Destination '$path' already exists." ) if -d $path;
        File::Path::make_path($AAPP::Runner::Companion::HOME_DIR);
        if ( ( AAPP::Git::Worktree::worktree_add( $path, 'HEAD', { dir => $from } ) )[0] != RETURN_OK
            && ( AAPP::Git::Worktree::worktree_add( $path, undef, { dir => $from } ) )[0] != RETURN_OK )
        {
            return ( RETURN_FAIL, "Cannot create a worktree of '$source' at '$path'." );
        }
        return ( RETURN_OK, $path );
    }
    return ( RETURN_FAIL, "Destination '$path' already exists." ) if -d $path;
    File::Path::make_path($AAPP::Runner::Companion::HOME_DIR);
    if ( ( AAPP::Git::Remote::clone( $source, $path ) )[0] != RETURN_OK ) {
        return ( RETURN_FAIL, "Cannot clone '$source' into '$path': " . AAPP::Git::last_error() );
    }
    return ( RETURN_OK, $path );
}

1;
