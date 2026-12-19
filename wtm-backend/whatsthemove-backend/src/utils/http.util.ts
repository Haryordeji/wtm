// Small helpers shared by every controller: the error envelope, a wrapper
// that turns thrown errors into logged 500s, and input parsing.

import { NextFunction, Request, Response } from 'express';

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

// Query parsing. Express gives strings (or arrays); be explicit about each.
export function queryString(req: Request, key: string): string | null {
  const v = req.query[key];
  return typeof v === 'string' && v.trim() !== '' ? v.trim() : null;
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
  const v = raw.trim();
  if (opts.min !== undefined && v.length < opts.min) return fail(400, 'INVALID_FIELD', `${key} is too short`);
  if (opts.max !== undefined && v.length > opts.max) return fail(400, 'INVALID_FIELD', `${key} is too long`);
  return v;
}

export const isUuid = (s: unknown): s is string =>
  typeof s === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s);

export const paramId = (req: Request, key = 'id'): string => {
  const v = req.params[key];
  return isUuid(v) ? v : fail(404, 'NOT_FOUND', 'Not found');
};
