# Current state

What's true right now. Loaded into every session through CLAUDE.md, so keep it short and current. Mark each claim as verified (and how) or unverified.

Last verified: 2026-12-19.

## Snapshot

- WTM was rebuilt on 2026-12-19 around D-010: Tonight (picks with reasons), Group pick (three fair options, voted by link) and Friends (plans and friends' places). New backend engine and social graph, new iOS app (D-022).
- Git: branch `revival` (`c043791` and later docs), committed locally, **not pushed**. `main` is still the April baseline (`837091c`). `b36-tonight-ahead` is a merged working branch, safe to delete.
- Not deployed. Everything runs on this Mac: Postgres database `whatsthemove`, API on localhost, the app in the iPhone 17 Pro simulator (iOS 26.2).
- No real users. All activity is the demo world from `npm run db:seed -- --demo` plus test accounts.

## Checks (2026-12-19, end of session)

- Backend: `npx tsc --noEmit` passes; `npm test` passes (64); `npm run smoke` passes (115 checks) against a local server with every migration applied (endpoints, privacy rules from D-015 and D-027, one commitment per night, vote locking, "near me" votes, double taps, simultaneous swaps and locks).
- The second QA review's location leak (M1) is fixed: its recovery script, rerun on three new "near me" votes, finds only the neighborhood's center, 470 to 650 m from the true point (was 21 to 42 m).
- iOS: target build succeeds with no warnings in app code. Building by `-scheme` still fails on this Mac (needs the iOS 26.5 runtime).
- Simulator screenshots checked: Tonight (after-hours notice, plan with hours), map (numbered pins, ranked card), venue closed tonight, Friends (organizer and a friend who joined), group vote (deciding with the lock button, locked as organizer and as a voter before and after "I'm in"); light and dark; default and the largest accessibility size. Earlier the same day: welcome, sign-up, onboarding, area browsing, Settings.
- Offline engine report (`npm run eval`, East Village, top 10): accounts with friends get a reason on 100% of picks; a brand-new account gets reasons on 50 to 90% in the evening and 80% before it (4:30am, 11am, 3pm), with known hours on 100% of those daytime picks (D-030). Browsing an area keeps 100% of picks in its borough (D-028).

## What works (verified as above)

- Sign up (21+, all errors at once) and sign in; token in the Keychain.
- Tonight: picks near you or in any neighborhood, with reasons, honest hours, vibe chips shown only where there are places, a numbered map of the top ten, your plan pinned with its hours and directions, next-day check-ins, a prompt to add places you love when picks aren't personal yet. Before 4pm it plans the evening ahead and says so (D-030).
- Venue: why it's a pick, friends who know it, what people say, hours, save / rate / hide / report, "I'm going tonight" with a switch confirmation and a reminder offer; "Closed tonight" when it won't open again tonight.
- Friends: requests, friend list, profiles, blocking, tonight's plans with hours and "I'm in" (leaving asks first), tonight's group votes, friends' places ranked for you.
- Group votes: three options fair to everyone, voting in the app or from a link with no app (`/p/:token`), swap, lock into the organizer's plan; members say "I'm in". "Near me" meets in a neighborhood, never at your position.
- One commitment per night, enforced by the server (D-026).
- Measurement: each served list is kept with its reasons (D-031); `npm run quality` reports what people did with them.
- Privacy: location only in a rounded header, never stored or logged; friends-of-friends never named; blocks hide both ways; activity visibility setting (D-012, D-015).

## Known issues

- Venue data: 1,831 places from OpenStreetMap with kinds and closures from Foursquare's free open data (D-029). Half have no hours (neither source has them for those), a third are still a plain "bar", and Foursquare's data is from February 2025.
- The third review pass (UX and QA) is running; the second pass's findings are fixed or in BACKLOG (`docs/reviews/`).
- Remaining UX should-fix items: hiding has no undo (B-38), the map drops the area and vibe controls (B-39).
- `npm run smoke` uses the demo world's plans up (one commitment per night), so reseed with `npm run db:seed -- --demo` before screenshots or `npm run eval` comparisons.
- No password reset, no phone verification (founder decision on SMS or Sign in with Apple).
- The vote link, share links and a privacy policy need hosting.

## Unverified

- Anything on a real device: location accuracy, notification delivery and taps, performance, battery.
- The check-in notification tap and the switch, leave, lock and cancel confirmations were built and compile but haven't been tapped through in the simulator. The API behind each was exercised with curl and smoke.
- VoiceOver end to end (labels and actions were added and checked in code, not with VoiceOver running).
- Behavior with real people, real data volume, or more than one server.
