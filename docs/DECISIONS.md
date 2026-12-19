# Decisions

Log of non-obvious decisions, newest first. Add one whenever you make a call a future session might question or undo.

Status: **Proposed** (waiting on the founder), **Accepted**, **Superseded by D-xxx**. Entries before 2026-12-18 were recovered from the repo. Their reasons are quoted from where they were written down, and "not recorded" means nobody wrote one down.

Template:

```
## D-0NN YYYY-MM-DD Title (Status)
Context: what prompted it.
Decision: what we're doing.
Why: the reasoning and evidence.
Alternatives: what else was considered.
Consequences: what this makes easier or harder; how to undo.
```

## D-036 2026-12-19 Group vote options stay a short walk from the meeting point (Accepted)
Context: B-40. A group vote offered options 26 and 27 minutes' walk from where the group meets. Measured over all 59 neighborhoods (`npm run eval`, Alex and two friends, Friday 10pm), the farthest of the three options was a median 25 minutes' walk, over 15 minutes in 48 areas, and up to 56 (Dumbo). The search took everything within 1.8 km (29 minutes counting detours), distance was a small part of the score, and the diversity step pushed the options into different neighborhoods.
Decision: options come from within 1 km of the meeting point (about 16 minutes on foot), widening to 1.8 km and then 3.5 km only when fewer than 8 places there can take the group tonight. Options no longer count sharing a neighborhood against each other, and differing in kind weighs less (diversity 0.85, as in the main list, instead of 0.6).
Why: a group deciding where to go is meeting somewhere and walking, so a 25-minute option is one nobody picks, and it crowds out a good closer one. Measured the same way after the change, Friday at 10pm: farthest option a median 10 minutes and at most 16 (the edge of 1 km, in 7 areas); at 3am at most 28 (sparse areas, widened); never fewer than three options.
Alternatives, measured: the 1 km search alone (diversity 0.6) cut "Fits everyone" from 59% of options to 41%; diversity 0.85 brings it to 47%, and 0.9 to 50% but with 2.5 kinds a vote and some votes of one kind. A first ring of 1.2 or 1.4 km gets 48 to 51% but puts 24 to 27 areas over 15 minutes. Needing 12 open places instead of 8 sent sparse areas to 28 to 45 minutes for 1 to 3 points of fit. Also rejected: a hard 15-minute cap (sparse areas would get fewer than three options) and keeping neighborhood diversity (it pushes options out of the neighborhood the vote is named for).
Consequences: on Friday at 10pm, "Fits everyone" on 47% of options instead of 59%, a taste reason on 94% instead of 98%, and 2.7 kinds a vote instead of 3: a somewhat weaker match is the price of a short walk, on synthetic demo tastes; real groups will say whether it's the right trade. Swaps search the vote's ring first and widen only when nothing new is left there that nobody vetoed: without that, 25 swaps in a row ran out after 9 in Red Hook and 12 in Sunset Park while the wider ring had more. Undo by restoring one 1.8 km tier with the 3.5 km fallback and diversity 0.6 in `GROUP`, and `neighborhood: v.neighborhood` in `group.ts`.

## D-035 2026-12-19 The phone remembers skipped picks; events keep no place (Accepted)
Context: the fourth QA review (S2) found that impressions, which kept their place for 7 days, placed a person within 50 to 800 m of where they browsed "near me". That's the exposure D-031 removed from served lists. The same day, fixing the app's event delivery would have made it real: until then the app's impressions almost never reached the server.
Decision: the engine's memory of picks shown but skipped lives on the phone (`SeenPicks`). Each Tonight request sends `X-WTM-Seen: venueId:count,...` for places shown in the last 7 days with nothing done about them; the server ranks with it and never stores or logs it. Opening, saving, sharing or getting directions to a place clears it. Events keep no place at all (the `venue_id` column is dropped): type, surface, request id and rank, which is all `npm run quality` reads.
Why: D-012 promises that location used for discovery isn't stored, and a week of places shown near someone is a location trail. Nothing but this memory read an event's place.
Alternatives: keep places for 7 days and say so (a week-long trail, against D-012); drop fatigue (lists repeat week to week); keep places only when browsing an area (near me is the default, so fatigue would mostly stop).
Counting (after the architecture and fifth QA reviews): a place counts once per night it was shown (New York, 5am to 5am), at most 8 nights kept, and tonight's sightings are left out of the header until tomorrow. Counting every list load let reloads, vibe taps and relaunches reshuffle Tonight within one evening (QA: the first load's #1 was #6 on the next load). Places rated in the last week, from any screen, also skip it, as the old event query did. Request logs replace ids in paths, so they don't record which places someone opened either.
Consequences: the memory is per phone and resets on sign-out or a new phone. Only Tonight sends it, so the venue page and Friends lists no longer apply fatigue. The quality report can't say which places people acted on, as D-031 already chose. Verified: smoke checks that reported places rotate out and a malformed header changes nothing (120 pass); in the simulator three launches sent 0, 3, then 4 places, and opening one removed it. Undo: restore the column and the engine's event queries from git history.

## D-034 2026-12-19 Each night keeps the hours past midnight its own rule gives it (Accepted)
Context: the opening_hours parser lets a later rule replace earlier ones for the days it names, including the hours after midnight carried over from the night before. "Mo-Fr 16:00-04:00; Sa-Su 14:00-04:00" closed Friday at midnight. 355 of the 927 venues with hours lost their hours past midnight on at least one night: 136 on Thursday, 172 on Friday, 190 on Saturday. So the app said "Closes at midnight" for bars open until 4am, and left them out after midnight.
Decision: the venue build gives each night exactly the hours past midnight that the rule in force at 11:59pm gives it, parsed on its own. A day's own hours from midnight ("Fr-Su 00:00-05:00"), or running on from the night's, stay as written. `nyc-venues.json` was rebuilt from the same OpenStreetMap snapshot, so nothing else changed.
Why: mappers write one rule per group of nights and mean each to run as written. Nobody writing "Sa-Su 14:00-04:00" means Friday closes at midnight. The parser's reading is consistent, but wrong for nearly every bar it touches.
Alternatives: keep the parser's reading (wrong on the busiest nights); turn ";" into "," (breaks real exceptions such as "Mo-Su 17:00-02:00; Su 17:00-24:00"); hand-parse the syntax (D-021 rejected that).
Consequences: 925 venues have hours (two more now count as unknown, with a day over 20 hours: one opens at 7:45am, one is a typo for 6:30pm); 439 count as late-night (was 405). Engine report on reseeded demo data: the account with friends gets friend reasons on more picks (Friday 10pm 70% to 90%, Saturday 3am 30% to 60%). A new account is unchanged except Saturday 3am, where reasons fell from 70% to 50% because more plain bars are now rightly open then. The demo seed's background activity follows the late-night tag, so part of the shift comes from the seed, not the engine. Tests: `prisma/build-venue-data.test.ts`. Undo: remove `keepNightsWhole` and rebuild.

## D-033 2026-12-19 The map's overlay text stops growing at the first accessibility size (Accepted)
Context: at the largest text size, the map's header, chips and card covered almost all of the map (UX review, third pass).
Decision: on the map only, the header, vibe chips, the row of cards and the Undo bar follow Dynamic Type up to the first accessibility size (`.accessibility1`), and the cards switch to their compact style at accessibility sizes. The list keeps full Dynamic Type. Scrolling screens always keep full Dynamic Type: don't copy this cap onto them.
Why: a map with no map showing is useless, and the list is one tap away with the same picks in the same order, at any text size.
Alternatives: hide the controls at large sizes (loses area and vibe, which the review asked to keep); a sheet over the map (more work, and it still covers the map).
Consequences: at the largest sizes the map's overlays read a step smaller than the rest of the app. Undo: remove the `.dynamicTypeSize(...)` caps in `TonightMap.swift` and in the map header and Undo bar in `TonightView.swift`.

## D-032 2026-12-19 Sign-in limits: per number and address, per number, per address (Accepted)
Context: the second QA review found ten wrong passwords from anywhere locked the owner out, so the per-number limit became per number and address. The third review found that left guesses spread over many addresses unlimited.
Decision: three limits on sign-in: 10 tries per 15 minutes per number and address, 100 an hour per number from any address, and 50 per 15 minutes per address. Past any of them the answer is 429 `TOO_MANY_ATTEMPTS`.
Why: one person on one network can't lock the owner out (it takes 100 tries from at least 10 addresses), and spread-out guessing is capped at 2,400 tries a day per number.
Alternatives: per number only (anyone locks anyone out with 10 tries); per number and address only (unlimited spread-out guessing); CAPTCHAs or verification codes (need a provider, B-24).
Consequences: someone with many addresses can still lock an owner out for up to an hour (verified: after 110 wrong tries from 11 addresses, the owner got 429 from a new address). Limits live in memory, so a restart resets them (D-002). The real fix is B-24: verification codes or Sign in with Apple, and a password reset.

## D-031 2026-12-19 Keep the lists the engine served, for 90 days (Accepted)
Context: D-016's events record what was on screen and what people did, but not what the engine ranked or why. So there was no way to ask whether picks that say "Maya loved it" get acted on more than "Matches your taste", or whether people act on the first pick or the fifth.
Decision: every recommendation request stores the list it served (`served_lists`, keyed by the request id the app already sends with impressions and actions): mode, night phase, anchor kind (location, or the area's slug; never coordinates), vibe, candidate count, and the ranked venue ids with their reason kinds. Kept 90 days and pruned with events. `npm run quality` joins lists to actions: per list kind, how often a pick was opened, saved, planned or hidden and the mean reciprocal rank of the first pick acted on; per reason kind, how often picks showing it were acted on.
Why: measuring quality by what people do (D-016) needs the denominator: what was offered, at which rank, with which reasons. Logging on the server is complete (impressions depend on what the app scrolled past) and costs one insert per list.
Alternatives: logging scores (internal, and an invitation to tune on noise); an analytics SDK (sends user data to a third party; the founder's call).
Consequences: one row per Tonight load; a person's rows go with their account. If volume grows, aggregate nightly (B-33). Verified 2026-12-19: rows are written with no coordinates, and the report runs on them (test traffic only).
Update (2026-12-19, third QA review): the places in a "near me" list, ranked partly by distance, placed a person to within 70 to 450 m. A served list now keeps only each rank's reason kinds, with no places. Actions carry the rank of the pick they came from (the app sends it when a pick is opened, saved, planned or hidden), so `npm run quality` reports by rank and reason kind. After 7 days an event forgets its place (`EVENTS.VENUE_DAYS`); the engine looks back only 7 days, so ranking loses nothing. Rows are still deleted at 90 days. Cost: the report can say which ranks and reasons work, not which places. Update (fourth QA review): impressions still placed people for those 7 days, so events now keep no place at all and the memory of skipped picks moved to the phone (D-035). Verified: a new list held no venue ids; an open, save and plan from the third pick recorded rank 3; an 8-day-old event lost its place while a 6-day-old one kept it.

## D-030 2026-12-19 Before the evening, Tonight means the evening ahead (Accepted)
Context: at 11am Tonight hid every bar opening more than 3 hours later, so most picks were places with unknown hours; after 4am it still recommended places with unknown hours, and the UX review caught it offering closed places after hours.
Decision: Tonight has two phases. From 4pm to 4am the night is live and the old rules hold (closed places out; places opening more than 3 hours later out, sooner ones down-weighted; closing soon down-weighted). From 4am (last call in New York) to 4pm, Tonight means the evening ahead: a place counts if it's open at any time from 4pm to 4am, scored as at prime time on tonight's weekday, and the list says so ("Bars are closed now. These picks are for Saturday night." until 6am, then "Picks for tonight, including places that open later."). Venue detail says whether a place opens again tonight (`openTonight`), and the app shows "Closed tonight" instead of "I'm going tonight" when it doesn't, and warns when a place closes before you'd get there. Plans made after 4am last until 5am the next day. Explore always uses the live rules. Separately, when the first pick has no reason but one of the next two does, that one moves up.
Why: in a going-out app, someone opening Tonight at 11am is planning tonight, not looking for what's open now. `npm run eval` (East Village, top 10), before and after: a new account at 4:30am went from 0% to 100% of picks with known hours and from 70% to 80% with reasons; at 11am from 30% to 100% known hours; the demo account at 4:30am from 0% to 80% known hours and 90% to 100% with reasons. Evening rows were unchanged.
Alternatives: a Now/Later switch (one more control before any value, when the clock already says which one people mean); daytime picks (WTM isn't for coffee); an empty state after 4am ("come back tonight" is a dead end for someone planning).
Consequences: at 3pm a bar opening at 5pm ranks like an open one, and the notice explains why. Places with unknown hours still show during the day at the prime-time discount (10%). What would change it: people opening Tonight in the morning and not acting on evening picks, or asking for daytime places. Tunables: `NIGHT` in `constants/recommendation.ts`.

## D-029 2026-12-19 Venue kinds and closures from Foursquare OS Places (Accepted; flagged for veto)
Context: OpenStreetMap called 64% of venues a plain "bar" and only 7 cocktail bars, so the cocktails, dive and wine chips were mostly hidden and a new account got a reason on 10 to 30% of picks (D-025). Foursquare publishes OS Places free under Apache 2.0: categories and closure dates, no hours.
Decision: at build time (`prisma/build-venue-data.ts`), high-confidence Foursquare matches (1,620 venues; matcher in `prisma/foursquare/`) (1) give a kind to venues OSM calls only "bar" (554): the first Foursquare label with a kind, in Foursquare's order, with Night Club counted only as its main label; OSM's specific tags win; (2) add features from labels that say where or for whom (rooftop, gay bar, piano bar, pool hall); (3) drop places Foursquare marks closed (112) unless an OSM mapper confirmed them later. Same pass: a day open more than 20 hours is an OSM typo, so hours unknown (8 venues); same-name records within 50 m are one place (3); a coffee shop tagged as a bar is dropped. The diversity re-rank no longer exempts plain "bar", which now pushed every labeled place below unlabeled bars.
Why: `npm run eval` (East Village, top 10), before and after: a new account (cocktails, wine) on Friday at 10pm went from reasons on 10% of picks to 80%, and from 2 kinds of place to 4; its cocktails chip went from 4 places at a 79 minute median walk to 10 places at 5 minutes. An account with friends went from 1 or 2 kinds to 4 to 6, with reasons still on 100%. It's free, adds no runtime dependency, and sends no user data anywhere. A spot check of 30 random category changes: all matched the right place, and the new kind was plausible for 18 of the 22 that could be judged.
Alternatives: a paid source (Google Places or Foursquare's API: hours, photos, fresher data; money and a founder decision, still open in BACKLOG); taking Foursquare's kind for pubs too (about half of the pub to cocktail bar changes looked wrong); importing the places Foursquare has and we don't (no hours, noisy).
Consequences: the release is from February 2025, so closures since then rely on OSM, and some closures may be wrong (a bar that reopened). Venue reports ("closed", "not a bar") are the correction loop. Friend-backed picks in the demo account's top 10 fell from 70 to 80% to 20 to 70% depending on the night: taste matching finally has real categories, and by D-013's weights one friend's love is worth about a strong taste match. Watch what real people act on; raise the social weights if friends' places win. License: Apache 2.0, notice and license kept in `prisma/data/`, credited in Settings, on venue detail and on the vote page. The matcher needs Python and duckdb (dev only). Undo: delete `fsq-places.json` and rebuild.

## D-028 2026-12-19 Browsing an area stays in its borough (Accepted)
Context: browsing Williamsburg ranked a Manhattan bar second. The search was a 3 km circle around the area's center, widened to 6 km, which crosses the East River. Group votes named for an area did the same. The new area table in `npm run eval` showed a demo account browsing Dumbo got 10% of its top 10 in Brooklyn and none in Dumbo, at a 2.7 km median distance.
Decision: browsing an area (not "near me") searches only that area's borough, within 1.5 km of its center (about a 20 minute walk), widening to 3 km in the same borough when fewer than 25 places turn up. Group votes named for an area keep to its borough, swaps included. "Near me" is unchanged: someone standing in Williamsburg may well take the L into Manhattan.
Why: an area's name is a promise about where the places are, and in New York the rivers are the real barrier. Boroughs approximate them, and every venue has one.
Alternatives: water polygons or transit-aware distance (needs data and work); a steeper distance decay alone (bounded: distance is 22% of the score, so taste and friends still pulled picks 2.5 km away).
Consequences: Dumbo went to 100% in Brooklyn, 60% in Dumbo itself, at a 0.5 km median; Williamsburg from 80% to 100% in Brooklyn. Tunables: `SEARCH.AREA_RADIUS_M`, `SEARCH.AREA_MIN_CANDIDATES`. A neighborhood split by a borough line (Ridgewood) is already two areas.
Update (2026-12-19, second QA review): a vibe chip in an area searched 6 km, so "Cocktails" in Dumbo listed places up to 6 km away. An area now keeps its own radius with or without a vibe, the same places its chips are counted from: Dumbo with cocktails went from places 23 to 93 minutes' walk from its center, none in Dumbo, to 4 places within 23 minutes.

## D-027 2026-12-19 Who a group vote names, and the 3-person floor (Accepted)
Context: the 2026-12-19 QA review found a group vote showed a voter's name to someone who had blocked them, the public vote page named members, and a place tag counted by one person (including a blocked one) was shown.
Decision: in a group vote you see the names of yourself, your friends (never across a block), the organizer, and guests who typed a name on the public page. Everyone else is a count (`otherVoterCount`, `otherWaitingCount`). The public page names no member and shows no user ids. A block between you and the organizer hides the vote from you, and locking a vote gives "I'm in" only to voters still friends with the organizer. Place tags show only once 3 people said the same thing, not counting anyone blocked either way; the same floor applies to the "good for groups" reason, and people blocked by or blocking any member don't shape a vote's options. The unused per-member columns (`vibes`, `origin_*`) are dropped: less stored about guests.
Why: D-015's rules (blocks hide both ways, friends of friends are never named) hold inside a vote too, and a vote mixes the organizer's friends, who may not know each other. The organizer's name already heads the vote, and guests chose a name for a public page.
Alternatives: name everyone in a vote (leaks names to strangers and across blocks); name no one (friends' votes are the useful signal).
Consequences: the app shows "Maya and 2 others", or "1 vote" when no voter can be named. Both fields are additive. Undo the column removal by re-adding the columns (every row held defaults).

## D-026 2026-12-19 One commitment per night (Accepted)
Context: making a plan silently replaced the plan you had, and "I'm in" on a friend's plan left you committed to your own as well (UX review, 2026-12-19).
Decision: you hold at most one commitment a night: your own plan, or one friend's plan you joined. Making or joining a plan while committed elsewhere asks first ("Switch your plan?"), then releases the old one (deletes your plan or leaves your friend's) and moves the next-day reminder. The app enforces this (`Core/PlanActions.swift`); the server already replaces your own plan when you create one.
Why: friends act on where you say you're going, so two "going" signals mislead them, and the check-in reminder has to point at the place you actually went.
Alternatives: allow several plans (confusing for friends, and nothing suggests people want it).
Consequences: the server doesn't yet refuse a join while you hold another plan, so another client could create both (BACKLOG).
Update (2026-12-19): the server enforces it now. Making or joining a plan releases your other commitments in the same transaction (`services/plan.service.ts`), so the app no longer releases first (a failed request used to leave you with nothing). Locking a group vote commits only the organizer: it used to put every voter on the plan, including people who voted for another place and people already going elsewhere. Members now see the organizer's plan on the vote and say "I'm in", which asks first if it replaces theirs. Nothing commits a person but their own tap.
Update (2026-12-19, third QA review): two requests at once could both pass the check, leaving two commitments. Every commitment change now locks the person's row first (`lockPerson`), so one person's changes run one at a time (verified: five trials each of a double "I'm going", two joins, and a plan plus a join). When the organizer of a locked vote later leaves its plan, the vote says "Plans changed" in the app and on its link (`planEnded`), without naming where they went instead, so nobody heads to a place nobody is going to.

## D-025 2026-12-19 Cold start: every pick says why (Accepted)
Context: the offline evaluation (`npm run eval`) showed a new account got a reason on 10% of prime-time picks; vibe chips could return places over an hour's walk away; places with unknown hours ranked like open ones at 3am.
Decision: (1) the venue's own facts ("Live music", "Pool or darts", "Shows the game") become reasons when nothing personal applies, at most two per pick; (2) a vibe filter needs evidence of at least 0.3 and searches 6 km without widening further; (3) a vibe chip shows only when at least 3 places for it are within 2.5 km tonight (`availableVibes`); (4) unknown hours cost 10% before midnight, 20% at 12 to 2am and 40% after 2am; (5) each taste reason carries its vibe, so the app shows a matching icon; (6) the app shows "Make these picks yours" when fewer than 3 of the top 10 picks have a personal reason, opening the places-you-love picker.
Why: "why is this place relevant to me?" is one of the three questions WTM must answer, and a new user decides on their first list whether to come back.
Alternatives: a curated house list for new users (needs the founder's curation; BACKLOG), a learned model (no data yet, and premature).
Consequences: tunables in `constants/recommendation.ts` (`VIBE_FILTER`, `ADJUST.HOURS_UNKNOWN`). Result (`npm run eval`, 2026-12-19): with any history (favorites or friends) 100% of picks carry a reason; a brand-new account in the East Village still gets one on only 10 to 30%, because most nearby places are tagged only as "bar" and a generic reason ("Open till 4am", "2 min walk") would repeat what the card already shows. The limit is venue data (D-017): OpenStreetMap tags almost no cocktail bars as such, so that chip is often hidden. Update: Foursquare's open categories (D-029) took a new account to reasons on 50 to 90% of picks; a curated house list is still in the backlog.

## D-024 2026-12-19 Colors and design tokens live in code (Accepted)
Context: compiling color sets in the asset catalog needs the iOS 26.5 simulator runtime, which isn't installed on this Mac, and the design rules said to use the catalog.
Decision: colors (light and dark values), spacing and radii live in `Design/Theme.swift`, each color with its contrast ratio in a comment.
Why: the app builds on this machine without a multi-gigabyte runtime install, and color changes are reviewable in diffs.
Alternatives: install the runtime (the founder's machine and time), keep the catalog.
Consequences: Xcode's color previews don't show these. If the project moves back to the catalog, Theme.swift is the source of truth.

## D-023 2026-12-19 API v1: one contract for the rebuilt app (Accepted)
Context: the April API under `/api` converted between snake_case and camelCase in middleware, took coordinates in query strings, and returned scores.
Decision: everything is under `/api/v1`, with camelCase JSON end to end (the case-converter middleware is gone). Location arrives only in an `X-WTM-Location: lat,lng` header, rounded by the app to 3 decimals (about 100 m), read by `requestLocation(req)`, never stored or logged. Responses carry reasons, never scores. Hours have one shape: `{ state, label, minutesUntilChange }`.
Why: coordinates in URLs end up in proxy and server logs, and the header keeps them out (D-012). Removing the converter closed a class of 500 errors on unusual keys found in QA. A version prefix lets a future breaking change ship beside installed builds.
Consequences: the April app can't talk to this API; it was replaced (D-022).

## D-022 2026-12-19 Rebuild the iOS app rather than refactor it (Accepted)
Context: the April app's tabs (For You, Close Friends, Profile) were built for passive presence and close-friend locations (removed, D-011), demographic matching (removed, D-014) and a scored list, and the API contract changed (D-023).
Decision: a new SwiftUI app in the same Xcode project and bundle id, with three tabs: Tonight, Friends and You. Onboarding is vibes, then location explained before the prompt, then places you love. The design system is in code (D-024). The April screens were deleted (they remain on `main`).
Why: nearly every screen's job changed, so refactoring would have kept April's structure (three views of about 600 lines, a DTO layer, location heartbeats) for no benefit.
Preserved: the Xcode project and bundle id (signing and installs), the Keychain token, and the `@Observable` app-wide state pattern. Rebuilt: everything else. The project now uses a synchronized folder, so new files need no project edits.
Alternatives: refactor screen by screen (slower, and the screens' jobs no longer exist).

## D-021 2026-12-19 opening_hours as a dev-only dependency (Accepted)
Decision: parse OpenStreetMap opening hours with the `opening_hours` npm package (v3, LGPL-3.0, actively maintained) inside the data build script only. The server reads the pre-parsed weekly schedule.
Why: the syntax (rules, ranges, past-midnight, holidays) is too rich to hand-parse reliably, and keeping it out of the runtime keeps the server's dependencies small.
Consequences: re-run `npm run data:venues` after changing the parsing rules.

## D-020 2026-12-19 The group vote page is served by the API (Accepted)
Decision: `/p/:token` is a single self-contained HTML page from Express, same origin as `/api/public/picks/:token`. No framework, no cookies, no analytics; strict CSP; all text set with textContent.
Why: people without the app must be able to vote from a group chat link (the growth loop in D-010), and a page this small doesn't justify a web stack.
Alternatives: an App Clip (needs the Apple Developer account and associated domains: later), a separate web app (more to deploy).
Consequences: the vote link only works where the API is reachable, so it needs hosting before anyone outside this Mac can use it (ask first).

## D-019 2026-12-19 Tests run on node:test (Accepted)
Decision: unit tests use Node's built-in runner through ts-node (`npm test`); `npm run smoke` drives a running server through every endpoint family and the privacy rules.
Why: no new dependency. Vitest 5 requires Node 22 or 24 and its install crashed npm on this Mac's Node 23.
Consequences: if the project moves to an LTS Node, Vitest is a fine upgrade; the tests are plain `assert`.

## D-018 2026-12-19 New migration baseline for the revival (Accepted)
Decision: the five April migrations and `venue_model_overhaul.sql` were replaced by one baseline migration for the new schema.
Why: no database depended on them (the local DB was gone and nothing was deployed), the April history couldn't be replayed cleanly (the overhaul SQL was run by hand), and the schema changed almost entirely.
Consequences: they remain on `main` (`837091c`). Any future DB starts from the baseline.

## D-017 2026-12-19 Venue data from OpenStreetMap (Accepted for development; production source is the founder's call)
Decision: seed NYC nightlife from OpenStreetMap through Overpass, transformed by `prisma/build-venue-data.ts` and committed as `prisma/data/nyc-venues.json` with ODbL attribution.
Why: `bars.csv` (Google Places export) is gone and paid sources need an account and money. OSM gives 1,947 venues with hours for about half, free.
Alternatives: Google Places (photos, ratings, hours; metered), Foursquare (paid tiers), hand curation (doesn't scale, but the best launch-neighborhood quality).
Consequences: no photos, prices or ratings; two thirds are a plain "bar". Venue taste also learns from fans' vibes (D-013). Hours shown only when known. Users can report wrong data. Update: Foursquare's free open data now supplies kinds and closures on top of OSM (D-029); 1,831 venues as of 2026-12-19.

## D-016 2026-12-19 Measure recommendations by what people do, keep events 90 days (Accepted)
Decision: an `events` table logs impressions (from the app) and actions (server-side: open, save, rate, dismiss, plan, join), tied to the list's `requestId`. No coordinates. Rows older than 90 days are deleted daily.
Metrics: north star is locked group picks plus plans per weekend. Recommendation quality: per impression, the save rate and the plan or "been" rate within 48 hours; dismiss rate as the guardrail; weekly returning deciders. Clicks alone don't count.
Consequences: tuning weights from data becomes possible once there is traffic. No analytics SDK (that would need the founder's OK).

## D-015 2026-12-19 Social graph semantics and visibility (Accepted)
Decision: friends are accepted Friendships with no block either way. Pending carries no signal and grants no visibility. Declining, cancelling and unfriending delete the row (silent). Requesting someone who requested you accepts. A block hides both people from each other everywhere and removes the friendship. A user's saves and ratings reach friends only while `activityVisibility = friends`; `private` means used for their own picks only. Friends-of-friends are never named and count only from 3 distinct people. Mutual friends are shown only as the viewer's own friends. Plans are visible to the owner's friends regardless of activity visibility, because posting one is explicit.
Why: the founder's brief asked for precise semantics and no leaks through "some social connection".
Consequences: `scripts/smoke.ts` checks each rule.

## D-014 2026-12-19 Drop demographics and the preference quiz (Accepted, supersedes D-004)
Decision: remove college, industry, neighborhood and age buckets, plus the 10-question quiz. Onboarding asks for vibe chips (12) and a few favorite places. Birth date stays, used only for a 21+ gate and never shown.
Why: demographic crowd matching needs scale WTM doesn't have, feels creepy, and the original spec's college "caliber clusters" are elitist. Favorites and vibes give the engine real taste signal in under a minute.
Consequences: the April affinity matrices and bar profiles are gone (on `main`).

## D-013 2026-12-19 Recommendation engine v2 (Accepted, supersedes D-001)
Decision: score = weighted sum of eight 0..1 components: friends (loved, liked, saved, going tonight; weighted by taste affinity, aged), circle (anonymous friends-of-friends), taste (cosine of user and venue vibe vectors; venues also learn from fans' vibes), similar ("fans of X love it too", co-engagement), popular (city-wide, normalized), context (category by time of night and weekday), near (distance decay) and data quality. Weights differ by surface (tonight vs explore). Then multipliers for hours, your own history and fatigue, a diversity re-rank, and reasons from the components that contributed. Group picks blend everyone's fit (half average, half worst) and veto places anyone dismissed or rated meh. All tunables in `src/constants/recommendation.ts`.
Why: it works with zero friends (taste, popularity, time, distance) and gets better with every friend and rating, with a reason for each pick. Simple enough to tune by hand until events say otherwise.
Alternatives: keep D-001 (dead without live presence), learned ranking (no data yet).

## D-012 2026-12-19 Three separate kinds of location use (Accepted)
Decision: (1) private discovery: the app sends coordinates per request, only while in use; the server ranks with them and never stores or logs them. (2) Explicit sharing: a plan or a group pick says where you're going, never where you are; group anchors are rounded to about 100 m and labeled by neighborhood. (3) Venue social display: shows friends' saved, loved and planned activity at a place, never live presence. Without location permission, people browse by neighborhood.
Why: the founder's brief: using location for discovery must not imply sharing it.
Update (2026-12-19, second QA review): rounding wasn't enough. The vote stored the organizer's position to about 100 m, and the three walk times on the public page placed them within 21 to 42 m. A vote started "near me" now anchors to the nearest neighborhood within 3 km, read from the location header (coordinates in a body are ignored), and stores only that area's center; walk times are from it. Rerunning the reviewer's recovery script on three new votes found only the area centers, 470 to 650 m from the true points.
Update (fourth QA review): the places a person was shown now stay on their phone, and events keep no place (D-035).

## D-011 2026-12-19 Remove passive presence, Always location, close friends and the live map (Accepted, supersedes D-003, D-005, D-006, D-007, D-008)
Decision: delete the presence heartbeat and geofence check-ins, the close-friends tier and the live location map. The app asks only for When In Use location.
Why: the engine depended on many friends being out at the same moment with tracking on, a signal that doesn't exist at launch, while the privacy cost (Always permission, check-ins with no opt-out, a who's-here endpoint) hit every user on day one. Live location is a commodity (Find My, Snap Map, Life360), not a reason to pick WTM. Research: docs/discovery/2026-12-19-revival-strategy.md.
Consequences: the code is on `main` if a future, opt-in "we're here" for a plan's group is wanted.

## D-010 2026-12-19 What WTM is now (Accepted under the founder's mandate; flagged for veto)
Decision: WTM answers "where should we go tonight?" for someone in their 20s in NYC and their friends. Three things: Tonight (picks near you or in any neighborhood, with reasons), Group pick (three options fair to everyone, voted by link, no app needed to vote), and Friends (tonight's plans and the places your friends love). The taste graph (saves, ratings, vibes) is the engine's fuel, not the product.
Why: competitor research (docs/discovery/2026-12-19-revival-strategy.md) found friends' lists and rankings already owned by Beli, Corner and Snap, and nobody owning the walk-in group decision after 9pm. The vote link grows WTM through people without the app.
Alternatives: Beli for bars (crowded), a live friend map (commodity, creepy), the original passive presence model (D-011).
Consequences: success is measured in locked group plans per weekend (D-016).

## D-009 2026-12-18 Restructure the Claude Code setup and docs (Accepted)
Context: the old CLAUDE.md was 41 KB of reference, status and history, and parts of it were wrong (see CURRENT_STATE.md issue 16).
Decision: a short CLAUDE.md plus `.claude/rules`, `.claude/agents` and `.claude/skills`. Reference material moved to `docs/ARCHITECTURE.md`, and status to `docs/CURRENT_STATE.md`. `RECOMMENDATION_SPEC.md` moved to `docs/`; `WORKLOG.md` and `CLOSE_FRIENDS_MAP_AUDIT.md` moved to `docs/archive/`.
Why: the founder asked for a durable operating setup. Always-loaded context should be small and true.
Consequences: the old CLAUDE.md is in git at `837091c`. The file moves are Claude's call and easy to revert with `git mv`.

## D-008 2026-04-12 Roaming location gets its own table (Superseded by D-011)
Decision: a `UserLocation` table (1:1 with user) instead of extending `Presence`.
Why: Presence's `@@unique([userId, venueId, active])` constraint "is load-bearing for the bar-check-in flow" (`docs/archive/CLOSE_FRIENDS_MAP_AUDIT.md`, risk 1).

## D-007 2026-04-12 Location sharing is all-or-nothing and mutual (Superseded by D-011)
Decision: if you don't share, you can't see. The server returns 403 `SHARING_DISABLED`, and opted-out users' coordinates are never stored.
Why: "you share to see" (schema comment and opt-in copy). Keeping the data out of the DB is a "cleaner privacy posture" (`presence.controller.ts` comment).

## D-006 2026-04-12 30-minute staleness for close-friend locations (Superseded by D-011)
Decision: `LOCATION_STALE_MINUTES = 30`, versus 15 min for venue presence.
Why: roaming updates come with significant-location-change events, "which can go quiet for a while when the user is stationary" (`constants/presence.ts`). The April audit had recommended reusing 15 min.

## D-005 2026-04-12 Poll the close friends map every 30 s; no push or WebSockets (Superseded by D-011)
Why: "30s is acceptable latency... Push would require a whole new infra layer" (`docs/archive/WORKLOG.md`).

## D-004 2026-04-12 Closed-set demographics (Superseded by D-014)
Decision: drop high school, replace employer with industry, and limit neighborhood to an NYC id list (`constants/demographics.ts`).
Why: "Swap free-text demographics for closed-set dropdowns" (migration `20260412200000_refactor_user_demographics`). Fixed ids keep the affinity matrices meaningful (inference).

## D-003 2026-04-12 Delete stale presence rows instead of flagging them inactive (Superseded by D-011)
Why: two inactive rows for the same user and venue would collide on the unique key (`jobs/presence-cleanup.ts`).

## D-002 2026-04-12 In-process jobs and caches (Accepted)
Decision: `setInterval` jobs and in-memory `Map` caches inside the API process.
Why: an in-memory cache is "fine at MVP scale", and "Moving to a horizontally-scaled deploy means swapping this for Redis" (`services/friend-tier-cache.ts`).
Consequences: running more than one server instance needs a new decision.

## D-001 2026-04-12 Recommendation score = 0.60 social + 0.30 crowd + 0.10 barfit (Superseded by D-013)
Source: `docs/RECOMMENDATION_SPEC.md`, `constants/recommendation.ts`. Why these weights: not recorded.
Consequences: with few users the score is mostly empty, and ranking falls back to distance (see PRODUCT.md, tension 1).
