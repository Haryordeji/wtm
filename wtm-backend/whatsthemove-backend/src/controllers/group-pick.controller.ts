// Group picks: "Where should we go?" for a group, decided by a vote.
//
// The creator picks who's in (WTM friends) and where to meet. WTM proposes
// three options fitted to the group, the creator shares a link, people vote
// in the app or on the web page (no account needed), and the creator locks
// the winner, which becomes their plan for tonight.
//
// Privacy: the link is unguessable. The public view shows venues, group-level
// reasons, first names of voters and the creator's first name. Nothing about
// anyone's saves, ratings or location.

import { randomBytes } from 'crypto';
import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';
import { endOfNight, hoursStatus } from '../utils/hours.util';
import { distanceMeters, isInServiceArea, isValidLatLng, LatLng } from '../utils/geo.util';
import { bodyString, fail, handler, isUuid, paramId, requireUserId } from '../utils/http.util';
import { getFriendIds } from '../services/social-graph.service';
import { findArea, getAreas, venueSummary, venueSummarySelect } from '../services/venue-view.service';
import { groupOptions } from '../services/recommendation/group';
import { logEvent } from './event.controller';

const MAX_INVITES = 15;
const MAX_GUESTS = 25;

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

const memberName = (m: PickRow['members'][number]) => m.user?.firstName ?? m.guestName ?? 'Someone';

function serializePick(p: PickRow, opts: { viewerUserId?: string; guestMemberId?: string; publicView: boolean }) {
  const now = new Date();
  const me = p.members.find((m) => (opts.viewerUserId && m.userId === opts.viewerUserId) || (opts.guestMemberId && m.id === opts.guestMemberId));
  const status = p.status === 'voting' && p.expiresAt <= now ? 'expired' : p.status;
  return {
    id: opts.publicView ? undefined : p.id,
    token: p.token,
    title: p.title,
    creator: { firstName: p.creator.firstName, isMe: opts.viewerUserId === p.creatorId },
    anchorLabel: p.anchorLabel,
    status,
    expiresAt: p.expiresAt,
    lockedVenueId: p.lockedVenueId,
    options: p.options.map((o) => {
      const voters = p.members.filter((m) => m.voteOptionId === o.id);
      return {
        id: o.id,
        position: o.position,
        venue: venueSummary(o.venue),
        hours: hoursStatus(o.venue.weeklyHours, now),
        reasons: o.reasons,
        voteCount: voters.length,
        voters: voters.map(memberName),
      };
    }),
    memberCount: p.members.length,
    waitingOn: opts.publicView ? undefined : p.members.filter((m) => !m.voteOptionId).map(memberName),
    myVoteOptionId: me?.voteOptionId ?? null,
    myName: me ? memberName(me) : null,
  };
}

// Active picks you're in, for the Friends tab.
export async function activePicksFor(userId: string) {
  const rows = await prisma.groupPick.findMany({
    where: { status: { in: ['voting', 'locked'] }, expiresAt: { gt: new Date() }, members: { some: { userId } } },
    orderBy: { createdAt: 'desc' },
    select: pickSelect,
    take: 5,
  });
  return rows.map((p) => serializePick(p, { viewerUserId: userId, publicView: false }));
}

async function resolveAnchor(body: Record<string, unknown>): Promise<{ anchor: LatLng; label: string }> {
  if (typeof body.area === 'string') {
    const area = (await findArea(body.area)) ?? fail(400, 'UNKNOWN_AREA', 'Unknown area');
    return { anchor: { lat: area.latitude, lng: area.longitude }, label: area.name };
  }
  const lat = body.latitude;
  const lng = body.longitude;
  if (typeof lat === 'number' && typeof lng === 'number' && isValidLatLng(lat, lng)) {
    const anchor = { lat: Math.round(lat * 1000) / 1000, lng: Math.round(lng * 1000) / 1000 }; // ~100 m: no exact spot stored
    if (!isInServiceArea(anchor)) fail(400, 'OUTSIDE_SERVICE_AREA', 'WTM only covers New York City for now');
    const areas = await getAreas();
    const nearest = areas
      .map((a) => ({ a, d: distanceMeters(anchor, { lat: a.latitude, lng: a.longitude }) }))
      .sort((x, y) => x.d - y.d)[0];
    return { anchor, label: nearest && nearest.d < 1500 ? nearest.a.name : 'you' };
  }
  return fail(400, 'ANCHOR_REQUIRED', 'Choose where to meet');
}

export const createPick = handler('Create pick', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const body = (req.body ?? {}) as Record<string, unknown>;
  const title = bodyString(body, 'title', { max: 60, optional: true });
  const invited = Array.isArray(body.memberIds) ? (body.memberIds as unknown[]) : [];
  if (invited.length > MAX_INVITES || !invited.every(isUuid)) fail(400, 'INVALID_MEMBERS', `memberIds: up to ${MAX_INVITES} friends`);
  const friends = new Set(await getFriendIds(userId));
  const memberIds = Array.from(new Set(invited as string[])).filter((id) => friends.has(id));

  const { anchor, label } = await resolveAnchor(body);
  const now = new Date();
  const options = await groupOptions({ memberIds: [userId, ...memberIds], anchor, anchorLabel: label, at: now });
  if (options.length < 2) fail(422, 'NOT_ENOUGH_OPTIONS', 'Not enough open places around there tonight. Try another area.');

  const pick = await prisma.groupPick.create({
    data: {
      token: randomBytes(9).toString('base64url'),
      creatorId: userId,
      title,
      anchorLat: anchor.lat,
      anchorLng: anchor.lng,
      anchorLabel: label,
      expiresAt: endOfNight(now),
      options: { create: options.map((o, i) => ({ venueId: o.venueId, position: i, reasons: o.reasons })) },
      members: { create: [{ userId }, ...memberIds.map((id) => ({ userId: id }))] },
    },
    select: { id: true },
  });
  const full = (await loadPick({ id: pick.id }))!;
  res.status(201).json({ pick: serializePick(full, { viewerUserId: userId, publicView: false }) });
});

async function requireMemberPick(req: Request) {
  const userId = requireUserId(req);
  const p = await loadPick({ id: paramId(req) });
  if (!p || !p.members.some((m) => m.userId === userId)) fail(404, 'PICK_NOT_FOUND', 'Not found');
  return { userId, pick: p! };
}

export const getPick = handler('Get pick', async (req: Request, res: Response) => {
  const { userId, pick } = await requireMemberPick(req);
  res.json({ pick: serializePick(pick, { viewerUserId: userId, publicView: false }) });
});

function assertVoting(p: PickRow) {
  if (p.status !== 'voting' || p.expiresAt <= new Date()) fail(409, 'PICK_CLOSED', 'Voting is closed');
}

export const votePick = handler('Vote pick', async (req: Request, res: Response) => {
  const { userId, pick } = await requireMemberPick(req);
  assertVoting(pick);
  const optionId = req.body?.optionId;
  if (!pick.options.some((o) => o.id === optionId)) fail(400, 'INVALID_OPTION', 'Unknown option');
  await prisma.groupPickMember.updateMany({ where: { groupPickId: pick.id, userId }, data: { voteOptionId: optionId } });
  const full = (await loadPick({ id: pick.id }))!;
  res.json({ pick: serializePick(full, { viewerUserId: userId, publicView: false }) });
});

// Swap one option for the next best. Creator only, and only before votes land on it.
export const rerollPick = handler('Reroll pick', async (req: Request, res: Response) => {
  const { userId, pick } = await requireMemberPick(req);
  assertVoting(pick);
  if (pick.creatorId !== userId) fail(403, 'NOT_CREATOR', 'Only the organizer can change options');
  const optionId = req.body?.optionId;
  const option = pick.options.find((o) => o.id === optionId) ?? fail(400, 'INVALID_OPTION', 'Unknown option');
  if (pick.members.some((m) => m.voteOptionId === option.id)) fail(409, 'HAS_VOTES', 'Someone already voted for this one');

  const row = await prisma.groupPick.findUniqueOrThrow({
    where: { id: pick.id },
    select: { anchorLat: true, anchorLng: true, swappedVenueIds: true },
  });
  const [next] = await groupOptions({
    memberIds: pick.members.filter((m) => m.userId).map((m) => m.userId!),
    anchor: { lat: row.anchorLat, lng: row.anchorLng },
    anchorLabel: pick.anchorLabel,
    at: new Date(),
    exclude: [...pick.options.map((o) => o.venue.id), ...row.swappedVenueIds],
    count: 1,
  });
  if (!next) fail(422, 'NO_MORE_OPTIONS', 'No other good options around there');
  await prisma.$transaction([
    prisma.groupPick.update({ where: { id: pick.id }, data: { swappedVenueIds: { push: option.venue.id } } }),
    prisma.groupPickOption.update({ where: { id: option.id }, data: { venueId: next.venueId, reasons: next.reasons } }),
  ]);
  const full = (await loadPick({ id: pick.id }))!;
  res.json({ pick: serializePick(full, { viewerUserId: userId, publicView: false }) });
});

// Lock the winner: it becomes the organizer's plan, and WTM members who
// voted are marked as in.
export const lockPick = handler('Lock pick', async (req: Request, res: Response) => {
  const { userId, pick } = await requireMemberPick(req);
  assertVoting(pick);
  if (pick.creatorId !== userId) fail(403, 'NOT_CREATOR', 'Only the organizer can lock it in');
  const option = pick.options.find((o) => o.id === req.body?.optionId) ?? fail(400, 'INVALID_OPTION', 'Unknown option');
  const now = new Date();
  const voters = pick.members.filter((m) => m.userId && m.userId !== userId && m.voteOptionId).map((m) => m.userId!);

  await prisma.$transaction(async (tx) => {
    await tx.groupPick.update({ where: { id: pick.id }, data: { status: 'locked', lockedVenueId: option.venue.id } });
    await tx.plan.deleteMany({ where: { userId, expiresAt: { gt: now } } });
    const plan = await tx.plan.create({
      data: { userId, venueId: option.venue.id, startsAt: now, expiresAt: endOfNight(now), note: pick.title },
      select: { id: true },
    });
    if (voters.length) await tx.planJoin.createMany({ data: voters.map((id) => ({ planId: plan.id, userId: id })), skipDuplicates: true });
  });
  logEvent(userId, { type: 'plan', venueId: option.venue.id, surface: 'tonight' });
  const full = (await loadPick({ id: pick.id }))!;
  res.json({ pick: serializePick(full, { viewerUserId: userId, publicView: false }) });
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

// Simple per-IP limiter for the public endpoints (single server, D-002).
const hits = new Map<string, { n: number; t: number }>();
function publicRateLimit(req: Request) {
  const key = req.ip ?? 'unknown';
  const now = Date.now();
  const h = hits.get(key);
  if (!h || now - h.t > 60_000) return void hits.set(key, { n: 1, t: now });
  if (++h.n > 60) fail(429, 'RATE_LIMITED', 'Slow down a little');
}

const guestKeyFrom = (req: Request) => {
  const k = req.header('x-guest-key');
  return k && /^[A-Za-z0-9_-]{20,64}$/.test(k) ? k : null;
};

async function loadPublic(req: Request) {
  publicRateLimit(req);
  const token = req.params.token;
  if (!/^[A-Za-z0-9_-]{8,32}$/.test(token ?? '')) fail(404, 'PICK_NOT_FOUND', 'Not found');
  const pick = await loadPick({ token });
  if (!pick || pick.status === 'cancelled') fail(404, 'PICK_NOT_FOUND', 'This vote was cancelled or never existed');
  return pick!;
}

export const getPublicPick = handler('Get public pick', async (req: Request, res: Response) => {
  const pick = await loadPublic(req);
  const key = guestKeyFrom(req);
  const me = key ? await prisma.groupPickMember.findUnique({ where: { guestKey: key }, select: { id: true, groupPickId: true } }) : null;
  res.json({ pick: serializePick(pick, { guestMemberId: me?.groupPickId === pick.id ? me.id : undefined, publicView: true }) });
});

export const votePublicPick = handler('Vote public pick', async (req: Request, res: Response) => {
  const pick = await loadPublic(req);
  assertVoting(pick);
  const optionId = req.body?.optionId;
  if (!pick.options.some((o) => o.id === optionId)) fail(400, 'INVALID_OPTION', 'Unknown option');
  // Names are shown to the group only; strip control characters.
  const name = (bodyString(req.body, 'name', { min: 1, max: 30 }) ?? '').replace(/[\u0000-\u001f\u007f]/g, '').trim();
  if (!name) fail(400, 'INVALID_NAME', 'Add your name');

  let key = guestKeyFrom(req);
  const existing = key ? await prisma.groupPickMember.findUnique({ where: { guestKey: key } }) : null;
  if (existing && existing.groupPickId === pick.id) {
    await prisma.groupPickMember.update({ where: { id: existing.id }, data: { voteOptionId: optionId, guestName: name } });
  } else {
    const guests = pick.members.filter((m) => !m.userId).length;
    if (guests >= MAX_GUESTS) fail(409, 'PICK_FULL', 'This vote is full');
    key = randomBytes(24).toString('base64url');
    await prisma.groupPickMember.create({ data: { groupPickId: pick.id, guestName: name, guestKey: key, voteOptionId: optionId } });
  }
  const me = await prisma.groupPickMember.findUniqueOrThrow({ where: { guestKey: key! }, select: { id: true } });
  const full = (await loadPick({ id: pick.id }))!;
  res.json({ guestKey: key, pick: serializePick(full, { guestMemberId: me.id, publicView: true }) });
});
