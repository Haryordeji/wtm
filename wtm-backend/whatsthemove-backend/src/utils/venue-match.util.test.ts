import { test } from 'node:test';
import assert from 'node:assert/strict';
import { matchVanishedVenues, normalizeVenueName, VenuePoint } from './venue-match.util';

// About 11 m per 0.0001 degree of latitude.
const v = (id: string, name: string, latitude = 40.7265, longitude = -73.984): VenuePoint => ({ id, name, latitude, longitude });

test('names match regardless of case, accents, apostrophes and punctuation', () => {
  assert.equal(normalizeVenueName("Sophie's"), normalizeVenueName('SOPHIES'));
  assert.equal(normalizeVenueName('Café Lola'), normalizeVenueName('Cafe  Lola'));
  assert.equal(normalizeVenueName('Rudy’s Bar & Grill'), 'rudys bar grill');
  assert.notEqual(normalizeVenueName('Bar 13'), normalizeVenueName('Bar 31'));
});

test('a re-mapped venue (new id, same name, a few meters away) is matched', () => {
  const moves = matchVanishedVenues([v('old', "Sophie's")], [v('new', 'Sophies', 40.7266), v('other', 'Lucky Jack’s')]);
  assert.deepEqual(Array.from(moves), [['old', 'new']]);
});

test('no match beyond 50 m, or under another name', () => {
  // 0.0005 degrees of latitude is about 56 m.
  assert.equal(matchVanishedVenues([v('old', 'Doc Holliday’s')], [v('far', 'Doc Holliday’s', 40.727)]).size, 0);
  assert.equal(matchVanishedVenues([v('old', 'Doc Holliday’s')], [v('near', 'Holliday Bar', 40.7265)]).size, 0);
  // 0.0004 degrees is about 44 m: still the same place.
  assert.equal(matchVanishedVenues([v('old', 'Doc Holliday’s')], [v('near', 'Doc Hollidays', 40.7269)]).get('old'), 'near');
});

test('the nearest of several same-named candidates wins', () => {
  const moves = matchVanishedVenues([v('old', 'The Library')], [v('b', 'The Library', 40.7268), v('a', 'The Library', 40.7266)]);
  assert.equal(moves.get('old'), 'a');
});

test('a venue never matches itself, and unnamed records never match', () => {
  assert.equal(matchVanishedVenues([v('same', 'Bar')], [v('same', 'Bar')]).size, 0);
  assert.equal(matchVanishedVenues([v('old', '!!!')], [v('new', '???')]).size, 0);
});

test('several vanished venues can land on one new record', () => {
  const moves = matchVanishedVenues([v('dup1', 'Mona’s'), v('dup2', 'Monas', 40.7264)], [v('new', 'Mona’s', 40.72645)]);
  assert.deepEqual(Object.fromEntries(moves), { dup1: 'new', dup2: 'new' });
});
