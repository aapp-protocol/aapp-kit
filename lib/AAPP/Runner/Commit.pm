package AAPP::Runner::Commit;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd            ();
use File::Basename ();
use File::Spec     ();
use File::Temp     ();
use AAPP::Attribution ();
use AAPP::CommitEngine ();
use AAPP::Config      ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR DEFAULT_CHANGELOG_MAX_LEN);
use AAPP::JSON   ();
use AAPP::Logger   ();
use AAPP::MiniPlan ();
use AAPP::Paths    ();
use AAPP::Plan     ();
use AAPP::State    ();
use AAPP::Git          ();
use AAPP::Git::Refs    ();
use AAPP::Git::History ();
use AAPP::Git::Index   ();

# The tokens that end an 'adopt' list of commits.
our %ADOPT_END = map { $_ => 1 } qw(agent vendor model note changelog);

# The tokens that take the next argument as their value.
our %VALUE_OF = ( agent => 'agent', vendor => 'vendor', model => 'model', note => 'note', changelog => 'changelog' );

# Usage     : AAPP::Runner::Commit->run("<msg>" [amend | amendment <n> | adopt <sha>… | record (<sha>… | none)] [agent <A> vendor <V> model <M>] [note "<text>"] [changelog "<text>"])
# Purpose   : 'aapp commit': the plan-bound code commit. It commits the staged change with the
#             attribution the mode asks for, writes the plan's CHANGELOG.md entry, and records the
#             commit in the plan's '* **Commits:**' in a plans commit of the plan file alone.
# Returns   : RETURN_OK; RETURN_FAIL when refused; RETURN_ERROR when git fails.
sub run
{
    my ( $class, @args ) = @_;
    my %c = ( amend => 0, adopt => 0, record => 0, msg => '', shas => [], agent => '', vendor => '', model => '', note => '', changelog => '', amendment => '' );
    while (@args) {
        my $t = shift(@args);
        if ( $t eq 'amend' ) {
            $c{amend} = 1;
        } elsif ( $t eq 'amendment' ) {
            $c{amendment} = shift(@args) // '';
            if ( $c{amendment} !~ /^[0-9]+$/ ) {
                return refuse(q{'amendment' needs a request number: aapp commit "<msg>" amendment <n>.});
            }
        } elsif ( $t eq 'adopt' ) {
            $c{adopt} = 1;
            push @{ $c{shas} }, shift(@args) while @args && !$ADOPT_END{ $args[0] };
        } elsif ( $t eq 'record' ) {
            $c{record} = 1;
            push @{ $c{shas} }, shift(@args) while @args && !$ADOPT_END{ $args[0] };
        } elsif ( exists $VALUE_OF{$t} ) {
            $c{ $VALUE_OF{$t} } = shift(@args) // '';
        } elsif ( $c{adopt} || $c{record} ) {
            push @{ $c{shas} }, $t;
        } else {
            $c{msg} = $c{msg} eq '' ? $t : "$c{msg} $t";
        }
    }
    my ( $pf, $pid ) = bound_plan();
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    @c{qw(pf pid)} = ( $pf, $pid );
    if ( ( AAPP::Config::plan_status_slug($pf) // '' ) ne 'in-development' ) {
        return refuse( "Plan '" . File::Basename::basename($pf) . "' is not " . AAPP::Config::plan_status_render('in-development') . '.' );
    }
    my $held = AAPP::Plan::holding_worktree($pid);
    if ( defined $held ) {
        return refuse("Plan '$pid' is already bound in worktree '$held'.");
    }
    # Before the code commit: a plan with uncommitted edits would refuse its record afterwards.
    if ( AAPP::Plan::refuse_uncommitted( $pf, 'Commit' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( $c{amendment} ne '' ) {
        if ( $c{amend} || $c{adopt} || $c{record} || $c{changelog} ne '' ) {
            return refuse(q{'amendment' takes a message and the attribution tokens only; not 'amend', 'adopt', 'record' or 'changelog'.});
        }
        return amendment( \%c );
    }
    my $mini = $c{amend} ? AAPP::MiniPlan::of_name($pf) : undef;
    if ( defined $mini && $mini->{kind} eq 'amendment' ) {
        if ( $c{adopt} || $c{record} || $c{changelog} ne '' || $c{msg} ne '' ) {
            return refuse(q{'amend' in an amendment's mini plan folds the staged fix into its one commit and lands it; it takes no message, 'adopt', 'record' or 'changelog'.});
        }
        return land_retry( \%c, $mini );
    }
    if ( $c{record} ) {
        if ( $c{amend} || $c{adopt} || $c{changelog} ne '' || $c{msg} ne '' ) {
            return refuse( q{'record' takes commit SHAs or 'none' only; not 'amend', 'adopt', 'changelog' or a message.}, 'Record Refusal' );
        }
        if ( identity( \%c ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        return record( \%c );
    }
    if ( !$c{amend} && !$c{adopt} && AAPP::State::plan_commit_mode($pf) eq 'atomic' ) {
        my ($first) = AAPP::State::plan_commits($pf);
        if ( defined $first ) {
            return refuse("aapp.commitMode=atomic: $pid already has commit $first. Fold changes in with 'aapp commit amend', or set aapp.commitMode=microcommits.");
        }
    }
    if ( changelog_token( \%c ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( identity( \%c ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    return $c{adopt} ? adopt( \%c ) : code_commit( \%c );
}

# Usage     : return refuse('Nothing staged to commit.')
# Purpose   : A commit refusal on standard error.
# Returns   : RETURN_FAIL.
sub refuse
{
    my ( $text, $label ) = @_;
    $label //= 'Commit Refusal';
    print STDERR "❌ [$label] $text\n";
    return RETURN_FAIL;
}

# Usage     : my ($plan_file, $plan_id) = bound_plan()
# Purpose   : The plan a commit belongs to: the one this checkout's buffer names, else the only plan
#             In Development that no other worktree holds.
# Returns   : (path, id); () after a refusal.
sub bound_plan
{
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d "$plans/current" ) {
        refuse('.plans/current directory not found.');
        return;
    }
    my @files = grep { File::Basename::basename($_) !~ /^000-/ } glob("$plans/current/*.md");
    my $bound = AAPP::State::active_plan_id();
    if ( defined $bound ) {
        foreach my $pf (@files) {
            my $id   = ( AAPP::State::plan_field( $pf, 'Plan ID' ) // '' ) =~ s/\s//gr;
            my $base = File::Basename::basename( $pf, '.md' );
            if (   $id eq $bound
                || "P-$id" eq $bound
                || $base eq $bound
                || index( $base, "$bound-" ) == 0
                || index( $base, "P$bound-" ) == 0
                || index( $base, "P-$bound-" ) == 0 )
            {
                return ( $pf, $id ne '' ? $id : $bound );
            }
        }
    }
    my @held = AAPP::State::held_plans();
    my @dev  = grep { ( AAPP::Config::plan_status_slug($_) // '' ) eq 'in-development' && !defined AAPP::State::plan_held_by( $_, @held ) } @files;
    if ( @dev == 1 ) {
        my $id = ( AAPP::State::plan_field( $dev[0], 'Plan ID' ) // '' ) =~ s/\s//gr;
        return ( $dev[0], $id ne '' ? $id : ( split( /-/, File::Basename::basename( $dev[0], '.md' ) ) )[0] );
    }
    if ( !@dev ) {
        print STDERR "❌ [Commit Refusal] No plan is currently ⚡ In Development.\n   Run 'aapp start <id>' or 'aapp active <id>' to begin.\n";
        return;
    }
    print STDERR "❌ [Commit Refusal] Multiple plans are currently ⚡ In Development:\n", ( map { '   • ' . File::Basename::basename( $_, '.md' ) . "\n" } @dev ),
        "   Run 'aapp active <id>' to designate the active commit context.\n";
    return;
}

# Usage     : my $rc = changelog_token(\%c)
# Purpose   : 'changelog' is an issue fix's own entry at its first commit (P-66); a plan declares its
#             entry in its header. A fix without an entry must name one.
# Returns   : RETURN_OK; RETURN_FAIL after a refusal.
sub changelog_token
{
    my ($c) = @_;
    my ( $pf, $pid, $text ) = @{$c}{qw(pf pid changelog)};
    if ( $pid !~ /^#/ ) {
        return $text eq '' ? RETURN_OK : refuse("'changelog' is for issue fixes; $pid declares its entry in its '* **Changelog:**' line ('aapp plan commit').");
    }
    my ($section) = AAPP::State::plan_changelog_decl($pf);
    if ( defined $section ) {
        if ( $text ne '' && !AAPP::State::plan_commits($pf) ) {
            return AAPP::Plan::write_plan_field( $pf, 'Changelog', "Fixed: $text" ) == RETURN_OK ? RETURN_OK : RETURN_FAIL;
        }
        return $text eq '' ? RETURN_OK : refuse("$pid already has its changelog entry; reword its '* **Changelog:**' line with 'aapp plan commit'.");
    }
    if ( $text ne '' ) {
        return AAPP::Plan::write_plan_field( $pf, 'Changelog', "Fixed: $text" ) == RETURN_OK ? RETURN_OK : RETURN_FAIL;
    }
    if ( $c->{adopt} ) {
        return RETURN_OK;
    }
    print STDERR "❌ [Commit Refusal] $pid has no changelog entry yet; say what the fix changed:\n",
        '   aapp commit "' . ( $c->{msg} ne '' ? $c->{msg} : '<msg>' ) . "\" changelog \"<what the fix changed>\"\n";
    return RETURN_FAIL;
}

# Usage     : my $rc = identity(\%c)
# Purpose   : The AI identity of the commit (tokens, AAPP_AGENT_*, worktree config) and the mode; strict
#             mode refuses a commit without one.
# Returns   : RETURN_OK; RETURN_FAIL after a refusal.
sub identity
{
    my ($c) = @_;
    $c->{identity} = AAPP::Attribution::resolve_ai_identity( @{$c}{qw(agent vendor model)} ) // '';
    foreach my $k (qw(Agent Vendor Model)) {
        my ($v) = $c->{identity} =~ /^AI-$k:\s*(.*)$/m;
        $c->{ 'id_' . lc($k) } = $v // '';
    }
    $c->{mode} = AAPP::Config::get('aapp.aiAttribution') // 'none';
    if ( $c->{mode} eq 'strict' && $c->{identity} eq '' ) {
        print STDERR "❌ [Commit Refusal] Strict attribution mode requires valid AI identity.\n",
            "   Pass 'agent <A> vendor <V> model <M>' or set AAPP_AGENT_* environment variables.\n";
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

# Usage     : my $rc = record_plan(\%c, $subject)
# Purpose   : Commits the plan file alone, with the commit's AI identity on the plans commit.
# Returns   : What plans_commit returns.
sub record_plan
{
    my ( $c, $subject ) = @_;
    local $ENV{AAPP_AGENT_NAME}   = $c->{id_agent};
    local $ENV{AAPP_AGENT_VENDOR} = $c->{id_vendor};
    local $ENV{AAPP_AGENT_MODEL}  = $c->{id_model};
    return AAPP::CommitEngine::plans_commit( $subject, 'current/' . File::Basename::basename( $c->{pf} ) );
}

# Usage     : my $branch = branch_name()
# Purpose   : The checked-out branch, as the plan records it.
# Returns   : The name, or 'detached'.
sub branch_name
{
    my ( undef, $b ) = AAPP::Git::Refs::current_branch();
    return $b eq '' || $b eq 'HEAD' ? 'detached' : $b;
}

# Usage     : my $rc = adopt(\%c)
# Purpose   : Records commits made without the helper in the plan's Commits, with a warning.
# Returns   : RETURN_OK; RETURN_FAIL for an unknown or unreachable commit.
sub adopt
{
    my ($c) = @_;
    if ( !@{ $c->{shas} } ) {
        return refuse( 'Please specify at least one commit SHA to adopt.', 'Adopt Refusal' );
    }
    print STDERR "⚠️  [Adopt Warning] Adopted commits did not pass through aapp commit helper; attribution was not completed.\n";
    my $added = 0;
    my @have  = AAPP::State::plan_commits( $c->{pf} );
    foreach my $s ( @{ $c->{shas} } ) {
        if ( ( AAPP::Git::Refs::rev("$s^{commit}") )[0] != RETURN_OK ) {
            return refuse( "Unknown or invalid commit object: '$s'.", 'Adopt Refusal' );
        }
        my ( undef, $refs ) = AAPP::Git::Refs::refs_containing( $s, [ 'refs/heads', 'refs/remotes' ] );
        if ( !@{$refs} ) {
            return refuse( "Commit '$s' is not contained in any branch or ref.", 'Adopt Refusal' );
        }
        my ( undef, $short ) = AAPP::Git::Refs::short($s);
        next if grep { $_ eq $short } @have;
        push @have, $short;
        AAPP::Plan::write_plan_commits( $c->{pf}, @have );
        $added++;
    }
    if ( $added && record_plan( $c, "plan(record): adopt $added commit(s) for $c->{pid}" ) != RETURN_OK ) {
        print STDERR "❌ [Plan Commit Failure] Failed to commit plan record in .plans worktree.\n";
        return RETURN_ERROR;
    }
    observed( 'adopt', $c, '', '', 0 );
    return RETURN_OK;
}

# Usage     : my $rc = record(\%c)
# Purpose   : Replaces the plan's '* **Commits:**' with validated SHAs (or 'none') after a rewrite.
# Returns   : RETURN_OK; RETURN_FAIL when refused; RETURN_ERROR when plans_commit fails.
sub record
{
    my ($c) = @_;
    my @args = @{ $c->{shas} };
    if ( !@args ) {
        return refuse( "Specify commit SHA(s) or 'none': aapp commit record (<sha>... | none).", 'Record Refusal' );
    }
    my @short;
    if ( grep { $_ eq 'none' } @args ) {
        if ( @args > 1 ) {
            return refuse( "'none' cannot be combined with commit SHAs.", 'Record Refusal' );
        }
        AAPP::Plan::write_plan_commits( $c->{pf} );
    } else {
        my %seen;
        foreach my $s (@args) {
            if ( ( AAPP::Git::Refs::rev("$s^{commit}") )[0] != RETURN_OK ) {
                return refuse( "Unknown or invalid commit object: '$s'.", 'Record Refusal' );
            }
            my ( undef, $refs ) = AAPP::Git::Refs::refs_containing( $s, [ 'refs/heads', 'refs/remotes' ] );
            if ( !@{$refs} ) {
                return refuse( "Commit '$s' is not contained in any branch or ref.", 'Record Refusal' );
            }
            my ( undef, $sh ) = AAPP::Git::Refs::short($s);
            next if $seen{$sh}++;
            push @short, $sh;
        }
        AAPP::Plan::write_plan_commits( $c->{pf}, @short );
    }
    my $what = @short ? scalar(@short) . ' commit(s)' : 'none';
    if ( record_plan( $c, "plan(record): record $what for $c->{pid}" ) != RETURN_OK ) {
        print STDERR "❌ [Plan Commit Failure] Failed to commit plan record in .plans worktree.\n";
        return RETURN_ERROR;
    }
    observed( 'record', $c, '', '', 0 );
    return RETURN_OK;
}

# Usage     : my $rc = code_commit(\%c)
# Purpose   : A commit (or 'amend' of HEAD) of the staged change: the plan's changelog entry rides along,
#             the message is decorated, the note attached, and the plan records the commit.
# Returns   : RETURN_OK; RETURN_FAIL when refused; RETURN_ERROR when git fails.
sub code_commit
{
    my ($c) = @_;
    my $old = '';
    if ( $c->{amend} ) {
        ( undef, $old ) = AAPP::Git::Refs::short('HEAD');
        ( undef, $c->{msg} ) = AAPP::Git::History::message('HEAD') if $c->{msg} eq '';
    } else {
        if ( !( AAPP::Git::Index::has_staged() )[1] ) {
            return refuse('Nothing staged to commit.');
        }
        if ( $c->{msg} eq '' ) {
            return refuse('Commit message cannot be empty.');
        }
    }
    my ( $rc, $written ) = changelog_sync( $c->{pf}, $c->{pid} );
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $tmp = message_file( $c->{msg} );
    if ( AAPP::Attribution::attribution_decorate( $tmp, $c->{identity} ) != 0 ) {
        unlink($tmp);
        return refuse('Attribution decoration failed.');
    }
    my ( $ok, $new ) = AAPP::Git::Index::commit( read_text($tmp), { amend => $c->{amend}, show => 1, short => 1, env => { AAPP_COMMIT_HELPER => 1 } } );
    unlink($tmp);
    if ( $ok != RETURN_OK ) {
        return RETURN_ERROR;
    }
    if ( attach_note( $c, $new ) != RETURN_OK ) {
        return refuse('Note attachment failed.');
    }
    my @shas     = AAPP::State::plan_commits( $c->{pf} );
    my $replaced = 0;
    if ( $c->{amend} && $old ne '' ) {
        @shas = map { $_ eq $old ? do { $replaced = 1; $new } : $_ } @shas;
    }
    push @shas, $new if !$replaced;
    AAPP::Plan::write_plan_commits( $c->{pf}, @shas );
    if ( AAPP::Plan::stamp_modes( $c->{pf}, $new ) != RETURN_OK ) {
        print STDERR "⚠️  [Commit] Could not record the commit and changelog modes in $c->{pid}.\n";
    }
    if ( record_plan( $c, "plan(record): record $new for $c->{pid}" ) != RETURN_OK ) {
        print STDERR "\n❌ [Plan Commit Failure] Code commit $new succeeded, but plan recording failed.\n   Repair with: aapp commit adopt $new\n";
        return RETURN_ERROR;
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
    observed( $c->{amend} ? 'amend' : 'commit', $c, $new, branch_name(), $written );
    return RETURN_OK;
}

# Usage     : my $rc = attach_note(\%c, $sha)
# Purpose   : The note of a commit: the text given, or the AI identity in notes mode or with aapp.aiNotes.
# Returns   : RETURN_OK; RETURN_FAIL when the note cannot be attached.
sub attach_note
{
    my ( $c, $sha ) = @_;
    my $notes = ( AAPP::Config::get('aapp.aiNotes') // 'false' ) eq 'true';
    if ( $c->{note} eq '' && !( $c->{identity} ne '' && ( $c->{mode} eq 'notes' || $notes ) ) ) {
        return RETURN_OK;
    }
    return AAPP::Attribution::attribution_note( $sha, $c->{identity}, $c->{note} ) == 0 ? RETURN_OK : RETURN_FAIL;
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
        commit_mode       => AAPP::State::plan_commit_mode( $c->{pf} ),
        changelog_mode    => AAPP::State::changelog_mode(),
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

# Usage     : my $rc = _add_trailer_to_file($path, 'Amendment: R12')
# Purpose   : Adds a trailer to the commit message in a file, as git interpret-trailers places it.
# Returns   : RETURN_OK; RETURN_FAIL when git refuses or the file cannot be written.
sub _add_trailer_to_file
{
    my ( $path, $trailer ) = @_;
    my ( $rc, $text ) = AAPP::Git::History::add_trailers( read_text($path), [$trailer] );
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    open( my $out, '>:encoding(UTF-8)', $path ) or return RETURN_FAIL;
    print {$out} $text;
    close($out) or return RETURN_FAIL;
    return RETURN_OK;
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
#             CHANGELOG.md is the one at $root, else at the checkout's top level.
# Returns   : (RETURN_OK, 1 when written); (RETURN_FAIL) after a refusal.
sub changelog_sync
{
    my ( $pf, $pid, $root ) = @_;
    if ( AAPP::State::changelog_mode() ne 'plan' ) {
        return ( RETURN_OK, 0 );
    }
    my $cl = ( $root // AAPP::Paths::resolve()->{root} // '.' ) . '/CHANGELOG.md';
    my ( $section, $text ) = AAPP::State::plan_changelog_decl($pf);
    if ( !defined $section ) {
        print "ℹ️  [Commit] $pid declares no '**Changelog:**' entry; CHANGELOG.md is left to you (declare it with 'aapp plan commit').\n";
        return ( RETURN_OK, 0 );
    }
    if ( !-f $cl ) {
        print "ℹ️  [Commit] No CHANGELOG.md at the repository root; ${pid}'s entry was not written.\n";
        return ( RETURN_OK, 0 );
    }
    my $bullet = AAPP::Plan::changelog_bullet( $text, $pid );
    my ( undef, $max ) = AAPP::Config::get_int( 'aapp.changelogMaxLen', DEFAULT_CHANGELOG_MAX_LEN );
    $max //= DEFAULT_CHANGELOG_MAX_LEN;
    if ( length($bullet) > $max ) {
        return ( refuse( "${pid}'s changelog entry is " . length($bullet) . " characters; the limit is $max." ) );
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
    if ( changelog_put( $cl, $section, $bullet, $current, "${pid}'s entry" ) != RETURN_OK ) {
        return (RETURN_FAIL);
    }
    print $current ne ''
        ? "📜 [Commit] Updated ${pid}'s CHANGELOG.md entry to the plan's declaration.\n"
        : "📜 [Commit] Wrote ${pid}'s declared entry to CHANGELOG.md.\n";
    return ( RETURN_OK, 1 );
}

# Usage     : my $rc = changelog_put($changelog, 'Fixed', $bullet, $current_line, "P-12's entry")
# Purpose   : Writes a bullet under '## [Unreleased]' and stages CHANGELOG.md: in place of $current when
#             given, else as the first bullet of '### <section>' (made at the end of Unreleased when missing).
#             The one writer of a kit changelog line.
# Returns   : RETURN_OK; RETURN_FAIL after a refusal.
sub changelog_put
{
    my ( $cl, $section, $bullet, $current, $what ) = @_;
    my $lines = AAPP::Plan::read_lines($cl) // [];
    if ( !grep {/^## \[Unreleased\]/} @{$lines} ) {
        return refuse("CHANGELOG.md has no '## [Unreleased]' heading for $what.");
    }
    if ( @{ ( AAPP::Git::Index::changed_paths( { paths => [$cl] } ) )[1] } ) {
        return refuse('CHANGELOG.md has unstaged edits; stage or discard them first.');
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
        return refuse('Could not update CHANGELOG.md.');
    }
    if ( ( AAPP::Git::Index::stage( [$cl] ) )[0] != RETURN_OK ) {
        return refuse( 'Could not stage CHANGELOG.md: ' . AAPP::Git::last_error() );
    }
    return RETURN_OK;
}

# Usage     : my $rc = amendment(\%c)
# Purpose   : The one commit of approved request R<n> by its requester (P-130). 'with done': on the
#             requester's branch, R<n> committed, landing with its done. 'land now': made in R<n>'s
#             amendment mini plan, it lands on the parent at once, closing R<n>.
# Returns   : RETURN_OK; RETURN_FAIL when refused or failed; RETURN_ERROR when git fails.
sub amendment
{
    my ($c) = @_;
    if ( $c->{msg} eq '' ) {
        return refuse('Commit message cannot be empty.');
    }
    my $m = AAPP::MiniPlan::of_name( $c->{pf} );
    if ( defined $m && $m->{kind} eq 'amendment' ) {
        return land_now( $c, $m );
    }
    my $lf = AAPP::State::ledger_file( $c->{pf} );
    if ( defined $lf && $lf ne $c->{pf} && AAPP::Plan::refuse_uncommitted( $lf, 'Commit' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $r  = request_of( $c, $lf ) // return RETURN_FAIL;
    if ( $r->{requester} ne $c->{pid} ) {
        return refuse("R$r->{n} was requested by $r->{requester}; only its requester makes its commit.");
    }
    if ( $r->{land_now} ) {
        my $mm = AAPP::MiniPlan::amendment( AAPP::Plan::id_of($lf), $r->{n} );
        return refuse("R$r->{n} lands now: make it in $mm->{wt_rel} and commit there.");
    }
    if ( staged_only( $r, 1 ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my ( $rc, $written ) = changelog_sync( $c->{pf}, $c->{pid} );
    return RETURN_FAIL if $rc != RETURN_OK;
    my $sha = amendment_commit( $c, "R$r->{n}" ) // return RETURN_ERROR;
    my $rel = File::Spec->abs2rel( $lf, AAPP::State::plans_root() );
    if ( AAPP::Plan::request_set_state( $lf, $r->{n}, 'committed' ) != RETURN_OK || AAPP::CommitEngine::plans_commit( "plan(record): R$r->{n} committed for $c->{pid}", $rel ) != RETURN_OK ) {
        print STDERR "❌ [Plan Commit Failure] R$r->{n}'s commit $sha is made, but the request was not marked; its 'done' still finds it by the trailer.\n";
        return RETURN_ERROR;
    }
    print "🧩 [Amendment] R$r->{n} committed ($sha) on " . branch_name() . "; $c->{pid}'s 'done' records it in its plan.\n";
    observed( 'amendment', $c, $sha, branch_name(), $written, owner => $r->{requester} );
    return RETURN_OK;
}

# Usage     : my $r = request_of(\%c, $ledger_file)
# Purpose   : Request R<n> of the ledger, approved and naming a file.
# Returns   : The request (as AAPP::State::parse_request), or undef after a refusal.
sub request_of
{
    my ( $c, $lf ) = @_;
    my ($r) = defined $lf ? grep { $_->{n} == $c->{amendment} } AAPP::State::amend_requests($lf) : ();
    if ( !defined $r ) {
        refuse( ( defined $lf ? AAPP::Plan::id_of($lf) : $c->{pid} ) . " has no request R$c->{amendment}." );
        return;
    }
    if ( $r->{path} eq '' ) {
        refuse("R$r->{n} names no file; a correction of the group's text is applied with 'decision'.");
        return;
    }
    if ( $r->{state} =~ /^(?:committed|landed|closed)\b/ ) {
        refuse("R$r->{n} already has its commit ($r->{state}); a further change to `$r->{path}` is a new request.");
        return;
    }
    if ( $r->{state} !~ /^approved\b/ ) {
        refuse("R$r->{n} is not approved ($r->{state}).");
        return;
    }
    return $r;
}

# Usage     : my $rc = staged_only($r, $changelog_too)
# Purpose   : R<n>'s commit holds its file only (and CHANGELOG.md when the requester owns it).
# Returns   : RETURN_OK; RETURN_FAIL after a refusal.
sub staged_only
{
    my ( $r, $changelog_too ) = @_;
    if ( !( AAPP::Git::Index::has_staged( { paths => [ $r->{path} ] } ) )[1] ) {
        return refuse("Stage R$r->{n}'s file first: git add $r->{path}");
    }
    my ( undef, $staged ) = AAPP::Git::Index::staged_paths();
    my @extra = grep { $_ ne $r->{path} && !( $changelog_too && $_ eq 'CHANGELOG.md' ) } @{$staged};
    return @extra ? refuse("R$r->{n}'s commit holds `$r->{path}` only; also staged: @extra") : RETURN_OK;
}

# Usage     : my $sha = amendment_commit(\%c, 'R5' | 'C1')
# Purpose   : The git commit of a ledger line, a request or a correction: the message decorated, an
#             'Amendment: <record>' trailer, the note.
# Returns   : The short sha, or undef after a refusal.
sub amendment_commit
{
    my ( $c, $record ) = @_;
    if ( identity($c) != RETURN_OK ) {
        return;
    }
    my $tmp = message_file( $c->{msg} );
    if ( AAPP::Attribution::attribution_decorate( $tmp, $c->{identity} ) != 0 || _add_trailer_to_file( $tmp, "Amendment: $record" ) != RETURN_OK ) {
        unlink($tmp);
        refuse('Could not write the commit message (attribution or the Amendment trailer).');
        return;
    }
    my ( $ok, $sha ) = AAPP::Git::Index::commit( read_text($tmp), { show => 1, short => 1, env => { AAPP_COMMIT_HELPER => 1, AAPP_AMENDMENT => $record } } );
    unlink($tmp);
    if ( $ok != RETURN_OK ) {
        return;
    }
    if ( attach_note( $c, $sha ) != RETURN_OK ) {
        refuse("Note attachment failed for $sha.");
        return;
    }
    return $sha;
}

# Usage     : my $rc = land_now(\%c, $m)
# Purpose   : A ledger line made in its amendment mini plan, in one commit: R<n> ('land-now') lands on
#             the ledger plan's parent, a correction C<k> on the development branch (see correction_commit).
# Returns   : RETURN_OK; RETURN_FAIL when refused or failed; RETURN_ERROR when git fails.
sub land_now
{
    my ( $c, $m ) = @_;
    my ( $owner_key, $series, $n ) = $m->{key} =~ /^(P[0-9]+)-([RC])([0-9]+)\z/;
    if ( !defined $n || $n != $c->{amendment} ) {
        return refuse( "This is the mini plan of $m->{label}; commit it with 'amendment " . ( $n // '?' ) . "'." );
    }
    if ( $series eq 'C' ) {
        return correction_commit( $c, $m, $owner_key =~ s/^P/P-/r, $n );
    }
    my $lf = AAPP::Plan::member_file( $owner_key =~ s/^P/P-/r ) // return refuse("$m->{label}'s ledger is not in current/.");
    my $r  = request_of( $c, $lf ) // return RETURN_FAIL;
    if ( staged_only( $r, 0 ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $sha0 = amendment_commit( $c, "R$r->{n}" ) // return RETURN_ERROR;
    return land_request( $c, $m, $lf, $r, $sha0 );
}

# Usage     : my $rc = land_retry(\%c, $m)
# Purpose   : 'aapp commit amend' in an amendment mini plan whose one commit did not land (a pre-done veto,
#             a moved branch): the staged fix is folded into that commit, its message kept, and the
#             landing runs again, for a correction and for a 'land-now' request alike.
# Returns   : As land_now.
sub land_retry
{
    my ( $c, $m ) = @_;
    my ( $owner_key, $series, $n ) = $m->{key} =~ /^(P[0-9]+)-([RC])([0-9]+)\z/;
    if ( !defined $n ) {
        return refuse("$m->{label} is no amendment of a ledger line.");
    }
    my $pid = $owner_key =~ s/^P/P-/r;
    my ( $lf, $line );
    if ( $series eq 'C' ) {
        $lf = AAPP::Plan::archived_file($pid) // return refuse("$pid is no archived plan; $m->{label} has no ledger.");
        ($line) = grep { $_->{n} == $n } AAPP::State::amend_corrections($lf);
        if ( !defined $line || $line->{state} ne 'committed' ) {
            return refuse( "C$n has no commit waiting to land (" . ( defined $line ? $line->{state} : 'no such correction' ) . "); make it with 'aapp commit \"<msg>\" amendment $n'." );
        }
    } else {
        $lf = AAPP::Plan::member_file($pid) // return refuse("$m->{label}'s ledger is not in current/.");
        ($line) = grep { $_->{n} == $n } AAPP::State::amend_requests($lf);
        my $base = AAPP::Doc::Plan::base_parse( AAPP::State::plan_field( $c->{pf}, 'Base' ) // '' );
        my ( undef, $ahead ) = defined $base && $base->{sha} ne '' ? AAPP::Git::History::log_lines( { range => "$base->{sha}..HEAD", format => '%h' } ) : ( 0, [] );
        if ( !defined $line || $line->{state} !~ /^approved\b/ || !@{ $ahead // [] } ) {
            return refuse("R$n has no commit waiting to land; make it with 'aapp commit \"<msg>\" amendment $n'.");
        }
    }
    my $record = "$series$n";
    my ( undef, $staged ) = AAPP::Git::Index::staged_paths();
    my %allowed = map { $_ => 1 } ( $series eq 'C' ? ( @{ $line->{files} }, 'CHANGELOG.md' ) : ( $line->{path} ) );
    my @extra = grep { !$allowed{$_} } @{$staged};
    if (@extra) {
        return refuse("$record\'s commit holds " . join( ', ', map {"`$_`"} sort keys %allowed ) . " only; also staged: @extra");
    }
    my ( undef, $msg ) = AAPP::Git::History::message('HEAD');
    $c->{msg} = ( split( /\n/, $msg // '' ) )[0] // '';
    if ( @{$staged} ) {
        my ($ok) = AAPP::Git::Index::commit( $msg, { amend => 1, short => 1, env => { AAPP_COMMIT_HELPER => 1, AAPP_AMENDMENT => $record } } );
        return RETURN_ERROR if $ok != RETURN_OK;
    }
    my ( undef, $sha0 ) = AAPP::Git::Refs::short('HEAD');
    return $series eq 'C' ? land_correction( $c, $m, $pid, $lf, $line, $sha0 ) : land_request( $c, $m, $lf, $line, $sha0 );
}

# Usage     : my ($real, $mp) = leave_worktree($c, $m, $sha0, 'R5')
# Purpose   : The landing removes the mini plan's worktree, its .plans link with it: the command goes on
#             from the primary checkout, with the plans worktree by its own path.
# Returns   : (the plans worktree's real path, the mini plan file there), or () after a refusal.
sub leave_worktree
{
    my ( $c, $m, $sha0, $record ) = @_;
    my $plans  = AAPP::State::plans_root();
    my $real   = Cwd::abs_path($plans);
    my $mp_rel = File::Spec->abs2rel( $c->{pf}, $plans );
    if ( !defined $real || !chdir( AAPP::Paths::resolve()->{primary_root} ) ) {
        refuse("Could not leave $m->{wt_rel} for the primary checkout; $record\'s commit $sha0 stays there.");
        return;
    }
    return ( $real, "$real/$mp_rel" );
}

# Usage     : my $rc = land_request(\%c, $m, $ledger_file, $r, $sha0)
# Purpose   : R<n>'s commit, made in its mini plan, lands on the parent under the integration lock; R<n>
#             closes, its owner records it and the mini plan goes, in one plans commit; post-amend reports
#             the landing; the requester is rebased onto the parent, and the plans behind it are named.
# Returns   : As land_now.
sub land_request
{
    my ( $c, $m, $lf, $r, $sha0 ) = @_;
    my $parent = AAPP::State::plan_base_branch( $c->{pf} ) // '';
    my $lf_rel = File::Spec->abs2rel( $lf, AAPP::State::plans_root() );
    my ( $real, $mp ) = leave_worktree( $c, $m, $sha0, "R$r->{n}" );
    return RETURN_FAIL if !defined $real;
    local $AAPP::State::plans_dir = $real;
    my $plans = $real;
    $lf = "$real/$lf_rel";
    my ( $rc, $sha ) = AAPP::MiniPlan::land( $m, $mp, $parent, $c->{msg}, "R$r->{n}: $r->{summary}" );
    if ( $rc != RETURN_OK ) {
        print STDERR "   R$r->{n}'s commit $sha0 stays in $m->{wt_rel}; fix what is named, then land it with 'aapp commit amend' there.\n";
        return RETURN_FAIL;
    }
    my $of = $r->{requester} eq AAPP::Plan::id_of($lf) ? $lf : AAPP::Plan::member_file( $r->{requester} ) // AAPP::Plan::archived_file( $r->{requester} );
    my @rels = ( File::Spec->abs2rel( $lf, $plans ), $m->{file_rel} );
    push @rels, File::Spec->abs2rel( $of, $plans ) if defined $of && !AAPP::Plan::same_file( $of, $lf );
    unlink($mp);
    if (   AAPP::Plan::request_set_state( $lf, $r->{n}, "closed · landed `$sha`" ) != RETURN_OK
        || !defined $of
        || AAPP::Plan::record_in_owner( $of, $r, $sha ) != RETURN_OK
        || AAPP::CommitEngine::plans_commit( "plan(record): R$r->{n} landed on $parent", @rels ) != RETURN_OK )
    {
        print STDERR "❌ [Plan Commit Failure] R$r->{n} landed on $parent ($sha), but its records were not committed; record it by hand: R$r->{n} closed · landed `$sha`.\n";
        return RETURN_ERROR;
    }
    print "🧩 [Amendment] R$r->{n} landed on $parent ($sha); it is closed and recorded in $r->{requester}.\n";
    require AAPP::Runner::Amend;
    AAPP::Runner::Amend::report( { action => 'land', id => $r->{requester}, ledger => AAPP::Plan::id_of($lf) },
        { record => 'request', record_id => "R$r->{n}", by => $r->{requester}, reason => $r->{summary}, file => $r->{path}, branch => $parent, landed => $sha } );
    observed( 'land', $c, $sha, $parent, 0, owner => $r->{requester}, landed_on => $parent );
    rebase_after_landing( $r->{requester}, $parent );
    AAPP::Plan::freed_notice( $r->{path} );
    return RETURN_OK;
}

# Usage     : my $rc = correction_commit(\%c, $m, 'P-152', 1)
# Purpose   : Correction C<k> of an archived plan, made in its mini plan: its one commit holds the
#             correction's paths and its own CHANGELOG.md line ('- <reason>, correction C<k> (`P-<n>`)',
#             under '### Fixed'), with an 'Amendment: C<k>' trailer; then it lands (land_correction).
# Returns   : As land_now.
sub correction_commit
{
    my ( $c, $m, $pid, $k ) = @_;
    my $af = AAPP::Plan::archived_file($pid) // return refuse("$pid is no archived plan; $m->{label} has no ledger.");
    my ($cl) = grep { $_->{n} == $k } AAPP::State::amend_corrections($af);
    if ( !defined $cl ) {
        return refuse("$pid has no correction C$k.");
    }
    if ( $cl->{state} eq 'committed' ) {
        return refuse("C$k has its commit, which did not land; fold a fix in and land it with 'aapp commit amend' here.");
    }
    if ( $cl->{state} ne 'approved' ) {
        return refuse("C$k is not approved ($cl->{state}).");
    }
    my %allowed = map { $_ => 1 } ( @{ $cl->{files} }, 'CHANGELOG.md' );
    my ( undef, $staged ) = AAPP::Git::Index::staged_paths();
    my @extra = grep { !$allowed{$_} } @{$staged};
    if (@extra) {
        return refuse( "C$k\'s commit holds " . join( ', ', map {"`$_`"} @{ $cl->{files} } ) . " and CHANGELOG.md only; also staged: @extra" );
    }
    if ( !grep { $allowed{$_} && $_ ne 'CHANGELOG.md' } @{$staged} ) {
        return refuse( "Stage C$k\'s files first: git add " . join( ' ', @{ $cl->{files} } ) );
    }
    my $root   = AAPP::Paths::resolve()->{root} // '.';
    my $bullet = AAPP::Plan::correction_bullet( $cl->{reason}, $k, $pid );
    if ( !grep { $_ eq $bullet } @{ AAPP::Plan::read_lines("$root/CHANGELOG.md") // [] } ) {
        if ( changelog_put( "$root/CHANGELOG.md", 'Fixed', $bullet, '', "C$k\'s line" ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        print "📜 [Commit] Wrote C$k\'s line to CHANGELOG.md.\n";
    }
    my $sha0 = amendment_commit( $c, "C$k" ) // return RETURN_ERROR;
    return land_correction( $c, $m, $pid, $af, $cl, $sha0 );
}

# Usage     : my $rc = land_correction(\%c, $m, 'P-152', $archived_file, $correction, $sha0)
# Purpose   : C<k>'s commit lands on the development branch (its mini plan's Base) through the pre-done
#             gate, under the integration lock: the C line 'landed `<sha>`', its queue line and the mini plan
#             gone, in one plans commit; post-amend reports it. A refused landing leaves the C line
#             'committed' and the mini plan for the fix-up ('aapp commit amend').
# Returns   : As land_now.
sub land_correction
{
    my ( $c, $m, $pid, $af, $cl, $sha0 ) = @_;
    my $k      = $cl->{n};
    my $dev    = AAPP::State::plan_base_branch( $c->{pf} ) // '';
    my $af_rel = File::Spec->abs2rel( $af, AAPP::State::plans_root() );
    my ( $real, $mp ) = leave_worktree( $c, $m, $sha0, "C$k" );
    return RETURN_FAIL if !defined $real;
    local $AAPP::State::plans_dir = $real;
    $af = "$real/$af_rel";
    my $set = sub {
        my ($state) = @_;
        my $old = $cl->{line};
        my $new = AAPP::Doc::Plan::correction_render( { %{$cl}, state => $state } );
        my $ok  = 0;
        return AAPP::Plan::plan_edit( $af, sub { return $ok = $_[0]->replace_line( $old, $new ) ? 1 : 0 } ) == RETURN_OK && $ok ? RETURN_OK : RETURN_FAIL;
    };
    my ( $rc, $sha ) = AAPP::MiniPlan::land( $m, $mp, $dev, $c->{msg}, "C$k: $cl->{reason}" );
    if ( $rc != RETURN_OK ) {
        if ( $cl->{state} ne 'committed' && ( $set->('committed') != RETURN_OK || AAPP::CommitEngine::plans_commit( "plan(record): C$k committed for $pid", $af_rel ) != RETURN_OK ) ) {
            print STDERR "⚠️  [Amendment] C${k}'s line could not be marked committed.\n";
        }
        print STDERR "   C${k}'s commit $sha0 stays in $m->{wt_rel}; fix what is named, then land it with 'aapp commit amend' there.\n";
        return RETURN_FAIL;
    }
    unlink($mp);
    my @open = grep { !( $_->{plan_id} eq $pid && $_->{correction} == $k ) } AAPP::Plan::corrections();
    if (   $set->("landed `$sha`") != RETURN_OK
        || AAPP::Plan::correction_set(@open) != RETURN_OK
        || AAPP::CommitEngine::plans_commit( "plan(record): C$k landed on $dev", $af_rel, $AAPP::Plan::QUEUE_FILE, $m->{file_rel} ) != RETURN_OK )
    {
        print STDERR "❌ [Plan Commit Failure] C$k landed on $dev ($sha), but its records were not committed; record it by hand: C$k landed `$sha`.\n";
        return RETURN_ERROR;
    }
    print "🧩 [Amendment] C$k landed on $dev ($sha); it is recorded in $pid.\n";
    require AAPP::Runner::Amend;
    AAPP::Runner::Amend::report( { action => 'land', id => $pid, ledger => $pid },
        { record => 'correction', record_id => "C$k", by => $cl->{requester}, reason => $cl->{reason}, file => join( ', ', @{ $cl->{files} } ), branch => $dev, landed => $sha } );
    observed( 'land', $c, $sha, $dev, 0, owner => $pid, landed_on => $dev );
    rebase_after_landing( $cl->{requester}, $dev );
    AAPP::Plan::freed_notice( @{ $cl->{files} } );
    return RETURN_OK;
}

# Usage     : rebase_after_landing('P-12', 'feature/x')
# Purpose   : After a landing on the parent: the requester's worktree is rebased onto it (its work set
#             aside and put back); every other plan in development on that parent whose branch lacks the
#             new tip is named, with 'aapp plan rebase <id>'.
# Returns   : 1.
sub rebase_after_landing
{
    my ( $requester, $parent ) = @_;
    require AAPP::Rebase;
    my $ref = AAPP::State::branch_ref($parent);
    my @behind;
    foreach my $pf ( AAPP::Plan::current_files() ) {
        next if ( AAPP::Config::plan_status_slug($pf) // '' ) ne 'in-development' || AAPP::MiniPlan::is_mini($pf);
        next if ( AAPP::State::plan_base_branch($pf) // '' ) ne $parent;
        my $id = AAPP::Plan::id_of($pf);
        my ( $wt, $br ) = AAPP::Plan::worktree_abs($pf);
        next if !defined $wt || !defined $br || ( AAPP::Git::History::is_ancestor( $ref, $br ) )[1];
        if ( $id eq $requester && -d $wt ) {
            if ( AAPP::Rebase::rebase_onto( $wt, $ref, $id, "aapp plan rebase $id" ) == RETURN_OK ) {
                print "🔁 [Amendment] $id rebased onto $parent.\n";
                next;
            }
        }
        push @behind, $id;
    }
    print "   Rebase onto $parent: " . join( ', ', map {"aapp plan rebase $_"} @behind ) . "\n" if @behind;
    return 1;
}

1;
