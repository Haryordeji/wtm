-- A group pick's anchor (GPS rounded to ~100 m) is needed only while voting
-- is open. The retention job clears it once the pick expires (or is 2 days
-- old), so the columns must allow null.

-- AlterTable
ALTER TABLE "group_picks" ALTER COLUMN "anchor_lat" DROP NOT NULL,
ALTER COLUMN "anchor_lng" DROP NOT NULL;
