import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';
import { validatePreferenceResponses } from '../constants/preferences';

// ============================================================================
// GET CURRENT USER'S PREFERENCES
// ============================================================================
export const getPreferences = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;

    const pref = await prisma.userPreference.findUnique({
      where: { userId },
    });

    if (!pref) {
      return res.status(404).json({
        error: {
          message: 'Preferences not set',
          code: 'PREFERENCES_NOT_SET',
        },
      });
    }

    return res.json({
      responses: pref.responses,
      createdAt: pref.createdAt,
      updatedAt: pref.updatedAt,
    });
  } catch (error) {
    console.error('Get preferences error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to fetch preferences',
        code: 'FETCH_FAILED',
      },
    });
  }
};

// ============================================================================
// UPSERT CURRENT USER'S PREFERENCES
// ============================================================================
// Idempotent. Body shape: { responses: { q1: "...", ..., q10: "..." } }
export const upsertPreferences = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;
    const { responses } = req.body;

    const result = validatePreferenceResponses(responses);
    if (!result.valid) {
      return res.status(400).json({
        error: {
          message: result.errors.join('; '),
          code: 'INVALID_PREFERENCES',
        },
      });
    }

    const pref = await prisma.userPreference.upsert({
      where:  { userId },
      create: { userId, responses },
      update: { responses },
    });

    return res.json({
      responses: pref.responses,
      createdAt: pref.createdAt,
      updatedAt: pref.updatedAt,
    });
  } catch (error) {
    console.error('Upsert preferences error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to save preferences',
        code: 'SAVE_FAILED',
      },
    });
  }
};
