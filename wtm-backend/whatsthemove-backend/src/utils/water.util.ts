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
// (`prisma/build-venue-data.ts`), and a point takes the borough of the venues
// around it. A side of the water is a borough, except that Brooklyn and Queens
// share Long Island: a walk between them is a straight line, and each can use
// the other's bridges. A walk between two sides goes over the best walkable
// crossing between them.
//
// Distances here are in the app's straight-line terms, the ones
// `walkMinutes` turns into time on the streets: a walk over a bridge is the
// straight line to it, the bridge at its length divided by the streets'
// detour, and the straight line from it. That's about the real walk divided
// by 1.3, as within a borough, not the length of a path.

import { DETOUR_FACTOR, distanceMeters, LatLng, walkMinutes } from './geo.util';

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
  { name: 'High Bridge', between: ['Manhattan', 'Bronx'], path: [at(40.8423, -73.9316), at(40.8423, -73.9267)] },
  { name: 'Washington Bridge', between: ['Manhattan', 'Bronx'], path: [at(40.8479, -73.9304), at(40.8443, -73.923)] },
  { name: 'University Heights Bridge', between: ['Manhattan', 'Bronx'], path: [at(40.8629, -73.9159), at(40.8629, -73.9141)] },
  // Inwood to Marble Hill, which is on the mainland (and has a Bronx postcode).
  { name: 'Broadway Bridge', between: ['Manhattan', 'Bronx'], path: [at(40.873, -73.9119), at(40.8743, -73.9103)] },
];

// Venues within this of a point say which side of the water it's on: the
// venue build places a venue with no address the same way. Where none is that
// close, the nearest within `SIDE_FALLBACK_M` does: bars are inland of the
// East River's banks, and with no side there a walk across stayed a straight
// line (the architecture review: from Grand Street by the FDR, 188 places
// across the river showed 10 to 38 minutes short).
export const SIDE_RADIUS_M = 800;
export const SIDE_FALLBACK_M = 3000;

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

// The borough a point is in: the one most of the five venues nearest it,
// within `SIDE_RADIUS_M`, are in, the nearest breaking a tie; else the
// nearest venue's within `SIDE_FALLBACK_M`. Null where no venue is that
// close, and walks from there stay straight lines.
export function boroughAt(point: LatLng, venues: Array<{ latitude: number; longitude: number; borough: string | null }>): string | null {
  const known = venues
    .flatMap((v) => (v.borough ? [{ borough: v.borough, m: distanceMeters(point, { lat: v.latitude, lng: v.longitude }) }] : []))
    .filter((x) => x.m <= SIDE_FALLBACK_M)
    .sort((a, b) => a.m - b.m);
  if (!known.length) return null;
  const near = known.filter((x) => x.m <= SIDE_RADIUS_M).slice(0, 5);
  if (!near.length) return known[0].borough;
  const votes = new Map<string, number>();
  for (const n of near) votes.set(n.borough, (votes.get(n.borough) ?? 0) + 1);
  const most = Math.max(...votes.values());
  return near.find((n) => votes.get(n.borough) === most)!.borough;
}

// How far a place is, as the app shows it: the distance along the way and the
// walk, or as the crow flies and no walk where none gets there. A walk is
// always the distance's (`walkMinutes`), so the two never disagree.
export function howFar(from: LatLng, fromBorough: string | null | undefined, to: LatLng, toBorough: string | null | undefined): { meters: number; walkMinutes: number | null } {
  const foot = onFootMeters(from, fromBorough, to, toBorough);
  return Number.isFinite(foot) ? { meters: foot, walkMinutes: walkMinutes(foot) } : { meters: distanceMeters(from, to), walkMinutes: null };
}
