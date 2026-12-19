# The Move - Backend API

A socially-aware bar recommendation API for iOS that surfaces high-vibe locations based on real-time passive check-ins from friends, mutuals, and academic peers.

## Tech Stack

- **Runtime**: Node.js with TypeScript
- **Framework**: Express 5
- **Database**: PostgreSQL (persistent data)
- **Cache**: Redis (presence data, sessions)
- **Security**: Helmet, CORS

## Project Structure

```
src/
├── config/          # Environment configuration
│   └── index.ts     # Config loader with validation
├── db/              # Database connections
│   ├── index.ts     # Export barrel
│   ├── postgres.ts  # PostgreSQL pool & helpers
│   └── redis.ts     # Redis client & presence helpers
├── middleware/      # Express middleware
│   ├── index.ts     # Export barrel
│   ├── errorHandler.ts  # Error handling & ApiError class
│   └── requestLogger.ts # Request logging
├── routes/          # API routes (added in later phases)
│   └── index.ts     # Route aggregator
├── services/        # Business logic (added in later phases)
├── types/           # TypeScript types
│   ├── index.ts     # Export barrel
│   └── api.ts       # API response types
├── utils/           # Utility functions (added in later phases)
├── app.ts           # Express app factory
└── index.ts         # Server entry point
```

## Setup

### Prerequisites

- Node.js 20+
- PostgreSQL 15+
- Redis 7+

### Installation

```bash
# Install dependencies
npm install

# Copy environment config
cp .env.example .env

# Edit .env with your database credentials
```

### Environment Variables

See `.env.example` for all configuration options, including:

- Server settings (PORT, NODE_ENV)
- Database connections (PostgreSQL, Redis)
- Tunable algorithm parameters (weights, TTLs, radius values)

### Running

```bash
# Development (with hot reload)
npm run dev

# Production build
npm run build
npm start

# Type checking
npm run typecheck
```

## API Endpoints

### Health Check
- `GET /health` - Server health status

### API Info
- `GET /api` - API version information

## Phase 1 Checklist ✅

- [x] 1.1 Express/TypeScript scaffolding, folder structure
- [x] 1.2 Environment config (.env, config loader)
- [x] 1.3 PostgreSQL connection + connection pool
- [x] 1.4 Redis client setup
- [x] 1.5 Core middleware (error handler, request logger)

## Upcoming Phases

- **Phase 2**: Reference Data (colleges, neighborhoods, bars)
- **Phase 3**: Authentication (register, login, logout)
- **Phase 4**: User Profiles
- **Phase 5**: Social Graph (friendships)
- **Phase 6**: Location Permissions (iOS)
- **Phase 7**: Presence System (check-ins, geofencing)
- **Phase 8**: Recommendations Engine
- **Phase 9**: Polish & Hardening

## License

MIT
