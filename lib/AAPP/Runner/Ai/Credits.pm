package AAPP::Runner::Ai::Credits;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_ERROR);
use AAPP::JSON       ();
use AAPP::Paths      ();
use AAPP::Runner::Ai ();

our $CREDITS_START = '<!-- AAPP-AI-CREDITS:START -->';
our $CREDITS_END   = '<!-- AAPP-AI-CREDITS:END -->';

# Usage     : AAPP::Runner::Ai::Credits->run()
# Purpose   : 'aapp ai credits': writes README.md's AI Contributors block: the names already in it and
#             every AI-Agent trailer in the history, aliased, normalized, sorted and unique. Not in none
#             or notes mode.
# Returns   : The result: mode, ai_notes, credits, roster, updated; RETURN_ERROR for an unparseable block
#             (README.md unchanged); a refusal for an argument.
sub run
{
    my ( $class, @args ) = @_;
    my $refused = AAPP::Runner::Ai::no_arguments( 'ai credits', @args );
    return $refused if defined $refused;
    my $mode = AAPP::Runner::Ai::mode();
    if ( $mode eq 'none' ) {
        return said( 'AI attribution is disabled (mode: none). AI Contributors block is not generated.', [], 0 );
    }
    if ( $mode eq 'notes' ) {
        return said( "Notes mode is private-first. AI Contributors block is commit-mode only.\n   See MANUAL.md for mode-boundary rationale. No changes made.", [], 0 );
    }
    my $root   = AAPP::Paths::resolve()->{root};
    my $readme = "$root/README.md";
    if ( !-f $readme ) {
        return said( 'README.md not found at project root; skipping credits block generation.', [], 0 );
    }
    my $in;
    if ( !open( $in, '<:encoding(UTF-8)', $readme ) ) {
        return failed("Cannot read $readme: $!");
    }
    my $text = do { local $/; <$in> };
    close($in);
    my @lines  = split( /\n/, $text, -1 );
    my @starts = grep { index( $lines[$_], $CREDITS_START ) >= 0 } 0 .. $#lines;
    my @ends   = grep { index( $lines[$_], $CREDITS_END ) >= 0 } 0 .. $#lines;
    if ( @starts != @ends || @starts > 1 ) {
        return failed('Unparseable AAPP-AI-CREDITS block in README.md (mismatched or duplicate START/END tags); aborting to prevent overwrite.');
    }
    if ( @starts && $starts[0] >= $ends[0] ) {
        return failed('Unparseable AAPP-AI-CREDITS block in README.md (START tag appears after END tag); aborting to prevent overwrite.');
    }
    my @unique = roster( $root, @starts ? @lines[ $starts[0] .. $ends[0] ] : () );
    if ( !@unique ) {
        return said( 'No AI contributors found in README or commit history. Block unchanged.', [], 0 );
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
        $new     = join( "\n", @lines[ 0 .. $starts[0] - 1 ], @block, @lines[ $ends[0] + 1 .. $#lines ] );
        $message = $new eq $text ? 'AI Contributors block in README.md is up to date.' : 'Updated AI Contributors block in README.md.';
    } else {
        $new     = $text . ( $text ne '' && $text !~ /\n\z/ ? "\n" : '' ) . "\n" . join( "\n", @block ) . "\n";
        $message = 'Generated AI Contributors block in README.md.';
    }
    my $updated = $new ne $text ? 1 : 0;
    if ($updated) {
        my $out;
        if ( !open( $out, '>:encoding(UTF-8)', $readme ) ) {
            return failed("Cannot write $readme: $!");
        }
        print {$out} $new;
        close($out) or return failed("Cannot write $readme: $!");
    }
    my $answer = AAPP::Runner::Ai::write_settings( [ [ 'aapp.aiCredits', 'true' ] ], 'credits', [$message], $updated );
    credits_data( $answer->{data}, \@unique, $updated );
    return $answer;
}

# Usage     : my @names = roster($root, @block_lines)
# Purpose   : The contributors: the block's '- <name>' lines and every AI-Agent trailer of the history,
#             aliased and normalized.
# Returns   : The names, sorted and unique.
sub roster
{
    my ( $root, @block ) = @_;
    my @names = map { /^\s*-\s+(.*?)\s*$/ ? AAPP::Runner::Ai::identity( $1, '' ) : () } @block;
    require AAPP::Git::History;
    my ( undef, $log ) = AAPP::Git::History::log_lines( { all => 1, dir => $root, format => '%(trailers:key=AI-Agent,valueonly)|%(trailers:key=AI-Vendor,valueonly)' } );
    foreach my $line ( @{$log} ) {
        my ( $agent, $vendor ) = split( /\|/, $line, 2 );
        next if !defined $agent || $agent eq '';
        push @names, AAPP::Runner::Ai::identity( $agent, $vendor // '' );
    }
    my %seen;
    return grep { $_ ne '' && !$seen{$_}++ } sort @names;
}

# Usage     : return said($message, \@roster, $updated)
# Purpose   : A credits result that changes nothing.
# Returns   : The result: mode, ai_notes, credits, roster, updated.
sub said
{
    my ( $message, $roster, $updated ) = @_;
    return { rc => RETURN_OK, message => $message, data => credits_data( AAPP::Runner::Ai::settings(), $roster, $updated ) };
}

# Usage     : credits_data(\%data, \@roster, $updated)
# Purpose   : Adds roster and updated (a boolean) after the settings, keeping the key order.
# Returns   : \%data.
sub credits_data
{
    my ( $data, $roster, $updated ) = @_;
    AAPP::JSON::set_key( $data, roster  => $roster );
    AAPP::JSON::set_key( $data, updated => $updated ? $AAPP::JSON::true : $AAPP::JSON::false );
    return $data;
}

# Usage     : return failed($message)
# Purpose   : A credits failure; README.md is unchanged.
# Returns   : The result with RETURN_ERROR.
sub failed
{
    my ($message) = @_;
    return { rc => RETURN_ERROR, message => $message, data => AAPP::Runner::Ai::settings() };
}

1;
