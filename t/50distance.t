use strict;
use warnings;
use Test::More;

# Issue #5: points and distances, through Geo::Gpx.

my $have_gpx = eval { require Geo::Gpx; 1 };
plan skip_all => 'Geo::Gpx is not installed' unless $have_gpx;

require Geo::Cache::File;
my $m    = Geo::Cache::File->new( input => 't/data/modern.gpx' );
my $home = Geo::Gpx::Point->new( lat => 38.0406, lon => -84.5037 );

{

    open my $mf, '<', 'Makefile.PL' or die;
    like( do { local $/; <$mf> }, qr/'Geo::Gpx'\s*=>/, 'Makefile.PL lists Geo::Gpx again' );

    # One cache as a Geo::Gpx::Point
    my $a  = $m->cache('GCRB001');
    my $pt = $a->point;
    isa_ok( $pt, 'Geo::Gpx::Point', 'point()' );
    is( $pt->lat,  38.040583,         'point lat' );
    is( $pt->lon,  -84.503717,        'point lon' );
    is( $pt->name, 'GCRB001',         'point name is the code' );
    is( $pt->desc, 'Asparagus Patch', 'point desc is the cache name' );
    is( $pt->sym,  'Geocache Found',  'point sym' );
    is( $pt->type, 'Geocache|Traditional Cache', 'point type' );

    # Distances in meters, whatever you measure from
    my $b = $m->cache('GCRB002');
    my $d = $b->distance_to($home);
    cmp_ok( $d, '>', 1800, 'GCRB002 is about 1.8 km from home' );
    cmp_ok( $d, '<', 1850, '... not more' );

    # One degree along the equator is 6371 km * pi / 180 = 111194.93 m
    my $deg = Geo::Cache->new( lat => 0, lon => 0 )->distance_to( [ 0, 1 ] );
    cmp_ok( abs( $deg - 111_194.93 ), '<', 0.01, 'one degree of longitude at the equator' );

    # Lexington to Louisville, both ways the same (Geo::Gpx 1.11 gets
    # these slightly different)
    my $lex = Geo::Cache->new( lat => 38.0406, lon => -84.5037 );
    my $lou = Geo::Cache->new( lat => 38.2527, lon => -85.7585 );
    is( sprintf( '%.6f', $lex->distance_to($lou) ), sprintf( '%.6f', $lou->distance_to($lex) ), 'distance is the same both ways' );
    cmp_ok( abs( $lex->distance_to($lou) - 112_000 ), '<', 1000, 'Lexington to Louisville is about 112 km' );
    is( $b->distance_to( [ 38.0406, -84.5037 ] ), $d, 'distance_to( [ lat, lon ] )' );
    is( $b->distance_to('38.0406,-84.5037'),   $d, 'distance_to( "lat,lon" )' );
    is( $a->distance_to($b), $b->distance_to($a), 'distance_to( Geo::Cache ) works both ways' );
    is( $a->distance_to($a) + 0, 0, 'a cache is 0 m from itself' );
    eval { $a->distance_to('somewhere nice') };
    like( $@, qr/^Geo::Cache: can't use 'somewhere nice' as a place/, 'nonsense croaks' );

    # Nearest and within, closest first
    is_deeply( [ map { $_->code } $m->nearest( $home, 2 ) ], [qw(GCRB001 GCRB002)], 'nearest( $point, 2 )' );
    is_deeply( [ map { $_->code } $m->nearest($home) ], [qw(GCRB001 GCRB002 GCRB003)], 'nearest() with no count: all, sorted' );
    is_deeply( [ map { $_->code } $m->nearest( $home, 10 ) ], [qw(GCRB001 GCRB002 GCRB003)], 'more than there are: all of them' );
    is_deeply( [ map { $_->code } $m->within( $home, 1000 ) ], ['GCRB001'], 'within 1 km' );
    is_deeply( [ map { $_->code } $m->within( $home, 5000 ) ], [qw(GCRB001 GCRB002)], 'within 5 km' );
    is_deeply( [ map { $_->code } $m->within( '38.0406,-84.5037', 10_000 ) ], [qw(GCRB001 GCRB002 GCRB003)], 'within 10 km, from a string' );

    # Bounds
    is_deeply(
        $m->bounds,
        { minlat => 38.040583, maxlat => 38.081, minlon => -84.503717, maxlon => -84.42 },
        'bounds()'
    );
    is_deeply( Geo::Cache::File->new( xml => '<gpx version="1.0"/>' )->bounds, {}, 'no caches: empty bounds' );

    # Hand off to Geo::Gpx
    my $gpx = $m->to_gpx;
    isa_ok( $gpx, 'Geo::Gpx', 'to_gpx()' );
    is( $gpx->waypoints_count, 3, 'one waypoint per cache' );
    is( $gpx->waypoints(1)->name, 'GCRB001', 'in file order' );
    my $again = Geo::Gpx->new( xml => $gpx->xml );
    is( $again->waypoints_count, 3, 'Geo::Gpx can read what to_gpx() makes' );

    # The 2004 file works too
    my $pq = Geo::Cache::File->new( input => 't/sample.gpx' );
    is( scalar( $pq->within( $pq->cache('GCB003'), 0 ) ), 1, 'within 0 m of a cache is that cache' );
}

done_testing();
