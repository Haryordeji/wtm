// One commitment per night (D-026): your own plan, or one friend's plan you
// joined. Making a plan, joining one or locking a group vote releases the
// others in the same transaction, so no client can leave someone "going" to
// two places at once. The app asks before switching ("Switch your plan?").

import { Prisma } from '@prisma/client';

type Tx = Prisma.TransactionClient;

// Drops the person's live plans and joins, except a join on `keepPlanId`.
// Dropping their own plan also drops friends' joins on it.
export async function releaseTonight(tx: Tx, userId: string, now: Date, keepPlanId?: string): Promise<void> {
  await tx.plan.deleteMany({ where: { userId, expiresAt: { gt: now } } });
  await tx.planJoin.deleteMany({
    where: { userId, plan: { expiresAt: { gt: now } }, ...(keepPlanId ? { planId: { not: keepPlanId } } : {}) },
  });
}

// The people among `userIds` who already hold a live plan or join.
export async function committedTonight(tx: Tx, userIds: string[], now: Date): Promise<Set<string>> {
  if (!userIds.length) return new Set();
  const plans = await tx.plan.findMany({ where: { userId: { in: userIds }, expiresAt: { gt: now } }, select: { userId: true } });
  const joins = await tx.planJoin.findMany({
    where: { userId: { in: userIds }, plan: { expiresAt: { gt: now } } },
    select: { userId: true },
  });
  return new Set([...plans, ...joins].map((r) => r.userId));
}
