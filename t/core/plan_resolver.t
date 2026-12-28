package AAPP::T::Core::PlanResolver;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_NOT_FOUND);
use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/core/plan_resolver.md. Run alone: prove -l t/core/plan_resolver.t

our $P13 = '.plans/current/P13-plan-ids-and-shorthand-resolution.md';

# Usage     : fixture($self)
# Purpose   : A repository on main with two current plans and one archived plan.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_repo();
    $self->ok_cmd( 'git', 'branch', '-M', 'main' );
    File::Path::make_path( '.plans/current', '.plans/done' );
    AAPP::Tests::plan_hand_edit( '.plans/current/P9-guard-path-authorization.md',
        loose_plan( '🗺️ Plan P-9: Guard Path Authorization', [ 'Plan ID', 'P-9' ], [ 'Status', '🟣 Under Review' ], [ 'lib/guard.sh', 'Guard updates.' ] ) );
    AAPP::Tests::plan_hand_edit( $P13,
        loose_plan( '🗺️ Plan P-13: Plan IDs and Shorthand Resolution', [ 'Plan ID', 'P-13' ], [ 'Status', '🔷 Frozen' ], [ 'lib/plan_resolver.sh', 'Resolver engine.' ] ) );
    AAPP::Tests::plan_hand_edit( '.plans/done/plan-feature-aapp-slash-commands.md', loose_plan( '🗺️ Plan: Universal Slash Commands', [ 'Plan ID', 'P-7' ], [ 'Status', '✅ Done' ] ) );
    return 1;
}

# Usage     : my $text = loose_plan('🗺️ Plan P-9: x', [ 'Plan ID', 'P-9' ], [ 'Status', '…' ], [ 'lib/x.sh', 'why' ])
# Purpose   : A hand-written plan: a title (or none, when undef), field lines, the plan template's protocol
#             lines after a title and, when a path is given, a Target Files list with no section heading,
#             each line rendered by AAPP::Doc::Targets.
# Returns   : The text.
sub loose_plan
{
    my ( $title, @rest ) = @_;
    my @lines = defined $title ? ("# $title") : ();
    foreach my $item (@rest) {
        if ( $item->[0] =~ m{[./]} ) {
            push @lines, '', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => $item->[0], why => $item->[1] } );
        } else {
            push @lines, AAPP::Tests::field_line( @{$item} );
        }
    }
    if ( defined $title ) {
        my $at = ( grep { $lines[$_] eq '' } 0 .. $#lines )[0] // scalar(@lines);
        splice( @lines, $at, 0, AAPP::Tests::protocol_seed('plan') );
    }
    return join( '', map {"$_\n"} @lines );
}

# Usage     : issue_ledgers()
# Purpose   : Active ids #93 and #76, archived #91 and #97.
# Returns   : 1
sub issue_ledgers
{
    AAPP::Tests::write_text( '.plans/ISSUES.md', <<'EOF' );
| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #93 | `Low` | `CLI` | 2026-09-28 | `a` | top by priority |  | 🟡 `Incubated` |
| #76 | `Low` | `CLI` | 2026-09-21 | `b` | bottom row, lower id |  | 🟡 `Incubated` |
EOF
    AAPP::Tests::write_text( '.plans/done/000-issues-archive.md', <<'EOF' );
| # | Sev | Type | Date Opened | Location | Symptom / Problem | Date Resolved | Target Commit / Release | Plan / Resolution Summary |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #91 | `Low` | `CORE` | 2026-09-28 | `c` | an old defect | 2026-09-28 | `0000000` | archived |
| #97 | `Low` | `CORE` | 2026-09-28 | `d` | the newest defect | 2026-09-28 | `0000000` | highest id is archived |
EOF
    return 1;
}

# Usage     : my $r = plan_call($self, $function, @args) / health_call(...)
# Purpose   : An AAPP::Plan or AAPP::Health function in the test's repository.
# Returns   : { exit, out, err, ret }.
sub plan_call   { my ( $self, @call ) = @_; return $self->lib_call( 'plan',   @call ); }
sub health_call { my ( $self, @call ) = @_; return $self->lib_call( 'health', @call ); }

# Usage     : my $path = resolve($self, $query, $verb, $scope)
# Purpose   : The plan path resolve_plan_path finds, or undef.
# Returns   : The path.
sub resolve
{
    my ( $self, $query, $verb, $scope ) = @_;
    my $ret = plan_call( $self, 'resolve_plan_path', $query, $verb // 'inspect', $scope // 'current', $self->{dir} )->{ret};
    return $ret->[0] == RETURN_OK ? $ret->[1] : undef;
}

# Usage     : my $n = violations($self, $check, @args)
# Purpose   : The violation lines of a planning health check (0: it passes; warnings and notes pass).
# Returns   : The count.
sub violations
{
    my ( $self, $check, @args ) = @_;
    my ( $rc, $message ) = @{ health_call( $self, $check, @args )->{ret} };
    return $rc == RETURN_FAIL ? scalar( split( /\n/, $message ) ) : 0;
}

# Usage     : my ($rc, $message) = resolved($self, $query, $scope)
# Purpose   : What resolve_plan_path answers for a read-only query in a scope.
# Returns   : The return code and the path or message.
sub resolved
{
    my ( $self, $query, $scope ) = @_;
    return @{ plan_call( $self, 'resolve_plan_path', $query, 'inspect', $scope, $self->{dir} )->{ret} };
}

# Usage     : my $row = plan_row('P-7', 'P7-x.md')
# Purpose   : A plan ledger row: the id, the linked file (as the row links it), the rest fixed.
# Returns   : The row line.
sub plan_row
{
    my ( $pid, $link ) = @_;
    my $name = $link =~ s{.*/}{}r;
    return "| 2026-12-01 | `$pid` | [`$name`]($link) | none | `abc1234` | A plan |";
}

# Usage     : archive_ledger(@rows)
# Purpose   : The archive ledger in the kit's layout, its plan rows under Current Unreleased Cycle.
# Returns   : 1
sub archive_ledger
{
    my (@rows) = @_;
    AAPP::Tests::write_text( '.plans/done/000-archive-ledger.md', join( "\n",
        '# 🏛️ Archival Ledger', '', '## 🏷️ Shipped Releases',
        '| Release | Release Date | Tag Ledger | Plans | Issues | Verification Commit | Impact Summary |',
        '| :--- | :--- | :--- | :---: | :---: | :--- | :--- |', '', '## ⚡ Current Unreleased Cycle',
        '| Date Completed | Plan ID | Plan File | Target Issue | Verification Commit | Impact Summary (Repo-Relative) |',
        '| :--- | :--- | :--- | :--- | :--- | :--- |', @rows, '' ) );
    return 1;
}

# Usage     : release_ledger('v1.0.0', @rows)
# Purpose   : A release's ledger and its plans folder, with its plan rows (linked as plans/<file>).
# Returns   : 1
sub release_ledger
{
    my ( $tag, @rows ) = @_;
    File::Path::make_path(".plans/release/$tag/plans");
    AAPP::Tests::write_text( ".plans/release/$tag/000-archive-ledger.md", join( "\n",
        "# 🏛️ Archival Ledger ($tag)", '',
        '| Date Completed | Plan ID | Plan File | Target Issue | Verification Commit | Impact Summary (Repo-Relative) |',
        '| :--- | :--- | :--- | :--- | :--- | :--- |', @rows, '' ) );
    return 1;
}

sub test_resolve_exact_path_and_filename
{
    my ($self) = @_;
    $self->eq_or_die( resolve( $self, $P13 ),                                         $P13, 'a relative path' );
    $self->eq_or_die( resolve( $self, 'P13-plan-ids-and-shorthand-resolution.md' ),   $P13, 'a bare file name' );
    return 1;
}

sub test_resolve_numeric_id_forms
{
    my ($self) = @_;
    $self->eq_or_die( resolve( $self, $_ ), $P13, "query $_" ) for qw(P-13 p-13 P13 p13 13 P013 P-013);
    return 1;
}

sub test_resolve_slug_substring
{
    my ($self) = @_;
    $self->eq_or_die( resolve( $self, 'guard-path' ), '.plans/current/P9-guard-path-authorization.md', 'a slug' );
    return 1;
}

sub test_resolve_refuses_issue_reference
{
    my ($self) = @_;
    my $r = plan_call( $self, 'resolve_plan_path', '#13', 'freeze', 'current', $self->{dir} );
    $self->true_or_die( $r->{ret}[0] != RETURN_OK, '#13 is refused' );
    $self->match_or_die( $r->{ret}[1], qr/'#13' is an issue reference/, 'as an issue reference' );
    $self->match_or_die( $r->{ret}[1], qr/Did you mean P-13\?/,         'suggesting P-13' );
    return 1;
}

sub test_resolve_refuses_empty_query_on_transitions
{
    my ($self) = @_;
    foreach my $verb (qw(freeze done)) {
        my $r = plan_call( $self, 'resolve_plan_path', '', $verb, 'current', $self->{dir} );
        $self->true_or_die( $r->{ret}[0] != RETURN_OK, "an empty query is refused for $verb" );
        $self->match_or_die( $r->{ret}[1], qr/^Name the plan for '$verb'/, "the refusal for $verb" );
    }
    return 1;
}

sub test_resolve_refuses_unreadable_plan
{
    my ($self) = @_;
    open( my $fh, '>:raw', $P13 ) or die "Cannot write $P13: $!";
    print {$fh} "# Plan P-13\n\xff\xfe\n";
    close($fh);
    my $r = plan_call( $self, 'resolve_plan_path', 'P-13', 'inspect', 'current', $self->{dir} );
    $self->true_or_die( $r->{ret}[0] != RETURN_OK, 'an unreadable plan is refused' );
    $self->match_or_die( $r->{ret}[1], qr/\Q$P13\E is not valid UTF-8/, "with Doc's message" );
    return 1;
}

sub test_mini_plans_are_not_plans
{
    my ($self) = @_;
    AAPP::Tests::plan_hand_edit( '.plans/current/fix-98.md', loose_plan( undef, [ 'Plan ID', '#98' ], [ 'Target Issue', '#98' ], [ 'Status', '⚡ In Development' ] ) );
    $self->true_or_die( ( resolve( $self, 'fix' ) // '' ) ne '.plans/current/fix-98.md', 'the resolver does not pick fix-98.md' );
    my $r = health_call( $self, 'check_pair4_plan_id_integrity', $self->{dir} );
    $self->true_or_die( $r->{ret}[1] !~ /fix-98/, 'pair 4 does not name fix-98.md' );
    return 1;
}

sub test_plan_counter_peek_and_allocate
{
    my ($self) = @_;
    my $id = sub { my $ret = plan_call( $self,@_ )->{ret}; return $ret->[0] == RETURN_OK ? $ret->[1] : 'refused' };
    my $counter = sub { $self->run_cmd( 'git', 'config', '--get', 'aapp.planId' )->{out} =~ s/\s+$//r };
    $self->eq_or_die( $id->('next_plan_id'), 'P-1', 'unset: P-1' );
    $self->ok_cmd( 'git', 'config', 'aapp.planId', '25' );
    $self->eq_or_die( $id->('next_plan_id') . ' ' . $id->('next_plan_id') . ' ' . $counter->(), 'P-25 P-25 25', 'peeking twice leaves the counter' );
    $self->eq_or_die( plan_call( $self, 'next_plan_id' )->{err}, '', 'peeking prints nothing' );
    $self->eq_or_die( $id->('allocate_plan_id'), 'P-25', 'allocate' );
    $self->eq_or_die( $counter->(),              '26',   'the counter after allocating' );
    $self->eq_or_die( $id->('allocate_plan_id'), 'P-26', 'allocate again' );
    $self->ok_cmd( 'git', 'config', 'aapp.planId', 'corrupt' );
    $self->eq_or_die( $id->('allocate_plan_id'), 'refused', 'a corrupt counter refuses allocating' );
    $self->eq_or_die( $counter->(),              'corrupt', 'and is left as it is' );
    $self->eq_or_die( $id->('next_plan_id'),     'refused', 'a corrupt counter refuses peeking' );
    return 1;
}

sub test_normalize_plan_id
{
    my ($self) = @_;
    $self->eq_or_die( plan_call( $self, 'normalize_plan_id', 'P-42' )->{ret}[1], 'P-42', 'P-42' );
    $self->eq_or_die( plan_call( $self, 'normalize_plan_id', '42' )->{ret}[1],   'P-42', '42' );
    $self->true_or_die( plan_call( $self, 'normalize_plan_id', 'not-an-int' )->{ret}[0] != RETURN_OK, 'a non-integer is refused' );
    $self->true_or_die( plan_call( $self, 'normalize_plan_id', '' )->{ret}[0] != RETURN_OK,           'empty is refused' );
    return 1;
}

sub test_plan_id_provider
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'config', 'aapp.planId', '30' );
    $self->eq_or_die( plan_call( $self, 'allocate_plan_id' )->{ret}[1], 'P-30', 'no provider: local counter used' );

    my $prov_dir = '.agents/skills/aapp-planid';
    File::Path::make_path($prov_dir);

    # 1. Provider returns string ID {"id": "P-88"}
    my $script = <<"EOF";
#!/bin/sh
cat > planid.stdin
echo '{"id": "P-88", "extra": {"k": 1}}'
EOF
    AAPP::Tests::write_text( "$prov_dir/run", $script );
    chmod( 0755, "$prov_dir/run" );

    $self->eq_or_die( plan_call( $self, 'allocate_plan_id' )->{ret}[1], 'P-88', 'provider string id accepted' );
    $self->eq_or_die( $self->run_cmd( 'git', 'config', '--get', 'aapp.planId' )->{out} =~ s/\s+$//r, '89', 'counter ratchets past issued id' );
    my $stdin_content = do { open( my $fh, '<', 'planid.stdin' ); local $/; my $c = <$fh>; close($fh); $c // '' };
    my ( $env_ok, $env_data ) = AAPP::JSON::decode($stdin_content);
    $self->true_or_die( $env_ok && ref($env_data) eq 'HASH' && $env_data->{event} eq 'plan.allocate', 'plan.allocate event in envelope' );
    $self->true_or_die( $env_ok && ref($env_data->{extra}) eq 'HASH' && !keys %{$env_data->{extra}}, 'envelope carries reserved extra' );

    # 2. Bare integer id accepted
    AAPP::Tests::write_text( "$prov_dir/run", "#!/bin/sh\necho '{\"id\": 90}'\n" );
    chmod( 0755, "$prov_dir/run" );
    $self->eq_or_die( plan_call( $self, 'allocate_plan_id' )->{ret}[1], 'P-90', 'bare integer id accepted' );
    $self->eq_or_die( $self->run_cmd( 'git', 'config', '--get', 'aapp.planId' )->{out} =~ s/\s+$//r, '91', 'counter ratchets past 90' );

    # 3. Plain text response rejected
    AAPP::Tests::write_text( "$prov_dir/run", "#!/bin/sh\necho P-91\n" );
    chmod( 0755, "$prov_dir/run" );
    my $r_plain = plan_call( $self, 'allocate_plan_id' );
    $self->true_or_die( $r_plain->{ret}[0] != RETURN_OK, 'plain-text response rejected' );
    $self->match_or_die( $r_plain->{ret}[1], qr/Provider must print \{"id": \.\.\.\}/, 'plain text diagnostic' );

    # 4. Error text shown on failure
    AAPP::Tests::write_text( "$prov_dir/run", "#!/bin/sh\necho '{\"error\": \"authority offline\"}'\nexit 1\n" );
    chmod( 0755, "$prov_dir/run" );
    my $r_err = plan_call( $self, 'allocate_plan_id' );
    $self->true_or_die( $r_err->{ret}[0] != RETURN_OK, 'failing provider is fatal' );
    $self->match_or_die( $r_err->{ret}[1], qr/authority offline/, 'provider error text shown' );

    # 5. Failing provider without error text: no local fallback
    AAPP::Tests::write_text( "$prov_dir/run", "#!/bin/sh\nexit 3\n" );
    chmod( 0755, "$prov_dir/run" );
    my $r_fail = plan_call( $self, 'allocate_plan_id' );
    $self->true_or_die( $r_fail->{ret}[0] != RETURN_OK, 'failing provider without json error is fatal' );
    $self->eq_or_die( $self->run_cmd( 'git', 'config', '--get', 'aapp.planId' )->{out} =~ s/\s+$//r, '91', 'no local fallback on failure' );

    # 6. Malformed id rejected
    AAPP::Tests::write_text( "$prov_dir/run", "#!/bin/sh\necho '{\"id\": \"not-a-number\"}'\n" );
    chmod( 0755, "$prov_dir/run" );
    my $r_mal = plan_call( $self, 'allocate_plan_id' );
    $self->true_or_die( $r_mal->{ret}[0] != RETURN_OK, 'malformed id rejected' );
    $self->match_or_die( $r_mal->{ret}[1], qr/must return an integer id/, 'malformed id diagnostic' );

    File::Path::remove_tree('.agents');
    unlink('planid.stdin');
    $self->ok_cmd( 'git', 'config', '--unset', 'aapp.planId' );
    return 1;
}

sub test_pair4_plan_id_integrity
{
    my ($self) = @_;
    $self->eq_or_die( violations( $self, 'check_pair4_plan_id_integrity', $self->{dir} ), 0, 'unique ids pass' );
    AAPP::Tests::plan_hand_edit( '.plans/current/P9-duplicate.md', loose_plan( '🗺️ Plan: Duplicate Test', [ 'Plan ID', 'P-9' ], [ 'Status', '🟣 Under Review' ] ) );
    $self->true_or_die( violations( $self, 'check_pair4_plan_id_integrity', $self->{dir} ) > 0, 'a duplicate is refused' );
    return 1;
}

sub test_pair5_self_protection
{
    my ($self) = @_;
    $self->eq_or_die( violations( $self, 'check_pair5_target_files_self_protection', $self->{dir} ), 0, 'safe targets pass' );
    AAPP::Tests::plan_write(
        '.plans/current/P99-bad-target.md',
        AAPP::Tests::plan_fixture(
            '🗺️ Plan P-99: Bad Target Test',
            [ 'Plan ID' => 'P-99', Status => '🟣 Under Review' ],
            [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => '.agents/skills/aapp-freeze/SKILL.md', why => 'Attempted direct skill edit.' } ) ]
        )
    );
    $self->true_or_die( violations( $self, 'check_pair5_target_files_self_protection', $self->{dir} ) > 0, 'a self-protected target is refused' );
    return 1;
}

sub test_pair6_recorded_sha_integrity
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'add', '-A' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'fixture commit' );
    my $sha    = $self->ok_cmd( 'git', 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+$//r;
    my $ledger = sub {
        AAPP::Tests::write_text( '.plans/done/000-archive-ledger.md', join( "\n", '# 🏛️ Archival Ledger',
            '| Date Completed | Plan ID | Plan File | Target Issue | Verification Commit | Impact Summary |', '| :--- | :--- | :--- | :--- | :--- | :--- |',
            "| 2026-09-15 | `P-7` | [`plan.md`](plan.md) | `#61` | `$_[0]` | Completed feature. |" ) . "\n" );
    };
    my $check = sub { violations( $self, 'check_pair6_recorded_sha_integrity', $self->{dir} ) };
    $ledger->($sha);
    $self->eq_or_die( $check->(), 0, 'a ledger commit the repository holds passes' );
    $ledger->('deadbeef12');
    $self->true_or_die( $check->() > 0, 'a dangling ledger commit is refused' );
    $ledger->($sha);
    AAPP::Tests::write_text( 'CHANGELOG.md', "# Changelog\n## [Unreleased]\n- Bugfix recorded in commit `cafebabe99`.\n" );
    $self->true_or_die( $check->() > 0, 'a dangling changelog commit is refused' );
    AAPP::Tests::write_text( 'CHANGELOG.md', "# Changelog\n## [Unreleased]\n- Bugfix recorded in commit `$sha`.\n" );
    $self->eq_or_die( $check->(), 0, 'a changelog commit the repository holds passes' );
    return 1;
}

sub test_pair7_shared_docs_exempt
{
    my ($self) = @_;
    my $plan = sub {
        my ( $n, $code ) = @_;
        AAPP::Tests::plan_write(
            ".plans/current/P$n-p7.md",
            AAPP::Tests::plan_fixture(
                "🗺️ Plan P-$n: Pair 7 fixture",
                [ 'Plan ID' => "P-$n", Status => '⚡ In Development' ],
                [   'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING,
                    map { AAPP::Doc::Targets::target_render( { path => $_->[0], why => $_->[1] } ) } [ $code, 'Code.' ], [ 'CHANGELOG.md', 'Record.' ], [ '.agents/CODEMAP.md', 'Map.' ]
                ]
            )
        );
    };
    $plan->( 90, 'lib/a.sh' );
    $plan->( 91, 'lib/b.sh' );
    my $r = health_call( $self, 'check_pair7_inflight_boundary_collision', $self->{dir} );
    $self->eq_or_die( $r->{ret}[0], RETURN_OK, 'plans sharing only shared docs pass' );
    my $notices = () = $r->{ret}[1] =~ /Shared Doc.*CHANGELOG\.md/g;
    $self->eq_or_die( $notices, 1, 'one shared-doc notice' );
    $self->eq_or_die( $self->lib_call( 'paths', 'is_shared_doc', '.agents/CODEMAP.md' )->{ret}[0], 1, 'a nested shared doc' );
    $self->eq_or_die( $self->lib_call( 'paths', 'is_shared_doc', 'lib/a.sh' )->{ret}[0],           0, 'a code file' );
    $self->eq_or_die( $self->lib_call( 'paths', 'is_shared_doc', 'package.json' )->{ret}[0],       0, 'a manifest' );
    $plan->( 92, 'lib/a.sh' );
    $self->true_or_die( violations( $self, 'check_pair7_inflight_boundary_collision', $self->{dir} ) > 0, 'a shared code file is refused' );
    return 1;
}

sub test_pair7_counts_implemented_plans
{
    my ($self) = @_;
    foreach my $p ( [ 93, '⚡ In Development' ], [ 94, '🏁 Implemented' ] ) {
        my ( $n, $status ) = @{$p};
        AAPP::Tests::plan_write(
            ".plans/current/P$n-p7i.md",
            AAPP::Tests::plan_fixture(
                "🗺️ Plan P-$n: Pair 7 implemented fixture",
                [ 'Plan ID' => "P-$n", Status => $status ],
                [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => 'lib/shared.sh', why => 'Code.' } ) ]
            )
        );
    }
    $self->true_or_die( violations( $self, 'check_pair7_inflight_boundary_collision', $self->{dir} ) > 0, 'a code file shared with an implemented plan is refused' );
    return 1;
}

sub test_pair7_matches_patterns
{
    my ($self) = @_;
    my $plan = sub {
        my ( $n, @paths ) = @_;
        AAPP::Tests::plan_write(
            ".plans/current/P$n-p7g.md",
            AAPP::Tests::plan_fixture(
                "🗺️ Plan P-$n: Pair 7 pattern fixture",
                [ 'Plan ID' => "P-$n", Status => '⚡ In Development' ],
                [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, map { AAPP::Doc::Targets::target_render( { path => $_, why => 'Code.' } ) } @paths ]
            )
        );
    };
    my $check = sub { violations( $self, 'check_pair7_inflight_boundary_collision', $self->{dir} ) };
    $plan->( 95, 'lib/*.sh', 'docs/' );
    $plan->( 96, 'lib/a.py', 'docs/guide.md' );
    $self->eq_or_die( $check->(), 0, 'a pattern beside another path, and a shared docs folder, pass' );
    $plan->( 96, 'lib/a.sh' );
    $self->true_or_die( $check->() > 0, 'a path under the other plan\'s pattern is refused' );
    my $r = health_call( $self, 'check_pair7_inflight_boundary_collision', $self->{dir} );
    $self->match_or_die( $r->{ret}[1], qr{both target 'lib/a\.sh'}, 'naming the plain path' );
    $plan->( 96, 'lib/' );
    $self->true_or_die( $check->() > 0, 'a folder holding the pattern is refused' );
    return 1;
}

sub test_pair8_issue_id_integrity
{
    my ($self) = @_;
    issue_ledgers();
    my @ledgers = ( '.plans/ISSUES.md', '.plans/done/000-issues-archive.md' );
    $self->eq_or_die( violations( $self, 'check_pair8_issue_id_integrity', @ledgers ), 0, 'unique issue ids pass' );
    AAPP::Tests::write_text( $ledgers[0], AAPP::Tests::read_text( $ledgers[0] ) . "| #93 | `Low` | `CLI` | 2026-09-29 | `c` | reused id | fix | 🟡 `Incubated` |\n" );
    my $r = health_call( $self, 'check_pair8_issue_id_integrity', @ledgers );
    $self->eq_or_die( $r->{ret}[0], RETURN_FAIL, 'an id twice in the active ledger is refused' );
    $self->match_or_die( $r->{ret}[1], qr/Issue #93 appears more than once in active/, 'naming it' );
    issue_ledgers();
    AAPP::Tests::write_text( $ledgers[1], AAPP::Tests::read_text( $ledgers[1] ) . "| #91 | `Low` | `CORE` | 2026-09-29 | 2026-09-29 | `0000000` | reused archived id |\n" );
    $r = health_call( $self, 'check_pair8_issue_id_integrity', @ledgers );
    $self->eq_or_die( $r->{ret}[0], RETURN_FAIL, 'an id twice in the archive is refused' );
    $self->match_or_die( $r->{ret}[1], qr/Issue #91 appears more than once in archive/, 'naming it' );
    return 1;
}

sub test_planning_health_overall
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'add', '-A' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'fixture commit' );
    my $sha = $self->ok_cmd( 'git', 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+$//r;
    AAPP::Tests::write_text( '.plans/ISSUES.md', join( "\n", '# 🐛 Issues: Active Technical Backlog',
        '| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |', '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |',
        '| #1 | `Critical` | `CORE` | 2026-09-10 | `src/a.py:1` | Issue symptom. |  | 🟡 `Incubated` |' ) . "\n" );
    AAPP::Tests::write_text( '.plans/done/000-issues-archive.md', join( "\n", '# 🏛️ Master Issue Archive Ledger',
        '| # | Sev | Type | Date Opened | Location | Symptom / Problem | Date Resolved | Target Commit / Release | Plan / Resolution Summary |', '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |',
        "| #2 | `High` | `CLI` | 2026-09-09 | `src/b.py:2` | Old symptom. | 2026-09-09 | `$sha` | Resolved description. |" ) . "\n" );
    AAPP::Tests::write_text( '.plans/issues_road_map.md', "# 🗺️ Issue Work Queue\n1. #1 -> Active issue\n" );
    $self->eq_or_die( violations( $self, 'check_planning_health', $self->{dir} ), 0, 'consistent ledgers pass' );
    AAPP::Tests::write_text( '.plans/done/000-issues-archive.md',
        AAPP::Tests::read_text('.plans/done/000-issues-archive.md') . "| #1 | `High` | `CLI` | 2026-09-09 | `src/a.py:1` | Issue symptom. | 2026-09-09 | `$sha` | Collision summary. |\n" );
    $self->true_or_die( violations( $self, 'check_planning_health', $self->{dir} ) > 0, 'an id in both ledgers is refused' );
    return 1;
}

sub test_release_bundles_resolved_and_seeded
{
    my ($self) = @_;
    File::Path::make_path('.plans/release/v1.0.0/plans');
    AAPP::Tests::write_text( '.plans/release/v1.0.0/plans/P99-release-test.md', loose_plan( '🗺️ Plan P-99: Release Test', [ 'Plan ID', 'P-99' ], [ 'Status', '✅ Done' ] ) );
    AAPP::Tests::write_text( '.plans/release/v1.0.0/000-issues-archive.md', <<'EOF' );
| # | Sev | Type | Date Opened | Location | Symptom / Problem | Date Resolved | Target Commit / Release | Plan / Resolution Summary |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| #150 | `Low` | `CLI` | 2026-09-01 | `a.sh` | Released defect. | 2026-09-02 | `abc1234` | Released fix. |
EOF
    release_ledger( 'v1.0.0', plan_row( 'P-99', 'plans/P99-release-test.md' ) );
    my $rel = '.plans/release/v1.0.0/plans/P99-release-test.md';
    $self->eq_or_die( resolve( $self, 'P-99', 'inspect', 'release' ),     $rel,  'by id, release scope' );
    $self->eq_or_die( resolve( $self, 'release-test', 'inspect', 'all' ), $rel,  'by slug, all scope' );
    $self->eq_or_die( resolve( $self, 'P-99', 'inspect', 'done' ),        undef, 'not in the done scope' );
    $self->eq_or_die( $self->lib_call( 'issue', 'seed_issue_id', '.plans' )->{ret}[1], 151, 'the issue seed counts the bundle' );
    return 1;
}

sub test_resolve_done_scope_through_the_ledger
{
    my ($self) = @_;
    my $done = '.plans/done/plan-feature-aapp-slash-commands.md';
    AAPP::Tests::write_text( '.plans/done/P8-orphan-plan.md', loose_plan( '🗺️ Plan P-8: Orphan Plan', [ 'Plan ID', 'P-8' ], [ 'Status', '✅ Done' ] ) );
    archive_ledger( plan_row( 'P-7', 'plan-feature-aapp-slash-commands.md' ), plan_row( 'P-6', 'P6-gone.md' ) );
    $self->eq_or_die( resolve( $self, $_, 'inspect', 'done' ), $done, "by id: $_" ) for qw(P-7 p7 7);
    $self->eq_or_die( resolve( $self, 'plan-feature-aapp-slash-commands', 'inspect', 'done' ),    $done, 'by slug: the stem' );
    $self->eq_or_die( resolve( $self, 'plan-feature-aapp-slash-commands.md', 'inspect', 'done' ), $done, 'by slug: the file name' );
    $self->eq_or_die( resolve( $self, 'slash', 'inspect', 'done' ),                               $done, 'by slug: part of the stem' );
    my ( $rc, $why ) = resolved( $self, 'P-8', 'done' );
    $self->eq_or_die( $rc, RETURN_NOT_FOUND, 'a file in done/ that no row lists is not found' );
    ( $rc, $why ) = resolved( $self, 'P-6', 'done' );
    $self->eq_or_die( $rc, RETURN_FAIL, 'a row whose file is missing is refused' );
    $self->match_or_die( $why, qr{^The row of P-6 in \.plans/done/000-archive-ledger\.md links P6-gone\.md, which is missing}, 'naming the row and the ledger' );
    AAPP::Tests::write_text( '.plans/done/000-archive-ledger.md', "| Date Completed | Plan ID |\n| :--- | :--- |\n" );
    ( $rc, $why ) = resolved( $self, 'P-7', 'done' );
    $self->eq_or_die( $rc, RETURN_FAIL, 'a ledger the module refuses is refused' );
    $self->match_or_die( $why, qr{^Cannot read .*000-archive-ledger\.md}, 'naming the ledger' );
    return 1;
}

sub test_resolve_aborted_scope
{
    my ($self) = @_;
    File::Path::make_path('.plans/aborted');
    my $file = '.plans/aborted/P20-dropped-idea.md';
    AAPP::Tests::write_text( $file, loose_plan( '🗺️ Plan P-20: Dropped Idea', [ 'Plan ID', 'P-20' ], [ 'Status', '🗑️ Aborted' ] ) );
    AAPP::Tests::write_text( '.plans/aborted/000-aborted-ledger.md', join( "\n",
        '# 🗑️ Aborted Plans Ledger', '', '| Date Aborted | Plan ID | Plan File | Target Issue | Reason | Commits |',
        '| :--- | :--- | :--- | :--- | :--- | :--- |', '| 2026-12-01 | `P-20` | [`P20-dropped-idea.md`](P20-dropped-idea.md) | none | Not needed | none |', '' ) );
    $self->eq_or_die( resolve( $self, 'P-20', 'inspect', 'aborted' ),        $file, 'by id' );
    $self->eq_or_die( resolve( $self, 'dropped', 'inspect', 'aborted' ),     $file, 'by slug' );
    $self->eq_or_die( resolve( $self, 'P-20', 'inspect', 'done' ),           undef, 'not in the done scope' );
    $self->eq_or_die( resolve( $self, 'dropped-idea', 'inspect', 'current' ), undef, 'not in current/' );
    return 1;
}

sub test_resolve_release_newest_first
{
    my ($self) = @_;
    release_ledger( $_, plan_row( 'P-99', 'plans/P99-release-test.md' ) ) for qw(v1.9.0 v1.10.0);
    AAPP::Tests::write_text( ".plans/release/$_/plans/P99-release-test.md", loose_plan( '🗺️ Plan P-99: Release Test', [ 'Plan ID', 'P-99' ], [ 'Status', '✅ Done' ] ) ) for qw(v1.9.0 v1.10.0);
    $self->eq_or_die( resolve( $self, 'P-99', 'inspect', 'release' ), '.plans/release/v1.10.0/plans/P99-release-test.md', 'the newest release by version wins' );
    return 1;
}

sub test_resolve_all_scope_order
{
    my ($self) = @_;
    File::Path::make_path('.plans/aborted');
    AAPP::Tests::write_text( '.plans/done/P9-guard-path-authorization.md', loose_plan( '🗺️ Plan P-9: Guard Path Authorization', [ 'Plan ID', 'P-9' ], [ 'Status', '✅ Done' ] ) );
    AAPP::Tests::write_text( '.plans/aborted/P21-late-idea.md', loose_plan( '🗺️ Plan P-21: Late Idea', [ 'Plan ID', 'P-21' ], [ 'Status', '🗑️ Aborted' ] ) );
    archive_ledger( plan_row( 'P-9', 'P9-guard-path-authorization.md' ) );
    AAPP::Tests::write_text( '.plans/aborted/000-aborted-ledger.md', join( "\n",
        '| Date Aborted | Plan ID | Plan File | Target Issue | Reason | Commits |', '| :--- | :--- | :--- | :--- | :--- | :--- |',
        '| 2026-12-01 | `P-21` | [`P21-late-idea.md`](P21-late-idea.md) | none | Late | none |', '' ) );
    $self->eq_or_die( resolve( $self, 'P-9', 'inspect', 'all' ),  '.plans/current/P9-guard-path-authorization.md', 'current/ before the ledgers' );
    $self->eq_or_die( resolve( $self, 'P-9', 'inspect', 'done' ), '.plans/done/P9-guard-path-authorization.md',    'the done scope alone' );
    $self->eq_or_die( resolve( $self, 'P-21', 'inspect', 'all' ), '.plans/aborted/P21-late-idea.md',               'a ledger after current/' );
    my ( $rc, $why ) = resolved( $self, 'P-22', 'all' );
    $self->eq_or_die( $rc, RETURN_NOT_FOUND, 'nowhere: not found' );
    $self->eq_or_die( $why, 'No plan P-22 in current/, done/, aborted/ or the release ledgers.', 'naming every scope searched, no plan files' );
    return 1;
}

sub test_resolve_not_found_messages
{
    my ($self) = @_;
    my ( $rc, $why ) = resolved( $self, 'P-500', 'current' );
    $self->eq_or_die( $why, 'No plan P-500 in current/.', 'with no counter set (a fresh clone) the scope is named' );
    $self->ok_cmd( 'git', 'config', 'aapp.planId', '30' );
    ( $rc, $why ) = resolved( $self, 'P-500', 'current' );
    $self->eq_or_die( $rc, RETURN_NOT_FOUND, 'an id above the counter: not found' );
    $self->eq_or_die( $why, 'No plan P-500: the last plan drafted is P-29.', 'the last plan drafted named' );
    ( undef, $why ) = resolved( $self, '500', 'all' );
    $self->match_or_die( $why, qr/^No plan P-500: the last/, 'a bare number reads as an id' );
    ( undef, $why ) = resolved( $self, 'P-2', 'current' );
    $self->eq_or_die( $why, 'No plan P-2 in current/.', 'an id in range names the scope' );
    ( $rc, $why ) = resolved( $self, 'no-such-slug', 'done' );
    $self->eq_or_die( "$rc $why", RETURN_NOT_FOUND . " No plan 'no-such-slug' in done/.", 'a slug names the scope' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
