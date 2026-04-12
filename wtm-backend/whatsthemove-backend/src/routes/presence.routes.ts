import express from 'express';
import {
  updatePresence,
  getVenuePresence,
  getFriendsPresence,
} from '../controllers/presence.controller';
import { authenticateToken } from '../middleware/auth.middleware';

const router = express.Router();

router.use(authenticateToken);

router.post('/update', updatePresence);
router.get('/venue/:venueId', getVenuePresence);
router.get('/friends', getFriendsPresence);

export default router;
