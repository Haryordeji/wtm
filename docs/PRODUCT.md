# WTM: product

The strategy as of 2026-12-19 (D-010). Research behind it: `discovery/2026-12-19-revival-strategy.md`. What changed from the April build and why: `DECISIONS.md` D-010 to D-017. No real users have used WTM yet, so everything about user behavior below is a hypothesis to test.

## One line

WTM tells you and your friends where to go tonight, and why.

## Who it's for

The person who ends up deciding where their friends go out: early-to-late 20s, NYC, goes out a few times a month, has a group chat that can't decide. Their friends benefit even without the app, because they vote by link.

## The problem

At 9pm the group chat is ten messages deep, and nobody has picked anywhere. Google and Yelp rank by strangers. Instagram saves are scattered and not about tonight. Beli and Corner know your friends' favorite restaurants, but not what's open now, near everyone, and right for this group. Bars and nightlife are mostly walk-in, so this decision happens late, on the spot, and in groups.

## What WTM answers

1. **Where should I go?** Tonight: picks near you (or in any neighborhood you choose) that are open, fit your taste and the time of night, with your friends' opinions folded in.
2. **Why this place?** Every pick says why, in words: "Maya is going tonight", "Maya and 2 friends loved it", "Fans of Dear Irving love it too", "Matches your taste for cocktails and live music", "Open till 4am".
3. **What's happening in my circle?** Friends: who has a plan tonight (and "I'm in"), open group votes, and the places your friends love, ranked for you.

And the wedge: **Group pick**. Choose who's coming and where to meet. WTM proposes three different options that are fair to everyone's taste (no one's worst match wins). Share one link in the group chat, and everyone votes, with or without the app. Lock it, and it becomes the plan.

## The loop

1. Open WTM to decide (alone or for the group) and get a pick with a reason.
2. Go, with a plan your friends can see and join.
3. Next day, one tap: "How was it?" Loved, liked or meh, plus a few chips (easy to talk, dancing, no cover...).
4. Your picks get better, your friends' picks get your opinion, and the place gets real attributes.
5. People who voted by link install to make their own picks.

## Principles

- **Useful with zero friends.** Onboarding picks (vibes plus a few favorite places) are enough for good picks on night one. The network makes it better, but it isn't required.
- **Explicit over passive.** No background tracking, no live map. You share where you're going, never where you are. Location is private and used only to rank (D-012).
- **Honest data.** Never claim a place is open when we don't know. Show sources. Let people report mistakes.
- **Decide fast.** A pick in under a minute, a group vote in under two.
- **Taste, not demographics.** No college, industry or age matching (D-014).

## What we're not building (now)

A chronological social feed (dead at low density), a live friend map, reservations and ticketing, restaurants as a primary category, ranking games, chat inside the app (the group chat already exists, so we live inside it through the link).

## How we'll know it works (D-016)

- **North star**: group picks locked plus plans made, per weekend.
- **Recommendation quality**: per impression, saves and plans or "beens" within 48 hours. Dismissals are the guardrail. Not clicks.
- **Growth**: link voters who install.
- **Retention**: people who decide with WTM on two different weekends in a month.

## Open questions for the founder

1. **Venue data for launch.** OpenStreetMap now (free; no photos, ratings or prices; half without hours). Pay for Google Places or Foursquare, or hand-curate launch neighborhoods?
2. **Launch neighborhoods.** The engine covers all five boroughs, but density matters. Which 2-3 adjacent neighborhoods first (for example East Village, LES and Williamsburg)?
3. **Accounts.** Phone + password today with no verification. Before TestFlight: SMS codes (a paid provider) and/or Sign in with Apple?
4. **Hosting.** The vote link needs a public server. Where, and on what domain?
5. **The first 20 users.** Whose friend group tries this first?
6. **Your veto.** D-010 to D-015 change what WTM is. Anything you disagree with?
