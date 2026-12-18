package Date::DayOfWeek::Lore;
use strict;
use warnings;
use Carp;
use Storable ();
use Date::DayOfWeek::DataFile qw( find_data_files read_data_file );
use Date::DayOfWeek::Cycle ();

require Exporter;
our @ISA       = qw(Exporter);
our @EXPORT_OK = qw( lore traditions tradition_info lore_values cycles
    lore_names lore_data validate_lore );
our $VERSION   = '1.49';

# Date::DayOfWeek re-exports lore() and the listing functions; errors
# should name the caller's line, not a line in Date::DayOfWeek.
our @CARP_NOT = qw( Date::DayOfWeek );

# Fields traditions() can filter on.
my %FILTER = map { $_ => 1 } qw( name title summary region era cycle verified full_text notes );

# Top-level keys a tradition file may have. variants, options, splits and
# conditions are reserved for the extra inputs (issue #55).
my %REQUIRED = map { $_ => 1 } qw( name title rows sources );
my %OPTIONAL = map { $_ => 1 } qw( summary region era cycle full_text notes
    verified variants options splits conditions );
my %GRADE    = map { $_ => 1 } qw( A B C );

my %cache;

sub lore_names {
    return sort keys %{ find_data_files('Lore') };
}

sub lore_data {
    return Storable::dclone( _tradition( shift, 'lore_data' ) );
}

# The checked data for one tradition, read once and kept. Not a copy:
# callers must not change it.
sub _tradition {
    my ( $name, $function ) = @_;
    croak "$function() needs a tradition name" unless defined $name;
    croak "Tradition names are lower-case letters, digits and underscores, not '$name'"
        unless $name =~ /^[a-z0-9_]+$/;
    return $cache{$name} if $cache{$name};

    my $path = find_data_files('Lore')->{$name};
    if ( !$path ) {
        my @known = lore_names();
        my $near  = _closest( $name, @known );
        croak "No tradition named '$name'. "
            . ( defined $near ? "Did you mean '$near'?" : 'Known: ' . ( join( ', ', @known ) || 'none' ) );
    }
    my $data = read_data_file($path);
    validate_lore( $data, $path, $name );
    return $cache{$name} = $data;
}

# The known name nearest to $name, if it is near enough to be a typo:
# at most 2 edits, or a third of the name's length.
sub _closest {
    my ( $name, @known ) = @_;
    my ( $best, $best_d );
    for my $k (@known) {
        my $d = _edit_distance( $name, $k );
        ( $best, $best_d ) = ( $k, $d ) if !defined $best_d || $d < $best_d;
    }
    my $limit = length($name) / 3;
    $limit = 2 if $limit < 2;
    return defined $best_d && $best_d <= $limit ? $best : undef;
}

# Levenshtein distance
sub _edit_distance {
    my ( $s, $t ) = @_;
    my @prev = 0 .. length $t;
    for my $i ( 1 .. length $s ) {
        my @cur = ($i);
        for my $j ( 1 .. length $t ) {
            my $cost = substr( $s, $i - 1, 1 ) eq substr( $t, $j - 1, 1 ) ? 0 : 1;
            my $best = $prev[$j] + 1;
            $best = $cur[ $j - 1 ] + 1     if $cur[ $j - 1 ] + 1 < $best;
            $best = $prev[ $j - 1 ] + $cost if $prev[ $j - 1 ] + $cost < $best;
            push @cur, $best;
        }
        @prev = @cur;
    }
    return $prev[-1];
}

# --- lore() and the listing functions (issue #54) ---

sub lore {
    my ( $date, $name, $opt ) = _lore_args(@_);
    if ( !defined $name ) {
        my %all;
        for my $n ( lore_names() ) {
            my ($text) = _lookup( _tradition( $n, 'lore' ), $n, $date, {} );
            $all{$n} = $text if defined $text;
        }
        return \%all;
    }
    my @found = _lookup( _tradition( $name, 'lore' ), $name, $date, $opt );
    return wantarray ? @found : $found[0];
}

# ( [day, month, year], name or undef, { options } )
sub _lore_args {
    my @args = @_;
    my @date;
    if ( @args && ref $args[0] ) {
        @date = Date::DayOfWeek::_from_object( shift @args );
    }
    elsif ( @args >= 3 && !grep { !defined || ref || !/^[-+]?\d+$/ } @args[ 0 .. 2 ] ) {
        @date = splice @args, 0, 3;
    }
    elsif ( @args && defined $args[0] && !ref $args[0] && $args[0] =~ /^[-+]?\d/ ) {
        croak "lore() takes a day, month and year, or a date object, or nothing for today, then a tradition name";
    }
    else {
        my ( $d, $m, $y ) = ( localtime(time) )[ 3, 4, 5 ];
        @date = ( $d, $m + 1, $y + 1900 );
    }
    croak "Not a valid date (day, month, year): " . join( ', ', map { Date::DayOfWeek::_show($_) } @date )
        unless Date::DayOfWeek::valid_date(@date);

    # A tradition name comes next if what is left is an odd number of
    # arguments, or if the next one names a tradition.
    my $name;
    $name = shift @args
        if @args % 2
        || ( @args && defined $args[0] && !ref $args[0] && find_data_files('Lore')->{ $args[0] } );
    croak "lore() options need a tradition name" if @args && !defined $name;
    croak "lore() options come in name => value pairs" if @args % 2;
    return ( \@date, $name, {@args} );
}

# The row for a date: ( text, extra fields ), or () if there is none.
sub _lookup {
    my ( $data, $name, $date, $opt ) = @_;
    _check_options( $data, $name, $opt );
    my $position = Date::DayOfWeek::Cycle::cycle_position( $data->{cycle} || 'weekday', @$date );
    my $row = $data->{rows}{$position};
    return defined $row ? _flatten($row) : ();
}

sub _check_options {
    my ( $data, $name, $opt ) = @_;
    for my $key ( sort keys %$opt ) {
        my @has = _option_names($data);
        croak "Tradition '$name' has no option '$key'. It has: " . ( @has ? join( ', ', @has ) : 'none' );
    }
    return;
}

# The options lore() accepts for a tradition.
sub _option_names {
    my $data = shift;
    return ();
}

# A row as ( text, extra fields ). A list of lines is joined with spaces
# and also given as 'lines'.
sub _flatten {
    my $row = shift;
    if ( ref $row eq 'ARRAY' ) {
        return ( join( ' ', @$row ), lines => [@$row] );
    }
    if ( ref $row eq 'HASH' ) {
        my %extra = %$row;
        my ( $text, @more ) = _flatten( delete $extra{text} );
        return ( $text, @more, map { $_ => $extra{$_} } sort keys %extra );
    }
    return ($row);
}

sub traditions {
    croak "traditions() takes field => value pairs, such as cycle => 'weekday'" if @_ % 2;
    my %want = @_;
    for my $field ( sort keys %want ) {
        croak "traditions() cannot filter on '$field'. It can filter on: " . join( ', ', sort keys %FILTER )
            unless $FILTER{$field};
    }
    return lore_names() unless %want;

    my @names;
NAME: for my $name ( lore_names() ) {
        my $info = _info( _tradition( $name, 'traditions' ) );
        for my $field ( keys %want ) {
            my ( $have, $want ) = ( $info->{$field}, $want{$field} );
            next NAME unless defined $have;
            next NAME unless ref $want eq 'Regexp' ? $have =~ $want : $have eq $want;
        }
        push @names, $name;
    }
    return @names;
}

sub tradition_info {
    return Storable::dclone( _info( _tradition( shift, 'tradition_info' ) ) );
}

# Everything about a tradition except its rows, with the defaults filled in.
sub _info {
    my $data = shift;
    my %info = %$data;
    delete $info{rows};
    $info{cycle}    = 'weekday' unless defined $info{cycle};
    $info{verified} = $info{verified} ? 1 : 0;
    $info{options}  = $data->{options} || {};
    $info{variants} = [ sort keys %{ $data->{variants} || {} } ];
    $info{splits}   = $data->{splits} || {};
    $info{conditions} = $data->{conditions} || [];
    return \%info;
}

sub lore_values {
    my $name = shift;
    my $data = _tradition( $name, 'lore_values' );
    croak "lore_values() options come in name => value pairs" if @_ % 2;
    my %opt = @_;
    _check_options( $data, $name, \%opt );
    my $cycle = Date::DayOfWeek::Cycle::cycle_info( $data->{cycle} || 'weekday' );
    my @values;
    for my $position ( @{ $cycle->{names} } ) {
        my $row = $data->{rows}{$position};
        push @values, $position => ( _flatten($row) )[0] if defined $row;
    }
    return @values;
}

sub cycles {
    return Date::DayOfWeek::Cycle::cycle_names();
}

sub validate_lore {
    my ( $data, $where, $expect ) = @_;
    $where = 'tradition' unless defined $where;
    my $fail = sub { croak "Lore file $where: $_[0]" };

    $fail->('must be a JSON object') unless ref $data eq 'HASH';
    for my $key ( sort keys %REQUIRED ) {
        $fail->("missing '$key'") unless exists $data->{$key};
    }
    for my $key ( sort keys %$data ) {
        $fail->("unknown key '$key'") unless $REQUIRED{$key} || $OPTIONAL{$key};
    }

    my $name = $data->{name};
    $fail->("'name' must be lower-case letters, digits and underscores")
        unless defined $name && !ref $name && $name =~ /^[a-z0-9_]+$/;
    $fail->("'name' is '$name' but the file is named '$expect'")
        if defined $expect && $name ne $expect;

    for my $key (qw( title summary region era full_text notes )) {
        next unless exists $data->{$key};
        $fail->("'$key' must be text") if !defined $data->{$key} || ref $data->{$key}
            || $data->{$key} !~ /\S/;
    }

    my $cycle = exists $data->{cycle} ? $data->{cycle} : 'weekday';
    $fail->("'cycle' must be text") if !defined $cycle || ref $cycle;
    my $positions = _positions($cycle) or $fail->("unknown cycle '$cycle'");
    my %valid = map { $_ => 1 } @$positions;

    my $rows = $data->{rows};
    $fail->("'rows' must be an object") unless ref $rows eq 'HASH';
    $fail->("'rows' is empty") unless %$rows;
    for my $key ( sort keys %$rows ) {
        $fail->("row '$key' is not a position in the $cycle cycle ("
            . join( ', ', @$positions ) . ')') unless $valid{$key};
        _check_row( $rows->{$key}, "row '$key'", $fail );
    }

    my $sources = $data->{sources};
    $fail->("'sources' must be a list") unless ref $sources eq 'ARRAY';
    $fail->("'sources' must have at least one source") unless @$sources;
    for my $i ( 0 .. $#$sources ) {
        my $s = $sources->[$i];
        my $n = $i + 1;
        $fail->("source $n must be an object") unless ref $s eq 'HASH';
        $fail->("source $n needs a 'url' or a 'citation'")
            unless grep { defined $s->{$_} && !ref $s->{$_} && $s->{$_} =~ /\S/ } qw( url citation );
        $fail->("source $n: 'url' must start with http:// or https://")
            if defined $s->{url} && $s->{url} !~ m{^https?://\S+$};
        $fail->("source $n: 'grade' must be A, B or C")
            if exists $s->{grade} && !( defined $s->{grade} && $GRADE{ $s->{grade} } );
    }

    if ( exists $data->{verified} ) {
        my $v = $data->{verified};
        $fail->("'verified' must be true or false")
            unless JSON::PP::is_bool($v) || ( defined $v && !ref $v && $v =~ /^[01]$/ );
    }

    for my $key (qw( variants options splits )) {
        $fail->("'$key' must be an object")
            if exists $data->{$key} && ref $data->{$key} ne 'HASH';
    }
    $fail->("'conditions' must be a list")
        if exists $data->{conditions} && ref $data->{conditions} ne 'ARRAY';

    return 1;
}

# A row is a line of text, a list of lines, or an object with 'text'.
sub _check_row {
    my ( $row, $what, $fail ) = @_;
    if ( ref $row eq 'ARRAY' ) {
        $fail->("$what is an empty list") unless @$row;
        for (@$row) {
            $fail->("$what: every line must be text") if !defined || ref || !/\S/;
        }
    }
    elsif ( ref $row eq 'HASH' ) {
        $fail->("$what needs 'text'") unless exists $row->{text};
        _check_row( $row->{text}, "$what 'text'", $fail );
    }
    elsif ( !defined $row || ref $row || $row !~ /\S/ ) {
        $fail->("$what must be text, a list of lines, or an object with 'text'");
    }
    return;
}

# The position names of a cycle (Date::DayOfWeek::Cycle), or undef if
# there is no such cycle.
sub _positions {
    my $cycle = shift;
    return undef unless defined $cycle && $cycle =~ /^[a-z0-9_]+$/;
    my $info = eval { Date::DayOfWeek::Cycle::cycle_info($cycle) } or return undef;
    return $info->{names};
}

1;

__END__

=head1 NAME

Date::DayOfWeek::Lore - load the weekday traditions from their data files

=head1 SYNOPSIS

    use Date::DayOfWeek::Lore qw( lore traditions tradition_info lore_values cycles );

    print lore( 23, 12, 2026, 'wedding' );   # "Wednesday the best day of all"
    print lore( $datetime, 'wedding' );      # any date object
    print lore('wedding');                   # today
    my $all = lore( 23, 12, 2026 );          # { tradition => text, ... } for that day

    my @names = traditions();                # every tradition, sorted
    my @ghana = traditions( region => qr/Ghana/ );
    my $info  = tradition_info('wedding');   # title, region, sources, ...
    my %rows  = lore_values('wedding');      # monday => "Monday for wealth", ...
    my @cycle = cycles();                    # 'weekday', and any other cycles

    use Date::DayOfWeek::Lore qw( lore_names lore_data validate_lore );
    my $data = lore_data('wedding');         # the raw data, checked
    validate_lore( $my_data, 'my.json' );    # croaks if something is wrong

=head1 DESCRIPTION

Every weekday tradition (a rhyme, a set of day names, a list of omens) is a
JSON data file, not a module. This module finds those files, checks them,
and reads them for a date with L</lore>. L<Date::DayOfWeek> exports the
same functions, so C<use Date::DayOfWeek qw(lore)> works too.

The files live in C<Date/DayOfWeek/Lore/> under any directory on C<@INC>
(see L<Date::DayOfWeek::DataFile>). How to write one is in
L<Date::DayOfWeek::Lore::Authoring>.

=head2 The file format

    {
      "name":    "wedding",
      "title":   "Wedding days",
      "summary": "Which weekday to marry on.",
      "region":  "England, Ireland, United States",
      "era":     "in print by 1906",
      "cycle":   "weekday",
      "rows": {
        "monday":    "Monday for wealth",
        "wednesday": "Wednesday the best day of all"
      },
      "full_text": "Monday for wealth,\nTuesday for health, ...",
      "sources":   [ { "url": "https://...", "grade": "B", "note": "..." } ],
      "verified":  true
    }

=over 4

=item name, title, rows, sources

Required. C<name> is the file name without C<.json>: lower-case letters,
digits and underscores.

=item rows

One entry per position in the cycle. For the weekday cycle the keys are
C<sunday> to C<saturday>. A row is a line of text, a list of lines (for a
day with two lines, such as the Sabbath child), or an object with a C<text>
entry and any other fields (for example C<meaning>). A missing day means the
tradition says nothing about that day.

=item sources

At least one. Each has a C<url> (http or https) or a C<citation> (a book or
article), and may have a C<grade> (C<A>, C<B> or C<C>) and a C<note>.

=item summary, region, era, full_text, notes

Optional text.

=item cycle

Optional. C<weekday> is the default. Any cycle known to
L<Date::DayOfWeek::Cycle> may be named, and then the row keys are that
cycle's position names.

=item verified

Optional, true or false. False means the wording is not confirmed yet.

=item variants, options, splits, conditions

Reserved for the extra inputs planned in issue #55 (other wordings, male and
female names, a Wednesday split at a given hour, rules such as "Tuesday the
13th"). For now they are only checked for the right kind of JSON value.

=back

Any other key is an error, so a misspelled key is caught.

=head2 Traditions in this distribution

None yet. The first ones (Birthday, Nails and Sneeze, as data files) come
in version 2.000. The planned traditions are listed on the roadmap; see the
README.

=head1 FUNCTIONS

=head2 lore

    my $text = lore( $day, $month, $year, $name, %options );
    my $text = lore( $date_object, $name, %options );
    my $text = lore( $name, %options );        # today
    my ( $text, %extra ) = lore( $day, $month, $year, $name );
    my $all  = lore( $day, $month, $year );    # every tradition

What tradition C<$name> says about the date. The date is a day, month and
year, a date object (read the same way as L<Date::DayOfWeek/dayofweek>
reads one), or nothing for today.

In scalar context the answer is the text. A row of two or more lines comes
back joined with spaces. A day the tradition says nothing about gives
C<undef>.

In list context the answer is the text, then the row's other fields as
name => value pairs: C<lines> for a row of several lines, and anything else
the row has (such as C<meaning>). A day with nothing gives an empty list.

    my ( $text, %extra ) = lore( 19, 12, 2026, 'wedding' );

With no name, the answer is a hash reference of every tradition that has
something to say about the date, name => text.

Options come after the name. Which ones a tradition takes is in
C<< tradition_info($name)->{options} >>.

=head2 traditions

    my @names = traditions();
    my @names = traditions( cycle => 'weekday' );
    my @names = traditions( region => qr/Ghana/, verified => 1 );

The names of the traditions, sorted. With field => value pairs, only the
traditions where every field matches: a string matches exactly, a C<qr//>
matches as a regular expression. The fields are C<name>, C<title>,
C<summary>, C<region>, C<era>, C<cycle> (C<weekday> if the file does not
say), C<verified> (1 or 0), C<full_text> and C<notes>. A tradition without
the field does not match.

=head2 tradition_info

    my $info = tradition_info('wedding');
    print $info->{title}, ' (', $info->{region}, ")\n";

Everything about a tradition except its rows, as a hash reference: C<name>,
C<title>, C<cycle> and C<sources> always, C<verified> as 1 or 0, any of
C<summary>, C<region>, C<era>, C<full_text> and C<notes> the file has, and
C<options>, C<variants> (a list of names), C<splits> and C<conditions>,
which are empty when the tradition has none. It is a copy.

=head2 lore_values

    my @pairs = lore_values('wedding');
    my %rows  = lore_values('wedding');

Every row of the tradition, as position => text pairs in cycle order
(C<sunday> first, for the weekday cycle). Positions with no row are left
out. Takes the same options as L</lore>.

=head2 cycles

    my @cycles = cycles();

The names of every cycle, sorted: C<weekday> and any cycle files installed.
The same as L<Date::DayOfWeek::Cycle/cycle_names>.

=head2 lore_names

    my @names = lore_names();

The names of every tradition installed, sorted.

=head2 lore_data

    my $data = lore_data('wedding');

The tradition's data as a hash reference, checked by L</validate_lore>. Each
call returns a fresh copy, so changing it does not change what later calls
see. Files are read once and kept.

=head2 validate_lore

    validate_lore( $data );
    validate_lore( $data, $file_name );
    validate_lore( $data, $file_name, $expected_name );

Checks a tradition's data against the format above. Returns 1, or croaks
with the file name (if given) and the first problem found. With
C<$expected_name>, the C<name> inside must match it.

=head1 ERRORS

=over 4

=item lore_data() needs a tradition name

=item Tradition names are lower-case letters, digits and underscores, not '...'

=item No tradition named '...'. Did you mean '...'?

=item No tradition named '...'. Known: ...

No data file of that name was found on C<@INC>. If a known name is close
(a typo away), the message suggests it; otherwise it lists the names that
were found.

=item lore() takes a day, month and year, or a date object, or nothing for today, then a tradition name

=item Not a valid date (day, month, year): ...

=item Cannot get a date from ...

See L<Date::DayOfWeek/ERRORS>.

=item lore() options come in name => value pairs

=item lore_values() options come in name => value pairs

=item lore() options need a tradition name

=item Tradition '...' has no option '...'. It has: ...

=item tradition_info() needs a tradition name

=item lore_values() needs a tradition name

=item traditions() takes field => value pairs, such as cycle => 'weekday'

=item traditions() cannot filter on '...'. It can filter on: ...

=item Lore file ...: ...

The file (or data) breaks the format. The message names the problem, for
example C<missing 'sources'>, C<unknown key 'sourse'>, C<row 'funday' is not
a position in the weekday cycle>, or C<source 1 needs a 'url' or a
'citation'>.

=back

Errors from reading the file itself (missing, not JSON) are described in
L<Date::DayOfWeek::DataFile>.

=head1 SEE ALSO

L<Date::DayOfWeek>, L<Date::DayOfWeek::DataFile>,
L<Date::DayOfWeek::Lore::Authoring>

=head1 AUTHOR

Rich Bowen (rbowen@rcbowen.com)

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
