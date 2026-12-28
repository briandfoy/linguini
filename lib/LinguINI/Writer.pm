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

Copyright © 2026, brian d foy, All Rights Reserved.

You may redistribute this under the terms of the Artistic License 2.0.

=cut

sub _set( $self, $section, $key, $value ) {
	my $string = _checked( $section, $key, $value );
	$self->{data}{$section}{$key} = $string;
	return;
	}

# a section object doesn't know its name, and the key is checked the same
# way in any section
sub _set_in_section( $self, $key, $value ) {
	my $string = _checked( LinguINI::GLOBAL, $key, $value );
	$self->{$key} = $string;
	return;
	}

sub _write( $self, $target ) {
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

	my $output = _merge( $self->{data}, $self->{text} );
	my $read = eval {
		local $SIG{__DIE__};
		LinguINI::_parse( $output, 'the output' );
		};
	LinguINI::_croak( "Could not write $name: it would not read back the same" )
		unless _same( $read, $self->{data} );
	LinguINI::_croak( "Could not write $name: its text was decoded, so write to a filehandle with an encoding layer" )
		if ! $handle and $self->{decoded} and $output =~ /[^\x00-\x7F]/;
	LinguINI::_croak( "Could not write $name: it has wide characters" )
		if ! $handle and $output =~ /[^\x00-\xFF]/;

	my $fh = $handle ? $target : undef;
	# as a string, since open treats some references as in-memory files
	$handle or open $fh, '>:raw', "$target" or LinguINI::_croak( "Could not open $name: $!" );
	print {$fh} $output and ( $handle or close $fh )
		or LinguINI::_croak( "Could not write $name: $!" );

	$self->{text} = $output;
	return;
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
	my $section = LinguINI::GLOBAL;
	foreach my $i ( 1 .. $#lines ) {
		my $line = $lines[$i] =~ s/[\r\n]+\z//r;
		$line =~ s/[ \t][;#](?:[ \t].*)?\z//;

		$found{$section}{$1} = [ $section, $1, $i, $-[2], $+[2], $2 ], $after{$section} = $i, next
			if $line =~ /\A[ \t]*([^= \t;#\[](?:[^=]*[^= \t])?)[ \t]*=[ \t]*(.*[^ \t]|)/;
		$after{$section = $1} = $i
			if $line =~ /\A[ \t]*\[[ \t]*([^\]]*[^\] \t])/;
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
		my $i = $after{$name} // ( $name eq LinguINI::GLOBAL ? 0 : undef );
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
		if $output ne $bom and $output !~ /(?:\A\Q$bom\E|(?>\r\n?|\n))[ \t]*(?>\r\n?|\n)\z/;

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
	LinguINI::_croak( "No value for '$key'" ) unless defined $value;
	LinguINI::_croak( "Could not set '$key': the value is a reference" ) if ref $value;

	my $string = "$value";
	my $header = $section eq LinguINI::GLOBAL ? '' : "[$section]\n";

	# the key goes first, where the parser would take a byte order mark from
	# it, and the header after it
	local $@;
	my $read = eval {
		local $SIG{__DIE__};  # the caller's hook is for the real error
		LinguINI::_parse( "$key = $string\n$header", 'set' );
		};
	my $got = $read->{+LinguINI::GLOBAL}{$key};
	LinguINI::_croak( "Could not set '$key': it would not read back the same" )
		if ref $section or ref $key or ! defined $got or $got ne $string
		or $header ne '' && ! $read->{$section};

	return $string;
	}

__PACKAGE__;
