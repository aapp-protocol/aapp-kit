package AAPP::Runner::Commit;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Temp     ();
use AAPP::Amend ();
use AAPP::Attribution ();
use AAPP::CommitEngine ();
use AAPP::Config      ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR DEFAULT_CHANGELOG_MAX_LEN);
use AAPP::Doc::Head ();
use AAPP::Implemented ();
use AAPP::JSON     ();
use AAPP::Logger   ();
use AAPP::MiniPlan ();
use AAPP::Paths    ();
use AAPP::Plan     ();
use AAPP::Runner   ();
use AAPP::State    ();
use AAPP::Util     ();
use AAPP::Git          ();
use AAPP::Git::Refs    ();
use AAPP::Git::History ();
use AAPP::Git::Index   ();

# The words of 'aapp commit'; any other first argument is the commit of the staged change.
our @WORDS = qw(request amend adopt record);

# The identity keywords every form that commits takes.
our %IDENTITY = map { ( $_ => 'optional' ) } @AAPP::Attribution::IDENTITY_KEYWORDS;

# 'commit [ changelog "<text>" ] [ note "<text>" ] [ agent <A> vendor <V> model <M> ] "<msg>"'
our %SPEC = (
    verb     => 'commit',
    targets  => [],
    keywords => { changelog => 'optional', note => 'optional', %IDENTITY },
    texts    => 1,
);

# The pointer a refusal of the command's form ends with.
our $SEE = "; see 'aapp help commit'";

# Usage     : if ( AAPP::Runner::Commit->stream() ) { ... }
# Purpose   : Declares the run a stream: git's own lines and its hooks' go to stderr under json.
# Returns   : 1
sub stream { return 1; }

# Usage     : AAPP::Runner::Commit->run( [ changelog "<text>" ] [ note "<text>" ] [ agent <A> vendor <V> model <M> ] "<msg>" | ( request | amend | adopt | record ) … )
# Purpose   : 'aapp commit': the plan-bound code commit of the staged change, with the attribution the mode
#             asks for, the plan's CHANGELOG.md entry and the commit recorded in the plan's '* **Commits:**'
#             in a plans commit of the plan file alone. A first argument that is a word runs
#             AAPP::Runner::Commit::<Word>; a bare noun answers the advisory.
# Returns   : The result: plan_id, sha, branch; a refusal.
sub run
{
    my ( $class, @args ) = @_;
    if ( !@args || grep { $_ eq $args[0] } @WORDS ) {
        return AAPP::Runner::delegate( 'AAPP::Runner::Commit', 'commit word', \@WORDS, @args );
    }
    my ( $rc, $c ) = begin( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return $c;
    }
    if ( AAPP::Config::commit_mode() eq 'atomic' ) {
        my ($first) = AAPP::Doc::Head->plan_doc( $c->{pf} )->commits();
        if ( defined $first ) {
            return answer( $c, RETURN_FAIL, "aapp.commitMode=atomic: $c->{pid} already has commit $first. Fold changes in with 'aapp commit amend', or set aapp.commitMode=microcommits." );
        }
    }
    return commit_staged($c);
}

# Usage     : my ($rc, $c_or_refusal) = begin(\%spec, @args)
# Purpose   : The start every form shares: its arguments read against its spec, the identity keywords
#             together or not at all, then the plan the commit belongs to, in development and held by
#             this checkout, without edits that did not come through the kit.
# Returns   : (RETURN_OK, the commit's context), or (RETURN_FAIL, the refusal result).
sub begin
{
    my ( $spec, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( $spec, @args );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, AAPP::Runner::refusal($parsed) );
    }
    my %kw = %{ $parsed->{keywords} };
    my ( $id_rc, $why ) = AAPP::Attribution::identity_keywords( \%kw );
    if ( $id_rc != RETURN_OK ) {
        return ( RETURN_FAIL, AAPP::Runner::refusal( $why . $SEE ) );
    }
    my %c = (
        msg       => $parsed->{texts}[0] // '',
        targets   => $parsed->{targets},
        amendment => '',
        warned    => 0,
        map { ( $_ => $kw{$_} // '' ) } qw(changelog note agent vendor model),
    );
    $c{msg_given} = exists $kw{msg} ? 1 : 0;
    $c{msg}       = $kw{msg} if exists $kw{msg};
    my ( $b_rc, $pf, $pid ) = bound_plan();
    if ( $b_rc != RETURN_OK ) {
        return ( RETURN_FAIL, answer( \%c, RETURN_FAIL, $pf ) );
    }
    @c{qw(pf pid)} = ( $pf, $pid );
    my $refused = AAPP::Implemented::write_refusal($pf);
    if ( defined $refused ) {
        return ( RETURN_FAIL, answer( \%c, RETURN_FAIL, $refused ) );
    }
    my $held = AAPP::Plan::holding_worktree($pid);
    if ( defined $held ) {
        return ( RETURN_FAIL, answer( \%c, RETURN_FAIL, "Plan '$pid' is already bound in worktree '$held'." ) );
    }
    # Before the code commit: a plan with uncommitted edits would refuse its record afterwards.
    my ( $u_rc, $u_why ) = AAPP::Plan::refuse_uncommitted( $pf, 'Commit' );
    if ( $u_rc != RETURN_OK ) {
        return ( RETURN_FAIL, answer( \%c, RETURN_FAIL, $u_why ) );
    }
    return ( RETURN_OK, \%c );
}

# Usage     : return answer(\%c, RETURN_OK, 'Committed …', \%data)
# Purpose   : A form's result; a success after a warned step is a warning.
# Returns   : { rc, message, data }.
sub answer
{
    my ( $c, $rc, $message, $data ) = @_;
    $rc = RETURN_WARN if $rc == RETURN_OK && $c->{warned};
    return { rc => $rc, message => $message // '', data => $data // {} };
}

# Usage     : warned(\%c, 'R5 was not rebased: …')
# Purpose   : Prints a warning step; the form's success then returns RETURN_WARN.
# Returns   : 1
sub warned
{
    my ( $c, $text ) = @_;
    AAPP::Logger::print_msg( RETURN_WARN, $text, 1 );
    $c->{warned} = 1;
    return 1;
}

# Usage     : my ($rc, $plan_file, $plan_id) = bound_plan()
# Purpose   : The plan a commit belongs to: the one this checkout's buffer names, else the only plan
#             In Development that no other worktree holds.
# Returns   : (RETURN_OK, path, id), or (RETURN_FAIL, $message).
sub bound_plan
{
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d "$plans/current" ) {
        return ( RETURN_FAIL, '.plans/current directory not found.' );
    }
    my @files = grep { File::Basename::basename($_) !~ /^000-/ } glob("$plans/current/*.md");
    my $bound = AAPP::State::active_plan_id();
    if ( defined $bound ) {
        foreach my $pf (@files) {
            my $id   = ( AAPP::Doc::Head->plan_doc($pf)->header('Plan ID') // '' ) =~ s/\s//gr;
            my $base = File::Basename::basename( $pf, '.md' );
            if (   $id eq $bound
                || "P-$id" eq $bound
                || $base eq $bound
                || index( $base, "$bound-" ) == 0
                || index( $base, "P$bound-" ) == 0
                || index( $base, "P-$bound-" ) == 0 )
            {
                return ( RETURN_OK, $pf, $id ne '' ? $id : $bound );
            }
        }
    }
    my @held = AAPP::State::held_plans();
    my @dev  = grep { AAPP::Implemented::holds_targets( $_->status_slug() // '' ) && !defined AAPP::State::plan_held_by( $_, @held ) } map { AAPP::Doc::Head->plan_doc($_) } @files;
    if ( @dev == 1 ) {
        my $id = ( $dev[0]->header('Plan ID') // '' ) =~ s/\s//gr;
        return ( RETURN_OK, $dev[0]{file}, $id ne '' ? $id : ( split( /-/, File::Basename::basename( $dev[0]{file}, '.md' ) ) )[0] );
    }
    if ( !@dev ) {
        return ( RETURN_FAIL, "No plan is currently ⚡ In Development.\n   Run 'aapp start <id>' or 'aapp active <id>' to begin." );
    }
    return ( RETURN_FAIL,
        "Multiple plans are currently ⚡ In Development:\n" . join( '', map { '   • ' . File::Basename::basename( $_->{file}, '.md' ) . "\n" } @dev ) . "   Run 'aapp active <id>' to designate the active commit context." );
}

# Usage     : my ($rc, $why) = changelog_token(\%c)
# Purpose   : 'changelog' is an issue fix's own entry at its first commit (P-66); a plan declares its
#             entry in its header. A fix without an entry must name one.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub changelog_token
{
    my ($c) = @_;
    my ( $pf, $pid, $text ) = @{$c}{qw(pf pid changelog)};
    if ( $pid !~ /^#/ ) {
        return $text eq '' ? ( RETURN_OK, '' ) : ( RETURN_FAIL, "'changelog' is for issue fixes; $pid declares its entry in its '* **Changelog:**' line ('aapp plan commit')." );
    }
    my $doc = AAPP::Doc::Head->plan_doc($pf);
    my ($section) = $doc->changelog_decl();
    if ( defined $section && ( $text eq '' || $doc->commits() ) ) {
        return $text eq '' ? ( RETURN_OK, '' ) : ( RETURN_FAIL, "$pid already has its changelog entry; reword its '* **Changelog:**' line with 'aapp plan commit'." );
    }
    if ( $text ne '' ) {
        my ( $rc, $why ) = AAPP::Plan::write_plan_field( $pf, 'Changelog', "Fixed: $text" );
        return $rc == RETURN_OK ? ( RETURN_OK, '' ) : ( RETURN_FAIL, $why ne '' ? $why : "Could not write ${pid}'s changelog entry." );
    }
    return ( RETURN_FAIL,
        "$pid has no changelog entry yet; say what the fix changed:\n   aapp commit changelog \"<what the fix changed>\" \"" . ( $c->{msg} ne '' ? $c->{msg} : '<msg>' ) . '"' );
}

# Usage     : my ($rc, $why) = identity(\%c)
# Purpose   : The AI identity of the commit (keywords, AAPP_AGENT_*, worktree config) and the mode; strict
#             mode refuses a commit without one.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub identity
{
    my ($c) = @_;
    $c->{identity} = AAPP::Attribution::resolve_ai_identity( @{$c}{qw(agent vendor model)} ) // '';
    foreach my $k (qw(Agent Vendor Model)) {
        my ($v) = $c->{identity} =~ /^AI-$k:\s*(.*)$/m;
        $c->{ 'id_' . lc($k) } = $v // '';
    }
    $c->{mode} = AAPP::Attribution::mode_setting();
    if ( $c->{mode} eq 'strict' && $c->{identity} eq '' ) {
        return ( RETURN_FAIL, "Strict attribution mode requires valid AI identity.\n   Give 'agent <A> vendor <V> model <M>' or set the AAPP_AGENT_* environment variables." );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $why) = record_plan(\%c, $subject)
# Purpose   : Commits the plan file alone, with the commit's AI identity on the plans commit; the
#             implemented switch (AAPP::Implemented) rides in it and is dispatched after it.
# Returns   : (RETURN_OK, '', $change), or (RETURN_ERROR, $message).
sub record_plan
{
    my ( $c, $subject ) = @_;
    my $change = AAPP::Implemented::implemented_sync( $c->{pf}, 'commit' );
    local $ENV{AAPP_AGENT_NAME}   = $c->{id_agent};
    local $ENV{AAPP_AGENT_VENDOR} = $c->{id_vendor};
    local $ENV{AAPP_AGENT_MODEL}  = $c->{id_model};
    my ( $rc, $why ) = AAPP::CommitEngine::plans_commit( $subject, 'current/' . File::Basename::basename( $c->{pf} ) );
    return ( RETURN_ERROR, $why ) if $rc != RETURN_OK;
    AAPP::Implemented::dispatch($change);
    return ( RETURN_OK, '', $change );
}

# Usage     : my $branch = branch_name()
# Purpose   : The checked-out branch, as the plan records it.
# Returns   : The name, or 'detached'.
sub branch_name
{
    my ( undef, $b ) = AAPP::Git::Refs::current_branch();
    return $b eq '' || $b eq 'HEAD' ? 'detached' : $b;
}

# Usage     : my ($rc, @short) = verified_shas(\@shas)
# Purpose   : The commits given, each known and contained in a branch or remote ref, as short hashes in
#             their order, each once.
# Returns   : (RETURN_OK, @short), or (RETURN_FAIL, $message).
sub verified_shas
{
    my ($given) = @_;
    my ( @short, %seen );
    foreach my $s ( @{$given} ) {
        if ( ( AAPP::Git::Refs::rev("$s^{commit}") )[0] != RETURN_OK ) {
            return ( RETURN_FAIL, "Unknown or invalid commit object: '$s'." );
        }
        my ( undef, $refs ) = AAPP::Git::Refs::refs_containing( $s, [ 'refs/heads', 'refs/remotes' ] );
        if ( !@{$refs} ) {
            return ( RETURN_FAIL, "Commit '$s' is not contained in any branch or ref." );
        }
        my ( undef, $sh ) = AAPP::Git::Refs::short($s);
        push @short, $sh if !$seen{$sh}++;
    }
    return ( RETURN_OK, @short );
}

# Usage     : my $answer = commit_staged(\%c)
# Purpose   : The commit form and amend outside an amendment's mini plan: the fix's changelog entry, the
#             identity, then the commit. A request's file, or its commit, is refused: it is made alone.
# Returns   : The result.
sub commit_staged
{
    my ($c) = @_;
    my %granted = map { ( $_ => 1 ) } AAPP::Amend::granted_paths( AAPP::Doc::Head->plan_doc( $c->{pf} ) );
    my ($file) = grep { $granted{$_} } @{ ( AAPP::Git::Index::staged_paths() )[1] };
    return answer( $c, RETURN_FAIL, "`$file` is an approved request's file; unstage it here and commit it alone: aapp commit request <n> \"<msg>\"." ) if defined $file;
    my ($record) = $c->{amend} ? ( AAPP::Git::History::message('HEAD') )[1] =~ /^Amendment: (R[0-9]+)$/m : ();
    return answer( $c, RETURN_FAIL, "The last commit is $record\'s and holds its file only; commit other work with 'aapp commit \"<msg>\"' (a second commit of the plan needs aapp.commitMode=microcommits)." ) if defined $record;
    foreach my $step ( \&changelog_token, \&identity ) {
        my ( $rc, $why ) = $step->($c);
        if ( $rc != RETURN_OK ) {
            return answer( $c, $rc, $why );
        }
    }
    return code_commit($c);
}

# Usage     : my $answer = code_commit(\%c)
# Purpose   : A commit (or 'amend' of HEAD) of the staged change: the plan's changelog entry rides along,
#             the message is decorated, the note attached, and the plan records the commit.
# Returns   : The result: plan_id, sha, branch.
sub code_commit
{
    my ($c) = @_;
    my $old = '';
    if ( $c->{amend} ) {
        ( undef, $old ) = AAPP::Git::Refs::short('HEAD');
        ( undef, $c->{msg} ) = AAPP::Git::History::message('HEAD') if $c->{msg} eq '';
    } elsif ( !( AAPP::Git::Index::has_staged() )[1] ) {
        return answer( $c, RETURN_FAIL, 'Nothing staged to commit.' );
    }
    my ( $rc, $written ) = changelog_sync( $c->{pf}, $c->{pid} );
    if ( $rc != RETURN_OK ) {
        return answer( $c, RETURN_FAIL, $written );
    }
    my $why;
    my $tmp = message_file( $c->{msg} );
    my ( $d_rc, $d_why ) = AAPP::Attribution::attribution_decorate( $tmp, $c->{identity} );
    if ( $d_rc != RETURN_OK ) {
        unlink($tmp);
        return answer( $c, $d_rc, $d_why );
    }
    my ( $ok, $new ) = AAPP::Git::Index::commit( read_text($tmp), { amend => $c->{amend}, show => 1, short => 1, env => { AAPP_COMMIT_HELPER => 1 } } );
    unlink($tmp);
    if ( $ok != RETURN_OK ) {
        return answer( $c, RETURN_ERROR, 'The commit was not made; git and its hooks said why above.' );
    }
    my ( $n_rc, $n_why ) = attach_note( $c, $new );
    if ( $n_rc != RETURN_OK ) {
        return answer( $c, $n_rc, $n_why );
    }
    my @shas     = AAPP::Doc::Head->plan_doc( $c->{pf} )->commits();
    my $replaced = 0;
    if ( $c->{amend} && $old ne '' ) {
        @shas = map { $_ eq $old ? do { $replaced = 1; $new } : $_ } @shas;
    }
    push @shas, $new if !$replaced;
    my ( $w_rc, $w_why ) = AAPP::Plan::write_plan_commits( $c->{pf}, @shas );
    warned( $c, $w_why ) if $w_rc != RETURN_OK;
    my ( $s_rc, $s_why ) = AAPP::Plan::stamp_modes( $c->{pf}, $new );
    if ( $s_rc != RETURN_OK ) {
        warned( $c, "Could not record the commit and changelog modes in $c->{pid}." . ( $s_why ne '' ? "\n   $s_why" : '' ) );
    }
    my $change;
    ( $rc, $why, $change ) = record_plan( $c, "plan(record): record $new for $c->{pid}" );
    if ( $rc != RETURN_OK ) {
        return answer( $c, RETURN_ERROR, "Code commit $new succeeded, but plan recording failed.\n   Repair with: aapp commit adopt $new" . ( $why ne '' ? "\n   $why" : '' ) );
    }
    my $root = AAPP::Paths::resolve()->{root} // '';
    my $data = AAPP::Plan::hook_data(
        command    => '"commit"',
        event      => '"record"',
        plan_id    => AAPP::JSON::json_str( $c->{pid} ),
        commit_sha => AAPP::JSON::json_str($new),
        subject    => AAPP::JSON::json_str( $c->{msg} ),
        worktree   => AAPP::JSON::json_str($root),
        agent      => AAPP::JSON::json_str( $c->{id_agent} ),
        vendor     => AAPP::JSON::json_str( $c->{id_vendor} ),
        model      => AAPP::JSON::json_str( $c->{id_model} )
    );
    AAPP::Plan::hook( 'post-commit', $data );
    my $branch = branch_name();
    observed( $c->{amend} ? 'amend' : 'commit', $c, $new, $branch, $written );
    my $did = $c->{amend} ? ( $replaced ? "Amended $old into $new" : "Amended into $new" ) : "Committed $new";
    return answer( $c, RETURN_OK, AAPP::Implemented::note( "$did on $branch; recorded in $c->{pid}.", $change ), { plan_id => $c->{pid}, sha => $new, branch => $branch } );
}

# Usage     : my ($rc, $message) = attach_note(\%c, $sha)
# Purpose   : The note of a commit: the text given, or the AI identity in notes mode or with aapp.aiNotes.
# Returns   : (RETURN_OK, ''), or Attribution's (rc, $message) when the note cannot be attached.
sub attach_note
{
    my ( $c, $sha ) = @_;
    my $notes = ( AAPP::Config::get('aapp.aiNotes') // 'false' ) eq 'true';
    if ( $c->{note} eq '' && !( $c->{identity} ne '' && ( $c->{mode} eq 'notes' || $notes ) ) ) {
        return ( RETURN_OK, '' );
    }
    return AAPP::Attribution::attribution_note( $sha, $c->{identity}, $c->{note} );
}

# Usage     : observed($event, \%c, $sha, $branch, $changelog_written, %extra)
# Purpose   : The commit event.
# Returns   : 1
sub observed
{
    my ( $event, $c, $sha, $br, $written, %extra ) = @_;
    AAPP::Logger::log_event( 'commit', $event, {
        id                => $c->{pid},
        code_sha          => $sha,
        plan_sha          => ( AAPP::Git::Refs::short( 'HEAD', { dir => AAPP::State::plans_root() } ) )[1],
        branch            => $br,
        commit_mode       => AAPP::Config::commit_mode(),
        changelog_mode    => AAPP::Config::changelog_mode(),
        changelog_written => $written ? 1 : 0,
        amendment_num     => $c->{amendment} ne '' ? "R$c->{amendment}" : '',
        owner_id          => $extra{owner} // '',
        landed_on         => $extra{landed_on} // '',
        note_ref          => $extra{note_ref} // '',
    } );
    return 1;
}

# Usage     : my $path = message_file($text)
# Purpose   : A temporary file holding a commit message and its newline.
# Returns   : The path.
sub message_file
{
    my ($text) = @_;
    my ( $fh, $path ) = File::Temp::tempfile( 'aapp-commit-msg.XXXXXX', TMPDIR => 1 );
    binmode( $fh, ':encoding(UTF-8)' );
    print {$fh} "$text\n";
    close($fh);
    return $path;
}

# Usage     : my $text = read_text($path)
# Purpose   : A file's text.
# Returns   : The text, '' when it cannot be read.
sub read_text
{
    my ($path) = @_;
    open( my $in, '<:encoding(UTF-8)', $path ) or return '';
    my $text = do { local $/; <$in> } // '';
    close($in);
    return $text;
}

# Usage     : my ($rc, $written) = changelog_sync($plan_file, 'P-12' [, $root])
# Purpose   : In plan mode (aapp.changelogMode, default) CHANGELOG.md carries the plan's declared entry once
#             under '## [Unreleased]', staged with the commit: absent, it becomes the first bullet of its
#             section; worded differently, that one line is replaced; current, it is left alone. The
#             CHANGELOG.md is the one at $root, else at the checkout's top level. Prints its steps (a
#             group's done calls it too).
# Returns   : (RETURN_OK, 1 when written), or (RETURN_FAIL, $message).
sub changelog_sync
{
    my ( $pf, $pid, $root ) = @_;
    if ( AAPP::Config::changelog_mode() ne 'plan' ) {
        return ( RETURN_OK, 0 );
    }
    my $cl = ( $root // AAPP::Paths::resolve()->{root} // '.' ) . '/CHANGELOG.md';
    my ( $section, $text ) = AAPP::Doc::Head->plan_doc($pf)->changelog_decl();
    if ( !defined $section ) {
        AAPP::Logger::print_msg( RETURN_OK, "$pid declares no '**Changelog:**' entry; CHANGELOG.md is left to you (declare it with 'aapp plan commit').", 1 );
        return ( RETURN_OK, 0 );
    }
    if ( !-f $cl ) {
        AAPP::Logger::print_msg( RETURN_OK, "No CHANGELOG.md at the repository root; ${pid}'s entry was not written.", 1 );
        return ( RETURN_OK, 0 );
    }
    my $bullet = AAPP::Plan::changelog_bullet( $text, $pid );
    my ( $m_rc, $max ) = AAPP::Config::get_int( 'aapp.changelogMaxLen', DEFAULT_CHANGELOG_MAX_LEN );
    if ( $m_rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, $max, 1 );
        $max = DEFAULT_CHANGELOG_MAX_LEN;
    }
    if ( length($bullet) > $max ) {
        return ( RETURN_FAIL, "${pid}'s changelog entry is " . length($bullet) . " characters; the limit is $max." );
    }
    my $lines = AAPP::Plan::read_lines($cl) // [];
    my ( $in, $current ) = ( 0, '' );
    foreach my $line ( @{$lines} ) {
        if ( $line =~ /^## / ) {
            $in = $line =~ /^## \[Unreleased\]/ ? 1 : 0;
            next;
        }
        if ( $in && $line =~ /^[-*] / && index( $line, "(`$pid`)" ) >= 0 ) {
            $current = $line;
            last;
        }
    }
    if ( $current eq $bullet ) {
        return ( RETURN_OK, 0 );
    }
    my ( $rc, $why ) = changelog_put( $cl, $section, $bullet, $current, "${pid}'s entry" );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $why );
    }
    AAPP::Logger::print_msg( RETURN_OK,
        $current ne '' ? "Updated ${pid}'s entry in CHANGELOG.md to the plan's declaration." : "Wrote ${pid}'s declared entry to CHANGELOG.md.", 1 );
    return ( RETURN_OK, 1 );
}

# Usage     : my ($rc, $why) = changelog_put($changelog, 'Fixed', $bullet, $current_line, "P-12's entry")
# Purpose   : Writes a bullet under '## [Unreleased]' and stages CHANGELOG.md: in place of $current when
#             given, else as the first bullet of '### <section>' (made at the end of Unreleased when missing).
#             The one writer of a kit changelog line.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message).
sub changelog_put
{
    my ( $cl, $section, $bullet, $current, $what ) = @_;
    my $lines = AAPP::Plan::read_lines($cl) // [];
    if ( !grep {/^## \[Unreleased\]/} @{$lines} ) {
        return ( RETURN_FAIL, "CHANGELOG.md has no '## [Unreleased]' heading for $what." );
    }
    if ( @{ ( AAPP::Git::Index::changed_paths( { paths => [$cl] } ) )[1] } ) {
        return ( RETURN_FAIL, 'CHANGELOG.md has unstaged edits; stage or discard them first.' );
    }
    my $in      = 0;
    my $heading = "### $section";
    my ( @out, $done );
    foreach my $line ( @{$lines} ) {
        if ( $line =~ /^## / ) {
            if ( $in && !$done && $current eq '' ) {
                push @out, $heading, $bullet, '';
                $done = 1;
            }
            $in = $line =~ /^## \[Unreleased\]/ ? 1 : 0;
            push @out, $line;
            next;
        }
        if ( $in && !$done && $current ne '' && $line eq $current ) {
            push @out, $bullet;
            $done = 1;
            next;
        }
        if ( $in && !$done && $current eq '' && $line eq $heading ) {
            push @out, $line, $bullet;
            $done = 1;
            next;
        }
        push @out, $line;
    }
    push @out, $heading, $bullet if $in && !$done && $current eq '';
    if ( AAPP::Plan::write_lines( $cl, \@out ) != RETURN_OK ) {
        return ( RETURN_FAIL, 'Could not update CHANGELOG.md.' );
    }
    if ( ( AAPP::Git::Index::stage( [$cl] ) )[0] != RETURN_OK ) {
        return ( RETURN_FAIL, 'Could not stage CHANGELOG.md: ' . AAPP::Git::last_error() );
    }
    return ( RETURN_OK, '' );
}

1;
