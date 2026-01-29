# WhatsTheMove Backend

Node.js/TypeScript/Express API for the WhatsTheMove social discovery app.

## Tech Stack

- **Runtime:** Node.js
- **Language:** TypeScript
- **Framework:** Express.js
- **Database:** PostgreSQL
- **ORM:** Prisma
- **Authentication:** JWT (jsonwebtoken)
- **Password Hashing:** bcrypt

## Getting Started

### Prerequisites

- Node.js (v18 or higher)
- PostgreSQL (v14 or higher)
- npm or yarn

### Installation

1. **Install dependencies:**
   ```bash
   npm install
   ```

2. **Set up environment variables:**
   ```bash
   cp .env.example .env
   ```
   
   Edit `.env` and update with your actual values:
   ```env
   DATABASE_URL="postgresql://username:password@localhost:5432/whatsthemove?schema=public"
   JWT_SECRET="your-super-secret-jwt-key-change-this"
   PORT=3000
   NODE_ENV=development
   ```

3. **Set up PostgreSQL database:**
   ```bash
   # Create the database
   createdb whatsthemove
   
   # Or using psql
   psql -U postgres
   CREATE DATABASE whatsthemove;
   \q
   ```

4. **Run Prisma migrations:**
   ```bash
   npm run prisma:migrate
   ```
   
   When prompted, name your migration (e.g., "init")

5. **Generate Prisma Client:**
   ```bash
   npm run prisma:generate
   ```

6. **Seed the database with sample venues:**
   ```bash
   npm run prisma:seed
   ```

### Running the Server

**Development mode (with hot reload):**
```bash
npm run dev
```

**Production mode:**
```bash
npm run build
npm start
```

The server will start on `http://localhost:3000`

### Verify Installation

Visit `http://localhost:3000/health` - you should see:
```json
{
  "status": "ok",
  "timestamp": "2026-01-29T..."
}
```

## API Documentation

See [API_SPEC.md](../API_SPEC.md) for complete API documentation.

### Quick API Overview

**Base URL:** `http://localhost:3000/api`

#### Authentication
- `POST /auth/register` - Create account
- `POST /auth/login` - Login

#### Users
- `GET /users/me` - Get current user profile
- `PUT /users/me` - Update profile
- `GET /users/search?q=query` - Search users
- `GET /users/:userId` - Get user by ID

#### Friends
- `GET /friends` - Get all friends and requests
- `POST /friends/request` - Send friend request
- `POST /friends/accept/:friendshipId` - Accept friend request
- `DELETE /friends/:friendshipId` - Remove friend/decline request

#### Close Friends
- `GET /close-friends` - Get all close friends and requests
- `POST /close-friends/request` - Send close friend request
- `POST /close-friends/accept/:closeFriendshipId` - Accept close friend request
- `DELETE /close-friends/:closeFriendshipId` - Remove close friend/decline request

#### Venues
- `GET /venues/recommendations` - Get personalized recommendations

## Development Tools

### Prisma Studio
Visual database browser:
```bash
npm run prisma:studio
```
Opens at `http://localhost:5555`

### Database Migrations
Create a new migration after schema changes:
```bash
npm run prisma:migrate
```

### Reset Database
⚠️ This will delete all data:
```bash
npx prisma migrate reset
```

## Project Structure

```
whatsthemove-backend/
├── prisma/
│   ├── schema.prisma          # Database schema
│   └── seed.ts                # Database seed script
├── src/
│   ├── controllers/           # Request handlers
│   │   ├── auth.controller.ts
│   │   ├── user.controller.ts
│   │   ├── friend.controller.ts
│   │   ├── close-friend.controller.ts
│   │   └── venue.controller.ts
│   ├── middleware/            # Express middleware
│   │   └── auth.middleware.ts
│   ├── routes/                # Route definitions
│   │   ├── auth.routes.ts
│   │   ├── user.routes.ts
│   │   ├── friend.routes.ts
│   │   ├── close-friend.routes.ts
│   │   └── venue.routes.ts
│   ├── utils/                 # Utility functions
│   │   ├── prisma.util.ts
│   │   ├── jwt.util.ts
│   │   └── password.util.ts
│   └── server.ts              # Main application entry
├── .env                       # Environment variables (not in git)
├── .env.example               # Environment template
├── package.json
└── tsconfig.json
```

## Testing the API

### Using cURL

**Register:**
```bash
curl -X POST http://localhost:3000/api/auth/register \
  -H "Content-Type: application/json" \
  -d '{
    "phoneNumber": "1234567890",
    "password": "password123",
    "handle": "johndoe",
    "firstName": "John",
    "lastName": "Doe",
    "age": 22,
    "college": "Princeton"
  }'
```

**Login:**
```bash
curl -X POST http://localhost:3000/api/auth/login \
  -H "Content-Type: application/json" \
  -d '{
    "phoneNumber": "1234567890",
    "password": "password123"
  }'
```

**Get Profile (requires token):**
```bash
curl -X GET http://localhost:3000/api/users/me \
  -H "Authorization: Bearer YOUR_JWT_TOKEN"
```

## Common Issues

### Port already in use
Change the `PORT` in `.env` to a different number (e.g., 3001)

### Database connection error
- Verify PostgreSQL is running: `pg_isready`
- Check DATABASE_URL in `.env` matches your PostgreSQL credentials
- Ensure the database exists: `psql -l`

### Prisma Client not generated
Run: `npm run prisma:generate`

## Next Steps

1. Test all endpoints using Postman or cURL
2. Connect your iOS app to the API
3. Implement proper error logging (e.g., Winston)
4. Add rate limiting for production
5. Set up proper environment configs for production deployment

## License

MIT
