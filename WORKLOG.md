# Worklog

Running log of work on the recommendation engine integration. Newest entries on top.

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
