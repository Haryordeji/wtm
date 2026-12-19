// Every /api route in one place, so the whole surface reads at a glance.
// docs/ARCHITECTURE.md has the same list with request and response shapes.

import { Router } from 'express';
import { authenticateToken } from '../middleware/auth.middleware';
import { login, register } from '../controllers/auth.controller';
import { blockUser, deleteMe, getBlocks, getMe, getMyLists, getUser, searchUsers, unblockUser, updateMe } from '../controllers/user.controller';
import { acceptFriendRequest, deleteFriendship, getFriends, sendFriendRequest } from '../controllers/friend.controller';
import {
  dismissVenue, getVenue, rateVenue, reportVenue, saveVenue, searchVenues, tagVenue, undismissVenue, unrateVenue, unsaveVenue,
} from '../controllers/venue.controller';
import { getMeta, getRecommendations } from '../controllers/recommendation.controller';
import { createPlan, deletePlan, getCheckIns, getPlans, joinPlan, leavePlan } from '../controllers/plan.controller';
import { getCircle } from '../controllers/circle.controller';
import { postEvents } from '../controllers/event.controller';
import {
  cancelPick, createPick, getPick, getPublicPick, lockPick, rerollPick, votePick, votePublicPick,
} from '../controllers/group-pick.controller';

const router = Router();

// No account needed.
router.post('/auth/register', register);
router.post('/auth/login', login);
router.get('/public/picks/:token', getPublicPick);
router.post('/public/picks/:token/vote', votePublicPick);

router.use(authenticateToken);

router.get('/meta', getMeta);

router.get('/users/me', getMe);
router.patch('/users/me', updateMe);
router.delete('/users/me', deleteMe);
router.get('/users/me/lists', getMyLists);
router.get('/users/me/blocks', getBlocks);
router.get('/users/search', searchUsers);
router.get('/users/:id', getUser);
router.post('/users/:id/block', blockUser);
router.delete('/users/:id/block', unblockUser);

router.get('/friends', getFriends);
router.post('/friends/requests', sendFriendRequest);
router.post('/friends/:id/accept', acceptFriendRequest);
router.delete('/friends/:id', deleteFriendship);

router.get('/recommendations', getRecommendations);
router.get('/circle', getCircle);

router.get('/venues/search', searchVenues);
router.get('/venues/:id', getVenue);
router.put('/venues/:id/save', saveVenue);
router.delete('/venues/:id/save', unsaveVenue);
router.put('/venues/:id/rating', rateVenue);
router.delete('/venues/:id/rating', unrateVenue);
router.put('/venues/:id/dismissal', dismissVenue);
router.delete('/venues/:id/dismissal', undismissVenue);
router.put('/venues/:id/tags', tagVenue);
router.post('/venues/:id/reports', reportVenue);

router.get('/plans', getPlans);
router.post('/plans', createPlan);
router.delete('/plans/:id', deletePlan);
router.post('/plans/:id/join', joinPlan);
router.delete('/plans/:id/join', leavePlan);
router.get('/check-ins', getCheckIns);

router.post('/picks', createPick);
router.get('/picks/:id', getPick);
router.post('/picks/:id/vote', votePick);
router.post('/picks/:id/reroll', rerollPick);
router.post('/picks/:id/lock', lockPick);
router.delete('/picks/:id', cancelPick);

router.post('/events', postEvents);

export default router;
