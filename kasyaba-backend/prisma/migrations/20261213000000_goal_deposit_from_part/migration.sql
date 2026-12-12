-- A goal deposit paid from another part (Personal spending) moves the money
-- into Savings first. The move now points at its deposit, so Activity shows
-- one line and deleting the deposit takes the move with it.
ALTER TABLE "bucket_moves" ADD COLUMN "contributionId" TEXT;

CREATE INDEX "bucket_moves_contributionId_idx" ON "bucket_moves"("contributionId");

ALTER TABLE "bucket_moves"
  ADD CONSTRAINT "bucket_moves_contributionId_fkey"
  FOREIGN KEY ("contributionId") REFERENCES "savings_contributions"("id")
  ON DELETE CASCADE ON UPDATE CASCADE;
