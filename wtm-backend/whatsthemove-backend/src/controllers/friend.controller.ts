// Friend requests and the friend list.
//
// Semantics (docs/ARCHITECTURE.md, "Social graph"): one Friendship row per
// pair; pending until the addressee accepts. Declining, cancelling and
// removing all delete the row, so nobody is told they were declined. If you
// request someone who already requested you, you become friends.
//
// "One row per pair" is enforced by the database: a unique index on the
// unordered pair (LEAST/GREATEST of the two ids, migration
// friendship_unordered_pair_unique), so simultaneous requests either way
// can't create two rows. The loser of such a race is answered from the row
// that won, which makes sending a request idempotent.

import { Friendship } from '@prisma/client';
import { Request, Response } from 'express';
import prisma, { uniqueViolationTarget } from '../utils/prisma.util';
import { fail, handler, isUuid, paramId, requireUserId } from '../utils/http.util';
import { getBlockedIds, isBlockedEitherWay, mutualFriends } from '../services/social-graph.service';
import { personSelect } from './user.controller';

export const getFriends = handler('Get friends', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const blocked = await getBlockedIds(userId);
  const rows = await prisma.friendship.findMany({
    where: { OR: [{ requesterId: userId }, { addresseeId: userId }] },
    orderBy: { updatedAt: 'desc' },
    select: {
      id: true,
      status: true,
      requesterId: true,
      createdAt: true,
      requester: { select: personSelect },
      addressee: { select: personSelect },
    },
  });
  const visible = rows.filter((r) => !blocked.has(r.requester.id === userId ? r.addressee.id : r.requester.id));
  const others = visible.map((r) => (r.requesterId === userId ? r.addressee : r.requester));
  const mutuals = await mutualFriends(userId, others.map((o) => o.id));

  const entry = (r: (typeof visible)[number]) => {
    const other = r.requesterId === userId ? r.addressee : r.requester;
    return { friendshipId: r.id, user: other, mutualCount: mutuals.get(other.id)?.length ?? 0, since: r.createdAt };
  };
  res.json({
    friends: visible.filter((r) => r.status === 'accepted').map(entry).sort((a, b) => a.user.firstName.localeCompare(b.user.firstName)),
    incoming: visible.filter((r) => r.status === 'pending' && r.requesterId !== userId).map(entry),
    outgoing: visible.filter((r) => r.status === 'pending' && r.requesterId === userId).map(entry),
  });
});

const findPair = (a: string, b: string) =>
  prisma.friendship.findFirst({
    where: {
      OR: [
        { requesterId: a, addresseeId: b },
        { requesterId: b, addresseeId: a },
      ],
    },
  });

// A request when there's already a row between the two of you.
async function answerFromExisting(userId: string, existing: Friendship) {
  if (existing.status === 'accepted') return { friendshipId: existing.id, status: 'accepted' };
  if (existing.requesterId === userId) return { friendshipId: existing.id, status: 'pending' };
  // They asked first: requesting back accepts.
  return { friendshipId: existing.id, status: await acceptPending(existing.id) };
}

// pending -> accepted, safe against a concurrent accept or cancel.
async function acceptPending(id: string): Promise<'accepted'> {
  const { count } = await prisma.friendship.updateMany({ where: { id, status: 'pending' }, data: { status: 'accepted' } });
  if (!count) {
    const now = await prisma.friendship.findUnique({ where: { id }, select: { status: true } });
    if (now?.status !== 'accepted') fail(409, 'REQUEST_CONFLICT', 'That request was just withdrawn.');
  }
  return 'accepted';
}

export const sendFriendRequest = handler('Send friend request', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const otherId = req.body?.userId;
  if (!isUuid(otherId)) fail(400, 'INVALID_USER', 'userId is required');
  if (otherId === userId) fail(400, 'SELF_REQUEST', "You can't add yourself");
  // A block either way looks like a missing user, so blocking can't be probed.
  const other = await prisma.user.findUnique({ where: { id: otherId }, select: { id: true } });
  if (!other || (await isBlockedEitherWay(userId, otherId))) fail(404, 'USER_NOT_FOUND', 'User not found');

  const existing = await findPair(userId, otherId);
  if (existing) return res.json(await answerFromExisting(userId, existing));
  try {
    const f = await prisma.friendship.create({ data: { requesterId: userId, addresseeId: otherId, status: 'pending' } });
    return res.status(201).json({ friendshipId: f.id, status: f.status });
  } catch (error) {
    if (uniqueViolationTarget(error) === null) throw error;
  }
  // Lost a race to the same request, or to theirs: answer from the row that won.
  const winner = await findPair(userId, otherId);
  if (!winner) fail(409, 'REQUEST_CONFLICT', 'That changed just now. Try again.');
  res.json(await answerFromExisting(userId, winner!));
});

export const acceptFriendRequest = handler('Accept friend request', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const id = paramId(req);
  const f = await prisma.friendship.findUnique({ where: { id } });
  if (!f || f.addresseeId !== userId) fail(404, 'REQUEST_NOT_FOUND', 'Request not found');
  res.json({ friendshipId: id, status: await acceptPending(id) });
});

// Decline (addressee), cancel (requester) or unfriend (either).
export const deleteFriendship = handler('Delete friendship', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const id = paramId(req);
  const f = await prisma.friendship.findUnique({ where: { id } });
  if (!f || (f.requesterId !== userId && f.addresseeId !== userId)) fail(404, 'FRIENDSHIP_NOT_FOUND', 'Not found');
  // deleteMany: a double tap (or the other person) may have removed it already.
  await prisma.friendship.deleteMany({ where: { id } });
  res.status(204).end();
});
