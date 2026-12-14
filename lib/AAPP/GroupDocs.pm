package AAPP::GroupDocs;

use strict;
use warnings;
use utf8;
use 5.026;

use Digest::SHA ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::Doc::Plan ();
use AAPP::Logger ();
use AAPP::State  ();

# A group plan's '## Architecture & Codemap' holds whole sections of ARCHITECTURE.md and
# .agents/CODEMAP.md, one ```` fence each, under '### <file>'. At the group's 'done' each section
# replaces the file's section with the same heading (up to the next heading of the same or a higher
# level), or is added at the end. A base line above each fence, '<!-- aapp-base: <sha256> | new -->',
# records the file's section when the plan took it over; group_docs_apply refuses a section the file
# changed since.

my $ARCH_KEY   = 'Architecture & Codemap';
my $BASE_OPEN  = '<!-- aapp-base: ';
my $BASE_CLOSE = ' -->';
my $FENCE      = '````';

# Usage     : my ($rc, $message) = group_docs_stamp($group_plan, 'ARCHITECTURE.md', $doc)
# Purpose   : Gives each section under '### <key>' without a base line one, from $doc as it is now
#             (its checksum, or 'new' when $doc lacks the heading). Existing base lines are kept.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, $message) when a file cannot be read or written.
sub group_docs_stamp
{
    my ( $plan, $key, $doc ) = @_;
    my ( $p_rc, $pdoc ) = -f $plan ? AAPP::Doc::Plan->plan_read($plan) : (RETURN_FAIL);
    return _cannot( 'read', $plan ) if $p_rc != RETURN_OK;
    my $text = -e $doc ? ( _read_text($doc) // return _cannot( 'read', $doc ) ) : '';
    my @sections = _split( $pdoc, $key );
    my %insert;
    foreach my $i ( 0 .. $#sections ) {
        my $s = $sections[$i];
        if ( $s->{base} ne '' ) {
            next;
        }
        my $cur = _section( $text, $s->{heading} );
        $insert{ $s->{fence} } = $BASE_OPEN . ( defined $cur ? checksum($cur) : 'new' ) . $BASE_CLOSE;
    }
    AAPP::Logger::log_event( 'group', 'docs', { group_id => _group_id($plan), action => 'stamp', files => [$key], sections => [ map { $_->{heading} } @sections ] } );
    if ( !%insert ) {
        return ( RETURN_OK, '' );
    }
    require AAPP::Plan;
    my $wrote = 0;
    my ( $rc, $why ) = AAPP::Plan::plan_edit(
        $plan,
        sub {
            my ($fresh) = @_;
            # The stamps were placed on the text read above: a plan changed since is not stamped.
            if ( $fresh->text() ne $pdoc->text() ) {
                return 0;
            }
            my $list = $fresh->section_list($ARCH_KEY);
            AAPP::Doc::insert( $list, undef, $_, $insert{$_} . $fresh->{eol} ) for sort { $b <=> $a } keys %insert;
            return $wrote = 1;
        }
    );
    return ( $rc, $why ) if $rc != RETURN_OK;
    return $wrote ? ( RETURN_OK, '' ) : _cannot( 'write', $plan );
}

# Usage     : my ($rc, $message) = group_docs_check($group_plan, 'ARCHITECTURE.md', $doc)
# Purpose   : The checks of group_docs_apply alone: $doc is not written and no section counts as applied.
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, $message) naming each drift, one per line; (RETURN_ERROR,
#             $message) when a file cannot be read.
sub group_docs_check
{
    my ( $plan, $key, $doc ) = @_;
    my ( $rc, $answer ) = group_docs_apply( $plan, $key, $doc, 1 );
    return $rc == RETURN_OK ? ( RETURN_OK, '' ) : ( $rc, $answer );
}

# Usage     : my ($rc, \@report) = group_docs_apply($group_plan, '.agents/CODEMAP.md', $doc)
# Purpose   : Checks every section under '### <key>' against its base line, then applies them all to
#             $doc (created when absent). Any mismatch refuses, each named, with $doc unchanged.
# Returns   : (RETURN_OK, ['replaced: <heading>' | 'added: <heading>' | 'unchanged: <heading>', ...]);
#             (RETURN_FAIL, $message) naming each drift, one per line; (RETURN_ERROR, $message) when a
#             file cannot be read or written.
sub group_docs_apply
{
    my ( $plan, $key, $doc, $check_only ) = @_;
    my ( $p_rc, $pdoc ) = -f $plan ? AAPP::Doc::Plan->plan_read($plan) : (RETURN_FAIL);
    return _cannot( 'read', $plan ) if $p_rc != RETURN_OK;
    my @sections = _split( $pdoc, $key );
    if ( !@sections ) {
        return ( RETURN_OK, [] );
    }
    my $text = -e $doc ? ( _read_text($doc) // return _cannot( 'read', $doc ) ) : '';
    my $gid  = _group_id($plan);
    my @bad;
    foreach my $s (@sections) {
        my ( $h, $base ) = @{$s}{qw(heading base)};
        my $cur = _section( $text, $h );
        if ( defined $cur ) {
            # Already applied (a 'done' retried after a refused gate): nothing to check.
            if ( _trim($cur) eq _trim( $s->{body} ) ) {
            } elsif ( $base eq 'new' ) {
                push @bad, "$key: '$h' is new in the plan but now exists in the file; merge it into the plan's section, clear its base line, and apply it with 'aapp amend decision $gid <n> \"<reason>\"'.";
            } elsif ( checksum($cur) ne $base ) {
                push @bad, "$key: '$h' changed in the file since the plan took it over; update the plan's section, clear its base line, and apply it with 'aapp amend decision $gid <n> \"<reason>\"'.";
            }
        } elsif ( $base ne 'new' ) {
            push @bad, "$key: '$h' is no longer in the file; update the plan's section, clear its base line, and apply it with 'aapp amend decision $gid <n> \"<reason>\"'.";
        }
        if ( $base eq '' ) {
            push @bad, "$key: '$h' has no base line; run 'aapp plan commit' on the group first.";
        }
    }
    if (@bad) {
        AAPP::Logger::log_event( 'group', 'docs', { group_id => $gid, action => 'drift_refused', files => [$key], sections => [ map { $_->{heading} } @sections ] } );
        return ( RETURN_FAIL, join( "\n", @bad ) );
    }
    if ($check_only) {
        return ( RETURN_OK, [] );
    }
    my @report;
    foreach my $s (@sections) {
        my $cur = _section( $text, $s->{heading} );
        if ( defined $cur && _trim($cur) eq _trim( $s->{body} ) ) {
            push @report, "unchanged: $s->{heading}";
        } elsif ( defined $cur ) {
            $text = _replace( $text, $s->{heading}, $s->{body} );
            push @report, "replaced: $s->{heading}";
        } else {
            $text .= $s->{body};
            push @report, "added: $s->{heading}";
        }
    }
    my ( $w_rc, $w_why ) = _write_text( $doc, $text );
    if ( $w_rc != RETURN_OK ) {
        return ( $w_rc, $w_why );
    }
    AAPP::Logger::log_event( 'group', 'docs', { group_id => $gid, action => 'apply', files => [$key], sections => [ map { $_->{heading} } @sections ] } );
    return ( RETURN_OK, \@report );
}

# Usage     : my $sum = checksum($section_text)
# Purpose   : The base-line checksum of a section: sha256 of its UTF-8 bytes, trailing newlines cut to one.
# Returns   : The hex digest.
sub checksum
{
    my ($text) = @_;
    my $bytes = _trim($text) . "\n";
    utf8::encode($bytes);
    return Digest::SHA::sha256_hex($bytes);
}

# Usage     : my @sections = _split($plan_doc, $key)
# Purpose   : The fenced sections under '### <key>' in the plan's Architecture & Codemap section (AAPP::Doc::Plan).
# Returns   : ({ heading, body, base, fence }, ...): body is the fence's lines, each ended by a newline;
#             base the base line's value ('' when none); fence the opening fence line's position in the
#             section's list.
sub _split
{
    my ( $pdoc, $key ) = @_;
    my $list = $pdoc->section_list($ARCH_KEY) or return ();
    my @lines = map { AAPP::Doc::bare($_) } @{$list};
    my ( $in_fence, $mine, $cur_key, $pending ) = ( 0, 0, '', '' );
    my @sections;
    foreach my $i ( 1 .. $#lines ) {
        my $l = $lines[$i];
        if ($in_fence) {
            if ( substr( $l, 0, length($FENCE) ) eq $FENCE ) {
                $in_fence = 0;
            } elsif ($mine) {
                $sections[-1]{body} .= "$l\n";
            }
            next;
        }
        my ( $level, $name ) = AAPP::Doc::heading($l);
        my $trimmed = $l =~ s/\s+\z//r;
        if ( defined $level && $level == 3 ) {
            ( $cur_key, $pending ) = ( $name, '' );
        } elsif ( index( $trimmed, $BASE_OPEN ) == 0 && substr( $trimmed, -length($BASE_CLOSE) ) eq $BASE_CLOSE ) {
            $pending = substr( $trimmed, length($BASE_OPEN), -length($BASE_CLOSE) );
        } elsif ( substr( $l, 0, length($FENCE) ) eq $FENCE ) {
            $in_fence = 1;
            $mine     = $cur_key eq $key;
            if ($mine) {
                push @sections, { body => '', base => $pending, fence => $i };
            }
            $pending = '';
        }
    }
    foreach my $s (@sections) {
        $s->{heading} = ( split( /\n/, $s->{body} ) )[0] // '';
    }
    return @sections;
}

# Usage     : my $text = _section($doc_text, '## Modules')
# Purpose   : The doc's section under that exact heading (outside ``` fences), up to the next heading of
#             the same or a higher level.
# Returns   : The section's lines, each ended by a newline; undef when the heading is absent.
sub _section
{
    my ( $text, $h ) = @_;
    my ($lvl) = map {length} $h =~ /^(#+)/;
    $lvl //= 0;
    my ( $fence, $on, $out ) = ( 0, 0, undef );
    foreach my $l ( _lines($text) ) {
        if ( $l =~ /^\s*```/ ) {
            $fence = !$fence;
        }
        if ( !$fence && $l =~ /^(#+) / ) {
            if ( $on && length($1) <= $lvl ) {
                last;
            }
            if ( $l eq $h ) {
                ( $on, $out ) = ( 1, '' );
            }
        }
        if ($on) {
            $out .= "$l\n";
        }
    }
    return $out;
}

# Usage     : my $text = _replace($doc_text, '## Modules', $body)
# Purpose   : The doc with the first section under that heading replaced by $body.
# Returns   : The new text.
sub _replace
{
    my ( $text, $h, $body ) = @_;
    my ($lvl) = map {length} $h =~ /^(#+)/;
    $lvl //= 0;
    my ( $fence, $on, $done, $out ) = ( 0, 0, 0, '' );
    foreach my $l ( _lines($text) ) {
        if ( !$on && $l =~ /^\s*```/ ) {
            $fence = !$fence;
        }
        if ( !$fence && $l =~ /^(#+) / ) {
            if ( $on && length($1) <= $lvl ) {
                $on = 0;
            } elsif ( !$done && $l eq $h ) {
                $out .= $body;
                ( $on, $done ) = ( 1, 1 );
                next;
            }
        }
        if ( !$on ) {
            $out .= "$l\n";
        }
    }
    return $out;
}

# Usage     : my $gid = _group_id($group_plan)
# Purpose   : The group plan's id, for the group.docs event.
# Returns   : 'P-<n>', or '' when the plan names none.
sub _group_id
{
    my ($plan) = @_;
    return ( AAPP::State::plan_field( $plan, 'Plan ID' ) // '' ) =~ s/\s.*//r;
}

# Usage     : my $t = _trim($text)
# Purpose   : The text without its trailing newlines, as a shell's $(...) reads it.
# Returns   : The trimmed text.
sub _trim
{
    my ($text) = @_;
    return $text =~ s/\n+\z//r;
}

# Usage     : my @lines = _lines($text)
# Purpose   : The text's lines without their newlines, blank lines kept (also at the end); a last line
#             without a newline counts as a line.
# Returns   : The lines.
sub _lines
{
    my ($text) = @_;
    my @lines = split( /\n/, $text, -1 );
    if ( @lines && $lines[-1] eq '' ) {
        pop @lines;
    }
    return @lines;
}

# Usage     : my $text = _read_text($file)
# Purpose   : A UTF-8 file's whole text.
# Returns   : The text, or undef when the file cannot be read.
sub _read_text
{
    my ($file) = @_;
    open( my $fh, '<:encoding(UTF-8)', $file ) or return;
    local $/;
    my $text = <$fh> // '';
    close($fh);
    return $text;
}

# Usage     : my ($rc, $message) = _write_text($file, $text)
# Purpose   : Replaces the file through a temporary file next to it, so a failed write leaves it as it was.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, $message).
sub _write_text
{
    my ( $file, $text ) = @_;
    my $tmp = "$file.aapp-gd.$$";
    if ( !open( my $fh, '>:encoding(UTF-8)', $tmp ) ) {
        return _cannot( 'write', $file );
    } else {
        print {$fh} $text;
        if ( !close($fh) || !rename( $tmp, $file ) ) {
            unlink($tmp);
            return _cannot( 'write', $file );
        }
    }
    return ( RETURN_OK, '' );
}

# Usage     : return _cannot('read', $file)
# Purpose   : The one message for a file the module cannot read or write.
# Returns   : (RETURN_ERROR, $message).
sub _cannot
{
    my ( $what, $file ) = @_;
    return ( RETURN_ERROR, "Cannot $what $file." );
}

1;
