// The venue build's reading of OpenStreetMap opening hours. Minutes from the
// day's midnight, Mon..Sun; a night past midnight runs beyond 1440.

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { duplicates, isOffice, isPlausible, nameKey, parseHours } from './build-venue-data';

const MON = 0, THU = 3, FRI = 4, SAT = 5, SUN = 6;

test('a later rule does not cut the night before short', () => {
  const week = parseHours('Mo-Fr 16:00-04:00; Sa-Su 14:00-04:00')!;
  assert.deepEqual(week[FRI], [[960, 1680]]); // Friday until 4am, not midnight
  assert.deepEqual(week[SAT], [[840, 1680]]);
  assert.deepEqual(week[SUN], [[840, 1680]]);
});

test('every night keeps its own closing time across several rules', () => {
  const week = parseHours('Mo-Th 15:00-02:00; Fr 15:00-04:00; Sa 12:00-04:00; Su 12:00-02:00')!;
  assert.deepEqual(week[THU], [[900, 1560]]);
  assert.deepEqual(week[FRI], [[900, 1680]]);
  assert.deepEqual(week[SAT], [[720, 1680]]);
  assert.deepEqual(week[SUN], [[720, 1560]]);
});

test('a night that a later rule closes at midnight stays closed at midnight', () => {
  const week = parseHours('Mo-Su 17:00-02:00; Su 17:00-24:00')!;
  assert.deepEqual(week[SAT], [[1020, 1560]]);
  assert.deepEqual(week[SUN], [[1020, 1440]]); // not until 2am from the first rule
  assert.deepEqual(week[MON], [[1020, 1560]]);
});

test('additional rules keep their own nights', () => {
  const week = parseHours('Mo-Th 16:00-24:00, Fr-Sa 16:00-01:00; Su 16:00-24:00')!;
  assert.deepEqual(week[THU], [[960, 1440]]);
  assert.deepEqual(week[FRI], [[960, 1500]]);
  assert.deepEqual(week[SAT], [[960, 1500]]);
  assert.deepEqual(week[SUN], [[960, 1440]]);
});

test('a day closed by a later rule still ends the night before as written', () => {
  const week = parseHours('Fr 22:00-04:00; Sa off')!;
  assert.deepEqual(week[FRI], [[1320, 1680]]);
  assert.deepEqual(week[SAT], []);
});

test('hours that open at midnight on their own are kept as written', () => {
  const week = parseHours('Mo-Th 14:00-05:00; Fr-Su 00:00-05:00')!;
  assert.deepEqual(week[THU], [[840, 1740]]);
  assert.deepEqual(week[FRI], []);
  assert.deepEqual(week[SAT], [[0, 300]]);
});

test('unparseable or open-ended hours are unknown', () => {
  assert.equal(parseHours('sometimes'), null);
  assert.equal(parseHours('Mo-Su 17:00+'), null);
  assert.equal(parseHours(undefined), null);
});

test("a day's own early hours that run on from the night before stay", () => {
  const week = parseHours('Su 20:00-02:00; Mo 02:00-05:00')!;
  const sundayNight = week[SUN].flatMap(([s, e]) => [s, e]);
  const monday = week[MON].flatMap(([s, e]) => [s, e]);
  // Open Sunday 8pm through Monday 5am, however the pieces are split.
  assert.equal(sundayNight[0], 1200);
  assert.equal(Math.max(...sundayNight, ...monday.map((m) => m + 1440)), 1740);
});

// The build's sanity checks (B-43).
test('hours past 8am, or over 20 hours a day in any number of stretches, are not trusted', () => {
  const week = (day: Array<[number, number]>) => Array.from({ length: 7 }, () => day);
  assert.equal(isPlausible(week([[1080, 1500]])), true); // 6pm to 1am
  assert.equal(isPlausible(week([[1320, 1860]])), true); // 10pm to 7am, an after-hours club
  assert.equal(isPlausible(week([[1080, 2100]])), false); // "18:00-11:00": open till 11am
  assert.equal(isPlausible(week([[0, 600], [660, 1440]])), false); // 23 hours in two stretches
  assert.equal(isPlausible(week([[900, 900]])), false); // ends as it starts
});

test('names match across accents and case, not across scripts or symbols', () => {
  assert.equal(nameKey('Café Mogador'), nameKey('CAFE MOGADOR'));
  assert.notEqual(nameKey('Tørst'), nameKey('Trst'));
  assert.notEqual(nameKey('酒吧'), nameKey('居酒屋'));
  assert.equal(nameKey('🍺 🍺'), '');
});

test('only same-named places within 50 m merge, keeping the most complete', () => {
  const at = (sourceId: string, name: string, metersNorth: number, dataQuality = 0.5) => ({
    sourceId,
    name,
    latitude: 40.72 + metersNorth / 111_000,
    longitude: -73.99,
    dataQuality,
  });
  const dropped = duplicates([
    at('a', 'Café Mogador', 0, 0.4),
    at('b', 'Cafe Mogador', 20, 0.9), // the same place: b is more complete
    at('c', '酒吧', 0),
    at('d', '居酒屋', 10), // two places with names in Chinese
    at('e', '🍺', 0),
    at('f', '🍺', 5), // no letters or digits: never a match
    at('g', 'Tørst', 0),
    at('h', 'Tørst', 400), // same name, a block apart
  ]);
  assert.deepEqual([...dropped], ['a']);
});

test("a place whose name says it's an office is left out, a bar called The Office isn't", () => {
  for (const name of ['Sixpoint Corporate Office', 'Acme Brewing Headquarters', 'Brewery Head Office']) assert.equal(isOffice(name), true, name);
  for (const name of ['The Office', 'Office Bar', 'Knitting Factory', 'Other Half Brewing', 'Sixpoint Brewery at Brookfield Place']) assert.equal(isOffice(name), false, name);
});
