package AAPP::Hooks::PreCommitDevelop;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_ERROR RETURN_FAIL);
use AAPP::Logger ();
use AAPP::Signals ();
use AAPP::Paths ();

# Usage     : my $rc = AAPP::Hooks::PreCommitDevelop->run()
# Purpose   : Master entrypoint for develop-only kit authoring pre-commit gate.
#             Verifies the syntax of the kit's Perl and shell files, and correspondence between
#             lib/verbs.tsv and documentation / test suites.
# Returns   : 0 on success, 1 on a syntax or correspondence failure.
sub run
{
    my ($class) = @_;
    AAPP::Logger::hook_start('pre-commit-develop');
    AAPP::Signals::install();
    my $root = AAPP::Paths::resolve()->{root};
    return 0 unless defined $root && -d $root;

    require AAPP::Git::Index;
    my ( undef, $staged_paths ) = AAPP::Git::Index::staged_paths();
    my @staged = grep { -f "$root/$_" } @{$staged_paths};
    return 0 unless @staged;

    # 1. Kit-specific Perl syntax compilation check
    my @perl_files = grep {
        m{\.(?:pm|pl|t)$} ||
        ( -x "$root/$_" && do {
            open( my $fh, '<', "$root/$_" );
            my $first = <$fh> // '';
            close($fh);
            $first =~ /^#!\s*\/.*perl/;
        } )
    } @staged;

    my $lib_dir = -d "$root/lib" ? "$root/lib" : '';
    foreach my $pf (@perl_files) {
        my $full_p = "$root/$pf";
        my @cmd = ('perl');
        push @cmd, "-I$lib_dir" if $lib_dir ne '';
        push @cmd, ( '-c', $full_p );
        # External perl execution required for kit perl compilation syntax check
        my $rc = system(@cmd);
        if ( $rc != 0 ) {
            AAPP::Logger::print_msg( RETURN_FAIL, "Perl Compilation Error in staged kit file: $pf", 0 );
            return 1;
        }
    }

    # 2. The kit's shell files parse
    foreach my $sf ( grep {/\.(?:sh|bash)$/} @staged ) {
        # External bash execution required for the kit's shell syntax check
        my $rc = system( 'bash', '-n', "$root/$sf" );
        if ( $rc != 0 ) {
            AAPP::Logger::print_msg( RETURN_FAIL, "Bash Syntax Error in staged kit file: $sf", 0 );
            return 1;
        }
    }

    # 3. Verb contract correspondence check
    my @touched_contracts = grep { m{^(?:lib/verbs\.tsv|lib/docs/verbs/|lib/docs/core/|t/core/|t/verb/)} } @staged;
    return 0 unless @touched_contracts;

    my $check = "$root/t/core/verb_contracts.t";
    if ( !-f $check ) {
        AAPP::Logger::print_msg( RETURN_FAIL, "Contract check missing: $check\n"
                . '   This engine belongs to the kit repository; remove .githooks/aapp-pre-commit-develop elsewhere.', 0 );
        return 1;
    }

    # External perl execution required to execute the kit developer contract test suite
    my @check_cmd = ('perl');
    push @check_cmd, "-I$lib_dir" if $lib_dir ne '';
    push @check_cmd, $check;
    my $cmd_str = join( ' ', map { qq("$_") } @check_cmd );
    my $out     = `$cmd_str 2>&1`;
    my $rc      = $? >> 8;
    if ( $rc != 0 ) {
        my @found = grep { /^(?:not ok |#|FAIL |\[ ERROR)/ || /Error:/ } split( /\n/, $out );
        AAPP::Logger::print_msg( RETURN_FAIL, join( "\n   ", 'Verb contract correspondence failed (lib/verbs.tsv <-> lib/docs/verbs/):', @found,
                'Every daily verb needs a contract, and every test a contract names must exist.' ), 0 );
        return 1;
    }

    return 0;
}

1;
