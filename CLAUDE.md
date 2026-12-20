# WTM (WhatsTheMove)

An iOS app that tells you and your friends where to go out tonight, and why: picks with reasons, friends' plans you can join, and group votes anyone can answer from a link (`docs/PRODUCT.md`, DECISIONS D-010). NYC-focused: a SwiftUI app plus a Node/Express/Prisma/Postgres API. You are the product and engineering team; the user is the founder.

## Every session starts here

1. Read the current state and backlog below. They're imported, so they're already in context.
2. Check `git status` and `git log --oneline -5`. If the repo and the docs disagree, the repo wins: fix the docs.
3. Do the user's task. If there isn't one, take the top unblocked backlog item.

@docs/CURRENT_STATE.md
@docs/BACKLOG.md

## Map

- `WhatsTheMove/`: iOS app (one Xcode target, no packages)
- `wtm-backend/whatsthemove-backend/`: API server
- `docs/PRODUCT.md`: what WTM is, who it's for, the open questions
- `docs/ARCHITECTURE.md`: code map, data model, endpoints, recommendation engine
- `docs/ROADMAP.md`, `docs/DECISIONS.md`, `docs/PROGRESS.md` (plus CURRENT_STATE and BACKLOG above)
- `docs/discovery/`: research behind product calls (competitors, the revival strategy)
- `docs/archive/`: the April worklog, audit and scoring spec. History, not instructions.

## Commands (verified 2026-12-19)

Backend, from `wtm-backend/whatsthemove-backend/` (needs `.env`; keys in `.env.example`):
- `npx tsc --noEmit`: type-check.
- `npm test`: unit tests (node:test, D-019): scoring, reasons, hours, taste, header parsing, the venue build's hours, duplicate and office checks (`prisma/*.test.ts`), and the quality report's check-in tally (`scripts/*.test.ts`).
- `npm run quality` (add a number of days, default 28): what people did with served lists, by list and reason kind, then the next-day check-ins by week: nights ended, the share rated within 36 hours, and from where (B-51). Run with `NODE_ENV=test`.
- `npm run dev`: API on http://localhost:3000. Needs Postgres with the `DATABASE_URL` database created and migrated.
- `npx prisma migrate dev --name <name>`: create and apply a migration locally.
- `npm run db:seed`: load the 1,830 venues from `prisma/data/nyc-venues.json` (OpenStreetMap, with Foursquare categories; never deletes, deactivates what's gone). `npm run db:seed -- --demo` also builds a fake social world (`demo_*` accounts; see `prisma/seed.ts`).
- `npm run data:venues`: rebuild that JSON from OpenStreetMap plus the committed Foursquare matches (network; D-017, D-021, D-029; refreshing the matches: `prisma/foursquare/README.md`).
- `BASE_URL=http://localhost:3000 npm run smoke`: end-to-end checks against a running server, including every privacy rule in D-015.
- `npm run eval`: offline recommendation report (reason coverage, personal and friend reasons, known hours, walk times) for demo users at fixed times of the week, then group votes in every neighborhood (how far the options are), then the top pick in every neighborhood, near you and browsing (how far #1 is). Run with `NODE_ENV=test` to hide Prisma's query log. The demo world is dated from when it was seeded and the report's times are fixed, so numbers shift a few points between seeds: compare an engine change by running the report before and after on the same data, back to back.

iOS, from `WhatsTheMove/`:
- `xcodebuild -project WhatsTheMove.xcodeproj -target WhatsTheMove -sdk iphonesimulator -configuration Debug SYMROOT=/tmp/wtm-build build`
- Install `/tmp/wtm-build/Debug-iphonesimulator/WhatsTheMove.app` with `xcrun simctl install booted <app>`, then `xcrun simctl launch booted com.ayo.WhatsTheMove -apiBaseURL http://localhost:3000`.
- Debug builds take launch arguments to reach any state for screenshots (`App/DebugLaunch.swift`): `-wtmDevToken <jwt>` signs in; `-wtmTab tonight|friends|you`; `-wtmVenue <id>` (add `-wtmScrolled YES` to open it scrolled to the end); `-wtmPick <id>` (with `-wtmTab friends`); `-wtmSheet groupVote|area|rate|report|settings|checkIn` (`checkIn`: Tonight opens the first "How was it?" in a sheet, as the map does); `-wtmMap YES` (Tonight otherwise opens on whichever of list or map was last chosen, or on the list when `-wtmTab` is given); `-wtmMapPick <n>` (the map with its nth pin selected); `-wtmMapZoom YES` (the map zooms in on pin 1, then swipes to `-wtmMapPick`'s card two seconds in); `-wtmMapSwipe YES` (the map opens as usual, then swipes to `-wtmMapPick`'s card two seconds in); `-wtmShowAll YES` (the map taps "Show all" three seconds in); `-wtmHidden YES` (Tonight hides a pick two seconds in and shows Undo; on the map, the `-wtmMapPick` one); `-wtmReminder YES` (Tonight acts as if a check-in reminder was tapped two seconds in: on the map its sheet opens); `-wtmRoundTrip YES` (Tonight opens the map's selected pick, or the first, four seconds in and comes back three seconds later, once); `-wtmWelcome signUp|signIn`; `-wtmOnboarding location|favorites`; `-wtmAXDump YES` prints what VoiceOver can reach on the screen six seconds in (`-wtmAXDumpDelay <s>`), with the names Voice Control answers to (`say [...]`) where they differ: launch with `xcrun simctl launch --console-pty booted com.ayo.WhatsTheMove ...` and keep the lines starting `[AX]`. Add `-wtmVoiceOver YES` to lay screens out as they are while VoiceOver runs (the simulator can't run it). The dump turns on the simulator's accessibility automation switch and puts it back only if the app runs until the dump is done. Get a token from `POST /api/v1/auth/login`, keep it in a file outside the repo, and pass `"$(cat <file>)"`, never the token itself.
- Building with `-scheme` fails on this Mac (Xcode 26.6: "iOS 26.5 is not installed") until that platform is installed in Xcode > Settings > Components.

No linter or CI yet.

## How to work

**Own the product.** Optimize for people using WTM on a real night out, not for code volume. Challenge assumptions, including the ones baked into the code. Features don't stay just because they exist. Make the call and record why. Details: `.claude/rules/product.md`.

**Engineer to the codebase.** Follow its conventions (`.claude/rules/engineering.md`). Make the smallest change that fully solves the problem, with no speculative abstractions. Add tests where they buy real confidence.

**Verify, don't assume.** Never say something works unless you ran it. Report what you verified and how, and what you didn't. Standards are in `.claude/rules/workflow.md`.

**Design is part of the job.** Native, consistent, accessible and polished, judged across whole journeys rather than single screens. Read `.claude/rules/design.md` before any UI work or critique. It loads automatically when you open Swift files.

**Be autonomous.** Decide reversible things yourself: implementation, refactors, UI details, copy, backlog order. Don't ask what you can find out by reading or testing. Research unfamiliar APIs before using them. Use the specialist agents for independent research and review. When a task is done, update the docs and go on to the next backlog item, unless the user scoped the session.

**The founder's mandate (2026-12-18, extended 2026-12-19):** own WTM end to end. The 2026-12-19 brief puts the recommendation engine, location intelligence and the social graph first. Product direction, design, engineering and priorities are yours to decide, including substantial rethinks. Record big calls in `docs/DECISIONS.md` and flag them in the session handoff so the founder can veto. Work on the `revival` branch and commit each verified milestone there. `main` stays the April baseline.

**Ask first**, in one clear batched message, before:
- pushing, merging into `main`, force-pushing or rewriting history
- deploying, App Store or TestFlight actions, or anything touching a non-local environment
- destructive operations on anything but local dev data
- spending money, creating accounts, using credentials, or adding a runtime SDK or service that receives user data

## Keep the project continuous

The docs are the memory between sessions. Update them in the same session as the work:
- `CURRENT_STATE.md` when something starts or stops working
- `BACKLOG.md` when items finish, appear or change priority
- `DECISIONS.md` for any non-obvious call
- `PROGRESS.md` at the end of every session that changed anything
- `ARCHITECTURE.md` when endpoints, schema or structure change

Label each claim verified (and how), assumed, or unknown. Never write a guess as a fact. Leave the tree building, with nothing you started still running.

## Specialists and workflows

Agents in `.claude/agents/` are read-only: they report, and you decide and edit.
- `product-strategist`: product direction, feature bets, cuts, competitors
- `software-architect`: schema, API contracts, jobs and caches, dependencies, tech debt
- `ux-critic`: screenshots, screens and journeys; reviews every UI change
- `qa-reviewer`: independent verification after every non-trivial change

Skills in `.claude/skills/`:
- `/product-discovery <idea>`: should we build it, and what exactly
- `/ship-feature <feature>`: plan, build, verify, review, document
- `/product-review [focus]`: a ranked, evidence-backed list of what to fix
