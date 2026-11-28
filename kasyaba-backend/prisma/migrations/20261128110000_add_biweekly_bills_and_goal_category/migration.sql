-- Additive only: existing rows and older app versions are unaffected.

-- Bills that repeat every two weeks.
ALTER TYPE "BillRecurrence" ADD VALUE IF NOT EXISTS 'biweekly';

-- Optional category chosen when creating a savings goal.
ALTER TABLE "savings_goals" ADD COLUMN "category" TEXT;
