import express from 'express';
import cors from 'cors';
import dotenv from 'dotenv';
import authRoutes from './routes/auth.routes';
import userRoutes from './routes/user.routes';
import friendRoutes from './routes/friend.routes';
import closeFriendRoutes from './routes/close-friend.routes';
import venueRoutes from './routes/venue.routes';
import preferenceRoutes from './routes/preference.routes';
import favoriteBarRoutes from './routes/favorite-bar.routes';
import presenceRoutes from './routes/presence.routes';
import debugRoutes from './routes/debug.routes';
import { convertRequestToCamelCase } from './middleware/case-converter.middleware';
import { startPresenceCleanupJob } from './jobs/presence-cleanup';
import { startAffinityMatrixJob } from './jobs/affinity-matrix.job';
import { startBarProfileJob } from './jobs/bar-profile.job';

// Load environment variables
dotenv.config();

const app = express();
const PORT = process.env.PORT || 3000;

// Middleware
app.use(cors());
app.use(express.json());
app.use(convertRequestToCamelCase);

// Request logging middleware
app.use((req, res, next) => {
  console.log(`${new Date().toISOString()} - ${req.method} ${req.path}`);
  next();
});

// Health check
app.get('/health', (req, res) => {
  res.json({ status: 'ok', timestamp: new Date().toISOString() });
});

// API Routes
app.use('/api/auth', authRoutes);
app.use('/api/users', userRoutes);
app.use('/api/friends', friendRoutes);
app.use('/api/close-friends', closeFriendRoutes);
app.use('/api/venues', venueRoutes);
app.use('/api/preferences', preferenceRoutes);
app.use('/api/favorite-bars', favoriteBarRoutes);
app.use('/api/presence', presenceRoutes);

// Debug endpoints — gated inside the controllers to 404 in production, but
// we mount them unconditionally so dev/staging don't need conditional wiring.
app.use('/api/debug', debugRoutes);

// 404 handler
app.use((req, res) => {
  res.status(404).json({
    error: {
      message: 'Route not found',
      code: 'NOT_FOUND',
    },
  });
});

// Error handler
app.use((err: any, req: express.Request, res: express.Response, next: express.NextFunction) => {
  console.error('Error:', err);
  res.status(err.status || 500).json({
    error: {
      message: err.message || 'Internal server error',
      code: err.code || 'INTERNAL_ERROR',
      ...(process.env.NODE_ENV === 'development' && { stack: err.stack }),
    },
  });
});

app.listen(PORT, () => {
  console.log(`🚀 Server running on http://localhost:${PORT}`);
  console.log(`📍 Environment: ${process.env.NODE_ENV || 'development'}`);
  startPresenceCleanupJob();
  startAffinityMatrixJob();
  startBarProfileJob();
});
