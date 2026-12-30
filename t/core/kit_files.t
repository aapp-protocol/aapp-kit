package AAPP::T::Core::KitFiles;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/kit_files.md. Run alone: prove -l t/core/kit_files.t

# A path of each kind the kit keeps for itself.
our @KIT_PATHS = qw(
    .claude/settings.json .claude/settings.local.json .agents/claude/settings.json
    .agents/skills/aapp/SKILL.md .agents/skills/aapp-freeze/SKILL.md .agents/skills/aapp-hooks/registry.tsv
    .agents/skills/plan/SKILL.md .claude/skills/aapp/SKILL.md .claude/skills/aapp-done/SKILL.md .claude/skills/plan/SKILL.md
    .githooks/pre-commit .githooks/aapp-pre-commit .githooks/blast-radius-guard .git/hooks/pre-commit .git/config
    .cursor/rules/aapp.mdc
);

# Paths that only look like them, or are the project's own.
our @OTHER_PATHS = qw(
    .agents/PROJECT.MD .agents/CODEMAP.md .agents/AGENTS.md .agents/skills/custom-deploy/SKILL.md
    .agents/skills/planning/SKILL.md .agents/skills/aappliance/SKILL.md .claude/skills/custom-deploy/SKILL.md
    .plans/current/P1-x.md templates/skills/aapp-done/SKILL.md templates/aapp-pre-commit src/config
);

sub test_kit_files_list
{
    my ($self) = @_;
    my $refusal = sub { return $self->lib_call( 'kit_files', 'refusal', $_[0] )->{ret}[0]; };
    foreach my $path (@KIT_PATHS) {
        my $relative = $refusal->($path);
        $self->true_or_die( ( $relative // '' ) =~ /strictly prohibited/, "$path is the kit's", $relative // 'undef' );
        $self->eq_or_die( $refusal->("/srv/repo/$path"), $relative, "$path by its absolute path" );
    }
    foreach my $path (@OTHER_PATHS) {
        $self->eq_or_die( $refusal->($path) // '',              '', "$path is not the kit's" );
        $self->eq_or_die( $refusal->("/srv/repo/$path") // '', '', "nor by its absolute path" );
    }
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
