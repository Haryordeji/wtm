// Interaction events: how we'll know whether recommendations are any good.
//
// The server keeps each list it served: the reason kinds at each rank, keyed
// by requestId, but not which places (D-031). The app reports impressions (a
// pick was on screen) and light actions (share, directions) with the
// requestId and rank they came from; the server logs the actions it handles
// itself (save, rate, dismiss, plan, open) with the requestId and rank the
// app sends. `npm run quality` joins the two. No coordinates, ever. After
// EVENTS.VENUE_DAYS an event forgets its place; rows older than
// EVENTS.RETENTION_DAYS are deleted.

import { Request, Response } from 'express';
import { Prisma } from '@prisma/client';
import prisma from '../utils/prisma.util';
import { fail, handler, isUuid, requireUserId } from '../utils/http.util';
import { EVENTS } from '../constants/recommendation';

type EventType = (typeof EVENTS.TYPES)[number];

interface EventInput {
  type: string;
  venueId?: string | null;
  surface?: string | null;
  requestId?: string | null;
  position?: number | null;
}

function clean(e: EventInput) {
  return {
    type: e.type,
    venueId: isUuid(e.venueId) ? e.venueId : null,
    surface: e.surface && (EVENTS.SURFACES as readonly string[]).includes(e.surface) ? e.surface : null,
    requestId: isUuid(e.requestId) ? e.requestId : null,
    position: typeof e.position === 'number' && Number.isInteger(e.position) && e.position >= 0 && e.position < 1000 ? e.position : null,
  };
}

// Fire-and-forget from other controllers: logging must never fail a request.
export function logEvent(userId: string, e: EventInput & { type: EventType }) {
  prisma.event.create({ data: { userId, ...clean(e) } }).catch((error) => console.error('Log event error:', error));
}

export const postEvents = handler('Post events', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const events = req.body?.events;
  if (!Array.isArray(events) || events.length === 0 || events.length > EVENTS.MAX_BATCH) {
    fail(400, 'INVALID_EVENTS', `events must be a list of 1-${EVENTS.MAX_BATCH} items`);
  }
  // Only what the client is the source of truth for.
  const clientTypes = ['impression', 'share', 'directions'];
  const rows = (events as EventInput[])
    .filter((e) => e && typeof e.type === 'string' && clientTypes.includes(e.type))
    .map((e) => ({ userId, ...clean(e) }));
  if (rows.length) await prisma.event.createMany({ data: rows });
  res.status(202).json({ accepted: rows.length });
});

export interface ServedListInput {
  mode: string;
  phase: string | null;
  anchorKind: string;
  areaSlug: string | null;
  vibe: string | null;
  candidateCount: number;
  items: Array<{ reasons: string[] }>;
}

// The list as served, fire and forget like logEvent.
export function logServed(userId: string, requestId: string, list: ServedListInput) {
  prisma.servedList
    .create({ data: { id: requestId, userId, ...list, items: list.items as unknown as Prisma.InputJsonValue } })
    .catch((error) => console.error('Log served list error:', error));
}

export async function pruneOldEvents() {
  const forget = new Date(Date.now() - EVENTS.VENUE_DAYS * 86_400_000);
  await prisma.event.updateMany({ where: { createdAt: { lt: forget }, venueId: { not: null } }, data: { venueId: null } });
  const cutoff = new Date(Date.now() - EVENTS.RETENTION_DAYS * 86_400_000);
  const { count } = await prisma.event.deleteMany({ where: { createdAt: { lt: cutoff } } });
  const lists = await prisma.servedList.deleteMany({ where: { createdAt: { lt: cutoff } } });
  if (count || lists.count) console.log(`Pruned ${count} events and ${lists.count} served lists older than ${EVENTS.RETENTION_DAYS} days`);
}
