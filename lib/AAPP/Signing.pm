package AAPP::Signing;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_FAIL DEFAULT_REQUIRE_GPG_SIGNING);
use AAPP::Git::Config ();
use AAPP::Git::History ();
use AAPP::Git::Refs ();

# The setting that requires every commit to be signed.
our $KEY = 'aapp.requireGpgSigning';

# The git setting that decides whether a commit is signed.
our $GIT_KEY = 'commit.gpgsign';

# Local branches the unsigned scan leaves out: the .offline worktree's orphan branch, never pushed,
# which the kit commits unsigned on purpose (AAPP::Issue::offline_commit).
our @UNSCANNED_BRANCHES = qw(offline);

# The local branch refs the scan lists: a '*' stands for one path part.
our @BRANCH_PATTERNS = ( 'refs/heads/*', 'refs/heads/*/*', 'refs/heads/*/*/*' );

# Git's words for a true boolean.
our @GIT_TRUE = qw(true yes on 1);

# Usage     : my ($rc, $on) = AAPP::Signing::required()
# Purpose   : The effective aapp.requireGpgSigning (a higher level wins); the repository's own true adds
#             the requirement but cannot remove one set above it.
# Returns   : (RETURN_OK, 1 or 0), or (RETURN_FAIL, $message) for a value that is not a boolean.
sub required
{
    my ( $rc, $on ) = AAPP::Config::get_bool( $KEY, DEFAULT_REQUIRE_GPG_SIGNING );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, $on );
    }
    my $repo = AAPP::Config::git_get($KEY);
    return ( RETURN_OK, ( $on || ( defined $repo && _true($repo) ) ) ? 1 : 0 );
}

# Usage     : my ($rc, $will) = AAPP::Signing::will_sign($dir)
# Purpose   : Whether a commit made in $dir would be signed: git's effective commit.gpgsign is true. The
#             key is git's concern: with commit.gpgsign true, git aborts a commit no key can sign.
# Returns   : (RETURN_OK, { sign => 1 or 0, value, scope, file }), or (RETURN_FAIL, $message).
sub will_sign
{
    my ($dir) = @_;
    my ( $rc, $o ) = AAPP::Git::Config::config_origin( $GIT_KEY, { dir => $dir } );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, "Cannot read $GIT_KEY: " . AAPP::Git::last_error() );
    }
    # A key written without a value ('[commit] gpgsign') is true, as git reads it.
    my $sign = $o->{scope} ne '' && ( $o->{value} eq '' || _true( $o->{value} ) ) ? 1 : 0;
    return ( RETURN_OK, { sign => $sign, %{$o} } );
}

# Usage     : my ($rc, $signed) = AAPP::Signing::is_signed(\@shas, $dir)
# Purpose   : Which commits carry a signature (a gpgsig or gpgsig-sha256 header), read in one
#             git cat-file --batch. Presence only: key trust is the deployment's concern.
# Returns   : ($rc, hash ref: sha => 1 or 0); a sha git cannot find is left out.
sub is_signed
{
    my ( $shas, $dir ) = @_;
    my ( $rc, $objects ) = AAPP::Git::History::show_many( $shas, { dir => $dir } );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, {} );
    }
    my %signed;
    foreach my $sha ( keys %{$objects} ) {
        my ($head) = split( /\n\n/, $objects->{$sha}, 2 );
        $signed{$sha} = ( $head // '' ) =~ /^gpgsig(?:-sha256)? /m ? 1 : 0;
    }
    return ( RETURN_OK, \%signed );
}

# Usage     : my ($rc, $branches) = AAPP::Signing::unsigned_local($dir)
# Purpose   : The unsigned commits of each local branch that no remote-tracking ref holds, the offline
#             branch left out.
# Returns   : ($rc, array ref of { branch, count, oldest }, by branch name); RETURN_FAIL and [] when
#             git cannot list them.
sub unsigned_local
{
    my ($dir) = @_;
    my ( $rc, $found ) = AAPP::Git::Refs::refs_present( \@BRANCH_PATTERNS, { dir => $dir } );
    if ( $rc != RETURN_OK ) {
        return ( RETURN_FAIL, [] );
    }
    my %skip = map { $_ => 1 } @UNSCANNED_BRANCHES;
    my @branches = sort grep { !$skip{$_} } map { s{\Arefs/heads/}{}r } map { @{$_} } @{$found}{@BRANCH_PATTERNS};
    my ( %local, %seen );
    foreach my $branch (@branches) {
        my ( $l_rc, $shas ) = AAPP::Git::History::local_only( $branch, { dir => $dir } );
        return ( RETURN_FAIL, [] ) if $l_rc != RETURN_OK;
        $local{$branch} = $shas;
    }
    my @all = grep { !$seen{$_}++ } map { @{$_} } values %local;
    my ( $s_rc, $signed ) = is_signed( \@all, $dir );
    if ( $s_rc != RETURN_OK ) {
        return ( RETURN_FAIL, [] );
    }
    my @report;
    foreach my $branch (@branches) {
        my @unsigned = grep { !$signed->{$_} } @{ $local{$branch} };
        next if !@unsigned;
        push @report, { branch => $branch, count => scalar(@unsigned), oldest => $unsigned[-1] };
    }
    return ( RETURN_OK, \@report );
}

# Usage     : my $text = AAPP::Signing::setting_text($will)
# Purpose   : Where the setting that stops signing comes from, as will_sign found it.
# Returns   : 'commit.gpgsign=false in local /…/.git/config', or 'commit.gpgsign is not set'.
sub setting_text
{
    my ($will) = @_;
    if ( $will->{scope} eq '' ) {
        return "$GIT_KEY is not set";
    }
    return "$GIT_KEY=$will->{value} in $will->{scope}" . ( $will->{file} ne '' ? " $will->{file}" : '' );
}

# Usage     : my $text = AAPP::Signing::fix_text($will)
# Purpose   : The command that turns signing back on, for the level that turned it off.
# Returns   : The command.
sub fix_text
{
    my ($will) = @_;
    return "drop the -c $GIT_KEY=$will->{value} given to git" if $will->{scope} eq 'command';
    return "git config --$will->{scope} --unset $GIT_KEY" if $will->{scope} eq 'local' || $will->{scope} eq 'worktree';
    return "git config --global $GIT_KEY true";
}

# Usage     : my $text = AAPP::Signing::refusal_text($will)
# Purpose   : Why a commit is refused while signing is required, with the fix.
# Returns   : The message.
sub refusal_text
{
    my ($will) = @_;
    return "This commit would not be signed, and $KEY requires it: " . setting_text($will) . '. Fix: ' . fix_text($will) . '.';
}

# Usage     : my $text = AAPP::Signing::unsigned_text($sha)
# Purpose   : The report of an unsigned commit made while signing is required, with the fix.
# Returns   : The message.
sub unsigned_text
{
    my ($sha) = @_;
    return "Commit " . substr( $sha, 0, 12 ) . " is not signed, and $KEY requires it. Sign it: git commit --amend -S --no-edit";
}

# Usage     : if ( _true($value) ) { ... }
# Purpose   : Whether a setting's text is one of git's true words.
# Returns   : 1 or 0.
sub _true
{
    my ($value) = @_;
    my $word = lc( $value // '' );
    return ( grep { $_ eq $word } @GIT_TRUE ) ? 1 : 0;
}

1;
