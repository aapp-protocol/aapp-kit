package AAPP::Runner::Companion::Remove;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL);
use AAPP::Logger            ();
use AAPP::Paths             ();
use AAPP::Runner            ();
use AAPP::Runner::Companion ();
use AAPP::Util              ();
use AAPP::Git::History      ();
use AAPP::Git::Refs         ();
use AAPP::Git::Worktree     ();

# 'remove <name> [ force ]'
our %SPEC = (
    verb    => 'companion remove',
    targets => [$AAPP::Runner::Companion::NAME],
    tokens  => ['force'],
    texts   => 0,
);

# Usage     : AAPP::Runner::Companion::Remove->run( $name, [ 'force' ] )
# Purpose   : 'aapp companion remove': unregisters a companion: a checkout is kept on disk; a worktree or
#             clone is removed, unless it holds uncommitted changes or unpushed commits and force is not
#             given.
# Returns   : The result: name, mode, path, kept (the folder stays); a refusal.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ($name) = @{ $parsed->{targets} };
    my $path = AAPP::Runner::Companion::git_config("aapp.companion.$name.path");
    my $mode = AAPP::Runner::Companion::git_config("aapp.companion.$name.mode") || 'checkout';
    return AAPP::Runner::refusal("Companion '$name' not found.") if $path eq '';
    my $root = AAPP::Runner::Companion::git_config("aapp.companion.$name.root");
    my ( $l_rc, @links ) = tracked( $name, $root );
    if ( $l_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $links[0] );
    }
    if ( $root ne '' && -d $root ) {
        return remove_hosted( { name => $name, path => $path, mode => $mode, root => $root, force => $parsed->{tokens}{force}, links => \@links } );
    }
    if ( $mode eq 'checkout' ) {
        AAPP::Runner::Companion::unregister( $name, $path );
        untrack(@links);
        my $answer = AAPP::Runner::Companion::observed( 'remove', $name, $mode, $path );
        return removed( $answer, "Unregistered '$name' (checkout preserved at $path).", $name, $mode, $path, 1 );
    }
    if ( $root ne '' && -d $path && !$parsed->{tokens}{force} ) {
        return AAPP::Runner::refusal("'$name' is a worktree of $root, which is gone, so its work cannot be checked. Use 'aapp companion remove $name force' to delete $path anyway.");
    }
    my $m = { dirty => 0, ahead => 0, behind => 0 };
    if ( -d $path ) {
        $m = AAPP::Runner::Companion::metrics($path);
        $m->{ahead} = AAPP::Runner::Companion::commit_count( $path, 'HEAD' ) if !$m->{upstream};
    }
    if ( !$parsed->{tokens}{force} && ( $m->{dirty} > 0 || $m->{ahead} > 0 ) ) {
        return AAPP::Runner::refusal("'$name' has uncommitted changes ($m->{dirty}) or unpushed commits ($m->{ahead}). Use 'aapp companion remove $name force' to remove anyway.");
    }
    if ( -d $path ) {
        if ( $mode ne 'worktree' || ( AAPP::Git::Worktree::worktree_remove( $path, { force => 1, dir => $path } ) )[0] != RETURN_OK ) {
            File::Path::remove_tree($path);
        }
    }
    AAPP::Runner::Companion::unregister( $name, $path );
    untrack(@links);
    my $answer = AAPP::Runner::Companion::observed( 'remove', $name, $mode, $path, $m );
    return removed( $answer, "Removed companion '$name' ($mode at $path).", $name, $mode, $path, 0 );
}

# Usage     : return remove_hosted({ name, path, mode, root, force, links })
# Purpose   : Takes a hosted AAPP companion down: refused with uncommitted files, or commits its
#             development branch does not hold, unless forced. The worktree and both sides' settings go;
#             its branch goes when nothing on it is unlanded, else it stays and is named.
# Returns   : The result, as removed gives it; a refusal.
sub remove_hosted
{
    my ($c) = @_;
    my ( $name, $path, $root ) = @{$c}{qw(name path root)};
    my %git     = ( dir => $root );
    my $landing = AAPP::Runner::Companion::landing_ref($name);
    my @branches = grep { ( AAPP::Git::Refs::ref_exists( "refs/heads/$_", \%git ) )[1] } map { $AAPP::Runner::Companion::BRANCH_PREFIX . $_ } AAPP::Runner::Companion::known_as($name);
    my $m = { dirty => 0, ahead => 0, behind => 0 };
    if ( AAPP::Runner::Companion::present($path) ) {
        $m = AAPP::Runner::Companion::metrics( $path, $landing );
        $m->{ahead} = AAPP::Runner::Companion::commit_count( $path, 'HEAD' ) if !defined $landing;
    }
    if ( !$c->{force} && ( $m->{dirty} > 0 || $m->{ahead} > 0 ) ) {
        return AAPP::Runner::refusal( "'$name' has uncommitted changes ($m->{dirty}) or commits its development branch does not hold ($m->{ahead}). Use 'aapp companion remove $name force' to remove anyway." );
    }
    my ( $rc, $why ) = AAPP::Runner::Companion::release($name);
    return AAPP::Runner::refusal($why) if $rc != RETURN_OK;
    my @lines = ("Removed companion '$name' ($c->{mode} at $path).");
    foreach my $branch (@branches) {
        my ( $held, $n ) = defined $landing ? AAPP::Git::History::count( "$landing..$branch", \%git ) : ( RETURN_FAIL, 0 );
        if ( $held == RETURN_OK && $n == 0 && ( AAPP::Git::Refs::branch_delete( $branch, \%git ) )[0] == RETURN_OK ) {
            next;
        }
        push @lines, "   Kept   : branch $branch in $root" . ( $n ? " ($n commit(s) not landed)" : '' );
    }
    untrack( @{ $c->{links} } );
    my $answer = AAPP::Runner::Companion::observed( 'remove', $name, $c->{mode}, $path, $m );
    return removed( $answer, join( "\n", @lines ), $name, $c->{mode}, $path, 0 );
}

# Usage     : my ($rc, @links) = tracked($name, $companion_root)
# Purpose   : The lines of PROJECT.MD that name this link, here and in a hosted companion, each file
#             checked to be free of uncommitted edits.
# Returns   : (RETURN_OK, [ primary root, kind, name ], …), or (RETURN_FAIL, message).
sub tracked
{
    my ( $name, $root ) = @_;
    my @links = ( [ AAPP::Paths::resolve()->{primary_root}, 'companion', $name ], map { [ $root, 'parent', $_ ] } AAPP::Runner::Companion::known_as($name) );
    my @tracked;
    foreach my $link (@links) {
        next if !grep { $_ eq $link->[2] } AAPP::Runner::Companion::links( @{$link}[ 0, 1 ] );
        my ( $rc, $why ) = AAPP::Runner::Companion::links_ready( $link->[0] );
        return ( $rc, $why ) if $rc != RETURN_OK;
        push @tracked, $link;
    }
    return ( RETURN_OK, @tracked );
}

# Usage     : untrack(@links)
# Purpose   : Removes the lines tracked found; the companion is gone by then, so a failure only warns.
# Returns   : 1
sub untrack
{
    my (@links) = @_;
    foreach my $link (@links) {
        my ( $rc, $why ) = AAPP::Runner::Companion::link_set( @{$link}, 0 );
        AAPP::Logger::print_msg( RETURN_WARN, $why, 1 ) if $rc != RETURN_OK;
    }
    return 1;
}

# Usage     : return removed($rc, $message, $name, $mode, $path, $kept)
# Purpose   : The result of a removal (RETURN_WARN when its hook failed).
# Returns   : The result: name, mode, path, kept.
sub removed
{
    my ( $rc, $message, $name, $mode, $path, $kept ) = @_;
    return { rc => $rc, message => $message, data => { name => $name, mode => $mode, path => $path, kept => $kept } };
}

1;
