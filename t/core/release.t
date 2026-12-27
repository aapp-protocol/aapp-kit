package AAPP::T::Core::Release;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use Digest::SHA ();
use File::Path ();
use AAPP::JSON  ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/release.md. Run alone: prove -l t/core/release.t

# Usage     : fixture($self)
# Purpose   : A repository on main with an Unreleased changelog and empty archive ledgers, tags prefixed 'v'.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_repo();
    $self->ok_cmd( 'git', 'config', 'aapp.tagPrefix', 'v' );
    AAPP::Tests::write_text( 'main.py', "print('hello')\n" );
    AAPP::Tests::write_text( 'CHANGELOG.md',
        "# Changelog\nAll notable changes to this project will be documented in this file.\n\n## [Unreleased]\n### Added\n- Initial project structure.\n" );
    $self->ok_cmd( 'git', 'add', '.' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'initial commit' );
    $self->ok_cmd( 'git', 'branch', '-M', 'main' );
    File::Path::make_path( '.plans/current', '.plans/done' );
    archive_rows();
    AAPP::Tests::write_text( '.plans/done/000-issues-archive.md',
        "# 🏛️ Master Issue Archive Ledger\n\n| # | Sev | Type | Date Opened | Location | Symptom / Problem | Date Resolved | Target Commit / Release | Plan / Resolution Summary |\n| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |\n" );
    return 1;
}

# Usage     : archive_rows({ id, file, date, commit, summary [, link] }, ...)
# Purpose   : Writes the master archive ledger with the plan rows given under Current Unreleased Cycle, in order.
# Returns   : 1
sub archive_rows
{
    my (@rows) = @_;
    AAPP::Tests::write_text( '.plans/done/000-archive-ledger.md',
        "# 🏛️ Archival Ledger (Completed Plans DB)\n\n## 🏷️ Shipped Releases\n"
          . "| Release | Release Date | Tag Ledger | Plans | Issues | Verification Commit | Impact Summary |\n| :--- | :--- | :--- | :---: | :---: | :--- | :--- |\n\n"
          . "## ⚡ Current Unreleased Cycle\n"
          . "| Date Completed | Plan ID | Plan File | Target Issue | Verification Commit | Impact Summary (Repo-Relative) |\n| :--- | :--- | :--- | :--- | :--- | :--- |\n"
          . join( '', map { "| $_->{date} | `$_->{id}` | [`$_->{file}`](" . ( $_->{link} // $_->{file} ) . ") | none | `$_->{commit}` | $_->{summary} |\n" } @rows ) );
    return 1;
}

# Usage     : done_plan($id, $file)
# Purpose   : A done plan file with its id.
# Returns   : 1
sub done_plan
{
    my ( $id, $file ) = @_;
    AAPP::Tests::plan_write( ".plans/done/$file", AAPP::Tests::plan_fixture( "🗺️ Plan $id: Test", [ 'Plan ID' => $id, Status => '✅ Done' ] ) );
    return 1;
}

# Usage     : my $sha = head_sha($self)
# Purpose   : The short hash of HEAD.
# Returns   : The hash.
sub head_sha { my ($self) = @_; return $self->ok_cmd( 'git', 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+\z//r; }

# Usage     : my $r = release($self, @args)
# Purpose   : Runs aapp release.
# Returns   : { exit, out, err, all }.
sub release
{
    my ( $self, @args ) = @_;
    $self->enable_log( Cwd::getcwd() ) if !@{ $self->{logs} // [] };
    my $r = $self->verb_call( 'release', @args );
    $r->{all} = $r->{out} . $r->{err};
    return $r;
}

# Usage     : my $value = json_field($self, $field, @args)
# Purpose   : A top-level field of the document 'release <args> check json' prints.
# Returns   : The value, or ''.
sub json_field
{
    my ( $self, $field, @args ) = @_;
    my ( undef, $doc ) = AAPP::JSON::decode( release( $self, @args, 'check', 'json' )->{out} );
    return ref($doc) eq 'HASH' ? $doc->{$field} // '' : '';
}

# Usage     : my $tag = tag_of($self, $name)
# Purpose   : The tag when it exists.
# Returns   : The tag name, or ''.
sub tag_of { my ( $self, $name ) = @_; return $self->ok_cmd( 'git', 'tag', '-l', $name )->{out} =~ s/\s+\z//r; }

sub test_version_forms
{
    my ($self) = @_;
    $self->eq_or_die( release( $self, $_, 'check' )->{exit}, 0, "$_ is valid" ) for qw(1.0.0 v1.2.3 1.2 v1.2 1.0.1.alpha 1.0.0-rc.1);
    $self->eq_or_die( release( $self, $_, 'check' )->{exit}, 1, "$_ is refused" ) for qw(1 v1 invalid 1.0.0-abcdefghijklmnopqrstuvwxyz0123456789);
    return 1;
}

sub test_bump_tokens_from_last_tag
{
    my ($self) = @_;
    $self->ok_cmd( 'git', 'tag', 'v1.0.0' );
    $self->eq_or_die( json_field( $self, 'version', 'patch' ), '1.0.1', 'patch' );
    $self->eq_or_die( json_field( $self, 'version', 'minor' ), '1.1.0', 'minor' );
    $self->eq_or_die( json_field( $self, 'version', 'major' ), '2.0.0', 'major' );
    $self->ok_cmd( 'git', 'tag', '-d', 'v1.0.0' );
    $self->ok_cmd( 'git', 'tag', 'v2.4.9' );
    $self->eq_or_die( json_field( $self, 'version', 'patch' ), '2.4.10', 'patch past 9' );
    $self->ok_cmd( 'git', 'tag', '-d', 'v2.4.9' );
    $self->ok_cmd( 'git', 'tag', 'v1.2' );
    $self->eq_or_die( json_field( $self, 'version', 'minor' ), '1.3.0', 'minor from two segments' );
    return 1;
}

sub test_phase_a_gates
{
    my ($self) = @_;
    $self->eq_or_die( release( $self, '1.0.0', 'check' )->{exit}, 0, 'check passes' );
    $self->eq_or_die( tag_of( $self, 'v1.0.0' ), '', 'check creates no tag' );
    $self->eq_or_die( release( $self, '1.0.0' )->{exit}, 0, 'a non-interactive run without yes' );
    $self->eq_or_die( tag_of( $self, 'v1.0.0' ), '', 'creates no tag' );
    AAPP::Tests::write_text( 'main.py', AAPP::Tests::read_text('main.py') . "dirty modification\n" );
    $self->eq_or_die( release( $self, '1.0.0', 'yes' )->{exit}, 1, 'a dirty tree refuses' );
    $self->ok_cmd( 'git', 'checkout', '--', 'main.py' );
    $self->ok_cmd( 'git', 'config', 'aapp.testCommand', 'exit 1' );
    $self->eq_or_die( release( $self, '1.0.0', 'yes' )->{exit}, 1, 'a failing aapp.testCommand refuses' );
    $self->ok_cmd( 'git', 'config', '--unset', 'aapp.testCommand' );
    $self->ok_cmd( 'git', 'rm', '-q', 'CHANGELOG.md' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'remove changelog for test' );
    $self->eq_or_die( release( $self, '1.0.0', 'check' )->{exit},                 1, 'a missing changelog refuses' );
    $self->eq_or_die( release( $self, '1.0.0', 'check', 'no-changelog' )->{exit}, 0, 'no-changelog lifts it' );
    return 1;
}

sub test_reachability_and_bundling
{
    my ($self) = @_;
    my $sha  = head_sha($self);
    my $plan = '.plans/done/P10-feature.md';
    my %row  = ( id => 'P-10', file => 'P10-feature.md', date => '2026-10-05', commit => $sha, summary => 'Feature Plan' );
    done_plan( 'P-10', 'P10-feature.md' );
    archive_rows( \%row );
    AAPP::Tests::write_text( '.plans/done/000-issues-archive.md',
        AAPP::Tests::read_text('.plans/done/000-issues-archive.md') . "| #42 | `Low` | `CORE` | 2026-10-01 | `src/a.sh` | Defect 42. | 2026-10-05 | `0000000` | [`P10-feature.md`](done/P10-feature.md) |\n" );
    $self->eq_or_die( release( $self, '1.0.0', 'check' )->{exit}, 0, 'an ancestor commit passes' );
    archive_rows( { %row, commit => 'deadbeef' } );
    $self->eq_or_die( release( $self, '1.0.0', 'check' )->{exit},               1, 'a foreign recorded commit refuses' );
    $self->eq_or_die( release( $self, '1.0.0', 'check', 'unverified' )->{exit}, 0, 'unverified lifts it' );
    archive_rows( \%row );
    my $r = release( $self, '1.0.0', 'yes' );
    $self->eq_or_die( $r->{exit}, 0, 'the release runs', $r->{all} );
    $self->eq_or_die( tag_of( $self, 'v1.0.0' ), 'v1.0.0', 'the tag' );
    $self->file_exists_or_die(".plans/release/v1.0.0/$_") for qw(plans/P10-feature.md 000-archive-ledger.md manifest.md manifest.json 000-issues-archive.md);
    $self->true_or_die( !-e $plan, 'the plan left done/' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/release/v1.0.0/000-issues-archive.md'), qr/^\| #42 \| `Low` \| `CORE` \| 2026-10-01 \| `src\/a\.sh` \| Defect 42\. \|/m, 'the release\'s issues archive keeps the observation' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/done/000-issues-archive.md'), qr/^\| # \| Sev \| Type \| Date Opened \| Location \| Symptom \/ Problem \| Date Resolved \|/m, 'the fresh live archive has the observation columns' );
    my $ledger = AAPP::Tests::read_text('.plans/done/000-archive-ledger.md');
    $self->match_or_die( $ledger, qr/^## 🏷️ Shipped Releases/m,                        'the master ledger has Shipped Releases' );
    $self->match_or_die( $ledger, qr{\.\./release/v1\.0\.0/000-archive-ledger\.md},      'linking the tag ledger' );
    my $changelog = AAPP::Tests::read_text('CHANGELOG.md');
    $self->match_or_die( $changelog, qr/^## \[1\.0\.0\] -/m,     'the changelog is rolled up' );
    $self->match_or_die( $changelog, qr/^## \[Unreleased\]/m,    'under a fresh Unreleased' );
    return 1;
}

sub test_json_contract
{
    my ($self) = @_;
    my $r = release( $self, '1.0.0', 'check', 'json' );
    my ( $rc, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->true_or_die( $rc == 1 && ref($doc) eq 'HASH', 'one JSON object', $r->{out} );
    $self->eq_or_die( $doc->{command} // '', 'release', 'the envelope' );
    my %want = ( schemaVersion => '1.0.0', tag => 'v1.0.0', version => '1.0.0', outcome => 'simulated' );
    foreach my $field ( sort keys %want ) {
        $self->eq_or_die( $doc->{$field} // '', $want{$field}, "$field at the top level" );
    }
    my $late = release( $self, '1.0.0', 'json', 'check' );
    $self->eq_or_die( $late->{exit}, 1, "'json' not last is refused" );
    $self->match_or_die( $late->{all}, qr/'json'.*see 'aapp help release'/, 'as an unknown argument' );
    return 1;
}

sub test_version_or_bump_forms
{
    my ($self) = @_;
    require AAPP::Runner::Release;
    my @errors;
    my ( $out, $err ) = ( '', '' );
    {
        local *STDOUT;
        local *STDERR;
        open( STDOUT, '>', \$out ) or die "cannot catch STDOUT: $!\n";
        open( STDERR, '>', \$err ) or die "cannot catch STDERR: $!\n";
        push @errors, map {"$_ refused"} grep { !AAPP::Runner::Release::version_or_bump($_) } qw(1.0 1.0.0 v1.0.0-rc.1 patch minor major);
        push @errors, map {"$_ passed"} grep { AAPP::Runner::Release::version_or_bump($_) } ( '1', 'v1', 'invalid', 'Patch', '', '1.0.0-abcdefghijklmnopqrstuvwxyz0123456789' );
    }
    $self->eq_or_die( join( ', ', @errors ), '', 'the forms' );
    $self->eq_or_die( $out . $err, '', 'silent' );
    return 1;
}

sub test_rollback_on_hook_failure
{
    my ($self) = @_;
    File::Path::make_path('.agents/skills/aapp-hooks');
    AAPP::Tests::write_text( 'fail_hook.sh', "#!/usr/bin/env bash\necho \"Triggering intentional hook failure\" >&2\nexit 1\n" );
    chmod( 0755, 'fail_hook.sh' ) or die "cannot chmod the hook: $!\n";
    my $sha = Digest::SHA->new(256)->addfile( 'fail_hook.sh', 'b' )->hexdigest;
    AAPP::Tests::write_text( '.agents/skills/aapp-hooks/registry.tsv', "on-release\tfail_hook.sh\tsha256:$sha\t10\tgate\n" );
    done_plan( 'P-20', 'P20-test.md' );
    archive_rows( { id => 'P-20', file => 'P20-test.md', date => '2026-10-05', commit => head_sha($self), summary => 'Test' } );
    my $r = release( $self, '1.0.0', 'yes' );
    $self->eq_or_die( $r->{exit}, 1, 'the release aborts' );
    $self->event_or_die( $r, 'hook', 'dispatch', kind => 'hook', name => 'fail_hook.sh', step => 'on-release', called => 1, status => 'failed' );
    $self->eq_or_die( tag_of( $self, 'v1.0.0' ), '', 'no tag is left' );
    $self->true_or_die( !-d '.plans/release/v1.0.0', 'no bundle is left' );
    return 1;
}

sub test_bundle_in_ledger_order
{
    my ($self) = @_;
    my $sha = head_sha($self);
    done_plan( 'P-100', 'P100-first.md' );
    done_plan( 'P-10',  'P10-second.md' );
    archive_rows(
        { id => 'P-100', file => 'P100-first.md', date => '2026-10-01', commit => $sha, summary => 'First done' },
        { id => 'P-10',  file => 'P10-second.md', date => '2026-10-02', commit => $sha, summary => 'Second done' }
    );
    my $r = release( $self, '1.0.0', 'yes' );
    $self->eq_or_die( $r->{exit}, 0, 'the release runs', $r->{all} );
    my $ledger = AAPP::Tests::read_text('.plans/release/v1.0.0/000-archive-ledger.md');
    $self->match_or_die( $ledger, qr/\| 2026-10-01 \| `P-100` .*First done \|\n\| 2026-10-02 \| `P-10` .*Second done \|/s, 'rows in completion order, with the completion date and summary from the archive rows', $ledger );
    my $manifest = AAPP::Tests::read_text('.plans/release/v1.0.0/manifest.md');
    $self->true_or_die( index( $manifest, 'P-100' ) < index( $manifest, 'P-10`' ), 'the manifest in the same order', $manifest );
    return 1;
}

sub test_plan_moved_out_keeps_its_link
{
    my ($self) = @_;
    my $link = 'https://plans.example/P30-away.md';
    archive_rows( { id => 'P-30', file => 'P30-away.md', date => '2026-10-03', commit => head_sha($self), summary => 'Moved out', link => $link } );
    my $r = release( $self, '1.0.0', 'yes' );
    $self->eq_or_die( $r->{exit}, 0, 'a plan a hook moved out does not stop the release', $r->{all} );
    $self->true_or_die( index( $r->{all}, 'P-30: not in done/, its link kept as written.' ) >= 0, 'a notice names it', $r->{all} );
    my $ledger = AAPP::Tests::read_text('.plans/release/v1.0.0/000-archive-ledger.md');
    $self->true_or_die( index( $ledger, "[`P30-away.md`]($link)" ) >= 0, 'its release row keeps the link as written', $ledger );
    return 1;
}

sub test_done_plan_without_row_refused
{
    my ($self) = @_;
    done_plan( 'P-40', 'P40-unlisted.md' );
    my $r = release( $self, '1.0.0', 'check' );
    $self->eq_or_die( $r->{exit}, 1, 'a done/ plan no archive row names is refused' );
    $self->true_or_die( index( $r->{all}, 'done/ plans missing from done/000-archive-ledger.md: P40-unlisted.md' ) >= 0, 'naming it', $r->{all} );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
