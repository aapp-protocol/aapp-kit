package AAPP::Runner::Plan::Tdd;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::CommitEngine ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::Doc::Plan ();
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::Runner ();
use AAPP::Runner::Plan ();
use AAPP::State  ();
use AAPP::Util   ();

# 'tdd ( <id> | <slug> )'
our %SPEC = (
    verb    => 'plan tdd',
    targets => [ { name => 'id', count => 'one' } ],
    texts   => 0,
);

# The headings and notes the word adds.
our @TESTS_HEAD = ( '### 🧪 Required Tests (Failure & Boundary Assertions)',
    '> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`', '' );
our @FILES_HEAD = ( '### 🧪 Required Test Files', "> Test files that must prove this plan's failure cases. Frozen with the blast radius.", '' );

# Usage     : AAPP::Runner::Plan::Tdd->run($id | $new_slug)
# Purpose   : 'aapp plan tdd': adds the failure-first test sections to an incubator plan (§3 Required
#             Tests, §4 Required Test Files) and commits them; a new slug is drafted first.
# Returns   : The result: plan_id, file; a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data;
    return AAPP::Runner::Plan::outcome( sub { return declare( $parsed->{targets}[0], \%data ) }, 'No test sections were declared.', sub { return \%data } );
}

# Usage     : my $rc = declare($id_or_slug, \%data)
# Purpose   : The sections added and committed; %data gets the plan's id and file.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub declare
{
    my ( $query, $data ) = @_;
    my $pf = AAPP::Plan::plan_file_quiet( $query, 'tdd' );
    if ( !defined $pf ) {
        if ( $query =~ /^[0-9]+$|^P-?[0-9]+$|^P[0-9]+-|\.md$|^#/ ) {
            AAPP::Logger::print_msg( 'ERROR', "[Plan Switchboard] Plan '$query' not found in " . AAPP::State::plans_root() . '/current/.' );
            return RETURN_FAIL;
        }
        require AAPP::Runner;
        require AAPP::Runner::Plan::Draft;
        if ( AAPP::Runner::render( 'plan draft', AAPP::Runner::Plan::Draft->run($query) ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        $pf = AAPP::Plan::plan_file( $query, 'tdd' );
        if ( !defined $pf ) {
            return RETURN_FAIL;
        }
    }
    if ( AAPP::Plan::refuse_unless_incubator( $pf, 'TDD' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $declared = 0;
    my $rc       = AAPP::Plan::plan_edit(
        $pf,
        sub {
            my ($doc) = @_;
            if ( $doc->sub_block( 'Implementation Steps', 'Required Tests' ) || $doc->sub_block( 'Blast Radius', 'Required Test Files' ) ) {
                $declared = 1;
                return 0;
            }
            inject($doc);
            return 1;
        }
    );
    if ($declared) {
        AAPP::Logger::print_msg( 'ERROR', '[TDD Refusal] Plan already has TDD failure test sections declared.' );
        return RETURN_FAIL;
    }
    if ( $rc != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my $pid = AAPP::Plan::id_of($pf);
    my $rel = 'current/' . File::Basename::basename($pf);
    if ( AAPP::CommitEngine::plans_commit( "plan(refine): declare failure tests for $pid", $rel ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    AAPP::Plan::hook( 'post-tdd', AAPP::Plan::hook_data( command => '"plan"', event => '"tdd"', plan_id => AAPP::JSON::json_str($pid), plan_file => AAPP::JSON::json_str($rel) ) );
    AAPP::Logger::log_event( 'tdd', 'tdd', { id => $pid, file => $rel } );
    @{$data}{qw(plan_id file)} = ( $pid, $rel );
    AAPP::Logger::print_msg( 'NOTICE', '🧪 [TDD] Declared failure test sections in ' . File::Basename::basename($pf) . '.' );
    AAPP::Plan::say_line("   Next: Enumerate failure assertions in §3 and declared test files in §4 (via '/aapp-tdd' or manual edit).");
    return RETURN_OK;
}

# Usage     : inject($doc)
# Purpose   : '### 🧪 Required Tests' before the Implementation Steps section's first sub-block (or at its
#             end when it has none) and '### 🧪 Required Test Files' before the Blast Radius section's Out
#             of Bounds (or at its end), as sub-blocks of their sections.
# Returns   : 1
sub inject
{
    my ($doc) = @_;
    my $eol = $doc->{eol};
    my $block = sub { [ map { $_ . $eol } @_ ] };
    my ( $steps, $si ) = $doc->sub_blocks('Implementation Steps');
    if ($steps) {
        my ($first) = grep { ref( $steps->[$_] ) } 0 .. $#{$steps};
        my $at = $first // scalar( @{$steps} );
        AAPP::Doc::insert( $steps, $si, $at, $block->(@TESTS_HEAD) );
        $si->{ ( AAPP::Doc::heading( $TESTS_HEAD[0] ) )[1] } = $at;
    }
    my ( $radius, $ri ) = $doc->sub_blocks('Blast Radius');
    if ($radius) {
        my ($oob) = grep { ref( $radius->[$_] ) && index( ( AAPP::Doc::heading( $radius->[$_][0] ) )[1], 'Out of Bounds' ) == 0 } 0 .. $#{$radius};
        if ( defined $oob ) {
            AAPP::Doc::insert( $radius, $ri, $oob, $block->(@FILES_HEAD) );
        } else {
            AAPP::Doc::append( $radius, $block->( '', @FILES_HEAD ) );
            $oob = $#{$radius};
        }
        $ri->{ ( AAPP::Doc::heading( $FILES_HEAD[0] ) )[1] } = $oob;
    }
    return 1;
}

1;
