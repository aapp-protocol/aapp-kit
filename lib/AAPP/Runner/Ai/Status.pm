package AAPP::Runner::Ai::Status;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK DEFAULT_SUBJECT_MAX_LEN);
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
    my ( undef, $max ) = AAPP::Config::get_int( 'aapp.subjectMaxLen', DEFAULT_SUBJECT_MAX_LEN );
    $data->{subject_max_len} = $max // DEFAULT_SUBJECT_MAX_LEN;
    $data->{pending} = [];
    my $dir = AAPP::Paths::resolve()->{git_dir};
    foreach my $pn ( defined $dir && -d $dir ? sort glob("$dir/aapp_pending_note.*") : () ) {
        my $mtime = ( stat($pn) )[9];
        push @{ $data->{pending} }, { hash => File::Basename::basename($pn) =~ s/^aapp_pending_note\.//r, age_minutes => defined $mtime && $mtime > 0 ? int( ( time() - $mtime ) / 60 ) : -1 };
    }
    if ( !$AAPP::Runner::global_json ) {
        print_status($data);
    }
    AAPP::Logger::log_event( 'ai', 'status', { mode => $data->{mode}, ai_notes => $data->{ai_notes}, credits_updated => 0 } );
    return { rc => RETURN_OK, message => '', data => $data, notices => [] };
}

# Usage     : print_status($data)
# Purpose   : The status block as text.
# Returns   : 1
sub print_status
{
    my ($data) = @_;
    print map {"$_\n"} (
        '🤖 AAPP AI Attribution Policy Status',
        '============================================================',
        "  Commit Trailers   : $data->{mode} (aapp.aiAttribution)",
        '  Trailers Policy   : ' . ( $POLICY{ $data->{mode} } // 'Disabled (pure human authoring)' ),
        "  AI Git Notes      : $data->{ai_notes} (aapp.aiNotes)",
        "  Max Subject Length: $data->{subject_max_len} chars (aapp.subjectMaxLen)",
        "  Credits Footer    : $data->{credits} (aapp.aiCredits)",
        '',
        '📝 Pending Note Buffers (' . scalar( @{ $data->{pending} } ) . '):',
        ( @{ $data->{pending} } ? () : '  (no pending note buffers)' ),
        map { "  • Hash: $_->{hash} (" . ( $_->{age_minutes} >= 0 ? "$_->{age_minutes}m ago" : 'unknown' ) . ')' } @{ $data->{pending} }
    );
    return 1;
}

1;
