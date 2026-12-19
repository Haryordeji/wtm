# Venue data

`nyc-venues.json` is New York City nightlife (bars, pubs, clubs, live music,
karaoke, breweries, beer gardens) derived from OpenStreetMap.

**License.** © OpenStreetMap contributors. The data is available under the
Open Database License (ODbL 1.0): https://www.openstreetmap.org/copyright.
The app must show the attribution "© OpenStreetMap contributors" wherever it
shows this data (the venue detail screen and the vote page do). If WTM ever
publishes a database derived from this file, it must be under the ODbL too.

**Snapshot.** Fetched 2026-12-19 from the public Overpass API. 2,238 raw
elements became 1,947 venues after dropping unnamed or closed places and
anything outside the five boroughs. 988 have parsed opening hours.

## Rebuild

1. Fetch the two raw files (Overpass is often overloaded: retry with backoff,
   or use another public instance):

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

2. `npm run data:venues -- <venues.json> <areas.json>` rewrites
   `nyc-venues.json`. The script (`prisma/build-venue-data.ts`) documents every
   rule it applies: categories, features, borough detection, neighborhood
   labels and opening-hours parsing.

3. `npm run db:seed` upserts the venues and deactivates any that disappeared.

## Known limits

- Two thirds of venues are a plain "bar": OSM rarely says cocktail bar, dive
  or wine bar. Venue taste also learns from the people who like a place.
- About half have no opening hours. The app never claims those are open.
- No photos, prices or ratings. Paid sources (Google Places, Foursquare) are a
  founder decision.
