package AAPP::T::Actions::E1;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd             ();
use File::Path      ();
use POSIX           ();
use AAPP::Doc       ();
use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Epoch E1: the Incubator (Pool L), on the action worker's one copy of the prepared repository; each
# action runs in its repository and records what its checks read. Inventory: .plans/pickup/salvage/draft.md.

# Usage     : my $r = in_repo($self, sub { ... })
# Purpose   : Runs the code in the prepared repository of the action worker's copy, the next Plan ID
#             above every plan there (the seeded pools hold plans past the schema's first free ID).
# Returns   : What the code returns.
sub in_repo
{
    my ( $self, $code ) = @_;
    return $self->in_dir(
        $self->prepared_repo(),
        sub {
            my ($top) = sort { $b <=> $a } map { m{/P([0-9]+)-[^/]*\.md\z} ? $1 : () } glob('.plans/current/P*.md'), glob('.plans/done/P*.md');
            $self->ok_cmd( 'git', 'config', 'aapp.planId', $top + 1 ) if defined $top && num( next_id($self) ) <= $top;
            return $code->();
        }
    );
}

# Usage     : my $n = num('P-34')
# Purpose   : A Plan ID's number.
# Returns   : The number.
sub num { my ($id) = @_; return ( $id =~ /([0-9]+)/ )[0]; }

# Usage     : my $out = git_out($self, @args)
# Purpose   : A git command that must succeed, its output without the final newline.
# Returns   : The output.
sub git_out { my ( $self, @args ) = @_; return $self->ok_cmd( 'git', @args )->{out} =~ s/\n\z//r; }

# Usage     : my $id = next_id($self)
# Purpose   : The Plan ID the next draft claims.
# Returns   : 'P-<n>'.
sub next_id { my ($self) = @_; return 'P-' . git_out( $self, 'config', 'aapp.planId' ); }

# Usage     : my $facts = plans_head($self)
# Purpose   : The plans worktree after a draft: its uncommitted paths, its last commit's subject and files.
# Returns   : { porcelain, subject, files => [...] }.
sub plans_head
{
    my ($self) = @_;
    my ( $subject, undef, @files ) = split( /\n/, git_out( $self, '-C', '.plans', 'log', '-1', '--format=%s%n', '--name-only' ) );
    return { porcelain => git_out( $self, '-C', '.plans', 'status', '--porcelain' ), subject => $subject, files => [ grep { $_ ne '' } @files ] };
}

# Usage     : my $p = drafted($self, sub { verb_call ... })
# Purpose   : Runs one draft call and records the plan it made: the call, the ID it claimed, the file's
#             name and text (none when the draft made no file).
# Returns   : { id, call, file, text }.
sub drafted
{
    my ( $self, @args ) = @_;
    my $opt  = ref( $args[0] ) eq 'HASH' ? shift(@args) : {};
    my $id   = next_id($self);
    my $call = $self->verb_call( $opt, 'draft', @args );
    my ($n)  = $id =~ /([0-9]+)/;
    my ($file) = glob(".plans/current/P$n-*.md");
    return { id => $id, call => $call, file => defined $file ? $file =~ s{.*/}{}r : '', text => AAPP::Tests::plan_text($file), scratch => scratch_text($id) };
}

# Usage     : my $text = scratch_text('P-3')
# Purpose   : A plan's scratch file's text (AAPP::Tests::scratch_read, the one reader).
# Returns   : Its text; undef when the file is missing.
sub scratch_text { my ($id) = @_; return AAPP::Tests::scratch_read($id); }

AAPP::Tests::register_action(
    'A010',
    epoch => 'E1',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                $self->ok_cmd( 'git', 'config', 'aapp.commitMode',    'microcommits' );
                $self->ok_cmd( 'git', 'config', 'aapp.changelogMode', 'commit' );
                AAPP::Tests::write_text( '.plans/staged_canary.md', "canary\n" );
                $self->ok_cmd( 'git', '-C', '.plans', 'add', 'staged_canary.md' );
                my $p      = drafted( $self, 'fix-the-parser' );
                my $after  = next_id($self);
                my $staged = git_out( $self, '-C', '.plans', 'diff', '--cached', '--name-only' );
                my $head   = plans_head($self);
                $self->ok_cmd( 'git', '-C', '.plans', 'rm', '-q', '--cached', 'staged_canary.md' );
                unlink('.plans/staged_canary.md');
                $self->ok_cmd( 'git', 'config', 'aapp.commitMode',    'atomic' );
                $self->ok_cmd( 'git', 'config', 'aapp.changelogMode', 'plan' );
                return { results => { draft => $p->{call} }, facts => { %{$p}, %{$head}, call => undef, next => $after, staged => $staged, today => POSIX::strftime( '%Y-%m-%d', localtime ) } };
            }
        );
    }
);

# Titles holding sed metacharacters (D1): each is drafted, the plan's file and text recorded.
our @TITLES = ( 'fix/the-parser', 'salt-&-pepper', 'path/to-thing', 'back\\slash', 'brackets-[x]', 'star-*-glob', 'dollar-$HOME' );

AAPP::Tests::register_action(
    'A011',
    epoch => 'E1',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                my ( %t, %r );
                foreach my $title (@TITLES) {
                    my $p = drafted( $self, $title );
                    $r{$title} = $p->{call};
                    $t{$title} = { exit => $p->{call}{exit}, id => $p->{id}, file => $p->{file}, text => $p->{text} };
                    $t{$title}{porcelain} = git_out( $self, '-C', '.plans', 'status', '--porcelain' ) if $title eq $TITLES[0];
                }
                return { results => \%r, facts => { titles => \%t } };
            }
        );
    }
);

# The bare draft (P-97): the first open pickup note, its title longer than 60 characters, its text
# naming a pickup file, under a 50-character subject limit.
our $LONG_TITLE = 'This Is A Truly Extremely Substantially Very Long Title That Exceeds Normal Lengths Considerably For Testing The Slug Bounding Feature Thoroughly';
our $NOTE_TEXT  = 'a text naming `.plans/pickup/x.md` for background context.';

AAPP::Tests::register_action(
    'A012',
    epoch => 'E1',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                File::Path::make_path('.plans/pickup');
                AAPP::Tests::write_text( '.plans/pickup/x.md', '' );
                AAPP::T::Actions::E0::insert_after( '.plans/pickup.md', '## 🆕 New Ideas / Prompt Inputs', "- [ ] $LONG_TITLE: $NOTE_TEXT" );
                $self->ok_cmd( 'git', '-C', '.plans', 'add', 'pickup.md' );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'pickup entry with file' );
                $self->ok_cmd( 'git', 'config', 'aapp.subjectMaxLen', '50' );
                my $p    = drafted( $self, { stdin => '' } );
                my $head = plans_head($self);
                $self->ok_cmd( 'git', 'config', '--unset', 'aapp.subjectMaxLen' );
                return { results => { draft => $p->{call} }, facts => { %{$p}, %{$head}, call => undef, title => $LONG_TITLE, text_line => $NOTE_TEXT } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A013',
    epoch => 'E1',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                my $pickup = AAPP::Tests::read_text('.plans/pickup.md');
                my @before = glob('.plans/current/*.md');
                AAPP::Tests::write_text( '.plans/pickup.md', '' );
                my $r     = $self->verb_call( { stdin => '' }, 'draft' );
                my @after = glob('.plans/current/*.md');
                AAPP::Tests::write_text( '.plans/pickup.md', $pickup );
                return { results => { draft => $r }, facts => { before => scalar(@before), after => scalar(@after) } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A014',
    epoch => 'E1',
    pools => [ 'L', 'I' ],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                my $roadmap = AAPP::Tests::read_text('.plans/issues_road_map.md');
                my $p       = drafted( $self, 'promote-me', 'issue', '8' );
                my $head    = plans_head($self);
                my ($row)   = grep {/^\| #8 \|/} split( /\n/, AAPP::Tests::read_text('.plans/ISSUES.md') );
                my $before  = next_id($self);
                my %refused = ( archived => $self->verb_call( 'draft', 'from-archive', 'issue', '1' ), unknown => $self->verb_call( 'draft', 'from-nowhere', 'issue', '999' ) );
                return {
                    results => { draft => $p->{call}, %refused },
                    facts   => {
                        %{$p}, %{$head},
                        call            => undef,
                        row             => $row,
                        roadmap_same    => AAPP::Tests::read_text('.plans/issues_road_map.md') eq $roadmap ? 1 : 0,
                        id_before       => $before,
                        id_after        => next_id($self),
                        refused_files   => scalar( () = glob('.plans/current/*-from-*.md') ),
                    },
                };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A015',
    epoch => 'E1',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                my $p = drafted( $self, 'auth-rework', 'group' );
                return {
                    results => { draft => $p->{call} },
                    facts   => { %{$p}, %{ plans_head($self) }, call => undef, next => next_id($self), amendments_files => scalar( () = glob('.plans/current/*-amendments.md') ) },
                };
            }
        );
    }
);

# Drafts that fail around the refine checklist (P-174): one with a template home that holds no checklist
# (refused before anything is written), one refused by an on-refine handler after the checklist was
# written (registry set back after).
AAPP::Tests::register_action(
    'A044',
    epoch => 'E1',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                my %r;
                my $env  = $self->verb_env();
                my $home = "$self->{scratch}/tpl-no-checklist";
                File::Path::make_path("$home/documents");
                AAPP::Tests::write_text( "$home/documents/plan-template.md", AAPP::Tests::read_text("$env->{AAPP_TEMPLATES}/documents/plan-template.md") );
                my $id0  = next_id($self);
                my $call = $self->perl_call( { env => { %{$env}, AAPP_TEMPLATES => $home }, release_leases => 0 }, 'AAPP::Runner::Plan', 'run', 'AAPP::Runner::Plan', 'draft', 'no-checklist' );
                $call->{exit} = $AAPP::Tests::EXIT_FOR{ $call->{ret}[0] // '' } // 2;
                $r{unreadable} = $call;
                my %f = ( unreadable => { id => $id0, next => next_id($self), plans => scalar( () = glob('.plans/current/P*-no-checklist.md') ), scratch => scratch_text($id0) } );

                my $handler  = "$self->{scratch}/rf-refuse.sh";
                my $registry = '.agents/skills/aapp-hooks/registry.tsv';
                AAPP::Tests::write_text( $handler, "#!/bin/sh\ncat > /dev/null\nexit 1\n" );
                chmod( 0755, $handler ) or die "cannot chmod $handler: $!\n";
                my $hash = $self->verb_call( 'hook-hash', $handler, 'on-refine', '10', 'gate' )->{out};
                my $prev = -f $registry ? AAPP::Tests::read_text($registry) : undef;
                File::Path::make_path('.agents/skills/aapp-hooks');
                AAPP::Tests::write_text( $registry, join( '', map {"$_\n"} grep {/^on-refine\t/} split( /\n/, $hash ) ) );
                my $p = drafted( $self, 'refused-draft' );
                defined $prev ? AAPP::Tests::write_text( $registry, $prev ) : unlink($registry);
                $r{refused} = $p->{call};
                $f{refused} = { id => $p->{id}, file => $p->{file}, scratch => $p->{scratch} };
                return { results => \%r, facts => \%f };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A016',
    epoch   => 'E1',
    depends => ['A015'],
    pools   => ['L'],
    code    => sub {
        my ($self) = @_;
        my $group = $self->action('A015')->{facts};
        return in_repo(
            $self,
            sub {
                my $p = drafted( $self, 'login-form', 'group', $group->{id} );
                return {
                    results => { draft => $p->{call} },
                    facts   => { %{$p}, %{ plans_head($self) }, call => undef, group => $group->{id}, group_text => AAPP::Tests::plan_text(".plans/current/$group->{file}") },
                };
            }
        );
    }
);

# TDD (inventory .plans/pickup/salvage/tdd.md): a new slug drafted with its sections; then the sections
# filled three ways, each committed, and the plan frozen after each.
our $TDD_TEST = '- [ ] `tests/test_x.sh::test_fail` -> asserts error';

# Usage     : tdd_fill($self, $file, $test_file)
# Purpose   : Writes one Required Test and one Required Test File under the plan's TDD headings and
#             commits it.
# Returns   : 1
sub tdd_fill
{
    my ( $self, $file, $test_file ) = @_;
    AAPP::Tests::plan_change(
        $file,
        sub {
            my ($doc) = @_;
            return $doc->sub_append( 'Implementation Steps', 'Required Tests', $TDD_TEST )
                && $doc->sub_append( 'Blast Radius', 'Required Test Files', AAPP::Doc::Plan::target_render( { path => $test_file } ) );
        }
    );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'tdd fixture' );
    return 1;
}

AAPP::Tests::register_action(
    'A020',
    epoch => 'E1',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                my $id   = next_id($self);
                my $r    = $self->verb_call( 'tdd', 'auto-scaffold-slug' );
                my ($n)  = $id =~ /([0-9]+)/;
                my ($f)  = glob(".plans/current/P$n-*.md");
                return { results => { tdd => $r }, facts => { id => $id, file => $f // '', text => AAPP::Tests::plan_text($f), subject => plans_head($self)->{subject} } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A021',
    epoch => 'E1',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                my $id   = AAPP::T::Actions::E0::draft( $self, 'tdd-plan' );
                my $file = AAPP::T::Actions::E0::plan_file($id);
                my %r    = ( first => $self->verb_call( 'tdd', $id ) );
                my $text = AAPP::Tests::plan_text($file);
                my $head = plans_head($self);
                $r{again} = $self->verb_call( 'tdd', $id );
                return { results => \%r, facts => { id => $id, text => $text, subject => $head->{subject}, porcelain => $head->{porcelain}, same => AAPP::Tests::plan_text($file) eq $text ? 1 : 0 } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A022',
    epoch => 'E1',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        my %r = ( outside => $self->in_dir( "$self->{dir}/edges/non_repo", sub { $self->verb_call( 'tdd', 'P-1' ) } ) );
        $r{unknown} = in_repo( $self, sub { $self->verb_call( 'tdd', 'P-999' ) } );
        return { results => \%r };
    }
);

AAPP::Tests::register_action(
    'A023',
    epoch   => 'E1',
    depends => ['A020'],
    pools   => ['L'],
    code    => sub {
        my ($self) = @_;
        my $id = $self->action('A020')->{facts}{id};
        return in_repo(
            $self,
            sub {
                AAPP::T::Actions::E0::prep( $self, $id );
                return { results => { freeze => $self->verb_call( 'freeze', $id ) } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A024',
    epoch   => 'E1',
    depends => ['A023'],
    pools   => ['L'],
    code    => sub {
        my ($self) = @_;
        my $id = $self->action('A020')->{facts}{id};
        return in_repo(
            $self,
            sub {
                my $file = AAPP::T::Actions::E0::plan_file($id);
                tdd_fill( $self, $file, 'tests/test_y.sh' );
                my $r = $self->verb_call( 'freeze', $id );
                $self->ok_cmd( 'git', '-C', '.plans', 'revert', '--no-edit', 'HEAD' );
                return { results => { freeze => $r } };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A025',
    epoch   => 'E1',
    depends => ['A024'],
    pools   => ['L'],
    code    => sub {
        my ($self) = @_;
        my $id = $self->action('A020')->{facts}{id};
        return in_repo(
            $self,
            sub {
                my $file = AAPP::T::Actions::E0::plan_file($id);
                tdd_fill( $self, $file, 'tests/test_x.sh' );
                my $r = $self->verb_call( 'freeze', $id );
                return { results => { freeze => $r }, facts => { text => AAPP::Tests::plan_text($file) } };
            }
        );
    }
);

# Freeze (inventory .plans/pickup/salvage/freeze.md).

# Usage     : my $case = freeze_case($self, 'no-targets', { resolve => 1, edit => sub { $_[0]->set_field(…); 1 }, commit => 1 })
# Purpose   : Drafts a plan (a group with group => 1), ticks its questions when asked, edits it through
#             AAPP::Doc::Plan with the edit (committed unless commit is 0), then freezes it.
# Returns   : { id, call, same (the file unchanged by the freeze), head_same (no plans commit), status, text }.
sub freeze_case
{
    my ( $self, $slug, $opt ) = @_;
    my $id   = AAPP::T::Actions::E0::draft( $self, $slug, $opt->{group} ? 'group' : () );
    my $file = AAPP::T::Actions::E0::plan_file($id);
    AAPP::T::Actions::E0::prep( $self, $id ) if $opt->{resolve};
    if ( $opt->{edit} ) {
        AAPP::Tests::plan_change( $file, $opt->{edit} );
        $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "fixture: $slug" ) if $opt->{commit} // 1;
    }
    my $before = AAPP::Tests::plan_text($file);
    my $head   = git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' );
    my $call   = $self->verb_call( 'freeze', $id );
    my $text   = AAPP::Tests::plan_text($file);
    return {
        id        => $id,
        call      => $call,
        same      => $text eq $before ? 1 : 0,
        head_same => git_out( $self, '-C', '.plans', 'rev-parse', 'HEAD' ) eq $head ? 1 : 0,
        status    => AAPP::Tests::text_value( $text, 'Status' ) // '',
        text      => $text
    };
}

# Usage     : drop_targets($doc)
# Purpose   : Removes the entries of a plan's Target Files sub-block.
# Returns   : 1
sub drop_targets
{
    my ($doc) = @_;
    my $sub = $doc->sub_block( 'Blast Radius', 'Target Files' ) or return 1;
    foreach my $i ( reverse 1 .. $#{$sub} ) {
        AAPP::Doc::remove( $sub, undef, $i, 1 ) if defined AAPP::Doc::Plan::target_parse( $sub->[$i] );
    }
    return 1;
}

# Usage     : changelog_to('Fixed: x')
# Purpose   : A freeze_case edit setting the plan's Changelog field (undef removes it).
# Returns   : The edit.
sub changelog_to
{
    my ($value) = @_;
    return sub { $_[0]->set_field( 'Changelog', $value ); return 1; };
}

# Usage     : numbered_five($doc)
# Purpose   : A hand edit out of order: the Technical Blueprint heading carries the number 5.
# Returns   : 1
sub numbered_five
{
    my ($doc) = @_;
    my $list = $doc->section_list('Technical Blueprint') or return 0;
    my ( undef, $name ) = AAPP::Doc::heading( $list->[0] );
    AAPP::Doc::replace( $list, undef, 0, 1, "## 5. $name\n" );
    return 1;
}

# Usage     : my ($results, $facts) = split_cases(%cases)
# Purpose   : Freeze cases as an action's named calls and their facts (each case less its call).
# Returns   : (\%results, \%facts).
sub split_cases
{
    my (%cases) = @_;
    my %results = map { ( $_ => $cases{$_}{call} ) } keys %cases;
    my %facts   = map { my %c = %{ $cases{$_} }; delete $c{call}; ( $_ => \%c ) } keys %cases;
    return ( \%results, \%facts );
}

AAPP::Tests::register_action(
    'A037',
    epoch => 'E1',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                my $long = 'x' x 320;
                my %c    = (
                    open_questions => freeze_case( $self, 'open-questions' ),
                    no_targets     => freeze_case( $self, 'no-targets', { resolve => 1, edit => \&drop_targets } ),
                    uncommitted    => freeze_case( $self, 'uncommitted-edit', { resolve => 1, commit => 0, edit => sub { return $_[0]->change_log_add( '2026-11-16', 'design edit not yet committed' ); } } ),
                    cl_missing     => freeze_case( $self, 'cl-missing', { resolve => 1, edit => changelog_to(undef) } ),
                    cl_bad         => freeze_case( $self, 'cl-bad',     { resolve => 1, edit => changelog_to('Shipped a thing') } ),
                    cl_long        => freeze_case( $self, 'cl-long',    { resolve => 1, edit => changelog_to("Added: $long") } ),
                    out_of_order   => freeze_case( $self, 'out-of-order', { resolve => 1, edit => \&numbered_five } ),
                );
                my ( $results, $facts ) = split_cases(%c);
                $results->{unknown} = $self->verb_call( 'freeze', 'P-999' );
                return { results => $results, facts => $facts };
            }
        );
    }
);

AAPP::Tests::register_action(
    'A038',
    epoch => 'E1',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                local @ENV{qw(AAPP_AGENT_NAME AAPP_AGENT_VENDOR AAPP_AGENT_MODEL)};
                delete @ENV{qw(AAPP_AGENT_NAME AAPP_AGENT_VENDOR AAPP_AGENT_MODEL)};
                my %c    = ( ready => freeze_case( $self, 'ready-plan', { resolve => 1 } ) );
                my $head = plans_head($self);
                $c{cl_ok} = freeze_case( $self, 'cl-ok', { resolve => 1, edit => changelog_to('Fixed: Parser handles empty input') } );
                my $pre_id = AAPP::T::Actions::E0::draft( $self, 'blk-pre' );
                AAPP::T::Actions::E0::prep( $self, $pre_id );
                my $pre_pf = AAPP::T::Actions::E0::plan_file($pre_id);
                AAPP::Tests::plan_change( $pre_pf, sub { $_[0]->set_field( 'Status', '🟥 BLOCKED' ); $_[0]->set_field( 'Blocked On', '#10 (was 🟣 Under Review)' ); } );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'pre-start blocked' );
                my $r_pre = $self->verb_call( 'freeze', $pre_id );
                my $pre_bon = AAPP::Tests::plan_value( $pre_pf, 'Blocked On' ) // '';

                my $hlt_id = AAPP::T::Actions::E0::draft( $self, 'blk-hlt' );
                AAPP::T::Actions::E0::prep( $self, $hlt_id );
                my $hlt_pf = AAPP::T::Actions::E0::plan_file($hlt_id);
                AAPP::Tests::plan_change( $hlt_pf, sub { $_[0]->set_field( 'Status', '🟥 BLOCKED' ); $_[0]->set_field( 'Blocked On', '#10 (was ⚡ In Development)' ); } );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'halted blocked' );
                my $r_hlt = $self->verb_call( 'freeze', $hlt_id );

                my ( $results, $facts ) = split_cases(%c);
                $results->{blocked_pre}    = $r_pre;
                $facts->{blocked_pre}      = { status => AAPP::Tests::plan_value( $pre_pf, 'Status' ) // '', blocked_on => $pre_bon };
                $results->{blocked_halted} = $r_hlt;
                $facts->{blocked_halted}   = { status => AAPP::Tests::plan_value( $hlt_pf, 'Status' ) // '' };
                my $before = AAPP::Tests::plan_text( AAPP::T::Actions::E0::plan_file( $c{ready}{id} ) );
                $results->{again} = $self->verb_call( 'freeze', $c{ready}{id} );
                $facts->{again_same} = AAPP::Tests::plan_text( AAPP::T::Actions::E0::plan_file( $c{ready}{id} ) ) eq $before ? 1 : 0;
                $facts->{subject}    = $head->{subject};
                $facts->{porcelain}  = $head->{porcelain};
                $facts->{ai}         = git_out( $self, 'config', 'aapp.aiAttribution' );
                return { results => $results, facts => $facts };
            }
        );
    }
);

# A refusing hook in the plans worktree (#81): its own hooks folder for the one freeze, then removed.
AAPP::Tests::register_action(
    'A039',
    epoch => 'E1',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                my $id = AAPP::T::Actions::E0::draft( $self, 'loud-fail-plan' );
                AAPP::T::Actions::E0::prep( $self, $id );
                my $hooks = "$self->{dir}/refusing-hooks";
                File::Path::make_path($hooks);
                AAPP::Tests::write_text( "$hooks/pre-commit", "#!/bin/sh\necho 'pre-commit hook refusing plans commit' >&2\nexit 1\n" );
                chmod( 0755, "$hooks/pre-commit" );
                my $old = $self->run_cmd( 'git', '-C', '.plans', 'config', 'core.hooksPath' )->{out} =~ s/\n\z//r;
                $self->ok_cmd( 'git', '-C', '.plans', 'config', 'core.hooksPath', $hooks );
                my $r = $self->verb_call( 'freeze', $id );
                $old eq '' ? $self->ok_cmd( 'git', '-C', '.plans', 'config', '--unset', 'core.hooksPath' ) : $self->ok_cmd( 'git', '-C', '.plans', 'config', 'core.hooksPath', $old );
                AAPP::T::Actions::E0::restore_committed( $self, AAPP::T::Actions::E0::plan_file($id) );
                return { results => { freeze => $r } };
            }
        );
    }
);

# A group plan without its Architecture & Codemap section (P-64): refused; with 'No changes.': frozen.
AAPP::Tests::register_action(
    'A041',
    epoch => 'E1',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                my $without = freeze_case( $self, 'grp-arch', { group => 1, resolve => 1, edit => sub { return $_[0]->remove_section('Architecture & Codemap'); } } );
                my $file = AAPP::T::Actions::E0::plan_file( $without->{id} );
                AAPP::T::Actions::E0::plan_section_add( $file, '## Architecture & Codemap', 'No changes.' );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'arch: no changes' );
                my $r = $self->verb_call( 'freeze', $without->{id} );
                return { results => { without => $without->{call}, with => $r }, facts => { without_status => $without->{status}, status => AAPP::Tests::plan_value( $file, 'Status' ) } };
            }
        );
    }
);

# conflict-check and conflict-free (P-65; inventory .plans/pickup/salvage/conflict.md): drafted plans
# with their own Target Files; Status set by hand, uncommitted, for a call and dropped after it.

# Usage     : my $id = cf_plan($self, 'ca', ['src/cf-a.sh'] [, $group])
# Purpose   : Drafts a plan (into a group when given) whose Target Files are exactly the paths given.
# Returns   : The Plan ID.
sub cf_plan
{
    my ( $self, $slug, $paths, $group ) = @_;
    my $id   = AAPP::T::Actions::E0::draft( $self, $slug, defined $group ? ( 'group', $group ) : () );
    my $file = AAPP::T::Actions::E0::plan_file($id);
    AAPP::Tests::plan_change( $file, sub { return AAPP::T::Actions::E0::targets_to( $_[0], $paths, 'target.' ); } );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "targets $id" );
    return $id;
}

# Usage     : my $r = with_status($self, { 'P-5' => '⚡ In Development' }, @call)
# Purpose   : One verb call with plans' Status set by hand (uncommitted); each is set back after it.
# Returns   : The call result.
sub with_status
{
    my ( $self, $status, @call ) = @_;
    my %was;
    foreach my $id ( keys %{$status} ) {
        my $file = AAPP::T::Actions::E0::plan_file($id);
        $was{$file} = AAPP::Tests::plan_value( $file, 'Status' );
        set_status( $file, $status->{$id} );
    }
    my $r = $self->verb_call(@call);
    set_status( $_, $was{$_} ) foreach keys %was;
    return $r;
}

# Usage     : set_status($file, '⚡ In Development')
# Purpose   : Sets a plan's Status field through AAPP::Doc::Plan (uncommitted).
# Returns   : The file.
sub set_status
{
    my ( $file, $status ) = @_;
    return AAPP::Tests::plan_change( $file, sub { return $_[0]->set_field( 'Status', $status ); } );
}

AAPP::Tests::register_action(
    'A042',
    epoch => 'E1',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                my %id;
                $id{a} = cf_plan( $self, 'ca', ['src/cf-a.sh'] );
                $id{b} = cf_plan( $self, 'cb', ['src/cf-b.sh'] );
                $id{c} = cf_plan( $self, 'cc', ['src/cf-a.sh'] );
                $id{d} = cf_plan( $self, 'cd', [ 'src/cf-d.sh', 'CHANGELOG.md' ] );
                $id{e} = cf_plan( $self, 'ce', [ 'src/cf-e.sh', 'CHANGELOG.md' ] );
                my %r = (
                    disjoint => $self->verb_call( 'plan', 'conflict-check', @id{qw(a b)} ),
                    overlap  => $self->verb_call( 'plan', 'conflict-check', @id{qw(a c)} ),
                    shared   => $self->verb_call( 'plan', 'conflict-check', @id{qw(d e)} ),
                    in_flight => with_status( $self, { $id{a} => '⚡ In Development' }, 'plan', 'conflict-free' ),
                    reference => $self->verb_call( 'plan', 'conflict-free', $id{a} ),
                    many      => $self->verb_call( 'plan', 'conflict-check', @id{qw(a b c)} ),
                );
                $id{g}  = AAPP::T::Actions::E0::draft( $self, 'g-one', 'group' );
                $id{m1} = cf_plan( $self, 'gm1', ['src/cf-m1.sh'], $id{g} );
                $id{m2} = cf_plan( $self, 'gm2', ['src/cf-m2.sh'], $id{g} );
                $r{group} = $self->verb_call( 'plan', 'conflict-check', $id{g} );

                $id{g2} = AAPP::T::Actions::E0::draft( $self, 'g-two', 'group' );
                $id{x}  = cf_plan( $self, 'gx', ['src/cf-x.sh'], $id{g2} );
                $id{y}  = cf_plan( $self, 'gy', ['src/cf-x.sh'], $id{g2} );
                $id{z}  = cf_plan( $self, 'gz', ['src/cf-z.sh'], $id{g2} );
                $r{waves} = $self->verb_call( 'plan', 'conflict-free', $id{g2} );
                $id{o} = cf_plan( $self, 'go', ['src/cf-z.sh'] );
                $r{waves_in_flight} = with_status( $self, { $id{o} => '⚡ In Development' }, 'plan', 'conflict-free', $id{g2} );

                $id{g3} = AAPP::T::Actions::E0::draft( $self, 'g-three', 'group' );
                $id{p}  = cf_plan( $self, 'gp', ['src/cf-p.sh'], $id{g3} );
                $id{q}  = cf_plan( $self, 'gq', ['src/cf-q.sh'], $id{g3} );
                $id{r}  = cf_plan( $self, 'gr', ['src/cf-q.sh'], $id{g3} );
                $id{s}  = cf_plan( $self, 'gs', ['src/cf-s.sh'], $id{g3} );
                $r{waves_filtered} = with_status( $self, { $id{p} => '✅ Done', $id{q} => '⚡ In Development' }, 'plan', 'conflict-free', $id{g3} );

                $r{json_disjoint} = $self->verb_call( 'plan', 'conflict-check', @id{qw(a b)}, 'json' );
                $r{json_overlap}  = $self->verb_call( 'plan', 'conflict-check', @id{qw(a c)}, 'json' );
                $r{json_group}    = $self->verb_call( 'plan', 'conflict-free', $id{g2}, 'json' );
                $r{json_free}     = $self->verb_call( 'plan', 'conflict-free', 'json' );
                my $fa = AAPP::T::Actions::E0::plan_file( $id{a} );
                my $fb = AAPP::T::Actions::E0::plan_file( $id{b} );
                AAPP::Tests::plan_change( $fa, sub { $_[0]->set_field( 'Status', '🟥 BLOCKED' ); $_[0]->set_field( 'Blocked On', '#10 (was ⚡ In Development)' ); } );
                AAPP::Tests::plan_change( $fb, sub { $_[0]->set_field( 'Status', '🟥 BLOCKED' ); $_[0]->set_field( 'Blocked On', '#11 (was 🟣 Under Review)' ); } );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'cf blocked fixture' );
                $r{blocked} = $self->verb_call( 'plan', 'conflict-free' );
                return { results => \%r, facts => { id => \%id } };
            }
        );
    }
);

# Joining a group in development under strict governance (P-130): the group's Status is set by hand,
# as the join reads only the Status and the governance mode; it is set back afterwards.
AAPP::Tests::register_action(
    'A043',
    epoch => 'E1',
    pools => ['L'],
    code  => sub {
        my ($self) = @_;
        return in_repo(
            $self,
            sub {
                my $g    = drafted( $self, 'sj', 'group' );
                my $file = ".plans/current/$g->{file}";
                set_status( $file, '⚡ In Development' );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "fixture: $g->{id} in development" );
                $self->ok_cmd( 'git', 'config', 'aapp.governance', 'strict' );
                my $before = next_id($self);
                my %r      = ( no_why => $self->verb_call( 'draft', 'sj-a', 'group', $g->{id} ) );
                my $after  = next_id($self);
                # A post-refine handler keeps the strict-mode join draft's envelope in .git/sj-post.json.
                my $kept     = Cwd::getcwd() . '/.git/sj-post.json';
                my $handler  = "$self->{scratch}/sj-post.sh";
                my $registry = '.agents/skills/aapp-hooks/registry.tsv';
                AAPP::Tests::write_text( $handler, "#!/bin/sh\ncat > '$kept'\n" );
                chmod( 0755, $handler ) or die "cannot chmod $handler: $!\n";
                my $hash = $self->verb_call( 'hook-hash', $handler, 'post-refine', '10', 'notify' )->{out};
                my $prev = -f $registry ? AAPP::Tests::read_text($registry) : undef;
                File::Path::make_path('.agents/skills/aapp-hooks');
                AAPP::Tests::write_text( $registry, join( '', map {"$_\n"} grep {/^post-refine\t/} split( /\n/, $hash ) ) );
                my $b = drafted( $self, 'sj-b', 'group', $g->{id}, 'why', 'the parser needs a member of its own' );
                defined $prev ? AAPP::Tests::write_text( $registry, $prev ) : unlink($registry);
                $r{why} = $b->{call};
                my $b_files = git_out( $self, '-C', '.plans', 'show', '--name-only', '--format=', 'HEAD' );
                $self->ok_cmd( 'git', 'config', '--unset', 'aapp.governance' );
                my $c = drafted( $self, 'sj-c', 'group', $g->{id} );
                $r{hitl} = $c->{call};
                my $ledger = AAPP::Tests::plan_text($file);
                set_status( $file, '🟣 Under Review' );
                $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', "fixture: $g->{id} back in review" );
                return {
                    results => \%r,
                    facts   => { group => $g->{id}, group_file => $g->{file}, ledger => $ledger, id_before => $before, id_after => $after, with_why => $b->{id}, without => $c->{id}, why_files => [ split( /\n/, $b_files ) ],
                    why_post => AAPP::Tests::read_text($kept) },
                };
            }
        );
    }
);

1;
