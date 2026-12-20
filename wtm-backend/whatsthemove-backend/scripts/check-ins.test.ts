import { test } from 'node:test';
import assert from 'node:assert/strict';
import { tallyCheckIns, weekOf, type Night, type RatingRow, type RateEvent } from './check-ins';

const H = 3600_000;
// Friday 2026-12-18's night: planned at 6pm New York time, over at 5am Saturday.
const planned = new Date('2026-12-18T23:00:00Z');
const ended = new Date('2026-12-19T10:00:00Z');
const now = new Date('2026-12-25T12:00:00Z');
const night = (userId: string, venueId = 'v1', endedAt = ended, plannedAt = planned): Night => ({ userId, venueId, plannedAt, endedAt });
const rating = (userId: string, at: Date, createdAt = at, venueId = 'v1'): RatingRow => ({ userId, venueId, createdAt, updatedAt: at });
const rate = (userId: string, at: Date, surface: string | null): RateEvent => ({ userId, surface, createdAt: new Date(at.getTime() + 40) });

test('check-ins: a night counts in the week of its evening, in New York days', () => {
  assert.equal(weekOf(ended), '2026-12-14'); // Friday's night, Monday the 14th
  assert.equal(weekOf(new Date('2026-12-14T10:00:00Z')), '2026-12-07'); // Sunday's night ends Monday 5am
  assert.equal(weekOf(new Date('2026-12-15T10:00:00Z')), '2026-12-14'); // Monday's night
});

test('check-ins: a rating within 36 hours answers the night, by where it was made', () => {
  const nextDay = new Date(ended.getTime() + 8 * H);
  const late = new Date(ended.getTime() + 40 * H);
  const { weeks, open } = tallyCheckIns(
    [night('a'), night('b'), night('c'), night('d')],
    [rating('a', nextDay), rating('b', nextDay), rating('c', nextDay), rating('d', late)],
    [rate('a', nextDay, 'map'), rate('b', nextDay, 'reminder'), rate('c', nextDay, 'tonight'), rate('d', late, 'map')],
    now
  );
  assert.equal(open, 0);
  assert.equal(weeks.length, 1);
  assert.deepEqual(weeks[0], {
    week: '2026-12-14',
    ended: 4,
    rated: 3,
    where: { 'map sheet': 1, 'list card': 1, reminder: 1, 'place page': 0, other: 0 },
  });
});

test("check-ins: an old rating doesn't answer, and one changed later counts when it was made", () => {
  const before = new Date(planned.getTime() - 30 * 24 * H);
  const nextDay = new Date(ended.getTime() + 6 * H);
  const changedLater = new Date(now.getTime() - H);
  const { weeks } = tallyCheckIns(
    [night('old'), night('changed')],
    [rating('old', before), rating('changed', changedLater, nextDay)],
    [rate('old', before, 'venue'), rate('changed', nextDay, 'tonight'), rate('changed', changedLater, 'venue')],
    now
  );
  assert.equal(weeks[0].rated, 1);
  assert.equal(weeks[0].where['list card'], 1);
});

test('check-ins: nights still inside their 36 hours are open, and a rating without its event is "other"', () => {
  const soon = new Date(now.getTime() - 10 * H);
  const nextDay = new Date(ended.getTime() + 2 * H);
  const { weeks, open } = tallyCheckIns(
    [night('a', 'v1', soon, new Date(soon.getTime() - 11 * H)), night('b')],
    [rating('b', nextDay)],
    [rate('b', new Date(nextDay.getTime() + 5 * 60_000), 'map'), rate('other-person', nextDay, 'map')],
    now
  );
  assert.equal(open, 1);
  assert.equal(weeks[0].ended, 1);
  assert.equal(weeks[0].where.other, 1);
});
