// Sign-up and log-in. Phone + password for now; real phone verification
// needs an SMS provider (a founder decision, see BACKLOG).
//
// Nothing here logs request bodies: they hold passwords and phone numbers.

import { Request, Response } from 'express';
import prisma, { uniqueViolationTarget } from '../utils/prisma.util';
import { hashPassword, comparePassword, comparePasswordWithoutAccount } from '../utils/password.util';
import { generateToken } from '../utils/jwt.util';
import { bodyString, fail, handler, parseDateOnly } from '../utils/http.util';
import { RateLimiter } from '../utils/rate-limit.util';
import { serializeMe } from './user.controller';

export const MIN_AGE = 21;

// US numbers only for now: digits, optional +1. Stored as +1XXXXXXXXXX.
export function normalizePhone(raw: string): string | null {
  const digits = raw.replace(/[^\d]/g, '');
  if (digits.length === 10) return `+1${digits}`;
  if (digits.length === 11 && digits.startsWith('1')) return `+${digits}`;
  return null;
}

export function ageOn(birthDate: Date, on: Date): number {
  let age = on.getUTCFullYear() - birthDate.getUTCFullYear();
  const m = on.getUTCMonth() - birthDate.getUTCMonth();
  if (m < 0 || (m === 0 && on.getUTCDate() < birthDate.getUTCDate())) age--;
  return age;
}

// Throttles, in memory (single server, D-002): per phone number and IP, so
// one account can't be guessed at from one place (keyed by both so that a
// stranger guessing your number can't lock you out of your own connection);
// per phone number from anywhere, a looser cap, so guessing from many
// addresses is bounded too (locking an owner out then takes 10 addresses);
// and per IP, so many numbers can't be tried or signed up from one place.
// Phone keys are always the normalized +1 form, so they're short and
// "(212) 555-0100" and "2125550100" share one count. The real fix for both
// guessing and lockouts is verification and reset (BACKLOG B-24).
const loginPerPhone = new RateLimiter(10, 15 * 60 * 1000);
const loginPerNumber = new RateLimiter(100, 60 * 60 * 1000);
const loginPerIp = new RateLimiter(50, 15 * 60 * 1000);
const registerPerIp = new RateLimiter(20, 60 * 60 * 1000);

const tooManyAttempts = (): never => fail(429, 'TOO_MANY_ATTEMPTS', 'Too many attempts. Try again in a few minutes.');

export const register = handler('Register', async (req: Request, res: Response) => {
  if (!registerPerIp.take(req.ip ?? 'unknown')) tooManyAttempts();
  const phoneRaw = bodyString(req.body, 'phoneNumber', { max: 32 })!;
  const password = bodyString(req.body, 'password', { min: 8, max: 128 })!;
  // Usernames are case-insensitive: stored lowercase, so "Maya_1" and
  // "maya_1" are the same name (and a unique index on lower(handle) agrees).
  const handle = bodyString(req.body, 'handle', { min: 3, max: 30 })!.toLowerCase();
  const firstName = bodyString(req.body, 'firstName', { min: 1, max: 40 })!;
  const lastName = bodyString(req.body, 'lastName', { min: 1, max: 40 })!;
  const birthRaw = bodyString(req.body, 'birthDate')!;

  const phoneNumber = normalizePhone(phoneRaw) ?? fail(400, 'INVALID_PHONE', 'Enter a 10-digit US phone number');
  if (!/^[a-z0-9_]{3,30}$/.test(handle)) {
    fail(400, 'INVALID_HANDLE', 'Usernames use letters, numbers and underscores (3-30)');
  }
  if (handle.startsWith('demo_') && process.env.NODE_ENV === 'production') {
    fail(400, 'INVALID_HANDLE', 'That username is reserved');
  }
  const birthDate = parseDateOnly(birthRaw) ?? fail(400, 'INVALID_BIRTH_DATE', 'Birth date must be a real date, YYYY-MM-DD');
  const now = new Date();
  // A date that hasn't happened is a typo, not someone too young.
  if (birthDate > now) fail(400, 'INVALID_BIRTH_DATE', 'Check your birth date');
  const age = ageOn(birthDate, now);
  if (age < MIN_AGE) fail(403, 'UNDERAGE', `WTM is for people ${MIN_AGE} and over`);
  if (age > 120) fail(400, 'INVALID_BIRTH_DATE', 'Check your birth date');

  const [phoneTaken, handleTaken] = await Promise.all([
    prisma.user.findUnique({ where: { phoneNumber }, select: { id: true } }),
    // Exact match: handles are stored lowercase, and the lower(handle) index
    // catches anything older. (An insensitive match is an ILIKE, where "_"
    // is a wildcard, so "ma__a" would collide with "maya_a".)
    prisma.user.findUnique({ where: { handle }, select: { id: true } }),
  ]);
  if (phoneTaken) fail(409, 'PHONE_EXISTS', 'That phone number already has an account');
  if (handleTaken) fail(409, 'HANDLE_EXISTS', 'That username is taken');

  let userId: string;
  try {
    const user = await prisma.user.create({
      data: { phoneNumber, passwordHash: await hashPassword(password), handle, firstName, lastName, birthDate },
      select: { id: true },
    });
    userId = user.id;
  } catch (error) {
    // Two sign-ups raced past the checks above: the unique indexes decided.
    const target = uniqueViolationTarget(error);
    if (target === null) throw error;
    return target.includes('phone')
      ? fail(409, 'PHONE_EXISTS', 'That phone number already has an account')
      : fail(409, 'HANDLE_EXISTS', 'That username is taken');
  }
  res.status(201).json({ token: generateToken(userId), user: await serializeMe(userId) });
});

export const login = handler('Login', async (req: Request, res: Response) => {
  if (!loginPerIp.take(req.ip ?? 'unknown')) tooManyAttempts();
  const phoneRaw = bodyString(req.body, 'phoneNumber', { max: 32 })!;
  const password = bodyString(req.body, 'password', { max: 128 })!;
  const phoneNumber = normalizePhone(phoneRaw);
  const phoneKey = phoneNumber ? `${phoneNumber}|${req.ip ?? 'unknown'}` : null;
  if (phoneKey && (!loginPerPhone.take(phoneKey) || !loginPerNumber.take(phoneNumber!))) tooManyAttempts();
  const user = phoneNumber
    ? await prisma.user.findUnique({ where: { phoneNumber }, select: { id: true, passwordHash: true } })
    : null;
  // Same answer, in about the same time, for an unknown number and a wrong password.
  const ok = user ? await comparePassword(password, user.passwordHash) : await comparePasswordWithoutAccount(password);
  if (!user || !ok) fail(401, 'INVALID_CREDENTIALS', 'Wrong phone number or password');
  loginPerPhone.reset(phoneKey!);
  res.json({ token: generateToken(user!.id), user: await serializeMe(user!.id) });
});
