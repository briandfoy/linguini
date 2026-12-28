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
	return;
	}

# a section object doesn't know its name, and the key is checked the same
# way in any section
sub _set_in_section ( $self, $key, $value ) {
	my $string = _checked( LinguINI::GLOBAL, $key, $value );
	$self->{$key} = $string;
	return;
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

	my $output = _merge( $self->{data}, $self->{text} );
	my $read = eval {
		local $SIG{__DIE__};
		LinguINI::_parse( $output, 'the output' );
		};
	LinguINI::_croak( "Could not write $name: it would not read back the same" )
		unless _same( $read, $self->{data} );
	LinguINI::_croak( "Could not write $name: its text came from a handle with another encoding, so write to a filehandle with the same layer" )
		if ! $handle and $self->{other_encoding} and $output =~ /[^\x00-\x7F]/;

	# A handle that encodes gets characters, and everything else gets UTF-8. A
	# tied handle doesn't encode. See read_fh about the glob.
	local *HANDLE;
	*HANDLE = $target if $handle;
	my @layers = tied *HANDLE ? () : PerlIO::get_layers( *HANDLE, output => 1 );
	my $encoded = $output;
	utf8::encode( $encoded ) unless @layers && $layers[-1] eq 'utf8';

	my $fh = $handle ? $target : undef;
	# as a string, since open treats some references as in-memory files
	$handle or open $fh, '>:raw', "$target" or LinguINI::_croak( "Could not open $name: $!" );
	print {$fh} $encoded and ( $handle or close $fh )
		or LinguINI::_croak( "Could not write $name: $!" );

	$self->{text} = $output;
	return;
	}

# Make the text that write writes: the text that was read, with only
# what's needed to give it the data
sub _merge ( $data, $text ) {
	my $bom = $text =~ s/\A\x{FEFF}// ? "\x{FEFF}" : '';
	my( $eol ) = $text =~ /(\r\n?|\n)/;
	$eol //= "\n";

	# A copy to search, where each CR is a newline and a comment after a value
	# is on its own line. Every position in it is the same as in the text.
	my $lines = $text =~ tr/\r/\n/r;
	$lines =~ s/[ \t](?=[;#](?:[ \t\n]|\z))/\n/g
		if index( $lines, ';' ) >= 0 or index( $lines, '#' ) >= 0;

	# %found has 0 for each key with the right value, or the start and end of
	# the old value, and the new one. The last one of a repeated key decides.
	# New keys go on the line after the position in %after. The pattern has to
	# agree with the ones in _parse.
	my( %found, %after );
	my $section = LinguINI::GLOBAL;
	while( $lines =~ /^[ \t]*(?:
			([^= \t\n;#\[](?:[^=\n]*[^= \t\n])?)[ \t]*=[ \t]*([^\n]*[^ \t\n]|)
			|
			\[[ \t]*([^\]\n]*[^\] \t\n])
			)/gmx ) {
		$after{ $section = $3 } = pos $lines, next if defined $3;
		$found{$section}{$1} = $2 eq $data->{$section}{$1} ? 0
			: [ pos( $lines ) - length $2, pos $lines, $data->{$section}{$1} ];
		$after{$section} = pos $lines;
		}

	my @edits = grep ref, map values %$_, values %found;

	my @sections;
	foreach my $name ( sort keys %$data ) {
		# With as many keys as the text has, none are new. If one was added and
		# another removed, _same finds it, and write dies.
		next if $after{$name} and keys $found{$name}->%* == keys $data->{$name}->%*;
		my $added = join '', map "$_ = $data->{$name}{$_}$eol",
			grep ! exists $found{$name}{$_}, sort keys $data->{$name}->%*;
		my $at = $after{$name} // ( $name eq LinguINI::GLOBAL ? 0 : undef );
		push( @sections, "[$name]$eol$added" ), next unless defined $at;
		push @edits, [ $at, $at, $added, 1 ] if $added ne '';
		}

	# Each edit is [ start, end, new text, true for new keys ]. If two are at
	# the same place, the changed value stays first. @parts is the text before
	# edit 0, the part that edit 0 replaces, the text before edit 1, and so on,
	# to the text after the last edit. This uses unpack, since each substr on
	# decoded text can count characters from its start.
	@edits = sort { $a->[0] <=> $b->[0] } @edits;
	my( $template, $from ) = ( '', 0 );
	$template .= 'a' . ( $_->[0] - $from ) . 'a' . ( $_->[1] - $_->[0] ), $from = $_->[1]
		foreach @edits;
	my @parts = unpack $template . 'a*', $text;

	foreach my $i ( 0 .. $#edits ) {
		my( $start, undef, $new, $is_added ) = $edits[$i]->@*;
		# references into @parts, so a change to one changes the output
		my( $before, $old, $rest ) = \@parts[ 2 * $i .. 2 * $i + 2 ];

		# "a =" becomes "a = b"
		$new = " $new" if ! $is_added and $$old eq '' and $$before =~ /[ \t]=\z/;
		$$old = $new, next unless $is_added;

		# New keys go after the rest of the line, or at the start of the text.
		# All of that line is in $$rest, since the next edit is on a later line.
		$$old = $1 if $start and $$rest =~ s/\A([^\r\n]*(?:\r\n?|\n)?)//;
		$$old .= $eol if $start and $$old !~ /[\r\n]\z/;
		# a CR here and a blank LF line after it would become one CRLF
		$new .= "\n" if $eol eq "\r" and $$rest =~ /\A\n/;
		$$old .= $new;
		}

	my $output = join '', $bom, @parts;
	return $output unless @sections;

	# new sections go after a blank line, unless there's nothing before them
	$output .= $eol if $output ne $bom and $output !~ /[\r\n]\z/;
	$output .= $eol eq "\n" && $output =~ /\r\z/ ? "\r\n" : $eol
		if $output ne $bom and $output !~ /(?:\A\Q$bom\E|(?>\r\n?|\n))[ \t]*(?>\r\n?|\n)\z/;

	return $output . join $eol, @sections;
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
		LinguINI::_parse( "$key = $string\n$header", 'set' );
		};
	my $got = $read->{+LinguINI::GLOBAL}{$key};
	LinguINI::_croak( "Could not set '$key': it would not read back the same" )
		if ref $section or ref $key or ! defined $got or $got ne $string
		or $header ne '' && ! $read->{$section};

	return $string;
	}

__PACKAGE__;
