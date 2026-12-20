# Current state

What's true right now. Loaded into every session through CLAUDE.md, so keep it short and current. Mark each claim as verified (and how) or unverified.

Last verified: 2026-12-19.

## Snapshot

- WTM was rebuilt on 2026-12-19 around D-010: Tonight (picks with reasons), Group pick (three fair options, voted by link) and Friends (plans and friends' places). New backend engine and social graph, new iOS app (D-022).
- Git: branch `revival`, committed locally, **not pushed**. `main` is still the April baseline (`837091c`). `b36-tonight-ahead` and `chore/claude-code-setup` are merged working branches, safe to delete.
- Not deployed. Everything runs on this Mac: Postgres database `whatsthemove`, API on localhost, the app in the iPhone 17 Pro simulator (iOS 26.2).
- No real users. All activity is the demo world from `npm run db:seed -- --demo` plus test accounts.

## Checks (2026-12-19, end of session)

- Backend: `npx tsc --noEmit` passes; `npm test` passes (85); `npm run smoke` passes (129) against a local server with every migration applied. The sixth QA pass also ran smoke three times in a row (127, before the two new tag checks).
- Simultaneous requests: tags and rating removal now leave no tags without a rating (409 `NOT_RATED`, checked under the per-person lock); earlier passes: 0 of 20 simultaneous plan creates answered 500, one commitment per night over 18 trials, 20 swaps at once on one vote with another user's request answered in 12 ms.
- Sign-in limits (D-032): 110 wrong passwords for one number from 11 addresses got 100 refusals, then 429.
- Times (D-041): every stored time is a `timestamptz`; the migration kept all 3,776 stored times as they were, raw SQL now agrees with the code on "the last hour" (45 and 45, was 243 against 45), and every migration replays cleanly on an empty database.
- Location privacy: a "near me" vote stores only its neighborhood's center, 470 to 650 m from the true point. Served lists and events hold no places (D-031, D-035). Request logs replace ids; the sixth QA pass found 0 ids, tokens, phone numbers, coordinates or tag keys in 6,485 log lines.
- The phone's memory of skipped picks (D-035): through a counting proxy, two launches with a planted memory each sent the same 2 places and 3 nights, leaving out the place seen only tonight.
- iOS: target build succeeds with no warnings in app code. Building by `-scheme` still fails on this Mac (needs the iOS 26.5 runtime).
- Simulator screenshots checked this stretch (light, dark, largest text): over the map, one bar (the check-in near Red Hook, the plan you're in on with location off), the check-in card in a sheet and in the list with its buttons in full, ring dots and "4+" pins, only the selected pin named, a lone reason on two lines, the Undo bar 44 points tall, Tonight reopening on the map; earlier, the map's first view near you in three neighborhoods (with pin positions from a temporary probe), browsing an area, following the cards zoomed in, a round trip to a place and back; before that, the map's one-line cards; Undo over the map in one row with the pins and Maps logo above it; zoomed in, a near card pans to its pin and a far one zooms out to show it; your location in system blue; the evening-ahead note over the map; the rating sheet opening full height with your rating and tags; the Tonight list. Earlier the same day: every other screen.
- Offline engine report (`npm run eval`, fresh demo world, end of session): `demo_you` (5 friends) gets a reason on 90 to 100% of picks at every time tested and a friend's reason on 40 to 90%; `demo_new` (two vibes, nothing else) 60 to 90% (lowest at 3am). With a vibe chip that isn't the person's taste, reasons drop as low as 0 to 10% (`demo_new` Dancing 0%, `demo_you` Wine 10%; B-46). Group votes (`demo_you` and two friends, Friday 10pm, 59 areas): the farthest option is a median 11 minutes' walk and at most 16 (D-036). Browsing an area keeps 100% of picks in its borough (D-028).

## What works (verified as above)

- Sign up (21+, all errors at once) and sign in; token in the Keychain.
- Tonight: picks near you or in any neighborhood, with reasons, honest hours, vibe chips shown only where there are places (and still for the area after picking one), a map of the top ten with a swipeable card per pin (overlapping pins are all reachable, B-39; it opens on the picks within a walk, with "Show all" for the rest (D-037), keeps its place when you come back from one, and zoomed in follows the cards; over it, the most urgent of the plan, the check-in and the location notice in one bar, the check-in opening in a sheet, and a group vote button, D-042), Tonight reopening on list or map as last chosen, picks within reach near you (past a 20-minute walk they rank lower unless a friend is going, D-040), your plan pinned with its hours and directions, next-day check-ins, a prompt to add places you love when picks aren't personal yet, and Undo after hiding a pick (list and map; the pick goes back where it was). Before 4pm it plans the evening ahead and says so (D-030). Picks you keep skipping rotate out over the week, and the list holds still within a night (D-035).
- Venue: why it's a pick, friends who know it, who joined your plan, what people say (your own tags come back when you rate again, and go with your rating), hours ("Opens tomorrow" after midnight), save / rate / hide / report, "I'm going tonight" with a switch confirmation and a reminder offer, "Closed tonight" when it won't open again tonight. Its map opens Apple Maps and its name moves to the bar on scroll.
- Friends: requests, friend list, profiles, blocking, tonight's plans with hours and "I'm in", tonight's group votes, friends' places ranked for you.
- Group votes: three options fair to everyone, within a short walk of where the group meets (D-036), voting in the app or from a link with no app (`/p/:token`), swap, lock into the organizer's plan; members say "I'm in". If the organizer changes plans, the vote says so without naming the new place; once its night is over it reads as ended, with no directions. The winner is named in words. "Near me" meets in a neighborhood, never at your position.
- One commitment per night, enforced by the server, also under simultaneous requests (D-026).
- Measurement: each served list is kept with its reasons by rank, and actions carry the pick's rank (D-031); the app's impression, share and directions events now reach the server; undoing a hide removes its event; `npm run quality` reports what people did with the lists, then the next-day check-ins by week: nights ended, the share rated within 36 hours, and whether from the map's sheet, the list's card or a reminder tap (B-51).
- Privacy: location only in a rounded header, never stored or logged; served lists and events hold no places, and the memory of skipped picks stays on the phone (D-031, D-035); request logs keep no ids; friends-of-friends never named; blocks hide both ways; activity visibility setting (D-012, D-015). The app's privacy manifest declares what the server keeps and the one required-reason API it uses (UserDefaults).

## Known issues

- Venue data: 1,831 places from OpenStreetMap with kinds and closures from Foursquare's free open data (D-029). 925 have hours (late nights kept whole, D-034); the rest have none in either source. A third are still a plain "bar", and Foursquare's data is from February 2025. The next data build also stops trusting implausible hours (one place today, B-43).
- Reviews: six passes (QA, UX, architecture). The sixth found one must-fix (tags outliving a removed rating), now fixed (`docs/reviews/`). Nothing open from them.
- Reasons with a vibe chip that isn't your taste are thin where few people have rated those places (most wine bars have no ratings): many picks in that list say nothing about why that one (B-46, needs B-21 or B-27).
- No app icon: the asset catalog can't compile on this Mac until the iOS 26.5 runtime is installed (B-35), and App Store Connect rejects uploads without one.
- Sign-in: someone guessing from many addresses can lock an owner out for up to an hour (D-032). No password reset and no phone verification (founder decision on SMS or Sign in with Apple, B-24).
- The memory of skipped picks is per phone: signing out or a new phone starts it fresh (D-035).
- `npm run smoke` uses the demo world's plans up (one commitment per night) and leaves a rating, tags and a plan as `demo_you`, so reseed with `npm run db:seed -- --demo` before screenshots or `npm run eval` comparisons.
- The vote link, share links and a privacy policy need hosting.

## Unverified

- Anything on a real device: location accuracy, notification delivery and taps, performance, battery.
- Not tapped through in the simulator (no way to tap or drag from here): the map bar's Rate and Directions, the check-in sheet's buttons, the map's group vote button, quick swipes through the map's cards, Undo on the map, pull to refresh, the map's "Couldn't refresh" state; the check-in notification tap; the switch, leave, lock, cancel and hide confirmations; Undo and "Show again"; the venue map opening Apple Maps; a check-in tag save failing. They build, and the API behind each was exercised with curl and smoke. Debug launch arguments reached the states for screenshots.
- A VoiceOver run end to end (gestures, focus, announcements). What VoiceOver can reach (labels, traits, values, actions) was read on every main screen with `-wtmAXDump` (2026-12-19), not heard.
- Behavior with real people, real data volume, or more than one server.
