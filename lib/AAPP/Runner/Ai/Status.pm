package AAPP::Runner::Ai::Status;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN DEFAULT_SUBJECT_MAX_LEN);
use AAPP::JSON       ();
use AAPP::Logger     ();
use AAPP::Paths      ();
use AAPP::Runner     ();
use AAPP::Runner::Ai ();

# The policy line of each attribution mode.
our %POLICY = (
    lax    => 'Public semantic trailers when present (human-friendly default)',
    strict => 'Strict public emailless trailers required on every commit',
    notes  => 'Local-first / private (human-only commit messages)',
);

# Usage     : AAPP::Runner::Ai::Status->run()
# Purpose   : 'aapp ai status': the attribution mode, the notes and credits switches, the subject limit and
#             the pending note buffers; as text, the status block.
# Returns   : The result: mode, ai_notes, credits, subject_max_len, pending (each hash, age_minutes); a
#             refusal for an argument.
sub run
{
    my ( $class, @args ) = @_;
    my $refused = AAPP::Runner::Ai::no_arguments( 'ai status', @args );
    return $refused if defined $refused;
    my $data = AAPP::Runner::Ai::settings();
    my ( $m_rc, $max ) = AAPP::Config::get_int( 'aapp.subjectMaxLen', DEFAULT_SUBJECT_MAX_LEN );
    if ( $m_rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, $max, 1 );
        $max = DEFAULT_SUBJECT_MAX_LEN;
    }
    AAPP::JSON::set_key( $data, subject_max_len => $max + 0 );
    AAPP::JSON::set_key( $data, pending         => [] );
    my $dir = AAPP::Paths::resolve()->{git_dir};
    foreach my $pn ( defined $dir && -d $dir ? sort glob("$dir/aapp_pending_note.*") : () ) {
        my $mtime = ( stat($pn) )[9];
        push @{ $data->{pending} }, { hash => File::Basename::basename($pn) =~ s/^aapp_pending_note\.//r, age_minutes => defined $mtime && $mtime > 0 ? int( ( time() - $mtime ) / 60 ) : -1 };
    }
    AAPP::Logger::log_event( 'ai', 'status', { mode => $data->{mode}, ai_notes => $data->{ai_notes} ? 'true' : 'false', credits_updated => 0 } );
    return { rc => $m_rc == RETURN_OK ? RETURN_OK : RETURN_WARN, message => '', data => $data, view => [ status_view($data) ] };
}

# Usage     : my @lines = status_view($data)
# Purpose   : The status block as text.
# Returns   : The view's lines.
sub status_view
{
    my ($data) = @_;
    return (
        '🤖 AAPP AI Attribution Policy Status',
        '============================================================',
        "  Commit Trailers   : $data->{mode} (aapp.aiAttribution)",
        '  Trailers Policy   : ' . ( $POLICY{ $data->{mode} } // 'Disabled (pure human authoring)' ),
        '  AI Git Notes      : ' . ( $data->{ai_notes} ? 'true' : 'false' ) . ' (aapp.aiNotes)',
        '  Max Subject Length: ' . ( $data->{subject_max_len} + 0 ) . ' chars (aapp.subjectMaxLen)',
        '  Credits Footer    : ' . ( $data->{credits} ? 'true' : 'false' ) . ' (aapp.aiCredits)',
        '',
        '📝 Pending Note Buffers (' . scalar( @{ $data->{pending} } ) . '):',
        ( @{ $data->{pending} } ? () : '  (no pending note buffers)' ),
        map { "  • Hash: $_->{hash} (" . ( $_->{age_minutes} >= 0 ? "$_->{age_minutes}m ago" : 'unknown' ) . ')' } @{ $data->{pending} }
    );
}

1;
