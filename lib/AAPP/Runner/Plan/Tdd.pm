package AAPP::Runner::Plan::Tdd;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::CommitEngine ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Plan   ();
use AAPP::State  ();

# The headings and notes the word adds.
our @TESTS_HEAD = ( '### 🧪 Required Tests (Failure & Boundary Assertions)',
    '> Test assertions that must fail before implementation and pass upon completion. Format: `path::test_name -> asserts <condition>`', '' );
our @FILES_HEAD = ( '### 🧪 Required Test Files', "> Test files that must prove this plan's failure cases. Frozen with the blast radius.", '' );

# Usage     : AAPP::Runner::Plan::Tdd->run($id | $new_slug)
# Purpose   : 'aapp plan tdd': adds the failure-first test sections to an incubator plan (§3 Required
#             Tests, §4 Required Test Files) and commits them; a new slug is drafted first.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub run
{
    my ( $class, $query ) = @_;
    if ( !defined $query || $query eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan Switchboard] You must specify a target plan for 'tdd'." );
        return RETURN_FAIL;
    }
    my $pf = AAPP::Plan::plan_file_quiet( $query, 'tdd' );
    if ( !defined $pf ) {
        if ( $query =~ /^[0-9]+$|^P-?[0-9]+$|^P[0-9]+-|\.md$|^#/ ) {
            AAPP::Logger::print_msg( 'ERROR', "[Plan Switchboard] Plan '$query' not found in " . AAPP::State::plans_root() . '/current/.' );
            return RETURN_FAIL;
        }
        require AAPP::Runner::Plan::Draft;
        if ( AAPP::Runner::Plan::Draft->run($query) != RETURN_OK ) {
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
    my $lines = AAPP::Plan::read_lines($pf) // [];
    if ( grep {/###\s*🧪\s*Required Test/} @{$lines} ) {
        AAPP::Logger::print_msg( 'ERROR', '[TDD Refusal] Plan already has TDD failure test sections declared.' );
        return RETURN_FAIL;
    }
    if ( AAPP::Plan::write_lines( $pf, inject($lines) ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my $pid = AAPP::Plan::id_of($pf);
    my $rel = 'current/' . File::Basename::basename($pf);
    if ( AAPP::CommitEngine::plans_commit( "plan(refine): declare failure tests for $pid", $rel ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    AAPP::Plan::hook( 'post-tdd', AAPP::Plan::hook_data( command => '"plan"', event => '"tdd"', plan_id => AAPP::JSON::json_str($pid), plan_file => AAPP::JSON::json_str($rel) ) );
    AAPP::Logger::log_event( 'tdd', 'tdd', { id => $pid, file => $rel } );
    AAPP::Logger::print_msg( 'NOTICE', '🧪 [TDD] Declared failure test sections in ' . File::Basename::basename($pf) . '.' );
    AAPP::Plan::say_line("   Next: Enumerate failure assertions in §3 and declared test files in §4 (via '/aapp-tdd' or manual edit).");
    return RETURN_OK;
}

# Usage     : my $out = inject(\@lines)
# Purpose   : The plan with '### 🧪 Required Tests' before §3's first sub-heading (or at §4 when §3 has
#             none) and '### 🧪 Required Test Files' before §4's Out of Bounds or closing rule (or at the end).
# Returns   : Array ref of lines.
sub inject
{
    my ($lines) = @_;
    my ( $in3, $in4, $ins3, $ins4 ) = ( 0, 0, 0, 0 );
    my @out;
    foreach my $line ( @{$lines} ) {
        if ( $line =~ /^## (?:[^0-9]*\s)?3\./ ) {
            ( $in3, $in4 ) = ( 1, 0 );
        }
        if ( $line =~ /^## (?:[^0-9]*\s)?4\./ ) {
            if ( $in3 && !$ins3 ) {
                push @out, @TESTS_HEAD;
                $ins3 = 1;
            }
            ( $in3, $in4 ) = ( 0, 1 );
        }
        if ( $line =~ /^## (?:[^0-9]*\s)?5\./ ) {
            ( $in3, $in4 ) = ( 0, 0 );
        }
        if ( $in3 && !$ins3 && $line =~ /^### / ) {
            push @out, @TESTS_HEAD;
            $ins3 = 1;
        }
        if ( $in4 && !$ins4 && ( $line =~ /^###\s*🛑/ || $line =~ /^---/ ) ) {
            push @out, @FILES_HEAD;
            $ins4 = 1;
        }
        push @out, $line;
    }
    if ( $in4 && !$ins4 ) {
        push @out, '', @FILES_HEAD;
    }
    return \@out;
}

1;
