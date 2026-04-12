import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';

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
// Query params (both optional):
//   lat  — user's current latitude  (float)
//   lng  — user's current longitude (float)
//
// When lat/lng are provided, only venues within RADIUS_MILES are considered.
// When omitted (no location permission yet), falls back to the full venue set
// so the screen never shows empty.
// ============================================================================
const RADIUS_MILES = 3;
const RECOMMENDATION_COUNT = 4;

export const getRecommendations = async (req: Request, res: Response) => {
  try {
    const allVenues = await prisma.venue.findMany({
      where: {
        businessStatus: 'OPERATIONAL',
        latitude:  { not: undefined },
        longitude: { not: undefined },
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
    });

    // Parse optional location query params.
    const userLat = req.query.lat ? parseFloat(req.query.lat as string) : null;
    const userLng = req.query.lng ? parseFloat(req.query.lng as string) : null;

    const hasValidCoords =
      userLat !== null && userLng !== null &&
      !isNaN(userLat) && !isNaN(userLng);

    // Filter to venues within RADIUS_MILES when we have a user location.
    // Fall back to the full set if coords are missing or invalid so the screen
    // is never left empty just because location permission hasn't been granted.
    let candidateVenues = allVenues;

    if (hasValidCoords) {
      const nearby = allVenues.filter((venue) => {
        const dist = haversineDistanceMiles(
          userLat!, userLng!,
          venue.latitude, venue.longitude
        );
        return dist <= RADIUS_MILES;
      });

      // Only apply the geo-filter if it still leaves enough venues to fill
      // the recommendation card list.  If the user is somewhere with very few
      // bars (e.g. rural area, or seed data doesn't cover their city yet),
      // gracefully widen back to the full set rather than showing <4 results.
      if (nearby.length >= RECOMMENDATION_COUNT) {
        candidateVenues = nearby;
      } else {
        console.log(
          `Only ${nearby.length} venues within ${RADIUS_MILES} mi — ` +
          `falling back to full set of ${allVenues.length}`
        );
      }
    }

    // Shuffle and take the top N.
    const shuffled = candidateVenues.sort(() => Math.random() - 0.5);
    const selected = shuffled.slice(0, RECOMMENDATION_COUNT);

    // Placeholder matchPercentage until real recommendation scoring lands.
    const venuesWithMatch = selected.map((venue) => ({
      ...venue,
      matchPercentage: Math.floor(Math.random() * 36) + 60,
    }));

    venuesWithMatch.sort((a, b) => b.matchPercentage - a.matchPercentage);

    return res.json({ venues: venuesWithMatch });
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