package AAPP::Runner::Companion;

use strict;
use warnings;
use utf8;
use 5.026;

use POSIX ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL);
use AAPP::Doc    ();
use AAPP::Issue  ();
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::State  ();
use AAPP::Git           ();
use AAPP::Git::Config   ();
use AAPP::Git::Refs     ();
use AAPP::Git::History  ();
use AAPP::Git::Index    ();
use AAPP::Git::Worktree ();

# The words of 'aapp companion'.
our @WORDS = qw(add list status push remove);

# A companion's name.
our $NAME_RE = qr/^[a-z0-9_-]+$/;

# A source that is cloned rather than registered.
our $URL_RE = qr{^(?:https?://|git@|ssh://)};

# Where worktree and clone companions go, below the current folder.
our $HOME_DIR = '.workspace/companion';

# The branch a hosted companion's worktree is on: this and the parent's name.
our $BRANCH_PREFIX = 'companion/';

# The section of .agents/PROJECT.MD that names linked repositories, and its line for each side.
our $LINKS_HEADING = '## Companions';
our %LINK_LABEL = ( companion => 'Companion', parent => 'Companion Parent' );

# The <name> target of every companion word: a lowercase word of letters, digits, '-' and '_'.
our $NAME = { name => 'name', count => 'one', check => \&name_ok };

# Usage     : AAPP::Runner::Companion->run( ( add | list | status | push | remove ) …)
# Purpose   : The companion noun: reads its first parameter and runs AAPP::Runner::Companion::<Word>; a
#             bare noun answers the advisory. Companions come in three topologies (checkout, worktree,
#             clone), each allowed to the write guard.
# Returns   : The word's result; a refusal for an unknown word.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::delegate( 'AAPP::Runner::Companion', 'companion word', \@WORDS, @args );
}

# Usage     : if ( name_ok($name) ) { ... }
# Purpose   : The check of a <name>: $NAME_RE.
# Returns   : 1 or 0.
sub name_ok { my ($given) = @_; return ( $given // '' ) =~ $NAME_RE ? 1 : 0; }

# Usage     : my @names = names()
# Purpose   : The registered companions, from aapp.companion.<name>.path.
# Returns   : The names, sorted.
sub names
{
    return map { /^aapp\.companion\.([^.]+)\.path$/ && AAPP::Config::git_get_all($_) ? $1 : () } AAPP::Config::keys_with_prefix('aapp.companion.');
}

# Usage     : my $m = metrics($path [, $landing_ref])
# Purpose   : A companion's branch, uncommitted entry count, whether it has an upstream, and how far it
#             is ahead of and behind it, or the ref its work lands on (landing_ref) when given.
# Returns   : { branch, dirty, upstream, ahead, behind }
sub metrics
{
    my ( $path, $landing ) = @_;
    my $branch = AAPP::Paths::branch_of($path);
    my ( undef, $status )   = AAPP::Git::Index::status( { dir => $path } );
    my ( undef, $upstream ) = AAPP::Git::Refs::upstream( { dir => $path } );
    my ( $ahead, $behind ) = ( 0, 0 );
    if ( defined $landing || $upstream ne '' ) {
        my ( undef, $counts ) = AAPP::Git::History::ahead_behind( 'HEAD', $landing // '@{u}', { dir => $path } );
        ( $ahead, $behind ) = @{$counts};
    }
    return {
        branch   => $branch // 'HEAD',
        dirty    => scalar( @{$status} ),
        upstream => $upstream ne '' ? 1 : 0,
        ahead    => $ahead,
        behind   => $behind,
    };
}

# Usage     : my $value = git_config($key)
# Purpose   : A setting as git holds it (AAPP::Config's writes keep it current in this process).
# Returns   : The value, or ''.
sub git_config
{
    my ($key) = @_;
    return ( AAPP::Config::git_get($key) // '' ) =~ s/\s+\z//r;
}

# Usage     : observed($action, $name, $mode, $path [, $metrics])
# Purpose   : The companion event and its post-companion-<action> hook; a failed hook is a warning step.
# Returns   : RETURN_OK, or RETURN_WARN when the hook failed.
sub observed
{
    my ( $action, $name, $mode, $path, $m ) = @_;
    $m //= { dirty => 0, ahead => 0, behind => 0 };
    my %data = ( name => $name, mode => $mode, path => $path, dirty => $m->{dirty} + 0, ahead => $m->{ahead} + 0, behind => $m->{behind} + 0 );
    AAPP::Logger::log_event( 'companion', $action, \%data );
    my $json = AAPP::Plan::hook_data(
        command => '"companion"',
        event   => AAPP::JSON::json_str($action),
        ( map { $_ => AAPP::JSON::json_str( $data{$_} ) } qw(name mode path) ),
        ( map { $_ => AAPP::JSON::json_num( $data{$_} ) } qw(dirty ahead behind) ),
    );
    if ( AAPP::Plan::hook( "post-companion-$action", $json ) != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "A post-companion-$action hook failed; the $action stands.", 1 );
        return RETURN_WARN;
    }
    return RETURN_OK;
}

# Usage     : unregister($name, $path)
# Purpose   : Removes a companion's settings and its path from aapp.allowPath, keeping the other paths.
# Returns   : 1
sub unregister
{
    my ( $name, $path ) = @_;
    my @keep = grep { $_ ne '' && $_ ne $path } AAPP::Config::git_get_all('aapp.allowPath');
    AAPP::Config::unset('aapp.allowPath');
    foreach my $path_kept (@keep) {
        my ( $rc, $message ) = AAPP::Config::add( 'aapp.allowPath', $path_kept );
        AAPP::Logger::print_msg( $rc, $message, 1 ) if $rc != RETURN_OK;
    }
    AAPP::Config::unset("aapp.companion.$name.$_") foreach qw(path mode root);
    return 1;
}

# ------------------------------------------------------------------------------
# Hosted AAPP companions: a linked worktree here, a parent recorded there
# ------------------------------------------------------------------------------

# Usage     : my $repository = repository_of($path)
# Purpose   : The repository a folder belongs to: its git common dir and its primary checkout.
# Returns   : { common_dir, primary_root }, or undef for a folder in no repository.
sub repository_of
{
    my ($path) = @_;
    return if !-d $path;
    my ( $rc, $common ) = AAPP::Git::common_dir( { dir => $path } );
    return if $rc != RETURN_OK;
    my ( undef, $top ) = AAPP::Git::toplevel( { dir => $path } );
    return { common_dir => $common, primary_root => $common =~ m{\A(.+)/\.git\z} ? $1 : $top };
}

# Usage     : if ( present($path) ) { ... }
# Purpose   : Whether a registered companion or parent is still there: a folder in a repository that is
#             not this one (a folder emptied below this checkout would answer for this repository).
# Returns   : 1 or 0.
sub present
{
    my ($path) = @_;
    my $repository = repository_of($path) // return 0;
    return $repository->{common_dir} ne ( AAPP::Paths::resolve()->{common_dir} // '' ) ? 1 : 0;
}

# Usage     : my @parents = parents_of($repository_dir)
# Purpose   : The projects a repository is a companion of, from its aapp.companionParent.<name>.path.
# Returns   : List of { name, path }, in git's order.
sub parents_of
{
    my ($dir) = @_;
    my ( undef, $pairs ) = AAPP::Git::Config::config_list( { dir => $dir } );
    return map { $_->[0] =~ /\Aaapp\.companionParent\.(.+)\.path\z/ ? { name => $1, path => $_->[1] } : () } @{$pairs};
}

# Usage     : my @names = known_as($name)
# Purpose   : The names a hosted companion records this project under: those with its path, or with the
#             path it had when the companion was added (the project was moved since).
# Returns   : The names; none for a companion that is not hosted, or whose repository is gone.
sub known_as
{
    my ($name) = @_;
    my ( $path, $root ) = map { git_config("aapp.companion.$name.$_") } qw(path root);
    return if $root eq '' || !-d $root;
    my $here = AAPP::Paths::resolve()->{primary_root};
    return map { $_->{name} } grep { $_->{path} eq $here || "$_->{path}/$HOME_DIR/$name" eq $path } parents_of($root);
}

# Usage     : my $ref = landing_ref($name)
# Purpose   : The ref a hosted companion's work lands on: its development branch.
# Returns   : The ref, or undef for a companion that is not hosted, or has no such branch.
sub landing_ref
{
    my ($name) = @_;
    my $root = git_config("aapp.companion.$name.root");
    return if $root eq '' || !-d $root;
    return AAPP::State::branch_ref( AAPP::Issue::issue_dev_branch($root), $root );
}

# Usage     : my ($rc, $why) = release($name)
# Purpose   : Takes a companion's registration back on both sides, and a hosted one's worktree (its folder
#             may be gone already); its branch stays.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message) with the companion still registered.
sub release
{
    my ($name) = @_;
    my ( $path, $root ) = map { git_config("aapp.companion.$name.$_") } qw(path root);
    if ( $root ne '' && -d $root ) {
        my ($removed) = AAPP::Git::Worktree::worktree_remove( $path, { force => 1, dir => $root } );
        if ( $removed != RETURN_OK && -d $path ) {
            return ( RETURN_FAIL, "Cannot remove the worktree '$path': " . AAPP::Git::last_error() );
        }
        foreach my $parent ( known_as($name) ) {
            my ($unset) = AAPP::Git::Config::config_unset( "aapp.companionParent.$parent.path", { dir => $root } );
            return ( RETURN_FAIL, "Cannot remove aapp.companionParent.$parent.path in $root." ) if $unset != RETURN_OK;
        }
    }
    unregister( $name, $path );
    return ( RETURN_OK, '' );
}

# ------------------------------------------------------------------------------
# The tracked link: names under '## Companions' in .agents/PROJECT.MD
# ------------------------------------------------------------------------------

# Usage     : my $lines = project_lines($primary_root)
# Purpose   : A repository's .agents/PROJECT.MD, read as UTF-8.
# Returns   : Array ref of its lines, each with its ending; undef when it cannot be read.
sub project_lines
{
    my ($root) = @_;
    open( my $in, '<:encoding(UTF-8)', "$root/.agents/PROJECT.MD" ) or return;
    my @lines = <$in>;
    close($in);
    return \@lines;
}

# Usage     : my $name = link_name($line, 'companion')
# Purpose   : The name a line of the section holds for a kind of %LINK_LABEL.
# Returns   : The name, or undef for any other line.
sub link_name
{
    my ( $line, $kind ) = @_;
    return $line =~ /\A\* \*\*\Q$LINK_LABEL{$kind}\E:\*\*\s+(\S+)\s*\z/ ? $1 : undef;
}

# Usage     : my @names = links($primary_root, 'companion')
# Purpose   : The companions, or the parents, a repository's PROJECT.MD names.
# Returns   : The names, in the file's order.
sub links
{
    my ( $root, $kind ) = @_;
    my $section = AAPP::Doc::heading_section( project_lines($root) // [], $LINKS_HEADING ) // [];
    return grep { defined $_ } map { link_name( $_, $kind ) } @{$section};
}

# Usage     : my ($rc, $why) = links_ready($primary_root)
# Purpose   : Whether a repository's PROJECT.MD can be written: it is there, with no uncommitted edits
#             (.agents is shared; they may be another session's).
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub links_ready
{
    my ($root) = @_;
    my $file = "$root/.agents/PROJECT.MD";
    return ( RETURN_FAIL, "$file does not exist; a tracked link is written there." ) if !-f $file;
    my ( $rc, $changed ) = AAPP::Git::Index::has_changes( { dir => "$root/.agents", paths => ['PROJECT.MD'] } );
    if ( $rc != RETURN_OK || $changed ) {
        return ( RETURN_FAIL, "$file has uncommitted edits; commit them first (another session may be editing it)." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $why) = link_set($primary_root, 'companion', $name, 1)
# Purpose   : Writes (1) or removes (0) one name in a repository's PROJECT.MD and commits that file alone;
#             the section is made when missing, and goes when nothing is left in it. A failed commit puts
#             the file back.
# Returns   : (RETURN_OK, ''), also when there is nothing to change; or (RETURN_FAIL, message).
sub link_set
{
    my ( $root, $kind, $name, $on ) = @_;
    my $before = project_lines($root) // return ( RETURN_FAIL, "Cannot read $root/.agents/PROJECT.MD." );
    my $there = grep { $_ eq $name } links( $root, $kind );
    return ( RETURN_OK, '' ) if $on ? $there : !$there;
    my @lines = @{$before};
    my $line  = "* **$LINK_LABEL{$kind}:** $name\n";
    my $found = AAPP::Doc::heading_section( \@lines, $LINKS_HEADING );
    if ( !$on ) {
        my @body = grep { ( link_name( $_, $kind ) // '' ) ne $name } @{$found};
        @body = () if !grep {/\S/} @body[ 1 .. $#body ];
        AAPP::Doc::heading_replace( \@lines, $LINKS_HEADING, \@body );
        pop @lines while !@body && @lines && $lines[-1] !~ /\S/;
    } elsif ($found) {
        my @body = @{$found};
        my $last = ( grep { $body[$_] =~ /\S/ } 0 .. $#body )[-1];
        $body[$last] =~ s/\n?\z/\n/;
        splice( @body, $last + 1, 0, ( $last == 0 ? "\n" : () ), $line );
        AAPP::Doc::heading_replace( \@lines, $LINKS_HEADING, \@body );
    } else {
        $lines[-1] =~ s/\n?\z/\n/ if @lines;
        push @lines, "\n", "$LINKS_HEADING\n", "\n", $line;
    }
    my ( $rc, $why ) = project_write( $root, \@lines );
    if ( $rc == RETURN_OK ) {
        my $subject = 'rules(agents): ' . lc( $LINK_LABEL{$kind} ) . " $name " . ( $on ? 'linked' : 'unlinked' );
        ($rc) = AAPP::Git::Index::commit( $subject, { dir => "$root/.agents", paths => ['PROJECT.MD'], id => 0 } );
        $why = "Cannot commit $root/.agents/PROJECT.MD: " . AAPP::Git::last_error() if $rc != RETURN_OK;
    }
    if ( $rc != RETURN_OK ) {
        project_write( $root, $before );
        return ( RETURN_FAIL, $why );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $why) = project_write($primary_root, \@lines)
# Purpose   : Writes a repository's .agents/PROJECT.MD.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, message).
sub project_write
{
    my ( $root, $lines ) = @_;
    my $file = "$root/.agents/PROJECT.MD";
    my $out;
    if ( !open( $out, '>:encoding(UTF-8)', $file ) || !( print {$out} @{$lines} ) || !close($out) ) {
        return ( RETURN_FAIL, "Cannot write $file: $!" );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my @found = mismatches()
# Purpose   : Where this repository's links and this clone disagree: a name in PROJECT.MD not registered
#             here (info), a registered folder that is gone (warning). Reads only.
# Returns   : List of { level => 'info' | 'warning', text }.
sub mismatches
{
    my $here    = AAPP::Paths::resolve()->{primary_root};
    my %mine    = map { $_ => git_config("aapp.companion.$_.path") } names();
    my %parents = map { $_->{name} => $_->{path} } parents_of($here);
    my @found;
    foreach my $name ( grep { !exists $mine{$_} } links( $here, 'companion' ) ) {
        push @found, { level => 'info', text => "Companion '$name', named in the project rules, is not linked here: aapp companion add $name <path>" };
    }
    foreach my $name ( grep { !exists $parents{$_} } links( $here, 'parent' ) ) {
        push @found, { level => 'info', text => "Parent '$name', named in the project rules, is not linked here: run aapp companion add <name> <path> in it" };
    }
    foreach my $name ( grep { !present( $mine{$_} ) } sort keys %mine ) {
        push @found, { level => 'warning', text => "Companion '$name' is missing at $mine{$name}: aapp companion add $name <new-path>, or aapp companion remove $name" };
    }
    foreach my $name ( grep { !present( $parents{$_} ) } sort keys %parents ) {
        push @found, { level => 'warning', text => "The parent '$name' is missing at $parents{$name}; run 'aapp companion add <name> <path>' again where it is now." };
    }
    return @found;
}

# Usage     : if ( is_repository($path) ) { ... }
# Purpose   : Tells whether a folder is in a git repository.
# Returns   : 1 or 0.
sub is_repository
{
    my ($path) = @_;
    return ( -d $path && ( AAPP::Git::git_dir( { dir => $path } ) )[0] == RETURN_OK ) ? 1 : 0;
}

# Usage     : my $n = commit_count($path, $range)
# Purpose   : The number of commits in a range.
# Returns   : The count, 0 when git fails.
sub commit_count
{
    my ( $path, $range ) = @_;
    my ( undef, $n ) = AAPP::Git::History::count( $range, { dir => $path } );
    return $n;
}

# Usage     : my $when = fetched_at($path)
# Purpose   : When the companion last fetched, from its FETCH_HEAD.
# Returns   : 'YYYY-MM-DD HH:MM:SS' in local time, or '' when it never fetched.
sub fetched_at
{
    my ($path) = @_;
    my ( $ok, $dir ) = AAPP::Git::git_dir( { dir => $path } );
    return '' if $ok != RETURN_OK;
    my $mtime = ( stat("$dir/FETCH_HEAD") )[9] // return '';
    return POSIX::strftime( '%Y-%m-%d %H:%M:%S', localtime($mtime) );
}

1;
