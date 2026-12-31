package AAPP::Config;

use strict;
use warnings;
use utf8;
use 5.026;

BEGIN {
    $INC{'AAPP/Config.pm'} = __FILE__;
}

use Cwd ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR CONFIG_FILE_NAME DEFAULT_ISSUE_TYPES ISSUE_TYPE_MAX_LEN
    DEFAULT_COMMIT_MODE DEFAULT_CHANGELOG_MODE DEFAULT_SUBJECT_MAX_LEN MIN_SUBJECT_MAX_LEN DEFAULT_ISSUE_AUTO_CLOSE);
use AAPP::Paths ();
use AAPP::Settings ();
use AAPP::Util ();

our %config;
our %config_source;
our %git_config;
our $loaded = 0;

# The values of every level by its source name, highest level first; the last is %git_config.
our @SOURCES = qw(system:repo system:global user:repo user:global repository);
our %levels;

# Set for the commands that change the machine's kit as root (AAPP::SystemInstall::root_run): only the
# system main.conf is read, no git is asked and no log line is written, so no file a user can write names one.
our $system_only = 0;

# The one setting any level turns on and none below turns off.
our $ONLY_ON_KEY = 'aapp.requireGpgSigning';

our @PLAN_STATES;
our $states_loaded = 0;

my @DEFAULT_STATES = (
    [ 'under-review',   '🟣', 'Under Review',   '🧠 Human Thought & Refinement (The Incubator)',      10 ],
    [ 'refining',       '📝', 'Refining',       '🧠 Human Thought & Refinement (The Incubator)',      10 ],
    [ 'frozen',         '🔷', 'Frozen',         '🔷 Frozen & Ready for Coding (The Greenlight Zone)', 20 ],
    [ 'in-development', '⚡', 'In Development', '⚡ In Development (Active Implementation Context)',  30 ],
    [ 'implemented',    '🏁', 'Implemented',    '🏁 Implemented (Ready for Review or Done)',          35 ],
    [ 'blocked',       '🟥', 'BLOCKED',        '🟥 Blocked (Halted on an Issue)',                    40 ],
);

# The issue statuses of an active ledger row: slug, glyph, name. The glyph is decoration; readers match the name.
my @ISSUE_STATES = (
    [ 'incubated',   '🟡', 'Incubated' ],
    [ 'planned',     '🔵', 'Planned' ],
    [ 'in-progress', '🟠', 'In Progress' ],
);

# Usage     : my $k = canonical_key('aapp.planState.Review')
# Purpose   : Writes a key as git does: section and name lowercased, a subsection kept as written.
# Returns   : The canonical key.
sub canonical_key
{
    my ($key) = @_;
    my $first = index( $key, '.' );
    my $last  = rindex( $key, '.' );
    if ( $first < 0 ) {
        return lc $key;
    }
    if ( $first == $last ) {
        return lc $key;
    }
    my $section    = substr( $key, 0, $first );
    my $subsection = substr( $key, $first + 1, $last - $first - 1 );
    my $name       = substr( $key, $last + 1 );
    return lc($section) . '.' . $subsection . '.' . lc($name);
}

# Usage     : my $file = main_conf('system')
# Purpose   : Where the main.conf of the 'system' or the 'user' lies.
# Returns   : The path, whether or not the file is there; undef without a settings folder.
sub main_conf
{
    my ($level) = @_;
    my $dir = ( $level eq 'system' ? AAPP::Paths::sys_conf_dir() : AAPP::Paths::user_conf_dir() ) // '';
    return $dir eq '' ? undef : "$dir/" . CONFIG_FILE_NAME;
}

# Usage     : my $path = checkout_path('/srv/link-to-shop/')
# Purpose   : The form a repository's path is compared and written in: its real path, no slash at the end.
# Returns   : The path as text; as given where it does not exist, '' for none.
sub checkout_path
{
    my ($path) = @_;
    return '' if ( $path // '' ) eq '';
    my $bytes = AAPP::Paths::path_bytes($path);
    my $real  = ( Cwd::realpath($bytes) // $bytes ) =~ s{(?<=.)/+\z}{}r;
    utf8::decode($real);
    return $real;
}

# Usage     : my ($rc, $parsed) = read_main_conf($file)
# Purpose   : Reads a main.conf and checks the keys that count for the current repository.
# Returns   : As parse_main_conf.
sub read_main_conf
{
    my ($file) = @_;
    open( my $fh, '<:encoding(UTF-8)', $file ) or return ( RETURN_FAIL, "Cannot open configuration file '$file': $!" );
    my $text = do { local $/; <$fh> } // '';
    close($fh);
    return parse_main_conf( $text, $file );
}

# Usage     : my ($rc, $parsed) = parse_main_conf($text, $file)
# Purpose   : The one parser of a main.conf: comments, [section], [section "subsection"],
#             [aapp "repo:<path>"], quoted values. A key no main.conf may set is refused.
# Returns   : (RETURN_OK, { sections => [{ line, repo }], entries => [{ line, key, name, value, repo,
#             indent, tail }] }), 'repo' '' for a plain section and 'line' from 0; or (RETURN_FAIL,
#             $message) naming the file and line.
sub parse_main_conf
{
    my ( $text, $file ) = @_;
    my ( @sections, @entries );
    my ( $prefix, $repo ) = ( undef, '' );
    my @lines = split( /\r?\n/, $text );
    foreach my $i ( 0 .. $#lines ) {
        my $line = $lines[$i];
        my $at   = "$file: line " . ( $i + 1 );
        if ( $line =~ /\A\s*\[/ ) {
            if ( $line !~ /\A\s*\[\s*([a-zA-Z0-9_-]+)(?:\s+"([^"]*)")?\s*\]\s*(?:[#;].*)?\z/ ) {
                return ( RETURN_FAIL, "$at: malformed section header '" . $line =~ s/\A\s+|\s+\z//gr . "'" );
            }
            my ( $section, $sub ) = ( lc($1), $2 // '' );
            $repo   = $section eq 'aapp' && $sub =~ /\Arepo:(.+)\z/ ? checkout_path($1) : '';
            $prefix = $section . ( $sub ne '' && $repo eq '' ? ".$sub" : '' );
            push @sections, { line => $i, repo => $prefix eq 'aapp' ? $repo : undef };
            next;
        }
        my ( $rc, $body, $tail ) = _scan_line($line);
        return ( RETURN_FAIL, "$at: $body" ) if $rc != RETURN_OK;
        next if $body !~ /\S/;
        if ( $body !~ /\A(\s*)([a-zA-Z0-9_.-]+)\s*=\s*(.*?)(\s*)\z/ ) {
            return ( RETURN_FAIL, "$at: malformed syntax '" . $body =~ s/\A\s+|\s+\z//gr . "'" );
        }
        my ( $indent, $name, $value, $space ) = ( $1, $2, $3, $4 );
        return ( RETURN_FAIL, "$at: key '$name' defined before any section" ) if !defined $prefix;
        if ( $value =~ /\A"((?:[^"\\]|\\["\\])*)"\z/ ) {
            $value = $1 =~ s/\\(["\\])/$1/gr;
        }
        my $key = canonical_key("$prefix.$name");
        if ( !AAPP::Settings::in_main_conf($key) && ( $repo eq '' || $repo eq checkout_path( _this_checkout() ) ) ) {
            return ( RETURN_FAIL, "$at: '$key' is not allowed in upper-level configuration." );
        }
        push @entries, { line => $i, key => $key, name => $name, value => $value, repo => $repo, indent => $indent, tail => $tail eq '' ? '' : "$space$tail" };
    }
    return ( RETURN_OK, { sections => \@sections, entries => \@entries } );
}

# Usage     : my ($rc, $body, $tail) = _scan_line($line)
# Purpose   : Splits a line of a main.conf at its comment: a '#' or ';' outside quotes. In quotes a
#             backslash stands before a quote or a backslash only.
# Returns   : (RETURN_OK, the text before, the comment or ''), or (RETURN_FAIL, $message).
sub _scan_line
{
    my ($line) = @_;
    my $body = '';
    pos($line) = 0;
    while ( pos($line) < length($line) ) {
        if ( $line =~ /\G([^"#;]+)/gc ) {
            $body .= $1;
        } elsif ( $line =~ /\G([#;].*)/gcs ) {
            return ( RETURN_OK, $body, $1 );
        } elsif ( $line =~ /\G("(?:[^"\\]|\\["\\])*")/gc ) {
            $body .= $1;
        } elsif ( $line =~ /\G"(?:[^"\\]|\\["\\])*(\\.)/gc ) {
            return ( RETURN_FAIL, "'$1' in a quoted value; a backslash stands before \" or \\ only" );
        } else {
            return ( RETURN_FAIL, 'a quote is not closed' );
        }
    }
    return ( RETURN_OK, $body, '' );
}

# Usage     : my $path = _this_checkout()
# Purpose   : The main checkout of the current repository, the current folder outside one.
# Returns   : The path; '' for root's commands, which look for no repository.
sub _this_checkout
{
    return '' if $system_only;
    my $paths = eval { AAPP::Paths::resolve() };
    return $paths && $paths->{primary_root} ? $paths->{primary_root} : Cwd::getcwd() // '';
}

our $in_load = 0;
our $load_error;

# Whether the loaded settings are those of a system install, where the system main.conf alone sets a
# guarded key.
our $guarded_apart = 0;

# Usage     : my ($rc, $message) = AAPP::Config::load()
# Purpose   : Reads every level into %levels and decides each key (settle); with $system_only the system's
#             file alone. A main.conf that cannot be read leaves no setting loaded; every later call answers
#             its message again.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) naming the file and line.
sub load
{
    if ( $loaded == 1 ) {
        return ( RETURN_OK, '' );
    }
    if ( $loaded == -1 ) {
        return ( RETURN_FAIL, $load_error );
    }
    if ($in_load) {
        return ( RETURN_FAIL, 'The settings are being read.' );
    }

    local $in_load = 1;

    # 1. The repository, and whether the guarded keys stand apart
    my $checkout = checkout_path( _this_checkout() );
    $guarded_apart = AAPP::Paths::system_installed();

    # 2. Read System main.conf, then User main.conf
    %levels = ();
    foreach my $level ( 'system', $system_only ? () : 'user' ) {
        my $file = main_conf($level) // '';
        next if $file eq '' || !-f $file;
        my ( $rc, $parsed ) = read_main_conf($file);
        if ( $rc != RETURN_OK ) {
            ( $loaded, $load_error ) = ( -1, $parsed );
            return ( RETURN_FAIL, $parsed );
        }
        foreach my $entry ( @{ $parsed->{entries} } ) {
            my $scope = $entry->{repo} eq '' ? 'global' : $entry->{repo} eq $checkout ? 'repo' : next;
            push @{ $levels{"$level:$scope"}{ $entry->{key} } }, $entry->{value};
        }
    }

    # 3. Read Repository Git config (git config --list -z)
    my %repo_git;
    my $pairs = [];
    if ( !$system_only ) {
        require AAPP::Git::Config;
        ( undef, $pairs ) = AAPP::Git::Config::config_list();
    }
    foreach my $pair ( @{$pairs} ) {
        push @{ $repo_git{ canonical_key( $pair->[0] ) } }, $pair->[1];
    }
    %git_config = map { $_ => [ @{ $repo_git{$_} } ] } keys %repo_git;

    # 4. Decide each key from the levels
    %config = ();
    %config_source = ();

    $levels{repository} = \%git_config;
    my %all_keys = map { $_ => 1 } map { keys %{$_} } values %levels;
    settle($_) foreach keys %all_keys;

    $loaded = 1;
    return ( RETURN_OK, '' );
}

# Usage     : settle($canonical_key)
# Purpose   : Decides one key from the levels: the highest that has it, for a guarded key on a system
#             install the system's alone; $ONLY_ON_KEY from any level that turns it on.
# Returns   : 1
sub settle
{
    my ($ckey) = @_;
    my @have  = grep { $levels{$_} && exists $levels{$_}{$ckey} } @SOURCES;
    my @count = $guarded_apart && AAPP::Settings::is_guarded($ckey) ? grep {/^system:/} @have : @have;
    if ( $ckey eq canonical_key($ONLY_ON_KEY) ) {
        # A value that is no boolean counts too, before a false: its reader refuses it
        my %on = map { $_ => _bool( $levels{$_}{$ckey}[-1] ) } @have;
        unshift @count, ( grep { $on{$_} } @have ), ( grep { !defined $on{$_} } @have );
    }
    delete $config{$ckey};
    delete $config_source{$ckey};
    if (@count) {
        $config{$ckey}        = $levels{ $count[0] }{$ckey};
        $config_source{$ckey} = $count[0];
    }
    return 1;
}

# Usage     : my @found = AAPP::Config::unread('aapp.integrate')
# Purpose   : The levels that set a key and are not read, since a higher one decides or the key is guarded.
# Returns   : List of [source, @values], highest level first.
sub unread
{
    my ($key) = @_;
    load();
    my $ckey = canonical_key($key);
    my $from = $config_source{$ckey} // '';
    return map { [ $_, map { $_ // '' } @{ $levels{$_}{$ckey} } ] } grep { $_ ne $from && $levels{$_} && exists $levels{$_}{$ckey} } @SOURCES;
}

# Usage     : my ($rc, $why) = _guard_refusal($key)
# Purpose   : Refuses a write of a guarded key to git config on a system install, where nobody reads it.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub _guard_refusal
{
    my ($key) = @_;
    return ( RETURN_OK, '' ) if !AAPP::Paths::system_installed() || !AAPP::Settings::is_guarded($key);
    return ( RETURN_FAIL, "$key counts from the system's " . CONFIG_FILE_NAME . " only: 'aapp config set' writes it there." );
}

# Usage     : my ($rc, $message) = AAPP::Config::check()
# Purpose   : Reads the settings and the plan status registry once, at the start of a run, so what is
#             wrong with them is said once: a main.conf that cannot be read fails, an adopter status
#             tuple that is skipped warns.
# Returns   : (RETURN_OK, ''), (RETURN_WARN, $message) or (RETURN_FAIL, $message).
sub check
{
    my ( $rc, $message ) = load();
    if ( $rc != RETURN_OK ) {
        return ( $rc, $message );
    }
    return plan_states_load();
}

# Usage     : my $src = AAPP::Config::source('aapp.governance')
# Purpose   : Returns the authoritative origin of a key:
#             'system:repo', 'system:global', 'user:repo', 'user:global', 'repository',
#             or undef when the key is unset.
# Returns   : Source string or undef.
sub source
{
    my ($key) = @_;
    load();
    return $config_source{ canonical_key($key) };
}

# Usage     : AAPP::Config::reset()
# Purpose   : Clears loaded configuration cache for testing isolation.
# Returns   : 1
sub reset
{
    %config        = ();
    %config_source = ();
    %git_config    = ();
    %levels        = ();
    $loaded        = 0;
    AAPP::Git::Config::forget() if defined &AAPP::Git::Config::forget;
    @PLAN_STATES   = ();
    $states_loaded = 0;
    return 1;
}

# Usage     : my $v = AAPP::Config::get('aapp.logFile')
# Purpose   : Returns the last value of a key, as git does for single-valued keys.
# Returns   : The value ('' for a key without a value), or undef when unset.
sub get
{
    my ($key) = @_;
    load();
    my $all = $config{ canonical_key($key) };
    if ( !defined $all ) {
        return;
    }
    return $all->[-1] // '';
}

# Usage     : my @v = AAPP::Config::get_all('aapp.allowPath')
# Purpose   : Returns every value of a multi-valued key, in config order.
# Returns   : List of values; empty when unset.
sub get_all
{
    my ($key) = @_;
    load();
    my $all = $config{ canonical_key($key) };
    if ( !defined $all ) {
        return ();
    }
    return map { $_ // '' } @{$all};
}

# Usage     : my ($rc, $n) = AAPP::Config::get_int('aapp.statusOutputWidth', 85, 40)
# Purpose   : Returns a whole-number setting, its default when unset; a value below $min or not a number is an error.
# Returns   : (RETURN_OK, $value), or (RETURN_FAIL, $message) naming the key.
sub get_int
{
    my ( $key, $default, $min ) = @_;
    my $v = get($key);
    if ( !defined $v ) {
        return ( RETURN_OK, $default );
    }
    if ( $v !~ /^\d+$/ || ( defined $min && $v < $min ) ) {
        my $limit = defined $min ? " of at least $min" : '';
        return ( RETURN_FAIL, "$key is '$v'; it must be a whole number$limit." );
    }
    return ( RETURN_OK, $v );
}

# Usage     : my $mode = commit_mode()
# Purpose   : 'microcommits' when aapp.commitMode says so, else 'atomic' (one setting for every plan).
# Returns   : The mode.
sub commit_mode
{
    my $mode = get('aapp.commitMode') // DEFAULT_COMMIT_MODE;
    return $mode eq 'microcommits' ? 'microcommits' : 'atomic';
}

# Usage     : my $mode = changelog_mode()
# Purpose   : 'commit' when aapp.changelogMode says so, else 'plan'.
# Returns   : The mode.
sub changelog_mode
{
    my $mode = get('aapp.changelogMode') // DEFAULT_CHANGELOG_MODE;
    return $mode eq 'commit' ? 'commit' : 'plan';
}

# Usage     : my ($rc, $max) = subject_max_len()
# Purpose   : The most characters a commit subject may have: aapp.subjectMaxLen, default 72, at least 1.
# Returns   : (RETURN_OK, $max), or (RETURN_FAIL, $message) naming the key.
sub subject_max_len
{
    return get_int( 'aapp.subjectMaxLen', DEFAULT_SUBJECT_MAX_LEN, MIN_SUBJECT_MAX_LEN );
}

# Usage     : my ($rc, $on) = AAPP::Config::get_bool('aapp.docs', 1)
# Purpose   : Returns a boolean setting as git reads it (true/yes/on/non-zero, false/no/off/0/empty),
#             its default when unset; any other value is an error.
# Returns   : (RETURN_OK, 1 or 0), or (RETURN_FAIL, $message) naming the key.
sub get_bool
{
    my ( $key, $default ) = @_;
    load();
    my $all = $config{ canonical_key($key) };
    if ( !defined $all ) {
        return ( RETURN_OK, $default );
    }
    my $on = _bool( $all->[-1] );
    return defined $on ? ( RETURN_OK, $on ) : ( RETURN_FAIL, "$key is '$all->[-1]'; it must be true or false." );
}

# Usage     : my $on = _bool('yes')
# Purpose   : A boolean value as git reads it; a key written without a value is on.
# Returns   : 1 or 0; undef for any other text.
sub _bool
{
    my ($value) = @_;
    my $word = lc( $value // 'true' );
    return 1 if $word =~ /\A(?:true|yes|on)\z/;
    return 0 if $word =~ /\A(?:false|no|off|)\z/;
    return $word =~ /\A-?[0-9]+\z/ ? ( $word != 0 ? 1 : 0 ) : undef;
}

# Usage     : my ($rc, $on) = AAPP::Config::issue_auto_close()
# Purpose   : Whether an unattended runner may close a reviewed issue fix itself: aapp.issueAutoClose,
#             off when unset. aapp issue close does not read it.
# Returns   : (RETURN_OK, 1 or 0), or (RETURN_FAIL, $message) naming the key.
sub issue_auto_close
{
    return get_bool( 'aapp.issueAutoClose', DEFAULT_ISSUE_AUTO_CLOSE );
}

# Usage     : my ($rc, $types) = AAPP::Config::issue_types()
# Purpose   : The project's issue types from aapp.issueTypes, a space-separated list in its own letters
#             (DEFAULT_ISSUE_TYPES when unset); each word one snake word of at most ISSUE_TYPE_MAX_LEN.
# Returns   : (RETURN_OK, \@types), or (RETURN_FAIL, $message) naming the setting.
sub issue_types
{
    my $value = get('aapp.issueTypes') // DEFAULT_ISSUE_TYPES;
    my @types = split( ' ', $value );
    if ( !@types ) {
        return ( RETURN_FAIL, "aapp.issueTypes is '$value'; it must list at least one type." );
    }
    foreach my $type (@types) {
        my ( $rc, $why ) = AAPP::Util::snake_word( $type, $type, ISSUE_TYPE_MAX_LEN );
        if ( $rc != RETURN_OK ) {
            return ( RETURN_FAIL, "aapp.issueTypes is '$value'; $why." );
        }
    }
    return ( RETURN_OK, \@types );
}

# Usage     : my ($rc, $message) = AAPP::Config::set('aapp.planId', 128)
# Purpose   : Writes a repository setting into the repository's own config (--local, never a user or
#             system level) and updates the values read by load.
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, $message) for a guarded key on a system install,
#             (RETURN_ERROR, $message) when git config refuses.
sub set
{
    my ( $key, $value ) = @_;
    my ( $rc, $why ) = _guard_refusal($key);
    return ( $rc, $why ) if $rc != RETURN_OK;
    require AAPP::Git::Config;
    ($rc) = AAPP::Git::Config::config_set( $key, $value );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_ERROR, "Cannot write $key with git config." );
    }
    load();
    my $ckey = canonical_key($key);
    $git_config{$ckey} = [$value];
    settle($ckey);
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $message) = AAPP::Config::add('notes.rewriteRef', 'refs/notes/ai')
# Purpose   : Adds one more value to a multi-valued repository setting (--local) and to the values read by load.
# Returns   : As set.
sub add
{
    my ( $key, $value ) = @_;
    load();
    my ( $rc, $why ) = _guard_refusal($key);
    return ( $rc, $why ) if $rc != RETURN_OK;
    require AAPP::Git::Config;
    ($rc) = AAPP::Git::Config::config_set( $key, $value, { add => 1 } );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_ERROR, "Cannot add to $key with git config." );
    }
    my $ckey = canonical_key($key);
    push @{ $git_config{$ckey} }, $value;
    settle($ckey);
    return ( RETURN_OK, '' );
}

# Usage     : my $rc = AAPP::Config::unset('aapp.offlineOnly')
# Purpose   : Removes a repository setting from the repository's own config (--local); unset already is fine.
# Returns   : RETURN_OK.
sub unset
{
    my ($key) = @_;
    require AAPP::Git::Config;
    my ($rc) = AAPP::Git::Config::config_unset($key);
    load();
    my $ckey = canonical_key($key);
    delete $git_config{$ckey};
    settle($ckey);
    return RETURN_OK;
}

# Usage     : my $v = AAPP::Config::git_get('core.hooksPath')
# Purpose   : A setting as git alone holds it (git config --get: any git level, no main.conf), for keys
#             git or a seeding step reads as git does.
# Returns   : The last value ('' for a key without a value), or undef when unset.
sub git_get
{
    my ($key) = @_;
    my @all = git_get_all($key);
    return @all ? $all[-1] : undef;
}

# Usage     : my @v = AAPP::Config::git_get_all('remote.origin.url')
# Purpose   : Every value git holds for a key (git config --get-all), in config order, no main.conf.
# Returns   : List of values; empty when unset.
sub git_get_all
{
    my ($key) = @_;
    load();
    my $all = $git_config{ canonical_key($key) };
    return defined $all ? map { $_ // '' } @{$all} : ();
}

# Usage     : AAPP::Config::override('aapp.integrate' => 'ff', 'aapp.docs' => 'false')
# Purpose   : Sets values in the loaded settings only, for this process: no git config, no write.
#             For tests (Tests.pm's config option), which run each call in its own process.
# Returns   : RETURN_OK
sub override
{
    my (%pairs) = @_;
    load();
    foreach my $key ( keys %pairs ) {
        my $ckey = canonical_key($key);
        $git_config{$ckey}    = [ $pairs{$key} ];
        $config{$ckey}        = [ $pairs{$key} ];
        $config_source{$ckey} = 'repository';
    }
    return RETURN_OK;
}

# Usage     : my @names = AAPP::Config::remotes()
# Purpose   : The repository's remotes, from the remote.<name>.url settings.
# Returns   : The names, sorted as 'git remote' lists them.
sub remotes
{
    load();
    my @names = sort map { /^remote\.(.+)\.url$/ ? $1 : () } keys %git_config;
    return @names;
}

# Usage     : my $url = AAPP::Config::remote_url('origin')
# Purpose   : A remote's URL as 'git remote get-url' gives it: remote.<name>.url with the longest
#             url.<base>.insteadOf prefix rewritten.
# Returns   : The URL, or undef when the remote has none.
sub remote_url
{
    my ($name) = @_;
    my $url = git_get("remote.$name.url");
    if ( !defined $url || $url eq '' ) {
        return;
    }
    my ( $best, $base ) = ( '', undef );
    foreach my $ckey ( keys %git_config ) {
        if ( $ckey !~ /^url\.(.+)\.insteadof$/ ) {
            next;
        }
        my $to = $1;
        foreach my $from ( @{ $git_config{$ckey} } ) {
            if ( defined $from && length($from) > length($best) && index( $url, $from ) == 0 ) {
                ( $best, $base ) = ( $from, $to );
            }
        }
    }
    return defined $base ? $base . substr( $url, length($best) ) : $url;
}

# Usage     : my @keys = AAPP::Config::keys_with_prefix('aapp.planState.')
# Purpose   : Lists the keys that start with a prefix, for registries such as aapp.planState.*.
# Returns   : Sorted list of canonical keys.
sub keys_with_prefix
{
    my ($prefix) = @_;
    load();
    my $want = canonical_key( $prefix . 'x' );
    $want = substr( $want, 0, length($want) - 1 );
    my @keys = sort grep { index( $_, $want ) == 0 } keys %config;
    return @keys;
}

# Usage     : my ($rc, $message) = plan_states_load()
# Purpose   : Builds the plan status registry once: the kit's five states, then aapp.planState.<slug>
#             tuples (<emoji>|<name>|<heading>|<rank>); a known slug is replaced in place, a new one
#             appended, a malformed one skipped.
# Returns   : (RETURN_OK, ''), or (RETURN_WARN, $message) naming each skipped tuple, on the call that builds it.
sub plan_states_load
{
    if ($states_loaded) {
        return ( RETURN_OK, '' );
    }
    my @skipped;
    @PLAN_STATES = ();
    foreach my $d (@DEFAULT_STATES) {
        push @PLAN_STATES, { slug => $d->[0], emoji => $d->[1], name => $d->[2], heading => $d->[3], rank => $d->[4] };
    }
    foreach my $key ( keys_with_prefix('aapp.planState.') ) {
        my $slug = substr( $key, rindex( $key, '.' ) + 1 );
        foreach my $tuple ( get_all($key) ) {
            my ( $rc, $state ) = _plan_state_from_tuple( $key, $slug, $tuple );
            if ( $rc != RETURN_OK ) {
                push @skipped, $state;
                next;
            }
            my ($known) = grep { $_->{slug} eq $slug } @PLAN_STATES;
            if ( defined $known ) {
                %{$known} = %{$state};
            } else {
                push @PLAN_STATES, $state;
            }
        }
    }
    $states_loaded = 1;
    if (@skipped) {
        return ( RETURN_WARN, join( "\n", @skipped ) );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $state) = _plan_state_from_tuple($key, $slug, $tuple)
# Purpose   : Checks one adopter tuple; a malformed one is skipped, never fatal.
# Returns   : (RETURN_OK, {slug, emoji, name, heading, rank}), or (RETURN_WARN, $message) when malformed.
sub _plan_state_from_tuple
{
    my ( $key, $slug, $tuple ) = @_;
    my @fields = split( /\|/, $tuple, -1 );
    if ( @fields != 4 ) {
        return ( RETURN_WARN, "Plan state '$key' skipped: expected 4 fields (<emoji>|<name>|<heading>|<rank>), got " . scalar(@fields) . '.' );
    }
    my ( $emoji, $name, $heading, $rank ) = @fields;
    if ( $emoji eq '' || $name eq '' || $heading eq '' ) {
        return ( RETURN_WARN, "Plan state '$key' skipped: emoji, name and heading must all be non-empty." );
    }
    if ( $rank !~ /^\d+$/ ) {
        return ( RETURN_WARN, "Plan state '$key' skipped: rank '$rank' is not a whole number." );
    }
    return ( RETURN_OK, { slug => $slug, emoji => $emoji, name => $name, heading => $heading, rank => $rank } );
}

# Usage     : my $value = plan_state_field('frozen', 'emoji')
# Purpose   : Reads one field (emoji, name, heading, rank) of a registered status.
# Returns   : The value, or undef for an unknown slug or field.
sub plan_state_field
{
    my ( $slug, $field ) = @_;
    plan_states_load();
    my ($state) = grep { $_->{slug} eq $slug } @PLAN_STATES;
    if ( !defined $state ) {
        return;
    }
    return $state->{$field};
}

# Usage     : my $slug = plan_state_for_status_line($line)
# Purpose   : Resolves a Status line to a slug by the status NAME, never the emoji; tolerates a
#             leading * or -, bold markers, spacing and trailing text.
# Returns   : The slug, or undef when the line has no known status.
sub plan_state_for_status_line
{
    my ($line) = @_;
    my $at = index( $line, '**Status:**' );
    if ( $at < 0 ) {
        return;
    }
    return plan_state_for_status( substr( $line, $at + length('**Status:**') ) );
}

# Usage     : my $slug = plan_state_for_status('⚡ In Development (since …)')
# Purpose   : Resolves a Status value to a slug by the status NAME, never the emoji; trailing text is
#             allowed.
# Returns   : The slug, or undef when the value names no known status.
sub plan_state_for_status
{
    my ($value) = @_;
    plan_states_load();
    foreach my $state (@PLAN_STATES) {
        if ( ( $value // '' ) =~ /\Q$state->{name}\E(?:\s|\z)/ ) {
            return $state->{slug};
        }
    }
    return;
}

# Usage     : my $line = status_line_of_lines(@lines)
# Purpose   : The doc header's Status line of a plan given as lines, as AAPP::Doc::Head writes it.
# Returns   : The line without its newline, or undef when there is none (or the lines are refused).
sub status_line_of_lines
{
    my (@lines) = @_;
    require AAPP::Doc::Head;
    my $text = join( '', map { substr( $_, -1 ) eq "\n" ? $_ : "$_\n" } @lines );
    my ( $rc, $doc ) = AAPP::Doc::Head->from_text( $text, '' );
    return if $rc != RETURN_OK;
    return _status_line( $doc->header('Status') );
}

# Usage     : my $line = _status_line($value)
# Purpose   : The Status line for a doc header's Status value.
# Returns   : The line without its ending, or undef when the value is missing or empty.
sub _status_line
{
    my ($value) = @_;
    return defined $value && $value ne '' ? "* **Status:** $value" : undef;
}

# Usage     : my @lines = _read_lines($file)
# Purpose   : Reads a text file as UTF-8 ('-' reads STDIN).
# Returns   : (RETURN_OK, @lines), or (RETURN_ERROR, $message) when the file cannot be read.
sub _read_lines
{
    my ($file) = @_;
    if ( $file eq '-' ) {
        my @lines = <STDIN>;
        return ( RETURN_OK, @lines );
    }
    my $fh;
    if ( !open( $fh, '<:encoding(UTF-8)', $file ) ) {
        return ( RETURN_ERROR, "Cannot read $file: $!" );
    }
    my @lines = <$fh>;
    close($fh);
    return ( RETURN_OK, @lines );
}

# Usage     : my $line = plan_status_line($file)
# Purpose   : The one reader of a plan's Status line: its document's Status value ('-' reads STDIN).
# Returns   : The line, or undef when the file has none or cannot be read.
sub plan_status_line
{
    my ($file) = @_;
    if ( $file eq '-' ) {
        my ( $rc, @lines ) = _read_lines($file);
        return $rc == RETURN_OK ? status_line_of_lines(@lines) : undef;
    }
    require AAPP::Doc::Head;
    return _status_line( AAPP::Doc::Head->plan_doc($file)->header('Status') );
}

# Usage     : my $text = plan_status_text($file)
# Purpose   : The status as written after **Status:**, for messages.
# Returns   : The text, or '' when there is no Status line.
sub plan_status_text
{
    my ($file) = @_;
    my $line = plan_status_line($file);
    if ( !defined $line ) {
        return '';
    }
    my $text = substr( $line, index( $line, '**Status:**' ) + length('**Status:**') );
    $text =~ s/^\s+//;
    return $text;
}

# Usage     : my $slug = plan_status_slug($file)
# Purpose   : The registry slug of a plan's status.
# Returns   : The slug, or undef when the line is missing or names no known status.
sub plan_status_slug
{
    my ($file) = @_;
    my $line = plan_status_line($file);
    if ( !defined $line ) {
        return;
    }
    return plan_state_for_status_line($line);
}

# Usage     : if ( plan_status_is($file, 'frozen', 'in-development') ) { ... }
# Purpose   : Tells whether a plan's status is one of the given slugs.
# Returns   : 1 when it is, 0 otherwise.
sub plan_status_is
{
    my ( $file, @wanted ) = @_;
    my $slug = plan_status_slug($file);
    if ( !defined $slug ) {
        return 0;
    }
    foreach my $want (@wanted) {
        if ( $slug eq $want ) {
            return 1;
        }
    }
    return 0;
}

# Usage     : my $text = plan_status_render('frozen')
# Purpose   : '<emoji> <name>', as a Status line and messages show a status.
# Returns   : The text, or undef for an unknown slug.
sub plan_status_render
{
    my ($slug) = @_;
    my $emoji = plan_state_field( $slug, 'emoji' );
    my $name  = plan_state_field( $slug, 'name' );
    if ( !defined $emoji || !defined $name ) {
        return;
    }
    return "$emoji $name";
}

# Usage     : my $text = issue_status_render('planned')
# Purpose   : An issue's Status cell as the ledger writes it: '<glyph> `<name>`'.
# Returns   : The text, or undef for an unknown slug.
sub issue_status_render
{
    my ($slug) = @_;
    my ($state) = grep { $_->[0] eq ( $slug // '' ) } @ISSUE_STATES;
    if ( !defined $state ) {
        return;
    }
    return "$state->[1] `$state->[2]`";
}

# Usage     : my $slug = issue_state_for_cell($cell)
# Purpose   : Resolves an issue's Status cell to a slug by the status name, never the glyph.
# Returns   : The slug, or undef when the cell names no known status.
sub issue_state_for_cell
{
    my ($cell) = @_;
    foreach my $state (@ISSUE_STATES) {
        if ( ( $cell // '' ) =~ /(?:^|[\s`])\Q$state->[2]\E(?:[\s`]|\z)/ ) {
            return $state->[0];
        }
    }
    return;
}

# Usage     : my ($rc, $message) = plan_set_status($file, 'in-development')
# Purpose   : The one writer of a plan's Status line, from the registry. An unknown slug or a plan
#             without a Status line is refused and nothing is written.
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, $message) when refused; (RETURN_ERROR, $message) when the
#             file cannot be read or written.
sub plan_set_status
{
    my ( $file, $slug ) = @_;
    my $text = plan_status_render($slug);
    if ( !defined $text ) {
        return ( RETURN_FAIL, "Unknown status '$slug'." );
    }
    require AAPP::Plan;
    my $missing = 0;
    my ( $rc, $message ) = AAPP::Plan::plan_edit(
        $file,
        sub {
            my ($doc) = @_;
            if ( !$doc->set_header( 'Status', $text ) ) {
                $missing = 1;
                return 0;
            }
            return 1;
        }
    );
    if ($missing) {
        my $name = $file =~ s{.*/}{}r;
        return ( RETURN_FAIL, "$name has no Status line." );
    }
    return ( $rc, $message // '' );
}

# Usage     : my @headings = plan_state_sections()
# Purpose   : The matrix section headings, unique, by rank; ties keep registry order.
# Returns   : List of headings.
sub plan_state_sections
{
    plan_states_load();
    my @order = sort { $PLAN_STATES[$a]{rank} <=> $PLAN_STATES[$b]{rank} || $a <=> $b } 0 .. $#PLAN_STATES;
    my %seen;
    my @headings;
    foreach my $i (@order) {
        my $heading = $PLAN_STATES[$i]{heading};
        if ( !$seen{$heading}++ ) {
            push @headings, $heading;
        }
    }
    return @headings;
}

# Usage     : my @slugs = plan_state_slugs('🧠 Human Thought & Refinement (The Incubator)')
# Purpose   : The statuses listed under a matrix section heading, in registry order.
# Returns   : List of slugs; empty for a heading no status has.
sub plan_state_slugs
{
    my ($heading) = @_;
    plan_states_load();
    return map { $_->{slug} } grep { $_->{heading} eq ( $heading // '' ) } @PLAN_STATES;
}

1;
