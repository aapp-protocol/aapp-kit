package AAPP::T::Verb::Note;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/note.md. Run alone: perl -Ilib t/verb/note.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    return 1;
}

sub test_note_status_runs_cleanly
{
    my ($self) = @_;
    my $r = $self->verb_call( 'note', 'status' );
    $self->eq_or_die( $r->{exit}, 0, 'note status exits 0: ' . $r->{err} );
    $self->match_or_die( $r->{out}, qr/Notes|Refs|Pending/i, 'prints status block' );
    return 1;
}

sub test_note_stage_requires_message
{
    my ($self) = @_;
    my $r = $self->verb_call( 'note', 'stage', 'hello note' );
    $self->true_or_die( $r->{exit} != 0, 'stage without message exits non-zero' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/msg|message/i, 'diagnostic names message' );
    return 1;
}

sub test_note_bare_advisory
{
    my ($self) = @_;
    my $r = $self->verb_call('note');
    $self->eq_or_die( $r->{exit}, 0, 'a bare note exits 0' );
    $self->match_or_die( $r->{out}, qr/aapp note <word>: .*\bstage\b.*; see 'aapp help note'/, 'it answers the advisory, naming stage' );
    return 1;
}

sub test_stage_text_keyword
{
    my ($self) = @_;
    my ( undef, $gd ) = AAPP::Git::git_dir();
    my $r = $self->verb_call( 'note', 'stage', 'msg', 'feat: keyed', 'text', 'kept text' );
    $self->eq_or_die( $r->{exit}, 0, 'stage msg <m> text <t> succeeds: ' . $r->{err} );
    my ($buf) = glob("$gd/aapp_pending_note.*");
    $self->match_or_die( AAPP::Tests::read_text($buf), qr/kept text/, 'the text is staged' );
    unlink( glob("$gd/aapp_pending_note.*") );
    $r = $self->verb_call( 'note', 'stage', 'msg', 'feat: keyed', 'bare text' );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /bare text/, 'a bare text is refused, named', "$r->{out}$r->{err}" );
    $r = $self->verb_call( 'note', 'stage', 'msg', 'feat: identity only', 'agent', 'Claude', 'vendor', 'Anthropic', 'model', 'claude-x' );
    $self->eq_or_die( $r->{exit}, 0, 'the identity without text passes: ' . $r->{err} );
    ($buf) = glob("$gd/aapp_pending_note.*");
    $self->match_or_die( AAPP::Tests::read_text($buf), qr/AI-Agent: Claude/, 'and stages the identity' );
    $r = $self->verb_call( 'note', 'stage', 'msg', 'feat: half identity', 'agent', 'Claude' );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /agent, vendor and model come together/, 'agent without vendor and model is refused', "$r->{out}$r->{err}" );
    return 1;
}

sub test_note_stage_creates_buffer
{
    my ($self) = @_;
    my $r = $self->verb_call( 'note', 'stage', 'msg', 'feat: planned commit', 'text', 'hello note' );
    $self->eq_or_die( $r->{exit}, 0, 'note stage succeeds: ' . $r->{err} );
    my ( undef, $gd ) = AAPP::Git::git_dir();
    my @buf = glob("$gd/aapp_pending_note.*");
    $self->true_or_die( scalar(@buf) >= 1, 'hash-keyed buffer file created' );
    $self->match_or_die( AAPP::Tests::read_text( $buf[0] ), qr/hello note/, 'buffer holds note text' );
    return 1;
}

sub test_note_stage_ai_routes_to_ai_ref
{
    my ($self) = @_;
    my $r = $self->verb_call( 'note', 'stage', 'msg', 'feat: planned commit', 'text', 'agent trace', 'agent', 'Antigravity', 'vendor', 'Google', 'model', 'gemini-3.1-pro' );
    $self->eq_or_die( $r->{exit}, 0, 'note stage with AI identity succeeds: ' . $r->{err} );
    my ( undef, $gd ) = AAPP::Git::git_dir();
    my @buf = glob("$gd/aapp_pending_note.*");
    $self->true_or_die( scalar(@buf) >= 1, 'AI note buffer created' );
    my $text = AAPP::Tests::read_text( $buf[0] );
    $self->match_or_die( $text, qr/AI-Agent:\s*Antigravity/, 'formats AI-Agent header' );
    $self->match_or_die( $text, qr/AI-Vendor:\s*Google/,     'formats AI-Vendor header' );
    return 1;
}

sub test_note_push_refuses_without_remote
{
    my ($self) = @_;
    my $r = $self->verb_call( 'note', 'push' );
    $self->true_or_die( $r->{exit} != 0, 'note push without remote exits non-zero' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/No notes remote configured/i, 'diagnostic names missing remote' );
    return 1;
}

sub test_note_pull_refuses_without_remote
{
    my ($self) = @_;
    my $r = $self->verb_call( 'note', 'pull' );
    $self->true_or_die( $r->{exit} != 0, 'note pull without remote exits non-zero' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/No notes remote configured/i, 'diagnostic names missing remote' );
    return 1;
}

sub test_note_push_remote
{
    my ($self) = @_;
    my $bare = Cwd::getcwd() . '/.git/notes-origin.git';
    $self->ok_cmd( 'git', 'init', '--bare', '-q', $bare );
    $self->ok_cmd( 'git', 'remote', 'add', 'origin', $bare );
    $self->ok_cmd( 'git', 'notes', '--ref=refs/notes/commits', 'add', '-m', 'a review', 'HEAD' );
    my $r = $self->verb_call( 'note', 'push', 'origin' );
    $self->eq_or_die( $r->{exit}, 0, 'note push origin succeeds: ' . $r->{err} );
    $self->true_or_die( $self->run_cmd( 'git', '-C', $bare, 'show-ref', 'refs/notes/commits' )->{exit} == 0, 'the notes refs are on that remote' );
    $r = $self->verb_call( 'note', 'push', 'nosuch' );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /<remote> 'nosuch' is not accepted; see 'aapp help note'/, 'an unknown remote is refused before any push', "$r->{out}$r->{err}" );
    return 1;
}

sub test_note_pull_unknown_remote_refused
{
    my ($self) = @_;
    my $r = $self->verb_call( 'note', 'pull', 'nosuch' );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /<remote> 'nosuch' is not accepted; see 'aapp help note'/, 'note pull nosuch is refused', "$r->{out}$r->{err}" );
    $self->true_or_die( "$r->{out}$r->{err}" !~ /Fetching notes/, 'before any fetch', "$r->{out}$r->{err}" );
    return 1;
}

sub test_note_pull_remote_with_one_ref
{
    my ($self) = @_;
    my $one  = Cwd::getcwd() . '/.git/notes-one.git';
    my $none = Cwd::getcwd() . '/.git/notes-none.git';
    $self->ok_cmd( 'git', 'init', '--bare', '-q', $_ ) foreach ( $one, $none );
    $self->ok_cmd( 'git', 'remote', 'add', 'notesone',  $one );
    $self->ok_cmd( 'git', 'remote', 'add', 'notesnone', $none );
    $self->ok_cmd( 'git', 'notes', '--ref=refs/notes/commits', 'add', '-m', 'a review', 'HEAD' );
    $self->ok_cmd( 'git', 'push', '-q', $one, 'refs/notes/commits' );
    $self->ok_cmd( 'git', 'update-ref', '-d', 'refs/notes/commits' );
    my $r = $self->verb_call( 'note', 'pull', 'notesone' );
    $self->eq_or_die( $r->{exit}, 0, 'a remote holding only refs/notes/commits: pulled', "$r->{out}$r->{err}" );
    $self->true_or_die( "$r->{out}$r->{err}" !~ /WARN/, 'without a warning', "$r->{out}$r->{err}" );
    $self->eq_or_die( $self->ok_cmd( 'git', 'notes', '--ref=refs/notes/commits', 'show', 'HEAD' )->{out} =~ s/\s+\z//r, 'a review', 'the note is back in the local ref' );
    $r = $self->verb_call( 'note', 'pull', 'notesnone' );
    $self->eq_or_die( $r->{exit}, 0, 'a remote with no notes: no failure', "$r->{out}$r->{err}" );
    $self->match_or_die( "$r->{out}$r->{err}", qr/'notesnone' holds no notes\./, 'it says so' );
    $self->true_or_die( "$r->{out}$r->{err}" !~ /Notes pulled and merged successfully/, 'and claims no pull', "$r->{out}$r->{err}" );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
