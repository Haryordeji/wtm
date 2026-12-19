# Match WTM's OSM venues to Foursquare OS Places and measure what FSQ categories would change.
#
# usage: python3 -I match.py <nyc-venues.json> <fsq-nyc.parquet> <out-dir>
#
# Writes <out-dir>/matches-all.json (one row per venue) plus metrics.json and coverage.json.
# The categories the app uses come from FSQ_LABELS in prisma/build-venue-data.ts: the
# LABEL_MAP below decides which places count as bars for matching, and measures changes.
#
# Identity is resolved against every FSQ place near a venue (any category), so a bar whose
# FSQ twin is filed as a restaurant isn't force-matched to the bar next door. Category data is
# only taken from the matched place when it carries a bar/nightlife label.

import sys, json, math, re, random, unicodedata, collections
from difflib import SequenceMatcher
import duckdb

VENUES, FSQ, OUT = sys.argv[1], sys.argv[2], sys.argv[3]

# ---------------------------------------------------------------------------
# FSQ label -> WTM category / features. Keys are FSQ's full label paths.
# ---------------------------------------------------------------------------
B = 'Dining and Drinking > Bar'
AE = 'Arts and Entertainment'
MV = f'{AE} > Performing Arts Venue > Music Venue'
LABEL_MAP = {
    f'{B} > Cocktail Bar':      {'category': 'cocktail_bar', 'features': ['cocktails']},
    f'{B} > Speakeasy':         {'category': 'cocktail_bar', 'features': ['cocktails']},
    f'{B} > Tiki Bar':          {'category': 'cocktail_bar', 'features': ['cocktails']},
    f'{B} > Wine Bar':          {'category': 'wine_bar', 'features': ['wine']},
    f'{B} > Champagne Bar':     {'category': 'wine_bar', 'features': ['wine']},
    f'{B} > Beer Bar':          {'category': 'beer_bar', 'features': ['beer']},
    f'{B} > Beer Garden':       {'category': 'beer_garden', 'features': ['beer', 'outdoor']},
    'Dining and Drinking > Brewery': {'category': 'brewery', 'features': ['beer']},
    f'{B} > Pub':               {'category': 'pub', 'features': ['pub']},
    f'{B} > Irish Pub':         {'category': 'pub', 'features': ['pub']},
    'Dining and Drinking > Restaurant > Gastropub': {'category': 'pub', 'features': ['pub']},
    f'{B} > Dive Bar':          {'category': 'dive_bar', 'features': ['dive']},
    f'{B} > Sports Bar':        {'category': 'sports_bar', 'features': ['sports']},
    f'{B} > Karaoke Bar':       {'category': 'karaoke', 'features': ['karaoke']},
    f'{AE} > Karaoke Box':      {'category': 'karaoke', 'features': ['karaoke']},
    f'{AE} > Night Club':       {'category': 'nightclub', 'features': ['dancing']},
    MV:                         {'category': 'music_venue', 'features': ['live_music']},
    f'{MV} > Jazz and Blues Venue': {'category': 'music_venue', 'features': ['live_music']},
    f'{MV} > Rock Club':        {'category': 'music_venue', 'features': ['live_music']},
    f'{B} > Piano Bar':         {'category': None, 'features': ['live_music']},
    f'{B} > Gay Bar':           {'category': None, 'features': ['lgbtq']},
    f'{B} > Lesbian Bar':       {'category': None, 'features': ['lgbtq']},   # not in the 2025-02-06 NYC data
    f'{B} > Rooftop Bar':       {'category': None, 'features': ['outdoor']},
    f'{B} > Beach Bar':         {'category': None, 'features': ['outdoor']},
    f'{AE} > Salsa Club':       {'category': None, 'features': ['dancing']},  # feature only; not a pool label
    f'{AE} > Country Dance Club': {'category': None, 'features': ['dancing']},  # feature only; not a pool label
    'Landmarks and Outdoors > Roof Deck': {'category': None, 'features': ['outdoor']},          # feature only
    f'{AE} > Pool Hall':        {'category': None, 'features': ['games']},                     # feature only
    'Retail > Food and Beverage Retail > Beer Store': {'category': None, 'features': ['beer']},  # feature only
    'Retail > Food and Beverage Retail > Wine Store': {'category': None, 'features': ['wine']},  # feature only
    B:                          {'category': None, 'features': []},
    f'{B} > Lounge':            {'category': None, 'features': []},
    f'{B} > Hotel Bar':         {'category': None, 'features': []},
    f'{B} > Whisky Bar':        {'category': None, 'features': []},
    f'{B} > Sake Bar':          {'category': None, 'features': []},
    f'{B} > Hookah Bar':        {'category': None, 'features': []},
    f'{B} > Apres Ski Bar':     {'category': None, 'features': []},
    f'{B} > Ice Bar':           {'category': None, 'features': []},
}
# A place is "bar/nightlife" (the pool) if it has any of these labels.
FEATURE_ONLY = {f'{AE} > Salsa Club', f'{AE} > Country Dance Club', 'Landmarks and Outdoors > Roof Deck',
                f'{AE} > Pool Hall', 'Retail > Food and Beverage Retail > Beer Store',
                'Retail > Food and Beverage Retail > Wine Store'}
POOL_LABELS = {k for k in LABEL_MAP if k not in FEATURE_ONLY}

# When several FSQ labels map to categories, the first one in FSQ's own label order wins
# (FSQ tends to list the main category first). A fixed ranking was tried and judged worse:
# kept here only to measure how often the two disagree.
FIXED_PRECEDENCE = ['nightclub', 'music_venue', 'karaoke', 'brewery', 'beer_garden', 'cocktail_bar',
                    'wine_bar', 'dive_bar', 'sports_bar', 'beer_bar', 'pub']
# OSM categories FSQ may replace. Everything else came from an explicit OSM tag or a
# telling name (karaoke, wine, cocktail, brewery...) and stays.
OVERRIDABLE = {'bar', 'pub'}

IMPLIES = {  # src/constants/taste.ts VENUE_CATEGORIES
    'cocktail_bar': ['cocktails'], 'wine_bar': ['wine'], 'beer_bar': ['beer'], 'brewery': ['beer'],
    'beer_garden': ['beer', 'outdoor'], 'pub': ['pub'], 'dive_bar': ['dive'], 'sports_bar': ['sports'],
    'bar': [], 'nightclub': ['dancing', 'late_night'], 'music_venue': ['live_music'], 'karaoke': ['karaoke'],
}

# ---------------------------------------------------------------------------
# Matching rules
# ---------------------------------------------------------------------------
STRICT_SIM, STRICT_M = 0.85, 75.0   # good name match, up to 75 m
LOOSE_SIM, LOOSE_M = 0.70, 25.0     # looser name match, only when nearly on top of each other
HIGH_SIM = 0.92                     # high confidence: near-identical name (and not ambiguous)
HIGH_SIM_NEAR, HIGH_NEAR_M = 0.85, 25.0
SEARCH_M = 150.0
EXT_M = 150.0                       # identical (non-short) names may be this far apart: low confidence
TIE = 0.05                          # candidates this close in name score count as tied

# Words that describe the kind of place, not which place it is.
GENERIC = {'the', 'and', 'bar', 'bars', 'pub', 'lounge', 'tavern', 'saloon', 'restaurant', 'cafe', 'grill',
           'kitchen', 'club', 'nightclub', 'co', 'company', 'inc', 'llc', 'of', 'nyc', 'ny',
           'brewery', 'brewing', 'brewers', 'taproom', 'cocktail', 'cocktails', 'wine', 'winebar', 'sports',
           'karaoke', 'rooftop', 'gastropub', 'irish', 'biergarten', 'speakeasy'}
# Trailing location words ("The Craic Brooklyn", "Tilt BK", "Beer Run UWS").
GEO_SUFFIX = {'brooklyn', 'bk', 'bklyn', 'manhattan', 'queens', 'bronx', 'harlem', 'williamsburg', 'bushwick',
              'greenpoint', 'astoria', 'lic', 'soho', 'noho', 'les', 'uws', 'ues', 'ev', 'fidi', 'downtown',
              'uptown', 'midtown', 'chelsea', 'tribeca', 'dumbo', 'ridgewood', 'nyc', 'ny'}
GEO_ONLY = GEO_SUFFIX | {'new', 'york', 'staten', 'island', 'east', 'west', 'north', 'south', 'upper', 'lower',
                         'side', 'street', 'avenue', 'road', 'place', 'square', 'park', 'heights', 'hill', 'city',
                         'long', 'jersey', 'hoboken', 'village', 'broadway', 'center', 'centre'}
ABBREV = {'st': 'street', 'ave': 'avenue', 'av': 'avenue', 'rd': 'road', 'pl': 'place', 'sq': 'square',
          'dept': 'department', 'bklyn': 'brooklyn', 'intl': 'international', 'mt': 'mount'}

def fold(s):
    s = unicodedata.normalize('NFKD', s or '')
    s = ''.join(ch for ch in s if not unicodedata.combining(ch)).lower()
    s = s.replace('&', ' and ').replace('+', ' and ')
    s = re.sub(r"[’'`´]", '', s)
    s = re.sub(r'[^a-z0-9]+', ' ', s)
    s = re.sub(r'\bn y c\b', 'nyc', s)
    s = re.sub(r'\bn y\b', 'ny', s)
    s = re.sub(r'\bnew york city\b|\bnew york\b', 'nyc', s)
    return ' '.join(ABBREV.get(t, t) for t in s.split())

def core(folded):
    toks = [t for t in folded.split() if t not in GENERIC]
    while len(toks) > 1 and toks[-1] in GEO_SUFFIX:
        toks.pop()
    return ' '.join(toks) if toks else folded

def variants(name):
    out = {name, re.sub(r"['’`´]s\b", '', name)}   # "Zizi's" also as "Zizi"
    for sep in (' - ', ' | ', ' @ ', ' (', ': ', ' – ', ' — '):
        if sep in name:
            head = name.split(sep)[0].strip()
            if len(head) >= 3:
                out.add(head)
    return out

def ratio(a, b):
    return SequenceMatcher(None, a, b, autojunk=False).ratio()

def informative(toks):
    return any(t not in GEO_ONLY and not re.fullmatch(r'\d+(st|nd|rd|th)?', t) for t in toks)

def sim_pair(a, b):
    ca, cb = core(fold(a)), core(fold(b))
    if not ca or not cb:
        return 0.0
    na, nb = ca.replace(' ', ''), cb.replace(' ', '')
    s = ratio(na, nb)
    # Very short names: only an exact match counts.
    if min(len(na), len(nb)) <= 4 and na != nb:
        s = min(s, 0.6)
    # Different numbers ("212 East" / "214 East 9th", "921" / "927") mean different places.
    da, db = ''.join(re.findall(r'\d', ca)), ''.join(re.findall(r'\d', cb))
    if da and db and da != db:
        return min(s, 0.6)
    # One name contained whole in the other ("Kenn's Broome Street Bar" / "Broome Street Bar"):
    # score by how much of the longer name it covers, more if it's the start of the name.
    short, long_ = sorted((ca, cb), key=len)
    st, lt = short.split(), long_.split()
    if (len(st) >= 2 or len(short) >= 6) and informative(st):
        k = len(st)
        windows = [i for i in range(len(lt) - k + 1) if lt[i:i + k] == st]
        if windows:
            cover = len(short.replace(' ', '')) / len(long_.replace(' ', ''))
            s = max(s, (0.75 if windows[0] == 0 else 0.70) + 0.25 * cover)
    return s

def name_sim(a, b):
    return max(sim_pair(x, y) for x in variants(a) for y in variants(b))

STREET_WORDS = {'street', 'avenue', 'road', 'place', 'boulevard', 'blvd', 'drive', 'lane', 'parkway', 'pkwy',
                'east', 'west', 'north', 'south', 'e', 'w', 'n', 's', 'the', 'of', 'americas', 'fl', 'floor', 'frnt', 'ste', 'unit'}

ORDINALS = {'first': '1', 'second': '2', 'third': '3', 'fourth': '4', 'fifth': '5', 'sixth': '6', 'seventh': '7',
            'eighth': '8', 'ninth': '9', 'tenth': '10', 'eleventh': '11', 'twelfth': '12'}

def parse_addr(a):
    # "23-66 Steinway Street" -> ({'23', '66', '2366'}, {'steinway'}); "151-153 Mott St" -> ({'151', '153', '151153'}, {'mott'})
    if not a:
        return None
    m = re.match(r'\s*(\d+(?:\s*-\s*\d+)?)[a-z]?\s+(.+)', a, re.I)
    if not m:
        return None
    parts = re.findall(r'\d+', m.group(1))
    nums = set(parts) | {''.join(parts)}
    street = {ORDINALS.get(t, re.sub(r'(\d+)(st|nd|rd|th)$', r'\1', t)) for t in fold(m.group(2)).split()} - STREET_WORDS
    return nums, street

def address_check(a, b):
    pa, pb = parse_addr(a), parse_addr(b)
    if not pa or not pb or not pa[1] or not pb[1]:
        return 'unknown'
    same_num = bool(pa[0] & pb[0])
    same_street = bool(pa[1] & pb[1])
    if same_num and same_street:
        return 'same'
    if same_street:
        return 'same street'
    if same_num:
        return 'same number'
    return 'differs'

def haversine(lat1, lng1, lat2, lng2):
    r = math.radians
    h = math.sin(r(lat2 - lat1) / 2) ** 2 + math.cos(r(lat1)) * math.cos(r(lat2)) * math.sin(r(lng2 - lng1) / 2) ** 2
    return 2 * 6371000 * math.asin(math.sqrt(h))

def accepted(s, d, long_name=True):
    return ((s >= STRICT_SIM and d <= STRICT_M) or (s >= LOOSE_SIM and d <= LOOSE_M)
            or (s >= 0.99 and d <= EXT_M and long_name))

def long_core(name):
    return len(core(fold(name)).replace(' ', '')) >= 6

def fsq_mapping(labels):
    labels = labels or []
    mapped = [LABEL_MAP[l]['category'] for l in labels if l in LABEL_MAP and LABEL_MAP[l]['category']]
    feats = sorted({f for l in labels if l in LABEL_MAP for f in LABEL_MAP[l]['features']})
    cat = mapped[0] if mapped else None
    return cat, feats, sorted(set(mapped))

def fixed_mapping(labels):
    cats = {LABEL_MAP[l]['category'] for l in (labels or []) if l in LABEL_MAP and LABEL_MAP[l]['category']}
    return next((c for c in FIXED_PRECEDENCE if c in cats), None)

def is_pool(labels):
    return any(l in POOL_LABELS for l in (labels or []))

# ---------------------------------------------------------------------------
# Load
# ---------------------------------------------------------------------------
venues = json.load(open(VENUES))
con = duckdb.connect()
rows = con.execute(f"""
  SELECT fsq_place_id, name, latitude, longitude, address, locality, postcode, region,
         date_created, date_refreshed, date_closed, website, fsq_category_labels
  FROM '{FSQ}' WHERE name IS NOT NULL AND latitude IS NOT NULL
""").fetchall()
F = ['id', 'name', 'lat', 'lng', 'address', 'locality', 'postcode', 'region', 'created', 'refreshed', 'closed', 'website', 'labels']
fsq = [dict(zip(F, r)) for r in rows]
print('fsq places in bbox', len(fsq))

CELL_LAT, CELL_LNG = 0.001, 0.0013   # ~111 m x ~110 m at NYC
def cell(lat, lng):
    return (int(math.floor(lat / CELL_LAT)), int(math.floor(lng / CELL_LNG)))
grid = collections.defaultdict(list)
for i, p in enumerate(fsq):
    grid[cell(p['lat'], p['lng'])].append(i)

def nearby(lat, lng, radius):
    ci, cj = cell(lat, lng)
    k = 2
    for di in range(-k, k + 1):
        for dj in range(-k, k + 1):
            for i in grid.get((ci + di, cj + dj), ()):
                p = fsq[i]
                d = haversine(lat, lng, p['lat'], p['lng'])
                if d <= radius:
                    yield i, d

# ---------------------------------------------------------------------------
# Match
# ---------------------------------------------------------------------------
def rank_key(c):
    # Among candidates whose name scores tie (within TIE of the best): open first, then
    # bar/nightlife, then most recently refreshed, then better name, then closest.
    p = fsq[c['i']]
    refreshed = int((p['refreshed'] or '0000-00-00').replace('-', '')[:8])
    return (p['closed'] is not None, not c['pool'], -refreshed, -c['sim'], c['d'])

matches = []
for v in venues:
    cands = []
    for i, d in nearby(v['latitude'], v['longitude'], SEARCH_M):
        p = fsq[i]
        s = name_sim(v['name'], p['name'])
        if s >= 0.5:
            cands.append({'i': i, 'd': d, 'sim': s, 'pool': is_pool(p['labels']),
                          'ok': accepted(s, d, long_core(v['name']) and long_core(p['name']))})
    ok = [c for c in cands if c['ok']]
    rec = {
        'osmId': v['sourceId'], 'ourName': v['name'], 'fsqId': None, 'fsqName': None, 'distanceM': None,
        'confidence': 'none', 'fsqCategories': [], 'proposedCategory': v['category'],
        'proposedFeatures': sorted(v['features']), 'dateClosed': None,
        'currentCategory': v['category'], 'currentFeatures': sorted(v['features']),
        'nameScore': None, 'fsqIsBarNightlife': None, 'ambiguous': False, 'notes': [],
        'ourAddress': v.get('address'), 'fsqAddress': None, 'fsqDateRefreshed': None, 'fsqWebsite': None,
        'addressCheck': None,
    }
    if ok:
        best_sim = max(c['sim'] for c in ok)
        tied = [c for c in ok if c['sim'] >= best_sim - TIE]
        tied.sort(key=rank_key)
        b = tied[0]
        p = fsq[b['i']]
        # Ambiguous: another accepted candidate, with a clearly different name, scores nearly as well.
        rivals = [c for c in ok if c['i'] != b['i'] and c['sim'] >= b['sim'] - 0.10
                  and name_sim(fsq[c['i']]['name'], p['name']) < 0.85]
        dupes = [c for c in ok if c['i'] != b['i'] and name_sim(fsq[c['i']]['name'], p['name']) >= 0.85]
        # Only a near-identical open twin counts (not "Tompkins Square Greenmarket" for "Tompkins Square Bar").
        open_dupes = [c for c in dupes if fsq[c['i']]['closed'] is None and c['sim'] >= 0.9
                      and name_sim(fsq[c['i']]['name'], p['name']) >= 0.92 and (c['pool'] or not b['pool'])]
        if p['closed'] is not None and open_dupes:
            # FSQ keeps both a closed and an open record of the same place: trust the open one.
            b = sorted(open_dupes, key=lambda c: (not c['pool'], -c['sim'], c['d']))[0]
            p = fsq[b['i']]
            rivals = [c for c in rivals if c['i'] != b['i']]
            dupes = [c for c in ok if c['i'] != b['i'] and name_sim(fsq[c['i']]['name'], p['name']) >= 0.85]
        if p['closed'] is None and any(fsq[c['i']]['closed'] for c in dupes):
            rec['notes'].append('closed duplicate in FSQ ignored')
        dup_cats = {fsq_mapping(fsq[c['i']]['labels'])[0] for c in dupes if fsq[c['i']]['closed'] is None}
        dup_cats.discard(None)
        rec.update({
            'fsqId': p['id'], 'fsqName': p['name'], 'distanceM': round(b['d'], 1), 'nameScore': round(b['sim'], 3),
            'fsqCategories': p['labels'] or [], 'dateClosed': p['closed'], 'fsqIsBarNightlife': b['pool'],
            'fsqAddress': p['address'], 'fsqDateRefreshed': p['refreshed'], 'fsqWebsite': p['website'],
            'ambiguous': bool(rivals),
        })
        if rivals:
            rec['notes'].append('rival: ' + '; '.join(f"{fsq[c['i']]['name']} ({c['d']:.0f} m, {c['sim']:.2f})" for c in rivals[:3]))
        high = ((b['sim'] >= HIGH_SIM and b['d'] <= STRICT_M) or (b['sim'] >= HIGH_SIM_NEAR and b['d'] <= HIGH_NEAR_M)) and not rivals
        if b['d'] > STRICT_M:
            rec['notes'].append('identical name, 75-150 m apart')
        rec['addressCheck'] = address_check(v.get('address'), p['address'])
        if rec['addressCheck'] == 'differs':
            # Usually a corner building with two addresses; only a word-for-word name keeps it high.
            same_words = {fold(x) for x in variants(v['name'])} & {fold(x) for x in variants(p['name'])}
            if not (same_words and b['d'] <= STRICT_M):
                high = False
            rec['notes'].append('street address differs')
        rec['confidence'] = 'high' if high else 'low'
        if b['pool']:
            fcat, ffeats, fcats = fsq_mapping(p['labels'])
            if len(fcats) > 1:
                rec['notes'].append('fsq categories ' + '+'.join(fcats) + f' -> {fcat}')
            new_cat = v['category']
            if fcat and v['category'] in OVERRIDABLE and fcat != v['category']:
                new_cat = fcat
            rec['proposedCategory'] = new_cat
            rec['proposedFeatures'] = sorted(set(v['features']) | set(ffeats))
        else:
            rec['notes'].append('matched FSQ place has no bar/nightlife label')
    else:
        near_miss = sorted(cands, key=lambda c: (-c['sim'], c['d']))[:1]
        if near_miss:
            c = near_miss[0]
            rec['notes'].append(f"nearest name candidate rejected: {fsq[c['i']]['name']} ({c['d']:.0f} m, {c['sim']:.2f})")
    matches.append(rec)

json.dump(matches, open(f'{OUT}/matches-all.json', 'w'), indent=1, ensure_ascii=False)

# ---------------------------------------------------------------------------
# Metrics
# ---------------------------------------------------------------------------
M = {}
n = len(matches)
m_any = [r for r in matches if r['fsqId']]
m_pool = [r for r in m_any if r['fsqIsBarNightlife']]
M['venues'] = n
M['matched_any'] = len(m_any)
M['matched_any_high'] = sum(r['confidence'] == 'high' for r in m_any)
M['matched_any_low'] = sum(r['confidence'] == 'low' for r in m_any)
M['matched_bar_nightlife'] = len(m_pool)
M['matched_bar_nightlife_high'] = sum(r['confidence'] == 'high' for r in m_pool)
M['matched_bar_nightlife_low'] = sum(r['confidence'] == 'low' for r in m_pool)
M['matched_non_bar'] = len(m_any) - len(m_pool)
M['non_bar_top_labels'] = collections.Counter((r['fsqCategories'] or ['(none)'])[0] for r in m_any if not r['fsqIsBarNightlife']).most_common(8)
M['ambiguous'] = sum(r['ambiguous'] for r in m_any)
M['address_check'] = collections.Counter(r['addressCheck'] for r in m_any).most_common()
M['address_check_pool'] = collections.Counter(r['addressCheck'] for r in m_pool).most_common()
changed = [r for r in matches if r['proposedCategory'] != r['currentCategory']]
M['category_changes'] = len(changed)
M['category_changes_high'] = sum(r['confidence'] == 'high' for r in changed)
M['change_matrix'] = collections.Counter(f"{r['currentCategory']} -> {r['proposedCategory']}" for r in changed).most_common()
M['category_before'] = collections.Counter(r['currentCategory'] for r in matches).most_common()
M['category_after'] = collections.Counter(r['proposedCategory'] for r in matches).most_common()

def effective(cat, feats):
    return set(IMPLIES.get(cat, [])) | set(feats)
fb = collections.Counter(f for r in matches for f in effective(r['currentCategory'], r['currentFeatures']))
fa = collections.Counter(f for r in matches for f in effective(r['proposedCategory'], r['proposedFeatures']))
M['features_effective_before_after'] = {k: [fb.get(k, 0), fa.get(k, 0)] for k in
    ['cocktails', 'wine', 'beer', 'dive', 'pub', 'dancing', 'live_music', 'outdoor', 'sports', 'karaoke', 'games', 'lgbtq', 'late_night']}
sb = collections.Counter(f for r in matches for f in r['currentFeatures'])
sa = collections.Counter(f for r in matches for f in r['proposedFeatures'])
M['features_stored_before_after'] = {k: [sb.get(k, 0), sa.get(k, 0)] for k in M['features_effective_before_after']}
M['order_vs_fixed_disagree'] = sum(1 for r in m_pool if fsq_mapping(r['fsqCategories'])[0] != fixed_mapping(r['fsqCategories']))
M['multi_category_conflicts'] = collections.Counter(nt for r in m_pool for nt in r['notes'] if nt.startswith('fsq categories')).most_common(25)
closed = [r for r in m_any if r['dateClosed']]
M['matched_closed'] = len(closed)
M['matched_closed_high'] = sum(r['confidence'] == 'high' for r in closed)
M['matched_closed_by_year'] = collections.Counter(r['dateClosed'][:4] for r in closed).most_common()
M['closed_dupe_ignored'] = sum('closed duplicate in FSQ ignored' in r['notes'] for r in m_any)
M['refreshed_year_of_matches'] = sorted(collections.Counter((r['fsqDateRefreshed'] or '????')[:4] for r in m_any).items())
json.dump(M, open(f'{OUT}/metrics.json', 'w'), indent=1)
for k, val in M.items():
    print(k, ':', val)

# ---------------------------------------------------------------------------
# Coverage gap
# ---------------------------------------------------------------------------
QUEENS = {'queens', 'astoria', 'long island city', 'flushing', 'jamaica', 'ridgewood', 'forest hills', 'jackson heights',
          'sunnyside', 'woodside', 'elmhurst', 'east elmhurst', 'corona', 'bayside', 'fresh meadows', 'rego park',
          'kew gardens', 'maspeth', 'middle village', 'glendale', 'ozone park', 'south ozone park', 'richmond hill',
          'south richmond hill', 'howard beach', 'far rockaway', 'rockaway park', 'arverne', 'whitestone', 'college point',
          'little neck', 'douglaston', 'oakland gardens', 'hollis', 'queens village', 'st. albans', 'saint albans',
          'springfield gardens', 'rosedale', 'cambria heights', 'laurelton', 'woodhaven', 'bellerose', 'glen oaks',
          'breezy point', 'broad channel'}
def borough(p):
    z = (p['postcode'] or '').strip()[:5]
    if re.fullmatch(r'\d{5}', z):
        p3 = z[:3]
        if p3 in ('100', '101', '102'): return 'Manhattan'
        if p3 == '103': return 'Staten Island'
        if p3 == '104': return 'Bronx'
        if p3 == '112': return 'Brooklyn'
        if p3 in ('111', '113', '114', '116') or z in ('11004', '11005'): return 'Queens'
        return 'outside'
    c = (p['locality'] or '').strip().lower()
    if not c: return None
    if c in ('new york', 'new york city', 'manhattan', 'nyc'): return 'Manhattan'
    if c == 'brooklyn': return 'Brooklyn'
    if c in ('bronx', 'the bronx'): return 'Bronx'
    if c == 'staten island': return 'Staten Island'
    if c in QUEENS: return 'Queens'
    return 'outside'

vgrid = collections.defaultdict(list)
for j, v in enumerate(venues):
    vgrid[cell(v['latitude'], v['longitude'])].append(j)
matched_ids = {r['fsqId'] for r in matches if r['fsqId']}
def covered(p):
    if p['id'] in matched_ids:
        return True
    ci, cj = cell(p['lat'], p['lng'])
    for di in range(-2, 3):
        for dj in range(-2, 3):
            for j in vgrid.get((ci + di, cj + dj), ()):
                v = venues[j]
                d = haversine(p['lat'], p['lng'], v['latitude'], v['longitude'])
                if d <= SEARCH_M:
                    s = name_sim(v['name'], p['name'])
                    if accepted(s, d, long_core(v['name']) and long_core(p['name'])):
                        return True
    return False

pool = [p for p in fsq if is_pool(p['labels'])]
G = {'pool_in_bbox': len(pool)}
nyc = [p for p in pool if borough(p) not in ('outside', None)]
G['pool_nyc'] = len(nyc)
G['pool_unknown_borough'] = sum(borough(p) is None for p in pool)
open_nyc = [p for p in nyc if p['closed'] is None]
G['pool_nyc_open'] = len(open_nyc)
fresh = [p for p in open_nyc if (p['refreshed'] or '') >= '2024-01-01']
G['pool_nyc_open_fresh'] = len(fresh)
unc_open = [p for p in open_nyc if not covered(p)]
unc_fresh = [p for p in fresh if not covered(p)]
G['unmatched_open'] = len(unc_open)
G['unmatched_open_fresh'] = len(unc_fresh)
# FSQ often lists one place twice: collapse same-core names within 75 m.
def dedupe(ps):
    seen, out = [], []
    for p in sorted(ps, key=lambda p: p['refreshed'] or '', reverse=True):
        k = core(fold(p['name']))
        if any(k == k2 and haversine(p['lat'], p['lng'], a, b) <= 75 for k2, a, b in seen):
            continue
        seen.append((k, p['lat'], p['lng']))
        out.append(p)
    return out
G['unmatched_open_fresh_deduped'] = len(dedupe(unc_fresh))
G['unmatched_open_deduped'] = len(dedupe(unc_open))
G['unmatched_fresh_by_category'] = collections.Counter(fsq_mapping(p['labels'])[0] or 'bar/lounge (no specific category)' for p in dedupe(unc_fresh)).most_common()
G['unmatched_fresh_by_borough'] = collections.Counter(borough(p) for p in dedupe(unc_fresh)).most_common()
G['matched_share_of_fresh'] = round(1 - len(unc_fresh) / max(1, len(fresh)), 3)
# Stricter: FSQ's first label is itself a bar/nightlife label (drops restaurants and event spaces with a side "Bar").
primary = [p for p in dedupe(unc_fresh) if p['labels'] and p['labels'][0] in POOL_LABELS]
G['unmatched_fresh_deduped_primary_bar'] = len(primary)
G['unmatched_fresh_primary_bar_by_category'] = collections.Counter(fsq_mapping(p['labels'])[0] or 'bar/lounge (no specific category)' for p in primary).most_common()
rng = random.Random(20261219)
sample = rng.sample(primary, 10)
G['examples'] = [f"{p['name']} ({p['address'] or 'no address'}; {', '.join(l.split(' > ')[-1] for l in p['labels'])})" for p in sample]
json.dump(G, open(f'{OUT}/coverage.json', 'w'), indent=1, ensure_ascii=False)
for k, val in G.items():
    print(k, ':', val)
