import prisma from '../utils/prisma.util';
import { DEMO_FIELDS, DemoField } from '../constants/recommendation';
import { AffinityMatrixData, ageBucket } from '../jobs/affinity-matrix.job';

// ============================================================================
// Crowd Affinity scoring service (spec §4.3, §4.4)
//
// Reads the precomputed affinity matrices from the DB into an in-memory
// cache, exposes a pairwise-affinity helper, and rolls it up into a per-venue
// S_crowd score using a presence snapshot.
//
// Cache is invalidated automatically whenever the affinity builder finishes
// — call `invalidateAffinityCache()` from the job after each rebuild. It's
// also safe to force a reload via `loadAffinityMatrices(true)`.
// ============================================================================

export interface UserDemoProfile {
  userId: string;
  ageBucket: string | null;
  university: string | null;
  highSchool: string | null;
  employer: string | null;
  neighborhood: string | null;
}

type MatrixMap = Map<DemoField, AffinityMatrixData>;

let cache: MatrixMap | null = null;

export async function loadAffinityMatrices(force = false): Promise<MatrixMap> {
  if (cache && !force) return cache;
  const rows = await prisma.affinityMatrix.findMany();
  const next: MatrixMap = new Map();
  for (const row of rows) {
    // `data` is typed as `JsonValue` but we wrote `AffinityMatrixData` to it.
    next.set(row.field as DemoField, row.data as unknown as AffinityMatrixData);
  }
  cache = next;
  return cache;
}

export function invalidateAffinityCache(): void {
  cache = null;
}

// ---------------------------------------------------------------------------
// User profile helpers
// ---------------------------------------------------------------------------

export function toUserDemoProfile(u: {
  id: string;
  age: number;
  college: string | null;
  highSchool: string | null;
  employer: string | null;
  neighborhood: string | null;
}): UserDemoProfile {
  return {
    userId: u.id,
    ageBucket: ageBucket(u.age),
    university: u.college || null,
    highSchool: u.highSchool || null,
    employer: u.employer || null,
    neighborhood: u.neighborhood || null,
  };
}

export async function loadUserDemoProfiles(userIds: string[]): Promise<Map<string, UserDemoProfile>> {
  if (userIds.length === 0) return new Map();
  const users = await prisma.user.findMany({
    where: { id: { in: userIds } },
    select: {
      id: true, age: true, college: true,
      highSchool: true, employer: true, neighborhood: true,
    },
  });
  const out = new Map<string, UserDemoProfile>();
  for (const u of users) out.set(u.id, toUserDemoProfile(u));
  return out;
}

// ---------------------------------------------------------------------------
// Matrix lookup
// ---------------------------------------------------------------------------
//
// Returns M_f[x][y] or null when the field has no data at all (empty matrix
// → skip this field in the pairwise average). If x is a novel value not in
// the matrix, returns a uniform 1/|values| — same shape as the sparse-row
// fallback baked in at build time.
function mfLookup(matrix: AffinityMatrixData, x: string, y: string): number | null {
  if (!matrix || matrix.values.length === 0) return null;
  const row = matrix.rows[x];
  if (!row) return 1 / matrix.values.length;
  return row[y] ?? 0;
}

// ---------------------------------------------------------------------------
// Pairwise affinity (spec §4.3)
//
//   affinity(U, V) = (1/|F|) × Σ M_f[U.f][V.f]
//
// "|F|" in spec is the total number of demographic fields, but we average
// only over fields where *both* users have a non-null value — otherwise a
// user with missing fields gets unfairly penalized to zero. Returns 0 when
// no fields overlap at all (the caller weights by crowd size anyway).
// ---------------------------------------------------------------------------
export function pairwiseAffinity(
  u: UserDemoProfile,
  v: UserDemoProfile,
  matrices: MatrixMap
): { affinity: number; fieldsUsed: number } {
  let sum = 0;
  let count = 0;
  for (const field of DEMO_FIELDS) {
    const uv = u[field];
    const vv = v[field];
    if (!uv || !vv) continue;
    const matrix = matrices.get(field);
    if (!matrix) continue;
    const m = mfLookup(matrix, uv, vv);
    if (m === null) continue;
    sum += m;
    count += 1;
  }
  if (count === 0) return { affinity: 0, fieldsUsed: 0 };
  return { affinity: sum / count, fieldsUsed: count };
}

// ---------------------------------------------------------------------------
// Crowd score (spec §4.4)
//
//   S_crowd(U, B) = (1/|P(B)|) × Σ affinity(U, p) for p ∈ P(B), p ≠ U
//
// If |P(B)| = 0 → 0. Takes a venueId → userIds[] map (the same presence
// snapshot shape computeSocialScore uses) so callers can build both scores
// from one presence query.
// ---------------------------------------------------------------------------
export async function computeCrowdScore(
  userId: string,
  barPresence: Map<string, string[]>,
  matrices?: MatrixMap
): Promise<Map<string, number>> {
  const ms = matrices ?? (await loadAffinityMatrices());

  const userRow = await prisma.user.findUnique({
    where: { id: userId },
    select: {
      id: true, age: true, college: true,
      highSchool: true, employer: true, neighborhood: true,
    },
  });
  if (!userRow) return new Map();
  const userProfile = toUserDemoProfile(userRow);

  // Collect every unique peer across all venues so we can batch one user query.
  const peerIds = new Set<string>();
  for (const users of barPresence.values()) {
    for (const p of users) if (p !== userId) peerIds.add(p);
  }
  const peerProfiles = await loadUserDemoProfiles([...peerIds]);

  const result = new Map<string, number>();
  for (const [venueId, users] of barPresence.entries()) {
    let sum = 0;
    let n = 0;
    for (const p of users) {
      if (p === userId) continue;
      const peer = peerProfiles.get(p);
      if (!peer) continue;
      const { affinity } = pairwiseAffinity(userProfile, peer, ms);
      sum += affinity;
      n += 1;
    }
    result.set(venueId, n === 0 ? 0 : sum / n);
  }

  return result;
}

// ---------------------------------------------------------------------------
// Debug helper: returns the full pairwise breakdown for a user across every
// venue in the presence snapshot. Used by /api/debug/crowd-score.
// ---------------------------------------------------------------------------
export async function computeCrowdScoreDebug(
  userId: string,
  barPresence: Map<string, string[]>
): Promise<
  Map<
    string,
    {
      sCrowd: number;
      pairwise: Array<{ peerId: string; affinity: number; fieldsUsed: number }>;
    }
  >
> {
  const ms = await loadAffinityMatrices();
  const userRow = await prisma.user.findUnique({
    where: { id: userId },
    select: {
      id: true, age: true, college: true,
      highSchool: true, employer: true, neighborhood: true,
    },
  });
  const result = new Map<string, { sCrowd: number; pairwise: Array<{ peerId: string; affinity: number; fieldsUsed: number }> }>();
  if (!userRow) return result;
  const userProfile = toUserDemoProfile(userRow);

  const peerIds = new Set<string>();
  for (const users of barPresence.values()) {
    for (const p of users) if (p !== userId) peerIds.add(p);
  }
  const peerProfiles = await loadUserDemoProfiles([...peerIds]);

  for (const [venueId, users] of barPresence.entries()) {
    const pairwise: Array<{ peerId: string; affinity: number; fieldsUsed: number }> = [];
    let sum = 0;
    let n = 0;
    for (const p of users) {
      if (p === userId) continue;
      const peer = peerProfiles.get(p);
      if (!peer) continue;
      const { affinity, fieldsUsed } = pairwiseAffinity(userProfile, peer, ms);
      pairwise.push({ peerId: p, affinity, fieldsUsed });
      sum += affinity;
      n += 1;
    }
    result.set(venueId, { sCrowd: n === 0 ? 0 : sum / n, pairwise });
  }
  return result;
}
