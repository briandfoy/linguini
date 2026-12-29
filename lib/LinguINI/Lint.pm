package LinguINI::Lint;
use v5.36;
no warnings 'utf8';  # a file can have surrogates, which LinguINI takes

use LinguINI ();

our $VERSION = '0.001_01';

# a space other than a space or tab, or a character with no width, at an end
my $odd_space = qr/\A[\s\x{200B}\x{FEFF}]|[\s\x{200B}\x{FEFF}]\z/;

=encoding utf8

=head1 NAME

LinguINI::Lint - Report the problems in an INI file

=head1 SYNOPSIS

	use LinguINI::Lint;

	my $problems = LinguINI::Lint->check_file( 'app.ini' );

	# or decoded text
	my $from_string = LinguINI::Lint->check_string( $text );

	foreach my $problem ( $problems->@* ) {
		print "$problem->{line}: $problem->{level}: $problem->{type}\n";
		}

=head1 DESCRIPTION

This finds every problem in an INI file, not just the first one that
L<LinguINI> would die for, and also the things that LinguINI accepts but
that probably aren't what you meant. It never changes a file, and it has
no options.

There's at least one problem with the level C<error> exactly when
L<LinguINI> would refuse the contents. The L<lintguini> program prints the
problems.

=head2 Methods

Both are class methods. Each returns a reference to an array of hashes,
one for each problem. The array is in line order, and it's empty if there
are no problems.

=over 4

=item check_file( $path )

Checks the file at C<$path>. It dies only if there's no file name or it
can't read the file, with the same messages as C<read_file> in
L<LinguINI>.

=item check_string( $text )

Checks C<$text>, which is decoded text, as for C<read_string> in
L<LinguINI>. Your string doesn't change. It dies if C<$text> is
undefined.

=back

=cut

sub check_file ( $class, $path = undef ) {
	LinguINI::_croak( 'No file name' ) unless defined $path and length $path;

	local( $!, $@, $/ );
	open my $fh, '<:raw', $path or LinguINI::_croak( "Could not open '$path': $!" );
	# the same as in read_fh
	$! = 0;
	my $text = readline $fh;
	my $error = $!;
	LinguINI::_croak( "Could not read '$path': $error" )
		if $error and ( ! defined $text or $fh->error > 0 );

	my $problems = _check( $text // '', 1 );
	$_->{file} = "$path" foreach @$problems;
	return $problems;
	}

sub check_string ( $class, $text = undef ) {
	LinguINI::_croak( 'No text to parse' ) unless defined $text;

	local( $!, $@ );
	return _check( $text, 0 );
	}

# the lines of a file are bytes to decode, and those of a string are text
sub _check ( $text, $from_file ) {
	local $SIG{__DIE__};  # the errors from the parser are caught here

	# the lines are at the even indexes, each followed by its ending
	my @parts = split /(\r\n|\r|\n)/, $text, -1;

	# the name of the current section, or undef if a bad header hides it
	my $section = '.';

	# the line where each name was first used, and the first spelling of
	# each name without regard to case
	my( %sections, %section_spellings, %keys, %key_spellings );
	my( @problems, $mixed );

	foreach my $number ( 1 .. ( @parts + 1 ) / 2 ) {
		my( $line, $ending ) = @parts[ 2 * $number - 2, 2 * $number - 1 ];
		my $differs = ! $mixed && defined $ending && $ending ne $parts[1];
		$mixed ||= $differs;

		# the parser says what a line is. After a newline, it doesn't take a
		# byte order mark as the start of a file.
		my( @errors, $config );
		push @errors, 'not-utf8' if $from_file and ! utf8::decode( $line );
		unless( @errors ) {
			$config = eval { LinguINI->_parse( $number == 1 ? $line : "\n$line", 'the line' )->{data} }
				or push @errors, 'syntax';
			}

		if( @errors ) {
			# a line that wasn't decoded still has the bytes of a mark
			$section = undef if $line =~ /\A(?:\x{FEFF}|\xEF\xBB\xBF)?[ \t]*\[/;

			foreach my $type ( @errors ) {
				my %problem = ( type => $type, level => 'error', line => $number );
				$problem{text} = $line if $type eq 'syntax';
				push @problems, \%problem;
				}
			next;
			}

		my @found;
		my( $name ) = keys %$config;

		# a blank line or a comment
		if( ! defined $name ) {}
		# a key, which the parser calls global since it has only this line
		elsif( $name eq '.' ) {
			my( $key, $value ) = $config->{$name}->%*;
			my %about = ( key => $key );

			if( defined $section ) {
				$about{section} = $section;

				if( exists $keys{$section}{$key} ) {
					push @found, [ 'repeated-key', %about, first => $keys{$section}{$key} ];
					}
				else {
					$keys{$section}{$key} = $number;
					my $other = $key_spellings{$section}{ fc $key } //= $key;
					push @found, [ 'key-case', %about, other => $other, first => $keys{$section}{$other} ]
						if $other ne $key;
					}
				}

			push @found, [ 'quoted-value', %about, value => $value ]
				if $value =~ /\A(?:".*"|'.*')\z/s;
			# the parser takes off double quotes, and those make it clear
			my $quoted = $value !~ /\A"/ && $line =~ /\A[^=]*=[ \t]*"/;
			push @found, [ 'comment-in-value', %about, value => $value ]
				if ! $quoted and $value =~ /[ \t][;#][^ \t]|[^ \t][;#][ \t]/;
			push @found, [ 'odd-space', %about ] if $key =~ $odd_space;
			push @found, [ 'odd-space', %about, value => $value ] if $value =~ $odd_space;
			}
		# a section header
		else {
			$section = $name;

			if( exists $sections{$name} ) {
				push @found, [ 'repeated-section', section => $name, first => $sections{$name} ];
				}
			else {
				$sections{$name} = $number;
				my $other = $section_spellings{ fc $name } //= $name;
				push @found, [ 'section-case', section => $name, other => $other, first => $sections{$other} ]
					if $other ne $name;
				}

			push @found, [ 'odd-space', section => $name ] if $name =~ $odd_space;
			}

		push @found, [ 'nul' ] if index( $line, "\0" ) >= 0;
		push @found, [ 'mixed-line-endings' ] if $differs;

		foreach my $found ( @found ) {
			my( $type, %about ) = @$found;
			push @problems, { type => $type, level => 'warning', line => $number, %about };
			}
		}

	return \@problems;
	}

=head1 PROBLEMS

Each problem is a hash with only data in it, so the wording is up to you.

	Key      Value                                When
	-------  -----------------------------------  ----------------------------
	type     which problem it is                  always
	level    error or warning                     always
	line     the line number                      always
	file     the path, as you gave it             from check_file
	text     the line, with no line ending        syntax
	section  the section's name, "." for global   about a section or key
	key      the key                              about a key
	value    the value                            about a value
	first    the line where the name was first    the repeated and case types
	         used
	other    the name that it's like              the case types

The strings are decoded, except for C<file>. For the repeated types,
C<first> is where that name was first used. For the case types, it's where
C<other> was first used.

Lines can end in LF, CRLF, or CR. The problems of one line are in the
order of the lists below.

=head2 Errors

L<LinguINI> refuses a file with any of these. A line with an error has no
warnings.

=over 4

=item not-utf8

The line has bytes that aren't UTF-8. This comes only from C<check_file>.

=item syntax

The line isn't a key with a value, a section header, a comment, or blank.
A C<[.]> header is one of these, since C<.> is reserved for the global
section. A line that isn't UTF-8 isn't checked for this.

=back

A line with an error that starts with C<[> is a bad section header, so
the section of the keys after it is unknown until the next good header.
Those keys have no C<section>, and they're never C<repeated-key> or
C<key-case>.

=head2 Warnings

L<LinguINI> accepts these, but look again.

=over 4

=item repeated-key

The key is already in this section. Only the last value counts.

=item repeated-section

The section is already in the file. LinguINI merges them.

=item key-case

The key differs only in case from another one in this section, such as
C<Port> and C<port>. They're different keys. Each spelling is reported
once, where it first appears.

=item section-case

The section name differs only in case from another one, such as
C<[Server]> and C<[server]>. They're different sections. Each spelling is
reported once, where it first appears.

=item quoted-value

The value starts and ends with the same quote, C<'> or C<">, and the quotes
are part of the value. LinguINI takes off double quotes around a whole
value, so for those, this is a value such as C<"a" "b">.

=item comment-in-value

The value seems to have a comment in it, such as C<80 ;note> or
C<80; note>, but a comment needs a space or tab before its C<;> or C<#>,
and a space, a tab, or the end of the line after it. A C<;> or C<#> that
starts the value, such as in C<#fff>, doesn't count, and neither does one
with no space on either side, such as in C<http://h/#top>. A value in double
quotes is never reported.

=item odd-space

A section name, key, or value starts or ends with whitespace other than a
space or tab, such as a no-break space, or with C<U+200B> or C<U+FEFF>.
LinguINI keeps it. If it's the value, the problem has C<value>, and if
it's the key, it doesn't.

=item nul

The line has a NUL character. The file may be UTF-16 without a byte order
mark.

=item mixed-line-endings

The line doesn't end the same way as the first line. This is reported only
for the first such line, and not if that line has an error.

=back

=head1 SEE ALSO

L<LinguINI>, L<lintguini>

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
