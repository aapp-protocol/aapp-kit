package AAPP::T::Verb::Note;

use strict;
use warnings;
use utf8;
use 5.026;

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

sub test_note_stage_creates_buffer
{
    my ($self) = @_;
    my $r = $self->verb_call( 'note', 'stage', 'hello note', 'msg', 'feat: planned commit' );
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
    my $r = $self->verb_call( 'note', 'stage', 'agent trace', 'msg', 'feat: planned commit', 'agent', 'Antigravity', 'vendor', 'Google', 'model', 'gemini-3.1-pro' );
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

AAPP::Tests::run_file(__FILE__) unless caller;
