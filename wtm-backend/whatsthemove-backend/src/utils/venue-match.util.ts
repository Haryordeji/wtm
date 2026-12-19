// Finding the record that replaced a venue which vanished from the source data.
//
// OpenStreetMap ids change when a mapper redraws a place (a point becomes a
// building outline, two duplicates are merged), but the bar is the same bar,
// so people's saves, ratings and plans should follow it. The test is strict
// on purpose (same name, within 50 m), because moving someone's history to
// the wrong place is worse than leaving it on an inactive one.

import { distanceMeters } from './geo.util';

export const RELINK_MAX_METERS = 50;

export interface VenuePoint {
  id: string;
  name: string;
  latitude: number;
  longitude: number;
}

// Same name regardless of case, accents, apostrophes, punctuation and
// spacing: "Sophie's" matches "SOPHIES", "Café Lola" matches "Cafe Lola".
export const normalizeVenueName = (name: string): string =>
  name
    .toLowerCase()
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/['’`]/g, '')
    .replace(/[^a-z0-9]+/g, ' ')
    .trim();

// vanished venue id -> id of the nearest same-named venue in `fresh` within
// maxMeters. Vanished venues with no such neighbor are left out.
export function matchVanishedVenues(vanished: VenuePoint[], fresh: VenuePoint[], maxMeters = RELINK_MAX_METERS): Map<string, string> {
  const byName = new Map<string, VenuePoint[]>();
  for (const f of fresh) {
    const key = normalizeVenueName(f.name);
    if (key) byName.set(key, [...(byName.get(key) ?? []), f]);
  }
  const out = new Map<string, string>();
  for (const v of vanished) {
    let best: { id: string; meters: number } | null = null;
    for (const f of byName.get(normalizeVenueName(v.name)) ?? []) {
      if (f.id === v.id) continue;
      const meters = distanceMeters({ lat: v.latitude, lng: v.longitude }, { lat: f.latitude, lng: f.longitude });
      if (meters <= maxMeters && (!best || meters < best.meters)) best = { id: f.id, meters };
    }
    if (best) out.set(v.id, best.id);
  }
  return out;
}
