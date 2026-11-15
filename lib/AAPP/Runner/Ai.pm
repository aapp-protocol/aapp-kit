package AAPP::Runner::Ai;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Attribution ();
use AAPP::Config      ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR DEFAULT_SUBJECT_MAX_LEN);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();

# The words of 'aapp ai'; with none, status.
our %ACTIONS = ( status => \&status, lax => \&lax, strict => \&strict, notes => \&notes, none => \&none, credits => \&credits, help => \&help );

our $CREDITS_START = '<!-- AAPP-AI-CREDITS:START -->';
our $CREDITS_END   = '<!-- AAPP-AI-CREDITS:END -->';

# The trailer lines every mode message shows.
our @TRAILERS = ( '     AI-Agent: <Agent Name>', '     AI-Vendor: <Vendor Name>', '     AI-Model: <Model ID>' );

# Usage     : AAPP::Runner::Ai->run([status | none | lax | strict | notes [on | off] | credits | help])
# Purpose   : 'aapp ai': shows or sets the AI attribution mode, the AI notes switch and the README
#             credits block.
# Returns   : RETURN_OK; RETURN_FAIL for an unknown word; RETURN_ERROR for an unparseable credits block.
sub run
{
    my ( $class, $action, @args ) = @_;
    $action //= 'status';
    $action = 'help' if $action eq '-h' || $action eq '--help';
    my $code = $ACTIONS{$action};
    if ( !defined $code ) {
        print STDERR "❌ Unknown AI mode or command: '$action'. Valid: status, none, lax, strict, notes, credits.\n";
        return RETURN_FAIL;
    }
    return $code->(@args);
}

# Usage     : say_lines(@lines)
# Purpose   : Prints lines on stdout.
# Returns   : 1
sub say_lines { print map {"$_\n"} @_; return 1; }

# Usage     : my $value = setting('aapp.aiNotes', 'false')
# Purpose   : A setting as the layered config resolves it, its default when unset.
# Returns   : The value.
sub setting { my ( $key, $default ) = @_; return AAPP::Config::get($key) // $default; }

# Usage     : my $rc = write_setting('aapp.aiNotes', 'true')
# Purpose   : Writes a repository setting.
# Returns   : RETURN_OK, or RETURN_ERROR after an [ ERROR ] line.
sub write_setting
{
    my ( $key, $value ) = @_;
    if ( AAPP::Config::set( $key, $value ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "Cannot write $key." );
        return RETURN_ERROR;
    }
    return RETURN_OK;
}

# Usage     : my $rc = changed($event, $credits_updated)
# Purpose   : The ai event and its post-ai-mode hook, with the settings as they now are.
# Returns   : RETURN_OK.
sub changed
{
    my ( $event, $credits ) = @_;
    my %data = ( mode => setting( 'aapp.aiAttribution', 'none' ), ai_notes => setting( 'aapp.aiNotes', 'false' ), credits_updated => $credits ? 1 : 0 );
    AAPP::Logger::log_event( 'ai', $event, \%data );
    require AAPP::Plan;
    my $json = AAPP::Plan::hook_data( command => '"ai"', event => AAPP::JSON::json_str($event), mode => AAPP::JSON::json_str( $data{mode} ),
        ai_notes => AAPP::JSON::json_str( $data{ai_notes} ), credits_updated => $data{credits_updated} );
    if ( AAPP::Plan::hook( 'post-ai-mode', $json ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'WARN', '[AI] A post-ai-mode hook failed; the setting stands.' );
    }
    return RETURN_OK;
}

# Usage     : status()
# Purpose   : The attribution mode, the notes and credits switches, and the pending note buffers.
# Returns   : RETURN_OK.
sub status
{
    my $mode = setting( 'aapp.aiAttribution', 'none' );
    my %policy = (
        lax    => 'Public semantic trailers when present (human-friendly default)',
        strict => 'Strict public emailless trailers required on every commit',
        notes  => 'Local-first / private (human-only commit messages)',
    );
    my ( $rc, $max ) = AAPP::Config::get_int( 'aapp.subjectMaxLen', DEFAULT_SUBJECT_MAX_LEN );
    $max //= DEFAULT_SUBJECT_MAX_LEN;
    say_lines(
        '🤖 AAPP AI Attribution Policy Status',
        '============================================================',
        "  Commit Trailers   : $mode (aapp.aiAttribution)",
        '  Trailers Policy   : ' . ( $policy{$mode} // 'Disabled (pure human authoring)' ),
        '  AI Git Notes      : ' . setting( 'aapp.aiNotes', 'false' ) . ' (aapp.aiNotes)',
        "  Max Subject Length: $max chars (aapp.subjectMaxLen)",
        '  Credits Footer    : ' . setting( 'aapp.aiCredits', 'false' ) . ' (aapp.aiCredits)',
        ''
    );
    my $dir = AAPP::Paths::resolve()->{git_dir};
    if ( defined $dir && -d $dir ) {
        my @notes = sort glob("$dir/aapp_pending_note.*");
        say_lines( '📝 Pending Note Buffers (' . scalar(@notes) . '):' );
        say_lines('  (no pending note buffers)') if !@notes;
        foreach my $pn (@notes) {
            my $sha   = File::Basename::basename($pn) =~ s/^aapp_pending_note\.//r;
            my $mtime = ( stat($pn) )[9];
            my $age   = defined $mtime && $mtime > 0 ? int( ( time() - $mtime ) / 60 ) . 'm ago' : 'unknown';
            say_lines("  • Hash: $sha ($age)");
        }
    }
    AAPP::Logger::log_event( 'ai', 'status', { mode => $mode, ai_notes => setting( 'aapp.aiNotes', 'false' ), credits_updated => 0 } );
    return RETURN_OK;
}

# Usage     : lax()
# Purpose   : Sets lax attribution: trailers are checked when present.
# Returns   : RETURN_OK, or RETURN_ERROR when the setting cannot be written.
sub lax
{
    return RETURN_ERROR if write_setting( 'aapp.aiAttribution', 'lax' ) != RETURN_OK;
    say_lines( "✅ Switched AI attribution to 'lax' mode.", '   Commits with AI trailers will be validated; human commits pass freely.',
        '   Semantic emailless trailers:', @TRAILERS, '   Synthetic email addresses in Co-authored-by: are prohibited.' );
    return changed('mode');
}

# Usage     : strict()
# Purpose   : Sets strict attribution: every commit needs the trailers.
# Returns   : RETURN_OK, or RETURN_ERROR when the setting cannot be written.
sub strict
{
    return RETURN_ERROR if write_setting( 'aapp.aiAttribution', 'strict' ) != RETURN_OK;
    say_lines( "✅ Switched AI attribution to 'strict' mode.", '   Every commit will require valid semantic emailless trailers:',
        @TRAILERS, '   Synthetic email addresses in Co-authored-by: are prohibited.' );
    return changed('mode');
}

# Usage     : notes([on | off])
# Purpose   : 'notes' alone switches to notes mode; 'on' / 'off' toggle the AI notes beside any mode.
# Returns   : RETURN_OK, or RETURN_ERROR when a setting cannot be written.
sub notes
{
    my ($sub) = @_;
    $sub //= '';
    if ( $sub eq 'on' ) {
        return RETURN_ERROR if write_setting( 'aapp.aiNotes', 'true' ) != RETURN_OK;
        say_lines( '✅ AI Git Notes enabled (aapp.aiNotes=true).', '   AI commits will record audit traces to refs/notes/ai in parallel with commit attribution.' );
    } elsif ( $sub eq 'off' ) {
        return RETURN_ERROR if write_setting( 'aapp.aiNotes', 'false' ) != RETURN_OK;
        say_lines( '✅ AI Git Notes disabled (aapp.aiNotes=false).', "   Notes will only be attached when explicitly requested via 'aapp commit ... note \"<text>\"'." );
    } else {
        return RETURN_ERROR if write_setting( 'aapp.aiAttribution', 'notes' ) != RETURN_OK || write_setting( 'aapp.aiNotes', 'true' ) != RETURN_OK;
        say_lines(
            "✅ Switched AI attribution to 'notes' mode.",
            '   Commit messages will remain pristine and human-only (private-first).',
            '   Attribution metadata will be attached via Git Notes (refs/notes/ai).',
            '   👉 To enable commit trailers alongside notes, run: aapp ai lax OR aapp ai strict'
        );
    }
    return changed('notes');
}

# Usage     : none()
# Purpose   : Turns AI attribution and the credits footer off.
# Returns   : RETURN_OK, or RETURN_ERROR when a setting cannot be written.
sub none
{
    return RETURN_ERROR if write_setting( 'aapp.aiAttribution', 'none' ) != RETURN_OK || write_setting( 'aapp.aiCredits', 'false' ) != RETURN_OK;
    say_lines( '✅ AI attribution disabled (mode: none).', '   Pure human commit authoring; no AI trailers or git notes required.' );
    return changed('mode');
}

# Usage     : credits()
# Purpose   : Writes README.md's AI Contributors block: the names already in it and every AI-Agent
#             trailer in the history, aliased, normalized, sorted and unique. Not in none or notes mode.
# Returns   : RETURN_OK; RETURN_ERROR for an unparseable block (README.md unchanged).
sub credits
{
    my $mode = setting( 'aapp.aiAttribution', 'none' );
    if ( $mode eq 'none' ) {
        say_lines('ℹ️  AI attribution is disabled (mode: none). AI Contributors block is not generated.');
        return RETURN_OK;
    }
    if ( $mode eq 'notes' ) {
        say_lines( 'ℹ️  Notes mode is private-first. AI Contributors block is commit-mode only.', '   See MANUAL.md for mode-boundary rationale. No changes made.' );
        return RETURN_OK;
    }
    my $root   = AAPP::Paths::resolve()->{root};
    my $readme = "$root/README.md";
    if ( !-f $readme ) {
        print STDERR "⚠️  [Notice] README.md not found at project root; skipping credits block generation.\n";
        return RETURN_OK;
    }
    open( my $in, '<:encoding(UTF-8)', $readme ) or return RETURN_ERROR;
    my $text = do { local $/; <$in> };
    close($in);
    my @lines  = split( /\n/, $text, -1 );
    my @starts = grep { index( $lines[$_], $CREDITS_START ) >= 0 } 0 .. $#lines;
    my @ends   = grep { index( $lines[$_], $CREDITS_END ) >= 0 } 0 .. $#lines;
    if ( @starts != @ends || @starts > 1 ) {
        print STDERR "❌ [Error] Unparseable AAPP-AI-CREDITS block in README.md (mismatched or duplicate START/END tags); aborting to prevent overwrite.\n";
        return RETURN_ERROR;
    }
    if ( @starts && $starts[0] >= $ends[0] ) {
        print STDERR "❌ [Error] Unparseable AAPP-AI-CREDITS block in README.md (START tag appears after END tag); aborting to prevent overwrite.\n";
        return RETURN_ERROR;
    }
    my @names;
    if (@starts) {
        foreach my $line ( @lines[ $starts[0] .. $ends[0] ] ) {
            next if $line !~ /^\s*-\s+(.*?)\s*$/;
            push @names, identity( $1, '' );
        }
    }
    require AAPP::Git::History;
    my ( undef, $log ) = AAPP::Git::History::log_lines( { all => 1, dir => $root, format => '%(trailers:key=AI-Agent,valueonly)|%(trailers:key=AI-Vendor,valueonly)' } );
    foreach my $line ( @{$log} ) {
        my ( $agent, $vendor ) = split( /\|/, $line, 2 );
        next if !defined $agent || $agent eq '';
        push @names, identity( $agent, $vendor // '' );
    }
    my %seen;
    my @unique = grep { $_ ne '' && !$seen{$_}++ } sort @names;
    if ( !@unique ) {
        say_lines('ℹ️  No AI contributors found in README or commit history. Block unchanged.');
        return RETURN_OK;
    }
    my @block = (
        $CREDITS_START, '## AI Contributors', '',
        'The following AI coding agents contributed to this codebase — planning, code, and review.',
        'Listed alphabetically; the ordering carries no meaning, and no division of work is implied.',
        '', ( map {"- $_"} @unique ), '',
        'Authorship of, and responsibility for, this code rest with its human contributors.', $CREDITS_END
    );
    my ( $new, $message );
    if (@starts) {
        my @out = ( @lines[ 0 .. $starts[0] - 1 ], @block, @lines[ $ends[0] + 1 .. $#lines ] );
        $new     = join( "\n", @out );
        $message = $new eq $text ? '✅ AI Contributors block in README.md is up to date.' : '✅ Updated AI Contributors block in README.md.';
    } else {
        $new     = $text . ( $text ne '' && $text !~ /\n\z/ ? "\n" : '' ) . "\n" . join( "\n", @block ) . "\n";
        $message = '✅ Generated AI Contributors block in README.md.';
    }
    my $updated = $new ne $text ? 1 : 0;
    if ($updated) {
        open( my $out, '>:encoding(UTF-8)', $readme ) or return RETURN_ERROR;
        print {$out} $new;
        close($out) or return RETURN_ERROR;
    }
    say_lines($message);
    return RETURN_ERROR if write_setting( 'aapp.aiCredits', 'true' ) != RETURN_OK;
    return changed( 'credits', $updated );
}

# Usage     : my $name = identity('Claude Code', 'Anthropic')
# Purpose   : A contributor's display name: the aliases applied, then normalized.
# Returns   : The name.
sub identity
{
    my ( $agent, $vendor ) = @_;
    return AAPP::Attribution::normalize_agent_identity( AAPP::Attribution::apply_agent_aliases($agent), $vendor );
}

# Usage     : help()
# Purpose   : Prints the words of 'aapp ai'.
# Returns   : RETURN_OK.
sub help
{
    say_lines(
        'Usage: aapp ai [status | none | lax | strict | notes [on|off] | credits]',
        '',
        'AI Attribution Policy Commands:',
        '  status        Display current attribution mode, config, and pending notes',
        '  none          Disable AI attribution (pure human authoring)',
        '  lax           Switch to lax attribution (validates trailers when present; human commits pass)',
        '  strict        Switch to strict attribution (requires valid trailers on every commit)',
        '  notes [on|off] Switch to private notes mode, or toggle parallel AI Git Notes',
        '  credits       Generate or update AI Contributors block in README.md'
    );
    return RETURN_OK;
}

1;
