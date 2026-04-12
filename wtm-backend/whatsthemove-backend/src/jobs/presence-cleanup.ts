import prisma from '../utils/prisma.util';
import { PRESENCE_GRACE_MIN } from '../constants/presence';

// Delete presences whose lastSeenAt is older than the grace window.
// We DELETE rather than flipping `active=false` because the schema has
// @@unique([userId, venueId, active]) — two (u,v,false) rows would collide
// when a user re-enters the same venue after expiry. The Presence table
// therefore only holds rows that are currently active or in grace period.
export async function cleanupStalePresences(): Promise<number> {
  const cutoff = new Date(Date.now() - PRESENCE_GRACE_MIN * 60 * 1000);
  const result = await prisma.presence.deleteMany({
    where: {
      active: true,
      lastSeenAt: { lt: cutoff },
    },
  });
  if (result.count > 0) {
    console.log(`[presence-cleanup] expired ${result.count} stale presence(s)`);
  }
  return result.count;
}

export function startPresenceCleanupJob(intervalMs: number = 5 * 60 * 1000) {
  setInterval(() => {
    cleanupStalePresences().catch((err) => {
      console.error('[presence-cleanup] job failed:', err);
    });
  }, intervalMs);
  console.log(`[presence-cleanup] job started, interval=${intervalMs}ms`);
}
