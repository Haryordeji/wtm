// Distance and convenience helpers. One copy of Haversine for the whole server.

export interface LatLng {
  lat: number;
  lng: number;
}

const EARTH_RADIUS_M = 6_371_000;
const toRad = (deg: number) => (deg * Math.PI) / 180;

export function distanceMeters(a: LatLng, b: LatLng): number {
  const dLat = toRad(b.lat - a.lat);
  const dLng = toRad(b.lng - a.lng);
  const h =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(a.lat)) * Math.cos(toRad(b.lat)) * Math.sin(dLng / 2) ** 2;
  return 2 * EARTH_RADIUS_M * Math.asin(Math.min(1, Math.sqrt(h)));
}

// Bounding box around a point, for an indexed prefilter before exact distance.
export function boundingBox(center: LatLng, radiusM: number) {
  const dLat = (radiusM / EARTH_RADIUS_M) * (180 / Math.PI);
  const dLng = dLat / Math.cos(toRad(center.lat));
  return {
    minLat: center.lat - dLat,
    maxLat: center.lat + dLat,
    minLng: center.lng - dLng,
    maxLng: center.lng + dLng,
  };
}

// Straight-line distance understates walking on a street grid; 1.3 is a common
// Manhattan detour factor (assumption). 80 m/min is an ordinary walking pace.
export const DETOUR_FACTOR = 1.3;
const WALK_M_PER_MIN = 80;

export const walkMinutes = (meters: number): number =>
  Math.max(1, Math.round((meters * DETOUR_FACTOR) / WALK_M_PER_MIN));

export const isValidLatLng = (lat: unknown, lng: unknown): boolean =>
  typeof lat === 'number' &&
  typeof lng === 'number' &&
  Number.isFinite(lat) &&
  Number.isFinite(lng) &&
  Math.abs(lat) <= 90 &&
  Math.abs(lng) <= 180;

// Rough NYC service area (the five boroughs plus a margin). Used to tell a
// traveling user that WTM only covers New York for now.
const NYC_BOUNDS = { minLat: 40.45, maxLat: 40.95, minLng: -74.3, maxLng: -73.65 };
export const isInServiceArea = (p: LatLng): boolean =>
  p.lat >= NYC_BOUNDS.minLat &&
  p.lat <= NYC_BOUNDS.maxLat &&
  p.lng >= NYC_BOUNDS.minLng &&
  p.lng <= NYC_BOUNDS.maxLng;
