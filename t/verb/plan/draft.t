package AAPP::T::Verb::Plan::Draft;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/draft.t
# Checks only: each reads the snapshot of its action (t/actions/E1.pm; inventory .plans/pickup/salvage/draft.md).

our %NEEDS = (
    ( map { ( $_ => ['A010'] ) } qw(test_named_draft_scaffolds_and_commits test_draft_prefills_changelog_entry test_draft_records_modes test_commit_takes_only_its_paths) ),
    ( map { ( $_ => ['A011'] ) } qw(test_title_with_slash test_title_with_ampersand test_no_placeholders_survive) ),
    ( map { ( $_ => ['A012'] ) } qw(test_bare_draft_commits test_bare_draft_takes_title_only test_bare_draft_slug_bounded test_bare_draft_copies_text test_draft_subject_fits_limit) ),
    test_bare_draft_without_notes_refuses => ['A013'],
    ( map { ( $_ => ['A014'] ) } qw(test_draft_issue_promotes test_draft_issue_refuses_archived_or_unknown) ),
    ( map { ( $_ => ['A015'] ) } qw(test_draft_group_scaffolds_group_plan test_draft_group_carries_its_ledger) ),
    test_draft_member_joins_group          => ['A016'],
    ( map { ( $_ => ['A043'] ) } qw(test_draft_strict_join_records_its_why test_strict_draft_reports_r_num) ),
    test_draft_writes_refine_checklist       => ['A010'],
    test_group_draft_writes_refine_checklist => ['A015'],
    ( map { ( $_ => ['A044'] ) } qw(test_draft_refuses_without_checklist test_failed_draft_leaves_no_checklist) ),
);

# Usage     : my $text = checklist($self)
# Purpose   : The kit's refine checklist.
# Returns   : The text.
sub checklist { my ($self) = @_; return AAPP::Tests::read_text("$self->{kit}/templates/checklists/refine-checklist.md"); }

sub test_draft_writes_refine_checklist
{
    my ($self) = @_;
    my $f = facts( $self, 'A010' );
    $self->eq_or_die( $f->{scratch} // '', checklist($self), "$f->{id}: the scratch file holds the refine checklist" );
    return 1;
}

sub test_group_draft_writes_refine_checklist
{
    my ($self) = @_;
    my $f = facts( $self, 'A015' );
    $self->eq_or_die( $f->{scratch} // '', checklist($self), "$f->{id}: the group plan's scratch file holds the refine checklist" );
    return 1;
}

sub test_draft_refuses_without_checklist
{
    my ($self) = @_;
    my $c = call( $self, 'A044', 'unreadable' );
    my $f = facts( $self, 'A044' )->{unreadable};
    $self->true_or_die( $c->{exit} != 0, 'refused', $c->{all} );
    $self->true_or_die( has( $c->{all}, 'refine checklist' ), 'naming the checklist', $c->{all} );
    $self->eq_or_die( $f->{plans}, 0, 'no plan drafted' );
    $self->eq_or_die( $f->{next}, $f->{id}, 'no Plan ID claimed' );
    $self->true_or_die( !defined $f->{scratch}, 'no scratch file' );
    return 1;
}

sub test_failed_draft_leaves_no_checklist
{
    my ($self) = @_;
    my $c = call( $self, 'A044', 'refused' );
    my $f = facts( $self, 'A044' )->{refused};
    $self->true_or_die( $c->{exit} != 0, 'the on-refine handler refuses the draft', $c->{all} );
    $self->eq_or_die( $f->{file}, '', 'no plan left' );
    $self->true_or_die( !defined $f->{scratch}, "no scratch file left for $f->{id}" );
    return 1;
}

# Usage     : my $f = facts($self, 'A010')
# Purpose   : An action's facts.
# Returns   : The facts hash.
sub facts { my ( $self, $id ) = @_; return $self->action($id)->{facts}; }

# Usage     : my $r = call($self, 'A012', 'draft')
# Purpose   : One named call of an action; 'all' holds stdout and stderr.
# Returns   : { exit, out, err, all }.
sub call
{
    my ( $self, $id, $name ) = @_;
    my $r = $self->action($id)->{results}{$name} // die AAPP::Tests::where() . ": $id has no call '$name'\n";
    return { %{$r}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

# Usage     : my @left = placeholders($text)
# Purpose   : The template placeholders a drafted plan still holds.
# Returns   : The lines holding one.
sub placeholders { my ($text) = @_; return grep {/P-XX|\[YYYY-MM-DD\]|\[Feature or Refactor Name\]/} split( /\n/, $text ); }

# Usage     : my $yes = has_line($text, $line)
# Purpose   : Whether the text holds the line, whole.
# Returns   : 1 or ''.
sub has_line { my ( $text, $line ) = @_; return ( grep { $_ eq $line } split( /\n/, $text ) ) ? 1 : ''; }

# Usage     : my $yes = has($text, $part)
# Purpose   : Whether the text holds the part literally.
# Returns   : 1 or ''.
sub has { my ( $text, $part ) = @_; return index( $text, $part ) >= 0 ? 1 : ''; }

# Usage     : my $n = num('P-34')
# Purpose   : A Plan ID's number.
# Returns   : The number.
sub num { my ($id) = @_; return ( $id =~ /([0-9]+)/ )[0]; }

sub test_named_draft_scaffolds_and_commits
{
    my ($self) = @_;
    my $f = facts( $self, 'A010' );
    my $n = num( $f->{id} );
    $self->eq_or_die( call( $self, 'A010', 'draft' )->{exit}, 0, 'exit' );
    $self->eq_or_die( $f->{file}, "P$n-fix-the-parser.md", 'the file' );
    $self->true_or_die( has_line( $f->{text}, "# 🗺️ Plan P-$n: Fix The Parser" ), 'the title line' );
    $self->true_or_die( has( $f->{text}, "Created:** $f->{today}" ), 'today as the date' );
    $self->eq_or_die( join( "\n", placeholders( $f->{text} ) ), '', 'no placeholder' );
    $self->true_or_die( num( $f->{next} ) > $n, 'the Plan ID advanced' );
    $self->eq_or_die( $f->{porcelain}, 'A  staged_canary.md', 'nothing uncommitted but the canary' );
    $self->eq_or_die( $f->{subject}, "plan(draft): scaffold P-$n fix-the-parser", 'the commit subject' );
    return 1;
}

sub test_draft_prefills_changelog_entry
{
    my ($self) = @_;
    $self->eq_or_die( AAPP::Tests::text_value( facts( $self, 'A010' )->{text}, 'Changelog' ), 'Changed: Fix The Parser', 'the Changelog line' );
    return 1;
}

sub test_draft_records_modes
{
    my ($self) = @_;
    my $text = facts( $self, 'A010' )->{text};
    $self->eq_or_die( AAPP::Tests::text_value( $text, 'Commit Mode' ),    'microcommits', 'the commit mode' );
    $self->eq_or_die( AAPP::Tests::text_value( $text, 'Changelog Mode' ), 'commit',       'the changelog mode' );
    return 1;
}

sub test_commit_takes_only_its_paths
{
    my ($self) = @_;
    $self->eq_or_die( facts( $self, 'A010' )->{staged}, 'staged_canary.md', 'the canary is still staged, alone' );
    return 1;
}

sub test_title_with_slash
{
    my ($self) = @_;
    my $t = facts( $self, 'A011' )->{titles}{'fix/the-parser'};
    my $n = num( $t->{id} );
    $self->eq_or_die( $t->{exit}, 0, 'exit' );
    $self->true_or_die( has( $t->{text}, "Plan P-$n: Fix/the Parser" ), 'the title', $t->{text} =~ s/\n.*//sr );
    $self->eq_or_die( join( "\n", placeholders( $t->{text} ) ), '', 'no placeholder' );
    $self->eq_or_die( $t->{porcelain}, '', 'committed' );
    return 1;
}

sub test_title_with_ampersand
{
    my ($self) = @_;
    my $t = facts( $self, 'A011' )->{titles}{'salt-&-pepper'};
    my $n = num( $t->{id} );
    $self->eq_or_die( $t->{exit}, 0, 'exit' );
    $self->true_or_die( has( $t->{text}, "Plan P-$n: Salt & Pepper" ), 'the title', $t->{text} =~ s/\n.*//sr );
    $self->true_or_die( !has( $t->{text}, 'Plan P-XX' ), 'no P-XX' );
    return 1;
}

sub test_no_placeholders_survive
{
    my ($self) = @_;
    my $titles = facts( $self, 'A011' )->{titles};
    my %frag   = ( 'path/to-thing' => 'Path/to Thing', 'back\\slash' => 'Back\\slash', 'brackets-[x]' => '[x]', 'star-*-glob' => '*', 'dollar-$HOME' => '$home' );
    foreach my $title ( sort keys %frag ) {
        my $t = $titles->{$title};
        $self->eq_or_die( $t->{exit}, 0, "'$title' exit" );
        $self->eq_or_die( join( "\n", placeholders( $t->{text} ) ), '', "'$title' leaves no placeholder" );
        my $line = AAPP::Doc::Plan->from_text( $t->{text}, undef )->title_name();
        $self->true_or_die( has( $line // '', $frag{$title} ), "'$title' keeps '$frag{$title}'", $line );
    }
    return 1;
}

sub test_bare_draft_commits
{
    my ($self) = @_;
    my $f = facts( $self, 'A012' );
    $self->eq_or_die( call( $self, 'A012', 'draft' )->{exit}, 0, 'exit' );
    $self->true_or_die( $f->{file} ne '', 'a plan file' );
    $self->eq_or_die( join( "\n", placeholders( $f->{text} ) ), '', 'no placeholder' );
    $self->eq_or_die( $f->{porcelain}, '', 'nothing uncommitted' );
    return 1;
}

sub test_bare_draft_takes_title_only
{
    my ($self) = @_;
    my $f = facts( $self, 'A012' );
    my $doc = AAPP::Doc::Plan->from_text( $f->{text}, undef );
    $self->eq_or_die( $doc->kind() . ' ' . $doc->field('Plan ID') . ': ' . $doc->title_name(), 'plan P-' . num( $f->{id} ) . ": $f->{title}", 'the title alone' );
    $self->true_or_die( !has( $f->{file}, 'a-text' ), 'no text in the slug', $f->{file} );
    return 1;
}

sub test_bare_draft_slug_bounded
{
    my ($self) = @_;
    my $f    = facts( $self, 'A012' );
    my $n    = num( $f->{id} );
    my $slug = $f->{file} =~ s/^P$n-//r =~ s/\.md\z//r;
    $self->true_or_die( length($slug) <= 60, 'the slug within 60 characters', $slug );
    $self->true_or_die( $slug !~ /-\z/ && lc( $f->{title} ) =~ s/\s+/-/gr =~ /^\Q$slug\E-/, 'cut at a dash', $slug );
    return 1;
}

sub test_bare_draft_copies_text
{
    my ($self) = @_;
    my $f = facts( $self, 'A012' );
    $self->true_or_die( has( $f->{text}, $f->{text_line} ), 'the note text in the plan' );
    $self->true_or_die( !has( $f->{text}, '*Provide a concise summary of WHAT is being built' ), 'the template prose replaced' );
    $self->true_or_die( has( $f->{text}, 'Notes from pickup:' ),       'the pickup files heading' );
    $self->true_or_die( has( $f->{text}, '- `.plans/pickup/x.md`' ), 'the pickup file' );
    return 1;
}

sub test_draft_subject_fits_limit
{
    my ($self) = @_;
    my $f = facts( $self, 'A012' );
    $self->true_or_die( length( $f->{subject} ) <= 50, 'within aapp.subjectMaxLen', $f->{subject} );
    $self->true_or_die( index( $f->{subject}, "plan(draft): scaffold $f->{id} " ) == 0, 'the draft subject', $f->{subject} );
    return 1;
}

sub test_bare_draft_without_notes_refuses
{
    my ($self) = @_;
    my $f = facts( $self, 'A013' );
    $self->eq_or_die( call( $self, 'A013', 'draft' )->{exit}, 1, 'exit' );
    $self->eq_or_die( $f->{after}, $f->{before}, 'no file written' );
    return 1;
}

sub test_draft_issue_promotes
{
    my ($self) = @_;
    my $f = facts( $self, 'A014' );
    my $n = num( $f->{id} );
    $self->eq_or_die( call( $self, 'A014', 'draft' )->{exit}, 0, 'exit' );
    $self->eq_or_die( AAPP::Tests::text_value( $f->{text}, 'Target Issue / Milestone' ), '#8', 'the Target Issue' );
    $self->true_or_die( has( $f->{row}, "| [P-$n](current/P$n-promote-me.md) | 🔵 `Planned` |" ), 'the row Planned, linked', $f->{row} );
    $self->true_or_die( $f->{roadmap_same}, 'the road map untouched' );
    $self->eq_or_die( $f->{porcelain}, '', 'committed' );
    $self->eq_or_die( $f->{subject}, "plan(draft): scaffold P-$n promote-me", 'the commit subject' );
    $self->true_or_die( ( grep { $_ eq 'ISSUES.md' } @{ $f->{files} } ), 'ISSUES.md in the one commit', "@{ $f->{files} }" );
    return 1;
}

sub test_draft_issue_refuses_archived_or_unknown
{
    my ($self) = @_;
    my $f = facts( $self, 'A014' );
    $self->true_or_die( call( $self, 'A014', 'archived' )->{exit} != 0, 'an archived issue refused' );
    $self->true_or_die( call( $self, 'A014', 'unknown' )->{exit} != 0,  'an unknown issue refused' );
    $self->eq_or_die( $f->{id_after},      $f->{id_before}, 'no Plan ID spent' );
    $self->eq_or_die( $f->{refused_files}, 0,               'no file' );
    return 1;
}

sub test_draft_group_scaffolds_group_plan
{
    my ($self) = @_;
    my $f = facts( $self, 'A015' );
    my $n = num( $f->{id} );
    $self->eq_or_die( call( $self, 'A015', 'draft' )->{exit}, 0, 'exit' );
    my $doc = AAPP::Doc::Plan->from_text( $f->{text}, undef );
    $self->eq_or_die( $doc->kind() . ' ' . $doc->title_name(), 'group Auth Rework', 'the group heading' );
    $self->eq_or_die( $doc->field('Feature Branch'), 'none', 'no feature branch' );
    $self->eq_or_die( $doc->field('Members'),        'none', 'no members' );
    $self->true_or_die( defined $doc->section('Architecture & Codemap'), 'the Architecture & Codemap section' );
    $self->eq_or_die( join( "\n", placeholders( $f->{text} ) ), '', 'no placeholder' );
    $self->eq_or_die( num( $f->{next} ), $n + 1, 'one Plan ID taken' );
    $self->eq_or_die( $f->{porcelain}, '', 'committed' );
    return 1;
}

sub test_draft_group_carries_its_ledger
{
    my ($self) = @_;
    my $f = facts( $self, 'A015' );
    my $doc   = AAPP::Doc::Plan->from_text( $f->{text}, undef );
    my @keys  = $doc->sections();
    my %at    = map { $keys[$_] => $_ } reverse 0 .. $#keys;
    my $order = defined $at{'Amendments Ledger'} && defined $at{'Change Log'} && $at{'Amendments Ledger'} < $at{'Change Log'};
    $self->true_or_die( $order && $doc->sub_block( 'Amendments Ledger', 'Scope Requests' ) && $doc->sub_block( 'Amendments Ledger', 'Decisions' ), 'the ledger with requests and decisions before §6' );
    $self->eq_or_die( $f->{amendments_files}, 0, 'no amendments member' );
    $self->eq_or_die( join( ' ', @{ $f->{files} } ), "current/$f->{file}", 'the commit holds the group plan alone' );
    return 1;
}

sub test_draft_member_joins_group
{
    my ($self) = @_;
    my $f = facts( $self, 'A016' );
    $self->eq_or_die( call( $self, 'A016', 'draft' )->{exit}, 0, 'exit' );
    $self->eq_or_die( AAPP::Tests::text_value( $f->{text},       'Group' ),   $f->{group}, 'Group: in the member' );
    $self->eq_or_die( AAPP::Tests::text_value( $f->{group_text}, 'Members' ), $f->{id},    'listed in the group' );
    $self->true_or_die( has( $f->{group_text}, '🟣 Under Review' ), 'the group not started' );
    $self->eq_or_die( $f->{porcelain}, '', 'committed' );
    return 1;
}

sub test_draft_strict_join_records_its_why
{
    my ($self) = @_;
    my $f  = facts( $self, 'A043' );
    my $no = call( $self, 'A043', 'no_why' );
    $self->true_or_die( $no->{exit} != 0, 'without why: refused' );
    $self->true_or_die( has( $no->{all}, 'why "<text>"' ), 'naming why', $no->{all} );
    $self->eq_or_die( $f->{id_after}, $f->{id_before}, 'refused before a Plan ID is taken' );
    $self->eq_or_die( call( $self, 'A043', 'why' )->{exit}, 0, 'with why: exit' );
    my ($sj_b) = grep {/new member \Q$f->{with_why}\E/} split( /\n/, $f->{ledger} );
    $self->true_or_die( has( $sj_b // '', "· $f->{group} · — · new member $f->{with_why} (Sj B): the parser needs a member of its own — applied" ), 'the new member line', $sj_b );
    $self->true_or_die( ( grep { $_ eq "current/$f->{group_file}" } @{ $f->{why_files} } ), 'the group plan in the draft commit', "@{ $f->{why_files} }" );
    $self->eq_or_die( call( $self, 'A043', 'hitl' )->{exit}, 0, 'under hitl: exit' );
    $self->true_or_die( !has( $f->{ledger}, "new member $f->{without}" ), 'under hitl: no line' );
    my ($members) = grep {/Members:/} split( /\n/, $f->{ledger} );
    $self->true_or_die( has( $members, $f->{without} ), 'under hitl: still a member', $members );
    return 1;
}

sub test_strict_draft_reports_r_num
{
    my ($self) = @_;
    my $f = facts( $self, 'A043' );
    my ($line) = grep {/new member \Q$f->{with_why}\E/} split( /\n/, $f->{ledger} );
    my $n = ( AAPP::Doc::Plan::request_parse( $line // '' ) // {} )->{n} // 0;
    my $post = $f->{why_post};
    $self->true_or_die( $n > 0, 'the draft wrote its R-line', $line );
    $self->true_or_die( AAPP::Tests::json_holds( $post, '"kind": "draft"' ),  'post-refine of kind draft',   $post );
    $self->true_or_die( AAPP::Tests::json_holds( $post, qq{"r_num": "R$n"} ), 'naming the R-line it wrote', $post );
    $self->true_or_die( AAPP::Tests::json_holds( $post, '"why": "the parser needs a member of its own"' ), 'and its why', $post );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
