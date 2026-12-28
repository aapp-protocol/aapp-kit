package AAPP::Runner::Companion::Add;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Path     ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Issue             ();
use AAPP::Logger            ();
use AAPP::Paths             ();
use AAPP::Plan              ();
use AAPP::Runner            ();
use AAPP::Runner::Companion ();
use AAPP::State             ();
use AAPP::Util              ();
use AAPP::Git               ();
use AAPP::Git::Config       ();
use AAPP::Git::History      ();
use AAPP::Git::Refs         ();
use AAPP::Git::Remote       ();
use AAPP::Git::Worktree     ();

# 'add <name> ( <path> [ worktree ] | <url> ) [ track ] [ parent <parent-name> ]'
our %SPEC = (
    verb     => 'companion add',
    targets  => [ $AAPP::Runner::Companion::NAME, { name => 'path-or-url', count => 'one', check => sub { return ( $_[0] // '' ) ne '' ? 1 : 0; } } ],
    tokens   => [qw(worktree track)],
    keywords => { parent => 'optional' },
    texts    => 0,
);

# What add says for each topology; a hosted AAPP repository names its branch too.
our %SAID = ( checkout => "Registered '%s' (checkout) at %s.", worktree => "Created worktree for '%s' at %s.", clone => "Cloned '%s' into %s." );

# Usage     : AAPP::Runner::Companion::Add->run( $name, $path_or_url, [ 'worktree' ], [ 'track' ], [ 'parent', $parent_name ] )
# Purpose   : 'aapp companion add': hosts an AAPP repository as a linked worktree under
#             .workspace/companion/<name>; registers any other checkout where it is, or makes a worktree
#             or a clone of it there. All checks come first; a later failure takes every step back.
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
    if ( $existing ne '' && AAPP::Runner::Companion::present($existing) ) {
        return AAPP::Runner::refusal("Companion '$name' is already registered at '$existing'.");
    }
    my $mode = $parsed->{tokens}{worktree} ? 'worktree' : ( $source =~ $AAPP::Runner::Companion::URL_RE || ( $source =~ /\.git$/ && !-d $source ) ) ? 'clone' : 'checkout';
    if ( $mode ne 'clone' && !AAPP::Runner::Companion::is_repository($source) ) {
        return AAPP::Runner::refusal("Path '$source' is not a valid Git repository.");
    }
    my %job = ( name => $name, source => $source, mode => $mode, track => $parsed->{tokens}{track}, parent => $parsed->{keywords}{parent}, here => AAPP::Paths::resolve()->{primary_root} );
    my ( $c_rc, $c_why ) = check( \%job );
    if ( $c_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($c_why);
    }
    if ( $existing ne '' ) {
        my ( $r_rc, $r_why ) = AAPP::Runner::Companion::release($name);
        return AAPP::Runner::refusal($r_why) if $r_rc != RETURN_OK;
    }
    my @undo;
    my ( $m_rc, $m_why ) = make( \%job, \@undo );
    if ( $m_rc != RETURN_OK ) {
        my @undone = map { $_->() } reverse @undo;
        return AAPP::Runner::refusal($m_why);
    }
    my $answer = AAPP::Runner::Companion::observed( 'add', $name, $job{mode}, $job{path} );
    my $said = sprintf( $SAID{ $job{mode} }, $name, $job{path} );
    $said .= "\n   Branch : $job{branch} (from $job{dev})\n   Next   : cd $job{path} && aapp status" if $job{hosted};
    return { rc => $answer, message => $said, data => { name => $name, mode => $job{mode}, path => $job{path} } };
}

# Usage     : my ($rc, $why) = check(\%job)
# Purpose   : Every check of an add, nothing written: settles whether the source is an AAPP repository to
#             host ($job->{hosted}, its repository), and that PROJECT.MD can take a tracked link.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, the refusal).
sub check
{
    my ($job) = @_;
    if ( $job->{mode} ne 'clone' ) {
        my $repository = AAPP::Runner::Companion::repository_of( $job->{source} );
        my $root = $repository->{primary_root};
        if ( -d "$root/.plans" && -d "$root/.agents" ) {
            @{$job}{qw(hosted mode)} = ( $repository, 'worktree' );
            my ( $rc, $why ) = host_check($job);
            return ( $rc, $why ) if $rc != RETURN_OK;
        }
    }
    if ( defined $job->{parent} && !$job->{hosted} ) {
        return ( RETURN_FAIL, "'parent' names this project in an AAPP repository; '$job->{source}' has no .plans and .agents." );
    }
    foreach my $root ( $job->{track} ? ( $job->{here}, $job->{hosted} ? $job->{hosted}{primary_root} : () ) : () ) {
        my ( $rc, $why ) = AAPP::Runner::Companion::links_ready($root);
        return ( $rc, $why ) if $rc != RETURN_OK;
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $why) = host_check(\%job)
# Purpose   : The checks of hosting an AAPP repository: not this one, not hosted here yet, the parent's
#             name free there, a development branch, and a companion/<parent-name> that can follow it.
#             Fills path, parent, branch, dev, ref and, for an existing branch, tip and behind.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, the refusal).
sub host_check
{
    my ($job) = @_;
    my ( $root, $here ) = ( $job->{hosted}{primary_root}, $job->{here} );
    return ( RETURN_FAIL, "'$job->{source}' is this repository." ) if $root eq $here;
    foreach my $other ( AAPP::Runner::Companion::names() ) {
        my $path = AAPP::Runner::Companion::git_config("aapp.companion.$other.path");
        if ( AAPP::Runner::Companion::git_config("aapp.companion.$other.root") eq $root && AAPP::Runner::Companion::present($path) ) {
            return ( RETURN_FAIL, "$root is already hosted here as '$other', at $path." );
        }
    }
    $job->{path} = "$here/$AAPP::Runner::Companion::HOME_DIR/$job->{name}";
    return ( RETURN_FAIL, "Destination '$job->{path}' already exists." ) if -e $job->{path};

    $job->{parent} //= lc( File::Basename::basename($here) ) =~ s/[^a-z0-9_-]+/-/gr;
    if ( !AAPP::Runner::Companion::name_ok( $job->{parent} ) ) {
        return ( RETURN_FAIL, "'$job->{parent}' is no name for this project; give one of a-z, 0-9, '-' and '_' with 'parent <parent-name>'." );
    }
    my ($holder) = grep { $_->{name} eq $job->{parent} && $_->{path} ne $here && AAPP::Runner::Companion::present( $_->{path} ) } AAPP::Runner::Companion::parents_of($root);
    if ($holder) {
        return ( RETURN_FAIL, "$root already knows another project as '$job->{parent}': $holder->{path}.\n   Give this one a name of its own: 'parent <parent-name>'." );
    }

    $job->{dev} = AAPP::Issue::issue_dev_branch($root);
    $job->{ref} = AAPP::State::branch_ref( $job->{dev}, $root );
    return ( RETURN_FAIL, "$root has no development branch (aapp.devBranch, its remote's HEAD, main or master)." ) if !defined $job->{ref};
    $job->{branch} = $AAPP::Runner::Companion::BRANCH_PREFIX . $job->{parent};
    my %git = ( dir => $root );
    if ( ( AAPP::Git::Refs::ref_exists( "refs/heads/$job->{branch}", \%git ) )[1] ) {
        ( undef, $job->{tip} ) = AAPP::Git::Refs::rev( "refs/heads/$job->{branch}", \%git );
        $job->{behind} = ( AAPP::Git::History::is_ancestor( $job->{branch}, $job->{ref}, \%git ) )[1];
        if ( !$job->{behind} && !( AAPP::Git::History::is_ancestor( $job->{ref}, $job->{branch}, \%git ) )[1] ) {
            return ( RETURN_FAIL, "Branch $job->{branch} in $root has diverged from $job->{dev}.\n   Land its work there, or delete it, then add the companion again." );
        }
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $why) = make(\%job, \@undo)
# Purpose   : The add itself: the folder, the settings on both sides, the tracked names. Each step done
#             leaves its way back in @undo.
# Returns   : (RETURN_OK, '') with $job->{path} set, or (RETURN_FAIL, message).
sub make
{
    my ( $job, $undo ) = @_;
    my $name = $job->{name};
    my ( $p_rc, $p_why ) = $job->{hosted} ? host( $job, $undo ) : place( $job, $undo );
    return ( $p_rc, $p_why ) if $p_rc != RETURN_OK;

    push @{$undo}, sub { AAPP::Runner::Companion::unregister( $name, $job->{path} ) };
    my @settings = ( [ path => $job->{path} ], [ mode => $job->{mode} ], $job->{hosted} ? [ root => $job->{hosted}{primary_root} ] : () );
    foreach my $said ( ( map { [ AAPP::Config::set( "aapp.companion.$name.$_->[0]", $_->[1] ) ] } @settings ), [ AAPP::Config::add( 'aapp.allowPath', $job->{path} ) ] ) {
        return ( RETURN_FAIL, $said->[1] ) if $said->[0] != RETURN_OK;
    }
    if ( $job->{hosted} ) {
        my ( $key, %git ) = ( "aapp.companionParent.$job->{parent}.path", dir => $job->{hosted}{primary_root} );
        push @{$undo}, sub { AAPP::Git::Config::config_unset( $key, \%git ) };
        my ($rc) = AAPP::Git::Config::config_set( $key, $job->{here}, \%git );
        return ( RETURN_FAIL, "Cannot write $key in $git{dir}." ) if $rc != RETURN_OK;
    }
    foreach my $link ( $job->{track} ? ( [ $job->{here}, 'companion', $name ], $job->{hosted} ? [ $job->{hosted}{primary_root}, 'parent', $job->{parent} ] : () ) : () ) {
        my $had = grep { $_ eq $link->[2] } AAPP::Runner::Companion::links( @{$link}[ 0, 1 ] );
        my ( $rc, $why ) = AAPP::Runner::Companion::link_set( @{$link}, 1 );
        return ( $rc, $why ) if $rc != RETURN_OK;
        push @{$undo}, sub { AAPP::Runner::Companion::link_set( @{$link}, 0 ) } if !$had;
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $why) = host(\%job, \@undo)
# Purpose   : The linked worktree of an AAPP repository, on companion/<parent-name>: made from its
#             development branch, or brought up to it; then its kit linked in.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub host
{
    my ( $job, $undo ) = @_;
    my ( $path, $branch, %git ) = ( @{$job}{qw(path branch)}, dir => $job->{hosted}{primary_root} );
    File::Path::make_path( File::Basename::dirname($path) );
    my %base;
    if ( !defined $job->{tip} ) {
        %base = ( base => $job->{ref} );
    } elsif ( $job->{behind} ) {
        my ( undef, $to ) = AAPP::Git::Refs::rev( $job->{ref}, \%git );
        my ($moved) = AAPP::Git::Refs::update_ref( "refs/heads/$branch", $to, { %git, old => $job->{tip} } );
        return ( RETURN_FAIL, "Cannot bring $branch up to $job->{dev}: " . AAPP::Git::last_error() ) if $moved != RETURN_OK;
        push @{$undo}, sub { AAPP::Git::Refs::update_ref( "refs/heads/$branch", $job->{tip}, \%git ) };
    }
    if ( ( AAPP::Git::Worktree::worktree_add( $path, $branch, { %git, %base } ) )[0] != RETURN_OK ) {
        return ( RETURN_FAIL, "Cannot create a worktree of '$job->{source}' at '$path': " . AAPP::Git::last_error() );
    }
    push @{$undo}, sub { AAPP::Git::Refs::branch_delete( $branch, \%git ) } if %base;
    push @{$undo}, sub { AAPP::Git::Worktree::worktree_remove( $path, { %git, force => 1 } ) };
    return AAPP::Plan::link_kit( $path, 'Companion', $branch, $job->{hosted} );
}

# Usage     : my ($rc, $why) = place(\%job, \@undo)
# Purpose   : Where a companion without the kit lives: a checkout where it is; a worktree of the source,
#             or a clone of it, made under .workspace/companion/<name>.
# Returns   : (RETURN_OK, '') with $job->{path} set, or (RETURN_FAIL, the refusal).
sub place
{
    my ( $job, $undo ) = @_;
    my ( $name, $source, $mode ) = @{$job}{qw(name source mode)};
    if ( $mode eq 'checkout' ) {
        $job->{path} = AAPP::Paths::abs_path($source);
        return ( RETURN_OK, '' );
    }
    my $path = $job->{path} = AAPP::Paths::abs_path("$AAPP::Runner::Companion::HOME_DIR/$name");
    return ( RETURN_FAIL, "Destination '$path' already exists." ) if -d $path;
    File::Path::make_path($AAPP::Runner::Companion::HOME_DIR);
    if ( $mode eq 'worktree' ) {
        my $from = AAPP::Paths::abs_path($source);
        if ( ( AAPP::Git::Worktree::worktree_add( $path, 'HEAD', { dir => $from } ) )[0] != RETURN_OK
            && ( AAPP::Git::Worktree::worktree_add( $path, undef, { dir => $from } ) )[0] != RETURN_OK )
        {
            return ( RETURN_FAIL, "Cannot create a worktree of '$source' at '$path'." );
        }
        push @{$undo}, sub { AAPP::Git::Worktree::worktree_remove( $path, { dir => $from, force => 1 } ) };
        return ( RETURN_OK, '' );
    }
    if ( ( AAPP::Git::Remote::clone( $source, $path ) )[0] != RETURN_OK ) {
        return ( RETURN_FAIL, "Cannot clone '$source' into '$path': " . AAPP::Git::last_error() );
    }
    push @{$undo}, sub { File::Path::remove_tree($path) };
    return ( RETURN_OK, '' );
}

1;
