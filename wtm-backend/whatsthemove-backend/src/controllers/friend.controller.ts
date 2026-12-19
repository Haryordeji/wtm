// Friend requests and the friend list.
//
// Semantics (docs/ARCHITECTURE.md, "Social graph"): one Friendship row per
// pair; pending until the addressee accepts. Declining, cancelling and
// removing all delete the row, so nobody is told they were declined. If you
// request someone who already requested you, you become friends.

import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';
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

export const sendFriendRequest = handler('Send friend request', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const otherId = req.body?.userId;
  if (!isUuid(otherId)) fail(400, 'INVALID_USER', 'userId is required');
  if (otherId === userId) fail(400, 'SELF_REQUEST', "You can't add yourself");
  // A block either way looks like a missing user, so blocking can't be probed.
  const other = await prisma.user.findUnique({ where: { id: otherId }, select: { id: true } });
  if (!other || (await isBlockedEitherWay(userId, otherId))) fail(404, 'USER_NOT_FOUND', 'User not found');

  const existing = await prisma.friendship.findFirst({
    where: {
      OR: [
        { requesterId: userId, addresseeId: otherId },
        { requesterId: otherId, addresseeId: userId },
      ],
    },
  });
  if (existing?.status === 'accepted') return res.json({ friendshipId: existing.id, status: 'accepted' });
  if (existing && existing.requesterId === userId) return res.json({ friendshipId: existing.id, status: 'pending' });
  if (existing) {
    // They asked first: requesting back accepts.
    const f = await prisma.friendship.update({ where: { id: existing.id }, data: { status: 'accepted' } });
    return res.json({ friendshipId: f.id, status: f.status });
  }
  const f = await prisma.friendship.create({ data: { requesterId: userId, addresseeId: otherId, status: 'pending' } });
  res.status(201).json({ friendshipId: f.id, status: f.status });
});

export const acceptFriendRequest = handler('Accept friend request', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const id = paramId(req);
  const f = await prisma.friendship.findUnique({ where: { id } });
  if (!f || f.addresseeId !== userId) fail(404, 'REQUEST_NOT_FOUND', 'Request not found');
  if (f!.status === 'accepted') return res.json({ friendshipId: f!.id, status: 'accepted' });
  const updated = await prisma.friendship.update({ where: { id }, data: { status: 'accepted' } });
  res.json({ friendshipId: updated.id, status: updated.status });
});

// Decline (addressee), cancel (requester) or unfriend (either).
export const deleteFriendship = handler('Delete friendship', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const id = paramId(req);
  const f = await prisma.friendship.findUnique({ where: { id } });
  if (!f || (f.requesterId !== userId && f.addresseeId !== userId)) fail(404, 'FRIENDSHIP_NOT_FOUND', 'Not found');
  await prisma.friendship.delete({ where: { id } });
  res.status(204).end();
});
