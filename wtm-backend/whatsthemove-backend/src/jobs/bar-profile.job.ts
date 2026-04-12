import prisma from '../utils/prisma.util';
import {
  DEMO_FIELDS,
  DemoField,
  RANK_WEIGHTS,
} from '../constants/recommendation';
import { PREFERENCE_QUESTION_IDS } from '../constants/preferences';
import { ageBucket } from './affinity-matrix.job';
import { invalidateBarProfileCache } from '../services/bar-profile.service';

// ============================================================================
// Bar Profile Builder (spec §5.2 – §5.6)
//
// For every venue that has at least one `FavoriteBar` entry, builds two
// weighted distributions from the fans who ranked it in their top 5:
//
//   preferenceDistribution[qid][answer]  = rank-weighted fraction of fans
//                                          who chose `answer` on Q`qid`
//   demographicDistribution[field][val]  = rank-weighted fraction of fans
//                                          whose `field` equals `val`
//
// Each row (per question, per demographic field) is normalized independently
// using the total rank weight of fans that contributed to that row — i.e.
// fans missing a preference field don't shrink the distribution's other
// rows to zero, they're just absent from that specific row's denominator.
//
// Venues that no longer have any fans have their profile row deleted, so
// the table stays in sync with the current favorite graph.
// ============================================================================

export interface BarProfileData {
  venueId: string;
  // qid → { answer → probability }. May be empty if none of the fans had
  // preferences set. Always keyed by the canonical q1..q10 ids at least when
  // prefs exist.
  preferenceDistribution: Record<string, Record<string, number>>;
  // field → { value → probability }. Same shape contract.
  demographicDistribution: Record<string, Record<string, number>>;
  fanCount: number;
}

type FavoriteRow = {
  venueId: string;
  userId: string;
  rank: number;
  user: {
    id: string;
    age: number;
    college: string | null;
    highSchool: string | null;
    employer: string | null;
    neighborhood: string | null;
    preferences: { responses: unknown } | null;
  };
};

function extractDemo(user: FavoriteRow['user']): Record<DemoField, string | null> {
  return {
    ageBucket: ageBucket(user.age),
    university: user.college || null,
    highSchool: user.highSchool || null,
    employer: user.employer || null,
    neighborhood: user.neighborhood || null,
  };
}

function buildOneProfile(favorites: FavoriteRow[]): BarProfileData {
  // Per-question accumulators
  const prefCounts: Record<string, Record<string, number>> = {};
  const prefTotals: Record<string, number> = {};
  // Per-field accumulators
  const demoCounts: Record<string, Record<string, number>> = {};
  const demoTotals: Record<string, number> = {};
  const uniqueFans = new Set<string>();

  for (const fav of favorites) {
    uniqueFans.add(fav.userId);
    const rw = RANK_WEIGHTS[fav.rank - 1] ?? 0;
    if (rw === 0) continue;

    // Preferences — only contribute if the user has responses saved.
    const responses = (fav.user.preferences?.responses ?? null) as
      | Record<string, string>
      | null;
    if (responses) {
      for (const qid of PREFERENCE_QUESTION_IDS) {
        const ans = responses[qid];
        if (typeof ans !== 'string') continue;
        if (!prefCounts[qid]) prefCounts[qid] = {};
        prefCounts[qid][ans] = (prefCounts[qid][ans] || 0) + rw;
        prefTotals[qid] = (prefTotals[qid] || 0) + rw;
      }
    }

    // Demographics — skip nulls so a fan missing `employer` doesn't penalize
    // the `university` row.
    const demo = extractDemo(fav.user);
    for (const field of DEMO_FIELDS) {
      const val = demo[field];
      if (!val) continue;
      if (!demoCounts[field]) demoCounts[field] = {};
      demoCounts[field][val] = (demoCounts[field][val] || 0) + rw;
      demoTotals[field] = (demoTotals[field] || 0) + rw;
    }
  }

  const preferenceDistribution: Record<string, Record<string, number>> = {};
  for (const qid of PREFERENCE_QUESTION_IDS) {
    const total = prefTotals[qid] || 0;
    if (total === 0) continue;
    const row: Record<string, number> = {};
    for (const [ans, w] of Object.entries(prefCounts[qid] || {})) {
      row[ans] = w / total;
    }
    preferenceDistribution[qid] = row;
  }

  const demographicDistribution: Record<string, Record<string, number>> = {};
  for (const field of DEMO_FIELDS) {
    const total = demoTotals[field] || 0;
    if (total === 0) continue;
    const row: Record<string, number> = {};
    for (const [val, w] of Object.entries(demoCounts[field] || {})) {
      row[val] = w / total;
    }
    demographicDistribution[field] = row;
  }

  return {
    venueId: favorites[0].venueId,
    preferenceDistribution,
    demographicDistribution,
    fanCount: uniqueFans.size,
  };
}

export async function buildBarProfiles(): Promise<BarProfileData[]> {
  // Single query pulls every favorite plus the minimum user fields we need
  // — including the 1:1 `preferences` relation so we don't N+1 on responses.
  const favorites = (await prisma.favoriteBar.findMany({
    include: {
      user: {
        select: {
          id: true,
          age: true,
          college: true,
          highSchool: true,
          employer: true,
          neighborhood: true,
          preferences: { select: { responses: true } },
        },
      },
    },
  })) as unknown as FavoriteRow[];

  console.log(`[bar-profile] loaded ${favorites.length} favorite-bar entries`);

  // Group by venueId.
  const byVenue = new Map<string, FavoriteRow[]>();
  for (const fav of favorites) {
    const bucket = byVenue.get(fav.venueId);
    if (bucket) bucket.push(fav);
    else byVenue.set(fav.venueId, [fav]);
  }

  const results: BarProfileData[] = [];
  for (const [venueId, group] of byVenue.entries()) {
    const profile = buildOneProfile(group);
    await prisma.barProfile.upsert({
      where: { venueId },
      create: {
        venueId,
        preferenceDistribution: profile.preferenceDistribution as unknown as object,
        demographicDistribution: profile.demographicDistribution as unknown as object,
        fanCount: profile.fanCount,
      },
      update: {
        preferenceDistribution: profile.preferenceDistribution as unknown as object,
        demographicDistribution: profile.demographicDistribution as unknown as object,
        fanCount: profile.fanCount,
        computedAt: new Date(),
      },
    });
    results.push(profile);
  }

  // Drop profiles for venues that no longer have any fans — keeps the table
  // reflecting the current favorite graph.
  const liveVenueIds = [...byVenue.keys()];
  const dropped = await prisma.barProfile.deleteMany({
    where: liveVenueIds.length > 0
      ? { venueId: { notIn: liveVenueIds } }
      : {},
  });
  if (dropped.count > 0) {
    console.log(`[bar-profile] dropped ${dropped.count} stale profiles`);
  }

  console.log(
    `[bar-profile] built ${results.length} profiles (total fans: ${
      new Set(favorites.map((f) => f.userId)).size
    })`
  );

  // Service's in-memory cache is now stale.
  invalidateBarProfileCache();

  return results;
}

// ============================================================================
// Scheduler — same cadence as the affinity matrix job.
// ============================================================================
const DAILY_MS = 24 * 60 * 60 * 1000;

export function startBarProfileJob(intervalMs: number = DAILY_MS): NodeJS.Timeout {
  buildBarProfiles().catch((err) => {
    console.error('[bar-profile] initial build failed:', err);
  });
  return setInterval(() => {
    buildBarProfiles().catch((err) => {
      console.error('[bar-profile] scheduled build failed:', err);
    });
  }, intervalMs);
}

// ============================================================================
// CLI entrypoint: `npm run compute:bar-profiles`
// ============================================================================
if (require.main === module) {
  buildBarProfiles()
    .then(() => process.exit(0))
    .catch((err) => {
      console.error('[bar-profile] CLI build failed:', err);
      process.exit(1);
    });
}
