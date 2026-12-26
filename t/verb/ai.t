package AAPP::T::Verb::Ai;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/ai.md. Run alone: perl -Ilib t/verb/ai.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    return 1;
}

sub test_ai_bare_advisory
{
    my ($self) = @_;
    my $r = $self->verb_call('ai');
    $self->eq_or_die( $r->{exit}, 0, 'a bare ai exits 0' );
    $self->match_or_die( $r->{out}, qr/aapp ai <word>: .*\bcredits\b.*; see 'aapp help ai'/, 'it answers the advisory' );
    my $status = $self->verb_call( 'ai', 'status' );
    $self->match_or_die( $status->{out}, qr/Commit Trailers\s*:\s*\S+ \(aapp\.aiAttribution\)/, 'ai status prints the mode' );
    return 1;
}

sub test_ai_status_default
{
    my ($self) = @_;
    my $r2 = $self->verb_call( 'ai', 'status' );
    $self->eq_or_die( $r2->{exit}, 0, 'aapp ai status exits 0' );
    $self->match_or_die( $r2->{out}, qr/Commit Trailers|Attribution/i, 'prints status block' );
    my $j = $self->verb_call( 'ai', 'status', 'json' );
    $self->match_or_die( $j->{out}, qr/"mode": "\w+",\n\s*"ai_notes": (?:true|false),\n\s*"credits": (?:true|false),\n\s*"subject_max_len": \d+,\n\s*"pending"/, 'in the documented order: switches as booleans, the limit a number', $j->{out} );
    return 1;
}

sub test_ai_mode_transitions
{
    my ($self) = @_;
    foreach my $mode (qw(none lax strict notes)) {
        my $r = $self->verb_call( 'ai', $mode );
        $self->eq_or_die( $r->{exit}, 0, "aapp ai $mode exits 0: $r->{err}" );
        AAPP::Git::forget();
        my ( undef, $got ) = AAPP::Git::Config::config_get('aapp.aiAttribution');
        $self->eq_or_die( $got, $mode, "aapp.aiAttribution set to $mode" );
    }
    return 1;
}

sub test_ai_refuses_invalid_subcommand
{
    my ($self) = @_;
    my $r = $self->verb_call( 'ai', 'bogus' );
    $self->true_or_die( $r->{exit} != 0, 'unknown subcommand exits non-zero' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/Usage|Unknown/i, 'prints diagnostic' );
    return 1;
}

sub test_ai_credits_runs_cleanly
{
    my ($self) = @_;
    AAPP::Tests::write_text( 'README.md', "# Demo\n" );
    my $r = $self->verb_call( 'ai', 'credits' );
    $self->eq_or_die( $r->{exit}, 0, 'ai credits exits 0: ' . $r->{err} );
    my $order = qr/"mode": "\w+",\n\s*"ai_notes": (?:true|false),\n\s*"credits": (?:true|false),\n\s*"roster": \[[^\]]*\],\n\s*"updated": (?:true|false)\n/;
    my $j     = $self->verb_call( 'ai', 'credits', 'json' );
    $self->match_or_die( $j->{out}, $order, 'json in the documented order, updated a boolean', $j->{out} );
    $self->ok_cmd( 'git', 'config', 'aapp.aiAttribution', 'none' );
    $j = $self->verb_call( 'ai', 'credits', 'json' );
    $self->match_or_die( $j->{out}, $order, 'the same when nothing changes', $j->{out} );
    return 1;
}

sub test_ai_notes_preserves_notes_config
{
    my ($self) = @_;
    $self->git_or_die( 'set rewriteRef 1', AAPP::Git::Config::config_set( 'notes.rewriteRef', 'refs/notes/commits' ) );
    $self->ok_cmd( 'git', 'config', '--add', 'notes.rewriteRef', 'refs/notes/ai' );
    $self->git_or_die( 'set mergeStrategy', AAPP::Git::Config::config_set( 'notes.ai.mergeStrategy', 'union' ) );
    my $r = $self->verb_call( 'ai', 'notes' );
    $self->eq_or_die( $r->{exit}, 0, 'ai notes exits 0' );
    AAPP::Git::forget();
    my ( undef, $rr ) = AAPP::Git::Config::config_all('notes.rewriteRef');
    my ( undef, $ms ) = AAPP::Git::Config::config_get('notes.ai.mergeStrategy');
    $self->true_or_die( ( grep { $_ eq 'refs/notes/commits' } @$rr ) && ( grep { $_ eq 'refs/notes/ai' } @$rr ), 'both rewriteRef entries preserved' );
    $self->eq_or_die( $ms, 'union', 'notes.ai.mergeStrategy preserved' );
    return 1;
}

sub test_ai_notes_toggle
{
    my ($self) = @_;
    my $on = $self->verb_call( 'ai', 'notes', 'on' );
    $self->eq_or_die( $on->{exit}, 0, 'ai notes on exits 0' );
    my ( undef, $v1 ) = AAPP::Git::Config::config_get('aapp.aiNotes');
    $self->eq_or_die( $v1, 'true', 'aapp.aiNotes set to true' );

    my $off = $self->verb_call( 'ai', 'notes', 'off' );
    $self->eq_or_die( $off->{exit}, 0, 'ai notes off exits 0' );
    AAPP::Git::forget();
    my ( undef, $v2 ) = AAPP::Git::Config::config_get('aapp.aiNotes');
    $self->eq_or_die( $v2, 'false', 'aapp.aiNotes set to false' );
    return 1;
}

sub test_ai_status_reports_dual_policy
{
    my ($self) = @_;
    $self->verb_call( 'ai', 'lax' );
    $self->verb_call( 'ai', 'notes', 'on' );
    my $r = $self->verb_call( 'ai', 'status' );
    $self->eq_or_die( $r->{exit}, 0, 'ai status exits 0' );
    $self->match_or_die( $r->{out}, qr/Commit Trailers/i, 'reports Commit Trailers' );
    $self->match_or_die( $r->{out}, qr/AI Git Notes/i,    'reports AI Git Notes' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
