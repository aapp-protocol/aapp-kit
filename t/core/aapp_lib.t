package AAPP::T::Core::AappLib;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/aapp_lib.md. Run alone: prove -l t/core/aapp_lib.t

sub test_aapp_os_branches
{
    my ($self) = @_;
    AAPP::Tests::write_text( 'proc_linux', "Linux version 6.8.0 (gcc) #1 SMP\n" );
    AAPP::Tests::write_text( 'proc_wsl',   "Linux version 5.15.153.1-microsoft-standard-WSL2\n" );
    foreach my $case ( [ 'Linux', 'proc_linux', 'linux' ], [ 'Linux', 'proc_wsl', 'wsl' ], [ 'Linux', 'no_such_file', 'linux' ], [ 'Darwin', 'proc_linux', 'darwin' ],
        [ 'MINGW64_NT-10.0-19045', 'proc_linux', 'windows' ], [ 'MSYS_NT-10.0', 'proc_linux', 'windows' ], [ 'CYGWIN_NT-10.0', 'proc_linux', 'windows' ],
        [ 'FreeBSD', 'proc_linux', 'bsd' ], [ 'OpenBSD', 'proc_linux', 'bsd' ], [ 'NetBSD', 'proc_linux', 'bsd' ], [ 'SunOS', 'proc_linux', 'unknown' ] )
    {
        $self->eq_or_die( $self->lib_call( 'paths', 'aapp_os', $case->[0], $case->[1] )->{ret}[0], $case->[2], "aapp_os $case->[0]" );
    }
    $self->match_or_die( $self->lib_call( 'paths', 'aapp_os' )->{ret}[0], qr/^(?:linux|darwin|windows|wsl|bsd|unknown)$/, 'the live system' );
    return 1;
}

sub test_pickup_entry_split
{
    my ($self) = @_;
    my $split = sub { join( "\t", @{ $self->lib_call( 'text', 'pickup_entry_split', $_[0] )->{ret} } ) };
    $self->eq_or_die( $split->('- [ ] Verbosity Budget: keep agents to the essence: always.'), "Verbosity Budget\tkeep agents to the essence: always.", 'title and text' );
    $self->eq_or_die( $split->('- [ ] Configuration Manager CLI (`aapp config: set`): add a manifest'),
        "Configuration Manager CLI (`aapp config: set`)\tadd a manifest", 'a colon inside backticks' );
    $self->eq_or_die( $split->('- [ ] an idea with no title at all'),   "\tan idea with no title at all",   'no title' );
    $self->eq_or_die( $split->('Plain Title: text without the marker'), "Plain Title\ttext without the marker", 'no marker' );
    return 1;
}

# The subs that left AAPP::State (P-229 §2.1 but the counts, §2.4, §2.5) and its plan copy.
our @LEFT_STATE = qw(
    plan_field plan_id plan_worktree plan_base plan_base_branch plan_commits _base_parts
    effective_status is_in_flight plan_also_closes plan_changelog_decl
    is_group_plan plan_kind group_members group_landing group_branch
    plan_target_paths plan_oob_paths oob_covered text_section_paths plan_required_test_files
    plan_has_required_test_files _section_paths _section_views _paths_in
    plan_required_tests plan_tdd_correspondence plan_section _subsection_lines _sub_lines
    amend_requests amend_corrections amend_decisions amend_refreshes amend_deviations parse_request
    request_holders granted_paths claims_for_path open_ledgers ledger_file _view
    commit_mode changelog_mode subject_max_len plan_commit_mode
    next_plan_id allocate_plan_id normalize_plan_id
    issue_text_file issue_text_get issue_text_counts issue_notes_counted state_file
    file_lines forget is_shared_doc
    resolve_plan_path _scope_files _name_glob _find_plan_path _find_in_current _find_in_ledgers
    _scope_plans _scope_ledgers _ledger_call _linked_file
);

sub test_state_parses_nothing
{
    my ($self) = @_;
    require AAPP::State;
    no strict 'refs';
    no warnings 'once';
    my @still = grep { defined &{"AAPP::State::$_"} } @LEFT_STATE;
    $self->eq_or_die( join( ' ', @still ), '', 'no moved sub is defined in AAPP::State' );
    $self->true_or_die( !%AAPP::State::plan_views && !%AAPP::State::files, 'State keeps no plan copy and no file cache' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
