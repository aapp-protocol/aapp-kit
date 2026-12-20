package AAPP::T::Verb::Companion;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc::Plan ();
use AAPP::Tests     ();

# Each test_<name> sub is described by its line in lib/docs/verbs/companion.md. Run alone: perl -Ilib t/verb/companion.t

sub fixture
{
    my ($self) = @_;
    $self->init_project();
    $self->hookless();
    return 1;
}

sub make_plain_repo
{
    my ( $self, $dir ) = @_;
    File::Path::make_path($dir);
    $self->in_dir(
        $dir,
        sub {
            $self->init_repo();
            $self->commit_in( '.', 'readme.md', "plain\n", 'init plain' );
        }
    );
    return $dir;
}

sub test_companion_add_checkout_validates_repo
{
    my ($self) = @_;
    my $comp     = make_plain_repo( $self, "$self->{scratch}/comp_co.$$" );
    my $bad_name = $self->verb_call( 'companion', 'add', 'INVALID NAME!', $comp );
    $self->true_or_die( $bad_name->{exit} != 0, 'invalid companion name refused' );

    my $bad = $self->verb_call( 'companion', 'add', 'missing', "$self->{scratch}/nope.$$" );
    $self->true_or_die( $bad->{exit} != 0, 'missing directory refused' );

    my $ok = $self->verb_call( 'companion', 'add', 'comp_co', $comp );
    $self->eq_or_die( $ok->{exit}, 0, 'companion add checkout succeeds: ' . $ok->{err} );
    AAPP::Git::forget();
    my ( undef, $cfg_path ) = AAPP::Git::Config::config_get('aapp.companion.comp_co.path');
    my ( undef, $cfg_mode ) = AAPP::Git::Config::config_get('aapp.companion.comp_co.mode');
    $self->eq_or_die( $cfg_path, $comp,      'aapp.companion.comp_co.path set' );
    $self->eq_or_die( $cfg_mode, 'checkout', 'aapp.companion.comp_co.mode is checkout' );
    my ( undef, $allow ) = AAPP::Git::Config::config_all('aapp.allowPath');
    $self->true_or_die( ( grep { index( $_, $comp ) >= 0 } @$allow ), 'added to aapp.allowPath' );

    my $dup = $self->verb_call( 'companion', 'add', 'comp_co', $comp );
    $self->true_or_die( $dup->{exit} != 0, 'duplicate companion add refused' );
    return 1;
}

sub test_companion_add_worktree_non_aapp
{
    my ($self) = @_;
    my $comp = make_plain_repo( $self, "$self->{scratch}/comp_wt_src.$$" );
    my $r    = $self->verb_call( 'companion', 'add', 'comp_wt', $comp, 'worktree' );
    $self->eq_or_die( $r->{exit}, 0, 'companion add worktree succeeds: ' . $r->{err} );
    $self->true_or_die( -d '.workspace/companion/comp_wt' && -f '.workspace/companion/comp_wt/.git', 'worktree created under .workspace/companion/ with .git' );
    AAPP::Git::forget();
    my ( undef, $cfg_path ) = AAPP::Git::Config::config_get('aapp.companion.comp_wt.path');
    my ( undef, $cfg_mode ) = AAPP::Git::Config::config_get('aapp.companion.comp_wt.mode');
    $self->match_or_die( $cfg_path, qr{\.workspace/companion/comp_wt$}, 'aapp.companion.comp_wt.path set' );
    $self->eq_or_die( $cfg_mode, 'worktree', 'aapp.companion.comp_wt.mode is worktree' );
    my ( undef, $allow ) = AAPP::Git::Config::config_all('aapp.allowPath');
    $self->true_or_die( ( grep { $_ =~ m{\.workspace/companion/comp_wt$} } @$allow ), 'worktree added to aapp.allowPath' );
    return 1;
}

sub test_companion_add_worktree_refuses_aapp_repo
{
    my ($self) = @_;
    my $comp = "$self->{scratch}/comp_aapp_wt.$$";
    File::Path::make_path($comp);
    $self->in_dir(
        $comp,
        sub {
            $self->init_project();
            $self->hookless();
        }
    );
    my $r = $self->verb_call( 'companion', 'add', 'comp_aapp', $comp, 'worktree' );
    $self->true_or_die( $r->{exit} != 0, 'worktree mode refuses AAPP repo' );
    $self->match_or_die( $r->{out} . $r->{err}, qr/checkout|AAPP/i, 'helpful guidance printed' );
    return 1;
}

sub test_companion_status_offline_metrics
{
    my ($self) = @_;
    my $bare = "$self->{scratch}/comp_bare.$$";
    $self->git_or_die( 'init bare', AAPP::Git::init_repo( $bare, { bare => 1 } ) );
    my $comp = make_plain_repo( $self, "$self->{scratch}/comp_st.$$" );
    $self->ok_cmd( 'git', '-C', $comp, 'remote', 'add', 'origin', $bare );
    $self->ok_cmd( 'git', '-C', $comp, 'push', '-u', 'origin', 'HEAD' );
    $self->commit_in( $comp, 'extra.txt', "ahead\n", 'ahead commit' );
    AAPP::Tests::write_text( "$comp/dirty.txt", "untracked\n" );

    $self->verb_call( 'companion', 'add', 'comp_st', $comp );
    my $st = $self->verb_call( 'companion', 'status' );
    $self->eq_or_die( $st->{exit}, 0, 'companion status succeeds: ' . $st->{err} );
    $self->match_or_die( $st->{out}, qr/comp_st/, 'status lists companion' );
    $self->match_or_die( $st->{out}, qr/ahead:\s*1|1\s+ahead/i, 'reports ahead: 1' );
    $self->match_or_die( $st->{out}, qr/dirty:\s*1|1\s+dirty/i, 'reports dirty: 1' );
    return 1;
}

sub test_companion_push_bounded
{
    my ($self) = @_;
    my $bare = "$self->{scratch}/comp_push_bare.$$";
    $self->git_or_die( 'init bare', AAPP::Git::init_repo( $bare, { bare => 1 } ) );
    my $comp = make_plain_repo( $self, "$self->{scratch}/comp_push.$$" );
    $self->verb_call( 'companion', 'add', 'comp_push', $comp );

    my $no_up = $self->verb_call( 'companion', 'push', 'comp_push' );
    $self->true_or_die( $no_up->{exit} != 0, 'refuses unconfigured upstream' );

    $self->ok_cmd( 'git', '-C', $comp, 'remote', 'add', 'origin', $bare );
    $self->ok_cmd( 'git', '-C', $comp, 'push', '-u', 'origin', 'HEAD' );
    $self->commit_in( $comp, 'p1.txt', "p1\n", 'pushable' );

    AAPP::Tests::write_text( "$comp/dirty.txt", "dirty\n" );
    my $dirty = $self->verb_call( 'companion', 'push', 'comp_push' );
    $self->true_or_die( $dirty->{exit} != 0, 'refuses dirty companion' );
    unlink("$comp/dirty.txt");

    my $ok = $self->verb_call( 'companion', 'push', 'comp_push' );
    $self->eq_or_die( $ok->{exit}, 0, 'clean companion push succeeds: ' . $ok->{err} );
    my ( undef, $ahead_after ) = AAPP::Git::run_git( { dir => $comp }, 'rev-list', '--count', '@{u}..HEAD' );
    $self->eq_or_die( $ahead_after =~ s/\s+$//r, '0', '0 commits ahead of upstream after push' );
    return 1;
}

sub test_companion_remove_checkout_unlinks_only
{
    my ($self) = @_;
    my $comp = make_plain_repo( $self, "$self->{scratch}/comp_rm_co.$$" );
    $self->verb_call( 'companion', 'add', 'comp_rm', $comp );
    my $r = $self->verb_call( 'companion', 'remove', 'comp_rm' );
    $self->eq_or_die( $r->{exit}, 0, 'remove checkout succeeds: ' . $r->{err} );
    $self->true_or_die( -d $comp, 'checkout directory preserved' );
    AAPP::Git::forget();
    my ( undef, $cfg_after ) = AAPP::Git::Config::config_get('aapp.companion.comp_rm.path');
    $self->eq_or_die( $cfg_after // '', '', 'aapp.companion.comp_rm.path unset' );
    my ( undef, $allow_after ) = AAPP::Git::Config::config_all('aapp.allowPath');
    $self->true_or_die( !( grep { index( $_, $comp ) >= 0 } @$allow_after ), 'removed from aapp.allowPath' );
    return 1;
}

sub test_companion_remove_worktree_guards_unpushed
{
    my ($self) = @_;
    my $comp = make_plain_repo( $self, "$self->{scratch}/comp_rm_wt.$$" );
    $self->verb_call( 'companion', 'add', 'comp_wt_rm', $comp, 'worktree' );
    $self->commit_in( '.workspace/companion/comp_wt_rm', 'local.txt', "unpushed\n", 'unpushed commit' );

    my $refused = $self->verb_call( 'companion', 'remove', 'comp_wt_rm' );
    $self->true_or_die( $refused->{exit} != 0, 'refuses unpushed commits without force' );
    $self->true_or_die( -d '.workspace/companion/comp_wt_rm', 'worktree kept on refusal' );

    my $forced = $self->verb_call( 'companion', 'remove', 'comp_wt_rm', 'force' );
    $self->eq_or_die( $forced->{exit}, 0, 'forced remove succeeds: ' . $forced->{err} );
    $self->true_or_die( !-d '.workspace/companion/comp_wt_rm', 'worktree removed with force' );
    AAPP::Git::forget();
    my ( undef, $cfg_after ) = AAPP::Git::Config::config_get('aapp.companion.comp_wt_rm.path');
    $self->eq_or_die( $cfg_after // '', '', 'aapp.companion.comp_wt_rm.path unset' );
    return 1;
}

sub test_companion_guard_delegation_aapp
{
    my ($self) = @_;
    my $comp = "$self->{scratch}/comp_guard.$$";
    File::Path::make_path($comp);
    $self->in_dir(
        $comp,
        sub {
            $self->init_project();
            $self->hookless();
            AAPP::Tests::plan_write(
                '.plans/current/P1-comp.md',
                AAPP::Tests::plan_fixture(
                    'Plan P-1: Comp',
                    [ 'Plan ID' => 'P-1', Status => '⚡ In Development' ],
                    [ 'Blast Radius', $AAPP::Doc::Targets::TARGETS_HEADING, AAPP::Doc::Targets::target_render( { path => 'src/allowed.py', why => 'allowed' } ) ]
                )
            );
            $self->git_or_die( 'stage plan',  AAPP::Git::Index::stage( ['current/P1-comp.md'], { dir => '.plans' } ) );
            $self->git_or_die( 'commit plan', AAPP::Git::Index::commit( 'plan(start): P-1', { dir => '.plans', hooks => 0 } ) );
            my ( undef, $cgd ) = AAPP::Git::git_dir();
            AAPP::Tests::write_text( "$cgd/aapp_active_plan", "P-1\n" );
        }
    );
    $self->verb_call( 'companion', 'add', 'comp_guard', $comp );

    my $ok  = $self->perl_call( { stdin => "$comp/src/allowed.py\n" },    'AAPP::Hooks::WriteGuard', 'run', 'AAPP::Hooks::WriteGuard' );
    my $bad = $self->perl_call( { stdin => "$comp/src/disallowed.py\n" }, 'AAPP::Hooks::WriteGuard', 'run', 'AAPP::Hooks::WriteGuard' );
    $self->eq_or_die( $ok->{exit}, 0, "allowed companion target permitted: $ok->{out} $ok->{err}" );
    $self->true_or_die( $bad->{exit} != 0, "disallowed companion target refused: out=$bad->{out} err=$bad->{err}" );
    return 1;
}

sub test_add_path_or_url
{
    my ($self) = @_;
    my $comp = make_plain_repo( $self, "$self->{scratch}/comp_po.$$" );
    my $r    = $self->verb_call( 'companion', 'add', 'comp_po', $comp, 'json' );
    $self->eq_or_die( $r->{exit}, 0, 'a path is added: ' . $r->{err} );
    $self->true_or_die( AAPP::Tests::json_holds( $r->{out}, '"mode": "checkout"' ) && AAPP::Tests::json_holds( $r->{out}, "\"path\": \"$comp\"" ), 'its result names the mode and path', $r->{out} );
    $r = $self->verb_call( 'companion', 'add', 'comp_pw', $comp, 'worktree' );
    $self->eq_or_die( $r->{exit}, 0, 'a path with worktree is added: ' . $r->{err} );
    $self->true_or_die( -d '.workspace/companion/comp_pw', 'as a worktree' );
    my $bare = "$self->{scratch}/comp_url.$$.git";
    $self->ok_cmd( 'git', 'clone', '-q', '--bare', $comp, $bare );
    $self->ok_cmd( 'git', 'config', '--global', "url.$bare.insteadOf", 'https://example.invalid/comp.git' );
    $r = $self->verb_call( 'companion', 'add', 'comp_url', 'https://example.invalid/comp.git' );
    $self->eq_or_die( $r->{exit}, 0, 'a URL is added: ' . $r->{err} );
    $self->true_or_die( -f '.workspace/companion/comp_url/readme.md', 'as a clone' );
    $r = $self->verb_call( 'companion', 'add', 'comp_three', $comp, 'extra' );
    $self->true_or_die( $r->{exit} == 1 && "$r->{out}$r->{err}" =~ /extra/, 'a third value is refused, named', "$r->{out}$r->{err}" );
    return 1;
}

sub test_companion_list_and_bare_advisory
{
    my ($self) = @_;
    my $comp = make_plain_repo( $self, "$self->{scratch}/comp_ls.$$" );
    $self->verb_call( 'companion', 'add', 'comp_ls', $comp );
    my $r = $self->verb_call( 'companion', 'list' );
    $self->eq_or_die( $r->{exit}, 0, 'companion list exits 0: ' . $r->{err} );
    $self->match_or_die( $r->{out}, qr/comp_ls\s+\[checkout\s*\]/, 'it lists the added companion' );
    my $bare = $self->verb_call('companion');
    $self->eq_or_die( $bare->{exit}, 0, 'a bare companion exits 0' );
    $self->match_or_die( $bare->{out}, qr/aapp companion <word>: .*\blist\b.*; see 'aapp help companion'/, 'it answers the advisory' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;
