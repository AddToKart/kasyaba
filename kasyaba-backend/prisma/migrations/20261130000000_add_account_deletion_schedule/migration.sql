-- When set, the account is waiting to be deleted: it is removed once this time
-- has passed, unless its owner signs in before then and keeps it. Optional, so
-- existing accounts are unaffected.
ALTER TABLE "users" ADD COLUMN "deletionScheduledAt" TIMESTAMP(3);

CREATE INDEX "users_deletionScheduledAt_idx" ON "users"("deletionScheduledAt");
