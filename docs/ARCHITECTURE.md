# Architecture

Reference map of the system as it is in code, verified against the source on 2026-12-19 (the revival rebuild). Update it when you change endpoints, schema, jobs or app structure. If this file and the code disagree, the code wins: fix this file.

## Shape

```
iOS app (SwiftUI) --JSON, Bearer JWT, X-WTM-Location header--> Express API (TypeScript) --Prisma--> PostgreSQL
                                                                |-- /p/:token  group vote page (HTML, same origin)
                                                                '-- in-process job and cache
```

- One API process. The daily event pruning and the city popularity cache live in memory, so they assume one instance (D-002).
- Not deployed. The app's API base URL defaults to `http://localhost:3000`; override it with the `-apiBaseURL` launch argument (`Core/AppConfig.swift`).

## iOS app: `WhatsTheMove/`

- One app target, `WhatsTheMove` (bundle id `com.ayo.WhatsTheMove`). iOS 18.5, Swift 5 language mode, no packages, no test target.
- The source folder is a synchronized group: files under `WhatsTheMove/WhatsTheMove/` compile without project edits.
- Permission strings: location When In Use only. Notifications are local only (the check-in reminder).
- Frameworks: SwiftUI, Observation, MapKit, CoreLocation, UserNotifications, Security.

```
WhatsTheMove/WhatsTheMove/
  App/
    WTMApp.swift           @main; creates Session and LocationService; sets the notification delegate
    RootView.swift         signed out -> welcome; not set up -> onboarding; else tabs; blocks too-old versions
    MainTabView.swift      Tonight, Friends, You; badge for requests; jumps to Tonight from a reminder
    DebugLaunch.swift      DEBUG launch arguments that reach any screen (CLAUDE.md lists them)
  Core/
    APIClient.swift        every request; /api/v1; location header; APIError; 401 signs out
    AppConfig.swift        API base URL, vote links, data attribution
    Models.swift           types decoded straight from the JSON (no DTO layer); reason icons
    Session.swift          @Observable: user, reference data (vibes, areas, tags), changeCounter
    LocationService.swift  @Observable: When In Use, one fix at a time, about 100 m accuracy
    KeychainStore.swift    the auth token
    EventLogger.swift      impressions, shares and directions by rank, no places, for measurement (D-016, D-035)
    SeenPicks.swift        picks shown in the last 7 days with nothing done, kept on the phone and sent as X-WTM-Seen (D-035)
    CheckInReminder.swift  next-day local notification, offered before the system prompt
    PlanActions.swift      your commitment tonight, switch wording, leaving; the server holds one per night (D-026)
    Directions.swift       walking directions in Apple Maps
  Design/
    Theme.swift            colors (light and dark), spacing, radii, venue-name font (D-024)
    Components.swift       button styles, Chip, Avatar, ReasonRow, HoursText, NoticeBar, state views
  Features/
    Tonight/   TonightView, PickCard, TonightMap (numbered pins over a swipeable card row, one card per pin), AreaPicker, CheckInCard
    Venue/     VenueDetailView, RateSheet (rating, tags, reports)
    Friends/   FriendsView, AddFriendsView, FriendListView, PersonView
    Group/     NewGroupVoteView, GroupVoteView
    You/       YouView, EditVibesView, SettingsView
    Onboarding/ WelcomeView, SignUpView, SignInView, OnboardingFlow, FavoritesPicker
```

```
WTMApp -> RootView
  signed out   WelcomeView -> SignUpView | SignInView
  not set up   OnboardingFlow: vibes -> location (explained first) -> FavoritesPicker
  signed in    MainTabView
    Tonight    TonightView: after-hours notice, plan banner, check-ins, picks (group vote row after the first) or map
               -> VenueDetailView -> RateSheet | report; AreaPicker; NewGroupVoteView -> GroupVoteView; FavoritesPicker
    Friends    FriendsView: requests, plans (join), group votes, friends' places
               -> VenueDetailView | GroupVoteView | FriendListView -> PersonView | AddFriendsView
    You        YouView: want to go, been, vibes -> EditVibesView | SettingsView (privacy, blocks, delete account)
```

State: `Session` and `LocationService` are injected with `.environment(...)`. Screen data is `@State`, loaded from `.task(id:)`. After a write, a screen calls `session.noteChange()`, and other tabs reload on `changeCounter`.

## Backend: `wtm-backend/whatsthemove-backend/`

Express 4, TypeScript (strict), Prisma 5, PostgreSQL, JWT auth with bcrypt passwords.

```
src/
  server.ts                     JSON limit 100 KB, request log without bodies, /health, /p/:token,
                                /api/v1/status, /api/v1 router, 404 and error envelopes, starts jobs (JOBS=off skips)
  routes/api.routes.ts          every /api/v1 path and its auth
  controllers/                  auth, user, friend, venue, recommendation, circle, plan, group-pick, event
  services/
    social-graph.service.ts     friends, blocks, visibility (D-015)
    plan.service.ts             one commitment per night: releaseTonight, after locking the person's row (D-026)
    venue-view.service.ts       the venue shape every endpoint returns, with hours
    recommendation/
      engine.ts                 gather candidates and signals, score, diversify, shape the response
      scoring.ts                pure: components, hours and history adjustments, reasons
      group.ts                  group picks: fair to everyone, vetoes
      diversify.ts, taste.ts    MMR re-rank; vibe vectors
  constants/recommendation.ts   every weight and threshold
  constants/taste.ts            vibes, venue features, rating and tag keys
  utils/                        geo, hours, http (requestLocation, input checks, errors), jwt, password,
                                prisma, rate limits, venue matching (for reseeds)
  jobs/retention.job.ts         hourly: events and served lists go after 90 days, vote anchors after voting,
                                plans and votes 30 days after their night (D-016, D-027, D-031, D-035)
  web/pick-page.ts              the group vote page (D-020)
prisma/
  schema.prisma, migrations/    baseline from 2026-12-19 (D-018) plus later migrations
  build-venue-data.ts           OpenStreetMap + Foursquare matches -> data/nyc-venues.json (D-017, D-021, D-029)
  foursquare/                   dev-only Python matcher that produces data/fsq-places.json
  seed.ts                       venues (upsert, deactivate, relink activity); --demo adds a fake social world
scripts/
  smoke.ts                      end-to-end and privacy checks against a running server
  eval-engine.ts                offline recommendation quality report
  quality-report.ts             what people did with served lists, by list and reason kind (npm run quality)
```

### Endpoints (`/api/v1`, Bearer JWT unless marked public)

| Area | Endpoints |
| --- | --- |
| Status | `GET /status` (public): minimum app version, service area |
| Auth | `POST /auth/register` (20 per hour per IP), `POST /auth/login` (50 per 15 min per IP, 10 per 15 min per number and IP, 100 an hour per number, D-032), public |
| Reference | `GET /meta`: vibes, categories, venue tags, areas (per borough), service area |
| Me | `GET`, `PATCH`, `DELETE /users/me`; `GET /users/me/lists`; `GET /users/me/blocks` |
| People | `GET /users/search`, `GET /users/:id`, `POST` and `DELETE /users/:id/block` |
| Friends | `GET /friends`, `POST /friends/requests`, `POST /friends/:id/accept`, `DELETE /friends/:id` |
| Picks | `GET /recommendations?mode=tonight|explore&area=&vibe=&limit=`; returns `availableVibes`, `phase` (`live` or `ahead`, D-030) and `notice` |
| Circle | `GET /circle`: friends' plans, group votes, friends' places ranked for you |
| Venues | `GET /venues/search`, `GET /venues/:id` (with `openTonight`, and `viewer.tags`: your own tags only); `PUT`/`DELETE` save, rating, dismissal; `PUT /venues/:id/tags` (409 `NOT_RATED` without a rating: tags go with one, and `DELETE` rating removes them); `POST /venues/:id/reports`. From a list, the app sends the pick's rank as `position`: a query on `GET /venues/:id`, a body field on save, dismissal and `POST /plans` (D-031) |
| Plans | `GET /plans`, `POST /plans`, `DELETE /plans/:id`, `POST` and `DELETE /plans/:id/join`, `GET /check-ins` |
| Group votes | `POST /picks`, `GET /picks/:id`, `POST /picks/:id/vote`, `/reroll`, `/lock`, `DELETE /picks/:id`; public: `GET /public/picks/:token`, `POST /public/picks/:token/vote` (300 reads and 30 votes a minute per IP). `POST /picks` takes an `area`, or "near me" from the location header (the nearest area within 3 km, D-012). Voters you can't see by name come back as `otherVoterCount` / `otherWaitingCount` (D-027). A locked vote carries `plan: { id, viewerIn }` for members who can join the organizer's plan (D-026), and `planEnded` when the organizer no longer has a plan there (public responses carry `planEnded`, never the plan). `/reroll` allows 20 swaps per 5 min per person and answers 409 `BUSY` when another swap changed the options first |
| Events | `POST /events`: impressions, shares and directions from the app |

Outside `/api/v1`: `GET /health` and `GET /p/:token` (the vote page).

Errors are `{ error: { message, code } }`. Codes the app may meet: `INVALID_INPUT` (text the database can't store), `INVALID_JSON`, `PAYLOAD_TOO_LARGE` (413), `INVALID_BIRTH_DATE`, `UNDERAGE`, `PHONE_EXISTS` and `HANDLE_EXISTS` (409), `TOO_MANY_ATTEMPTS` (429, sign-in, sign-up and account deletion) and `RATE_LIMITED` (429, public vote page), `UNKNOWN_AREA`, `ANCHOR_REQUIRED`, `INVALID_LOCATION`, `INVALID_QUERY` (400, such as a search over 100 characters), `NO_AREA_NEARBY`, `NOT_ENOUGH_OPTIONS` and `NO_MORE_OPTIONS` (422), `PICK_FULL`, `PICK_CLOSED` and `BUSY` (409; `BUSY` means a swap lost a race, so try again).

### Data model (`prisma/schema.prisma`)

- `User`: name, unique lowercase handle, phone, password hash, birth date (21+ gate only, never returned to others), vibes, `activityVisibility` (friends or private), onboarding state.
- `Friendship` (pending or accepted, one row per pair) and `Block`. Declines and unfriends delete the row.
- `Venue`: OpenStreetMap id, name, category, neighborhood and borough, coordinates, weekly hours schedule, features, address, website, phone, `active` (deactivated, never deleted).
- `Save`, `Rating` (loved, liked, meh), `Dismissal` (with a reason), `VenueTag` (what it was like), `VenueReport` (wrong data).
- `Plan` (one place tonight, expires at the end of the night) and `PlanJoin`.
- `GroupPick` (anchored to an area's center, cleared after voting), `GroupPickOption` (three, with stored reasons), `GroupPickMember` (app users and link guests, one vote each, at most 25).
- `Event`: impressions and actions tied to a request id and the pick's rank, with no place and no coordinates; rows are deleted after 90 days (D-016, D-031, D-035). Undo right after a hide deletes that hide's event.
- `ServedList`: each recommendation list as served (keyed by its request id): mode, night phase, anchor kind or area slug, vibe, candidate count, and each rank's reason kinds. No places and no coordinates; deleted after 90 days (D-031).
- Foreign keys to users cascade; foreign keys to venues restrict, so a reseed can't delete people's activity.
- Times are UTC in `timestamp without time zone` columns: Prisma writes them (checked: rows created at 12:56 UTC read 12:56). The database's own clock runs on New York time, so `now()`, `CURRENT_TIMESTAMP` and the columns' SQL defaults are 5 hours off from stored values. Raw SQL takes times as parameters from code and never inserts rows that rely on a default; no raw SQL today reads the clock or inserts (B-41). Switch the columns to `timestamptz` before any reporting in SQL.

### Location (D-012, D-023)

The app sends `X-WTM-Location: lat,lng`, rounded to 3 decimals, only on requests that rank by distance. `requestLocation(req)` reads it; nothing stores or logs it. Without it, a request names an `area` (neighborhood slug). A group vote is anchored to a neighborhood: the area chosen, or the nearest one to the location header; only that area's center is stored, and walk times are from it, so the public page can't place the organizer. Plans say where you're going, never where you are. Tonight requests also carry `X-WTM-Seen: venueId:count,...`, the places this phone showed in the last 7 days with nothing done about them; `requestSeen(req)` reads it for that ranking only, and nothing stores or logs it (D-035).

### Recommendation engine (D-013, D-025)

1. **Candidates**: venues within a radius of the anchor (3 km for tonight, widened to 6 km when thin; 2.5 km for explore; 6 km when filtering by a vibe near you). Browsing an area keeps to its borough, within 1.5 km of its center with or without a vibe, widening to 3 km when the area is sparse (D-028). Tonight has two phases (D-030): from 4pm to 4am it drops closed places and ones opening more than 3 hours out; from 4am to 4pm it means the evening ahead, keeping places open at any time from 4pm to 4am and scoring them as at prime time.
2. **Signals**: friends' loves, likes, saves and plans (weighted by taste affinity, aged); anonymous friends-of-friends (counted only from 3 people); the viewer's taste vector against the venue's (category, features and fans' vibes); co-engagement ("fans of X love it too"); city popularity; category by time of night; distance; data quality; how often the phone says it showed the pick lately with nothing done (Tonight only, D-035).
3. **Score**: a weighted sum of eight components with weights per mode, then multipliers for hours (unknown hours cost more as the night gets later), the viewer's own history and fatigue.
4. **Diversity**: an MMR re-rank so the list isn't ten of the same kind on one block (plain "bar" counts as a kind, D-029).
5. **Reasons**: from the components that moved the score, strongest first. A reason shared by 40% or more of the list is dropped, except one fallback. Venue facts fill in when nothing personal applies. With a vibe chip, a place that's in the list on its crowd's word says so ("Popular with people into wine"), and, after the 40% rule, so does a tagged one left with nothing to say, when at least 3 people into that vibe loved, liked or saved it, net of those who rated it meh (`VIBE_FILTER.CROWD_REASON_MIN_PEOPLE`). When the first pick has no reason but one of the next two does, that one moves up. No scores leave the server.
6. **Response**: picks with venue, hours, distance and walk, reasons, friends involved, and the viewer's state; plus `availableVibes` (chips with at least 3 places within 2.5 km tonight).

Group picks search within 1 km of the meeting point (about 16 minutes on foot), widening to 1.8 and then 3.5 km only when fewer than 8 places there are open for the night (D-036). They score each member separately and blend half the average with half the worst fit, veto places anyone dismissed or rated meh, ignore people blocked by or blocking a member, keep to the borough of an area they're named for, and return three options, usually of different kinds (sharing a neighborhood doesn't count against them). Locks take a row lock on the vote. A swap searches first, then locks the vote only to check that the options haven't changed meanwhile, retrying once. Locking makes it the organizer's plan only; members say "I'm in" (D-026), and if the organizer later leaves that plan the vote reports `planEnded`.

### Measurement (D-016)

`events` holds impressions from the app and actions recorded server-side (open, save, rate, dismiss, plan, join), joined by `requestId`. `npm run eval` is the offline check: reason coverage, personal and friend reasons, known hours, walk times and variety, for demo users at fixed times of the week (including 4:30am, 11am and 3pm), plus how well area browsing stays in the area. `served_lists` keeps each list's reason kinds by rank, and actions carry the pick's rank, with no places or coordinates (D-031). `npm run quality` reports, per list kind, how often a pick was opened, saved, planned or hidden and the mean reciprocal rank of the first pick acted on, and per reason kind how often picks showing it were acted on.

### Venue data (D-017)

OpenStreetMap through Overpass, plus Foursquare OS Places matches (`prisma/data/fsq-places.json`) for kinds of bar and closures (D-029), transformed by `prisma/build-venue-data.ts` into `prisma/data/nyc-venues.json` (1,831 places, 925 with hours), seeded by `npm run db:seed`. The build also drops impossible schedules (over 20 hours a day) and duplicates, and keeps each night's hours past midnight whole, as its own rule gives them (D-034; tests in `prisma/build-venue-data.test.ts`). Attribution for both sources is shown in Settings, on venue detail and on the vote page; `prisma/data/README.md` has the licenses and rebuild steps.
