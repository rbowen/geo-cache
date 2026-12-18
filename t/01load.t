use strict;
use warnings;
use Test::More;

use_ok('Geo::Cache');
ok( Geo::Cache->VERSION >= 0.23, 'version is above the old module version, 0.22' );
isa_ok( Geo::Cache->new, 'Geo::Cache' );

my $wpt = Geo::Cache->new(
    lat  => '37',
    lon  => '-85',
    name => 'GC1234',
    desc => 'Sample waypoint',
    sym  => 'Geocache',
    type => 'Geocache|Traditional Cache',
    time => '2004-06-12T20:48:32.0000000-07:00',
);
is( $wpt->lat,  37,                'lat' );
is( $wpt->lon,  -85,               'lon' );
is( $wpt->name, 'GC1234',          'name' );
is( $wpt->desc, 'Sample waypoint', 'desc' );
$wpt->lon(-84.8934);
is( $wpt->lon, -84.8934, 'setting a value' );
like( $wpt->gpx, qr{<url>https://coord\.info/GC1234</url>}, 'default url is coord.info' );

done_testing();
