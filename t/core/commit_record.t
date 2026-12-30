package AAPP::T::Core::CommitRecord;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd             ();
use File::Path      ();
use POSIX           ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/core/commit_record.md. Run alone: prove -l t/core/commit_record.t
# Each test starts from its own copy of an initialized project whose git hooks run. Its record starts long
# ago (record_from), so a commit of the test's own second is not taken as older than the record.

our $RECORD = '.git/aapp-commits';

# Usage     : fixture($self)
# Purpose   : An initialized project, the kit's hooks on.
# Returns   : 1
sub fixture { my ($self) = @_; return $self->init_project(); }

# Usage     : record_from($self)
# Purpose   : Starts the record in 2001 with the commits the project has.
# Returns   : 1
sub record_from
{
    my ($self) = @_;
    AAPP::Tests::write_text( $RECORD, "started 1000000000\n" . $self->ok_cmd( 'git', 'rev-list', '--all' )->{out} );
    return 1;
}

# Usage     : my $sha = head($self [, $dir])
# Purpose   : The full hash of a checkout's HEAD.
# Returns   : The hash.
sub head { my ( $self, $dir ) = @_; return $self->ok_cmd( 'git', '-C', $dir // '.', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r; }

# Usage     : my @hashes = missing($self, @commits)
# Purpose   : AAPP::CommitRecord::missing in a fork of the test, in the current directory.
# Returns   : Its answer.
sub missing { my ( $self, @commits ) = @_; return @{ $self->perl_call( {}, 'AAPP::CommitRecord', 'missing', @commits )->{ret} }; }

# Usage     : recorded($self, 'an amend')  /  unrecorded($self, 'a clean revert', $call)
# Purpose   : HEAD has its record; or has none, and the call printed the line that names it and the command.
# Returns   : 1
sub recorded { my ( $self, $label ) = @_; return $self->eq_or_die( join( ' ', missing( $self, head($self) ) ), '', "$label is recorded" ); }

sub unrecorded
{
    my ( $self, $label, $r ) = @_;
    my $head = head($self);
    $self->eq_or_die( join( ' ', missing( $self, $head ) ), $head, "$label is not recorded" );
    my $short = $self->ok_cmd( 'git', 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+\z//r;
    $self->match_or_die( AAPP::Tests::output_text($r), qr/\Q$short\E did not pass the kit's checks\. Check it and record it: aapp commit adopt \Q$short\E/, "$label names the command" );
    return 1;
}

# Usage     : my $r = made($self, 'a.txt', "text\n" [, @commit_arguments])
# Purpose   : Writes a file, stages it and commits it with git, the hooks on.
# Returns   : The commit's call result; dies when git refuses it.
sub made
{
    my ( $self, $file, $text, @args ) = @_;
    AAPP::Tests::write_text( $file, $text );
    $self->ok_cmd( 'git', 'add', $file );
    return $self->ok_cmd( 'git', 'commit', '-qm', "docs: $file", @args );
}

sub test_record_add_and_missing
{
    my ($self) = @_;
    my $first = head($self);
    my $dead  = 'dead' x 10;
    unlink($RECORD);
    $self->perl_call( {}, 'AAPP::CommitRecord', 'add', $first );
    $self->true_or_die( !-e $RECORD, 'add starts no record' );
    $self->eq_or_die( join( ' ', missing( $self, $dead ) ), '', 'without a record nothing is missing' );
    made( $self, 'a.txt', "a\n" );
    $self->true_or_die( -s $RECORD, 'post-commit starts it' );

    # The committer date decides, not the author's.
    AAPP::Tests::write_text( $RECORD, "started 1500000000\n" );
    my %at;
    foreach my $when ( 1499999999, 1500000000, 1500000001 ) {
        local $ENV{GIT_COMMITTER_DATE} = "$when +0000";
        local $ENV{GIT_AUTHOR_DATE}    = '1600000000 +0000';
        $at{$when} = $self->ok_cmd( 'git', 'commit-tree', 'HEAD^{tree}', '-m', "at $when" )->{out} =~ s/\s+\z//r;
    }
    $self->eq_or_die( join( ' ', missing( $self, @at{ 1499999999, 1500000000, 1500000001 } ) ), $at{1500000001}, 'the start second and before count as recorded' );
    $self->eq_or_die( join( ' ', missing( $self, $dead ) ), $dead, 'an unknown commit is missing' );
    my $short = substr( $at{1500000001}, 0, 12 );
    $self->eq_or_die( join( ' ', missing( $self, $short, $at{1500000001} ) ), $at{1500000001}, 'a commit given twice is named once, in full' );

    $self->ok_cmd( 'git', 'worktree', 'add', '-q', '--detach', '../second' );
    $self->in_dir( '../second', sub { $self->perl_call( {}, 'AAPP::CommitRecord', 'add', $at{1500000001} ) } );
    $self->eq_or_die( join( ' ', missing( $self, $at{1500000001} ) ), '', 'added in one worktree, found in another' );

    my @pids;
    foreach my $writer ( 1, 2 ) {
        my $pid = fork() // die "cannot fork: $!\n";
        if ( $pid == 0 ) {
            my $ok = eval {
                require AAPP::CommitRecord;
                AAPP::Tests::fresh_process();
                AAPP::CommitRecord::add( sprintf( '%d%039d', $writer, $_ ) ) foreach 1 .. 100;
                1;
            };
            POSIX::_exit( $ok ? 0 : 1 );
        }
        push @pids, $pid;
    }
    foreach my $pid (@pids) {
        waitpid( $pid, 0 );
        $self->eq_or_die( $?, 0, 'a writer ends well' );
    }
    my @lines = grep {/\A[12]0[0-9]{38}\z/} split( /\n/, AAPP::Tests::read_text($RECORD) );
    $self->eq_or_die( scalar(@lines), 200, 'two writers at once lose no line' );
    return 1;
}

sub test_checked_commit_recorded
{
    my ($self) = @_;
    unlink($RECORD);
    $self->ok_cmd( 'git', 'config', 'core.sharedRepository', 'group' );
    made( $self, 'a.txt', "a\n" );
    $self->eq_or_die( ( stat($RECORD) )[2] & 0060, 0060, 'the group may write the record' );
    record_from($self);
    made( $self, 'a.txt', "a2\n" );
    recorded( $self, 'a commit' );
    made( $self, 'a.txt', "a3\n", '--amend' );
    recorded( $self, 'an amend' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'docs: nothing changed', '--allow-empty' );
    recorded( $self, 'an empty commit' );
    AAPP::Tests::write_text( 'b.txt', "b\n" );
    AAPP::Tests::write_text( 'c.txt', "c\n" );
    $self->ok_cmd( 'git', 'add', 'b.txt', 'c.txt' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'docs: one path', '--', 'b.txt' );
    recorded( $self, 'a commit of one path with another staged' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'docs: the other path' );
    made( $self, 'a.txt', "a4\n", '-m', 'This reverts commit 1234567.' );
    recorded( $self, 'a commit with a revert message written by hand' );

    # A pick that conflicts is committed by hand, with the hooks.
    $self->ok_cmd( 'git', 'checkout', '-qb', 'side', 'HEAD~1' );
    made( $self, 'a.txt', "side\n" );
    $self->ok_cmd( 'git', 'checkout', '-q', '-' );
    $self->fail_cmd( 'git', 'cherry-pick', 'side' );
    AAPP::Tests::write_text( 'a.txt', "both\n" );
    $self->ok_cmd( 'git', 'add', 'a.txt' );
    $self->ok_cmd( 'git', 'commit', '-q', '--no-edit' );
    recorded( $self, 'a pick committed after its conflict' );

    # A pre-commit of the project's own that formats the file and stages it.
    my $hooks = Cwd::getcwd() . '/formatting';
    File::Path::make_path($hooks);
    foreach my $path ( glob('.githooks/*') ) {
        my ($name) = $path =~ m{([^/]+)\z};
        next if !-f $path || $name eq 'pre-commit';
        symlink( Cwd::getcwd() . "/$path", "$hooks/$name" ) or die "cannot link $name: $!\n";
    }
    AAPP::Tests::write_text( "$hooks/pre-commit", "#!/bin/sh\necho formatted >> a.txt\ngit add a.txt\nexec '" . Cwd::getcwd() . "/.githooks/pre-commit' \"\$@\"\n" );
    chmod( 0755, "$hooks/pre-commit" ) or die "cannot chmod the hook: $!\n";
    $self->ok_cmd( 'git', 'config', 'core.hooksPath', $hooks );
    made( $self, 'a.txt', "a5\n" );
    $self->match_or_die( $self->ok_cmd( 'git', 'show', 'HEAD:a.txt' )->{out}, qr/^formatted$/m, 'the hook formatted the file' );
    recorded( $self, 'a commit whose hook formats a file' );
    return 1;
}

sub test_skipped_checks_not_recorded
{
    my ($self) = @_;
    record_from($self);
    unrecorded( $self, 'a commit with --no-verify', made( $self, 'a.txt', "a\n", '--no-verify' ) );
    made( $self, 'a.txt', "a2\n" );
    recorded( $self, 'the next commit' );
    unrecorded( $self, 'its amend with --no-verify', made( $self, 'a.txt', "a3\n", '--amend', '--no-verify' ) );
    made( $self, 'b.txt', "b\n" );
    unrecorded( $self, 'a clean revert', $self->ok_cmd( 'git', 'revert', '--no-edit', 'HEAD' ) );
    unrecorded( $self, 'a clean pick', $self->ok_cmd( 'git', 'cherry-pick', 'HEAD~1' ) );

    # commit-msg on its own writes no mark.
    AAPP::Tests::write_text( 'msg.txt', "docs: a message\n" );
    $self->ok_cmd( '.githooks/commit-msg', 'msg.txt' );
    unlink('msg.txt');
    $self->true_or_die( !-e '.git/aapp-commit-mark', 'commit-msg without pre-commit leaves no mark' );

    # The mark of a commit that git then refuses does not record the next one.
    AAPP::Tests::write_text( 'c.txt', "c\n" );
    $self->ok_cmd( 'git', 'add', 'c.txt' );
    $self->fail_cmd( 'git', 'commit', '-qm', 'docs: ' . 'x' x 100 );
    unrecorded( $self, 'a commit after a refused one', $self->ok_cmd( 'git', 'commit', '-qm', 'docs: c.txt', '--no-verify' ) );
    {
        local $ENV{SKIP_BLAST_RADIUS} = '1';
        unrecorded( $self, 'a commit with SKIP_BLAST_RADIUS', made( $self, 'd.txt', "d\n" ) );
    }
    $self->hookless();
    made( $self, 'e.txt', "e\n" );
    $self->eq_or_die( join( ' ', missing( $self, head($self) ) ), head($self), 'a commit under another core.hooksPath is not recorded' );
    return 1;
}

# Usage     : my @new = rebased($self, $edit)
# Purpose   : Rebases the current branch onto 'moved' with the todo list edited by a sed expression; its
#             output must not name a commit without a record.
# Returns   : The branch's new hashes, oldest first.
sub rebased
{
    my ( $self, $edit ) = @_;
    local $ENV{GIT_SEQUENCE_EDITOR} = 'sed -i.bak ' . ( $edit // "''" );
    local $ENV{GIT_EDITOR}          = 'true';
    my $r = $self->ok_cmd( 'git', 'rebase', '-i', 'moved' );
    $self->true_or_die( index( AAPP::Tests::output_text($r), 'did not pass' ) < 0, 'a rebase prints no line for its steps', AAPP::Tests::output_text($r) );
    return split( /\n/, $self->ok_cmd( 'git', 'rev-list', '--reverse', 'moved..HEAD' )->{out} );
}

# Usage     : my @old = branch_of($self, 'work', [ 'a.txt' ], [ 'b.txt', '--no-verify' ])
# Purpose   : A branch from the one commit of the tests' start, a commit for each file with its arguments.
# Returns   : Its hashes, oldest first.
sub branch_of
{
    my ( $self, $name, @commits ) = @_;
    $self->ok_cmd( 'git', 'checkout', '-qb', $name, 'start' );
    my @made;
    foreach my $commit (@commits) {
        my ( $file, @args ) = @{$commit};
        made( $self, $file, "$name\n", @args );
        push @made, head($self);
    }
    return @made;
}

sub test_rewrite_carries_record
{
    my ($self) = @_;
    record_from($self);
    $self->ok_cmd( 'git', 'branch', 'start' );
    $self->ok_cmd( 'git', 'checkout', '-qb', 'moved' );
    made( $self, 'shared.txt', "moved\n" );

    branch_of( $self, 'one', ['a.txt'], [ 'b.txt', '--no-verify' ], ['c.txt'] );
    my @new = rebased($self);
    $self->eq_or_die( join( ' ', missing( $self, @new ) ), $new[1], 'a rebase keeps what was recorded, and no more' );

    branch_of( $self, 'two', ['a.txt'], ['b.txt'], ['c.txt'] );
    @new = rebased( $self, "'2s/^pick/squash/;3s/^pick/fixup/'" );
    $self->eq_or_die( scalar(@new), 1, 'squashed and fixed up into one' );
    $self->eq_or_die( join( ' ', missing( $self, @new ) ), '', 'recorded: all its commits were' );

    branch_of( $self, 'three', ['a.txt'], [ 'b.txt', '--no-verify' ] );
    @new = rebased( $self, "'2s/^pick/fixup/'" );
    $self->eq_or_die( join( ' ', missing( $self, @new ) ), "@new", 'not recorded: one of its commits was not' );

    # A conflict: resolved in the commit's own file, then with another file added to it.
    foreach my $case ( [ 'four', '' ], [ 'five', 'extra.txt' ] ) {
        my ( $name, $extra ) = @{$case};
        branch_of( $self, $name, ['shared.txt'] );
        $self->fail_cmd( 'git', 'rebase', 'moved' );
        AAPP::Tests::write_text( $_, "$name resolved\n" ) foreach grep { $_ ne '' } 'shared.txt', $extra;
        $self->ok_cmd( 'git', 'add', grep { $_ ne '' } 'shared.txt', $extra );
        local $ENV{GIT_EDITOR} = 'true';
        local $ENV{SKIP_BLAST_RADIUS} = '1';
        $self->ok_cmd( 'git', 'rebase', '--continue' );
        my $new = head($self);
        $self->eq_or_die( join( ' ', missing( $self, $new ) ), ( $extra eq '' ? '' : $new ), "a conflict resolved, other file: '$extra'" );
    }
    return 1;
}

# Usage     : my ($landed, $all) = fix_landed($self, $issue, $file [, @commit_arguments])
# Purpose   : A mini plan of an issue opened on the current branch, one commit made in its worktree, and
#             landed.
# Returns   : The branch's new commit, and what the landing printed.
sub fix_landed
{
    my ( $self, $issue, $file, @args ) = @_;
    my $on = $self->ok_cmd( 'git', 'rev-parse', '--abbrev-ref', 'HEAD' )->{out} =~ s/\s+\z//r;
    my ($m) = @{ $self->perl_call( {}, 'AAPP::MiniPlan', 'mini', 'issue', $issue )->{ret} };
    my ( undef, $wt ) = @{ $self->perl_call( {}, 'AAPP::MiniPlan', 'worktree', $m, $on, 'Test' )->{ret} };
    my @head = ( "🩹 Issue Fix $m->{label}", 'Plan ID' => $m->{label}, Status => '⚡ In Development', Worktree => "$m->{wt_rel} ($m->{branch})" );
    $self->perl_call( {}, 'AAPP::MiniPlan', 'write_file', Cwd::getcwd() . "/.plans/$m->{file_rel}", \@head, 'A test fix.', $file );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', $m->{file_rel} );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', "test: open $m->{name}", '--no-verify' );
    my $made = $self->in_dir( $wt, sub { made( $self, $file, "$issue\n", @args ); return head($self); } );
    my $r = $self->perl_call( {}, 'AAPP::MiniPlan', 'land', $m, Cwd::getcwd() . "/.plans/$m->{file_rel}", $on, "fix: issue $issue", '' );
    unlink(".plans/$m->{file_rel}");
    return ( $made, head($self), AAPP::Tests::output_text($r) );
}

sub test_kit_commits_recorded
{
    my ($self) = @_;
    record_from($self);
    my $on = $self->ok_cmd( 'git', 'rev-parse', '--abbrev-ref', 'HEAD' )->{out} =~ s/\s+\z//r;

    # The merges the kit makes.
    $self->ok_cmd( 'git', 'branch', 'topic' );
    made( $self, 'a.txt', "a\n" );
    $self->ok_cmd( 'git', 'checkout', '-q', 'topic' );
    my $before = -s $RECORD;
    $self->perl_call( {}, 'AAPP::Plan', '_merge_in', '.', $on, {} );
    $self->eq_or_die( -s $RECORD, $before, 'a merge that only moved forward records nothing' );
    made( $self, 'b.txt', "b\n" );
    $self->ok_cmd( 'git', 'checkout', '-q', $on );
    made( $self, 'c.txt', "c\n" );
    $self->perl_call( {}, 'AAPP::Plan', '_merge_in', '.', 'topic', {} );
    $self->eq_or_die( $self->ok_cmd( 'git', 'log', '-1', '--format=%P' )->{out} =~ tr/ //, 1, 'a merge commit was made' );
    recorded( $self, "the kit's merge" );

    # The squash of a plan's branch.
    $self->ok_cmd( 'git', 'checkout', '-qb', 'plan/P9-squash' );
    my $base = head($self);
    made( $self, 'd.txt', "d\n" );
    made( $self, 'e.txt', "e\n" );
    my $pf = Cwd::getcwd() . '/.plans/current/P9-squash.md';
    AAPP::Tests::plan_write( $pf, AAPP::Tests::plan_fixture( 'Plan P-9: Squash', [ 'Plan ID' => 'P-9', Status => '⚡ In Development', Commits => 'none' ] ) );
    my %sq = ( do => 1, br => 'plan/P9-squash', wt => Cwd::getcwd(), target => $on, base => $base );
    $self->eq_or_die( $self->perl_call( {}, 'AAPP::Plan', 'sq_run', $pf, 'P-9', \%sq )->{ret}[0], 1, 'the branch is squashed' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'rev-parse', 'HEAD^' )->{out} =~ s/\s+\z//r, $base, 'into one commit' );
    recorded( $self, 'the squash' );
    unlink($pf);

    # The landing of a fix.
    $self->ok_cmd( 'git', 'checkout', '-q', $on );
    my ( $made, $landed, $all ) = fix_landed( $self, 7, 'f.txt' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'show', '--format=', '--name-only', $landed )->{out} =~ s/\s+\z//r, 'f.txt', 'the fix landed' );
    $self->eq_or_die( join( ' ', missing( $self, $landed ) ), '', 'its landing commit is recorded' );
    ( $made, $landed, $all ) = fix_landed( $self, 8, 'g.txt', '--no-verify' );
    $self->eq_or_die( join( ' ', missing( $self, $landed ) ), $landed, 'the landing of an unrecorded commit is not' );
    my $short = substr( $made, 0, 7 );
    $self->match_or_die( $all, qr/#8 lands with commits that did not pass the kit's checks: \Q$short\E/, 'the warning names that commit' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
