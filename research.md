# WhatsTheMove — Architecture Research

*Written: 2026-03-20. Based on full read of the iOS app, Node/Express backend, Prisma schema, and config files.*

---

## 1. Project Overview

WhatsTheMove is a social discovery app targeting college students. The core loop: you build a friend graph (with a two-tier friends/close-friends system), and the app recommends nearby bars/restaurants based on your location. The stack is a native iOS SwiftUI app backed by a Node.js/TypeScript REST API over PostgreSQL.

---

## 2. Architecture

### 2.1 Directory Layout

```
wtm/
├── WhatsTheMove/                   # Xcode project
│   └── WhatsTheMove/
│       ├── TheMoveApp.swift        # App entry, env injection
│       ├── Models.swift            # Local domain models
│       ├── MainTabView.swift       # Tab container
│       ├── RecommendationView.swift
│       ├── ProfileView.swift
│       ├── CloseFriendsView.swift
│       ├── UserProfileCard.swift
│       ├── UserSearchView.swift
│       ├── Authentication/
│       │   ├── LoginView.swift
│       │   └── RegisterView.swift
│       └── Networking/
│           ├── APIClient.swift
│           ├── APIModels.swift
│           ├── AuthenticationManager.swift
│           ├── KeychainHelper.swift
│           └── LocationManager.swift
└── wtm-backend/whatsthemove-backend/
    ├── src/
    │   ├── server.ts
    │   ├── controllers/
    │   │   ├── auth.controller.ts
    │   │   ├── user.controller.ts
    │   │   ├── friend.controller.ts
    │   │   ├── close-friend.controller.ts
    │   │   └── venue.controller.ts
    │   ├── routes/
    │   │   ├── auth.routes.ts
    │   │   ├── user.routes.ts
    │   │   ├── friend.routes.ts
    │   │   ├── close-friend.routes.ts
    │   │   └── venue.routes.ts
    │   ├── middleware/
    │   │   ├── auth.middleware.ts
    │   │   └── case-converter.middleware.ts
    │   └── utils/
    │       ├── prisma.util.ts
    │       ├── jwt.util.ts
    │       └── password.util.ts
    └── prisma/
        ├── schema.prisma
        └── seed.ts
```

### 2.2 iOS App

- **Language/UI:** Swift 5, SwiftUI, iOS 16+
- **Architecture:** No formal MVVM — state lives directly in views as `@State`. Two observable singletons are injected via `@Environment`: `AuthenticationManager` and `LocationManager`.
- **Networking:** `APIClient.shared` — async/await, `URLSession`, JWT bearer token, `JSONDecoder` with `.convertFromSnakeCase`. Errors typed as `APIError` enum.
- **Token storage:** Keychain via `KeychainHelper` (service: `com.ayo.WhatsTheMove`).
- **Location:** `LocationManager` wraps `CLLocationManager`, publishes `userLocation: CLLocationCoordinate2D?` and `authorizationStatus`.
- **Navigation:** `TheMoveApp` renders either the auth flow or `MainTabView` based on `AuthenticationManager.isAuthenticated`. Three tabs: For You (recommendations), Close Friends (map placeholder + bubbles), Profile.

### 2.3 Backend

- **Runtime:** Node.js + TypeScript 5
- **Framework:** Express 4.18
- **ORM:** Prisma 5.8 → PostgreSQL
- **Auth:** JWT (30-day expiry), bcrypt (10 rounds)
- **Port:** 3000 (configurable via `PORT` env var)
- **Middleware chain:** CORS (open) → JSON parsing → snake_case→camelCase body converter → request logger → routes → 404 handler → error handler

### 2.4 Database Schema

Four models:

| Model | Key Fields | Notes |
|---|---|---|
| `User` | id (UUID), phoneNumber (unique), passwordHash, handle (unique), firstName, lastName, age, college | No avatar/photo field yet |
| `Friendship` | requesterId, addresseeId, status (pending/accepted) | Unique on (requester, addressee) |
| `CloseFriendship` | same shape as Friendship | Requires existing Friendship to create |
| `Venue` | placeId (Google Places, unique), name, address, neighborhood, lat/lng, rating, types[], openingHours (Json) | businessStatus default "OPERATIONAL" |

A single `FriendshipStatus` enum covers both `Friendship` and `CloseFriendship` (values: `pending`, `accepted`).

### 2.5 API Surface

All routes under `/api/`. Protected routes require `Authorization: Bearer <token>`.

```
POST /api/auth/register
POST /api/auth/login

GET  /api/users/me                  (auth)
PUT  /api/users/me                  (auth)
GET  /api/users/search?q=           (auth, min 2 chars, max 20 results)
GET  /api/users/:userId             (auth)

GET  /api/friends                   (auth) → {friends, incomingRequests, outgoingRequests}
POST /api/friends/request           (auth) → body: {userId}
POST /api/friends/accept/:id        (auth)
DEL  /api/friends/:id               (auth) — also cascades to close friendship

GET  /api/close-friends             (auth)
POST /api/close-friends/request     (auth, requires existing friendship)
POST /api/close-friends/accept/:id  (auth)
DEL  /api/close-friends/:id         (auth)

GET  /api/venues/recommendations?lat=&lng=  (auth)
GET  /health
```

### 2.6 Venue Seeding

`prisma/seed.ts` reads `bars.csv` (expected at `wtm-backend/whatsthemove-backend/bars.csv`, not committed to the repo) and upserts venues keyed by `placeId`. The CSV format matches Google Places API output. The `package.json` also references `prisma:barseed → prisma/barseed.ts` which does not exist.

---

## 3. What's Fully Implemented

- **Auth flow:** Register (with college picker, handle/age/password validation), login, logout, JWT + Keychain round-trip. Works end to end.
- **Friend graph:** Search users, send/accept/decline/cancel friend requests, remove friends (cascades to close friendship). All state correctly reflected in `ProfileView`.
- **Close friends:** Two-tier social graph. Request gating (must be friends first). Accept/decline/remove. `CloseFriendsView` shows accepted close friends as bubbles with first name.
- **Venue recommendations:** Map + card list. Location permission requested at launch. Backend filters to 3-mile Haversine radius, falls back to full set if fewer than 4 venues nearby. Pull-to-refresh. Tap card → map centers and highlights pin; tap again → resets to overview.
- **ProfileView:** Header with name/handle/age/college, friends list with close friend badge indicator, incoming friend and close friend request rows with accept/decline, outgoing pending state shown inline, pull-to-refresh, logout.
- **ID map fix:** `friendshipIdMap` and `closeFriendshipIdMap` correctly keyed by `backendId` (backend UUID) rather than local Swift UUID. This was a previously-fixed bug noted in comments throughout the code.

---

## 4. What's Incomplete / Placeholder

### 4.1 Match Percentage (Critical for Core Loop)
`venue.controller.ts:107` — `matchPercentage` is `Math.floor(Math.random() * 36) + 60`. Every recommendation is 60–95% random. There is no user preference data, no behavioral signal, and no scoring model. The DB schema has `rating`, `priceLevel`, and `types` that could feed a basic scoring function, but nothing reads them yet for matching.

### 4.2 Close Friends Map Tab
`CloseFriendsView` has a `Map()` placeholder with `TODO: show close friends on map` in a comment. No backend logic exists to expose close friends' locations, and `LocationManager` doesn't send location to any backend endpoint. The tab shows the friends bubbles but the map is decorative.

### 4.3 Edit Profile UI
`ProfileView.swift:50-58` — the "Edit Profile" button has `action: {}`. The `PUT /api/users/me` endpoint and `APIClient.updateProfile()` are fully built; the UI just isn't wired up.

### 4.4 User Photos / Avatars
Every user is represented by a generic `person.fill` SF Symbol. No avatar upload, no profile photo field in the schema.

### 4.5 Push Notifications
Friend requests, close friend requests, and presumably venue suggestions would all benefit from push notifications. None are implemented. The app has no APNs setup.

### 4.6 Venue Data
The `bars.csv` seed file is not in the repo. Without it, the database has no venues and the recommendations screen will always return empty (or error). There's no admin/management UI for venues.

### 4.7 `barseed.ts` Missing
`package.json` defines `"prisma:barseed": "ts-node prisma/barseed.ts"` but that file doesn't exist. Running this script will error.

### 4.8 Search Result Refresh After Action
`UserSearchView` receives `friendshipIdMap` and `closeFriendshipIdMap` as bindings so it can update them, but the main `users` array in `ProfileView` is not refreshed when a friend request is sent from search. The profile tab's list won't reflect a just-sent request until the user manually pulls to refresh or taps away and back.

---

## 5. Bugs and Issues

### 5.1 N+1 Query in `getFriends` (Performance)
**File:** `friend.controller.ts:58-75`

For every accepted friend in the loop, there's an individual `prisma.closeFriendship.findFirst()` call. If a user has 50 friends, this fires 50 separate DB queries. Should be replaced with a single `findMany` query before the loop, building a lookup map.

```ts
// Current — N+1
for (const friendship of allFriendships) {
  // ...
  const closeFriendship = await prisma.closeFriendship.findFirst({ where: { OR: [...] } }); // ← inside loop
}

// Fix: fetch all close friendships once, build a Map keyed by userId pair
```

### 5.2 Invalid Prisma Filter: `{ not: undefined }`
**File:** `venue.controller.ts:44-45`

```ts
latitude:  { not: undefined },
longitude: { not: undefined },
```

In Prisma, `undefined` values in filter objects are silently ignored — Prisma strips them before generating SQL. So this filter does nothing; it doesn't exclude rows with null coordinates. The schema marks `latitude` and `longitude` as non-nullable (`Float`, not `Float?`) so it currently doesn't matter, but this is incorrect code that will silently fail if the schema ever makes coordinates optional. Should be `{ not: null }` or simply removed (since the columns are non-nullable).

### 5.3 `Bar.id` Regenerated on Every API Decode (Animation / Selection Bug)
**File:** `Models.swift:9`

```swift
struct Bar: Identifiable {
    let id: UUID = UUID()   // ← new UUID every instantiation
    let backendId: String
    // ...
}
```

Every time `fetchRecommendations()` runs (on load, on pull-to-refresh), all `Bar` objects get fresh local UUIDs. The `selectedBar` comparison in `RecommendationView` uses `bar.id == selectedBar?.id` — after a refresh, no bar will ever match `selectedBar` because all IDs have changed. The selection state silently resets, but more problematically ForEach uses this `id` for diffing/animations. Should use `backendId` as the stable identifier.

### 5.4 Hard-Coded `localhost` Base URL
**File:** `APIClient.swift:56`

```swift
private let baseURL = "http://localhost:3000/api"
```

This only works in the iOS Simulator. Running on a physical device requires changing this to your Mac's local IP. The comment says as much, but there's no environment-based configuration. A `DEBUG`/scheme config or environment variable (via `Info.plist`) would prevent this footgun.

### 5.5 `openingHours` Typed as `Json` in Schema but `[String]?` in iOS
**File:** `schema.prisma:113`, `APIModels.swift:197`

The Prisma schema stores `openingHours` as `Json?`. Prisma returns `Json` fields as `unknown` in TypeScript, and the controller returns it directly in the JSON response without validation. The iOS client decodes it as `[String]?`. This works as long as the seeded data is always an array of strings, but there's no runtime guarantee — a corrupt or differently-shaped value will silently decode as `nil` or throw a `decodingError`.

### 5.6 CORS Fully Open
**File:** `server.ts:18`

```ts
app.use(cors());
```

No origin whitelist. Acceptable for development; needs to be locked to the production app domain before launch.

### 5.7 `currentProfile` Redundancy in `ProfileView`
**File:** `ProfileView.swift:126`

```swift
if let profile = currentProfile ?? authManager.currentUser {
```

`currentProfile` is set to `authManager.currentUser` at the start of every `loadData()` call, so they always hold the same value. The `??` fallback never triggers in practice. Minor dead code.

### 5.8 HTTP (Not HTTPS) to Backend
The base URL uses `http://`. iOS requires App Transport Security (ATS) exceptions for non-localhost HTTP traffic. In development with `localhost` this is fine (ATS exempts localhost). Connecting to a deployed backend over plain HTTP would require an explicit ATS exception in `Info.plist` or the server must have TLS.

### 5.9 "Edit Profile" Button is a No-Op
`ProfileView.swift:50` — `Button(action: {})`. Silently does nothing. Users may believe they tapped it correctly but nothing opens.

---

## 6. Design / Architectural Observations

### 6.1 No ViewModel Layer
State is managed directly in SwiftUI views with `@State`. For the current scope this is workable, but `ProfileView` is already 540 lines managing 7+ `@State` properties, two dictionaries, 5 async actions, and conditional rendering. Extracting a `ProfileViewModel` would make this more testable and reduce view complexity.

### 6.2 Two Separate API Calls for Profile Data
`ProfileView` fires `fetchFriends()` and then `fetchCloseFriendships()` sequentially on load. The close friends call is purely to build `closeFriendshipIdMap` and patch `closeFriendStatus` onto users that `fetchFriends()` already populated. This two-pass pattern is fragile — it works only because `fetchFriends()` finishes first. A single `/api/friends` endpoint that returns close friend status inline (which it already partially does via `closeFriendStatus` on the friends array) could replace both calls, or they could be fired in parallel.

### 6.3 No Offline / Cache Layer
Every view loads fresh from the API on `.task`. There's no local caching, so the app is unusable without a network connection and shows loading states on every navigation. For a social app, caching friends lists and venue data would improve perceived performance significantly.

### 6.4 JWT Secret in Environment Only
`JWT_SECRET` is read from the environment (`.env`). There's a `.env.example` but no validation that the secret is set before the server starts. If `JWT_SECRET` is undefined, `jsonwebtoken` will use `undefined` as the secret, silently creating tokens that are trivially forgeable.

### 6.5 Venue Recommendation Architecture
The current pipeline is: fetch all OPERATIONAL venues → geo-filter → shuffle → take 4 → assign random score. The schema has `rating`, `priceLevel`, `types`, and `openingHours` which are all seeded from Google Places and could feed a real scoring function. The architecture is appropriately stubbed — it's easy to swap out the random `matchPercentage` for a real function once user preferences are collected.

### 6.6 Social Graph is Unidirectional in DB
The `Friendship` model has `requesterId`/`addresseeId` — a directed edge. All queries correctly handle both directions using `OR: [{requesterId: userId}, {addresseeId: userId}]`. This is correct but verbose and repeated in every controller. A helper utility or a database view would clean this up.

### 6.7 College List is Hard-Coded on Client
`RegisterView.swift` contains a hard-coded array of ~20 Ivy/top schools. This limits the app to students at those specific schools and requires an app update to add schools. Moving this to the backend (a `College` model or a config endpoint) would make it configurable.

---

## 7. Summary Table

| Area | Status |
|---|---|
| Auth (register/login/logout/JWT) | ✅ Complete |
| Friend requests (send/accept/decline/remove) | ✅ Complete |
| Close friend requests (send/accept/decline/remove) | ✅ Complete |
| Venue recommendations + map | ✅ Working (random scores) |
| User search | ✅ Complete |
| Profile display | ✅ Complete |
| Edit profile UI | ❌ Button is a stub |
| Match percentage algorithm | ❌ Random placeholder |
| Close friends map (location sharing) | ❌ UI placeholder only |
| Push notifications | ❌ Not started |
| User avatars / photos | ❌ Not started |
| Venue data (bars.csv) | ⚠️ Not in repo |
| barseed.ts script | ❌ File missing |
| N+1 query in getFriends | 🐛 Bug |
| `{ not: undefined }` Prisma filter | 🐛 Bug (silent no-op) |
| `Bar.id` regenerated on refresh | 🐛 Bug (breaks selection) |
| Hard-coded localhost URL | ⚠️ Dev inconvenience |
| CORS open to all origins | ⚠️ Needs lock-down for prod |
| JWT_SECRET unvalidated at startup | ⚠️ Security risk |
