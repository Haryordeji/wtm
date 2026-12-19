-- One friendship row per pair of people, whichever way the request went
-- (docs/DECISIONS.md D-015). The (requester_id, addressee_id) unique index
-- only covers one direction, so two people requesting each other at the same
-- moment created two rows, and after both were accepted each showed the other
-- twice in their friend list.
--
-- Prisma can't express an index on an expression, so this one lives only
-- here. Prisma's diff ignores expression indexes (checked with
-- `prisma migrate diff`), so later migrations won't try to drop it.

-- 1. Two people who each requested the other both said yes: friends, as if
--    the second request had found the first.
UPDATE "friendships" AS f
SET "status" = 'accepted', "updated_at" = CURRENT_TIMESTAMP
WHERE f."status" = 'pending'
  AND EXISTS (
    SELECT 1 FROM "friendships" AS r
    WHERE r."requester_id" = f."addressee_id" AND r."addressee_id" = f."requester_id"
  );

-- 2. Keep one row per unordered pair: an accepted row over a pending one,
--    then the oldest.
DELETE FROM "friendships" AS f
USING (
  SELECT "id",
         ROW_NUMBER() OVER (
           PARTITION BY LEAST("requester_id", "addressee_id"), GREATEST("requester_id", "addressee_id")
           ORDER BY ("status" = 'accepted') DESC, "created_at" ASC, "id" ASC
         ) AS "rank"
  FROM "friendships"
) AS ranked
WHERE f."id" = ranked."id" AND ranked."rank" > 1;

-- 3. From now on the database refuses a second row for the same two people.
CREATE UNIQUE INDEX "friendships_unordered_pair_key"
  ON "friendships" (LEAST("requester_id", "addressee_id"), GREATEST("requester_id", "addressee_id"));
