package AAPP::T::Verb::Offline;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path  ();
use File::Temp      ();
use AAPP::Doc::Plan ();
use AAPP::JSON      ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/offline.md. Run alone: perl -Ilib t/verb/offline.t

my $HDR = '| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |';
my $SEP = '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |';

sub _row { my ( $n, $f ) = @_; return "| #$n | `Low` | `CORE` | 2026-10-01 | `src/$f.sh` | Defect $n shows. |  | 🟡 `Incubated` |"; }

sub sandbox
{
    my ( $self, %opt ) = @_;
    $self->init_project();
    $self->hookless() unless $opt{wired};
    File::Path::make_path('src');
    for my $f (qw(a b c d)) { AAPP::Tests::write_text( "src/$f.sh", "$f=1\n" ); }
    $self->git_or_die( 'stage src',  AAPP::Git::Index::stage( [qw(src/a.sh src/b.sh src/c.sh src/d.sh)] ) );
    $self->git_or_die( 'commit src', AAPP::Git::Index::commit( 'chore: sources', { hooks => 0 } ) );
    $self->ok_cmd( 'git', 'checkout', '-qb', 'develop' );
    $self->git_or_die( "cfg", AAPP::Git::Config::config_set( 'aapp.planWorktrees', 'off' ) );
    $self->git_or_die( "cfg", AAPP::Git::Config::config_set( 'aapp.issueFixWait',  '0' ) );
    $self->git_or_die( "cfg", AAPP::Git::Config::config_set( 'aapp.pluginTimeout', $opt{timeout} // '2' ) );
    $self->git_or_die( "cfg", AAPP::Git::Config::config_set( 'aapp.issueId',       '8' ) );
    $self->git_or_die( "cfg", AAPP::Git::Config::config_set( 'aapp.issueTypes',    'CORE CLI DOCS BUG' ) );

    AAPP::Tests::write_text( '.plans/ISSUES.md', join( "\n", '# Issues', '', $HDR, $SEP, _row( 1, 'a' ), _row( 2, 'b' ), _row( 3, 'c' ) ) . "\n" );
    AAPP::Tests::write_text( '.plans/issues_road_map.md',
        "# 🗺️ Issue Work Queue\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n- [ ] #1 -> Defect 1.\n- [ ] #2 -> Defect 2.\n- [ ] #3 -> Defect 3.\n### Low\n" );
    AAPP::Tests::write_text( '.plans/done/000-issues-archive.md',
              "# Archive\n\n| # | Sev | Type | Date Opened | Location | Symptom / Problem | Date Resolved | Target Commit / Release | Plan / Resolution Summary |\n"
            . "| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |\n"
            . "| #7 | `Low` | `CLI` | 2026-08-01 | `src/d.sh` | Defect 7. | 2026-08-02 | `0000000` | Closed long ago. |\n" );
    $self->git_or_die( 'stage plans',  AAPP::Git::Index::stage( [ 'ISSUES.md', 'issues_road_map.md', 'done/000-issues-archive.md' ], { dir => '.plans' } ) );
    $self->git_or_die( 'commit plans', AAPP::Git::Index::commit( 'chore: fixture ledgers', { dir => '.plans', hooks => 0 } ) );

    my $ctl = File::Temp::tempdir( "aapp-off-XXXXXX", TMPDIR => 1, CLEANUP => 1 );
    File::Path::make_path( $ctl, '.agents/skills/aapp-issue-tracker' );
    AAPP::Tests::write_text( "$ctl/log",                              '' );
    AAPP::Tests::write_text( '.agents/skills/aapp-issue-tracker/run', <<"EOF" );
#!/bin/sh
env=\$(cat | tr -d '\\n')
step=\${AAPP_PLUGIN_STEP#issue.}
[ -f "$ctl/hang.\$step" ] && sleep 3
[ -f "$ctl/fail.\$step" ] && exit 3
if [ -f "$ctl/failword" ] && printf '%s' "\$env" | grep -qF "\$(cat "$ctl/failword")"; then exit 3; fi
printf '%s\\n' "\$env" >> "$ctl/log"
case "\$step" in
  log)  id=\$(sed -n 1p "$ctl/ids" 2>/dev/null); [ -n "\$id" ] || { echo '{"status": "declined"}'; exit 0; }
        sed -i 1d "$ctl/ids"; printf '{"status": "ok", "id": "%s"}\\n' "\$id" ;;
  list) [ -f "$ctl/list" ] && cat "$ctl/list" > "\$AAPP_PLUGIN_LIST"; [ -f "$ctl/do" ] && cat "$ctl/do" > "\$AAPP_PLUGIN_DO"
        if [ -f "$ctl/lists" ]; then echo '{"status": "ok", "handled": "list"}'; else echo '{"status": "declined"}'; fi ;;
  *)    echo '{"status": "ok"}' ;;
esac
EOF
    chmod 0755, '.agents/skills/aapp-issue-tracker/run';
    return $ctl;
} ## end sub sandbox

sub planid_provider
{
    my ( $self, $ctl ) = @_;
    File::Path::make_path('.agents/skills/aapp-planid');
    AAPP::Tests::write_text( '.agents/skills/aapp-planid/run', <<"EOF" );
#!/bin/sh
cat >/dev/null
[ -f "$ctl/fail.plan" ] && exit 3
id=\$(sed -n 1p "$ctl/planids" 2>/dev/null); [ -n "\$id" ] || exit 3
sed -i 1d "$ctl/planids"; printf '{"id": "%s"}\\n' "\$id"
EOF
    chmod 0755, '.agents/skills/aapp-planid/run';
}

sub set_ctl { my ( $ctl, $name, $val ) = @_; AAPP::Tests::write_text( "$ctl/$name", $val // '' ); }
sub rm_ctl { my ( $ctl, $name ) = @_; unlink "$ctl/$name"; }

sub off_ids
{
    return map { /^\| #(\d+)/ ? $1 : () } split /\n/, ( -f '.offline/ISSUES.md' ? AAPP::Tests::read_text('.offline/ISSUES.md') : '' );
}
sub plan_file { my ($id) = @_; $id =~ s/^P-//; my ($f) = glob(".plans/current/P$id-*.md"); return $f; }

sub test_mount_creates_orphan_worktree
{
    my ($self) = @_;

    # Kind 3 wired repo flow for mount + unmount
    sandbox( $self, wired => 1 );
    my $r = $self->verb_call( 'offline', 'mount' );
    $self->eq_or_die( $r->{exit}, 0, 'mount succeeds: ' . $r->{err} );
    $self->true_or_die( -d '.offline' && -f '.offline/ISSUES.md' && -f '.offline/outbox', 'worktree and ledgers exist' );
    my ( undef, $br ) = AAPP::Git::Refs::current_branch( { dir => '.offline' } );
    $self->eq_or_die( $br, 'offline', 'worktree on branch offline' );
    my $r2 = $self->verb_call( 'offline', 'mount' );
    $self->eq_or_die( $r2->{exit}, 0, 'remount is idempotent' );
    my $um = $self->verb_call( 'offline', 'unmount' );
    $self->eq_or_die( $um->{exit}, 0, 'clean unmount succeeds: ' . $um->{err} );
    $self->true_or_die( !-d '.offline', '.offline removed on unmount' );
    return 1;
} ## end sub test_mount_creates_orphan_worktree

sub test_bare_offline_advisory
{
    my ($self) = @_;
    sandbox($self);
    my $r = $self->verb_call('offline');
    $self->eq_or_die( $r->{exit}, 0, 'a bare offline exits 0', $r->{err} );
    $self->match_or_die( $r->{out}, qr/aapp offline <word>: mount, unmount, on, off, status, sync; see 'aapp help offline'/, 'it answers the advisory' );
    $self->true_or_die( !-d '.offline', 'nothing mounted' );
    return 1;
}

sub test_offline_dir_excluded_locally
{
    my ($self) = @_;
    sandbox($self);
    my ( undef, $dev0 )   = AAPP::Git::Refs::rev('develop');
    my ( undef, $plans0 ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->verb_call( 'offline', 'mount' );
    my ( undef, $dev1 )   = AAPP::Git::Refs::rev('develop');
    my ( undef, $plans1 ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $dev1,   $dev0,   'develop unchanged' );
    $self->eq_or_die( $plans1, $plans0, 'plans unchanged' );
    $self->match_or_die( AAPP::Tests::read_text('.git/info/exclude'), qr/\.offline/, '.offline excluded locally' );
    return 1;
}

sub test_allocate_uses_offset
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    set_ctl( $ctl, 'fail.log' );
    my ( undef, $plans0 ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'First offline defect' );
    $self->eq_or_die( $r->{exit}, 0, 'offline fallback log succeeds: ' . $r->{err} );
    my ($id) = off_ids();
    $self->eq_or_die( $id, 1007, 'first offline id is max(7) + 1000' );
    my ( undef, $plans1 ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $plans1, $plans0, '.plans untouched' );
    return 1;
}

sub test_allocate_subsequent_increments_by_one
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    set_ctl( $ctl, 'fail.log' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'First offline' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/b.sh', 'Second offline' );
    my @ids = sort { $a <=> $b } off_ids();
    $self->eq_or_die( join( ',', @ids ), '1007,1008', 'subsequent id increments by 1' );
    return 1;
}

sub test_custom_offset_configuration
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    set_ctl( $ctl, 'fail.log' );
    $self->git_or_die( "cfg", AAPP::Git::Config::config_set( 'aapp.offlineIdOffset', '5000' ) );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'Custom offset' );
    my ($id) = off_ids();
    $self->eq_or_die( $id, 5007, 'uses custom offlineIdOffset 5000' );
    return 1;
}

sub test_plugin_smart_fallback_on_timeout
{
    my ($self) = @_;
    my $ctl = sandbox( $self, timeout => '1' );
    set_ctl( $ctl, 'hang.log' );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'The tracker hangs' );
    $self->eq_or_die( $r->{exit}, 0, 'timeout falls back to offline: ' . $r->{err} );
    $self->match_or_die( $r->{out} . $r->{err}, qr/offline/i, 'timeout fallback prints advisory' );
    my @ids = off_ids();
    $self->true_or_die( scalar(@ids) == 1, 'row staged in .offline' );
    return 1;
}

sub test_offline_only_skips_network
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    $self->verb_call( 'offline', 'on' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'Offline only' );
    my @ids = off_ids();
    $self->true_or_die( scalar(@ids) == 1, 'staged while offlineOnly' );
    my $log = AAPP::Tests::read_text("$ctl/log");
    $self->eq_or_die( $log, '', 'provider not called in offlineOnly mode' );
    $self->verb_call( 'offline', 'off' );
    return 1;
}

sub test_offline_disabled_fails_closed
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    set_ctl( $ctl, 'fail.log' );
    $self->git_or_die( "cfg", AAPP::Git::Config::config_set( 'aapp.offlineEnabled', 'false' ) );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'Should fail' );
    $self->true_or_die( $r->{exit} != 0, 'fails closed when offlineEnabled=false' );
    $self->true_or_die( !off_ids(),      'nothing staged' );
    return 1;
}

sub test_offline_issue_in_every_view
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    set_ctl( $ctl, 'fail.log' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'Visible everywhere' );
    my ($id) = off_ids();
    my $d = $self->verb_call( 'draft', 'waits-offline' );
    $self->eq_or_die( $d->{exit}, 0, 'draft succeeds' );
    my ($pid) = ( $d->{out} . $d->{err} ) =~ /(P-\d+)/;
    my $blk = $self->verb_call( 'plan', 'block', $pid, $id );
    $self->eq_or_die( $blk->{exit}, 0, 'plan block on offline issue succeeds: ' . $blk->{err} );
    my $lst = $self->verb_call( 'issue', 'list' );
    $self->match_or_die( $lst->{out}, qr/#$id.*offline/s, 'issue list shows offline marker' );
    my $st = $self->verb_call('status');
    $self->match_or_die( $st->{out}, qr/#$id/, 'status shows offline issue' );
    return 1;
} ## end sub test_offline_issue_in_every_view

sub test_status_reports_staged_offline_work
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    set_ctl( $ctl, 'fail.log' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'Staged row' );
    my ($id) = off_ids();
    my $r = $self->verb_call( 'offline', 'status' );
    $self->eq_or_die( $r->{exit}, 0, 'offline status succeeds' );
    $self->match_or_die( $r->{out}, qr/#$id/, 'offline status reports staged id' );
    my $st = $self->verb_call('status');
    $self->match_or_die( $st->{out}, qr/Staged Offline Work.*#$id/s, 'status has Staged Offline Work section' );
    $self->match_or_die( $st->{out}, qr/offline sync/i,              'status mentions offline sync action' );
    my $j = $self->verb_call( 'offline', 'status', 'json' );
    my ( undef, $doc ) = AAPP::JSON::decode( $j->{out} );
    $self->eq_or_die( $doc->{command}, 'offline status', 'the json names the word' );
    $self->eq_or_die( join( ',', grep { $_ ne 'version' && $_ ne 'command' && $_ ne 'generated_at' && $_ ne 'repository' && $_ ne 'state' } AAPP::JSON::key_order($doc) ),
        'word,mounted,mode,staged', 'its keys in the documented order' );
    $self->true_or_die( ref( $doc->{mounted} ) eq 'AAPP::JSON::Boolean' && $doc->{mounted}, 'mounted a boolean' );
    return 1;
}

sub test_offline_issue_local_archive
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    set_ctl( $ctl, 'fail.log' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'Close offline' );
    my ($id) = off_ids();
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    my $r = $self->verb_call( 'issue', 'close', $id, 'sha', $sha, 'summary', 'Closed offline.' );
    $self->eq_or_die( $r->{exit}, 0, 'offline close succeeds: ' . $r->{err} );
    $self->true_or_die( !off_ids(), 'removed from .offline/ISSUES.md' );
    $self->match_or_die( AAPP::Tests::read_text('.offline/done/000-issues-archive.md'), qr/\| #$id \|.*Closed offline/, 'archived in .offline/done' );
    return 1;
}

sub test_offline_issue_abort_archives_row
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    set_ctl( $ctl, 'fail.log' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'Abort offline' );
    my ($id)  = off_ids();
    my $d     = $self->verb_call( 'draft', 'blocked-by-abort' );
    my ($pid) = ( $d->{out} . $d->{err} ) =~ /(P-\d+)/;
    $self->verb_call( 'plan', 'block', $pid, $id );
    my $ab = $self->verb_call( 'issue', 'abort', $id, 'reason', 'Withdrawn offline.' );
    $self->eq_or_die( $ab->{exit}, 0, 'offline abort succeeds: ' . $ab->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.offline/done/000-issues-archive.md'), qr/\| #$id \|.*`aborted`/, 'archived as aborted' );
    $self->true_or_die( AAPP::Tests::read_text( plan_file($pid) ) !~ /#$id/, 'plan unblocked' );
    return 1;
} ## end sub test_offline_issue_abort_archives_row

sub test_unmount_refuses_when_dirty
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    set_ctl( $ctl, 'fail.log' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'Dirty worktree' );
    my $bad = $self->verb_call( 'offline', 'unmount' );
    $self->true_or_die( $bad->{exit} != 0, 'unmount refused when dirty' );
    $self->true_or_die( -d '.offline',     '.offline kept' );
    my $ok = $self->verb_call( 'offline', 'unmount', 'force' );
    $self->eq_or_die( $ok->{exit}, 0, 'unmount force succeeds: ' . $ok->{err} );
    $self->true_or_die( !-d '.offline', '.offline removed' );
    my ( undef, $kept ) = AAPP::Git::run_git( {}, 'show', 'offline:ISSUES.md' );
    $self->match_or_die( $kept // '', qr/Dirty worktree/, 'offline branch keeps staged work' );
    return 1;
} ## end sub test_unmount_refuses_when_dirty

sub test_offline_sync_promotes_and_relinks
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    set_ctl( $ctl, 'fail.log' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'Promote me' );
    my ($tmp) = off_ids();
    my $d     = $self->verb_call( 'draft', 'waits-for-sync' );
    my ($pid) = ( $d->{out} . $d->{err} ) =~ /(P-\d+)/;
    $self->verb_call( 'plan', 'block', $pid, $tmp );

    rm_ctl( $ctl, 'fail.log' );
    set_ctl( $ctl, 'ids', "#401\n" );
    my $sy = $self->verb_call( 'offline', 'sync' );
    $self->eq_or_die( $sy->{exit}, 0, 'offline sync succeeds: ' . $sy->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/\| #401 \|/,                'moved to main ledger as #401' );
    my ($ids) = AAPP::Doc::Head::blocked_on_parse( AAPP::Tests::plan_value( plan_file($pid), 'Blocked On' ) // '' );
    $self->true_or_die( ( grep { $_ eq '#401' } @{ $ids // [] } ), 'plan Blocked On relinked to #401' );
    return 1;
} ## end sub test_offline_sync_promotes_and_relinks

sub test_sync_preserves_offline_commit_messages
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    set_ctl( $ctl, 'fail.log' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'Commit msg stays' );
    my ($tmp) = off_ids();
    my $sha = $self->commit_in( '.', 'src/a.sh', "a=2\n", "fix(#$tmp): local fix" );
    $self->verb_call( 'issue', 'close', $tmp, 'sha', $sha, 'summary', 'Fixed offline.' );

    rm_ctl( $ctl, 'fail.log' );
    set_ctl( $ctl, 'ids', "#402\n" );
    my $sy = $self->verb_call( 'offline', 'sync' );
    $self->eq_or_die( $sy->{exit}, 0, 'sync succeeds: ' . $sy->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), qr/\| #402 \|.*logged offline as #$tmp/, 'archived with former id note' );
    my ( undef, $msg ) = AAPP::Git::run_git( {}, 'log', '-1', '--format=%s', $sha );
    $self->eq_or_die( $msg =~ s/\s+$//r, "fix(#$tmp): local fix", 'commit message untouched' );
    return 1;
} ## end sub test_sync_preserves_offline_commit_messages

sub test_sync_closed_issue_keeps_observation
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    set_ctl( $ctl, 'fail.log' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'Observed a|b offline' );
    my ($tmp) = off_ids();
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    $self->verb_call( 'issue', 'close', $tmp, 'sha', $sha, 'summary', 'Fixed offline.' );
    $self->match_or_die( AAPP::Tests::read_text('.offline/done/000-issues-archive.md'), qr/^\| #\Q$tmp\E \| `Low` \| `CLI` \| [0-9-]+ \| `src\/a\.sh` \| Observed a\\\|b offline \|/m, 'the offline archive row keeps the observation' );
    unlink('.offline/closed.rows');
    rm_ctl( $ctl, 'fail.log' );
    set_ctl( $ctl, 'ids', "#404\n" );
    my $sy = $self->verb_call( 'offline', 'sync' );
    $self->eq_or_die( $sy->{exit}, 0, 'sync succeeds: ' . $sy->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), qr/^\| #404 \| `Low` \| `CLI` \| [0-9-]+ \| `src\/a\.sh` \| Observed a\\\|b offline \| .*logged offline as #\Q$tmp\E/m, 'the main archive row keeps it under the real id' );
    my ($logged) = grep {/"event": "issue\.log"/} split( /\n/, AAPP::Tests::read_text("$ctl/log") );
    $self->match_or_die( $logged // '', qr/"location": "`src\/a\.sh`", "symptom": "Observed a\|b offline"/, 'issue.log without the closed row sends the archive row\'s observation' );
    return 1;
}

sub test_former_id_lookup_resolves_to_canonical
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    set_ctl( $ctl, 'fail.log' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'Lookup test' );
    my ($tmp) = off_ids();
    rm_ctl( $ctl, 'fail.log' );
    set_ctl( $ctl, 'ids', "#403\n" );
    $self->verb_call( 'offline', 'sync' );
    $self->eq_or_die( $self->lib_call( 'issue', 'issue_locate', $tmp )->{ret}[0] // '', 'active', 'issue_locate resolves former id' );
    my $issue = $self->lib_call( 'issue', 'issue_row', $tmp )->{ret}[0];
    $self->eq_or_die( ( $issue // {} )->{id} // '', '403', 'issue_row resolves former id' );

    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    my $cl = $self->verb_call( 'issue', 'close', '403', 'sha', $sha, 'summary', 'Fixed lookup.' );
    $self->eq_or_die( $cl->{exit}, 0, 'close #403 succeeds: ' . $cl->{err} );
    $self->eq_or_die( $self->lib_call( 'issue', 'issue_locate', $tmp )->{ret}[0] // '', 'archive', 'issue_locate resolves archived former id' );
    return 1;
} ## end sub test_former_id_lookup_resolves_to_canonical

sub test_sync_sends_description_and_notes
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    set_ctl( $ctl, 'fail.log' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'note', 'initial desc', 'With notes' );
    my ($tmp) = off_ids();
    $self->verb_call( 'issue', 'note', $tmp, 'extra clue' );

    rm_ctl( $ctl, 'fail.log' );
    set_ctl( $ctl, 'ids', "#404\n" );
    set_ctl( $ctl, 'log', '' );
    $self->verb_call( 'offline', 'sync' );
    my $log = AAPP::Tests::read_text("$ctl/log");
    $self->match_or_die( $log, qr/initial desc/, 'payload sends description' );
    $self->match_or_die( $log, qr/extra clue/,   'payload sends notes' );
    my $notes = $self->verb_call( 'issue', 'list', 'note', '404' );
    $self->match_or_die( $notes->{out}, qr/extra clue/, 'store entries moved to real id' );
    return 1;
} ## end sub test_sync_sends_description_and_notes

sub test_sync_keeps_failed_row_staged
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    set_ctl( $ctl, 'fail.log' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/a.sh', 'Good one' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/b.sh', 'This has BADWORD here' );
    rm_ctl( $ctl, 'fail.log' );
    set_ctl( $ctl, 'failword', 'BADWORD' );
    set_ctl( $ctl, 'ids',      "#405\n" );
    my $sy = $self->verb_call( 'offline', 'sync' );
    $self->eq_or_die( $sy->{exit}, 0, 'partial sync exits 0' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/\| #405 \|/,         'good row published' );
    $self->match_or_die( $sy->{out} . $sy->{err},                    qr/#1008|failed|kept/i, 'failed row reported' );
    my @left = off_ids();
    $self->true_or_die( scalar(@left) == 1 && AAPP::Tests::read_text('.offline/ISSUES.md') =~ /BADWORD/, 'failed row stays staged' );
    return 1;
} ## end sub test_sync_keeps_failed_row_staged

sub test_offline_draft_takes_temporary_plan_id
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    planid_provider( $self, $ctl );
    set_ctl( $ctl, 'fail.plan' );
    my $r1 = $self->verb_call( 'draft', 'over-the-ocean' );
    my $r2 = $self->verb_call( 'draft', 'second-thought' );
    $self->eq_or_die( $r1->{exit}, 0, 'first offline draft ok: ' . $r1->{err} );
    $self->eq_or_die( $r2->{exit}, 0, 'second offline draft ok: ' . $r2->{err} );
    my @files = sort glob('.offline/current/P*-*.md');
    $self->eq_or_die( scalar(@files), 2, 'two drafts in .offline/current' );
    my ($id1) = ( glob('.offline/current/P*-over-the-ocean.md') )[0] =~ m{/P(\d+)-};
    my ($id2) = ( glob('.offline/current/P*-second-thought.md') )[0] =~ m{/P(\d+)-};
    $self->eq_or_die( $id2, $id1 + 1, 'second temporary plan id increments by 1' );
    $self->true_or_die( !glob('.plans/current/P*-over-the-ocean.md'), 'not in .plans/current' );
    return 1;
} ## end sub test_offline_draft_takes_temporary_plan_id

sub test_sync_gives_draft_real_plan_id
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    planid_provider( $self, $ctl );
    set_ctl( $ctl, 'fail.plan' );
    $self->verb_call( 'draft', 'over-the-ocean' );
    $self->verb_call( 'draft', 'second-thought' );
    my ($f1)     = glob('.offline/current/P*-over-the-ocean.md');
    my ($tmp_id) = $f1 =~ m{/P(\d+)-};

    rm_ctl( $ctl, 'fail.plan' );
    set_ctl( $ctl, 'planids', "P-77\nP-78\n" );
    my $sy = $self->verb_call( 'offline', 'sync' );
    $self->eq_or_die( $sy->{exit}, 0, 'sync drafts succeeds: ' . $sy->{err} );
    $self->true_or_die( -f '.plans/current/P77-over-the-ocean.md' && -f '.plans/current/P78-second-thought.md', 'drafts moved with real IDs' );
    my $p77 = AAPP::Tests::plan_text('.plans/current/P77-over-the-ocean.md');
    $self->eq_or_die( AAPP::Tests::text_value( $p77, 'Plan ID' ), 'P-77', 'header Plan ID rewritten to P-77' );
    $self->match_or_die( $p77, qr/drafted offline as P-$tmp_id/, 'former id noted' );
    $self->true_or_die( !glob('.offline/current/*.md'), '.offline/current emptied' );
    return 1;
} ## end sub test_sync_gives_draft_real_plan_id

sub test_sync_writes_draft_checklist
{
    my ($self) = @_;
    my $ctl = sandbox($self);
    planid_provider( $self, $ctl );
    set_ctl( $ctl, 'fail.plan' );
    $self->verb_call( 'draft', 'over-the-ocean' );
    my ($tmp_id) = ( glob('.offline/current/P*-over-the-ocean.md') )[0] =~ m{/P(\d+)-};
    $self->true_or_die( !-f AAPP::Tests::scratch_file("P-$tmp_id"), 'an offline draft writes no checklist under its temporary id' );

    rm_ctl( $ctl, 'fail.plan' );
    set_ctl( $ctl, 'planids', "P-77\n" );
    my $sy = $self->verb_call( 'offline', 'sync' );
    $self->eq_or_die( $sy->{exit}, 0, 'sync succeeds: ' . $sy->{err} );
    my $want = AAPP::Tests::read_text("$self->{kit}/templates/checklists/refine-checklist.md");
    $self->eq_or_die( AAPP::Tests::scratch_read('P-77') // '', $want,'the published draft gets the refine checklist under its real id' );
    return 1;
}

sub test_outbox_sent_before_tracker_read
{
    my ($self)     = @_;
    my $ctl        = sandbox($self);
    my $issue_json = sub
    {
        my ( $n, $f ) = @_;
        return qq({"id": "#$n", "sev": "Low", "type": "CORE", "date": "2026-10-01", "location": "`src/$f.sh`", "symptom": "Defect $n shows.", "status": "open"}\n);
    };
    set_ctl( $ctl, 'lists' );
    set_ctl( $ctl, 'list', $issue_json->( 602, 'e' ) . $issue_json->( 1, 'a' ) . $issue_json->( 2, 'b' ) . $issue_json->( 3, 'c' ) );
    $self->verb_call( 'issue', 'list', 'confirm' );
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    set_ctl( $ctl, 'fail.close' );
    $self->verb_call( 'issue', 'close', '1', 'sha', $sha, 'summary', 'Closed while away.' );
    $self->true_or_die( -s '.offline/outbox', 'close queued in outbox' );

    set_ctl( $ctl, 'log',  '' );
    set_ctl( $ctl, 'list', $issue_json->( 2, 'b' ) . $issue_json->( 3, 'c' ) . $issue_json->( 4, 'd' ) );
    $self->verb_call( 'issue', 'list' );
    $self->true_or_die( AAPP::Tests::read_text('.plans/ISSUES.md') !~ /\| #4 \|/,               'tracker listing not applied while outbox close is queued' );
    $self->true_or_die( AAPP::Tests::read_text("$ctl/log")         !~ /"event": "issue\.list"/, 'issue.list not called while outbox close is queued' );

    rm_ctl( $ctl, 'fail.close' );
    set_ctl( $ctl, 'log', '' );
    $self->verb_call( 'issue', 'list' );
    my @lines = split /\n/, AAPP::Tests::read_text("$ctl/log");
    my ($ci)  = grep { $lines[$_] =~ /"event": "issue\.close"/ } 0 .. $#lines;
    my ($li)  = grep { $lines[$_] =~ /"event": "issue\.list"/ } 0 .. $#lines;
    $self->true_or_die( defined $ci && defined $li && $ci < $li, 'outbox close sent before issue.list' );
    $self->true_or_die( !-s '.offline/outbox',                   'outbox drained' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/\| #4 \|/, 'tracker listing applied after outbox sent' );
    return 1;
} ## end sub test_outbox_sent_before_tracker_read

sub test_sync_commits_by_record
{
    my ($self)     = @_;
    my $ctl        = sandbox($self);
    my $issue_json = sub
    {
        my ( $n, $f ) = @_;
        return qq({"id": "#$n", "sev": "Low", "type": "CORE", "date": "2026-10-01", "location": "`src/$f.sh`", "symptom": "Defect $n shows.", "status": "open"}\n);
    };

    my $d2 = $self->verb_call( 'draft', 'commits-ledgers' );
    my ($pid2) = ( $d2->{out} . $d2->{err} ) =~ /(P-\d+)/;
    set_ctl( $ctl, 'fail.log' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/e.sh', 'Committed ledgers branch' );
    my ($tmp2) = off_ids();
    $self->verb_call( 'plan', 'block', $pid2, $tmp2 );
    rm_ctl( $ctl, 'fail.log' );
    set_ctl( $ctl, 'ids', "#602\n" );
    my ( undef, $plans1 ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $sy2 = $self->verb_call( 'offline', 'sync' );
    $self->eq_or_die( $sy2->{exit}, 0, 'sync with committed ledgers succeeds: ' . $sy2->{err} );
    my ( undef, $names2 ) = AAPP::Git::run_git( { dir => '.plans' }, 'log', '--name-only', '--format=', "$plans1..HEAD" );
    $self->match_or_die( $names2, qr{ISSUES\.md}, 'ledgers committed when tracker does not keep lists' );
    $self->match_or_die( $names2, qr{current/},   'plan committed alongside ledgers' );

    set_ctl( $ctl, 'lists' );
    set_ctl( $ctl, 'list', $issue_json->( 602, 'e' ) . $issue_json->( 1, 'a' ) . $issue_json->( 2, 'b' ) . $issue_json->( 3, 'c' ) );
    my $cf = $self->verb_call( 'issue', 'list', 'confirm' );
    $self->eq_or_die( $cf->{exit}, 0, 'list confirm succeeds: ' . $cf->{err} );
    my $d = $self->verb_call( 'draft', 'waits-too' );
    my ($pid) = ( $d->{out} . $d->{err} ) =~ /(P-\d+)/;

    set_ctl( $ctl, 'fail.log' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'src/d.sh', 'Tracker keeps record' );
    my ($tmp) = off_ids();
    $self->verb_call( 'plan', 'block', $pid, $tmp );

    rm_ctl( $ctl, 'fail.log' );
    set_ctl( $ctl, 'ids', "#601\n" );
    my ( undef, $plans0 ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $sy = $self->verb_call( 'offline', 'sync' );
    $self->eq_or_die( $sy->{exit}, 0, 'sync succeeds: ' . $sy->{err} );
    my ( undef, $names ) = AAPP::Git::run_git( { dir => '.plans' }, 'log', '--name-only', '--format=', "$plans0..HEAD" );
    $self->true_or_die( $names !~ /ISSUES\.md|issues_road_map\.md|000-issues-archive\.md/, 'ledgers not committed when tracker keeps record' );
    $self->match_or_die( $names, qr{current/}, 'plan committed' );
    return 1;
} ## end sub test_sync_commits_by_record

sub test_push_verbs_refuse_offline
{
    my ($self) = @_;
    sandbox($self);
    my $remote = File::Temp::tempdir( "aapp-off-XXXXXX", TMPDIR => 1, CLEANUP => 1 );
    $self->ok_cmd( 'git', 'init',   '-q',  '--bare', $remote );
    $self->ok_cmd( 'git', 'remote', 'add', 'origin', $remote );
    $self->verb_call( 'offline', 'mount' );
    my $p1 = $self->verb_call('push');
    my ( undef, $ls1 ) = AAPP::Git::run_git( {}, 'ls-remote', 'origin', 'offline' );
    $self->eq_or_die( $ls1 // '', '', 'offline not pushed by default' );

    $self->git_or_die( "cfg", AAPP::Git::Config::config_set( 'aapp.syncWorktrees', 'plans agents githooks offline' ) );
    my $p2 = $self->verb_call('push');
    my $s2 = $self->verb_call('sync');
    $self->true_or_die( $p2->{exit} != 0 && $p2->{out} . $p2->{err} =~ /offline/, 'push refuses offline in syncWorktrees' );
    $self->true_or_die( $s2->{exit} != 0 && $s2->{out} . $s2->{err} =~ /offline/, 'sync refuses offline in syncWorktrees' );
    return 1;
} ## end sub test_push_verbs_refuse_offline

AAPP::Tests::run_file(__FILE__) unless caller;
