package Geo::Cache::File;
use strict;
use warnings;
use Carp qw(croak);
use XML::LibXML;
use Geo::Cache;
use Geo::Cache::Log;

our $VERSION = '0.33';

my %GPX_NS = (
    'http://www.topografix.com/GPX/1/0' => '1.0',
    'http://www.topografix.com/GPX/1/1' => '1.1',
);
my $GS_NS = qr{^https?://www\.groundspeak\.com/cache/(\d+(?:/\d+)*)/?$};

sub new {
    my ( $class, %args ) = @_;

    # Pocket Queries come from outside: no network, no external entities
    my %safe = ( no_network => 1, expand_entities => 0, load_ext_dtd => 0 );
    my $doc;
    if ( defined $args{input} ) {
        croak "Geo::Cache::File: can't read $args{input}" unless -f $args{input} && -r _;
        return $class->_from_zip( $args{input} ) if _is_zip( $args{input} );
        $doc = eval { XML::LibXML->load_xml( location => $args{input}, %safe ) }
          or croak "Geo::Cache::File: bad XML in $args{input}: " . _first_line($@);
    }
    elsif ( defined $args{xml} ) {
        $doc = eval { XML::LibXML->load_xml( string => $args{xml}, %safe ) }
          or croak 'Geo::Cache::File: bad XML: ' . _first_line($@);
    }
    else {
        croak 'Geo::Cache::File: need input or xml';
    }

    my $root = $doc->documentElement;
    croak 'Geo::Cache::File: not a GPX file' unless $root->localname eq 'gpx';

    my $self = bless {
        gpx_version => $root->getAttribute('version') // $GPX_NS{ $root->namespaceURI // '' },
        caches      => [],
        by_code     => {},
    }, ref($class) || $class;

    for my $wpt ( _kids( $root, 'wpt' ) ) {
        my $cache = $self->_cache_from_wpt($wpt) or next;
        push @{ $self->{caches} }, $cache;
        $self->{by_code}{ $cache->code } = $cache if defined $cache->code;
    }
    return $self;
}

sub _is_zip {
    my $path = shift;
    open my $fh, '<:raw', $path or return 0;
    read $fh, my $magic, 4;
    return defined $magic && $magic eq "PK\x03\x04";
}

# A Pocket Query zip: 1234567.gpx (caches) and maybe 1234567-wpts.gpx
sub _from_zip {
    my ( $class, $path ) = @_;
    require IO::Uncompress::Unzip;
    my $bad = "Geo::Cache::File: bad zip $path";
    my $z   = IO::Uncompress::Unzip->new( $path, Transparent => 0 )
      or croak "$bad: $IO::Uncompress::Unzip::UnzipError";

    my %member;
    my $status;
    for ( $status = 1 ; $status > 0 ; $status = $z->nextStream ) {
        my $name = $z->getHeaderInfo->{Name};
        my $data = '';
        while ( ( $status = $z->read( my $buf ) ) > 0 ) { $data .= $buf }
        last if $status < 0;
        $member{$name} = $data;
    }
    croak "$bad: $IO::Uncompress::Unzip::UnzipError" if $status < 0;

    my ($wpts) = grep { /-wpts\.gpx$/i } sort keys %member;
    my ($main) = grep { /\.gpx$/i && !/-wpts\.gpx$/i } sort keys %member;
    croak "Geo::Cache::File: no .gpx file in $path" unless defined $main;

    my $self = $class->new( xml => $member{$main} );
    $self->add_waypoints( xml => $member{$wpts} ) if defined $wpts;
    return $self;
}

sub add_waypoints {
    my ( $self, %args ) = @_;
    require Geo::Gpx;
    my $gpx;
    if ( defined $args{input} ) {
        croak "Geo::Cache::File: can't read $args{input}" unless -f $args{input} && -r _;
        $gpx = Geo::Gpx->new( input => $args{input} );
    }
    elsif ( defined $args{xml} ) {
        $gpx = Geo::Gpx->new( xml => $args{xml} );
    }
    else {
        croak 'Geo::Cache::File: need input or xml';
    }

    # PKRB002 and S1RB002 belong to GCRB002: the first two letters change
    my %by_suffix = map { substr( $_, 2 ) => $self->{by_code}{$_} } grep { length > 2 } keys %{ $self->{by_code} };
    my $iter = $gpx->iterate_waypoints;
    while ( my $pt = $iter->() ) {
        my $name  = $pt->name // '';
        my $cache = length $name > 2 ? $by_suffix{ substr( $name, 2 ) } : undef;
        if ($cache) { $cache->_add_waypoint($pt) }
        else        { push @{ $self->{orphans} }, $pt }
    }
    return $self;
}

sub orphan_waypoints { @{ $_[0]{orphans} // [] } }

sub gpx_version         { $_[0]{gpx_version} }
sub groundspeak_version { $_[0]{groundspeak_version} }
sub caches              { @{ $_[0]{caches} } }
sub count               { scalar @{ $_[0]{caches} } }
sub cache               { $_[0]{by_code}{ $_[1] } }

my %NUMERIC = map { $_ => 1 } qw(difficulty terrain);
my %BOOL    = map { $_ => 1 } qw(available archived found);
my %STRING  = map { $_ => 1 } qw(code name type container country state owner placed_by);
my %SPECIAL = map { $_ => 1 } qw(attribute missing_ok near);

sub filter {
    my ( $self, %want ) = @_;
    for my $k ( keys %want ) {
        croak "Geo::Cache::File: can't filter on '$k'"
          unless $NUMERIC{$k} || $BOOL{$k} || $STRING{$k} || $SPECIAL{$k};
        croak "Geo::Cache::File: $k range needs two numbers"
          if $NUMERIC{$k} && ref $want{$k} eq 'ARRAY' && @{ $want{$k} } != 2;
    }
    my @caches = grep { _matches( $_, \%want ) } $self->caches;
    if ( my $near = $want{near} ) {
        my ( $place, $meters ) = @$near;
        my $p = Geo::Cache::_place($place);
        @caches = map { $_->[1] }
          sort { $a->[0] <=> $b->[0] }
          grep { $_->[0] <= $meters }
          map { [ Geo::Cache::_meters( $p, $_->point ), $_ ] } @caches;
    }
    return @caches;
}

sub _matches {
    my ( $c, $want ) = @_;
    for my $k ( keys %$want ) {
        my $v = $want->{$k};
        next if $k eq 'near';
        if ( $k eq 'missing_ok' ) {
            return 0 if !$v && $c->recent_dnfs >= 2;
            next;
        }
        if ( $k eq 'attribute' ) {
            for my $name ( keys %$v ) {
                my $has = $c->attribute($name);
                return 0 unless defined $has && $has == ( $v->{$name} ? 1 : 0 );
            }
            next;
        }
        my $have = $c->$k;
        if ( $BOOL{$k} ) {
            return 0 unless ( $have ? 1 : 0 ) == ( $v ? 1 : 0 );
            next;
        }
        return 0 unless defined $have;
        if    ( ref $v eq 'Regexp' )            { return 0 unless $have =~ $v }
        elsif ( ref $v eq 'ARRAY' && $NUMERIC{$k} ) { return 0 unless $have >= $v->[0] && $have <= $v->[1] }
        elsif ( ref $v eq 'ARRAY' )             { return 0 unless grep { $_ eq $have } @$v }
        elsif ( $NUMERIC{$k} )                  { return 0 unless $have == $v }
        else                                    { return 0 unless $have eq $v }
    }
    return 1;
}

sub subset {
    my ( $self, %want ) = @_;
    my $new = bless { %$self, caches => [], by_code => {} }, ref $self;
    $new->_add($_) for $self->filter(%want);
    return $new;
}

sub merge {
    my ( $self, $other ) = @_;
    $self->_add($_) for $other->caches;
    return $self;
}

# Add a cache, replacing one with the same code in place
sub _add {
    my ( $self, $cache ) = @_;
    my $code = $cache->code;
    if ( defined $code && ( my $old = $self->{by_code}{$code} ) ) {
        $_ = $cache for grep { $_ == $old } @{ $self->{caches} };
    }
    else {
        push @{ $self->{caches} }, $cache;
    }
    $self->{by_code}{$code} = $cache if defined $code;
    return;
}

sub nearest {
    my ( $self, $from, $n ) = @_;
    my @d = $self->_by_distance($from);
    splice @d, $n if defined $n && $n < @d;
    return map { $_->[1] } @d;
}

sub within {
    my ( $self, $from, $meters ) = @_;
    return map { $_->[1] } grep { $_->[0] <= $meters } $self->_by_distance($from);
}

# [ meters, cache ] pairs, closest first
sub _by_distance {
    my ( $self, $from ) = @_;
    my $p = Geo::Cache::_place($from);
    return sort { $a->[0] <=> $b->[0] } map { [ Geo::Cache::_meters( $p, $_->point ), $_ ] } $self->caches;
}

sub bounds {
    my $self = shift;
    my %b;
    for my $c ( $self->caches ) {
        my ( $lat, $lon ) = ( $c->lat + 0, $c->lon + 0 );
        $b{minlat} = $lat if !defined $b{minlat} || $lat < $b{minlat};
        $b{maxlat} = $lat if !defined $b{maxlat} || $lat > $b{maxlat};
        $b{minlon} = $lon if !defined $b{minlon} || $lon < $b{minlon};
        $b{maxlon} = $lon if !defined $b{maxlon} || $lon > $b{maxlon};
    }
    return \%b;
}

sub to_gpx {
    my $self = shift;
    require Geo::Gpx;
    my $gpx = Geo::Gpx->new;
    $gpx->waypoints_add( map { $_->point } $self->caches ) if $self->count;
    return $gpx;
}

sub _cache_from_wpt {
    my ( $self, $wpt ) = @_;

    # <groundspeak:cache> sits in the <wpt> (GPX 1.0) or in <extensions> (1.1)
    my ($gs) = grep { ( $_->namespaceURI // '' ) =~ $GS_NS }
      _kids( $wpt, 'cache' ), map { _kids( $_, 'cache' ) } _kids( $wpt, 'extensions' );
    return unless $gs;

    if ( !defined $self->{groundspeak_version} ) {
        ( $self->{groundspeak_version} = ( $gs->namespaceURI =~ $GS_NS )[0] ) =~ tr{/}{.};
    }

    my ($link) = _kids( $wpt, 'link' );
    my %f = (
        code      => _text( $wpt, 'name' ),
        lat       => $wpt->getAttribute('lat'),
        lon       => $wpt->getAttribute('lon'),
        placed    => _text( $wpt, 'time' ),
        sym       => _text( $wpt, 'sym' ),
        url       => _text( $wpt, 'url' ) // ( $link ? $link->getAttribute('href') : undef ),
        id        => $gs->getAttribute('id'),
        available => _bool( $gs->getAttribute('available') ),
        archived  => _bool( $gs->getAttribute('archived') ),
        hint      => _text( $gs, 'encoded_hints' ),
    );
    $f{$_} = _text( $gs, $_ ) for qw(name placed_by owner type container difficulty terrain country state);
    if ( my ($owner) = _kids( $gs, 'owner' ) ) {
        $f{owner_id} = $owner->getAttribute('id');
    }
    for my $d (qw(short_description long_description)) {
        my ($el) = _kids( $gs, $d ) or next;
        $f{$d} = _text( $gs, $d );
        $f{"${d}_html"} = _bool( $el->getAttribute('html') );
    }
    delete $f{$_} for grep { !defined $f{$_} } keys %f;
    $f{logs} = [ map { _log($_) } map { _kids( $_, 'log' ) } _kids( $gs, 'logs' ) ];
    $f{attributes} = [
        map { +{ id => $_->getAttribute('id') + 0, inc => ( $_->getAttribute('inc') // 1 ) + 0, name => _trim( $_->textContent ) } }
        map { _kids( $_, 'attribute' ) } _kids( $gs, 'attributes' )
    ];
    $f{travelbugs} = [
        map { +{ id => $_->getAttribute('id') + 0, ref => $_->getAttribute('ref'), name => _text( $_, 'name' ) } }
        map { _kids( $_, 'travelbug' ) } _kids( $gs, 'travelbugs' )
    ];
    return Geo::Cache->new(%f);
}

sub _log {
    my $el = shift;
    my %f  = (
        id   => $el->getAttribute('id'),
        date => _text( $el, 'date' ),
        type => _text( $el, 'type' ),
    );
    if ( my ($finder) = _kids( $el, 'finder' ) ) {
        $f{finder}    = _text( $el, 'finder' );
        $f{finder_id} = $finder->getAttribute('id');
    }
    if ( my ($text) = _kids( $el, 'text' ) ) {
        $f{text}    = _text( $el, 'text' );
        $f{encoded} = _bool( $text->getAttribute('encoded') );
    }
    if ( my ($wpt) = _kids( $el, 'log_wpt' ) ) {
        $f{lat} = $wpt->getAttribute('lat');
        $f{lon} = $wpt->getAttribute('lon');
    }
    delete $f{$_} for grep { !defined $f{$_} } keys %f;
    return Geo::Cache::Log->new(%f);
}

# Child elements by local name, ignoring namespaces
sub _kids {
    my ( $el, $name ) = @_;
    return grep { $_->nodeType == XML_ELEMENT_NODE && $_->localname eq $name } $el->childNodes;
}

# Trimmed text of the first child element called $name; undef if there is none
sub _text {
    my ( $el, $name ) = @_;
    my ($kid) = _kids( $el, $name ) or return;
    return _trim( $kid->textContent );
}

sub _trim { ( my $t = shift ) =~ s/^\s+|\s+$//g; return $t }

sub _bool { defined $_[0] && lc $_[0] eq 'true' ? 1 : 0 }

sub _first_line { ( my $e = shift // '' ) =~ s/\n.*//s; return $e }

1;

__END__

=head1 NAME

Geo::Cache::File - Read a geocaching.com Pocket Query file

=head1 SYNOPSIS

    use Geo::Cache::File;
    my $pq = Geo::Cache::File->new( input => 'pocket-query.gpx' );
    printf "%d caches\n", $pq->count;
    for my $cache ( $pq->caches ) {
        printf "%s %s (%s/%s)\n", $cache->code, $cache->name,
            $cache->difficulty, $cache->terrain;
    }
    my $c = $pq->cache('GCB003');

=head1 DESCRIPTION

Reads the GPX files geocaching.com sends as Pocket Queries (GPX 1.0,
with C<< <groundspeak:cache> >> inside each C<< <wpt> >>), and GPX 1.1
files from apps such as c:geo and GSAK that put the same data inside
C<< <extensions> >>. Groundspeak cache schemas 1.0 and 1.0.1 both work.

Waypoints that have no cache data are skipped.

=head1 METHODS

=head2 new( input => $path ) or new( xml => $string )

Reads the file or string. Croaks with a message starting
C<Geo::Cache::File:> if the file can't be read, the XML is broken, or
it isn't GPX. The parser never touches the network or loads external
entities.

=head2 caches

All caches as L<Geo::Cache> objects, in file order.

=head2 count

How many caches there are.

=head2 cache( $code )

The cache with that GC code, or undef.

=head2 Zip files

C<< new( input => '1234567.zip' ) >> reads the zip geocaching.com sends
as it is: the caches from C<1234567.gpx>, and the extra waypoints from
C<1234567-wpts.gpx> if it's there.

=head2 add_waypoints( input => $path ) or add_waypoints( xml => $string )

Reads a Pocket Query's C<-wpts.gpx> file (parking, trailheads, stages)
and attaches each waypoint to its cache: C<PKRB002> and C<S1RB002>
belong to C<GCRB002>. See L<Geo::Cache/waypoints> and
L<Geo::Cache/parking>. Returns C<$self>.

=head2 orphan_waypoints

Waypoints from C<add_waypoints> whose cache isn't in this file.

=head2 filter( %conditions )

The caches that match every condition, in file order (or closest
first, with C<near>).

    my @today = $pq->filter(
        type       => qr/Traditional|Multi/,
        difficulty => [ 1, 2.5 ],          # a range, inclusive
        terrain    => [ 1, 2 ],
        container  => [ 'Small', 'Regular' ],  # any of these
        available  => 1,
        found      => 0,
        attribute  => { Dogs => 1 },
        missing_ok => 0,                   # drop caches with 2+ DNFs since the last find
        near       => [ '38.04,-84.50', 5000 ],  # meters; sorts closest first
    );

C<code name type container country state owner placed_by> match a
string exactly, a regex, or any string in a list. C<difficulty> and
C<terrain> match a number or a C<[ $min, $max ]> range. C<available>,
C<archived> and C<found> match true or false. Unknown conditions croak.

=head2 subset( %conditions )

Like C<filter>, but returns a new C<Geo::Cache::File> holding the
matches. The original is unchanged.

=head2 merge( $other )

Adds the caches from another C<Geo::Cache::File>. When both have the
same code, the copy from C<$other> replaces the old one in place.
Returns C<$self>.

=head2 nearest( $place [, $n ] )

Caches closest first. With C<$n>, only that many. C<$place> is anything
L<Geo::Cache/distance_to> takes.

=head2 within( $place, $meters )

Caches no further than C<$meters> from C<$place>, closest first.

=head2 bounds

C<< { minlat, maxlat, minlon, maxlon } >> around all the caches, or an
empty hash if there are none.

=head2 to_gpx

A L<Geo::Gpx> object with one waypoint per cache (see
L<Geo::Cache/point>). Use it to merge caches with tracks and routes,
save a file for a GPS, or write CSV with C<to_csv>.

=head2 gpx_version

C<'1.0'> or C<'1.1'>.

=head2 groundspeak_version

The cache schema version, such as C<'1.0'> or C<'1.0.1'>. Undef when the
file has no caches.

=head1 SEE ALSO

L<Geo::Cache>, L<Geo::Gpx>

=head1 AUTHOR

Rich Bowen (rbowen@rcbowen.com)

=head1 LICENSE

Copyright 2004-2026 Rich Bowen. Licensed under the Apache License,
Version 2.0. See the LICENSE file.

=cut
