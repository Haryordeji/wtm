# Roadmap

Milestones, not tasks; tasks live in BACKLOG.md. Claude maintains this file under the founder's mandate (CLAUDE.md), and the founder can veto any direction.

Last updated: 2026-12-19.

## M0. Operating system (done, 2026-12-18)

Claude Code configuration, docs, specialist agents and skills, so any session can pick up the work.

## M1. Revive and verify (done, 2026-12-19)

The local environment runs end to end again: Postgres, 1,947 OpenStreetMap venues at the time (D-017; 1,831 after D-029), a demo social world, and the app in the simulator. The April privacy problems are gone with the features that caused them (D-011).

## M2. Choose the wedge (decided 2026-12-19; flagged for the founder's veto)

WTM answers "where should we go tonight?" for a friend group in NYC (D-010): Tonight (picks with reasons), Group pick (three fair options, voted by link) and Friends (plans and the places friends love). The engine (D-013), the social graph rules (D-015) and the location model (D-012) follow from it, and the iOS app was rebuilt around it (D-022).

## M3. Polish the core loop (done 2026-12-19)

Goal: every journey is first-party quality and honest about what it knows.
- Six review passes (UX, QA, and an architecture review). The fourth and fifth had no must-fix findings, which met the exit; the sixth found one (tags outliving a removed rating) and it's fixed (`reviews/`).
- Cold start: every pick says why (D-025), helped by Foursquare's open categories (D-029).
- Area browsing stays in the area (D-028); group votes name only people you may see (D-027) and stay a short walk (D-036).
- Carried into the backlog: pins for VoiceOver (B-29), reasons in a vibe-filtered list (B-46, partly done). The map's first view (B-45) is done.

Exit (met): a ux-critic and qa-reviewer pass with no must-fix findings.

## M4. Real people on a real night (proposed; blocked on founder decisions)

Goal: the first friend group uses WTM on an actual night out.
- Founder decisions: venue data (OpenStreetMap or paid), launch neighborhoods, hosting and a domain, the Apple Developer account, phone verification or Sign in with Apple, the first group.
- A hosted API with production config, the vote link on a real domain, a TestFlight build.
- A privacy policy and terms, linked from the app.
- Measurement on (D-016), so we see whether they come back.

Exit: one real group decides with WTM on two different weekends, and we know what they did.

## Later (parking lot)

- Push notifications for votes and plans (needs APNs and the developer account).
- Invite links, and a link preview for the vote page.
- Better venue categories from Foursquare's open data (being evaluated) or a paid source.
- A curated house list for new users and thin neighborhoods.
- Subway, ferry or cab times for picks past a walk. Ranking and cards count walks only (D-040, D-044), and a place's directions hand the trip to Maps. Needs transit data or a directions service, which would learn where people are: ask first.
- Precomputed candidates or a spatial index, when traffic needs it.
- A learned ranking model, once events give enough signal (D-013, D-016).
- A shared cache and job runner, once there's more than one server.
