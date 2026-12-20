// Pure scoring: no database, no clock reads (instants come in as arguments).
// engine.ts gathers the inputs.
//
// A candidate's score is a weighted sum of eight 0..1 components (weights per
// surface in constants/recommendation.ts), then multipliers for hours, the
// viewer's own history and fatigue. Every component that contributes also
// produces a reason, so the app can say why a place is on the list.

import {
  ADJUST,
  Component,
  FRIEND_SIGNAL_WEIGHTS,
  FriendSignalKind,
  NIGHT,
  POPULAR,
  REASONS,
  RecommendationMode,
  SIMILAR,
  SOCIAL,
  TASTE,
  WEIGHTS,
} from '../../constants/recommendation';
import { CATEGORY_TIME_FIT, FEATURE_FACTS, TimeBucket, timeBucketForHour, VIBE_PHRASES, Vibe, VenueCategory, weekdayFit } from '../../constants/taste';
import { HoursStatus, nyClock, openBetween } from '../../utils/hours.util';
import { cosine, sharedTasteKeys, TasteVector } from './taste';

export interface FriendSignal {
  userId: string;
  firstName: string;
  kind: FriendSignalKind;
  ageDays: number; // 0 for plans
  affinity: number; // 0..1 taste similarity with the viewer
}

export interface CandidateSignals {
  friends: FriendSignal[];
  circlePeople: number; // distinct friends-of-friends with a positive signal
  circleWeighted: number; // loved 1, liked/saved 0.5, one per person
  popularity: number; // 0..1, normalized across the city
  popularPeople: number; // distinct people with a positive signal
  similar: { anchorName: string; score: number } | null;
  impressions7d: number;
}

export interface ViewerVenueState {
  saved: boolean;
  rating: 'loved' | 'liked' | 'meh' | null;
  planned: boolean;
}

// 'live': the night under way. 'ahead': before it starts, tonight means the
// evening ahead (NIGHT).
export type NightPhase = 'live' | 'ahead';

export interface ScoringContext {
  mode: RecommendationMode;
  phase: NightPhase;
  timeBucket: TimeBucket;
  nightOfWeek: number; // 0 = Sunday; the evening this night started on
  nearScaleM: number;
  userTaste: TasteVector;
  // The vibe chip the list is filtered by: its own fact ("Craft beer" on
  // Craft beer) tells nothing the chip doesn't, so it isn't a reason.
  vibe?: string;
}

export interface CandidateInput {
  category: VenueCategory;
  // The venue's own features from its data (not category-implied, not fans').
  features: string[];
  venueTaste: TasteVector;
  // On foot, over a bridge where a river's in the way (B-50).
  distanceM: number;
  // Across water no walk gets to: Staten Island from the rest of the city,
  // the Bronx from Brooklyn (`utils/water.util`).
  noWalk?: boolean;
  dataQuality: number;
  hours: HoursStatus;
  // Open at some point between 4pm and 4am; needed when the phase is 'ahead'.
  openThisEvening?: boolean | null;
  signals: CandidateSignals;
  viewer: ViewerVenueState;
}

export type ReasonKind =
  | 'friends_going'
  | 'friends_loved'
  | 'friends_saved'
  | 'own_planned'
  | 'own_saved'
  | 'own_loved'
  | 'similar'
  | 'circle'
  | 'taste'
  | 'crowd'
  | 'popular'
  | 'context'
  | `feature_${Vibe}`;

export interface Reason {
  kind: ReasonKind;
  text: string;
  strength: number;
  vibe?: string; // the vibe a taste or crowd reason is about, for the app's icon
}

export interface Scored {
  score: number;
  components: Record<Component, number>;
  reasons: Reason[];
  excluded: boolean;
}

// ---------------------------------------------------------------------------
// Components
// ---------------------------------------------------------------------------

const halfLifeDecay = (ageDays: number, halfLife: number) => Math.pow(0.5, Math.max(0, ageDays) / halfLife);

export function friendsComponent(signals: FriendSignal[]): number {
  let raw = 0;
  for (const s of signals) {
    const affinity = SOCIAL.AFFINITY_BASE + SOCIAL.AFFINITY_SPAN * s.affinity;
    const decay =
      s.kind === 'going'
        ? 1
        : s.kind === 'saved'
          ? halfLifeDecay(s.ageDays, SOCIAL.SAVE_HALF_LIFE_DAYS)
          : halfLifeDecay(s.ageDays, SOCIAL.RATING_HALF_LIFE_DAYS);
    raw += FRIEND_SIGNAL_WEIGHTS[s.kind] * affinity * decay;
  }
  if (raw >= 0) return 1 - Math.exp(-raw / SOCIAL.FRIENDS_SATURATION);
  return Math.max(SOCIAL.FRIENDS_FLOOR, raw);
}

export function circleComponent(people: number, weighted: number): number {
  // Below the anonymity threshold the signal is dropped entirely, so ranking
  // can't be used to probe one stranger's activity either.
  if (people < SOCIAL.CIRCLE_MIN_PEOPLE) return 0;
  return 1 - Math.exp(-weighted / SOCIAL.CIRCLE_SATURATION);
}

export const nearComponent = (distanceM: number, scaleM: number) => Math.exp(-distanceM / scaleM);

// Nearness is one term among several, so a friend's love could outweigh any
// walk. Tonight, past a walk, the whole score shrinks instead (D-040).
export const reachFactor = (distanceM: number) =>
  distanceM <= ADJUST.REACH_FREE_M ? 1 : Math.exp(-(distanceM - ADJUST.REACH_FREE_M) / ADJUST.REACH_SCALE_M);

// The night a request is about. Explore isn't tied to tonight, so it's always
// 'live' and ranked for the hour it is.
export function nightContext(at: Date, mode: RecommendationMode): { phase: NightPhase; timeBucket: TimeBucket; nightOfWeek: number } {
  const { hour, weekday } = nyClock(at);
  const jsWeekday = (weekday + 1) % 7; // nyClock counts from Monday; nights from Sunday
  const ahead = mode === 'tonight' && hour >= NIGHT.LAST_CALL_HOUR && hour < NIGHT.LIVE_FROM_HOUR;
  return {
    phase: ahead ? 'ahead' : 'live',
    timeBucket: ahead ? 'prime' : timeBucketForHour(hour),
    // Until last call, the night belongs to the evening it started on.
    nightOfWeek: hour < NIGHT.LAST_CALL_HOUR ? (jsWeekday + 6) % 7 : jsWeekday,
  };
}

export const openThisEvening = (weeklyHours: unknown, at: Date) =>
  openBetween(weeklyHours, at, NIGHT.LIVE_FROM_HOUR * 60, (24 + NIGHT.LAST_CALL_HOUR) * 60);

// Whether you could still go tonight: open at some point between now and last
// call while the night is under way, or this evening before it starts. Null
// when hours are unknown.
export function openTonight(weeklyHours: unknown, at: Date): boolean | null {
  const { hour, minute } = nyClock(at);
  if (hour >= NIGHT.LAST_CALL_HOUR && hour < NIGHT.LIVE_FROM_HOUR) return openThisEvening(weeklyHours, at);
  const lastCall = (hour < NIGHT.LAST_CALL_HOUR ? 0 : 24 * 60) + NIGHT.LAST_CALL_HOUR * 60;
  return openBetween(weeklyHours, at, minute, lastCall);
}

// How a place's hours shape its score: a multiplier, or out of the list.
// Tonight hides closed places and ones that open too late to matter. Before
// the evening it keeps anything open this evening, at no cost for opening
// later. Unknown hours cost more as the night gets later.
export function hoursFit(
  ctx: Pick<ScoringContext, 'mode' | 'phase' | 'timeBucket'>,
  hours: HoursStatus,
  openTonight?: boolean | null
): { excluded: boolean; factor: number } {
  if (hours.state === 'unknown') return { excluded: false, factor: ADJUST.HOURS_UNKNOWN[ctx.timeBucket] };
  const tonight = ctx.mode === 'tonight';
  if (tonight && ctx.phase === 'ahead') return { excluded: openTonight !== true, factor: 1 };
  switch (hours.state) {
    case 'closing_soon':
      return { excluded: false, factor: ADJUST.CLOSING_SOON };
    case 'opens_later':
      if (!tonight) return { excluded: false, factor: 1 };
      return (hours.minutesUntilChange ?? Infinity) > ADJUST.OPENS_LATER_MAX_WAIT_MIN
        ? { excluded: true, factor: 1 }
        : { excluded: false, factor: ADJUST.OPENS_LATER };
    case 'closed':
      return { excluded: tonight, factor: 1 };
    default:
      return { excluded: false, factor: 1 };
  }
}

export const contextComponent = (category: VenueCategory, bucket: TimeBucket, nightOfWeek: number) =>
  (CATEGORY_TIME_FIT[category]?.[bucket] ?? 0.5) * weekdayFit(category, nightOfWeek);

// ---------------------------------------------------------------------------
// Reasons
// ---------------------------------------------------------------------------

// "Maya", "Maya and Sam", "Maya and 2 friends".
export function namesPhrase(names: string[]): string {
  const unique = Array.from(new Set(names));
  if (unique.length === 1) return unique[0];
  if (unique.length === 2) return `${unique[0]} and ${unique[1]}`;
  return `${unique[0]} and ${unique.length - 1} friends`;
}

// Strongest friends first, so the named person is the most relevant one.
function friendNames(signals: FriendSignal[], kinds: FriendSignalKind[]): string[] {
  return signals
    .filter((s) => kinds.includes(s.kind))
    .sort((a, b) => b.affinity - a.affinity || a.ageDays - b.ageDays)
    .map((s) => s.firstName);
}

function friendReasons(signals: FriendSignal[], weight: number): Reason[] {
  const reasons: Reason[] = [];
  const going = friendNames(signals, ['going']);
  if (going.length) {
    const verb = going.length === 1 ? 'is' : 'are';
    reasons.push({ kind: 'friends_going', text: `${namesPhrase(going)} ${verb} going tonight`, strength: 2 + weight });
  }
  const loved = friendNames(signals, ['loved']);
  if (loved.length) {
    reasons.push({ kind: 'friends_loved', text: `${namesPhrase(loved)} loved it`, strength: 1.5 + weight });
  } else {
    const liked = friendNames(signals, ['liked']);
    if (liked.length) reasons.push({ kind: 'friends_loved', text: `${namesPhrase(liked)} liked it`, strength: 1.1 + weight });
  }
  const saved = friendNames(signals, ['saved']);
  if (saved.length) {
    const text =
      saved.length === 1 ? `${saved[0]} wants to go` : `${namesPhrase(saved)} want to go`;
    reasons.push({ kind: 'friends_saved', text, strength: 1.0 + weight });
  }
  return reasons;
}

// On a chip list, why a place without that tag is there: enough people into
// that vibe vouch for it (netPeople). Its own kind, because it's about the
// chip you tapped, not about you.
export const crowdReason = (vibe: string): Reason => ({
  kind: 'crowd',
  text: `Popular with people into ${VIBE_PHRASES[vibe as Vibe] ?? vibe}`,
  strength: 0.65,
  vibe,
});

// A reason that appears on most of a list ("Matches your taste for late
// nights" at 2am) stops informing. Keep it only where it's all a card has.
// Time-of-night reasons only stand in when nothing else does. The crowd line
// stays however many cards share it, within the cap too: it's why that
// place is in the chip's list at all (QA tenth pass).
export function pruneCommonReasons(items: Array<{ reasons: Reason[] }>) {
  const counts = new Map<string, number>();
  for (const it of items) for (const r of it.reasons) counts.set(r.text, (counts.get(r.text) ?? 0) + 1);
  const common = new Set(
    items.length >= REASONS.MIN_LIST
      ? Array.from(counts.entries()).filter(([, n]) => n / items.length >= REASONS.COMMON_SHARE).map(([t]) => t)
      : []
  );
  for (const it of items) {
    const specific = it.reasons.filter((r) => r.kind === 'crowd' || (!common.has(r.text) && r.kind !== 'context'));
    const fallback = it.reasons.filter((r) => common.has(r.text) || r.kind === 'context').slice(0, 1);
    const kept = specific.length ? specific : fallback;
    // The crowd line comes right after tonight's plans, yours and friends':
    // on a chip's list it's why the place is there, and most cards show
    // only their first line or two (QA eleventh pass), but a plan tonight
    // says more (UX twelfth pass).
    const crowd = kept.find((r) => r.kind === 'crowd');
    const tonight = crowd ? kept.filter((r) => r.kind === 'own_planned' || r.kind === 'friends_going') : [];
    it.reasons = (crowd ? [...tonight, crowd, ...kept.filter((r) => r !== crowd && !tonight.includes(r))] : kept).slice(0, REASONS.PER_ITEM);
  }
}

// The top pick always says why: if it has no reason, the better of the next
// two that does moves up. On a vibe chip, a place with that vibe's tag says
// why already: it's the chip you tapped.
export function promoteTopReason<T extends { reasons: Reason[]; onChip?: boolean }>(ranked: T[]): void {
  const i = ranked.findIndex((r) => r.reasons.length > 0 || !!r.onChip);
  if (i > 0 && i < 3) ranked.unshift(...ranked.splice(i, 1));
}

// How many people vouch for a place: those who loved, liked or saved it,
// net of those who rated it meh. Rating a place takes it off your list, so
// a save next to a meh came after it: still a meh, since the rating came
// from going and the save is only a want.
export function netPeople(fans: Iterable<string>, mehs: ReadonlySet<string>): number {
  let vouching = 0;
  for (const id of fans) if (!mehs.has(id)) vouching += 1;
  return vouching - mehs.size;
}

function tasteReason(keys: string[], score: number): Reason | null {
  if (!keys.length) return null;
  const phrases = keys.map((k) => VIBE_PHRASES[k as Vibe] ?? k);
  return { kind: 'taste', text: `Matches your taste for ${phrases.join(' and ')}`, strength: 0.6 + score * 0.3, vibe: keys[0] };
}

// What a taste reason names: the two strongest shared vibes, but "late
// nights" only when nothing else matched. The card shows the hours, so
// beside "dive bars" it repeats "Open till 4am" (UX eleventh pass); the next
// vibe is named instead.
export function tasteSaid(shared: string[]): string[] {
  return (shared.length > 1 ? shared.filter((k) => k !== 'late_night') : shared).slice(0, 2);
}

// Plain facts from the venue's data ("Live music"), weakest of all reasons:
// they fill cards that have nothing personal to say yet, such as a new user's,
// and drop off once friends and taste have more to say.
function featureReasons(features: string[], alreadySaid: string[]): Reason[] {
  return features
    .filter((k) => FEATURE_FACTS[k as Vibe] && !alreadySaid.includes(k))
    .slice(0, 2)
    .map((k, i) => ({ kind: `feature_${k as Vibe}` as const, text: FEATURE_FACTS[k as Vibe]!, strength: 0.25 - i * 0.01 }));
}

// Only the moments where time of night is the point: early drinks, late nights.
function contextReason(bucket: TimeBucket, value: number): Reason | null {
  if (value < 0.95) return null;
  if (bucket === 'late' || bucket === 'very_late') return { kind: 'context', text: 'Made for late nights', strength: 0.3 };
  if (bucket === 'early') return { kind: 'context', text: 'Good for an early drink', strength: 0.3 };
  return null;
}

// ---------------------------------------------------------------------------
// Score one candidate
// ---------------------------------------------------------------------------

export function scoreCandidate(ctx: ScoringContext, c: CandidateInput): Scored {
  const w = WEIGHTS[ctx.mode];

  const tasteScore = Math.max(0, cosine(ctx.userTaste, c.venueTaste));
  const components: Record<Component, number> = {
    friends: friendsComponent(c.signals.friends),
    circle: circleComponent(c.signals.circlePeople, c.signals.circleWeighted),
    taste: tasteScore,
    similar: c.signals.similar?.score ?? 0,
    popular: c.signals.popularity,
    context: contextComponent(c.category, ctx.timeBucket, ctx.nightOfWeek),
    near: nearComponent(c.distanceM, ctx.nearScaleM),
    quality: c.dataQuality,
  };

  let score = 0;
  for (const key of Object.keys(w) as Component[]) score += w[key] * components[key];

  const { excluded, factor } = hoursFit(ctx, c.hours, c.openThisEvening);
  score *= factor;

  // Tonight is a place you can get to, unless the night is already decided:
  // a friend going there, or your own plan. One no walk reaches isn't a pick
  // tonight at all (B-50).
  const decided = c.viewer.planned || c.signals.friends.some((f) => f.kind === 'going');
  if (ctx.mode === 'tonight' && !decided) score *= reachFactor(c.distanceM);
  const unreachable = ctx.mode === 'tonight' && !decided && c.noWalk === true;

  // The viewer's own history.
  if (c.viewer.saved) score += ADJUST.OWN_SAVED_BONUS;
  if (c.viewer.rating === 'loved') score += ADJUST.OWN_LOVED_BONUS;
  if (c.viewer.rating === 'meh') score *= ADJUST.OWN_MEH;
  if (ctx.mode === 'explore' && c.viewer.rating) score *= ADJUST.EXPLORE_ALREADY_BEEN;

  // Shown repeatedly without any reaction: rotate it out gently.
  score *= Math.max(ADJUST.FATIGUE_FLOOR, Math.pow(ADJUST.FATIGUE_PER_IMPRESSION, c.signals.impressions7d));

  // Reasons, strongest first. Strength mixes how persuasive the kind of reason
  // is with how much it moved this score.
  const reasons: Reason[] = [];
  if (c.viewer.planned) reasons.push({ kind: 'own_planned', text: "You're going tonight", strength: 3 });
  reasons.push(...friendReasons(c.signals.friends, w.friends * components.friends));
  if (c.viewer.saved) reasons.push({ kind: 'own_saved', text: 'On your want-to-go list', strength: 1.2 });
  if (c.viewer.rating === 'loved') reasons.push({ kind: 'own_loved', text: 'One of your favorites', strength: 0.9 });
  if (c.signals.similar && c.signals.similar.score >= SIMILAR.EXPLAIN_MIN) {
    reasons.push({
      kind: 'similar',
      text: `Fans of ${c.signals.similar.anchorName} love it too`,
      strength: 0.9 + c.signals.similar.score * 0.3,
    });
  }
  if (components.circle > 0) {
    reasons.push({
      kind: 'circle',
      text: `Popular with ${c.signals.circlePeople} friends of friends`,
      strength: 0.7 + components.circle * 0.2,
    });
  }
  const tasteKeys = tasteScore >= TASTE.EXPLAIN_MIN_SCORE ? tasteSaid(sharedTasteKeys(ctx.userTaste, c.venueTaste, 3)) : [];
  const taste = tasteReason(tasteKeys, tasteScore);
  if (taste) reasons.push(taste);
  reasons.push(...featureReasons(c.features, ctx.vibe ? [...tasteKeys, ctx.vibe] : tasteKeys));
  if (components.popular >= POPULAR.EXPLAIN_MIN_SCORE && c.signals.popularPeople >= POPULAR.EXPLAIN_MIN_PEOPLE) {
    reasons.push({ kind: 'popular', text: 'Popular on WTM', strength: 0.5 });
  }
  const context = contextReason(ctx.timeBucket, components.context);
  if (context) reasons.push(context);
  reasons.sort((a, b) => b.strength - a.strength);

  return { score, components, reasons, excluded: excluded || unreachable };
}
