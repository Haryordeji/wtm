// Walks across New York's rivers (B-50, D-044).
//
// Walk times are a straight line times 1.3 (`geo.util`), which holds on land
// but not across water. From Dumbo the Lower East Side is 1.9 km away, a
// 30-minute walk by that estimate, but on foot it's over the Manhattan Bridge,
// about 48 minutes; from Greenpoint, Lucky in Alphabet City said 38 minutes
// and is about 77 by the Williamsburg Bridge; and nothing in the rest of the
// city reaches Staten Island on foot. Measured on the demo world before this
// (near you in 59 neighborhoods): at Saturday 1am, 7 of Dumbo's 10 picks were
// across the river, each shown 15 to 21 minutes short, and by the St. George
// ferry two Bay Ridge bars across the Narrows said 74 and 94 minutes.
//
// Every venue has a borough, from its postcode or city
// (`prisma/build-venue-data.ts`), and a point takes the borough whose land
// it's on (`boroughAt`). A side of the water is a borough, except that
// Brooklyn and Queens share Long Island: a walk between them is a straight
// line, and each can use the other's bridges. A walk between two sides goes
// over the best walkable crossing between them.
//
// Distances here are in the app's straight-line terms, the ones
// `walkMinutes` turns into time on the streets: a walk over a bridge is the
// straight line to it, the bridge at its length divided by the streets'
// detour, and the straight line from it. That's about the real walk divided
// by 1.3, as within a borough, not the length of a path.

import { DETOUR_FACTOR, distanceMeters, LatLng, walkMinutes } from './geo.util';
import { BOROUGH_OUTLINES } from '../constants/borough-outlines';

interface Crossing {
  name: string;
  // `path` runs from the first side to the second.
  between: [Side, Side];
  path: LatLng[];
}

type Side = 'Manhattan' | 'Long Island' | 'Bronx' | 'Staten Island';
const sideOf = (borough: string): Side | null =>
  borough === 'Brooklyn' || borough === 'Queens' ? 'Long Island' : borough === 'Manhattan' || borough === 'Bronx' || borough === 'Staten Island' ? borough : null;

const at = (lat: number, lng: number): LatLng => ({ lat, lng });

// The ends of each bridge as OpenStreetMap maps it (its extent in Nominatim,
// 2026-12-20), so a long approach ramp can add a few minutes; across Randalls
// and Wards Islands, the bridge onto them, a straight walk over them, and the
// bridge off. Newtown Creek, between Brooklyn and Queens, has bridges a few
// blocks apart, so a straight line serves there. The Verrazzano has no
// walkway, so nothing reaches Staten Island on foot: no crossing, no walk.
// Walks happen at night: the Wards Island footbridge and the Randall's
// Island Connector are open around the clock; no hours are posted for the
// RFK's walkways (assumed open).
export const CROSSINGS: Crossing[] = [
  // To Brooklyn.
  { name: 'Brooklyn Bridge', between: ['Manhattan', 'Long Island'], path: [at(40.7114, -74.0037), at(40.7018, -73.9912)] },
  { name: 'Manhattan Bridge', between: ['Manhattan', 'Long Island'], path: [at(40.7148, -73.995), at(40.6978, -73.9852)] },
  { name: 'Williamsburg Bridge', between: ['Manhattan', 'Long Island'], path: [at(40.7176, -73.9855), at(40.7102, -73.9615)] },
  // To Queens.
  { name: 'Queensboro Bridge', between: ['Manhattan', 'Long Island'], path: [at(40.76, -73.9619), at(40.7513, -73.942)] },
  // The footbridge at 103rd Street, Wards Island, then the RFK over Hell Gate to Astoria.
  { name: 'Wards Island Bridge and the RFK', between: ['Manhattan', 'Long Island'], path: [at(40.7868, -73.9394), at(40.7854, -73.9356), at(40.788, -73.9295), at(40.776, -73.9241)] },
  // The RFK's Manhattan leg from 125th Street, Randalls Island, then on to Astoria.
  { name: 'RFK Bridge', between: ['Manhattan', 'Long Island'], path: [at(40.8009, -73.9292), at(40.799, -73.925), at(40.788, -73.9295), at(40.776, -73.9241)] },
  // The RFK from Astoria onto Randalls Island, then the connector over the Bronx Kill.
  { name: "RFK Bridge and the Randall's Island Connector", between: ['Long Island', 'Bronx'], path: [at(40.776, -73.9241), at(40.788, -73.9295), at(40.7975, -73.9167), at(40.7999, -73.9132)] },
  // Over the Harlem River, south to north.
  { name: 'Willis Avenue Bridge', between: ['Manhattan', 'Bronx'], path: [at(40.8011, -73.9312), at(40.8061, -73.9251)] },
  { name: 'Third Avenue Bridge', between: ['Manhattan', 'Bronx'], path: [at(40.8067, -73.9343), at(40.8093, -73.9295)] },
  { name: 'Madison Avenue Bridge', between: ['Manhattan', 'Bronx'], path: [at(40.8133, -73.9359), at(40.8133, -73.9321)] },
  { name: '145th Street Bridge', between: ['Manhattan', 'Bronx'], path: [at(40.8197, -73.9355), at(40.8197, -73.9317)] },
  { name: 'Macombs Dam Bridge', between: ['Manhattan', 'Bronx'], path: [at(40.829, -73.9395), at(40.829, -73.929)] },
  // Not the High Bridge, a park path that closes at night (7am to 10pm in
  // NYC Parks' listing, 8pm before a 2022 pilot), when most of these walks are.
  { name: 'Washington Bridge', between: ['Manhattan', 'Bronx'], path: [at(40.8479, -73.9304), at(40.8443, -73.923)] },
  { name: 'University Heights Bridge', between: ['Manhattan', 'Bronx'], path: [at(40.8629, -73.9159), at(40.8629, -73.9141)] },
  // Inwood to Marble Hill, which is on the mainland (and has a Bronx postcode).
  { name: 'Broadway Bridge', between: ['Manhattan', 'Bronx'], path: [at(40.873, -73.9119), at(40.8743, -73.9103)] },
];

const length = (path: LatLng[]) => path.slice(1).reduce((sum, p, i) => sum + distanceMeters(path[i], p), 0);

// How far a walk from one point to another is (in the terms above): the
// straight line on one side of the water, or the way over the best walkable
// crossing between two sides, never less than the straight line. A crossing
// is already the way a walk goes, so it counts at its length without the
// streets' detour. Infinity where there's no walk. A point with no known
// borough keeps the straight line.
export function onFootMeters(from: LatLng, fromBorough: string | null | undefined, to: LatLng, toBorough: string | null | undefined): number {
  const straight = distanceMeters(from, to);
  const a = fromBorough ? sideOf(fromBorough) : null;
  const b = toBorough ? sideOf(toBorough) : null;
  if (!a || !b || a === b) return straight;
  let best = Infinity;
  for (const c of CROSSINGS) {
    const path = c.between[0] === a && c.between[1] === b ? c.path : c.between[1] === a && c.between[0] === b ? [...c.path].reverse() : null;
    if (!path) continue;
    best = Math.min(best, distanceMeters(from, path[0]) + length(path) / DETOUR_FACTOR + distanceMeters(path[path.length - 1], to));
  }
  return Math.max(straight, best);
}

// Whether a point is inside a ring of [lng, lat] points (ray casting).
function inRing(point: LatLng, ring: number[][]): boolean {
  let inside = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const [xi, yi] = ring[i];
    const [xj, yj] = ring[j];
    if (yi > point.lat !== yj > point.lat && point.lng < ((xj - xi) * (point.lat - yi)) / (yj - yi) + xi) inside = !inside;
  }
  return inside;
}

// How far a point is from a ring's edge, in meters (flat at city scale).
function metersToRing(point: LatLng, ring: number[][]): number {
  const kx = 111320 * Math.cos((point.lat * Math.PI) / 180);
  const ky = 110540;
  let best = Infinity;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const ax = (ring[j][0] - point.lng) * kx;
    const ay = (ring[j][1] - point.lat) * ky;
    const dx = (ring[i][0] - point.lng) * kx - ax;
    const dy = (ring[i][1] - point.lat) * ky - ay;
    const t = dx === 0 && dy === 0 ? 0 : Math.max(0, Math.min(1, -(ax * dx + ay * dy) / (dx * dx + dy * dy)));
    best = Math.min(best, Math.hypot(ax + t * dx, ay + t * dy));
  }
  return best;
}

// A point off the shore by up to this much is on the nearest land: a pier
// under 1,000 m², a bank where the outline is simplified (by up to 20 m), or
// the app's rounding to 3 decimals, which moves a point up to about 70 m.
const SHORE_REACH_M = 150;

const LAND = Object.entries(BOROUGH_OUTLINES).flatMap(([borough, polygons]) =>
  polygons.map(([outer, ...holes]) => ({
    borough,
    outer,
    holes,
    // [west, south, east, north]
    box: outer.reduce((b, [lng, lat]) => [Math.min(b[0], lng), Math.min(b[1], lat), Math.max(b[2], lng), Math.max(b[3], lat)], [Infinity, Infinity, -Infinity, -Infinity]),
  }))
);

// The borough whose land a point is on (`constants/borough-outlines`), or the
// one with land nearest it within 150 m. Null elsewhere: outside the city
// (New Jersey, Westchester) and out on the water, where walks stay straight
// lines. Land, not legal lines: Manhattan's run along the Brooklyn, Queens and
// Bronx shores, so from Dumbo's waterfront the Lower East Side read as a
// 12-minute walk (the QA review of 107a66d). Before that, venues around a
// point said which side it was on, but most of Staten Island has none within
// 800 m (the QA and architecture reviews of d85bd32).
export function boroughAt(point: LatLng): string | null {
  const inBox = (box: number[], pad: number) => point.lng >= box[0] - pad && point.lat >= box[1] - pad && point.lng <= box[2] + pad && point.lat <= box[3] + pad;
  for (const land of LAND) {
    if (inBox(land.box, 0) && inRing(point, land.outer) && !land.holes.some((hole) => inRing(point, hole))) return land.borough;
  }
  // 150 m is under 0.002 degrees of latitude or longitude here.
  let nearest: string | null = null;
  let best = SHORE_REACH_M;
  for (const land of LAND) {
    if (!inBox(land.box, 0.002)) continue;
    for (const ring of [land.outer, ...land.holes]) {
      const d = metersToRing(point, ring);
      if (d <= best) [best, nearest] = [d, land.borough];
    }
  }
  return nearest;
}

// How far a place is, as the app shows it: the distance along the way and the
// walk, or as the crow flies and no walk where none gets there. A walk is
// always the shown distance's (`walkMinutes` of the meters rounded as the
// response rounds them), so the two never disagree.
export function howFar(from: LatLng, fromBorough: string | null | undefined, to: LatLng, toBorough: string | null | undefined): { meters: number; walkMinutes: number | null } {
  const foot = onFootMeters(from, fromBorough, to, toBorough);
  return Number.isFinite(foot) ? { meters: foot, walkMinutes: walkMinutes(Math.round(foot)) } : { meters: distanceMeters(from, to), walkMinutes: null };
}
