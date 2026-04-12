import prisma from '../utils/prisma.util';
import {
  BARFIT_DEMO_WEIGHT,
  BARFIT_PREF_WEIGHT,
  DEMO_FIELDS,
  DemoField,
  MIN_FANS_THRESHOLD,
} from '../constants/recommendation';
import { PREFERENCE_QUESTION_IDS } from '../constants/preferences';
import {
  loadAffinityMatrices,
  toUserDemoProfile,
  UserDemoProfile,
} from './crowd-affinity.service';
import { AffinityMatrixData } from '../jobs/affinity-matrix.job';
import { BarProfileData } from '../jobs/bar-profile.job';

// ============================================================================
// Bar Profile Match (S_barfit) scoring service (spec §5.4 – §5.7)
//
// Reads the precomputed BarProfile rows into a DB-backed in-memory cache,
// then combines preference similarity + demographic similarity for each
// requested venue:
//
//   S_barfit(U, B) = BARFIT_PREF_WEIGHT · pref_sim(U, B)
//                  + BARFIT_DEMO_WEIGHT · demo_sim(U, B)
//
// Cold bars (fanCount < MIN_FANS_THRESHOLD) short-circuit to the neutral
// fallback 0.5. Users without preferences or without any overlap on demo
// fields degrade gracefully via the same 0.5 neutral path per-axis.
// ============================================================================

type MatrixMap = Map<DemoField, AffinityMatrixData>;
type ProfileCache = Map<string, BarProfileData>;

let cache: ProfileCache | null = null;

export async function loadBarProfiles(force = false): Promise<ProfileCache> {
  if (cache && !force) return cache;
  const rows = await prisma.barProfile.findMany();
  const next: ProfileCache = new Map();
  for (const r of rows) {
    next.set(r.venueId, {
      venueId: r.venueId,
      preferenceDistribution: r.preferenceDistribution as unknown as Record<
        string,
        Record<string, number>
      >,
      demographicDistribution: r.demographicDistribution as unknown as Record<
        string,
        Record<string, number>
      >,
      fanCount: r.fanCount,
    });
  }
  cache = next;
  return cache;
}

export function invalidateBarProfileCache(): void {
  cache = null;
}

// ---------------------------------------------------------------------------
// Preference similarity (spec §5.4)
//
//   pref_sim(U, B) = (1/10) × Σ D_B(q, a_U)  for q = 1..10
//
// Always divides by the fixed 10 (spec), so users with a partial prefs dict
// are penalized proportionally — but validation requires all 10 anyway so
// partials shouldn't occur in practice. If the user has no prefs at all OR
// the bar has no preference distribution, return 0.5 neutral (§5.7 flavor).
// ---------------------------------------------------------------------------
export function preferenceSimilarity(
  userPrefs: Record<string, string> | null,
  barPrefDist: Record<string, Record<string, number>>
): number {
  if (!userPrefs) return 0.5;
  if (!barPrefDist || Object.keys(barPrefDist).length === 0) return 0.5;
  let sum = 0;
  for (const qid of PREFERENCE_QUESTION_IDS) {
    const ans = userPrefs[qid];
    if (!ans) continue;
    const row = barPrefDist[qid];
    if (!row) continue;
    sum += row[ans] ?? 0;
  }
  return sum / PREFERENCE_QUESTION_IDS.length;
}

// ---------------------------------------------------------------------------
// Demographic similarity (spec §5.5)
//
//   demo_sim(U, B) = (1/|F|) × Σ_f Σ_y D_B(f, y) · M_f[U.f][y]
//
// |F| is counted over fields where:
//   - user has a non-null value for f
//   - affinity matrix for f exists and is non-empty
//   - bar has a non-empty distribution for f
//
// If no field satisfies all three, returns 0.5 neutral (keeps cold/unknown
// users from getting dragged to 0 purely from missing data).
// ---------------------------------------------------------------------------
export function demographicSimilarity(
  user: UserDemoProfile,
  barDemoDist: Record<string, Record<string, number>>,
  matrices: MatrixMap
): { score: number; fieldsUsed: number } {
  if (!barDemoDist) return { score: 0.5, fieldsUsed: 0 };

  let sum = 0;
  let count = 0;
  for (const field of DEMO_FIELDS) {
    const userVal = user[field];
    if (!userVal) continue;
    const matrix = matrices.get(field);
    if (!matrix || matrix.values.length === 0) continue;
    const barDist = barDemoDist[field];
    if (!barDist || Object.keys(barDist).length === 0) continue;

    // Row lookup with novel-value fallback (matches crowd-affinity semantics).
    const row = matrix.rows[userVal];
    const uniformCell = 1 / matrix.values.length;

    let fieldSum = 0;
    for (const [y, pBy] of Object.entries(barDist)) {
      const m = row ? row[y] ?? 0 : uniformCell;
      fieldSum += pBy * m;
    }
    sum += fieldSum;
    count += 1;
  }
  if (count === 0) return { score: 0.5, fieldsUsed: 0 };
  return { score: sum / count, fieldsUsed: count };
}

// ---------------------------------------------------------------------------
// Combined bar-fit score
// ---------------------------------------------------------------------------

export interface BarFitBreakdown {
  venueId: string;
  sBarfit: number;
  prefSim: number;
  demoSim: number;
  fanCount: number;
  isCold: boolean;
  demoFieldsUsed: number;
}

async function loadUserProfileWithPrefs(userId: string): Promise<
  | {
      userProfile: UserDemoProfile;
      userPrefs: Record<string, string> | null;
    }
  | null
> {
  const user = await prisma.user.findUnique({
    where: { id: userId },
    select: {
      id: true,
      age: true,
      college: true,
      highSchool: true,
      employer: true,
      neighborhood: true,
      preferences: { select: { responses: true } },
    },
  });
  if (!user) return null;
  return {
    userProfile: toUserDemoProfile(user),
    userPrefs: (user.preferences?.responses ?? null) as Record<string, string> | null,
  };
}

/**
 * Compute S_barfit for a set of venues. If `venueIds` is omitted, scores
 * every venue currently in the BarProfile cache. Cold bars (fanCount <
 * MIN_FANS_THRESHOLD) and venues with no profile at all both return 0.5.
 */
export async function computeBarFitScore(
  userId: string,
  venueIds?: string[]
): Promise<Map<string, number>> {
  const result = new Map<string, number>();
  const userData = await loadUserProfileWithPrefs(userId);
  if (!userData) return result;

  const [matrices, profiles] = await Promise.all([
    loadAffinityMatrices(),
    loadBarProfiles(),
  ]);

  const targets = venueIds ?? [...profiles.keys()];
  for (const venueId of targets) {
    const profile = profiles.get(venueId);
    if (!profile || profile.fanCount < MIN_FANS_THRESHOLD) {
      result.set(venueId, 0.5);
      continue;
    }
    const prefSim = preferenceSimilarity(
      userData.userPrefs,
      profile.preferenceDistribution
    );
    const { score: demoSim } = demographicSimilarity(
      userData.userProfile,
      profile.demographicDistribution,
      matrices
    );
    result.set(
      venueId,
      BARFIT_PREF_WEIGHT * prefSim + BARFIT_DEMO_WEIGHT * demoSim
    );
  }
  return result;
}

/**
 * Debug variant — returns full per-venue breakdowns so the math is verifiable
 * from the /api/debug/barfit-score endpoint.
 */
export async function computeBarFitDebug(
  userId: string,
  venueIds?: string[]
): Promise<BarFitBreakdown[]> {
  const out: BarFitBreakdown[] = [];
  const userData = await loadUserProfileWithPrefs(userId);
  if (!userData) return out;

  const [matrices, profiles] = await Promise.all([
    loadAffinityMatrices(),
    loadBarProfiles(),
  ]);

  const targets = venueIds ?? [...profiles.keys()];
  for (const venueId of targets) {
    const profile = profiles.get(venueId);
    if (!profile) {
      out.push({
        venueId,
        sBarfit: 0.5,
        prefSim: 0.5,
        demoSim: 0.5,
        fanCount: 0,
        isCold: true,
        demoFieldsUsed: 0,
      });
      continue;
    }
    const isCold = profile.fanCount < MIN_FANS_THRESHOLD;
    if (isCold) {
      out.push({
        venueId,
        sBarfit: 0.5,
        prefSim: 0.5,
        demoSim: 0.5,
        fanCount: profile.fanCount,
        isCold: true,
        demoFieldsUsed: 0,
      });
      continue;
    }
    const prefSim = preferenceSimilarity(
      userData.userPrefs,
      profile.preferenceDistribution
    );
    const { score: demoSim, fieldsUsed } = demographicSimilarity(
      userData.userProfile,
      profile.demographicDistribution,
      matrices
    );
    out.push({
      venueId,
      sBarfit: BARFIT_PREF_WEIGHT * prefSim + BARFIT_DEMO_WEIGHT * demoSim,
      prefSim,
      demoSim,
      fanCount: profile.fanCount,
      isCold: false,
      demoFieldsUsed: fieldsUsed,
    });
  }
  return out;
}
