// Pure scoring: no database, no clock reads. engine.ts gathers the inputs.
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
  POPULAR,
  RecommendationMode,
  SIMILAR,
  SOCIAL,
  TASTE,
  WEIGHTS,
} from '../../constants/recommendation';
import { CATEGORY_TIME_FIT, FEATURE_FACTS, TimeBucket, VIBE_PHRASES, Vibe, VenueCategory, weekdayFit } from '../../constants/taste';
import { HoursStatus } from '../../utils/hours.util';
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

export interface ScoringContext {
  mode: RecommendationMode;
  timeBucket: TimeBucket;
  nightOfWeek: number; // 0 = Sunday; the evening this night started on
  nearScaleM: number;
  userTaste: TasteVector;
}

export interface CandidateInput {
  category: VenueCategory;
  // The venue's own features from its data (not category-implied, not fans').
  features: string[];
  venueTaste: TasteVector;
  distanceM: number;
  dataQuality: number;
  hours: HoursStatus;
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
  | 'popular'
  | 'context'
  | `feature_${Vibe}`;

export interface Reason {
  kind: ReasonKind;
  text: string;
  strength: number;
  vibe?: string; // the vibe a taste reason is about, for the app's icon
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

function tasteReason(keys: string[], score: number): Reason | null {
  if (!keys.length) return null;
  const phrases = keys.map((k) => VIBE_PHRASES[k as Vibe] ?? k);
  return { kind: 'taste', text: `Matches your taste for ${phrases.join(' and ')}`, strength: 0.6 + score * 0.3, vibe: keys[0] };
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

  // Hours. Tonight hides closed places and ones that open too late to matter.
  let excluded = false;
  switch (c.hours.state) {
    case 'unknown':
      score *= ADJUST.HOURS_UNKNOWN[ctx.timeBucket];
      break;
    case 'closing_soon':
      score *= ADJUST.CLOSING_SOON;
      break;
    case 'opens_later':
      if (ctx.mode === 'tonight') {
        if ((c.hours.minutesUntilChange ?? Infinity) > ADJUST.OPENS_LATER_MAX_WAIT_MIN) excluded = true;
        score *= ADJUST.OPENS_LATER;
      }
      break;
    case 'closed':
      if (ctx.mode === 'tonight') excluded = true;
      break;
    case 'open':
      break;
  }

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
  const tasteKeys = tasteScore >= TASTE.EXPLAIN_MIN_SCORE ? sharedTasteKeys(ctx.userTaste, c.venueTaste) : [];
  const taste = tasteReason(tasteKeys, tasteScore);
  if (taste) reasons.push(taste);
  reasons.push(...featureReasons(c.features, tasteKeys));
  if (components.popular >= POPULAR.EXPLAIN_MIN_SCORE && c.signals.popularPeople >= POPULAR.EXPLAIN_MIN_PEOPLE) {
    reasons.push({ kind: 'popular', text: 'Popular on WTM', strength: 0.5 });
  }
  const context = contextReason(ctx.timeBucket, components.context);
  if (context) reasons.push(context);
  reasons.sort((a, b) => b.strength - a.strength);

  return { score, components, reasons, excluded };
}
