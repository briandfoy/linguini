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
	$config->write( 'app.ini' );           # comments and order stay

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

You can change the object with C<set> and save it with C<write>, which
keeps the file's comments and order. LinguINI has no options, and it
doesn't delete keys or sections, list them in the file's order,
interpolate values, include other files, read here-documents, continue
lines, or give values types.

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

They also die for text with a NUL character anywhere in it, since that
is probably UTF-16 that nobody has decoded. See L</ENCODINGS>.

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

	my $text = _slurp( $fh, "'$path'" );
	utf8::decode( $text ) or _croak( "Could not read '$path': it isn't UTF-8" );
	return bless { data => _parse( $text, $path ), text => $text }, $class;
	}

=item read_fh( $fh )

Reads from the current position of C<$fh> to the end, returns the
object, and leaves the handle open. It takes any open filehandle, including an
L<IO::File> object, a glob such as C<*STDIN>, and a tied handle. A tied
handle gets one C<READLINE> call with C<$/> undefined, and has to return
all of its text then. Your own setting of C<$/> doesn't matter.

Line numbers in errors count from where the reading started.

If the handle has a layer that decodes, such as C<:utf8> or
C<:encoding(cp1252)>, its characters are used as they are. Otherwise it
gives bytes, which have to be UTF-8. Either way, you get decoded strings.

LinguINI can't see the layers of a tied handle, so what it returns counts
as bytes. If yours returns text that's already decoded, this may die
because it isn't UTF-8. Read the text yourself and use C<read_string>.

It dies if C<$fh> isn't an open filehandle (a file name isn't one), if
reading fails, if the bytes aren't UTF-8, or if a layer such as C<:utf8>
leaves malformed text. The message has the system's reason if the system
gave one. If a read fails partway, it dies, and never parses just the part
it got.

=cut

sub read_fh ( $class, $fh = undef ) {
	local( $!, $@ );
	require Scalar::Util;
	_croak( 'Not an open filehandle' ) unless defined Scalar::Util::openhandle( $fh );

	# A layer that decodes puts utf8 last. Through a glob, since perl v5.36
	# finds no layers for an IO reference. A tied handle counts as having none,
	# though perl shows the ones of a handle it was tied over.
	local *HANDLE;
	*HANDLE = $fh;
	my @layers = tied *HANDLE ? () : PerlIO::get_layers( *HANDLE );

	# A layer doesn't always check what it decodes, as :utf8 doesn't
	my $text = _slurp( $fh, 'the filehandle' );
	_croak( "Could not read the filehandle: it isn't UTF-8" )
		unless @layers && $layers[-1] eq 'utf8' ? utf8::valid( $text ) : utf8::decode( $text );
	return bless { data => _parse( $text, 'the filehandle' ), text => $text }, $class;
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
	return bless { data => _parse( $text, 'the string' ), text => $text }, $class;
	}

# the rest of the handle, or die if reading fails
sub _slurp ( $fh, $name ) {
	local $/;
	$! = 0;
	my $text = readline $fh;
	my $error = $!;
	_croak( "Could not read $name: $error" ) if $error and ( ! defined $text or $fh->error > 0 );
	return $text // '';
	}

sub _parse ( $text, $source ) {
	_croak( "Could not parse $source: it has a NUL character, so it may be undecoded UTF-16" )
		if index( $text, "\0" ) >= 0;

	$text =~ s/\A\x{FEFF}//;
	$text =~ s/\r\n?/\n/g if index( $text, "\r" ) >= 0;
	$text =~ s/[ \t][;#](?:[ \t][^\n]*)?(?=\n|\z)//g
		if index( $text, ';' ) >= 0 or index( $text, '#' ) >= 0;

	my %config;
	my $section;

	# each match starts where the last one ended, and takes a whole line
	while( 1 ) {
		# A key and its value. [=\0] is only ever a =, since there's no NUL. With
		# a plain =, perl looks for one in all the text ahead before each try.
		( $section //= $config{+GLOBAL} //= {} )->{$1} = $2, next
			if $text =~ /\G[ \t]*([^= \t\n;#\[](?:[^=\n]*[^= \t\n])?)[ \t]*[=\0][ \t]*([^\n]*[^ \t\n]|)[ \t]*(?:\n|\z)/gc;
		# Blank lines and comments. With + for the count, perl v5.36 warns about
		# more than 65,534 of them. The next match takes any that are left.
		next if $text =~ /\G(?:[ \t]*(?:[;#][^\n]*)?\n){1,1000}/gc;
		# a section header
		$section = $config{$1} //= {}, next
			if $text =~ /\G[ \t]*\[[ \t]*(?!\.[ \t]*\])([^\] \t\n](?:[^\]\n]*[^\] \t\n])?)[ \t]*\][ \t]*(?:[;#][^\n]*)?(?:\n|\z)/gc;
		# the end, perhaps after a last line with no line ending
		last if $text =~ /\G[ \t]*(?:[;#][^\n]*)?\z/gc;

		my $start = pos( $text ) // 0;
		my $number = 1 + substr( $text, 0, $start ) =~ tr/\n//;
		my( $line ) = $text =~ /\G([^\n]*)/;
		_croak( "Syntax error at line $number of $source: '$line'" );
		}

	return \%config;
	}

sub _croak ( $message ) {
	local $!;  # loading Carp changes it
	require Carp;
	Carp::croak( $message );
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

The value is stored as a string. Nothing changes in the file until you
call C<write>.

Both kinds of C<set> return true, and die if they fail.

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

It dies, and changes nothing, rather than take anything that wouldn't
read back the same, such as:

=over 4

=item *

a value, key, or section name with a newline, carriage return, or NUL,
or with a space or tab at either end

=item *

a value or key with S<C< ; >> or S<C< # >> in it, or that ends with
S<C< ;>> or S<C< #>>

=item *

a value that starts with C<;> or C<#> and then a space, or is only that
character

=item *

a key that's empty, has C<=>, or starts with C<;>, C<#>, C<[>, or a byte
order mark

=item *

a section name that's empty, has C<]>, or has a comment such as
S<C< ; >> in it

=back

It also dies if the value is undefined or is a reference, and if the
key or section name is a reference.

=cut

sub set ( $self, $section = undef, $key = undef, $value = undef ) {
	_load_writer();
	return LinguINI::Writer::_set( $self, $section, $key, $value );
	}

sub LinguINI::Section::set ( $self, $key = undef, $value = undef ) {
	_load_writer();
	return LinguINI::Writer::_set_in_section( $self, $key, $value );
	}

# the code for set and write is compiled only when one of them is called
sub _load_writer () {
	local( $!, $@ );
	require LinguINI::Writer;
	return;
	}

=item write( $path ), write( $fh )

Writes the object to the file at C<$path>, or to the open filehandle
C<$fh>:

	$config->write( 'app.ini' );
	$config->write( \*STDOUT );

A path can also be an object that stringifies to one, such as a
L<Path::Tiny> or L<Mojo::File> object. An object that's also an open
filehandle, such as one from L<File::Temp>, is used as a filehandle.

It keeps the text that was read, including its comments, blank lines,
order, spacing, line endings, and byte order mark. With no changes, you
get exactly that text. Otherwise:

=over 4

=item *

A changed value replaces only the value on its line, so a comment after
it stays. If the key is repeated, the last one changes.

=item *

A new key goes on its own line after the last key in its section, or
after the header if there are none. If the section is repeated, that's
the last one.

=item *

A new global key goes after the last global key, or at the start of the
file if there are none.

=item *

A new section goes at the end, after a blank line.

=item *

New keys and sections are added in sorted order, as C<key = value>, with
the file's first line ending, or a newline if it has none. Where a CR
would join a blank line's LF, the new line ends in CRLF.

=back

A file at a path is always written as UTF-8, even if the text came through
a handle with a layer for another encoding.

A handle is written at its current position and is left open. Since
LinguINI doesn't close it, check C<close> yourself to know that the text
got to the file. A handle with a layer that encodes gets characters, and
the layer encodes them. Any other handle, a tied one included, gets UTF-8
bytes. If the layer's encoding can't hold one of the characters, Perl
warns and writes an escape, such as C<\x{263a}>, in its place.

A handle in text mode that turns each newline into CRLF, such as one with a
C<:crlf> layer, or an ordinary one on Windows, adds a CR to lines that
already end in CRLF, and adds another each time you read and write the
file. Open the handle with C<:raw>, as in C<< >:raw >>, or give C<write> a
path.

Before it opens a file, C<write> checks that its text reads back as the
object's data, so a problem with the data doesn't damage the file.
It writes over the file in place, though, so an error while writing, such
as a full disk, can leave part of a file.

It returns true, and dies if it fails.

It dies if there's no file name, if C<$fh> isn't an open filehandle, or
if it can't open, write, or close the file. The message has the system's
reason.

=cut

sub write ( $self, $target = undef ) {
	_load_writer();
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
	key = "a\n"                  quotes and backslashes are kept as they are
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

There's no way to escape a comment, so a value can't contain S<C< ; >>
or S<C< # >>. Neither can a key or a section name: C<[a ; b]> is an
error.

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

A handle with an encoding layer is one way to convert: C<read_fh> uses the
characters that it gets from one, and C<write> gives characters to a handle
that encodes. C<write> to a path gives a UTF-8 file, even for text that
came through such a layer. If you open a file for writing yourself, that
empties it, so read it first, and it stays empty if C<write> then dies.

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

C<write> keeps the file's comments, order, and spacing. You change values
with C<set>, and it has no way to delete them.

=item *

C<key[]> is an ordinary key, not an array.

=item *

A C<#> after a value can start a comment: C<key = a # b> gives C<a>. A
C<;> or C<#> at the end of a value, after a space, is a comment too.

=item *

A comment after a section header can start with C<#>. A header such as
C<[a]b]> is an error.

=item *

It ignores a byte order mark, trims only spaces and tabs, and dies for
a NUL character.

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
