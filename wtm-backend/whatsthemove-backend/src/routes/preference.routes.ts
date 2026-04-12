import express from 'express';
import { getPreferences, upsertPreferences } from '../controllers/preference.controller';
import { authenticateToken } from '../middleware/auth.middleware';

const router = express.Router();

// All preference routes require authentication
router.use(authenticateToken);

// GET /api/preferences
router.get('/', getPreferences);

// PUT /api/preferences
router.put('/', upsertPreferences);

export default router;
