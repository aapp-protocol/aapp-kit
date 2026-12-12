package AAPP::Runner::Group;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK RETURN_FAIL);
use AAPP::HookDispatcher ();
use AAPP::JSON ();
use AAPP::Logger ();
use AAPP::Runner ();
use AAPP::Util ();

# The group words, and those without lifecycle events of their own: the noun fires pre-group and
# post-group around them. draft, start and done keep their own events.
our @WORDS       = qw(info next check spec list add order remove landing draft start done);
our @NOUN_EVENTS = qw(info next check spec list add order remove landing);

# Usage     : AAPP::Runner::Group->run(@args)
# Purpose   : The group noun: reads its first parameter only. A group id first runs 'info'; a word
#             without events of its own runs between the pre-group gate and the post-group observer,
#             logged as log_event('group', <word>); draft, start and done run as they are. A bare noun
#             answers the advisory.
# Returns   : The word's result; a refusal when the gate refuses.
sub run
{
    my ( $class, @args ) = @_;
    if ( @args && !grep { $_ eq $args[0] } @WORDS ) {
        if ( defined AAPP::Util::plan_number( $args[0] ) && $args[0] !~ m{[/.]} ) {
            unshift @args, 'info';
        }
    }
    my $word = $args[0];
    if ( !defined $word || !grep { $_ eq $word } @NOUN_EVENTS ) {
        return AAPP::Runner::delegate( 'AAPP::Runner::Group', 'group word', \@WORDS, @args );
    }
    my @rest = @args[ 1 .. $#args ];
    if ( AAPP::HookDispatcher::dispatch_hook( 'pre-group', payload( $word, \@rest ) ) != 0 ) {
        return AAPP::Runner::refusal("The pre-group hook refused 'group $word'.");
    }
    my $result = AAPP::Runner::delegate( 'AAPP::Runner::Group', 'group word', \@WORDS, @args );
    if ( ref($result) eq 'HASH' && $result->{rc} == RETURN_OK ) {
        my $module = 'AAPP::Runner::Group::' . ucfirst($word);
        my %extra  = map { ( $_ => $result->{data}{$_} // '' ) } $module->can('payload_keys') ? $module->payload_keys() : ();
        AAPP::HookDispatcher::dispatch_hook( 'post-group', payload( $word, \@rest, \%extra ) );
        AAPP::Logger::log_event( 'group', $word, { args => \@rest, %extra } );
    }
    return $result;
}

# Usage     : my $json = payload('add', \@rest, { group => 'P-9' })
# Purpose   : A noun event's payload: the command, the word as event, its arguments, then the word's own
#             fields in the order its payload_keys gives them.
# Returns   : The JSON text.
sub payload
{
    my ( $word, $rest, $extra ) = @_;
    my %data;
    AAPP::JSON::set_key( \%data, 'command', 'group' );
    AAPP::JSON::set_key( \%data, 'event',   $word );
    AAPP::JSON::set_key( \%data, 'args',    [ @{$rest} ] );
    my $module = 'AAPP::Runner::Group::' . ucfirst($word);
    foreach my $key ( $extra && $module->can('payload_keys') ? $module->payload_keys() : () ) {
        AAPP::JSON::set_key( \%data, $key, $extra->{$key} );
    }
    return AAPP::JSON::encode( \%data );
}

# ------------------------------------------------------------------------------
# Shared by the words
# ------------------------------------------------------------------------------

# The group id a word reads: its number, by the one plan-number reader.
our $GROUP_ID = { name => 'gid', count => 'one', check => sub { return defined AAPP::Util::plan_number( $_[0] ) ? 1 : 0 } };

# The status names a member board reads (by name, never by glyph), and those that count as started.
our @STARTED = ( 'In Development', 'Done' );

# Usage     : my ($rc, $file_or_message, $doc) = group_doc('P-9')
# Purpose   : A group plan in current/ (by number, slug or file name) read as AAPP::Doc::Group.
# Returns   : (RETURN_OK, $file, $doc), or (RETURN_FAIL, $message) for an unknown plan or no group plan.
sub group_doc
{
    my ($query) = @_;
    require AAPP::Plan;
    require AAPP::State;
    require AAPP::Doc::Group;
    my ( $file, $message ) = AAPP::Util::call_with_message( sub { return AAPP::Plan::plan_file( $query, 'group' ) } );
    if ( !defined $file ) {
        return ( RETURN_FAIL, $message ne '' ? $message : "No plan '$query' in .plans/current/." );
    }
    if ( !AAPP::State::is_group_plan($file) ) {
        my $name = $file =~ s{.*/}{}r =~ s/\.md\z//r;
        return ( RETURN_FAIL, "$name is not a group plan." );
    }
    my $doc = AAPP::Doc::Group->plan_read($file) // return ( RETURN_FAIL, "Cannot read $file." );
    return ( RETURN_OK, $file, $doc );
}

# Usage     : my $name = status_name('🟥 BLOCKED')
# Purpose   : A status by its name: the text after its glyph.
# Returns   : The name ('' for none).
sub status_name
{
    my ($status) = @_;
    require AAPP::Text;
    my $name = AAPP::Text::strip_leading_emoji( $status // '' );
    $name =~ s/^\s+//;
    $name =~ s/\s+\z//;
    return $name;
}

# Usage     : my @members = member_board($doc)
# Purpose   : The group's members in §3 order (then any the Members field lists that §3 lacks), each
#             found in current/, done/ or release/*/plans/, with its status by name and its tail.
# Returns   : List of { order, id, number, slug, title, status, status_name, location, description, tail }.
sub member_board
{
    my ($doc) = @_;
    require AAPP::Plan;
    require AAPP::State;
    my @rows = $doc->members_order();
    my %in   = map { ( $_->{id} => 1 ) } @rows;
    my $k    = scalar(@rows);
    push @rows, map { { order => ++$k, id => $_, number => ( $_ =~ s/^P-//r ) + 0, slug => '', description => '' } } grep { !$in{$_} } $doc->header_members();
    my $plans = AAPP::State::plans_root() // '';
    my @board;
    foreach my $m (@rows) {
        my $file     = AAPP::Plan::member_file( $m->{id} ) // AAPP::Plan::archived_file( $m->{id} );
        my $location = !defined $file ? '' : $file =~ m{/current/[^/]+\z} ? 'current' : $file =~ m{/done/[^/]+\z} ? 'done' : ( $file =~ m{/(release/[^/]+)/plans/[^/]+\z} )[0] // '';
        my $status   = defined $file ? AAPP::State::plan_field( $file, 'Status' ) // '' : '';
        my $name     = defined $file ? status_name($status) : 'Missing';
        my $slug     = $m->{slug} ne '' ? $m->{slug} : defined $file ? ( $file =~ m{/P[0-9]+-([^/]+)\.md\z} )[0] // '' : '';
        my %row      = (
            order       => $m->{order},
            id          => $m->{id},
            number      => $m->{number},
            slug        => $slug,
            title       => defined $file ? AAPP::Doc::Plan->plan_read($file)->title_name() // '' : '',
            status      => $status,
            status_name => $name,
            location    => $location,
            description => $m->{description},
            tail        => tail( $file, $name, $location ),
        );
        push @board, \%row;
    }
    return @board;
}

# Usage     : my $tail = tail($file, 'In Development', 'current')
# Purpose   : What a board row ends with: the worktree (or the Base branch) of a plan in development, the
#             archive folder and last commit of a done one, the blocking issues of a blocked one, else its folder.
# Returns   : The text.
sub tail
{
    my ( $file, $name, $location ) = @_;
    return 'not found' if !defined $file;
    if ( $name eq 'In Development' ) {
        my $wt = AAPP::State::plan_field( $file, 'Worktree' ) // '';
        return $wt ne '' ? ( split( / /, $wt ) )[0] : AAPP::State::plan_base_branch($file) // 'in place';
    }
    if ( $name eq 'Done' ) {
        my @shas = AAPP::State::plan_commits($file);
        return "$location/" . ( @shas ? ' ' . substr( $shas[-1], 0, 8 ) : '' );
    }
    if ( $name eq 'BLOCKED' ) {
        my ($ids) = AAPP::Doc::Plan::blocked_on_parse( AAPP::State::plan_field( $file, 'Blocked On' ) // '' );
        return 'blocked on ' . join( ', ', @{ $ids // [] } );
    }
    return "$location/";
}

# Usage     : my $row = next_member(@board)
# Purpose   : The first member not started, not blocked and not missing or aborted.
# Returns   : The row, or undef when none is left.
sub next_member
{
    my (@board) = @_;
    my %skip = map { ( $_ => 1 ) } @STARTED, 'BLOCKED', 'Aborted', 'Missing';
    my ($row) = grep { !$skip{ $_->{status_name} } } @board;
    return $row;
}

# Usage     : return result($message, \%data, @notices)
# Purpose   : A word's success as a result; each notice a text, shown as an info line.
# Returns   : { rc => RETURN_OK, message, data, notices }.
sub result
{
    my ( $message, $data, @notices ) = @_;
    return { rc => RETURN_OK, message => $message, data => $data // {}, notices => [ map { [ 'info', 'group', $_ ] } @notices ] };
}

1;
