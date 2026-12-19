import express from 'express';
import dotenv from 'dotenv';
import apiRoutes from './routes/api.routes';
import { startRetentionJob } from './jobs/retention.job';
import { redactPath, sendError } from './utils/http.util';
import { pickPage } from './web/pick-page';

dotenv.config();

const app = express();
const PORT = process.env.PORT || 3000;

// Behind a proxy in production, req.ip should be the client (rate limits).
if (process.env.TRUST_PROXY === '1') app.set('trust proxy', 1);
app.disable('x-powered-by');

// No CORS: the iOS app isn't a browser, and the vote page is same-origin.
app.use(express.json({ limit: '100kb' }));

// Method and path only: never bodies, query strings (they can hold
// coordinates) or headers (they hold tokens). Vote link tokens and ids in
// the path are replaced (redactPath).
app.use((req, _res, next) => {
  console.log(`${new Date().toISOString()} ${req.method} ${redactPath(req.path)}`);
  next();
});

app.get('/health', (_req, res) => {
  res.json({ status: 'ok', timestamp: new Date().toISOString() });
});

// Installed apps below this version are asked to update (GET /api/v1/status).
const MIN_APP_VERSION = process.env.MIN_APP_VERSION ?? '1.0';

app.get('/p/:token', pickPage);
app.get('/api/v1/status', (_req, res) => {
  res.json({ minAppVersion: MIN_APP_VERSION, serviceArea: 'New York City' });
});
app.use('/api/v1', apiRoutes);

app.use((_req, res) => {
  res.status(404).json({ error: { message: 'Route not found', code: 'NOT_FOUND' } });
});

// Request body errors (from the JSON parser) and anything else that escaped
// a handler. Client errors are never logged: a parse error carries the raw
// body, which can hold a password.
app.use((err: { status?: number; type?: string }, _req: express.Request, res: express.Response, _next: express.NextFunction) => {
  if (err.type === 'entity.parse.failed') return sendError(res, 400, 'INVALID_JSON', 'Malformed JSON');
  if (err.type === 'entity.too.large') return sendError(res, 413, 'PAYLOAD_TOO_LARGE', 'Request body is too large');
  if (err.status && err.status >= 400 && err.status < 500) return sendError(res, err.status, 'INVALID_REQUEST', 'Invalid request');
  console.error('Unhandled error:', err);
  sendError(res, 500, 'INTERNAL_ERROR', 'Something went wrong');
});

app.listen(PORT, () => {
  console.log(`WTM API on http://localhost:${PORT} (${process.env.NODE_ENV || 'development'})`);
  // Housekeeping (retention) runs in one process only (D-002): a second
  // server on the same database, like a test instance, starts with JOBS=off.
  if (process.env.JOBS === 'off') console.log('Background jobs are off (JOBS=off)');
  else startRetentionJob();
});
