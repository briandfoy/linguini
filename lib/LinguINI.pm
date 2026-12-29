package LinguINI;
use v5.36;

our $VERSION = '0.001_01';

sub GLOBAL :prototype() { '.' }

=encoding utf8

=head1 NAME

LinguINI - A lean INI file reader and writer

=head1 SYNOPSIS

	use LinguINI;

	my $config = LinguINI->read_file( 'app.ini' );

	# or from a string, or from an open filehandle
	my $from_string = LinguINI->read_string( $text );
	my $from_handle = LinguINI->read_fh( $fh );

	my $name = $config->global( 'name' );  # global key
	my $port = $config->get( 'server', 'port' );
	my $same = $config->section( 'server' )->get( 'port' );

	my $hash = $config->as_hash;           # a plain hash of hashes

	$config->set( 'server', 'port', 8080 );
	$config->section( 'server' )->set( 'host', 'example.com' );
	$config->write( 'app.ini' );           # only the data, no comments

=head1 DESCRIPTION

LinguINI reads INI files. It's meant to be small and fast, and it uses
only modules that come with Perl. It needs Perl v5.36 or later.

LinguINI reads and writes only UTF-8. For anything else, convert the text
yourself, before you read it and after you write it. Every section name,
key, and value that you get is a decoded Perl string. See L</ENCODINGS>.

A file like this:

	name = example

	[server]
	port = 8080

gives you an object that gets each part:

	$config->global( 'name' );           # 'example'
	$config->get( 'server', 'port' );    # '8080'
	$config->sections;                   # ( 'server' )

Keys that come before any section are global. They're in the section
named C<.>, which is the value of C<GLOBAL>. No section in a file can
use that name.

The C<as_hash> method gives you the same data as a plain hash of hashes:

	{
	'.'    => { name => 'example' },
	server => { port => '8080' },
	}

The C<.> entry is there only if the file has global keys.

You can change the object with C<set> and save it with C<write>. The
object has only the data and the order of the sections, so if you write
over the file that you read, you lose its comments.

LinguINI has no options, and it doesn't delete keys or sections, list
them in the file's order, interpolate values, include other files, read
here-documents, continue lines, or give values types.

=head1 METHODS

=head2 Reading

These three are class methods. Each one returns an object. Input with
no sections or keys gives an object with nothing in it.

They never guess. They die on the first line they can't parse, with the
line number, the source, and the text of that line, and the message
points at your line that called the method:

	Syntax error at line 12 of app.ini: 'abc' at script.pl line 8.

The source is the file name, C<the filehandle>, or C<the string>. The
quoted text is the line after LinguINI has removed any comment.

A message can have characters from the file in it, so printing one needs
an encoding layer on the handle. A file name in a message stays as you
gave it, so a name with non-ASCII bytes can look garbled when you print it
through that layer.

=over 4

=item read_file( $path )

Reads the file at C<$path>, which has to be UTF-8, and returns its
object. The section names, keys, and values are decoded strings. As for
C<write>, C<$path> can also be an object that stringifies to a path.

It dies if there's no file name (C<$path> is undefined or empty), if it
can't open or read the file, or if the file isn't UTF-8. The message
names the file, and has the system's reason if the system gave one. If a
read fails partway, it dies, and never parses just the part it got.

=cut

sub read_file ( $class, $path = undef ) {
	_croak( 'No file name' ) unless defined $path and length $path;

	local $!;
	open my $fh, '<:raw', $path or _croak( "Could not open '$path': $!" );
	return $class->read_fh( $fh, $path );
	}

=item read_fh( $fh )

Reads from the current position of C<$fh> to the end, returns the
object, and leaves the handle open. It takes any open filehandle, including an
L<IO::File> object, a glob such as C<*STDIN>, and a tied handle. A tied
handle gets one C<READLINE> call with C<$/> undefined, and has to return
all of its text then. Your own setting of C<$/> doesn't matter.

Line numbers in errors count from where the reading started.

The handle has to give UTF-8 bytes. LinguINI decodes them, so open the
file without a layer that decodes, such as C<:utf8> or
C<:encoding(UTF-8)>. If you have text that's already decoded, use
C<read_string>.

It dies if C<$fh> isn't an open filehandle (a file name isn't one), if
reading fails, or if what it reads isn't UTF-8 bytes. The message has the
system's reason if the system gave one. If a read fails partway, it dies,
and never parses just the part it got.

=cut

# Only read_file gives a path, which is for the messages. It has just opened
# the handle, so there's no need to load Scalar::Util to check it.
sub read_fh ( $class, $fh = undef, $path = undef ) {
	local( $!, $@, $/ );
	state $rc = require Scalar::Util unless defined $path;
	_croak( 'Not an open filehandle' )
		unless defined $path or defined Scalar::Util::openhandle( $fh );

	my $name = defined $path ? "'$path'" : 'the filehandle';
	$! = 0;
	my $text = readline $fh;
	my $error = $!;  # calling a method on the handle can change it
	# a good read can set $! too
	_croak( "Could not read $name: $error" ) if $error and ( ! defined $text or $fh->error > 0 );
	$text //= '';
	utf8::decode( $text ) or _croak( "Could not read $name: it isn't UTF-8 bytes" );
	return $class->_parse( $text, $path // $name );
	}

=item read_string( $text )

Parses C<$text> and returns its object. Your string doesn't change.

C<$text> is decoded text: each character is a character, not a byte of
some encoding. LinguINI can't tell the two apart, so if you give it UTF-8
bytes, you get the bytes back as your strings, and C<write> encodes them
a second time.

It dies if C<$text> is undefined.

=cut

sub read_string ( $class, $text = undef ) {
	_croak( 'No text to parse' ) unless defined $text;
	return $class->_parse( $text, 'the string' );
	}

# the object's hash: the data, and the section names in the text's order
sub _parse ( $class, $text, $source ) {
	$text =~ s/\A\x{FEFF}//;
	$text =~ s/\r\n?/\n/g if index( $text, "\r" ) >= 0;

	# Remove the comments after values. First, in a value in quotes, put a \r
	# before what looks like a comment marker, to hide it. There's no other \r.
	my $quotes = index( $text, '"' ) >= 0;
	$text =~ s{^(?![ \t]*\[)[^=\n]*+=[ \t]*+"\K([^"\n]*(?:(?<=\\)"[^"\n]*)*)(?="[ \t]*(?:\n|\z)|"[ \t]+[;#](?:[ \t\n]|\z))}
		{ $1 =~ s<(?=[;#])><\r>gr }gme if $quotes and $text =~ m{[;#](?<=[ \t].)[^"\n]*+(?:"|(*SKIP)(*FAIL))};
	$text =~ s{[ \t][;#](?:[ \t][^\n]*)?(?=\n|\z)}{}g
		if index( $text, ';' ) >= 0 or index( $text, '#' ) >= 0;

	my( %config, @order, $section );

	# each match starts where the last one ended, and takes a whole line
	while( 1 ) {
		# A key with a value in quotes. In these two patterns, [=\r] is only ever
		# a =, and ["\r] a ". With a plain = or ", perl looks for one in all
		# the text ahead before each try. The do keeps $1 from the first match.
		( $section //= $config{+GLOBAL} //= {} )->{$1} = do { $2 =~ s{\\(?=")|\r}{}gr }, next
			if $quotes and $text =~ /\G[ \t]*([^= \t\n;#\[](?:[^=\n]*[^= \t\n])?)[ \t]*[=\r][ \t]*["\r]([^"\n]*(?:(?<=\\)"[^"\n]*)*)["\r][ \t]*(?:\n|\z)/gc;
		# any other key and its value
		( $section //= $config{+GLOBAL} //= {} )->{$1} = $2, next
			if $text =~ /\G[ \t]*([^= \t\n;#\[](?:[^=\n]*[^= \t\n])?)[ \t]*[=\r][ \t]*([^\n]*[^ \t\n]|)[ \t]*(?:\n|\z)/gc;
		# Blank lines and comments. With + for the count, perl v5.36 warns about
		# more than 65,534 of them. The next match takes any that are left.
		next if $text =~ /\G(?:[ \t]*(?:[;#][^\n]*)?\n){1,1000}/gc;
		# a section header. push returns a true value.
		$section = $config{$1} // ( push( @order, $1 ) && ( $config{$1} = {} ) ), next
			if $text =~ /\G[ \t]*\[[ \t]*(?!\.[ \t]*\])([^\] \t\n](?:[^\]\n]*[^\] \t\n])?)[ \t]*\][ \t]*(?:[;#][^\n]*)?(?:\n|\z)/gc;
		# the end, perhaps after a last line with no line ending
		last if $text =~ /\G[ \t]*(?:[;#][^\n]*)?\z/gc;

		my $start = pos( $text ) // 0;
		my $number = 1 + substr( $text, 0, $start ) =~ tr/\n//;
		my $line = $text =~ /\G([^\n]*)/ ? $1 =~ tr{\r}{}dr : '';
		_croak( "Syntax error at line $number of $source: '$line'" );
		}

	return bless { data => \%config, order => \@order }, $class;
	}

# die at the line that called LinguINI or a subclass, as Carp does
sub _croak ( $message ) {
	my( $i, @from ) = 0;
	while( my @caller = caller $i++ ) {
		@from = @caller;
		last unless $from[0] =~ /\ALinguINI(?:::|\z)/ or $from[0]->isa( 'LinguINI' );
		}
	die "$message at $from[1] line $from[2].\n";
	}

=back

=head2 Setting and writing

=over 4

=item set( $section, $key, $value )

Changes the value of C<$key> in C<$section>, or creates the key, and the
section too if it isn't there. Use C<GLOBAL> as the section for a global
key:

	$config->set( 'server', 'port', 8080 );
	$config->set( LinguINI->GLOBAL, 'name', 'app' );

A section object has a C<set> too:

	$config->section( 'server' )->set( 'port', 8080 );

Nothing changes in the file until you call C<write>. C<set> doesn't check
anything, but C<write> dies if there's something that it can't write.

Both kinds of C<set> return true.

Give it decoded text, like the strings that you get, not bytes. LinguINI
can't tell them apart, so C<write> encodes bytes a second time: C<Renée>
ends up in the file as C<RenÃ©e>, with no error. A script with non-ASCII
text typed into it needs C<use utf8>:

	use utf8;   # this script is saved as UTF-8
	use LinguINI;

	my $config = LinguINI->read_file( 'app.ini' );
	$config->set( 'server', 'owner', 'Renée' );
	$config->write( 'app.ini' );

Text from outside your program, such as from C<@ARGV>, has to be decoded
before you give it to C<set>. To print a value, put an encoding layer on
the handle. See L</ENCODINGS>.

=cut

sub set ( $self, $section, $key, $value ) {
	push $self->{order}->@*, $section
		unless $section eq GLOBAL or $self->{data}{$section};
	$self->{data}{$section}{$key} = $value;
	return 1;
	}

sub LinguINI::Section::set ( $self, $key, $value ) {
	$self->{$key} = $value;
	return 1;
	}

=item write( $path ), write( $fh )

Writes the object to the file at C<$path>, or to the open filehandle
C<$fh>:

	$config->write( 'app.ini' );
	$config->write( \*STDOUT );

A path can also be an object that stringifies to one, such as a
L<Path::Tiny> or L<Mojo::File> object. An object that's also an open
filehandle, such as one from L<File::Temp>, is used as a filehandle.

It writes only the object's data, and ignores the file that you read. If
you write over that file, its comments, blank lines, and spacing are
gone, and so is the order of its keys. The output looks like this:

	name=example

	[server]
	host=example.com
	port=8080

Global keys come first, and then the sections, with a blank line between
them. The sections keep the order that they first had in the text you
read, and new ones go at the end, in the order that you added them. The
keys in each section are in no particular order, and it can be different
each time your program runs.

There's no byte order mark. Every line in a file at a path ends in LF, on
Windows too. For CRLF, use a handle with the C<:crlf> layer, which is the
default for a handle on Windows.

A file at a path is always written as UTF-8.

A handle is written at its current position and is left open. Since
LinguINI doesn't close it, check C<close> yourself to know that the text
got to the file. A handle with a layer that encodes gets characters, and
the layer encodes them. Any other handle, a tied one included, gets UTF-8
bytes. If the layer's encoding can't hold one of the characters, Perl
warns and writes an escape, such as C<\x{263a}>, in its place.

It writes over the file in place, so an error while writing, such as a
full disk, can leave part of a file.

It puts a value in double quotes only if it needs them to read back the
same: when it has a space or tab at either end, has something in it that
looks like a comment, such as S<C< ; >>, or is already in quotes. Then each
quote in it gets a backslash. Every other value is written as it is, so
most files work with programs that don't know about the quotes.

There's no way to write some things, and it dies for them before it opens
the file:

=over 4

=item *

a value with a newline or carriage return, or that's undefined or a
reference

=item *

a key that's empty, has C<=>, a newline, or a carriage return, starts with
C<;>, C<#>, or C<[>, has a space or tab at either end, or has a comment such
as S<C< ; >> in it

=item *

a section name that's empty, has C<]>, a newline, or a carriage return, has
a space or tab at either end, or has a comment in it

=back

It returns true, and dies if it fails.

It dies if there's no file name, if C<$fh> isn't an open filehandle, or
if it can't open, write, or close the file. The message has the system's
reason.

=cut

sub write ( $self, $target = undef ) {
	local( $!, $@ );
	state $rc = require LinguINI::Writer;
	return LinguINI::Writer::_write( $self, $target );
	}

=back

=head2 Getting values

Getting something that isn't there returns C<undef> and doesn't add it.
For example, C<< $config->get( 'nope', 'port' ) >> returns C<undef>. Since
C<section> returns C<undef> for a section that isn't there,
C<< $config->section( 'nope' )->get( 'port' ) >> dies.

=over 4

=item GLOBAL

The constant C<.>, which is the name of the section that has the global
keys. Call it as C<< LinguINI->GLOBAL >>.

=item get( $section, $key )

Returns the value of C<$key> in C<$section>, or C<undef>. Use C<GLOBAL>
as the section for a global key.

=cut

sub get ( $self, $section, $key ) {
	return $self->{data}{$section} && $self->{data}{$section}{$key};
	}

=item global( $key )

Returns the value of the global key C<$key>, or C<undef>. It's the same
as C<< get( LinguINI->GLOBAL, $key ) >>.

=cut

sub global ( $self, $key ) {
	return $self->get( GLOBAL, $key );
	}

=item section( $name )

Returns an object for the section C<$name>, or C<undef> if there's no
such section. The section object has two methods:

	my $port = $config->section( 'server' )->get( 'port' );
	$config->section( 'server' )->set( 'port', 8080 );

Its C<get( $key )> returns the value, or C<undef>. Its
C<set( $key, $value )> is the same as C<set> on the config object, for
this section.

If there's no section C<nope>, C<< $config->section( 'nope' )->get( 'port' ) >>
dies, because C<section> returns C<undef>. To get C<undef> instead, use
C<< $config->get( 'nope', 'port' ) >>.

C<< section( LinguINI->GLOBAL ) >> is the global keys, and is C<undef> if
there are none. A section with no keys still has an object.

=cut

sub section ( $self, $name ) {
	return $self->{data}{$name} && bless $self->{data}{$name}, 'LinguINI::Section';
	}

sub LinguINI::Section::get ( $self, $key ) {
	return $self->{$key};
	}

=item sections

Returns the list of section names, sorted. C<GLOBAL> isn't in the list.
In scalar context, returns the number of names in the list.

=cut

sub sections ( $self ) {
	my @names = sort grep $_ ne GLOBAL, keys $self->{data}->%*;
	return @names;
	}

=item as_hash

Returns a new, plain hash of hashes, with the global keys under C<.>.
Nothing in it is an object, and changing it doesn't change the object
it came from.

=cut

sub as_hash ( $self ) {
	return +{ map +( $_ => { $self->{data}{$_}->%* } ), keys $self->{data}->%* };
	}

=back

=head1 SYNTAX

	Input                        Result
	---------------------------  ------------------------------------------
	key = value                  split at the first "="
	key =                        the value is an empty string
	[name]                       starts a section, which exists even with
	                             no keys
	[name] ; comment             the comment is ignored, and "#" works too
	; comment    # comment       ignored, with or without leading space
	key = a ; comment            the value is "a", and "#" works too
	key = ; comment              the value is an empty string
	key = #fff                   the value is "#fff"
	key = a;b    key = a ;b      the values are "a;b" and "a ;b"
	key = "a ; b"                the value is a ; b, without the quotes
	key = "a \"b\""              the value is a "b"
	key = "C:\new"               the value is C:\new
	key = "a" "b"                the value is "a" "b", with all the quotes
	key[] = a                    the key is "key[]"
	a repeated key               the last one wins
	a repeated section           the keys are merged
	key (with no "=")            error
	= value                      error
	[]    [name    [a]b]         error
	[.]                          error, since "." is for global keys
	[name] text                  error

=over 4

=item *

After a value, C<;> or C<#> starts a comment only with a space or tab
before it, and a space, a tab, or the end of the line after it. That
keeps colors such as C<#fff> and URLs such as C<http://h/#frag> whole.

=item *

Double quotes around a whole value aren't part of it. Everything between
them is, such as spaces at the ends and S<C< ; >>. Inside them, C<\"> is a
quote. Every other backslash is only a backslash, so C<\n> isn't a newline,
and a value still has to be on one line.

=item *

If there's any other quote between them, without a backslash, or anything
but a comment after them, then the quotes are ordinary characters. So are
single quotes, and the quotes and backslashes in a value that isn't in
quotes.

=item *

A key or a section name can't be in quotes, and can't have a comment in it:
C<[a ; b]> is an error.

=item *

After a section header, a comment needs no space around its C<;> or
C<#>.

=item *

Spaces and tabs around section names, keys, and values are trimmed.
Other whitespace, such as a no-break space, stays.

=item *

Lines can end in LF, CRLF, or CR, even mixed in one file.

=item *

A byte order mark at the start is ignored. In a string for C<read_string>,
that's the character C<U+FEFF>.

=item *

Section names and keys are case-sensitive.

=back

=head1 ENCODINGS

LinguINI reads and writes only UTF-8. For anything else, convert the text
yourself, before you read it and after you write it. There's no encoding
option. A UTF-16 file, for example, has to be converted to UTF-8.

A file holds bytes, and your program works with text: characters such as
C<é>. C<read_file> gives you text, which Perl calls decoded strings, and
C<write> turns it back into UTF-8. Anything that you give to C<set> has to
be text too. If you give it bytes, C<write> encodes them a second time:
C<Renée> ends up in the file as C<RenÃ©e>, and nothing warns you, because
LinguINI can't tell bytes from text.

So save a script that has non-ASCII characters in it as UTF-8 and add
C<use utf8>, decode text that comes from outside your program, such as
from C<@ARGV>, and put an encoding layer on a handle before you print a
value to it:

	use v5.36;
	use utf8;    # the script has non-ASCII text in it
	use LinguINI;

	binmode STDOUT, ':encoding(UTF-8)';

	my $config = LinguINI->read_file( 'app.ini' );
	$config->set( 'server', 'owner', 'Renée' );

	# an argument arrives as bytes
	my $editor = $ARGV[0] // 'nobody';
	utf8::decode( $editor ) or die "The name isn't UTF-8\n";
	$config->set( 'server', 'editor', $editor );

	print $config->get( 'server', 'owner' ), "\n";
	$config->write( 'app.ini' );

To convert a file as you read it, open it with an encoding layer, read all
of its text yourself, and give that to C<read_string>. C<read_fh> takes
only UTF-8 bytes. To convert as you write, give C<write> a handle with an
encoding layer. If you open a file for writing yourself, that empties it,
so read it first, and it stays empty if C<write> then dies.

=head1 DIFFERENCES FROM CONFIG::TINY

LinguINI isn't a drop-in replacement for L<Config::Tiny>:

=over 4

=item *

Global keys are in the section named C<.>, not C<_>. A C<[_]> section is
an ordinary section, and C<[.]> is an error.

=item *

It dies on errors instead of returning C<undef> and setting C<errstr>.

=item *

You get values with methods such as C<get>, not from the object's hash.
The C<as_hash> method gives you a plain hash.

=item *

C<read_file> takes the place of C<read>, and has no encoding argument.

=item *

You change values with C<set>, not in the object's hash, and there's no
way to delete them.

=item *

C<key[]> is an ordinary key, not an array.

=item *

A C<#> after a value can start a comment: C<key = a # b> gives C<a>. A
C<;> or C<#> at the end of a value, after a space, is a comment too.

=item *

A comment after a section header can start with C<#>. A header such as
C<[a]b]> is an error.

=item *

It ignores a byte order mark, and trims only spaces and tabs.

=item *

It takes the double quotes off a value.

=back

=head1 SEE ALSO

L<LinguINI::Lint>, L<lintguini>, L<Config::Tiny>, L<Config::IniFiles>, L<Config::INI>

=head1 SOURCE AVAILABILITY

This source is in GitHub:

	https://github.com/briandfoy/linguini

=head1 AUTHOR

brian d foy, C<< <briandfoy@pobox.com> >>

=head1 COPYRIGHT AND LICENSE

Copyright © 2026-2027, brian d foy, All Rights Reserved.

You may redistribute this under the terms of the Artistic License 2.0.

=cut

__PACKAGE__;
