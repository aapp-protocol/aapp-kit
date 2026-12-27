package AAPP::Hooks::PreCommit;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Spec ();
use File::Temp ();
use Cwd ();

use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_ERROR RETURN_FAIL RETURN_NOT_FOUND DEFAULT_CHANGELOG_MAX_LEN DEFAULT_PROTECTED_BRANCHES);
use AAPP::Paths ();
use AAPP::Config ();
use AAPP::Amend ();
use AAPP::Doc::Head ();
use AAPP::Doc::Plan ();
use AAPP::Doc::Group ();
use AAPP::Doc::Ledger ();
use AAPP::Doc::Targets ();
use AAPP::Implemented ();
use AAPP::Text ();
use AAPP::JSON ();
use AAPP::Logger ();
use AAPP::Signals ();
use AAPP::MiniPlan ();
use AAPP::State ();
use AAPP::Health ();
use AAPP::Git ();
use AAPP::Git::Refs ();
use AAPP::Git::History ();
use AAPP::Git::Index ();
use AAPP::Signing ();

our $ALWAYS_ALLOWED_REGEX = qr{^(?:README\.md|MANUAL\.md|CHEATSHEET\.md|COOKBOOK\.md|CODEMAP\.md|ARCHITECTURE\.md|CHANGELOG\.md|ISSUES\.md|\.plans/.*|\.agents/.*|\.offline/.*|docs/.*|\.gitignore|\.gitattributes|package\.json|package-lock\.json|composer\.json|composer\.lock|go\.mod|go\.sum|Cargo\.toml|Cargo\.lock|pyproject\.toml|requirements\.txt)$};
our $CORE_CODE_REGEX     = qr{\.(?:pm|pl|t|php|js|jsx|ts|tsx|py|go|rs|c|cpp|h|hpp|java|rb|css|scss|sql|html|sh|bash|zsh)$|^schema/.*\.json$|^aapp$};
# The only files under .plans/pickup/ a commit may stage; everything else there is private.
our @PICKUP_KEEP_FILES = qw(.gitignore .gitkeep);
my $_f_uri = "file:" . "///";
our $PORTABILITY_PATTERN  = qr{(\]\($_f_uri|<$_f_uri|$_f_uri(?:home|Users|root|tmp|var|etc|opt|usr|srv|[a-zA-Z]:)|\]\((?:/home/|/Users/|/root/|[a-zA-Z]:[/\\\\]))};

# Usage     : my @names = AAPP::Hooks::PreCommit::protected_branches()
# Purpose   : The branches a direct commit is refused on (aapp.protectedBranches), DEFAULT_PROTECTED_BRANCHES
#             when unset or empty.
# Returns   : The branch names.
sub protected_branches
{
    my $names = AAPP::Config::get('aapp.protectedBranches') // '';
    return split( ' ', $names ne '' ? $names : DEFAULT_PROTECTED_BRANCHES );
}

# Usage     : my $rc = _signing_refusal($dir); return $rc if defined $rc;
# Purpose   : With aapp.requireGpgSigning on, refuses a commit git would not sign, naming the setting and
#             the fix (signing.veto); a value that is not a boolean refuses too. Off: no git call.
# Returns   : The hook's exit code (1) for a refusal, or undef.
sub _signing_refusal
{
    my ($dir) = @_;
    my ( $r_rc, $on ) = AAPP::Signing::required();
    if ( $r_rc != RETURN_OK ) {
        AAPP::Logger::log_event( 'signing', 'veto', { reason => 'invalid_setting', scope => '', file => '' } );
        return AAPP::Logger::hook_refuse( $on, "Set $AAPP::Signing::KEY to true or false." );
    }
    return if !$on;
    my ( $w_rc, $will ) = AAPP::Signing::will_sign($dir);
    if ( $w_rc != RETURN_OK ) {
        return AAPP::Logger::hook_refuse($will);
    }
    return if $will->{sign};
    AAPP::Logger::log_event( 'signing', 'veto', { reason => 'gpgsign_off', scope => $will->{scope}, file => $will->{file} } );
    return AAPP::Logger::hook_refuse( AAPP::Signing::refusal_text($will) );
}

# Usage     : my @paths = _pickup_private(\@staged, $in_plans)
# Purpose   : The staged files under .plans/pickup/ (pickup/ inside the .plans worktree) that are neither
#             a keep file nor a deletion: the private files a commit would publish.
# Returns   : The paths, as staged.
sub _pickup_private
{
    my ( $staged, $in_plans ) = @_;
    my $prefix = $in_plans ? 'pickup/' : '.plans/pickup/';
    my %keep   = map { ( "$prefix$_" => 1 ) } @PICKUP_KEEP_FILES;
    my @found;
    foreach my $f ( grep { index( $_, $prefix ) == 0 && !$keep{$_} } @{$staged} ) {
        my ( undef, $tracked ) = AAPP::Git::Index::is_tracked($f);
        push @found, $f if $tracked;
    }
    return @found;
}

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

# Usage     : my $text = _section_text($doc, 'Blast Radius')
# Purpose   : A section of a plan document (found by name): its heading and lines,
#             without endings, joined by newlines.
# Returns   : The text ('' when the plan has no such section).
sub _section_text
{
    my ( $doc, $key ) = @_;
    my $list = $doc->section_list($key) or return '';
    return join( "\n", map { AAPP::Doc::bare($_) } $doc->_flatten($list) );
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

# Usage     : my ($rest, @amends) = _split_amendments($doc)
# Purpose   : A plan's §4 apart from its '### Amendments' sub-block (its lines up to its trailing blank
#             lines and rule; a fence item in it stays with the rest).
# Returns   : (the other lines joined, the sub-block's lines), without their endings.
sub _split_amendments
{
    my ($doc) = @_;
    my ($list) = $doc->sub_blocks('Blast Radius');
    return ('') if !$list;
    my $sub = $doc->sub_block( 'Blast Radius', ( AAPP::Doc::heading($AAPP::Amend::AMENDS_HEADING) )[1] );
    my ( @rest, @am );
    foreach my $item ( @{$list} ) {
        if ( !$sub || !ref($item) || $item != $sub ) {
            push @rest, $doc->_flatten($item);
            next;
        }
        my $end = AAPP::Doc::content_end($sub);
        foreach my $i ( 1 .. $#{$sub} ) {
            if ( $i < $end && !ref( $sub->[$i] ) ) {
                push @am, $sub->[$i];
            } else {
                push @rest, $doc->_flatten( $sub->[$i] );
            }
        }
    }
    return ( join( "\n", map { AAPP::Doc::bare($_) } @rest ), map { AAPP::Doc::bare($_) } @am );
}

# Usage     : my $valid = _lock_amendments_only($head_doc, $idx_doc)
# Purpose   : §4 changed by amendment records only (P-130): entries under '### Amendments' (deviations,
#             a plan's own requests and their states, an owner's landed records), and Target Files lines
#             '- [x] `<path>` -> R<n> (by P-<id>)' whose record is there too (an owner's record, or the
#             plan's own request line closed landed, P-246). No deviation or record is
#             taken away; the rest of §4 is as it was.
# Returns   : 1 or 0.
sub _lock_amendments_only
{
    my ( $head_doc, $idx_doc ) = @_;
    my ( $h_rest, @h_am ) = _split_amendments($head_doc);
    my ( $i_rest, @i_am ) = _split_amendments($idx_doc);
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
    my %record = map { my $r = AAPP::Doc::Ledger::owner_record_parse($_); $r ? ( "$r->{n}|$r->{path}|$r->{requester}" => 1 ) : () } @i_am;
    foreach my $r ( grep { defined && $_->{state} =~ /^closed · landed `/ } map { AAPP::Amend::parse_request($_) } @i_am ) {
        $record{"$r->{n}|$r->{path}|$r->{requester}"} = 1;
    }
    foreach my $line ( grep { $_ !~ /^\s*$/ } @added ) {
        my $t = AAPP::Doc::Targets::owner_target_parse($line);
        return 0 if !$t || !$record{"$t->{n}|$t->{path}|$t->{requester}"};
    }
    foreach my $line ( grep { $_ !~ /^\s*$/ } @i_am ) {
        return 0 if !defined AAPP::Doc::Ledger::deviation_parse($line) && !defined AAPP::Amend::parse_request($line) && !defined AAPP::Doc::Ledger::owner_record_parse($line);
    }
    my %now = map { $_ => 1 } @i_am;
    foreach my $line ( grep { $_ !~ /^\s*$/ && !defined AAPP::Amend::parse_request($_) } @h_am ) {
        return 0 if !$now{$line};
    }
    return 1;
}

# Usage     : my ($changed, $outside) = _lock_group_docs($head_doc, $idx_doc)
# Purpose   : A group plan's Architecture & Codemap per entry (AAPP::Doc::Group::docs_split): each fenced
#             section and each '### Remove' line, by its file and heading; base lines are no entry's text.
# Returns   : (array ref of the headings whose entry changed, appeared or went; 1 when the text outside the
#             entries changed, else 0).
sub _lock_group_docs
{
    my ( $head_doc, $idx_doc ) = @_;
    return ( [], 1 ) if ( $idx_doc->type() // '' ) ne 'group';
    my ( $head, $h_out ) = $head_doc->docs_split();
    my ( $idx,  $i_out ) = $idx_doc->docs_split();
    my %all = ( %{$head}, %{$idx} );
    my %changed;
    foreach my $key ( keys %all ) {
        my ( $was, $is ) = map { $_->{$key} ? "$_->{$key}{type}\n$_->{$key}{text}" : '' } $head, $idx;
        $changed{ $all{$key}{heading} } = 1 if $was ne $is;
    }
    return ( [ sort keys %changed ], join( "\n", @{$h_out} ) ne join( "\n", @{$i_out} ) ? 1 : 0 );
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
    my @targets = ( AAPP::Doc::Targets::text_paths( $text, 'targets' ), @{ $opt->{granted} // [] } );
    my @oob     = AAPP::Doc::Targets::text_paths( $text, 'oob' );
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
    AAPP::Logger::hook_start('pre-commit');
    AAPP::Signals::install();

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
        return AAPP::Logger::hook_refuse( "'aapp' command not found in PATH or ~/.local/bin.",
            'This repository is governed by the Asymmetric Agent Planning Protocol.',
            "Without the 'aapp' toolchain installed, this clone is in INSPECTION-ONLY mode.",
            'Commits are locked to prevent un-guarded code and plan desynchronization.',
            'To enable development and commits, install AAPP globally:',
            '  git clone https://github.com/aapp-protocol/aapp-kit.git && ./aapp-kit/aapp install' );
    }

    # The checkout root from the one cached rev-parse
    my $repo_root = AAPP::Paths::resolve()->{root};
    return 0 unless defined $repo_root && -d $repo_root;
    my $current_wt_name = File::Basename::basename($repo_root);

    # The staged paths, in one git diff (a rename as its old and new path)
    my ( undef, $staged ) = AAPP::Git::Index::staged_paths();
    my @staged_files = @{$staged};
    return 0 unless @staged_files;

    # P-248: .plans/pickup/ is private; checked before any switch can skip the hook.
    my ($private) = _pickup_private( \@staged_files, $current_wt_name eq '.plans' );
    if ( defined $private ) {
        return AAPP::Logger::hook_refuse( "'$private' is private: files under .plans/pickup/ are never committed.",
            'Keep it there untracked; copy into pickup.md only what may be published.',
            "Unstage it with: git restore --staged -- '$private'" );
    }

    # P-148: a commit that would not be signed while signing is required; also before any switch.
    my $unsigned = _signing_refusal($repo_root);
    return $unsigned if defined $unsigned;

    if ( ( $ENV{SKIP_BLAST_RADIUS} // '0' ) eq '1' ) {
        AAPP::Logger::print_msg( RETURN_OK, 'Blast Radius and CHANGELOG verification skipped via SKIP_BLAST_RADIUS=1.', 0 );
        return 0;
    }

    my ( undef, $cur_branch ) = AAPP::Git::Refs::current_branch();

    # P-75: offline worktree protection
    if ( $cur_branch ne 'offline' ) {
        foreach my $f (@staged_files) {
            if ( $f =~ m{^\.offline/} ) {
                return AAPP::Logger::hook_refuse( "'$f' is staged from the offline worktree.",
                    "Files under .offline/ are never committed here: publish them with 'aapp offline sync'.",
                    "Unstage it with: git restore --staged -- '$f'" );
            }
        }
    }

    # Adaptive branch protection
    if ( ( $ENV{ALLOW_MAIN_COMMIT} // '0' ) ne '1' ) {
        my $protect_stable = AAPP::Config::get('aapp.protectStable') // 'true';
        if ( $protect_stable ne 'false' && $cur_branch ne '' ) {
            my %protected = map { $_ => 1 } protected_branches();
            if ( $protected{$cur_branch} ) {
                my @dev_candidates = grep { $_ ne '' } split( /\s+/, AAPP::Config::get('aapp.devBranch') // 'develop dev development' );
                my ( undef, $found ) = AAPP::Git::Refs::refs_present( [ map { ( "refs/heads/$_", "refs/remotes/*/$_" ) } @dev_candidates ] );
                my ($dev_found) = grep { $found->{"refs/heads/$_"} || @{ $found->{"refs/remotes/*/$_"} // [] } } @dev_candidates;
                $dev_found //= '';
                if ( $dev_found ne '' ) {
                    return AAPP::Logger::hook_refuse( "[Branch Protection] Direct commits to '$cur_branch' are prohibited!",
                        "A development branch ('$dev_found') exists for active engineering.",
                        'Switch to your development branch before committing:', "   git checkout $dev_found",
                        "If this is an intentional release or hotfix commit on '$cur_branch':", '   ALLOW_MAIN_COMMIT=1 git commit -m "..."',
                        "To permanently allow commits on '$cur_branch':", '   git config aapp.protectStable false' );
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
            return AAPP::Logger::hook_refuse( "Branch '$cur_branch' is currently locked for integration$by_pid.",
                'Raw commits to a landing parent branch are prohibited during active integration.' );
        }
    }

    # Integration lock check (general)
    if ( AAPP::Paths::lock_held('integration') ) {
        return AAPP::Logger::hook_refuse( '[Concurrency Lock] Project integration lock is engaged!',
            'Another autonomous worker or terminal is currently integrating or merging.',
            'Wait for the other process to finish, or inspect stale locks in .git/aapp_*.lock.' );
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
            return AAPP::Logger::hook_refuse( '[Project Circuit Breaker] Commits are refused while the project is PAUSED.',
                'All production code modifications are quarantined.', 'To inspect pause state: aapp pause status',
                'To resume work:        aapp pause resume' );
        }
    }

    # Resolve active plans and blast radius context
    my $plans_root = AAPP::State::plans_root();
    my $plans_dir  = defined $plans_root && -d $plans_root ? $plans_root : ( -d "$repo_root/.plans" ? "$repo_root/.plans" : '' );

    # Fail-closed quarantine in AAPP repositories
    if ( $plans_dir eq '' || !-d "$plans_dir/current" ) {
        my $has_kit = -f "$repo_root/.githooks/blast-radius-guard" || -f "$repo_root/aapp" || -f "$repo_root/.agents/AGENTS.md";
        if ($has_kit) {
            return AAPP::Logger::hook_refuse( '[Quarantine] AAPP repository detected, but .plans/current is missing or unmounted.',
                "Commits are blocked until planning structure is restored. Run 'aapp init'." );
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

    # Each plan read once, when first needed.
    my %docs;
    my $doc_of = sub { my ($pf) = @_; return $docs{$pf} //= AAPP::Doc::Head->plan_doc($pf) };

    if ( $designated_id ne '' && $plans_dir ne '' ) {
        opendir( my $dh, "$plans_dir/current" );
        my @pfs = sort grep { /\.md$/ && !/^000-/ } readdir($dh);
        closedir($dh);

        foreach my $pf (@pfs) {
            my $full = "$plans_dir/current/$pf";
            my $b    = File::Basename::basename( $full, '.md' );
            my $pid  = $doc_of->($full)->plan_id() // '';
            if ( $pid eq $designated_id || $b eq $designated_id || $b =~ /^\Q$designated_id\E-/ ||
                 $b =~ /^P\Q$designated_id\E-/ || $b =~ /^P-\Q$designated_id\E-/ ) {
                $active_plan_path = $full;
                $active_id        = $pid ne '' ? $pid : $designated_id;
                last;
            }
        }
        if ( $active_plan_path eq '' ) {
            return AAPP::Logger::hook_refuse( "Designated active plan '$designated_id' not found in $plans_dir/current/.",
                "Run 'aapp plan active clear' to clear the pointer, or 'aapp plan active <id>' to switch context." );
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
            my $doc     = $doc_of->($full);
            my $st      = $doc->status_slug();
            my $st_line = $doc->header('Status');
            my $b       = File::Basename::basename( $full, '.md' );

            if ( ( defined $st && AAPP::Implemented::holds_targets($st) ) || !defined $st_line ) {
                my $holder = AAPP::State::plan_held_by( $doc, @held );
                if ( defined $holder && $holder ne '' ) {
                    my @ht = AAPP::Doc::Targets::paths( $doc, 'targets' );
                    if (@ht) {
                        foreach my $staged (@staged_files) {
                            next if AAPP::Paths::is_shared_doc($staged);
                            if ( AAPP::Paths::match_pattern_list( $staged, @ht ) ) {
                                return AAPP::Logger::hook_refuse( "[Blast Radius] Staged file '$staged' belongs to $b (in $holder).",
                                    'Commit it from that worktree, or make the fix inside that plan.' );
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
            $active_id        = $doc_of->($active_plan_path)->plan_id() // File::Basename::basename( $active_plan_path, '.md' );
        } elsif ( scalar(@dev_plans) > 1 ) {
            if ( $non_bypass_count > 0 ) {
                my $list = join( ',', map { File::Basename::basename( $_, '.md' ) } @dev_plans );
                return AAPP::Logger::hook_refuse( "[Blast Radius] Multiple plans are currently in development [$list]!",
                    "Run 'aapp plan active <id>' to designate the active commit context." );
            }
        }
    }

    # CHANGELOG enforcement (never for .agents/* rules/hooks)
    my $staged_core_count = 0;
    foreach my $f ( $current_wt_name eq '.agents' ? () : @staged_files ) {
        next if $f =~ m{^\.agents/};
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
                # An amendment commit (aapp commit request <n>, AAPP_AMENDMENT=R<n>) holds the requested
                # path and, at most, its requester's entry; the requester writes the entry on its own commits.
                if ( !$changelog_updated && $ENV{AAPP_COMMIT_HELPER} && ( $ENV{AAPP_AMENDMENT} // '' ) =~ /^R[0-9]+\z/ ) {
                    $changelog_updated = 1;
                }
            }
        }

        if ( !$changelog_updated ) {
            return AAPP::Logger::hook_refuse( 'Core code files were modified, but CHANGELOG.md was not updated!',
                $active_id ne ''
                ? ( "Plan $active_id has no entry under ## [Unreleased] yet. Commit with 'aapp commit',",
                    "   which writes the plan's declared **Changelog:** entry, or declare it with 'aapp plan commit'." )
                : ( 'Please document your changes in CHANGELOG.md (or .plans/CHANGELOG.md) and stage it:', '   git add CHANGELOG.md' ) );
        }
    }

    # CHANGELOG conciseness and single-line bullet invariant
    my ( $cl_rc, $max_cl_len ) = AAPP::Config::get_int( 'aapp.changelogMaxLen', DEFAULT_CHANGELOG_MAX_LEN );
    if ( $cl_rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, $max_cl_len, 1 );
        $max_cl_len = DEFAULT_CHANGELOG_MAX_LEN;
    }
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
                return AAPP::Logger::hook_refuse( 'Changelog entry has unbulleted continuation line!', "File: $cl_name",
                    "Line: $line", "Changelog entries must be concise, single-line bullets starting with '- '.",
                    'Multi-line paragraphs or unbulleted continuation lines are prohibited.' );
            }

            # Rule 2: Bullet Length Ceiling
            my $line_len = AAPP::Text::char_len($line);
            if ( $line_len > $max_cl_len ) {
                return AAPP::Logger::hook_refuse( "Changelog bullet exceeds maximum length ($line_len > $max_cl_len chars)!",
                    "File: $cl_name", "Line: $line", "Keep a Changelog requires concise, single-line bullet points (<= $max_cl_len chars).",
                    'Move technical blueprints, file lists, and internal implementation mechanics to .plans/ blueprints.' );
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
            return AAPP::Logger::hook_refuse( "[Portability] Machine-specific URI or absolute path in '$f'!",
                'Violations found:', ( map {"  $_"} @match_lines ), 'Use repository-relative paths or markdown backticks for repo portability.' );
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
                @mini_targets = AAPP::Doc::Targets::paths( $doc_of->($mini_file), 'targets' );
            }
        }

        # Enforce blast radius for active plan (or halted blocked plan when unbound)
        if ( $active_plan_path eq '' ) {
            foreach my $pf (@all_pfs) {
                my $full = "$plans_dir/current/$pf";
                my $doc = $doc_of->($full);
                next unless ( $doc->status_slug() // '' ) eq 'blocked' && $doc->in_flight();
                my @bt = AAPP::Doc::Targets::paths( $doc, 'targets' );
                next unless @bt;
                foreach my $staged (@staged_files) {
                    next if $staged =~ $ALWAYS_ALLOWED_REGEX;
                    next if $staged =~ m{^\.(?:plans|agents|offline)/};
                    next if $current_wt_name eq '.plans' || $current_wt_name eq '.agents';
                    if ( @mini_targets && AAPP::Paths::match_pattern_list( $staged, @mini_targets ) ) {
                        next;
                    }
                    if ( AAPP::Paths::match_pattern_list( $staged, @bt ) ) {
                        AAPP::Logger::log_event( 'guard', 'check', { decision => 'deny', path => $staged, reason => 'blocked' } );
                        return AAPP::Logger::hook_refuse( "[Blast Radius] Plan '$pf' is BLOCKED! Staged file '$staged' belongs to a blocked plan.",
                            'All commits against a BLOCKED plan are refused.' );
                    }
                }
            }
        }

        if ( $active_plan_path ne '' ) {
            my $active_bname = File::Basename::basename($active_plan_path);
            my $active_doc   = $doc_of->($active_plan_path);
            if ( ( $active_doc->status_slug() // '' ) eq 'blocked' ) {
                AAPP::Logger::log_event( 'guard', 'check', { decision => 'deny', path => '', active_plan => $active_id, reason => 'blocked' } );
                return AAPP::Logger::hook_refuse( "[Blast Radius] Active plan '$active_bname' is BLOCKED!",
                    'All commits are refused while a plan is marked 🟥 BLOCKED.' );
            }

            # An implemented plan commits no code (a plans or agents commit is no code commit)
            if ( $current_wt_name ne '.plans' && $current_wt_name ne '.agents' && AAPP::Implemented::holds_targets($active_plan_path) ) {
                my $refused = AAPP::Implemented::write_refusal($active_plan_path);
                if ( defined $refused ) {
                    AAPP::Logger::log_event( 'guard', 'check', { decision => 'deny', path => '', active_plan => $active_id, reason => 'implemented' } );
                    return AAPP::Logger::hook_refuse( "[Blast Radius] $refused" );
                }
            }

            # TDD checks
            if ( AAPP::Doc::Targets::has_required_test_files($active_doc) ) {
                my $plan_st = $active_doc->status_slug() // '';
                if ( $plan_st eq 'frozen' || $plan_st eq 'in-development' ) {
                    my ( $rc, $why ) = AAPP::Doc::Plan::tdd_correspondence($active_doc);
                    if ( $rc != RETURN_OK ) {
                        AAPP::Logger::print_msg( $rc, $why, 0 );
                        AAPP::Logger::log_event( 'guard', 'check', { decision => 'deny', path => '', active_plan => $active_id, reason => 'tdd_correspondence' } );
                        return 1;
                    }
                    if ( $plan_st eq 'in-development' && $current_wt_name ne '.plans' && $current_wt_name ne '.agents' ) {
                        my $paths = AAPP::Paths::resolve();
                        my $primary_root = $paths ? ( $paths->{primary_root} // '' ) : '';
                        my @req_test_files = AAPP::Doc::Targets::paths( $active_doc, 'req_files' );
                        foreach my $tf (@req_test_files) {
                            if ( !-f "$repo_root/$tf" && ( $primary_root eq '' || !-f "$primary_root/$tf" ) && !-f $tf ) {
                                AAPP::Logger::log_event( 'guard', 'check', { decision => 'deny', path => $tf, active_plan => $active_id, reason => 'missing_test_file' } );
                                return AAPP::Logger::hook_refuse( "Required test file '$tf' is missing from disk!",
                                    "Active plan : $active_bname", 'Status      : ⚡ In Development' );
                            }
                        }
                    }
                }
            }

            # The files the plan's approved requests grant (P-130: the one reader)
            my $decisions = decide_boundary(
                _read_text($active_plan_path),
                \@staged_files,
                {   granted   => [ AAPP::Amend::granted_paths($active_doc) ],
                    mini      => \@mini_targets,
                    kit_mount => ( $current_wt_name eq '.plans' || $current_wt_name eq '.agents' ) ? 1 : 0,
                }
            );
            foreach my $d ( @{$decisions} ) {
                next if $d->{reason} !~ /\A(?:target|oob_only|out_of_bounds|undeclared_target)\z/;
                AAPP::Logger::log_event( 'guard', 'check', { decision => $d->{decision}, path => $d->{path}, active_plan => $active_id, reason => $d->{reason} } );
                next if $d->{decision} eq 'allow';
                if ( $d->{reason} eq 'out_of_bounds' ) {
                    return AAPP::Logger::hook_refuse( "[Blast Radius] File '$d->{path}' is explicitly OUT OF BOUNDS in active plan '$active_bname'.",
                        'All modifications to this path are strictly prohibited by protocol.' );
                }
                return AAPP::Logger::hook_refuse( "[Blast Radius] File '$d->{path}' is outside declared Target Files of active plan '$active_bname'.",
                    'Modify Section 4 (Blast Radius) of the active blueprint before touching this file.' );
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

        my @head_lines = split( /\n/, $head_content );
        my $head_line  = AAPP::Config::status_line_of_lines(@head_lines);
        my $head_st    = defined $head_line ? ( AAPP::Config::plan_state_for_status_line($head_line) // '' ) : '';
        my ( $h_rc, $head_doc ) = AAPP::Doc::Plan->from_text( $head_content, '' );
        next if $h_rc != RETURN_OK;
        if ( $head_st eq 'blocked' ) {
            my $bon = $head_doc->header('Blocked On') // '';
            my ( undef, $was ) = AAPP::Doc::Head::blocked_on_parse($bon);
            $was //= '';
            my $ws  = $was ne '' ? ( AAPP::Config::plan_state_for_status($was) // '' ) : '';
            $head_st = $ws if $ws ne '';
        }
        next unless $head_st eq 'frozen' || $head_st eq 'in-development' || $head_st eq 'implemented' || $head_st eq 'done';

        my $idx_content = $plan_blobs->{":$staged"};
        next unless defined $idx_content && $idx_content ne '';

        my ( $i_rc, $idx_doc ) = AAPP::Doc::Plan->from_text( $idx_content, '' );
        next if $i_rc != RETURN_OK;
        my $is_group = ( $head_doc->type() // '' ) eq 'group' ? 1 : 0;
        my $key2     = $is_group ? 'Shared Decisions' : 'Technical Blueprint';
        my $head_sec2 = _section_text( $head_doc, $key2 );
        my $idx_sec2  = _section_text( $idx_doc,  $key2 );
        my $head_sec4 = _section_text( $head_doc, 'Blast Radius' );
        my $idx_sec4  = _section_text( $idx_doc,  'Blast Radius' );

        # The Decisions lines this commit adds to a group plan's own ledger (P-130)
        my %h_lines = map { $_ => 1 } map { AAPP::Doc::bare($_) } $head_doc->lines();
        my @added_d = $is_group ? grep { !$h_lines{$_} && defined AAPP::Doc::Ledger::decision_parse($_) } map { AAPP::Doc::bare($_) } $idx_doc->lines() : ();

        # A group plan's §2 changes with a Decisions line naming its heading
        my $sec2_ok = $head_sec2 eq $idx_sec2;
        if ( !$sec2_ok && $is_group ) {
            my $h2 = $key2;
            $sec2_ok = grep { my $d = AAPP::Doc::Ledger::decision_parse($_); ( AAPP::Doc::heading( '## ' . $d->{heading} ) )[1] eq $h2 } @added_d;
        }
        my $design_violation = '';
        if ( !$sec2_ok ) {
            $design_violation = 'Section 2 (Technical Blueprint)';
        }
        if ( $head_sec4 ne $idx_sec4 ) {
            $design_violation = $design_violation ne '' ? "$design_violation and Section 4 (Blast Radius & System Boundaries)" : 'Section 4 (Blast Radius & System Boundaries)';
        }

        # Amendment records are not design (P-130)
        if ( $head_sec4 ne $idx_sec4 && $sec2_ok && _lock_amendments_only( $head_doc, $idx_doc ) ) {
            $design_violation = '';
        }

        # Group plan Architecture & Codemap check
        if ($is_group) {
            my ( $changed_sec, $outside ) = _lock_group_docs( $head_doc, $idx_doc );
            if ($outside) {
                $design_violation = ( $design_violation ne '' ? "$design_violation and " : '' ) . "the group's ## Architecture & Codemap (text outside its sections)";
            } else {
                if ( @{$changed_sec} ) {
                    # Each changed section needs its Decisions line added to the group's own ledger (P-130)
                    my $approved_decisions = join( "\n", @added_d ) . "\n";
                    my @missing;
                    foreach my $cs ( @{$changed_sec} ) {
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
            AAPP::Logger::log_event( 'health', 'veto', { pair => 'pair1', file => $staged, reason => 'frozen_design_lock' } );
            return AAPP::Logger::hook_refuse( '[Design Lock] Cannot edit locked design sections of a frozen plan!',
                "Staged plan : $staged", "Violation   : Attempted modifications to $design_violation", 'Status      : 🔷 Frozen (Design Locked)',
                'To resolve this:', "   1. Revert changes to $design_violation.",
                "   2. Or unfreeze the plan by changing status back to '📝 Refining' before amending the design." );
        }
    }

    # Group member ARCHITECTURE.md rule
    if ( $active_plan_path ne '' ) {
        my $member_group = $doc_of->($active_plan_path)->header('Group');
        if ( defined $member_group && $member_group ne '' ) {
            foreach my $f (@staged_files) {
                if ( $f eq 'ARCHITECTURE.md' ) {
                    my $b = File::Basename::basename( $active_plan_path, '.md' );
                    return AAPP::Logger::hook_refuse( "[Group Rule] $b is a member of group $member_group.",
                        "ARCHITECTURE.md changes go into ${member_group}'s '## Architecture & Codemap' section; its 'done' applies them." );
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
        my $member_group = $active_plan_path ne '' ? $doc_of->($active_plan_path)->header('Group') : undef;
        if ( $staged_core_count > 0 && defined $member_group && $member_group ne '' ) {
            AAPP::Logger::print_msg( RETURN_OK, "ARCHITECTURE.md and CODEMAP.md changes for this work go into ${member_group}'s '## Architecture & Codemap' section.", 1 );
        } elsif ( $staged_core_count > 0 && !$docs_updated ) {
            AAPP::Logger::print_msg( RETURN_WARN, "Documentation (README.md, ARCHITECTURE.md, or .agents/CODEMAP.md) was not updated.\n"
                    . '   If this commit introduces new interfaces, routes, or behaviors, ensure documentation stays in sync.', 1 );
        }
    }

    # Issue roadmap & ledger hygiene
    my $roadmap_file = AAPP::Paths::issues_queue( $plans_dir ne '' ? $plans_dir : undef );
    if ( defined $roadmap_file && -f $roadmap_file ) {
        require AAPP::Ledger::IssueQueue;
        if ( eval { AAPP::Ledger::IssueQueue::done_ids($roadmap_file) } ) {
            require AAPP::Issue;
            AAPP::Issue::roadmap_prune( 'resolved', $roadmap_file );
            # Re-stage the pruned roadmap file
            my ($staged_rc) = AAPP::Git::Index::stage( [$roadmap_file] );
            AAPP::Logger::print_msg( RETURN_WARN, "Could not stage the pruned $roadmap_file: " . AAPP::Git::last_error(), 1 ) if $staged_rc != RETURN_OK;
            AAPP::Logger::print_msg( RETURN_OK, 'Auto-pruned resolved issues from ' . File::Basename::basename($roadmap_file), 1 );
        }
    }

    my $issues_file = AAPP::Paths::issues_ledger( $plans_dir ne '' ? $plans_dir : undef );
    if ( defined $issues_file && -f $issues_file ) {
        require AAPP::Ledger::Issues;

        # A file without a readable table has no rows to relocate; the table checks name its fault.
        if ( eval { AAPP::Ledger::Issues::resolved($issues_file) } ) {
            AAPP::Logger::log_event( 'health', 'veto', { pair => 'pair8', file => $issues_file, reason => 'resolved_row_in_active_ledger' } );
            return AAPP::Logger::hook_refuse( 'Found resolved issue in active ' . File::Basename::basename($issues_file) . '.',
                'The Relocation Invariant requires resolved rows to be moved to .plans/done/000-issues-archive.md.',
                'Resolution is a physical row relocation, never an in-place status badge.' );
        }
    }

    # Atomic commit mode check
    if ( ( $ENV{AAPP_COMMIT_HELPER} // '0' ) ne '1' && $active_plan_path ne '' ) {
        my $active_st = $doc_of->($active_plan_path)->status_slug() // '';
        if ( $active_st eq 'in-development' ) {
            my $commit_mode = AAPP::Config::get('aapp.commitMode') // 'atomic';
            if ( $commit_mode eq 'atomic' ) {
                my @commits = $doc_of->($active_plan_path)->commits();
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
                        return AAPP::Logger::hook_refuse( "[Commit Mode] aapp.commitMode=atomic: $active_id already has commit $first_sha.",
                            "Fold changes in with 'aapp commit amend', or set aapp.commitMode=microcommits." );
                    }
                }
            }
            AAPP::Logger::print_msg( RETURN_OK, "$active_id is active: record this commit with 'aapp commit adopt <sha>' (or commit through 'aapp commit').", 1 );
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
                return AAPP::Logger::hook_refuse("Bash Syntax Error in staged file: $f");
            }
        }

        if ( $f =~ /\.py$/ ) {
            if ( $check_bin->('python3') ) {
                # External python3 execution required for python script compilation syntax check
                my $rc = system( 'python3', '-c', 'import sys; compile(open(sys.argv[1], "rb").read(), sys.argv[1], "exec")', $f );
                if ( $rc != 0 ) {
                    return AAPP::Logger::hook_refuse("Python Syntax Error in staged file: $f");
                }
            }
        }

        if ( $f =~ /\.php$/ ) {
            if ( $check_bin->('php') ) {
                # External php execution required for PHP linting syntax check
                my $rc = system( 'php', '-l', $f );
                if ( $rc != 0 ) {
                    return AAPP::Logger::hook_refuse("PHP Syntax Error in staged file: $f");
                }
            }
        }

        if ( $f =~ m{^schema/.*\.json$} ) {
            # In-process JSON schema validation without external python3 process
            my $txt = _read_text($f);
            my ( $j_ok, undef ) = defined $txt ? AAPP::JSON::decode($txt) : ( 0, undef );
            if ( !$j_ok ) {
                return AAPP::Logger::hook_refuse("Invalid JSON syntax in schema file: $f");
            }
        }
    }

    AAPP::Logger::print_msg( RETURN_OK, 'Pre-commit checks passed successfully!', 0 );
    return 0;
}

1;
