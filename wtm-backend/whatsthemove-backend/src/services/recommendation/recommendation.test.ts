import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  CandidateInput,
  circleComponent,
  crowdReason,
  friendsComponent,
  FriendSignal,
  namesPhrase,
  netPeople,
  nightContext,
  openTonight,
  promoteTopReason,
  pruneCommonReasons,
  reachFactor,
  scoreCandidate,
  ScoringContext,
  tasteSaid,
} from './scoring';
import { ADJUST } from '../../constants/recommendation';
import { cosine, sharedTasteKeys, tasteAffinity, userTasteVector, venueTasteVector } from './taste';
import { diversify } from './diversify';
import { HoursStatus } from '../../utils/hours.util';

const open: HoursStatus = { state: 'open', label: 'Open till 2am', minutesUntilChange: 200 };

const ctx = (over: Partial<ScoringContext> = {}): ScoringContext => ({
  mode: 'tonight',
  phase: 'live',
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

test('taste: "late nights" is named only when nothing else matched, since the card shows the hours', () => {
  const texts = (c: ScoringContext) => scoreCandidate(c, candidate()).reasons.map((r) => r.text);
  assert.ok(texts(ctx()).includes('Matches your taste for cocktails'), texts(ctx()).join(' | '));
  const lateOnly = ctx({ userTaste: userTasteVector(['late_night'], []) });
  assert.ok(texts(lateOnly).includes('Matches your taste for late nights'), texts(lateOnly).join(' | '));
  // The same rule names a group's shared vibes ("Good for ..."): late nights
  // only alone, and never more than two.
  assert.deepEqual(tasteSaid(['late_night', 'lgbtq']), ['lgbtq']);
  assert.deepEqual(tasteSaid(['cocktails', 'late_night', 'dancing']), ['cocktails', 'dancing']);
  assert.deepEqual(tasteSaid(['late_night']), ['late_night']);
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

test('score: before the evening, tonight keeps what opens this evening at full weight', () => {
  const ahead = ctx({ phase: 'ahead' });
  const later: HoursStatus = { state: 'opens_later', label: 'Opens at 5pm', minutesUntilChange: 400 };
  const openNow = scoreCandidate(ahead, candidate({ openThisEvening: true }));
  const opensLater = scoreCandidate(ahead, candidate({ hours: later, openThisEvening: true }));
  assert.equal(opensLater.excluded, false);
  assert.equal(opensLater.score, openNow.score);
  // Open now but done before the evening (a lunch spot), or closed tonight.
  assert.equal(scoreCandidate(ahead, candidate({ openThisEvening: false })).excluded, true);
  assert.equal(scoreCandidate(ahead, candidate({ hours: later, openThisEvening: false })).excluded, true);
  // Unknown hours: kept, at the evening's small cost.
  const unknown: HoursStatus = { state: 'unknown', label: null, minutesUntilChange: null };
  const u = scoreCandidate(ahead, candidate({ hours: unknown, openThisEvening: null }));
  assert.equal(u.excluded, false);
  assert.ok(Math.abs(u.score - openNow.score * ADJUST.HOURS_UNKNOWN.prime) < 1e-9);
  // Once the night is under way, opening later costs again.
  assert.ok(scoreCandidate(ctx(), candidate({ hours: { ...later, minutesUntilChange: 60 } })).score < openNow.score);
});

test('nightContext: the evening ahead from 4am to 4pm, the night under way from 4pm to 4am', () => {
  // 2026-12-19 is a Saturday; New York is UTC-5 in December.
  const at = (time: string) => new Date(`2026-12-19T${time}-05:00`);
  assert.deepEqual(nightContext(at('03:59:00'), 'tonight'), { phase: 'live', timeBucket: 'very_late', nightOfWeek: 5 });
  assert.deepEqual(nightContext(at('04:00:00'), 'tonight'), { phase: 'ahead', timeBucket: 'prime', nightOfWeek: 6 });
  assert.deepEqual(nightContext(at('15:59:00'), 'tonight'), { phase: 'ahead', timeBucket: 'prime', nightOfWeek: 6 });
  assert.deepEqual(nightContext(at('16:00:00'), 'tonight'), { phase: 'live', timeBucket: 'early', nightOfWeek: 6 });
  // Explore isn't about tonight: always the hour it is.
  assert.deepEqual(nightContext(at('11:00:00'), 'explore'), { phase: 'live', timeBucket: 'day', nightOfWeek: 6 });
});

test('openTonight: still possible tonight, by the clock', () => {
  // Every day 5pm-2am; 2026-12-19 is a Saturday, UTC-5.
  const bar = Array.from({ length: 7 }, () => [[1020, 1560]] as Array<[number, number]>);
  const at = (time: string) => new Date(`2026-12-19T${time}-05:00`);
  assert.equal(openTonight(bar, at('11:00:00')), true); // opens this evening
  assert.equal(openTonight(bar, at('23:00:00')), true); // open now
  assert.equal(openTonight(bar, at('01:30:00')), true); // open till 2am
  assert.equal(openTonight(bar, at('03:00:00')), false); // closed for the night
  const lunch = Array.from({ length: 7 }, () => [[660, 900]] as Array<[number, number]>);
  assert.equal(openTonight(lunch, at('12:00:00')), false); // open now, but not tonight
  assert.equal(openTonight(null, at('12:00:00')), null);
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

test('reach: free within a 20-minute walk, half by 50 minutes, only tonight', () => {
  assert.equal(reachFactor(400), 1);
  assert.equal(reachFactor(1230), 1);
  // A 50-minute walk is about 3,080 m in a straight line (walkMinutes).
  assert.ok(Math.abs(reachFactor(3080) - 0.5) < 0.01);
  assert.ok(reachFactor(5600) < reachFactor(3080));
  const far = candidate({ distanceM: 3080 });
  const ratio = (mode: 'tonight' | 'explore') => scoreCandidate(ctx({ mode }), far).score / scoreCandidate(ctx({ mode }), candidate({ distanceM: 1230 })).score;
  assert.ok(ratio('tonight') < ratio('explore'));
});

test("reach: a friend's love across town doesn't beat a match around the corner", () => {
  const near = scoreCandidate(ctx(), candidate({ distanceM: 150 }));
  const loved = { ...candidate().signals, friends: [friend('loved', 'Maya', 0.9, 2)] };
  const across = scoreCandidate(ctx(), candidate({ distanceM: 3000, signals: loved }));
  assert.ok(near.score > across.score);
  // Unless the night is decided: a friend going there, or your own plan.
  const going = { ...loved, friends: [...loved.friends, friend('going', 'Sam', 0.5, 0)] };
  assert.ok(scoreCandidate(ctx(), candidate({ distanceM: 3000, signals: going })).score > near.score);
  const planned = scoreCandidate(ctx(), candidate({ distanceM: 3000, signals: loved, viewer: { saved: false, rating: null, planned: true } }));
  assert.ok(planned.score > across.score);
});

test('reach: no walk across the water, no pick tonight, unless the night is decided (B-50)', () => {
  // Staten Island from Bay Ridge: as the crow flies it's close.
  const across = candidate({ distanceM: 2000, noWalk: true });
  assert.equal(scoreCandidate(ctx(), across).excluded, true);
  assert.equal(scoreCandidate(ctx(), candidate({ distanceM: 2000 })).excluded, false);
  const going = { ...across.signals, friends: [friend('going', 'Sam', 0.5, 0)] };
  assert.equal(scoreCandidate(ctx(), { ...across, signals: going }).excluded, false);
  assert.equal(scoreCandidate(ctx(), { ...across, viewer: { saved: false, rating: null, planned: true } }).excluded, false);
  // Exploring isn't about tonight.
  assert.equal(scoreCandidate(ctx({ mode: 'explore' }), across).excluded, false);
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

test("reasons: on a vibe chip, the chip's own fact is not a reason", () => {
  const venue = candidate({ category: 'bar', features: ['beer', 'games'], venueTaste: venueTasteVector('bar', ['beer', 'games'], {}, 0) });
  const r = scoreCandidate(ctx({ userTaste: userTasteVector(['wine'], []), vibe: 'beer' }), venue);
  assert.deepEqual(r.reasons.map((x) => x.text), ['Pool or darts']);
});

test('crowd: people vouching for a place, net of mehs', () => {
  assert.equal(netPeople(['a', 'b', 'c'], new Set()), 3);
  assert.equal(netPeople(['a', 'b', 'c'], new Set(['d'])), 2);
  // A meh and a later save from the same person count as a meh.
  assert.equal(netPeople(['a', 'b', 'c', 'd'], new Set(['d'])), 2);
  assert.equal(netPeople([], new Set(['d', 'e'])), -2);
});

test('pruning: a line on most of the list goes, but the crowd line stays and leads after tonight\'s plans, within the cap too', () => {
  const late = { kind: 'taste', text: 'Matches your taste for late nights', strength: 0.7 } as const;
  const crowd = crowdReason('beer');
  assert.equal(crowd.kind, 'crowd');
  const strong = (text: string) => ({ kind: 'friends_loved', text, strength: 1.5 }) as const;
  const items = Array.from({ length: 10 }, (_, i) => ({
    reasons: i < 6 ? [late, crowd] : i === 6 ? [strong('Maya loved it'), strong('Sam loved it'), strong('Jo loved it'), crowd] : [late, strong(`Friend ${i} loved it`)],
  }));
  pruneCommonReasons(items);
  // Six of ten share each line: the taste line goes, the crowd line stays.
  assert.deepEqual(items[0].reasons.map((r) => r.text), ['Popular with people into craft beer']);
  // A card with three stronger reasons still leads with it: it's why the
  // place is on the chip's list, and a card may show only its first line.
  assert.deepEqual(items[6].reasons.map((r) => r.text), ['Popular with people into craft beer', 'Maya loved it', 'Sam loved it']);
  assert.deepEqual(items[7].reasons.map((r) => r.text), ['Friend 7 loved it']);
  // Tonight's plans, yours and friends', stay ahead of it: a card showing
  // one line says you're going, not who likes the place.
  const plans = [{ reasons: [{ kind: 'own_planned', text: "You're going tonight", strength: 3 } as const, strong('Maya loved it'), crowd] },
    { reasons: [{ kind: 'friends_going', text: 'Maya is going tonight', strength: 2.5 } as const, strong('Sam loved it'), strong('Jo loved it'), crowd] }];
  pruneCommonReasons(plans);
  assert.deepEqual(plans[0].reasons.map((r) => r.text), ["You're going tonight", 'Popular with people into craft beer', 'Maya loved it']);
  assert.deepEqual(plans[1].reasons.map((r) => r.text), ['Maya is going tonight', 'Popular with people into craft beer', 'Sam loved it']);
});

test('top pick: the best of the next two that says why moves up', () => {
  const said = { text: 'Maya loved it' } as any;
  const order = (items: Array<{ id: string; reasons: any[]; onChip?: boolean }>) => {
    promoteTopReason(items);
    return items.map((i) => i.id).join('');
  };
  assert.equal(order([{ id: 'a', reasons: [] }, { id: 'b', reasons: [said] }, { id: 'c', reasons: [said] }]), 'bac');
  assert.equal(order([{ id: 'a', reasons: [] }, { id: 'b', reasons: [] }, { id: 'c', reasons: [said] }]), 'cab');
  assert.equal(order([{ id: 'a', reasons: [said] }, { id: 'b', reasons: [said] }]), 'ab');
  assert.equal(order([{ id: 'a', reasons: [] }, { id: 'b', reasons: [] }, { id: 'c', reasons: [] }, { id: 'd', reasons: [said] }]), 'abcd');
  // On a chip, a place with that vibe's tag is why you tapped it: a place
  // there on the crowd's word doesn't jump it, but one that's tagged can
  // jump an untagged one.
  assert.equal(order([{ id: 'a', reasons: [], onChip: true }, { id: 'b', reasons: [said] }]), 'ab');
  assert.equal(order([{ id: 'a', reasons: [] }, { id: 'b', reasons: [], onChip: true }]), 'ba');
});

test('reasons: friends outrank facts', () => {
  const venue = candidate({ category: 'bar', features: ['games'], venueTaste: venueTasteVector('bar', ['games'], {}, 0), signals: { ...candidate().signals, friends: [friend('loved')] } });
  const r = scoreCandidate(ctx(), venue);
  assert.equal(r.reasons[0].kind, 'friends_loved');
});
