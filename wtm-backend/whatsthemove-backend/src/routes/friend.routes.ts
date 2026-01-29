import express from 'express';
import {
  getFriends,
  sendFriendRequest,
  acceptFriendRequest,
  deleteFriendship,
} from '../controllers/friend.controller';
import { authenticateToken } from '../middleware/auth.middleware';

const router = express.Router();

// All friend routes require authentication
router.use(authenticateToken);

// GET /api/friends
router.get('/', getFriends);

// POST /api/friends/request
router.post('/request', sendFriendRequest);

// POST /api/friends/accept/:friendshipId
router.post('/accept/:friendshipId', acceptFriendRequest);

// DELETE /api/friends/:friendshipId
router.delete('/:friendshipId', deleteFriendship);

export default router;
