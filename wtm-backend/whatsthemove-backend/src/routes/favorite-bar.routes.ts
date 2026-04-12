import express from 'express';
import {
  getFavorites,
  setFavorites,
  deleteFavorite,
} from '../controllers/favorite-bar.controller';
import { authenticateToken } from '../middleware/auth.middleware';

const router = express.Router();

// All favorite-bar routes require authentication
router.use(authenticateToken);

// GET /api/favorite-bars
router.get('/', getFavorites);

// PUT /api/favorite-bars
router.put('/', setFavorites);

// DELETE /api/favorite-bars/:venueId
router.delete('/:venueId', deleteFavorite);

export default router;
