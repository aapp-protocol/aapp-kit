package AAPP::GroupDocs;

use strict;
use warnings;
use utf8;
use 5.026;

use Digest::SHA ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::Doc::Group ();
use AAPP::Doc::Head ();
use AAPP::Implemented ();
use AAPP::Logger ();

# A group plan's '## Architecture & Codemap' against the files it changes. Its entries (AAPP::Doc::Group)
# are whole sections of ARCHITECTURE.md and .agents/CODEMAP.md the group takes over, and the sections its
# '### Remove' list deletes. The base line above an entry records the commit and the checksum of the
# section the plan was written against; an entry is stale when the file holds another text now. At the
# group's 'done' the entries are applied; until then 'aapp group refresh' brings stale ones up to date.
# Contract: lib/docs/core/group_docs.md.

# The line starts git writes around a conflict.
my @MARKERS = ( '<<<<<<< ', '||||||| ', '>>>>>>> ' );

# What is wrong with an entry, by the answer of _why.
my %WHY = (
    changed   => 'changed in the file since the plan took it over',
    exists    => 'is new in the plan but now exists in the file',
    gone      => 'is no longer in the file',
    ambiguous => 'names more than one heading of the file',
);

# What the person does about an entry 'aapp group refresh' cannot settle, by the same answers.
my %BY_HAND = (
    conflict  => 'has conflict markers; settle them in the group plan',
    unread    => 'changed, and the text at its base commit cannot be read; update the section and delete its base line, or delete the entry',
    exists    => 'is new in the plan but now exists in the file; merge the file\'s text into the section and delete its base line, or delete the entry',
    gone      => 'is no longer in the file; delete its base line to add it as a new section, or delete the entry',
    confirm   => 'is to be removed, but changed in the file; delete its base line to remove the new text too, or delete the line to keep the section',
    ambiguous => 'names more than one heading of the file; delete the line, and name the heading line exactly with \'aapp amend decision\'',
);

# ------------------------------------------------------------------------------
# The entries and the file's sections
# ------------------------------------------------------------------------------

# Usage     : my @entries = _entries($pdoc, 'ARCHITECTURE.md')
# Purpose   : The group's entries, of one file or (no file given) of all: its sections, then its removals.
# Returns   : ({ type ('section' or 'removal'), file, heading, level, name, base, lines, taken }, ...):
#             lines a section's text, taken the heading lines the plan takes over in that file.
sub _entries
{
    my ( $pdoc, $key ) = @_;
    my ( @all, %taken );
    foreach my $file (@AAPP::Doc::Group::DOCS_FILES) {
        push @all, map { +{ %{$_}, type => 'section', file => $file } } $pdoc->docs_sections($file);
    }
    $taken{ $_->{file} }{ $_->{heading} } = 1 for @all;
    push @all, map { +{ %{$_}, type => 'removal' } } @{ ( $pdoc->docs_removals() )[0] };
    foreach my $e (@all) {
        @{$e}{qw(level name)} = AAPP::Doc::heading( $e->{heading} );
        $e->{taken} = $taken{ $e->{file} } // {};
    }
    return grep { !defined $key || $_->{file} eq $key } @all;
}

# Usage     : my @held = held_sections($pdoc)
# Purpose   : The sections a group holds: those it takes over and those it removes.
# Returns   : The entries (as _entries gives them), known by their file, level and name.
sub held_sections
{
    my ($pdoc) = @_;
    return _entries($pdoc);
}

# Usage     : my @headings = _headings(\@lines)
# Purpose   : The headings of a markdown text outside its code fences, each with its section's range.
# Returns   : ({ at, end, line, level, name }, ...): end is the position after the section's last line.
sub _headings
{
    my ($lines) = @_;
    my ( $marker, @open, @found );
    foreach my $i ( 0 .. $#{$lines} ) {
        if ( defined $marker ) {
            undef $marker if AAPP::Doc::_fence_closes( $marker, $lines->[$i] );
            next;
        }
        $marker = AAPP::Doc::_fence_open( $lines->[$i] );
        next if defined $marker;
        my ( $level, $name ) = AAPP::Doc::heading( $lines->[$i] );
        next if !defined $level;
        ( pop @open )->{end} = $i while @open && $open[-1]{level} >= $level;
        push @found, { at => $i, line => $lines->[$i], level => $level, name => $name };
        push @open, $found[-1];
    }
    $_->{end} = scalar( @{$lines} ) for @open;
    return @found;
}

# Usage     : my @found = _find($entry, \@headings)
# Purpose   : An entry's headings in the file: the equal heading line; for a removal without one, those of
#             the same level and name that the plan does not take over.
# Returns   : The headings (of _headings): none when the file lacks it, more than one when ambiguous.
sub _find
{
    my ( $e, $headings ) = @_;
    my @exact = grep { $_->{line} eq $e->{heading} } @{$headings};
    return @exact[ 0 .. ( @exact ? 0 : -1 ) ] if $e->{type} eq 'section';
    return @exact if @exact;
    return grep { $_->{level} == $e->{level} && $_->{name} eq $e->{name} && !$e->{taken}{ $_->{line} } } @{$headings};
}

# Usage     : my $text = section_text($entry, $text)
# Purpose   : The section an entry names, in a file's text.
# Returns   : The section's text, or undef when the file lacks it or holds it more than once.
sub section_text
{
    my ( $e, $text ) = @_;
    my @lines = _lines($text);
    my @at    = _find( $e, [ _headings( \@lines ) ] );
    return if @at != 1;
    return _joined( @lines[ $at[0]{at} .. $at[0]{end} - 1 ] );
}

# Usage     : my $why = _why($entry, $text)
# Purpose   : The one stale rule: an entry's base against the file's text. A section already applied, and a
#             removal whose section is gone, are not stale.
# Returns   : '' (it applies), 'nobase', or a key of %WHY.
sub _why
{
    my ( $e, $text ) = @_;
    return 'nobase' if $e->{base} eq '';
    my $cur = section_text( $e, $text );
    if ( !defined $cur ) {
        my @at = _find( $e, [ _headings( [ _lines($text) ] ) ] );
        return 'ambiguous' if @at > 1;
        return $e->{type} eq 'removal' || $e->{base} eq 'new' ? '' : 'gone';
    }
    return '' if $e->{type} eq 'section' && _trim($cur) eq _trim( _joined( @{ $e->{lines} } ) );
    return 'exists' if $e->{base} eq 'new';
    return checksum($cur) eq ( AAPP::Doc::Group::base_parse( $e->{base} ) )[1] ? '' : 'changed';
}

# Usage     : my @stale = stale_sections($pdoc, \%sources)
# Purpose   : The entries of a group plan whose base no longer matches the files ({ <file> => { text } }).
# Returns   : The entries, each with its 'why' (a key of %WHY); one without a base line is not among them.
sub stale_sections
{
    my ( $pdoc, $sources ) = @_;
    my @stale = map { +{ %{$_}, why => _why( $_, $sources->{ $_->{file} }{text} ) } } _entries($pdoc);
    return grep { $_->{why} ne '' && $_->{why} ne 'nobase' } @stale;
}

# Usage     : my $base = _base_of_text($entry, $text, $commit)
# Purpose   : The base line's value for an entry, from the file's text at a commit.
# Returns   : '<commit> <checksum>', or 'new' when the file lacks the heading.
sub _base_of_text
{
    my ( $e, $text, $commit ) = @_;
    my $cur = section_text( $e, $text );
    return defined $cur ? "$commit " . checksum($cur) : 'new';
}

# ------------------------------------------------------------------------------
# Stamping
# ------------------------------------------------------------------------------

# Usage     : my ($rc, $message) = group_docs_stamp($group_plan, 'ARCHITECTURE.md', $text, $commit)
# Purpose   : Gives each entry of a file without a base line one, from the file's text at a commit. Existing
#             base lines are kept; an entry that cannot apply to the file refuses, nothing stamped.
# Returns   : (RETURN_OK, ''); (RETURN_FAIL, $message) naming each such entry, one per line; (RETURN_ERROR,
#             $message) when the plan cannot be read or written.
sub group_docs_stamp
{
    my ( $plan, $key, $text, $commit ) = @_;
    my ( $p_rc, $pdoc ) = -f $plan ? AAPP::Doc::Head->plan_read($plan) : (RETURN_FAIL);
    return _cannot( 'read', $plan ) if $p_rc != RETURN_OK;
    my @entries = _entries( $pdoc, $key );
    my @new     = grep { $_->{base} eq '' } @entries;
    my @bad     = ( _unread($pdoc), _fates( $key, $text, \@entries ) );
    foreach my $e ( grep { $_->{type} eq 'removal' && !defined section_text( $_, $text ) } @new ) {
        my @at = _find( $e, [ _headings( [ _lines($text) ] ) ] );
        push @bad, "$key: '$e->{heading}' " . ( @at > 1 ? "$WHY{ambiguous}; write its heading line exactly." : 'is not in the file; ### Remove names existing sections only.' );
    }
    AAPP::Logger::log_event( 'group', 'docs', { group_id => _group_id($pdoc), action => @bad ? 'stamp_refused' : 'stamp', files => [$key], sections => [ map { $_->{heading} } @entries ] } );
    return ( RETURN_FAIL, join( "\n", @bad ) ) if @bad;
    return ( RETURN_OK, '' ) if !@new;
    require AAPP::Plan;
    my $wrote = 0;
    my ( $rc, $why ) = AAPP::Plan::plan_edit(
        $plan,
        sub {
            my ($fresh) = @_;
            # The base lines stand for the text read above: a plan changed since is not stamped.
            return 0 if $fresh->text() ne $pdoc->text();
            $fresh->set_docs_base( $key, $_->{heading}, _base_of_text( $_, $text, $commit ) ) for @new;
            return $wrote = 1;
        }
    );
    return ( $rc, $why ) if $rc != RETURN_OK;
    return $wrote ? ( RETURN_OK, '' ) : _cannot( 'write', $plan );
}

# Usage     : my @bad = _unread($pdoc)
# Purpose   : The lines under '### Remove' that name no section.
# Returns   : A message for each.
sub _unread
{
    my ($pdoc) = @_;
    my $files = join( ' or ', map {"`$_`"} @AAPP::Doc::Group::DOCS_FILES );
    return map {"### Remove: cannot read '$_'; write '- `<file>` · § <heading with its # marks>', the file $files."} @{ ( $pdoc->docs_removals() )[1] };
}

# Usage     : my @bad = _fates('ARCHITECTURE.md', $text, \@entries)
# Purpose   : One section, one fate: an entry listed twice, a section both taken over and removed, and an
#             entry inside another's section in the file (two removals excepted).
# Returns   : A message for each.
sub _fates
{
    my ( $key, $text, $entries ) = @_;
    my @headings = _headings( [ _lines($text) ] );
    my ( @bad, %seen, @placed );
    foreach my $e ( @{$entries} ) {
        my $other = $seen{ $e->{heading} };
        $seen{ $e->{heading} } //= $e->{type};
        if ( !defined $e->{level} ) {
            push @bad, "$key: a section of the plan starts with '$e->{heading}', not with its heading line.";
        } elsif ( defined $other ) {
            push @bad, "$key: '$e->{heading}' is " . ( $other eq $e->{type} ? 'listed twice.' : 'both taken over and removed; keep one.' );
        } else {
            my @at = _find( $e, \@headings );
            push @placed, { %{$e}, at => $at[0]{at}, end => $at[0]{end} } if @at == 1;
        }
    }
    foreach my $in (@placed) {
        foreach my $out ( grep { $_->{at} < $in->{at} && $in->{at} < $_->{end} } @placed ) {
            next if $in->{type} eq 'removal' && $out->{type} eq 'removal';
            my %does = ( section => 'takes over', removal => 'removes' );
            push @bad, "$key: '$in->{heading}' lies inside '$out->{heading}', which the plan $does{ $out->{type} } whole; keep one of them.";
        }
    }
    return @bad;
}

# ------------------------------------------------------------------------------
# Checking and applying
# ------------------------------------------------------------------------------

# Usage     : my ($rc, $message) = group_docs_check($pdoc, 'ARCHITECTURE.md', $text)
# Purpose   : Whether every entry of a file applies to the file's text; nothing is written.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) naming each entry that does not, one per line.
sub group_docs_check
{
    my ( $pdoc, $key, $text ) = @_;
    my $gid   = _group_id($pdoc);
    my $state = AAPP::Config::plan_state_for_status( $pdoc->header('Status') ) // '';
    $state = AAPP::Config::plan_state_for_status( ( AAPP::Doc::Head::blocked_on_parse( $pdoc->header('Blocked On') ) )[1] ) // '' if $state eq 'blocked';
    my @bad = _unread($pdoc);
    foreach my $e ( _entries( $pdoc, $key ) ) {
        my $why = _why( $e, $text );
        next if $why eq '';
        my $commit = "run 'aapp plan commit $gid \"<what changed>\"'";
        if ( $why eq 'nobase' ) {
            push @bad, "$key: '$e->{heading}' has no base line; $commit.";
        } elsif ( AAPP::Implemented::holds_targets($state) ) {
            push @bad, "$key: '$e->{heading}' $WHY{$why}; run 'aapp group refresh $gid'.";
        } else {
            my $do = $e->{type} eq 'section' ? "update the plan's section" : 'check the removal';
            push @bad, "$key: '$e->{heading}' $WHY{$why}; $do, delete its base line and $commit" . ( $state eq 'frozen' ? ', its status back to 📝 Refining first.' : '.' );
        }
    }
    return @bad ? ( RETURN_FAIL, join( "\n", @bad ) ) : ( RETURN_OK, '' );
}

# Usage     : my ($rc, \@report) = group_docs_apply($group_plan, '.agents/CODEMAP.md', $path)
# Purpose   : Checks every entry of a file, then applies them to the file at $path (created when absent): the
#             removals first, then the sections. Any mismatch refuses, the file unchanged.
# Returns   : (RETURN_OK, ['<what>: <heading>', ...]), what being 'removed', 'already gone', 'replaced',
#             'added' or 'unchanged'; (RETURN_FAIL, $message) naming each mismatch, one per line;
#             (RETURN_ERROR, $message) when a file cannot be read or written.
sub group_docs_apply
{
    my ( $plan, $key, $doc ) = @_;
    my ( $p_rc, $pdoc ) = -f $plan ? AAPP::Doc::Head->plan_read($plan) : (RETURN_FAIL);
    return _cannot( 'read', $plan ) if $p_rc != RETURN_OK;
    my $text    = -e $doc ? ( _read_text($doc) // return _cannot( 'read', $doc ) ) : '';
    my @entries = _entries( $pdoc, $key );
    my %event   = ( group_id => _group_id($pdoc), files => [$key], sections => [ map { $_->{heading} } @entries ] );
    my ( $rc, $why ) = group_docs_check( $pdoc, $key, $text );
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::log_event( 'group', 'docs', { %event, action => 'drift_refused' } );
        return ( $rc, $why );
    }
    return ( RETURN_OK, [] ) if !@entries;
    my @lines = _lines($text);
    my @report;
    foreach my $e ( ( grep { $_->{type} eq 'removal' } @entries ), ( grep { $_->{type} eq 'section' } @entries ) ) {
        my ($at) = _find( $e, [ _headings( \@lines ) ] );
        my @body = @{ $e->{lines} // [] };
        if ( $e->{type} eq 'removal' ) {
            push @report, $at ? "removed: $at->{line}" : "already gone: $e->{heading}";
        } elsif ( !$at ) {
            push @report, "added: $e->{heading}";
            push @lines, @body;
        } elsif ( _trim( _joined( @lines[ $at->{at} .. $at->{end} - 1 ] ) ) eq _trim( _joined(@body) ) ) {
            push @report, "unchanged: $e->{heading}";
            next;
        } else {
            push @report, "replaced: $e->{heading}";
        }
        splice( @lines, $at->{at}, $at->{end} - $at->{at}, @body ) if $at;
    }
    if ( _joined(@lines) ne _joined( _lines($text) ) ) {
        my ( $w_rc, $w_why ) = _write_text( $doc, _joined(@lines) );
        return ( $w_rc, $w_why ) if $w_rc != RETURN_OK;
    }
    AAPP::Logger::log_event( 'group', 'docs', { %event, action => 'apply' } );
    return ( RETURN_OK, \@report );
}

# ------------------------------------------------------------------------------
# Refreshing
# ------------------------------------------------------------------------------

# Usage     : my ($rc, $done) = group_docs_refresh($committed, $pdoc, \%sources, $base_of)
# Purpose   : Brings the entries stale in the committed plan up to date in $pdoc, the plan as it is on disk
#             (not saved here). %sources: { <file> => { text, commit, branch } }; $base_of->($file, $commit)
#             gives a file's text at a commit, or undef.
# Returns   : (RETURN_OK, { settled => [{ file, heading, changed }], waiting => [{ file, heading, text }] });
#             (RETURN_FAIL, $message), $pdoc unchanged, when it differs from the committed plan elsewhere;
#             (RETURN_ERROR, $message) when git cannot merge.
sub group_docs_refresh
{
    my ( $committed, $pdoc, $sources, $base_of ) = @_;
    my $gid   = _group_id($committed);
    my @stale = stale_sections( $committed, $sources );
    my @stray = _stray( $committed, $pdoc, \@stale );
    if (@stray) {
        return ( RETURN_FAIL,
            "Group $gid: its plan has uncommitted changes outside its stale sections: " . join( ', ', @stray ) . ". Undo them; a design change goes through 'aapp amend decision $gid'." );
    }
    my ($before) = $committed->docs_split();
    my %now = map { ( "$_->{file}\0$_->{heading}" => $_ ) } _entries($pdoc);
    my ( @settled, @waiting );
    foreach my $was (@stale) {
        my $key = "$was->{file}\0$was->{heading}";
        my ( $rc, $hint ) = $now{$key} ? _refresh_entry( $pdoc, $now{$key}, $sources->{ $was->{file} }, $gid, $base_of ) : ( RETURN_OK, '' );
        return ( $rc, $hint ) if $rc != RETURN_OK;
        if ( $hint ne '' ) {
            push @waiting, { file => $was->{file}, heading => $was->{heading}, text => "$was->{file}: '$was->{heading}' $hint." };
            next;
        }
        my $after = ( $pdoc->docs_split() )[0]{$key};
        push @settled, { file => $was->{file}, heading => $was->{heading}, changed => !$after || $after->{text} ne $before->{$key}{text} ? 1 : 0 };
    }
    return ( RETURN_OK, { settled => \@settled, waiting => \@waiting } );
}

# Usage     : my ($rc, $hint) = _refresh_entry($pdoc, $entry, \%source, 'P-9', $base_of)
# Purpose   : One stale entry of the plan on disk: conflict markers wait for the person; a deleted base line
#             settles it; else a section is merged with the file's from its base, what a merge cannot
#             decide waiting.
# Returns   : (RETURN_OK, ''), settled; (RETURN_OK, $hint), waiting; (RETURN_ERROR, $message).
sub _refresh_entry
{
    my ( $pdoc, $e, $src, $gid, $base_of ) = @_;
    foreach my $line ( @{ $e->{lines} // [] } ) {
        return ( RETURN_OK, $BY_HAND{conflict} ) if grep { index( $line, $_ ) == 0 } @MARKERS;
    }
    my $fresh = _base_of_text( $e, $src->{text}, $src->{commit} );
    my $why   = _why( { %{$e}, base => $e->{base} eq '' ? $fresh : $e->{base} }, $src->{text} );
    if ( $why eq '' ) {
        # A base line with the file's checksum stays, whichever commit it names.
        my ( $held, $now ) = map { ( AAPP::Doc::Group::base_parse($_) )[1] // $_ } $e->{base}, $fresh;
        $pdoc->set_docs_base( $e->{file}, $e->{heading}, $fresh ) if $held ne $now;
        return ( RETURN_OK, '' );
    }
    return ( RETURN_OK, $BY_HAND{confirm} ) if $why eq 'changed' && $e->{type} eq 'removal';
    return ( RETURN_OK, $BY_HAND{$why} )    if $why ne 'changed';

    my ( $commit, $sum ) = AAPP::Doc::Group::base_parse( $e->{base} );
    my $file = $base_of->( $e->{file}, $commit );
    my $base = defined $file ? section_text( $e, $file ) : undef;
    return ( RETURN_OK, $BY_HAND{unread} ) if !defined $base || checksum($base) ne $sum;
    require AAPP::Git::Tree;
    my @texts = map { _trim($_) . "\n" } _joined( @{ $e->{lines} } ), $base, section_text( $e, $src->{text} );
    my ( $rc, $merged ) = AAPP::Git::Tree::merge_file( @texts, { labels => [ $gid, 'base', $src->{branch} ] } );
    return ( RETURN_ERROR, "Could not merge '$e->{heading}' of $e->{file}: " . AAPP::Git::last_error() ) if $rc != RETURN_OK;
    $pdoc->set_docs_section( $e->{file}, $e->{heading}, [ _lines( $merged->{text} ) ] );
    $pdoc->set_docs_base( $e->{file}, $e->{heading}, $fresh );
    return ( RETURN_OK, $merged->{conflicts} ? $BY_HAND{conflict} : '' );
}

# Usage     : my @where = _stray($committed, $pdoc, \@stale)
# Purpose   : Where the plan on disk differs from the committed one outside its stale entries: the header, a
#             section, or another entry (its text or its base line).
# Returns   : The names of the places.
sub _stray
{
    my ( $committed, $pdoc, $stale ) = @_;
    my @old = $committed->parts_beside_docs();
    my @new = $pdoc->parts_beside_docs();
    my %old = map { @{$_} } @old;
    my %new = map { @{$_} } @new;
    my @where = grep { !defined $old{$_} || !defined $new{$_} || $old{$_} ne $new{$_} } map { $_->[0] } @old, grep { !defined $old{ $_->[0] } } @new;
    if ( !@where && join( "\n", map { $_->[0] } @old ) ne join( "\n", map { $_->[0] } @new ) ) {
        push @where, 'the order of its sections';
    }
    my %allowed = map { ( "$_->{file}\0$_->{heading}" => 1 ) } @{$stale};
    my ( $was, $is ) = map { ( $_->docs_split() )[0] } $committed, $pdoc;
    my %all = ( %{$was}, %{$is} );
    foreach my $key ( grep { !$allowed{$_} } sort keys %all ) {
        my ( $x, $y ) = ( $was->{$key}, $is->{$key} );
        next if $x && $y && $x->{type} eq $y->{type} && $x->{text} eq $y->{text} && $x->{base} eq $y->{base};
        push @where, "'$all{$key}{heading}' of $all{$key}{file}";
    }
    return @where;
}

# ------------------------------------------------------------------------------
# Texts and files
# ------------------------------------------------------------------------------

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

# Usage     : my $text = _joined(@lines)
# Purpose   : Lines without their newlines as one text, each ended by a newline.
# Returns   : The text.
sub _joined
{
    my (@lines) = @_;
    return join( '', map {"$_\n"} @lines );
}

# Usage     : my $gid = _group_id($pdoc)
# Purpose   : The group plan's id.
# Returns   : 'P-<n>', or '' when the plan names none.
sub _group_id
{
    my ($pdoc) = @_;
    return ( $pdoc->header('Plan ID') // '' ) =~ s/\s.*//r;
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
