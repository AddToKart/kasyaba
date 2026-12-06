-- A goal without a target date has no amount per payday, so it becomes a
-- "Save when I can" goal and is no longer set aside from safe-to-spend.
UPDATE "savings_goals"
SET "status" = 'flexible'
WHERE "targetDate" IS NULL AND "status" = 'active';
