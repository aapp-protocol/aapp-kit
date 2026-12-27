package AAPP::Git::Config;

use strict;
use warnings;
use utf8;
use 5.026;

use Exporter qw(import);
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Git ();

# git configuration: the one 'git config --list -z' per directory, cached, and the writes that keep the
# cache in step. AAPP::Config applies the kit's defaults and rules over it. Contract: lib/docs/core/git.md.

our @EXPORT_OK = qw(config_list config_get config_all config_set config_unset);

my %list_of;

# Usage     : my $key = norm_key('aapp.devBranch')
# Purpose   : A key as git lists it: section and name in lower case, a subsection as written.
# Returns   : The key.
sub norm_key
{
    my ($key) = @_;
    if ( $key =~ /\A([^.]+)\.(.+)\.([^.]+)\z/ ) {
        return lc($1) . ".$2." . lc($3);
    }
    return lc($key);
}

# Usage     : my $list = load($opt)
# Purpose   : The configuration seen from a call's directory, read once per directory; 'scope' (worktree,
#             local, global, system) reads that file alone, cached apart.
# Returns   : Hash ref { order => [keys in git's order], values => { key => [values] } }, or undef when git
#             cannot list it.
sub load
{
    my ($opt) = @_;
    my $dir   = AAPP::Git::dir_key($opt);
    my $scope = $opt->{scope} // '';
    my $key   = "$dir\0$scope";
    return $list_of{$key} if $list_of{$key};
    my ( $code, $out ) = AAPP::Git::run_git( { dir => $dir }, 'config', ( $scope ne '' ? "--$scope" : () ), '--list', '-z' );
    if ( $code != 0 ) {
        return;
    }
    my %list = ( order => [], values => {} );
    foreach my $entry ( split( /\0/, $out ) ) {
        my ( $key, $value ) = split( /\n/, $entry, 2 );
        next if !defined $key || $key eq '';
        push @{ $list{order} }, $key if !$list{values}{$key};
        push @{ $list{values}{$key} }, $value // '';
    }
    $list_of{$key} = \%list;
    return $list_of{$key};
}

# Usage     : AAPP::Git::Config::forget()   (through AAPP::Git::forget)
# Purpose   : Drops the cached configuration lists.
# Returns   : 1
sub forget
{
    %list_of = ();
    return 1;
}

# Usage     : my ($rc, $pairs) = config_list(\%opt)
# Purpose   : Every setting seen from the directory, in git's order.
# Returns   : ($rc, array ref of [key, value] pairs); RETURN_FAIL and [] when git cannot list them.
sub config_list
{
    AAPP::Git::list_only();
    my ($opt) = @_;
    my $list = load($opt) or return ( RETURN_FAIL, [] );
    return ( RETURN_OK, [ map { my $k = $_; map { [ $k, $_ ] } @{ $list->{values}{$k} } } @{ $list->{order} } ] );
}

# Usage     : my ($rc, $value) = config_get('aapp.devBranch', \%opt)
# Purpose   : A setting's value (the last one when it has several). 'fresh' reads the list again first,
#             for a value another process may have moved (a counter, read under its lock).
# Returns   : ($rc, string); '' for a key not set, with RETURN_OK.
sub config_get
{
    AAPP::Git::list_only();
    my ( $key, $opt ) = @_;
    delete $list_of{ AAPP::Git::dir_key($opt) . "\0" . ( $opt->{scope} // '' ) } if $opt->{fresh};
    my $list = load($opt) or return ( RETURN_FAIL, '' );
    my $values = $list->{values}{ norm_key($key) };
    return ( RETURN_OK, $values ? $values->[-1] : '' );
}

# Usage     : my ($rc, $values) = config_all('remote.origin.fetch', \%opt)
# Purpose   : Every value of a multi-valued setting, in order.
# Returns   : ($rc, array ref); [] for a key not set, with RETURN_OK.
sub config_all
{
    AAPP::Git::list_only();
    my ( $key, $opt ) = @_;
    my $list = load($opt) or return ( RETURN_FAIL, [] );
    return ( RETURN_OK, [ @{ $list->{values}{ norm_key($key) } // [] } ] );
}

# Usage     : my ($rc, $origin) = config_origin('commit.gpgsign', \%opt)
# Purpose   : A setting's effective value with the level and file that set it (git config --show-scope
#             --show-origin --get), a -c value of the running process included.
# Returns   : ($rc, { value, scope, file }); empty strings for a key not set, with RETURN_OK.
sub config_origin
{
    AAPP::Git::list_only();
    my ( $key, $opt ) = @_;
    my ( $code, $out ) = AAPP::Git::run_git( { dir => AAPP::Git::dir_key($opt) }, 'config', '--show-scope', '--show-origin', '--get', $key );
    # Exit 1: the key is not set.
    if ( $code == 1 ) {
        return ( RETURN_OK, { value => '', scope => '', file => '' } );
    }
    if ( $code != 0 ) {
        return ( RETURN_FAIL, { value => '', scope => '', file => '' } );
    }
    my ( $scope, $origin, $value ) = split( /\t/, $out =~ s/\n\z//r, 3 );
    return ( RETURN_OK, { value => $value // '', scope => $scope // '', file => ( $origin // '' ) =~ s/\Afile://r } );
}

# Usage     : my ($rc) = config_set('aapp.devBranch', 'develop', { add => 1, dir => $wt })
# Purpose   : Writes a setting to the repository's configuration ('add' adds one more value); a list
#             the cached lists are dropped, so the next read sees the write.
# Returns   : ($rc, '').
sub config_set
{
    AAPP::Git::list_only();
    my ( $key, $value, $opt ) = @_;
    my $dir = AAPP::Git::dir_key($opt);
    my ($code) = AAPP::Git::run_git( { dir => $dir }, 'config', ( $opt->{add} ? '--add' : () ), $key, $value );
    if ( $code != 0 ) {
        return ( RETURN_FAIL, '' );
    }
    %list_of = ();
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc) = config_unset('aapp.devBranch', \%opt)
# Purpose   : Removes every value of a setting from the repository's configuration; a key not set is no
#             failure. The cached lists are dropped, so the next read sees the write.
# Returns   : ($rc, '').
sub config_unset
{
    AAPP::Git::list_only();
    my ( $key, $opt ) = @_;
    my $dir = AAPP::Git::dir_key($opt);
    my ($code) = AAPP::Git::run_git( { dir => $dir }, 'config', '--unset-all', $key );
    # Exit 5: the key was not set.
    if ( $code != 0 && $code != 5 ) {
        return ( RETURN_FAIL, '' );
    }
    %list_of = ();
    return ( RETURN_OK, '' );
}

1;
