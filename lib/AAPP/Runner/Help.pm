package AAPP::Runner::Help;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL DEFAULT_OUTPUT_WIDTH);
use AAPP::JSON ();
use AAPP::Logger ();
use AAPP::Output ();
use AAPP::Paths ();
use AAPP::Plan ();
use AAPP::Runner ();
use AAPP::Text ();
use AAPP::Util ();

# 'help [ <verb> [ full ] ]'
our %SPEC = (
    verb    => 'help',
    targets => [ { name => 'verb', count => 'optional', check => \&verb_check } ],
    tokens  => ['full'],
    texts   => 0,
);

# The notation legend the catalog starts with; CHEATSHEET.md carries the same line.
our $LEGEND = '**Reading a form:** `aapp <noun> <action> <target> [ <keyword> <value> ]... [ <token> ]... "<text>" [ json ] [ quiet ]`'
    . ' · no brackets = required · `[ … ]` = optional · `( a | b )` = one of · `[ x [ x ]... ]` = zero or more'
    . ' · `x [ x ]...` = one or more'
    . ' ([How to read a command line](docs/reference/02-cli-commands-and-verbs.md#how-to-read-a-command-line)).';

# The catalog's tiers, in the order it prints them.
our @TIERS = (
    [ daily => 'Daily Working Loop (Core)' ],
    [ setup => 'Setup & Maintenance' ],
    [ sync  => 'Team Sync & Emergency Controls' ],
    [ hooks => 'Extensibility & Automation (Hooks & Plugins)' ],
    [ ai    => 'Attribution & Metadata (AI Switchboard)' ],
);

# Usage     : AAPP::Runner::Help->run([ $verb [, 'full'] ])
# Purpose   : The catalog of verbs, or one verb's help: its forms and its arguments, the whole contract
#             with 'full'.
# Returns   : The result: legend and tiers for the catalog; verb, synopsis, forms, full and text for a
#             verb; a refusal for an unknown verb or a missing catalog or contract.
sub run
{
    my ( $class, @args ) = @_;
    my $verbs_tsv = _find_verbs_tsv();
    if ( !defined $verbs_tsv ) {
        AAPP::Logger::log_event( 'help', 'help', { topic => $args[0] // '', status => 'unknown_topic' } );
        return AAPP::Runner::refusal("lib/verbs.tsv not found; reinstall the kit ('aapp install')");
    }
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::log_event( 'help', 'help', { topic => $args[0] // '', status => 'unknown_topic' } );
        if ( $parsed =~ /^<verb> '(.*)' is not accepted/ ) {
            $parsed = "Unknown command '$1'; see 'aapp help'";
        }
        return AAPP::Runner::refusal($parsed);
    }
    my $verb = $parsed->{targets}[0];
    my $full = $parsed->{tokens}{full} ? 1 : 0;
    if ( !defined $verb ) {
        if ($full) {
            return AAPP::Runner::refusal("'full' comes after a <verb>; see 'aapp help help'");
        }
        my $data = catalog_data($verbs_tsv);
        AAPP::Logger::log_event( 'help', 'help', { topic => '', status => 'ok' } );
        return { rc => RETURN_OK, message => '', data => $data, view => [ $AAPP::Runner::global_json ? () : catalog_view($data) ] };
    }
    my ( $v_rc, $data ) = verb_data( $verbs_tsv, $verb, $full );
    if ( $v_rc != RETURN_OK ) {
        AAPP::Logger::log_event( 'help', 'help', { topic => $verb, status => 'unknown_topic' } );
        return AAPP::Runner::refusal($data);
    }
    AAPP::Logger::log_event( 'help', 'help', { topic => $verb, status => 'ok' } );
    return { rc => RETURN_OK, message => '', data => $data, view => [ $AAPP::Runner::global_json ? () : verb_view($data) ] };
}

# Usage     : my ($ok, $verb) = verb_check('pl')
# Purpose   : The target check of <verb>: a row of the verb catalog, found by the word or its alias.
# Returns   : (1, the catalog's verb) or (0).
sub verb_check
{
    my ($given) = @_;
    my $verbs_tsv = _find_verbs_tsv();
    if ( !defined $verbs_tsv ) {
        return (0);
    }
    my $verb = $given;
    my ( $named, $name ) = AAPP::Runner::canonical_name($given);
    if ( $named == RETURN_OK ) {
        $verb = ( split( / /, $name ) )[0];
    }
    return defined _find_verb_entry( $verbs_tsv, $verb ) ? ( 1, $verb ) : (0);
}

# Usage     : my $data = catalog_data($verbs_tsv)
# Purpose   : The catalog as the result gives it: the legend as plain text and each tier's verbs.
# Returns   : An ordered hash: legend, tiers [ { tier, title, verbs [ { verb, description } ] } ].
sub catalog_data
{
    my ($verbs_tsv) = @_;
    my %by_tier = map { ( $_->[0] => [] ) } @TIERS;
    foreach my $row ( _catalog_rows($verbs_tsv) ) {
        my ( $verb, $tier, undef, $desc ) = @{$row};
        if ( defined $tier && exists $by_tier{$tier} ) {
            my %item;
            AAPP::JSON::set_key( \%item, 'verb',        $verb );
            AAPP::JSON::set_key( \%item, 'description', $desc // '' );
            push @{ $by_tier{$tier} }, \%item;
        }
    }
    my @tiers;
    foreach my $t (@TIERS) {
        my %tier;
        AAPP::JSON::set_key( \%tier, 'tier',  $t->[0] );
        AAPP::JSON::set_key( \%tier, 'title', $t->[1] );
        AAPP::JSON::set_key( \%tier, 'verbs', $by_tier{ $t->[0] } );
        push @tiers, \%tier;
    }
    my %data;
    AAPP::JSON::set_key( \%data, 'legend', plain($LEGEND) );
    AAPP::JSON::set_key( \%data, 'tiers',  \@tiers );
    return \%data;
}

# Usage     : my $width = help_width()
# Purpose   : The width help text wraps to; a wrong aapp.statusOutputWidth is said as a step's warning
#             and the default taken, so help is always shown.
# Returns   : The width.
sub help_width
{
    my ( $rc, $width ) = AAPP::Output::out_width();
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "$width Using " . DEFAULT_OUTPUT_WIDTH . '.', 1 );
        return DEFAULT_OUTPUT_WIDTH;
    }
    return $width;
}

# Usage     : my @lines = catalog_view($data)
# Purpose   : The catalog as text: the usage line, the legend, each tier's verbs, wrapped to the
#             output width with a description under its first word, then the examples as they are.
# Returns   : The view's lines.
sub catalog_view
{
    my ($data) = @_;
    my $width = help_width();
    my @lines = ( 'Usage: aapp <command> [arguments...]', '' );
    push @lines, AAPP::Text::out_wrap( $data->{legend}, 0, 0, $width );
    push @lines, '', AAPP::Text::out_wrap( "Run 'aapp help <command>' for command options (or 'full' for complete contract spec).", 0, 0, $width ), '';
    foreach my $tier ( @{ $data->{tiers} } ) {
        push @lines, "$tier->{title}:";
        push @lines, map { AAPP::Text::out_wrap( sprintf( '%-14s %s', $_->{verb}, $_->{description} ), 2, 17, $width ) } @{ $tier->{verbs} };
        push @lines, '';
    }
    push @lines, 'Examples:',
        '  aapp status                     # Quick context recovery and next recommended step',
        '  aapp issue log High CORE "..."  # Record an issue: severity, type, then the symptom',
        '  aapp plan draft my-feature      # Scaffold a new blueprint in .plans/current/',
        '  aapp plan freeze P-12           # Lock design and verify open questions',
        '  aapp plan start P-12            # Activate execution branch and worktree',
        '  aapp commit "feat: ..."         # Plan-bound commit with semantic attribution';
    return @lines;
}

# Usage     : my ($rc, $data_or_message) = verb_data($verbs_tsv, 'issue', $full)
# Purpose   : One verb's help as the result gives it: the contract's first line, each form of it, and
#             its Ingress (the whole contract with $full) as plain lines, unwrapped.
# Returns   : (RETURN_OK, ordered hash: verb, kit_version for 'version', synopsis, forms, full, text), or (RETURN_FAIL, $message)
#             for a missing contract.
sub verb_data
{
    my ( $verbs_tsv, $verb, $full ) = @_;
    my ( undef, undef, undef, $desc, $contract ) = @{ _find_verb_entry( $verbs_tsv, $verb ) };
    my %data;
    AAPP::JSON::set_key( \%data, 'verb', $verb );
    if ( $verb eq 'version' ) {
        require AAPP::Runner::Version;
        AAPP::JSON::set_key( \%data, 'kit_version', AAPP::Runner::Version::version() );
    }
    if ( !defined $contract || $contract eq '' ) {
        AAPP::JSON::set_key( \%data, 'synopsis', "aapp $verb — " . ( $desc // '' ) );
        AAPP::JSON::set_key( \%data, 'forms',    [] );
        AAPP::JSON::set_key( \%data, 'full',     $full ? $AAPP::JSON::true : $AAPP::JSON::false );
        AAPP::JSON::set_key( \%data, 'text',     '' );
        return ( RETURN_OK, \%data );
    }
    my $file = _find_contract_file( $verbs_tsv, $contract );
    if ( !defined $file ) {
        return ( RETURN_FAIL, "Contract for '$verb' missing: $contract; reinstall the kit ('aapp install')" );
    }
    my @lines = @{ AAPP::Plan::read_lines($file) // [] };
    my $first = shift(@lines) // '';
    $first =~ s/^#\s*//;
    my @body;
    my $section = '';
    foreach my $line (@lines) {
        my ( $level, $name ) = AAPP::Text::heading_name($line);
        if ( defined $level && $level == 2 ) {
            $section = $name;
        }
        if ( $full || ( $section eq 'Ingress' && !defined $level ) ) {
            push @body, plain($line);
        }
    }
    while ( @body && $body[0] !~ /\S/ ) {
        shift(@body);
    }
    while ( @body && $body[-1] !~ /\S/ ) {
        pop(@body);
    }
    AAPP::JSON::set_key( \%data, 'synopsis', "aapp $first" );
    AAPP::JSON::set_key( \%data, 'forms',    [ forms_of( $verb, $first ) ] );
    AAPP::JSON::set_key( \%data, 'full',     $full ? $AAPP::JSON::true : $AAPP::JSON::false );
    AAPP::JSON::set_key( \%data, 'text',     join( "\n", @body ) );
    return ( RETURN_OK, \%data );
}

# Usage     : my @forms = forms_of('issue', 'issue log <sev> … | hotfix "<text>" …')
# Purpose   : The forms of a contract's first line: split at each '|' outside brackets and parentheses,
#             each named with 'aapp' and the verb.
# Returns   : The forms, plain ('aapp issue log <sev> …'); one form for a line without a top-level '|'.
sub forms_of
{
    my ( $verb, $first ) = @_;
    my ( $depth, $piece, @pieces ) = ( 0, '' );
    foreach my $char ( split( //, plain($first) ) ) {
        if ( $char eq '[' || $char eq '(' ) {
            $depth++;
        } elsif ( $char eq ']' || $char eq ')' ) {
            $depth-- if $depth > 0;
        }
        if ( $char eq '|' && $depth == 0 ) {
            push @pieces, $piece;
            $piece = '';
            next;
        }
        $piece .= $char;
    }
    push @pieces, $piece;
    my @forms;
    foreach my $form (@pieces) {
        $form =~ s/^\s+|\s+$//g;
        next if $form eq '';
        push @forms, ( $form eq $verb || index( $form, "$verb " ) == 0 ) ? "aapp $form" : "aapp $verb $form";
    }
    return @forms;
}

# Usage     : my @lines = verb_view($data)
# Purpose   : One verb's help as text, wrapped to the output width: the kit's version for 'version', each
#             form from column 0 (the synopsis for a verb without a contract), then the text; the short
#             help names 'full' last.
# Returns   : The view's lines.
sub verb_view
{
    my ($data) = @_;
    my $width = help_width();
    my @lines;
    push @lines, "aapp version $data->{kit_version}" if exists $data->{kit_version};
    my @forms = @{ $data->{forms} };
    push @lines, AAPP::Text::out_wrap( $_, 0, 4, $width ) foreach @forms ? @forms : $data->{synopsis};
    if ( $data->{text} ne '' ) {
        push @lines, '';
        push @lines, wrapped( $_, $width ) foreach split( /\n/, $data->{text} );
    }
    push @lines, '', "Refusals, effects and tests: aapp help $data->{verb} full" if @forms && !$data->{full};
    return @lines;
}

# Usage     : my @lines = wrapped('    - `log` …', 100)
# Purpose   : One plain line of a contract wrapped to the width: a list item hangs under its text, a
#             heading is printed as its name; an empty line stays empty.
# Returns   : The lines, without newlines.
sub wrapped
{
    my ( $line, $width ) = @_;
    if ( $line !~ /\S/ ) {
        return ('');
    }
    my ( $level, $name ) = AAPP::Text::heading_name($line);
    if ( defined $level ) {
        return ("$name:");
    }
    if ( $line =~ /^( *)- (.*)$/ ) {
        my $indent = length($1);
        return AAPP::Text::out_wrap( "- $2", $indent, $indent + 2, $width );
    }
    return AAPP::Text::out_wrap( $line, 0, 0, $width );
}

# Usage     : my $text = plain('**Reading:** `aapp x` ([page](docs/a.md))')
# Purpose   : A Markdown line as a terminal prints it: bold marks and code-span backticks dropped, a
#             link as its text and its target.
# Returns   : The text.
sub plain
{
    my ($text) = @_;
    $text =~ s/\*\*//g;
    $text =~ s/`//g;
    $text =~ s/\[([^\]]+)\]\(([^)\s]+)\)/$1: $2/g;
    return $text;
}

# Usage     : my @rows = _catalog_rows($verbs_tsv)
# Purpose   : The rows of the verb catalog, # lines and blank lines left out.
# Returns   : A list of [ verb, tier, standalone, description, contract ].
sub _catalog_rows
{
    my ($file) = @_;
    my @rows;
    foreach my $line ( @{ AAPP::Plan::read_lines($file) // [] } ) {
        next if $line =~ /^#/ || $line =~ /^\s*$/;
        push @rows, [ split( /\t/, $line, -1 ) ];
    }
    return @rows;
}

sub _repo_root
{
    my $p = AAPP::Paths::resolve();
    return $p->{root} // '.';
}

sub _find_verbs_tsv
{
    my $root       = _repo_root();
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
    foreach my $row ( _catalog_rows($file) ) {
        return $row if ( $row->[0] // '' ) eq $verb;
    }
    return;
}

sub _find_contract_file
{
    my ( $verbs_tsv, $contract ) = @_;
    my $base_dir   = $verbs_tsv =~ s{/[^/]+$}{}r;
    my $root       = _repo_root();
    my @candidates = ( "$base_dir/../$contract", $contract, ( $root ne '' ? "$root/$contract" : () ), );
    foreach my $c (@candidates) {
        return $c if -f $c;
    }
    return;
}

1;
