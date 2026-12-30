package AAPP::Hooks::CommitMsg;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Spec ();
use File::Basename ();

use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_ERROR RETURN_FAIL DEFAULT_SUBJECT_MAX_LEN DEFAULT_COMMIT_LINE_MAX_LEN DEFAULT_BODY_MAX_LEN DEFAULT_MAX_BODY_LINES);
use AAPP::Paths ();
use AAPP::Config ();
use AAPP::Text ();
use AAPP::Logger ();
use AAPP::Signals ();
use AAPP::Attribution ();
use AAPP::CommitRecord ();

# Usage     : my $max = _limit('aapp.bodyMaxLen', DEFAULT_BODY_MAX_LEN)
# Purpose   : One length limit of the message; a wrong value is said as a step's warning and the default taken.
# Returns   : The limit.
sub _limit
{
    my ( $key, $default ) = @_;
    my ( $rc, $max ) = AAPP::Config::get_int( $key, $default );
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, $max, 1 );
        return $default;
    }
    return $max;
}

# Usage     : my $rc = AAPP::Hooks::CommitMsg->run($msg_file)
# Purpose   : Master entrypoint for commit-msg hook enforcing subject and body limits,
#             blank separator lines, and required semantic AI attribution trailers. When it passes,
#             the tree to be committed joins pre-commit's mark (AAPP::CommitRecord).
# Returns   : 0 on valid commit message, 1 on refusal.
sub run
{
    my ( $class_or_file, $maybe_file ) = @_;
    my $msg_file = defined $maybe_file ? $maybe_file : $class_or_file;
    AAPP::Logger::hook_start('commit-msg');
    AAPP::Signals::install();
    my $rc = _checks($msg_file);
    AAPP::CommitRecord::mark_tree() if $rc == 0;
    return $rc;
}

# Usage     : my $rc = _checks($msg_file)
# Purpose   : The checks of run, in their order; a revert's message and an empty one pass.
# Returns   : 0 on valid commit message, 1 on refusal.
sub _checks
{
    my ($msg_file) = @_;
    return 0 unless defined $msg_file && -f $msg_file && -s $msg_file;

    # Revert Exemption: standard git reverts paste prior commit details
    my $raw_content = do {
        open( my $fh, '<:encoding(UTF-8)', $msg_file ) or return 0;
        local $/;
        my $c = <$fh>;
        close($fh);
        $c // '';
    };

    if ( $raw_content =~ /^(?:>?\s*This reverts commit [0-9a-fA-F]+)/m ) {
        return 0;
    }

    # Extract non-comment lines
    my @non_comment;
    foreach my $line ( split( /\n/, $raw_content ) ) {
        next if $line =~ /^\s*#/;
        push @non_comment, $line;
    }

    # Extract first non-empty line as subject
    my $subject          = '';
    my $subject_line_idx = -1;
    for my $i ( 0 .. $#non_comment ) {
        if ( $non_comment[$i] =~ /\S/ ) {
            $subject          = $non_comment[$i];
            $subject_line_idx = $i;
            last;
        }
    }

    return 0 if $subject eq '';

    if ( $subject =~ /^(?:Revert\s+"(?:[^"\\]|\\.)+"|This\s+reverts\s+commit)/ ) {
        return 0;
    }

    # Check 1: Subject Length & Shape
    my $subject_max_len = _limit( 'aapp.subjectMaxLen', DEFAULT_SUBJECT_MAX_LEN );
    my $subject_len     = AAPP::Text::char_len($subject);

    if ( $subject_len > $subject_max_len ) {
        return AAPP::Logger::hook_refuse( "Commit subject exceeds maximum length ($subject_len > $subject_max_len chars)!",
            "Subject: $subject",
            "The Commit Conciseness Invariant requires concise, imperative subject lines (<= $subject_max_len chars).",
            'Move detailed technical analysis and explanations into the commit body.' );
    }

    # Check 1b: Blank Separator Line Invariant
    my $next_line_idx = $subject_line_idx + 1;
    if ( $next_line_idx <= $#non_comment ) {
        my $line2 = $non_comment[$next_line_idx];
        if ( $line2 =~ /\S/ ) {
            return AAPP::Logger::hook_refuse( 'Missing blank separator line between subject and body!',
                "Line 2: $line2", 'Git conventions require an empty line separating the subject from the commit body.' );
        }
    }

    # Check 1c: Body Conciseness & Unwrapped Line Ceiling
    my @body_raw;
    if ( $next_line_idx + 1 <= $#non_comment ) {
        @body_raw = @non_comment[ ( $next_line_idx + 1 ) .. $#non_comment ];
    }

    # Strip trailing trailers and trailing blank lines from bottom up
    while (@body_raw) {
        my $last = $body_raw[-1];
        if ( $last !~ /\S/ || $last =~ /^\s*[A-Za-z0-9_-]+:\s+/ ) {
            pop @body_raw;
        } else {
            last;
        }
    }

    # Strip leading blank lines
    while ( @body_raw && $body_raw[0] !~ /\S/ ) {
        shift @body_raw;
    }

    # Check 1c.1: Individual line width
    my $max_line_len = _limit( 'aapp.commitLineMaxLen', DEFAULT_COMMIT_LINE_MAX_LEN );
    foreach my $bline (@body_raw) {
        my $blen = AAPP::Text::char_len($bline);
        if ( $blen > $max_line_len ) {
            if ( $bline !~ m{https?://} ) {
                return AAPP::Logger::hook_refuse( "Commit body line exceeds maximum width ($blen > $max_line_len chars)!",
                    "Line: $bline", "Wrap commit body lines at <= $max_line_len characters to preserve git log readability.",
                    '(Lines containing URLs are automatically exempt).' );
            }
        }
    }

    # Check 1c.2: Total volume and line count
    my $max_body_len   = _limit( 'aapp.bodyMaxLen',   DEFAULT_BODY_MAX_LEN );
    my $max_body_lines = _limit( 'aapp.maxBodyLines', DEFAULT_MAX_BODY_LINES );
    my $body_line_cnt  = scalar(@body_raw);
    my $body_chars     = 0;
    foreach my $bline (@body_raw) {
        $body_chars += AAPP::Text::char_len($bline) + 1;
    }

    if ( $body_chars > $max_body_len || $body_line_cnt > $max_body_lines ) {
        return AAPP::Logger::hook_refuse( "Commit message body exceeds conciseness limit ($body_chars > $max_body_len chars / $body_line_cnt > $max_body_lines lines)!",
            'Keep commit bodies focused on *why* and *what* concisely.',
            'Detailed technical architecture belongs in canonical blueprints (.plans/current/<plan>.md).' );
    }

    # Check 2: Attribution Policy
    my $attr_mode = AAPP::Attribution::mode_setting();
    my $has_ai_trailer = 0;
    if ( $raw_content =~ /^\s*AI-(?:Agent|Vendor|Model):/m ) {
        $has_ai_trailer = 1;
    }

    my $valid_trailers = 1;
    if ( $raw_content !~ /^\s*AI-Agent:\s*\S+/m ||
         $raw_content !~ /^\s*AI-Vendor:\s*\S+/m ||
         $raw_content !~ /^\s*AI-Model:\s*\S+/m ) {
        $valid_trailers = 0;
    }

    # Check for banned emails or angle brackets in AI trailers
    my @ai_lines = grep { /^\s*AI-(?:Agent|Vendor|Model):/ } split( /\n/, $raw_content );
    foreach my $ail (@ai_lines) {
        if ( $ail =~ /[@<>]/ ) {
            $valid_trailers = 0;
            last;
        }
    }

    # Check for banned Co-authored-by trailers with synthetic AI emails
    my $banned_coauthor = '';
    foreach my $line ( split( /\n/, $raw_content ) ) {
        if ( $line =~ /^\s*co-authored-by:\s*(.*)/i ) {
            my $coauthor = $1 =~ s/^\s+|\s+$//gr;
            if ( $coauthor =~ /Claude|Antigravity|GPT|Copilot|Codex|Cursor|Gemini|noreply\.anthropic\.com|antigravity\@google\.com/i ) {
                $banned_coauthor = $coauthor;
                last;
            }
        }
    }

    if ( $banned_coauthor ne '' ) {
        return AAPP::Logger::hook_refuse( "Prohibited AI co-author trailer detected: '$banned_coauthor'",
            'Synthetic email addresses in Co-authored-by: trailers link commits to unvetted', 'or third-party GitHub accounts.',
            'Use email-free semantic trailers:', '   AI-Agent: <Agent Name>', '   AI-Vendor: <Vendor Name>', '   AI-Model: <Model ID>',
            'Or switch attribution mode via:', '   aapp ai lax      (validates trailers when present, human commits pass)',
            '   aapp ai strict   (requires trailers on every commit)', '   aapp ai notes    (enable local git notes)',
            '   aapp ai none     (disable AI attribution)' );
    }

    if ( $attr_mode eq 'lax' ) {
        if ( $has_ai_trailer && !$valid_trailers ) {
            return AAPP::Logger::hook_refuse( "Malformed or incomplete AI attribution trailers in 'lax' mode!",
                'Trailers present must include all three emailless fields:', '   AI-Agent: <Agent Name>', '   AI-Vendor: <Vendor Name>',
                '   AI-Model: <Model ID>' );
        }
    } elsif ( $attr_mode eq 'strict' ) {
        if ( !$valid_trailers ) {
            return AAPP::Logger::hook_refuse( "Missing or malformed AI attribution trailers in 'strict' mode!",
                "Repository attribution mode is set to 'strict' (aapp.aiAttribution=strict).", 'Every commit must carry valid emailless trailers:',
                '   AI-Agent: <Agent Name>', '   AI-Vendor: <Vendor Name>', '   AI-Model: <Model ID>',
                'You can set environment variables for automated tooling:', '   AAPP_AGENT_NAME, AAPP_AGENT_VENDOR, AAPP_AGENT_MODEL',
                'If this is a purely human commit, switch mode:', '   aapp ai lax' );
        }
    } elsif ( $attr_mode eq 'commit' ) {
        return AAPP::Logger::hook_refuse( "'aapp.aiAttribution=commit' is retired!",
            "Repository attribution mode 'commit' has been replaced by 'lax' and 'strict'.",
            'Run one of the following commands to update your configuration:',
            '   aapp ai lax     (accepts human commits, validates AI trailers when present)',
            '   aapp ai strict  (enforces valid AI trailers on every commit)' );
    } elsif ( $attr_mode eq 'notes' ) {
        if ($has_ai_trailer) {
            return AAPP::Logger::hook_refuse( "AI attribution trailer detected in 'notes' mode!",
                "Repository attribution mode is set to 'notes' (aapp.aiAttribution=notes).", "Commit messages in 'notes' mode must remain human-only.",
                'Remove AI trailers from the commit message and stage notes via:', "   aapp note stage …; see 'aapp help note'",
                'To include public AI trailers alongside notes, switch mode:', '   aapp ai lax     (optional trailers + notes)',
                '   aapp ai strict  (mandatory trailers + notes)' );
        }
    } elsif ( $attr_mode eq 'none' ) {
        if ($has_ai_trailer) {
            return AAPP::Logger::hook_refuse( "AI attribution trailer detected in 'none' attribution mode!",
                "Repository attribution mode is set to 'none' (aapp.aiAttribution=none).", 'Remove the AI trailer, or enable attribution mode:',
                '   aapp ai lax' );
        }
    } else {
        return AAPP::Logger::hook_refuse( "Unknown attribution mode '$attr_mode'!", 'Valid modes: none, lax, strict, notes.',
            'Run one of:', '   aapp ai lax', '   aapp ai strict', '   aapp ai notes', '   aapp ai none' );
    }

    # Message-Hash Sync (G1)
    my $git_dir = AAPP::Paths::resolve()->{git_dir};
    if ( defined $git_dir && -d $git_dir ) {
        require AAPP::Runner::Note;
        my $raw = '';
        if ( open( my $fh, '<:raw', $msg_file ) ) {
            $raw = do { local $/; <$fh> } // '';
            close($fh);
        }
        my $final_hash = AAPP::Runner::Note::strip_hash_bytes($raw);
        if ( $final_hash ne '' && !-f "$git_dir/aapp_pending_note.$final_hash" ) {
            my @pending = glob("$git_dir/aapp_pending_note.*");
            if ( scalar(@pending) == 1 ) {
                rename( $pending[0], "$git_dir/aapp_pending_note.$final_hash" );
            }
        }
    }

    return 0;
}

1;
