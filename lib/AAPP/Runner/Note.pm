package AAPP::Runner::Note;

use strict;
use warnings;
use utf8;
use 5.026;

use Digest::SHA ();
use Encode      ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Runner ();

# The words of 'aapp note'.
our @WORDS = qw(status stage push pull);

# The notes refs the kit keeps: general notes and AI audit traces.
our @REFS = qw(refs/notes/commits refs/notes/ai);

# Usage     : AAPP::Runner::Note->run( ( status | stage | push | pull ) …)
# Purpose   : The note noun: reads its first parameter and runs AAPP::Runner::Note::<Word>; a bare noun
#             answers the advisory.
# Returns   : The word's result; a refusal for an unknown word.
sub run
{
    my ( $class, @args ) = @_;
    return AAPP::Runner::delegate( 'AAPP::Runner::Note', 'note word', \@WORDS, @args );
}

# Usage     : step('🚀 Pushing notes …')
# Purpose   : One step of a transfer, printed as it happens.
# Returns   : 1
sub step { AAPP::Logger::print_msg( RETURN_OK, $_[0], 1 ); return 1; }

# Usage     : my @values = git_config_all('notes.rewriteRef')
# Purpose   : Every value of a git setting (the notes.* keys are git's own, read as git reads them).
# Returns   : The list; empty when unset.
sub git_config_all
{
    my ($key) = @_;
    return grep { $_ ne '' } AAPP::Config::git_get_all($key);
}

# Usage     : my $value = git_config('notes.ai.mergeStrategy')
# Purpose   : One git setting.
# Returns   : The value, or undef when unset.
sub git_config
{
    my ($key) = @_;
    my @all = git_config_all($key);
    return @all ? $all[-1] : undef;
}

# Usage     : my $strategy = merge_strategy('ai', 'union')
# Purpose   : A notes ref's merge strategy: its own setting, else notes.mergeStrategy, else the default.
# Returns   : The strategy.
sub merge_strategy
{
    my ( $ref, $default ) = @_;
    return git_config("notes.$ref.mergeStrategy") // git_config('notes.mergeStrategy') // $default;
}

# Usage     : my $guard = guard()
# Purpose   : The audit guard level of the AI notes.
# Returns   : 'warn' (default) or the configured level.
sub guard { return AAPP::Config::get('aapp.aiNotesGuard') // 'warn'; }

# Usage     : my $remote = notes_remote($given)
# Purpose   : The remote a push or pull uses: the one given, else aapp.notesRemote.
# Returns   : The remote, or '' when there is none.
sub notes_remote
{
    my ($given) = @_;
    return $given if defined $given && $given ne '';
    return AAPP::Config::get('aapp.notesRemote') // '';
}

# Usage     : ensure_setup()
# Purpose   : Each kit notes ref that exists in notes.rewriteRef (git warns on every amend and rebase
#             for a listed ref that does not), refs/notes/ai in notes.displayRef, the AI notes merged by
#             union unless set, and rewriteMode concatenate when the guard enforces. Called by every
#             note command and after a note is attached, so a ref is listed from its first note on.
# Returns   : 1
sub ensure_setup
{
    my %rewrite = map { $_ => 1 } git_config_all('notes.rewriteRef');
    my @said;
    foreach my $ref ( local_refs() ) {
        push @said, [ AAPP::Config::add( 'notes.rewriteRef', $ref ) ] if !$rewrite{$ref};
    }
    if ( !grep { $_ eq 'refs/notes/ai' } git_config_all('notes.displayRef') ) {
        push @said, [ AAPP::Config::add( 'notes.displayRef', 'refs/notes/ai' ) ];
    }
    if ( !defined git_config('notes.ai.mergeStrategy') ) {
        push @said, [ AAPP::Config::set( 'notes.ai.mergeStrategy', 'union' ) ];
    }
    if ( guard() eq 'enforce' && ( git_config('notes.rewriteMode') // '' ) ne 'concatenate' ) {
        push @said, [ AAPP::Config::set( 'notes.rewriteMode', 'concatenate' ) ];
    }
    foreach my $said ( grep { $_->[0] != RETURN_OK } @said ) {
        AAPP::Logger::print_msg( @{$said}, 1 );
    }
    return 1;
}

# Usage     : observed('stage', msg_sha => $hash, buffer_path => $path, ref => $ref, remote => '')
# Purpose   : The note event and its post-note-<action> hook; a failed hook is a warning step.
# Returns   : RETURN_OK, or RETURN_WARN when the hook failed.
sub observed
{
    my ( $action, %data ) = @_;
    $data{$_} //= '' foreach qw(msg_sha buffer_path ref remote);
    AAPP::Logger::log_event( 'note', $action, \%data );
    require AAPP::Plan;
    my $json = AAPP::Plan::hook_data( command => '"note"', event => AAPP::JSON::json_str($action), map { $_ => AAPP::JSON::json_str( $data{$_} ) } qw(msg_sha buffer_path ref remote) );
    if ( AAPP::Plan::hook( "post-note-$action", $json ) != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "A post-note-$action hook failed; the $action stands.", 1 );
        return RETURN_WARN;
    }
    return RETURN_OK;
}

# Usage     : my $hash = strip_hash($message)
# Purpose   : The key of a staged note: the SHA-256 of the message as git stores it (comments and
#             surrounding blank lines stripped), as the commit-msg and post-commit hooks compute it.
# Returns   : The hex digest.
sub strip_hash
{
    my ($message) = @_;
    return strip_hash_bytes( Encode::encode( 'UTF-8', "$message\n" ) );
}

# Usage     : my $hash = strip_hash_bytes($raw_message_file_bytes)
# Purpose   : strip_hash for a message as bytes (a commit message file): the SHA-256 of
#             stripspace_bytes' result.
# Returns   : The hex digest.
sub strip_hash_bytes
{
    my ($bytes) = @_;
    return Digest::SHA::sha256_hex( stripspace_bytes($bytes) );
}

# Usage     : my $clean = stripspace_bytes($bytes)
# Purpose   : What 'git stripspace --strip-comments' prints, in Perl: lines starting with the comment
#             string (core.commentString, else core.commentChar, else '#'; 'auto' is '#') dropped,
#             trailing whitespace cut, blank runs made one, leading and trailing blank lines dropped.
# Returns   : The bytes, each kept line ending in a newline.
sub stripspace_bytes
{
    my ($bytes) = @_;
    my $comment = AAPP::Config::git_get('core.commentString') // AAPP::Config::git_get('core.commentChar') // '#';
    $comment = '#' if $comment eq '' || $comment eq 'auto';
    $comment = Encode::encode( 'UTF-8', $comment );
    my ( $clean, $blanks ) = ( '', 0 );
    foreach my $line ( split( /\n/, $bytes // '', -1 ) ) {
        next if index( $line, $comment ) == 0;
        $line =~ s/[ \t\r\n]+\z//;
        if ( $line eq '' ) {
            $blanks++;
            next;
        }
        $clean .= "\n" if $blanks && $clean ne '';
        $clean .= "$line\n";
        $blanks = 0;
    }
    return $clean;
}

# Usage     : my @refs = local_refs()
# Purpose   : The notes refs that exist here.
# Returns   : The list, in @REFS order.
sub local_refs
{
    require AAPP::Git::Refs;
    my ( undef, $found ) = AAPP::Git::Refs::refs_present( [@REFS] );
    return grep { $found->{$_} } @REFS;
}

# Usage     : my ($rc, $message, $data) = push_notes([remote])
# Purpose   : Pushes the notes refs to the notes remote, never forced; prints its progress as steps.
# Returns   : RETURN_OK (RETURN_WARN when its hook failed), RETURN_FAIL without a remote, or RETURN_ERROR
#             when the push fails; the message; the data: remote, refs pushed.
sub push_notes
{
    my ($given) = @_;
    ensure_setup();
    my $remote = notes_remote($given);
    if ( $remote eq '' ) {
        return ( RETURN_FAIL, no_remote(), { remote => '', refs => [] } );
    }
    my @refs = local_refs();
    if ( !@refs ) {
        return ( RETURN_OK, 'No local notes refs (refs/notes/commits or refs/notes/ai) exist to push.', { remote => $remote, refs => [] } );
    }
    step("Pushing notes to '$remote' (@refs)...");
    require AAPP::Git::Remote;
    if ( ( AAPP::Git::Remote::push_refs( $remote, \@refs, { show => 1 } ) )[0] != RETURN_OK ) {
        return ( RETURN_ERROR, "Pushing the notes to '$remote' failed.", { remote => $remote, refs => [] } );
    }
    my $answer = observed( 'push', ref => join( ' ', @refs ), remote => $remote );
    return ( $answer, 'Notes pushed successfully.', { remote => $remote, refs => \@refs } );
}

# Usage     : my ($rc, $message, $data) = pull_notes([remote])
# Purpose   : Fetches the notes refs the remote holds into refs/notes/remote/<remote>/ and merges each
#             into its local ref by its merge strategy; a missing local ref starts from the remote one.
#             Prints its progress as steps.
# Returns   : RETURN_OK (RETURN_WARN after a failed fetch or hook), RETURN_FAIL without a remote or on a
#             manual merge conflict, or RETURN_ERROR when a merge fails; the message; the data: remote,
#             refs merged.
sub pull_notes
{
    my ($given) = @_;
    ensure_setup();
    my $remote = notes_remote($given);
    if ( $remote eq '' ) {
        return ( RETURN_FAIL, no_remote(), { remote => '', refs => [] } );
    }
    step("Fetching notes from '$remote'...");
    require AAPP::Git::Refs;
    require AAPP::Git::History;
    require AAPP::Git::Remote;
    # Only the notes refs the remote holds are fetched: git fails a whole fetch for one missing ref.
    my $answer = RETURN_OK;
    my ( $l_rc, $present ) = AAPP::Git::Remote::remote_refs( $remote, [@REFS] );
    my $fetched = $l_rc;
    if ( $l_rc == RETURN_OK && @{$present} ) {
        ($fetched) = AAPP::Git::Remote::fetch( $remote, [ map { "+$_:refs/notes/remote/$remote/" . ( $_ =~ s{.*/}{}r ) } @{$present} ] );
    }
    if ( $fetched != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "Fetching notes from '$remote': " . AAPP::Git::last_error(), 1 );
        $answer = RETURN_WARN;
    }
    my @merged;
    foreach my $name (qw(commits ai)) {
        my $theirs = "refs/notes/remote/$remote/$name";
        my ( $has, $sha ) = AAPP::Git::Refs::rev($theirs);
        next if $has != RETURN_OK;
        my $ours     = "refs/notes/$name";
        my $strategy = merge_strategy( $name, 'union' );
        step("Merging $name (strategy: $strategy)...");
        push @merged, $ours;
        if ( !( AAPP::Git::Refs::ref_exists($ours) )[1] ) {
            if ( ( AAPP::Git::Refs::update_ref( $ours, $sha ) )[0] != RETURN_OK ) {
                return ( RETURN_ERROR, "Could not start $ours from $theirs: " . AAPP::Git::last_error(), { remote => $remote, refs => \@merged } );
            }
            step("   • Initialized $ours from $theirs");
            next;
        }
        if ( $strategy eq 'manual' ) {
            if ( ( AAPP::Git::History::notes_merge( $ours, $theirs, { show => 1 } ) )[0] != RETURN_OK ) {
                return ( RETURN_FAIL, "Merge conflict in $ours. Resolve conflict with 'git notes merge --commit' or abort with 'git notes merge --abort'.",
                    { remote => $remote, refs => \@merged } );
            }
        } elsif ( ( AAPP::Git::History::notes_merge( $ours, $theirs, { strategy => $strategy, show => 1 } ) )[0] != RETURN_OK ) {
            return ( RETURN_ERROR, "Merging $theirs into $ours failed.", { remote => $remote, refs => \@merged } );
        }
    }
    ensure_setup();
    $answer = RETURN_WARN if observed( 'pull', ref => join( ' ', @merged ), remote => $remote ) != RETURN_OK;
    my $message = ( $answer == RETURN_OK && !@{$present} && !@merged ) ? "'$remote' holds no notes." : 'Notes pulled and merged successfully.';
    return ( $answer, $message, { remote => $remote, refs => \@merged } );
}

# Usage     : my $message = no_remote()
# Purpose   : The refusal of a push or pull without a notes remote.
# Returns   : The message.
sub no_remote
{
    return "No notes remote configured. Set 'aapp.notesRemote' (e.g. 'git config aapp.notesRemote origin') or name the remote; see 'aapp help note'";
}

# Usage     : my $spec = remote_spec('note push')
# Purpose   : The spec of 'note push | note pull [ <remote> ]': one optional remote, a known one.
# Returns   : The spec.
sub remote_spec
{
    my ($verb) = @_;
    require AAPP::Sync;
    return { verb => $verb, targets => [ { name => 'remote', count => 'optional', check => \&AAPP::Sync::remote_known } ], texts => 0 };
}

# Usage     : my $answer = transfer($verb, \&push_notes, @args)
# Purpose   : 'aapp note push | pull': reads the remote by remote_spec, then runs the transfer.
# Returns   : The result: remote, refs; a refusal.
sub transfer
{
    my ( $verb, $code, @args ) = @_;
    require AAPP::Util;
    my ( $rc, $parsed ) = AAPP::Util::args_read( remote_spec($verb), @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $t_rc, $message, $data ) = $code->( $parsed->{targets}[0] );
    return { rc => $t_rc, message => $message, data => $data };
}

1;
