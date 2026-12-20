package AAPP::Runner::Offline;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR);
use AAPP::CommitEngine ();
use AAPP::Config       ();
use AAPP::Doc::Head    ();
use AAPP::Issue        ();
use AAPP::JSON         ();
use AAPP::Logger       ();
use AAPP::Paths        ();
use AAPP::Plan         ();
use AAPP::Runner       ();
use AAPP::State        ();
use AAPP::Util         ();

# 'offline ( mount | unmount [ force ] | on | off | status | sync )': each word to its handler, with the
# tokens it takes.
our %WORDS = (
    mount   => [ \&_mount,   [] ],
    unmount => [ \&_unmount, ['force'] ],
    on      => [ \&_on,      [] ],
    off     => [ \&_off,     [] ],
    status  => [ \&_status,  [] ],
    sync    => [ \&_sync,    [] ],
);

# Usage     : AAPP::Runner::Offline->run(mount | unmount [force] | on | off | status | sync)
# Purpose   : 'aapp offline': the .offline worktree (orphan branch `offline`, never pushed) where issues and
#             draft plans are staged while the team's provider is unreachable, and their publishing. A bare
#             'offline' answers the advisory. Each word answers its message; status its view.
# Returns   : The result: the word and, for status, what is staged; a refusal for an unknown word.
sub run
{
    my ( $class, @args ) = @_;
    if ( !@args ) {
        return AAPP::Runner::advisory( 'offline', qw(mount unmount on off status sync) );
    }
    my $word  = shift(@args);
    my $entry = $WORDS{$word};
    if ( !defined $entry ) {
        return AAPP::Runner::refusal( "Unknown offline word '$word'. Known: " . join( ', ', qw(mount unmount on off status sync) ) . "; see 'aapp help offline'" );
    }
    my ( $handler, $tokens ) = @{$entry};
    my ( $rc, $parsed ) = AAPP::Util::args_read( { verb => "offline $word", tokens => $tokens, texts => 0 }, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %data = ( word => $word );
    my ( $answer, $message, $view ) = $handler->( ( $parsed->{tokens}{force} ? 1 : 0 ), \%data );
    return { rc => $answer, message => $message, data => \%data, ( $view ? ( view => $view ) : () ) };
}

# Usage     : my $dir = _dir()
# Purpose   : The .offline worktree's path.
# Returns   : The path.
sub _dir { return AAPP::Paths::resolve()->{offline_dir}; }

# Usage     : my ($rc, $message) = _mount()
# Purpose   : Creates or mounts .offline.
# Returns   : The rc and message of AAPP::Issue::offline_mount.
sub _mount { return AAPP::Issue::offline_mount(); }

# Usage     : my ($rc, $message) = _on()   /   my ($rc, $message) = _off()
# Purpose   : Offline-only on (the provider is not asked) or off (it is asked again).
# Returns   : RETURN_OK and what it means, or the rc and message of AAPP::Config::set.
sub _on
{
    my ( $rc, $message ) = AAPP::Config::set( 'aapp.offlineOnly', 'true' );
    if ( $rc != RETURN_OK ) {
        return ( $rc, $message );
    }
    return ( RETURN_OK, "Offline-only: the provider is not asked; issues and plans are staged in .offline. 'aapp offline off' ends it." );
}

sub _off
{
    AAPP::Config::unset('aapp.offlineOnly');
    return ( RETURN_OK, "The provider is asked again. Publish what is staged with 'aapp offline sync'." );
}

# Usage     : my @lines = staged()
# Purpose   : What is staged, one line each: 'issue #<n>', 'closed #<n>', 'plan <file>', 'step <step> #<n>'.
# Returns   : List of lines.
sub staged
{
    if ( !AAPP::State::offline_mounted() ) {
        return ();
    }
    my $d = _dir();
    my @out = ( ( map {"issue #$_"} AAPP::State::ledger_offline_ids('active') ), ( map {"closed #$_"} AAPP::State::ledger_offline_ids('archive') ) );
    push @out, map {"plan $_"} _drafts($d);
    if ( open( my $fh, '<:encoding(UTF-8)', "$d/outbox" ) ) {
        while ( my $l = <$fh> ) {
            my @f = split( /\t/, $l );
            push @out, "step $f[0] #$f[1]" if @f >= 2;
        }
        close($fh);
    }
    return @out;
}

# Usage     : my @names = _drafts($dir)
# Purpose   : The draft plans staged in .offline/current, by name.
# Returns   : List of file names.
sub _drafts
{
    my ($d) = @_;
    opendir( my $dh, "$d/current" ) or return ();
    my @names = sort grep { /^P[0-9]+-.*\.md\z/ } readdir($dh);
    closedir($dh);
    return @names;
}

# Usage     : my ($rc, $message) = _unmount($force)
# Purpose   : Removes .offline; refused while anything is staged, unless forced (the branch keeps it).
# Returns   : RETURN_OK, RETURN_FAIL or RETURN_ERROR; the message.
sub _unmount
{
    my ($force) = @_;
    my $d = _dir();
    if ( !-e "$d/.git" ) {
        return ( RETURN_OK, '.offline is not mounted.' );
    }
    my @staged = staged();
    if ( @staged && !$force ) {
        return ( RETURN_FAIL, '.offline still holds what was not published: ' . join( ', ', @staged )
            . ". Publish it with 'aapp offline sync', or unmount anyway with 'aapp offline unmount force' (the branch 'offline' keeps it)." );
    }
    AAPP::Issue::offline_commit('chore: before unmount');
    require AAPP::Git;
    require AAPP::Git::Worktree;
    my ($unmounted) = AAPP::Git::Worktree::unmount_orphan( '.offline', { force => 1 } );
    if ( $unmounted != RETURN_OK ) {
        return ( RETURN_ERROR, 'Could not remove .offline: ' . AAPP::Git::last_error() );
    }
    return ( RETURN_OK, '.offline unmounted' . ( @staged ? "; branch 'offline' keeps what was staged." : '.' ) );
}

# Usage     : my ($rc, $message, $view) = _status(undef, \%data)
# Purpose   : Whether .offline is mounted, the mode, and what is staged; %data gets mounted, mode and
#             staged; the view says it as text.
# Returns   : RETURN_OK, '', the view's lines.
sub _status
{
    my ( undef, $data ) = @_;
    my $mode    = AAPP::Issue::offline_mode();
    my $mounted = AAPP::State::offline_mounted() ? 1 : 0;
    my @staged  = $mounted ? staged() : ();
    %{$data} = ( %{$data}, mounted => $mounted, mode => $mode, staged => \@staged );
    if ( !$mounted ) {
        return ( RETURN_OK, '', ["📡 .offline is not mounted. Mode: $mode."] );
    }
    my @lines = ("📡 .offline is mounted. Mode: $mode.");
    if ( !@staged ) {
        return ( RETURN_OK, '', [ @lines, '   Nothing is staged.' ] );
    }
    my @rows = do {
        local @ENV{qw(AAPP_LEDGER_ISSUES AAPP_LEDGER_ARCHIVE AAPP_LEDGER_ROADMAP AAPP_LEDGER_OFFLINE)};
        AAPP::State::ledger_use_offline();
        AAPP::State::ledger_row_lines();
    };
    push @lines, ( map {"   $_"} @rows, grep { !/^issue / } @staged ), "   Publish with 'aapp offline sync' when the provider answers.";
    return ( RETURN_OK, '', \@lines );
}

# Usage     : my ($rc, $message) = _sync()
# Purpose   : Publishes what is staged: the outbox first, then the staged issues (each gets its real id,
#             its references follow), then the draft plans; one plans commit. Prints its steps.
# Returns   : RETURN_OK, or RETURN_WARN when something stays staged (named in the message); RETURN_FAIL
#             or RETURN_ERROR; the message.
sub _sync
{
    if ( !AAPP::State::offline_mounted() ) {
        return ( RETURN_OK, 'Nothing is staged: .offline is not mounted.' );
    }
    if ( AAPP::Issue::offline_mode() eq 'only' ) {
        return ( RETURN_FAIL, "Offline-only mode is on: the provider is not asked. Run 'aapp offline off' first." );
    }
    my $plans = AAPP::State::plans_root();
    my $d     = _dir();
    my $left  = 0;
    AAPP::Logger::print_msg( RETURN_OK, 'Publishing what is staged in .offline…', 1 );
    if ( AAPP::Issue::outbox_flush() != RETURN_OK ) {
        $left = 1;
        AAPP::Logger::print_msg( RETURN_WARN, 'Steps remain in the outbox; they are sent first at the next sync.', 1 );
    }
    my @ids = sort { $a->[0] <=> $b->[0] || $a->[0] cmp $b->[0] }
        ( ( map { [ $_, 'active' ] } AAPP::State::ledger_offline_ids('active') ), ( map { [ $_, 'archive' ] } AAPP::State::ledger_offline_ids('archive') ) );
    foreach my $id (@ids) {
        $left = 1 if _sync_issue( $plans, @{$id} ) != RETURN_OK;
    }
    foreach my $f ( _drafts($d) ) {
        $left = 1 if _sync_plan( $plans, "$d/current/$f" ) != RETURN_OK;
    }
    require AAPP::Git::Index;
    my ( undef, $st ) = AAPP::Git::Index::status( { dir => $plans, untracked => 'all', paths => [ 'current', AAPP::State::ledger_commit_paths() ] } );
    my @paths = map { $_->{path} } @{$st};
    my ( $c_rc, $c_why ) = @paths ? AAPP::CommitEngine::plans_commit( 'offline(sync): publish what was staged offline', @paths ) : ( RETURN_OK, '' );
    if ( $c_rc != RETURN_OK ) {
        return ( RETURN_ERROR, $c_why );
    }
    AAPP::Issue::offline_commit('offline(sync): published');
    my @still = staged();
    if ( !$left && !@still ) {
        return ( RETURN_OK, "Everything staged is published. Unmount with 'aapp offline unmount'." );
    }
    return ( $left ? RETURN_WARN : RETURN_OK, join( "\n   ", 'Still staged:', @still ) );
}

# Usage     : my $rc = _sync_issue($plans, $n, 'active'|'archive')
# Purpose   : One staged issue gets its real id: the `log` step with its description and notes; then,
#             for one closed or withdrawn offline, `close` or `abort`. Its references, text and alias follow.
# Returns   : RETURN_OK, or RETURN_FAIL when it stays staged (said in one line).
sub _sync_issue
{
    my ( $plans, $n, $where ) = @_;
    my $d  = _dir();
    my $oi = AAPP::State::offline_ledger_path('issues');
    my $oa = AAPP::State::offline_ledger_path('archive');
    my ( $members, @row, $commit, $summary );
    if ( $where eq 'active' ) {
        my ($cells) = grep { $_->[0] eq "#$n" } AAPP::State::ledger_rows( undef, $oi );
        @row = @{$cells};
        my $branch = do { local @ENV{qw(AAPP_LEDGER_ISSUES AAPP_LEDGER_ARCHIVE)} = ( $oi, "$d/none" ); AAPP::State::ledger_branch($n) };
        $members = AAPP::Issue::issue_members( '', @row[ 1 .. 7 ], $branch );
    } else {
        my $line = _row_in( $oa, $n );
        @row     = AAPP::State::split_row($line);
        $commit  = $row[7] =~ tr/`//dr;
        $summary = $row[8];
        my $orig = _row_in( "$d/closed.rows", $n );
        if ( defined $orig ) {
            my @o = AAPP::State::split_row($orig);
            $members = AAPP::Issue::issue_members( '', @o[ 3 .. 7 ], '', 'closed offline' );
        } else {
            $members = AAPP::Issue::issue_members( '', @row[ 3 .. 5 ], '—', $summary, '', 'closed offline' );
        }
    }
    $members .= _text_members($n);
    my $rc = AAPP::Issue::issue_provider( 'log', $members );
    if ( $rc != RETURN_OK ) {
        my $why = ( $AAPP::Issue::LAST{message} // '' ) ne '' ? $AAPP::Issue::LAST{message} : 'no answer';
        AAPP::Logger::print_msg( RETURN_WARN, "#$n stays staged: aapp-issue-tracker failed on it ($why).", 1 );
        return RETURN_FAIL;
    }
    my $real;
    if ( $AAPP::Issue::PROVIDER_SEEN && ( $AAPP::Issue::LAST{status} // '' ) eq 'ok' ) {
        my $raw = $AAPP::Issue::LAST{response}{id};
        if ( !defined $raw || ref($raw) || $raw eq '' ) {
            AAPP::Logger::print_msg( RETURN_WARN, "#$n stays staged: aapp-issue-tracker answered without an id.", 1 );
            return RETURN_FAIL;
        }
        ( my $b_rc, $real ) = AAPP::State::issue_id_body($raw);
        if ( $b_rc != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, "#$n stays staged: $real", 1 );
            return RETURN_FAIL;
        }
        if ( defined AAPP::State::ledger_locate($real) ) {
            AAPP::Logger::print_msg( RETURN_WARN, "#$n stays staged: #$real is already an issue here.", 1 );
            return RETURN_FAIL;
        }
        AAPP::Issue::issue_meta_from_answer($real);
        AAPP::Issue::provider_drop();
    } else {
        if ( $AAPP::Issue::PROVIDER_SEEN && AAPP::State::ledger_record_external() ) {
            AAPP::Logger::print_msg( RETURN_WARN, "#$n stays staged: aapp-issue-tracker did not take it, and the tracker keeps the record.", 1 );
            return RETURN_FAIL;
        }
        my ( $a_rc, $id ) = AAPP::State::allocate_issue_id();
        if ( $a_rc != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, "#$n stays staged: $id", 1 );
            return RETURN_FAIL;
        }
        $real = $id =~ s/^#//r;
    }
    my ( $e_rc, $e_why ) = AAPP::Issue::ledger_ensure_files();
    if ( $e_rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "#$n stays staged: $e_why", 1 );
        return RETURN_FAIL;
    }
    if ( $where eq 'active' ) {
        my $line = _row_in( $oi, $n ) =~ s/^(\s*\|\s*`?)#\Q$n\E(`?\s*\|)/$1#$real$2/r;
        my ( $a_rc, $a_why ) = AAPP::Issue::ledger_add_row($line);
        if ( $a_rc != RETURN_OK ) {
            AAPP::Logger::print_msg( RETURN_WARN, "#$n stays staged: $a_why", 1 );
            return RETURN_FAIL;
        }
        my ( $lv, $day ) = do {
            local @ENV{qw(AAPP_LEDGER_ISSUES AAPP_LEDGER_ARCHIVE AAPP_LEDGER_ROADMAP AAPP_LEDGER_OFFLINE)};
            AAPP::State::ledger_use_offline();
            ( AAPP::State::roadmap_queue_level($n), AAPP::State::roadmap_queue_date($n) );
        };
        if ( defined $lv ) {
            AAPP::Issue::roadmap_queue_add( $real, $row[5], $lv, $day );
            AAPP::Issue::issue_step( 'queue', $real, '"id": ' . AAPP::JSON::json_str("#$real") . ', "priority": ' . AAPP::JSON::json_str($lv) );
        }
        local @ENV{qw(AAPP_LEDGER_ISSUES AAPP_LEDGER_ARCHIVE AAPP_LEDGER_ROADMAP AAPP_LEDGER_OFFLINE)};
        AAPP::State::ledger_use_offline();
        AAPP::Issue::ledger_drop_row($n);
    } else {
        my $note = "$summary; logged offline as #$n";
        AAPP::Issue::archive_add_row("| #$real | $row[3] | $row[4] | $row[5] | $row[6] | `$commit` | $note |");
        AAPP::Issue::drop_matching_row( $oa, $n );
        if ( $commit eq 'aborted' ) {
            AAPP::Issue::issue_step( 'abort', $real, '"id": ' . AAPP::JSON::json_str("#$real") . ', "reason": ' . AAPP::JSON::json_str($note) );
        } else {
            AAPP::Issue::quietly( 1, sub { AAPP::Issue::issue_notify_close( $real, $commit, $note, undef, '"id": ' . AAPP::JSON::json_str("#$real") ) } );
        }
        AAPP::Issue::drop_matching_row( "$d/closed.rows", $n );
    }
    _rewrite_plans( AAPP::Issue::id_rewriter( $n, $real ), _plan_files( $plans, $d ) );
    AAPP::Issue::rewrite_id( $n, $real, AAPP::State::ledger_path('roadmap') );
    AAPP::Issue::issue_text_rename( $n, $real );
    AAPP::Issue::ledger_alias_add( $n, $real );
    AAPP::Logger::print_msg( RETURN_OK, "#$n is now #$real.", 1 );
    return RETURN_OK;
}

# Usage     : my $line = _row_in($file, $n)
# Purpose   : #<n>'s row in a file of rows.
# Returns   : The line, or undef.
sub _row_in
{
    my ( $file, $n ) = @_;
    open( my $fh, '<:encoding(UTF-8)', $file ) or return;
    my $re = AAPP::State::_row_regex($n);
    while ( my $l = <$fh> ) {
        if ( $l =~ $re ) {
            close($fh);
            chomp $l;
            return $l;
        }
    }
    close($fh);
    return;
}

# Usage     : my $members = _text_members($n)
# Purpose   : What was written about #<n> while offline, as the `log` step's description and notes.
# Returns   : ', "description": …, "notes": [...]', or '' when there is none.
sub _text_members
{
    my ($n) = @_;
    my ( $rc, $text ) = AAPP::State::issue_text_get($n);
    if ( $rc != RETURN_OK || ( $text // '' ) eq '' ) {
        return '';
    }
    my ( $desc, @notes, $on, $cur ) = ('');
    foreach my $l ( split( /\n/, $text ) ) {
        if ( $l eq '[description]' ) {
            ( $on, $cur ) = ( 1, undef );
            next;
        }
        if ( $l =~ /^\[note (.*)\]$/ ) {
            push @notes, $cur if defined $cur;
            ( $on, $cur ) = ( 0, "$1:" );
            next;
        }
        if ($on) {
            $desc .= "$l\n";
        } elsif ( defined $cur && $l =~ /\S/ ) {
            $cur .= " $l";
        }
    }
    push @notes, $cur if defined $cur;
    $desc =~ s/\n\z//;
    return ', "description": ' . AAPP::JSON::json_str($desc) . ', "notes": [' . join( ', ', map { AAPP::JSON::json_str($_) } @notes ) . ']';
}

# Usage     : my @files = _plan_files($plans, $dir)
# Purpose   : The plan files where an issue's or a plan's id may be named: current/ here and in .offline.
# Returns   : List of paths.
sub _plan_files
{
    my ( $plans, $d ) = @_;
    return map { glob("$_/current/*.md") } $plans, $d;
}

# Usage     : _rewrite_plans(sub { $_[0] =~ s/…/…/r }, @plan_files)
# Purpose   : Applies a text change to every line of each plan, saved through AAPP::Doc::Head when it changed.
# Returns   : RETURN_OK, or RETURN_ERROR when a plan cannot be written.
sub _rewrite_plans
{
    my ( $change, @files ) = @_;
    foreach my $f ( grep { -f } @files ) {
        my ( $d_rc, $doc ) = AAPP::Doc::Head->plan_read($f);
        if ( $d_rc != RETURN_OK ) {
            AAPP::Logger::print_msg( $d_rc, $doc, 1 );
            next;
        }
        my $old = $doc->text();
        my $new = join( '', map { $change->($_) } $doc->lines() );
        next if $new eq $old;
        my ( $n_rc, $ndoc ) = AAPP::Doc::Head->from_text( $new, $f );
        if ( $n_rc != RETURN_OK ) {
            AAPP::Logger::print_msg( $n_rc, $ndoc, 1 );
            return RETURN_ERROR;
        }
        my ( $rc, $message ) = AAPP::Doc::is_plan_file($f) ? AAPP::Plan::plan_edit( $f, sub { %{ $_[0] } = %{$ndoc}; return 1 } ) : $ndoc->save();
        if ( $rc != RETURN_OK ) {
            AAPP::Logger::print_msg( $rc, $message, 1 );
            return RETURN_ERROR;
        }
    }
    return RETURN_OK;
}

# Usage     : my $rc = _sync_plan($plans, $draft_file)
# Purpose   : A draft made while the plan-id provider was unreachable gets its real id: the file is renamed,
#             its §6 notes it, what named the temporary id names the real one, and the refine checklist
#             is written into its scratch file under the real id.
# Returns   : RETURN_OK, or RETURN_FAIL when it stays staged (said in one line).
sub _sync_plan
{
    my ( $plans, $f ) = @_;
    my $d = _dir();
    my $b = File::Basename::basename( $f, '.md' );
    my ( $temp, $slug ) = $b =~ /^P([0-9]+)-(.*)$/;
    my ( $rc, $pid ) = AAPP::State::allocate_plan_id();
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "$b stays staged: no plan id could be had. $pid", 1 );
        return RETURN_FAIL;
    }
    my $num = $pid =~ s/^P-//r;
    my $new = "P$num-$slug.md";
    if ( -e "$plans/current/$new" ) {
        AAPP::Logger::print_msg( RETURN_WARN, "$b stays staged: current/$new exists.", 1 );
        return RETURN_FAIL;
    }
    my $change = sub { $_[0] =~ s/P-\Q$temp\E(?=[^0-9]|$)/P-$num/gr =~ s/P\Q$temp\E-\Q$slug\E/P$num-$slug/gr };
    my $edit = sub {
        my ($doc) = @_;
        my ( $n_rc, $ndoc ) = AAPP::Doc::Head->from_text( join( '', map { $change->($_) } $doc->lines() ), $f );
        return 0 if $n_rc != RETURN_OK;
        %{$doc} = %{$ndoc};
        $doc->change_log_add( AAPP::Issue::today(), "Plan drafted offline as P-$temp." );
        return 1;
    };
    my ( $e_rc, $e_why ) = AAPP::Plan::plan_edit( $f, $edit );
    ( $e_rc, $e_why ) = AAPP::Plan::plan_move( $f, "$plans/current/$new" ) if $e_rc == RETURN_OK;
    if ( $e_rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "$b stays staged: $e_why", 1 );
        return RETURN_FAIL;
    }
    _rewrite_plans( $change, grep { $_ ne "$plans/current/$new" } _plan_files( $plans, $d ) );
    AAPP::Issue::rewrite_files( $change, AAPP::State::ledger_path('issues'), AAPP::State::ledger_path('roadmap') );
    require AAPP::Runner::Plan::Commit;
    AAPP::Runner::Plan::Commit::checklist_after( "$plans/current/$new", $pid, 0 );
    AAPP::Logger::print_msg( RETURN_OK, "P-$temp is now P-$num (current/$new).", 1 );
    return RETURN_OK;
}

1;
