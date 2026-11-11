package AAPP::Plan;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd            ();
use File::Basename ();
use File::Copy     ();
use File::Path     ();
use File::Spec     ();
use File::Temp     ();
use POSIX          ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR RETURN_NOT_FOUND DEFAULT_LOCK_WAIT MIN_INTEGRATE_WAIT
    MAX_INTEGRATE_WAIT DEFAULT_CHANGELOG_MAX_LEN DEFAULT_MAX_EMERGENCY_HOTFIXES DEFAULT_INTEGRATE DEFAULT_PLAN_BRANCH
    DEFAULT_PLAN_WORKTREE DEFAULT_SUBJECT_MAX_LEN);
use AAPP::JSON   ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::State  ();
use AAPP::Util   ();

# The shared plan engine: what the plan words and the issue words do to plans and their branches.

# The kit's directories a worktree links to the primary checkout's.
our @KIT_LINKS = qw(.githooks .agents .plans .claude);

# The section a dated line of a lifecycle step goes under.
our $CHANGE_LOG_RE = qr/^## 📦 6\. Change Log/;

# The kit's own worktrees, never a plan's.
our $KIT_WORKTREE_RE = qr{/(?:\.plans|\.agents|\.githooks)$};

# Ignored file names a worktree removal refuses to delete unasked.
our @SENSITIVE_IGNORED = ( qr/^\.env/, qr/\.pem$/, qr/\.key$/, qr/secret/ );

# The values aapp.integrate takes.
our %INTEGRATE_MODES = ( squash => 1, ff => 1, hook => 1, manual => 1 );

# The bash libraries the plan words still call for the parts other plans port (P-130, P-120).
our %BASH_LIBS = ( plan => 'cmd_plan.sh', commit => 'cmd_commit.sh' );

# ------------------------------------------------------------------------------
# Plan files
# ------------------------------------------------------------------------------

# Usage     : my $file = plan_file('P-12', 'freeze')
# Purpose   : The plan a word names, in .plans/current/ (P-12, 12, a file name or a slug part).
# Returns   : The absolute path; undef after an [ ERROR ] line.
sub plan_file
{
    my ( $query, $verb, $scope ) = @_;
    $scope //= 'current';
    if ( !defined $query || $query eq '' ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan Switchboard] You must specify a target plan for '$verb'." );
        return;
    }
    my $root = AAPP::Paths::resolve()->{primary_root};
    if ( !defined $root ) {
        AAPP::Logger::print_msg( 'ERROR', '[Plan Switchboard] Not inside a Git repository.' );
        return;
    }
    my ( $rc, $rel ) = AAPP::State::resolve_plan_path( $query, $verb, $scope, $root );
    if ( $rc != RETURN_OK ) {
        return;
    }
    if ( File::Spec->file_name_is_absolute($rel) ) {
        return $rel;
    }
    if ( -f "$root/$rel" ) {
        return "$root/$rel";
    }
    return Cwd::abs_path($rel);
}

# Usage     : my $file = plan_file_quiet('P-12', 'done', 'done')
# Purpose   : plan_file without its [ ERROR ] line, for a lookup that tries another place next.
# Returns   : The absolute path, or undef.
sub plan_file_quiet
{
    my @args = @_;
    my ($file) = silently( sub { return plan_file(@args) } );
    return $file;
}

# Usage     : my @r = silently(sub { ... })
# Purpose   : Runs code with its standard error going nowhere.
# Returns   : What the code returns; in scalar context its first value.
sub silently
{
    my ($code) = @_;
    my @r;
    if ( open( my $saved, '>&', \*STDERR ) ) {
        open( STDERR, '>', File::Spec->devnull );
        @r = eval { $code->() };
        my $err = $@;
        open( STDERR, '>&', $saved );
        die $err if $err;
    } else {
        @r = $code->();
    }
    return wantarray ? @r : $r[0];
}

# Usage     : my $id = id_of($plan_file)
# Purpose   : The plan's ID, else its file name without '.md'.
# Returns   : The ID.
sub id_of
{
    my ($pf) = @_;
    my $id = AAPP::State::plan_id($pf);
    if ( defined $id && $id ne '' ) {
        return ( split( /\s+/, $id ) )[0];
    }
    return File::Basename::basename( $pf, '.md' );
}

# Usage     : my $title = title_of($plan_file)
# Purpose   : The plan's name from its title line, without the 'Plan P-<n>:' words.
# Returns   : The name, or '' when the plan has no title line.
sub title_of
{
    my ($pf) = @_;
    foreach my $line ( @{ read_lines($pf) // [] } ) {
        if ( $line =~ /^# / ) {
            return $line =~ s/^#\s*(?:🗺️\s*|🧩\s*Group\s+)?Plan[^:]*:\s*//r;
        }
    }
    return '';
}

# Usage     : my $heading = heading_of($plan_file)
# Purpose   : The plan's whole title line, without the '# '.
# Returns   : The text, or ''.
sub heading_of
{
    my ($pf) = @_;
    foreach my $line ( @{ read_lines($pf) // [] } ) {
        if ( $line =~ /^# / ) {
            return $line =~ s/^#\s*//r;
        }
    }
    return '';
}

# Usage     : my $lines = read_lines($file)
# Purpose   : A text file's lines, without their newlines.
# Returns   : Array ref, or undef when the file cannot be read.
sub read_lines
{
    my ($file) = @_;
    open( my $in, '<:encoding(UTF-8)', $file ) or return;
    my @lines = <$in>;
    close($in);
    chomp(@lines);
    return \@lines;
}

# Usage     : my $rc = write_lines($file, \@lines)
# Purpose   : Writes the lines through a temporary file, one newline each, and forgets the file's cache.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub write_lines
{
    my ( $file, $lines ) = @_;
    my $tmp = "$file.aapp-plan.$$";
    open( my $out, '>:encoding(UTF-8)', $tmp ) or return RETURN_ERROR;
    print {$out} map {"$_\n"} @{$lines};
    if ( !close($out) || !rename( $tmp, $file ) ) {
        unlink($tmp);
        return RETURN_ERROR;
    }
    AAPP::State::forget($file);
    return RETURN_OK;
}

# Usage     : my $day = today()
# Purpose   : The date lifecycle lines carry.
# Returns   : 'YYYY-MM-DD'.
sub today
{
    return POSIX::strftime( '%Y-%m-%d', localtime() );
}

# Usage     : my $rc = change_log_add($plan_file, 'Plan frozen.')
# Purpose   : Adds '* **<today>:** <text>' under the plan's '## 📦 6. Change Log' heading.
# Returns   : RETURN_OK (also for a plan without that heading), or RETURN_ERROR.
sub change_log_add
{
    my ( $pf, $text ) = @_;
    my $lines = read_lines($pf);
    if ( !defined $lines ) {
        return RETURN_ERROR;
    }
    my ( @out, $hit );
    foreach my $line ( @{$lines} ) {
        push @out, $line;
        if ( $line =~ $CHANGE_LOG_RE ) {
            push @out, '* **' . today() . ":** $text";
            $hit = 1;
        }
    }
    return $hit ? write_lines( $pf, \@out ) : RETURN_OK;
}

# Usage     : my $rc = lock_marked($plan_file)
# Purpose   : A '*(Marked: **PROPOSED** …)' note becomes '*(Marked: **LOCKED** — Greenlit for implementation)*'.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub lock_marked
{
    my ($pf) = @_;
    my $lines = read_lines($pf);
    if ( !defined $lines ) {
        return RETURN_ERROR;
    }
    my $changed = 0;
    foreach my $line ( @{$lines} ) {
        $changed += $line =~ s/\*\(Marked:\s*\*\*PROPOSED\*\*.*\)/*(Marked: **LOCKED** — Greenlit for implementation)*/;
    }
    return $changed ? write_lines( $pf, $lines ) : RETURN_OK;
}

# Usage     : my $rc = set_status($plan_file, 'frozen')
# Purpose   : Writes the plan's Status line from the registry and forgets the file's cached lines.
# Returns   : What AAPP::Config::plan_set_status returns.
sub set_status
{
    my ( $pf, $slug ) = @_;
    my $rc = AAPP::Config::plan_set_status( $pf, $slug );
    AAPP::State::forget($pf);
    return $rc;
}

# Usage     : my $rc = refuse_unless_incubator($plan_file, 'Freeze')
# Purpose   : Freezing starts from the incubator: frozen, in-development, blocked and unrecognised plans
#             are refused; custom statuses count as incubator.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub refuse_unless_incubator
{
    my ( $pf, $label ) = @_;
    my $slug = AAPP::Config::plan_status_slug($pf) // '';
    if ( $slug eq '' || $slug eq 'frozen' || $slug eq 'in-development' || $slug eq 'blocked' ) {
        AAPP::Logger::print_msg( 'ERROR', "[$label Refusal] Plan is not in the incubator (current status: " . AAPP::Config::plan_status_text($pf) . ').' );
        AAPP::Logger::print_msg( 'ERROR', '   Only 🟣 Under Review or 📝 Refining plans can be frozen.' );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

# Usage     : my $rc = refuse_uncommitted($plan_file, 'Freeze')
# Purpose   : Freezing approves the design as last committed: uncommitted edits would ride in the
#             lifecycle commit. A never-committed plan has no earlier design to protect.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub refuse_uncommitted
{
    my ( $pf, $label ) = @_;
    my $name = File::Basename::basename($pf);
    if ( git_out( '-C', AAPP::State::plans_root(), 'status', '--porcelain', '--untracked-files=no', '--', "current/$name" ) ne '' ) {
        AAPP::Logger::print_msg( 'ERROR', "[$label Refusal] $name has uncommitted edits; commit them with 'aapp plan commit " . id_of($pf) . " \"<what changed>\"' first." );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

# Usage     : my $rc = refuse_planning_worktree('Start')
# Purpose   : A plan is started from a code checkout, never from the kit's .plans, .agents or .githooks.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub refuse_planning_worktree
{
    my ($label) = @_;
    my $top = AAPP::Paths::resolve()->{root} // '';
    if ( $top =~ $KIT_WORKTREE_RE ) {
        my $verb = lc( $label =~ s/ Refusal$//r );
        AAPP::Logger::print_msg( 'ERROR', "[$label] Cannot $verb plan from planning worktree '" . File::Basename::basename($top) . "'." );
        AAPP::Logger::print_msg( 'ERROR', "   Run $verb from a code worktree." );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

# Usage     : my $rc = activation_gate($plan_file)
# Purpose   : A plan does not start on a Target File another plan or an open request holds (shared docs
#             only noted), nor, on a first start, on a file a queued plan blocker is about to change.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub activation_gate
{
    my ($pf) = @_;
    my @mine = AAPP::State::plan_target_paths($pf);
    if ( !@mine ) {
        return RETURN_OK;
    }
    my $me    = File::Basename::basename( $pf, '.md' );
    my $me_id = AAPP::State::plan_field( $pf, 'Plan ID' ) // $me;
    foreach my $t (@mine) {
        foreach my $c ( grep { $_->{plan} ne $me_id } AAPP::State::claims_for_path($t) ) {
            my $holder = $c->{via} eq 'request' ? "R$c->{n} of $c->{plan}" : "in-flight plan '$c->{plan}'";
            if ( AAPP::State::is_shared_doc($t) ) {
                AAPP::Logger::print_msg( 'INFO', "ℹ️  [Shared Doc] $me and $c->{plan} both update '$t' (shared docs never block; see union merge)." );
                next;
            }
            AAPP::Logger::print_msg( 'ERROR', "[Activation Gate] Cannot activate $me:" );
            AAPP::Logger::print_msg( 'ERROR', "   Shares Target File '$t' with $holder!" );
            AAPP::Logger::print_msg( 'ERROR', "   Finish $c->{plan} first or isolate on a separate git worktree/branch." );
            return RETURN_FAIL;
        }
    }
    my $ledger = AAPP::State::ledger_path('issues');
    if ( !defined $ledger || !-f $ledger || defined AAPP::State::plan_base($pf) ) {
        return RETURN_OK;
    }
    require AAPP::Issue;
    my %mine = map { $_ => 1 } @mine;
    foreach my $qid ( AAPP::Issue::queued_blockers() ) {
        foreach my $qf ( AAPP::Issue::location_paths( AAPP::State::ledger_row($qid) ) ) {
            if ( !AAPP::State::is_shared_doc($qf) && $mine{$qf} ) {
                AAPP::Logger::print_msg( 'ERROR', "[Activation Gate] $qf has a pending fix (#$qid); fix it first ('aapp issue fix next-blocker') or start another plan." );
                return RETURN_FAIL;
            }
        }
    }
    return RETURN_OK;
}

# Usage     : my @lines = open_questions($plan_file)
# Purpose   : The unchecked '* [ ]' lines of '## ❓ 5. Open Questions'.
# Returns   : List of lines.
sub open_questions
{
    my ($pf) = @_;
    my ( $in, @open );
    foreach my $line ( @{ read_lines($pf) // [] } ) {
        if ( $line =~ /^## ❓ 5\. Open Questions/ ) {
            $in = 1;
            next;
        }
        if ( $in && $line =~ /^## / ) {
            $in = 0;
        }
        if ( $in && $line =~ /^\s*\*\s*\[\s\]/ ) {
            push @open, $line;
        }
    }
    return @open;
}

# Usage     : my $rc = _write_header_line($plan_file, qr/Base/, $line, [qr/Commits/, 'before'], [qr/Status/, 'after'])
# Purpose   : Replaces the header line (before the first '## ', outside fences) that matches the key, or
#             puts it next to the first anchor the header has; with none, just before the first '## '.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub _write_header_line
{
    my ( $pf, $key, $new, @anchors ) = @_;
    my $lines = read_lines($pf);
    if ( !defined $lines ) {
        return RETURN_ERROR;
    }
    my $fence = 0;
    my ( %at, $end );
    foreach my $i ( 0 .. $#{$lines} ) {
        my $line = $lines->[$i];
        if ( $line =~ /^\s*```/ ) {
            $fence = !$fence;
            next;
        }
        if ($fence) {
            next;
        }
        if ( $line =~ /^##\s/ ) {
            $end = $i;
            last;
        }
        if ( !exists $at{key} && $line =~ /^\s*[*|-]*\s*\*\*$key:\*\*/ ) {
            $at{key} = $i;
        }
        foreach my $k ( 0 .. $#anchors ) {
            if ( !exists $at{$k} && $line =~ /^\s*[*|-]*\s*\*\*$anchors[$k][0]:\*\*/ ) {
                $at{$k} = $i;
            }
        }
    }
    my @out = @{$lines};
    if ( exists $at{key} ) {
        $out[ $at{key} ] = $new;
        return write_lines( $pf, \@out );
    }
    foreach my $k ( 0 .. $#anchors ) {
        if ( exists $at{$k} ) {
            my $pos = $anchors[$k][1] eq 'before' ? $at{$k} : $at{$k} + 1;
            splice( @out, $pos, 0, $new );
            return write_lines( $pf, \@out );
        }
    }
    if ( defined $end ) {
        splice( @out, $end, 0, $new );
        return write_lines( $pf, \@out );
    }
    return RETURN_OK;
}

# Usage     : my $rc = write_plan_base($plan_file, '`abc1234` (develop)')
# Purpose   : Records '* **Base:**' once: a recorded base (not 'none') is never overwritten. A new line
#             goes before Commits, else after Status.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub write_plan_base
{
    my ( $pf, $value ) = @_;
    foreach my $line ( AAPP::State::header_lines($pf) ) {
        if ( $line =~ /^\s*[*|-]*\s*\*\*Base:\*\*\s*(.*)$/ ) {
            my $cur = $1 =~ s/\s//gr;
            if ( $cur ne '' && $cur ne 'none' ) {
                return RETURN_OK;
            }
            last;
        }
    }
    return _write_header_line( $pf, 'Base', "* **Base:** $value", [ 'Commits', 'before' ], [ 'Status', 'after' ] );
}

# Usage     : my $rc = write_plan_commits($plan_file, '`abc1234` (plan/P1-x)')
# Purpose   : Sets '* **Commits:**', replacing it, else after Base, else after Status.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub write_plan_commits
{
    my ( $pf, $value ) = @_;
    return _write_header_line( $pf, 'Commits', "* **Commits:** $value", [ 'Base', 'after' ], [ 'Status', 'after' ] );
}

# Usage     : my $rc = write_plan_worktree($plan_file, '.workspace/P1 (plan/P1-x)')
# Purpose   : Sets '* **Worktree:**', replacing it, else after Base, else after Status.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub write_plan_worktree
{
    my ( $pf, $value ) = @_;
    return _write_header_line( $pf, 'Worktree', "* **Worktree:** $value", [ 'Base', 'after' ], [ 'Status', 'after' ] );
}

# Usage     : my $path = worktree_abs($plan_file)
# Purpose   : The plan's recorded worktree as an absolute path, and its branch.
# Returns   : (path, branch, recorded path), or () when the header names none.
sub worktree_abs
{
    my ($pf) = @_;
    my ( $rel, $branch ) = AAPP::State::plan_worktree($pf);
    if ( !defined $rel ) {
        return ();
    }
    return ( AAPP::Paths::abs_path( $rel, AAPP::Paths::resolve()->{primary_root} ), $branch, $rel );
}

# Usage     : my ($section, $text) = changelog_check($plan_file, 'Freeze Refusal')
# Purpose   : The plan's single CHANGELOG.md entry ('* **Changelog:** <Added|Changed|Fixed>: <text>'), its
#             bullet within aapp.changelogMaxLen.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub changelog_check
{
    my ( $pf, $label ) = @_;
    my ( $section, $text ) = AAPP::State::plan_changelog_decl($pf);
    if ( !defined $section ) {
        AAPP::Logger::print_msg( 'ERROR', "[$label] Plan has no valid '* **Changelog:** <Added|Changed|Fixed>: <text>' header line." );
        AAPP::Logger::print_msg( 'ERROR', "   Declare the plan's single CHANGELOG.md entry, then commit it with 'aapp refine'." );
        return RETURN_FAIL;
    }
    my $bullet = changelog_bullet( $text, AAPP::State::plan_id($pf) // 'P-?' );
    my ( $rc, $max ) = AAPP::Config::get_int( 'aapp.changelogMaxLen', DEFAULT_CHANGELOG_MAX_LEN, 1 );
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( length($bullet) > $max ) {
        AAPP::Logger::print_msg( 'ERROR', "[$label] Changelog entry is " . length($bullet) . " characters; the limit is $max (aapp.changelogMaxLen)." );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

# Usage     : my $line = changelog_bullet($text, 'P-12')
# Purpose   : The CHANGELOG.md bullet a plan's entry becomes.
# Returns   : '- <text> (`P-12`)'.
sub changelog_bullet
{
    my ( $text, $pid ) = @_;
    return "- $text (`$pid`)";
}

# Usage     : my $text = render_template('plan/{id}-{slug}', 'P-12', 'x', 'repo')
# Purpose   : Fills {id} (P12), {num} (12), {slug} and {repo}.
# Returns   : The text.
sub render_template
{
    my ( $tpl, $pid, $slug, $repo ) = @_;
    my $num = $pid =~ s/^P-//r;
    $tpl =~ s/\{id\}/P$num/g;
    $tpl =~ s/\{num\}/$num/g;
    $tpl =~ s/\{slug\}/$slug/g;
    $tpl =~ s/\{repo\}/$repo/g;
    return $tpl;
}

# Usage     : my $path = template_path('plan-template.md')
# Purpose   : templates/<name> from AAPP_TEMPLATES, the kit, this checkout or the primary checkout.
# Returns   : The path; undef after an [ ERROR ] line.
sub template_path
{
    my ($name) = @_;
    my $paths = AAPP::Paths::resolve();
    my $kit   = AAPP::Paths::kit_dir();
    foreach my $dir ( $ENV{AAPP_TEMPLATES}, ( defined $kit ? "$kit/templates" : undef ), $paths->{root} . '/templates',
        ( $paths->{primary_root} // '' ) . '/templates' )
    {
        if ( defined $dir && $dir ne '' && -f "$dir/$name" ) {
            return "$dir/$name";
        }
    }
    AAPP::Logger::print_msg( 'ERROR', "[Draft Refusal] templates/$name not found." );
    return;
}

# Usage     : my $rc = render_plan($template, $target, 12, $today, $title, $text)
# Purpose   : The plan file from its template: the date, the ID, the title (spliced last, as plain
#             text), the changelog line and the summary paragraph; then the modes it is built under.
# Returns   : RETURN_OK; RETURN_ERROR after an [ ERROR ] line.
sub render_plan
{
    my ( $tpl, $target, $num, $day, $title, $text ) = @_;
    my $lines = read_lines($tpl);
    if ( !defined $lines ) {
        AAPP::Logger::print_msg( 'ERROR', '[Draft Refusal] Failed to render the plan template.' );
        return RETURN_ERROR;
    }
    my @out;
    foreach my $orig ( @{$lines} ) {
        my $line = _replace_all( $orig, '[YYYY-MM-DD]', $day );
        $line = _replace_all( $line, 'P-XX', "P-$num" );
        $line = _replace_all( $line, "Plan P-$num: [Feature or Refactor Name]", "Plan P-$num: $title" );
        $line = _replace_all( $line, '**Changelog:** Changed: [Feature or Refactor Name]', "**Changelog:** Changed: $title" );
        $line = _replace_all( $line, '[Group Name]', $title );
        if ( defined $text && $text ne '' && $orig =~ /^\*Provide a concise summary of WHAT is being built/ ) {
            $line = $text;
        }
        push @out, $line;
    }
    if ( write_lines( $target, \@out ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', '[Draft Refusal] Failed to render the plan template.' );
        return RETURN_ERROR;
    }
    if ( stamp_modes($target) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', '[Draft Refusal] Could not record the commit and changelog modes.' );
        return RETURN_ERROR;
    }
    return RETURN_OK;
}

# Usage     : my $s = _replace_all($text, $pattern, $replacement)
# Purpose   : Replaces every plain-text occurrence; nothing in either string is syntax.
# Returns   : The text.
sub _replace_all
{
    my ( $s, $pat, $rep ) = @_;
    my $out = '';
    while ( ( my $i = index( $s, $pat ) ) >= 0 ) {
        $out .= substr( $s, 0, $i ) . $rep;
        $s = substr( $s, $i + length($pat) );
    }
    return $out . $s;
}

# Usage     : my $rc = stamp_modes($plan_file, [$sha])
# Purpose   : Records the modes in effect ('* **Commit Mode:**', '* **Changelog Mode:**'), after the
#             Changelog line (else Status) when absent. With <sha>, a changed value adds a dated
#             '<Field> switched to <value> (config) for <sha>.' line to §6.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub stamp_modes
{
    my ( $pf, $sha ) = @_;
    my $lines = read_lines($pf);
    if ( !defined $lines ) {
        return RETURN_ERROR;
    }
    my $cm  = AAPP::State::plan_commit_mode($pf);
    my $clm = AAPP::State::changelog_mode();
    my ($prev_cm)  = map { s/^\* \*\*Commit Mode:\*\*\s*//r } grep {/^\* \*\*Commit Mode:\*\*/} @{$lines};
    my ($prev_clm) = map { s/^\* \*\*Changelog Mode:\*\*\s*//r } grep {/^\* \*\*Changelog Mode:\*\*/} @{$lines};
    my @log;
    if ( defined $sha && $sha ne '' ) {
        push @log, '* **' . today() . ":** Commit Mode switched to $cm (config) for $sha." if defined $prev_cm && $prev_cm ne '' && $prev_cm ne $cm;
        push @log, '* **' . today() . ":** Changelog Mode switched to $clm (config) for $sha." if defined $prev_clm && $prev_clm ne '' && $prev_clm ne $clm;
    }
    my $anchor_cl = grep {/^\* \*\*Changelog:\*\*/} @{$lines};
    my ( @out, $ins, $pending, $logged );
    foreach my $line ( @{$lines} ) {
        if ( $line =~ /^\* \*\*Commit Mode:\*\*/ ) {
            push @out, "* **Commit Mode:** $cm";
            next;
        }
        if ( $line =~ /^\* \*\*Changelog Mode:\*\*/ ) {
            push @out, "* **Changelog Mode:** $clm";
            next;
        }
        push @out, $line;
        if ( !$ins && ( ( $anchor_cl && $line =~ /^\* \*\*Changelog:\*\*/ ) || ( !$anchor_cl && $line =~ /^\* \*\*Status:\*\*/ ) ) ) {
            push @out, "* **Commit Mode:** $cm"      if !defined $prev_cm;
            push @out, "* **Changelog Mode:** $clm" if !defined $prev_clm;
            $ins = 1;
        }
        if ( $line =~ $CHANGE_LOG_RE && @log && !$logged ) {
            $pending = 1;
        }
        if ( $pending && $line =~ /^\*Tracks how/ ) {
            push @out, @log;
            ( $pending, $logged ) = ( 0, 1 );
        }
    }
    if ( @log && !grep {/switched to/} @out ) {
        push @out, @log;
    }
    return write_lines( $pf, \@out );
}

# ------------------------------------------------------------------------------
# Worktrees and buffers
# ------------------------------------------------------------------------------

# Usage     : my $wt = holding_worktree('P-12')
# Purpose   : Another worktree whose active-plan buffer holds the plan (the current one and the kit's
#             own worktrees are skipped).
# Returns   : The worktree path, or undef.
sub holding_worktree
{
    my ($id) = @_;
    if ( !defined $id || $id eq '' ) {
        return;
    }
    my $here = AAPP::Paths::resolve()->{root} // '';
    my ( $ok, $out ) = AAPP::Paths::git_capture( 'worktree', 'list', '--porcelain' );
    if ( !$ok ) {
        return;
    }
    foreach my $line ( split( /\n/, $out ) ) {
        if ( $line !~ /^worktree (.*)$/ ) {
            next;
        }
        my $wt = $1;
        if ( $wt eq $here || $wt =~ $KIT_WORKTREE_RE ) {
            next;
        }
        my $held = buffer_value( buffer_of($wt) );
        if ( $held eq '' ) {
            next;
        }
        my $num = $id =~ s/^P-//r;
        if ( $held eq $id || "P-$held" eq $id || $held eq "P-$num" ) {
            return $wt;
        }
    }
    return;
}

# Usage     : my $file = buffer_of($worktree)
# Purpose   : The worktree's active-plan buffer file.
# Returns   : The absolute path, or undef when git cannot say.
sub buffer_of
{
    my ($wt) = @_;
    my ( $ok, $buf ) = AAPP::Paths::git_capture( '-C', $wt, 'rev-parse', '--git-path', 'aapp_active_plan' );
    if ( !$ok ) {
        return;
    }
    chomp $buf;
    if ( $buf eq '' ) {
        return;
    }
    return $buf =~ m{^/} ? $buf : "$wt/$buf";
}

# Usage     : my $id = buffer_value($file)
# Purpose   : The plan an active-plan buffer holds.
# Returns   : The value without spaces, or '' when the file is missing or empty.
sub buffer_value
{
    my ($file) = @_;
    my $in;
    if ( !defined $file || !open( $in, '<', $file ) ) {
        return '';
    }
    my $v = <$in> // '';
    close($in);
    return $v =~ s/\s//gr;
}

# Usage     : clear_buffers('P-12', 'P12-x.md')
# Purpose   : Unbinds an archived plan: this checkout's buffer when it holds the plan, and the buffer of
#             the worktree that holds it.
# Returns   : RETURN_OK.
sub clear_buffers
{
    my ( $id, $bname ) = @_;
    my $own = AAPP::State::active_buffer_file();
    my $cur = buffer_value($own);
    if ( $cur ne '' && ( $cur eq $id || $cur eq $bname ) ) {
        unlink($own);
    }
    my $holder = holding_worktree($id);
    if ( defined $holder ) {
        my $buf = buffer_of($holder);
        unlink($buf) if defined $buf;
    }
    return RETURN_OK;
}

# Usage     : my @files = ignored_files($worktree)
# Purpose   : Sensitive ignored files a removal would delete ('.env*', '*.pem', '*.key', '*secret*').
# Returns   : List of paths, relative to the worktree.
sub ignored_files
{
    my ($wt) = @_;
    my ( undef, $out ) = AAPP::Paths::git_capture( '-C', $wt, 'status', '--porcelain', '--ignored', '--untracked-files=all' );
    my @files;
    foreach my $line ( split( /\n/, $out // '' ) ) {
        if ( $line !~ /^!! (.*)$/ ) {
            next;
        }
        my $p = $1 =~ s{/$}{}r;
        my $b = $p =~ s{.*/}{}r;
        if ( grep { $b =~ $_ } @SENSITIVE_IGNORED ) {
            push @files, $p;
        }
    }
    return @files;
}

# Usage     : my ($rc, $failed) = quarantine($worktree, 'P-12', @files)
# Purpose   : Copies a worktree's sensitive ignored files into <common-dir>/aapp_quarantine/<id> before
#             the worktree goes.
# Returns   : (RETURN_OK), or (RETURN_FAIL, $file) for the file that could not be copied.
sub quarantine
{
    my ( $wt, $id, @files ) = @_;
    my $qdir = AAPP::Paths::resolve()->{common_dir} . "/aapp_quarantine/$id";
    foreach my $f (@files) {
        File::Path::make_path( File::Basename::dirname("$qdir/$f"), { error => \my $err } );
        if ( !File::Copy::copy( "$wt/$f", "$qdir/$f" ) ) {
            return ( RETURN_FAIL, $f );
        }
        my @st = stat("$wt/$f");
        chmod( $st[2] & oct(7777), "$qdir/$f" ) if @st;
    }
    say_line("📦 [Cleanup] Quarantined ignored files into $qdir: @files");
    return (RETURN_OK);
}

# Usage     : my $rc = drop_worktree($worktree)
# Purpose   : Removes a worktree and its kit links; a failure warns with the command to finish.
# Returns   : RETURN_OK, or RETURN_FAIL after a [ WARN ] line.
sub drop_worktree
{
    my ($wt) = @_;
    foreach my $l (@KIT_LINKS) {
        unlink("$wt/$l") if -l "$wt/$l";
    }
    my ($ok) = AAPP::Paths::git_capture( 'worktree', 'remove', '--force', $wt );
    if ( !$ok ) {
        AAPP::Logger::print_msg( 'WARN', "Could not remove '$wt'; remove it with 'git worktree remove --force $wt'." );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

# Usage     : say_line('   Worktree     : x')
# Purpose   : One line of a word's report on standard output (none in quiet mode), kept in the log.
# Returns   : 1.
sub say_line
{
    my (@lines) = @_;
    foreach my $line (@lines) {
        if ( !$AAPP::Logger::quiet ) {
            print STDOUT "$line\n";
        }
        AAPP::Logger::log_output( 0, 'INFO', $line );
    }
    return 1;
}

# Usage     : my $n = made_for_issue($plan_file)
# Purpose   : The issue a plan was made for: its Target Issue names it, and the issue's active row is
#             Planned and links this plan. One side alone is a plan like any other.
# Returns   : The issue id body, or undef.
sub made_for_issue
{
    my ($pf) = @_;
    my $n = AAPP::State::issue_id_at_start( AAPP::State::plan_field( $pf, 'Target Issue / Milestone' ) // '' );
    if ( !defined $n || $n eq '' ) {
        return;
    }
    if ( ( AAPP::State::ledger_cell( $n, 'status', 'issues' ) // '' ) !~ /Planned/ ) {
        return;
    }
    my $name = File::Basename::basename($pf);
    if ( index( AAPP::State::ledger_cell( $n, 'link', 'issues' ) // '', "(current/$name)" ) < 0 ) {
        return;
    }
    return $n;
}

# Usage     : my $n = target_issue($plan_file)
# Purpose   : The issue the plan's '* **Target Issue / Milestone:**' names.
# Returns   : The id body, or undef.
sub target_issue
{
    my ($pf) = @_;
    my $n = AAPP::State::issue_id_at_start( AAPP::State::plan_field( $pf, 'Target Issue / Milestone' ) // '' );
    return defined $n && $n ne '' ? $n : undef;
}

# Usage     : my $text = target_cell($plan_file)
# Purpose   : The plan's Target Issue / Milestone as a ledger cell: 'None' for none or the placeholder.
# Returns   : The text, '|' escaped.
sub target_cell
{
    my ($pf) = @_;
    my $t = AAPP::State::plan_field( $pf, 'Target Issue / Milestone' ) // '';
    $t =~ s/ \*\(.*//;
    if ( $t eq '' || index( $t, '[Issue ID or Milestone]' ) >= 0 ) {
        $t = 'None';
    }
    return $t =~ s/\|/\\|/gr;
}

# ------------------------------------------------------------------------------
# Groups
# ------------------------------------------------------------------------------

# Usage     : my $gf = group_file('P-9', 'Draft Refusal')
# Purpose   : A group plan in current/; any other plan is refused.
# Returns   : The path; undef after an [ ERROR ] line.
sub group_file
{
    my ( $query, $label ) = @_;
    my $gf = plan_file( $query, 'group' );
    if ( !defined $gf ) {
        return;
    }
    if ( !AAPP::State::is_group_plan($gf) ) {
        AAPP::Logger::print_msg( 'ERROR', "[$label] " . File::Basename::basename( $gf, '.md' ) . ' is not a group plan.' );
        return;
    }
    return $gf;
}

# Usage     : my $name = group_owning_branch('feature/x')
# Purpose   : The group plan whose feature branch is <branch>.
# Returns   : Its file name without '.md', or undef.
sub group_owning_branch
{
    my ($branch) = @_;
    foreach my $pf ( current_files() ) {
        if ( AAPP::State::is_group_plan($pf) && ( AAPP::State::plan_field( $pf, 'Feature Branch' ) // '' ) eq $branch ) {
            return File::Basename::basename( $pf, '.md' );
        }
    }
    return;
}

# Usage     : my $file = member_file('P-12')
# Purpose   : A plan's file in current/ by its number.
# Returns   : The path, or undef.
sub member_file
{
    my ( $id, $dir ) = @_;
    $dir //= 'current';
    my $num = $id =~ s/^P-//r;
    my ($f) = sort glob( AAPP::State::plans_root() . "/$dir/P$num-*.md" );
    return $f;
}

# Usage     : my ($start, $end) = _ledger_bounds(\@lines, $h2, $h3)
# Purpose   : Where a '###' subsection sits: inside the '##' section named ($h2 undef: anywhere), from
#             its heading to the next heading of the same or a higher level (fenced blocks skipped).
# Returns   : (heading index, end index exclusive), or () when absent.
sub _ledger_bounds
{
    my ( $lines, $h2, $h3 ) = @_;
    my ( $in2, $fence, $start ) = ( defined $h2 ? 0 : 1, 0, undef );
    foreach my $i ( 0 .. $#{$lines} ) {
        my $line = $lines->[$i];
        if ( $line =~ /^\s*(?:```|````)/ ) {
            $fence = !$fence;
            next;
        }
        next if $fence;
        if ( $line =~ /^##? / || $line =~ /^### / || $line =~ /^---\s*$/ ) {
            return ( $start, $i ) if defined $start;
            if ( $line =~ /^## / ) {
                $in2 = defined $h2 ? ( $line =~ s/\s+$//r ) eq $h2 : 1;
            } elsif ( $line =~ /^### / && $in2 && ( $line =~ s/\s+$//r ) eq $h3 ) {
                $start = $i;
            }
        }
    }
    return defined $start ? ( $start, scalar @{$lines} ) : ();
}

# Usage     : my $rc = ledger_ensure($ledger_file, ['amends'])
# Purpose   : A ledger has its sections: a group plan '## 📋 Amendments Ledger' with '### Scope Requests'
#             and '### Decisions' (before its Change Log, else at the end); with 'amends', or for any
#             other plan, '### Amendments' at the end of its §4. Nothing changes when they are there.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub ledger_ensure
{
    my ( $lf, $which ) = @_;
    my $lines = read_lines($lf) // return RETURN_ERROR;
    if ( ( $which // '' ) ne 'amends' && AAPP::State::is_group_plan($lf) ) {
        my @missing = grep { !_ledger_bounds( $lines, $AAPP::State::LEDGER_HEADING, $_ ) } ( $AAPP::State::REQUESTS_HEADING, $AAPP::State::DECISIONS_HEADING );
        if ( !@missing ) {
            return RETURN_OK;
        }
        my ($h2) = grep { ( $lines->[$_] =~ s/\s+$//r ) eq $AAPP::State::LEDGER_HEADING } 0 .. $#{$lines};
        my @add = map { ( $_, '' ) } @missing;
        if ( !defined $h2 ) {
            my ($cl) = grep { $lines->[$_] =~ $CHANGE_LOG_RE } 0 .. $#{$lines};
            my @block = ( $AAPP::State::LEDGER_HEADING, '', @add, '---', '' );
            splice( @{$lines}, $cl // scalar @{$lines}, 0, @block );
        } else {
            my $end = $h2 + 1;
            $end++ while $end <= $#{$lines} && $lines->[$end] !~ /^## / && $lines->[$end] !~ /^---\s*$/;
            splice( @{$lines}, $end, 0, @add );
        }
        return write_lines( $lf, $lines );
    }
    if ( _ledger_bounds( $lines, undef, $AAPP::State::AMENDS_HEADING ) ) {
        return RETURN_OK;
    }
    my ( $in4, $at ) = ( 0, undef );
    foreach my $i ( 0 .. $#{$lines} ) {
        if ( $lines->[$i] =~ /^## / ) {
            last if $in4;
            $in4 = $lines->[$i] =~ /^## ([^0-9]*\s)?4\./ ? 1 : 0;
        }
        $at = $i if $in4 && $lines->[$i] !~ /^\s*$/ && $lines->[$i] !~ /^---\s*$/;
    }
    if ( !defined $at ) {
        return RETURN_ERROR;
    }
    splice( @{$lines}, $at + 1, 0, '', $AAPP::State::AMENDS_HEADING );
    return write_lines( $lf, $lines );
}

# Usage     : my $rc = ledger_append($ledger_file, 'requests' | 'decisions' | 'amends', $line)
# Purpose   : Adds a line at the end of a ledger section, the section made first when missing.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub ledger_append
{
    my ( $lf, $which, $line ) = @_;
    if ( ledger_ensure( $lf, $which ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    my $lines = read_lines($lf) // return RETURN_ERROR;
    my %h3 = ( requests => $AAPP::State::REQUESTS_HEADING, decisions => $AAPP::State::DECISIONS_HEADING, amends => $AAPP::State::AMENDS_HEADING );
    my $h2 = $which eq 'amends' ? undef : $AAPP::State::LEDGER_HEADING;
    my ( $start, $end ) = _ledger_bounds( $lines, $h2, $h3{$which} );
    if ( !defined $start ) {
        return RETURN_ERROR;
    }
    my $at = $start;
    foreach my $i ( $start + 1 .. $end - 1 ) {
        $at = $i if $lines->[$i] !~ /^\s*$/;
    }
    splice( @{$lines}, $at + 1, 0, $line );
    return write_lines( $lf, $lines );
}

# Usage     : my $n = ledger_next($ledger_file, 'R' | 'D' | 'DEV')
# Purpose   : The next number of a ledger's requests, decisions or deviations.
# Returns   : The number.
sub ledger_next
{
    my ( $lf, $kind ) = @_;
    my @nums = $kind eq 'R' ? map { $_->{n} } AAPP::State::amend_requests($lf)
        : $kind eq 'D' ? map { $_->{k} } AAPP::State::amend_decisions($lf)
        :                map { $_->{n} } AAPP::State::amend_deviations($lf);
    my ($max) = sort { $b <=> $a } @nums;
    return ( $max // 0 ) + 1;
}

# Usage     : my $rc = request_set_state($ledger_file, 125, 'committed')
# Purpose   : Rewrites R<n>'s state, the text after its last ' — '.
# Returns   : RETURN_OK, or RETURN_ERROR when R<n> is not in the ledger.
sub request_set_state
{
    my ( $lf, $n, $state ) = @_;
    my ($r) = grep { $_->{n} == $n } AAPP::State::amend_requests($lf);
    my $lines = read_lines($lf);
    if ( !defined $r || !defined $lines ) {
        return RETURN_ERROR;
    }
    my ($i) = grep { $lines->[$_] eq $r->{line} } 0 .. $#{$lines};
    if ( !defined $i ) {
        return RETURN_ERROR;
    }
    $lines->[$i] =~ s/ — [^—]*$/ — $state/;
    return write_lines( $lf, $lines );
}

# Usage     : my $rc = target_line_add($plan_file, '- [x] `a.pm` -> R3 (by P-12)')
# Purpose   : Adds a line to §4's '### 📂 Target Files', after its last entry.
# Returns   : RETURN_OK; RETURN_ERROR when the plan has no such list.
sub target_line_add
{
    my ( $pf, $entry ) = @_;
    my $lines = read_lines($pf) // return RETURN_ERROR;
    my ( $in4, $region, $at ) = ( 0, 0, undef );
    foreach my $i ( 0 .. $#{$lines} ) {
        my $line = $lines->[$i];
        if ( $line =~ /^#+\s/ ) {
            last if $region;
            $in4 = $line =~ /^## ([^0-9]*\s)?4\./ ? 1 : 0 if $line =~ /^##?\s/;
            if ( $in4 && $line =~ /^###\s*📂\s*Target Files/ ) {
                ( $region, $at ) = ( 1, $i );
            }
            next;
        }
        $at = $i if $region && $line !~ /^\s*$/;
    }
    if ( !defined $at ) {
        return RETURN_ERROR;
    }
    splice( @{$lines}, $at + 1, 0, $entry );
    return write_lines( $pf, $lines );
}

# Usage     : my $rc = record_in_owner($owner_file, $r, $sha)
# Purpose   : The owner's record of a landed amendment: '- [x] `<path>` -> R<n> (by <requester>)' in its
#             Target Files, and '- R<n> <date> · `<path>` · <summary> (by <requester>, landed `<sha>`)'
#             under its '### Amendments'. An archived owner is written the same way.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub record_in_owner
{
    my ( $of, $r, $sha ) = @_;
    if ( target_line_add( $of, "- [x] `$r->{path}` -> R$r->{n} (by $r->{requester})" ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    return ledger_append( $of, 'amends', "- R$r->{n} " . today() . " · `$r->{path}` · $r->{summary} (by $r->{requester}, landed `$sha`)" );
}

# Usage     : my ($rc, @rels) = close_requests($plan_file, 'P-12', 'done' | 'abort', $squash_sha, $branch)
# Purpose   : Closes the file requests a plan made, as its done or abort ends their lease: landed ones
#             stay landed; pending ones are withdrawn; approved ones unused (withdrawn at abort), their
#             'land now' mini plan removed; at done a committed one is found by its 'Amendment: R<n>'
#             trailer on $branch since the plan's Base (or is $squash_sha) and recorded in its owner.
# Returns   : (RETURN_OK, the plans paths changed besides $plan_file); (RETURN_FAIL) after an [ ERROR ] line.
sub close_requests
{
    my ( $pf, $pid, $how, $sq, $br ) = @_;
    my $lf = AAPP::State::ledger_file($pf);
    if ( !defined $lf ) {
        return (RETURN_OK);
    }
    require AAPP::MiniPlan;
    my $plans = AAPP::State::plans_root();
    my %rels;
    foreach my $r ( grep { $_->{requester} eq $pid && $_->{path} ne '' } AAPP::State::amend_requests($lf) ) {
        my $st = $r->{state};
        my $new;
        if ( $st =~ /^landed\b/ ) {
            $new = "closed · $st";
        } elsif ( $st eq 'pending' ) {
            $new = 'closed · withdrawn';
        } elsif ( $st =~ /^approved\b/ ) {
            $new = $how eq 'abort' ? 'closed · withdrawn' : 'closed · unused';
            if ( $r->{land_now} ) {
                my $m  = AAPP::MiniPlan::amendment( id_of($lf), $r->{n} );
                my $mp = "$plans/$m->{file_rel}";
                if ( -f $mp ) {
                    my ( $wt, $mbr ) = worktree_abs($mp);
                    AAPP::MiniPlan::drop_worktree( $wt, $mbr ) if defined $wt;
                    unlink($mp);
                    $rels{ $m->{file_rel} } = 1;
                }
            }
        } elsif ( $st eq 'committed' && $how eq 'abort' ) {
            $new = 'closed · withdrawn';
        } elsif ( $st eq 'committed' ) {
            my $sha = $sq // '';
            if ( $sha eq '' ) {
                my $base  = AAPP::State::plan_base($pf);
                my $range = defined $base && git_ok( 'cat-file', '-e', "$base^{commit}" ) ? "$base..$br" : $br;
                ($sha) = split( /\n/, git_out( 'log', '--format=%h', "--grep=^Amendment: R$r->{n}\$", $range ) );
            }
            if ( ( $sha // '' ) eq '' ) {
                AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] R$r->{n} is committed, but no commit with 'Amendment: R$r->{n}' is on '$br'." );
                return (RETURN_FAIL);
            }
            my $of = $r->{owner} eq $pid ? $pf : member_file( $r->{owner} ) // member_file( $r->{owner}, 'done' );
            if ( !defined $of || record_in_owner( $of, $r, $sha ) != RETURN_OK ) {
                AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] R$r->{n}'s owner $r->{owner} could not record it." );
                return (RETURN_FAIL);
            }
            $rels{ File::Spec->abs2rel( $of, $plans ) } = 1 if !same_file( $of, $pf );
            $new = "closed · landed `$sha`";
        } else {
            next;
        }
        if ( request_set_state( $lf, $r->{n}, $new ) != RETURN_OK ) {
            AAPP::Logger::print_msg( 'ERROR', "[Plan] R$r->{n} could not be closed in " . File::Basename::basename($lf) . '.' );
            return (RETURN_FAIL);
        }
        $rels{ File::Spec->abs2rel( $lf, $plans ) } = 1 if !same_file( $lf, $pf );
    }
    return ( RETURN_OK, sort keys %rels );
}

# Usage     : if ( join_recorded($group_file) ) { ... }
# Purpose   : Whether joining the group writes its R line: 'strict' governance and the group in development.
# Returns   : 1 or 0.
sub join_recorded
{
    my ($gf) = @_;
    require AAPP::Governance;
    return AAPP::Governance::governance_mode() eq 'strict' && ( AAPP::Config::plan_status_slug($gf) // '' ) eq 'in-development' ? 1 : 0;
}

# Usage     : my $rc = join_why_check($group_file, 'P-12', $why)
# Purpose   : A recorded join's why: one line, given (checked before anything is allocated or written).
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub join_why_check
{
    my ( $gf, $pid, $why ) = @_;
    if ( !join_recorded($gf) || ( defined $why && $why !~ /^\s*$/ && $why !~ /[\n\r]/ && $why !~ / — / ) ) {
        return RETURN_OK;
    }
    AAPP::Logger::print_msg( 'ERROR', '[Plan] Group ' . id_of($gf) . " is in development and governance is strict: say why $pid joins it, in one line: why \"<text>\"." );
    return RETURN_FAIL;
}

# Usage     : my ($rc, $n) = join_record($group_file, 'P-12', $title, $why)
# Purpose   : A plan joining a group in development under 'strict' governance (P-130): its why is required
#             and passes verify_amendment, and the group's ledger gains
#             '- **R<n>** <date> · <group> · — · new member <id> (<title>): <why> — applied'. Under any
#             other mode, or for a group not started, the join is free and nothing is written.
# Returns   : (RETURN_OK, R number or undef); (RETURN_FAIL) after an [ ERROR ] line.
sub join_record
{
    my ( $gf, $pid, $title, $why ) = @_;
    my $rc = join_why_check( $gf, $pid, $why );
    if ( $rc != RETURN_OK || !join_recorded($gf) ) {
        return ($rc);
    }
    my $gid = id_of($gf);
    my $n   = ledger_next( $gf, 'R' );
    if ( AAPP::Governance::check_gate( 'verify_amendment', $gid, $gf, decision_num => $n, token => 'join', heading => '' ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] The governance handler refused $pid joining $gid; nothing changed." );
        return (RETURN_FAIL);
    }
    my $line = "- **R$n** " . today() . " · $gid · — · new member $pid ($title): " . ( $why =~ s/^\s+|\s+$//gr ) . ' — applied';
    if ( ledger_append( $gf, 'requests', $line ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Plan] Could not write ${gid}'s Amendments Ledger." );
        return (RETURN_FAIL);
    }
    return ( RETURN_OK, $n );
}

# Usage     : freed_notice(@paths)
# Purpose   : After a done, an abort or a landing frees files: for each file no longer held, the pending
#             request for it with the lowest R number, in any open ledger, is named as approvable (§2.4.4).
# Returns   : 1.
sub freed_notice
{
    my (@paths) = @_;
    my %seen;
    foreach my $path ( grep { $_ ne '' && !$seen{$_}++ } @paths ) {
        next if AAPP::State::claims_for_path($path);
        foreach my $lf ( AAPP::State::open_ledgers() ) {
            my ($w) = sort { $a->{n} <=> $b->{n} } grep { $_->{path} eq $path && $_->{state} eq 'pending' } AAPP::State::amend_requests($lf);
            next if !defined $w;
            my $id    = id_of($lf);
            my $scope = AAPP::State::is_group_plan($lf) ? "group $id" : $id;
            AAPP::Logger::print_msg( 'NOTICE', "🔓 [Amend] `$path` is free: R$w->{n} ($w->{requester}) can be approved now: aapp plan amend $scope approve $w->{n}" );
            last;
        }
    }
    return 1;
}

# Usage     : my @lines = open_requests($ledger_file)
# Purpose   : The requests still open: pending, approved, or committed and not landed.
# Returns   : List of request lines.
sub open_requests
{
    my ($lf) = @_;
    return map { $_->{line} } grep { $_->{state} eq 'pending' || $_->{state} eq 'committed' || $_->{state} =~ /^approved\b/ } AAPP::State::amend_requests($lf);
}

# Usage     : my $rc = set_member($group_file, 'P-12', 'add' | 'remove')
# Purpose   : Adds a plan to the group's '* **Members:**' or takes it off.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub set_member
{
    my ( $gf, $id, $how ) = @_;
    my @list = grep { $_ ne $id } AAPP::State::group_members($gf);
    push @list, $id if $how eq 'add';
    return write_plan_field( $gf, 'Members', @list ? join( ', ', @list ) : 'none' );
}

# Usage     : my @files = current_files()
# Purpose   : The plan files in current/ (ledgers '000-*' left out), in plan number order.
# Returns   : List of paths.
sub current_files
{
    my $plans = AAPP::State::plans_root();
    if ( !defined $plans ) {
        return ();
    }
    my @files = AAPP::Util::plan_sort( grep { File::Basename::basename($_) !~ /^000-/ } glob("$plans/current/*.md") );
    return @files;
}

# Usage     : if ( same_file($a, $b) ) { ... }
# Purpose   : Whether two paths name the same plan file (one may run through a worktree's .plans link).
# Returns   : 1 or 0.
sub same_file
{
    my ( $x, $y ) = @_;
    return File::Basename::basename($x) eq File::Basename::basename($y) && File::Basename::basename( File::Basename::dirname($x) ) eq File::Basename::basename( File::Basename::dirname($y) )
        ? 1
        : 0;
}

# ------------------------------------------------------------------------------
# Ledgers the plan words change
# ------------------------------------------------------------------------------

# Usage     : my $count = ledger_relink('current/P1-x.md', 'done/P1-x.md')
# Purpose   : Rewrites '](<old>)' to '](<new>)' in the active rows' Target Plan / Fix cell and in the
#             work queue's lines.
# Returns   : The number of links rewritten; undef when a file cannot be written.
sub ledger_relink
{
    my ( $old, $new ) = @_;
    my ( $o, $n ) = ( "]($old)", "]($new)" );
    my $count = 0;
    my $file  = AAPP::State::ledger_path('issues');
    if ( defined $file && -f $file ) {
        my $lines = read_lines($file);
        # ledger_column numbers the cells as awk does: the text before the first '|' is 1.
        my $p   = ( AAPP::State::ledger_column( $file, 'Target Plan' ) // 8 ) - 1;
        my $hit = 0;
        foreach my $line ( @{$lines} ) {
            if ( $line !~ /^\s*\|\s*`?#[A-Z0-9]/ ) {
                next;
            }
            my $safe  = $line =~ s/\\\|/\x01/gr;
            my @cells = split( /\|/, $safe, -1 );
            if ( @cells > $p && index( $cells[$p], $o ) >= 0 ) {
                my $c = () = $cells[$p] =~ /\Q$o\E/g;
                $cells[$p] = _replace_all( $cells[$p], $o, $n );
                $line = join( '|', @cells ) =~ s/\x01/\\|/gr;
                $hit += $c;
            }
        }
        if ( $hit && write_lines( $file, $lines ) != RETURN_OK ) {
            return;
        }
        $count += $hit;
    }
    $file = AAPP::State::ledger_path('roadmap');
    if ( defined $file && -f $file ) {
        my $lines = read_lines($file);
        my $hit   = 0;
        foreach my $line ( @{$lines} ) {
            my $c = () = $line =~ /\Q$o\E/g;
            if ($c) {
                $line = _replace_all( $line, $o, $n );
                $hit += $c;
            }
        }
        if ( $hit && write_lines( $file, $lines ) != RETURN_OK ) {
            return;
        }
        $count += $hit;
    }
    return $count;
}

# Usage     : my $rc = archive_ledger_add($line)
# Purpose   : Adds a row to done/000-archive-ledger.md, just under its header separator.
# Returns   : RETURN_OK (also when there is no ledger), or RETURN_ERROR.
sub archive_ledger_add
{
    my ( $file, $row ) = @_;
    if ( !-f $file ) {
        return RETURN_OK;
    }
    my $lines = read_lines($file);
    my ( @out, $done );
    foreach my $line ( @{ $lines // [] } ) {
        push @out, $line;
        if ( !$done && $line =~ /^\| :--- \| :--- \| :--- \|/ ) {
            push @out, $row;
            $done = 1;
        }
    }
    if ( !$done ) {
        return RETURN_NOT_FOUND;
    }
    return write_lines( $file, \@out );
}

# Usage     : my $rc = archive_ledger_swap($file, 'P-12', $old_sha, $new_sha)
# Purpose   : The plan's archive ledger row names the commit that replaced the recorded one.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub archive_ledger_swap
{
    my ( $file, $pid, $old, $new ) = @_;
    my $lines = read_lines($file);
    if ( !defined $lines ) {
        return RETURN_ERROR;
    }
    foreach my $line ( @{$lines} ) {
        my $i = index( $line, "`$old`" );
        if ( index( $line, "| `$pid` |" ) >= 0 && $i >= 0 ) {
            substr( $line, $i, length("`$old`") ) = "`$new`";
            last;
        }
    }
    return write_lines( $file, $lines );
}

# ------------------------------------------------------------------------------
# Plan text edits: the owner check, the refine hooks and the one commit of each edit
# ------------------------------------------------------------------------------

# Usage     : my $rc = owner_check($plan_file, 'P-12')
# Purpose   : A plan in development, and every plan of a group in development, is changed only from its
#             owning checkout: its recorded worktree, else the checkout whose buffer holds it; for a
#             group, a checkout bound to one of its plans.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line saying what to do instead.
sub owner_check
{
    my ( $pf, $pid ) = @_;
    my $here  = Cwd::abs_path( AAPP::Paths::resolve()->{root} // '.' ) // '';
    my $bound = buffer_value( AAPP::State::active_buffer_file() );
    my ( $grp, $gf ) = ( '', undef );
    if ( AAPP::State::is_group_plan($pf) ) {
        ( $grp, $gf ) = ( $pid, $pf );
    } else {
        $grp = AAPP::State::plan_field( $pf, 'Group' ) // '';
        $gf  = plan_file_quiet( $grp, 'refine' ) if $grp ne '';
    }
    my $owner;
    if ( ( AAPP::Config::plan_status_slug($pf) // '' ) eq 'in-development' && !( defined $gf && same_file( $gf, $pf ) ) ) {
        my ( $wt, undef, $rel ) = worktree_abs($pf);
        if ( defined $wt ) {
            if ( $here eq ( Cwd::abs_path($wt) // '' ) ) {
                return RETURN_OK;
            }
            $owner = "its worktree $rel";
        } else {
            if ( $bound eq $pid ) {
                return RETURN_OK;
            }
            $owner = "the checkout whose active plan is $pid";
        }
    } elsif ( defined $gf && ( AAPP::Config::plan_status_slug($gf) // '' ) eq 'in-development' ) {
        if ( $bound ne '' && ( $bound eq $grp || grep { $_ eq $bound } AAPP::State::group_members($gf) ) ) {
            return RETURN_OK;
        }
        $owner = "a checkout bound to a plan of group $grp (a member's worktree, or 'aapp plan active $grp')";
    } else {
        return RETURN_OK;
    }
    AAPP::Logger::print_msg( 'ERROR', "[Plan] $pid is in development; only $owner amends it." );
    AAPP::Logger::print_msg( 'ERROR', "   Do not change it from here: tell the developer, log what you found ('aapp issue log'), or add a line to pickup.md ('aapp refine pickup')." );
    return RETURN_FAIL;
}

# Usage     : my $rc = check_subject($subject, $msg)
# Purpose   : A plan edit's message is one line, and the commit subject it makes fits aapp.subjectMaxLen.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub check_subject
{
    my ( $subject, $msg ) = @_;
    if ( $msg =~ /[\n\r]/ ) {
        AAPP::Logger::print_msg( 'ERROR', '[Plan] The message must be a single line (it becomes the commit subject).' );
        return RETURN_FAIL;
    }
    my ( $rc, $max ) = AAPP::State::subject_max_len();
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    if ( length($subject) > $max ) {
        AAPP::Logger::print_msg( 'ERROR', '[Plan] Commit subject is ' . length($subject) . " characters; the limit is $max (aapp.subjectMaxLen)." );
        AAPP::Logger::print_msg( 'ERROR', '   Shorten the message by ' . ( length($subject) - $max ) . " characters: \"$msg\"" );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

# Usage     : my $rc = edit_event('pre-refine', \%edit, \@files, $commit)
# Purpose   : The pre-refine (gate), on-refine (in the transaction) and post-refine (observer) hooks of a
#             plan edit; %edit names its kind, plan and arguments.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line when a gate or an in-transaction hook refused.
sub edit_event
{
    my ( $ev, $edit, $files, $commit ) = @_;
    my @pairs = ( command => '"plan"', event => '"refine"', plan_id => AAPP::JSON::json_str( $edit->{pid} ), kind => AAPP::JSON::json_str( $edit->{kind} ),
        args => hook_list( @{ $edit->{args} } ), files => hook_list( @{ $files // [] } ) );
    push @pairs, commit => AAPP::JSON::json_str( $commit // '' ) if $ev eq 'post-refine';
    my $rc = hook( $ev, hook_data(@pairs) );
    if ( $ev eq 'post-refine' || $rc == RETURN_OK ) {
        return RETURN_OK;
    }
    AAPP::Logger::print_msg( 'ERROR', "[Plan] The $ev hook refused; nothing committed." );
    return RETURN_FAIL;
}

# Usage     : my ($rc, $sha) = edit_commit($subject, \%edit, @paths)
# Purpose   : The plans commit of a plan edit, between on-refine and post-refine, with its event.
# Returns   : (RETURN_OK, short sha); (RETURN_FAIL) after an [ ERROR ] line.
sub edit_commit
{
    my ( $subject, $edit, @paths ) = @_;
    if ( edit_event( 'on-refine', $edit, \@paths ) != RETURN_OK ) {
        return (RETURN_FAIL);
    }
    require AAPP::CommitEngine;
    if ( AAPP::CommitEngine::plans_commit( $subject, @paths ) != RETURN_OK ) {
        return (RETURN_FAIL);
    }
    my $sha = short_sha( 'HEAD', AAPP::State::plans_root() ) // '';
    edit_event( 'post-refine', $edit, \@paths, $sha );
    AAPP::Logger::log_event( 'refine', 'refine', { target => 'plan', id => $edit->{pid}, subaction => $edit->{sub} // $edit->{kind}, file => $paths[0] } );
    return ( RETURN_OK, $sha );
}

# ------------------------------------------------------------------------------
# The plans queue (.plans/plans_road_map.md): the person's order of plans, written by verbs only.
# ------------------------------------------------------------------------------

# The queue's levels, in order, and their headings.
our @QUEUE_LEVELS = qw(top normal low);
our %QUEUE_HEADING = ( top => '### 🔺 Top', normal => '### Normal', low => '### Low' );
our $QUEUE_FILE    = 'plans_road_map.md';

# Usage     : my $file = queue_file()
# Purpose   : The plans queue's path.
# Returns   : The path, or undef without a plans worktree.
sub queue_file
{
    my $plans = AAPP::State::plans_root();
    return defined $plans ? "$plans/$QUEUE_FILE" : undef;
}

# Usage     : my @entries = queue_entries()
# Purpose   : The queued plans in order: [level, line, id] each.
# Returns   : List of array refs; empty when there is no queue.
sub queue_entries
{
    my $file = queue_file();
    my ( $in, $level, @entries );
    foreach my $line ( @{ defined $file ? read_lines($file) // [] : [] } ) {
        if ( $line =~ /^## / ) {
            $in = $line =~ /^## \S*\s*Queued\b/ ? 1 : 0;
            next;
        }
        if ( !$in ) {
            next;
        }
        my ($lv) = grep { $line eq $QUEUE_HEADING{$_} } @QUEUE_LEVELS;
        if ( defined $lv ) {
            $level = $lv;
            next;
        }
        if ( defined $level && $line =~ /^\s*-\s*`(P-[0-9]+)`/ ) {
            push @entries, [ $level, $line, $1 ];
        }
    }
    return @entries;
}

# Usage     : my $rc = queue_set(@entries)
# Purpose   : Rewrites the queue's '## 📋 Queued' section with the entries, each under its level.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub queue_set
{
    my (@entries) = @_;
    my $file  = queue_file();
    my $lines = read_lines($file);
    if ( !defined $lines ) {
        return RETURN_ERROR;
    }
    my @body = ('## 📋 Queued');
    foreach my $level (@QUEUE_LEVELS) {
        push @body, $QUEUE_HEADING{$level}, map { $_->[1] } grep { $_->[0] eq $level } @entries;
    }
    my ( @out, $in, $done );
    foreach my $line ( @{$lines} ) {
        if ( !$done && $line =~ /^## \S*\s*Queued\b/ ) {
            push @out, @body;
            ( $in, $done ) = ( 1, 1 );
            next;
        }
        if ( $in && $line =~ /^## / ) {
            push @out, '';
            $in = 0;
        }
        if ($in) {
            next;
        }
        push @out, $line;
    }
    push @out, '', @body if !$done;
    return write_lines( $file, \@out );
}

# Usage     : my $changed = queue_prune('P-12')
# Purpose   : Takes a plan's line off the queue (done and abort do, in their own commit).
# Returns   : 1 when the queue changed, 0 otherwise (also without a queue).
sub queue_prune
{
    my ($pid) = @_;
    my @entries = queue_entries();
    my @kept    = grep { $_->[2] ne $pid } @entries;
    if ( @kept == @entries ) {
        return 0;
    }
    return queue_set(@kept) == RETURN_OK ? 1 : 0;
}

# ------------------------------------------------------------------------------
# The bash parts other plans port
# ------------------------------------------------------------------------------

# Usage     : my ($rc, $out) = bash_call('plan', '_amend_close_requests', @args)
# Purpose   : Runs a function of a bash library the plan words still use (the amendments ledger,
#             P-130; the changelog sync, P-120), its standard error passed through.
# Returns   : (RETURN_OK, $stdout) when it exits 0; (RETURN_FAIL, $stdout) otherwise.
sub bash_call
{
    my ( $lib, $fn, @args ) = @_;
    my $kit  = AAPP::Paths::kit_dir();
    my $file = "$kit/lib/$BASH_LIBS{$lib}";
    my $code = 'AAPP_PLAN_LIB_ONLY=1; export AAPP_PLAN_LIB_ONLY; . "$0" || exit 1; f="$1"; shift; "$f" "$@"';
    my $pid  = open( my $fh, '-|', 'bash', '-c', $code, $file, $fn, @args );
    if ( !$pid ) {
        return ( RETURN_FAIL, '' );
    }
    binmode( $fh, ':encoding(UTF-8)' );
    my $out = do { local $/; <$fh> } // '';
    my $ok  = close($fh) ? RETURN_OK : RETURN_FAIL;
    return ( $ok, $out );
}

# ------------------------------------------------------------------------------
# Conflict analysis: which plans can run at the same time. Targets compare exactly; shared docs
# never collide.
# ------------------------------------------------------------------------------

# Usage     : my @paths = targets($plan_file, 'code' | 'shared')
# Purpose   : The plan's Target Files that are not shared docs, or those that are.
# Returns   : List of paths.
sub targets
{
    my ( $pf, $kind ) = @_;
    my @out;
    foreach my $t ( AAPP::State::plan_target_paths($pf) ) {
        my $shared = AAPP::State::is_shared_doc($t);
        push @out, $t if ( $kind eq 'shared' ) == ( $shared ? 1 : 0 );
    }
    return @out;
}

# Usage     : my @paths = compare_targets($plan_a, $plan_b)
# Purpose   : The non-shared Target Files both plans name.
# Returns   : Sorted list; empty when the plans are disjoint.
sub compare_targets
{
    my ( $pa, $pb ) = @_;
    my %in_b = map { $_ => 1 } targets( $pb, 'code' );
    my %seen;
    my @both = sort grep { $in_b{$_} && !$seen{$_}++ } targets( $pa, 'code' );
    return @both;
}

# Usage     : my @files = member_files($group_file)
# Purpose   : The group's members still in current/.
# Returns   : List of paths.
sub member_files
{
    my ($gf) = @_;
    my @out;
    foreach my $m ( AAPP::State::group_members($gf) ) {
        my $num = $m =~ s/^P-//r;
        push @out, sort glob( AAPP::State::plans_root() . "/current/P$num-*.md" );
    }
    return @out;
}

# Usage     : my @files = inflight([$except])
# Purpose   : Every plan in current/ in ⚡ In Development (mini plans included).
# Returns   : List of paths.
sub inflight
{
    my ($except) = @_;
    return grep { ( !defined $except || !same_file( $_, $except ) ) && ( AAPP::Config::plan_status_slug($_) // '' ) eq 'in-development' } current_files();
}

# Usage     : my $state = conflict_state($plan_file)
# Purpose   : 'done' for an archived or ✅ plan, else its status slug.
# Returns   : The slug, or ''.
sub conflict_state
{
    my ($pf) = @_;
    if ( $pf =~ m{/done/} || AAPP::Config::plan_status_text($pf) =~ /^✅/ ) {
        return 'done';
    }
    return AAPP::Config::plan_status_slug($pf) // '';
}

# Usage     : my @waves = waves($group_file)
# Purpose   : The group's pending members in waves: each wave pairwise disjoint, wave 1 also disjoint
#             from every ⚡ plan; members placed in listed order into the first wave they fit.
# Returns   : (\@inflight, \@waves, \@held): waves of plan files; held entries [id, wave, target, other id].
sub waves
{
    my ($gf) = @_;
    my @fly = inflight($gf);
    my @pending = grep { my $s = conflict_state($_); $s ne 'done' && $s ne 'in-development' } member_files($gf);
    my ( @waves, @held );
    foreach my $m (@pending) {
        my ( $w, $why ) = ( 0, undef );
        while (1) {
            my @against = ( $w == 0 ? @fly : (), @{ $waves[$w] // [] } );
            my $hit;
            foreach my $o (@against) {
                my @col = compare_targets( $m, $o );
                if (@col) {
                    $why //= [ $col[0], id_of($o) ];
                    $hit = 1;
                    last;
                }
            }
            if ( !$hit ) {
                push @{ $waves[$w] }, $m;
                push @held, [ id_of($m), $w + 1, @{$why} ] if defined $why;
                last;
            }
            $w++;
        }
    }
    return ( \@fly, \@waves, \@held );
}

# ------------------------------------------------------------------------------
# Hook payloads
# ------------------------------------------------------------------------------

# Usage     : my $json = hook_data(plan_id => AAPP::JSON::json_str('P-1'), ...)
# Purpose   : A hook's payload object, its members written '"key": value', in the order given; the
#             values are JSON already.
# Returns   : The JSON text.
sub hook_data
{
    my (@pairs) = @_;
    my @members;
    while ( @pairs >= 2 ) {
        my $key   = shift(@pairs);
        my $value = shift(@pairs);
        push @members, AAPP::JSON::json_str($key) . ": $value";
    }
    return '{' . join( ', ', @members ) . '}';
}

# Usage     : my $json = hook_list(@texts)
# Purpose   : A list of strings for a hook's payload.
# Returns   : The JSON text ('["a", "b"]').
sub hook_list
{
    my (@texts) = @_;
    return '[' . join( ', ', map { AAPP::JSON::json_str($_) } @texts ) . ']';
}

# Usage     : my $rc = hook($event, $json)
# Purpose   : Dispatches a lifecycle hook.
# Returns   : RETURN_OK, or RETURN_FAIL when a gate or handler refused.
sub hook
{
    my ( $event, $json ) = @_;
    require AAPP::HookDispatcher;
    return AAPP::HookDispatcher::dispatch_hook( $event, $json ) == 0 ? RETURN_OK : RETURN_FAIL;
}

# Usage     : my $json = gate_data($plan_file, $plan_id)
# Purpose   : The payload of the pre-freeze, pre-start and on-start gates.
# Returns   : The JSON text.
sub gate_data
{
    my ( $pf, $pid, @extra ) = @_;
    return hook_data(
        plan_id      => AAPP::JSON::json_str($pid),
        plan_file    => AAPP::JSON::json_str($pf),
        target_files => hook_list( AAPP::State::plan_target_paths($pf) ),
        @extra
    );
}

# ------------------------------------------------------------------------------
# Plan worktrees: `start` and `freeze-start` create the plan's branch and worktree, all or nothing.
# ------------------------------------------------------------------------------

# Usage     : my ($rc, $wt) = wt_tokens('Start Refusal', @args)
# Purpose   : Reads [worktree <path>] [branch <name>]; a plan worktree is made when a path is given or
#             aapp.planWorktrees is on.
# Returns   : (RETURN_OK, {req_path, req_branch, mode}); (RETURN_FAIL) after an [ ERROR ] line.
sub wt_tokens
{
    my ( $label, @args ) = @_;
    my %wt = ( req_path => '', req_branch => '', mode => 0 );
    while (@args) {
        my $t = shift(@args);
        if ( $t eq 'worktree' || $t eq 'branch' ) {
            if ( !@args ) {
                AAPP::Logger::print_msg( 'ERROR', "[$label] '$t' needs a " . ( $t eq 'worktree' ? 'path' : 'name' ) . '.' );
                return (RETURN_FAIL);
            }
            $wt{ $t eq 'worktree' ? 'req_path' : 'req_branch' } = shift(@args);
        } else {
            AAPP::Logger::print_msg( 'ERROR', "[$label] Unknown token '$t'. Usage: <id> [worktree <path> [branch <name>]]" );
            return (RETURN_FAIL);
        }
    }
    if ( $wt{req_path} ne '' || ( AAPP::Config::get('aapp.planWorktrees') // '' ) eq 'on' ) {
        $wt{mode} = 1;
    } elsif ( $wt{req_branch} ne '' ) {
        AAPP::Logger::print_msg( 'ERROR', "[$label] 'branch' needs a plan worktree: set aapp.planWorktrees on, or add 'worktree <path>'." );
        return (RETURN_FAIL);
    }
    return ( RETURN_OK, \%wt );
}

# Usage     : my $rc = wt_prepare($plan_file, 'P-12', 'Start', $wt)
# Purpose   : The branch and path from aapp.planBranch / aapp.planWorktreePath (or the tokens), and the
#             base: a member's group feature branch, else the development branch, else the default
#             branch. Refuses an existing branch or path. Fills branch, path, base_name, base_ref, base_sha.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub wt_prepare
{
    my ( $pf, $pid, $label, $wt ) = @_;
    my $prim = AAPP::Paths::resolve()->{primary_root};
    my $num  = $pid =~ s/^P-//r;
    my $slug = File::Basename::basename( $pf, '.md' ) =~ s/^P\Q$num\E-//r;
    my $repo = File::Basename::basename($prim);
    my $tpl_b = AAPP::Config::get('aapp.planBranch')       // DEFAULT_PLAN_BRANCH;
    my $tpl_p = AAPP::Config::get('aapp.planWorktreePath') // DEFAULT_PLAN_WORKTREE;
    $wt->{branch} = $wt->{req_branch} ne '' ? $wt->{req_branch} : render_template( $tpl_b, $pid, $slug, $repo );
    $wt->{path} = AAPP::Paths::abs_path( $wt->{req_path} ne '' ? $wt->{req_path} : render_template( $tpl_p, $pid, $slug, $repo ), $prim );
    my ($valid) = AAPP::Paths::git_capture( 'check-ref-format', '--branch', $wt->{branch} );
    if ( !$valid ) {
        AAPP::Logger::print_msg( 'ERROR', "[$label] '$wt->{branch}' is not a valid branch name (aapp.planBranch or 'branch')." );
        return RETURN_FAIL;
    }
    if ( ( AAPP::Paths::git_capture( 'show-ref', '--verify', '--quiet', "refs/heads/$wt->{branch}" ) )[0] ) {
        AAPP::Logger::print_msg( 'ERROR', "[$label] Branch '$wt->{branch}' already exists; a plan worktree never reuses a branch." );
        return RETURN_FAIL;
    }
    if ( -e $wt->{path} ) {
        AAPP::Logger::print_msg( 'ERROR', "[$label] Path '$wt->{path}' already exists; a plan worktree never reuses a path." );
        return RETURN_FAIL;
    }
    my $grp  = AAPP::State::plan_field( $pf, 'Group' ) // '';
    my $base = '';
    if ( $grp ne '' ) {
        my $gf = plan_file( $grp, 'start' );
        if ( !defined $gf ) {
            return RETURN_FAIL;
        }
        $base = AAPP::State::plan_field( $gf, 'Feature Branch' ) // '';
    } else {
        $base = AAPP::State::dev_branch() // '';
        if ( $base eq '' ) {
            my ( $ok, $head ) = AAPP::Paths::git_capture( 'symbolic-ref', '-q', '--short', 'refs/remotes/origin/HEAD' );
            chomp $head;
            if ( $ok && $head ne '' ) {
                $base = $head =~ s{^origin/}{}r;
            } elsif ( defined AAPP::State::branch_ref('main') ) {
                $base = 'main';
            } elsif ( defined AAPP::State::branch_ref('master') ) {
                $base = 'master';
            }
        }
    }
    $wt->{base_name} = $base;
    $wt->{base_ref}  = $base ne '' ? AAPP::State::branch_ref($base) : undef;
    if ( !defined $wt->{base_ref} ) {
        my $cands = AAPP::Config::get('aapp.devBranch') // 'develop dev development';
        AAPP::Logger::print_msg( 'ERROR', "[$label] No base branch: none of aapp.devBranch ($cands) exists, and no default branch (origin/HEAD, main, master)." );
        return RETURN_FAIL;
    }
    $wt->{base_sha} = short_sha( $wt->{base_ref} );
    return defined $wt->{base_sha} ? RETURN_OK : RETURN_FAIL;
}

# Usage     : my $sha = short_sha('develop')
# Purpose   : A ref's abbreviated commit id.
# Returns   : The id, or undef when the ref does not resolve.
sub short_sha
{
    my ( $ref, $dir ) = @_;
    my ( $ok, $sha ) = AAPP::Paths::git_capture( defined $dir ? ( '-C', $dir ) : (), 'rev-parse', '--short', $ref );
    chomp $sha;
    return $ok && $sha ne '' ? $sha : undef;
}

# Usage     : my $sha = full_sha('develop')
# Purpose   : A ref's full commit id.
# Returns   : The id, or undef when the ref does not resolve.
sub full_sha
{
    my ( $ref, $dir ) = @_;
    my ( $ok, $sha ) = AAPP::Paths::git_capture( defined $dir ? ( '-C', $dir ) : (), 'rev-parse', $ref );
    chomp $sha;
    return $ok && $sha ne '' ? $sha : undef;
}

# Usage     : if ( git_ok('merge-base', '--is-ancestor', $a, $b) ) { ... }
# Purpose   : Whether a git command exits 0.
# Returns   : 1 or 0.
sub git_ok
{
    my (@args) = @_;
    my ($ok) = AAPP::Paths::git_capture(@args);
    return $ok ? 1 : 0;
}

# Usage     : my $text = git_out('status', '--porcelain')
# Purpose   : A git command's output, without its last newline.
# Returns   : The text ('' when it failed).
sub git_out
{
    my (@args) = @_;
    my ( undef, $out ) = AAPP::Paths::git_capture(@args);
    $out //= '';
    $out =~ s/\n\z//;
    return $out;
}

# Usage     : my $rc = wt_create('P-12', 'Start', $wt)
# Purpose   : The worktree (no upstream), the kit links, and the plan bound in its buffer.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub wt_create
{
    my ( $pid, $label, $wt ) = @_;
    if ( !git_ok( 'worktree', 'add', '-q', '--no-track', '-b', $wt->{branch}, $wt->{path}, $wt->{base_ref} ) ) {
        AAPP::Logger::print_msg( 'ERROR', "[$label] git worktree add failed for '$wt->{path}'." );
        return RETURN_FAIL;
    }
    $wt->{created} = 1;
    if ( link_kit( $wt->{path}, $label, $wt->{base_name} ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $buf = buffer_of( $wt->{path} );
    if ( !defined $buf ) {
        return RETURN_FAIL;
    }
    return write_active_buffer( $pid, $buf );
}

# Usage     : my $rc = wt_locate('P-12', $wt)
# Purpose   : Reads back where the plan's worktree is after on-start (a hook may move or rename it).
# Returns   : RETURN_OK with path and branch set; RETURN_FAIL when no worktree holds the plan.
sub wt_locate
{
    my ( $pid, $wt ) = @_;
    my $holder = holding_worktree($pid);
    if ( !defined $holder ) {
        return RETURN_FAIL;
    }
    my ( $ok, $out ) = AAPP::Paths::git_capture( 'worktree', 'list', '--porcelain' );
    my $cur = '';
    foreach my $line ( split( /\n/, $out // '' ) ) {
        if ( $line =~ /^worktree (.*)$/ ) {
            $cur = $1;
        } elsif ( $line =~ m{^branch refs/heads/(.*)$} && $cur eq $holder ) {
            ( $wt->{path}, $wt->{branch} ) = ( $holder, $1 );
            return RETURN_OK;
        }
    }
    return RETURN_FAIL;
}

# Usage     : my $rc = wt_fail('Start', 'an on-start hook refused', $wt)
# Purpose   : Removes what this start made (worktree, links, branch, buffer) and puts the plan file back.
# Returns   : RETURN_FAIL, after the [ ERROR ] line.
sub wt_fail
{
    my ( $label, $what, $wt ) = @_;
    AAPP::Logger::print_msg( 'ERROR', "[$label] $what; rolled back: no worktree, branch or plan change is left." );
    if ( $wt->{created} ) {
        wt_locate( $wt->{id}, $wt );
        if ( !git_ok( 'worktree', 'remove', '--force', $wt->{path} ) ) {
            AAPP::Logger::print_msg( 'WARN', "Could not remove the worktree '$wt->{path}'; remove it with 'git worktree remove --force $wt->{path}'." );
        }
        if ( !git_ok( 'branch', '-D', $wt->{branch} ) ) {
            AAPP::Logger::print_msg( 'WARN', "Could not delete branch '$wt->{branch}'; delete it with 'git branch -D $wt->{branch}'." );
        }
    }
    my $plans = AAPP::State::plans_root();
    if ( !git_ok( '-C', $plans, 'reset', '-q', '--', 'current/' . File::Basename::basename( $wt->{plan_file} ) ) ) {
        AAPP::Logger::print_msg( 'WARN', "Could not unstage the plan in .plans; check 'git -C .plans status'." );
    }
    restore_file( $wt->{plan_file}, $wt->{snap} );
    return RETURN_FAIL;
}

# Usage     : my $bytes = snapshot($file)
# Purpose   : A file's content, to put back after a failed step.
# Returns   : The bytes, or undef when the file cannot be read.
sub snapshot
{
    my ($file) = @_;
    open( my $in, '<:raw', $file ) or return;
    my $bytes = do { local $/; <$in> };
    close($in);
    return $bytes;
}

# Usage     : my $rc = restore_file($file, $bytes)
# Purpose   : Writes a snapshot back.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub restore_file
{
    my ( $file, $bytes ) = @_;
    if ( !defined $bytes ) {
        return RETURN_ERROR;
    }
    File::Path::make_path( File::Basename::dirname($file), { error => \my $err } );
    open( my $out, '>:raw', $file ) or return RETURN_ERROR;
    print {$out} $bytes;
    close($out);
    AAPP::State::forget($file);
    return RETURN_OK;
}

# Usage     : session($plan_file, 'P-12', $worktree, $branch)
# Purpose   : aapp.planSession, run detached in the worktree and never waited on (placeholders
#             shell-quoted); without it, the 'cd' to go on. A launch failure only warns.
# Returns   : RETURN_OK.
sub session
{
    my ( $pf, $pid, $wt, $branch ) = @_;
    my $tpl = AAPP::Config::get('aapp.planSession') // '';
    if ( $tpl eq '' ) {
        say_line("   Next         : cd $wt");
        return RETURN_OK;
    }
    my $b    = File::Basename::basename($pf);
    my $num  = $pid =~ s/^P-//r;
    my $slug = ( $b =~ s/\.md$//r ) =~ s/^P\Q$num\E-//r;
    my %val  = ( path => $wt, id => "P$num", branch => $branch, slug => $slug, plan_file => ".plans/current/$b" );
    my $cmd  = $tpl =~ s/\{(path|id|branch|slug|plan_file)\}/_shell_quote($val{$1})/ger;
    my ($first) = $tpl =~ /^([^\s;]*)/;
    if ( system( 'sh', '-c', 'command -v "$1" >/dev/null 2>&1', 'sh', $first ) != 0 ) {
        AAPP::Logger::print_msg( 'WARN', "[Session] aapp.planSession: '$first' not found; the plan has started. Next: cd $wt" );
        return RETURN_OK;
    }
    my $log = git_out( '-C', $wt, 'rev-parse', '--git-path', 'aapp_session.log' );
    $log = "$wt/$log" if $log !~ m{^/};
    my $child = fork();
    if ( !defined $child ) {
        AAPP::Logger::print_msg( 'WARN', "[Session] aapp.planSession could not be launched; the plan has started. Next: cd $wt" );
        return RETURN_OK;
    }
    if ( $child == 0 ) {
        # A grandchild runs the session, so nothing waits on it and no zombie is left.
        POSIX::_exit(0) if fork();
        chdir($wt) or POSIX::_exit(1);
        @ENV{qw(AAPP_PLAN_ID AAPP_WORKTREE AAPP_BRANCH AAPP_SLUG AAPP_PLAN_FILE)} = ( $pid, $wt, $branch, $slug, ".plans/current/$b" );
        open( STDIN, '<', File::Spec->devnull );
        open( STDOUT, '>>', $log );
        open( STDERR, '>&', \*STDOUT );
        POSIX::setsid();
        exec( 'bash', '-c', $cmd ) or POSIX::_exit(127);
    }
    waitpid( $child, 0 );
    AAPP::Logger::print_msg( 'NOTICE', "🖥️  [Session] Opened via aapp.planSession in $wt (log: $log)." );
    return RETURN_OK;
}

# Usage     : my $q = _shell_quote($text)
# Purpose   : A text as one shell word.
# Returns   : The quoted text.
sub _shell_quote
{
    my ($s) = @_;
    if ( $s =~ m{^[A-Za-z0-9_./:=@%+,-]+$} ) {
        return $s;
    }
    return "'" . ( $s =~ s/'/'\\''/gr ) . "'";
}

# Usage     : member_guide($plan_file)
# Purpose   : A group member's start points its agent at the whole group plan.
# Returns   : 1.
sub member_guide
{
    my ($pf) = @_;
    my $grp = AAPP::State::plan_field( $pf, 'Group' ) // '';
    my $gf  = $grp ne '' ? member_file($grp) : undef;
    if ( defined $gf ) {
        say_line( "   Guide        : member of group $grp: read the whole group plan (§1 Goal, §2 Shared Decisions, ## Architecture & Codemap) in .plans/current/"
                . File::Basename::basename($gf) . ' before coding.' );
    }
    return 1;
}

# Usage     : my $rc = start_in_worktree($plan_file, 'P-12', 'Start', $log_line, $subject, $freeze, $wt)
# Purpose   : The worktree path of `start` / `freeze-start`: worktree, on-start, the recorded Base,
#             Worktree and Status, the commit, the observers. Any failure from the worktree on rolls
#             everything back.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub start_in_worktree
{
    my ( $pf, $pid, $label, $log_line, $subject, $freeze, $wt ) = @_;
    if ( wt_prepare( $pf, $pid, $label, $wt ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $prim = AAPP::Paths::resolve()->{primary_root};
    if ( git_out( '-C', $prim, 'status', '--porcelain' ) ne '' ) {
        AAPP::Logger::print_msg( 'INFO', "[$label] Uncommitted changes stay in the primary checkout; the plan worktree starts from $wt->{base_name}." );
    }
    @{$wt}{qw(plan_file id created snap)} = ( $pf, $pid, 0, snapshot($pf) );
    if ( !defined $wt->{snap} ) {
        return RETURN_ERROR;
    }
    if ( wt_create( $pid, $label, $wt ) != RETURN_OK ) {
        return wt_fail( $label, 'the plan worktree could not be set up', $wt );
    }
    my $data = gate_data( $pf, $pid, worktree => AAPP::JSON::json_str( $wt->{path} ), branch => AAPP::JSON::json_str( $wt->{branch} ) );
    if ( hook( 'on-start', $data ) != RETURN_OK ) {
        return wt_fail( $label, 'an on-start hook refused', $wt );
    }
    if ( wt_locate( $pid, $wt ) != RETURN_OK ) {
        return wt_fail( $label, 'the plan worktree was not found after on-start', $wt );
    }
    my $prim_p = Cwd::abs_path($prim);
    my $wt_p   = Cwd::abs_path( $wt->{path} );
    if ( !defined $prim_p || !defined $wt_p ) {
        return wt_fail( $label, 'the plan worktree path could not be resolved', $wt );
    }
    my $rel = AAPP::Paths::rel_path( $prim_p, $wt_p );
    if ( write_plan_base( $pf, "`$wt->{base_sha}` ($wt->{base_name})" ) != RETURN_OK ) {
        return wt_fail( $label, 'Base could not be recorded', $wt );
    }
    if ( write_plan_worktree( $pf, "$rel ($wt->{branch})" ) != RETURN_OK ) {
        return wt_fail( $label, 'Worktree could not be recorded', $wt );
    }
    if ( set_status( $pf, 'in-development' ) != RETURN_OK ) {
        return wt_fail( $label, 'Status could not be recorded', $wt );
    }
    lock_marked($pf);
    change_log_add( $pf, $log_line );
    require AAPP::CommitEngine;
    if ( AAPP::CommitEngine::plans_commit( $subject, 'current/' . File::Basename::basename($pf) ) != RETURN_OK ) {
        return wt_fail( $label, 'the start commit failed', $wt );
    }
    my $rel_pf = 'current/' . File::Basename::basename($pf);
    if ($freeze) {
        hook( 'post-freeze', hook_data( command => '"plan"', event => '"freeze"', plan_id => AAPP::JSON::json_str($pid), plan_file => AAPP::JSON::json_str($rel_pf) ) );
        my ( undef, $cl ) = AAPP::State::plan_changelog_decl($pf);
        AAPP::Logger::log_event( 'freeze', 'freeze', { id => $pid, kind => 'plan', target_files => [ AAPP::State::plan_target_paths($pf) ], changelog => $cl // '' } );
    }
    hook( 'post-start', hook_data( command => '"plan"', event => '"start"', plan_id => AAPP::JSON::json_str($pid), plan_file => AAPP::JSON::json_str($rel_pf),
        worktree => AAPP::JSON::json_str($wt_p), branch => AAPP::JSON::json_str( $wt->{branch} ) ) );
    AAPP::Logger::log_event( 'start', 'start', {
        id => $pid, kind => 'plan', worktree => $rel, branch => $wt->{branch}, base_sha => $wt->{base_sha}, base_branch => $wt->{base_name},
        group => AAPP::State::plan_field( $pf, 'Group' ) // '', restarted => 0 } );
    AAPP::Logger::print_msg( 'NOTICE', "⚡ [$label] Plan '$pid' activated into ⚡ In Development in its own worktree." );
    say_line( "   Worktree     : $wt_p", "   Branch       : $wt->{branch} (from $wt->{base_name} `$wt->{base_sha}`, no upstream)" );
    member_guide($pf);
    session( $pf, $pid, $wt_p, $wt->{branch} );
    return RETURN_OK;
}

# ------------------------------------------------------------------------------
# Groups: start and done
# ------------------------------------------------------------------------------

# Usage     : my $rc = group_start($group_file, @args)
# Purpose   : Cuts 'feature/<slug>' from the parent (default: the development branch), records Base and
#             Feature Branch, greenlights the amendments member and starts it in its own worktree. A
#             group writes no code: no worktree, no buffer. Groups do not nest.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub group_start
{
    my ( $gf, @args ) = @_;
    my $parent = '';
    while (@args) {
        my $t = shift(@args);
        if ( $t ne 'base' ) {
            AAPP::Logger::print_msg( 'ERROR', "[Start Refusal] Unknown token '$t'. Usage: <group> [base <branch>]" );
            return RETURN_FAIL;
        }
        if ( !@args ) {
            AAPP::Logger::print_msg( 'ERROR', "[Start Refusal] 'base' needs a branch." );
            return RETURN_FAIL;
        }
        $parent = shift(@args);
    }
    my $gid = id_of($gf);
    if ( ( AAPP::Config::plan_status_slug($gf) // '' ) ne 'frozen' ) {
        AAPP::Logger::print_msg( 'ERROR', "[Start Refusal] Group $gid is not 🔷 Frozen; freeze it first." );
        return RETURN_FAIL;
    }
    $parent = AAPP::State::dev_branch() // '' if $parent eq '';
    my $ref = $parent ne '' ? AAPP::State::branch_ref($parent) : undef;
    if ( !defined $ref ) {
        AAPP::Logger::print_msg( 'ERROR', "[Start Refusal] No branch '" . ( $parent ne '' ? $parent : '<development branch>' ) . "' to start group $gid from." );
        return RETURN_FAIL;
    }
    my $owner = group_owning_branch($parent);
    if ( defined $owner ) {
        AAPP::Logger::print_msg( 'ERROR', "[Start Refusal] '$parent' is the feature branch of group $owner; groups do not nest." );
        return RETURN_FAIL;
    }
    my $num  = $gid =~ s/^P-//r;
    my $slug = File::Basename::basename( $gf, '.md' ) =~ s/^P\Q$num\E-//r;
    my $fb   = "feature/$slug";
    if ( git_ok( 'show-ref', '--verify', '--quiet', "refs/heads/$fb" ) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Start Refusal] Branch '$fb' already exists; a group never reuses a branch." );
        return RETURN_FAIL;
    }
    my $sha = short_sha($ref);
    if ( !defined $sha || !git_ok( 'branch', '--no-track', $fb, $ref ) ) {
        return RETURN_FAIL;
    }
    write_plan_base( $gf, "`$sha` ($parent)" );
    write_plan_field( $gf, 'Feature Branch', $fb, 'Base' );
    if ( set_status( $gf, 'in-development' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    change_log_add( $gf, "Group started: `$fb` from `$parent`." );
    if ( ledger_ensure($gf) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my @paths = ( 'current/' . File::Basename::basename($gf) );
    require AAPP::CommitEngine;
    if ( AAPP::CommitEngine::plans_commit( "plan(start): start group $gid on $fb", @paths ) != RETURN_OK ) {
        git_ok( 'branch', '-D', $fb );
        return RETURN_FAIL;
    }
    AAPP::Logger::print_msg( 'NOTICE', "🧩 [Start] Group $gid started: $fb from $parent ($sha)." );
    say_line("   Members start from $fb; 'aapp plan done $gid' merges it into $parent.");
    AAPP::Logger::log_event( 'start', 'start', { id => $gid, kind => 'group', worktree => '', branch => $fb, base_sha => $sha, base_branch => $parent,
        group => '', restarted => 0 } );
    return RETURN_OK;
}

# Usage     : my $rc = group_stamp($group_file)
# Purpose   : Base lines for the group's sections without one, from ARCHITECTURE.md on the group's
#             parent branch (the development branch before start) and from .agents/CODEMAP.md as it is now.
# Returns   : RETURN_OK, or RETURN_FAIL.
sub group_stamp
{
    my ($gf) = @_;
    require AAPP::GroupDocs;
    my $parent = AAPP::State::plan_base_branch($gf) // AAPP::State::dev_branch() // '';
    my $ref    = $parent ne '' ? AAPP::State::branch_ref($parent) : undef;
    my ( $fh, $arch ) = File::Temp::tempfile( 'aapp-arch-XXXXXX', TMPDIR => 1 );
    if ( defined $ref ) {
        my ( $ok, $text ) = AAPP::Paths::git_capture( 'show', "$ref:ARCHITECTURE.md" );
        print {$fh} $text if $ok;
    }
    close($fh);
    my $rc = AAPP::GroupDocs::group_docs_stamp( $gf, 'ARCHITECTURE.md', $arch );
    unlink($arch);
    if ( $rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $map = AAPP::Paths::resolve()->{primary_root} . '/.agents/CODEMAP.md';
    return AAPP::GroupDocs::group_docs_stamp( $gf, '.agents/CODEMAP.md', -f $map ? $map : File::Spec->devnull ) == RETURN_OK ? RETURN_OK : RETURN_FAIL;
}

# Usage     : my $rc = group_done_prepare($group_file, 'P-9')
# Purpose   : The checks before a group's `done`: every member archived, every section applying to the
#             parent's ARCHITECTURE.md and to CODEMAP.md (dry runs), the parent merged in. Then the
#             feature branch in .workspace/P<n>, recorded as the group's Worktree and bound there.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line, the branches unchanged.
sub group_done_prepare
{
    my ( $gf, $gid ) = @_;
    require AAPP::GroupDocs;
    my @open = grep { defined member_file($_) } AAPP::State::group_members($gf);
    if (@open) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Group $gid has members not archived: @open. Archive them first ('aapp plan done <id>')." );
        return RETURN_FAIL;
    }
    my $fb     = AAPP::State::plan_field( $gf, 'Feature Branch' ) // '';
    my $parent = AAPP::State::integrate_target($gf);
    my $pref   = defined $parent ? AAPP::State::branch_ref($parent) : undef;
    if ( $fb eq '' || !git_ok( 'show-ref', '--verify', '--quiet', "refs/heads/$fb" ) || !defined $pref ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Group $gid: feature branch '$fb' or parent '" . ( $parent // '?' ) . "' not found." );
        return RETURN_FAIL;
    }
    my $tmp = File::Temp::tempdir( 'aapp-group-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    my ( $ok, $arch ) = AAPP::Paths::git_capture( 'show', "$pref:ARCHITECTURE.md" );
    _write_raw( "$tmp/arch", $ok ? $arch : '' );
    my $map = AAPP::Paths::resolve()->{primary_root} . '/.agents/CODEMAP.md';
    _write_raw( "$tmp/map", -f $map ? snapshot($map) : '' );
    my $arch_rc = AAPP::GroupDocs::group_docs_check( $gf, 'ARCHITECTURE.md', "$tmp/arch" );
    my $map_rc  = $arch_rc == RETURN_OK ? AAPP::GroupDocs::group_docs_check( $gf, '.agents/CODEMAP.md', "$tmp/map" ) : RETURN_FAIL;
    File::Path::remove_tree($tmp);
    if ( $arch_rc != RETURN_OK || $map_rc != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $prim   = AAPP::Paths::resolve()->{primary_root};
    my $wt_rel = '.workspace/P' . ( $gid =~ s/^P-//r );
    my $wt     = "$prim/$wt_rel";
    if ( -d $wt ) {
        if ( git_out( '-C', $wt, 'rev-parse', '--abbrev-ref', 'HEAD' ) ne $fb ) {
            AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] $wt_rel exists and is not on '$fb'." );
            return RETURN_FAIL;
        }
    } else {
        if ( !git_ok( 'worktree', 'add', '-q', $wt, $fb ) ) {
            AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] git worktree add failed for '$wt_rel'." );
            return RETURN_FAIL;
        }
        if ( link_kit( $wt, 'Done Refusal', $fb ) != RETURN_OK ) {
            drop_worktree($wt);
            return RETURN_FAIL;
        }
    }
    if ( !git_ok( 'merge-base', '--is-ancestor', $pref, $fb ) ) {
        if ( _merge_in( $wt, $pref ) != RETURN_OK ) {
            drop_worktree($wt);
            AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] '$parent' does not merge cleanly into '$fb'; resolve it on the feature branch (a group-caused fix), then run 'aapp plan done $gid' again." );
            return RETURN_FAIL;
        }
        AAPP::Logger::print_msg( 'NOTICE', "🔀 [Done] Merged '$parent' into '$fb'." );
    }
    if ( write_plan_field( $gf, 'Worktree', "$wt_rel ($fb)", 'Feature Branch' ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my $buf = buffer_of($wt);
    return defined $buf ? write_active_buffer( $gid, $buf ) : RETURN_FAIL;
}

# Usage     : _write_raw($file, $bytes)
# Purpose   : Writes bytes to a file.
# Returns   : 1, or 0 when it cannot be written.
sub _write_raw
{
    my ( $file, $bytes ) = @_;
    open( my $out, '>:raw', $file ) or return 0;
    print {$out} $bytes // '';
    close($out);
    return 1;
}

# Usage     : my $rc = group_done_docs($group_file, 'P-9')
# Purpose   : After the gate: the group's ARCHITECTURE.md sections and its changelog entry, committed in
#             its worktree as the group's recorded commit. A refusal restores the worktree.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line, nothing archived.
sub group_done_docs
{
    my ( $gf, $gid ) = @_;
    require AAPP::GroupDocs;
    require AAPP::HookDispatcher;
    my $wt_rel = '.workspace/P' . ( $gid =~ s/^P-//r );
    my $wt     = AAPP::Paths::resolve()->{primary_root} . "/$wt_rel";
    my ( $rc, $report ) = AAPP::GroupDocs::group_docs_apply( $gf, 'ARCHITECTURE.md', "$wt/ARCHITECTURE.md" );
    my $ok = $rc == RETURN_OK;
    if ($ok) {
        say_line( map {"   ARCHITECTURE.md $_"} @{$report} );
        my $here = Cwd::getcwd();
        chdir($wt);
        my ($synced) = bash_call( 'commit', 'changelog_sync_plan_entry', $gf, $gid );
        $ok = $synced == RETURN_OK;
        if ($ok) {
            git_ok( 'add', 'ARCHITECTURE.md' ) if -f 'ARCHITECTURE.md';
            git_ok( 'add', 'CHANGELOG.md' )    if -f 'CHANGELOG.md';
            if ( !git_ok( 'diff', '--cached', '--quiet' ) ) {
                $ok = system( AAPP::HookDispatcher::aapp_command(), 'commit', "docs: group $gid architecture and changelog" ) == 0;
            }
        }
        chdir($here);
    }
    if ( !$ok ) {
        if ( !git_ok( '-C', $wt, 'reset', '-q', '--hard', 'HEAD' ) ) {
            AAPP::Logger::print_msg( 'WARN', "[Done] Could not restore $wt_rel; run 'git -C $wt_rel reset --hard HEAD'." );
        }
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Could not commit the group's ARCHITECTURE.md and changelog in $wt_rel; nothing archived. Run 'aapp plan done $gid' again once the cause is fixed." );
        return RETURN_FAIL;
    }
    AAPP::State::forget($gf);
    return RETURN_OK;
}

# Usage     : my $rc = group_done_codemap($group_file, 'P-9')
# Purpose   : After the merge, the group's CODEMAP.md sections land in .agents in one commit.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub group_done_codemap
{
    my ( $gf, $gid ) = @_;
    require AAPP::GroupDocs;
    my $agents = AAPP::Paths::resolve()->{primary_root} . '/.agents';
    my ( $rc, $report ) = AAPP::GroupDocs::group_docs_apply( $gf, '.agents/CODEMAP.md', "$agents/CODEMAP.md" );
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done] $gid is merged, but its CODEMAP.md sections did not apply; update .agents/CODEMAP.md by hand." );
        return RETURN_FAIL;
    }
    if ( !@{$report} ) {
        return RETURN_OK;
    }
    say_line( map {"   .agents/CODEMAP.md $_"} @{$report} );
    if ( !git_ok( '-C', $agents, 'add', 'CODEMAP.md' ) || !git_ok( '-C', $agents, 'commit', '-q', '-m', "rules(agents): codemap sections of group $gid" ) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done] Could not commit .agents/CODEMAP.md for $gid; commit it by hand." );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

# Usage     : my $rc = member_group_check($plan_file, 'Start Refusal', $in_worktree)
# Purpose   : A group member starts only in a plan worktree, once its group is ⚡ In Development.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub member_group_check
{
    my ( $pf, $label, $wt_mode ) = @_;
    my $grp = AAPP::State::plan_field( $pf, 'Group' ) // '';
    if ( $grp eq '' ) {
        return RETURN_OK;
    }
    my $gf = plan_file( $grp, 'start' );
    if ( !defined $gf ) {
        return RETURN_FAIL;
    }
    if ( ( AAPP::Config::plan_status_slug($gf) // '' ) ne 'in-development' ) {
        AAPP::Logger::print_msg( 'ERROR', "[$label] Its group $grp is not ⚡ In Development; start the group first ('aapp plan start $grp')." );
        return RETURN_FAIL;
    }
    if ( !$wt_mode ) {
        AAPP::Logger::print_msg( 'ERROR', "[$label] A member of group $grp needs a plan worktree: set aapp.planWorktrees on, or add 'worktree <path>'." );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

# ------------------------------------------------------------------------------
# Integration on `done`: squash / fast-forward / on-integrate, every check before the archive.
# ------------------------------------------------------------------------------

# Usage     : my ($rc, $ig) = ig_tokens(@args)
# Purpose   : Reads [integrate [squash|ff|hook] [target <b>] [no-cleanup] [force-cleanup]
#             [override-hotfix-cap]] | [no-integrate].
# Returns   : (RETURN_OK, \%ig); (RETURN_FAIL) after an [ ERROR ] line.
sub ig_tokens
{
    my (@args) = @_;
    my %ig = ( req => 0, no => 0, strategy => '', target => '', noclean => 0, forceclean => 0, override_cap => 0, do => 0, mode => '', already => 0 );
    my %flag = ( 'no-integrate' => 'no', 'no-cleanup' => 'noclean', 'force-cleanup' => 'forceclean', 'override-hotfix-cap' => 'override_cap' );
    while (@args) {
        my $t = shift(@args);
        if ( $t eq 'integrate' ) {
            $ig{req} = 1;
        } elsif ( $t eq 'squash' || $t eq 'ff' || $t eq 'hook' ) {
            @ig{qw(strategy req)} = ( $t, 1 );
        } elsif ( $t eq 'target' ) {
            if ( !@args ) {
                AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] 'target' needs a branch." );
                return (RETURN_FAIL);
            }
            @ig{qw(target req)} = ( shift(@args), 1 );
        } elsif ( exists $flag{$t} ) {
            $ig{ $flag{$t} } = 1;
        } else {
            AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Unknown token '$t'. Usage: aapp plan done <id> [integrate [squash|ff|hook] [target <branch>] [no-cleanup] [force-cleanup] [override-hotfix-cap] | no-integrate]" );
            return (RETURN_FAIL);
        }
    }
    if ( $ig{no} && $ig{req} ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] 'no-integrate' cannot be combined with integration tokens." );
        return (RETURN_FAIL);
    }
    return ( RETURN_OK, \%ig );
}

# Usage     : my $rc = ig_decide($plan_file, $ig)
# Purpose   : Whether this `done` integrates, and how. Only a plan with its own worktree integrates.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub ig_decide
{
    my ( $pf, $ig ) = @_;
    @{$ig}{qw(do mode)} = ( 0, '' );
    my $cfg = AAPP::Config::get('aapp.integrate') // DEFAULT_INTEGRATE;
    if ( !$INTEGRATE_MODES{$cfg} ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] aapp.integrate is '$cfg'; use squash, ff, hook or manual." );
        return RETURN_FAIL;
    }
    if ( $ig->{no} ) {
        return RETURN_OK;
    }
    if ( !AAPP::State::plan_worktree($pf) ) {
        if ( $ig->{req} ) {
            AAPP::Logger::print_msg( 'ERROR', '[Done Refusal] ' . File::Basename::basename( $pf, '.md' ) . ' has no plan worktree: its commits are on the development branch already.' );
            return RETURN_FAIL;
        }
        return RETURN_OK;
    }
    if ( $ig->{req} ) {
        my $mode = $ig->{strategy} ne '' ? $ig->{strategy} : $cfg;
        @{$ig}{qw(mode do)} = ( $mode eq 'manual' ? 'squash' : $mode, 1 );
    } elsif ( $cfg ne 'manual' ) {
        @{$ig}{qw(mode do)} = ( $cfg, 1 );
    }
    return RETURN_OK;
}

# Usage     : if ( ig_hook_registered() ) { ... }
# Purpose   : An on-integrate handler is registered (the skill registry or aapp.hook.on-integrate).
# Returns   : 1 or 0.
sub ig_hook_registered
{
    my $reg = AAPP::Paths::resolve()->{root} . '/.agents/skills/aapp-hooks/registry.tsv';
    if ( -f $reg && grep {/^on-integrate\t/} @{ read_lines($reg) // [] } ) {
        return 1;
    }
    return git_out( 'config', '--get-all', 'aapp.hook.on-integrate' ) ne '' ? 1 : 0;
}

# Usage     : my $rc = ig_preflight($plan_file, 'P-12', $ig)
# Purpose   : Every integration check before any change: the branches, the parent's integration lock
#             (taken here), the hotfix cap, a clean worktree, a registered handler, and a plan branch
#             holding its parent (rebased through AAPP::Rebase with aapp.autoRebase true).
# Returns   : RETURN_OK with the lock held; RETURN_FAIL after an [ ERROR ] line, the lock released.
sub ig_preflight
{
    my ( $pf, $pid, $ig ) = @_;
    my ( $wt, $br ) = worktree_abs($pf);
    @{$ig}{qw(wt plan_br already auto_rebased)} = ( $wt, $br, 0, 0 );
    if ( !git_ok( 'show-ref', '--verify', '--quiet', "refs/heads/$br" ) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Plan branch '$br' not found; integrate it by hand or archive with 'no-integrate'." );
        return RETURN_FAIL;
    }
    my $t = $ig->{target} ne '' ? $ig->{target} : AAPP::State::integrate_target($pf);
    if ( !defined $t ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] No integration target: the plan's Base names no branch (aapp.integrateTarget)." );
        return RETURN_FAIL;
    }
    $ig->{target_br} = $t;
    if ( !git_ok( 'show-ref', '--verify', '--quiet', "refs/heads/$t" ) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Integration target '$t' is not a local branch; create or fetch it first." );
        return RETURN_FAIL;
    }
    # The parent's lock comes before any ancestry check, rebase or change.
    if ( AAPP::Paths::lock_acquire( "integrate/$t", integrate_wait(), "Parent branch '$t'" ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    $ig->{locked} = 1;
    _write_raw( AAPP::Paths::lock_path("integrate/$t") . '/info', "Plan $pid (PID $$)\n" );
    my $max = AAPP::Config::get('aapp.maxEmergencyHotfixes') // '';
    $max = DEFAULT_MAX_EMERGENCY_HOTFIXES if $max !~ /^[0-9]+$/;
    my $count = AAPP::State::plan_emergency_hotfix_count($pf);
    if ( $count > $max && !$ig->{override_cap} ) {
        AAPP::Logger::print_msg( 'ERROR', "[Integration Block] Plan '$pid' accumulated $count emergency fixes (limit $max)." );
        AAPP::Logger::print_msg( 'ERROR', '   Daisy-chaining hotfixes is prohibited without formal re-scoping.' );
        AAPP::Logger::print_msg( 'ERROR', "   Requires human sign-off: run 'aapp plan done $pid integrate override-hotfix-cap'." );
        AAPP::Logger::log_event( 'health', 'veto', { pair => 'hotfix_cap', file => $pf, reason => "$count emergency fixes, limit $max" } );
        return ig_release( $ig, RETURN_FAIL );
    }
    if ( -d $wt && git_out( '-C', $wt, 'status', '--porcelain' ) ne '' ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] The plan's worktree has uncommitted changes; commit or discard them first." );
        return ig_release( $ig, RETURN_FAIL );
    }
    if ( $ig->{mode} eq 'hook' ) {
        if ( !ig_hook_registered() ) {
            AAPP::Logger::print_msg( 'ERROR', '[Done Refusal] aapp.integrate = hook, but no on-integrate handler is registered.' );
            return ig_release( $ig, RETURN_FAIL );
        }
        return RETURN_OK;
    }
    if ( git_ok( 'merge-base', '--is-ancestor', $br, $t ) || git_ok( 'diff', '--quiet', $t, $br, '--' ) ) {
        # Integrated already (a retry after a refused cleanup): nothing to merge.
        $ig->{already} = 1;
    } elsif ( !git_ok( 'merge-base', '--is-ancestor', $t, $br ) ) {
        if ( ( AAPP::Config::get('aapp.autoRebase') // 'false' ) ne 'true' || !-d $wt ) {
            AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] '$br' does not contain '$t'; rebase it first: aapp plan rebase $pid" );
            return ig_release( $ig, RETURN_FAIL );
        }
        AAPP::Logger::print_msg( 'NOTICE', "🔄 [Integrate] '$br' diverged from '$t'; attempting automated clean rebase..." );
        require AAPP::Rebase;
        if ( AAPP::Rebase::rebase_onto( $wt, $t, $pid, "aapp plan rebase $pid" ) != RETURN_OK ) {
            AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] Automated rebase encountered merge conflicts; rebase it first: aapp plan rebase $pid" );
            return ig_release( $ig, RETURN_FAIL );
        }
        AAPP::State::forget($pf);
        AAPP::Logger::print_msg( 'NOTICE', "✨ [Integrate] Successfully rebased '$br' onto '$t' (0 conflicts)." );
        $ig->{auto_rebased} = 1;
    }
    $ig->{parent_old} = full_sha("refs/heads/$t");
    my $holder = branch_worktree($t);
    if ( defined $holder && git_out( '-C', $holder, 'status', '--porcelain', '--untracked-files=no' ) ne '' ) {
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] The checkout in $holder has uncommitted changes; integration fast-forwards '$t' there." );
        return ig_release( $ig, RETURN_FAIL );
    }
    return RETURN_OK;
}

# Usage     : return ig_release($ig, RETURN_FAIL)
# Purpose   : Releases the parent's integration lock when this run holds it.
# Returns   : The return number given.
sub ig_release
{
    my ( $ig, $rc ) = @_;
    if ( $ig->{locked} ) {
        AAPP::Paths::lock_release("integrate/$ig->{target_br}");
        $ig->{locked} = 0;
    }
    return $rc;
}

# Usage     : my $text = ig_message($plan_file, 'P-12', $target, $last_commit)
# Purpose   : The squash commit's message: 'feat: <title> (<id>)', the changelog text, the lineage
#             trailers, and the attribution of the plan's last commit.
# Returns   : The message.
sub ig_message
{
    my ( $pf, $pid, $target, $last ) = @_;
    my $title = title_of($pf);
    my ( undef, $max ) = AAPP::State::subject_max_len();
    $max //= DEFAULT_SUBJECT_MAX_LEN;
    my $subject = "feat: $title ($pid)";
    if ( length($subject) > $max ) {
        $subject = 'feat: ' . substr( $title, 0, $max - length($pid) - 13 ) . "... ($pid)";
    }
    my ( undef, $text ) = AAPP::State::plan_changelog_decl($pf);
    my @lines = ($subject);
    push @lines, '', $text if defined $text;
    push @lines, '', "Plan-ID: $pid", "Plan-Parent: $target", 'Base-Branch: ' . ( AAPP::State::dev_branch() // '' );
    my $body = git_out( 'log', '-1', '--format=%B', $last );
    my ( $fh, $tmp ) = File::Temp::tempfile( 'aapp-msg-XXXXXX', TMPDIR => 1 );
    binmode( $fh, ':encoding(UTF-8)' );
    print {$fh} "$body\n";
    close($fh);
    my $trailers = git_out( 'interpret-trailers', '--parse', $tmp );
    unlink($tmp);
    push @lines, grep {/^AI-(?:Agent|Vendor|Model):/} split( /\n/, $trailers );
    return join( "\n", @lines ) . "\n";
}

# Usage     : my $sq = sq_decide($plan_file, 'P-12', $is_group, $is_issue_plan, $ig)
# Purpose   : Whether the plan is squashed now: where the setup is squash, and for a plan made for an
#             issue whatever the setup; not a group, not one commit of this plan already.
# Returns   : Hash ref {do, br, wt, target, base}.
sub sq_decide
{
    my ( $pf, $pid, $is_group, $is_issue, $ig ) = @_;
    my %sq = ( do => 0 );
    if ($is_group) {
        return \%sq;
    }
    my ( $wt, $br ) = worktree_abs($pf);
    if ( !defined $br || !git_ok( 'show-ref', '--verify', '--quiet', "refs/heads/$br" ) ) {
        return \%sq;
    }
    @sq{qw(br wt)} = ( $br, $wt );
    if ( !$is_issue && !( $ig->{do} && $ig->{mode} eq 'squash' ) ) {
        return \%sq;
    }
    if ( $ig->{already} ) {
        return \%sq;
    }
    my $t = $ig->{target_br} // AAPP::State::integrate_target($pf);
    if ( !defined $t || !git_ok( 'show-ref', '--verify', '--quiet', "refs/heads/$t" ) ) {
        return \%sq;
    }
    my $base = git_out( 'merge-base', $t, $br );
    if ( $base eq '' || ( full_sha($br) // '' ) eq $base ) {
        return \%sq;
    }
    @sq{qw(target base)} = ( $t, $base );
    if ( git_out( 'rev-list', '--count', "$base..$br" ) eq '1' && grep { $_ eq "Plan-ID: $pid" } split( /\n/, git_out( 'log', '-1', '--format=%B', $br ) ) ) {
        return \%sq;
    }
    $sq{do} = 1;
    return \%sq;
}

# Usage     : my $rc = sq_move($sq, $commit)
# Purpose   : The plan branch points at <commit>; its worktree, whose files are the same, follows.
# Returns   : RETURN_OK, or RETURN_FAIL.
sub sq_move
{
    my ( $sq, $commit ) = @_;
    if ( -d ( $sq->{wt} // '' ) && git_out( '-C', $sq->{wt}, 'symbolic-ref', '-q', '--short', 'HEAD' ) eq $sq->{br} ) {
        return git_ok( '-C', $sq->{wt}, 'reset', '-q', '--soft', $commit ) ? RETURN_OK : RETURN_FAIL;
    }
    return git_ok( 'update-ref', "refs/heads/$sq->{br}", $commit ) ? RETURN_OK : RETURN_FAIL;
}

# Usage     : my $rc = sq_run($plan_file, 'P-12', $sq)
# Purpose   : Makes the one commit (the plan's tree on its base, the squash message) and moves the
#             branch to it; the notes follow. Sets old and new. A failure leaves the branch as it was.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub sq_run
{
    my ( $pf, $pid, $sq ) = @_;
    $sq->{old} = full_sha("refs/heads/$sq->{br}");
    if ( !defined $sq->{old} ) {
        return RETURN_FAIL;
    }
    my ( $fh, $msg ) = File::Temp::tempfile( 'aapp-squash-XXXXXX', TMPDIR => 1 );
    binmode( $fh, ':encoding(UTF-8)' );
    print {$fh} ig_message( $pf, $pid, $sq->{target}, $sq->{old} );
    close($fh);
    my ( undef, $sign ) = AAPP::Config::get_bool( 'commit.gpgsign', 0 );
    my ( $ok, $new ) = AAPP::Paths::git_capture( 'commit-tree', $sign ? ('-S') : (), "$sq->{old}^{tree}", '-p', $sq->{base}, '-F', $msg );
    unlink($msg);
    chomp $new;
    if ( !$ok || $new eq '' || sq_move( $sq, $new ) != RETURN_OK ) {
        sq_move( $sq, $sq->{old} );
        AAPP::Logger::print_msg( 'ERROR', "[Done Refusal] The plan's commits could not be squashed into one on '$sq->{br}'; the branch is as it was and nothing is archived." );
        return RETURN_FAIL;
    }
    $sq->{new} = short_sha($new);
    carry_notes( $sq->{old}, $sq->{base}, $new );
    AAPP::Logger::print_msg( 'NOTICE', "🗜️  [Squash] $sq->{br} is one commit now ($sq->{new}, on " . short_sha( $sq->{base} ) . ').' );
    return RETURN_OK;
}

# Usage     : sq_restore($sq)
# Purpose   : The plan branch back at its former tip (the archive failed).
# Returns   : RETURN_OK.
sub sq_restore
{
    my ($sq) = @_;
    if ( defined $sq->{old} && sq_move( $sq, $sq->{old} ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'WARN', "[Done] Could not put '$sq->{br}' back at $sq->{old}; do it with 'git branch -f $sq->{br} $sq->{old}'." );
    }
    return RETURN_OK;
}

# Usage     : my $branch = sq_label($sq, $ig)
# Purpose   : The branch the recorded commit is named with: the parent where the kit integrates, the
#             plan branch where a person or a handler does.
# Returns   : The branch.
sub sq_label
{
    my ( $sq, $ig ) = @_;
    return $ig->{do} && $ig->{mode} ne 'hook' ? $sq->{target} : $sq->{br};
}

# Usage     : my $rc = sq_correct_records($done_file, 'P-12', $sq)
# Purpose   : An archived plan squashed later names its new commit: its Commits, its archive ledger line
#             and its closed issue's archived row, in one plans commit.
# Returns   : RETURN_OK; RETURN_FAIL.
sub sq_correct_records
{
    my ( $pf, $pid, $sq ) = @_;
    my $plans = AAPP::State::plans_root();
    my $bname = File::Basename::basename($pf);
    my $old   = ( AAPP::State::plan_commits($pf) )[-1];
    if ( write_plan_commits( $pf, "`$sq->{new}` ($sq->{target})" ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    my @paths  = ("done/$bname");
    my $ledger = "$plans/done/000-archive-ledger.md";
    if ( defined $old && -f $ledger ) {
        if ( archive_ledger_swap( $ledger, $pid, $old, $sq->{new} ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        push @paths, 'done/000-archive-ledger.md';
    }
    my $n = target_issue($pf);
    if ( defined $n && defined $old && index( AAPP::State::ledger_cell( $n, 'commit', 'archive' ) // '', $old ) >= 0 ) {
        if ( archive_commit_cell( $n, $sq->{new} ) != RETURN_OK ) {
            return RETURN_FAIL;
        }
        push @paths, AAPP::State::ledger_commit_paths('archive');
    }
    require AAPP::CommitEngine;
    if ( AAPP::CommitEngine::plans_commit( "plan(record): record $sq->{new} for $pid", @paths ) != RETURN_OK ) {
        return RETURN_FAIL;
    }
    say_line("   Records      : $pid and its issue name $sq->{new}.");
    return RETURN_OK;
}

# Usage     : my $rc = archive_commit_cell('12', $sha)
# Purpose   : The commit #<n>'s archived row names, when another commit took its place (a later squash).
# Returns   : RETURN_OK; RETURN_NOT_FOUND when #<n> has no archived row; RETURN_ERROR.
sub archive_commit_cell
{
    my ( $n, $sha ) = @_;
    my $file = AAPP::State::ledger_path('archive');
    if ( !defined $file || !-f $file ) {
        return RETURN_NOT_FOUND;
    }
    my $p = ( AAPP::State::ledger_column( $file, 'Target Commit' ) // 0 ) - 1;
    if ( $p < 0 ) {
        return RETURN_NOT_FOUND;
    }
    my $lines = read_lines($file);
    my $hit;
    foreach my $line ( @{$lines} ) {
        if ( $line !~ /^\s*\|\s*`?#\Q$n\E`?\s*\|/ ) {
            next;
        }
        my @cells = split( /\|/, $line =~ s/\\\|/\x01/gr, -1 );
        $cells[$p] = " `$sha` ";
        $line = join( '|', @cells ) =~ s/\x01/\\|/gr;
        $hit = 1;
        last;
    }
    return $hit ? write_lines( $file, $lines ) : RETURN_NOT_FOUND;
}

# Usage     : my $rc = ig_land_ref($ig)
# Purpose   : Fast-forwards the parent to the plan branch as a compare-and-swap: in the checkout that
#             holds it, else on the ref alone; a parent that moved meanwhile is refused.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub ig_land_ref
{
    my ($ig) = @_;
    my ( $t, $br ) = @{$ig}{qw(target_br plan_br)};
    my $new    = full_sha("refs/heads/$br");
    my $holder = branch_worktree($t);
    if ( defined $holder ) {
        if ( ( full_sha( 'HEAD', $holder ) // '' ) ne $ig->{parent_old} ) {
            AAPP::Logger::print_msg( 'ERROR', "[Integrate] Target branch '$t' moved concurrently (CAS mismatch); aborting integration." );
            return RETURN_FAIL;
        }
        if ( !git_ok( '-C', $holder, 'merge', '-q', '--ff-only', $br ) ) {
            AAPP::Logger::print_msg( 'ERROR', "[Integrate] Could not fast-forward '$t' to '$br' in $holder; aborting integration." );
            return RETURN_FAIL;
        }
    } elsif ( !git_ok( 'update-ref', "refs/heads/$t", $new, $ig->{parent_old} ) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Integrate] Target branch '$t' moved concurrently (CAS mismatch); aborting integration." );
        return RETURN_FAIL;
    }
    $ig->{already} = 1;
    return RETURN_OK;
}

# Usage     : ig_rollback_ref($ig)
# Purpose   : The parent back at the tip it had before the fast-forward.
# Returns   : RETURN_OK.
sub ig_rollback_ref
{
    my ($ig) = @_;
    my ( $t, $old ) = @{$ig}{qw(target_br parent_old)};
    if ( !defined $t || !defined $old ) {
        return RETURN_OK;
    }
    my $holder = branch_worktree($t);
    if ( defined $holder ) {
        git_ok( '-C', $holder, 'reset', '--hard', '-q', $old );
    } else {
        my $cur = full_sha("refs/heads/$t");
        git_ok( 'update-ref', "refs/heads/$t", $old, $cur ) if defined $cur;
    }
    return RETURN_OK;
}

# Usage     : my $rc = ig_run($plan_file, 'P-12', $ig)
# Purpose   : After the archive: hands the branch to on-integrate, or reports the fast-forward (made
#             before the archive, or now on a retry); a group's CODEMAP sections; then the cleanup.
# Returns   : RETURN_OK; RETURN_FAIL after an [ ERROR ] line.
sub ig_run
{
    my ( $pf, $pid, $ig ) = @_;
    my ( $br, $t ) = @{$ig}{qw(plan_br target_br)};
    if ( $ig->{mode} eq 'hook' ) {
        my $data = hook_data( plan_id => AAPP::JSON::json_str($pid), plan_file => AAPP::JSON::json_str($pf), plan_branch => AAPP::JSON::json_str($br),
            target_branch => AAPP::JSON::json_str($t), worktree => AAPP::JSON::json_str( $ig->{wt} ) );
        if ( hook( 'on-integrate', $data ) != RETURN_OK ) {
            AAPP::Logger::print_msg( 'ERROR', "[Integrate] The on-integrate handler refused; $pid stays archived. Retry: aapp plan done $pid integrate" );
            return RETURN_FAIL;
        }
        AAPP::Logger::print_msg( 'NOTICE', "🔀 [Integrate] $br handed to the on-integrate handler (target $t); the branch and worktree are its to manage." );
        return RETURN_OK;
    }
    if ( !$ig->{already} && !git_ok( 'merge-base', '--is-ancestor', $br, $t ) && ig_land_ref($ig) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Integrate] The $ig->{mode} into '$t' failed; $pid stays archived. Retry: aapp plan done $pid integrate" );
        return RETURN_FAIL;
    }
    AAPP::Logger::print_msg( 'NOTICE', "🔀 [Integrate] $br integrated into $t ($ig->{mode}, " . short_sha($t) . ').' );
    $ig->{codemap_failed} = 0;
    if ( AAPP::State::is_group_plan($pf) && group_done_codemap( $pf, $pid ) != RETURN_OK ) {
        $ig->{codemap_failed} = 1;
    }
    if ( $ig->{noclean} || ( AAPP::Config::get('aapp.integrateCleanup') // '' ) eq 'false' ) {
        say_line('   Worktree and branch kept (cleanup off).');
        return RETURN_OK;
    }
    ig_cleanup( $pid, $ig );
    return RETURN_OK;
}

# Usage     : ig_cleanup('P-12', $ig)
# Purpose   : Removes the plan worktree and branch; sensitive ignored files refuse it (the integration
#             stands) unless quarantined or forced.
# Returns   : RETURN_OK; a cleanup that cannot run only warns.
sub ig_cleanup
{
    my ( $pid, $ig ) = @_;
    my ( $wt, $br, $t ) = @{$ig}{qw(wt plan_br target_br)};
    my $rel = AAPP::Paths::rel_path( AAPP::Paths::resolve()->{primary_root}, $wt );
    if ( -d $wt ) {
        my @files = ignored_files($wt);
        if (@files) {
            if ( ( AAPP::Config::get('aapp.quarantineIgnored') // 'false' ) eq 'true' ) {
                my ( $rc, $failed ) = quarantine( $wt, $pid, @files );
                if ( $rc != RETURN_OK ) {
                    AAPP::Logger::print_msg( 'WARN', "[Cleanup Refused] Could not quarantine $failed; the worktree is kept." );
                    return RETURN_OK;
                }
            } elsif ( !$ig->{forceclean} ) {
                AAPP::Logger::print_msg( 'WARN', "[Cleanup Refused] Removing $rel would delete ignored files: @files" );
                say_line( '   The integration stands. Back them up, set aapp.quarantineIgnored true, or run:', "      aapp plan done $pid integrate force-cleanup" );
                return RETURN_OK;
            }
        }
        if ( !git_ok( 'worktree', 'remove', $wt ) && !( @files && git_ok( 'worktree', 'remove', '--force', $wt ) ) ) {
            AAPP::Logger::print_msg( 'WARN', "[Cleanup] 'git worktree remove $rel' failed; the worktree is kept." );
            return RETURN_OK;
        }
    }
    # `git branch -d` checks against the current HEAD, not the target: checked here.
    if ( !git_ok( 'merge-base', '--is-ancestor', $br, $t ) ) {
        AAPP::Logger::print_msg( 'WARN', "[Cleanup] '$br' is not in '$t'; the branch is kept." );
        return RETURN_OK;
    }
    if ( !git_ok( 'branch', '-D', $br ) ) {
        AAPP::Logger::print_msg( 'WARN', "[Cleanup] Could not delete '$br'." );
        return RETURN_OK;
    }
    AAPP::Logger::print_msg( 'NOTICE', "🧹 [Cleanup] Removed worktree $rel and branch $br." );
    issues_follow_branch( $br, $t );
    return RETURN_OK;
}

# Usage     : issues_follow_branch('plan/P1-x', 'develop')
# Purpose   : The open issues that targeted a branch the kit has just removed target its parent, in one commit.
# Returns   : RETURN_OK; a failure only warns.
sub issues_follow_branch
{
    my ( $old, $parent ) = @_;
    if ( !defined $old || $old eq '' || !defined $parent || $parent eq '' ) {
        return RETURN_OK;
    }
    require AAPP::Issue;
    require AAPP::CommitEngine;
    my ( $rc, @ids ) = AAPP::Issue::issue_move_branch( $old, $parent );
    if ( $rc != RETURN_OK ) {
        AAPP::Logger::print_msg( 'WARN', "[Issues] Could not retarget the issues of '$old'; set them with 'aapp refine issues \"<msg>\" branch <num> $parent'." );
        return RETURN_OK;
    }
    if ( !@ids ) {
        return RETURN_OK;
    }
    my $moved = join( ' ', map {"#$_"} @ids );
    my @paths = AAPP::State::ledger_commit_paths('issues');
    if ( @paths && AAPP::CommitEngine::plans_commit( 'issue(branch): retarget issues of a removed branch', @paths ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'WARN', "[Issues] $moved now target '$parent' in ISSUES.md, uncommitted; commit with 'aapp refine issues \"<msg>\"'." );
        return RETURN_OK;
    }
    AAPP::Logger::print_msg( 'NOTICE', "🐛 [Issues] $moved targeted '$old', which is removed; now '$parent'." );
    return RETURN_OK;
}

# Usage     : my $rc = write_plan_field($plan_file, 'Base', $value, 'Status')
# Purpose   : Sets '* **<Field>:** <value>' in the plan's header (before the first '## '), replacing it, or
#             inserting it after the <after> field (default Status); an empty value removes the line.
# Returns   : RETURN_OK, or RETURN_ERROR when the file cannot be read or written.
sub write_plan_field
{
    my ( $pf, $field, $value, $after ) = @_;
    $after //= 'Status';
    $value //= '';
    my $key  = "* **$field:**";
    my $akey = "* **$after:**";
    my $line = $value eq '' ? undef : "$key $value";
    open( my $in, '<:encoding(UTF-8)', $pf ) or return RETURN_ERROR;
    my @lines = <$in>;
    close($in);
    chomp(@lines);
    my $hdr_end = scalar(@lines);
    foreach my $i ( 0 .. $#lines ) {
        if ( $lines[$i] =~ /^##\s/ ) {
            $hdr_end = $i;
            last;
        }
    }
    my $has = grep { index( $lines[$_], $key ) == 0 } 0 .. $hdr_end - 1;
    my ( @out, $done );
    foreach my $i ( 0 .. $#lines ) {
        my $l = $lines[$i];
        if ( $i < $hdr_end && $has && index( $l, $key ) == 0 ) {
            push @out, $line if defined $line;
            next;
        }
        push @out, $l;
        if ( $i < $hdr_end && !$has && !$done && defined $line && index( $l, $akey ) == 0 ) {
            push @out, $line;
            $done = 1;
        }
    }
    my $tmp = "$pf.aapp-field.$$";
    open( my $out, '>:encoding(UTF-8)', $tmp ) or return RETURN_ERROR;
    print {$out} map {"$_\n"} @out;
    close($out);
    if ( !rename( $tmp, $pf ) ) {
        unlink($tmp);
        return RETURN_ERROR;
    }
    AAPP::State::forget($pf);
    return RETURN_OK;
}

# Usage     : my $rc = write_active_buffer('#12', $buffer_file)
# Purpose   : Binds a plan in a worktree's active-plan buffer; the value it held moves to '<buffer>.prev'.
# Returns   : RETURN_OK, or RETURN_ERROR when the buffer cannot be written.
sub write_active_buffer
{
    my ( $id, $buf ) = @_;
    File::Path::make_path( File::Basename::dirname($buf), { error => \my $err } );
    if ( open( my $in, '<', $buf ) ) {
        my $cur = <$in> // '';
        close($in);
        $cur =~ s/\s//g;
        if ( $cur ne '' && $cur ne $id && open( my $prev, '>', "$buf.prev" ) ) {
            print {$prev} "$cur\n";
            close($prev);
        }
    }
    open( my $out, '>', $buf ) or return RETURN_ERROR;
    print {$out} "$id\n";
    close($out);
    return RETURN_OK;
}

# Usage     : my $rc = link_kit($worktree, 'Issue', $branch)
# Purpose   : Links .githooks, .agents, .plans and .claude from the primary checkout into a worktree
#             (relative links), each and the worktree's top folder listed in info/exclude.
# Returns   : RETURN_OK, or RETURN_FAIL after an [ ERROR ] line.
sub link_kit
{
    my ( $wt, $label, $branch ) = @_;
    my $paths   = AAPP::Paths::resolve();
    my $prim    = $paths->{primary_root};
    my $exclude = "$paths->{common_dir}/info/exclude";
    File::Path::make_path( File::Basename::dirname($exclude), { error => \my $err } );
    my @want;
    if ( index( $wt, "$prim/" ) == 0 ) {
        my ($top) = split( m{/}, substr( $wt, length($prim) + 1 ) );
        push @want, "/$top" if defined $top && $top ne '';
    }
    push @want, map {"/$_"} @KIT_LINKS;
    my %have;
    if ( open( my $in, '<', $exclude ) ) {
        %have = map { chomp; $_ => 1 } <$in>;
        close($in);
    }
    if ( my @add = grep { !$have{$_} } @want ) {
        open( my $out, '>>', $exclude ) or do {
            AAPP::Logger::print_msg( 'ERROR', "Cannot write $exclude." );
            return RETURN_FAIL;
        };
        print {$out} map {"$_\n"} @add;
        close($out);
    }
    foreach my $l (@KIT_LINKS) {
        if ( !-e "$prim/$l" ) {
            next;
        }
        if ( -e "$wt/$l" || -l "$wt/$l" ) {
            AAPP::Logger::print_msg( 'ERROR', "[$label] Cannot link $l into the plan worktree: '$branch' already has $l there." );
            return RETURN_FAIL;
        }
        if ( !symlink( AAPP::Paths::rel_path( $wt, "$prim/$l" ), "$wt/$l" ) ) {
            AAPP::Logger::print_msg( 'ERROR', "[$label] Cannot link $l into the plan worktree." );
            return RETURN_FAIL;
        }
    }
    return RETURN_OK;
}

# Usage     : my $seconds = integrate_wait()
# Purpose   : How long to wait for a parent branch's integration lock: aapp.integrateWait (seconds),
#             default DEFAULT_LOCK_WAIT, held between MIN_INTEGRATE_WAIT and MAX_INTEGRATE_WAIT.
# Returns   : The seconds.
sub integrate_wait
{
    my $wait = AAPP::Config::get('aapp.integrateWait') // '';
    $wait = DEFAULT_LOCK_WAIT if $wait !~ /^[0-9]+$/;
    $wait = MIN_INTEGRATE_WAIT if $wait < MIN_INTEGRATE_WAIT;
    $wait = MAX_INTEGRATE_WAIT if $wait > MAX_INTEGRATE_WAIT;
    return $wait;
}

# Usage     : carry_notes($old_tip, $base, $new)
# Purpose   : A squash's git notes: the attribution note (refs/notes/ai) of the last replaced commit, and
#             every replaced commit's refs/notes/commits note in order, onto the one new commit.
# Returns   : RETURN_OK.
sub carry_notes
{
    my ( $old, $base, $new ) = @_;
    AAPP::Paths::git_capture( 'notes', '--ref=refs/notes/ai', 'copy', '-f', $old, $new );
    my ( undef, $list ) = AAPP::Paths::git_capture( 'rev-list', '--reverse', "$base..$old" );
    foreach my $c ( grep { $_ ne '' } split( /\n/, $list // '' ) ) {
        my ( $has, $text ) = AAPP::Paths::git_capture( 'notes', '--ref=refs/notes/commits', 'show', $c );
        if ( !$has ) {
            next;
        }
        $text =~ s/\n\z//;
        if ( !( AAPP::Paths::git_capture( 'notes', '--ref=refs/notes/commits', 'append', '-m', $text, $new ) )[0] ) {
            AAPP::Logger::print_msg( 'WARN', 'Could not carry the note of ' . substr( $c, 0, 7 ) . ' onto ' . substr( $new, 0, 7 ) . '.' );
        }
    }
    return RETURN_OK;
}

# Usage     : my $rc = group_merge_parent($group_plan_file)
# Purpose   : Merges a group's parent branch into its feature branch, before the group's `done`, when a
#             fix its members wait for has landed on the parent. Works in the worktree that has the
#             feature branch checked out (only when it is clean), or in a temporary one.
# Returns   : RETURN_OK when the feature branch holds its parent; RETURN_FAIL with nothing changed.
sub group_merge_parent
{
    my ($gf) = @_;
    my $fb     = AAPP::State::plan_field( $gf, 'Feature Branch' ) // '';
    my $parent = AAPP::State::plan_base_branch($gf);
    my ($has)  = $fb ne '' ? AAPP::Paths::git_capture( 'show-ref', '--verify', '--quiet', "refs/heads/$fb" ) : (0);
    my $pref   = defined $parent ? AAPP::State::branch_ref($parent) : undef;
    if ( !$has || !defined $pref ) {
        return RETURN_FAIL;
    }
    my ($held) = AAPP::Paths::git_capture( 'merge-base', '--is-ancestor', $pref, $fb );
    if ($held) {
        return RETURN_OK;
    }
    my $holder = branch_worktree($fb);
    if ( defined $holder ) {
        my ( $ok, $dirty ) = AAPP::Paths::git_capture( '-C', $holder, 'status', '--porcelain', '--untracked-files=no' );
        if ( !$ok || $dirty ne '' ) {
            return RETURN_FAIL;
        }
        return _merge_in( $holder, $pref );
    }
    my $tmp = File::Temp::tempdir( 'aapp-group-XXXXXX', TMPDIR => 1 );
    rmdir($tmp);
    my ($added) = AAPP::Paths::git_capture( 'worktree', 'add', '-q', $tmp, $fb );
    if ( !$added ) {
        return RETURN_FAIL;
    }
    my $rc = _merge_in( $tmp, $pref );
    my ($removed) = AAPP::Paths::git_capture( 'worktree', 'remove', '--force', $tmp );
    if ( !$removed ) {
        AAPP::Logger::print_msg( 'WARN', "Could not remove '$tmp'; remove it with 'git worktree remove --force $tmp'." );
    }
    return $rc;
}

# Usage     : my $path = branch_worktree('feature/x')
# Purpose   : The worktree that has a branch checked out.
# Returns   : The path, or undef when none has.
sub branch_worktree
{
    my ($branch) = @_;
    my ( $ok, $out ) = AAPP::Paths::git_capture( 'worktree', 'list', '--porcelain' );
    if ( !$ok ) {
        return;
    }
    my $path;
    foreach my $line ( split( /\n/, $out ) ) {
        if ( $line =~ /^worktree (.*)$/ ) {
            $path = $1;
        } elsif ( $line eq "branch refs/heads/$branch" ) {
            return $path;
        }
    }
    return;
}

# ------------------------------------------------------------------------------
# Restore: an aborted plan back to the Incubator
# ------------------------------------------------------------------------------

our $ABORTED_LEDGER = 'aborted/000-aborted-ledger.md';

# Usage     : my $file = aborted_file('P-12')
# Purpose   : The plan in aborted/ a query names: its id (P-12 or 12), its file name, or a slug part
#             matching one file.
# Returns   : The path; undef after an [ ERROR ] line.
sub aborted_file
{
    my ($query) = @_;
    my $dir = AAPP::State::plans_root() . '/aborted';
    my $q   = $query =~ s/\.md$//r;
    my @hit;
    if ( $q =~ /^(?:P-)?([0-9]+)$/ ) {
        @hit = glob("$dir/P$1-*.md");
    } else {
        @hit = grep { File::Basename::basename( $_, '.md' ) eq $q } glob("$dir/P*.md");
        @hit = grep { index( File::Basename::basename( $_, '.md' ), $q ) >= 0 } glob("$dir/P*.md") if !@hit;
    }
    if ( @hit == 1 ) {
        return $hit[0];
    }
    my $why = @hit ? 'matches ' . join( ', ', map { File::Basename::basename($_) } @hit ) . '; name one by its id' : 'not found in aborted/';
    AAPP::Logger::print_msg( 'ERROR', "[Restore Refusal] '$query' $why." );
    return;
}

# Usage     : my ($rc, $r) = plan_restore('P-12', 'needed after all', 'P-9' | 'none' | undef)
# Purpose   : Moves an aborted plan back to current/ as Under Review, rejoins its group, relinks its
#             issue and drops its aborted ledger row, in one plans commit; every refusal comes first.
# Returns   : (RETURN_OK, {id, file, from, group, issue}); (RETURN_FAIL) after an [ ERROR ] line.
sub plan_restore
{
    my ( $query, $reason, $group ) = @_;
    my $plans = AAPP::State::plans_root();
    my $af    = aborted_file($query);
    if ( !defined $af ) {
        return (RETURN_FAIL);
    }
    my $bname = File::Basename::basename($af);
    my $pid   = id_of($af);
    my ($slug) = $bname =~ /^P[0-9]+-(.+)\.md$/;
    $slug //= $bname;
    my @busy = grep { id_of($_) eq $pid || File::Basename::basename($_) =~ /^P[0-9]+-\Q$slug\E\.md$/ } current_files();
    if (@busy) {
        AAPP::Logger::print_msg( 'ERROR', "[Restore Refusal] $pid cannot come back: current/" . File::Basename::basename( $busy[0] ) . ' has its id or slug.' );
        return (RETURN_FAIL);
    }
    if ( AAPP::State::is_group_plan($af) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Restore Refusal] $pid is a group plan; its members were aborted with it. Restore them one by one." );
        return (RETURN_FAIL);
    }
    my ( $gf, $gid ) = _restore_group( $af, $pid, $group );
    if ( !defined $gid ) {
        return (RETURN_FAIL);
    }
    require AAPP::Issue;
    my $issue = target_issue($af);
    $issue = undef if defined $issue && index( AAPP::State::ledger_row($issue) // '', "](aborted/$bname)" ) < 0;
    my @paths = ( "aborted/$bname", "current/$bname", $ABORTED_LEDGER );
    push @paths, AAPP::State::ledger_commit_paths( 'issues', 'roadmap' ) if defined $issue;
    push @paths, 'current/' . File::Basename::basename($gf) if defined $gf;
    my $dirty = git_out( '-C', $plans, 'status', '--porcelain', '--', @paths );
    if ( $dirty ne '' ) {
        AAPP::Logger::print_msg( 'ERROR', "[Restore Refusal] Uncommitted changes in files the restore writes:\n$dirty" );
        return (RETURN_FAIL);
    }
    my %snap = map { $_ => snapshot("$plans/$_") } grep { -f "$plans/$_" } @paths;
    my $undo = sub {
        unlink("$plans/current/$bname");
        restore_file( "$plans/$_", $snap{$_} ) foreach keys %snap;
        git_ok( '-C', $plans, 'reset', '-q', '--', @paths );
        return (RETURN_FAIL);
    };
    my $cf = "$plans/current/$bname";
    if ( !rename( $af, $cf ) ) {
        AAPP::Logger::print_msg( 'ERROR', "[Restore] Cannot move aborted/$bname to current/: $!" );
        return (RETURN_FAIL);
    }
    AAPP::State::forget($af);
    if ( _restore_edits( $cf, $pid, $reason, $gf, $gid ) != RETURN_OK
        || _aborted_ledger_drop( "$plans/$ABORTED_LEDGER", $pid ) != RETURN_OK
        || ( defined $issue && ( !defined ledger_relink( "aborted/$bname", "current/$bname" ) || AAPP::Issue::mark_planned( $issue, "[$pid](current/$bname)" ) != RETURN_OK ) ) )
    {
        AAPP::Logger::print_msg( 'ERROR', '[Restore] Writing the restore failed; nothing changed.' );
        return $undo->();
    }
    my @changed = grep { git_out( '-C', $plans, 'status', '--porcelain', '--', $_ ) ne '' } @paths;
    require AAPP::CommitEngine;
    if ( AAPP::CommitEngine::plans_commit( "plan(restore): restore $pid from aborted/", @changed ) != RETURN_OK ) {
        AAPP::Logger::print_msg( 'ERROR', "[Restore] The restore commit failed; the plan is back in aborted/. Run 'aapp plan restore $pid' again." );
        return $undo->();
    }
    return ( RETURN_OK, { id => $pid, file => "current/$bname", from => "aborted/$bname", group => $gid, issue => $issue } );
}

# Usage     : my ($gf, $gid) = _restore_group($aborted_file, 'P-12', 'P-9' | 'none' | undef)
# Purpose   : The group a restored plan joins: the one given, none, or its own when that group is active.
# Returns   : (group file or undef, group id or ''); (undef, undef) after an [ ERROR ] line.
sub _restore_group
{
    my ( $af, $pid, $group ) = @_;
    if ( defined $group && $group eq 'none' ) {
        return ( undef, '' );
    }
    if ( defined $group ) {
        my $gf = group_file( $group, 'Restore Refusal' );
        return defined $gf ? ( $gf, id_of($gf) ) : ( undef, undef );
    }
    my $own = AAPP::State::plan_field( $af, 'Group' ) // '';
    if ( $own eq '' ) {
        return ( undef, '' );
    }
    my $gf = member_file($own);
    if ( defined $gf && AAPP::State::is_group_plan($gf) ) {
        return ( $gf, id_of($gf) );
    }
    AAPP::Logger::print_msg( 'ERROR', "[Restore Refusal] $pid belongs to group $own, which is not active. Add 'group <id>' to join another, or 'group none'." );
    return ( undef, undef );
}

# Usage     : my $rc = _restore_edits($plan_file, 'P-12', $reason, $group_file, $group_id)
# Purpose   : The restored plan's header and change log, and its group's Members.
# Returns   : RETURN_OK, or RETURN_ERROR.
sub _restore_edits
{
    my ( $cf, $pid, $reason, $gf, $gid ) = @_;
    my $lines  = read_lines($cf);
    my $status = AAPP::Config::plan_status_render('under-review');
    if ( !defined $lines || !defined $status ) {
        return RETURN_ERROR;
    }
    my $today = today();
    my $head  = 1;
    foreach my $line ( @{$lines} ) {
        $head = 0 if $line =~ /^##\s/;
        if ($head) {
            $line =~ s/^\s*\*\s*\*\*Status:\*\*.*/* **Status:** $status/;
            $line =~ s/(\*\*Last Refined:\*\*\s*)[0-9-]+/$1$today/;
        }
    }
    if ( write_lines( $cf, $lines ) != RETURN_OK
        || write_plan_field( $cf, 'Aborted', '' ) != RETURN_OK
        || write_plan_field( $cf, 'Group', $gid, 'Base' ) != RETURN_OK
        || change_log_add( $cf, "Plan restored: $reason" ) != RETURN_OK )
    {
        return RETURN_ERROR;
    }
    if ( defined $gf && set_member( $gf, $pid, 'add' ) != RETURN_OK ) {
        return RETURN_ERROR;
    }
    return RETURN_OK;
}

# Usage     : my $rc = _aborted_ledger_drop($ledger_file, 'P-12')
# Purpose   : Removes the plan's rows from the aborted ledger; their links name a file that moved.
# Returns   : RETURN_OK (also without a ledger or a row), or RETURN_ERROR.
sub _aborted_ledger_drop
{
    my ( $led, $pid ) = @_;
    if ( !-f $led ) {
        return RETURN_OK;
    }
    my $lines = read_lines($led);
    if ( !defined $lines ) {
        return RETURN_ERROR;
    }
    my @keep = grep { $_ !~ /^\|[^|]*\|\s*`\Q$pid\E`\s*\|/ } @{$lines};
    return @keep == @{$lines} ? RETURN_OK : write_lines( $led, \@keep );
}

# Usage     : my $rc = _merge_in($worktree, $ref)
# Purpose   : Merges a ref in a worktree, no hooks, no editor; a conflict is aborted.
# Returns   : RETURN_OK, or RETURN_FAIL with nothing changed.
sub _merge_in
{
    my ( $wt, $ref ) = @_;
    my ($merged) = AAPP::Paths::git_capture( '-C', $wt, 'merge', '-q', '--no-edit', '--no-verify', $ref );
    if ( !$merged ) {
        AAPP::Paths::git_capture( '-C', $wt, 'merge', '--abort' );
        return RETURN_FAIL;
    }
    return RETURN_OK;
}

1;
