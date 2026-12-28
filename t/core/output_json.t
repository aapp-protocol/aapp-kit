package AAPP::T::Core::OutputJson;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Path ();
use POSIX ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN %EXIT_FOR JSON_FORMAT_VERSION);
use AAPP::Doc::Plan ();
use AAPP::JSON ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/output_json.md. Run alone: prove -l t/core/output_json.t
# The JSON documents are read with AAPP::JSON, the one kit parser a test may use (P-126 §2.1.10).

our $SYM    = 'Says "hi" with `code`, a \back\slash and … done.';
our $REMOTE = 'https://someone:s3cret@example.com/acme/app.git';
our %TIMEOUT = ( test_error_codes => 120, test_sync_warning_on_stderr => 120 );

# Usage     : fixture($self)
# Purpose   : A project with a changelog entry, three issues (two queued, one with tracker names and two
#             notes), a group with a member, a plan, and a pickup idea naming a kept and a gone file; then
#             the documents every test reads: status.json, list.json, list1.json, listall.json,
#             paused.json, error.json (with status.err), ids.txt (the group, member and plan ids), and a
#             pickup-<command>.json of each pickup command, run last.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->ok_cmd( 'git', 'config', $_->[0], $_->[1] ) for [ 'aapp.issueFixWait', '0' ], [ 'aapp.offlineEnabled', 'false' ];
    $self->ok_cmd( 'git', 'remote', 'add', 'origin', $REMOTE );
    AAPP::Tests::write_text( 'CHANGELOG.md', AAPP::Tests::read_text('CHANGELOG.md') =~ s/^### Fixed$/### Fixed\n- A tagged fix (P-7)/mr );
    $self->ok_cmd( 'git', 'add', 'CHANGELOG.md' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'docs: a fix', '--no-verify' );
    AAPP::Tests::write_text( '.plans/ISSUES.md', join( "\n", '# Issues', '',
        '| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |', '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |',
        "| #1 | `Medium` | `CLI` | 2026-10-01 | `src/a.sh` | $SYM |  | 🟡 `Incubated` |",
        '| #2 | `Low` | `CORE` | 2026-10-02 | `src/b.sh` | Second symptom. |  | 🟡 `Incubated` |',
        '| #3 | `High` | `HOOK` | 2026-10-03 | `src/c.sh` | Third symptom. |  | 🟡 `Incubated` |' ) . "\n" );
    AAPP::Tests::write_text( '.plans/issues_road_map.md', join( "\n", '# 🗺️ Issue Work Queue', '', '## 🧱 Plan Blockers', '', '## 📋 Queued', '', '### 🔺 Urgent',
        '- [ ] #1 -> First. (queued 2026-10-04)', '', '### Normal', '- [ ] #2 -> Second symptom. (queued 2026-10-05)', '', '### Low' ) . "\n" );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture', '--no-verify' );
    $self->ok_cmd( 'git', 'config', 'aapp.issueId', '10' );
    my $common = $self->ok_cmd( 'git', 'rev-parse', '--git-common-dir' )->{out} =~ s/\s+$//r;
    AAPP::Tests::write_text( "$common/aapp_issue_meta", "#1\tjira\thttps://t.example/1\t2.1\n" );
    $self->ok_cmd( 'aapp', 'issue', 'note', '1', 'secret first note' );
    $self->ok_cmd( 'aapp', 'issue', 'note', '1', 'secret second note' );
    my %id;
    foreach my $draft ( [ 'gid', 'group', 'draft', 'json-group' ], [ 'mid', 'draft', 'json-member' ], [ 'pid', 'draft', 'json-plan' ] ) {
        my ( $key, @call ) = @{$draft};
        $id{$key} = 'P-' . ( $self->ok_cmd( 'git', 'config', 'aapp.planId' )->{out} =~ s/\s+$//r );
        $self->ok_cmd( 'aapp', @call );
    }
    $self->ok_cmd( 'aapp', 'group', 'add', $id{gid}, $id{mid}, 'last', 'the json member' );
    AAPP::Tests::write_text( 'ids.txt', "$id{gid} $id{mid} $id{pid}\n" );
    File::Path::make_path('.plans/pickup');
    AAPP::Tests::write_text( '.plans/pickup/kept.md', "notes\n" );
    AAPP::Tests::write_text( '.plans/pickup.md',
        AAPP::Tests::read_text('.plans/pickup.md') . "- [ ] Linked Idea: see `.plans/pickup/kept.md` and `.plans/pickup/gone.md`.\n" );

    save( $self, 'status.json', 'status', 'json' );
    save( $self, 'list.json',   'issue', 'list', 'json' );
    save( $self, 'list1.json',  'issue', 'list', '1', 'json' );
    save( $self, 'listall.json', 'issue', 'list', 'all', 'json' );
    AAPP::Tests::write_text( "$common/aapp_paused",
        '{"reason": "Away", "timestamp": "2026-10-16T10:00:00Z", "snapshot": {"stashes": [{"worktree": "' . Cwd::getcwd() . '", "branch": "develop"}]}}' . "\n" );
    linked_repositories($self);
    save( $self, 'paused.json', 'status', 'json' );
    $self->ok_cmd( 'git', 'config', '--unset', $_ ) foreach qw(aapp.companion.demo.path aapp.companion.demo.mode aapp.companionParent.above.path);
    unlink("$common/aapp_paused") or die "cannot remove the pause buffer: $!\n";
    $self->ok_cmd( 'git', 'config', 'aapp.statusItemsMax', 'none' );
    my $r = save( $self, 'error.json', 'status', 'json' );
    AAPP::Tests::write_text( 'status.err', $r->{err} );
    AAPP::Tests::write_text( 'error.exit', "$r->{exit}\n" );
    $self->ok_cmd( 'git', 'config', '--unset', 'aapp.statusItemsMax' );
    my $here = Cwd::getcwd();
    File::Path::make_path( 'pickup-project', 'plan-project' );
    $self->in_dir( 'pickup-project', sub { pickup_documents( $self, $here ) } );
    $self->in_dir( 'plan-project',   sub { plan_documents( $self, $here ) } );
    return 1;
}

# Usage     : linked_repositories($self)
# Purpose   : A companion with one plan in development and a parent, registered in this repository, for
#             the documents that list them.
# Returns   : 1
sub linked_repositories
{
    my ($self) = @_;
    my $comp = "$self->{scratch}/json-companion.$$";
    File::Path::make_path("$comp/.plans/current");
    $self->in_dir( $comp, sub { $self->init_repo(); } );
    AAPP::Tests::plan_write( "$comp/.plans/current/P3-demo.md", AAPP::Tests::plan_fixture( 'Plan P-3: Demo', [ 'Plan ID' => 'P-3', Status => '⚡ In Development', Base => 'main' ] ) );
    $self->ok_cmd( 'git', 'config', 'aapp.companion.demo.path',        $comp );
    $self->ok_cmd( 'git', 'config', 'aapp.companion.demo.mode',        'checkout' );
    $self->ok_cmd( 'git', 'config', 'aapp.companionParent.above.path', $comp );
    return 1;
}

# Usage     : plan_documents($self, $dir)
# Purpose   : In a project of its own (the briefing stays as saved): a group with a member, a queued plan
#             with a Base and a plan blocker, an archived plan; a document of each plan status form, the
#             plan and issue queues and offline status, kept as $dir/<name>.json.
# Returns   : 1
sub plan_documents
{
    my ( $self, $dir ) = @_;
    $self->init_project();
    $self->ok_cmd( 'git', 'config', $_->[0], $_->[1] ) for [ 'aapp.issueFixWait', '0' ], [ 'aapp.offlineEnabled', 'false' ];
    my %id;
    foreach my $draft ( [ 'gid', 'group', 'draft', 'json-group' ], [ 'mid', 'draft', 'json-member' ], [ 'pid', 'draft', 'json-plan' ] ) {
        my ( $key, @call ) = @{$draft};
        $id{$key} = 'P-' . ( $self->ok_cmd( 'git', 'config', 'aapp.planId' )->{out} =~ s/\s+$//r );
        $self->ok_cmd( 'aapp', @call );
    }
    $self->ok_cmd( 'aapp', 'group', 'add', $id{gid}, $id{mid}, 'last', 'the json member' );
    $self->ok_cmd( 'aapp', 'plan', 'queue', $id{pid}, 'normal' );
    my $head = $self->ok_cmd( 'git', 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+$//r;
    my ($file) = glob( '.plans/current/P' . ( $id{pid} =~ s/^P-//r ) . '-*.md' );
    AAPP::Tests::plan_set( $file, Base => "`$head` (main)" );
    AAPP::Tests::write_text( '.plans/ISSUES.md', join( "\n", '# Issues', '',
        '| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |', '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |',
        '| #1 | `High` | `CLI` | 2026-10-01 | `src/a.sh` | A blocker. |  | 🟡 `Incubated` |',
        '| #2 | `Low` | `CORE` | 2026-10-02 | `src/b.sh` | Queued. |  | 🟡 `Incubated` |' ) . "\n" );
    AAPP::Tests::write_text( '.plans/issues_road_map.md', join( "\n", '# 🗺️ Issue Work Queue', '', '## 🧱 Plan Blockers', "- [ ] #1 -> A blocker. (blocks $id{pid})", '',
        '## 📋 Queued', '', '### 🔺 Urgent', '', '### Normal', '- [ ] #2 -> Queued. (queued 2026-10-05)', '', '### Low' ) . "\n" );
    AAPP::T::Actions::E0::archived_fixture();
    save( $self, "$dir/plan-status.json",       'plan', 'status', $id{mid}, 'json' );
    save( $self, "$dir/plan-status-group.json", 'plan', 'status', $id{gid}, 'json' );
    save( $self, "$dir/plan-status-plan.json",  'plan', 'status', $id{pid}, 'json' );
    save( $self, "$dir/plan-status-done.json",  'plan', 'status', 'P-90', 'json' );
    save( $self, "$dir/plan-list.json",         'plan', 'list', 'json' );
    save( $self, "$dir/plan-list-queue.json",   'plan', 'list', 'queue', 'json' );
    save( $self, "$dir/issue-list-queue.json",  'issue', 'list', 'queue', 'json' );
    save( $self, "$dir/offline-status.json",    'offline', 'status', 'json' );
    return 1;
}

# Usage     : pickup_documents($self, $dir)
# Purpose   : In a project of its own (the briefing's documents stay as saved), a document of each pickup
#             command, kept as $dir/pickup-<command>.json.
# Returns   : 1
sub pickup_documents
{
    my ( $self, $dir ) = @_;
    $self->init_project();
    File::Path::make_path('.plans/pickup/sort/tooling');
    save( $self, "$dir/pickup-list.json",       'pickup', 'list', 'json' );
    save( $self, "$dir/pickup-categories.json", 'pickup', 'categories', 'json' );
    save( $self, "$dir/pickup-add.json",        'pickup', 'add', 'Json Kept Idea', 'kept for edit', 'json' );
    $self->ok_cmd( 'aapp', 'pickup', 'add', 'Json Gone Idea', 'gone by delete' );
    $self->ok_cmd( 'aapp', 'pickup', 'add', 'Json Draft Idea', 'drafted as a plan' );
    save( $self, "$dir/pickup-edit.json",   'pickup', 'edit', 'Json Kept Idea', 'Json Kept Idea', 'edited', 'json' );
    save( $self, "$dir/pickup-delete.json", 'pickup', 'delete', 'Json Gone Idea', 'json' );
    save( $self, "$dir/pickup-draft.json",  'pickup', 'draft', 'Json Draft Idea', 'json' );
    my $date = POSIX::strftime( '%Y-%m-%d', localtime() );
    AAPP::Tests::write_text( '.plans/pickup.md', AAPP::Tests::read_text('.plans/pickup.md') . "- [ ] $date : Hand Idea :  : added by hand\n" );
    save( $self, "$dir/pickup-commit.json", 'pickup', 'commit', 'a hand edit', 'json' );
    return 1;
}

# Usage     : my $r = save($self, $file, @verb_args)
# Purpose   : Runs a verb and keeps its stdout in $file, its stderr in $file.err, its exit in $file.exit
#             and the events it logged in $file.events.
# Returns   : { exit, out, err, events }.
sub save
{
    my ( $self, $file, @args ) = @_;
    $self->enable_log( Cwd::getcwd() ) if !@{ $self->{logs} // [] };
    my $r = $self->verb_call(@args);
    AAPP::Tests::write_text( $file,          $r->{out} );
    AAPP::Tests::write_text( "$file.err",    $r->{err} );
    AAPP::Tests::write_text( "$file.exit",   "$r->{exit}\n" );
    AAPP::Tests::write_text( "$file.events", AAPP::JSON::encode( $r->{events} // [] ) );
    return $r;
}

# Usage     : my $r = saved($file)
# Purpose   : The call save() kept for a document, as event checks read one.
# Returns   : { exit, events }.
sub saved
{
    my ($file) = @_;
    my ( $rc, $events ) = AAPP::JSON::decode_file("$file.events");
    return { exit => exit_of($file), events => $rc == RETURN_OK && ref($events) eq 'ARRAY' ? $events : [] };
}

# Usage     : my $data = doc($self, $file_or_text)
# Purpose   : One JSON document, read with AAPP::JSON; dies naming the test line when it is not one object.
# Returns   : The data (objects as hashes, their key order from AAPP::JSON::key_order).
sub doc
{
    my ( $self, $file ) = @_;
    my ( $rc, $data, $why ) = AAPP::JSON::decode_file($file);
    $self->true_or_die( $rc == RETURN_OK && ref($data) eq 'HASH', "$file is one JSON object", $why // substr( AAPP::Tests::read_text($file), 0, 300 ) );
    return $data;
}

# Usage     : my $n = exit_of($file)
# Purpose   : The exit code save() kept for a document.
# Returns   : The number.
sub exit_of { my ($file) = @_; return 0 + AAPP::Tests::read_text("$file.exit"); }

# Usage     : my ($issue) = by_id($list, '#1')
# Purpose   : The record with that id.
# Returns   : The record, or nothing.
sub by_id { my ( $list, $id ) = @_; return grep { $_->{id} eq $id } @{$list}; }

sub test_status_json_parses
{
    my ($self) = @_;
    $self->eq_or_die( exit_of('status.json'), 0, 'status json exits 0' );
    $self->eq_or_die( doc( $self, 'status.json' )->{command}, 'status', 'the command' );
    $self->true_or_die( index( AAPP::Tests::read_text('status.json'), 'Context Recovery Briefing' ) < 0, 'no terminal briefing' );
    $self->event_or_die( saved('status.json'), 'status', 'briefing' );
    return 1;
}

sub test_issue_list_json_parses
{
    my ($self) = @_;
    foreach my $case ( [ 'list.json', 3, 3, 3 ], [ 'list1.json', 1, 3, 1 ], [ 'listall.json', 3, 3, 3 ] ) {
        my ( $file, @want ) = @{$case};
        my $d = doc( $self, $file );
        $self->eq_or_die( exit_of($file), 0, "$file exits 0" );
        $self->eq_or_die( join( ',', $d->{shown}, $d->{total}, scalar( @{ $d->{issues} } ) ), join( ',', @want ), "$file: shown, total, issues" );
    }
    return 1;
}

# Usage     : my %tables = reference_tables($self)
# Purpose   : The tables of docs/reference/08-output-json.md: '### `<name>`' to its '| `key` |' rows, in order.
# Returns   : name => [keys].
sub reference_tables
{
    my ($self) = @_;
    my ( %tables, $name );
    foreach my $line ( split( /\n/, AAPP::Tests::read_text("$self->{kit}/docs/reference/08-output-json.md") ) ) {
        if ( $line =~ /^### `([^`]+)`/ ) {
            $name = $1;
            $tables{$name} = [];
            next;
        }
        if ( $line =~ /^###? / ) {
            undef $name;
            next;
        }
        push @{ $tables{$name} }, $1 if defined $name && $line =~ /^\| `([a-z_]+)` \|/;
    }
    return %tables;
}

sub test_fields_match_reference
{
    my ($self) = @_;
    my %tables = reference_tables($self);
    my ( @errors, %seen );
    my $check = sub {
        my ( $table, $obj, $where ) = @_;
        return if !defined $obj;
        $seen{$table} = 1;
        my $got  = join( ',', AAPP::JSON::key_order($obj) );
        my $want = join( ',', @{ $tables{$table} // [] } );
        push @errors, "$where: keys [$got] != `$table` [$want]" if $got ne $want;
    };
    my ( $st, $ls ) = ( doc( $self, 'paused.json' ), doc( $self, 'list.json' ) );
    my @env = @{ $tables{envelope} };
    foreach my $pair ( [ $st, 'status' ], [ $ls, 'issue list' ] ) {
        my ( $d, $t ) = @{$pair};
        my @keys = AAPP::JSON::key_order($d);
        push @errors, "$t: envelope [@keys[0 .. $#env]] != [@env]" if join( ',', @keys[ 0 .. $#env ] ) ne join( ',', @env );
        push @errors, "$t: [@keys[ @env .. $#keys ]] != `$t`" if join( ',', @keys[ @env .. $#keys ] ) ne join( ',', @{ $tables{$t} } );
        @seen{ 'envelope', $t } = ( 1, 1 );
        $check->( 'repository',        $d->{repository},           "$t.repository" );
        $check->( 'repository.remote', $d->{repository}{remote},   "$t.repository.remote" );
    }
    my $issue = sub {
        my ( $i, $where ) = @_;
        $check->( 'issue', $i, $where );
        $check->( 'issue.queue',   $i->{queue},   "$where.queue" );
        $check->( 'issue.tracker', $i->{tracker}, "$where.tracker" );
    };
    $issue->( $_, 'issue list.issues[]' )    for @{ $ls->{issues} };
    $issue->( $_, 'status.issues.queue[]' )  for @{ $st->{issues}{queue} };
    $check->( "status.$_", $st->{$_}, "status.$_" ) for qw(overview templates pause shipped issues plans pickup adoption offline next_action);
    $self->true_or_die( @{ $st->{companions} } == 1 && @{ $st->{companions}[0]{plans} } == 1 && @{ $st->{parents} } == 1, 'the document lists the linked repositories' );
    $check->( 'status.companions[]', $_, 'companions[]' ) for @{ $st->{companions} };
    $check->( 'status.companions[].plans[]', $_, 'companions[].plans[]' ) for map { @{ $_->{plans} } } @{ $st->{companions} };
    $check->( 'status.parents[]', $_, 'parents[]' ) for @{ $st->{parents} };
    $check->( 'status.templates.drifted[]', $_, 'drifted[]' ) for @{ $st->{templates}{drifted} };
    if ( $st->{pause} ) {
        $check->( 'status.pause.stashes[]', $_, 'stashes[]' ) for @{ $st->{pause}{stashes} };
    }
    $check->( 'status.shipped.entries[]', $_, 'entries[]' ) for @{ $st->{shipped}{entries} };
    my $plan;
    $plan = sub {
        my ( $p, $where ) = @_;
        $check->( 'plan', $p, $where );
        $check->( 'plan.requests', $p->{requests}, "$where.requests" );
        $plan->( $_, "$where.members[]" ) for @{ $p->{members} };
    };
    $plan->( $_, 'plans.items[]' ) for @{ $st->{plans}{items} };
    $check->( 'status.pickup.items[]', $_, 'pickup.items[]' ) for @{ $st->{pickup}{items} };
    my $top = sub {
        my ( $d, $t ) = @_;
        my @keys = AAPP::JSON::key_order($d);
        push @errors, "$t: [@keys[ @env .. $#keys ]] != `$t`" if join( ',', @keys[ @env .. $#keys ] ) ne join( ',', @{ $tables{$t} // [] } );
        $seen{$t} = 1;
    };
    foreach my $command (qw(list categories add edit delete draft commit)) {
        my $d = doc( $self, "pickup-$command.json" );
        $top->( $d, "pickup $command" );
        $check->( 'pickup idea', $d->{idea}, "pickup $command.idea" );
        $check->( 'pickup idea', $_, "pickup $command.ideas[]" ) for @{ $d->{ideas} // [] };
    }
    $check->( 'pickup list.items[]',            $_, 'pickup list.items[]' )            for @{ doc( $self, 'pickup-list.json' )->{items} };
    $check->( 'pickup categories.categories[]', $_, 'pickup categories.categories[]' ) for @{ doc( $self, 'pickup-categories.json' )->{categories} };
    $check->( 'pickup draft.plan', doc( $self, 'pickup-draft.json' )->{plan}, 'pickup draft.plan' );
    foreach my $f (qw(plan-status plan-status-group plan-status-plan plan-status-done)) {
        my $d = doc( $self, "$f.json" );
        $top->( $d, 'plan status' );
        $check->( "plan status.$_", $d->{$_}, "$f.$_" ) for qw(archived group branch commits issues tasks questions amendments review);
        $check->( 'plan status.commits.commits[]', $_, "$f.commits[]" ) for @{ ( $d->{commits} // {} )->{commits} // [] };
        $check->( 'plan status.tasks.tasks[]',     $_, "$f.tasks[]" )   for @{ ( $d->{tasks}   // {} )->{tasks}   // [] };
        $check->( 'plan status.targets[]',         $_, "$f.targets[]" ) for @{ $d->{targets} // [] };
        $check->( 'plan status.members[]',         $_, "$f.members[]" ) for @{ $d->{members} // [] };
    }
    my $pl = doc( $self, 'plan-list.json' );
    $top->( $pl, 'plan list' );
    foreach my $p ( @{ $pl->{unrecognized} }, map { $check->( 'plan list.lanes[]', $_, 'plan list.lanes[]' ); @{ $_->{plans} } } @{ $pl->{lanes} } ) {
        $check->( 'plan list.lanes[].plans[]',       $p,          "plan list $p->{id}" );
        $check->( 'plan list.lanes[].plans[].queue', $p->{queue}, "plan list $p->{id}.queue" );
    }
    my $pq = doc( $self, 'plan-list-queue.json' );
    $top->( $pq, 'plan list queue' );
    foreach my $level ( @{ $pq->{levels} } ) {
        $check->( 'plan list queue.levels[]', $level, "plan list queue.$level->{level}" );
        $check->( 'plan list queue.levels[].plans[]', $_, "plan list queue.$level->{level}.plans[]" ) for @{ $level->{plans} };
    }
    my $iq = doc( $self, 'issue-list-queue.json' );
    $top->( $iq, 'issue list queue' );
    foreach my $b ( @{ $iq->{blockers} } ) {
        $check->( 'issue list queue.blockers[]', $b, 'issue list queue.blockers[]' );
        $issue->( $b->{issue}, 'issue list queue.blockers[].issue' );
    }
    foreach my $level ( @{ $iq->{levels} } ) {
        $check->( 'issue list queue.levels[]', $level, "issue list queue.$level->{level}" );
        $issue->( $_, "issue list queue.$level->{level}.issues[]" ) for @{ $level->{issues} };
    }
    $top->( doc( $self, 'offline-status.json' ), 'offline status' );
    my $e    = doc( $self, 'error.json' );
    my @keys = AAPP::JSON::key_order($e);
    push @errors, 'error document: envelope differs' if join( ',', @keys[ 0 .. $#env ] ) ne join( ',', @env );
    push @errors, "error document: [@keys[ @env .. $#keys ]] differs" if join( ',', @keys[ @env .. $#keys ] ) ne join( ',', @{ $tables{'error document'} // [] } );
    $seen{'error document'} = 1;
    $check->( 'error', $e->{error}, 'error' );
    my @unseen = grep { !$seen{$_} && $_ ne 'status.offline' && $_ ne 'status.templates.drifted[]' } sort keys %tables;
    push @errors, "tables with no object in the fixture: @unseen" if @unseen;
    $self->true_or_die( !@errors, 'every object matches its reference table', join( "\n", @errors ) );
    return 1;
}

sub test_absent_values_are_null
{
    my ($self) = @_;
    my ( undef, undef, $pid ) = split( ' ', AAPP::Tests::read_text('ids.txt') );
    my ($i3) = by_id( doc( $self, 'list.json' )->{issues}, '#3' );
    $self->true_or_die( !defined $i3->{$_}, "#3's $_ is null" ) for qw(plan blocks queue branch tracker);
    $self->true_or_die( exists $i3->{plan} && exists $i3->{tracker}, 'absent values are present as null' );
    $self->eq_or_die( "$i3->{offline}", 'false', "#3's offline is false" );
    my $st = doc( $self, 'status.json' );
    my ($plan) = grep { $_->{id} eq $pid } @{ $st->{plans}{items} };
    $self->eq_or_die( scalar( @{ $plan->{members} } ), 0, 'a plan without members has an empty list' );
    $self->eq_or_die( scalar( @{ $st->{templates}{drifted} } ), 0, 'no drifted templates: an empty list' );
    return 1;
}

sub test_text_verbatim
{
    my ($self) = @_;
    my ($i1)  = by_id( doc( $self, 'list.json' )->{issues}, '#1' );
    my ($q1)  = by_id( doc( $self, 'status.json' )->{issues}{queue}, '#1' );
    $self->eq_or_die( $i1->{symptom}, $SYM, 'the symptom in issue list' );
    $self->eq_or_die( $q1->{symptom}, $SYM, 'the symptom in status' );
    return 1;
}

sub test_issue_notes_count
{
    my ($self) = @_;
    my $issues = doc( $self, 'list.json' )->{issues};
    $self->eq_or_die( ( by_id( $issues, '#1' ) )[0]{notes}, 2, '#1 has two notes' );
    $self->eq_or_die( ( by_id( $issues, '#2' ) )[0]{notes}, 0, '#2 has none' );
    $self->true_or_die( AAPP::Tests::read_text('list.json') . AAPP::Tests::read_text('status.json') !~ /secret/, 'no note text in the documents' );
    return 1;
}

sub test_repository_remote
{
    my ($self) = @_;
    my $want = 'https://example.com/acme/app.git';
    $self->eq_or_die( doc( $self, 'status.json' )->{repository}{remote}{url}, $want, 'status: the URL without credentials' );
    my $remote = doc( $self, 'list.json' )->{repository}{remote};
    $self->eq_or_die( "$remote->{name} $remote->{url}", "origin $want", 'issue list: name and URL' );
    $self->true_or_die( AAPP::Tests::read_text('status.json') . AAPP::Tests::read_text('list.json') !~ /s3cret/, 'no credentials anywhere' );
    $self->ok_cmd( 'git', 'remote', 'remove', 'origin' );
    save( $self, 'nore.json',  'issue', 'list', 'json' );
    save( $self, 'nores.json', 'status', 'json' );
    $self->true_or_die( !defined doc( $self, 'nore.json' )->{repository}{remote},  'issue list without a remote: null' );
    $self->true_or_die( !defined doc( $self, 'nores.json' )->{repository}{remote}, 'status without a remote: null' );
    return 1;
}

sub test_local_path_setting
{
    my ($self) = @_;
    my $root = Cwd::getcwd();
    save( $self, 'here.json', 'issue', 'list', 'json' );
    $self->eq_or_die( doc( $self, 'here.json' )->{repository}{root}, $root, 'the root by default' );
    $self->ok_cmd( 'git', 'config', 'aapp.jsonLocalPath', 'false' );
    save( $self, 'nopath.json',  'issue', 'list', 'json' );
    save( $self, 'nopaths.json', 'status', 'json' );
    $self->true_or_die( !defined doc( $self, 'nopath.json' )->{repository}{root},  'issue list: root is null' );
    $self->true_or_die( !defined doc( $self, 'nopaths.json' )->{repository}{root}, 'status: root is null' );
    $self->true_or_die( index( AAPP::Tests::read_text('nopath.json') . AAPP::Tests::read_text('nopaths.json'), $root ) < 0, 'no local path anywhere' );
    return 1;
}

sub test_group_nests_members
{
    my ($self) = @_;
    my ( $gid, $mid ) = split( ' ', AAPP::Tests::read_text('ids.txt') );
    my $items = doc( $self, 'status.json' )->{plans}{items};
    my ($g)   = grep { $_->{id} eq $gid } @{$items};
    $self->eq_or_die( $g->{type}, 'group', 'the group' );
    $self->eq_or_die( join( ',', map { $_->{id} } @{ $g->{members} } ), $mid, 'its members' );
    $self->eq_or_die( $g->{members}[0]{group}, $gid, 'a member names its group' );
    $self->eq_or_die( $g->{requests}{pending}, 0, "the group's ledger counts its requests" );
    $self->true_or_die( !grep( { $_->{id} eq $mid } @{$items} ), 'members are not listed again at the top' );
    return 1;
}

sub test_pickup_objects
{
    my ($self) = @_;
    my $st = doc( $self, 'status.json' );
    my ($p) = grep { ( $_->{title} // '' ) eq 'Linked Idea' } @{ $st->{pickup}{items} };
    $self->eq_or_die( join( '|', AAPP::JSON::key_order($p) ), 'title|text|files', 'the item keys' );
    $self->eq_or_die( $p->{text}, 'see `.plans/pickup/kept.md` and `.plans/pickup/gone.md`.', 'its text' );
    $self->eq_or_die( join( ',', @{ $p->{files} } ), '.plans/pickup/kept.md', 'existing files only' );
    $self->match_or_die( AAPP::Tests::read_text('status.json.err'), qr/\Q.plans\/pickup\/gone.md\E/, 'the missing file is a line on stderr' );
    return 1;
}

sub test_same_items_as_terminal
{
    my ($self) = @_;
    my $term = $self->run_aapp('status')->{out};
    my ( $issues ) = $term =~ /ISSUES(.*?)PLANS/s;
    my ( $plans )  = $term =~ /PLANS(.*?)PICKUP/s;
    my ( $pickup ) = $term =~ /PICKUP(.*?)\n\n/s;
    my $tq = join( ',', $issues =~ /^  (#[0-9]+)/mg );
    my $tp = join( ',', $plans =~ /^  • (P-[0-9]+)/mg );
    my $ti = join( '|', $pickup =~ /^  - \[ \] (.*)$/mg );
    my $st = doc( $self, 'status.json' );
    $self->true_or_die( $tq ne '', 'the terminal briefing lists queued issues' );
    $self->eq_or_die( join( ',', map { $_->{id} } @{ $st->{issues}{queue} } ), $tq, 'the queue' );
    $self->eq_or_die( join( ',', map { $_->{id} } @{ $st->{plans}{items} } ),  $tp, 'the plans' );
    $self->eq_or_die( join( '|', map { $_->{title} || $_->{text} } @{ $st->{pickup}{items} } ), $ti, 'the pickup items' );
    return 1;
}

sub test_failure_is_error_document
{
    my ($self) = @_;
    my $e = doc( $self, 'error.json' );
    $self->true_or_die( exit_of('error.json') != 0, 'a failing run exits non-zero' );
    $self->eq_or_die( $e->{command}, 'status', 'the command' );
    $self->true_or_die( exists $e->{error} && !exists $e->{overview}, 'the error document, not the status document' );
    $self->true_or_die( AAPP::Tests::read_text('status.err') !~ /aapp\.statusItemsMax/, 'no copy of the message on stderr' );
    return 1;
}

sub test_state_from_rc
{
    my ($self) = @_;
    my $ls = doc( $self, 'list.json' );
    $self->eq_or_die( $ls->{state},   'notice',            'a clean success is notice' );
    $self->eq_or_die( $ls->{version}, JSON_FORMAT_VERSION, 'the version' );
    $self->eq_or_die( JSON_FORMAT_VERSION, '2.0', 'raised to 2.0' );
    $self->eq_or_die( doc( $self, 'error.json' )->{state}, 'error', 'the error document is error' );
    $self->true_or_die( !exists $ls->{notices} && !exists doc( $self, 'error.json' )->{notices}, 'no notices in either' );
    my ( $rc, $warned ) = AAPP::JSON::decode( AAPP::JSON::result_document( 'demo', { rc => RETURN_WARN, message => 'Done, with a warning.', data => {} } ) );
    $self->eq_or_die( $warned->{state}, 'warning', 'RETURN_WARN is warning' );
    $self->eq_or_die( $EXIT_FOR{ RETURN_WARN() }, 0, 'and exits 0' );
    return 1;
}

# Usage     : my $dir = tracker_project($self)
# Purpose   : A second project with one issue and an aapp-issue-tracker provider that lists issues
#             (<dir>.t/list) or fails on a step (<dir>.t/fail.<step>); the test is moved into it.
# Returns   : The provider's control folder.
sub tracker_project
{
    my ($self) = @_;
    my $tr = "$self->{dir}.tr";
    my $t  = "$self->{dir}.t";
    File::Path::make_path( $tr, $t );
    chdir($tr) or die "cannot enter $tr: $!\n";
    $self->init_project();
    $self->ok_cmd( 'git', 'config', $_->[0], $_->[1] ) for [ 'aapp.offlineEnabled', 'false' ], [ 'aapp.pluginTimeout', '5' ];
    AAPP::Tests::write_text( '.plans/ISSUES.md', join( "\n", '# Issues', '',
        '| # | Sev | Type | Date | Location | Symptom / Problem | Target Plan / Fix | Status |', '| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |',
        '| #1 | `Low` | `CLI` | 2026-10-01 | `src/a.sh` | Defect one. |  | 🟡 `Incubated` |' ) . "\n" );
    AAPP::Tests::write_text( '.plans/issues_road_map.md', "# 🗺️ Issue Work Queue\n\n## 🧱 Plan Blockers\n\n## 📋 Queued\n" );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture', '--no-verify' );
    File::Path::make_path('.agents/skills/aapp-issue-tracker');
    AAPP::Tests::write_text( '.agents/skills/aapp-issue-tracker/run', <<"EOF" );
#!/bin/sh
cat > /dev/null
step="\${AAPP_PLUGIN_STEP#issue.}"
[ -f "$t/fail.\$step" ] && exit 3
if [ "\$step" = "list" ]; then [ -f "$t/list" ] && cat "$t/list" > "\$AAPP_PLUGIN_LIST"; echo '{"status": "ok", "handled": "list"}'
else echo '{"status": "ok"}'; fi
EOF
    chmod( 0755, '.agents/skills/aapp-issue-tracker/run' ) or die "cannot chmod the provider: $!\n";
    return $t;
}

sub test_sync_warning_on_stderr
{
    my ($self) = @_;
    my $t = tracker_project($self);
    AAPP::Tests::write_text( "$t/fail.list", '' );
    my $r = save( $self, 'sync.json', 'issue', 'list', 'json' );
    $self->eq_or_die( $r->{exit}, 0, 'a failing tracker listing does not fail the run' );
    $self->eq_or_die( doc( $self, 'sync.json' )->{command}, 'issue list', 'stdout holds the one document' );
    $self->match_or_die( $r->{err}, qr/^\[ WARN\s*\] \[ issue:list \] .*aapp-issue-tracker/m, 'the warning on stderr' );
    return 1;
}

sub test_error_codes
{
    my ($self) = @_;
    my $code = sub {
        my $e = doc( $self, $_[0] )->{error};
        return join( ',', $e->{code}, $e->{aapp_config} // 'null' );
    };
    my $u1 = save( $self, 'e-usage.json',  'issue', 'list', 'sideways', 'json' );
    my $u2 = save( $self, 'e-usage2.json', 'status', 'short', 'json' );
    $self->true_or_die( $u1->{exit} != 0 && $u2->{exit} != 0, 'usage errors exit non-zero' );
    $self->eq_or_die( $code->('e-usage.json'),  'usage,null', 'issue list sideways' );
    $self->eq_or_die( $code->('e-usage2.json'), 'usage,null', 'status short json' );
    save( $self, 'e-missing.json', 'issue', 'note', 'json' );
    $self->match_or_die( doc( $self, 'e-missing.json' )->{error}{message}, qr/^<num> is missing/, 'a missing argument keeps its <' );
    $self->eq_or_die( $code->('error.json'),    'invalid-setting,aapp.statusItemsMax', 'a bad setting names it' );
    my $nf = save( $self, 'e-notfound.json', 'plan', 'status', 'P-999', 'json' );
    $self->eq_or_die( $nf->{exit}, 3, 'a plan not found exits 3' );
    $self->eq_or_die( $code->('e-notfound.json'), 'not-found,null', 'a plan not found' );
    $self->true_or_die( ( $nf->{err} // '' ) !~ /No plan/, 'its message is not repeated on stderr' );
    my $plain = "$self->{dir}.plain";
    File::Path::make_path($plain);
    $self->ok_cmd( 'git', 'init', '-q', $plain );
    my $f = $self->run_cmd( 'sh', '-c', 'cd "$1" && aapp issue list json', 'sh', $plain );
    AAPP::Tests::write_text( 'e-failed.json', $f->{out} );
    $self->true_or_die( $f->{exit} != 0, 'a repository without the kit fails' );
    $self->eq_or_die( $code->('e-failed.json'), 'failed,null', 'a failure' );
    my $t = tracker_project($self);
    AAPP::Tests::write_text( "$t/list",
        '{"id": "#1", "sev": "Low", "type": "CLI", "date": "2026-10-01", "location": "`src/a.sh`", "symptom": "Defect one.", "status": "open"}' . "\n" );
    my $c = save( $self, 'e-confirm.json', 'issue', 'list', 'json' );
    $self->true_or_die( $c->{exit} != 0, 'a needed answer fails a JSON run' );
    $self->eq_or_die( $code->('e-confirm.json'), 'confirm-needed,null', 'it never waits for an answer' );
    return 1;
}

sub test_plan_active_buffer_relative
{
    my ($self) = @_;
    save( $self, 'active.json', 'plan', 'active', 'json' );
    my $d    = doc( $self, 'active.json' );
    my @keys = AAPP::JSON::key_order($d);
    $self->eq_or_die( join( ',', @keys[ -3 .. -1 ] ), 'active,previous,buffer', 'its fields in order' );
    $self->match_or_die( $d->{buffer}, qr{^\.git/aapp_active_plan\z}, 'the buffer repo-relative' );
    return 1;
}

sub test_json_group_landing
{
    my ($self) = @_;
    $self->fresh_repo('json-landing');
    my ($fid) = $self->group_drafted( 'json-feature', 'unfrozen' );
    my ( $pid, undef, $parent ) = $self->group_drafted( 'json-parent', 'unfrozen' );
    $self->eq_or_die( $self->verb_call( 'group', 'landing', $pid, 'parent' )->{exit}, 0, 'the second group lands on its parent' );
    $self->eq_or_die( $self->verb_call( 'plan', 'freeze', $pid )->{exit}, 0, 'frozen' );
    $self->eq_or_die( $self->verb_call( 'group', 'start', $pid, 'base', $parent )->{exit}, 0, 'started' );
    my ( undef, $doc ) = AAPP::JSON::decode( $self->verb_call( 'status', 'json' )->{out} );
    my %g = map { ( $_->{id} => $_ ) } grep { $_->{type} eq 'group' } @{ $doc->{plans}{items} };
    $self->eq_or_die( $g{$fid}{landing}, 'feature', 'a feature group carries landing feature' );
    $self->eq_or_die( $g{$pid}{landing}, 'parent',  'a parent group carries landing parent' );
    $self->true_or_die( exists $g{$pid}{feature_branch} && !defined $g{$pid}{feature_branch}, 'feature_branch is null for a parent group' );
    return 1;
}

sub test_json_open_corrections
{
    my ($self) = @_;
    $self->fresh_repo('json-corrections');
    AAPP::Tests::plan_write(
        '.plans/done/P152-old.md',
        AAPP::Tests::plan_fixture(
            'Plan P-152: Old', [ 'Target Issue' => 'none', 'Plan ID' => 'P-152', Status => '✅ Done', Base => 'main' ],
            [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, '- [x] `src/a.py` -> shipped' ]
        )
    );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture: archived P-152', '--no-verify' );
    my $branch = $self->ok_cmd( 'git', 'rev-parse', '--abbrev-ref', 'HEAD' )->{out} =~ s/\s+\z//r;
    $self->ok_cmd( 'git', 'branch', 'develop', 'HEAD' ) if $branch ne 'develop';
    my ( undef, $none ) = AAPP::JSON::decode( $self->verb_call( 'status', 'json' )->{out} );
    $self->true_or_die( ref( $none->{corrections} ) eq 'ARRAY' && !@{ $none->{corrections} }, 'no correction: an empty list' );
    $self->eq_or_die( $self->verb_call( 'amend', 'archived', 'P-152', 'file', 'src/a.py', 'fix a' )->{exit}, 0, 'C1 requested' );
    $self->eq_or_die( $self->verb_call( 'amend', 'archived', 'P-152', 'file', 'src/b.py', 'fix b' )->{exit}, 0, 'C2 requested' );
    $self->eq_or_die( $self->verb_call( 'amend', 'approve', 'P-152', '2' )->{exit}, 0, 'C2 approved' );
    my ( undef, $doc ) = AAPP::JSON::decode( $self->verb_call( 'status', 'json' )->{out} );
    my @c = @{ $doc->{corrections} // [] };
    $self->eq_or_die( join( ',', AAPP::JSON::key_order( $c[0] // {} ) ), 'plan_id,correction,by,in_work', 'each correction\'s keys, in order' );
    $self->eq_or_die( join( ' ', map { "$_->{plan_id}:$_->{correction}:$_->{by}:" . ( $_->{in_work} ? 'true' : 'false' ) } @c ), 'P-152:1:—:false P-152:2:—:true', 'the open corrections' );
    my @keys = AAPP::JSON::key_order($doc);
    my ($at) = grep { $keys[$_] eq 'corrections' } 0 .. $#keys;
    $self->eq_or_die( defined $at ? $keys[ $at - 1 ] : '', 'plans', '`corrections` follows `plans`' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
