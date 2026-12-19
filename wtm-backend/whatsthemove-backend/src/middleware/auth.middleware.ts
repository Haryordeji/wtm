import { Request, Response, NextFunction } from 'express';
import jwt from 'jsonwebtoken';
import prisma from '../utils/prisma.util';

interface JwtPayload {
  userId: string;
}

declare global {
  namespace Express {
    interface Request {
      userId?: string;
    }
  }
}

const unauthorized = (res: Response, code: string, message: string) =>
  res.status(401).json({ error: { message, code } });

// Verifies the bearer token and that the account still exists, so a token
// from a deleted account stops working immediately (the app logs out on 401).
export const authenticateToken = async (req: Request, res: Response, next: NextFunction) => {
  const header = req.headers['authorization'];
  const token = header?.startsWith('Bearer ') ? header.slice(7) : null;
  if (!token) return unauthorized(res, 'UNAUTHORIZED', 'Authentication required');

  const secret = process.env.JWT_SECRET;
  if (!secret) {
    console.error('JWT_SECRET not configured');
    return res.status(500).json({ error: { message: 'Something went wrong', code: 'INTERNAL_ERROR' } });
  }

  let payload: JwtPayload;
  try {
    payload = jwt.verify(token, secret) as JwtPayload;
  } catch {
    return unauthorized(res, 'INVALID_TOKEN', 'Invalid or expired token');
  }
  try {
    const user = await prisma.user.findUnique({ where: { id: payload.userId }, select: { id: true } });
    if (!user) return unauthorized(res, 'INVALID_TOKEN', 'Account no longer exists');
  } catch (error) {
    console.error('Auth lookup error:', error);
    return res.status(500).json({ error: { message: 'Something went wrong', code: 'INTERNAL_ERROR' } });
  }
  req.userId = payload.userId;
  next();
};
