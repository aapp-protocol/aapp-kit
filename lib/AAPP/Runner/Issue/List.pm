package AAPP::Runner::Issue::List;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Spec ();
use AAPP::Constants qw(RETURN_OK ISSUE_LIST_DEFAULT_CAP);
use AAPP::Issue  ();
use AAPP::JSON   ();
use AAPP::Ledger::IssueQueue ();
use AAPP::Output ();
use AAPP::Paths  ();
use AAPP::Runner ();
use AAPP::Runner::Issue ();
use AAPP::State  ();
use AAPP::Util   ();

# 'list [ <n> | all | queue ] [ confirm ]' and 'list note <num>'.
our %SPEC = (
    verb    => 'issue list',
    targets => [ { name => 'n', count => 'optional', check => sub { return $_[0] =~ /^(?:[0-9]+|all|queue)\z/ ? 1 : 0; } } ],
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
#             names one), at most <n> (default 20; `all`); `queue` lists the work queue. `note <num>` shows one with its description and
#             notes. As text the list is printed; under json the renderer prints the document.
# Returns   : The result: shown, total and issues (the listing), or the issue (note); a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my $is_note = @args && $args[0] eq 'note';
    my @caps    = grep {/^(?:[0-9]+|all|queue)\z/} @args;
    if ( !$is_note && @caps > 1 ) {
        return AAPP::Runner::refusal( "'aapp issue list' takes one of <n>, all or queue; given: " . join( ', ', @caps ) . '.' );
    }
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
    my $confirm = $parsed->{tokens}{confirm} ? 1 : 0;
    if ( defined $given && $given eq 'queue' ) {
        return _queue($confirm);
    }
    my $cap = !defined $given ? ISSUE_LIST_DEFAULT_CAP : $given eq 'all' ? 0 : $given;
    if ($AAPP::Runner::global_json) {
        return _json( $cap, $confirm );
    }
    my ( $w_rc, $width ) = AAPP::Output::out_width();
    if ( $w_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($width);
    }
    my ( $s_rc, $s_why ) = _sync($confirm);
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
    my ( $rc, $why ) = _sync($confirm);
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

# Usage     : my ( $rc, $why ) = _sync($confirm)
# Purpose   : Brings the issues up from a tracker that lists them; under json it never waits for an
#             answer (stdin is the null device).
# Returns   : (RETURN_OK, '') or (rc, message).
sub _sync
{
    my ($confirm) = @_;
    if ( !$AAPP::Runner::global_json ) {
        return AAPP::Issue::issue_sync( 1, $confirm );
    }
    open( my $null_in, '<', File::Spec->devnull );
    local *STDIN = $null_in;
    return AAPP::Issue::issue_sync( 1, $confirm );
}

# Usage     : my $result = _queue($confirm)
# Purpose   : 'aapp issue list queue': the work queue as the file orders it: the Plan Blockers (once per
#             plan blocked), then the levels top to bottom, each issue in the listing's layout.
# Returns   : The result: blockers and levels; a refusal on error.
sub _queue
{
    my ($confirm) = @_;
    my $width = 0;
    if ( !$AAPP::Runner::global_json ) {
        my $w_rc;
        ( $w_rc, $width ) = AAPP::Output::out_width();
        return AAPP::Runner::refusal($width) if $w_rc != RETURN_OK;
    }
    my ( $s_rc, $s_why ) = _sync($confirm);
    if ( $s_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($s_why);
    }
    my $file     = AAPP::Paths::issues_queue();
    my @blockers = defined $file ? AAPP::Ledger::IssueQueue::blockers($file) : ();
    my @queued   = AAPP::Issue::queue_entries();
    my %rec      = map { ( $_->{id} => $_ ) } AAPP::Issue::issue_records( map { $_->{id} } @blockers, @queued );
    my ( @view, %data, @b_json, @l_json );
    push @view, '🗺️ Issue work queue', $AAPP::Ledger::IssueQueue::BLOCKERS;
    my @b_recs;
    foreach my $b (@blockers) {
        my $r = $rec{"#$b->{id}"} // next;
        push @b_recs, { %{$r}, blocks => $b->{plan} };
        my %j;
        AAPP::JSON::set_key( \%j, plan  => $b->{plan} );
        AAPP::JSON::set_key( \%j, issue => _issue_json( $b_recs[-1] ) );
        push @b_json, \%j;
    }
    push @view, @b_recs ? AAPP::Output::issue_render_terminal( \@b_recs, $width, 0 ) : '  (none)';
    foreach my $level (@AAPP::Ledger::IssueQueue::LEVELS) {
        my @recs = grep {defined} map { $rec{"#$_->{id}"} } grep { $_->{level} eq $level } @queued;
        push @view, $AAPP::Ledger::IssueQueue::HEADING{$level}, @recs ? AAPP::Output::issue_render_terminal( \@recs, $width, 0 ) : '  (none)';
        my %j;
        AAPP::JSON::set_key( \%j, level  => $level );
        AAPP::JSON::set_key( \%j, issues => [ map { _issue_json($_) } @recs ] );
        push @l_json, \%j;
    }
    AAPP::JSON::set_key( \%data, blockers => \@b_json );
    AAPP::JSON::set_key( \%data, levels   => \@l_json );
    return { rc => RETURN_OK, message => '', data => \%data, view => \@view };
}

# Usage     : my $issue = _issue_json($record)
# Purpose   : One record as the 'issue' object of 'aapp issue list json' (AAPP::Output::issue_render_json).
# Returns   : Hash ref.
sub _issue_json
{
    my ($r) = @_;
    my ( undef, $list ) = AAPP::JSON::decode( AAPP::Output::issue_render_json( [$r] ) );
    return ( $list // [] )->[0];
}

1;
