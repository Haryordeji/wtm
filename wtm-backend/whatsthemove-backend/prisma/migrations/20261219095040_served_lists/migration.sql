-- CreateTable
CREATE TABLE "served_lists" (
    "id" TEXT NOT NULL,
    "user_id" TEXT NOT NULL,
    "mode" TEXT NOT NULL,
    "phase" TEXT,
    "anchor_kind" TEXT NOT NULL,
    "area_slug" TEXT,
    "vibe" TEXT,
    "candidate_count" INTEGER NOT NULL,
    "items" JSONB NOT NULL,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "served_lists_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "served_lists_user_id_created_at_idx" ON "served_lists"("user_id", "created_at");

-- CreateIndex
CREATE INDEX "served_lists_created_at_idx" ON "served_lists"("created_at");

-- AddForeignKey
ALTER TABLE "served_lists" ADD CONSTRAINT "served_lists_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
