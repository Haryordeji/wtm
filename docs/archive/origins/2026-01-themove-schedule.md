**Phase 1: Project Setup**

| # | Task | Type |
|---|------|------|
| 1.1 | Express/TypeScript scaffolding, folder structure | BE |
| 1.2 | Environment config (.env, config loader) | BE |
| 1.3 | PostgreSQL connection + connection pool | BE |
| 1.4 | Redis client setup | BE |
| 1.5 | Core middleware (error handler, request logger) | BE |
| 1.6 | Xcode project setup, folder structure | FE |
| 1.7 | Networking layer (API client, base request handler) | FE |
| 1.8 | Environment config (API base URL, etc.) | FE |

---

**Phase 2: Reference Data**

| # | Task | Type | Depends On |
|---|------|------|------------|
| 2.1 | College table schema + migration | BE | 1.3 |
| 2.2 | Neighborhood table schema + migration | BE | 1.3 |
| 2.3 | Bar table schema + migration | BE | 1.3 |
| 2.4 | Seed script: colleges with caliber clusters | BE | 2.1 |
| 2.5 | Seed script: NYC neighborhoods | BE | 2.2 |
| 2.6 | Seed script: ~50 bars with house picks flagged | BE | 2.3 |
| 2.7 | `GET /colleges` endpoint | BE | 2.1 |
| 2.8 | `GET /neighborhoods` endpoint | BE | 2.2 |
| 2.9 | College dropdown data model + fetch | FE | 2.7 |

---

**Phase 3: Auth**

| # | Task | Type | Depends On |
|---|------|------|------------|
| 3.1 | User table schema + migration | BE | 2.1 |
| 3.2 | Password hashing utility (bcrypt) | BE | 1.2 |
| 3.3 | Session token generation + Redis storage | BE | 1.4 |
| 3.4 | Auth middleware (token validation) | BE | 3.3 |
| 3.5 | `POST /auth/register` endpoint | BE | 3.1, 3.2, 3.3 |
| 3.6 | `POST /auth/login` endpoint | BE | 3.1, 3.2, 3.3 |
| 3.7 | `POST /auth/logout` endpoint | BE | 3.4 |
| 3.8 | Keychain wrapper for token storage | FE | 1.7 |
| 3.9 | Registration screen UI | FE | 1.6 |
| 3.10 | Registration API integration | FE | 3.5, 3.8, 2.9 |
| 3.11 | Login screen UI | FE | 1.6 |
| 3.12 | Login API integration | FE | 3.6, 3.8 |
| 3.13 | Auth state manager (logged in/out routing) | FE | 3.8 |

---

**Phase 4: User Profile**

| # | Task | Type | Depends On |
|---|------|------|------------|
| 4.1 | `GET /users/me` endpoint | BE | 3.4 |
| 4.2 | `PATCH /users/me` endpoint (display name, photo) | BE | 3.4 |
| 4.3 | `GET /users/search?username=` endpoint | BE | 3.4 |
| 4.4 | S3 integration for profile photo upload | BE | 1.2 |
| 4.5 | Profile photo upload endpoint | BE | 4.4 |
| 4.6 | User model (local) | FE | 4.1 |
| 4.7 | Profile screen UI | FE | 4.6 |
| 4.8 | Profile fetch + update integration | FE | 4.1, 4.2 |
| 4.9 | Photo picker + upload integration | FE | 4.5 |
| 4.10 | Username search screen UI | FE | 1.6 |
| 4.11 | Username search API integration | FE | 4.3 |

---

**Phase 5: Social Graph**

| # | Task | Type | Depends On |
|---|------|------|------------|
| 5.1 | Friendship table schema + migration | BE | 3.1 |
| 5.2 | `POST /friends/request` endpoint | BE | 5.1, 3.4 |
| 5.3 | `POST /friends/accept` endpoint | BE | 5.1, 3.4 |
| 5.4 | `POST /friends/decline` endpoint | BE | 5.1, 3.4 |
| 5.5 | `GET /friends` endpoint (list friends) | BE | 5.1, 3.4 |
| 5.6 | `GET /friends/requests` endpoint (pending) | BE | 5.1, 3.4 |
| 5.7 | `DELETE /friends/:id` endpoint | BE | 5.1, 3.4 |
| 5.8 | `PATCH /friends/:id/close` toggle endpoint | BE | 5.1, 3.4 |
| 5.9 | Mutual computation helper function | BE | 5.1 |
| 5.10 | Friends list screen UI | FE | 1.6 |
| 5.11 | Friends list API integration | FE | 5.5 |
| 5.12 | Pending requests screen UI | FE | 1.6 |
| 5.13 | Pending requests API integration | FE | 5.6 |
| 5.14 | Send request flow (from search results) | FE | 5.2, 4.11 |
| 5.15 | Accept/decline request actions | FE | 5.3, 5.4 |
| 5.16 | Remove friend action | FE | 5.7 |
| 5.17 | Close friend toggle UI + integration | FE | 5.8 |

---

**Phase 6: Location Permissions**

| # | Task | Type | Depends On |
|---|------|------|------------|
| 6.1 | CLLocationManager wrapper | FE | 1.6 |
| 6.2 | Permission state checker (always + precise) | FE | 6.1 |
| 6.3 | Pre-prompt explainer screen UI | FE | 1.6 |
| 6.4 | Permission request flow (WhenInUse → Always) | FE | 6.1, 6.3 |
| 6.5 | "Enable Always Location" gate screen | FE | 6.2 |
| 6.6 | "Enable Precise Location" gate screen | FE | 6.2 |
| 6.7 | Settings deep-link helper | FE | 1.6 |
| 6.8 | Permission gate state machine (blocks main app) | FE | 6.2, 6.5, 6.6 |

---

**Phase 7: Presence System**

| # | Task | Type | Depends On |
|---|------|------|------------|
| 7.1 | Redis presence schema (user→bar, bar→users, timestamps) | BE | 1.4 |
| 7.2 | Proximity validation helper (haversine) | BE | 2.3 |
| 7.3 | `POST /check-in` endpoint | BE | 7.1, 7.2, 3.4 |
| 7.4 | Check-in cooldown logic | BE | 7.1 |
| 7.5 | `POST /checkout` endpoint (optional) | BE | 7.1, 3.4 |
| 7.6 | `GET /geofence-seed` endpoint (closest 20 bars) | BE | 2.3, 7.2, 3.4 |
| 7.7 | Geofence region manager (register/unregister) | FE | 6.1 |
| 7.8 | Fetch geofence seed + register bar regions | FE | 7.6, 7.7 |
| 7.9 | Region entry handler (didEnterRegion) | FE | 7.7 |
| 7.10 | Background location fix on region entry | FE | 6.1, 7.9 |
| 7.11 | Check-in API call from background | FE | 7.3, 7.10 |
| 7.12 | Region exit handler + optional checkout | FE | 7.5, 7.7 |
| 7.13 | Geofence refresh on app foreground | FE | 7.8 |

---

**Phase 8: Recommendations**

| # | Task | Type | Depends On |
|---|------|------|------------|
| 8.1 | Get friends list for user (helper) | BE | 5.1 |
| 8.2 | Get mutuals list for user (uses 5.9) | BE | 5.9 |
| 8.3 | Get caliber peers at bars (helper) | BE | 7.1, 3.1 |
| 8.4 | Traveling party filter logic | BE | 7.1 |
| 8.5 | Age boost calculation | BE | 7.1, 3.1 |
| 8.6 | Bar scoring function | BE | 8.1, 8.2, 8.3, 8.4, 8.5 |
| 8.7 | Geographic radius filter | BE | 7.2 |
| 8.8 | House pick fallback logic | BE | 2.3 |
| 8.9 | `GET /recommendations` endpoint | BE | 8.6, 8.7, 8.8, 3.4 |
| 8.10 | Recommendation model (local) | FE | 8.9 |
| 8.11 | Home screen UI (4 bar cards) | FE | 1.6 |
| 8.12 | Fetch recommendations on app open | FE | 8.9, 6.1 |
| 8.13 | Pull-to-refresh flow | FE | 8.12 |
| 8.14 | Stale indicator UI + refresh prompt | FE | 8.11 |

---

**Phase 9: Polish & Hardening**

| # | Task | Type | Depends On |
|---|------|------|------------|
| 9.1 | Tunable parameters config (Section 12 values) | BE | All BE |
| 9.2 | Input validation (express-validator or zod) | BE | All BE |
| 9.3 | Rate limiting middleware | BE | 1.5 |
| 9.4 | Structured logging | BE | 1.5 |
| 9.5 | Error state handling (network failures) | FE | All FE |
| 9.6 | Loading states across screens | FE | All FE |
| 9.7 | Empty states (no friends, etc.) | FE | All FE |
| 9.8 | End-to-end testing pass | Both | All |
