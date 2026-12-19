-- Events keep no place (D-035): the places someone was shown or acted on say
-- roughly where they were, and the engine now gets its memory of skipped
-- picks from the phone instead.
-- AlterTable
ALTER TABLE "events" DROP COLUMN "venue_id";
