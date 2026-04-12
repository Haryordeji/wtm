import { computeFriendTiers, FriendTiers } from './social-graph.service';

// In-memory cache for friend tiers. Friendships change on the order of
// minutes, not seconds, so a 10-minute TTL is plenty. Backed up by explicit
// invalidation from friend.controller.ts after every mutation so the cache
// never serves a stale result after an edge flip the user just initiated.
//
// Single-process only — fine at MVP scale. Moving to a horizontally-scaled
// deploy means swapping this for Redis (same key/value shape).

const TTL_MS = 10 * 60 * 1000;
const cache = new Map<string, FriendTiers>();

export async function getFriendTiers(userId: string): Promise<FriendTiers> {
  const cached = cache.get(userId);
  if (cached && Date.now() - cached.computedAt.getTime() < TTL_MS) {
    return cached;
  }
  const fresh = await computeFriendTiers(userId);
  cache.set(userId, fresh);
  return fresh;
}

export function invalidateFriendTiers(userId: string): void {
  cache.delete(userId);
}

// Test/util: clears the entire cache. Only used by the cleanup-on-shutdown
// path and by integration tests that need a fresh slate between cases.
export function clearFriendTierCache(): void {
  cache.clear();
}
