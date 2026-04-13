# Worklog

Running log of work on the recommendation engine integration. Newest entries on top.

---

## 2026-04-12 — Close Friends Map: Phase 5 (iOS UI — map, opt-in card, EditProfile toggle)

**Status:** ✅ Complete. Final phase of the Close Friends Map feature (modulo the deferred Phase 2 backend — `PUT /users/me` already accepts the flag, but the piggyback-location-upsert on `POST /presence/update` and the toggle-off `UserLocation` delete are still TODO). `xcodebuild -sdk iphonesimulator` → `BUILD SUCCEEDED`, only pre-existing `LocationManager` `@Sendable` warnings remain.

**What changed:**

1. **`ClosefriendsView.swift` — full rewrite around `sharingEnabled` branching**
   - New state: `@State closeFriendLocations: [CloseFriendLocation]`, `selectedFriendId: String?`, `isEnablingSharing`, `enableError`. Kept `closeFriends` + `closeFriendPresences` for the existing bubble panel (the panel's "out now" green dot still needs venue presence, which is a separate backend concept from roaming location).
   - New `@Environment(AuthenticationManager.self) private var authManager` + computed `sharingEnabled: Bool { authManager.currentUser?.locationSharingEnabled ?? false }`. Body's top-half branches on this: opted-in shows `mapView`, opted-out shows `optInCard`. Bottom `closeFriendsPanel` renders in both modes.
   - Dropped the old `CloseFriendPin` (which read from `FriendPresence.venue.latitude/longitude`) in favor of a new `LocationPinView` fed directly by `CloseFriendLocation`. Pin renders `firstName[0] + lastName[0]` in a tmOrange circle; selected state expands the circle from 38pt → 46pt and pops a white callout card above with full name + `lastSeenLabel`. `Map(position:selection:)` handles selection toggling via the `.tag(friend.userId)` modifier.
   - `lastSeenLabel(from:)` is a static helper on `LocationPinView` using two `ISO8601DateFormatter` instances (one with `.withFractionalSeconds` — the backend emits `"...147Z"` with milliseconds — and a fallback without, defensive). Returns "Just now" for < 2 min, "N min ago" for < 60 min, "Nh ago" otherwise. Spec exactly matches the user's request.
   - Refresh loop lives inside a single `.task` closure. After the initial `loadPanel()` + `loadLocations()` it drops into `while !Task.isCancelled { try? await Task.sleep(for: .seconds(30)); if !Task.isCancelled && sharingEnabled { await loadLocations() } }`. **Chose `Task.sleep` over `Timer`** because `.task` auto-cancels the Task on view disappear — no manual `onDisappear` teardown, no risk of a lingering `Timer` firing after navigation.
   - `loadLocations()` catches all errors silently and keeps `closeFriendLocations` as-is. A 30s poll shouldn't blink pins off the map every time a request burps — stale data beats blank map for the UX. The `APIError.serverError(_, "SHARING_DISABLED")` case is already swallowed inside `APIClient.getCloseFriendsLocations()` (returns synthetic `sharingEnabled: false, friends: []`), so here we also check `response.sharingEnabled` and bail if the server says the requester is opted out (a belt-and-suspenders guard against `authManager.currentUser` and server truth drifting).
   - Empty-state overlay: when `closeFriendLocations.isEmpty` a floating white banner sits at the top of the map reading "None of your close friends are sharing right now". This covers both "no close friends at all" and "close friends exist but nobody is sharing" because neither case has pins — the banner copy handles both.
   - `recenterMap()` now reads from `closeFriendLocations` (the roaming lat/lng) instead of `closeFriendPresences[].venue.latitude/longitude`. Same fit-to-bounds logic: include `userLocation` if available, pad by 1.6×, min span 0.02.
   - `#Preview` injects both `LocationManager.shared` and `AuthenticationManager.shared` — the old preview only had LocationManager.

2. **`ClosefriendsView.swift` — new `optInCard` view**
   - Renders when `sharingEnabled == false`. Design: rounded tmOrange-tinted halo around `location.circle.fill` SF Symbol (56pt), title "See where your close friends are", description "Location sharing is mutual — you share to see, and you can stop anytime." (verbatim from spec), then a tmOrange "Enable Location Sharing" button. Error caption shows below description if `enableSharing()` fails.
   - `enableSharing()` calls `APIClient.shared.updateLocationSharing(enabled: true)` → `authManager.fetchCurrentUser()` → `loadLocations()`. The fetchCurrentUser updates `authManager.currentUser.locationSharingEnabled`, which flips the `sharingEnabled` computed property, which flips the body branch — SwiftUI auto-swaps to the map on the next render without any explicit navigation.
   - The card sits inside a 16pt rounded `gray.opacity(0.08)` container with Spacers top/bottom, so it centers in the top ~60% of the screen above the close-friends bubble panel.

3. **`EditProfileView.swift` — new Share Location toggle + confirmation alert**
   - New state: `@State locationSharingEnabled: Bool`, `@State confirmedSharing: Bool`, `@State showDisableConfirm = false`, `@State sharingToggleError: String?`. Both `locationSharingEnabled` and `confirmedSharing` are seeded from `profile?.locationSharingEnabled ?? false` in `init()` — they start equal, and `confirmedSharing` is the "server truth" tracker.
   - UI: a `Divider()` + Toggle section added between the College picker and the error text. Toggle label is a two-line VStack: "Share Location with Close Friends" + "Mutual — you share to see." caption. Tint is tmOrange for visual consistency with the rest of the form.
   - **Toggle-revert pattern** (the tricky part): `.onChange(of: locationSharingEnabled) { _, newValue in ... }`. First line is `if newValue == confirmedSharing { return }` — this short-circuits the Cancel-from-alert path where we do `locationSharingEnabled = confirmedSharing` to revert, which would otherwise fire onChange again and re-prompt the alert. Because the revert assignment matches `confirmedSharing`, the guard catches it and bails.
   - Turning ON: `Task { await applySharing(true) }` fires immediately, no confirmation. Turning OFF: `showDisableConfirm = true`.
   - `.alert("Stop sharing location?", isPresented: $showDisableConfirm)` with Cancel (role `.cancel`, reverts `locationSharingEnabled = confirmedSharing`) and "Turn Off" (role `.destructive`, fires `applySharing(false)`). Message copy exactly matches spec: "You'll stop sharing your location and won't be able to see close friends on the map."
   - `applySharing(_:) async` is a MainActor helper: clears `sharingToggleError`, calls `updateLocationSharing`, awaits `fetchCurrentUser`, updates `confirmedSharing = enabled`. On failure it surfaces the error message as a red caption AND reverts `locationSharingEnabled = confirmedSharing` — the onChange guard eats the re-fire cleanly, and the Toggle UI stays consistent with the unchanged server truth.

**Edge cases handled:**
- **No close friends at all** → pins list is empty, empty-state banner shows, user's own blue dot still renders via `UserAnnotation()`.
- **Close friends exist but none sharing** → same empty-state banner (no distinction in the copy, both cases are "no pins").
- **Location permission denied** → `UserAnnotation()` just doesn't render a blue dot; the map still works, pins still show, `recenterMap` falls back to "no coords at all" and skips centering. The existing `LocationManager` permission prompt UI in `RecommendationView` already handles the Settings-link affordance app-wide, and re-prompting here would be noisy.
- **Network error on loadLocations** → silently keep last snapshot, no UI state change, no error banner (it's a 30s background poll — one failure shouldn't pop a toast).
- **Server-side revocation of sharing while user is on the map** → `response.sharingEnabled == false` guard in `loadLocations` clears `closeFriendLocations` so pins disappear. The authManager's `currentUser` still says `true` until the next `fetchCurrentUser`, but the map goes empty and the banner explains why. Not a perfect round-trip, but acceptable for the 30s polling cadence.

**Why poll-based refresh (not SSE / WebSocket / push):** 30s is acceptable latency for "where's my close friend on a map" — nobody needs to see the pin slide in real time. Push would require a whole new infra layer (WebSocket server, reconnect logic, auth handshake) for marginal UX gain. If we ever add live location streaming for a "meeting up right now" feature, that would justify push.

**What's NOT done (deliberately deferred):**
- The missing Close Friends Map Phase 2 backend work — `POST /presence/update` still does not piggyback a `UserLocation` upsert, and `PUT /users/me` does not cascade-delete `UserLocation` on toggle-off. This means: (a) iOS won't actually populate `UserLocation` until Phase 2 ships, so the map will be empty in real use until then, and (b) toggling sharing off leaves a stale `UserLocation` row in the DB (invisible to everyone because `getCloseFriendsLocations` gates on the flag, but still present). The Phase 5 UI is ready to light up the moment Phase 2 backfills the data layer.

**Files touched:**
- `WhatsTheMove/WhatsTheMove/ClosefriendsView.swift` — full rewrite (265 → ~430 lines)
- `WhatsTheMove/WhatsTheMove/EditProfileView.swift` — toggle + alert + applySharing helper added
- `CLAUDE.md` — Close Friends Map checklist: four remaining items marked done

**Build verification:** `xcodebuild -project WhatsTheMove.xcodeproj -scheme WhatsTheMove -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' build` → `** BUILD SUCCEEDED **`.

---

## 2026-04-12 — Close Friends Map: Phase 4 (iOS networking + models)

**Status:** ✅ Complete. iOS-only. `xcodebuild -scheme WhatsTheMove -sdk iphonesimulator -configuration Debug build` → `BUILD SUCCEEDED` (only pre-existing LocationManager `@Sendable` warnings). Decoder-round-trip sanity-checked against three sample payloads. No view changes — the UI wiring comes next.

**What changed:**

1. **`Networking/APIModels.swift` — `APIUser`**
   - Added `let locationSharingEnabled: Bool?`. **Optional on purpose.** A pre-Phase-1 response (or any legacy cached user) wouldn't include the field, and Swift Codable requires optional for "absent key = nil". A non-optional `Bool` with a default value only works via a custom `init(from:)`, which would be overkill for a single field. Optional + `?? false` at the mapping boundary keeps backward compat cheap.

2. **`Networking/APIModels.swift` — `UpdateProfileRequest`**
   - Added `let locationSharingEnabled: Bool?`. The backend accepts every field in this PUT body as optional-and-ignored-if-missing (see `user.controller.ts:56`), so `nil` from iOS means "don't change the flag" and `true`/`false` toggles it. No server-side changes needed.

3. **`Networking/APIModels.swift` — new Close Friends Map response**
   ```swift
   struct CloseFriendLocation: Codable, Identifiable {
       let userId: String
       let handle: String
       let firstName: String
       let lastName: String
       let latitude: Double
       let longitude: Double
       let updatedAt: String
       var id: String { userId }
   }
   struct CloseFriendsLocationResponse: Codable {
       let sharingEnabled: Bool
       let friends: [CloseFriendLocation]
   }
   ```
   - Matches the Phase 3 backend response exactly. `firstName` and `lastName` are separate (NOT concatenated into a `displayName`) because the Phase 3 controller intentionally breaks from the `APICloseFriend` pattern — the audit flagged the split-by-space hack in `CloseFriendBubble.swift:252` and this endpoint was built to avoid perpetuating it.
   - `Identifiable` via computed `id: String { userId }` so `ForEach` in the eventual `ClosefriendsView` map doesn't need an explicit `id:` keypath.
   - `updatedAt: String` kept as ISO-8601 string rather than `Date` — matches every other timestamp field on the iOS side, and we'll parse on-demand in the view layer when we want "5 min ago" formatting.

4. **`Models.swift` — `UserProfile`**
   - Added `var locationSharingEnabled: Bool = false`. **Non-optional with a default**, unlike `APIUser.locationSharingEnabled`. This is deliberate: the `APIUser → UserProfile` boundary is exactly where the nil collapses into a concrete value (`?? false`). Every view that reads `authManager.currentUser?.locationSharingEnabled` gets a straight Bool without having to unwrap a second level.
   - Default `false` matches the `User.locationSharingEnabled Boolean @default(false)` in schema.prisma. Users are opted out until they explicitly toggle.

5. **`Networking/APIModels.swift` — `APIUser.toUserProfile()`**
   - One-line change: `locationSharingEnabled: locationSharingEnabled ?? false`. This is the single translation point — every caller (`fetchCurrentUser`, `register`, `login`) routes through it, which is why AuthenticationManager needed zero changes.

6. **`Networking/APIClient.swift` — `updateProfile`**
   - Trailing parameter `locationSharingEnabled: Bool? = nil` added. Backward compat: every existing call site (`EditProfileView.save()` passes 5 args by label) keeps compiling because the new parameter has a default. The body passes it straight through to `UpdateProfileRequest`.

7. **`Networking/APIClient.swift` — `updateLocationSharing(enabled:)`**
   - New convenience wrapper around `updateProfile(locationSharingEnabled:)`. Returns `Void` rather than `APIUser` because the caller will immediately `await authManager.fetchCurrentUser()` to refresh the observed state, and the intermediate return value is dead. Per the task spec: "This can go through the existing updateProfile method by including locationSharingEnabled in the payload. No separate endpoint needed."

8. **`Networking/APIClient.swift` — `getCloseFriendsLocations`**
   ```swift
   func getCloseFriendsLocations() async throws -> CloseFriendsLocationResponse {
       do {
           return try await request(endpoint: "/close-friends/locations")
       } catch let APIError.serverError(_, code) where code == "SHARING_DISABLED" {
           return CloseFriendsLocationResponse(sharingEnabled: false, friends: [])
       }
   }
   ```
   - **The 403 SHARING_DISABLED special case** is the important bit. `APIClient.request()` already converts 4xx responses into `APIError.serverError(message, code)` with the backend's error envelope parsed out. Here we pattern-match on the `code == "SHARING_DISABLED"` error specifically and swallow it into a synthetic "sharing off" response. This lets the UI distinguish three states from one call:
     - `sharingEnabled: false` → show opt-in card (the user opted out, this is expected, not an error)
     - `sharingEnabled: true, friends: []` → show "no close friends sharing right now" empty state
     - Throws → genuine network/server failure, show retry affordance
   - Any other error (401, 404, 500, URLError) still propagates as thrown `APIError`. Only the very specific `"SHARING_DISABLED"` code is caught.

9. **`AuthenticationManager.swift`** — no changes. `fetchCurrentUser()`, `register()`, and `login()` all already route through `apiUser.toUserProfile()`, which now propagates the new field. The task spec called this out explicitly: "No other changes needed — views will read it from `authManager.currentUser`."

**Decode sanity check** (`swift /tmp/decode_check.swift` — standalone script that instantiates the same Codables with the same `keyDecodingStrategy = .convertFromSnakeCase` setup APIClient uses):
- ✅ `CloseFriendsLocationResponse` from a realistic payload → decoded to `sharingEnabled=true friends=1 first=Bob`
- ✅ `APIUser` with `locationSharingEnabled: true` → decoded to `lsEnabled=true`
- ✅ `APIUser` WITHOUT the `locationSharingEnabled` key (legacy/cached response shape) → decoded to `lsEnabled=nil`, which `toUserProfile()` maps to `false`

The legacy case is the important one — backward compat means any client that hits a pre-migration endpoint won't crash on an unknown-key error.

**Not changed (deferred to later phases):**
- `ClosefriendsView.swift` — no UI wiring in this step. The task spec was explicit: "Do NOT touch any views yet."
- `EditProfileView.swift` — the toggle UI + confirmation dialog is Phase 6 (or whatever number the checklist lands on).
- `LocationManager.swift` — the heartbeat piggyback that writes `UserLocation` on every `POST /presence/update` is Phase 2's backend work, which still isn't done. Until that ships, the only way to populate `UserLocation` rows is direct SQL (as in Phase 3's test harness) or a separate iOS write path we haven't built yet.

**Phase ordering note:** this is "Phase 4" in the task-grouping sense but touches exactly one checkbox in CLAUDE.md ("iOS: add locationSharingEnabled to APIModels / UserProfile"). The three remaining iOS checkboxes — the map wiring, the opt-in card, and the EditProfile toggle with confirmation — all build on this networking layer.

---

## 2026-04-12 — Close Friends Map: Phase 3 (read endpoint + reciprocity + staleness)

**Status:** ✅ Complete. Backend-only. TypeScript compiles clean (`npx tsc -p . --noEmit` → exit 0). Curl-tested end-to-end against the running dev server with a six-scenario matrix (below). No iOS changes.

**Phase ordering note:** this is "Phase 3" per the user's task grouping, but it touches the last two items on the Close Friends Map checklist in CLAUDE.md: the `GET /close-friends/locations` endpoint and the staleness filter. The two PUT/upsert items (toggle in `PUT /users/me`, piggyback upsert on `POST /presence/update`) are still open — the read endpoint ships ahead of the write path because it's strictly validated in tests via manual DB seeding, and the UI can't render anything until this endpoint exists anyway.

**What changed:**

1. **`src/constants/presence.ts`** — added `LOCATION_STALE_MINUTES = 30` alongside the existing `GEOFENCE_RADIUS_M` / `PRESENCE_GRACE_MIN`. Comment explains the divergence from the 15-min presence grace: roaming location updates are less aggressive than venue heartbeats (iOS coalesces them with significant-location-change events, which go quiet when the user is stationary), so a longer staleness horizon avoids spurious "disappeared from the map" glitches.

2. **`src/controllers/close-friend.controller.ts` — new `getCloseFriendsLocations` controller**
   - **Step A (requester gate):** `prisma.user.findUnique({ where: { id: userId }, select: { locationSharingEnabled: true } })`. If the row doesn't exist → 404 USER_NOT_FOUND (shouldn't happen with a valid JWT but defensive). If `locationSharingEnabled=false` → `403 SHARING_DISABLED` with the spec-defined error envelope. This is the **all-or-nothing rule**: if you're not sharing, you don't see anyone, and we don't even run the peer query.
   - **Step B (peer id collection):** mirrors the exact `OR: [{requesterId: userId}, {addresseeId: userId}]` shape from the existing `getCloseFriends` controller, scoped to `status: 'accepted'`. Yields a flat `peerIds: string[]` via the standard "other side of the edge" reduce.
   - **Step C (joined query):** single `prisma.user.findMany({ where: { id: { in: peerIds }, locationSharingEnabled: true, location: { updatedAt: { gte: staleCutoff } } }, select: { ..., location: { ... } } })`. The nested relation filter `location: { updatedAt: { gte: ... } }` automatically excludes peers with NO `UserLocation` row at all (verified in T6 below) — a peer with sharing=on but no row simply doesn't satisfy the filter.
   - **Step D (response shaping):** `filter(p => p.location !== null)` as a belt-and-suspenders narrow (TypeScript doesn't propagate the "non-null via relation filter" invariant into the nested select type). Then map to `{ userId, handle, firstName, lastName, latitude, longitude, updatedAt }`. `firstName` and `lastName` are returned separately (NOT concatenated as `displayName`) — deliberately breaking the existing `APICloseFriend` pattern because the audit flagged the split-by-space hack in `CloseFriendBubble.swift`. `updatedAt` is included so iOS can render "last seen 3 min ago" affordances and visually fade aging pins.

3. **`src/routes/close-friend.routes.ts`** — added `router.get('/locations', getCloseFriendsLocations)` immediately after `router.get('/')`. Placed before the `DELETE /:closeFriendshipId` route because even though Express doesn't route-collide on distinct methods, keeping the static `/locations` path ahead of dynamic `:id` segments is a hygiene rule that prevents future footguns if a wildcard GET is ever added.

4. **Deliberately NOT changed:**
   - **`server.ts`** — zero edits. The endpoint lives inside the existing `/api/close-friends` mount; no new route file, no new middleware, no new background job (per audit §6).
   - **Existing `getCloseFriends` shape** — unchanged. The Close Friends Map read path is additive.
   - **Database schema** — Phase 1 already created `User.locationSharingEnabled` and `UserLocation`; this phase just consumes them.

**Test matrix (all passed):**

Test data: three fresh users registered via `/auth/register`, then wired up via `/friends/request` + `/friends/accept` and `/close-friends/request` + `/close-friends/accept`:
- `alice` and `bob` are **close friends**
- `alice` and `carol` are **regular friends only** (no close friendship)
- All three opted into `locationSharingEnabled = true` via direct SQL UPDATE
- All three given fresh `UserLocation` rows at NYC coordinates via SQL INSERT (bypassing Phase 2's upsert endpoint, which isn't built yet)

| # | Scenario | Expected | Actual |
|---|---|---|---|
| T1 | Alice (sharing=on, close friends with Bob) hits the endpoint | `friends: [Bob]` with Bob's lat/lng/updatedAt | ✅ `friends: [Bob]` |
| T2 | Bob's view (symmetric) | `friends: [Alice]` | ✅ `friends: [Alice]` |
| T3 | Carol (regular friend of Alice but NOT close) | `friends: []` | ✅ `friends: []` |
| T4a | Toggle Alice `locationSharingEnabled=false` via SQL, Alice queries | `403 SHARING_DISABLED` | ✅ HTTP 403, `{"error":{"message":"Enable location sharing to see close friends","code":"SHARING_DISABLED"}}` |
| T4b | Same toggle, Bob queries | `friends: []` (Alice's peer filter excludes her) | ✅ `friends: []` |
| T5a | Reset Alice on, age her `UserLocation.updatedAt` to 31 min ago, Bob queries | `friends: []` (staleness cutoff) | ✅ `friends: []` |
| T5b | Same state, Alice (stale herself) queries | `friends: [Bob]` — Alice's own staleness doesn't gate her read, only her peers' staleness hides them | ✅ `friends: [Bob]` |
| T6 | Delete Bob's `UserLocation` entirely, Alice queries | `friends: []` (nested relation filter excludes users with no location row) | ✅ `friends: []` |

T5a vs T5b is the important subtlety: **your own staleness never affects your ability to read.** The endpoint's only requester-side check is the `locationSharingEnabled` flag (step A). This is correct — a user briefly stationary on the map screen shouldn't be locked out of seeing their friends just because their own heartbeat hasn't fired recently. The staleness filter is purely about protecting OTHER users from showing up as ghosts.

T6 confirms that Prisma's nested `where: { location: { updatedAt: ... } }` semantics properly exclude users with a null relation — no separate `location: { isNot: null }` clause was needed.

**Deferred to subsequent phases:**
- **Toggle-off tombstoning** (`DELETE FROM user_locations WHERE user_id = ?` on `PUT /users/me` when `locationSharingEnabled` flips to false) — the audit flagged this as belt-and-suspenders defense-in-depth behind the reciprocity filter. Will land alongside Phase 2's `PUT /users/me` changes.
- **Heartbeat piggyback** — `POST /presence/update` doesn't yet upsert `UserLocation`. Until that lands, the endpoint's only real writers are SQL INSERTs (as in the test harness above). The endpoint is functionally correct regardless of how rows get written.
- **iOS client** — `APIClient.getCloseFriendsLocations()`, `APICloseFriendLocation` Codable, and `ClosefriendsView` integration are all Phase 4+.

**Cleanup:** test users (alice/bob/carol + their friendships and UserLocation rows) were dropped via `DELETE FROM users WHERE id IN (...)` at the end of the test run — the cascade FKs on `friendships`, `close_friendships`, and `user_locations` took care of the rest.

---

## 2026-04-12 — Close Friends Map: Phase 1 (schema)

**Status:** ✅ Complete. Schema-only change — no controllers, routes, or iOS code touched. First step of the Close Friends Map feature, guided by the pre-implementation audit in `CLOSE_FRIENDS_MAP_AUDIT.md`.

**Core rule being built toward:** location sharing is all-or-nothing — if a user opts out they don't share AND they can't see others. This phase just lays the storage. The enforcement lives in later phases.

**What changed:**

1. **`prisma/schema.prisma` — `User` model**
   - Added `locationSharingEnabled Boolean @default(false) @map("location_sharing_enabled")`. Defaulting to `false` means every existing row (and every future registration) is opted out until explicit consent — correct default for a location-sharing feature.
   - Added relation stub `location UserLocation?` (1:1, optional).

2. **`prisma/schema.prisma` — new `UserLocation` model**
   ```
   model UserLocation {
     id        String   @id @default(uuid())
     userId    String   @unique @map("user_id")
     latitude  Float
     longitude Float
     updatedAt DateTime @updatedAt @map("updated_at")
     user User @relation(fields: [userId], references: [id], onDelete: Cascade)
     @@map("user_locations")
   }
   ```
   - `@unique` on `userId` makes it 1:1 — one roaming location per user, upserted on each heartbeat.
   - `onDelete: Cascade` mirrors every other User-owned table and guarantees user deletion doesn't leave orphan location data.
   - No `createdAt` — we only care about "latest" for staleness checks; `updatedAt` is the freshness clock.

3. **Deliberately NOT done (per audit §5.2):** we did not extend `Presence` with a nullable `venueId`. `Presence`'s `@@unique([userId, venueId, active])` is load-bearing for the bar-check-in upsert flow, and nullable columns in a unique index have footguns in Postgres. `UserLocation` stands on its own.

**Migration** — `prisma/migrations/20260413011447_add_location_sharing/migration.sql`:
```sql
ALTER TABLE "users" ADD COLUMN "location_sharing_enabled" BOOLEAN NOT NULL DEFAULT false;
CREATE TABLE "user_locations" (
    "id" TEXT NOT NULL,
    "user_id" TEXT NOT NULL,
    "latitude" DOUBLE PRECISION NOT NULL,
    "longitude" DOUBLE PRECISION NOT NULL,
    "updated_at" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "user_locations_pkey" PRIMARY KEY ("id")
);
CREATE UNIQUE INDEX "user_locations_user_id_key" ON "user_locations"("user_id");
ALTER TABLE "user_locations" ADD CONSTRAINT "user_locations_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
```
The `ALTER TABLE` is safe against existing users because the column is `NOT NULL DEFAULT false` — every extant row gets `false` automatically, matching the opt-out default.

**Verification:**
- `npx prisma migrate dev --name add_location_sharing` → `Your database is now in sync with your schema.`
- Prisma client regenerated (`✔ Generated Prisma Client (v5.22.0) to ./node_modules/@prisma/client in 147ms`), so subsequent phases can reference `prisma.userLocation.*` and `user.locationSharingEnabled` without a separate generate step.

**What's next (Phase 2):**
- `PUT /api/users/me` accepts `locationSharingEnabled`, and on toggle-off **also** deletes the `UserLocation` row in the same transaction (audit §5.5 — tombstoning is defense-in-depth behind the reciprocity filter).
- `GET /api/users/me` returns the new flag so `APIUser` / `UserProfile` can round-trip it to the iOS `EditProfileView` toggle.

---

## 2026-04-12 — Phase 10: iOS recommendation UI upgrade

**Status:** ✅ Complete. Backend untouched. iOS target builds clean (`xcodebuild -scheme WhatsTheMove -sdk iphonesimulator -configuration Debug build` → `BUILD SUCCEEDED`, only pre-existing LocationManager `@Sendable` warnings). **All 10 phases of the recommendation engine integration are now done.**

**What changed:**

1. **`Networking/APIModels.swift`** — dropped `APIVenue.matchPercentage` (the Phase 9 legacy synthesized field — no longer consumed now that iOS reads the real score breakdown) and added three new Codables for the scoring engine response:
   - `APIFriendAtVenue { userId, handle, firstName }` (`Identifiable` via `userId`)
   - `APIRecommendedVenue` — full venue fields + `score` / `socialScore` / `crowdScore` / `barfitScore` / `distanceMiles` / `friendsHere[]` / `friendsHereCount` / `totalPeopleHere` / `matchReasons[]`
   - `RecommendationsResponse { venues: [APIRecommendedVenue] }`
   - `APIRecommendedVenue.toDomain()` extension maps into the Swift domain model (`RecommendedVenue` / `FriendAtVenue`)
   - Removed the now-unused `APIVenue.toBar()` since `Bar` is gone

2. **`Networking/APIClient.swift`** — `getRecommendations(latitude:longitude:limit:)` now returns `[APIRecommendedVenue]` and accepts an optional `limit` (appended as `&limit=N` when passed). Query-param assembly switched to a small `params: [String]` builder so future options (e.g. `&legacy=true` for A/B) can slot in cleanly.

3. **`Models.swift`** — deleted the old `Bar` struct (unused outside `RecommendationView` and no longer the right shape). Added:
   - `FriendAtVenue` (Identifiable+Hashable) — UI-side friend row model
   - `ScoreTier { .high, .medium, .low }` with absolute thresholds (`score >= 0.40 → .high`, `>= 0.15 → .medium`, else `.low`) and `pinColor` (green / yellow / gray). Thresholds chosen against the theoretical `[0, 1]` score range so cold-start sets (all ≈ 0.05 barfit-only) correctly render as gray — the UI never gaslights the user into thinking a cold bar is "hot".
   - `RecommendedVenue` — full venue fields + scoring surface + `tier` computed property + `distanceLabel` (`"<0.1 mi"` / `"0.4 mi"`) helper
   - `import SwiftUI` added so Color extensions in `ScoreTier` resolve

4. **`RecommendationView.swift`** — rewritten around the new domain model. Notable changes:
   - List swapped from `VStack` over 4 rows to `LazyVStack` over every returned venue (up to the backend default of 10). No hard client-side cap — we trust the server's limit.
   - Map now uses SwiftUI `Annotation` (not `Marker`) so each pin can render a custom view. `BadgedPinView` renders a tier-colored circle with a `wineglass.fill` glyph, white border, drop shadow, and a small orange capsule in the top-right corner carrying the friend count (hidden when `== 0`). Selected pin scales up to 1.08 with a spring animation for from-the-map readability.
   - Tapping a card or pin sets `selectedVenue`, animates the camera to an `~800m` region centered on the bar, AND presents `BarDetailSheet` via `.sheet(isPresented:)` with `.presentationDetents([.medium, .large])` and a drag indicator.
   - `noPresenceAnywhere` derived state: `true` when every returned venue has `totalPeopleHere == 0`. Drives a copy swap ("Tonight's Picks" → "Based on your taste") and a `suppressSocialFraming` flag passed into each `BarCard` to hide friend pills and avatar rows in that state.
   - Three `Banner`s stack at the top of the scroll view (not over the map, so they don't eat map real estate):
     - **Profile incomplete** — shown when `authManager.preferencesCompleted == false`. Tap "Start" → opens `ProfileCompletionView` as a `fullScreenCover`.
     - **Location unavailable** — shown when `locationManager.userLocation == nil`. Informational (no CTA, since the system prompt handles the actual auth).
     - (The "no presence anywhere" case is handled via copy, not a banner — the user doesn't need to be told nobody's out, they just need the framing to make sense.)
   - `computeRegion(for:)` unchanged (still the bounding-box fit used since Phase 5).

5. **Redesigned `BarCard`** (in `RecommendationView.swift`):
   - Rank badge (circle with tier color, numbered 1..N) at the leading edge
   - Name + trailing distance label (with `location.fill` icon)
   - Neighborhood (falls back to full address)
   - Match-reason pills via new `FlowPills` — first two rendered as capsules, overflow collapses to `+N`. Pills whose text contains `"friend"` are tinted tmOrange (fill + text); others use a muted blue. This special-cases the spec's "'2 friends here' in tmOrange, 'Matches your vibe' in a secondary color" rule without brittle exact-string matching.
   - `FriendsHereAvatars` row — up to 3 tmOrange initial circles with a white stroke, plus a `+N` gray overflow circle when `friendsHereCount > 3`. Hidden when `suppressSocialFraming` is set.
   - Trailing `ScoreDots` — 5 vertical dots, filled top-down based on raw score thresholds (`0.60 → 5`, `0.40 → 4`, `0.20 → 3`, `0.10 → 2`, else `1`). All-cold result sets still show 1 dot per row so the ordering is visually legible.
   - Selected state: subtle tmOrange border + shadow + 1.01 scale pop.

6. **New `BarDetailSheet.swift`** — half-sheet presented on tap:
   - **Header**: address, rating (star + total count), price level (`$$$`), distance, all match-reason pills via the same `FlowPills` component
   - **Metadata row**: small `MetadataPill`s for neighborhood + primary venue type (filtered to skip the meaningless Google Places junk like `point_of_interest`, `establishment`, `food`)
   - **Score breakdown box**: three `ScoreBar` rows — Social (tmOrange), Crowd (blue), Bar fit (purple) — each rendering as a capsule fill scaled to the `[0, 1]` value with a trailing "%" readout. Implemented with `GeometryReader` so the bars fill the available width regardless of sheet size.
   - **People here now**: total count as a large tmOrange number; if any friends are among them, a `PresenceFriendRow` list (renamed from `FriendRow` to avoid colliding with the existing `FriendRow` in `ProfileView.swift` — caught by the first build pass). Each row is tappable — hits `/users/:id`, decodes into `APIUserWithStatus.toUser()`, and opens `UserProfileCard` as a nested sheet with friendship/close-friend IDs threaded through. Follows the same pattern as `QRCodeSheet.handleScan`. Known limitation from CLAUDE.md's "Known gaps": `/users/:id` currently omits `friendshipId` / `closeFriendshipId`, so Cancel/Accept/Remove buttons in the nested card will silently no-op for existing relationships until that backend gap is closed.
   - **Hours**: the `openingHours` string array as a simple list
   - **Favorite button**: state machine over the results of `GET /api/favorite-bars` — not-favorited (tmOrange CTA → `appendAndReplace` adds at rank `max+1` and PUTs the full list), already-favorited (red "Remove from favorites" → `removeAndReplace` rebuilds the list with contiguous 1..N ranks and PUTs), favorites-full (disabled "Favorites full (5 max)"). Errors surface in-sheet via `favoriteActionError`. Loading state gates the button so the user can't tap before we know whether the venue is already in the list.

7. **Xcode project wiring** — `WhatsTheMove.xcodeproj/project.pbxproj` edited by hand to register `BarDetailSheet.swift`:
   - New `PBXFileReference` (`AABB000A…`)
   - New `PBXBuildFile` (`AABB000B…`)
   - Added to the `WhatsTheMove` group's children and to the `PBXSourcesBuildPhase` files list

**Design decisions worth noting:**

- **Score display as 1-5 dots instead of a percentage.** The raw `score` maxes at ~1.0 in theory but in practice lives in `[0, 0.8]`; a cold-start user sees all results near `0.05`. Showing "5%" as the top pick feels wrong. Dots use absolute thresholds so the *count* still conveys signal strength — a cold-start set reads as "all 1-dot bars, the ordering is taste-only" at a glance, while a lit-up set reads as "5-dot / 4-dot / 3-dot" with clear differentiation.

- **Pin color tiers are absolute, not relative.** I considered normalizing within the result set (top score → green) but rejected it: a user scanning a set of all-cold bars would see one green pin, mistake it for "hot", and be disappointed. Absolute thresholds mean the whole cold set renders gray and the UX is honest about it.

- **"Based on your taste" copy swap instead of a third banner.** When the presence data is empty, the problem isn't something the user can fix — it's just that nobody's out yet. A banner would be condescending. A copy swap is a quieter, honest signal that the ranking is coming from `S_barfit` alone.

- **Friend-tap opens `UserProfileCard` as a nested sheet, not a navigation push.** The detail sheet is already a `.medium` detent with its own navigation stack; pushing into it would be cramped. A secondary sheet lets the user swipe down through the card → back to the detail → back to the list cleanly.

- **`RecommendedVenue` is `Hashable`.** I originally went `Identifiable` only, but `.sheet(item:)` bindings and SwiftUI's diffing both benefit from the free-ish Hashable synthesis. The underlying fields are all Hashable primitives so it costs nothing.

**Files touched:**
- `WhatsTheMove/WhatsTheMove/Networking/APIModels.swift`
- `WhatsTheMove/WhatsTheMove/Networking/APIClient.swift`
- `WhatsTheMove/WhatsTheMove/Models.swift`
- `WhatsTheMove/WhatsTheMove/RecommendationView.swift` (rewritten)
- `WhatsTheMove/WhatsTheMove/BarDetailSheet.swift` (new)
- `WhatsTheMove/WhatsTheMove.xcodeproj/project.pbxproj` (new file wired)
- `CLAUDE.md` (Phase 10 ticked, Current working state / API table / Known gaps refreshed)

**What to verify in the simulator** (not done in this session — no simulator was booted):
- The ProfileCompletion banner actually dismisses after the user completes the flow
- The BarDetailSheet half-sheet behaves on both `.medium` and `.large` detents
- The favorite state refresh after a PUT picks up the correct "already favorite" state on re-open
- Nested UserProfileCard sheet opens cleanly and the friendship no-op caveat from CLAUDE.md is the only visible bug
- Pin badges stay legible when multiple bars cluster in the same neighborhood — may need a clustering story if density is high in NYC testing

---

## 2026-04-12 — Phase 9: Scoring engine + API replacement

**Status:** ✅ Complete. Backend typecheck clean; end-to-end verified against the K6 Princeton dive cohort and the 5-user Harvard cocktail cohort on the running dev server. `/api/venues/recommendations` now returns real component-weighted scores.

**What changed:**

1. **`src/services/recommendation.service.ts`** (new) — the assembly point for the three scoring components built in Phases 6–8.
   - `getRecommendations(userId, opts: { lat?, lng?, limit? })` is the only public entrypoint. Limit clamps to `[1, 50]`, default 10 (up from the legacy hard-coded 4).
   - **Step 1 — load venues:** single Prisma query for OPERATIONAL venues with the full iOS field select (`id, name, address, neighborhood, latitude, longitude, rating, totalRatings, priceLevel, types, phoneNumber, website, openingHours`). Optional 10-mile prefilter when coords are present, with the same fallback shape as the legacy endpoint: if fewer than `MIN_CANDIDATES_FOR_PREFILTER = 10` venues land in range, widen back to the full set so sparse neighborhoods still see results.
   - **Step 2 — presence snapshot:** one `prisma.presence.findMany({ active: true, lastSeenAt: { gte: graceCutoff } })` with `user: { select: { id, handle, firstName } }` joined. The same snapshot feeds (a) the social/crowd scorers via a `Map<venueId, userId[]>`, (b) the friendsHere bubble metadata via a `Map<userId, { handle, firstName }>`, and (c) the user's own `currentVenueId` for the spec §6.2 exclusion. One round trip total.
   - **Step 3 — exclude user's current bar:** if the snapshot contains a row for `userId`, that venue is filtered out before scoring. Spec §6.2.
   - **Step 4 — narrow + parallel compute:** the presence map is narrowed to candidate venue ids (so the social/crowd scorers don't iterate venues we're not going to rank), then `Promise.all([computeSocialScore, computeCrowdScore, computeBarFitScore, getFriendTiers])` runs all four in parallel. `computeBarFitScore` is passed `[...candidateIds]` so every venue gets an entry (cold-bar fallback is internal — `0.5` for venues with `fanCount < MIN_FANS_THRESHOLD`).
   - **Step 5 — assemble + sort:** per venue, `score = W_SOCIAL · s_social + W_CROWD · s_crowd + W_BARFIT · s_barfit` with each sub-score defaulted (social/crowd → 0, barfit → 0.5) to protect against stale-cache races. `friendsHere` is built from the present-user list intersected with `friendTiers.tier1` (excluding self). `distanceMiles` is computed only when coords are given. `matchReasons` is generated by the rule-based helper. Final sort is descending by `score`, then `slice(0, limit)`.

2. **`buildMatchReasons()`** — lightweight intentionally-mutually-inclusive badges so iOS can pick the top 1–2 to render. Rules per spec:
   - `friendsHereCount > 0` → `"N friend(s) here"` (with singular/plural handling)
   - `crowdScore > 0.6` → `"Popular with people like you"`
   - `barfitScore > 0.6` → `"Matches your vibe"`
   - `distanceMiles !== null && distanceMiles < 0.5` → `"Right around the corner"`

3. **`ScoredVenue` response shape** — the new fields ride alongside the old ones. Per-venue payload now includes: `score`, `socialScore`, `crowdScore`, `barfitScore`, `distanceMiles`, `friendsHere: { userId, handle, firstName }[]`, `friendsHereCount`, `totalPeopleHere`, `matchReasons[]`. Two backward-compat decisions:
   - **Key stays as `id`** (not `venueId` from the task spec) so the existing iOS `APIVenue` Codable decoder keeps working without a Phase-10 churn.
   - **Synthesized `matchPercentage = Math.round(score * 100)`** so the pre-Phase-10 iOS client (which still reads this field) keeps rendering. Removed once iOS swaps to the component breakdown.

4. **`src/controllers/venue.controller.ts`** — `getRecommendations` is now a thin shim that parses `lat`/`lng`/`limit`/`legacy` query params and delegates to the service. `?legacy=true` falls through to `getRecommendationsLegacy` (kept inline in the controller, not in the service — it's a temporary bypass, not part of the production path) which preserves the original 3-mile radius / 4-venue / random-shuffle / random-`matchPercentage` behavior verbatim for side-by-side eyeballing during the rollout. `searchVenues` and the existing `haversineDistanceMiles` helper are unchanged.

5. **Debug endpoint gating** — already in place from Phase 6 onward (`if (process.env.NODE_ENV === 'production') return res.status(404)...` at the top of every debug controller). No Phase 9 changes needed; verified the gate still fires for the four recommendation-related debug endpoints (`social-score`, `crowd-score`, `barfit-score`, plus the two rebuild POSTs).

**End-to-end verification (against the running dev server):**

Two test cohorts that already had favorites + preferences + demographics seeded in Phases 7–8:

| User | College | Cohort | #1 venue (returned) | barfitScore | score | matchReasons |
|---|---|---|---|---|---|---|
| `ph7_p26708_1` (P1) | Princeton | dive-bar (5 fans of 10th & Willow) | 10th & Willow Bar & Grill | **1.000** | 0.100 | `["Matches your vibe"]` |
| `ph8_h27663_1` (H1) | Harvard | cocktail (5 fans of 169 Bar) | 169 Bar | **0.675** | 0.0675 | `[]` |

Both top picks match the Phase 8 fan-cohort expectations exactly. The remaining venues in each result set fall back to `barfitScore = 0.5` (cold bars) and rank below the cohort favorite, exactly as the spec dictates. `socialScore` and `crowdScore` are both 0 in this run because no presence rows were within the 15-min grace window at test time (Phase 4/6 test heartbeats had aged out), so the ranking is currently driven entirely by `S_barfit` — which is the spec-correct edge-case behavior ("no presence anywhere → ranking falls back to S_barfit only").

Other smoke tests:
- **`?legacy=true`** — returns 4 venues with random `matchPercentage` in the 60–95 range. Confirmed.
- **`?limit=2`** — returns exactly 2. Clamping works.
- **Invalid limit** (`?limit=abc` / `?limit=-1`) — falls back to the service default of 10.

**Architectural notes / known caveats:**

- **Haversine duplication.** The miles helper is now in three places (`venue.controller.ts`, `recommendation.service.ts`, plus the meters version in `presence.controller.ts`). Worth extracting to `src/utils/geo.util.ts` if a fourth copy appears — flagged in a comment in the service module.
- **Single-shot venue load.** Every recommendation request currently `findMany`s all OPERATIONAL venues. At ~500 venues that's fine; at 5000+ this becomes the obvious next thing to cache (or replace with a PostGIS bounding-box query when the prefilter is active).
- **Friend-tier cache TTL races.** `getFriendTiers` returns stale data for up to 10 minutes after a friendship change unless `invalidateFriendTiers` was called (which happens on accept/delete). Acceptable for the current scale; revisit if invalidation lag becomes user-visible.
- **Legacy fallback removal.** Once iOS Phase 10 ships and we trust the new ranking in production, delete `getRecommendationsLegacy` and the `?legacy=true` branch from `venue.controller.ts`. Keep the service unchanged.

**Files touched:**
- `src/services/recommendation.service.ts` (new)
- `src/controllers/venue.controller.ts` (rewrote `getRecommendations`, added `getRecommendationsLegacy`, kept `searchVenues` + helper)
- `CLAUDE.md` (Phase 9 ticked)

---

## 2026-04-12 — Phase 8: Bar profile match

**Status:** ✅ Complete. Backend typecheck clean; hand-verified against two fan cohorts (K6 Princeton dive-bar + 5 Harvard cocktail) on the running dev server.

**What changed:**

1. **`src/constants/recommendation.ts`** — added `RANK_WEIGHTS = [1.0, 0.8, 0.6, 0.4, 0.2] as const` (indexed by `rank - 1`), `BARFIT_PREF_WEIGHT = 0.50`, `BARFIT_DEMO_WEIGHT = 0.50`, and `MIN_FANS_THRESHOLD = 5`.

2. **`src/jobs/bar-profile.job.ts`** (new) — `buildBarProfiles()`:
   - One Prisma query pulls every `FavoriteBar` row with `user.{age, college, highSchool, employer, neighborhood, preferences: { responses }}` nested — no N+1 on preferences or demographics.
   - In-memory group-by venueId, then `buildOneProfile` walks each group and accumulates two weighted count matrices: `prefCounts[qid][answer] += RANK_WEIGHTS[rank-1]` (only when the fan has preferences saved) and `demoCounts[field][value] += rankWeight` (only when the value is non-null). Per-row totals are tracked independently so a fan missing one demographic field doesn't deflate the rows that *are* populated.
   - Row-normalize each question and each demographic field, producing `preferenceDistribution[qid][answer] = weight/total` and `demographicDistribution[field][value] = weight/total`. `fanCount` is the count of distinct users who favorited the venue.
   - Upserts one `BarProfile` per venue, then `deleteMany` for any venueId not in the current fan set — keeps the profile table exactly in sync with the live favorite graph.
   - Calls `invalidateBarProfileCache()` from the service after the sweep so the next request reloads.
   - Scheduler: `startBarProfileJob(intervalMs = 24h)` — immediate on-boot build (non-blocking, `.catch()` logs) + `setInterval`, wired into `server.ts` alongside `startAffinityMatrixJob` and `startPresenceCleanupJob`.
   - CLI guard: `require.main === module` → `buildBarProfiles()` + `process.exit`. `package.json` got `"compute:bar-profiles": "ts-node src/jobs/bar-profile.job.ts"`.
   - **Module cycle:** the job imports `invalidateBarProfileCache` from the service, and the service imports `BarProfileData` from the job. Same pattern as the Phase 7 cycle — safe because both imports are consumed only inside function bodies.

3. **`src/services/bar-profile.service.ts`** (new):
   - `loadBarProfiles(force?)` — DB-backed `Map<venueId, BarProfileData>` with explicit invalidation. Same shape as `loadAffinityMatrices`.
   - `preferenceSimilarity(userPrefs, barPrefDist)` — sums `D_B(q, a_U)` over the fixed 10 question ids and divides by 10 (spec §5.4 verbatim). Two neutral short-circuits: null `userPrefs` → 0.5, empty `barPrefDist` → 0.5. Missing Qs in either side contribute 0 but still count in the denominator, which matches the spec's fixed-10 division.
   - `demographicSimilarity(user, barDemoDist, matrices)` — implements `(1/|F|) × Σ_f Σ_y D_B(f,y) × M_f[user.f][y]` with `|F|` counted only over fields that satisfy *all three* of: user has a non-null value, matrix is non-empty, bar distribution is non-empty. Row lookup falls back to uniform `1/|values|` when the user's value is novel to the matrix (same semantics as `crowd-affinity`). Returns `{ score: 0.5, fieldsUsed: 0 }` when no field qualifies — keeps sparsely-profiled users from being dragged to 0 on noise alone.
   - `computeBarFitScore(userId, venueIds?)` — loads the user's profile + prefs + matrices + bar profiles in parallel (`Promise.all`), then per venue: if the profile is missing OR `fanCount < MIN_FANS_THRESHOLD` → 0.5, otherwise `BARFIT_PREF_WEIGHT·prefSim + BARFIT_DEMO_WEIGHT·demoSim`. Venue list defaults to every venue in the profile cache when `venueIds` is omitted.
   - `computeBarFitDebug` — same core flow but returns per-venue `{ prefSim, demoSim, sBarfit, fanCount, isCold, demoFieldsUsed }` breakdowns for the debug endpoint.

4. **`src/controllers/debug.controller.ts`** — `debugBarfitScore` (GET) and `debugRebuildBarProfiles` (POST). Both gate `NODE_ENV === 'production' → 404`. The score handler parses optional `venueIds=a,b,c`, pipes through `computeBarFitDebug`, looks up venue names in one `findMany`, and returns the breakdown sorted by `sBarfit` descending with a `profileCount` header. The rebuild handler mirrors `debugRebuildAffinity`.

5. **`src/routes/debug.routes.ts`** — mounted `GET /barfit-score` and `POST /rebuild-bar-profiles` under the existing auth-gated `/api/debug` router.

6. **`src/server.ts`** — imported + called `startBarProfileJob()` alongside the Phase 7 affinity job.

7. **`package.json`** — added `compute:bar-profiles` npm script.

**Verification — two-cohort A/B test:**

Test data set up via the live API (all via curl against `npm run dev`):
- **Dive cohort:** reused the Phase 7 K6 Princeton/age-28 fully-connected cohort (6 users). Set all 6 users' preferences to `{q1: dive_bar, q2: loud, q3: not_at_all, q4: beer, q5: late_night, q6: packed, q7: dj_electronic, q8: dont_care, q9: walking_distance, q10: nice_to_have}`. Had all 6 favorite "10th & Willow Bar & Grill" at rank 1.
- **Cocktail cohort:** registered 5 new Harvard/age-32 users with orthogonal prefs (`cocktail_lounge`, `quiet`, `very`, `cocktails`, `happy_hour`, `intimate`, `jukebox_playlist`, `nice_to_have`, `short_ride`, `prefer_none`). Had all 5 favorite "169 Bar" at rank 1. No friendships among them — so the affinity matrices still reflect Phase 7 state (Princeton/25-29 dense, Harvard/30-34 sparse or absent).

`POST /api/debug/rebuild-bar-profiles` output:
```
10th & Willow (dive)  fanCount=6 prefQuestions=10 demoFields=2
169 Bar (cocktail)    fanCount=5 prefQuestions=10 demoFields=2
+ 7 stale fanCount=1 profiles from older test data
```
Both hot bars show `demoFields=2` because K6/Harvard cohorts only have `ageBucket` + `university` populated (highSchool/employer/neighborhood are null across all our test users).

**Scenario 1 — K6 dive user vs both hot venues:**
- Dive venue: `prefSim=1.0` (all 10 Qs' distribution has mass 1.0 on the user's chosen answer), `demoSim=1.0` (Princeton→Princeton = 1.0, 25-29→25-29 = 1.0 from Phase 7 matrix, averaged = 1.0), `sBarfit=1.0`. ✅
- Cocktail venue: `prefSim=0.0` (every Q's distribution has 0 mass on the dive user's answer), `demoSim=0.0` (Princeton row only has `Princeton: 1.0`; `row[Harvard] = 0`. 25-29 row only has `25-29: 1.0`; `row[30-34] = 0`.), `sBarfit=0.0`. ✅

**Scenario 2 — Harvard cocktail user vs both hot venues:**
- Cocktail venue: `prefSim=1.0` (all 10 Qs match), `demoSim=0.35`, `sBarfit=0.675`. The `0.35` is the tell: the Harvard row in the university matrix is sparse (baked uniform 1/5 = 0.2 per cell → Σ = 0.2), and `30-34` is a novel age value in the 25-29/21-24 matrix → novel-row fallback uniform 1/2 = 0.5 per cell → Σ = 0.5. Average `(0.2 + 0.5) / 2 = 0.35`. ✅
- Dive venue: `prefSim=0.0`, `demoSim=0.35` (exact same computation — user's row lookups don't depend on which bar we're scoring), `sBarfit=0.175`. ✅

**Scenario 3 — Cold bar fallback:** queried with `venueIds=<fanCount=1 venue>,<nonexistent uuid>`. Both returned `prefSim=0.5`, `demoSim=0.5`, `sBarfit=0.5`, `isCold=true` — as specified in §5.7. ✅

**Scenario 4 — Error paths:** `GET /barfit-score` with no userId → 400 `MISSING_USER_ID`; with bad userId → 404 `USER_NOT_FOUND`. ✅

**Typecheck:** `npx tsc --noEmit` clean (EXIT=0).

**Notes / things to watch:**

- `preferenceSimilarity` divides by 10 even when the bar's distribution is partial. Validation enforces all 10 prefs per user, so this is only reachable when the fan cohort universally opted out of some question — which the current API doesn't allow, but future multi-step onboarding might. If that happens, we should revisit whether to average over filled-only.
- The bar-profile cache is per-process, same as the affinity matrix and friend-tier caches. All three will need Redis to scale horizontally.
- The rebuild cycle is currently "run the job manually or wait 24h". Phase 9 will want near-realtime updates on `FavoriteBar` mutations — either event-driven invalidation + lazy rebuild per venue, or an incremental-update pattern. Current full-table rebuild is O(all favorites) so it's cheap at MVP scale.
- `BarProfile.demographicDistribution` currently only populates `ageBucket` + `university` in our test data because every user has null `highSchool`/`employer`/`neighborhood`. Once we backfill demographics from the iOS profile-completion flow those three additional axes will start carrying real signal.
- The debug endpoint reports `demoFieldsUsed` so we can see at-a-glance how much of the `demo_sim` average is based on real data vs. fallback uniform — valuable for telemetry once we wire to the recommendations endpoint.

---

## 2026-04-12 — Phase 7: Crowd affinity (batch + query)

**Status:** ✅ Complete. Backend typecheck clean; hand-verified matrices + crowd scores end-to-end against a K6 Princeton cohort and a mixed out-group probe.

**What changed:**

1. **`src/constants/recommendation.ts`** — added `MIN_EDGES_THRESHOLD = 10`, `DEMO_FIELDS = ['ageBucket', 'university', 'highSchool', 'employer', 'neighborhood'] as const`, and a `DemoField` helper type. All five fields are strings at rest; `ageBucket` is synthesized from `User.age` (no schema change) and `university` reads from `User.college`.

2. **`src/jobs/affinity-matrix.job.ts`** (new) — `buildAffinityMatrices()`:
   - Single Prisma query: all `accepted` friendships with both endpoints selected to pull the five demographic fields per user.
   - For each edge, contribute **two** directed observations `(A.f, B.f)` and `(B.f, A.f)` to per-field count matrices. This makes the matrix directionally symmetric in expectation but still lets row normalization work correctly (each row sums independently). Edges where either side's field is null are skipped **for that field only** — a user missing `highSchool` still contributes to `ageBucket`.
   - Row-normalize `C_f[x][y] / Σ_z C_f[x][z]`. If `Σ_z C_f[x][z] < MIN_EDGES_THRESHOLD`, the row is rewritten as a uniform `1/|values|` distribution and the key pushed into a `sparseRows[]` array for debug visibility.
   - Stores each field as one upserted `AffinityMatrix` row, payload shape `{ field, values, rows, rowTotals, sparseRows, edgeCount }`. `rowTotals` + `sparseRows` aren't used at lookup time — they're only for the debug endpoint and for explaining the matrix to humans.
   - Exports `ageBucket(age: number)` as a pure helper (reused by `crowd-affinity.service.ts`): `<25→'21-24'`, `<30→'25-29'`, `<35→'30-34'`, `<40→'35-39'`, else `'40+'`. Registration gates at 18+, so pre-21 ages get folded into the youngest bucket rather than creating a `<21` bucket that'd always be sparse.
   - After upsert, calls `invalidateAffinityCache()` from the crowd service so the next request reloads from DB.
   - **Scheduler:** `startAffinityMatrixJob(intervalMs = 24h)` fires a build immediately (non-blocking; `.catch()` logs) then `setInterval`s for nightly rebuilds. Wired into `server.ts` alongside `startPresenceCleanupJob`.
   - **CLI:** `require.main === module` guard runs `buildAffinityMatrices()` + `process.exit()`. `package.json` got a new script `compute:affinity: ts-node src/jobs/affinity-matrix.job.ts`.
   - **Module cycle:** the job imports `invalidateAffinityCache` from the crowd service, and the crowd service imports `AffinityMatrixData` + `ageBucket` from the job. Same pattern as Phase 6 (service ↔ cache): safe because both sides only consume the imports inside function bodies, never at module-init time. Noted here for future refactoring awareness.

3. **`src/services/crowd-affinity.service.ts`** (new):
   - `loadAffinityMatrices(force?)` — pulls all rows from the `AffinityMatrix` table into a `Map<DemoField, AffinityMatrixData>`, cached in a module-level `let cache: MatrixMap | null`. First call after boot or after `invalidateAffinityCache()` re-reads from DB.
   - `pairwiseAffinity(u, v, matrices)` — implements spec §4.3 but with a pragmatic twist: the denominator `|F|` is the count of fields where **both** users have a non-null value AND the matrix has at least one observed value. Users with missing demographics aren't penalized to zero — they're averaged over whatever fields overlap. `M_f[x][y]` lookup: if the row isn't in the matrix (user has a novel value nobody's been observed with), fall back to uniform `1/|values|`, same shape as the sparse-row treatment. If the matrix itself is empty, the field is skipped entirely. Returns `{ affinity, fieldsUsed }`.
   - `computeCrowdScore(userId, barPresence, matrices?)` — loads the requesting user's demographic profile, batches a single `prisma.user.findMany({ id: { in: [...peers] } })` across *all* venues in the snapshot so there's exactly one DB hit no matter how many bars are in play, then per-venue averages `pairwiseAffinity` over present users (excluding self). `|P(B)| = 0 → 0` per spec §4.4.
   - `computeCrowdScoreDebug(userId, barPresence)` — same shape but returns the full per-peer pairwise breakdown for the debug endpoint.

4. **`src/controllers/debug.controller.ts`** — added `debugCrowdScore` (GET) and `debugRebuildAffinity` (POST). Both gate on `NODE_ENV === 'production' → 404`. The crowd-score handler reuses a new shared `loadPresenceSnapshot()` helper that builds the `venueId → userIds[]` map + a venue-name lookup from `prisma.presence.findMany({ active, lastSeenAt >= graceCutoff })` — same presence shape already used by `debugSocialScore`, now DRY'd out. Response includes `{ userId, matrices: { field: { values, edgeCount, sparseRows } }, venues: [{ venueId, venueName, presentUserCount, sCrowd, pairwise: [{ peerId, affinity, fieldsUsed }] }] }` sorted descending by `sCrowd`. `debugRebuildAffinity` kicks off an immediate `buildAffinityMatrices()` and returns the same per-field summary — saves a 24h wait during integration testing.

5. **`src/routes/debug.routes.ts`** — registered `GET /crowd-score` and `POST /rebuild-affinity` under the existing auth-gated `/api/debug` router.

6. **`src/server.ts`** — imported + called `startAffinityMatrixJob()` inside the `listen` callback alongside `startPresenceCleanupJob`.

**Verification:**

- `npx tsc --noEmit` clean (no errors).
- **Smoke test:** registered a single NYU/28yo user, hit `POST /api/debug/rebuild-affinity` → 5 matrices returned, all rows sparse (only 6 pre-existing test friendships in the DB). `GET /api/debug/crowd-score?userId=<nyuUser>` returned `sCrowd = 0.375` for each bar with presence — matches hand calc: (uniform `1/2` for ageBucket + uniform `1/4` for university) / 2 = 0.375.
- **Dense matrix test:** registered 6 new users (Princeton, age 28) and fully connected them into a K6 friendship graph (15 undirected edges = 30 observations). Rebuilt matrices. Verified via direct Prisma query:
  - `university` matrix: `values=[Columbia, Harvard, NYU, Princeton, U]`, `Princeton.rowTotal=30`, `Princeton → Princeton = 1.0`, all four other rows sparse (totals 1–6), served as uniform 1/5.
  - `ageBucket` matrix: `values=[21-24, 25-29]`, `25-29.rowTotal=36`, `25-29 → 25-29 = 1.0`, `21-24` row sparse (total 6), uniform 1/2.
- **In-group crowd score:** placed P2, P3, P4 at Pubkey via `POST /api/presence/update`. Queried `GET /crowd-score?userId=P1` → `sCrowd = 1.0` on Pubkey, every per-peer affinity = 1.0. Matches: (M[Princeton][Princeton]=1 + M[25-29][25-29]=1) / 2 = 1.0.
- **Out-group crowd score:** same presence snapshot, queried from the NYU test user → `sCrowd = 0.6` on Pubkey with per-peer affinity = 0.6. Matches: (uniform 1/5 for NYU row + M[25-29][25-29]=1) / 2 = 0.6. ✓
- Error paths: missing `userId` → 400 `MISSING_USER_ID`; unknown user → 404 `USER_NOT_FOUND`.
- The recommendations endpoint still uses the placeholder random `matchPercentage` — untouched, as planned. Phase 9 is when the three components get bolted onto `/api/venues/recommendations`.

**Notes / things to watch:**

- The matrix cache is single-process in-memory, same pattern as the friend-tier cache. Both will need to move to Redis when we go horizontal.
- `computeCrowdScore` currently does a `user.findUnique` for the requester on every call. When Phase 9 wires this into the recommendations endpoint, the controller already has the user profile in memory — we should switch to an overload that accepts a pre-loaded `UserDemoProfile` to skip that round trip.
- `MIN_EDGES_THRESHOLD = 10` is low for production but correct for the test dataset. With real traffic, a value that low will let noisy rows through — we'll want to re-tune once the affinity matrix has been running for a week or two on live data.
- The affinity job's initial-build-on-boot logs its own timings so it's visible in the dev server startup stream. No user-facing metrics yet; we should hook this into whatever observability stack Phase 10+ lands.

---

## 2026-04-12 — Phase 6: Social signal computation

**Status:** ✅ Complete. Backend typecheck clean; hand-verified against a 4-user chain graph end-to-end.

**What changed:**

1. **`src/constants/recommendation.ts`** (new) — `W_SOCIAL = 0.60`, `W_CROWD = 0.30`, `W_BARFIT = 0.10`, `TAU = 3.0`, `DEGREE_WEIGHTS = [1.0, 0.4, 0.15] as const readonly [number, number, number]`. All reference-only for now; the scoring pipeline reads them.

2. **`src/services/social-graph.service.ts`** (new):
   - `computeFriendTiers(userId)` → three batched Prisma `friendship.findMany` calls (one per degree). Each query filters `status: 'accepted'` and matches `requesterId | addresseeId IN [anchors]` where anchors are the **previous** tier's members. The closer-tier subtraction happens in-memory: for each edge, I check which endpoint is "already known" (an anchor) and only the *other* endpoint becomes a candidate — with an extra guard that rejects candidates that are `userId` itself or already in a closer tier. This naturally handles the case where both endpoints of a tier-1→tier-1 edge are already friends (neither goes to tier 2), and the edges-connecting-tier-2-members-to-each-other case.
   - `computeSocialScore(userId, barPresence: Map<venueId, userId[]>)` → awaits `getFriendTiers` (which hits the cache), then for each venue sums `DEGREE_WEIGHTS[d-1]` across present users, skipping self and users with no path within 3 hops. Returns `venueId → 1 - exp(-raw/TAU)`.
   - **Module cycle note:** the service imports `getFriendTiers` from the cache, and the cache imports `computeFriendTiers` from the service. Node handles this fine because neither import is consumed at module-init time — both are function call bodies — but it's worth knowing if either file starts doing top-level work later.

3. **`src/services/friend-tier-cache.ts`** (new) — in-memory `Map<string, FriendTiers>` with a 10-minute TTL check against `computedAt`. Exports `getFriendTiers(userId)` (cached-or-compute), `invalidateFriendTiers(userId)`, and `clearFriendTierCache()` for tests. Single-process only; swap for Redis if/when we scale out horizontally.

4. **`src/controllers/friend.controller.ts`** — imports `invalidateFriendTiers` and calls it for *both* participants inside `acceptFriendRequest` (new edge appears) and `deleteFriendship` (edge removed). Pending-only deletes also invalidate, which is a no-op on a fresh cache entry — harmless, and it avoids branching on friendship status. Per the prompt: invalidate only the two directly-involved users; tier2/tier3 drift in their friends' caches is cleaned up by the 10-minute TTL.

5. **`src/controllers/debug.controller.ts`** + **`src/routes/debug.routes.ts`** (both new) — `GET /api/debug/social-score?userId=<id>`. Auth-gated like everything else. First line: `if (NODE_ENV === 'production') return 404` — belt-and-suspenders so prod deploys can mount the route unconditionally without leaking. Loads all presences within grace, groups `userId[]` by `venueId`, calls `getFriendTiers` + `computeSocialScore`, and returns `{ userId, tierSizes, venues: [{ venueId, venueName, presentUserCount, tier1Count, tier2Count, tier3Count, rawSocial, sSocial }] }` sorted descending by `sSocial`. Mounted at `/api/debug` in `server.ts`.

6. **`src/server.ts`** — imports `debugRoutes`, mounts at `/api/debug`. No other changes.

**Curl verification:**

Built a chain graph A — B — C — D (A friends with B, B friends with C, C friends with D). From A's perspective the expected tiers are `{B}`, `{C}`, `{D}`.

- Placed **B at Pubkey**, **C at Landmarc**, **D at Bowery Electric** (three separate venues, one present user each). Hit `/debug/social-score?userId=<A>`:
  - Pubkey: tier1=1, raw=1.0, S=`0.28346868942621073` → hand-calc `1 - exp(-1/3) = 0.2835` ✓
  - Landmarc: tier2=1, raw=0.4, S=`0.12482668095705252` → `1 - exp(-0.4/3) = 0.1248` ✓
  - Bowery: tier3=1, raw=0.15, S=`0.048770575499285984` → `1 - exp(-0.15/3) = 0.0488` ✓
  - `tierSizes: { tier1: 1, tier2: 1, tier3: 1 }` — matches the chain.
  - A stray Phase-4 test row (Beckett's Sports Bar with an unrelated user) correctly scored 0 across all tiers.

- **Combined test:** heartbeat C and D at Pubkey (via the Phase-4 heartbeat endpoint — prior presences at other venues are left alone until grace, which is expected Phase-4 behavior). Pubkey now has B + C + D all present → raw = 1.0 + 0.4 + 0.15 = **1.55**, S = `1 - exp(-1.55/3) =` **0.4035**. ✓

- **Invalidation test:** `DELETE /api/friends/<A-B friendship>` → re-hit debug for A → `tierSizes: { tier1: 0, tier2: 0, tier3: 0 }` and every venue's score dropped to 0. Cache was busted by the controller hook; if invalidation were broken, the 10-minute TTL would have kept the old chain-based tiers around and Pubkey would still have registered raw ≥ 0.4. ✓

- **Error paths:** missing `userId` → 400 `MISSING_USER_ID`; non-existent user → 404 `USER_NOT_FOUND`.

**Deliberately NOT touched:** `/api/venues/recommendations` still returns random `matchPercentage`. The scoring plumbing for real recommendations lands in Phase 9 alongside crowd + barfit.

---

## 2026-04-12 — Phase 5: Presence system (iOS)

**Status:** ✅ Complete. `xcodebuild` → `** BUILD SUCCEEDED **` for the simulator target.

**What changed:**

1. **`Networking/APIModels.swift`** — new presence DTOs: `PresenceUpdateRequest`, `CurrentVenue` (Codable, Equatable), `CurrentVenueResponse`, `VenuePresenceUser`/`VenuePresenceResponse`, `FriendPresenceVenue` (includes `latitude`/`longitude` — see backend note below), `FriendPresence`, `FriendsPresenceResponse`.

2. **`Networking/APIClient.swift`** — three new methods:
   - `updatePresence(latitude:longitude:) -> CurrentVenueResponse` — `POST /presence/update`
   - `getVenuePresence(venueId:) -> VenuePresenceResponse`
   - `getFriendsPresence() -> FriendsPresenceResponse`

3. **`Networking/LocationManager.swift`** — expanded with the full heartbeat loop:
   - New published `currentVenue: CurrentVenue?` so any view can check "am I at a bar right now?"
   - `startPresenceMonitoring()` / `stopPresenceMonitoring()` (both `@MainActor`). Start kicks off `startUpdatingLocation`, `startMonitoringSignificantLocationChanges` (for background waking under Always authorization), a 60s foreground `Timer`, and fires an immediate heartbeat. Stop invalidates the timer, cancels significant-change monitoring, and clears `currentVenue`.
   - Guarded with an `isMonitoringPresence` flag — calling start twice is a no-op, and if permission hasn't landed when start is called, the delegate's auth-change hook picks up and kicks the loop off the moment the user grants it.
   - `sendHeartbeat()` (`@MainActor`) — reads `userLocation`, hits `/presence/update`, stores `currentVenue`. Swallows errors with a log so a transient failure doesn't kill the loop.
   - `didUpdateLocations` now also fires a heartbeat while monitoring, so significant-change deliveries (which land here even when the app has been backgrounded for a while) check the user in/out without waiting for the next timer tick.
   - `didChangeAuthorization` cleans up (invalidates timer, stops significant changes, clears `currentVenue`) when permission flips to denied/restricted.

4. **`Networking/AuthenticationManager.swift`** — `logout()` now calls `LocationManager.shared.stopPresenceMonitoring()` so the next user doesn't inherit the previous session's venue state.

5. **`MainTabView.swift`** — injects `LocationManager` from the environment and, in its existing `.task`, calls `locationManager.requestPermission()` + `locationManager.startPresenceMonitoring()` after the preferences check. This is the single entry point — no per-tab start/stop, so the loop lives for the entire authenticated session.

6. **`RecommendationView.swift`** — added `friendsByVenue: [String: [FriendPresence]]` state. `fetchRecommendations()` chains `fetchFriendPresence()` which calls `/presence/friends` and groups the response by `venueId`. `BarCard` now takes a `friendsHere: [FriendPresence]` param and renders a new `FriendsHereBadge` (three overlapping initial-circles capped at 3, plus a "N friends here" label in `tmOrange`) below the address when non-empty. Failure is non-fatal — the recommendations still render, just without badges.

7. **`ClosefriendsView.swift`** — full rewrite of the map panel. Replaced the "Map coming soon" placeholder with a real `Map(position:)` that plots custom `CloseFriendPin` annotations (orange circle with first initial + venue-name caption underneath) for each close friend currently out. `UserAnnotation()` shows the user's own dot. Camera auto-fits to all pins plus the user's location with `recenterMap()`. `loadAll()` fires the `/close-friends` and `/presence/friends` calls concurrently (`async let`), then client-side joins by filtering the friends-presence result against the close-friend id set. `CloseFriendBubble` in the bottom panel gained an `isOut` green dot for friends currently checked in somewhere.

8. **`src/controllers/presence.controller.ts` (backend one-line extension)** — `getFriendsPresence` now selects `latitude`/`longitude` on the joined `venue` and includes them in the response. Needed because the iOS map can't plot a pin without coordinates, and `/presence/friends` was the one place we were returning venues without them. Controller was otherwise untouched.

**Deliberately NOT touched:** the recommendation scoring (still random `matchPercentage`), the presence backend endpoints beyond the venue-coord select, and `ProfileCompletionView`.

**Build verification:** `xcodebuild -project WhatsTheMove.xcodeproj -scheme WhatsTheMove -destination 'generic/platform=iOS Simulator' -configuration Debug build` → `** BUILD SUCCEEDED **`. Backend `npx tsc --noEmit` → clean. Runtime exercise was not done this pass — code-review + a clean build is the sign-off for Phase 5; a real end-to-end test needs a simulator with location spoofing (or two physical devices).

**Architectural notes for later phases:**
- The close-friend filter happens client-side. If this becomes expensive as close-friend counts grow, the cleanest fix is a `?scope=close` query param on `/presence/friends` that narrows the friendship lookup server-side — not a new endpoint.
- `currentVenue` published on `LocationManager` is available for the recommendation engine's "exclude the bar I'm currently at" rule in Phase 9. Consumers can read it directly; no extra plumbing needed.
- Background heartbeats rely on significant-change deliveries, which fire roughly every ~500m of movement. For tighter in-bar detection we'd need a proper `CLBeaconRegion` or `CLCircularRegion` per venue — deferred.

---

## 2026-04-12 — Phase 4: Presence system (backend)

**Status:** ✅ Complete. All curl tests green against the running dev server.

**What changed:**

1. **`src/constants/presence.ts`** (new) — exports `GEOFENCE_RADIUS_M = 50` and `PRESENCE_GRACE_MIN = 15`. Single source of truth so the cleanup job and the controller agree on the grace window.

2. **`src/jobs/presence-cleanup.ts`** (new) — `cleanupStalePresences()` runs `deleteMany` where `active=true AND lastSeenAt < now - 15min`. `startPresenceCleanupJob(intervalMs = 5*60*1000)` wraps it in a `setInterval`. **Decision:** we **delete** stale rows rather than flipping `active=false`. The schema has `@@unique([userId, venueId, active])`, so a second `(u, v, false)` row would collide with an existing expired one when the user re-enters and re-leaves. Treating Presence as a "currently active or in grace period" table sidesteps that entirely; the `active` column stays for schema compatibility but in practice is always `true`.

3. **`src/controllers/presence.controller.ts`** (new):
   - Local `haversineDistanceMeters` helper (R = 6371000). The existing recommendations controller uses miles; presence geofencing is in meters so we have a second copy rather than threading a unit argument.
   - `updatePresence` — validates `{latitude, longitude}` numbers, loads every operational venue, picks the **nearest** venue within `GEOFENCE_RADIUS_M`, and runs `presence.upsert` keyed on the `userId_venueId_active` composite. On hit, bumps `lastSeenAt`; on miss, creates the row. Then runs a `deleteMany` to clear the user's expired presences at _other_ venues (keeps live ones at other venues alone — those will expire via the cleanup job if the user really has moved on). When no venue is within the geofence, returns `{ currentVenue: null }` and only deletes the user's _already expired_ presences. `// TODO(scale)` comment notes that a spatial index / bounding-box pre-filter should replace the full venue scan at scale.
   - `getVenuePresence` — active presences for `:venueId`, filtered by `lastSeenAt >= graceCutoff()`, joined with user `{ id, handle, firstName }`, ordered by `enteredAt asc`. Returns `{ users, count }`.
   - `getFriendsPresence` — pulls accepted friendships involving the caller, extracts the "other side" ids, then fetches active (in-grace) presences for those ids with user + venue includes. Returns `{ friends }`.

4. **`src/routes/presence.routes.ts`** (new) — `authenticateToken` on the router, `POST /update`, `GET /venue/:venueId`, `GET /friends`.

5. **`src/server.ts`** — imported and mounted `presenceRoutes` at `/api/presence`, imported `startPresenceCleanupJob` and kicked it off inside `app.listen` callback.

**Curl verification (all green):**

- Registered two users (Alice, Bob), grabbed tokens + a real venue (`Beckett's Sports Bar`, `40.7041262, -74.01034229999999`) via a ts-node prisma one-liner.
- Alice heartbeat at venue coords → `currentVenue` returned with venue name + `enteredAt`. Same for Bob.
- `GET /api/presence/venue/<id>` → both users, `count: 2`, ordered by `enteredAt`.
- Made Alice + Bob friends (request/accept), then `GET /api/presence/friends` as Alice → Bob with his venue. ✓
- Alice heartbeat **off-venue** (Brooklyn coords, ~10 km away) → `{ currentVenue: null }`. Alice's row at Beckett's is **not** immediately deleted (still within grace) — correct by design; venue listing still shows both until cleanup runs.
- Backdated Alice's `lastSeenAt` to `now - 20min` via a ts-node prisma one-liner, then invoked `cleanupStalePresences()` directly → `deleted 1`. `GET /api/presence/venue/<id>` → only Bob. ✓

**No iOS changes, no schema changes, no migration.** Phase 4 marked done in `CLAUDE.md`; three new endpoint rows added to the API table.

---

## 2026-04-12 — Phase 3: iOS profile completion flow

**Status:** ✅ Complete. `xcodebuild` succeeds for the simulator target with the new file registered in the Xcode project.

**What changed:**

1. **New backend endpoint `GET /api/venues/search?q=`** — `src/controllers/venue.controller.ts` + `src/routes/venue.routes.ts`. Substring match on name or neighborhood, case-insensitive, operational venues only, capped at 20 results, `q` must be ≥ 2 chars. Powers the favorite-bar picker in step 4 of the completion flow. Smoke-tested with curl (20 results for `?q=bar`, 400 for `?q=a`).

2. **`Networking/APIModels.swift`** —
   - `APIUser` + `UpdateProfileRequest` gained optional `highSchool`, `employer`, `neighborhood`.
   - `APIVenue.matchPercentage` is now optional (only set by `/venues/recommendations`; absent from `/venues/search` and the `favorite-bars` venue include). `toBar()` substitutes `0` when nil so the existing `Bar` model stays non-optional.
   - New DTOs: `APIPreferences`, `UpdatePreferencesRequest`, `APIFavoriteBar`, `FavoritesResponse`, `FavoriteBarInput`, `UpdateFavoritesRequest`.
   - `APIVenue` now conforms to `Identifiable` so SwiftUI `ForEach` can iterate search results without explicit `id:` keypaths.

3. **`Models.swift`** —
   - `UserProfile` gained optional `highSchool`, `employer`, `neighborhood`; the `APIUser.toUserProfile()` mapper now passes them through.
   - New `PreferenceOption`, `PreferenceQuestion`, and `PreferenceCatalog.questions` (10 entries). IDs mirror `src/constants/preferences.ts` on the backend exactly — labels are display-only. This is the source of truth for the question prompts shown to the user.

4. **`Networking/APIClient.swift`** — new methods: `searchVenues(query:)`, `getPreferences()`, `updatePreferences(responses:)`, `getFavoriteBars()`, `updateFavoriteBars(_:)`. `updateProfile` gained the three demographic parameters. Swift's synthesized `Codable` for `UpdateProfileRequest` uses `encodeIfPresent` for optionals, so partial payloads don't clobber fields the user didn't touch.

5. **`Networking/AuthenticationManager.swift`** — new tri-state `preferencesCompleted: Bool?` (nil = unknown, false = missing, true = done), `checkPreferencesStatus()` that swallows transient errors but translates 404 → `false`, and `markPreferencesCompleted()` for the completion-view success callback. `logout()` resets the flag back to `nil`.

6. **New `ProfileCompletionView.swift`** — self-contained 4-step state machine, no `NavigationStack`:
   - **Step 1 (demographics)** — three optional text fields (high school, employer, neighborhood). Always advanceable; `Skip` label when all empty, `Next` otherwise.
   - **Steps 2 & 3 (preferences)** — question prompts with tappable option chips rendered by a custom `FlowLayout` so chips wrap naturally across widths. `Next` disabled until all 5 questions on the current page are answered. Selected chips use `tmOrange` fill, unselected use `tmOrange.opacity(0.1)`.
   - **Step 4 (favorites)** — debounced venue search (300 ms, hits `/venues/search`), a `List` of selected picks with `.onMove` drag-to-reorder (ranked 1→5 in display order), a remove button per row, and a results scroll view that disables the add button once 5 are selected. Ranks are derived from array position at submit time. Fully skippable — empty array is sent to the backend which is a valid replace-all.
   - Progress bar at the top (4 capsules). `Back` / `Next` buttons at the bottom; the final button reads "Skip & Finish" when the favorites list is empty, "Done" otherwise.
   - **Submit** runs three API calls sequentially: demographics (only when at least one field is non-empty, using nil for empty fields so nothing gets clobbered), preferences upsert (all 10 required), favorites replace-all. On success, `fetchCurrentUser()` refreshes the cached profile, `markPreferencesCompleted()` flips the gate to true, and the view dismisses.

7. **`MainTabView.swift`** — injects `AuthenticationManager` from the environment, calls `checkPreferencesStatus()` in `.task`, and presents `ProfileCompletionView` as a `fullScreenCover` when `preferencesCompleted == false`. `onChange` keeps the cover in sync if the flag flips during the session (e.g. after logout→re-login in the same process).

8. **`ProfileView.swift`** — "Complete Profile" CTA (orange-filled button with sparkle icon) rendered below "Edit Profile" when `authManager.preferencesCompleted == false`. Presents the same `ProfileCompletionView` via its own `fullScreenCover` so users who skipped onboarding can return at any time.

9. **`WhatsTheMove.xcodeproj/project.pbxproj`** — registered `ProfileCompletionView.swift` (file ref `AABB00082F9900000000AA08`, build file `AABB00092F9900000000AA09`) in the `WhatsTheMove` group and the Sources build phase.

**Deliberately NOT touched:** `EditProfileView` (kept at its original 5-field form so the scope of the edit-profile sheet doesn't balloon — the demographic fields are owned by the completion flow for now), the recommendation algorithm, and the presence system.

**Build verification:** `xcodebuild -project WhatsTheMove.xcodeproj -scheme WhatsTheMove -destination 'generic/platform=iOS Simulator' -configuration Debug build` → `** BUILD SUCCEEDED **`. Runtime flow was not exercised in the simulator this pass; code review + a clean type-check is the sign-off for Phase 3.

---

## 2026-04-12 — Phase 2: Backend APIs for new user data

**Status:** ✅ Complete. Dev server hot-reloaded and all endpoints verified with curl against local Postgres.

**What changed:**

1. **`src/controllers/user.controller.ts`** — `getCurrentUser`, `updateCurrentUser`, and `getUserById` now expose `highSchool`, `employer`, `neighborhood`. `updateCurrentUser` passes them straight through (plain optional strings, no validation beyond the existing body parsing). `getUserById` includes them in the response alongside `friendshipStatus`/`closeFriendStatus`.

2. **`src/constants/preferences.ts`** (new) — source of truth for the 10 bar preference questions. Exports `PREFERENCE_QUESTIONS` (q1–q10 → allowed answer ids), `PREFERENCE_QUESTION_IDS`, and `validatePreferenceResponses(responses)`. Validator rejects: non-object, missing any q1–q10, unknown keys, and values outside the allowed answer set.

3. **`src/controllers/preference.controller.ts`** + **`src/routes/preference.routes.ts`** (new) — auth-gated `/api/preferences`:
   - `GET /` → `{ responses, createdAt, updatedAt }` or 404 `PREFERENCES_NOT_SET`.
   - `PUT /` → `prisma.userPreference.upsert` keyed on `userId`. Invalid bodies return 400 `INVALID_PREFERENCES` with validator errors joined by `; `.

4. **`src/controllers/favorite-bar.controller.ts`** + **`src/routes/favorite-bar.routes.ts`** (new) — auth-gated `/api/favorite-bars`:
   - `GET /` → favorites ordered by rank asc, each with `include: { venue: true }`.
   - `PUT /` → replace-all semantics. Validates array shape, length ≤ 5, each item has `venueId` + integer `rank` (1–5), no duplicate ranks, no duplicate venues, and every `venueId` exists. Then runs `$transaction([deleteMany, createMany])` so the user is never left empty on a mid-write failure.
   - `DELETE /:venueId` → looks up by `userId_venueId` composite, then in a transaction deletes the row and shifts higher-ranked rows down one at a time in **ascending rank order**. Doing this row-by-row instead of a single `updateMany` avoids transient collisions on the `(userId, rank)` unique index — each step's new rank is the slot vacated by the prior step.

5. **`src/server.ts`** — imported and mounted the two new route files at `/api/preferences` and `/api/favorite-bars`.

**Curl verification (all green):**

- Registered a fresh user, `PUT /api/users/me` with `highSchool`/`employer`/`neighborhood` → returned, `GET /api/users/me` confirmed.
- `GET /api/preferences` → 404 `PREFERENCES_NOT_SET`; `PUT` with all 10 valid → 200; `PUT` same body again → 200 with stable `createdAt` (idempotent upsert).
- `PUT /api/preferences` missing `q5` → 400 `missing answer for q5`. Bad answer for q1 → 400 with the allowed-answer list echoed.
- `PUT /api/favorite-bars` with 2 venues → 200 with venue details. `rank=6` → 400 `INVALID_RANK`. Duplicate ranks → `DUPLICATE_RANKS`. Duplicate venues → `DUPLICATE_VENUES`. 6 items → `TOO_MANY_FAVORITES`.
- Set 3 favorites `[v1:1, v2:2, v3:3]`, `DELETE v1`, then `GET` → `[v2:1, v3:2]`. Rank shift correct.

**No iOS changes, no schema changes.** Phase 2 marked done in `CLAUDE.md`.

---

## 2026-04-12 — Phase 1: Schema expansion

**Status:** ✅ Complete. Migration applied cleanly to local Postgres, Prisma client regenerated.

**What changed:**

1. **`User` model** — added three optional demographic fields:
   - `highSchool: String?` (mapped to `high_school`)
   - `employer: String?`
   - `neighborhood: String?`

   `university` is intentionally still served by the existing `college` column (no rename to avoid touching all the controllers and the iOS DTO in this phase). `age_bucket` is derived from `age` at query time, so no schema change there.

2. **New model `UserPreference`** (1:1 with User)
   - `userId @unique`, `responses: Json`, timestamps.
   - Cascade delete on User.
   - Shape of `responses`: `{ "q1": "<optionId>", "q2": "<optionId>", ... }` keyed by question id (Q1–Q10 from `RECOMMENDATION_SPEC.md` §2.1).

3. **New model `FavoriteBar`** (User × Venue, rank 1–5)
   - Composite uniques: `(userId, venueId)` and `(userId, rank)` — a user can't favorite the same bar twice and can't put two bars at the same rank.
   - Cascade delete on both User and Venue.

4. **New model `Presence`**
   - `userId`, `venueId`, `enteredAt`, `lastSeenAt`, `active`.
   - `@@unique([userId, venueId, active])` to prevent duplicate active rows for the same pair.
   - `@@index([venueId, active])` for fast "who is at this bar right now" lookups (drives `S_social` and `S_crowd`).
   - Cascade delete on both User and Venue.

5. **New model `AffinityMatrix`**
   - One row per demographic field (`age_bucket`, `university`, `high_school`, `employer`, `neighborhood`).
   - `field @unique`, `data: Json` (the full row-normalized matrix), `computedAt`.

6. **New model `BarProfile`** (1:1 with Venue)
   - `venueId @unique`, `preferenceDistribution: Json`, `demographicDistribution: Json`, `fanCount: Int`, `computedAt`.
   - Cascade delete on Venue.

7. **Reverse relations added:**
   - `User`: `preferences UserPreference?`, `favoriteBars FavoriteBar[]`, `presences Presence[]`.
   - `Venue`: `favoritedBy FavoriteBar[]`, `presences Presence[]`, `barProfile BarProfile?`.

**Migration:** `prisma/migrations/20260412192836_add_recommendation_models/migration.sql` — added 3 columns to `users`, created 6 tables, 7 indexes (1 explicit + 6 unique), 6 FKs (all cascade).

**Commands run:**
```bash
npx prisma migrate dev --name add_recommendation_models
# applied + regenerated client automatically
```

**Deviations from the prompt:** none. All six models match the requested shape.

**Notes for later phases:**
- `FriendTier` cache table from the recommendation spec is **not** part of Phase 1 (the Phase 1 list in `CLAUDE.md` originally included it, but the prompt explicitly only asked for the 6 models above). It will land in Phase 6 alongside the social-signal computation. Updated the Phase 1 entry in `CLAUDE.md` to note the deferral.
- The existing `User.age` field is kept as-is for now. Spec §2.1 nominally wants `birthdate` to derive a stable bucket, but migrating that would require backfilling existing rows and updating registration. Postponed until we actually need stable bucketing (probably Phase 7 alongside the affinity-matrix builder).
- No API endpoints, no controller changes, no iOS changes — strictly schema only, per instructions.
