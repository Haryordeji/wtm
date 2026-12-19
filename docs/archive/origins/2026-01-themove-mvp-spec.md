# The Move — MVP Technical Specification

**Version:** 1.1  

---

## 1. Product Overview

**What it is:** A socially-aware bar recommendation app for iOS that surfaces 4 "best-match" locations based on real-time passive check-ins from friends, mutuals, and academic peers.

**Core value:** Users never ask "what's the move tonight?" — the app tells them.

**Privacy model:** Users never see WHO is at a bar. Presence data feeds the algorithm invisibly (the "black box"). Users only see the output: 4 ranked bars.

---

## 2. Technical Stack

| Layer | Technology |
|-------|------------|
| iOS Client | Swift, SwiftUI, CoreLocation |
| Backend | Node.js, TypeScript, Express |
| Database | PostgreSQL |
| Cache / Real-time | Redis |
| Auth | Simple email/password (no SMS for MVP) |
| File Storage | S3-compatible (profile photos) |

---

## 3. User Identity & Onboarding

### 3.1 Account Creation

Users create an account with:
- Email and password (no verification required for MVP)
- Username (unique, searchable)
- Display name
- Age
- College (selected from predefined list)
- Profile photo (optional)

### 3.2 Academic Clusters

Each college in the database is mapped to a "caliber cluster" (e.g., Ivy+, Big Ten, SEC, ACC, Top 50, Other). This grouping drives fallback recommendations for users with sparse social graphs.

Cluster assignments are stored server-side. Users only select their college — they don't see or interact with clusters directly.

---

## 4. Social Graph

### 4.1 Friendships

- **Bidirectional:** User A sends request → User B accepts or declines → both become friends
- **Discovery:** Users find each other exclusively via username search
- **Close Friends:** Any friend can be toggled as a "close friend,"

### 4.2 Mutuals

Mutuals are friends-of-friends (first degree only). If User A is friends with User B, and User B is friends with User C, then User C is a mutual of User A.

---

## 5. Location & Presence System

### 5.1 Location Model (Always + Precise Required)

The MVP requires:
- **Location authorization:** Authorized Always
- **Accuracy:** Full Accuracy (Precise Location enabled)

The app blocks usage until both are enabled (see Section 9).

### 5.2 Geofencing Strategy (Dynamic Bar Geofences)

iOS limits apps to **20 simultaneous region monitors**, so the app cannot geofence every bar and cannot rely on large neighborhood geofences for accurate "arrived at bar" detection.

Instead, the app uses **dynamic bar geofences**:
- The backend returns up to **20 bars near the user** to monitor (the "geofence seed set")
- The iOS app registers those bars as `CLCircularRegion` regions
- Region entry is treated as a strong signal the user is at/near a bar (validated by a one-shot precise location fix)


### 5.3 Passive Check-In

Check-ins are entirely passive — users never manually "check in."

**Trigger:** User's device enters a monitored **bar** geofence.

**Process (high-level):**
1. iOS wakes briefly in background on region entry.
2. App requests a **single precise location fix** to validate proximity.
3. App posts a check-in event to the server.

**Matching:** Server validates the user is within a proximity threshold (e.g., 50 meters) of a known bar and records presence.

**TTL:** Presence expires after 2 hours unless refreshed by a new geofence-triggered check-in.

### 5.4 Presence Storage

Presence data is stored in Redis for fast read/write:
- Which bar each user is currently at (with TTL)
- Which users are at each bar (with timestamps)
- Check-in timestamps

PostgreSQL stores persistent data: users, friendships, bars, colleges, neighborhoods.

---

## 6. Recommendation Engine

### 6.1 Recommendation Flow (In Words)

Recommendations are computed **on-demand** using the requesting user’s current location as the anchor, and the system’s passive presence signals as the social/vibe signal.

**Step-by-step:**
1. **User opens the app** (or pulls to refresh).
2. The iOS app requests a **single current location fix** (Precise, already required by the MVP gate).
3. The app calls `GET /recommendations` with the user’s **lat/lng** (and session token).
4. The backend:
   - Finds candidate bars within `RECOMMENDATION_RADIUS_MILES` of the provided coordinate.
   - Scores candidates using presence signals (friends/mutuals/caliber peers currently present) plus secondary heuristics.
   - Returns exactly **4 bars**, ranked.

**Important separation of concerns:**
- **Location for recommendations** is gathered when the user requests recommendations (foreground / on-demand).
- **Location for presence** is gathered passively via geofence entry events (background / event-driven), and presence feeds the scoring.

### 6.2 When Recommendations Are Calculated

- **On app open:** Recommendations are generated fresh when the user opens the app (using the user’s current lat/lng).
- **Staleness:** Results are cached for 30 minutes; after that, they're marked stale.
- **Refresh:** User can manually pull-to-refresh at any time to recalculate.

### 6.3 Scoring Logic

Each bar receives a score based on who is currently there, relative to the requesting user.

**Scoring tiers (highest to lowest weight):**

| Tier | Description | Relative Weight |
|------|-------------|-----------------|
| Friends | Direct accepted friendships | Highest |
| Mutuals | Friends of friends (1st degree) | Medium |
| Caliber Match | Users in same academic cluster | Low |

**Age proximity boost:** Bars where the average occupant age is within ±2-3 years of the user receive a score bonus. This influences ranking but does not filter bars out.

### 6.4 Traveling Party Filter

To avoid recommending a bar just because the user's close friend or friend is already with them:

- If a friend checked into the **same bar** within **5 minutes** of the user, they are assumed to be traveling together
- Traveling companions do not contribute to that bar's recommendation score
- This prevents "you should go to the bar you're already at with your friend"

### 6.5 Geographic Filter

Recommendations are limited to bars within a configurable radius (in miles) of the user's current location. This radius should be a tunable parameter in the backend.

### 6.6 Output

The engine always returns exactly **4 bars**, sorted by score descending.

Each recommendation includes:
- Bar identity (name, address, neighborhood)

### 6.7 Fallback: Curated House Picks

When the algorithm cannot find 4 bars with social relevance (common in early days with low density):

- Each neighborhood has a set of pre-tagged "house pick" bars assigned during data seeding
- The engine fills remaining slots with house picks from nearby neighborhoods
- This ensures the user always sees 4 recommendations, never an empty state

---

## 7. Data Model Overview

### 7.1 PostgreSQL (Persistent)

**Users:** id, email, password hash, username, display name, age, college reference, profile photo URL, timestamps

**Colleges:** id, name, caliber cluster enum

**Friendships:** id, requester, addressee, status (pending/accepted/declined), close friend flag, timestamps

**Neighborhoods:** id, name, center lat/lng (optional), radius in meters (optional)
- Note: neighborhoods are used for labeling, grouping, and house-pick fallback. They are not used for iOS geofence registration in the MVP.

**Bars:** id, name, address, lat/lng, neighborhood reference, active flag, house pick flag

### 7.2 Redis (Ephemeral)

**User presence:** Maps user ID → current bar ID (with 2-hour TTL)

**Bar occupants:** Maps bar ID → set of user IDs currently present

**Check-in timestamps:** Maps user ID → timestamp of last check-in (for traveling party calculation)

**Session tokens:** Maps token → user ID (with 30-day TTL)

---

## 8. API Overview

### 8.1 Auth
- Create account (email, password, profile fields)
- Login (email, password → session token)
- Logout (invalidate token)

### 8.2 Users
- Get current user profile
- Update profile (display name, photo)
- Search users by username

### 8.3 Friends
- List friends (with close friend flag)
- List pending requests received
- Send friend request
- Accept/decline request
- Remove friend
- Toggle close friend status

### 8.4 Location / Presence
- Check-in (lat/lng, optional barId hint → server validates and records presence)
- (Optional) Checkout / end presence (explicitly clears presence)

### 8.5 Recommendations
- Get recommendations (lat/lng → returns 4 bars, with highest match at the top)

### 8.6 Reference Data
- List colleges (for onboarding dropdown)
- List neighborhoods (for UI labeling / grouping; not for geofence registration)
- List bars (optional admin/debug; not required for MVP UI)

### 8.7 Geofence Seed (NEW)
- Get geofence seed bars (lat/lng → returns up to 20 closest bars to monitor via iOS region monitoring)
  - Used by iOS to register dynamic bar geofences within iOS’s 20-region limit

---

## 9. iOS App Behavior (Always + Precise Required)

### 9.1 Location Requirements (Hard Gate)
The app REQUIRES:
- Location authorization: Authorized Always
- Accuracy authorization: Full Accuracy (Precise Location enabled)

If either is missing, the user is blocked behind a "Enable Location" gate screen until resolved.

Relevant iOS constraints:
- Region monitoring (geofencing) supports up to 20 regions per app.
- Authorization is requested via CLLocationManager APIs; some upgrades may require user action in Settings.

### 9.2 Permission Gate UX (MVP Flow)

State machine on app launch (post-auth, or immediately after auth completes):

A) If location services are disabled system-wide:
- Show "Turn on Location Services" screen with CTA: Open Settings

B) If authorizationStatus == notDetermined:
1. Show pre-prompt explainer screen
2. Call requestWhenInUseAuthorization()
3. After user grants When In Use, immediately call requestAlwaysAuthorization()
   - If iOS does not present an Always upgrade prompt, instruct user to enable Always via Settings.

C) If authorizationStatus != authorizedAlways:
- Show "Enable Always Location" screen with CTA: Open Settings (deep link)

D) If accuracyAuthorization != fullAccuracy:
- Show "Enable Precise Location" screen with CTA: Open Settings (deep link)
- (Optional MVP enhancement) Attempt requestTemporaryFullAccuracyAuthorization() for a one-time elevation, but the requirement for this product is persistent Full Accuracy.

Only after BOTH Authorized Always and Full Accuracy are true does the user proceed into the main app.

### 9.3 Geofence Registration (Dynamic Bar Geofences)

Goal: monitor bar arrival, not neighborhood entry.

On app launch (after passing the permission gate), and on subsequent refresh triggers:
1. Obtain a single location fix (requestLocation()).
2. Call GET /geofence-seed?lat=...&lng=...
   - Server returns up to 20 bars to monitor near the user.
3. Register each bar as a CLCircularRegion:
   - radius = GEOFENCE_RADIUS_METERS (e.g., 100–150m)
   - notifyOnEntry = true
   - notifyOnExit = true (optional; used for faster "leave" semantics)
4. Remove regions that are no longer in the returned set and add new ones.

Refresh triggers (MVP):
- On app cold start / foreground open
- Optional: on significant location change (low-power) to swap the 20-bar set without continuous GPS

### 9.4 Background Check-In Flow (Region Entry)

When iOS triggers didEnterRegion(barRegion):
1. App is woken briefly in the background.
2. App requests a single location fix (requestLocation()) to validate proximity.
3. App POSTs /check-in with:
   - timestamp
   - lat/lng
   - (optional) region barId as a hint
4. Server matches to nearest bar (within BAR_PROXIMITY_METERS) and records presence.

Rate limiting (MVP):
- Do not post /check-in more than once every CHECKIN_COOLDOWN_MINUTES unless bar changes.
- If the matched bar is same as last bar and TTL is already active, server may simply extend TTL.

### 9.5 Background Exit Handling (Optional, MVP-friendly)

When didExitRegion(barRegion):
- Option A (simplest): do nothing; rely on TTL expiry.
- Option B (better presence): POST /checkout (or /presence/end) to clear user presence quickly.

### 9.6 Foreground Behavior
- On app open: request a single location fix, then fetch recommendations from server with lat/lng
- Display 4 bar cards with vibe levels
- Pull-to-refresh: request a new location fix and re-fetch recommendations
- Stale indicator after STALE_THRESHOLD_MINUTES prompts refresh

---

## 10. Seed Data Requirements

### 10.1 Colleges
Pre-populate ~50-100 colleges with caliber cluster assignments. Cover major schools across Ivy+, Big Ten, SEC, ACC, and other groupings.

### 10.2 Neighborhoods
Define ~15-18 NYC neighborhoods (names + rough boundaries/centers) to support:
- Bar labeling and grouping
- House-pick fallback organization
- Basic UI affordances (e.g., “East Village” tag)

Neighborhoods are **not** used for iOS geofence registration in the MVP.

### 10.3 Bars
Manually curate ~50+ bars across target neighborhoods. Each bar needs:
- Name and address
- Coordinates (lat/lng)
- Neighborhood assignment
- House pick flag (tag ~2-3 per neighborhood as fallbacks)

---

## 11. MVP Scope Summary

### Included
- Account creation (email/password, no verification)
- User profiles with college and age
- Username search and bidirectional friending
- Close friend toggle
- Always + Precise location hard gate
- Dynamic bar geofencing (up to 20 monitored bars near user)
- Passive 2-hour TTL presence via geofence-triggered check-ins
- 4-bar recommendations with friend/mutual/caliber scoring
- Age proximity boost
- Traveling party filtering
- Geographic radius filtering (based on requesting user’s current lat/lng)
- Curated fallback house picks

### Deferred
- SMS/OTP verification
- Push notifications
- Invisible mode
- 2nd/3rd degree mutuals
- Historical hot spots fallback
- Manual check-in option
- Bar detail screens
- In-app messaging

---

## 12. Open Parameters (Tunable)

These values should be configurable without code changes:

| Parameter | Description | Suggested Default |
|-----------|-------------|-------------------|
| `PRESENCE_TTL_MINUTES` | How long a check-in lasts | 120 |
| `STALE_THRESHOLD_MINUTES` | When recommendations are marked stale | 30 |
| `BAR_PROXIMITY_METERS` | Max distance to validate GPS proximity to a bar | 50 |
| `RECOMMENDATION_RADIUS_MILES` | Max distance for recommended bars (from request lat/lng) | 3 |
| `TRAVELING_PARTY_WINDOW_MINUTES` | Time window for same-bar arrival | 5 |
| `AGE_BOOST_RANGE_YEARS` | Age proximity for scoring bonus | 3 |
| `FRIEND_WEIGHT` | Score multiplier for friends | 50 |
| `MUTUAL_WEIGHT` | Score multiplier for mutuals | 20 |
| `CALIBER_WEIGHT` | Score multiplier for caliber peers | 5 |
| `AGE_BOOST_WEIGHT` | Score bonus for age proximity | 10 |
| `GEOFENCE_MAX_REGIONS` | iOS region monitor cap enforced by app | 20 |
| `GEOFENCE_RADIUS_METERS` | Radius for bar geofences | 120 |
| `CHECKIN_COOLDOWN_MINUTES` | Minimum time between check-ins (unless bar changes) | 10 |

---

*End of Specification*
