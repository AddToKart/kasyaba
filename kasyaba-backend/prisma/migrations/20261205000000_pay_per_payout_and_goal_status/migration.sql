-- Revision plan (Dec 5, 2026): pay is stored per payout, and goals can be
-- skipped for a payday, paused, or saved for without a deadline.

-- New goal statuses. They are used by the next migration, which runs in its
-- own transaction.
ALTER TYPE "GoalStatus" ADD VALUE IF NOT EXISTS 'skip_this_payday';
ALTER TYPE "GoalStatus" ADD VALUE IF NOT EXISTS 'flexible';

-- The payday a skipped goal counts again from.
ALTER TABLE "savings_goals" ADD COLUMN "skipUntil" TIMESTAMP(3);

-- Daily (arawan) pay: the rate and workdays it was worked out from.
ALTER TABLE "users" ADD COLUMN "dailyRate" DECIMAL(14,2);
ALTER TABLE "users" ADD COLUMN "workdaysPerWeek" INTEGER;

-- salaryAmount held a monthly figure M. It now holds the pay per payout P,
-- using the same conversion the app applied to M before (M ÷ 2, M × 12 ÷ 52,
-- M × 12 ÷ 26 or M), so everyone's paycheck stays the same amount.
UPDATE "users"
SET "salaryAmount" = ROUND(
  CASE LOWER(COALESCE("paydayFrequency", 'semi-monthly'))
    WHEN 'monthly' THEN "salaryAmount"
    WHEN 'weekly' THEN "salaryAmount" * 12 / 52
    WHEN 'bi-weekly' THEN "salaryAmount" * 12 / 26
    WHEN 'biweekly' THEN "salaryAmount" * 12 / 26
    ELSE "salaryAmount" / 2
  END,
  2
)
WHERE "salaryAmount" IS NOT NULL;
