// The next-day "How was it?" (GET /check-ins), counted for the quality report:
// of the people whose plan's night ended, owners and those who joined, how
// many rated the place within 36 hours, and from where (B-51). It judges
// D-042's order, which in the evening puts tonight's plan before last night's
// check-in over the map, on real use. Pure, so it can be tested.

export const ANSWER_MS = 36 * 3600_000;
// A rating and its event are written by one request.
const EVENT_SLACK_MS = 60_000;

export type Night = { userId: string; venueId: string; plannedAt: Date; endedAt: Date };
export type RatingRow = { userId: string; venueId: string; createdAt: Date; updatedAt: Date };
export type RateEvent = { userId: string; surface: string | null; createdAt: Date };

// Where a check-in's rating came from, in the report's words. "other" is the
// You tab, onboarding, an older build that sent no surface, or no event found.
export const WHERE = ['map sheet', 'list card', 'reminder', 'place page', 'other'] as const;
export type Where = (typeof WHERE)[number];
const NAMES: Record<string, Where> = { map: 'map sheet', tonight: 'list card', reminder: 'reminder', venue: 'place page' };

export type Week = { week: string; ended: number; rated: number; where: Record<Where, number> };

const nyDay = new Intl.DateTimeFormat('en-CA', { timeZone: 'America/New_York', year: 'numeric', month: '2-digit', day: '2-digit' });

// The Monday, in New York's days, of the evening a night belongs to. Nights
// end at 5am (`endOfNight`), so 12 hours earlier is that evening.
export function weekOf(endedAt: Date): string {
  const evening = new Date(`${nyDay.format(new Date(endedAt.getTime() - 12 * 3600_000))}T12:00:00Z`);
  const sinceMonday = (evening.getUTCDay() + 6) % 7;
  return new Date(evening.getTime() - sinceMonday * 86_400_000).toISOString().slice(0, 10);
}

// Nights whose 36 hours are still running are counted apart, as `open`. A
// rating answers a night when it was made after the plan and within 36 hours
// of the night's end, which is also when GET /check-ins stops asking.
// Ratings keep only their first and latest times, so one changed again after
// that, having been made before the plan, is missed.
export function tallyCheckIns(nights: Night[], ratings: RatingRow[], events: RateEvent[], now: Date): { weeks: Week[]; open: number } {
  const rated = new Map(ratings.map((r) => [`${r.userId} ${r.venueId}`, r]));
  const weeks = new Map<string, Week>();
  let open = 0;
  for (const night of nights) {
    const closes = night.endedAt.getTime() + ANSWER_MS;
    if (closes > now.getTime()) {
      open++;
      continue;
    }
    const key = weekOf(night.endedAt);
    const week = weeks.get(key) ?? { week: key, ended: 0, rated: 0, where: Object.fromEntries(WHERE.map((w) => [w, 0])) as Record<Where, number> };
    weeks.set(key, week);
    week.ended++;
    const rating = rated.get(`${night.userId} ${night.venueId}`);
    const within = (t: Date) => t.getTime() > night.plannedAt.getTime() && t.getTime() <= closes;
    const at = rating && [rating.updatedAt, rating.createdAt].find(within);
    if (!at) continue;
    week.rated++;
    let nearest: RateEvent | undefined;
    for (const e of events) {
      const gap = Math.abs(e.createdAt.getTime() - at.getTime());
      if (e.userId === night.userId && gap <= EVENT_SLACK_MS && (!nearest || gap < Math.abs(nearest.createdAt.getTime() - at.getTime()))) nearest = e;
    }
    week.where[(nearest?.surface && NAMES[nearest.surface]) || 'other']++;
  }
  return { weeks: [...weeks.values()].sort((a, b) => a.week.localeCompare(b.week)), open };
}
