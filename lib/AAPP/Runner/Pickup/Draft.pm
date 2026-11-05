package AAPP::Runner::Pickup::Draft;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use File::Copy ();
use File::Path ();

use AAPP::CommitEngine ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_PICKUP_TITLE_MAX ISSUE_SYMPTOM_MAX);
use AAPP::HookDispatcher ();
use AAPP::Issue ();
use AAPP::JSON ();
use AAPP::Logger ();
use AAPP::Paths ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::Runner::Issue::Log ();
use AAPP::State ();

our $USAGE = 'aapp pickup draft "<key>" [plan <slug> | issue <sev> <type>]';

# Usage     : AAPP::Runner::Pickup::Draft->run($key, [plan <slug> | issue <sev> <type>])
# Purpose   : Promotion Bridge: Scaffolds a new plan or issue from the idea, copies detail file,
#             and removes the pickup line in one atomic commit.
# Returns   : RETURN_OK; RETURN_FAIL on error.
sub run
{
    my ( $class, @args ) = @_;
    my @orig_args = @args;
    my $json = $AAPP::Runner::global_json || grep { $_ eq 'json' } @args;
    @args = grep { $_ ne 'json' } @args;

    if ( !@args ) {
        return _refuse( $json, "Usage: $USAGE" );
    }

    my $key = shift(@args);

    my $mode = 'plan';
    my $slug = undef;
    my ( $sev, $type ) = ( 'Medium', 'CORE' );

    if (@args) {
        if ( $args[0] eq 'plan' ) {
            shift(@args);
            $slug = shift(@args) if @args;
        } elsif ( $args[0] eq 'issue' ) {
            $mode = 'issue';
            shift(@args);
            $sev  = shift(@args) if @args;
            $type = shift(@args) if @args;
        } else {
            $slug = shift(@args);
        }
    }

    my $plans = AAPP::State::plans_root();
    if ( !defined $plans || !-d $plans ) {
        return _refuse( $json, ".plans directory not found. Run 'aapp init'." );
    }

    my $pickup_file = "$plans/pickup.md";
    my $pickup_dir  = "$plans/pickup";

    my ( $r_rc, $target_item, $err_msg ) = AAPP::Pickup::resolve_key( $key, $pickup_file, $pickup_dir );
    if ( $r_rc != RETURN_OK ) {
        return _refuse( $json, $err_msg );
    }

    # pre-pickup hook gate
    my $pre_rc = AAPP::HookDispatcher::dispatch_hook(
        'pre-pickup',
        '{"command": "pickup", "event": "draft", "args": [' . join( ', ', map { AAPP::JSON::json_str($_) } @orig_args ) . ']}'
    );
    if ( $pre_rc != 0 ) {
        return RETURN_FAIL;
    }

    if ( $mode eq 'issue' ) {
        if ( !grep { $_ eq $sev } @AAPP::Runner::Issue::Log::SEVERITIES ) {
            return _refuse( $json, "Severity '$sev' is not one of " . join( ', ', @AAPP::Runner::Issue::Log::SEVERITIES ) . ". Usage: $USAGE" );
        }
        if ( $type !~ /^[A-Z0-9_-]+$/ ) {
            return _refuse( $json, "Type '$type' is not an uppercase token (CORE, CLI, DOCS, …). Usage: $USAGE" );
        }

        my $symptom = $target_item->{description};
        if ( length($symptom) > ISSUE_SYMPTOM_MAX ) {
            $symptom = substr( $symptom, 0, ISSUE_SYMPTOM_MAX - 3 ) . '...';
        }

        my $loc = $target_item->{file} ne '' ? $target_item->{file} : '—';

        if ( AAPP::Issue::issue_lock() != RETURN_OK ) {
            return RETURN_FAIL;
        }

        my ( $l_rc, $n, $offline ) = AAPP::Issue::issue_log_row(
            $sev, $type, $symptom, $loc, '', '', "Promoted from pickup idea: $target_item->{title}"
        );
        if ( $l_rc != RETURN_OK ) {
            AAPP::Issue::issue_unlock();
            return $l_rc;
        }

        # Remove line from pickup.md
        my ( $items, $raw_lines ) = AAPP::Pickup::read_pickup( $pickup_file, $pickup_dir );
        my $target_raw = $target_item->{raw_line};
        my @remaining = grep { $_ ne $target_raw } @$raw_lines;

        if ( open my $pfh, '>:encoding(UTF-8)', $pickup_file ) {
            for my $l (@remaining) {
                print $pfh "$l\n";
            }
            close $pfh;
        } else {
            AAPP::Issue::issue_unlock();
            return _refuse( $json, "Could not write $pickup_file: $!" );
        }

        my @paths_to_commit = ( 'pickup.md', AAPP::State::ledger_commit_paths(qw(issues roadmap)) );
        my $subj = "issue(log): #$n from pickup";
        if ( AAPP::CommitEngine::plans_commit( $subj, @paths_to_commit ) != RETURN_OK ) {
            AAPP::Issue::issue_unlock();
            return RETURN_FAIL;
        }
        AAPP::Issue::issue_unlock();

        my $commit_sha = AAPP::Pickup::last_commit_sha($plans) // '';

        if ($json) {
            my $doc = AAPP::JSON::json_obj(
                command  => AAPP::JSON::json_str('pickup'),
                action   => AAPP::JSON::json_str('draft'),
                target   => AAPP::JSON::json_str('issue'),
                issue_id => AAPP::JSON::json_str("#$n"),
                commit   => AAPP::JSON::json_str($commit_sha),
                title    => AAPP::JSON::json_str( $target_item->{title} ),
            );
            print STDOUT "$doc\n";
        } else {
            AAPP::Logger::print_msg( 'NOTICE', "Promoted pickup idea '$target_item->{title}' to issue #$n" );
        }

        AAPP::HookDispatcher::dispatch_hook(
            'post-pickup',
            '{"command": "pickup", "event": "draft", "target": "issue", "issue_id": ' . AAPP::JSON::json_str("#$n")
              . ', "commit": ' . AAPP::JSON::json_str($commit_sha) . '}'
        );

        return RETURN_OK;
    }

    # Mode: plan
    unless ( defined $slug && $slug ne '' ) {
        $slug = lc( $target_item->{title} );
        $slug =~ s/[^a-z0-9]+/-/g;
        $slug =~ s/^-+|-+$//g;
        if ( length($slug) > 60 ) {
            $slug = substr( $slug, 0, 60 );
            $slug =~ s/-[^-]*$// if $slug =~ /-/;
        }
    }

    if ( $slug eq '' ) {
        return _refuse( $json, "Could not derive a valid slug from title '$target_item->{title}'. Provide 'plan <slug>'." );
    }

    my ( $a_rc, $plan_id ) = AAPP::State::allocate_plan_id();
    if ( $a_rc != RETURN_OK ) {
        return _refuse( $json, "Failed to allocate Plan ID." );
    }

    my $num = $plan_id =~ s/^P-//r;
    my $plan_rel = "current/P${num}-${slug}.md";
    my $target_plan_file = "$plans/$plan_rel";

    my $paths_res = AAPP::Paths::resolve() // {};
    my $root      = $paths_res->{root} // ".";
    my $primary   = $paths_res->{primary_root} // $root;
    my @candidates = (
        $ENV{AAPP_TEMPLATES} ? "$ENV{AAPP_TEMPLATES}/plan-template.md" : (),
        "$root/templates/plan-template.md",
        "$primary/templates/plan-template.md",
        "$plans/plan-template.md",
    );
    my ($full_tpl) = grep { -f $_ } @candidates;
    unless ( $full_tpl && -f $full_tpl ) {
        return _refuse( $json, "Template templates/plan-template.md not found." );
    }

    open my $tfh, '<:encoding(UTF-8)', $full_tpl or return _refuse( $json, "Cannot read $full_tpl: $!" );
    my $tpl_content = do { local $/; <$tfh> };
    close $tfh;

    my $today = AAPP::Pickup::today_utc();
    my $title = $target_item->{title};

    # Render template
    $tpl_content =~ s/P-XX/P-$num/g;
    $tpl_content =~ s/\[Feature or Refactor Name\]/$title/g;
    $tpl_content =~ s/\[YYYY-MM-DD\]/$today/g;

    my $context_addition = $target_item->{description};
    my @paths_to_commit = ( $plan_rel, 'pickup.md' );

    # Copy detail file if present
    if ( $target_item->{file} ne '' ) {
        my $source_detail = "$pickup_dir/$target_item->{file}";
        if ( -f $source_detail ) {
            my $ext = $target_item->{file} =~ /(\.[^.]+)$/ ? $1 : '.md';
            my $detail_dest_rel = "pickup/P${num}-${slug}-rfc$ext";
            my $detail_dest = "$plans/$detail_dest_rel";
            File::Copy::copy( $source_detail, $detail_dest );
            push @paths_to_commit, $detail_dest_rel;
            $context_addition .= "\n\nDetail RFC file copied to:\n- `.plans/$detail_dest_rel`";
        }
    }

    $tpl_content =~ s/(\*Provide a concise summary of WHAT is being built[^\n]*)/$context_addition/;

    File::Path::make_path("$plans/current") unless -d "$plans/current";
    if ( open my $ofh, '>:encoding(UTF-8)', $target_plan_file ) {
        print $ofh $tpl_content;
        close $ofh;
    } else {
        return _refuse( $json, "Cannot write $target_plan_file: $!" );
    }

    # Remove line from pickup.md
    my ( $items, $raw_lines ) = AAPP::Pickup::read_pickup( $pickup_file, $pickup_dir );
    my $target_raw = $target_item->{raw_line};
    my @remaining = grep { $_ ne $target_raw } @$raw_lines;

    if ( open my $pfh, '>:encoding(UTF-8)', $pickup_file ) {
        for my $l (@remaining) {
            print $pfh "$l\n";
        }
        close $pfh;
    } else {
        return _refuse( $json, "Could not write $pickup_file: $!" );
    }

    # Update state_matrix.md
    my $matrix_file = "$plans/state_matrix.md";
    if ( -f $matrix_file ) {
        # Insert under Incubator
        open my $mfh, '<:encoding(UTF-8)', $matrix_file;
        my @m_lines = <$mfh>;
        close $mfh;

        my $new_matrix_entry = "- 🟣 **P-$num**: [`P${num}-${slug}.md`]($plan_rel) — $title\n";
        my @updated_m;
        my $inserted = 0;
        for my $ml (@m_lines) {
            push @updated_m, $ml;
            if ( !$inserted && $ml =~ /^## 🟣/ ) {
                push @updated_m, "\n", $new_matrix_entry;
                $inserted = 1;
            }
        }
        if ( open my $wmfh, '>:encoding(UTF-8)', $matrix_file ) {
            print $wmfh @updated_m;
            close $wmfh;
            push @paths_to_commit, 'state_matrix.md';
        }
    }

    my $subj = "plan(draft): scaffold P-$num $slug from pickup";
    if ( length($subj) > 72 ) {
        $subj = substr( $subj, 0, 69 ) . '...';
    }

    my $c_rc = AAPP::CommitEngine::plans_commit( $subj, @paths_to_commit );
    if ( $c_rc != RETURN_OK ) {
        return RETURN_FAIL;
    }

    my $commit_sha = AAPP::Pickup::last_commit_sha($plans) // '';

    if ($json) {
        my $doc = AAPP::JSON::json_obj(
            command => AAPP::JSON::json_str('pickup'),
            action  => AAPP::JSON::json_str('draft'),
            target  => AAPP::JSON::json_str('plan'),
            plan_id => AAPP::JSON::json_str("P-$num"),
            slug    => AAPP::JSON::json_str($slug),
            file    => AAPP::JSON::json_str($plan_rel),
            commit  => AAPP::JSON::json_str($commit_sha),
            title   => AAPP::JSON::json_str($title),
        );
        print STDOUT "$doc\n";
    } else {
        AAPP::Logger::print_msg( 'NOTICE', "Promoted pickup idea '$title' to plan P-$num ($plan_rel)" );
    }

    AAPP::HookDispatcher::dispatch_hook(
        'post-pickup',
        '{"command": "pickup", "event": "draft", "target": "plan", "plan_id": ' . AAPP::JSON::json_str("P-$num")
          . ', "slug": ' . AAPP::JSON::json_str($slug) . ', "commit": ' . AAPP::JSON::json_str($commit_sha) . '}'
    );

    return RETURN_OK;
}

sub _refuse
{
    my ( $json, $msg ) = @_;
    if ($json) {
        my $doc = AAPP::JSON::json_obj(
            command => AAPP::JSON::json_str('pickup'),
            action  => AAPP::JSON::json_str('draft'),
            status  => AAPP::JSON::json_str('refused'),
            error   => AAPP::JSON::json_str($msg),
        );
        print STDOUT "$doc\n";
    } else {
        AAPP::Logger::print_msg( 'ERROR', $msg );
    }
    return RETURN_FAIL;
}

1;
