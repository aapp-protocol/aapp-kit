package AAPP::Runner::Help;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Logger ();
use AAPP::Paths ();

# Usage     : AAPP::Runner::Help->run(@args)
# Purpose   : Top-level help catalog, per-verb synopsis and arguments, and version display.
# Returns   : RETURN_OK (exit 0) on success, RETURN_FAIL (exit 1) on error.
sub run
{
    my ( $class, @args ) = @_;

    # 1. Version display (-v, --version, version)
    if ( @args && ( $args[0] eq '-v' || $args[0] eq '--version' || $args[0] eq 'version' ) ) {
        my $version = $ENV{AAPP_VERSION} || '0.9.0';
        print "AAPP v$version\n";
        AAPP::Logger::log_event( 'help', 'help', { topic => $args[0], status => 'ok' } );
        return RETURN_OK;
    }

    my $verbs_tsv = _find_verbs_tsv();

    # 2. Top-level catalog (no arguments)
    if ( !@args ) {
        if ( !defined $verbs_tsv || !-f $verbs_tsv ) {
            AAPP::Logger::print_msg( 'ERROR', "lib/verbs.tsv not found; reinstall the kit ('aapp install')." );
            AAPP::Logger::log_event( 'help', 'help', { topic => '', status => 'unknown_topic' } );
            return RETURN_FAIL;
        }

        _print_catalog($verbs_tsv);
        AAPP::Logger::log_event( 'help', 'help', { topic => '', status => 'ok' } );
        return RETURN_OK;
    }

    # 3. Per-verb help
    my $verb = $args[0];
    my $full = ( $args[1] // '' ) eq 'full' ? 1 : 0;
    my ( $named, $name ) = AAPP::Runner::canonical_name($verb);
    $verb = ( split( / /, $name ) )[0] if $named == RETURN_OK;

    if ( !defined $verbs_tsv || !-f $verbs_tsv ) {
        AAPP::Logger::print_msg( 'ERROR', "lib/verbs.tsv not found; reinstall the kit ('aapp install')." );
        AAPP::Logger::log_event( 'help', 'help', { topic => $verb, status => 'unknown_topic' } );
        return RETURN_FAIL;
    }

    my $entry = _find_verb_entry( $verbs_tsv, $verb );
    if ( defined $entry ) {
        my ( undef, undef, undef, $desc, $contract ) = @{$entry};
        if ( defined $contract && $contract ne '' ) {
            my $contract_file = _find_contract_file( $verbs_tsv, $contract );
            if ( !defined $contract_file || !-f $contract_file ) {
                AAPP::Logger::print_msg( 'ERROR', "Contract for '$verb' missing: $contract" );
                AAPP::Logger::log_event( 'help', 'help', { topic => $verb, status => 'unknown_topic' } );
                return RETURN_FAIL;
            }

            if ($full) {
                _print_file($contract_file);
            } else {
                _print_verb_synopsis( $contract_file, $verb );
            }
            AAPP::Logger::log_event( 'help', 'help', { topic => $verb, status => 'ok' } );
            return RETURN_OK;
        } else {
            print "aapp $verb — $desc\n";
            AAPP::Logger::log_event( 'help', 'help', { topic => $verb, status => 'ok' } );
            return RETURN_OK;
        }
    }

    # 4. Fallback: Action plugin or skill discovery in .agents/skills/$verb
    my $repo_root  = _repo_root();
    my $skill_dir  = "$repo_root/.agents/skills/$verb";
    if ( -d $skill_dir ) {
        my $skill_md = "$skill_dir/SKILL.md";
        if ( $full && -f $skill_md ) {
            _print_file($skill_md);
            AAPP::Logger::log_event( 'help', 'help', { topic => $verb, status => 'ok' } );
            return RETURN_OK;
        }

        # Try executable candidate
        my $candidate = _resolve_plugin_entrypoint( $skill_dir, $verb );
        if ( defined $candidate && -x $candidate ) {
            my $out = `\Q$candidate\E --help 2>&1` || `\Q$candidate\E help 2>&1`;
            if ( defined $out && $out ne '' ) {
                print $out;
                print "\nFull skill documentation: aapp help $verb full\n" if -f $skill_md;
                AAPP::Logger::log_event( 'help', 'help', { topic => $verb, status => 'ok' } );
                return RETURN_OK;
            }
        }

        # Fallback to SKILL.md description
        if ( -f $skill_md ) {
            my ( $desc, $name ) = _parse_skill_metadata($skill_md);
            if ( defined $desc && $desc ne '' ) {
                print "aapp $verb — $desc\n";
            } else {
                print "aapp $verb — " . ( $name // "Action plugin $verb" ) . "\n";
            }
            print "\nFull skill documentation: aapp help $verb full\n";
            AAPP::Logger::log_event( 'help', 'help', { topic => $verb, status => 'ok' } );
            return RETURN_OK;
        }

        if ( defined $candidate && -x $candidate ) {
            print "aapp $verb — Custom action plugin ($candidate)\n";
            AAPP::Logger::log_event( 'help', 'help', { topic => $verb, status => 'ok' } );
            return RETURN_OK;
        }
    }

    # 5. Unknown verb
    AAPP::Logger::print_msg( 'ERROR', "Unknown command: '$verb'. Run 'aapp help' for the catalog." );
    AAPP::Logger::log_event( 'help', 'help', { topic => $verb, status => 'unknown_topic' } );
    return RETURN_FAIL;
}

sub _repo_root
{
    my $p = AAPP::Paths::resolve();
    return $p->{root} // '.';
}

sub _find_verbs_tsv
{
    my $root = _repo_root();
    my @candidates = (
        $ENV{AAPP_LIB} ? "$ENV{AAPP_LIB}/verbs.tsv" : (),
        ( $root ne '' ? "$root/lib/verbs.tsv" : () ),
        'lib/verbs.tsv',
        ( $ENV{XDG_DATA_HOME} ? "$ENV{XDG_DATA_HOME}/aapp-kit/lib/verbs.tsv" : () ),
        ( $ENV{HOME}          ? "$ENV{HOME}/.local/share/aapp-kit/lib/verbs.tsv" : () ),
    );

    foreach my $c (@candidates) {
        return $c if -f $c;
    }
    return;
}

sub _find_verb_entry
{
    my ( $file, $verb ) = @_;
    open my $fh, '<:encoding(UTF-8)', $file or return;
    while ( my $line = <$fh> ) {
        chomp($line);
        next if $line =~ /^#/ || $line =~ /^\s*$/;
        my @fields = split( /\t/, $line, -1 );
        if ( ( $fields[0] // '' ) eq $verb ) {
            close $fh;
            return \@fields;
        }
    }
    close $fh;
    return;
}

sub _find_contract_file
{
    my ( $verbs_tsv, $contract ) = @_;
    my $base_dir = $verbs_tsv =~ s{/[^/]+$}{}r;
    my $root     = _repo_root();
    my @candidates = (
        "$base_dir/../$contract",
        $contract,
        ( $root ne '' ? "$root/$contract" : () ),
    );
    foreach my $c (@candidates) {
        return $c if -f $c;
    }
    return;
}

sub _print_file
{
    my ($file) = @_;
    open my $fh, '<:encoding(UTF-8)', $file or return;
    while ( my $line = <$fh> ) {
        print $line;
    }
    close $fh;
    return;
}

sub _print_verb_synopsis
{
    my ( $file, $verb ) = @_;
    open my $fh, '<:encoding(UTF-8)', $file or return;
    my $synopsis = '';
    my @ingress;
    my $in_ingress = 0;

    while ( my $line = <$fh> ) {
        if ( $. == 1 ) {
            $synopsis = $line;
            $synopsis =~ s/^#\s*//;
            chomp($synopsis);
            next;
        }
        if ( $line =~ /^##\s+Ingress/ ) {
            $in_ingress = 1;
            next;
        }
        if ( $in_ingress && $line =~ /^##\s+/ ) {
            $in_ingress = 0;
            next;
        }
        if ($in_ingress) {
            push @ingress, $line if $line =~ /\S/;
        }
    }
    close $fh;

    print "aapp $synopsis\n\n";
    # Trim trailing empty lines from ingress
    while ( @ingress && $ingress[-1] =~ /^\s*$/ ) {
        pop @ingress;
    }
    foreach my $line (@ingress) {
        print $line;
    }
    print "\n\nRefusals, effects and tests: aapp help $verb full\n";
    return;
}

sub _print_catalog
{
    my ($verbs_tsv) = @_;

    print "Usage: aapp <command> [arguments...]\n\n";
    print "Run 'aapp help <command>' for command options (or 'full' for complete contract spec).\n\n";

    my %tiers = (
        daily => [],
        setup => [],
        sync  => [],
        hooks => [],
        ai    => [],
    );

    open my $fh, '<:encoding(UTF-8)', $verbs_tsv or return;
    while ( my $line = <$fh> ) {
        chomp($line);
        next if $line =~ /^#/ || $line =~ /^\s*$/;
        my ( $verb, $tier, undef, $desc ) = split( /\t/, $line, -1 );
        next unless defined $verb && defined $tier;
        if ( exists $tiers{$tier} ) {
            push @{ $tiers{$tier} }, [ $verb, $desc // '' ];
        }
    }
    close $fh;

    my @order = (
        [ daily => 'Daily Working Loop (Core)' ],
        [ setup => 'Setup & Maintenance' ],
        [ sync  => 'Team Sync & Emergency Controls' ],
        [ hooks => 'Extensibility & Automation (Hooks & Plugins)' ],
        [ ai    => 'Attribution & Metadata (AI Switchboard)' ],
    );

    foreach my $t (@order) {
        my ( $key, $title ) = @{$t};
        print "$title:\n";
        foreach my $item ( @{ $tiers{$key} } ) {
            printf "  %-14s %s\n", $item->[0], $item->[1];
        }
        print "\n";
    }

    print "Examples:\n";
    print "  aapp status                     # Quick context recovery and next recommended step\n";
    print "  aapp issue log sev2 bug \"...\"   # Record an issue with sanitized symptom\n";
    print "  aapp plan draft my-feature      # Scaffold a new blueprint in .plans/current/\n";
    print "  aapp plan freeze P-12           # Lock design and verify open questions\n";
    print "  aapp plan start P-12            # Activate execution branch and worktree\n";
    print "  aapp commit \"feat: ...\"         # Plan-bound commit with semantic attribution\n";
    return;
}

sub _resolve_plugin_entrypoint
{
    my ( $dir, $verb ) = @_;
    foreach my $name ( $verb, 'run', 'main.sh', 'main' ) {
        my $p = "$dir/$name";
        return $p if -x $p;
    }
    return;
}

sub _parse_skill_metadata
{
    my ($file) = @_;
    open my $fh, '<:encoding(UTF-8)', $file or return;
    my ( $desc, $name );
    while ( my $line = <$fh> ) {
        if ( !defined $desc && $line =~ /^description:\s*(.*)/ ) {
            $desc = $1;
            chomp($desc);
        }
        if ( !defined $name && $line =~ /^#\s*(.*)/ ) {
            $name = $1;
            chomp($name);
        }
    }
    close $fh;
    return ( $desc, $name );
}

1;
