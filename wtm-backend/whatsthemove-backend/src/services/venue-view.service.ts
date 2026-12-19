// How venues are shown: the summary used in every list, the weekly schedule,
// and the neighborhood list for browsing an area without location.

import prisma from '../utils/prisma.util';
import { categoryLabel } from '../constants/taste';
import { formatClock, isWeeklyHours } from '../utils/hours.util';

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

export async function getAreas(): Promise<Area[]> {
  if (areaCache && Date.now() - areaCache.at < AREA_TTL_MS) return areaCache.areas;
  const rows = await prisma.venue.groupBy({
    by: ['neighborhood', 'borough'],
    where: { active: true, neighborhood: { not: null } },
    _avg: { latitude: true, longitude: true },
    _count: { _all: true },
  });
  // A neighborhood can straddle a borough line (Ridgewood): merge, keep the
  // borough with the most venues.
  const merged = new Map<string, { borough: string; best: number; lat: number; lng: number; count: number }>();
  for (const r of rows) {
    const name = r.neighborhood!;
    const n = r._count._all;
    const prev = merged.get(name);
    const lat = r._avg.latitude ?? 0;
    const lng = r._avg.longitude ?? 0;
    if (!prev) {
      merged.set(name, { borough: r.borough ?? '', best: n, lat: lat * n, lng: lng * n, count: n });
    } else {
      prev.lat += lat * n;
      prev.lng += lng * n;
      prev.count += n;
      if (n > prev.best) {
        prev.best = n;
        prev.borough = r.borough ?? prev.borough;
      }
    }
  }
  const areas: Area[] = Array.from(merged.entries())
    .filter(([, a]) => a.count >= MIN_VENUES_PER_AREA)
    .map(([name, a]) => ({
      slug: slugify(name),
      name,
      borough: a.borough,
      latitude: Math.round((a.lat / a.count) * 1e5) / 1e5,
      longitude: Math.round((a.lng / a.count) * 1e5) / 1e5,
      venueCount: a.count,
    }))
    .sort((x, y) => x.borough.localeCompare(y.borough) || y.venueCount - x.venueCount);
  areaCache = { areas, at: Date.now() };
  return areas;
}

export async function findArea(slug: string): Promise<Area | null> {
  return (await getAreas()).find((a) => a.slug === slug) ?? null;
}
