import { Request, Response, NextFunction } from 'express';

/**
 * Recursively converts object keys from snake_case to camelCase
 */
function toCamelCase(obj: any): any {
  if (obj === null || typeof obj !== 'object') {
    return obj;
  }

  if (Array.isArray(obj)) {
    return obj.map(toCamelCase);
  }

  const camelCased: any = {};
  
  for (const key in obj) {
    if (obj.hasOwnProperty(key)) {
      // Convert snake_case to camelCase
      const camelKey = key.replace(/_([a-z])/g, (_, letter) => letter.toUpperCase());
      camelCased[camelKey] = toCamelCase(obj[key]);
    }
  }

  return camelCased;
}

/**
 * Middleware to convert request body keys to camelCase
 * Handles both snake_case and camelCase input (idempotent)
 */
export const convertRequestToCamelCase = (req: Request, res: Response, next: NextFunction) => {
  if (req.body && typeof req.body === 'object') {
    req.body = toCamelCase(req.body);
  }
  next();
};