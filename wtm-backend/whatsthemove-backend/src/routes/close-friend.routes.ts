import express from 'express';
import {
  getCloseFriends,
  getCloseFriendsLocations,
  sendCloseFriendRequest,
  acceptCloseFriendRequest,
  deleteCloseFriendship,
} from '../controllers/close-friend.controller';
import { authenticateToken } from '../middleware/auth.middleware';

const router = express.Router();

// All close friend routes require authentication
router.use(authenticateToken);

// GET /api/close-friends
router.get('/', getCloseFriends);

// GET /api/close-friends/locations — Close Friends Map roaming locations.
// Declared BEFORE the `/:closeFriendshipId` DELETE to avoid any future
// wildcard-GET shadowing (there's none today, but keep the static path
// above dynamic segments as a matter of habit).
router.get('/locations', getCloseFriendsLocations);

// POST /api/close-friends/request
router.post('/request', sendCloseFriendRequest);

// POST /api/close-friends/accept/:closeFriendshipId
router.post('/accept/:closeFriendshipId', acceptCloseFriendRequest);

// DELETE /api/close-friends/:closeFriendshipId
router.delete('/:closeFriendshipId', deleteCloseFriendship);

export default router;
