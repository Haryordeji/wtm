// Recommendation engine: gathers inputs from the database, scores candidates
// with scoring.ts, re-ranks for diversity and shapes the response.
//
// Everything is computed per request from base tables. At WTM's current scale
// (thousands of venues, few users) that's a handful of indexed queries. When
// engagement grows, the per-venue aggregates (popularity, fan vibes,
// co-engagement) are the parts to precompute; the scoring stays the same.

import { randomUUID } from 'crypto';
import { Prisma, RatingValue } from '@prisma/client';
import prisma from '../../utils/prisma.util';
import { boundingBox, distanceMeters, LatLng } from '../../utils/geo.util';
import { boroughAt, howFar } from '../../utils/water.util';
import { hoursStatus, HoursStatus } from '../../utils/hours.util';
import { categoryLabel, isValidCategory, VIBE_KEYS, VenueCategory } from '../../constants/taste';
import { RecommendationMode, SEARCH, SIMILAR, SOCIAL, TASTE, VIBE_FILTER } from '../../constants/recommendation';
import { getViewerGraph, ViewerGraph } from '../social-graph.service';
import { tasteAffinity, TasteVector, userTasteVector, venueFeatureKeys, venueTasteVector, WeightedVenue } from './taste';
import { CandidateSignals, crowdReason, FriendSignal, hoursFit, netPeople, nightContext, NightPhase, openThisEvening, promoteTopReason, pruneCommonReasons, Reason, scoreCandidate, ScoringContext, ViewerVenueState } from './scoring';
import { diversify } from './diversify';
import { boroughAround } from '../venue-view.service';

// ---------------------------------------------------------------------------
// Public types (the API response shape)
// ---------------------------------------------------------------------------

export interface PersonRef {
  id: string;
  firstName: string;
}

export interface VenueSummary {
  id: string;
  name: string;
  category: string;
  categoryLabel: string;
  neighborhood: string | null;
  address: string | null;
  latitude: number;
  longitude: number;
}

export interface RecommendationItem {
  venue: VenueSummary;
  distanceMeters: number | null;
  walkMinutes: number | null;
  hours: HoursStatus;
  reasons: Array<{ kind: string; text: string }>;
  social: {
    going: PersonRef[];
    loved: PersonRef[];
    liked: PersonRef[];
    saved: PersonRef[];
    circleCount: number | null;
  };
  viewer: { saved: boolean; rating: RatingValue | null; planned: boolean };
}

export interface RecommendInput {
  userId: string;
  mode: RecommendationMode;
  anchor: LatLng | null; // required unless venueIds is given
  vibe?: string | null;
  limit?: number;
  at?: Date;
  venueIds?: string[]; // score exactly these (venue detail), skipping the area search
  // Browsing an area (not where you are). The list is that neighborhood and
  // its edges, in its borough: a circle around Williamsburg or Dumbo
  // otherwise reaches across the East River into Manhattan.
  area?: { borough: string | null } | null;
  // How many times the app showed each place in the last 7 days with nothing
  // done about it, from the phone (D-035). Never stored or logged.
  seen?: ReadonlyMap<string, number>;
}

// ---------------------------------------------------------------------------
// City-wide popularity scale, cached briefly. Normalizing by the city maximum
// (not the current list's) keeps "popular" honest in quiet areas. Counted as
// each place's popularity is: each person once, at their best (a love, a
// like, or a save), and a save beside a meh not at all.
// ---------------------------------------------------------------------------

let popularityScale: { value: number; at: number } | null = null;
const POPULARITY_SCALE_TTL_MS = 10 * 60 * 1000;

export async function cityPopularityMax(): Promise<number> {
  if (popularityScale && Date.now() - popularityScale.at < POPULARITY_SCALE_TTL_MS) return popularityScale.value;
  const rows = await prisma.$queryRaw<Array<{ max: number | null }>>(Prisma.sql`
    SELECT MAX(score)::float AS max FROM (
      SELECT venue_id, SUM(w) AS score FROM (
        SELECT venue_id, user_id, MAX(w) AS w FROM (
          SELECT r.venue_id, r.user_id, CASE r.value WHEN 'loved' THEN 1.0 WHEN 'liked' THEN 0.5 ELSE 0 END AS w
            FROM ratings r JOIN users u ON u.id = r.user_id WHERE u.activity_visibility = 'friends'
          UNION ALL
          SELECT s.venue_id, s.user_id, 0.4 AS w
            FROM saves s JOIN users u ON u.id = s.user_id WHERE u.activity_visibility = 'friends'
              AND NOT EXISTS (SELECT 1 FROM ratings m WHERE m.venue_id = s.venue_id AND m.user_id = s.user_id AND m.value = 'meh')
        ) e GROUP BY venue_id, user_id
      ) p GROUP BY venue_id
    ) t`);
  const value = Math.max(1, rows[0]?.max ?? 1);
  popularityScale = { value, at: Date.now() };
  return value;
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

const DAY_MS = 24 * 60 * 60 * 1000;
const ageDays = (d: Date, at: Date) => Math.max(0, (at.getTime() - d.getTime()) / DAY_MS);

const ratingWeight = (v: RatingValue) =>
  v === 'loved' ? TASTE.INTERACTION_WEIGHTS.loved : v === 'liked' ? TASTE.INTERACTION_WEIGHTS.liked : TASTE.INTERACTION_WEIGHTS.meh;

const venueSelect = {
  id: true,
  name: true,
  category: true,
  features: true,
  neighborhood: true,
  address: true,
  latitude: true,
  longitude: true,
  weeklyHours: true,
  dataQuality: true,
  borough: true,
} as const;

type CandidateVenue = Prisma.VenueGetPayload<{ select: typeof venueSelect }>;

async function venuesNear(anchor: LatLng, radiusM: number, borough?: string | null): Promise<CandidateVenue[]> {
  const box = boundingBox(anchor, radiusM);
  const rows = await prisma.venue.findMany({
    where: {
      active: true,
      ...(borough ? { borough } : {}),
      latitude: { gte: box.minLat, lte: box.maxLat },
      longitude: { gte: box.minLng, lte: box.maxLng },
    },
    select: venueSelect,
  });
  return rows.filter((v) => distanceMeters(anchor, { lat: v.latitude, lng: v.longitude }) <= radiusM);
}

// Taste vectors for several people from their vibes and history.
async function tasteVectorsFor(userIds: string[]): Promise<Map<string, TasteVector>> {
  const out = new Map<string, TasteVector>();
  if (!userIds.length) return out;
  const [users, ratings, saves] = await Promise.all([
    prisma.user.findMany({ where: { id: { in: userIds } }, select: { id: true, vibes: true } }),
    prisma.rating.findMany({
      where: { userId: { in: userIds } },
      select: { userId: true, value: true, venue: { select: { category: true, features: true } } },
    }),
    prisma.save.findMany({
      where: { userId: { in: userIds } },
      select: { userId: true, venue: { select: { category: true, features: true } } },
    }),
  ]);
  const history = new Map<string, WeightedVenue[]>(userIds.map((id) => [id, []]));
  for (const r of ratings) history.get(r.userId)?.push({ ...r.venue, weight: ratingWeight(r.value) });
  for (const s of saves) history.get(s.userId)?.push({ ...s.venue, weight: TASTE.INTERACTION_WEIGHTS.saved });
  for (const u of users) out.set(u.id, userTasteVector(u.vibes, history.get(u.id) ?? []));
  return out;
}

// ---------------------------------------------------------------------------
// recommend()
// ---------------------------------------------------------------------------

export async function recommend(input: RecommendInput): Promise<{
  requestId: string;
  items: RecommendationItem[];
  candidateCount: number;
  // Vibe chips worth offering here tonight (VIBE_FILTER), counted the same
  // with or without a vibe applied; null for specific venues.
  availableVibes: string[] | null;
  // Whether "tonight" meant the night under way or the evening ahead (NIGHT).
  phase: NightPhase;
}> {
  const at = input.at ?? new Date();
  const limit = Math.min(input.limit ?? SEARCH.DEFAULT_LIMIT, SEARCH.MAX_LIMIT);
  const userId = input.userId;

  // 1. Candidates.
  let candidates: CandidateVenue[];
  if (input.venueIds) {
    candidates = await prisma.venue.findMany({ where: { id: { in: input.venueIds } }, select: venueSelect });
  } else {
    if (!input.anchor) throw new Error('anchor required');
    const borough = input.area?.borough ?? null;
    // A chosen area keeps to itself, vibe or not (D-028): its chips are
    // counted from these same places, so a chip shows what it promised. Near
    // you, a vibe chip keeps few places, so it looks further out from the start.
    const radius = input.area
      ? SEARCH.AREA_RADIUS_M
      : input.vibe
        ? Math.max(SEARCH.TONIGHT_WIDE_RADIUS_M, SEARCH.EXPLORE_RADIUS_M)
        : input.mode === 'tonight'
          ? SEARCH.TONIGHT_RADIUS_M
          : SEARCH.EXPLORE_RADIUS_M;
    candidates = await venuesNear(input.anchor, radius, borough);
    if (input.area && candidates.length < SEARCH.AREA_MIN_CANDIDATES) {
      candidates = await venuesNear(input.anchor, SEARCH.TONIGHT_RADIUS_M, borough);
    } else if (!input.vibe && !input.area && input.mode === 'tonight' && candidates.length < SEARCH.MIN_CANDIDATES) {
      candidates = await venuesNear(input.anchor, SEARCH.TONIGHT_WIDE_RADIUS_M);
    }
  }
  const candidateIds = candidates.map((v) => v.id);
  // Which side of the water walks start on (D-044): a chosen area's borough,
  // or the one the places around the anchor are in. Near you, those are
  // among the candidates already (every place within 2.5 km or more).
  const side = !input.anchor ? null : input.area?.borough ?? (input.venueIds ? await boroughAround(input.anchor) : boroughAt(input.anchor, candidates));

  // 2. The viewer and their graph.
  const [viewer, graph] = await Promise.all([
    prisma.user.findUniqueOrThrow({
      where: { id: userId },
      select: {
        vibes: true,
        ratings: { select: { venueId: true, value: true, updatedAt: true, venue: { select: { name: true, category: true, features: true } } } },
        saves: { select: { venueId: true, venue: { select: { category: true, features: true } } } },
        dismissals: { select: { venueId: true, venue: { select: { category: true, features: true } } } },
        plans: { where: { expiresAt: { gt: at } }, select: { venueId: true } },
      },
    }),
    getViewerGraph(userId),
  ]);

  const viewerHistory: WeightedVenue[] = [
    ...viewer.ratings.map((r) => ({ ...r.venue, weight: ratingWeight(r.value) })),
    ...viewer.saves.map((s) => ({ ...s.venue, weight: TASTE.INTERACTION_WEIGHTS.saved })),
    ...viewer.dismissals.map((d) => ({ ...d.venue, weight: TASTE.INTERACTION_WEIGHTS.dismissed })),
  ];
  const userTaste = userTasteVector(viewer.vibes, viewerHistory);
  const dismissed = new Set(viewer.dismissals.map((d) => d.venueId));
  const viewerRatings = new Map(viewer.ratings.map((r) => [r.venueId, r.value]));
  // Rated in the last week, from any screen: not a pick being skipped (D-035).
  const ratedThisWeek = new Set(viewer.ratings.filter((r) => ageDays(r.updatedAt, at) <= 7).map((r) => r.venueId));
  const viewerSaves = new Set(viewer.saves.map((s) => s.venueId));
  const viewerPlans = new Set(viewer.plans.map((p) => p.venueId));

  // 3. Engagement with the candidates from people whose activity is visible.
  //    Blocked people never count, not even in anonymous aggregates.
  const [ratingRows, saveRows, planRows] = await Promise.all([
    prisma.rating.findMany({
      where: { venueId: { in: candidateIds }, userId: { not: userId }, user: { activityVisibility: 'friends' } },
      select: { userId: true, venueId: true, value: true, updatedAt: true, user: { select: { firstName: true, vibes: true } } },
    }),
    prisma.save.findMany({
      where: { venueId: { in: candidateIds }, userId: { not: userId }, user: { activityVisibility: 'friends' } },
      select: { userId: true, venueId: true, createdAt: true, user: { select: { firstName: true, vibes: true } } },
    }),
    // Plans are shared on purpose, so they ignore activityVisibility.
    prisma.plan.findMany({
      where: { venueId: { in: candidateIds }, userId: { in: graph.friendIds }, expiresAt: { gt: at } },
      select: { userId: true, venueId: true, user: { select: { firstName: true } } },
    }),
  ]);

  // Per-venue aggregates.
  interface Agg {
    fans: Map<string, number>; // userId -> strongest positive weight (pop/fan vibes/co-engagement)
    fanVibes: TasteVector;
    friend: FriendSignal[];
    circle: Map<string, number>; // userId -> 1 (loved) or 0.5
    // With a vibe chip: people into that vibe who loved, liked or saved the
    // place, and those who rated it meh.
    vibeFans: Set<string>;
    vibeMehs: Set<string>;
    // Everyone who rated it meh: saving it too doesn't make them a fan.
    mehs: Set<string>;
  }
  const agg = new Map<string, Agg>(
    candidateIds.map((id) => [id, { fans: new Map(), fanVibes: {}, friend: [], circle: new Map(), vibeFans: new Set(), vibeMehs: new Set(), mehs: new Set() }])
  );
  const intoVibe = (vibes: string[]) => !!input.vibe && vibes.includes(input.vibe);
  const blocked = graph.blocked;

  const addPositive = (a: Agg, uid: string, weight: number, vibes: string[]) => {
    const prev = a.fans.get(uid) ?? 0;
    if (weight > prev) {
      a.fans.set(uid, weight);
      for (const v of vibes) a.fanVibes[v] = (a.fanVibes[v] ?? 0) + (weight - prev);
    }
  };

  for (const r of ratingRows) {
    if (blocked.has(r.userId)) continue;
    const a = agg.get(r.venueId)!;
    const w = r.value === 'loved' ? 1 : r.value === 'liked' ? 0.5 : 0;
    if (w > 0) addPositive(a, r.userId, w, r.user.vibes);
    else a.mehs.add(r.userId);
    if (intoVibe(r.user.vibes)) (w > 0 ? a.vibeFans : a.vibeMehs).add(r.userId);
    if (graph.visibleFriendIds.has(r.userId)) {
      a.friend.push({ userId: r.userId, firstName: r.user.firstName, kind: r.value, ageDays: ageDays(r.updatedAt, at), affinity: 0.5 });
    } else if (graph.circleIds.has(r.userId) && w > 0) {
      a.circle.set(r.userId, Math.max(a.circle.get(r.userId) ?? 0, w));
    }
  }
  for (const s of saveRows) {
    if (blocked.has(s.userId)) continue;
    const a = agg.get(s.venueId)!;
    if (!a.mehs.has(s.userId)) addPositive(a, s.userId, 0.4, s.user.vibes);
    if (intoVibe(s.user.vibes)) a.vibeFans.add(s.userId);
    if (graph.visibleFriendIds.has(s.userId)) {
      a.friend.push({ userId: s.userId, firstName: s.user.firstName, kind: 'saved', ageDays: ageDays(s.createdAt, at), affinity: 0.5 });
    } else if (graph.circleIds.has(s.userId) && !a.mehs.has(s.userId)) {
      a.circle.set(s.userId, Math.max(a.circle.get(s.userId) ?? 0, 0.5));
    }
  }
  for (const p of planRows) {
    agg.get(p.venueId)!.friend.push({ userId: p.userId, firstName: p.user.firstName, kind: 'going', ageDays: 0, affinity: 0.5 });
  }

  // 4. Friend affinity: friends whose taste matches yours count for more.
  const signalFriendIds = new Set<string>();
  for (const a of agg.values()) for (const f of a.friend) signalFriendIds.add(f.userId);
  const friendTastes = await tasteVectorsFor(Array.from(signalFriendIds));
  for (const a of agg.values()) {
    for (const f of a.friend) f.affinity = tasteAffinity(userTaste, friendTastes.get(f.userId) ?? {});
  }

  // 5. "Fans of X love it too": co-engagement with the viewer's favorites.
  const anchors = viewer.ratings
    .filter((r) => r.value !== 'meh')
    .sort((a, b) => b.updatedAt.getTime() - a.updatedAt.getTime())
    .slice(0, SIMILAR.MAX_ANCHORS);
  const anchorFans = new Map<string, Set<string>>();
  if (anchors.length) {
    const anchorIds = anchors.map((a) => a.venueId);
    const [aRatings, aSaves] = await Promise.all([
      prisma.rating.findMany({
        where: { venueId: { in: anchorIds }, userId: { not: userId }, user: { activityVisibility: 'friends' } },
        select: { venueId: true, userId: true, value: true },
      }),
      prisma.save.findMany({
        where: { venueId: { in: anchorIds }, userId: { not: userId }, user: { activityVisibility: 'friends' } },
        select: { venueId: true, userId: true },
      }),
    ]);
    // A save next to a meh isn't a fan's (netPeople).
    const mehs = new Set(aRatings.filter((r) => r.value === 'meh').map((r) => `${r.venueId}:${r.userId}`));
    const anchorFanRows = [...aRatings.filter((r) => r.value !== 'meh'), ...aSaves.filter((s) => !mehs.has(`${s.venueId}:${s.userId}`))];
    for (const row of anchorFanRows) {
      if (blocked.has(row.userId)) continue;
      if (!anchorFans.has(row.venueId)) anchorFans.set(row.venueId, new Set());
      anchorFans.get(row.venueId)!.add(row.userId);
    }
  }
  const anchorName = new Map(anchors.map((a) => [a.venueId, a.venue.name]));

  // 6. Score.
  const popMax = await cityPopularityMax();
  const night = nightContext(at, input.mode);
  const ctx: ScoringContext = {
    mode: input.mode,
    phase: night.phase,
    timeBucket: night.timeBucket,
    nightOfWeek: night.nightOfWeek,
    nearScaleM: SEARCH.NEAR_SCALE_M[input.mode],
    userTaste,
    vibe: input.vibe ?? undefined,
  };

  const scored: Array<{
    venue: CandidateVenue;
    distanceM: number | null;
    walk: number | null;
    hours: ReturnType<typeof hoursStatus>;
    score: number;
    reasons: Reason[];
    agg: Agg;
    viewerState: ViewerVenueState;
    category: string;
    neighborhood: string | null;
    lat: number;
    lng: number;
    // On a vibe chip, tagged with that vibe (not there on its crowd's word).
    onChip: boolean;
  }> = [];

  // Chips count every place open nearby, with or without a chip selected, so
  // they stay true when the area changes while one is on (UX review, third pass).
  const vibeCounts = !input.venueIds ? new Map<string, number>() : null;
  for (const v of candidates) {
    if (dismissed.has(v.id) && !input.venueIds) continue;
    const category: VenueCategory = isValidCategory(v.category) ? v.category : 'bar';
    const a = agg.get(v.id)!;
    const venueTaste = venueTasteVector(category, v.features, a.fanVibes, a.fans.size);
    // On foot: over a bridge where a river's in the way, with no walk where
    // none gets there (B-50).
    const far = input.anchor ? howFar(input.anchor, side, { lat: v.latitude, lng: v.longitude }, v.borough) : null;
    const distanceM = far?.meters ?? null;
    const noWalk = far !== null && far.walkMinutes === null;
    const hours = hoursStatus(v.weeklyHours, at);
    const opensThisEvening = night.phase === 'ahead' ? openThisEvening(v.weeklyHours, at) : null;
    if (vibeCounts && distanceM !== null && !noWalk && distanceM <= VIBE_FILTER.CHIP_RADIUS_M && !hoursFit(ctx, hours, opensThisEvening).excluded) {
      for (const key of VIBE_KEYS) if ((venueTaste[key] ?? 0) >= VIBE_FILTER.MIN_EVIDENCE) vibeCounts.set(key, (vibeCounts.get(key) ?? 0) + 1);
    }
    // A vibe chip ("Wine bars") keeps places with real evidence of that vibe,
    // from the data or from enough of the people who go there (VIBE_FILTER).
    const vibeEvidence = input.vibe ? venueTaste[input.vibe] ?? 0 : 1;
    if (input.vibe && vibeEvidence < VIBE_FILTER.MIN_EVIDENCE) continue;
    const vibeFromCrowd = !!input.vibe && !venueFeatureKeys(category, v.features).includes(input.vibe);

    let similar: CandidateSignals['similar'] = null;
    const fans = new Set(a.fans.keys());
    if (fans.size) {
      for (const [anchorId, anchorSet] of anchorFans) {
        if (anchorId === v.id) continue;
        let shared = 0;
        for (const uid of anchorSet) if (fans.has(uid)) shared++;
        if (shared < SIMILAR.MIN_SHARED_PEOPLE) continue;
        const sim = (shared / Math.sqrt(anchorSet.size * fans.size)) * (shared / (shared + SIMILAR.SHRINKAGE));
        if (!similar || sim > similar.score) similar = { anchorName: anchorName.get(anchorId) ?? 'a favorite', score: sim };
      }
    }

    let popRaw = 0;
    for (const w of a.fans.values()) popRaw += w;
    const circleWeighted = Array.from(a.circle.values()).reduce((s, w) => s + w, 0);

    const viewerState: ViewerVenueState = {
      saved: viewerSaves.has(v.id),
      rating: viewerRatings.get(v.id) ?? null,
      planned: viewerPlans.has(v.id),
    };

    const result = scoreCandidate(ctx, {
      category,
      features: v.features,
      venueTaste,
      distanceM: distanceM ?? 0,
      noWalk,
      dataQuality: v.dataQuality,
      hours,
      openThisEvening: opensThisEvening,
      signals: {
        friends: a.friend,
        circlePeople: a.circle.size,
        circleWeighted,
        popularity: Math.log1p(popRaw) / Math.log1p(popMax),
        popularPeople: a.fans.size,
        similar,
        impressions7d: viewerState.saved || viewerState.planned || ratedThisWeek.has(v.id) ? 0 : input.seen?.get(v.id) ?? 0,
      },
      viewer: viewerState,
    });
    if (result.excluded && !input.venueIds) continue;
    if (input.vibe) result.score *= VIBE_FILTER.BASE + (1 - VIBE_FILTER.BASE) * Math.min(1, vibeEvidence);
    // On a chip list, say why a place with no such tag made it, when enough
    // people into that vibe say so: it's why the place is in this list.
    const crowdVouches = netPeople(a.vibeFans, a.vibeMehs) >= VIBE_FILTER.CROWD_REASON_MIN_PEOPLE;
    if (vibeFromCrowd && crowdVouches) {
      result.reasons.push(crowdReason(input.vibe!));
      result.reasons.sort((x, y) => y.strength - x.strength);
    }

    scored.push({
      venue: v,
      distanceM,
      walk: far?.walkMinutes ?? null,
      hours,
      score: result.score,
      reasons: result.reasons,
      agg: a,
      viewerState,
      category,
      neighborhood: v.neighborhood,
      lat: v.latitude,
      lng: v.longitude,
      onChip: !!input.vibe && !vibeFromCrowd,
    });
  }

  const ranked = input.venueIds ? scored : diversify(scored, limit);
  if (!input.venueIds) {
    pruneCommonReasons(ranked);
    // On a chip list the tag alone tells nothing the chip doesn't: a tagged
    // place left with nothing to say gets what people into that vibe think
    // of it, when enough of them do.
    if (input.vibe) {
      for (const r of ranked) {
        if (r.reasons.length === 0 && netPeople(r.agg.vibeFans, r.agg.vibeMehs) >= VIBE_FILTER.CROWD_REASON_MIN_PEOPLE) {
          r.reasons.push(crowdReason(input.vibe));
        }
      }
    }
    promoteTopReason(ranked);
  }

  const people = (signals: FriendSignal[], kind: FriendSignal['kind']): PersonRef[] => {
    const seen = new Set<string>();
    return signals
      .filter((s) => s.kind === kind && !seen.has(s.userId) && seen.add(s.userId))
      .sort((x, y) => y.affinity - x.affinity)
      .map((s) => ({ id: s.userId, firstName: s.firstName }));
  };

  const items: RecommendationItem[] = ranked.map((r) => ({
    venue: {
      id: r.venue.id,
      name: r.venue.name,
      category: r.category,
      categoryLabel: categoryLabel(r.category),
      neighborhood: r.venue.neighborhood,
      address: r.venue.address,
      latitude: r.venue.latitude,
      longitude: r.venue.longitude,
    },
    distanceMeters: r.distanceM === null ? null : Math.round(r.distanceM),
    walkMinutes: r.walk,
    hours: r.hours,
    reasons: r.reasons.map(({ kind, text, vibe }) => (vibe ? { kind, text, vibe } : { kind, text })),
    social: {
      going: people(r.agg.friend, 'going'),
      loved: people(r.agg.friend, 'loved'),
      liked: people(r.agg.friend, 'liked'),
      saved: people(r.agg.friend, 'saved'),
      circleCount: r.agg.circle.size >= SOCIAL.CIRCLE_MIN_PEOPLE ? r.agg.circle.size : null,
    },
    viewer: r.viewerState,
  }));

  const availableVibes = vibeCounts ? VIBE_KEYS.filter((k) => (vibeCounts.get(k) ?? 0) >= VIBE_FILTER.CHIP_MIN_PLACES) : null;
  return { requestId: randomUUID(), items, candidateCount: candidates.length, availableVibes, phase: night.phase };
}

export type { ViewerGraph };
