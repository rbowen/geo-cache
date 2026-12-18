use strict;
use warnings;
use Test::More;

# Issue #6: filter, subset and merge.

use Geo::Cache::File;

my $m  = Geo::Cache::File->new( input => 't/data/modern.gpx' );
my $pq = Geo::Cache::File->new( input => 't/sample.gpx' );
sub codes { [ map { $_->code } @_ ] }

TODO: {
    local $TODO = 'Issue #6: filter';
    todo_skip 'filter() is not written yet', 1 unless Geo::Cache::File->can('filter');

    is_deeply( codes( $m->filter ), [qw(GCRB001 GCRB002 GCRB003)], 'no conditions: everything, in file order' );

    # Exact strings, regexes, any-of lists
    is_deeply( codes( $m->filter( type => 'Multi-cache' ) ),       ['GCRB002'], 'type, exact' );
    is_deeply( codes( $m->filter( type => qr/traditional|multi/i ) ), [qw(GCRB001 GCRB002)], 'type, regex' );
    is_deeply( codes( $m->filter( container => [ 'Small', 'Micro' ] ) ), [qw(GCRB001 GCRB003)], 'container, any of' );
    is_deeply( codes( $m->filter( state => 'Kentucky' ) ), [qw(GCRB001 GCRB002 GCRB003)], 'state' );

    # Numeric ranges, inclusive
    is_deeply( codes( $m->filter( difficulty => [ 1, 3 ] ) ), [qw(GCRB001 GCRB002)], 'difficulty 1 to 3' );
    is_deeply( codes( $m->filter( terrain => [ 2, 2.5 ] ) ),  [qw(GCRB001 GCRB002)], 'terrain 2 to 2.5' );
    is_deeply( codes( $m->filter( difficulty => 4 ) ),         ['GCRB003'],           'difficulty, exact' );

    # True or false
    is_deeply( codes( $m->filter( available => 1 ) ), [qw(GCRB001 GCRB002)], 'available' );
    is_deeply( codes( $m->filter( archived => 1 ) ),  ['GCRB003'],           'archived' );
    is_deeply( codes( $m->filter( found => 0 ) ),     [qw(GCRB002 GCRB003)], 'not found yet' );

    # Probably missing: two or more DNFs since the last find
    is_deeply( codes( $m->filter( missing_ok => 0 ) ), [qw(GCRB002 GCRB003)], 'missing_ok => 0 drops GCRB001' );
    is_deeply( codes( $m->filter( missing_ok => 1 ) ), [qw(GCRB001 GCRB002 GCRB003)], 'missing_ok => 1 keeps it' );

    # Attributes
    my $s = Geo::Cache::File->new( input => 't/data/schema101.gpx' );
    is_deeply( codes( $s->filter( attribute => { Dogs => 1 } ) ), ['GCRB001'], 'dogs allowed' );
    is_deeply( codes( $s->filter( attribute => { Dogs => 0 } ) ), ['GCRB002'], 'dogs not allowed' );

    # All conditions must match
    is_deeply( codes( $m->filter( available => 1, difficulty => [ 2, 5 ] ) ), ['GCRB002'], 'two conditions' );

    # The 2004 file
    is( scalar( $pq->filter( type => 'Traditional Cache', available => 1 ) ), 77, 'available Traditionals in 2004' );

    # Errors
    eval { $m->filter( colour => 'green' ) };
    like( $@, qr/^Geo::Cache::File: can't filter on 'colour'/, 'unknown key croaks' );
    eval { $m->filter( difficulty => [ 1, 2, 3 ] ) };
    like( $@, qr/^Geo::Cache::File: difficulty range needs two numbers/, 'bad range croaks' );
}

TODO: {
    local $TODO = 'Issue #6: near';
    todo_skip 'near needs #5 and filter()', 1
      unless Geo::Cache::File->can('filter') && Geo::Cache->can('point') && eval { require Geo::Gpx; 1 };

    my $home = Geo::Gpx::Point->new( lat => 38.081, lon => -84.42 );
    is_deeply( codes( $m->filter( near => [ $home, 9000 ] ) ), [qw(GCRB003 GCRB002 GCRB001)],
        'near sorts by distance' );
    is_deeply( codes( $m->filter( near => [ $home, 7000 ] ) ), [qw(GCRB003 GCRB002)],
        'near drops what is too far' );
    is_deeply( codes( $m->filter( near => [ '38.081,-84.42', 100_000 ], available => 1 ) ), [qw(GCRB002 GCRB001)],
        'near with another condition' );
}

TODO: {
    local $TODO = 'Issue #6: subset and merge';
    todo_skip 'subset() is not written yet', 1 unless Geo::Cache::File->can('subset');

    my $sub = $m->subset( available => 1 );
    isa_ok( $sub, 'Geo::Cache::File', 'subset()' );
    is( $sub->count, 2, 'subset count' );
    is( $sub->cache('GCRB003'), undef, 'subset leaves out the rest' );
    is( $m->count, 3, 'the original is untouched' );

    my $x      = Geo::Cache::File->new( input => 't/data/gpx11.gpx' );
    my $merged = $m->subset( archived => 1 )->merge($x);
    is_deeply( codes( $merged->caches ), [qw(GCRB003 GCRB004)], 'merge() adds caches' );

    # The same cache twice: the copy from the file merged in wins
    my $old = Geo::Cache::File->new( input => 't/data/modern.gpx' );
    my $new = Geo::Cache::File->new( input => 't/data/modern.gpx' );
    $new->cache('GCRB001')->name('Asparagus Patch (moved)');
    $old->merge($new);
    is( $old->count, 3, 'no duplicates' );
    is( $old->cache('GCRB001')->name, 'Asparagus Patch (moved)', 'the merged-in copy wins' );
    is_deeply( codes( $old->caches ), [qw(GCRB001 GCRB002 GCRB003)], 'and keeps its place in the order' );
}

done_testing();
