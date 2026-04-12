import express from 'express';
import { getRecommendations, searchVenues } from '../controllers/venue.controller';
import { authenticateToken } from '../middleware/auth.middleware';

const router = express.Router();

// All venue routes require authentication
router.use(authenticateToken);

// GET /api/venues/recommendations
router.get('/recommendations', getRecommendations);

// GET /api/venues/search?q=
router.get('/search', searchVenues);

export default router;
