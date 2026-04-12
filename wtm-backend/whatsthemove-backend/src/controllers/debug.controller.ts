import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';
import { computeSocialScore } from '../services/social-graph.service';
import { getFriendTiers } from '../services/friend-tier-cache';
import {
  computeCrowdScoreDebug,
  loadAffinityMatrices,
} from '../services/crowd-affinity.service';
import {
  computeBarFitDebug,
  loadBarProfiles,
} from '../services/bar-profile.service';
import { buildAffinityMatrices } from '../jobs/affinity-matrix.job';
import { buildBarProfiles } from '../jobs/bar-profile.job';
import { PRESENCE_GRACE_MIN } from '../constants/presence';
import { DEMO_FIELDS } from '../constants/recommendation';

// Shared helper: snapshot of live presences keyed by venueId. Used by every
// debug scorer since they all need the same presence shape.
async function loadPresenceSnapshot(): Promise<{
  barPresence: Map<string, string[]>;
  venueNames: Map<string, string>;
}> {
  const graceCutoff = new Date(Date.now() - PRESENCE_GRACE_MIN * 60 * 1000);
  const presences = await prisma.presence.findMany({
    where: { active: true, lastSeenAt: { gte: graceCutoff } },
    include: { venue: { select: { id: true, name: true } } },
  });
  const barPresence = new Map<string, string[]>();
  const venueNames = new Map<string, string>();
  for (const p of presences) {
    const bucket = barPresence.get(p.venueId);
    if (bucket) bucket.push(p.userId);
    else barPresence.set(p.venueId, [p.userId]);
    venueNames.set(p.venueId, p.venue.name);
  }
  return { barPresence, venueNames };
}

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

// ============================================================================
// GET /api/debug/crowd-score?userId=<id>
//
// Dev-only. Returns per-venue S_crowd plus the raw pairwise affinities that
// went into it, so we can hand-verify the matrix math.
// ============================================================================
export const debugCrowdScore = async (req: Request, res: Response) => {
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

  const { barPresence, venueNames } = await loadPresenceSnapshot();
  const matrices = await loadAffinityMatrices();
  const debug = await computeCrowdScoreDebug(userId, barPresence);

  const venues: Array<{
    venueId: string;
    venueName: string;
    presentUserCount: number;
    sCrowd: number;
    pairwise: Array<{ peerId: string; affinity: number; fieldsUsed: number }>;
  }> = [];
  for (const [venueId, { sCrowd, pairwise }] of debug.entries()) {
    venues.push({
      venueId,
      venueName: venueNames.get(venueId) || '(unknown)',
      presentUserCount: barPresence.get(venueId)?.length ?? 0,
      sCrowd,
      pairwise,
    });
  }
  venues.sort((a, b) => b.sCrowd - a.sCrowd);

  const matrixSummary: Record<string, { values: number; edgeCount: number; sparseRows: number }> = {};
  for (const field of DEMO_FIELDS) {
    const m = matrices.get(field);
    matrixSummary[field] = m
      ? { values: m.values.length, edgeCount: m.edgeCount, sparseRows: m.sparseRows.length }
      : { values: 0, edgeCount: 0, sparseRows: 0 };
  }

  return res.json({ userId, matrices: matrixSummary, venues });
};

// ============================================================================
// POST /api/debug/rebuild-affinity
//
// Dev-only. Kicks off an immediate affinity matrix rebuild so you can test
// without waiting for the nightly cron. Responds with the per-field summary.
// ============================================================================
// ============================================================================
// GET /api/debug/barfit-score?userId=<id>&venueIds=<csv?>
//
// Dev-only. Returns the per-venue S_barfit plus its prefSim/demoSim split,
// fan count, and a cold-bar flag so neutral-fallback cases are obvious.
// `venueIds` query is optional — when omitted, scores every venue with a
// profile in the cache.
// ============================================================================
export const debugBarfitScore = async (req: Request, res: Response) => {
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

  const csv = (req.query.venueIds as string | undefined) || '';
  const venueIdsRaw = csv
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
  const venueIds = venueIdsRaw.length > 0 ? venueIdsRaw : undefined;

  const breakdowns = await computeBarFitDebug(userId, venueIds);

  // Attach venue names for human-readability.
  const ids = breakdowns.map((b) => b.venueId);
  const venues =
    ids.length > 0
      ? await prisma.venue.findMany({
          where: { id: { in: ids } },
          select: { id: true, name: true },
        })
      : [];
  const nameById = new Map(venues.map((v) => [v.id, v.name]));

  const payload = breakdowns
    .map((b) => ({
      venueId: b.venueId,
      venueName: nameById.get(b.venueId) || '(unknown)',
      fanCount: b.fanCount,
      isCold: b.isCold,
      prefSim: b.prefSim,
      demoSim: b.demoSim,
      demoFieldsUsed: b.demoFieldsUsed,
      sBarfit: b.sBarfit,
    }))
    .sort((a, b) => b.sBarfit - a.sBarfit);

  const profiles = await loadBarProfiles();
  return res.json({
    userId,
    profileCount: profiles.size,
    venues: payload,
  });
};

// ============================================================================
// POST /api/debug/rebuild-bar-profiles
//
// Dev-only. Triggers an immediate bar-profile rebuild; mirrors the affinity
// rebuild endpoint.
// ============================================================================
export const debugRebuildBarProfiles = async (req: Request, res: Response) => {
  if (process.env.NODE_ENV === 'production') {
    return res.status(404).json({
      error: { message: 'Not found', code: 'NOT_FOUND' },
    });
  }
  try {
    const profiles = await buildBarProfiles();
    return res.json({
      ok: true,
      profileCount: profiles.length,
      profiles: profiles.map((p) => ({
        venueId: p.venueId,
        fanCount: p.fanCount,
        prefQuestions: Object.keys(p.preferenceDistribution).length,
        demoFields: Object.keys(p.demographicDistribution).length,
      })),
    });
  } catch (err: any) {
    console.error('[debug/rebuild-bar-profiles] failed:', err);
    return res.status(500).json({
      error: { message: err?.message || 'rebuild failed', code: 'REBUILD_FAILED' },
    });
  }
};

export const debugRebuildAffinity = async (req: Request, res: Response) => {
  if (process.env.NODE_ENV === 'production') {
    return res.status(404).json({
      error: { message: 'Not found', code: 'NOT_FOUND' },
    });
  }
  try {
    const matrices = await buildAffinityMatrices();
    return res.json({
      ok: true,
      matrices: matrices.map((m) => ({
        field: m.field,
        values: m.values.length,
        edgeCount: m.edgeCount,
        sparseRows: m.sparseRows.length,
      })),
    });
  } catch (err: any) {
    console.error('[debug/rebuild-affinity] failed:', err);
    return res.status(500).json({
      error: { message: err?.message || 'rebuild failed', code: 'REBUILD_FAILED' },
    });
  }
};
