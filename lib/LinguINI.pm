package LinguINI;
use v5.36;

our $VERSION = '0.001_01';

=encoding utf8

=head1 NAME

LinguINI - A lean INI file reader

=cut

sub read_string( $class, $text = undef ) {
	_croak( 'No text to parse' ) unless defined $text;
	return _parse( $text, 'the string' );
	}

sub _parse( $text, $source ) {
	_croak( "Could not parse $source: it looks like undecoded UTF-16" )
		if $text =~ /\A(?:\xFF\xFE|\xFE\xFF)/ && index( $text, "\0" ) >= 0;

	$text =~ s/\A(?:\xEF\xBB\xBF|\x{FEFF})//;
	$text =~ s/\r\n?/\n/g if index( $text, "\r" ) >= 0;
	$text =~ s/[ \t][;#](?:[ \t][^\n]*)?(?=\n|\z)//g;

	my %config;
	my $section;
	my $number = 0;

	foreach my $line ( split /\n/, $text ) {
		$number++;

		if( $line =~ /^[ \t]*([^= \t;#\[](?:[^=]*[^= \t])?)[ \t]*=[ \t]*(.*[^ \t]|)/ ) {
			( $section //= $config{''} //= {} )->{$1} = $2;
			}
		elsif( $line =~ /^[ \t]*(?:[;#]|\z)/ ) {
			next;
			}
		elsif( $line =~ /^[ \t]*\[[ \t]*([^\] \t](?:[^\]]*[^\] \t])?)[ \t]*\][ \t]*(?:[;#]|\z)/ ) {
			$section = $config{$1} //= {};
			}
		else {
			_croak( "Syntax error at line $number of $source: '$line'" );
			}
		}

	return \%config;
	}

sub _croak( $message ) {
	require Carp;
	Carp::croak( $message );
	}

=head1 SOURCE AVAILABILITY

This source is in GitHub:

	https://github.com/briandfoy/linguini

=head1 AUTHOR

brian d foy, C<< <briandfoy@pobox.com> >>

=head1 COPYRIGHT AND LICENSE

Copyright © 2026-2026, brian d foy, All Rights Reserved.

You may redistribute this under the terms of the Artistic License 2.0.

=cut

__PACKAGE__;
