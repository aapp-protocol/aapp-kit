package AAPP::Hooks::PostRewrite;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Spec ();

use AAPP::Constants qw(RETURN_OK RETURN_ERROR RETURN_FAIL);
use AAPP::Paths ();
use AAPP::Config ();
use AAPP::Doc::Plan ();
use AAPP::Logger ();
use AAPP::MiniPlan ();
use AAPP::State ();
use AAPP::CommitEngine ();
use AAPP::Git::Refs ();
use AAPP::Git::History ();
use AAPP::Git::Index ();

# Usage     : my $rc = AAPP::Hooks::PostRewrite->run($mode)
# Purpose   : Master entrypoint for post-rewrite hook; remaps active plan commit SHAs after rebase/amend.
# Returns   : 0 on success, non-zero on failure.
sub run
{
    my ( $class_or_mode, $maybe_mode ) = @_;
    my $mode = defined $maybe_mode ? $maybe_mode : ( $class_or_mode // 'rebase' );
    $mode = 'rebase' if $mode eq __PACKAGE__ || $mode eq '';

    return 0 if defined $ENV{AAPP_COMMIT_HELPER} && $ENV{AAPP_COMMIT_HELPER} eq '1';

    # Slurp rewrite mapping from STDIN (old-sha new-sha extra...)
    my @map_lines = <STDIN>;
    return 0 unless @map_lines;

    my %sha_map;
    foreach my $l (@map_lines) {
        $l =~ s/^\s+|\s+$//g;
        next if $l eq '';
        my ( $old, $new ) = split( /\s+/, $l );
        if ( defined $old && defined $new ) {
            $sha_map{$old} = $new;
        }
    }
    return 0 unless %sha_map;

    my $buf_path = AAPP::Paths::resolve()->{git_dir};
    return 0 unless defined $buf_path && -d $buf_path;
    my $active_buf = "$buf_path/aapp_active_plan";
    return 0 unless -f $active_buf;

    my $bound = do {
        open( my $bfh, '<:encoding(UTF-8)', $active_buf );
        my $val = <$bfh>;
        close($bfh);
        $val // '';
    };
    $bound =~ s/^\s+|\s+$//g;
    return 0 if $bound eq '';

    my $plans_dir = AAPP::State::plans_root();
    return 0 unless defined $plans_dir && -d "$plans_dir/current";

    my $plan_file = '';
    if ( $bound =~ /^#[0-9]+$/ || AAPP::MiniPlan::is_mini($bound) ) {
        $plan_file = AAPP::MiniPlan::binding_file( $plans_dir, $bound ) // '';
    } else {
        opendir( my $dh, "$plans_dir/current" ) or return 0;
        my @files = sort readdir($dh);
        closedir($dh);

        foreach my $f (@files) {
            next unless $f =~ /\.md$/;
            next if $f =~ /^000-/ || AAPP::MiniPlan::is_mini($f);
            my $pf = "$plans_dir/current/$f";
            my $b = File::Basename::basename( $pf, '.md' );
            my $pid = AAPP::State::plan_id($pf) // '';

            if ( $pid eq $bound || "P-$bound" eq $pid || $b eq $bound ||
                 $b =~ /^\Q$bound\E-/ || ( $bound =~ /^P?-?([0-9]+)$/ && $b =~ /^P$1-/ ) ) {
                $plan_file = $pf;
                last;
            }
        }
    }
    return 0 if $plan_file eq '' || !-f $plan_file;

    # A rebase's starting tip (git sets ORIG_HEAD): a recorded commit in its history and not in the
    # rebased one was dropped by the rebase. A commit outside it (adopted from another branch) stays.
    my $orig = $mode eq 'rebase' ? ( AAPP::Git::Refs::rev('ORIG_HEAD') )[1] : '';

    # The plan's recorded commits (AAPP::Doc::Plan's Commits field)
    my $doc = AAPP::Doc::Plan->plan_read($plan_file) // return 0;
    my @entries = grep { $_->{quoted} && $_->{sha} ne '' && $_->{sha} !~ /[^0-9a-fA-F]/ } AAPP::Doc::Plan::commits_parse( $doc->field('Commits') );
    return 0 if !@entries;

    my @shas;
    my %seen;
    my $changed = 0;

    foreach my $entry (@entries) {
        my $sha = $entry->{sha};

        # Check if mapped
        my $new_sha = '';
        foreach my $old ( keys %sha_map ) {
            if ( index( $old, $sha ) == 0 || index( $sha, $old ) == 0 ) {
                $new_sha = $sha_map{$old};
                last;
            }
        }

        my $s = $sha;
        if ( $new_sha ne '' ) {
            my ( undef, $short ) = AAPP::Git::Refs::short($new_sha);
            $s       = $short ne '' ? $short : $new_sha;
            $changed = 1;
        } elsif ( $orig ne '' ) {
            my ( $rc_was, $was ) = AAPP::Git::History::is_ancestor( $sha, $orig );
            my ( $rc_now, $now ) = AAPP::Git::History::is_ancestor( $sha, 'HEAD' );
            if ( $rc_was == RETURN_OK && $was && $rc_now == RETURN_OK && !$now ) {
                print STDERR "ℹ️  [AAPP Post-Rewrite] $sha left ${bound}'s Commits: the $mode dropped it (already upstream).\n";
                $changed = 1;
                next;
            }
        }

        if ( $seen{$s} ) {
            $changed = 1;
            next;
        }
        $seen{$s} = 1;
        push @shas, $s;
    }

    return 0 unless $changed;

    my $val = AAPP::Doc::Plan::commits_render(@shas);
    my $rel = 'current/' . File::Basename::basename($plan_file);
    # The rebase is made and cannot be refused: a plan with uncommitted edits is left as it is, and the
    # record it could not make is said and logged, for a person or a log watcher to repair.
    my ( undef, $dirty ) = AAPP::Git::Index::has_changes( { dir => AAPP::State::plans_root(), untracked => 0, paths => [$rel] } );
    if ($dirty) {
        print STDERR "⚠️  [AAPP Post-Rewrite] ${bound} has uncommitted edits; its Commits were not rewritten after the $mode (now: $val).\n";
        print STDERR "   Commit the edits with 'aapp plan commit $bound \"<what changed>\"', then record the commits again.\n";
        AAPP::Logger::log_event( 'commits', 'record', { status => 'refused', reason => 'uncommitted', plan_id => $bound, plan_file => $rel, mode => $mode, commits => [@shas] } );
        return 0;
    }
    require AAPP::Plan;
    return 0 if AAPP::Plan::plan_edit( $plan_file, sub { $_[0]->set_field( 'Commits', $val ); return 1 } ) != RETURN_OK;

    {
        delete local $ENV{GIT_DIR};
        delete local $ENV{GIT_WORK_TREE};
        delete local $ENV{GIT_INDEX_FILE};
        delete local $ENV{GIT_PREFIX};

        my $prc = AAPP::CommitEngine::plans_commit( "plan(record): ${bound} commits after $mode", $rel );
        if ( $prc != RETURN_OK ) {
            print STDERR "⚠️  [AAPP Post-Rewrite] Could not record ${bound}'s rewritten commits ($val).\n";
            print STDERR "   Fix the record: set '* **Commits:** $val' in .plans/$rel and run 'aapp plan commit $bound \"record commits after $mode\"'.\n";
            return 0;
        }
    }

    print STDERR "📝 [AAPP Post-Rewrite] ${bound}'s Commits: now $val.\n";
    return 0;
}

1;
