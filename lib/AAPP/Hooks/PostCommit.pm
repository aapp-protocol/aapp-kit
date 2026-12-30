package AAPP::Hooks::PostCommit;

use strict;
use warnings;
use utf8;
use 5.026;

use Digest::SHA ();
use File::Spec ();
use File::Basename ();

use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_ERROR RETURN_FAIL DEFAULT_NOTE_TTL);
use AAPP::Paths ();
use AAPP::CommitRecord ();
use AAPP::Config ();
use AAPP::Logger ();
use AAPP::Rebase ();
use AAPP::Signals ();
use AAPP::State ();
use AAPP::Git::Refs ();
use AAPP::Git::History ();

# Usage     : _report_unsigned()
# Purpose   : With aapp.requireGpgSigning on, an unsigned new HEAD (--no-verify, --no-gpg-sign) is reported
#             at once, with the fix (signing.unsigned); the commit stays as made.
# Returns   : 1
sub _report_unsigned
{
    require AAPP::Signing;
    my ( $r_rc, $on ) = AAPP::Signing::required();
    return 1 if $r_rc != RETURN_OK || !$on;
    my ( $h_rc, $head ) = AAPP::Git::Refs::rev('HEAD');
    return 1 if $h_rc != RETURN_OK || $head eq '';
    my ( $s_rc, $signed ) = AAPP::Signing::is_signed( [$head] );
    return 1 if $s_rc != RETURN_OK || $signed->{$head} // 1;
    AAPP::Logger::log_event( 'signing', 'unsigned', { sha => $head } );
    AAPP::Logger::print_msg( RETURN_FAIL, AAPP::Signing::unsigned_text($head), 1 );
    return 1;
}

# Usage     : _record()
# Purpose   : On a code branch: starts the commit record when there is none, and records HEAD when its
#             tree is the one the checks passed for; else says that they did not run, and how to check it.
#             A rebase makes its commits without them: silent, post-rewrite carries the record.
# Returns   : 1
sub _record
{
    return 1 if !AAPP::CommitRecord::on_code_branch();
    my $checked = AAPP::CommitRecord::mark_take();
    my ( $l_rc, $l_why ) = AAPP::Git::History::log_lines( { max => 1, format => '%H %T %h' } );
    if ( $l_rc != RETURN_OK || !@{$l_why} ) {
        return 1;
    }
    my ( $head, $tree, $short ) = split( / /, $l_why->[0] );
    my ( $rc, $why ) = AAPP::CommitRecord::start();
    if ( $rc == RETURN_OK && $checked eq $tree ) {
        ( $rc, $why ) = AAPP::CommitRecord::add($head);
    }
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, $why, 1 );
        return 1;
    }
    return 1 if $checked eq $tree || AAPP::Rebase::in_progress('.');
    my $plan = defined AAPP::State::active_plan_id() ? '' : ' plan <id>';
    AAPP::Logger::print_msg( RETURN_WARN, "$short did not pass the kit's checks. Check it and record it: aapp commit adopt $short$plan", 1 );
    return 1;
}

# Usage     : my $rc = AAPP::Hooks::PostCommit->run()
# Purpose   : Master entrypoint for post-commit hook; records the checked commit and attaches pending git
#             notes to HEAD.
# Returns   : 0 on success, non-zero on failure.
sub run
{
    my ($class) = @_;
    AAPP::Logger::hook_start('post-commit');
    AAPP::Signals::install();
    my $git_dir = AAPP::Paths::resolve()->{git_dir};
    return 0 unless defined $git_dir && -d $git_dir;

    # P-148: first, before the return taken when no note is pending.
    _report_unsigned();
    _record();

    my @pending = glob("$git_dir/aapp_pending_note.*");
    my $pending_count = scalar(@pending);
    return 0 if $pending_count == 0;

    my ( $ok_c, $raw_commit ) = AAPP::Git::History::commit_object('HEAD');
    return 0 if $ok_c != RETURN_OK || $raw_commit eq '';

    my ( undef, $head_sha ) = AAPP::Git::Refs::rev('HEAD');

    # Extract byte-faithful commit body hash (everything after first blank line)
    my $head_hash = '';
    if ( $raw_commit =~ /\n\n(.*)\z/s ) {
        my $body = $1;
        $head_hash = Digest::SHA::sha256_hex($body);
    }

    my $note_file = "$git_dir/aapp_pending_note.$head_hash";
    if ( $head_hash ne '' && -f $note_file ) {
        my $target_ref = 'refs/notes/commits';
        my $note_content = do {
            open( my $fh, '<:encoding(UTF-8)', $note_file );
            local $/;
            my $c = <$fh>;
            close($fh);
            $c // '';
        };

        if ( $note_content =~ /^X-AAPP-Ref:\s*([^\r\n]+)/m ) {
            $target_ref = $1 =~ s/^\s+|\s+$//gr;
            $note_content =~ s/^X-AAPP-Ref:[^\r\n]*\r?\n?//m;
        }

        # The pending note goes onto the new commit; the file stays (ref line kept) when that fails.
        my ($rc) = AAPP::Git::History::notes_add( $target_ref, 'HEAD', $note_content, { append => 1 } );
        if ( $rc == RETURN_OK ) {
            unlink($note_file);
            # A first note creates its ref: it joins notes.rewriteRef now, so an amend keeps it.
            require AAPP::Runner::Note;
            AAPP::Runner::Note::ensure_setup();
            AAPP::Logger::log_event( 'notes', 'attach', {
                sha    => "$head_sha",
                ref    => $target_ref,
                action => 'add',
                text   => $note_content,
            } );
        } else {
            AAPP::Logger::print_msg( RETURN_WARN, "Failed to attach git note to HEAD from $note_file: " . AAPP::Git::last_error(), 0 );
        }
    } else {
        AAPP::Logger::print_msg( RETURN_WARN, "Found $pending_count pending AI note buffer(s) in $git_dir, but none matched commit message hash ($head_hash).", 0 );
    }

    # Reaping sweep for expired notes (B5)
    my ( $ttl_rc, $ttl_mins ) = AAPP::Config::get_int( 'aapp.noteTTL', DEFAULT_NOTE_TTL );
    if ( $ttl_rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, $ttl_mins, 1 );
        $ttl_mins = DEFAULT_NOTE_TTL;
    }
    my $now = time();
    foreach my $f (@pending) {
        next unless -f $f;
        my $mtime = ( stat($f) )[9] // $now;
        if ( ( $now - $mtime ) > ( $ttl_mins * 60 ) ) {
            unlink($f);
        }
    }

    return 0;
}

1;
