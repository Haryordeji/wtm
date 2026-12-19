# Keep the high-confidence matches, slimmed to what prisma/build-venue-data.ts reads:
# Foursquare id, labels (in Foursquare's order) and closure date, keyed by OSM id.
#
# usage: python3 -I to_fsq_places.py <out-dir>/matches-all.json ../data/fsq-places.json
import json, sys

src, target = sys.argv[1], sys.argv[2]
rows = {
    r['osmId']: {'fsqId': r['fsqId'], 'labels': r['fsqCategories'], 'closed': r['dateClosed']}
    for r in json.load(open(src))
    if r['confidence'] == 'high' and r['fsqId']
}
with open(target, 'w') as f:
    f.write('{\n' + ',\n'.join(json.dumps(k) + ':' + json.dumps(rows[k], ensure_ascii=False, separators=(',', ':')) for k in sorted(rows)) + '\n}\n')
print(len(rows), 'matches written to', target)
