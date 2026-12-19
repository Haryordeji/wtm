// One commitment per night (D-026): your own plan, or one friend's plan you
// joined. Making a plan, joining one or locking a group vote releases the
// others in the same transaction, so no client can leave someone "going" to
// two places at once. The app asks before switching ("Switch your plan?").
// Nothing commits a person but their own action: locking a vote commits only
// the organizer.

import { Prisma } from '@prisma/client';
import { lockPerson } from '../utils/prisma.util';

type Tx = Prisma.TransactionClient;

// Drops the person's live plans and joins, except a join on `keepPlanId`.
// Dropping their own plan also drops friends' joins on it. Locks the person
// first, so two of these at once take turns and the second sees the first's
// plan: without it, two requests together both committed (QA, third pass).
export async function releaseTonight(tx: Tx, userId: string, now: Date, keepPlanId?: string): Promise<void> {
  await lockPerson(tx, userId);
  await tx.plan.deleteMany({ where: { userId, expiresAt: { gt: now } } });
  await tx.planJoin.deleteMany({
    where: { userId, plan: { expiresAt: { gt: now } }, ...(keepPlanId ? { planId: { not: keepPlanId } } : {}) },
  });
}
