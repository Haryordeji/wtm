# Current state

What's true right now. Loaded into every session through CLAUDE.md, so keep it short and current. Mark each claim as verified (and how) or unverified.

Last verified: 2026-12-19.

## Snapshot

- WTM was rebuilt on 2026-12-19 around D-010: Tonight (picks with reasons), Group pick (three fair options, voted by link) and Friends (plans and friends' places). New backend engine and social graph, new iOS app (D-022).
- Git: branch `revival`, committed locally, **not pushed**. `main` is still the April baseline (`837091c`).
- Not deployed. Everything runs on this Mac: Postgres database `whatsthemove`, API on localhost, the app in the iPhone 17 Pro simulator (iOS 26.2).
- No real users. All activity is the demo world from `npm run db:seed -- --demo` plus test accounts.

## Checks (2026-12-19)

- Backend: `npx tsc --noEmit` passes; `npm test` passes (58); `npm run smoke` passes (101 checks) against a local server with every migration applied (endpoints, privacy rules from D-015 and D-027).
- iOS: target build succeeds with no warnings in app code. Building by `-scheme` still fails on this Mac (needs the iOS 26.5 runtime).
- Simulator screenshots checked: welcome, sign-up, onboarding (places you love), Tonight (with a plan, new account, area browsing, map), venue, Friends, group vote (including voters shown as a count), Settings; light and dark; default, accessibility medium and the largest accessibility size.
- Offline engine report (`npm run eval`, East Village, top 10): accounts with friends get a reason on 100% of picks, friend reasons on 20 to 70% depending on the night; a brand-new account gets reasons on 50 to 90% (was 10 to 30% before Foursquare categories, D-029). Browsing an area keeps 100% of picks in its borough (D-028).

## What works (verified as above)

- Sign up (21+, all errors at once) and sign in; token in the Keychain.
- Tonight: picks near you or in any neighborhood, with reasons, honest hours, vibe chips shown only where there are places, a numbered map of the top ten, your plan pinned with directions, next-day check-ins, a prompt to add places you love when picks aren't personal yet.
- Venue: why it's a pick, friends who know it, what people say, hours, save / rate / hide / report, "I'm going tonight" with a switch confirmation and a reminder offer.
- Friends: requests, friend list, profiles, blocking, tonight's plans with "I'm in", group votes (current and earlier), friends' places ranked for you.
- Group votes: three options fair to everyone, voting in the app or from a link with no app (`/p/:token`), swap, lock into a plan.
- Privacy: location only in a rounded header, never stored or logged; friends-of-friends never named; blocks hide both ways; activity visibility setting (D-012, D-015).

## Known issues

- Venue data: 1,831 places from OpenStreetMap with kinds and closures from Foursquare's free open data (D-029). Half have no hours (neither source has them for those), a third are still a plain "bar", and Foursquare's data is from February 2025.
- Tonight during the day hides bars that open more than 3 hours later, so at 11am most picks have unknown hours; after the 4am closing time it still lists places with unknown hours (BACKLOG).
- The second review pass (UX and QA) is running; first-pass QA findings are fixed (`docs/reviews/2026-12-19-qa-review.md`).
- No password reset, no phone verification (founder decision on SMS or Sign in with Apple).
- The vote link, share links and a privacy policy need hosting.

## Unverified

- Anything on a real device: location accuracy, notification delivery and taps, performance, battery.
- The check-in notification tap and the plan-switch dialogs were built and compile but haven't been exercised in the simulator (they need taps).
- VoiceOver end to end (labels and actions were added and checked in code, not with VoiceOver running).
- Behavior with real people, real data volume, or more than one server.
