export const GEOFENCE_RADIUS_M = 50;
export const PRESENCE_GRACE_MIN = 15;

// Close Friends Map — a UserLocation row is "fresh" if its updatedAt is
// within this window. Older rows are hidden from /close-friends/locations
// even when sharing is still enabled on both sides. Longer than the 15-min
// presence grace because roaming locations are updated less aggressively
// (iOS heartbeat is coalesced with significant-location-change events,
// which can go quiet for a while when the user is stationary).
export const LOCATION_STALE_MINUTES = 30;
