// How venues are shown: the summary used in every list, the weekly schedule,
// and the neighborhood list for browsing an area without location.

import prisma from '../utils/prisma.util';
import { categoryLabel } from '../constants/taste';
import { formatClock, isWeeklyHours } from '../utils/hours.util';
import { boundingBox, LatLng } from '../utils/geo.util';
import { boroughAt, SIDE_FALLBACK_M } from '../utils/water.util';

export const venueSummarySelect = {
  id: true,
  name: true,
  category: true,
  neighborhood: true,
  address: true,
  latitude: true,
  longitude: true,
  weeklyHours: true,
} as const;

export function venueSummary(v: {
  id: string;
  name: string;
  category: string;
  neighborhood: string | null;
  address: string | null;
  latitude: number;
  longitude: number;
}) {
  return {
    id: v.id,
    name: v.name,
    category: v.category,
    categoryLabel: categoryLabel(v.category),
    neighborhood: v.neighborhood,
    address: v.address,
    latitude: v.latitude,
    longitude: v.longitude,
  };
}

const DAY_NAMES = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

// [{ day: "Fri", text: "5pm–4am" }, ...] or null when hours are unknown.
export function weeklySchedule(hours: unknown): Array<{ day: string; text: string }> | null {
  if (!isWeeklyHours(hours)) return null;
  return hours.map((intervals, i) => ({
    day: DAY_NAMES[i],
    text: intervals.length
      ? intervals
          .map(([s, e]) => (s === 0 && e === 1440 ? 'Open 24 hours' : `${formatClock(s)}–${formatClock(e)}`))
          .join(', ')
      : 'Closed',
  }));
}

// ---------------------------------------------------------------------------
// Areas: neighborhoods with enough venues to browse, centered on their bars
// (not their geographic middle), cached because venues change rarely.
// ---------------------------------------------------------------------------

export interface Area {
  slug: string;
  name: string;
  borough: string;
  latitude: number;
  longitude: number;
  venueCount: number;
}

const MIN_VENUES_PER_AREA = 8;
let areaCache: { areas: Area[]; at: number } | null = null;
const AREA_TTL_MS = 60 * 60 * 1000;

export const slugify = (s: string) =>
  s
    .toLowerCase()
    .normalize('NFKD')
    .replace(/[^\w\s-]/g, '')
    .trim()
    .replace(/[\s_]+/g, '-');

// Venues per (neighborhood, borough), with the average position.
export interface NeighborhoodGroup {
  neighborhood: string;
  borough: string;
  venueCount: number;
  latitude: number;
  longitude: number;
}

// Areas are per borough: the same name can be two different places (Murray
// Hill and Koreatown exist in Manhattan and in Queens, 14 km apart), and
// merging them put Manhattan's Murray Hill 1.4 km east of its bars. The
// borough with the most venues keeps the plain name and slug, so slugs the
// app has saved stay valid; any other borough's gets the borough added
// ("Murray Hill, Queens", murray-hill-queens). A name split by a borough line
// (Ridgewood) becomes two areas the same way.
export function buildAreas(groups: NeighborhoodGroup[], minVenues = MIN_VENUES_PER_AREA): Area[] {
  const byName = new Map<string, NeighborhoodGroup[]>();
  for (const g of groups) byName.set(g.neighborhood, [...(byName.get(g.neighborhood) ?? []), g]);

  const candidates: Array<NeighborhoodGroup & { name: string; plain: boolean }> = [];
  for (const [name, list] of byName) {
    list.sort((a, b) => b.venueCount - a.venueCount || a.borough.localeCompare(b.borough));
    list.forEach((g, i) => {
      const plain = i === 0 || !g.borough;
      if (g.venueCount >= minVenues) candidates.push({ ...g, name: plain ? name : `${name}, ${g.borough}`, plain });
    });
  }
  // Plain names claim their slugs first; a later clash gets a numeric suffix.
  candidates.sort((a, b) => Number(b.plain) - Number(a.plain));
  const taken = new Set<string>();
  const areas: Area[] = candidates.map((c) => {
    let slug = slugify(c.name);
    for (let n = 2; taken.has(slug); n++) slug = `${slugify(c.name)}-${n}`;
    taken.add(slug);
    return {
      slug,
      name: c.name,
      borough: c.borough,
      latitude: Math.round(c.latitude * 1e5) / 1e5,
      longitude: Math.round(c.longitude * 1e5) / 1e5,
      venueCount: c.venueCount,
    };
  });
  return areas.sort((x, y) => x.borough.localeCompare(y.borough) || y.venueCount - x.venueCount);
}

export async function getAreas(): Promise<Area[]> {
  if (areaCache && Date.now() - areaCache.at < AREA_TTL_MS) return areaCache.areas;
  const rows = await prisma.venue.groupBy({
    by: ['neighborhood', 'borough'],
    where: { active: true, neighborhood: { not: null } },
    _avg: { latitude: true, longitude: true },
    _count: { _all: true },
  });
  const areas = buildAreas(
    rows.map((r) => ({
      neighborhood: r.neighborhood!,
      borough: r.borough ?? '',
      venueCount: r._count._all,
      latitude: r._avg.latitude ?? 0,
      longitude: r._avg.longitude ?? 0,
    }))
  );
  areaCache = { areas, at: Date.now() };
  return areas;
}

// The borough a point is in, from the venues around it: which side of the
// water a walk from there starts on (D-044). Null where no venue is near.
export async function boroughAround(point: LatLng): Promise<string | null> {
  const box = boundingBox(point, SIDE_FALLBACK_M);
  const venues = await prisma.venue.findMany({
    where: { active: true, latitude: { gte: box.minLat, lte: box.maxLat }, longitude: { gte: box.minLng, lte: box.maxLng } },
    select: { latitude: true, longitude: true, borough: true },
  });
  return boroughAt(point, venues);
}

// Every area slug from a request (recommendations ?area=, a group pick's
// area) resolves here, against the same list /meta returns.
export async function findArea(slug: string): Promise<Area | null> {
  return (await getAreas()).find((a) => a.slug === slug) ?? null;
}
