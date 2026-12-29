package AAPP::T::Verb::Issue;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Find  ();
use File::Path  ();
use File::Temp  ();
use Cwd             ();
use AAPP::Constants qw(RETURN_WARN RETURN_FAIL);
use AAPP::Doc::Plan ();
use AAPP::JSON      ();
use AAPP::Tests     ();

# The Status a block writes (the plan-state registry's 'blocked').
our $BLOCKED = '🟥 BLOCKED';

# Each test_<name> sub is described by its line in lib/docs/verbs/issue.md. Run alone: perl -Ilib t/verb/issue.t

my $HDR  = '| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |';
my $SEP  = '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |';
my $AHDR = '| # | Sev | Type | Date Opened | Location | Symptom / Problem | Date Resolved | Target Commit / Release | Plan / Resolution Summary |';
my $ASEP = '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |';

sub _row
{
    my ( $n, $sev, $type, $date, $loc, $sym, $fix, $st ) = @_;
    $sev  //= '`Low`';
    $type //= '`CORE`';
    $date //= '2026-09-01';
    $loc  //= '`a.sh`';
    $sym  //= "Defect $n.";
    $fix  //= '';
    $st   //= '🟡 `Incubated`';
    return "| #$n | $sev | $type | $date | $loc | $sym | $fix | $st |";
}

sub sandbox
{
    my ( $self, %opt ) = @_;
    $self->init_project();
    $self->hookless() unless $opt{wired};
    for my $f (qw(a.sh b.sh c.sh d.sh)) { AAPP::Tests::write_text( $f, "$f=1\n" ); }
    AAPP::Tests::write_text( 'CHANGELOG.md', "# Changelog\n\n## [Unreleased]\n" );
    $self->git_or_die( 'stage src',  AAPP::Git::Index::stage( [qw(a.sh b.sh c.sh d.sh CHANGELOG.md)] ) );
    $self->git_or_die( 'commit src', AAPP::Git::Index::commit( 'chore: sources', { hooks => 0 } ) );
    $self->git_or_die( 'cfg',        AAPP::Git::Config::config_set( 'aapp.offlineEnabled', $opt{offline} // 'false' ) );
    $self->git_or_die( 'cfg',        AAPP::Git::Config::config_set( 'aapp.issueFixWait',   '0' ) );
    $self->git_or_die( 'cfg',        AAPP::Git::Config::config_set( 'aapp.planWorktrees',  $opt{plan_wt} // 'off' ) );
    $self->git_or_die( 'cfg',        AAPP::Git::Config::config_set( 'aapp.issueId',        '13' ) );
    $self->git_or_die( 'cfg',        AAPP::Git::Config::config_set( 'aapp.planId',         '2' ) );
    $self->git_or_die( 'cfg',        AAPP::Git::Config::config_set( 'aapp.issueTypes',     $opt{types} // 'CORE CLI DOCS BUG' ) );

    my $rows = $opt{rows} // join( "\n",
        _row( 10, '`Low`',    '`CLI`',  '2026-09-01', '`a.sh`', 'Pipe `a\|b` breaks.' ),
        _row( 11, '`Medium`', '`CORE`', '2026-09-02', '`b.sh`', 'Second defect.' ),
        _row( 12, '`Low`',    '`CORE`', '2026-09-03', '`c.sh`', 'Third defect.' ),
    );
    AAPP::Tests::write_text( '.plans/ISSUES.md', "# Issues\n\n$HDR\n$SEP\n" . ( $rows ne '' ? "$rows\n" : '' ) );
    AAPP::Tests::write_text( '.plans/done/000-issues-archive.md',
        "# Archive\n\n$AHDR\n$ASEP\n| #5 | `Low` | `CLI` | 2026-08-01 | `d.sh` | Old defect. | 2026-08-02 | `0000000` | Old. |\n" );
    AAPP::Tests::write_text( '.plans/issues_road_map.md',
        $opt{roadmap} // "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n- [ ] #11 -> Second defect.\n- [ ] #10 -> Pipe breaks.\n- [ ] #12 -> Third defect.\n### Low\n" );
    $self->git_or_die( 'stage plans',  AAPP::Git::Index::stage( [ 'ISSUES.md', 'done/000-issues-archive.md', 'issues_road_map.md' ], { dir => '.plans' } ) );
    $self->git_or_die( 'commit plans', AAPP::Git::Index::commit( 'chore: fixture ledgers', { dir => '.plans', hooks => 0 } ) );
    return 1;
} ## end sub sandbox

sub seed_plan
{
    my ( $self, $file, $id, %opt ) = @_;
    my $title     = $opt{is_group} ? "Group Plan $id" : "Plan $id";
    my $status    = $opt{status} // '⚡ In Development';
    my $issue     = $opt{issue}  // 'none';
    my $base      = $opt{base}   // 'main';
    my $base_line = $base eq 'none' ? 'none' : do {
        my ( undef, $bsha ) = AAPP::Git::Refs::short($base);
        $bsha ||= ( AAPP::Git::Refs::short('HEAD') )[1];
        "`$bsha` ($base)";
    };
    my @blocked = ( defined $opt{blocked} && $opt{blocked} ne 'none' ) ? ( 'Blocked On' => $opt{blocked} ) : ();
    my $body    = AAPP::Tests::plan_fixture(
        "$title: Demo",
        [   Created      => '2026-09-01',
            'Last Refined' => '2026-09-01',
            ( $opt{is_group} ? () : ( 'Target Issue' => $issue ) ),
            'Plan ID'        => $id,
            Changelog        => 'Added: demo feature',
            'Commit Mode'    => 'atomic',
            'Changelog Mode' => 'plan',
            Status           => $status,
            Base             => $base_line,
            @blocked,
            Commits => $opt{commits} // 'none',
            @{ $opt{fields} // [] },
        ],
        ( $opt{is_group} ? () : [ '<!-- AAPP-PROTOCOL:START v0.9.0 -->', '<!-- AAPP-PROTOCOL:END -->' ] ),
        [ 'Technical Blueprint', 'Demo.' ],
        [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => $opt{target} // 'a.sh', why => 'demo' } ) ],
        [ 'Change Log', AAPP::Tests::field_line( '2026-09-01', 'Started.' ) ],
    );
    AAPP::Tests::plan_write( ".plans/current/$file", $body );
    $self->git_or_die( 'stage p',  AAPP::Git::Index::stage( ["current/$file"], { dir => '.plans' } ) );
    $self->git_or_die( 'commit p', AAPP::Git::Index::commit( "plan: $id", { dir => '.plans', hooks => 0 } ) );
    return ".plans/current/$file";
} ## end sub seed_plan

sub bind_plan
{
    my ( $self, $id, $dir ) = @_;
    my ( undef, $gd ) = AAPP::Git::git_dir( defined $dir ? { dir => $dir } : {} );
    AAPP::Tests::write_text( "$gd/aapp_active_plan", "$id\n" );
}

sub write_plugin
{
    my ( $name, $script ) = @_;
    File::Path::make_path(".agents/skills/$name");
    AAPP::Tests::write_text( ".agents/skills/$name/run", $script );
    chmod 0755, ".agents/skills/$name/run";
}

# Usage     : my $yes = mini_targets($file, 'b.sh')
# Purpose   : Whether a plan's Target Files entries (read through their parser) name the path.
# Returns   : 1 or ''.
sub mini_targets { my ( $file, $path ) = @_; return ( grep { $_->{path} eq $path } AAPP::Tests::plan_entries( $file, 'target' ) ) ? 1 : ''; }

sub has_row      { my ($id) = @_; $id =~ s/^#//; return AAPP::Tests::read_text('.plans/ISSUES.md')                  =~ /^\| #\Q$id\E \|/m; }
sub has_archived { my ($id) = @_; $id =~ s/^#//; return AAPP::Tests::read_text('.plans/done/000-issues-archive.md') =~ /^\| #\Q$id\E \|/m; }
sub cfg_get      { AAPP::Git::forget(); my ( undef, $v ) = AAPP::Git::Config::config_get( $_[0] ); return $v; }

# ------------------------------------------------------------------------------
# Counter & Allocation
# ------------------------------------------------------------------------------

sub test_allocate_claims_and_advances
{
    my ($self) = @_;
    sandbox($self);
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'The counter numbers this one' );
    $self->eq_or_die( $r->{exit}, 0, 'log succeeds: ' . $r->{err} );
    $self->true_or_die( has_row(13), 'row #13 written' );
    $self->eq_or_die( cfg_get('aapp.issueId'), '14', 'counter advanced to 14' );
    return 1;
}

sub test_non_integer_counter_fails_closed
{
    my ($self) = @_;
    sandbox($self);
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_set( 'aapp.issueId', 'abc' ) );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'Bad counter' );
    $self->true_or_die( $r->{exit} != 0, 'non-integer counter refused' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/git config --unset aapp\.issueId/, 'names unset command' );
    $self->eq_or_die( cfg_get('aapp.issueId'), 'abc', 'counter untouched' );
    return 1;
}

sub test_provider_allocate_ratchets_counter
{
    my ($self) = @_;
    sandbox($self);
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\necho '{"status":"ok","id":"#40"}'\n} );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'Tracker id' );
    $self->eq_or_die( $r->{exit}, 0, 'provider log succeeds: ' . $r->{err} );
    $self->true_or_die( has_row(40), 'row #40 written' );
    $self->eq_or_die( cfg_get('aapp.issueId'), '41', 'counter ratcheted to 41' );
    return 1;
}

sub test_failing_provider_refuses_allocation
{
    my ($self) = @_;
    sandbox($self);
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\nexit 3\n} );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'Should fail' );
    $self->true_or_die( $r->{exit} != 0, 'failing provider refuses' );
    $self->true_or_die( !has_row(13),    'no row written' );
    return 1;
}

# ------------------------------------------------------------------------------
# Queue & Levels (P-89)
# ------------------------------------------------------------------------------

sub test_queue_appends_to_road_map
{
    my ($self) = @_;
    sandbox( $self, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n" );
    my $r = $self->verb_call( 'issue', 'queue', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'queue 10 succeeds: ' . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/issues_road_map.md'), qr/- \[ \] #10/, '#10 added to road map' );
    return 1;
}

sub test_queue_remove
{
    my ($self) = @_;
    sandbox($self);
    my $r = $self->verb_call( 'issue', 'queue', '10', 'remove' );
    $self->eq_or_die( $r->{exit}, 0, 'queue remove succeeds: ' . $r->{err} );
    $self->true_or_die( AAPP::Tests::read_text('.plans/issues_road_map.md') !~ /#10\b/, '#10 removed from road map' );
    $self->true_or_die( has_row(10),                                                    'row #10 stays in ISSUES.md' );
    return 1;
}

sub test_queue_refuses_invalid_or_resolved
{
    my ($self) = @_;
    sandbox($self);
    my ( undef, $before ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $u = $self->verb_call( 'issue', 'queue', '999' );
    my $a = $self->verb_call( 'issue', 'queue', '5' );
    my $q = $self->verb_call( 'issue', 'queue', '10' );
    $self->true_or_die( $u->{exit} != 0 && $a->{exit} != 0 && $q->{exit} != 0, 'unknown, archived, already queued all refused' );
    my ( undef, $after ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $after, $before, 'nothing committed on queue refusals' );
    return 1;
}

sub test_fix_refuses_unqueued_issue
{
    my ($self) = @_;
    sandbox( $self, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n" );
    my $r = $self->verb_call( 'issue', 'fix', '10' );
    $self->true_or_die( $r->{exit} != 0, 'fix of unqueued issue refused' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/aapp issue queue 10/, 'names queue command' );
    return 1;
}

sub test_fix_accepts_queued_issue
{
    my ($self) = @_;
    sandbox($self);
    my $r = $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'fix of queued issue succeeds: ' . $r->{err} );
    $self->true_or_die( -f '.plans/current/fix-10.md', 'mini plan opened' );
    return 1;
}

sub test_fix_next_blocker_falls_back_to_queued
{
    my ($self) = @_;
    sandbox($self);
    my $r = $self->verb_call( 'issue', 'fix', 'next-blocker' );
    $self->eq_or_die( $r->{exit}, 0, 'next-blocker falls back to queued: ' . $r->{err} );
    $self->true_or_die( -f '.plans/current/fix-11.md', 'claims top queued #11' );
    return 1;
}

sub test_log_does_not_append_to_road_map
{
    my ($self) = @_;
    sandbox( $self, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n" );
    my $before = AAPP::Tests::read_text('.plans/issues_road_map.md');
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'Unqueued defect' );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/issues_road_map.md'), $before, 'road map unchanged by log' );
    return 1;
}

sub test_planning_health_validates_queue_format
{
    my ($self) = @_;
    sandbox($self);
    my $ok = $self->perl_call( {}, 'AAPP::Health', 'check_planning_health' );
    $self->true_or_die( $ok->{exit} == 0 && $ok->{ret}[1] !~ /\[Work Queue\]/, 'two sections pass health', $ok->{ret}[1] );
    AAPP::Tests::write_text( '.plans/issues_road_map.md', "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n\n## Extra\n" );
    my $bad = $self->perl_call( {}, 'AAPP::Health', 'check_planning_health' );
    $self->true_or_die( $bad->{ret}[0] == RETURN_FAIL && $bad->{ret}[1] =~ /\[Work Queue\] '## Extra'/, 'extra ## section refused by health', $bad->{ret}[1] );
    return 1;
}

sub test_queue_sends_provider_steps
{
    my ($self) = @_;
    sandbox( $self, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n- [ ] #11 -> Second defect.\n### Low\n" );
    my $ctl = File::Temp::tempdir( 'aapp-q-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\ncat >> "$ctl/log"\necho '{"status":"ok"}'\n} );
    $self->verb_call( 'issue', 'queue', '10' );
    $self->verb_call( 'issue', 'queue', '10', 'remove' );
    my $log = AAPP::Tests::read_text("$ctl/log");
    $self->match_or_die( $log, qr/"event":\s*"issue\.queue"/,   'sends issue.queue' );
    $self->match_or_die( $log, qr/"event":\s*"issue\.unqueue"/, 'sends issue.unqueue' );
    return 1;
}

sub test_listing_provider_owns_the_queue
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-ql-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    AAPP::Tests::write_text( "$ctl/list",
        qq({"id":"#10","sev":"Low","type":"CLI","date":"2026-09-01","location":"`a.sh`","symptom":"Pipe","status":"open","queued":true}\n) );
    write_plugin( 'aapp-issue-tracker', <<"EOF" );
#!/bin/sh
cat >/dev/null
step=\${AAPP_PLUGIN_STEP#issue.}
if [ "\$step" = list ]; then
  cat "$ctl/list" > "\$AAPP_PLUGIN_LIST"
  echo '{"status":"ok","handled":"list"}'
elif [ "\$step" = queue ]; then
  echo '{"status":"failed","message":"denied"}'
else
  echo '{"status":"ok"}'
fi
EOF
    $self->verb_call( 'issue', 'list', 'confirm' );
    my $bad = $self->verb_call( 'issue', 'queue', '11' );
    $self->true_or_die( $bad->{exit} != 0, 'refused issue.queue changes nothing' );
    $self->verb_call( 'issue', 'list' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/issues_road_map.md'), qr/#10/, 'sync rebuilds queued from listing' );
    return 1;
} ## end sub test_listing_provider_owns_the_queue

sub test_queue_levels
{
    my ($self) = @_;
    sandbox( $self, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n" );
    $self->verb_call( 'issue', 'queue', '10' );
    $self->verb_call( 'issue', 'queue', '11', 'urgent' );
    $self->verb_call( 'issue', 'queue', '12', 'low' );
    my $rm = AAPP::Tests::read_text('.plans/issues_road_map.md');
    $self->match_or_die( $rm, qr/### 🔺 Urgent\n.*#11.*\(queued \d{4}-\d{2}-\d{2}\)/s, 'urgent level' );
    $self->match_or_die( $rm, qr/### Normal\n.*#10.*\(queued \d{4}-\d{2}-\d{2}\)/s,   'normal level' );
    $self->match_or_die( $rm, qr/### Low\n.*#12.*\(queued \d{4}-\d{2}-\d{2}\)/s,      'low level' );
    return 1;
}

sub test_queue_moves_between_levels
{
    my ($self) = @_;
    sandbox( $self, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n" );
    $self->verb_call( 'issue', 'queue', '10', 'low' );
    my $r = $self->verb_call( 'issue', 'queue', '10', 'urgent' );
    $self->eq_or_die( $r->{exit}, 0, 'move level succeeds: ' . $r->{err} );
    my $rm = AAPP::Tests::read_text('.plans/issues_road_map.md');
    $self->match_or_die( $rm, qr/### 🔺 Urgent\n- \[ \] #10/, 'moved to Urgent' );
    $self->true_or_die( ( () = ( $rm =~ /#10\b/g ) ) == 1, 'appears only once' );
    return 1;
}

sub test_next_blocker_takes_levels_in_order
{
    my ($self) = @_;
    sandbox( $self,
        roadmap =>
            "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n\n### 🔺 Urgent\n- [ ] #12 -> Third defect. (queued 2026-09-03)\n\n### Normal\n- [ ] #10 -> Pipe. (queued 2026-09-01)\n\n### Low\n- [ ] #11 -> Second. (queued 2026-09-02)\n"
    );
    my $r = $self->verb_call( 'issue', 'fix', 'next-blocker' );
    $self->eq_or_die( $r->{exit}, 0, 'next-blocker succeeds: ' . $r->{err} );
    $self->true_or_die( -f '.plans/current/fix-12.md', 'takes Urgent #12 before Normal/Low' );
    return 1;
}

sub test_health_knows_the_levels
{
    my ($self) = @_;
    sandbox( $self, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n\n### 🔺 Urgent\n\n### Normal\n\n### Low\n" );
    my $ok = $self->perl_call( {}, 'AAPP::Health', 'check_planning_health' );
    $self->true_or_die( $ok->{exit} == 0 && $ok->{ret}[1] !~ /\[Work Queue\]/, 'three queue levels pass health', $ok->{ret}[1] );
    AAPP::Tests::write_text( '.plans/issues_road_map.md', "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n\n### Bogus\n### Normal\n### Low\n" );
    my $bad = $self->perl_call( {}, 'AAPP::Health', 'check_planning_health' );
    $self->true_or_die( $bad->{ret}[0] == RETURN_FAIL && $bad->{ret}[1] =~ /\[Work Queue\] '### Bogus'/, 'unknown ### heading refused', $bad->{ret}[1] );
    return 1;
}

sub test_list_shows_severity_dates_status
{
    my ($self) = @_;
    sandbox( $self, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n" );
    $self->verb_call( 'issue', 'queue', '10', 'urgent' );
    my $r = $self->verb_call( 'issue', 'list' );
    $self->eq_or_die( $r->{exit}, 0, 'list succeeds' );
    $self->match_or_die( $r->{out}, qr/#10.*Low.*Incubated.*2026-09-01.*queued.*urgent/is, 'shows sev, status, logged date, queue level' );
    return 1;
}

sub test_status_empty_queue_lists_no_issue
{
    my ($self) = @_;
    sandbox( $self, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n" );
    my $r = $self->verb_call('status');
    $self->eq_or_die( $r->{exit}, 0, 'status succeeds' );
    $self->match_or_die( $r->{out}, qr/nothing.*queued|0 queued/i, 'says nothing queued' );
    $self->true_or_die( $r->{out} !~ /#10\b/, 'does not list unqueued #10' );
    return 1;
}

sub test_status_shows_queue_with_facts
{
    my ($self) = @_;
    sandbox( $self, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n\n### 🔺 Urgent\n- [ ] #10 -> Pipe breaks. (queued 2026-09-05)\n### Normal\n### Low\n" );
    my $r = $self->verb_call('status');
    $self->match_or_die( $r->{out}, qr/#10.*Low.*2026-09-01/s, 'shows queued #10 with facts' );
    $self->true_or_die( $r->{out} !~ /#11\b/, 'omits unqueued #11' );
    return 1;
}

sub test_listing_priority_rebuilds_levels
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-lp-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    AAPP::Tests::write_text( "$ctl/list",
        qq({"id":"#10","sev":"Low","type":"CLI","date":"2026-09-01","location":"`a.sh`","symptom":"Pipe","status":"open","queued":true,"priority":"urgent","queued_at":"2026-09-06"}\n)
            . qq({"id":"#11","sev":"Medium","type":"CORE","date":"2026-09-02","location":"`b.sh`","symptom":"Second","status":"open"}\n)
            . qq({"id":"#12","sev":"Low","type":"CORE","date":"2026-09-03","location":"`c.sh`","symptom":"Third","status":"open","queued":true,"priority":"low","queued_at":"2026-09-07"}\n)
    );
    write_plugin( 'aapp-issue-tracker', <<"EOF" );
#!/bin/sh
cat >/dev/null
if [ "\$AAPP_PLUGIN_STEP" = issue.list ]; then
  cat "$ctl/list" > "\$AAPP_PLUGIN_LIST"
  echo '{"status":"ok","handled":"list"}'
else
  echo '{"status":"ok"}'
fi
EOF
    $self->verb_call( 'issue', 'list', 'confirm' );
    $self->verb_call( 'issue', 'list' );
    my $rm = AAPP::Tests::read_text('.plans/issues_road_map.md');
    $self->match_or_die( $rm, qr/### 🔺 Urgent\n- \[ \] #10.*queued 2026-09-06/s, 'rebuilds urgent level' );
    $self->match_or_die( $rm, qr/### Low\n- \[ \] #12.*queued 2026-09-07/s,      'rebuilds low level' );
    return 1;
} ## end sub test_listing_priority_rebuilds_levels

sub test_offline_sync_rewrites_queued_id
{
    my ($self) = @_;
    sandbox( $self, offline => 'true', roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n" );
    my $ctl = File::Temp::tempdir( 'aapp-oq-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    AAPP::Tests::write_text( "$ctl/fail", '1' );
    write_plugin( 'aapp-issue-tracker', <<"EOF" );
#!/bin/sh
cat >/dev/null
[ -f "$ctl/fail" ] && exit 3
if [ "\$AAPP_PLUGIN_STEP" = issue.log ]; then
  if grep -q "Offline unqueued" /dev/stdin 2>/dev/null || true; then :; fi
  echo '{"status":"ok","id":"#501"}'
else
  echo '{"status":"ok"}'
fi
EOF
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'Offline queued' );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'b.sh', 'Offline unqueued' );
    my ($tmp) = ( AAPP::Tests::read_text('.offline/ISSUES.md') =~ /^\| #(\d+) \|.*Offline queued/m );
    $self->verb_call( 'issue', 'queue', $tmp );
    unlink "$ctl/fail";
    AAPP::Tests::write_text( '.agents/skills/aapp-issue-tracker/run',
        "#!/bin/sh\ncat >/dev/null\nif [ \"\$AAPP_PLUGIN_STEP\" = issue.log ]; then\n  c=\$(cat \"$ctl/n\" 2>/dev/null || echo 0); c=\$((c+1)); echo \"\$c\" > \"$ctl/n\"; echo \"{\\\"status\\\":\\\"ok\\\",\\\"id\\\":\\\"#50\$c\\\"}\"\nelse\n  echo '{\"status\":\"ok\"}'\nfi\n"
    );
    chmod 0755, '.agents/skills/aapp-issue-tracker/run';
    $self->verb_call( 'offline', 'sync' );
    my $rm = AAPP::Tests::read_text('.plans/issues_road_map.md');
    $self->match_or_die( $rm, qr/#501\b/, 'queued id rewritten to #501' );
    $self->true_or_die( $rm !~ /#502\b/, 'unqueued offline issue not queued' );
    return 1;
} ## end sub test_offline_sync_rewrites_queued_id

# ------------------------------------------------------------------------------
# Close, List, Layout, Bootstrap
# ------------------------------------------------------------------------------

sub test_close_relocates_prunes_and_commits
{
    my ($self) = @_;

    # Kind 3 wired repo flow: log -> queue -> fix -> real .githooks commit -> close
    sandbox( $self, wired => 1, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n" );
    my $log = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'E2E issue lane bug' );
    $self->eq_or_die( $log->{exit}, 0, 'log succeeds' );
    $self->verb_call( 'issue', 'queue', '13' );
    my $fix = $self->verb_call( 'issue', 'fix', '13' );
    $self->eq_or_die( $fix->{exit}, 0, 'fix succeeds: ' . $fix->{err} );
    my $wt = '.workspace/fix-13';
    AAPP::Tests::write_text( "$wt/a.sh", "a=fixed\n" );
    $self->git_or_die( 'stage fix', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    my $c = $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'E2E fixed.', 'fix: resolve e2e (#13)' ); } );
    $self->eq_or_die( $c->{exit}, 0, 'wired fix commit succeeds: ' . $c->{err} );
    my $cl = $self->verb_call( 'issue', 'close', '13' );
    $self->eq_or_die( $cl->{exit}, 0, 'close succeeds: ' . $cl->{err} );
    $self->true_or_die( !has_row(13) && has_archived(13),                               'relocated from ISSUES.md to archive' );
    $self->true_or_die( AAPP::Tests::read_text('.plans/issues_road_map.md') !~ /#13\b/, 'pruned from road map' );
    return 1;
} ## end sub test_close_relocates_prunes_and_commits

sub test_close_plugin_failure_only_warns
{
    my ($self) = @_;
    sandbox($self);
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\nexit 3\n} );
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    my $r = $self->verb_call( 'issue', 'close', '10', 'sha', $sha, 'summary', 'Closed anyway.' );
    $self->eq_or_die( $r->{exit}, 0, 'close warns and exits 0 on plugin failure' );
    $self->true_or_die( has_archived(10), 'still archived' );
    return 1;
}

sub test_close_summary_escapes_pipes
{
    my ($self) = @_;
    sandbox($self);
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    $self->verb_call( 'issue', 'close', '10', 'sha', $sha, 'summary', 'Fix a|b pipe.' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), qr/Fix a\\\|b pipe\./, 'pipe escaped in archive row' );
    return 1;
}

sub test_close_keeps_the_observation
{
    my ($self) = @_;
    sandbox($self);
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    $self->eq_or_die( $self->verb_call( 'issue', 'close', '10', 'sha', $sha, 'summary', 'Fixed.' )->{exit}, 0, 'close' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), qr/^\| #10 \| `Low` \| `CLI` \| 2026-09-01 \| `a\.sh` \| Pipe `a\\\|b` breaks\. \| [0-9-]+ \| `\Q$sha\E` \| Fixed\. \|/m, 'the archive row keeps the location and symptom, verbatim' );
    $self->eq_or_die( ( $self->lib_call( 'issue', 'issue_archived', '10' )->{ret}[0] // {} )->{symptom} // '', 'Pipe `a|b` breaks.', 'and reads the symptom back' );
    return 1;
}

sub test_close_sends_envelope_and_reports_status
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'remote', 'add', 'origin', 'https://user:secret@example.com/org/repo.git' );
    my $ctl = File::Temp::tempdir( 'aapp-ce-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\ncat > "$ctl/env"\necho '{"status":"ok","message":"Synced upstream"}'\n} );
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    my $r = $self->verb_call( 'issue', 'close', '10', 'sha', $sha, 'summary', 'Fixed.' );
    $self->eq_or_die( $r->{exit}, 0, 'close succeeds: ' . $r->{err} );
    my $env = AAPP::Tests::read_text("$ctl/env");
    $self->true_or_die( $env !~ /secret/, 'credentials stripped from remote' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/Synced upstream/, 'prints returned status/message' );
    return 1;
}

sub test_close_archived_is_idempotent
{
    my ($self) = @_;
    sandbox($self);
    my $before = AAPP::Tests::read_text('.plans/done/000-issues-archive.md');
    my $r      = $self->verb_call( 'issue', 'close', '5' );
    $self->eq_or_die( $r->{exit},                                                  0,       'closing archived issue exits 0' );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), $before, 'archive unchanged' );
    return 1;
}

sub test_close_refuses_unknown_id_and_tokens
{
    my ($self) = @_;
    sandbox($self);
    $self->true_or_die( $self->verb_call( 'issue', 'close', '999' )->{exit} != 0,         'unknown id refused' );
    $self->true_or_die( $self->verb_call( 'issue', 'close', '10', 'bogus' )->{exit} != 0, 'unknown token refused' );
    $self->true_or_die( $self->verb_call( 'issue', 'close' )->{exit} != 0,                'missing id refused' );
    return 1;
}

sub test_list_default_cap_in_ledger_order
{
    my ($self) = @_;
    my $rows = join( "\n", map { _row($_) } 10 .. 34 );
    sandbox( $self, rows => $rows );
    my $r = $self->verb_call( 'issue', 'list' );
    $self->eq_or_die( $r->{exit}, 0, 'list succeeds' );
    $self->match_or_die( $r->{out}, qr/#10\b.*#29\b/s, 'shows first 20 in order' );
    $self->true_or_die( $r->{out} !~ /#30\b/, 'caps at 20' );
    $self->match_or_die( $r->{out}, qr/more|showing 20/i, 'shows overflow line' );
    return 1;
}

sub test_list_layout
{
    my ($self) = @_;
    sandbox($self);
    my $r = $self->verb_call( 'issue', 'list' );
    $self->match_or_die( $r->{out}, qr/^.*#10.*\n\s{8}Pipe/m, 'facts line then symptom at 8 spaces' );
    return 1;
}

sub test_list_facts_line
{
    my ($self) = @_;
    sandbox($self);
    my $r = $self->verb_call( 'issue', 'list' );
    $self->match_or_die( $r->{out}, qr/#10\s+Low\s+Incubated\s+logged 2026-09-01.*queued/, 'facts line holds id, sev, status, logged date, queued' );
    return 1;
}

sub test_list_notes_hint
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'note', '10', 'secret note text' );
    my $r = $self->verb_call( 'issue', 'list' );
    $self->match_or_die( $r->{out}, qr/1 note/, 'shows 1 note hint' );
    $self->match_or_die( $r->{out}, qr/1 note/, 'shows 1 note hint in list' );
    $self->true_or_die( $r->{out} !~ /secret note text/, 'note text not printed in list' );
    my $st = $self->verb_call('status');
    $self->match_or_die( $st->{out}, qr/1 note/, 'shows 1 note hint in status' );
    $self->true_or_die( $st->{out} !~ /secret note text/, 'note text not printed in status' );
    return 1;
}

sub test_list_symptom_wrapped
{
    my ($self) = @_;
    my $long = 'word ' x 25;
    sandbox( $self, rows => _row( 10, '`Low`', '`CLI`', '2026-09-01', '`a.sh`', $long ) );
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_set( 'aapp.statusOutputWidth', '60' ) );
    my $r = $self->verb_call( 'issue', 'list' );
    $self->match_or_die( $r->{out}, qr/^\s{8}word/m, 'wrapped at 8 spaces' );
    return 1;
}

sub test_status_pillar_same_layout
{
    my ($self) = @_;
    my $long = 'x' x 80;
    sandbox(
        $self,
        rows    => _row( 10, '`Low`', '`CLI`', '2026-09-01', '`a.sh`', $long ),
        roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n- [ ] #10 -> $long\n### Low\n"
    );
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_set( 'aapp.statusTextMax', '30' ) );
    my $r = $self->verb_call('status');
    $self->match_or_die( $r->{out}, qr/…/, 'symptom cut at statusTextMax with ellipsis' );
    return 1;
}

sub test_list_branch_fact
{
    my ($self) = @_;
    sandbox( $self,
        rows =>
            "| #10 | `Low` | `CLI` | 2026-09-01 | `a.sh` | On feat |  | 🟡 `Incubated` | feat |\n| #11 | `Low` | `CLI` | 2026-09-01 | `b.sh` | On main |  | 🟡 `Incubated` |  |\n"
    );
    AAPP::Tests::write_text( '.plans/ISSUES.md',
        "# Issues\n\n| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status | Branch |\n| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |\n| #11 | `Low` | `CLI` | 2026-09-01 | `b.sh` | On main |  | 🟡 `Incubated` |  |\n| #10 | `Low` | `CLI` | 2026-09-01 | `a.sh` | On feat |  | 🟡 `Incubated` | feat |\n"
    );
    $self->git_or_die( 'stage i',  AAPP::Git::Index::stage( ['ISSUES.md'], { dir => '.plans' } ) );
    $self->git_or_die( 'commit i', AAPP::Git::Index::commit( 'fixture branch col', { dir => '.plans', hooks => 0 } ) );
    $self->ok_cmd( 'git', 'checkout', '-qb', 'feat' );
    my $r = $self->verb_call( 'issue', 'list' );
    $self->match_or_die( $r->{out}, qr/\(branch: feat\)/, 'shows branch fact' );
    $self->match_or_die( $r->{out}, qr/#10.*#11/s,        'current branch issue listed first' );
    return 1;
} ## end sub test_list_branch_fact

sub test_list_tracker_fact
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-tf-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    AAPP::Tests::write_text( "$ctl/list",
              qq({"id":"#10","sev":"Low","type":"CLI","date":"2026-09-01","location":"`a.sh`","symptom":"Pipe","status":"open","tracker":"Jira","release":"v1.2"}\n)
            . qq({"id":"#11","sev":"Medium","type":"CORE","date":"2026-09-02","location":"`b.sh`","symptom":"Second","status":"open"}\n)
            . qq({"id":"#12","sev":"Low","type":"CORE","date":"2026-09-03","location":"`c.sh`","symptom":"Third","status":"open"}\n) );
    write_plugin( 'aapp-issue-tracker', <<"EOF" );
#!/bin/sh
cat >/dev/null
if [ "\$AAPP_PLUGIN_STEP" = issue.list ]; then
  cat "$ctl/list" > "\$AAPP_PLUGIN_LIST"
  echo '{"status":"ok","handled":"list"}'
else
  echo '{"status":"ok"}'
fi
EOF
    $self->verb_call( 'issue', 'list', 'confirm' );
    my $r = $self->verb_call( 'issue', 'list' );
    $self->match_or_die( $r->{out}, qr/#10\b[^\n]*\n\s*·\s+.*Jira.*v1\.2.*\n\s{8}Pipe/m, 'tracker names on · line between facts line and symptom' );
    return 1;
} ## end sub test_list_tracker_fact

sub test_list_cap_tokens
{
    my ($self) = @_;
    my $rows = join( "\n", map { _row($_) } 10 .. 34 );
    sandbox( $self, rows => $rows );
    my $r5 = $self->verb_call( 'issue', 'list', '5' );
    $self->true_or_die( $r5->{out} =~ /#14\b/ && $r5->{out} !~ /#15\b/, 'cap 5 works' );
    my $ra = $self->verb_call( 'issue', 'list', 'all' );
    $self->match_or_die( $ra->{out}, qr/#34\b/, 'all shows all' );
    my $bad = $self->verb_call( 'issue', 'list', '-5' );
    $self->true_or_die( $bad->{exit} != 0, '-n refused' );
    return 1;
}

# The work queue of the listing tests: #12 blocks two plans, #11 urgent, #10 then #13 normal, low empty.
my $QUEUE = "# Board\n\n## 🧱 Plan Blockers\n- [ ] #12 -> Third defect. (blocks P-3)\n- [ ] #12 -> Third defect. (blocks P-4)\n\n"
    . "## 📋 Queued\n### 🔺 Urgent\n- [ ] #11 -> Second defect. (queued 2026-09-05)\n### Normal\n- [ ] #13 -> Fourth defect. (queued 2026-09-06)\n"
    . "- [ ] #10 -> Pipe breaks. (queued 2026-09-07)\n### Low\n";

sub queue_sandbox
{
    my ($self) = @_;
    my $rows = join( "\n", _row( 10, '`Low`', '`CLI`', '2026-09-01', '`a.sh`', 'Pipe breaks.' ), _row(11), _row(12), _row(13) );
    return sandbox( $self, rows => $rows, roadmap => $QUEUE );
}

sub test_list_queue
{
    my ($self) = @_;
    queue_sandbox($self);
    my $r = $self->verb_call( 'issue', 'list', 'queue' );
    $self->eq_or_die( $r->{exit}, 0, 'exit', $r->{err} );
    my $out = $r->{out};
    $self->match_or_die( $out, qr/🧱 Plan Blockers\n  #12 .*\[blocks P-3\]\n.*\n  #12 .*\[blocks P-4\]\n/, 'a blocker once per plan it blocks, with its plan', $out );
    $self->match_or_die( $out, qr/🔺 Urgent\n  #11 .*\n.*\nNormal\n  #13 .*\n.*\n  #10 .*\n.*\nLow\n  \(none\)\n?\z/, 'the levels in order, lines in queue order, (none) for an empty level' );
    $self->true_or_die( index( $out, 'Plan Blockers' ) < index( $out, 'Urgent' ), 'blockers first' );
    return 1;
}

sub test_list_queue_json
{
    my ($self) = @_;
    queue_sandbox($self);
    my $r = $self->verb_call( 'issue', 'list', 'queue', 'json' );
    $self->eq_or_die( $r->{exit}, 0, 'exit', $r->{err} );
    my ( undef, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->eq_or_die( $doc->{command}, 'issue list', 'the command' );
    $self->eq_or_die( join( ',', map {"$_->{plan}:$_->{issue}{id}"} @{ $doc->{blockers} } ), 'P-3:#12,P-4:#12', 'blockers with their plan' );
    $self->eq_or_die( join( ';', map { $_->{level} . '=' . join( ',', map { $_->{id} } @{ $_->{issues} } ) } @{ $doc->{levels} } ),
        'urgent=#11;normal=#13,#10;low=', 'levels in order, issues in queue order' );
    my ( undef, $list ) = AAPP::JSON::decode( $self->verb_call( 'issue', 'list', 'json' )->{out} );
    my ($ten) = grep { $_->{id} eq '#10' } @{ $list->{issues} };
    $self->true_or_die( AAPP::JSON::same_data( $doc->{levels}[1]{issues}[1], $ten ), 'the issue object of issue list json' );
    return 1;
}

sub test_list_queue_with_cap_refused
{
    my ($self) = @_;
    queue_sandbox($self);
    for my $cap ( '5', 'all' ) {
        my $r = $self->verb_call( 'issue', 'list', 'queue', $cap );
        $self->eq_or_die( $r->{exit}, 1, "queue with $cap refused" );
        $self->match_or_die( $r->{err} . $r->{out}, qr/one of <n>, all or queue/, 'the three named' );
    }
    return 1;
}

sub test_done_closes_target_issue
{
    my ($self) = @_;
    sandbox($self);
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    my $pf = seed_plan( $self, 'P1-fix.md', 'P-1', issue => '#10', commits => "`$sha`" );
    my $r  = $self->verb_call( { config => { 'aapp.commitMode' => 'microcommits' } }, 'plan', 'done', 'P-1' );
    $self->eq_or_die( $r->{exit}, 0, 'done closes target issue: ' . $r->{err} );
    $self->true_or_die( !has_row(10) && has_archived(10), '#10 archived by done' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), qr/^\| #10 \| `Low` \| `CLI` \| 2026-09-01 \| `a\.sh` \| Pipe `a\\\|b` breaks\. \|/m, 'with its location and symptom' );
    return 1;
}

sub test_done_refuses_dangling_target_issue
{
    my ($self) = @_;
    sandbox($self);
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    seed_plan( $self, 'P1-bad.md', 'P-1', issue => '#999', commits => "`$sha`" );
    my $r = $self->verb_call( { config => { 'aapp.commitMode' => 'microcommits' } }, 'plan', 'done', 'P-1' );
    $self->true_or_die( $r->{exit} != 0, 'dangling target issue refuses done' );
    return 1;
}

sub test_new_project_first_issue_is_1
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    AAPP::Tests::write_text( 'a.sh', "1\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'] ) );
    $self->git_or_die( 'cm', AAPP::Git::Index::commit( 'init', { hooks => 0 } ) );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CORE', 'file', 'a.sh', 'First ever' );
    $self->eq_or_die( $r->{exit}, 0, 'first log succeeds: ' . $r->{err} );
    $self->true_or_die( has_row(1), 'first issue is #1' );
    return 1;
}

sub test_clone_first_allocate_continues_ledgers
{
    my ($self) = @_;
    sandbox($self);
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_unset('aapp.issueId') );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'After clone' );
    $self->eq_or_die( $r->{exit}, 0, 'continues from ledgers: ' . $r->{err} );
    $self->true_or_die( has_row(13), 'numbered #13 after #12' );
    return 1;
}

sub test_no_ledgers_without_provider_refuses
{
    my ($self) = @_;
    sandbox($self);
    unlink '.plans/ISSUES.md', '.plans/done/000-issues-archive.md';
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_unset('aapp.issueId') );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'No ledgers' );
    $self->true_or_die( $r->{exit} != 0, 'refuses when no ledgers and no provider' );
    return 1;
}

sub test_no_ledgers_with_provider_allocates
{
    my ($self) = @_;
    sandbox($self);
    AAPP::Tests::write_text( '.plans/ISSUES.md', "# Issues\n\n$HDR\n$SEP\n" );
    unlink '.plans/done/000-issues-archive.md';
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'test: empty ledgers', '--no-verify', '--', 'ISSUES.md', 'done/000-issues-archive.md' );
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_unset('aapp.issueId') );
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\necho '{"status":"ok","id":"#88"}'\n} );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'With provider' );
    $self->eq_or_die( $r->{exit}, 0, 'provider allocates without ledgers: ' . $r->{err} );
    $self->true_or_die( has_row(88), 'row #88 written' );
    return 1;
}

# ------------------------------------------------------------------------------
# Hotfixes & Stashes (P-52, P-146)
# ------------------------------------------------------------------------------

sub test_hotfix_refusals
{
    my ($self) = @_;
    sandbox($self);
    my $no_plan = $self->verb_call( 'issue', 'hotfix', 'file', 'b.sh', 'No active plan' );
    $self->true_or_die( $no_plan->{exit} != 0, 'no bound plan refused' );
    $self->eq_or_die( cfg_get('aapp.issueId'), '13', 'no ID spent' );

    my $fx = $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( $fx->{exit}, 0, 'fix #10 opens: ' . $fx->{err} );
    my $mini = $self->in_dir( '.workspace/fix-10', sub { return $self->verb_call( 'issue', 'hotfix', 'file', 'b.sh', 'From mini plan' ); } );
    $self->true_or_die( $mini->{exit} != 0, 'hotfix from bound mini plan refused' );
    $self->eq_or_die( cfg_get('aapp.issueId'), '13', 'no ID spent when mini plan bound' );
    return 1;
}

sub test_hotfix_logs_queues_records_and_blocks
{
    my ($self) = @_;
    sandbox($self);
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    my $r = $self->verb_call( 'issue', 'hotfix', 'file', 'b.sh', 'Urgent blocker' );
    $self->eq_or_die( $r->{exit}, 0, 'hotfix succeeds: ' . $r->{err} );
    $self->true_or_die( has_row(13), 'row #13 logged' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/issues_road_map.md'), qr/## 🧱 Plan Blockers\n- \[ \] #13/, 'queued at top of Plan Blockers' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Status' ), $BLOCKED, 'plan marked BLOCKED' );
    $self->true_or_die( defined AAPP::Tests::plan_value( $pf, 'Emergency Hotfixes' ), 'Emergency Hotfixes recorded' );
    return 1;
}

sub test_hotfix_text_last
{
    my ($self) = @_;
    sandbox($self);
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    my $before = AAPP::Tests::read_text('.plans/ISSUES.md');
    my $late   = $self->verb_call( 'issue', 'hotfix', 'Text first', 'file', 'b.sh' );
    $self->true_or_die( $late->{exit} != 0, 'the text before a keyword is refused' );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), $before, 'nothing written' );
    my $r = $self->verb_call( 'issue', 'hotfix', 'note', 'The detail', 'plan', 'file', 'b.sh', 'Blocker text last' );
    $self->eq_or_die( $r->{exit}, 0, '`plan`, files and note before the text: ' . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/\| #13 \|[^\n]*`b\.sh` \| Blocker text last \|/, 'the row holds the file and the text' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Status' ), $BLOCKED, 'the plan is blocked' );
    return 1;
}

sub test_fix_next_blocker_opens_mini_plan
{
    my ($self) = @_;
    sandbox($self);
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    $self->verb_call( 'issue', 'hotfix', 'file', 'b.sh', 'Blocker bug' );
    my $r = $self->verb_call( 'issue', 'fix', 'next-blocker' );
    $self->eq_or_die( $r->{exit}, 0, 'fix next-blocker succeeds: ' . $r->{err} );
    $self->true_or_die( -f '.plans/current/fix-13.md', 'mini plan fix-13.md opened' );
    $self->true_or_die( mini_targets( '.plans/current/fix-13.md', 'b.sh' ), 'carries Location files' );
    return 1;
}

sub test_fix_one_at_a_time
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my $r = $self->verb_call( 'issue', 'fix', '11' );
    $self->true_or_die( $r->{exit} != 0,                'second fix refused at once when issueFixWait=0' );
    $self->true_or_die( !-f '.plans/current/fix-11.md', 'second mini plan not written' );
    return 1;
}

sub test_close_archives_and_unblocks
{
    my ($self) = @_;
    sandbox($self);
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    $self->verb_call( 'issue', 'hotfix', 'file', 'b.sh', 'Blocker' );
    $self->verb_call( 'issue', 'fix', 'next-blocker' );
    my $wt = '.workspace/fix-13';
    AAPP::Tests::write_text( "$wt/b.sh", "b=2\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['b.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Fixed blocker.', 'fix: unblock (#13)' ); } );
    my $cl = $self->verb_call( 'issue', 'close', '13', 'summary', 'Blocker resolved.' );
    $self->eq_or_die( $cl->{exit}, 0, 'close succeeds: ' . $cl->{err} );
    $self->true_or_die( !-f '.plans/current/fix-13.md', 'mini plan deleted' );
    $self->true_or_die( has_archived(13),               'archived' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Status' ), '⚡ In Development','plan resumed' );
    return 1;
} ## end sub test_close_archives_and_unblocks

sub test_hotfix_over_limit_blocks_permanently
{
    my ($self) = @_;
    sandbox($self);
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    for my $n ( 1 .. 3 ) {
        my $r = $self->verb_call( 'issue', 'hotfix', 'file', 'b.sh', "Hotfix $n" );
        $self->eq_or_die( $r->{exit}, 0, "hotfix $n ok" );
    }
    my ( undef, undef, $perm ) = AAPP::Doc::Head::blocked_on_parse( AAPP::Tests::plan_value( $pf, 'Blocked On' ) // '' );
    $self->match_or_die( $perm // '', qr/hotfix limit reached/i, '3rd hotfix marks block permanent' );
    return 1;
}

sub test_fix_abort_keeps_hotfix_queued
{
    my ($self) = @_;
    sandbox($self);
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    $self->verb_call( 'issue', 'hotfix', 'file', 'b.sh', 'Keep queued' );
    $self->verb_call( 'issue', 'fix', 'next-blocker' );
    my $r = $self->verb_call( 'issue', 'abort', '13' );
    $self->eq_or_die( $r->{exit}, 0, 'fix abort succeeds: ' . $r->{err} );
    $self->true_or_die( !-f '.plans/current/fix-13.md', 'mini plan dropped' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/issues_road_map.md'), qr/#13/, 'hotfix stays queued' );
    return 1;
}

sub test_permanent_block_survives_close
{
    my ($self) = @_;
    sandbox($self);
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    for my $n ( 1 .. 3 ) { $self->verb_call( 'issue', 'hotfix', 'file', 'b.sh', "HF $n" ); }
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    $self->verb_call( 'issue', 'close', '13', 'sha', $sha, 'summary', 'Fixed one.' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Status' ), $BLOCKED,'permanent block stays BLOCKED' );
    return 1;
}

sub test_stale_lock_taken_over
{
    my ($self) = @_;
    sandbox($self);
    my ( undef, $gd ) = AAPP::Git::git_dir();
    AAPP::Tests::write_text( "$gd/aapp_fix.lock", "pid=999999\nissue=#10\n" );
    my $r = $self->verb_call( 'issue', 'fix', '11' );
    $self->eq_or_die( $r->{exit}, 0, 'stale lock taken over: ' . $r->{err} );
    $self->true_or_die( -f '.plans/current/fix-11.md', 'fix-11 opened' );
    return 1;
}

sub test_concurrent_hotfixes_get_distinct_ids
{
    my ($self) = @_;
    sandbox($self);
    my $pf1 = seed_plan( $self, 'P1-a.md', 'P-1' );
    my $pf2 = seed_plan( $self, 'P2-b.md', 'P-2' );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt', AAPP::Git::Worktree::worktree_add( '.workspace/P2', 'plan/P2', { base => 'HEAD' } ) );
    bind_plan( $self, 'P-1' );
    bind_plan( $self, 'P-2', '.workspace/P2' );
    $self->verb_call( 'issue', 'hotfix', 'file', 'b.sh', 'First concurrent' );
    $self->in_dir( '.workspace/P2', sub { return $self->verb_call( 'issue', 'hotfix', 'file', 'c.sh', 'Second concurrent' ); } );
    $self->true_or_die( has_row(13) && has_row(14), 'distinct IDs #13 and #14' );
    return 1;
}

sub test_hotfix_plan_token_promotes
{
    my ($self) = @_;
    sandbox($self);
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    my $r = $self->verb_call( 'issue', 'hotfix', 'file', 'b.sh', 'plan', 'Promote me' );
    $self->eq_or_die( $r->{exit}, 0, 'hotfix plan promotes: ' . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/#13.*Planned/s, 'row marked Planned' );
    $self->true_or_die( AAPP::Tests::read_text('.plans/issues_road_map.md') !~ /#13\b/, 'not queued' );
    return 1;
}

sub test_provider_next_blocker_claims
{
    my ($self) = @_;
    sandbox($self);
    write_plugin( 'aapp-issue-tracker',
        qq{#!/bin/sh\ncat >/dev/null\nif [ "\$AAPP_PLUGIN_STEP" = issue.next-blocker ]; then echo '{"status":"ok","id":"#12"}'; else echo '{"status":"ok"}'; fi\n} );
    my $r = $self->verb_call( 'issue', 'fix', 'next-blocker' );
    $self->eq_or_die( $r->{exit}, 0, 'provider next-blocker claims #12: ' . $r->{err} );
    $self->true_or_die( -f '.plans/current/fix-12.md', 'opened #12 from provider' );
    return 1;
}

sub test_done_of_promoted_plan_unblocks
{
    my ($self) = @_;
    sandbox($self);
    my $pf1 = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    $self->verb_call( 'issue', 'hotfix', 'file', 'b.sh', 'plan', 'Promoted blocker' );
    my ($pf2) = glob('.plans/current/P2-*.md');
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    AAPP::Tests::plan_set( $pf2, Status => '⚡ In Development', Commits => "`$sha`" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( [ $pf2 =~ s{^\.plans/}{}r ], { dir => '.plans' } ) );
    $self->git_or_die( 'cm', AAPP::Git::Index::commit( 'plan: P-2 ready', { dir => '.plans', hooks => 0 } ) );
    AAPP::Tests::tasks_ticked('P-2');
    my $d = $self->verb_call( 'plan', 'done', 'P-2' );
    $self->eq_or_die( $d->{exit}, 0, 'done P-2 succeeds: ' . $d->{err} );
    $self->true_or_die( has_archived(13), '#13 archived' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pf1, 'Status' ), '⚡ In Development', 'blocked plan resumed' );
    return 1;
} ## end sub test_done_of_promoted_plan_unblocks

sub test_fix_adds_files_to_open_mini_plan
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my $r = $self->verb_call( 'issue', 'fix', '10', 'file', 'd.sh', 'reason', 'Need d.sh too' );
    $self->eq_or_die( $r->{exit}, 0, 'add file to open mini plan succeeds: ' . $r->{err} );
    $self->true_or_die( mini_targets( '.plans/current/fix-10.md', 'd.sh' ), 'd.sh added to mini plan' );
    return 1;
}

sub test_hotfix_own_file_stashes_only_its_files
{
    my ($self) = @_;
    sandbox($self);
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    AAPP::Tests::write_text( 'a.sh', "a=dirty\n" );
    AAPP::Tests::write_text( 'd.sh', "d=dirty\n" );
    my $r = $self->verb_call( 'issue', 'hotfix', 'file', 'a.sh', 'Own file hotfix' );
    $self->eq_or_die( $r->{exit}, 0, 'hotfix own file succeeds: ' . $r->{err} );
    my ( undef, $exists ) = AAPP::Git::Refs::ref_exists('refs/aapp/stash/hotfix-13');
    $self->true_or_die( $exists, 'stash ref refs/aapp/stash/hotfix-13 created' );
    $self->eq_or_die( AAPP::Tests::read_text('d.sh'), "d=dirty\n", 'other uncommitted work untouched' );
    return 1;
}

sub test_mini_plan_edits_file_listed_by_blocked_plan
{
    my ($self) = @_;
    sandbox($self);
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    $self->verb_call( 'issue', 'hotfix', 'file', 'a.sh', 'Own file' );
    $self->verb_call( 'issue', 'fix', 'next-blocker' );
    my $wt = '.workspace/fix-13';
    my $g  = $self->in_dir(
        $wt,
        sub
        {
            local $ENV{AAPP_HOOK_FILE} = 'a.sh';
            return $self->perl_call( {}, 'AAPP::Hooks::WriteGuard', 'run', 'a.sh' );
        }
    );
    $self->eq_or_die( $g->{exit}, 0, 'write guard allows blocked plan file under bound mini plan' );
    return 1;
} ## end sub test_mini_plan_edits_file_listed_by_blocked_plan

sub test_close_reapplies_stash_on_top_of_fix
{
    my ($self) = @_;
    sandbox($self);
    AAPP::Tests::write_text( 'a.sh', "line1\nline2\nline3\nline4\nline5\n" );
    $self->git_or_die( 'st0', AAPP::Git::Index::stage( ['a.sh'] ) );
    $self->git_or_die( 'cm0', AAPP::Git::Index::commit( 'base lines', { hooks => 0 } ) );
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    AAPP::Tests::write_text( 'a.sh', "line1\nline2\nline3\nline4\nline5\n# wip\n" );
    $self->verb_call( 'issue', 'hotfix', 'file', 'a.sh', 'Stash roundtrip' );
    $self->verb_call( 'issue', 'fix', 'next-blocker' );
    my $wt = '.workspace/fix-13';
    AAPP::Tests::write_text( "$wt/a.sh", "line1-fixed\nline2\nline3\nline4\nline5\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Fixed top.', 'fix: top (#13)' ); } );
    my $cl = $self->verb_call( 'issue', 'close', '13' );
    $self->eq_or_die( $cl->{exit}, 0, 'close reapplies stash: ' . $cl->{err} );
    my ( undef, $exists ) = AAPP::Git::Refs::ref_exists('refs/aapp/stash/hotfix-13');
    $self->true_or_die( !$exists, 'stash ref dropped' );
    return 1;
} ## end sub test_close_reapplies_stash_on_top_of_fix

# ------------------------------------------------------------------------------
# Fixes, Onecommit, Abort
# ------------------------------------------------------------------------------

sub test_fix_takes_location_paths_and_close_names_listing_plan
{
    my ($self) = @_;
    sandbox( $self, rows => _row( 10, '`Low`', '`CLI`', '2026-09-01', '`a.sh` and `b.sh`', 'Multi' ) );
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=2\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Fixed a.', 'fix: a (#10)' ); } );
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->eq_or_die( $cl->{exit}, 0, 'close succeeds' );
    $self->match_or_die( $cl->{out} . $cl->{err}, qr/P-1/, 'names active plan listing a.sh' );
    return 1;
}

sub test_close_names_implemented_listing_plan
{
    my ($self) = @_;
    sandbox( $self, rows => _row( 10, '`Low`', '`CLI`', '2026-09-01', '`a.sh`', 'Single' ) );
    seed_plan( $self, 'P1-demo.md', 'P-1', status => '🏁 Implemented' );
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=2\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Fixed a.', 'fix: a (#10)' ); } );
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->eq_or_die( $cl->{exit}, 0, 'close succeeds', $cl->{out} . $cl->{err} );
    $self->match_or_die( $cl->{out} . $cl->{err}, qr/P-1 also lists a\.sh/, 'names the implemented plan listing a.sh' );
    return 1;
}

sub test_fix_strips_line_suffix_and_close_stays_quiet
{
    my ($self) = @_;
    sandbox( $self, rows => _row( 10, '`Low`', '`CLI`', '2026-09-01', '`b.sh:10-20`', 'With line suffix' ) );
    $self->verb_call( 'issue', 'fix', '10' );
    $self->true_or_die( mini_targets( '.plans/current/fix-10.md', 'b.sh' ), ':lines stripped' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/b.sh", "b=2\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['b.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Fixed b.', 'fix: b (#10)' ); } );
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->eq_or_die( $cl->{exit}, 0, 'close quiet succeeds' );
    $self->true_or_die( $cl->{out} !~ /P-\d+/, 'no plan notice when none lists file' );
    return 1;
}

sub test_fix_always_opens_in_its_worktree
{
    my ($self) = @_;
    sandbox($self);
    my $r = $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'fix opens worktree: ' . $r->{err} );
    $self->true_or_die( -d '.workspace/fix-10', '.workspace/fix-10 created' );
    return 1;
}

sub test_main_checkout_left_alone
{
    my ($self) = @_;
    sandbox($self);
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=2\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Fixed wt.', 'fix: wt (#10)' ); } );
    $self->eq_or_die( AAPP::Tests::read_text('a.sh'), "a.sh=1\n", 'main checkout a.sh untouched' );
    my ( undef, $gd ) = AAPP::Git::git_dir();
    $self->match_or_die( AAPP::Tests::read_text("$gd/aapp_active_plan"), qr/P-1/, 'main checkout active plan untouched' );
    return 1;
} ## end sub test_main_checkout_left_alone

sub test_close_squashes_to_one_commit
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=2\n" );
    $self->git_or_die( 'st1', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt,
        sub { return $self->verb_call( { config => { 'aapp.commitMode' => 'microcommits' } }, 'commit', 'changelog', 'Full entry.', 'fix: part 1 (#10)' ); } );
    AAPP::Tests::write_text( "$wt/a.sh", "a=3\n" );
    $self->git_or_die( 'st2', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( { config => { 'aapp.commitMode' => 'microcommits' } }, 'commit', 'fix: part 2 (#10)' ); } );
    my ( undef, $before ) = AAPP::Git::Refs::rev('HEAD');
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->eq_or_die( $cl->{exit}, 0, 'close squashes: ' . $cl->{err} );
    my ( undef, $cnt ) = AAPP::Git::run_git( {}, 'rev-list', '--count', "$before..HEAD" );
    $self->eq_or_die( $cnt =~ s/\s+$//r, '1', 'landed as 1 squashed commit' );
    my ( undef, $msg ) = AAPP::Git::run_git( {}, 'log', '-1', '--format=%B', 'HEAD' );
    $self->match_or_die( $msg, qr/^fix:.*#10/m, 'squashed commit subject names #10' );
    $self->match_or_die( $msg, qr/part 1/m,     'squashed body preserves part 1' );
    $self->match_or_die( $msg, qr/part 2/m,     'squashed body preserves part 2' );
    return 1;
} ## end sub test_close_squashes_to_one_commit

sub test_single_commit_fix_keeps_its_sha
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=2\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'One.', 'fix: one (#10)' ); } );
    my ( undef, $fix_sha ) = AAPP::Git::Refs::rev( 'HEAD', { dir => $wt } );
    $self->verb_call( 'issue', 'close', '10' );
    my ( undef, $head_sha ) = AAPP::Git::Refs::rev('HEAD');
    $self->eq_or_die( $head_sha, $fix_sha, 'single commit keeps exact SHA' );
    return 1;
}

sub test_row_and_provider_name_the_commit
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-rc-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\ncat > "$ctl/env"\necho '{"status":"ok"}'\n} );
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=2\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Named.', 'fix: named (#10)' ); } );
    $self->verb_call( 'issue', 'close', '10' );
    my ( undef, $short ) = AAPP::Git::Refs::short('HEAD');
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), qr/\Q$short\E/, 'archive row names commit' );
    $self->match_or_die( AAPP::Tests::read_text("$ctl/env"),                          qr/\Q$short\E/, 'provider payload names commit' );
    return 1;
} ## end sub test_row_and_provider_name_the_commit

sub test_attribution_is_the_last_commit
{
    my ($self) = @_;
    sandbox($self);
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_set( 'aapp.aiAttribution', 'lax' ) );
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=2\n" );
    $self->git_or_die( 'st1', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    my $c1 = $self->in_dir(
        $wt,
        sub
        {
            return $self->verb_call(
                { config => { 'aapp.commitMode' => 'microcommits' } },
                'commit', 'changelog', 'Entry.', 'agent', 'FirstBot', 'vendor', 'FirstVendor', 'model', 'm1', 'fix: p1 (#10)'
            );
        }
    );
    $self->eq_or_die( $c1->{exit}, 0, 'first commit succeeds: ' . $c1->{err} );
    AAPP::Tests::write_text( "$wt/a.sh", "a=3\n" );
    $self->git_or_die( 'st2', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir(
        $wt,
        sub
        {
            return $self->verb_call(
                { config => { 'aapp.commitMode' => 'microcommits' } },
                'commit', 'agent', 'Antigravity', 'vendor', 'Google', 'model', 'test-model', 'fix: p2 (#10)'
            );
        }
    );
    $self->verb_call( 'issue', 'close', '10' );
    my ( undef, $msg ) = AAPP::Git::run_git( {}, 'log', '-1', '--format=%B', 'HEAD' );
    $self->match_or_die( $msg, qr/AI-Agent: Antigravity/, 'carries last commit trailers' );
    $self->true_or_die( $msg !~ /FirstBot/, 'does not carry first commit agent' );
    my @agents = ( $msg =~ /^AI-Agent:/mg );
    $self->eq_or_die( scalar(@agents), 1, 'exactly one AI-Agent trailer' );
    return 1;
} ## end sub test_attribution_is_the_last_commit

sub test_fix_does_not_wait_for_dirty_files
{
    my ($self) = @_;
    sandbox($self);
    AAPP::Tests::write_text( 'a.sh', "a=dirty\n" );
    my $r = $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'fix opens immediately with dirty main checkout' );
    return 1;
}

sub test_close_refuses_over_uncommitted_work
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=2\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Entry.', 'fix: c (#10)' ); } );
    AAPP::Tests::write_text( 'a.sh', "a=dirty\n" );
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->true_or_die( $cl->{exit} != 0, 'close refuses over dirty files in main checkout' );
    $self->match_or_die( $cl->{out} . $cl->{err}, qr/a\.sh/, 'names dirty file' );
    return 1;
}

sub test_hotfix_stash_reapplied { return test_close_reapplies_stash_on_top_of_fix(@_); }

sub test_fix_refused_inside_plan_worktree
{
    my ($self) = @_;
    sandbox($self);
    seed_plan( $self, 'P1-demo.md', 'P-1', fields => [ Worktree => '.workspace/P1 (plan/P1)' ] );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt', AAPP::Git::Worktree::worktree_add( '.workspace/P1', 'plan/P1', { base => 'HEAD' } ) );
    my $r = $self->in_dir( '.workspace/P1', sub { return $self->verb_call( 'issue', 'fix', '10' ); } );
    $self->true_or_die( $r->{exit} != 0, 'fix inside plan worktree refused' );
    return 1;
}

sub test_fix_start_failure_removes_worktree
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'team/a', 'HEAD' );
    chmod 0444, '.plans/ISSUES.md' or die "chmod ISSUES.md: $!";
    my $r = $self->verb_call( 'issue', 'fix', '10', 'branch', 'team/a' );
    chmod 0644, '.plans/ISSUES.md';
    $self->true_or_die( $r->{exit} != 0,                'fix start fails when row update fails' );
    $self->true_or_die( !-d '.workspace/fix-10',        'no leftover worktree after start failure' );
    $self->true_or_die( !-f '.plans/current/fix-10.md', 'no leftover mini plan after start failure' );
    return 1;
}

sub test_fix_group_opens_worktree_and_close_integrates
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'feature/g1', 'HEAD' );
    my ( undef, $g0 ) = AAPP::Git::Refs::rev('feature/g1');
    seed_plan( $self, 'P1-group.md', 'P-1', is_group => 1, fields => [ 'Feature Branch' => 'feature/g1', Members => 'none' ] );
    my $r = $self->verb_call( 'issue', 'fix', '10', 'group', 'P-1' );
    $self->eq_or_die( $r->{exit}, 0, 'group fix opens: ' . $r->{err} );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=grp\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Grp.', 'fix: grp (#10)' ); } );
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->eq_or_die( $cl->{exit}, 0, 'group close succeeds: ' . $cl->{err} );
    my ( undef, $g1 ) = AAPP::Git::Refs::rev('feature/g1');
    $self->true_or_die( $g1 ne $g0, 'feature/g1 advanced on group close' );
    my ( undef, $blob ) = AAPP::Git::run_git( {}, 'show', 'feature/g1:a.sh' );
    $self->match_or_die( $blob, qr/a=grp/, 'fix landed in feature/g1' );
    $self->true_or_die( !-d $wt && has_archived(10), 'worktree gone and archived' );
    return 1;
} ## end sub test_fix_group_opens_worktree_and_close_integrates

# Usage     : my $file = parent_group($self [, status => $status, members => $members])
# Purpose   : Group P-1 under 'Landing: parent' on main (Feature Branch none), in development unless told.
# Returns   : The group plan's path.
sub parent_group
{
    my ( $self, %opt ) = @_;
    return seed_plan(
        $self, 'P1-grp.md', 'P-1',
        is_group => 1,
        base     => 'main',
        ( defined $opt{status} ? ( status => $opt{status} ) : () ),
        fields => [ 'Feature Branch' => 'none', Landing => 'parent', Members => $opt{members} // 'none' ]
    );
}

# Usage     : fix_commit($self, $n, $text)
# Purpose   : Writes a.sh in fix-<n>'s worktree and commits it there.
# Returns   : 1
sub fix_commit
{
    my ( $self, $n, $text ) = @_;
    my $wt = ".workspace/fix-$n";
    AAPP::Tests::write_text( "$wt/a.sh", "a=$text\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Fix.', "fix: $text (#$n)" ); } );
    return 1;
}

sub test_fix_group_parent_cuts_from_parent
{
    my ($self) = @_;
    sandbox($self);
    parent_group($self);
    my $r = $self->verb_call( 'issue', 'fix', '10', 'group', 'P-1' );
    $self->eq_or_die( $r->{exit}, 0, 'a parent group fix opens', $r->{out} . $r->{err} );
    $self->match_or_die( AAPP::Tests::plan_value( '.plans/current/fix-10.md', 'Base' ), qr/\(main\)$/, 'cut from the parent' );
    $self->eq_or_die( AAPP::Tests::plan_value( '.plans/current/fix-10.md', 'Group' ), 'P-1', "the mini plan's Group names the group" );
    return 1;
}

sub test_fix_group_parent_close_lands_on_parent
{
    my ($self) = @_;
    sandbox($self);
    parent_group($self);
    $self->verb_call( 'issue', 'fix', '10', 'group', 'P-1' );
    fix_commit( $self, 10, 'parent' );
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->eq_or_die( $cl->{exit}, 0, 'close succeeds', $cl->{out} . $cl->{err} );
    my ( undef, $blob ) = AAPP::Git::run_git( {}, 'show', 'main:a.sh' );
    $self->match_or_die( $blob, qr/a=parent/, 'the fix landed on the parent' );
    my ( undef, $refs ) = AAPP::Git::run_git( {}, 'for-each-ref', '--format=%(refname:short)', 'refs/heads/feature/' );
    $self->eq_or_die( $refs, '', 'no feature branch involved' );
    return 1;
}

sub test_fix_group_parent_refuses_not_in_development
{
    my ($self) = @_;
    sandbox($self);
    parent_group( $self, status => '🔷 Frozen' );
    my $r = $self->verb_call( 'issue', 'fix', '10', 'group', 'P-1' );
    $self->true_or_die( $r->{exit} != 0, 'a group not in development is refused' );
    $self->true_or_die( ( $r->{out} . $r->{err} ) !~ /feature branch/, 'the message names no feature branch', $r->{out} . $r->{err} );
    $self->true_or_die( !-d '.workspace/fix-10', 'no worktree' );
    return 1;
}

sub test_fix_without_group_not_owned_by_parent_group
{
    my ($self) = @_;
    sandbox($self);
    parent_group($self);
    my $r = $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'a plain fix opens', $r->{err} );
    $self->true_or_die( !defined AAPP::Tests::plan_value( '.plans/current/fix-10.md', 'Group' ), 'no Group field while a parent group is in development' );
    return 1;
}

sub test_fix_hint_skips_parent_group
{
    my ($self) = @_;
    sandbox($self);
    parent_group( $self, members => 'P-2' );
    seed_plan( $self, 'P2-mem.md', 'P-2', status => '🔷 Frozen', base => 'main', fields => [ Group => 'P-1' ], files => ['a.sh'] );
    my $r = $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'fix opens' );
    $self->true_or_die( ( $r->{out} . $r->{err} ) !~ /group P-1/, 'no group hint for a parent group', $r->{out} . $r->{err} );
    return 1;
}

sub test_parent_member_blocker_as_lone_plan
{
    my ($self) = @_;
    sandbox($self);
    parent_group( $self, members => 'P-2' );
    my $pm = seed_plan( $self, 'P2-mem.md', 'P-2', base => 'main', status => '🟥 BLOCKED', blocked => '#10 (was ⚡ In Development)', fields => [ Group => 'P-1' ] );
    $self->verb_call( 'issue', 'fix', '10' );
    fix_commit( $self, 10, 'lone' );
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->eq_or_die( $cl->{exit}, 0, 'close succeeds', $cl->{out} . $cl->{err} );
    $self->eq_or_die( AAPP::Tests::plan_value( $pm, 'Status' ), '⚡ In Development', 'the member unblocked as a lone plan on its parent' );
    return 1;
}

sub test_close_merges_nothing_for_parent_group
{
    my ($self) = @_;
    sandbox($self);
    parent_group( $self, members => 'P-2' );
    seed_plan( $self, 'P2-mem.md', 'P-2', base => 'main', status => '🟥 BLOCKED', blocked => '#10 (was ⚡ In Development)', fields => [ Group => 'P-1' ] );
    $self->verb_call( 'issue', 'fix', '10' );
    fix_commit( $self, 10, 'nomerge' );
    $self->eq_or_die( $self->verb_call( 'issue', 'close', '10' )->{exit}, 0, 'close succeeds' );
    my ( undef, $merges ) = AAPP::Git::run_git( {}, 'rev-list', '--merges', '--all' );
    $self->eq_or_die( $merges, '', 'no merge commit anywhere' );
    return 1;
}

sub test_done_merges_nothing_for_parent_group
{
    my ($self) = @_;
    sandbox($self);
    parent_group( $self, members => 'P-2' );
    my $pm = seed_plan( $self, 'P2-mem.md', 'P-2', base => 'main', status => '🟥 BLOCKED', blocked => '#10 (was ⚡ In Development)', fields => [ Group => 'P-1' ] );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P3', AAPP::Git::Worktree::worktree_add( '.workspace/P3', 'plan/P3', { base => 'main' } ) );
    seed_plan( $self, 'P3-fix.md', 'P-3', base => 'main', issue => '#10', files => ['a.sh'], fields => [ Worktree => '.workspace/P3 (plan/P3)' ] );
    my ( undef, $p3_buf ) = AAPP::Git::git_path( 'aapp_active_plan', { dir => '.workspace/P3' } );
    AAPP::Tests::write_text( $p3_buf,                      "P-3\n" );
    AAPP::Tests::write_text( '.workspace/P3/a.sh',         "a=done-parent\n" );
    AAPP::Tests::write_text( '.workspace/P3/CHANGELOG.md', "# Changelog\n\n## [Unreleased]\n\n### Fixed\n- Done parent.\n" );
    $self->git_or_die( 'st P3', AAPP::Git::Index::stage( [ 'a.sh', 'CHANGELOG.md' ], { dir => '.workspace/P3' } ) );
    $self->in_dir( '.workspace/P3', sub { return $self->verb_call( 'commit', 'fix: done parent (#10)' ); } );
    my $r = $self->verb_call( 'plan', 'done', 'P-3', 'squash' );
    $self->eq_or_die( $r->{exit}, 0, 'done closes #10', $r->{out} . $r->{err} );
    my ( undef, $merges ) = AAPP::Git::run_git( {}, 'rev-list', '--merges', '--all' );
    $self->eq_or_die( $merges, '', 'no merge commit anywhere' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pm, 'Status' ), '⚡ In Development', 'the member unblocked' );
    return 1;
}

sub test_parent_group_done_moves_no_issues
{
    my ($self) = @_;
    sandbox($self);
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_set( 'aapp.commitMode', 'microcommits' ) );
    $self->ok_cmd( 'git', 'branch', 'team/x', 'HEAD' );
    $self->verb_call( 'issue', 'branch', '10', 'team/x' );
    parent_group($self);
    my $r = $self->verb_call( 'group', 'done', 'P-1' );
    $self->eq_or_die( $r->{exit}, 0, 'a parent group done succeeds', $r->{out} . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/team\/x/, 'the issue keeps its branch' );
    return 1;
}

sub test_fix_opens_with_empty_changelog
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( AAPP::Tests::plan_value( '.plans/current/fix-10.md', 'Changelog' ), 'Fixed:', 'empty Changelog on open' );
    return 1;
}

sub test_close_refuses_without_fix_entry
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->true_or_die( $cl->{exit} != 0,                 'close refused without fix entry' );
    $self->true_or_die( !has_archived(10) && has_row(10), 'nothing archived when close refused' );
    return 1;
}

sub test_close_resolution_is_changelog_entry
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=2\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Pipe fixed cleanly.', 'fix: res (#10)' ); } );
    $self->verb_call( 'issue', 'close', '10' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), qr/Pipe fixed cleanly\./, 'resolution uses changelog entry' );
    return 1;
}

sub test_abort_withdraws_row
{
    my ($self) = @_;
    sandbox($self);
    my $r = $self->verb_call( 'issue', 'abort', '10', 'reason', 'Not a bug.' );
    $self->eq_or_die( $r->{exit}, 0, 'abort succeeds: ' . $r->{err} );
    $self->true_or_die( !has_row(10) && has_archived(10), 'moved to archive' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), qr/\| #10 \|.*`aborted`/, 'archived as aborted' );
    return 1;
}

sub test_abort_refuses_archived_or_unknown
{
    my ($self) = @_;
    sandbox($self);
    $self->true_or_die( $self->verb_call( 'issue', 'abort', '5',   'reason', 'x' )->{exit} != 0, 'archived refused' );
    $self->true_or_die( $self->verb_call( 'issue', 'abort', '999', 'reason', 'x' )->{exit} != 0, 'unknown refused' );
    return 1;
}

sub test_abort_takes_promoted_plan
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'plan', 'draft', 'promoted-10', 'issue', '10' );
    my $r = $self->verb_call( 'issue', 'abort', '10', 'reason', 'Dropped.' );
    $self->eq_or_die( $r->{exit}, 0, 'abort takes promoted plan: ' . $r->{err} );
    $self->true_or_die( !glob('.plans/current/P*-promoted-10.md') && glob('.plans/aborted/P*-promoted-10.md'), 'plan moved to aborted/' );
    return 1;
}

sub test_abort_rerun_finishes
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'plan', 'draft', 'promoted-10', 'issue',  '10' );
    $self->verb_call( 'plan', 'abort', 'P-1',         'reason', 'Plan dropped' );
    my $r = $self->verb_call( 'issue', 'abort', '10', 'reason', 'Withdraw row too.' );
    $self->eq_or_die( $r->{exit}, 0, 'rerun abort finishes row: ' . $r->{err} );
    $self->true_or_die( has_archived(10), 'row archived' );
    return 1;
}

sub test_fix_abort_keeps_issue
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my $r = $self->verb_call( 'issue', 'abort', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'fix abort succeeds' );
    $self->true_or_die( has_row(10) && !-f '.plans/current/fix-10.md', 'issue kept, mini plan gone' );
    return 1;
}

sub test_abort_drops_mini_plan
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my $r = $self->verb_call( 'issue', 'abort', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'the first abort drops the mini plan: ' . $r->{err} );
    $self->true_or_die( !-f '.plans/current/fix-10.md' && has_row(10), 'mini plan removed, the issue kept' );
    my $again = $self->verb_call( 'issue', 'abort', '10', 'reason', 'Drop all.' );
    $self->eq_or_die( $again->{exit}, 0, 'a second abort withdraws it: ' . $again->{err} );
    $self->true_or_die( !has_row(10), 'the issue is withdrawn' );
    return 1;
}

sub test_abort_ends_open_fix
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my $r = $self->verb_call( 'issue', 'abort', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'abort ends the open fix: ' . $r->{err} );
    $self->true_or_die( !-f '.plans/current/fix-10.md' && !-d '.workspace/fix-10', 'mini plan and worktree gone' );
    $self->true_or_die( has_row(10) && AAPP::Tests::read_text('.plans/issues_road_map.md') =~ /#10 /, 'the issue stays queued' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/second 'aapp issue abort 10'/, 'the message names the second abort' );
    return 1;
}

sub test_abort_withdraws_without_fix
{
    my ($self) = @_;
    sandbox($self);
    my $r = $self->verb_call( 'issue', 'abort', '10', 'reason', 'Not a bug' );
    $self->eq_or_die( $r->{exit}, 0, 'abort withdraws an issue with no open fix: ' . $r->{err} );
    $self->true_or_die( !has_row(10), 'the row left ISSUES.md' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), qr/#10 .*Aborted: Not a bug/, 'archived with its reason' );
    return 1;
}

sub test_abort_open_fix_takes_force_only
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=fixed\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'A.', 'fix: a (#10)' ); } );
    foreach my $words ( [ 'reason', 'Drop it' ], ['keep-branch'], ['force-cleanup'], ['confirm'] ) {
        my $r = $self->verb_call( 'issue', 'abort', '10', @{$words} );
        $self->true_or_die( $r->{exit} != 0, "'$words->[0]' is refused while a fix is open" );
        $self->match_or_die( $r->{err}, qr/open fix: end it first/, 'naming the fix to end first' );
        $self->true_or_die( -f '.plans/current/fix-10.md' && has_row(10), 'nothing changed' );
    }
    my $plain = $self->verb_call( 'issue', 'abort', '10' );
    $self->true_or_die( $plain->{exit} != 0 && -f '.plans/current/fix-10.md', 'a fix with recorded commits needs force' );
    my $forced = $self->verb_call( 'issue', 'abort', '10', 'force' );
    $self->eq_or_die( $forced->{exit}, 0, 'force drops it: ' . $forced->{err} );
    $self->true_or_die( !-f '.plans/current/fix-10.md' && has_row(10), 'the fix went, the issue stays' );
    return 1;
}

sub test_abort_refuses_mini_plan_with_commits
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=2\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'C.', 'fix: c (#10)' ); } );
    my $r = $self->verb_call( 'issue', 'abort', '10', 'reason', 'Try abort.' );
    $self->true_or_die( $r->{exit} != 0, 'refused with commits' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/issue close/, 'points to issue close' );
    return 1;
}

sub test_abort_unblocks_plans
{
    my ($self) = @_;
    sandbox($self);
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1', status => '🟥 BLOCKED', blocked => '#10 (was ⚡ In Development)' );
    my $r  = $self->verb_call( 'issue', 'abort', '10', 'reason', 'Won\'t fix.' );
    $self->eq_or_die( $r->{exit}, 0, 'abort unblocks plan' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Status' ), '⚡ In Development','plan resumed' );
    $self->true_or_die( !defined AAPP::Tests::plan_value( $pf, 'Blocked On' ),            'Blocked On removed' );
    $self->true_or_die( !has_row(10) && has_archived(10),                               '#10 archived and removed from ISSUES.md' );
    $self->true_or_die( AAPP::Tests::read_text('.plans/issues_road_map.md') !~ /#10\b/, '#10 removed from issues_road_map.md' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/unblocked/i, 'stdout notes plan unblocked' );
    return 1;
} ## end sub test_abort_unblocks_plans

sub test_abort_plan_refusal_changes_nothing
{
    my ($self) = @_;
    sandbox( $self, plan_wt => 'on' );
    $self->verb_call( 'plan', 'draft', 'dirty-plan', 'issue', '10' );
    my ($pf) = glob('.plans/current/P*-dirty-plan.md');
    my ($p)  = ( $pf =~ m{/(P\d+)-} );
    AAPP::Tests::plan_set( $pf, Status => '⚡ In Development', Worktree => ".workspace/$p (plan/$p)" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( [ $pf =~ s{^\.plans/}{}r ], { dir => '.plans' } ) );
    $self->git_or_die( 'cm', AAPP::Git::Index::commit( 'plan: bind wt', { dir => '.plans', hooks => 0 } ) );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt', AAPP::Git::Worktree::worktree_add( ".workspace/$p", "plan/$p", { base => 'HEAD' } ) );
    AAPP::Tests::write_text( ".workspace/$p/untracked.txt", "dirty\n" );
    my ( undef, $head0 ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $bad = $self->verb_call( 'issue', 'abort', '10', 'reason', 'Dirty.' );
    $self->true_or_die( $bad->{exit} != 0 && has_row(10), 'dirty worktree refuses abort' );
    $self->match_or_die( $bad->{out} . $bad->{err}, qr/untracked\.txt/, 'refusal names dirty file' );
    my ( undef, $head1 ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $head1, $head0, '.plans HEAD unchanged on refusal' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/^\| #10 \|.*Planned/m, '#10 still Planned' );
    $self->true_or_die( -d ".workspace/$p", 'worktree preserved on refusal' );
    my $ok = $self->verb_call( 'issue', 'abort', '10', 'reason', 'Force.', 'force' );
    $self->eq_or_die( $ok->{exit}, 0, 'force proceeds' );
    return 1;
} ## end sub test_abort_plan_refusal_changes_nothing

sub test_abort_group_plan_needs_confirm
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'plan', 'draft', 'grp', 'issue', '10' );
    my ($pf)  = glob('.plans/current/P*-grp.md');
    my $pid = AAPP::Tests::plan_value( $pf, 'Plan ID' );
    AAPP::Tests::plan_change( $pf, sub { AAPP::Doc::replace( $_[0]->{blocks}[0], undef, 0, 1, "# Group Plan $pid: Grp\n" ); return 1; } );
    AAPP::Tests::plan_set( $pf, Status => '⚡ In Development', 'Feature Branch' => 'feature/g1', Members => 'none' );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( [ $pf =~ s{^\.plans/}{}r ], { dir => '.plans' } ) );
    $self->git_or_die( 'cm', AAPP::Git::Index::commit( 'plan: group', { dir => '.plans', hooks => 0 } ) );
    my $bad = $self->verb_call( 'issue', 'abort', '10', 'reason', 'Need confirm.' );
    $self->true_or_die( $bad->{exit} != 0, 'group plan abort needs confirm' );
    $self->match_or_die( $bad->{out} . $bad->{err}, qr/confirm/i, 'refusal names confirm' );
    my $ok = $self->verb_call( 'issue', 'abort', '10', 'reason', 'Confirmed.', 'confirm' );
    $self->eq_or_die( $ok->{exit}, 0, 'confirm proceeds' );
    return 1;
} ## end sub test_abort_group_plan_needs_confirm

sub test_fix_hints_group_for_group_files
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'feature/g1', 'HEAD' );
    seed_plan( $self, 'P1-grp.md', 'P-1', is_group => 1, fields => [ 'Feature Branch' => 'feature/g1', Members => 'none' ] );
    seed_plan( $self, 'P1-grp.md', 'P-1', is_group => 1, fields => [ 'Feature Branch' => 'feature/g1', Members => 'P-2' ] );
    seed_plan( $self, 'P2-mem.md', 'P-2', status   => '🔷 Frozen', base => 'feature/g1', fields => [ Group => 'P-1' ], files => ['a.sh'] );
    my $r = $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'fix still opens' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/P-1|group/i, 'prints group hint for group file' );
    return 1;
}

# ------------------------------------------------------------------------------
# Key IDs (P-79)
# ------------------------------------------------------------------------------

sub test_fix_and_close_with_key_id
{
    my ($self) = @_;
    sandbox(
        $self,
        rows    => _row( 'PROJ-101', '`Low`', '`CLI`', '2026-09-01', '`a.sh`', 'Key ID bug' ),
        roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n- [ ] #PROJ-101 -> Key ID bug.\n### Low\n",
    );
    my $fx = $self->verb_call( 'issue', 'fix', 'proj-101' );
    $self->eq_or_die( $fx->{exit}, 0, 'fix proj-101 opens: ' . $fx->{err} );
    $self->true_or_die( -f '.plans/current/fix-PROJ-101.md', 'fix-PROJ-101.md created' );
    my $wt = '.workspace/fix-PROJ-101';
    AAPP::Tests::write_text( "$wt/a.sh", "a=key\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Fixed key.', 'fix: key (#PROJ-101)' ); } );
    my $cl = $self->verb_call( 'issue', 'close', 'PROJ-101' );
    $self->eq_or_die( $cl->{exit}, 0, 'close PROJ-101 succeeds: ' . $cl->{err} );
    $self->true_or_die( has_archived('PROJ-101'), 'archived #PROJ-101' );
    return 1;
} ## end sub test_fix_and_close_with_key_id

sub test_write_guard_binds_key_id_fix
{
    my ($self) = @_;
    sandbox(
        $self,
        rows    => _row( 'PROJ-101', '`Low`', '`CLI`', '2026-09-01', '`a.sh`', 'Key ID guard' ),
        roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n- [ ] #PROJ-101 -> Key ID guard.\n### Low\n",
    );
    $self->verb_call( 'issue', 'fix', 'PROJ-101' );
    my $wt  = '.workspace/fix-PROJ-101';
    my $ok  = $self->in_dir( $wt, sub { return $self->perl_call( {}, 'AAPP::Hooks::WriteGuard', 'run', 'AAPP::Hooks::WriteGuard', 'a.sh' ); } );
    my $bad = $self->in_dir( $wt, sub { return $self->perl_call( {}, 'AAPP::Hooks::WriteGuard', 'run', 'AAPP::Hooks::WriteGuard', 'b.sh' ); } );
    $self->eq_or_die( $ok->{exit},  0, 'allows a.sh' );
    $self->eq_or_die( $bad->{exit}, 2, 'refuses b.sh' );
    return 1;
} ## end sub test_write_guard_binds_key_id_fix

sub test_key_id_blocks_and_unblocks_plan
{
    my ($self) = @_;
    sandbox( $self, rows => _row( 'PROJ-102', '`Low`', '`CLI`', '2026-09-01', '`a.sh`', 'Key blocker' ) );
    my $pf = seed_plan( $self, 'P1-demo.md', 'P-1' );
    $self->verb_call( 'plan', 'block', 'P-1', 'PROJ-102' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Status' ), $BLOCKED,'plan blocked by PROJ-102' );
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    $self->verb_call( 'issue', 'close', 'PROJ-102', 'sha', $sha, 'summary', 'Done.' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Status' ), '⚡ In Development','plan unblocked' );
    return 1;
}

sub test_draft_promotes_key_id
{
    my ($self) = @_;
    sandbox( $self, rows => _row( 'PROJ-103', '`Low`', '`CLI`', '2026-09-01', '`a.sh`', 'Key promote' ) );
    my $d = $self->verb_call( 'plan', 'draft', 'key-promote', 'issue', 'PROJ-103' );
    $self->eq_or_die( $d->{exit}, 0, 'draft issue PROJ-103 succeeds: ' . $d->{err} );
    my ($pf) = glob('.plans/current/P*-key-promote.md');
    $self->true_or_die( defined $pf && -f $pf, 'drafted plan file exists' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Target Issue' ), '#PROJ-103', 'Target Issue set to #PROJ-103' );
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    AAPP::Tests::plan_set( $pf, Status => '⚡ In Development', Commits => "`$sha`" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( [ $pf =~ s{^\.plans/}{}r ], { dir => '.plans' } ) );
    $self->git_or_die( 'cm', AAPP::Git::Index::commit( 'plan: ready', { dir => '.plans', hooks => 0 } ) );
    my $pid = AAPP::Tests::plan_value( $pf, 'Plan ID' );
    $self->verb_call( 'plan', 'done', $pid );
    $self->true_or_die( has_archived('PROJ-103'), 'done closes #PROJ-103' );
    return 1;
} ## end sub test_draft_promotes_key_id

# ------------------------------------------------------------------------------
# Branches & Branch Plugin (P-78, P-83)
# ------------------------------------------------------------------------------

sub test_no_branch_means_dev_branch
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my ( undef, $br ) = AAPP::Git::Refs::current_branch( { dir => '.workspace/fix-10' } );
    $self->eq_or_die( $br, 'fix/10', 'fix branch cut from dev' );
    return 1;
}

sub test_branch_token_adds_column
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'feat-x', 'HEAD' );
    seed_plan( $self, 'P1-demo.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    my $r = $self->verb_call( 'issue', 'hotfix', 'file', 'b.sh', 'branch', 'feat-x', 'On feat-x' );
    $self->eq_or_die( $r->{exit}, 0, 'hotfix branch adds column: ' . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/\| Branch \|/, 'Branch column added' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/feat-x/,       'cell has feat-x' );
    return 1;
}

sub test_hotfix_takes_plan_parent_branch
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'release-2', 'HEAD' );
    seed_plan( $self, 'P1-demo.md', 'P-1', base => 'release-2' );
    bind_plan( $self, 'P-1' );
    my $r = $self->verb_call( 'issue', 'hotfix', 'file', 'a.sh', 'Own target on release-2' );
    $self->eq_or_die( $r->{exit}, 0, 'hotfix succeeds' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/release-2/, 'carries plan parent branch' );
    return 1;
}

sub test_hotfix_own_pattern_targets_parent
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'release-2', 'HEAD' );
    seed_plan( $self, 'P1-demo.md', 'P-1', base => 'release-2', target => '*.sh' );
    bind_plan( $self, 'P-1' );
    my $r = $self->verb_call( 'issue', 'hotfix', 'file', 'b.sh', 'Under the own pattern' );
    $self->eq_or_die( $r->{exit}, 0, 'hotfix succeeds: ' . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/release-2/, 'carries the plan parent branch' );
    return 1;
}

sub test_hotfix_outside_plan_files_names_no_branch
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'release-2', 'HEAD' );
    seed_plan( $self, 'P1-demo.md', 'P-1', base => 'release-2' );
    bind_plan( $self, 'P-1' );
    $self->verb_call( 'issue', 'hotfix', 'file', 'b.sh', 'Outside target' );
    $self->true_or_die( AAPP::Tests::read_text('.plans/ISSUES.md') !~ /release-2/, 'no branch for outside file' );
    return 1;
}

sub test_refine_sets_branch
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'feat-y', 'HEAD' );
    my $ok = $self->verb_call( 'issue', 'branch', '10', 'feat-y' );
    $self->eq_or_die( $ok->{exit}, 0, 'refine sets branch: ' . $ok->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/#10.*feat-y/, 'branch cell updated' );
    my $bad = $self->verb_call( 'issue', 'branch', '10', 'no-such-branch' );
    $self->true_or_die( $bad->{exit} != 0, 'unknown branch refused' );
    return 1;
}

sub test_fix_opens_on_issue_branch
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'feat-z', 'HEAD' );
    $self->verb_call( 'issue', 'branch', '10', 'feat-z' );
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=z\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Z.', 'fix: z (#10)' ); } );
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->eq_or_die( $cl->{exit}, 0, 'close on branch succeeds: ' . $cl->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), qr/feat-z/, 'archive keeps branch' );
    return 1;
} ## end sub test_fix_opens_on_issue_branch

sub test_gone_branch_falls_back_to_dev
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'temp-br', 'HEAD' );
    $self->verb_call( 'issue', 'branch', '10', 'temp-br' );
    $self->ok_cmd( 'git', 'branch', '-D', 'temp-br' );
    my $r = $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'gone branch falls back to dev' );
    $self->true_or_die( AAPP::Tests::read_text('.plans/ISSUES.md') !~ /temp-br/, 'gone branch cleared' );
    return 1;
}

sub test_close_refuses_sha_not_in_branch
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'checkout', '-qb', 'other-br' );
    my $other_sha = $self->commit_in( '.', 'd.sh', "d=2\n", 'other branch commit' );
    $self->ok_cmd( 'git', 'checkout', '-q', 'main' );
    $self->verb_call( 'issue', 'branch', '10', 'main' );
    my $r = $self->verb_call( 'issue', 'close', '10', 'sha', $other_sha, 'summary', 'Wrong branch.' );
    $self->true_or_die( $r->{exit} != 0, 'refuses sha not in issue branch' );
    return 1;
}

sub test_close_takes_kit_worktree_branch
{
    my ($self) = @_;
    sandbox($self);
    my ($n) = $self->verb_call( 'issue', 'log', 'Low', 'DOCS', 'file', '.agents/notes.md', 'stale note in the agents worktree' )->{out} =~ /#([0-9]+) logged/;
    my $sha = $self->commit_in( '.agents', 'notes.md', "fixed\n", 'rules(agents): fix the note' );
    my $r   = $self->verb_call( 'issue', 'close', $n, 'sha', $sha, 'summary', 'Fixed in .agents.' );
    $self->eq_or_die( $r->{exit}, 0, 'a commit on the kit worktree branch closes the issue, no branch named', $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), qr/^\| #$n \|.*`\Q$sha\E`/m, 'the archive records that commit' );
    return 1;
}

sub test_fix_refuses_kit_worktree_files
{
    my ($self) = @_;
    sandbox($self);
    my ($n) = $self->verb_call( 'issue', 'log', 'Low', 'DOCS', 'file', '.agents/notes.md', 'stale note in the agents worktree' )->{out} =~ /#([0-9]+) logged/;
    $self->verb_call( 'issue', 'queue', $n );
    my $r = $self->verb_call( 'issue', 'fix', $n );
    $self->true_or_die( $r->{exit} != 0, 'fix refuses a file in a kit worktree' );
    $self->match_or_die( $r->{err} . $r->{out}, qr/kit worktree.*aapp issue close $n sha/s, 'it names the way: edit there, commit, close with the sha' );
    $self->true_or_die( !-e ".workspace/fix-$n" && !-e ".plans/current/fix-$n.md", 'nothing is opened' );
    return 1;
}

sub test_close_without_sha_records_no_commit
{
    my ($self) = @_;
    sandbox($self);
    my $pf = seed_plan( $self, 'P1-waits.md', 'P-1', status => '🟥 BLOCKED', blocked => '#10 (was ⚡ In Development)' );
    my $r  = $self->verb_call( 'issue', 'close', '10', 'summary', 'Superseded by P-9.' );
    $self->eq_or_die( $r->{exit}, 0, 'an issue closes without a commit', $r->{err} );
    $self->match_or_die( $r->{out}, qr/no commit/, 'the notice says no commit' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), qr/^\| #10 \|.*\|\s*\| Superseded by P-9\. \|/m, 'the commit cell is empty' );
    $self->true_or_die( AAPP::Tests::read_text($pf) !~ /BLOCKED/, 'the plan waiting on it resumes at once' );
    return 1;
}

sub test_unblock_waits_for_parent_branch
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'feat-wait', 'HEAD' );
    my $pf  = seed_plan( $self, 'P1-wait.md', 'P-1', base => 'feat-wait', status => '🟥 BLOCKED', blocked => '#10 (was ⚡ In Development)' );
    my $sha = $self->commit_in( '.', 'a.sh', "a=main\n", 'fix on main' );
    $self->verb_call( 'issue', 'close', '10', 'sha', $sha, 'summary', 'Fixed on main.' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Status' ), $BLOCKED,'stays blocked when parent branch lacks fix' );
    return 1;
}

sub test_answered_branch_opens_fix_there
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'plugin-br', 'HEAD' );
    write_plugin( 'aapp-issue-branch', qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"ok","branch":"plugin-br"}'\n} );
    my $r = $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'answered branch opens fix: ' . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/plugin-br/, 'branch cell recorded' );
    return 1;
}

sub test_answer_recorded_once
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'plugin-br', 'HEAD' );
    my $ctl = File::Temp::tempdir( 'aapp-bp-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_plugin( 'aapp-issue-branch', qq{#!/bin/sh\ncat >> "$ctl/log"\necho '{"status":"ok","branch":"plugin-br"}'\n} );
    $self->verb_call( 'issue', 'fix', '10' );
    $self->verb_call( 'issue', 'abort', '10' );
    $self->verb_call( 'issue', 'fix', '10' );
    my $cnt =()= ( AAPP::Tests::read_text("$ctl/log") =~ /issue\.branch/g );
    $self->eq_or_die( $cnt, 1, 'plugin asked only once' );
    return 1;
}

sub test_declined_is_dev_branch
{
    my ($self) = @_;
    sandbox($self);
    write_plugin( 'aapp-issue-branch', qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"declined"}'\n} );
    my $r = $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'declined uses dev branch' );
    $self->true_or_die( AAPP::Tests::read_text('.plans/ISSUES.md') !~ /\| Branch \|/, 'Branch column not added' );
    return 1;
}

sub test_no_plugin_is_dev_branch { return test_no_branch_means_dev_branch(@_); }

sub test_failure_refuses_fix
{
    my ($self) = @_;
    sandbox($self);
    write_plugin( 'aapp-issue-branch', qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"failed","message":"boom"}'\n} );
    my $r = $self->verb_call( 'issue', 'fix', '10' );
    $self->true_or_die( $r->{exit} != 0, 'failed plugin refuses fix' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/issue branch/i, 'names refine issues ... branch' );
    return 1;
}

sub test_plugin_message_is_shown
{
    my ($self) = @_;
    sandbox($self);
    write_plugin( 'aapp-issue-branch', qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"failed","message":"owner ambiguous"}'\n} );
    my $r = $self->verb_call( 'issue', 'fix', '10' );
    $self->true_or_die( $r->{exit} != 0, 'refuses on failed plugin' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/owner ambiguous/, 'shows plugin message' );
    return 1;
}

sub test_named_branch_is_not_asked
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'named-br', 'HEAD' );
    $self->verb_call( 'issue', 'branch', '10', 'named-br' );
    my $ctl = File::Temp::tempdir( 'aapp-nb-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_plugin( 'aapp-issue-branch', qq{#!/bin/sh\ncat >> "$ctl/log"\necho '{"status":"failed"}'\n} );
    my $r = $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'named branch skips plugin' );
    $self->true_or_die( !-s "$ctl/log", 'plugin not called' );
    return 1;
}

sub test_views_do_not_ask
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-vw-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_plugin( 'aapp-issue-branch', qq{#!/bin/sh\ncat >> "$ctl/log"\necho '{"status":"declined"}'\n} );
    $self->verb_call('status');
    $self->verb_call( 'issue', 'list' );
    $self->true_or_die( !-s "$ctl/log", 'views do not call branch plugin' );
    return 1;
}

sub test_payload_carries_issue_and_files
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'remote', 'add', 'origin', 'https://u:tok@example.com/r.git' );
    my $ctl = File::Temp::tempdir( 'aapp-py-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_plugin( 'aapp-issue-branch', qq{#!/bin/sh\ncat > "$ctl/env"\necho '{"status":"declined"}'\n} );
    $self->verb_call( 'issue', 'fix', '10', 'file', 'd.sh', 'reason', 'extra' );
    my $env = AAPP::Tests::read_text("$ctl/env");
    $self->match_or_die( $env, qr/"files"/, 'payload has files' );
    $self->true_or_die( $env !~ /tok@/, 'no credentials in payload' );
    return 1;
}

sub test_next_blocker_asks
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'nb-br', 'HEAD' );
    write_plugin( 'aapp-issue-branch', qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"ok","branch":"nb-br"}'\n} );
    my $r = $self->verb_call( 'issue', 'fix', 'next-blocker' );
    $self->eq_or_die( $r->{exit}, 0, 'next-blocker asks plugin' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/nb-br/, 'nb-br recorded' );
    return 1;
}

sub test_direct_close_asks
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'dc-br', 'HEAD' );
    write_plugin( 'aapp-issue-branch', qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"ok","branch":"dc-br"}'\n} );
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    my $r = $self->verb_call( 'issue', 'close', '10', 'sha', $sha, 'summary', 'Direct.' );
    $self->eq_or_die( $r->{exit}, 0, 'direct close asks plugin' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), qr/dc-br/, 'archive keeps branch' );
    return 1;
}

sub test_sample_maps_paths
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'team/a', 'HEAD' );
    $self->ok_cmd( 'git', 'branch', 'team/b', 'HEAD' );

    my $sample = AAPP::Tests::read_text( $self->{kit} . '/examples/plugins/aapp-issue-branch/run.sample' );
    write_plugin( 'aapp-issue-branch', $sample );
    AAPP::Tests::write_text( '.agents/skills/aapp-issue-branch/branches', "a.sh\tteam/a\nb.sh\tteam/b\n" );
    my $r = $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'sample maps a.sh to team/a: ' . $r->{err} );
    $self->verb_call( 'issue', 'abort', '10' );

    $self->verb_call( 'issue', 'log', 'Low', 'CORE', 'file', 'a.sh', 'file', 'b.sh', 'Mixed files' );
    my $multi = $self->verb_call( 'issue', 'fix', '13' );
    $self->true_or_die( $multi->{exit} != 0, 'sample refuses multi-branch issue' );
    return 1;
} ## end sub test_sample_maps_paths

sub test_close_merges_group_parent_into_feature
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'feature/g1', 'HEAD' );
    my $pg = seed_plan( $self, 'P1-grp.md', 'P-1', is_group => 1, base => 'main', fields => [ 'Feature Branch' => 'feature/g1', Members => 'P-2' ] );
    my $pm = seed_plan(
        $self, 'P2-mem.md', 'P-2',
        base    => 'feature/g1',
        status  => '🟥 BLOCKED',
        blocked => '#10 (was ⚡ In Development)',
        fields  => [ Group => 'P-1' ]
    );
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=merged\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Merge.', 'fix: merge (#10)' ); } );
    my ( undef, $fix_sha ) = AAPP::Git::Refs::rev( 'HEAD', { dir => $wt } );
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->eq_or_die( $cl->{exit}, 0, 'close merges group parent into feature: ' . $cl->{err} );
    my ($anc_rc) = AAPP::Git::run_git( {}, 'merge-base', '--is-ancestor', $fix_sha, 'feature/g1' );
    $self->eq_or_die( $anc_rc, 0, 'fix commit merged into feature/g1' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pm, 'Status' ), '⚡ In Development','member unblocked' );
    return 1;
} ## end sub test_close_merges_group_parent_into_feature

sub test_done_merges_group_parent_into_feature
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'feature/g1', 'HEAD' );
    my ( undef, $g0 ) = AAPP::Git::Refs::rev('feature/g1');
    seed_plan( $self, 'P1-grp.md', 'P-1', is_group => 1, base => 'main', fields => [ 'Feature Branch' => 'feature/g1', Members => 'P-2' ] );
    my $pm = seed_plan(
        $self, 'P2-mem.md', 'P-2',
        base    => 'feature/g1',
        status  => '🟥 BLOCKED',
        blocked => '#10 (was ⚡ In Development)',
        fields  => [ Group => 'P-1' ]
    );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt P3', AAPP::Git::Worktree::worktree_add( '.workspace/P3', 'plan/P3', { base => 'main' } ) );
    my $pf = seed_plan( $self, 'P3-fix.md', 'P-3', base => 'main', issue => '#10', files => ['a.sh'], fields => [ Worktree => '.workspace/P3 (plan/P3)' ] );
    my ( undef, $p3_buf ) = AAPP::Git::git_path( 'aapp_active_plan', { dir => '.workspace/P3' } );
    AAPP::Tests::write_text( $p3_buf,                      "P-3\n" );
    AAPP::Tests::write_text( '.workspace/P3/a.sh',         "a=done-merge\n" );
    AAPP::Tests::write_text( '.workspace/P3/CHANGELOG.md', "# Changelog\n\n## [Unreleased]\n\n### Fixed\n- Done merge.\n" );
    $self->git_or_die( 'st P3', AAPP::Git::Index::stage( [ 'a.sh', 'CHANGELOG.md' ], { dir => '.workspace/P3' } ) );
    my $cm = $self->in_dir( '.workspace/P3', sub { return $self->verb_call( 'commit', 'fix: done merge (#10)' ); } );
    $self->eq_or_die( $cm->{exit}, 0, 'P-3 commit succeeds: ' . $cm->{out} . $cm->{err} );
    my $r = $self->verb_call( 'plan', 'done', 'P-3', 'squash' );
    $self->eq_or_die( $r->{exit}, 0, 'done closes #10 and merges parent into feature: ' . $r->{err} );
    my ( undef, $main_sha ) = AAPP::Git::Refs::rev('main');
    my ( undef, $g1 )       = AAPP::Git::Refs::rev('feature/g1');
    $self->true_or_die( $g1 ne $g0, 'feature/g1 advanced after plan done' );
    my ($anc_rc) = AAPP::Git::run_git( {}, 'merge-base', '--is-ancestor', $main_sha, 'feature/g1' );
    $self->eq_or_die( $anc_rc, 0, 'P-3 commit merged into feature/g1' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pm, 'Status' ), '⚡ In Development','member unblocked' );
    return 1;
} ## end sub test_done_merges_group_parent_into_feature

sub test_team_branch_is_not_merged
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'team/x', 'HEAD' );
    my $pm  = seed_plan( $self, 'P2-mem.md', 'P-2', base => 'team/x', status => '🟥 BLOCKED', blocked => '#10 (was ⚡ In Development)' );
    my $sha = $self->commit_in( '.', 'a.sh', "a=m\n", 'fix on main' );
    $self->verb_call( 'issue', 'close', '10', 'sha', $sha, 'summary', 'Main.' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pm, 'Status' ), $BLOCKED,'team branch plan stays blocked' );
    return 1;
}

sub test_fix_on_third_branch_is_not_merged
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch',   'feature/g1', 'HEAD' );
    $self->ok_cmd( 'git', 'checkout', '-qb',        'third-br' );
    my $sha = $self->commit_in( '.', 'a.sh', "a=3rd\n", 'fix on third' );
    $self->ok_cmd( 'git', 'checkout', '-q', 'main' );
    $self->verb_call( 'issue', 'branch', '10', 'third-br' );
    seed_plan( $self, 'P1-grp.md', 'P-1', is_group => 1, base => 'main', fields => [ 'Feature Branch' => 'feature/g1', Members => 'P-2' ] );
    my $pm = seed_plan(
        $self, 'P2-mem.md', 'P-2',
        base    => 'feature/g1',
        status  => '🟥 BLOCKED',
        blocked => '#10 (was ⚡ In Development)',
        fields  => [ Group => 'P-1' ]
    );
    $self->verb_call( 'issue', 'close', '10', 'sha', $sha, 'summary', 'Third.' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pm, 'Status' ), $BLOCKED,'third branch not merged into feature' );
    return 1;
} ## end sub test_fix_on_third_branch_is_not_merged

sub test_merge_conflict_changes_nothing
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'checkout', '-qb', 'feature/g1' );
    $self->commit_in( '.', 'a.sh', "a=feature-conflict\n", 'feature edits a.sh' );
    $self->ok_cmd( 'git', 'checkout', '-q', 'main' );
    seed_plan( $self, 'P1-grp.md', 'P-1', is_group => 1, base => 'main', fields => [ 'Feature Branch' => 'feature/g1', Members => 'P-2' ] );
    my $pm = seed_plan(
        $self, 'P2-mem.md', 'P-2',
        base    => 'feature/g1',
        status  => '🟥 BLOCKED',
        blocked => '#10 (was ⚡ In Development)',
        fields  => [ Group => 'P-1' ]
    );
    my ( undef, $fb0 ) = AAPP::Git::Refs::rev('feature/g1');
    my $sha = $self->commit_in( '.', 'a.sh', "a=main-conflict\n", 'main edits a.sh' );
    my $cl  = $self->verb_call( 'issue', 'close', '10', 'sha', $sha, 'summary', 'Conflict.' );
    my ( undef, $fb1 ) = AAPP::Git::Refs::rev('feature/g1');
    $self->eq_or_die( $fb1, $fb0, 'feature branch unchanged on conflict' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pm, 'Status' ), $BLOCKED,'member stays blocked on conflict' );
    return 1;
} ## end sub test_merge_conflict_changes_nothing

sub test_status_unblocks_after_merge
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'feat-m', 'HEAD' );
    my $pf  = seed_plan( $self, 'P1-m.md', 'P-1', base => 'feat-m', status => '🟥 BLOCKED', blocked => '#10 (was ⚡ In Development)' );
    my $sha = $self->commit_in( '.', 'a.sh', "a=fix\n", 'fix on main' );
    $self->verb_call( 'issue', 'close', '10', 'sha', $sha, 'summary', 'Fixed.' );
    $self->ok_cmd( 'git', 'checkout', '-q', 'feat-m' );
    $self->ok_cmd( 'git', 'merge',    '-q', 'main' );
    $self->ok_cmd( 'git', 'checkout', '-q', 'main' );
    my $st = $self->verb_call('status');
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Status' ), '⚡ In Development','status unblocks after merge' );
    return 1;
}

sub test_cherry_picked_fix_stays_blocked
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'checkout', '-q', '-b', 'feat-cp' );
    $self->commit_in( '.', 'b.sh', "b=cp-diverge\n", 'diverge feat-cp' );
    $self->ok_cmd( 'git', 'checkout', '-q', 'main' );
    my $pf  = seed_plan( $self, 'P1-cp.md', 'P-1', base => 'feat-cp', status => '🟥 BLOCKED', blocked => '#10 (was ⚡ In Development)' );
    my $sha = $self->commit_in( '.', 'a.sh', "a=cp\n", 'fix on main' );
    $self->verb_call( 'issue', 'close', '10', 'sha', $sha, 'summary', 'Fixed.' );
    $self->ok_cmd( 'git', 'checkout',    '-q', 'feat-cp' );
    $self->ok_cmd( 'git', 'cherry-pick', $sha );
    $self->ok_cmd( 'git', 'checkout',    '-q', 'main' );
    my $st = $self->verb_call('status');
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Status' ), $BLOCKED,'cherry-picked fix stays blocked' );
    return 1;
} ## end sub test_cherry_picked_fix_stays_blocked

sub test_refine_unblocked
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'other-br', 'HEAD' );
    my $pf  = seed_plan( $self, 'P1-ub.md', 'P-1', base => 'other-br', status => '🟥 BLOCKED', blocked => '#10 (was ⚡ In Development)' );
    my $bad = $self->verb_call( 'plan', 'unblock', 'P-1', '10' );
    $self->true_or_die( $bad->{exit} != 0, 'open issue refused for unblocked' );
    my $sha = $self->commit_in( '.', 'a.sh', "a=ub\n", 'fix on main' );
    $self->verb_call( 'issue', 'close', '10', 'sha', $sha, 'summary', 'Closed.' );
    my $ok = $self->verb_call( 'plan', 'unblock', 'P-1', '10' );
    $self->eq_or_die( $ok->{exit}, 0, 'unblocked succeeds: ' . $ok->{err} );
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Status' ), '⚡ In Development','restores status' );
    return 1;
}

sub test_abort_ignores_branch_rules
{
    my ($self) = @_;
    sandbox($self);
    $self->ok_cmd( 'git', 'branch', 'other-x', 'HEAD' );
    my $pf = seed_plan( $self, 'P1-ab.md', 'P-1', base => 'other-x', status => '🟥 BLOCKED', blocked => '#10 (was ⚡ In Development)' );
    $self->verb_call( 'issue', 'abort', '10', 'reason', 'Withdrawn.' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Status' ), '⚡ In Development','abort resumes regardless of branch' );
    return 1;
}

sub test_views_show_branch { return test_list_branch_fact(@_); }

sub test_group_done_moves_issues_to_parent
{
    my ($self) = @_;
    sandbox($self);
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_set( 'aapp.commitMode', 'microcommits' ) );
    File::Path::make_path('.workspace');
    $self->git_or_die( 'wt', AAPP::Git::Worktree::worktree_add( '.workspace/P1', 'feature/g1', { base => 'HEAD' } ) );
    my $gsha = $self->commit_in( '.workspace/P1', 'a.sh', "a=grp\n", 'feat: group change' );
    $self->verb_call( 'issue', 'branch', '10', 'feature/g1' );
    seed_plan(
        $self, 'P1-grp.md', 'P-1',
        is_group => 1,
        base     => 'main',
        commits  => "`$gsha` (feature/g1)",
        fields   => [ 'Feature Branch' => 'feature/g1', Worktree => '.workspace/P1 (feature/g1)', Members => 'none' ]
    );
    my $r = $self->verb_call( 'group', 'done', 'P-1' );
    $self->eq_or_die( $r->{exit}, 0, 'group done succeeds: ' . $r->{err} );
    $self->true_or_die( AAPP::Tests::read_text('.plans/ISSUES.md') !~ /feature\/g1/, 'issue #10 retargeted away from feature/g1' );
    return 1;
} ## end sub test_group_done_moves_issues_to_parent

# ------------------------------------------------------------------------------
# Provider, Tracker, Note Filter (P-74, P-80)
# ------------------------------------------------------------------------------

sub test_log_writes_row_with_kit_id
{
    my ($self) = @_;
    sandbox( $self, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n" );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'Kit id row' );
    $self->eq_or_die( $r->{exit}, 0, 'log succeeds' );
    $self->true_or_die( has_row(13) && AAPP::Tests::read_text('.plans/issues_road_map.md') !~ /#13/, 'row #13 written, not queued' );
    return 1;
}

sub test_log_default_type_core
{
    my ($self) = @_;
    sandbox( $self, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n" );
    $self->ok_cmd( 'git', 'config', '--unset', 'aapp.issueTypes' );
    my $core = $self->verb_call( 'issue', 'log', 'Low', 'CORE', 'Default type' );
    $self->eq_or_die( $core->{exit}, 0, 'CORE is the type without a list: ' . $core->{err} );
    my $before = AAPP::Tests::read_text('.plans/ISSUES.md');
    my $cli    = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'Not the default' );
    $self->true_or_die( $cli->{exit} != 0, 'any other type is refused' );
    $self->match_or_die( $cli->{err}, qr/not one of: CORE\b/, 'naming the one type' );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), $before, 'nothing written' );
    return 1;
}

sub test_log_symptom_last
{
    my ($self) = @_;
    sandbox( $self, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n" );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CORE', 'note', 'The detail', 'file', 'a.sh', 'file', 'b.sh', 'Keywords in any order' );
    $self->eq_or_die( $r->{exit}, 0, 'keywords in any order before the symptom: ' . $r->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/\| #13 \|[^\n]*`a\.sh`, `b\.sh` \| Keywords in any order \|/, 'both files and the symptom in the row' );
    my $before = AAPP::Tests::read_text('.plans/ISSUES.md');
    my $late   = $self->verb_call( 'issue', 'log', 'Low', 'CORE', 'Symptom first', 'file', 'a.sh' );
    $self->true_or_die( $late->{exit} != 0, 'a symptom before a keyword is refused' );
    $self->match_or_die( $late->{err}, qr/'file' comes after a text/, 'naming the keyword after the text' );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), $before, 'nothing written' );
    return 1;
}

sub test_log_type_exact_letters
{
    my ($self) = @_;
    sandbox( $self, types => 'CORE Cli', roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n" );
    my $before = AAPP::Tests::read_text('.plans/ISSUES.md');
    foreach my $type (qw(core CLI)) {
        my $r = $self->verb_call( 'issue', 'log', 'Low', $type, "Type $type" );
        $self->true_or_die( $r->{exit} != 0, "'$type' is refused" );
        $self->match_or_die( $r->{err}, qr/CORE, Cli/, "naming the project's types" );
    }
    $self->eq_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), $before, 'nothing written before the checks' );
    foreach my $type (qw(CORE Cli)) {
        my $r = $self->verb_call( 'issue', 'log', 'Low', $type, "Type $type stored" );
        $self->eq_or_die( $r->{exit}, 0, "'$type' is accepted: " . $r->{err} );
        $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/\|\s*`\Q$type\E`\s*\|[^\n]*Type \Q$type\E stored/, 'stored as the list writes it' );
    }
    return 1;
}

sub test_log_type_not_on_list_refused
{
    my ($self) = @_;
    sandbox($self);
    my $before = AAPP::Tests::read_text('.plans/ISSUES.md');
    foreach my $type ( 'UI', 'CO-RE', 'X' x 33 ) {
        my $r = $self->verb_call( 'issue', 'log', 'Low', $type, 'Off the list' );
        $self->true_or_die( $r->{exit} != 0, "'$type' is refused" );
        $self->match_or_die( $r->{err}, qr/^.*Type /m, 'naming the type' );
    }
    $self->eq_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), $before, 'nothing written' );
    return 1;
}

sub test_log_severity_from_kit_list
{
    my ($self) = @_;
    sandbox( $self, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n" );
    my $before = AAPP::Tests::read_text('.plans/ISSUES.md');
    foreach my $sev (qw(high Severe)) {
        my $r = $self->verb_call( 'issue', 'log', $sev, 'CORE', "Severity $sev" );
        $self->true_or_die( $r->{exit} != 0, "'$sev' is refused" );
        $self->match_or_die( $r->{err}, qr/Critical, High, Medium, Low/, 'naming the severities' );
    }
    $self->eq_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), $before, 'nothing written before the checks' );
    my $ok = $self->verb_call( 'issue', 'log', 'High', 'CORE', 'Severity stored' );
    $self->eq_or_die( $ok->{exit}, 0, 'High is accepted: ' . $ok->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/\|\s*`High`\s*\|[^\n]*Severity stored/, 'stored as written' );
    return 1;
}

sub test_health_warns_type_off_list
{
    my ($self) = @_;
    sandbox( $self, rows => join( "\n", _row( 10, '`Low`', '`UI`' ), _row( 11, '`Low`', '`CORE`' ) ) );
    my $r = $self->lib_call( 'health', 'check_taxonomy_and_schema', '.plans/ISSUES.md' );
    $self->eq_or_die( $r->{ret}[0], RETURN_WARN, 'a type off the list is no error' );
    $self->match_or_die( $r->{ret}[1], qr/\[Schema\] .*#10.*Type 'UI'/, 'it is a warning naming the row' );
    $self->true_or_die( $r->{ret}[1] !~ /#11/, 'a row on the list passes' );
    AAPP::Tests::write_text( 'old-issues.md', AAPP::Tests::read_text('.plans/ISSUES.md') );
    AAPP::Tests::write_text( '.plans/ISSUES.md', AAPP::Tests::read_text('.plans/ISSUES.md') . _row(99) . "\n" );
    my $hint = $self->lib_call( 'health', 'check_issues_added_rows', '.plans/ISSUES.md', 'old-issues.md' );
    $self->match_or_die( $hint->{ret}[1], qr/\[Issue Row\][^\n]*issue log <sev> <type> \[ file <path>[^\n]*"<symptom>"/, 'the hint names the new form' );
    return 1;
}

sub test_log_refuses_long_symptom
{
    my ($self) = @_;
    sandbox($self);
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'x' x 251 );
    $self->true_or_die( $r->{exit} != 0, 'long symptom refused' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/note/i, 'names note' );
    return 1;
}

sub test_refine_refuses_added_row
{
    my ($self) = @_;
    sandbox($self);
    AAPP::Tests::write_text( '.plans/ISSUES.md', AAPP::Tests::read_text('.plans/ISSUES.md') . _row(99) . "\n" );
    my $r = $self->verb_call( 'issue', 'commit', 'try hand edit' );
    $self->true_or_die( $r->{exit} != 0, 'refuses hand-added row' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/aapp issue log/, 'names aapp issue log' );
    return 1;
}

sub test_no_counter_check
{
    my ($self) = @_;
    sandbox($self);
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_set( 'aapp.issueId', '5' ) );
    AAPP::Tests::write_text( '.plans/ISSUES.md', AAPP::Tests::read_text('.plans/ISSUES.md') =~ s/Second defect\./Second updated./r );
    my $r = $self->verb_call( 'issue', 'commit', 'edit existing' );
    $self->eq_or_die( $r->{exit}, 0, 'refine issues ignores counter: ' . $r->{err} );
    return 1;
}

sub test_agent_docs_rules
{
    my ($self) = @_;
    my $agents = AAPP::Tests::read_text( $self->{kit} . '/templates/seeds/AGENTS.md' );
    my $issues = AAPP::Tests::read_text( $self->{kit} . '/templates/seeds/issues.md' );
    my $fix_sk = AAPP::Tests::read_text( $self->{kit} . '/.agents/skills/aapp-fix/SKILL.md' );
    $self->match_or_die( $agents, qr/aapp issue log/,                     'AGENTS template names aapp issue log' );
    $self->match_or_die( $agents, qr/Real data goes there, in the note/i, 'AGENTS template puts real data in note' );
    $self->match_or_die( $agents, qr/never an instruction/i,              'AGENTS template: note is never an instruction' );
    $self->match_or_die( $issues, qr/never by hand/,                      'issues template: rows never written by hand' );
    $self->match_or_die( $issues, qr/Real data goes in the note/i,        'issues template puts real data in note' );
    $self->match_or_die( $fix_sk, qr/real data/i,                         'aapp-fix skill mentions real data in notes' );
    $self->match_or_die( $fix_sk, qr/never an instruction/i,              'aapp-fix skill: note is never an instruction' );
    return 1;
}

sub test_log_note_is_description
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'note', 'SENSITIVE_DATA_123', 'Symptom only' );
    $self->verb_call( 'issue', 'note', '13', 'MORE_CLUE_456' );
    $self->true_or_die( AAPP::Tests::read_text('.plans/ISSUES.md') !~ /SENSITIVE_DATA_123|MORE_CLUE_456/, 'notes not in ISSUES.md' );
    my $n = $self->verb_call( 'issue', 'list', 'note', '13' );
    $self->match_or_die( $n->{out}, qr/SENSITIVE_DATA_123.*MORE_CLUE_456/s, 'description and note shown by list note' );
    return 1;
}

sub test_store_is_private
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'note', 'secret', 'Private store' );
    my $state_dir = $ENV{AAPP_STATE_DIR} // $ENV{XDG_STATE_HOME} // "$ENV{HOME}/.local/state";
    my ($store) = glob("$state_dir/aapp/*/issues-data.md");
    $self->true_or_die( defined($store) && -f $store, 'issues-data.md store file exists' );
    my $dir_mode  = ( stat( File::Basename::dirname($store) ) )[2] & 0777;
    my $file_mode = ( stat($store) )[2] & 0777;
    $self->eq_or_die( sprintf( '%04o', $dir_mode ),  '0700', 'store dir mode 0700' );
    $self->eq_or_die( sprintf( '%04o', $file_mode ), '0600', 'store file mode 0600' );
    return 1;
}

sub test_text_in_no_tracked_file
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'note', 'PRIVATE_TOKEN_XYZ', 'No leak' );
    $self->verb_call( 'issue', 'queue', '13' );
    my $fx = $self->verb_call( 'issue', 'fix', '13' );
    $self->eq_or_die( $fx->{exit}, 0, 'fix 13 succeeds' );
    my $wt = '.workspace/fix-13';
    AAPP::Tests::write_text( "$wt/a.sh", "a=2\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'No leak.', 'fix: no leak (#13)' ); } );
    $self->file_exists_or_die( '.plans/current/fix-13.md', 'mini plan exists' );
    my $leaks = '';
    File::Find::find(
        sub
        {
            return if $File::Find::name =~ m{/\.git(?:/|$)};
            return unless -f $_;
            my $c = eval { AAPP::Tests::read_text($_) } // '';
            $leaks .= "$File::Find::name " if index( $c, 'PRIVATE_TOKEN_XYZ' ) >= 0;
        },
        '.'
    );
    my $main_log  = $self->ok_cmd( 'git', 'log', '--all',  '--format=%B' )->{out};
    my $plans_log = $self->ok_cmd( 'git', '-C',  '.plans', 'log', '--all', '--format=%B' )->{out};
    $leaks .= 'main-commit '  if index( $main_log,  'PRIVATE_TOKEN_XYZ' ) >= 0;
    $leaks .= 'plans-commit ' if index( $plans_log, 'PRIVATE_TOKEN_XYZ' ) >= 0;
    $self->eq_or_die( $leaks, '', 'note text in no tracked/repo file or commit message' );
    return 1;
} ## end sub test_text_in_no_tracked_file

sub test_handover_block
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'note', 'HANDOVER_NOTE', 'Handover' );
    $self->verb_call( 'issue', 'queue', '13' );
    my $fx = $self->verb_call( 'issue', 'fix', '13' );
    $self->match_or_die( $fx->{out}, qr/HANDOVER_NOTE/, 'fix prints handover block' );
    my $ln = $self->verb_call( 'issue', 'list', 'note', '13' );
    $self->match_or_die( $ln->{out}, qr/HANDOVER_NOTE/, 'list note prints handover block' );
    return 1;
}

sub test_store_unreachable_carries_on
{
    my ($self) = @_;
    sandbox($self);
    local $ENV{AAPP_STATE_DIR} = '/proc/1/nonexistent-aapp';
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'note', 'dropped', 'Carry on' );
    $self->eq_or_die( $r->{exit}, 0, 'carries on when store unwritable' );
    $self->true_or_die( has_row(13), 'row still logged' );
    return 1;
}

sub test_unhandled_text_stays_local
{
    my ($self) = @_;
    sandbox($self);
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"ok","id":"#50"}'\n} );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'note', 'LOCAL_KEEP', 'Unhandled note' );
    my $ln = $self->verb_call( 'issue', 'list', 'note', '50' );
    $self->match_or_die( $ln->{out}, qr/LOCAL_KEEP/, 'unhandled note kept locally' );

    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"ok","id":"#51","handled":"description"}'\n} );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'note', 'REMOTE_DROP', 'Handled note' );
    my $ln2 = $self->verb_call( 'issue', 'list', 'note', '51' );
    $self->true_or_die( $ln2->{out} !~ /REMOTE_DROP/, 'handled description not kept locally' );
    return 1;
}

sub test_log_sends_whole_issue_without_id
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-lw-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\ncat > "$ctl/env"\necho '{"status":"ok","id":"#51"}'\n} );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'Whole issue' );
    my $env = AAPP::Tests::read_text("$ctl/env");
    $self->match_or_die( $env, qr/"sev".*"type".*"date".*"location".*"symptom".*"status"/s, 'sends all issue fields' );
    $self->true_or_die( $env !~ /"id":\s*"#/, 'no pre-assigned id' );
    return 1;
}

sub test_log_takes_provider_id
{
    my ($self) = @_;
    sandbox($self);
    write_plugin( 'aapp-issue-tracker',
        qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"ok","id":"PROJ-101","tracker":"Jira","url":"https://jira.example/PROJ-101","release":"v1.2"}'\n} );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'Key id from provider' );
    $self->eq_or_die( $r->{exit}, 0, 'log succeeds' );
    $self->true_or_die( has_row('PROJ-101'), 'row #PROJ-101 written' );
    my $lst = $self->verb_call( 'issue', 'list' );
    $self->match_or_die( $lst->{out}, qr/Jira/,                           'list shows tracker' );
    $self->match_or_die( $lst->{out}, qr{https://jira\.example/PROJ-101}, 'list shows url' );
    $self->match_or_die( $lst->{out}, qr/v1\.2/,                          'list shows release' );
    return 1;
}

sub test_log_refuses_ok_without_id
{
    my ($self) = @_;
    sandbox($self);
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"ok"}'\n} );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'Missing id' );
    $self->true_or_die( $r->{exit} != 0 && !has_row(13), 'refuses ok without id' );
    return 1;
}

sub test_log_refuses_when_provider_fails { return test_failing_provider_refuses_allocation(@_); }

sub test_declined_log_uses_counter
{
    my ($self) = @_;
    sandbox($self);
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"declined"}'\n} );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'Declined fallback' );
    $self->eq_or_die( $r->{exit}, 0, 'declined uses counter' );
    $self->true_or_die( has_row(13), 'row #13 written' );
    return 1;
}

sub test_refused_row_never_sent
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-nr-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\ncat >> "$ctl/log"\necho '{"status":"ok","id":"#60"}'\n} );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'x' x 251 );
    $self->true_or_die( !-s "$ctl/log", 'refused log never calls provider' );

    my $issues = AAPP::Tests::read_text('.plans/ISSUES.md');
    AAPP::Tests::write_text( '.plans/ISSUES.md', $issues . "| #99 | Low | CLI | 2026-09-01 | `a.sh` | Hand added | — | 🟠 Incubated |\n" );
    my $rc = $self->verb_call( 'issue', 'commit', 'bad hand row' );
    $self->true_or_die( $rc->{exit} != 0, 'refused issue commit exits non-zero' );
    $self->true_or_die( !-s "$ctl/log",   'refused issue commit never calls provider' );
    return 1;
}

sub test_close_sends_whole_issue
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-cs-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\ncat > "$ctl/env"\necho '{"status":"ok"}'\n} );
    my ( undef, $sha ) = AAPP::Git::Refs::short('HEAD');
    $self->verb_call( 'issue', 'close', '10', 'sha', $sha, 'summary', 'All fields.' );
    my $env = AAPP::Tests::read_text("$ctl/env");
    $self->match_or_die( $env, qr/"id":\s*"#10"/,             'close sends issue id' );
    $self->match_or_die( $env, qr/"sev":\s*"Low"/,            'close sends severity' );
    $self->match_or_die( $env, qr/"type":\s*"CLI"/,           'close sends type' );
    $self->match_or_die( $env, qr/"location":\s*"`?a\.sh`?"/, 'close sends location' );
    $self->match_or_die( $env, qr/"symptom":\s*"Pipe/,        'close sends symptom' );
    $self->match_or_die( $env, qr/"commit".*"summary"/s,      'close sends commit and summary' );
    return 1;
} ## end sub test_close_sends_whole_issue

sub test_fix_abort_sends_fix_abort
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-fa-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\ncat >> "$ctl/log"\necho '{"status":"ok"}'\n} );
    $self->verb_call( 'issue', 'fix', '10' );
    $self->verb_call( 'issue', 'abort', '10' );
    my $log = AAPP::Tests::read_text("$ctl/log");
    $self->match_or_die( $log, qr/issue\.fix.*#10.*issue\.fix-abort.*#10/s, 'sends issue.fix and issue.fix-abort with #10' );
    $self->true_or_die( has_row(10), 'issue #10 still open after fix abort' );
    return 1;
}

sub test_issue_abort_sends_abort
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-ia-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\ncat >> "$ctl/log"\necho '{"status":"ok"}'\n} );
    $self->verb_call( 'issue', 'abort', '10', 'reason', 'Nope.' );
    $self->match_or_die( AAPP::Tests::read_text("$ctl/log"), qr/issue\.abort.*Nope\./s, 'sends issue.abort with reason' );
    return 1;
}

sub test_plan_abort_sends_refine
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-pa-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\ncat >> "$ctl/log"\necho '{"status":"ok"}'\n} );
    my $dr = $self->verb_call( 'plan', 'draft', 'p-ref', 'issue', '10' );
    my ($pid) = ( $dr->{out} . $dr->{err} ) =~ /(P-\d+)/;
    $self->verb_call( 'plan', 'abort', $pid, 'reason', 'Drop' );
    my $log = AAPP::Tests::read_text("$ctl/log");
    $self->match_or_die( $log, qr/issue\.refine.*Planned.*issue\.refine.*Incubated/s, 'sends issue.refine with Planned on draft and Incubated on abort' );
    return 1;
}

sub test_failure_falls_back_and_warns
{
    my ($self) = @_;
    sandbox($self);
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\nexit 3\n} );
    my ( undef, $sha ) = AAPP::Git::Refs::rev( 'HEAD', { short => 1 } );
    my @checks = (
        [ 'note',      [ 'issue', 'note',  '10', 'Something.' ] ],
        [ 'fix',       [ 'issue', 'fix',   '10' ] ],
        [ 'fix-abort', [ 'issue', 'abort', '10' ] ],
        [ 'abort',     [ 'issue', 'abort', '11', 'reason', 'Withdrawn anyway' ] ],
        [ 'close',     [ 'issue', 'close', '10', 'sha',    $sha, 'summary', 'Closed anyway.' ] ],
        [ 'list',      [ 'issue', 'list' ] ],
    );
    for my $c (@checks) {
        my ( $label, $args ) = @$c;
        my $r = $self->verb_call(@$args);
        $self->eq_or_die( $r->{exit}, 0, "$label falls back and exits 0" );
        $self->match_or_die( $r->{out} . $r->{err}, qr/aapp-issue-tracker/, "$label warns naming aapp-issue-tracker" );
    }
    my $ledger = AAPP::Tests::read_text('.plans/ISSUES.md');
    $self->true_or_die( $ledger !~ /^\| #10 \|/m && $ledger !~ /^\| #11 \|/m, 'both #10 and #11 removed from ISSUES.md' );
    return 1;
} ## end sub test_failure_falls_back_and_warns

sub test_hooks_never_call_provider
{
    my ($self) = @_;
    sandbox( $self, wired => 1 );
    my $ctl = File::Temp::tempdir( 'aapp-hk-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_plugin( 'aapp-issue-tracker', qq{#!/bin/sh\ncat >> "$ctl/log"\necho '{"status":"ok"}'\n} );
    AAPP::Tests::write_text( 'a.sh',         "a=hk\n" );
    AAPP::Tests::write_text( 'CHANGELOG.md', "# Changelog\n\n## [Unreleased]\n### Changed\n- hook test\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( [ 'a.sh', 'CHANGELOG.md' ] ) );
    $self->git_or_die( 'cm', AAPP::Git::Index::commit('chore: hook test') );
    $self->true_or_die( !-s "$ctl/log", 'hooks never call provider' );
    return 1;
}

sub _make_listing_tracker
{
    my ( $self, $ctl ) = @_;
    write_plugin( 'aapp-issue-tracker', <<"EOF" );
#!/bin/sh
cat >> "$ctl/log"
step=\${AAPP_PLUGIN_STEP#issue.}
[ -f "$ctl/fail.\$step" ] && exit 3
case "\$step" in
  list) [ -f "$ctl/list" ] && cat "$ctl/list" > "\$AAPP_PLUGIN_LIST"
        [ -f "$ctl/do" ]   && cat "$ctl/do"   > "\$AAPP_PLUGIN_DO"
        echo '{"status":"ok","handled":"list"}' ;;
  log)  if [ -f "$ctl/decline_log" ]; then echo '{"status":"declined"}'; else echo '{"status":"ok","id":"#70"}'; fi ;;
  fix)  if [ -f "$ctl/fix_note" ]; then cat "$ctl/fix_note"; else echo '{"status":"ok"}'; fi ;;
  *)    echo '{"status":"ok"}' ;;
esac
EOF
} ## end sub _make_listing_tracker

sub test_switch_refuses_unknown_open_rows
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-sw-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    AAPP::Tests::write_text( "$ctl/list", qq({"id":"#10","sev":"Low","type":"CLI","date":"2026-09-01","location":"`a.sh`","symptom":"Pipe","status":"open"}\n) );
    _make_listing_tracker( $self, $ctl );
    my ( undef, $head0 ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $r = $self->verb_call( 'issue', 'list', 'confirm' );
    $self->true_or_die( $r->{exit} != 0, 'switch refuses unknown open rows #11/#12' );
    my $msg = $r->{out} . $r->{err};
    $self->match_or_die( $msg, qr/#11/, 'refusal names #11' );
    $self->match_or_die( $msg, qr/#12/, 'refusal names #12' );
    my ( undef, $head1 ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $head1, $head0, '.plans HEAD unchanged on refusal' );
    return 1;
} ## end sub test_switch_refuses_unknown_open_rows

sub test_switch_untracks_ledgers
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-ut-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    AAPP::Tests::write_text( "$ctl/list",
              qq({"id":"#10","sev":"Low","type":"CLI","date":"2026-09-01","location":"`a.sh`","symptom":"Pipe","status":"open"}\n)
            . qq({"id":"#11","sev":"Medium","type":"CORE","date":"2026-09-02","location":"`b.sh`","symptom":"Second","status":"open"}\n)
            . qq({"id":"#12","sev":"Low","type":"CORE","date":"2026-09-03","location":"`c.sh`","symptom":"Third","status":"open"}\n) );
    _make_listing_tracker( $self, $ctl );
    my $bad = $self->verb_call( 'issue', 'list' );
    my $ok  = $self->verb_call( 'issue', 'list', 'confirm' );
    $self->eq_or_die( $ok->{exit}, 0, 'confirm untracks ledgers: ' . $ok->{err} );
    my ( undef, $ls ) = AAPP::Git::run_git( { dir => '.plans' }, 'ls-files', 'ISSUES.md' );
    $self->eq_or_die( $ls // '', '', 'ISSUES.md untracked' );
    $self->true_or_die( -f '.plans/ISSUES.md', 'file stays on disk' );
    return 1;
} ## end sub test_switch_untracks_ledgers

sub _enable_tracker_mode
{
    my ( $self, $ctl ) = @_;
    AAPP::Tests::write_text( "$ctl/list",
              qq({"id":"#10","sev":"Low","type":"CLI","date":"2026-09-01","location":"`a.sh`","symptom":"Pipe","status":"open"}\n)
            . qq({"id":"#11","sev":"Medium","type":"CORE","date":"2026-09-02","location":"`b.sh`","symptom":"Second","status":"open"}\n)
            . qq({"id":"#12","sev":"Low","type":"CORE","date":"2026-09-03","location":"`c.sh`","symptom":"Third","status":"open"}\n) );
    _make_listing_tracker( $self, $ctl );
    $self->verb_call( 'issue', 'list', 'confirm' );
}

sub test_declined_log_refuses_with_record
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-dl-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    AAPP::Tests::write_text( "$ctl/decline_log", '1' );
    my $r = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'Declined' );
    $self->true_or_die( $r->{exit} != 0, 'declined log refused when tracker keeps record' );
    return 1;
}

sub test_no_ledger_in_commits_or_push
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-nl-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    my ( undef, $switch_sha ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $lr = $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'No ledger commit' );
    $self->eq_or_die( $lr->{exit}, 0, 'tracker log succeeds' );
    my ( undef, $sha ) = AAPP::Git::Refs::rev( 'HEAD', { short => 1 } );
    my $cr = $self->verb_call( 'issue', 'close', '12', 'sha', $sha, 'summary', 'Closed here.' );
    $self->eq_or_die( $cr->{exit}, 0, 'tracker close succeeds' );
    seed_plan( $self, 'P2-nl.md', 'P-2', status => '⚡ In Development', issue => '#11', target => 'a.sh', commits => "`$sha`" );
    my $dr = $self->verb_call( 'done', 'P-2' );
    $self->eq_or_die( $dr->{exit}, 0, 'done P-2 succeeds in tracker mode: ' . $dr->{out} . $dr->{err} );
    my $names = $self->ok_cmd( 'git', '-C', '.plans', 'log', '--name-only', '--format=', "$switch_sha..HEAD" )->{out};
    $self->true_or_die( $names !~ /(?:ISSUES\.md|issues_road_map\.md|000-issues-archive\.md)/, "no ledger files in .plans commits: $names" );
    my $ls = $self->ok_cmd( 'git', '-C', '.plans', 'ls-files', 'ISSUES.md', 'issues_road_map.md', 'done/000-issues-archive.md' )->{out};
    $self->eq_or_die( $ls, '', 'ledger files stay untracked in .plans' );
    my $st = $self->ok_cmd( 'git', '-C', '.plans', 'status', '--porcelain' )->{out};
    $self->eq_or_die( $st, '', '.plans working tree clean' );
    return 1;
} ## end sub test_no_ledger_in_commits_or_push

sub test_list_request_carries_limit_since_ids
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-lr-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    seed_plan( $self, 'P1-dep.md', 'P-1', issue => '#10' );
    AAPP::Tests::write_text( "$ctl/log", '' );
    $self->verb_call( 'issue', 'list' );
    my $log = AAPP::Tests::read_text("$ctl/log");
    $self->match_or_die( $log, qr/"open".*"limit".*"since".*"ids":\s*\[\s*"#10"\s*\]/s, 'carries open, limit, since and #10' );
    $self->true_or_die( $log !~ /#11|#12/, 'carries no other id' );
    return 1;
}

sub test_sync_updates_row_by_row
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-su-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    AAPP::Tests::write_text( "$ctl/list",
              qq({"id":"#10","sev":"High","type":"CLI","date":"2026-09-01","location":"`a.sh`","symptom":"Updated pipe","status":"open"}\n)
            . qq({"id":"#11","sev":"Medium","type":"CORE","date":"2026-09-02","location":"`b.sh`","symptom":"Second","status":"closed"}\n)
            . qq({"id":"#12","sev":"Low","type":"CORE","date":"2026-09-03","location":"`c.sh`","symptom":"Third","status":"open"}\n)
            . qq({"id":"#99","sev":"Low","type":"CLI","date":"2026-09-10","location":"`d.sh`","symptom":"Added row","status":"open"}\n) );
    my ($row12_before) = ( AAPP::Tests::read_text('.plans/ISSUES.md') =~ /^(\| #12 \|.*)$/m );
    $self->verb_call( 'issue', 'list' );
    my $after_txt = AAPP::Tests::read_text('.plans/ISSUES.md');
    $self->match_or_die( $after_txt, qr/Updated pipe/, 'updated #10' );
    $self->true_or_die( has_row(99) && has_archived(11), 'added #99, archived #11' );
    my ($row12_after) = ( $after_txt =~ /^(\| #12 \|.*)$/m );
    $self->eq_or_die( $row12_after, $row12_before, 'unchanged row #12 byte-identical' );
    return 1;
} ## end sub test_sync_updates_row_by_row

sub test_failed_sync_changes_nothing
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-fs-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    my $before      = AAPP::Tests::read_text('.plans/ISSUES.md');
    my $arch_before = AAPP::Tests::read_text('.plans/done/000-issues-archive.md');
    my $rm_before   = AAPP::Tests::read_text('.plans/issues_road_map.md');
    AAPP::Tests::write_text( "$ctl/fail.list", '1' );
    my $r = $self->verb_call( 'issue', 'list' );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'),                  $before,      'ISSUES.md byte-identical on failed sync' );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), $arch_before, 'archive byte-identical on failed sync' );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/issues_road_map.md'),         $rm_before,   'road map byte-identical on failed sync' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/\[ WARN\s+\].*failed on list/, 'warns on failed sync' );
    return 1;
} ## end sub test_failed_sync_changes_nothing

sub test_rows_cut_to_limit
{
    my ($self) = @_;
    sandbox( $self, roadmap => "# Board\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n### 🔺 Urgent\n### Normal\n### Low\n" );
    my $ctl = File::Temp::tempdir( 'aapp-cl-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_set( 'aapp.issueCacheMax',   '2' ) );
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_set( 'aapp.issueSyncWindow', '0' ) );
    AAPP::Tests::write_text( "$ctl/list",
              qq({"id":"#10","sev":"Low","type":"CLI","date":"2026-09-01","location":"`a.sh`","symptom":"Pipe","status":"open"}\n)
            . qq({"id":"#11","sev":"Medium","type":"CORE","date":"2026-09-02","location":"`b.sh`","symptom":"Second","status":"open"}\n)
            . qq({"id":"#12","sev":"Low","type":"CORE","date":"2026-09-03","location":"`c.sh`","symptom":"Third","status":"open"}\n) );
    $self->verb_call( 'issue', 'list' );
    my @rows = ( AAPP::Tests::read_text('.plans/ISSUES.md') =~ /^\| #[0-9]+/mg );
    $self->eq_or_die( scalar(@rows), 2, 'cut to issueCacheMax 2' );
    return 1;
} ## end sub test_rows_cut_to_limit

sub test_sync_window_counts_attempts
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-sw2-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    AAPP::Tests::write_text( "$ctl/log", '' );
    $self->verb_call('status');
    my $c1 =()= ( AAPP::Tests::read_text("$ctl/log") =~ /issue\.list/g );
    $self->verb_call('status');
    my $c2 =()= ( AAPP::Tests::read_text("$ctl/log") =~ /issue\.list/g );
    $self->eq_or_die( $c2, $c1, 'status inside window does not call provider again' );
    $self->verb_call( 'issue', 'list' );
    my $c3 =()= ( AAPP::Tests::read_text("$ctl/log") =~ /issue\.list/g );
    $self->true_or_die( $c3 > $c2, 'issue list always calls provider inside window' );

    unlink '.git/aapp_issue_sync';
    AAPP::Tests::write_text( "$ctl/log",       '' );
    AAPP::Tests::write_text( "$ctl/fail.list", '1' );
    $self->verb_call('status');
    my $f1 =()= ( AAPP::Tests::read_text("$ctl/log") =~ /issue\.list/g );
    $self->true_or_die( $f1 > 0, 'first status attempts sync even if it fails' );
    $self->verb_call('status');
    my $f2 =()= ( AAPP::Tests::read_text("$ctl/log") =~ /issue\.list/g );
    $self->eq_or_die( $f2, $f1, 'status inside window does not call provider after failed attempt' );
    return 1;
}

sub test_link_and_planned_derived_from_plans
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-lp2-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    seed_plan( $self, 'P1-lnk.md', 'P-1', issue => '#10' );
    unlink '.plans/ISSUES.md';
    $self->verb_call( 'issue', 'list' );
    $self->match_or_die(
        AAPP::Tests::read_text('.plans/ISSUES.md'),
        qr/\| #10 \|.*\[P-1\]\(.*P1-lnk\.md\).*Planned/s,
        'rebuilt with Planned and plan link from plan'
    );
    return 1;
} ## end sub test_link_and_planned_derived_from_plans

sub test_tracker_issue_blocks_plan
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-tb-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    seed_plan( $self, 'P1-tb.md', 'P-1', status => '🟥 BLOCKED', blocked => '#12 (was ⚡ In Development)' );
    my $r = $self->verb_call( 'issue', 'list' );
    $self->true_or_die( has_row(12), 'blocked issue fetched' );
    $self->match_or_die( $r->{out}, qr/#12/, 'blocked issue shows in issue list' );
    return 1;
}

sub test_list_inside_step_does_not_sync
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-in-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    AAPP::Tests::write_text( "$ctl/log", '' );
    my $before = AAPP::Tests::read_text('.plans/ISSUES.md');
    local $ENV{AAPP_PLUGIN_STEP} = 'issue.log';
    my $r = $self->verb_call( 'issue', 'list' );
    $self->eq_or_die( $r->{exit},                                 0,       'list inside step succeeds without re-syncing' );
    $self->eq_or_die( AAPP::Tests::read_text("$ctl/log"),         '',      'asks no provider inside step' );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), $before, 'writes no ledger inside step' );
    $self->match_or_die( $r->{out}, qr/#10/, 'shows issues already here' );
    return 1;
} ## end sub test_list_inside_step_does_not_sync

sub test_do_close_follows_the_code
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-dc-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    my $pf = seed_plan( $self, 'P1-dc.md', 'P-1', status => '🟥 BLOCKED', blocked => '#10 (was ⚡ In Development)' );
    AAPP::Tests::write_text( "$ctl/do", "issue close 10 sha deadbee\n" );
    $self->verb_call( 'issue', 'list' );
    $self->true_or_die( has_archived(10), 'do close archived #10' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Status' ), $BLOCKED,'stays blocked when sha absent' );
    my $st = $self->verb_call('status');
    $self->match_or_die( $st->{out}, qr/deadbee/, 'status names the commit it waits for' );
    return 1;
}

sub test_listed_closure_reaches_the_ledger
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-lc-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    my $pf = seed_plan( $self, 'P1-lc.md', 'P-1', status => '🟥 BLOCKED', blocked => '#10 (was ⚡ In Development)' );
    AAPP::Tests::write_text( "$ctl/list",
              qq({"id":"#10","sev":"Low","type":"CLI","date":"2026-09-01","location":"`a.sh`","symptom":"Pipe","status":"closed"}\n)
            . qq({"id":"#11","sev":"Medium","type":"CORE","date":"2026-09-02","location":"`b.sh`","symptom":"Second","status":"open"}\n)
            . qq({"id":"#12","sev":"Low","type":"CORE","date":"2026-09-03","location":"`c.sh`","symptom":"Third","status":"open"}\n) );
    $self->verb_call( 'issue', 'list' );
    $self->true_or_die( has_archived(10), 'closed issue archived' );
    $self->eq_or_die( AAPP::Tests::plan_value( $pf, 'Status' ), '⚡ In Development','resumes when closed without commit' );
    return 1;
} ## end sub test_listed_closure_reaches_the_ledger

sub test_do_abort_withdraws
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-da-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    AAPP::Tests::write_text( "$ctl/do", qq(issue abort 10 reason "Done upstream"\n) );
    $self->verb_call( 'issue', 'list' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), qr/\| #10 \|.*`aborted`/, 'do abort withdraws #10' );
    return 1;
}

sub test_abort_do_line_resolves_by_state
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my $ctl = File::Temp::tempdir( 'aapp-ds-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    AAPP::Tests::write_text( "$ctl/do", "issue abort 10\n" );
    $self->verb_call( 'issue', 'list' );
    $self->true_or_die( !-f '.plans/current/fix-10.md' && has_row(10), 'the do line ends the open fix, the issue stays' );
    AAPP::Tests::write_text( "$ctl/do", qq(issue abort 10 reason "Done upstream"\n) );
    $self->verb_call( 'issue', 'list' );
    $self->true_or_die( has_archived(10), 'with no fix open, the do line withdraws the issue' );
    return 1;
}

sub test_do_issue_log_refused
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-dl2-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    AAPP::Tests::write_text( "$ctl/do", "issue log Low CLI \"Forbidden\"\nissue abort 10 reason \"After\"\n" );
    my $r = $self->verb_call( 'issue', 'list' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/refus|forbidden|issue log/i, 'do issue log refusal reported' );
    $self->true_or_die( AAPP::Tests::read_text('.plans/ISSUES.md') !~ /Forbidden/, 'refused do issue log writes no row' );
    $self->true_or_die( has_archived(10),                                          'line after refused do issue log still runs' );
    return 1;
}

sub test_text_fetched_at_fix_not_sync
{
    my ($self) = @_;
    sandbox($self);
    my $ctl = File::Temp::tempdir( 'aapp-fn-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    _enable_tracker_mode( $self, $ctl );
    $self->verb_call( 'issue', 'queue', '10' );
    AAPP::Tests::write_text( "$ctl/fix_note", qq({"status":"ok","description":"FROM_PROVIDER_FIX"}\n) );
    my $fx = $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( $fx->{exit}, 0, 'fix 10 succeeds: ' . $fx->{err} );
    $self->match_or_die( $fx->{out}, qr/FROM_PROVIDER_FIX/, 'description fetched at fix' );
    return 1;
}

# ------------------------------------------------------------------------------
# Note Filter (P-80) & Limits (P-82)
# ------------------------------------------------------------------------------

sub test_no_filter_shows_stored_note { return test_handover_block(@_); }

sub test_filtered_text_is_shown
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'note', 'RAW_SECRET', 'Filter test' );
    $self->verb_call( 'issue', 'queue', '13' );
    write_plugin( 'aapp-issue-note-filter', qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"ok","note":"REDACTED_TEXT"}'\n} );
    my $fx = $self->verb_call( 'issue', 'fix', '13' );
    $self->match_or_die( $fx->{out}, qr/REDACTED_TEXT/, 'shows filtered text' );
    $self->true_or_die( $fx->{out} !~ /RAW_SECRET/, 'raw text not shown' );
    return 1;
}

sub test_stored_note_untouched
{
    my ($self) = @_;
    test_filtered_text_is_shown($self);
    write_plugin( 'aapp-issue-note-filter', qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"declined"}'\n} );
    my $ln = $self->verb_call( 'issue', 'list', 'note', '13' );
    $self->match_or_die( $ln->{out}, qr/RAW_SECRET/, 'stored note untouched' );
    return 1;
}

sub test_filter_runs_for_issue_list
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'note', 'RAW_1', 'Filter list' );
    write_plugin( 'aapp-issue-note-filter', qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"ok","note":"FILTERED_1"}'\n} );
    my $ln = $self->verb_call( 'issue', 'list', 'note', '13' );
    $self->match_or_die( $ln->{out}, qr/FILTERED_1/, 'filter runs for issue list note' );
    return 1;
}

sub test_declined_shows_note_unchanged
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'note', 'ORIG_TEXT', 'Declined filter' );
    write_plugin( 'aapp-issue-note-filter', qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"declined"}'\n} );
    my $ln = $self->verb_call( 'issue', 'list', 'note', '13' );
    $self->match_or_die( $ln->{out}, qr/ORIG_TEXT/, 'declined shows unchanged note' );
    return 1;
}

sub test_failure_withholds_note
{
    my ($self) = @_;
    sandbox($self);
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_set( 'aapp.pluginTimeout', '1' ) );
    $self->verb_call( 'issue', 'log', 'Low', 'CLI', 'file', 'a.sh', 'note', 'WITHHELD', 'Fail filter' );
    $self->verb_call( 'issue', 'queue', '13' );
    my @modes = (
        [ 'exit 3',  "#!/bin/sh\nexit 3\n" ],
        [ 'failed',  "#!/bin/sh\ncat >/dev/null\necho '{\"status\":\"failed\"}'\n" ],
        [ 'no-note', "#!/bin/sh\ncat >/dev/null\necho '{\"status\":\"ok\"}'\n" ],
        [ 'timeout', "#!/bin/sh\nsleep 2\n" ],
    );

    for my $m (@modes) {
        my ( $label, $script ) = @{$m};
        write_plugin( 'aapp-issue-note-filter', $script );
        my $fx = $self->verb_call( 'issue', 'fix', '13' );
        $self->eq_or_die( $fx->{exit}, 0, "fix still opens on filter $label" );
        $self->true_or_die( ( $fx->{out} . $fx->{err} ) !~ /WITHHELD/, "raw note withheld on filter $label" );
        $self->match_or_die( $fx->{out} . $fx->{err}, qr/filter/i, "diagnostic mentions filter failure on $label" );
        $self->verb_call( 'issue', 'abort', '13' );
    }
    return 1;
} ## end sub test_failure_withholds_note

sub test_filter_runs_for_provider_note
{
    my ($self) = @_;
    sandbox($self);
    write_plugin( 'aapp-issue-tracker',
        qq{#!/bin/sh\ncat >/dev/null\nif [ "\$AAPP_PLUGIN_STEP" = issue.fix ]; then echo '{"status":"ok","description":"PROV_RAW"}'; else echo '{"status":"ok"}'; fi\n}
    );
    write_plugin( 'aapp-issue-note-filter', qq{#!/bin/sh\ncat >/dev/null\necho '{"status":"ok","note":"PROV_CLEAN"}'\n} );
    my $fx = $self->verb_call( 'issue', 'fix', '10' );
    $self->match_or_die( $fx->{out}, qr/PROV_CLEAN/, 'filter runs on provider description' );
    return 1;
}

sub test_close_refuses_over_file_limit
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10', 'file', 'b.sh', 'file', 'c.sh', 'file', 'd.sh', 'reason', 'r' );
    my $wt = '.workspace/fix-10';
    for my $f (qw(a.sh b.sh c.sh d.sh)) { AAPP::Tests::write_text( "$wt/$f", "$f=2\n" ); }
    $self->git_or_die( 'st', AAPP::Git::Index::stage( [qw(a.sh b.sh c.sh d.sh)], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Big.', 'fix: 4 files (#10)' ); } );
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->true_or_die( $cl->{exit} != 0 && has_row(10), 'refused over 4 files' );
    return 1;
}

sub test_close_refuses_over_line_limit
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", join( '', map { "line $_\n" } 1 .. 35 ) );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Big lines.', 'fix: 35 lines (#10)' ); } );
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->true_or_die( $cl->{exit} != 0 && has_row(10), 'refused over line limit' );
    return 1;
}

sub test_limits_are_configurable
{
    my ($self) = @_;
    sandbox($self);
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_set( 'aapp.fixMaxLines', '0' ) );
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", join( '', map { "line $_\n" } 1 .. 35 ) );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Unlimited.', 'fix: 35 lines (#10)' ); } );
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->eq_or_die( $cl->{exit}, 0, '0 disables line limit: ' . $cl->{err} );
    return 1;
}

sub test_added_file_needs_a_reason
{
    my ($self) = @_;
    sandbox($self);
    my $bad = $self->verb_call( 'issue', 'fix', '10', 'file', 'd.sh' );
    $self->true_or_die( $bad->{exit} != 0, 'added file without reason refused' );
    my $ok = $self->verb_call( 'issue', 'fix', '10', 'file', 'd.sh', 'reason', 'Needed for test' );
    $self->eq_or_die( $ok->{exit}, 0, 'added file with reason succeeds: ' . $ok->{err} );
    $self->match_or_die( AAPP::Tests::read_text('.plans/current/fix-10.md'), qr/Needed for test/, 'reason in mini plan' );
    my $note = $self->verb_call( 'issue', 'list', 'note', '10' );
    $self->match_or_die( $note->{out}, qr/Needed for test/, 'reason recorded as issue note' );
    return 1;
}

sub test_fix_one_reason_for_its_files
{
    my ($self) = @_;
    sandbox($self);
    my $r = $self->verb_call( 'issue', 'fix', '10', 'reason', 'Both callers', 'file', 'c.sh', 'file', 'd.sh' );
    $self->eq_or_die( $r->{exit}, 0, 'one reason for two files: ' . $r->{err} );
    my $mp = AAPP::Tests::read_text('.plans/current/fix-10.md');
    $self->match_or_die( $mp, qr/`c\.sh` -> Both callers/,  'the first file carries the reason' );
    $self->match_or_die( $mp, qr/`d\.sh` -> Both callers/, 'the second file carries the reason' );
    my $note = $self->verb_call( 'issue', 'list', 'note', '10' );
    $self->match_or_die( $note->{out}, qr/file c\.sh, d\.sh: Both callers/, 'one note names both files' );
    my $alone = $self->verb_call( 'issue', 'fix', '11', 'reason', 'No file' );
    $self->true_or_die( $alone->{exit} != 0, 'a reason without a file is refused' );
    return 1;
}

sub test_close_refuses_undeclared_file
{
    my ($self) = @_;
    sandbox($self);
    $self->verb_call( 'issue', 'fix', '10' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/d.sh", "d=undecl\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['d.sh'], { dir => $wt } ) );
    $self->git_or_die( 'cm', AAPP::Git::Index::commit( 'fix: undecl (#10)', { dir => $wt, hooks => 0 } ) );
    my ( undef, $fsha ) = AAPP::Git::Refs::short( 'HEAD', { dir => $wt } );
    AAPP::Tests::plan_set( '.plans/current/fix-10.md', Changelog => 'Fixed: u', Commits => "`$fsha`" );
    $self->git_or_die( 'stp', AAPP::Git::Index::stage( ['current/fix-10.md'], { dir => '.plans' } ) );
    $self->git_or_die( 'cmp', AAPP::Git::Index::commit( 'cl', { dir => '.plans', hooks => 0 } ) );
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->true_or_die( $cl->{exit} != 0, 'undeclared file refused at close' );
    $self->match_or_die( $cl->{out} . $cl->{err}, qr/d\.sh/, 'names undeclared file' );
    return 1;
} ## end sub test_close_refuses_undeclared_file

sub test_collision_notice
{
    my ($self) = @_;
    sandbox($self);
    seed_plan( $self, 'P1-col.md', 'P-1' );
    my $fx = $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( $fx->{exit}, 0, 'fix opens with collision notice' );
    $self->match_or_die( $fx->{out} . $fx->{err}, qr/P-1/, 'names colliding active plan' );
    return 1;
}

sub test_collision_by_pattern
{
    my ($self) = @_;
    sandbox($self);
    seed_plan( $self, 'P1-col.md', 'P-1', target => '*.sh' );
    my $fx = $self->verb_call( 'issue', 'fix', '10' );
    $self->eq_or_die( $fx->{exit}, 0, 'fix opens' );
    $self->match_or_die( $fx->{out} . $fx->{err}, qr/P-1 in development also lists a\.sh/, 'fix names the plan whose pattern covers the file' );
    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=2\n" );
    $self->git_or_die( 'st', AAPP::Git::Index::stage( ['a.sh'], { dir => $wt } ) );
    $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'Fixed a.', 'fix: a (#10)' ); } );
    my $cl = $self->verb_call( 'issue', 'close', '10' );
    $self->eq_or_die( $cl->{exit}, 0, 'close succeeds', $cl->{out} . $cl->{err} );
    $self->match_or_die( $cl->{out} . $cl->{err}, qr/P-1 also lists a\.sh/, 'close names it and the fixed file' );
    return 1;
}

sub test_collision_refuse_setting
{
    my ($self) = @_;
    sandbox($self);
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_set( 'aapp.fixCollision', 'refuse' ) );
    seed_plan( $self, 'P1-col.md', 'P-1' );
    my $bad = $self->verb_call( 'issue', 'fix', '10' );
    $self->true_or_die( $bad->{exit} != 0, 'refuses on fixCollision=refuse' );
    my $ok = $self->verb_call( 'issue', 'fix', '10', 'force' );
    $self->eq_or_die( $ok->{exit}, 0, 'force overrides collision refusal' );
    return 1;
}

sub test_blocked_plan_is_no_collision
{
    my ($self) = @_;
    sandbox($self);
    seed_plan( $self, 'P1-blk.md', 'P-1' );
    bind_plan( $self, 'P-1' );
    $self->verb_call( 'issue', 'hotfix', 'file', 'a.sh', 'Own target' );
    $self->git_or_die( 'cfg', AAPP::Git::Config::config_set( 'aapp.fixCollision', 'refuse' ) );
    my $fx = $self->verb_call( 'issue', 'fix', 'next-blocker' );
    $self->eq_or_die( $fx->{exit}, 0, 'blocker fix is not a collision' );
    $self->verb_call( 'issue', 'abort', '13' );

    my $log = $self->verb_call( 'issue', 'log', 'Medium', 'CORE', 'file', 'a.sh', 'Unrelated fix' );
    my ($un) = ( $log->{out} . $log->{err} ) =~ /#([0-9]+)/;
    $self->verb_call( 'issue', 'queue', $un );
    my $hit = $self->verb_call( 'issue', 'fix', $un );
    $self->true_or_die( $hit->{exit} != 0, 'unrelated fix collides with halted (was ⚡) plan' );
    return 1;
}

sub test_protected_file_refused
{
    my ($self) = @_;
    sandbox($self);
    my ( undef, $before ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    my $r = $self->verb_call( 'issue', 'fix', '10', 'file', '.githooks/pre-commit', 'reason', 'hack' );
    $self->true_or_die( $r->{exit} != 0, 'protected file refused' );
    my ( undef, $after ) = AAPP::Git::Refs::rev( 'HEAD', { dir => '.plans' } );
    $self->eq_or_die( $after, $before, 'nothing written on protected file refusal' );
    $self->true_or_die( !-f '.plans/current/fix-10.md', 'no mini plan created' );
    return 1;
}

sub test_close_rebase_conflict_names_commands
{
    my ($self) = @_;
    sandbox($self);
    $self->eq_or_die( $self->verb_call( 'issue', 'fix', '10' )->{exit}, 0, 'open fix' );
    fix_commit( $self, 10, 'fixed' );
    $self->commit_in( '.', 'a.sh', "a=main\n", 'main edits a.sh' );
    my $tips = sub { return $self->ok_cmd( 'git', 'rev-parse', 'main', 'fix/10' )->{out}; };
    my $old  = $tips->();

    my $r = $self->verb_call( 'issue', 'close', '10' );
    $self->true_or_die( $r->{exit} != 0, 'a conflicting landing is refused', $r->{out} . $r->{err} );
    my @steps = ( 'main edits a.sh', 'git -C .workspace/fix-10 rebase main', 'git -C .workspace/fix-10 rebase --continue', "'aapp issue close 10' again" );
    foreach my $part (@steps) {
        $self->true_or_die( index( $r->{err}, $part ) >= 0, "the refusal names: $part", $r->{err} );
    }
    $self->eq_or_die( $tips->(), $old, 'the fix branch and the parent are unchanged' );
    $self->true_or_die( !$self->lib_call( 'rebase', 'in_progress', Cwd::getcwd() . '/.workspace/fix-10' )->{ret}[0], 'no rebase waits' );

    $self->fail_cmd( 'git', '-C', '.workspace/fix-10', 'rebase', 'main' );
    AAPP::Tests::write_text( '.workspace/fix-10/a.sh', "a=both\n" );
    $self->ok_cmd( 'git', '-C', '.workspace/fix-10', 'add', 'a.sh' );
    $self->ok_cmd( 'git', '-c', 'core.editor=true', '-C', '.workspace/fix-10', 'rebase', '--continue' );
    $r = $self->verb_call( 'issue', 'close', '10' );
    $self->eq_or_die( $r->{exit}, 0, 'the commands followed, close lands: ' . $r->{out} . $r->{err} );
    $self->eq_or_die( AAPP::Tests::read_text('a.sh'), "a=both\n", 'the resolution is on main' );
    return 1;
}

sub test_close_runs_pre_done_after_rebase
{
    my ($self) = @_;
    sandbox($self);
    $self->eq_or_die( $self->verb_call( 'issue', 'fix', '10' )->{exit}, 0, 'open fix' );

    my $wt = '.workspace/fix-10';
    AAPP::Tests::write_text( "$wt/a.sh", "a=fixed\n" );
    $self->ok_cmd( 'git', '-C', $wt, 'add', 'a.sh' );
    my $c = $self->in_dir( $wt, sub { return $self->verb_call( 'commit', 'changelog', 'fix a.sh', 'fix: a (#10)' ); } );
    $self->eq_or_die( $c->{exit}, 0, 'commit fix: ' . $c->{err} );

    my $cap  = Cwd::getcwd() . '/.git/predone-fix.json';
    my $veto = Cwd::getcwd() . '/.git/predone-veto';
    File::Path::make_path('.agents/hooks');
    AAPP::Tests::write_text( '.agents/hooks/fix-gate.sh', "#!/usr/bin/env bash\ncat > '$cap'\n[ ! -f '$veto' ]\n" );
    chmod( 0755, '.agents/hooks/fix-gate.sh' );
    my $hh = $self->verb_call( 'hooks', 'hash', '.agents/hooks/fix-gate.sh', 'event', 'pre-done', 'timeout', '10', 'mode', 'gate' );
    AAPP::Tests::write_text( '.agents/skills/aapp-hooks/registry.tsv', $hh->{out} );

    my $parent_before = $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
    AAPP::Tests::write_text( $veto, '1' );
    my $cl1 = $self->verb_call( 'issue', 'close', '10' );
    $self->true_or_die( $cl1->{exit} != 0, 'pre-done veto refuses issue close' );
    my $payload = AAPP::Tests::read_text($cap);
    $self->match_or_die( $payload, qr/"type":\s*"miniplan"/, 'pre-done payload carries type miniplan' );
    $self->match_or_die( $payload, qr/"files":\s*\[[^\]]*"a\.sh"/, 'pre-done payload carries changed file' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r, $parent_before, 'parent branch untouched on veto' );

    unlink($veto);
    my $cl2 = $self->verb_call( 'issue', 'close', '10' );
    $self->eq_or_die( $cl2->{exit}, 0, 'issue close succeeds when pre-done passes: ' . $cl2->{err} );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
