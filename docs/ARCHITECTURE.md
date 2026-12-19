# Architecture

Reference map of the system as it is in code. Verified against the source on 2026-12-18. Update it when you change endpoints, schema, jobs or app structure. If this file and the code disagree, the code wins: fix this file.

## Shape

```
iOS app (SwiftUI) --HTTPS/JSON, Bearer JWT--> Express API (TypeScript) --Prisma--> PostgreSQL
                                               |-- in-process jobs (setInterval)
                                               '-- in-process caches (Map)
```

- One API server process. Jobs and caches live in memory, so they assume exactly one instance.
- No hosting, CI or environments exist in the repo. The iOS app talks to `http://localhost:3000/api` (hardcoded in `APIClient.swift`).

## iOS app: `WhatsTheMove/`

- Xcode project `WhatsTheMove.xcodeproj` with one app target, `WhatsTheMove` (bundle id `com.ayo.WhatsTheMove`). No test target, no Swift packages.
- Deployment target iOS 18.5, Swift 5 language mode, generated Info.plist with permission strings set in build settings (camera; location when-in-use and always).
- Classic Xcode groups: every Swift file is listed in `project.pbxproj`. A new file must be added there to compile.
- Frameworks: SwiftUI, Observation, MapKit, CoreLocation, AVFoundation (QR scanning), CoreImage (QR generation), Security (Keychain).

```
WhatsTheMove/WhatsTheMove/
  TheMoveApp.swift           @main; injects AuthenticationManager + LocationManager; brand colors (Color.tmOrange, Color.tmBackground)
  MainTabView.swift          3 tabs; on appear: preference check, location permission, presence heartbeat
  Models.swift               domain types (UserProfile, RecommendedVenue, ScoreTier, PreferenceCatalog, ...)
  Authentication/            LoginView, RegisterView
  Networking/
    APIClient.swift          singleton; every HTTP call; APIError; 401 -> logout
    APIModels.swift          Codable DTOs + toX() mappers into Models.swift types
    AuthenticationManager.swift  @Observable singleton: auth state, current user, preference gate
    LocationManager.swift    @Observable singleton: CLLocationManager wrapper + presence heartbeat
    KeychainHelper.swift     JWT storage
  RecommendationView.swift   "For You": map + ranked BarCards + degraded-state banners
  BarDetailSheet.swift       bar detail half-sheet: score breakdown, friends here, favorite
  ClosefriendsView.swift     close friends map (roaming locations), opt-in card, close-friend bubbles
  ProfileView.swift          profile, friends, requests
  ProfileCompletionView.swift  4 steps: demographics, prefs q1-q5, prefs q6-q10, favorite bars
  EditProfileView.swift      profile fields + location sharing toggle
  UserProfileCard.swift      another user's card with friend / close-friend actions
  UserSearchView.swift, CollegePicker.swift, QRCodeSheet.swift, QRScannerView.swift
```

View tree:

```
TheMoveApp
'-- isAuthenticated ? MainTabView : LoginView (+ RegisterView sheet)
    |-- ProfileCompletionView      fullScreenCover while preferencesCompleted == false
    |-- RecommendationView         tab "For You"     -> BarDetailSheet -> UserProfileCard
    |-- CloseFriendsView           tab "Close Friends": map or opt-in card, plus bubble row
    '-- ProfileView                tab "Profile"     -> EditProfileView, QRCodeSheet, UserSearchView, UserProfileCard
```

State pattern: app-wide state lives in `@Observable` singletons injected with `.environment(...)`. Screen data is `@State` inside views, and views call `APIClient.shared` from `@MainActor` async functions. There are no view models.

QR codes encode `whatsthemove://add/<userId>`. The scanner parses that string in the app. No URL scheme is registered, so these aren't deep links.

## Backend: `wtm-backend/whatsthemove-backend/`

Node + Express 4 + TypeScript (strict, CommonJS), Prisma 5, PostgreSQL, `jsonwebtoken` (30-day tokens, payload `{ userId }`), `bcrypt` (10 rounds), `csv-parse` for the venue seed.

```
src/
  server.ts            middleware (cors, json, snake->camel body converter, request log), routes, 404 + error handler, starts jobs
  routes/*.routes.ts   paths + authenticateToken
  controllers/*.controller.ts  validation, Prisma queries, response shaping
  services/            recommendation.service (score assembly), social-graph.service (friend tiers + S_social),
                       crowd-affinity.service (S_crowd), bar-profile.service (S_barfit), friend-tier-cache (10-min TTL Map)
  jobs/                presence-cleanup (every 5 min), affinity-matrix.job (on boot + 24 h), bar-profile.job (on boot + 24 h)
  constants/           presence.ts, recommendation.ts (weights, thresholds), preferences.ts (q1-q10 option ids), demographics.ts (industry + NYC neighborhood ids)
  middleware/          auth.middleware (JWT -> req.userId), case-converter.middleware
  utils/               prisma.util (client), jwt.util, password.util
prisma/
  schema.prisma, migrations/ (5 migrations, 2026-01-29 to 2026-04-13), seed.ts (reads bars.csv, upserts by placeId)
  venue_model_overhaul.sql   legacy one-off script, not part of the migration chain
```

Errors: `{ error: { message, code } }`, with codes in SCREAMING_SNAKE_CASE. JSON keys are camelCase. Each handler has its own try/catch.

## Data model (`prisma/schema.prisma`)

Model fields are camelCase and mapped to snake_case columns; tables are plural snake_case. Ids are uuids. Every foreign key cascades on delete.

- **User**: phoneNumber (unique), passwordHash, handle (unique; case-insensitive check in code), firstName, lastName, age, college, industry?, neighborhood?, locationSharingEnabled (default false), timestamps.
- **Friendship** and **CloseFriendship**: requesterId, addresseeId, status `pending | accepted`, unique on (requesterId, addresseeId). A close friendship requires an accepted friendship (enforced in the controller). Deleting a friendship also deletes the close friendship.
- **Venue**: placeId (unique, Google Places), name, address, neighborhood?, lat/lng, rating?, totalRatings?, priceLevel?, types[], businessStatus (default OPERATIONAL), phoneNumber?, website?, openingHours (JSON array of strings).
- **UserPreference**: 1:1 with User. `responses` JSON `{ q1..q10: optionId }`.
- **FavoriteBar**: user x venue, rank 1-5. Unique on (userId, venueId) and on (userId, rank).
- **Presence**: userId, venueId, enteredAt, lastSeenAt, active. Unique on (userId, venueId, active). Stale rows are deleted rather than flagged inactive, because the unique key would collide.
- **UserLocation**: 1:1 with User, roaming lat/lng plus updatedAt. Written only while sharing is on; deleted when sharing turns off.
- **AffinityMatrix**: one row per demographic field, JSON matrix (built by a job).
- **BarProfile**: 1:1 with Venue, JSON preference and demographic distributions, fanCount (built by a job).

## API (`/api`, Bearer JWT except auth and /health)

| Method | Path | Notes |
|---|---|---|
| GET | `/health` | no auth |
| POST | `/auth/register` | phone, password, handle `[a-zA-Z0-9_]{3,30}`, first/last name, age 18-120, college -> `{ user, token }` |
| POST | `/auth/login` | phone + password -> `{ user, token }` |
| GET / PUT | `/users/me` | PUT accepts any subset of firstName, lastName, age, college, handle, industry, neighborhood, locationSharingEnabled. Sharing off deletes UserLocation |
| GET | `/users/search?q=` | 2+ chars, max 20, with friendshipStatus / closeFriendStatus |
| GET | `/users/:userId` | profile + statuses. Doesn't return friendshipId / closeFriendshipId |
| GET | `/friends` | `{ friends, incomingRequests, outgoingRequests }` with friendshipId |
| POST | `/friends/request`, `/friends/accept/:friendshipId` | |
| DELETE | `/friends/:friendshipId` | decline, cancel or unfriend. Invalidates friend-tier cache for both users |
| GET | `/close-friends` | same shape as /friends |
| GET | `/close-friends/locations` | 403 `SHARING_DISABLED` if the requester isn't sharing. Otherwise close friends who share and have a location newer than 30 min |
| POST | `/close-friends/request`, `/close-friends/accept/:closeFriendshipId` | must already be friends |
| DELETE | `/close-friends/:closeFriendshipId` | |
| GET | `/venues/recommendations?lat=&lng=&limit=` | scored list (default 10, clamped 1-50). `?legacy=true` returns the old random path |
| GET | `/venues/search?q=` | name or neighborhood, used by the favorite picker |
| GET / PUT | `/preferences` | GET returns 404 `PREFERENCES_NOT_SET` if missing. PUT validates all 10 answers |
| GET / PUT | `/favorite-bars` | PUT replaces the whole list `{ favorites: [{ venueId, rank }] }` |
| DELETE | `/favorite-bars/:venueId` | shifts ranks to stay contiguous |
| POST | `/presence/update` | heartbeat `{ latitude, longitude }`: upserts UserLocation if sharing, checks in at the nearest venue within 50 m, returns `{ currentVenue }` |
| GET | `/presence/venue/:venueId` | everyone at a venue (handle, first name). No relationship check, and unused by iOS |
| GET | `/presence/friends` | friends currently at a venue, with venue coordinates |
| GET | `/debug/social-score`, `/debug/crowd-score`, `/debug/barfit-score` | `?userId=`; 404 when NODE_ENV=production |
| POST | `/debug/rebuild-affinity`, `/debug/rebuild-bar-profiles` | same gating |

## Recommendation engine

Full spec: `docs/RECOMMENDATION_SPEC.md`. The spec was written before the demographics refactor, so where it differs, the code below is current.

`score = 0.60 * S_social + 0.30 * S_crowd + 0.10 * S_barfit`, each in [0, 1] (`constants/recommendation.ts`).

- **S_social**: friends of degree 1, 2 and 3 present at the bar, weighted 1.0 / 0.4 / 0.15, then `1 - exp(-raw / 3)`. Friend tiers are cached for 10 min and invalidated on friendship changes.
- **S_crowd**: average demographic affinity between you and the people present. Affinity matrices come from every accepted friendship edge across the fields ageBucket (from age), university (= college), industry and neighborhood. A value with fewer than 10 edges falls back to a uniform row. With nobody present, the score is 0.
- **S_barfit**: similarity to a bar's fans (users who ranked it in their top 5, rank-weighted). Half preference answers, half demographics. A bar with fewer than 5 fans gets a neutral 0.5.
- Candidates: operational venues within 10 miles (or all venues, if fewer than 10 are in range), excluding the bar you're at. Ties break by distance, then name.
- `matchReasons`: "N friends here", "Popular with people like you" (crowd > 0.6), "Matches your vibe" (barfit > 0.6), "Right around the corner" (< 0.5 mi).
- Cold start: with no presence and no fan data, every bar scores 0.05, so the order is by distance.

## Presence and location

- iOS (`LocationManager`) asks for Always authorization when the main tab first appears. It then sends `POST /presence/update` every 60 s in the foreground and on significant location changes in the background. The heartbeat stops on logout.
- Presence: nearest operational venue within 50 m (`GEOFENCE_RADIUS_M`). It's active while lastSeenAt is under 15 min old (`PRESENCE_GRACE_MIN`). The cleanup job deletes stale rows every 5 min.
- Close friends map: UserLocation is upserted on each heartbeat while sharing is on. The map shows a location only while it's under 30 min old (`LOCATION_STALE_MINUTES`). iOS polls every 30 s.
- Every heartbeat scans all venues in memory (a TODO in `presence.controller.ts` suggests a spatial index at scale).
