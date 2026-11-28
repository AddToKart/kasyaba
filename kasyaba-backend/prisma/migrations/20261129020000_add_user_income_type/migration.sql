-- How the person's money comes in: 'salary', 'allowance' (students) or 'other'.
-- Optional, so existing accounts and older app versions are unaffected.
ALTER TABLE "users" ADD COLUMN "incomeType" TEXT;
