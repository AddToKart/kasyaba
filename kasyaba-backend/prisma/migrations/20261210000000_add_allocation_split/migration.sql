-- Additive only: nothing is dropped or rewritten, so older app versions keep working.
ALTER TABLE "income_entries" ADD COLUMN "payPeriod" TIMESTAMP(3);
ALTER TABLE "income_entries" ADD COLUMN "bucketKey" TEXT;
ALTER TABLE "expense_entries" ADD COLUMN "bucketKey" TEXT;
ALTER TABLE "bill_templates" ADD COLUMN "bucketKey" TEXT;

CREATE TABLE "allocation_plans" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "effectiveFrom" TIMESTAMP(3) NOT NULL,
    "monthlyIncome" DECIMAL(14,2) NOT NULL,
    "payday" INTEGER NOT NULL,
    "buckets" JSONB NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "allocation_plans_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "bucket_moves" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "fromKey" TEXT NOT NULL,
    "toKey" TEXT NOT NULL,
    "amount" DECIMAL(14,2) NOT NULL,
    "movedAt" TIMESTAMP(3) NOT NULL,
    "reason" TEXT NOT NULL,
    "expenseEntryId" TEXT,
    "payBack" BOOLEAN NOT NULL DEFAULT true,
    "settledAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "bucket_moves_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "allocation_plans_userId_effectiveFrom_key" ON "allocation_plans"("userId", "effectiveFrom");
CREATE INDEX "bucket_moves_userId_movedAt_idx" ON "bucket_moves"("userId", "movedAt");
CREATE INDEX "bucket_moves_expenseEntryId_idx" ON "bucket_moves"("expenseEntryId");

ALTER TABLE "allocation_plans" ADD CONSTRAINT "allocation_plans_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "bucket_moves" ADD CONSTRAINT "bucket_moves_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "bucket_moves" ADD CONSTRAINT "bucket_moves_expenseEntryId_fkey" FOREIGN KEY ("expenseEntryId") REFERENCES "expense_entries"("id") ON DELETE CASCADE ON UPDATE CASCADE;
