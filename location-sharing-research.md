# Live Location Sharing — Research Findings

---

## ARCHITECTURE

### Real-time transport options

| Option | How it works | Pros | Cons |
|--------|-------------|------|------|
| **Polling** | iOS calls `GET /close-friends/locations` every N seconds | Zero new infrastructure; works with existing `APIClient`; simple error recovery | Latency up to N seconds; wasted requests when nobody moves |
| **WebSockets (Socket.io)** | Persistent bidirectional connection; server pushes location events | Sub-second latency; no wasted requests | Requires a Swift Socket.io client (no first-party); server must manage connection state; persistent connection drains battery |
| **SSE** | Server streams events over a long-lived HTTP connection | Server-push without full bidirectionality | iOS `URLSession` streaming is non-trivial; poor built-in reconnection; iOS still needs REST to upload its own location |

**Recommendation: polling at 10–15 second intervals.**

For social location sharing, sub-second precision has no UX value — seeing a pin move every 15 seconds is completely natural. Polling fits your existing `APIClient` pattern with zero new libraries, zero server-side connection state, and straightforward error handling. Socket.io would add real complexity (third-party Swift library, server connection lifecycle, reconnect logic) for a marginal UX improvement. Revisit WebSockets if you ever need sub-5-second delivery.

---

### Where location data lives

**Recommendation: a `user_locations` Postgres table (upsert pattern), or Redis if you already have it.**

**Postgres option** (simplest — no new infrastructure):
```sql
CREATE TABLE user_locations (
  user_id     UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  latitude    DOUBLE PRECISION NOT NULL,
  longitude   DOUBLE PRECISION NOT NULL,
  is_sharing  BOOLEAN NOT NULL DEFAULT true,
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
```
Use an upsert (`INSERT ... ON CONFLICT (user_id) DO UPDATE`) on every location push. Index `updated_at` so you can cheaply filter stale locations.

**Redis option** (if you have it): `SET location:{userId} '{"lat":..,"lng":..,"ts":..,"sharing":true}' EX 300` — auto-expires after 5 minutes, no cleanup needed.

In either case, **do not store location history** — this table is a single current-state record per user, overwritten on every update. Stale locations (> 5 minutes old) should be treated as offline and omitted from API responses.

---

### Update frequency and battery impact

| Accuracy | Battery cost | Appropriate for |
|----------|-------------|-----------------|
| `kCLLocationAccuracyBest` (current) | ~5–10% extra/hour | Turn-by-turn navigation |
| `kCLLocationAccuracyNearestTenMeters` | ~2–4% extra/hour | Walking / city-scale features |
| `kCLLocationAccuracyHundredMeters` | ~0.5–1% extra/hour | Social "near each other" use case |

**Recommendation:**
- Change accuracy to `kCLLocationAccuracyNearestTenMeters`
- Set `distanceFilter = 50` (metres) — Core Location only fires a callback when the user moves 50m, instead of every few seconds
- Throttle uploads client-side: even if Core Location fires, only call `PUT /users/me/location` at most once every 15 seconds
- Combined effect: the GPS chip wakes far less often, and the network is hit only on meaningful movement. Battery impact becomes negligible.

---

## iOS SIDE

### Current state of CloseFriendsView and LocationManager

**CloseFriendsView** is a clean placeholder. It has:
- A static `mapPlaceholder` view (grey rectangle + icon) — ready to be replaced with `Map`
- A horizontal scroll panel of `CloseFriendBubble` rows fetched from `/close-friends`
- Proper loading/error/empty states
- Pull-to-refresh already wired up

**LocationManager** is an `@Observable` singleton wrapping `CLLocationManager`. It:
- Requests `Always` authorization (correct for background use)
- Publishes `userLocation: CLLocationCoordinate2D?` and `authorizationStatus`
- Uses `kCLLocationAccuracyBest` with no `distanceFilter` — fires on every GPS fix
- Does **not** set `allowsBackgroundLocationUpdates = true` — location stops when app is backgrounded
- Has no upload logic — it only tracks location locally

### Changes LocationManager needs

1. **`distanceFilter = 50`** — add in `init()` to reduce callback frequency
2. **`clManager.allowsBackgroundLocationUpdates = true`** — set when authorization becomes `.authorizedAlways` inside `locationManagerDidChangeAuthorization`
3. **`clManager.pausesLocationUpdatesAutomatically = false`** — prevent iOS from silently pausing GPS
4. **Upload throttle** — a 15-second `Timer` or `Task.sleep` gate that calls `PUT /users/me/location` only when the location has actually changed and sharing is enabled. This logic can live in LocationManager or in a new `LocationSharingService` — either works.

### Permissions beyond what's already configured

Both `NSLocationWhenInUseUsageDescription` and `NSLocationAlwaysAndWhenInUseUsageDescription` are already in the build settings. The one missing piece is the **background mode entitlement**:

- In Xcode: target → Signing & Capabilities → `+ Capability` → Background Modes → check **Location updates**
- This adds `UIBackgroundModes: [location]` to the generated Info.plist
- Without this, `allowsBackgroundLocationUpdates = true` throws a runtime exception

### How the map should work

- Replace `mapPlaceholder` with SwiftUI `Map` from MapKit (iOS 17+ API)
- On appear: call `LocationManager.shared.requestPermission()`, center camera on user's location
- Each close friend with a known location gets an `Annotation` — orange circle + first name label below, matching the `CloseFriendBubble` aesthetic
- The user's own dot uses the built-in `.userLocation(followsHeading: false, fallback: .automatic)` overlay — no custom pin needed for self
- A 15-second `Timer` fires `GET /close-friends/locations`, updates a `@State var friendLocations: [FriendLocation]` array, and pins animate automatically via SwiftUI's update cycle
- If a friend has `isSharing = false` or a stale location, their pin simply isn't included in the response — no special handling needed on the iOS side

---

## BACKEND SIDE

### New endpoints needed

```
PUT /users/me/location
Body: { latitude: Double, longitude: Double, isSharing: Boolean }
Auth: required
Effect: upsert into user_locations for the calling user
Response: { message: "ok" }
```

```
GET /close-friends/locations
Auth: required
Effect: find all accepted CloseFriendship records where caller is requester or addressee,
        look up user_location for each friend, filter out is_sharing=false and updated_at
        older than 5 minutes
Response: { locations: [{ userId, displayName, handle, latitude, longitude, updatedAt }] }
```

No socket events, no new middleware. Two REST endpoints.

### Scoping — only mutual close friends

The `GET /close-friends/locations` query enforces the relationship at read time:

```sql
SELECT ul.latitude, ul.longitude, ul.updated_at, u.display_name, u.handle
FROM user_locations ul
JOIN users u ON u.id = ul.user_id
WHERE ul.is_sharing = true
  AND ul.updated_at > NOW() - INTERVAL '5 minutes'
  AND ul.user_id IN (
    SELECT CASE
      WHEN requester_id = $callerId THEN addressee_id
      ELSE requester_id
    END
    FROM close_friendships
    WHERE status = 'accepted'
      AND (requester_id = $callerId OR addressee_id = $callerId)
  )
```

This means a user can only ever see locations of people they have an active mutual close friendship with — no extra auth layer needed.

### On/off toggle

The `is_sharing` boolean in `user_locations` drives visibility. The iOS toggle:
1. Sets a local `@AppStorage("locationSharingEnabled")` flag
2. When toggled off — sends `PUT /users/me/location` with `isSharing: false` and stops the upload timer
3. When toggled on — sends the current location immediately with `isSharing: true` and starts the timer
4. The server never exposes the user's location in `GET /close-friends/locations` when `is_sharing = false`

---

## PRIVACY

### When someone removes a close friend

The CloseFriendship record is deleted (or status changed) by the existing `deleteCloseFriendship` endpoint. The `GET /close-friends/locations` query joins against `close_friendships WHERE status = 'accepted'` — so the removed friend's pin disappears from the map on the **next poll** (within 10–15 seconds). No special event or cache invalidation is needed. The relationship check at read time is the enforcement mechanism.

### Opt-in: session-based vs always-on

**Recommendation: session-based opt-in, defaulting to off.**

A "Share my location" toggle in the Close Friends tab header is the right UX pattern. Reasons:
- Location sharing for a social app should never be silently enabled — users need to consciously start a session
- Always-on (starts sharing the moment the app opens) is too aggressive and will erode trust
- Per-session is simpler than per-friend toggles for an MVP
- The toggle state can be persisted with `@AppStorage` so it survives app restarts if the user prefers always-on — they just have to opt into it explicitly once

A future enhancement could add per-friend granularity ("share with Alex but not Sam"), but per-session is the correct first version.
