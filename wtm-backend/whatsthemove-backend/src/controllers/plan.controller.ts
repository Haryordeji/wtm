// Plans: "I'm going here tonight." Explicit, shared with your friends,
// expired at 5am New York time. One active plan per person: making a new one
// replaces the old. Friends can say "I'm in".
//
// Who sees what: a plan is visible to the owner's accepted friends (no block
// either way). Of the people who joined, a viewer sees names only for
// themselves, the owner and their own friends; others are a count.

import { Request, Response } from 'express';
import prisma, { isMissingReference } from '../utils/prisma.util';
import { endOfNight } from '../utils/hours.util';
import { bodyString, fail, handler, isUuid, paramId, requireUserId } from '../utils/http.util';
import { getBlockedIds, getFriendIds } from '../services/social-graph.service';
import { releaseTonight } from '../services/plan.service';
import { venueSummary, venueSummarySelect } from '../services/venue-view.service';
import { hoursStatus } from '../utils/hours.util';
import { logEvent } from './event.controller';

const planSelect = {
  id: true,
  userId: true,
  startsAt: true,
  expiresAt: true,
  note: true,
  createdAt: true,
  user: { select: { id: true, firstName: true, lastName: true, handle: true } },
  venue: { select: venueSummarySelect },
  joins: { select: { userId: true, createdAt: true, user: { select: { id: true, firstName: true } } } },
} as const;

type PlanRow = Awaited<ReturnType<typeof loadPlans>>[number];

async function loadPlans(where: object) {
  return prisma.plan.findMany({ where, select: planSelect, orderBy: { startsAt: 'asc' } });
}

export function serializePlan(p: PlanRow, viewerId: string, viewerFriends: Set<string>, now: Date) {
  const named = p.joins.filter((j) => j.userId === viewerId || j.userId === p.userId || viewerFriends.has(j.userId));
  return {
    id: p.id,
    owner: p.user,
    isMine: p.userId === viewerId,
    venue: venueSummary(p.venue),
    hours: hoursStatus(p.venue.weeklyHours, now),
    startsAt: p.startsAt,
    expiresAt: p.expiresAt,
    note: p.note,
    joined: named.map((j) => j.user),
    otherJoinCount: p.joins.length - named.length,
    viewerJoined: p.joins.some((j) => j.userId === viewerId),
  };
}

// Tonight's plans: mine, plus my friends'.
export async function plansTonightFor(viewerId: string, now = new Date()) {
  const blocked = await getBlockedIds(viewerId);
  const friendIds = await getFriendIds(viewerId, blocked);
  const plans = await loadPlans({ userId: { in: [viewerId, ...friendIds] }, expiresAt: { gt: now } });
  const friends = new Set(friendIds);
  return plans
    .map((p) => serializePlan(p, viewerId, friends, now))
    .sort((a, b) => Number(b.isMine) - Number(a.isMine) || +new Date(a.startsAt) - +new Date(b.startsAt));
}

export const getPlans = handler('Get plans', async (req: Request, res: Response) => {
  res.json({ plans: await plansTonightFor(requireUserId(req)) });
});

export const createPlan = handler('Create plan', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const venueId = req.body?.venueId;
  if (!isUuid(venueId)) fail(400, 'INVALID_VENUE', 'venueId is required');
  const venue = await prisma.venue.findUnique({ where: { id: venueId }, select: { active: true } });
  if (!venue?.active) fail(404, 'VENUE_NOT_FOUND', 'Place not found');

  const now = new Date();
  let startsAt = now;
  if (req.body?.startsAt) {
    startsAt = new Date(req.body.startsAt);
    if (Number.isNaN(startsAt.getTime())) fail(400, 'INVALID_TIME', 'startsAt must be an ISO time');
    // Tonight only: from an hour ago to the end of tonight.
    if (startsAt.getTime() < now.getTime() - 3600_000 || startsAt > endOfNight(now)) {
      fail(400, 'INVALID_TIME', 'Plans are for tonight');
    }
  }
  const note = bodyString(req.body, 'note', { max: 140, optional: true });

  const expiresAt = endOfNight(now);
  const plan = await prisma.$transaction(async (tx) => {
    await releaseTonight(tx, userId, now);
    // Read back inside the lock: the same person's next request can replace
    // this plan the moment the lock is released (D-026).
    return tx.plan.create({ data: { userId, venueId, startsAt, expiresAt, note }, select: planSelect });
  });
  logEvent(userId, { type: 'plan', surface: req.body?.surface ?? null, requestId: req.body?.requestId ?? null, position: req.body?.position ?? null });
  res.status(201).json({ plan: serializePlan(plan, userId, new Set(), now) });
});

export const deletePlan = handler('Delete plan', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const id = paramId(req);
  const { count } = await prisma.plan.deleteMany({ where: { id, userId } });
  if (!count) fail(404, 'PLAN_NOT_FOUND', 'Plan not found');
  res.status(204).end();
});

// "I'm in": only on a live plan by a friend. It replaces your other
// commitment tonight, if any (D-026).
export const joinPlan = handler('Join plan', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const id = paramId(req);
  const now = new Date();
  const plan = await prisma.plan.findUnique({ where: { id }, select: { userId: true, venueId: true, expiresAt: true } });
  if (!plan || plan.expiresAt <= now) fail(404, 'PLAN_NOT_FOUND', 'Plan not found');
  if (plan!.userId === userId) fail(400, 'OWN_PLAN', "It's your plan");
  const friends = await getFriendIds(userId);
  if (!friends.includes(plan!.userId)) fail(404, 'PLAN_NOT_FOUND', 'Plan not found');
  try {
    await prisma.$transaction(async (tx) => {
      await releaseTonight(tx, userId, now, id);
      await tx.planJoin.createMany({ data: [{ planId: id, userId }], skipDuplicates: true });
    });
  } catch (error) {
    // The plan was cancelled while this was on its way.
    if (isMissingReference(error)) fail(404, 'PLAN_NOT_FOUND', 'Plan not found');
    throw error;
  }
  logEvent(userId, { type: 'join' });
  res.status(204).end();
});

export const leavePlan = handler('Leave plan', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const id = paramId(req);
  await prisma.planJoin.deleteMany({ where: { planId: id, userId } });
  res.status(204).end();
});

// Plans and joins from last night whose place the person hasn't rated since
// making the plan (or joining it): the next-day "How was it?" prompt. A
// rating from before is about another visit. It was "any rating in the last
// 36 hours", so a place rated that afternoon wasn't asked about, while the
// quality report counted the night as unanswered (QA fifteenth pass, B-51).
export const getCheckIns = handler('Get check-ins', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const now = new Date();
  const since = new Date(now.getTime() - 36 * 3600_000);
  const [own, joined] = await Promise.all([
    prisma.plan.findMany({ where: { userId, expiresAt: { lte: now, gt: since } }, select: { venue: { select: venueSummarySelect }, expiresAt: true, createdAt: true } }),
    prisma.planJoin.findMany({
      where: { userId, plan: { expiresAt: { lte: now, gt: since } } },
      select: { createdAt: true, plan: { select: { venue: { select: venueSummarySelect }, expiresAt: true } } },
    }),
  ]);
  // Newest night first: the bar asks about it first, and a place planned on
  // two nights is asked about once, for the later one.
  const candidates = [
    ...own.map((p) => ({ venue: p.venue, expiresAt: p.expiresAt, plannedAt: p.createdAt })),
    ...joined.map((j) => ({ venue: j.plan.venue, expiresAt: j.plan.expiresAt, plannedAt: j.createdAt })),
  ].sort((a, b) => b.expiresAt.getTime() - a.expiresAt.getTime());
  const venueIds = Array.from(new Set(candidates.map((c) => c.venue.id)));
  const rated = await prisma.rating.findMany({
    where: { userId, venueId: { in: venueIds } },
    select: { venueId: true, updatedAt: true },
  });
  const ratedAt = new Map(rated.map((r) => [r.venueId, r.updatedAt]));
  const seen = new Set<string>();
  res.json({
    checkIns: candidates
      .filter((c) => {
        if (seen.has(c.venue.id)) return false;
        seen.add(c.venue.id);
        const at = ratedAt.get(c.venue.id);
        return !at || at <= c.plannedAt;
      })
      .map((c) => ({ venue: venueSummary(c.venue), night: c.expiresAt })),
  });
});

export { planSelect };
