package Date::DayOfWeek::Lore;
use strict;
use warnings;
use Carp;
use Storable ();
use Date::DayOfWeek::DataFile qw( find_data_files read_data_file );
use Date::DayOfWeek::Cycle ();

require Exporter;
our @ISA       = qw(Exporter);
our @EXPORT_OK = qw( lore_names lore_data validate_lore );
our $VERSION   = '1.47';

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
    my $name = shift;
    croak "lore_data() needs a tradition name" unless defined $name;
    croak "Tradition names are lower-case letters, digits and underscores, not '$name'"
        unless $name =~ /^[a-z0-9_]+$/;
    if ( !$cache{$name} ) {
        my $path = find_data_files('Lore')->{$name}
            or croak "No tradition named '$name'. Known: "
            . ( join( ', ', lore_names() ) || 'none' );
        my $data = read_data_file($path);
        validate_lore( $data, $path, $name );
        $cache{$name} = $data;
    }
    return Storable::dclone( $cache{$name} );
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

    use Date::DayOfWeek::Lore qw( lore_names lore_data validate_lore );

    my @names = lore_names();             # every tradition installed
    my $data  = lore_data('wedding');     # its data, checked
    print $data->{rows}{wednesday};       # "Wednesday the best day of all"

    validate_lore( $my_data, 'my.json' ); # croaks if something is wrong

=head1 DESCRIPTION

Every weekday tradition (a rhyme, a set of day names, a list of omens) is a
JSON data file, not a module. This module finds those files, checks them,
and hands back their contents. Later versions add C<lore()>, which reads a
tradition for a date (see the roadmap in the README).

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

=item No tradition named '...'. Known: ...

No data file of that name was found on C<@INC>. The message lists the names
that were found.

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
