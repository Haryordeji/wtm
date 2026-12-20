// What people did with what the engine served: the measure of recommendation
// quality (D-016), where `npm run eval` only has proxies. Joins each served
// list (served_lists) with the events that carry its requestId. Read-only.
//
//   npm run quality            # the last 28 days
//   npm run quality -- 7       # the last 7 days
//
// Per kind of list (mode, and for tonight whether the night was under way):
//   lists     lists served
//   opened    share of lists where a pick was opened
//   saved     share where a pick was saved
//   planned   share that led to a plan: the strongest signal short of going
//   hidden    share where a pick was hidden: a miss
//   rank      mean reciprocal rank of the first pick acted on (opened, saved
//             or planned), over lists with an action: 1.00 means always the top pick
// Then per reason kind: of the picks shown with that reason, the share acted
// on, next to the share for all picks. Counts are printed because small
// numbers are noise. Every served pick counts, seen or not (impressions say
// which were on screen). Lists keep reasons by rank, not places (D-031), so
// an action counts by the rank it carries; actions without one (older app
// builds, or not from a list) are left out.
//
// Last, the next-day check-ins by week (B-51): nights that ended, per person
// who planned or joined, the share whose place got a rating within 36 hours,
// and where each came from (the map's sheet, the list's card, after a
// reminder tap, the place's page). Plans go 30 days after their night, so
// longer windows undercount.

import 'dotenv/config';
import prisma from '../src/utils/prisma.util';
import { tallyCheckIns, WHERE } from './check-ins';

const days = Number(process.argv[2] ?? 28);
const ACTIONS = ['open', 'save', 'plan', 'dismiss'] as const;
const ACTED = new Set<string>(['open', 'save', 'plan']);

type Item = { reasons: string[] };
const pct = (n: number, d: number) => (d ? `${Math.round((100 * n) / d)}%` : '-');

async function main() {
  if (!Number.isFinite(days) || days <= 0) throw new Error('Days must be a positive number');
  const since = new Date(Date.now() - days * 86_400_000);
  await listsReport(since);
  await checkInReport(since);
}

async function listsReport(since: Date) {
  const lists = await prisma.servedList.findMany({
    where: { createdAt: { gte: since } },
    select: { id: true, mode: true, phase: true, items: true },
  });
  if (!lists.length) {
    console.log(`No lists served in the last ${days} days.`);
    return;
  }
  const events = await prisma.event.findMany({
    where: { createdAt: { gte: since }, requestId: { not: null }, type: { in: [...ACTIONS] } },
    select: { requestId: true, type: true, position: true },
  });
  const byList = new Map<string, Array<{ type: string; position: number | null }>>();
  for (const e of events) {
    const list = byList.get(e.requestId!) ?? [];
    list.push(e);
    byList.set(e.requestId!, list);
  }

  type Row = { lists: number; opened: number; saved: number; planned: number; hidden: number; rr: number; withAction: number };
  const rows = new Map<string, Row>();
  const reasonShown = new Map<string, number>();
  const reasonActed = new Map<string, number>();
  let shown = 0;
  let acted = 0;

  for (const list of lists) {
    const items = (Array.isArray(list.items) ? list.items : []) as Item[];
    const did = (byList.get(list.id) ?? []).filter((e) => e.position !== null && e.position < items.length);
    const key = list.mode === 'tonight' ? `tonight, ${list.phase === 'ahead' ? 'evening ahead' : 'night under way'}` : list.mode;
    const row = rows.get(key) ?? { lists: 0, opened: 0, saved: 0, planned: 0, hidden: 0, rr: 0, withAction: 0 };
    row.lists++;
    if (did.some((e) => e.type === 'open')) row.opened++;
    if (did.some((e) => e.type === 'save')) row.saved++;
    if (did.some((e) => e.type === 'plan')) row.planned++;
    if (did.some((e) => e.type === 'dismiss')) row.hidden++;
    const actedOn = new Set(did.filter((e) => ACTED.has(e.type)).map((e) => e.position!));
    if (actedOn.size) {
      row.withAction++;
      row.rr += 1 / (1 + Math.min(...actedOn));
    }
    rows.set(key, row);

    for (const [rank, item] of items.entries()) {
      const hit = actedOn.has(rank);
      shown++;
      if (hit) acted++;
      // Venue facts ("Live music") are one kind of reason here.
      for (const kind of new Set(item.reasons.map((k) => (k.startsWith('feature_') ? 'feature' : k)))) {
        reasonShown.set(kind, (reasonShown.get(kind) ?? 0) + 1);
        if (hit) reasonActed.set(kind, (reasonActed.get(kind) ?? 0) + 1);
      }
    }
  }

  console.log(`Last ${days} days: ${lists.length} lists served, ${events.length} actions with a requestId\n`);
  console.log(['list'.padEnd(26), ' lists', ' opened', '  saved', 'planned', ' hidden', ' rank'].join(' '));
  for (const [key, r] of [...rows].sort((a, b) => b[1].lists - a[1].lists)) {
    console.log(
      [
        key.padEnd(26),
        String(r.lists).padStart(6),
        pct(r.opened, r.lists).padStart(7),
        pct(r.saved, r.lists).padStart(7),
        pct(r.planned, r.lists).padStart(7),
        pct(r.hidden, r.lists).padStart(7),
        (r.withAction ? (r.rr / r.withAction).toFixed(2) : '-').padStart(5),
      ].join(' ')
    );
  }

  console.log(`\nPicks acted on, by reason (all picks: ${pct(acted, shown)} of ${shown})`);
  console.log(['reason'.padEnd(26), ' shown', '  acted'].join(' '));
  for (const [kind, n] of [...reasonShown].sort((a, b) => b[1] - a[1])) {
    console.log([kind.padEnd(26), String(n).padStart(6), pct(reasonActed.get(kind) ?? 0, n).padStart(7)].join(' '));
  }
}

async function checkInReport(since: Date) {
  const now = new Date();
  const ended = { expiresAt: { gte: since, lte: now } };
  const [plans, joins] = await Promise.all([
    prisma.plan.findMany({ where: ended, select: { userId: true, venueId: true, createdAt: true, expiresAt: true } }),
    prisma.planJoin.findMany({ where: { plan: ended }, select: { userId: true, createdAt: true, plan: { select: { venueId: true, expiresAt: true } } } }),
  ]);
  const nights = [
    ...plans.map((p) => ({ userId: p.userId, venueId: p.venueId, plannedAt: p.createdAt, endedAt: p.expiresAt })),
    ...joins.map((j) => ({ userId: j.userId, venueId: j.plan.venueId, plannedAt: j.createdAt, endedAt: j.plan.expiresAt })),
  ];
  console.log('\nCheck-ins: nights that ended, per person who planned or joined, and ratings of the place within 36 hours');
  if (!nights.length) {
    console.log('No plans ended in that time.');
    return;
  }
  const people = Array.from(new Set(nights.map((n) => n.userId)));
  const [ratings, events] = await Promise.all([
    prisma.rating.findMany({
      where: { userId: { in: people }, venueId: { in: Array.from(new Set(nights.map((n) => n.venueId))) } },
      select: { userId: true, venueId: true, createdAt: true, updatedAt: true },
    }),
    // From two days earlier: a plan can be made, and rated, before its night ends in the window.
    prisma.event.findMany({
      where: { type: 'rate', userId: { in: people }, createdAt: { gte: new Date(since.getTime() - 2 * 86_400_000) } },
      select: { userId: true, surface: true, createdAt: true },
    }),
  ]);
  const { weeks, open } = tallyCheckIns(nights, ratings, events, now);
  console.log(['week of'.padEnd(10), 'ended', 'rated', ...WHERE].join('  '));
  for (const w of weeks) {
    console.log([w.week.padEnd(10), String(w.ended).padStart(5), pct(w.rated, w.ended).padStart(5), ...WHERE.map((k) => String(w.where[k]).padStart(k.length))].join('  '));
  }
  if (open) console.log(open === 1 ? '1 more night is still inside its 36 hours.' : `${open} more nights are still inside their 36 hours.`);
}

main()
  .catch((error) => {
    console.error(error instanceof Error ? error.message : error);
    process.exitCode = 1;
  })
  .finally(() => prisma.$disconnect());
