// Group picks: "Where should we go?" for a group, decided by a vote.
//
// The creator picks who's in (WTM friends) and where to meet. WTM proposes
// three options fitted to the group, the creator shares a link, people vote
// in the app or on the web page (no account needed), and the creator locks
// the winner, which becomes their plan for tonight.
//
// Privacy: the link is unguessable. The public view shows venues, group-level
// reasons, the organizer's first name and the names guests typed; WTM members
// other than the organizer are only counted there. Nothing about anyone's
// saves, ratings or location, and no user ids. Who sees whose name: see
// `namedFor` below.
//
// Where to meet is always a neighborhood, never a person's position: "near
// me" becomes the nearest area, and only its center is stored. Walk times in
// the options are from that center, so the public page can't be used to
// work out where the organizer was (D-012).

import { randomBytes } from 'crypto';
import { Request, Response } from 'express';
import { Prisma } from '@prisma/client';
import prisma from '../utils/prisma.util';
import { endOfNight, hoursStatus } from '../utils/hours.util';
import { isInServiceArea } from '../utils/geo.util';
import { onFootMeters } from '../utils/water.util';
import { bodyString, fail, handler, isUuid, paramId, requestLocation, requireUserId } from '../utils/http.util';
import { RateLimiter } from '../utils/rate-limit.util';
import { getBlockedIds, getFriendIds } from '../services/social-graph.service';
import { Area, boroughAround, findArea, getAreas, venueSummary, venueSummarySelect } from '../services/venue-view.service';
import { groupOptions } from '../services/recommendation/group';
import { releaseTonight } from '../services/plan.service';
import { logEvent } from './event.controller';

const MAX_INVITES = 15;
const MAX_GUESTS = 25;
// "Near me" uses the nearest neighborhood within this distance (the widest an
// area's own picks reach, SEARCH.TONIGHT_RADIUS_M).
const NEAR_AREA_M = 3000;

const pickSelect = {
  id: true,
  token: true,
  creatorId: true,
  title: true,
  anchorLabel: true,
  status: true,
  lockedVenueId: true,
  expiresAt: true,
  createdAt: true,
  creator: { select: { id: true, firstName: true } },
  options: {
    orderBy: { position: 'asc' as const },
    select: { id: true, position: true, reasons: true, venue: { select: venueSummarySelect } },
  },
  members: {
    orderBy: { createdAt: 'asc' as const },
    select: { id: true, userId: true, guestName: true, voteOptionId: true, user: { select: { firstName: true } } },
  },
} as const;

type PickRow = NonNullable<Awaited<ReturnType<typeof loadPick>>>;

const loadPick = (where: { id: string } | { token: string }) => prisma.groupPick.findUnique({ where, select: pickSelect });

type PickMember = PickRow['members'][number];

const memberName = (m: PickMember) => m.user?.firstName ?? m.guestName ?? 'Someone';

// Who is looking: a WTM member in the app, or anyone with the link on the
// public page (a guest, identified only by their guest key once they vote).
type PickViewer =
  | { kind: 'member'; userId: string; friendIds: Set<string>; blocked: Set<string> }
  | { kind: 'public'; guestMemberId?: string };

async function memberViewer(userId: string): Promise<PickViewer & { kind: 'member' }> {
  const blocked = await getBlockedIds(userId);
  // getFriendIds already leaves out anyone blocked either way.
  return { kind: 'member', userId, friendIds: new Set(await getFriendIds(userId, blocked)), blocked };
}

// Whose name a viewer may see in a pick's voters and waiting lists (D-015).
// A WTM member is named only to themselves and their own friends, so never to
// someone they blocked or who blocked them, and never to a friend of a friend;
// everyone else is a count ("2 others"). Two exceptions, named to everyone:
// the organizer, whose name already heads the pick and the shared page, and
// guests, who typed a name on the shared page for the group to see (the page
// shows it to anyone with the link, so hiding it in the app protects nothing).
// The public page knows nobody's friends, so it names no other WTM member.
function namedFor(viewer: PickViewer, p: PickRow, m: PickMember): boolean {
  if (!m.userId || m.userId === p.creatorId) return true;
  if (viewer.kind === 'public') return false;
  return m.userId === viewer.userId || viewer.friendIds.has(m.userId);
}

function serializePick(p: PickRow, viewer: PickViewer) {
  const now = new Date();
  const publicView = viewer.kind === 'public';
  const me = p.members.find((m) => (viewer.kind === 'member' ? m.userId === viewer.userId : m.id === viewer.guestMemberId));
  // A vote is for one night. Once it's over, a locked result isn't tonight's
  // spot any more: no directions, no "I'm in" (fourth QA review, S4).
  const status = (p.status === 'voting' || p.status === 'locked') && p.expiresAt <= now ? 'expired' : p.status;
  const names = (members: PickMember[]) => {
    const named = members.filter((m) => namedFor(viewer, p, m));
    return { names: named.map(memberName), others: members.length - named.length };
  };
  const waiting = names(p.members.filter((m) => !m.voteOptionId));
  return {
    id: publicView ? undefined : p.id,
    token: p.token,
    title: p.title,
    creator: { firstName: p.creator.firstName, isMe: viewer.kind === 'member' && viewer.userId === p.creatorId },
    anchorLabel: p.anchorLabel,
    status,
    expiresAt: p.expiresAt,
    lockedVenueId: p.lockedVenueId,
    options: p.options.map((o) => {
      const voters = names(p.members.filter((m) => m.voteOptionId === o.id));
      return {
        id: o.id,
        position: o.position,
        venue: venueSummary(o.venue),
        hours: hoursStatus(o.venue.weeklyHours, now),
        reasons: o.reasons,
        voteCount: voters.names.length + voters.others,
        // Names this viewer may see; the rest of voteCount is otherVoterCount.
        voters: voters.names,
        otherVoterCount: voters.others,
      };
    }),
    memberCount: p.members.length,
    waitingOn: publicView ? undefined : waiting.names,
    otherWaitingCount: publicView ? undefined : waiting.others,
    myVoteOptionId: me?.voteOptionId ?? null,
    myName: me ? memberName(me) : null,
  };
}

// For a locked vote, two things:
// - plan: the organizer's plan it became, while they're still going there,
//   and whether this viewer said they're in. Locking doesn't sign voters up (a
//   vote is an opinion, not a commitment, D-026): they join with one tap. Only
//   the organizer and their friends can see or join the plan.
// - planEnded: before the night is over, the organizer made another plan or
//   cancelled this one, so the result is off. Everyone who saw the result is
//   told, link voters included, so nobody heads to a place the group left. It
//   says only that this place is off, never where the organizer went instead.
async function lockedPlanFor(p: PickRow, viewer: PickViewer) {
  const now = new Date();
  // An ended vote (serializePick says "expired") has nothing left to join,
  // even if a lock just before 5am made a plan for the next night.
  if (p.status !== 'locked' || !p.lockedVenueId || p.expiresAt <= now) return { plan: null, planEnded: false };
  const live = await prisma.plan.findFirst({
    where: { userId: p.creatorId, venueId: p.lockedVenueId, expiresAt: { gt: now } },
    select: { id: true, joins: { select: { userId: true } } },
  });
  if (!live) return { plan: null, planEnded: true };
  if (viewer.kind !== 'member') return { plan: null, planEnded: false };
  const isCreator = viewer.userId === p.creatorId;
  if (!isCreator && !viewer.friendIds.has(p.creatorId)) return { plan: null, planEnded: false };
  return { plan: { id: live.id, viewerIn: isCreator || live.joins.some((j) => j.userId === viewer.userId) }, planEnded: false };
}

// A pick as a member sees it in the app.
async function servePick(p: PickRow, viewer: PickViewer & { kind: 'member' }) {
  return { ...serializePick(p, viewer), ...(await lockedPlanFor(p, viewer)) };
}

// A pick as anyone with the link sees it: whether the result is off, never the plan.
async function servePublicPick(p: PickRow, viewer: PickViewer & { kind: 'public' }) {
  return { ...serializePick(p, viewer), planEnded: (await lockedPlanFor(p, viewer)).planEnded };
}

// Tonight's picks you're in, for the Friends tab: still voting, decided, or
// called off (so invitees see it was cancelled rather than have it vanish).
// A block between you and the organizer hides their pick from you (D-015).
export async function activePicksFor(userId: string) {
  const viewer = await memberViewer(userId);
  const rows = await prisma.groupPick.findMany({
    where: {
      status: { in: ['voting', 'locked', 'cancelled'] },
      expiresAt: { gt: new Date() },
      members: { some: { userId } },
      creatorId: { notIn: Array.from(viewer.blocked) },
    },
    orderBy: { createdAt: 'desc' },
    select: pickSelect,
    take: 5,
  });
  return Promise.all(rows.map((p) => servePick(p, viewer)));
}

// A pick named for an area stays in that area's borough (groupOptions).
async function boroughOf(label: string): Promise<string | null> {
  return (await getAreas()).find((a) => a.name === label)?.borough || null;
}

// The neighborhood to meet in: the one chosen, or the nearest to the
// X-WTM-Location header ("near me"). Coordinates in the body are ignored.
async function resolveArea(req: Request, body: Record<string, unknown>): Promise<Area> {
  if (typeof body.area === 'string') {
    return (await findArea(body.area)) ?? fail(400, 'UNKNOWN_AREA', 'Unknown area');
  }
  const here = requestLocation(req);
  if (!here) return fail(400, 'ANCHOR_REQUIRED', 'Choose where to meet');
  if (!isInServiceArea(here)) fail(400, 'OUTSIDE_SERVICE_AREA', 'WTM only covers New York City for now');
  // The nearest on foot: from Hunters Point, Long Island City (a 32-minute
  // walk), not Murray Hill across the river (80, the architecture review).
  const side = await boroughAround(here);
  const nearest = (await getAreas())
    .map((a) => ({ a, d: onFootMeters(here, side, { lat: a.latitude, lng: a.longitude }, a.borough) }))
    .sort((x, y) => x.d - y.d)[0];
  if (!nearest || nearest.d > NEAR_AREA_M) fail(422, 'NO_AREA_NEARBY', 'Choose a neighborhood to meet in');
  return nearest!.a;
}

export const createPick = handler('Create pick', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const body = (req.body ?? {}) as Record<string, unknown>;
  const title = bodyString(body, 'title', { max: 60, optional: true });
  const invited = Array.isArray(body.memberIds) ? (body.memberIds as unknown[]) : [];
  if (invited.length > MAX_INVITES || !invited.every(isUuid)) fail(400, 'INVALID_MEMBERS', `memberIds: up to ${MAX_INVITES} friends`);
  const viewer = await memberViewer(userId);
  const memberIds = Array.from(new Set(invited as string[])).filter((id) => viewer.friendIds.has(id));

  const area = await resolveArea(req, body);
  const anchor = { lat: area.latitude, lng: area.longitude };
  const now = new Date();
  const options = await groupOptions({ memberIds: [userId, ...memberIds], anchor, anchorLabel: area.name, borough: area.borough, at: now });
  if (options.length < 2) fail(422, 'NOT_ENOUGH_OPTIONS', 'Not enough open places around there tonight. Try another area.');

  const pick = await prisma.groupPick.create({
    data: {
      token: randomBytes(9).toString('base64url'),
      creatorId: userId,
      title,
      anchorLat: anchor.lat,
      anchorLng: anchor.lng,
      anchorLabel: area.name,
      expiresAt: endOfNight(now),
      options: { create: options.map((o, i) => ({ venueId: o.venueId, position: i, reasons: o.reasons })) },
      members: { create: [{ userId }, ...memberIds.map((id) => ({ userId: id }))] },
    },
    select: { id: true },
  });
  const full = (await loadPick({ id: pick.id }))!;
  res.status(201).json({ pick: await servePick(full, viewer) });
});

async function requireMemberPick(req: Request) {
  const userId = requireUserId(req);
  const p = await loadPick({ id: paramId(req) });
  if (!p || !p.members.some((m) => m.userId === userId)) fail(404, 'PICK_NOT_FOUND', 'Not found');
  const viewer = await memberViewer(userId);
  // A block between you and the organizer hides their pick from you (D-015).
  if (p!.creatorId !== userId && viewer.blocked.has(p!.creatorId)) fail(404, 'PICK_NOT_FOUND', 'Not found');
  return { userId, pick: p!, viewer };
}

export const getPick = handler('Get pick', async (req: Request, res: Response) => {
  const { pick, viewer } = await requireMemberPick(req);
  res.json({ pick: await servePick(pick, viewer) });
});

function assertVoting(p: PickRow) {
  if (p.status !== 'voting' || p.expiresAt <= new Date()) fail(409, 'PICK_CLOSED', 'Voting is closed');
}

export const votePick = handler('Vote pick', async (req: Request, res: Response) => {
  const { userId, pick, viewer } = await requireMemberPick(req);
  assertVoting(pick);
  const optionId = req.body?.optionId;
  if (!pick.options.some((o) => o.id === optionId)) fail(400, 'INVALID_OPTION', 'Unknown option');
  await prisma.groupPickMember.updateMany({ where: { groupPickId: pick.id, userId }, data: { voteOptionId: optionId } });
  const full = (await loadPick({ id: pick.id }))!;
  res.json({ pick: await servePick(full, viewer) });
});

// Swap one option for the next best. Creator only, and only before votes land on it.
//
// Finding the next place is the slow part, so it runs outside the transaction:
// a swap holds a database connection only for its short write. The write locks
// the pick and checks nobody else swapped since the search (two quick taps, two
// devices); if someone did, the search runs once more on the new options. With
// the search inside the lock, a burst of swaps held every pooled connection
// while the lock holder waited for one, stalling the whole API (QA, third pass).
const swapsPerUser = new RateLimiter(20, 5 * 60 * 1000);
const swapState = {
  status: true,
  expiresAt: true,
  anchorLat: true,
  anchorLng: true,
  swappedVenueIds: true,
  options: { select: { id: true, venueId: true }, orderBy: { position: 'asc' } },
  members: { select: { userId: true, voteOptionId: true } },
} as const;

export const rerollPick = handler('Reroll pick', async (req: Request, res: Response) => {
  const { userId, pick, viewer } = await requireMemberPick(req);
  assertVoting(pick);
  if (pick.creatorId !== userId) fail(403, 'NOT_CREATOR', 'Only the organizer can change options');
  if (!swapsPerUser.take(userId)) fail(429, 'RATE_LIMITED', 'Slow down a little');
  const optionId = req.body?.optionId;
  if (!pick.options.some((o) => o.id === optionId)) fail(400, 'INVALID_OPTION', 'Unknown option');
  const borough = await boroughOf(pick.anchorLabel);

  type State = Prisma.GroupPickGetPayload<{ select: typeof swapState }>;
  const swappable = (row: State) => {
    // The anchor is cleared once a pick is over (retention job), so a pick
    // without one isn't open for changes.
    if (row.status !== 'voting' || row.expiresAt <= new Date() || row.anchorLat === null || row.anchorLng === null) {
      fail(409, 'PICK_CLOSED', 'Voting is closed');
    }
    const option = row.options.find((o) => o.id === optionId)!;
    if (row.members.some((m) => m.voteOptionId === option.id)) fail(409, 'HAS_VOTES', 'Someone already voted for this one');
    return option;
  };
  const fingerprint = (row: State) => [...row.options.map((o) => o.venueId), '|', ...row.swappedVenueIds].join();

  for (let attempt = 0; attempt < 2; attempt++) {
    const before = await prisma.groupPick.findUniqueOrThrow({ where: { id: pick.id }, select: swapState });
    swappable(before);
    const [next] = await groupOptions({
      memberIds: before.members.filter((m) => m.userId).map((m) => m.userId!),
      anchor: { lat: before.anchorLat!, lng: before.anchorLng! },
      anchorLabel: pick.anchorLabel,
      borough,
      at: new Date(),
      exclude: [...before.options.map((o) => o.venueId), ...before.swappedVenueIds],
      count: 1,
    });
    if (!next) fail(422, 'NO_MORE_OPTIONS', 'No other good options around there');
    const swapped = await prisma.$transaction(
      async (tx) => {
        await tx.$queryRaw`SELECT 1 FROM "group_picks" WHERE "id" = ${pick.id} FOR UPDATE`;
        const now = await tx.groupPick.findUniqueOrThrow({ where: { id: pick.id }, select: swapState });
        const option = swappable(now);
        // Another swap landed after the search: its place may now be taken.
        if (fingerprint(now) !== fingerprint(before)) return false;
        await tx.groupPick.update({ where: { id: pick.id }, data: { swappedVenueIds: { push: option.venueId } } });
        await tx.groupPickOption.update({ where: { id: option.id }, data: { venueId: next.venueId, reasons: next.reasons } });
        return true;
      },
      { maxWait: 5000, timeout: 5000 }
    );
    if (swapped) {
      const full = (await loadPick({ id: pick.id }))!;
      res.json({ pick: await servePick(full, viewer) });
      return;
    }
  }
  fail(409, 'BUSY', 'These options just changed. Try again.');
});

// Lock the winner: it becomes the organizer's plan, replacing their other
// commitment tonight (D-026). Voters aren't signed up: the vote shows them
// the organizer's plan with "I'm in" (lockedPlanFor).
export const lockPick = handler('Lock pick', async (req: Request, res: Response) => {
  const { userId, pick, viewer } = await requireMemberPick(req);
  assertVoting(pick);
  if (pick.creatorId !== userId) fail(403, 'NOT_CREATOR', 'Only the organizer can lock it in');
  const option = pick.options.find((o) => o.id === req.body?.optionId) ?? fail(400, 'INVALID_OPTION', 'Unknown option');
  const now = new Date();

  await prisma.$transaction(async (tx) => {
    // Only a pick still voting locks: a second tap (or another option) loses.
    const locked = await tx.groupPick.updateMany({
      where: { id: pick.id, status: 'voting' },
      data: { status: 'locked', lockedVenueId: option.venue.id },
    });
    if (locked.count === 0) fail(409, 'PICK_CLOSED', 'Voting is closed');
    await releaseTonight(tx, userId, now);
    // The vote's own night: between 4 and 5am, endOfNight(now) is the next
    // night's, which would book tomorrow (QA, fifth pass).
    await tx.plan.create({ data: { userId, venueId: option.venue.id, startsAt: now, expiresAt: pick.expiresAt, note: pick.title } });
  });
  logEvent(userId, { type: 'plan', surface: 'tonight' });
  const full = (await loadPick({ id: pick.id }))!;
  res.json({ pick: await servePick(full, viewer) });
});

export const cancelPick = handler('Cancel pick', async (req: Request, res: Response) => {
  const { userId, pick } = await requireMemberPick(req);
  if (pick.creatorId !== userId) fail(403, 'NOT_CREATOR', 'Only the organizer can cancel');
  await prisma.groupPick.update({ where: { id: pick.id }, data: { status: 'cancelled' } });
  res.status(204).end();
});

// ---------------------------------------------------------------------------
// Public (no account): the vote page and its API.
// ---------------------------------------------------------------------------

// Per-IP limits for the public endpoints (in memory, single server, D-002).
// Reading is generous: a group deciding together often shares one Wi-Fi, and
// each open page refreshes every 10 seconds. Voting is tighter.
const publicReadsPerIp = new RateLimiter(300, 60 * 1000);
const publicVotesPerIp = new RateLimiter(30, 60 * 1000);
function publicRateLimit(req: Request, limiter: RateLimiter) {
  if (!limiter.take(req.ip ?? 'unknown')) fail(429, 'RATE_LIMITED', 'Slow down a little');
}

const guestKeyFrom = (req: Request) => {
  const k = req.header('x-guest-key');
  return k && /^[A-Za-z0-9_-]{20,64}$/.test(k) ? k : null;
};

async function loadPublic(req: Request, limiter: RateLimiter) {
  publicRateLimit(req, limiter);
  const token = req.params.token;
  if (!/^[A-Za-z0-9_-]{8,32}$/.test(token ?? '')) fail(404, 'PICK_NOT_FOUND', 'Not found');
  const pick = await loadPick({ token });
  if (!pick || pick.status === 'cancelled') fail(404, 'PICK_NOT_FOUND', 'This vote was cancelled or never existed');
  return pick!;
}

export const getPublicPick = handler('Get public pick', async (req: Request, res: Response) => {
  const pick = await loadPublic(req, publicReadsPerIp);
  const key = guestKeyFrom(req);
  const me = key ? await prisma.groupPickMember.findUnique({ where: { guestKey: key }, select: { id: true, groupPickId: true } }) : null;
  res.json({ pick: await servePublicPick(pick, { kind: 'public', guestMemberId: me?.groupPickId === pick.id ? me.id : undefined }) });
});

export const votePublicPick = handler('Vote public pick', async (req: Request, res: Response) => {
  const pick = await loadPublic(req, publicVotesPerIp);
  assertVoting(pick);
  const optionId = req.body?.optionId;
  if (!pick.options.some((o) => o.id === optionId)) fail(400, 'INVALID_OPTION', 'Unknown option');
  // Names are shown to the group only; strip control characters.
  const name = (bodyString(req.body, 'name', { min: 1, max: 30 }) ?? '').replace(/[\u0000-\u001f\u007f]/g, '').trim();
  if (!name) fail(400, 'INVALID_NAME', 'Add your name');

  const key = guestKeyFrom(req);
  const me = await prisma.$transaction(
    async (tx) => {
      // Votes on one pick take turns (a row lock on the pick), so the guest
      // cap and the still-voting check hold when the group chat taps at once.
      const [row] = await tx.$queryRaw<Array<{ status: string; expires_at: Date }>>`
        SELECT "status"::text AS "status", "expires_at" FROM "group_picks" WHERE "id" = ${pick.id} FOR UPDATE`;
      if (!row || row.status !== 'voting' || row.expires_at <= new Date()) fail(409, 'PICK_CLOSED', 'Voting is closed');
      const existing = key
        ? await tx.groupPickMember.findUnique({ where: { guestKey: key }, select: { id: true, groupPickId: true } })
        : null;
      if (existing && existing.groupPickId === pick.id) {
        await tx.groupPickMember.update({ where: { id: existing.id }, data: { voteOptionId: optionId, guestName: name }, select: { id: true } });
        return { id: existing.id, guestKey: key! };
      }
      const guests = await tx.groupPickMember.count({ where: { groupPickId: pick.id, userId: null } });
      if (guests >= MAX_GUESTS) fail(409, 'PICK_FULL', 'This vote is full');
      const guestKey = randomBytes(24).toString('base64url');
      const created = await tx.groupPickMember.create({
        data: { groupPickId: pick.id, guestName: name, guestKey, voteOptionId: optionId },
        select: { id: true },
      });
      return { id: created.id, guestKey };
    },
    { maxWait: 5000, timeout: 5000 }
  );
  const full = (await loadPick({ id: pick.id }))!;
  res.json({ guestKey: me.guestKey, pick: await servePublicPick(full, { kind: 'public', guestMemberId: me.id }) });
});
