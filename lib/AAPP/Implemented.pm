package AAPP::Implemented;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL);
use AAPP::Config ();
use AAPP::Doc::Head ();
use AAPP::Doc::Plan ();
use AAPP::Doc::Targets ();
use AAPP::Git ();
use AAPP::Git::Index ();
use AAPP::Logger ();
use AAPP::MiniPlan ();
use AAPP::Paths ();

# The statuses whose plan holds its Target Files against every other plan.
our @HOLDING = qw(in-development implemented);

# The statuses whose plan writes and commits code.
our @WRITING = qw(in-development);

# The finding states that leave a review item open (a declined or done finding is settled).
our @OPEN_FINDINGS = qw(open planned);

# Set by an Implemented plan's own done around its commit (a group's docs commit), for aapp commit and the
# pre-commit gate in its hook process.
our $DONE_ENV = 'AAPP_DONE_COMMIT';

# A member's location that counts as archived: done/ or a release folder.
our $ARCHIVED = qr{^(?:done|release/[^/]+)\z};

# Usage     : if ( implemented_ready($plan_file) ) { ... }
# Purpose   : Whether a plan's work is finished: no open review item, and every §3 task ticked with, in
#             atomic commit mode, its commit recorded (a plan or a member), or every member archived (a
#             group plan); a mini plan never.
# Returns   : 1 or 0.
sub implemented_ready
{
    my ($pf) = @_;
    return 0 if AAPP::MiniPlan::is_mini($pf);
    return 0 if review_open($pf);
    my $doc = AAPP::Doc::Head->plan_doc($pf);
    if ( ( $doc->type() // '' ) eq 'group' ) {
        require AAPP::Runner::Group;
        my @board = AAPP::Runner::Group::member_board($doc);
        my @open = grep { $_->{location} !~ $ARCHIVED } @board;
        return @board && !@open ? 1 : 0;
    }
    my ( $done, $total ) = AAPP::Doc::Plan::task_counts($doc);
    return 0 if $total == 0 || $done != $total;
    return 0 if AAPP::Config::commit_mode() eq 'atomic' && !$doc->commits();
    return 1;
}

# Usage     : if ( review_open($plan_file [, $n]) ) { ... }
# Purpose   : Whether the plan's implementation review has an item left: a finding open or planned, or a
#             fix unticked; finding F<n> and its fix aside when n is given.
# Returns   : 1 or 0.
sub review_open
{
    my ( $pf, $aside ) = @_;
    require AAPP::Review;
    my $counts = sub { return !defined $aside || $_[0]{n} != $aside; };
    foreach my $f ( grep { $counts->($_) } AAPP::Review::findings($pf) ) {
        return 1 if grep { $f->{state} eq $_ } @OPEN_FINDINGS;
    }
    my @unticked = grep { !$_->{done} && $counts->($_) } AAPP::Review::tasks($pf);
    return @unticked ? 1 : 0;
}

# Usage     : my ($rc, @files) = uncommitted_work($plan_file, 'own' | 'shared')
# Purpose   : The plan's Target Files and approved requests' files with uncommitted changes, new files
#             included. 'own': those in the plan's own worktree, else in this checkout; 'shared': those in a
#             kit worktree, which every session edits. A group plan and a mini plan have none.
# Returns   : (RETURN_OK, sorted paths), or (RETURN_FAIL, $message) when git cannot read a worktree.
sub uncommitted_work
{
    my ( $pf, $where ) = @_;
    my $doc = AAPP::Doc::Head->plan_doc($pf);
    if ( AAPP::MiniPlan::is_mini($pf) || ( $doc->type() // '' ) eq 'group' ) {
        return (RETURN_OK);
    }
    require AAPP::Amend;
    require AAPP::Plan;
    my ($own) = AAPP::Plan::worktree_abs($pf);
    my $code = defined $own && -d $own ? $own : AAPP::Paths::resolve()->{root};
    my %paths;
    foreach my $path ( AAPP::Doc::Targets::paths( $doc, 'targets' ), AAPP::Amend::granted_paths($doc) ) {
        my $kit = AAPP::Paths::kit_worktree($path);
        next if $where ne ( defined $kit ? 'shared' : 'own' );
        my ( $top, $rel ) = defined $kit ? $path =~ m{^(?:\./)?([^/]+/)(.*)\z} : ( '', $path );
        push @{ $paths{$top}{rel} }, $rel;
        $paths{$top}{dir} = $kit // $code;
    }
    my %files;
    foreach my $top ( keys %paths ) {
        my ( $rc, $records ) = AAPP::Git::Index::status( { dir => $paths{$top}{dir}, untracked => 'all', paths => $paths{$top}{rel} } );
        if ( $rc != RETURN_OK ) {
            return ( RETURN_FAIL, "Cannot read the state of $paths{$top}{dir}: " . AAPP::Git::last_error() );
        }
        $files{"$top$_->{path}"} = 1 foreach @{$records};
    }
    return ( RETURN_OK, sort keys %files );
}

# Usage     : my $text = work_text($plan_file, 'its last item is …', @files)
# Purpose   : The message naming a plan's uncommitted files, one per line.
# Returns   : The text.
sub work_text
{
    my ( $pf, $what, @files ) = @_;
    my $pid = AAPP::Doc::Head->plan_doc($pf)->plan_id() // '';
    return join( "\n", "$pid has uncommitted work; $what:", map {"     $_"} @files );
}

# Usage     : warn_shared($plan_file)
# Purpose   : A step's warning naming the plan's uncommitted files in a kit worktree. They never refuse: that
#             checkout is shared, and the edit may be another session's.
# Returns   : 1
sub warn_shared
{
    my ($pf) = @_;
    my ( $rc, @files ) = uncommitted_work( $pf, 'shared' );
    return 1 if !@files;
    my $pid  = AAPP::Doc::Head->plan_doc($pf)->plan_id() // '';
    my $text = $rc != RETURN_OK ? $files[0] : join( "\n", "$pid lists shared files with uncommitted changes:", ( map {"     $_"} @files ),
        '   Commit them only if the changes are yours; another session may be editing them.' );
    AAPP::Logger::print_msg( RETURN_WARN, $text, 1 );
    return 1;
}

# Usage     : my $why = closing_refusal($plan_file, task => 1 | finding => $n)
# Purpose   : Why the last open item of a plan In Development may not be closed yet: its own uncommitted work.
#             Asked before the change is written, naming the one item it closes (an open §3 task, or review
#             finding F<n>); with neither, of a plan file already edited.
# Returns   : undef when it may, or when another item stays open; else the message.
sub closing_refusal
{
    my ( $pf, %closes ) = @_;
    return if !may_write($pf);
    my ( $done, $total ) = AAPP::Doc::Plan::task_counts( AAPP::Doc::Head->plan_doc($pf) );
    return if $total == 0 || $total - $done != ( $closes{task} ? 1 : 0 ) || review_open( $pf, $closes{finding} );
    my ( $rc, @files ) = uncommitted_work( $pf, 'own' );
    return $files[0] if $rc != RETURN_OK;
    return           if !@files;
    my $way_on = %closes ? 'Commit these files, then run this again.' : 'Untick the task, commit these files, then tick it again as the last step.';
    return work_text( $pf, 'its last item is closed after everything is committed', @files ) . "\n   $way_on";
}

# Usage     : my $change = implemented_sync($plan_file, 'plan commit')
# Purpose   : The switch: a plan In Development that is ready turns Implemented, an Implemented plan that
#             is not goes back In Development; any other plan is left alone. Writes the Status line (the
#             caller's commit carries it), warns of shared files (warn_shared) and logs the event.
# Returns   : undef when nothing changed; else { plan_id, event ('implemented' or 'reopened'), status,
#             trigger }, for the caller's message and dispatch() after its commit.
sub implemented_sync
{
    my ( $pf, $trigger ) = @_;
    my $slug = AAPP::Config::plan_status_slug($pf) // '';
    my ( $to, $event );
    if ( $slug eq 'in-development' && implemented_ready($pf) ) {
        ( $to, $event ) = ( 'implemented', 'implemented' );
    } elsif ( $slug eq 'implemented' && !implemented_ready($pf) ) {
        ( $to, $event ) = ( 'in-development', 'reopened' );
    } else {
        return;
    }
    my ( $rc, $why ) = AAPP::Config::plan_set_status( $pf, $to );
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( $rc, $why, 1 );
        return;
    }
    warn_shared($pf) if $event eq 'implemented';
    my $pid = AAPP::Doc::Head->plan_doc($pf)->plan_id() // '';
    AAPP::Logger::log_event( 'plan', $event, { plan_id => $pid, trigger => $trigger // '' } );
    return { plan_id => $pid, event => $event, status => AAPP::Config::plan_status_render($to), trigger => $trigger // '' };
}

# Usage     : dispatch($change)
# Purpose   : After the caller's commit, the observer of a switch: post-implemented or post-reopened,
#             with the plan id and the trigger. Nothing for no change.
# Returns   : 1
sub dispatch
{
    my ($change) = @_;
    return 1 if !defined $change;
    require AAPP::JSON;
    require AAPP::Plan;
    AAPP::Plan::hook(
        "post-$change->{event}",
        AAPP::Plan::hook_data(
            command => '"plan"',
            event   => AAPP::JSON::json_str( $change->{event} ),
            plan_id => AAPP::JSON::json_str( $change->{plan_id} ),
            trigger => AAPP::JSON::json_str( $change->{trigger} )
        )
    );
    return 1;
}

# Usage     : my $text = note($message, $change)
# Purpose   : A caller's message with the switch named after it.
# Returns   : The message, unchanged for no change.
sub note
{
    my ( $message, $change ) = @_;
    return $message if !defined $change;
    my $how = $change->{event} eq 'implemented' ? 'now' : 'back';
    return ( $message =~ s/\.?\z/./r ) . " $change->{plan_id} is $how $change->{status}.";
}

# Usage     : my $why = write_refusal($plan_file)
# Purpose   : Why the plan may not write or commit code: a plan In Development may, and so does an
#             Implemented one during its own done (the group's docs commit, under $DONE_ENV). An
#             Implemented plan's refusal names the way back. The write guard, the pre-commit gate and
#             aapp commit ask it.
# Returns   : undef when it may; else the message.
sub write_refusal
{
    my ($pf) = @_;
    return if may_write($pf);
    my $name = ( $pf // '' ) =~ s{.*/}{}r;
    if ( holds_targets($pf) ) {
        return if ( $ENV{$DONE_ENV} // '' ) eq '1';
        return "Plan '$name' is "
            . AAPP::Config::plan_status_render('implemented')
            . ': it writes and commits no code. Untick a §3 task (aapp plan commit) or flag a review finding to take it back '
            . AAPP::Config::plan_status_render('in-development') . '.';
    }
    return "Plan '$name' is not " . AAPP::Config::plan_status_render('in-development') . '.';
}

# Usage     : if ( holds_targets($plan_file) ) { ... }   /   holds_targets('implemented')
# Purpose   : Whether a plan (its file, or its status slug) holds its Target Files against other plans.
# Returns   : 1 or 0.
sub holds_targets { return _is( $_[0], @HOLDING ); }

# Usage     : if ( may_write($plan_file) ) { ... }   /   may_write('in-development')
# Purpose   : Whether a plan (its file, or its status slug) writes and commits code.
# Returns   : 1 or 0.
sub may_write { return _is( $_[0], @WRITING ); }

# Usage     : my $ok = _is($plan_file_or_slug, @slugs)
# Purpose   : A status slug (given, or read from the plan file's Status line) is one of the slugs.
# Returns   : 1 or 0.
sub _is
{
    my ( $x, @slugs ) = @_;
    my $slug = ( $x // '' ) =~ m{[/.]} ? AAPP::Config::plan_status_slug($x) // '' : $x // '';
    return ( grep { $slug eq $_ } @slugs ) ? 1 : 0;
}

1;
