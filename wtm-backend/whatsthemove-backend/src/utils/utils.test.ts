import { test } from 'node:test';
import assert from 'node:assert/strict';
import { endOfNight, formatClock, hoursStatus, nyClock, openBetween, WeeklyHours } from './hours.util';
import { distanceMeters, isInServiceArea, walkMinutes } from './geo.util';
import { ageOn, normalizePhone } from '../controllers/auth.controller';
import { tonightNotice } from '../controllers/recommendation.controller';
import { requestLocation, requestSeen } from './http.util';
import type { Request } from 'express';

// 2026-04-17 is a Friday. New York is UTC-4 in April (EDT).
const ny = (iso: string) => new Date(`${iso}-04:00`);

// Mon-Thu 5pm-2am, Fri-Sat 5pm-4am, Sun closed.
const bar: WeeklyHours = [
  [[1020, 1560]],
  [[1020, 1560]],
  [[1020, 1560]],
  [[1020, 1560]],
  [[1020, 1680]],
  [[1020, 1680]],
  [],
];

test('nyClock reads New York wall-clock time', () => {
  assert.deepEqual(nyClock(ny('2026-04-17T23:30:00')), { weekday: 4, minute: 23 * 60 + 30, hour: 23 });
  assert.equal(nyClock(ny('2026-04-18T01:15:00')).weekday, 5); // Saturday, early hours
});

test('formatClock', () => {
  assert.equal(formatClock(0), 'midnight');
  assert.equal(formatClock(720), 'noon');
  assert.equal(formatClock(1560), '2am');
  assert.equal(formatClock(1050), '5:30pm');
});

test('open in the evening says when it closes', () => {
  assert.deepEqual(hoursStatus(bar, ny('2026-04-17T22:00:00')), { state: 'open', label: 'Open till 4am', minutesUntilChange: 360 });
});

test('after midnight counts as the previous night', () => {
  // Saturday 1:30am is still Friday night: open till 4am.
  const s = hoursStatus(bar, ny('2026-04-18T01:30:00'));
  assert.equal(s.state, 'open');
  assert.equal(s.label, 'Open till 4am');
});

test('closing soon within the last hour', () => {
  const s = hoursStatus(bar, ny('2026-04-16T01:20:00')); // Thursday 1:20am, Wednesday night closes 2am
  assert.equal(s.state, 'closing_soon');
  assert.equal(s.minutesUntilChange, 40);
});

test('a place that opens at midnight opens tonight, even from early morning', () => {
  // Opens only Friday night after midnight (Saturday 00:00-04:00).
  const lateOnly: WeeklyHours = [[], [], [], [], [], [[0, 240]], []];
  const s = hoursStatus(lateOnly, ny('2026-04-17T05:50:00')); // Friday 5:50am, 18h10m before it opens
  assert.equal(s.state, 'opens_later');
  assert.equal(s.label, 'Opens at midnight');
  assert.equal(hoursStatus(lateOnly, ny('2026-04-16T05:50:00')).state, 'closed'); // Thursday: not tonight
});

test('before 5am, an opening after the night reads as tomorrow', () => {
  const cafe: WeeklyHours = Array.from({ length: 7 }, () => [[660, 1080]]); // 11am-6pm daily
  assert.equal(hoursStatus(cafe, ny('2026-04-17T01:00:00')).label, 'Opens tomorrow 11am'); // Friday 1am, still Thursday night
  assert.equal(hoursStatus(cafe, ny('2026-04-17T04:30:00')).label, 'Opens at 11am'); // after last call: the night is over
  assert.equal(hoursStatus(cafe, ny('2026-04-17T08:00:00')).label, 'Opens at 11am');
});

test('opens later today', () => {
  const s = hoursStatus(bar, ny('2026-04-17T15:00:00'));
  assert.equal(s.state, 'opens_later');
  assert.equal(s.label, 'Opens at 5pm');
  assert.equal(s.minutesUntilChange, 120);
});

test('closed all Sunday: "Closed today" until tomorrow is close enough to mention', () => {
  const evening = hoursStatus(bar, ny('2026-04-19T21:00:00')); // Sunday 9pm, opens Monday 5pm (20h)
  assert.equal(evening.state, 'closed');
  assert.equal(evening.label, 'Closed today');
  const late = hoursStatus(bar, ny('2026-04-19T23:30:00')); // 17.5h away
  assert.equal(late.state, 'opens_later');
  assert.equal(late.label, 'Opens tomorrow 5pm');
});

test('unknown hours never claim open or closed', () => {
  assert.equal(hoursStatus(null, new Date()).state, 'unknown');
  assert.equal(hoursStatus([[1, 2]], new Date()).state, 'unknown'); // malformed
});

test('24 hours', () => {
  const always: WeeklyHours = Array.from({ length: 7 }, () => [[0, 1440]] as Array<[number, number]>);
  assert.equal(hoursStatus(always, ny('2026-04-17T03:00:00')).label, 'Open 24 hours');
});

test('openBetween: is it open at any time this evening (4pm to 4am)', () => {
  const evening = (at: Date) => openBetween(bar, at, 16 * 60, 28 * 60);
  assert.equal(evening(ny('2026-04-17T11:00:00')), true); // Friday: opens 5pm
  assert.equal(evening(ny('2026-04-19T11:00:00')), false); // Sunday: closed (Saturday's night ends 4am)
  const lunch: WeeklyHours = Array.from({ length: 7 }, () => [[660, 900]] as Array<[number, number]>);
  assert.equal(openBetween(lunch, ny('2026-04-17T12:00:00'), 16 * 60, 28 * 60), false); // open now, done by 3pm
  assert.equal(openBetween(null, ny('2026-04-17T12:00:00'), 16 * 60, 28 * 60), null);
});

test('tonightNotice: says why the list is for later, naming the night right after last call', () => {
  const sat = (time: string) => new Date(`2026-12-19T${time}-05:00`);
  assert.equal(tonightNotice('live', sat('22:00:00')), null);
  assert.equal(tonightNotice(null, sat('11:00:00')), null);
  assert.equal(tonightNotice('ahead', sat('04:30:00')), 'Bars are closed now. These picks are for Saturday night.');
  assert.equal(tonightNotice('ahead', sat('11:00:00')), 'Picks for tonight, including places that open later.');
});

test('endOfNight is the next 5am in New York', () => {
  assert.equal(endOfNight(ny('2026-04-17T22:00:00')).toISOString(), ny('2026-04-18T05:00:00').toISOString());
  assert.equal(endOfNight(ny('2026-04-18T02:00:00')).toISOString(), ny('2026-04-18T05:00:00').toISOString());
  assert.equal(endOfNight(ny('2026-04-18T06:00:00')).toISOString(), ny('2026-04-19T05:00:00').toISOString());
  // After last call, plans are for the night ahead, not the hour left.
  assert.equal(endOfNight(ny('2026-04-18T04:30:00')).toISOString(), ny('2026-04-19T05:00:00').toISOString());
});

test('requestLocation reads "lat,lng" from the header and nothing else', () => {
  const req = (header?: string) => ({ get: () => header }) as unknown as Request;
  assert.deepEqual(requestLocation(req('40.726, -73.982')), { lat: 40.726, lng: -73.982 });
  assert.equal(requestLocation(req(undefined)), null);
  // Number('') is 0: an empty half must not read as the equator.
  for (const bad of [',', '40.7,', ',-73.9', '40.7', '40.7,-73.9,1', 'abc,def', '91,0']) {
    assert.throws(() => requestLocation(req(bad)), (e: { code?: string }) => e.code === 'INVALID_LOCATION', bad);
  }
});

test('requestSeen reads "venueId:count" pairs, ignoring anything malformed', () => {
  const req = (header?: string) => ({ get: () => header }) as unknown as Request;
  const a = '0b0f5c3e-8a7d-4a39-9a2c-1f7e2b3c4d5e';
  const b = '1c1f5c3e-8a7d-4a39-9a2c-1f7e2b3c4d5e';
  assert.deepEqual([...requestSeen(req(`${a}:3, ${b}:1`))], [[a, 3], [b, 1]]);
  assert.equal(requestSeen(req(undefined)).size, 0);
  // Bad ids, counts and shapes are dropped, never an error: the list matters more.
  assert.deepEqual([...requestSeen(req(`nope:2,${a}:0,${a}:-1,${a}:1.5,${a},${b}:x,:4,${b}:2`))], [[b, 2]]);
  assert.equal(requestSeen(req(`${a}:9999`)).get(a), 50);
  const many = Array.from({ length: 150 }, (_, i) => `${a.slice(0, -3)}${String(i).padStart(3, '0')}:1`).join(',');
  assert.equal(requestSeen(req(many)).size, 100);
});

test('distance and walking time', () => {
  // About 1 km apart along a Manhattan avenue.
  const d = distanceMeters({ lat: 40.7265, lng: -73.9815 }, { lat: 40.7355, lng: -73.9815 });
  assert.ok(d > 990 && d < 1010, `got ${d}`);
  assert.equal(walkMinutes(1000), 16);
  assert.equal(isInServiceArea({ lat: 40.73, lng: -73.99 }), true);
  assert.equal(isInServiceArea({ lat: 34.05, lng: -118.24 }), false); // Los Angeles
});

test('phone numbers normalize to +1 and reject junk', () => {
  assert.equal(normalizePhone('(212) 555-0100'), '+12125550100');
  assert.equal(normalizePhone('+1 212 555 0100'), '+12125550100');
  assert.equal(normalizePhone('555-0100'), null);
});

test('age counts birthdays correctly', () => {
  const on = new Date('2026-12-18T12:00:00Z');
  assert.equal(ageOn(new Date('2005-12-18T00:00:00Z'), on), 21);
  assert.equal(ageOn(new Date('2005-12-19T00:00:00Z'), on), 20);
});
