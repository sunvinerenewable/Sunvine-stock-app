import { Request, Response, NextFunction } from 'express';
import jwt from 'jsonwebtoken';
import { getDb } from './db.js';
import { UserRole } from '@sunvine/shared';

function signingKey(): string {
  const value = process.env.JWT_SECRET;
  if (!value || value.length < 32) throw new Error('Configure JWT_SECRET with at least 32 characters');
  return value;
}

export interface AuthUser {
  id: string;
  organizationId: string;
  username: string;
  role: UserRole;
}

declare global {
  namespace Express {
    interface Request {
      user?: AuthUser;
    }
  }
}

export function generateToken(user: AuthUser): string {
  return jwt.sign(
    {
      id: user.id,
      organizationId: user.organizationId,
      username: user.username,
      role: user.role,
    },
    signingKey(),
    { expiresIn: '7d' }
  );
}

export async function authenticate(req: Request, res: Response, next: NextFunction) {
  const authHeader = req.headers.authorization;
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    res.status(401).json({ error: 'UNAUTHORIZED', message: 'Missing or malformed Authorization header' });
    return;
  }

  const token = authHeader.split(' ')[1];
  try {
    const payload = jwt.verify(token, signingKey(), { algorithms: ['HS256'] }) as AuthUser;
    const db = await getDb();
    
    // Check if user is active in DB
    const result = await db.query(
      'SELECT id, organization_id, username, role, active FROM users WHERE id = $1 AND organization_id = $2',
      [payload.id, payload.organizationId]
    );

    if (result.rows.length === 0 || !result.rows[0].active) {
      res.status(401).json({ error: 'UNAUTHORIZED', message: 'User account is inactive or not found' });
      return;
    }

    req.user = {
      id: result.rows[0].id,
      organizationId: result.rows[0].organization_id,
      username: result.rows[0].username,
      role: result.rows[0].role as UserRole,
    };

    next();
  } catch (err) {
    res.status(401).json({ error: 'AUTH_EXPIRED', message: 'Invalid or expired token' });
  }
}

export function requireRole(allowedRoles: UserRole[]) {
  return (req: Request, res: Response, next: NextFunction) => {
    if (!req.user) {
      res.status(401).json({ error: 'UNAUTHORIZED', message: 'Authentication required' });
      return;
    }

    if (!allowedRoles.includes(req.user.role)) {
      res.status(403).json({ error: 'FORBIDDEN', message: `Role ${req.user.role} does not have required permissions` });
      return;
    }

    next();
  };
}
