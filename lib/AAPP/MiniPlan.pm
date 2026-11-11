package AAPP::MiniPlan;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Temp     ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::State  ();

# The hooks read mini plans on every call; the modules only landing needs (AAPP::Plan, AAPP::Rebase,
# AAPP::CommitEngine) are loaded by the subs that use them.

# A mini plan: a temporary plan in current/ with its own worktree, cut from the branch it lands on,
# that ends as one commit on that branch. Several may be open at once, each with its own names.
# Kinds: an issue fix (key: the issue's id body, '221') and an amendment (key: the ledger owner and
# the request, 'P111-R125'). The issue lane keeps its own rules (one fix at a time, its limits).
our %KINDS = (
    issue     => { prefix => 'fix',   what => 'fix' },
    amendment => { prefix => 'amend', what => 'amendment' },
);

# A mini plan's file name in current/: '<prefix>-<key>.md'.
our $NAME_RE = qr/^(fix|amend)-(.+?)(?:\.md)?\z/;

# Usage     : my $m = mini('issue', '221')   /   mini('amendment', 'P111-R125')
# Purpose   : A mini plan's names, all derived from its kind and key: the file in current/, the
#             worktree, the branch, the label its messages name, and its binding in a worktree.
# Returns   : Hash ref (kind, key, name, file_rel, wt_rel, branch, label, what, binding, stash_id,
#             retry), or undef for an unknown kind or an empty key.
sub mini
{
    my ( $kind, $key ) = @_;
    my $k = $KINDS{ $kind // '' };
    if ( !defined $k || !defined $key || $key eq '' ) {
        return;
    }
    my $name = "$k->{prefix}-$key";
    my %m    = (
        kind     => $kind,
        key      => $key,
        name     => $name,
        file_rel => "current/$name.md",
        wt_rel   => ".workspace/$name",
        branch   => "$k->{prefix}/$key",
        what     => $k->{what},
        stash_id => $name,
    );
    if ( $kind eq 'issue' ) {
        @m{qw(label binding retry)} = ( "#$key", "#$key", "aapp issue close $key" );
    } else {
        my ( $owner, $r ) = $key =~ /^(P[0-9]+)-(R[0-9]+)\z/ ? ( $1, $2 ) : ( '', $key );
        @m{qw(label binding retry)} = ( $owner ne '' ? "$r (" . ( $owner =~ s/^P/P-/r ) . ')' : $r, $name, "aapp commit \"<msg>\" amendment " . ( $r =~ s/^R//r ) );
    }
    return \%m;
}

# Usage     : my $m = amendment('P-111', 125)
# Purpose   : The mini plan of request R<n> of a ledger (the group plan, or a plan in no group).
# Returns   : As mini.
sub amendment
{
    my ( $ledger_id, $n ) = @_;
    return mini( 'amendment', ( $ledger_id =~ s/^P-/P/r ) . "-R$n" );
}

# Usage     : my $m = of_name('fix-221.md')   /   of_name('current/amend-P111-R125.md')
# Purpose   : The mini plan a file name (or path) stands for.
# Returns   : As mini, or undef when the name is no mini plan's.
sub of_name
{
    my ($name) = @_;
    my $base = File::Basename::basename( $name // '' );
    if ( $base !~ $NAME_RE ) {
        return;
    }
    my ( $prefix, $key ) = ( $1, $2 );
    my ($kind) = grep { $KINDS{$_}{prefix} eq $prefix } sort keys %KINDS;
    return mini( $kind, $key );
}

# Usage     : if ( is_mini($name_or_path) ) { ... }
# Purpose   : The one matcher for a mini plan's file name, of any kind.
# Returns   : 1 or 0.
sub is_mini
{
    my ($name) = @_;
    return File::Basename::basename( $name // '' ) =~ $NAME_RE ? 1 : 0;
}

# Usage     : my @keys = open_keys($plans_dir, 'issue')
# Purpose   : The keys of the open mini plans of a kind (all kinds when none is given), in name order.
# Returns   : List of keys.
sub open_keys
{
    my ( $plans, $kind ) = @_;
    opendir( my $dh, "$plans/current" ) or return ();
    my @names = sort grep { /\.md\z/ && -f "$plans/current/$_" } readdir($dh);
    closedir($dh);
    my @keys;
    foreach my $m ( grep {defined} map { of_name($_) } @names ) {
        push @keys, $m->{key} if !defined $kind || $m->{kind} eq $kind;
    }
    return @keys;
}

# Usage     : my $file = binding_file($plans_dir, '#221')   /   binding_file($plans_dir, 'amend-P111-R125')
# Purpose   : The mini plan a worktree's binding names, when its file is in current/.
# Returns   : The file path, or undef.
sub binding_file
{
    my ( $plans, $binding ) = @_;
    $binding //= '';
    my $m = $binding =~ /^#(.+)\z/ ? mini( 'issue', $1 ) : of_name($binding);
    if ( !defined $m || !defined $plans ) {
        return;
    }
    my $file = "$plans/$m->{file_rel}";
    return -f $file ? $file : undef;
}

# Usage     : my $rc = write_file($file, \@head, $note, @entries)
# Purpose   : Writes a mini plan: its head lines (title and fields), In Development, no commits, a note,
#             and the Target Files given ('<path>' or "<path>\t<why>").
# Returns   : RETURN_OK, or RETURN_ERROR after an [ ERROR ] line.
sub write_file
{
    my ( $file, $head, $note, @entries ) = @_;
    my @lines = (
        @{$head}, '* **Status:** ' . AAPP::Config::plan_status_render('in-development'), '* **Commits:** none', '',
        $note, '', '## 💥 4. Blast Radius & System Boundaries', '', '### 📂 Target Files (Modifications & Additions)',
        ( map { my ( $p, $why ) = split( /\t/, $_, 2 ); defined $why ? "- [ ] `$p` -> $why" : "- [ ] `$p`" } @entries ),
        '', '### 🛑 Out of Bounds (Do Not Touch)',
    );
    my $tmp = "$file.aapp-mini.$$";
    my $fh;
    if ( !open( $fh, '>:encoding(UTF-8)', $tmp ) ) {
        AAPP::Logger::print_msg( 'ERROR', "Cannot write $tmp: $!" );
        return RETURN_ERROR;
    }
    print {$fh} map {"$_\n"} @lines;
    if ( !close($fh) || !rename( $tmp, $file ) ) {
        AAPP::Logger::print_msg( 'ERROR', "Cannot write $file: $!" );
        unlink($tmp);
        return RETURN_ERROR;
    }
    AAPP::State::forget($file);
    return RETURN_OK;
}

# Usage     : my @entries = entries($mini_plan)
# Purpose   : The Target Files of a mini plan, as write_file takes them ('<path>' or "<path>\t<why>").
# Returns   : List of entries.
sub entries
{
    my ($mp) = @_;
    my $fh;
    if ( !defined $mp || !-f $mp || !open( $fh, '<:encoding(UTF-8)', $mp ) ) {
        return ();
    }
    my @lines = <$fh>;
    close($fh);
    chomp(@lines);
    my ( $in, @out ) = (0);
    foreach my $line (@lines) {
        if ( $line =~ /^###\s*📂\s*Target\s*Files/ ) {
            $in = 1;
        } elsif ( $line =~ /^###\s*🛑\s*Out/ ) {
            $in = 0;
        } elsif ( $in && $line =~ /^-\s*\[\s*\]\s*`([^`]+)`(?:\s*->\s*(.*))?/ ) {
            push @out, defined $2 && $2 ne '' ? "$1\t$2" : $1;
        }
    }
    return @out;
}

# Usage     : my $wt = worktree($m, 'develop', 'Issue')
# Purpose   : The mini plan's worktree on its branch, cut from the branch it lands on, with the kit
#             links ($label names the lane in link_kit's messages).
# Returns   : The worktree path, or undef after an [ ERROR ] line.
sub worktree
{
    my ( $m, $from, $label ) = @_;
    require AAPP::Plan;
    my $ref = AAPP::State::branch_ref($from);
    if ( !defined $ref ) {
        AAPP::Logger::print_msg( 'ERROR', "Branch '$from' does not exist." );
        return;
    }
    my $wt = AAPP::Paths::resolve()->{primary_root} . "/$m->{wt_rel}";
    my ($has) = AAPP::Paths::git_capture( 'show-ref', '--verify', '--quiet', "refs/heads/$m->{branch}" );
    if ( -e $wt || $has ) {
        AAPP::Logger::print_msg( 'ERROR', "$m->{wt_rel} or branch $m->{branch} already exists." );
        return;
    }
    my ($added) = AAPP::Paths::git_capture( 'worktree', 'add', '-q', '--no-track', '-b', $m->{branch}, $wt, $ref );
    if ( !$added ) {
        AAPP::Logger::print_msg( 'ERROR', "Could not add $m->{wt_rel} on $m->{branch}." );
        return;
    }
    if ( AAPP::Plan::link_kit( $wt, $label, $from ) != RETURN_OK ) {
        AAPP::Paths::git_capture( 'worktree', 'remove', '--force', $wt );
        AAPP::Paths::git_capture( 'branch', '-D', $m->{branch} );
        return;
    }
    return $wt;
}

# Usage     : my $wt = open_plan($plans_dir, $m, 'feature/x', 'Amendment', \@head, $note, @entries)
# Purpose   : Opens a mini plan: its worktree cut from the branch it lands on, its file in current/ with
#             Base and Worktree recorded, and its binding in the worktree. The caller commits the file.
# Returns   : The worktree path, or undef after an [ ERROR ] line, nothing left behind.
sub open_plan
{
    my ( $plans, $m, $from, $label, $head, $note, @entries ) = @_;
    require AAPP::Plan;
    my $wt = worktree( $m, $from, $label );
    if ( !defined $wt ) {
        return;
    }
    my $mp = "$plans/$m->{file_rel}";
    my ( undef, $short ) = AAPP::Paths::git_capture( 'rev-parse', '--short', $m->{branch} );
    my ( undef, $buf )   = AAPP::Paths::git_capture( '-C', $wt, 'rev-parse', '--git-path', 'aapp_active_plan' );
    chomp( $short, $buf );
    $buf = "$wt/$buf" if $buf !~ m{^/};
    my $ok = write_file( $mp, $head, $note, @entries ) == RETURN_OK
        && AAPP::Plan::write_plan_field( $mp, 'Base', "`$short` ($from)", 'Status' ) == RETURN_OK
        && AAPP::Plan::write_plan_field( $mp, 'Worktree', "$m->{wt_rel} ($m->{branch})", 'Base' ) == RETURN_OK
        && AAPP::Plan::write_active_buffer( $m->{binding}, $buf ) == RETURN_OK;
    if ( !$ok ) {
        unlink($mp);
        drop_worktree( $wt, $m->{branch} );
        AAPP::Logger::print_msg( 'ERROR', "$m->{label}'s mini plan could not be written; $m->{wt_rel} is removed." );
        return;
    }
    return $wt;
}

# Usage     : drop_worktree($worktree, $branch)
# Purpose   : Removes a mini plan's worktree, its kit links and its branch.
# Returns   : RETURN_OK.
sub drop_worktree
{
    my ( $wt, $branch ) = @_;
    foreach my $l (qw(.githooks .agents .plans .claude)) {
        unlink("$wt/$l") if -l "$wt/$l";
    }
    if ( !( AAPP::Paths::git_capture( 'worktree', 'remove', '--force', $wt ) )[0] ) {
        AAPP::Logger::print_msg( 'WARN', "Could not remove $wt; remove it with 'git worktree remove --force $wt'." );
    }
    if ( !( AAPP::Paths::git_capture( 'branch', '-D', $branch ) )[0] ) {
        AAPP::Logger::print_msg( 'WARN', "Could not delete $branch; delete it with 'git branch -D $branch'." );
    }
    return RETURN_OK;
}

# Usage     : my $rc = discard($plans_dir, $m, $subject)
# Purpose   : Drops a mini plan: its worktree and branch when recorded, its file, in one plans commit.
# Returns   : RETURN_OK, or RETURN_ERROR when the commit fails.
sub discard
{
    my ( $plans, $m, $subject ) = @_;
    require AAPP::CommitEngine;
    my $mp = "$plans/$m->{file_rel}";
    my ( $rel, $br ) = AAPP::State::plan_worktree($mp);
    if ( defined $rel ) {
        drop_worktree( AAPP::Paths::abs_path( $rel, AAPP::Paths::resolve()->{primary_root} ), $br );
    }
    unlink($mp);
    return AAPP::CommitEngine::plans_commit( $subject, $m->{file_rel} ) == RETURN_OK ? RETURN_OK : RETURN_ERROR;
}

# Usage     : my ($wt, $branch, $merge_base, @changed) = changes($mini_plan, $target_branch)
# Purpose   : A mini plan's worktree, branch and the files it changed since it left the branch it lands
#             on (CHANGELOG.md not counted).
# Returns   : The list, or () when the worktree or a branch is missing.
sub changes
{
    my ( $mp, $target ) = @_;
    my ( $rel, $br ) = AAPP::State::plan_worktree($mp);
    if ( !defined $rel ) {
        return ();
    }
    my $wt   = AAPP::Paths::abs_path( $rel, AAPP::Paths::resolve()->{primary_root} );
    my $bref = AAPP::State::branch_ref( $target // '' );
    if ( !defined $bref || !-d $wt ) {
        return ();
    }
    my ( $ok, $mb ) = AAPP::Paths::git_capture( 'merge-base', $bref, $br );
    if ( !$ok ) {
        return ();
    }
    chomp $mb;
    my ( undef, $names ) = AAPP::Paths::git_capture( 'diff', '--name-only', $mb, $br );
    return ( $wt, $br, $mb, grep { $_ ne '' && !m{(?:^|/)CHANGELOG\.md$} } split( /\n/, $names ) );
}

# Usage     : my @undeclared = undeclared($mini_plan, $target_branch, @also_known)
# Purpose   : The files a mini plan changed that neither its Target Files nor @also_known name.
# Returns   : List of paths (empty when the worktree or a branch is missing).
sub undeclared
{
    my ( $mp, $target, @also ) = @_;
    my ( $wt, $br, $mb, @changed ) = changes( $mp, $target );
    if ( !defined $wt ) {
        return ();
    }
    my %known = map { $_ => 1 } AAPP::State::plan_target_paths($mp), @also;
    return grep { !$known{$_} } @changed;
}

# Usage     : my ($rc, $old_tip) = squash($m, $mini_plan, $worktree, $branch, $base_ref, $subject, $entry)
# Purpose   : A mini plan of several commits becomes one on its branch: the subject given, the entry and
#             the replaced subjects in the body, the attribution trailers and git notes of its last
#             commit. One commit is left as it is ($old_tip undef).
# Returns   : (RETURN_OK, $old_tip); (RETURN_FAIL) after an [ ERROR ] line, the branch as it was.
sub squash
{
    my ( $m, $mp, $wt, $br, $ref, $subject, $entry ) = @_;
    require AAPP::Plan;
    my ( undef, $count ) = AAPP::Paths::git_capture( 'rev-list', '--count', "$ref..$br" );
    if ( ( $count // 0 ) <= 1 ) {
        return ( RETURN_OK, undef );
    }
    my ( undef, $tip )  = AAPP::Paths::git_capture( 'rev-parse', $br );
    my ( undef, $base ) = AAPP::Paths::git_capture( 'rev-parse', $ref );
    my ( undef, $subs ) = AAPP::Paths::git_capture( 'log', '--reverse', '--format=- %s', "$ref..$br" );
    my ( undef, $body ) = AAPP::Paths::git_capture( 'log', '-1', '--format=%B', $br );
    chomp( $tip, $base );
    my @trailers = grep {/^AI-(?:Agent|Vendor|Model):/} split( /\n/, $body );
    my $msg = File::Temp->new();
    binmode( $msg, ':encoding(UTF-8)' );
    print {$msg} "$subject\n\n$entry\n\n$subs\n" . join( '', map {"$_\n"} @trailers );
    close($msg);
    my ( undef, $sign ) = AAPP::Paths::git_capture( 'config', '--type=bool', '--get', 'commit.gpgsign' );
    my ( $ok, $new ) = AAPP::Paths::git_capture( 'commit-tree', ( ( $sign // '' ) =~ /true/ ? '-S' : () ), "$tip^{tree}", '-p', $base, '-F', $msg->filename );
    chomp($new);
    if ( !$ok || $new eq '' || !( AAPP::Paths::git_capture( '-C', $wt, 'reset', '-q', '--soft', $new ) )[0] ) {
        AAPP::Paths::git_capture( '-C', $wt, 'reset', '-q', '--soft', $tip );
        AAPP::Logger::print_msg( 'ERROR', "$m->{label}'s $m->{what} could not be squashed into one commit; $m->{branch} is as it was and $m->{label} stays open." );
        return (RETURN_FAIL);
    }
    AAPP::Plan::carry_notes( $tip, $base, $new );
    my ( undef, $short ) = AAPP::Paths::git_capture( 'rev-parse', '--short', $new );
    chomp $short;
    AAPP::Logger::print_msg( 'NOTICE', "$m->{label}'s $m->{what} is one commit now ($short)." );
    return ( RETURN_OK, $tip );
}

# Usage     : my ($rc, $sha) = land($m, $mini_plan, $target_branch, $subject, $entry)
# Purpose   : A mini plan made in its own worktree lands on the branch it was cut from: under that
#             branch's integration lock, its branch is rebased when the target moved, squashed to one
#             commit, and the target fast-forwarded to it; then the worktree and the branch go.
#             Refuses with both unchanged.
# Returns   : (RETURN_OK, $short_sha of the target); (RETURN_FAIL) after an [ ERROR ] line.
sub land
{
    my ( $m, $mp, $fb, $subject, $entry ) = @_;
    require AAPP::Plan;
    require AAPP::Rebase;
    my ( $rel, $br ) = AAPP::State::plan_worktree($mp);
    my $wt  = AAPP::Paths::abs_path( $rel, AAPP::Paths::resolve()->{primary_root} );
    my $ref = AAPP::State::branch_ref( $fb // '' );
    if ( !defined $ref ) {
        AAPP::Logger::print_msg( 'ERROR', "'" . ( $fb // '' ) . "', the branch $m->{label}'s $m->{what} was cut from, no longer exists; the $m->{what} stays on $br in $m->{wt_rel}." );
        return (RETURN_FAIL);
    }
    my ( undef, $dirty ) = AAPP::Paths::git_capture( '-C', $wt, 'status', '--porcelain', '--untracked-files=no' );
    if ( ( $dirty // '' ) ne '' ) {
        AAPP::Logger::print_msg( 'ERROR', "$m->{wt_rel} has uncommitted changes; commit them with 'aapp commit' there first." );
        return (RETURN_FAIL);
    }
    if ( AAPP::Paths::lock_acquire( "integrate/$fb", AAPP::Plan::integrate_wait(), "Parent branch '$fb'" ) != RETURN_OK ) {
        return (RETURN_FAIL);
    }
    my ( $rc, $sha ) = _land_locked( $m, $mp, $wt, $br, $fb, $ref, $subject, $entry );
    AAPP::Paths::lock_release("integrate/$fb");
    return ( $rc, $sha );
}

# Usage     : my ($rc, $sha) = _land_locked($m, $mp, $wt, $br, $fb, $ref, $subject, $entry)
# Purpose   : land's work under the integration lock.
# Returns   : As land.
sub _land_locked
{
    my ( $m, $mp, $wt, $br, $fb, $ref, $subject, $entry ) = @_;
    my $holder = AAPP::Plan::branch_worktree($fb);
    if ( defined $holder ) {
        my ( undef, $mb ) = AAPP::Paths::git_capture( 'merge-base', $ref, $br );
        chomp $mb;
        my ( undef, $fixed ) = AAPP::Paths::git_capture( 'diff', '--name-only', $mb, $br );
        my @fixed = grep { $_ ne '' } split( /\n/, $fixed );
        my ( undef, $busy ) = @fixed ? AAPP::Paths::git_capture( '-C', $holder, 'status', '--porcelain', '--', @fixed ) : ( 0, '' );
        my @busy = map { substr( $_, 3 ) } grep { $_ ne '' } split( /\n/, $busy // '' );
        if (@busy) {
            AAPP::Logger::print_msg( 'ERROR', "@busy has uncommitted changes in $holder, where $fb is checked out; $m->{label}'s $m->{what} cannot land there. "
                . "Commit or set that work aside, then '$m->{retry}' again. The $m->{what} stays in $m->{wt_rel}." );
            return (RETURN_FAIL);
        }
    }
    if ( AAPP::Rebase::rebase_onto( $wt, $ref, $m->{stash_id}, $m->{retry} ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "$m->{branch} does not rebase cleanly onto $fb; resolve it in $m->{wt_rel}, then close again." );
        return (RETURN_FAIL);
    }
    my ( $s_rc, $old ) = squash( $m, $mp, $wt, $br, $ref, $subject, $entry );
    if ( $s_rc != RETURN_OK ) {
        return (RETURN_FAIL);
    }
    my ($moved) = defined $holder
        ? AAPP::Paths::git_capture( '-C', $holder, 'merge', '-q', '--ff-only', $br )
        : AAPP::Paths::git_capture( 'fetch', '-q', '.', "$br:$fb" );
    if ( !$moved ) {
        AAPP::Paths::git_capture( '-C', $wt, 'reset', '-q', '--soft', $old ) if defined $old;
        AAPP::Logger::print_msg( 'ERROR', "Could not fast-forward $fb to $m->{branch}" . ( defined $holder ? " in $holder." : '.' ) );
        return (RETURN_FAIL);
    }
    my ( undef, $sha ) = AAPP::Paths::git_capture( 'rev-parse', '--short', $fb );
    chomp $sha;
    drop_worktree( $wt, $br );
    AAPP::Logger::print_msg( 'NOTICE', "$m->{label} landed on $fb ($sha)." );
    return ( RETURN_OK, $sha );
}

1;
