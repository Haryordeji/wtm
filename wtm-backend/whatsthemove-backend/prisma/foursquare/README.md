# Foursquare matching (dev tool)

Produces `prisma/data/fsq-places.json`: Foursquare OS Places records matched
to our OpenStreetMap venues, which `prisma/build-venue-data.ts` uses for
categories and closures. Python 3 with the `duckdb` package; nothing here runs
in the server.

```
python3 -I extract_nyc.py 2025-02-06 /tmp/fsq-nyc.parquet         # ~45 MB, public files, no account
python3 -I match.py ../data/nyc-venues.json /tmp/fsq-nyc.parquet /tmp/fsq-out
python3 -I to_fsq_places.py /tmp/fsq-out/matches-all.json ../data/fsq-places.json
```

Match against a `nyc-venues.json` built without Foursquare (see
`prisma/data/README.md`), so closed places are still there to match.

How `match.py` decides (details in its comments): names are folded (case,
accents, punctuation, generic words like "bar" or "lounge" ignored) and
compared with every Foursquare place nearby, of any kind, so a bar filed as a
restaurant isn't matched to the bar next door. High confidence needs a strong
name match, no close rival and no conflicting address. Only high-confidence
matches are kept.

Checked on 2026-12-19: 30 random category changes all matched the right
place; the new category was plausible for 18 of the 22 that could be judged.
The build only uses Foursquare to refine OpenStreetMap's generic "bar".
