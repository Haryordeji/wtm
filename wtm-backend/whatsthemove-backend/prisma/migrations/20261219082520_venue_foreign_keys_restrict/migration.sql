-- People's history with a place (saves, ratings, dismissals, plans, tags,
-- reports, group pick options) used to cascade-delete with the venue, so a
-- venue data refresh could silently erase it. Venues are now deactivated, never
-- deleted (prisma/seed.ts), and deleting one that anything points at fails.

-- DropForeignKey
ALTER TABLE "dismissals" DROP CONSTRAINT "dismissals_venue_id_fkey";

-- DropForeignKey
ALTER TABLE "group_pick_options" DROP CONSTRAINT "group_pick_options_venue_id_fkey";

-- DropForeignKey
ALTER TABLE "plans" DROP CONSTRAINT "plans_venue_id_fkey";

-- DropForeignKey
ALTER TABLE "ratings" DROP CONSTRAINT "ratings_venue_id_fkey";

-- DropForeignKey
ALTER TABLE "saves" DROP CONSTRAINT "saves_venue_id_fkey";

-- DropForeignKey
ALTER TABLE "venue_reports" DROP CONSTRAINT "venue_reports_venue_id_fkey";

-- DropForeignKey
ALTER TABLE "venue_tags" DROP CONSTRAINT "venue_tags_venue_id_fkey";

-- AddForeignKey
ALTER TABLE "saves" ADD CONSTRAINT "saves_venue_id_fkey" FOREIGN KEY ("venue_id") REFERENCES "venues"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ratings" ADD CONSTRAINT "ratings_venue_id_fkey" FOREIGN KEY ("venue_id") REFERENCES "venues"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "dismissals" ADD CONSTRAINT "dismissals_venue_id_fkey" FOREIGN KEY ("venue_id") REFERENCES "venues"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "plans" ADD CONSTRAINT "plans_venue_id_fkey" FOREIGN KEY ("venue_id") REFERENCES "venues"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "venue_tags" ADD CONSTRAINT "venue_tags_venue_id_fkey" FOREIGN KEY ("venue_id") REFERENCES "venues"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "venue_reports" ADD CONSTRAINT "venue_reports_venue_id_fkey" FOREIGN KEY ("venue_id") REFERENCES "venues"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_pick_options" ADD CONSTRAINT "group_pick_options_venue_id_fkey" FOREIGN KEY ("venue_id") REFERENCES "venues"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
