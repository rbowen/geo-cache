package Geo::Cache;
use strict;
use warnings;
use POSIX qw(strftime);

our $VERSION = '0.23';

my @FIELDS = qw(lat lon time name desc url urlname sym type);
my $CACHEID = 0;

=head1 NAME

Geo::Cache - Object interface for GPS waypoints

=head1 SYNOPSIS

    use Geo::Cache;
    my $wpt = Geo::Cache->new(
        lat  => '37.99815',
        lon  => '-85.302017',
        time => $time,
        name => 'GCGVW8',
        desc => 'Neither Hill nor Dale',
        sym  => 'geocache',
        type => 'Geocache|Traditional Cache',
    );
    $wpt->url('https://coord.info/GCGVW8');

    my $xml = $wpt->xml;

=head1 DESCRIPTION

Provide an object interface to Geocaching.com waypoints and/or
geocaches, using the Groundspeak GPX file as the reference for what
fields are valid.

Three output methods are provided -- C<gpx>, C<gpsdrive>, and C<loc>,
for outputting a single waypoint in one of these three formats. These
can be used in conjunction with the L<Geo::Gpx> module to produce files
of those formats.

=head1 METHODS

=head2 new

Create a new C<Geo::Cache> object. Unknown fields are ignored.

    my $wpt = Geo::Cache->new(
        lat  => '37.99815',
        lon  => '-85.302017',
        name => 'GCGVW8',
    );

=cut

sub new {
    my ( $class, %parameters ) = @_;
    my %valid = map { $_ => 1 } @FIELDS;
    delete $parameters{$_} for grep { !$valid{$_} } keys %parameters;
    return bless {%parameters}, ref($class) || $class;
}

=head2 Data methods

A data method is provided for each field: C<lat lon time name desc url
urlname sym type>. Calling the method with no argument returns the
value. Calling it with an argument sets the value.

    my $name = $cache->name;
    $cache->lon(-84.8934);

=cut

for my $field (@FIELDS) {
    no strict 'refs';
    *{$field} = sub {
        my $self = shift;
        $self->{$field} = shift if @_;
        return $self->{$field};
    };
}

=head2 gpx, xml

Returns a blob of XML which constitutes one C<< <wpt> >> block of a
Geocaching.com-style GPX data file. C<xml> is an alias for C<gpx>.

=cut

sub gpx {
    my $self = shift;
    my @fields = @FIELDS[ 2 .. $#FIELDS ];    # everything but lat and lon

    my $ret = qq~<wpt lat="$self->{lat}" lon="$self->{lon}">\n~;

    # It appears that time, url and urlname are required fields
    $self->{url}     ||= 'https://coord.info/' . ( $self->{name} // '' );
    $self->{urlname} ||= 'Geo::Cache';

    # Time looks like 2004-06-11T17:34:28.3952500-07:00
    $self->{time} ||= strftime( '%Y-%m-%dT%H:%M:%S.0000000-07:00', localtime );
    $self->{sym}  ||= 'box';

    foreach my $x (@fields) {
        if ( $self->{$x} ) {
            $ret .= qq~<$x>$self->{$x}</$x>\n~;
        }
        else {
            $ret .= "<$x />\n";
        }
    }

    # Need to add a little more stuff in order for this to wind up
    # generating valid GPX files
    $CACHEID++;
    $ret .= '<groundspeak:cache id="' . $$ . $CACHEID
      . '" available="True" archived="False" xmlns:groundspeak="http://www.groundspeak.com/cache/1/0">' . "\n";
    $ret .= qq|<groundspeak:name>$self->{name}</groundspeak:name>
<groundspeak:type>Traditional Cache</groundspeak:type>
<groundspeak:container>Regular</groundspeak:container>
<groundspeak:difficulty>1</groundspeak:difficulty>
<groundspeak:terrain>1</groundspeak:terrain>
<groundspeak:country>United States</groundspeak:country>
<groundspeak:state>Kentucky</groundpeak:state>
<groundspeak:short_description>$self->{desc}</groundspeak:short_description>
<groundspeak:long_description html="False">Geo::Cache</groundspeak:long_description>
<groundspeak:encoded_hints />
<groundspeak:logs>
</groundspeak:logs>
<groundspeak:travelbugs />
</groundspeak:cache>
|;

    $ret .= "</wpt>\n";

    return $ret;
}

sub xml {
    my $self = shift;
    return $self->gpx;
}

=head2 loc

Returns the waypoint as a C<< <waypoint> >> block of a C<.loc> file.

=cut

sub loc {
    my $self = shift;

    my $ret = '<waypoint>';
    $CACHEID++;
    $ret .= '<name ="' . $$ . $CACHEID . '"><![CDATA[' . $self->{name} . ']]></name>' . "\n";
    $ret .= qq~<coord lat="$self->{lat}" lon="$self->{lon}"/>\n~;
    $ret .= "<type>Geocache</type>\n";
    $ret .= qq~<link text="Cache Details">$self->{name}</link>\n</waypoint>\n~;

    return $ret;
}

=head2 gpsdrive

Returns the waypoint as one line of a GPSDrive waypoint file.

=cut

sub gpsdrive {
    my $self = shift;

    my $name = $self->{name};
    $name =~ s/\W/_/g;
    $name =~ s/^_+//;
    $name =~ s/_{2,}/_/g;
    $name =~ s/^(.{15}).*/$1/;

    return $name . "\t" . $self->{lat} . "\t" . $self->{lon} . "\tGeocache\n";
}

1;

__END__

=head1 SEE ALSO

L<Geo::Gpx>, which reads and writes GPX files in general.

L<https://www.geocaching.com/>

=head1 AUTHOR

Rich Bowen (rbowen@rcbowen.com)

=head1 LICENSE

Copyright 2004-2026 Rich Bowen.

Licensed under the Apache License, Version 2.0 (the "License"); you may
not use this file except in compliance with the License. You may obtain
a copy of the License at L<http://www.apache.org/licenses/LICENSE-2.0>

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.

=cut
