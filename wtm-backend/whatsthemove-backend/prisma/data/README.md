# Venue data

`nyc-venues.json` is New York City nightlife (bars, pubs, clubs, live music,
karaoke, breweries, beer gardens) from OpenStreetMap, with categories and
closures from Foursquare OS Places where the two match.

## Licenses

**OpenStreetMap.** © OpenStreetMap contributors, under the Open Database
License (ODbL 1.0): https://www.openstreetmap.org/copyright. The app must show
"© OpenStreetMap contributors" wherever it shows this data (the venue detail
screen, Settings and the vote page do). A database WTM publishes from this
file must be under the ODbL too.

**Foursquare OS Places.** © Foursquare Labs, Inc., under the Apache License
2.0 (`FOURSQUARE-LICENSE.txt`, with Foursquare's notice in
`FOURSQUARE-NOTICE.txt`, both verbatim). `fsq-places.json` is derived from
the 2025-02-06 release. Changes made by WTM: kept only places matched with high
confidence to an OpenStreetMap venue here, and only their id, category labels
and closure date. `prisma/build-venue-data.ts` maps those labels to WTM
categories and features. Credited in the app's Settings, on venue detail and
on the vote page. (Combining the two looked compatible; not legal advice.)

## Snapshot

OpenStreetMap fetched 2026-12-19 from the public Overpass API: 2,238 raw
elements. 1,830 venues after dropping unnamed or closed places, same-name
duplicates within 50 m, a coffee shop tagged as a bar, a brewery's corporate
office, 112 places Foursquare
marks closed (unless an OSM mapper confirmed them since), and anything outside
the five boroughs. 924 have parsed opening hours (a day open more than 20 hours,
or open past 8am, counts as unknown, and each night keeps the hours past midnight that its own
rule gives it: DECISIONS D-034). Foursquare matched 1,620 of the venues with high confidence and
gave 554 a specific kind where OSM only said "bar".

## Rebuild

1. Fetch the two raw OpenStreetMap files (Overpass is often overloaded: retry
   with backoff, or use another public instance):

   ```
   [out:json][timeout:180][bbox:40.4774,-74.2591,40.9176,-73.7004];
   (nwr["amenity"~"^(bar|pub|nightclub|biergarten|music_venue|karaoke_box)$"];
    nwr["craft"="brewery"]; nwr["microbrewery"="yes"];);
   out center tags;
   ```
   ```
   [out:json][timeout:120][bbox:40.4774,-74.2591,40.9176,-73.7004];
   nwr["place"~"^(neighbourhood|suburb|quarter)$"];
   out center tags;
   ```

2. Optional, to refresh the Foursquare matches (`prisma/foursquare/README.md`):
   build once without them (move `fsq-places.json` aside), match the result,
   then put the new `fsq-places.json` back.

3. `npm run data:venues -- <venues.json> <areas.json>` rewrites
   `nyc-venues.json`. The script (`prisma/build-venue-data.ts`) documents every
   rule it applies: categories, features, Foursquare refinements and
   closures, borough detection, neighborhood labels and opening-hours parsing.

4. `npm run db:seed` upserts the venues and deactivates any that disappeared
   (never deletes: people's activity points at them).

## Known limits

- A third of venues are still a plain "bar": no Foursquare match, or
  Foursquare's label says nothing about the kind of bar (Lounge, Hotel Bar).
- About half have no opening hours (Foursquare's open data has none). The app
  never claims those are open.
- The Foursquare release is from February 2025: closures since then are only
  in OpenStreetMap if a mapper recorded them.
- No photos, prices or ratings. Paid sources (Google Places, Foursquare's paid
  API) are a founder decision.
