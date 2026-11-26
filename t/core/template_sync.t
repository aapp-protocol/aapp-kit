package AAPP::T::Core::TemplateSync;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/template_sync.md. Run alone: prove -l t/core/template_sync.t

our $PLAN_TEMPLATE = '.plans/plan-template.md';
our $CHECKLIST     = '.plans/release/release_checklist.md';
our $OLD_BLOCK     = "<!-- AAPP-PROTOCOL:START v0.0.1 -->\nOld kit conventions.\n<!-- AAPP-PROTOCOL:END -->";
our $UNCLOSED      = 'Found unclosed <!-- AAPP-PROTOCOL:START --> marker';

# Usage     : fixture($self)
# Purpose   : A repository with a README committed and the kit initialized.
# Returns   : 1
sub fixture
{
    my ($self) = @_;
    $self->init_repo();
    AAPP::Tests::write_text( 'README.md', "# Starter\n" );
    $self->ok_cmd( 'git', 'add', 'README.md' );
    $self->ok_cmd( 'git', 'commit', '-qm', 'initial commit' );
    $self->ok_cmd( 'aapp', 'init' );
    return 1;
}

# Usage     : my $r = init($self)
# Purpose   : Reruns aapp init.
# Returns   : { exit, out, err }.
sub init { my ($self) = @_; return $self->verb_call('init'); }

# Usage     : append($file, $text) / text($file)
# Purpose   : Appends to a file / reads it.
# Returns   : 1 / the text.
sub append { my ( $file, $text ) = @_; AAPP::Tests::write_text( $file, AAPP::Tests::read_text($file) . $text ); return 1; }
sub text   { my ($file) = @_; return AAPP::Tests::read_text($file); }

# Usage     : all($r)
# Purpose   : A call's whole output, stdout then stderr.
# Returns   : The text.
sub all { my ($r) = @_; return ( $r->{out} // '' ) . ( $r->{err} // '' ); }

# Usage     : my $r = synced($self, @files)
# Purpose   : Reruns aapp init and records what the files hold after it.
# Returns   : The call result with facts { <file> => text }.
sub synced
{
    my ( $self, @files ) = @_;
    my $r = init($self);
    $r->{facts} = { map { ( $_ => -e $_ ? text($_) : '' ) } @files };
    return $r;
}

# Usage     : act($id, $code)
# Purpose   : Registers one of this file's actions; each runs in the copy of the first test that needs it.
# Returns   : 1
sub act { my ( $id, $code ) = @_; return AAPP::Tests::register_action( $id, epoch => 'E0', code => $code ); }

# A590: one rerun after edits that touch different files.
act(
    'A590',
    sub {
        my ($self) = @_;
        append( $CHECKLIST, "\n## 7. Bespoke Deploy Steps\n* custom section *\n" );
        append( $CHECKLIST, "- [ ] Checklist bullet mentioning `<!-- AAPP-PROTOCOL:START v1.0.0 -->` in prose\n" );
        append( '.plans/pickup.md',  "- [ ] Revolutionary idea: quantum blast radius validation\n" );
        append( '.agents/AGENTS.md', "\n## 🔒 Bespoke Security Guard\n- Custom policy.\n" );
        append( '.plans/ISSUES.md', "| #999 | P1 | CORE | 2026-09-21 | lib/a.sh | Active custom bug | Fix | 🟠 Incubated |\n" );
        AAPP::Tests::write_text( '.agents/CODEMAP.md', "# Project Specific Architecture Map\n" );
        AAPP::Tests::write_text( '.agents/PROJECT.MD', "# Project Specific Profile\n" );
        return synced( $self, $CHECKLIST, '.plans/pickup.md', '.agents/AGENTS.md', '.plans/ISSUES.md', '.agents/CODEMAP.md', '.agents/PROJECT.MD' );
    }
);

# A595: a release checklist with an older kit block between the project's own steps.
act(
    'A595',
    sub {
        AAPP::Tests::write_text( $CHECKLIST, "# Release\n- [ ] Project step before\n$OLD_BLOCK\n- [ ] Project step after: deploy.sh\n" );
        return synced( $_[0], $CHECKLIST );
    }
);

# A594: a pickup.md whose protocol block is never closed.
act(
    'A594',
    sub {
        AAPP::Tests::write_text( '.plans/pickup.md',
            "<!-- AAPP-PROTOCOL:START v1.0.0 -->\nBroken unclosed instruction block\n- [ ] Precious unbacked idea that must survive\n" );
        return synced( $_[0], '.plans/pickup.md' );
    }
);

sub test_init_provisions_templates
{
    my ($self) = @_;
    $self->file_exists_or_die($_) for $CHECKLIST, '.plans/done/000-archive-ledger.md';
    return 1;
}

sub test_init_writes_no_template_copies
{
    my ($self) = @_;
    $self->true_or_die( !-e $PLAN_TEMPLATE, 'no plan template is copied into the project' );
    $self->true_or_die( text('.plans/.gitignore') !~ /^\*\.new$/m, 'no *.new line in .plans/.gitignore' );
    return 1;
}

sub test_block_update_keeps_custom_sections
{
    my ($self) = @_;
    my $after = $self->action('A590')->{facts}{$CHECKLIST};
    $self->match_or_die( $after, qr/Bespoke Deploy Steps/, 'the custom section is kept' );
    $self->match_or_die( $after, qr/AAPP-PROTOCOL:START/,  'the protocol block is there' );
    return 1;
}

sub test_release_checklist_block_refreshed
{
    my ($self) = @_;
    my $after = $self->action('A595')->{facts}{$CHECKLIST};
    my $kit   = text("$self->{kit}/templates/seeds/release_checklist.md");
    my ($inner) = $kit =~ /<!-- AAPP-PROTOCOL:START[^\n]*\n(.*?)<!-- AAPP-PROTOCOL:END -->/s;
    $self->true_or_die( defined $inner && index( $after, $inner ) >= 0, 'the block is the kit\'s', $after );
    $self->true_or_die( index( $after, 'Old kit conventions.' ) < 0, 'the older block is gone' );
    $self->match_or_die( $after, qr/- \[ \] Project step before\n<!-- AAPP-PROTOCOL:START/,   'the step before is unchanged' );
    $self->match_or_die( $after, qr/<!-- AAPP-PROTOCOL:END -->\n- \[ \] Project step after: deploy\.sh\n/, 'the step after is unchanged' );
    return 1;
}

sub test_inline_marker_mention_ignored
{
    my ($self) = @_;
    my $r = $self->action('A590');
    $self->true_or_die( index( all($r), $UNCLOSED ) < 0, 'no unclosed-marker warning', all($r) );
    $self->match_or_die( $r->{facts}{$CHECKLIST}, qr/Checklist bullet mentioning/, 'the bullet is kept' );
    return 1;
}

sub test_pickup_sync_keeps_ideas
{
    my ($self) = @_;
    my $after = $self->action('A590')->{facts}{'.plans/pickup.md'};
    $self->match_or_die( $after, qr/Revolutionary idea/,       'the idea is kept' );
    $self->match_or_die( $after, qr/<!-- AAPP-PROTOCOL:START/, 'the protocol block is there' );
    return 1;
}

sub test_agents_sync_keeps_project_rules
{
    my ($self) = @_;
    my $after = $self->action('A590')->{facts}{'.agents/AGENTS.md'};
    $self->match_or_die( $after, qr/Bespoke Security Guard/,     'the rule is kept' );
    $self->match_or_die( $after, qr/<!-- AAPP-PROTOCOL:START/, 'the protocol block is there' );
    return 1;
}

sub test_unclosed_marker_fails_safe
{
    my ($self) = @_;
    my $r = $self->action('A594');
    $self->eq_or_die( $r->{exit}, 0, 'init completes' );
    $self->true_or_die( index( all($r), $UNCLOSED ) >= 0, 'the unclosed block is reported', all($r) );
    $self->match_or_die( $r->{facts}{'.plans/pickup.md'}, qr/Precious unbacked idea/, 'the file is left intact' );
    return 1;
}

sub test_project_data_never_overwritten
{
    my ($self) = @_;
    my $facts = $self->action('A590')->{facts};
    $self->match_or_die( $facts->{'.plans/ISSUES.md'},   qr/#999/,                              'ISSUES.md is kept' );
    $self->match_or_die( $facts->{'.agents/CODEMAP.md'}, qr/Project Specific Architecture Map/, 'CODEMAP.md is kept' );
    $self->match_or_die( $facts->{'.agents/PROJECT.MD'}, qr/Project Specific Profile/,          'PROJECT.MD is kept' );
    return 1;
}

# Usage     : my $r = status($self)
# Purpose   : Runs aapp status; once the verb is ported, it logs its briefing event.
# Returns   : The call result.
sub status
{
    my ($self) = @_;
    $self->enable_log( Cwd::getcwd() ) if !@{ $self->{logs} // [] };
    my $r = $self->verb_call('status');
    $self->event_or_die( $r, 'status', 'briefing' );
    return $r;
}

sub test_status_reports_synced
{
    my ($self) = @_;
    my $r = status($self);
    $self->match_or_die( all($r), qr/📑 Templates:  All worktree templates synced/, 'all templates synced' );
    return 1;
}

sub test_status_reports_no_template_drift
{
    my ($self) = @_;
    AAPP::Tests::write_text( $PLAN_TEMPLATE, "# Stale Plan Template\n<!-- Status must be exactly ONE of: Draft | In Progress -->\n" );
    my $r = status($self);
    $self->match_or_die( all($r), qr/📑 Templates:  All worktree templates synced/, 'a plan template left in the project is not reported' );
    return 1;
}

sub test_status_reports_drift
{
    my ($self) = @_;
    my $rules = text('.agents/AGENTS.md');
    $rules =~ s/<!-- AAPP-PROTOCOL:START v[^ ]+ -->/<!-- AAPP-PROTOCOL:START v0.0.1 -->/;
    AAPP::Tests::write_text( '.agents/AGENTS.md', $rules );
    my $r = status($self);
    $self->match_or_die( all($r), qr/📑 Templates:  1 template drifted.*-> run 'aapp init'/, 'one template drifted' );
    $self->match_or_die( all($r), qr{\.agents/AGENTS\.md}, 'the rules file is named' );
    return 1;
}

sub test_templates_have_no_comments
{
    my ($self) = @_;
    my $allowed = sub {
        my ( $file, $line ) = @_;
        return 1 if $line =~ /^<!-- AAPP-PROTOCOL:START v\S+ -->$/ || $line eq '<!-- AAPP-PROTOCOL:END -->';
        return 1 if $file =~ m{/group-template\.md\z} && ( $line =~ /^<!-- AAPP-PROTOCOL v\S+ -->$/ || $line eq '<!-- AAPP-GROUP-SPEC:END -->' );
        return 0;
    };
    my @files = ( glob("$self->{kit}/templates/documents/*.md"), glob("$self->{kit}/templates/checklists/*.md") );
    $self->true_or_die( scalar(@files) >= 5, 'the document and checklist templates are found', "@files" );
    my @bad;
    foreach my $file (@files) {
        my @lines = split( /\n/, text($file) );
        foreach my $i ( 0 .. $#lines ) {
            next if index( $lines[$i], '<!--' ) < 0 || $allowed->( $file, $lines[$i] );
            push @bad, ( $file =~ s{.*/templates/}{}r ) . ':' . ( $i + 1 ) . ": $lines[$i]";
        }
    }
    $self->eq_or_die( join( "\n", @bad ), '', 'no HTML comment but the protocol markers and the group template\'s version and spec delimiter lines' );
    return 1;
}

sub test_start_skill_text
{
    my ($self) = @_;
    my $skill = text("$self->{kit}/templates/skills/aapp/SKILL.md");
    $self->match_or_die( $skill, qr/^name: aapp$/m, 'the skill names itself' );
    $self->true_or_die( index( $skill, $_ ) >= 0, "the skill names $_" ) for '.agents/AGENTS.md', 'aapp status', 'aapp help';
    $self->true_or_die( $skill !~ m{(?:^|[^.A-Za-z])/(?:home|Users)/|view_file|run_command|CommandLine}, 'no machine path or tool' );
    return 1;
}

sub test_init_installs_start_skill_and_onboarding
{
    my ($self) = @_;
    $self->file_exists_or_die('.agents/skills/aapp/SKILL.md');
    $self->true_or_die( -e '.claude/skills/aapp/SKILL.md', 'the skill is linked for Claude' );
    my ($item) = grep { index( $_, 'Onboarding' ) >= 0 } split( /\n/, text('.plans/pickup.md') );
    $item //= '';
    $self->true_or_die( index( lc($item), lc($_) ) >= 0, "the onboarding item names $_", $item )
        for '.agents/CODEMAP.md', 'ARCHITECTURE.md', '.agents/PROJECT.MD', 'placeholder', 'entry point';
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
