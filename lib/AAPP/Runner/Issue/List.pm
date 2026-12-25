package AAPP::Runner::Issue::List;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Spec ();
use AAPP::Constants qw(RETURN_OK ISSUE_LIST_DEFAULT_CAP);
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
        my ( $b_rc, $n ) = AAPP::IssueId::issue_id_body( $parsed->{targets}[1] );
        if ( $b_rc != RETURN_OK ) {
            return AAPP::Runner::refusal($n);
        }
        return _show_note($n);
    }
    my $given = $parsed->{targets}[0];
    my $cap   = !defined $given ? ISSUE_LIST_DEFAULT_CAP : $given eq 'all' ? 0 : $given;
    my $confirm = $parsed->{tokens}{confirm} ? 1 : 0;
    if ($AAPP::Runner::global_json) {
        return _json( $cap, $confirm );
    }
    my ( $w_rc, $width ) = AAPP::Output::out_width();
    if ( $w_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($width);
    }
    my ( $s_rc, $s_why ) = AAPP::Issue::issue_sync( 1, $confirm );
    if ( $s_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($s_why);
    }
    my @recs  = _records(1);
    my $total = @recs;
    if ( !@recs ) {
        return _listed( [], 0, ['  (No open issues in ISSUES.md)'] );
    }
    if ( $cap && $total > $cap ) {
        splice( @recs, $cap );
    }
    my @view = AAPP::Output::issue_render_terminal( \@recs, $width, 0 );
    if ( $cap && $total > $cap ) {
        push @view, '  … ' . ( $total - $cap ) . ' more (aapp issue list all)';
    }
    return _listed( \@recs, $total, \@view );
}

# Usage     : my $result = _listed(\@recs, $total, \@view)
# Purpose   : The listing as a result: issues (the records as docs/reference/08-output-json.md has them),
#             shown and total, in that order; the view, the listing as text.
# Returns   : The result.
sub _listed
{
    my ( $recs, $total, $view ) = @_;
    my ( undef, $issues ) = AAPP::JSON::decode( AAPP::Output::issue_render_json($recs) );
    my %data;
    AAPP::JSON::set_key( \%data, issues => $issues // [] );
    AAPP::JSON::set_key( \%data, shown  => scalar( @{$recs} ) );
    AAPP::JSON::set_key( \%data, total  => $total );
    return { rc => RETURN_OK, message => '', data => \%data, view => $view // [] };
}

# Usage     : my @recs = _records($fill)
# Purpose   : The active issues as records, this branch's first once any names a branch.
# Returns   : List of hash refs.
sub _records
{
    my ($fill) = @_;
    my @recs = AAPP::Issue::issue_records();
    return AAPP::Issue::records_by_branch( \@recs, AAPP::Issue::issue_view_branch(), AAPP::Issue::issue_dev_branch(), $fill );
}

# Usage     : my $result = _show_note($n)
# Purpose   : One issue's row, what the tracker calls it, and its description and notes as `fix` hands them over.
# Returns   : The result: the issue's id; a refusal when it is not active.
sub _show_note
{
    my ($n) = @_;
    my $issue = AAPP::Issue::issue_row($n);
    if ( !defined $issue ) {
        return AAPP::Runner::refusal("#$n is not an active issue in ISSUES.md.");
    }
    my ( $name, $url, $release ) = AAPP::Issue::issue_meta($n);
    my $named = join( ' ', grep { $_ ne '' } $name, $url, $release ne '' ? "($release)" : '' );
    my @view  = ( AAPP::Issue::issue_line($issue) . ( $named ne '' ? "  · $named" : '' ), AAPP::Issue::text_view( $n, '', $url ) );
    return { rc => RETURN_OK, message => '', data => { id => "#$n" }, view => \@view };
}

# Usage     : my $result = _json($cap, $confirm)
# Purpose   : The listing for the JSON document: the issues, shown and total. The sync never waits for an
#             answer (its step lines go to stderr); its refusal is the error document's message.
# Returns   : The result, or a refusal.
sub _json
{
    my ( $cap, $confirm ) = @_;
    my ( $rc, $why );
    {
        open( my $null_in, '<', File::Spec->devnull );
        local *STDIN = $null_in;
        ( $rc, $why ) = AAPP::Issue::issue_sync( 1, $confirm );
    }
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($why);
    }
    my @recs  = _records(0);
    my $total = @recs;
    if ( $cap && $total > $cap ) {
        splice( @recs, $cap );
    }
    return _listed( \@recs, $total );
}

1;
