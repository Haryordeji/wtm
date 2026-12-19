import { test } from 'node:test';
import assert from 'node:assert/strict';
import { CandidateInput, circleComponent, friendsComponent, FriendSignal, namesPhrase, scoreCandidate, ScoringContext } from './scoring';
import { cosine, sharedTasteKeys, tasteAffinity, userTasteVector, venueTasteVector } from './taste';
import { diversify } from './diversify';
import { HoursStatus } from '../../utils/hours.util';

const open: HoursStatus = { state: 'open', label: 'Open till 2am', minutesUntilChange: 200 };

const ctx = (over: Partial<ScoringContext> = {}): ScoringContext => ({
  mode: 'tonight',
  timeBucket: 'prime',
  nightOfWeek: 5,
  nearScaleM: 1400,
  userTaste: userTasteVector(['cocktails', 'late_night'], []),
  ...over,
});

const candidate = (over: Partial<CandidateInput> = {}): CandidateInput => ({
  category: 'cocktail_bar',
  features: ['late_night'],
  venueTaste: venueTasteVector('cocktail_bar', ['late_night'], {}, 0),
  distanceM: 400,
  dataQuality: 0.8,
  hours: open,
  signals: { friends: [], circlePeople: 0, circleWeighted: 0, popularity: 0, popularPeople: 0, similar: null, impressions7d: 0 },
  viewer: { saved: false, rating: null, planned: false },
  ...over,
});

const friend = (kind: FriendSignal['kind'], firstName = 'Maya', affinity = 0.5, ageDays = 10): FriendSignal => ({
  userId: firstName,
  firstName,
  kind,
  ageDays,
  affinity,
});

test('taste: onboarding vibes alone produce a sensible match', () => {
  const user = userTasteVector(['cocktails'], []);
  const cocktail = venueTasteVector('cocktail_bar', [], {}, 0);
  const brewery = venueTasteVector('brewery', [], {}, 0);
  assert.ok(cosine(user, cocktail) > 0.9);
  assert.equal(cosine(user, brewery), 0);
});

test('taste: a meh moves the vector away from that kind of place', () => {
  const before = userTasteVector(['beer', 'cocktails'], []);
  const after = userTasteVector(['beer', 'cocktails'], [
    { category: 'brewery', features: [], weight: -0.4 },
    { category: 'brewery', features: [], weight: -0.4 },
  ]);
  const brewery = venueTasteVector('brewery', [], {}, 0);
  assert.ok(cosine(after, brewery) < cosine(before, brewery));
});

test('taste: fans teach a venue vibes its data never had, slowly at first', () => {
  const bare = venueTasteVector('bar', [], {}, 0);
  assert.equal(bare.dive, undefined);
  const fewFans = venueTasteVector('bar', [], { dive: 2 }, 2);
  const manyFans = venueTasteVector('bar', [], { dive: 20 }, 20);
  assert.ok(fewFans.dive! > 0 && manyFans.dive! > fewFans.dive!);
});

test('taste: explanation keys are the strongest overlap', () => {
  const user = userTasteVector(['cocktails', 'dancing', 'wine'], []);
  const venue = venueTasteVector('nightclub', ['cocktails'], {}, 0);
  assert.deepEqual(sharedTasteKeys(user, venue).sort(), ['cocktails', 'dancing']);
});

test('taste affinity is neutral when a person has no data', () => {
  assert.equal(tasteAffinity({}, { cocktails: 1 }), 0.5);
});

test('friends: more friends saturate, a meh drags down, plans beat saves', () => {
  const one = friendsComponent([friend('loved')]);
  const three = friendsComponent([friend('loved', 'A'), friend('loved', 'B'), friend('loved', 'C')]);
  assert.ok(one > 0.4 && one < 0.7, `one love: ${one}`);
  assert.ok(three > one && three < 1);
  assert.ok(friendsComponent([friend('meh')]) < 0);
  assert.ok(friendsComponent([friend('going')]) > friendsComponent([friend('saved')]));
});

test('friends: a closely matched friend counts more than a mismatched one', () => {
  assert.ok(friendsComponent([friend('loved', 'Maya', 0.95)]) > friendsComponent([friend('loved', 'Sam', 0.05)]));
});

test('friends: old opinions fade', () => {
  assert.ok(friendsComponent([friend('loved', 'Maya', 0.5, 5)]) > friendsComponent([friend('loved', 'Maya', 0.5, 1500)]));
});

test('circle: nothing below the anonymity threshold', () => {
  assert.equal(circleComponent(2, 2), 0);
  assert.ok(circleComponent(3, 3) > 0);
});

test('names read naturally', () => {
  assert.equal(namesPhrase(['Maya']), 'Maya');
  assert.equal(namesPhrase(['Maya', 'Sam']), 'Maya and Sam');
  assert.equal(namesPhrase(['Maya', 'Sam', 'Leo']), 'Maya and 2 friends');
  assert.equal(namesPhrase(['Maya', 'Maya']), 'Maya');
});

test('score: friend love outranks a bare match and explains itself first', () => {
  const bare = scoreCandidate(ctx(), candidate());
  const loved = scoreCandidate(ctx(), candidate({ signals: { ...candidate().signals, friends: [friend('loved')] } }));
  assert.ok(loved.score > bare.score);
  assert.equal(loved.reasons[0].text, 'Maya loved it');
});

test('score: a plan tonight is the headline', () => {
  const s = scoreCandidate(
    ctx(),
    candidate({ signals: { ...candidate().signals, friends: [friend('going', 'Sam'), friend('loved', 'Maya')] } })
  );
  assert.equal(s.reasons[0].text, 'Sam is going tonight');
});

test('score: tonight hides closed places and ones opening too late, explore keeps them', () => {
  const closed: HoursStatus = { state: 'closed', label: 'Closed today', minutesUntilChange: null };
  const late: HoursStatus = { state: 'opens_later', label: 'Opens at 9pm', minutesUntilChange: 400 };
  assert.equal(scoreCandidate(ctx(), candidate({ hours: closed })).excluded, true);
  assert.equal(scoreCandidate(ctx(), candidate({ hours: late })).excluded, true);
  assert.equal(scoreCandidate(ctx({ mode: 'explore' }), candidate({ hours: closed })).excluded, false);
});

test('score: unknown hours cost a little, never exclude', () => {
  const unknown: HoursStatus = { state: 'unknown', label: null, minutesUntilChange: null };
  const a = scoreCandidate(ctx(), candidate());
  const b = scoreCandidate(ctx(), candidate({ hours: unknown }));
  assert.equal(b.excluded, false);
  assert.ok(b.score < a.score && b.score > a.score * 0.8);
});

test('score: nearer wins, all else equal', () => {
  assert.ok(scoreCandidate(ctx(), candidate({ distanceM: 200 })).score > scoreCandidate(ctx(), candidate({ distanceM: 2500 })).score);
});

test('score: your own meh buries a place', () => {
  const a = scoreCandidate(ctx(), candidate());
  const b = scoreCandidate(ctx(), candidate({ viewer: { saved: false, rating: 'meh', planned: false } }));
  assert.ok(b.score < a.score * 0.5);
});

test('score: repeated unacted impressions rotate a place out, gently', () => {
  const fresh = scoreCandidate(ctx(), candidate());
  const stale = scoreCandidate(ctx(), candidate({ signals: { ...candidate().signals, impressions7d: 20 } }));
  assert.ok(stale.score < fresh.score && stale.score >= fresh.score * 0.8 - 1e-9);
});

test('score: a club fits 1am on a Saturday better than 7pm on a Tuesday', () => {
  const club = candidate({ category: 'nightclub', venueTaste: venueTasteVector('nightclub', [], {}, 0) });
  const late = scoreCandidate(ctx({ timeBucket: 'late', nightOfWeek: 5 }), club);
  const early = scoreCandidate(ctx({ timeBucket: 'early', nightOfWeek: 2 }), club);
  assert.ok(late.score > early.score);
});

test('every component stays in range', () => {
  const s = scoreCandidate(
    ctx(),
    candidate({
      signals: {
        friends: [friend('going'), friend('loved', 'B'), friend('saved', 'C')],
        circlePeople: 9,
        circleWeighted: 9,
        popularity: 1,
        popularPeople: 30,
        similar: { anchorName: 'Dear Irving', score: 0.8 },
        impressions7d: 0,
      },
    })
  );
  for (const [k, v] of Object.entries(s.components)) assert.ok(v >= -0.5 && v <= 1, `${k}=${v}`);
  assert.ok(s.reasons.some((r) => r.text === 'Fans of Dear Irving love it too'));
});

test('diversify spreads categories without burying the best match', () => {
  const at = (i: number) => ({ lat: 40.72 + i * 0.01, lng: -73.99 });
  const items = [
    { score: 0.9, category: 'cocktail_bar', neighborhood: 'EV', ...at(0) },
    { score: 0.88, category: 'cocktail_bar', neighborhood: 'EV', ...at(0) },
    { score: 0.87, category: 'cocktail_bar', neighborhood: 'EV', ...at(0) },
    { score: 0.8, category: 'dive_bar', neighborhood: 'LES', ...at(1) },
    { score: 0.78, category: 'nightclub', neighborhood: 'WB', ...at(2) },
  ];
  const out = diversify(items, 3);
  assert.equal(out[0].score, 0.9);
  assert.equal(new Set(out.map((o) => o.category)).size, 3);
});

test('hours: unknown hours costs more after 2am, so a place known to be open wins', () => {
  const unknown: HoursStatus = { state: 'unknown', label: null, minutesUntilChange: null };
  const bar = { category: 'bar' as const, features: [], venueTaste: venueTasteVector('bar', [], {}, 0) };
  const latePrime = scoreCandidate(ctx({ timeBucket: 'prime' }), candidate({ ...bar, hours: unknown, distanceM: 100 }));
  const lateNight = scoreCandidate(ctx({ timeBucket: 'very_late' }), candidate({ ...bar, hours: unknown, distanceM: 100 }));
  const openNight = scoreCandidate(ctx({ timeBucket: 'very_late' }), candidate({ ...bar, hours: open, distanceM: 250 }));
  assert.ok(lateNight.score / latePrime.score < 0.95, 'after 2am unknown is penalized harder than in prime time');
  assert.ok(openNight.score > lateNight.score, 'open and a bit further beats unknown and closer after 2am');
});

test('reasons: a card with nothing personal still says what the place offers', () => {
  const plain = candidate({ category: 'bar', features: ['live_music', 'outdoor', 'late_night'], venueTaste: venueTasteVector('bar', ['live_music', 'outdoor', 'late_night'], {}, 0) });
  const r = scoreCandidate(ctx({ userTaste: userTasteVector(['wine'], []) }), plain);
  assert.deepEqual(r.reasons.map((x) => x.text), ['Live music', 'Outdoor seating']);
  assert.ok(r.reasons.every((x) => x.kind.startsWith('feature_')));
});

test('reasons: a fact already covered by a taste match is not repeated', () => {
  const venue = candidate({ category: 'bar', features: ['live_music'], venueTaste: venueTasteVector('bar', ['live_music'], {}, 0) });
  const r = scoreCandidate(ctx({ userTaste: userTasteVector(['live_music'], []) }), venue);
  const texts = r.reasons.map((x) => x.text);
  assert.ok(texts.includes('Matches your taste for live music'));
  assert.ok(!texts.includes('Live music'));
});

test('reasons: friends outrank facts', () => {
  const venue = candidate({ category: 'bar', features: ['games'], venueTaste: venueTasteVector('bar', ['games'], {}, 0), signals: { ...candidate().signals, friends: [friend('loved')] } });
  const r = scoreCandidate(ctx(), venue);
  assert.equal(r.reasons[0].kind, 'friends_loved');
});
