package AAPP::T::Core::Miniplan;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd             ();
use AAPP::Doc::Head ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/core/miniplan.md. Run alone: prove -l t/core/miniplan.t
# Each test starts from its own copy of an initialized project.

# Usage     : fixture($self)
# Purpose   : An initialized project.
# Returns   : 1
sub fixture { my ($self) = @_; return $self->init_project(); }

# Usage     : my @ret = call($self, 'mini', 'issue', '221')
# Purpose   : An AAPP::MiniPlan function, run in a fork of the test in the project (the cwd).
# Returns   : The function's return list.
sub call
{
    my ( $self, $function, @args ) = @_;
    return @{ $self->perl_call( {}, 'AAPP::MiniPlan', $function, @args )->{ret} };
}

# Usage     : my $plans = plans_dir($self)
# Purpose   : The project's .plans checkout.
# Returns   : The absolute path.
sub plans_dir
{
    my ($self) = @_;
    return $self->perl_call( {}, 'AAPP::State', 'plans_root' )->{ret}[0];
}

# Usage     : my $m = open_mini($self, 'issue', '221')
# Purpose   : Opens a mini plan as its lane would: its worktree cut from the current branch, its file
#             (with its Worktree field) written and committed in .plans.
# Returns   : The mini plan's names (as mini).
sub open_mini
{
    my ( $self, $kind, $key ) = @_;
    my ($m)   = call( $self, 'mini', $kind, $key );
    my $from  = $self->ok_cmd( 'git', 'rev-parse', '--abbrev-ref', 'HEAD' )->{out} =~ s/\s+\z//r;
    my ( undef, $wt ) = call( $self, 'worktree', $m, $from, 'Test' );
    $self->true_or_die( defined $wt && -d $wt, "$m->{wt_rel} is cut", "worktree() gave " . ( $wt // 'undef' ) );
    my $plans = plans_dir($self);
    my @head  = ( title_of($m), 'Plan ID' => $m->{label}, Worktree => "$m->{wt_rel} ($m->{branch})" );
    my ($rc)  = call( $self, 'write_file', "$plans/$m->{file_rel}", \@head, 'A test mini plan.', 'src/x.txt' );
    $self->eq_or_die( $rc, 1, "$m->{file_rel} is written" );
    $self->ok_cmd( 'git', '-C', $plans, 'add', $m->{file_rel} );
    $self->ok_cmd( 'git', '-C', $plans, '-c', 'core.hooksPath=/dev/null', 'commit', '-qm', "test: open $m->{name}" );
    return $m;
}

# Usage     : my $title = title_of($m)
# Purpose   : A test title naming the mini plan's type ('🩹 Issue Fix #221', '🧩 Amendment R3 (P-7): test').
# Returns   : The title, without '# '.
sub title_of
{
    my ($m) = @_;
    return $m->{type} eq 'issue' ? "🩹 Issue Fix $m->{label}" : "🧩 Amendment $m->{label}: test";
}

# Usage     : my $has = branch_exists($self, 'fix/221')
# Purpose   : Whether a local branch exists in the project.
# Returns   : 1 or 0.
sub branch_exists
{
    my ( $self, $branch ) = @_;
    return $self->run_cmd( 'git', 'show-ref', '--verify', '--quiet', "refs/heads/$branch" )->{exit} == 0 ? 1 : 0;
}

sub test_names_per_kind
{
    my ($self) = @_;
    my ($i) = call( $self, 'mini', 'issue', '221' );
    $self->eq_or_die( join( '|', @{$i}{qw(file_rel wt_rel branch label binding)} ),
        'current/fix-221.md|.workspace/fix-221|fix/221|#221|#221', 'issue names' );
    my ($a) = call( $self, 'mini', 'amendment', 'P111-R125' );
    $self->eq_or_die( join( '|', @{$a}{qw(file_rel wt_rel branch label binding)} ),
        'current/amend-P111-R125.md|.workspace/amend-P111-R125|amend/P111-R125|R125 (P-111)|amend-P111-R125', 'amendment names' );
    my ($back) = call( $self, 'of_name', 'current/amend-P111-R125.md' );
    $self->eq_or_die( "$back->{type} $back->{key}", 'amendment P111-R125', 'a name maps back to its mini plan' );
    my ($of) = call( $self, 'amendment', 'P-111', 125 );
    $self->eq_or_die( $of->{name}, 'amend-P111-R125', "a ledger's request names its mini plan" );
    my ($none) = call( $self, 'mini', 'review', '1' );
    my ($empty) = call( $self, 'mini', 'issue', '' );
    $self->true_or_die( !defined $none && !defined $empty, 'an unknown kind or an empty key gives none' );
    return 1;
}

sub test_amendment_mini_plan_c_key
{
    my ($self) = @_;
    my ($c) = call( $self, 'amendment', 'P-152', 'C1' );
    $self->eq_or_die( join( '|', @{$c}{qw(name file_rel wt_rel branch label binding what retry)} ),
        'amend-P152-C1|current/amend-P152-C1.md|.workspace/amend-P152-C1|amend/P152-C1|C1 (P-152)|amend-P152-C1|correction|aapp commit request 1 "<msg>"', 'a correction\'s names' );
    my ($back) = call( $self, 'of_name', 'current/amend-P152-C1.md' );
    $self->eq_or_die( "$back->{type} $back->{key} $back->{what}", 'amendment P152-C1 correction', 'of_name reads it back' );
    foreach my $record ( 125, 'R125' ) {
        my ($r) = call( $self, 'amendment', 'P-111', $record );
        $self->eq_or_die( "$r->{name} $r->{what}", 'amend-P111-R125 amendment', "amendment('P-111', '$record') names the request's mini plan" );
    }
    return 1;
}

sub test_matcher_knows_mini_plans_only
{
    my ($self) = @_;
    foreach my $name ( 'fix-221.md', 'fix-PROJ-101.md', 'amend-P111-R125.md', '/x/.plans/current/fix-221.md', 'amend-P111-R125' ) {
        $self->eq_or_die( ( call( $self, 'is_mini', $name ) )[0], 1, "$name is a mini plan" );
    }
    foreach my $name ( 'P150-miniplan-module.md', '000-issues-archive.md', 'fixture.md', 'P112-perl-port-of-the-kit-amendments.md', 'amendments.md', 'fix-' ) {
        $self->eq_or_die( ( call( $self, 'is_mini', $name ) )[0], 0, "$name is no mini plan" );
    }
    return 1;
}

sub test_two_kinds_open_at_once
{
    my ($self) = @_;
    my $i     = open_mini( $self, 'issue',     '221' );
    my $a     = open_mini( $self, 'amendment', 'P111-R125' );
    my $plans = plans_dir($self);
    $self->eq_or_die( join( ' ', call( $self, 'open_keys', $plans, 'issue' ) ),     '221',       'the issue kind lists its key' );
    $self->eq_or_die( join( ' ', call( $self, 'open_keys', $plans, 'amendment' ) ), 'P111-R125', 'the amendment kind lists its key' );
    $self->eq_or_die( join( ' ', call( $self, 'open_keys', $plans ) ), 'P111-R125 221', 'all kinds, in name order' );
    foreach my $m ( $i, $a ) {
        my ($file) = call( $self, 'binding_file', $plans, $m->{binding} );
        $self->eq_or_die( $file // '', "$plans/$m->{file_rel}", "binding $m->{binding} finds its file" );
        $self->eq_or_die( branch_exists( $self, $m->{branch} ), 1, "$m->{branch} exists" );
    }
    return 1;
}

sub test_open_plan_writes_and_binds
{
    my ($self) = @_;
    my ($m)    = call( $self, 'amendment', 'P-7', 3 );
    my $from   = $self->ok_cmd( 'git', 'rev-parse', '--abbrev-ref', 'HEAD' )->{out} =~ s/\s+\z//r;
    my $plans  = plans_dir($self);
    my ( undef, $wt ) = call( $self, 'open_plan', $plans, $m, $from, 'Test', [ title_of($m), 'Plan ID' => $m->{binding} ], 'A test mini plan.', "src/x.txt\tR3" );
    $self->true_or_die( defined $wt && -d $wt, "$m->{wt_rel} is cut", 'open_plan gave ' . ( $wt // 'undef' ) );
    my $file = "$plans/$m->{file_rel}";
    my $base = AAPP::Doc::Head::base_parse( AAPP::Tests::plan_value( $file, 'Base' ) // '' );
    $self->true_or_die( $base && $base->{quoted} && $base->{branch} eq $from, 'its Base names the branch it lands on' );
    $self->eq_or_die( AAPP::Tests::plan_value( $file, 'Worktree' ), "$m->{wt_rel} ($m->{branch})", 'its Worktree is recorded' );
    my @targets = AAPP::Tests::plan_entries( $file, 'target' );
    $self->eq_or_die( join( ' / ', map {"$_->{path} -> $_->{why}"} @targets ), 'src/x.txt -> R3', 'its one Target File' );
    my $buf = $self->ok_cmd( 'git', '-C', $wt, 'rev-parse', '--git-path', 'aapp_active_plan' )->{out} =~ s/\s+\z//r;
    $buf = "$wt/$buf" if $buf !~ m{^/};
    $self->eq_or_die( AAPP::Tests::read_text($buf) =~ s/\s+\z//r, $m->{binding}, 'the worktree is bound to it' );
    return 1;
}

sub test_writer_writes_protocol_line
{
    my ($self) = @_;
    my $plans = plans_dir($self);
    foreach my $case ( [ 'issue', '221', 'miniplan' ], [ 'amendment', 'P7-R3', 'amendment' ] ) {
        my ($m) = call( $self, 'mini', $case->[0], $case->[1] );
        my $file = "$plans/$m->{file_rel}";
        call( $self, 'write_file', $file, [ title_of($m), 'Plan ID' => $m->{label} ], 'A test mini plan.', 'src/x.txt' );
        my @lines = split( /\n/, AAPP::Tests::read_text($file) );
        my ($after) = grep { index( $lines[ $_ - 1 ], '* **' ) == 0 && index( $lines[$_], '* **' ) != 0 } 1 .. $#lines;
        my ($want) = grep { index( $_, '<!-- AAPP-PROTOCOL v' ) == 0 } split( /\n/, AAPP::Tests::read_text("$self->{kit}/templates/documents/$case->[2]-template.md") );
        $self->true_or_die( defined $want, "the $case->[2] template carries a version line" );
        $self->eq_or_die( $lines[ $after // 0 ], $want, "the $case->[0] mini plan carries it after its doc header" );
    }
    return 1;
}

sub test_discard_drops_worktree_branch_and_file
{
    my ($self) = @_;
    my $i     = open_mini( $self, 'issue',     '221' );
    my $a     = open_mini( $self, 'amendment', 'P111-R125' );
    my $plans = plans_dir($self);
    my $root  = Cwd::getcwd();
    my ($rc)  = call( $self, 'discard', $plans, $a, 'test: drop R125' );
    $self->eq_or_die( $rc, 1, 'discard succeeds' );
    $self->true_or_die( !-e "$root/$a->{wt_rel}", "$a->{wt_rel} is gone" );
    $self->eq_or_die( branch_exists( $self, $a->{branch} ), 0, "$a->{branch} is gone" );
    $self->true_or_die( !-e "$plans/$a->{file_rel}", "$a->{file_rel} is gone" );
    $self->eq_or_die( $self->ok_cmd( 'git', '-C', $plans, 'log', '-1', '--format=%s' )->{out} =~ s/\s+\z//r, 'test: drop R125', 'one plans commit' );
    $self->eq_or_die( join( ' ', call( $self, 'open_keys', $plans ) ), '221', 'the issue fix stays open' );
    $self->true_or_die( -d "$root/$i->{wt_rel}", "$i->{wt_rel} stays" );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
