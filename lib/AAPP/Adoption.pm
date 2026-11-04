package AAPP::Adoption;

use strict;
use warnings;
use utf8;
use 5.026;

BEGIN {
    $INC{'AAPP/Adoption.pm'} = __FILE__;
}

use Cwd ();
use File::Basename ();
use File::Copy ();
use File::Spec ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::Logger ();
use AAPP::Paths ();
use AAPP::Config ();

# Document targets referenced across adoption rules
our @DOC_TARGETS = qw(
    docs/concepts/01-worktree-architecture.md
    docs/concepts/02-blast-radius-engine.md
    docs/concepts/03-two-lane-governance.md
    docs/reference/01-lifecycle-state-machine.md
    docs/reference/03-configuration-matrix.md
    docs/reference/04-plugin-and-hook-engine.md
    docs/reference/09-event-telemetry.md
    docs/reference/11-document-governance.md
);

# Usage     : my @targets = get_all_adoption_doc_targets()
# Purpose   : Returns all unique documentation targets referenced in adoption rules catalogue.
# Returns   : List in list context, arrayref in scalar context.
sub get_all_adoption_doc_targets
{
    return wantarray ? @DOC_TARGETS : [@DOC_TARGETS];
}

# Usage     : my @headings = get_all_adoption_manual_headings()
# Purpose   : Compatibility alias for get_all_adoption_doc_targets.
# Returns   : Same as get_all_adoption_doc_targets.
sub get_all_adoption_manual_headings
{
    return get_all_adoption_doc_targets();
}

# Usage     : my $count = adoption_open_count($target)
# Purpose   : Returns the number of open (- [ ]) tasks in adoption.md.
# Returns   : Integer count.
sub adoption_open_count
{
    my ($target) = @_;
    my $file;
    if ( !defined $target || $target eq '' ) {
        my $plans = $ENV{PLANS_DIR} // '.plans';
        $file = -f "$plans/adoption.md" ? "$plans/adoption.md" : '.plans/adoption.md';
    } elsif ( -d $target ) {
        $file = File::Spec->catfile( $target, 'adoption.md' );
    } else {
        $file = $target;
    }

    return 0 if !-f $file;

    open my $fh, '<:encoding(UTF-8)', $file or return 0;
    my $count = 0;
    while ( my $line = <$fh> ) {
        if ( $line =~ /^- \[ \] `\[/ ) {
            $count++;
        }
    }
    close $fh;
    return $count;
}

# Helper: resolve first path segment of aapp.planWorktreePath
sub _adoption_wt_dir
{
    my ($root) = @_;
    my $wt_cfg = AAPP::Config::get('aapp.planWorktreePath');
    $wt_cfg = '.workspace' if !defined $wt_cfg || $wt_cfg eq '';
    if ( $wt_cfg =~ m{^/} || $wt_cfg =~ m{^\.\./} || $wt_cfg eq '..' ) {
        return '';
    }
    my ($first_seg) = split( m{/}, $wt_cfg );
    return $first_seg // '';
}

# ------------------------------------------------------------------------------
# Trigger & Check Helper Routines
# ------------------------------------------------------------------------------

sub _trig_always { return 1; }

sub _trig_dev_branch
{
    my ($root) = @_;
    my $val = AAPP::Config::get('aapp.devBranch');
    return ( !defined $val || $val eq '' ) ? 1 : 0;
}

sub _chk_dev_branch
{
    my ($root) = @_;
    my $val = AAPP::Config::get('aapp.devBranch');
    return ( defined $val && $val ne '' ) ? 1 : 0;
}

sub _trig_stable_branch
{
    my ($root) = @_;
    my $prot = AAPP::Config::get('aapp.protectedBranches');
    if ( !defined $prot || $prot eq '' ) {
        my ( $ok, $sym ) = AAPP::Paths::git_capture( '-C', $root, 'symbolic-ref', '--short', 'refs/remotes/origin/HEAD' );
        chomp $sym if defined $sym;
        $sym =~ s{^origin/}{} if defined $sym;
        if ( !defined $sym || $sym eq '' ) {
            my ( $b_ok, $curr ) = AAPP::Paths::git_capture( '-C', $root, 'branch', '--show-current' );
            chomp $curr if defined $curr;
            $sym = $curr;
        }
        $sym = 'main' if !defined $sym || $sym eq '';
        if ( $sym =~ /^(?:main|master|production)$/ ) {
            return 0;
        }
        return 1;
    }
    return 0;
}

sub _chk_stable_branch
{
    my ($root) = @_;
    my $prot = AAPP::Config::get('aapp.protectedBranches');
    return ( defined $prot && $prot ne '' ) ? 1 : 0;
}

sub _trig_remote
{
    my ($root) = @_;
    my $rmt = AAPP::Config::get('aapp.remote') || 'origin';
    my ( $ok, $remotes ) = AAPP::Paths::git_capture( '-C', $root, 'remote' );
    my %found = map { $_ => 1 } split( /\n/, $remotes // '' );
    return $found{$rmt} ? 0 : 1;
}

sub _chk_remote
{
    my ($root) = @_;
    my $rmt = AAPP::Config::get('aapp.remote') || 'origin';
    my ( $ok, $remotes ) = AAPP::Paths::git_capture( '-C', $root, 'remote' );
    my %found = map { $_ => 1 } split( /\n/, $remotes // '' );
    return $found{$rmt} ? 1 : 0;
}

sub _trig_first_push
{
    my ($root) = @_;
    return 0 if !_chk_remote($root);
    my $rmt = AAPP::Config::get('aapp.remote') || 'origin';
    my $sync_wts = AAPP::Config::get('aapp.syncWorktrees') || 'plans agents githooks';
    my @branches = split( /\s+/, $sync_wts );
    for my $br (@branches) {
        my ($ok) = AAPP::Paths::git_capture( '-C', $root, 'rev-parse', '--verify', '--quiet', "refs/remotes/$rmt/$br" );
        return 1 if !$ok;
    }
    return 0;
}

sub _chk_first_push
{
    my ($root) = @_;
    return 0 if !_chk_remote($root);
    my $rmt = AAPP::Config::get('aapp.remote') || 'origin';
    my $sync_wts = AAPP::Config::get('aapp.syncWorktrees') || 'plans agents githooks';
    my @branches = split( /\s+/, $sync_wts );
    for my $br (@branches) {
        my ($ok) = AAPP::Paths::git_capture( '-C', $root, 'rev-parse', '--verify', '--quiet', "refs/remotes/$rmt/$br" );
        return 0 if !$ok;
    }
    return 1;
}

sub _chk_plan_id_provider
{
    my ($root) = @_;
    return -d "$root/.agents/skills/aapp-planid" ? 1 : 0;
}

sub _trig_init_files
{
    my ($root) = @_;
    for my $f (qw(.gitignore .gitattributes CHANGELOG.md ARCHITECTURE.md)) {
        if ( -e "$root/$f" ) {
            my ( $ok, $status ) = AAPP::Paths::git_capture( '-C', $root, 'status', '--porcelain', '--', $f );
            return 1 if defined $status && $status =~ /\S/;
        }
    }
    return 0;
}

sub _chk_init_files
{
    my ($root) = @_;
    for my $f (qw(.gitignore .gitattributes CHANGELOG.md ARCHITECTURE.md)) {
        if ( -e "$root/$f" ) {
            my ( $ok, $status ) = AAPP::Paths::git_capture( '-C', $root, 'status', '--porcelain', '--', $f );
            return 0 if defined $status && $status =~ /\S/;
        }
    }
    return 1;
}

sub _trig_project_rules
{
    my ($root) = @_;
    my $docs = AAPP::Config::get('aapp.docs');
    return 0 if defined $docs && $docs eq 'false';
    my $proj = "$root/.agents/PROJECT.MD";
    if ( -f $proj ) {
        open my $fh, '<:encoding(UTF-8)', $proj or return 0;
        my $content = do { local $/; <$fh> } // '';
        close $fh;
        return 1 if $content =~ /\[Project Name\]|\[one or two sentences\]|\[languages/;
    }
    return 0;
}

sub _chk_project_rules
{
    my ($root) = @_;
    my $proj = "$root/.agents/PROJECT.MD";
    if ( -f $proj ) {
        open my $fh, '<:encoding(UTF-8)', $proj or return 0;
        my $content = do { local $/; <$fh> } // '';
        close $fh;
        return 0 if $content =~ /\[Project Name\]|\[one or two sentences\]|\[languages/;
        return 1;
    }
    return 0;
}

sub _files_identical
{
    my ( $f1, $f2 ) = @_;
    return 0 if !-f $f1 || !-f $f2;
    return 0 if -s $f1 != -s $f2;
    open my $fh1, '<:raw', $f1 or return 0;
    open my $fh2, '<:raw', $f2 or return 0;
    my ( $buf1, $buf2 );
    while ( read( $fh1, $buf1, 8192 ) ) {
        read( $fh2, $buf2, 8192 );
        if ( $buf1 ne $buf2 ) {
            close $fh1;
            close $fh2;
            return 0;
        }
    }
    close $fh1;
    close $fh2;
    return 1;
}

sub _trig_project_map
{
    my ($root) = @_;
    my $docs = AAPP::Config::get('aapp.docs');
    return 0 if defined $docs && $docs eq 'false';
    my $templ_dir = -d "$root/templates" ? "$root/templates" : ( $ENV{AAPP_TEMPLATES} // '' );
    if ( -f "$root/.agents/CODEMAP.md" && -f "$templ_dir/codemap.md" ) {
        return 1 if _files_identical( "$root/.agents/CODEMAP.md", "$templ_dir/codemap.md" );
    }
    if ( -f "$root/ARCHITECTURE.md" && -f "$templ_dir/architecture.md" ) {
        return 1 if _files_identical( "$root/ARCHITECTURE.md", "$templ_dir/architecture.md" );
    }
    return 0;
}

sub _chk_project_map
{
    my ($root) = @_;
    my $templ_dir = -d "$root/templates" ? "$root/templates" : ( $ENV{AAPP_TEMPLATES} // '' );
    if ( -f "$root/.agents/CODEMAP.md" && -f "$templ_dir/codemap.md" ) {
        return 0 if _files_identical( "$root/.agents/CODEMAP.md", "$templ_dir/codemap.md" );
    }
    if ( -f "$root/ARCHITECTURE.md" && -f "$templ_dir/architecture.md" ) {
        return 0 if _files_identical( "$root/ARCHITECTURE.md", "$templ_dir/architecture.md" );
    }
    return 1;
}

sub _trig_template_drift
{
    my ($root) = @_;
    # Find *.new files up to maxdepth 3 under root
    my @found;
    opendir my $dh, $root or return 0;
    my @items = grep { $_ !~ /^\.\.?$/ } readdir $dh;
    closedir $dh;
    for my $it (@items) {
        my $p = "$root/$it";
        if ( -f $p && $it =~ /\.new$/ ) {
            return 1;
        } elsif ( -d $p && $it ne '.git' && $it ne '.workspace' ) {
            opendir my $sub1, $p or next;
            my @subitems1 = grep { $_ !~ /^\.\.?$/ } readdir $sub1;
            closedir $sub1;
            for my $s1 (@subitems1) {
                my $p1 = "$p/$s1";
                if ( -f $p1 && $s1 =~ /\.new$/ ) {
                    return 1;
                } elsif ( -d $p1 && $s1 ne '.git' ) {
                    opendir my $sub2, $p1 or next;
                    my @subitems2 = grep { $_ !~ /^\.\.?$/ } readdir $sub2;
                    closedir $sub2;
                    for my $s2 (@subitems2) {
                        return 1 if -f "$p1/$s2" && $s2 =~ /\.new$/;
                    }
                }
            }
        }
    }
    return 0;
}

sub _chk_template_drift
{
    my ($root) = @_;
    return _trig_template_drift($root) ? 0 : 1;
}

sub _trig_issues_schema
{
    my ($root) = @_;
    my $issues_file = "$root/.plans/ISSUES.md";
    if ( -f $issues_file ) {
        open my $fh, '<:encoding(UTF-8)', $issues_file or return 0;
        my $content = do { local $/; <$fh> } // '';
        close $fh;
        return 1 if $content !~ /\|[ \t]*(?:#|Issue ID)[ \t]*\|/;
    }
    return 0;
}

sub _chk_issues_schema
{
    my ($root) = @_;
    my $issues_file = "$root/.plans/ISSUES.md";
    return 0 if !-f $issues_file;
    open my $fh, '<:encoding(UTF-8)', $issues_file or return 0;
    my $content = do { local $/; <$fh> } // '';
    close $fh;
    return $content =~ /\|[ \t]*(?:#|Issue ID)[ \t]*\|/ ? 1 : 0;
}

sub _trig_protocol_block
{
    my ($root) = @_;
    for my $f ( "$root/.agents/AGENTS.md", "$root/.agents/PROJECT.MD", "$root/.plans/pickup.md" ) {
        if ( -f $f ) {
            open my $fh, '<:encoding(UTF-8)', $f or next;
            my $content = do { local $/; <$fh> } // '';
            close $fh;
            if ( $content =~ /^[ \t]*<!-- AAPP-PROTOCOL:START/m && $content !~ /^[ \t]*<!-- AAPP-PROTOCOL:END -->/m ) {
                return 1;
            }
        }
    }
    return 0;
}

sub _chk_protocol_block
{
    my ($root) = @_;
    return _trig_protocol_block($root) ? 0 : 1;
}

sub _trig_write_guard
{
    my ($root) = @_;
    my $found = 0;
    for my $cf ( "$root/.claude/settings.json", "$root/.claude/settings.local.json", "$root/.agents/.claude/settings.json" ) {
        if ( -s $cf ) {
            open my $fh, '<:encoding(UTF-8)', $cf or next;
            my $content = do { local $/; <$fh> } // '';
            close $fh;
            if ( index( $content, 'blast-radius-guard' ) >= 0 ) {
                $found = 1;
                last;
            }
        }
    }
    return $found ? 0 : 1;
}

sub _chk_write_guard
{
    my ($root) = @_;
    return _trig_write_guard($root) ? 0 : 1;
}

sub _trig_hook_wiring
{
    my ($root) = @_;
    return 1 if ( $ENV{HOOK_MANAGER_NOTICE} // 0 ) == 1;
    my $chp = AAPP::Config::get('core.hooksPath');
    return 1 if defined $chp && $chp ne '' && $chp ne '.githooks';
    return 1 if -x "$root/.git/hooks/pre-commit";
    if ( -f "$root/.githooks/pre-commit" ) {
        open my $fh, '<:encoding(UTF-8)', "$root/.githooks/pre-commit" or return 0;
        my $first_line = <$fh> // '';
        close $fh;
        return 1 if $first_line !~ /^#!.*(?:sh|bash)/;
    }
    return 0;
}

sub _chk_hook_wiring
{
    my ($root) = @_;
    my $chp = AAPP::Config::get('core.hooksPath');
    my @candidates;
    if ( defined $chp && $chp ne '' ) {
        push @candidates, ( $chp =~ m{^/} ) ? "$chp/pre-commit" : "$root/$chp/pre-commit";
    }
    push @candidates, "$root/.git/hooks/pre-commit" if -x "$root/.git/hooks/pre-commit";
    if ( -f "$root/.githooks/pre-commit" ) {
        open my $fh, '<:encoding(UTF-8)', "$root/.githooks/pre-commit";
        my $first_line = defined $fh ? <$fh> // '' : '';
        close $fh if defined $fh;
        push @candidates, "$root/.githooks/pre-commit" if $first_line !~ /^#!.*(?:sh|bash)/;
    }
    push @candidates, (
        "$root/.husky/pre-commit",
        "$root/lefthook.yml",
        "$root/.lefthook.yml",
        "$root/.pre-commit-config.yaml",
    );
    for my $hf (@candidates) {
        if ( -f $hf ) {
            open my $fh, '<:encoding(UTF-8)', $hf or next;
            my $content = do { local $/; <$fh> } // '';
            close $fh;
            return 1 if index( $content, 'aapp-pre-commit' ) >= 0;
        }
    }
    return 0;
}

sub _chk_gate_test
{
    my ($root) = @_;
    my $reg = "$root/.agents/skills/aapp-hooks/registry.tsv";
    if ( -f $reg ) {
        open my $fh, '<:encoding(UTF-8)', $reg or return 0;
        while ( my $line = <$fh> ) {
            if ( $line =~ /^pre-done[ \t]/ ) {
                close $fh;
                return 1;
            }
        }
        close $fh;
    }
    return 0;
}

sub _chk_event_log
{
    my ($root) = @_;
    my $reg = "$root/.agents/skills/aapp-hooks/registry.tsv";
    if ( -f $reg ) {
        open my $fh, '<:encoding(UTF-8)', $reg or return 0;
        while ( my $line = <$fh> ) {
            if ( $line =~ /^[a-zA-Z0-9_-]+[ \t]+.*[ \t]+(?:notify|observer)/ ) {
                close $fh;
                return 1;
            }
        }
        close $fh;
    }
    my ( $ok, $out ) = AAPP::Paths::git_capture( '-C', $root, 'config', '--get-regexp', '^aapp\.hook\.' );
    return ( $ok && defined $out && $out =~ /\S/ ) ? 1 : 0;
}

sub _trig_mono_nx
{
    my ($root) = @_;
    my $wt_dir = _adoption_wt_dir($root);
    return ( $wt_dir ne '' && -f "$root/nx.json" ) ? 1 : 0;
}

sub _chk_mono_nx
{
    my ($root) = @_;
    my $wt_dir = _adoption_wt_dir($root);
    return 0 if $wt_dir eq '' || !-f "$root/.nxignore";
    open my $fh, '<:encoding(UTF-8)', "$root/.nxignore" or return 0;
    while ( my $line = <$fh> ) {
        chomp $line;
        if ( $line =~ m{^/?\Q$wt_dir\E(?:/|$)} ) {
            close $fh;
            return 1;
        }
    }
    close $fh;
    return 0;
}

sub _trig_mono_bazel
{
    my ($root) = @_;
    my $wt_dir = _adoption_wt_dir($root);
    return 0 if $wt_dir eq '';
    return ( -f "$root/WORKSPACE" || -f "$root/WORKSPACE.bazel" || -f "$root/MODULE.bazel" ) ? 1 : 0;
}

sub _chk_mono_bazel
{
    my ($root) = @_;
    my $wt_dir = _adoption_wt_dir($root);
    return 0 if $wt_dir eq '' || !-f "$root/.bazelignore";
    open my $fh, '<:encoding(UTF-8)', "$root/.bazelignore" or return 0;
    while ( my $line = <$fh> ) {
        chomp $line;
        if ( $line =~ m{^/?\Q$wt_dir\E(?:/|$)} ) {
            close $fh;
            return 1;
        }
    }
    close $fh;
    return 0;
}

# ------------------------------------------------------------------------------
# Adoption Rules Catalog
# ------------------------------------------------------------------------------

our @RULES = (
    # 🌿 Branches & Remote
    [ 'DEV-BRANCH', '🌿 Branches & Remote', 'docs/concepts/02-blast-radius-engine.md',
      \&_trig_dev_branch, \&_chk_dev_branch,
      "Name your development branch: `git config aapp.devBranch <name>`. Tick it when the kit's defaults (develop dev development) are yours or you work on one branch." ],
    [ 'STABLE-BRANCH', '🌿 Branches & Remote', 'docs/concepts/02-blast-radius-engine.md',
      \&_trig_stable_branch, \&_chk_stable_branch,
      "Name your protected branches: `git config aapp.protectedBranches <names>`." ],
    [ 'REMOTE', '🌿 Branches & Remote', 'docs/concepts/01-worktree-architecture.md',
      \&_trig_remote, \&_chk_remote,
      "Add a remote or set `aapp.remote`: `git remote add <name> <url>` or `git config aapp.remote <name>`." ],
    [ 'FIRST-PUSH', '🌿 Branches & Remote', 'docs/concepts/01-worktree-architecture.md',
      \&_trig_first_push, \&_chk_first_push,
      "Run `aapp push`, so teammates can get the plans, rules and hooks." ],

    # 👥 Team
    [ 'PLAN-ID-PROVIDER', '👥 Team', 'docs/reference/01-lifecycle-state-machine.md',
      \&_trig_always, \&_chk_plan_id_provider,
      "More than one contributor needs an aapp-planid provider, or two people allocate the same Plan ID; tick it when you work alone." ],
    [ 'TEAM-SETTINGS', '👥 Team', 'docs/reference/03-configuration-matrix.md',
      \&_trig_always, undef,
      "Settings are local to this clone: agree the project's values and set them on every clone (#126)." ],

    # 📁 Project Files
    [ 'INIT-FILES', '📁 Project Files', 'docs/reference/11-document-governance.md',
      \&_trig_init_files, \&_chk_init_files,
      "Commit the files init wrote on the code branch; plan worktrees are cut from it." ],
    [ 'PROJECT-RULES', '📁 Project Files', 'docs/reference/11-document-governance.md',
      \&_trig_project_rules, \&_chk_project_rules,
      "Fill the project rules, or run `/aapp-digest Onboarding`." ],
    [ 'PROJECT-MAP', '📁 Project Files', 'docs/reference/11-document-governance.md',
      \&_trig_project_map, \&_chk_project_map,
      "Map the codebase, or run `/aapp-digest Onboarding`." ],
    [ 'TEMPLATE-DRIFT', '📁 Project Files', 'docs/reference/11-document-governance.md',
      \&_trig_template_drift, \&_chk_template_drift,
      "Merge each *.new file into its original and delete it." ],
    [ 'ISSUES-SCHEMA', '📁 Project Files', 'docs/concepts/03-two-lane-governance.md',
      \&_trig_issues_schema, \&_chk_issues_schema,
      "Adapt the file to the flat issue ledger." ],
    [ 'PROTOCOL-BLOCK', '📁 Project Files', 'docs/reference/11-document-governance.md',
      \&_trig_protocol_block, \&_chk_protocol_block,
      "Close the marker so the block syncs again." ],

    # 🛡️ Hooks & Gates
    [ 'WRITE-GUARD', '🛡️ Hooks & Gates', 'docs/concepts/02-blast-radius-engine.md',
      \&_trig_write_guard, \&_chk_write_guard,
      "Install python3 and re-run aapp init, or add the guard hook by hand." ],
    [ 'HOOK-WIRING', '🛡️ Hooks & Gates', 'docs/reference/04-plugin-and-hook-engine.md',
      \&_trig_hook_wiring, \&_chk_hook_wiring,
      "Call `.githooks/aapp-pre-commit` from your pre-commit hook." ],
    [ 'GATE-TEST', '🛡️ Hooks & Gates', 'docs/reference/04-plugin-and-hook-engine.md',
      \&_trig_always, \&_chk_gate_test,
      "Register a pre-done test gate from examples/hooks/test-gate.sh.sample with aapp hook-hash; tick it when you do not want one." ],
    [ 'EVENT-LOG', '🛡️ Hooks & Gates', 'docs/reference/09-event-telemetry.md',
      \&_trig_always, \&_chk_event_log,
      "Register an observer event logger hook from examples/hooks/event-logger.sample with aapp hook-hash; tick it when you do not want one." ],

    # 🛠️ Build Tools
    [ 'MONO-NX', '🛠️ Build Tools', 'docs/concepts/01-worktree-architecture.md',
      \&_trig_mono_nx, \&_chk_mono_nx,
      sub { my ($r) = @_; my $wt = _adoption_wt_dir($r); "Add /" . ( $wt || '.workspace' ) . " to .nxignore." } ],
    [ 'MONO-BAZEL', '🛠️ Build Tools', 'docs/concepts/01-worktree-architecture.md',
      \&_trig_mono_bazel, \&_chk_mono_bazel,
      sub { my ($r) = @_; my $wt = _adoption_wt_dir($r); "Add " . ( $wt || '.workspace' ) . " to .bazelignore." } ],

    # ⚙️ Settings to Review
    [ 'SET-WORKTREES', '⚙️ Settings to Review', 'docs/reference/03-configuration-matrix.md',
      \&_trig_always, undef,
      "One worktree and branch per plan? Group plans need on: `git config aapp.planWorktrees <on|off>`." ],
    [ 'SET-INTEGRATE', '⚙️ Settings to Review', 'docs/reference/03-configuration-matrix.md',
      \&_trig_always, undef,
      "How done integrates a plan branch: `git config aapp.integrate <manual|squash|ff|hook>`." ],
    [ 'SET-AUTO-REBASE', '⚙️ Settings to Review', 'docs/reference/03-configuration-matrix.md',
      \&_trig_always, undef,
      "Automated clean rebase on integrate ff: `git config aapp.autoRebase <true|false>` (default: false)." ],
    [ 'SET-INTEGRATE-WAIT', '⚙️ Settings to Review', 'docs/reference/03-configuration-matrix.md',
      \&_trig_always, undef,
      "Integration parent lock wait timeout in seconds: `git config aapp.integrateWait <seconds>` (default: 15)." ],
    [ 'SET-DOCS', '⚙️ Settings to Review', 'docs/reference/03-configuration-matrix.md',
      \&_trig_always, undef,
      "Documentation governance for manuals and rules: `git config aapp.docs <true|false>` (default: true)." ],
    [ 'SET-COMMIT-MODE', '⚙️ Settings to Review', 'docs/reference/03-configuration-matrix.md',
      \&_trig_always, undef,
      "One commit per plan or many: `git config aapp.commitMode <atomic|microcommits>`, `git config aapp.changelogMode <plan|commit>`." ],
    [ 'SET-ATTRIBUTION', '⚙️ Settings to Review', 'docs/reference/03-configuration-matrix.md',
      \&_trig_always, undef,
      "Record which agent wrote a commit: `git config aapp.aiAttribution <none|lax|strict|notes>`." ],
);

# Helper: insert or append task under markdown section
sub _adoption_insert_task
{
    my ( $lines_ref, $sec_title, $task_line ) = @_;
    my $in_target = 0;
    my $inserted = 0;
    my $found_target = 0;
    my @output;

    for my $line (@$lines_ref) {
        if ( $line =~ /^##\s+/ ) {
            if ( $in_target && !$inserted ) {
                push @output, $task_line;
                $inserted = 1;
                $in_target = 0;
            }
            if ( $line =~ /^##\s+\Q$sec_title\E$/ ) {
                $found_target = 1;
                $in_target = 1;
            }
        }
        push @output, $line;
    }

    if ( $in_target && !$inserted ) {
        push @output, $task_line;
        $inserted = 1;
    }

    if ( !$found_target && !$inserted ) {
        push @output, "", "## $sec_title", $task_line;
    }

    return @output;
}

# Usage     : sync_adoption_checklist($root, $plans_dir)
# Purpose   : Synchronizes .plans/adoption.md with active rules catalogue.
# Returns   : RETURN_OK.
sub sync_adoption_checklist
{
    my ( $root, $plans_dir ) = @_;
    $root //= $ENV{REPO_ROOT} // Cwd::getcwd();
    $plans_dir //= File::Spec->catdir( $root, '.plans' );
    my $adoption_file = File::Spec->catfile( $plans_dir, 'adoption.md' );

    # Ensure adoption.md exists
    if ( !-f $adoption_file ) {
        my $starter = File::Spec->catfile( $ENV{AAPP_TEMPLATES} // File::Spec->catdir( $root, 'templates' ), 'adoption.md' );
        if ( -f $starter ) {
            File::Copy::copy( $starter, $adoption_file );
        } else {
            open my $fh, '>:encoding(UTF-8)', $adoption_file or return RETURN_ERROR;
            print {$fh} <<'EOF';
# 📋 Adoption Checklist

> Your setup guide. `aapp init` adds tasks and ticks the ones it can verify; tick a task yourself when it is done or does not apply.

## 🌿 Branches & Remote

## 👥 Team

## 📁 Project Files

## 🛡️ Hooks & Gates

## 🛠️ Build Tools

## ⚙️ Settings to Review
EOF
            close $fh;
        }
    }

    # Read current lines
    open my $rfh, '<:encoding(UTF-8)', $adoption_file or return RETURN_ERROR;
    my @lines = map { chomp; $_ } <$rfh>;
    close $rfh;

    # Process each rule
    for my $rule (@RULES) {
        my ( $tag, $sec, $mhead, $trig_fn, $chk_fn, $text_spec ) = @$rule;
        my $text = ref($text_spec) eq 'CODE' ? $text_spec->($root) : $text_spec;
        my $tag_pattern = "`[$tag]`";

        my $existing_idx = -1;
        for my $i ( 0 .. $#lines ) {
            if ( index( $lines[$i], $tag_pattern ) >= 0 ) {
                $existing_idx = $i;
                last;
            }
        }

        if ( $existing_idx >= 0 ) {
            my $line = $lines[$existing_idx];
            if ( $line =~ /^- \[x\] .*\`\[\Q$tag\E\]\`/ ) {
                # Already checked: never untick
            } elsif ( $line =~ /^- \[ \] .*\`\[\Q$tag\E\]\`/ ) {
                # Unticked: check if check passes
                if ( defined $chk_fn ) {
                    if ( $chk_fn->($root) ) {
                        # Tick the line, preserving user text
                        $line =~ s/^- \[ \] (.*\`\[\Q$tag\E\]\`.*)/- [x] $1/;
                        $lines[$existing_idx] = $line;
                    }
                }
            }
        } else {
            # Line does not exist in file
            if ( $trig_fn->($root) ) {
                my $passes = 0;
                if ( defined $chk_fn ) {
                    $passes = 1 if $chk_fn->($root);
                }
                if ( !$passes ) {
                    my $new_task_line = "- [ ] `[$tag]` $text → $mhead";
                    @lines = _adoption_insert_task( \@lines, $sec, $new_task_line );
                }
            }
        }
    }

    # Only write if changed
    my $new_content = join( "\n", @lines ) . "\n";
    open my $check_fh, '<:encoding(UTF-8)', $adoption_file or return RETURN_ERROR;
    my $old_content = do { local $/; <$check_fh> } // '';
    close $check_fh;

    if ( $new_content ne $old_content ) {
        open my $wfh, '>:encoding(UTF-8)', $adoption_file or return RETURN_ERROR;
        print {$wfh} $new_content;
        close $wfh;
    }

    return RETURN_OK;
}

1;
