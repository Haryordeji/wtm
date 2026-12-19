// Housekeeping: keep only what the product still needs.
//
// - Interaction events: 90 days (D-016).
// - Group pick anchors: rounded GPS (~100 m, D-012), needed only while voting
//   is open (to re-roll an option). Cleared once a pick has expired, and in
//   any case once it's 2 days old. The anchor's label (a neighborhood) stays.
// - Plans and group picks: deleted 30 days after their night ended. Nothing
//   reads them after the next-day check-in (36 hours). Their plan joins, pick
//   options and pick members go with them (cascades); nothing else points at
//   a plan or a pick. Saves, ratings and tags are separate and stay.
//
// Runs hourly in the API process (single server, D-002).

import prisma from '../utils/prisma.util';
import { pruneOldEvents } from '../controllers/event.controller';

const DAY_MS = 24 * 60 * 60 * 1000;

export const RETENTION = {
  ANCHOR_MAX_AGE_DAYS: 2,
  ENDED_KEEP_DAYS: 30,
  EVERY_MS: 60 * 60 * 1000,
};

export function retentionCutoffs(now: Date) {
  return {
    // Anchors of picks created before this go, even if somehow still open.
    anchorCreatedBefore: new Date(now.getTime() - RETENTION.ANCHOR_MAX_AGE_DAYS * DAY_MS),
    // Plans and picks whose night ended before this go.
    endedBefore: new Date(now.getTime() - RETENTION.ENDED_KEEP_DAYS * DAY_MS),
  };
}

export async function runRetention(now = new Date()) {
  const cut = retentionCutoffs(now);
  await pruneOldEvents();
  const anchors = await prisma.groupPick.updateMany({
    where: { anchorLat: { not: null }, OR: [{ expiresAt: { lte: now } }, { createdAt: { lt: cut.anchorCreatedBefore } }] },
    data: { anchorLat: null, anchorLng: null },
  });
  const picks = await prisma.groupPick.deleteMany({ where: { expiresAt: { lt: cut.endedBefore } } });
  const plans = await prisma.plan.deleteMany({ where: { expiresAt: { lt: cut.endedBefore } } });
  if (anchors.count || picks.count || plans.count) {
    console.log(`Retention: cleared ${anchors.count} pick anchors; deleted ${picks.count} old picks and ${plans.count} old plans`);
  }
}

export function startRetentionJob() {
  const run = () => runRetention().catch((e) => console.error('Retention job error:', e));
  run();
  setInterval(run, RETENTION.EVERY_MS);
}
