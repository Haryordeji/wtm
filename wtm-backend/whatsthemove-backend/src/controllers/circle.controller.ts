// GET /api/circle: the Friends tab. "What's happening in my circle?"
//
// Not a chronological feed (that looks dead with few friends). Three blocks:
// tonight's plans, open group picks, and the places your friends love,
// ranked for you by the same engine as Tonight.

import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';
import { handler, queryNumber, requireUserId } from '../utils/http.util';
import { isValidLatLng } from '../utils/geo.util';
import { getViewerGraph } from '../services/social-graph.service';
import { recommend } from '../services/recommendation/engine';
import { plansTonightFor } from './plan.controller';
import { activePicksFor } from './group-pick.controller';

const FAVORITES_LIMIT = 20;
const FAVORITES_POOL = 300;

export const getCircle = handler('Get circle', async (req: Request, res: Response) => {
  const userId = requireUserId(req);
  const lat = queryNumber(req, 'lat');
  const lng = queryNumber(req, 'lng');
  const anchor = lat !== null && lng !== null && isValidLatLng(lat, lng) ? { lat, lng } : null;

  const graph = await getViewerGraph(userId);
  const visible = Array.from(graph.visibleFriendIds);

  // Places your friends loved, liked or saved, most recent first.
  const [ratings, saves, incoming, plans, picks] = await Promise.all([
    prisma.rating.findMany({
      where: { userId: { in: visible }, value: { in: ['loved', 'liked'] }, venue: { active: true } },
      orderBy: { updatedAt: 'desc' },
      take: FAVORITES_POOL,
      select: { venueId: true },
    }),
    prisma.save.findMany({
      where: { userId: { in: visible }, venue: { active: true } },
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
      .filter((i) => i.viewer.rating === null)
      .sort((a, b) => b.score - a.score)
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
