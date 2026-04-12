import express from 'express';
import { debugSocialScore } from '../controllers/debug.controller';
import { authenticateToken } from '../middleware/auth.middleware';

const router = express.Router();

router.use(authenticateToken);

router.get('/social-score', debugSocialScore);

export default router;
