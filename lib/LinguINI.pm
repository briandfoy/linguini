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
	my $from_handle = LinguINI->read_handle( $fh );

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

They also die for text with a NUL character anywhere in it, since that
is probably UTF-16 that nobody has decoded. See L</DECODING TEXT>.

=over 4

=item read_file( $path )

Reads the file at C<$path> and returns its object. The values are bytes,
just as they are in the file.

It dies if there's no file name (C<$path> is undefined or empty), or if
it can't open or read the file. The message has the system's reason. If
a read fails partway, it dies, and never parses just the part it got.

=cut

sub read_file( $class, $path = undef ) {
	_croak( 'No file name' ) unless defined $path and length $path;

	local $!;
	open my $fh, '<:raw', $path or _croak( "Could not open '$path': $!" );

	local $/;
	$! = 0;
	my $text = readline $fh;
	my $error = $!;
	_croak( "Could not read '$path': $error" ) if $error and ( ! defined $text or $fh->error > 0 );

	$text //= '';
	return bless { data => _parse( $text, $path ), text => $text }, $class;
	}

=item read_handle( $fh )

Reads from the current position of C<$fh> to the end, returns the
object, and leaves the handle open. It takes any open filehandle, including an
L<IO::File> object, a glob such as C<*STDIN>, and a tied handle. A tied
handle gets one C<READLINE> call with C<$/> undefined, and has to return
all of its text then. Your own setting of C<$/> doesn't matter.

Line numbers in errors count from where the reading started.

It dies if C<$fh> isn't an open filehandle (a file name isn't one), or
if reading fails. The message has the system's reason. If a read fails
partway, it dies, and never parses just the part it got.

=cut

sub read_handle( $class, $fh = undef ) {
	local( $!, $@ );
	require Scalar::Util;
	_croak( 'Not an open filehandle' ) unless defined Scalar::Util::openhandle( $fh );

	local $/;
	$! = 0;
	my $text = readline $fh;
	my $error = $!;
	_croak( "Could not read the filehandle: $error" ) if $error and ( ! defined $text or $fh->error > 0 );

	$text //= '';
	return bless { data => _parse( $text, 'the filehandle' ), text => $text }, $class;
	}

=item read_string( $text )

Parses C<$text> and returns its object. Your string doesn't change.

It dies if C<$text> is undefined.

=cut

sub read_string( $class, $text = undef ) {
	_croak( 'No text to parse' ) unless defined $text;
	return bless { data => _parse( $text, 'the string' ), text => $text }, $class;
	}

sub _parse( $text, $source ) {
	_croak( "Could not parse $source: it has a NUL character, so it may be undecoded UTF-16" )
		if index( $text, "\0" ) >= 0;

	$text =~ s/\A(?:\xEF\xBB\xBF|\x{FEFF})//;
	$text =~ s/\r\n?/\n/g if index( $text, "\r" ) >= 0;
	$text =~ s/[ \t][;#](?:[ \t][^\n]*)?(?=\n|\z)//g;

	my %config;
	my $section;
	my $number = 0;

	foreach my $line ( split /\n/, $text ) {
		$number++;

		( $section //= $config{+GLOBAL} //= {} )->{$1} = $2, next
			if $line =~ /^[ \t]*([^= \t;#\[](?:[^=]*[^= \t])?)[ \t]*=[ \t]*(.*[^ \t]|)/;
		next if $line =~ /^[ \t]*(?:[;#]|\z)/;
		$section = $config{$1} //= {}, next
			if $line =~ /^[ \t]*\[[ \t]*(?!\.[ \t]*\])([^\] \t](?:[^\]]*[^\] \t])?)[ \t]*\][ \t]*(?:[;#]|\z)/;
		_croak( "Syntax error at line $number of $source: '$line'" );
		}

	return \%config;
	}

# Make the text that write writes: the text that was read, with only
# what's needed to give it the data
sub _merge( $data, $text ) {
	my $bom = $text =~ s/\A(\xEF\xBB\xBF|\x{FEFF})// ? $1 : '';
	my( $eol ) = $text =~ /(\r\n?|\n)/;
	$eol //= "\n";

	# the first element is the byte order mark, and the rest are lines with
	# their endings
	my @lines = ( $bom, $text =~ /[^\r\n]*(?:\r\n?|\n)|[^\r\n]+/g );

	# where each key's value is, and the line to add new keys after. These
	# patterns have to agree with the ones in _parse.
	my( %found, %after );
	my $section = GLOBAL;
	foreach my $i ( 1 .. $#lines ) {
		my $line = $lines[$i] =~ s/[\r\n]+\z//r;
		$line =~ s/[ \t][;#](?:[ \t].*)?\z//;

		$found{$section}{$1} = [ $section, $1, $i, $-[2], $+[2], $2 ], $after{$section} = $i, next
			if $line =~ /^[ \t]*([^= \t;#\[](?:[^=]*[^= \t])?)[ \t]*=[ \t]*(.*[^ \t]|)/;
		$after{$section = $1} = $i
			if $line =~ /^[ \t]*\[[ \t]*([^\]]*[^\] \t])/;
		}

	foreach my $value ( map values %$_, values %found ) {
		my( $name, $key, $i, $start, $end, $old ) = @$value;
		my $new = $data->{$name}{$key};
		next if $new eq $old;
		$new = " $new" if $old eq '' and substr( $lines[$i], 0, $start ) =~ /[ \t]=\z/;
		substr $lines[$i], $start, $end - $start, $new;
		}

	my @sections;
	foreach my $name ( sort keys %$data ) {
		my $added = join '', map "$_ = $data->{$name}{$_}$eol",
			grep ! exists $found{$name}{$_}, sort keys $data->{$name}->%*;
		my $i = $after{$name} // ( $name eq GLOBAL ? 0 : undef );
		push( @sections, "[$name]$eol$added" ), next unless defined $i;
		next if $added eq '';

		$lines[$i] .= $eol if $i and $lines[$i] !~ /[\r\n]\z/;
		# a CR here and a blank LF line after it would become one CRLF
		$added .= "\n" if $eol eq "\r" and ( $lines[ $i + 1 ] // '' ) =~ /\A\n/;
		$lines[$i] .= $added;
		}

	my $output = join '', @lines;
	return $output unless @sections;

	# new sections go after a blank line, unless there's nothing before them
	$output .= $eol if $output ne $bom and $output !~ /[\r\n]\z/;
	$output .= $eol eq "\n" && $output =~ /\r\z/ ? "\r\n" : $eol
		if $output ne $bom and $output !~ /(?:\A|(?>\r\n?|\n))[ \t]*(?>\r\n?|\n)\z/;

	return $output . join $eol, @sections;
	}

# true if the two have the same keys and strings, all the way down
sub _same( $got, $want ) {
	return defined $got && $got eq $want unless ref $want;
	return ref $got && keys %$got == keys %$want
		&& ! grep ! _same( $got->{$_}, $want->{$_} ), keys %$want;
	}

# Return the value as a string, or die if it wouldn't read back the same
sub _checked( $section, $key, $value ) {
	$_ //= '' foreach $section, $key;
	_croak( "No value for '$key'" ) unless defined $value;
	_croak( "Could not set '$key': the value is a reference" ) if ref $value;

	my $string = "$value";
	my $header = $section eq GLOBAL ? '' : "[$section]\n";

	local $@;
	my $read = eval { _parse( "$header$key = $string\n", 'set' ) };
	my $got = $read->{$section}{$key};
	_croak( "Could not set '$key': it would not read back the same" )
		if ref $section or ref $key or ! defined $got or $got ne $string;

	return $string;
	}

sub _croak( $message ) {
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

a key that's empty, has C<=>, or starts with C<;>, C<#>, or C<[>

=item *

a section name that's empty, has C<]>, or has a comment such as
S<C< ; >> in it

=back

It also dies if the value is undefined or is a reference, and if the
key or section name is a reference.

=cut

sub set( $self, $section = undef, $key = undef, $value = undef ) {
	my $string = _checked( $section, $key, $value );
	$self->{data}{$section}{$key} = $string;
	return;
	}

# a section object doesn't know its name, so check with any name
sub LinguINI::Section::set( $self, $key = undef, $value = undef ) {
	my $string = _checked( 'any', $key, $value );
	$self->{$key} = $string;
	return;
	}

=item write( $path ), write( $fh )

Writes the object to the file at C<$path>, or to the open filehandle
C<$fh>:

	$config->write( 'app.ini' );
	$config->write( \*STDOUT );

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

A path is written as bytes. It dies if the text has characters that
don't fit in a byte. To write decoded text, open the file with an
encoding layer and pass the handle. See L</DECODING TEXT>.

A handle is written at its current position and is left open. Since
LinguINI doesn't close it, check C<close> yourself to know that the text
got to the file.

Before it opens a file, C<write> checks that its text reads back as the
object's data, so a problem with the data doesn't damage the file.
It writes over the file in place, though, so an error while writing, such
as a full disk, can leave part of a file.

It dies if there's no file name, if C<$fh> isn't an open filehandle, or
if it can't open, write, or close the file. The message has the system's
reason.

=cut

sub write( $self, $target = undef ) {
	_croak( 'No file name' ) unless defined $target and length $target;
	local( $!, $@, $\ );

	# a glob such as *STDOUT isn't a reference
	my $handle = ref $target || ref \$target eq 'GLOB';
	require Scalar::Util if $handle;
	_croak( 'Not an open filehandle' )
		if $handle and ! defined Scalar::Util::openhandle( $target );
	my $name = $handle ? 'the filehandle' : "'$target'";

	my $output = _merge( $self->{data}, $self->{text} );
	my $read = eval { _parse( $output, 'the output' ) };
	_croak( "Could not write $name: it would not read back the same" )
		unless _same( $read, $self->{data} );
	_croak( "Could not write $name: it has wide characters" )
		if ! $handle and $output =~ /[^\x00-\xFF]/;

	my $fh = $handle ? $target : undef;
	$handle or open $fh, '>:raw', $target or _croak( "Could not open $name: $!" );
	print {$fh} $output and ( $handle or close $fh )
		or _croak( "Could not write $name: $!" );

	$self->{text} = $output;
	return;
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

sub get( $self, $section, $key ) {
	return $self->{data}{$section} && $self->{data}{$section}{$key};
	}

=item global( $key )

Returns the value of the global key C<$key>, or C<undef>. It's the same
as C<< get( LinguINI->GLOBAL, $key ) >>.

=cut

sub global( $self, $key ) {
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

sub section( $self, $name ) {
	return $self->{data}{$name} && bless $self->{data}{$name}, 'LinguINI::Section';
	}

sub LinguINI::Section::get( $self, $key ) {
	return $self->{$key};
	}

=item sections

Returns the list of section names, sorted. C<GLOBAL> isn't in the list.
In scalar context, returns the number of names in the list.

=cut

sub sections( $self ) {
	my @names = sort grep $_ ne GLOBAL, keys $self->{data}->%*;
	return @names;
	}

=item as_hash

Returns a new, plain hash of hashes, with the global keys under C<.>.
Nothing in it is an object, and changing it doesn't change the object
it came from.

=cut

sub as_hash( $self ) {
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

A UTF-8 byte order mark at the start is ignored, decoded or not.

=item *

Section names and keys are case-sensitive.

=back

=head1 DECODING TEXT

There's no encoding option. C<read_file> gives you bytes. To get
decoded text, open the file with an encoding layer and pass the handle
to C<read_handle>:

	open my $fh, '<:encoding(UTF-8)', 'app.ini'
		or die "Could not open app.ini: $!";
	my $config = LinguINI->read_handle( $fh );

To write decoded text, open the file for writing with the same layer and
pass that handle to C<write>. Read the file first, since opening it for
writing empties it:

	open my $out, '>:encoding(UTF-8)', 'app.ini'
		or die "Could not open app.ini: $!";
	$config->write( $out );
	close $out or die "Could not close app.ini: $!";

The layer, not LinguINI, deals with bytes that aren't valid for the
encoding. C<:encoding(UTF-8)> warns about such a byte and puts an escape
such as C<\xE9> in the text in its place.

A UTF-16 file has to be decoded this way too. Use C<:encoding(UTF-16)>
if the file starts with a byte order mark.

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

L<Config::Tiny>, L<Config::IniFiles>, L<Config::INI>

=head1 SOURCE AVAILABILITY

This source is in GitHub:

	https://github.com/briandfoy/linguini

=head1 AUTHOR

brian d foy, C<< <briandfoy@pobox.com> >>

=head1 COPYRIGHT AND LICENSE

Copyright © 2026, brian d foy, All Rights Reserved.

You may redistribute this under the terms of the Artistic License 2.0.

=cut

__PACKAGE__;
