use strict;
use warnings;
use Test::More;

# Issue #8: ROT13, the way geocaching.com hides hints from people who
# don't want to read them yet.

use Geo::Cache::File;

TODO: {
    local $TODO = 'Issue #8: ROT13';
    todo_skip 'rot13() is not written yet', 1 unless Geo::Cache->can('rot13');

    is( Geo::Cache::rot13('Under the rock'), 'Haqre gur ebpx', 'rot13()' );
    is( Geo::Cache::rot13('Hail Eris! 5 fnords, 23 skidoo.'), 'Unvy Revf! 5 sabeqf, 23 fxvqbb.',
        'only letters change' );
    is( Geo::Cache::rot13(''),    '',    'empty string' );
    is( Geo::Cache::rot13(undef), undef, 'undef stays undef' );

    ok( eval { Geo::Cache->import('rot13'); 1 }, 'rot13 can be exported' );

    # By ancient decree, ROT13 applied twice changes nothing. We check
    # anyway, every letter, both cases, because trust is earned.
    my $all = join '', 'a' .. 'z', 'A' .. 'Z';
    is( Geo::Cache::rot13( Geo::Cache::rot13($all) ), $all, 'ROT13 twice is the identity. Ceremony complete.' );

    my $m = Geo::Cache::File->new( input => 't/data/modern.gpx' );
    is( $m->cache('GCRB001')->hint_rot13, 'Haqre gur ovt ebpx & oruvaq gur gerr', 'hint_rot13()' );
    is( $m->cache('GCRB002')->hint_rot13, '', 'blank hint' );

    my ( $plain, $encoded ) = ( $m->cache('GCRB001')->logs )[ 0, 1 ];
    is( $encoded->decoded_text, 'Checked under the rock.', 'decoded_text() decodes an encoded log' );
    is( $encoded->text, 'Purpxrq haqre gur ebpx.', 'text() still returns it as written' );
    is( $plain->decoded_text, $plain->text, 'decoded_text() leaves a plain log alone' );

    # The 2004 file has a log marked encoded that isn't. text() is the
    # safe choice there.
    my $pq = Geo::Cache::File->new( input => 't/sample.gpx' );
    my ($liar) = grep { $_->encoded } $pq->cache('GC9559')->logs;
    like( $liar->text, qr/^GLAD TO SEE THIS ONE BACK/, 'a log marked encoded that is plain text' );
}

done_testing();
