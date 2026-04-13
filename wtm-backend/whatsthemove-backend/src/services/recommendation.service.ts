import prisma from '../utils/prisma.util';
import {
  W_SOCIAL,
  W_CROWD,
  W_BARFIT,
} from '../constants/recommendation';
import { PRESENCE_GRACE_MIN } from '../constants/presence';
import { computeSocialScore } from './social-graph.service';
import { getFriendTiers } from './friend-tier-cache';
import { computeCrowdScore } from './crowd-affinity.service';
import { computeBarFitScore } from './bar-profile.service';

// ============================================================================
// Recommendation scoring engine (spec §6)
//
//   Score(U, B) = W_SOCIAL·S_social + W_CROWD·S_crowd + W_BARFIT·S_barfit
//
// This is the real assembly point for the three components built in
// Phases 6–8. Everything above only computed the pieces — here we fetch
// one presence snapshot, ship it to all three scorers, combine + sort.
// ============================================================================

// Pre-filter radius applied only when user coords are given. Wider than the
// 3-mile cut the legacy endpoint used so the scoring engine has a reasonable
// candidate pool in sparse neighborhoods. We fall back to the full set if
// fewer than 10 venues land inside it.
const PREFILTER_RADIUS_MI = 10;
const MIN_CANDIDATES_FOR_PREFILTER = 10;
const DEFAULT_LIMIT = 10;

// ---------------------------------------------------------------------------
// Haversine distance (miles). Duplicated from venue.controller to keep the
// service module self-contained; would be worth extracting to a shared util
// if a fourth copy shows up.
// ---------------------------------------------------------------------------
function haversineDistanceMiles(
  lat1: number,
  lon1: number,
  lat2: number,
  lon2: number
): number {
  const R = 3958.8;
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLon = toRad(lon2 - lon1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLon / 2) ** 2;
  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

// ---------------------------------------------------------------------------
// Output shape
// ---------------------------------------------------------------------------

export interface FriendAtVenue {
  userId: string;
  handle: string;
  firstName: string;
}

export interface ScoredVenue {
  // Keep `id` (not `venueId`) so the existing iOS APIVenue Codable decoder
  // keeps working without a Phase-10 schema churn.
  id: string;
  name: string;
  address: string;
  neighborhood: string | null;
  latitude: number;
  longitude: number;
  rating: number | null;
  totalRatings: number | null;
  priceLevel: number | null;
  types: string[];
  phoneNumber: string | null;
  website: string | null;
  openingHours: unknown;

  // New scoring surface
  score: number;
  socialScore: number;
  crowdScore: number;
  barfitScore: number;
  distanceMiles: number | null;
  friendsHere: FriendAtVenue[];
  friendsHereCount: number;
  totalPeopleHere: number;
  matchReasons: string[];

  // Legacy field for the pre-Phase-10 iOS client. Synthesized from `score`
  // scaled to 0–100; iOS will display this until Phase 10 swaps to the
  // component breakdown. Remove once iOS stops reading it.
  matchPercentage: number;
}

export interface RecommendationOptions {
  lat?: number;
  lng?: number;
  limit?: number;
}

// ---------------------------------------------------------------------------
// Main entrypoint
// ---------------------------------------------------------------------------
export async function getRecommendations(
  userId: string,
  opts: RecommendationOptions = {}
): Promise<ScoredVenue[]> {
  const limit = Math.max(1, Math.min(50, opts.limit ?? DEFAULT_LIMIT));
  const hasCoords =
    typeof opts.lat === 'number' &&
    typeof opts.lng === 'number' &&
    !Number.isNaN(opts.lat) &&
    !Number.isNaN(opts.lng);

  // ----- Step 1: load venues ------------------------------------------------
  const allVenues = await prisma.venue.findMany({
    where: { businessStatus: 'OPERATIONAL' },
    select: {
      id: true,
      name: true,
      address: true,
      neighborhood: true,
      latitude: true,
      longitude: true,
      rating: true,
      totalRatings: true,
      priceLevel: true,
      types: true,
      phoneNumber: true,
      website: true,
      openingHours: true,
    },
  });

  // Optional prefilter. Kept permissive: if fewer than MIN_CANDIDATES_FOR_PREFILTER
  // venues land in radius, widen back to the full set so the user still sees
  // results in sparse areas (same pattern as the legacy endpoint).
  let candidates = allVenues;
  if (hasCoords) {
    const nearby = allVenues.filter(
      (v) =>
        haversineDistanceMiles(opts.lat!, opts.lng!, v.latitude, v.longitude) <=
        PREFILTER_RADIUS_MI
    );
    if (nearby.length >= MIN_CANDIDATES_FOR_PREFILTER) {
      candidates = nearby;
    }
  }

  // ----- Step 2: live presence snapshot ------------------------------------
  // One query gets us:
  //   - `barPresence: Map<venueId, userId[]>` for social/crowd scoring
  //   - the user's current venue (to exclude)
  //   - friend-display data (handle/firstName) for the friendsHere bubbles
  const graceCutoff = new Date(Date.now() - PRESENCE_GRACE_MIN * 60 * 1000);
  const presences = await prisma.presence.findMany({
    where: { active: true, lastSeenAt: { gte: graceCutoff } },
    include: {
      user: { select: { id: true, handle: true, firstName: true } },
    },
  });

  const barPresence = new Map<string, string[]>();
  const userMeta = new Map<string, { handle: string; firstName: string }>();
  let userCurrentVenueId: string | null = null;
  for (const p of presences) {
    const bucket = barPresence.get(p.venueId);
    if (bucket) bucket.push(p.userId);
    else barPresence.set(p.venueId, [p.userId]);
    userMeta.set(p.userId, { handle: p.user.handle, firstName: p.user.firstName });
    if (p.userId === userId) userCurrentVenueId = p.venueId;
  }

  // ----- Step 3: exclude user's current bar (spec §6.2) --------------------
  if (userCurrentVenueId) {
    candidates = candidates.filter((v) => v.id !== userCurrentVenueId);
  }

  // Narrow the presence map to candidate venues only — the social/crowd
  // scorers don't need to work on venues we're not going to rank.
  const candidateIds = new Set(candidates.map((v) => v.id));
  const candidatePresence = new Map<string, string[]>();
  for (const [venueId, users] of barPresence.entries()) {
    if (candidateIds.has(venueId)) candidatePresence.set(venueId, users);
  }

  // ----- Step 4: compute the three components in parallel ------------------
  // `computeBarFitScore` always returns 0.5 for venues not in the profile
  // cache (cold-bar fallback is internal), so passing `[...candidateIds]`
  // gives us an entry for every venue we're going to rank.
  const [socialScores, crowdScores, barfitScores, friendTiers] = await Promise.all([
    computeSocialScore(userId, candidatePresence),
    computeCrowdScore(userId, candidatePresence),
    computeBarFitScore(userId, [...candidateIds]),
    getFriendTiers(userId),
  ]);

  // ----- Step 5: assemble + sort -------------------------------------------
  const scored: ScoredVenue[] = candidates.map((v) => {
    const s_social = socialScores.get(v.id) ?? 0;
    const s_crowd = crowdScores.get(v.id) ?? 0;
    const s_barfit = barfitScores.get(v.id) ?? 0.5;
    const score = W_SOCIAL * s_social + W_CROWD * s_crowd + W_BARFIT * s_barfit;

    const presentUsers = candidatePresence.get(v.id) ?? [];
    const totalPeopleHere = presentUsers.length;

    // friendsHere = tier1 friends currently at this bar, excluding self
    const friendsHere: FriendAtVenue[] = [];
    for (const p of presentUsers) {
      if (p === userId) continue;
      if (!friendTiers.tier1.has(p)) continue;
      const meta = userMeta.get(p);
      if (!meta) continue;
      friendsHere.push({ userId: p, handle: meta.handle, firstName: meta.firstName });
    }

    const distanceMiles = hasCoords
      ? haversineDistanceMiles(opts.lat!, opts.lng!, v.latitude, v.longitude)
      : null;

    const matchReasons = buildMatchReasons({
      friendsHereCount: friendsHere.length,
      crowdScore: s_crowd,
      barfitScore: s_barfit,
      distanceMiles,
    });

    return {
      id: v.id,
      name: v.name,
      address: v.address,
      neighborhood: v.neighborhood,
      latitude: v.latitude,
      longitude: v.longitude,
      rating: v.rating,
      totalRatings: v.totalRatings,
      priceLevel: v.priceLevel,
      types: v.types,
      phoneNumber: v.phoneNumber,
      website: v.website,
      openingHours: v.openingHours,
      score,
      socialScore: s_social,
      crowdScore: s_crowd,
      barfitScore: s_barfit,
      distanceMiles,
      friendsHere,
      friendsHereCount: friendsHere.length,
      totalPeopleHere,
      matchReasons,
      matchPercentage: Math.round(score * 100),
    };
  });

  // Primary sort by score, tiebreak by distance (closer first) when coords
  // are given, else by name. Without a tiebreaker, cold-start users where
  // every bar ties at the neutral 0.05 score get "whatever Prisma findMany
  // returned first" — which is insertion order of the seed CSV.
  scored.sort((a, b) => {
    const byScore = b.score - a.score;
    if (byScore !== 0) return byScore;
    const da = a.distanceMiles ?? Number.POSITIVE_INFINITY;
    const db = b.distanceMiles ?? Number.POSITIVE_INFINITY;
    if (da !== db) return da - db;
    return a.name.localeCompare(b.name);
  });
  return scored.slice(0, limit);
}

// ---------------------------------------------------------------------------
// matchReasons — lightweight rule-based badges. The rules are intentionally
// mutually inclusive so a bar can surface multiple reasons ("2 friends here"
// + "Matches your vibe"). iOS will pick the top 1–2 to render.
// ---------------------------------------------------------------------------
function buildMatchReasons(args: {
  friendsHereCount: number;
  crowdScore: number;
  barfitScore: number;
  distanceMiles: number | null;
}): string[] {
  const reasons: string[] = [];
  if (args.friendsHereCount > 0) {
    reasons.push(
      `${args.friendsHereCount} friend${args.friendsHereCount === 1 ? '' : 's'} here`
    );
  }
  if (args.crowdScore > 0.6) reasons.push('Popular with people like you');
  if (args.barfitScore > 0.6) reasons.push('Matches your vibe');
  if (args.distanceMiles !== null && args.distanceMiles < 0.5) {
    reasons.push('Right around the corner');
  }
  return reasons;
}
