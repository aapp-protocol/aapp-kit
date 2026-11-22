package AAPP::Runner::Plan::Rename;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Doc ();
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::State  ();
use AAPP::Git::Index ();
use AAPP::Runner::Plan::Draft ();

# Usage     : AAPP::Runner::Plan::Rename->run($id, $new_slug)
# Purpose   : 'aapp plan rename': renames a plan's file to P<n>-<new-slug>.md, repairs the issue and queue
#             links that point at it and a buffer that names it, in one commit.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub run
{
    my ( $class, $query, $raw, @rest ) = @_;
    if ( !defined $raw || $raw eq '' || @rest ) {
        AAPP::Logger::print_msg( 'ERROR', '[Plan] Usage: aapp plan rename <id> <new-slug>' );
        return RETURN_FAIL;
    }
    my $pf = AAPP::Plan::plan_file( $query, 'rename' );
    if ( !defined $pf ) {
        return RETURN_FAIL;
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my %edit = ( kind => 'slug', sub => 'slug', pid => $pid, args => [ 'slug', $raw ] );
    if ( AAPP::Plan::owner_check( $pf, $pid ) != RETURN_OK || AAPP::Plan::edit_event( 'pre-refine', \%edit ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $old  = File::Basename::basename($pf);
    my $slug = AAPP::Runner::Plan::Draft::slug_of($raw);
    if ( $slug eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] The new slug is empty after normalisation: '$raw'." );
        return RETURN_FAIL;
    }
    require AAPP::Runner::Plan;
    if ( AAPP::Runner::Plan::is_word($slug) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] '$slug' is a plan word ('aapp plan $slug'); name the plan otherwise." );
        return RETURN_FAIL;
    }
    my $new   = ( $old =~ s/-.*//r ) . "-$slug.md";
    my $plans = AAPP::State::plans_root();
    if ( $new eq $old ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] $old already has that name." );
        return RETURN_FAIL;
    }
    if ( -e "$plans/current/$new" ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] current/$new already exists." );
        return RETURN_FAIL;
    }
    my ( undef, $changed ) = AAPP::Git::Index::has_changes( { dir => $plans, paths => ["current/$old"] } );
    if ($changed) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] current/$old has uncommitted edits; commit them with 'aapp plan commit $query \"<what changed>\"' first." );
        return RETURN_FAIL;
    }
    my $subject = "plan(refine): $pid renamed to $new";
    if ( AAPP::Plan::check_subject( $subject, "renamed to $new" ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( AAPP::Plan::plan_move( "$plans/current/$old", "$plans/current/$new" ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] Could not rename current/$old." );
        return RETURN_FAIL;
    }
    my $title = join( ' ', map { ucfirst( lc($_) ) } split( /-/, $slug ) );
    AAPP::Plan::plan_edit( "$plans/current/$new", sub {
        my ($doc) = @_;
        return 0 if !defined $doc->{blocks}[0][0] || ref( $doc->{blocks}[0][0] ) || $doc->{blocks}[0][0] !~ /^(\#\s+[^:\r\n]+:\s*).*?(\r?\n|\z)/;
        $doc->{blocks}[0][0] = $1 . $title . $2;
        return 1;
    } );
    AAPP::Plan::change_log_add( "$plans/current/$new", "File renamed from $old to $new." );
    my $count = AAPP::Plan::ledger_relink( "current/$old", "current/$new" );
    if ( !defined $count ) {
        return RETURN_FAIL;
    }
    my $buf = AAPP::State::active_buffer_file();
    my $act = AAPP::Plan::buffer_value($buf);
    if ( $act ne '' && ( $act eq $old || $act eq ( $old =~ s/\.md$//r ) ) && open( my $out, '>', $buf ) ) {
        print {$out} ( $new =~ s/\.md$//r ), "\n";
        close($out);
    }
    my @paths = ( "current/$old", "current/$new" );
    push @paths, AAPP::State::ledger_commit_paths( 'issues', 'roadmap' ) if $count > 0;
    my ( $rc, $sha ) = AAPP::Plan::edit_commit( $subject, \%edit, @paths );
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    AAPP::Logger::print_msg( 'NOTICE', "📝 [Plan] $pid renamed to $new ($sha); $count issue " . ( $count == 1 ? 'link' : 'links' ) . ' repaired' );
    return RETURN_OK;
}

1;
