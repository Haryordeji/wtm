import { Prisma, PrismaClient } from '@prisma/client';

const prisma = new PrismaClient({
  log: process.env.NODE_ENV === 'development' ? ['query', 'error', 'warn'] : ['error'],
});

export default prisma;

// When a unique index refused a write (Prisma P2002), what it was on, e.g.
// "phone_number" or "LEAST(requester_id,addressee_id),..."; null for any other
// error. Check-then-create races land here: the database is the referee.
export function uniqueViolationTarget(error: unknown): string | null {
  if (!(error instanceof Prisma.PrismaClientKnownRequestError) || error.code !== 'P2002') return null;
  const target = error.meta?.target;
  return Array.isArray(target) ? target.join(',') : String(target ?? '');
}
