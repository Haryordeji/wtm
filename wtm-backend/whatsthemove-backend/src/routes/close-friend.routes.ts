import express from 'express';
import {
  getCloseFriends,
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

// POST /api/close-friends/request
router.post('/request', sendCloseFriendRequest);

// POST /api/close-friends/accept/:closeFriendshipId
router.post('/accept/:closeFriendshipId', acceptCloseFriendRequest);

// DELETE /api/close-friends/:closeFriendshipId
router.delete('/:closeFriendshipId', deleteCloseFriendship);

export default router;
