// Taste vectors: sparse maps from vibe key to weight.
//
// A person's vector starts from the vibes they picked at onboarding and moves
// with every place they love, like, save, shrug at or dismiss. A venue's vector
// is its own features plus, once enough people have engaged with it, the vibes
// of the people who like it. That second part lets "dive" or "dancing" attach
// to places the source data never labeled.

import { VENUE_CATEGORIES } from '../../constants/taste';
import { TASTE } from '../../constants/recommendation';

export type TasteVector = Record<string, number>;

export interface WeightedVenue {
  category: string;
  features: string[];
  weight: number; // from TASTE.INTERACTION_WEIGHTS
}

// Category-implied features plus the venue's own, deduplicated.
export function venueFeatureKeys(category: string, features: string[]): string[] {
  const implied = VENUE_CATEGORIES.find((c) => c.key === category)?.implies ?? [];
  return Array.from(new Set<string>([...implied, ...features]));
}

export function userTasteVector(vibes: string[], history: WeightedVenue[]): TasteVector {
  const vec: TasteVector = {};
  for (const v of vibes) vec[v] = (vec[v] ?? 0) + TASTE.ONBOARDING_VIBE_WEIGHT;
  for (const item of history) {
    for (const key of venueFeatureKeys(item.category, item.features)) {
      vec[key] = (vec[key] ?? 0) + item.weight * TASTE.HISTORY_FEATURE_WEIGHT;
    }
  }
  return vec;
}

// fanVibes: summed (weighted) vibes of people who engaged with the venue;
// fanCount: how many people that was. Shrinks toward the source data when few.
export function venueTasteVector(
  category: string,
  features: string[],
  fanVibes: TasteVector,
  fanCount: number
): TasteVector {
  const vec: TasteVector = {};
  for (const key of venueFeatureKeys(category, features)) vec[key] = 1;
  if (fanCount > 0) {
    const shrink = fanCount / (fanCount + TASTE.FAN_SHRINKAGE);
    const max = Math.max(...Object.values(fanVibes), 1e-9);
    for (const [key, w] of Object.entries(fanVibes)) {
      if (w <= 0) continue;
      vec[key] = (vec[key] ?? 0) + TASTE.FAN_VIBE_WEIGHT * shrink * (w / max);
    }
  }
  return vec;
}

export function cosine(a: TasteVector, b: TasteVector): number {
  let dot = 0;
  let na = 0;
  let nb = 0;
  for (const [k, v] of Object.entries(a)) {
    na += v * v;
    if (b[k] !== undefined) dot += v * b[k];
  }
  for (const v of Object.values(b)) nb += v * v;
  if (na === 0 || nb === 0) return 0;
  return dot / Math.sqrt(na * nb);
}

// The keys that most explain a match, strongest first. Used for "Matches your
// taste: cocktails, late nights".
export function sharedTasteKeys(user: TasteVector, venue: TasteVector, limit = 2): string[] {
  return Object.keys(user)
    .filter((k) => user[k] >= TASTE.EXPLAIN_MIN_USER_WEIGHT && (venue[k] ?? 0) >= TASTE.EXPLAIN_MIN_VENUE_WEIGHT)
    .sort((x, y) => user[y] * venue[y] - user[x] * venue[x])
    .slice(0, limit);
}

// How much a friend's taste lines up with yours, 0..1. Unknown (either side
// has no taste data yet) is a neutral 0.5 rather than 0, so a new friend's
// love still counts.
export function tasteAffinity(a: TasteVector, b: TasteVector): number {
  if (Object.keys(a).length === 0 || Object.keys(b).length === 0) return 0.5;
  return Math.max(0, cosine(a, b));
}
