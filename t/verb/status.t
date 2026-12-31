package AAPP::T::Verb::Status;

use strict;
use warnings;
use utf8;
use 5.026;

use Cwd             ();
use File::Path      ();
use AAPP::Doc::Plan ();
use AAPP::JSON      ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/status.md. Run alone: perl -Ilib t/verb/status.t
# Checks only: each reads the snapshot of the action %NEEDS names (t/actions/E0.pm; inventory
# .plans/pickup/salvage/status.md).

our %NEEDS = (
    test_short_is_one_line                          => ['A200'],
    test_short_json_refused                         => ['A200'],
    test_briefing_has_next_action                   => ['A200'],
    test_plan_worktree_shown_next_to_plan           => ['A204'],
    test_overview_counts_open_adoption_tasks        => ['A201'],
    test_no_adoption_output_when_none_open          => ['A202'],
    test_members_listed_under_group                 => ['A203'],
    test_issues_pillar_layout                       => ['A205'],
    test_briefing_lines_within_width                => ['A206'],
    test_pickup_records                             => ['A207'],
    test_shipped_shows_latest_landed                => ['A208'],
    test_shipped_newest_first_across_sections       => ['A209'],
    test_shipped_skips_removed_entry                => ['A210'],
    test_shipped_points_to_changelog                => ['A208'],
    test_shipped_entry_wrapped                      => ['A211'],
    test_shipped_record_fields                      => [ 'A200', 'A212' ],
    test_shipped_fallback_without_history           => ['A200'],
    test_pickup_capped_with_more                    => ['A213'],
    test_pickup_bounded_and_wrapped                 => ['A214'],
    test_pickup_long_title_wraps                    => ['A215'],
    test_pickup_files_line                          => ['A216'],
    test_status_limit_settings                      => ['A217'],
    test_status_shows_requests_waiting_for_approval => ['A218'],
    test_status_member_rereads_group_guide          => ['A218'],
    test_plan_progress_tasks_count                  => ['A219'],
    test_plan_progress_group_members_count          => ['A219'],
    test_status_briefing_shows_progress_rules       => ['A219'],
    test_status_json_progress_record                => ['A219'],
    test_plan_progress_empty_when_no_tasks          => ['A219'],
    test_status_warns_unsigned_local                => ['A220'],
);

# Usage     : my $r = result($self, 'A208', 'thirty')
# Purpose   : One named call result of an action's snapshot.
# Returns   : The call result.
sub result { my ( $self, $id, $name ) = @_; return $self->action($id)->{results}{$name}; }

# Usage     : my $text = output($self, 'A200', 'full')
# Purpose   : What a status call printed: stdout, then stderr.
# Returns   : The text.
sub output { my ( $self, $id, $name ) = @_; my $r = result( $self, $id, $name ); return ( $r->{out} // '' ) . ( $r->{err} // '' ); }

# Usage     : my $doc = json_of($self, 'A219', 'json')
# Purpose   : The decoded document of a `status json` call.
# Returns   : The data; dies when its stdout is not JSON.
sub json_of
{
    my ( $self, $id, $name ) = @_;
    my $out = result( $self, $id, $name )->{out} // '';
    my ( $rc, $doc, $why ) = AAPP::JSON::decode($out);
    die AAPP::Tests::where() . ": $id $name is not JSON ($why)\n$out" if !defined $doc;
    return $doc;
}

# Usage     : my @lines = pillar($head, $text)
# Purpose   : A pillar's lines: from the line starting with $head to the blank line after it.
# Returns   : The lines.
sub pillar
{
    my ( $head, $text ) = @_;
    my ( $on, @lines );
    foreach my $line ( split( /\n/, $text ) ) {
        $on = 1 if index( $line, $head ) == 0;
        next if !$on;
        last if $line eq '';
        push @lines, $line;
    }
    return @lines;
}

# Usage     : my @lines = shipped($text)
# Purpose   : The Shipped pillar, without its heading.
# Returns   : The lines.
sub shipped { my ($text) = @_; my @l = pillar( '📦 [1/4]', $text ); shift @l; return @l; }

# Usage     : my @lines = pickup($text)
# Purpose   : The Pickup pillar, with its heading.
# Returns   : The lines.
sub pickup { my ($text) = @_; return pillar( '💡 [4/4]', $text ); }

# Usage     : my @lines = item_lines($lines, $first_re)
# Purpose   : One pickup item: its first line (matching $first_re) and the lines indented 8 spaces after it.
# Returns   : The lines.
sub item_lines
{
    my ( $lines, $first ) = @_;
    my ( $on, @item );
    foreach my $line ( @{$lines} ) {
        if ( !$on ) {
            if ( $line =~ $first ) {
                $on = 1;
                push @item, $line;
            }
            next;
        }
        last if $line !~ /^        /;
        push @item, $line;
    }
    return @item;
}

# Usage     : my $text = joined(@lines)
# Purpose   : Wrapped lines read back as one text: indents and list markers dropped, joined by spaces.
# Returns   : The text.
sub joined { return join( ' ', map { s/^ +(?:- )?//r } @_ ); }

# Usage     : my $text = flat($text)
# Purpose   : A briefing read as one line: wrapped lines joined, runs of spaces made one.
# Returns   : The text.
sub flat { my ($text) = @_; return $text =~ s/\n/ /gr =~ s/ +/ /gr; }

# Usage     : my @over = wider_than($width, @lines)
# Purpose   : The lines longer than $width characters.
# Returns   : Those lines.
sub wider_than { my ( $width, @lines ) = @_; return grep { length($_) > $width } @lines; }

# Usage     : my $plan = json_plan($doc, $id)
# Purpose   : A plan of status.plans.items by id.
# Returns   : The plan, or undef.
sub json_plan { my ( $doc, $id ) = @_; my ($p) = grep { ( $_->{id} // '' ) eq $id } @{ $doc->{plans}{items} }; return $p; }

# Usage     : my $text = progress_text($progress)
# Purpose   : A progress object as 'done/total unit', or 'null'.
# Returns   : The text.
sub progress_text { my ($p) = @_; return defined $p ? "$p->{done}/$p->{total} $p->{unit}" : 'null'; }

sub test_short_is_one_line
{
    my ($self) = @_;
    my $r = result( $self, 'A200', 'short' );
    my @lines = split( /\n/, $r->{out} . $r->{err} );
    $self->eq_or_die( $r->{exit},      0, 'exit' );
    $self->eq_or_die( scalar(@lines), 1, 'lines' );
    $self->match_or_die( $lines[0], qr/^📊 Overview:/, 'the line' );
    return 1;
}

sub test_short_json_refused
{
    my ($self) = @_;
    my $r = result( $self, 'A200', 'short_json' );
    $self->true_or_die( $r->{exit} != 0, 'the run fails' );
    $self->match_or_die( $r->{out}, qr/"error": \{/,      'an error document on stdout' );
    $self->match_or_die( $r->{out}, qr/"code": "usage"/, 'its code' );
    $self->true_or_die( $r->{out} !~ /"overview"/, 'no overview', $r->{out} );
    $self->true_or_die( $r->{err} !~ /usage/i, 'no copy of the usage on stderr', $r->{err} );
    return 1;
}

sub test_briefing_has_next_action
{
    my ($self) = @_;
    $self->eq_or_die( result( $self, 'A200', 'full' )->{exit}, 0, 'exit' );
    $self->eq_or_die( scalar( () = output( $self, 'A200', 'full' ) =~ /Next Action:/g ), 1, 'Next Action lines' );
    return 1;
}

sub test_plan_worktree_shown_next_to_plan
{
    my ($self) = @_;
    my $f    = $self->action('A204')->{facts};
    my $n    = $f->{id} =~ s/^P-//r;
    my $want = "$f->{id}: $f->{file}  (⚡ In Development → .workspace/P$n · tasks 0/9)";
    my $out  = output( $self, 'A204', 'full' );
    $self->true_or_die( index( $out, $want ) >= 0, "the line '$want'", join( "\n", grep {/\Q$f->{id}\E/} split( /\n/, $out ) ) );
    return 1;
}

sub test_overview_counts_open_adoption_tasks
{
    my ($self) = @_;
    my $out = output( $self, 'A201', 'full' );
    # The Overview line keeps to the width (P-92): read it with its wrapped part.
    my $flat = $out =~ s/\n/ /gr =~ s/ +/ /gr;
    $self->match_or_die( $flat, qr/📊 Overview:[^=]*\| 1 adoption/, 'the overview count' );
    $self->true_or_die( index( $out, '📋 Adoption: 1 open task(s) in .plans/adoption.md' ) >= 0, 'the briefing line', $out );
    return 1;
}

sub test_no_adoption_output_when_none_open
{
    my ($self) = @_;
    my $out = output( $self, 'A202', 'full' );
    $self->true_or_die( $out !~ /adoption/, 'no adoption count', join( "\n", grep {/Overview|Adoption/} split( /\n/, $out ) ) );
    $self->true_or_die( $out !~ /📋 Adoption:/, 'no adoption line' );
    return 1;
}

sub test_members_listed_under_group
{
    my ($self) = @_;
    my $f     = $self->action('A203')->{facts};
    my @lines = split( /\n/, output( $self, 'A203', 'full' ) );
    my ($g) = grep { $lines[$_] =~ /\Q$f->{group}\E: / } 0 .. $#lines;
    my ($m) = grep { $lines[$_] =~ /\Q$f->{member}\E: / } 0 .. $#lines;
    my $detail = join( "\n", grep {/\Q$f->{group}\E|\Q$f->{member}\E/} @lines );
    $self->true_or_die( defined $g && defined $m, 'both plans listed', $detail );
    $self->eq_or_die( $m, $g + 1, 'the member on the line after its group' );
    $self->match_or_die( $lines[$m], qr/^ {4,}.*\Q$f->{member}\E: /, 'the member indented' );
    return 1;
}

sub test_issues_pillar_layout
{
    my ($self) = @_;
    my $want = join( "\n",
        '🐛 [2/4] ISSUES (Work Queue & Ledger)',
        '  #1  Medium  Incubated  logged 2026-10-01  queued 2026-10-04 (Urgent)',
        '        First symptom, queued urgently, with a long text that runs well past the',
        '        width of a narrow terminal pane to show wrapping.',
        '  #2  Low  Incubated  logged 2026-10-02  queued 2026-10-05 (Normal)',
        '        Second symptom, queued.',
        '  ℹ️  1 more issue(s) logged, not queued for work: aapp issue list' );
    $self->eq_or_die( join( "\n", pillar( '🐛 [2/4]', output( $self, 'A205', 'full' ) ) ), $want, 'the Issues pillar' );
    return 1;
}

sub test_briefing_lines_within_width
{
    my ($self) = @_;
    my $id  = $self->action('A206')->{facts}{id};
    my $out = output( $self, 'A206', 'full' );
    # Only Shipped, the issue lines and Pickup keep their form.
    my ( $skip, @checked ) = (0);
    foreach my $line ( split( /\n/, $out ) ) {
        $skip = 1 if index( $line, '📦 [1/4]' ) == 0 || index( $line, '💡 [4/4]' ) == 0;
        $skip = 0 if $skip && $line eq '';
        push @checked, $line if !$skip && $line !~ /^  #[0-9]/;
    }
    my @over = wider_than( 60, @checked );
    $self->true_or_die( !@over, 'no line over 60', join( "\n", @over ) );
    $self->true_or_die( index( $out, "$id: " ) >= 0, 'the plan is listed' );
    $self->match_or_die( $out, qr/Next Action:/, 'the next action' );
    return 1;
}

sub test_pickup_records
{
    my ($self) = @_;
    my $doc   = json_of( $self, 'A207', 'json' );
    my %items = map { ( $_->{text} => $_ ) } @{ $doc->{pickup}{items} };
    my $cfg   = $items{'manage keys'};
    $self->true_or_die( defined $cfg, 'the titled idea' );
    $self->eq_or_die( $cfg->{title}, 'Config CLI (`aapp config: set`)', 'its title, cut outside backticks' );
    $self->eq_or_die( scalar( @{ $cfg->{files} } ), 0, 'it names no file' );
    my $bare = $items{'an entry left without a title'};
    $self->true_or_die( defined $bare && !defined $bare->{title}, 'an idea without a title has none' );
    my $linked = $items{'see `.plans/pickup/kept.md` and `.plans/pickup/gone.md`.'};
    $self->true_or_die( defined $linked, 'the linked idea' );
    $self->eq_or_die( $linked->{title}, 'Linked Idea', 'its title' );
    $self->eq_or_die( join( ',', @{ $linked->{files} } ), '.plans/pickup/kept.md', 'only the file that exists' );
    my @warn = grep { m{^\[ WARN\s*\] .*\.plans/pickup/gone\.md} } split( /\n/, result( $self, 'A207', 'json' )->{err} // '' );
    $self->eq_or_die( scalar(@warn), 1, 'a warning on stderr names the missing file' );
    return 1;
}

sub test_shipped_shows_latest_landed
{
    my ($self) = @_;
    $self->eq_or_die( ( shipped( output( $self, 'A208', 'after_fix' ) ) )[0], '  - A fix that landed last.', 'the first Shipped line' );
    return 1;
}

sub test_shipped_newest_first_across_sections
{
    my ($self) = @_;
    my @s = shipped( output( $self, 'A209', 'full' ) );
    $self->eq_or_die( join( "\n", @s[ 0 .. 2 ] ), "  - Entry three.\n  - Entry two.\n  - Entry one.", 'newest first' );
    return 1;
}

sub test_shipped_skips_removed_entry
{
    my ($self) = @_;
    my $s = join( "\n", shipped( output( $self, 'A210', 'full' ) ) );
    $self->true_or_die( index( $s, 'Removed later.' ) < 0, 'the removed entry is not printed', $s );
    $self->true_or_die( index( $s, 'Worded first.' ) < 0,  'the old wording is not printed',   $s );
    $self->eq_or_die( scalar( () = $s =~ /Worded again\./g ), 1, 'the new wording, once' );
    return 1;
}

sub test_shipped_points_to_changelog
{
    my ($self) = @_;
    my @s = shipped( output( $self, 'A208', 'thirty' ) );
    $self->eq_or_die( $s[-1], '  (more in CHANGELOG.md)', 'the last line' );
    $self->eq_or_die( scalar( grep {/^  - /} @s ), 5, 'entries shown' );
    return 1;
}

sub test_shipped_entry_wrapped
{
    my ($self) = @_;
    my ( $on, @item );
    foreach my $line ( shipped( output( $self, 'A211', 'full' ) ) ) {
        if ( $line =~ /^  - lengthy01/ ) {
            $on = 1;
        } elsif ( $on && $line =~ /^  - / ) {
            last;
        }
        push @item, $line if $on;
    }
    my $body = joined(@item);
    $self->true_or_die( scalar(@item) > 1, 'the entry wraps', join( "\n", @item ) );
    $self->eq_or_die( scalar( grep { !/^    [^ ]/ } @item[ 1 .. $#item ] ), 0, 'continuation lines indented 4 spaces' );
    $self->eq_or_die( join( "\n", wider_than( 85, @item ) ), '', 'no line over 85' );
    $self->match_or_die( $body, qr/…\z/, 'the text is cut' );
    $self->true_or_die( length($body) <= 220, 'within aapp.statusTextMax', length($body) );
    return 1;
}

sub test_shipped_record_fields
{
    my ($self) = @_;
    # From the file: the fresh project's changelog, which no commit holds yet.
    my $file = json_of( $self, 'A200', 'json' )->{shipped}{entries}[0];
    $self->true_or_die( defined $file && defined $file->{section} && $file->{text} ne '', 'an entry from the file' );
    $self->true_or_die( !defined $file->{commit} && !defined $file->{date}, 'without commit and date' );
    # From history: with the commit that added it and its date.
    my $f     = $self->action('A212')->{facts};
    my $entry = json_of( $self, 'A212', 'json' )->{shipped}{entries}[0];
    $self->eq_or_die( $entry->{section}, 'fixed',              'section' );
    $self->eq_or_die( $entry->{text},    'Tagged entry (P-7)', 'text' );
    $self->eq_or_die( $entry->{plan},    'P-7',                'plan' );
    $self->true_or_die( defined $entry->{commit} && $entry->{commit} ne '' && index( $f->{sha}, $entry->{commit} ) == 0, 'the commit that added it',
        ( $entry->{commit} // 'null' ) . " vs $f->{sha}" );
    $self->eq_or_die( $entry->{date}, $f->{day}, 'date' );
    return 1;
}

sub test_shipped_fallback_without_history
{
    my ($self) = @_;
    my $f = $self->action('A200')->{facts};
    $self->true_or_die( $f->{changelog_untracked}, 'no commit holds the changelog' );
    my @lines = shipped( output( $self, 'A200', 'full' ) );
    $self->eq_or_die( $lines[0], "  - $f->{unreleased_first}", 'the first entry under [Unreleased]' );
    $self->eq_or_die( scalar( grep {/###/} @lines ), 0, 'no headings' );
    return 1;
}

sub test_pickup_capped_with_more
{
    my ($self) = @_;
    my @p = pickup( output( $self, 'A213', 'full' ) );
    $self->eq_or_die( scalar( grep {/^  - \[ \] /} @p ), 5, 'ideas shown' );
    $self->true_or_die( ( grep { $_ eq '  ... and 2 more (see .plans/pickup.md)' } @p ) ? 1 : 0, 'the rest counted', join( "\n", @p ) );
    return 1;
}

sub test_pickup_bounded_and_wrapped
{
    my ($self) = @_;
    my @item = item_lines( [ pickup( output( $self, 'A214', 'full' ) ) ], qr/^  - \[ \] Large Idea$/ );
    my $text = joined( @item[ 1 .. $#item ] );
    $self->eq_or_die( $item[0] // '', '  - [ ] Large Idea', 'the title line' );
    $self->true_or_die( @item >= 3, 'the text wraps', join( "\n", @item ) );
    $self->eq_or_die( join( "\n", wider_than( 85, @item ) ), '', 'no line over 85' );
    $self->match_or_die( $text, qr/^detail01.*…\z/, 'the text from its start, cut' );
    $self->true_or_die( length($text) <= 220, 'within 220 characters', length($text) );
    return 1;
}

sub test_pickup_long_title_wraps
{
    my ($self) = @_;
    my @item = item_lines( [ pickup( output( $self, 'A215', 'full' ) ) ], qr/^  - \[ \] Titleword01/ );
    $self->eq_or_die( join( "\n", wider_than( 85, @item ) ), '', 'no line over 85' );
    $self->match_or_die( $item[1] // '', qr/^        Titleword/, 'the title wraps at 8 spaces' );
    $self->true_or_die( ( grep { $_ eq '        short text.' } @item ) ? 1 : 0, 'the text below it', join( "\n", @item ) );
    return 1;
}

sub test_pickup_files_line
{
    my ($self) = @_;
    my @p    = pickup( output( $self, 'A216', 'full' ) );
    my @item = item_lines( \@p, qr/^  - \[ \] Linked Idea$/ );
    $self->true_or_die( ( grep { $_ eq '        files: .plans/pickup/linked-notes.md' } @item ) ? 1 : 0, 'the files line', join( "\n", @p ) );
    $self->true_or_die( ( grep { $_ eq '  - [ ] an idea without a title' } @p ) ? 1 : 0, 'an untitled idea on its marker line' );
    return 1;
}

sub test_status_limit_settings
{
    my ($self) = @_;
    my $capped = output( $self, 'A217', 'capped' );
    my @s  = shipped($capped);
    my @p  = pickup($capped);
    my @i1 = item_lines( \@p, qr/^  - \[ \] Idea 1$/ );
    my $t1 = joined( @i1[ 1 .. $#i1 ] );
    $self->eq_or_die( scalar( grep {/^  - /} @s ),       2, 'Shipped entries' );
    $self->eq_or_die( scalar( grep {/^  - \[ \] /} @p ), 2, 'Pickup ideas' );
    $self->true_or_die( length($t1) <= 50, 'an idea within 50 characters', $t1 );
    $self->match_or_die( $t1, qr/…\z/, 'cut' );
    $self->true_or_die( result( $self, 'A217', 'items_word' )->{exit} != 0, 'a word for statusItemsMax is refused' );
    $self->match_or_die( output( $self, 'A217', 'items_word' ), qr/aapp\.statusItemsMax/, 'naming the key' );
    $self->true_or_die( result( $self, 'A217', 'text_zero' )->{exit} != 0, 'statusTextMax 0 is refused' );
    $self->match_or_die( output( $self, 'A217', 'text_zero' ), qr/aapp\.statusTextMax/, 'naming the key' );
    return 1;
}

sub test_status_shows_requests_waiting_for_approval
{
    my ($self) = @_;
    my $f     = $self->action('A218')->{facts};
    my $out   = output( $self, 'A218', 'full' );
    my @lines = split( /\n/, $out );
    my ($g) = grep { $lines[$_] =~ /\Q$f->{group}\E: / } 0 .. $#lines;
    $self->true_or_die( defined $g, 'the group is listed', $out );
    $self->match_or_die( $lines[ $g + 1 ] // '', qr/^ +1 request\(s\) wait for approval: aapp amend status \Q$f->{group}\E$/, 'the waiting line under the group' );
    $self->true_or_die( index( flat($out), "amendment request(s) wait for approval in $f->{group}" ) >= 0, 'the next action names the group' );
    $self->true_or_die( index( flat($out), "aapp amend approve $f->{group} <n>" ) >= 0, 'the next action names aapp amend approve', flat($out) );
    my $doc   = json_of( $self, 'A218', 'json' );
    my $group = json_plan( $doc, $f->{group} );
    $self->true_or_die( defined $group, "$f->{group} in the JSON" );
    $self->eq_or_die( $group->{requests}{pending},          1,         'pending requests on the group' );
    $self->eq_or_die( scalar( @{ $group->{must_rebase} } ), 0,         'must_rebase on the group' );
    $self->eq_or_die( $doc->{next_action}{kind},            'approve', 'next action' );
    return 1;
}

sub test_status_member_rereads_group_guide
{
    my ($self) = @_;
    my $f    = $self->action('A218')->{facts};
    my $mout = flat( output( $self, 'A218', 'member' ) );
    $self->true_or_die( index( $mout, "Bound to $f->{member}, member of group $f->{group}: re-read the group's specification before continuing: 'aapp group spec $f->{group}'" ) >= 0,
        'the member is told to re-read the specification through aapp group spec', $mout );
    $self->true_or_die( index( output( $self, 'A218', 'full' ), 'Bound to' ) < 0, 'not in the main checkout' );
    return 1;
}

sub test_plan_progress_tasks_count
{
    my ($self) = @_;
    $self->eq_or_die( join( ' ', @{ result( $self, 'A219', 'p1' )->{ret} } ), '2 5 tasks', 'progress' );
    return 1;
}

sub test_plan_progress_group_members_count
{
    my ($self) = @_;
    $self->eq_or_die( join( ' ', @{ result( $self, 'A219', 'p2' )->{ret} } ), '1 3 members', 'progress' );
    return 1;
}

sub test_status_briefing_shows_progress_rules
{
    my ($self) = @_;
    my $out = output( $self, 'A219', 'full' );
    $self->true_or_die( index( $out, 'P-1: P1-sample.md  (⚡ In Development · tasks 2/5)' ) >= 0, 'tasks of a plan in development', $out );
    $self->true_or_die( index( $out, 'P-2: P2-group.md  (🟣 Under Review · members 1/3)' ) >= 0,  'members of a group' );
    $self->true_or_die( index( $out, 'P-3: P3-review.md  (🟣 Under Review)' ) >= 0,               'a plan under review' );
    $self->true_or_die( index( $out, 'P-3: P3-review.md  (🟣 Under Review ·' ) < 0,               'shows no task count' );
    return 1;
}

sub test_status_briefing_shows_implemented_progress
{
    my ($self) = @_;
    $self->fresh_repo('status-implemented');
    AAPP::Tests::plan_write(
        '.plans/current/P8-impl.md',
        AAPP::Tests::plan_fixture(
            'Plan P-8: Impl',
            [ 'Plan ID' => 'P-8', Status => '🏁 Implemented', Base => 'main' ],
            [ 'Implementation Steps', '- [x] Task 1.1: a step.', '- [x] Task 1.2: a step.' ]
        )
    );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture: P-8 implemented' );
    my $out = AAPP::Tests::output_text( $self->verb_call('status') );
    $self->true_or_die( index( $out, 'P-8: P8-impl.md  (🏁 Implemented · tasks 2/2)' ) >= 0, 'an implemented plan shows its tasks', $out );
    return 1;
}

sub test_status_json_progress_record
{
    my ($self) = @_;
    my $doc = json_of( $self, 'A219', 'json' );
    $self->eq_or_die( progress_text( ( json_plan( $doc, 'P-1' ) // {} )->{progress} ), '2/5 tasks',   'P-1' );
    $self->eq_or_die( progress_text( ( json_plan( $doc, 'P-2' ) // {} )->{progress} ), '1/3 members', 'P-2' );
    $self->eq_or_die( progress_text( ( json_plan( $doc, 'P-3' ) // {} )->{progress} ), '0/2 tasks',   'P-3' );
    return 1;
}

sub test_plan_progress_empty_when_no_tasks
{
    my ($self) = @_;
    $self->eq_or_die( scalar( @{ result( $self, 'A219', 'p4' )->{ret} } ), 0, 'no progress' );
    my $p4 = json_plan( json_of( $self, 'A219', 'json' ), 'P-4' );
    $self->true_or_die( defined $p4, 'P-4 in the JSON' );
    $self->eq_or_die( progress_text( $p4->{progress} ), 'null', 'its progress' );
    return 1;
}

sub test_frozen_group_next_action_names_group_start
{
    my ($self) = @_;
    $self->fresh_repo('frozen-group-next');
    my ($gid) = $self->group_drafted('next-group');
    AAPP::Tests::write_text( '.plans/pickup.md', "# Pickup\n" );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: no pickup idea' );
    my $r = $self->verb_call( 'status', 'json' );
    my ( undef, $doc ) = AAPP::JSON::decode( $r->{out} );
    my $next = ref($doc) eq 'HASH' ? $doc->{next_action} // {} : {};
    $self->eq_or_die( $next->{command} // '', "aapp group start $gid", 'the next action starts the group', $r->{out} );
    return 1;
}

sub test_status_group_shows_landing_branch
{
    my ($self) = @_;
    $self->fresh_repo('landing-branch');
    my ( $fid, undef, $parent ) = $self->group_drafted('feature-group');
    my ($pid) = $self->group_drafted( 'parent-group', 'unfrozen' );
    $self->eq_or_die( $self->verb_call( 'group', 'landing', $pid, 'parent' )->{exit}, 0, 'the second group lands on its parent' );
    $self->eq_or_die( $self->verb_call( 'plan', 'freeze', $pid )->{exit}, 0, 'frozen' );
    foreach my $gid ( $fid, $pid ) {
        my $s = $self->verb_call( 'group', 'start', $gid, 'base', $parent );
        $self->eq_or_die( $s->{exit}, 0, "$gid started: $s->{out}$s->{err}" );
    }
    my $out = $self->verb_call('status')->{out};
    $self->match_or_die( $out, qr/\Q$fid\E: \S+  \(⚡ In Development · on feature\/feature-group/, 'the feature group names its feature branch' );
    $self->match_or_die( $out, qr/\Q$pid\E: \S+  \(⚡ In Development · on \Q$parent\E/, 'the parent group names its parent' );
    return 1;
}

sub test_status_shows_open_refresh
{
    my ($self) = @_;
    $self->fresh_repo('open-refresh');
    my ( $gid, $file ) = $self->group_drafted( 'holder', 'unfrozen' );
    my $lone = drafted( $self, 'lone' );
    my $u = sub { return "- **U$_[0]** 2026-12-01 · `ARCHITECTURE.md` · § ## Part $_[0] · changed by P-900 (`1234567`) — $_[1]" };
    $self->perl_call( {}, 'AAPP::Plan', 'ledger_append', $file, 'refreshes', $u->(@$_) ) for [ 1, 'refreshed' ], [ 2, 'open' ], [ 3, 'open' ];
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: refresh lines' );
    $self->match_or_die( $self->verb_call('status')->{out}, qr/\Q$gid\E: [^•]*2 section\(s\) to refresh \(U2, U3\): aapp group refresh \Q$gid\E/, 'the open lines under their group, with the command' );
    my %record = map { ( $_->{id} => $_ ) } @{ status_json($self)->{plans}{items} };
    $self->eq_or_die( $record{$gid}{refreshes}, 2, 'the number of open lines' );
    $self->true_or_die( exists $record{$lone}{refreshes} && !defined $record{$lone}{refreshes}, 'null for a plan that is no group' );
    return 1;
}

# Usage     : my $id = drafted($self, 'slug')
# Purpose   : A plan drafted in the current test repository.
# Returns   : Its id.
sub drafted
{
    my ( $self, $slug ) = @_;
    my $id = 'P-' . ( $self->ok_cmd( 'git', 'config', 'aapp.planId' )->{out} =~ s/\s+$//r );
    $self->ok_cmd( 'aapp', 'draft', $slug );
    return $id;
}

# Usage     : my $doc = status_json($self)
# Purpose   : The briefing's JSON document in the current test repository.
# Returns   : The data, {} when it is not one object.
sub status_json
{
    my ($self) = @_;
    my ( undef, $doc ) = AAPP::JSON::decode( $self->verb_call( 'status', 'json' )->{out} );
    return ref($doc) eq 'HASH' ? $doc : {};
}

sub test_board_follows_queue_for_members
{
    my ($self) = @_;
    $self->fresh_repo('queued-members');
    my ($gid) = $self->group_drafted( 'queue-group', 'unfrozen' );
    my @mid = map { drafted( $self, "member-$_" ) } qw(a b c);
    $self->ok_cmd( 'aapp', 'group', 'add', $gid, $_, 'last', "member $_" ) for @mid;
    $self->ok_cmd( 'aapp', 'plan', 'queue', $_ ) for @mid[ 2, 1 ];
    my ($group) = grep { ( $_->{id} // '' ) eq $gid } @{ status_json($self)->{plans}{items} // [] };
    my @shown = map { $_->{id} } @{ ( $group // {} )->{members} // [] };
    $self->eq_or_die( "@shown", "@mid[2, 1, 0]", 'the queued members first, in the queue\'s order, then the rest' );
    my @lines = grep {/\b(?:\Q$mid[0]\E|\Q$mid[1]\E|\Q$mid[2]\E): /} split( /\n/, $self->verb_call( 'status', 'plans' )->{out} );
    $self->eq_or_die( join( ' ', map { /\b(P-[0-9]+): / ? $1 : '' } @lines ), "@mid[2, 1, 0]", 'the board in the same order' );
    return 1;
}

sub test_roadmap_first_three_of_queue
{
    my ($self) = @_;
    $self->fresh_repo('roadmap-queue');
    my @id = map { drafted( $self, "road-$_" ) } 1 .. 4;
    $self->ok_cmd( 'aapp', 'plan', 'queue', $_ ) for reverse @id;
    my $roadmap = status_json($self)->{overview}{roadmap_plans} // [];
    $self->eq_or_die( "@{$roadmap}", "@id[3, 2, 1]", 'the first three of plans_road_map.md' );
    $self->match_or_die( $self->verb_call( 'status', 'short' )->{out}, qr/Roadmap: \Q$id[3], $id[2], $id[1]\E\)/, 'the overview line names them' );
    return 1;
}

# Usage     : seed_corrections($self, 'repo-name')
# Purpose   : In a fresh repository: archived plan P-152 in done/, the development branch 'develop', its
#             correction C1 requested and C2 approved (its mini plan open), each through the verbs; the
#             pickup queue emptied.
# Returns   : 1
sub seed_corrections
{
    my ( $self, $name ) = @_;
    $self->fresh_repo($name);
    AAPP::Tests::plan_write(
        '.plans/done/P152-old.md',
        AAPP::Tests::plan_fixture(
            'Plan P-152: Old', [ 'Target Issue' => 'none', 'Plan ID' => 'P-152', Status => '✅ Done', Base => 'main' ],
            [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, '- [x] `src/a.py` -> shipped' ]
        )
    );
    AAPP::Tests::write_text( '.plans/pickup.md', "# Pickup\n" );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture: archived P-152', '--no-verify' );
    my $branch = $self->ok_cmd( 'git', 'rev-parse', '--abbrev-ref', 'HEAD' )->{out} =~ s/\s+\z//r;
    $self->ok_cmd( 'git', 'branch', 'develop', 'HEAD' ) if $branch ne 'develop';
    $self->eq_or_die( $self->verb_call( 'amend', 'archived', 'P-152', 'file', 'src/a.py', 'fix a' )->{exit}, 0, 'C1 requested' );
    $self->eq_or_die( $self->verb_call( 'amend', 'archived', 'P-152', 'file', 'src/b.py', 'fix b' )->{exit}, 0, 'C2 requested' );
    my $app = $self->verb_call( 'amend', 'approve', 'P-152', '2' );
    $self->eq_or_die( $app->{exit}, 0, 'C2 approved: ' . $app->{err} );
    return 1;
}

sub test_status_lists_open_corrections
{
    my ($self) = @_;
    seed_corrections( $self, 'open-corrections' );
    my $out = flat( $self->verb_call('status')->{out} );
    $self->true_or_die( index( $out, 'P-152 C1 (by —): waits for approval: aapp amend approve P-152 1' ) >= 0, 'C1 waits for approval', $out );
    $self->true_or_die( index( $out, 'P-152 C2 (by —): in work in .workspace/amend-P152-C2' ) >= 0, 'C2 is in work', $out );
    my $doc = status_json($self);
    $self->eq_or_die( $doc->{next_action}{command} // '', 'aapp amend approve P-152 1', 'the next action approves C1' );
    $self->eq_or_die( $doc->{next_action}{kind} // '', 'approve', 'its kind' );
    return 1;
}

sub test_status_corrections_not_queued_plans
{
    my ($self) = @_;
    seed_corrections( $self, 'corrections-not-queued' );
    my $rm = AAPP::Tests::read_text('.plans/plans_road_map.md') =~ s/^### Normal$/### Normal\n- `P-77` Gone/mr;
    AAPP::Tests::write_text( '.plans/plans_road_map.md', $rm );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qam', 'fixture: a queued plan that left current/', '--no-verify' );
    my $out = flat( $self->verb_call('status')->{out} );
    $self->true_or_die( index( $out, 'Queued plan P-152 is not in .plans/current/' ) < 0, 'a correction line raises no notice', $out );
    $self->true_or_die( index( $out, 'Queued plan P-77 is not in .plans/current/' ) >= 0, 'a queued plan missing from current/ still does', $out );
    return 1;
}

sub test_unknown_token_refused
{
    my ($self) = @_;
    $self->fresh_repo('status-sideways');
    my $r = $self->verb_call( 'status', 'sideways' );
    $self->eq_or_die( $r->{exit}, 1,  'exit' );
    $self->eq_or_die( $r->{out},  '', 'no output' );
    $self->match_or_die( $r->{err}, qr/'sideways'.*see 'aapp help status'/, 'pointing to aapp help status' );
    return 1;
}

sub test_status_warns_unsigned_local
{
    my ($self) = @_;
    my $full = flat( output( $self, 'A220', 'full' ) );
    $self->eq_or_die( result( $self, 'A220', 'full' )->{exit}, 0, 'the briefing still runs' );
    $self->match_or_die( $full, qr/Commits here would not be signed, and aapp\.requireGpgSigning requires it: commit\.gpgsign=false in local \S+\. Fix: git config --local --unset commit\.gpgsign\./,
        'one line for the setting' );
    $self->match_or_die( $full, qr/Branch '[^']+' holds \d+ unsigned commits? no remote has, the oldest [0-9a-f]{12}; sign them before they are pushed\./, 'one per branch, with the count and the oldest' );
    $self->true_or_die( index( $full, 'Commits here would not be signed' ) < index( $full, '[3/4] PLANS' ), 'above Plans', $full );
    foreach my $name (qw(short plans off)) {
        $self->true_or_die( output( $self, 'A220', $name ) !~ /unsigned|would not be signed/, "none in '$name'", output( $self, 'A220', $name ) );
    }
    return 1;
}

sub test_status_names_unrecorded
{
    my ($self) = @_;
    $self->fresh_repo('status-unrecorded');
    my %sha;
    foreach my $case ( [ 'P-31', '⚡ In Development' ], [ 'P-32', '🏁 Implemented' ], [ 'P-33', '🔷 Frozen' ] ) {
        my ( $id, $status ) = @{$case};
        $sha{$id} = $self->commit_in( '.', "$id.txt", "text\n", "feat: $id" );
        AAPP::Tests::plan_write( '.plans/current/' . ( $id =~ s/-//r ) . '-demo.md',
            AAPP::Tests::plan_fixture( "Plan $id: Demo", [ 'Plan ID' => $id, Status => $status, Base => 'none', Commits => '`' . substr( $sha{$id}, 0, 8 ) . '`' ] ) );
    }
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture: plans' );
    $self->true_or_die( index( $self->verb_call('status')->{out}, 'did not pass' ) < 0, 'without a record: no line' );
    AAPP::Tests::write_text( '.git/aapp-commits', "started 1000000000\n" );
    my $r = $self->verb_call('status');
    my ( $dev, $implemented ) = map { substr( $sha{$_}, 0, 7 ) } 'P-31', 'P-32';
    $self->eq_or_die( $r->{exit}, 0, 'the briefing runs' );
    $self->match_or_die( flat( $r->{out} ), qr/Commits that did not pass the kit's checks: P-31 \($dev\); P-32 \($implemented\)\. 'aapp done' refuses them; check and record them: aapp commit adopt <sha>\.\.\. plan <id>/,
        'one line for both, none for the frozen plan' );
    AAPP::Tests::write_text( '.git/aapp-commits', join( '', map {"$_\n"} 'started 1000000000', values %sha ) );
    $self->true_or_die( index( $self->verb_call('status')->{out}, 'did not pass' ) < 0, 'recorded: no line' );
    return 1;
}

sub test_status_names_wrong_links
{
    my ($self) = @_;
    $self->fresh_repo('status-links');
    $self->ok_cmd( 'git', 'config', 'core.hooksPath', '.githooks' );
    my $line = sub {
        my $r = $self->verb_call( 'status', @_ );
        my ($said) = flat( $r->{out} . $r->{err} ) =~ /(Kit files: .*?hook setup of your own\.)/;
        return $said // '';
    };
    $self->eq_or_die( $line->(), '', 'none in a right project' );

    my $engine = '.githooks/aapp-pre-commit';
    my $skill  = '.agents/skills/aapp-status';
    my ( $engine_from, $skill_from ) = ( readlink($engine), readlink($skill) );
    unlink( $engine, $skill ) == 2 or die "cannot remove the links: $!\n";
    AAPP::Tests::write_text( $engine, AAPP::Tests::read_text($engine_from) );
    AAPP::Tests::copy_tree( $skill_from, $skill );
    $self->eq_or_die( $line->(), '', 'none with copies in place of links' );

    AAPP::Tests::write_text( $engine, "#!/bin/sh\nexit 0\n" );
    my $said = $line->();
    $self->match_or_die( $said, qr/not the installed kit's: \Q$engine\E\. Run 'aapp init'/, 'a replaced link is named, with the way out' );
    $self->true_or_die( $said !~ /core\.hooksPath/, 'the hooks path is right', $said );
    $self->match_or_die( $line->('json'), qr/\Q$engine\E/, 'under json a step line' );
    $self->eq_or_die( $line->($_), '', "none in '$_'" ) foreach qw(short plans);
    AAPP::Tests::write_text( "$skill/SKILL.md", "changed\n" );
    unlink('.githooks/blast-radius-guard');
    symlink( '/nonexistent/guard', '.githooks/blast-radius-guard' ) or die "cannot link: $!\n";
    $said = $line->();
    $self->match_or_die( $said, qr/\Q$_\E/, "$_ is named" ) foreach $engine, '.githooks/blast-radius-guard', $skill;
    $self->eq_or_die( $self->verb_call('init')->{exit}, 0, 'init runs' );
    $self->eq_or_die( $line->(), '', 'and puts them right' );

    $self->ok_cmd( 'git', 'config', 'core.hooksPath', 'elsewhere' );
    $self->match_or_die( $line->(), qr/git runs no kit hook \(core\.hooksPath is 'elsewhere'\)\. Run 'aapp init'/, 'a changed hooks path is named' );
    AAPP::Tests::write_text( 'lefthook.yml', "pre-commit:\n  commands:\n    aapp:\n      run: ./.githooks/aapp-pre-commit\n" );
    $self->eq_or_die( $line->(), '', "a hook manager that runs the kit's engine is right" );
    return 1;
}

sub test_status_names_registry_difference
{
    my ($self) = @_;
    $self->fresh_repo('status-hooks');
    my $line = sub {
        my $r = $self->verb_call( 'status', @_ );
        my @said = flat( $r->{out} . $r->{err} ) =~ /(This machine's hooks are not the team's: .*?then: aapp hooks [^\[\n]*?)(?= {2}|\n|\[|\z)/g;
        $self->true_or_die( @said < 2, 'one line at most', "@said" );
        return $said[0] // '';
    };
    my $hooks = sub { my $r = $self->verb_call( 'hooks', @_ ); return $self->eq_or_die( $r->{exit}, 0, "hooks @_: $r->{out}$r->{err}" ); };
    $self->eq_or_die( $line->(), '', 'none without hooks' );

    File::Path::make_path('.agents/hooks');
    foreach my $name (qw(gate.sh old.sh own.sh)) {
        AAPP::Tests::write_text( ".agents/hooks/$name", "#!/bin/sh\nexit 0\n" );
        chmod( 0755, ".agents/hooks/$name" ) or die "cannot chmod $name: $!\n";
    }
    $hooks->( 'add', '.agents/hooks/gate.sh', 'event', 'pre-done' );
    $hooks->( 'add', '.agents/hooks/old.sh',  'event', 'post-done' );
    $hooks->( 'add', '.agents/hooks/own.sh',  'event', 'post-done', 'local' );
    $self->eq_or_die( $line->(), '', 'none while they agree, a local hook apart' );

    my $team = '.agents/hooks/registry.tsv';
    my $text = AAPP::Tests::read_text($team);
    $text =~ s/^(pre-done\t.*\t)10\tgate$/${1}900\tgate/m or die "no gate line\n";
    $text =~ s/^post-done\t.*\n//m or die "no old line\n";
    AAPP::Tests::write_text( $team, $text );
    foreach my $how ( [], ['json'] ) {
        my $said = $line->( @{$how} );
        $self->match_or_die( $said, qr{pre-done \.agents/hooks/gate\.sh \(registered otherwise here\)}, "the changed hook (@{$how})" );
        $self->match_or_die( $said, qr{post-done \.agents/hooks/old\.sh \(only here}, "the one only here (@{$how})" );
        $self->match_or_die( $said, qr{then: aapp hooks add; aapp hooks remove \.agents/hooks/old\.sh event post-done}, "the commands (@{$how})" );
    }
    $self->eq_or_die( $line->($_), '', "none in '$_'" ) foreach qw(short plans);
    return 1;
}

sub test_status_names_unread_settings
{
    my ($self) = @_;
    $self->fresh_repo('status-settings');
    local %ENV = %ENV;
    my $top = "$self->{scratch}/status-machine";
    @ENV{qw(AAPP_SYS_CONF_DIR AAPP_USER_CONF_DIR AAPP_SYSTEM_PREFIX)} = ( "$top/etc", "$top/user", "$top/usr" );
    my $line = sub {
        my $r = $self->verb_call( 'status', @_ );
        my @said = flat( $r->{out} . $r->{err} ) =~ /(Settings that do not count on this machine.*?clear these with: (?:(?:aapp|git) config [^;\[\n]*?;? ?)+)(?= {2}|\n|\[|\z)/g;
        $self->true_or_die( @said < 2, 'one line at most', "@said" );
        return $said[0] // '';
    };
    $self->ok_cmd( 'git', 'config', 'aapp.integrate',     'ff' );
    $self->ok_cmd( 'git', 'config', 'aapp.protectStable', 'true' );
    File::Path::make_path( "$top/user", "$top/etc", "$top/usr/share/aapp-kit/lib/AAPP" );
    AAPP::Tests::write_text( "$top/user/main.conf", "[aapp]\nfixMaxFiles = 99\naiNotes = true\n" );
    $self->eq_or_die( $line->(), '', 'none on a home install' );

    AAPP::Tests::write_text( "$top/usr/share/aapp-kit/lib/AAPP/JSON.pm", "1;\n" );
    foreach my $how ( [], ['json'] ) {
        my $said = $line->( @{$how} );
        $self->match_or_die( $said, qr/aapp\.integrate \(git config\)/, "the value in git config (@{$how})" );
        $self->match_or_die( $said, qr/aapp\.fixMaxFiles \(the user's main\.conf\)/, "the one of the user (@{$how})" );
        $self->match_or_die( $said, qr/aapp config set <key> <value>.*aapp config unset integrate project; aapp config unset fixMaxFiles user all/, "the commands (@{$how})" );
        $self->true_or_die( $said !~ /protectStable|aiNotes/, "none that is as the default or counts (@{$how})", $said );
    }
    $self->eq_or_die( $line->($_), '', "none in '$_'" ) foreach qw(short plans);
    AAPP::Tests::write_text( "$top/etc/main.conf", "[aapp]\nintegrate = ff\nfixMaxFiles = 99\n" );
    $self->eq_or_die( $line->(), '', "none once the system's file has the same values" );
    $self->ok_cmd( 'git', 'config', '--unset', 'aapp.integrate' );
    $self->ok_cmd( 'git', 'config', '--global', 'aapp.integrate', 'squash' );
    $self->match_or_die( $line->(), qr/clear these with: git config --global --unset-all aapp\.integrate/, "one in the user's own git config is cleared there" );
    $self->ok_cmd( 'git', 'config', '--global', '--unset', 'aapp.integrate' );
    return 1;
}

# Usage     : my $comp = linked_pair($self, 'status-pair')
# Purpose   : A companion repository with one plan in development, hosted by a parent project, which is
#             entered.
# Returns   : The companion's path; dies when a step fails.
sub linked_pair
{
    my ( $self, $name ) = @_;
    $self->fresh_repo("$name-comp");
    my $comp = Cwd::getcwd();
    AAPP::Tests::plan_write( '.plans/current/P4-lens.md', AAPP::Tests::plan_fixture( 'Plan P-4: Lens Work', [ 'Plan ID' => 'P-4', Status => '⚡ In Development', Base => 'main', Worktree => '.workspace/P4 (plan/P4-lens)' ] ) );
    AAPP::Tests::plan_write( '.plans/current/P5-idle.md', AAPP::Tests::plan_fixture( 'Plan P-5: Idle', [ 'Plan ID' => 'P-5', Status => '🔷 Frozen', Base => 'none' ] ) );
    $self->ok_cmd( 'git', '-C', '.plans', 'add', '-A' );
    $self->ok_cmd( 'git', '-C', '.plans', 'commit', '-qm', 'fixture: plans' );
    $self->fresh_repo("$name-parent");
    my $r = $self->verb_call( 'companion', 'add', 'lens', $comp );
    die AAPP::Tests::where() . ": companion add exited $r->{exit}\n" . AAPP::Tests::output_text($r) if $r->{exit} != 0;
    return $comp;
}

sub test_status_shows_companions
{
    my ($self) = @_;
    my $comp = linked_pair( $self, 'status-pair' );
    my $root = Cwd::getcwd();
    AAPP::Tests::write_text( '.workspace/companion/lens/draft.txt', "draft\n" );
    my $mark = "$self->{scratch}/companion-hook.$$";
    AAPP::Tests::write_text( "$self->{scratch}/hook.$$.sh", "#!/bin/sh\necho ran >> '$mark'\n" );
    chmod( 0755, "$self->{scratch}/hook.$$.sh" );
    AAPP::Tests::write_registry( AAPP::Tests::registry_line( 'post-companion-status', "$self->{scratch}/hook.$$.sh", 10, 'local' ) );

    my $r   = $self->verb_call('status');
    my $out = flat( $r->{out} );
    $self->eq_or_die( $r->{exit}, 0, 'status exits 0: ' . $r->{err} );
    $self->match_or_die( $out, qr{Companions:.*lens \[worktree\] \.workspace/companion/lens \(companion/status-pair-parent\) · ahead 0, behind 0 · 1 uncommitted}, 'the companion, its folder, branch and counts' );
    $self->match_or_die( $out, qr{P-4: Lens Work \(⚡ In Development → \.workspace/P4\)}, 'its plan in development' );
    $self->true_or_die( index( $out, 'P-5: Idle' ) < 0, 'not its frozen plan', $out );
    $self->true_or_die( !-e $mark, 'no post-companion-status hook ran' );
    $self->true_or_die( !( grep { $_->{command} eq 'companion' } @{ $r->{events} } ), 'and no companion event is logged' );
    $self->true_or_die( index( $self->verb_call( 'status', $_ )->{out}, 'Companions:' ) < 0, "none in '$_'" ) foreach qw(short plans);
    my ( undef, $doc ) = AAPP::JSON::decode( $self->verb_call( 'status', 'json' )->{out} );
    my $c = $doc->{companions}[0];
    $self->eq_or_die( join( '|', @{$c}{qw(name mode path branch dirty ahead behind)} ), "lens|worktree|$root/.workspace/companion/lens|companion/status-pair-parent|1|0|0", 'the same in the JSON' );
    $self->eq_or_die( join( '|', map { @{$_}{qw(id title status worktree)} } @{ $c->{plans} } ), 'P-4|Lens Work|in-development|.workspace/P4', 'its plans too' );

    $self->verb_call( 'companion', 'status' );
    $self->true_or_die( -e $mark, 'aapp companion status still runs the hook' );
    return 1;
}

sub test_status_shows_parent
{
    my ($self) = @_;
    my $comp = linked_pair( $self, 'status-up' );
    my $root = Cwd::getcwd();
    foreach my $dir ( $comp, "$root/.workspace/companion/lens" ) {
        $self->in_dir(
            $dir,
            sub {
                my $out = flat( $self->verb_call('status')->{out} );
                $self->match_or_die( $out, qr{Parent: status-up-parent \(\Q$root\E\)}, "the parent's name and path, asked in $dir" );
                my ( undef, $doc ) = AAPP::JSON::decode( $self->verb_call( 'status', 'json' )->{out} );
                $self->eq_or_die( join( '|', map { @{$_}{qw(name path)} } @{ $doc->{parents} } ), "status-up-parent|$root", 'the same in the JSON' );
            }
        );
    }
    my $out = $self->verb_call('status')->{out};
    $self->true_or_die( index( $out, 'Parent:' ) < 0, 'none in a repository without a parent', $out );
    return 1;
}

sub test_status_companion_mismatch
{
    my ($self) = @_;
    my $comp = linked_pair( $self, 'status-gone' );
    my $root = Cwd::getcwd();
    AAPP::Tests::write_text( '.agents/PROJECT.MD',      "# Rules\n\n## Companions\n\n* **Companion:** far\n" );
    AAPP::Tests::write_text( "$comp/.agents/PROJECT.MD", "# Rules\n\n## Companions\n\n* **Companion Parent:** upstream\n" );
    my $r   = $self->verb_call('status');
    my $out = flat( $r->{out} );
    $self->eq_or_die( $r->{exit}, 0, 'a mismatch is no failure' );
    $self->match_or_die( $out, qr/'far'[^.]*not linked here[^.]*: aapp companion add far <path>/, 'a companion the project names and this clone lacks' );
    $self->true_or_die( $out !~ /companion remove far/, 'remove is never suggested for it', $out );
    $self->in_dir( $comp, sub {
        my $there = flat( $self->verb_call('status')->{out} );
        $self->match_or_die( $there, qr/'upstream'[^.]*not linked here/, 'the companion says so of a parent' );
        $self->true_or_die( $there !~ /companion remove/, 'without remove', $there );
    } );
    File::Path::remove_tree('.workspace/companion/lens');
    $r   = $self->verb_call('status');
    $out = flat( $r->{out} );
    $self->eq_or_die( $r->{exit}, 0, 'nor is a missing folder' );
    $self->match_or_die( $out, qr/'lens'.*missing.*aapp companion add lens <new-path>.*aapp companion remove lens/, 'a missing folder names both ways out' );
    rename( $root, "$root.moved" ) or die "cannot move $root: $!\n";
    chdir($comp) or die "cannot enter $comp: $!\n";
    $out = flat( $self->verb_call('status')->{out} );
    $self->match_or_die( $out, qr/parent 'status-gone-parent'.*missing/i, 'a parent that moved is a warning in the companion' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
