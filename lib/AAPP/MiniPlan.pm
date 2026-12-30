package AAPP::MiniPlan;

use strict;
use warnings;
use utf8;
use 5.026;

use File::Basename ();
use AAPP::CommitRecord ();
use AAPP::Config ();
use AAPP::Constants qw(RETURN_OK RETURN_WARN RETURN_FAIL RETURN_ERROR);
use AAPP::Doc::Head ();
use AAPP::Doc::Targets ();
use AAPP::IssueId ();
use AAPP::Logger ();
use AAPP::Paths  ();
use AAPP::State  ();
use AAPP::Git           ();
use AAPP::Git::Refs     ();
use AAPP::Git::History  ();
use AAPP::Git::Index    ();
use AAPP::Git::Tree     ();
use AAPP::Git::Worktree ();
use AAPP::Git::Remote   ();

# The hooks read mini plans on every call; the modules only landing needs (AAPP::Plan, AAPP::Rebase,
# AAPP::CommitEngine) are loaded by the subs that use them.

# A mini plan: a temporary plan in current/ with its own worktree, cut from the branch it lands on,
# that ends as one commit on that branch. Several may be open at once, each with its own names.
# Types: an issue fix (key: the issue's id body, '221') and an amendment (key: the ledger owner and
# the request, 'P111-R125'). The issue lane keeps its own rules (one fix at a time, its limits).
our %TYPES = (
    issue     => { prefix => 'fix',   what => 'fix',       template => 'documents/miniplan-template.md' },
    amendment => { prefix => 'amend', what => 'amendment', template => 'documents/amendment-template.md' },
);

# A mini plan's file name in current/: '<prefix>-<key>.md'.
our $NAME_RE = qr/^(fix|amend)-(.+?)(?:\.md)?\z/;

# Usage     : my $m = mini('issue', '221')   /   mini('amendment', 'P111-R125')
# Purpose   : A mini plan's names, all derived from its type and key: the file in current/, the
#             worktree, the branch, the label its messages name, and its binding in a worktree.
# Returns   : Hash ref (type, key, name, file_rel, wt_rel, branch, label, what, binding, stash_id,
#             retry), or undef for an unknown type or an empty key.
sub mini
{
    my ( $type, $key ) = @_;
    my $k = $TYPES{ $type // '' };
    if ( !defined $k || !defined $key || $key eq '' ) {
        return;
    }
    my $name = "$k->{prefix}-$key";
    my %m    = (
        type     => $type,
        key      => $key,
        name     => $name,
        file_rel => "current/$name.md",
        wt_rel   => ".workspace/$name",
        branch   => "$k->{prefix}/$key",
        what     => $k->{what},
        stash_id => $name,
    );
    if ( $type eq 'issue' ) {
        @m{qw(label binding retry)} = ( "#$key", "#$key", "aapp issue close $key" );
    } else {
        my ( $owner, $r ) = $key =~ /^(P[0-9]+)-([RC][0-9]+)\z/ ? ( $1, $2 ) : ( '', $key );
        @m{qw(label binding retry)} = ( $owner ne '' ? "$r (" . ( $owner =~ s/^P/P-/r ) . ')' : $r, $name, 'aapp commit request ' . ( $r =~ s/^[RC]//r ) . ' "<msg>"' );
        $m{what} = 'correction' if substr( $r, 0, 1 ) eq 'C';
    }
    return \%m;
}

# Usage     : my $m = amendment('P-111', 125)   /   amendment('P-152', 'C1')
# Purpose   : The mini plan of a ledger line, the record as the ledger writes it: a request (R<n>; a bare
#             number is one) of a ledger, or a correction (C<k>) of an archived plan.
# Returns   : As mini.
sub amendment
{
    my ( $ledger_id, $record ) = @_;
    my $rec = $record =~ /^[RC][0-9]+\z/ ? $record : "R$record";
    return mini( 'amendment', ( $ledger_id =~ s/^P-/P/r ) . "-$rec" );
}

# Usage     : my $m = of_name('fix-221.md')   /   of_name('current/amend-P111-R125.md')
# Purpose   : The mini plan a file name (or path) stands for.
# Returns   : As mini, or undef when the name is no mini plan's.
sub of_name
{
    my ($name) = @_;
    my $base = File::Basename::basename( $name // '' );
    if ( $base !~ $NAME_RE ) {
        return;
    }
    my ( $prefix, $key ) = ( $1, $2 );
    my ($type) = grep { $TYPES{$_}{prefix} eq $prefix } sort keys %TYPES;
    return mini( $type, $key );
}

# Usage     : my $name = issue_fix_name('#46')
# Purpose   : The file name of an issue's mini plan.
# Returns   : 'fix-<body>.md'.
sub issue_fix_name
{
    my ($id) = @_;
    return mini( 'issue', $id =~ s/^#//r )->{name} . '.md';
}

# Usage     : my ($rc, $id) = issue_fix_id('current/fix-46.md')
# Purpose   : The id an issue's mini plan file name stands for.
# Returns   : (RETURN_OK, '#<body>'), or (RETURN_FAIL, $message).
sub issue_fix_id
{
    my ($name) = @_;
    my $m = of_name($name);
    my $body = defined $m && $m->{type} eq 'issue' ? $m->{key} : $name =~ s{.*/}{}r =~ s/\.md$//r;
    return AAPP::IssueId::issue_id_normalize($body);
}

# Usage     : if ( is_mini($name_or_path) ) { ... }
# Purpose   : The one matcher for a mini plan's file name, of any type.
# Returns   : 1 or 0.
sub is_mini
{
    my ($name) = @_;
    return File::Basename::basename( $name // '' ) =~ $NAME_RE ? 1 : 0;
}

# Usage     : my @keys = open_keys($plans_dir, 'issue')
# Purpose   : The keys of the open mini plans of a type (all types when none is given), in name order.
# Returns   : List of keys.
sub open_keys
{
    my ( $plans, $type ) = @_;
    opendir( my $dh, "$plans/current" ) or return ();
    my @names = sort grep { /\.md\z/ && -f "$plans/current/$_" } readdir($dh);
    closedir($dh);
    my @keys;
    foreach my $m ( grep {defined} map { of_name($_) } @names ) {
        push @keys, $m->{key} if !defined $type || $m->{type} eq $type;
    }
    return @keys;
}

# Usage     : my $file = binding_file($plans_dir, '#221')   /   binding_file($plans_dir, 'amend-P111-R125')
# Purpose   : The mini plan a worktree's binding names, when its file is in current/.
# Returns   : The file path, or undef.
sub binding_file
{
    my ( $plans, $binding ) = @_;
    $binding //= '';
    my $m = $binding =~ /^#(.+)\z/ ? mini( 'issue', $1 ) : of_name($binding);
    if ( !defined $m || !defined $plans ) {
        return;
    }
    my $file = "$plans/$m->{file_rel}";
    return -f $file ? $file : undef;
}

# Usage     : my ( $rc, $message ) = write_file($file, [$title, 'Plan ID' => '#12', ...], $note, @entries)
# Purpose   : Writes a mini plan from its type's template: its title and doc-header values, In
#             Development, the note in place of '[Note]', and the Target Files given ('<path>' or
#             "<path>\t<reason>").
# Returns   : AAPP::Plan::plan_edit's or plan_create's (rc, message); (RETURN_FAIL, $message) when its
#             template cannot be read.
sub write_file
{
    my ( $file, $head, $note, @entries ) = @_;
    my $m = of_name($file) // return ( RETURN_FAIL, "$file is no mini plan." );
    my ( $t_rc, $tpl ) = AAPP::Paths::template_path( $TYPES{ $m->{type} }{template} );
    return ( RETURN_FAIL, $tpl ) if $t_rc != RETURN_OK;
    open( my $fh, '<:encoding(UTF-8)', $tpl ) or return ( RETURN_FAIL, "Cannot read $tpl: $!" );
    my $template = do { local $/; <$fh> };
    close($fh);
    $template =~ s/^\[Note\]$/$note/m;
    my ( $d_rc, $doc ) = AAPP::Doc::Head->from_text( $template, $file );
    return ( RETURN_FAIL, $doc ) if $d_rc != RETURN_OK;
    my ( $title, %values ) = @{$head};
    $doc->set_title($title);
    $doc->set_header( $_, $values{$_} ) foreach sort keys %values;
    $doc->set_header( 'Status', AAPP::Config::plan_status_render('in-development') );
    foreach my $entry (@entries) {
        my ( $p, $why ) = split( /\t/, $entry, 2 );
        $doc->sub_append( 'Blast Radius', 'Target Files', AAPP::Doc::Targets::target_render( { path => $p, why => $why } ) );
    }
    require AAPP::Plan;
    if ( -e $file ) {
        return AAPP::Plan::plan_edit( $file, sub { %{ $_[0] } = %{$doc}; return 1 } );
    }
    return AAPP::Plan::plan_create( $file, $doc->text() );
}

# Usage     : my @entries = entries($mini_plan)
# Purpose   : The Target Files of a mini plan, as write_file takes them ('<path>' or "<path>\t<reason>").
# Returns   : List of entries.
sub entries
{
    my ($mp) = @_;
    my ( $d_rc, $doc ) = defined $mp && -f $mp ? AAPP::Doc::Head->plan_read($mp) : (RETURN_FAIL);
    my $sub = $d_rc == RETURN_OK ? $doc->sub_block( 'Blast Radius', 'Target Files' ) : undef;
    return () if !$sub;
    my @out;
    foreach my $line ( @{$sub}[ 1 .. $#{$sub} ] ) {
        my $e = AAPP::Doc::Targets::target_parse($line) // next;
        next if $e->{done};
        push @out, $e->{why} ne '' ? "$e->{path}\t$e->{why}" : $e->{path};
    }
    return @out;
}

# Usage     : my ($rc, $wt) = worktree($m, 'develop', 'Issue')
# Purpose   : The mini plan's worktree on its branch, cut from the branch it lands on, with the kit
#             links ($label names the lane in link_kit's messages).
# Returns   : (RETURN_OK, the worktree path), or (RETURN_FAIL, $message).
sub worktree
{
    my ( $m, $from, $label ) = @_;
    require AAPP::Plan;
    my $ref = AAPP::State::branch_ref($from);
    if ( !defined $ref ) {
        return ( RETURN_FAIL, "Branch '$from' does not exist." );
    }
    my $wt = AAPP::Paths::resolve()->{primary_root} . "/$m->{wt_rel}";
    if ( -e $wt || ( AAPP::Git::Refs::ref_exists("refs/heads/$m->{branch}") )[1] ) {
        return ( RETURN_FAIL, "$m->{wt_rel} or branch $m->{branch} already exists." );
    }
    my ($added) = AAPP::Git::Worktree::worktree_add( $wt, $m->{branch}, { base => $ref } );
    if ( $added != RETURN_OK ) {
        return ( RETURN_FAIL, "Could not add $m->{wt_rel} on $m->{branch}: " . AAPP::Git::last_error() );
    }
    my ( $l_rc, $l_why ) = AAPP::Plan::link_kit( $wt, $label, $from );
    if ( $l_rc != RETURN_OK ) {
        drop_worktree( $wt, $m->{branch} );
        return ( $l_rc, $l_why );
    }
    return ( RETURN_OK, $wt );
}

# Usage     : my ($rc, $wt) = open_plan($plans_dir, $m, 'feature/x', 'Amendment', \@head, $note, @entries)
#             (\@head as write_file takes it)
# Purpose   : Opens a mini plan: its worktree cut from the branch it lands on, its file in current/ with
#             Base and Worktree recorded, and its binding in the worktree. The caller commits the file.
# Returns   : (RETURN_OK, the worktree path), or (RETURN_FAIL, $message) with nothing left behind.
sub open_plan
{
    my ( $plans, $m, $from, $label, $head, $note, @entries ) = @_;
    require AAPP::Plan;
    my ( $w_rc, $wt ) = worktree( $m, $from, $label );
    if ( $w_rc != RETURN_OK ) {
        return ( $w_rc, $wt );
    }
    my $mp = "$plans/$m->{file_rel}";
    my ( undef, $short ) = AAPP::Git::Refs::short( $m->{branch} );
    my $buf = AAPP::Paths::buffer_path($wt) // "$wt/.git/aapp_active_plan";
    my ( $s_rc, $s_why ) = write_file( $mp, $head, $note, @entries );
    ( $s_rc, $s_why ) = AAPP::Plan::write_plan_field( $mp, 'Base', AAPP::Doc::Head::base_render( $short, $from ) ) if $s_rc == RETURN_OK;
    ( $s_rc, $s_why ) = AAPP::Plan::write_plan_field( $mp, 'Worktree', "$m->{wt_rel} ($m->{branch})" ) if $s_rc == RETURN_OK;
    ( $s_rc, $s_why ) = ( AAPP::Plan::write_active_buffer( $m->{binding}, $buf ), '' ) if $s_rc == RETURN_OK;
    if ( $s_rc != RETURN_OK ) {
        AAPP::Plan::plan_rollback( $mp, undef ) if -e $mp;
        drop_worktree( $wt, $m->{branch} );
        return ( RETURN_FAIL, ( $s_why ne '' ? "$s_why\n" : '' ) . "$m->{label}'s mini plan could not be written; $m->{wt_rel} is removed." );
    }
    return ( RETURN_OK, $wt );
}

# Usage     : drop_worktree($worktree, $branch)
# Purpose   : Removes a mini plan's worktree, its kit links and its branch; what stays is a warning step.
# Returns   : RETURN_OK.
sub drop_worktree
{
    my ( $wt, $branch ) = @_;
    foreach my $l (qw(.githooks .agents .plans .claude)) {
        unlink("$wt/$l") if -l "$wt/$l";
    }
    my ($removed) = AAPP::Git::Worktree::worktree_remove( $wt, { force => 1 } );
    if ( $removed != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "Could not remove $wt; remove it with 'git worktree remove --force $wt'.", 1 );
    }
    my ($deleted) = AAPP::Git::Refs::branch_delete($branch);
    if ( $deleted != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, "Could not delete $branch; delete it with 'git branch -D $branch'.", 1 );
    }
    return RETURN_OK;
}

# Usage     : my ($rc, $message) = discard($plans_dir, $m, $subject)
# Purpose   : Drops a mini plan: its worktree and branch when recorded, its file, in one plans commit.
# Returns   : (RETURN_OK, ''), or (RETURN_ERROR, $message) when the commit fails.
sub discard
{
    my ( $plans, $m, $subject ) = @_;
    require AAPP::CommitEngine;
    my $mp = "$plans/$m->{file_rel}";
    my ( $rel, $br ) = AAPP::Doc::Head->plan_doc($mp)->worktree();
    if ( defined $rel ) {
        drop_worktree( AAPP::Paths::abs_path( $rel, AAPP::Paths::resolve()->{primary_root} ), $br );
    }
    require AAPP::Plan;
    if ( -e $mp ) {
        my ( $r_rc, $r_why ) = AAPP::Plan::plan_remove($mp);
        return ( RETURN_ERROR, $r_why ) if $r_rc != RETURN_OK;
    }
    my ( $rc, $why ) = AAPP::CommitEngine::plans_commit( $subject, $m->{file_rel} );
    return $rc == RETURN_OK ? ( RETURN_OK, '' ) : ( RETURN_ERROR, $why );
}

# Usage     : my ($wt, $branch, $merge_base, @changed) = changes($mini_plan, $target_branch)
# Purpose   : A mini plan's worktree, branch and the files it changed since it left the branch it lands
#             on (CHANGELOG.md not counted).
# Returns   : The list, or () when the worktree or a branch is missing.
sub changes
{
    my ( $mp, $target ) = @_;
    my ( $rel, $br ) = AAPP::Doc::Head->plan_doc($mp)->worktree();
    if ( !defined $rel ) {
        return ();
    }
    my $wt   = AAPP::Paths::abs_path( $rel, AAPP::Paths::resolve()->{primary_root} );
    my $bref = AAPP::State::branch_ref( $target // '' );
    if ( !defined $bref || !-d $wt ) {
        return ();
    }
    my ( $ok, $mb ) = AAPP::Git::History::merge_base( $bref, $br );
    if ( $ok != RETURN_OK ) {
        return ();
    }
    my ( undef, $names ) = AAPP::Git::Index::diff_paths( $mb, $br );
    return ( $wt, $br, $mb, grep { !m{(?:^|/)CHANGELOG\.md$} } @{$names} );
}

# Usage     : my @undeclared = undeclared($mini_plan, $target_branch, @also_known)
# Purpose   : The files a mini plan changed that neither its Target Files nor @also_known name.
# Returns   : List of paths (empty when the worktree or a branch is missing).
sub undeclared
{
    my ( $mp, $target, @also ) = @_;
    my ( $wt, $br, $mb, @changed ) = changes( $mp, $target );
    if ( !defined $wt ) {
        return ();
    }
    my %known = map { $_ => 1 } AAPP::Doc::Targets::paths( AAPP::Doc::Head->plan_doc($mp), 'targets' ), @also;
    return grep { !$known{$_} } @changed;
}

# Usage     : my ($rc, $old_tip) = squash($m, $mini_plan, $worktree, $branch, $base_ref, $subject, $entry)
# Purpose   : A mini plan of several commits becomes one on its branch: the subject given, the entry and
#             the replaced subjects in the body, the attribution trailers and git notes of its last
#             commit. One commit is left as it is ($old_tip undef).
# Returns   : (RETURN_OK, $old_tip); (RETURN_FAIL, $message), the branch as it was.
sub squash
{
    my ( $m, $mp, $wt, $br, $ref, $subject, $entry ) = @_;
    require AAPP::Plan;
    my ( undef, $count ) = AAPP::Git::History::count("$ref..$br");
    if ( $count <= 1 ) {
        return ( RETURN_OK, undef );
    }
    my ( undef, $tip )  = AAPP::Git::Refs::rev($br);
    my ( undef, $base ) = AAPP::Git::Refs::rev($ref);
    my ( undef, $subs ) = AAPP::Git::History::log_lines( { range => "$ref..$br", format => '- %s', reverse => 1 } );
    my ( undef, $body ) = AAPP::Git::History::message($br);
    my @trailers = grep {/^AI-(?:Agent|Vendor|Model):/} split( /\n/, $body );
    my $message  = "$subject\n\n$entry\n\n" . join( '', map {"$_\n"} @{$subs} ) . "\n" . join( '', map {"$_\n"} @trailers );
    my ( $s_rc, $sign ) = AAPP::Config::get_bool( 'commit.gpgsign', 0 );
    if ( $s_rc != RETURN_OK ) {
        AAPP::Logger::print_msg( RETURN_WARN, $sign, 1 );
        $sign = 0;
    }
    my ( $ok, $new ) = AAPP::Git::Index::commit_tree( "$tip^{tree}", [$base], $message, { sign => $sign } );
    my ($moved) = $ok == RETURN_OK ? AAPP::Git::Tree::reset_soft( $new, { dir => $wt } ) : (RETURN_FAIL);
    if ( $moved != RETURN_OK ) {
        my $why = AAPP::Git::last_error();
        my ($back) = AAPP::Git::Tree::reset_soft( $tip, { dir => $wt } );
        return ( RETURN_FAIL, "$m->{label}'s $m->{what} could not be squashed into one commit ($why); "
            . ( $back == RETURN_OK ? "$m->{branch} is as it was" : "$m->{branch} could not be put back to $tip" ) . " and $m->{label} stays open." );
    }
    AAPP::Plan::carry_notes( $tip, $base, $new );
    my ( undef, $short ) = AAPP::Git::Refs::short($new);
    AAPP::Logger::print_msg( RETURN_OK, "$m->{label}'s $m->{what} is one commit now ($short).", 1 );
    return ( RETURN_OK, $tip );
}

# Usage     : my ($rc, $sha) = land($m, $mini_plan, $target_branch, $subject, $entry)
# Purpose   : A mini plan made in its own worktree lands on the branch it was cut from: under that
#             branch's integration lock, its branch is rebased when the target moved, squashed to one
#             commit, and the target fast-forwarded to it; then the worktree and the branch go.
#             Refuses with both unchanged.
# Returns   : (RETURN_OK, $short_sha of the target); (RETURN_FAIL, $message).
sub land
{
    my ( $m, $mp, $fb, $subject, $entry ) = @_;
    require AAPP::Plan;
    require AAPP::Rebase;
    my ( $rel, $br ) = AAPP::Doc::Head->plan_doc($mp)->worktree();
    my $wt  = AAPP::Paths::abs_path( $rel, AAPP::Paths::resolve()->{primary_root} );
    my $ref = AAPP::State::branch_ref( $fb // '' );
    if ( !defined $ref ) {
        return ( RETURN_FAIL, "'" . ( $fb // '' ) . "', the branch $m->{label}'s $m->{what} was cut from, no longer exists; the $m->{what} stays on $br in $m->{wt_rel}." );
    }
    my ( undef, $dirty ) = AAPP::Git::Index::has_changes( { dir => $wt, untracked => 0 } );
    if ($dirty) {
        return ( RETURN_FAIL, "$m->{wt_rel} has uncommitted changes; commit them with 'aapp commit' there first." );
    }
    my ( $l_rc, $l_msg ) = AAPP::Paths::lock_acquire( "integrate/$fb", undef, "Parent branch '$fb'" );
    if ( $l_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $l_msg );
    }
    my ( $rc, $sha ) = _land_locked( $m, $mp, $wt, $br, $fb, $ref, $subject, $entry );
    AAPP::Paths::lock_release("integrate/$fb");
    return ( $rc, $sha );
}

# Usage     : my ($rc, $sha) = _land_locked($m, $mp, $wt, $br, $fb, $ref, $subject, $entry)
# Purpose   : land's work under the integration lock.
# Returns   : As land.
sub _land_locked
{
    my ( $m, $mp, $wt, $br, $fb, $ref, $subject, $entry ) = @_;
    my $holder = AAPP::Plan::branch_worktree($fb);
    if ( defined $holder ) {
        my ( undef, $mb )    = AAPP::Git::History::merge_base( $ref, $br );
        my ( undef, $fixed ) = AAPP::Git::Index::diff_paths( $mb, $br );
        my @fixed = @{$fixed};
        my ( undef, $busy ) = @fixed ? AAPP::Git::Index::status( { dir => $holder, paths => \@fixed } ) : ( RETURN_OK, [] );
        my @busy = map { $_->{path} } @{$busy};
        if (@busy) {
            return ( RETURN_FAIL, "@busy has uncommitted changes in $holder, where $fb is checked out; $m->{label}'s $m->{what} cannot land there. "
                . "Commit or set that work aside, then '$m->{retry}' again. The $m->{what} stays in $m->{wt_rel}." );
        }
    }
    my ( $rb_rc, $rb_why ) = AAPP::Rebase::rebase_onto( $wt, $ref, $m->{stash_id}, $m->{retry} );
    if ( $rb_rc != RETURN_OK ) {
        return ( RETURN_FAIL, "$rb_why\n   $m->{branch} does not rebase cleanly onto $fb. Rebase it from the main checkout:\n"
                . "     git -C $m->{wt_rel} rebase $ref\n"
                . "     (resolve the files there and 'git add' them)\n"
                . "     git -C $m->{wt_rel} rebase --continue\n"
                . "   Then run '$m->{retry}' again." );
    }
    my ( undef, $files ) = AAPP::Git::Index::diff_paths( $ref, $br );
    my ( undef, $tip )   = AAPP::Git::Refs::short( 'HEAD', { len => 7, dir => $wt } );
    my ( undef, $raw )   = AAPP::Git::History::log_lines( { range => "$ref..$br", format => '%h', dir => $wt } );
    my $data = AAPP::Plan::pre_done_data(
        plan_id     => $m->{binding},
        plan_file   => $mp,
        type        => $m->{type} eq 'issue' ? 'miniplan' : $m->{what},
        commit_hash => $tip // '',
        commits     => $raw // [],
        worktree    => $wt,
        files       => $files,
        dir         => $wt,
    );
    if ( AAPP::Plan::hook( 'pre-done', $data ) != RETURN_OK ) {
        return ( RETURN_FAIL, "[Land] pre-done hook vetoed landing of $m->{label}." );
    }
    my ( undef, $made ) = AAPP::Git::History::revs("$ref..$br");
    my @unchecked = AAPP::CommitRecord::missing( @{$made} );
    my ( $s_rc, $old ) = squash( $m, $mp, $wt, $br, $ref, $subject, $entry );
    if ( $s_rc != RETURN_OK ) {
        return ( RETURN_FAIL, $old );
    }
    my ($moved) = defined $holder
        ? AAPP::Git::Tree::merge( $br, { ff_only => 1, dir => $holder } )
        : AAPP::Git::Remote::fetch( '.', ["$br:$fb"] );
    if ( $moved != RETURN_OK ) {
        my $why = AAPP::Git::last_error();
        my ($back) = defined $old ? AAPP::Git::Tree::reset_soft( $old, { dir => $wt } ) : (RETURN_OK);
        return ( RETURN_FAIL, "Could not fast-forward $fb to $m->{branch}" . ( defined $holder ? " in $holder" : '' ) . ": $why"
                . ( $back != RETURN_OK ? "\n   $m->{branch} could not be put back to $old." : '' ) );
    }
    my ( undef, $sha ) = AAPP::Git::Refs::short($fb);
    if (@unchecked) {
        AAPP::Logger::print_msg( RETURN_WARN, "$m->{label} lands with commits that did not pass the kit's checks: " . join( ', ', map { substr( $_, 0, 7 ) } @unchecked )
                . "; its commit on $fb ($sha) gets no record.", 1 );
    } elsif ( defined $old ) {
        AAPP::CommitRecord::record_step( ( AAPP::Git::Refs::rev("refs/heads/$fb") )[1] );
    }
    drop_worktree( $wt, $br );
    AAPP::Logger::print_msg( RETURN_OK, "$m->{label} landed on $fb ($sha).", 1 );
    return ( RETURN_OK, $sha );
}

1;
