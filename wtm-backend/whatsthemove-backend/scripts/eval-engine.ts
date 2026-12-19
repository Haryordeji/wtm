// Offline check of recommendation quality: runs the engine for a few people at
// a few times of night and prints what a person would see in their top 10.
// Read-only. Needs the local DB with the demo seed (npm run db:seed -- --demo).
//
//   npm run eval                 # default people and times
//   npm run eval -- demo_maya    # one person by handle
//
// What it measures, per list:
//   reason    share of picks that say why at all
//   personal  share with a reason about you or your friends (not just facts)
//   friends   share with a friend reason
//   hours     share with known hours: open, or (before the evening) opening tonight
//   walk      median walk in minutes
//   kinds     distinct categories (variety)
// Then, for neighborhoods on a river or borough line, browsing by area:
//   borough   share of the top 10 in the area's own borough (rivers)
//   area      share in the neighborhood itself
//   km        median distance from the area's center
// These are proxies to watch while tuning weights, not targets. Real quality
// comes from what people do next: open, save, plan, go (the events table).

import 'dotenv/config';
import prisma from '../src/utils/prisma.util';
import { recommend } from '../src/services/recommendation/engine';
import { VIBE_KEYS } from '../src/constants/taste';
import { getAreas } from '../src/services/venue-view.service';

const ANCHOR = { lat: 40.7265, lng: -73.984 }; // Tompkins Square, East Village
const TIMES: Array<[string, string]> = [
  ['Fri 7pm', '2026-12-19T00:00:00Z'],
  ['Fri 10pm', '2026-12-19T03:00:00Z'],
  ['Sat 1am', '2026-12-19T06:00:00Z'],
  ['Sat 3am', '2026-12-19T08:00:00Z'],
  ['Tue 9pm', '2026-12-23T02:00:00Z'],
  // Before the evening: tonight means the evening ahead (NIGHT).
  ['Sat 4:30am', '2026-12-19T09:30:00Z'],
  ['Sat 11am', '2026-12-19T16:00:00Z'],
  ['Sat 3pm', '2026-12-19T20:00:00Z'],
];
const PERSONAL = /^(friends_|own_|similar|circle|taste)/;
const pct = (n: number, d: number) => (d ? `${Math.round((100 * n) / d)}%` : '-');
const median = (xs: number[]) => (xs.length ? [...xs].sort((a, b) => a - b)[Math.floor(xs.length / 2)] : 0);

async function row(userId: string, label: string, at: Date, vibe: string | null = null) {
  const { items } = await recommend({ userId, mode: 'tonight', anchor: ANCHOR, vibe, limit: 10, at });
  const n = items.length;
  const count = (f: (i: (typeof items)[number]) => boolean) => items.filter(f).length;
  return [
    label.padEnd(18),
    String(n).padStart(3),
    pct(count((i) => i.reasons.length > 0), n).padStart(8),
    pct(count((i) => i.reasons.some((r) => PERSONAL.test(r.kind))), n).padStart(9),
    pct(count((i) => i.reasons.some((r) => r.kind.startsWith('friends_'))), n).padStart(8),
    pct(count((i) => i.hours.state !== 'unknown'), n).padStart(6),
    String(median(items.map((i) => i.walkMinutes ?? 0))).padStart(5),
    String(new Set(items.map((i) => i.venue.category)).size).padStart(6),
  ].join(' ');
}

// Neighborhoods where a plain circle crosses water or a borough line.
const EDGE_AREAS = ['williamsburg', 'greenpoint', 'dumbo', 'long-island-city', 'astoria', 'lower-east-side', 'east-village'];

async function areaRows(userId: string, at: Date) {
  const areas = await getAreas();
  const lines = [['area'.padEnd(18), '  n', ' borough', '   area', '   km'].join(' ')];
  for (const slug of EDGE_AREAS) {
    const area = areas.find((a) => a.slug === slug);
    if (!area) continue;
    const anchor = { lat: area.latitude, lng: area.longitude };
    const { items } = await recommend({ userId, mode: 'tonight', anchor, area: { borough: area.borough }, limit: 10, at });
    const ids = items.map((i) => i.venue.id);
    const venues = await prisma.venue.findMany({ where: { id: { in: ids } }, select: { borough: true, neighborhood: true } });
    const n = items.length;
    lines.push(
      [
        area.name.padEnd(18),
        String(n).padStart(3),
        pct(venues.filter((v) => v.borough === area.borough).length, n).padStart(8),
        pct(venues.filter((v) => v.neighborhood === area.name.split(',')[0]).length, n).padStart(7),
        (median(items.map((i) => i.distanceMeters ?? 0)) / 1000).toFixed(1).padStart(5),
      ].join(' ')
    );
  }
  return lines;
}

async function main() {
  // A new account, one with friends, and one from the anonymous background.
  const handles = process.argv.slice(2).length ? process.argv.slice(2) : ['demo_new', 'demo_you', 'demo_bg0'];
  const header = ['list'.padEnd(18), '  n', '  reason', ' personal', ' friends', ' hours', ' walk', ' kinds'].join(' ');
  for (const handle of handles) {
    const user = await prisma.user.findUnique({ where: { handle }, select: { id: true, vibes: true } });
    if (!user) {
      console.log(`\n${handle}: not found`);
      continue;
    }
    const friends = await prisma.friendship.count({ where: { status: 'accepted', OR: [{ requesterId: user.id }, { addresseeId: user.id }] } });
    console.log(`\n${handle}  vibes: ${user.vibes.join(', ') || 'none'}  friends: ${friends}`);
    console.log(header);
    for (const [label, iso] of TIMES) console.log(await row(user.id, label, new Date(iso)));
    for (const vibe of VIBE_KEYS) console.log(await row(user.id, `Fri 10pm ${vibe}`, new Date(TIMES[1][1]), vibe));
  }
  const first = await prisma.user.findUnique({ where: { handle: handles[0] }, select: { id: true } });
  if (first) {
    console.log(`\nBrowsing an area (${handles[0]}, Fri 10pm)`);
    for (const line of await areaRows(first.id, new Date(TIMES[1][1]))) console.log(line);
  }
}

main()
  .catch((e) => {
    console.error(e);
    process.exitCode = 1;
  })
  .finally(() => prisma.$disconnect());
