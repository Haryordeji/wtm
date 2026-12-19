// Seeds the local database.
//
//   npm run db:seed            venues from prisma/data/nyc-venues.json
//   npm run db:seed -- --demo  venues, plus a fake social world to develop
//                              and test against (local only, never production)
//
// Demo accounts all use the password in DEMO_PASSWORD and 555 phone numbers,
// which are fictional. Log in as phone +15550000000 to be "you".

import { Prisma, PrismaClient, RatingValue } from '@prisma/client';
import fs from 'fs';
import path from 'path';
import 'dotenv/config';
import { hashPassword } from '../src/utils/password.util';
import { endOfNight } from '../src/utils/hours.util';
import { matchVanishedVenues, RELINK_MAX_METERS } from '../src/utils/venue-match.util';

const prisma = new PrismaClient();
export const DEMO_PASSWORD = 'wtm-demo-pass';

interface VenueRecord {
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
  weeklyHours: unknown;
  website: string | null;
  phone: string | null;
  dataQuality: number;
}

async function seedVenues() {
  const file = path.join(__dirname, 'data', 'nyc-venues.json');
  const records: VenueRecord[] = JSON.parse(fs.readFileSync(file, 'utf8'));
  let n = 0;
  for (const r of records) {
    const data = {
      name: r.name,
      category: r.category,
      features: r.features,
      address: r.address,
      borough: r.borough,
      neighborhood: r.neighborhood,
      latitude: r.latitude,
      longitude: r.longitude,
      openingHours: r.openingHours,
      // DbNull, not undefined: on update, undefined means "leave as is", so
      // hours that became unknown in the data would stay stale.
      weeklyHours: r.weeklyHours === null ? Prisma.DbNull : (r.weeklyHours as object),
      website: r.website,
      phone: r.phone,
      dataQuality: r.dataQuality,
      active: true,
    };
    await prisma.venue.upsert({
      where: { source_sourceId: { source: 'osm', sourceId: r.sourceId } },
      create: { source: 'osm', sourceId: r.sourceId, ...data },
      update: data,
    });
    if (++n % 500 === 0) console.log(`  venues: ${n}/${records.length}`);
  }

  // Venues are never deleted: people's saves, ratings and plans point at them
  // (and the foreign keys refuse it). One that left the file has closed or
  // been re-mapped. If the same place is in the file under a new OSM id (same
  // name, within 50 m), people's activity moves to the new record; either
  // way the old one is deactivated.
  const sourceIds = records.map((r) => r.sourceId);
  const point = { id: true, name: true, latitude: true, longitude: true } as const;
  const [vanished, current] = await Promise.all([
    prisma.venue.findMany({ where: { source: 'osm', sourceId: { notIn: sourceIds } }, select: { ...point, active: true } }),
    prisma.venue.findMany({ where: { source: 'osm', sourceId: { in: sourceIds } }, select: point }),
  ]);
  const moves = matchVanishedVenues(vanished, current);
  let moved = 0;
  for (const [fromId, toId] of moves) moved += await relinkVenue(fromId, toId);
  const gone = vanished.filter((v) => v.active).map((v) => v.id);
  if (gone.length) await prisma.venue.updateMany({ where: { id: { in: gone } }, data: { active: false } });
  console.log(
    `Venues: ${records.length} upserted, ${gone.length} deactivated; ${moves.size} vanished have a same-named ` +
      `venue within ${RELINK_MAX_METERS} m, ${moved} rows of people's activity moved to it.`
  );
}

// Moves everything people did with one venue to another, in one transaction.
// Where someone already has the same kind of row on the new venue (a save,
// dismissal or tag), that one stays and the duplicate goes; for two ratings,
// the newer wins. Plans, reports, group pick options and events just move.
// Returns the number of rows moved or merged (0 once nothing is left).
async function relinkVenue(fromId: string, toId: string): Promise<number> {
  const results = await prisma.$transaction([
    prisma.$executeRaw`UPDATE "saves" s SET "venue_id" = ${toId} WHERE s."venue_id" = ${fromId}
      AND NOT EXISTS (SELECT 1 FROM "saves" t WHERE t."user_id" = s."user_id" AND t."venue_id" = ${toId})`,
    prisma.$executeRaw`DELETE FROM "saves" WHERE "venue_id" = ${fromId}`,
    prisma.$executeRaw`DELETE FROM "ratings" t USING "ratings" s WHERE s."venue_id" = ${fromId} AND t."venue_id" = ${toId}
      AND t."user_id" = s."user_id" AND t."updated_at" < s."updated_at"`,
    prisma.$executeRaw`UPDATE "ratings" s SET "venue_id" = ${toId} WHERE s."venue_id" = ${fromId}
      AND NOT EXISTS (SELECT 1 FROM "ratings" t WHERE t."user_id" = s."user_id" AND t."venue_id" = ${toId})`,
    prisma.$executeRaw`DELETE FROM "ratings" WHERE "venue_id" = ${fromId}`,
    prisma.$executeRaw`UPDATE "dismissals" s SET "venue_id" = ${toId} WHERE s."venue_id" = ${fromId}
      AND NOT EXISTS (SELECT 1 FROM "dismissals" t WHERE t."user_id" = s."user_id" AND t."venue_id" = ${toId})`,
    prisma.$executeRaw`DELETE FROM "dismissals" WHERE "venue_id" = ${fromId}`,
    prisma.$executeRaw`UPDATE "venue_tags" s SET "venue_id" = ${toId} WHERE s."venue_id" = ${fromId}
      AND NOT EXISTS (SELECT 1 FROM "venue_tags" t WHERE t."user_id" = s."user_id" AND t."venue_id" = ${toId} AND t."tag" = s."tag")`,
    prisma.$executeRaw`DELETE FROM "venue_tags" WHERE "venue_id" = ${fromId}`,
    prisma.plan.updateMany({ where: { venueId: fromId }, data: { venueId: toId } }),
    prisma.venueReport.updateMany({ where: { venueId: fromId }, data: { venueId: toId } }),
    prisma.groupPickOption.updateMany({ where: { venueId: fromId }, data: { venueId: toId } }),
    prisma.groupPick.updateMany({ where: { lockedVenueId: fromId }, data: { lockedVenueId: toId } }),
    prisma.$executeRaw`UPDATE "group_picks" SET "swapped_venue_ids" = array_replace("swapped_venue_ids", ${fromId}, ${toId})
      WHERE ${fromId} = ANY("swapped_venue_ids")`,
    prisma.event.updateMany({ where: { venueId: fromId }, data: { venueId: toId } }),
  ]);
  return results.reduce<number>((n, r) => n + (typeof r === 'number' ? r : r.count), 0);
}

// ---------------------------------------------------------------------------
// Demo world
// ---------------------------------------------------------------------------

// Deterministic randomness so the demo world is the same on every machine.
function rng(seed: number) {
  let s = seed >>> 0;
  return () => {
    s = (s + 0x6d2b79f5) >>> 0;
    let t = s;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

interface Persona {
  key: string;
  firstName: string;
  lastName: string;
  vibes: string[];
  hoods: string[];
  likes: (v: { category: string; features: string[] }) => boolean;
  private?: boolean;
}

const archetypes: Record<string, Pick<Persona, 'vibes' | 'likes'>> = {
  cocktails: {
    vibes: ['cocktails', 'wine', 'late_night'],
    likes: (v) => ['cocktail_bar', 'wine_bar', 'bar'].includes(v.category),
  },
  dives: {
    vibes: ['dive', 'games', 'late_night'],
    likes: (v) => ['dive_bar', 'pub', 'bar'].includes(v.category) || v.features.includes('games'),
  },
  dancing: {
    vibes: ['dancing', 'live_music', 'late_night'],
    likes: (v) => ['nightclub', 'music_venue', 'karaoke'].includes(v.category) || v.features.includes('late_night'),
  },
  beer: {
    vibes: ['beer', 'outdoor', 'pub'],
    likes: (v) => ['brewery', 'beer_bar', 'beer_garden', 'pub'].includes(v.category) || v.features.includes('outdoor'),
  },
};

const DOWNTOWN = ['East Village', 'Lower East Side', 'Alphabet City', 'West Village', 'Greenwich Village', 'NoHo'];
const BROOKLYN = ['Williamsburg', 'Bushwick', 'Greenpoint', 'East Williamsburg'];

const named: Persona[] = [
  { key: 'maya', firstName: 'Maya', lastName: 'Demo', ...archetypes.cocktails, hoods: DOWNTOWN },
  { key: 'sam', firstName: 'Sam', lastName: 'Demo', ...archetypes.dives, hoods: [...DOWNTOWN, 'Bushwick'] },
  { key: 'jordan', firstName: 'Jordan', lastName: 'Demo', ...archetypes.dancing, hoods: BROOKLYN },
  { key: 'priya', firstName: 'Priya', lastName: 'Demo', ...archetypes.beer, hoods: ['Greenpoint', 'Williamsburg', 'Park Slope'] },
  { key: 'leo', firstName: 'Leo', lastName: 'Demo', ...archetypes.cocktails, hoods: DOWNTOWN, private: true },
  { key: 'ava', firstName: 'Ava', lastName: 'Demo', ...archetypes.dancing, hoods: DOWNTOWN },
  { key: 'noah', firstName: 'Noah', lastName: 'Demo', ...archetypes.beer, hoods: BROOKLYN },
  { key: 'zoe', firstName: 'Zoe', lastName: 'Demo', ...archetypes.cocktails, hoods: DOWNTOWN },
  { key: 'eli', firstName: 'Eli', lastName: 'Demo', ...archetypes.dives, hoods: DOWNTOWN },
  { key: 'nina', firstName: 'Nina', lastName: 'Demo', ...archetypes.dancing, hoods: BROOKLYN },
  { key: 'theo', firstName: 'Theo', lastName: 'Demo', ...archetypes.beer, hoods: BROOKLYN },
  { key: 'ivy', firstName: 'Ivy', lastName: 'Demo', ...archetypes.cocktails, hoods: DOWNTOWN },
];

async function seedDemo() {
  const rand = rng(20261218);
  const pick = <T,>(xs: T[]) => xs[Math.floor(rand() * xs.length)];
  const passwordHash = await hashPassword(DEMO_PASSWORD);

  // Start from a clean demo world (demo accounts only; cascades their activity).
  await prisma.user.deleteMany({ where: { handle: { startsWith: 'demo_' } } });

  const venues = await prisma.venue.findMany({
    where: { active: true },
    select: { id: true, category: true, features: true, neighborhood: true, weeklyHours: true },
  });

  let phone = 0;
  const makeUser = async (p: Persona) =>
    prisma.user.create({
      data: {
        phoneNumber: `+1555${String(phone++).padStart(7, '0')}`,
        passwordHash,
        handle: `demo_${p.key}`,
        firstName: p.firstName,
        lastName: p.lastName,
        birthDate: new Date('1998-06-15'),
        vibes: p.vibes,
        activityVisibility: p.private ? 'private' : 'friends',
        onboardedAt: new Date(),
      },
    });

  // "You": a cocktails-and-dives downtown person with a few ratings.
  const you = await makeUser({
    key: 'you',
    firstName: 'Alex',
    lastName: 'Demo',
    vibes: ['cocktails', 'dive', 'live_music'],
    hoods: DOWNTOWN,
    likes: () => true,
  });

  const users = new Map<string, string>();
  for (const p of named) users.set(p.key, (await makeUser(p)).id);

  // 40 background people: the city's anonymous taste, for popularity and
  // "fans of X love it too". Not connected to you.
  const background: Persona[] = Array.from({ length: 40 }, (_, i) => {
    const a = pick(Object.keys(archetypes));
    return { key: `bg${i}`, firstName: `Person${i}`, lastName: 'Demo', ...archetypes[a], hoods: rand() < 0.5 ? DOWNTOWN : BROOKLYN };
  });
  for (const p of background) users.set(p.key, (await makeUser(p)).id);

  // A brand-new account: two vibes, no friends, no history. `npm run eval`
  // measures cold start with it (D-025). Made last, so the other demo phone
  // numbers stay the same.
  users.set('new', (await makeUser({ key: 'new', firstName: 'Nova', lastName: 'Demo', vibes: ['cocktails', 'wine'], hoods: DOWNTOWN, likes: () => false })).id);

  // Activity: each persona rates and saves places in their neighborhoods that
  // fit their archetype, mostly loved/liked, sometimes meh.
  const now = Date.now();
  const daysAgo = (d: number) => new Date(now - d * 86_400_000);
  for (const p of [...named, ...background]) {
    const uid = users.get(p.key)!;
    const pool = venues.filter((v) => v.neighborhood && p.hoods.includes(v.neighborhood) && p.likes(v));
    const shuffled = pool.sort(() => rand() - 0.5);
    const rated = shuffled.slice(0, 8 + Math.floor(rand() * 12));
    const saved = shuffled.slice(rated.length, rated.length + 3 + Math.floor(rand() * 6));
    await prisma.rating.createMany({
      data: rated.map((v) => {
        const r = rand();
        const value: RatingValue = r < 0.5 ? 'loved' : r < 0.85 ? 'liked' : 'meh';
        return { userId: uid, venueId: v.id, value, createdAt: daysAgo(rand() * 300), updatedAt: daysAgo(rand() * 300) };
      }),
    });
    await prisma.save.createMany({ data: saved.map((v) => ({ userId: uid, venueId: v.id, createdAt: daysAgo(rand() * 120) })) });
  }

  // Your own history: a handful of downtown ratings and saves.
  const yours = venues
    .filter((v) => v.neighborhood && DOWNTOWN.includes(v.neighborhood) && ['cocktail_bar', 'bar', 'dive_bar', 'music_venue'].includes(v.category))
    .sort(() => rand() - 0.5);
  await prisma.rating.createMany({
    data: yours.slice(0, 6).map((v, i) => ({ userId: you.id, venueId: v.id, value: i < 4 ? 'loved' : 'liked' })),
  });
  await prisma.save.createMany({ data: yours.slice(6, 10).map((v) => ({ userId: you.id, venueId: v.id })) });

  // The graph around you.
  const friend = (a: string, b: string, status: 'accepted' | 'pending' = 'accepted') =>
    prisma.friendship.create({ data: { requesterId: a, addresseeId: b, status } });
  for (const k of ['maya', 'sam', 'jordan', 'priya', 'leo']) await friend(you.id, users.get(k)!);
  await friend(users.get('ava')!, you.id, 'pending'); // a request waiting for you
  await friend(you.id, users.get('noah')!, 'pending'); // one you sent
  await friend(users.get('maya')!, users.get('zoe')!); // friends of friends
  await friend(users.get('sam')!, users.get('eli')!);
  await friend(users.get('jordan')!, users.get('nina')!);
  await friend(users.get('priya')!, users.get('theo')!);
  await friend(users.get('maya')!, users.get('ivy')!);
  await friend(users.get('zoe')!, users.get('eli')!);
  await prisma.block.create({ data: { blockerId: you.id, blockedId: users.get('ivy')! } });

  // Tonight: two friends have plans.
  const expiresAt = endOfNight(new Date());
  const openTonight = (hood: string[], cats: string[]) =>
    venues.find((v) => v.neighborhood && hood.includes(v.neighborhood) && cats.includes(v.category) && v.weeklyHours);
  const mayaSpot = openTonight(['East Village', 'Alphabet City'], ['cocktail_bar', 'bar']);
  const samSpot = openTonight(['Lower East Side'], ['bar', 'dive_bar', 'pub']);
  if (mayaSpot) await prisma.plan.create({ data: { userId: users.get('maya')!, venueId: mayaSpot.id, startsAt: new Date(), expiresAt } });
  if (samSpot) await prisma.plan.create({ data: { userId: users.get('sam')!, venueId: samSpot.id, startsAt: new Date(), expiresAt } });

  console.log(`Demo world: ${users.size + 1} people. Log in as +15550000000 / ${DEMO_PASSWORD}`);
}

async function main() {
  await seedVenues();
  if (process.argv.includes('--demo')) {
    if (process.env.NODE_ENV === 'production') throw new Error('Refusing to seed demo data in production');
    await seedDemo();
  }
}

main()
  .catch((e) => {
    console.error(e);
    process.exit(1);
  })
  .finally(() => prisma.$disconnect());
