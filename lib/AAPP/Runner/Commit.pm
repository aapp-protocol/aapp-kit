package AAPP::Runner::Commit;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Temp     ();
use AAPP::Attribution ();
use AAPP::CommitEngine ();
use AAPP::Config      ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR DEFAULT_CHANGELOG_MAX_LEN);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::Plan   ();
use AAPP::State  ();

# The tokens that end an 'adopt' list of commits.
our %ADOPT_END = map { $_ => 1 } qw(agent vendor model note changelog);

# The tokens that take the next argument as their value.
our %VALUE_OF = ( agent => 'agent', vendor => 'vendor', model => 'model', note => 'note', changelog => 'changelog' );

# Usage     : AAPP::Runner::Commit->run("<msg>" [amend | amendment <n> | adopt <sha>…] [agent <A> vendor <V> model <M>] [note "<text>"] [changelog "<text>"])
# Purpose   : 'aapp commit': the plan-bound code commit. It commits the staged change with the
#             attribution the mode asks for, writes the plan's CHANGELOG.md entry, and records the
#             commit in the plan's '* **Commits:**' in a plans commit of the plan file alone.
# Returns   : RETURN_OK; RETURN_FAIL when refused; RETURN_ERROR when git fails.
sub run
{
    my ( $class, @args ) = @_;
    my %c = ( amend => 0, adopt => 0, msg => '', shas => [], agent => '', vendor => '', model => '', note => '', changelog => '', amendment => '' );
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
        } elsif ( exists $VALUE_OF{$t} ) {
            $c{ $VALUE_OF{$t} } = shift(@args) // '';
        } elsif ( $c{adopt} ) {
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
    if ( $c{amendment} ne '' ) {
        if ( $c{amend} || $c{adopt} || $c{changelog} ne '' ) {
            return refuse(q{'amendment' takes a message and the attribution tokens only; not 'amend', 'adopt' or 'changelog'.});
        }
        return amendment( \%c );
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
        return $text eq '' ? RETURN_OK : refuse("'changelog' is for issue fixes; $pid declares its entry in its '* **Changelog:**' line ('aapp refine').");
    }
    my ($section) = AAPP::State::plan_changelog_decl($pf);
    if ( defined $section ) {
        if ( $text ne '' && !AAPP::State::plan_commits($pf) ) {
            return AAPP::Plan::write_plan_field( $pf, 'Changelog', "Fixed: $text" ) == RETURN_OK ? RETURN_OK : RETURN_FAIL;
        }
        return $text eq '' ? RETURN_OK : refuse("$pid already has its changelog entry; reword its '* **Changelog:**' line with 'aapp refine'.");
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
    my $b = AAPP::Plan::git_out( 'rev-parse', '--abbrev-ref', 'HEAD' );
    return $b eq '' || $b eq 'HEAD' ? 'detached' : $b;
}

# Usage     : my $line = commits_value($plan_file)
# Purpose   : The plan's '* **Commits:**' value as written.
# Returns   : The text; '' when there is none or it is 'none'.
sub commits_value
{
    my ($pf) = @_;
    my $v = AAPP::State::plan_field( $pf, 'Commits' ) // '';
    return $v eq 'none' ? '' : $v;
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
    my $here  = branch_name();
    my $added = 0;
    my @have  = AAPP::State::plan_commits( $c->{pf} );
    foreach my $s ( @{ $c->{shas} } ) {
        if ( !AAPP::Plan::git_ok( 'cat-file', '-e', "$s^{commit}" ) ) {
            return refuse( "Unknown or invalid commit object: '$s'.", 'Adopt Refusal' );
        }
        my @in = split( /\n/, AAPP::Plan::git_out( 'for-each-ref', '--format=%(refname:short)', '--contains', $s, 'refs/heads', 'refs/remotes' ) );
        if ( !@in ) {
            return refuse( "Commit '$s' is not contained in any branch or ref.", 'Adopt Refusal' );
        }
        my $br    = ( grep { $_ eq $here } @in ) ? $here : $in[0];
        my $short = AAPP::Plan::git_out( 'rev-parse', '--short', $s );
        next if grep { $_ eq $short } @have;
        my $cur = commits_value( $c->{pf} );
        AAPP::Plan::write_plan_commits( $c->{pf}, ( $cur eq '' ? '' : "$cur, " ) . "`$short` ($br)" );
        @have = AAPP::State::plan_commits( $c->{pf} );
        $added++;
    }
    if ( $added && record_plan( $c, "plan(record): adopt $added commit(s) for $c->{pid}" ) != RETURN_OK ) {
        print STDERR "❌ [Plan Commit Failure] Failed to commit plan record in .plans worktree.\n";
        return RETURN_ERROR;
    }
    observed( 'adopt', $c, '', '', 0 );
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
        $old = AAPP::Plan::git_out( 'rev-parse', '--short', 'HEAD' );
        $c->{msg} = AAPP::Plan::git_out( 'log', '-1', '--format=%B' ) if $c->{msg} eq '';
    } else {
        if ( AAPP::Plan::git_ok( 'diff', '--cached', '--quiet' ) ) {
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
    if ( ( AAPP::State::plan_field( $c->{pf}, 'Kind' ) // '' ) eq 'amendments' && index( read_text($tmp), "\nPlan-ID: $c->{pid}\n" ) < 0 ) {
        if ( !AAPP::Plan::git_ok( 'interpret-trailers', '--in-place', '--trailer', "Plan-ID: $c->{pid}", $tmp ) ) {
            unlink($tmp);
            return refuse('Could not add the Plan-ID trailer.');
        }
    }
    my $ok = do {
        local $ENV{AAPP_COMMIT_HELPER} = 1;
        system( 'git', 'commit', ( $c->{amend} ? ('--amend') : () ), '-F', $tmp ) == 0;
    };
    unlink($tmp);
    if ( !$ok ) {
        return RETURN_ERROR;
    }
    my $new = AAPP::Plan::git_out( 'rev-parse', '--short', 'HEAD' );
    my $br  = branch_name();
    if ( attach_note( $c, $new ) != RETURN_OK ) {
        return refuse('Note attachment failed.');
    }
    my $cur = commits_value( $c->{pf} );
    my $line;
    if ( $c->{amend} && $old ne '' && $cur ne '' ) {
        $line = $cur =~ s/`\Q$old\E`\s*\([^)]+\)/`$new` ($br)/gr;
        $line = "$cur, `$new` ($br)" if $line eq $cur;
    } else {
        $line = ( $cur eq '' ? '' : "$cur, " ) . "`$new` ($br)";
    }
    AAPP::Plan::write_plan_commits( $c->{pf}, $line );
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
    observed( $c->{amend} ? 'amend' : 'commit', $c, $new, $br, $written );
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
        plan_sha          => AAPP::Plan::git_out( '-C', AAPP::State::plans_root(), 'rev-parse', '--short', 'HEAD' ),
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

# Usage     : my ($rc, $written) = changelog_sync($plan_file, 'P-12')
# Purpose   : In plan mode (aapp.changelogMode, default) CHANGELOG.md carries the plan's declared entry once
#             under '## [Unreleased]', staged with the commit: absent, it becomes the first bullet of its
#             section; worded differently, that one line is replaced; current, it is left alone.
# Returns   : (RETURN_OK, 1 when written); (RETURN_FAIL) after a refusal.
sub changelog_sync
{
    my ( $pf, $pid ) = @_;
    if ( AAPP::State::changelog_mode() ne 'plan' ) {
        return ( RETURN_OK, 0 );
    }
    my $cl = ( AAPP::Paths::resolve()->{root} // '.' ) . '/CHANGELOG.md';
    my ( $section, $text ) = AAPP::State::plan_changelog_decl($pf);
    if ( !defined $section ) {
        print "ℹ️  [Commit] $pid declares no '**Changelog:**' entry; CHANGELOG.md is left to you (declare it with 'aapp refine').\n";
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
    if ( !grep {/^## \[Unreleased\]/} @{$lines} ) {
        return ( refuse("CHANGELOG.md has no '## [Unreleased]' heading for ${pid}'s entry.") );
    }
    if ( !AAPP::Plan::git_ok( 'diff', '--quiet', '--', $cl ) ) {
        return ( refuse('CHANGELOG.md has unstaged edits; stage or discard them first.') );
    }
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
    my $heading = "### $section";
    my ( @out, $done );
    $in = 0;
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
        return ( refuse('Could not update CHANGELOG.md.') );
    }
    if ( !AAPP::Plan::git_ok( 'add', '--', $cl ) ) {
        return (RETURN_FAIL);
    }
    print $current ne ''
        ? "📜 [Commit] Updated ${pid}'s CHANGELOG.md entry to the plan's declaration.\n"
        : "📜 [Commit] Wrote ${pid}'s declared entry to CHANGELOG.md.\n";
    return ( RETURN_OK, 1 );
}

# Usage     : my $rc = amendment(\%c)
# Purpose   : The one commit of approved request R<n> by its requester (P-129). Until P-130 ports the
#             amendments ledger, the bash step makes it.
# Returns   : RETURN_OK; RETURN_FAIL when refused or failed.
sub amendment
{
    my ($c) = @_;
    my ( $rc, $out ) = AAPP::Plan::bash_call( 'commit', '_commit_amendment', $c->{pf}, $c->{pid}, $c->{amendment}, $c->{msg}, @{$c}{qw(agent vendor model note)} );
    print $out;
    if ( $rc == RETURN_OK ) {
        observed( 'amendment', $c, AAPP::Plan::git_out( 'rev-parse', '--short', 'HEAD' ), branch_name(), 0 );
    }
    return $rc;
}

1;
