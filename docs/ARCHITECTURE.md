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
    EventLogger.swift      impressions, shares and directions for measurement (D-016)
    CheckInReminder.swift  next-day local notification, offered before the system prompt
    PlanActions.swift      one commitment per night (D-026)
    Directions.swift       walking directions in Apple Maps
  Design/
    Theme.swift            colors (light and dark), spacing, radii, venue-name font (D-024)
    Components.swift       button styles, Chip, Avatar, ReasonRow, HoursText, NoticeBar, state views
  Features/
    Tonight/   TonightView, PickCard, TonightMap, AreaPicker, CheckInCard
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
    Tonight    TonightView: plan banner, check-ins, group vote row, picks or map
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
  jobs/retention.job.ts         hourly: events after 90 days, vote anchors after voting, plans and votes
                                30 days after their night (D-016, D-027)
  web/pick-page.ts              the group vote page (D-020)
prisma/
  schema.prisma, migrations/    baseline from 2026-12-19 (D-018) plus later migrations
  build-venue-data.ts           OpenStreetMap + Foursquare matches -> data/nyc-venues.json (D-017, D-021, D-029)
  foursquare/                   dev-only Python matcher that produces data/fsq-places.json
  seed.ts                       venues (upsert, deactivate, relink activity); --demo adds a fake social world
scripts/
  smoke.ts                      end-to-end and privacy checks against a running server
  eval-engine.ts                offline recommendation quality report
```

### Endpoints (`/api/v1`, Bearer JWT unless marked public)

| Area | Endpoints |
| --- | --- |
| Status | `GET /status` (public): minimum app version, service area |
| Auth | `POST /auth/register` (20 per hour per IP), `POST /auth/login` (50 per 15 min per IP, 10 per number), public |
| Reference | `GET /meta`: vibes, categories, venue tags, areas (per borough), service area |
| Me | `GET`, `PATCH`, `DELETE /users/me`; `GET /users/me/lists`; `GET /users/me/blocks` |
| People | `GET /users/search`, `GET /users/:id`, `POST` and `DELETE /users/:id/block` |
| Friends | `GET /friends`, `POST /friends/requests`, `POST /friends/:id/accept`, `DELETE /friends/:id` |
| Picks | `GET /recommendations?mode=tonight|explore&area=&vibe=&limit=`; returns `availableVibes` |
| Circle | `GET /circle`: friends' plans, group votes, friends' places ranked for you |
| Venues | `GET /venues/search`, `GET /venues/:id`; `PUT`/`DELETE` save, rating, dismissal; `PUT /venues/:id/tags`; `POST /venues/:id/reports` |
| Plans | `GET /plans`, `POST /plans`, `DELETE /plans/:id`, `POST` and `DELETE /plans/:id/join`, `GET /check-ins` |
| Group votes | `POST /picks`, `GET /picks/:id`, `POST /picks/:id/vote`, `/reroll`, `/lock`, `DELETE /picks/:id`; public: `GET /public/picks/:token`, `POST /public/picks/:token/vote`. Voters you can't see by name come back as `otherVoterCount` / `otherWaitingCount` (D-027) |
| Events | `POST /events`: impressions, shares and directions from the app |

Outside `/api/v1`: `GET /health` and `GET /p/:token` (the vote page).

Errors are `{ error: { message, code } }`. Codes the app may meet: `INVALID_INPUT` (text the database can't store), `INVALID_JSON`, `PAYLOAD_TOO_LARGE` (413), `INVALID_BIRTH_DATE`, `UNDERAGE`, `PHONE_EXISTS` and `HANDLE_EXISTS` (409), `TOO_MANY_ATTEMPTS` (429, sign-in, sign-up and account deletion) and `RATE_LIMITED` (429, public vote page), `UNKNOWN_AREA`, `ANCHOR_REQUIRED`, `INVALID_LOCATION`, `NOT_ENOUGH_OPTIONS` and `NO_MORE_OPTIONS` (422), `PICK_FULL` and `PICK_CLOSED` (409).

### Data model (`prisma/schema.prisma`)

- `User`: name, unique lowercase handle, phone, password hash, birth date (21+ gate only, never returned to others), vibes, `activityVisibility` (friends or private), onboarding state.
- `Friendship` (pending or accepted, one row per pair) and `Block`. Declines and unfriends delete the row.
- `Venue`: OpenStreetMap id, name, category, neighborhood and borough, coordinates, weekly hours schedule, features, address, website, phone, `active` (deactivated, never deleted).
- `Save`, `Rating` (loved, liked, meh), `Dismissal` (with a reason), `VenueTag` (what it was like), `VenueReport` (wrong data).
- `Plan` (one place tonight, expires at the end of the night) and `PlanJoin`.
- `GroupPick` (anchor cleared after voting), `GroupPickOption` (three, with stored reasons), `GroupPickMember` (app users and link guests, one vote each, at most 25).
- `Event`: impressions and actions tied to a request id, no coordinates, deleted after 90 days (D-016).
- Foreign keys to users cascade; foreign keys to venues restrict, so a reseed can't delete people's activity.

### Location (D-012, D-023)

The app sends `X-WTM-Location: lat,lng`, rounded to 3 decimals, only on requests that rank by distance. `requestLocation(req)` reads it; nothing stores or logs it. Without it, a request names an `area` (neighborhood slug). Group vote anchors are rounded to about 100 m and shown by neighborhood. Plans say where you're going, never where you are.

### Recommendation engine (D-013, D-025)

1. **Candidates**: venues within a radius of the anchor (3 km for tonight, widened to 6 km when thin; 2.5 km for explore; 6 km when filtering by a vibe). Browsing an area keeps to its borough, within 1.5 km of its center, widening to 3 km (D-028). Tonight drops closed places and ones opening more than 3 hours out.
2. **Signals**: friends' loves, likes, saves and plans (weighted by taste affinity, aged); anonymous friends-of-friends (counted only from 3 people); the viewer's taste vector against the venue's (category, features and fans' vibes); co-engagement ("fans of X love it too"); city popularity; category by time of night; distance; data quality; recent impressions.
3. **Score**: a weighted sum of eight components with weights per mode, then multipliers for hours (unknown hours cost more as the night gets later), the viewer's own history and fatigue.
4. **Diversity**: an MMR re-rank so the list isn't ten of the same kind on one block (plain "bar" counts as a kind, D-029).
5. **Reasons**: from the components that moved the score, strongest first. A reason shared by 40% or more of the list is dropped, except one fallback. Venue facts fill in when nothing personal applies. No scores leave the server.
6. **Response**: picks with venue, hours, distance and walk, reasons, friends involved, and the viewer's state; plus `availableVibes` (chips with at least 3 places within 2.5 km tonight).

Group picks score each member separately and blend half the average with half the worst fit, veto places anyone dismissed or rated meh, ignore people blocked by or blocking a member, keep to the borough of an area they're named for, and return three different options.

### Measurement (D-016)

`events` holds impressions from the app and actions recorded server-side (open, save, rate, dismiss, plan, join), joined by `requestId`. `npm run eval` is the offline check: reason coverage, personal and friend reasons, known hours, walk times and variety, for demo users at fixed times of the week, plus how well area browsing stays in the area.

### Venue data (D-017)

OpenStreetMap through Overpass, plus Foursquare OS Places matches (`prisma/data/fsq-places.json`) for kinds of bar and closures (D-029), transformed by `prisma/build-venue-data.ts` into `prisma/data/nyc-venues.json` (1,831 places, 927 with hours), seeded by `npm run db:seed`. The build also drops impossible schedules (over 20 hours a day) and duplicates. Attribution for both sources is shown in Settings, on venue detail and on the vote page; `prisma/data/README.md` has the licenses and rebuild steps.
