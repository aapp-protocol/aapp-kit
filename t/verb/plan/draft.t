package AAPP::T::Verb::Plan::Draft;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd             ();
use File::Path      ();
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
    test_draft_writes_refine_checklist       => ['A010'],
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
        my $line = ( AAPP::Doc::Head->from_text( $t->{text}, undef ) )[1]->title_name();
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
    my ( undef, $doc ) = AAPP::Doc::Head->from_text( $f->{text}, undef );
    $self->eq_or_die( $doc->type() . ' ' . $doc->header('Plan ID') . ': ' . $doc->title_name(), 'plan P-' . num( $f->{id} ) . ": $f->{title}", 'the title alone' );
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
    $self->eq_or_die( AAPP::Tests::text_value( $f->{text}, 'Target Issue' ), '#8', 'the Target Issue' );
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

sub test_post_draft_payload_has_no_group
{
    my ($self) = @_;
    my $dir = "$self->{scratch}/draft-payload";
    File::Path::make_path($dir);
    chdir($dir) or die "cannot enter $dir: $!\n";
    $self->init_project();
    $self->hookless();
    my $kept    = Cwd::getcwd() . '/.git/draft-post.json';
    my $handler = "$self->{scratch}/draft-post.sh";
    AAPP::Tests::write_text( $handler, "#!/bin/sh\ncat > '$kept'\n" );
    chmod( 0755, $handler ) or die "cannot chmod $handler: $!\n";
    my $out = $self->verb_call( 'hooks', 'hash', $handler, 'event', 'post-refine', 'timeout', '10', 'mode', 'notify' )->{out};
    File::Path::make_path('.agents/skills/aapp-hooks');
    AAPP::Tests::write_text( '.agents/skills/aapp-hooks/registry.tsv', join( '', map {"$_\n"} grep {/^post-refine\t/} split( /\n/, $out ) ) );
    my $r = $self->verb_call( 'draft', 'payload-check' );
    $self->eq_or_die( $r->{exit}, 0, 'drafted', AAPP::Tests::output_text($r) );
    my $payload = AAPP::Tests::read_text($kept);
    $self->true_or_die( AAPP::Tests::json_holds( $payload, '"kind": "draft"' ), 'post-refine of kind draft', $payload );
    $self->true_or_die( index( $payload, '"group"' ) < 0, 'no group in post-refine', $payload );
    $self->true_or_die( AAPP::Tests::json_holds( $payload, '"r_num": ""' ) && AAPP::Tests::json_holds( $payload, '"why": ""' ), 'r_num and why empty', $payload );
    my ($event) = grep { $_->{command} eq 'draft' && $_->{event} eq 'draft' } @{ $r->{events} // [] };
    $self->true_or_die( defined $event, 'the draft event is logged' );
    $self->eq_or_die( join( ',', grep { exists $event->{data}{$_} } qw(group r_num why) ), '', 'the draft event carries no group, r_num or why' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
