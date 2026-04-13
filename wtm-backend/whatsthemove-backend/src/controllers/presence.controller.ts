import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';
import { GEOFENCE_RADIUS_M, PRESENCE_GRACE_MIN } from '../constants/presence';

// Haversine distance in METERS. (Recommendations controller uses miles;
// presence geofencing is in meters so we duplicate the helper with R in m.)
function haversineDistanceMeters(
  lat1: number, lon1: number,
  lat2: number, lon2: number
): number {
  const R = 6371000;
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLon = toRad(lon2 - lon1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLon / 2) ** 2;
  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function graceCutoff(): Date {
  return new Date(Date.now() - PRESENCE_GRACE_MIN * 60 * 1000);
}

// ============================================================================
// POST /api/presence/update
//
// Heartbeat from the iOS client. Body: { latitude, longitude }.
// Server locates the nearest venue within GEOFENCE_RADIUS_M, then:
//   - if the user has an active presence there, bumps lastSeenAt
//   - if not, creates one (and removes any stale presences for other venues)
//   - if the user is not within any venue's geofence, deletes their stale
//     presences so currentVenue becomes null
//
// TODO(scale): this loads every operational venue per heartbeat. At meaningful
// scale (> few thousand venues or heavy traffic), replace with a spatial index
// (PostGIS `ST_DWithin` or a bounding-box pre-filter on lat/lng) so each
// heartbeat only considers a handful of candidates.
// ============================================================================
export const updatePresence = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;
    const { latitude, longitude } = req.body || {};

    if (
      typeof latitude !== 'number' || typeof longitude !== 'number' ||
      isNaN(latitude) || isNaN(longitude)
    ) {
      return res.status(400).json({
        error: {
          message: 'latitude and longitude must be numbers',
          code: 'INVALID_COORDS',
        },
      });
    }

    // Close Friends Map piggyback: upsert the user's roaming coords into
    // UserLocation, but ONLY when they've opted into sharing. Writing for
    // opted-out users would leave sensitive lat/lng at rest even though the
    // read path (`GET /close-friends/locations`) gates on the flag — keeping
    // the data out of the DB entirely is a cleaner privacy posture and
    // aligns with the toggle-off delete in user.controller.ts. `updatedAt`
    // is auto-bumped via Prisma's `@updatedAt`, so the 30-min staleness
    // filter (LOCATION_STALE_MINUTES) naturally tracks heartbeat freshness.
    // Runs before the venue search so it happens on every heartbeat regardless
    // of whether the user lands inside a geofence.
    const sharingUser = await prisma.user.findUnique({
      where: { id: userId },
      select: { locationSharingEnabled: true },
    });
    if (sharingUser?.locationSharingEnabled) {
      await prisma.userLocation.upsert({
        where: { userId },
        update: { latitude, longitude },
        create: { userId, latitude, longitude },
      });
    }

    const venues = await prisma.venue.findMany({
      where: { businessStatus: 'OPERATIONAL' },
      select: { id: true, name: true, latitude: true, longitude: true },
    });

    // Find the nearest venue within the geofence.
    let nearest: { id: string; name: string; distance: number } | null = null;
    for (const venue of venues) {
      const distance = haversineDistanceMeters(
        latitude, longitude,
        venue.latitude, venue.longitude
      );
      if (distance <= GEOFENCE_RADIUS_M) {
        if (nearest === null || distance < nearest.distance) {
          nearest = { id: venue.id, name: venue.name, distance };
        }
      }
    }

    const now = new Date();

    if (nearest === null) {
      // Not within any geofence — clear any active presences for this user
      // that have already aged past the grace window.
      await prisma.presence.deleteMany({
        where: {
          userId,
          active: true,
          lastSeenAt: { lt: graceCutoff() },
        },
      });
      return res.json({ currentVenue: null });
    }

    // Upsert the presence at the nearest venue.
    const presence = await prisma.presence.upsert({
      where: {
        userId_venueId_active: {
          userId,
          venueId: nearest.id,
          active: true,
        },
      },
      update: { lastSeenAt: now },
      create: {
        userId,
        venueId: nearest.id,
        enteredAt: now,
        lastSeenAt: now,
        active: true,
      },
    });

    // Clean up any stale presences at OTHER venues — user clearly isn't there.
    // (A live presence at another venue that's still within grace is left
    // alone; cleanup job will expire it.)
    await prisma.presence.deleteMany({
      where: {
        userId,
        active: true,
        venueId: { not: nearest.id },
        lastSeenAt: { lt: graceCutoff() },
      },
    });

    return res.json({
      currentVenue: {
        venueId: nearest.id,
        name: nearest.name,
        enteredAt: presence.enteredAt,
      },
    });
  } catch (error) {
    console.error('Update presence error:', error);
    return res.status(500).json({
      error: { message: 'Failed to update presence', code: 'PRESENCE_FAILED' },
    });
  }
};

// ============================================================================
// GET /api/presence/venue/:venueId — who is at this bar right now?
// ============================================================================
export const getVenuePresence = async (req: Request, res: Response) => {
  try {
    const { venueId } = req.params;

    const presences = await prisma.presence.findMany({
      where: {
        venueId,
        active: true,
        lastSeenAt: { gte: graceCutoff() },
      },
      include: {
        user: {
          select: { id: true, handle: true, firstName: true },
        },
      },
      orderBy: { enteredAt: 'asc' },
    });

    const users = presences.map((p) => ({
      userId: p.user.id,
      handle: p.user.handle,
      firstName: p.user.firstName,
      enteredAt: p.enteredAt,
    }));

    return res.json({ users, count: users.length });
  } catch (error) {
    console.error('Get venue presence error:', error);
    return res.status(500).json({
      error: { message: 'Failed to fetch venue presence', code: 'FETCH_FAILED' },
    });
  }
};

// ============================================================================
// GET /api/presence/friends — which of my friends are out right now?
// ============================================================================
export const getFriendsPresence = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;

    const friendships = await prisma.friendship.findMany({
      where: {
        status: 'accepted',
        OR: [{ requesterId: userId }, { addresseeId: userId }],
      },
      select: { requesterId: true, addresseeId: true },
    });

    const friendIds = friendships.map((f) =>
      f.requesterId === userId ? f.addresseeId : f.requesterId
    );

    if (friendIds.length === 0) {
      return res.json({ friends: [] });
    }

    const presences = await prisma.presence.findMany({
      where: {
        userId: { in: friendIds },
        active: true,
        lastSeenAt: { gte: graceCutoff() },
      },
      include: {
        user: {
          select: { id: true, handle: true, firstName: true },
        },
        venue: {
          select: { id: true, name: true, latitude: true, longitude: true },
        },
      },
      orderBy: { enteredAt: 'desc' },
    });

    const friends = presences.map((p) => ({
      userId: p.user.id,
      handle: p.user.handle,
      firstName: p.user.firstName,
      venue: {
        venueId: p.venue.id,
        name: p.venue.name,
        latitude: p.venue.latitude,
        longitude: p.venue.longitude,
      },
    }));

    return res.json({ friends });
  } catch (error) {
    console.error('Get friends presence error:', error);
    return res.status(500).json({
      error: { message: 'Failed to fetch friends presence', code: 'FETCH_FAILED' },
    });
  }
};
