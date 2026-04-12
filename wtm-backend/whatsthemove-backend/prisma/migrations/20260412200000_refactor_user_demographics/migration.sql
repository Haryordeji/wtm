-- Swap free-text demographics for closed-set dropdowns.
-- Removes `high_school`, replaces `employer` with `industry`, and nulls out
-- existing free-text neighborhood values since they won't match the canonical
-- NYC neighborhood id set.

ALTER TABLE "users" DROP COLUMN "high_school";
ALTER TABLE "users" DROP COLUMN "employer";
ALTER TABLE "users" ADD COLUMN "industry" TEXT;
UPDATE "users" SET "neighborhood" = NULL;

-- Precomputed tables reference the old demographic fields in their JSON
-- payloads. Clear them so the nightly jobs rebuild with the new field set
-- on the next boot.
DELETE FROM "affinity_matrices";
DELETE FROM "bar_profiles";
