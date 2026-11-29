package AAPP::Runner::Note::Stage;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Path ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::Paths        ();
use AAPP::Runner       ();
use AAPP::Runner::Note ();
use AAPP::Util         ();

# 'stage ( msg "<msg>" | msg-file <path> ) [ text "<text>" ] [ agent <A> vendor <V> model <M> ]'
our %SPEC = (
    verb     => 'note stage',
    targets  => [],
    keywords => { msg => 'optional', 'msg-file' => 'optional', text => 'optional', agent => 'optional', vendor => 'optional', model => 'optional' },
    texts    => 0,
);

# The identity keywords, given together or not at all, and their trailer names.
our @IDENTITY = qw(agent vendor model);
our %TRAILER  = ( agent => 'AI-Agent', vendor => 'AI-Vendor', model => 'AI-Model' );

# The refusal when the planned commit message is missing.
our $NEEDS_MESSAGE = "A planned commit message is required to key the staged note buffer: msg \"<msg>\" or msg-file <path>; see 'aapp help note'";

# Usage     : AAPP::Runner::Note::Stage->run( ( 'msg', $message | 'msg-file', $path ), [ 'text', $text ], [ 'agent', $a, 'vendor', $v, 'model', $m ] )
# Purpose   : 'aapp note stage': writes the note buffer the next commit with that message attaches: an AI
#             trace in refs/notes/ai when the identity is given, else a general note. Without 'text'
#             the note is the identity alone, or the text read from a piped STDIN.
# Returns   : The result: msg_sha, ref, buffer; a refusal.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        my $named = grep { $_ eq 'msg' || $_ eq 'msg-file' } @args;
        return AAPP::Runner::refusal( $named ? $parsed : "$parsed. $NEEDS_MESSAGE" );
    }
    my %kw = %{ $parsed->{keywords} };
    if ( exists $kw{msg} && exists $kw{'msg-file'} ) {
        return AAPP::Runner::refusal("msg and msg-file are one choice: give one; see 'aapp help note'");
    }
    my $given = grep { exists $kw{$_} } @IDENTITY;
    if ( $given && $given != @IDENTITY ) {
        return AAPP::Runner::refusal("agent, vendor and model come together; see 'aapp help note'");
    }
    my ( $m_rc, $message ) = message( \%kw );
    if ( $m_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($message);
    }
    AAPP::Runner::Note::ensure_setup();
    my $hash = AAPP::Runner::Note::strip_hash($message);
    my $text = $kw{text} // '';
    if ( $text eq '' && !-t STDIN ) {
        $text = do { local $/; <STDIN> } // '';
        $text =~ s/\n+\z//;
    }
    my ( $ref, $body ) = ( 'refs/notes/commits', '' );
    if ($given) {
        $ref  = 'refs/notes/ai';
        $body = "X-AAPP-Ref: refs/notes/ai\n" . join( "\n", map {"$TRAILER{$_}: $kw{$_}"} @IDENTITY ) . ( $text ne '' ? "\n\n$text" : '' );
    } else {
        $body = "X-AAPP-Ref: refs/notes/commits\n$text";
    }
    my $dir = AAPP::Paths::resolve()->{git_dir};
    File::Path::make_path($dir) if defined $dir && !-d $dir;
    my $buffer = "$dir/aapp_pending_note.$hash";
    my $fh;
    if ( !open( $fh, '>:encoding(UTF-8)', $buffer ) ) {
        return { rc => RETURN_ERROR, message => "Cannot write $buffer: $!", data => {}, notices => [] };
    }
    print {$fh} "$body\n";
    if ( !close($fh) ) {
        return { rc => RETURN_ERROR, message => "Cannot write $buffer: $!", data => {}, notices => [] };
    }
    AAPP::Runner::Note::observed( 'stage', msg_sha => $hash, buffer_path => $buffer, ref => $ref );
    my $said = join( "\n", "✅ Staged note buffer for message SHA-256 ($hash):", "   Target Ref : $ref", "   Buffer File: $buffer",
        '   Next commit matching this message will automatically attach this note.' );
    return { rc => RETURN_OK, message => $said, data => { msg_sha => $hash, ref => $ref, buffer => $buffer }, notices => [] };
}

# Usage     : my ($rc, $message) = message(\%keywords)
# Purpose   : The planned commit message: 'msg', or the text of the 'msg-file' file without its final
#             newlines.
# Returns   : (RETURN_OK, $message), or (RETURN_FAIL, the refusal).
sub message
{
    my ($kw) = @_;
    if ( exists $kw->{msg} ) {
        return ( RETURN_OK, $kw->{msg} );
    }
    my $path = $kw->{'msg-file'} // '';
    if ( $path eq '' ) {
        return ( RETURN_FAIL, $NEEDS_MESSAGE );
    }
    my $mf;
    if ( !-f $path || !open( $mf, '<:encoding(UTF-8)', $path ) ) {
        return ( RETURN_FAIL, "msg-file '$path' cannot be read; see 'aapp help note'" );
    }
    my $text = do { local $/; <$mf> } =~ s/\n+\z//r;
    close($mf);
    return ( RETURN_OK, $text );
}

1;
