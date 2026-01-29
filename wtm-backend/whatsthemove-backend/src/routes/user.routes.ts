import express from 'express';
import { getCurrentUser, updateCurrentUser, searchUsers, getUserById } from '../controllers/user.controller';
import { authenticateToken } from '../middleware/auth.middleware';

const router = express.Router();

// All user routes require authentication
router.use(authenticateToken);

// GET /api/users/me
router.get('/me', getCurrentUser);

// PUT /api/users/me
router.put('/me', updateCurrentUser);

// GET /api/users/search?q=query
router.get('/search', searchUsers);

// GET /api/users/:userId
router.get('/:userId', getUserById);

export default router;
