package AAPP::Plan;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Path     ();
use File::Temp     ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR DEFAULT_LOCK_WAIT MIN_INTEGRATE_WAIT MAX_INTEGRATE_WAIT);
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::State  ();

# The shared plan engine: what the plan words and the issue words do to plans and their branches.

# The kit's directories a worktree links to the primary checkout's.
our @KIT_LINKS = qw(.githooks .agents .plans .claude);

# Usage     : my $rc = write_plan_field($plan_file, 'Base', $value, 'Status')
# Purpose   : Sets '* **<Field>:** <value>' in the plan's header (before the first '## '), replacing it, or
#             inserting it after the <after> field (default Status); an empty value removes the line.
# Returns   : RETURN_OK, or RETURN_ERROR when the file cannot be read or written.
sub write_plan_field
{
    my ( $pf, $field, $value, $after ) = @_;
    $after //= 'Status';
    $value //= '';
    my $key  = "* **$field:**";
    my $akey = "* **$after:**";
    my $line = $value eq '' ? undef : "$key $value";
    open( my $in, '<:encoding(UTF-8)', $pf ) or return RETURN_ERROR;
    my @lines = <$in>;
    close($in);
    chomp(@lines);
    my $hdr_end = scalar(@lines);
    foreach my $i ( 0 .. $#lines ) {
        if ( $lines[$i] =~ /^##\s/ ) {
            $hdr_end = $i;
            last;
        }
    }
    my $has = grep { index( $lines[$_], $key ) == 0 } 0 .. $hdr_end - 1;
    my ( @out, $done );
    foreach my $i ( 0 .. $#lines ) {
        my $l = $lines[$i];
        if ( $i < $hdr_end && $has && index( $l, $key ) == 0 ) {
            push @out, $line if defined $line;
            next;
        }
        push @out, $l;
        if ( $i < $hdr_end && !$has && !$done && defined $line && index( $l, $akey ) == 0 ) {
            push @out, $line;
            $done = 1;
        }
    }
    my $tmp = "$pf.aapp-field.$$";
    open( my $out, '>:encoding(UTF-8)', $tmp ) or return RETURN_ERROR;
    print {$out} map {"$_\n"} @out;
    close($out);
    if ( !rename( $tmp, $pf ) ) {
        unlink($tmp);
        return RETURN_ERROR;
    }
    AAPP::State::forget($pf);
    return RETURN_OK;
}

# Usage     : my $rc = write_active_buffer('#12', $buffer_file)
# Purpose   : Binds a plan in a worktree's active-plan buffer; the value it held moves to '<buffer>.prev'.
# Returns   : RETURN_OK, or RETURN_ERROR when the buffer cannot be written.
sub write_active_buffer
{
    my ( $id, $buf ) = @_;
    File::Path::make_path( File::Basename::dirname($buf), { error => \my $err } );
    if ( open( my $in, '<', $buf ) ) {
        my $cur = <$in> // '';
        close($in);
        $cur =~ s/\s//g;
        if ( $cur ne '' && $cur ne $id && open( my $prev, '>', "$buf.prev" ) ) {
            print {$prev} "$cur\n";
            close($prev);
        }
    }
    open( my $out, '>', $buf ) or return RETURN_ERROR;
    print {$out} "$id\n";
    close($out);
    return RETURN_OK;
}

# Usage     : my $rc = link_kit($worktree, 'Issue', $branch)
# Purpose   : Links .githooks, .agents, .plans and .claude from the primary checkout into a worktree
#             (relative links), each and the worktree's top folder listed in info/exclude.
# Returns   : RETURN_OK, or RETURN_FAIL after an [ ERROR ] line.
sub link_kit
{
    my ( $wt, $label, $branch ) = @_;
    my $paths   = AAPP::Paths::resolve();
    my $prim    = $paths->{primary_root};
    my $exclude = "$paths->{common_dir}/info/exclude";
    File::Path::make_path( File::Basename::dirname($exclude), { error => \my $err } );
    my @want;
    if ( index( $wt, "$prim/" ) == 0 ) {
        my ($top) = split( m{/}, substr( $wt, length($prim) + 1 ) );
        push @want, "/$top" if defined $top && $top ne '';
    }
    push @want, map {"/$_"} @KIT_LINKS;
    my %have;
    if ( open( my $in, '<', $exclude ) ) {
        %have = map { chomp; $_ => 1 } <$in>;
        close($in);
    }
    if ( my @add = grep { !$have{$_} } @want ) {
        open( my $out, '>>', $exclude ) or do {
            AAPP::Logger::print_msg( 'ERROR', "Cannot write $exclude." );
            return RETURN_FAIL;
        };
        print {$out} map {"$_\n"} @add;
        close($out);
    }
    foreach my $l (@KIT_LINKS) {
        if ( !-e "$prim/$l" ) {
            next;
        }
        if ( -e "$wt/$l" || -l "$wt/$l" ) {
            AAPP::Logger::print_msg( 'ERROR', "[$label] Cannot link $l into the plan worktree: '$branch' already has $l there." );
            return RETURN_FAIL;
        }
        if ( !symlink( AAPP::Paths::rel_path( $wt, "$prim/$l" ), "$wt/$l" ) ) {
            AAPP::Logger::print_msg( 'ERROR', "[$label] Cannot link $l into the plan worktree." );
            return RETURN_FAIL;
        }
    }
    return RETURN_OK;
}

# Usage     : my $seconds = integrate_wait()
# Purpose   : How long to wait for a parent branch's integration lock: aapp.integrateWait (seconds),
#             default DEFAULT_LOCK_WAIT, held between MIN_INTEGRATE_WAIT and MAX_INTEGRATE_WAIT.
# Returns   : The seconds.
sub integrate_wait
{
    my $wait = AAPP::Config::get('aapp.integrateWait') // '';
    $wait = DEFAULT_LOCK_WAIT if $wait !~ /^[0-9]+$/;
    $wait = MIN_INTEGRATE_WAIT if $wait < MIN_INTEGRATE_WAIT;
    $wait = MAX_INTEGRATE_WAIT if $wait > MAX_INTEGRATE_WAIT;
    return $wait;
}

# Usage     : carry_notes($old_tip, $base, $new)
# Purpose   : A squash's git notes: the attribution note (refs/notes/ai) of the last replaced commit, and
#             every replaced commit's refs/notes/commits note in order, onto the one new commit.
# Returns   : RETURN_OK.
sub carry_notes
{
    my ( $old, $base, $new ) = @_;
    AAPP::Paths::git_capture( 'notes', '--ref=refs/notes/ai', 'copy', '-f', $old, $new );
    my ( undef, $list ) = AAPP::Paths::git_capture( 'rev-list', '--reverse', "$base..$old" );
    foreach my $c ( grep { $_ ne '' } split( /\n/, $list // '' ) ) {
        my ( $has, $text ) = AAPP::Paths::git_capture( 'notes', '--ref=refs/notes/commits', 'show', $c );
        if ( !$has ) {
            next;
        }
        $text =~ s/\n\z//;
        if ( !( AAPP::Paths::git_capture( 'notes', '--ref=refs/notes/commits', 'append', '-m', $text, $new ) )[0] ) {
            AAPP::Logger::print_msg( 'WARN', 'Could not carry the note of ' . substr( $c, 0, 7 ) . ' onto ' . substr( $new, 0, 7 ) . '.' );
        }
    }
    return RETURN_OK;
}

# Usage     : my $rc = group_merge_parent($group_plan_file)
# Purpose   : Merges a group's parent branch into its feature branch, before the group's `done`, when a
#             fix its members wait for has landed on the parent. Works in the worktree that has the
#             feature branch checked out (only when it is clean), or in a temporary one.
# Returns   : RETURN_OK when the feature branch holds its parent; RETURN_FAIL with nothing changed.
sub group_merge_parent
{
    my ($gf) = @_;
    my $fb     = AAPP::State::plan_field( $gf, 'Feature Branch' ) // '';
    my $parent = AAPP::State::plan_base_branch($gf);
    my ($has)  = $fb ne '' ? AAPP::Paths::git_capture( 'show-ref', '--verify', '--quiet', "refs/heads/$fb" ) : (0);
    my $pref   = defined $parent ? AAPP::State::branch_ref($parent) : undef;
    if ( !$has || !defined $pref ) {
        return RETURN_FAIL;
    }
    my ($held) = AAPP::Paths::git_capture( 'merge-base', '--is-ancestor', $pref, $fb );
    if ($held) {
        return RETURN_OK;
    }
    my $holder = branch_worktree($fb);
    if ( defined $holder ) {
        my ( $ok, $dirty ) = AAPP::Paths::git_capture( '-C', $holder, 'status', '--porcelain', '--untracked-files=no' );
        if ( !$ok || $dirty ne '' ) {
            return RETURN_FAIL;
        }
        return _merge_in( $holder, $pref );
    }
    my $tmp = File::Temp::tempdir( 'aapp-group-XXXXXX', TMPDIR => 1 );
    rmdir($tmp);
    my ($added) = AAPP::Paths::git_capture( 'worktree', 'add', '-q', $tmp, $fb );
    if ( !$added ) {
        return RETURN_FAIL;
    }
    my $rc = _merge_in( $tmp, $pref );
    my ($removed) = AAPP::Paths::git_capture( 'worktree', 'remove', '--force', $tmp );
    if ( !$removed ) {
        AAPP::Logger::print_msg( 'WARN', "Could not remove '$tmp'; remove it with 'git worktree remove --force $tmp'." );
    }
    return $rc;
}

# Usage     : my $path = branch_worktree('feature/x')
# Purpose   : The worktree that has a branch checked out.
# Returns   : The path, or undef when none has.
sub branch_worktree
{
    my ($branch) = @_;
    my ( $ok, $out ) = AAPP::Paths::git_capture( 'worktree', 'list', '--porcelain' );
    if ( !$ok ) {
        return;
    }
    my $path;
    foreach my $line ( split( /\n/, $out ) ) {
        if ( $line =~ /^worktree (.*)$/ ) {
            $path = $1;
        } elsif ( $line eq "branch refs/heads/$branch" ) {
            return $path;
        }
    }
    return;
}

# Usage     : my $rc = _merge_in($worktree, $ref)
# Purpose   : Merges a ref in a worktree, no hooks, no editor; a conflict is aborted.
# Returns   : RETURN_OK, or RETURN_FAIL with nothing changed.
sub _merge_in
{
    my ( $wt, $ref ) = @_;
    my ($merged) = AAPP::Paths::git_capture( '-C', $wt, 'merge', '-q', '--no-edit', '--no-verify', $ref );
    if ( !$merged ) {
        AAPP::Paths::git_capture( '-C', $wt, 'merge', '--abort' );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

1;
