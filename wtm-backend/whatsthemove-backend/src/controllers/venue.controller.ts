import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';

// ============================================================================
// GET VENUE RECOMMENDATIONS
// ============================================================================
export const getRecommendations = async (req: Request, res: Response) => {
  try {
    // Only surface venues that are operational and have valid coordinates
    const allVenues = await prisma.venue.findMany({
      where: {
        businessStatus: 'OPERATIONAL',
        latitude: { not: undefined },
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

    // Shuffle and take 4
    const shuffled = allVenues.sort(() => Math.random() - 0.5);
    const selected = shuffled.slice(0, 4);

    // Attach a placeholder matchPercentage until real recommendation logic exists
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