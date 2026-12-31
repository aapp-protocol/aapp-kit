package AAPP::Settings;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(:defaults RETURN_OK RETURN_FAIL LOG_KEY VERBOSITY_KEY CONFIG_PREFIX);

# Where a setting may stand. 'guarded': on a system install the system main.conf alone; on a home install
# as 'either'. 'either': a main.conf or git config. 'project': git config alone.
our @PLACES = qw(guarded either project);

# What a value may be: 'boolean' (true, false), 'number' (whole, 'min' or more), 'words' (one of 'words'),
# 'text' (one line; a setting with fixed words of its own is checked by its reader).
our @TYPES = qw(boolean number words text);

# The words a boolean is written with. A reader takes git's other words too, but not every one.
our @BOOLEANS = qw(true false);

# Every setting: name, place, type, default (undef: none, or worked out by its reader), and what the type
# needs. 'several': the key takes more than one value. 'worktree': git holds it per worktree. A name in
# angle brackets stands for any subsection or last part.
our @TABLE = (
    [ 'aapp.governance',                'guarded', 'words',   DEFAULT_GOVERNANCE_MODE,        words => [GOVERNANCE_MODES] ],
    [ 'aapp.governanceHandler',         'guarded', 'text',    undef ],
    [ 'aapp.governanceTimeout',         'guarded', 'number',  DEFAULT_GOVERNANCE_TIMEOUT,     min => 1 ],
    [ 'aapp.amendmentApprovalRequired', 'guarded', 'boolean', DEFAULT_AMENDMENT_APPROVAL ],
    [ 'aapp.issueAutoClose',            'guarded', 'boolean', DEFAULT_ISSUE_AUTO_CLOSE ? 'true' : 'false' ],
    [ 'aapp.integrate',                 'guarded', 'words',   DEFAULT_INTEGRATE,              words => [INTEGRATE_MODES] ],
    [ 'aapp.testCommand',               'guarded', 'text',    undef ],
    [ 'aapp.planSession',               'guarded', 'text',    undef ],
    [ 'aapp.protectStable',             'guarded', 'boolean', DEFAULT_PROTECT_STABLE ],
    [ 'aapp.protectedBranches',         'guarded', 'text',    DEFAULT_PROTECTED_BRANCHES ],
    [ 'aapp.devBranch',                 'guarded', 'text',    DEFAULT_DEV_BRANCHES ],
    [ 'aapp.requireGpgSigning',         'guarded', 'boolean', DEFAULT_REQUIRE_GPG_SIGNING ? 'true' : 'false' ],
    [ 'aapp.fixMaxFiles',               'guarded', 'number',  DEFAULT_FIX_MAX_FILES ],
    [ 'aapp.fixMaxLines',               'guarded', 'number',  DEFAULT_FIX_MAX_LINES ],
    [ 'aapp.maxEmergencyHotfixes',      'guarded', 'number',  DEFAULT_MAX_EMERGENCY_HOTFIXES ],
    [ 'aapp.allowPath',                 'guarded', 'text',    undef,                          several => 1 ],
    [ LOG_KEY,                          'guarded', 'text',    undef ],
    [ 'aapp.allowLocalHooks',           'guarded', 'boolean', DEFAULT_ALLOW_LOCAL_HOOKS ],

    [ 'aapp.aiAttribution',     'either', 'text',    DEFAULT_AI_ATTRIBUTION ],
    [ 'aapp.aiNotes',           'either', 'boolean', 'false' ],
    [ 'aapp.subjectMaxLen',     'either', 'number',  DEFAULT_SUBJECT_MAX_LEN, min => MIN_SUBJECT_MAX_LEN ],
    [ 'aapp.commitLineMaxLen',  'either', 'number',  DEFAULT_COMMIT_LINE_MAX_LEN ],
    [ 'aapp.bodyMaxLen',        'either', 'number',  DEFAULT_BODY_MAX_LEN ],
    [ 'aapp.quarantineIgnored', 'either', 'boolean', DEFAULT_QUARANTINE_IGNORED ],

    [ 'aapp.aiNotesGuard',               'project', 'text',    'warn' ],
    [ 'aapp.aiAlias',                    'project', 'text',    undef, several => 1 ],
    [ 'aapp.aiAgent',                    'project', 'text',    undef, worktree => 1 ],
    [ 'aapp.aiVendor',                   'project', 'text',    undef, worktree => 1 ],
    [ 'aapp.aiModel',                    'project', 'text',    undef, worktree => 1 ],
    [ 'aapp.aiCredits',                  'project', 'boolean', DEFAULT_AI_CREDITS ],
    [ 'aapp.notesRemote',                'project', 'text',    undef ],
    [ 'aapp.noteTTL',                    'project', 'number',  DEFAULT_NOTE_TTL ],
    [ 'aapp.commitMode',                 'project', 'text',    DEFAULT_COMMIT_MODE ],
    [ 'aapp.changelogMode',              'project', 'text',    DEFAULT_CHANGELOG_MODE ],
    [ 'aapp.changelogMaxLen',            'project', 'number',  DEFAULT_CHANGELOG_MAX_LEN, min => 1 ],
    [ 'aapp.maxBodyLines',               'project', 'number',  DEFAULT_MAX_BODY_LINES ],
    [ 'aapp.docs',                       'project', 'boolean', 'true' ],
    [ 'aapp.planId',                     'project', 'number',  undef ],
    [ 'aapp.planWorktrees',              'project', 'text',    DEFAULT_PLAN_WORKTREES ],
    [ 'aapp.planBranch',                 'project', 'text',    DEFAULT_PLAN_BRANCH ],
    [ 'aapp.planWorktreePath',           'project', 'text',    DEFAULT_PLAN_WORKTREE ],
    [ 'aapp.planState.<slug>',           'project', 'text',    undef ],
    [ 'aapp.pickupTitleMax',             'project', 'number',  DEFAULT_PICKUP_TITLE_MAX, min => MIN_PICKUP_TITLE_MAX ],
    [ 'aapp.issueId',                    'project', 'number',  undef ],
    [ 'aapp.issueTypes',                 'project', 'text',    DEFAULT_ISSUE_TYPES ],
    [ 'aapp.issueFixWait',               'project', 'number',  DEFAULT_ISSUE_FIX_WAIT ],
    [ 'aapp.fixCollision',               'project', 'text',    DEFAULT_FIX_COLLISION ],
    [ 'aapp.issueArchiveMax',            'project', 'number',  undef ],
    [ 'aapp.issueSyncWindow',            'project', 'number',  DEFAULT_ISSUE_SYNC_WINDOW ],
    [ 'aapp.issueCacheMax',              'project', 'number',  DEFAULT_ISSUE_CACHE_MAX ],
    [ 'aapp.integrateCleanup',           'project', 'boolean', DEFAULT_INTEGRATE_CLEANUP ],
    [ 'aapp.lockWait',                   'project', 'number',  DEFAULT_LOCK_WAIT ],
    [ 'aapp.autoRebase',                 'project', 'boolean', 'false' ],
    [ 'aapp.remote',                     'project', 'text',    DEFAULT_REMOTE ],
    [ 'aapp.syncWorktrees',              'project', 'text',    DEFAULT_SYNC_WORKTREES ],
    [ 'aapp.syncStrategy',               'project', 'text',    DEFAULT_SYNC_STRATEGY ],
    [ 'aapp.pullStrategy',               'project', 'text',    DEFAULT_PULL_STRATEGY ],
    [ 'aapp.pluginTimeout',              'project', 'number',  DEFAULT_HOOK_TIMEOUT, min => 1 ],
    [ 'aapp.offlineEnabled',             'project', 'boolean', 'true' ],
    [ 'aapp.offlineOnly',                'project', 'boolean', 'false' ],
    [ 'aapp.offlineIdOffset',            'project', 'number',  DEFAULT_OFFLINE_ID_OFFSET ],
    [ 'aapp.statusOutputWidth',          'project', 'number',  DEFAULT_OUTPUT_WIDTH, min => MIN_OUTPUT_WIDTH ],
    [ 'aapp.statusItemsMax',             'project', 'number',  DEFAULT_STATUS_ITEMS_MAX, min => 1 ],
    [ 'aapp.statusTextMax',              'project', 'number',  DEFAULT_STATUS_TEXT_MAX, min => 1 ],
    [ 'aapp.jsonLocalPath',              'project', 'boolean', 'true' ],
    [ 'aapp.tagPrefix',                  'project', 'text',    'v' ],
    [ 'aapp.initialVersion',             'project', 'text',    undef ],
    [ 'aapp.releaseBranch',              'project', 'text',    undef ],
    [ TEST_MODE_KEY,                     'project', 'text',    DEFAULT_TEST_MODE ],
    [ TEST_WORKERS_KEY,                  'project', 'number',  undef, min => TEST_MIN_WORKERS ],
    [ 'aapp.companion.<name>.path',      'project', 'text',    undef ],
    [ 'aapp.companion.<name>.mode',      'project', 'text',    undef ],
    [ 'aapp.companion.<name>.root',      'project', 'text',    undef ],
    [ 'aapp.companionParent.<name>.path', 'project', 'text',   undef ],
    [ VERBOSITY_KEY,                     'project', 'number',  DEFAULT_VERBOSITY ],
);

# The table by key, a name in angle brackets cut out; filled on the first look-up.
my %by_key;

# Usage     : my $setting = find('integrate')
# Purpose   : A setting by its key, with 'aapp.' or without it, in any case.
# Returns   : { name, place, type, default, words, min, several, worktree }, 'name' spelt as the table has
#             it, with the name given in place of one in angle brackets; undef for an unknown key.
sub find
{
    my ($key) = @_;
    return if !defined $key || $key eq '';
    $key = CONFIG_PREFIX . $key if lc( substr( $key, 0, length(CONFIG_PREFIX) ) ) ne CONFIG_PREFIX;
    if ( !%by_key ) {
        %by_key = map { _slot( $_->[0] ) => $_ } @TABLE;
    }
    my ( $slot, $part ) = ( lc($key), undef );
    if ( $key =~ /\A([^.]+\.companion(?:Parent)?)\.([^.\s]+)\.([^.]+)\z/i ) {
        ( $slot, $part ) = ( lc("$1..$3"), $2 );
    } elsif ( $key =~ /\A([^.]+\.planState)\.([^.\s]+)\z/i ) {
        ( $slot, $part ) = ( lc("$1."), $2 );
    }
    my $row = $by_key{$slot} // return;
    my ( $name, $place, $type, $default, %more ) = @{$row};
    $name =~ s/<[a-z]+>/$part/ if defined $part;
    return { name => $name, place => $place, type => $type, default => $default, %more };
}

# Usage     : my $slot = _slot('aapp.companion.<name>.path')
# Purpose   : The look-up form of a table name: lower case, a name in angle brackets cut out.
# Returns   : 'aapp.companion..path'.
sub _slot { my ($name) = @_; return lc( $name =~ s/<[a-z]+>//r ); }

# Usage     : my @names = names()
# Purpose   : The names of the table, in its order.
# Returns   : List of names; those for any subsection with it in angle brackets.
sub names { return map { $_->[0] } @TABLE; }

# Usage     : if ( is_guarded('aapp.integrate') ) { ... }
# Purpose   : Whether only the system main.conf sets a key on a system install.
# Returns   : 1 or 0.
sub is_guarded { my $setting = find( $_[0] ); return $setting && $setting->{place} eq 'guarded' ? 1 : 0; }

# Usage     : if ( in_main_conf('aapp.governance') ) { ... }
# Purpose   : Whether a system or user main.conf may set a key.
# Returns   : 1 or 0.
sub in_main_conf { my $setting = find( $_[0] ); return $setting && $setting->{place} ne 'project' ? 1 : 0; }

# Usage     : my ($rc, $setting) = check('integrate', 'squash')
# Purpose   : Whether a key is known and a value is one it takes; without a value the key alone.
# Returns   : (RETURN_OK, the setting as find() gives it), or (RETURN_FAIL, $message) naming the key.
sub check
{
    my ( $key, $value ) = @_;
    my $setting = find($key) // return ( RETURN_FAIL, "Unknown setting '" . ( $key // '' ) . "'" );
    return ( RETURN_OK, $setting ) if @_ < 2;
    my ( $name, $type ) = @{$setting}{qw(name type)};
    my $said = "$name is '" . ( $value // '' ) . "'; it must be ";
    if ( !defined $value || $value =~ /[[:cntrl:]]/ ) {
        return ( RETURN_FAIL, "$name takes one line of text" );
    }
    if ( $type eq 'boolean' && !grep { $_ eq $value } @BOOLEANS ) {
        return ( RETURN_FAIL, $said . join( ' or ', @BOOLEANS ) );
    }
    if ( $type eq 'number' && ( $value !~ /\A[0-9]+\z/ || $value < ( $setting->{min} // 0 ) ) ) {
        return ( RETURN_FAIL, $said . 'a whole number' . ( $setting->{min} ? " of at least $setting->{min}" : '' ) );
    }
    if ( $type eq 'words' && !grep { $_ eq $value } @{ $setting->{words} } ) {
        return ( RETURN_FAIL, $said . 'one of ' . join( ', ', @{ $setting->{words} } ) );
    }
    return ( RETURN_OK, $setting );
}

1;
