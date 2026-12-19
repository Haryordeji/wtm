# Current state

What's true right now. Loaded into every session through CLAUDE.md, so keep it short and current. Mark each claim as verified (and how) or unverified.

Last verified: 2026-12-19.

## Snapshot

- WTM was rebuilt on 2026-12-19 around D-010: Tonight (picks with reasons), Group pick (three fair options, voted by link) and Friends (plans and friends' places). New backend engine and social graph, new iOS app (D-022).
- Git: branch `revival` (`30fcb58` and later docs), committed locally, **not pushed**. `main` is still the April baseline (`837091c`). `b36-tonight-ahead` is a merged working branch, safe to delete.
- Not deployed. Everything runs on this Mac: Postgres database `whatsthemove`, API on localhost, the app in the iPhone 17 Pro simulator (iOS 26.2).
- No real users. All activity is the demo world from `npm run db:seed -- --demo` plus test accounts.

## Checks (2026-12-19, end of session)

- Backend: `npx tsc --noEmit` passes; `npm test` passes (75); `npm run smoke` passes (121 checks, three runs in a row on the same data) against a local server with every migration applied.
- Simultaneous requests (QA fifth pass, throwaway accounts on a test server): 0 of 20 simultaneous plan creates answered 500; 20 plans, saves, tag saves and event posts plus 5 joins at once gave no server errors in 4 runs; 18 trials of simultaneous commitments always left one. Earlier: 20 swaps at once on one vote, 3 went through and 17 were told to retry while another user's request took 12 ms.
- Sign-in limits (D-032): 110 wrong passwords for one number from 11 addresses got 100 refusals, then 429.
- Location privacy: a "near me" vote stores only its neighborhood's center, 470 to 650 m from the true point. Served lists and events hold no places (D-031, D-035). The places the phone sends for ranking (X-WTM-Seen) appeared in none of 23,231 server log lines and no stored row (QA fifth pass), and request logs replace ids (0 of 1,209 lines held one).
- The phone's memory of skipped picks (D-035): through a counting proxy, two launches with a planted memory each sent the same 2 places and 3 nights, leaving out the place seen only tonight.
- iOS: target build succeeds with no warnings in app code. Building by `-scheme` still fails on this Mac (needs the iOS 26.5 runtime).
- Simulator screenshots checked this stretch: the map's card row (light, dark, largest text), Undo over the map, hiding pick 6 on the map, the ended vote in the app and on its page (light and dark), the page's vote counts, the venue page (map, walk time, title on scroll; light, dark, largest text). Earlier the same day: Tonight, venue, Friends, group vote, the vote page, welcome, sign-up, onboarding, area browsing, Settings.
- Offline engine report (`npm run eval`, East Village, top 10, fresh demo world): `demo_you` (5 friends) gets a reason on 100% of picks at every time tested and a friend's reason on 60 to 90%; `demo_new` (two vibes, nothing else) gets a reason on 60 to 90% (lowest at 3am), with known hours on 100% except 3am (80%). Browsing an area keeps 100% of picks in its borough (D-028).

## What works (verified as above)

- Sign up (21+, all errors at once) and sign in; token in the Keychain.
- Tonight: picks near you or in any neighborhood, with reasons, honest hours, vibe chips shown only where there are places, a map of the top ten with a swipeable card per pin (so overlapping pins are all reachable, B-39), your plan pinned with its hours and directions, next-day check-ins, a prompt to add places you love when picks aren't personal yet, and Undo after hiding a pick (list and map). Before 4pm it plans the evening ahead and says so (D-030). Picks you keep skipping rotate out over the week, and the list holds still within a night (D-035).
- Venue: why it's a pick, friends who know it, who joined your plan, what people say, hours ("Opens tomorrow" after midnight), save / rate / hide / report, "I'm going tonight" with a switch confirmation and a reminder offer, "Closed tonight" when it won't open again tonight. Its map opens Apple Maps and its name moves to the bar on scroll.
- Friends: requests, friend list, profiles, blocking, tonight's plans with hours and "I'm in", tonight's group votes, friends' places ranked for you.
- Group votes: three options fair to everyone, voting in the app or from a link with no app (`/p/:token`), swap, lock into the organizer's plan; members say "I'm in". If the organizer changes plans, the vote says so without naming the new place; once its night is over it reads as ended, with no directions. The winner is named in words. "Near me" meets in a neighborhood, never at your position.
- One commitment per night, enforced by the server, also under simultaneous requests (D-026).
- Measurement: each served list is kept with its reasons by rank, and actions carry the pick's rank (D-031); the app's impression, share and directions events now reach the server; undoing a hide removes its event; `npm run quality` reports what people did with the lists.
- Privacy: location only in a rounded header, never stored or logged; served lists and events hold no places, and the memory of skipped picks stays on the phone (D-031, D-035); request logs keep no ids; friends-of-friends never named; blocks hide both ways; activity visibility setting (D-012, D-015).

## Known issues

- Venue data: 1,831 places from OpenStreetMap with kinds and closures from Foursquare's free open data (D-029). 925 have hours (late nights kept whole, D-034); the rest have none in either source. A third are still a plain "bar", and Foursquare's data is from February 2025.
- Reviews: the fourth and fifth passes (QA, UX, architecture) found no must-fix items, and their should-fix items are fixed (`docs/reviews/`). Open nits: B-42 and B-29.
- Map: pins tell VoiceOver only the place, not its number (B-29); when zoomed in, swiping to a card doesn't move the map to its pin, and the Undo bar pushes the cards up while it shows (B-42).
- Sign-in: someone guessing from many addresses can lock an owner out for up to an hour (D-032). No password reset and no phone verification (founder decision on SMS or Sign in with Apple, B-24).
- The memory of skipped picks is per phone: signing out or a new phone starts it fresh (D-035).
- `npm run smoke` uses the demo world's plans up (one commitment per night), so reseed with `npm run db:seed -- --demo` before screenshots or `npm run eval` comparisons.
- The vote link, share links and a privacy policy need hosting.

## Unverified

- Anything on a real device: location accuracy, notification delivery and taps, performance, battery.
- Not tapped through in the simulator (no way to tap from here): the check-in notification tap; the switch, leave, lock, cancel and hide confirmations; Undo and "Show again"; the venue map opening Apple Maps; a check-in tag save failing. They build, and the API behind each was exercised with curl and smoke. Debug launch arguments reached the states for screenshots.
- VoiceOver end to end, including the map's cards and pins (labels and actions checked in code only).
- Behavior with real people, real data volume, or more than one server.
