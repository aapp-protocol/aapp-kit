package AAPP::Runner::Issue::List;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Spec ();
use File::Temp ();
use IO::Handle ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL ISSUE_LIST_DEFAULT_CAP);
use AAPP::Issue  ();
use AAPP::JSON   ();
use AAPP::Output ();
use AAPP::Runner ();
use AAPP::Runner::Issue ();
use AAPP::State  ();
use AAPP::Util   ();

# 'list [ <n> | all ] [ confirm ]' and 'list note <num>'.
our %SPEC = (
    verb    => 'issue list',
    targets => [ { name => 'n', count => 'optional', check => sub { return $_[0] =~ /^(?:[0-9]+|all)\z/ ? 1 : 0; } } ],
    tokens  => ['confirm'],
    texts   => 0,
);
our %SPEC_NOTE = (
    verb    => 'issue list',
    targets => [ { name => 'note', count => 'one', check => sub { return $_[0] eq 'note' ? 1 : 0; } }, $AAPP::Runner::Issue::ISSUE ],
    texts   => 0,
);

# Usage     : AAPP::Runner::Issue::List->run([<n> | all], [confirm]) / ->run('note', $num)
# Purpose   : 'aapp issue list': brings the issues up from a tracker that lists them, then shows every
#             active issue (the ledger's order, then those staged offline; this branch's first once any
#             names one), at most <n> (default 20; `all`). `note <num>` shows one with its description and
#             notes. As text the list is printed; under json the renderer prints the document.
# Returns   : The result: shown, total and issues (the listing), or the issue (note); a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my $is_note = @args && $args[0] eq 'note';
    my ( $rc, $parsed ) = AAPP::Util::args_read( $is_note ? \%SPEC_NOTE : \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return AAPP::Runner::refusal(".plans directory not found. Run 'aapp init'.");
    }
    if ($is_note) {
        return _show_note( AAPP::State::issue_id_body( $parsed->{targets}[1] ) );
    }
    my $given = $parsed->{targets}[0];
    my $cap   = !defined $given ? ISSUE_LIST_DEFAULT_CAP : $given eq 'all' ? 0 : $given;
    my $confirm = $parsed->{tokens}{confirm} ? 1 : 0;
    if ($AAPP::Runner::global_json) {
        return _json( $cap, $confirm );
    }
    my ( $w_rc, $width ) = AAPP::Output::out_width();
    if ( $w_rc != RETURN_OK ) {
        return { rc => RETURN_FAIL, message => '', data => {}, notices => [] };
    }
    if ( AAPP::Issue::issue_sync( 1, $confirm ) != RETURN_OK ) {
        return { rc => RETURN_FAIL, message => '', data => {}, notices => [] };
    }
    my @recs  = _records(1);
    my $total = @recs;
    if ( !@recs ) {
        print STDOUT "  (No open issues in ISSUES.md)\n";
        return _listed( [], 0 );
    }
    if ( $cap && $total > $cap ) {
        splice( @recs, $cap );
    }
    print STDOUT map {"$_\n"} AAPP::Output::issue_render_terminal( \@recs, $width, 0 );
    if ( $cap && $total > $cap ) {
        print STDOUT '  … ' . ( $total - $cap ) . " more (aapp issue list all)\n";
    }
    return _listed( \@recs, $total );
}

# Usage     : my $result = _listed(\@recs, $total [, @notices])
# Purpose   : The listing as a result: issues (the records as docs/reference/08-output-json.md has them),
#             shown and total, in that order.
# Returns   : The result.
sub _listed
{
    my ( $recs, $total, @notices ) = @_;
    my ( undef, $issues ) = AAPP::JSON::decode( AAPP::Output::issue_render_json($recs) );
    my %data;
    AAPP::JSON::set_key( \%data, issues => $issues // [] );
    AAPP::JSON::set_key( \%data, shown  => scalar( @{$recs} ) );
    AAPP::JSON::set_key( \%data, total  => $total );
    return { rc => RETURN_OK, message => '', data => \%data, notices => \@notices };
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

# Usage     : my $result = _show_note($n)
# Purpose   : One issue's row, what the tracker calls it, and its description and notes as `fix` hands them over.
# Returns   : The result: the issue's id; a refusal when it is not active.
sub _show_note
{
    my ($n) = @_;
    my $row = AAPP::State::ledger_row($n);
    if ( !defined $row ) {
        return AAPP::Runner::refusal("#$n is not an active issue in ISSUES.md.");
    }
    my ( $name, $url, $release ) = AAPP::Issue::issue_meta($n);
    my $named = join( ' ', grep { $_ ne '' } $name, $url, $release ne '' ? "($release)" : '' );
    print STDOUT $row . ( $named ne '' ? "  · $named" : '' ) . "\n";
    AAPP::Issue::show_text( $n, '', $url );
    return { rc => RETURN_OK, message => '', data => { id => "#$n" }, notices => [] };
}

# Usage     : my $result = _json($cap, $confirm)
# Purpose   : The listing for the JSON document: what the sync said as notices, the issues, shown and
#             total. The sync never waits for an answer; its refusal is the error document's message.
# Returns   : The result, or a refusal.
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
        return AAPP::Runner::refusal($said);
    }
    my @recs  = _records(0);
    my $total = @recs;
    if ( $cap && $total > $cap ) {
        splice( @recs, $cap );
    }
    return _listed( \@recs, $total, AAPP::JSON::remarks( 'issues', $said ) );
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

1;
