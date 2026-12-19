// You, other people, and blocking.

import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';
import { comparePassword } from '../utils/password.util';
import { bodyString, fail, handler, paramId, queryString, requireUserId } from '../utils/http.util';
import { isValidVibe, VIBES } from '../constants/taste';
import { RateLimiter } from '../utils/rate-limit.util';
import { getBlockedIds, getRelationship, isBlockedEitherWay, mutualFriends } from '../services/social-graph.service';
import { venueSummary, venueSummarySelect } from '../services/venue-view.service';
import { hoursStatus } from '../utils/hours.util';

export async function serializeMe(userId: string) {
  const u = await prisma.user.findUniqueOrThrow({
    where: { id: userId },
    select: {
      id: true,
      handle: true,
      firstName: true,
      lastName: true,
      vibes: true,
      activityVisibility: true,
      onboardedAt: true,
      createdAt: true,
      _count: { select: { saves: true, ratings: true } },
    },
  });
  return {
    id: u.id,
    handle: u.handle,
    firstName: u.firstName,
    lastName: u.lastName,
    vibes: u.vibes,
    activityVisibility: u.activityVisibility,
    onboarded: u.onboardedAt !== null,
    savedCount: u._count.saves,
    beenCount: u._count.ratings,
    createdAt: u.createdAt,
  };
}

// The minimum about another person: never phone, birth date or activity.
export const personSelect = { id: true, handle: true, firstName: true, lastName: true } as const;

export const getMe = handler('Get me', async (req: Request, res: Response) => {
  res.json({ user: await serializeMe(requireUserId(req)) });
});

export const updateMe = handler('Update me', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const body = req.body ?? {};
  const data: Record<string, unknown> = {};
  if (body.firstName !== undefined) data.firstName = bodyString(body, 'firstName', { min: 1, max: 40 });
  if (body.lastName !== undefined) data.lastName = bodyString(body, 'lastName', { min: 1, max: 40 });
  if (body.vibes !== undefined) {
    if (!Array.isArray(body.vibes) || !body.vibes.every(isValidVibe) || body.vibes.length > VIBES.length) {
      fail(400, 'INVALID_VIBES', 'vibes must be a list of known vibe keys');
    }
    data.vibes = Array.from(new Set(body.vibes as string[]));
  }
  if (body.activityVisibility !== undefined) {
    if (!['friends', 'private'].includes(body.activityVisibility)) {
      fail(400, 'INVALID_VISIBILITY', 'activityVisibility must be friends or private');
    }
    data.activityVisibility = body.activityVisibility;
  }
  if (body.onboarded === true) data.onboardedAt = new Date();
  await prisma.user.update({ where: { id: userId }, data });
  res.json({ user: await serializeMe(userId) });
});

// Password checks per account, so a stolen session can't be used to guess
// the password here (in memory, single server, D-002).
const deletePerUser = new RateLimiter(5, 15 * 60 * 1000);

// Deletes the account and, through cascades, everything that belongs to it:
// friendships, saves, ratings, plans, votes, events. Requires the password.
export const deleteMe = handler('Delete account', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  if (!deletePerUser.take(userId)) fail(429, 'TOO_MANY_ATTEMPTS', 'Too many attempts. Try again in a few minutes.');
  const password = bodyString(req.body, 'password')!;
  const user = await prisma.user.findUniqueOrThrow({ where: { id: userId }, select: { passwordHash: true } });
  if (!(await comparePassword(password, user.passwordHash))) fail(403, 'WRONG_PASSWORD', 'Wrong password');
  await prisma.user.delete({ where: { id: userId } });
  res.status(204).end();
});

// Your saved and been lists, newest first.
export const getMyLists = handler('Get lists', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const now = new Date();
  const [saves, ratings] = await Promise.all([
    prisma.save.findMany({ where: { userId }, orderBy: { createdAt: 'desc' }, select: { createdAt: true, venue: { select: venueSummarySelect } } }),
    prisma.rating.findMany({ where: { userId }, orderBy: { updatedAt: 'desc' }, select: { value: true, updatedAt: true, venue: { select: venueSummarySelect } } }),
  ]);
  res.json({
    saved: saves.map((s) => ({ venue: venueSummary(s.venue), hours: hoursStatus(s.venue.weeklyHours, now), savedAt: s.createdAt })),
    been: ratings.map((r) => ({ venue: venueSummary(r.venue), hours: hoursStatus(r.venue.weeklyHours, now), rating: r.value, ratedAt: r.updatedAt })),
  });
});

export const searchUsers = handler('Search users', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const q = queryString(req, 'q');
  if (!q || q.length < 2) return res.json({ users: [] });
  // Handles are stored lowercase; names match in any case. The term is
  // matched literally: in the ILIKE behind "contains", "%" and "_" would
  // otherwise be wildcards ("%%" listed everyone).
  const term = q.replace(/^@/, '').toLowerCase().replace(/[\\%_]/g, '\\$&');
  const blocked = await getBlockedIds(userId);
  const users = await prisma.user.findMany({
    where: {
      id: { notIn: [userId, ...blocked] },
      OR: [
        { handle: { contains: term, mode: 'insensitive' } },
        { firstName: { contains: term, mode: 'insensitive' } },
        { lastName: { contains: term, mode: 'insensitive' } },
      ],
    },
    select: personSelect,
    take: 20,
    orderBy: { handle: 'asc' },
  });
  const ids = users.map((u) => u.id);
  const [mutuals, friendships] = await Promise.all([
    mutualFriends(userId, ids),
    prisma.friendship.findMany({
      where: {
        OR: [
          { requesterId: userId, addresseeId: { in: ids } },
          { addresseeId: userId, requesterId: { in: ids } },
        ],
      },
    }),
  ]);
  const relation = (otherId: string) => {
    const f = friendships.find((x) => x.requesterId === otherId || x.addresseeId === otherId);
    if (!f) return { relationship: 'none', friendshipId: null };
    if (f.status === 'accepted') return { relationship: 'friends', friendshipId: f.id };
    return { relationship: f.requesterId === userId ? 'request_sent' : 'request_received', friendshipId: f.id };
  };
  res.json({
    users: users.map((u) => ({ ...u, ...relation(u.id), mutualCount: mutuals.get(u.id)?.length ?? 0 })),
  });
});

// Someone's profile. Blocked either way reads as not found. Their activity
// (loved and saved places) is shown only to friends, and only if they share it.
export const getUser = handler('Get user', async (req: Request, res: Response) => {
  const viewerId = requireUserId(req);
  const otherId = paramId(req);
  const { relationship, friendshipId } = await getRelationship(viewerId, otherId);
  if (relationship === 'blocked') fail(404, 'NOT_FOUND', 'Not found');
  const user = await prisma.user.findUnique({ where: { id: otherId }, select: { ...personSelect, activityVisibility: true } });
  if (!user) fail(404, 'NOT_FOUND', 'Not found');

  const mutual = (await mutualFriends(viewerId, [otherId])).get(otherId) ?? [];
  const mutualPeople = mutual.length
    ? await prisma.user.findMany({ where: { id: { in: mutual } }, select: { id: true, firstName: true }, take: 3 })
    : [];

  let activity: unknown = null;
  if (relationship === 'friends' && user!.activityVisibility === 'friends') {
    const [loved, saved] = await Promise.all([
      prisma.rating.findMany({ where: { userId: otherId, value: 'loved' }, orderBy: { updatedAt: 'desc' }, take: 30, select: { venue: { select: venueSummarySelect } } }),
      prisma.save.findMany({ where: { userId: otherId }, orderBy: { createdAt: 'desc' }, take: 30, select: { venue: { select: venueSummarySelect } } }),
    ]);
    activity = { loved: loved.map((r) => venueSummary(r.venue)), saved: saved.map((s) => venueSummary(s.venue)) };
  }

  const { activityVisibility, ...person } = user!;
  res.json({
    user: person,
    relationship,
    friendshipId,
    mutualCount: mutual.length,
    mutualFriends: mutualPeople,
    activity,
    activityPrivate: relationship === 'friends' && activityVisibility === 'private',
  });
});

// Blocking removes any friendship or request between the two of you, and
// hides each of you from the other everywhere.
export const blockUser = handler('Block user', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const otherId = paramId(req);
  if (otherId === userId) fail(400, 'SELF_BLOCK', "You can't block yourself");
  const exists = await prisma.user.findUnique({ where: { id: otherId }, select: { id: true } });
  if (!exists) fail(404, 'NOT_FOUND', 'Not found');
  await prisma.$transaction([
    prisma.friendship.deleteMany({
      where: {
        OR: [
          { requesterId: userId, addresseeId: otherId },
          { requesterId: otherId, addresseeId: userId },
        ],
      },
    }),
    prisma.block.upsert({
      where: { blockerId_blockedId: { blockerId: userId, blockedId: otherId } },
      create: { blockerId: userId, blockedId: otherId },
      update: {},
    }),
  ]);
  res.status(204).end();
});

export const unblockUser = handler('Unblock user', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const otherId = paramId(req);
  await prisma.block.deleteMany({ where: { blockerId: userId, blockedId: otherId } });
  res.status(204).end();
});

// Only the people you blocked (not who blocked you).
export const getBlocks = handler('Get blocks', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const rows = await prisma.block.findMany({
    where: { blockerId: userId },
    orderBy: { createdAt: 'desc' },
    select: { blocked: { select: personSelect } },
  });
  res.json({ users: rows.map((r) => r.blocked) });
});

export { isBlockedEitherWay };
