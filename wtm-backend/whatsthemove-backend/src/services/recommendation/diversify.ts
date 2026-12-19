// Diversity re-rank (maximal marginal relevance).
//
// Pure score order tends to stack five cocktail bars on one block. MMR picks
// each next item by score minus its similarity to what's already picked, so
// the list covers a few kinds of night without burying the best match.

import { DIVERSITY } from '../../constants/recommendation';
import { distanceMeters } from '../../utils/geo.util';

export interface Diversifiable {
  score: number;
  category: string;
  neighborhood: string | null;
  lat: number;
  lng: number;
}

export function similarity(a: Diversifiable, b: Diversifiable): number {
  let sim = 0;
  if (a.category === b.category && a.category !== DIVERSITY.GENERIC_CATEGORY) sim += DIVERSITY.SAME_CATEGORY;
  if (a.neighborhood && a.neighborhood === b.neighborhood) sim += DIVERSITY.SAME_NEIGHBORHOOD;
  if (distanceMeters({ lat: a.lat, lng: a.lng }, { lat: b.lat, lng: b.lng }) < DIVERSITY.VERY_CLOSE_M) {
    sim += DIVERSITY.VERY_CLOSE;
  }
  return sim;
}

export function diversify<T extends Diversifiable>(items: T[], limit: number, lambda = DIVERSITY.LAMBDA): T[] {
  const pool = [...items].sort((a, b) => b.score - a.score);
  const picked: T[] = [];
  // Only the top of the pool can realistically be picked; bound the work.
  const window = pool.slice(0, Math.max(limit * 4, 40));
  while (picked.length < limit && window.length > 0) {
    let bestIdx = 0;
    let bestValue = -Infinity;
    for (let i = 0; i < window.length; i++) {
      const maxSim = picked.length ? Math.max(...picked.map((p) => similarity(window[i], p))) : 0;
      const value = lambda * window[i].score - (1 - lambda) * maxSim;
      if (value > bestValue) {
        bestValue = value;
        bestIdx = i;
      }
    }
    picked.push(window.splice(bestIdx, 1)[0]);
  }
  return picked;
}
