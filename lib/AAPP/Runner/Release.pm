package AAPP::Runner::Release;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Path     ();
use IO::Handle     ();
use POSIX          ();
use AAPP::CommitEngine ();
use AAPP::Config       ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR DEFAULT_PROTECTED_BRANCHES);
use AAPP::HookDispatcher ();
use AAPP::JSON           ();
use AAPP::Logger         ();
use AAPP::Paths          ();
use AAPP::Plan           ();
use AAPP::Runner         ();
use AAPP::Runner::Init   ();
use AAPP::State          ();
use AAPP::Util           ();
use AAPP::Git            ();
use AAPP::Git::Refs      ();
use AAPP::Git::History   ();
use AAPP::Git::Index     ();
use AAPP::Git::Tree      ();
use AAPP::Git::Remote    ();

# The bare tokens of 'aapp release'.
our @OPTIONS = qw(unverified yes check push no-archive no-changelog);

# A release version: two or three numbers, an optional 'v', an optional suffix of at most 30 characters.
our $VERSION_RE = qr/^v?[0-9]+\.[0-9]+(?:\.[0-9]+)?(?:[.-][a-zA-Z0-9_.-]{1,30})?$/;

# The bump tokens.
our @BUMPS = qw(patch minor major);

# The refusal a release step kept for the run's result.
our $REFUSAL = '';

# 'release <version-or-bump> [ check ] [ yes ] [ push ] [ unverified ] [ no-archive ] [ no-changelog ]'
our %SPEC = (
    verb    => 'release',
    targets => [ { name => 'version-or-bump', count => 'one', check => \&version_or_bump } ],
    tokens  => \@OPTIONS,
    texts   => 0,
);

# The release document's schema version and the version asked for when there is no release yet.
our $SCHEMA_VERSION  = '1.0.0';
our $INITIAL_VERSION = 'v1.0.0';

# The rule printed around the simulation and the publication advice.
our $RULE = '═' x 76;

# Usage     : AAPP::Runner::Release->run(<version-or-bump> [check] [yes] [push] [unverified] [no-archive] [no-changelog])
# Purpose   : 'aapp release': Phase A checks the trees, the test command, the pre-release gate, the
#             changelog, the reachability of the done plans' commits and branch parity, then prints the
#             simulation; Phase B, after confirmation, runs the on-release hook, rolls up the changelog,
#             bundles the done plans and issue archive into .plans/release/<tag>/, rolls the master
#             ledger, merges into the release branch and tags; a failure there rolls all back. Prints
#             its steps; the simulation is the view, shown before the confirmation prompt.
# Returns   : The result: the release document (tag, version, bump, ...) with its outcome (simulated,
#             not-confirmed, released) and whether it was pushed; a refusal when refused or a step fails.
sub run
{
    my ( $class, @args ) = @_;
    my ( $a_rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $a_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %opt = map { ( $_ => 1 ) } keys %{ $parsed->{tokens} };
    $opt{json} = $AAPP::Runner::global_json ? 1 : 0;
    $REFUSAL = '';
    my $r = _context( \%opt, $parsed->{targets}[0] ) // return AAPP::Runner::refusal($REFUSAL);
    phase_a($r) or return AAPP::Runner::refusal($REFUSAL);
    if ( $opt{check} ) {
        return _result( $r, 'simulated', 1, 'Pre-flight simulation completed successfully. Zero mutations applied.' );
    }
    if ( !$opt{yes} ) {
        my ( $c_rc, $yes ) = AAPP::Logger::confirm( "Proceed with release $r->{tag}?", 0, @{ $r->{view} } );
        if ( $c_rc != RETURN_OK ) {
            return _result( $r, 'not-confirmed', 1, "Non-interactive session: pass 'yes' bare token to proceed with mutations." );
        }
        $r->{view} = [];
        if ( !$yes ) {
            return _result( $r, 'not-confirmed', 1, 'Release cancelled by user.' );
        }
    }
    my $snap = _snapshot($r);
    my $ok   = eval { phase_b($r) };
    if ( !$ok ) {
        AAPP::Logger::print_msg( RETURN_ERROR, "$@" =~ s/\n+\z//r, 1 ) if $@;
        rollback( $r, $snap );
        return AAPP::Runner::refusal("Release $r->{tag} aborted; the repository is restored.");
    }
    my $message = publish($r);
    my $post = _payload( $r, 'post-release', commitSha => $r->{head} );
    AAPP::HookDispatcher::dispatch_hook( 'post-release', $post, $r->{root} );
    return _result( $r, 'released', 0, $message );
}

# Usage     : my ( $rc, $message ) = _plans_from_ledger($r)
# Purpose   : The release's plans from the archive ledger's Current Unreleased Cycle, oldest first, into
#             $r->{plans_out}: each row's id, file, date, commit, issue, summary and link; the file in
#             done/ when it is there (a hook may have moved it out). A done/ plan no row names refuses.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, why).
sub _plans_from_ledger
{
    my ($r) = @_;
    require AAPP::Ledger::Archive;
    my @rows = eval { AAPP::Ledger::Archive::plans( AAPP::Paths::archive_ledger( $r->{plans} ) ) };
    return ( RETURN_FAIL, ( $@ =~ s/^AAPP: //r =~ s/\n+\z//r ) ) if $@;
    my %listed;
    foreach my $row (@rows) {
        my $file = "$r->{plans}/done/$row->{file}";
        $listed{ $row->{file} } = 1;
        push @{ $r->{plans_out} },
            {
            id        => $row->{plan_id},
            name      => $row->{file},
            file      => ( -f $file ? $file : undef ),
            done_date => $row->{date},
            sha       => $row->{commit},
            issue     => $row->{target_issue},
            summary   => $row->{summary},
            link      => $row->{link},
            slug      => $row->{file} =~ s/\.md$//r =~ s/^[pP]-?[0-9]+-//r,
            };
    }
    my @extra = sort grep { !/^000-/ && !$listed{$_} } map { File::Basename::basename($_) } glob("$r->{plans}/done/*.md");
    return ( RETURN_FAIL, 'done/ plans missing from done/000-archive-ledger.md: ' . join( ', ', @extra ) ) if @extra;
    return ( RETURN_OK, '' );
}

# Usage     : my $ok = version_or_bump('1.2.0')
# Purpose   : The target check of <version-or-bump>: a bump token (patch, minor, major) or a version
#             ($VERSION_RE); silent.
# Returns   : 1 or 0.
sub version_or_bump
{
    my ($given) = @_;
    return ( grep { $_ eq $given } @BUMPS ) || $given =~ $VERSION_RE ? 1 : 0;
}

# Usage     : return _result($r, 'simulated', $in_flight [, $message])
# Purpose   : The result of a release run: the release document, its outcome and whether it was pushed;
#             the view not yet shown; RETURN_WARN when a step warned.
# Returns   : { rc, message, data, view }.
sub _result
{
    my ( $r, $outcome, $in_flight, $message ) = @_;
    my $data = document( $r, $in_flight );
    AAPP::JSON::set_key( $data, 'outcome', $outcome );
    AAPP::JSON::set_key( $data, 'pushed', $outcome eq 'released' && $r->{opt}{push} ? $AAPP::JSON::true : $AAPP::JSON::false );
    return { rc => $r->{warned} ? RETURN_WARN : RETURN_OK, message => $message // '', data => $data, view => $r->{view} // [] };
}

# Usage     : my $r = _context(\%opt, $version_arg)
# Purpose   : The release's facts: root, plans folder, tag prefix, previous and target versions, bump,
#             branches and topology, signing, head and date.
# Returns   : The context hash, or undef after an error line.
sub _context
{
    my ( $opt, $version_arg ) = @_;
    my $root = AAPP::Paths::resolve()->{root};
    if ( !defined $root ) {
        _refuse('Not inside a Git repository.');
        return;
    }
    my $prefix = AAPP::Config::get('aapp.tagPrefix') // 'v';
    my ( undef, $prev_tag ) = AAPP::Git::Refs::latest_tag();
    my $prev = '';
    if ( $prev_tag ne '' ) {
        $prev = ( substr( $prev_tag, 0, length($prefix) ) eq $prefix ? substr( $prev_tag, length($prefix) ) : $prev_tag ) =~ s/^v//r;
    } elsif ( ( my $initial = AAPP::Config::get('aapp.initialVersion') // '' ) ne '' ) {
        $prev     = $initial =~ s/^v//r;
        $prev_tag = "$prefix$prev";
    }
    my ( $raw, $bump );
    if ( grep { $_ eq $version_arg } @BUMPS ) {
        if ( $prev eq '' ) {
            my ( $a_rc, $given ) = AAPP::Logger::ask("Enter initial release version [default: $INITIAL_VERSION]: ");
            if ( $a_rc != RETURN_OK ) {
                _refuse("No previous release tag found. Specify an explicit version or set 'git config aapp.initialVersion <ver>'.");
                return;
            }
            $raw  = ( $given eq '' ? $INITIAL_VERSION : $given ) =~ s/^v//r;
            $bump = $version_arg;
        } else {
            $raw = bump( $version_arg, $prev ) // return;
            $bump = $version_arg;
        }
    } else {
        $raw  = $version_arg =~ s/^v//r;
        $bump = 'explicit';
    }
    my $tag = "$prefix$raw";
    my @protected = split( ' ', AAPP::Config::get('aapp.protectedBranches') // DEFAULT_PROTECTED_BRANCHES );
    my ( undef, $found ) = AAPP::Git::Refs::refs_present( [ "refs/tags/$tag", map { ( "refs/heads/$_", "refs/remotes/origin/$_" ) } @protected ] );
    if ( $found->{"refs/tags/$tag"} ) {
        _refuse("Tag '$tag' already exists in the repository.");
        return;
    }
    my $current = ( AAPP::Git::Refs::current_branch() )[1] || 'HEAD';
    my $dev     = AAPP::State::dev_branch() // '';
    my $release = AAPP::Config::get('aapp.releaseBranch') // '';
    if ( $release eq '' ) {
        ($release) = grep { $found->{"refs/heads/$_"} || $found->{"refs/remotes/origin/$_"} } @protected;
        $release //= 'main';
    }
    my $warned = 0;
    my ( $gpg_rc, $gpg_on ) = AAPP::Config::get_bool( 'tag.gpgSign', 0 );
    if ( $gpg_rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, $gpg_on, 1 );
        ( $gpg_on, $warned ) = ( 0, 1 );
    }
    my $key = AAPP::Config::get('user.signingkey') // '';
    my $head = ( AAPP::Git::Refs::short('HEAD') )[1] || '0000000';
    my $plans = AAPP::Paths::resolve()->{plans_dir} // "$root/.plans";
    return {
        opt       => $opt,
        root      => $root,
        plans     => $plans,
        tag       => $tag,
        raw       => $raw,
        bump      => $bump,
        prev      => $prev eq '' ? 'none' : $prev,
        prev_tag  => $prev_tag eq '' ? 'none' : $prev_tag,
        current   => $current,
        dev       => $dev,
        release   => $release,
        multi     => ( $dev ne '' && $dev ne $release && _ref_exists("refs/heads/$dev") ) ? 1 : 0,
        signed    => ( $gpg_on || $key ne '' ) ? 1 : 0,
        head      => $head,
        date      => POSIX::strftime( '%Y-%m-%dT%H:%M:%SZ', gmtime() ),
        day       => POSIX::strftime( '%Y-%m-%d', localtime() ),
        plans_out => [],
        issues    => [],
        inflight  => [],
        unmerged  => [],
        warned    => $warned,
        view      => [],
    };
}

# Usage     : my $version = bump($token, $previous)
# Purpose   : The version a patch, minor or major bump makes of the previous one.
# Returns   : The version, or undef after an error line.
sub bump
{
    my ( $token, $prev ) = @_;
    if ( $prev !~ /^([0-9]+)\.([0-9]+)(?:\.([0-9]+))?/ ) {
        _refuse("Cannot calculate bump from non-numeric previous version: $prev");
        return;
    }
    my ( $major, $minor, $patch ) = ( $1, $2, $3 // 0 );
    return $token eq 'patch' ? "$major.$minor." . ( $patch + 1 ) : $token eq 'minor' ? "$major." . ( $minor + 1 ) . '.0' : ( $major + 1 ) . '.0.0';
}

# Usage     : my $ok = phase_a($r)
# Purpose   : The read-only pre-flight: clean trees, the test command, the pre-release gate, the
#             changelog, reachability of each done plan's first commit (by ancestry, else by a Plan-ID
#             trailer; 'unverified' lifts it), fast-forward parity; the simulation becomes the view.
# Returns   : 1, or 0 with the refusal kept for the result.
sub phase_a
{
    my ($r) = @_;
    my $opt = $r->{opt};
    _say( $r, "[Pre-Flight] Initiating validation for $r->{tag}..." );
    my @trees = ( [ $r->{root}, 'primary working tree', 1 ] );
    push @trees, [ $r->{plans}, '.plans worktree', 1 ] if -d $r->{plans} && $r->{plans} ne $r->{root};
    push @trees, [ "$r->{root}/$_", "$_ worktree", 0 ] foreach grep { -e "$r->{root}/$_/.git" } qw(.agents .githooks);
    foreach my $tree (@trees) {
        my ( $dir, $name, $list ) = @$tree;
        my ( undef, $status ) = AAPP::Git::Index::status( { dir => $dir, untracked => 0 } );
        my @dirty = map {"$_->{xy} $_->{path}"} @{$status};
        next if !@dirty;
        _refuse( join( "\n   ", "Uncommitted changes detected in $name. Aborting release to preserve uncommitted work.", $list ? @dirty : () ) );
        return 0;
    }
    my $test = AAPP::Config::get('aapp.testCommand') // '';
    if ( $test ne '' ) {
        _say( $r, "[Test Gate] Executing configured test command: $test" );
        if ( system($test) != 0 ) {
            _refuse('Test suite failed. Releases require all test suites to pass 100%.');
            return 0;
        }
    }
    if ( AAPP::HookDispatcher::dispatch_hook( 'pre-release', _payload( $r, 'pre-release' ), $r->{root} ) != 0 ) {
        _refuse('The pre-release hook rejected the release.');
        return 0;
    }
    if ( !$opt->{'no-changelog'} && !-f "$r->{root}/CHANGELOG.md" ) {
        _refuse("Repository root CHANGELOG.md missing. Add CHANGELOG.md or pass 'no-changelog' token.");
        return 0;
    }
    my $branch = $r->{multi} ? $r->{dev} : $r->{current};
    if ( !$opt->{'no-archive'} && -d "$r->{plans}/done" ) {
        my ( $p_rc, $p_why ) = _plans_from_ledger($r);
        if ( $p_rc != RETURN_OK ) {
            _refuse($p_why);
            return 0;
        }
        foreach my $p ( @{ $r->{plans_out} } ) {
            my ( $id, $sha ) = ( $p->{id}, $p->{sha} );
            if ( $sha eq 'none' ) {
                _say( $r, "[Reachability] Plan $id has no recorded code commits; skipping reachability check." );
                next;
            }
            next if reachable( $sha, $id, $branch );
            if ( !$opt->{unverified} ) {
                _refuse( "Plan $id commit '$sha' is not reachable in $branch (Tier 1 ancestry and Tier 2 trailer checks failed).\n"
                        . "   Run with 'unverified' token to override reachability verification." );
                return 0;
            }
            AAPP::Logger::print_msg( RETURN_WARN, "[Reachability] Plan $id commit '$sha' not reachable in $branch; bypassing via 'unverified' token.", 1 );
            $r->{warned} = 1;
        }
    }
    if ( $r->{multi} && _ref_exists("refs/heads/$r->{release}") && !( AAPP::Git::History::is_ancestor( $r->{release}, $r->{dev} ) )[1] ) {
        _refuse("Development branch '$r->{dev}' cannot be fast-forward merged into release branch '$r->{release}'.");
        return 0;
    }
    my ( undef, $unmerged ) = AAPP::Git::Refs::unmerged_branches($branch);
    $r->{unmerged} = [ grep {m{^(?:plan|feature)/}} @{$unmerged} ];
    my $archive = AAPP::Paths::issues_archive( $r->{plans} );
    if ( !$opt->{'no-archive'} && -f $archive ) {
        require AAPP::Ledger::Issues;
        $r->{issues} = [ reverse AAPP::Ledger::Issues::ids($archive) ];
    }
    $r->{inflight} = [ grep { !/^(?:000-|fix-)/ } map { File::Basename::basename($_) } sort glob("$r->{plans}/current/*.md") ];
    $r->{view} = simulation_view($r);
    return 1;
}

# Usage     : my $ok = reachable($sha, $id, $branch)
# Purpose   : Whether a plan's commit is in the branch: an ancestor, else a commit with its Plan-ID trailer.
# Returns   : 1 or 0.
sub reachable
{
    my ( $sha, $id, $branch ) = @_;
    return 1 if ( AAPP::Git::History::is_ancestor( $sha, $branch ) )[1];
    my ( undef, $trailers ) = AAPP::Git::History::log_lines( { range => $branch, format => '%(trailers:key=Plan-ID,valueonly)' } );
    return join( "\n", @{$trailers} ) =~ /(?<![\w])\Q$id\E(?![\w])/ ? 1 : 0;
}

# Usage     : my $lines = simulation_view($r)
# Purpose   : What the release will do: tag, reachability, bundled and in-flight plans, defects and
#             unmerged plan or feature branches.
# Returns   : An array ref of lines.
sub simulation_view
{
    my ($r) = @_;
    my @plans = @{ $r->{plans_out} };
    my @lines = ( $RULE, "📋 Release Simulation: $r->{prev_tag} ➔ $r->{tag} ($r->{bump})", $RULE );
    push @lines, "  • Tag:              $r->{tag} (" . ( $r->{signed} ? 'cryptographically signed' : 'annotated' ) . ')';
    push @lines, '  • Reachability:     ' . ( $r->{opt}{unverified} ? '⚠️  unverified override' : '✅ verified ancestry' );
    push @lines, '  • Bundled Plans:    ' . scalar(@plans) . ' completed blueprints moving to release bundle';
    push @lines, map {"      - $_->{name}"} @plans;
    push @lines, '  • In-Flight Plans:  ' . scalar( @{ $r->{inflight} } ) . ' active blueprints carrying over to next cycle';
    push @lines, '  • Bundled Defects:  ' . scalar( @{ $r->{issues} } ) . ' defects in 000-issues-archive.md';
    if ( @{ $r->{unmerged} } ) {
        push @lines, '  • Unmerged Branches (Advisory):', map {"      - $_"} @{ $r->{unmerged} };
    }
    push @lines, $RULE;
    return \@lines;
}

# Usage     : my $data = document($r [, $with_inflight])
# Purpose   : The release document: tag, versions, bump, date, branches, head, signing, metrics, plans
#             and issues; the simulation's also counts the plans in flight.
# Returns   : An ordered hash.
sub document
{
    my ( $r, $with_inflight ) = @_;
    my $obj = sub {
        my (@pairs) = @_;
        my %hash;
        while (@pairs) {
            my $key = shift(@pairs);
            AAPP::JSON::set_key( \%hash, $key, shift(@pairs) );
        }
        return \%hash;
    };
    my $metrics = $obj->( plansCount => 0 + @{ $r->{plans_out} }, issuesCount => 0 + @{ $r->{issues} } );
    AAPP::JSON::set_key( $metrics, 'inFlightPlansCount', 0 + @{ $r->{inflight} } ) if $with_inflight;
    return $obj->(
        schemaVersion   => $SCHEMA_VERSION,
        tag             => "$r->{tag}",
        version         => "$r->{raw}",
        rawVersion      => "$r->{raw}",
        previousVersion => "$r->{prev}",
        bump            => "$r->{bump}",
        releaseDate     => "$r->{date}",
        devBranch       => $r->{dev} ne '' ? "$r->{dev}" : "$r->{current}",
        releaseBranch   => "$r->{release}",
        commitSha       => "$r->{head}",
        signedTag       => $r->{signed}             ? $AAPP::JSON::true : $AAPP::JSON::false,
        unverified      => $r->{opt}{unverified}    ? $AAPP::JSON::true : $AAPP::JSON::false,
        metrics         => $metrics,
        plans           => [ map { $obj->( id => "$_->{id}", slug => "$_->{slug}", file => "$_->{name}", commit => "$_->{sha}" ) } @{ $r->{plans_out} } ],
        issues          => [ map { $obj->( id => "#$_" ) } @{ $r->{issues} } ],
    );
}

# Usage     : my $ok = phase_b($r)
# Purpose   : The release's changes: the on-release hook (its version in the environment), the
#             changelog rollup, the bundle, the master ledger, the plans commit, a version commit, the
#             parity merge and the tag. Dies on the first failure.
# Returns   : 1
sub phase_b
{
    my ($r) = @_;
    my $opt = $r->{opt};
    _say( $r, "[Phase B] Executing release mutations for $r->{tag}..." );
    local $ENV{AAPP_RELEASE_VERSION}  = $r->{tag};
    local $ENV{AAPP_RAW_VERSION}      = $r->{raw};
    local $ENV{AAPP_PREVIOUS_VERSION} = $r->{prev};
    local $ENV{AAPP_VERSION_BUMP}     = $r->{bump};
    if ( AAPP::HookDispatcher::dispatch_hook( 'on-release', _payload( $r, 'on-release' ), $r->{root} ) != 0 ) {
        die "[on-release Refusal] on-release hook handler failed.\n";
    }
    my $changelog = "$r->{root}/CHANGELOG.md";
    if ( !$opt->{'no-changelog'} && -f $changelog ) {
        my $text = AAPP::Runner::Init::read_file($changelog) // die "Cannot read $changelog.\n";
        $text =~ s/^## \[Unreleased\][^\n]*$/## [Unreleased]\n\n## [$r->{raw}] - $r->{day}/m;
        AAPP::Runner::Init::write_file( $changelog, $text ) or die "Cannot write $changelog.\n";
        ( AAPP::Git::Index::stage( [$changelog] ) )[0] == RETURN_OK or die 'Cannot stage CHANGELOG.md: ' . AAPP::Git::last_error() . "\n";
    }
    my @paths = bundle($r);
    push @paths, roll_ledgers($r);
    if (@paths) {
        my %seen;
        my @commit = grep { !$seen{$_}++ && ( -e "$r->{plans}/$_" || _tracked( $r->{plans}, $_ ) ) } @paths;
        my ( $c_rc, $c_why ) = @commit ? AAPP::CommitEngine::plans_commit( "release(plans): bundle $r->{tag} milestone and roll ledgers", @commit ) : ( RETURN_OK, '' );
        if ( $c_rc != RETURN_OK ) {
            die "Failed to commit .plans milestone bundle.\n" . ( $c_why ne '' ? "   $c_why\n" : '' );
        }
    }
    if ( ( AAPP::Git::Index::has_changes( { untracked => 0 } ) )[1] ) {
        ( AAPP::Git::Index::stage( [], { update => 1 } ) )[0] == RETURN_OK or die 'Cannot stage the version bump: ' . AAPP::Git::last_error() . "\n";
        my ($bumped) = AAPP::Git::Index::commit( "chore(release): bump version to $r->{tag}", { show => 1, id => 0 } );
        if ( $bumped != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, 'The version bump commit failed; the release goes on from HEAD.', 1 );
            $r->{warned} = 1;
        }
    }
    if ( $r->{multi} ) {
        my $source = $r->{dev} ne '' ? $r->{dev} : $r->{current};
        ( AAPP::Git::Tree::checkout( $r->{release}, { show => 1 } ) )[0] == RETURN_OK or die "Cannot check out $r->{release}.\n";
        ( AAPP::Git::Tree::merge( $source, { ff_only => 1, show => 1, env => { ALLOW_MAIN_COMMIT => 1 } } ) )[0] == RETURN_OK
            or die "Fast-forward merge of $source into $r->{release} failed.\n";
    }
    ( AAPP::Git::Refs::tag_create( $r->{tag}, "Release $r->{tag}", { sign => $r->{signed} } ) )[0] == RETURN_OK
        or die "Failed to create git tag $r->{tag}: " . AAPP::Git::last_error() . "\n";
    return 1;
}

# Usage     : my @paths = bundle($r)
# Purpose   : Moves the done plans and the issue archive (its plan links rewritten) into
#             release/<tag>/, and writes the tag's archive ledger and its manifests.
# Returns   : The plans-relative paths changed.
sub bundle
{
    my ($r)   = @_;
    my @plans = @{ $r->{plans_out} };
    if ( $r->{opt}{'no-archive'} || !@plans ) {
        _say( $r, 'No unreleased plans or issues to bundle (skipping plan migration).' );
        return ();
    }
    my $rel = "release/$r->{tag}";
    my $dir = "$r->{plans}/$rel";
    $r->{bundle} = $dir;
    File::Path::make_path("$dir/plans");
    my @paths;
    foreach my $p (@plans) {
        if ( !defined $p->{file} ) {
            _say( $r, "$p->{id}: not in done/, its link kept as written." );
            next;
        }
        my ( $m_rc, $m_why ) = AAPP::Plan::plan_move( $p->{file}, "$dir/plans/$p->{name}" );
        $m_rc == RETURN_OK or die "Cannot move $p->{file}: $m_why\n";
        push @paths, "$rel/plans/$p->{name}", "done/$p->{name}";
    }
    my @moved   = grep { defined $_->{file} } @plans;
    my $archive = AAPP::Paths::issues_archive( $r->{plans} );
    if ( -f $archive ) {
        my $text = AAPP::Runner::Init::read_file($archive) // die "Cannot read $archive.\n";
        $text =~ s{\Qdone/$_->{name}\E}{$rel/plans/$_->{name}}g foreach @moved;
        AAPP::Runner::Init::write_file( AAPP::Paths::release_issues_archive( $r->{tag}, $r->{plans} ), $text ) or die "Cannot write the bundle's issue archive.\n";
        require AAPP::Ledger;
        require AAPP::Ledger::Issues;
        my ( $z_rc, $z_why ) = AAPP::Ledger::rewrite( $archive, sub { [ '# 🏛️ Master Issue Archive Ledger', '', AAPP::Ledger::Issues::archive_table() ] } );
        $z_rc == RETURN_OK or die "Cannot reset $archive: $z_why\n";
        push @paths, "$rel/$AAPP::Paths::LEDGER_FILES{release_issues}", AAPP::Paths::ledger_rel('issues_archive');
    }
    require AAPP::Ledger::Archive;
    my $ledger = AAPP::Paths::release_ledger( $r->{tag}, $r->{plans} );
    _write( $ledger, "# 🏛️ Archival Ledger ($r->{tag})\n\nVerified, shipped, and archived architecture blueprints for milestone `$r->{tag}`.\n\n",
        map {"$_\n"} AAPP::Ledger::Archive::plan_table() );
    foreach my $p (@plans) {
        my ( $a_rc, $a_why ) = AAPP::Ledger::Archive::plan_add(
            $ledger,
            {   date         => $p->{done_date},
                plan_id      => $p->{id},
                file         => $p->{name},
                link         => defined $p->{file} ? "plans/$p->{name}" : $p->{link},
                target_issue => $p->{issue},
                commit       => $p->{sha},
                summary      => $p->{summary},
            }
        );
        $a_rc == RETURN_OK or die "Cannot add $p->{id} to $ledger: $a_why\n";
    }
    _write( "$dir/manifest.md",
        "# 📦 Release Milestone: $r->{tag}\n\n* **Version:** $r->{raw}\n* **Release Date:** $r->{date}\n* **Commit SHA:** `$r->{head}`\n",
        "* **Development Branch:** `" . ( $r->{dev} ne '' ? $r->{dev} : $r->{current} ) . "`\n* **Release Branch:** `$r->{release}`\n",
        "* **Cryptographic Signature:** " . ( $r->{signed} ? 'Signed' : 'Annotated' ) . "\n",
        "* **Reachability Status:** " . ( $r->{opt}{unverified} ? 'Unverified Override' : 'Verified Ancestry' ) . "\n\n",
        "## 📊 Milestone Metrics\n* **Bundled Plans:** " . scalar(@plans) . "\n* **Resolved Issues:** " . scalar( @{ $r->{issues} } ) . "\n\n",
        "## 🗺️ Bundled Architecture Plans\n", ( map {"* `$_->{id}`: [`$_->{name}`](plans/$_->{name})\n"} @plans ),
        "\n## 🐛 Resolved Issues\n", ( map {"* #$_\n"} @{ $r->{issues} } ) );
    _write( "$dir/manifest.json", AAPP::JSON::pretty( AAPP::JSON::encode( document($r) ) ) );
    push @paths, map {"$rel/$_"} $AAPP::Paths::LEDGER_FILES{release_ledger}, qw(manifest.md manifest.json);
    return @paths;
}

# Usage     : my @paths = roll_ledgers($r)
# Purpose   : Adds the release's row to the master ledger's Shipped Releases and empties its unreleased
#             cycle; starts a fresh issue archive.
# Returns   : The plans-relative paths changed.
sub roll_ledgers
{
    my ($r) = @_;
    my @paths;
    my $ledger = AAPP::Paths::archive_ledger( $r->{plans} );
    if ( -f $ledger ) {
        require AAPP::Ledger::Archive;
        my $release = { tag => $r->{tag}, date => $r->{day}, plans => scalar( @{ $r->{plans_out} } ), issues => scalar( @{ $r->{issues} } ), commit => $r->{head} };
        my ( $a_rc, $a_why ) = AAPP::Ledger::Archive::release_add( $ledger, $release );
        ( $a_rc, $a_why ) = AAPP::Ledger::Archive::unreleased_clear($ledger) if $a_rc == RETURN_OK;
        $a_rc == RETURN_OK or die "Cannot roll $ledger: $a_why\n";
        push @paths, $AAPP::Paths::LEDGER_FILES{archive_ledger};
    }
    my $archive = AAPP::Paths::issues_archive( $r->{plans} );
    if ( !$r->{opt}{'no-archive'} && !-f $archive ) {
        require AAPP::Ledger::Issues;
        File::Path::make_path( File::Basename::dirname($archive) );
        _write( $archive, "# 🏛️ Master Issue Archive Ledger\n\n", map {"$_\n"} AAPP::Ledger::Issues::archive_table() );
        push @paths, $AAPP::Paths::LEDGER_FILES{issues_archive};
    }
    return @paths;
}

# Usage     : my $message = publish($r)
# Purpose   : Pushes the release branch, the tag and the plans branch with 'push' (a failed push is a
#             warning step), else adds how to the view.
# Returns   : The closing message.
sub publish
{
    my ($r) = @_;
    if ( $r->{opt}{push} ) {
        _say( $r, 'Pushing release branch, tag, and plans to remote...' );
        foreach my $push ( [ $r->{release}, undef ], [ $r->{tag}, undef ], ( -e "$r->{plans}/.git" ? ( [ 'plans', $r->{plans} ] ) : () ) ) {
            my ( $ref, $dir ) = @{$push};
            my ($pushed) = AAPP::Git::Remote::push_refs( 'origin', [$ref], { show => 1, ( defined $dir ? ( dir => $dir ) : () ) } );
            if ( $pushed != RETURN_OK ) {
                AAPP::Logger::print_msg( RETURN_WARN, "Pushing $ref to origin failed; push it with 'git push origin $ref'.", 1 );
                $r->{warned} = 1;
            }
        }
        return "Release $r->{tag} created and pushed.";
    }
    push @{ $r->{view} }, 'To publish release commits and tags to remote, run:',
        "  git push origin $r->{release} && git push origin $r->{tag} && git push origin plans";
    return "Release $r->{tag} successfully created locally!";
}

# Usage     : my $snap = _snapshot($r)
# Purpose   : The branch heads a rollback restores: development, release and plans.
# Returns   : { dev, release, plans } (each a commit id or '').
sub _snapshot
{
    my ($r) = @_;
    my $at = sub { my ( $ref, $dir ) = @_; return ( AAPP::Git::Refs::rev( $ref, { dir => $dir } ) )[1]; };
    return {
        dev     => $r->{dev} ne '' ? $at->("refs/heads/$r->{dev}") : '',
        release => $at->("refs/heads/$r->{release}"),
        plans   => -e "$r->{plans}/.git" ? $at->( 'refs/heads/plans', $r->{plans} ) : '',
    };
}

# Usage     : rollback($r, $snap)
# Purpose   : Undoes a failed Phase B: the tag, the branch heads, the plans checkout, the branch checked
#             out, and the bundle folder.
# Returns   : 1
sub rollback
{
    my ( $r, $snap ) = @_;
    AAPP::Logger::print_msg( RETURN_WARN, 'Release aborted during Phase B. Rolling back transaction...', 1 );
    if ( _ref_exists("refs/tags/$r->{tag}") && ( AAPP::Git::Refs::tag_delete( $r->{tag} ) )[0] != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "Failed to delete partial tag $r->{tag}", 1 );
    }
    my @steps;
    push @steps, [ "reset $r->{dev}", sub { AAPP::Git::Refs::update_ref( "refs/heads/$r->{dev}", $snap->{dev} ) } ] if $snap->{dev} ne '';
    push @steps, [ "reset $r->{release}", sub { AAPP::Git::Refs::update_ref( "refs/heads/$r->{release}", $snap->{release} ) } ] if $snap->{release} ne '';
    if ( $snap->{plans} ne '' && -d $r->{plans} ) {
        push @steps, [ 'reset plans', sub { AAPP::Git::Refs::update_ref( 'refs/heads/plans', $snap->{plans}, { dir => $r->{plans} } ) } ];
        push @steps, [ 'restore the .plans checkout', sub { AAPP::Git::Tree::checkout( undef, { force => 1, dir => $r->{plans} } ) } ];
    }
    push @steps, [ "check out $r->{current}", sub { AAPP::Git::Tree::checkout( $r->{current}, { force => 1 } ) } ] if $r->{current} ne '';
    foreach my $step (@steps) {
        my ( $what, $do ) = @{$step};
        my ($done) = $do->();
        AAPP::Logger::print_msg( RETURN_WARN, "Rollback could not $what: " . AAPP::Git::last_error(), 1 ) if $done != RETURN_OK;
    }
    File::Path::remove_tree( $r->{bundle} ) if defined $r->{bundle} && -d $r->{bundle};
    AAPP::Logger::print_msg( RETURN_OK, '[Rollback] Repository restored cleanly to pre-release state.', 1 );
    return 1;
}

# Usage     : my $json = _payload($r, $event [, %extra])
# Purpose   : The data of a release hook: the event, tag, version, previous version and bump.
# Returns   : The JSON text.
sub _payload
{
    my ( $r, $event, %extra ) = @_;
    my $j = \&AAPP::JSON::json_str;
    return AAPP::JSON::json_obj( event => $j->($event), tag => $j->( $r->{tag} ), version => $j->( $r->{raw} ),
        previousVersion => $j->( $r->{prev} ), bump => $j->( $r->{bump} ), map { $_ => $j->( $extra{$_} ) } sort keys %extra );
}

# Usage     : _write($file, @texts)
# Purpose   : Writes a release file; dies when it cannot.
# Returns   : 1
sub _write
{
    my ( $file, @texts ) = @_;
    AAPP::Runner::Init::write_file( $file, join( '', @texts ) ) or die "Cannot write $file.\n";
    return 1;
}

# Usage     : if ( _tracked($dir, $path) ) { ... }
# Purpose   : Whether git tracks a path of a checkout (so its removal can be committed).
# Returns   : 1 or 0.
sub _tracked { my ( $dir, $path ) = @_; return ( AAPP::Git::Index::is_tracked( $path, { dir => $dir } ) )[1]; }

# Usage     : if ( _ref_exists($ref) ) { ... }
# Purpose   : Whether a full ref exists.
# Returns   : 1 or 0.
sub _ref_exists { return ( AAPP::Git::Refs::ref_exists( $_[0] ) )[1]; }

# Usage     : _say($r, $line)
# Purpose   : Prints a progress step.
# Returns   : 1
sub _say
{
    my ( undef, $line ) = @_;
    AAPP::Logger::print_msg( RETURN_OK, $line, 1 );
    return 1;
}

# Usage     : return _refuse($message)
# Purpose   : Keeps a release refusal for the run's result (the renderer prints it).
# Returns   : RETURN_FAIL
sub _refuse
{
    my ($message) = @_;
    $REFUSAL = $message;
    return RETURN_FAIL;
}

1;
