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
use AAPP::Util ();

our %config;
our %config_source;
our %git_config;
our $loaded = 0;

our @PLAN_STATES;
our $states_loaded = 0;

# Upper-Level Policy Allowlist (administrative policies and safety ceilings allowed in main.conf)
our %UPPER_ALLOWLIST = map { canonical_key($_) => 1 } (
    'aapp.governance',
    'aapp.governanceHandler',
    'aapp.governanceTimeout',
    'aapp.aiAttribution',
    'aapp.aiNotes',
    'aapp.fixMaxLines',
    'aapp.fixMaxFiles',
    'aapp.maxEmergencyHotfixes',
    'aapp.subjectMaxLen',
    'aapp.commitLineMaxLen',
    'aapp.bodyMaxLen',
    'aapp.quarantineIgnored',
    'aapp.logFile',
    'aapp.allowPath',
    'aapp.requireGpgSigning',
);

# Usage     : my $ok = is_allowed_upper_key('aapp.governance')
# Purpose   : Checks if a key is permitted in upper-level main.conf files.
#             Administrative policies and safety limits are allowed; local state counters are refused.
#             Any key starting with 'aapp.hook.' is also allowed.
# Returns   : 1 if allowed, 0 otherwise.
sub is_allowed_upper_key
{
    my ($key) = @_;
    my $ckey = canonical_key($key);
    return 1 if $UPPER_ALLOWLIST{$ckey};
    return 1 if $ckey =~ /^aapp\.hook\./;
    return 0;
}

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

# Usage     : my ($rc, $res) = _parse_ini_file($file, $primary_root)
# Purpose   : Parses a system or user main.conf INI file. Supports comments, [section],
#             [section "subsection"], [aapp "repo:<path>"], and dotted keys.
#             Enforces Upper-Level Policy Allowlist.
# Returns   : (RETURN_OK, { global => { key => \@vals }, repo => { key => \@vals } }), or
#             (RETURN_FAIL, $message) naming the file and line.
sub _parse_ini_file
{
    my ( $file, $primary_root ) = @_;
    my $fh;
    if ( !open( $fh, '<:encoding(UTF-8)', $file ) ) {
        return ( RETURN_FAIL, "Cannot open configuration file '$file': $!" );
    }

    my %global;
    my %repo;
    my $cur_section    = '';
    my $cur_subsection = '';
    my $line_num       = 0;

    my $norm_primary = '';
    if ( defined $primary_root && $primary_root ne '' ) {
        $norm_primary = Cwd::abs_path($primary_root) // $primary_root;
        $norm_primary =~ s{/+$}{};
    }

    while ( my $raw_line = <$fh> ) {
        $line_num++;
        chomp($raw_line);
        my $line = $raw_line;

        # Strip unquoted comments (# and ;)
        my $clean = '';
        my $in_quotes = 0;
        my $len = length($line);
        for ( my $i = 0; $i < $len; $i++ ) {
            my $char = substr( $line, $i, 1 );
            if ( $char eq '"' && ( $i == 0 || substr( $line, $i - 1, 1 ) ne '\\' ) ) {
                $in_quotes = !$in_quotes;
            }
            if ( !$in_quotes && ( $char eq '#' || $char eq ';' ) ) {
                last;
            }
            $clean .= $char;
        }

        $clean =~ s/^\s+//;
        $clean =~ s/\s+$//;
        next if $clean eq '';

        # Section header
        if ( $clean =~ /^\[\s*([a-zA-Z0-9_-]+)(?:\s+"([^"]*)")?\s*\]$/ ) {
            $cur_section    = lc($1);
            $cur_subsection = $2 // '';
            next;
        }
        elsif ( $clean =~ /^\[/ ) {
            close($fh);
            return ( RETURN_FAIL, "$file: line $line_num: malformed section header '$clean'" );
        }

        # Key = Value
        if ( $clean =~ /^([a-zA-Z0-9_.-]+)\s*=\s*(.*)$/ ) {
            my $raw_k = $1;
            my $v     = $2;

            if ( $cur_section eq '' ) {
                close($fh);
                return ( RETURN_FAIL, "$file: line $line_num: key '$raw_k' defined before any section" );
            }

            # Trim and unquote value
            $v =~ s/^\s+//;
            $v =~ s/\s+$//;
            if ( $v =~ /^"(.*)"$/ ) {
                $v = $1;
            }

            # Map section/subsection/raw_k to full key
            my $full_key;
            my $is_repo_scope = 0;

            if ( $cur_section eq 'aapp' && $cur_subsection =~ /^repo:(.+)$/ ) {
                my $target_path = $1;
                my $norm_target = Cwd::abs_path($target_path) // $target_path;
                $norm_target =~ s{/+$}{};

                if ( $norm_primary ne '' && $norm_target eq $norm_primary ) {
                    $is_repo_scope = 1;
                    $full_key = canonical_key("aapp.$raw_k");
                }
                else {
                    # Subsection for another repository; skip
                    next;
                }
            }
            elsif ( $cur_section eq 'aapp' && $cur_subsection eq '' ) {
                $full_key = canonical_key("aapp.$raw_k");
            }
            elsif ( $cur_section eq 'aapp' && $cur_subsection ne '' ) {
                $full_key = canonical_key("aapp.$cur_subsection.$raw_k");
            }
            else {
                my $sub = $cur_subsection ne '' ? ".$cur_subsection" : '';
                $full_key = canonical_key("$cur_section$sub.$raw_k");
            }

            # Enforce Upper-Level Policy Allowlist
            if ( !is_allowed_upper_key($full_key) ) {
                close($fh);
                return ( RETURN_FAIL, "[Config] $file: line $line_num: '$full_key' is not allowed in upper-level configuration." );
            }

            if ($is_repo_scope) {
                push @{ $repo{$full_key} }, $v;
            }
            else {
                push @{ $global{$full_key} }, $v;
            }
        }
        else {
            close($fh);
            return ( RETURN_FAIL, "$file: line $line_num: malformed syntax '$clean'" );
        }
    }

    close($fh);
    return ( RETURN_OK, { global => \%global, repo => \%repo } );
}

our $in_load = 0;
our $load_error;

# Set for the commands that change the system kit as root (AAPP::SystemInstall::root_run): only the system
# main.conf is read, no git is asked and no log line is written, so no file a user can write names one.
our $system_only = 0;

# Usage     : my ($rc, $message) = AAPP::Config::load()
# Purpose   : Reads configuration cascading with inverted precedence:
#             System (repo > global) > User (repo > global) > Repository (.git/config).
#             Tracks authoritative origin in %config_source. With $system_only, System alone. A main.conf
#             that cannot be read leaves no setting loaded; every later call answers its message again.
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

    # 1. Resolve repository primary root
    my $paths = $system_only ? {} : eval { AAPP::Paths::resolve() };
    my $primary_root = $system_only ? '' : ( $paths && $paths->{primary_root} ) ? $paths->{primary_root} : eval { Cwd::getcwd() };

    # 2. Read System main.conf, then User main.conf
    my %data;
    foreach my $level ( [ sys => AAPP::Paths::sys_conf_dir() ], $system_only ? () : [ user => AAPP::Paths::user_conf_dir() ] ) {
        my ( $name, $dir ) = @{$level};
        my $file = ( defined $dir && $dir ne '' ) ? "$dir/" . AAPP::Constants::CONFIG_FILE_NAME() : '';
        if ( $file eq '' || !-f $file ) {
            next;
        }
        my ( $rc, $parsed ) = _parse_ini_file( $file, $primary_root );
        if ( $rc != RETURN_OK ) {
            ( $loaded, $load_error ) = ( -1, $parsed );
            return ( RETURN_FAIL, $parsed );
        }
        $data{$name} = $parsed;
    }
    my ( $sys_data, $user_data ) = @data{qw(sys user)};

    # 4. Read Repository Git config (git config --list -z)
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

    # 5. Merge with Inverted Precedence:
    # 1. system:repo
    # 2. system:global
    # 3. user:repo
    # 4. user:global
    # 5. repository
    %config = ();
    %config_source = ();

    my %all_keys;
    if ($sys_data) {
        $all_keys{$_} = 1 for keys %{ $sys_data->{repo} };
        $all_keys{$_} = 1 for keys %{ $sys_data->{global} };
    }
    if ($user_data) {
        $all_keys{$_} = 1 for keys %{ $user_data->{repo} };
        $all_keys{$_} = 1 for keys %{ $user_data->{global} };
    }
    $all_keys{$_} = 1 for keys %repo_git;

    foreach my $k ( keys %all_keys ) {
        if ( $sys_data && exists $sys_data->{repo}{$k} ) {
            $config{$k} = $sys_data->{repo}{$k};
            $config_source{$k} = 'system:repo';
        }
        elsif ( $sys_data && exists $sys_data->{global}{$k} ) {
            $config{$k} = $sys_data->{global}{$k};
            $config_source{$k} = 'system:global';
        }
        elsif ( $user_data && exists $user_data->{repo}{$k} ) {
            $config{$k} = $user_data->{repo}{$k};
            $config_source{$k} = 'user:repo';
        }
        elsif ( $user_data && exists $user_data->{global}{$k} ) {
            $config{$k} = $user_data->{global}{$k};
            $config_source{$k} = 'user:global';
        }
        elsif ( exists $repo_git{$k} ) {
            $config{$k} = $repo_git{$k};
            $config_source{$k} = 'repository';
        }
    }

    $loaded = 1;
    return ( RETURN_OK, '' );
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
    my $v = $all->[-1];
    if ( !defined $v ) {
        return ( RETURN_OK, 1 );
    }
    my $word = lc $v;
    if ( $word eq 'true' || $word eq 'yes' || $word eq 'on' ) {
        return ( RETURN_OK, 1 );
    }
    if ( $word eq 'false' || $word eq 'no' || $word eq 'off' || $word eq '' ) {
        return ( RETURN_OK, 0 );
    }
    if ( $word =~ /^-?\d+$/ ) {
        return ( RETURN_OK, $word != 0 ? 1 : 0 );
    }
    return ( RETURN_FAIL, "$key is '$v'; it must be true or false." );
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
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, $message) when git config refuses.
sub set
{
    my ( $key, $value ) = @_;
    require AAPP::Git::Config;
    my ($rc) = AAPP::Git::Config::config_set( $key, $value );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_ERROR, "Cannot write $key with git config." );
    }
    load();
    my $ckey = canonical_key($key);
    $git_config{$ckey} = [$value];
    $config{$ckey}     = [$value];
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $message) = AAPP::Config::add('notes.rewriteRef', 'refs/notes/ai')
# Purpose   : Adds one more value to a multi-valued repository setting (--local) and to the values read by load.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, $message) when git config refuses.
sub add
{
    my ( $key, $value ) = @_;
    load();
    require AAPP::Git::Config;
    my ($rc) = AAPP::Git::Config::config_set( $key, $value, { add => 1 } );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_ERROR, "Cannot add to $key with git config." );
    }
    my $ckey = canonical_key($key);
    push @{ $git_config{$ckey} }, $value;
    $config{$ckey} = [ @{ $git_config{$ckey} } ] if ( $config_source{$ckey} // 'repository' ) eq 'repository';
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
    delete $config{$ckey};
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

# Usage     : my @v = AAPP::Config::git_get_all('aapp.hook.post-done')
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
