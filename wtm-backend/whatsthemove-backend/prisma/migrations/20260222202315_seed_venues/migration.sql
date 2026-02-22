/*
  Warnings:

  - You are about to drop the column `city` on the `venues` table. All the data in the column will be lost.
  - You are about to drop the column `state` on the `venues` table. All the data in the column will be lost.
  - You are about to drop the column `zip_code` on the `venues` table. All the data in the column will be lost.
  - A unique constraint covering the columns `[place_id]` on the table `venues` will be added. If there are existing duplicate values, this will fail.
  - Added the required column `place_id` to the `venues` table without a default value. This is not possible if the table is not empty.
  - Made the column `latitude` on table `venues` required. This step will fail if there are existing NULL values in that column.
  - Made the column `longitude` on table `venues` required. This step will fail if there are existing NULL values in that column.

*/
-- AlterTable
ALTER TABLE "venues" DROP COLUMN "city",
DROP COLUMN "state",
DROP COLUMN "zip_code",
ADD COLUMN     "business_status" TEXT NOT NULL DEFAULT 'OPERATIONAL',
ADD COLUMN     "neighborhood" TEXT,
ADD COLUMN     "opening_hours" JSONB,
ADD COLUMN     "phone_number" TEXT,
ADD COLUMN     "place_id" TEXT NOT NULL,
ADD COLUMN     "price_level" INTEGER,
ADD COLUMN     "rating" DOUBLE PRECISION,
ADD COLUMN     "total_ratings" INTEGER,
ADD COLUMN     "types" TEXT[],
ADD COLUMN     "website" TEXT,
ALTER COLUMN "latitude" SET NOT NULL,
ALTER COLUMN "longitude" SET NOT NULL;

-- CreateIndex
CREATE UNIQUE INDEX "venues_place_id_key" ON "venues"("place_id");
