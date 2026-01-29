import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';

// ============================================================================
// GET VENUE RECOMMENDATIONS
// ============================================================================
export const getRecommendations = async (req: Request, res: Response) => {
  try {
    // For MVP: Get all venues and return 4 random ones with random match percentages
    const allVenues = await prisma.venue.findMany({
      select: {
        id: true,
        name: true,
        address: true,
      },
    });

    // Shuffle and take first 4
    const shuffled = allVenues.sort(() => Math.random() - 0.5);
    const selectedVenues = shuffled.slice(0, 4);

    // Add random match percentages between 60-95
    const venuesWithMatch = selectedVenues.map((venue) => ({
      id: venue.id,
      name: venue.name,
      address: venue.address,
      matchPercentage: Math.floor(Math.random() * 36) + 60, // Random between 60-95
    }));

    // Sort by match percentage descending
    venuesWithMatch.sort((a, b) => b.matchPercentage - a.matchPercentage);

    return res.json({
      venues: venuesWithMatch,
    });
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
