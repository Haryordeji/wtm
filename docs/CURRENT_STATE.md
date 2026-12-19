# Current state

What's true right now. Loaded into every session through CLAUDE.md, so keep it short and current. Mark each claim as verified (and how) or unverified.

Last verified: 2026-12-19.

## Snapshot

- WTM was rebuilt on 2026-12-19 around D-010: Tonight (picks with reasons), Group pick (three fair options, voted by link) and Friends (plans and friends' places). New backend engine and social graph, new iOS app (D-022).
- Git: branch `revival` (`bcd2f76` and later docs), committed locally, **not pushed**. `main` is still the April baseline (`837091c`). `b36-tonight-ahead` is a merged working branch, safe to delete.
- Not deployed. Everything runs on this Mac: Postgres database `whatsthemove`, API on localhost, the app in the iPhone 17 Pro simulator (iOS 26.2).
- No real users. All activity is the demo world from `npm run db:seed -- --demo` plus test accounts.

## Checks (2026-12-19, end of session)

- Backend: `npx tsc --noEmit` passes; `npm test` passes (64); `npm run smoke` passes (118 checks) against a local server with every migration applied (endpoints, privacy rules from D-015 and D-027, one commitment per night, vote locking, "near me" votes, double taps, simultaneous swaps and locks, a vote whose plan changed).
- Simultaneous requests (a race script on a test server, throwaway accounts): two "I'm going" taps, two joins, or a plan and a join at once always left one commitment (5 trials each). 20 swaps at once on one vote: 3 went through, 17 were told to retry, and another user's request took 12 ms meanwhile.
- Sign-in limits (D-032): 110 wrong passwords for one number from 11 addresses got 100 refusals, then 429.
- Location privacy: a "near me" vote stores only its neighborhood's center, 470 to 650 m from the true point (QA's recovery script). A served list holds no places (D-031), and an 8-day-old event lost its place while a 6-day-old one kept it.
- iOS: target build succeeds with no warnings in app code. Building by `-scheme` still fails on this Mac (needs the iOS 26.5 runtime).
- Simulator screenshots checked: Tonight (after-hours notice, plan with hours, the Undo bar after hiding), map (area and vibe controls, numbered pins, ranked card), venue (closed tonight, hidden, tonight's plan), Friends (organizer, a friend who joined, a vote whose plans changed), group vote (deciding, locked, plans changed as organizer and as a voter), and the vote's web page after plans changed; light and dark; default and the largest accessibility size. Earlier the same day: welcome, sign-up, onboarding, area browsing, Settings.
- Offline engine report (`npm run eval`, East Village, top 10): the demo account with friends gets a reason on 100% of picks (90% at 3am); a brand-new account (`demo_new`, two vibes, nothing else) gets one on 70 to 80% at every time tested, with known hours on 100% except 1am (90%) and 3am (70%). Browsing an area keeps 100% of picks in its borough (D-028).

## What works (verified as above)

- Sign up (21+, all errors at once) and sign in; token in the Keychain.
- Tonight: picks near you or in any neighborhood, with reasons, honest hours, vibe chips shown only where there are places, a numbered map of the top ten that keeps the area and vibe controls, your plan pinned with its hours and directions, next-day check-ins, a prompt to add places you love when picks aren't personal yet, and Undo after hiding a pick. Before 4pm it plans the evening ahead and says so (D-030).
- Venue: why it's a pick, friends who know it, what people say, hours, save / rate / hide / report (hiding a saved place asks first; a hidden place offers "Show again"), "I'm going tonight" with a switch confirmation and a reminder offer; "Closed tonight" when it won't open again tonight.
- Friends: requests, friend list, profiles, blocking, tonight's plans with hours and "I'm in" (leaving asks first), tonight's group votes, friends' places ranked for you.
- Group votes: three options fair to everyone, voting in the app or from a link with no app (`/p/:token`), swap, lock into the organizer's plan; members say "I'm in". If the organizer later changes plans, the vote and its link say so without naming the new place. "Near me" meets in a neighborhood, never at your position.
- One commitment per night, enforced by the server, also under simultaneous requests (D-026).
- Measurement: each served list is kept with its reasons by rank, and actions carry the pick's rank (D-031); `npm run quality` reports what people did with them.
- Privacy: location only in a rounded header, never stored or logged; served lists hold no places and events forget theirs after 7 days (D-031); friends-of-friends never named; blocks hide both ways; activity visibility setting (D-012, D-015).

## Known issues

- Venue data: 1,831 places from OpenStreetMap with kinds and closures from Foursquare's free open data (D-029). Half have no hours (neither source has them for those), a third are still a plain "bar", and Foursquare's data is from February 2025.
- Reviews: the third pass found no must-fix items, and its findings are fixed except sign-in (B-24). A fourth pass on those fixes is running (B-44, `docs/reviews/`).
- Map pins that sit close together overlap at the default zoom (B-39). The third review's nits are open (B-42).
- Sign-in: someone guessing from many addresses can lock an owner out for up to an hour (D-032). No password reset and no phone verification (founder decision on SMS or Sign in with Apple, B-24).
- `npm run smoke` uses the demo world's plans up (one commitment per night), so reseed with `npm run db:seed -- --demo` before screenshots or `npm run eval` comparisons.
- The vote link, share links and a privacy policy need hosting.

## Unverified

- Anything on a real device: location accuracy, notification delivery and taps, performance, battery.
- Not yet tapped through in the simulator: the check-in notification tap; the switch, leave, lock, cancel and hide confirmations; Undo and "Show again". They build, and the API behind each was exercised with curl and smoke. The Undo bar was reached through a debug launch argument.
- VoiceOver end to end (labels, actions and the Undo announcement were added and checked in code, not with VoiceOver running).
- Behavior with real people, real data volume, or more than one server.
