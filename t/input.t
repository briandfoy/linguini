use v5.36;

use Test::More;

use Errno qw(EAGAIN);
use File::Temp qw(tempdir);
use IO::File;

use LinguINI;

my @warnings;
local $SIG{__WARN__} = sub { push @warnings, @_ };

my $class = 'LinguINI';
my $dir   = tempdir( CLEANUP => 1 );

sub make_file( $name, $content ) {
	my $path = "$dir/$name";
	open my $fh, '>', $path or die "Could not create '$path': $!";
	binmode $fh;
	print {$fh} $content;
	close $fh or die "Could not close '$path': $!";
	return $path;
	}

sub open_file( $path, $mode = '<' ) {
	open my $fh, $mode, $path or die "Could not open '$path': $!";
	return $fh;
	}

# a pipe that doesn't block, so reading past what's in it fails
sub make_pipe( $content ) {
	pipe my $reader, my $writer or die "Could not make a pipe: $!";
	$reader->blocking( 0 );
	syswrite $writer, $content;
	return ( $reader, $writer );
	}

# a handle with no file, whose good read leaves $! set
package TiedHandle {
	sub TIEHANDLE( $class, $text ) { return bless \$text, $class }
	sub READLINE( $self ) {
		-e '/no/such/file';
		return $$self;
		}
	}

subtest 'reads a file' => sub {
	my $path = make_file( 'plain.ini', "a=1\r\n[s]\r\nb=2\r\n" );
	is_deeply $class->read_file( $path )->as_hash, { '.' => { a => 1 }, s => { b => 2 } },
		'the config is right';
	};

subtest 'reads bytes' => sub {
	my $path  = make_file( 'bytes.ini', "a=\xC3\xA9\n" );
	my $value = $class->read_file( $path )->global( 'a' );
	is $value, "\xC3\xA9", 'the value is the bytes in the file';
	is length $value, 2, 'the value has two characters';
	};

subtest 'reads decoded text' => sub {
	my $path  = make_file( 'decoded.ini', "a=\xC3\xA9\n" );
	my $fh    = open_file( $path, '<:encoding(UTF-8)' );
	my $value = $class->read_handle( $fh )->global( 'a' );
	is $value, "\xE9", 'the value is decoded';
	is length $value, 1, 'the value has one character';
	};

subtest 'reads from the current line' => sub {
	my $fh = open_file( make_file( 'current.ini', "a=1\nb=2\n" ) );
	my $first = <$fh>;
	is_deeply $class->read_handle( $fh )->as_hash, { '.' => { b => 2 } },
		'only the rest of the file is read';
	};

subtest 'leaves the handle open' => sub {
	my $fh = open_file( make_file( 'open.ini', "a=1\n" ) );
	$class->read_handle( $fh );
	ok close $fh, 'the caller can still close it';
	};

subtest 'reads other kinds of handles' => sub {
	my $content  = "a=1\n";
	my $path     = make_file( 'kinds.ini', $content );
	my $expected = { '.' => { a => 1 } };

	my $object = IO::File->new( $path, 'r' ) or die "Could not open '$path': $!";
	is_deeply $class->read_handle( $object )->as_hash, $expected, 'an IO::File object';

	open GLOB_HANDLE, '<', $path or die "Could not open '$path': $!";
	is_deeply $class->read_handle( *GLOB_HANDLE )->as_hash, $expected, 'a glob';
	close GLOB_HANDLE;

	open my $memory, '<', \$content or die "Could not open the string: $!";
	is_deeply $class->read_handle( $memory )->as_hash, $expected, 'an in-memory handle';
	};

subtest 'allows empty input' => sub {
	my $path = make_file( 'empty.ini', '' );
	is_deeply $class->read_file( $path )->as_hash, {}, 'an empty file';
	is_deeply $class->read_handle( open_file( $path ) )->as_hash, {}, 'a handle to an empty file';

	my $fh = open_file( make_file( 'finished.ini', "a=1\n" ) );
	my @lines = <$fh>;
	is_deeply $class->read_handle( $fh )->as_hash, {}, 'a handle already read to the end';
	is_deeply $class->read_handle( $fh )->as_hash, {}, 'the same handle again';
	};

subtest 'ignores the caller\'s $/' => sub {
	my $path     = make_file( 'separator.ini', "a=1\n\n[s]\nb=2\n" );
	my $expected = { '.' => { a => 1 }, s => { b => 2 } };

	foreach my $row ( [ 'paragraph mode', '' ], [ 'one-byte records', \1 ] ) {
		my( $label, $separator ) = @$row;
		local $/ = $separator;

		is_deeply $class->read_file( $path )->as_hash, $expected, "read_file in $label";
		is_deeply $class->read_handle( open_file( $path ) )->as_hash, $expected, "read_handle in $label";
		is $/, $separator, "\$/ is unchanged after $label";
		}
	};

subtest 'leaves the caller\'s $! alone' => sub {
	my $path = make_file( 'errno.ini', "a=1\n" );

	$! = 1;
	$class->read_file( $path );
	is $! + 0, 1, 'after read_file';

	my $fh = open_file( $path );
	$! = 1;
	$class->read_handle( $fh );
	is $! + 0, 1, 'after read_handle';

	# $! + 0 is read at once, since the test functions can change $!
	$! = 1;
	my $lived = eval { $class->read_file( "$dir/missing.ini" ); 1 };
	my $after = $! + 0;
	ok ! $lived, 'read_file dies';
	is $after, 1, 'after read_file dies';

	my $write_only = open_file( $path, '>>' );
	$! = 1;
	$lived = eval { $class->read_handle( $write_only ); 1 };
	$after = $! + 0;
	close $write_only;  # fails after the bad read, and would warn if left to perl
	ok ! $lived, 'read_handle dies';
	is $after, 1, 'after read_handle dies';
	};

subtest 'names the file in errors' => sub {
	my $path = make_file( 'broken.ini', "a=1\nabc\n" );
	my $line = __LINE__ + 1;
	ok ! eval { $class->read_file( $path ); 1 }, 'read_file dies';
	like $@, qr/\ASyntax error at line 2 of \Q$path\E: 'abc' at \Q$0\E line $line\b/,
		'the message names the file and the caller';
	};

subtest 'names the handle in errors' => sub {
	my $fh = open_file( make_file( 'broken_handle.ini', "a=1\nabc\n" ) );
	my $line = __LINE__ + 1;
	ok ! eval { $class->read_handle( $fh ); 1 }, 'read_handle dies';
	like $@, qr/\ASyntax error at line 2 of the filehandle: 'abc' at \Q$0\E line $line\b/,
		'the message names the handle and the caller';
	};

subtest 'can\'t open' => sub {
	my $path = "$dir/missing.ini";
	my $reason = do { local $!; open my $fh, '<', $path; "$!" };
	my $line = __LINE__ + 1;
	ok ! eval { $class->read_file( $path ); 1 }, 'read_file dies';
	like $@, qr/\ACould not open '\Q$path\E': \Q$reason\E at \Q$0\E line $line\b/,
		'the message says why';
	};

subtest 'can\'t read' => sub {
	my $line = __LINE__ + 1;
	ok ! eval { $class->read_file( $dir ); 1 }, 'read_file dies for a directory';
	like $@, qr/\ACould not (?:open|read) '\Q$dir\E': .+ at \Q$0\E line $line\b/,
		'the message names the path and the caller';

	my $path = make_file( 'write_only.ini', '' );
	my $fh   = open_file( $path, '>>' );
	$line = __LINE__ + 1;
	ok ! eval { $class->read_handle( $fh ); 1 }, 'read_handle dies for a write-only handle';
	like $@, qr/\ACould not read the filehandle: .+ at \Q$0\E line $line\b/,
		'the message names the handle and the caller';
	close $fh;  # fails after the bad read, and would warn if left to perl
	};

subtest 'a read that fails part way' => sub {
	plan skip_all => 'needs a non-blocking pipe' if $^O eq 'MSWin32';

	my $reason = do { local $! = EAGAIN; "$!" };

	my @rows = (
		[ 'bytes',        "a=1\nb=", ':raw' ],
		[ 'decoded text', "a=1\nb=", ':encoding(UTF-8)' ],
		[ 'no data',      '',        ':raw' ],
		);

	foreach my $row ( @rows ) {
		my( $label, $content, $layer ) = @$row;
		my( $reader, $writer ) = make_pipe( $content );
		binmode $reader, $layer;

		my $line = __LINE__ + 1;
		ok ! eval { $class->read_handle( $reader ); 1 }, "read_handle dies with $label";
		like $@, qr/\ACould not read the filehandle: \Q$reason\E at \Q$0\E line $line\b/,
			'the message says why';
		}

	my( $reader, $writer ) = make_pipe( "a=1\nb=" );
	my $line = __LINE__ + 1;
	ok ! eval { $class->read_handle( *$reader ); 1 }, 'read_handle dies for a glob';
	like $@, qr/\ACould not read the filehandle: \Q$reason\E at \Q$0\E line $line\b/,
		'the message says why';

	SKIP: {
		# elsewhere, opening this path may give a handle that blocks
		skip '/dev/fd shares the non-blocking mode only on darwin', 2 unless $^O eq 'darwin';

		my( $reader, $writer ) = make_pipe( "a=1\nb=" );
		my $path = '/dev/fd/' . fileno $reader;
		my $line = __LINE__ + 1;
		ok ! eval { $class->read_file( $path ); 1 }, 'read_file dies';
		like $@, qr/\ACould not read '\Q$path\E': \Q$reason\E at \Q$0\E line $line\b/,
			'the message names the path';
		}
	};

subtest 'reads a whole pipe' => sub {
	my( $reader, $writer ) = make_pipe( "a=1\nb=2\n" );
	close $writer;
	is_deeply $class->read_handle( $reader )->as_hash, { '.' => { a => 1, b => 2 } },
		'the config is right';
	};

subtest 'reads a tied handle that leaves $! set' => sub {
	tie *TIED, 'TiedHandle', "a=1\n";
	my $config = eval { $class->read_handle( \*TIED ) };
	is $@, '', 'read_handle lives';
	is_deeply eval { $config->as_hash }, { '.' => { a => 1 } }, 'the config is right';
	untie *TIED;
	};

subtest 'no file name' => sub {
	foreach my $row ( [ 'undef', undef ], [ 'an empty string', '' ] ) {
		my( $label, $path ) = @$row;
		my $line = __LINE__ + 1;
		ok ! eval { $class->read_file( $path ); 1 }, "read_file dies for $label";
		like $@, qr/\ANo file name at \Q$0\E line $line\b/, 'the message says there is no name';
		}

	my $line = __LINE__ + 1;
	ok ! eval { $class->read_file(); 1 }, 'read_file dies with no argument';
	like $@, qr/\ANo file name at \Q$0\E line $line\b/, 'the message says there is no name';
	};

subtest 'not a handle' => sub {
	my $closed = open_file( make_file( 'closed.ini', '' ) );
	close $closed;

	foreach my $row ( [ 'a file name', 'app.ini' ], [ 'undef', undef ], [ 'a closed handle', $closed ] ) {
		my( $label, $fh ) = @$row;
		my $line = __LINE__ + 1;
		ok ! eval { $class->read_handle( $fh ); 1 }, "read_handle dies for $label";
		like $@, qr/\ANot an open filehandle at \Q$0\E line $line\b/, 'the message says so';
		}

	my $line = __LINE__ + 1;
	ok ! eval { $class->read_handle(); 1 }, 'read_handle dies with no argument';
	like $@, qr/\ANot an open filehandle at \Q$0\E line $line\b/, 'the message says so';
	};

is_deeply \@warnings, [], 'there are no warnings';

done_testing();
