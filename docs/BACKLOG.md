# Backlog

Prioritized next actions, loaded into every session. The top unblocked item is next. Keep each entry to a few lines. Add new items where they rank, and close finished ones (move them to PROGRESS.md).

Format: `ID` title (size S/M/L). Why. **Done when:** ... **Status:** open | blocked (on what) | in progress.

## P1: Founder decisions (blocked)

- `B-21` Venue data for launch (M). OpenStreetMap plus Foursquare's open categories (D-029) is free but half the places still have no hours, and Foursquare's release is from February 2025. **Done when:** the founder keeps this, adds a paid source for hours and freshness (Google Places or Foursquare's API, metered), or hand-curates the launch neighborhoods. **Status:** blocked on the founder.
- `B-22` Hosting and a domain (M). The vote link, share links and a privacy policy need a public server. **Done when:** a host and domain are chosen and paid for by the founder, and the API runs there with production config. **Status:** blocked on the founder.
- `B-23` Apple Developer account (S for us). Needed for TestFlight, push notifications, Sign in with Apple and universal links. **Status:** blocked on the founder.
- `B-24` Account security (M). No phone verification and no password reset, and sign-up's `PHONE_EXISTS` reveals that a number has an account. Free sign-ups also mean three throwaway accounts can make any place tag public (the 3-person floor, D-027). **Done when:** the founder picks SMS codes (a paid provider) and/or Sign in with Apple, it's built, sign-up no longer reveals existing accounts, and sign-in has "Forgot password?". **Status:** blocked on the founder.
- `B-25` Launch neighborhoods and the first group (S). Density matters more than coverage. **Status:** blocked on the founder.

## P2: Product and engineering (unblocked)

- `B-27` House picks for new users (M). A brand-new account gets reasons on 60 to 90% of picks (`npm run eval`, end of 2026-12-19), weakest at 3am and where most places are plain bars. **Done when:** a small curated list per launch neighborhood feeds a "WTM pick" reason, and `npm run eval` shows above 80% at every time for a new account. Needs the founder's taste, or B-21.
- `B-46` Reasons with a vibe chip that isn't your taste (M). Pick a chip outside your vibes and many picks say nothing about why that one. A crowd reason now covers places people into that vibe love (Fri 10pm: `demo_you` Wine 10 to 20%, Dancing 20 to 50%; `demo_new` Dancing 0 to 30%), but most wine bars have no ratings at all (13 of 86 in the demo world), so the rest needs to know more about each place: hours, what it's like, house picks. **Done when:** every vibe row in `npm run eval` shows a reason on at least 70% where the list has 10 places, with no filler. **Status:** blocked on B-21 or B-27.
- `B-45` The map's first view on the picks within a walk (S). It frames all ten, so one far pick (Williamsburg from the East Village) zooms it out until the nearby pins overlap and #1's pin covers others (UX sixth pass). Far picks are a swipe away, and swiping to one now zooms out to show it. **Done when:** the first view frames the picks within about 20 minutes' walk (all ten when fewer than three are), checked in screenshots in a dense and a sparse area.
- `B-29` Map pins for VoiceOver (S). Pins say only the place's name: not their number (the cards' "6 ·") or friends. MapKit's markers take no accessibility label, so it needs numbered titles or custom pins. **Done when:** pins say their number, and a VoiceOver run reaches every card and pin in order (B-39's last check).
- `B-30` Push notifications for votes and plans (M). Needs B-23.
- `B-31` Invite links, username share links and a link preview for the vote page (M). Needs B-22.
- `B-32` Privacy policy and terms linked from Settings and the vote page (S). Needs B-22.

## P3: When measurements say so

- `B-33` Precompute per-venue aggregates (popularity, fans' vibes, co-engagement) when recommendation p95 passes 300 ms or venues pass 10,000.
- `B-34` Split the engine into gather and rank stages when a second candidate source arrives (events, a paid feed).
- `B-37` Refresh Foursquare matches when a newer open release is reachable (S). The one used is from February 2025. Steps in `prisma/foursquare/README.md`.
- `B-35` Install the iOS 26.5 simulator runtime (S). Lets the project build by scheme and compile the asset catalog again, which an app icon needs: there's none yet, and App Store Connect rejects uploads without one (the icon itself is a brand call for the founder). The founder's machine.
- `B-17` Deterministic checks (S). A `verify` script or hooks running tsc, tests and the iOS build. `npx tsc --noEmit` checks only `src/`, so the seed, the data build and `scripts/` aren't type-checked by it (they pass when checked directly). **Status:** waiting for the founder's OK.
- `B-41` Timestamps with time zone (S). Columns are `timestamp without time zone` and the database runs on New York time. Prisma writes UTC, so the app is consistent, but raw SQL using `now()` is 5 hours off. **Done when:** before any raw SQL or reporting relies on them, the columns are `timestamptz` (a migration) or the convention is documented in ARCHITECTURE.
