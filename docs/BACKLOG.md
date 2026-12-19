# Backlog

Prioritized next actions, loaded into every session. The top unblocked item is next. Keep each entry to a few lines. Add new items where they rank, and close finished ones (move them to PROGRESS.md).

Format: `ID` title (size S/M/L). Why. **Done when:** ... **Status:** open | blocked (on what) | in progress.

## P0: Finish the polish pass (M3)

- `B-44` Fourth review pass (S). The third pass found no must-fix items (B-20 closed), but its fixes (concurrency, served-list privacy, plans changed, undo, map controls) haven't been reviewed independently. **Done when:** ux-critic and qa-reviewer find no must-fix in them. **Status:** in progress.
- `B-39` Overlapping map pins stay tappable (S). The map's area and vibe controls and its card at accessibility sizes are done (D-033), but nearby pins still overlap at the default zoom (UX review, third pass). **Done when:** each pin in a tight group can be selected (spread or clustered) and VoiceOver reaches each one. **Status:** open.
- `B-42` UX nits from the third review (S). Vibe chips go stale after changing area (the server omits `availableVibes` while a vibe is selected); the list dims during pull to refresh; the venue page has plain walk styling, no title, a map you can't tap, and "Opens at 11am" next to "Closed tonight"; rating tags aren't prefilled; check-in tag failures are silent; the list isn't numbered like the map; the map's user-location dot. **Done when:** each is fixed or recorded as won't fix. **Status:** open.

## P1: Founder decisions (blocked)

- `B-21` Venue data for launch (M). OpenStreetMap plus Foursquare's open categories (D-029) is free but half the places still have no hours, and Foursquare's release is from February 2025. **Done when:** the founder keeps this, adds a paid source for hours and freshness (Google Places or Foursquare's API, metered), or hand-curates the launch neighborhoods. **Status:** blocked on the founder.
- `B-22` Hosting and a domain (M). The vote link, share links and a privacy policy need a public server. **Done when:** a host and domain are chosen and paid for by the founder, and the API runs there with production config. **Status:** blocked on the founder.
- `B-23` Apple Developer account (S for us). Needed for TestFlight, push notifications, Sign in with Apple and universal links. **Status:** blocked on the founder.
- `B-24` Account security (M). No phone verification and no password reset, and sign-up's `PHONE_EXISTS` reveals that a number has an account. Free sign-ups also mean three throwaway accounts can make any place tag public (the 3-person floor, D-027). **Done when:** the founder picks SMS codes (a paid provider) and/or Sign in with Apple, it's built, sign-up no longer reveals existing accounts, and sign-in has "Forgot password?". **Status:** blocked on the founder.
- `B-25` Launch neighborhoods and the first group (S). Density matters more than coverage. **Status:** blocked on the founder.

## P2: Product and engineering (unblocked)

- `B-27` House picks for new users (M). A brand-new account now gets reasons on 50 to 90% of picks (D-029), weakest late at night and where most places are plain bars. **Done when:** a small curated list per launch neighborhood feeds a "WTM pick" reason, and `npm run eval` shows above 80% at every time for a new account. Needs the founder's taste, or B-21.
- `B-40` Group vote options within a short walk (S). Options came back 26 and 27 minutes' walk from the meeting point (group search reaches 1.8 km, then 3.5 km). **Done when:** a check over the launch areas shows how far options land, and either they stay within about 15 minutes unless the area is sparse, or the reason they don't is recorded.
- `B-29` Map pins name friends to VoiceOver (S). Only the selected card does today.
- `B-30` Push notifications for votes and plans (M). Needs B-23.
- `B-31` Invite links, username share links and a link preview for the vote page (M). Needs B-22.
- `B-32` Privacy policy and terms linked from Settings and the vote page (S). Needs B-22.

## P3: When measurements say so

- `B-33` Precompute per-venue aggregates (popularity, fans' vibes, co-engagement) when recommendation p95 passes 300 ms or venues pass 10,000.
- `B-34` Split the engine into gather and rank stages when a second candidate source arrives (events, a paid feed).
- `B-37` Refresh Foursquare matches when a newer open release is reachable (S). The one used is from February 2025. Steps in `prisma/foursquare/README.md`.
- `B-35` Install the iOS 26.5 simulator runtime (S). Lets the project build by scheme and use the asset catalog again. The founder's machine.
- `B-17` Deterministic checks (S). A `verify` script or hooks running tsc, tests and the iOS build. `npx tsc --noEmit` checks only `src/`, so the seed, the data build and `scripts/` aren't type-checked by it (they pass when checked directly). **Status:** waiting for the founder's OK.
- `B-41` Timestamps with time zone (S). Columns are `timestamp without time zone` and the database runs on New York time. Prisma writes UTC, so the app is consistent, but raw SQL using `now()` is 5 hours off. **Done when:** before any raw SQL or reporting relies on them, the columns are `timestamptz` (a migration) or the convention is documented in ARCHITECTURE.
- `B-43` Venue build checks (S). Second QA review, N9: check each opening interval for plausibility, not just the day's total, and keep names in non-Latin scripts from merging distinct places within 50 m. No case in today's data. **Done when:** both are handled in `prisma/build-venue-data.ts`, with a test case each.
