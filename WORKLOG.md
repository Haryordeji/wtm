# Worklog

Running log of work on the recommendation engine integration. Newest entries on top.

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
