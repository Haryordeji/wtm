-- Drop group pick member columns that nothing reads or writes: per-member
-- vibes and an "origin" neighborhood were planned for group picks but never
-- built (no backend code, seed or iOS code uses them; every row held the
-- defaults when this was written). Less stored about guests is better.
--
-- Apply only after every running API process uses a Prisma client generated
-- without these fields: an older client selects all member columns on guest
-- votes and would fail once they're gone.

-- AlterTable
ALTER TABLE "group_pick_members" DROP COLUMN "origin_label",
DROP COLUMN "origin_lat",
DROP COLUMN "origin_lng",
DROP COLUMN "vibes";
