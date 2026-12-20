# Engineering rules

Derived from the code as of 2026-12-19 (the revival rebuild). When code and these rules disagree, follow the code's established pattern and fix the rule. `docs/ARCHITECTURE.md` has the full map.

## General

- Follow the patterns already here. Don't introduce a new architecture (view models, repositories, DI containers, new state libraries) for one feature. Propose it to the software-architect agent first if you think the codebase needs it.
- Make the smallest change that fully solves the problem. Remove code you replace. Extract shared helpers on the third copy, not the second.
- Readable over clever. Comments explain why, not what. The repo's habit of explaining trade-offs in comments (see `services/social-graph.service.ts`) is good; keep it.

## iOS (`WhatsTheMove/`)

- SwiftUI only. Deployment target iOS 18.5, Swift 5 language mode, no third-party packages. Adding one follows the dependency rules at the end of this file.
- **Structure**: `App/` (entry point, root routing, tabs, debug launch arguments), `Core/` (APIClient, Session, LocationService, models, small services like reminders and plan actions), `Design/` (Theme, Components), `Features/<Area>/` (screens: Tonight, Venue, Friends, Group, You, Onboarding). The project uses a synchronized folder, so a new Swift file under `WhatsTheMove/WhatsTheMove/` compiles without editing `project.pbxproj`.
- **App-wide state**: two `@Observable` objects created in `WTMApp` and injected with `.environment(...)`: `Session` (the signed-in user, reference data such as vibes and areas, and `changeCounter`, which screens watch to reload after a change made elsewhere; call `noteChange()` after a write, or `noteListChange()` when the write changes what Tonight ranks on or who it names: vibes, favorites, friends, blocks) and `LocationService`. Read them with `@Environment(Type.self)`. Don't add singletons for screen state. `CheckInRequests` (notification taps) is the one small shared counter.
- **Screen state**: `@State` in the view. Load in async functions that call `APIClient.shared`, triggered from `.task(id:)` or `.refreshable`. Polling loops go inside `.task` so they cancel on disappear (pattern: `GroupVoteView`).
- **Networking**: every request goes through `Core/APIClient.swift`, against `/api/v1`. Types in `Core/Models.swift` decode the JSON directly (camelCase, ISO 8601 dates); there's no DTO layer. Location goes only in the `X-WTM-Location` header through APIClient's `near:` parameter, rounded to 3 decimals, never in a URL or body (D-012). Throw and handle `APIError`; a 401 signs out.
- **Files**: one main type per file, with a header comment that says why it exists, and `// MARK: -` sections. Extract subviews before a file passes about 500 lines.
- **Design system**: colors live in code in `Design/Theme.swift` (D-024). Shared pieces live in `Design/Components.swift`: button styles `.primary`, `.primaryCompact`, `.secondary` and `.secondaryWide`, plus `Chip`, `ReasonRow`, `HoursText`, `Avatar` and the loading, empty and error views. Use them rather than tinting system buttons with the accent, which fails contrast.
- **Debug launch arguments** (`App/DebugLaunch.swift`, DEBUG only) reach any screen or state for screenshots. Add one when you add a screen that's hard to reach.
- **Concurrency**: mutate UI state on the main actor. Don't add Sendable warnings.
- **Secrets**: the auth token lives only in the Keychain (`KeychainStore`). Never in UserDefaults or logs.
- **Privacy manifest**: `PrivacyInfo.xcprivacy` declares what the server stores about people and the required-reason APIs the app uses (UserDefaults, CA92.1). Update it with the change whenever either list grows; App Store Connect rejects uploads that use such an API undeclared.

## Backend (`wtm-backend/whatsthemove-backend/`)

- **Layers**: `routes/api.routes.ts` (paths and `authenticateToken`) calls `controllers/*.controller.ts` (validate input, query, shape the response), which use `services/*`: `social-graph.service.ts` (who counts as a friend, blocks, visibility), `venue-view.service.ts` (the venue shape every endpoint returns) and `services/recommendation/` (`engine.ts` gathers and ranks candidates, `scoring.ts` is pure scoring and reasons, `group.ts` group picks, `diversify.ts`, `taste.ts`). `constants/recommendation.ts` holds every weight and threshold; `constants/taste.ts` the vibes and venue features. Helpers in `utils/` (`http.util.ts` has `requestLocation` and the error envelope). Import Prisma from `utils/prisma.util`.
- **Naming**: kebab-case file names with a role suffix (`plan.controller.ts`); camelCase functions; SCREAMING_SNAKE constants and error codes.
- **API conventions**: REST under `/api/v1`; unauthenticated endpoints under `/api/v1/public`; the group vote page at `/p/:token` (D-020). camelCase JSON; errors as `{ error: { message, code } }` with honest status codes (400 bad input, 401 no or bad auth, 403 not allowed, 404 missing, 409 conflict, 413 too large, 422 valid but can't be done, 429 rate limited, 500 unexpected). Validate at the controller boundary. Closed sets live in `constants/` and their keys stay stable, because stored data uses them.
- **Location**: read only from the `X-WTM-Location: lat,lng` header with `requestLocation(req)`. Never accept coordinates in a query or body, and never store or log them (D-012). `X-WTM-Seen` (places the phone showed lately, read by `requestSeen(req)`) gets the same treatment: ranking only, never stored or logged (D-035). Request logs keep the method and the path with ids and vote tokens replaced (`redactPath`).
- **Responses**: never return internal scores. Reasons are the explanation. Hours use one shape everywhere: `{ state, label, minutesUntilChange }`, and unknown hours are never shown as open.
- **Back-compat**: an installed iOS build decodes these responses. Add fields freely, but don't rename or remove one until the iOS code that reads it has shipped a replacement.
- **Handlers**: async, with try/catch, `console.error('<Action> error:', error)`, and a 500 envelope. Never return stack traces or internal messages to clients outside development.
- **Database**: Prisma models in camelCase with `@map` / `@@map` to snake_case columns and plural tables; uuid ids; `createdAt` / `updatedAt`. Every `DateTime` is `@db.Timestamptz(3)`, or `@db.Date` for a calendar date like a birth date (`prisma/schema.test.ts` checks it, D-041), and SQL that does day or hour math names its zone (`AT TIME ZONE 'America/New_York'`). Foreign keys to users cascade; foreign keys to venues restrict, so reseeding can't silently delete people's activity. Use `prisma.$transaction` when several writes must agree.
- **Migrations**: every schema change goes through `npx prisma migrate dev --name <snake_case_name>` against the local DB, and the migration SQL gets committed. In a non-interactive shell `migrate dev` refuses to run: get the SQL from `npx prisma migrate diff --from-schema-datasource prisma/schema.prisma --to-schema-datamodel prisma/schema.prisma --script`, save it as `prisma/migrations/<UTC timestamp>_<name>/migration.sql`, then `npx prisma migrate deploy` and `npx prisma generate`. Never edit an applied migration. Destructive changes are fine on local dev data; record schema removals in DECISIONS.md. On any other database they need the user's OK.
- **Jobs and caches** are in-process (`setInterval`, `Map`) and assume a single server (D-002). Today: the hourly retention job (`jobs/retention.job.ts`: events, vote anchors, old plans and votes) and the city popularity and area caches. A second server on the same database starts with `JOBS=off`. Anything that must survive restarts or run on several instances needs a decision first.

## Security and privacy

- Location, the friend graph, plans, activity (saves and ratings), phone numbers and birth dates are sensitive. Collect, store and return the minimum.
- Every endpoint that returns data about another user checks the relationship on the server through `social-graph.service.ts` (rules in D-015: blocks hide both ways, pending grants nothing, friends-of-friends are never named). Never rely on the client to filter. `npm run smoke` checks the rules; extend it when you add one.
- Never log request bodies, passwords, tokens, phone numbers or coordinates.
- Secrets live only in `.env` (gitignored), with keys documented in `.env.example`. Never commit `.env` or tokens. Don't put real tokens into commands that get saved as permission rules.
- No debug endpoints. If one is ever needed, it must be impossible to reach in production.

## Performance

Scale today is tiny (about 2,000 venues, a handful of users). The engine scores every venue inside a radius per request, which is fine here. Don't optimize speculatively, but don't add per-request work that grows with total users. Precompute or index when measurements say so (BACKLOG).

## Testing and verification

- Backend: `npx tsc --noEmit` and `npm test`, then exercise each changed endpoint with curl against a local server (status codes and bodies, including failure cases), then `npm run smoke`. Engine changes: also `npm run eval` before and after, and say what moved.
- iOS: the target build (command in CLAUDE.md), then run the changed flow in the simulator and capture screenshots of the changed states: light and dark, default and largest text.
- Add unit tests where logic is pure and bugs stay silent: scoring and reasons, the social graph rules, validation, hours and date math. Tests run on node:test (D-019). An iOS test target means editing the project file, so propose it first.
- Report exactly what you ran and what happened. "Should work" isn't verification.

## Dependencies

Keep them few. Every new dependency gets a line in DECISIONS.md: what it replaces, why, and its maintenance status. Dev-only tooling is fine to add. Ask the user before adding any runtime SDK or service that receives user data (analytics, crash reporting, maps, SMS, auth providers). `npm install` must keep `package-lock.json` in sync. Commit both.
