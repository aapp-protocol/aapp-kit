package AAPP::Runner::Companion::Remove;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Constants qw(RETURN_OK);
use AAPP::Runner            ();
use AAPP::Runner::Companion ();
use AAPP::Util              ();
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
    if ( $mode eq 'checkout' ) {
        AAPP::Runner::Companion::unregister( $name, $path );
        my $answer = AAPP::Runner::Companion::observed( 'remove', $name, $mode, $path );
        return removed( $answer, "🔓 [Companion] Unregistered '$name' (checkout preserved at $path).", $name, $mode, $path, 1 );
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
    my $answer = AAPP::Runner::Companion::observed( 'remove', $name, $mode, $path, $m );
    return removed( $answer, "🗑️  [Companion] Removed companion '$name' ($mode at $path).", $name, $mode, $path, 0 );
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
