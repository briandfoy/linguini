use v5.36;

use Test::More;

use File::Temp qw(tempdir);
use IO::File;
use Time::HiRes qw(time);

use LinguINI;

my @warnings;
local $SIG{__WARN__} = sub { push @warnings, @_ };

my $class = 'LinguINI';
my $dir   = tempdir( CLEANUP => 1 );
my $count = 0;

sub make_file ( $content ) {
	my $path = "$dir/" . $count++ . '.ini';
	open my $fh, '>:raw', $path or die "Could not create '$path': $!";
	print {$fh} $content;
	close $fh or die "Could not close '$path': $!";
	return $path;
	}

sub slurp ( $path ) {
	open my $fh, '<:raw', $path or die "Could not open '$path': $!";
	local $/;
	return scalar readline $fh;
	}

# write to a new path and return what's there
sub written ( $config ) {
	my $path = "$dir/" . $count++ . '.out';
	$config->write( $path );
	return slurp( $path );
	}

subtest 'no changes gives the same bytes' => sub {
	my @table = (
		[ 'comments and odd spacing', "; c\n\n  a  =  1   ; c\n\t[ s ]\t# h\n\tk=\n\n# end\n\n" ],
		[ 'repeated keys and sections', "a=1\na=2\n[s]\nb=1\n[t]\n[s]\nb=2\n" ],
		[ 'CRLF',                     "a = 1\r\n[s]\r\nb = 2\r\n" ],
		[ 'CR',                       "a = 1\r[s]\rb = 2\r" ],
		[ 'mixed line endings',       "a = 1\r\n[s]\nb = 2\r\r\nc=3\n\r" ],
		[ 'a byte order mark',        "\xEF\xBB\xBFa=1\n" ],
		[ 'only a byte order mark',   "\xEF\xBB\xBF" ],
		[ 'no final line ending',     "[s]\na=1" ],
		[ 'no text',                  '' ],
		[ 'only blank lines',         "\n\n  \n" ],
		);

	foreach my $row ( @table ) {
		my( $label, $text ) = @$row;
		is written( $class->read_file( make_file( $text ) ) ), $text, $label;
		}
	};

subtest 'no changes to UTF-8 gives the same bytes' => sub {
	my $bytes = "; \xE2\x98\xBA\r\n[\xC3\xA9]\n\xF0\x9F\x98\x80 = \xC3\xA9 ; c\r";

	foreach my $row ( [ 'with no byte order mark', $bytes ], [ 'with a byte order mark', "\xEF\xBB\xBF$bytes" ] ) {
		my( $label, $content ) = @$row;
		my $path = make_file( $content );
		my $config = $class->read_file( $path );
		my $text = $config->{text};
		is written( $config ), $content, "read_file $label";
		is $config->{text}, $text, 'the object\'s text is still decoded';
		is written( $config ), $content, 'and a second time';

		foreach my $mode ( '<:raw', '<:raw:utf8', '<:raw:encoding(UTF-8)' ) {
			open my $fh, $mode, $path or die "Could not open '$path': $!";
			is written( $class->read_fh( $fh ) ), $content, "$mode $label";
			}
		}
	};

subtest 'set, write, and read again' => sub {
	my $path = make_file( "[s]\n\xC3\xA9 = 1 ; c\n" );
	my $config = $class->read_file( $path );
	$config->set( 's', "\xE9", "caf\xE9" );
	$config->set( "\x{263A}", 'k', "\xE9" );
	$config->write( $path );

	is slurp( $path ), "[s]\n\xC3\xA9 = caf\xC3\xA9 ; c\n\n[\xE2\x98\xBA]\nk = \xC3\xA9\n", 'the bytes';
	is_deeply $class->read_file( $path )->as_hash,
		{ s => { "\xE9" => "caf\xE9" }, "\x{263A}" => { k => "\xE9" } }, 'the data';
	};

# label, text, the set calls, the output
my @table = (
	[ 'a changed value', "[s]\n  a  =  1  \nb=2\n", [ [ 's', 'a', 'x y' ] ], "[s]\n  a  =  x y  \nb=2\n" ],
	[ 'a value before a comment', "a = 1\t ; c ; d\n", [ [ '.', 'a', 'new' ] ], "a = new\t ; c ; d\n" ],
	[ 'a set to the same value', "a =1 # c\nb =\n", [ [ '.', 'a', '1' ], [ '.', 'b', '' ] ], "a =1 # c\nb =\n" ],
	[ 'a value after an unspaced =', "a =1\n", [ [ '.', 'a', '2' ] ], "a =2\n" ],
	[ 'the last repeated key', "a=1\na=2\n", [ [ '.', 'a', '3' ] ], "a=1\na=3\n" ],
	[ 'an earlier repeated key stays', "a=1\na=2\nb=3\n", [ [ '.', 'b', '4' ] ], "a=1\na=2\nb=4\n" ],
	[ 'comments that look like keys', "; x ; a = 1\n[s] ; a = 2\na=3 ; a = 4\n", [ [ 's', 'a', '5' ] ],
		"; x ; a = 1\n[s] ; a = 2\na=5 ; a = 4\n" ],
	[ 'a changed value and a new key after it', "[s]\r\na = 1 ; c\r\n\r\n; d\r\n", [ [ 's', 'a', '2' ], [ 's', 'b', '3' ] ],
		"[s]\r\na = 2 ; c\r\nb = 3\r\n\r\n; d\r\n" ],
	[ 'a new key after an empty value at the end', 'a=', [ [ '.', 'a', '1' ], [ '.', 'b', '2' ] ], "a=1\nb = 2\n" ],
	[ 'the last key in a repeated section', "[s]\na=1\n[t]\n[s]\na=2\n", [ [ 's', 'a', '3' ] ],
		"[s]\na=1\n[t]\n[s]\na=3\n" ],
	[ 'a key only in the first of a repeated section', "[s]\na=1\n[s]\nb=2\n", [ [ 's', 'a', '3' ] ],
		"[s]\na=3\n[s]\nb=2\n" ],
	[ 'a new key', "[s]\na=1\n\n; about t\n[t]\n", [ [ 's', 'b', '2' ] ], "[s]\na=1\nb = 2\n\n; about t\n[t]\n" ],
	[ 'new keys in sorted order', "[s]\nz=1\n", [ [ 's', 'b', '2' ], [ 's', 'a', '3' ] ],
		"[s]\nz=1\na = 3\nb = 2\n" ],
	[ 'a new key after only a header', "[s] ; h\n; c\n", [ [ 's', 'a', '1' ] ], "[s] ; h\na = 1\n; c\n" ],
	[ 'a new key in a repeated section', "[s]\na=1\n[t]\n[s]\n; c\n", [ [ 's', 'b', '2' ] ],
		"[s]\na=1\n[t]\n[s]\nb = 2\n; c\n" ],
	[ 'a new global key', "; top\ng=1\n# c\n[s]\n", [ [ '.', 'h', '2' ] ], "; top\ng=1\nh = 2\n# c\n[s]\n" ],
	[ 'the first global key', "; top\n[s]\n", [ [ '.', 'b', '2' ], [ '.', 'a', '1' ] ], "a = 1\nb = 2\n; top\n[s]\n" ],
	[ 'the first global key after a byte order mark', "\x{FEFF}[s]\n", [ [ '.', 'a', '1' ] ],
		"\xEF\xBB\xBFa = 1\n[s]\n" ],
	[ 'a global key in an empty file', '', [ [ '.', 'a', '1' ] ], "a = 1\n" ],
	[ 'new sections', "a=1\n", [ [ 'z', 'k', '1' ], [ 'b', 'd', '2' ], [ 'b', 'c', '3' ] ],
		"a=1\n\n[b]\nc = 3\nd = 2\n\n[z]\nk = 1\n" ],
	[ 'a new section after a blank line', "a=1\n\n", [ [ 's', 'k', '1' ] ], "a=1\n\n[s]\nk = 1\n" ],
	[ 'a new section in an empty file', '', [ [ 's', 'k', '1' ] ], "[s]\nk = 1\n" ],
	[ 'a new section after only a byte order mark', "\x{FEFF}", [ [ 's', 'k', '1' ] ], "\xEF\xBB\xBF[s]\nk = 1\n" ],
	[ 'a new section after one blank line', "\n", [ [ 's', 'k', '1' ] ], "\n[s]\nk = 1\n" ],
	[ 'global keys and a section in an empty file', '', [ [ 's', 'k', '1' ], [ '.', 'g', '2' ] ],
		"g = 2\n\n[s]\nk = 1\n" ],
	[ 'CRLF for new lines', "[s]\r\na=1\r\n", [ [ 's', 'b', '2' ], [ 't', 'c', '3' ] ],
		"[s]\r\na=1\r\nb = 2\r\n\r\n[t]\r\nc = 3\r\n" ],
	[ 'CR for new lines', "[s]\ra=1\r", [ [ 's', 'b', '2' ], [ 't', 'c', '3' ] ],
		"[s]\ra=1\rb = 2\r\r[t]\rc = 3\r" ],
	[ 'the first line ending for new lines', "[s]\r\na=1\n", [ [ 's', 'b', '2' ] ], "[s]\r\na=1\nb = 2\r\n" ],
	[ 'a new key when the last line has no ending', "[s]\r\na=1", [ [ 's', 'b', '2' ] ], "[s]\r\na=1\r\nb = 2\r\n" ],
	[ 'a new section when the last line has no ending', "a=1", [ [ 's', 'b', '2' ] ], "a=1\n\n[s]\nb = 2\n" ],
	[ 'a new section after spaces with no ending', "a=1\n  ", [ [ 's', 'b', '2' ] ], "a=1\n  \n[s]\nb = 2\n" ],
	[ 'a new key when there is no line ending', '[s]', [ [ 's', 'b', '2' ] ], "[s]\nb = 2\n" ],
	[ 'a CR before a bare LF line', "[s]\ra=1\n\n[t]\n", [ [ 's', 'b', '2' ] ], "[s]\ra=1\nb = 2\r\n\n[t]\n" ],
	[ 'a new section after a CR with LF lines', "a=1\nb=2\r", [ [ 's', 'k', '1' ] ], "a=1\nb=2\r\r\n[s]\nk = 1\n" ],
	[ 'a value that was empty', "a =\nb=\nc =   \nd = ; c\ne =\t# c\nf= ; c\ng = ;\n",
		[ map [ '.', $_, 'v' ], qw(a b c d e f g) ],
		"a = v\nb=v\nc =   v\nd = v ; c\ne = v\t# c\nf=v ; c\ng = v ;\n" ],
	[ 'a value that becomes empty', "a = 1\nb = 2 ; c\nc=3 # d\n", [ map [ '.', $_, '' ], qw(a b c) ],
		"a = \nb =  ; c\nc= # d\n" ],
	[ 'an empty new value', "[s]\n", [ [ 's', 'a', '' ] ], "[s]\na = \n" ],
	[ 'a value with a marker', "a=1\n", [ [ '.', 'a', '#fff' ] ], "a=#fff\n" ],
	[ 'a header with a marker', "[a ;] ; c\nk=1\n", [ [ 'a ;', 'j', '2' ] ], "[a ;] ; c\nk=1\nj = 2\n" ],
	);

foreach my $row ( @table ) {
	my( $label, $text, $sets, $expected ) = @$row;

	subtest $label => sub {
		my $config = $class->read_string( $text );
		$config->set( @$_ ) foreach @$sets;
		my $data = $config->as_hash;
		my $output = written( $config );
		is $output, $expected, 'the output is right';
		utf8::decode( $output );
		is_deeply $class->read_string( $output )->as_hash, $data, 'it reads back the same';
		};
	}

subtest 'two writes' => sub {
	my $config = $class->read_string( "[s]\na=1 ; c\n" );

	$config->set( 's', 'a', 'longer' );
	$config->set( 's', 'b', '2' );
	is written( $config ), "[s]\na=longer ; c\nb = 2\n", 'the first write';

	$config->set( 's', 'b', '3' );
	$config->set( 't', 'c', '4' );
	is written( $config ), "[s]\na=longer ; c\nb = 3\n\n[t]\nc = 4\n", 'the second write';
	};

subtest 'each write starts from the last one' => sub {
	my $config = $class->read_string( "[s]\n" );
	$config->set( 's', 'b', 1 );
	is written( $config ), "[s]\nb = 1\n", 'the first write';
	$config->set( 's', 'a', 2 );
	is written( $config ), "[s]\nb = 1\na = 2\n", 'the new key follows the earlier one';
	};

subtest 'keeps a file\'s permissions' => sub {
	plan skip_all => 'needs Unix permissions' if $^O eq 'MSWin32';
	my $path = make_file( "a=1\n" );
	chmod 0640, $path or die "Could not change '$path': $!";
	my $config = $class->read_file( $path );
	$config->set( '.', 'a', 2 );
	$config->write( $path );
	is +( stat $path )[2] & 07777, 0640, 'the mode is the same';
	};

subtest 'writes through a symlink' => sub {
	plan skip_all => 'needs symlinks' unless eval { symlink '', ''; 1 };
	my $path = make_file( "a=1\n" );
	my $link = "$dir/link.ini";
	symlink $path, $link or plan skip_all => "could not make a symlink: $!";
	my $config = $class->read_file( $link );
	$config->set( '.', 'a', 2 );
	$config->write( $link );
	ok -l $link, 'it is still a symlink';
	is slurp( $path ), "a=2\n", 'the target has the new text';
	};

package ArrayPath { use overload '""' => sub ( $self, @ ) { $self->[0] }, fallback => 1; }
package ScalarPath { use overload '""' => sub ( $self, @ ) { $$self }, fallback => 1; }

subtest 'writes to a path object' => sub {
	my $config = $class->read_string( "a=1\n" );

	foreach my $row ( [ 'ArrayPath', sub ( $path ) { [ $path ] } ], [ 'ScalarPath', sub ( $path ) { \$path } ] ) {
		my( $name, $make ) = @$row;
		my $path = "$dir/$name.ini";
		$config->write( bless $make->( $path ), $name );
		is slurp( $path ), "a=1\n", $name;
		}

	my $temp = File::Temp->new( DIR => $dir );
	binmode $temp;
	$config->write( $temp );
	close $temp or die "Could not close: $!";
	is slurp( "$temp" ), "a=1\n", 'a File::Temp object is a handle';
	};

sub open_source ( $mode, $path ) {
	open my $fh, $mode, $path or die "Could not open '$path': $!";
	return $fh;
	}

subtest 'text from a UTF-8 handle goes to a path' => sub {
	my $bytes = "name = caf\xC3\xA9\n";
	my $source = make_file( $bytes );

	foreach my $row (
		[ ':encoding(UTF-8)',    sub { open_source( '<:encoding(UTF-8)', $source ) } ],
		[ ':encoding(utf-8)',    sub { open_source( '<:encoding(utf-8)', $source ) } ],
		[ ':encoding(utf8)',     sub { open_source( '<:encoding(utf8)', $source ) } ],
		[ ':encoding(UTF_8)',    sub { open_source( '<:encoding(UTF_8)', $source ) } ],
		[ ':utf8',               sub { open_source( '<:utf8', $source ) } ],
		[ ':encoding and crlf',  sub { open_source( '<:encoding(UTF-8):crlf', $source ) } ],
		[ 'an IO reference',     sub { *{ open_source( '<:utf8', $source ) }{IO} } ],
		[ 'an IO::File object',  sub { IO::File->new( $source, '<:utf8' ) } ],
		[ 'a glob',              sub { open DECODED_GLOB, '<:utf8', $source or die; *DECODED_GLOB } ],
		[ 'an in-memory handle', sub { open my $fh, '<:encoding(UTF-8)', \$bytes or die; $fh } ],
		) {
		my( $label, $open ) = @$row;
		is written( $class->read_fh( $open->() ) ), $bytes, $label;
		}
	close DECODED_GLOB;  # Windows can't remove an open file
	};

subtest 'text read through another layer goes to a path as UTF-8' => sub {
	my $source = make_file( "name = caf\xE9 \x80\n" );
	my $config = $class->read_fh( open_source( '<:encoding(cp1252)', $source ) );
	$config->write( $source );

	is slurp( $source ), "name = caf\xC3\xA9 \xE2\x82\xAC\n", 'the file is UTF-8';
	is_deeply $class->read_file( $source )->as_hash, { '.' => { name => "caf\xE9 \x{20AC}" } },
		'it reads back the same';
	};

subtest 'writes to each kind of handle' => sub {
	my $config = $class->read_string( "a = \xE9\x{20AC}\n" );
	my $utf8   = "a = \xC3\xA9\xE2\x82\xAC\n";

	# what a handle with no layer of its own does with a newline
	my $plain = make_file( '' );
	my $newline = open_source( '>', $plain );
	print {$newline} "\n";
	close $newline or die "Could not close '$plain': $!";
	$newline = slurp( $plain );

	foreach my $row (
		[ '>',                       $utf8 =~ s/\n/$newline/r ],
		[ '>:raw',                   $utf8 ],
		[ '>:crlf',                  $utf8 =~ s/\n/\r\n/r ],
		[ '>:raw:utf8',              $utf8 ],
		[ '>:raw:utf8:bytes',        $utf8 ],
		[ '>:raw:encoding(UTF-8)',   $utf8 ],
		[ '>:raw:encoding(cp1252)',  "a = \xE9\x80\n" ],
		) {
		my( $mode, $expected ) = @$row;
		my $path = make_file( '' );
		my $fh = open_source( $mode, $path );
		$config->write( $fh );
		close $fh or die "Could not close '$path': $!";
		is slurp( $path ), $expected, $mode;
		}

	my $memory = '';
	open my $fh, '>', \$memory or die "Could not open the string: $!";
	$config->write( *{$fh}{IO} );
	close $fh;
	is $memory, $utf8, 'an in-memory IO reference';
	};

package TiedOutput {
	sub TIEHANDLE ( $class, $output ) { return bless \$output, $class }
	sub PRINT ( $self, @text ) { $$$self .= join '', @text; return 1 }
	}

subtest 'writes bytes to a tied handle' => sub {
	my $config = $class->read_string( "a = \xE9\n" );

	my $output = '';
	tie *OUT, 'TiedOutput', \$output;
	$config->write( \*OUT );
	untie *OUT;
	is $output, "a = \xC3\xA9\n", 'UTF-8';

	open OUT_OPEN, '>:utf8', make_file( '' ) or die "Could not open: $!";
	$output = '';
	tie *OUT_OPEN, 'TiedOutput', \$output;
	$config->write( \*OUT_OPEN );
	untie *OUT_OPEN;
	close OUT_OPEN;
	is $output, "a = \xC3\xA9\n", 'tied over a handle that encodes';
	};

subtest 'a blank line after a byte order mark is enough' => sub {
	my $config = $class->read_string( "\x{FEFF}\n" );
	$config->set( 's', 'k', 1 );
	open my $fh, '>:encoding(UTF-8)', \my $output or die "Could not open the string: $!";
	$config->write( $fh );
	close $fh;
	is $output, "\xEF\xBB\xBF\n[s]\nk = 1\n", 'one blank line';
	};

subtest 'writes to a handle' => sub {
	my $config = $class->read_string( "a=1\n" );
	my $path = "$dir/handle.out";
	open my $fh, '>:raw', $path or die "Could not open '$path': $!";
	print {$fh} "; before\n";
	$config->write( $fh );
	print {$fh} "; after\n";
	ok close $fh, 'the handle stays open';
	is slurp( $path ), "; before\na=1\n; after\n", 'it writes at the current position';

	my $object = IO::File->new( "$dir/object.out", '>:raw' ) or die "Could not open: $!";
	$config->write( $object );
	$object->close;
	is slurp( "$dir/object.out" ), "a=1\n", 'an IO::File object';

	my $memory = '';
	open GLOB_HANDLE, '>', \$memory or die "Could not open the string: $!";
	$config->write( *GLOB_HANDLE );
	close GLOB_HANDLE;
	is $memory, "a=1\n", 'a glob';
	};

subtest 'writes decoded text to a handle' => sub {
	my $path = make_file( "\xEF\xBB\xBF; \xE2\x98\xBA\n\xC3\xA9 = \xC3\xA9 ; c\n" );
	open my $in, '<:raw:encoding(UTF-8)', $path or die "Could not open '$path': $!";
	my $config = $class->read_fh( $in );
	$config->set( '.', "\xE9", "\x{263A}" );

	open my $out, '>:raw:encoding(UTF-8)', "$dir/decoded.out" or die "Could not open: $!";
	$config->write( $out );
	ok close $out, 'the handle stays open';
	is slurp( "$dir/decoded.out" ), "\xEF\xBB\xBF; \xE2\x98\xBA\n\xC3\xA9 = \xE2\x98\xBA ; c\n",
		'the bytes are right';
	};

subtest 'how perl stores a string doesn\'t matter' => sub {
	my $text = "a=\xE9\n";
	is written( $class->read_string( $text ) ), "a=\xC3\xA9\n", 'downgraded';
	utf8::upgrade( $text );
	is written( $class->read_string( $text ) ), "a=\xC3\xA9\n", 'upgraded';
	};

subtest 'write returns true' => sub {
	my $config = $class->read_string( "a=1\n" );
	my $memory = '';
	open my $fh, '>:raw', \$memory or die "Could not open the string: $!";

	is_deeply [ $config->write( "$dir/true.out" ) ], [ 1 ], 'to a path';
	is_deeply [ $config->write( $fh ) ], [ 1 ], 'to a handle';
	ok eval { $config->write( "$dir/true.out" ) or die "it returned false\n"; 1 }, 'write or die'
		or diag $@;
	};

subtest 'no file name' => sub {
	my $config = $class->read_string( "a=1\n" );

	foreach my $row ( [ 'undef', undef ], [ 'an empty string', '' ] ) {
		my( $label, $path ) = @$row;
		my $line = __LINE__ + 1;
		ok ! eval { $config->write( $path ); 1 }, "write dies for $label";
		like $@, qr/\ANo file name at \Q$0\E line $line\b/, 'the message says there is no name';
		}

	my $line = __LINE__ + 1;
	ok ! eval { $config->write; 1 }, 'write dies with no argument';
	like $@, qr/\ANo file name at \Q$0\E line $line\b/, 'the message says there is no name';
	};

subtest 'not an open filehandle' => sub {
	my $config = $class->read_string( "a=1\n" );
	open my $closed, '<', $0 or die "Could not open '$0': $!";
	close $closed;
	open CLOSED_GLOB, '<', $0 or die "Could not open '$0': $!";
	close CLOSED_GLOB;
	my $string = '';

	foreach my $row (
		[ 'a closed handle', $closed ], [ 'a closed glob', *CLOSED_GLOB ],
		[ 'a string reference', \$string ], [ 'an array reference', [] ],
		) {
		my( $label, $target ) = @$row;
		my $line = __LINE__ + 1;
		ok ! eval { $config->write( $target ); 1 }, "write dies for $label";
		like $@, qr/\ANot an open filehandle at \Q$0\E line $line\b/, 'the message says so';
		}
	};

subtest 'can\'t open' => sub {
	my $config = $class->read_string( "a=1\n" );
	my $reason = do { local $!; open my $fh, '>', $dir; "$!" };
	my $line = __LINE__ + 1;
	ok ! eval { $config->write( $dir ); 1 }, 'write dies for a directory';
	like $@, qr/\ACould not open '\Q$dir\E': \Q$reason\E at \Q$0\E line $line\b/, 'the message says why';
	};

subtest 'can\'t print' => sub {
	my $config = $class->read_string( "a=1\n" );
	open my $fh, '<', $0 or die "Could not open '$0': $!";

	local $SIG{__WARN__} = sub {};  # perl warns about the read-only handle
	my $line = __LINE__ + 1;
	ok ! eval { $config->write( $fh ); 1 }, 'write dies';
	like $@, qr/\ACould not write the filehandle: .+ at \Q$0\E line $line\b/, 'the message says why';
	};

subtest 'can\'t close' => sub {
	plan skip_all => 'needs /dev/full' unless -c '/dev/full';
	my $config = $class->read_string( "a=1\n" );
	my $line = __LINE__ + 1;
	ok ! eval { $config->write( '/dev/full' ); 1 }, 'write dies';
	like $@, qr/\ACould not write '\/dev\/full': .+ at \Q$0\E line $line\b/, 'the message says why';
	};

subtest 'wide characters to a path' => sub {
	my $path = make_file( "old\n" );
	my $config = $class->read_string( "a=1\n" );
	$config->set( '.', 'a', "\x{263A}" );
	$config->write( $path );
	is slurp( $path ), "a=\xE2\x98\xBA\n", 'they\'re encoded';
	};

subtest 'data that would not read back' => sub {
	my $path = make_file( "old\n" );

	# changing a section object's hash isn't supported, but it gets past set
	foreach my $row (
		[ 'a newline that adds a key',   sub ( $s ) { $s->{a} = "1\nb = 2" } ],
		[ 'a newline that adds a section', sub ( $s ) { $s->{a} = "1\n[t]" } ],
		[ 'a comment in a value',        sub ( $s ) { $s->{a} = '1 ; c' } ],
		[ 'a deleted key',               sub ( $s ) { delete $s->{a} } ],
		[ 'a different key',             sub ( $s ) { delete $s->{a}; $s->{b} = '1' } ],
		[ 'a reference',                 sub ( $s ) { $s->{a} = [] } ],
		) {
		my( $label, $change ) = @$row;
		my $config = $class->read_string( "[s]\na=1\n" );
		$change->( $config->section( 's' ) );
		local $SIG{__WARN__} = sub {};  # a deleted key has no value to compare

		my $line = __LINE__ + 1;
		ok ! eval { $config->write( $path ); 1 }, "write dies for $label";
		like $@, qr/\ACould not write '\Q$path\E': it would not read back the same at \Q$0\E line $line\b/,
			'the message says why';
		is slurp( $path ), "old\n", 'the file keeps its old contents';
		}
	};

subtest 'leaves the caller\'s variables alone' => sub {
	my $config = $class->read_string( "a=1\n[s]\n" );
	$config->set( 's', 'b', 2 );
	my $path = "$dir/variables.out";
	open my $fh, '>:raw', "$dir/variables_handle.out" or die "Could not open: $!";

	{
	local $/ = \1;
	local $, = ',';
	local $\ = '!';

	$@ = "keep\n";
	$! = 1;
	$config->write( $path );
	$config->write( $fh );
	my @after = ( $@, $! + 0, ${$/}, $,, $\ );
	is_deeply \@after, [ "keep\n", 1, 1, ',', '!' ], 'nothing changed';

	$! = 1;
	my $lived = eval { $config->write( $dir ); 1 };
	my $after = $! + 0;
	is $after, 1, 'after write dies';
	}

	close $fh;
	is slurp( $path ), "a=1\n[s]\nb = 2\n", 'they don\'t change the output';
	is slurp( "$dir/variables_handle.out" ), "a=1\n[s]\nb = 2\n", 'nor the output to a handle';
	};

subtest 'reading a handle leaves $@ alone' => sub {
	open my $fh, '<', make_file( "a=1\n" ) or die "Could not open: $!";
	$@ = "keep\n";
	$class->read_fh( $fh );
	is $@, "keep\n", '$@ is unchanged';
	};

subtest 'a __DIE__ hook sees only the real error' => sub {
	my $config = $class->read_string( "[s]\na=1\n" );
	$config->section( 's' )->{a} = "1\n[";

	my @seen;
	local $SIG{__DIE__} = sub { push @seen, @_ };
	ok ! eval { $config->write( "$dir/hook.out" ); 1 }, 'write dies';
	is_deeply \@seen, [ $@ ], 'the hook ran once, with the error';
	};

subtest 'the first write in a process' => sub {
	my $lib = $INC{'LinguINI.pm'} =~ s/LinguINI\.pm\z//r;
	my $script = make_file( <<~'PERL' );
		use v5.36;
		use LinguINI;
		my $config = LinguINI->read_string( "a=1\n" );
		my $before = exists $INC{'LinguINI/Writer.pm'} ? 'loaded' : 'not loaded';
		$@ = "keep";
		$! = 1;
		$config->write( $ARGV[0] );
		my @after = ( $! + 0, $@ );
		my $now = exists $INC{'LinguINI/Writer.pm'} ? 'loaded' : 'not loaded';
		print join ',', $before, $now, @after;
		PERL

	open my $out, '-|', $^X, "-I$lib", $script, "$dir/first.out" or die "Could not run perl: $!";
	is scalar readline( $out ), 'not loaded,loaded,1,keep', '$! and $@ are unchanged';
	ok close $out, 'the process worked';
	};

subtest 'every kind of syntax' => sub {
	my @texts = (
		"a=1\n[s]\nb=2\n", "[s]\nb=2\n", "a=1\n[_]\na=2\n", "  [ s t ] \t\n\t a b \t=  c d \t\n", "a=1\xA0\n",
		"a=\nb = \n", "[0]\n0=0\n", "a=b=c\n", "; x=1\n  # y=2 ; z\na=1\n", "[s] ; c\n[t];c\n[u] # c\n",
		"a=1 ; c\nb=2\t#\tc\nc=3 ;\nd = ; c\n", "a = #fff\nb=http://h/#f\nc=x;y\nd=1 ;c\ne=; x\n",
		qq(a="x\\n"\n), "a[]=1\n", "a=1\na=2\n", "[s]\na=1\n[t]\n[s]\nb=2\n", "[s]\na=1\nA=2\n[S]\n",
		"[s]\r\na=1\nb=2\r\r\nc=3", "\x{FEFF}[s]\na=\xE9\n", "\x{FEFF}a=\x{263A}\n", "[.a]\n[a.]\n[..]\n",
		'', "\n \t\n\n",
		);

	foreach my $text ( @texts ) {
		my $config = $class->read_string( $text );
		my $data = $config->as_hash;
		foreach my $name ( sort keys %$data ) {
			$config->set( $name, $_, 'changed' ) foreach sort keys $data->{$name}->%*;
			$config->set( $name, 'added', 'new' );
			}
		$config->set( '.', 'global', 'g' );
		$config->set( 'another', 'key', '' );

		open my $fh, '>', \my $output or die "Could not open the string: $!";
		$config->write( $fh );
		close $fh;
		utf8::decode( $output );

		is_deeply $class->read_string( $output )->as_hash, $config->as_hash,
			'it reads back the same: ' . $text =~ s/([^ -~])/sprintf '\\x{%X}', ord $1/ger;
		}
	};

# the bytes that write gives a handle
sub output_of ( $config ) {
	my $output = '';
	open my $fh, '>:raw', \$output or die "Could not open the string: $!";
	$config->write( $fh );
	close $fh;
	return $output;
	}

subtest 'random texts' => sub {
	my @pieces = (
		'a', 'A', 'b', ' ', ' ', "\t", '=', '=', ';', '#', '[', ']', '.', '"', "\n", "\n", "\n", "\r", "\r\n",
		"k=v\n", "[s]\n", ' ; ', "\xE9", "\x{263A}", "\x{FEFF}", "\xA0",
		);
	my @names  = ( '.', 'a', 'b', 's', "\xE9" );
	my @values = ( '', '1', 'x y', '#fff', 'a;b', "\x{263A}" );
	srand 1;

	my( $good, @differ ) = ( 0 );
	while( $good < 2_000 ) {
		my $text = join '', map $pieces[ rand @pieces ], 1 .. rand 16;
		my $config = eval { $class->read_string( $text ) } or next;
		$good++;

		my $unchanged = $text;
		utf8::encode( $unchanged );
		push( @differ, [ 'no changes', $text ] ), next unless output_of( $config ) eq $unchanged;

		foreach ( 1 .. 1 + rand 4 ) {
			# change a key that's there, or set one that may not be. A file can have
			# keys that set refuses: one that starts with a byte order mark, after
			# the first line, and one that ends with " ;", before an "=".
			my $data = $config->as_hash;
			my @there = map { my $s = $_; map [ $s, $_ ], grep ! /\A\x{FEFF}|[ \t][;#]\z/, sort keys $data->{$s}->%* }
				sort keys %$data;
			my( $section, $key ) = @there && rand 2 < 1 ? $there[ rand @there ]->@*
				: ( $names[ rand @names ], $names[ 1 + rand( @names - 1 ) ] );
			$config->set( $section, $key, $values[ rand @values ] );
			}

		my $output = output_of( $config );
		my $decoded = $output;
		utf8::decode( $decoded );
		my $read = $class->read_string( $decoded )->as_hash;
		push( @differ, [ 'read back', $text ] ), next
			unless eq_hash( $read, $config->as_hash );
		push @differ, [ 'second write', $text ] unless output_of( $config ) eq $output;
		}

	is_deeply \@differ, [], 'no text differs';
	};

subtest 'long lines' => sub {
	my $n = 50_000;

	foreach my $row (
		[ 'spaces before a value', 'a=' . ' ' x $n . 'b' ],
		[ 'spaces after a value',  'a=b' . ' ' x $n ],
		[ 'many comment markers',  'a=b' . ' ;x' x $n ],
		[ 'spaces in a header',    '[' . ' ' x $n . 'a' . ' ' x $n . ']' ],
		[ 'a name with spaces',    '[' . 'a ' x $n . 'a]' ],
		[ 'many sections',         join '', map "[$_]\n", 1 .. $n ],
		[ 'many blank lines',      " \n" x ( 2 * $n ) ],
		[ 'many comments',         "; c\n" x ( 2 * $n ) ],
		) {
		my( $label, $text ) = @$row;
		# then with a wide character, so that perl keeps the text as UTF-8
		foreach my $case ( [ $label, $text ], [ "decoded $label", "; \x{263A}\n$text" ] ) {
			my $config = $class->read_string( $case->[1] );
			$config->set( "new $_", 'a', "\xE9" ) foreach 1 .. 100;
			my $start = time;
			written( $config );
			cmp_ok time - $start, '<', 2, "writing $case->[0] finishes quickly";
			}
		}
	};

subtest 'many changes to decoded text' => sub {
	my $n = 25_000;

	foreach my $row (
		[ 'changed values', join( '', map "k$_ = \x{263A}\n", 1 .. $n ), sub ( $i ) { '.', "k$i", 'new' } ],
		[ 'new keys',       join( '', map "[s$_]\na=\x{263A}\n", 1 .. $n ), sub ( $i ) { "s$i", 'b', 'new' } ],
		) {
		my( $label, $text, $change ) = @$row;
		my $config = $class->read_string( $text );
		$config->set( $change->( $_ ) ) foreach 1 .. $n;
		open my $fh, '>:encoding(UTF-8)', \my $output or die "Could not open the string: $!";
		my $start = time;
		$config->write( $fh );
		cmp_ok time - $start, '<', 2, "writing $label finishes quickly";
		}
	};

is_deeply \@warnings, [], 'there are no warnings';

done_testing();
