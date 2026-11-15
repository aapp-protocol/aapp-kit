package AAPP::Hooks::PreCommit;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Spec ();
use File::Temp ();
use Cwd ();

use AAPP::Constants qw(RETURN_OK RETURN_ERROR RETURN_FAIL RETURN_NOT_FOUND DEFAULT_CHANGELOG_MAX_LEN);
use AAPP::Paths ();
use AAPP::Config ();
use AAPP::Text ();
use AAPP::JSON ();
use AAPP::Logger ();
use AAPP::MiniPlan ();
use AAPP::State ();
use AAPP::Health ();
use AAPP::Git ();
use AAPP::Git::Refs ();
use AAPP::Git::History ();
use AAPP::Git::Index ();

our $ALWAYS_ALLOWED_REGEX = qr{^(?:README\.md|MANUAL\.md|CHEATSHEET\.md|COOKBOOK\.md|CODEMAP\.md|ARCHITECTURE\.md|CHANGELOG\.md|ISSUES\.md|\.plans/.*|\.agents/.*|\.offline/.*|docs/.*|\.gitignore|\.gitattributes|package\.json|package-lock\.json|composer\.json|composer\.lock|go\.mod|go\.sum|Cargo\.toml|Cargo\.lock|pyproject\.toml|requirements\.txt)$};
our $CORE_CODE_REGEX     = qr{\.(?:pm|pl|t|php|js|jsx|ts|tsx|py|go|rs|c|cpp|h|hpp|java|rb|css|scss|sql|html|sh|bash|zsh)$|^schema/.*\.json$|^aapp$};
my $_f_uri = "file:" . "///";
our $PORTABILITY_PATTERN  = qr{(\]\($_f_uri|<$_f_uri|$_f_uri(?:home|Users|root|tmp|var|etc|opt|usr|srv|[a-zA-Z]:)|\]\((?:/home/|/Users/|/root/|[a-zA-Z]:[/\\\\]))};

# Usage     : my $text = _read_text($filepath)
# Purpose   : Reads an entire file as UTF-8 encoded text.
# Returns   : String content on success, undef if file is missing or unreadable.
sub _read_text
{
    my ($file) = @_;
    return undef unless defined $file && -f $file;
    open my $fh, '<:encoding(UTF-8)', $file or return undef;
    my $content = do { local $/; <$fh> };
    close $fh;
    return $content;
}

# Usage     : my %diffs = _changelog_diffs()
# Purpose   : The added changelog lines to check: CHANGELOG.md and .plans/CHANGELOG.md as staged here,
#             in one git diff; without a staged .plans/CHANGELOG.md, the .plans checkout's own changes
#             to it (staged or not) in one more.
# Returns   : Hash: 'CHANGELOG.md' and '.plans/CHANGELOG.md' => its -U0 diff text ('' when unchanged).
sub _changelog_diffs
{
    my %diffs = ( 'CHANGELOG.md' => '', '.plans/CHANGELOG.md' => '' );
    my ( undef, $out ) = AAPP::Git::Index::diff_text( { cached => 1, unified => 0, paths => [ 'CHANGELOG.md', '.plans/CHANGELOG.md' ] } );
    my $name;
    foreach my $line ( split( /\n/, $out ) ) {
        if ( $line =~ m{^diff --git a/(.+) b/} ) {
            $name = $1;
            next;
        }
        $diffs{$name} .= "$line\n" if defined $name && exists $diffs{$name};
    }
    if ( $diffs{'.plans/CHANGELOG.md'} eq '' && -d '.plans' ) {
        my ( $rc, $p_diff ) = AAPP::Git::Index::diff_text( { dir => '.plans', against => 'HEAD', unified => 0, paths => ['CHANGELOG.md'] } );
        $diffs{'.plans/CHANGELOG.md'} = $p_diff if $rc == RETURN_OK;
    }
    return %diffs;
}

# Usage     : my $section_text = _extract_plan_section($content, $section_num)
# Purpose   : Extracts the markdown content of a numbered plan section (e.g. 2, 4).
#             Properly handles code block fences so nested headings are preserved.
# Returns   : String containing the lines belonging to the section.
sub _extract_plan_section
{
    my ( $content, $sec ) = @_;
    my @lines  = split( /\r?\n/, $content );
    my $on     = 0;
    my $fenced = 0;
    my @res;
    foreach my $line (@lines) {
        if ( $line =~ /^\s*```/ ) {
            $fenced = !$fenced;
            if ($on) {
                push @res, $line;
            }
            next;
        }
        if ($fenced) {
            if ($on) {
                push @res, $line;
            }
            next;
        }
        if ( $line =~ /^## (?:[^0-9]*\s)?\Q$sec\E\./ ) {
            $on = 1;
            push @res, $line;
            next;
        }
        if ( $on && ( $line =~ /^## (?:[^0-9]*\s)?[0-9]+\./ || ( $line =~ s/\s+$//r ) eq $AAPP::State::LEDGER_HEADING ) ) {
            $on = 0;
        }
        if ($on) {
            push @res, $line;
        }
    }
    return join( "\n", @res );
}

# Usage     : my $res = _with_temp_plan($content, sub { my ($tmp_file) = @_; ... })
# Purpose   : Writes plan content into a temporary UTF-8 file and executes a callback with its path.
# Returns   : The return value of the executed callback.
sub _with_temp_plan
{
    my ( $content, $code ) = @_;
    my $tmp = File::Temp->new();
    binmode( $tmp, ':encoding(UTF-8)' );
    print $tmp $content;
    close($tmp);
    return $code->( $tmp->filename );
}

# Usage     : my $matched = _changelog_plan_matches($changelog_text, $plan_id)
# Purpose   : Scans ## [Unreleased] in CHANGELOG.md to verify whether the plan's entry exists.
# Returns   : 1 if the plan ID is referenced in an unreleased bullet, 0 otherwise.
sub _changelog_plan_matches
{
    my ( $content, $plan_id ) = @_;
    return 0 unless defined $content && defined $plan_id && $plan_id ne '';
    my $in_unreleased = 0;
    foreach my $line ( split( /\n/, $content ) ) {
        if ( $line =~ /^##\s+\[Unreleased\]/i ) {
            $in_unreleased = 1;
            next;
        }
        if ( $in_unreleased && $line =~ /^##\s+/ ) {
            last;
        }
        if ( $in_unreleased && $line =~ /^\s*[-*]\s+/ ) {
            my $bare_id = $plan_id =~ s/^P-//r;
            if ( index( $line, "`$plan_id`" ) >= 0 ||
                 index( $line, "($plan_id)" ) >= 0 ||
                 index( $line, "(`$plan_id`)" ) >= 0 ||
                 index( $line, "`P-$bare_id`" ) >= 0 ||
                 index( $line, "(`P-$bare_id`)" ) >= 0 ||
                 index( $line, "(P-$bare_id)" ) >= 0 ||
                 $line =~ /\b\Q$plan_id\E\b/ ||
                 $line =~ /\bP-\Q$bare_id\E\b/ ) {
                return 1;
            }
        }
    }
    return 0;
}

# An owner's record of a landed amendment under '### Amendments', and its Target Files line.
our $OWNER_RECORD_RE = qr/^- R([0-9]+) \S+ · `([^`]+)` · .*\(by (P-[0-9]+), landed `[0-9a-fA-F]+`\)$/;
our $OWNER_TARGET_RE = qr/^-\s*\[x\]\s*`([^`]+)`\s*->\s*R([0-9]+)\s*\(by\s+(P-[0-9]+)\)$/;

# Usage     : my ($rest, @amends) = _split_amendments($section_text)
# Purpose   : A §4 text apart from its '### Amendments' subsection (up to the next heading or rule).
# Returns   : (the other lines joined, the subsection's lines).
sub _split_amendments
{
    my ($text) = @_;
    my ( $in, @rest, @am ) = (0);
    foreach my $line ( split( /\r?\n/, $text ) ) {
        if ( $line =~ /^###? / || $line =~ /^---\s*$/ ) {
            $in = ( $line =~ s/\s+$//r ) eq $AAPP::State::AMENDS_HEADING ? 1 : 0;
            next if $in;
        }
        push @{ $in ? \@am : \@rest }, $line;
    }
    return ( join( "\n", @rest ), @am );
}

# Usage     : my $valid = _lock_amendments_only($head_sec4, $idx_sec4)
# Purpose   : §4 changed by amendment records only (P-130): entries under '### Amendments' (deviations,
#             a plan's own requests and their states, an owner's landed records), and Target Files lines
#             '- [x] `<path>` -> R<n> (by P-<id>)' whose record is there too. No deviation or record is
#             taken away; the rest of §4 is as it was.
# Returns   : 1 or 0.
sub _lock_amendments_only
{
    my ( $head_sec4, $idx_sec4 ) = @_;
    my ( $h_rest, @h_am ) = _split_amendments($head_sec4);
    my ( $i_rest, @i_am ) = _split_amendments($idx_sec4);
    my @h = split( /\n/, $h_rest );
    my ( $hi, @added ) = (0);
    foreach my $line ( split( /\n/, $i_rest ) ) {
        if ( $hi < @h && $line eq $h[$hi] ) {
            $hi++;
        } else {
            push @added, $line;
        }
    }
    return 0 if $hi != @h;
    my %record = map { $_ =~ $OWNER_RECORD_RE ? ( "$1|$2|$3" => 1 ) : () } @i_am;
    foreach my $line ( grep { $_ !~ /^\s*$/ } @added ) {
        return 0 if $line !~ $OWNER_TARGET_RE || !$record{"$2|$1|$3"};
    }
    foreach my $line ( grep { $_ !~ /^\s*$/ } @i_am ) {
        return 0 if $line !~ /^- \*\*DEV-[0-9]+\*\* / && !defined AAPP::State::parse_request($line) && $line !~ $OWNER_RECORD_RE;
    }
    my %now = map { $_ => 1 } @i_am;
    foreach my $line ( grep { $_ !~ /^\s*$/ && !defined AAPP::State::parse_request($_) } @h_am ) {
        return 0 if !$now{$line};
    }
    return 1;
}

# Usage     : my ($fences, $outside) = _lock_group_fences($group_plan_text)
# Purpose   : Parses Architecture & Codemap four-backtick code fences and non-fenced content.
# Returns   : List of (hash ref of heading => body, string of content outside code fences).
sub _lock_group_fences
{
    my ($text) = @_;
    my %fences;
    my $outside = '';
    my $in_sec  = 0;
    my $infence = 0;
    my $cur_heading = '';
    my @cur_body;

    foreach my $line ( split( /\n/, $text ) ) {
        if ( $line =~ /^##\s+Architecture\s+&\s+Codemap/ ) {
            $in_sec = 1;
            next;
        }
        if ( $in_sec && $line =~ /^##\s+/ && !$infence ) {
            $in_sec = 0;
        }
        next unless $in_sec;
        next if $line =~ /^<!--\s*aapp-base:/ && !$infence;

        if ( $line =~ /^````/ ) {
            if ($infence) {
                $fences{$cur_heading} = join( "\n", @cur_body );
                $infence = 0;
                $cur_heading = '';
                @cur_body = ();
            } else {
                $infence = 1;
            }
            next;
        }

        if ($infence) {
            if ( $cur_heading eq '' && $line =~ /\S/ ) {
                $cur_heading = $line;
            }
            push @cur_body, $line;
        } else {
            $outside .= "\n$line" if $line =~ /\S/;
        }
    }
    return ( \%fences, $outside );
}

# Usage     : my $decisions = decide_boundary($plan_text, \@staged, { granted => [...], mini => [...], kit_mount => 1 })
# Purpose   : The blast-radius decision for the active plan, from its text and the staged paths alone (no
#             repository): an always-allowed path (kit folders included), a commit inside a kit mount ('kit_mount')
#             and a mini plan's path ('mini') pass; then Out of Bounds refuses, Target Files and the
#             'granted' paths allow, a plan with Out of Bounds only allows the rest, anything else is refused.
# Returns   : Array ref of { path, decision ('allow' or 'deny'), reason }, in staged order.
sub decide_boundary
{
    my ( $text, $staged, $opt ) = @_;
    $opt //= {};
    my @targets = ( AAPP::State::text_section_paths( $text, 'targets' ), @{ $opt->{granted} // [] } );
    my @oob     = AAPP::State::text_section_paths( $text, 'oob' );
    my @mini    = @{ $opt->{mini} // [] };
    my @decisions;
    foreach my $path ( @{$staged} ) {
        my $reason;
        my $decision = 'allow';
        if ( $path =~ $ALWAYS_ALLOWED_REGEX ) {
            $reason = 'always_allowed';
        } elsif ( $opt->{kit_mount} ) {
            $reason = 'kit_mount';
        } elsif ( @mini && AAPP::Paths::match_pattern_list( $path, @mini ) ) {
            $reason = 'mini';
        } elsif ( @oob && AAPP::Paths::match_pattern_list( $path, @oob ) ) {
            ( $decision, $reason ) = ( 'deny', 'out_of_bounds' );
        } elsif ( @targets && AAPP::Paths::match_pattern_list( $path, @targets ) ) {
            $reason = 'target';
        } elsif ( !@targets && @oob ) {
            $reason = 'oob_only';
        } else {
            ( $decision, $reason ) = ( 'deny', 'undeclared_target' );
        }
        push @decisions, { path => $path, decision => $decision, reason => $reason };
    }
    return \@decisions;
}

# Usage     : my $rc = AAPP::Hooks::PreCommit->run()
# Purpose   : Authoritative pre-commit hook enforcing blast radius, circuit breakers, and commit rules.
# Returns   : 0 on success; non-zero exit code on refusal or failure.
sub run
{
    my ($class) = @_;
    binmode( STDOUT, ':utf8' );
    binmode( STDERR, ':utf8' );

    # 0. Pre-Flight: Runtime Reachability
    my $aapp_bin = '';
    my $home = $ENV{HOME} // '';
    if ( $home ne '' && -x "$home/.local/bin/aapp" ) {
        $aapp_bin = "$home/.local/bin/aapp";
    } else {
        foreach my $p ( split( /:/, $ENV{PATH} // '' ) ) {
            if ( -x "$p/aapp" && !-d "$p/aapp" ) {
                $aapp_bin = "$p/aapp";
                last;
            }
        }
    }

    if ( $aapp_bin eq '' ) {
        print STDERR "❌ [AAPP Guard] 'aapp' command not found in PATH or ~/.local/bin.\n\n";
        print STDERR "   This repository is governed by the Asymmetric Agent Planning Protocol.\n";
        print STDERR "   Without the 'aapp' toolchain installed, this clone is in INSPECTION-ONLY mode.\n";
        print STDERR "   Commits are locked to prevent un-guarded code and plan desynchronization.\n\n";
        print STDERR "   To enable development and commits, install AAPP globally:\n";
        print STDERR "     git clone https://github.com/aapp-protocol/aapp-kit.git && ./aapp-kit/aapp install\n\n";
        return 1;
    }

    if ( ( $ENV{SKIP_BLAST_RADIUS} // '0' ) eq '1' ) {
        print STDOUT "⚡ [Pre-Commit Notice] Blast Radius and CHANGELOG verification skipped via SKIP_BLAST_RADIUS=1.\n";
        return 0;
    }

    # The checkout root from the one cached rev-parse
    my $repo_root = AAPP::Paths::resolve()->{root};
    return 0 unless defined $repo_root && -d $repo_root;
    my $current_wt_name = File::Basename::basename($repo_root);

    # The staged paths, in one git diff (a rename as its old and new path)
    my ( undef, $staged ) = AAPP::Git::Index::staged_paths();
    my @staged_files = @{$staged};
    return 0 unless @staged_files;

    my ( undef, $cur_branch ) = AAPP::Git::Refs::current_branch();

    # P-75: offline worktree protection
    if ( $cur_branch ne 'offline' ) {
        foreach my $f (@staged_files) {
            if ( $f =~ m{^\.offline/} ) {
                print STDOUT "\n❌ [Pre-Commit] '$f' is staged from the offline worktree.\n";
                print STDOUT "   Files under .offline/ are never committed here: publish them with 'aapp offline sync'.\n";
                print STDOUT "   Unstage it with: git restore --staged -- '$f'\n\n";
                return 1;
            }
        }
    }

    # Adaptive branch protection
    if ( ( $ENV{ALLOW_MAIN_COMMIT} // '0' ) ne '1' ) {
        my $protect_stable = AAPP::Config::get('aapp.protectStable') // 'true';
        if ( $protect_stable ne 'false' && $cur_branch ne '' ) {
            my %protected = map { $_ => 1 } split( /\s+/, AAPP::Config::get('aapp.protectedBranches') // 'main master production' );
            if ( $protected{$cur_branch} ) {
                my @dev_candidates = grep { $_ ne '' } split( /\s+/, AAPP::Config::get('aapp.devBranch') // 'develop dev development' );
                my ( undef, $found ) = AAPP::Git::Refs::refs_present( [ map { ( "refs/heads/$_", "refs/remotes/*/$_" ) } @dev_candidates ] );
                my ($dev_found) = grep { $found->{"refs/heads/$_"} || @{ $found->{"refs/remotes/*/$_"} // [] } } @dev_candidates;
                $dev_found //= '';
                if ( $dev_found ne '' ) {
                    print STDOUT "\n❌ [AAPP Branch Protection] Direct commits to '$cur_branch' are prohibited!\n";
                    print STDOUT "   A development branch ('$dev_found') exists for active engineering.\n\n";
                    print STDOUT "   👉 Switch to your development branch before committing:\n";
                    print STDOUT "      git checkout $dev_found\n\n";
                    print STDOUT "   💡 If this is an intentional release or hotfix commit on '$cur_branch':\n";
                    print STDOUT "      ALLOW_MAIN_COMMIT=1 git commit -m \"...\"\n";
                    print STDOUT "   💡 To permanently allow commits on '$cur_branch':\n";
                    print STDOUT "      git config aapp.protectStable false\n\n";
                    return 1;
                }
            }
        }
    }

    # 0a. Integration lock check (prevent raw commits to parent being integrated)
    if ( defined $cur_branch && $cur_branch ne '' ) {
        my $target_lock_name = "integrate/$cur_branch";
        if ( AAPP::Paths::lock_held($target_lock_name) ) {
            my $lock_dir = AAPP::Paths::lock_path($target_lock_name);
            my $holder_pid = '';
            if ( defined $lock_dir && open( my $fh, '<', "$lock_dir/pid" ) ) {
                $holder_pid = <$fh> // '';
                chomp($holder_pid);
                close($fh);
            }
            my $by_pid = $holder_pid ne '' ? " by PID $holder_pid" : '';
            print STDERR "\n❌ [AAPP Guard] Branch '$cur_branch' is currently locked for integration$by_pid.\n";
            print STDERR "   Raw commits to a landing parent branch are prohibited during active integration.\n\n";
            return 1;
        }
    }

    # Integration lock check (general)
    if ( AAPP::Paths::lock_held('integration') ) {
        print STDOUT "\n❌ [Pre-Commit Concurrency Lock] Project integration lock is engaged!\n";
        print STDOUT "   Another autonomous worker or terminal is currently integrating or merging.\n\n";
        print STDOUT "   👉 Wait for the other process to finish, or inspect stale locks in .git/aapp_*.lock.\n\n";
        return 1;
    }

    # Project pause circuit breaker
    # A commit inside the .plans worktree stages its paths without the '.plans/' prefix.
    my $in_plans    = $current_wt_name eq '.plans';
    my $plans_pre   = $in_plans ? '' : '\.plans/';
    my $paused_file = ( AAPP::Paths::resolve()->{common_dir} // "$repo_root/.git" ) . "/aapp_paused";
    my $shared_paused = $in_plans ? "$repo_root/PAUSED.md" : -d "$repo_root/.plans" ? "$repo_root/.plans/PAUSED.md" : "";
    if ( -f $paused_file || ( $shared_paused ne "" && -f $shared_paused ) ) {
        my $disallowed_in_pause = 0;
        foreach my $f (@staged_files) {
            # P-21: reflection stays open while paused: notes, issues and plan drafts; and the shared
            # pause marker itself, committed by 'pause shared' and removed by 'pause resume'.
            next if $f =~ m{^$plans_pre(?:pickup\.md|pickup/.*|ISSUES\.md|issues.*|current/.*|PAUSED\.md)};
            next if $f =~ m{^(?:CHANGELOG\.md|CODEMAP\.md|ARCHITECTURE\.md)$};
            $disallowed_in_pause = 1;
            last;
        }
        if ($disallowed_in_pause) {
            print STDOUT "\n❌ [Project Circuit Breaker] Commits are refused while the project is PAUSED.\n";
            print STDOUT "   All production code modifications are quarantined.\n\n";
            print STDOUT "   👉 To inspect pause state: aapp pause status\n";
            print STDOUT "   👉 To resume work:        aapp pause resume\n\n";
            return 1;
        }
    }

    # Resolve active plans and blast radius context
    my $plans_root = AAPP::State::plans_root();
    my $plans_dir  = defined $plans_root && -d $plans_root ? $plans_root : ( -d "$repo_root/.plans" ? "$repo_root/.plans" : '' );

    # Fail-closed quarantine in AAPP repositories
    if ( $plans_dir eq '' || !-d "$plans_dir/current" ) {
        my $has_kit = -f "$repo_root/.githooks/blast-radius-guard" || -f "$repo_root/aapp" || -f "$repo_root/.agents/AGENTS.md";
        if ($has_kit) {
            print STDOUT "\n❌ [Pre-Commit Quarantine] AAPP repository detected, but .plans/current is missing or unmounted.\n";
            print STDOUT "   Commits are blocked until planning structure is restored. Run 'aapp init'.\n\n";
            return 1;
        }
    }

    # Check if any non-bypassed files are staged
    my $non_bypass_count = 0;
    foreach my $staged (@staged_files) {
        next if $staged =~ $ALWAYS_ALLOWED_REGEX;
        next if $staged =~ m{^\.(?:plans|agents|offline)/};
        next if $current_wt_name eq '.plans' || $current_wt_name eq '.agents';
        $non_bypass_count++;
    }

    my $active_buf = AAPP::Paths::buffer_path() // "$repo_root/.git/aapp_active_plan";

    my $designated_id = '';
    if ( -f $active_buf ) {
        $designated_id = do { open( my $f, '<', $active_buf ); my $l = <$f>; close($f); defined $l ? ( $l =~ s/^\s+|\s+$//gr ) : '' };
    }

    my $active_plan_path = '';
    my $active_id        = '';

    if ( $designated_id ne '' && $plans_dir ne '' ) {
        opendir( my $dh, "$plans_dir/current" );
        my @pfs = sort grep { /\.md$/ && !/^000-/ } readdir($dh);
        closedir($dh);

        foreach my $pf (@pfs) {
            my $full = "$plans_dir/current/$pf";
            my $b    = File::Basename::basename( $full, '.md' );
            my $pid  = AAPP::State::plan_id($full) // '';
            if ( $pid eq $designated_id || $b eq $designated_id || $b =~ /^\Q$designated_id\E-/ ||
                 $b =~ /^P\Q$designated_id\E-/ || $b =~ /^P-\Q$designated_id\E-/ ) {
                $active_plan_path = $full;
                $active_id        = $pid ne '' ? $pid : $designated_id;
                last;
            }
        }
        if ( $active_plan_path eq '' ) {
            print STDOUT "\n❌ [Pre-Commit Error] Designated active plan '$designated_id' not found in $plans_dir/current/.\n";
            print STDOUT "   Run 'aapp plan-clear' to clear pointer, or 'aapp plan <id>' to switch context.\n\n";
            return 1;
        }
    } elsif ( $plans_dir ne '' ) {
        # Query plans held across other worktrees (fail closed on failure, no eval swallow)
        my @held = AAPP::State::held_plans();
        opendir( my $dh, "$plans_dir/current" );
        my @pfs = sort grep { /\.md$/ && !/^000-/ && !AAPP::MiniPlan::is_mini($_) } readdir($dh);
        closedir($dh);

        my @dev_plans;
        foreach my $pf (@pfs) {
            my $full    = "$plans_dir/current/$pf";
            my $st      = AAPP::Config::plan_status_slug($full);
            my $st_line = AAPP::Config::plan_status_line($full);
            my $b       = File::Basename::basename( $full, '.md' );

            if ( ( defined $st && $st eq 'in-development' ) || !defined $st_line ) {
                my $holder = AAPP::State::plan_held_by( $full, @held );
                if ( defined $holder && $holder ne '' ) {
                    my @ht = AAPP::State::plan_target_paths($full);
                    if (@ht) {
                        foreach my $staged (@staged_files) {
                            next if AAPP::State::is_shared_doc($staged);
                            if ( AAPP::Paths::match_pattern_list( $staged, @ht ) ) {
                                print STDOUT "\n❌ [Pre-Commit Blast Radius Violation] Staged file '$staged' belongs to $b (in $holder).\n";
                                print STDOUT "   Commit it from that worktree, or make the fix inside that plan.\n\n";
                                return 1;
                            }
                        }
                    }
                    next;
                }
                push @dev_plans, $full;
            }
        }

        if ( scalar(@dev_plans) == 1 ) {
            $active_plan_path = $dev_plans[0];
            $active_id        = AAPP::State::plan_id($active_plan_path) // File::Basename::basename( $active_plan_path, '.md' );
        } elsif ( scalar(@dev_plans) > 1 ) {
            if ( $non_bypass_count > 0 ) {
                my $list = join( ',', map { File::Basename::basename( $_, '.md' ) } @dev_plans );
                print STDOUT "\n❌ [Pre-Commit Blast Radius Violation] Multiple plans are currently in development [$list]!\n";
                print STDOUT "   Run 'aapp plan <id>' to designate the active commit context.\n\n";
                return 1;
            }
        }
    }

    # CHANGELOG enforcement
    my $staged_core_count = 0;
    foreach my $f (@staged_files) {
        if ( $f =~ $CORE_CODE_REGEX || ( -f $f && -x $f && index( $f, '.' ) < 0 && do { open( my $fh, '<', $f ); my $first = <$fh> // ''; close($fh); $first =~ /^#!\s*\/.*(?:perl|bash|sh|python|node|ruby|php)/; } ) ) {
            $staged_core_count++;
        }
    }

    if ( $staged_core_count > 0 ) {
        my $changelog_updated = 0;
        foreach my $f (@staged_files) {
            if ( $f eq 'CHANGELOG.md' || $f eq '.plans/CHANGELOG.md' ) {
                $changelog_updated = 1;
                last;
            }
        }

        if ( !$changelog_updated && -d '.plans' ) {
            # Query uncommitted status of CHANGELOG in .plans worktree
            my ( undef, $p_status ) = AAPP::Git::Index::status( { dir => '.plans', paths => ['CHANGELOG.md'] } );
            if ( @{$p_status} ) {
                $changelog_updated = 1;
            } else {
                # Query last commit in .plans worktree to see if it touched CHANGELOG
                my ( undef, $p_paths ) = AAPP::Git::History::commit_paths( 'HEAD', { dir => '.plans' } );
                $changelog_updated = 1 if grep { $_ eq 'CHANGELOG.md' } @{$p_paths};
            }
        }

        if ( !$changelog_updated ) {
            my $cl_mode = AAPP::Config::get('aapp.changelogMode') // 'plan';
            if ( $cl_mode eq 'plan' ) {
                # Read staged CHANGELOG.md; fallback to .plans/CHANGELOG.md when not present
                my ( undef, $cl_blobs ) = AAPP::Git::History::show_many( [ ':CHANGELOG.md', ':.plans/CHANGELOG.md' ] );
                my $staged_cl = $cl_blobs->{':CHANGELOG.md'};
                $staged_cl = $cl_blobs->{':.plans/CHANGELOG.md'} if !defined $staged_cl || $staged_cl eq '';
                $staged_cl //= '';
                if ( $active_id ne '' && _changelog_plan_matches( $staged_cl, $active_id ) ) {
                    $changelog_updated = 1;
                }
                if ( !$changelog_updated && defined $ENV{AAPP_AMENDMENT_OWNER} && $ENV{AAPP_AMENDMENT_OWNER} ne '' ) {
                    if ( _changelog_plan_matches( $staged_cl, $ENV{AAPP_AMENDMENT_OWNER} ) ) {
                        $changelog_updated = 1;
                    }
                }
            }
        }

        if ( !$changelog_updated ) {
            print STDOUT "\n❌ [Pre-Commit Error] Core code files were modified, but CHANGELOG.md was not updated!\n";
            if ( $active_id ne '' ) {
                print STDOUT "   👉 Plan $active_id has no entry under ## [Unreleased] yet. Commit with 'aapp commit',\n";
                print STDOUT "      which writes the plan's declared **Changelog:** entry, or declare it with 'aapp refine'.\n";
            } else {
                print STDOUT "   👉 Please document your changes in CHANGELOG.md (or .plans/CHANGELOG.md) and stage it:\n";
                print STDOUT "      git add CHANGELOG.md\n";
            }
            print STDOUT "\n";
            return 1;
        }
    }

    # CHANGELOG conciseness and single-line bullet invariant
    my ( undef, $max_cl_len ) = AAPP::Config::get_int( 'aapp.changelogMaxLen', DEFAULT_CHANGELOG_MAX_LEN );
    $max_cl_len //= DEFAULT_CHANGELOG_MAX_LEN;
    my %cl_diffs = _changelog_diffs();
    foreach my $cl_name ( 'CHANGELOG.md', '.plans/CHANGELOG.md' ) {
        my $cl_diff = $cl_diffs{$cl_name} // '';
        next if $cl_diff eq '';

        foreach my $raw_line ( split( /\n/, $cl_diff ) ) {
            next unless $raw_line =~ /^\+[^+]/;
            my $line = substr( $raw_line, 1 );
            next if $line !~ /\S/;
            next if $line =~ /^(?:#|<!--|---|___|\*\*\*|\[.*?\]:|All notable changes|.*Keep a Changelog|.*Semantic Versioning)/;

            # Rule 1: Shape Invariant
            if ( $line !~ /^\s*[-*]\s+/ ) {
                print STDOUT "\n❌ [Pre-Commit Error] Changelog entry has unbulleted continuation line!\n";
                print STDOUT "   File: $cl_name\n";
                print STDOUT "   Line: $line\n\n";
                print STDOUT "   👉 Changelog entries must be concise, single-line bullets starting with '- '.\n";
                print STDOUT "   👉 Multi-line paragraphs or unbulleted continuation lines are prohibited.\n\n";
                return 1;
            }

            # Rule 2: Bullet Length Ceiling
            my $line_len = AAPP::Text::char_len($line);
            if ( $line_len > $max_cl_len ) {
                print STDOUT "\n❌ [Pre-Commit Error] Changelog bullet exceeds maximum length ($line_len > $max_cl_len chars)!\n";
                print STDOUT "   File: $cl_name\n";
                print STDOUT "   Line: $line\n\n";
                print STDOUT "   👉 Keep a Changelog requires concise, single-line bullet points (<= $max_cl_len chars).\n";
                print STDOUT "   👉 Move technical blueprints, file lists, and internal implementation mechanics to .plans/ blueprints.\n\n";
                return 1;
            }
        }
    }

    # Portability check
    my @port_files = grep {
        -f $_
            && $_ !~ m{(?:tests/|test/|spec/|.*/tests/|.*pre[-_]?commit.*|\.githooks/)}i
            && $_ !~ m{(?:_test\.|\.test\.|test_)}
    } @staged_files;
    my ( undef, $staged_blobs ) = AAPP::Git::History::show_many( [ map {":$_"} @port_files ] );
    foreach my $f (@port_files) {
        my $content = $staged_blobs->{":$f"};
        next unless defined $content && $content ne '';
        my @match_lines;
        my $ln = 0;
        foreach my $line ( split /\r?\n/, $content ) {
            $ln++;
            if ( $line =~ $PORTABILITY_PATTERN ) {
                push @match_lines, "$ln:$line";
            }
        }
        if (@match_lines) {
            print STDOUT "\n❌ [Pre-Commit Portability Violation] Machine-specific URI or absolute path in '$f'!\n";
            print STDOUT "   Violations found:\n";
            foreach my $m (@match_lines) {
                print STDOUT "     $m\n";
            }
            print STDOUT "\n   👉 Use repository-relative paths or markdown backticks for repo portability.\n\n";
            return 1;
        }
    }

    # Blast radius validation
    if ( $plans_dir ne '' && -d "$plans_dir/current" ) {
        opendir( my $dh, "$plans_dir/current" );
        my @all_pfs = sort grep { /\.md$/ } readdir($dh);
        closedir($dh);

        # Check mini plan exemption
        my @mini_targets;
        if ( $designated_id ne '' ) {
            my $mini_file;
            if ( $designated_id =~ /^#[0-9]+$/ || AAPP::MiniPlan::is_mini($designated_id) ) {
                $mini_file = AAPP::MiniPlan::binding_file( $plans_dir, $designated_id );
            }
            if ( defined $mini_file ) {
                @mini_targets = AAPP::State::plan_target_paths($mini_file);
            }
        }

        foreach my $pf (@all_pfs) {
            my $full = "$plans_dir/current/$pf";
            if ( AAPP::Config::plan_status_is( $full, 'blocked' ) ) {
                my @bt = AAPP::State::plan_target_paths($full);
                if (@bt) {
                    foreach my $staged (@staged_files) {
                        next if $staged =~ $ALWAYS_ALLOWED_REGEX;
                        next if $staged =~ m{^\.(?:plans|agents|offline)/};
                        next if $current_wt_name eq '.plans' || $current_wt_name eq '.agents';
                        if ( @mini_targets && AAPP::Paths::match_pattern_list( $staged, @mini_targets ) ) {
                            next;
                        }
                        if ( AAPP::Paths::match_pattern_list( $staged, @bt ) ) {
                            print STDOUT "\n❌ [Pre-Commit Blast Radius Violation] Plan '$pf' is BLOCKED! Staged file '$staged' belongs to a blocked plan.\n";
                            print STDOUT "   All commits against a BLOCKED plan are refused.\n\n";
                            AAPP::Logger::log_event( 'guard', 'check', { decision => 'deny', path => $staged, reason => 'blocked' } );
                            return 1;
                        }
                    }
                }
            }
        }

        # Enforce blast radius for active plan
        if ( $active_plan_path ne '' ) {
            my $active_bname = File::Basename::basename($active_plan_path);
            if ( AAPP::Config::plan_status_is( $active_plan_path, 'blocked' ) ) {
                print STDOUT "\n❌ [Pre-Commit Blast Radius Violation] Active plan '$active_bname' is BLOCKED!\n";
                print STDOUT "   All commits are refused while a plan is marked 🟥 BLOCKED.\n\n";
                AAPP::Logger::log_event( 'guard', 'check', { decision => 'deny', path => '', active_plan => $active_id, reason => 'blocked' } );
                return 1;
            }

            # TDD checks
            if ( AAPP::State::plan_has_required_test_files($active_plan_path) ) {
                my $plan_st = AAPP::Config::plan_status_slug($active_plan_path) // '';
                if ( $plan_st eq 'frozen' || $plan_st eq 'in-development' ) {
                    my $rc = AAPP::State::plan_tdd_correspondence( $active_plan_path, 'Pre-Commit TDD' );
                    if ( $rc != RETURN_OK ) {
                        AAPP::Logger::log_event( 'guard', 'check', { decision => 'deny', path => '', active_plan => $active_id, reason => 'tdd_correspondence' } );
                        return 1;
                    }
                    if ( $plan_st eq 'in-development' && $current_wt_name ne '.plans' && $current_wt_name ne '.agents' ) {
                        my $paths = AAPP::Paths::resolve();
                        my $primary_root = $paths ? ( $paths->{primary_root} // '' ) : '';
                        my @req_test_files = AAPP::State::plan_required_test_files($active_plan_path);
                        foreach my $tf (@req_test_files) {
                            if ( !-f "$repo_root/$tf" && ( $primary_root eq '' || !-f "$primary_root/$tf" ) && !-f $tf ) {
                                print STDOUT "\n❌ [Pre-Commit TDD Violation] Required test file '$tf' is missing from disk!\n";
                                print STDOUT "   Active plan : $active_bname\n";
                                print STDOUT "   Status      : ⚡ In Development\n\n";
                                AAPP::Logger::log_event( 'guard', 'check', { decision => 'deny', path => $tf, active_plan => $active_id, reason => 'missing_test_file' } );
                                return 1;
                            }
                        }
                    }
                }
            }

            # The files the plan's approved requests grant (P-130: the one reader)
            my $decisions = decide_boundary(
                _read_text($active_plan_path),
                \@staged_files,
                {   granted   => [ AAPP::State::granted_paths($active_plan_path) ],
                    mini      => \@mini_targets,
                    kit_mount => ( $current_wt_name eq '.plans' || $current_wt_name eq '.agents' ) ? 1 : 0,
                }
            );
            foreach my $d ( @{$decisions} ) {
                next if $d->{reason} !~ /\A(?:target|oob_only|out_of_bounds|undeclared_target)\z/;
                AAPP::Logger::log_event( 'guard', 'check', { decision => $d->{decision}, path => $d->{path}, active_plan => $active_id, reason => $d->{reason} } );
                next if $d->{decision} eq 'allow';
                if ( $d->{reason} eq 'out_of_bounds' ) {
                    print STDOUT "\n❌ [Pre-Commit Blast Radius Violation] File '$d->{path}' is explicitly OUT OF BOUNDS in active plan '$active_bname'.\n";
                    print STDOUT "   All modifications to this path are strictly prohibited by protocol.\n\n";
                } else {
                    print STDOUT "\n❌ [Pre-Commit Blast Radius Violation] File '$d->{path}' is outside declared Target Files of active plan '$active_bname'.\n";
                    print STDOUT "   Modify Section 4 (Blast Radius) of the active blueprint before touching this file.\n\n";
                }
                return 1;
            }
        }
    }

    # Frozen plan design lock & group plan Architecture & Codemap check
    my @lock_files;
    foreach my $staged (@staged_files) {
        next unless $staged =~ m{^$plans_pre(?:current|done)/([^/]+)\.md$};
        my $stem = $1;
        push @lock_files, $staged if $stem !~ /^000-/ && !AAPP::MiniPlan::is_mini($stem);
    }
    my ( undef, $plan_blobs ) = AAPP::Git::History::show_many( [ map { ( "HEAD:$_", ":$_" ) } @lock_files ] );
    foreach my $staged (@lock_files) {
        my $head_content = $plan_blobs->{"HEAD:$staged"};
        next unless defined $head_content && $head_content ne '';

        my $head_line = AAPP::Config::status_line_of_lines( split( /\n/, $head_content ) );
        my $head_st   = defined $head_line ? ( AAPP::Config::plan_state_for_status_line($head_line) // '' ) : '';
        next unless $head_st eq 'frozen' || $head_st eq 'in-development' || $head_st eq 'done';

        my $idx_content = $plan_blobs->{":$staged"};
        next unless defined $idx_content && $idx_content ne '';

        my $head_sec2 = _extract_plan_section( $head_content, 2 );
        my $idx_sec2  = _extract_plan_section( $idx_content,  2 );
        my $head_sec4 = _extract_plan_section( $head_content, 4 );
        my $idx_sec4  = _extract_plan_section( $idx_content,  4 );

        # The Decisions lines this commit adds to a group plan's own ledger (P-130)
        my $is_group = $head_content =~ /^#\s+.*?Group\s+Plan/m ? 1 : 0;
        my %h_lines  = map { $_ => 1 } split( /\r?\n/, $head_content );
        my @added_d  = $is_group ? grep { !$h_lines{$_} && /^- \*\*D[0-9]+\*\* / } split( /\r?\n/, $idx_content ) : ();

        # A group plan's §2 changes with a Decisions line naming its heading
        my $sec2_ok = $head_sec2 eq $idx_sec2;
        if ( !$sec2_ok && $is_group ) {
            my ($h2) = $idx_sec2 =~ /^## (?:[^0-9\n]*\s)?2\.\s*(.+?)\s*$/m;
            $sec2_ok = defined $h2 && grep { /· § (?:2\.\s*)?\Q$h2\E ·/ } @added_d;
        }
        my $design_violation = '';
        if ( !$sec2_ok ) {
            $design_violation = 'Section 2 (Technical Blueprint)';
        }
        if ( $head_sec4 ne $idx_sec4 ) {
            $design_violation = $design_violation ne '' ? "$design_violation and Section 4 (Blast Radius & System Boundaries)" : 'Section 4 (Blast Radius & System Boundaries)';
        }

        # Amendment records are not design (P-130)
        if ( $head_sec4 ne $idx_sec4 && $sec2_ok && _lock_amendments_only( $head_sec4, $idx_sec4 ) ) {
            $design_violation = '';
        }

        # Group plan Architecture & Codemap check
        if ($is_group) {
            my ( $h_fences, $h_out ) = _lock_group_fences($head_content);
            my ( $i_fences, $i_out ) = _lock_group_fences($idx_content);
            if ( $h_out ne $i_out ) {
                $design_violation = ( $design_violation ne '' ? "$design_violation and " : '' ) . "the group's ## Architecture & Codemap (text outside its sections)";
            } else {
                my %all_keys = map { $_ => 1 } ( keys %$h_fences, keys %$i_fences );
                my @changed_sec;
                foreach my $k ( keys %all_keys ) {
                    if ( ( $h_fences->{$k} // '' ) ne ( $i_fences->{$k} // '' ) ) {
                        push @changed_sec, $k;
                    }
                }
                if (@changed_sec) {
                    # Each changed section needs its Decisions line added to the group's own ledger (P-130)
                    my $approved_decisions = join( "\n", @added_d ) . "\n";
                    my @missing;
                    foreach my $cs (@changed_sec) {
                        my $clean_cs = $cs =~ s/^#+\s*//r;
                        if ( index( $approved_decisions, $clean_cs ) < 0 ) {
                            push @missing, $clean_cs;
                        }
                    }
                    if (@missing) {
                        $design_violation = ( $design_violation ne '' ? "$design_violation and " : '' ) . "the group's ## Architecture & Codemap (no Decisions line in its Amendments Ledger for: " . join( ', ', @missing ) . ")";
                    }
                }
            }
        }

        if ( $design_violation ne '' ) {
            print STDOUT "\n❌ [Pre-Commit Design Lock Violation] Cannot edit locked design sections of a frozen plan!\n";
            print STDOUT "   Staged plan : $staged\n";
            print STDOUT "   Violation   : Attempted modifications to $design_violation\n";
            print STDOUT "   Status      : 🔷 Frozen (Design Locked)\n\n";
            print STDOUT "   👉 To resolve this:\n";
            print STDOUT "      1. Revert changes to Section 2 and Section 4.\n";
            print STDOUT "      2. Or unfreeze the plan by changing status back to '📝 Refining' before amending the design.\n\n";
            AAPP::Logger::log_event( 'health', 'veto', { pair => 'pair1', file => $staged, reason => 'frozen_design_lock' } );
            return 1;
        }
    }

    # Group member ARCHITECTURE.md rule
    if ( $active_plan_path ne '' ) {
        my $member_group = AAPP::State::plan_field( $active_plan_path, 'Group' );
        if ( defined $member_group && $member_group ne '' ) {
            foreach my $f (@staged_files) {
                if ( $f eq 'ARCHITECTURE.md' ) {
                    my $b = File::Basename::basename( $active_plan_path, '.md' );
                    print STDOUT "\n❌ [Pre-Commit Group Rule] $b is a member of group $member_group.\n";
                    print STDOUT "   ARCHITECTURE.md changes go into ${member_group}'s '## Architecture & Codemap' section; its 'done' applies them.\n\n";
                    return 1;
                }
            }
        }
    }

    # Documentation reminder
    my $docs_updated = 0;
    foreach my $f (@staged_files) {
        if ( $f =~ m{^(?:README\.md|MANUAL\.md|COOKBOOK\.md|docs/.*|CODEMAP\.md|ARCHITECTURE\.md|\.agents/CODEMAP\.md|\.agents/ARCHITECTURE\.md)$} ) {
            $docs_updated = 1;
            last;
        }
    }
    if ( !$docs_updated && -d '.agents' ) {
        my ( undef, $ag_status ) = AAPP::Git::Index::status( { dir => '.agents' } );
        $docs_updated = 1 if grep { $_->{path} =~ /(?:CODEMAP|ARCHITECTURE)\.md/ } @{$ag_status};
    }
    my $docs_gov = AAPP::Config::get('aapp.docs') // 'true';
    if ( $docs_gov ne 'false' ) {
        my $member_group = $active_plan_path ne '' ? AAPP::State::plan_field( $active_plan_path, 'Group' ) : undef;
        if ( $staged_core_count > 0 && defined $member_group && $member_group ne '' ) {
            print STDOUT "ℹ️  [Pre-Commit Reminder] ARCHITECTURE.md and CODEMAP.md changes for this work go into ${member_group}'s '## Architecture & Codemap' section.\n";
        } elsif ( $staged_core_count > 0 && !$docs_updated ) {
            print STDOUT "⚠️  [Pre-Commit Reminder] Documentation (README.md, ARCHITECTURE.md, or .agents/CODEMAP.md) was not updated.\n";
            print STDOUT "   If this commit introduces new interfaces, routes, or behaviors, ensure documentation stays in sync.\n";
        }
    }

    # Issue roadmap & ledger hygiene
    my $roadmap_file = AAPP::State::ledger_path( 'roadmap', $repo_root );
    my $ROADMAP_RESOLVED_RE = qr{^[ \t]*(?:[0-9]+\.|-[ \t]*\[[ xX]?\]|\*)[ \t]*`?(?:(?:#|ISSUE-)?[0-9]+|#(?:[0-9]+|[A-Z][A-Z0-9]*-[0-9]+))`?.*(?:✅|[Rr]esolved)}m;
    if ( defined $roadmap_file && -f $roadmap_file ) {
        my $content = _read_text($roadmap_file) // '';
        if ( $content =~ $ROADMAP_RESOLVED_RE ) {
            my @lines = grep { $_ !~ $ROADMAP_RESOLVED_RE } split( /\r?\n/, $content );
            open my $fh, '>:encoding(UTF-8)', $roadmap_file;
            print $fh join( "\n", @lines ), "\n";
            close $fh;
            # Re-stage the pruned roadmap file
            my ($staged_rc) = AAPP::Git::Index::stage( [$roadmap_file] );
            print STDOUT "⚠️  [Pre-Commit Notice] Could not stage the pruned $roadmap_file: " . AAPP::Git::last_error() . "\n" if $staged_rc != RETURN_OK;
            print STDOUT "🧹 [Pre-Commit Notice] Auto-pruned resolved issues from " . File::Basename::basename($roadmap_file) . "\n";
        }
    }

    my $issues_file = AAPP::State::ledger_path( 'issues', $repo_root );
    my $ISSUES_RESOLVED_ROW_RE = qr{^[ \t]*\|[ \t]*`?(?:(?:#|ISSUE-)?[0-9]+|#(?:[0-9]+|[A-Z][A-Z0-9]*-[0-9]+))`?.*(?:✅|[Rr]esolved)}m;
    if ( defined $issues_file && -f $issues_file ) {
        my $active_issues_text = _read_text($issues_file) // '';
        if ( $active_issues_text =~ $ISSUES_RESOLVED_ROW_RE ) {
            print STDOUT "\n❌ [Pre-Commit Violation] Found resolved issue in active " . File::Basename::basename($issues_file) . ".\n";
            print STDOUT "   The Relocation Invariant requires resolved rows to be moved to .plans/done/000-issues-archive.md.\n";
            print STDOUT "   Resolution is a physical row relocation, never an in-place status badge.\n\n";
            AAPP::Logger::log_event( 'health', 'veto', { pair => 'pair8', file => $issues_file, reason => 'resolved_row_in_active_ledger' } );
            return 1;
        }
    }

    # Atomic commit mode check
    if ( ( $ENV{AAPP_COMMIT_HELPER} // '0' ) ne '1' && $active_plan_path ne '' ) {
        my $active_st = AAPP::Config::plan_status_slug($active_plan_path) // '';
        if ( $active_st eq 'in-development' ) {
            my $commit_mode = AAPP::Config::get('aapp.commitMode') // 'atomic';
            if ( $commit_mode eq 'atomic' ) {
                my @commits = AAPP::State::plan_commits($active_plan_path);
                if (@commits) {
                    my $first_sha = $commits[0];
                    my $touches_code = 0;
                    foreach my $s (@staged_files) {
                        next if $s =~ $ALWAYS_ALLOWED_REGEX;
                        next if $s =~ m{^\.(?:plans|agents)/};
                        next if $current_wt_name eq '.plans' || $current_wt_name eq '.agents';
                        $touches_code = 1;
                        last;
                    }
                    if ($touches_code) {
                        print STDOUT "\n❌ [Pre-Commit Commit Mode] aapp.commitMode=atomic: $active_id already has commit $first_sha.\n";
                        print STDOUT "   Fold changes in with 'aapp commit amend', or set aapp.commitMode=microcommits.\n\n";
                        return 1;
                    }
                }
            }
            print STDOUT "💡 $active_id is active: record this commit with 'aapp commit adopt <sha>' (or commit through 'aapp commit').\n";
        }
    }

    # Syntax checks (baseline: bash, python, php, json schema)
    my %has_bin;
    my $check_bin = sub {
        my ($bin) = @_;
        return $has_bin{$bin} if exists $has_bin{$bin};
        $has_bin{$bin} = ( grep { -x "$_/$bin" } split( /:/, $ENV{PATH} // '' ) ) ? 1 : 0;
        return $has_bin{$bin};
    };

    foreach my $f (@staged_files) {
        next unless -f $f;

        if ( $f =~ /\.(?:sh|bash)$/ ) {
            # External bash execution required for shell script syntax check
            my $rc = system( 'bash', '-n', $f );
            if ( $rc != 0 ) {
                print STDERR "❌ [Pre-Commit Error] Bash Syntax Error in staged file: $f\n";
                return 1;
            }
        }

        if ( $f =~ /\.py$/ ) {
            if ( $check_bin->('python3') ) {
                # External python3 execution required for python script compilation syntax check
                my $rc = system( 'python3', '-c', 'import sys; compile(open(sys.argv[1], "rb").read(), sys.argv[1], "exec")', $f );
                if ( $rc != 0 ) {
                    print STDERR "❌ [Pre-Commit Error] Python Syntax Error in staged file: $f\n";
                    return 1;
                }
            }
        }

        if ( $f =~ /\.php$/ ) {
            if ( $check_bin->('php') ) {
                # External php execution required for PHP linting syntax check
                my $rc = system( 'php', '-l', $f );
                if ( $rc != 0 ) {
                    print STDERR "❌ [Pre-Commit Error] PHP Syntax Error in staged file: $f\n";
                    return 1;
                }
            }
        }

        if ( $f =~ m{^schema/.*\.json$} ) {
            # In-process JSON schema validation without external python3 process
            my $txt = _read_text($f);
            my ( $j_ok, undef ) = defined $txt ? AAPP::JSON::decode($txt) : ( 0, undef );
            if ( !$j_ok ) {
                print STDERR "❌ [Pre-Commit Error] Invalid JSON syntax in schema file: $f\n";
                return 1;
            }
        }
    }

    print STDOUT "✅ [Git Pre-Commit] Pre-commit checks passed successfully!\n";
    return 0;
}

1;
