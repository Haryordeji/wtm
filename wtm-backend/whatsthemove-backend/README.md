# WTM API

The API behind the WTM iOS app: recommendations, friends, plans and group votes. Node, Express, TypeScript, Prisma and PostgreSQL.

How it fits together (endpoints, data model, the recommendation engine): `docs/ARCHITECTURE.md` at the repo root. Why it's built this way: `docs/DECISIONS.md`.

## Run it locally

```bash
npm install
cp .env.example .env              # set DATABASE_URL and JWT_SECRET
npx prisma migrate dev            # creates the schema in the database from DATABASE_URL
npm run db:seed                   # 1,947 NYC venues from OpenStreetMap
npm run db:seed -- --demo         # optional: a fake social world to develop against
npm run dev                       # http://localhost:3000
```

## Check it

```bash
npx tsc --noEmit                  # types
npm test                          # unit tests (node:test)
BASE_URL=http://localhost:3000 npm run smoke   # end-to-end and privacy checks, server running
NODE_ENV=test npm run eval        # offline recommendation quality report
```

Place data © OpenStreetMap contributors (ODbL).
