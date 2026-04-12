import prisma from '../utils/prisma.util';
import { DEGREE_WEIGHTS, TAU } from '../constants/recommendation';
import { getFriendTiers } from './friend-tier-cache';

// ============================================================================
// Friend-tier computation (spec §3.5)
//
// Three batched Prisma queries — one per tier — instead of per-user lookups.
// Each tier is "the set of users exactly N edges away from userId via
// accepted friendship edges", with closer tiers subtracted so a user only
// belongs to their nearest tier.
//
// Worst case O(friends^3) by degree, but bounded in practice because social
// graphs fan out quickly and we re-use cached results (see friend-tier-cache).
// ============================================================================

export interface FriendTiers {
  tier1: Set<string>;
  tier2: Set<string>;
  tier3: Set<string>;
  computedAt: Date;
}

type FriendshipEdge = { requesterId: string; addresseeId: string };

async function fetchAcceptedEdges(anchorIds: string[]): Promise<FriendshipEdge[]> {
  if (anchorIds.length === 0) return [];
  return prisma.friendship.findMany({
    where: {
      status: 'accepted',
      OR: [
        { requesterId: { in: anchorIds } },
        { addresseeId: { in: anchorIds } },
      ],
    },
    select: { requesterId: true, addresseeId: true },
  });
}

export async function computeFriendTiers(userId: string): Promise<FriendTiers> {
  // ---- Tier 1: direct accepted friendships involving userId ----
  const tier1Edges = await fetchAcceptedEdges([userId]);
  const tier1 = new Set<string>();
  for (const edge of tier1Edges) {
    const peer = edge.requesterId === userId ? edge.addresseeId : edge.requesterId;
    if (peer !== userId) tier1.add(peer);
  }

  // ---- Tier 2: friends of tier1, minus userId and tier1 ----
  const tier2 = new Set<string>();
  const tier2Edges = await fetchAcceptedEdges([...tier1]);
  for (const edge of tier2Edges) {
    // For each edge, the peer is whichever endpoint isn't already in tier1.
    // If *both* endpoints are in tier1, neither side belongs in tier2 —
    // they're just two tier1 users who happen to be friends with each other.
    const aInTier1 = tier1.has(edge.requesterId);
    const bInTier1 = tier1.has(edge.addresseeId);
    let candidate: string | null = null;
    if (aInTier1 && !bInTier1) candidate = edge.addresseeId;
    else if (!aInTier1 && bInTier1) candidate = edge.requesterId;
    if (candidate && candidate !== userId && !tier1.has(candidate)) {
      tier2.add(candidate);
    }
  }

  // ---- Tier 3: friends of tier2, minus userId, tier1, tier2 ----
  const tier3 = new Set<string>();
  const tier3Edges = await fetchAcceptedEdges([...tier2]);
  for (const edge of tier3Edges) {
    const aInTier2 = tier2.has(edge.requesterId);
    const bInTier2 = tier2.has(edge.addresseeId);
    let candidate: string | null = null;
    if (aInTier2 && !bInTier2) candidate = edge.addresseeId;
    else if (!aInTier2 && bInTier2) candidate = edge.requesterId;
    if (
      candidate &&
      candidate !== userId &&
      !tier1.has(candidate) &&
      !tier2.has(candidate)
    ) {
      tier3.add(candidate);
    }
  }

  return { tier1, tier2, tier3, computedAt: new Date() };
}

// ============================================================================
// Social score (spec §3.3 + §3.4)
//
//   raw_social(U, B) = Σ w(d(U, p))  for all p ∈ P(B), p ≠ U
//   S_social(U, B)   = 1 − exp(−raw_social / TAU)
//
// Takes a venueId → userIds[] map (the "presence snapshot") and returns a
// venueId → normalized score map.
// ============================================================================

export async function computeSocialScore(
  userId: string,
  barPresence: Map<string, string[]>
): Promise<Map<string, number>> {
  const tiers = await getFriendTiers(userId);
  const [w1, w2, w3] = DEGREE_WEIGHTS;
  const result = new Map<string, number>();

  for (const [venueId, presentUsers] of barPresence.entries()) {
    let raw = 0;
    for (const p of presentUsers) {
      if (p === userId) continue;
      if (tiers.tier1.has(p)) raw += w1;
      else if (tiers.tier2.has(p)) raw += w2;
      else if (tiers.tier3.has(p)) raw += w3;
      // else distance > 3 → weight 0, skip
    }
    result.set(venueId, 1 - Math.exp(-raw / TAU));
  }

  return result;
}
