import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildAreas, NeighborhoodGroup } from './venue-view.service';

const g = (neighborhood: string, borough: string, venueCount: number, latitude = 40.7, longitude = -73.9): NeighborhoodGroup => ({
  neighborhood,
  borough,
  venueCount,
  latitude,
  longitude,
});

test('areas: one name in two boroughs stays two places; the bigger keeps its slug', () => {
  const areas = buildAreas(
    [
      g('Murray Hill', 'Manhattan', 18, 40.7486, -73.9783),
      g('Murray Hill', 'Queens', 9, 40.7593, -73.8094),
      g('East Village', 'Manhattan', 120),
    ],
    8
  );
  const manhattan = areas.find((a) => a.slug === 'murray-hill');
  const queens = areas.find((a) => a.slug === 'murray-hill-queens');
  assert.deepEqual(manhattan, { slug: 'murray-hill', name: 'Murray Hill', borough: 'Manhattan', latitude: 40.7486, longitude: -73.9783, venueCount: 18 });
  assert.deepEqual(queens, { slug: 'murray-hill-queens', name: 'Murray Hill, Queens', borough: 'Queens', latitude: 40.7593, longitude: -73.8094, venueCount: 9 });
  assert.equal(areas.find((a) => a.slug === 'east-village')?.name, 'East Village');
});

test('areas: a small group in another borough is dropped, not merged into the big one', () => {
  // The bug: 2 Queens venues pulled Manhattan's Murray Hill 1.4 km east.
  const areas = buildAreas([g('Murray Hill', 'Manhattan', 18, 40.7486, -73.9783), g('Murray Hill', 'Queens', 2, 40.7593, -73.8094)], 8);
  assert.equal(areas.length, 1);
  assert.deepEqual(
    [areas[0].slug, areas[0].latitude, areas[0].longitude, areas[0].venueCount],
    ['murray-hill', 40.7486, -73.9783, 18]
  );
});

test('areas: the plain name goes to the borough with the most venues, wherever it was listed', () => {
  const areas = buildAreas([g('Ridgewood', 'Brooklyn', 33), g('Ridgewood', 'Queens', 42)], 8);
  assert.deepEqual(
    areas.map((a) => [a.slug, a.name, a.borough]),
    [
      ['ridgewood-brooklyn', 'Ridgewood, Brooklyn', 'Brooklyn'],
      ['ridgewood', 'Ridgewood', 'Queens'],
    ]
  );
});

test('areas: a small majority group still claims the name even when only the minority is listed', () => {
  // Queens has more venues but too few to list; Brooklyn's are listed with the borough named.
  const areas = buildAreas([g('Example', 'Queens', 7), g('Example', 'Brooklyn', 9)], 10);
  assert.equal(areas.length, 0);
  const listed = buildAreas([g('Example', 'Queens', 12), g('Example', 'Brooklyn', 9)], 8);
  assert.deepEqual(listed.map((a) => a.slug).sort(), ['example', 'example-brooklyn']);
});

test('areas: slugs are unique even when names collide after slugifying', () => {
  const areas = buildAreas([g('St. George', 'Staten Island', 10), g('St George', 'Staten Island', 9), g('Example Queens', 'Bronx', 9), g('Example', 'Bronx', 20), g('Example', 'Queens', 8)], 8);
  const slugs = areas.map((a) => a.slug);
  assert.equal(new Set(slugs).size, slugs.length);
  // Plain names win clashes, so an existing area's slug never changes.
  assert.equal(areas.find((a) => a.name === 'Example Queens')?.slug, 'example-queens');
  assert.equal(areas.find((a) => a.name === 'Example, Queens')?.slug, 'example-queens-2');
});

test('areas: sorted by borough, biggest first', () => {
  const areas = buildAreas([g('A', 'Queens', 9), g('B', 'Brooklyn', 9), g('C', 'Brooklyn', 30)], 8);
  assert.deepEqual(areas.map((a) => a.name), ['C', 'B', 'A']);
});

test('an area has its short name where one is listed, by its name with any borough added', () => {
  const areas = buildAreas([g('Bedford-Stuyvesant', 'Brooklyn', 26), g('Lower East Side', 'Manhattan', 46), g('Lower East Side', 'Queens', 9), g('Ridgewood', 'Queens', 42), g('Ridgewood', 'Brooklyn', 33), g('Williamsburg', 'Brooklyn', 92)], 8);
  const by = (name: string) => areas.find((a) => a.name === name);
  assert.equal(by('Bedford-Stuyvesant')?.shortName, 'Bed-Stuy');
  assert.equal(by('Lower East Side')?.shortName, 'LES');
  assert.equal(by('Lower East Side, Queens')?.shortName, undefined);
  assert.equal(by('Ridgewood, Brooklyn')?.shortName, 'Ridgewood BK');
  assert.equal(by('Ridgewood')?.shortName, undefined);
  assert.ok(!('shortName' in by('Williamsburg')!));
});
