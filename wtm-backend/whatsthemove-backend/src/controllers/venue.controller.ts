import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';
import { getRecommendations as scoreRecommendations } from '../services/recommendation.service';

// ============================================================================
// HAVERSINE DISTANCE HELPER
// Returns the great-circle distance between two coordinates in miles.
// ============================================================================
function haversineDistanceMiles(
  lat1: number, lon1: number,
  lat2: number, lon2: number
): number {
  const R = 3958.8; // Earth's radius in miles
  const toRad = (deg: number) => (deg * Math.PI) / 180;

  const dLat = toRad(lat2 - lat1);
  const dLon = toRad(lon2 - lon1);

  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLon / 2) ** 2;

  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

// ============================================================================
// GET VENUE RECOMMENDATIONS
//
// Query params (all optional):
//   lat    — user's current latitude  (float)
//   lng    — user's current longitude (float)
//   limit  — max venues to return (default 10, clamped [1, 50])
//   legacy — if "true", return the pre-scoring-engine random placeholder
//            output for comparison. Useful for A/B eyeballing while the
//            new ranking beds in.
//
// Production path delegates to `recommendation.service.getRecommendations`,
// which combines S_social + S_crowd + S_barfit per spec §6.
// ============================================================================
const LEGACY_RADIUS_MILES = 3;
const LEGACY_COUNT = 4;

export const getRecommendations = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;

    const userLat = req.query.lat ? parseFloat(req.query.lat as string) : NaN;
    const userLng = req.query.lng ? parseFloat(req.query.lng as string) : NaN;
    const hasValidCoords = !isNaN(userLat) && !isNaN(userLng);

    if (req.query.legacy === 'true') {
      return getRecommendationsLegacy(
        req,
        res,
        hasValidCoords ? userLat : null,
        hasValidCoords ? userLng : null
      );
    }

    const limitRaw = req.query.limit ? parseInt(req.query.limit as string, 10) : NaN;
    const limit = Number.isFinite(limitRaw) && limitRaw > 0 ? limitRaw : undefined;

    const venues = await scoreRecommendations(userId, {
      lat: hasValidCoords ? userLat : undefined,
      lng: hasValidCoords ? userLng : undefined,
      limit,
    });

    return res.json({ venues });
  } catch (error) {
    console.error('Get recommendations error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to fetch recommendations',
        code: 'FETCH_FAILED',
      },
    });
  }
};

// ---------------------------------------------------------------------------
// Legacy random-shuffle path (`?legacy=true`). Kept intact so we can compare
// old vs new side-by-side during the Phase 9 rollout. Delete once iOS has
// switched to rendering the component breakdown and we trust the new engine
// in production.
// ---------------------------------------------------------------------------
async function getRecommendationsLegacy(
  req: Request,
  res: Response,
  userLat: number | null,
  userLng: number | null
) {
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

  let candidateVenues = allVenues;
  if (userLat !== null && userLng !== null) {
    const nearby = allVenues.filter(
      (v) => haversineDistanceMiles(userLat, userLng, v.latitude, v.longitude) <= LEGACY_RADIUS_MILES
    );
    if (nearby.length >= LEGACY_COUNT) candidateVenues = nearby;
  }

  const shuffled = candidateVenues.sort(() => Math.random() - 0.5);
  const selected = shuffled.slice(0, LEGACY_COUNT);
  const venuesWithMatch = selected
    .map((v) => ({ ...v, matchPercentage: Math.floor(Math.random() * 36) + 60 }))
    .sort((a, b) => b.matchPercentage - a.matchPercentage);

  return res.json({ venues: venuesWithMatch });
}

// ============================================================================
// SEARCH VENUES
// ============================================================================
// Used by the iOS favorite-bar picker. Substring match on name or neighborhood,
// case-insensitive, operational venues only, capped at 20 results.
export const searchVenues = async (req: Request, res: Response) => {
  try {
    const query = ((req.query.q as string) || '').trim();

    if (query.length < 2) {
      return res.status(400).json({
        error: {
          message: 'Search query must be at least 2 characters',
          code: 'INVALID_QUERY',
        },
      });
    }

    const venues = await prisma.venue.findMany({
      where: {
        businessStatus: 'OPERATIONAL',
        OR: [
          { name:         { contains: query, mode: 'insensitive' } },
          { neighborhood: { contains: query, mode: 'insensitive' } },
        ],
      },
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
      take: 20,
      orderBy: { name: 'asc' },
    });

    return res.json({ venues });
  } catch (error) {
    console.error('Search venues error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to search venues',
        code: 'SEARCH_FAILED',
      },
    });
  }
};