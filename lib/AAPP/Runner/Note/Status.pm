package AAPP::Runner::Note::Status;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Paths        ();
use AAPP::Runner       ();
use AAPP::Runner::Note ();
use AAPP::Util         ();

# 'status'
our %SPEC = (
    verb    => 'note status',
    targets => [],
    texts   => 0,
);

# Usage     : AAPP::Runner::Note::Status->run()
# Purpose   : 'aapp note status': the notes remote, merge strategies, rewrite settings, the audit guard's
#             findings and the staged buffers; as text, the status block. An enforcing guard with
#             findings refuses.
# Returns   : The result: remote, guard, merge_strategies, rewrite_refs, rewrite_mode, findings, pending;
#             a refusal for an argument or an enforce violation.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    AAPP::Runner::Note::ensure_setup();
    my $data = notes_state();
    if ( @{ $data->{findings} } && $data->{guard} eq 'enforce' ) {
        return { rc => RETURN_FAIL, message => 'Audit Guard: ENFORCE Violation: ' . join( ' ', @{ $data->{findings} } ), data => $data, notices => [] };
    }
    if ( !$AAPP::Runner::global_json ) {
        print_state($data);
    }
    AAPP::Runner::Note::observed( 'status', remote => $data->{remote} );
    return { rc => RETURN_OK, message => '', data => $data, notices => [] };
}

# Usage     : my $data = notes_state()
# Purpose   : The notes settings as git and the kit hold them, the lossy ones as findings, and the staged
#             note buffers (each its message hash and kind).
# Returns   : { remote, guard, merge_strategies, rewrite_refs, rewrite_mode, findings, pending }
sub notes_state
{
    my $am   = AAPP::Runner::Note::merge_strategy( 'ai', 'union' );
    my @refs = AAPP::Runner::Note::git_config_all('notes.rewriteRef');
    my $mode = AAPP::Runner::Note::git_config('notes.rewriteMode') // 'concatenate (git default)';
    my @findings;
    push @findings, "Lossy merge strategy for refs/notes/ai: '$am' (may drop audit records or scramble headers)." if $am =~ /^(?:ours|theirs|cat_sort_uniq)$/;
    push @findings, "Lossy rewriteMode: '$mode' (will lose historical notes on amend/rebase)." if $mode eq 'ignore' || $mode eq 'overwrite';
    my %listed = map { $_ => 1 } @refs;
    push @findings, map {"$_ is missing from notes.rewriteRef (amends will drop its notes)."} grep { !$listed{$_} } AAPP::Runner::Note::local_refs();
    my $env = $ENV{GIT_NOTES_REWRITE_MODE} // '';
    push @findings, "Environment override GIT_NOTES_REWRITE_MODE='$env' is lossy." if $env ne '' && $env ne 'concatenate';
    my $dir = AAPP::Paths::resolve()->{git_dir};
    my @pending;
    foreach my $pf ( defined $dir && -d $dir ? sort glob("$dir/aapp_pending_note.*") : () ) {
        my $kind = 'General';
        if ( open( my $in, '<:encoding(UTF-8)', $pf ) ) {
            $kind = 'AI Trace' if grep {/^AI-Agent:/} <$in>;
            close($in);
        }
        push @pending, { hash => $pf =~ s{.*/aapp_pending_note\.}{}r, kind => $kind };
    }
    return {
        remote           => AAPP::Config::get('aapp.notesRemote') // '',
        guard            => AAPP::Runner::Note::guard(),
        merge_strategies => { commits => AAPP::Runner::Note::merge_strategy( 'commits', 'git default (manual)' ), ai => $am },
        rewrite_refs     => \@refs,
        rewrite_mode     => $mode,
        findings         => \@findings,
        pending          => \@pending,
    };
}

# Usage     : print_state($data)
# Purpose   : The status block as text: remote, guard, refs and their merge strategies, rewrite
#             settings, the guard's advisory findings, the staged buffers.
# Returns   : 1
sub print_state
{
    my ($data) = @_;
    my @refs = @{ $data->{rewrite_refs} };
    AAPP::Runner::Note::say_lines(
        '📋 AAPP Git Notes Subsystem Status',
        '============================================================',
        '  🌐 Notes Remote   : ' . ( $data->{remote} ne '' ? $data->{remote} : '(unset / local-first)' ),
        "  🛡️ Audit Guard    : $data->{guard}",
        '',
        '  📍 Configured Note Refs:',
        '     • refs/notes/commits (General Notes)',
        "       Merge Strategy: $data->{merge_strategies}{commits}",
        '     • refs/notes/ai      (AI Audit Traces)',
        "       Merge Strategy: $data->{merge_strategies}{ai}",
        '',
        '  🔄 Rewrite Config :',
        '     • rewriteRef   : ' . ( @refs ? join( ' ', @refs ) : 'none' ),
        "     • rewriteMode  : $data->{rewrite_mode}"
    );
    if ( @{ $data->{findings} } ) {
        AAPP::Runner::Note::say_lines( '', '⚠️  [Audit Guard: Advisory Warning]', map {"   • $_"} @{ $data->{findings} } );
    }
    AAPP::Runner::Note::say_lines( '', '  📝 Staged Note Buffers: ' . scalar( @{ $data->{pending} } ) . ' pending',
        ( map {"     • SHA256: $_->{hash} ($_->{kind})"} @{ $data->{pending} } ),
        '============================================================' );
    return 1;
}

1;
