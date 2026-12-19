import { Prisma, PrismaClient } from '@prisma/client';

const prisma = new PrismaClient({
  log: process.env.NODE_ENV === 'development' ? ['query', 'error', 'warn'] : ['error'],
});

export default prisma;

// A row lock on the person until the transaction ends. Their changes to the
// same thing then take turns: two requests at once (two devices, a retry)
// run one after the other instead of both passing the same check.
export async function lockPerson(tx: Prisma.TransactionClient, userId: string): Promise<void> {
  await tx.$queryRaw`SELECT 1 FROM "users" WHERE "id" = ${userId} FOR UPDATE`;
}

// A write that pointed at a row deleted meanwhile (Prisma P2003), such as
// joining a plan the moment it was cancelled.
export function isMissingReference(error: unknown): boolean {
  return error instanceof Prisma.PrismaClientKnownRequestError && error.code === 'P2003';
}

// When a unique index refused a write (Prisma P2002), what it was on, e.g.
// "phone_number" or "LEAST(requester_id,addressee_id),..."; null for any other
// error. Check-then-create races land here: the database is the referee.
export function uniqueViolationTarget(error: unknown): string | null {
  if (!(error instanceof Prisma.PrismaClientKnownRequestError) || error.code !== 'P2002') return null;
  const target = error.meta?.target;
  return Array.isArray(target) ? target.join(',') : String(target ?? '');
}
