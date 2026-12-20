// Venues: search, detail, and what you do with a place (save, rate, dismiss,
// tag after a night out, report bad data).

import { Request, Response } from 'express';
import { RatingValue } from '@prisma/client';
import prisma, { lockPerson } from '../utils/prisma.util';
import { bodyString, fail, handler, isUuid, paramId, queryString, requestLocation, requireUserId } from '../utils/http.util';
import { howFar } from '../utils/water.util';
import { hoursStatus } from '../utils/hours.util';
import { DISMISS_REASONS, isValidVenueTag, REPORT_KINDS, TAG_MIN_PEOPLE, VENUE_TAGS } from '../constants/taste';
import { recommend } from '../services/recommendation/engine';
import { getBlockedIds } from '../services/social-graph.service';
import { boroughAround, venueSummary, venueSummarySelect, weeklySchedule } from '../services/venue-view.service';
import { logEvent } from './event.controller';
import { openTonight } from '../services/recommendation/scoring';

async function requireVenue(id: string) {
  const v = await prisma.venue.findUnique({ where: { id }, select: { id: true, active: true } });
  if (!v || !v.active) fail(404, 'VENUE_NOT_FOUND', 'Place not found');
}

function anchorFrom(req: Request) {
  return requestLocation(req);
}

// Search's order by distance: on foot, then the places no walk reaches.
const reach = (far: { meters: number; walkMinutes: number | null } | null) => (far === null ? 0 : far.walkMinutes === null ? Infinity : far.meters);

// Name search, nearest first when a location is given.
export const searchVenues = handler('Search venues', async (req: Request, res: Response) => {
  requireUserId(req);
  const q = queryString(req, 'q', { max: 100 });
  if (!q || q.length < 2) return res.json({ venues: [] });
  const anchor = anchorFrom(req);
  // Matched literally: "%" and "_" would be wildcards in the ILIKE behind "contains".
  const term = q.replace(/[\\%_]/g, '\\$&');
  const [rows, side] = await Promise.all([
    prisma.venue.findMany({
      where: { active: true, name: { contains: term, mode: 'insensitive' } },
      select: { ...venueSummarySelect, borough: true },
      take: 60,
    }),
    anchor ? boroughAround(anchor) : null,
  ]);
  const now = new Date();
  const ranked = rows
    .map((v) => {
      // On foot, as lists count it: over a bridge where a river's in the way (B-50).
      const far = anchor ? howFar(anchor, side, { lat: v.latitude, lng: v.longitude }, v.borough) : null;
      const starts = v.name.toLowerCase().startsWith(q.toLowerCase()) ? 0 : 1;
      return { v, far, starts };
    })
    // Nearest first, and a place no walk reaches after the ones you can walk to.
    .sort((a, b) => a.starts - b.starts || reach(a.far) - reach(b.far) || a.v.name.localeCompare(b.v.name))
    .slice(0, 25);
  res.json({
    venues: ranked.map(({ v, far }) => ({
      venue: venueSummary(v),
      distanceMeters: far === null ? null : Math.round(far.meters),
      walkMinutes: far?.walkMinutes ?? null,
      hours: hoursStatus(v.weeklyHours, now),
    })),
  });
});

export const getVenue = handler('Get venue', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const id = paramId(req);
  const venue = await prisma.venue.findUnique({
    where: { id },
    select: { ...venueSummarySelect, borough: true, website: true, phone: true, active: true, features: true },
  });
  if (!venue || !venue.active) fail(404, 'VENUE_NOT_FOUND', 'Place not found');
  const anchor = anchorFrom(req);
  const now = new Date();
  const blocked = Array.from(await getBlockedIds(userId));

  // The engine explains this one place exactly as it would in a list.
  const [{ items }, tagRows, myTags, dismissal, myPlan] = await Promise.all([
    recommend({ userId, mode: 'explore', anchor, venueIds: [id], at: now }),
    prisma.venueTag.groupBy({ by: ['tag'], where: { venueId: id, userId: { notIn: blocked } }, _count: { _all: true } }),
    prisma.venueTag.findMany({ where: { venueId: id, userId }, select: { tag: true }, orderBy: { tag: 'asc' } }),
    prisma.dismissal.findUnique({ where: { userId_venueId: { userId, venueId: id } }, select: { reason: true } }),
    prisma.plan.findFirst({ where: { userId, venueId: id, expiresAt: { gt: now } }, select: { id: true } }),
  ]);
  const item = items[0];
  const v = venue!;

  const position = Number(queryString(req, 'position') ?? NaN); // validated by logEvent
  logEvent(userId, { type: 'open', surface: queryString(req, 'surface'), requestId: queryString(req, 'requestId'), position });

  res.json({
    venue: { ...venueSummary(v), borough: v.borough, website: v.website, phone: v.phone, features: v.features },
    hours: hoursStatus(v.weeklyHours, now),
    // Can you still go tonight? False means plan another night (null: hours unknown).
    openTonight: openTonight(v.weeklyHours, now),
    schedule: weeklySchedule(v.weeklyHours),
    distanceMeters: item?.distanceMeters ?? null,
    walkMinutes: item?.walkMinutes ?? null,
    reasons: item?.reasons ?? [],
    social: item?.social ?? { going: [], loved: [], liked: [], saved: [], circleCount: null },
    // Your own tags, so rating again starts from what you said.
    viewer: {
      ...(item?.viewer ?? { saved: false, rating: null, planned: false }),
      dismissed: dismissal !== null,
      planId: myPlan?.id ?? null,
      tags: myTags.map((t) => t.tag),
    },
    tags: tagRows
      .filter((t) => t._count._all >= TAG_MIN_PEOPLE)
      .map((t) => ({ key: t.tag, label: VENUE_TAGS.find((x) => x.key === t.tag)?.label ?? t.tag, count: t._count._all }))
      .sort((a, b) => b.count - a.count),
    attribution: 'Place data © OpenStreetMap contributors. Categories in part © Foursquare Labs, Inc.',
  });
});

function actionContext(body: unknown) {
  const b = (body ?? {}) as Record<string, unknown>;
  return {
    surface: typeof b.surface === 'string' ? b.surface : null,
    requestId: typeof b.requestId === 'string' ? b.requestId : null,
    // A rank, as events store it: a whole number under 1,000.
    position: typeof b.position === 'number' && Number.isInteger(b.position) && b.position >= 0 && b.position < 1000 ? b.position : null,
  };
}

export const saveVenue = handler('Save venue', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const venueId = paramId(req);
  await requireVenue(venueId);
  // ON CONFLICT DO NOTHING: a double tap is a no-op. (An upsert with an empty
  // update reads then inserts, so two at once failed on the unique index.)
  await prisma.save.createMany({ data: [{ userId, venueId }], skipDuplicates: true });
  logEvent(userId, { type: 'save', ...actionContext(req.body) });
  res.status(204).end();
});

export const unsaveVenue = handler('Unsave venue', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const venueId = paramId(req);
  await prisma.save.deleteMany({ where: { userId, venueId } });
  logEvent(userId, { type: 'unsave', ...actionContext(req.body) });
  res.status(204).end();
});

// Rating a place means you've been: it leaves your want-to-go list.
export const rateVenue = handler('Rate venue', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const venueId = paramId(req);
  const value = req.body?.value;
  if (!['loved', 'liked', 'meh'].includes(value)) fail(400, 'INVALID_RATING', 'value must be loved, liked or meh');
  await requireVenue(venueId);
  await prisma.$transaction([
    prisma.rating.upsert({
      where: { userId_venueId: { userId, venueId } },
      create: { userId, venueId, value: value as RatingValue },
      update: { value: value as RatingValue },
    }),
    prisma.save.deleteMany({ where: { userId, venueId } }),
    prisma.dismissal.deleteMany({ where: { userId, venueId } }),
  ]);
  logEvent(userId, { type: 'rate', ...actionContext(req.body) });
  res.status(204).end();
});

export const unrateVenue = handler('Unrate venue', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const venueId = paramId(req);
  // The tags were said with the rating ("What was it like?"), so they go with it.
  await prisma.$transaction(async (tx) => {
    await lockPerson(tx, userId);
    await tx.rating.deleteMany({ where: { userId, venueId } });
    await tx.venueTag.deleteMany({ where: { userId, venueId } });
  });
  res.status(204).end();
});

// "Not for me": hidden from your picks. A "closed" reason also files a report.
export const dismissVenue = handler('Dismiss venue', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const venueId = paramId(req);
  const reason = req.body?.reason ?? null;
  if (reason !== null && !(DISMISS_REASONS as readonly string[]).includes(reason)) {
    fail(400, 'INVALID_REASON', `reason must be one of ${DISMISS_REASONS.join(', ')}`);
  }
  await requireVenue(venueId);
  await prisma.$transaction([
    prisma.dismissal.upsert({
      where: { userId_venueId: { userId, venueId } },
      create: { userId, venueId, reason },
      update: { reason },
    }),
    prisma.save.deleteMany({ where: { userId, venueId } }),
    ...(reason === 'closed' ? [prisma.venueReport.create({ data: { userId, venueId, kind: 'closed' } })] : []),
  ]);
  logEvent(userId, { type: 'dismiss', ...actionContext(req.body) });
  res.status(204).end();
});

export const undismissVenue = handler('Undismiss venue', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const venueId = paramId(req);
  await prisma.dismissal.deleteMany({ where: { userId, venueId } });
  // Undo right after hiding names the list and rank the hide came from: that
  // hide didn't happen, so the quality report shouldn't count it. "Show again"
  // later sends neither, and the hide stays on that list's record.
  const { requestId, position } = actionContext(req.body);
  if (isUuid(requestId) && position !== null) {
    await prisma.event.deleteMany({ where: { userId, type: 'dismiss', requestId, position } });
  }
  res.status(204).end();
});

// Next-day chips: replaces this person's tags for the place. Tags are said
// with a rating ("What was it like?") and go when it does, so a place you
// haven't rated takes none: otherwise a removal that lands between a rating
// and its tags leaves tags counting toward the place's with no rating.
export const tagVenue = handler('Tag venue', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const venueId = paramId(req);
  const tags = req.body?.tags;
  if (!Array.isArray(tags) || tags.length > VENUE_TAGS.length || !tags.every(isValidVenueTag)) {
    fail(400, 'INVALID_TAGS', 'tags must be a list of known tag keys');
  }
  await requireVenue(venueId);
  const unique = Array.from(new Set(tags as string[]));
  // Taking turns per person: two saves at once leave one set, not both merged.
  // Removing a rating takes the same turn, so it can't land between this
  // check and the write.
  await prisma.$transaction(async (tx) => {
    await lockPerson(tx, userId);
    if (unique.length > 0) {
      const rated = await tx.rating.findUnique({ where: { userId_venueId: { userId, venueId } }, select: { userId: true } });
      if (!rated) fail(409, 'NOT_RATED', 'Rate this place first: what it was like goes with a rating');
    }
    await tx.venueTag.deleteMany({ where: { userId, venueId } });
    await tx.venueTag.createMany({ data: unique.map((tag) => ({ userId, venueId, tag })), skipDuplicates: true });
  });
  res.status(204).end();
});

export const reportVenue = handler('Report venue', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const venueId = paramId(req);
  const kind = req.body?.kind;
  if (!(REPORT_KINDS as readonly string[]).includes(kind)) {
    fail(400, 'INVALID_REPORT', `kind must be one of ${REPORT_KINDS.join(', ')}`);
  }
  // Long notes are cut rather than refused (the app doesn't count), by code
  // point so an emoji isn't split into half a surrogate pair.
  const raw = bodyString(req.body, 'note', { optional: true });
  const note = raw ? Array.from(raw).slice(0, 500).join('') : null;
  await requireVenue(venueId);
  await prisma.venueReport.create({ data: { userId, venueId, kind, note } });
  res.status(204).end();
});
