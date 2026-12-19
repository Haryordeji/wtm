// Sign-up and log-in. Phone + password for now; real phone verification
// needs an SMS provider (a founder decision, see BACKLOG).
//
// Nothing here logs request bodies: they hold passwords and phone numbers.

import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';
import { hashPassword, comparePassword } from '../utils/password.util';
import { generateToken } from '../utils/jwt.util';
import { bodyString, fail, handler } from '../utils/http.util';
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

// Login attempts per phone number, in memory (single server, D-002).
const attempts = new Map<string, { count: number; first: number }>();
const WINDOW_MS = 15 * 60 * 1000;
const MAX_ATTEMPTS = 10;

function checkRateLimit(key: string) {
  const now = Date.now();
  const entry = attempts.get(key);
  if (!entry || now - entry.first > WINDOW_MS) {
    attempts.set(key, { count: 1, first: now });
    return;
  }
  entry.count++;
  if (entry.count > MAX_ATTEMPTS) fail(429, 'TOO_MANY_ATTEMPTS', 'Too many attempts. Try again in a few minutes.');
}

export const register = handler('Register', async (req: Request, res: Response) => {
  const phoneRaw = bodyString(req.body, 'phoneNumber')!;
  const password = bodyString(req.body, 'password', { min: 8, max: 128 })!;
  const handle = bodyString(req.body, 'handle', { min: 3, max: 30 })!;
  const firstName = bodyString(req.body, 'firstName', { min: 1, max: 40 })!;
  const lastName = bodyString(req.body, 'lastName', { min: 1, max: 40 })!;
  const birthRaw = bodyString(req.body, 'birthDate')!;

  const phoneNumber = normalizePhone(phoneRaw) ?? fail(400, 'INVALID_PHONE', 'Enter a 10-digit US phone number');
  if (!/^[a-zA-Z0-9_]{3,30}$/.test(handle)) {
    fail(400, 'INVALID_HANDLE', 'Usernames use letters, numbers and underscores (3-30)');
  }
  if (handle.toLowerCase().startsWith('demo_') && process.env.NODE_ENV === 'production') {
    fail(400, 'INVALID_HANDLE', 'That username is reserved');
  }
  if (!/^\d{4}-\d{2}-\d{2}$/.test(birthRaw)) fail(400, 'INVALID_BIRTH_DATE', 'Birth date must be YYYY-MM-DD');
  const birthDate = new Date(`${birthRaw}T00:00:00Z`);
  if (Number.isNaN(birthDate.getTime())) fail(400, 'INVALID_BIRTH_DATE', 'Birth date is not a real date');
  const age = ageOn(birthDate, new Date());
  if (age < MIN_AGE) fail(403, 'UNDERAGE', `WTM is for people ${MIN_AGE} and over`);
  if (age > 120) fail(400, 'INVALID_BIRTH_DATE', 'Check your birth date');

  const [phoneTaken, handleTaken] = await Promise.all([
    prisma.user.findUnique({ where: { phoneNumber }, select: { id: true } }),
    prisma.user.findFirst({ where: { handle: { equals: handle, mode: 'insensitive' } }, select: { id: true } }),
  ]);
  if (phoneTaken) fail(409, 'PHONE_EXISTS', 'That phone number already has an account');
  if (handleTaken) fail(409, 'HANDLE_EXISTS', 'That username is taken');

  const user = await prisma.user.create({
    data: { phoneNumber, passwordHash: await hashPassword(password), handle, firstName, lastName, birthDate },
  });
  res.status(201).json({ token: generateToken(user.id), user: await serializeMe(user.id) });
});

export const login = handler('Login', async (req: Request, res: Response) => {
  const phoneRaw = bodyString(req.body, 'phoneNumber')!;
  const password = bodyString(req.body, 'password')!;
  const phoneNumber = normalizePhone(phoneRaw);
  checkRateLimit(phoneNumber ?? phoneRaw);
  const user = phoneNumber ? await prisma.user.findUnique({ where: { phoneNumber } }) : null;
  // Same answer for unknown number and wrong password.
  if (!user || !(await comparePassword(password, user.passwordHash))) {
    fail(401, 'INVALID_CREDENTIALS', 'Wrong phone number or password');
  }
  attempts.delete(phoneNumber!);
  res.json({ token: generateToken(user!.id), user: await serializeMe(user!.id) });
});
