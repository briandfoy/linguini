use v5.36;

use Test::More;

use LinguINI;

my @warnings;
local $SIG{__WARN__} = sub { push @warnings, @_ };

my $class = 'LinguINI';

my @table = (
	[ 'global keys',            "a=1\n[s]\nb=2\n",          { '.' => { a => 1 }, s => { b => 2 } } ],
	[ 'no global keys',         "[s]\nb=2\n",               { s => { b => 2 } } ],
	[ 'a section named _',      "a=1\n[_]\na=2\n",          { '.' => { a => 1 }, _ => { a => 2 } } ],
	[ 'spaces and tabs',        "  [ s t ] \t\n\t a b \t=  c d \t\n", { 's t' => { 'a b' => 'c d' } } ],
	[ 'only spaces and tabs',   "a=1\xA0\n",                { '.' => { a => "1\xA0" } } ],
	[ 'empty values',           "a=\nb = \n",               { '.' => { a => '', b => '' } } ],
	[ 'zeros',                  "[0]\n0=0\n",               { 0 => { 0 => 0 } } ],
	[ '= in a value',           "a=b=c\n",                  { '.' => { a => 'b=c' } } ],
	[ 'comment lines',          "; x=1\n  # y=2 ; z\na=1\n", { '.' => { a => 1 } } ],
	[ 'comments after headers', "[s] ; c\n[t];c\n[u] # c\n", { s => {}, t => {}, u => {} } ],
	[ 'comments after values',  "a=1 ; c\nb=2\t#\tc\nc=3 ;\nd = ; c\n", { '.' => { a => 1, b => 2, c => 3, d => '' } } ],
	[ 'not comments',           "a = #fff\nb=http://h/#f\nc=x;y\nd=1 ;c\ne=; x\n",
		{ '.' => { a => '#fff', b => 'http://h/#f', c => 'x;y', d => '1 ;c', e => '; x' } } ],
	[ 'quotes and backslashes', qq(a="x\\n"\nb=\\n\n),      { '.' => { a => 'x\\n', b => '\\n' } } ],
	[ 'brackets in a key',      "a[]=1\n",                  { '.' => { 'a[]' => 1 } } ],
	[ 'repeated keys',          "a=1\na=2\n",               { '.' => { a => 2 } } ],
	[ 'repeated sections',      "[s]\na=1\n[t]\n[s]\nb=2\n", { s => { a => 1, b => 2 }, t => {} } ],
	[ 'case',                   "[s]\na=1\nA=2\n[S]\n",     { s => { a => 1, A => 2 }, S => {} } ],
	[ 'mixed line endings',     "[s]\r\na=1\nb=2\r\r\nc=3", { s => { a => 1, b => 2, c => 3 } } ],
	[ 'a byte order mark',      "\x{FEFF}a=\x{263A}\n",     { '.' => { a => "\x{263A}" } } ],
	[ 'the bytes of a mark',    "\xEF\xBB\xBFa=1\n",       { '.' => { "\xEF\xBB\xBFa" => 1 } } ],
	[ 'NUL characters',         "a\0b=\0\n[\0]\n",         { '.' => { "a\0b" => "\0" }, "\0" => {} } ],
	[ 'periods in names',       "[.a]\n[a.]\n[..]\n",       { '.a' => {}, 'a.' => {}, '..' => {} } ],
	[ 'no text',                '',                         {} ],
	[ 'nothing but blanks',     "\n \t\n\n",                {} ],
	);

foreach my $row ( @table ) {
	my( $label, $text, $expected ) = @$row;

	subtest $label => sub {
		is_deeply $class->read_string( $text )->as_hash, $expected, 'the config is right';
		};
	}

subtest 'the caller\'s string stays the same' => sub {
	my $text = "a=1 ; c\r\n";
	my $copy = $text;
	$class->read_string( $text );
	is $text, $copy, 'the string is unchanged';
	};

subtest 'storage doesn\'t matter' => sub {
	my $bytes    = "a=x\xA0";
	my $upgraded = $bytes;
	utf8::upgrade( $upgraded );

	is $class->read_string( $upgraded )->global( 'a' ), $class->read_string( $bytes )->global( 'a' ),
		'both storage formats give the same value';
	};

is_deeply \@warnings, [], 'there are no warnings';

done_testing();
