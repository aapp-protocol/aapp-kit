package AAPP::Runner::Note;

use strict;
use warnings;
use utf8;
use 5.026;

use Digest::SHA ();
use Encode      ();
use File::Path  ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();

# The words of 'aapp note'; with none, status.
our %ACTIONS = ( status => \&status, stage => \&stage, push => \&push_notes, pull => \&pull_notes, help => \&help );

# The notes refs the kit keeps: general notes and AI audit traces.
our @REFS = qw(refs/notes/commits refs/notes/ai);

our $USAGE = 'aapp note [status | stage | push | pull]';

# Usage     : AAPP::Runner::Note->run([status | stage "<text>" msg "<message>" [agent <A> vendor <V> model <M>] | push [remote] | pull [remote] | help])
# Purpose   : 'aapp note': the notes settings and pending buffers, a note staged for the next commit,
#             and the notes refs pushed to or merged from the notes remote.
# Returns   : RETURN_OK; RETURN_FAIL when refused; RETURN_ERROR when git fails.
sub run
{
    my ( $class, $action, @args ) = @_;
    $action //= 'status';
    $action = 'help' if $action eq '-h' || $action eq '--help';
    my $code = $ACTIONS{$action};
    if ( !defined $code ) {
        print STDERR "❌ [Error] Unknown note command: '$action'\n   Usage: $USAGE\n";
        return RETURN_FAIL;
    }
    return $code->(@args);
}

# Usage     : say_lines(@lines)
# Purpose   : Prints lines on stdout.
# Returns   : 1
sub say_lines { print map {"$_\n"} @_; return 1; }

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
# Purpose   : Both notes refs in notes.rewriteRef, refs/notes/ai in notes.displayRef, the AI notes merged by
#             union unless set, and rewriteMode concatenate when the guard enforces.
# Returns   : 1
sub ensure_setup
{
    my %rewrite = map { $_ => 1 } git_config_all('notes.rewriteRef');
    foreach my $ref (@REFS) {
        AAPP::Config::add( 'notes.rewriteRef', $ref ) if !$rewrite{$ref};
    }
    if ( !grep { $_ eq 'refs/notes/ai' } git_config_all('notes.displayRef') ) {
        AAPP::Config::add( 'notes.displayRef', 'refs/notes/ai' );
    }
    if ( !defined git_config('notes.ai.mergeStrategy') ) {
        AAPP::Config::set( 'notes.ai.mergeStrategy', 'union' );
    }
    if ( guard() eq 'enforce' && ( git_config('notes.rewriteMode') // '' ) ne 'concatenate' ) {
        AAPP::Config::set( 'notes.rewriteMode', 'concatenate' );
    }
    return 1;
}

# Usage     : observed('stage', msg_sha => $hash, buffer_path => $path, ref => $ref, remote => '')
# Purpose   : The note event and its post-note-<action> hook.
# Returns   : RETURN_OK.
sub observed
{
    my ( $action, %data ) = @_;
    $data{$_} //= '' foreach qw(msg_sha buffer_path ref remote);
    AAPP::Logger::log_event( 'note', $action, \%data );
    require AAPP::Plan;
    my $json = AAPP::Plan::hook_data( command => '"note"', event => AAPP::JSON::json_str($action), map { $_ => AAPP::JSON::json_str( $data{$_} ) } qw(msg_sha buffer_path ref remote) );
    if ( AAPP::Plan::hook( "post-note-$action", $json ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'WARN', "[Note] A post-note-$action hook failed; the $action stands." );
    }
    return RETURN_OK;
}

# Usage     : status()
# Purpose   : The notes remote, merge strategies, rewrite settings, the audit guard's findings and the
#             staged buffers. An enforcing guard with findings refuses.
# Returns   : RETURN_OK; RETURN_FAIL for an enforce violation.
sub status
{
    ensure_setup();
    my $remote = AAPP::Config::get('aapp.notesRemote') // '';
    my $guard  = guard();
    my $cm     = merge_strategy( 'commits', 'git default (manual)' );
    my $am     = merge_strategy( 'ai',      'union' );
    my $refs   = join( ' ', git_config_all('notes.rewriteRef') );
    $refs .= ' ' if $refs ne '';
    my $mode = git_config('notes.rewriteMode') // 'concatenate (git default)';
    say_lines(
        '📋 AAPP Git Notes Subsystem Status',
        '============================================================',
        '  🌐 Notes Remote   : ' . ( $remote ne '' ? $remote : '(unset / local-first)' ),
        "  🛡️ Audit Guard    : $guard",
        '',
        '  📍 Configured Note Refs:',
        '     • refs/notes/commits (General Notes)',
        "       Merge Strategy: $cm",
        '     • refs/notes/ai      (AI Audit Traces)',
        "       Merge Strategy: $am",
        '',
        '  🔄 Rewrite Config :',
        '     • rewriteRef   : ' . ( $refs ne '' ? $refs : 'none' ),
        "     • rewriteMode  : $mode"
    );
    my @findings;
    push @findings, "Lossy merge strategy for refs/notes/ai: '$am' (may drop audit records or scramble headers)." if $am =~ /^(?:ours|theirs|cat_sort_uniq)$/;
    push @findings, "Lossy rewriteMode: '$mode' (will lose historical notes on amend/rebase)." if $mode eq 'ignore' || $mode eq 'overwrite';
    push @findings, 'refs/notes/ai is missing from notes.rewriteRef (amends will drop AI audit notes).' if index( $refs, 'refs/notes/ai' ) < 0;
    my $env = $ENV{GIT_NOTES_REWRITE_MODE} // '';
    push @findings, "Environment override GIT_NOTES_REWRITE_MODE='$env' is lossy." if $env ne '' && $env ne 'concatenate';
    if (@findings) {
        say_lines('');
        if ( $guard eq 'enforce' ) {
            print STDERR "❌ [Audit Guard: ENFORCE Violation]\n", map {"   • $_\n"} @findings;
            return RETURN_FAIL;
        }
        say_lines( '⚠️  [Audit Guard: Advisory Warning]', map {"   • $_"} @findings );
    }
    my $dir     = AAPP::Paths::resolve()->{git_dir};
    my @pending = defined $dir && -d $dir ? sort glob("$dir/aapp_pending_note.*") : ();
    say_lines( '', '  📝 Staged Note Buffers: ' . scalar(@pending) . ' pending' );
    foreach my $pf (@pending) {
        my $hash = $pf =~ s{.*/aapp_pending_note\.}{}r;
        my $kind = 'General';
        if ( open( my $in, '<:encoding(UTF-8)', $pf ) ) {
            $kind = 'AI Trace' if grep {/^AI-Agent:/} <$in>;
            close($in);
        }
        say_lines("     • SHA256: $hash ($kind)");
    }
    say_lines('============================================================');
    return observed( 'status', remote => $remote );
}

# Usage     : stage("<text>", msg => "<message>" | msg-file => <path>, agent => <A>, vendor => <V>, model => <M>)
# Purpose   : Writes the note buffer the next commit with that message attaches: an AI trace in
#             refs/notes/ai when an identity is given, else a general note.
# Returns   : RETURN_OK; RETURN_FAIL when the message or the body is missing.
sub stage
{
    my (@args) = @_;
    ensure_setup();
    my %opt = ( content => '', msg => '', 'msg-file' => '', agent => '', vendor => '', model => '' );
    while (@args) {
        my $t = shift(@args);
        if ( exists $opt{$t} && $t ne 'content' ) {
            $opt{$t} = shift(@args) // '';
        } elsif ( $opt{content} eq '' ) {
            $opt{content} = $t;
        } elsif ( $opt{msg} eq '' ) {
            $opt{msg} = $t;
        }
    }
    if ( $opt{'msg-file'} ne '' && -f $opt{'msg-file'} && open( my $mf, '<:encoding(UTF-8)', $opt{'msg-file'} ) ) {
        $opt{msg} = do { local $/; <$mf> } =~ s/\n+\z//r;
        close($mf);
    }
    if ( $opt{msg} eq '' ) {
        print STDERR "❌ [Error] A planned commit message is required to key the staged note buffer.\n",
            "   Usage: aapp note stage \"<content>\" msg \"<commit-message>\" [agent <A> vendor <V> model <M>]\n";
        return RETURN_FAIL;
    }
    my $hash = strip_hash( $opt{msg} );
    if ( $hash eq '' ) {
        print STDERR "❌ [Error] Failed to compute commit message hash.\n";
        return RETURN_FAIL;
    }
    if ( $opt{content} eq '' && !-t STDIN ) {
        $opt{content} = do { local $/; <STDIN> } // '';
        $opt{content} =~ s/\n+\z//;
    }
    my ( $ref, $body ) = ( 'refs/notes/commits', '' );
    my @id = map { $opt{$_} ne '' ? ( { agent => 'AI-Agent', vendor => 'AI-Vendor', model => 'AI-Model' }->{$_} . ": $opt{$_}" ) : () } qw(agent vendor model);
    if (@id) {
        $ref  = 'refs/notes/ai';
        $body = "X-AAPP-Ref: refs/notes/ai\n" . join( "\n", @id ) . ( $opt{content} ne '' ? "\n\n$opt{content}" : '' );
    } else {
        $body = "X-AAPP-Ref: refs/notes/commits\n$opt{content}";
    }
    my $dir = AAPP::Paths::resolve()->{git_dir};
    File::Path::make_path($dir) if defined $dir && !-d $dir;
    my $buffer = "$dir/aapp_pending_note.$hash";
    open( my $fh, '>:encoding(UTF-8)', $buffer ) or do {
        print STDERR "❌ [Error] Cannot write $buffer: $!\n";
        return RETURN_ERROR;
    };
    print {$fh} "$body\n";
    close($fh) or return RETURN_ERROR;
    say_lines( "✅ Staged note buffer for message SHA-256 ($hash):", "   Target Ref : $ref", "   Buffer File: $buffer",
        '   Next commit matching this message will automatically attach this note.' );
    return observed( 'stage', msg_sha => $hash, buffer_path => $buffer, ref => $ref );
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

# Usage     : push_notes([remote])
# Purpose   : Pushes the notes refs to the notes remote, never forced.
# Returns   : RETURN_OK; RETURN_FAIL without a remote; RETURN_ERROR when the push fails.
sub push_notes
{
    my ($given) = @_;
    ensure_setup();
    my $remote = notes_remote($given);
    if ( $remote eq '' ) {
        no_remote();
        return RETURN_FAIL;
    }
    my @refs = local_refs();
    if ( !@refs ) {
        say_lines('ℹ️  No local notes refs (refs/notes/commits or refs/notes/ai) exist to push.');
        return RETURN_OK;
    }
    say_lines("🚀 Pushing notes to '$remote' (@refs)...");
    require AAPP::Git::Remote;
    if ( ( AAPP::Git::Remote::push_refs( $remote, \@refs, { show => 1 } ) )[0] != RETURN_OK ) {
        return RETURN_ERROR;
    }
    say_lines('✨ Notes pushed successfully.');
    return observed( 'push', ref => join( ' ', @refs ), remote => $remote );
}

# Usage     : pull_notes([remote])
# Purpose   : Fetches the remote's notes into refs/notes/remote/<remote>/ and merges each into its
#             local ref by its merge strategy; a missing local ref starts from the remote one.
# Returns   : RETURN_OK; RETURN_FAIL without a remote or on a manual merge conflict; RETURN_ERROR when a
#             merge fails.
sub pull_notes
{
    my ($given) = @_;
    ensure_setup();
    my $remote = notes_remote($given);
    if ( $remote eq '' ) {
        no_remote();
        return RETURN_FAIL;
    }
    say_lines("📥 Fetching notes from '$remote'...");
    require AAPP::Git::Refs;
    require AAPP::Git::History;
    require AAPP::Git::Remote;
    # A remote without one of the notes refs is no failure: what it has is merged below.
    my ($fetched) = AAPP::Git::Remote::fetch( $remote, [ "+refs/notes/commits:refs/notes/remote/$remote/commits", "+refs/notes/ai:refs/notes/remote/$remote/ai" ] );
    AAPP::Logger::print_msg( 'WARN', "Fetching notes from '$remote': " . AAPP::Git::last_error() ) if $fetched != RETURN_OK;
    my @merged;
    foreach my $name (qw(commits ai)) {
        my $theirs = "refs/notes/remote/$remote/$name";
        my ( $has, $sha ) = AAPP::Git::Refs::rev($theirs);
        next if $has != RETURN_OK;
        my $ours = "refs/notes/$name";
        my $strategy = merge_strategy( $name, 'union' );
        say_lines("  🔄 Merging $name (strategy: $strategy)...");
        push @merged, $ours;
        if ( !( AAPP::Git::Refs::ref_exists($ours) )[1] ) {
            if ( ( AAPP::Git::Refs::update_ref( $ours, $sha ) )[0] != RETURN_OK ) {
                print STDERR "❌ [Error] Could not start $ours from $theirs: " . AAPP::Git::last_error() . "\n";
                return RETURN_ERROR;
            }
            say_lines("     • Initialized $ours from $theirs");
            next;
        }
        if ( $strategy eq 'manual' ) {
            if ( ( AAPP::Git::History::notes_merge( $ours, $theirs, { show => 1 } ) )[0] != RETURN_OK ) {
                print STDERR "❌ [Error] Merge conflict in $ours.\n",
                    "   👉 Resolve conflict with 'git notes merge --commit' or abort with 'git notes merge --abort'.\n";
                return RETURN_FAIL;
            }
        } elsif ( ( AAPP::Git::History::notes_merge( $ours, $theirs, { strategy => $strategy, show => 1 } ) )[0] != RETURN_OK ) {
            return RETURN_ERROR;
        }
    }
    say_lines('✨ Notes pulled and merged successfully.');
    return observed( 'pull', ref => join( ' ', @merged ), remote => $remote );
}

# Usage     : no_remote()
# Purpose   : The refusal of a push or pull without a notes remote.
# Returns   : 1
sub no_remote
{
    print STDERR "❌ [Error] No notes remote configured.\n",
        "   Set 'aapp.notesRemote' (e.g. 'git config aapp.notesRemote origin') or pass [remote] explicitly.\n";
    return 1;
}

sub help
{
    say_lines(
        "Usage: $USAGE",
        '',
        'Manage general developer notes and AI audit traces.',
        '',
        'Commands:',
        '  status                       Display notes remote, merge strategies, and pending buffers',
        '  stage "<text>" [options]     Pre-stage a note buffer for the next commit',
        '  push [remote]                Push notes refs (refs/notes/commits, refs/notes/ai) to remote',
        '  pull [remote]                Fetch and merge remote notes safely (union default)',
        '',
        'Stage Options:',
        '  msg "<commit-message>"       Planned commit message (required to key the buffer)',
        '  agent <name>                 AI Agent name (targets refs/notes/ai)',
        '  vendor <vendor>              AI Vendor name',
        '  model <model>                AI Model identifier',
        '',
        'Configuration:',
        '  git config aapp.notesRemote <remote>     Set remote for notes push/pull (unset = local only)',
        '  git config aapp.aiNotesGuard warn|enforce Audit guard level (default: warn)'
    );
    return RETURN_OK;
}

1;
