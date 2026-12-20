# Current state

What's true right now. Loaded into every session through CLAUDE.md, so keep it short and current. Mark each claim as verified (and how) or unverified.

Last verified: 2026-12-20.

## Snapshot

- WTM was rebuilt on 2026-12-19 around D-010: Tonight (picks with reasons), Group pick (three fair options, voted by link) and Friends (plans and friends' places). New backend engine and social graph, new iOS app (D-022).
- Git: branch `revival`, pushed to GitHub (`origin/revival`) on 2026-12-20, not merged. `main` is still the April baseline (`837091c`); its last 24 commits never reached `origin/main` and are on GitHub only inside `revival`'s history. The merged working branches `b36-tonight-ahead` and `chore/claude-code-setup` were deleted the same day.
- Not deployed. Everything runs on this Mac: Postgres database `whatsthemove`, API on localhost, the app in the iPhone 17 Pro simulator (iOS 26.2).
- No real users. All activity is the demo world from `npm run db:seed -- --demo` plus test accounts.

## Checks (2026-12-20, end of session)

- Backend: `npx tsc --noEmit` passes; `npm test` passes (105); `npm run smoke` passes (129) against a local server on `revival`'s code with every migration applied.
- Walks across the water (D-044): sides come from NYC City Planning's land. QA's sweeps against `d85bd32`: no waterfront point regressed where its rounding square is mostly one shore's land, and 63,839 grid points agree with a raster of that land; 4,436 of 4,602 near-you lists with no water involved are identical (the rest differ by a minute of rounding); 0 of 25,548 served walks differ from their distance's walk; `npm run eval` byte-identical before and after.
- From 2026-12-19, not rerun: simultaneous requests (tags and rating removal, plan creates, vote swaps), sign-in limits (D-032), timestamptz (D-041), location privacy in logs and stored votes (D-031, D-035), the phone's memory of skipped picks.
- iOS: target build succeeds with no warnings in app code. Building by `-scheme` still fails on this Mac (needs the iOS 26.5 runtime).
- Simulator screenshots, 2026-12-20 (an iPhone SE and a 17 Pro, light and dark, default to AX5, with planted plans and delayed bars, in the eighteenth to twentieth QA and UX passes): Tonight's map at every size, with "Show all" in the area row, "Show list" on a sliver, all 59 area names whole on an SE at AX1, map cards' reasons whole there ("Taste: outdoor drinks"), your dot and the selected balloon kept through far swipes, late bars and hides. 2026-12-19: every other screen.
- Offline engine report (`npm run eval`, fresh demo world, end of session): `demo_you` (5 friends) gets a reason on 90 to 100% of picks at every time tested and a friend's reason on 40 to 60%; `demo_new` (two vibes, nothing else) 60 to 80% (lowest at 3am and on Tuesday at 9pm). With a vibe chip that isn't the person's taste, reasons drop as low as 0 to 10% (`demo_new` Dancing 0%, `demo_you` Wine 10%; B-46). Group votes (`demo_you` and two friends, Friday 10pm, 59 areas): the farthest option is a median 10 minutes' walk and at most 16 (D-036). Top pick: near you at each area's center, #1 is a median 9 minutes' walk; browsing an area, 7, and browsing keeps 100% of picks in its borough (D-028).

## What works (verified as above)

- Sign up (21+, all errors at once) and sign in; token in the Keychain.
- Tonight: picks near you or in any neighborhood, with reasons, honest hours, walks that go over a bridge between boroughs (a place no walk reaches isn't a pick unless the night is decided, D-044), vibe chips shown only where there are places (and still for the area after picking one), a map of the top ten with a swipeable card per pin (overlapping pins are all reachable, B-39; it opens on the picks within a walk, with "Show all" for the rest (D-037), keeps its place when you come back from one, and zoomed in follows the cards; on the smallest maps the area row offers the list, and long area names have short forms there, D-045; over it, the most urgent of the plan, the check-in and the location notice in one bar, the check-in opening in a sheet, and a group vote button, D-042), Tonight reopening on list or map as last chosen, picks within reach near you (past a 20-minute walk they rank lower unless a friend is going, D-040), your plan pinned with its hours and directions, next-day check-ins, a prompt to add places you love when picks aren't personal yet, and Undo after hiding a pick (list and map; the pick goes back where it was). Before 4pm it plans the evening ahead and says so (D-030). Picks you keep skipping rotate out over the week, and the list holds still within a night (D-035).
- Venue: why it's a pick, friends who know it, who joined your plan, what people say (your own tags come back when you rate again, and go with your rating), hours ("Opens tomorrow" after midnight), save / rate / hide / report, "I'm going tonight" with a switch confirmation and a reminder offer, "Closed tonight" when it won't open again tonight. Its map opens Apple Maps and its name moves to the bar on scroll.
- Friends: requests, friend list, profiles, blocking, tonight's plans with hours and "I'm in", tonight's group votes, friends' places ranked for you.
- Group votes: three options fair to everyone, within a short walk of where the group meets (D-036), voting in the app or from a link with no app (`/p/:token`), swap, lock into the organizer's plan; members say "I'm in". If the organizer changes plans, the vote says so without naming the new place; once its night is over it reads as ended, with no directions. The winner is named in words. "Near me" meets in a neighborhood, never at your position.
- One commitment per night, enforced by the server, also under simultaneous requests (D-026).
- Measurement: each served list is kept with its reasons by rank, and actions carry the pick's rank (D-031); the app's impression, share and directions events now reach the server; undoing a hide removes its event; `npm run quality` reports what people did with the lists, then the next-day check-ins by week: nights ended, the share rated within 36 hours, and whether from the map's sheet, the list's card or a reminder tap (B-51).
- Privacy: location only in a rounded header, never stored or logged; served lists and events hold no places, and the memory of skipped picks stays on the phone (D-031, D-035); request logs keep no ids; friends-of-friends never named; blocks hide both ways; activity visibility setting (D-012, D-015). The app's privacy manifest declares what the server keeps and the one required-reason API it uses (UserDefaults).

## Known issues

- Venue data: 1,830 places from OpenStreetMap with kinds and closures from Foursquare's free open data (D-029). 924 have hours (late nights kept whole, D-034); the rest have none in either source. A third are still a plain "bar", and Foursquare's data is from February 2025.
- Reviews: twenty passes (QA, UX, architecture; `docs/reviews/`). Open from the twentieth: B-55 (an SE at accessibility sizes with a two-line plan bar gets a sliver of map without your dot), B-56 (after a hide on an SE, your dot can end up under Undo for its 10 seconds), and two nits left by choice (two taste wordings in one strip of cards; 13 water points by the Harlem River and Roosevelt Island that take the farther shore). The fixes from the twentieth haven't had a UX pass.
- Walks: New Jersey isn't in the outlines, so from Hoboken a Manhattan bar is a straight-line walk across the Hudson (B-54). Governors Island counts as Manhattan; ferries and transit don't count (D-044).
- Reasons with a vibe chip that isn't your taste are thin where few people have rated those places (most wine bars have no ratings): many picks in that list say nothing about why that one (B-46, needs B-21 or B-27).
- No app icon: the asset catalog can't compile on this Mac until the iOS 26.5 runtime is installed (B-35), and App Store Connect rejects uploads without one.
- Sign-in: someone guessing from many addresses can lock an owner out for up to an hour (D-032). No password reset and no phone verification (founder decision on SMS or Sign in with Apple, B-24).
- The memory of skipped picks is per phone: signing out or a new phone starts it fresh (D-035).
- `npm run smoke` uses the demo world's plans up (one commitment per night) and leaves a rating, tags and a plan as `demo_you`, so reseed with `npm run db:seed -- --demo` before screenshots or `npm run eval` comparisons. It also needs a world seeded the same day: on an older one, whose plans for tonight have ended, it fails "circle has tonight plans".
- The vote link, share links and a privacy policy need hosting.

## Unverified

- Anything on a real device: location accuracy, notification delivery and taps, performance, battery.
- Not tapped through in the simulator (no way to tap or drag from here): "Show all" and "Show list" in the area row, the map bar's Rate and Directions, the check-in sheet's buttons, the map's group vote button, quick swipes through the map's cards, Undo on the map, pull to refresh, the map's "Couldn't refresh" state; the check-in notification tap; the switch, leave, lock, cancel and hide confirmations; Undo and "Show again"; the venue map opening Apple Maps; a check-in tag save failing. They build, and the API behind each was exercised with curl and smoke. Debug launch arguments reached the states for screenshots.
- A VoiceOver run end to end (gestures, focus, announcements), Voice Control and the large content viewer. What VoiceOver can reach (labels, traits, values, actions) was read on every main screen with `-wtmAXDump` (2026-12-19), not heard.
- Behavior with real people, real data volume, or more than one server.
