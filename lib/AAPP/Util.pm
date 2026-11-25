package AAPP::Util;

use strict;
use warnings;
use utf8;
use 5.026;

use Exporter 'import';
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);

our @EXPORT_OK = qw(plan_number plan_sort args_read snake_word allow_list call_with_message);

# The counts a spec gives its targets and keywords, each with how many values it takes at least and at most.
our %COUNTS = ( 'one' => [ 1, 1 ], 'optional' => [ 0, 1 ], 'one-plus' => [ 1, 0 ], 'optional-plus' => [ 0, 0 ] );

# Usage     : my $n = plan_number('.plans/current/P128-bash-commits.md')
# Purpose   : The number of a plan from its ID ('128', 'P-128', 'P128', 'p-128') or its file name ('P128-slug.md').
# Returns   : The number, or nothing when the text names no plan.
sub plan_number
{
    my ($item) = @_;
    if ( !defined $item ) {
        return;
    }
    my $name = $item =~ s{.*/}{}r;
    if ( $name =~ /^(?:[pP]-?)?0*([0-9]+)(?:-|\.md$|$)/ ) {
        return 0 + $1;
    }
    return;
}

# Usage     : my ($rc, $spelling) = snake_word('cli', [qw(CORE CLI)], 32)
# Purpose   : One snake word (letters, digits, _) of at most $max_len characters, matched regardless of
#             case against a list or a single text.
# Returns   : (RETURN_OK, the allowed value's spelling), or (RETURN_FAIL, $message).
sub snake_word
{
    my ( $given, $allowed, $max_len ) = @_;
    my @allowed = ref($allowed) eq 'ARRAY' ? @{$allowed} : ($allowed);
    if ( !defined $given || $given !~ /^[A-Za-z0-9_]+$/ ) {
        return ( RETURN_FAIL, "'" . ( $given // '' ) . "' is not one word of letters, digits or _" );
    }
    if ( length($given) > $max_len ) {
        return ( RETURN_FAIL, "'$given' is longer than $max_len characters" );
    }
    foreach my $word (@allowed) {
        if ( lc($word) eq lc($given) ) {
            return ( RETURN_OK, $word );
        }
    }
    return ( RETURN_FAIL, "'$given' is not one of: " . join( ', ', @allowed ) );
}

# Usage     : my ($rc, $value) = allow_list('High', [ISSUE_SEVERITIES])
# Purpose   : Exact membership of a list: a hash lookup, no pattern, no case folding.
# Returns   : (RETURN_OK, $given), or (RETURN_FAIL, $message) naming the allowed values.
sub allow_list
{
    my ( $given, $allowed ) = @_;
    my %member = map { ( $_ => 1 ) } @{$allowed};
    if ( defined $given && $member{$given} ) {
        return ( RETURN_OK, $given );
    }
    return ( RETURN_FAIL, "'" . ( $given // '' ) . "' is not one of: " . join( ', ', @{$allowed} ) );
}

# Usage     : my ($rc, $parsed) = args_read(\%spec, @args)
# Purpose   : Reads a command's arguments against its spec: the targets by their counts and checks, then
#             keyword pairs and tokens in any order, then the texts. Prints nothing.
# Returns   : (RETURN_OK, { targets, keywords, tokens, texts }), or (RETURN_FAIL, $message).
sub args_read
{
    my ( $spec, @args ) = @_;
    my $verb    = $spec->{verb} // '';
    my $pointer = "; see 'aapp help " . ( split( / /, $verb ) )[0] . "'";
    my ( $rc, $why ) = spec_check($spec);
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, "The spec of '$verb' is invalid: $why" . $pointer );
    }
    my %keyword = %{ $spec->{keywords} // {} };
    my %token   = map { ( $_ => 1 ) } @{ $spec->{tokens} // [] };
    my $texts   = $spec->{texts} // 0;
    my $quiet = do { no warnings 'once'; $AAPP::Runner::global_quiet };
    if ( $quiet && !$spec->{quiet} ) {
        return ( RETURN_FAIL, "'aapp $verb' does not take 'quiet'" . $pointer );
    }
    my $is_word = sub { my ($arg) = @_; return exists $keyword{$arg} || $token{$arg} ? 1 : 0; };
    my @targets;
    ( $rc, $why ) = read_targets( $spec->{targets} // [], \@args, \@targets, $is_word, $texts );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $why . $pointer );
    }
    my ( %keywords, %tokens, @text );
    while (@args) {
        my $arg = shift(@args);
        if ( @text && $is_word->($arg) ) {
            return ( RETURN_FAIL, "'$arg' comes after a text ('$text[0]'): an unknown word, or a keyword or token after the text" . $pointer );
        }
        if ( exists $keyword{$arg} ) {
            if ( !@args || $args[0] eq '' ) {
                return ( RETURN_FAIL, "'$arg' needs a value" . $pointer );
            }
            my $value = shift(@args);
            if ( $COUNTS{ $keyword{$arg} }[1] == 1 ) {
                if ( exists $keywords{$arg} ) {
                    return ( RETURN_FAIL, "'$arg' is given more than once; it is taken at most once" . $pointer );
                }
                $keywords{$arg} = $value;
            } else {
                push @{ $keywords{$arg} }, $value;
            }
        } elsif ( $token{$arg} ) {
            $tokens{$arg} = 1;
        } else {
            push @text, $arg;
        }
    }
    foreach my $name ( sort keys %keyword ) {
        if ( $COUNTS{ $keyword{$name} }[0] > 0 && !exists $keywords{$name} ) {
            return ( RETURN_FAIL, "'$name' is required" . $pointer );
        }
    }
    if ( @text && $texts == 0 ) {
        return ( RETURN_FAIL, "Unknown argument '$text[0]' for 'aapp $verb'" . $pointer );
    }
    if ( @text != $texts ) {
        my $want = $texts == 1 ? 'one text' : "$texts texts";
        return ( RETURN_FAIL, "'aapp $verb' takes $want; " . scalar(@text) . ' given' . $pointer );
    }
    if ( grep { $_ eq '' } @text ) {
        return ( RETURN_FAIL, "An empty text is not taken" . $pointer );
    }
    return ( RETURN_OK, { targets => \@targets, keywords => \%keywords, tokens => \%tokens, texts => \@text } );
}

# Usage     : my ($rc, $why) = spec_check(\%spec)
# Purpose   : A spec's own form: known counts, only the last target other than 'one', 0 to 2 texts.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $why).
sub spec_check
{
    my ($spec) = @_;
    my @targets = @{ $spec->{targets} // [] };
    foreach my $i ( 0 .. $#targets ) {
        my $count = $targets[$i]{count} // '';
        if ( !exists $COUNTS{$count} ) {
            return ( RETURN_FAIL, "target <$targets[$i]{name}> has the unknown count '$count'" );
        }
        if ( $count ne 'one' && $i < $#targets ) {
            return ( RETURN_FAIL, "only the last target may be optional or repeated, not <$targets[$i]{name}>" );
        }
    }
    foreach my $name ( sort keys %{ $spec->{keywords} // {} } ) {
        if ( !exists $COUNTS{ $spec->{keywords}{$name} // '' } ) {
            return ( RETURN_FAIL, "keyword '$name' has the unknown count '" . ( $spec->{keywords}{$name} // '' ) . "'" );
        }
    }
    my $texts = $spec->{texts} // 0;
    if ( $texts !~ /^[012]$/ ) {
        return ( RETURN_FAIL, "texts must be 0, 1 or 2, not '$texts'" );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $why) = read_targets(\@target_specs, \@args, \@targets, $is_word, $texts)
# Purpose   : Takes the targets from the front of @args by their counts: never a word of the spec, never
#             the last $texts arguments when no word of the spec follows them; each checked silent.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $why) naming the target.
sub read_targets
{
    my ( $specs, $args, $targets, $is_word, $texts ) = @_;
    my $words_after = sub { my ($from) = @_; return grep { $is_word->($_) } @{$args}[ $from .. $#{$args} ]; };
    foreach my $target ( @{$specs} ) {
        my ( $min, $max ) = @{ $COUNTS{ $target->{count} } };
        my @taken;
        while ( @{$args} && ( $max == 0 || @taken < $max ) && !$is_word->( $args->[0] ) ) {
            my $left = scalar( @{$args} );
            if ( @taken >= $min && !$words_after->(0) && $left <= $texts ) {
                last;
            }
            my $given = shift( @{$args} );
            my ( $ok, $value ) = silent_check( $target->{check}, $given );
            if ( !$ok ) {
                return ( RETURN_FAIL, "<$target->{name}> '$given' is not accepted" );
            }
            push @taken, $value;
        }
        if ( @taken < $min ) {
            return ( RETURN_FAIL, "<$target->{name}> is missing" );
        }
        push @{$targets}, $max == 1 ? $taken[0] : \@taken;
    }
    return ( RETURN_OK, '' );
}

# Usage     : my ($ok, $value) = silent_check($check, $given)
# Purpose   : Calls a target's check with its output dropped; no check accepts every argument.
# Returns   : (1, the value kept: the check's second value when it gives one, else the argument) or (0, '').
sub silent_check
{
    my ( $check, $given ) = @_;
    if ( !defined $check ) {
        return ( 1, $given );
    }
    my ( $out, $err ) = ( '', '' );
    my @answer;
    {
        local *STDOUT;
        local *STDERR;
        open( STDOUT, '>', \$out ) or die "System: cannot silence a check's output: $!\n";
        open( STDERR, '>', \$err ) or die "System: cannot silence a check's errors: $!\n";
        @answer = $check->($given);
    }
    if ( !@answer || !$answer[0] ) {
        return ( 0, '' );
    }
    return ( 1, @answer > 1 && defined $answer[1] ? $answer[1] : $given );
}

# Usage     : my ($value, $message, \@notices) = call_with_message(sub { ... })
# Purpose   : Calls a helper that prints its own refusal with its output caught at the descriptor level
#             (P-205 DEV-1): its [ ERROR ] lines (and their indented follow-ups) become one message, its
#             other lines notices without their tags (stderr's before stdout's). Prints nothing; a
#             helper's die passes through.
# Returns   : The helper's first value, the error text ('' when none), the notice texts.
sub call_with_message
{
    my ($code) = @_;
    require File::Temp;
    require Encode;
    my %caught = ( out => File::Temp->new(), err => File::Temp->new() );
    STDOUT->flush();
    STDERR->flush();
    open( my $kept_out, '>&', \*STDOUT ) or die "System: cannot keep stdout for a helper: $!\n";
    open( my $kept_err, '>&', \*STDERR ) or die "System: cannot keep stderr for a helper: $!\n";
    open( STDOUT, '>&', $caught{out} ) or die "System: cannot catch a helper's output: $!\n";
    open( STDERR, '>&', $caught{err} ) or die "System: cannot catch a helper's errors: $!\n";
    my @answer = eval { $code->() };
    my $error  = $@;
    STDOUT->flush();
    STDERR->flush();
    open( STDOUT, '>&', $kept_out ) or die "System: cannot restore stdout after a helper: $!\n";
    open( STDERR, '>&', $kept_err ) or die "System: cannot restore stderr after a helper: $!\n";
    die $error if $error;
    my $text = '';
    foreach my $key (qw(err out)) {
        seek( $caught{$key}, 0, 0 );
        local $/;
        my $part = readline( $caught{$key} );
        $text .= defined $part ? $part : '';
    }
    $text = Encode::decode( 'UTF-8', $text );
    my ( @message, @notices );
    foreach my $line ( split( /\n/, $text ) ) {
        if ( $line =~ /^\[ ERROR *\] (.*)\z/ ) {
            push @message, $1;
        } elsif ( @message && $line =~ /^\s+\S/ && !@notices ) {
            $message[-1] .= "\n$line";
        } elsif ( $line =~ /^\[ [A-Z]+ *\] (.*)\z/ ) {
            push @notices, $1;
        } elsif ( $line ne '' ) {
            push @notices, $line;
        }
    }
    return ( $answer[0], join( "\n   ", @message ), \@notices );
}

# Usage     : my @sorted = plan_sort(@files_or_ids)
# Purpose   : Sorts plans by their number as a number (P-15 before P-128); ties, and items naming no
#             plan (last), by their text.
# Returns   : The sorted list.
sub plan_sort
{
    my (@items) = @_;
    my %number = map { ( $_ => scalar( plan_number($_) ) ) } @items;
    my @sorted = sort {
        my ( $na, $nb ) = ( $number{$a}, $number{$b} );
        if ( defined $na && defined $nb && $na != $nb ) {
            $na <=> $nb;
        } elsif ( defined $na && !defined $nb ) {
            -1;
        } elsif ( !defined $na && defined $nb ) {
            1;
        } else {
            $a cmp $b;
        }
    } @items;
    return @sorted;
}

1;
