package AAPP::T::Core::DocTargets;

use strict;
use warnings;
use utf8;
use 5.026;

use AAPP::Doc::Targets ();
use AAPP::Tests ();

# Each test_<name> sub is described by its line in lib/docs/core/doc_targets.md. Run alone: prove -l t/core/doc_targets.t
# Literal expectations on purpose: this file pins the Blast Radius line formats.

sub test_target_lines_round_trip
{
    my ($self) = @_;
    foreach my $line ( '- [ ] `NEW FILE` -> `lib/AAPP/Doc.pm` -> The parent: blocks.', '- [x] `lib/AAPP/State.pm`', '- [ ] `lib/AAPP/Git.pm` -> git stays.' ) {
        my $t = AAPP::Doc::Targets::target_parse($line);
        $self->true_or_die( defined $t, 'a Target Files or Out of Bounds line parses', $line );
        $self->eq_or_die( AAPP::Doc::Targets::target_render($t), $line, 'and renders back unchanged' );
    }
    $self->eq_or_die( AAPP::Doc::Targets::target_path('- [ ] `NEW FILE` -> `lib/AAPP/Doc.pm` -> The parent.'), 'lib/AAPP/Doc.pm', 'the path after a marker' );
    my $o = AAPP::Doc::Targets::owner_target_parse('- [x] `lib/x.pm` -> R73 (by P-125)');
    $self->eq_or_die( $o ? "$o->{n}|$o->{path}|$o->{requester}" : 'none', '73|lib/x.pm|P-125', "an owner's landed target line parses" );
    $self->true_or_die( index( $AAPP::Doc::Targets::TARGETS_HEADING, 'Target Files' ) > 0 && index( $AAPP::Doc::Targets::OOB_HEADING, 'Out of Bounds' ) > 0, 'the two headings' );
    return 1;
}

AAPP::Tests::run_file(__FILE__) unless caller;

1;
