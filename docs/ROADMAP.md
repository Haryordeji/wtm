# Roadmap

Milestones, not tasks; tasks live in BACKLOG.md. Each milestone is Proposed until the founder accepts it. Claude maintains this file and proposes changes, and the founder decides direction.

Last updated: 2026-12-18.

## M0. Operating system (done, 2026-12-18)

Claude Code configuration, docs, specialist agents and skills, so any session can pick up the work.

## M1. Revive and verify (proposed, next)

Goal: WTM runs end to end again, and we know what's actually true.
- Restore the local environment and test data (B-01).
- Fix the two verified privacy leaks (B-02, B-03).
- Run a full product review on the running app (B-04).

Exit: core journeys run in the simulator, CURRENT_STATE.md is re-verified screen by screen, and the review's top findings are ranked.

## M2. Choose the wedge (proposed)

Goal: one specific first user group and one job WTM does better than anything else for them, plus what to cut to get there.
- `/product-discovery` on the target group and the cold-start problem (B-05).
- Decide presence visibility and the permission model (B-06, B-07).

Exit: an accepted decision in DECISIONS.md, and this roadmap rewritten around it.

## M3. Real people on a real night (proposed)

Goal: the first group uses WTM on an actual night out.
- Hosted backend with production config, an API URL that isn't localhost, and a TestFlight build.
- Privacy basics shipped: visibility controls, When In Use first, a privacy policy.
- Minimal, privacy-respecting usage signal, so we learn whether people come back (needs a decision).

Exit: a defined number of real users (set in M2) use it on at least one night, and we know what they did.

## Later (unprioritized parking lot)

- Automated tests and CI (B-11, B-17).
- Spatial index for venues (PostGIS or a bounding box) once the venue count or traffic grows.
- Shared cache and job runner (e.g. Redis) once there's more than one server instance.
- Push notifications (friend request, close friend nearby).
