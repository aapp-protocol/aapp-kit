package AAPP::ConfigWriter;

use strict;
use warnings;
use utf8;
use 5.026;

use Fcntl          ();
use File::Basename ();
use File::Path     ();
use AAPP::Config   ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_DENY CONFIG_PREFIX);
use AAPP::Paths    ();
use AAPP::Settings ();
use AAPP::SystemInstall ();

# Writes a setting where it belongs: a main.conf or a project's git config. For the command 'aapp config'
# and for admin scripts: no prompt, no exit, no sudo. The effective user decides who writes. Contract:
# lib/docs/core/config_writer.md.

# Where a value may be written: the system's main.conf, the user's, the project's git config.
our @WRITE_PLACES = qw(system user project);

# Usage     : my ($rc, $message, $done) = AAPP::ConfigWriter::set('integrate', 'squash', { repo => '/srv/shop' })
# Purpose   : Gives a setting one value, in place of those it has. 'place' is system, user or project (left
#             out: where the setting belongs); 'repo' a main checkout, 'all' every repository of the
#             machine (left out: the current repository, but not for root).
# Returns   : (RETURN_OK, what was written, { key, place, repo, file, changed }); (RETURN_DENY, why, the
#             same) when only root may write there; (RETURN_FAIL, why). Without RETURN_OK nothing changed.
sub set
{
    my ( $key, $value, $opt ) = @_;
    return _change( 'set', $key, $value, $opt );
}

# Usage     : my ($rc, $message, $done) = AAPP::ConfigWriter::add('allowPath', '/srv/data', { all => 1 })
# Purpose   : Gives a setting that takes several values one more; the options as set.
# Returns   : As set.
sub add
{
    my ( $key, $value, $opt ) = @_;
    return _change( 'add', $key, $value, $opt );
}

# Usage     : my ($rc, $message, $done) = AAPP::ConfigWriter::unset('integrate', { place => 'project' })
# Purpose   : Takes a setting out of one place, every value of it; the options as set. One that is not
#             there is no failure ('changed' is 0).
# Returns   : As set.
sub unset
{
    my ( $key, $opt ) = @_;
    return _change( 'unset', $key, undef, $opt );
}

# Usage     : my ($rc, $message, $done) = _change('set', $key, $value, \%opt)
# Purpose   : Checks everything first, then writes in the process of the user the place belongs to.
# Returns   : As set.
sub _change
{
    my ( $action, $key, $value, $opt ) = @_;
    my ( $rc, $job ) = _job( $action, $key, $value, $opt // {} );
    return ( $rc, $job ) if $rc != RETURN_OK;
    my %done = ( key => $job->{key}, place => $job->{place}, repo => $job->{repo}, file => $job->{file} // '', changed => 0 );
    if ( $job->{place} eq 'system' && !$job->{root} ) {
        return ( RETURN_DENY, "Only root writes $job->{file}.", \%done );
    }
    # Root itself reads no project's settings and runs no git; the process of the owner does
    local $AAPP::Config::system_only = 1 if $job->{root};
    my $code = sub { return $job->{place} eq 'project' ? _write_git($job) : _write_conf($job); };
    ( $rc, my $answer ) = $job->{owner} ? AAPP::SystemInstall::answer_of( $job->{owner}, $code ) : $code->();
    AAPP::Config::reset();
    return ( $rc, $answer ) if $rc != RETURN_OK;
    return ( RETURN_FAIL, $answer->{refusal} ) if defined $answer->{refusal};
    @done{qw(file changed)} = ( $answer->{file} // '', $answer->{changed} ? 1 : 0 );
    return ( RETURN_OK, _said( $job, \%done ), \%done );
}

# Usage     : my ($rc, $job) = _job('set', $key, $value, \%opt)
# Purpose   : Every check that needs no write: the setting and its value, the place it may stand in, the
#             repository, and for root whose files these are.
# Returns   : (RETURN_OK, { action, key, value, several, place, repo ('' for all), root, owner (the user
#             to write as, for root), file (the system's) }), or (RETURN_FAIL, $message).
sub _job
{
    my ( $action, $key, $value, $opt ) = @_;
    my ( $rc, $setting ) = AAPP::Settings::check( $key, $action eq 'unset' ? () : $value );
    return ( $rc, $setting ) if $rc != RETURN_OK;
    my $name = $setting->{name};
    if ( $setting->{worktree} ) {
        return ( RETURN_FAIL, "$name belongs to one worktree; write it there with 'git config --worktree $name'" );
    }
    if ( $action eq 'add' && !$setting->{several} ) {
        return ( RETURN_FAIL, "$name takes one value; use 'set'" );
    }
    ( $rc, my $place ) = _place( $action, $setting, $opt->{place} );
    return ( $rc, $place ) if $rc != RETURN_OK;

    my $root = $AAPP::SystemInstall::SYS{euid}->() == 0 ? 1 : 0;
    ( $rc, my $repo ) = _repository( $place, $opt, $root );
    return ( $rc, $repo ) if $rc != RETURN_OK;
    my %job = ( action => $action, key => $name, value => $value, several => $setting->{several}, place => $place, repo => $repo, root => $root );
    $job{file} = AAPP::Config::main_conf('system') if $place eq 'system';
    if ( $root && $place ne 'system' ) {
        ( $rc, my $owner ) = AAPP::SystemInstall::project_owner( AAPP::Paths::path_bytes($repo) );
        return ( $rc, $owner ) if $rc != RETURN_OK;
        $job{owner} = $place eq 'project' ? { %{$owner}, gid => $owner->{git_gid} } : $owner;
    }
    return ( RETURN_OK, \%job );
}

# Usage     : my ($rc, $place) = _place('set', $setting, $given)
# Purpose   : Where the setting is written: the place given, when it may stand there; else the system's
#             main.conf for a guarded one on a system install and git config for any other.
# Returns   : (RETURN_OK, the place), or (RETURN_FAIL, $message).
sub _place
{
    my ( $action, $setting, $given ) = @_;
    my $name  = $setting->{name};
    my $apart = $setting->{place} eq 'guarded' && AAPP::Paths::system_installed();
    my $place = $given // ( $apart ? 'system' : 'project' );
    if ( !grep { $_ eq $place } @WRITE_PLACES ) {
        return ( RETURN_FAIL, "'$place' is no place for a setting; it is one of " . join( ', ', @WRITE_PLACES ) );
    }
    if ( $setting->{place} eq 'project' && $place ne 'project' ) {
        return ( RETURN_FAIL, "$name belongs to one project; it stands in the project's git config only" );
    }
    if ( $apart && $place ne 'system' && $action ne 'unset' ) {
        return ( RETURN_FAIL, "$name counts from the system's main.conf only on this machine; a value for '$place' would not be read" );
    }
    return ( RETURN_OK, $place );
}

# Usage     : my ($rc, $repo) = _repository($place, \%opt, $root)
# Purpose   : The repository a value is for: the one given, every one ('all', in a main.conf only), or the
#             current one, which root does not look for.
# Returns   : (RETURN_OK, the main checkout's real path, or '' for all), or (RETURN_FAIL, $message).
sub _repository
{
    my ( $place, $opt, $root ) = @_;
    my $given = $opt->{repo};
    if ( $opt->{all} ) {
        return ( RETURN_FAIL, "'all' and 'repo' exclude each other" ) if defined $given;
        return ( RETURN_FAIL, "A project's git config is for one repository; 'all' is for a main.conf" ) if $place eq 'project';
        return ( RETURN_FAIL, "Root names a repository with 'repo <path>' here: it says whose main.conf is meant" ) if $root && $place eq 'user';
        return ( RETURN_OK, '' );
    }
    if ( !defined $given ) {
        if ($root) {
            return ( RETURN_FAIL, "Root names the repository: 'repo <path>'" . ( $place eq 'system' ? ", or 'all' for every repository of this machine" : '' ) );
        }
        $given = AAPP::Paths::resolve()->{primary_root};
        if ( !defined $given ) {
            return ( RETURN_FAIL, "No repository here; name one with 'repo <path>'" . ( $place eq 'project' ? '' : ", or 'all' for every repository" ) );
        }
    }
    my $repo  = AAPP::Config::checkout_path($given);
    my $git   = AAPP::Paths::path_bytes($repo) . '/.git';
    if ( $repo !~ m{\A/} || -l $git || !-d $git ) {
        return ( RETURN_FAIL, "'$given' is no main checkout of a Git repository: it has no .git folder of its own" );
    }
    if ( $repo =~ /["[:cntrl:]]/ ) {
        return ( RETURN_FAIL, "The path '$repo' has a quote or a control character; a main.conf cannot name it" );
    }
    return ( RETURN_OK, $repo );
}

# Usage     : my $text = _said($job, \%done)
# Purpose   : One line that tells what was done and where.
# Returns   : The line.
sub _said
{
    my ( $job, $done ) = @_;
    my $where = $done->{place} eq 'project' ? "the git config of $done->{repo}" : "$done->{file} for " . ( $done->{repo} eq '' ? 'every repository' : $done->{repo} );
    if ( $job->{action} eq 'unset' ) {
        return $done->{changed} ? "$job->{key} is taken out of $where." : "$job->{key} is not set in $where.";
    }
    return "$job->{key} " . ( $job->{action} eq 'add' ? "has one more value in $where: " : "is set in $where: " ) . $job->{value};
}

# Usage     : my ($rc, \%answer) = _write_git($job)
# Purpose   : Changes the git config of the job's repository, as the user this process belongs to.
# Returns   : (RETURN_OK, { file, changed }), or (RETURN_OK, { refusal }) when git does not write.
sub _write_git
{
    my ($job) = @_;
    require AAPP::Git;
    require AAPP::Git::Config;
    my %git = ( dir => $job->{repo} );
    my ( $rc, $have ) = AAPP::Git::Config::config_all( $job->{key}, { %git, scope => 'local' } );
    if ( $rc == RETURN_OK && @{$have} && ( $job->{action} eq 'unset' || ( $job->{action} eq 'set' && @{$have} > 1 ) ) ) {
        ($rc) = AAPP::Git::Config::config_unset( $job->{key}, \%git );
    }
    if ( $rc == RETURN_OK && $job->{action} ne 'unset' ) {
        ($rc) = AAPP::Git::Config::config_set( $job->{key}, $job->{value}, { %git, add => $job->{action} eq 'add' } );
    }
    if ( $rc != RETURN_OK ) {
        return ( RETURN_OK, { refusal => "Cannot write the git config of $job->{repo}: " . AAPP::Git::last_error() } );
    }
    return ( RETURN_OK, { file => "$job->{repo}/.git/config", changed => $job->{action} ne 'unset' || @{$have} ? 1 : 0 } );
}

# Usage     : my ($rc, \%answer) = _write_conf($job)
# Purpose   : Changes the system's main.conf, or that of the user this process belongs to: under a lock on
#             a file beside it, the new text is made, read back and put in the old one's place.
# Returns   : (RETURN_OK, { file, changed }), or (RETURN_OK, { refusal }), the file as it was.
sub _write_conf
{
    my ($job) = @_;
    my $file  = AAPP::Config::main_conf( $job->{place} );
    return ( RETURN_OK, { refusal => "This user has no settings folder" } ) if !defined $file;
    my ( $rc, $why ) = _folder_ready( $job->{place}, $file );
    return ( RETURN_OK, { refusal => $why } ) if $rc != RETURN_OK;

    my $flags = Fcntl::O_RDWR() | Fcntl::O_CREAT() | ( eval { Fcntl::O_NOFOLLOW() } // 0 );
    my $bytes = AAPP::Paths::path_bytes($file);
    my $lock;
    if ( !sysopen( $lock, "$bytes.lock", $flags, 0600 ) || !flock( $lock, Fcntl::LOCK_EX() ) ) {
        return ( RETURN_OK, { refusal => "Cannot lock $file: $!" } );
    }
    ( $rc, my $changed ) = _replace( $job, $file, $bytes );
    close($lock);
    return ( RETURN_OK, $rc == RETURN_OK ? { file => $file, changed => $changed } : { refusal => $changed } );
}

# Usage     : my ($rc, $why) = _folder_ready('system', $file)
# Purpose   : Makes the folder of a main.conf when it is missing. A link in the place of the folder or the
#             file refuses, and for the system's a folder above the file that others than root can write.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub _folder_ready
{
    my ( $place, $file ) = @_;
    my $path = AAPP::Paths::path_bytes($file);
    my $dir  = File::Basename::dirname($path);
    foreach my $one ( $dir, $path ) {
        return ( RETURN_FAIL, "$one is a link; no setting is written through it" ) if -l $one;
    }
    return ( RETURN_FAIL, "$file is no plain file" ) if -e $path && !-f _;
    if ( $place eq 'system' ) {
        my $open = AAPP::SystemInstall::open_folder( undef, $path );
        return ( RETURN_FAIL, "$open, so $file would not be protected. Give the folder to root first" ) if defined $open;
        my ( $rc, $why ) = AAPP::SystemInstall::make_folder($dir);
        return ( $rc, $why ) if $rc != RETURN_OK;
        return chmod( 0755, $dir ) ? ( RETURN_OK, '' ) : ( RETURN_FAIL, "Cannot open $dir to its readers: $!" );
    }
    File::Path::make_path( $dir, { error => \my $ignored } );
    return -d $dir ? ( RETURN_OK, '' ) : ( RETURN_FAIL, "Cannot create $dir" );
}

# Usage     : my ($rc, $changed) = _replace($job, $file, $path)
# Purpose   : Under the lock: reads the file ('path' its name as bytes), makes the new text and puts it in
#             place. The system's file is root's with mode 0644; the user's keeps its mode.
# Returns   : (RETURN_OK, 1 or 0), or (RETURN_FAIL, $message), the file as it was.
sub _replace
{
    my ( $job, $file, $path ) = @_;
    my $text = '';
    my $mode = 0644;
    if ( -e $path ) {
        $mode = ( stat(_) )[2] & 0777 if $job->{place} ne 'system';
        open( my $in, '<:raw', $path ) or return ( RETURN_FAIL, "Cannot read $file: $!" );
        $text = do { local $/; <$in> } // '';
        close($in);
        return ( RETURN_FAIL, "$file is no UTF-8 text; it is left as it is" ) if !utf8::decode($text) && $text =~ /[^\x00-\x7f]/;
    }
    my ( $rc, $new ) = new_text( $job, $text, $file );
    return ( $rc, $new ) if $rc != RETURN_OK;
    return ( RETURN_OK, 0 ) if $new eq $text;

    my $temp = "$path.new.$$";
    unlink($temp);
    sysopen( my $out, $temp, Fcntl::O_CREAT() | Fcntl::O_EXCL() | Fcntl::O_WRONLY(), 0600 ) or return ( RETURN_FAIL, "Cannot write $file: $!" );
    binmode( $out, ':encoding(UTF-8)' );
    my $ok = print {$out} $new;
    $ok = close($out) && $ok;
    $ok &&= $AAPP::SystemInstall::SYS{chown}->( 0, 0, $temp ) if $job->{place} eq 'system';
    return ( RETURN_OK, 1 ) if $ok && chmod( $mode, $temp ) && rename( $temp, $path );
    my $why = "Cannot write $file: $!";
    unlink($temp);
    return ( RETURN_FAIL, $why );
}

# Usage     : my ($rc, $new) = new_text($job, $text, $file)
# Purpose   : The text of a main.conf with the job done: only the lines of its setting for its repository
#             change. It is read back with the kit's parser: it must give the value asked for, and every
#             other setting as before.
# Returns   : (RETURN_OK, the text), or (RETURN_FAIL, $message) for a text or a result that does not parse.
sub new_text
{
    my ( $job, $text, $file ) = @_;
    my ( $rc, $parsed ) = AAPP::Config::parse_main_conf( $text, $file );
    return ( $rc, "$parsed\n   Nothing was changed; put the file right first" ) if $rc != RETURN_OK;
    my $ckey = AAPP::Config::canonical_key( $job->{key} );
    my $mine = sub { my ($entry) = @_; return $entry->{key} eq $ckey && $entry->{repo} eq $job->{repo}; };
    my @have = grep { $mine->($_) } @{ $parsed->{entries} };
    my @want = $job->{action} eq 'unset' ? () : ( ( $job->{action} eq 'add' ? map { $_->{value} } @have : () ), $job->{value} );

    my @lines = split( /(?<=\n)/, $text );
    my $end   = $text =~ /\r\n/ ? "\r\n" : "\n";
    my %drop  = map { $_->{line} => 1 } $job->{action} eq 'add' ? () : @have;
    if (@want) {
        my $assign = sub { my ( $name, $entry ) = @_; return ( $entry->{indent} // '' ) . "$name = " . _quoted( $job->{value} ) . ( $entry->{tail} // '' ) . $end; };
        my $short  = substr( $job->{key}, length(CONFIG_PREFIX) );
        my ($section) = grep { defined $_->{repo} && $_->{repo} eq $job->{repo} } reverse @{ $parsed->{sections} };
        if ( @have && $job->{action} eq 'set' ) {
            my $last = $have[-1];
            delete $drop{ $last->{line} };
            $lines[ $last->{line} ] = $assign->( $last->{name}, $last );
        } elsif ( @have || $section ) {
            my $at = @have ? $have[-1]{line} : _last_line( $section, $parsed );
            $lines[$at] .= $end if $lines[$at] !~ /\n\z/;
            $lines[$at] .= $assign->( @have ? ( $have[-1]{name}, { indent => $have[-1]{indent} } ) : ( $short, {} ) );
        } else {
            $lines[-1] .= $end if @lines && $lines[-1] !~ /\n\z/;
            push @lines, $end if @lines && $lines[-1] =~ /\S/;
            push @lines, ( $job->{repo} eq '' ? '[aapp]' : qq{[aapp "repo:$job->{repo}"]} ) . $end, $assign->( $short, {} );
        }
    }
    my $new = join( '', map { $drop{$_} ? () : $lines[$_] } 0 .. $#lines );

    ( $rc, my $again ) = AAPP::Config::parse_main_conf( $new, $file );
    if ( $rc == RETURN_OK ) {
        my $flat = sub { return join( "\n", map { join( "\0", @{$_}{qw(repo key value)} ) } @_ ); };
        my @got  = map { $_->{value} } grep { $mine->($_) } @{ $again->{entries} };
        my $same = $flat->( grep { !$mine->($_) } @{ $again->{entries} } ) eq $flat->( grep { !$mine->($_) } @{ $parsed->{entries} } );
        return ( RETURN_OK, $new ) if $same && join( "\0", scalar(@got), @got ) eq join( "\0", scalar(@want), @want );
    }
    return ( RETURN_FAIL, "$file could not hold this value of $job->{key} as it is; nothing was changed" );
}

# Usage     : my $line = _last_line($section, $parsed)
# Purpose   : Where a section ends for a new setting: its last setting, else its header.
# Returns   : The line's number, from 0.
sub _last_line
{
    my ( $section, $parsed ) = @_;
    my ($next) = grep { $_ > $section->{line} } map { $_->{line} } @{ $parsed->{sections} };
    my @inside = grep { $_ > $section->{line} && ( !defined $next || $_ < $next ) } map { $_->{line} } @{ $parsed->{entries} };
    return @inside ? $inside[-1] : $section->{line};
}

# Usage     : my $text = _quoted('make "all"')
# Purpose   : A value as a main.conf holds it: in quotes when it is empty, begins or ends with a space, or
#             has a quote, a backslash, '#' or ';'.
# Returns   : The text.
sub _quoted
{
    my ($value) = @_;
    return $value if $value ne '' && $value !~ /\A\s|\s\z|["\\#;]/;
    return '"' . ( $value =~ s/(["\\])/\\$1/gr ) . '"';
}

1;
