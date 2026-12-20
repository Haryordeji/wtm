// Taste vocabulary shared by users and venues.
//
// A user's onboarding picks (User.vibes) and a venue's features (Venue.features)
// use the same keys, so "how well does this place fit me" is a comparison of
// two vectors over one small, human-readable vocabulary. Keys are stored in
// the database and sent to the app: never rename one, only add.

export const VIBES = [
  { key: 'cocktails', label: 'Cocktails' },
  { key: 'wine', label: 'Wine bars' },
  { key: 'beer', label: 'Craft beer' },
  { key: 'dive', label: 'Dive bars' },
  { key: 'pub', label: 'Pubs' },
  { key: 'dancing', label: 'Dancing' },
  { key: 'live_music', label: 'Live music' },
  { key: 'outdoor', label: 'Rooftops & patios' },
  { key: 'sports', label: 'Sports bars' },
  { key: 'karaoke', label: 'Karaoke' },
  { key: 'games', label: 'Pool & darts' },
  { key: 'lgbtq', label: 'LGBTQ+' },
  { key: 'late_night', label: 'Open late' },
] as const;

export type Vibe = (typeof VIBES)[number]['key'];
export const VIBE_KEYS: readonly string[] = VIBES.map((v) => v.key);
export const isValidVibe = (key: unknown): key is Vibe =>
  typeof key === 'string' && VIBE_KEYS.includes(key);
export const vibeLabel = (key: string): string =>
  VIBES.find((v) => v.key === key)?.label ?? key;

// Lower-case phrases for "Matches your taste: cocktails, live music".
export const VIBE_PHRASES: Record<Vibe, string> = {
  cocktails: 'cocktails',
  wine: 'wine',
  beer: 'craft beer',
  dive: 'dive bars',
  pub: 'pubs',
  dancing: 'dancing',
  live_music: 'live music',
  outdoor: 'outdoor drinks',
  sports: 'sports',
  karaoke: 'karaoke',
  // The chip's own words, so one vibe has one name; "and" would read
  // "cocktails and pool and darts".
  games: 'pool\u00a0&\u00a0darts', // no-break spaces: no line starts with "&"
  lgbtq: 'LGBTQ+ spots',
  late_night: 'late nights',
};

export const VENUE_CATEGORIES = [
  { key: 'cocktail_bar', label: 'Cocktail bar', implies: ['cocktails'] },
  { key: 'wine_bar', label: 'Wine bar', implies: ['wine'] },
  { key: 'beer_bar', label: 'Beer bar', implies: ['beer'] },
  { key: 'brewery', label: 'Brewery', implies: ['beer'] },
  { key: 'beer_garden', label: 'Beer garden', implies: ['beer', 'outdoor'] },
  { key: 'pub', label: 'Pub', implies: ['pub'] },
  { key: 'dive_bar', label: 'Dive bar', implies: ['dive'] },
  { key: 'sports_bar', label: 'Sports bar', implies: ['sports'] },
  { key: 'bar', label: 'Bar', implies: [] },
  { key: 'nightclub', label: 'Club', implies: ['dancing', 'late_night'] },
  { key: 'music_venue', label: 'Live music', implies: ['live_music'] },
  { key: 'karaoke', label: 'Karaoke', implies: ['karaoke'] },
] as const;

export type VenueCategory = (typeof VENUE_CATEGORIES)[number]['key'];
export const isValidCategory = (key: unknown): key is VenueCategory =>
  typeof key === 'string' && VENUE_CATEGORIES.some((c) => c.key === key);
export const categoryLabel = (key: string): string =>
  VENUE_CATEGORIES.find((c) => c.key === key)?.label ?? 'Bar';
// What a place offers, as a plain fact from its data: shown when a card has
// nothing more personal to say. Category-implied keys (cocktails, wine, dive,
// pub) are left out because the card already shows the category, and
// late_night because the card already shows the hours.
export const FEATURE_FACTS: Partial<Record<Vibe, string>> = {
  live_music: 'Live music',
  outdoor: 'Outdoor seating',
  // "or": a sport tag or a pool hall can mean either, and a darts-only bar
  // shouldn't promise a pool table (UX fourteenth pass). The chip and the
  // taste line say "pool & darts", the vibe's name.
  games: 'Pool or darts',
  sports: 'Shows the game',
  karaoke: 'Karaoke',
  lgbtq: 'LGBTQ+ bar',
  dancing: 'Dancing',
  beer: 'Craft beer',
};

// ---------------------------------------------------------------------------
// When each kind of place fits. These are hand-set priors (assumptions, not
// measured): a wine bar fits 7pm better than 2am, a club the reverse. They
// only nudge ranking (see CONTEXT_WEIGHT in recommendation.ts) and should be
// replaced by observed engagement by hour once there's enough of it.
// ---------------------------------------------------------------------------

export type TimeBucket = 'day' | 'early' | 'prime' | 'late' | 'very_late';

// New York local hour -> bucket. day 5:00-15:59, early 16-19, prime 20-23,
// late 0-1, very_late 2-4.
export const timeBucketForHour = (hour: number): TimeBucket => {
  if (hour >= 5 && hour < 16) return 'day';
  if (hour >= 16 && hour < 20) return 'early';
  if (hour >= 20) return 'prime';
  if (hour < 2) return 'late';
  return 'very_late';
};

export const CATEGORY_TIME_FIT: Record<VenueCategory, Record<TimeBucket, number>> = {
  cocktail_bar: { day: 0.2, early: 0.7, prime: 1.0, late: 0.8, very_late: 0.3 },
  wine_bar: { day: 0.4, early: 1.0, prime: 0.9, late: 0.4, very_late: 0.1 },
  beer_bar: { day: 0.6, early: 1.0, prime: 0.9, late: 0.6, very_late: 0.3 },
  brewery: { day: 0.8, early: 1.0, prime: 0.8, late: 0.3, very_late: 0.1 },
  beer_garden: { day: 0.9, early: 1.0, prime: 0.8, late: 0.4, very_late: 0.1 },
  pub: { day: 0.6, early: 1.0, prime: 0.9, late: 0.6, very_late: 0.3 },
  dive_bar: { day: 0.4, early: 0.6, prime: 0.9, late: 1.0, very_late: 0.8 },
  sports_bar: { day: 0.7, early: 1.0, prime: 0.9, late: 0.6, very_late: 0.2 },
  bar: { day: 0.4, early: 0.8, prime: 1.0, late: 0.8, very_late: 0.4 },
  nightclub: { day: 0.0, early: 0.1, prime: 0.6, late: 1.0, very_late: 1.0 },
  music_venue: { day: 0.2, early: 0.6, prime: 1.0, late: 0.7, very_late: 0.3 },
  karaoke: { day: 0.2, early: 0.4, prime: 0.9, late: 1.0, very_late: 0.7 },
};

// Clubs are mostly a Thursday-Saturday thing. Day 0 = Sunday (JS getDay).
export const weekdayFit = (category: VenueCategory, nightOfWeek: number): number =>
  category === 'nightclub' && ![4, 5, 6].includes(nightOfWeek) ? 0.6 : 1.0;

// ---------------------------------------------------------------------------
// What a night taught us about a place: one-tap chips in the next-day
// check-in. Stored per person (VenueTag) and shown only as counts.
// ---------------------------------------------------------------------------

export const VENUE_TAGS = [
  { key: 'talkable', label: 'Easy to talk' },
  { key: 'loud', label: 'Loud' },
  { key: 'dancing', label: 'Dancing' },
  { key: 'chill', label: 'Chill' },
  { key: 'packed', label: 'Packed' },
  { key: 'good_for_groups', label: 'Good for groups' },
  { key: 'great_drinks', label: 'Great drinks' },
  { key: 'cheap', label: 'Cheap drinks' },
  { key: 'pricey', label: 'Pricey' },
  { key: 'no_cover', label: 'No cover' },
  { key: 'cover', label: 'Cover charge' },
  { key: 'long_line', label: 'Long line' },
] as const;

// A tag counts (shown on a place, or used as a reason) only once this many
// people said it, not counting anyone blocked either way: a count of one or
// two can point at a person. Same floor as circle counts (D-015).
export const TAG_MIN_PEOPLE = 3;

export const isValidVenueTag = (key: unknown): boolean =>
  typeof key === 'string' && VENUE_TAGS.some((t) => t.key === key);
export const venueTagLabel = (key: string): string => VENUE_TAGS.find((t) => t.key === key)?.label ?? key;

export const REPORT_KINDS = ['wrong_hours', 'closed', 'wrong_location', 'not_a_bar', 'other'] as const;
export const DISMISS_REASONS = ['not_my_vibe', 'too_far', 'been_there', 'closed', 'other'] as const;
