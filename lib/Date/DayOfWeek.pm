package Date::DayOfWeek;
use Date::Doomsday qw();
use strict;
use warnings;
use Carp;
use Scalar::Util ();

require Exporter;
our ( @ISA, @EXPORT, @EXPORT_OK, $VERSION );
@ISA = qw(Exporter);

@EXPORT = qw( dayofweek );
@EXPORT_OK = qw( dayname is_leap days_in_month valid_date );
$VERSION = '1.28';

# Docs {{{

=head1 NAME

Date::DayOfWeek - Determine the day of the week for any date.

=head1 SYNOPSIS

  use Date::DayOfWeek;
  $dow = dayofweek( 25, 10, 1971 ); # dd, mm, yyyy

=head1 DESCRIPTION

Calculates the day of the week for any date in the Gregorian calendar.
Dates before the Gregorian calendar began (1582 in the first countries to
adopt it) are worked out as if the calendar had always existed. That is
called the proleptic Gregorian calendar.
Based on the Doomsday algorithm of John Conway.

=cut

#}}}

# sub dayofweek {{{

=head1 dayofweek

    $dow = dayofweek( 25, 10, 1971 );
    $dow = dayofweek( 4, 7, 1776 );

Returns the day of the week for any date in any year (0 and negative years
included, in the proleptic Gregorian calendar).

Month should be in the range 1..12. A bad month or year, or a day that is not
a number, croaks.

The day is not checked against the length of the month. Day 35 of September
gives the weekday of October 5. L<Date::Passover> relies on that, and
passes fractional days too (which are truncated). Use C<valid_date> first if
you want to reject February 30.

The day of week that is returned is an integer in the range 0..6, with 0 =
sunday, 1 = monday, etc.

=cut

sub dayofweek {
    # A DateTime (or anything else with day, month and year methods) is
    # fine in place of the three numbers. DateTime is never loaded here.
    @_ = _from_object(@_) if @_ == 1 && ref $_[0];
    croak "dayofweek() takes three arguments: day, month, year" if @_ != 3;
    my ($day, $month, $year) = @_;

    croak "Day must be a number, not " . _show($day)
        unless defined $day && $day =~ /^[-+]?\d+(?:\.\d+)?$/;
    croak "Month must be an integer from 1 to 12, not " . _show($month)
        unless defined $month && $month =~ /^\+?\d+$/ && $month >= 1 && $month <= 12;
    croak "Year must be an integer, not " . _show($year)
        unless defined $year && $year =~ /^[-+]?\d+$/;

    # When is doomsday this year?
    my $doomsday = Date::Doomsday::doomsday( $year );

    # And when is doomsday this month?

    my @base = ( 0, 0, 7, 4, 9, 6, 11, 8, 5, 10, 7, 12 );
    @base[0,1] = is_leap($year) ? (32,29) : (31,28);

    # And how far after that are we?
    my $on = $day - $base[$month - 1];
    $on = $on % 7;
    
    # So, the day of the week should be doomsday, plus however far on we are
    return ($doomsday + $on) % 7;
} # }}}

my @NAMES = qw( Sunday Monday Tuesday Wednesday Thursday Friday Saturday );

sub dayname {
    my $dow = @_ == 1 && !ref $_[0] ? shift : dayofweek(@_);
    croak "Weekday number must be an integer from 0 to 6, not " . _show($dow)
        unless defined $dow && $dow =~ /^[0-6]$/;
    return $NAMES[$dow];
}

sub _from_object {
    my $object = shift;
    croak "Cannot get a date from " . ref($object)
        . ": it needs day, month and year methods"
        unless Scalar::Util::blessed($object)
        && $object->can('day') && $object->can('month') && $object->can('year');
    return ( $object->day, $object->month, $object->year );
}

# Gregorian leap year rule: every 4th year, except every 100th, except
# every 400th.
sub is_leap {
    my $year = shift;
    return ( ( $year % 4 == 0 && $year % 100 != 0 ) || $year % 400 == 0 ) ? 1 : 0;
}

sub _show {
    my $value = shift;
    return defined $value ? "'$value'" : 'undef';
}

# Number of days in a month. Used by valid_date and by the rhyme modules.
sub days_in_month {
    my ( $month, $year ) = @_;
    return 29 if $month == 2 && is_leap($year);
    return ( 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 )[ $month - 1 ];
}

# True when day/month/year is a real date in the proleptic Gregorian
# calendar.
sub valid_date {
    my ( $day, $month, $year ) = @_;
    return 0 unless @_ == 3;
    return 0 unless defined $day && defined $month && defined $year;
    return 0 unless $day =~ /^\+?\d+$/ && $month =~ /^\+?\d+$/
        && $year =~ /^[-+]?\d+$/;
    return 0 if $month < 1 || $month > 12;
    return 0 if $day < 1 || $day > days_in_month( $month, $year );
    return 1;
}

# The three rhyme modules share this: no arguments means today, otherwise
# a real day, month and year are required.
sub _date_or_today {
    my $caller = shift;
    @_ = _from_object(@_) if @_ == 1 && ref $_[0];
    if ( !@_ ) {
        my ( $d, $m, $y ) = ( localtime(time) )[ 3, 4, 5 ];
        return ( $d, $m + 1, $y + 1900 );
    }
    croak "$caller() takes a day, month and year, or no arguments for today"
        if @_ != 3;
    croak "Not a valid date (day, month, year): "
        . join( ', ', map { _show($_) } @_ )
        unless valid_date(@_);
    return @_;
}

=head1 AUTHOR

Rich Bowen (rbowen@rcbowen.com)

=head1 See Also

Date::Doomsday

Date::DayOfWeek::Birthday, Date::DayOfWeek::Nails, and
Date::DayOfWeek::Birthday

Date::Christmas

=cut

1;


=head1 LICENSE

Copyright 2001-2026 Rich Bowen.

Licensed under the Apache License, Version 2.0 (the "License"); you may
not use this file except in compliance with the License. You may obtain a
copy of the License in the F<LICENSE> file, or at
L<https://www.apache.org/licenses/LICENSE-2.0>.

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS, WITHOUT
WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the
License for the specific language governing permissions and limitations
under the License.

=cut
