// Opening hours in New York local time.
//
// Venue.weeklyHours holds 7 lists (Mon..Sun) of [openMinute, closeMinute],
// where minutes count from that day's midnight and close can exceed 1440 for
// places that run past midnight (Fri 17:00-02:00 is [1020, 1560]). The import
// script (prisma/import-osm.ts) produces this from OpenStreetMap's
// opening_hours syntax. Null hours mean "unknown": never claim open or closed.

import { NIGHT } from '../constants/recommendation';

export type WeeklyHours = Array<Array<[number, number]>>;

export type HoursState = 'open' | 'closing_soon' | 'opens_later' | 'closed' | 'unknown';

export interface HoursStatus {
  state: HoursState;
  // Short, display-ready: "Open till 2am", "Closes in 25 min", "Opens at 6pm".
  label: string | null;
  // Minutes until the next open/close change, when known.
  minutesUntilChange: number | null;
}

export const NY_TIME_ZONE = 'America/New_York';
const CLOSING_SOON_MIN = 60;
const OPENS_LATER_WINDOW_MIN = 18 * 60;
const WEEKDAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

const nyFormatter = new Intl.DateTimeFormat('en-US', {
  timeZone: NY_TIME_ZONE,
  weekday: 'short',
  hour: 'numeric',
  minute: 'numeric',
  hourCycle: 'h23',
});

// Weekday (Mon = 0) and minute of day for an instant, in New York time.
export function nyClock(at: Date): { weekday: number; minute: number; hour: number } {
  const parts = nyFormatter.formatToParts(at);
  const get = (type: string) => parts.find((p) => p.type === type)?.value ?? '';
  const weekday = WEEKDAYS.indexOf(get('weekday'));
  const hour = Number(get('hour')) % 24;
  const minute = hour * 60 + Number(get('minute'));
  return { weekday, minute, hour };
}

export function isWeeklyHours(value: unknown): value is WeeklyHours {
  return (
    Array.isArray(value) &&
    value.length === 7 &&
    value.every(
      (day) =>
        Array.isArray(day) &&
        day.every(
          (iv) =>
            Array.isArray(iv) &&
            iv.length === 2 &&
            typeof iv[0] === 'number' &&
            typeof iv[1] === 'number' &&
            iv[0] >= 0 &&
            iv[1] > iv[0] &&
            iv[1] <= 2880
        )
    )
  );
}

// "2am", "1:30am", "noon", "midnight". Accepts minutes past 1440.
export function formatClock(minuteOfDay: number): string {
  const m = ((minuteOfDay % 1440) + 1440) % 1440;
  if (m === 0) return 'midnight';
  if (m === 720) return 'noon';
  const h24 = Math.floor(m / 60);
  const mm = m % 60;
  const suffix = h24 < 12 ? 'am' : 'pm';
  const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
  return mm === 0 ? `${h12}${suffix}` : `${h12}:${String(mm).padStart(2, '0')}${suffix}`;
}

// Intervals from yesterday, today and tomorrow on one timeline where 0 is
// today's midnight, merged so back-to-back rules read as one stretch.
function timeline(hours: WeeklyHours, weekday: number): Array<[number, number]> {
  const out: Array<[number, number]> = [];
  for (const offset of [-1, 0, 1, 2]) {
    const day = hours[(((weekday + offset) % 7) + 7) % 7];
    for (const [s, e] of day) out.push([s + offset * 1440, e + offset * 1440]);
  }
  out.sort((a, b) => a[0] - b[0]);
  const merged: Array<[number, number]> = [];
  for (const iv of out) {
    const last = merged[merged.length - 1];
    if (last && iv[0] <= last[1]) last[1] = Math.max(last[1], iv[1]);
    else merged.push([iv[0], iv[1]]);
  }
  return merged;
}

export function hoursStatus(hours: unknown, at: Date): HoursStatus {
  if (!isWeeklyHours(hours)) return { state: 'unknown', label: null, minutesUntilChange: null };
  if (hours.every((day) => day.length === 0)) {
    return { state: 'closed', label: 'Closed', minutesUntilChange: null };
  }

  const { weekday, minute } = nyClock(at);
  const line = timeline(hours, weekday);

  const current = line.find(([s, e]) => s <= minute && minute < e);
  if (current) {
    const left = current[1] - minute;
    // Open across the whole 3-day window we built: effectively always open.
    if (current[1] - current[0] >= 2 * 1440) {
      return { state: 'open', label: 'Open 24 hours', minutesUntilChange: null };
    }
    if (left <= CLOSING_SOON_MIN) {
      return { state: 'closing_soon', label: `Closes in ${left} min`, minutesUntilChange: left };
    }
    return { state: 'open', label: `Open till ${formatClock(current[1])}`, minutesUntilChange: left };
  }

  const next = line.find(([s]) => s > minute);
  // Within 18 hours, or before the night ahead ends: at 5:50am a place that
  // opens at midnight opens tonight, not "Closed today".
  const nightEnds = minute < NIGHT.LAST_CALL_HOUR * 60 ? 5 * 60 : 1440 + 5 * 60;
  if (next && (next[0] - minute <= OPENS_LATER_WINDOW_MIN || next[0] < nightEnds)) {
    const wait = next[0] - minute;
    // After the night ahead ends reads as "tomorrow": at 1am a café opening
    // at 11am opens tomorrow to someone still out, which is how the venue page
    // can say "Closed tonight" beside it without contradicting itself.
    const tomorrow = next[0] >= nightEnds;
    return {
      state: 'opens_later',
      label: tomorrow ? `Opens tomorrow ${formatClock(next[0])}` : `Opens at ${formatClock(next[0])}`,
      minutesUntilChange: wait,
    };
  }
  return { state: 'closed', label: 'Closed today', minutesUntilChange: null };
}

// Whether the place is open at any moment between two times of the New York
// day `at` falls on, in minutes from that day's midnight (past 1440 runs into
// the next morning). Null when hours are unknown.
export function openBetween(hours: unknown, at: Date, fromMinute: number, toMinute: number): boolean | null {
  if (!isWeeklyHours(hours)) return null;
  return timeline(hours, nyClock(at).weekday).some(([s, e]) => s < toMinute && e > fromMinute);
}

// When the night `at` belongs to ends, and its plans and votes expire: the
// next 5am in New York. From last call (4am) on, the night that counts is the
// one ahead (NIGHT), so a plan made at 4:30am lasts until the following 5am.
export function endOfNight(at: Date): Date {
  const { minute } = nyClock(at);
  const fiveAm = 5 * 60;
  const minutesAhead = minute < NIGHT.LAST_CALL_HOUR * 60 ? fiveAm - minute : 1440 - minute + fiveAm;
  const end = new Date(at.getTime() + minutesAhead * 60_000);
  end.setUTCSeconds(0, 0);
  return end;
}
