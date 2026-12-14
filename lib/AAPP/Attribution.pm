package AAPP::Attribution;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_ERROR RETURN_FAIL DEFAULT_AI_ATTRIBUTION);
use AAPP::Paths ();
use AAPP::Config ();
use AAPP::Logger ();

# The identity keywords a command takes, given together or not at all.
our @IDENTITY_KEYWORDS = qw(agent vendor model);

# Usage     : my ($rc, $value) = identity_keywords(\%keywords)
# Purpose   : The rule of the identity keywords: 'agent', 'vendor' and 'model' come together, all three
#             or none; the one check every command taking them calls.
# Returns   : (RETURN_OK, 1 when given, 0 when not), or (RETURN_FAIL, $message).
sub identity_keywords
{
    my ($keywords) = @_;
    my $given = grep { exists $keywords->{$_} } @IDENTITY_KEYWORDS;
    if ( $given && $given != @IDENTITY_KEYWORDS ) {
        return ( RETURN_FAIL, 'agent, vendor and model come together' );
    }
    return ( RETURN_OK, $given ? 1 : 0 );
}

# Usage     : my $norm = apply_agent_aliases($identity)
# Purpose   : Normalizes AI identities through aapp.aiAlias configuration.
# Returns   : Transformed identity string, or original identity if untouched.
sub apply_agent_aliases
{
    my ($identity) = @_;
    return $identity unless defined $identity && $identity ne '';

    # Read configured AI aliases via AAPP::Config
    my @rules = AAPP::Config::get_all('aapp.aiAlias');
    return $identity unless @rules;

    foreach my $rule (@rules) {
        $rule =~ s/^\s+|\s+$//g;
        next if $rule eq '' || index( $rule, '=' ) < 0;
        my ( $from_val, $to_val ) = split( /=/, $rule, 2 );
        $from_val =~ s/^\s+|\s+$//g;
        $to_val   =~ s/^\s+|\s+$//g;
        next if $from_val eq '';

        if ( $identity eq $from_val ) {
            $identity = $to_val;
        } elsif ( $identity =~ /^\Q$from_val\E\s*\((.*)\)$/ ) {
            my $vendor = $1;
            if ( index( $to_val, '(' ) >= 0 ) {
                $identity = $to_val;
            } else {
                $identity = "$to_val ($vendor)";
            }
        }
    }
    return $identity;
}

# Usage     : my $norm = normalize_agent_identity($agent, $vendor)
# Purpose   : Canonicalizes agent name and vendor string into standard display representation.
# Returns   : Canonical identity string (e.g. 'Antigravity (Google)', 'Claude (Anthropic)').
sub normalize_agent_identity
{
    my ( $raw_agent, $raw_vendor ) = @_;
    my $agent  = defined $raw_agent  ? ( $raw_agent  =~ s/^\s+|\s+$//gr ) : '';
    my $vendor = defined $raw_vendor ? ( $raw_vendor =~ s/^\s+|\s+$//gr ) : '';

    if ( $agent =~ /antigravity/i ) {
        return 'Antigravity (Google)';
    } elsif ( $agent =~ /claude/i ) {
        return 'Claude (Anthropic)';
    } elsif ( $agent =~ /copilot/i ) {
        return 'GitHub Copilot (Microsoft)';
    } elsif ( $agent =~ /cursor/i ) {
        return 'Cursor (Anysphere)';
    } elsif ( $agent =~ /codex|chatgpt/i ) {
        return 'Codex (OpenAI)';
    } elsif ( $vendor ne '' && index( $agent, '(' ) < 0 ) {
        return "$agent ($vendor)";
    } else {
        return $agent;
    }
}

# Usage     : my $lines = resolve_ai_identity($agent, $vendor, $model, $msg_file)
# Purpose   : Resolves AI identity following parameter, environment, config, and message precedence.
# Returns   : Formatted AI trailer lines string, or empty string if unresolved.
sub resolve_ai_identity
{
    my ( $agent, $vendor, $model, $msg_file ) = @_;
    $agent  = defined $agent  ? ( $agent  =~ s/^\s+|\s+$//gr ) : '';
    $vendor = defined $vendor ? ( $vendor =~ s/^\s+|\s+$//gr ) : '';
    $model  = defined $model  ? ( $model  =~ s/^\s+|\s+$//gr ) : '';

    # 1. Parameter arguments passed directly (already in $agent, $vendor, $model)

    # 2. Environment variables
    if ( $agent eq '' ) {
        $agent = $ENV{AAPP_AGENT_NAME} // '';
        $agent =~ s/^\s+|\s+$//g;
    }
    if ( $vendor eq '' ) {
        $vendor = $ENV{AAPP_AGENT_VENDOR} // '';
        $vendor =~ s/^\s+|\s+$//g;
    }
    if ( $model eq '' ) {
        $model = $ENV{AAPP_AGENT_MODEL} // '';
        $model =~ s/^\s+|\s+$//g;
    }

    # 3. Per-worktree git config (never plain repo config)
    if ( $agent eq '' || $vendor eq '' || $model eq '' ) {
        # The three worktree keys from the one worktree-scope list (AAPP::Config merges the levels)
        require AAPP::Git::Config;
        my %wt;
        foreach my $key (qw(aapp.aiagent aapp.aivendor aapp.aimodel)) {
            my ( undef, $val ) = AAPP::Git::Config::config_get( $key, { scope => 'worktree' } );
            $wt{$key} = $val =~ s/^\s+|\s+$//gr;
        }
        $agent  = $wt{'aapp.aiagent'}  if $agent eq ''  && ( $wt{'aapp.aiagent'}  // '' ) ne '';
        $vendor = $wt{'aapp.aivendor'} if $vendor eq '' && ( $wt{'aapp.aivendor'} // '' ) ne '';
        $model  = $wt{'aapp.aimodel'}  if $model eq ''  && ( $wt{'aapp.aimodel'}  // '' ) ne '';
    }

    # 4. Vendor Co-Authored-By in commit message file
    if ( $agent eq '' && defined $msg_file && -f $msg_file ) {
        open( my $fh, '<:encoding(UTF-8)', $msg_file );
        if ($fh) {
            while ( my $line = <$fh> ) {
                if ( $line =~ /^\s*co-authored-by:\s*(.*)/i ) {
                    my $coauthor = $1;
                    $coauthor =~ s/^\s+|\s+$//g;
                    if ( $coauthor =~ /Claude|Antigravity|GPT|Copilot|Codex|Cursor|Gemini|noreply\.anthropic\.com|antigravity\@google\.com/i ) {
                        AAPP::Logger::print_msg( RETURN_WARN, '[Attribution] Converted synthetic Co-authored-by email trailer to emailless semantic attribution.', 1 );
                        my $cname = $coauthor;
                        if ( $coauthor =~ /^(.*?)\s*<([^>]+)>/ ) {
                            $cname = $1;
                        }
                        $cname =~ s/^\s+|\s+$//g;
                        $agent = $cname;
                        if ( $cname =~ /Claude/i ) {
                            $vendor = 'Anthropic';
                        } elsif ( $cname =~ /Antigravity/i ) {
                            $vendor = 'Google';
                        } elsif ( $cname =~ /Copilot/i ) {
                            $vendor = 'Microsoft';
                        } elsif ( $cname =~ /Cursor/i ) {
                            $vendor = 'Anysphere';
                        } elsif ( $cname =~ /Codex|GPT/i ) {
                            $vendor = 'OpenAI';
                        }
                        last;
                    }
                }
            }
            close($fh);
        }
    }

    # 5. Nothing resolved
    return '' if $agent eq '';

    # Parse Vendor from Agent string if passed as 'Agent (Vendor)'
    if ( $agent =~ /^(.*?)\s*\((.*)\)$/ ) {
        $agent = $1;
        $vendor = $2 if $vendor eq '';
    }

    $agent  =~ s/^\s+|\s+$//g;
    $vendor =~ s/^\s+|\s+$//g;
    $model  =~ s/^\s+|\s+$//g;

    $vendor = 'Unknown' if $vendor eq '';
    $model  = 'unknown' if $model eq '';

    return "AI-Agent: $agent\nAI-Vendor: $vendor\nAI-Model: $model\n";
}

# Usage     : my $lines = format_identity_lines($identity)
# Purpose   : Converts an identity string into canonical AI-Agent, AI-Vendor, AI-Model trailers.
# Returns   : Trailing newline-terminated trailer string, or empty string.
sub format_identity_lines
{
    my ($id) = @_;
    return '' unless defined $id && $id ne '';

    if ( index( $id, 'AI-Agent:' ) >= 0 ) {
        return $id =~ s/\s+\z//r . "\n";
    } elsif ( $id =~ /^(.*?)\s*\((.*)\)$/ ) {
        my $a = $1 =~ s/^\s+|\s+$//gr;
        my $v = $2 =~ s/^\s+|\s+$//gr;
        return "AI-Agent: $a\nAI-Vendor: $v\nAI-Model: unknown\n";
    } else {
        my $clean = $id =~ s/^\s+|\s+$//gr;
        return "AI-Agent: $clean\nAI-Vendor: Unknown\nAI-Model: unknown\n";
    }
}

# Usage     : my $mode = AAPP::Attribution::mode_setting()
# Purpose   : The attribution mode (aapp.aiAttribution), DEFAULT_AI_ATTRIBUTION when unset or empty.
# Returns   : The mode.
sub mode_setting
{
    my $mode = AAPP::Config::get('aapp.aiAttribution') // '';
    return $mode ne '' ? $mode : DEFAULT_AI_ATTRIBUTION;
}

# Usage     : my ($rc, $message) = attribution_decorate($msg_file, $identity)
# Purpose   : Decorates a commit message file with trailers according to configured attribution mode.
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, $message) when strict mode has no identity, (RETURN_ERROR,
#             $message) when the file cannot be written.
sub attribution_decorate
{
    my ( $msg_file, $identity ) = @_;
    my $mode = mode_setting();

    my ( $agent, $vendor, $model ) = ( '', '', '' );
    if ( defined $identity && $identity ne '' ) {
        if ( $identity =~ /AI-Agent:\s*(.*)/ ) {
            $agent = $1 =~ s/^\s+|\s+$//gr;
        } elsif ( $identity =~ /^(.*?)\s*\((.*)\)$/ ) {
            $agent  = $1 =~ s/^\s+|\s+$//gr;
            $vendor = $2 =~ s/^\s+|\s+$//gr;
        } else {
            $agent = $identity =~ s/^\s+|\s+$//gr;
        }
        if ( $identity =~ /AI-Vendor:\s*(.*)/ ) {
            $vendor = $1 =~ s/^\s+|\s+$//gr;
        }
        if ( $identity =~ /AI-Model:\s*(.*)/ ) {
            $model = $1 =~ s/^\s+|\s+$//gr;
        }
    }

    if ( $mode eq 'strict' ) {
        if ( !defined $identity || $identity eq '' ) {
            AAPP::Logger::log_event( 'commits', 'decorate', {
                mode           => 'strict',
                agent          => '',
                vendor         => '',
                model          => '',
                trailers_added => 0,
                status         => 'missing_identity',
            } );
            return ( RETURN_FAIL, '[Attribution] Strict attribution mode requires an AI identity.' );
        }
    } elsif ( $mode eq 'lax' ) {
        if ( !defined $identity || $identity eq '' ) {
            AAPP::Logger::log_event( 'commits', 'decorate', {
                mode           => 'lax',
                agent          => '',
                vendor         => '',
                model          => '',
                trailers_added => 0,
                status         => 'ok',
            } );
            return ( RETURN_OK, '' );
        }
    } else {
        # none or notes: leave message alone
        return ( RETURN_OK, '' );
    }

    if ( !defined $msg_file || !-f $msg_file ) {
        return ( RETURN_OK, '' );
    }

    # Do not duplicate if AI-Agent already present
    my $content = do { open( my $f, '<:encoding(UTF-8)', $msg_file ); local $/; my $c = <$f>; close($f); $c // '' };
    if ( $content =~ /^\s*AI-Agent:/m ) {
        AAPP::Logger::log_event( 'commits', 'decorate', {
            mode           => $mode,
            agent          => $agent,
            vendor         => $vendor,
            model          => $model,
            trailers_added => 0,
            status         => 'ok',
        } );
        return ( RETURN_OK, '' );
    }

    my $id_lines = format_identity_lines($identity);
    if ( $id_lines ne '' ) {
        my $fh;
        if ( !open( $fh, '>>:encoding(UTF-8)', $msg_file ) ) {
            return ( RETURN_ERROR, "[Attribution] Cannot write $msg_file: $!" );
        }
        if ( $content ne '' && $content !~ /\n\z/ ) {
            print {$fh} "\n";
        }
        print {$fh} "\n$id_lines";
        close($fh);

        AAPP::Logger::log_event( 'commits', 'decorate', {
            mode           => $mode,
            agent          => $agent,
            vendor         => $vendor,
            model          => $model,
            trailers_added => 1,
            status         => 'ok',
        } );
    }

    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $message) = attribution_note($sha, $identity, $text)
# Purpose   : Attaches git note with identity and optional text.
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, $message) for note text without an identity in notes mode,
#             (RETURN_ERROR, $message) when git cannot attach the note.
sub attribution_note
{
    my ( $sha, $identity, $text ) = @_;
    my $mode = mode_setting();

    if ( $mode eq 'notes' && ( !defined $identity || $identity eq '' ) && ( defined $text && $text ne '' ) ) {
        return ( RETURN_FAIL,
            "[Attribution] Note text provided without a resolved AI identity in 'notes' mode.\n"
                . '   Provide an identity via parameters, environment (AAPP_AGENT_*), or worktree config.' );
    }

    if ( ( !defined $identity || $identity eq '' ) && ( !defined $text || $text eq '' ) ) {
        return ( RETURN_OK, '' );
    }
    my $failed = sub { return ( RETURN_ERROR, "[Attribution] Cannot attach the note to $sha in $_[0]: " . AAPP::Git::last_error() ) };

    my $id_lines = format_identity_lines($identity);
    $id_lines =~ s/\s+\z//;

    my $note_content = '';
    if ( $id_lines ne '' && defined $text && $text ne '' ) {
        $note_content = "$id_lines\n\n$text";
    } elsif ( $id_lines ne '' ) {
        $note_content = $id_lines;
    } else {
        $note_content = $text;
    }

    if ( $note_content eq '' || !defined $sha || $sha eq '' ) {
        return ( RETURN_OK, '' );
    }

    if ( $mode eq 'notes' ) {
        # Git notes storage: append note content to refs/notes/commits for commit $sha
        require AAPP::Git::History;
        my ($rc) = AAPP::Git::History::notes_add( 'refs/notes/commits', $sha, $note_content, { append => 1 } );
        return $failed->('refs/notes/commits') if $rc != RETURN_OK;
        AAPP::Logger::log_event( 'notes', 'attach', {
            sha    => "$sha",
            ref    => 'refs/notes/commits',
            action => 'add',
            text   => $note_content,
        } );

        if ( $id_lines ne '' ) {
            # Git notes storage: append AI identity trailers to refs/notes/ai for commit $sha
            my ($ai_rc) = AAPP::Git::History::notes_add( 'refs/notes/ai', $sha, $id_lines, { append => 1 } );
            return $failed->('refs/notes/ai') if $ai_rc != RETURN_OK;
            AAPP::Logger::log_event( 'notes', 'attach', {
                sha    => "$sha",
                ref    => 'refs/notes/ai',
                action => 'add',
                text   => $id_lines,
            } );
        }
    } else {
        if ( defined $identity && $identity ne '' ) {
            # Git notes storage: append AI identity to refs/notes/ai for commit $sha
            require AAPP::Git::History;
            my ($rc) = AAPP::Git::History::notes_add( 'refs/notes/ai', $sha, $note_content, { append => 1 } );
            return $failed->('refs/notes/ai') if $rc != RETURN_OK;
            AAPP::Logger::log_event( 'notes', 'attach', {
                sha    => "$sha",
                ref    => 'refs/notes/ai',
                action => 'add',
                text   => $note_content,
            } );
        } else {
            # Git notes storage: append review note to refs/notes/commits for commit $sha
            require AAPP::Git::History;
            my ($rc) = AAPP::Git::History::notes_add( 'refs/notes/commits', $sha, $note_content, { append => 1 } );
            return $failed->('refs/notes/commits') if $rc != RETURN_OK;
            AAPP::Logger::log_event( 'notes', 'attach', {
                sha    => "$sha",
                ref    => 'refs/notes/commits',
                action => 'add',
                text   => $note_content,
            } );
        }
    }

    # A first note creates its ref: it joins notes.rewriteRef now, so an amend keeps it.
    require AAPP::Runner::Note;
    AAPP::Runner::Note::ensure_setup();
    return ( RETURN_OK, '' );
}

1;
