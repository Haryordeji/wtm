# Current state

What's true right now. Loaded into every session through CLAUDE.md, so keep it short and current. Update it whenever something starts or stops working. Mark each claim as verified (and how) or unverified.

Last verified: 2026-12-18.

## Snapshot

- Last product code change: 2026-04-12 (commit `837091c`). Idle for about 8 months since.
- Git: `main`, tracking `origin/main` (GitHub). There are no tests, linters, formatters, CI or hosting config.
- Not deployed anywhere the repo shows. iOS calls `http://localhost:3000/api`, hardcoded.
- Unknown: whether WTM was ever on a real device or TestFlight, or used by anyone besides test accounts.

## Checks run on 2026-12-18

- Backend `npx tsc --noEmit`: passes.
- `npx prisma validate`: schema valid.
- iOS build by target for the simulator: `BUILD SUCCEEDED`. The only warning is the old one: LocationManager captures self in a Sendable closure. Building by `-scheme` fails on this Mac: Xcode 26.6 says "iOS 26.5 is not installed".
- Simulator (iPhone 17, iOS 26.2): the app launches to the login screen. Light and dark mode look right on that screen. At the largest accessibility text size, the login content runs off the bottom and cuts off "Sign up" (scrolling not checked).
- Local backend: can't run right now. Postgres is up, but the `whatsthemove` database doesn't exist, and the venue seed `bars.csv` (gitignored) isn't on disk. So no screen past login has been seen this session.

## What's built (verified in code; behavior last tested in April per docs/archive/WORKLOG.md)

- Phone + password sign-up and login, JWT in Keychain, logout on 401.
- Profile edit; 4-step profile completion (demographics, 10 preference questions, up to 5 favorite bars).
- Friends: search, QR add, request / accept / decline / remove. Close friends: same lifecycle; requires friendship first.
- For You: scoring engine (social 60 / crowd 30 / barfit 10), map with tier pins, ranked cards, bar detail sheet, degraded-state banners.
- Automatic venue presence: heartbeat, 50 m geofence, 15 min grace, cleanup job.
- Close friends map: mutual opt-in sharing, location written only while sharing, deleted on opt-out (`user.controller.ts`), 30 min staleness, 30 s polling.
- Batch jobs (affinity matrices, bar profiles) run in process on boot and every 24 h.

## Known issues (verified in code on 2026-12-18 unless noted)

Security and privacy:
1. Register logs the full request body, including the plaintext password (`auth.controller.ts:13`).
2. `GET /api/presence/venue/:venueId` shows handle and first name of everyone at any venue to any logged-in user. There's no relationship check, and iOS doesn't use it.
3. No opt-out from automatic venue presence was found. Friends see which bar you're at whenever the app has location.
4. Always location permission is requested on first launch of the main tab (`LocationManager.requestPermission`).
5. No phone verification, no login rate limiting, and CORS is open to all origins.
6. `/api/debug/*` is disabled only when `NODE_ENV=production`. Elsewhere, any logged-in user can read another user's scores with `?userId=`.
7. `GET /users/:userId` returns age, college, industry and neighborhood of any user. Search returns age and college.

Bugs:
8. QR scan of someone you already have a relationship with: `GET /users/:userId` omits friendshipId and closeFriendshipId, so the card's buttons silently do nothing (`QRCodeSheet.swift:72`).
9. User search fires an unstructured Task on every keystroke, with no debounce or cancellation, so results can arrive out of order (`UserSearchView.swift:33`).
10. `User.id = UUID()` is generated client-side, so list identity changes on every reload (`Models.swift:101`). Harmless today.
11. Sign-up accepts age 18+, but US bars are 21+ and the age buckets start at 21.

Design and accessibility:
12. Brand orange `#F29940` (`Color.tmOrange`) has 2.2:1 contrast with white. That fails WCAG AA for orange text on white and for white text on orange. Black on orange is 9.4:1.
13. The iOS code has no accessibility modifiers at all. There are hardcoded `Color.white` / `Color.gray` / cream backgrounds, so dark mode beyond the login screen is unverified.

Hygiene:
14. Tracked files that shouldn't be: `.DS_Store` and Xcode `xcuserdata`. There are two identical backend READMEs linking to an `API_SPEC.md` that doesn't exist, and a stray empty `wtm-backend/package-lock.json`.
15. The legacy random recommendations path (`?legacy=true`) and the `matchPercentage` field are still in the API.
16. The old CLAUDE.md (git `837091c`) had drifted: iOS 17 target (actually 18.5), highSchool/employer fields (actually industry/neighborhood), close friends map "placeholder" (built), toggle-off "doesn't delete location" (it does), migration dates "clock skew" (they're correct). `docs/ARCHITECTURE.md` is the corrected reference.

## Unverified

- Real-device behavior: battery cost of the heartbeat, accuracy of the 50 m geofence, background check-ins.
- How every screen past login looks and behaves today.
- Whether test data from April (seed users, presences) still exists anywhere. The local DB is gone.
