// Small helpers shared by every controller: the error envelope, a wrapper
// that turns thrown errors into logged 500s, and input parsing.

import { NextFunction, Request, Response } from 'express';
import { isValidLatLng, LatLng } from './geo.util';
import { SEEN } from '../constants/recommendation';

export class ApiError extends Error {
  constructor(
    public status: number,
    public code: string,
    message: string
  ) {
    super(message);
  }
}

export const fail = (status: number, code: string, message: string): never => {
  throw new ApiError(status, code, message);
};

export function sendError(res: Response, status: number, code: string, message: string) {
  return res.status(status).json({ error: { message, code } });
}

// Wraps an async handler: ApiError becomes its status and code, anything else
// is logged (without the request body) and returned as a generic 500.
export const handler =
  (action: string, fn: (req: Request, res: Response) => Promise<unknown>) =>
  async (req: Request, res: Response, _next: NextFunction) => {
    try {
      await fn(req, res);
    } catch (error) {
      if (error instanceof ApiError) return sendError(res, error.status, error.code, error.message);
      console.error(`${action} error:`, error);
      return sendError(res, 500, 'INTERNAL_ERROR', 'Something went wrong');
    }
  };

export const requireUserId = (req: Request): string => req.userId ?? fail(401, 'UNAUTHORIZED', 'Authentication required');

// Text Postgres can't store: a NUL character, or half of a UTF-16 surrogate
// pair (not valid UTF-8). Either would fail in the database (22021) as a 500,
// so every string from a request goes through this before it can get there.
const UNSTORABLE = /\u0000|[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]/;
export const isStorableText = (s: string): boolean => !UNSTORABLE.test(s);

const requireStorable = (key: string, v: string): string =>
  isStorableText(v) ? v : fail(400, 'INVALID_INPUT', `${key} contains characters that aren't allowed`);

// Query parsing. Express gives strings (or arrays); be explicit about each.
export function queryString(req: Request, key: string, opts: { max?: number } = {}): string | null {
  const v = req.query[key];
  if (typeof v !== 'string' || v.trim() === '') return null;
  const s = requireStorable(key, v.trim());
  return opts.max !== undefined && s.length > opts.max ? fail(400, 'INVALID_QUERY', `${key} is too long`) : s;
}

export function queryNumber(req: Request, key: string): number | null {
  const s = queryString(req, key);
  if (s === null) return null;
  const n = Number(s);
  return Number.isFinite(n) ? n : fail(400, 'INVALID_QUERY', `${key} must be a number`);
}

export function bodyString(body: unknown, key: string, opts: { min?: number; max?: number; optional?: boolean } = {}): string | null {
  const raw = (body as Record<string, unknown> | undefined)?.[key];
  if (raw === undefined || raw === null || raw === '') {
    return opts.optional ? null : fail(400, 'MISSING_FIELD', `${key} is required`);
  }
  if (typeof raw !== 'string') return fail(400, 'INVALID_FIELD', `${key} must be a string`);
  const v = requireStorable(key, raw.trim());
  if (opts.min !== undefined && v.length < opts.min) return fail(400, 'INVALID_FIELD', `${key} is too short`);
  if (opts.max !== undefined && v.length > opts.max) return fail(400, 'INVALID_FIELD', `${key} is too long`);
  return v;
}

// A calendar date in strict YYYY-MM-DD, as UTC midnight. Null for dates that
// don't exist: `new Date('2001-02-30')` would quietly roll over to March 2.
export function parseDateOnly(s: string): Date | null {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(s);
  if (!m) return null;
  const [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
  const date = new Date(Date.UTC(y, mo - 1, d));
  return date.getUTCFullYear() === y && date.getUTCMonth() === mo - 1 && date.getUTCDate() === d ? date : null;
}

// Request paths for the log. A vote link's token is the only key to that
// vote, so it never reaches a log line: /p/<token> and
// /api/v1/public/picks/<token>/... are logged with ":token" instead.
// Request logs keep the route, not who or what: vote link tokens and ids
// (places, people, plans, votes) are replaced. At low traffic a place's id
// and a timestamp say which place someone opened (QA, fifth pass; D-035).
export const redactPath = (path: string): string =>
  path
    .replace(/(\/(?:p|public\/picks)\/+)[^/]+/gi, '$1:token')
    .replace(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/gi, ':id');

export const isUuid = (s: unknown): s is string =>
  typeof s === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s);

export const paramId = (req: Request, key = 'id'): string => {
  const v = req.params[key];
  return isUuid(v) ? v : fail(404, 'NOT_FOUND', 'Not found');
};

/**
 * The viewer's location for this request, from the X-WTM-Location header
 * ("lat,lng"). Never from the URL: proxies and load balancers log URLs, and
 * location must not be stored anywhere (D-012).
 */
export function requestLocation(req: Request): LatLng | null {
  const raw = req.get('x-wtm-location');
  if (!raw) return null;
  const text = raw.split(',').map((p) => p.trim());
  const parts = text.map(Number);
  // Number('') is 0, so an empty half would read as the equator.
  if (parts.length !== 2 || text.includes('') || !parts.every(Number.isFinite) || !isValidLatLng(parts[0], parts[1])) {
    fail(400, 'INVALID_LOCATION', 'X-WTM-Location must be "lat,lng"');
  }
  return { lat: parts[0], lng: parts[1] };
}

/**
 * How often the app showed each place lately with nothing done about it, from
 * the X-WTM-Seen header ("venueId:count,..."), so skipped picks rotate out
 * (D-035). The phone keeps this memory: places shown near someone say where
 * they were, so it's used for this request only, never stored or logged.
 * Best effort: anything malformed is ignored rather than failing the list.
 */
export function requestSeen(req: Request): Map<string, number> {
  const seen = new Map<string, number>();
  const raw = req.get('x-wtm-seen');
  if (!raw) return seen;
  for (const part of raw.split(',').slice(0, SEEN.MAX_PLACES)) {
    const [id, n] = part.trim().split(':');
    const count = Number(n);
    if (isUuid(id) && Number.isInteger(count) && count > 0) seen.set(id, Math.min(count, SEEN.MAX_COUNT));
  }
  return seen;
}
