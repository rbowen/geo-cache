use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);

# Issue #7: the extra waypoints file (parking, stages, trailheads) and
# reading a Pocket Query straight from its zip.

my $have_gpx = eval { require Geo::Gpx; 1 };
plan skip_all => 'Geo::Gpx is not installed' unless $have_gpx;

require Geo::Cache::File;

sub slurp {
    my $file = shift;
    open my $fh, '<', $file or die "$file: $!";
    local $/;
    return <$fh>;
}

TODO: {
    local $TODO = 'Issue #7: child waypoints';
    todo_skip 'add_waypoints() is not written yet', 1 unless Geo::Cache::File->can('add_waypoints');

    my $m = Geo::Cache::File->new( input => 't/data/modern.gpx' );
    is_deeply( [ $m->cache('GCRB002')->waypoints ], [], 'no waypoints before add_waypoints()' );
    is( $m->cache('GCRB002')->parking, undef, 'no parking before add_waypoints()' );

    is( $m->add_waypoints( input => 't/data/modern-wpts.gpx' ), $m, 'add_waypoints() returns the file, for chaining' );

    my @w = $m->cache('GCRB002')->waypoints;
    is( scalar @w, 2, 'GCRB002 has parking and a stage' );
    isa_ok( $w[0], 'Geo::Gpx::Point' );
    is_deeply( [ map { $_->name } @w ], [qw(PKRB002 S1RB002)], 'in file order' );
    is( $w[1]->cmt,  'Count the windows on the clock tower.', 'cmt' );
    is( $w[1]->type, 'Waypoint|Physical Stage',               'type' );

    my $p = $m->cache('GCRB002')->parking;
    is( $p && $p->name, 'PKRB002', 'parking()' );
    is( $p && $p->lat,  38.051,    'parking lat' );

    is_deeply( [ map { $_->name } $m->cache('GCRB001')->waypoints ], ['TRRB001'], 'a trailhead for GCRB001' );
    is( $m->cache('GCRB001')->parking, undef, 'a trailhead is not parking' );
    is_deeply( [ $m->cache('GCRB003')->waypoints ], [], 'GCRB003 has none' );
    is_deeply( [ map { $_->name } $m->orphan_waypoints ], ['PKZZ999'], 'orphan_waypoints()' );

    # add_waypoints( xml => ... ) too
    my $n = Geo::Cache::File->new( input => 't/data/modern.gpx' );
    $n->add_waypoints( xml => slurp('t/data/modern-wpts.gpx') );
    is( scalar( $n->cache('GCRB002')->waypoints ), 2, 'add_waypoints( xml => $string )' );

    eval { $n->add_waypoints( input => 't/data/nope-wpts.gpx' ) };
    like( $@, qr/^Geo::Cache::File: can't read t\/data\/nope-wpts\.gpx/, 'missing waypoints file croaks' );

    # Straight from the zip geocaching.com sends
    my $have_zip = eval { require IO::Compress::Zip; 1 };
  SKIP: {
        skip 'IO::Compress::Zip is not installed', 5 unless $have_zip;
        my $dir = tempdir( CLEANUP => 1 );
        my $zip = "$dir/1234567.zip";
        my $z   = IO::Compress::Zip->new( $zip, Name => '1234567.gpx' ) or die;
        $z->print( slurp('t/data/modern.gpx') );
        $z->newStream( Name => '1234567-wpts.gpx' );
        $z->print( slurp('t/data/modern-wpts.gpx') );
        $z->close;

        my $fz = Geo::Cache::File->new( input => $zip );
        is( $fz->count, 3, 'zip: caches from the .gpx' );
        is( scalar( $fz->cache('GCRB002')->waypoints ), 2, 'zip: waypoints from the -wpts.gpx' );

        my $only = "$dir/7654321.zip";
        $z = IO::Compress::Zip->new( $only, Name => '7654321.gpx' ) or die;
        $z->print( slurp('t/data/modern.gpx') );
        $z->close;
        is( Geo::Cache::File->new( input => $only )->count, 3, 'zip with no -wpts file' );

        my $junk = "$dir/junk.zip";
        $z = IO::Compress::Zip->new( $junk, Name => 'readme.txt' ) or die;
        $z->print("Everything sucks.\n");
        $z->close;
        eval { Geo::Cache::File->new( input => $junk ) };
        like( $@, qr/^Geo::Cache::File: no \.gpx file in \Q$junk\E/, 'zip with no .gpx croaks' );

        open my $fh, '>', "$dir/fake.zip" or die;
        print $fh "PK\x03\x04 not really";
        close $fh;
        eval { Geo::Cache::File->new( input => "$dir/fake.zip" ) };
        like( $@, qr/^Geo::Cache::File: bad zip/, 'broken zip croaks' );
    }
}

done_testing();
