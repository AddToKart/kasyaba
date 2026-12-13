-- A bought goal is filed under "Goal", not "Shopping". The category is not
-- offered when adding an expense; only "Goal achieved" uses it.
INSERT INTO "expense_categories" ("id", "name", "iconKey", "isArchived", "createdAt", "updatedAt")
VALUES (gen_random_uuid()::text, 'Goal', 'flag', false, now(), now())
ON CONFLICT DO NOTHING;

-- Goals bought before this change: the expense was saved in the same step as
-- the goal being marked done, under the goal's name and the Shopping category.
UPDATE "expense_entries" e
SET "categoryId" = goal_cat."id"
FROM "savings_goals" g, "expense_categories" shop, "expense_categories" goal_cat
WHERE goal_cat."userId" IS NULL AND goal_cat."name" = 'Goal'
  AND shop."id" = e."categoryId" AND shop."userId" IS NULL AND shop."name" = 'Shopping'
  AND g."userId" = e."userId" AND g."status" = 'completed' AND g."name" = e."description"
  AND e."bucketKey" IS NOT NULL
  AND abs(extract(epoch FROM (e."createdAt" - g."updatedAt"))) < 10;
