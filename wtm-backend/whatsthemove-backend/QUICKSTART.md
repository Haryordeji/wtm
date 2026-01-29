# Quick Start Guide

This guide will get you up and running in 5 minutes.

## Step 1: Install Dependencies
```bash
npm install
```

## Step 2: Set Up Database

Make sure PostgreSQL is running, then create the database:
```bash
createdb whatsthemove
```

## Step 3: Configure Environment

Copy the example environment file:
```bash
cp .env.example .env
```

Edit `.env` and update the `DATABASE_URL` with your PostgreSQL credentials:
```
DATABASE_URL="postgresql://YOUR_USERNAME:YOUR_PASSWORD@localhost:5432/whatsthemove?schema=public"
```

Common default PostgreSQL setups:
- Username: `postgres`
- Password: `postgres` (or empty)
- Port: `5432`

Example:
```
DATABASE_URL="postgresql://postgres:postgres@localhost:5432/whatsthemove?schema=public"
```

## Step 4: Run Migrations & Seed

```bash
# Run migrations (creates tables)
npm run prisma:migrate

# When prompted, name it: init

# Generate Prisma client
npm run prisma:generate

# Seed database with venues
npm run prisma:seed
```

## Step 5: Start the Server

```bash
npm run dev
```

You should see:
```
🚀 Server running on http://localhost:3000
📍 Environment: development
```

## Step 6: Test It Works

Open another terminal and run:
```bash
curl http://localhost:3000/health
```

You should see:
```json
{"status":"ok","timestamp":"..."}
```

## Step 7: Create Your First User

```bash
curl -X POST http://localhost:3000/api/auth/register \
  -H "Content-Type: application/json" \
  -d '{
    "phoneNumber": "5551234567",
    "password": "test123",
    "handle": "testuser",
    "firstName": "Test",
    "lastName": "User",
    "age": 22,
    "college": "Princeton"
  }'
```

You should get back a user object and a JWT token!

## Troubleshooting

**"Database does not exist"**
- Run: `createdb whatsthemove`

**"Port 3000 already in use"**
- Change `PORT=3001` in `.env`

**"Prisma Client not generated"**
- Run: `npm run prisma:generate`

**Can't connect to PostgreSQL**
- Check PostgreSQL is running: `pg_isready`
- Verify credentials in `.env`

## Next Steps

1. ✅ Test all API endpoints (see README.md for examples)
2. ✅ Connect your iOS app to `http://localhost:3000/api`
3. ✅ Use Prisma Studio to view data: `npm run prisma:studio`

Happy coding! 🚀
