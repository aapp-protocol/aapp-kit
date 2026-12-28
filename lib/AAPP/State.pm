package AAPP::State;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(DEFAULT_DEV_BRANCHES);
use AAPP::Config ();
use AAPP::Util ();
use AAPP::Doc::Head ();
use AAPP::Doc::Plan ();
use AAPP::Paths ();

# The repository state a command sees: the plans worktree, the plan list, branches and buffers, and
# numbers compounded from the document parsers' answers. It asks the parsers, it never parses.

our $plans_dir;

# Usage     : my $dir = plans_root()
# Purpose   : The plans worktree this process reads: $AAPP::State::plans_dir when a caller set it, else Paths.
# Returns   : The directory, or undef when there is none.
sub plans_root
{
    if ( defined $plans_dir ) {
        return $plans_dir;
    }
    return AAPP::Paths::resolve()->{plans_dir};
}

# ------------------------------------------------------------------------------
# Counts compounded from the documents
# ------------------------------------------------------------------------------

# Usage     : my $n = plan_emergency_hotfix_count($plan_file)
# Purpose   : How many issues the header's Emergency Hotfixes field names.
# Returns   : The count.
sub plan_emergency_hotfix_count
{
    my ($file) = @_;
    my @ids = AAPP::Doc::Head->plan_doc($file)->emergency_hotfixes();
    return scalar(@ids);
}

# Usage     : my ($done, $total, $unit) = plan_progress($plan_file [, $plan_doc])
# Purpose   : A plan's progress: §3 checkboxes ('tasks'), or for a group its members archived ('members');
#             from the plan's document when the caller holds it.
# Returns   : (done, total, unit), or () when nothing counts.
sub plan_progress
{
    my ( $file, $doc ) = @_;
    if ( !-f $file ) {
        return ();
    }
    $doc //= AAPP::Doc::Head->plan_doc($file);
    if ( ( $doc->type() // '' ) eq 'group' ) {
        my @members = $doc->header_members();
        if ( !@members ) {
            return ();
        }
        my $dir = $file =~ m{^(.*)/[^/]*$} ? $1 : '.';
        my ( $done_dir, $current_dir ) = ( "$dir/../done", $dir );
        if ( !-d $done_dir ) {
            ( $done_dir, $current_dir ) = -d '.plans/done' ? ( '.plans/done', '.plans/current' ) : ( 'done', 'current' );
        }
        my $done = 0;
        foreach my $member (@members) {
            my $num     = $member =~ s/^P-//r;
            my @in_done = ( glob("\Q$done_dir\E/P$num-*.md"), glob("\Q$done_dir\E/P$num.md") );
            my @in_curr = ( glob("\Q$current_dir\E/P$num-*.md"), glob("\Q$current_dir\E/P$num.md") );
            if ( ( grep { -f } @in_done ) && !( grep { -f } @in_curr ) ) {
                $done++;
            }
        }
        return ( $done, scalar(@members), 'members' );
    }
    my ( $done, $total ) = AAPP::Doc::Plan::task_counts($doc);
    if ( $total == 0 ) {
        return ();
    }
    return ( $done, $total, 'tasks' );
}

# ------------------------------------------------------------------------------
# Plans and branches
# ------------------------------------------------------------------------------

# Usage     : my @files = current_plans()
# Purpose   : The plan files in .plans/current/ (not the 000- registers), sorted by name.
# Returns   : List of paths.
sub current_plans
{
    my $root = plans_root();
    if ( !defined $root ) {
        return ();
    }
    my @plans = AAPP::Util::plan_sort( grep { -f $_ && $_ !~ m{/000-[^/]*$} } glob("\Q$root\E/current/*.md") );
    return @plans;
}

# Usage     : my @plans = plans_in_flight($repository_dir)
# Purpose   : The plans in flight ($doc->in_flight) of any repository, read from its .plans/current/ alone:
#             no git call, no network.
# Returns   : List of { id, title, status (slug), worktree (its path as recorded, or '') }, in plan order;
#             empty for a repository without the kit.
sub plans_in_flight
{
    my ($dir) = @_;
    my @plans;
    foreach my $file ( AAPP::Util::plan_sort( grep { -f $_ && $_ !~ m{/000-[^/]*$} } glob("\Q$dir\E/.plans/current/*.md") ) ) {
        my $doc = AAPP::Doc::Head->plan_doc($file);
        next if !$doc->in_flight();
        my ($worktree) = $doc->worktree();
        push @plans, { id => $doc->plan_id() // '', title => $doc->title_name(), status => $doc->status_slug() // '', worktree => $worktree // '' };
    }
    return @plans;
}

# Usage     : my $ref = branch_ref('develop' [, $repository_dir])
# Purpose   : The ref to branch from for a name: the local branch, else the first remote-tracking one.
# Returns   : The ref, or undef when neither exists.
sub branch_ref
{
    my ( $name, $dir ) = @_;
    if ( !defined $name || $name eq '' ) {
        return;
    }
    require AAPP::Git::Refs;
    my ( undef, $found ) = AAPP::Git::Refs::refs_present( [ "refs/heads/$name", "refs/remotes/*/$name" ], { dir => $dir } );
    if ( $found->{"refs/heads/$name"} ) {
        return $name;
    }
    my ($remote) = @{ $found->{"refs/remotes/*/$name"} // [] };
    return defined $remote ? $remote =~ s{^refs/remotes/}{}r : undef;
}

# Usage     : my $branch = dev_branch([$repository_dir])
# Purpose   : The first aapp.devBranch candidate (default 'develop dev development') that exists, here or
#             in another repository by that one's own git setting.
# Returns   : The branch, or undef when none does.
sub dev_branch
{
    my ($dir) = @_;
    my $candidates = AAPP::Config::get('aapp.devBranch');
    if ( defined $dir ) {
        require AAPP::Git::Config;
        ( undef, $candidates ) = AAPP::Git::Config::config_get( 'aapp.devBranch', { dir => $dir } );
        $candidates = undef if $candidates eq '';
    }
    foreach my $name ( split( ' ', $candidates // DEFAULT_DEV_BRANCHES ) ) {
        if ( defined branch_ref( $name, $dir ) ) {
            return $name;
        }
    }
    return;
}

# ------------------------------------------------------------------------------
# Active plan buffers
# ------------------------------------------------------------------------------

# Usage     : my $id = _read_buffer($path)
# Purpose   : The plan a buffer file names, whitespace removed.
# Returns   : The text, or undef when the file is absent or empty.
sub _read_buffer
{
    my ($path) = @_;
    my $fh;
    if ( !defined $path || !-f $path || !open( $fh, '<:encoding(UTF-8)', $path ) ) {
        return;
    }
    my $text = do { local $/; <$fh> } // '';
    close($fh);
    $text =~ s/\s//g;
    if ( $text eq '' ) {
        return;
    }
    return $text;
}

# Usage     : my $file = active_buffer_file()
# Purpose   : The active-plan buffer of this checkout.
# Returns   : The path (it may not exist), or undef outside a repository.
sub active_buffer_file
{
    return AAPP::Paths::buffer_path();
}

# Usage     : my $id = active_plan_id()
# Purpose   : The plan this checkout's buffer names.
# Returns   : The text written in the buffer, or undef when none is set.
sub active_plan_id
{
    return _read_buffer( active_buffer_file() );
}

# Usage     : my @held = held_plans()
# Purpose   : The plans held by the buffers of OTHER worktrees of this repository (the kit's own
#             worktrees and vanished ones skipped). "Other" is judged from this checkout.
# Returns   : List of [plan text, worktree path].
sub held_plans
{
    my $root = AAPP::Paths::resolve()->{root};
    if ( !defined $root ) {
        return ();
    }
    my @held;
    require AAPP::Git::Worktree;
    my ( undef, $list ) = AAPP::Git::Worktree::worktree_list();
    foreach my $wt ( @{$list} ) {
        my $path = $wt->{path};
        if ( $path eq $root || $path =~ m{/\.(?:plans|agents|githooks)$} || !-d $path ) {
            next;
        }
        my $id = _read_buffer( AAPP::Paths::buffer_path($path) );
        if ( defined $id ) {
            push @held, [ $id, $path ];
        }
    }
    return @held;
}

# Usage     : my $worktree = plan_held_by($plan_doc, @held)
# Purpose   : The worktree holding a plan, matched by Plan ID or file name as buffers write them.
# Returns   : The worktree path, or undef when no other worktree holds it.
sub plan_held_by
{
    my ( $doc, @held ) = @_;
    my $file = $doc->{file} // '';
    if ( !@held || !-f $file ) {
        return;
    }
    my $pid = ( $doc->header('Plan ID') // '' ) =~ tr/`//dr;
    $pid = undef if $pid eq '';
    my $base = $file =~ s{.*/}{}r;
    $base =~ s/\.md$//;
    foreach my $entry (@held) {
        my ( $h, $worktree ) = @{$entry};
        if ( defined $pid && ( $h eq $pid || "P-$h" eq $pid ) ) {
            return $worktree;
        }
        my $num = $h =~ s/^P-//r;
        if ( $h eq $base || index( $base, "$h-" ) == 0 || index( $base, "P$num-" ) == 0 ) {
            return $worktree;
        }
    }
    return;
}

1;
