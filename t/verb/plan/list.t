package AAPP::T::Verb::Plan::List;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::JSON  ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/verbs/plan.md. Run alone: perl -Ilib t/verb/plan/list.t
# Checks only: each reads the snapshot of A002 (t/actions/E0.pm; inventory .plans/pickup/salvage/plan-status.md).

our %NEEDS = map { ( $_ => ['A002'] ) } qw(test_lanes_by_status test_lanes_from_the_registry test_lanes_in_queue_order test_list_json
    test_list_queue test_list_queue_json);

# Usage     : my $r = run($self, 'overview')
# Purpose   : One `plan` call of A002; 'all' holds stdout and stderr.
# Returns   : { exit, out, err, all }.
sub run
{
    my ( $self, $name ) = @_;
    my $r = $self->action('A002')->{results}{$name} // die AAPP::Tests::where() . ": A002 has no call '$name'\n";
    return { %{$r}, all => ( $r->{out} // '' ) . ( $r->{err} // '' ) };
}

# Usage     : my $id = id($self, 'incubating')
# Purpose   : The id A002 drafted under that name.
# Returns   : 'P-<n>'.
sub id { my ( $self, $name ) = @_; return $self->action('A002')->{facts}{$name}; }

# Usage     : my $doc = json($self, 'overview_json')
# Purpose   : An A002 call's JSON document.
# Returns   : The decoded hash.
sub json
{
    my ( $self, $name ) = @_;
    my ( undef, $doc, $why ) = AAPP::JSON::decode( run( $self, $name )->{out} );
    return $doc // die AAPP::Tests::where() . ": $name is no JSON document: " . ( $why // '' ) . "\n";
}

# Usage     : my $text = lane($all, 'Frozen')
# Purpose   : One lane of the text view: its heading line and its plan lines.
# Returns   : The lane's text; '' when there is no such lane.
sub lane
{
    my ( $all, $word ) = @_;
    return $all =~ /^(\S+ [^\n]*\Q$word\E[^\n]* : \d+\n(?:   • [^\n]*\n)*)/m ? $1 : '';
}

sub test_lanes_by_status
{
    my ($self) = @_;
    my $r = run( $self, 'overview' );
    $self->eq_or_die( $r->{exit}, 0, 'exit', $r->{all} );
    $self->match_or_die( lane( $r->{all}, 'Greenlight Zone' ), qr/ : 1\n/, 'one frozen', $r->{all} );
    $self->match_or_die( lane( $r->{all}, 'Active Implementation' ), qr/ : 1\n/, 'one in development' );
    $self->match_or_die( lane( $r->{all}, 'The Incubator' ), qr/ : 4\n/, 'four incubating: the plan, the group, its member, the deviating plan' );
    return 1;
}

sub test_lanes_from_the_registry
{
    my ($self) = @_;
    my $all   = run( $self, 'overview' )->{all};
    my $stuck = id( $self, 'stuck' );
    my $wait  = id( $self, 'waiting' );
    $self->match_or_die( lane( $all, 'Halted on an Issue' ), qr/• \Q$stuck\E \([^)]*\) — blocked on #101/, 'the blocked plan in its lane, with its issue', $all );
    $self->match_or_die( lane( $all, 'Awaiting External Review' ), qr/• \Q$wait\E /, 'the declared status in its own lane' );
    my @order = map { index( $all, $_ ) } ( 'The Incubator', 'Greenlight Zone', 'Active Implementation', 'Awaiting External Review', 'Halted on an Issue' );
    $self->eq_or_die( join( ',', sort { $a <=> $b } @order ), join( ',', @order ), 'lanes in rank order, the declared one by its rank' );
    $self->true_or_die( index( $all, 'Unrecognized' ) < 0, 'no Unrecognized lane' );
    return 1;
}

sub test_lanes_in_queue_order
{
    my ($self) = @_;
    my $lane = lane( run( $self, 'overview' )->{all}, 'The Incubator' );
    my ( $dev, $inc, $grp ) = map { id( $self, $_ ) } qw(deviating incubating group);
    my @ids = $lane =~ /• (P-\d+) /g;
    $self->eq_or_die( join( ',', @ids[ 0, 1 ] ), "$dev,$inc", 'the queued plans first, in queue order', $lane );
    $self->match_or_die( $lane, qr/• \Q$dev\E \([^)]*\)  🟣 Under Review — Normal, queued \d{4}-\d\d-\d\d/, 'level and date; the status where the lane holds several' );
    my @rest = @ids[ 2 .. $#ids ];
    $self->eq_or_die( join( ',', @rest ), join( ',', sort { ( $a =~ s/\D//gr ) <=> ( $b =~ s/\D//gr ) } @rest ), 'the rest by id' );
    $self->true_or_die( ( grep { $_ eq $grp } @rest ) ? 1 : 0, 'an unqueued plan among the rest' );
    return 1;
}

sub test_list_json
{
    my ($self) = @_;
    my $doc   = json( $self, 'overview_json' );
    my @lanes = @{ $doc->{lanes} };
    $self->eq_or_die( $lanes[0]{heading}, 'Human Thought & Refinement (The Incubator)', 'a plain heading' );
    $self->eq_or_die( join( ',', @{ $lanes[0]{statuses} } ), 'under-review,refining', 'the lane statuses as slugs' );
    my ($first) = @{ $lanes[0]{plans} };
    $self->eq_or_die( join( ',', AAPP::JSON::key_order($first) ), 'id,file,status,status_label,queue,blocked_on,worktree,type,group,branch,base_branch,landing_branch', 'a plan keys in order' );
    $self->true_or_die( exists $first->{worktree} && !defined $first->{worktree}, 'worktree null without one' );
    $self->match_or_die( $first->{file}, qr{^\.plans/current/P\d+-}, 'file is repo-relative' );
    $self->eq_or_die( "$first->{status} $first->{status_label} $first->{queue}{level}", 'under-review Under Review normal', 'status and queue' );
    my ($blocked) = map { @{ $_->{plans} } } grep { $_->{heading} =~ /Blocked/ } @lanes;
    $self->eq_or_die( join( ',', @{ $blocked->{blocked_on} } ), '#101', 'blocked_on' );
    $self->eq_or_die( ref( $doc->{unrecognized} ), 'ARRAY', 'unrecognized a list' );
    $self->true_or_die( exists $doc->{active} && !exists $doc->{in_development}, 'active; the old fixed keys gone' );
    return 1;
}

sub test_list_json_types_and_branches
{
    my ($self) = @_;
    $self->init_project();
    my %id;
    foreach my $draft ( [ 'g1', 'group', 'draft', 'feature-group' ], [ 'm1', 'draft', 'started-member' ], [ 'g2', 'group', 'draft', 'parent-group' ],
        [ 'm2', 'draft', 'parent-member' ], [ 'p', 'draft', 'lone-plan' ] )
    {
        my ( $key, @call ) = @{$draft};
        $id{$key} = 'P-' . ( $self->ok_cmd( 'git', 'config', 'aapp.planId' )->{out} =~ s/\s+$//r );
        $self->ok_cmd( 'aapp', @call );
    }
    $self->ok_cmd( 'aapp', 'group', 'add', $id{g1}, $id{m1}, 'last', 'a started member' );
    $self->ok_cmd( 'aapp', 'group', 'add', $id{g2}, $id{m2}, 'last', 'a member landing on the parent' );
    my $file = sub { my ($n) = $_[0] =~ /(\d+)/; return ( glob(".plans/current/P$n-*.md") )[0]; };
    AAPP::Tests::plan_set( $file->( $id{g1} ), Base => '`abc12345` (develop)', 'Feature Branch' => 'feature/feature-group' );
    AAPP::Tests::plan_set( $file->( $id{m1} ), Base => '`abc12345` (feature/feature-group)', Worktree => ".workspace/P1 (plan/started-member)" );
    AAPP::Tests::plan_set( $file->( $id{g2} ), Base => '`abc12345` (develop)', Landing => 'parent' );
    my $r = $self->verb_call( 'plan', 'list', 'json' );
    my ( undef, $doc ) = AAPP::JSON::decode( $r->{out} );
    $self->true_or_die( ref($doc) eq 'HASH', 'one JSON document', $r->{all} // $r->{out} );
    my %by = map { ( $_->{id} => $_ ) } map { @{ $_->{plans} } } @{ $doc->{lanes} };
    my $row = sub { my $p = $by{ $_[0] } // {}; return join( ',', map { $_ // 'null' } @{$p}{qw(type group branch base_branch landing_branch)} ); };
    $self->eq_or_die( $row->( $id{g1} ), 'group,null,feature/feature-group,develop,develop', 'a started group: its feature branch, landing on its parent' );
    $self->eq_or_die( $row->( $id{m1} ), "member,$id{g1},plan/started-member,feature/feature-group,feature/feature-group", 'a started member: its branch, landing on the feature branch' );
    $self->eq_or_die( $row->( $id{m2} ), "member,$id{g2},null,null,develop", 'a member of a parent-landing group lands on the parent, before its start' );
    $self->eq_or_die( $row->( $id{p} ), 'plan,null,null,null,null', 'a plan before start: no branch' );
    return 1;
}

sub test_list_queue
{
    my ($self) = @_;
    my $all = run( $self, 'queue' )->{all};
    my ( $frz, $dev, $inc ) = map { id( $self, $_ ) } qw(frozen deviating incubating);
    $self->match_or_die( $all, qr/🔺 Top\n   • \Q$frz\E .*🔷 Frozen   queued \d{4}-\d\d-\d\d\nNormal\n   • \Q$dev\E .*\n   • \Q$inc\E .*\nLow\n   \(none\)/, 'levels in order, lines in queue order, (none) for an empty level', $all );
    return 1;
}

sub test_list_queue_json
{
    my ($self) = @_;
    my $doc = json( $self, 'queue_json' );
    $self->eq_or_die( join( ',', map { $_->{level} } @{ $doc->{levels} } ), 'top,normal,low', 'the levels' );
    my $p = $doc->{levels}[0]{plans}[0];
    $self->eq_or_die( join( ',', AAPP::JSON::key_order($p) ), 'id,title,file,status,status_label,queued', 'a plan keys' );
    $self->eq_or_die( "$p->{id} $p->{status}", id( $self, 'frozen' ) . ' frozen', 'the top plan' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
