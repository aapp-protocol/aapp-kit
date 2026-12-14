package AAPP::T::Core::Notes;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Path ();
use AAPP::Attribution ();
use AAPP::Constants qw(%EXIT_FOR);
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/notes.md. Run alone: prove -l t/core/notes.t

# Usage     : fixture($self)
# Purpose   : An initialized project.
# Returns   : 1
sub fixture { my ($self) = @_; return $self->init_project(); }

# Usage     : logged($self)
# Purpose   : Turns on the event log of the repository the test runs in, once.
# Returns   : 1
sub logged
{
    my ($self) = @_;
    $self->enable_log( Cwd::getcwd() ) if !@{ $self->{logs} // [] };
    return 1;
}

# Usage     : my $text = note_of($self, $ref, $sha)
# Purpose   : The note on a commit in refs/notes/<ref>.
# Returns   : The note, or '' when there is none.
sub note_of
{
    my ( $self, $ref, $sha ) = @_;
    my $r = $self->run_cmd( 'git', 'notes', "--ref=refs/notes/$ref", 'show', $sha );
    return $r->{exit} == 0 ? $r->{out} : '';
}

# Usage     : my $sha = head($self)
# Purpose   : HEAD's full SHA.
# Returns   : The SHA.
sub head { my ($self) = @_; return $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r; }

# Usage     : my ($sha, $commit) = noted_commit($self, $file, $text, @identity)
# Purpose   : Commits a new file with a staged note ('aapp note stage'), as an AI when an identity
#             (agent, vendor, model tokens) is given; the post-commit hook attaches it.
# Returns   : (the commit's SHA, the commit call's result).
sub noted_commit
{
    my ( $self, $file, $text, @identity ) = @_;
    AAPP::Tests::write_text( $file, "$file\n" );
    $self->ok_cmd( 'git', 'add', $file );
    my $stage = $self->verb_call( 'note', 'stage', 'msg', "feat: add $file", 'text', $text, @identity );
    $self->true_or_die( $stage->{exit} == 0, "aapp note stage for $file exits 0", "$stage->{out}$stage->{err}" );
    my $ref = @identity ? 'refs/notes/ai' : 'refs/notes/commits';
    $self->event_or_die( $stage, 'note', 'stage', ref => $ref );
    my $commit = $self->ok_cmd( 'git', 'commit', '-qm', "feat: add $file" );
    return ( head($self), $commit );
}

# Usage     : my ($sha, $commit) = ai_commit($self, $file)
# Purpose   : Commits a new file with a staged AI note naming Claude.
# Returns   : (the commit's SHA, the commit call's result).
sub ai_commit
{
    my ( $self, $file ) = @_;
    return noted_commit( $self, $file, 'Benchmark score: 98.4%', 'agent', 'Claude', 'vendor', 'Anthropic', 'model', 'claude-3-5' );
}

# Usage     : my $r = note($self, $sha, $identity, $text)
# Purpose   : AAPP::Attribution::attribution_note on a commit; its rc becomes the exit.
# Returns   : The call result, exit set.
sub note
{
    my ( $self, @args ) = @_;
    my $r = $self->lib_call( 'attribution', 'attribution_note', @args );
    $r->{exit} = $EXIT_FOR{ $r->{ret}[0] };
    return $r;
}

# Usage     : attached($self, $r, $ref, $sha)
# Purpose   : The call attached a note to the commit in refs/notes/<ref>: a notes.attach event says so.
# Returns   : 1; dies naming the event when there is none.
sub attached
{
    my ( $self, $r, $ref, $sha ) = @_;
    $self->event_or_die( $r, 'notes', 'attach', sha => $sha, ref => "refs/notes/$ref", action => 'add' );
    return 1;
}

# Usage     : my $r = note_verb($self, $action)
# Purpose   : Runs 'aapp note <action>', which must succeed; once the verb is ported, its event names the action.
# Returns   : The call result; dies naming the output when it fails.
sub note_verb
{
    my ( $self, $action ) = @_;
    my $r = $self->verb_call( 'note', $action );
    $self->true_or_die( $r->{exit} == 0, "aapp note $action exits 0", "$r->{out}$r->{err}" );
    $self->event_or_die( $r, 'note', $action );
    return $r;
}

# Usage     : my $dir = clone_project($self, $name, $remote)
# Purpose   : Another initialized project in ./<name> whose origin, and notes remote, is $remote.
# Returns   : Its absolute path.
sub clone_project
{
    my ( $self, $name, $remote ) = @_;
    my $dir = Cwd::getcwd() . "/$name";
    File::Path::make_path($dir);
    $self->in_dir(
        $dir,
        sub {
            $self->init_project();
            $self->enable_log($dir);
            $self->ok_cmd( 'git', 'remote', 'add', 'origin', $remote );
            $self->ok_cmd( 'git', 'config', 'aapp.notesRemote', 'origin' );
        }
    );
    return $dir;
}

# A600: a bare remote; clone 'one' commits with an AI note and a developer note and pushes both refs;
# clone 'two' pulls them. Then both clones append to the AI note and two pulls (union). Last, two
# sets the manual strategy for refs/notes/commits, both append to the developer note and two pulls.
AAPP::Tests::register_action(
    'A600',
    epoch => 'E0',
    code  => sub {
        my ($self) = @_;
        my $remote = Cwd::getcwd() . '/remote.git';
        $self->ok_cmd( 'git', 'init', '-q', '--bare', $remote );
        my $one = clone_project( $self, 'one', $remote );
        my $sha = $self->in_dir(
            $one,
            sub {
                my ($s) = ai_commit( $self, 'gamma.txt' );
                $self->ok_cmd( 'git', 'notes', '--ref=refs/notes/commits', 'add', '-m', 'Peer review', $s );
                $self->ok_cmd( 'git', 'push', '-q', 'origin', 'HEAD:develop' );
                note_verb( $self, 'push' );
                return $s;
            }
        );
        my $on_remote = $self->run_cmd( 'git', '-C', $remote, 'notes', '--ref=refs/notes/ai', 'show', $sha )->{out};
        my $two       = clone_project( $self, 'two', $remote );
        my ( $pulled, $union, $conflict );
        $self->in_dir(
            $two,
            sub {
                note_verb( $self, 'pull' );
                $pulled = note_of( $self, 'ai', $sha );
                $self->in_dir(
                    $one,
                    sub {
                        $self->ok_cmd( 'git', 'notes', '--ref=refs/notes/ai', 'append', '-m', 'Note from one', $sha );
                        note_verb( $self, 'push' );
                    }
                );
                $self->ok_cmd( 'git', 'notes', '--ref=refs/notes/ai', 'append', '-m', 'Note from two', $sha );
                note_verb( $self, 'pull' );
                $union = note_of( $self, 'ai', $sha );
                $self->ok_cmd( 'git', 'config', 'notes.commits.mergeStrategy', 'manual' );
                $self->in_dir(
                    $one,
                    sub {
                        $self->ok_cmd( 'git', 'notes', '--ref=refs/notes/commits', 'append', '-m', 'First party text', $sha );
                        $self->ok_cmd( 'aapp', 'note', 'push' );
                    }
                );
                $self->ok_cmd( 'git', 'notes', '--ref=refs/notes/commits', 'append', '-m', 'Conflicting second party text', $sha );
                $conflict = $self->run_cmd( 'aapp', 'note', 'pull' );
                $self->run_cmd( 'git', 'notes', 'merge', '--abort' );
            }
        );
        return { %{$conflict}, facts => { on_remote => $on_remote, pulled => $pulled, union => $union } };
    }
);

sub test_notes_land_in_their_own_ref
{
    my ($self) = @_;
    logged($self);
    my ( $alpha, $dev ) = noted_commit( $self, 'alpha.txt', 'Peer review: looks good' );
    attached( $self, $dev, 'commits', $alpha );
    $self->match_or_die( note_of( $self, 'commits', $alpha ), qr/Peer review: looks good/, 'a developer note goes to refs/notes/commits' );
    $self->eq_or_die( note_of( $self, 'ai', $alpha ), '', 'and not to refs/notes/ai' );
    my ( $beta, $ai ) = ai_commit( $self, 'beta.txt' );
    attached( $self, $ai, 'ai', $beta );
    $self->eq_or_die( note_of( $self, 'commits', $beta ), '', 'an AI note does not go to refs/notes/commits' );
    my $text = note_of( $self, 'ai', $beta );
    $self->match_or_die( $text, qr/AI-Agent: Claude/, 'it goes to refs/notes/ai' );
    $self->match_or_die( $text, qr/Benchmark score/,  'with its text' );
    my $r = note( $self, $alpha, 'Claude (Anthropic)', 'Model: test' );
    $self->eq_or_die( $r->{exit}, 0, 'an AI note on alpha' );
    attached( $self, $r, 'ai', $alpha );
    $self->ok_cmd( 'git', 'notes', '--ref=refs/notes/commits', 'remove', $alpha );
    $self->eq_or_die( note_of( $self, 'commits', $alpha ), '', 'the developer note is removed' );
    $self->match_or_die( note_of( $self, 'ai', $alpha ), qr/AI-Agent: Claude/, 'the AI note stays' );
    return 1;
}

sub test_note_appends_and_survives_amend
{
    my ($self) = @_;
    logged($self);
    my ($sha) = ai_commit( $self, 'beta.txt' );
    my $r = note( $self, $sha, 'Antigravity (Google)', 'Secondary review: pass' );
    $self->eq_or_die( $r->{exit}, 0, 'a second note' );
    attached( $self, $r, 'ai', $sha );
    my $text = note_of( $self, 'ai', $sha );
    $self->true_or_die( $text =~ /Claude/ && $text =~ /Antigravity/, 'the note is appended to', $text );
    $self->ok_cmd( 'git', 'config', 'notes.rewriteMode', 'concatenate' );
    $self->ok_cmd( 'git', 'config', '--add', 'notes.rewriteRef', 'refs/notes/ai' );
    AAPP::Tests::write_text( 'beta.txt', "beta.txt\namendment\n" );
    $self->ok_cmd( 'git', 'add', 'beta.txt' );
    $self->ok_cmd( 'git', 'commit', '-q', '--amend', '-m', 'feat: beta amended' );
    $self->match_or_die( note_of( $self, 'ai', head($self) ), qr/AI-Agent: Claude/, 'the amended commit keeps its note' );
    return 1;
}

sub test_note_push_pull_union_merge
{
    my ($self) = @_;
    my $facts = $self->action('A600')->{facts};
    $self->match_or_die( $facts->{on_remote}, qr/AI-Agent: Claude/, 'the remote holds the AI note' );
    $self->match_or_die( $facts->{pulled},    qr/AI-Agent: Claude/, 'pull brings the note' );
    $self->true_or_die( $facts->{union} =~ /Note from one/ && $facts->{union} =~ /Note from two/, 'diverging AI notes merge by union', $facts->{union} );
    return 1;
}

sub test_note_pull_manual_conflict_fails_closed
{
    my ($self) = @_;
    my $r = $self->action('A600');
    $self->true_or_die( $r->{exit} != 0, 'the conflicting pull fails' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/conflict|git notes merge --commit/i, 'the refusal says how to resolve it' );
    return 1;
}

sub test_rewrite_ref_only_once_ref_exists
{
    my ($self) = @_;
    my $listed = sub { return $self->run_cmd( 'git', 'config', '--get-all', 'notes.rewriteRef' )->{out} };
    my $status = $self->verb_call( 'note', 'status' );
    $self->true_or_die( $status->{exit} == 0 && $status->{out} !~ /missing from notes\.rewriteRef/, 'note status reports no rewriteRef finding', "$status->{out}$status->{err}" );
    $self->true_or_die( $listed->() !~ m{refs/notes/ai}, 'before the first AI note, rewriteRef holds no refs/notes/ai', $listed->() );
    AAPP::Tests::write_text( 'delta.txt', "delta\n" );
    $self->ok_cmd( 'git', 'add', 'delta.txt' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'feat: add delta' );
    my $amend = $self->ok_cmd( 'git', 'commit', '-q', '--amend', '--no-edit' );
    $self->true_or_die( "$amend->{out}$amend->{err}" !~ /is invalid/, 'an amend prints no notes ref warning', "$amend->{out}$amend->{err}" );
    ai_commit( $self, 'epsilon.txt' );
    $self->match_or_die( $listed->(), qr{refs/notes/ai}, 'after the first AI note the ref is listed' );
    return 1;
}

sub test_note_audit_guard
{
    my ($self) = @_;
    logged($self);
    $self->ok_cmd( 'git', 'config', 'aapp.aiNotesGuard',          'warn' );
    $self->ok_cmd( 'git', 'config', 'notes.ai.mergeStrategy', 'cat_sort_uniq' );
    my $r = note_verb( $self, 'status' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/Audit Guard: Advisory Warning/, 'warn mode warns about a lossy strategy' );
    $self->ok_cmd( 'git', 'config', 'aapp.aiNotesGuard', 'enforce' );
    $r = $self->fail_cmd( 'aapp', 'note', 'status' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/Audit Guard: ENFORCE Violation/, 'enforce mode refuses it' );
    $self->ok_cmd( 'git', 'config', 'notes.ai.mergeStrategy', 'union' );
    $self->ok_cmd( 'git', 'config', 'notes.rewriteMode',      'concatenate' );
    $r = note_verb( $self, 'status' );
    $self->true_or_die( ( $r->{out} . $r->{err} ) !~ /Audit Guard: ENFORCE Violation/, 'lossless settings pass' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
