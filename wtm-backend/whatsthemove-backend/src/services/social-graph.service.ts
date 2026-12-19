// The social graph, with its privacy rules in one place.
//
// Connection semantics (see docs/ARCHITECTURE.md, "Social graph"):
// - friend: an accepted Friendship in either direction, with no block either way.
// - pending: a request in flight. Carries no signal and grants no visibility.
// - friend of friend (circle): two hops away, not a friend, not blocked either
//   way. Only ever used as anonymous counts above a threshold.
// - blocked: a Block row in either direction. Hidden from each other everywhere.
// - activity: a person's saves and ratings reach friends (and the circle
//   counts) only while their activityVisibility is "friends".

import prisma from '../utils/prisma.util';

export type Relationship = 'self' | 'friends' | 'request_sent' | 'request_received' | 'none' | 'blocked';

export async function getBlockedIds(userId: string): Promise<Set<string>> {
  const rows = await prisma.block.findMany({
    where: { OR: [{ blockerId: userId }, { blockedId: userId }] },
    select: { blockerId: true, blockedId: true },
  });
  return new Set(rows.map((r) => (r.blockerId === userId ? r.blockedId : r.blockerId)));
}

export async function isBlockedEitherWay(a: string, b: string): Promise<boolean> {
  const row = await prisma.block.findFirst({
    where: {
      OR: [
        { blockerId: a, blockedId: b },
        { blockerId: b, blockedId: a },
      ],
    },
    select: { blockerId: true },
  });
  return row !== null;
}

export async function getFriendIds(userId: string, blocked?: Set<string>): Promise<string[]> {
  const rows = await prisma.friendship.findMany({
    where: { status: 'accepted', OR: [{ requesterId: userId }, { addresseeId: userId }] },
    select: { requesterId: true, addresseeId: true },
  });
  const blockedIds = blocked ?? (await getBlockedIds(userId));
  return rows
    .map((r) => (r.requesterId === userId ? r.addresseeId : r.requesterId))
    .filter((id) => !blockedIds.has(id));
}

// Accepted friends of many people at once: Map<personId, friendIds[]>.
async function friendLists(userIds: string[]): Promise<Map<string, string[]>> {
  const out = new Map<string, string[]>(userIds.map((id) => [id, []]));
  if (!userIds.length) return out;
  const rows = await prisma.friendship.findMany({
    where: {
      status: 'accepted',
      OR: [{ requesterId: { in: userIds } }, { addresseeId: { in: userIds } }],
    },
    select: { requesterId: true, addresseeId: true },
  });
  for (const r of rows) {
    out.get(r.requesterId)?.push(r.addresseeId);
    out.get(r.addresseeId)?.push(r.requesterId);
  }
  return out;
}

// Of these people, the ones whose activity is visible to friends.
export async function withVisibleActivity(userIds: string[]): Promise<Set<string>> {
  if (!userIds.length) return new Set();
  const rows = await prisma.user.findMany({
    where: { id: { in: userIds }, activityVisibility: 'friends' },
    select: { id: true },
  });
  return new Set(rows.map((r) => r.id));
}

export interface ViewerGraph {
  friendIds: string[];
  // Friends whose saves and ratings the viewer may see and be influenced by.
  visibleFriendIds: Set<string>;
  // Friends of friends with visible activity (never friends, self or blocked).
  circleIds: Set<string>;
  blocked: Set<string>;
}

export async function getViewerGraph(userId: string): Promise<ViewerGraph> {
  const blocked = await getBlockedIds(userId);
  const friendIds = await getFriendIds(userId, blocked);
  const visibleFriendIds = await withVisibleActivity(friendIds);

  const friendSet = new Set(friendIds);
  const lists = await friendLists(friendIds);
  const twoHop = new Set<string>();
  for (const ids of lists.values()) {
    for (const id of ids) {
      if (id !== userId && !friendSet.has(id) && !blocked.has(id)) twoHop.add(id);
    }
  }
  // Someone a friend has blocked (or who blocked a friend) is still two hops
  // away through another friend, which is fine: the counts stay anonymous.
  const circleIds = await withVisibleActivity(Array.from(twoHop));
  return { friendIds, visibleFriendIds, circleIds, blocked };
}

export async function getRelationship(
  viewerId: string,
  otherId: string
): Promise<{ relationship: Relationship; friendshipId: string | null }> {
  if (viewerId === otherId) return { relationship: 'self', friendshipId: null };
  if (await isBlockedEitherWay(viewerId, otherId)) return { relationship: 'blocked', friendshipId: null };
  const f = await prisma.friendship.findFirst({
    where: {
      OR: [
        { requesterId: viewerId, addresseeId: otherId },
        { requesterId: otherId, addresseeId: viewerId },
      ],
    },
  });
  if (!f) return { relationship: 'none', friendshipId: null };
  if (f.status === 'accepted') return { relationship: 'friends', friendshipId: f.id };
  return {
    relationship: f.requesterId === viewerId ? 'request_sent' : 'request_received',
    friendshipId: f.id,
  };
}

// Mutual friends between the viewer and each of `others`. Only names the
// viewer's own friends, which the viewer already knows.
export async function mutualFriends(
  viewerId: string,
  others: string[]
): Promise<Map<string, string[]>> {
  const out = new Map<string, string[]>(others.map((id) => [id, []]));
  if (!others.length) return out;
  const blocked = await getBlockedIds(viewerId);
  const mine = new Set(await getFriendIds(viewerId, blocked));
  const lists = await friendLists(others);
  for (const [other, ids] of lists) {
    out.set(other, ids.filter((id) => mine.has(id) && id !== other));
  }
  return out;
}
