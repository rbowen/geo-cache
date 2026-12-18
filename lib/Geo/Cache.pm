package Geo::Cache;
use strict;
use warnings;
use Carp qw(croak);
use Scalar::Util qw(blessed);
use Exporter qw(import);

our @EXPORT_OK = qw(rot13);

our $VERSION = '0.33';

my @FIELDS = qw(
  code id name lat lon placed url sym type container difficulty terrain
  placed_by owner owner_id country state hint available archived
  short_description short_description_html
  long_description long_description_html
);
my @LISTS   = qw(logs attributes travelbugs waypoints);
my %FIELD   = map { $_ => 1 } @FIELDS, @LISTS;
my %NUMERIC = map { $_ => 1 } qw(difficulty terrain);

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

=head2 rot13( $text )

Geocaching.com shows hints in ROT13, so you can't read one by accident.
This is that: each letter moves 13 places, and doing it twice gets you
back where you started. Exportable.

    use Geo::Cache qw(rot13);
    print rot13('Haqre gur ebpx');    # Under the rock

=cut

sub rot13 {
    my $text = shift;
    return $text unless defined $text;
    ( my $out = $text ) =~ tr/A-Za-z/N-ZA-Mn-za-m/;
    return $out;
}

=head2 hint_rot13

The hint in ROT13, for printing a cache sheet without spoiling it.

=cut

sub hint_rot13 { rot13( $_[0]{hint} // '' ) }

=head2 waypoints

Extra waypoints for this cache (parking, trailheads, stages of a
multi-cache) as L<Geo::Gpx::Point> objects, once they've been read with
L<Geo::Cache::File/add_waypoints>. Their C<type> is something like
C<Waypoint|Parking Area>.

=cut

sub waypoints { @{ $_[0]{waypoints} // [] } }

sub _add_waypoint { push @{ $_[0]{waypoints} }, $_[1]; return }

=head2 parking

The first parking waypoint, or undef. This is where you aim the car.

=cut

sub parking {
    my $self = shift;
    my ($p) = grep { ( $_->type // '' ) =~ /\|Parking Area$/ || ( $_->sym // '' ) eq 'Parking Area' } $self->waypoints;
    return $p;
}

=head2 point

The cache as a L<Geo::Gpx::Point>: its coordinates, the code as
C<name>, the cache's name as C<desc>, plus C<sym> and C<type>. Use it
with anything in L<Geo::Gpx>.

=cut

sub point {
    my $self = shift;
    require Geo::Gpx;
    my %f = ( lat => $self->{lat}, lon => $self->{lon} );
    $f{name} = $self->{code}         if defined $self->{code};
    $f{desc} = $self->{name}         if defined $self->{name};
    $f{sym}  = $self->{sym}          if defined $self->{sym};
    $f{type} = "Geocache|$self->{type}" if defined $self->{type};
    return Geo::Gpx::Point->new(%f);
}

=head2 distance_to( $place )

Meters from this cache to C<$place>, which can be another
C<Geo::Cache>, a L<Geo::Gpx::Point>, C<[ $lat, $lon ]>, or a string
C<"lat,lon">.

=cut

sub distance_to {
    my ( $self, $there ) = @_;
    return _meters( $self->point, _place($there) );
}

# Great-circle distance (haversine), mean earth radius 6371 km. Not
# Geo::Gpx::Point::distance_to, which uses cos(lat1)**2 where the
# formula has cos(lat1)*cos(lat2), so A to B differs from B to A.
sub _meters {
    my ( $p, $q ) = @_;
    my $rad = atan2( 1, 1 ) / 45;
    my ( $lat1, $lat2 ) = ( $p->lat * $rad, $q->lat * $rad );
    my $dlat = $lat2 - $lat1;
    my $dlon = ( $q->lon - $p->lon ) * $rad;
    my $h    = sin( $dlat / 2 )**2 + cos($lat1) * cos($lat2) * sin( $dlon / 2 )**2;
    return 6_371_000 * 2 * atan2( sqrt($h), sqrt( 1 - $h ) );
}

# Turn anything that names a place into a Geo::Gpx::Point
sub _place {
    my $there = shift;
    require Geo::Gpx;
    if ( blessed $there ) {
        return $there                    if $there->isa('Geo::Gpx::Point');
        return $there->point             if $there->can('point');
    }
    elsif ( ref $there eq 'ARRAY' && @$there == 2 ) {
        return Geo::Gpx::Point->new( lat => $there->[0], lon => $there->[1] );
    }
    elsif ( defined $there && $there =~ /^\s*(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)\s*$/ ) {
        return Geo::Gpx::Point->new( lat => $1, lon => $2 );
    }
    croak "Geo::Cache: can't use '" . ( $there // 'undef' ) . "' as a place";
}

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


1;

__END__

=head1 CHANGES FROM 0.11

The GC code is now C<code>, and C<name> is the cache's title. C<desc>,
C<time> and C<urlname> are gone; use C<name>, C<placed> and C<url>.

The C<gpx>, C<xml>, C<loc> and C<gpsdrive> writers are gone for now.
They wrote broken XML. A proper writer is coming (issue #9).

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
