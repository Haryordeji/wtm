// GET /api/circle: the Friends tab. "What's happening in my circle?"
//
// Not a chronological feed (that looks dead with few friends). Three blocks:
// tonight's plans, open group picks, and the places your friends love,
// ranked for you by the same engine as Tonight.

import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';
import { handler, requestLocation, requireUserId } from '../utils/http.util';
import { getViewerGraph } from '../services/social-graph.service';
import { recommend } from '../services/recommendation/engine';
import { plansTonightFor } from './plan.controller';
import { activePicksFor } from './group-pick.controller';

const FAVORITES_LIMIT = 20;
const FAVORITES_POOL = 300;

export const getCircle = handler('Get circle', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const anchor = requestLocation(req);

  const graph = await getViewerGraph(userId);
  const visible = Array.from(graph.visibleFriendIds);

  // Places your friends loved, liked or saved, most recent first. Not ones
  // you dismissed: the engine only skips dismissals when it picks candidates
  // itself, and here it's handed explicit venue ids.
  const notDismissed = { active: true, dismissals: { none: { userId } } };
  const [ratings, saves, incoming, plans, picks] = await Promise.all([
    prisma.rating.findMany({
      where: { userId: { in: visible }, value: { in: ['loved', 'liked'] }, venue: notDismissed },
      orderBy: { updatedAt: 'desc' },
      take: FAVORITES_POOL,
      select: { venueId: true },
    }),
    prisma.save.findMany({
      where: { userId: { in: visible }, venue: notDismissed },
      orderBy: { createdAt: 'desc' },
      take: FAVORITES_POOL,
      select: { venueId: true },
    }),
    prisma.friendship.count({ where: { addresseeId: userId, status: 'pending', requesterId: { notIn: Array.from(graph.blocked) } } }),
    plansTonightFor(userId),
    activePicksFor(userId),
  ]);
  const venueIds = Array.from(new Set([...ratings, ...saves].map((r) => r.venueId)));

  let favorites: Awaited<ReturnType<typeof recommend>>['items'] = [];
  if (venueIds.length) {
    const { items } = await recommend({ userId, mode: 'explore', anchor, venueIds });
    favorites = items
      // Your own been places aren't news; keep the ones you haven't rated.
      // (already in ranked order)
      .filter((i) => i.viewer.rating === null)
      .slice(0, FAVORITES_LIMIT);
  }

  res.json({
    friendCount: graph.friendIds.length,
    incomingRequestCount: incoming,
    plans,
    picks,
    favorites,
  });
});
