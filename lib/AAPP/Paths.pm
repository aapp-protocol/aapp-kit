package AAPP::Paths;

use strict;
use warnings;
use utf8;
use 5.026;

BEGIN {
    $INC{'AAPP/Paths.pm'} = __FILE__;
}

use Cwd ();
use POSIX ();
use Time::HiRes ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR DEFAULT_LOCK_WAIT LOCK_STALE_SECONDS LOCK_FIRST_STEP PLANS_INDEX_LOCK
    LOCK_MAX_AGE LOCK_AGE_MARGIN LINK_MAX_HOPS DEFAULT_ISSUE_FIX_WAIT REVIEW_RFC_DIR
    KIT_DIR_NAME DATA_HOME_DEFAULT BIN_HOME_DEFAULT SYSTEM_PREFIX_DEFAULT SYS_CONF_DIR_DEFAULT USER_CONF_DIR_DEFAULT
    SYS_LOG_DIR_DEFAULT);
use AAPP::Logger ();

our %paths;

# The repositories' names by their main checkout (repository_name).
our %names;
our %held_locks;

# The documents every plan may share (is_shared_doc), by file name.
my @SHARED_DOCS = qw(CHANGELOG.md README.md MANUAL.md CHEATSHEET.md COOKBOOK.md CODEMAP.md ARCHITECTURE.md ISSUES.md);

# Character sets of a Target Files glob (glob_tokens): ranges of code points, or all but them.
my $SLASH      = ord('/');
my $ONLY_SLASH = { ranges => [ [ $SLASH, $SLASH ] ] };
my $NO_SLASH   = { ranges => [ [ $SLASH, $SLASH ] ], negated => 1 };
my $ANY_CHAR   = { ranges => [], negated => 1 };

# The kit's worktrees: their top folder in a repository path, and the resolve key of their folder.
our %KIT_WORKTREES = ( '.plans' => 'plans_dir', '.agents' => 'agents_dir', '.githooks' => 'hooks_dir' );

# The ledgers, by their path below the plans worktree (P-166); a release's below release/<tag>/.
our %LEDGER_FILES = (
    archive_ledger  => 'done/000-archive-ledger.md',
    aborted_ledger  => 'aborted/000-aborted-ledger.md',
    issues_ledger   => 'ISSUES.md',
    issues_archive  => 'done/000-issues-archive.md',
    issues_overflow => 'done/000-issues-archive-overflow.md',
    plans_queue     => 'plans_road_map.md',
    issues_queue    => 'issues_road_map.md',
    release_ledger  => '000-archive-ledger.md',
    release_issues  => '000-issues-archive.md',
);

# The issue ledgers a caller may point elsewhere for its process and children: the offline worktree's,
# or a file of its own.
our %LEDGER_ENV = (
    issues_ledger  => 'AAPP_LEDGER_ISSUES',
    issues_archive => 'AAPP_LEDGER_ARCHIVE',
    issues_queue   => 'AAPP_LEDGER_ROADMAP',
);

# The plans worktree's file of ideas: no ledger by its format, but written by verbs only (leased in
# 'ledgers') and gated at commit like them.
our $PICKUP_FILE = 'pickup.md';

# The issue ledgers by the word AAPP::Issue's callers name them with.
our %ISSUE_LEDGERS = ( issues => 'issues_ledger', archive => 'issues_archive', roadmap => 'issues_queue' );

# Usage     : my $p = AAPP::Paths::resolve()
# Purpose   : Reads the repository paths with one git rev-parse, once per process: root, git_dir,
#             common_dir, primary_root, and plans_dir/agents_dir/hooks_dir/offline_dir.
# Returns   : Hash ref; empty hash ref outside a repository, and always for the commands root runs
#             ($AAPP::Config::system_only). A worktree that is absent is undef.
sub resolve
{
    no warnings 'once';    # AAPP::Config is loaded on demand
    return {} if $AAPP::Config::system_only;
    if (%paths) {
        return \%paths;
    }
    require AAPP::Git;
    my $repo = AAPP::Git::repo_paths();
    if ( !$repo ) {
        return {};
    }
    my ( $root, $git_dir, $common ) = @{$repo}{qw(top git_dir common)};
    my $primary = $root;
    if ( $common =~ m{/\.git$} ) {
        $primary = substr( $common, 0, -5 );
    }
    %paths = (
        root         => $root,
        git_dir      => $git_dir,
        common_dir   => $common,
        primary_root => $primary,
        plans_dir    => scalar( _worktree_dir( $root, $primary, '.plans' ) ),
        agents_dir   => scalar( _worktree_dir( $root, $primary, '.agents' ) ),
        hooks_dir    => scalar( _worktree_dir( $root, $primary, '.githooks' ) ),
        offline_dir  => ( $common =~ s{/\.git$}{}r ) . '/.offline',
    );
    return \%paths;
}

# Usage     : my $bytes = path_bytes($path)
# Purpose   : A path as the file system knows it: git's answers and the current folder reach Perl as bytes
#             or as letters, and a file test on a name with other than ASCII letters needs the bytes.
# Returns   : The path as UTF-8 bytes.
sub path_bytes
{
    my ($path) = @_;
    my $bytes = $path;
    my $text;
    if ( utf8::downgrade( $bytes, 1 ) ) {
        $text = $bytes;
        return $bytes if utf8::decode($text);
    }
    utf8::encode($path);
    return $path;
}

# Usage     : my $name = repository_name()
# Purpose   : A name for this repository that no other on the machine has: the main checkout's folder name
#             (any character but a letter, digit, '.', '_' or '-' as '-'), a dot, and the first 12
#             characters of the SHA-256 of its real path. Linked worktrees share it.
# Returns   : 'agent-planning-kit.3fa91c0b72de', or '-' outside a repository.
sub repository_name
{
    my $primary = resolve()->{primary_root} // return '-';
    return $names{$primary} //= do {
        my $path = path_bytes($primary);
        $path = Cwd::realpath($path) // $path;
        my $name = $path =~ s{.*/}{}sr;
        utf8::decode($name);
        $name =~ s/[^A-Za-z0-9._-]/-/g;
        require Digest::SHA;
        $name . '.' . substr( Digest::SHA::sha256_hex($path), 0, 12 );
    };
}

# Usage     : my $dir = _worktree_dir($root, $primary, '.plans')
# Purpose   : Finds a kit worktree in the current checkout first, then in the primary checkout.
# Returns   : The directory, or undef when neither has it.
sub _worktree_dir
{
    my ( $root, $primary, $name ) = @_;
    if ( -d "$root/$name" ) {
        return "$root/$name";
    }
    if ( -d "$primary/$name" ) {
        return "$primary/$name";
    }
    return;
}

# Usage     : my $dir = git_dir_of($worktree)
# Purpose   : A worktree's own git dir, read from its .git entry (a folder, or a file naming the folder);
#             the current checkout's comes from resolve.
# Returns   : The absolute path, or undef when the folder has no .git entry.
sub git_dir_of
{
    my ($worktree) = @_;
    my $p = resolve();
    if ( !defined $worktree || ( defined $p->{root} && $worktree eq $p->{root} ) ) {
        return $p->{git_dir};
    }
    my $entry = "$worktree/.git";
    if ( -d $entry ) {
        return $entry;
    }
    my $fh;
    if ( !-f $entry || !open( $fh, '<', $entry ) ) {
        return;
    }
    my $line = <$fh> // '';
    close($fh);
    if ( $line !~ /^gitdir:\s*(.+?)\s*$/ ) {
        return;
    }
    my $dir = $1;
    return $dir =~ m{^/} || $dir =~ m{^[A-Za-z]:[/\\]} ? $dir : "$worktree/$dir";
}

# Usage     : my $file = buffer_path([$worktree])
# Purpose   : A worktree's active-plan buffer: aapp_active_plan in its git dir (this checkout's by default).
# Returns   : The absolute path (it may not exist), or undef when the git dir is unknown.
sub buffer_path
{
    my ($worktree) = @_;
    my $dir = git_dir_of($worktree);
    return defined $dir ? "$dir/aapp_active_plan" : undef;
}

# Usage     : my $path = state_file('aapp_issue_meta')
# Purpose   : A per-machine state file beside the repository's Git data, shared by every worktree.
# Returns   : The path, or undef outside a repository.
sub state_file
{
    my ($name) = @_;
    my $common = resolve()->{common_dir};
    if ( !defined $common ) {
        return;
    }
    return "$common/$name";
}

# Usage     : if ( is_shared_doc($path) ) { ... }
# Purpose   : Tells a shared document (any file under docs/, or a kit document such as README.md).
# Returns   : 1 for a shared document, 0 otherwise.
sub is_shared_doc
{
    my ($path) = @_;
    if ( $path =~ m{^docs/} || $path =~ m{/docs/} ) {
        return 1;
    }
    my $base = $path =~ s{.*/}{}r;
    if ( grep { $_ eq $base } @SHARED_DOCS ) {
        return 1;
    }
    return 0;
}

# Usage     : my $file = exclude_path()
# Purpose   : The repository's info/exclude file, which every worktree shares.
# Returns   : The absolute path (it may not exist), or undef outside a repository.
sub exclude_path
{
    my $common = resolve()->{common_dir};
    return defined $common ? "$common/info/exclude" : undef;
}

# Usage     : my $dir = kit_worktree('.agents/CODEMAP.md')
# Purpose   : The kit worktree a repository path lies in (.plans, .agents or .githooks): its folder.
# Returns   : The folder, or undef for a path outside them or a worktree that is absent.
sub kit_worktree
{
    my ($path) = @_;
    my ($top) = ( $path // '' ) =~ m{^(?:\./)?(\.[^/]+)/};
    if ( !defined $top || !exists $KIT_WORKTREES{$top} ) {
        return;
    }
    return resolve()->{ $KIT_WORKTREES{$top} };
}

# Usage     : my $branch = branch_of($worktree)
# Purpose   : The branch a worktree has checked out, read from its HEAD file, named as
#             'git rev-parse --abbrev-ref HEAD' names it: 'HEAD' when detached. A repository whose
#             HEAD file holds no branch (reftable) is asked with one git symbolic-ref.
# Returns   : The branch, 'HEAD' when detached, or undef when the worktree has no git dir.
sub branch_of
{
    my ($worktree) = @_;
    my $dir = git_dir_of($worktree);
    my $fh;
    if ( !defined $dir || !open( $fh, '<', "$dir/HEAD" ) ) {
        return;
    }
    my $head = <$fh> // '';
    close($fh);
    $head =~ s/\s+\z//;
    if ( $head =~ m{^ref:\s*refs/heads/(.+)$} && $1 ne '.invalid' ) {
        return $1;
    }
    if ( $head !~ /^ref:/ ) {
        return 'HEAD';
    }
    require AAPP::Git::Refs;
    my ( $rc, $branch ) = AAPP::Git::Refs::current_branch( { dir => $worktree } );
    return $rc == RETURN_OK && $branch ne '' ? $branch : 'HEAD';
}

# Usage     : my $branch = current_branch()
# Purpose   : The branch this checkout has checked out, read now (a checkout earlier in the process shows).
# Returns   : The branch, 'HEAD' when detached, or undef outside a repository.
sub current_branch
{
    return branch_of( resolve()->{root} );
}

# Usage     : my $p = native_path('/c/Users/me/x')
# Purpose   : Writes a Git Bash path ('/c/...') as this Perl can open it: unchanged everywhere except
#             under a native Windows Perl, which gets 'C:/...'.
# Returns   : The path.
sub native_path
{
    my ($path) = @_;
    if ( $^O eq 'MSWin32' && $path =~ m{^/([a-zA-Z])(/.*)?$} ) {
        return uc($1) . ':' . ( $2 // '/' );
    }
    return $path;
}

# Usage     : my $dir = kit_dir()
# Purpose   : The one answer to where the kit is: the kit whose lib/ is $AAPP_LIB (the aapp dispatcher
#             exports it), else the installed one (installed_kit) by its real path: a link made by
#             'aapp develop' names the clone.
# Returns   : The kit folder, or undef when no kit with lib/AAPP/JSON.pm is found.
sub kit_dir
{
    if ( defined $ENV{AAPP_LIB} && $ENV{AAPP_LIB} ne '' ) {
        my $lib = native_path( $ENV{AAPP_LIB} );
        if ( -r "$lib/AAPP/JSON.pm" ) {
            return $lib =~ s{/+lib/*$}{}r;
        }
    }
    my $kit = installed_kit() // return;
    return Cwd::realpath($kit);
}

# Usage     : my $dir = installed_kit()
# Purpose   : The installed kit by the name it is installed under, links not followed, whichever kit is
#             running: the system kit, else the home kit. The name stays the same after an upgrade or
#             'aapp develop'.
# Returns   : The folder, or undef when no kit is installed.
sub installed_kit
{
    foreach my $kit ( system_kit_dir(), install_dir() ) {
        return $kit if defined $kit && -r "$kit/lib/AAPP/JSON.pm";
    }
    return;
}

# Usage     : if (system_installed()) { ... }
# Purpose   : Whether this machine has a system install: a system kit is there, whichever kit is running.
# Returns   : 1 or 0.
sub system_installed { return -r system_kit_dir() . '/lib/AAPP/JSON.pm' ? 1 : 0; }

# Usage     : my $prefix = system_prefix()
# Purpose   : The folder a system install lies under: $AAPP_SYSTEM_PREFIX when set, else /usr/local.
# Returns   : The folder.
sub system_prefix
{
    my $prefix = $ENV{AAPP_SYSTEM_PREFIX} // '';
    return $prefix ne '' ? $prefix : SYSTEM_PREFIX_DEFAULT;
}

# Usage     : my $dir = system_kit_dir()
# Purpose   : Where a system install puts the kit. Whether a kit is there is not checked.
# Returns   : The folder.
sub system_kit_dir { return system_prefix() . '/share/' . KIT_DIR_NAME; }

# Usage     : my $dir = system_bin_dir()
# Purpose   : Where a system install puts the aapp link.
# Returns   : The folder.
sub system_bin_dir { return system_prefix() . '/bin'; }

# Usage     : my $dir = sys_log_dir()
# Purpose   : The folder of a system install's log: $AAPP_SYS_LOG_DIR when set, else /var/log/aapp.
# Returns   : The folder.
sub sys_log_dir
{
    my $dir = $ENV{AAPP_SYS_LOG_DIR} // '';
    return $dir ne '' ? $dir : SYS_LOG_DIR_DEFAULT;
}

# Usage     : my ($rc, $path) = template_path('documents/plan-template.md')
# Purpose   : The one template resolver: <home>/<relative>, the home being $AAPP_TEMPLATES when set,
#             else the kit's templates/ (kit_dir). Nothing else is looked at.
# Returns   : (RETURN_OK, $path), or (RETURN_FAIL, $message) naming the path and 'aapp install'.
sub template_path
{
    my ($relative) = @_;
    my $home;
    if ( defined $ENV{AAPP_TEMPLATES} && $ENV{AAPP_TEMPLATES} ne '' ) {
        $home = $ENV{AAPP_TEMPLATES};
    }
    else {
        my $kit = kit_dir();
        $home = "$kit/templates" if defined $kit;
    }
    if ( defined $home && -f "$home/$relative" ) {
        return ( RETURN_OK, "$home/$relative" );
    }
    my $where = defined $home ? "$home/$relative" : "templates/$relative (no kit found)";
    return ( RETURN_FAIL, "[Template] $where not found. Run 'aapp install' to restore the kit's templates." );
}

# Usage     : my $home = home_dir()
# Purpose   : The user's home: $HOME, else %USERPROFILE% on Windows.
# Returns   : The folder, or undef when neither is set.
sub home_dir
{
    my $home = $ENV{HOME};
    if ( ( !defined $home || $home eq '' ) && $^O eq 'MSWin32' ) {
        $home = $ENV{USERPROFILE};
    }
    return ( defined $home && $home ne '' ) ? native_path($home) : undef;
}

# Usage     : my $dir = install_dir()
# Purpose   : Where 'aapp install' puts the kit: <data home>/aapp-kit, the data home being
#             $XDG_DATA_HOME, else <home>/.local/share. Whether a kit is there is not checked.
# Returns   : The folder, or undef when no home is known.
sub install_dir
{
    my $data = $ENV{XDG_DATA_HOME};
    if ( !defined $data || $data eq '' ) {
        my $home = home_dir() // return;
        $data = "$home/" . DATA_HOME_DEFAULT;
    }
    return native_path($data) . '/' . KIT_DIR_NAME;
}

# Usage     : my $dir = bin_dir()
# Purpose   : Where 'aapp install' puts the aapp executable: <home>/.local/bin.
# Returns   : The folder, or undef when no home is known.
sub bin_dir
{
    my $home = home_dir() // return;
    return "$home/" . BIN_HOME_DEFAULT;
}

# Usage     : my $dir = sys_conf_dir([$os])
# Purpose   : System-level main.conf directory. Redirected by $ENV{AAPP_SYS_CONF_DIR} if set.
#             Defaults per OS: Linux/BSD: /etc/aapp, Darwin: /Library/Application Support/aapp,
#             Windows: %ProgramData%\aapp.
# Returns   : Directory path string.
sub sys_conf_dir
{
    my ($os) = @_;
    return $ENV{AAPP_SYS_CONF_DIR} if defined $ENV{AAPP_SYS_CONF_DIR} && $ENV{AAPP_SYS_CONF_DIR} ne '';
    $os //= ( $^O eq 'MSWin32' ) ? 'windows' : aapp_os();
    if ( $os eq 'darwin' ) {
        return '/Library/Application Support/aapp';
    }
    if ( $os eq 'windows' ) {
        my $pd = $ENV{ProgramData} // 'C:\\ProgramData';
        return "$pd\\aapp";
    }
    return SYS_CONF_DIR_DEFAULT();
}

# Usage     : my $dir = user_conf_dir([$os])
# Purpose   : User-level main.conf directory. Redirected by $ENV{AAPP_USER_CONF_DIR} if set.
#             Defaults per OS: Linux/BSD/Darwin: $XDG_CONFIG_HOME/aapp (~/.config/aapp),
#             Windows: %APPDATA%\aapp.
# Returns   : Directory path string.
sub user_conf_dir
{
    my ($os) = @_;
    return $ENV{AAPP_USER_CONF_DIR} if defined $ENV{AAPP_USER_CONF_DIR} && $ENV{AAPP_USER_CONF_DIR} ne '';
    $os //= ( $^O eq 'MSWin32' ) ? 'windows' : aapp_os();
    if ( $os eq 'windows' ) {
        my $appdata = $ENV{APPDATA} // '';
        return $appdata ? "$appdata\\aapp" : '';
    }
    my $xdg = $ENV{XDG_CONFIG_HOME};
    return "$xdg/aapp" if defined $xdg && $xdg ne '';
    my $home = $ENV{HOME} // '';
    return "$home/" . USER_CONF_DIR_DEFAULT();
}

# Usage     : my $abs = abs_path('a/../b', '/base')
# Purpose   : Makes a path absolute against a base (default: the current directory) and folds
#             '.', '..' and repeated slashes, as strings only; nothing is resolved on disk.
# Returns   : The absolute path.
sub abs_path
{
    my ( $path, $base ) = @_;
    if ( $path !~ m{^/} ) {
        $base //= Cwd::getcwd();
        $path = "$base/$path";
    }
    my @out;
    foreach my $part ( split( m{/}, $path ) ) {
        if ( $part eq '' || $part eq '.' ) {
            next;
        }
        if ( $part eq '..' ) {
            pop @out;
            next;
        }
        push @out, $part;
    }
    return '/' . join( '/', @out );
}

# Usage     : my $real = real_path('src/link.txt')
# Purpose   : The file a write to the path lands in: abs_path, then every symbolic link followed, part
#             by part. A part that does not exist is kept as written (a new file, a dangling link).
# Returns   : The absolute path; undef for a loop (more than LINK_MAX_HOPS links).
sub real_path
{
    my ($path) = @_;
    my @todo = split( m{/}, abs_path($path) );
    my @done;
    my $hops = 0;
    while (@todo) {
        my $part = shift(@todo);
        if ( $part eq '' || $part eq '.' ) {
            next;
        }
        if ( $part eq '..' ) {
            pop @done;
            next;
        }
        my $here = '/' . join( '/', @done, $part );
        my $to   = -l $here ? readlink($here) : undef;
        if ( !defined $to ) {
            push @done, $part;
            next;
        }
        if ( ++$hops > LINK_MAX_HOPS ) {
            return;
        }
        utf8::decode($to);
        @done = () if $to =~ m{^/};
        unshift @todo, split( m{/}, $to );
    }
    return '/' . join( '/', @done );
}

# Usage     : my $rel = rel_path('/a/b', '/a/c/d')
# Purpose   : The second path relative to the first directory; both are made absolute first.
# Returns   : The relative path ('.' when they are the same).
sub rel_path
{
    my ( $from, $to ) = @_;
    my @from = grep { $_ ne '' } split( m{/}, abs_path($from) );
    my @to   = grep { $_ ne '' } split( m{/}, abs_path($to) );
    while ( @from && @to && $from[0] eq $to[0] ) {
        shift @from;
        shift @to;
    }
    my @parts = ( ('..') x scalar(@from), @to );
    if ( !@parts ) {
        return '.';
    }
    return join( '/', @parts );
}

# Usage     : my @tokens = glob_tokens('lib/**/*.pm')
# Purpose   : The one reading of a Target Files glob: '*' and '?' stay in one folder, '**' crosses
#             folders, '**/' also matches no folder, a class ([0-9], [!a], [^a]) never matches '/', a
#             '[' without its ']' is a plain character.
# Returns   : List of { re, set, [many] }: 'set' the characters taken once, or 'many' times;
#             { re, folders } for '**/'.
sub glob_tokens
{
    my ($glob) = @_;
    my @tokens;
    pos($glob) = 0;
    while ( pos($glob) < length($glob) ) {
        if ( $glob =~ m{\G(?:(?<=/)|(?<![\s\S]))\*\*/}gc ) {
            push @tokens, { re => '(?:.*/)?', folders => 1 };
        } elsif ( $glob =~ /\G\*\*/gc ) {
            push @tokens, { re => '.*', set => $ANY_CHAR, many => 1 };
        } elsif ( $glob =~ /\G\*/gc ) {
            push @tokens, { re => '[^/]*', set => $NO_SLASH, many => 1 };
        } elsif ( $glob =~ /\G\?/gc ) {
            push @tokens, { re => '[^/]', set => $NO_SLASH };
        } elsif ( $glob =~ /\G\[([!^]?+)(\][^\]]*|[^\]]+)\]/gc ) {
            push @tokens, _class_token( $1 ne '', $2 );
        } else {
            $glob =~ /\G([\s\S])/gc;
            push @tokens, { re => quotemeta($1), set => { ranges => [ [ ord($1), ord($1) ] ] } };
        }
    }
    return @tokens;
}

# Usage     : my $token = _class_token($negated, 'a-z_')
# Purpose   : The token of a bracket class: its ranges without '/' (a reversed range is empty).
# Returns   : { re, set }.
sub _class_token
{
    my ( $negated, $body ) = @_;
    my @ranges;
    while ( $body =~ /\G([\s\S])(?:-([\s\S]))?/gc ) {
        my ( $low, $high ) = ( ord($1), ord( $2 // $1 ) );
        push @ranges, grep { $_->[0] <= $_->[1] } $low <= $SLASH && $high >= $SLASH ? ( [ $low, $SLASH - 1 ], [ $SLASH + 1, $high ] ) : [ $low, $high ];
    }
    push @ranges, [ $SLASH, $SLASH ] if $negated;
    my $re = @ranges ? '[' . ( $negated ? '^' : '' ) . join( '', map { sprintf( '\x{%x}-\x{%x}', @{$_} ) } @ranges ) . ']' : '(?!)';
    return { re => $re, set => { negated => $negated ? 1 : 0, ranges => \@ranges } };
}

# Usage     : my $re = glob_to_regex('lib/**/*.pm')
# Purpose   : A Target Files glob (glob_tokens) as an anchored regex.
# Returns   : The regex source string.
sub glob_to_regex
{
    my ($glob) = @_;
    return '^' . join( '', map { $_->{re} } glob_tokens($glob) ) . '$';
}

# Usage     : if ( match_pattern_list($path, @patterns) ) { ... }
# Purpose   : Matches a repository path against Target Files patterns: exact path, a directory
#             prefix ending in '/', or a glob containing * ? or [.
# Returns   : 1 on the first match, 0 when none matches.
sub match_pattern_list
{
    my ( $target, @patterns ) = @_;
    foreach my $pattern (@patterns) {
        if ( !defined $pattern || $pattern eq '' ) {
            next;
        }
        if ( $target eq $pattern ) {
            return 1;
        }
        if ( $pattern =~ m{/$} && index( $target, $pattern ) == 0 ) {
            return 1;
        }
        if ( $pattern =~ /[*?\[]/ ) {
            my $re = glob_to_regex($pattern);
            if ( $target =~ /$re/ ) {
                return 1;
            }
        }
    }
    return 0;
}

# Usage     : if ( patterns_overlap('src/*.sh', 'src/a.sh') ) { ... }
# Purpose   : Whether one path can match both Target Files entries, each read as match_pattern_list
#             reads it. No file is looked at: files that do not exist yet count.
# Returns   : 1 or 0.
sub patterns_overlap
{
    my ( $one, $two ) = @_;
    if ( !defined $one || !defined $two || $one eq '' || $two eq '' ) {
        return 0;
    }
    if ( $one eq $two ) {
        return 1;
    }
    my ( $one_wide, $two_wide ) = map { m{/\z|[*?\[]} ? 1 : 0 } $one, $two;
    if ( !$one_wide || !$two_wide ) {
        return ( !$one_wide && match_pattern_list( $one, $two ) ) || ( !$two_wide && match_pattern_list( $two, $one ) ) ? 1 : 0;
    }
    foreach my $a_tokens ( _entry_readings($one) ) {
        foreach my $b_tokens ( _entry_readings($two) ) {
            return 1 if _tokens_meet( $a_tokens, $b_tokens );
        }
    }
    return 0;
}

# Usage     : my $name = overlap_name('src/*.sh', 'src/a.sh')
# Purpose   : What two overlapping Target Files entries (patterns_overlap) are named by: the plain path
#             when one of them is one, else the first entry.
# Returns   : The entry; undef when they do not overlap.
sub overlap_name
{
    my ( $one, $two ) = @_;
    if ( !patterns_overlap( $one, $two ) ) {
        return undef;
    }
    return $two =~ m{/\z|[*?\[]} ? $one : $two;
}

# Usage     : my @readings = _entry_readings('src/[id]/')
# Purpose   : The ways match_pattern_list reads an entry that is no plain path: as written (everything
#             below it when it ends in '/'), and as a glob.
# Returns   : List of token lists.
sub _entry_readings
{
    my ($entry) = @_;
    my @plain = map { { set => { ranges => [ [ ord($_), ord($_) ] ] } } } split( //, $entry );
    push @plain, { set => $ANY_CHAR, many => 1 } if $entry =~ m{/\z};
    return ( \@plain, ( $entry =~ /[*?\[]/ ? [ glob_tokens($entry) ] : () ) );
}

# Usage     : if ( _tokens_meet(\@a, \@b) ) { ... }
# Purpose   : Whether one text matches both token lists: both are walked together, one character at a
#             time, each pair of places visited once.
# Returns   : 1 or 0.
sub _tokens_meet
{
    my ( $a_tokens, $b_tokens ) = @_;
    my @todo = ( [ 0, 0 ] );
    my %seen = ( '0 0' => 1 );
    while (@todo) {
        my ( $a_at, $b_at ) = @{ shift(@todo) };
        my ( $a_end, @a_steps ) = _token_steps( $a_tokens, $a_at );
        my ( $b_end, @b_steps ) = _token_steps( $b_tokens, $b_at );
        if ( $a_end && $b_end ) {
            return 1;
        }
        foreach my $x (@a_steps) {
            foreach my $y (@b_steps) {
                next if $seen{"$x->[1] $y->[1]"} || !_sets_meet( $x->[0], $y->[0] );
                $seen{"$x->[1] $y->[1]"} = 1;
                push @todo, [ $x->[1], $y->[1] ];
            }
        }
    }
    return 0;
}

# Usage     : my ( $end, @steps ) = _token_steps(\@tokens, $at)
# Purpose   : What can follow at a place in a token list: a place is a token's index, or its index plus
#             a half inside the folders of a '**/'.
# Returns   : Whether the text may end here, then [ characters, next place ] pairs.
sub _token_steps
{
    my ( $tokens, $at ) = @_;
    my $i = int($at);
    my @steps;
    if ( $at != $i ) {
        return ( 0, [ $ANY_CHAR, $at ], [ $ONLY_SLASH, $i + 1 ] );
    }
    while ( $i < @{$tokens} ) {
        my $token = $tokens->[$i];
        if ( $token->{folders} ) {
            push @steps, [ $ANY_CHAR, $i + 0.5 ], [ $ONLY_SLASH, $i + 1 ];
        } elsif ( $token->{many} ) {
            push @steps, [ $token->{set}, $i ];
        } else {
            return ( 0, @steps, [ $token->{set}, $i + 1 ] );
        }
        $i++;
    }
    return ( 1, @steps );
}

# Usage     : if ( _sets_meet($set, $other) ) { ... }
# Purpose   : Whether two character sets share a character; only where a range begins or has just ended
#             can the answer change, so only those characters are tried.
# Returns   : 1 or 0.
sub _sets_meet
{
    my ( $one, $two ) = @_;
    foreach my $c ( 0, map { ( $_->[0], $_->[1] + 1 ) } @{ $one->{ranges} }, @{ $two->{ranges} } ) {
        return 1 if _set_holds( $one, $c ) && _set_holds( $two, $c );
    }
    return 0;
}

# Usage     : if ( _set_holds($set, ord('a')) ) { ... }
# Purpose   : Whether a character set holds a character.
# Returns   : 1 or 0.
sub _set_holds
{
    my ( $set, $c ) = @_;
    my $in = ( grep { $_->[0] <= $c && $c <= $_->[1] } @{ $set->{ranges} } ) ? 1 : 0;
    return $set->{negated} ? 1 - $in : $in;
}

# Usage     : my $os = aapp_os($uname_s, $proc_version_path)
# Purpose   : Names the platform: linux, wsl, darwin, windows, bsd or unknown. Both arguments
#             default to the live system, so every branch is testable.
# Returns   : The platform name.
sub aapp_os
{
    my ( $uname_s, $proc_version ) = @_;
    $uname_s      //= ( POSIX::uname() )[0];
    $proc_version //= '/proc/version';
    if ( $uname_s =~ /^Linux/ ) {
        my $fh;
        if ( -r $proc_version && open( $fh, '<', $proc_version ) ) {
            my $text = do { local $/; <$fh> };
            close($fh);
            if ( $text =~ /microsoft/i ) {
                return 'wsl';
            }
        }
        return 'linux';
    }
    if ( $uname_s =~ /^Darwin/ ) {
        return 'darwin';
    }
    if ( $uname_s =~ /^(?:MINGW|MSYS|CYGWIN)/ ) {
        return 'windows';
    }
    if ( $uname_s =~ /^(?:FreeBSD|OpenBSD|NetBSD|DragonFly)/ ) {
        return 'bsd';
    }
    return 'unknown';
}

# Usage     : my $file = scratch_path('P-12' [, $plans_dir])
# Purpose   : A plan's scratch file, <plans>/pickup/scratch/<plan-id>.md (local: pickup/* is kept out
#             of git), the plans worktree being the one given, else this repository's.
# Returns   : The file path; undef without a plans worktree.
sub scratch_path
{
    my ( $plan_id, $plans ) = @_;
    $plans //= resolve()->{plans_dir};
    return defined $plans ? "$plans/pickup/scratch/$plan_id.md" : undef;
}

# Usage     : my $file = ledger_file('issues_ledger' [, $plans_dir])
# Purpose   : A ledger's path (%LEDGER_FILES): its AAPP_LEDGER_* override (%LEDGER_ENV) when set, else
#             in the plans worktree given, else this repository's.
# Returns   : The path; undef without a plans worktree. Dies on a name %LEDGER_FILES lacks.
sub ledger_file
{
    my ( $name, $plans ) = @_;
    die "AAPP: no ledger '$name' (one of " . join( ', ', sort keys %LEDGER_FILES ) . ").\n" if !exists $LEDGER_FILES{$name} || $name =~ /^release_/;
    my $given = exists $LEDGER_ENV{$name} ? $ENV{ $LEDGER_ENV{$name} } : undef;
    return $given if defined $given && $given ne '';
    $plans //= resolve()->{plans_dir};
    return defined $plans ? "$plans/$LEDGER_FILES{$name}" : undef;
}

# Usage     : if ( is_ledger_rel('done/000-issues-archive.md') ) { ... }
# Purpose   : Whether a path below the plans worktree is a file the commit gate checks as a ledger: a
#             ledger (%LEDGER_FILES), an issues archive's overflow, a release's ledger or issues
#             archive, or pickup.md.
# Returns   : 1 or 0.
sub is_ledger_rel
{
    my ($rel) = @_;
    return 0 if !defined $rel;
    return 1 if $rel eq $PICKUP_FILE || grep { $rel eq $LEDGER_FILES{$_} } grep { !/^release_/ } keys %LEDGER_FILES;
    my $archive = $LEDGER_FILES{issues_archive} =~ s/\.md$//r;
    return 1 if index( $rel, "$archive-" ) == 0 && $rel =~ m{\A[^/]+/[^/]+\.md\z};
    my ( $top, $tag, $name, @more ) = split( m{/}, $rel );
    return $top eq 'release' && defined $name && !@more && ( $name eq $LEDGER_FILES{release_ledger} || $name eq $LEDGER_FILES{release_issues} ) ? 1 : 0;
}

# Usage     : my $rel = ledger_rel('issues_ledger')
# Purpose   : A ledger's path inside the plans worktree, as commits name it.
# Returns   : The relative path; dies on a name %LEDGER_FILES lacks.
sub ledger_rel
{
    my ($name) = @_;
    die "AAPP: no ledger '$name' (one of " . join( ', ', sort keys %LEDGER_FILES ) . ").\n" if !exists $LEDGER_FILES{$name} || $name =~ /^release_/;
    return $LEDGER_FILES{$name};
}

# Usage     : my $file = archive_ledger([$plans_dir])
# Purpose   : The archive ledger, done/000-archive-ledger.md.
# Returns   : The path; undef without a plans worktree.
sub archive_ledger { return ledger_file( 'archive_ledger', @_ ); }

# Usage     : my $file = aborted_ledger([$plans_dir])
# Purpose   : The aborted ledger, aborted/000-aborted-ledger.md.
# Returns   : The path; undef without a plans worktree.
sub aborted_ledger { return ledger_file( 'aborted_ledger', @_ ); }

# Usage     : my $file = issues_ledger([$plans_dir])
# Purpose   : The active issues, ISSUES.md.
# Returns   : The path; undef without a plans worktree.
sub issues_ledger { return ledger_file( 'issues_ledger', @_ ); }

# Usage     : my $file = issues_archive([$plans_dir])
# Purpose   : The issues archive, done/000-issues-archive.md.
# Returns   : The path; undef without a plans worktree.
sub issues_archive { return ledger_file( 'issues_archive', @_ ); }

# Usage     : my $file = issues_overflow([$plans_dir])
# Purpose   : The issues archive's overflow, done/000-issues-archive-overflow.md.
# Returns   : The path; undef without a plans worktree.
sub issues_overflow { return ledger_file( 'issues_overflow', @_ ); }

# Usage     : my $file = plans_queue([$plans_dir])
# Purpose   : The plans queue, plans_road_map.md.
# Returns   : The path; undef without a plans worktree.
sub plans_queue { return ledger_file( 'plans_queue', @_ ); }

# Usage     : my $file = issues_queue([$plans_dir])
# Purpose   : The issue work queue, issues_road_map.md.
# Returns   : The path; undef without a plans worktree.
sub issues_queue { return ledger_file( 'issues_queue', @_ ); }

# Usage     : my @files = issues_archive_files([$plans_dir])
# Purpose   : Every issues archive: the live one, its overflow files, and the release bundles' archives.
# Returns   : The paths that exist; empty without a plans worktree.
sub issues_archive_files
{
    my ($plans) = @_;
    my $file = issues_archive($plans);
    return () if !defined $file;
    my @files = grep { -f } $file;
    my $dir   = $file =~ s{/[^/]*$}{}r;
    push @files, grep { -f } sort glob("\Q$dir\E/000-issues-archive-*.md");
    my $root = $dir =~ s{/[^/]*$}{}r;
    push @files, grep { -f } sort glob("\Q$root\E/release/*/$LEDGER_FILES{release_issues}");
    return @files;
}

# ------------------------------------------------------------------------------
# Offline ledgers (the .offline worktree)
# ------------------------------------------------------------------------------

# Usage     : if ( offline_mounted() ) { ... }
# Purpose   : Tells whether the .offline worktree is there.
# Returns   : 1 when mounted, 0 otherwise.
sub offline_mounted
{
    my $dir = resolve()->{offline_dir};
    return defined $dir && -e "$dir/.git" ? 1 : 0;
}

# Usage     : my $file = offline_ledger('issues_ledger')
# Purpose   : An issue ledger's path in the .offline worktree.
# Returns   : The path; undef when the worktree is not mounted. Dies on a name %LEDGER_ENV lacks.
sub offline_ledger
{
    my ($name) = @_;
    die "AAPP: no offline ledger '$name' (one of " . join( ', ', sort keys %LEDGER_ENV ) . ").\n" if !exists $LEDGER_ENV{$name};
    return offline_mounted() ? resolve()->{offline_dir} . "/$LEDGER_FILES{$name}" : undef;
}

# Usage     : my $rc = ledger_use_offline()
# Purpose   : From here on, in this process and its children, the issue ledgers are the offline
#             worktree's (AAPP_LEDGER_*, and AAPP_LEDGER_OFFLINE set).
# Returns   : RETURN_OK, or RETURN_ERROR outside a repository.
sub ledger_use_offline
{
    my $dir = resolve()->{offline_dir};
    return RETURN_ERROR if !defined $dir;
    $ENV{ $LEDGER_ENV{$_} } = "$dir/$LEDGER_FILES{$_}" foreach keys %LEDGER_ENV;
    $ENV{AAPP_LEDGER_OFFLINE} = 1;
    return RETURN_OK;
}

# Usage     : my $file = release_ledger('v0.9.0' [, $plans_dir])
# Purpose   : A release's archive ledger, release/<tag>/000-archive-ledger.md.
# Returns   : The path; undef without a plans worktree.
sub release_ledger
{
    my ( $tag, $plans ) = @_;
    $plans //= resolve()->{plans_dir};
    return defined $plans ? "$plans/release/$tag/$LEDGER_FILES{release_ledger}" : undef;
}

# Usage     : my $file = release_issues_archive('v0.9.0' [, $plans_dir])
# Purpose   : A release's issues archive, release/<tag>/000-issues-archive.md.
# Returns   : The path; undef without a plans worktree.
sub release_issues_archive
{
    my ( $tag, $plans ) = @_;
    $plans //= resolve()->{plans_dir};
    return defined $plans ? "$plans/release/$tag/$LEDGER_FILES{release_issues}" : undef;
}

# Usage     : my @files = release_ledgers([$plans_dir])
# Purpose   : Every release's archive ledger that exists, newest first by version number (each run of
#             digits in the tag compared as a number; a tag with no digits last, by name).
# Returns   : The paths; empty without a plans worktree.
sub release_ledgers
{
    my ($plans) = @_;
    $plans //= resolve()->{plans_dir};
    return () if !defined $plans;
    my @tags = map { m{/release/([^/]+)/[^/]+$} ? $1 : () } glob( "\Q$plans\E/release/*/" . $LEDGER_FILES{release_ledger} );
    return map { release_ledger( $_, $plans ) } sort { _version_order( $b, $a ) } @tags;
}

# Usage     : my $cmp = _version_order('v0.10.0', 'v0.9.1')
# Purpose   : Orders two release tags by version number: their runs of digits compared as numbers in
#             turn; a tag with no digits before one with digits; equal numbers by name.
# Returns   : -1, 0 or 1.
sub _version_order
{
    my ( $x, $y ) = @_;
    my @a = $x =~ /([0-9]+)/g;
    my @b = $y =~ /([0-9]+)/g;
    return $x cmp $y if !@a && !@b;
    return @a ? 1 : -1 if !@a || !@b;
    foreach my $i ( 0 .. ( @a > @b ? $#a : $#b ) ) {
        my $c = ( $a[$i] // -1 ) <=> ( $b[$i] // -1 );
        return $c if $c;
    }
    return $x cmp $y;
}

# Usage     : my $dir = review_rfc_dir([$plans_dir])
# Purpose   : The local folder review RFCs live in, <plans>/pickup/scratch/review (kept out of git),
#             the plans worktree being the one given, else this repository's.
# Returns   : The directory path; undef without a plans worktree.
sub review_rfc_dir
{
    my ($plans) = @_;
    $plans //= resolve()->{plans_dir};
    return defined $plans ? "$plans/" . REVIEW_RFC_DIR : undef;
}

# Usage     : my $removed = remove_plan_rfcs('P-12' [, $plans_dir])
# Purpose   : Removes plan-bound RFC files (p<num>-*-rfc.md) for a plan id or number from
#             review_rfc_dir([$plans_dir]), leaving topic RFCs and other plans untouched.
# Returns   : Count of files unlinked.
sub remove_plan_rfcs
{
    my ( $plan_id, $plans ) = @_;
    my ($num) = ( $plan_id // '' ) =~ /^(?:[Pp]-)?([0-9]+)$/;
    return 0 if !defined $num;
    my $dir = review_rfc_dir($plans);
    return 0 if !defined $dir || !-d $dir;
    opendir( my $dh, $dir ) or return 0;
    my @targets = grep { /^p\Q$num\E-.*-rfc\.md$/ && -f "$dir/$_" } readdir($dh);
    closedir($dh);
    my $count = 0;
    foreach my $name (@targets) {
        $count++ if unlink("$dir/$name");
    }
    return $count;
}

# Usage     : my $dir = lock_path('integrate/develop')
# Purpose   : The lock directory for a name, in the repository's common git dir ('/' and ':' escaped).
# Returns   : The path, or undef outside a repository.
sub lock_path
{
    my ($name) = @_;
    my $common = resolve()->{common_dir};
    if ( !defined $common ) {
        return;
    }
    my $safe = $name =~ s{/}{%2F}gr;
    $safe =~ s{:}{%3A}g;
    return "$common/aapp_$safe.lock";
}

# Usage     : my $seconds = lock_wait()
# Purpose   : How long any lock of the kit is waited for: aapp.lockWait (a non-negative integer of
#             seconds), else DEFAULT_LOCK_WAIT; none while the .plans index lock is lent to this
#             process, since a holder may itself wait for that index.
# Returns   : The seconds.
sub lock_wait
{
    return 0 if lock_lent(PLANS_INDEX_LOCK);
    require AAPP::Config;
    my $wait = AAPP::Config::get('aapp.lockWait') // '';
    return $wait =~ /^[0-9]+$/ ? $wait + 0 : DEFAULT_LOCK_WAIT;
}

# Usage     : my $lender = lock_lent(PLANS_INDEX_LOCK)
# Purpose   : Whether another command lends this process a named lock: the lender a git hook's
#             environment names (AAPP_PLANS_INDEX_LENDER) lives and still holds it. Asked at each use:
#             a loan ends when the lender lets go.
# Returns   : The lender's PID, or 0.
sub lock_lent
{
    my ($name) = @_;
    my $lender = $ENV{AAPP_PLANS_INDEX_LENDER} // '';
    return 0 if $lender !~ /^[1-9][0-9]*$/ || $lender == $$;
    my $lock = lock_path($name) // return 0;
    my $pid  = _lock_holder($lock) // return 0;
    return $pid == $lender && holder_alive($pid) ? $pid : 0;
}

# Usage     : my $note = loan_note()
# Purpose   : Why a held lock is not waited for while the .plans index lock is lent to this process.
# Returns   : The sentence, or '' when it is not lent.
sub loan_note
{
    my $lender = lock_lent(PLANS_INDEX_LOCK) || return '';
    return "Not waited for: this command runs in a git hook of a .plans commit (PID $lender), and the holder may be waiting for that commit. Run it again after the commit.";
}

# Usage     : my $seconds = lock_max_age()
# Purpose   : The age at which a lease is taken for abandoned: LOCK_MAX_AGE, or aapp.issueFixWait (minutes)
#             plus LOCK_AGE_MARGIN when that is longer, so no lease goes stale while a fix may be waited for.
# Returns   : The seconds.
sub lock_max_age
{
    require AAPP::Config;
    my $minutes = AAPP::Config::get('aapp.issueFixWait') // '';
    $minutes = DEFAULT_ISSUE_FIX_WAIT if $minutes !~ /^[0-9]+$/;
    my $fix = $minutes * 60 + LOCK_AGE_MARGIN;
    return $fix > LOCK_MAX_AGE ? $fix : LOCK_MAX_AGE;
}

# Usage     : if ( holder_alive($pid) ) { ... }
# Purpose   : A lock holder lives: kill 0 succeeds, or fails with EPERM (a process of another user).
# Returns   : 1 or 0.
sub holder_alive
{
    my ($pid) = @_;
    if ( kill( 0, $pid ) ) {
        return 1;
    }
    return $!{EPERM} ? 1 : 0;
}

# Usage     : my ($rc, $message) = lock_acquire('integrate/develop', undef, 'develop integration' [, 'aapp.issueFixWait' [, 0.2]])
# Purpose   : Takes a named lock, waiting up to $limit seconds (default lock_wait) with steps growing from
#             $first (default LOCK_FIRST_STEP), each wait and each take-over of a gone holder's lock printed
#             as a step's warning. Re-entrant within one process. A refusal names the setting that raises
#             the limit ($key, default aapp.lockWait), or says why a loan allows no wait (loan_note).
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, $message) when still held at the limit; (RETURN_ERROR,
#             $message) outside a repository or when the lock cannot be written.
sub lock_acquire
{
    my ( $name, $limit, $label, $key, $first ) = @_;
    my $loan = loan_note();
    $limit = 0 if $loan ne '';
    $limit //= lock_wait();
    $label //= $name;
    $key   //= 'aapp.lockWait';
    my $lock = lock_path($name);
    if ( !defined $lock ) {
        return ( RETURN_ERROR, "Cannot place the $label lock: not in a git repository." );
    }
    if ( defined $held_locks{$lock} && $held_locks{$lock} == $$ ) {
        return ( RETURN_OK, '' );
    }
    my $waited = 0;
    my $step   = $first // LOCK_FIRST_STEP;
    my $grow   = $step < 1 ? $step : 1;
    while ( !mkdir($lock) ) {
        my $pid = _lock_holder($lock);
        if ( !defined $pid ) {
            my $mtime = ( stat($lock) )[9] // time();
            if ( time() - $mtime >= LOCK_STALE_SECONDS ) {
                AAPP::Logger::print_msg( RETURN_WARN, "Taking over the stale $label lock (no holder PID).", 1 );
                _remove_lock($lock);
                next;
            }
        } elsif ( !holder_alive($pid) ) {
            AAPP::Logger::print_msg( RETURN_WARN, "Taking over the stale $label lock (holder PID $pid is gone).", 1 );
            _remove_lock($lock);
            next;
        }
        if ( $waited >= $limit ) {
            my $by   = defined $pid ? " by process $pid" : '';
            my $info = _lock_info($lock);
            return ( RETURN_FAIL, "The $label lock is held$by$info. $loan" ) if $loan ne '';
            return ( RETURN_FAIL, "The $label lock is still held$by$info; waited ${waited}s (limit ${limit}s). Retry when the holder finishes, or raise the limit with 'git config $key <" . ( $key eq 'aapp.lockWait' ? 'seconds' : 'minutes' ) . ">'." );
        }
        my $by = defined $pid ? " by PID $pid" : '';
        AAPP::Logger::print_msg( RETURN_WARN, "The $label lock is held$by; waiting ${step}s (elapsed ${waited}s).", 1 );
        Time::HiRes::sleep($step);
        # Rounded, so steps of a fraction add up to a readable number.
        $waited = sprintf( '%.1f', $waited + $step ) + 0;
        $step   = sprintf( '%.1f', $step + $grow ) + 0;
    }
    my $fh;
    if ( !open( $fh, '>', "$lock/pid" ) ) {
        my $why = $!;
        _remove_lock($lock);
        return ( RETURN_ERROR, "Cannot write $lock/pid: $why" );
    }
    print {$fh} "$$\n";
    close($fh);
    $held_locks{$lock} = $$;
    return ( RETURN_OK, '' );
}

# Usage     : lock_release('integrate/develop')
# Purpose   : Removes a named lock and forgets it.
# Returns   : RETURN_OK, or RETURN_ERROR outside a repository.
sub lock_release
{
    my ($name) = @_;
    my $lock = lock_path($name);
    if ( !defined $lock ) {
        return RETURN_ERROR;
    }
    _remove_lock($lock);
    delete $held_locks{$lock};
    return RETURN_OK;
}

# Usage     : if ( lock_held('integrate/develop') ) { ... }
# Purpose   : Tells whether a named lock is held by a live process.
# Returns   : 1 when held, 0 otherwise.
sub lock_held
{
    my ($name) = @_;
    my $lock = lock_path($name);
    if ( !defined $lock || !-d $lock ) {
        return 0;
    }
    my $pid = _lock_holder($lock);
    if ( defined $pid && holder_alive($pid) ) {
        return 1;
    }
    return 0;
}

# Usage     : my $pid = _lock_holder($lock)
# Purpose   : Reads the PID written into a lock directory.
# Returns   : The PID, or undef when none is written.
sub _lock_holder
{
    my ($lock) = @_;
    my $fh;
    if ( !open( $fh, '<', "$lock/pid" ) ) {
        return;
    }
    my $pid = <$fh>;
    close($fh);
    if ( !defined $pid || $pid !~ /^(\d+)/ ) {
        return;
    }
    return $1;
}

# Usage     : my $text = _lock_info($lock)
# Purpose   : Reads the holder's description from the lock's info file, for the refusal line.
# Returns   : ' (<info>)', or '' when there is none.
sub _lock_info
{
    my ($lock) = @_;
    my $fh;
    if ( !open( $fh, '<:encoding(UTF-8)', "$lock/info" ) ) {
        return '';
    }
    my $info = do { local $/; <$fh> } // '';
    close($fh);
    chomp($info);
    if ( $info eq '' ) {
        return '';
    }
    return " ($info)";
}

# Usage     : _remove_lock($lock)
# Purpose   : Deletes a lock directory and its files.
# Returns   : 1 when the directory is gone, 0 otherwise.
sub _remove_lock
{
    my ($lock) = @_;
    foreach my $file ( glob("\Q$lock\E/*") ) {
        unlink($file);
    }
    rmdir($lock);
    if ( -d $lock ) {
        return 0;
    }
    return 1;
}

END {
    foreach my $lock ( keys %held_locks ) {
        if ( $held_locks{$lock} == $$ ) {
            _remove_lock($lock);
        }
    }
}

1;
