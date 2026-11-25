package AAPP::Runner::Pickup::Draft;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Copy ();
use File::Path ();

use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL ISSUE_SYMPTOM_MAX ISSUE_SEVERITIES);
use AAPP::HookDispatcher ();
use AAPP::Issue ();
use AAPP::JSON ();
use AAPP::Paths ();
use AAPP::Pickup ();
use AAPP::Runner ();
use AAPP::Runner::Pickup ();
use AAPP::State ();
use AAPP::Util ();

# The two forms: 'draft <key> [ plan <slug> ]' and 'draft <key> issue <sev> <type>'.
our %SPEC = (
    verb     => 'pickup draft',
    targets  => [ { name => 'key', count => 'one' } ],
    keywords => { plan => 'optional' },
    texts    => 0,
);
our %SPEC_ISSUE = (
    verb    => 'pickup draft',
    targets => [
        { name => 'key',  count => 'one' },
        { name => 'kind', count => 'one', check => sub { return $_[0] eq 'issue' ? 1 : 0; } },
        { name => 'sev',  count => 'one' },
        { name => 'type', count => 'one' },
    ],
    texts => 0,
);

# Usage     : AAPP::Runner::Pickup::Draft->run($key, [plan => $slug | issue => $sev, $type])
# Purpose   : Promotion bridge: scaffolds a new plan or logs a new issue from the idea, copies its detail
#             file to a plan, and removes the pickup line, in one commit.
# Returns   : The result: the commit, the idea, and the plan or issue made; a refusal on error.
sub run
{
    my ( $class, @args ) = @_;
    my $issue = @args > 1 && $args[1] eq 'issue';
    my ( $rc, $parsed ) = AAPP::Util::args_read( $issue ? \%SPEC_ISSUE : \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    my ( $key, undef, $sev, $type ) = @{ $parsed->{targets} };
    if ($issue) {
        my ( $f_rc, $why ) = issue_fields( $sev, $type );
        if ( $f_rc != RETURN_OK ) {
            return AAPP::Runner::refusal($why);
        }
    }
    my $paths;
    ( $rc, $paths ) = AAPP::Runner::Pickup::paths();
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($paths);
    }

    my ( $r_rc, $item, $err ) = AAPP::Pickup::resolve_key( $key, $paths->{file}, $paths->{dir} );
    if ( $r_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($err);
    }

    if ( AAPP::Runner::Pickup::gate( 'draft', @args ) != RETURN_OK ) {
        return AAPP::Runner::refusal("The pre-pickup hook refused 'pickup draft'.");
    }

    if ($issue) {
        return to_issue( $item, $paths, $sev, $type );
    }
    return to_plan( $item, $paths, $parsed->{keywords}{plan} );
}

# Usage     : my ($rc, $why) = issue_fields($sev, $type)
# Purpose   : A severity of ISSUE_SEVERITIES and a type of the project's aapp.issueTypes, each exactly as
#             its list writes it.
# Returns   : (RETURN_OK, ''), or (RETURN_FAIL, $message) naming the list.
sub issue_fields
{
    my ( $sev, $type ) = @_;
    my ( $rc, $why ) = AAPP::Util::allow_list( $sev, [ISSUE_SEVERITIES] );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, "Severity $why; see 'aapp help pickup'" );
    }
    my $types;
    ( $rc, $types ) = AAPP::Config::issue_types();
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $types );
    }
    ( $rc, $why ) = AAPP::Util::allow_list( $type, $types );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, "Type $why (aapp.issueTypes); see 'aapp help pickup'" );
    }
    return ( RETURN_OK, '' );
}

# Usage     : my $result = to_issue($item, $paths, $sev, $type)
# Purpose   : Logs the idea as a new issue (its description the symptom, its file the location) and
#             removes its line, in one commit.
# Returns   : The result, or a refusal.
sub to_issue
{
    my ( $item, $paths, $sev, $type ) = @_;
    my $symptom = $item->{description};
    if ( length($symptom) > ISSUE_SYMPTOM_MAX ) {
        $symptom = substr( $symptom, 0, ISSUE_SYMPTOM_MAX - 3 ) . '...';
    }
    my $loc = $item->{file} ne '' ? $item->{file} : '—';
    if ( AAPP::Issue::issue_lock() != RETURN_OK ) {
        return AAPP::Runner::refusal('The issue ledger is locked by another process.');
    }
    my ( $l_rc, $n ) = AAPP::Issue::issue_log_row( $sev, $type, $symptom, $loc, '', '', "Promoted from pickup idea: $item->{title}" );
    if ( $l_rc != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return AAPP::Runner::refusal("The issue could not be logged from '$item->{title}'.");
    }
    my ( $w_rc, $why ) = AAPP::Runner::Pickup::remove_line( $item, $paths );
    if ( $w_rc != RETURN_OK ) {
        AAPP::Issue::issue_unlock();
        return AAPP::Runner::refusal($why);
    }
    my ( $rc, $sha ) = AAPP::Runner::Pickup::commit( 'draft', "#$n $item->{title}", 'pickup.md', AAPP::State::ledger_commit_paths(qw(issues roadmap)) );
    AAPP::Issue::issue_unlock();
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($sha);
    }
    AAPP::HookDispatcher::dispatch_hook( 'post-pickup',
        '{"command": "pickup", "event": "draft", "target": "issue", "issue_id": ' . AAPP::JSON::json_str("#$n") . ', "commit": ' . AAPP::JSON::json_str($sha) . '}' );
    my $data = AAPP::Runner::Pickup::fields( commit => $sha, idea => AAPP::Runner::Pickup::idea_data($item), plan => undef, issue => "#$n" );
    return AAPP::Runner::Pickup::result( "Promoted pickup idea '$item->{title}' to issue #$n", $data );
}

# Usage     : my $result = to_plan($item, $paths, $slug)
# Purpose   : Scaffolds a plan from the idea (the slug from its title when none is given), copies its
#             detail file beside the plan, and removes its line, in one commit.
# Returns   : The result, or a refusal.
sub to_plan
{
    my ( $item, $paths, $slug ) = @_;
    my $plans = $paths->{plans};
    if ( !defined $slug || $slug eq '' ) {
        $slug = lc( $item->{title} ) =~ s/[^a-z0-9]+/-/gr =~ s/^-+|-+$//gr;
        if ( length($slug) > 60 ) {
            $slug = substr( $slug, 0, 60 );
            $slug =~ s/-[^-]*$// if $slug =~ /-/;
        }
    }
    if ( $slug eq '' ) {
        return AAPP::Runner::refusal("Could not derive a valid slug from title '$item->{title}'. Provide 'plan <slug>'.");
    }

    my ( $a_rc, $plan_id ) = AAPP::State::allocate_plan_id();
    if ( $a_rc != RETURN_OK ) {
        return AAPP::Runner::refusal('Failed to allocate a Plan ID.');
    }
    my $num      = $plan_id =~ s/^P-//r;
    my $plan_rel = "current/P${num}-${slug}.md";

    my $tpl = AAPP::Paths::template_path('documents/plan-template.md');
    if ( !defined $tpl ) {
        return AAPP::Runner::refusal('Template templates/documents/plan-template.md not found.');
    }
    my $tfh;
    if ( !open( $tfh, '<:encoding(UTF-8)', $tpl ) ) {
        return AAPP::Runner::refusal("Cannot read $tpl: $!");
    }
    my $text = do { local $/; <$tfh> };
    close($tfh);

    my $today = AAPP::Pickup::today_utc();
    $text =~ s/P-XX/P-$num/g;
    $text =~ s/\[Feature or Refactor Name\]/$item->{title}/g;
    $text =~ s/\[YYYY-MM-DD\]/$today/g;

    my $context      = $item->{description};
    my @commit_paths = ( $plan_rel, 'pickup.md' );
    if ( $item->{file} ne '' && -f "$paths->{dir}/$item->{file}" ) {
        my $ext      = $item->{file} =~ /(\.[^.]+)$/ ? $1 : '.md';
        my $dest_rel = "pickup/P${num}-${slug}-rfc$ext";
        File::Copy::copy( "$paths->{dir}/$item->{file}", "$plans/$dest_rel" );
        push @commit_paths, $dest_rel;
        $context .= "\n\nDetail RFC file copied to:\n- `.plans/$dest_rel`";
    }
    $text =~ s/(\*Provide a concise summary of WHAT is being built[^\n]*)/$context/;

    File::Path::make_path("$plans/current") unless -d "$plans/current";
    my $ofh;
    if ( !open( $ofh, '>:encoding(UTF-8)', "$plans/$plan_rel" ) ) {
        return AAPP::Runner::refusal("Cannot write $plans/$plan_rel: $!");
    }
    print {$ofh} $text;
    close($ofh);

    my ( $w_rc, $why ) = AAPP::Runner::Pickup::remove_line( $item, $paths );
    if ( $w_rc != RETURN_OK ) {
        return AAPP::Runner::refusal($why);
    }
    my ( $rc, $sha ) = AAPP::Runner::Pickup::commit( 'draft', "P-$num $slug", @commit_paths );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($sha);
    }
    AAPP::HookDispatcher::dispatch_hook( 'post-pickup',
        '{"command": "pickup", "event": "draft", "target": "plan", "plan_id": ' . AAPP::JSON::json_str("P-$num")
          . ', "slug": ' . AAPP::JSON::json_str($slug) . ', "commit": ' . AAPP::JSON::json_str($sha) . '}' );
    my $plan = AAPP::Runner::Pickup::fields( id => "P-$num", slug => $slug, file => ".plans/$plan_rel" );
    my $data = AAPP::Runner::Pickup::fields( commit => $sha, idea => AAPP::Runner::Pickup::idea_data($item), plan => $plan, issue => undef );
    return AAPP::Runner::Pickup::result( "Promoted pickup idea '$item->{title}' to plan P-$num ($plan_rel)", $data );
}

1;
