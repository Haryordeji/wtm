# Revival strategy research (2026-12-19)

Research by the product-strategist agent with live web searches on 2026-12-19, then Claude's synthesis. Market claims carry their source and date. "Couldn't verify" items are listed at the end. Nothing here comes from real WTM users: there are none yet.

## The question

The April build ranked bars by friends' live, passive presence. Should the revival keep that, become a friends' taste graph (saves and ratings), or something else?

## Landscape (sources at the end)

- **Beli**: rank places against your own list, Want to Try, friends' scores; covers bars too. Strongest in NYC and Chicago, 80% of users under 35 (Food Network, Aug 2025); 120M+ ratings (Boston Globe, Aug 2026). There's backlash over ranking fatigue (Bustle, Oct 2026).
- **Corner** (NYC): a social map of lists without stars, imports from IG/TikTok, AI search. 250K+ users and $7.5M raised; it pitches "plans with friends" (Business Insider via repost, Jul 2026).
- **Zest**: an AI concierge over text, built from card transactions and friends' history. It blends a group chat's tastes, runs votes and books. Restaurants only (TechCrunch, 30 Oct 2026).
- **Google Ask Maps**: answers personalized from your saves. The launch example was a table for 4 tonight with friends coming from Midtown East (Google, 12 Mar 2026).
- **Snap**: 450M+ Map MAU; testing "people you follow visited here" on place cards. 65% of visits to new places are to spots friends visited in the past year (Snap, 23 Jul 2026). Snapchat Plans is invite-only, with no venue search at launch (TechCrunch, 10 Sep 2026).
- **Live location is a commodity**: Life360 has 107.7M MAU (Q3 2026); about 75% of Gen Z share location (vendor surveys, 2026). Instagram Map drew a backlash (2025).
- **Plans and events**: Partiful (2M users added in 2025, CNBC; ticketing Jun 2026); Posh (~6M users, $37M Series B in 2026, "what are we doing tonight?"); DICE (bought by Fever, Jun 2025) shows friends' plans and runs group votes.
- **Dinner-first discovery**: TikTok "Must Eat" (restaurants only, Oct 2026); Yelp Assistant books (Apr 2026).
- **Failures**: Snap shut down Zenly (~40M MAU) for strategy, not demand (2023). IRL was 95% bots (2023). Swarm stalled, and Infillion, which is buying Foursquare, is reviewing its future (Sep 2026). "Who's free" apps spike and fade.
- **Demand context**: 50% of 18-34s drink, down from 59% in 2023 (Gallup, Aug 2025). 68% of Gen Z say going out isn't worth the cost (Harris, Jun 2026, secondary coverage only), though 21-28s still go out more than older adults (Questex, Mar 2026). Expect a few uses a month, not daily.

## Strategist's verdict (paraphrased)

- Dropping presence and Always location is right.
- A friends' saves and ratings graph is not a wedge: Beli, Corner and Snap own it.
- The unowned job is the **walk-in night decided as a group**: after 9pm, no booking, four people in three neighborhoods, one wants to dance, one wants to talk. Make "pick for us" the product, with a vote link that works for people without the app, and let the taste graph fall out of it.
- Plans should create "beens" through a one-tap next-day check-in. Nobody logs at 1am.
- Nightlife attributes (talkable, dancing, cover, line, good for groups, last call) are the data moat, gathered from those check-ins.
- Hours are a trust risk: one wrong "open" at 1am kills trust.
- Friends-of-friends aggregates are empty at small N and re-identifiable.

## What we decided (see DECISIONS.md D-010 to D-017)

- **Adopted**: group pick as a core surface (not "later"), a public vote page, plans plus a next-day check-in that creates beens and venue tags, a minimal tab set, no demographics, an honest "hours unknown".
- **Adapted**: a taste graph stays as the engine's fuel, and friends' activity appears as reasons ("Maya loved it") and in a ranked "friends' favorites" list, not a chronological feed. This answers the founder's "what's happening in my circle?" without needing density.
- **Kept, deliberately limited**: friends-of-friends as a scoring signal only from 3 distinct people, never named. The founder asked how mutual friends should count. This is the answer, and it stays dormant until there's density.
- **Not done yet**: hand-verified "house picks" for launch neighborhoods (needs a human who knows the bars: founder task), and share-sheet import from IG/TikTok/Google lists (backlog).

## Validate with real people first (from the strategist)

1. **Pain.** Shadow 10-15 friend groups deciding where to go, then test a hand-picked three-option vote link. Pass: at least 60% of groups pick from it, and at least half of non-users vote without installing.
2. **Signal.** Text a one-tap "how was it?" after real plans. Pass: at least 50% reply. Otherwise the taste graph needs another source.
3. **Which "why" moves a choice.** A friend ("Maya loved it") vs attributes ("talkable, no cover, open till 4") vs a rating. If attributes win, invest in venue data before the social graph.

## Couldn't verify

Beli's 2026 users and funding; Corner and Posh metrics beyond company claims; The Infatuation's current app; current iOS Always-permission grant rates (best public data is from 2020: under 50%); the Harris survey (secondary coverage only); Fast Company on Swarm (blocked).

## Sources

Beli: foodnetwork.com/fn-dish/news/beli-app-trend; bostonglobe.com/2026/08/04/lifestyle/beli-restaurant-rating-app/; bustle.com/life/beli-letterboxd-stop-ranking-apps. Corner: benzatine.com/news-room/startup-corner-secures-75-million-to-revolutionize-social-mapping-for-gen-z. Zest: techcrunch.com/2026/10/30/zests-new-ai-agent-finds-restaurants-and-books-reservations-over-text/. Google: blog.google/products-and-platforms/products/maps/ask-maps-immersive-navigation/. Snap: newsroom.snap.com/location-sharing-redefining-friends-connect; techcrunch.com/2026/09/10/snapchat-takes-aim-at-partiful-with-new-event-planning-features/. Life360: globenewswire.com/news-release/2026/11/09/3398950/0/en/life360-reports-q3-2026-results.html. Partiful: nbcdfw.com/news/business/money-report/meet-partiful-the-gen-z-party-planning-staple-thats-taking-on-apple/3820670/. Posh: finance.yahoo.com/markets/stocks/articles/live-events-platform-posh-raises-182651833.html. DICE: news.pollstar.com/2025/06/05/ticketer-dice-acquired-by-events-discovery-platform-fever/. TikTok: tubefilter.com/2026/10/28/tiktok-local-feed-must-eats-foodtok-restaurant-guide/. Yelp: techcrunch.com/2026/04/21/yelps-updated-ai-assistant-can-answer-questions-and-book-a-restaurant-or-service-in-one-conversation/. Zenly: techcrunch.com/2022/09/01/zenly-is-still-hugely-popular-so-whys-snap-shutting-it-down. IRL: fortune.com/2023/06/25/irl-shutting-down-startup-admits-95-percent-of-messaging-app-users-were-fake/. Foursquare: axios.com/2026/09/18/infillion-acquires-foursquare-location-data. Gallup: axios.com/2025/08/13/alcohol-drinking-rate-low-health. Questex: questex.com/blog/2026/03/05/questex-announces-findings-from-new-on-premise-consumer-habits-report/. MapKit hours: developer.apple.com/forums/thread/819961. Google Places pricing: developers.google.com/maps/billing-and-pricing/march-2025.
