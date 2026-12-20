// Group picks: three options for a group, fair to everyone's taste.
//
// Fairness uses a "least misery" blend: half the average fit across the
// group, half the worst individual fit, so one person's favorite can't win
// if someone else would hate it. Options are re-ranked hard for variety, so
// the vote is between three different kinds of night, not three near-twins.
//
// Reasons here are public-safe: the vote page is open to anyone with the
// link, so they describe the place and the group, never a person's activity.

import prisma from '../../utils/prisma.util';
import { distanceMeters, LatLng, walkMinutes } from '../../utils/geo.util';
import { hoursStatus } from '../../utils/hours.util';
import { isValidCategory, TAG_MIN_PEOPLE, VenueCategory, VIBE_PHRASES, Vibe } from '../../constants/taste';
import { TASTE } from '../../constants/recommendation';
import { cityPopularityMax } from './engine';
import { contextComponent, hoursFit, nightContext, openThisEvening, tasteSaid } from './scoring';
import { cosine, TasteVector, userTasteVector, venueTasteVector, WeightedVenue } from './taste';
import { diversify } from './diversify';

export const GROUP = {
  // A short walk from the meeting point first: 1 km is about 16 minutes on
  // foot, counting detours. Wider only when fewer than MIN_OPEN places there
  // can take the group tonight (D-036: at 1.8 km, the farthest of the three
  // options was a median 25 minutes' walk across the 59 areas, up to 56).
  // Eight is enough to offer three good ones of different kinds: needing
  // twelve sent sparse areas out to 28 to 45 minutes for 1 to 3 points of fit.
  RADII_M: [1000, 1800, 3500],
  MIN_OPEN: 8,
  NEAR_SCALE_M: 1200,
  OPTIONS: 3,
  // As in the main list: options still differ in kind (2.7 kinds a vote, never
  // three of one), but fit counts for more in the smaller pool a short walk
  // allows. At 0.6, "Fits everyone" fell from 59% of options to 41% (D-036).
  DIVERSITY_LAMBDA: 0.85,
  WEIGHTS: { taste: 0.42, near: 0.2, members: 0.12, popular: 0.1, context: 0.1, quality: 0.06 },
};

export interface GroupOptionResult {
  venueId: string;
  score: number;
  reasons: Array<{ kind: string; text: string; vibe?: string }>;
}

// Same history weights as the main engine (TASTE.INTERACTION_WEIGHTS).
async function memberTastes(userIds: string[]): Promise<TasteVector[]> {
  const W = TASTE.INTERACTION_WEIGHTS;
  const venue = { select: { category: true, features: true } } as const;
  const [users, ratings, saves, dismissals] = await Promise.all([
    prisma.user.findMany({ where: { id: { in: userIds } }, select: { id: true, vibes: true } }),
    prisma.rating.findMany({ where: { userId: { in: userIds } }, select: { userId: true, value: true, venue } }),
    prisma.save.findMany({ where: { userId: { in: userIds } }, select: { userId: true, venue } }),
    prisma.dismissal.findMany({ where: { userId: { in: userIds } }, select: { userId: true, venue } }),
  ]);
  return users.map((u) => {
    const history: WeightedVenue[] = [
      ...ratings.filter((r) => r.userId === u.id).map((r) => ({ ...r.venue, weight: W[r.value] })),
      ...saves.filter((s) => s.userId === u.id).map((s) => ({ ...s.venue, weight: W.saved })),
      ...dismissals.filter((d) => d.userId === u.id).map((d) => ({ ...d.venue, weight: W.dismissed })),
    ];
    return userTasteVector(u.vibes, history);
  });
}

// Vibes most of the group shares, for "Good for cocktails and dancing".
function sharedGroupKeys(tastes: TasteVector[], venue: TasteVector): string[] {
  const keys = new Set(tastes.flatMap((t) => Object.keys(t)));
  return Array.from(keys)
    .filter((k) => (venue[k] ?? 0) >= 0.5 && tastes.filter((t) => (t[k] ?? 0) >= 0.4).length * 2 >= tastes.length)
    .sort((a, b) => tastes.reduce((s, t) => s + (t[b] ?? 0), 0) - tastes.reduce((s, t) => s + (t[a] ?? 0), 0))
    .slice(0, 3);
}

export async function groupOptions(input: {
  memberIds: string[]; // WTM members, creator included
  anchor: LatLng;
  anchorLabel: string;
  // The borough of the area the pick is named for: "near Dumbo" never offers
  // Manhattan across the river. Null when anchored on "you".
  borough?: string | null;
  at: Date;
  exclude?: string[]; // venue ids already shown (re-roll)
  count?: number;
}): Promise<GroupOptionResult[]> {
  const count = input.count ?? GROUP.OPTIONS;
  const near = async (radius: number) => {
    const dLat = radius / 111_000;
    const dLng = dLat / Math.cos((input.anchor.lat * Math.PI) / 180);
    const rows = await prisma.venue.findMany({
      where: {
        active: true,
        ...(input.borough ? { borough: input.borough } : {}),
        latitude: { gte: input.anchor.lat - dLat, lte: input.anchor.lat + dLat },
        longitude: { gte: input.anchor.lng - dLng, lte: input.anchor.lng + dLng },
      },
      select: { id: true, category: true, features: true, neighborhood: true, latitude: true, longitude: true, weeklyHours: true, dataQuality: true },
    });
    return rows.filter((v) => distanceMeters(input.anchor, { lat: v.latitude, lng: v.longitude }) <= radius);
  };
  // A group vote is always for tonight: the night under way, or before it
  // starts, the evening ahead (NIGHT).
  const night = nightContext(input.at, 'tonight');
  const hoursCtx = { mode: 'tonight' as const, phase: night.phase, timeBucket: night.timeBucket };
  const fitTonight = (weeklyHours: unknown) =>
    hoursFit(hoursCtx, hoursStatus(weeklyHours, input.at), night.phase === 'ahead' ? openThisEvening(weeklyHours, input.at) : null);

  // Anyone blocked by or blocking a member doesn't shape the options, the
  // same rule as the main engine (D-015).
  const memberSet = new Set(input.memberIds);
  const blockRows = await prisma.block.findMany({
    where: { OR: [{ blockerId: { in: input.memberIds } }, { blockedId: { in: input.memberIds } }] },
    select: { blockerId: true, blockedId: true },
  });
  const blocked = Array.from(new Set(blockRows.map((b) => (memberSet.has(b.blockerId) ? b.blockedId : b.blockerId))));

  const [tastes, popMax] = await Promise.all([memberTastes(input.memberIds), cityPopularityMax()]);
  const exclude = new Set(input.exclude ?? []);
  const W = GROUP.WEIGHTS;

  // The best `count` options among these places, or fewer if they run out.
  const rank = async (candidates: Awaited<ReturnType<typeof near>>) => {
    const ids = candidates.map((c) => c.id);
    const [memberRatings, memberDismissals, fanRatings, fanSaves, tagRows] = await Promise.all([
      prisma.rating.findMany({ where: { userId: { in: input.memberIds }, venueId: { in: ids } }, select: { venueId: true, value: true } }),
      prisma.dismissal.findMany({ where: { userId: { in: input.memberIds }, venueId: { in: ids } }, select: { venueId: true } }),
      prisma.rating.findMany({
        where: { venueId: { in: ids }, userId: { notIn: blocked }, user: { activityVisibility: 'friends' } },
        select: { venueId: true, userId: true, value: true, user: { select: { vibes: true } } },
      }),
      prisma.save.findMany({
        where: { venueId: { in: ids }, userId: { notIn: blocked }, user: { activityVisibility: 'friends' } },
        select: { venueId: true, userId: true, user: { select: { vibes: true } } },
      }),
      prisma.venueTag.groupBy({
        by: ['venueId'],
        where: { venueId: { in: ids }, tag: 'good_for_groups', userId: { notIn: blocked } },
        _count: { _all: true },
      }),
    ]);

    // Anyone in the group who shrugged at or dismissed a place vetoes it.
    const vetoed = new Set([...memberDismissals.map((d) => d.venueId), ...memberRatings.filter((r) => r.value === 'meh').map((r) => r.venueId)]);
    const memberLove = new Map<string, number>();
    for (const r of memberRatings) if (r.value !== 'meh') memberLove.set(r.venueId, (memberLove.get(r.venueId) ?? 0) + (r.value === 'loved' ? 1 : 0.5));

    const fans = new Map<string, Map<string, { w: number; vibes: string[] }>>();
    // A save next to a meh isn't a fan's (netPeople in scoring.ts).
    const fanMehs = new Set(fanRatings.filter((r) => r.value === 'meh').map((r) => `${r.venueId}:${r.userId}`));
    for (const r of fanRatings) {
      if (r.value === 'meh') continue;
      const m = fans.get(r.venueId) ?? new Map();
      m.set(r.userId, { w: Math.max(m.get(r.userId)?.w ?? 0, r.value === 'loved' ? 1 : 0.5), vibes: r.user.vibes });
      fans.set(r.venueId, m);
    }
    for (const s of fanSaves) {
      if (fanMehs.has(`${s.venueId}:${s.userId}`)) continue;
      const m = fans.get(s.venueId) ?? new Map();
      m.set(s.userId, { w: Math.max(m.get(s.userId)?.w ?? 0, 0.4), vibes: s.user.vibes });
      fans.set(s.venueId, m);
    }
    const saysGroups = new Set(tagRows.filter((t) => t._count._all >= TAG_MIN_PEOPLE).map((t) => t.venueId));

    const scored = [];
    for (const v of candidates) {
      if (vetoed.has(v.id) || exclude.has(v.id)) continue;
      const fit = fitTonight(v.weeklyHours);
      if (fit.excluded) continue;

      const category: VenueCategory = isValidCategory(v.category) ? v.category : 'bar';
      const venueFans = fans.get(v.id) ?? new Map();
      const fanVibes: TasteVector = {};
      let popRaw = 0;
      for (const f of venueFans.values()) {
        popRaw += f.w;
        for (const k of f.vibes) fanVibes[k] = (fanVibes[k] ?? 0) + f.w;
      }
      const venueTaste = venueTasteVector(category, v.features, fanVibes, venueFans.size);
      const fits = tastes.map((t) => (Object.keys(t).length ? Math.max(0, cosine(t, venueTaste)) : 0.5));
      const mean = fits.reduce((s, f) => s + f, 0) / Math.max(1, fits.length);
      const min = fits.length ? Math.min(...fits) : 0.5;
      const tasteScore = 0.5 * mean + 0.5 * min;
      const distance = distanceMeters(input.anchor, { lat: v.latitude, lng: v.longitude });

      let score =
        W.taste * tasteScore +
        W.near * Math.exp(-distance / GROUP.NEAR_SCALE_M) +
        W.members * (1 - Math.exp(-(memberLove.get(v.id) ?? 0))) +
        W.popular * (Math.log1p(popRaw) / Math.log1p(popMax)) +
        W.context * contextComponent(category, night.timeBucket, night.nightOfWeek) +
        W.quality * v.dataQuality;
      score *= fit.factor;
      if (saysGroups.has(v.id)) score += 0.03;

      // Reasons, best first, all about the place and the group.
      const reasons: Array<{ kind: string; text: string; vibe?: string }> = [];
      // "late nights" only when nothing else is shared, as for one person.
      const shared = tasteSaid(sharedGroupKeys(tastes, venueTaste));
      // Only claim it fits everyone when everyone's taste is known.
      const allKnown = tastes.every((t) => Object.keys(t).length > 0);
      if (tastes.length > 1 && allKnown && min >= 0.45) reasons.push({ kind: 'fits_everyone', text: 'Fits everyone’s taste' });
      if (shared.length) reasons.push({ kind: 'taste', text: `Good for ${shared.map((k) => VIBE_PHRASES[k as Vibe] ?? k).join(' and ')}`, vibe: shared[0] });
      // No hours reason: reasons are stored with the pick, and hours change by
      // the minute. The app shows live hours on each option instead.
      // What people say beats the walk when only three reasons fit.
      if (saysGroups.has(v.id)) reasons.push({ kind: 'groups', text: 'People say it’s good for groups' });
      reasons.push({ kind: 'distance', text: `${walkMinutes(distance)} min walk from ${input.anchorLabel}` });

      // No neighborhood: the options are meant to share one, so only their kind
      // and being on the same corner count against each other.
      scored.push({ id: v.id, score, reasons, category, neighborhood: null, lat: v.latitude, lng: v.longitude });
    }

    return diversify(scored, count, GROUP.DIVERSITY_LAMBDA).map((s) => ({
      venueId: s.id,
      score: Math.round(s.score * 1000) / 1000,
      reasons: s.reasons.slice(0, 3),
    }));
  };

  // The ring the vote was made in first, wider only when it can't fill the
  // request: too few places open there, or for a swap, none left that nobody
  // has seen or vetoed.
  for (const [i, radius] of GROUP.RADII_M.entries()) {
    const candidates = await near(radius);
    const last = i === GROUP.RADII_M.length - 1;
    if (!last && candidates.filter((v) => !fitTonight(v.weeklyHours).excluded).length < GROUP.MIN_OPEN) continue;
    const options = await rank(candidates);
    if (options.length >= count || last) return options;
  }
  return [];
}
