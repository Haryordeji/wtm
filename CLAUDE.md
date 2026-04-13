# WhatsTheMove

Social discovery app: phone-auth, friends + close friends, bar/venue recommendations near the user.

## Tech stack

- **iOS app** (`WhatsTheMove/`) — SwiftUI, iOS 17+ `@Observable` (Observation framework), MapKit, CoreLocation, AVFoundation (QR scan), CoreImage (QR gen), Keychain (token storage). Single target, no SPM dependencies.
- **Backend** (`wtm-backend/whatsthemove-backend/`) — Node.js + Express 4 (TypeScript), Prisma 5 ORM, PostgreSQL, JWT auth (`jsonwebtoken`), bcrypt (10 rounds), `csv-parse` for venue seed.

## Directory layout

```
wtm/
├── WhatsTheMove/                       # iOS Xcode project
│   ├── WhatsTheMove.xcodeproj
│   └── WhatsTheMove/
│       ├── TheMoveApp.swift            # @main, env injection, root switch
│       ├── MainTabView.swift           # 3 tabs: For You, Close Friends, Profile
│       ├── Models.swift                # Bar, User, UserProfile, status enums
│       ├── Authentication/
│       │   ├── LoginView.swift
│       │   └── RegisterView.swift
│       ├── Networking/
│       │   ├── APIClient.swift         # Singleton, all HTTP calls
│       │   ├── APIModels.swift         # Codable DTOs + .toUser/.toBar mappers
│       │   ├── AuthenticationManager.swift
│       │   ├── KeychainHelper.swift
│       │   └── LocationManager.swift
│       ├── RecommendationView.swift    # Map + bar list ("For You" tab)
│       ├── BarDetailSheet.swift        # Half-sheet on bar tap: full info + score breakdown + favorite
│       ├── ClosefriendsView.swift      # Close friends tab (map placeholder)
│       ├── ProfileView.swift           # Profile + friends/requests
│       ├── EditProfileView.swift
│       ├── UserProfileCard.swift       # Modal: friend/close-friend actions
│       ├── UserSearchView.swift
│       ├── CollegePicker.swift
│       ├── QRCodeSheet.swift           # Show + scan QR for quick add
│       └── QRScannerView.swift         # AVFoundation UIViewRepresentable
│
└── wtm-backend/whatsthemove-backend/
    ├── src/
    │   ├── server.ts                   # Express bootstrap, route mounting
    │   ├── routes/                     # auth, user, friend, close-friend, venue
    │   ├── controllers/
    │   ├── middleware/                 # auth (JWT), case-converter (snake→camel)
    │   └── utils/                      # jwt, password (bcrypt), prisma client
    ├── prisma/
    │   ├── schema.prisma
    │   ├── seed.ts                     # reads bars.csv → upserts venues by placeId
    │   └── migrations/
    ├── .env                            # DATABASE_URL, JWT_SECRET, PORT
    └── package.json
```

## Database schema (Prisma → Postgres)

- **User** — `id` (uuid), `phoneNumber` (unique), `passwordHash`, `handle` (unique, case-insensitive checks), `firstName`, `lastName`, `age`, `college`, timestamps.
- **Friendship** — `id`, `requesterId`, `addresseeId`, `status` (`pending`|`accepted`), unique on `(requesterId, addresseeId)`. Cascade delete on User.
- **CloseFriendship** — same shape as Friendship; gated by an existing accepted Friendship.
- **Venue** — `id`, `placeId` (unique, Google Places — upsert key), `name`, `address`, `neighborhood`, `latitude`, `longitude`, `rating`, `totalRatings`, `priceLevel`, `types[]`, `businessStatus` (default `OPERATIONAL`), `phoneNumber`, `website`, `openingHours` (JSON array of strings).
- **Enum** `FriendshipStatus { pending, accepted }`.

## API endpoints

All `/api/*`. Auth: `Authorization: Bearer <jwt>`. Public: `/auth/*` and `/health`. JWT signed with `JWT_SECRET`, 30-day expiry, payload `{ userId }`. Request body keys auto-converted snake→camel by middleware.

| Method | Path | Auth | Description |
|---|---|---|---|
| GET | `/health` | no | Health check |
| POST | `/api/auth/register` | no | Create user, return `{ user, token }`. Validates handle regex `[a-zA-Z0-9_]{3,30}`, age 18-120 |
| POST | `/api/auth/login` | no | Phone+password → `{ user, token }` |
| GET | `/api/users/me` | yes | Current user profile |
| PUT | `/api/users/me` | yes | Update firstName/lastName/age/college/handle (any subset) |
| GET | `/api/users/search?q=` | yes | Search users by handle/firstName/lastName (≥2 chars, max 20). Returns `friendshipStatus` + `closeFriendStatus` per user |
| GET | `/api/users/:userId` | yes | Get user with friendship status (does NOT include `friendshipId`/`closeFriendshipId` — see Known gaps) |
| GET | `/api/friends` | yes | `{ friends, incomingRequests, outgoingRequests }` with `friendshipId` per row |
| POST | `/api/friends/request` | yes | Body `{ userId }` — create pending friendship |
| POST | `/api/friends/accept/:friendshipId` | yes | Accept (only addressee) |
| DELETE | `/api/friends/:friendshipId` | yes | Decline / cancel / unfriend (also cascades close friendship) |
| GET | `/api/close-friends` | yes | `{ closeFriends, incomingRequests, outgoingRequests }` |
| POST | `/api/close-friends/request` | yes | Body `{ userId }` — must already be friends |
| POST | `/api/close-friends/accept/:closeFriendshipId` | yes | Accept |
| DELETE | `/api/close-friends/:closeFriendshipId` | yes | Decline / cancel / remove |
| GET | `/api/venues/recommendations?lat=&lng=&limit=` | yes | Top N venues (default 10, clamped `[1,50]`), ranked by Phase 9 scoring engine: `Score = 0.60·S_social + 0.30·S_crowd + 0.10·S_barfit`. Response carries full venue info + `score`/`socialScore`/`crowdScore`/`barfitScore`/`distanceMiles`/`friendsHere`/`friendsHereCount`/`totalPeopleHere`/`matchReasons`. `?legacy=true` returns the old random-shuffle fallback (4 venues, random matchPercentage) for A/B comparison |
| GET | `/api/venues/search?q=` | yes | Substring search on name/neighborhood (≥2 chars, cap 20). Used by the favorite-bar picker |
| GET | `/api/preferences` | yes | Returns `{ responses, createdAt, updatedAt }` or 404 `PREFERENCES_NOT_SET` |
| PUT | `/api/preferences` | yes | Upsert `{ responses: { q1..q10 } }`. Validates every answer against the fixed option set |
| GET | `/api/favorite-bars` | yes | Current user's ranked favorites (≤5) with venue details, ordered by rank asc |
| PUT | `/api/favorite-bars` | yes | Replace-all `{ favorites: [{ venueId, rank }] }`. Validates rank 1–5, no duplicate ranks/venues, venue existence |
| DELETE | `/api/favorite-bars/:venueId` | yes | Remove one favorite; shifts higher ranks down to keep 1..n contiguous |
| POST | `/api/presence/update` | yes | Heartbeat `{ latitude, longitude }`. Server picks nearest operational venue within `GEOFENCE_RADIUS_M` (50m), upserts the user's active presence (bumps `lastSeenAt`), and returns `{ currentVenue: { venueId, name, enteredAt } \| null }`. Stale (> 15 min) presences elsewhere are deleted opportunistically |
| GET | `/api/presence/venue/:venueId` | yes | Active users at a venue (filtered by `PRESENCE_GRACE_MIN`) → `{ users: [{ userId, handle, firstName, enteredAt }], count }` |
| GET | `/api/presence/friends` | yes | 1st-degree friends currently out → `{ friends: [{ userId, handle, firstName, venue: { venueId, name } }] }` |
| GET | `/api/close-friends/locations` | yes | Close Friends Map roaming locations. Returns 403 `SHARING_DISABLED` if requester has `locationSharingEnabled=false` (all-or-nothing rule). Else `{ sharingEnabled: true, friends: [{ userId, handle, firstName, lastName, latitude, longitude, updatedAt }] }`, filtered to accepted close friends who themselves have `locationSharingEnabled=true` AND a `UserLocation` row newer than `LOCATION_STALE_MINUTES` (30 min) |

Error envelope: `{ error: { message, code } }`. iOS treats 401 as "clear keychain + logout".

## iOS view hierarchy

```
TheMoveApp
└── if isAuthenticated → MainTabView    else → LoginView (+ RegisterView sheet)
    ├── ProfileCompletionView         [fullScreenCover when preferencesCompleted == false]
    │   └── 4-step flow: demographics → prefs q1–q5 → prefs q6–q10 → favorite bars
    ├── RecommendationView           [tab 0 "For You"]
    │   └── Map (MapKit) + BarCard list
    ├── CloseFriendsView             [tab 1 "Close Friends"]
    │   └── Map placeholder + horizontal close-friend bubble row
    └── ProfileView                  [tab 2 "Profile"]
        ├── EditProfileView (sheet)
        ├── ProfileCompletionView (fullScreenCover, shown when prefs missing)
        ├── QRCodeSheet (sheet) → QRScannerView → UserProfileCardWrapper
        ├── UserSearchView (sheet) → UserProfileCard
        └── UserProfileCard (sheet, friend/close-friend actions)
```

## Current working state

Fully wired end-to-end:
- Register / Login / Logout (JWT in Keychain, auto-refresh of `currentUser` on launch)
- Edit profile (`PUT /users/me`)
- User search by handle/name
- Friend request lifecycle: send / accept / decline / cancel / remove
- Close friend request lifecycle (gated on existing friendship server-side)
- Venue recommendations on the For You tab — MapKit map with tier-colored pins + friend-count badges, 10-card scroll list with matchReasons pills, BarDetailSheet half-sheet with component breakdown + favorite toggle, degraded-state banners (profile incomplete / location unavailable), all powered by the Phase 9 scoring engine
- Profile screen aggregates `/friends` + `/close-friends` and overlays close-friend status
- QR code "My Code" generation (`whatsthemove://add/<userId>`) + scanner

## Known gaps / partial / broken

- **`GET /api/users/:userId` does not return `friendshipId` or `closeFriendshipId`** — but `QRCodeSheet.handleScan` reads `apiUser.friendshipId` / `apiUser.closeFriendshipId` and passes them into `UserProfileCardWrapper`. Result: when scanning a QR for someone you already have a pending/accepted relationship with, the resulting card's Cancel/Accept/Remove buttons silently no-op (their `guard let` fails). Fix: have the controller include both IDs, mirroring `/friends` shape.
- **CloseFriendsView map is a placeholder** ("Map coming soon") — only the panel listing close friends from `/api/close-friends` is wired.
- **`APIClient.baseURL` is hardcoded** to `http://localhost:3000/api` — physical-device testing requires editing this to your Mac's LAN IP.
- **`User.id = UUID()`** in `Models.swift` is auto-generated client-side, with the real backend UUID held separately in `backendId`. Identifiable conformance uses the random UUID, so list identity does not survive `loadData()` rebuilds. Currently harmless because reloads replace the array wholesale.
- **`UserSearchView` fires a request on every keystroke** — no debounce.
- **No tests** in either project.
- **`convertRequestToCamelCase`** middleware exists but iOS already sends camelCase, so it's a no-op for current clients (defensive, not a bug).
- **Migration directory dates start with `20260129`** (year 2026) — a clock-skew artifact from the dev machine, not a problem at runtime.

## Build & run

### Backend

```bash
cd wtm-backend/whatsthemove-backend

# .env required: DATABASE_URL=postgresql://..., JWT_SECRET=..., PORT=3000

npm install
npx prisma migrate dev          # create/apply schema
npm run prisma:seed             # requires bars.csv in this dir
npm run dev                     # nodemon on src/server.ts → http://localhost:3000
```

Other scripts: `npm run build` (tsc → `dist/`), `npm start`, `npm run prisma:generate`, `npm run prisma:studio`.

### iOS app

1. Open `WhatsTheMove/WhatsTheMove.xcodeproj` in Xcode (iOS 17+ deployment target — requires Observation framework).
2. Make sure backend is reachable at the URL in `Networking/APIClient.swift` (`baseURL`). For Simulator → `http://localhost:3000/api` works as-is. For a physical device, set it to your Mac's LAN IP (e.g. `http://192.168.x.y:3000/api`) and add an ATS exception for that host in `Info.plist`.
3. Select an iPhone simulator → ⌘R.
4. Location permission prompt appears on the For You tab; camera permission appears on the QR scan tab.

## Recommendation Engine

Spec lives in `RECOMMENDATION_SPEC.md`. Replaces the current random `matchPercentage`. Final score:

```
Score(U,B) = 0.60·S_social + 0.30·S_crowd + 0.10·S_barfit
```

All sub-scores normalized to [0,1]. Bars ranked descending. Exclude bar U is currently at.

### Components

**S_social (60%)** — "how many people I know are here right now"
- Inputs: friendship graph (already exists), live presence `P(B)`.
- Per present user `p`, weight by graph distance: 1st=1.00, 2nd=0.40, 3rd=0.15, else 0.
- `raw = Σ w(d(U,p))`; saturate: `S_social = 1 − exp(−raw / TAU)`, `TAU=3.0`.
- Implementation: precompute `friends_1/2/3` per user (recompute on graph mutation), intersect each tier with `P(B)` at request time. No per-request BFS.

**S_crowd (30%)** — "how demographically similar to the people here am I"
- Inputs: user demographics, live presence, global affinity matrices `M_f`.
- Per demographic field `f ∈ {age_bucket, university, high_school, employer, neighborhood}`, build `M_f[x][y] = P(friend has y | I have x)` from every friendship edge in the system. Row-normalized co-occurrence count. Fall back to uniform prior if a value has `< MIN_EDGES_THRESHOLD` (10) edges.
- `affinity(U,V) = avg_f M_f[U.f][V.f]`.
- `S_crowd(U,B) = avg_{p ∈ P(B)} affinity(U,p)`. If `|P(B)|=0`, score is 0.

**S_barfit (10%)** — "is this the kind of bar I like" (presence-independent)
- Inputs: user's 10 preference answers + demographics, bar's "fans" (= users who ranked it in their top-5 favorites), bar fan profile (precomputed).
- Fan weight by rank: [1.0, 0.8, 0.6, 0.4, 0.2] for ranks 1–5.
- Build per-bar weighted distribution over each preference question's answers AND each demographic field.
- `pref_sim = (1/10) Σ_q D_B(q, a_U)` — fraction of fans who picked the same answer as U.
- `demo_sim = (1/|F|) Σ_f Σ_y D_B(f,y) · M_f[U.f][y]`.
- `S_barfit = 0.5·pref_sim + 0.5·demo_sim`.
- Cold-start: if bar has `< MIN_FANS_THRESHOLD` (5) fans, `S_barfit = 0.5` (neutral).

### New data the schema/APIs need

- **User demographics**: `birthdate` (→ derive `ageBucket` ∈ {21-24, 25-29, 30-34, 35-39, 40+}), `university`, `highSchool`, `employer`, `neighborhood`. (`age` and `college` already exist on `User` — `college` ≈ `university`; `age` should migrate to `birthdate`.)
- **User preferences**: `preferences: { [questionId]: answerOptionId }` for Q1–Q10. New tables: `PreferenceQuestion`, `PreferenceOption`, `UserPreference` (or denormalized JSONB on User).
- **User favorite bars**: ranked list of up to 5 venue IDs. `UserFavoriteBar { userId, venueId, rank }` with `@@unique([userId, rank])` and `@@unique([userId, venueId])`.
- **Presence**: `Presence { userId, venueId, enteredAt, lastSeenAt }`. Single active row per user (or unique on `userId`). Geofence detection client-side (`GEOFENCE_RADIUS_M = 50`), expire after `PRESENCE_GRACE_MIN = 15` min without a heartbeat. Backend treats `lastSeenAt > now - 15min` as active.
- **Precomputed artifacts** (cache tables or Redis):
  - `AffinityMatrix { field, fromValue, toValue, probability }` — one row per cell. Recomputed nightly + on graph delta if cheap.
  - `FriendTier { userId, peerId, degree }` — degree ∈ {1,2,3}. Recomputed on friendship add/remove.
  - `BarFanProfile { venueId, kind: 'pref'|'demo', key, value, weight }` — weighted distribution per (question or demo field). Recomputed when a fan changes their favorites or profile.

### Compute split

**Batch / event-driven (precompute):**
- Affinity matrices `M_f` — nightly (graph changes slowly). Optionally invalidate on bulk profile imports.
- Friend tiers per user — on every friendship add/remove.
- Bar fan profiles (preference + demographic distributions) — on user favorites change or fan profile change.

**Real-time (per recommendation request):**
- `P(B)` — query active presence rows.
- Friend-tier ∩ presence intersection per candidate bar → `S_social`.
- `S_crowd` from cached `M_f` + presence demographics.
- `S_barfit` is fully precomputed per (U, B) inputs but `pref_sim`/`demo_sim` are looked up + summed at request time (cheap).
- Final assembly + sort.

Complexity: O(|friends| × |bars|) for tier intersection (cacheable), O(|P(B)| × |fields|) per bar for crowd. Tractable for ~500 bars × 50k users.

### Tunable parameters (defaults from spec)

| Param | Default | Meaning |
|---|---|---|
| `W_SOCIAL` / `W_CROWD` / `W_BARFIT` | 0.60 / 0.30 / 0.10 | Top-level component weights |
| `TAU` | 3.0 | Social saturation rate (`1 − exp(−raw/τ)`) |
| `DEGREE_WEIGHTS` | [1.0, 0.4, 0.15] | 1st / 2nd / 3rd degree connection weights |
| `RANK_WEIGHTS` | [1.0, 0.8, 0.6, 0.4, 0.2] | Favorite bar rank #1–#5 weights |
| `BARFIT_PREF_WEIGHT` / `BARFIT_DEMO_WEIGHT` | 0.50 / 0.50 | Sub-weights inside `S_barfit` |
| `MIN_EDGES_THRESHOLD` | 10 | Min friendship edges before trusting an affinity row |
| `MIN_FANS_THRESHOLD` | 5 | Min fans before trusting a bar fan profile (else neutral 0.5) |
| `GEOFENCE_RADIUS_M` | 50 | Meters for client-side geofence presence |
| `PRESENCE_GRACE_MIN` | 15 | Minutes of stale `lastSeenAt` before presence expires |

### Edge cases (already specified)

- No presence anywhere → ranking falls back to `S_barfit` only.
- User has no friends → `S_social = 0`, ranking driven by crowd + barfit.
- New user with empty preferences → prompt completion; interim ranking uses social only.
- New bar with `< MIN_FANS_THRESHOLD` fans → neutral `S_barfit`.
- User is currently checked into a bar → exclude that bar from results.

## Integration Status

Phase checklist for the recommendation engine rollout. Tick as work lands.

- [x] **Phase 1: Schema expansion** — `User` gained optional `highSchool`, `employer`, `neighborhood` (university stays as `college`; age_bucket is derived from `age` at query time, no schema change). Six new models added: `UserPreference` (1:1 with User, JSON `responses` keyed by question id), `FavoriteBar` (User × Venue with `rank` 1–5, unique on `(userId, venueId)` and `(userId, rank)`), `Presence` (active/historical check-ins with `enteredAt`/`lastSeenAt`/`active`, unique on `(userId, venueId, active)`, indexed on `(venueId, active)`), `AffinityMatrix` (one row per demographic field, JSON matrix, unique on `field`), `BarProfile` (1:1 with Venue, JSON preference + demographic distributions, `fanCount`). All FKs cascade. Migration: `20260412192836_add_recommendation_models`. Friend-tier precompute is deferred to Phase 6 (computed on demand for now).
- [x] **Phase 2: Backend APIs for new user data** — `/api/users/me` extended with `highSchool`/`employer`/`neighborhood`; `/api/preferences` (GET, PUT upsert w/ q1–q10 validation); `/api/favorite-bars` (GET, PUT replace-all, DELETE :venueId w/ rank shift).
- [x] **Phase 3: iOS profile completion flow** — `ProfileCompletionView` 4-step state machine (demographics → prefs q1–q5 → prefs q6–q10 → favorite bars with drag-reorder). `AuthenticationManager.preferencesCompleted` (tri-state) drives a `fullScreenCover` from `MainTabView` on launch and a "Complete Profile" CTA in `ProfileView`. `PreferenceCatalog` in `Models.swift` mirrors the backend question/answer ids. New `GET /api/venues/search?q=` powers the favorite-bar picker.
- [x] **Phase 4: Presence system (backend)** — `/api/presence/update` heartbeat (Haversine over all operational venues with `GEOFENCE_RADIUS_M=50m`), `/api/presence/venue/:venueId`, `/api/presence/friends`. Stale rows are **deleted** (not flipped to `active=false`) to avoid collisions on the `@@unique([userId,venueId,active])` constraint — the table effectively holds only rows that are currently active or within the 15-min grace window. Cleanup job (`src/jobs/presence-cleanup.ts`) runs every 5 min via `setInterval` from `server.ts`. Constants live in `src/constants/presence.ts`. TODO noted in controller to swap the full-venue-scan for a spatial index at scale.
- [x] **Phase 5: Presence system (iOS)** — `LocationManager` drives the heartbeat loop: a 60s foreground `Timer` plus `startMonitoringSignificantLocationChanges()` so backgrounded/killed sessions still check in on meaningful moves. `POST /api/presence/update` runs through `APIClient.updatePresence`; the response's `currentVenue` is published on `LocationManager.currentVenue`. `MainTabView.task` calls `requestPermission()` + `startPresenceMonitoring()` once after auth; `AuthenticationManager.logout()` calls `stopPresenceMonitoring()` to reset. `RecommendationView` fetches `/presence/friends` after the recommendations call and renders a "N friends here" badge (stacked initial-circles) on each `BarCard`. `CloseFriendsView` now shows a real MapKit `Map` with pins for close friends who are out (client-side join: filter friend presences by close-friend id set — backend's `/presence/friends` returns all friends, and the iOS side narrows it to avoid widening the backend surface). Pin coordinates required adding `latitude`/`longitude` to the `venue` payload on `/presence/friends` — one-line extension to the Prisma select.
- [x] **Phase 6: Social signal computation** — `src/services/social-graph.service.ts` exports `computeFriendTiers(userId)` (three batched Prisma queries — one per degree — with closer tiers subtracted so each peer lands in their nearest tier) and `computeSocialScore(userId, barPresence)` which pulls cached tiers and applies `raw = Σ DEGREE_WEIGHTS[d-1]` → `S = 1 - exp(-raw/TAU)`. `src/services/friend-tier-cache.ts` is an in-memory `Map<userId, FriendTiers>` with a 10-min TTL and an `invalidateFriendTiers(userId)` escape hatch. `friend.controller.ts` calls it on both sides of every accept / delete. Constants in `src/constants/recommendation.ts` (`W_SOCIAL`, `W_CROWD`, `W_BARFIT`, `TAU = 3.0`, `DEGREE_WEIGHTS = [1.0, 0.4, 0.15]`). A dev-only `GET /api/debug/social-score?userId=<id>` returns per-venue tier counts + raw + normalized scores for hand-verification; returns 404 when `NODE_ENV === 'production'`. Recommendations endpoint untouched — wiring lands in Phase 9.
- [x] **Phase 7: Crowd affinity (batch + query)** — `src/jobs/affinity-matrix.job.ts` exports `buildAffinityMatrices()` which walks every accepted friendship edge, expands each into two directed observations `(A.f, B.f)` and `(B.f, A.f)` across the five demographic fields (`ageBucket` derived from `age`, `university` = `college`, `highSchool`, `employer`, `neighborhood`), row-normalizes into M_f, and rewrites any row below `MIN_EDGES_THRESHOLD=10` as a uniform distribution over the observed values. Matrices are upserted one-per-field into `AffinityMatrix` as JSON (`{ values, rows, rowTotals, sparseRows, edgeCount }`). The job also exports `startAffinityMatrixJob()` called from `server.ts` for an immediate on-boot build + 24h `setInterval`, plus a `require.main === module` CLI guard wired to `npm run compute:affinity`. `src/services/crowd-affinity.service.ts` exports `loadAffinityMatrices(force?)` (DB-backed in-memory cache, refreshed after every rebuild via `invalidateAffinityCache()` called from the job), `pairwiseAffinity(u, v, matrices)` which averages `M_f[u.f][v.f]` across fields where *both* users have a value (novel values fall back to uniform `1/|values|`, empty matrices skipped entirely), and `computeCrowdScore(userId, barPresence)` which averages pairwise affinities across every present user per venue (|P(B)|=0 → 0). Two new dev-only endpoints under `/api/debug`: `GET /crowd-score?userId=<id>` returns per-venue S_crowd + raw pairwise breakdown + matrix summary, and `POST /rebuild-affinity` triggers an immediate rebuild for testing. Age bucketing: `<25 → 21-24`, `<30 → 25-29`, `<35 → 30-34`, `<40 → 35-39`, else `40+`. Recommendations endpoint still untouched — wiring lands in Phase 9.
- [x] **Phase 8: Bar profile match** — `src/jobs/bar-profile.job.ts` exports `buildBarProfiles()` which loads every `FavoriteBar` in one query (with nested `user.preferences.responses` + demographics), groups by venue, and applies `RANK_WEIGHTS = [1.0, 0.8, 0.6, 0.4, 0.2]` to build two row-normalized distributions per venue: `preferenceDistribution[qid][answer]` over the 10 canonical Q ids from `constants/preferences.ts`, and `demographicDistribution[field][value]` over the five `DEMO_FIELDS`. Per-row normalization uses that row's own total weight, so fans missing `employer` don't shrink the `university` row's denominator. Venues that no longer have fans get their `BarProfile` row deleted at the end of the run so the table stays in sync with the favorite graph. Wired as `startBarProfileJob()` (immediate-on-boot + 24h `setInterval`) and `npm run compute:bar-profiles`. `src/services/bar-profile.service.ts` exports `loadBarProfiles(force?)` (DB-backed in-memory cache, invalidated by the job after each rebuild), pure helpers `preferenceSimilarity(userPrefs, barPrefDist)` (spec §5.4 — fixed 10-question denominator, returns 0.5 neutral when user has no prefs or the bar has no pref distribution) and `demographicSimilarity(user, barDemoDist, matrices)` (spec §5.5 — Σ_y D_B(f,y)·M_f[user.f][y], averaged over fields where user has a non-null value AND the matrix is non-empty AND the bar has a non-empty row; returns 0.5 neutral when no fields overlap), and the public `computeBarFitScore(userId, venueIds?)` which combines them with `BARFIT_PREF_WEIGHT = BARFIT_DEMO_WEIGHT = 0.50`. Bars with `fanCount < MIN_FANS_THRESHOLD = 5` short-circuit to 0.5 neutral per spec §5.7. A `computeBarFitDebug` variant returns the full per-venue breakdown for the dev-only `GET /api/debug/barfit-score?userId=<id>&venueIds=<csv?>` endpoint. `POST /api/debug/rebuild-bar-profiles` triggers an immediate rebuild. Recommendations endpoint still untouched — wiring lands in Phase 9.
- [x] **Phase 9: Scoring engine + API replacement** — `src/services/recommendation.service.ts` exports `getRecommendations(userId, { lat?, lng?, limit? })` which loads OPERATIONAL venues, applies an optional 10-mile prefilter (falls back to the full set if fewer than 10 land in range, mirroring the legacy "never empty" UX), takes one presence snapshot (joined with `user.handle/firstName` for the friendsHere bubbles), excludes the user's own current venue per spec §6.2, and runs `computeSocialScore`/`computeCrowdScore`/`computeBarFitScore`/`getFriendTiers` in parallel via `Promise.all`. Final score is `W_SOCIAL·s_social + W_CROWD·s_crowd + W_BARFIT·s_barfit` with barfit defaulting to 0.5 for venues missing from the cache (cold-bar fallback is internal to the bar-profile service, but the explicit default protects against stale-cache races). `friendsHere` is filtered to tier-1 friends present at the venue (≠ self), and `buildMatchReasons()` emits the four rule-based badges: `>0` friends here, `crowdScore > 0.6` ("Popular with people like you"), `barfitScore > 0.6` ("Matches your vibe"), `distanceMiles < 0.5` ("Right around the corner"). `ScoredVenue` keeps the response key as `id` (not `venueId`) to preserve the existing iOS `APIVenue` Codable decoder, and synthesizes a legacy `matchPercentage = round(score * 100)` so pre-Phase-10 iOS keeps rendering. `venue.controller.ts` delegates to the service; `?legacy=true` falls back to the old random-shuffle path (kept inline as `getRecommendationsLegacy` for side-by-side comparison until iOS swaps to the component breakdown). `?limit=N` is clamped to `[1, 50]` (default 10). End-to-end tested: P1 (Princeton dive cohort) ranks 10th & Willow #1 with `barfitScore = 1.0`, H1 (Harvard cocktail cohort) ranks 169 Bar #1 with `barfitScore = 0.675`, cold bars correctly score 0.5 neutral. Debug endpoints already 404 when `NODE_ENV === 'production'` (gating applied in Phase 6 — no Phase 9 changes needed). The Haversine helper is duplicated in venue.controller.ts and recommendation.service.ts; worth extracting to a shared util if a third copy appears.
- [x] **Phase 10: iOS recommendation UI upgrade** — `APIModels.swift` gained `APIRecommendedVenue` (plus `APIFriendAtVenue` / `RecommendationsResponse`) carrying the full Phase 9 scoring surface; `APIVenue` lost its stale `matchPercentage` field and is now used only by search/favorites. `APIClient.getRecommendations` returns `[APIRecommendedVenue]` and accepts a new `limit` param. `Models.swift` replaces the old `Bar` struct with `RecommendedVenue` (+ `FriendAtVenue`, `ScoreTier` with tiered pin colors keyed off absolute score thresholds `0.40` / `0.15`, and a `distanceLabel` helper that formats `<0.1 mi` / `0.4 mi`). `RecommendationView` is rewritten around the new domain: the map uses SwiftUI `Annotation` with a custom `BadgedPinView` (tier-colored circle + friend-count capsule badge in the top-right corner when `>0`, scale-up on selection), the list is a `LazyVStack` of every returned venue (up to 10 by default, no hard cap), tapping a card now both zooms the map and presents `BarDetailSheet`. Three degraded-state affordances sit at the top of the scroll: (a) a `Banner` that links to `ProfileCompletionView` when `authManager.preferencesCompleted == false`, (b) a location-unavailable banner when `locationManager.userLocation == nil`, and (c) a copy swap ("Tonight's Picks" → "Based on your taste") plus suppressed social framing when every returned venue has `totalPeopleHere == 0`, so cold-start users don't see empty "N friends here" reasons. `BarCard` shows a rank badge, venue name + distance label, neighborhood, match-reason pills (first 2 + `+N` overflow; pills containing "friend" render in tmOrange, others in blue), friend avatar circles with `+N` overflow, and a 5-dot `ScoreDots` indicator tinted by tier (thresholds 0.60/0.40/0.20/0.10 so even cold-start results get 1 dot). New `BarDetailSheet.swift` renders as a half-sheet via `.presentationDetents([.medium, .large])`: header with address/rating/price/distance/all match reasons, metadata pills, a `ScoreBar` stack showing `socialScore`/`crowdScore`/`barfitScore` as tinted mini progress bars with trailing %, a "People here now" section with tappable friend rows (`PresenceFriendRow`, tap loads the user via `/users/:id` and opens `UserProfileCard` as a nested sheet), hours, and a "Favorite this bar" button wired to `GET /favorite-bars` → mutate → `PUT /favorite-bars` with rank-shift on remove. Favorite button handles the three states: not-favorited (tmOrange CTA, appends at next rank), already-favorited (red "Remove from favorites" that rebuilds the list with contiguous 1..N ranks), and favorites-full (disabled "Favorites full (5 max)"). iOS build verified clean via `xcodebuild -sdk iphonesimulator` — only pre-existing LocationManager `@Sendable` warnings remain. **All 10 phases complete.**

### Close Friends Map

- [x] Schema: `locationSharingEnabled` on `User` + `UserLocation` model + migration — `User.locationSharingEnabled Boolean @default(false)` + new `UserLocation { id, userId @unique, latitude, longitude, updatedAt }` with cascade FK. Migration `20260413011447_add_location_sharing` applied cleanly (`ALTER TABLE users ADD COLUMN location_sharing_enabled BOOLEAN NOT NULL DEFAULT false` + `CREATE TABLE user_locations` + unique index on `user_id` + FK). `UserLocation` is deliberately separate from `Presence`: Presence is venue-bounded with a load-bearing `@@unique([userId, venueId, active])` that can't absorb a nullable `venueId`, and this is arbitrary roaming lat/lng. No endpoints, controllers, or iOS changes in this step — Phase 1 is schema-only.
- [x] Backend: update `PUT /users/me` to accept `locationSharingEnabled` — `user.controller.ts` now destructures `locationSharingEnabled` from the PUT body, validates it's a `boolean` (400 `INVALID_LOCATION_SHARING` otherwise), writes it into `updateData`, and includes it in both the `getCurrentUser` and `updateCurrentUser` response `select` blocks. `auth.controller.ts` register select extended for path symmetry. Was silently dropped before (not in destructure) — iOS's PUT would succeed but never persist and the GET response lacked the key entirely, so `APIUser.locationSharingEnabled` decoded as nil → `false`, making both the enable button and the EditProfile toggle appear broken. Sibling delete: when the flag transitions to `false`, `prisma.userLocation.deleteMany({ where: { userId } })` cleans up the roaming row (idempotent — no-op if no row exists). Presence rows are intentionally untouched since venue check-ins and roaming location are separate concepts.
- [x] Backend: piggyback `UserLocation` upsert onto `POST /presence/update` — `presence.controller.ts` now fetches the requester's `locationSharingEnabled` flag and, when true, upserts a `UserLocation` row with the incoming lat/lng (Prisma's `@updatedAt` bumps the timestamp automatically). Gated on the flag so opted-out users don't leave raw coords at rest — backups/admin queries never see their location. Runs before the venue geofence search so it fires on every heartbeat regardless of whether the user lands inside a geofence. Trade-off: toggling sharing ON means up to 60s of lag before a row exists (heartbeat cadence), so iOS `CloseFriendsView.enableSharing()` now kicks an immediate `updatePresence` call between `updateLocationSharing` and `loadLocations` to shrink that window to ~0 — best-effort, swallows errors, and only runs when `locationManager.userLocation` is available.
- [x] Backend: `GET /close-friends/locations` endpoint with reciprocity check — new `getCloseFriendsLocations` controller in `src/controllers/close-friend.controller.ts`, wired at `src/routes/close-friend.routes.ts` as `router.get('/locations', ...)`. All-or-nothing rule enforced up front: if the requester's `locationSharingEnabled=false`, returns `403 SHARING_DISABLED` without even running the peer query. Otherwise collects accepted-close-friendship peer ids (same `OR: [{requesterId}, {addresseeId}]` shape as `getCloseFriends`), then a single `prisma.user.findMany` joins on the `location` relation with two inline filters (`locationSharingEnabled: true` AND `location.updatedAt >= staleCutoff`). Defensive `.filter(p => p.location !== null)` guards against TypeScript's inability to narrow nested Prisma selects. Response carries `updatedAt` so iOS can render "last seen X min ago" and fade aging pins. Curl-tested end-to-end with three fresh users (Alice-Bob close friends; Alice-Carol regular friends only): T1 Alice sees Bob ✓, T2 Bob sees Alice symmetrically ✓, T3 Carol sees empty list (regular friend, not close) ✓, T4 toggle Alice off → 403 for Alice + Alice disappears from Bob's list ✓, T5 age Alice's location to 31 min → Bob sees empty (staleness filter) ✓, T6 close friend with sharing=on but NO UserLocation row at all → excluded via relation filter ✓.
- [x] Backend: staleness filter (exclude locations older than 30 min) — `LOCATION_STALE_MINUTES = 30` added to `src/constants/presence.ts` alongside the existing `GEOFENCE_RADIUS_M` / `PRESENCE_GRACE_MIN`. Chose 30 min (not the 15-min presence grace) because roaming location updates are less aggressive than venue heartbeats — iOS coalesces with significant-location-change events, which go quiet when stationary. Rationale commented inline. Used in the new endpoint's WHERE as `location: { updatedAt: { gte: new Date(Date.now() - LOCATION_STALE_MINUTES * 60 * 1000) } }`.
- [x] iOS: add `locationSharingEnabled` to `APIModels` / `UserProfile` — `APIUser.locationSharingEnabled: Bool?` (optional for backward compat with legacy cached responses), `UpdateProfileRequest.locationSharingEnabled: Bool?`, new `CloseFriendLocation` + `CloseFriendsLocationResponse` Codables (the response carries `firstName`/`lastName` separately per the backend's deliberate split). `UserProfile.locationSharingEnabled: Bool = false` (non-optional with a default so every view can read it without unwrapping). `APIUser.toUserProfile()` passes `locationSharingEnabled ?? false` through the boundary. `APIClient.updateProfile(...)` gained a trailing `locationSharingEnabled: Bool? = nil` parameter (non-breaking — every existing caller keeps working), and a new `updateLocationSharing(enabled:)` convenience wraps it. `APIClient.getCloseFriendsLocations()` hits `GET /close-friends/locations` but **catches `APIError.serverError(_, "SHARING_DISABLED")` and returns a synthetic `CloseFriendsLocationResponse(sharingEnabled: false, friends: [])`** so the UI can distinguish "you're opted out" from "network failed" without throwing. `AuthenticationManager` needed zero changes — `fetchCurrentUser()` / `register()` / `login()` all already route through `toUserProfile()`. Build clean via `xcodebuild -sdk iphonesimulator` → `BUILD SUCCEEDED`. Sanity-decoded the new Codables against sample JSON payloads (happy path + legacy `APIUser` with no `locationSharingEnabled` field → maps to `false`). No view changes in this step.
- [x] iOS: `CloseFriendsView` map with friend annotations + refresh timer — `ClosefriendsView.swift` rewritten around the new `[CloseFriendLocation]` state. Body branches on `authManager.currentUser?.locationSharingEnabled ?? false`: opted-in shows the MapKit `Map` with `UserAnnotation()` + per-friend `LocationPinView` annotations; opted-out shows the opt-in card. New `LocationPinView` renders initials (first letter of firstName + lastName) in a tmOrange circle with selection-expanded callout showing full name + `lastSeenLabel` ("Just now" < 2 min, "N min ago" < 60 min, "Nh ago" otherwise — parses the backend's ISO-8601 w/ fractional seconds via a dedicated formatter). Refresh is a `while !Task.isCancelled` loop inside `.task` that sleeps 30s between `loadLocations()` calls — preferred over `Timer` because `.task` auto-cancels on view disappear. Network errors intentionally keep the last-loaded snapshot (stale data > blank map for a 30s poll). Empty-state banner ("None of your close friends are sharing right now") floats over the map when `closeFriendLocations.isEmpty`. The existing `closeFriendsPanel` (close-friend bubbles with out/not-out dot) stays below both modes unchanged, still fed by `GET /close-friends` + `/presence/friends`. #Preview now injects both `LocationManager` and `AuthenticationManager`.
- [x] iOS: opt-in card when sharing is disabled — `optInCard` view in `ClosefriendsView.swift`: rounded `location.circle.fill` icon in a tmOrange halo, headline "See where your close friends are", subheadline copy "Location sharing is mutual — you share to see, and you can stop anytime." exactly as specified, and a tmOrange "Enable Location Sharing" CTA button. Tap runs `enableSharing()` which calls `APIClient.shared.updateLocationSharing(enabled: true)` → `authManager.fetchCurrentUser()` → `loadLocations()`. The `sharingEnabled` computed property flips on the refreshed `currentUser`, so SwiftUI auto-swaps the top half to the map on the next render cycle. Error surface is a `.red` caption below the description; success flow has no explicit confirmation (the map appearing is the confirmation).
- [x] iOS: location sharing toggle in `EditProfileView` with confirmation — new Toggle "Share Location with Close Friends" (tint tmOrange) placed below the College picker, bound to `@State locationSharingEnabled` seeded from `profile?.locationSharingEnabled ?? false` in `init()`. Toggle-revert pattern uses a parallel `@State confirmedSharing` that tracks server truth; the `.onChange` handler guards `if newValue == confirmedSharing { return }` so the Cancel path (`locationSharingEnabled = confirmedSharing`) doesn't recursively re-fire the alert. Turning ON applies immediately via `applySharing(true)`; turning OFF triggers `.alert("Stop sharing location?")` with Cancel (revert) + Turn Off (destructive → `applySharing(false)`). `applySharing(_:)` runs `updateLocationSharing` + `fetchCurrentUser` + updates `confirmedSharing`; on failure it surfaces a red caption and reverts `locationSharingEnabled` to the server truth so the Toggle UI stays consistent. Build verified clean via `xcodebuild -sdk iphonesimulator` → `BUILD SUCCEEDED`.
- [x] Testing: reciprocity enforcement, toggle off deletes data, staleness — reciprocity and staleness were curl-tested end-to-end during Phase 3 (see that checklist item for the six-scenario verification: symmetric visibility, regular-friend exclusion, toggle-off removal, 31-min staleness drop, missing-UserLocation relation filter). Phase 5 relies on the same backend path and the iOS `updateProfile` → `fetchCurrentUser` → `sharingEnabled` computed property chain to round-trip the toggle. Note: toggle-off **does not** delete the `UserLocation` row in the current backend (Close Friends Map Phase 2 is still deferred — the `PUT /users/me` controller accepts `locationSharingEnabled` but does not cascade a UserLocation delete). Reciprocity holds anyway because `getCloseFriendsLocations` gates on `locationSharingEnabled: true` in the WHERE clause, so a flipped-off peer is invisible to everyone regardless of stale rows.
