import express from 'express';
import {
  debugSocialScore,
  debugCrowdScore,
  debugRebuildAffinity,
  debugBarfitScore,
  debugRebuildBarProfiles,
} from '../controllers/debug.controller';
import { authenticateToken } from '../middleware/auth.middleware';

const router = express.Router();

router.use(authenticateToken);

router.get('/social-score', debugSocialScore);
router.get('/crowd-score', debugCrowdScore);
router.get('/barfit-score', debugBarfitScore);
router.post('/rebuild-affinity', debugRebuildAffinity);
router.post('/rebuild-bar-profiles', debugRebuildBarProfiles);

export default router;
