package AAPP::Runner::Status;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use POSIX ();
use Time::Local ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL RETURN_ERROR);
use AAPP::Config ();
use AAPP::Logger ();
use AAPP::Paths ();
use AAPP::Output ();
use AAPP::Text ();
use AAPP::State ();
use AAPP::Adoption ();
use AAPP::JSON ();
use AAPP::Runner ();

our $COMMAND = 'status';

# Usage     : AAPP::Runner::Status->run(@args)
# Purpose   : Context Recovery briefing across all 4 pillars (Shipped, Issues, Plans, Pickup).
#             Supports 'short' (1-line overview), 'json' (JSON document), and 'plans' (plan board alone).
# Returns   : RETURN_OK (exit 0) on success, RETURN_FAIL (exit 1) on error.
sub run
{
    my ( $class, @args ) = @_;

    my $is_short = 0;
    my $is_json  = $AAPP::Runner::global_json // 0;
    my $is_plans = 0;

    foreach my $arg (@args) {
        if    ( $arg eq 'short' || $arg eq 'summary' ) { $is_short = 1; }
        elsif ( $arg eq 'json' )                       { $is_json  = 1; }
        elsif ( $arg eq 'plans' )                      { $is_plans = 1; }
    }

    my $modes = ( $is_short ? 1 : 0 ) + ( $is_json ? 1 : 0 ) + ( $is_plans ? 1 : 0 );
    if ( $modes > 1 ) {
        return _refuse( $is_json, "Usage: aapp status [short | json | plans]; the overview is the JSON's `overview`." );
    }

    my $paths = AAPP::Paths::resolve();
    my $root  = $paths->{root};
    if ( !defined $root || !-d $root ) {
        return _refuse( $is_json, "Error: Not inside a git repository." );
    }

    # Configuration limits
    my ( $width, $items_max, $text_max );
    if ( !$is_short ) {
        if ($is_json) {
            my $v = AAPP::Config::get('aapp.statusItemsMax');
            if ( defined $v && $v ne '' && ( $v =~ /\D/ || $v < 1 ) ) {
                return _refuse( 1, "aapp.statusItemsMax is '$v'; it must be a whole number of at least 1." );
            }
            $items_max = defined $v && $v ne '' ? int($v) : 5;

            my $local_path = AAPP::Config::get('aapp.jsonLocalPath');
            if ( defined $local_path && $local_path ne '' && $local_path ne 'true' && $local_path ne 'false' ) {
                return _refuse( 1, "aapp.jsonLocalPath is '$local_path'; it must be true or false." );
            }
        } else {
            my ( $w_rc, $w_val ) = AAPP::Output::out_width();
            if ( $w_rc != RETURN_OK ) {
                my $v = AAPP::Config::get('aapp.statusOutputWidth') // '';
                return _refuse( 0, "aapp.statusOutputWidth is '$v'; it must be a whole number of at least 40." );
            }
            $width = $w_val;

            my $iv = AAPP::Config::get('aapp.statusItemsMax');
            if ( defined $iv && $iv ne '' && ( $iv =~ /\D/ || $iv < 1 ) ) {
                return _refuse( 0, "aapp.statusItemsMax is '$iv'; it must be a whole number of at least 1." );
            }
            $items_max = defined $iv && $iv ne '' ? int($iv) : 5;

            my $tv = AAPP::Config::get('aapp.statusTextMax');
            if ( defined $tv && $tv ne '' && ( $tv =~ /\D/ || $tv < 1 ) ) {
                return _refuse( 0, "aapp.statusTextMax is '$tv'; it must be a whole number of at least 1." );
            }
            $text_max = defined $tv && $tv ne '' ? int($tv) : 220;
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
    my $roadmap_plan_ids = [ map { $_->{id} } grep { defined $_->{id} && $_->{id} ne '' } @{ $plans->{items} }[ 0 .. ( @{ $plans->{items} } > 3 ? 2 : $#{ $plans->{items} } ) ] ];

    my $overview = {
        issues        => ( scalar( AAPP::State::ledger_rows() ) // 0 ),
        next_issues   => $next_issue_ids,
        plans         => scalar( grep { $_->{depth} == 0 } @{ $plans->{items} } ),
        roadmap_plans => $roadmap_plan_ids,
        pickup        => $pickup->{total},
        adoption      => $adoption->{open},
    };

    my $next_action = _determine_next_action( $ctx, $pause, $pickup, $plans, $issues );

    # Telemetry data
    my $bound_plan = AAPP::State::active_plan_id() // '';
    my $group_guide_shown = ( grep { ref($_) eq 'HASH' && ( $_->{text} // '' ) =~ /re-read the whole group plan/ } @notices ) ? 1 : 0;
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

    # 1. Output mode: short
    if ($is_short) {
        print _render_overview_line($overview), "\n";
        AAPP::Logger::log_event( $COMMAND, $event_name, $telemetry_data );
        return RETURN_OK;
    }

    # 2. Output mode: plans board alone
    if ($is_plans) {
        _render_plans_board( $ctx, $plans, \@notices );
        AAPP::Logger::log_event( $COMMAND, $event_name, $telemetry_data );
        return RETURN_OK;
    }

    # 3. Output mode: json
    if ($is_json) {
        _render_json( $ctx, $overview, $templates, $pause, $shipped, $issues, $plans, $pickup, $adoption, $offline, $next_action, \@notices );
        AAPP::Logger::log_event( $COMMAND, $event_name, $telemetry_data );
        return RETURN_OK;
    }

    # 4. Output mode: full terminal briefing
    _render_terminal( $ctx, $overview, $templates, $pause, $shipped, $issues, $plans, $pickup, $adoption, $offline, $next_action, \@notices );
    AAPP::Logger::log_event( $COMMAND, $event_name, $telemetry_data );
    return RETURN_OK;
}

sub _refuse
{
    my ( $json, $message ) = @_;
    print STDERR "$message\n";
    if ($json) {
        print STDOUT AAPP::JSON::error_document( $COMMAND, $message ), "\n";
        return RETURN_FAIL;
    }
    AAPP::Logger::print_msg( 'ERROR', $message );
    return RETURN_FAIL;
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

sub _collect_pause
{
    my ($ctx) = @_;
    my $local_f = "$ctx->{common_dir}/aapp_paused";
    if ( -f $local_f ) {
        my ( $rc, $d, $why ) = AAPP::JSON::decode_file($local_f);
        if ( $rc == 1 && ref($d) eq 'HASH' ) {
            my $reason = $d->{reason} // 'unspecified';
            my $ts     = $d->{timestamp} // '';
            my $label  = $ts;
            if ( $ts =~ /^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)/ ) {
                my $epoch = Time::Local::timegm( $6, $5, $4, $3, $2 - 1, $1 );
                my $mins  = int( ( time() - $epoch ) / 60 );
                my $rel   = $mins < 1 ? 'just now' : $mins == 1 ? '1 minute ago' : $mins < 60 ? "$mins minutes ago"
                    : $mins < 1440 ? int( $mins / 60 ) . ' hour(s) ago' : int( $mins / 1440 ) . ' day(s) ago';
                $label = "$1-$2-$3 $4:$5:$6 ($rel)";
            }
            my @stashes;
            my $snap = ref( $d->{snapshot} ) eq 'HASH' ? $d->{snapshot} : {};
            foreach my $s ( ref( $snap->{stashes} ) eq 'ARRAY' ? @{ $snap->{stashes} } : () ) {
                my $wt     = $s->{worktree} // '.';
                my $rel_wt = $wt ne '' ? AAPP::Paths::rel_path( $ctx->{root}, $wt ) : '.';
                push @stashes, { worktree => $rel_wt, branch => $s->{branch} };
            }
            return {
                scope     => 'local',
                reason    => $reason,
                paused_at => $ts,
                label     => $label,
                stashes   => \@stashes,
            };
        }
    }

    my $shared_f = "$ctx->{plans_dir}/PAUSED.md";
    if ( -f $shared_f ) {
        open my $fh, '<:encoding(UTF-8)', $shared_f or return;
        my ( $reason, $ts, $init );
        while ( my $line = <$fh> ) {
            if ( $line =~ /^\*\s+\*\*Reason:\*\*\s*(.*)/ )    { $reason = $1; chomp($reason); }
            if ( $line =~ /^\*\s+\*\*Timestamp:\*\*\s*(.*)/ ) { $ts     = $1; chomp($ts); }
            if ( $line =~ /^\*\s+\*\*Initiator:\*\*\s*(.*)/ ) { $init   = $1; chomp($init); }
        }
        close $fh;
        return {
            scope     => 'team',
            reason    => $reason,
            paused_at => $ts,
            initiator => $init,
            stashes   => [],
        };
    }
    return;
}

sub _collect_templates
{
    my ($ctx) = @_;
    my $ver = $ENV{AAPP_VERSION} || '0.9.0';
    my @drifted;

    my $pt = "$ctx->{plans_dir}/plan-template.md";
    if ( -f $pt ) {
        open my $fh, '<:encoding(UTF-8)', $pt or die $!;
        my $content = do { local $/; <$fh> } // '';
        close $fh;
        if ( $content =~ /Draft|Ready for Execution/ && $content !~ /🔷 Frozen/ ) {
            push @drifted, { file => '.plans/plan-template.md', reason => 'carries retired enum' };
        } elsif ( $content !~ /<!-- AAPP-PROTOCOL:START v\Q$ver\E -->/ ) {
            push @drifted, { file => '.plans/plan-template.md', reason => 'carries drifted protocol block' };
        }
    }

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
    my @blockers = AAPP::State::roadmap_blockers();
    my @queued   = AAPP::State::roadmap_queued();
    my @ids;
    my %seen;
    foreach my $id ( @blockers, @queued ) {
        push @ids, $id unless $seen{$id}++;
    }
    foreach my $row ( AAPP::State::ledger_offline_rows() ) {
        my $id = $row->[0] =~ s/^#//r;
        push @ids, $id unless $seen{$id}++;
    }

    my @records;
    if (@ids) {
        @records = AAPP::State::issue_records(@ids);
        if ( AAPP::State::ledger_branch_map() ) {
            eval { require AAPP::Issue; };
            my $view_branch = eval { AAPP::Issue::issue_view_branch() };
            my $dev_branch  = eval { AAPP::Issue::issue_dev_branch() };
            @records = AAPP::State::records_by_branch( \@records, $view_branch, $dev_branch, 0 );
        }
    }

    my $all_open   = scalar( AAPP::State::ledger_rows() ) // 0;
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
    my %plan_map;
    foreach my $p (@plans_raw) {
        my $id = AAPP::State::plan_id($p);
        $plan_map{$id} = $p if defined $id;
        $plan_map{ File::Basename::basename($p) } = $p;
    }

    # Queue ordering via .plans/plans_road_map.md (P-118/P-119)
    my @queued_ids;
    my $rdm_file = "$ctx->{plans_dir}/plans_road_map.md";
    if ( -f $rdm_file ) {
        open my $fh, '<:encoding(UTF-8)', $rdm_file;
        if ($fh) {
            while ( my $line = <$fh> ) {
                if ( $line =~ /^\s*-\s*`?(P-[0-9]+)`?/ || $line =~ /\b(P-[0-9]+)\b/ ) {
                    push @queued_ids, $1;
                }
            }
            close $fh;
        }
    } elsif ( -f "$ctx->{plans_dir}/state_matrix.md" ) {
        # Fallback to roadmap section of state_matrix if roadmap file not yet seeded
        open my $fh, '<:encoding(UTF-8)', "$ctx->{plans_dir}/state_matrix.md";
        if ($fh) {
            my $in_rdm = 0;
            while ( my $line = <$fh> ) {
                if ( $line =~ /^##\s+🚦\s+Recommended Implementation Roadmap/ ) { $in_rdm = 1; next; }
                if ( $in_rdm && $line =~ /^##\s+/ )                           { $in_rdm = 0; last; }
                if ($in_rdm) {
                    while ( $line =~ /(P-[0-9]+)/g ) {
                        push @queued_ids, $1;
                    }
                }
            }
            close $fh;
        }
    }

    # Notice for queued plan IDs missing from .plans/current/
    foreach my $qid (@queued_ids) {
        if ( !exists $plan_map{$qid} ) {
            push @{$notices}, {
                level   => 'warning',
                section => 'plans',
                place   => 'before',
                text    => "⚠️  Queued plan $qid is not in .plans/current/",
            };
        }
    }

    # Group members map
    my %group_members;
    foreach my $p (@plans_raw) {
        my $grp = AAPP::State::plan_field( $p, 'Group' ) // '';
        $grp =~ s/\s.*//;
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
            my $grp = AAPP::State::plan_field( $pf, 'Group' ) // '';
            $grp =~ s/\s.*//;
            next if $grp ne '' && $grp ne 'none' && exists $plan_map{$grp};
            push @ordered_files, $pf unless $seen_files{$pf}++;
        }
    }

    # 2. Remaining active plans
    foreach my $pf (@plans_raw) {
        my $grp = AAPP::State::plan_field( $pf, 'Group' ) // '';
        $grp =~ s/\s.*//;
        next if $grp ne '' && $grp ne 'none' && exists $plan_map{$grp};
        push @ordered_files, $pf unless $seen_files{$pf}++;
    }

    my @items;
    foreach my $pf (@ordered_files) {
        my $rec = _build_plan_record( $ctx, $pf, 0 );
        push @items, $rec;

        # Nest members if group plan
        if ( AAPP::State::is_group_plan($pf) ) {
            my @members = AAPP::State::group_members($pf);
            my @nested_objs;
            foreach my $m (@members) {
                if ( my $mpf = $plan_map{$m} ) {
                    my $mrec = _build_plan_record( $ctx, $mpf, 1 );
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
        my $bg  = AAPP::State::plan_field( $bpf, 'Group' ) // '';
        $bg =~ s/\s.*//;
        if ( $bg ne '' && exists $plan_map{$bg} ) {
            my $gfile = File::Basename::basename( $plan_map{$bg} );
            push @{$notices}, {
                level   => 'info',
                section => 'plans',
                place   => 'after',
                text    => "📖 Bound to $bound, member of group $bg: re-read the whole group plan (§1 Goal, §2 Shared Decisions, ## Architecture & Codemap) in $gfile before continuing.",
            };
        }
    }

    return { items => \@items };
}

sub _build_plan_record
{
    my ( $ctx, $pf, $depth ) = @_;
    my $id    = AAPP::State::plan_id($pf);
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

    my $kind = AAPP::State::is_group_plan($pf) ? 'group' : 'plan';

    my $slug        = AAPP::Config::plan_status_slug($pf) // 'active';
    my $label       = AAPP::Config::plan_status_text($pf) // 'Active';
    my $grp         = AAPP::State::plan_field( $pf, 'Group' );
    $grp =~ s/\s.*// if defined $grp;
    my $target_raw  = AAPP::State::plan_field( $pf, 'Target Issue / Milestone' );
    my $target_iss;
    if ( defined $target_raw && $target_raw =~ /(#[A-Za-z0-9_-]+)/ && AAPP::State::issue_id_valid($1) ) {
        $target_iss = $1;
    }

    my $blocked_raw = AAPP::State::plan_field( $pf, 'Blocked On' ) // '';
    my @blocked     = ( $blocked_raw =~ /(#[A-Za-z0-9-]+)/g );

    my ( $wt, $wtb ) = AAPP::State::plan_worktree($pf);
    my $fb = AAPP::State::plan_field( $pf, 'Feature Branch' );
    $fb = undef if defined $fb && $fb eq 'none';

    my ( $done, $total, $unit ) = AAPP::State::plan_progress($pf);
    my $progress;
    if ( defined $total && $total > 0 ) {
        $progress = { done => $done, total => $total, unit => $unit };
    }

    # The requests of a ledger: a group plan's, or a plan in no group's own (P-130)
    my ( $requests, $must_rebase );
    my @reqs = ( $kind eq 'group' || !defined $grp || $grp eq '' || $grp eq 'none' ) ? AAPP::State::amend_requests($pf) : ();
    if ( $kind eq 'group' || @reqs ) {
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
    # A pending file request a held file keeps waiting, with its holder (read now, never written; P-130)
    my @waits;
    foreach my $r ( grep { $_->{state} eq 'pending' && $_->{path} ne '' } @reqs ) {
        my @held = AAPP::State::request_holders($r);
        push @waits, "R$r->{n} ($r->{requester}) waits for " . join( ', ', @held ) . ": `$r->{path}`" if @held;
    }

    return {
        id             => $id,
        file           => $base,
        title          => $title,
        kind           => $kind,
        status         => $slug,
        status_label   => $label,
        group          => ( defined $grp && $grp ne 'none' ? $grp : undef ),
        target_issue   => $target_iss,
        blocked_on     => \@blocked,
        worktree       => $wt,
        branch         => $wtb,
        feature_branch => $fb,
        depth          => $depth,
        members        => [],
        requests       => $requests,
        must_rebase    => $must_rebase,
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
                    text    => "⚠️  " . ( $title // 'pickup entry' ) . ": names $p, which is not on this machine.",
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

    my @active   = map { /^#/ ? $_ : "#$_" } AAPP::State::ledger_offline_ids('active');
    my @archived = map { /^#/ ? $_ : "#$_" } AAPP::State::ledger_offline_ids('archive');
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
            my $cnt   = $p->{requests}{pending};
            my $scope = $p->{kind} eq 'group' ? "group $p->{id}" : $p->{id};
            return {
                kind    => 'approve',
                text    => "$cnt amendment request(s) wait for approval in $p->{id}: review them with 'aapp plan amend $scope status', then 'aapp plan amend $scope approve <n>' or 'refuse <n> \"<reason>\"'.",
                command => "aapp plan amend $scope status",
            };
        }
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

sub _render_terminal
{
    my ( $ctx, $ov, $templates, $pause, $shipped, $issues, $plans, $pickup, $adoption, $offline, $next_action, $notices ) = @_;
    my $width = $ctx->{width};
    my $frame = '=' x $width;

    print "$frame\n";
    foreach my $l ( AAPP::Text::out_wrap( "🧭 AAPP Context Recovery Briefing", 2, 4, $width ) ) {
        print "$l\n";
    }
    foreach my $l ( AAPP::Text::out_wrap( "📍 Repo: $ctx->{root}", 2, 4, $width ) ) {
        print "$l\n";
    }
    foreach my $l ( AAPP::Text::out_wrap( _render_overview_line($ov), 2, 4, $width ) ) {
        print "$l\n";
    }

    my $t_count = scalar( @{ $templates->{drifted} } );
    if ( $t_count == 0 ) {
        foreach my $l ( AAPP::Text::out_wrap( "📑 Templates:  All worktree templates synced (v$templates->{version})", 2, 4, $width ) ) {
            print "$l\n";
        }
    } elsif ( $t_count == 1 ) {
        my $d = $templates->{drifted}[0];
        foreach my $l ( AAPP::Text::out_wrap( "📑 Templates:  1 template drifted -> run 'aapp init' ($d->{file} $d->{reason})", 2, 4, $width ) ) {
            print "$l\n";
        }
    } else {
        my $d = $templates->{drifted}[0];
        foreach my $l ( AAPP::Text::out_wrap( "📑 Templates:  $t_count templates drifted -> run 'aapp init' ($d->{file} $d->{reason}, ...)", 2, 4, $width ) ) {
            print "$l\n";
        }
    }
    print "$frame\n";

    # Emergency Pause Banner
    if ( defined $pause ) {
        print "\n🛑 PROJECT STATUS: PAUSED\n";
        if ( $pause->{scope} eq 'team' ) {
            print "   Scope  : Team-Wide (.plans/PAUSED.md)\n";
            print "   Reason : $pause->{reason}\n" if defined $pause->{reason};
            print "   Timestamp : $pause->{paused_at}\n" if defined $pause->{paused_at};
            print "   Initiator : $pause->{initiator}\n" if defined $pause->{initiator};
        } else {
            print "   Reason : $pause->{reason}\n";
            print "   Paused : $pause->{label}\n";
            my $cnt = scalar( @{ $pause->{stashes} } );
            if ($cnt) {
                my $names = join( ', ', map { $_->{worktree} . ( $_->{branch} ? " ($_->{branch})" : '' ) } @{ $pause->{stashes} } );
                print "   Stashes: $cnt worktree(s) quarantined ($names)\n";
            } else {
                print "   Stashes: 0 worktrees quarantined (clean on pause)\n";
            }
        }
        print "   Notice : All codebase modifications and commits are strictly refused.\n";
        print "   To resume: aapp pause resume\n";
    }

    # Pillar 1: Shipped
    print "\n📦 [1/4] SHIPPED (Recently Landed / Unreleased)\n";
    if ( !defined $shipped->{source} ) {
        print "  (CHANGELOG.md not found)\n";
    } elsif ( !@{ $shipped->{entries} } ) {
        print "  (No unreleased changelog entries yet)\n";
    } else {
        foreach my $e ( @{ $shipped->{entries} } ) {
            my $text = AAPP::Text::out_cut( $e->{text}, $ctx->{text_max} );
            foreach my $l ( AAPP::Text::out_wrap( "- $text", 2, 4, $width ) ) {
                print "$l\n";
            }
        }
        if ( $shipped->{more} > 0 ) {
            foreach my $l ( AAPP::Text::out_wrap( "(more in $shipped->{source})", 2, 3, $width ) ) {
                print "$l\n";
            }
        }
    }

    # Pillar 2: Issues
    print "\n🐛 [2/4] ISSUES (Work Queue & Ledger)\n";
    if ( @{ $issues->{queue} } ) {
        my @queue = @{ $issues->{queue} };
        if ( AAPP::State::ledger_branch_map() ) {
            eval { require AAPP::Issue; };
            my $view_branch = eval { AAPP::Issue::issue_view_branch() };
            my $dev_branch  = eval { AAPP::Issue::issue_dev_branch() };
            @queue = AAPP::State::records_by_branch( \@queue, $view_branch, $dev_branch, 1 );
        }
        my @lines = AAPP::Output::issue_render_terminal( \@queue, $width, $ctx->{text_max} );
        foreach my $line (@lines) {
            print "$line\n";
        }
    }
    if ( !@{ $issues->{queue} } && $issues->{unqueued} == 0 ) {
        foreach my $l ( AAPP::Text::out_wrap( "(No open issues)", 2, 3, $width ) ) {
            print "$l\n";
        }
    } elsif ( !@{ $issues->{queue} } ) {
        foreach my $l ( AAPP::Text::out_wrap( "(Nothing queued for work: a person queues an issue with 'aapp issue queue <num>')", 2, 3, $width ) ) {
            print "$l\n";
        }
    }
    if ( $issues->{unqueued} > 0 ) {
        foreach my $l ( AAPP::Text::out_wrap( "ℹ️  $issues->{unqueued} more issue(s) logged, not queued for work: aapp issue list", 2, 4, $width ) ) {
            print "$l\n";
        }
    }
    _print_notices( 'issues', 'after', $notices, $width );

    # Pillar 3: Plans
    print "\n🗺️  [3/4] PLANS (Active Blueprints)\n";
    _print_notices( 'plans', 'before', $notices, $width );
    if ( -d "$ctx->{plans_dir}/current" ) {
        if ( !@{ $plans->{items} } ) {
            foreach my $l ( AAPP::Text::out_wrap( "(No active plans in .plans/current/)", 2, 3, $width ) ) {
                print "$l\n";
            }
        } else {
            _render_plan_board_lines( $ctx, $plans );
        }
        _print_notices( 'plans', 'after', $notices, $width );
    } else {
        foreach my $l ( AAPP::Text::out_wrap( "(.plans/ worktree not mounted. Run 'aapp init' to mount)", 2, 3, $width ) ) {
            print "$l\n";
        }
    }

    # Pillar 4: Pickup
    print "\n💡 [4/4] PICKUP QUEUE (Unprocessed Ideas)\n";
    if ( -f "$ctx->{plans_dir}/pickup.md" ) {
        if ( $pickup->{total} > 0 ) {
            print "  ($pickup->{total} unworked ideas found in pickup.md):\n";
            foreach my $item ( @{ $pickup->{items} } ) {
                if ( defined $item->{title} && $item->{title} ne '' ) {
                    foreach my $l ( AAPP::Text::out_wrap( "- [ ] $item->{title}", 2, 8, $width ) ) {
                        print "$l\n";
                    }
                    if ( defined $item->{text} && $item->{text} ne '' ) {
                        my $cut_txt = AAPP::Text::out_cut( $item->{text}, $ctx->{text_max} );
                        foreach my $l ( AAPP::Text::out_wrap( $cut_txt, 8, 8, $width ) ) {
                            print "$l\n";
                        }
                    }
                } else {
                    my $cut_txt = AAPP::Text::out_cut( $item->{text}, $ctx->{text_max} );
                    foreach my $l ( AAPP::Text::out_wrap( "- [ ] $cut_txt", 2, 8, $width ) ) {
                        print "$l\n";
                    }
                }
                if ( defined $item->{age} && $item->{age} ne "" ) {
                    print "        age: $item->{age}\n";
                }
                foreach my $f ( @{ $item->{files} } ) {
                    print "        files: $f\n";
                }
            }
            if ( $pickup->{total} > @{ $pickup->{items} } ) {
                my $rem = $pickup->{total} - scalar( @{ $pickup->{items} } );
                print "  ... and $rem more (see $pickup->{source})\n";
            }
        } else {
            foreach my $l ( AAPP::Text::out_wrap( "Pickup: empty (All ideas digested!)", 2, 4, $width ) ) {
                print "$l\n";
            }
        }
        _print_notices( 'pickup', 'after', $notices, $width );
    } else {
        foreach my $l ( AAPP::Text::out_wrap( "Pickup: empty (.plans/pickup.md not found)", 2, 4, $width ) ) {
            print "$l\n";
        }
    }

    if ( $adoption->{open} > 0 ) {
        print "\n";
        foreach my $l ( AAPP::Text::out_wrap( "📋 Adoption: $adoption->{open} open task(s) in $adoption->{source}", 0, 4, $width ) ) {
            print "$l\n";
        }
    }

    print "\n$frame\n";
    if ( defined $offline ) {
        print "\n📡 Staged Offline Work (.offline):\n";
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
            foreach my $l ( AAPP::Text::out_wrap( $line, 3, 5, $width ) ) {
                print "$l\n";
            }
        }
        if (@oplans) {
            my $line = "- Draft Plans: " . scalar(@oplans) . " offline blueprint(s) (" . join(', ', @oplans) . ")";
            foreach my $l ( AAPP::Text::out_wrap( $line, 3, 5, $width ) ) {
                print "$l\n";
            }
        }
        if ($steps > 0) {
            foreach my $l ( AAPP::Text::out_wrap( "- Outbox: $steps step(s) not yet sent to the provider", 3, 5, $width ) ) {
                print "$l\n";
            }
        }
        foreach my $l ( AAPP::Text::out_wrap( "Action: Run 'aapp offline sync' when online to publish.", 3, 5, $width ) ) {
            print "$l\n";
        }
    }
    foreach my $l ( AAPP::Text::out_wrap( "➡️  Next Action: $next_action->{text}", 0, 4, $width ) ) {
        print "$l\n";
    }
    return;
}

sub _render_plans_board
{
    my ( $ctx, $plans, $notices ) = @_;
    _print_notices( 'plans', 'before', $notices, $ctx->{width} );
    _render_plan_board_lines( $ctx, $plans );
    _print_notices( 'plans', 'after', $notices, $ctx->{width} );
    return;
}

sub _render_plan_board_lines
{
    my ( $ctx, $plans ) = @_;
    my $width = $ctx->{width};
    foreach my $p ( @{ $plans->{items} } ) {
        my $lbl = $p->{status_label};
        $lbl .= " → $p->{worktree}" if defined $p->{worktree} && $p->{worktree} ne '';
        if ( defined $p->{progress} ) {
            if ( $p->{kind} eq 'group' || $p->{status} eq 'in-development' || $p->{status} eq 'blocked' ) {
                $lbl .= " · $p->{progress}{unit} $p->{progress}{done}/$p->{progress}{total}";
            }
        }
        my $line = "$p->{file}  ($lbl)";
        $line = "$p->{id}: $line" if defined $p->{id} && $p->{id} ne '';
        if ( $p->{depth} == 1 ) {
            foreach my $l ( AAPP::Text::out_wrap( "↳ $line", 6, 8, $width ) ) {
                print "$l\n";
            }
        } else {
            foreach my $l ( AAPP::Text::out_wrap( "• $line", 2, 4, $width ) ) {
                print "$l\n";
            }
        }

        if ( defined $p->{requests} ) {
            my $req   = $p->{requests};
            my $scope = $p->{kind} eq 'group' ? "group $p->{id}" : $p->{id};
            if ( ( $req->{pending} // 0 ) > 0 ) {
                foreach my $l ( AAPP::Text::out_wrap( "$req->{pending} request(s) wait for approval: aapp plan amend $scope status", 10, 12, $width ) ) {
                    print "$l\n";
                }
            }
            foreach my $w ( @{ $p->{waits} // [] } ) {
                print "$_\n" foreach AAPP::Text::out_wrap( $w, 10, 12, $width );
            }
        }
    }
    return;
}

sub _print_notices
{
    my ( $section, $place, $notices, $width ) = @_;
    foreach my $n ( @{$notices} ) {
        if ( $n->{section} eq $section && $n->{place} eq $place ) {
            foreach my $l ( AAPP::Text::out_wrap( $n->{text}, 2, 4, $width ) ) {
                print "$l\n";
            }
        }
    }
    return;
}

sub _render_json
{
    my ( $ctx, $ov, $templates, $pause, $shipped, $issues, $plans, $pickup, $adoption, $offline, $next_action, $notices ) = @_;

    my @notice_items;
    foreach my $n ( @{$notices} ) {
        push @notice_items, [ $n->{level}, $n->{section}, $n->{text} ];
    }
    my $notices_json = AAPP::JSON::notices_json(@notice_items);

    my ( $rc, @envelope ) = AAPP::JSON::envelope_pairs( $COMMAND, $notices_json );
    if ( $rc != RETURN_OK ) {
        _refuse( 1, "Failed to build JSON envelope." );
        return;
    }

    # Overview
    my $overview_obj = AAPP::JSON::json_obj(
        issues        => AAPP::JSON::json_num( $ov->{issues} ),
        next_issues   => AAPP::JSON::json_strlist( @{ $ov->{next_issues} } ),
        plans         => AAPP::JSON::json_num( $ov->{plans} ),
        roadmap_plans => AAPP::JSON::json_strlist( @{ $ov->{roadmap_plans} } ),
        pickup        => AAPP::JSON::json_num( $ov->{pickup} ),
        adoption      => AAPP::JSON::json_num( $ov->{adoption} ),
    );

    # Templates
    my @drifted_objs = map {
        AAPP::JSON::json_obj(
            file   => AAPP::JSON::json_str( $_->{file} ),
            reason => AAPP::JSON::json_str( $_->{reason} ),
        )
    } @{ $templates->{drifted} };
    my $templates_obj = AAPP::JSON::json_obj(
        synced  => AAPP::JSON::json_bool( $templates->{synced} ),
        version => AAPP::JSON::json_str( $templates->{version} ),
        drifted => AAPP::JSON::json_list(@drifted_objs),
    );

    # Pause
    my $pause_obj = 'null';
    if ( defined $pause ) {
        my @stashes_objs = map {
            AAPP::JSON::json_obj(
                worktree => AAPP::JSON::json_str( $_->{worktree} ),
                branch   => AAPP::JSON::json_strn( $_->{branch} ),
            )
        } @{ $pause->{stashes} };
        $pause_obj = AAPP::JSON::json_obj(
            scope     => AAPP::JSON::json_str( $pause->{scope} ),
            reason    => AAPP::JSON::json_strn( $pause->{reason} ),
            paused_at => AAPP::JSON::json_strn( $pause->{paused_at} ),
            stashes   => AAPP::JSON::json_list(@stashes_objs),
        );
    }

    # Shipped
    my @entry_objs = map {
        AAPP::JSON::json_obj(
            section => AAPP::JSON::json_strn( $_->{section} ),
            text    => AAPP::JSON::json_str( $_->{text} ),
            plan    => AAPP::JSON::json_strn( $_->{plan} ),
            issue   => AAPP::JSON::json_strn( $_->{issue} ),
            commit  => AAPP::JSON::json_strn( $_->{commit} ),
            date    => AAPP::JSON::json_strn( $_->{date} ),
        )
    } @{ $shipped->{entries} };
    my $shipped_obj = AAPP::JSON::json_obj(
        source  => AAPP::JSON::json_strn( $shipped->{source} ),
        entries => AAPP::JSON::json_list(@entry_objs),
        more    => AAPP::JSON::json_num( $shipped->{more} ),
    );

    # Issues
    my $queue_json = AAPP::Output::issue_render_json( $issues->{queue} );
    my $issues_obj = AAPP::JSON::json_obj(
        queue    => $queue_json,
        unqueued => AAPP::JSON::json_num( $issues->{unqueued} ),
    );

    # Plans
    my @plan_objs;
    foreach my $p ( grep { $_->{depth} == 0 } @{ $plans->{items} } ) {
        push @plan_objs, _plan_to_json($p);
    }
    my $plans_obj = AAPP::JSON::json_obj(
        items => AAPP::JSON::json_list(@plan_objs),
    );

    # Pickup
    my @pickup_objs = map {
        AAPP::JSON::json_obj(
            title => AAPP::JSON::json_strn( $_->{title} ),
            text  => AAPP::JSON::json_str( $_->{text} ),
            files => AAPP::JSON::json_strlist( @{ $_->{files} } ),
        )
    } @{ $pickup->{items} };
    my $pickup_obj = AAPP::JSON::json_obj(
        source => AAPP::JSON::json_strn( $pickup->{source} ),
        items  => AAPP::JSON::json_list(@pickup_objs),
        total  => AAPP::JSON::json_num( $pickup->{total} ),
    );

    # Adoption
    my $adoption_obj = AAPP::JSON::json_obj(
        source => AAPP::JSON::json_str( $adoption->{source} ),
        open   => AAPP::JSON::json_num( $adoption->{open} ),
    );

    # Offline
    my $offline_obj = 'null';
    if ( defined $offline ) {
        $offline_obj = AAPP::JSON::json_obj(
            issues   => AAPP::JSON::json_strlist( @{ $offline->{issues} } ),
            archived => AAPP::JSON::json_strlist( @{ $offline->{archived} } ),
            plans    => AAPP::JSON::json_strlist( @{ $offline->{plans} } ),
            outbox   => AAPP::JSON::json_num( $offline->{outbox} ),
        );
    }

    # Next Action
    my $next_obj = AAPP::JSON::json_obj(
        kind    => AAPP::JSON::json_str( $next_action->{kind} ),
        text    => AAPP::JSON::json_str( $next_action->{text} ),
        command => AAPP::JSON::json_str( $next_action->{command} ),
    );

    my $doc = AAPP::JSON::json_obj(
        @envelope,
        overview    => $overview_obj,
        templates   => $templates_obj,
        pause       => $pause_obj,
        shipped     => $shipped_obj,
        issues      => $issues_obj,
        plans       => $plans_obj,
        pickup      => $pickup_obj,
        adoption    => $adoption_obj,
        offline     => $offline_obj,
        next_action => $next_obj,
    );

    print AAPP::JSON::pretty($doc), "\n";
    return;
}

sub _plan_to_json
{
    my ($p) = @_;
    my $prog = 'null';
    if ( defined $p->{progress} ) {
        $prog = AAPP::JSON::json_obj(
            done  => AAPP::JSON::json_num( $p->{progress}{done} ),
            total => AAPP::JSON::json_num( $p->{progress}{total} ),
            unit  => AAPP::JSON::json_str( $p->{progress}{unit} ),
        );
    }

    my $req = 'null';
    if ( defined $p->{requests} ) {
        $req = AAPP::JSON::json_obj(
            pending  => AAPP::JSON::json_num( $p->{requests}{pending} ),
            approved => AAPP::JSON::json_num( $p->{requests}{approved} ),
            refused  => AAPP::JSON::json_num( $p->{requests}{refused} ),
            landed   => AAPP::JSON::json_num( $p->{requests}{landed} ),
            applied  => AAPP::JSON::json_num( $p->{requests}{applied} ),
        );
    }

    my $must_rebase = 'null';
    if ( defined $p->{must_rebase} ) {
        $must_rebase = AAPP::JSON::json_strlist( @{ $p->{must_rebase} // [] } );
    }

    my @member_objs;
    foreach my $m ( @{ $p->{member_records} // [] } ) {
        push @member_objs, _plan_to_json($m);
    }

    my $clean_lbl = $p->{status_label};
    $clean_lbl =~ s/^[^A-Za-z]+//;

    return AAPP::JSON::json_obj(
        id             => AAPP::JSON::json_strn( $p->{id} ),
        file           => AAPP::JSON::json_str( $p->{file} ),
        title          => AAPP::JSON::json_str( $p->{title} ),
        kind           => AAPP::JSON::json_str( $p->{kind} ),
        status         => AAPP::JSON::json_strn( $p->{status} ),
        status_label   => AAPP::JSON::json_str($clean_lbl),
        group          => AAPP::JSON::json_strn( $p->{group} ),
        target_issue   => AAPP::JSON::json_strn( $p->{target_issue} ),
        blocked_on     => AAPP::JSON::json_strlist( @{ $p->{blocked_on} } ),
        worktree       => AAPP::JSON::json_strn( $p->{worktree} ),
        branch         => AAPP::JSON::json_strn( $p->{branch} ),
        feature_branch => AAPP::JSON::json_strn( $p->{feature_branch} ),
        members        => AAPP::JSON::json_list(@member_objs),
        requests       => $req,
        must_rebase    => $must_rebase,
        progress       => $prog,
    );
}

1;
