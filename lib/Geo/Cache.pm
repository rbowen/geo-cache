package Geo::Cache;
use strict;
use warnings;
use Carp qw(croak);
use POSIX qw(strftime);

our $VERSION = '0.26';

my @FIELDS = qw(
  code id name lat lon placed url sym type container difficulty terrain
  placed_by owner owner_id country state hint available archived
  short_description short_description_html
  long_description long_description_html
);
my @LISTS   = qw(logs attributes travelbugs);
my %FIELD   = map { $_ => 1 } @FIELDS, @LISTS;
my %NUMERIC = map { $_ => 1 } qw(difficulty terrain);
my $CACHEID = 0;

=head1 NAME

Geo::Cache - Read geocaching.com Pocket Query files

=head1 SYNOPSIS

    use Geo::Cache::File;
    my $pq = Geo::Cache::File->new( input => 'pocket-query.gpx' );

    for my $cache ( $pq->caches ) {
        printf "%s  %-30s %s (%s/%s)  %s\n",
            $cache->code, $cache->name, $cache->type,
            $cache->difficulty, $cache->terrain, $cache->hint;
    }

    # Or build one by hand
    use Geo::Cache;
    my $cache = Geo::Cache->new(
        code => 'GCGVW8',
        name => 'Neither Hill nor Dale',
        lat  => '37.99815',
        lon  => '-85.302017',
        type => 'Traditional Cache',
    );

=head1 DESCRIPTION

Geocaching.com sends cache data as GPX files called Pocket Queries.
L<Geo::Cache::File> reads one; each cache in it is a C<Geo::Cache>
object with the cache's name, rating, hint, description and so on.

General GPX work (tracks, routes, distances) belongs to L<Geo::Gpx>.

=head1 METHODS

=head2 new( %fields )

Builds a cache by hand. Croaks on a field it doesn't know, so typos
don't pass silently.

=cut

sub new {
    my ( $class, %f ) = @_;
    for my $k ( keys %f ) {
        croak "Geo::Cache: unknown field '$k'" unless $FIELD{$k};
    }
    for my $k ( grep { $NUMERIC{$_} && defined $f{$_} && length $f{$_} } keys %f ) {
        $f{$k} += 0;
    }
    return bless {%f}, ref($class) || $class;
}

=head2 Fields

Each field has a method of the same name. With no argument it returns
the value (undef if unknown); with an argument it sets it.

=over 4

=item code

The GC code, such as C<GCB003>.

=item id

Groundspeak's numeric id for the cache.

=item name

The cache's title, such as C<Fairfield's First>.

=item lat, lon

Coordinates, in decimal degrees.

=item placed

The date the cache was placed, as written in the file.

=item url

The cache page.

=item sym

The GPS symbol. C<Geocache Found> means you found it; see L</found>.

=item type

C<Traditional Cache>, C<Multi-cache>, C<Unknown (Mystery) Cache> and so on.

=item container

C<Micro>, C<Small>, C<Regular>, C<Large>, C<Other>, C<Virtual>, C<Not chosen>.

=item difficulty, terrain

Ratings from 1 to 5, as numbers (C<"2.0"> comes back as C<2>).

=item placed_by, owner, owner_id

Who placed it, the owner's account name, and its id.

=item country, state

Where it is.

=item hint

The hint, in plain text. (Groundspeak calls it C<encoded_hints>, but
it isn't encoded in the file.)

=item short_description, long_description

The descriptions. C<short_description_html> and C<long_description_html>
are true when the text is HTML.

=item available, archived

True or false.

=back

=cut

for my $field (@FIELDS) {
    no strict 'refs';
    *{$field} = sub {
        my $self = shift;
        $self->{$field} = shift if @_;
        return $self->{$field};
    };
}

=head2 found

True when the file marks the cache as one you've found.

=cut

sub found { ( $_[0]{sym} // '' ) eq 'Geocache Found' ? 1 : 0 }

=head2 logs

The cache's logs as L<Geo::Cache::Log> objects, in file order
(Pocket Queries put the newest first). An empty list if there are none.

=cut

sub logs { @{ $_[0]{logs} // [] } }

=head2 attributes

The icons on the cache page (dogs allowed, available at all times, ...)
as hashrefs C<< { id => 1, name => 'Dogs', inc => 1 } >>, in file
order. C<inc> is 1 for yes and 0 for no. Only Groundspeak schema 1.0.1
files have attributes; otherwise the list is empty.

=cut

sub attributes { @{ $_[0]{attributes} // [] } }

=head2 attribute( $name_or_id )

1 if the cache has the attribute, 0 if it says it doesn't, undef if it
doesn't say. Names ignore case.

    print "Bring the dog\n" if $cache->attribute('Dogs');

=cut

sub attribute {
    my ( $self, $key ) = @_;
    my $by_id = $key =~ /^\d+$/;
    for my $a ( $self->attributes ) {
        return $a->{inc} if $by_id ? $a->{id} == $key : lc $a->{name} eq lc $key;
    }
    return;
}

=head2 travelbugs

Trackables in the cache, as hashrefs
C<< { id => 23526, ref => 'TB5BE6', name => 'Kiki-Woo' } >>.

=cut

sub travelbugs { @{ $_[0]{travelbugs} // [] } }

=head2 last_found

The newest log that counts as a find (see L<Geo::Cache::Log/is_find>),
or undef if nobody in the file has found it.

=cut

sub last_found {
    my $self = shift;
    my ($last) = sort { ( $b->date // '' ) cmp( $a->date // '' ) } grep { $_->is_find } $self->logs;
    return $last;
}

=head2 recent_dnfs

How many C<Didn't find it> logs are newer than the last find. Two or
three in a row usually means the cache has gone missing.

=cut

sub recent_dnfs {
    my $self  = shift;
    my $found = $self->last_found;
    my $since = $found ? $found->date // '' : '';
    return scalar grep { $_->type eq "Didn't find it" && ( $_->date // '' ) gt $since } $self->logs;
}

=head2 gpx, xml

Returns one C<< <wpt> >> block of a Pocket-Query-style GPX file.
C<xml> is an alias for C<gpx>. (This writer is old and will be
replaced; see issue #9.)

=cut

sub gpx {
    my $self = shift;
    my %v = map { $_ => $self->{$_} // '' } @FIELDS;
    $v{url}  ||= "https://coord.info/$v{code}";
    $v{placed} ||= strftime( '%Y-%m-%dT%H:%M:%S', localtime );
    $v{sym}  ||= 'Geocache';
    $v{type} ||= 'Traditional Cache';

    my $cid = $$ . ++$CACHEID;
    return <<"XML";
<wpt lat="$v{lat}" lon="$v{lon}">
<time>$v{placed}</time>
<name>$v{code}</name>
<desc>$v{name}</desc>
<url>$v{url}</url>
<urlname>$v{name}</urlname>
<sym>$v{sym}</sym>
<type>Geocache|$v{type}</type>
<groundspeak:cache id="$cid" available="True" archived="False" xmlns:groundspeak="http://www.groundspeak.com/cache/1/0">
<groundspeak:name>$v{name}</groundspeak:name>
<groundspeak:type>$v{type}</groundspeak:type>
<groundspeak:container>$v{container}</groundspeak:container>
<groundspeak:difficulty>$v{difficulty}</groundspeak:difficulty>
<groundspeak:terrain>$v{terrain}</groundspeak:terrain>
<groundspeak:country>$v{country}</groundspeak:country>
<groundspeak:state>$v{state}</groundpeak:state>
<groundspeak:short_description>$v{short_description}</groundspeak:short_description>
<groundspeak:long_description html="False">$v{long_description}</groundspeak:long_description>
<groundspeak:encoded_hints>$v{hint}</groundspeak:encoded_hints>
<groundspeak:logs>
</groundspeak:logs>
<groundspeak:travelbugs />
</groundspeak:cache>
</wpt>
XML
}

sub xml { $_[0]->gpx }

=head2 loc

Returns the cache as a C<< <waypoint> >> block of a C<.loc> file.

=cut

sub loc {
    my $self = shift;
    my $code = $self->{code} // '';
    my $name = $self->{name} // $code;
    my $cid = $$ . ++$CACHEID;
    return "<waypoint>"
      . qq{<name ="$cid"><![CDATA[$name]]></name>\n}
      . qq{<coord lat="$self->{lat}" lon="$self->{lon}"/>\n}
      . "<type>Geocache</type>\n"
      . qq{<link text="Cache Details">$code</link>\n</waypoint>\n};
}

=head2 gpsdrive

Returns the cache as one line of a GPSDrive waypoint file.

=cut

sub gpsdrive {
    my $self = shift;
    my $name = $self->{code} // '';
    $name =~ s/\W/_/g;
    $name =~ s/^_+//;
    $name =~ s/_{2,}/_/g;
    $name =~ s/^(.{15}).*/$1/;
    return "$name\t$self->{lat}\t$self->{lon}\tGeocache\n";
}

1;

__END__

=head1 CHANGES FROM 0.11

The GC code is now C<code>, and C<name> is the cache's title. C<desc>,
C<time> and C<urlname> are gone; use C<name>, C<placed> and C<url>.

=head1 SEE ALSO

L<Geo::Cache::File>, which reads Pocket Query files.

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
