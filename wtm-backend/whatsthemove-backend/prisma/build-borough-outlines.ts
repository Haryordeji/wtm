// Builds src/constants/borough-outlines.ts, each borough's land for which side
// of the water a point is on (D-044), from NYC Department of City Planning's
// Borough Boundaries with water areas excluded.
//
// Usage (dev tool, not part of the server):
//   curl -o boroughs.geojson https://data.cityofnewyork.us/resource/gthc-hcne.geojson
//   npx ts-node --transpile-only prisma/build-borough-outlines.ts boroughs.geojson <version>
// where <version> is the dataset's (its page says "Current version").
//
// The source has about 81,000 points. Each ring is simplified with
// Douglas-Peucker to within 20 m, well inside the water between two sides
// (the Harlem River is about 100 m at its narrowest) except at the Bronx Kill,
// where Randalls Island comes within 18 m of the Bronx and the two can touch
// on the water. Pieces under 1,000 m² after that are left out (a point there
// takes the nearest land, `boroughAt`). Some pieces are filed with the borough
// you'd walk from instead of their legal one: Manhattan's line runs along the
// other boroughs' low-water marks, so piers built past it on the Brooklyn,
// Queens and Bronx shores are Manhattan's in the source. Those that pass the
// floor are all Brooklyn's (Brooklyn Bridge Park's, Williamsburg's); the rest
// are left out, and a point on them takes the nearest land.

import fs from 'fs';
import path from 'path';

type Ring = number[][]; // [lng, lat] points, not closed
type Polygon = Ring[]; // outer ring, then holes

const TOLERANCE_M = 20;
const MIN_AREA_M2 = 1000;
// A piece of Manhattan's off the island this close to another borough's land
// is built out from that shore. Randalls Island, 18 m from the Bronx across
// the Bronx Kill, stays Manhattan's.
const TOUCH_M = 10;
const ORDER = ['Manhattan', 'Bronx', 'Brooklyn', 'Queens', 'Staten Island'];

// Pieces filed with another borough, found by a point on them.
const MOVES = [
  { name: 'Roosevelt Island', from: 'Manhattan', to: 'Queens', at: [-73.95, 40.762], why: 'legally Manhattan, but its one walkway is the bridge to Astoria' },
  { name: 'Marble Hill', from: 'Manhattan', to: 'Bronx', at: [-73.91, 40.876], why: 'legally Manhattan, but on the mainland' },
];

// Local meters around a latitude, plenty for rings a few kilometers across.
function project(ring: Ring): [number, number][] {
  const lat0 = ring.reduce((s, p) => s + p[1], 0) / ring.length;
  const c = Math.cos((lat0 * Math.PI) / 180);
  return ring.map((p) => [p[0] * c * 111320, p[1] * 110540]);
}

function segmentDistance(p: [number, number], a: [number, number], b: [number, number]): number {
  const dx = b[0] - a[0];
  const dy = b[1] - a[1];
  const t = dx === 0 && dy === 0 ? 0 : Math.max(0, Math.min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / (dx * dx + dy * dy)));
  return Math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dy);
}

// Douglas-Peucker over pts[idx[0]]..pts[idx[last]]; adds the indices it keeps.
function keepPoints(pts: [number, number][], idx: number[], keep: Set<number>) {
  keep.add(idx[0]);
  keep.add(idx[idx.length - 1]);
  const stack: [number, number][] = [[0, idx.length - 1]];
  while (stack.length) {
    const [i, j] = stack.pop()!;
    let best = -1;
    let at = -1;
    for (let k = i + 1; k < j; k++) {
      const d = segmentDistance(pts[idx[k]], pts[idx[i]], pts[idx[j]]);
      if (d > best) [best, at] = [d, k];
    }
    if (best > TOLERANCE_M) {
      keep.add(idx[at]);
      stack.push([i, at], [at, j]);
    }
  }
}

function simplify(closed: Ring): Ring | null {
  const ring = closed.length > 1 && closed[0][0] === closed[closed.length - 1][0] && closed[0][1] === closed[closed.length - 1][1] ? closed.slice(0, -1) : closed;
  if (ring.length < 4) return null;
  const pts = project(ring);
  // A closed ring is two open lines: from its first point to the point
  // farthest from it, and back.
  let far = 0;
  pts.forEach((p, k) => {
    if (Math.hypot(p[0] - pts[0][0], p[1] - pts[0][1]) > Math.hypot(pts[far][0] - pts[0][0], pts[far][1] - pts[0][1])) far = k;
  });
  const keep = new Set<number>();
  keepPoints(pts, [...Array(far + 1).keys()], keep);
  keepPoints(pts, [...Array(ring.length - far).keys()].map((k) => k + far).concat(0), keep);
  const out = [...keep].sort((a, b) => a - b).map((k) => ring[k]);
  return out.length >= 3 && area(out) >= MIN_AREA_M2 ? out : null;
}

function area(ring: Ring): number {
  const pts = project(ring);
  let sum = 0;
  pts.forEach((p, k) => {
    const q = pts[(k + 1) % pts.length];
    sum += p[0] * q[1] - q[0] * p[1];
  });
  return Math.abs(sum) / 2;
}

function contains(ring: Ring, [lng, lat]: number[]): boolean {
  let inside = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const [xi, yi] = ring[i];
    const [xj, yj] = ring[j];
    if (yi > lat !== yj > lat && lng < ((xj - xi) * (lat - yi)) / (yj - yi) + xi) inside = !inside;
  }
  return inside;
}

// The least distance from any point of one ring to any point of another, in
// meters (the source's points are a few meters apart along a shore).
function gap(a: Ring, b: Ring): number {
  const kx = 111320 * Math.cos((a[0][1] * Math.PI) / 180);
  const box = a.reduce((m, [x, y]) => [Math.min(m[0], x), Math.min(m[1], y), Math.max(m[2], x), Math.max(m[3], y)], [Infinity, Infinity, -Infinity, -Infinity]);
  let best = Infinity;
  for (const [x, y] of b) {
    if (x < box[0] - 0.001 || x > box[2] + 0.001 || y < box[1] - 0.001 || y > box[3] + 0.001) continue;
    for (const p of a) best = Math.min(best, Math.hypot((p[0] - x) * kx, (p[1] - y) * 110540));
  }
  return best;
}

function main() {
  const [file, version] = process.argv.slice(2);
  if (!file || !version) throw new Error('usage: build-borough-outlines.ts <boroughs.geojson> <version>');
  const source = JSON.parse(fs.readFileSync(file, 'utf8')) as { features: { properties: { boroname: string }; geometry: { type: string; coordinates: number[][][][] } }[] };

  const outlines = new Map<string, { polygon: Polygon; note?: string }[]>(ORDER.map((b) => [b, []]));
  for (const feature of source.features) {
    if (!outlines.has(feature.properties.boroname) || feature.geometry.type !== 'MultiPolygon') throw new Error(`unexpected feature: ${feature.properties.boroname} ${feature.geometry.type}`);
  }
  const all = source.features.flatMap((f) => f.geometry.coordinates.map((rings) => ({ borough: f.properties.boroname, rings })));
  const island = all.filter((p) => p.borough === 'Manhattan').reduce((a, b) => (area(b.rings[0]) > area(a.rings[0]) ? b : a));
  let piers = 0;
  for (const { borough, rings } of all) {
    const [outer, ...holes] = rings.map(simplify);
    if (!outer) continue;
    const polygon = [outer, ...holes.filter((h): h is Ring => h !== null)];
    const move = MOVES.find((m) => m.from === borough && contains(rings[0], m.at));
    if (move) {
      outlines.get(move.to)!.push({ polygon, note: `${move.name}, ${move.why}.` });
      continue;
    }
    let to = borough;
    if (borough === 'Manhattan' && rings !== island.rings) {
      const shore = all.filter((p) => p.borough !== 'Manhattan').map((p) => ({ borough: p.borough, d: gap(rings[0], p.rings[0]) })).reduce((a, b) => (b.d < a.d ? b : a));
      if (shore.d <= TOUCH_M) [to, piers] = [shore.borough, piers + 1];
    }
    outlines.get(to)!.push({ polygon });
  }
  for (const m of MOVES) {
    if (!outlines.get(m.to)!.some((o) => o.note?.startsWith(m.name))) throw new Error(`${m.name} not found`);
  }

  const num = (x: number) => String(Number(x.toFixed(5)));
  const ringText = (r: Ring) => `[${r.map((p) => `[${num(p[0])},${num(p[1])}]`).join(',')}]`;
  let points = 0;
  const body = ORDER.map((borough) => {
    const polygons = outlines.get(borough)!.map(({ polygon, note }) => {
      points += polygon.reduce((s, r) => s + r.length, 0);
      return `${note ? `    // ${note}\n` : ''}    [${polygon.map(ringText).join(',\n     ')}],`;
    });
    return `  ${borough.includes(' ') ? `'${borough}'` : borough}: [\n${polygons.join('\n')}\n  ],`;
  }).join('\n');

  const header = `// Each borough's land, for which side of the water a point is on (D-044).
//
// From NYC Department of City Planning's Borough Boundaries, water areas
// excluded (version ${version}, NYC Open Data gthc-hcne), simplified to within
// ${TOLERANCE_M} m, pieces under ${MIN_AREA_M2.toLocaleString('en-US')} m² left out: ${points.toLocaleString('en-US')} points. Land, not legal
// lines: Manhattan's legal boundary runs along the Brooklyn, Queens and Bronx
// shores, so a point on them came out as Manhattan, and the source files
// piers built out from those shores with Manhattan: here they go with their
// shore (${piers} pieces). Roosevelt Island and Marble Hill are filed with the
// borough you'd walk from, as noted below. Governors Island stays
// Manhattan's, though only ferries reach it.
//
// Generated by prisma/build-borough-outlines.ts; don't edit by hand. Each
// borough is a list of polygons, each an outer ring of [lng, lat] points and
// then any holes; rings aren't closed.
`;
  const target = path.join(__dirname, '..', 'src', 'constants', 'borough-outlines.ts');
  fs.writeFileSync(target, `${header}export const BOROUGH_OUTLINES: Record<string, number[][][][]> = {\n${body}\n};\n`);
  console.log(`wrote ${target}: ${points} points`);
}

main();
