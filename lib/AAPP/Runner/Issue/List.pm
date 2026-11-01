package AAPP::Runner::Issue::List;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Spec ();
use File::Temp ();
use IO::Handle ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR ISSUE_LIST_DEFAULT_CAP);
use AAPP::Issue  ();
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Output ();
use AAPP::Runner ();
use AAPP::State  ();

our $USAGE   = 'aapp issue list [<n> | all] [confirm] [json] | list note <num>';
our $COMMAND = 'issue list';

# Usage     : AAPP::Runner::Issue::List->run([<n> | all], [confirm], [note <num>])
# Purpose   : 'aapp issue list': brings the issues up from a tracker that lists them, then shows every
#             active issue (the ledger's order, then those staged offline; this branch's first once any
#             names one), at most <n> (default 20; `all`). `note <num>` shows one with its description and
#             notes. With the global `json`, one document on stdout; every refusal is its error document.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after the refusal.
sub run
{
    my ( $class, @args ) = @_;
    # With json anywhere among the tokens, every refusal is the error document.
    my $json = $AAPP::Runner::global_json || grep { $_ eq 'json' } @args;
    my ( $cap, $confirm, $note ) = ( ISSUE_LIST_DEFAULT_CAP, 0, undef );
    while (@args) {
        my $token = shift(@args);
        if ( $token eq 'all' ) {
            $cap = 0;
        } elsif ( $token eq 'confirm' ) {
            $confirm = 1;
        } elsif ( $token eq 'json' ) {
            $json = 1;
        } elsif ( $token eq 'note' ) {
            if ( !@args ) {
                return _refuse( $json, "'note' needs an issue. Usage: $USAGE" );
            }
            $note = AAPP::State::issue_id_body( shift(@args) );
            if ( !defined $note ) {
                return RETURN_FAIL;
            }
        } elsif ( $token =~ /^[0-9]+$/ ) {
            $cap = $token;
        } else {
            return _refuse( $json, "Usage: $USAGE" );
        }
    }
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return _refuse( $json, ".plans directory not found. Run 'aapp init'." );
    }
    if ( defined $note ) {
        return _show_note($note);
    }
    if ($json) {
        return _json( $cap, $confirm );
    }
    my ( $w_rc, $width ) = AAPP::Output::out_width();
    if ( $w_rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( AAPP::Issue::issue_sync( 1, $confirm ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my @recs = _records(1);
    if ( !@recs ) {
        print STDOUT "  (No open issues in ISSUES.md)\n";
        return RETURN_OK;
    }
    my $total = @recs;
    if ( $cap && $total > $cap ) {
        splice( @recs, $cap );
    }
    print STDOUT map {"$_\n"} AAPP::Output::issue_render_terminal( \@recs, $width, 0 );
    if ( $cap && $total > $cap ) {
        print STDOUT '  … ' . ( $total - $cap ) . " more (aapp issue list all)\n";
    }
    return RETURN_OK;
}

# Usage     : my @recs = _records($fill)
# Purpose   : The active issues as records, this branch's first once any names a branch.
# Returns   : List of hash refs.
sub _records
{
    my ($fill) = @_;
    my @recs = AAPP::State::issue_records();
    return AAPP::State::records_by_branch( \@recs, AAPP::Issue::issue_view_branch(), AAPP::Issue::issue_dev_branch(), $fill );
}

# Usage     : my $rc = _show_note($n)
# Purpose   : One issue's row, what the tracker calls it, and its description and notes as `fix` hands them over.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line when it is not active.
sub _show_note
{
    my ($n) = @_;
    my $row = AAPP::State::ledger_row($n);
    if ( !defined $row ) {
        AAPP::Logger::print_msg( 'ERROR', "#$n is not an active issue in ISSUES.md." );
        return RETURN_FAIL;
    }
    my ( $name, $url, $release ) = AAPP::Issue::issue_meta($n);
    my $named = join( ' ', grep { $_ ne '' } $name, $url, $release ne '' ? "($release)" : '' );
    print STDOUT $row . ( $named ne '' ? "  · $named" : '' ) . "\n";
    AAPP::Issue::show_text( $n, '', $url );
    return RETURN_OK;
}

# Usage     : my $rc = _json($cap, $confirm)
# Purpose   : The JSON document: the envelope (what the sync said as notices), the issues, shown and
#             total. The sync never waits for an answer; its refusal is the error document.
# Returns   : RETURN_OK, or RETURN_FAIL after the error document.
sub _json
{
    my ( $cap, $confirm ) = @_;
    my $said = '';
    my $rc;
    {
        open( my $null_in, '<', File::Spec->devnull );
        local *STDIN = $null_in;
        $rc = _capture( \$said, sub { AAPP::Issue::issue_sync( 1, $confirm ) } );
    }
    if ( $rc != RETURN_OK ) {
        return _refuse( 1, $said );
    }
    my @recs  = _records(0);
    my $total = @recs;
    if ( $cap && $total > $cap ) {
        splice( @recs, $cap );
    }
    my ( $e_rc, @envelope ) = AAPP::JSON::envelope_pairs( $COMMAND, AAPP::JSON::notices_json( AAPP::JSON::remarks( 'issues', $said ) ) );
    if ( $e_rc != RETURN_OK ) {
        return _refuse( 1, 'The JSON envelope could not be built.' );
    }
    print STDOUT AAPP::JSON::pretty( AAPP::JSON::json_obj(
        @envelope,
        issues => AAPP::Output::issue_render_json( \@recs ),
        shown  => scalar(@recs),
        total  => $total,
    ) ), "\n";
    return RETURN_OK;
}

# Usage     : my @r = _capture(\$text, sub { ... })
# Purpose   : Runs the code with what it and its child processes print (stdout and stderr) kept in $text
#             instead; the handles and their layers are put back afterwards.
# Returns   : What the code returns.
sub _capture
{
    my ( $text, $code ) = @_;
    my $tmp = File::Temp->new();
    my @saved;
    foreach my $h ( \*STDOUT, \*STDERR ) {
        my $utf8 = grep { $_ eq 'utf8' } PerlIO::get_layers($h);
        open( my $copy, '>&', $h ) or return $code->();
        push @saved, [ $h, $copy, $utf8 ];
        open( $h, '>>:encoding(UTF-8)', $tmp->filename );
        $h->autoflush(1);
    }
    my @r = eval { $code->() };
    my $err = $@;
    foreach my $s (@saved) {
        my ( $h, $copy, $utf8 ) = @{$s};
        open( $h, '>&', $copy );
        binmode( $h, ':utf8' ) if $utf8;
    }
    die $err if $err;
    open( my $fh, '<:encoding(UTF-8)', $tmp->filename );
    ${$text} = do { local $/; <$fh> } // '';
    close($fh);
    return wantarray ? @r : $r[0];
}

# Usage     : my $rc = _refuse($json, $message)
# Purpose   : A refusal: the [ ERROR ] line, or with json the error document on stdout and the message on stderr.
# Returns   : RETURN_FAIL.
sub _refuse
{
    my ( $json, $message ) = @_;
    if ($json) {
        print STDERR "$message\n";
        print STDOUT AAPP::JSON::error_document( $COMMAND, $message ), "\n";
        return RETURN_FAIL;
    }
    AAPP::Logger::print_msg( 'ERROR', $message );
    return RETURN_FAIL;
}

1;
