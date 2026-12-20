// Builds prisma/data/nyc-venues.json from a raw OpenStreetMap (Overpass) export,
// with categories and closures from Foursquare OS Places where they match.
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
// Foursquare OS Places (© Foursquare Labs, Inc., Apache 2.0: see
// data/FOURSQUARE-NOTICE.txt). data/fsq-places.json holds the high-confidence
// matches to OSM venues (by name and distance) from the 2025-02-06 release:
// Foursquare's labels and closure date, keyed by OSM id. Used for two things:
// - a kind of bar where OSM only says "bar" (two thirds of venues), and
// - dropping places Foursquare marks closed.
// ---------------------------------------------------------------------------

interface FoursquarePlace {
  fsqId: string;
  labels: string[];
  closed: string | null;
}

// Foursquare label -> WTM category and features. Labels that say where or for
// whom (Rooftop Bar, Gay Bar, Piano Bar) only add features. Lounge, Hotel Bar,
// Whisky Bar, Sake Bar and Hookah Bar are applied too loosely in NYC to mean a
// kind of bar, so they're left out, like every restaurant label.
const FSQ_LABELS: Record<string, { category?: string; features?: string[] }> = {
  'Dining and Drinking > Bar > Cocktail Bar': { category: 'cocktail_bar' },
  'Dining and Drinking > Bar > Speakeasy': { category: 'cocktail_bar' },
  'Dining and Drinking > Bar > Tiki Bar': { category: 'cocktail_bar' },
  'Dining and Drinking > Bar > Wine Bar': { category: 'wine_bar' },
  'Dining and Drinking > Bar > Champagne Bar': { category: 'wine_bar' },
  'Dining and Drinking > Bar > Beer Bar': { category: 'beer_bar' },
  'Dining and Drinking > Bar > Beer Garden': { category: 'beer_garden' },
  'Dining and Drinking > Brewery': { category: 'brewery' },
  'Dining and Drinking > Bar > Pub': { category: 'pub' },
  'Dining and Drinking > Bar > Irish Pub': { category: 'pub' },
  'Dining and Drinking > Restaurant > Gastropub': { category: 'pub' },
  'Dining and Drinking > Bar > Dive Bar': { category: 'dive_bar' },
  'Dining and Drinking > Bar > Sports Bar': { category: 'sports_bar' },
  'Dining and Drinking > Bar > Karaoke Bar': { category: 'karaoke' },
  'Arts and Entertainment > Karaoke Box': { category: 'karaoke' },
  'Arts and Entertainment > Night Club': { category: 'nightclub' },
  'Arts and Entertainment > Performing Arts Venue > Music Venue': { category: 'music_venue' },
  'Arts and Entertainment > Performing Arts Venue > Music Venue > Jazz and Blues Venue': { category: 'music_venue' },
  'Arts and Entertainment > Performing Arts Venue > Music Venue > Rock Club': { category: 'music_venue' },
  'Dining and Drinking > Bar > Piano Bar': { features: ['live_music'] },
  'Dining and Drinking > Bar > Gay Bar': { features: ['lgbtq'] },
  'Dining and Drinking > Bar > Lesbian Bar': { features: ['lgbtq'] },
  'Dining and Drinking > Bar > Rooftop Bar': { features: ['outdoor'] },
  'Dining and Drinking > Bar > Beach Bar': { features: ['outdoor'] },
  'Landmarks and Outdoors > Roof Deck': { features: ['outdoor'] },
  'Arts and Entertainment > Salsa Club': { features: ['dancing'] },
  'Arts and Entertainment > Country Dance Club': { features: ['dancing'] },
  'Arts and Entertainment > Pool Hall': { features: ['games'] },
  'Retail > Food and Beverage Retail > Beer Store': { features: ['beer'] },
  'Retail > Food and Beverage Retail > Wine Store': { features: ['wine'] },
};

function loadFoursquare(): Map<string, FoursquarePlace> {
  const file = path.join(__dirname, 'data', 'fsq-places.json');
  if (!fs.existsSync(file)) return new Map();
  return new Map(Object.entries(JSON.parse(fs.readFileSync(file, 'utf8')) as Record<string, FoursquarePlace>));
}

// The first label with a category, in Foursquare's order (its main label
// comes first). Night Club counts only as the main label: as a second label
// it's on ordinary bars too (Von, Whiskey Town).
function foursquareCategory(place: FoursquarePlace | undefined): string | null {
  for (const [i, label] of (place?.labels ?? []).entries()) {
    const category = FSQ_LABELS[label]?.category;
    if (!category || (category === 'nightclub' && i > 0)) continue;
    return category;
  }
  return null;
}

const foursquareFeatures = (place: FoursquarePlace | undefined): string[] =>
  (place?.labels ?? []).flatMap((label) => FSQ_LABELS[label]?.features ?? []);

// The latest date a mapper confirmed the place in OSM, or ''.
const osmCheckDate = (t: Record<string, string>): string =>
  [t.check_date, t['check_date:opening_hours'], t['survey:date']].filter(Boolean).sort().pop() ?? '';

// A coffee shop tagged as a bar (amenity=bar, cuisine=coffee_shop and a coffee
// name, like Partners Coffee Roasters "24/7"). Bars that also serve coffee
// (Cobra Club, Public Records) don't have coffee in the name.
const isCoffeeShop = (t: Record<string, string>): boolean =>
  /coffee_shop/.test(t.cuisine ?? '') && /\b(coffee|espresso|roasters?)\b/i.test(t.name ?? '');

// A brewery's offices carry its craft tag too (Sixpoint Corporate Office in
// Red Hook, B-53). Only a name that says so: most breweries mapped with no bar
// tag are taprooms (Other Half, Grimm, Bronx Brewery), and "The Office" is a
// bar name.
export const isOffice = (name: string): boolean => /\b(corporate offices?|head ?offices?|headquarters)\b/i.test(name);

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

// The parts of the opening_hours parser used here.
type ParsedHours = {
  getOpenIntervals(from: Date, to: Date): Array<[Date, Date, boolean]>;
  getMatchingRule(at: Date): number | undefined;
  prettifyValue(options: { rule_index: number }): string;
};

export function parseHours(raw?: string): Array<Array<[number, number]>> | null {
  if (!raw) return null;
  let hours: ParsedHours;
  let intervals: Array<[Date, Date, boolean]>;
  try {
    hours = new OpeningHours(raw, NOMINATIM);
    intervals = hours.getOpenIntervals(WEEK_START, WEEK_END);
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
  keepNightsWhole(hours, days);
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

// The parser lets a later rule replace earlier ones for the days it names,
// including the hours after midnight that belong to the night before. So
// "Mo-Fr 16:00-04:00; Sa-Su 14:00-04:00" closed Friday at midnight, and
// "Mo-Su 17:00-02:00; Su 17:00-24:00" kept Sunday open until 2am. Mappers
// mean each night to run as its own rule says (it cut a Thursday, Friday or
// Saturday night short for over 300 bars), so each night gets exactly the
// hours past midnight that its own rule gives it. A day's own hours from
// midnight ("Fr-Su 00:00-05:00"), or running on from the night's, stay.
function keepNightsWhole(hours: ParsedHours, days: Array<Array<[number, number]>>): void {
  for (let d = 0; d < 7; d++) {
    const midnight = WEEK_START.getTime() + (d + 1) * DAY_MS;
    const next = days[(d + 1) % 7];
    const head = next.find(([start]) => start === 0);
    // How much of the early morning the parser carried over from a rule that
    // was open the minute before. None: the day's own rule opens at midnight.
    const carried = head ? minutesPast(ruleAt(hours, midnight), midnight) : 0;
    if (head && carried === 0) continue;
    const night = days[d].some(([, end]) => end === 1440) ? minutesPast(ruleAt(hours, midnight - 60_000), midnight) : 0;
    const ownEnd = head && head[1] > carried ? head[1] : 0;
    if (head) next.splice(next.indexOf(head), 1);
    if (ownEnd > 0 && night >= carried) {
      next.push([0, Math.max(night, ownEnd)]);
    } else {
      if (night > 0) next.push([0, night]);
      if (ownEnd > 0) next.push([carried, ownEnd]);
    }
  }
}

// The rule in force at a moment, parsed on its own so no other rule can cut it.
function ruleAt(hours: ParsedHours, at: number): ParsedHours | null {
  const index = hours.getMatchingRule(new Date(at));
  if (index === undefined) return null;
  try {
    return new OpeningHours(hours.prettifyValue({ rule_index: index }), NOMINATIM);
  } catch {
    return null;
  }
}

// How far past this midnight the rule stays open, counting only a stretch
// that began before it; 0 if the rule was closed the minute before.
function minutesPast(rule: ParsedHours | null, midnight: number): number {
  const stretch = rule
    ?.getOpenIntervals(new Date(midnight - 60_000), new Date(midnight + DAY_MS))
    .find(([from, to, unknown]) => !unknown && from.getTime() < midnight && to.getTime() > midnight);
  return stretch ? Math.min(1440, Math.round((stretch[1].getTime() - midnight) / 60_000)) : 0;
}

// Still open at 2am (minute 1560 on the night's timeline, or 120 within a day).
const openAt2am = (hours: Array<Array<[number, number]>>) =>
  hours.some((day) => day.some(([s, e]) => (s <= 120 && 120 < e) || (s <= 1560 && 1560 < e)));

// NYC bars stop serving by 4am, so a day with more than 20 hours open, in one
// stretch or in several, is a typo in OSM ("18:00-16:00", "07:00-28:00") or a
// bar listed 24/7. So is a night that runs past 8am: after-hours clubs close
// by 7 in today's data, and "18:00-11:00" was a bar meant to close at 11pm.
// "Hours unknown" is honest; "Open till 11am" at 4am is not.
const MAX_OPEN_MINUTES_A_DAY = 20 * 60;
const LATEST_CLOSE_MINUTE = 1440 + 8 * 60;
export const isPlausible = (hours: Array<Array<[number, number]>>) =>
  hours.every(
    (day) =>
      day.every(([s, e]) => s < e && e - s <= MAX_OPEN_MINUTES_A_DAY && e <= LATEST_CLOSE_MINUTE) &&
      day.reduce((open, [s, e]) => open + (e - s), 0) <= MAX_OPEN_MINUTES_A_DAY
  );

// One place mapped twice (a point and a building, or an old and a new point):
// the same name within the distance the seed uses to relink people's activity.
// Names compare by their letters and digits in any script, without accents:
// "Café Mogador" is "Cafe Mogador", "Tørst" isn't "Trst", and two places named
// in Chinese don't both become "". A name with no letters or digits never matches.
const DUPLICATE_MAX_METERS = 50;
export const nameKey = (name: string) => name.normalize('NFKD').toLowerCase().replace(/[^\p{L}\p{N}]/gu, '');

type DuplicateCandidate = Pick<VenueRecord, 'sourceId' | 'name' | 'latitude' | 'longitude' | 'dataQuality'>;

// The records to drop: for each set of same-named places within 50 m, all but
// the most complete (then the first by id).
export function duplicates(records: DuplicateCandidate[]): Set<string> {
  const keep = (a: DuplicateCandidate, b: DuplicateCandidate) => b.dataQuality - a.dataQuality || a.sourceId.localeCompare(b.sourceId);
  const byName = new Map<string, DuplicateCandidate[]>();
  for (const v of records) {
    const key = nameKey(v.name);
    if (key) byName.set(key, [...(byName.get(key) ?? []), v]);
  }
  const dropped = new Set<string>();
  for (const group of byName.values()) {
    group.sort(keep);
    group.forEach((v, i) => {
      const better = group.slice(0, i).find((w) => !dropped.has(w.sourceId) && dist({ lat: v.latitude, lng: v.longitude }, { lat: w.latitude, lng: w.longitude }) <= DUPLICATE_MAX_METERS);
      if (better) dropped.add(v.sourceId);
    });
  }
  return dropped;
}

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

  const foursquare = loadFoursquare();
  const stats = {
    input: elements.length,
    unnamed: 0,
    closed: 0,
    coffeeShops: 0,
    offices: 0,
    closedPerFoursquare: 0,
    categoryFromFoursquare: 0,
    outside: 0,
    unresolved: 0,
    hoursParsed: 0,
    hoursUnparsed: 0,
    hoursImplausible: 0,
    duplicates: 0,
  };
  const seen = new Set<string>();
  // Dropped places still vote on their neighbors' borough below: a closure
  // says nothing about where a postcode is.
  type Draft = VenueRecord & { boroughGuess: Borough | null; drop: 'coffee_shop' | 'office' | 'closed_per_foursquare' | null };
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

    const fsq = foursquare.get(sourceId);
    // Closed per Foursquare, unless a mapper has confirmed it in OSM since.
    const drop = isCoffeeShop(t)
      ? 'coffee_shop'
      : isOffice(t.name)
        ? 'office'
        : fsq?.closed && !(osmCheckDate(t) > fsq.closed)
        ? 'closed_per_foursquare'
        : null;
    // OSM's specific categories are deliberate tags and stay. Foursquare only
    // refines its catch-all "bar".
    const osmCategory = categorize(t);
    const category = osmCategory === 'bar' ? foursquareCategory(fsq) ?? 'bar' : osmCategory;
    if (category !== osmCategory) stats.categoryFromFoursquare++;
    const parsedHours = parseHours(t.opening_hours);
    const weeklyHours = parsedHours && isPlausible(parsedHours) ? parsedHours : null;
    if (parsedHours && !weeklyHours) stats.hoursImplausible++;
    if (t.opening_hours) parsedHours ? stats.hoursParsed++ : stats.hoursUnparsed++;
    const features = [...featuresFor(t, category), ...foursquareFeatures(fsq)];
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
      drop,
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
    if (d.drop === 'coffee_shop') {
      stats.coffeeShops++;
      continue;
    }
    if (d.drop === 'office') {
      stats.offices++;
      continue;
    }
    if (d.drop === 'closed_per_foursquare') {
      stats.closedPerFoursquare++;
      continue;
    }
    const { boroughGuess, drop, ...record } = d;
    const neighborhood = best ? NEIGHBORHOOD_ALIASES[best.name] ?? best.name : null;
    out.push({ ...record, borough, neighborhood });
  }

  // Duplicates: the seed deactivates the dropped record and moves any
  // activity to the one kept.
  const duplicate = duplicates(out);
  stats.duplicates = duplicate.size;
  out.splice(0, out.length, ...out.filter((v) => !duplicate.has(v.sourceId)));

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

// Run as a script; tests import parseHours without building anything.
if (require.main === module) main();
