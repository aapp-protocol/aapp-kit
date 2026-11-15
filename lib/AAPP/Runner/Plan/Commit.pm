package AAPP::Runner::Plan::Commit;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::State  ();
use AAPP::Git::Index ();

our $USAGE = 'aapp plan commit <id> "<what changed>"';

# Usage     : AAPP::Runner::Plan::Commit->run($id, "<what changed>")
# Purpose   : 'aapp plan commit': commits an edit of a plan's text as 'plan(refine): <id> <what changed>',
#             from the plan's owning checkout. A frozen or in-development plan takes only task ticks and
#             Change Log lines. A group plan's new sections get their base lines first.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub run
{
    my ( $class, $query, $msg, @rest ) = @_;
    if ( !defined $query || $query eq '' || !defined $msg || $msg eq '' || @rest ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] Usage: $USAGE (a code change is committed with 'aapp commit')" );
        return RETURN_FAIL;
    }
    my $pf = AAPP::Plan::plan_file( $query, 'commit' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my %edit = ( kind => 'message', sub => 'edit', pid => $pid, args => [$msg] );
    if ( AAPP::Plan::owner_check( $pf, $pid ) != RETURN_OK || AAPP::Plan::edit_event( 'pre-refine', \%edit ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $subject = "plan(refine): $pid $msg";
    if ( AAPP::Plan::check_subject( $subject, $msg ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $rel   = 'current/' . File::Basename::basename($pf);
    my $plans = AAPP::State::plans_root();
    my ( undef, $changed ) = AAPP::Git::Index::has_changes( { dir => $plans, paths => [$rel] } );
    if ( !$changed ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] Nothing to commit: $rel has no changes." );
        return RETURN_FAIL;
    }
    if ( AAPP::Config::plan_status_is( $pf, 'frozen', 'in-development' ) ) {
        my $section = locked_change( $plans, $rel, $pf );
        if ( defined $section ) {
            AAPP::Logger::print_msg( 'ERROR', "[Plan] $pid is " . AAPP::Config::plan_status_text($pf) . ": only task ticks and Change Log lines change; '$section' changed." );
            return RETURN_FAIL;
        }
    }
    if ( AAPP::State::is_group_plan($pf) && AAPP::Plan::group_stamp($pf) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my ( $rc, $sha ) = AAPP::Plan::edit_commit( $subject, \%edit, $rel );
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    AAPP::Logger::print_msg( 'NOTICE', "📝 [Plan] $pid committed ($sha): $msg" );
    return RETURN_OK;
}

# Usage     : my $section = locked_change($plans_dir, 'current/P1-x.md', $plan_file)
# Purpose   : The first change to the plan since its last commit that is neither a task tick ('[ ]' <->
#             '[x]' on the same line) nor a line added under '## 📦 6. Change Log'.
# Returns   : The heading of the section it is in, or undef when every change is allowed.
sub locked_change
{
    my ( $plans, $rel, $pf ) = @_;
    my $new = AAPP::Plan::read_lines($pf) // [];
    my ( @minus, @plus, $at );
    my $check = sub {
        my $where = section_at( $new, $at );
        if ( @minus && @minus == @plus && !grep { !ticks( $minus[$_], $plus[$_] ) } 0 .. $#minus ) {
            return;
        }
        if ( !@minus && $where =~ $AAPP::Plan::CHANGE_LOG_RE ) {
            return;
        }
        return $where;
    };
    my ( undef, $diff ) = AAPP::Git::Index::diff_text( { dir => $plans, against => 'HEAD', unified => 0, paths => [$rel] } );
    foreach my $line ( split( /\n/, $diff ) ) {
        if ( $line =~ /^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@/ ) {
            if ( defined $at ) {
                my $bad = $check->();
                return $bad if defined $bad;
            }
            $at    = $1;
            @minus = ();
            @plus  = ();
        } elsif ( defined $at && $line =~ /^-(.*)$/s && $line !~ /^--- / ) {
            push @minus, $1;
        } elsif ( defined $at && $line =~ /^\+(.*)$/s && $line !~ /^\+\+\+ / ) {
            push @plus, $1;
        }
    }
    return defined $at ? $check->() : undef;
}

# Usage     : if ( ticks($old, $new) ) { ... }
# Purpose   : Whether two lines differ only in a check box being ticked or unticked.
# Returns   : 1 or 0.
sub ticks
{
    my ( $old, $new ) = @_;
    my $re = qr/^(\s*[-*]\s*)\[[ xX]\](.*)$/s;
    my @o  = $old =~ $re;
    my @n  = $new =~ $re;
    return @o && @n && $o[0] eq $n[0] && $o[1] eq $n[1] ? 1 : 0;
}

# Usage     : my $heading = section_at(\@lines, $line_number)
# Purpose   : The '## ' heading above a line (1-based), or the header before the first one.
# Returns   : The heading text, or 'header'.
sub section_at
{
    my ( $lines, $n ) = @_;
    my $i = ( $n // 1 ) - 1;
    $i = $#{$lines} if $i > $#{$lines};
    for ( ; $i >= 0 ; $i-- ) {
        if ( $lines->[$i] =~ /^## / ) {
            return $lines->[$i];
        }
    }
    return 'header';
}

1;
