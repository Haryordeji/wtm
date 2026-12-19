# Product

What WTM is, who it's for, and why it should win. Labels: **Verified** means seen in this repo (source given). **Assumed** means inferred and not confirmed by the founder. **Unknown** means nobody has answered it yet.

Last reviewed: 2026-12-18.

## What it is (verified)

WhatsTheMove ("WTM") is an iOS app for deciding where to go out tonight. Login tagline: "Find your people, find your place" (`Authentication/LoginView.swift`).

Three tabs (`MainTabView.swift`):

- **For You**: a map and a ranked list of nearby bars. Each bar is scored on which friends are there now, how similar the current crowd is to you, and how well the bar fits your taste. Tapping a bar opens a detail sheet with the score breakdown, who's there, and a favorite button.
- **Close Friends**: live location of close friends on a map. All-or-nothing and mutual: you see others only while you share yourself.
- **Profile**: your profile, friends and requests, search, and QR codes for adding people.

Under the hood:

- **Automatic presence.** The app sends your location every 60 s in the foreground and on significant moves in the background. The server checks you in at any venue within 50 m, and friends see "N friends here" on that bar. There's no manual check-in. (`LocationManager.swift`, `presence.controller.ts`)
- **Social graph.** Friend requests, then mutual "close friend" requests between existing friends.
- **Taste profile.** Age, college, industry, NYC neighborhood, 10 bar-preference questions (bar type, noise, drinks, music, crowd size, distance and so on) and up to 5 ranked favorite bars. (`ProfileCompletionView.swift`, `constants/preferences.ts`)

## Who it's for (verified from data, not from a written strategy)

- **New York City.** The neighborhood list is NYC-only (`constants/demographics.ts`). Venues come from a Google Places export (`bars.csv`, gitignored and not in the repo).
- **Young professionals and students.** The industry list includes finance, tech, consulting, grad school and student, and sign-up asks for college. Age buckets start at 21.
- The algorithm spec is titled "BarFinder" (`docs/RECOMMENDATION_SPEC.md`). That's probably an earlier working name.

## Core loop (assumed)

Deciding where to go, open WTM, see where friends are and which bar fits, go. Your presence then makes you visible to friends, which gives them a reason to open WTM.

This is inferred from the scoring weights (60% live friend presence). It isn't written down anywhere.

## Differentiation (hypotheses, unverified)

1. Friends' whereabouts at bars, detected automatically with no check-in step.
2. Close-friends-only live location that's mutual by design.
3. Taste plus crowd matching ("people like you are here").

Nobody has checked whether users want these or whether they're defensible. Competitors aren't researched yet; candidates to look at include Snap Map, Find My, Life360, group chats, Google Maps and Yelp, Partiful, and Beli. Verify before citing any of them.

## Product tensions (verified in code; the consequences are analysis)

1. **Cold start.** 90% of the score (social 60%, crowd 30%) needs other WTM users to be out right now. With nobody out and fewer than 5 fans per bar, every bar scores 0.05 and the ranking falls back to distance. The code comment in `recommendation.service.ts` says so. Value depends on user density in one place on one night.
2. **Privacy.** Venue presence is automatic and no opt-out was found. Friends always see which bar you're at while the app has location. The app asks for Always location on the first launch of the main tab.
3. **Onboarding weight.** Sign-up has 8 inputs (phone, handle, first name, last name, age, college, password, confirm password; `RegisterView.swift`). Then a 4-step profile completion comes before recommendations are personalized.
4. **Age.** Sign-up accepts 18+. US bars are 21+, and the age buckets start at 21.
5. **Identity.** Phone number plus password, with no phone verification.

## Open questions for the founder (unknown)

- What's the goal of the revival: launch to real users, portfolio, learning, or something else?
- Who's the first user group: one campus, one friend circle, one neighborhood? Is NYC still the market?
- Has anyone besides test accounts used WTM (TestFlight, friends)? Is there any usage data?
- Which job is primary: "where are my friends tonight" or "which bar should we go to"?
- Is there a business model in mind (bars as customers, promotions, none yet)?
- Earlier iterations of this idea exist outside this repo (sibling folders `../the-move`, `../themove`, `../WhatsTheMove`, `../IOS/TheMove`). Not reviewed. Is anything there worth keeping?
