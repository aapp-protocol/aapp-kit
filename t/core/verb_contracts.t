package AAPP::T::Core::VerbContracts;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Tests    ();

# Each test_<name> sub is described by its line in lib/docs/core/verb_contracts.md. Run alone: perl -Ilib t/core/verb_contracts.t

sub _manifest_rows
{
    my ($kit) = @_;
    my @rows;
    for my $line ( split /\n/, AAPP::Tests::read_text("$kit/lib/verbs.tsv") ) {
        next if $line eq '' || $line =~ /^#/;
        my ( $verb, $tier, $standalone, $desc, $contract ) = split /\t/, $line, 6;
        push @rows, { verb => $verb // '', tier => $tier // '', contract => $contract // '' };
    }
    return @rows;
}

sub _contract_listed_tests
{
    my ($file) = @_;
    my @out;
    my $in = 0;
    for my $line ( split /\n/, AAPP::Tests::read_text($file) ) {
        if    ( $line =~ /^## Tests\s*$/ ) { $in = 1; next; }
        elsif ( $line =~ /^## / )          { $in = 0; }
        if    ( $in && $line =~ /^- `([^`]+)`/ ) {
            push @out, $1;
        }
    }
    return @out;
}

sub test_registry_contract_correspondence
{
    my ($self) = @_;
    my $kit = $self->{kit};
    my @errors;
    my %refs;
    for my $r ( _manifest_rows($kit) ) {
        if ( $r->{contract} eq '' ) {
            push @errors, "daily verb '$r->{verb}' has no contract column" if $r->{tier} eq 'daily';
        } elsif ( !-f "$kit/$r->{contract}" ) {
            push @errors, "verb '$r->{verb}' names missing contract '$r->{contract}'";
        } else {
            $refs{ $r->{contract} }++;
        }
    }
    for my $f ( sort glob("$kit/lib/docs/verbs/*.md") ) {
        my $rel = 'lib/docs/verbs/' . File::Basename::basename($f);
        my $n   = $refs{$rel} // 0;
        push @errors, "contract '$rel' is referenced by $n registry rows (want exactly 1)" if $n != 1;
    }
    $self->eq_or_die( join( "\n", @errors ), '', 'registry <-> contracts' );
    return 1;
} ## end sub test_registry_contract_correspondence

sub test_contracts_follow_the_shape
{
    my ($self) = @_;
    my $kit    = $self->{kit};
    my $want   = join( "\n", '## Ingress', '## Preconditions', '## Failure modes', '## Effects (happy path)', '## Exit', '## Tests' );
    my @errors;
    for my $f ( sort glob("$kit/lib/docs/verbs/*.md") ) {
        my $base  = File::Basename::basename($f);
        my @lines = split /\n/, AAPP::Tests::read_text($f);
        my $got   = join( "\n", grep { /^## / } @lines );
        push @errors, "$base: headings are not the §2.1 shape"     if $got ne $want;
        push @errors, "$base: first line is not '# <verb> [args]'" if ( $lines[0] // '' ) !~ /^# /;
        push @errors, "$base: ## Tests has no Run: line"
            if !grep { /^Run: `aapp test verb / } @lines;
    }
    $self->eq_or_die( join( "\n", @errors ), '', 'verb contracts follow shape' );
    return 1;
} ## end sub test_contracts_follow_the_shape

sub test_declared_test_files_exist
{
    my ($self) = @_;
    my $kit = $self->{kit};
    my @errors;
    for my $f ( sort glob("$kit/lib/docs/verbs/*.md") ) {
        my $base = File::Basename::basename($f);
        for my $ident ( _contract_listed_tests($f) ) {
            my ($path) = split /::/, $ident, 2;
            push @errors, "$base: names missing test file '$path'" if !-f "$kit/$path";
        }
    }
    $self->eq_or_die( join( "\n", @errors ), '', 'declared test files exist' );
    return 1;
}

sub test_contract_tests_exist_in_suite_or_part
{
    my ($self) = @_;
    my $kit = $self->{kit};
    my @errors;
    for my $f ( sort glob("$kit/lib/docs/verbs/*.md") ) {
        my $base      = File::Basename::basename($f);
        my $verb      = $base =~ s/\.md$//r;
        my $verb_path = $verb =~ s{-}{/}gr;
        for my $ident ( _contract_listed_tests($f) ) {
            if ( $ident !~ m{^t/verb/(?:(?:plan/)?\Q$verb\E(?:(?:\.|_|/)[^/]+)?|\Q$verb_path\E)\.t::test_[A-Za-z0-9_]+$} ) {
                push @errors, "$base: '$ident' does not belong to t/verb/$verb.t, t/verb/$verb.*.t, or t/verb/$verb/*.t";
            }
        }
    }
    $self->eq_or_die( join( "\n", @errors ), '', 'contract tests exist in suite or part' );
    return 1;
} ## end sub test_contract_tests_exist_in_suite_or_part

sub test_every_verb_test_named_by_contract
{
    my ($self) = @_;
    my $kit = $self->{kit};
    $self->true_or_die( AAPP::Tests->new( kit => $kit )->load_tests(), 'AAPP::Tests::load_tests contract check passes' );
    return 1;
}

sub test_core_contract_per_suite
{
    my ($self) = @_;
    my $kit = $self->{kit};
    my @errors;
    for my $s ( sort glob("$kit/t/core/*.t") ) {
        my $base = File::Basename::basename($s);
        my $stem = $base =~ s/\.t$//r;
        push @errors, "t/core/$base has no contract lib/docs/core/$stem.md"
            if !-f "$kit/lib/docs/core/$stem.md";
    }
    for my $s ( sort glob("$kit/t/core/*/*.t") ) {
        my $sub = File::Basename::basename( File::Basename::dirname($s) );
        push @errors, "t/core/$sub/" . File::Basename::basename($s) . " has no contract lib/docs/core/$sub.md"
            if !-f "$kit/lib/docs/core/$sub.md";
    }
    for my $f ( sort glob("$kit/lib/docs/core/*.md") ) {
        my $txt  = AAPP::Tests::read_text($f);
        my $stem = File::Basename::basename($f) =~ s/\.md$//r;
        next if $stem eq 'governance' || $txt !~ /^## Tests\s*$/m;
        my @lines = split /\n/, $txt;
        push @errors, "lib/docs/core/$stem.md names no suite t/core/${stem}.t"
            if !-f "$kit/t/core/${stem}.t" && !-d "$kit/t/core/$stem";
        push @errors, "lib/docs/core/$stem.md: first line is not '# $stem'" if ( $lines[0] // '' ) ne "# $stem";
        push @errors, "lib/docs/core/$stem.md: ## Tests has no 'Run: \`aapp test ...\`' line"
            if !grep { /^Run: \`aapp test / } @lines;
    }
    $self->eq_or_die( join( "\n", @errors ), '', 'core contract per suite' );
    return 1;
} ## end sub test_core_contract_per_suite

sub test_every_core_test_named_by_contract
{
    my ($self) = @_;
    my $kit = $self->{kit};
    my @errors;
    for my $f ( sort glob("$kit/lib/docs/core/*.md") ) {
        my $txt  = AAPP::Tests::read_text($f);
        my $stem = File::Basename::basename($f) =~ s/\.md$//r;
        next if $stem eq 'governance' || $txt !~ /^## Tests\s*$/m;
        for my $ident ( _contract_listed_tests($f) ) {
            if ( $ident !~ m{^t/core/\Q$stem\E(?:\.t|/[^/]+\.t)::test_[A-Za-z0-9_]+$} ) {
                push @errors, "lib/docs/core/$stem.md: '$ident' does not belong to t/core/${stem}.t or t/core/$stem/*.t";
            }
        }
    }
    push @errors, 'AAPP::Tests::load_tests failed'
        unless AAPP::Tests->new( kit => $kit )->load_tests();
    $self->eq_or_die( join( "\n", @errors ), '', 'every core test named by contract' );
    return 1;
} ## end sub test_every_core_test_named_by_contract

sub test_daily_verbs_in_agent_reference
{
    my ($self) = @_;
    my $kit    = $self->{kit};
    my @lines  = split /\n/, AAPP::Tests::read_text("$kit/templates/seeds/AGENTS.md");
    my @ref;
    my $in = 0;
    for my $line (@lines) {
        if    ( $line =~ /^## .*CLI Reference/ ) { $in = 1; next; }
        elsif ( $line =~ /^## / )                { $in = 0; }
        push @ref, $line if $in;
    }
    my $reference = join( "\n", @ref );
    my @errors;
    push @errors, "templates/seeds/AGENTS.md has no '## … CLI Reference' section" if $reference eq '';
    for my $r ( _manifest_rows($kit) ) {
        next if $r->{tier} ne 'daily';
        my $verb = $r->{verb};
        push @errors, "'$verb' is missing from the AGENTS.md CLI Reference"
            if $reference !~ /aapp \Q$verb\E(?:[^a-z-]|$)/;
        if ( $r->{contract} ne '' && -f "$kit/$r->{contract}" ) {
            my ($first) = split /\n/, AAPP::Tests::read_text("$kit/$r->{contract}"), 2;
            my $shown   = $self->verb_call( 'help', $verb )->{out} =~ s/\s+/ /gr;
            for my $form ( map { s/`//gr } _forms_of($first) ) {
                push @errors, "'aapp help $verb' does not print $r->{contract}'s form '$form'"
                    if index( $shown, $form =~ /^\Q$verb\E(?: |$)/ ? "aapp $form" : "aapp $verb $form" ) < 0;
            }
        }
    }
    $self->eq_or_die( join( "\n", @errors ), '', 'daily verbs in agent reference' );
    return 1;
} ## end sub test_daily_verbs_in_agent_reference

sub test_rules_file_has_no_walkthroughs
{
    my ($self) = @_;
    my $kit    = $self->{kit};
    my $txt    = AAPP::Tests::read_text("$kit/templates/seeds/AGENTS.md");
    $self->true_or_die( $txt !~ /First-Run Repository Onboarding/ && $txt !~ /mv \.plans\/current/ && $txt =~ /Canonical Planning Invariant/,
        'templates/seeds/AGENTS.md holds no walkthroughs and keeps planning invariant' );
    return 1;
}

sub test_rules_file_points_to_help
{
    my ($self) = @_;
    my $kit    = $self->{kit};
    my $txt    = AAPP::Tests::read_text("$kit/templates/seeds/AGENTS.md");
    $self->true_or_die( $txt =~ m{`/aapp`} && $txt =~ /aapp help <verb>/, 'templates/seeds/AGENTS.md points to /aapp and aapp help <verb>' );
    return 1;
}

sub test_every_skill_in_rules_index
{
    my ($self) = @_;
    my $kit    = $self->{kit};
    my @lines  = split /\n/, AAPP::Tests::read_text("$kit/templates/seeds/AGENTS.md");
    my @ref;
    my $in = 0;
    for my $line (@lines) {
        if    ( $line =~ /^## .*CLI Reference/ ) { $in = 1; next; }
        elsif ( $line =~ /^## / )                { $in = 0; }
        push @ref, $line if $in && $line =~ /^\|/;
    }
    my $table = join( "\n", @ref );
    my $txt   = AAPP::Tests::read_text("$kit/templates/seeds/AGENTS.md");
    my @errors;
    push @errors, 'the skill index does not name .agents/skills/<name>/SKILL.md'
        if $txt !~ /\.agents\/skills\/<name>\/SKILL\.md/;
    for my $d ( sort glob("$kit/templates/skills/*") ) {
        next if !-f "$d/SKILL.md";
        my $s = File::Basename::basename($d);
        push @errors, "skill '$s' is named by no row of the rules file's CLI Reference"
            if $table !~ m{`/$s`};
    }
    $self->eq_or_die( join( "\n", @errors ), '', 'every skill in rules index' );
    return 1;
} ## end sub test_every_skill_in_rules_index

# Usage     : my @forms = _forms_of($line)
# Purpose   : A contract's first line, without '# ', split into its forms at each '|' outside brackets.
# Returns   : The forms, trimmed.
sub _forms_of
{
    my ($line) = @_;
    my ( $depth, $form, @forms ) = ( 0, '' );
    for my $c ( split //, $line =~ s/^# //r ) {
        $depth++ if $c eq '[' || $c eq '(';
        $depth-- if $c eq ']' || $c eq ')';
        if ( $c eq '|' && $depth == 0 ) {
            push @forms, $form;
            $form = '';
        } else {
            $form .= $c;
        }
    }
    return map { s/^\s+|\s+$//gr } @forms, $form;
}

# Usage     : my @faults = _notation_faults($form)
# Purpose   : What a form breaks of the notation: balanced brackets, a space inside each, no '…', '...'
#             only right after ']'.
# Returns   : The faults, none for a sound form.
sub _notation_faults
{
    my ($form) = @_;
    my ( $depth, @faults ) = (0);
    for my $c ( split //, $form ) {
        $depth++ if $c eq '[' || $c eq '(';
        $depth-- if $c eq ']' || $c eq ')';
        push @faults, 'unbalanced' if $depth < 0;
    }
    push @faults, 'unbalanced'       if $depth > 0;
    push @faults, 'no space inside'  if $form =~ /\[[^ \]]|[^ \[]\]|\([^ )]|[^ (]\)/;
    push @faults, '… used'           if $form =~ /…/;
    push @faults, '... not after ]'  if $form =~ /(?<!\])\.\.\./;
    return @faults;
}

sub test_forms_follow_notation
{
    my ($self) = @_;
    my $kit = $self->{kit};
    my @errors;
    for my $f ( sort glob("$kit/lib/docs/verbs/*.md") ) {
        my ($first) = split /\n/, AAPP::Tests::read_text($f);
        for my $form ( _forms_of( $first // '' ) ) {
            my @faults = _notation_faults($form);
            push @errors, File::Basename::basename($f) . ": @faults: $form" if @faults;
        }
    }
    my ( $in, $n ) = ( 0, 0 );
    for my $line ( split /\n/, AAPP::Tests::read_text("$kit/docs/reference/02-cli-commands-and-verbs.md") ) {
        $n++;
        if ( $line =~ /^```/ ) {
            $in = $line =~ /^```text/ ? 1 : 0;
            next;
        }
        next if !$in || $line !~ /^aapp /;
        my @faults = _notation_faults($line);
        push @errors, "02 line $n: @faults: $line" if @faults;
    }
    $self->eq_or_die( join( "\n", @errors ), '', 'every form follows the notation' );
    return 1;
}

sub test_help_unknown_verb_refuses
{
    my ($self) = @_;
    my $r = $self->verb_call( 'help', 'no-such-verb' );
    $self->true_or_die( $r->{exit} != 0, 'aapp help with unknown verb refuses' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
