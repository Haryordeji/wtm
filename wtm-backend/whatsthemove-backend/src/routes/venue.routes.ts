import express from 'express';
import { getRecommendations } from '../controllers/venue.controller';
import { authenticateToken } from '../middleware/auth.middleware';

const router = express.Router();

// All venue routes require authentication
router.use(authenticateToken);

// GET /api/venues/recommendations
router.get('/recommendations', getRecommendations);

export default router;
