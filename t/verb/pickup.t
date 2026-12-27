package AAPP::T::Verb::Pickup;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Path ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/pickup.md. Run alone: prove -l t/verb/pickup.t

# Usage     : fixture($self)
# Purpose   : Initializes an empty git repository in the sandbox with .plans worktree.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_project();
    # Ensure fresh 4-field pickup file
    AAPP::Tests::write_text( '.plans/pickup.md', "# 💡 Pickup Queue (Unprocessed Ideas)\n\n" );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', 'pickup.md' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'prep pickup.md', '--no-verify' );
    return 1;
}

# Usage     : my $subject = last_subject($self)
# Purpose   : The subject of the last commit in the .plans worktree.
# Returns   : The subject line.
sub last_subject
{
    my ($self) = @_;
    my $out = $self->ok_cmd( 'git', '-C', '.plans', 'log', '-1', '--format=%s' )->{out};
    chomp($out);
    return $out;
}

sub test_list_empty_and_populated
{
    my ($self) = @_;

    my $r_empty = $self->verb_call( 'pickup', 'list' );
    $self->eq_or_die( $r_empty->{exit}, 0, 'list empty exits 0' );
    $self->match_or_die( $r_empty->{out}, qr/No open pickup ideas found/, 'mentions no ideas' );

    my $r_add = $self->verb_call( 'pickup', 'add', 'file', 'note.md', 'Test Listing Idea', 'Description for listing' );
    $self->true_or_die( $r_add->{exit} == 0, "add exits 0: " . ( $r_add->{err} // "" ) . " " . ( $r_add->{out} // "" ) );

    my $r_list = $self->verb_call( 'pickup', 'list' );
    $self->eq_or_die( $r_list->{exit}, 0, 'list exits 0' );
    $self->match_or_die( $r_list->{out}, qr/Test Listing Idea/, 'lists idea title' );
    $self->match_or_die( $r_list->{out}, qr/today/,             'displays relative age today' );

    my $r_json = $self->verb_call( 'pickup', 'list', 'json' );
    $self->eq_or_die( $r_json->{exit}, 0, 'list json exits 0' );
    $self->match_or_die( $r_json->{out}, qr/"command":\s*"pickup list"/,     'json command pickup list' );
    $self->match_or_die( $r_json->{out}, qr/"title":\s*"Test Listing Idea"/, 'json has idea title' );
    $self->match_or_die( $r_json->{out}, qr/"total":\s*1,\s*"shown":\s*1,/,  'the counts are numbers' );

    return 1;
}

sub test_bare_pickup_advisory
{
    my ($self) = @_;
    my $r_add = $self->verb_call( 'pickup', 'add', 'Bare Noun Idea', 'Listed only by list' );
    $self->eq_or_die( $r_add->{exit}, 0, 'add exits 0', $r_add->{err} );
    my $bare = $self->verb_call('pickup');
    $self->eq_or_die( $bare->{exit}, 0, 'a bare pickup exits 0', $bare->{err} );
    $self->match_or_die( $bare->{out}, qr/aapp pickup <word>: list, categories, .*; see 'aapp help pickup'/, 'it answers the advisory' );
    $self->true_or_die( $bare->{out} !~ /Bare Noun Idea/, 'and lists nothing', $bare->{out} );
    $self->match_or_die( $self->verb_call( 'pickup', 'list' )->{out}, qr/Bare Noun Idea/, 'pickup list lists' );
    return 1;
}

sub test_list_search_keyword
{
    my ($self) = @_;

    $self->verb_call( 'pickup', 'add', 'Parser Rewrite', 'Rewrite the parser' );
    $self->verb_call( 'pickup', 'add', 'Faster Status', 'Cache the briefing' );

    my $r = $self->verb_call( 'pickup', 'list', 'search', 'parser' );
    $self->eq_or_die( $r->{exit}, 0, 'search exits 0' );
    $self->match_or_die( $r->{out}, qr/Parser Rewrite/, 'the matching idea is listed' );
    $self->true_or_die( index( $r->{out}, 'Faster Status' ) < 0, 'the other idea is not' );

    my $both = $self->verb_call( 'pickup', 'list', 'search', 'cache', 'search', 'briefing' );
    $self->match_or_die( $both->{out}, qr/Faster Status/, 'every search word must match' );

    my $bare = $self->verb_call( 'pickup', 'list', 'parser' );
    $self->eq_or_die( $bare->{exit}, 1, 'a bare word is refused' );
    $self->match_or_die( $bare->{err}, qr/see 'aapp help pickup'/, 'pointing to the help' );

    return 1;
}

sub test_add_file_keyword_texts_last
{
    my ($self) = @_;

    my $r = $self->verb_call( 'pickup', 'add', 'file', 'note.md', 'Keyword Idea', 'Its description' );
    $self->eq_or_die( $r->{exit}, 0, 'add with file keyword exits 0' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/pickup.md'), qr/Keyword Idea : note\.md : Its description/, 'the file in its cell' );
    $self->eq_or_die( last_subject($self), 'pickup(add): Keyword Idea', 'the subject names its event' );

    my $three = $self->verb_call( 'pickup', 'add', 'Three Texts', 'other.md', 'A description' );
    $self->eq_or_die( $three->{exit}, 1, 'three texts are refused' );
    $self->match_or_die( $three->{err}, qr/see 'aapp help pickup'/, 'pointing to the help' );
    $self->true_or_die( index( AAPP::Tests::read_text('.plans/pickup.md'), 'Three Texts' ) < 0, 'nothing written' );

    return 1;
}

sub test_add_cli_and_stdin
{
    my ($self) = @_;

    # CLI positional
    my $r_add = $self->verb_call( 'pickup', 'add', 'CLI Title', 'CLI Description' );
    $self->eq_or_die( $r_add->{exit}, 0, 'cli add exits 0' );
    my $text = AAPP::Tests::read_text('.plans/pickup.md');
    $self->match_or_die( $text, qr/CLI Title :  : CLI Description/, 'line formatted with empty file cell' );

    # Stdin JSON single with content
    my $json_payload = '{"title": "Stdin Title", "category": "auth", "file": "stdin.md", "description": "Stdin Desc", "content": "# Hello Auth"}';
    my $r_stdin = $self->verb_call( { stdin => $json_payload }, 'pickup', 'add', 'stdin' );
    $self->eq_or_die( $r_stdin->{exit}, 0, 'stdin add exits 0' );
    $self->file_exists_or_die('.plans/pickup/sort/auth/stdin.md');
    $self->eq_or_die( AAPP::Tests::read_text('.plans/pickup/sort/auth/stdin.md'), "# Hello Auth", 'detail content written' );

    # Refuse duplicate title
    my $r_dup = $self->verb_call( 'pickup', 'add', 'CLI Title', 'Another Desc' );
    $self->eq_or_die( $r_dup->{exit}, 1, 'duplicate title refused' );

    return 1;
}

sub test_edit_key_file_texts_last
{
    my ($self) = @_;

    $self->verb_call( 'pickup', 'add', 'Old Idea', 'Old description' );
    my $r = $self->verb_call( 'pickup', 'edit', 'Old Idea', 'file', 'other.md', 'New Idea', 'New description' );
    $self->eq_or_die( $r->{exit}, 0, 'edit with file keyword exits 0' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/pickup.md'), qr/New Idea : other\.md : New description/, 'every field written' );
    $self->eq_or_die( last_subject($self), 'pickup(edit): New Idea', 'the subject names its event' );

    return 1;
}

sub test_edit_and_delete
{
    my ($self) = @_;

    $self->verb_call( 'pickup', 'add', 'file', 'note.md', 'Editable Idea', 'Old description' );
    $self->verb_call( 'pickup', 'list' );    # Record fingerprint

    # Edit by title
    my $r_edit = $self->verb_call( 'pickup', 'edit', 'Editable Idea', 'Renamed Idea', 'New description' );
    $self->eq_or_die( $r_edit->{exit}, 0, 'edit exits 0' );
    my $text = AAPP::Tests::read_text('.plans/pickup.md');
    $self->match_or_die( $text, qr/Renamed Idea : note\.md : New description/, 'updated fields in pickup.md, the file kept' );

    # Delete by exact title
    my $r_del = $self->verb_call( 'pickup', 'delete', 'Renamed Idea' );
    $self->eq_or_die( $r_del->{exit}, 0, 'delete exits 0' );
    my $text_after = AAPP::Tests::read_text('.plans/pickup.md');
    $self->true_or_die( index( $text_after, 'Renamed Idea' ) < 0, 'line removed from pickup.md' );

    return 1;
}

sub test_fingerprint_guard
{
    my ($self) = @_;

    $self->verb_call( 'pickup', 'add', 'Guarded Idea', 'Desc' );
    $self->verb_call( 'pickup', 'list' );    # Records fingerprint

    # Tamper with pickup.md directly behind git's back
    my $raw = AAPP::Tests::read_text('.plans/pickup.md');
    AAPP::Tests::write_text( '.plans/pickup.md', $raw . "\n<!-- comment -->\n" );

    # Attempting to edit by index must refuse due to fingerprint mismatch
    my $r_edit = $self->verb_call( 'pickup', 'edit', '1', 'Hacked Title', 'Desc' );
    $self->eq_or_die( $r_edit->{exit}, 1, 'fingerprint mismatch refuses edit by index' );
    $self->match_or_die( $r_edit->{err}, qr/fingerprint mismatch/, 'diagnostic names fingerprint mismatch' );
    $self->ok_cmd( 'git', '-C', '.plans', 'restore', '--', 'pickup.md' );

    return 1;
}

sub test_categories_discovery
{
    my ($self) = @_;

    File::Path::make_path('.plans/pickup/sort/database');
    File::Path::make_path('.plans/pickup/sort/network');

    $self->verb_call( 'pickup', 'add', 'file', 'sort/database/db.md', 'DB Idea', 'Database optimization' );

    my $r_cat = $self->verb_call( 'pickup', 'categories' );
    $self->eq_or_die( $r_cat->{exit}, 0, 'categories exits 0' );
    $self->match_or_die( $r_cat->{out}, qr/database\s+\(1 idea\)/,  'database count 1' );
    $self->match_or_die( $r_cat->{out}, qr/network\s+\(0 ideas\)/, 'network count 0' );

    my $r_cat_json = $self->verb_call( 'pickup', 'categories', 'json' );
    $self->eq_or_die( $r_cat_json->{exit}, 0, 'categories json exits 0' );
    $self->match_or_die( $r_cat_json->{out}, qr/"category":\s*"database"/, 'json category database' );

    return 1;
}

sub test_draft_promotion_to_plan
{
    my ($self) = @_;

    $self->verb_call( 'pickup', 'add', 'OAuth Token Flow', 'Flow for tokens' );
    $self->verb_call( 'pickup', 'list' );

    my $r_draft = $self->verb_call( 'pickup', 'draft', 'OAuth Token Flow', 'plan', 'oauth-flow' );
    $self->eq_or_die( $r_draft->{exit}, 0, 'draft promotion to plan exits 0' );

    # Pickup line removed
    my $text = AAPP::Tests::read_text('.plans/pickup.md');
    $self->true_or_die( index( $text, 'OAuth Token Flow' ) < 0, 'pickup line removed after promotion' );

    # Plan file created
    my @plans = glob('.plans/current/P*-oauth-flow.md');
    $self->eq_or_die( scalar(@plans), 1, 'exactly one scaffolded plan file created' );

    return 1;
}

sub test_draft_subject
{
    my ($self) = @_;

    $self->verb_call( 'pickup', 'add', 'Subject Idea', 'For the subject' );
    my $r = $self->verb_call( 'pickup', 'draft', 'Subject Idea', 'plan', 'subject-idea' );
    $self->eq_or_die( $r->{exit}, 0, 'draft exits 0' );
    $self->match_or_die( last_subject($self), qr/^pickup\(draft\): P-[0-9]+ subject-idea$/, 'the subject names its event' );

    return 1;
}

sub test_draft_promotion_to_issue
{
    my ($self) = @_;

    $self->verb_call( 'pickup', 'add', 'file', 'parser.pl', 'Bug In Parser', 'Parser crashes on empty input' );

    my $r_draft = $self->verb_call( 'pickup', 'draft', 'Bug In Parser', 'issue', 'High', 'CORE' );
    $self->eq_or_die( $r_draft->{exit}, 0, 'draft promotion to issue exits 0' );

    # Pickup line removed
    my $text = AAPP::Tests::read_text('.plans/pickup.md');
    $self->true_or_die( index( $text, 'Bug In Parser' ) < 0, 'pickup line removed after promotion to issue' );

    # Issue logged in ISSUES.md
    my $issues_text = AAPP::Tests::read_text('.plans/ISSUES.md');
    $self->match_or_die( $issues_text, qr/Parser crashes on empty input/, 'issue logged in ISSUES.md' );

    return 1;
}

sub test_draft_issue_fields_from_lists
{
    my ($self) = @_;

    $self->ok_cmd( 'git', 'config', 'aapp.issueTypes', 'CORE Cli' );
    $self->verb_call( 'pickup', 'add', 'Lower Severity', 'Severity in lower case' );
    $self->verb_call( 'pickup', 'add', 'Type Letters', 'Type in other letters' );
    $self->verb_call( 'pickup', 'add', 'Project Type', 'A type of the project' );
    my $before = AAPP::Tests::read_text('.plans/ISSUES.md');

    my $sev = $self->verb_call( 'pickup', 'draft', 'Lower Severity', 'issue', 'high', 'CORE' );
    $self->eq_or_die( $sev->{exit}, 1, 'a severity in other letters is refused' );
    $self->match_or_die( $sev->{err}, qr/Critical, High, Medium, Low/, 'naming the severities' );

    my $type = $self->verb_call( 'pickup', 'draft', 'Type Letters', 'issue', 'High', 'CLI' );
    $self->eq_or_die( $type->{exit}, 1, 'a type in other letters is refused' );
    $self->match_or_die( $type->{err}, qr/CORE, Cli/, "naming the project's types" );
    $self->eq_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), $before, 'nothing written before the checks' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/pickup.md'), qr/Lower Severity.*Type Letters/s, 'the ideas stay' );

    my $ok = $self->verb_call( 'pickup', 'draft', 'Project Type', 'issue', 'Low', 'Cli' );
    $self->eq_or_die( $ok->{exit}, 0, "a type of the project's list is accepted" );
    $self->match_or_die( AAPP::Tests::read_text('.plans/ISSUES.md'), qr/\|\s*`Low`\s*\|\s*`Cli`\s*\|.*A type of the project/, 'stored in the lists\' letters' );

    return 1;
}

sub test_delete_subject
{
    my ($self) = @_;

    $self->verb_call( 'pickup', 'add', 'Doomed Idea', 'To be deleted' );
    my $r = $self->verb_call( 'pickup', 'delete', 'Doomed Idea' );
    $self->eq_or_die( $r->{exit}, 0, 'delete exits 0' );
    $self->eq_or_die( last_subject($self), 'pickup(delete): Doomed Idea', 'the subject names its event' );

    return 1;
}

sub test_commit_subject
{
    my ($self) = @_;

    my $date = AAPP::Pickup::today_utc();
    AAPP::Tests::write_text( '.plans/pickup.md', "# 💡 Pickup Queue\n\n- [ ] $date : Hand Title :  : Hand Description\n" );
    my $r = $self->verb_call( 'pickup', 'commit', 'hand additions' );
    $self->eq_or_die( $r->{exit}, 0, 'commit exits 0' );
    $self->eq_or_die( last_subject($self), 'pickup(commit): hand additions', 'the subject names its event' );

    return 1;
}

sub test_pickup_commit_validation
{
    my ($self) = @_;

    # Valid manual edit
    my $date      = AAPP::Pickup::today_utc();
    my $good_line = "- [ ] $date : Manual Title :  : Manual Description\n";
    AAPP::Tests::write_text( '.plans/pickup.md', "# 💡 Pickup Queue\n\n$good_line" );

    my $r_commit = $self->verb_call( 'pickup', 'commit', 'valid manual additions' );
    $self->eq_or_die( $r_commit->{exit}, 0, 'pickup commit exits 0 for valid entries' );

    # Malformed manual line
    AAPP::Tests::write_text( '.plans/pickup.md', "# 💡 Pickup Queue\n\n- [ ] Missing colons line\n" );
    my $r_bad = $self->verb_call( 'pickup', 'commit', 'broken manual additions' );
    $self->eq_or_die( $r_bad->{exit}, 1, 'pickup commit refuses malformed line' );
    $self->match_or_die( $r_bad->{err}, qr/malformed/, 'diagnostic reports malformed line' );

    return 1;
}

# Usage     : my @paths = head_files($self)
# Purpose   : The files the last commit in the .plans worktree changed.
# Returns   : The paths.
sub head_files
{
    my ($self) = @_;
    return grep { $_ ne '' } split( /\n/, $self->ok_cmd( 'git', '-C', '.plans', 'show', '--name-only', '--format=', 'HEAD' )->{out} );
}

# Usage     : fresh_queue($self)
# Purpose   : An empty pickup.md, committed, whatever an earlier test left in it.
# Returns   : 1
sub fresh_queue
{
    my ($self) = @_;
    AAPP::Tests::write_text( '.plans/pickup.md', "# 💡 Pickup Queue (Unprocessed Ideas)\n\n" );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', 'pickup.md' );
    $self->run_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fresh pickup.md', '--no-verify' );
    return 1;
}

sub test_draft_detail_file_stays_local
{
    my ($self) = @_;
    fresh_queue($self);
    AAPP::Tests::write_text( '.plans/pickup/detail.md', "private detail\n" );
    $self->verb_call( 'pickup', 'add', 'file', 'detail.md', 'Detailed Idea', 'With a detail file' );
    my $r = $self->verb_call( 'pickup', 'draft', 'Detailed Idea', 'plan', 'detailed-idea' );
    $self->eq_or_die( $r->{exit}, 0, 'draft of an idea with a detail file exits 0', $r->{out} . $r->{err} );
    my ($copy) = glob('.plans/pickup/P*-detailed-idea-rfc.md');
    $self->true_or_die( defined $copy, 'the detail file is copied beside it' );
    $self->true_or_die( !grep( {m{^pickup/}} head_files($self) ), 'the draft commit holds no pickup/ file', join( ' ', head_files($self) ) );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', '.plans', 'ls-files', 'pickup/' )->{out} =~ s/\s+\z//r, '', 'nothing under pickup/ is tracked' );
    return 1;
}

sub test_delete_detail_file_after_commit
{
    my ($self) = @_;
    fresh_queue($self);
    AAPP::Tests::write_text( '.plans/pickup/kept.md', "private detail\n" );
    $self->verb_call( 'pickup', 'add', 'file', 'kept.md', 'Kept Idea', 'Its commit fails first' );
    $self->ok_cmd( 'git', 'config', 'aapp.aiAttribution', 'strict' );
    {
        local @ENV{qw(AAPP_AGENT_NAME AAPP_AGENT_VENDOR AAPP_AGENT_MODEL)};
        my $r = $self->verb_call( 'pickup', 'delete', 'Kept Idea' );
        $self->true_or_die( $r->{exit} != 0, 'the delete commit is refused (strict, no identity)', $r->{out} . $r->{err} );
    }
    $self->true_or_die( -f '.plans/pickup/kept.md', 'a refused delete keeps the detail file' );
    $self->match_or_die( AAPP::Tests::read_text('.plans/pickup.md'), qr/Kept Idea/, 'and the idea' );
    $self->ok_cmd( 'git', 'config', 'aapp.aiAttribution', 'none' );
    my $r = $self->verb_call( 'pickup', 'delete', 'Kept Idea' );
    $self->eq_or_die( $r->{exit}, 0, 'delete exits 0', $r->{out} . $r->{err} );
    $self->eq_or_die( join( ' ', head_files($self) ), 'pickup.md', 'the delete commit holds pickup.md alone' );
    $self->true_or_die( !-e '.plans/pickup/kept.md', 'the detail file is gone after the commit' );
    return 1;
}

sub test_commit_leaves_pickup_folder
{
    my ($self) = @_;
    fresh_queue($self);
    AAPP::Tests::write_text( '.plans/pickup/tracked.md', "once\n" );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-f', 'pickup/tracked.md' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'a pickup file tracked by mistake', '--no-verify' );
    AAPP::Tests::write_text( '.plans/pickup/tracked.md', "changed\n" );
    my $date = AAPP::Pickup::today_utc();
    AAPP::Tests::write_text( '.plans/pickup.md', "# 💡 Pickup Queue\n\n- [ ] $date : Hand Title :  : Hand Description\n" );
    my $r = $self->verb_call( 'pickup', 'commit', 'hand additions' );
    $self->eq_or_die( $r->{exit}, 0, 'pickup commit exits 0', $r->{out} . $r->{err} );
    $self->eq_or_die( join( ' ', head_files($self) ), 'pickup.md', 'the commit holds pickup.md alone' );
    AAPP::Tests::write_text( '.plans/pickup.md', AAPP::Tests::read_text('.plans/pickup.md') );
    my $none = $self->verb_call( 'pickup', 'commit', 'nothing new' );
    $self->match_or_die( $none->{err}, qr/Nothing to commit: \.plans\/pickup\.md has no changes\./, 'a pickup/ change alone is nothing to commit' );
    return 1;
}

# Usage     : pull_hook($self, $line [, $tail])
# Purpose   : An on-pickup handler (notify) that appends $line to pickup.md, then runs $tail.
# Returns   : 1
sub pull_hook
{
    my ( $self, $line, $tail ) = @_;
    my $file = Cwd::getcwd() . '/.plans/pickup.md';
    $self->register_hook( 'on-pickup', "printf '%s\\n' '$line' >> '$file'" . ( defined $tail ? "\n$tail" : '' ), 'notify' );
    return 1;
}

sub test_on_pickup_lines_join_the_commit
{
    my ($self) = @_;
    fresh_queue($self);
    pull_hook( $self, '- [ ] ' . AAPP::Pickup::today_utc() . ' : Pulled Idea :  : From the web' );
    my $r = $self->verb_call( 'pickup', 'add', 'Local Idea', 'Typed here' );
    $self->eq_or_die( $r->{exit}, 0, 'add exits 0', $r->{out} . $r->{err} );
    my $head = $self->ok_cmd( 'git', '-C', '.plans', 'show', 'HEAD:pickup.md' )->{out};
    $self->match_or_die( $head, qr/Local Idea/,  'the added idea is committed' );
    $self->match_or_die( $head, qr/Pulled Idea/, 'with the pulled idea, in the same commit' );
    $self->eq_or_die( last_subject($self), 'pickup(add): Local Idea', "the command's own commit" );
    return 1;
}

sub test_on_pickup_on_list_commits_pull
{
    my ($self) = @_;
    fresh_queue($self);
    pull_hook( $self, '- [ ] ' . AAPP::Pickup::today_utc() . ' : Listed Pull :  : From the web' );
    my $r = $self->verb_call( 'pickup', 'list' );
    $self->eq_or_die( $r->{exit}, 0, 'list exits 0', $r->{out} . $r->{err} );
    $self->match_or_die( $r->{out}, qr/Listed Pull/, 'the pulled idea is listed' );
    $self->eq_or_die( last_subject($self), 'pickup(pull): 1 ideas', 'committed alone as a pull' );
    $self->eq_or_die( join( ' ', head_files($self) ), 'pickup.md', 'pickup.md alone' );
    return 1;
}

sub test_on_pickup_bad_line_restored
{
    my ($self) = @_;
    fresh_queue($self);
    pull_hook( $self, '- [ ] broken line' );
    my $r = $self->verb_call( 'pickup', 'add', 'Local Two', 'Typed here' );
    $self->eq_or_die( $r->{exit}, 0, 'add exits 0', $r->{out} . $r->{err} );
    $self->match_or_die( $r->{out} . $r->{err}, qr/pickup\.md is put back: the on-pickup lines fail the check: Line \d+ in pickup\.md is malformed/, 'one warning naming the line' );
    my $head = $self->ok_cmd( 'git', '-C', '.plans', 'show', 'HEAD:pickup.md' )->{out};
    $self->match_or_die( $head, qr/Local Two/, 'the local idea is committed' );
    $self->true_or_die( $head !~ /broken line/ && AAPP::Tests::read_text('.plans/pickup.md') !~ /broken line/, 'the bad line is gone' );
    return 1;
}

sub test_on_pickup_failure_never_blocks
{
    my ($self) = @_;
    fresh_queue($self);
    pull_hook( $self, '- [ ] ' . AAPP::Pickup::today_utc() . ' : Half Pull :  : Then it fails', 'exit 1' );
    my $r = $self->verb_call( 'pickup', 'add', 'Local Three', 'Typed here' );
    $self->eq_or_die( $r->{exit}, 0, 'a failing handler never blocks the add', $r->{out} . $r->{err} );
    $self->match_or_die( $r->{out} . $r->{err}, qr/pickup\.md is put back: the on-pickup handler '[^']+' failed/, 'one warning naming the handler' );
    my $head = $self->ok_cmd( 'git', '-C', '.plans', 'show', 'HEAD:pickup.md' )->{out};
    $self->match_or_die( $head, qr/Local Three/, 'the local idea is committed' );
    $self->true_or_die( $head !~ /Half Pull/, "the failed handler's line is not" );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
