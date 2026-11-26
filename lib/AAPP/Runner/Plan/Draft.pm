package AAPP::Runner::Plan::Draft;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Path     ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR PLAN_SLUG_MAX);
use AAPP::HookDispatcher ();
use AAPP::Issue          ();
use AAPP::JSON           ();
use AAPP::Logger         ();
use AAPP::Paths          ();
use AAPP::Plan           ();
use AAPP::Runner         ();
use AAPP::State          ();
use AAPP::Text           ();
use AAPP::Util           ();
use AAPP::Runner::Plan::Start ();

# How many pickup notes or issues a bare draft offers.
our $OFFER_MAX = 10;

# The refine checklist a draft writes into the plan's scratch file, in the kit's template home.
our $CHECKLIST = 'checklists/refine-checklist.md';

# 'draft [ <slug> ] [ issue <num> ]'
our %SPEC = (
    verb     => 'plan draft',
    targets  => [ { name => 'slug', count => 'optional' } ],
    keywords => { issue => 'optional' },
    texts    => 0,
);

# Usage     : AAPP::Runner::Plan::Draft->run([$slug], [issue <num>])
# Purpose   : 'aapp plan draft': claims the next Plan ID and scaffolds .plans/current/P<n>-<slug>.md from
#             the plan template (an issue's plan marks the issue Planned), one commit. Without a slug,
#             offers a pickup note or an issue.
# Returns   : The result: plan_id, file, title, slug, kind, issue; a refusal before any write on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my %d = ( tpl => 'documents/plan-template.md', noun => 'plan', args => \@args );
    if ( defined $parsed->{keywords}{issue} ) {
        my ( $n, $why ) = AAPP::Util::call_with_message( sub { return AAPP::State::issue_id_body( $parsed->{keywords}{issue} ) } );
        if ( !defined $n ) {
            return AAPP::Runner::refusal( $why ne '' ? $why : "'$parsed->{keywords}{issue}' names no issue." );
        }
        if ( ( AAPP::State::ledger_locate($n) // '' ) ne 'active' ) {
            return AAPP::Runner::refusal("#$n is not an active issue in ISSUES.md (archived or unknown).");
        }
        @d{qw(issue source)} = ( $n, 'issue' );
    }
    return draft_result( $parsed->{targets}[0], \%d );
}

# Usage     : my $result = draft_result($raw_slug, { tpl, noun, args [, issue, source] })
# Purpose   : The draft of a plan or a group plan: the slug and title from the name given (or a bare
#             draft's choice), then the scaffold and its commit; on a terminal with $EDITOR, the offer to
#             open the new file.
# Returns   : The result: plan_id, file, title, slug, kind, issue; a refusal before any write on error.
sub draft_result
{
    my ( $raw, $d ) = @_;
    %{$d} = ( title => '', text => '', slug => '', issue => '', source => 'named', %{$d} );
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return AAPP::Runner::refusal(".plans directory not found. Run 'aapp init'.");
    }
    File::Path::make_path( "$plans/current", { error => \my $err } );
    if ( defined $raw && $raw ne '' ) {
        $d->{slug}  = slug_of($raw);
        $d->{title} = join( ' ', map { ucfirst( lc($_) ) } split( ' ', $raw =~ s/[-_]/ /gr ) );
    } else {
        my ( $c_rc, $c_why ) = choose( $plans, $d );
        return AAPP::Runner::refusal($c_why) if $c_rc != RETURN_OK;
    }
    if ( $d->{slug} eq '' ) {
        return AAPP::Runner::refusal('A plan slug cannot be empty.');
    }
    require AAPP::Runner::Plan;
    if ( AAPP::Runner::Plan::is_word( $d->{slug} ) ) {
        return AAPP::Runner::refusal("'$d->{slug}' is a plan word ('aapp plan $d->{slug}'); name the plan otherwise.");
    }
    my $info;
    my ( $s_rc, $s_why, $notes ) = AAPP::Util::call_with_message( sub { my @r = scaffold( $plans, $d ); $info = $r[1]; return $r[0] } );
    if ( $s_rc != RETURN_OK ) {
        return AAPP::Runner::refusal( $s_why ne '' ? $s_why : 'Nothing was drafted.' );
    }
    editor( $info->{file} ) if !$info->{offline};
    my %data;
    AAPP::JSON::set_key( \%data, $_, $info->{$_} ) foreach qw(plan_id file title slug kind issue);
    require AAPP::Governance;
    my $staged  = $info->{offline} ? ' (temporary)' : '';
    my $status  = $info->{offline} ? '🟣 Under Review (staged offline)' : '🟣 Under Review (Incubator)';
    my $message = "🚀 Blueprint scaffolded: .$info->{where}/$info->{rel}\n   Plan ID: $info->{plan_id}$staged\n   Status : $status";
    my @notices = ( @{ $notes // [] }, $info->{offline} ? () : yield_lines( AAPP::Governance::governance_mode() ) );
    return { rc => RETURN_OK, message => $message, data => \%data, notices => [ map { [ 'info', 'draft', $_ ] } @notices ] };
}

# Usage     : my @lines = yield_lines($mode)
# Purpose   : The turn yield after a draft, by governance mode.
# Returns   : The lines.
sub yield_lines
{
    my ($mode) = @_;
    if ( ( $mode // 'hitl' ) eq 'autonomous' ) {
        return ('Autonomous Mode: proceeding to open question verification and freeze checks.');
    }
    return ( "🛑 YIELD NOTICE (Human-In-The-Loop): your turn is OVER. Present the blueprint summary, target files and open questions to the user; do not call 'aapp freeze' or 'aapp start' until the human explicitly says so." );
}

# Usage     : my $slug = slug_of('My New_Plan')
# Purpose   : A title as a file slug: lower case, words joined by '-', only a-z, 0-9 and '-'.
# Returns   : The slug (may be '').
sub slug_of
{
    my ($text) = @_;
    my $s = lc($text);
    $s =~ s/[ _]/-/g;
    $s =~ s/[^a-z0-9-]//g;
    $s =~ s/-+/-/g;
    $s =~ s/^-//;
    $s =~ s/-$//;
    return $s;
}

# Usage     : my ($rc, $why) = choose($plans, \%d)
# Purpose   : A bare draft: the first pickup notes (a terminal picks one or types a title; otherwise the
#             first is taken), else the Incubated issues (a terminal picks one), else a typed title.
# Returns   : (RETURN_OK) with title, slug and text set; (RETURN_FAIL, $message) without a terminal to ask.
sub choose
{
    my ( $plans, $d ) = @_;
    my $tty = -t STDIN;
    my @notes;
    if ( -f "$plans/pickup.md" ) {
        @notes = grep { /^[0-9]+\.|^[*-] / && index( $_, '[Feature or Problem Title]' ) < 0 && !/\[[xX]\]/ } @{ AAPP::Plan::read_lines("$plans/pickup.md") // [] };
    }
    my @issues = AAPP::State::ledger_row_lines('Incubated');
    my $limit;
    if (@notes) {
        $limit = @notes < $OFFER_MAX ? scalar(@notes) : $OFFER_MAX;
        my @out = ('💡 Unprocessed notes in .plans/pickup.md:');
        foreach my $i ( 1 .. $limit ) {
            my ($t) = AAPP::Text::pickup_entry_split( $notes[ $i - 1 ] );
            $t = _bare_note( $notes[ $i - 1 ] ) if !defined $t || $t eq '';
            push @out, "  $i) $t";
        }
        push @out, '  ... and ' . ( @notes - $OFFER_MAX ) . ' more unprocessed notes' if @notes > $OFFER_MAX;
        AAPP::Plan::say_line( @out, '' );
        my $chosen;
        if ($tty) {
            my $answer = _ask("Select a note [1-$limit], enter a custom title/slug, or Ctrl+C to abort: ");
            if ( $answer =~ /^[0-9]+$/ && $answer >= 1 && $answer <= $limit ) {
                $chosen = $notes[ $answer - 1 ];
            } elsif ( $answer ne '' ) {
                @{$d}{qw(title slug)} = ( $answer, slug_of($answer) );
            }
        } else {
            $chosen = $notes[0];
        }
        if ( defined $chosen ) {
            my ( $t, $text ) = AAPP::Text::pickup_entry_split($chosen);
            if ( !defined $t || $t eq '' ) {
                ( $t, $text ) = ( _bare_note($chosen), '' );
            }
            $d->{slug} = slug_of($t);
            if ( length( $d->{slug} ) > PLAN_SLUG_MAX ) {
                $d->{slug} = substr( $d->{slug}, 0, PLAN_SLUG_MAX );
                $d->{slug} =~ s/-[^-]*$// if index( $d->{slug}, '-' ) >= 0;
            }
            if ( defined $text && $text ne '' ) {
                my @files = AAPP::Text::pickup_entry_files($text);
                $text .= "\n\nNotes from pickup:" . join( '', map {"\n- `$_`"} @files ) if @files;
            }
            @{$d}{qw(title text source)} = ( $t, $text // '', 'pickup' );
            AAPP::Logger::print_msg( 'INFO', "Non-interactive terminal: auto-selected first note: $t" ) if !$tty;
        }
        return RETURN_OK;
    }
    if (@issues) {
        $limit = @issues < $OFFER_MAX ? scalar(@issues) : $OFFER_MAX;
        my @out = ('🐛 Open issues in .plans/ISSUES.md available for promotion:');
        my @offer = map { _issue_offer($_) } @issues[ 0 .. $limit - 1 ];
        push @out, map { "  $_) $offer[ $_ - 1 ]" } 1 .. $limit;
        push @out, '  ... and ' . ( @issues - $OFFER_MAX ) . ' more open issues' if @issues > $OFFER_MAX;
        AAPP::Plan::say_line( @out, '' );
        if ( !$tty ) {
            return ( RETURN_FAIL, 'Please name the plan: aapp plan draft <slug>' );
        }
        my $answer = _ask("Select an issue [1-$limit], enter a custom title/slug, or Ctrl+C to abort: ");
        my $title  = $answer =~ /^[0-9]+$/ && $answer >= 1 && $answer <= $limit ? $offer[ $answer - 1 ] =~ s/^(#\S+): /$1 /r : $answer;
        @{$d}{qw(title slug)} = ( $title, slug_of($title) ) if $answer ne '';
        return RETURN_OK;
    }
    if ( !$tty ) {
        return ( RETURN_FAIL, 'Please name the plan: aapp plan draft <slug>' );
    }
    my $answer = _ask('Enter plan title or slug: ');
    @{$d}{qw(title slug)} = ( $answer, slug_of($answer) ) if $answer ne '';
    return RETURN_OK;
}

# Usage     : my $text = _bare_note($line)
# Purpose   : A pickup line without its list marker and check box.
# Returns   : The text.
sub _bare_note
{
    my ($line) = @_;
    return $line =~ s/^[0-9]+\.\s*|^[*-]\s*(?:\[\s\])?\s*//r;
}

# Usage     : my $text = _issue_offer($row)
# Purpose   : An issue row as '<id>: <symptom>'.
# Returns   : The text.
sub _issue_offer
{
    my ($row) = @_;
    my @cells = split( /\|/, $row );
    my $id    = ( $cells[1] // '' ) =~ s/\s//gr;
    my $sym   = ( $cells[6] // '' ) =~ s/^\s+|\s+$//gr;
    return "$id: $sym";
}

# Usage     : my $answer = _ask($prompt)
# Purpose   : One line typed on the terminal.
# Returns   : The line without its newline ('' at end of input).
sub _ask
{
    my ($prompt) = @_;
    print STDOUT $prompt;
    my $answer = <STDIN> // '';
    chomp $answer;
    return $answer;
}

# Usage     : my ($rc, $info) = scaffold($plans, \%d)
# Purpose   : Allocates the ID (offline when the plan-id provider cannot answer), renders the plan or group
#             plan, links its issue, and commits through the refine hooks (kind draft) under
#             '<noun>(draft):'; a refused hook puts back what the draft wrote.
# Returns   : (RETURN_OK, { plan_id, file, rel, where, title, slug, kind, issue, offline }); RETURN_FAIL or
#             RETURN_ERROR after an [ ERROR ] line.
sub scaffold
{
    my ( $plans, $d ) = @_;
    my $checklist = AAPP::Runner::Plan::Start::template_text($CHECKLIST);
    if ( !defined $checklist ) {
        AAPP::Logger::print_msg( 'ERROR', "[Draft Refusal] The refine checklist ($CHECKLIST) cannot be read; nothing was drafted." );
        return RETURN_FAIL;
    }
    my $root    = AAPP::Paths::resolve()->{root};
    my $pmode   = 'off';
    my $offline = 0;
    my $pid;
    my $planid_dir = "$root/.agents/skills/aapp-planid";
    if ( -d $planid_dir && defined AAPP::HookDispatcher::resolve_plugin_entrypoint( $planid_dir, 'aapp-planid' ) ) {
        $pmode = AAPP::Issue::offline_mode();
    }
    if ( $pmode eq 'only' ) {
        $offline = 1;
    } else {
        my ( $rc, $id ) = $pmode eq 'on' ? AAPP::Issue::quietly( 0, sub { return AAPP::State::allocate_plan_id() } ) : AAPP::State::allocate_plan_id();
        if ( $rc == RETURN_OK ) {
            $pid = $id;
        } elsif ( $pmode ne 'on' ) {
            AAPP::Logger::print_msg( 'ERROR', '[Draft Refusal] Failed to allocate Plan ID.' );
            return RETURN_FAIL;
        } else {
            $offline = 1;
        }
    }
    my $dir = $plans;
    if ($offline) {
        if ( $d->{issue} ne '' ) {
            AAPP::Logger::print_msg( 'ERROR', "[Draft Refusal] The plan-id provider is unreachable: a plan drafted offline cannot be linked to an issue until 'aapp offline sync' has published it." );
            return RETURN_FAIL;
        }
        if ( AAPP::Issue::offline_mount(1) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        $pid = 'P-' . AAPP::Issue::offline_next_plan_id();
        $dir = AAPP::Paths::resolve()->{offline_dir};
        AAPP::Logger::print_msg( 'NOTICE', "📡 [Draft] The plan-id provider is unreachable: $pid is a temporary id, drafted in .offline/current/; 'aapp offline sync' publishes it." );
    }
    my $num = $pid =~ s/^P-//r;
    my $tpl = AAPP::Paths::template_path( $d->{tpl} );
    if ( !defined $tpl ) {
        return RETURN_FAIL;
    }
    my $slug  = $d->{slug};
    my $rel   = "current/P$num-$slug.md";
    my $file  = "$dir/$rel";
    my %edit  = ( kind => 'draft', sub => 'draft', pid => $pid, args => $d->{args} );
    my @paths = ($rel);
    push @paths, AAPP::State::ledger_commit_paths('issues') if $d->{issue} ne '';
    my %snap;
    if ( !$offline ) {
        if ( AAPP::Plan::edit_event( 'pre-refine', \%edit ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        %snap = map { ( $_ => $_ eq $rel ? undef : AAPP::Plan::snapshot("$plans/$_") ) } @paths;
    }
    my $today = AAPP::Plan::today();
    my $title = $d->{title} ne '' ? $d->{title} : join( ' ', map { ucfirst( lc($_) ) } split( /-/, $slug ) );
    File::Path::make_path( "$dir/current", { error => \my $err } );
    if ( AAPP::Plan::render_plan( $tpl, $file, $num, $today, $title, $d->{text} ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    if ( $d->{issue} ne '' ) {
        if ( AAPP::Plan::write_plan_field( $file, 'Target Issue / Milestone', "#$d->{issue}" ) != RETURN_OK || AAPP::Issue::mark_planned( $d->{issue}, "[P-$num]($rel)" ) != RETURN_OK ) {
            AAPP::Logger::print_msg( 'ERROR', "[Draft Refusal] Could not mark #$d->{issue} Planned in ISSUES.md." );
            return RETURN_ERROR;
        }
    }
    my %info = ( plan_id => $pid, file => $file, rel => $rel, where => 'plans', title => $title, slug => $slug, kind => $d->{noun}, issue => $d->{issue} ne '' ? "#$d->{issue}" : '', offline => 0 );
    if ($offline) {
        AAPP::Issue::offline_commit("$d->{noun}(draft): $pid $slug staged offline");
        return ( RETURN_OK, { %info, where => 'offline', offline => 1 } );
    }
    my $scratch = AAPP::Paths::scratch_path($pid);
    if ( defined $scratch ) {
        AAPP::Runner::Plan::Start::scratch_write( $scratch, $checklist );
    }
    if ( !defined $scratch || !-f $scratch ) {
        AAPP::Plan::rollback_files( $plans, \%snap );
        AAPP::Logger::print_msg( 'ERROR', "[Draft Refusal] The refine checklist cannot be written into the scratch file of $pid; nothing was drafted." );
        return RETURN_FAIL;
    }
    my ($crc) = AAPP::Plan::edit_commit( subject( $num, $slug, $d->{noun} ), \%edit, @paths );
    if ( $crc != RETURN_OK ) {
        AAPP::Plan::rollback_files( $plans, \%snap );
        unlink($scratch);
        return RETURN_FAIL;
    }
    AAPP::Issue::issue_send_refine( $d->{issue} ) if $d->{issue} ne '';
    my ( undef, $cl ) = AAPP::State::plan_changelog_decl($file);
    AAPP::Logger::log_event( 'draft', 'draft', {
        id             => $pid,
        slug           => $slug,
        title          => $title,
        kind           => $d->{noun},
        source         => $d->{source},
        issue_id       => $info{issue},
        commit_mode    => AAPP::State::plan_commit_mode($file),
        changelog_mode => AAPP::State::changelog_mode(),
        changelog      => $cl // '',
    } );
    return ( RETURN_OK, \%info );
}

# Usage     : my $subject = subject(12, 'my-slug', 'plan')
# Purpose   : '<noun>(draft): scaffold P-<n> <slug>' (plan or group), the slug cut at a '-' to fit
#             aapp.subjectMaxLen.
# Returns   : The subject.
sub subject
{
    my ( $num, $slug, $noun ) = @_;
    my ( undef, $max ) = AAPP::State::subject_max_len();
    my $prefix  = ( $noun // 'plan' ) . "(draft): scaffold P-$num ";
    my $subject = $prefix . $slug;
    if ( defined $max && length($subject) > $max && $max - length($prefix) > 0 ) {
        my $fit = substr( $slug, 0, $max - length($prefix) );
        $fit =~ s/-[^-]*$// if index( $fit, '-' ) >= 0;
        $subject = $prefix . $fit;
    }
    return $subject;
}

# Usage     : editor($file)
# Purpose   : On a terminal with $EDITOR set, offers to open the new plan.
# Returns   : 1.
sub editor
{
    my ($file) = @_;
    if ( !-t STDIN || ( $ENV{EDITOR} // '' ) eq '' ) {
        return 1;
    }
    my $answer = _ask("Open in \$EDITOR ($ENV{EDITOR})? [Y/n] ");
    if ( $answer !~ /^[nN]/ ) {
        system( $ENV{EDITOR}, $file );
    }
    return 1;
}

1;
