# Progress

Dated log, newest first. Write one entry for every session that changed anything: what changed, how it was verified, what wasn't verified, and what's next. Keep entries short and put the details in commits and docs. For work before 2026-12-18, the per-phase notes are in `docs/archive/WORKLOG.md`.

## 2026-12-19 (late night): Sixth review pass, short group walks, M3 done

- Built: vibe chips stay right for the area after you pick one (`d3b95ff`); rating again starts from your tags, and removing a rating removes them (`3f52230`); pull to refresh no longer dims the list (`fc3ebcf`); zoomed in, the map follows the cards (`6fd786c`); a privacy manifest (`2d3afd7`); the venue build checks each opening interval and keeps non-Latin names apart (`026f870`, B-43 closed; the JSON isn't rebuilt yet).
- D-036 (B-40 closed): group vote options come from within 1 km of the meeting point first. Friday 10pm over 59 areas, the farthest option went from a median 25 minutes' walk (max 56) to 10 (max 16); "Fits everyone" from 59% of options to 47%. Swaps widen instead of running out in sparse areas. `npm run eval` now reports this, with a real three-person group.
- Sixth review pass on those commits: QA failed one clause, tags outliving a removed rating when requests overlap, fixed with 409 `NOT_RATED` under the per-person lock (`872bc23`). UX found no must-fix; its map findings are fixed (`968a33f`): one-line cards, Undo clear of the pins, following the live camera and zooming out for far picks, Undo putting the pick back in place, your location in system blue, notices over the map, plus rating sheet nits. B-42 closed (numbering the list: won't fix). M3 is done.
- Verified: `npx tsc --noEmit`; `npm test` (78); `npm run smoke` (129); the QA reviewer's engine comparison (3,038 lists), API and race scripts; `npm run eval` before and after the group change on the same data, plus a sweep of thresholds; the iOS target build; simulator screenshots of each changed state in light, dark and the largest text size.
- Not verified: anything needing a tap or drag (quick swipes through the map's cards, Undo on the map, pull to refresh), the map's "Couldn't refresh" state, VoiceOver reading the shortened card text, a real device, real users.
- B-46 (partly): with a vibe chip, a place with nothing personal to say gets "Popular with people into wine" when enough people into that vibe love it. Same data, before and after: `demo_you` Wine 10 to 20% and Dancing 20 to 50%, `demo_new` Dancing 0 to 30%; every other row of `npm run eval` unchanged. A first version that gave the line to every place pushed it past the 40% rule and cost the pubs in a beer list the reason they were there for. The rest of B-46 needs more about each place (B-21, B-27).
- B-45 closed: the map opens on the picks within a walk plus the selected one, so the nearby pins spread out. A walk is 20 minutes, or 1.5 times the third-nearest pick's walk where fewer than three are that close. The first rule (all ten when fewer than three were within 20 minutes) brought the pile-up back in exactly the outer neighborhoods: near Sunset Park the phone's list had picks at 9 and 12 minutes, four at 21 to 23 and four at 53 to 72 (read from a temporary debug print). Screenshots, location set in the simulator: Red Hook frames its six near picks and leaves out The Monro (37 min, Park Slope); opening on The Monro frames it with them; Sunset Park frames its six (9 to 23 min) without the Park Slope four; the East Village, all within 17 minutes, frames all ten as before; browsing an area (no walk times) frames all ten. After a new area or vibe, the first selection isn't followed from the old list's view (in code; not exercised, since switching needs taps).
- B-41 closed: the time zone convention is in ARCHITECTURE (stored times are UTC, written by Prisma; the database clock is New York time, and no raw SQL reads it).
- Accessibility pass with a new DEBUG launch argument, `-wtmAXDump YES` (`App/AccessibilityDump.swift`): it prints what VoiceOver can reach on a screen (traits, label, value, hint, actions; only the top sheet when one is open). Read on Tonight (list and map), the venue page, the rating sheet, the group vote, the area sheet, Friends, You and Settings. Fixed: the list's Save buttons were read before their card without saying which place (Save is now an action on the card, with "Saved" as its value); the venue's name wasn't a heading; the group vote's name field had no label (VoiceOver read only the placeholder); You read the name and handle apart.
- B-29 closed without custom pins: a pin reads its place's name with "Shows more info", not its number (a system marker reads only its title; the number is a separate label inside it). The map's cards read in rank order with everything on them ("1 · Nurse Bettie, Lower East Side · 17 min walk, Opens at 2pm, Sam is going tonight, Maya loved it"), so VoiceOver users get the rank there; custom pins would trade the system marker for a number they already have. MapKit also reads each pin's title label on the map; hiding it would hide every title for everyone.
- Next: the founder decisions (B-21 to B-25), which also unblock B-27 and the rest of B-46.

## 2026-12-19 (night): Fourth and fifth review passes, skipped picks on the phone

- Fourth and fifth review passes (QA, UX and an architecture review) found no must-fix items, and every should-fix is fixed (B-44 closed, `docs/reviews/`). The map got a swipeable card per pin, so overlapping pins are all reachable (B-39 closed; its VoiceOver check moved to B-29).
- D-035: the memory of picks you keep skipping moved to the phone (sent as `X-WTM-Seen`, used for ranking only), events keep no place (column dropped), and request logs replace ids. A place counts once a night, from the next night, so Tonight holds still within an evening.
- D-034: bars keep their hours past midnight on Thursday to Saturday nights (venue data rebuilt; 925 places with hours).
- Bugs found and fixed: the app's impression, share and directions events never reached the server; making a plan could return 500 on a double tap under load; event ranks were off after a hide; an ended locked vote still said "Tonight's spot"; places opening at midnight read "Closed today" before 6am; a lock between 4 and 5am booked the next night.
- Polish: the venue page's map opens Apple Maps, its name moves to the bar on scroll, and "Opens tomorrow" replaces "Opens at" after midnight; votes show "You", name the winner in words, and read as ended after their night; the faces beside a friend reason are the friends it names.
- Verified: `npx tsc --noEmit`; `npm test` (75); `npm run smoke` (121, three runs in a row); the QA reviewer's scripts (concurrency, privacy, hours across every venue); a counting proxy in front of the simulator for the seen header; a log check (0 ids in 1,209 lines); a vote moved to end in 30 minutes for the lock fix; `npm run eval` on a fresh demo world; the iOS target build; simulator screenshots in light, dark and the largest text size.
- Not verified: taps in the simulator (Undo, "Show again", confirmations, the venue map opening Apple Maps, a failing check-in tag save), VoiceOver, a real device, real users.
- Next: the remaining UX nits (B-42), pins for VoiceOver (B-29), group vote walk distances (B-40), then the founder decisions (B-21 to B-25).

## 2026-12-19 (evening): Third review pass and its fixes

Half-done: a fourth review pass (QA and UX) on these fixes was running at handoff (B-44).

- Third review pass: QA passed and UX found no must-fix items (B-20 closed). Its findings are fixed (`docs/reviews/`). One commitment per night now holds under simultaneous requests (D-026 update), and swaps no longer stall other people's requests. Served lists keep reasons by rank and no places, actions carry the rank, and events forget their place after 7 days (D-031 update). Sign-in is also limited per number across addresses (D-032).
- A locked vote says "Plans changed" when the organizer leaves its plan: in the app, on Friends and on the vote page, without naming the new place.
- Hiding a place can be undone (B-38 closed). The map keeps its area and vibe controls, with its overlay text capped at the first accessibility size (D-033). B-39 is narrowed to overlapping pins.
- The engine report now starts with a seeded brand-new account (`demo_new`): reasons on 70 to 80% of its picks at every time tested.
- Verified: `npx tsc --noEmit`; `npm test` (64); `npm run smoke` (118) on a test server. A race script showed one commitment over 15 simultaneous trials, 20 simultaneous swaps with another user's request answered in 12 ms, one tag set left from 12 simultaneous writes, and the sign-in limits from 11 addresses. Also an event-pruning check, `npm run eval`, the iOS target build, and simulator screenshots of each changed state in light, dark and the largest text size, plus the vote page in Safari.
- Not verified: Undo, "Show again" and the hide confirmation tapped in the simulator (the state was reached through `-wtmHidden`; the API calls behind them return 204), VoiceOver, a real device, real users.
- Next: the fourth review's findings (B-44), overlapping pins (B-39), the UX nits (B-42), then the founder decisions (B-21 to B-25).

## 2026-12-19 (later): Evening ahead, one plan per night, review fixes

Half-done: the third review pass (UX and QA) was still running at handoff (B-20).

- Tonight before 4pm plans the evening ahead, with a notice, and venue detail knows whether a place opens again tonight (D-030, B-36 closed). The server holds one commitment per night (D-026 update, B-26 closed). Each served list is kept with its reasons, and `npm run quality` reports what people did with them (D-031, B-28 closed).
- Second QA review (FAIL) fixed: a "near me" vote stored the organizer's position, recoverable to about 40 m from the public page; votes now anchor to a neighborhood (D-012 update). Also: double taps no longer return 500, simultaneous swaps and locks are serialized, area browsing with a vibe keeps to the area (D-028 update), a stranger can't lock an owner out of sign-in, input limits, documented env keys.
- Second UX review ("Fix first") fixed: locking a vote no longer signs voters up (they say "I'm in"), the locked banner says where you actually stand, no plans offered for places closed tonight, plans show hours, numbered map pins with contrast and the rank on the card, darker gray text, plus most should-fix items. Hiding with undo (B-38) and map controls (B-39) are open.
- Verified: `npx tsc --noEmit`; `npm test` (64); `npm run smoke` (115) against a local server; the QA reviewer's location-recovery script on new votes; a TRUST_PROXY test server for the sign-in lockout; `npm run eval` before and after (and the earlier code on today's data, to show a drop in friend reasons came from smoke runs using up demo plans, not from the code); the iOS target build; simulator screenshots in light, dark and the largest text size.
- Not verified: the new confirmation dialogs tapped through in the simulator, a real device, VoiceOver end to end, real users.
- Next: the third review pass (B-20), then B-38 and B-39, then the founder decisions (B-21 to B-25).

## 2026-12-19: Revival rebuild

Under the founder's "take ownership" brief: rethought the product, rebuilt the engine, the social graph and the iOS app, and had them reviewed independently. Branch `revival`, local commits from `b616bc7` on, nothing pushed.

- Product: competitor research and strategy (`discovery/2026-12-19-revival-strategy.md`), PRODUCT.md rewritten, D-010 to D-017. WTM answers where to go tonight, why, and what your circle is doing. Passive presence, Always location, close friends and the live map are gone (D-011); location has three separate uses (D-012).
- Old codebases: the four older WTM folders were moved to the macOS Trash (two had unpushed commits) after their product docs were copied to `docs/archive/origins/`.
- Backend: API v1 (D-023); recommendation engine v2 with reasons, cold start and variety (D-013, D-025); social graph rules (D-015); measurement and retention (D-016); OpenStreetMap venues with Foursquare's open categories and closures (D-017, D-029); area browsing kept in its borough (D-028); QA hardening (D-027, `reviews/2026-12-19-qa-review.md`).
- iOS: rebuilt around Tonight, Friends and You (D-022, D-024, D-026); first UX review's must-fix items fixed (`reviews/2026-12-19-ux-review.md`).
- Verified: `npx tsc --noEmit`; `npm test` (58); `npm run smoke` (101) against a local server; `npm run eval` before and after each engine change; the iOS target build; simulator screenshots in light, dark and the largest text size.
- Not verified: a real device, notification taps, VoiceOver end to end, real users.
- Next: the second review pass (B-20), Tonight by time of day (B-36), then the founder decisions (B-21 to B-25).

## 2026-12-18: Claude Code operating system

- Read the whole repo and replaced the 41 KB CLAUDE.md with a short one, plus `.claude/rules` (product, engineering, design, workflow), four agents (product-strategist, software-architect, ux-critic, qa-reviewer) and three skills (product-discovery, ship-feature, product-review).
- New docs: PRODUCT, ARCHITECTURE, CURRENT_STATE, ROADMAP, BACKLOG, DECISIONS, PROGRESS. Moved the recommendation spec to `docs/`, and the April worklog and audit to `docs/archive/`.
- Verified: backend type-check passes; Prisma schema valid; iOS target build succeeds; the app launches in the simulator (login screen, light / dark / largest text).
- Not verified: anything past login, because the local DB and venue data are missing (B-01).
- No product code changed.
- Next: B-01 (needs founder input on venue data), then B-02 and B-03.

## 2026-04-12: Recommendation engine and close friends map (from git and the archived worklog)

- Recommendation engine phases P0 to P11 in one day: schema, preferences and favorites APIs, profile completion UI, presence (backend and iOS), social / crowd / barfit scoring, assembly, iOS UI, demographics refactor.
- Close friends map: schema, sharing toggle, heartbeat upsert, locations endpoint with reciprocity and staleness, iOS map, opt-in card, toggle with confirmation.
- Verified then: simulator builds succeeded, and curl tests passed with seeded test users.

## 2026-03-20

Profile editing, QR code add and scan, UX changes, a pull-to-refresh fix, and research on live location sharing.

## 2026-02-22

Close friends logic, a friendship UI bug, map work, and a venue seed migration.

## 2026-01-29 to 2026-02-01

Initial backend, first migrations, and first iOS steps.
