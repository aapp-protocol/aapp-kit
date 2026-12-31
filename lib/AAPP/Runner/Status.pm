package AAPP::Runner::Status;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use POSIX ();
use Time::Local ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR CONFIG_PREFIX DEFAULT_STATUS_ITEMS_MAX DEFAULT_STATUS_TEXT_MAX);
use AAPP::Config ();
use AAPP::Git::Config ();
use AAPP::Settings ();
use AAPP::Amend ();
use AAPP::Doc::Head ();
use AAPP::Hook ();
use AAPP::Implemented ();
use AAPP::KitFiles ();
use AAPP::Logger ();
use AAPP::MiniPlan ();
use AAPP::Paths ();
use AAPP::Pause ();
use AAPP::Plan ();
use AAPP::Output ();
use AAPP::Text ();
use AAPP::State ();
use AAPP::Adoption ();
use AAPP::JSON ();
use AAPP::Runner ();
use AAPP::Runner::Companion ();
use AAPP::Runner::Companion::Status ();
use AAPP::Signing ();
use AAPP::Util ();

our $COMMAND = 'status';

# 'status [ short | plans ]'
our %SPEC = (
    verb   => 'status',
    tokens => [qw(short plans)],
    texts  => 0,
);

# Usage     : AAPP::Runner::Status->run([ 'short' | 'plans' ])
# Purpose   : Context Recovery briefing across all 4 pillars (Shipped, Issues, Plans, Pickup):
#             'short' the one-line overview, 'plans' the plan board alone; under json the document of
#             docs/reference/08-output-json.md.
# Returns   : The result: the briefing's document as data, the board as the view (under json its
#             notices are step lines); a refusal for a usage error or an invalid setting.
sub run
{
    my ( $class, @args ) = @_;
    my ( $a_rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $a_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my $is_json  = $AAPP::Runner::global_json ? 1 : 0;
    my $is_short = $parsed->{tokens}{short} ? 1 : 0;
    my $is_plans = $parsed->{tokens}{plans} ? 1 : 0;
    if ( $is_short + $is_plans + $is_json > 1 ) {
        return AAPP::Runner::refusal("Usage: aapp status [ short | plans ]: one of them, and neither with json (the overview is the JSON's `overview`); see 'aapp help status'");
    }

    my $paths = AAPP::Paths::resolve();
    my $root  = $paths->{root};
    if ( !defined $root || !-d $root ) {
        return AAPP::Runner::refusal("Not inside a git repository.");
    }

    # Configuration limits
    my ( $width, $items_max, $text_max );
    if ( !$is_short ) {
        if ($is_json) {
            my $v = AAPP::Config::get('aapp.statusItemsMax');
            if ( defined $v && $v ne '' && ( $v =~ /\D/ || $v < 1 ) ) {
                return AAPP::Runner::refusal("aapp.statusItemsMax is '$v'; it must be a whole number of at least 1.");
            }
            $items_max = defined $v && $v ne '' ? int($v) : DEFAULT_STATUS_ITEMS_MAX;

            my $local_path = AAPP::Config::get('aapp.jsonLocalPath');
            if ( defined $local_path && $local_path ne '' && $local_path ne 'true' && $local_path ne 'false' ) {
                return AAPP::Runner::refusal("aapp.jsonLocalPath is '$local_path'; it must be true or false.");
            }
        } else {
            my ( $w_rc, $w_val ) = AAPP::Output::out_width();
            if ( $w_rc != RETURN_OK ) {
                return AAPP::Runner::refusal($w_val);
            }
            $width = $w_val;

            my $iv = AAPP::Config::get('aapp.statusItemsMax');
            if ( defined $iv && $iv ne '' && ( $iv =~ /\D/ || $iv < 1 ) ) {
                return AAPP::Runner::refusal("aapp.statusItemsMax is '$iv'; it must be a whole number of at least 1.");
            }
            $items_max = defined $iv && $iv ne '' ? int($iv) : DEFAULT_STATUS_ITEMS_MAX;

            my $tv = AAPP::Config::get('aapp.statusTextMax');
            if ( defined $tv && $tv ne '' && ( $tv =~ /\D/ || $tv < 1 ) ) {
                return AAPP::Runner::refusal("aapp.statusTextMax is '$tv'; it must be a whole number of at least 1.");
            }
            $text_max = defined $tv && $tv ne '' ? int($tv) : DEFAULT_STATUS_TEXT_MAX;
        }
    }

    my $ctx = {
        root       => $root,
        paths      => $paths,
        plans_dir  => $paths->{plans_dir} // "$root/.plans",
        common_dir => $paths->{common_dir} // "$root/.git",
        width      => $width // 85,
        items_max  => $items_max // 5,
        text_max   => $text_max // 220,
    };

    my @notices;

    # Side effects: sync issue tracker if present
    if ( !$ENV{AAPP_PLUGIN_STEP} && -d "$ctx->{root}/.agents/skills/aapp-issue-tracker" ) {
        eval {
            require AAPP::Issue;
            my $sync_out = '';
            open my $sfh, '>', \$sync_out;
            local *STDOUT = $sfh;
            local *STDERR = $sfh;
            AAPP::Issue::issue_sync( 0, 0 );
            close $sfh;
            foreach my $line ( split /\n/, $sync_out ) {
                $line =~ s/^\[\s*[A-Z]+\s*\]\s*//;
                if ( $line =~ /\S/ ) {
                    push @notices, {
                        section => 'issues',
                        place   => 'after',
                        level   => 'info',
                        text    => $line,
                    };
                }
            }
        };
    }

    # Side effects: unblock landed fixes
    my @unblocked_plans;
    if ( -d "$ctx->{plans_dir}/current" ) {
        eval {
            require AAPP::Issue;
            my $said = '';
            open my $fh, '>', \$said;
            local *STDOUT = $fh;
            local *STDERR = $fh;
            AAPP::Issue::issue_unblock_landed(0);
            close $fh;
            foreach my $line ( split /\n/, $said ) {
                $line =~ s/^\[\s*[A-Z]+\s*\]\s*//;
                if ( $line =~ /\S/ ) {
                    if ( $line =~ /^(\S+)\s+no longer waits for/ ) {
                        push @unblocked_plans, $1;
                    }
                    push @notices, {
                        section => 'plans',
                        place   => 'before',
                        level   => 'info',
                        text    => $line,
                    };
                }
            }
        };
    }

    # P-148: unsigned commits while signing is required (the full briefing and json; short and plans
    # stay as they are).
    if ( !$is_short && !$is_plans ) {
        my ( $s_rc, $s_why ) = _collect_signing( $ctx, \@notices );
        return AAPP::Runner::refusal($s_why) if $s_rc != RETURN_OK;
        _collect_kit_links( \@notices );
        _collect_registry( \@notices );
        _collect_unread_settings( \@notices );
        _collect_unrecorded( $ctx, \@notices );
    }

    # Linked repositories (the full briefing and json)
    my $links = $is_short || $is_plans ? { companions => [], parents => [] } : _collect_links( \@notices );

    # Collect pillar data
    my $pause     = _collect_pause($ctx);
    my $templates = _collect_templates($ctx);
    my $shipped   = _collect_shipped($ctx);
    my $issues    = _collect_issues( $ctx, \@notices );
    my $plans     = _collect_plans( $ctx, \@notices );
    my $pickup    = _collect_pickup( $ctx, \@notices );
    my $adoption  = _collect_adoption($ctx);
    my $offline   = _collect_offline($ctx);

    # Overview counts
    my $next_issue_ids = [ map { $_->{id} } @{ $issues->{queue} }[ 0 .. ( @{ $issues->{queue} } > 3 ? 2 : $#{ $issues->{queue} } ) ] ];
    my $roadmap_plan_ids = [ @{ $plans->{queue} }[ 0 .. ( @{ $plans->{queue} } > 3 ? 2 : $#{ $plans->{queue} } ) ] ];

    my $overview = {
        issues        => scalar( AAPP::Issue::active_ids() ),
        next_issues   => $next_issue_ids,
        plans         => scalar( grep { $_->{depth} == 0 } @{ $plans->{items} } ),
        roadmap_plans => $roadmap_plan_ids,
        pickup        => $pickup->{total},
        adoption      => $adoption->{open},
    };

    my $next_action = _determine_next_action( $ctx, $pause, $pickup, $plans, $issues );

    # Telemetry data
    my $bound_plan = AAPP::State::active_plan_id() // '';
    my $group_guide_shown = ( grep { ref($_) eq 'HASH' && ( $_->{text} // '' ) =~ /re-read the group's specification/ } @notices ) ? 1 : 0;
    my @pending_requests;
    foreach my $p ( @{ $plans->{items} } ) {
        if ( defined $p->{requests} && ( $p->{requests}{pending} // 0 ) > 0 ) {
            push @pending_requests, $p->{id};
        }
    }

    my $event_name = $is_short ? 'short' : 'briefing';
    my $telemetry_data = {
        shipped_count       => scalar( @{ $shipped->{entries} } ),
        queued_issues_count => scalar( @{ $issues->{queue} } ),
        plans_count         => scalar( @{ $plans->{items} } ),
        pickup_count        => $pickup->{total},
        open_adoption_tasks => $adoption->{open},
        bound_plan          => $bound_plan,
        group_guide_shown   => $group_guide_shown,
        pending_requests    => \@pending_requests,
        unblocked_by_status => \@unblocked_plans,
        next_action         => $next_action->{kind},
    };

    my $data = _briefing_data( $overview, $templates, $pause, $shipped, $issues, $plans, $pickup, $adoption, $offline, $links, $next_action );
    my $view;
    if ($is_json) {
        AAPP::Logger::print_msg( $_->{level} eq 'warning' ? RETURN_WARN : RETURN_OK, $_->{text}, 1 ) foreach @notices;
    } elsif ($is_short) {
        $view = [ _render_overview_line($overview) ];
    } elsif ($is_plans) {
        $view = _plans_board_view( $ctx, $plans, \@notices );
    } else {
        $view = _terminal_view( $ctx, $overview, $templates, $pause, $shipped, $issues, $plans, $pickup, $adoption, $offline, $links, $next_action, \@notices );
    }
    AAPP::Logger::log_event( $COMMAND, $event_name, $telemetry_data );
    return { rc => RETURN_OK, message => '', data => $data, ( $view ? ( view => $view ) : () ) };
}

# Usage     : my ($rc, $why) = _collect_signing($ctx, \@notices)
# Purpose   : With aapp.requireGpgSigning on, a warning when commits here would not be signed and one per
#             branch holding unsigned commits no remote has (issues section, after: above Plans).
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) for a value that is not a boolean.
sub _collect_signing
{
    my ( $ctx, $notices ) = @_;
    my ( $r_rc, $on ) = AAPP::Signing::required();
    return ( RETURN_FAIL, $on ) if $r_rc != RETURN_OK;
    return ( RETURN_OK, '' ) if !$on;
    my @lines;
    my ( $w_rc, $will ) = AAPP::Signing::will_sign( $ctx->{root} );
    if ( $w_rc == RETURN_OK && !$will->{sign} ) {
        push @lines, "Commits here would not be signed, and $AAPP::Signing::KEY requires it: " . AAPP::Signing::setting_text($will) . '. Fix: ' . AAPP::Signing::fix_text($will) . '.';
    }
    my ( $u_rc, $report ) = AAPP::Signing::unsigned_local( $ctx->{root} );
    foreach my $branch ( $u_rc == RETURN_OK ? @{$report} : () ) {
        my $what = $branch->{count} == 1 ? '1 unsigned commit' : "$branch->{count} unsigned commits";
        push @lines, "Branch '$branch->{branch}' holds $what no remote has, the oldest " . substr( $branch->{oldest}, 0, 12 ) . '; sign them before they are pushed.';
    }
    push @{$notices}, map { { section => 'issues', place => 'after', level => 'warning', icon => '⚠️', text => $_ } } @lines;
    return ( RETURN_OK, '' );
}

# Usage     : _collect_kit_links(\@notices)
# Purpose   : One warning when git runs none of the kit's hooks here, or a link of this project does not
#             lead to the installed kit (issues section, after: above Plans). A project without
#             .githooks is not initialized and gets none.
# Returns   : 1
sub _collect_kit_links
{
    my ($notices) = @_;
    my $root = AAPP::Paths::resolve()->{primary_root};
    return 1 if !defined $root || !-d "$root/.githooks";
    my @wrong;
    if ( !AAPP::Adoption::_chk_hook_wiring($root) ) {
        my $path = AAPP::Config::git_get('core.hooksPath') // '';
        push @wrong, 'git runs no kit hook (core.hooksPath is ' . ( $path eq '' ? 'not set' : "'$path'" ) . ')';
    }
    my @links = AAPP::KitFiles::wrong_links($root);
    my $more  = @links > 3 ? ' and ' . ( @links - 3 ) . ' more' : '';
    push @wrong, 'not the installed kit\'s: ' . join( ', ', @links > 3 ? @links[ 0 .. 2 ] : @links ) . $more if @links;
    if (@wrong) {
        push @{$notices}, { section => 'issues', place => 'after', level => 'warning', icon => '⚠️',
            text => "Kit files: " . join( '; ', @wrong ) . ". Run 'aapp init': it links them again, and prints the line to add to a hook setup of your own." };
    }
    return 1;
}

# Usage     : _collect_registry(\@notices)
# Purpose   : One warning while the team's hook registry differs from this machine's, or one of them
#             cannot be read (issues section, after: above Plans).
# Returns   : 1
sub _collect_registry
{
    my ($notices) = @_;
    my ( $rc, $found ) = AAPP::Hook::registry_differences();
    return 1 if $rc == RETURN_OK && !@{$found};
    my $text = $found;
    if ( $rc == RETURN_OK ) {
        my %said = ( new => 'not registered here', changed => 'registered otherwise here', gone => "only here, not in the team's registry" );
        my @hooks = map {"$_->{hook}{event} $_->{hook}{path} ($said{ $_->{kind} })"} @{$found};
        my %seen;
        my @commands = grep { !$seen{$_}++ } map { $_->{command} } @{$found};
        $text = "This machine's hooks are not the team's: " . join( ', ', @hooks ) . '. Review them, then: ' . join( '; ', @commands );
    }
    push @{$notices}, { section => 'issues', place => 'after', level => 'warning', icon => '⚠️', text => $text };
    return 1;
}

# Usage     : _collect_unread_settings(\@notices)
# Purpose   : One warning on a system install while the project's git config or the user's main.conf sets a
#             guarded key to another value than the one in effect (issues section, after: above Plans).
# Returns   : 1
sub _collect_unread_settings
{
    my ($notices) = @_;
    return 1 if !AAPP::Paths::system_installed();
    my ( @said, @clear );
    foreach my $name ( grep { AAPP::Settings::is_guarded($_) } AAPP::Settings::names() ) {
        my $counts = join( "\0", AAPP::Config::get_all($name) );
        $counts = AAPP::Settings::find($name)->{default} // '' if !defined AAPP::Config::source($name);
        my $short = substr( $name, length(CONFIG_PREFIX) );
        foreach my $level ( AAPP::Config::unread($name) ) {
            my ( $source, @values ) = @{$level};
            next if $source =~ /^system:/ || join( "\0", @values ) eq $counts;
            push @said, "$name (" . ( $source eq 'repository' ? 'git config' : "the user's main.conf" ) . ')';
            my $from = $source eq 'repository' ? ( AAPP::Git::Config::config_origin($name) )[1]{scope} : '';
            push @clear, $from ne '' && $from ne 'local' ? "git config --$from --unset-all $name"
                : "aapp config unset $short " . ( $from ne '' ? 'project' : $source eq 'user:repo' ? 'user' : 'user all' );
        }
    }
    if (@said) {
        push @{$notices}, { section => 'issues', place => 'after', level => 'warning', icon => '⚠️',
            text => 'Settings that do not count on this machine, where only the system\'s main.conf sets them: ' . join( ', ', @said )
                . ". Set one that is meant with 'aapp config set <key> <value>'; clear these with: " . join( '; ', @clear ) };
    }
    return 1;
}

# Usage     : _collect_unrecorded($ctx, \@notices)
# Purpose   : One warning naming the plans in development or implemented that have commits without a record
#             of the kit's checks (plans section, before the board); 'done' refuses them.
# Returns   : 1
sub _collect_unrecorded
{
    my ( $ctx, $notices ) = @_;
    my @plans;
    foreach my $pf ( sort glob("\Q$ctx->{plans_dir}\E/current/*.md") ) {
        next if File::Basename::basename($pf) =~ /^000-/ || AAPP::MiniPlan::is_mini( File::Basename::basename( $pf, '.md' ) );
        next if !AAPP::Implemented::holds_targets( AAPP::Doc::Head->plan_doc($pf)->status_slug() // '' );
        my @hashes = AAPP::Plan::unrecorded_commits($pf) or next;
        push @plans, AAPP::Plan::id_of($pf) . ' (' . join( ', ', map { substr( $_, 0, 7 ) } @hashes ) . ')';
    }
    if (@plans) {
        push @{$notices}, { section => 'plans', place => 'before', level => 'warning', icon => '⚠️',
            text => "Commits that did not pass the kit's checks: " . join( '; ', @plans ) . ". 'aapp done' refuses them; check and record them: aapp commit adopt <sha>... plan <id>" };
    }
    return 1;
}

# Usage     : my $links = _collect_links(\@notices)
# Purpose   : The repositories linked with this one: its companions with their plans in flight, and the
#             parents it is a companion of; where the links and this clone disagree, a notice.
# Returns   : { companions => [ … ], parents => [ { name, path, missing }, … ] }
sub _collect_links
{
    my ($notices) = @_;
    my @companions;
    foreach my $name ( AAPP::Runner::Companion::names() ) {
        my $c = AAPP::Runner::Companion::Status::companion_read($name);
        $c->{plans} = [ $c->{missing} ? () : AAPP::State::plans_in_flight( $c->{path} ) ];
        push @companions, $c;
    }
    my @parents = map { { %{$_}, missing => AAPP::Runner::Companion::present( $_->{path} ) ? 0 : 1 } } AAPP::Runner::Companion::parents_of( AAPP::Paths::resolve()->{primary_root} );
    push @{$notices}, map { { section => 'companions', place => 'after', %{$_}, ( $_->{level} eq 'warning' ? ( icon => '⚠️' ) : () ) } } AAPP::Runner::Companion::mismatches();
    return { companions => \@companions, parents => \@parents };
}

sub _render_overview_line
{
    my ($ov) = @_;
    my $next = @{ $ov->{next_issues} } ? join( ', ', @{ $ov->{next_issues} } ) : 'none';
    my $rdm  = @{ $ov->{roadmap_plans} } ? join( ', ', @{ $ov->{roadmap_plans} } ) : 'none';
    my $line = "📊 Overview: $ov->{issues} issues (Next: $next) | $ov->{plans} plans (Roadmap: $rdm) | $ov->{pickup} pickup";
    if ( ( $ov->{adoption} // 0 ) > 0 ) {
        $line .= " | $ov->{adoption} adoption";
    }
    return $line;
}

# Usage     : my $pause = _collect_pause($ctx)
# Purpose   : The briefing's pause, read by AAPP::Pause::pause_state, the one reader 'pause status' uses:
#             local when this clone's snapshot exists, else team (.plans/PAUSED.md).
# Returns   : { scope, reason, paused_at, label, initiator, stashes }, or undef when not paused.
sub _collect_pause
{
    my ($ctx) = @_;
    my $p = { root => $ctx->{root}, plans => $ctx->{plans_dir}, snapshot => "$ctx->{common_dir}/$AAPP::Pause::SNAPSHOT_NAME" };
    my ($state) = AAPP::Pause::pause_state($p);
    if ( !$state->{paused} ) {
        return;
    }
    my $local = -f $p->{snapshot} ? 1 : 0;
    my $ts    = $state->{paused_at} // '';
    my $label = $ts;
    if ( $ts =~ /^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)/ ) {
        my $epoch = Time::Local::timegm( $6, $5, $4, $3, $2 - 1, $1 );
        my $mins  = int( ( time() - $epoch ) / 60 );
        my $rel   = $mins < 1 ? 'just now' : $mins == 1 ? '1 minute ago' : $mins < 60 ? "$mins minutes ago"
            : $mins < 1440 ? int( $mins / 60 ) . ' hour(s) ago' : int( $mins / 1440 ) . ' day(s) ago';
        $label = "$1-$2-$3 $4:$5:$6 ($rel)";
    }
    return {
        scope     => $local ? 'local' : 'team',
        reason    => $local ? $state->{reason} // 'unspecified' : $state->{reason},
        paused_at => $state->{paused_at},
        label     => $label,
        initiator => $state->{user},
        stashes   => [ map { { worktree => $_->{worktree}, branch => $_->{branch} } } @{ $state->{stashes} } ],
    };
}

sub _collect_templates
{
    my ($ctx) = @_;
    my $ver = $ENV{AAPP_VERSION} || '0.9.0';
    my @drifted;

    my $ag = "$ctx->{root}/.agents/AGENTS.md";
    if ( -f $ag ) {
        open my $fh, '<:encoding(UTF-8)', $ag or die $!;
        my $content = do { local $/; <$fh> } // '';
        close $fh;
        if ( $content !~ /<!-- AAPP-PROTOCOL:START v\Q$ver\E -->/ ) {
            push @drifted, { file => '.agents/AGENTS.md', reason => 'carries drifted protocol block' };
        }
    }

    return {
        synced  => ( @drifted ? 0 : 1 ),
        version => $ver,
        drifted => \@drifted,
    };
}

sub _collect_shipped
{
    my ($ctx) = @_;
    my $cl_path = -f "$ctx->{root}/CHANGELOG.md" ? 'CHANGELOG.md'
        : -f "$ctx->{plans_dir}/CHANGELOG.md"    ? '.plans/CHANGELOG.md'
        : undef;

    return { source => undef, entries => [], more => 0 } unless defined $cl_path;

    my $full_path = "$ctx->{root}/$cl_path";
    my ( %sections, @unreleased_order );
    my $is_unreleased = 0;
    my $curr_sec      = '';

    if ( open my $fh, '<:encoding(UTF-8)', $full_path ) {
        while ( my $line = <$fh> ) {
            chomp($line);
            if ( $line =~ /^##\s+(.*)/ ) {
                $is_unreleased = ( $1 =~ /\[Unreleased\]/i );
                $curr_sec      = '';
                next;
            }
            if ( $line =~ /^###\s+(.*)/ ) {
                $curr_sec = lc($1);
                $curr_sec =~ s/\s+$//;
                next;
            }
            if ( $line =~ /^-\s+(.*)/ ) {
                my $text = $1;
                $sections{$text} //= $curr_sec;
                if ($is_unreleased) {
                    push @unreleased_order, $text;
                }
            }
        }
        close $fh;
    }

    my @entries;
    my %seen;
    my $dir = $cl_path =~ m{^\.plans} ? $ctx->{plans_dir} : $ctx->{root};
    my $file_arg = File::Basename::basename($cl_path);

    require AAPP::Git::History;
    my ( undef, $hist ) = AAPP::Git::History::log_lines(
        { format => 'commit %h %ad', date => 'short', patch => 1, first_parent => 1, max => 15, paths => [$file_arg], dir => $dir } );
    my ( $curr_c, $curr_d );
    foreach my $line ( @{$hist} ) {
        if ( $line =~ /^commit\s+([0-9a-f]+)\s+(\d{4}-\d\d-\d\d)/ ) {
            ( $curr_c, $curr_d ) = ( $1, $2 );
            next;
        }
        if ( $line =~ /^\+-\s+(.*)/ ) {
            my $text = $1;
            next if $seen{$text}++ || !exists $sections{$text} || @entries >= $ctx->{items_max};
            my ( $plan, $iss ) = _extract_tags($text);
            push @entries, {
                section => $sections{$text},
                text    => $text,
                plan    => $plan,
                issue   => $iss,
                commit  => $curr_c,
                date    => $curr_d,
            };
        }
    }

    if ( !@entries ) {
        foreach my $text (@unreleased_order) {
            last if @entries >= $ctx->{items_max};
            my ( $plan, $iss ) = _extract_tags($text);
            push @entries, {
                section => $sections{$text},
                text    => $text,
                plan    => $plan,
                issue   => $iss,
                commit  => undef,
                date    => undef,
            };
        }
    }

    my %shown_unrel = map { $_->{text} => 1 } @entries;
    my $more = grep { !$shown_unrel{$_} } @unreleased_order;

    return {
        source  => $cl_path,
        entries => \@entries,
        more    => $more,
    };
}

sub _extract_tags
{
    my ($text) = @_;
    my ( $plan, $issue );
    if ( $text =~ /\(`?(P-[0-9]+)`?\)\s*$/ ) {
        $plan = $1;
    } elsif ( $text =~ /\(`?(#[A-Za-z0-9-]+)`?\)\s*$/ ) {
        $issue = $1;
    }
    return ( $plan, $issue );
}

sub _collect_issues
{
    my ( $ctx, $notices ) = @_;
    require AAPP::Issue;
    my @blockers = AAPP::Issue::queue_blocker_ids();
    my @queued   = AAPP::Issue::queue_ids();
    my @ids;
    my %seen;
    foreach my $id ( @blockers, @queued ) {
        push @ids, $id unless $seen{$id}++;
    }
    foreach my $issue ( AAPP::Issue::offline_issues() ) {
        push @ids, $issue->{id} unless $seen{ $issue->{id} }++;
    }

    my @records;
    if (@ids) {
        @records = AAPP::Issue::issue_records(@ids);
        if ( AAPP::Issue::issue_branch_map() ) {
            my $view_branch = eval { AAPP::Issue::issue_view_branch() };
            my $dev_branch  = eval { AAPP::Issue::issue_dev_branch() };
            @records = AAPP::Issue::records_by_branch( \@records, $view_branch, $dev_branch, 0 );
        }
    }

    my $all_open   = scalar( AAPP::Issue::active_ids() );
    my $unqueued   = $all_open > scalar(@records) ? $all_open - scalar(@records) : 0;

    return {
        queue    => \@records,
        unqueued => $unqueued,
    };
}

sub _collect_plans
{
    my ( $ctx, $notices ) = @_;
    my @plans_raw = AAPP::State::current_plans();
    my %doc       = map { ( $_ => AAPP::Doc::Head->plan_doc($_) ) } @plans_raw;
    my $group_of  = sub { my ($p) = @_; return ( $doc{$p}->header('Group') // '' ) =~ s/\s.*//r };
    my %plan_map;
    foreach my $p (@plans_raw) {
        my $id = $doc{$p}->plan_id();
        $plan_map{$id} = $p if defined $id;
        $plan_map{ File::Basename::basename($p) } = $p;
    }

    # Queue ordering: the plans queue's own reader; a queue without its level headings gives no order
    require AAPP::Plan;
    my @queued_ids = map { $_->{id} } eval { AAPP::Plan::queue_entries() };

    # Notice for queued plan IDs missing from .plans/current/
    foreach my $qid (@queued_ids) {
        if ( !exists $plan_map{$qid} ) {
            push @{$notices}, {
                level   => 'warning',
                section => 'plans',
                place   => 'before',
                icon    => '⚠️',
                text    => "Queued plan $qid is not in .plans/current/",
            };
        }
    }

    # Group members map
    my %group_members;
    foreach my $p (@plans_raw) {
        my $grp = $group_of->($p);
        if ( $grp ne '' && $grp ne 'none' ) {
            $group_members{$grp} //= [];
            push @{ $group_members{$grp} }, $p;
        }
    }

    # Top-level plan files
    my @ordered_files;
    my %seen_files;

    # 1. Queued plans first
    foreach my $qid (@queued_ids) {
        if ( my $pf = $plan_map{$qid} ) {
            my $grp = $group_of->($pf);
            next if $grp ne '' && $grp ne 'none' && exists $plan_map{$grp};
            push @ordered_files, $pf unless $seen_files{$pf}++;
        }
    }

    # 2. Remaining active plans
    foreach my $pf (@plans_raw) {
        my $grp = $group_of->($pf);
        next if $grp ne '' && $grp ne 'none' && exists $plan_map{$grp};
        push @ordered_files, $pf unless $seen_files{$pf}++;
    }

    my @items;
    foreach my $pf (@ordered_files) {
        my $rec = _build_plan_record( $ctx, $doc{$pf}, 0 );
        push @items, $rec;

        # Nest members if group plan
        if ( $rec->{type} eq 'group' ) {
            my %rank;
            foreach my $i ( 0 .. $#queued_ids ) {
                $rank{ $queued_ids[$i] } //= $i;
            }
            my @listed  = $doc{$pf}->header_members();
            my @members = ( ( sort { $rank{$a} <=> $rank{$b} } grep { exists $rank{$_} } @listed ), grep { !exists $rank{$_} } @listed );
            my @nested_objs;
            foreach my $m (@members) {
                if ( my $mpf = $plan_map{$m} ) {
                    my $mrec = _build_plan_record( $ctx, $doc{$mpf}, 1 );
                    push @items, $mrec;
                    push @nested_objs, $mrec;
                }
            }
            $rec->{member_records} = \@nested_objs;
        }
    }

    # Group re-read notice for bound plan
    my $bound = AAPP::State::active_plan_id();
    if ( defined $bound && $bound ne '' && exists $plan_map{$bound} ) {
        my $bpf = $plan_map{$bound};
        my $bg  = $group_of->($bpf);
        if ( $bg ne '' && exists $plan_map{$bg} ) {
            my $gfile = File::Basename::basename( $plan_map{$bg} );
            push @{$notices}, {
                level   => 'info',
                section => 'plans',
                place   => 'after',
                icon    => '📖',
                text    => "Bound to $bound, member of group $bg: re-read the group's specification before continuing: 'aapp group spec $bg' (or $gfile up to <!-- AAPP-GROUP-SPEC:END -->).",
            };
        }
    }

    my %seen_queued;
    return { items => \@items, queue => [ grep { exists $plan_map{$_} && !$seen_queued{$_}++ } @queued_ids ], corrections => [ _collect_corrections($ctx) ] };
}

# Usage     : my @corrections = _collect_corrections($ctx)
# Purpose   : The open corrections to archived plans, from the plans queue's '## 🔧 Corrections' (never the
#             archive): each in work when its amendment mini plan is in current/, else waiting for approval.
# Returns   : List of hash refs (plan_id, correction, by, in_work, worktree).
sub _collect_corrections
{
    my ($ctx) = @_;
    require AAPP::MiniPlan;
    my @out;
    foreach my $c ( AAPP::Plan::corrections() ) {
        my $m = AAPP::MiniPlan::amendment( $c->{plan_id}, "C$c->{correction}" );
        push @out, { %{$c}, in_work => -f "$ctx->{plans_dir}/$m->{file_rel}" ? 1 : 0, worktree => $m->{wt_rel} };
    }
    return @out;
}

sub _build_plan_record
{
    my ( $ctx, $doc, $depth ) = @_;
    my $pf    = $doc->{file};
    my $id    = $doc->plan_id();
    my $base  = File::Basename::basename($pf);
    my $title = '';
    if ( open my $fh, '<:encoding(UTF-8)', $pf ) {
        while ( my $line = <$fh> ) {
            if ( $line =~ /^#\s*(?:🗺️\s*|🧩\s*Group\s+)?Plan[^:]*:\s*(.*)/ ) {
                $title = $1;
                chomp($title);
                last;
            }
        }
        close $fh;
    }

    my $type = ( $doc->type() // '' ) eq 'group' ? 'group' : 'plan';

    my $slug        = $doc->status_slug() // 'active';
    my $label       = $doc->header('Status') // '';
    my $grp         = $doc->header('Group');
    $grp =~ s/\s.*// if defined $grp;
    my $target_raw  = $doc->header('Target Issue');
    my $target_iss;
    if ( defined $target_raw && $target_raw =~ /(#[A-Za-z0-9_-]+)/ && AAPP::IssueId::issue_id_valid($1) ) {
        $target_iss = $1;
    }

    my $blocked_raw = $doc->header('Blocked On') // '';
    my @blocked     = ( $blocked_raw =~ /(#[A-Za-z0-9-]+)/g );

    my ( $wt, $wtb ) = $doc->worktree();
    my $fb = $doc->header('Feature Branch');
    $fb = undef if defined $fb && $fb eq 'none';
    my ( $landing, $landing_branch ) = $type eq 'group' ? ( $doc->landing(), $doc->landing_branch() ) : ();

    my ( $done, $total, $unit ) = AAPP::State::plan_progress( $pf, $doc );
    my $progress;
    if ( defined $total && $total > 0 ) {
        $progress = { done => $done, total => $total, unit => $unit };
    }

    # The requests of a ledger: a group plan's, or a plan in no group's own (P-130)
    my ( $requests, $must_rebase );
    my @reqs = ( $type eq 'group' || !defined $grp || $grp eq '' || $grp eq 'none' ) ? AAPP::Amend::requests($doc) : ();
    if ( $type eq 'group' || @reqs ) {
        my %n = map { $_ => 0 } qw(pending approved refused landed applied);
        foreach my $st ( map { $_->{state} } @reqs ) {
            my $k = $st eq 'pending' ? 'pending'
                : $st =~ /^(?:approved\b|committed$)/ ? 'approved'
                : $st =~ /^refused\b/ ? 'refused'
                : $st =~ /^(?:closed · )?landed\b/ ? 'landed'
                : $st eq 'applied' ? 'applied'
                : '';
            $n{$k}++ if $k ne '';
        }
        $requests    = \%n;
        $must_rebase = [];
    }
    # The open refresh lines of a group's ledger (P-175)
    my $refreshes = $type eq 'group' ? [ map {"U$_->{n}"} grep { $_->{open} } AAPP::Amend::refreshes($doc) ] : undef;
    # A pending file request a held file keeps waiting, with its holder (read now, never written; P-130)
    my @waits;
    foreach my $r ( grep { $_->{state} eq 'pending' && $_->{path} ne '' } @reqs ) {
        my @held = AAPP::Amend::request_holders($r);
        push @waits, "R$r->{n} ($r->{requester}) waits for " . join( ', ', @held ) . ": `$r->{path}`" if @held;
    }

    return {
        id             => $id,
        file           => $base,
        title          => $title,
        type           => $type,
        status         => $slug,
        status_label   => $label,
        group          => ( defined $grp && $grp ne 'none' ? $grp : undef ),
        target_issue   => $target_iss,
        blocked_on     => \@blocked,
        worktree       => $wt,
        branch         => $wtb,
        feature_branch => $fb,
        landing        => $landing,
        landing_branch => $landing_branch,
        depth          => $depth,
        members        => [],
        requests       => $requests,
        must_rebase    => $must_rebase,
        refreshes      => $refreshes,
        waits          => \@waits,
        progress       => $progress,
    };
}

sub _collect_pickup
{
    my ( $ctx, $notices ) = @_;
    my $file = "$ctx->{plans_dir}/pickup.md";
    return { source => undef, items => [], total => 0 } unless -f $file;

    my @items;
    my $total = 0;

    open my $fh, '<:encoding(UTF-8)', $file or return { source => undef, items => [], total => 0 };
    while ( my $line = <$fh> ) {
        chomp($line);
        next unless $line =~ /^(?:[0-9]+\.|[\*-])\s+(.*)/;
        my $content = $1;
        next if $content =~ /\[Feature or Problem Title\]/ || $content =~ /\[[xX]\]/;
        $total++;

        require AAPP::Pickup;
        my $p = AAPP::Pickup::parse_line($line, "$ctx->{plans_dir}/pickup");
        my ( $title, $text, $age );
        if ($p) {
            $title = $p->{title};
            $text  = $p->{description};
            $age   = AAPP::Pickup::calculate_age($p->{date});
        } else {
            ( $title, $text ) = AAPP::Text::pickup_entry_split($line);
            $title = undef if defined $title && $title eq "";
        }
        $title = undef if defined $title && $title eq '';

        # Files mentioned
        my @files;
        while ( $text =~ /`?(\.plans\/pickup\/[^`\s]+)`?/g ) {
            my $p = $1;
            push @files, $p if -e "$ctx->{root}/$p";
            if ( !-e "$ctx->{root}/$p" ) {
                push @{$notices}, {
                    level   => 'warning',
                    section => 'pickup',
                    place   => 'after',
                    icon    => '⚠️',
                    text    => ( $title // 'pickup entry' ) . ": names $p, which is not on this machine.",
                };
            }
        }

        if ( @items < $ctx->{items_max} ) {
            push @items, {
                title => $title,
                text  => $text,
                files => \@files, age => $age,
            };
        }
    }
    close $fh;

    return {
        source => '.plans/pickup.md',
        items  => \@items,
        total  => $total,
    };
}

sub _collect_adoption
{
    my ($ctx) = @_;
    my $count = AAPP::Adoption::adoption_open_count("$ctx->{plans_dir}/adoption.md");
    return {
        source => '.plans/adoption.md',
        open   => $count,
    };
}

sub _collect_offline
{
    my ($ctx) = @_;
    my $off_dir = "$ctx->{root}/.offline";
    return unless -d $off_dir;

    require AAPP::Issue;
    my @active   = map {"#$_"} reverse AAPP::Issue::offline_ids('active');
    my @archived = map {"#$_"} reverse AAPP::Issue::offline_ids('archive');
    my @plans    = map { 'current/' . File::Basename::basename($_) } glob("$off_dir/current/P*.md");
    my $steps = 0;

    if ( -f "$off_dir/outbox" ) {
        if ( open my $fh, '<:encoding(UTF-8)', "$off_dir/outbox" ) {
            while (<$fh>) { $steps++ if /\S/; }
            close $fh;
        }
    }

    if ( !@active && !@archived && !@plans && $steps == 0 ) {
        return;
    }

    return {
        issues   => \@active,
        archived => \@archived,
        plans    => \@plans,
        outbox   => $steps,
    };
}

sub _determine_next_action
{
    my ( $ctx, $pause, $pickup, $plans, $issues ) = @_;

    if ( defined $pause ) {
        return {
            kind    => 'paused',
            text    => "Project is PAUSED. Run 'aapp pause resume' to wake, or refine notes in .plans/ (pickup, issues, current).",
            command => 'aapp pause resume',
        };
    }

    if ( !-d $ctx->{plans_dir} || !-d "$ctx->{root}/.agents" || !-d "$ctx->{root}/.githooks" ) {
        return {
            kind    => 'init',
            text    => "Run 'aapp init' to complete AAPP worktree setup.",
            command => 'aapp init',
        };
    }

    # Amendments pending approval
    foreach my $p ( @{ $plans->{items} } ) {
        if ( defined $p->{requests} && ( $p->{requests}{pending} // 0 ) > 0 ) {
            my $cnt = $p->{requests}{pending};
            return {
                kind    => 'approve',
                text    => "$cnt amendment request(s) wait for approval in $p->{id}: review them with 'aapp amend status $p->{id}', then 'aapp amend approve $p->{id} <n>' or 'aapp amend refuse $p->{id} <n> \"<reason>\"'.",
                command => "aapp amend status $p->{id}",
            };
        }
    }

    # Corrections to archived plans waiting for approval (P-208)
    my ($waiting) = grep { !$_->{in_work} } @{ $plans->{corrections} // [] };
    if ( defined $waiting ) {
        my ( $pid, $k ) = @{$waiting}{qw(plan_id correction)};
        return {
            kind    => 'approve',
            text    => "Correction C$k of $pid waits for approval: review it with 'aapp amend status $pid', then 'aapp amend approve $pid $k' or 'aapp amend refuse $pid $k \"<reason>\"'.",
            command => "aapp amend approve $pid $k",
        };
    }

    if ( $pickup->{total} > 0 ) {
        return {
            kind    => 'digest',
            text    => "Run '/aapp-digest <idea>' (or 'aapp digest <idea>') to work a queued pickup idea.",
            command => 'aapp digest <idea>',
        };
    }

    my $active = AAPP::State::active_plan_id();
    if ( defined $active && $active ne '' ) {
        return {
            kind    => 'in-development',
            text    => "In development on $active. Run 'aapp active' to inspect boundaries.",
            command => 'aapp active',
        };
    }

    my ($frozen) = grep { $_->{status} eq 'frozen' } @{ $plans->{items} };
    if ($frozen) {
        my $id = $frozen->{id} // $frozen->{file};
        if ( ( $frozen->{type} // '' ) eq 'group' ) {
            return {
                kind    => 'start',
                text    => "Start frozen group $id: run 'aapp group start $id' (members then start from its feature branch).",
                command => "aapp group start $id",
            };
        }
        return {
            kind    => 'start',
            text    => "Activate frozen plan $id: run '/aapp-start $id' (or 'aapp start $id').",
            command => "aapp start $id",
        };
    }

    if ( @{ $issues->{queue} } ) {
        my $first = $issues->{queue}[0]{id};
        my $num   = $first =~ s/^#//r;
        return {
            kind    => 'issue',
            text    => "Promote or resolve next open issue $first, or inspect .plans/issues_road_map.md.",
            command => "aapp issue fix $num",
        };
    }

    my ($incubator) = grep { $_->{status} eq 'refining' || $_->{status} eq 'under-review' } @{ $plans->{items} };
    if ($incubator) {
        my $id = $incubator->{id} // $incubator->{file};
        return {
            kind    => 'freeze',
            text    => "Review incubator plan $id, or run '/aapp-freeze $id' when ready.",
            command => "aapp freeze $id",
        };
    }

    return {
        kind    => 'plan',
        text    => "Run '/aapp-plan' to draft a new blueprint, or 'aapp help' to browse available commands.",
        command => 'aapp draft <slug>',
    };
}

# Usage     : my $lines = _terminal_view($ctx, $overview, ..., $next_action, \@notices)
# Purpose   : The full briefing board: header, pause banner, the four pillars with their notices in
#             place, adoption, staged offline work and the next action.
# Returns   : An array ref of lines.
sub _terminal_view
{
    my ( $ctx, $ov, $templates, $pause, $shipped, $issues, $plans, $pickup, $adoption, $offline, $links, $next_action, $notices ) = @_;
    my $width = $ctx->{width};
    my $frame = '=' x $width;
    my @out;
    my $wrap = sub { push @out, AAPP::Text::out_wrap( $_[0], $_[1], $_[2], $width ); };

    push @out, $frame;
    $wrap->( "🧭 AAPP Context Recovery Briefing", 2, 4 );
    $wrap->( "📍 Repo: $ctx->{root}",             2, 4 );
    $wrap->( "🔗 Parent: $_->{name} ($_->{path})", 2, 4 ) foreach @{ $links->{parents} };
    $wrap->( _render_overview_line($ov),          2, 4 );

    my $t_count = scalar( @{ $templates->{drifted} } );
    if ( $t_count == 0 ) {
        $wrap->( "📑 Templates:  All worktree templates synced (v$templates->{version})", 2, 4 );
    } elsif ( $t_count == 1 ) {
        my $d = $templates->{drifted}[0];
        $wrap->( "📑 Templates:  1 template drifted -> run 'aapp init' ($d->{file} $d->{reason})", 2, 4 );
    } else {
        my $d = $templates->{drifted}[0];
        $wrap->( "📑 Templates:  $t_count templates drifted -> run 'aapp init' ($d->{file} $d->{reason}, ...)", 2, 4 );
    }
    push @out, $frame;

    # Emergency Pause Banner
    if ( defined $pause ) {
        push @out, '', '🛑 PROJECT STATUS: PAUSED';
        if ( $pause->{scope} eq 'team' ) {
            push @out, '   Scope  : Team-Wide (.plans/PAUSED.md)';
            push @out, "   Reason : $pause->{reason}"       if defined $pause->{reason};
            push @out, "   Timestamp : $pause->{paused_at}" if defined $pause->{paused_at};
            push @out, "   Initiator : $pause->{initiator}" if defined $pause->{initiator};
        } else {
            push @out, "   Reason : $pause->{reason}", "   Paused : $pause->{label}";
            my $cnt = scalar( @{ $pause->{stashes} } );
            if ($cnt) {
                my $names = join( ', ', map { $_->{worktree} . ( $_->{branch} ? " ($_->{branch})" : '' ) } @{ $pause->{stashes} } );
                push @out, "   Stashes: $cnt worktree(s) quarantined ($names)";
            } else {
                push @out, '   Stashes: 0 worktrees quarantined (clean on pause)';
            }
        }
        push @out, '   Notice : All codebase modifications and commits are strictly refused.', '   To resume: aapp pause resume';
    }

    # Pillar 1: Shipped
    push @out, '', '📦 [1/4] SHIPPED (Recently Landed / Unreleased)';
    if ( !defined $shipped->{source} ) {
        push @out, '  (CHANGELOG.md not found)';
    } elsif ( !@{ $shipped->{entries} } ) {
        push @out, '  (No unreleased changelog entries yet)';
    } else {
        foreach my $e ( @{ $shipped->{entries} } ) {
            $wrap->( '- ' . AAPP::Text::out_cut( $e->{text}, $ctx->{text_max} ), 2, 4 );
        }
        if ( $shipped->{more} > 0 ) {
            $wrap->( "(more in $shipped->{source})", 2, 3 );
        }
    }

    # Pillar 2: Issues
    push @out, '', '🐛 [2/4] ISSUES (Work Queue & Ledger)';
    if ( @{ $issues->{queue} } ) {
        my @queue = @{ $issues->{queue} };
        if ( AAPP::Issue::issue_branch_map() ) {
            my $view_branch = eval { AAPP::Issue::issue_view_branch() };
            my $dev_branch  = eval { AAPP::Issue::issue_dev_branch() };
            @queue = AAPP::Issue::records_by_branch( \@queue, $view_branch, $dev_branch, 1 );
        }
        push @out, AAPP::Output::issue_render_terminal( \@queue, $width, $ctx->{text_max} );
    }
    if ( !@{ $issues->{queue} } && $issues->{unqueued} == 0 ) {
        $wrap->( "(No open issues)", 2, 3 );
    } elsif ( !@{ $issues->{queue} } ) {
        $wrap->( "(Nothing queued for work: a person queues an issue with 'aapp issue queue <num>')", 2, 3 );
    }
    if ( $issues->{unqueued} > 0 ) {
        $wrap->( "ℹ️  $issues->{unqueued} more issue(s) logged, not queued for work: aapp issue list", 2, 4 );
    }
    push @out, _notice_lines( 'issues', 'after', $notices, $width );

    # Pillar 3: Plans
    push @out, '', '🗺️  [3/4] PLANS (Active Blueprints)';
    push @out, _notice_lines( 'plans', 'before', $notices, $width );
    if ( -d "$ctx->{plans_dir}/current" ) {
        if ( !@{ $plans->{items} } ) {
            $wrap->( "(No active plans in .plans/current/)", 2, 3 );
        } else {
            push @out, _plan_board_lines( $ctx, $plans );
        }
        push @out, _notice_lines( 'plans', 'after', $notices, $width );
    } else {
        $wrap->( "(.plans/ worktree not mounted. Run 'aapp init' to mount)", 2, 3 );
    }

    # Pillar 4: Pickup
    push @out, '', '💡 [4/4] PICKUP QUEUE (Unprocessed Ideas)';
    if ( -f "$ctx->{plans_dir}/pickup.md" ) {
        if ( $pickup->{total} > 0 ) {
            push @out, "  ($pickup->{total} unworked ideas found in pickup.md):";
            foreach my $item ( @{ $pickup->{items} } ) {
                if ( defined $item->{title} && $item->{title} ne '' ) {
                    $wrap->( "- [ ] $item->{title}", 2, 8 );
                    if ( defined $item->{text} && $item->{text} ne '' ) {
                        $wrap->( AAPP::Text::out_cut( $item->{text}, $ctx->{text_max} ), 8, 8 );
                    }
                } else {
                    $wrap->( '- [ ] ' . AAPP::Text::out_cut( $item->{text}, $ctx->{text_max} ), 2, 8 );
                }
                if ( defined $item->{age} && $item->{age} ne "" ) {
                    push @out, "        age: $item->{age}";
                }
                push @out, map {"        files: $_"} @{ $item->{files} };
            }
            if ( $pickup->{total} > @{ $pickup->{items} } ) {
                my $rem = $pickup->{total} - scalar( @{ $pickup->{items} } );
                push @out, "  ... and $rem more (see $pickup->{source})";
            }
        } else {
            $wrap->( "Pickup: empty (All ideas digested!)", 2, 4 );
        }
        push @out, _notice_lines( 'pickup', 'after', $notices, $width );
    } else {
        $wrap->( "Pickup: empty (.plans/pickup.md not found)", 2, 4 );
    }

    if ( $adoption->{open} > 0 ) {
        push @out, '';
        $wrap->( "📋 Adoption: $adoption->{open} open task(s) in $adoption->{source}", 0, 4 );
    }
    push @out, _links_lines( $ctx, $links, $notices );

    push @out, '', $frame;
    if ( defined $offline ) {
        push @out, '', '📡 Staged Offline Work (.offline):';
        my @active   = @{ $offline->{issues} // [] };
        my @archived = @{ $offline->{archived} // [] };
        my @oplans   = @{ $offline->{plans} // [] };
        my $steps    = $offline->{outbox} // 0;
        if ( @active || @archived ) {
            my $line = "- Issues: " . scalar(@active) . " staged";
            $line .= " (" . join(', ', @active) . ")" if @active;
            if (@archived) {
                $line .= " | " . scalar(@archived) . " staged in the local archive (" . join(', ', @archived) . ")";
            }
            $wrap->( $line, 3, 5 );
        }
        if (@oplans) {
            $wrap->( "- Draft Plans: " . scalar(@oplans) . " offline blueprint(s) (" . join(', ', @oplans) . ")", 3, 5 );
        }
        if ($steps > 0) {
            $wrap->( "- Outbox: $steps step(s) not yet sent to the provider", 3, 5 );
        }
        $wrap->( "Action: Run 'aapp offline sync' when online to publish.", 3, 5 );
    }
    $wrap->( "➡️  Next Action: $next_action->{text}", 0, 4 );
    return \@out;
}

# Usage     : my @lines = _links_lines($ctx, $links, \@notices)
# Purpose   : The companions block: each companion's folder, branch and counts, its plans in flight, then
#             the notices about links.
# Returns   : List of lines, empty without companions and notices.
sub _links_lines
{
    my ( $ctx, $links, $notices ) = @_;
    my $width = $ctx->{width};
    my $home  = AAPP::Paths::resolve()->{primary_root};
    my @out;
    foreach my $c ( @{ $links->{companions} } ) {
        my $path = $c->{path} =~ s{\A\Q$home\E/}{}r;
        my $line = "• $c->{name} [$c->{mode}] $path";
        if ( $c->{missing} ) {
            $line .= ' (missing)';
        } else {
            $line .= " ($c->{branch}) · ahead $c->{ahead}, behind $c->{behind}" . ( $c->{dirty} ? " · $c->{dirty} uncommitted" : '' );
        }
        push @out, AAPP::Text::out_wrap( $line, 2, 4, $width );
        foreach my $p ( @{ $c->{plans} } ) {
            my $label = ( AAPP::Config::plan_status_render( $p->{status} ) // $p->{status} ) . ( $p->{worktree} ne '' ? " → $p->{worktree}" : '' );
            push @out, AAPP::Text::out_wrap( "↳ $p->{id}: $p->{title} ($label)", 6, 8, $width );
        }
    }
    push @out, _notice_lines( 'companions', 'after', $notices, $width );
    return @out ? ( '', '🔗 Companions:', @out ) : ();
}

# Usage     : my $lines = _plans_board_view($ctx, $plans, \@notices)
# Purpose   : The plans board alone ('status plans'), with the plans notices around it.
# Returns   : An array ref of lines.
sub _plans_board_view
{
    my ( $ctx, $plans, $notices ) = @_;
    return [ _notice_lines( 'plans', 'before', $notices, $ctx->{width} ), _plan_board_lines( $ctx, $plans ),
        _notice_lines( 'plans', 'after', $notices, $ctx->{width} ) ];
}

# Usage     : my @lines = _plan_board_lines($ctx, $plans)
# Purpose   : One line per plan (members indented), its pending requests, waits and open refresh lines,
#             then the corrections to archived plans.
# Returns   : List of lines.
sub _plan_board_lines
{
    my ( $ctx, $plans ) = @_;
    my $width = $ctx->{width};
    my @out;
    foreach my $p ( @{ $plans->{items} } ) {
        my $lbl = $p->{status_label};
        $lbl .= " → $p->{worktree}" if defined $p->{worktree} && $p->{worktree} ne '';
        $lbl .= " · on $p->{landing_branch}" if $p->{type} eq 'group' && defined $p->{landing_branch};
        if ( defined $p->{progress} ) {
            if ( $p->{type} eq 'group' || AAPP::Implemented::holds_targets( $p->{status} ) || $p->{status} eq 'blocked' ) {
                $lbl .= " · $p->{progress}{unit} $p->{progress}{done}/$p->{progress}{total}";
            }
        }
        my $line = "$p->{file}  ($lbl)";
        $line = "$p->{id}: $line" if defined $p->{id} && $p->{id} ne '';
        if ( $p->{depth} == 1 ) {
            push @out, AAPP::Text::out_wrap( "↳ $line", 6, 8, $width );
        } else {
            push @out, AAPP::Text::out_wrap( "• $line", 2, 4, $width );
        }

        if ( defined $p->{requests} ) {
            my $req = $p->{requests};
            if ( ( $req->{pending} // 0 ) > 0 ) {
                push @out, AAPP::Text::out_wrap( "$req->{pending} request(s) wait for approval: aapp amend status $p->{id}", 10, 12, $width );
            }
            foreach my $w ( @{ $p->{waits} // [] } ) {
                push @out, AAPP::Text::out_wrap( $w, 10, 12, $width );
            }
        }
        if ( my @open = @{ $p->{refreshes} // [] } ) {
            push @out, AAPP::Text::out_wrap( scalar(@open) . ' section(s) to refresh (' . join( ', ', @open ) . "): aapp group refresh $p->{id}", 10, 12, $width );
        }
    }
    my @corrections = @{ $plans->{corrections} // [] };
    push @out, '  🔧 Corrections to archived plans:' if @corrections;
    foreach my $c (@corrections) {
        my $state = $c->{in_work} ? "in work in $c->{worktree}" : "waits for approval: aapp amend approve $c->{plan_id} $c->{correction}";
        push @out, AAPP::Text::out_wrap( "• $c->{plan_id} C$c->{correction} (by $c->{by}): $state", 4, 6, $width );
    }
    return @out;
}

# Usage     : my @lines = _notice_lines($section, $place, \@notices, $width)
# Purpose   : The board notices of one section, before or after it, wrapped; a notice's icon leads its
#             board line (the text, a step line under json, stays plain).
# Returns   : List of lines.
sub _notice_lines
{
    my ( $section, $place, $notices, $width ) = @_;
    return map { AAPP::Text::out_wrap( ( defined $_->{icon} ? "$_->{icon}  " : '' ) . $_->{text}, 2, 4, $width ) } grep { $_->{section} eq $section && $_->{place} eq $place } @{$notices};
}

# Usage     : my $data = _briefing_data($overview, $templates, $pause, $shipped, $issues, $plans, $pickup, $adoption, $offline, $links, $next_action)
# Purpose   : The briefing's document after the envelope (docs/reference/08-output-json.md), as ordered data.
# Returns   : An ordered hash: overview, templates, pause, shipped, issues, plans, pickup, adoption, offline,
#             companions, parents, next_action.
sub _briefing_data
{
    my ( $ov, $templates, $pause, $shipped, $issues, $plans, $pickup, $adoption, $offline, $links, $next_action ) = @_;
    my $pause_obj;
    if ( defined $pause ) {
        $pause_obj = _obj(
            scope     => _str( $pause->{scope} ),
            reason    => _strn( $pause->{reason} ),
            paused_at => _strn( $pause->{paused_at} ),
            stashes   => [ map { _obj( worktree => _str( $_->{worktree} ), branch => _strn( $_->{branch} ) ) } @{ $pause->{stashes} } ],
        );
    }
    my $offline_obj;
    if ( defined $offline ) {
        $offline_obj = _obj(
            issues   => [ map { _str($_) } @{ $offline->{issues} } ],
            archived => [ map { _str($_) } @{ $offline->{archived} } ],
            plans    => [ map { _str($_) } @{ $offline->{plans} } ],
            outbox   => _num( $offline->{outbox} ),
        );
    }
    my ( undef, $queue ) = AAPP::JSON::decode( AAPP::Output::issue_render_json( $issues->{queue} ) );
    return _obj(
        overview => _obj(
            issues        => _num( $ov->{issues} ),
            next_issues   => [ map { _str($_) } @{ $ov->{next_issues} } ],
            plans         => _num( $ov->{plans} ),
            roadmap_plans => [ map { _str($_) } @{ $ov->{roadmap_plans} } ],
            pickup        => _num( $ov->{pickup} ),
            adoption      => _num( $ov->{adoption} ),
        ),
        templates => _obj(
            synced  => $templates->{synced} ? $AAPP::JSON::true : $AAPP::JSON::false,
            version => _str( $templates->{version} ),
            drifted => [ map { _obj( file => _str( $_->{file} ), reason => _str( $_->{reason} ) ) } @{ $templates->{drifted} } ],
        ),
        pause   => $pause_obj,
        shipped => _obj(
            source  => _strn( $shipped->{source} ),
            entries => [
                map {
                    _obj(
                        section => _strn( $_->{section} ),
                        text    => _str( $_->{text} ),
                        plan    => _strn( $_->{plan} ),
                        issue   => _strn( $_->{issue} ),
                        commit  => _strn( $_->{commit} ),
                        date    => _strn( $_->{date} ),
                    )
                } @{ $shipped->{entries} }
            ],
            more => _num( $shipped->{more} ),
        ),
        issues => _obj( queue => $queue // [], unqueued => _num( $issues->{unqueued} ) ),
        plans       => _obj( items => [ map { _plan_data($_) } grep { $_->{depth} == 0 } @{ $plans->{items} } ] ),
        corrections => [
            map { _obj( plan_id => _str( $_->{plan_id} ), correction => _num( $_->{correction} ), by => _str( $_->{by} ), in_work => $_->{in_work} ? $AAPP::JSON::true : $AAPP::JSON::false ) }
                @{ $plans->{corrections} // [] }
        ],
        pickup => _obj(
            source => _strn( $pickup->{source} ),
            items  => [ map { _obj( title => _strn( $_->{title} ), text => _str( $_->{text} ), files => [ map { _str($_) } @{ $_->{files} } ] ) } @{ $pickup->{items} } ],
            total  => _num( $pickup->{total} ),
        ),
        adoption    => _obj( source => _str( $adoption->{source} ), open => _num( $adoption->{open} ) ),
        offline     => $offline_obj,
        companions  => [ map { _companion_data($_) } @{ $links->{companions} } ],
        parents     => [ map { _obj( name => _str( $_->{name} ), path => _str( $_->{path} ), missing => $_->{missing} ? $AAPP::JSON::true : $AAPP::JSON::false ) } @{ $links->{parents} } ],
        next_action => _obj( kind => _str( $next_action->{kind} ), text => _str( $next_action->{text} ), command => _str( $next_action->{command} ) ),
    );
}

# Usage     : my $data = _companion_data($companion)
# Purpose   : One companion as the document gives it, with its plans in flight.
# Returns   : An ordered hash.
sub _companion_data
{
    my ($c) = @_;
    return _obj(
        name    => _str( $c->{name} ),
        mode    => _str( $c->{mode} ),
        path    => _str( $c->{path} ),
        missing => $c->{missing} ? $AAPP::JSON::true : $AAPP::JSON::false,
        branch  => _str( $c->{branch} ),
        dirty   => _num( $c->{dirty} ),
        ahead   => _num( $c->{ahead} ),
        behind  => _num( $c->{behind} ),
        plans   => [
            map {
                _obj( id => _str( $_->{id} ), title => _str( $_->{title} ), status => _str( $_->{status} ), worktree => $_->{worktree} ne '' ? _str( $_->{worktree} ) : undef )
            } @{ $c->{plans} }
        ],
    );
}

# Usage     : my $data = _plan_data($record)
# Purpose   : One plan of the board as the document gives it, its members nested.
# Returns   : An ordered hash.
sub _plan_data
{
    my ($p) = @_;
    my ( $prog, $req, $must_rebase );
    if ( defined $p->{progress} ) {
        $prog = _obj( done => _num( $p->{progress}{done} ), total => _num( $p->{progress}{total} ), unit => _str( $p->{progress}{unit} ) );
    }
    if ( defined $p->{requests} ) {
        $req = _obj( map { ( $_ => _num( $p->{requests}{$_} ) ) } qw(pending approved refused landed applied) );
    }
    if ( defined $p->{must_rebase} ) {
        $must_rebase = [ map { _str($_) } @{ $p->{must_rebase} // [] } ];
    }
    my $clean_lbl = $p->{status_label} // '';
    $clean_lbl =~ s/^[^A-Za-z]+//;
    return _obj(
        id             => _strn( $p->{id} ),
        file           => _str( $p->{file} ),
        title          => _str( $p->{title} ),
        type           => _str( $p->{type} ),
        status         => _strn( $p->{status} ),
        status_label   => _str($clean_lbl),
        group          => _strn( $p->{group} ),
        target_issue   => _strn( $p->{target_issue} ),
        blocked_on     => [ map { _str($_) } @{ $p->{blocked_on} } ],
        worktree       => _strn( $p->{worktree} ),
        branch         => _strn( $p->{branch} ),
        feature_branch => _strn( $p->{feature_branch} ),
        landing        => _strn( $p->{landing} ),
        members        => [ map { _plan_data($_) } @{ $p->{member_records} // [] } ],
        requests       => $req,
        must_rebase    => $must_rebase,
        refreshes      => ( defined $p->{refreshes} ? _num( scalar @{ $p->{refreshes} } ) : undef ),
        progress       => $prog,
    );
}

# Usage     : my $hash = _obj(key => $value, ...)
# Purpose   : An ordered hash of the pairs, as the document writes them.
# Returns   : The hash.
sub _obj
{
    my (@pairs) = @_;
    my %hash;
    while (@pairs) {
        my $key = shift(@pairs);
        AAPP::JSON::set_key( \%hash, $key, shift(@pairs) );
    }
    return \%hash;
}

# Usage     : my $text = _str($value)
# Purpose   : A value the document writes as a string ('' for none).
# Returns   : The string.
sub _str { my ($value) = @_; return '' . ( $value // '' ); }

# Usage     : my $text = _strn($value)
# Purpose   : A value the document writes as a string, or null when there is none.
# Returns   : The string, or undef.
sub _strn { my ($value) = @_; return defined $value ? "$value" : undef; }

# Usage     : my $n = _num($value)
# Purpose   : A value the document writes as a number (0 for none).
# Returns   : The number.
sub _num { my ($value) = @_; return 0 + ( $value // 0 ); }

1;
