# Backlog

Prioritized next actions, loaded into every session. The top unblocked item is next. Keep each entry to a few lines. Add new items where they rank, and close finished ones (move them to PROGRESS.md).

Format: `ID` title (size S/M/L). Why. **Done when:** ... **Status:** open | blocked (on what) | in progress.

## P0: Finish the polish pass (M3)

- `B-20` Second review pass (M). **Done when:** ux-critic and qa-reviewer pass the rebuilt app with no must-fix findings, including the "built" items in `docs/reviews/2026-12-19-ux-review.md` (plan switching, the check-in tap, hiding a place, a new vote's Done). **Status:** in progress (both reviews running).
- `B-36` Tonight by time of day (S). During the day, Tonight hides bars opening more than 3 hours later, so at 11am most picks have unknown hours; after 4am (when NYC bars must stop serving) it still lists unknown-hours places. **Done when:** before 5pm, places opening later tonight are kept with "Opens 5pm"; from 4am to 8am, Tonight says bars are closed and offers tomorrow's picks; `npm run eval` gains 11am and 4am rows.

## P1: Founder decisions (blocked)

- `B-21` Venue data for launch (M). OpenStreetMap plus Foursquare's open categories (D-029) is free but half the places still have no hours, and Foursquare's release is from February 2025. **Done when:** the founder keeps this, adds a paid source for hours and freshness (Google Places or Foursquare's API, metered), or hand-curates the launch neighborhoods. **Status:** blocked on the founder.
- `B-22` Hosting and a domain (M). The vote link, share links and a privacy policy need a public server. **Done when:** a host and domain are chosen and paid for by the founder, and the API runs there with production config. **Status:** blocked on the founder.
- `B-23` Apple Developer account (S for us). Needed for TestFlight, push notifications, Sign in with Apple and universal links. **Status:** blocked on the founder.
- `B-24` Account security (M). No phone verification and no password reset, and sign-up's `PHONE_EXISTS` reveals that a number has an account. **Done when:** the founder picks SMS codes (a paid provider) and/or Sign in with Apple, it's built, and sign-up no longer reveals existing accounts. **Status:** blocked on the founder.
- `B-25` Launch neighborhoods and the first group (S). Density matters more than coverage. **Status:** blocked on the founder.

## P2: Product and engineering (unblocked)

- `B-26` Enforce one commitment per night on the server (S). D-026 is enforced in the app only. **Done when:** joining a plan while you hold another releases the old one in the same transaction, with a test.
- `B-27` House picks for new users (M). A brand-new account now gets reasons on 50 to 90% of picks (D-029), weakest late at night and where most places are plain bars. **Done when:** a small curated list per launch neighborhood feeds a "WTM pick" reason, and `npm run eval` shows above 80% at every time for a new account. Needs the founder's taste, or B-21.
- `B-28` Log what the engine served (M). Impressions record what was shown, not what was ranked or why. **Done when:** each recommendation request stores mode, area or vibe, the ranked venue ids and reason kinds (never coordinates), joined to events by `requestId`. Before TestFlight.
- `B-29` Map pins name friends to VoiceOver (S). Only the selected card does today.
- `B-30` Push notifications for votes and plans (M). Needs B-23.
- `B-31` Invite links, username share links and a link preview for the vote page (M). Needs B-22.
- `B-32` Privacy policy and terms linked from Settings and the vote page (S). Needs B-22.

## P3: When measurements say so

- `B-33` Precompute per-venue aggregates (popularity, fans' vibes, co-engagement) when recommendation p95 passes 300 ms or venues pass 10,000.
- `B-34` Split the engine into gather and rank stages when a second candidate source arrives (events, a paid feed).
- `B-37` Refresh Foursquare matches when a newer open release is reachable (S). The one used is from February 2025. Steps in `prisma/foursquare/README.md`.
- `B-35` Install the iOS 26.5 simulator runtime (S). Lets the project build by scheme and use the asset catalog again. The founder's machine.
- `B-17` Deterministic checks (S). A `verify` script or hooks running tsc, tests and the iOS build. **Status:** waiting for the founder's OK.
