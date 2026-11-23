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
use AAPP::Logger         ();
use AAPP::Paths          ();
use AAPP::Plan           ();
use AAPP::State          ();
use AAPP::Text           ();
use AAPP::Runner::Plan::Start ();

# How many pickup notes or issues a bare draft offers.
our $OFFER_MAX = 10;

# The refine checklist a draft writes into the plan's scratch file, in the kit's template home.
our $CHECKLIST = 'checklists/refine-checklist.md';

# Usage     : AAPP::Runner::Plan::Draft->run([$slug], [group [<id>] | issue <num>])
# Purpose   : 'aapp plan draft': claims the next Plan ID and scaffolds .plans/current/P<n>-<slug>.md from
#             its template (a group carries its Amendments Ledger; a member joins its group; an issue's plan
#             marks the issue Planned), one commit. Without a slug, offers a pickup note or an issue.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
sub run
{
    my ( $class, $raw, @rest ) = @_;
    my %d = ( tpl => 'documents/plan-template.md', title => '', text => '', slug => '', issue => '', group => '', gfile => undef, source => 'named',
        args => [ ( defined $raw && $raw ne '' ? $raw : () ), @rest ] );
    my $kind = $rest[0] // '';
    if ( $kind eq 'group' ) {
        if ( !defined $rest[1] || $rest[1] eq '' ) {
            $d{tpl} = 'documents/group-template.md';
        } else {
            $d{gfile} = AAPP::Plan::group_file( $rest[1], 'Draft Refusal' );
            if ( !defined $d{gfile} ) {
                return RETURN_FAIL;
            }
            $d{group} = AAPP::Plan::id_of( $d{gfile} );
            if ( ( $rest[2] // '' ) eq 'why' ) {
                $d{why} = $rest[3];
            }
            if ( AAPP::Plan::join_why_check( $d{gfile}, 'the new plan', $d{why} ) != RETURN_OK ) {
                return RETURN_FAIL;
            }
        }
    } elsif ( $kind eq 'issue' ) {
        my $n = AAPP::State::issue_id_body( $rest[1] // '' );
        if ( !defined $n ) {
            return RETURN_FAIL;
        }
        if ( ( AAPP::State::ledger_locate($n) // '' ) ne 'active' ) {
            AAPP::Logger::print_msg( 'ERROR', "[Draft Refusal] #$n is not an active issue in ISSUES.md (archived or unknown)." );
            return RETURN_FAIL;
        }
        @d{qw(issue source)} = ( $n, 'issue' );
    }
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        AAPP::Logger::print_msg( 'ERROR', '[Plan Switchboard] .plans directory not found.' );
        return RETURN_FAIL;
    }
    File::Path::make_path( "$plans/current", { error => \my $err } );
    if ( defined $raw && $raw ne '' ) {
        $d{slug}  = slug_of($raw);
        $d{title} = join( ' ', map { ucfirst( lc($_) ) } split( ' ', $raw =~ s/[-_]/ /gr ) );
    } elsif ( choose( $plans, \%d ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( $d{slug} eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', '[Draft Refusal] Plan slug cannot be empty.' );
        return RETURN_FAIL;
    }
    require AAPP::Runner::Plan;
    if ( AAPP::Runner::Plan::is_word( $d{slug} ) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Draft Refusal] '$d{slug}' is a plan word ('aapp plan $d{slug}'); name the plan otherwise." );
        return RETURN_FAIL;
    }
    return scaffold( $plans, \%d );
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

# Usage     : my $rc = choose($plans, \%d)
# Purpose   : A bare draft: the first pickup notes (a terminal picks one or types a title; otherwise the
#             first is taken), else the Incubated issues (a terminal picks one), else a typed title.
# Returns   : RETURN_OK with title, slug and text set; RETURN_FAIL after an [ ERROR ] line.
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
            AAPP::Logger::print_msg( 'ERROR', '[Draft Refusal] Please specify a plan slug: aapp plan draft <slug>' );
            return RETURN_FAIL;
        }
        my $answer = _ask("Select an issue [1-$limit], enter a custom title/slug, or Ctrl+C to abort: ");
        my $title  = $answer =~ /^[0-9]+$/ && $answer >= 1 && $answer <= $limit ? $offer[ $answer - 1 ] =~ s/^(#\S+): /$1 /r : $answer;
        @{$d}{qw(title slug)} = ( $title, slug_of($title) ) if $answer ne '';
        return RETURN_OK;
    }
    if ( !$tty ) {
        AAPP::Logger::print_msg( 'ERROR', '[Draft Refusal] Please specify a plan slug: aapp plan draft <slug>' );
        return RETURN_FAIL;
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

# Usage     : my $rc = scaffold($plans, \%d)
# Purpose   : Allocates the ID (offline when the plan-id provider cannot answer), renders the plan, links
#             its issue or group, and commits through the refine hooks (kind draft); a refused hook puts
#             back what the draft wrote.
# Returns   : RETURN_OK; RETURN_FAIL or RETURN_ERROR after an [ ERROR ] line.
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
        if ( $d->{issue} ne '' || $d->{group} ne '' ) {
            AAPP::Logger::print_msg( 'ERROR', "[Draft Refusal] The plan-id provider is unreachable: a plan drafted offline cannot be linked to an issue or a group until 'aapp offline sync' has published it." );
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
    push @paths, 'current/' . File::Basename::basename( $d->{gfile} ) if $d->{group} ne '';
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
    if ( $d->{group} ne '' ) {
        my $jrc;
        ( $jrc, $d->{r_num} ) = AAPP::Plan::join_record( $d->{gfile}, $pid, $title, $d->{why} );
        if ( $jrc != RETURN_OK ) {
            AAPP::Plan::plan_remove($file);
            return RETURN_FAIL;
        }
        if ( AAPP::Plan::write_plan_field( $file, 'Group', $d->{group}, 'Base' ) != RETURN_OK || AAPP::Plan::set_member( $d->{gfile}, $pid, 'add' ) != RETURN_OK ) {
            AAPP::Logger::print_msg( 'ERROR', "[Draft Refusal] Could not record $pid in group $d->{group}." );
            return RETURN_ERROR;
        }
    }
    if ($offline) {
        AAPP::Issue::offline_commit("plan(draft): $pid $slug staged offline");
        AAPP::Logger::print_msg( 'NOTICE', "🚀 Blueprint scaffolded: .offline/$rel" );
        AAPP::Plan::say_line( "   Plan ID: $pid (temporary)", '   Status : 🟣 Under Review (staged offline)' );
        return RETURN_OK;
    }
    @edit{qw(r_num why)} = ( $d->{r_num}, $d->{why} );
    my $scratch = AAPP::Paths::scratch_path($pid);
    if ( defined $scratch ) {
        AAPP::Runner::Plan::Start::scratch_write( $scratch, $checklist );
    }
    if ( !defined $scratch || !-f $scratch ) {
        AAPP::Plan::rollback_files( $plans, \%snap );
        AAPP::Logger::print_msg( 'ERROR', "[Draft Refusal] The refine checklist cannot be written into the scratch file of $pid; nothing was drafted." );
        return RETURN_FAIL;
    }
    my ($crc) = AAPP::Plan::edit_commit( subject( $num, $slug ), \%edit, @paths );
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
        kind           => $d->{tpl} eq 'documents/group-template.md' ? 'group' : 'plan',
        group          => $d->{group},
        source         => $d->{source},
        issue_id       => $d->{issue} ne '' ? "#$d->{issue}" : '',
        commit_mode    => AAPP::State::plan_commit_mode($file),
        changelog_mode => AAPP::State::changelog_mode(),
        changelog      => $cl // '',
        r_num          => defined $d->{r_num} ? "R$d->{r_num}" : '',
        why            => defined $d->{r_num} ? $d->{why} : '',
    } );
    AAPP::Logger::print_msg( 'NOTICE', "🚀 Blueprint scaffolded: .plans/$rel" );
    AAPP::Plan::say_line( "   Plan ID: $pid", '   Status : 🟣 Under Review (Incubator)' );
    require AAPP::Governance;
    require AAPP::Output;
    my $mode = AAPP::Governance::governance_mode();
    AAPP::Output::yield_notice($mode);
    editor($file);
    return RETURN_OK;
}

# Usage     : my $subject = subject(12, 'my-slug')
# Purpose   : 'plan(draft): scaffold P-<n> <slug>', the slug cut at a '-' to fit aapp.subjectMaxLen.
# Returns   : The subject.
sub subject
{
    my ( $num, $slug ) = @_;
    my ( undef, $max ) = AAPP::State::subject_max_len();
    my $prefix  = "plan(draft): scaffold P-$num ";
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
