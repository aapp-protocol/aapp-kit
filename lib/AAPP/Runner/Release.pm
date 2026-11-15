package AAPP::Runner::Release;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Copy     ();
use File::Path     ();
use POSIX          ();
use AAPP::CommitEngine ();
use AAPP::Config       ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_PROTECTED_BRANCHES);
use AAPP::HookDispatcher ();
use AAPP::JSON           ();
use AAPP::Paths          ();
use AAPP::Runner         ();
use AAPP::Runner::Init   ();
use AAPP::State          ();
use AAPP::Git            ();
use AAPP::Git::Refs      ();
use AAPP::Git::History   ();
use AAPP::Git::Index     ();
use AAPP::Git::Tree      ();
use AAPP::Git::Remote    ();

# The bare tokens of 'aapp release'.
our @OPTIONS = qw(unverified yes check push json no-archive no-changelog);

# A release version: two or three numbers, an optional 'v', an optional suffix of at most 30 characters.
our $VERSION_RE = qr/^v?[0-9]+\.[0-9]+(?:\.[0-9]+)?(?:[.-][a-zA-Z0-9_.-]{1,30})?$/;

# The bump tokens.
our @BUMPS = qw(patch minor major);

# The release document's schema version and the version asked for when there is no release yet.
our $SCHEMA_VERSION  = '1.0.0';
our $INITIAL_VERSION = 'v1.0.0';

# The rule printed around the simulation and the publication advice.
our $RULE = '═' x 76;

# The headings of the master archive ledger.
our $SHIPPED_HEADING    = '## 🏷️ Shipped Releases';
our $UNRELEASED_HEADING = '## ⚡ Current Unreleased Cycle';

# Usage     : AAPP::Runner::Release->run(<version-or-bump> [unverified] [yes] [check] [push] [json] [no-archive] [no-changelog])
# Purpose   : 'aapp release': Phase A checks the trees, the test command, the pre-release gate, the
#             changelog, the reachability of the done plans' commits and branch parity, then prints the
#             simulation (or its JSON); Phase B, after confirmation, runs the on-release hook, rolls up
#             the changelog, bundles the done plans and issue archive into .plans/release/<tag>/, rolls
#             the master ledger, merges into the release branch and tags; a failure there rolls all back.
# Returns   : RETURN_OK; RETURN_FAIL when refused or a step fails.
sub run
{
    my ( $class, @args ) = @_;
    my ( %opt, $version_arg );
    # The dispatcher takes 'json' as the global output flag.
    $opt{json} = 1 if $AAPP::Runner::global_json;
    foreach my $arg (@args) {
        if ( $arg eq '-h' || $arg eq '--help' ) {
            help();
            return RETURN_OK;
        }
        if ( grep { $_ eq $arg } @OPTIONS ) {
            $opt{$arg} = 1;
        } elsif ( !defined $version_arg ) {
            $version_arg = $arg;
        } else {
            return _refuse("Unexpected argument: $arg");
        }
    }
    my $r = _context( \%opt, $version_arg ) // return RETURN_FAIL;
    phase_a($r) or return RETURN_FAIL;
    if ( $opt{check} ) {
        _say( $r, '✅ [Check Contract] Pre-flight simulation completed successfully. Zero mutations applied.' );
        return RETURN_OK;
    }
    if ( !$opt{yes} ) {
        if ( !-t STDIN ) {
            print "ℹ️  Non-interactive session: pass 'yes' bare token to proceed with mutations.\n";
            return RETURN_OK;
        }
        print "Proceed with release $r->{tag}? [y/N]: ";
        my $reply = <STDIN> // '';
        if ( $reply !~ /^\s*y(?:es)?\s*$/i ) {
            print "Release cancelled by user.\n";
            return RETURN_OK;
        }
    }
    my $snap = _snapshot($r);
    my $ok   = eval { phase_b($r) };
    if ( !$ok ) {
        print STDERR "❌ [Release Error] $@" if $@;
        rollback( $r, $snap );
        return RETURN_FAIL;
    }
    publish($r);
    my $post = _payload( $r, 'post-release', commitSha => $r->{head} );
    AAPP::HookDispatcher::dispatch_hook( 'post-release', $post, $r->{root} );
    return RETURN_OK;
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
    if ( !defined $version_arg || grep { $_ eq $version_arg } @BUMPS ) {
        if ( $prev eq '' ) {
            if ( !-t STDIN ) {
                _refuse("No previous release tag found. Specify an explicit version or set 'git config aapp.initialVersion <ver>'.");
                return;
            }
            print "Enter initial release version [default: $INITIAL_VERSION]: ";
            my $given = <STDIN> // '';
            $given =~ s/^\s+|\s+$//g;
            $raw  = ( $given eq '' ? $INITIAL_VERSION : $given ) =~ s/^v//r;
            $bump = $version_arg // 'release';
        } elsif ( !defined $version_arg ) {
            _refuse('Missing version or bump token. Specify <version-or-bump> (e.g. patch, minor, major, 1.0.0).');
            return;
        } else {
            $raw = bump( $version_arg, $prev ) // return;
            $bump = $version_arg;
        }
    } else {
        if ( $version_arg !~ $VERSION_RE ) {
            print STDERR "❌ [Release] Invalid version format: '$version_arg'.\n",
                "   Supported: 3-segment (1.0.0), 2-segment (1.0), with optional suffix up to 30 chars (1.0.0-rc.1).\n";
            return;
        }
        $raw  = $version_arg =~ s/^v//r;
        $bump = 'explicit';
    }
    my $tag = "$prefix$raw";
    my @protected = split( ' ', AAPP::Config::get('aapp.protectedBranches') // DEFAULT_PROTECTED_BRANCHES );
    my ( undef, $found ) = AAPP::Git::Refs::refs_present( [ "refs/tags/$tag", map { ( "refs/heads/$_", "refs/remotes/origin/$_" ) } @protected ] );
    if ( $found->{"refs/tags/$tag"} ) {
        print STDERR "❌ [Release Refusal] Tag '$tag' already exists in the repository.\n";
        return;
    }
    my $current = ( AAPP::Git::Refs::current_branch() )[1] || 'HEAD';
    my $dev     = AAPP::State::dev_branch() // '';
    my $release = AAPP::Config::get('aapp.releaseBranch') // '';
    if ( $release eq '' ) {
        ($release) = grep { $found->{"refs/heads/$_"} || $found->{"refs/remotes/origin/$_"} } @protected;
        $release //= 'main';
    }
    my ( undef, $gpg_on ) = AAPP::Config::get_bool( 'tag.gpgSign', 0 );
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
#             trailer; 'unverified' lifts it), fast-forward parity; then the simulation or its JSON.
# Returns   : 1, or 0 after the refusal lines.
sub phase_a
{
    my ($r) = @_;
    my $opt = $r->{opt};
    _say( $r, "🔍 [Release Pre-Flight] Initiating validation for $r->{tag}..." );
    my @trees = ( [ $r->{root}, 'primary working tree', 1 ] );
    push @trees, [ $r->{plans}, '.plans worktree', 1 ] if -d $r->{plans} && $r->{plans} ne $r->{root};
    push @trees, [ "$r->{root}/$_", "$_ worktree", 0 ] foreach grep { -e "$r->{root}/$_/.git" } qw(.agents .githooks);
    foreach my $tree (@trees) {
        my ( $dir, $name, $list ) = @$tree;
        my ( undef, $status ) = AAPP::Git::Index::status( { dir => $dir, untracked => 0 } );
        my @dirty = map {"$_->{xy} $_->{path}"} @{$status};
        next if !@dirty;
        print STDERR "❌ [Release Refusal] Uncommitted changes detected in $name. Aborting release to preserve uncommitted work.\n";
        print STDERR map {"   $_\n"} @dirty if $list && !$opt->{json};
        return 0;
    }
    my $test = AAPP::Config::get('aapp.testCommand') // '';
    if ( $test ne '' ) {
        _say( $r, "🧪 [Test Gate] Executing configured test command: $test" );
        if ( system($test) != 0 ) {
            print STDERR "❌ [Release Refusal] Test suite failed. Releases require all test suites to pass 100%.\n";
            return 0;
        }
    }
    if ( AAPP::HookDispatcher::dispatch_hook( 'pre-release', _payload( $r, 'pre-release' ), $r->{root} ) != 0 ) {
        print STDERR "❌ [pre-release Refusal] Pre-release hook rejected release.\n";
        return 0;
    }
    if ( !$opt->{'no-changelog'} && !-f "$r->{root}/CHANGELOG.md" ) {
        print STDERR "❌ [Release Refusal] Repository root CHANGELOG.md missing. Add CHANGELOG.md or pass 'no-changelog' token.\n";
        return 0;
    }
    my $branch = $r->{multi} ? $r->{dev} : $r->{current};
    if ( !$opt->{'no-archive'} && -d "$r->{plans}/done" ) {
        foreach my $file ( sort glob("$r->{plans}/done/*.md") ) {
            my $name = File::Basename::basename($file);
            next if $name =~ /^000-/;
            my $id  = ( ( AAPP::State::plan_field( $file, 'Plan ID' ) // '' ) =~ /^(\S+)/ )[0] // $name =~ s/\.md$//r;
            my $sha = ( AAPP::State::plan_commits($file) )[0] // 'none';
            push @{ $r->{plans_out} }, { file => $file, name => $name, id => $id, sha => $sha, slug => $name =~ s/\.md$//r =~ s/^[pP]-?[0-9]+-//r };
            if ( $sha eq 'none' ) {
                _say( $r, "ℹ️  [Reachability] Plan $id has no recorded code commits; skipping reachability check." );
                next;
            }
            next if reachable( $sha, $id, $branch );
            if ( !$opt->{unverified} ) {
                print STDERR "❌ [Release Refusal] Plan $id commit '$sha' is not reachable in $branch (Tier 1 ancestry and Tier 2 trailer checks failed).\n",
                    "   Run with 'unverified' token to override reachability verification.\n";
                return 0;
            }
            _say( $r, "⚠️  [Reachability Warning] Plan $id commit '$sha' not reachable in $branch; bypassing via 'unverified' token." );
        }
    }
    if ( $r->{multi} && _ref_exists("refs/heads/$r->{release}") && !( AAPP::Git::History::is_ancestor( $r->{release}, $r->{dev} ) )[1] ) {
        print STDERR "❌ [Release Refusal] Development branch '$r->{dev}' cannot be fast-forward merged into release branch '$r->{release}'.\n";
        return 0;
    }
    my ( undef, $unmerged ) = AAPP::Git::Refs::unmerged_branches($branch);
    $r->{unmerged} = [ grep {m{^(?:plan|feature)/}} @{$unmerged} ];
    my $archive = "$r->{plans}/done/000-issues-archive.md";
    $r->{issues} = [ AAPP::State::ledger_ids( 'archive', $archive ) ] if !$opt->{'no-archive'} && -f $archive;
    $r->{inflight} = [ grep { !/^(?:000-|fix-)/ } map { File::Basename::basename($_) } sort glob("$r->{plans}/current/*.md") ];
    if ( $opt->{json} ) {
        print AAPP::JSON::pretty( document( $r, 1 ) );
    } else {
        simulation($r);
    }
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

# Usage     : simulation($r)
# Purpose   : Prints what the release will do: tag, reachability, bundled and in-flight plans, defects
#             and unmerged plan or feature branches.
# Returns   : 1
sub simulation
{
    my ($r) = @_;
    my @plans = @{ $r->{plans_out} };
    print "$RULE\n📋 Release Simulation: $r->{prev_tag} ➔ $r->{tag} ($r->{bump})\n$RULE\n";
    print "  • Tag:              $r->{tag} (" . ( $r->{signed} ? 'cryptographically signed' : 'annotated' ) . ")\n";
    print "  • Reachability:     " . ( $r->{opt}{unverified} ? '⚠️  unverified override' : '✅ verified ancestry' ) . "\n";
    print "  • Bundled Plans:    " . scalar(@plans) . " completed blueprints moving to release bundle\n";
    print "      - $_->{name}\n" foreach @plans;
    print "  • In-Flight Plans:  " . scalar( @{ $r->{inflight} } ) . " active blueprints carrying over to next cycle\n";
    print "  • Bundled Defects:  " . scalar( @{ $r->{issues} } ) . " defects in 000-issues-archive.md\n";
    if ( @{ $r->{unmerged} } ) {
        print "  • Unmerged Branches (Advisory):\n";
        print "      - $_\n" foreach @{ $r->{unmerged} };
    }
    print "$RULE\n";
    return 1;
}

# Usage     : my $json = document($r [, $with_inflight])
# Purpose   : The release document: tag, versions, bump, date, branches, head, signing, metrics, plans
#             and issues; the simulation's also counts the plans in flight.
# Returns   : The JSON text (compact).
sub document
{
    my ( $r, $with_inflight ) = @_;
    my $j = \&AAPP::JSON::json_str;
    my @metrics = ( plansCount => AAPP::JSON::json_num( scalar @{ $r->{plans_out} } ), issuesCount => AAPP::JSON::json_num( scalar @{ $r->{issues} } ) );
    push @metrics, inFlightPlansCount => AAPP::JSON::json_num( scalar @{ $r->{inflight} } ) if $with_inflight;
    return AAPP::JSON::json_obj(
        schemaVersion   => $j->($SCHEMA_VERSION),
        tag             => $j->( $r->{tag} ),
        version         => $j->( $r->{raw} ),
        rawVersion      => $j->( $r->{raw} ),
        previousVersion => $j->( $r->{prev} ),
        bump            => $j->( $r->{bump} ),
        releaseDate     => $j->( $r->{date} ),
        devBranch       => $j->( $r->{dev} ne '' ? $r->{dev} : $r->{current} ),
        releaseBranch   => $j->( $r->{release} ),
        commitSha       => $j->( $r->{head} ),
        signedTag       => AAPP::JSON::json_bool( $r->{signed} ),
        unverified      => AAPP::JSON::json_bool( $r->{opt}{unverified} ),
        metrics         => AAPP::JSON::json_obj(@metrics),
        plans           => AAPP::JSON::json_list( map { AAPP::JSON::json_obj( id => $j->( $_->{id} ), slug => $j->( $_->{slug} ), file => $j->( $_->{name} ), commit => $j->( $_->{sha} ) ) } @{ $r->{plans_out} } ),
        issues          => AAPP::JSON::json_list( map { AAPP::JSON::json_obj( id => $j->("#$_") ) } @{ $r->{issues} } ),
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
    _say( $r, "🚀 [Phase B] Executing release mutations for $r->{tag}..." );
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
        if ( @commit && AAPP::CommitEngine::plans_commit( "release(plans): bundle $r->{tag} milestone and roll ledgers", @commit ) != RETURN_OK ) {
            die "Failed to commit .plans milestone bundle.\n";
        }
    }
    if ( ( AAPP::Git::Index::has_changes( { untracked => 0 } ) )[1] ) {
        ( AAPP::Git::Index::stage( [], { update => 1 } ) )[0] == RETURN_OK or die 'Cannot stage the version bump: ' . AAPP::Git::last_error() . "\n";
        my ($bumped) = AAPP::Git::Index::commit( "chore(release): bump version to $r->{tag}", { show => 1, id => 0 } );
        print STDERR "⚠️  [Release] The version bump commit failed; the release goes on from HEAD.\n" if $bumped != RETURN_OK;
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
        _say( $r, 'ℹ️  No unreleased plans or issues to bundle (skipping plan migration).' );
        return ();
    }
    my $rel = "release/$r->{tag}";
    my $dir = "$r->{plans}/$rel";
    $r->{bundle} = $dir;
    File::Path::make_path("$dir/plans");
    my @paths;
    foreach my $p (@plans) {
        File::Copy::move( $p->{file}, "$dir/plans/$p->{name}" ) or die "Cannot move $p->{file}: $!\n";
        push @paths, "$rel/plans/$p->{name}", "done/$p->{name}";
    }
    my $archive = "$r->{plans}/done/000-issues-archive.md";
    if ( -f $archive ) {
        my $text = AAPP::Runner::Init::read_file($archive) // die "Cannot read $archive.\n";
        $text =~ s{\Qdone/$_->{name}\E}{$rel/plans/$_->{name}}g foreach @plans;
        AAPP::Runner::Init::write_file( "$dir/000-issues-archive.md", $text ) or die "Cannot write the bundle's issue archive.\n";
        unlink($archive) or die "Cannot remove $archive: $!\n";
        push @paths, "$rel/000-issues-archive.md", 'done/000-issues-archive.md';
    }
    my @rows;
    foreach my $p (@plans) {
        my $text  = AAPP::Runner::Init::read_file("$dir/plans/$p->{name}") // '';
        my $date  = $text =~ /^\s*[*|-]\s*\*\*Created:\*\*\s*([0-9-]+)/m ? $1 : $r->{day};
        my $issue = $text =~ /^\s*[*|-]\s*\*\*Target Issue \/ Milestone:\*\*\s*(.*)$/m ? $1 : '';
        my $title = $text =~ /^#\s+(?:🗺️\s+Plan\s+[^:]+:\s+)?(.*)$/m ? $1 : '';
        push @rows, "| $date | `$p->{id}` | [`$p->{name}`](plans/$p->{name}) | " . ( $issue eq '' ? 'none' : $issue ) . " | `$p->{sha}` | " . ( $title eq '' ? $p->{name} : $title ) . " |\n";
    }
    _write( "$dir/000-archive-ledger.md",
        "# 🏛️ Archival Ledger ($r->{tag})\n\nVerified, shipped, and archived architecture blueprints for milestone `$r->{tag}`.\n\n",
        "| Date Completed | Plan ID | Plan File | Target Issue / Milestone | Verification Commit | Impact Summary (Repo-Relative) |\n| :--- | :--- | :--- | :--- | :--- | :--- |\n", @rows );
    _write( "$dir/manifest.md",
        "# 📦 Release Milestone: $r->{tag}\n\n* **Version:** $r->{raw}\n* **Release Date:** $r->{date}\n* **Commit SHA:** `$r->{head}`\n",
        "* **Development Branch:** `" . ( $r->{dev} ne '' ? $r->{dev} : $r->{current} ) . "`\n* **Release Branch:** `$r->{release}`\n",
        "* **Cryptographic Signature:** " . ( $r->{signed} ? 'Signed' : 'Annotated' ) . "\n",
        "* **Reachability Status:** " . ( $r->{opt}{unverified} ? 'Unverified Override' : 'Verified Ancestry' ) . "\n\n",
        "## 📊 Milestone Metrics\n* **Bundled Plans:** " . scalar(@plans) . "\n* **Resolved Issues:** " . scalar( @{ $r->{issues} } ) . "\n\n",
        "## 🗺️ Bundled Architecture Plans\n", ( map {"* `$_->{id}`: [`$_->{name}`](plans/$_->{name})\n"} @plans ),
        "\n## 🐛 Resolved Issues\n", ( map {"* #$_\n"} @{ $r->{issues} } ) );
    _write( "$dir/manifest.json", AAPP::JSON::pretty( document($r) ) );
    push @paths, map {"$rel/$_"} qw(000-archive-ledger.md manifest.md manifest.json);
    return @paths;
}

# Usage     : my @paths = roll_ledgers($r)
# Purpose   : Adds the release's row to the master ledger's Shipped Releases and empties its unreleased
#             cycle (a ledger without the sections is rewritten with both); starts a fresh issue archive.
# Returns   : The plans-relative paths changed.
sub roll_ledgers
{
    my ($r) = @_;
    my @paths;
    my $ledger = "$r->{plans}/done/000-archive-ledger.md";
    if ( -f $ledger ) {
        my $row = "| `$r->{tag}` | $r->{day} | [`$r->{tag} Ledger`](../release/$r->{tag}/000-archive-ledger.md) | "
            . scalar( @{ $r->{plans_out} } ) . ' | ' . scalar( @{ $r->{issues} } ) . " | `$r->{head}` | Release milestone $r->{tag} |";
        my $text = AAPP::Runner::Init::read_file($ledger) // die "Cannot read $ledger.\n";
        if ( $text =~ /^\Q$SHIPPED_HEADING\E/m ) {
            my ( @out, $in_shipped, $in_unreleased, $skip );
            foreach my $line ( split( /\n/, $text, -1 ) ) {
                if ( $line =~ /^\Q$SHIPPED_HEADING\E/ )            { push @out, $line; $in_shipped = 1; next; }
                if ( $in_shipped && $line =~ /^\|\s*:---/ )        { push @out, $line, $row; $in_shipped = 0; next; }
                if ( $line =~ /^\Q$UNRELEASED_HEADING\E/ )         { push @out, $line; $in_unreleased = 1; next; }
                if ( $in_unreleased && $line =~ /^\|\s*:---/ )     { push @out, $line; $in_unreleased = 0; $skip = 1; next; }
                next if $skip && $line =~ /^\|/;
                $skip = 0;
                push @out, $line;
            }
            $text = join( "\n", @out );
        } else {
            $text = "# 🏛️ Archival Ledger (Master Release Index)\n\n$SHIPPED_HEADING\n"
                . "| Release | Release Date | Tag Ledger | Plans | Issues | Verification Commit | Impact Summary |\n| :--- | :--- | :--- | :---: | :---: | :--- | :--- |\n$row\n\n"
                . "$UNRELEASED_HEADING\n| Date Completed | Plan ID | Plan File | Target Issue / Milestone | Verification Commit | Impact Summary (Repo-Relative) |\n| :--- | :--- | :--- | :--- | :--- | :--- |\n";
        }
        _write( $ledger, $text );
        push @paths, 'done/000-archive-ledger.md';
    }
    my $archive = "$r->{plans}/done/000-issues-archive.md";
    if ( !$r->{opt}{'no-archive'} && !-f $archive ) {
        File::Path::make_path("$r->{plans}/done");
        _write( $archive,
            "# 🏛️ Master Issue Archive Ledger\n\n| # | Sev | Type | Date Opened | Date Resolved | Target Commit / Release | Plan / Resolution Summary |\n| :--- | :--- | :--- | :--- | :--- | :--- | :--- |\n" );
        push @paths, 'done/000-issues-archive.md';
    }
    return @paths;
}

# Usage     : publish($r)
# Purpose   : Pushes the release branch, the tag and the plans branch with 'push', else says how to.
# Returns   : 1
sub publish
{
    my ($r) = @_;
    if ( $r->{opt}{push} ) {
        _say( $r, '🚀 Pushing release branch, tag, and plans to remote...' );
        foreach my $push ( [ $r->{release}, undef ], [ $r->{tag}, undef ], ( -e "$r->{plans}/.git" ? ( [ 'plans', $r->{plans} ] ) : () ) ) {
            my ( $ref, $dir ) = @{$push};
            my ($pushed) = AAPP::Git::Remote::push_refs( 'origin', [$ref], { show => 1, ( defined $dir ? ( dir => $dir ) : () ) } );
            print STDERR "⚠️  [Release] Pushing $ref to origin failed; push it with 'git push origin $ref'.\n" if $pushed != RETURN_OK;
        }
        return 1;
    }
    return 1 if $r->{opt}{json};
    print "\n$RULE\n🚀 Release $r->{tag} successfully created locally!\nTo publish release commits and tags to remote, run:\n",
        "  git push origin $r->{release} && git push origin $r->{tag} && git push origin plans\n$RULE\n";
    return 1;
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
    print STDERR "🚨 [Release Failure] Release aborted during Phase B. Rolling back transaction...\n";
    if ( _ref_exists("refs/tags/$r->{tag}") && ( AAPP::Git::Refs::tag_delete( $r->{tag} ) )[0] != RETURN_OK ) {
        print STDERR "⚠️  Failed to delete partial tag $r->{tag}\n";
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
        print STDERR "⚠️  Rollback could not $what: " . AAPP::Git::last_error() . "\n" if $done != RETURN_OK;
    }
    File::Path::remove_tree( $r->{bundle} ) if defined $r->{bundle} && -d $r->{bundle};
    print STDERR "✅ [Release Rollback] Repository restored cleanly to pre-release state.\n";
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
# Purpose   : Prints a progress line, except for a JSON run.
# Returns   : 1
sub _say
{
    my ( $r, $line ) = @_;
    print "$line\n" if !$r->{opt}{json};
    return 1;
}

# Usage     : return _refuse($message)
# Purpose   : Prints a release error on stderr.
# Returns   : RETURN_FAIL
sub _refuse
{
    my ($message) = @_;
    print STDERR "❌ [Release] $message\n";
    return RETURN_FAIL;
}

# Usage     : help()
# Purpose   : Prints the usage of 'aapp release'.
# Returns   : 1
sub help
{
    print "Usage: aapp release <version-or-bump> [unverified] [yes] [check] [push] [json] [no-archive] [no-changelog]\n\n",
        "Execute milestone release bundling, changelog rollup, and hook-based versioning.\n\n", "Arguments:\n",
        "  <version-or-bump>  Explicit version (e.g. 1.2.0, v1.0.1.alpha) or bump token (patch, minor, major)\n",
        "  unverified         Bypass commit reachability gate and record unverified status\n",
        "  yes                Bypass interactive confirmation prompt\n",
        "  check              Execute Phase A pre-flight simulation only without mutating\n",
        "  push               Push release branch, tags, and plans branch to remote after release\n",
        "  json               Output machine-readable JSON release manifest/simulation\n",
        "  no-archive         Skip bundling completed plans and archived issues into release folder\n",
        "  no-changelog       Skip root CHANGELOG.md existence check and rollup\n";
    return 1;
}

1;
