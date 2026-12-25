package AAPP::Review;

use strict;
use warnings;
use utf8;
use 5.026;

use POSIX ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR RETURN_NOT_FOUND);
use AAPP::Attribution ();
use AAPP::Amend ();
use AAPP::Doc::Head ();
use AAPP::Doc::Plan ();
use AAPP::Doc::Targets ();
use AAPP::Logger ();
use AAPP::Paths ();
use AAPP::State ();
use AAPP::Text ();

# The Status a form applies to, by name (never by glyph).
our @DESIGN_STATUSES      = ( 'Under Review', 'Refining' );
our @IMPLEMENTING_STATUSES = ('In Development');

# A request state that means its amendment commit has landed.
our $LANDED_STATE = qr/^(?:committed|landed\b|closed · landed\b|applied\b)/;

our $OUTSIDE_MARK = ' (outside targets: needs an amendment)';

# Usage     : my ($rc, $plan) = AAPP::Review::plan($query)
# Purpose   : Resolves a plan for a review form: its file (absolute and relative to the plans worktree),
#             Plan ID, number, slug and Status name.
# Returns   : (RETURN_OK, hashref); (RETURN_NOT_FOUND or RETURN_FAIL, $message).
sub plan
{
    my ($query) = @_;
    if ( !defined $query || $query eq '' ) {
        return ( RETURN_FAIL, 'No plan given.' );
    }
    my $root = AAPP::Paths::resolve()->{root};
    require AAPP::Plan;
    my ( $rc, $rel ) = AAPP::Plan::resolve_plan_path( $query, 'review', 'current', $root );
    if ( $rc != RETURN_OK ) {
        return ( $rc, $rel );
    }
    my $file = "$root/$rel";
    my $doc  = AAPP::Doc::Head->plan_doc($file);
    my $id   = $doc->plan_id() // '';
    my ($num) = $id =~ /^P-([0-9]+)$/;
    my ($base) = $rel =~ m{([^/]+)\.md$};
    my $slug = ( $base // '' ) =~ s/^P[0-9]+-//r;
    my $status = AAPP::Text::strip_leading_emoji( $doc->header('Status') // '' );
    return ( RETURN_OK, { file => $file, rel => $rel =~ s{^\.plans/}{}r, id => $id, num => $num, slug => $slug, status => $status } );
}

# Usage     : my $ok = AAPP::Review::status_is($plan, @names)
# Purpose   : Whether the plan's Status is one of the names.
# Returns   : 1 or 0.
sub status_is
{
    my ( $plan, @names ) = @_;
    foreach my $name (@names) {
        if ( index( $plan->{status}, $name ) == 0 ) {
            return 1;
        }
    }
    return 0;
}

# Usage     : my ($rc, $message) = AAPP::Review::implementing($plan)
# Purpose   : The Status check of flag and fix: a design plan names its RFC, any other Status is named.
# Returns   : (RETURN_OK, '') when the plan is in development; else (RETURN_FAIL, $message).
sub implementing
{
    my ($plan) = @_;
    if ( status_is( $plan, @IMPLEMENTING_STATUSES ) ) {
        return ( RETURN_OK, '' );
    }
    if ( status_is( $plan, @DESIGN_STATUSES ) ) {
        return ( RETURN_FAIL, "$plan->{id} is $plan->{status}: design findings go in the plan's RFC: aapp review draft $plan->{id}" );
    }
    return ( RETURN_FAIL, "$plan->{id} is $plan->{status}: implementation review needs a plan in development." );
}

# Usage     : my ($ok, $owner) = AAPP::Review::owner($plan)
# Purpose   : The P-99 owner rule: a plan in development is answered from its recorded worktree, else
#             from the checkout whose active buffer holds it.
# Returns   : (1) for this checkout; (0, the owner as text) otherwise.
sub owner
{
    my ($plan) = @_;
    my $paths = AAPP::Paths::resolve();
    my $doc = AAPP::Doc::Head->plan_doc( $plan->{file} );
    my ($worktree) = $doc->worktree();
    if ( defined $worktree ) {
        my $want = AAPP::Paths::abs_path( $worktree, $paths->{primary_root} );
        if ( $want eq AAPP::Paths::abs_path( $paths->{root} ) ) {
            return (1);
        }
        return ( 0, $worktree );
    }
    my $held = AAPP::State::plan_held_by( $doc, AAPP::State::held_plans() );
    if ( defined $held ) {
        return ( 0, AAPP::Paths::rel_path( $paths->{primary_root}, $held ) );
    }
    my $active = AAPP::State::active_plan_id() // '';
    if ( $active ne '' && ( $active eq $plan->{id} || "P-$active" eq $plan->{id} || index( $plan->{rel}, $active ) >= 0 ) ) {
        return (1);
    }
    return ( 0, "the checkout whose active buffer holds it (aapp active $plan->{id})" );
}

# Usage     : my @findings = AAPP::Review::findings($file)
# Purpose   : The findings of §7, in file order.
# Returns   : List of { n, state, path, outside, text, line }.
sub findings
{
    my ($file) = @_;
    my @found;
    foreach my $line ( AAPP::Doc::Plan::section_text( AAPP::Doc::Head->plan_doc($file), 'Implementation Review' ) ) {
        my $f = AAPP::Doc::Plan::finding_parse($line) // next;
        push @found, { %{$f}, line => $line };
    }
    return @found;
}

# Usage     : my @tasks = AAPP::Review::tasks($file)
# Purpose   : The fix tasks of §8, in file order.
# Returns   : List of { n, done, task, line }.
sub tasks
{
    my ($file) = @_;
    my @found;
    foreach my $line ( AAPP::Doc::Plan::section_text( AAPP::Doc::Head->plan_doc($file), 'Review Fixes' ) ) {
        my $t = AAPP::Doc::Plan::fix_parse($line) // next;
        push @found, { %{$t}, line => $line };
    }
    return @found;
}

# Usage     : my $finding = AAPP::Review::finding($file, 'F3')
# Purpose   : One finding of §7 by its label (F3 or 3).
# Returns   : The finding, or undef.
sub finding
{
    my ( $file, $label ) = @_;
    my ($n) = ( $label // '' ) =~ /^F?([0-9]+)$/;
    if ( !defined $n ) {
        return;
    }
    foreach my $f ( findings($file) ) {
        if ( $f->{n} == $n ) {
            return $f;
        }
    }
    return;
}

# Usage     : my $who = AAPP::Review::reviewer()
# Purpose   : The reviewer's name: the agent identity, else git's user.name.
# Returns   : The name ('unknown' when neither is set).
sub reviewer
{
    my $lines = AAPP::Attribution::resolve_ai_identity( '', '', '', undef ) // '';
    if ( $lines =~ /^AI-Agent:\s*(.+?)\s*$/m ) {
        return $1;
    }
    require AAPP::Git::Config;
    my ( undef, $name ) = AAPP::Git::Config::config_get('user.name');
    if ( $name =~ /\S/ ) {
        return $name =~ s/^\s+|\s+$//gr;
    }
    return 'unknown';
}

# Usage     : my $n = AAPP::Review::add_finding($plan, $text, $path)
# Purpose   : Appends a signed, open finding to §7 (written on first use); a path outside the Target
#             Files is marked as needing an amendment.
# Returns   : The finding's number, or undef when the file cannot be written.
sub add_finding
{
    my ( $plan, $text, $path ) = @_;
    my $max = 0;
    foreach my $f ( findings( $plan->{file} ) ) {
        $max = $f->{n} if $f->{n} > $max;
    }
    my $n     = $max + 1;
    my $where = '';
    if ( defined $path && $path ne '' ) {
        $where = "`$path`" . ( is_target( $plan, $path ) ? '' : $OUTSIDE_MARK ) . ' · ';
    }
    my $date = POSIX::strftime( '%Y-%m-%d', localtime );
    my $line = "- **F$n** $date · " . reviewer() . " · $where$text — open";
    return _append_to( $plan->{file}, 'Implementation Review', $line ) ? $n : undef;
}

# Usage     : my $ok = AAPP::Review::is_target($plan, $path)
# Purpose   : Whether a path is one of the plan's Target Files (or under a target folder).
# Returns   : 1 or 0.
sub is_target
{
    my ( $plan, $path ) = @_;
    foreach my $target ( AAPP::Doc::Targets::paths( AAPP::Doc::Head->plan_doc( $plan->{file} ), 'targets' ) ) {
        if ( $path eq $target || ( $target =~ m{/$} && index( $path, $target ) == 0 ) ) {
            return 1;
        }
    }
    return 0;
}

# Usage     : my $ok = AAPP::Review::add_task($plan, $n, $task)
# Purpose   : Appends '- [ ] F<n>: <task>' to §8 (written on first use).
# Returns   : 1, or 0 when the file cannot be written.
sub add_task
{
    my ( $plan, $n, $task ) = @_;
    return _append_to( $plan->{file}, 'Review Fixes', AAPP::Doc::Plan::fix_render( { n => $n, done => 0, task => $task } ) );
}

# Usage     : my $ok = AAPP::Review::set_state($plan, $n, $state)
# Purpose   : Changes finding F<n>'s state, the only part of its line that ever changes.
# Returns   : 1, or 0 when the finding or the file is missing.
sub set_state
{
    my ( $plan, $n, $state ) = @_;
    my ($f) = grep { $_->{n} == $n } findings( $plan->{file} );
    return 0 if !$f;
    return _replace( $plan->{file}, $f->{line}, AAPP::Doc::Plan::finding_render( { %{$f}, state => $state } ) );
}

# Usage     : my $ok = AAPP::Review::tick($plan, $n)
# Purpose   : Ticks F<n>'s task in §8.
# Returns   : 1, or 0 when the task or the file is missing.
sub tick
{
    my ( $plan, $n ) = @_;
    my ($t) = grep { $_->{n} == $n && !$_->{done} } tasks( $plan->{file} );
    return 0 if !$t;
    return _replace( $plan->{file}, $t->{line}, AAPP::Doc::Plan::fix_render( { %{$t}, done => 1 } ) );
}

# Usage     : my ($ok, $why) = AAPP::Review::amendment_landed($plan, $finding, $task)
# Purpose   : The amendment a fix needs: every '(R<n>)' its task names has landed in the plan's ledger,
#             and a finding outside the Target Files names at least one.
# Returns   : (1) when the fix may be ticked; (0, the reason) otherwise.
sub amendment_landed
{
    my ( $plan, $finding, $task ) = @_;
    my @named = ( $task // '' ) =~ /\(R([0-9]+)\)/g;
    if ( !@named ) {
        if ( $finding->{outside} ) {
            return ( 0, "F$finding->{n} is about `$finding->{path}`, outside the Target Files: name its amendment request in the task, as (R<n>)" );
        }
        return (1);
    }
    my %state = requests($plan);
    foreach my $r (@named) {
        if ( !exists $state{$r} ) {
            return ( 0, "R$r is not a request of this plan's ledger" );
        }
        if ( $state{$r} !~ $LANDED_STATE ) {
            return ( 0, "R$r has not landed (it is $state{$r})" );
        }
    }
    return (1);
}

# Usage     : my %state = AAPP::Review::requests($plan)
# Purpose   : The request states of the plan's ledger: its group plan's Amendments Ledger, or, for a
#             plan in no group, its own '### Amendments' (P-130).
# Returns   : Map of request number to state; empty when the ledger is not in current/.
sub requests
{
    my ($plan) = @_;
    my $lf = AAPP::Amend::ledger_file( AAPP::Doc::Head->plan_doc( $plan->{file} ) );
    return defined $lf ? map { $_->{n} => $_->{state} } AAPP::Amend::requests( AAPP::Doc::Head->plan_doc($lf) ) : ();
}

# Usage     : my ($done, $total) = AAPP::Review::counts($file)
# Purpose   : A plan's review fixes as 'fixes <done>/<total>': ticked tasks of all tasks.
# Returns   : (done, total).
sub counts
{
    my ($file) = @_;
    my @tasks = tasks($file);
    return ( scalar( grep { $_->{done} } @tasks ), scalar(@tasks) );
}

# Usage     : my @open = AAPP::Review::gate($file)
# Purpose   : What stops a plan from landing: each open or planned finding and each unticked task.
# Returns   : List of lines to show; empty when the review is clear (or there is none).
sub gate
{
    my ($file) = @_;
    my @open;
    foreach my $f ( findings($file) ) {
        if ( $f->{state} eq 'open' || $f->{state} eq 'planned' ) {
            push @open, "F$f->{n} $f->{state}: $f->{text}";
        }
    }
    foreach my $t ( tasks($file) ) {
        if ( !$t->{done} ) {
            push @open, "F$t->{n}: $t->{task} (task not ticked)";
        }
    }
    return @open;
}

# Usage     : my $ok = _append_to($file, 'Implementation Review', $line)
# Purpose   : Appends a line after the last entry of a section found by name, the section placed by
#             AAPP::Doc::Plan's order first when the plan has none.
# Returns   : 1, or 0 when the file cannot be read or written.
sub _append_to
{
    my ( $file, $key, $line ) = @_;
    require AAPP::Plan;
    my $done = 0;
    my ( $rc, $why ) = AAPP::Plan::plan_edit(
        $file,
        sub {
            my ($doc) = @_;
            my $order = $doc->add_section($key) // return 0;
            my $list  = $doc->{blocks}[$order];
            AAPP::Doc::insert( $list, undef, AAPP::Doc::content_end($list), $line . $doc->{eol} );
            return $done = 1;
        }
    );
    AAPP::Logger::print_msg( $rc, $why, 1 ) if $rc != RETURN_OK;
    return $rc == RETURN_OK && $done ? 1 : 0;
}

# Usage     : my $ok = _replace($file, $old_line, $new_line)
# Purpose   : Replaces one line of the plan (AAPP::Doc::Head::replace_line).
# Returns   : 1 when the line was there and the file was written; 0 otherwise.
sub _replace
{
    my ( $file, $old, $new ) = @_;
    require AAPP::Plan;
    my $done = 0;
    my ( $rc, $why ) = AAPP::Plan::plan_edit( $file, sub { return $done = $_[0]->replace_line( $old, $new ) ? 1 : 0 } );
    AAPP::Logger::print_msg( $rc, $why, 1 ) if $rc != RETURN_OK;
    return $rc == RETURN_OK && $done ? 1 : 0;
}

1;
