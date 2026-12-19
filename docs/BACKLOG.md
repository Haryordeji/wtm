# Backlog

Prioritized next actions, loaded into every session. The top unblocked item is next. Keep each entry to a few lines. Add new items where they rank, and close finished ones (move them to PROGRESS.md).

Format: `ID` title (size S/M/L). Why. **Done when:** ... **Status:** open | blocked (on what) | in progress.

## P0: Make it runnable and stop the leaks

- `B-01` Restore local dev environment (M). Nothing past the login screen can be verified until this is done. **Done when:** `whatsthemove` DB created and migrated; venues seeded; 3+ test accounts with friendships, close friends and presences; `npm run dev` answers `/health`; the app in the simulator logs in and shows For You. **Status:** blocked. The founder needs to supply `bars.csv`, or pick one of: (a) re-export from Google Places, which needs an API key and costs money, or (b) a small hand-made dev fixture of venues.
- `B-02` Stop logging the register body (S). It logs plaintext passwords. **Done when:** `auth.controller.ts` logs no request bodies; grep finds no body or token logging; tsc passes. **Status:** open.
- `B-03` Close the venue-presence leak (S). Any user can see who's at any bar. **Done when:** `GET /presence/venue/:venueId` is removed (iOS doesn't use it) or limited to friends; a curl as a non-friend gets nothing; recorded in DECISIONS.md. **Status:** open.
- `B-04` First product review (M). Needs B-01. Run `/product-review` on the running app. **Done when:** report in `docs/reviews/`, and the top findings are ranked into this backlog. **Status:** blocked on B-01.

## P1: Direction (needs the founder)

- `B-05` Pick the wedge (M). The engine needs friends out at the same time, so who are the first 20-50 users and what job does WTM do for them? Run `/product-discovery`. **Done when:** the founder accepts a decision in DECISIONS.md, and ROADMAP.md is updated. **Status:** open, needs founder input (see the open questions in PRODUCT.md).
- `B-06` Presence visibility controls (M). Venue presence is automatic with no opt-out. **Done when:** a decision on default visibility and an "invisible" option, then built and verified. **Status:** needs founder decision.
- `B-07` Location permission flow (M). Ask for When In Use in context first, and Always only when a feature needs it, with an explanation. **Done when:** a fresh install never sees an Always prompt before seeing value, verified in the simulator. **Status:** open, after B-06.

## P2: Quality

- `B-08` QR scan actions for existing relationships (S). Return friendshipId and closeFriendshipId from `GET /users/:userId`. **Done when:** every relationship state works from a QR scan, verified by curl and in the simulator.
- `B-09` Configurable API base URL (S). Debug vs Release, plus a way to test on a device. **Done when:** no hardcoded localhost in Release.
- `B-10` Accessibility and visual pass (M), after B-04. Contrast of `tmOrange`, Dynamic Type overflow on login, VoiceOver labels, dark mode. **Done when:** ux-critic passes the core screens at default and largest text, light and dark.
- `B-11` First automated tests (M). Scoring, friend tiers and preference validation are pure logic where bugs stay silent. **Done when:** a test runner is chosen (recorded in DECISIONS.md), the core scoring paths are covered, and the run command is in CLAUDE.md.
- `B-12` Tighten other-user data and debug endpoints (S). Limit `/users/:userId` and search fields by relationship; make debug routes opt-in. **Done when:** a non-friend can't see age or college, and debug routes are off unless explicitly enabled.
- `B-13` Search debounce and cancellation (S). **Done when:** typing fast sends at most one request per pause, and stale results never overwrite newer ones.
- `B-14` Age minimum (S). 18 vs 21. **Status:** needs founder decision.

## P3: Hygiene

- `B-15` Untrack `.DS_Store` and `xcuserdata`, add them to `.gitignore`, merge the duplicate backend READMEs, remove the stray `wtm-backend/package-lock.json` (S).
- `B-16` Remove the legacy recommendations path and `matchPercentage` once confirmed unused (S).
- `B-17` Deterministic checks (S). Hooks or a `verify` script, as recommended on 2026-12-18. **Status:** waiting for the founder's OK.
