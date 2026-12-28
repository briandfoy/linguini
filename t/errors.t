use v5.36;

use Test::More;

use LinguINI;

my $class = 'LinguINI';

my @table = (
	# label                       text                         line  quoted
	[ 'a key with no =',          "[s]\n\nabc\n",              3,    'abc' ],
	[ 'no key',                   "a=1\n =1\n",                2,    ' =1' ],
	[ 'an empty header',          "[]\n",                      1,    '[]' ],
	[ 'a blank header',           "[ ]\n",                     1,    '[ ]' ],
	[ 'an unclosed header',       "a=1\n; c\n[s\nb=1\n",       3,    '[s' ],
	[ 'text after a header',      "[s] x\n",                   1,    '[s] x' ],
	[ 'a header with a value',    "[s]=1\n",                   1,    '[s]=1' ],
	[ 'a bracket in a header',    "[a]b]\n",                   1,    '[a]b]' ],
	[ 'the global key',           "[.]\n",                     1,    '[.]' ],
	[ 'a padded global key',      "a=1\n[ . ]\n",              2,    '[ . ]' ],
	[ 'a commented global key',   "[.] ; c\n",                 1,    '[.]' ],
	[ 'a comment hiding the =',   "key ; b=1\n",               1,    'key' ],
	[ 'lines after CRLFs',        "a=1\r\n\r\nabc\r\n",        3,    'abc' ],
	);

foreach my $row ( @table ) {
	my( $label, $text, $line, $quoted ) = @$row;

	subtest $label => sub {
		ok ! eval { $class->read_string( $text ); 1 }, 'read_string dies';
		like $@, qr/\ASyntax error at line $line of the string: '\Q$quoted\E' at \Q$0\E line \d+/,
			'the message names the line and the caller';
		};
	}

subtest 'no text' => sub {
	ok ! eval { $class->read_string( undef ); 1 }, 'read_string dies for undef';
	like $@, qr/\ANo text to parse at \Q$0\E line \d+/, 'the message says there is no text';

	ok ! eval { $class->read_string(); 1 }, 'read_string dies with no argument';
	like $@, qr/\ANo text to parse at \Q$0\E line \d+/, 'the message says there is no text';
	};

subtest 'undecoded UTF-16' => sub {
	foreach my $text ( "\xFF\xFEa\0=\0001\0", "\xFE\xFF\0a\0=\0001", "a\0=\0001\0", "\0a\0=\0001", "a=b\0c" ) {
		ok ! eval { $class->read_string( $text ); 1 }, 'read_string dies';
		like $@, qr/\ACould not parse the string: it has a NUL character, so it may be undecoded UTF-16 at \Q$0\E line \d+/,
			'the message says there is a NUL character';
		}
	};

subtest 'a UTF-16 mark with no NUL' => sub {
	is_deeply $class->read_string( "\xFF\xFE=1\n" )->as_hash, { '.' => { "\xFF\xFE" => 1 } },
		'the bytes are a key';
	};

done_testing();
