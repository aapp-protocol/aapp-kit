package AAPP::T::Actions::E4;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Tests ();

# Epoch E4: group plans (Pool G: P-9 with members P-11, P-12, P-13; P-14 with P-18; P-16 unstarted, refining,
# with P-17), plan worktrees on, on the action worker's one copy of the prepared repository.
# Inventory: .plans/pickup/salvage/start.md.

# Usage     : my $branch = feature_branch($id)
# Purpose   : A group plan's Feature Branch field.
# Returns   : The value, or ''.
sub feature_branch
{
    my ($id) = @_;
    return AAPP::Tests::plan_value( AAPP::T::Actions::E0::plan_file($id), 'Feature Branch' ) // '';
}

# Usage     : my $c = group_start($self, 'P-9', @tokens)
# Purpose   : Starts a plan and records its file, feature branch and the repository's worktree count.
# Returns   : The start case (AAPP::T::Actions::E3::start_wt) with feature, feature_sha, worktrees.
sub group_start
{
    my ( $self, $id, @tokens ) = @_;
    my $file = AAPP::T::Actions::E0::plan_file($id);
    my $n    = AAPP::T::Actions::E1::num($id);
    my $slug = $file =~ s{.*/P$n-}{}r =~ s/\.md\z//r;
    my $c    = AAPP::T::Actions::E3::start_wt( $self, { id => $id, n => $n, file => $file, slug => $slug, path => ".workspace/P$n", branch => "plan/P$n-$slug" }, @tokens );
    my $fb   = feature_branch($id);
    $c->{feature}     = $fb;
    $c->{feature_sha} = $fb ne '' && $self->run_cmd( 'git', 'rev-parse', '--verify', '-q', $fb )->{exit} == 0 ? AAPP::T::Actions::E1::git_out( $self, 'rev-parse', '--short', $fb ) : '';
    $c->{worktrees}   = scalar( () = AAPP::T::Actions::E1::git_out( $self, 'worktree', 'list', '--porcelain' ) =~ /^worktree /mg );
    return $c;
}

# Group starts: P-9 from develop, P-14 from module/auth, a drafted group from a branch that does not exist.
AAPP::Tests::register_action(
    'A070',
    epoch => 'E4',
    pools => ['G'],
    code  => sub {
        my ($self) = @_;
        return AAPP::T::Actions::E3::in_repo(
            $self,
            sub {
                my %c;
                my $count = scalar( () = AAPP::T::Actions::E1::git_out( $self, 'worktree', 'list', '--porcelain' ) =~ /^worktree /mg );
                my %sha   = map { ( $_ => AAPP::T::Actions::E1::git_out( $self, 'rev-parse', '--short', $_ ) ) } qw(develop module/auth);
                $c{develop} = { %{ group_start( $self, 'P-9' ) }, parent_sha => $sha{develop}, worktrees_before => $count };
                $c{base}    = { %{ group_start( $self, 'P-14', 'base', 'module/auth' ) }, parent_sha => $sha{'module/auth'} };
                my $g3 = AAPP::T::Actions::E0::draft( $self, 'g-three', 'group' );
                AAPP::T::Actions::E0::prep( $self, $g3 );
                AAPP::T::Actions::E0::verb_ok( $self, 'freeze', $g3 );
                $c{missing} = group_start( $self, $g3, 'base', 'no-such-branch' );
                $c{missing}{branch_made} = $self->run_cmd( 'git', 'rev-parse', '--verify', '-q', 'feature/g-three' )->{exit} == 0 ? 1 : 0;
                $c{develop}{amendments_files} = scalar( () = glob('.plans/current/*-amendments.md') );
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# Members: P-11 of the started P-9; P-17 of the unstarted P-16.
AAPP::Tests::register_action(
    'A071',
    epoch   => 'E4',
    depends => ['A070'],
    pools   => ['G'],
    code    => sub {
        my ($self) = @_;
        return AAPP::T::Actions::E3::in_repo(
            $self,
            sub {
                my %c = ( member => group_start( $self, 'P-11' ) );
                $c{member}{group_sha}  = AAPP::T::Actions::E1::git_out( $self, 'rev-parse', '--short', feature_branch('P-9') );
                $c{member}{group_file} = AAPP::T::Actions::E0::plan_file('P-9');
                $c{unstarted} = group_start( $self, 'P-17' );
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                return { results => $r, facts => $f };
            }
        );
    }
);

# Groups do not nest: a group started from P-9's feature branch, and a group plan joining P-9.
AAPP::Tests::register_action(
    'A072',
    epoch   => 'E4',
    depends => ['A070'],
    pools   => ['G'],
    code    => sub {
        my ($self) = @_;
        return AAPP::T::Actions::E3::in_repo(
            $self,
            sub {
                my $g4 = AAPP::T::Actions::E0::draft( $self, 'g-four', 'group' );
                AAPP::T::Actions::E0::prep( $self, $g4 );
                AAPP::T::Actions::E0::verb_ok( $self, 'freeze', $g4 );
                my %c = ( nested => group_start( $self, $g4, 'base', feature_branch('P-9') ) );
                $c{nested}{branch_made} = $self->run_cmd( 'git', 'rev-parse', '--verify', '-q', 'feature/g-four' )->{exit} == 0 ? 1 : 0;
                my $before = AAPP::Tests::plan_text( AAPP::T::Actions::E0::plan_file($g4) );
                my $join   = $self->verb_call( 'group', 'add', 'P-9', $g4, 'last', 'a group as a member' );
                my ( $r, $f ) = AAPP::T::Actions::E1::split_cases(%c);
                $r->{join} = $join;
                $f->{join} = { same => AAPP::Tests::plan_text( AAPP::T::Actions::E0::plan_file($g4) ) eq $before ? 1 : 0, group_text => AAPP::Tests::plan_text( AAPP::T::Actions::E0::plan_file('P-9') ), id => $g4 };
                return { results => $r, facts => $f };
            }
        );
    }
);

1;
