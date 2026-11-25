package AAPP::Runner::Pickup;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::CommitEngine ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::HookDispatcher ();
use AAPP::JSON ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::State ();

our @WORDS = qw(list categories add edit delete draft commit);

# Usage     : AAPP::Runner::Pickup->run(@args)
# Purpose   : The pickup noun: dispatches to subcommands (list, categories, add, edit, delete, draft, commit).
#             With no arguments, defaults to 'list'.
# Returns   : The subcommand's result.
sub run
{
    my ( $class, @args ) = @_;
    if ( !@args ) {
        return AAPP::Runner::delegate( 'AAPP::Runner::Pickup', 'pickup word', \@WORDS, 'list' );
    }
    return AAPP::Runner::delegate( 'AAPP::Runner::Pickup', 'pickup word', \@WORDS, @args );
}

# Usage     : my ($rc, $paths) = AAPP::Runner::Pickup::paths()
# Purpose   : The plans worktree, pickup.md and the pickup folder every pickup command works on.
# Returns   : (RETURN_OK, { plans, file, dir }), or (RETURN_FAIL, $message) without a .plans worktree.
sub paths
{
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return ( RETURN_FAIL, ".plans directory not found. Run 'aapp init'." );
    }
    return ( RETURN_OK, { plans => $plans, file => "$plans/pickup.md", dir => "$plans/pickup" } );
}

# Usage     : my ($rc, $why) = AAPP::Runner::Pickup::write_lines($paths, \@lines)
# Purpose   : Writes pickup.md whole from its lines.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) when the file cannot be written.
sub write_lines
{
    my ( $paths, $lines ) = @_;
    my $fh;
    if ( !open( $fh, '>:encoding(UTF-8)', $paths->{file} ) ) {
        return ( RETURN_FAIL, "Could not write $paths->{file}: $!" );
    }
    print {$fh} map { "$_\n" } @{$lines};
    close($fh);
    return ( RETURN_OK, '' );
}

# Usage     : my ($rc, $why) = AAPP::Runner::Pickup::remove_line($item, $paths)
# Purpose   : Takes an idea's line out of pickup.md.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) when the file cannot be written.
sub remove_line
{
    my ( $item, $paths ) = @_;
    my ( undef, $raw_lines ) = AAPP::Pickup::read_pickup( $paths->{file}, $paths->{dir} );
    return write_lines( $paths, [ grep { $_ ne $item->{raw_line} } @{$raw_lines} ] );
}

# Usage     : my $rc = AAPP::Runner::Pickup::gate('add', @args)
# Purpose   : The pre-pickup gate for one pickup command, with the arguments it was given.
# Returns   : RETURN_OK, or RETURN_FAIL when a handler refuses.
sub gate
{
    my ( $event, @args ) = @_;
    my $payload = '{"command": "pickup", "event": ' . AAPP::JSON::json_str($event)
      . ', "args": [' . join( ', ', map { AAPP::JSON::json_str($_) } @args ) . ']}';
    return AAPP::HookDispatcher::dispatch_hook( 'pre-pickup', $payload ) == 0 ? RETURN_OK : RETURN_FAIL;
}

# Usage     : my ($rc, $sha) = AAPP::Runner::Pickup::commit('add', 'Idea title', 'pickup.md')
# Purpose   : Commits the paths in the plans worktree under 'pickup(<event>): <text>', the subject cut to
#             aapp.subjectMaxLen.
# Returns   : (RETURN_OK, $short_sha), or (RETURN_FAIL, $message).
sub commit
{
    my ( $event, $text, @paths ) = @_;
    my ( $m_rc, $max ) = AAPP::State::subject_max_len();
    if ( $m_rc != RETURN_OK ) {
        return ( RETURN_FAIL, 'aapp.subjectMaxLen is not a valid number.' );
    }
    my $subject = "pickup($event): $text";
    if ( length($subject) > $max ) {
        $subject = substr( $subject, 0, $max - 3 ) . '...';
    }
    if ( AAPP::CommitEngine::plans_commit( $subject, @paths ) != RETURN_OK ) {
        return ( RETURN_FAIL, "The plans commit '$subject' failed." );
    }
    return ( RETURN_OK, AAPP::Pickup::last_commit_sha() );
}

# Usage     : my $data = AAPP::Runner::Pickup::idea_data($item)
# Purpose   : An idea as a command's result and hook payload give it: date, title, file, description.
# Returns   : An ordered hash.
sub idea_data
{
    my ($item) = @_;
    my %idea;
    foreach my $key (qw(date title file description)) {
        AAPP::JSON::set_key( \%idea, $key, $item->{$key} // '' );
    }
    return \%idea;
}

# Usage     : my $data = AAPP::Runner::Pickup::fields(commit => $sha, idea => $data)
# Purpose   : A command's result fields in the order given.
# Returns   : An ordered hash.
sub fields
{
    my (@pairs) = @_;
    my %data;
    while ( my ( $key, $value ) = splice( @pairs, 0, 2 ) ) {
        AAPP::JSON::set_key( \%data, $key, $value );
    }
    return \%data;
}

# Usage     : return AAPP::Runner::Pickup::result($message, $data)
# Purpose   : A pickup command's successful result.
# Returns   : { rc => RETURN_OK, message, data, notices => [] }.
sub result
{
    my ( $message, $data ) = @_;
    return { rc => RETURN_OK, message => $message, data => $data // {}, notices => [] };
}

1;
