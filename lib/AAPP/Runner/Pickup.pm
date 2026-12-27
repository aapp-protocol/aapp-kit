package AAPP::Runner::Pickup;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::CommitEngine ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_WARN);
use AAPP::HookDispatcher ();
use AAPP::JSON ();
use AAPP::Lease ();
use AAPP::Logger ();
use AAPP::Paths ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::State ();

our @WORDS = qw(list categories add edit delete draft commit);

# Usage     : AAPP::Runner::Pickup->run(@args)
# Purpose   : The pickup noun: dispatches to subcommands (list, categories, add, edit, delete, draft, commit).
#             A bare noun answers the advisory.
# Returns   : The subcommand's result.
sub run
{
    my ( $class, @args ) = @_;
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

# Usage     : my ($rc, $why) = AAPP::Runner::Pickup::write_lines($paths, sub { my ($lines) = @_; ...; return \@new })
# Purpose   : Applies a change to pickup.md's lines as read now, under its lease (AAPP::Pickup::write_pickup).
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) when the lease is refused or the file cannot be written.
sub write_lines
{
    my ( $paths, $change ) = @_;
    return AAPP::Pickup::write_pickup( $paths->{file}, $change );
}

# Usage     : my ($rc, $why) = AAPP::Runner::Pickup::remove_line($item, $paths)
# Purpose   : Takes an idea's line out of pickup.md, as it is now.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) when the lease is refused or the file cannot be written.
sub remove_line
{
    my ( $item, $paths ) = @_;
    return write_lines( $paths, sub { my ($lines) = @_; return [ grep { $_ ne $item->{raw_line} } @{$lines} ] } );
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
    my ( $m_rc, $max ) = AAPP::Config::subject_max_len();
    if ( $m_rc != RETURN_OK ) {
        return ( $m_rc, $max );
    }
    my $subject = "pickup($event): $text";
    if ( length($subject) > $max ) {
        $subject = substr( $subject, 0, $max - 3 ) . '...';
    }
    if ( grep { !ref($_) && $_ eq $AAPP::Paths::PICKUP_FILE } @paths ) {
        pull($event);
    }
    my ( $c_rc, $c_why ) = AAPP::CommitEngine::plans_commit( $subject, @paths );
    if ( $c_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $c_why ne '' ? $c_why : "The plans commit '$subject' failed." );
    }
    return ( RETURN_OK, AAPP::Pickup::last_commit_sha() );
}

# Usage     : my ($changed, $new) = AAPP::Runner::Pickup::pull('add')
# Purpose   : The on-pickup action delegate: its handlers may bring ideas into pickup.md before a command
#             commits. A failing handler, or lines pickup commit's checks refuse, put the file back with one
#             warning; the command goes on.
# Returns   : (1, the number of new idea lines) when pickup.md changed and was kept, else (0, 0).
sub pull
{
    my ($event) = @_;
    my ( $p_rc, $paths ) = paths();
    return ( 0, 0 ) if $p_rc != RETURN_OK;
    my $before = AAPP::Lease::snapshot_read( $paths->{file} );
    my @report;
    AAPP::HookDispatcher::dispatch_hook( 'on-pickup', '{"command": "pickup", "event": ' . AAPP::JSON::json_str($event) . '}', undef, \@report );
    my $after = AAPP::Lease::snapshot_read( $paths->{file} );
    if ( !@report || ( defined $before ? $before : "\0" ) eq ( defined $after ? $after : "\0" ) ) {
        return ( 0, 0 );
    }
    my ($bad) = map {"the on-pickup handler '$_->{handler}' $_->{status}"} grep { $_->{status} ne 'ok' } @report;
    if ( !defined $bad ) {
        require AAPP::Runner::Pickup::Commit;
        my ( $c_rc, $c_why ) = AAPP::Runner::Pickup::Commit::check_lines($paths);
        $bad = "the on-pickup lines fail the check: $c_why" if $c_rc != RETURN_OK;
    }
    if ( defined $bad ) {
        if ( defined $before ) {
            AAPP::Lease::snapshot_write( $paths->{file}, $before );
        }
        else {
            unlink( $paths->{file} );
        }
        AAPP::Logger::print_msg( RETURN_WARN, "pickup.md is put back: $bad.", 1 );
    }
    # The file this process leased is its own again, kept or put back: the stamp follows it.
    my $entry = AAPP::Lease::lease_of( $paths->{file} );
    AAPP::Lease::lease_stamp($entry) if $entry;
    return ( 0, 0 ) if defined $bad;
    my %old = map { $_ => 1 } split( /\n/, $before // '' );
    my $new = grep { /^\s*-\s*\[[ xX]\]/ && !$old{$_} } split( /\n/, $after );
    return ( 1, $new );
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

# Usage     : return AAPP::Runner::Pickup::result($message, $data [, $view])
# Purpose   : A pickup command's successful result, with the lines its text view prints.
# Returns   : { rc => RETURN_OK, message, data [, view] }.
sub result
{
    my ( $message, $data, $view ) = @_;
    return { rc => RETURN_OK, message => $message, data => $data // {}, ( $view ? ( view => $view ) : () ) };
}

1;
