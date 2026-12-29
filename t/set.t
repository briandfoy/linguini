use v5.36;

use Test::More;

use File::Temp qw(tempfile);

use LinguINI;

my @warnings;
local $SIG{__WARN__} = sub { push @warnings, @_ };

my $class = 'LinguINI';
my $text  = "name = app\n[server]\nport = 80\n[empty]\n";

subtest 'changes and creates keys' => sub {
	my $config = $class->read_string( $text );

	$config->set( 'server', 'port', 8080 );
	$config->set( 'server', 'host', 'example' );
	$config->set( $class->GLOBAL, 'name', 'other' );
	$config->section( 'empty' )->set( 'a', 1 );
	$config->section( 'server' )->set( 'port', 81 );
	$config->section( 'server' )->set( 'user', 'u' );
	$config->section( '.' )->set( 'version', 2 );
	$config->set( 'new', 'key', 'value' );

	is_deeply $config->as_hash, {
		'.'    => { name => 'other', version => 2 },
		server => { port => 81, host => 'example', user => 'u' },
		empty  => { a => 1 },
		new    => { key => 'value' },
		}, 'the data is right';
	};

subtest 'set returns true' => sub {
	my $config = $class->read_string( $text );

	is_deeply [ $config->set( 'server', 'port', 0 ) ], [ 1 ], 'on the object';
	is_deeply [ $config->section( 'server' )->set( 'port', '' ) ], [ 1 ], 'on a section';
	ok eval { $config->set( 'server', 'port', 0 ) or die "it returned false\n"; 1 }, 'set or die'
		or diag $@;
	ok eval { $config->section( 'server' )->set( 'port', 0 ) or die "it returned false\n"; 1 },
		'a section\'s set or die' or diag $@;
	};

subtest 'creates the first global key' => sub {
	my $config = $class->read_string( "[s]\n" );
	$config->set( $class->GLOBAL, 'a', 1 );
	is $config->global( 'a' ), 1, 'global';
	is $config->section( '.' )->get( 'a' ), 1, 'the global section';
	is_deeply [ $config->sections ], [ 's' ], 'no new named section';
	};

subtest 'the object and its sections share values' => sub {
	my $config  = $class->read_string( $text );
	my $section = $config->section( 'server' );

	$config->set( 'server', 'port', 1 );
	is $section->get( 'port' ), 1, 'the section sees the object\'s change';

	$section->set( 'port', 2 );
	is $config->get( 'server', 'port' ), 2, 'the object sees the section\'s change';
	};

subtest 'values that work' => sub {
	my $config = $class->read_string( $text );

	foreach my $value ( '', 0, '#fff', 'a;b', 'a ;b', 'a=b', '"q"', "\xE9", "\x{263A}", 'a #' . 'b',
			'; a', '# a', ';', '#' ) {
		my $label = $value =~ s/([^ -~])/sprintf '\\x{%X}', ord $1/ger;
		ok eval { $config->set( 'server', 'port', $value ); 1 }, "set takes [$label]"
			or diag $@;
		is $config->get( 'server', 'port' ), $value, 'the value is set';

		ok eval { $config->section( 'server' )->set( 'other', $value ); 1 }, "a section takes [$label]"
			or diag $@;
		is $config->get( 'server', 'other' ), $value, 'the value is set';
		}
	};

subtest 'a key that ends with a comment marker' => sub {
	my $config = $class->read_string( $text );
	$config->set( 'server', 'a ;', 1 );
	is $config->get( 'server', 'a ;' ), 1, 'the key is set';
	};

subtest 'keeps a string' => sub {
	my $config = $class->read_string( $text );
	my $number = 0.1 + 0.2;
	$config->set( 'server', 'port', $number );
	is $config->get( 'server', 'port' ), '0.3', 'the value is what would be written';
	};

# the value, section, and key checks leave the data alone
my $data = { '.' => { name => 'app' }, server => { port => 80 }, empty => {} };

sub refused ( $label, $message, $section, $key, $value, $by_section = 1 ) {
	# a section object doesn't know its name
	my $unnamed = $message =~ s/ in section '[^']*'//r;

	subtest $label => sub {
		my $config = $class->read_string( $text );

		my $line = __LINE__ + 1;
		ok ! eval { $config->set( $section, $key, $value ); 1 }, 'set dies';
		like $@, qr/\A\Q$message\E at \Q$0\E line $line\b/, 'the message and the caller';
		is_deeply $config->as_hash, $data, 'nothing changed';

		return unless $by_section;
		my $object = $config->section( 'server' );
		$line = __LINE__ + 1;
		ok ! eval { $object->set( $key, $value ); 1 }, 'a section\'s set dies';
		like $@, qr/\A\Q$unnamed\E at \Q$0\E line $line\b/, 'the message and the caller';
		is_deeply $config->as_hash, $data, 'nothing changed';
		};
	return;
	}

sub unreadable ( $key, $section = '.' ) {
	my $where = $section eq '.' ? '' : " in section '$section'";
	return "Could not set '$key'$where: it would not read back the same";
	}

foreach my $bad ( "a\nb", "a\n", "a\rb", "a\r", "a\0b", ' a', 'a ', "\ta", "a\t",
		'a ; b', 'a # b', 'a ;', 'a #', '; a ; b', "1\n[x]\ny=2" ) {
	my $label = $bad =~ s/([\n\r\0\t])/sprintf '\\x%02X', ord $1/ger;
	refused "the value [$label]", unreadable( 'port', 'server' ), 'server', 'port', $bad;
	}

foreach my $bad ( '', "a\nb", "a\n", "a\rb", "a\0b", ' a', 'a ', 'a=b', ';a', '#a', '[a', "a ; b" ) {
	my $label = $bad =~ s/([\n\r\0])/sprintf '\\x%02X', ord $1/ger;
	refused "the key [$label]", unreadable( $bad, 'server' ), 'server', $bad, 1;
	}

foreach my $bad ( '', "a\nb", "a\n", "a\rb", "a\0b", ' a', 'a ', 'a]', 'a]b', 'a ; b', "a]\n[b" ) {
	my $label = $bad =~ s/([\n\r\0])/sprintf '\\x%02X', ord $1/ger;
	refused "the section [$label]", unreadable( 'k', $bad ), $bad, 'k', 1, 0;
	}

my $marked = "\x{FEFF}k";
refused 'a key that starts with a byte order mark', unreadable( $marked, 'server' ), 'server', $marked, 1;

subtest 'no set takes a key that starts with a byte order mark' => sub {
	my $config = $class->read_string( "g=1\n" );
	ok ! eval { $config->set( '.', $marked, 1 ); 1 }, 'the object';
	ok ! eval { $config->section( '.' )->set( $marked, 1 ); 1 }, 'the global section';
	is_deeply $config->as_hash, { '.' => { g => 1 } }, 'nothing changed';
	};

subtest 'the bytes of a byte order mark are only characters' => sub {
	my $config = $class->read_string( "g=1\n" );
	ok eval { $config->set( '.', "\xEF\xBB\xBFk", 2 ); 1 }, 'set takes them';
	is $config->global( "\xEF\xBB\xBFk" ), 2, 'the key is set';
	};

subtest 'doesn\'t change the strings it\'s given' => sub {
	my $config = $class->read_string( $text );
	my @given = ( "s\xE9", "k\x{263A}", "v\xE9" );
	my @copy  = @given;
	$config->set( @given );
	$config->section( $given[0] )->set( @given[ 1, 2 ] );
	is_deeply \@given, \@copy, 'they\'re the same';
	};

refused 'a new section with a bad value', unreadable( 'k', 'new' ), 'new', 'k', "a\n", 0;
refused 'an undefined value',   "No value for 'port'", 'server', 'port', undef;
refused 'an undefined key',     unreadable( '', 'server' ), 'server', undef, 1;
refused 'an undefined section', unreadable( 'k', '' ), undef, 'k', 1, 0;
refused 'a reference value',    "Could not set 'port': the value is a reference", 'server', 'port', [];

my $reference = [];
refused 'a reference key',     unreadable( "$reference", 'server' ), 'server', $reference, 1;
refused 'a reference section', unreadable( 'k', "$reference" ), $reference, 'k', 1, 0;

subtest 'no value argument' => sub {
	my $config = $class->read_string( $text );
	my $line = __LINE__ + 1;
	ok ! eval { $config->set( 'server', 'port' ); 1 }, 'set dies';
	like $@, qr/\ANo value for 'port' at \Q$0\E line $line\b/, 'the message and the caller';
	$line = __LINE__ + 1;
	ok ! eval { $config->section( 'server' )->set( 'port' ); 1 }, 'a section\'s set dies';
	like $@, qr/\ANo value for 'port' at \Q$0\E line $line\b/, 'the message and the caller';
	};

subtest 'leaves the caller\'s variables alone' => sub {
	my $config = $class->read_string( $text );
	local $/ = \1;
	local $, = ',';
	local $\ = '!';

	$@ = "keep\n";
	$! = 1;
	$config->set( 'server', 'port', 2 );
	$config->section( 'server' )->set( 'host', 'h' );
	my @after = ( $@, $! + 0, ${$/}, $,, $\ );

	is_deeply \@after, [ "keep\n", 1, 1, ',', '!' ], 'nothing changed';
	is $config->get( 'server', 'port' ), 2, 'the value is set';
	};

subtest 'a __DIE__ hook sees only the real error' => sub {
	my $config = $class->read_string( $text );

	foreach my $row (
		[ 'the object',  sub { $config->set( 'server', 'port', "a\nb" ) } ],
		[ 'a section',   sub { $config->section( 'server' )->set( 'port', "a\nb" ) } ],
		) {
		my( $label, $set ) = @$row;
		my @seen;
		local $SIG{__DIE__} = sub { push @seen, @_ };
		ok ! eval { $set->(); 1 }, "$label: set dies";
		is_deeply \@seen, [ $@ ], 'the hook ran once, with the error';
		}
	};

subtest 'reading doesn\'t load the writer, and the first set leaves $! and $@ alone' => sub {
	my $lib = $INC{'LinguINI.pm'} =~ s/LinguINI\.pm\z//r;

	foreach my $row (
		[ 'the object', q($config->set( 's', 'a', 2 )) ],
		[ 'a section',  q($config->section( 's' )->set( 'a', 2 )) ],
		) {
		my( $label, $set ) = @$row;
		my( $fh, $script ) = tempfile( UNLINK => 1 );
		print {$fh} <<~"PERL";
			use v5.36;
			use LinguINI;
			my \$config = LinguINI->read_string( "[s]\\na=1\\n" );
			\$config->section( 's' )->get( 'a' );
			\$config->as_hash;
			my \$before = exists \$INC{'LinguINI/Writer.pm'} ? 'loaded' : 'not loaded';
			\$@ = "keep";
			\$! = 1;
			$set;
			my \@after = ( \$! + 0, \$@ );
			my \$now = exists \$INC{'LinguINI/Writer.pm'} ? 'loaded' : 'not loaded';
			print join ',', \$before, \$now, \@after;
			PERL
		close $fh or die "Could not close '$script': $!";

		open my $out, '-|', $^X, "-I$lib", $script or die "Could not run perl: $!";
		is scalar readline( $out ), 'not loaded,loaded,1,keep', "$label: \$! and \$\@ are unchanged";
		ok close $out, 'the process worked';
		}
	};

is_deeply \@warnings, [], 'there are no warnings';

done_testing();
