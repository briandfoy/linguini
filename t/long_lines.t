use v5.36;

use Test::More;
use Time::HiRes qw(time);

use LinguINI;

my $class = 'LinguINI';

my $n = 50_000;

my @table = (
	[ 'an open bracket and spaces',  '[' . ' ' x $n ],
	[ 'an open name and spaces',     '[a' . ' ' x $n ],
	[ 'an open name with spaces',    '[' . 'a ' x $n ],
	[ 'text far after a header',     '[a]' . ' ' x $n . 'x' ],
	[ 'open brackets',               '[' x $n ],
	[ 'a key and spaces',            'a' . ' ' x $n ],
	[ 'a key with spaces',           'a ' x $n ],
	[ 'a gap inside a key',          'a' . ' ' x $n . 'b' ],
	[ 'leading spaces',              ' ' x $n . 'a' ],
	[ 'spaces before a value',       'a=' . ' ' x $n . 'b' ],
	[ 'many semicolons in a value',  'a=' . ' ;x' x $n ],
	[ 'many comment markers',        'a=' . ' ;' x $n . 'x' ],
	[ 'semicolons with no =',        'a;' x $n ],
	[ 'many newlines',               "\n" x $n . 'a' ],
	);

foreach my $row ( @table ) {
	my( $label, $text ) = @$row;

	subtest $label => sub {
		my $start = time;
		eval { $class->read_string( $text ) };
		cmp_ok time - $start, '<', 2, 'parsing finishes quickly';
		};
	}

done_testing();
