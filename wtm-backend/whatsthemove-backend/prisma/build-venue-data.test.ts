// The venue build's reading of OpenStreetMap opening hours. Minutes from the
// day's midnight, Mon..Sun; a night past midnight runs beyond 1440.

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseHours } from './build-venue-data';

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
