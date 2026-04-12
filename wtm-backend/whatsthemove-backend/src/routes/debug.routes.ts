import express from 'express';
import {
  debugSocialScore,
  debugCrowdScore,
  debugRebuildAffinity,
} from '../controllers/debug.controller';
import { authenticateToken } from '../middleware/auth.middleware';

const router = express.Router();

router.use(authenticateToken);

router.get('/social-score', debugSocialScore);
router.get('/crowd-score', debugCrowdScore);
router.post('/rebuild-affinity', debugRebuildAffinity);

export default router;
