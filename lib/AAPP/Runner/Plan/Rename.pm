package AAPP::Runner::Plan::Rename;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL);
use AAPP::Doc ();
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::State  ();
use AAPP::Git::Index ();
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::Runner::Plan::Draft ();
use AAPP::Util   ();

# 'rename <id> <new-slug>'
our %SPEC = (
    verb    => 'plan rename',
    targets => [ $AAPP::Runner::Plan::PLAN, { name => 'new-slug', count => 'one' } ],
    texts   => 0,
);

# Usage     : AAPP::Runner::Plan::Rename->run($id, $new_slug)
# Purpose   : 'aapp plan rename': renames a plan's file to P<n>-<new-slug>.md, repairs the issue and queue
#             links that point at it and a buffer that names it, in one commit.
# Returns   : The result: plan_id, file, commit, links; a refusal before any change on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    my ( $r_rc, $message ) = rename_plan( @{ $parsed->{targets} }, \%data );
    if ( $r_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $message, $r_rc );
    }
    return AAPP::Runner::Plan::result( $message, \%data );
}

# Usage     : my $message = subject('P-12', 'P12-new-slug.md')
# Purpose   : The rename's commit message: always the subject 'plan(rename): <id> file renamed', the new
#             name in the body, so no slug makes the subject too long (#260).
# Returns   : The message.
sub subject
{
    my ( $pid, $new ) = @_;
    return "plan(rename): $pid file renamed\n\nThe plan file is now current/$new.";
}

# Usage     : my ( $rc, $message ) = rename_plan($id, $new_slug, \%data)
# Purpose   : The checks, the move and the link repairs, in one commit; %data gets the plan's fields.
# Returns   : (RETURN_OK, message), or (RETURN_FAIL, message).
sub rename_plan
{
    my ( $query, $raw, $data ) = @_;
    my ( $p_rc, $pf ) = AAPP::Plan::plan_file( $query, 'rename' );
    if ( $p_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $pf );
    }
    my $pid  = AAPP::Plan::id_of($pf);
    my %edit = ( kind => 'slug', sub => 'slug', pid => $pid, args => [ 'slug', $raw ] );
    my ( $o_rc, $o_why ) = AAPP::Plan::owner_check( $pf, $pid );
    if ( $o_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $o_why );
    }
    my ( $e_rc, $e_why ) = AAPP::Plan::edit_event( 'pre-refine', \%edit );
    if ( $e_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $e_why );
    }
    my $old  = File::Basename::basename($pf);
    my $slug = AAPP::Runner::Plan::Draft::slug_of($raw);
    if ( $slug eq '' ) {
        return ( RETURN_FAIL, "[Plan] The new slug is empty after normalisation: '$raw'." );
    }
    require AAPP::Runner::Plan;
    if ( AAPP::Runner::Plan::is_word($slug) ) {
        return ( RETURN_FAIL, "[Plan] '$slug' is a plan word ('aapp plan $slug'); name the plan otherwise." );
    }
    my $new   = ( $old =~ s/-.*//r ) . "-$slug.md";
    my $plans = AAPP::State::plans_root();
    if ( $new eq $old ) {
        return ( RETURN_FAIL, "[Plan] $old already has that name." );
    }
    if ( -e "$plans/current/$new" ) {
        return ( RETURN_FAIL, "[Plan] current/$new already exists." );
    }
    my ( undef, $changed ) = AAPP::Git::Index::has_changes( { dir => $plans, paths => ["current/$old"] } );
    if ($changed) {
        return ( RETURN_FAIL, "[Plan] current/$old has uncommitted edits; commit them with 'aapp plan commit $query \"<what changed>\"' first." );
    }
    my $subject = subject( $pid, $new );
    my ( $m_rc, $m_why ) = AAPP::Plan::plan_move( "$plans/current/$old", "$plans/current/$new" );
    if ( $m_rc != RETURN_OK ) {
        return ( RETURN_FAIL, "[Plan] Could not rename current/$old: $m_why" );
    }
    my $title = join( ' ', map { ucfirst( lc($_) ) } split( /-/, $slug ) );
    my @steps = (
        [   AAPP::Plan::plan_edit( "$plans/current/$new", sub {
                my ($doc) = @_;
                return 0 if !defined $doc->{blocks}[0][0] || ref( $doc->{blocks}[0][0] ) || $doc->{blocks}[0][0] !~ /^(\#\s+[^:\r\n]+:\s*).*?(\r?\n|\z)/;
                $doc->{blocks}[0][0] = $1 . $title . $2;
                return 1;
            } )
        ],
        [ AAPP::Plan::change_log_add( "$plans/current/$new", "File renamed from $old to $new." ) ],
    );
    foreach my $step (@steps) {
        AAPP::Logger::print_msg( RETURN_WARN, $step->[1], 1 ) if $step->[0] != RETURN_OK;
    }
    my $count = AAPP::Plan::ledger_relink( "current/$old", "current/$new" );
    if ( !defined $count ) {
        return ( RETURN_FAIL, "[Plan] Could not write the issue links to current/$new." );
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
        return ( RETURN_FAIL, $sha );
    }
    %{$data} = ( plan_id => $pid, file => "current/$new", commit => $sha, links => $count );
    return ( RETURN_OK, "📝 [Plan] $pid renamed to $new ($sha); $count issue " . ( $count == 1 ? 'link' : 'links' ) . ' repaired' );
}

1;
