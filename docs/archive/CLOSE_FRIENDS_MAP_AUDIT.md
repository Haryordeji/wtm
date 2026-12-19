# Close Friends Map — Pre-Implementation Audit

Audit of the existing codebase before implementing the Close Friends Map feature (location sharing between mutual close friends). Compiled 2026-04-12. No code was modified during this audit.

---

## 1. Close Friends System

**Schema** (`wtm-backend/whatsthemove-backend/prisma/schema.prisma:70-83`)
- `CloseFriendship { id, requesterId, addresseeId, status: FriendshipStatus, createdAt, updatedAt }`
- `@@unique([requesterId, addresseeId])` — directed, one row per pair.
- Both user FKs cascade on delete.
- Uses the same `FriendshipStatus` enum (`pending | accepted`) as `Friendship`.

**Controller** (`src/controllers/close-friend.controller.ts`)
- `GET /api/close-friends` returns `{ closeFriends, incomingRequests, outgoingRequests }`.
- Each `closeFriend` row: `id` (user id), `closeFriendshipId`, `handle`, `displayName` (= `firstName + ' ' + lastName`), `age`, `college`. **`firstName` and `lastName` are concatenated — not returned separately.**
- `sendCloseFriendRequest` enforces that an accepted `Friendship` already exists (`400 NOT_FRIENDS` otherwise).
- Accept / delete lifecycle mirrors the regular friend flow.

**Routes** (`src/routes/close-friend.routes.ts`)
- `router.use(authenticateToken)` then GET `/`, POST `/request`, POST `/accept/:id`, DELETE `/:id`.
- Mounted in `src/server.ts:44` as `app.use('/api/close-friends', closeFriendRoutes);`.
- **Pattern for the new `/locations` endpoint:** add `router.get('/locations', getCloseFriendLocations)` in this same file. No server.ts change required.

---

## 2. Presence System

**Schema** (`prisma/schema.prisma:182-196`)
- `Presence { id, userId, venueId, enteredAt, lastSeenAt, active }`
- `@@unique([userId, venueId, active])` — **this is load-bearing**. Two rows with `active=false` for the same `(user, venue)` collide, so stale rows are **deleted**, never flipped.
- Indexed on `(venueId, active)`.

**Heartbeat** (`src/controllers/presence.controller.ts:40-135`)
- `POST /api/presence/update` accepts `{ latitude, longitude }`.
- Loads every OPERATIONAL venue, picks nearest within `GEOFENCE_RADIUS_M = 50`, upserts `Presence`, deletes stale rows at other venues. Returns `{ currentVenue: { venueId, name, enteredAt } | null }`.
- Scale TODO already noted in comments: full venue scan per heartbeat.
- **`UserLocation` upsert can piggyback here cleanly** — we already receive lat/lng per heartbeat, there's already one DB write round-trip, adding a second upsert inside the same handler is trivial.

**Cleanup job** (`src/jobs/presence-cleanup.ts:1-30`)
- `startPresenceCleanupJob()` called from `server.ts:79` inside `app.listen` callback. 5-min `setInterval`.
- Deletes rows where `lastSeenAt < now - PRESENCE_GRACE_MIN` (15 min).
- **The comment at line 4-8 is a warning for Close Friends Map:** if we add a `UserLocation` table, we must NOT try to reuse the active/inactive pattern — the deletion strategy only works because `Presence` already has the `active` column in the unique index.

**Friends presence** (`src/controllers/presence.controller.ts:177-233`)
- `GET /api/presence/friends` already joins friendship → presence → venue and returns `{ venueId, name, latitude, longitude }` per venue.
- Filters via `lastSeenAt >= now - 15min`.
- **Grace window of 15 min is the existing presence staleness contract** — the Close Friends Map checklist item "staleness filter (exclude locations older than 30 min)" is at a different horizon. Pick one and document why, or inherit `PRESENCE_GRACE_MIN`.

**Constants** (`src/constants/presence.ts`)
- `GEOFENCE_RADIUS_M = 50`, `PRESENCE_GRACE_MIN = 15`.

---

## 3. iOS Close Friends View

**⚠️ `CLOSE_FRIENDS.md` / CLAUDE.md describe `ClosefriendsView` as a placeholder — this is out of date.** The view is fully wired (`WhatsTheMove/WhatsTheMove/ClosefriendsView.swift:1-264`).

- State: `closeFriends: [User]`, `closeFriendPresences: [FriendPresence]`, `cameraPosition: MapCameraPosition`.
- `loadAll()` (lines 128-157) fetches `/close-friends` + `/presence/friends` in parallel via `async let`, then **client-side joins** presences against the close-friend id set.
- Real `Map(position:)` with `Annotation` per close-friend presence using venue lat/lng (lines 49-69).
- Horizontal `CloseFriendBubble` row with "out now" green dot overlay (lines 109-120, 224-259).
- `.refreshable { await loadAll() }` wired.
- `recenterMap()` (lines 165-187) fits bounds to all pins + user location.

**Implication for Close Friends Map:** this is not a blank-slate rewrite. We will **extend** `ClosefriendsView`, not replace it. The new feature adds a second source of pins (arbitrary `UserLocation` regardless of venue). Decision to make: do pins merge into one layer or render as two visually distinct layers (at-venue vs. roaming)?

**Pin label rendering** (`ClosefriendsView.swift:205`): `CloseFriendPin` uses `firstName` from `FriendPresence.firstName`, which the presence endpoint does return. But `APICloseFriend` (used for the panel bubbles) does NOT carry `firstName` separately — `CloseFriendBubble` at line 252 hacks it out of `displayName.components(separatedBy: " ").first`. **If the new endpoint returns roaming (non-venue) friends, it must include `firstName` explicitly**, or we repeat that split-by-space hack.

---

## 4. EditProfileView (Location Sharing Toggle)

**File:** `WhatsTheMove/WhatsTheMove/EditProfileView.swift:1-186`.

- Current fields: `firstName`, `lastName`, `handle`, `age`, `college`.
- **Notably does NOT edit `industry` or `neighborhood` even though the `UpdateProfileRequest` + backend support them.** Any new profile toggle will join a form that's already incomplete for the existing schema.
- `save()` pattern (lines 142-179): `Task { try await APIClient.shared.updateProfile(...); await authManager.fetchCurrentUser(); dismiss() }`.
- State is seeded from `AuthenticationManager.shared.currentUser` in `init()`. **This means `UserProfile` needs a `locationSharingEnabled` field and `APIUser` needs to return it**, or the toggle won't round-trip.
- No confirmation dialog infrastructure — would need a `.confirmationDialog` or `.alert` for "are you sure?" when turning sharing OFF.

---

## 5. Potential Conflicts

### 5.1 CLAUDE.md drift
- CLAUDE.md says `User` has `highSchool` and `employer` (under "New data the schema/APIs need" § Phase 1 entry). **Actual schema has `industry` and `neighborhood`**, no `highSchool`/`employer`. The Phase 1 checklist even admits this obliquely, but other sections still reference the old names. Not a blocker for Close Friends Map, but worth fixing in the same PR to avoid future confusion.
- CLAUDE.md line in Phase 5 calls `CloseFriendsView` "a real MapKit Map with pins for close friends who are out" — correct. But the "Known gaps" section above still says "CloseFriendsView map is a placeholder". Contradiction. Close Friends Map PR should delete the stale "Known gaps" line.

### 5.2 Presence vs. location-sharing model semantics
- Existing `Presence` is **bar-bounded** (50m geofence to a known venue). Close Friends Map wants **arbitrary** lat/lng (at home, walking, in an Uber).
- Do NOT conflate them. Adding a nullable `venueId` to `Presence` would break the `@@unique([userId, venueId, active])` index (nulls in unique indexes are tricky in Postgres). Keep `UserLocation` as a separate model with its own `(userId)` unique constraint — 1:1 with user, upsert on write.

### 5.3 Close-friend pin identity
- `ClosefriendsView` currently keys annotations off `FriendPresence.id` which is `userId` via the extension (APIModels.swift:325). If the new roaming-location endpoint returns a different shape (e.g. `CloseFriendLocation { userId, latitude, longitude, updatedAt }`), we'll need a unified "display pin" type or `ForEach` over two arrays. Decide before coding.

### 5.4 Reciprocity gate
- Spec says sharing requires **mutual** enable + **mutual** close-friend status. The backend already validates "are we close friends" in every close-friend controller path. The reciprocity gate for sharing is a new concept — must be checked in `GET /close-friends/locations` per target user (filter to `they.locationSharingEnabled && me.locationSharingEnabled && closeFriendship.accepted`). Easy to forget one half.

### 5.5 Toggle-off tombstoning
- Checklist item "toggle off deletes data" is correct and non-trivial: turning the toggle off in `PUT /users/me` must also `DELETE FROM user_locations WHERE user_id = $1` in the same transaction. Otherwise a stale row lingers and reciprocity check is the only thing protecting it — defense-in-depth matters here because this is location data.

### 5.6 Staleness window mismatch
- Checklist says "exclude locations older than 30 min". Existing presence grace is 15 min. Two different freshness horizons is a UX smell. Recommend: reuse `PRESENCE_GRACE_MIN` (15 min) for symmetry, OR add `USER_LOCATION_STALE_MIN = 30` in `constants/` and document why it's longer.

### 5.7 LocationManager already has the heartbeat loop
- `LocationManager.swift` already runs a 60s foreground timer + significant-location-change monitor and hits `POST /presence/update` on every tick. **If the backend piggybacks `UserLocation` upsert on that endpoint, iOS needs zero new timer code.** This is the cleanest path — avoid building a second heartbeat.

### 5.8 `APICloseFriend` firstName gap
- See §3 above. If the new `/close-friends/locations` response needs to render a pin label, include `firstName` in the response — don't force iOS to split `displayName`.

---

## 6. Server Route Mounting

**File:** `src/server.ts:1-82`.

- Imports pattern: top of file, one `import X from './routes/x.routes'` per route file (lines 4-12).
- Mount pattern: `app.use('/api/<name>', xRoutes)` (lines 41-48).
- Authenticated routes apply `authenticateToken` inside the route file via `router.use(authenticateToken)` — no middleware to add at server.ts level.
- Background jobs called from inside `app.listen` callback (lines 76-82): `startPresenceCleanupJob()`, `startAffinityMatrixJob()`, `startBarProfileJob()`.
- **For Close Friends Map:** no new routes file needed — `/close-friends/locations` lives in existing `close-friend.routes.ts`. No new background job. **Zero edits to server.ts.**

---

## Risks & Recommendations

Ordered by severity. Address risks 1–3 before writing feature code.

1. **Do not extend `Presence` for location sharing.** Its `@@unique([userId, venueId, active])` constraint is load-bearing for the bar-check-in flow, and adding a nullable `venueId` would require ripping it out. Create a new `UserLocation` model with its own 1:1-to-user unique constraint.

2. **Piggyback the `UserLocation` upsert onto `POST /presence/update`.** iOS already sends a lat/lng heartbeat every 60s. Adding a second upsert inside the existing handler is ~5 lines, reuses the auth + validation already there, and avoids a second client-side heartbeat loop. Gate the upsert on the user's `locationSharingEnabled` flag so disabled users never write a row.

3. **Enforce reciprocity in `GET /close-friends/locations`, and also zero out `UserLocation` on toggle-off in `PUT /users/me`.** Belt and suspenders. The endpoint filter is your main line of defense; the delete-on-toggle-off is the insurance policy if the filter ever regresses. Both should land in the same PR.

4. **Reuse `PRESENCE_GRACE_MIN` (15 min) for staleness** unless there's a product reason for 30. Two freshness horizons will confuse users ("why is my friend's presence gone but their location still showing?"). If you keep 30 min, add a constant in `constants/presence.ts` and explain why in a comment.

5. **Extend `CloseFriendsView`, don't replace it.** The view is already wired with real data. The right move is: add a second data source (`closeFriendLocations: [CloseFriendLocation]`) alongside the existing `closeFriendPresences`, render both layers with visual distinction (e.g. venue pins = filled tmOrange, roaming pins = outlined), and let `recenterMap()` fit the union.

6. **Decide the "at-venue vs. roaming" dedupe policy up-front.** A close friend at a venue appears in BOTH `/presence/friends` and `/close-friends/locations`. Pick one for rendering and explicitly drop the other (recommended: prefer the venue pin for the "out now" affordance, drop the roaming pin for that user).

7. **Fix `APIUser` / `UserProfile` to carry `locationSharingEnabled`.** `AuthenticationManager.fetchCurrentUser()` → `APIUser.toUserProfile()` is the existing pipeline. Add the field end-to-end (schema migration → `/users/me` GET + PUT → `APIUser` → `UserProfile` → `EditProfileView` seed state) or the toggle state will silently fail to persist across launches.

8. **Return `firstName` separately in `/close-friends/locations`.** Don't inherit `APICloseFriend`'s concatenated `displayName` shape — the existing view already hacks around it. Break the pattern now.

9. **Add an `updatedAt` to `UserLocation` and surface it in the response.** The 30-min (or 15-min) staleness filter is a server-side gate, but the UI probably wants to show "5 min ago" or similar. Return `lastUpdatedAt` in the response so iOS doesn't have to guess.

10. **CLAUDE.md cleanup (non-blocking).** The stale "CloseFriendsView map is a placeholder" line in Known Gaps should be deleted in the same PR. And the "Phase 1" section's reference to `highSchool`/`employer` should be reconciled with the actual schema (`industry`/`neighborhood`). Small, but future-you will thank you.

11. **No tests exist in either project.** This is the broader risk the audit can't fix, but for a feature that ships location data to other users, at minimum write a manual test plan covering: (a) reciprocity enforcement both ways, (b) toggle-off deleting the row, (c) staleness cutoff, (d) the at-venue vs. roaming dedupe. Put it in the PR description.
