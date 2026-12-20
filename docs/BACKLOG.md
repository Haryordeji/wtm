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
- `B-46` Reasons with a vibe chip that isn't your taste (M). Pick a chip outside your vibes and many picks say nothing about why that one (Fri 10pm: `demo_you` Wine 10%, `demo_new` Dancing 0%). A tagged place now says "Popular with people into wine" when at least 3 people into wine vouch for it, net of mehs, but in the demo world that's rare: most places have no ratings at all (13 of 86 wine bars). The rest needs more about each place: hours, what it's like, house picks. **Done when:** every vibe row in `npm run eval` shows a reason on at least 70% where the list has 10 places, with no filler. **Status:** blocked on B-21 or B-27.
- `B-47` Map pins in rank order for VoiceOver (M). Every pick in view now shows its number: its pin, or a numbered disc where pins crowd (D-038). VoiceOver still hears a pin as two stops in map order ("Brooklyn Ice House", "1", then "Sunny's", "4"), every pick's name again among the map's labels (the selected one twice when its name shows), then the discs ("5, San Pedro Inn"). The cards, which it reaches first, hold all ten in rank order. Custom pins for all ten would read in order, at the cost of the system marker's look and title placement. **Done when:** each pick on the map reads once, "1, Brooklyn Ice House", in rank order (`-wtmAXDump`). **Status:** open; worth it once real use shows VoiceOver users on the map.
- `B-51` Check-in answers by surface (S). In the evening the map's bar shows tonight's plan before last night's check-in (D-042), so someone who opens the map only in the evenings may not see a check-in until that night ends. **Done when:** `npm run quality` reports, per week, plans whose night ended, how many got a rating within 36 hours, and from where (the map's sheet, the list's card, a reminder tap: a reminder surface is new), so the order can be judged on real use. **Status:** open.
- `B-52` The map on small phones at accessibility sizes (S). On an iPhone SE at AX1 and up with a bar, the open map is 65.5 points tall: the bar cuts the selected balloon (D-037), and two discs stack under the selected pin's point with nowhere free within reach (QA thirteenth pass). Moving the area control into the navigation bar on the map would give about 56 points (UX thirteenth pass), and framing to the walk again there would stop a 40-minute pick from squeezing the rest. **Done when:** at those sizes the selected balloon shows whole and every pick's number can be seen (the area control in the navigation bar, smaller map cards, or the bar folded into them), or Tonight offers the list, checked on an SE from AX1 to AX5. **Status:** open.
- `B-30` Push notifications for votes and plans (M). Needs B-23.
- `B-31` Invite links, username share links and a link preview for the vote page (M). Needs B-22.
- `B-32` Privacy policy and terms linked from Settings and the vote page (S). Needs B-22.

## P3: When measurements say so

- `B-33` Precompute per-venue aggregates (popularity, fans' vibes, co-engagement) when recommendation p95 passes 300 ms or venues pass 10,000.
- `B-34` Split the engine into gather and rank stages when a second candidate source arrives (events, a paid feed).
- `B-37` Refresh Foursquare matches when a newer open release is reachable (S). The one used is from February 2025. Steps in `prisma/foursquare/README.md`.
- `B-35` Install the iOS 26.5 simulator runtime (S). Lets the project build by scheme and compile the asset catalog again, which an app icon needs: there's none yet, and App Store Connect rejects uploads without one (the icon itself is a brand call for the founder). The founder's machine.
- `B-50` Distances that cross water (S). Walks are a straight line times 1.3, so a place across a river or the Narrows with no walkable bridge looks closer than it is. Before D-040, Bay Ridge's list near you had a Staten Island bar at #7; the reach factor pushes such places down, but doesn't know they're unreachable. **Done when:** near you, places across water count the walk by the nearest bridge or leave the list, once a list shows one again (eval's area section, or a report).
- `B-17` Deterministic checks (S). A `verify` script or hooks running tsc, tests and the iOS build. `npx tsc --noEmit` checks only `src/`, so the seed, the data build and `scripts/` aren't type-checked by it (they pass when checked directly). **Status:** waiting for the founder's OK.
