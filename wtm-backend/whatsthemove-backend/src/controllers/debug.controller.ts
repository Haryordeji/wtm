import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';
import { computeSocialScore } from '../services/social-graph.service';
import { getFriendTiers } from '../services/friend-tier-cache';
import { PRESENCE_GRACE_MIN } from '../constants/presence';

// ============================================================================
// GET /api/debug/social-score?userId=<id>
//
// Dev-only. Returns the raw social-signal computation for every venue that
// currently has active presence, so we can eyeball the math before wiring it
// into /api/venues/recommendations. Exposes tier sizes + per-venue tier
// counts + raw_social + normalized S_social so hand-calculated expectations
// are easy to verify.
// ============================================================================
export const debugSocialScore = async (req: Request, res: Response) => {
  if (process.env.NODE_ENV === 'production') {
    return res.status(404).json({
      error: { message: 'Not found', code: 'NOT_FOUND' },
    });
  }

  const userId = (req.query.userId as string) || '';
  if (!userId) {
    return res.status(400).json({
      error: { message: 'userId query param required', code: 'MISSING_USER_ID' },
    });
  }

  const user = await prisma.user.findUnique({
    where: { id: userId },
    select: { id: true },
  });
  if (!user) {
    return res.status(404).json({
      error: { message: 'User not found', code: 'USER_NOT_FOUND' },
    });
  }

  // Snapshot of live presences across the system (grace-filtered).
  const graceCutoff = new Date(Date.now() - PRESENCE_GRACE_MIN * 60 * 1000);
  const presences = await prisma.presence.findMany({
    where: { active: true, lastSeenAt: { gte: graceCutoff } },
    include: { venue: { select: { id: true, name: true } } },
  });

  // Group userIds by venueId + keep a venueId → name lookup for the response.
  const barPresence = new Map<string, string[]>();
  const venueNames = new Map<string, string>();
  for (const p of presences) {
    const bucket = barPresence.get(p.venueId);
    if (bucket) {
      bucket.push(p.userId);
    } else {
      barPresence.set(p.venueId, [p.userId]);
    }
    venueNames.set(p.venueId, p.venue.name);
  }

  const tiers = await getFriendTiers(userId);
  const scores = await computeSocialScore(userId, barPresence);

  const venues: Array<{
    venueId: string;
    venueName: string;
    presentUserCount: number;
    tier1Count: number;
    tier2Count: number;
    tier3Count: number;
    rawSocial: number;
    sSocial: number;
  }> = [];

  for (const [venueId, users] of barPresence.entries()) {
    const score = scores.get(venueId) ?? 0;
    let tier1Count = 0;
    let tier2Count = 0;
    let tier3Count = 0;
    for (const p of users) {
      if (p === userId) continue;
      if (tiers.tier1.has(p)) tier1Count++;
      else if (tiers.tier2.has(p)) tier2Count++;
      else if (tiers.tier3.has(p)) tier3Count++;
    }
    const rawSocial = tier1Count * 1.0 + tier2Count * 0.4 + tier3Count * 0.15;
    venues.push({
      venueId,
      venueName: venueNames.get(venueId) || '(unknown)',
      presentUserCount: users.length,
      tier1Count,
      tier2Count,
      tier3Count,
      rawSocial,
      sSocial: score,
    });
  }

  venues.sort((a, b) => b.sSocial - a.sSocial);

  return res.json({
    userId,
    tierSizes: {
      tier1: tiers.tier1.size,
      tier2: tiers.tier2.size,
      tier3: tiers.tier3.size,
    },
    venues,
  });
};
