package AAPP::T::Verb::Pause;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::JSON  ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/pause.md. Run alone: prove -l t/verb/pause.t

# Usage     : fixture($self)
# Purpose   : A repository with the kit initialised and main.py committed.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_project();
    return 1;
}

# Usage     : my $wt = _second_worktree($self)
# Purpose   : A second worktree on branch 'side', outside the repository (in the test's scratch folder).
# Returns   : Its absolute path.
sub _second_worktree
{
    my ($self) = @_;
    my $wt = "$self->{scratch}/wt2-$$";
    $self->ok_cmd( 'git', 'worktree', 'add', '-q', '-b', 'side', $wt );
    return $wt;
}

# Usage     : my $file = _snapshot()
# Purpose   : The pause snapshot's path, in the repository's common git dir.
# Returns   : The path.
sub _snapshot
{
    return '.git/aapp_paused';
}

# Usage     : my $text = _status($self, $dir)
# Purpose   : A worktree's 'git status --porcelain' output, without the kit's own folders.
# Returns   : The text ('' when clean).
sub _status
{
    my ( $self, $dir ) = @_;
    my $out = $self->ok_cmd( 'git', '-C', $dir, 'status', '--porcelain' )->{out};
    return join( '', grep { !m{^\?\? \.(?:agents|claude|githooks|plans)/$} } split( /^/m, $out ) );
}

# Usage     : my $r = _hold($self, $reason)
# Purpose   : Pauses the project with 'pause hold reason <reason>'; dies when it fails.
# Returns   : The call result.
sub _hold
{
    my ( $self, $reason ) = @_;
    my $r = $self->verb_call( 'pause', 'hold', 'reason', $reason );
    $self->eq_or_die( $r->{exit}, 0, 'pause hold exits 0: ' . ( $r->{err} // '' ) );
    return $r;
}

sub test_hold_engages_brake
{
    my ($self) = @_;
    AAPP::Tests::write_text( 'main.py', "print('changed')\n" );
    my $r = $self->verb_call( 'pause', 'hold', 'shared', 'reason', 'release freeze', 'json' );
    $self->eq_or_die( $r->{exit}, 0, 'pause hold exits 0: ' . ( $r->{err} // '' ) );
    $self->eq_or_die( _status( $self, '.' ), '', 'the work is set aside' );
    $self->file_exists_or_die( _snapshot() );
    $self->file_exists_or_die('.plans/PAUSED.md');
    my ( $rc, $snap ) = AAPP::JSON::decode_file( _snapshot() );
    $self->eq_or_die( $snap->{reason}, 'release freeze', 'the snapshot holds the reason' );
    $self->true_or_die( $snap->{shared}, 'the snapshot records shared' );
    my ( undef, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->true_or_die( ref($doc) eq 'HASH', 'one JSON object on stdout', $r->{out} );
    $self->eq_or_die( $doc->{command},           'pause hold',     'the command is named' );
    $self->eq_or_die( $doc->{reason},            'release freeze', 'the result holds the reason' );
    $self->eq_or_die( "$doc->{shared}",          'true',           'and shared' );
    $self->eq_or_die( "$doc->{already_paused}",  'false',          'a new pause' );
    $self->eq_or_die( scalar( @{ $doc->{stashes} } ), 1,     'the entry set aside is listed' );
    $self->eq_or_die( $doc->{stashes}[0]{worktree},   '.',   'for the checkout' );
    return 1;
}

sub test_hold_reason_keyword
{
    my ($self) = @_;
    my $r = $self->verb_call( 'pause', 'hold', 'reason', 'resume the migration first' );
    $self->eq_or_die( $r->{exit}, 0, 'a reason starting with resume is taken: ' . ( $r->{err} // '' ) );
    my ( undef, $snap ) = AAPP::JSON::decode_file( _snapshot() );
    $self->eq_or_die( $snap->{reason}, 'resume the migration first', 'given whole' );
    $self->eq_or_die( $self->verb_call( 'pause', 'resume' )->{exit}, 0, 'resume exits 0' );
    _hold( $self, 'status review' );
    ( undef, $snap ) = AAPP::JSON::decode_file( _snapshot() );
    $self->eq_or_die( $snap->{reason}, 'status review', 'a reason starting with status too' );
    $self->eq_or_die( $self->verb_call( 'pause', 'resume' )->{exit}, 0, 'resume exits 0' );
    $r = $self->verb_call( 'pause', 'hold', 'switching', 'projects' );
    $self->eq_or_die( $r->{exit}, 1, 'a bare text is refused' );
    $self->match_or_die( $r->{err}, qr/switching/,             'naming it' );
    $self->match_or_die( $r->{err}, qr/see 'aapp help pause'/, 'and pointing to the help' );
    $self->true_or_die( !-e _snapshot(), 'nothing is paused' );
    return 1;
}

sub test_bare_noun_prints_help
{
    my ($self) = @_;
    my $r = $self->verb_call('pause');
    $self->eq_or_die( $r->{exit}, 0, 'a bare pause exits 0' );
    $self->eq_or_die( $r->{out}, $self->verb_call( 'help', 'pause' )->{out}, "it prints 'aapp help pause'" );
    $self->match_or_die( $r->{out}, qr/pause hold \[ shared \] \[ reason "<text>" \]/, 'which names pause hold' );
    $self->true_or_die( !-e _snapshot(), 'nothing is paused' );
    return 1;
}

sub test_pause_sets_work_aside_in_every_worktree
{
    my ($self) = @_;
    my $wt = _second_worktree($self);
    AAPP::Tests::write_text( 'main.py',     "print('changed')\n" );
    AAPP::Tests::write_text( 'new.txt',     "untracked\n" );
    AAPP::Tests::write_text( "$wt/side.py", "side work\n" );

    my $r = _hold( $self, 'switching projects' );
    $self->eq_or_die( _status( $self, '.' ), '', 'the primary checkout is clean' );
    $self->eq_or_die( _status( $self, $wt ),  '', 'the second worktree is clean' );
    $self->file_exists_or_die( _snapshot() );
    my ( $rc, $snap ) = AAPP::JSON::decode_file( _snapshot() );
    $self->true_or_die( $rc == 1 && ref($snap) eq 'HASH', 'the snapshot is a JSON object' );
    $self->eq_or_die( $snap->{reason}, 'switching projects', 'the snapshot holds the reason' );
    my $text = AAPP::Tests::read_text( _snapshot() );
    $self->match_or_die( $text, qr/\Q$wt\E/, 'the snapshot names the second worktree' );
    my $stashes = $self->ok_cmd( 'git', 'stash', 'list' )->{out};
    $self->eq_or_die( scalar( () = $stashes =~ /\n/g ), 2, 'two entries are set aside' );
    my $d = $self->event_or_die( $r, 'pause', 'pause', status => 'paused' );
    $self->eq_or_die( scalar( @{ $d->{stashes} // [] } ), 2, 'pause.pause names both entries' );
    return 1;
}

sub test_resume_puts_work_back
{
    my ($self) = @_;
    my $wt = _second_worktree($self);
    AAPP::Tests::write_text( 'main.py',     "print('changed')\n" );
    AAPP::Tests::write_text( 'staged.txt',  "staged\n" );
    $self->ok_cmd( 'git', 'add', 'staged.txt' );
    AAPP::Tests::write_text( "$wt/side.py", "side work\n" );
    _hold( $self, 'brake' );

    my $r = $self->verb_call( 'pause', 'resume' );
    $self->eq_or_die( $r->{exit}, 0, 'resume exits 0: ' . ( $r->{err} // '' ) );
    $self->eq_or_die( AAPP::Tests::read_text('main.py'),     "print('changed')\n", 'main.py is back' );
    $self->eq_or_die( AAPP::Tests::read_text('staged.txt'),  "staged\n",           'staged.txt is back' );
    $self->eq_or_die( AAPP::Tests::read_text("$wt/side.py"), "side work\n",        'the second worktree is back' );
    $self->true_or_die( !-e _snapshot(), 'the snapshot is gone' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'stash', 'list' )->{out}, '', 'no entry is left' );
    $self->match_or_die( $r->{out}, qr/staged\.txt/, 'the staged file is listed' );
    my $d = $self->event_or_die( $r, 'resume', 'resume', status => 'resumed', drift_detected => '0' );
    $self->eq_or_die( scalar( @{ $d->{restored_stashes} // [] } ), 2, 'resume.resume counts both entries' );
    return 1;
}

sub test_pause_when_paused_reports
{
    my ($self) = @_;
    _hold( $self, 'first reason' );
    my $before = AAPP::Tests::read_text( _snapshot() );
    my $r      = $self->verb_call( 'pause', 'hold', 'reason', 'second' );
    $self->eq_or_die( $r->{exit}, 0, 'a second pause exits 0' );
    $self->match_or_die( $r->{out}, qr/paused/i,           'it says the project is paused' );
    $self->match_or_die( $r->{out}, qr/first reason/,      'it names the first reason' );
    $self->match_or_die( $r->{out}, qr/aapp pause status/, 'and where the details are' );
    $self->eq_or_die( scalar( () = $r->{out} =~ /\n/g ), 1, 'in one line' );
    $self->eq_or_die( AAPP::Tests::read_text( _snapshot() ), $before, 'the snapshot is unchanged' );
    return 1;
}

sub test_resume_when_active
{
    my ($self) = @_;
    my $r = $self->verb_call( 'pause', 'resume' );
    $self->eq_or_die( $r->{exit}, 0, 'resume exits 0' );
    $self->match_or_die( $r->{out}, qr/not paused/i, 'it says the project is active' );
    $self->true_or_die( !-e _snapshot(), 'no snapshot' );
    return 1;
}

sub test_status_reports
{
    my ($self) = @_;
    my $r = $self->verb_call( 'pause', 'status' );
    $self->eq_or_die( $r->{exit}, 0, 'status exits 0 when active' );
    $self->match_or_die( $r->{out}, qr/not paused/i, 'it says the project is active' );
    $self->true_or_die( !-e _snapshot(), 'status pauses nothing' );
    _hold( $self, 'db migration' );
    my $before = AAPP::Tests::read_text( _snapshot() );
    $r = $self->verb_call( 'pause', 'status' );
    $self->eq_or_die( $r->{exit}, 0, 'status exits 0 when paused' );
    $self->match_or_die( $r->{out}, qr/db migration/, 'it names the reason' );
    $self->eq_or_die( AAPP::Tests::read_text( _snapshot() ), $before, 'the snapshot is unchanged' );
    return 1;
}

sub test_status_document
{
    my ($self) = @_;
    my ( undef, $doc ) = AAPP::JSON::decode( $self->verb_call( 'pause', 'status', 'json' )->{out} );
    $self->true_or_die( ref($doc) eq 'HASH', 'active: one JSON object' );
    $self->eq_or_die( "$doc->{paused}", 'false', 'not paused' );
    AAPP::Tests::write_text( 'main.py', "print('changed')\n" );
    _hold( $self, 'db migration' );
    my $r = $self->verb_call( 'pause', 'status', 'json' );
    $self->eq_or_die( $r->{exit}, 0, 'status json exits 0' );
    ( undef, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->true_or_die( ref($doc) eq 'HASH', 'paused: one JSON object', $r->{out} );
    $self->eq_or_die( $doc->{command},  'pause status', 'the command is named' );
    $self->eq_or_die( "$doc->{paused}", 'true',         'paused' );
    $self->eq_or_die( "$doc->{shared}", 'false',        'not shared' );
    $self->eq_or_die( $doc->{reason},   'db migration', 'the reason' );
    $self->eq_or_die( scalar( @{ $doc->{stashes} } ), 1, 'the entry set aside' );
    $self->true_or_die( scalar( @{ $doc->{worktrees} } ) >= 1, 'the worktrees monitored' );
    return 1;
}

sub test_words_take_no_arguments
{
    my ($self) = @_;
    my $r = $self->verb_call( 'pause', 'status', 'extra' );
    $self->eq_or_die( $r->{exit}, 1, 'status with an argument exits 1' );
    $self->match_or_die( $r->{err}, qr/extra/,                 'naming the argument' );
    $self->match_or_die( $r->{err}, qr/see 'aapp help pause'/, 'pointing to the help' );
    $self->true_or_die( !-e _snapshot(), 'nothing is paused' );
    _hold( $self, 'brake' );
    $r = $self->verb_call( 'pause', 'resume', 'now' );
    $self->eq_or_die( $r->{exit}, 1, 'resume with an argument exits 1' );
    $self->match_or_die( $r->{err}, qr/now/,                   'naming the argument' );
    $self->match_or_die( $r->{err}, qr/see 'aapp help pause'/, 'pointing to the help' );
    $self->file_exists_or_die( _snapshot() );
    return 1;
}

sub test_pause_refused_during_merge
{
    my ($self) = @_;
    AAPP::Tests::write_text( 'main.py', "print('changed')\n" );
    my $head = $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out};
    AAPP::Tests::write_text( '.git/MERGE_HEAD', $head );
    my $r = $self->verb_call( 'pause', 'hold', 'reason', 'mid merge' );
    $self->eq_or_die( $r->{exit}, 1, 'pause exits 1' );
    $self->match_or_die( ( $r->{err} // '' ) . ( $r->{out} // '' ), qr/merge in progress/i, 'the merge is named' );
    $self->true_or_die( !-e _snapshot(), 'no snapshot' );
    $self->eq_or_die( AAPP::Tests::read_text('main.py'), "print('changed')\n", 'the work stays in place' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'stash', 'list' )->{out}, '', 'nothing is set aside' );
    return 1;
}

sub test_pause_shared_commits_marker
{
    my ($self) = @_;
    my $r = $self->verb_call( 'pause', 'hold', 'shared', 'reason', 'schema migration' );
    $self->eq_or_die( $r->{exit}, 0, 'pause hold shared exits 0: ' . ( $r->{err} // '' ) );
    $self->file_exists_or_die('.plans/PAUSED.md');
    $self->match_or_die( AAPP::Tests::read_text('.plans/PAUSED.md'), qr/schema migration/, 'the marker holds the reason' );
    $self->eq_or_die( _status( $self, '.plans' ), '', 'the marker is committed' );
    $self->match_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out}, qr/pause/i, 'by a pause commit' );

    my $r2 = $self->verb_call( 'pause', 'resume' );
    $self->eq_or_die( $r2->{exit}, 0, 'resume exits 0: ' . ( $r2->{err} // '' ) );
    $self->true_or_die( !-e '.plans/PAUSED.md', 'the marker is gone' );
    $self->eq_or_die( _status( $self, '.plans' ), '', 'its removal is committed' );
    $self->match_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out}, qr/resume/i, 'by a resume commit' );
    return 1;
}

sub test_resume_names_drift
{
    my ($self) = @_;
    my $wt = _second_worktree($self);
    _hold( $self, 'drift' );
    AAPP::Tests::write_text( "$wt/side.py", "committed while paused\n" );
    $self->ok_cmd( 'git', '-C', $wt, 'add', 'side.py' );
    $self->ok_cmd( 'git', '-C', $wt, 'commit', '-qm', 'while paused', '--no-verify' );
    my $r = $self->verb_call( 'pause', 'resume' );
    $self->eq_or_die( $r->{exit}, 0, 'resume exits 0: ' . ( $r->{err} // '' ) );
    $self->match_or_die( $r->{out}, qr/wt2/,             'the moved worktree is named' );
    $self->match_or_die( $r->{out}, qr/drift|moved/i,    'as drift' );
    $self->event_or_die( $r, 'resume', 'resume', drift_detected => '1' );
    return 1;
}

sub test_resume_conflict_stays_paused
{
    my ($self) = @_;
    AAPP::Tests::write_text( 'main.py', "print('set aside')\n" );
    _hold( $self, 'conflict' );
    AAPP::Tests::write_text( 'main.py', "print('committed meanwhile')\n" );
    $self->ok_cmd( 'git', 'commit', '-qam', 'meanwhile', '--no-verify' );
    my $r = $self->verb_call( 'pause', 'resume' );
    $self->eq_or_die( $r->{exit}, 1, 'resume exits 1' );
    $self->match_or_die( AAPP::Tests::read_text('main.py'), qr/^<<<<<<< /m, 'the conflict markers are in the file' );
    $self->file_exists_or_die( _snapshot() );
    $self->true_or_die( $self->ok_cmd( 'git', 'stash', 'list' )->{out} ne '', 'the work set aside is kept' );
    AAPP::Tests::write_text( 'main.py', "print('resolved')\n" );
    $self->ok_cmd( 'git', 'add', 'main.py' );
    my $r2 = $self->verb_call( 'pause', 'resume' );
    $self->eq_or_die( $r2->{exit}, 0, 'resume after resolving exits 0: ' . ( $r2->{err} // '' ) );
    $self->true_or_die( !-e _snapshot(), 'the snapshot is gone' );
    $self->eq_or_die( $self->ok_cmd( 'git', 'stash', 'list' )->{out}, '', 'no entry is left' );
    return 1;
}

sub test_resume_bad_snapshot_refused
{
    my ($self) = @_;
    AAPP::Tests::write_text( _snapshot(), "not json\n" );
    my $r = $self->verb_call( 'pause', 'resume' );
    $self->eq_or_die( $r->{exit}, 1, 'resume exits 1' );
    $self->file_exists_or_die( _snapshot() );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
