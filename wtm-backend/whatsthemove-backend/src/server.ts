import express from 'express';
import dotenv from 'dotenv';
import apiRoutes from './routes/api.routes';
import { convertRequestToCamelCase } from './middleware/case-converter.middleware';
import { pruneOldEvents } from './controllers/event.controller';
import { pickPage } from './web/pick-page';

dotenv.config();

const app = express();
const PORT = process.env.PORT || 3000;

// Behind a proxy in production, req.ip should be the client (rate limits).
if (process.env.TRUST_PROXY === '1') app.set('trust proxy', 1);
app.disable('x-powered-by');

// No CORS: the iOS app isn't a browser, and the vote page is same-origin.
app.use(express.json({ limit: '100kb' }));
app.use(convertRequestToCamelCase);

// Method and path only: never bodies, query strings (they can hold
// coordinates) or headers (they hold tokens).
app.use((req, _res, next) => {
  console.log(`${new Date().toISOString()} ${req.method} ${req.path}`);
  next();
});

app.get('/health', (_req, res) => {
  res.json({ status: 'ok', timestamp: new Date().toISOString() });
});

app.get('/p/:token', pickPage);
app.use('/api', apiRoutes);

app.use((_req, res) => {
  res.status(404).json({ error: { message: 'Route not found', code: 'NOT_FOUND' } });
});

// Malformed JSON and anything else that escaped a handler.
app.use((err: { status?: number; type?: string }, _req: express.Request, res: express.Response, _next: express.NextFunction) => {
  if (err.type === 'entity.parse.failed') {
    return res.status(400).json({ error: { message: 'Malformed JSON', code: 'BAD_JSON' } });
  }
  console.error('Unhandled error:', err);
  res.status(err.status ?? 500).json({ error: { message: 'Something went wrong', code: 'INTERNAL_ERROR' } });
});

app.listen(PORT, () => {
  console.log(`WTM API on http://localhost:${PORT} (${process.env.NODE_ENV || 'development'})`);
  // Housekeeping: interaction events are kept 90 days (D-016).
  pruneOldEvents().catch((e) => console.error('Prune events error:', e));
  setInterval(() => pruneOldEvents().catch((e) => console.error('Prune events error:', e)), 24 * 3600_000);
});
