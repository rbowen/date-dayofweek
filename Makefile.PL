use ExtUtils::MakeMaker;

# See lib/ExtUtils/MakeMaker.pm for details of how to influence
# the contents of the Makefile that is written.
WriteMakefile(
    'NAME'         => 'Date::DayOfWeek',
    'VERSION_FROM' => 'lib/Date/DayOfWeek.pm',    # finds $VERSION
    'LICENSE'      => 'apache_2_0',
    'PREREQ_PM'    => {
        'Carp'       => 0,
        'Exporter'   => 0,
        'Test::More' => '0.88',
    },
    'META_MERGE'   => {
        'meta-spec' => { version => 2 },
        'resources' => {
            'repository' => {
                'type' => 'git',
                'url'  => 'https://github.com/rbowen/perl-date-time.git',
                'web'  => 'https://github.com/rbowen/perl-date-time',
            },
            'bugtracker' => {
                'web' => 'https://github.com/rbowen/perl-date-time/issues',
            },
        },
    },
);
