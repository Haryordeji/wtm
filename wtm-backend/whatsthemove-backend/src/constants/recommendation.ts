// Recommendation tunables. Every number here is a starting assumption, not a
// measured optimum: docs/ARCHITECTURE.md explains each signal, and the events
// table exists so these can be tuned against real behavior later.

import { TimeBucket } from './taste';

export type RecommendationMode = 'tonight' | 'explore';
export const RECOMMENDATION_MODES: readonly RecommendationMode[] = ['tonight', 'explore'];

// Component weights per surface. Each component is 0..1 (friends can dip
// slightly negative), and the weights sum to 1, so a score reads as "share of
// a perfect match" before multipliers.
//   tonight: "where should I go right now": convenience and time matter.
//   explore: "what's good around here": discovery, less about the next hour.
export const WEIGHTS: Record<RecommendationMode, Record<Component, number>> = {
  tonight: {
    friends: 0.26,
    circle: 0.06,
    taste: 0.16,
    similar: 0.1,
    popular: 0.06,
    context: 0.1,
    near: 0.22,
    quality: 0.04,
  },
  explore: {
    friends: 0.3,
    circle: 0.1,
    taste: 0.22,
    similar: 0.12,
    popular: 0.1,
    context: 0.04,
    near: 0.08,
    quality: 0.04,
  },
};

export type Component =
  | 'friends'
  | 'circle'
  | 'taste'
  | 'similar'
  | 'popular'
  | 'context'
  | 'near'
  | 'quality';

// Candidate search. Tonight widens the radius when the first pass is thin.
export const SEARCH = {
  TONIGHT_RADIUS_M: 3000,
  TONIGHT_WIDE_RADIUS_M: 6000,
  EXPLORE_RADIUS_M: 2500,
  MIN_CANDIDATES: 60,
  // Browsing an area: about a 20 minute walk from its center, so the list is
  // that neighborhood and its edges. A small area (Dumbo has 9 places) widens
  // to the tonight radius, still in its borough.
  AREA_RADIUS_M: 1500,
  AREA_MIN_CANDIDATES: 25,
  // Distance at which "near" falls to ~37%: about a 20 min walk tonight.
  NEAR_SCALE_M: { tonight: 1200, explore: 2500 } as Record<RecommendationMode, number>,
  DEFAULT_LIMIT: 20,
  MAX_LIMIT: 50,
};

// What each kind of friend activity is worth, before taste affinity and age.
export const FRIEND_SIGNAL_WEIGHTS = {
  going: 1.0,
  loved: 0.8,
  liked: 0.45,
  saved: 0.35,
  meh: -0.3,
} as const;
export type FriendSignalKind = keyof typeof FRIEND_SIGNAL_WEIGHTS;

export const SOCIAL = {
  // Saturation: one love from an average-affinity friend ~0.55, three ~0.9.
  FRIENDS_SATURATION: 1.0,
  FRIENDS_FLOOR: -0.5,
  // Friend affinity = 0.6 + 0.8 * taste similarity, so 0.6..1.4.
  AFFINITY_BASE: 0.6,
  AFFINITY_SPAN: 0.8,
  // Older opinions count less. Ratings age slowly; saves are intent and fade.
  RATING_HALF_LIFE_DAYS: 540,
  SAVE_HALF_LIFE_DAYS: 240,
  // Friends of friends are only ever shown as a count, and only from this many
  // distinct people up, so no one person's activity can be inferred.
  CIRCLE_MIN_PEOPLE: 3,
  CIRCLE_SATURATION: 4,
};

export const TASTE = {
  ONBOARDING_VIBE_WEIGHT: 1.0,
  HISTORY_FEATURE_WEIGHT: 0.5,
  INTERACTION_WEIGHTS: { loved: 1.0, liked: 0.6, saved: 0.5, meh: -0.4, dismissed: -0.3 },
  // How much fans' vibes add to a venue's own features, and how fast that
  // trusts the crowd (n / (n + FAN_SHRINKAGE)).
  FAN_VIBE_WEIGHT: 0.6,
  FAN_SHRINKAGE: 5,
  EXPLAIN_MIN_USER_WEIGHT: 0.4,
  EXPLAIN_MIN_VENUE_WEIGHT: 0.5,
  EXPLAIN_MIN_SCORE: 0.35,
};

// "People who love X love this too": item-to-item co-engagement.
export const SIMILAR = {
  // Shrink small overlaps: n / (n + SHRINKAGE).
  SHRINKAGE: 3,
  MIN_SHARED_PEOPLE: 2,
  EXPLAIN_MIN: 0.3,
  MAX_ANCHORS: 30,
};

export const POPULAR = {
  EXPLAIN_MIN_SCORE: 0.6,
  EXPLAIN_MIN_PEOPLE: 3,
};

// What "tonight" means by the New York clock. From 4pm until 4am it's the night
// under way: open now beats opening later (ADJUST.OPENS_LATER). From 4am, when
// NYC bars stop serving, until 4pm it's the evening ahead: a place counts if
// it's open at any time from 4pm to 4am, opening later costs nothing because
// almost everything does, and the list is ranked for prime time.
export const NIGHT = {
  LIVE_FROM_HOUR: 16,
  LAST_CALL_HOUR: 4,
  // Until this hour, the evening-ahead notice says bars are closed.
  CLOSED_NOTICE_UNTIL_HOUR: 6,
};

// Multipliers applied after the weighted sum.
export const ADJUST = {
  // Unknown hours is a small risk in the evening, when nearly every bar is
  // open, and a big one after 2am, when most have closed. About half the venue
  // data has no hours, so this decides a lot of late-night ranking.
  HOURS_UNKNOWN: { day: 0.9, early: 0.9, prime: 0.9, late: 0.8, very_late: 0.6 } as Record<TimeBucket, number>,
  CLOSING_SOON: 0.75,
  OPENS_LATER: 0.6, // tonight only; within the next 18 hours
  OPENS_LATER_MAX_WAIT_MIN: 180, // tonight hides places opening later than this
  OWN_SAVED_BONUS: 0.08,
  OWN_LOVED_BONUS: 0.05,
  OWN_MEH: 0.4,
  EXPLORE_ALREADY_BEEN: 0.7,
  // Shown in the last 7 days without any action: gently rotate it out.
  FATIGUE_PER_IMPRESSION: 0.96,
  FATIGUE_FLOOR: 0.8,
  // Tonight, past a 20-minute walk (walkMinutes: 1,230 m in a straight line)
  // a place loses ground: half its score by a 50-minute walk (D-040).
  REACH_FREE_M: 1230,
  REACH_SCALE_M: 2670,
};

// Vibe chips. A chip is a promise ("Wine bars"), so a place needs real
// evidence: its own category or features (1.0), or the vibes of enough of the
// people who go there. Fans' vibes are what they like in general, not what they
// said about this place, so it takes about five of them (0.6 * 5/10 = 0.3).
// The strength of the evidence scales the score. Chip searches look further
// out, since matching places are sparse.
export const VIBE_FILTER = {
  MIN_EVIDENCE: 0.3,
  BASE: 0.7,
  // The app only offers a chip with at least this many matching places open
  // tonight within this distance (~30 min walk), so a chip is never a dead end.
  CHIP_MIN_PLACES: 3,
  CHIP_RADIUS_M: 2500,
  // On a chip list, "Popular with people into wine" needs at least this many
  // people into wine who loved, liked or saved the place, net of those into
  // wine who rated it meh: the floor every crowd claim has (D-027,
  // POPULAR.EXPLAIN_MIN_PEOPLE). It goes on a place in the list on its
  // crowd's word, and on a tagged one left with nothing else to say.
  CROWD_REASON_MIN_PEOPLE: 3,
};

// Diversity re-rank (maximal marginal relevance): 1 = pure score order.
// Plain "bar" counts as a kind like any other. It used to be exempt, when it
// was two thirds of the data; with Foursquare's categories (D-027) the
// exemption pushed every labeled place below unlabeled bars.
export const DIVERSITY = {
  LAMBDA: 0.85,
  SAME_CATEGORY: 0.5,
  SAME_NEIGHBORHOOD: 0.2,
  VERY_CLOSE_M: 150,
  VERY_CLOSE: 0.15,
};

// A reason on most of a list says nothing about any one place: drop it from
// cards that have something better to say.
export const REASONS = {
  COMMON_SHARE: 0.4,
  MIN_LIST: 5,
  PER_ITEM: 3,
};

export const EVENTS = {
  TYPES: ['impression', 'open', 'save', 'unsave', 'rate', 'dismiss', 'plan', 'join', 'share', 'directions'] as const,
  // "reminder": a check-in rated after its reminder was tapped (B-51).
  SURFACES: ['tonight', 'map', 'explore', 'friends', 'venue', 'search', 'profile', 'onboarding', 'lists', 'group', 'reminder'] as const,
  MAX_BATCH: 100,
  RETENTION_DAYS: 90,
};

// What the app showed lately, sent with each Tonight request so picks someone
// keeps skipping rotate out (D-035). Ranking only: never stored or logged.
export const SEEN = {
  MAX_PLACES: 100,
  MAX_COUNT: 50,
};
