// Builds prisma/data/nyc-venues.json from a raw OpenStreetMap (Overpass) export.
//
// Usage (dev tool, not part of the server):
//   npx ts-node --transpile-only prisma/build-venue-data.ts <venues.json> <areas.json>
// The Overpass queries that produce the inputs are in prisma/data/README.md.
//
// What it does, and the assumptions it makes, are documented inline. The
// output is committed so a fresh checkout can seed without hitting Overpass.

import fs from 'fs';
import path from 'path';
// eslint-disable-next-line @typescript-eslint/no-var-requires
const OpeningHours = require('opening_hours');

interface OsmElement {
  type: 'node' | 'way' | 'relation';
  id: number;
  lat?: number;
  lon?: number;
  center?: { lat: number; lon: number };
  tags?: Record<string, string>;
}

export interface VenueRecord {
  sourceId: string;
  name: string;
  category: string;
  features: string[];
  address: string | null;
  borough: string;
  neighborhood: string | null;
  latitude: number;
  longitude: number;
  openingHours: string | null;
  weeklyHours: Array<Array<[number, number]>> | null;
  website: string | null;
  phone: string | null;
  dataQuality: number;
}

// ---------------------------------------------------------------------------
// Borough: postcode first, then the address city, then nearby labeled venues.
// ---------------------------------------------------------------------------

const BOROUGHS = ['Manhattan', 'Brooklyn', 'Queens', 'Bronx', 'Staten Island'] as const;
type Borough = (typeof BOROUGHS)[number] | 'outside';

function boroughFromPostcode(raw?: string): Borough | null {
  const zip = raw?.trim().slice(0, 5);
  if (!zip || !/^\d{5}$/.test(zip)) return null;
  const p3 = zip.slice(0, 3);
  if (['100', '101', '102'].includes(p3)) return 'Manhattan';
  if (p3 === '103') return 'Staten Island';
  if (p3 === '104') return 'Bronx';
  if (p3 === '112') return 'Brooklyn';
  if (['111', '113', '114', '116'].includes(p3) || zip === '11004' || zip === '11005') return 'Queens';
  return 'outside';
}

const QUEENS_POSTAL_CITIES = new Set(
  [
    'queens', 'astoria', 'long island city', 'flushing', 'jamaica', 'ridgewood', 'forest hills',
    'jackson heights', 'sunnyside', 'woodside', 'elmhurst', 'east elmhurst', 'corona', 'bayside',
    'fresh meadows', 'rego park', 'kew gardens', 'maspeth', 'middle village', 'glendale',
    'ozone park', 'south ozone park', 'richmond hill', 'south richmond hill', 'howard beach',
    'far rockaway', 'rockaway park', 'arverne', 'whitestone', 'college point', 'little neck',
    'douglaston', 'oakland gardens', 'hollis', 'queens village', 'st. albans', 'saint albans',
    'springfield gardens', 'rosedale', 'cambria heights', 'laurelton', 'woodhaven', 'bellerose',
    'glen oaks', 'breezy point', 'broad channel',
  ]
);

function boroughFromCity(raw?: string): Borough | null {
  const c = raw?.trim().toLowerCase();
  if (!c) return null;
  if (['new york', 'new york city', 'manhattan', 'nyc', 'ny'].includes(c)) return 'Manhattan';
  if (c === 'brooklyn') return 'Brooklyn';
  if (c === 'bronx' || c === 'the bronx') return 'Bronx';
  if (c === 'staten island') return 'Staten Island';
  if (QUEENS_POSTAL_CITIES.has(c)) return 'Queens';
  return 'outside';
}

// ---------------------------------------------------------------------------
// Category and features. OSM tags first, then conservative name patterns.
// Note: `cocktails=yes` is on ~500 NYC bars and pubs alike (an import
// artifact), so it is not used as evidence of a cocktail bar.
// ---------------------------------------------------------------------------

const has = (re: RegExp, s: string) => re.test(s);

function categorize(t: Record<string, string>): string {
  const name = t.name ?? '';
  const amenity = t.amenity;
  if (amenity === 'nightclub') return 'nightclub';
  if (amenity === 'music_venue') return 'music_venue';
  if (amenity === 'karaoke_box' || has(/karaoke/i, name)) return 'karaoke';
  if (amenity === 'biergarten' || has(/beer garden|biergarten/i, name)) return 'beer_garden';
  if (t.craft === 'brewery' || t.microbrewery === 'yes' || has(/brewery|brewing/i, name)) return 'brewery';
  if (t.bar === 'wine_bar' || has(/\bwine\b|\bvino\b|enoteca|\bvin\b|winery/i, name)) return 'wine_bar';
  if (has(/cocktail|speakeasy|mixolog/i, name)) return 'cocktail_bar';
  if (has(/sports? (bar|pub|grill)|\bsports\b/i, name)) return 'sports_bar';
  if (has(/\bdive\b/i, name)) return 'dive_bar';
  if (has(/taproom|tap room|tap house|taphouse|beer hall|ale house|alehouse|\bbeer\b|\bbier/i, name)) return 'beer_bar';
  if (amenity === 'pub' || has(/\bpub\b|tavern|\birish\b/i, name)) return 'pub';
  return 'bar';
}

function featuresFor(t: Record<string, string>, category: string): string[] {
  const name = t.name ?? '';
  const f = new Set<string>();
  if (t.live_music === 'yes' || has(/\bjazz\b|\bblues\b|music hall|live music/i, name)) f.add('live_music');
  if (t.outdoor_seating === 'yes' || t.rooftop === 'yes' || has(/rooftop|\broof\b|terrace|beer garden/i, name)) f.add('outdoor');
  if (t.lgbtq === 'primary' || t.lgbtq === 'only' || t.gay === 'yes') f.add('lgbtq');
  if (t.karaoke === 'yes') f.add('karaoke');
  if (['billiards', 'darts', '9pin', '10pin', 'bowling', 'table_tennis'].some((s) => (t.sport ?? '').includes(s))) f.add('games');
  if ((t.cuisine ?? '').includes('pub') || (t.cuisine ?? '').includes('irish')) f.add('pub');
  if (t.microbrewery === 'yes' || t['drink:craft_beer'] === 'yes') f.add('beer');
  if (t.dance === 'yes' || t['dance:style']) f.add('dancing');
  if (['screen', 'sports'].some((k) => t[k] === 'yes') || category === 'sports_bar') f.add('sports');
  return Array.from(f).sort();
}

// ---------------------------------------------------------------------------
// Opening hours -> weekly [open, close] minutes, Mon..Sun.
// We ask the parser for one ordinary week (13-20 April 2026: no US public
// holiday, no clock change) and read wall-clock times, so the machine's time
// zone doesn't matter. Anything the parser marks uncertain becomes null.
// ---------------------------------------------------------------------------

const NOMINATIM = { lat: 40.73, lon: -73.99, address: { country_code: 'us', state: 'New York', 'ISO3166-2-lvl4': 'US-NY' } };
const WEEK_START = new Date(2026, 3, 13, 0, 0, 0);
const WEEK_END = new Date(2026, 3, 20, 0, 0, 0);
const DAY_MS = 86_400_000;

function parseHours(raw?: string): Array<Array<[number, number]>> | null {
  if (!raw) return null;
  let intervals: Array<[Date, Date, boolean]>;
  try {
    intervals = new OpeningHours(raw, NOMINATIM).getOpenIntervals(WEEK_START, WEEK_END);
  } catch {
    return null;
  }
  if (intervals.some((iv) => iv[2])) return null; // "17:00+" and similar open ends

  const days: Array<Array<[number, number]>> = Array.from({ length: 7 }, () => []);
  for (const [from, to] of intervals) {
    let cursor = from.getTime();
    const end = to.getTime();
    while (cursor < end) {
      const dayIndex = Math.floor((cursor - WEEK_START.getTime()) / DAY_MS);
      const dayStart = WEEK_START.getTime() + dayIndex * DAY_MS;
      const pieceEnd = Math.min(end, dayStart + DAY_MS);
      days[dayIndex].push([Math.round((cursor - dayStart) / 60000), Math.round((pieceEnd - dayStart) / 60000)]);
      cursor = pieceEnd;
    }
  }
  // Fold early-morning hours back into the night they belong to:
  // Fri [1020,1440] + Sat [0,120] -> Fri [1020,1560]. Sunday wraps to Monday.
  for (let d = 0; d < 7; d++) {
    const today = days[d];
    const next = days[(d + 1) % 7];
    const tail = today.find(([, e]) => e === 1440);
    const head = next.find(([s, e]) => s === 0 && e < 1440);
    if (tail && head && tail[0] > 0) {
      tail[1] = 1440 + head[1];
      next.splice(next.indexOf(head), 1);
    }
  }
  return days.map((d) => d.sort((a, b) => a[0] - b[0]));
}

// Still open at 2am (minute 1560 on the night's timeline, or 120 within a day).
const openAt2am = (hours: Array<Array<[number, number]>>) =>
  hours.some((day) => day.some(([s, e]) => (s <= 120 && 120 < e) || (s <= 1560 && 1560 < e)));

// ---------------------------------------------------------------------------

function address(t: Record<string, string>): string | null {
  const num = t['addr:housenumber'];
  const street = t['addr:street'];
  if (!street) return null;
  return num ? `${num} ${street}` : street;
}

function cleanUrl(raw?: string): string | null {
  if (!raw) return null;
  const s = raw.trim().split(';')[0];
  if (!/^https?:\/\//i.test(s)) return /^[\w.-]+\.[a-z]{2,}(\/.*)?$/i.test(s) ? `https://${s}` : null;
  return s;
}

const dist = (a: { lat: number; lng: number }, b: { lat: number; lng: number }) => {
  const toRad = (x: number) => (x * Math.PI) / 180;
  const h =
    Math.sin(toRad(b.lat - a.lat) / 2) ** 2 +
    Math.cos(toRad(a.lat)) * Math.cos(toRad(b.lat)) * Math.sin(toRad(b.lng - a.lng) / 2) ** 2;
  return 2 * 6_371_000 * Math.asin(Math.sqrt(h));
};

// OSM has many micro-neighborhood points (a housing complex, a historic
// district) that are nearer to some bars than the name people actually use.
// Fold the ones that showed up in the NYC data into the familiar name.
const NEIGHBORHOOD_ALIASES: Record<string, string> = {
  'Washington Square Village': 'Greenwich Village',
  'University Village': 'Greenwich Village',
  'Flower District': 'Chelsea',
  'Chelsea District': 'Chelsea',
  'Greenpoint Landing': 'Greenpoint',
  'Sunnyside Gardens': 'Sunnyside',
  Steinway: 'Astoria',
  Ravenswood: 'Long Island City',
  'Hunters Point': 'Long Island City',
  'Garment District': 'Midtown',
  'Theater District': 'Midtown',
  'Diamond District': 'Midtown',
  'Herald Square': 'Midtown',
  'Columbus Circle': 'Midtown',
  'Midtown South': 'Midtown',
  'Turtle Bay': 'Midtown East',
  Sutton: 'Midtown East',
  Clinton: "Hell's Kitchen",
  'Lincoln Square': 'Upper West Side',
  'Manhattan Valley': 'Upper West Side',
  'Lenox Hill': 'Upper East Side',
  Yorkville: 'Upper East Side',
  'Carnegie Hill': 'Upper East Side',
  Whitehall: 'Financial District',
  'Linden Hill': 'East Williamsburg',
  'Carroll Gardens Historic District': 'Carroll Gardens',
  'Boerum Hill Historic District': 'Boerum Hill',
  'Cobble Hill Historic District': 'Cobble Hill',
  'Fresh Pond': 'Ridgewood',
  'Fresh Pond Junction': 'Ridgewood',
  'Fort Hamilton': 'Bay Ridge',
  'Flushing Chinatown': 'Flushing',
};

function main() {
  const [venuesPath, areasPath] = process.argv.slice(2);
  if (!venuesPath || !areasPath) {
    console.error('usage: build-venue-data.ts <venues.json> <areas.json>');
    process.exit(1);
  }
  const elements: OsmElement[] = JSON.parse(fs.readFileSync(venuesPath, 'utf8')).elements;
  const places: OsmElement[] = JSON.parse(fs.readFileSync(areasPath, 'utf8')).elements;

  // Neighborhood labels: OSM place nodes, minus borough-level names.
  const skip = new Set(['manhattan', 'brooklyn', 'queens', 'the bronx', 'bronx', 'staten island', 'new york', 'new york city']);
  const hoods = places
    .map((p) => ({ name: p.tags?.name ?? '', lat: p.lat ?? p.center?.lat, lng: p.lon ?? p.center?.lon }))
    .filter((p): p is { name: string; lat: number; lng: number } =>
      Boolean(p.name) && p.lat !== undefined && p.lng !== undefined && !skip.has(p.name.toLowerCase()));

  const stats = { input: elements.length, unnamed: 0, closed: 0, outside: 0, unresolved: 0, hoursParsed: 0, hoursUnparsed: 0 };
  const seen = new Set<string>();
  type Draft = VenueRecord & { boroughGuess: Borough | null };
  const drafts: Draft[] = [];

  for (const el of elements) {
    const t = el.tags ?? {};
    const lat = el.lat ?? el.center?.lat;
    const lng = el.lon ?? el.center?.lon;
    if (!t.name || lat === undefined || lng === undefined) {
      stats.unnamed++;
      continue;
    }
    if (t.opening_hours?.trim() === 'closed' || t['disused:amenity'] || t['was:amenity']) {
      stats.closed++;
      continue;
    }
    const sourceId = `${el.type}/${el.id}`;
    if (seen.has(sourceId)) continue;
    seen.add(sourceId);

    const category = categorize(t);
    const weeklyHours = parseHours(t.opening_hours);
    if (t.opening_hours) weeklyHours ? stats.hoursParsed++ : stats.hoursUnparsed++;
    const features = featuresFor(t, category);
    // Open at 2am on any night: a late-night place.
    if (weeklyHours && openAt2am(weeklyHours)) features.push('late_night');

    const website = cleanUrl(t.website ?? t['contact:website']);
    const phone = (t.phone ?? t['contact:phone'] ?? '').split(';')[0].trim() || null;
    const addr = address(t);
    // Completeness, not quality: hours matter most for a "tonight" app.
    const dataQuality =
      (weeklyHours ? 0.4 : 0) + (website ? 0.2 : 0) + (addr ? 0.2 : 0) + (phone ? 0.1 : 0) + (t.check_date ? 0.1 : 0);

    drafts.push({
      sourceId,
      name: t.name.trim(),
      category,
      features: Array.from(new Set(features)).sort(),
      address: addr,
      borough: '',
      neighborhood: null,
      latitude: Math.round(lat * 1e6) / 1e6,
      longitude: Math.round(lng * 1e6) / 1e6,
      openingHours: t.opening_hours?.trim() ?? null,
      weeklyHours,
      website,
      phone,
      dataQuality: Math.round(dataQuality * 100) / 100,
      boroughGuess: boroughFromPostcode(t['addr:postcode']) ?? boroughFromCity(t['addr:city']),
    });
  }

  // Venues without an address: vote among the 5 nearest labeled venues within
  // 800 m. The Hudson is wider than that, so New Jersey neighbors don't leak in.
  const labeled = drafts.filter((d) => d.boroughGuess);
  const out: VenueRecord[] = [];
  for (const d of drafts) {
    let borough = d.boroughGuess;
    if (!borough) {
      const near = labeled
        .map((l) => ({ b: l.boroughGuess!, m: dist({ lat: d.latitude, lng: d.longitude }, { lat: l.latitude, lng: l.longitude }) }))
        .filter((x) => x.m <= 800)
        .sort((a, b) => a.m - b.m)
        .slice(0, 5);
      if (!near.length) {
        stats.unresolved++;
        continue;
      }
      const votes = new Map<Borough, number>();
      for (const n of near) votes.set(n.b, (votes.get(n.b) ?? 0) + 1);
      borough = Array.from(votes.entries()).sort((a, b) => b[1] - a[1])[0][0];
    }
    if (borough === 'outside') {
      stats.outside++;
      continue;
    }
    let best: { name: string; m: number } | null = null;
    for (const h of hoods) {
      const m = dist({ lat: d.latitude, lng: d.longitude }, h);
      if (m <= 1500 && (!best || m < best.m)) best = { name: h.name, m };
    }
    const { boroughGuess, ...record } = d;
    const neighborhood = best ? NEIGHBORHOOD_ALIASES[best.name] ?? best.name : null;
    out.push({ ...record, borough, neighborhood });
  }

  out.sort((a, b) => a.sourceId.localeCompare(b.sourceId));
  const target = path.join(__dirname, 'data', 'nyc-venues.json');
  fs.mkdirSync(path.dirname(target), { recursive: true });
  fs.writeFileSync(target, JSON.stringify(out, null, 0).replace(/},{/g, '},\n{') + '\n');

  const byCat = new Map<string, number>();
  for (const v of out) byCat.set(v.category, (byCat.get(v.category) ?? 0) + 1);
  const byBorough = new Map<string, number>();
  for (const v of out) byBorough.set(v.borough, (byBorough.get(v.borough) ?? 0) + 1);
  console.log({ ...stats, written: out.length });
  console.log('categories', Object.fromEntries(byCat));
  console.log('boroughs', Object.fromEntries(byBorough));
  console.log('with hours', out.filter((v) => v.weeklyHours).length, 'late_night', out.filter((v) => v.features.includes('late_night')).length);
}

main();
