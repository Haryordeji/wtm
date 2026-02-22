-- Migration: venue_model_overhaul
-- Drops the old venues table and recreates it with the full schema.
-- Safe to run in dev. In production you'd migrate data instead.

DROP TABLE IF EXISTS "venues";

CREATE TABLE "venues" (
    "id"              TEXT NOT NULL,
    "place_id"        TEXT NOT NULL,
    "name"            TEXT NOT NULL,
    "address"         TEXT NOT NULL,
    "neighborhood"    TEXT,
    "latitude"        DOUBLE PRECISION NOT NULL,
    "longitude"       DOUBLE PRECISION NOT NULL,
    "rating"          DOUBLE PRECISION,
    "total_ratings"   INTEGER,
    "price_level"     INTEGER,
    "types"           TEXT[]           NOT NULL DEFAULT '{}',
    "business_status" TEXT             NOT NULL DEFAULT 'OPERATIONAL',
    "phone_number"    TEXT,
    "website"         TEXT,
    "opening_hours"   JSONB,
    "created_at"      TIMESTAMP(3)     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at"      TIMESTAMP(3)     NOT NULL,

    CONSTRAINT "venues_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "venues_place_id_key" ON "venues"("place_id");
