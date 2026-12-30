package AAPP::T::Core::WorktreeHooks;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd ();
use File::Path      ();
use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/core/worktree_hooks.md. Run alone: prove -l t/core/worktree_hooks.t
# The tests share one copy of the prepared repository (Pool K): plan P-61 has the targets src/k11.py and src/k12.py.
# It is started once (A570); the refused commit (A571), the commit record's rewrites (A572-A576) and the refused
# merge (A577) are actions on it, each run once and recording as facts what its checks read. The tests
# without a plan restore what they change.

our $LONG_SUBJECT = 'docs: this is an excessively long commit subject line that surely exceeds the maximum allowed seventy-two characters';
our $PLAN         = 'P-61';
our ( $TARGET, $SECOND ) = ( 'src/k11.py', 'src/k12.py' );

# Usage     : my $r = in_repo($self, sub { ... })
# Purpose   : Runs the code in the test's copy of the prepared repository, its log watched.
# Returns   : What the code returns.
sub in_repo
{
    my ( $self, $code ) = @_;
    my $repo = $self->prepared_repo();
    $self->enable_log($repo) if !@{ $self->{logs} // [] };
    return $self->in_dir( $repo, $code );
}

# Usage     : my $verdict = commits_in($self, $worktree, $message)
# Purpose   : Commits what is staged in a worktree.
# Returns   : 'COMMITTED' or 'BLOCKED'.
sub commits_in
{
    my ( $self, $wt, $message ) = @_;
    return $self->run_cmd( 'git', '-C', $wt, 'commit', '-m', $message )->{exit} == 0 ? 'COMMITTED' : 'BLOCKED';
}

# Usage     : stage_line($self, $worktree, $file, $line)
# Purpose   : Appends a line to a worktree's file and stages it.
# Returns   : 1
sub stage_line
{
    my ( $self, $wt, $file, $line ) = @_;
    AAPP::Tests::write_text( "$wt/$file", AAPP::Tests::read_text("$wt/$file") . "$line\n" );
    $self->ok_cmd( 'git', '-C', $wt, 'add', $file );
    return 1;
}

# Usage     : check_links($self, $step)
# Purpose   : .plans and .agents each link .githooks to ../.githooks and ignore it once.
# Returns   : 1
sub check_links
{
    my ( $self, $step ) = @_;
    foreach my $wt (qw(.plans .agents)) {
        $self->eq_or_die( readlink("$wt/.githooks") // '', '../.githooks', "$step: $wt/.githooks links to ../.githooks" );
        my $count = grep { $_ eq '.githooks' } split( /\n/, AAPP::Tests::read_text("$wt/.gitignore") );
        $self->eq_or_die( $count, 1, "$step: $wt/.gitignore names .githooks once" );
    }
    return 1;
}

# Usage     : verb_ok($self, 'start', 'P-61')
# Purpose   : Runs a verb that must succeed.
# Returns   : The call result; dies naming the verb and its output when it fails.
sub verb_ok
{
    my ( $self, @args ) = @_;
    my $r = $self->verb_call(@args);
    $self->true_or_die( $r->{exit} == 0, "aapp @args exits 0", "exit $r->{exit}: $r->{out}$r->{err}" );
    return $r;
}

# Usage     : my $pw = plan_info($self)
# Purpose   : In the repository (the cwd): where P-61 and its worktree are.
# Returns   : Hash ref: root, primary (branch), id, file (the plan), wt (the plan worktree), branch.
sub plan_info
{
    my ($self) = @_;
    my $root    = Cwd::getcwd();
    my $primary = $self->ok_cmd( 'git', 'rev-parse', '--abbrev-ref', 'HEAD' )->{out} =~ s/\s+\z//r;
    my ($file) = ( glob('.plans/current/P61-*.md'), glob('.plans/done/P61-*.md') );
    die "no seeded plan $PLAN\n" if !defined $file;
    my $branch = 'plan/' . ( $file =~ s{^.*/|\.md$}{}gr );
    return { root => $root, primary => $primary, id => $PLAN, file => "$root/$file", wt => "$root/.workspace/P61", branch => $branch };
}

# Usage     : my %facts = record_facts($self, $pw)
# Purpose   : What the record checks read after a step: the recorded SHAs, the worktree's HEAD and
#             whether every recorded SHA is reachable from it.
# Returns   : The facts (record, head, reachable).
sub record_facts
{
    my ( $self, $pw ) = @_;
    return ( record => join( ' ', commits_list($pw) ), head => head_short( $self, $pw->{wt} ), reachable => all_reachable( $self, $pw ) ? 1 : 0 );
}

# Usage     : my $r = in_plan($self, sub { my ($pw) = @_; ... })
# Purpose   : An action's step in P-61's worktree.
# Returns   : What the code returns.
sub in_plan
{
    my ( $self, $code ) = @_;
    my $pw = plan_info($self);
    return $self->in_dir( $pw->{wt}, sub { $code->($pw) } );
}

# A570: P-61 started in its own worktree, worktrees and microcommits on.
AAPP::Tests::register_action(
    'A570',
    epoch => 'E0',
    code  => sub {
        my ($self) = @_;
        $self->ok_cmd( 'git', 'config', 'aapp.planWorktrees', 'on' );
        $self->ok_cmd( 'git', 'config', 'aapp.commitMode',    'microcommits' );
        return verb_ok( $self, 'start', $PLAN );
    }
);

# A571: a file outside the plan, staged in its worktree: the commit is refused; then unstaged and removed.
AAPP::Tests::register_action(
    'A571',
    epoch   => 'E0',
    depends => ['A570'],
    code    => sub {
        my ($self) = @_;
        my $wt = plan_info($self)->{wt};
        AAPP::Tests::write_text( "$wt/src/other.py", "o = 1\n" );
        $self->ok_cmd( 'git', '-C', $wt, 'add', 'src/other.py' );
        my $r = $self->run_cmd( 'git', '-C', $wt, 'commit', '-qm', 'outside the plan' );
        $self->ok_cmd( 'git', '-C', $wt, 'reset', '-q', 'HEAD', 'src/other.py' );
        unlink("$wt/src/other.py") or die "cannot remove src/other.py: $!\n";
        return $r;
    }
);

# A572-A576: the commit record through a commit, a rebase, a squash, a commit dropped as upstream and an amend.
AAPP::Tests::register_action(
    'A572',
    epoch   => 'E0',
    depends => ['A570'],
    code    => sub {
        my ($self) = @_;
        return in_plan(
            $self,
            sub {
                my ($pw) = @_;
                my $r = commit_in( $self, $TARGET, "w = 1\n", 'feat: wt one' );
                my $entry = '`' . head_short( $self, '.' ) . '`';
                return { %{$r}, facts => { recorded => index( AAPP::Tests::read_text( $pw->{file} ), $entry ) >= 0 ? 1 : 0 } };
            }
        );
    }
);
AAPP::Tests::register_action(
    'A573',
    epoch   => 'E0',
    depends => ['A572'],
    code    => sub {
        my ($self) = @_;
        return in_plan(
            $self,
            sub {
                my ($pw) = @_;
                on_develop( $self, $pw, 'dev2.py', 'd = 2', 'develop moves' );
                my $r = $self->ok_cmd( 'git', 'rebase', '-q', 'develop' );
                return { %{$r}, facts => { record_facts( $self, $pw ) } };
            }
        );
    }
);
AAPP::Tests::register_action(
    'A574',
    epoch   => 'E0',
    depends => ['A573'],
    code    => sub {
        my ($self) = @_;
        return in_plan(
            $self,
            sub {
                my ($pw) = @_;
                commit_in( $self, $TARGET, "w = 2\n", 'feat: wt two' );
                local $ENV{GIT_SEQUENCE_EDITOR} = "sed -i '2s/^pick/squash/'";
                local $ENV{GIT_EDITOR}          = 'true';
                my $r = $self->ok_cmd( 'git', 'rebase', '-q', '-i', 'develop' );
                return { %{$r}, facts => { record_facts( $self, $pw ) } };
            }
        );
    }
);
AAPP::Tests::register_action(
    'A575',
    epoch   => 'E0',
    depends => ['A574'],
    code    => sub {
        my ($self) = @_;
        return in_plan(
            $self,
            sub {
                my ($pw) = @_;
                commit_in( $self, $SECOND, "e = 1\n", 'feat: wt extra' );
                my $extra = $self->ok_cmd( 'git', 'rev-parse', 'HEAD' )->{out} =~ s/\s+\z//r;
                $self->ok_cmd( 'git', '-C', $pw->{root}, 'checkout', '-q', 'develop' );
                $self->ok_cmd( 'git', '-C', $pw->{root}, 'cherry-pick', $extra );
                $self->ok_cmd( 'git', '-C', $pw->{root}, 'checkout', '-q', $pw->{primary} );
                my $r = $self->ok_cmd( 'git', 'rebase', 'develop' );
                return { %{$r}, facts => { record_facts( $self, $pw ), dropped => substr( $extra, 0, 7 ) } };
            }
        );
    }
);
AAPP::Tests::register_action(
    'A576',
    epoch   => 'E0',
    depends => ['A575'],
    code    => sub {
        my ($self) = @_;
        return in_plan(
            $self,
            sub {
                my ($pw) = @_;
                my $r = commit_in( $self, $TARGET, "w = 4\n", 'amend' );
                return { %{$r}, facts => { record_facts( $self, $pw ) } };
            }
        );
    }
);

# A578: a commit on a side branch, adopted into the record, stays there through a rebase of the plan
# worktree: it was never in the rebased history.
AAPP::Tests::register_action(
    'A578',
    epoch   => 'E0',
    depends => ['A576'],
    code    => sub {
        my ($self) = @_;
        my $pw   = plan_info($self);
        my $root = $pw->{root};
        $self->ok_cmd( 'git', '-C', $root, 'checkout', '-q', '-b', 'side/adopted', 'develop' );
        AAPP::Tests::write_text( "$root/$SECOND", "side = 1\n" );
        $self->ok_cmd( 'git', '-C', $root, 'add', $SECOND );
        $self->ok_cmd( 'git', '-C', $root, 'commit', '-qm', 'side commit', '--no-verify' );
        my $side = head_short( $self, $root );
        $self->ok_cmd( 'git', '-C', $root, 'checkout', '-q', $pw->{primary} );
        return in_plan(
            $self,
            sub {
                my ($pw) = @_;
                verb_ok( $self, 'commit', 'adopt', $side );
                on_develop( $self, $pw, 'dev4.py', 'd = 4', 'develop moves again' );
                my $r = $self->ok_cmd( 'git', 'rebase', '-q', 'develop' );
                return { %{$r}, facts => { record => join( ' ', commits_list($pw) ), adopted => $side } };
            }
        );
    }
);

# A577: develop edits the plan's target; a merge of develop into the plan worktree, and the commit concluding
# it, are refused; the merge is aborted.
AAPP::Tests::register_action(
    'A577',
    epoch   => 'E0',
    depends => ['A578'],
    code    => sub {
        my ($self) = @_;
        my $pw = plan_info($self);
        my ( $root, $wt ) = @{$pw}{qw(root wt)};
        $self->ok_cmd( 'git', '-C', $root, 'checkout', '-q', 'develop' );
        AAPP::Tests::write_text( "$root/$TARGET", "w = 99\n" );
        AAPP::Tests::write_text( "$root/dev3.py", "d = 3\n" );
        $self->ok_cmd( 'git', '-C', $root, 'add', $TARGET, 'dev3.py' );
        $self->ok_cmd( 'git', '-C', $root, 'commit', '-qm', 'develop edits the target', '--no-verify' );
        $self->ok_cmd( 'git', '-C', $root, 'checkout', '-q', $pw->{primary} );
        my $merge = $self->run_cmd( 'git', '-C', $wt, 'merge', 'develop' );
        AAPP::Tests::write_text( "$wt/$TARGET", "w = 4\n" );
        $self->ok_cmd( 'git', '-C', $wt, 'add', $TARGET );
        my $commit = $self->run_cmd( 'git', '-C', $wt, 'commit', '-q', '--no-edit' );
        if ( $self->run_cmd( 'git', '-C', $wt, 'rev-parse', '-q', '--verify', 'MERGE_HEAD' )->{exit} == 0 ) {
            $self->ok_cmd( 'git', '-C', $wt, 'merge', '--abort' );
        } else {
            $self->ok_cmd( 'git', '-C', $wt, 'reset', '-q', 'HEAD', $TARGET );
            $self->ok_cmd( 'git', '-C', $wt, 'checkout', '--', $TARGET );
        }
        return { results => { merge => $merge, commit => $commit } };
    }
);

# A579: aapp plan rebase onto develop, which edited the target (A577): each conflict is resolved and staged
# and the command run again until it finishes, at most as often as the plan has commits.
AAPP::Tests::register_action(
    'A579',
    epoch   => 'E0',
    depends => ['A577'],
    code    => sub {
        my ($self) = @_;
        return in_plan(
            $self,
            sub {
                my ($pw) = @_;
                commit_in( $self, $SECOND, "e = 2\n", 'feat: wt after the conflict' );
                my @old  = split( /\n/, $self->ok_cmd( 'git', 'log', '--format=%h', 'develop..HEAD' )->{out} );
                my $runs = 1;
                my $r    = $self->verb_call( 'plan', 'rebase', $PLAN );
                while ( $r->{exit} != 0 && $runs <= @old ) {
                    AAPP::Tests::write_text( $TARGET, "w = 100$runs\n" );
                    $self->ok_cmd( 'git', 'add', $TARGET );
                    $r = $self->verb_call( 'plan', 'rebase', $PLAN );
                    $runs++;
                }
                my @new    = split( /\n/, $self->ok_cmd( 'git', 'log', '--format=%h', 'develop..HEAD' )->{out} );
                my %record = map { $_ => 1 } commits_list($pw);
                my %facts  = (
                    runs    => $runs,
                    on_dev  => $self->run_cmd( 'git', 'merge-base', '--is-ancestor', 'develop', 'HEAD' )->{exit} == 0 ? 1 : 0,
                    missing => join( ' ', grep { !$record{$_} } @new ),
                    stale   => join( ' ', grep { $record{$_} } @old ),
                );
                return { %{$r}, facts => \%facts };
            }
        );
    }
);

# Usage     : my @shas = commits_list($pw)
# Purpose   : The short SHAs the plan's Commits line records, in order.
# Returns   : List of SHAs.
sub commits_list
{
    my ($pw) = @_;
    return map { $_->{quoted} ? $_->{sha} : () } AAPP::Doc::Head::commits_parse( AAPP::Tests::plan_value( $pw->{file}, 'Commits' ) // '' );
}

# Usage     : all_reachable($self, $pw)
# Purpose   : Every recorded SHA is an ancestor of the plan worktree's HEAD.
# Returns   : 1 or ''.
sub all_reachable
{
    my ( $self, $pw ) = @_;
    foreach my $sha ( commits_list($pw) ) {
        return '' if $self->run_cmd( 'git', '-C', $pw->{wt}, 'merge-base', '--is-ancestor', $sha, 'HEAD' )->{exit} != 0;
    }
    return 1;
}

# Usage     : my $short = head_short($self, $dir)
# Purpose   : The short SHA of HEAD in a checkout.
# Returns   : The SHA.
sub head_short { my ( $self, $dir ) = @_; return $self->ok_cmd( 'git', '-C', $dir, 'rev-parse', '--short', 'HEAD' )->{out} =~ s/\s+\z//r; }

# Usage     : on_develop($self, $pw, $file, $content, $message)
# Purpose   : Commits a file on develop from the primary checkout, without touching the plan worktree.
# Returns   : 1
sub on_develop
{
    my ( $self, $pw, $file, $content, $message ) = @_;
    my $root = $pw->{root};
    $self->ok_cmd( 'git', '-C', $root, 'checkout', '-q', 'develop' );
    AAPP::Tests::write_text( "$root/$file", "$content\n" );
    $self->ok_cmd( 'git', '-C', $root, 'add', $file );
    $self->ok_cmd( 'git', '-C', $root, 'commit', '-qm', $message, '--no-verify' );
    $self->ok_cmd( 'git', '-C', $root, 'checkout', '-q', $pw->{primary} );
    return 1;
}

# Usage     : commit_in($self, $file, $text, $message)
# Purpose   : In a checkout (the cwd): writes a file and commits it with aapp commit.
# Returns   : The call result.
sub commit_in
{
    my ( $self, $file, $text, $message ) = @_;
    AAPP::Tests::write_text( $file, $text );
    $self->ok_cmd( 'git', 'add', $file );
    my $r = verb_ok( $self, 'commit', $message );
    $self->event_or_die( $r, 'commits', 'plans', status => 'ok' );
    return $r;
}

# Usage     : guard($self, $dir, $path, $want, $reason)
# Purpose   : Runs the write guard from $dir on writing $path: it must allow or refuse, and log that decision
#             (with the reason when given; an empty reason: a path the guard passes without a check).
# Returns   : 1
sub guard
{
    my ( $self, $dir, $path, $want, $reason ) = @_;
    my $r = $self->in_dir( $dir, sub { $self->run_cmd( '.githooks/blast-radius-guard', $path ) } );
    my $got = $r->{exit} == 0 ? 'allow' : 'deny';
    $self->true_or_die( $got eq $want, "the guard, from $dir, on $path: $want", "$got: $r->{out}$r->{err}" );
    return 1 if defined $reason && $reason eq '';
    $self->event_or_die( $r, 'guard', 'check', decision => $want, ( defined $reason ? ( reason => $reason ) : () ) );
    return 1;
}

sub test_init_links_hooks_into_worktrees
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            check_links( $self, 'init' );
            verb_ok( $self, 'init' );
            check_links( $self, 're-init' );
        }
    );
    return 1;
}

sub test_plans_worktree_runs_commit_hooks
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            stage_line( $self, '.plans', 'pickup.md', 'test idea' );
            $self->eq_or_die( commits_in( $self, '.plans', "docs: add test idea\n\nCo-authored-by: Claude <noreply\@anthropic.com>" ), 'BLOCKED', 'a Claude co-author' );
            $self->eq_or_die( commits_in( $self, '.plans', "docs: add test idea\n\nCo-authored-by: Antigravity <antigravity\@google.com>" ),
                'BLOCKED', 'an Antigravity co-author' );
            $self->eq_or_die( commits_in( $self, '.plans', $LONG_SUBJECT ),                   'BLOCKED',   'a subject over 72 characters' );
            $self->eq_or_die( commits_in( $self, '.plans', 'docs: add test idea in pickup' ), 'COMMITTED', 'a clean commit' );
        }
    );
    return 1;
}

sub test_agents_worktree_runs_commit_hooks
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            stage_line( $self, '.agents', 'PROJECT.MD', '# Note' );
            $self->eq_or_die( commits_in( $self, '.agents', "chore: update project context\n\nCo-authored-by: Claude <noreply\@anthropic.com>" ),
                'BLOCKED', 'a Claude co-author' );
            $self->eq_or_die( commits_in( $self, '.agents', 'chore: update project context cleanly' ), 'COMMITTED', 'a clean commit' );
        }
    );
    return 1;
}

sub test_attribution_modes_in_worktrees
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            $self->ok_cmd( 'git', 'config', 'aapp.aiAttribution', 'strict' );
            stage_line( $self, '.plans', 'pickup.md', 'note2' );
            $self->eq_or_die( commits_in( $self, '.plans', 'docs: missing AI trailer in strict mode' ), 'BLOCKED', 'strict without trailers' );
            $self->eq_or_die(
                commits_in( $self, '.plans', "docs: update test idea with valid trailers\n\nAI-Agent: Claude\nAI-Vendor: Anthropic\nAI-Model: claude-3-5-sonnet" ),
                'COMMITTED', 'strict with trailers' );
            $self->ok_cmd( 'git', 'config', 'aapp.aiAttribution', 'lax' );
            stage_line( $self, '.plans', 'pickup.md', 'note3' );
            $self->eq_or_die( commits_in( $self, '.plans', 'docs: human commit without trailers in lax mode' ), 'COMMITTED', 'lax takes a human commit' );
        }
    );
    return 1;
}

sub test_plan_worktree_guard
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $r  = $self->action('A570');
            my $pw = plan_info($self);
            my ( $root, $wt ) = @{$pw}{qw(root wt)};
            $self->event_or_die( $r, 'start', 'start', id => $PLAN, worktree => '.workspace/P61', branch => $pw->{branch} );
            guard( $self, $wt,   $TARGET,                  'allow', 'target' );
            guard( $self, $wt,   'src/other.py',           'deny',  'out_of_bounds' );
            guard( $self, $wt,   "$root/.plans/pickup.md", 'allow', '' );
            guard( $self, $root, "$wt/$TARGET",            'allow', 'target' );
            guard( $self, $root, "$wt/src/other.py",       'deny',  'out_of_bounds' );
        }
    );
    return 1;
}

sub test_plan_worktree_pre_commit_refuses_outside_files
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $r = $self->action('A571');
            $self->true_or_die( $r->{exit} != 0, 'the commit is refused', "$r->{out}$r->{err}" );
            $self->event_or_die( $r, 'guard', 'check', decision => 'deny', path => 'src/other.py', active_plan => $PLAN );
        }
    );
    return 1;
}

sub test_plan_worktree_commit_record_follows_rewrites
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            $self->eq_or_die( $self->action('A572')->{facts}{recorded}, 1, 'aapp commit recorded the commit' );

            my $f = $self->action('A573')->{facts};
            $self->eq_or_die( $f->{record},    $f->{head}, 'after a rebase the record holds the new SHA' );
            $self->eq_or_die( $f->{reachable}, 1,          'after a rebase every recorded SHA is reachable' );

            $f = $self->action('A574')->{facts};
            $self->eq_or_die( $f->{record}, $f->{head}, 'after a squash the record holds the squashed SHA' );

            $f = $self->action('A575')->{facts};
            my @record = split( / /, $f->{record} );
            $self->true_or_die( !grep( { index( $_, $f->{dropped} ) == 0 } @record ), 'a commit dropped as upstream leaves the record', $f->{record} );
            $self->true_or_die( @record && $f->{reachable}, 'the rest of the record is reachable', $f->{record} );

            $f = $self->action('A576')->{facts};
            $self->eq_or_die( scalar( grep { $_ eq $f->{head} } split( / /, $f->{record} ) ), 1, 'the amended SHA is recorded once' );
            $self->eq_or_die( $f->{reachable}, 1, 'after an amend every recorded SHA is reachable', $f->{record} );

            $f = $self->action('A578')->{facts};
            $self->true_or_die( ( grep { $_ eq $f->{adopted} } split( / /, $f->{record} ) ), 'a commit adopted from another branch stays through a rebase', $f->{record} );

            my $r = $self->action('A579');
            $f = $r->{facts};
            $self->eq_or_die( $r->{exit}, 0, 'the continued rebase finishes: ' . $r->{out} . $r->{err} );
            $self->true_or_die( $f->{runs} > 1 && $f->{on_dev}, 'after a conflict, on develop', "runs $f->{runs}" );
            $self->eq_or_die( $f->{missing}, '', 'after a continued rebase the record holds every new SHA' );
            $self->eq_or_die( $f->{stale},   '', 'and none of the replaced ones' );
        }
    );
    return 1;
}

sub test_plan_worktree_refuses_merge
{
    my ($self) = @_;
    in_repo(
        $self,
        sub {
            my $r = $self->action('A577')->{results};
            $self->true_or_die( $r->{merge}{exit} != 0,  'the merge is refused',             "$r->{merge}{out}$r->{merge}{err}" );
            $self->true_or_die( $r->{commit}{exit} != 0, 'so is the commit concluding it', "$r->{commit}{out}$r->{commit}{err}" );
        }
    );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
