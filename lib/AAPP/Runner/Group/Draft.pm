package AAPP::Runner::Group::Draft;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Constants qw(RETURN_OK);
use AAPP::Runner ();
use AAPP::Runner::Plan::Draft ();
use AAPP::Util ();

# 'draft <slug>'
our %SPEC = (
    verb    => 'group draft',
    targets => [ { name => 'slug', count => 'one' } ],
    texts   => 0,
);

# Usage     : AAPP::Runner::Group::Draft->run($slug)
# Purpose   : 'aapp group draft': claims the next Plan ID and scaffolds a group plan from the kit's group
#             template (its specification ending at the delimiter, its Amendments Ledger), one commit
#             'group(draft): scaffold P-<n> <slug>'; the refine hooks with kind draft.
# Returns   : The result: plan_id, file, title, slug, kind, issue; a refusal before any write on error.
sub run
{
    my ( $class, @args ) = @_;
    my ( $rc, $parsed ) = AAPP::Util::args_read( \%SPEC, @args );
    if ( $rc != RETURN_OK ) {
        return AAPP::Runner::refusal($parsed);
    }
    return AAPP::Runner::Plan::Draft::draft_result( $parsed->{targets}[0], { tpl => 'documents/group-template.md', noun => 'group', args => \@args } );
}

1;
