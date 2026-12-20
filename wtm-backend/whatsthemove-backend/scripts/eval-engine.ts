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
// Then group votes in every neighborhood, for the first person and two
// friends: the walk from the meeting point to each of the three options
// (B-40), the farthest per area, the areas where it passes 15 minutes, and
// the share of options with a taste reason (fits everyone, or shared vibes).
// Then the top pick in every neighborhood for that person (B-49), near you at
// its center and browsing it: how far a walk #1 is from there, and the areas
// where it's past 20 minutes with no plan there, yours or a friend's (D-040).
// These are proxies to watch while tuning weights, not targets. Real quality
// comes from what people do next: open, save, plan, go (the events table).

import 'dotenv/config';
import prisma from '../src/utils/prisma.util';
import { recommend } from '../src/services/recommendation/engine';
import { VIBE_KEYS } from '../src/constants/taste';
import { getAreas } from '../src/services/venue-view.service';
import { groupOptions } from '../src/services/recommendation/group';
import { distanceMeters, walkMinutes } from '../src/utils/geo.util';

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
// "Popular with people into wine" (kind crowd) is about other people, not you.
const PERSONAL = /^(friends_|own_|similar|circle|taste)/;
const personal = (r: { kind: string }) => PERSONAL.test(r.kind);
const pct = (n: number, d: number) => (d ? `${Math.round((100 * n) / d)}%` : '-');
// "-" where there's nothing to measure (a list with no walks), not 0.
const median = (xs: number[]) => (xs.length ? String([...xs].sort((a, b) => a - b)[Math.floor(xs.length / 2)]) : '-');
const max = (xs: number[]) => (xs.length ? String(Math.max(...xs)) : '-');

async function row(userId: string, label: string, at: Date, vibe: string | null = null) {
  const { items } = await recommend({ userId, mode: 'tonight', anchor: ANCHOR, vibe, limit: 10, at });
  const n = items.length;
  const count = (f: (i: (typeof items)[number]) => boolean) => items.filter(f).length;
  return [
    label.padEnd(18),
    String(n).padStart(3),
    pct(count((i) => i.reasons.length > 0), n).padStart(8),
    pct(count((i) => i.reasons.some(personal)), n).padStart(9),
    pct(count((i) => i.reasons.some((r) => r.kind.startsWith('friends_'))), n).padStart(8),
    pct(count((i) => i.hours.state !== 'unknown'), n).padStart(6),
    // Places no walk reaches (kept because the night is decided) aren't near.
    median(items.flatMap((i) => (i.walkMinutes === null ? [] : [i.walkMinutes]))).padStart(5),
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
        (items.length ? (Number(median(items.map((i) => i.distanceMeters ?? 0))) / 1000).toFixed(1) : '-').padStart(5),
      ].join(' ')
    );
  }
  return lines;
}

async function groupRows(memberIds: string[], at: Date) {
  const areas = await getAreas();
  const rows: Array<{ name: string; walks: number[] }> = [];
  let options = 0;
  let tasteReasons = 0;
  for (const area of areas) {
    const anchor = { lat: area.latitude, lng: area.longitude };
    const picked = await groupOptions({ memberIds, anchor, anchorLabel: area.name, borough: area.borough, at });
    options += picked.length;
    tasteReasons += picked.filter((o) => o.reasons.some((r) => r.kind === 'fits_everyone' || r.kind === 'taste')).length;
    const venues = await prisma.venue.findMany({ where: { id: { in: picked.map((o) => o.venueId) } }, select: { latitude: true, longitude: true } });
    rows.push({ name: area.name, walks: venues.map((v) => walkMinutes(distanceMeters(anchor, { lat: v.latitude, lng: v.longitude }))).sort((a, b) => a - b) });
  }
  const farthest = rows.map((r) => r.walks[r.walks.length - 1] ?? 0);
  const over = rows.filter((r) => (r.walks[r.walks.length - 1] ?? 0) > 15).sort((a, b) => b.walks[b.walks.length - 1] - a.walks[a.walks.length - 1]);
  const lines = [
    `${rows.length} areas; farthest option: median ${median(farthest)} min, max ${max(farthest)} min; over 15 min in ${over.length}; under 3 options in ${rows.filter((r) => r.walks.length < 3).length}; taste reason on ${pct(tasteReasons, options)}`,
    ['area'.padEnd(28), 'walks (min)'].join(' '),
    ...over.map((r) => [r.name.padEnd(28), r.walks.join(', ')].join(' ')),
  ];
  return lines;
}

async function topRows(userId: string, at: Date) {
  const areas = await getAreas();
  const near: Top[] = [];
  const browsing: Top[] = [];
  for (const area of areas) {
    const anchor = { lat: area.latitude, lng: area.longitude };
    const mine = await recommend({ userId, mode: 'tonight', anchor, limit: 10, at });
    const browsed = await recommend({ userId, mode: 'tonight', anchor, area: { borough: area.borough }, limit: 10, at });
    for (const [list, out] of [[mine.items, near], [browsed.items, browsing]] as const) {
      const top = list[0];
      if (top) out.push({ name: area.name, walk: top.walkMinutes, plan: top.reasons.some((r) => r.kind === 'friends_going' || r.kind === 'own_planned') });
    }
  }
  const lines: string[] = [];
  for (const [label, rows] of [['near you at its center', near], ['browsing it', browsing]] as const) {
    // No walk (null) counts as past any walk.
    const minutes = (r: Top) => r.walk ?? Infinity;
    const walks = rows.flatMap((r) => (r.walk === null ? [] : [r.walk]));
    const far = rows.filter((r) => minutes(r) > 20 && !r.plan).sort((a, b) => minutes(b) - minutes(a));
    const noWalk = rows.filter((r) => r.walk === null).length;
    lines.push(`${label}: #1 a median ${median(walks)} min walk, max ${max(walks)}${noWalk ? `, no walk in ${noWalk}` : ''}; past 20 min with no plan there in ${far.length} of ${rows.length}`);
    for (const r of far) lines.push(`  ${r.name.padEnd(26)} ${r.walk === null ? 'no walk' : `${r.walk} min`}`);
  }
  return lines;
}
type Top = { name: string; walk: number | null; plan: boolean };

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
  // A vote needs a group: the first of these people with two friends to bring.
  for (const handle of handles) {
    const organizer = await prisma.user.findUnique({ where: { handle }, select: { id: true } });
    if (!organizer) continue;
    const friendRows = await prisma.friendship.findMany({
      where: { status: 'accepted', OR: [{ requesterId: organizer.id }, { addresseeId: organizer.id }] },
      select: { requesterId: true, addresseeId: true },
      orderBy: { createdAt: 'asc' },
      take: 2,
    });
    if (friendRows.length < 2) continue;
    const members = [organizer.id, ...friendRows.map((f) => (f.requesterId === organizer.id ? f.addresseeId : f.requesterId))];
    console.log(`\nGroup votes by area (${handle} and 2 friends, Fri 10pm): areas past 15 min`);
    for (const line of await groupRows(members, new Date(TIMES[1][1]))) console.log(line);
    console.log(`\nTop pick by area (${handle}, Fri 10pm)`);
    for (const line of await topRows(organizer.id, new Date(TIMES[1][1]))) console.log(line);
    break;
  }
}

main()
  .catch((e) => {
    console.error(e);
    process.exitCode = 1;
  })
  .finally(() => prisma.$disconnect());
