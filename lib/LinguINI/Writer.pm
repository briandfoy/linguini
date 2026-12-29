# This file is private to LinguINI. It has the code for set and write,
# which LinguINI loads the first time either one is called, so a program
# that only reads doesn't have to compile it.
package LinguINI::Writer;
use v5.36;

our $VERSION = '0.001_01';

# errors point at the line that called LinguINI
our @CARP_NOT = ( 'LinguINI' );

=encoding utf8

=head1 NAME

LinguINI::Writer - private code for LinguINI

=head1 DESCRIPTION

This module is private to L<LinguINI>, which loads it when you call
C<set> or C<write>. Don't use it yourself. Its subroutines can change at
any time.

=head1 COPYRIGHT AND LICENSE

Copyright © 2026-2027, brian d foy, All Rights Reserved.

You may redistribute this under the terms of the Artistic License 2.0.

=cut

sub _set ( $self, $section, $key, $value ) {
	my $string = _checked( $section, $key, $value );
	$self->{data}{$section}{$key} = $string;
	return 1;
	}

# a section object doesn't know its name, and the key is checked the same
# way in any section
sub _set_in_section ( $self, $key, $value ) {
	my $string = _checked( LinguINI::GLOBAL, $key, $value );
	$self->{$key} = $string;
	return 1;
	}

sub _write ( $self, $target ) {
	LinguINI::_croak( 'No file name' ) unless defined $target and length $target;
	local( $!, $@, $\ );

	# a glob such as *STDOUT isn't a reference
	my $reference = ref $target || ref \$target eq 'GLOB';
	require Scalar::Util if $reference;
	my $handle = $reference && defined Scalar::Util::openhandle( $target );
	# an object such as a path object is a path. If it overloads anything,
	# overload.pm is already loaded.
	LinguINI::_croak( 'Not an open filehandle' )
		if $reference and ! $handle
		and ! ( ref $target and $INC{'overload.pm'} and overload::Method( $target, '""' ) );
	my $name = $handle ? 'the filehandle' : "'$target'";

	my $output = _text( $self->{data} );
	my $read = eval {
		local $SIG{__DIE__};
		LinguINI::_parse( $output, 'the output' );
		};
	LinguINI::_croak( "Could not write $name: it would not read back the same" )
		unless _same( $read, $self->{data} );

	# A handle that encodes gets characters, and everything else gets UTF-8. A
	# tied handle doesn't encode. See read_fh about the glob.
	local *HANDLE;
	*HANDLE = $target if $handle;
	my @layers = tied *HANDLE ? () : PerlIO::get_layers( *HANDLE, output => 1 );
	utf8::encode( $output ) unless @layers && $layers[-1] eq 'utf8';

	my $fh = $handle ? $target : undef;
	# as a string, since open treats some references as in-memory files
	$handle or open $fh, '>:raw', "$target" or LinguINI::_croak( "Could not open $name: $!" );
	print {$fh} $output and ( $handle or close $fh )
		or LinguINI::_croak( "Could not write $name: $!" );

	return 1;
	}

# Make the text of the data: global keys, then each section, all sorted.
# With no space after the =, a value that starts with a comment marker,
# such as the one from "e=; x", reads back the same.
sub _text ( $data ) {
	my $global = $data->{+LinguINI::GLOBAL} // {};
	my $output = join '', map "$_=$global->{$_}\n", sort keys %$global;
	# only a blank line keeps this from being the file's byte order mark
	$output = "\n$output" if $output =~ /\A\x{FEFF}/;

	foreach my $name ( sort grep $_ ne LinguINI::GLOBAL, keys %$data ) {
		$output .= "\n" if $output ne '';
		$output .= join '', "[$name]\n", map "$_=$data->{$name}{$_}\n", sort keys $data->{$name}->%*;
		}
	return $output;
	}

# true if the two have the same sections, keys, and strings
sub _same ( $got, $want ) {
	return if ! ref $got or keys %$got != keys %$want;
	foreach my $name ( keys %$want ) {
		my( $read, $data ) = ( $got->{$name}, $want->{$name} );
		return if ! ref $read or keys %$read != keys %$data
			or grep ref $data->{$_} || ! defined $read->{$_} || $read->{$_} ne $data->{$_}, keys %$data;
		}
	return 1;
	}

# Return the value as a string, or die if it wouldn't read back the same
sub _checked ( $section, $key, $value ) {
	$_ //= '' foreach $section, $key;
	LinguINI::_croak( "No value for '$key'" ) unless defined $value;
	LinguINI::_croak( "Could not set '$key': the value is a reference" ) if ref $value;

	my $string = "$value";
	my $header = $section eq LinguINI::GLOBAL ? '' : "[$section]\n";

	# the key goes first, where the parser would take a byte order mark from
	# it, and the header after it
	local $@;
	my $read = eval {
		local $SIG{__DIE__};  # the caller's hook is for the real error
		LinguINI::_parse( "$key=$string\n$header", 'set' );
		};
	my $got = $read->{+LinguINI::GLOBAL}{$key};
	my $where = $section eq LinguINI::GLOBAL ? '' : " in section '$section'";
	LinguINI::_croak( "Could not set '$key'$where: it would not read back the same" )
		if ref $section or ref $key or ! defined $got or $got ne $string
		or $header ne '' && ! $read->{$section};

	return $string;
	}

__PACKAGE__;
