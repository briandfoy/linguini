package LinguINI;
use v5.36;

our $VERSION = '0.001_01';

=encoding utf8

=head1 NAME

LinguINI - A lean INI file reader

=cut

sub read_file( $class, $path = undef ) {
	_croak( 'No file name' ) unless defined $path and length $path;

	local $!;
	open my $fh, '<', $path or _croak( "Could not open '$path': $!" );

	local $/;
	$! = 0;
	my $text = readline $fh;
	my $error = $!;
	_croak( "Could not read '$path': $error" ) if $error and ( ! defined $text or $fh->error > 0 );

	return _parse( $text // '', $path );
	}

sub read_handle( $class, $fh = undef ) {
	local $!;
	require Scalar::Util;
	_croak( 'Not an open filehandle' ) unless defined Scalar::Util::openhandle( $fh );

	local $/;
	$! = 0;
	my $text = readline $fh;
	my $error = $!;
	_croak( "Could not read the filehandle: $error" ) if $error and ( ! defined $text or $fh->error > 0 );

	return _parse( $text // '', 'the filehandle' );
	}

sub read_string( $class, $text = undef ) {
	_croak( 'No text to parse' ) unless defined $text;
	return _parse( $text, 'the string' );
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

		( $section //= $config{''} //= {} )->{$1} = $2, next
			if $line =~ /^[ \t]*([^= \t;#\[](?:[^=]*[^= \t])?)[ \t]*=[ \t]*(.*[^ \t]|)/;
		next if $line =~ /^[ \t]*(?:[;#]|\z)/;
		$section = $config{$1} //= {}, next
			if $line =~ /^[ \t]*\[[ \t]*([^\] \t](?:[^\]]*[^\] \t])?)[ \t]*\][ \t]*(?:[;#]|\z)/;
		_croak( "Syntax error at line $number of $source: '$line'" );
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

Copyright © 2026, brian d foy, All Rights Reserved.

You may redistribute this under the terms of the Artistic License 2.0.

=cut

__PACKAGE__;
