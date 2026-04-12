import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';

const MAX_FAVORITES = 5;

// ============================================================================
// GET CURRENT USER'S FAVORITE BARS
// ============================================================================
export const getFavorites = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;

    const favorites = await prisma.favoriteBar.findMany({
      where: { userId },
      orderBy: { rank: 'asc' },
      include: { venue: true },
    });

    return res.json({ favorites });
  } catch (error) {
    console.error('Get favorites error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to fetch favorites',
        code: 'FETCH_FAILED',
      },
    });
  }
};

// ============================================================================
// SET (REPLACE) CURRENT USER'S FAVORITE BARS
// ============================================================================
// Body: { favorites: [{ venueId, rank }, ...] }
// Up to 5 entries. Ranks must be unique 1..5. Venue ids must be unique and
// must exist. Replace-all semantics: existing favorites are deleted in the
// same transaction as the new set is inserted.
export const setFavorites = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;
    const { favorites } = req.body;

    if (!Array.isArray(favorites)) {
      return res.status(400).json({
        error: {
          message: 'favorites must be an array',
          code: 'INVALID_FAVORITES',
        },
      });
    }

    if (favorites.length > MAX_FAVORITES) {
      return res.status(400).json({
        error: {
          message: `Cannot have more than ${MAX_FAVORITES} favorites`,
          code: 'TOO_MANY_FAVORITES',
        },
      });
    }

    // Per-item shape and range checks.
    for (const f of favorites) {
      if (!f || typeof f !== 'object') {
        return res.status(400).json({
          error: {
            message: 'each favorite must be an object',
            code: 'INVALID_FAVORITE',
          },
        });
      }
      if (typeof f.venueId !== 'string' || !f.venueId) {
        return res.status(400).json({
          error: {
            message: 'each favorite must have a venueId',
            code: 'MISSING_VENUE_ID',
          },
        });
      }
      if (!Number.isInteger(f.rank) || f.rank < 1 || f.rank > MAX_FAVORITES) {
        return res.status(400).json({
          error: {
            message: `rank must be an integer between 1 and ${MAX_FAVORITES}`,
            code: 'INVALID_RANK',
          },
        });
      }
    }

    // Reject duplicate ranks.
    const ranks = favorites.map((f: any) => f.rank);
    if (new Set(ranks).size !== ranks.length) {
      return res.status(400).json({
        error: {
          message: 'duplicate ranks are not allowed',
          code: 'DUPLICATE_RANKS',
        },
      });
    }

    // Reject duplicate venues.
    const venueIds = favorites.map((f: any) => f.venueId);
    if (new Set(venueIds).size !== venueIds.length) {
      return res.status(400).json({
        error: {
          message: 'duplicate venues are not allowed',
          code: 'DUPLICATE_VENUES',
        },
      });
    }

    // Verify every referenced venue exists before we mutate anything.
    if (venueIds.length > 0) {
      const found = await prisma.venue.findMany({
        where: { id: { in: venueIds } },
        select: { id: true },
      });
      if (found.length !== venueIds.length) {
        return res.status(400).json({
          error: {
            message: 'one or more venueIds do not exist',
            code: 'VENUE_NOT_FOUND',
          },
        });
      }
    }

    // Replace-all in a single transaction.
    await prisma.$transaction([
      prisma.favoriteBar.deleteMany({ where: { userId } }),
      prisma.favoriteBar.createMany({
        data: favorites.map((f: any) => ({
          userId,
          venueId: f.venueId,
          rank: f.rank,
        })),
      }),
    ]);

    const result = await prisma.favoriteBar.findMany({
      where: { userId },
      orderBy: { rank: 'asc' },
      include: { venue: true },
    });

    return res.json({ favorites: result });
  } catch (error) {
    console.error('Set favorites error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to set favorites',
        code: 'SAVE_FAILED',
      },
    });
  }
};

// ============================================================================
// DELETE A SINGLE FAVORITE
// ============================================================================
// Removes one favorite by venueId and shifts higher ranks down by 1 so
// rank ordering stays contiguous (1..n).
export const deleteFavorite = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;
    const { venueId } = req.params;

    const target = await prisma.favoriteBar.findUnique({
      where: { userId_venueId: { userId, venueId } },
    });

    if (!target) {
      return res.status(404).json({
        error: {
          message: 'Favorite not found',
          code: 'NOT_FOUND',
        },
      });
    }

    await prisma.$transaction(async (tx) => {
      await tx.favoriteBar.delete({ where: { id: target.id } });

      // Shift higher ranks down sequentially in ascending order. Doing this
      // one row at a time (instead of a single updateMany) avoids transient
      // collisions on the (userId, rank) unique index, since each row's new
      // rank is the slot vacated by the previous step.
      const toShift = await tx.favoriteBar.findMany({
        where: { userId, rank: { gt: target.rank } },
        orderBy: { rank: 'asc' },
      });
      for (const row of toShift) {
        await tx.favoriteBar.update({
          where: { id: row.id },
          data: { rank: row.rank - 1 },
        });
      }
    });

    const result = await prisma.favoriteBar.findMany({
      where: { userId },
      orderBy: { rank: 'asc' },
      include: { venue: true },
    });

    return res.json({ favorites: result });
  } catch (error) {
    console.error('Delete favorite error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to delete favorite',
        code: 'DELETE_FAILED',
      },
    });
  }
};
