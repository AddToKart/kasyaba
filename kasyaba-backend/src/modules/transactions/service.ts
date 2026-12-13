import { Prisma } from '@prisma/client';
import { prisma } from '../../config/database';
import { parseDateOnlyEnd, parseDateOnlyStart, parseTransactionDate } from '../../lib/transaction-dates';
import { inferTransactionStatus } from '../../lib/transaction-status';
import { ConflictError, NotFoundError } from '../../lib/errors';
import { ledgerNow } from '../../lib/ledger-time';
import { ESTIMATE_SOURCE } from '../../lib/estimate';
import type { CreateTransferInput, TransactionQuery, UpdateTransferInput } from './validation';

export interface UnifiedTransaction {
  id: string;
  accountId: string;
  categoryId: string | null;
  amount: string;
  title: string;
  date: Date;
  type: 'expense' | 'income' | 'transfer' | 'goal_deposit' | 'part_move';
  status: 'planned' | 'posted' | 'cancelled';
  categoryName: string;
  notes: string | null;
  isBill: boolean;
  /** The part of the split it came out of or went into. */
  bucketKey: string | null;
  /** The part that covered it when its own ran short. */
  coveredFrom: string | null;
  createdAt: Date;
}

/** Keeps `%` and `_` typed by the user from acting as wildcards. */
export function escapeLike(value: string): string {
  return value.replace(/[\\%_]/g, (match) => `\\${match}`);
}

function buildConditions(
  alias: string,
  dateColumn: string,
  query: TransactionQuery,
  userId: string,
  accountColumn: string | null = 'accountId',
): Prisma.Sql[] {
  const conditions: Prisma.Sql[] = [Prisma.sql`${Prisma.raw(`${alias}."userId"`)} = ${userId}`];
  if (query.from) {
    conditions.push(Prisma.sql`${Prisma.raw(`${alias}."${dateColumn}"`)} >= ${parseDateOnlyStart(query.from)}`);
  }
  if (query.to) {
    conditions.push(Prisma.sql`${Prisma.raw(`${alias}."${dateColumn}"`)} <= ${parseDateOnlyEnd(query.to)}`);
  }
  if (query.accountId && accountColumn) {
    conditions.push(Prisma.sql`${Prisma.raw(`${alias}."${accountColumn}"`)} = ${query.accountId}`);
  }
  if (query.status) {
    conditions.push(Prisma.sql`${Prisma.raw(`${alias}."status"`)} = ${query.status}::"TransactionStatus"`);
  }
  return conditions;
}

function buildUnion(userId: string, query: TransactionQuery): Prisma.Sql {
  const expenseConditions = buildConditions('e', 'spentAt', query, userId);
  if (query.categoryId) {
    expenseConditions.push(Prisma.sql`e."categoryId" = ${query.categoryId}`);
  }
  if (query.search) {
    const like = `%${escapeLike(query.search)}%`;
    expenseConditions.push(
      Prisma.sql`(e."description" ILIKE ${like} OR e."notes" ILIKE ${like} OR c."name" ILIKE ${like})`,
    );
  }

  const incomeConditions = buildConditions('i', 'receivedAt', query, userId);
  // The estimate from quick setup is not an income transaction.
  incomeConditions.push(Prisma.sql`i."source" <> ${ESTIMATE_SOURCE}`);
  if (query.search) {
    const like = `%${escapeLike(query.search)}%`;
    incomeConditions.push(Prisma.sql`(i."source" ILIKE ${like} OR i."notes" ILIKE ${like})`);
  }

  // A transfer belongs to both of its wallets.
  const transferConditions = buildConditions('t', 'transferredAt', query, userId, null);
  if (query.accountId) {
    transferConditions.push(
      Prisma.sql`(t."fromAccountId" = ${query.accountId} OR t."toAccountId" = ${query.accountId})`,
    );
  }
  if (query.search) {
    const like = `%${escapeLike(query.search)}%`;
    transferConditions.push(
      Prisma.sql`(t."notes" ILIKE ${like} OR to_account."name" ILIKE ${like})`,
    );
  }

  // A deposit toward a goal: money leaves the account it came from. Deposits
  // are always posted, so they only appear when posted entries are wanted.
  const depositConditions: Prisma.Sql[] = [Prisma.sql`d."userId" = ${userId}`];
  if (query.from) depositConditions.push(Prisma.sql`d."contributedAt" >= ${parseDateOnlyStart(query.from)}`);
  if (query.to) depositConditions.push(Prisma.sql`d."contributedAt" <= ${parseDateOnlyEnd(query.to)}`);
  if (query.accountId) depositConditions.push(Prisma.sql`d."accountId" = ${query.accountId}`);
  if (query.status && query.status !== 'posted') depositConditions.push(Prisma.sql`FALSE`);
  if (query.categoryId) depositConditions.push(Prisma.sql`FALSE`);
  if (query.search) {
    const like = `%${escapeLike(query.search)}%`;
    depositConditions.push(Prisma.sql`(d."notes" ILIKE ${like} OR g."name" ILIKE ${like})`);
  }

  // Money moved between parts of the split. One line per move: a record cut in
  // two when part of it was given back reads as the one move it was.
  // The move that comes with a goal deposit is shown as part of that deposit.
  const moveConditions: Prisma.Sql[] = [Prisma.sql`m."userId" = ${userId}`, Prisma.sql`m."contributionId" IS NULL`];
  if (query.from) moveConditions.push(Prisma.sql`m."movedAt" >= ${parseDateOnlyStart(query.from)}`);
  if (query.to) moveConditions.push(Prisma.sql`m."movedAt" <= ${parseDateOnlyEnd(query.to)}`);
  if (!query.moves || query.accountId || query.categoryId || query.search) moveConditions.push(Prisma.sql`FALSE`);
  if (query.status && query.status !== 'posted') moveConditions.push(Prisma.sql`FALSE`);

  return Prisma.sql`
    SELECT
      e."id",
      e."accountId",
      e."categoryId",
      e."amount"::text AS "amount",
      e."description" AS "title",
      e."spentAt" AS "date",
      'expense'::text AS "type",
      e."status"::text AS "status",
      c."name" AS "categoryName",
      e."notes",
      EXISTS (
        SELECT 1 FROM "bill_instances" b
        WHERE b."userId" = e."userId" AND b."expenseEntryId" = e."id"
      ) AS "isBill",
      e."bucketKey",
      (
        SELECT m."fromKey" FROM "bucket_moves" m
        WHERE m."expenseEntryId" = e."id" AND m."reason" = 'cover'
        LIMIT 1
      ) AS "coveredFrom",
      e."createdAt"
    FROM "expense_entries" e
    JOIN "expense_categories" c ON c."id" = e."categoryId"
    WHERE ${Prisma.join(expenseConditions, ' AND ')}

    UNION ALL

    SELECT
      i."id",
      i."accountId",
      NULL::text AS "categoryId",
      i."amount"::text AS "amount",
      i."source" AS "title",
      i."receivedAt" AS "date",
      'income'::text AS "type",
      i."status"::text AS "status",
      'Income'::text AS "categoryName",
      i."notes",
      FALSE AS "isBill",
      i."bucketKey",
      NULL::text AS "coveredFrom",
      i."createdAt"
    FROM "income_entries" i
    WHERE ${Prisma.join(incomeConditions, ' AND ')}

    UNION ALL

    SELECT
      t."id",
      t."fromAccountId" AS "accountId",
      NULL::text AS "categoryId",
      t."amount"::text AS "amount",
      CONCAT('Transfer to ', to_account."name") AS "title",
      t."transferredAt" AS "date",
      'transfer'::text AS "type",
      t."status"::text AS "status",
      'Transfer'::text AS "categoryName",
      t."notes",
      FALSE AS "isBill",
      NULL::text AS "bucketKey",
      NULL::text AS "coveredFrom",
      t."createdAt"
    FROM "account_transfers" t
    JOIN "financial_accounts" to_account ON to_account."id" = t."toAccountId"
    WHERE ${Prisma.join(transferConditions, ' AND ')}

    UNION ALL

    SELECT
      d."id",
      d."accountId",
      NULL::text AS "categoryId",
      ABS(d."amount")::text AS "amount",
      -- A negative deposit is money taken back off the goal because Savings no
      -- longer has it.
      CASE WHEN d."amount" < 0 THEN CONCAT('Taken out of ', g."name")
           ELSE CONCAT('Deposit to ', g."name") END AS "title",
      d."contributedAt" AS "date",
      'goal_deposit'::text AS "type",
      'posted'::text AS "status",
      -- A bought goal holds nothing any more: its deposits are history.
      CASE WHEN d."amount" < 0 THEN 'Goal lowered'
           WHEN g."status" = 'completed' THEN 'Goal done'
           ELSE 'Goal deposit' END AS "categoryName",
      d."notes",
      FALSE AS "isBill",
      NULL::text AS "bucketKey",
      -- The part it was paid from, when that was not Savings.
      (SELECT bm."fromKey" FROM "bucket_moves" bm WHERE bm."contributionId" = d."id" LIMIT 1) AS "coveredFrom",
      d."createdAt"
    FROM "savings_contributions" d
    JOIN "savings_goals" g ON g."id" = d."goalId"
    WHERE ${Prisma.join(depositConditions, ' AND ')}

    UNION ALL

    SELECT
      MIN(m."id") AS "id",
      NULL::text AS "accountId",
      NULL::text AS "categoryId",
      SUM(m."amount")::numeric(14, 2)::text AS "amount",
      m."reason" AS "title",
      m."movedAt" AS "date",
      'part_move'::text AS "type",
      'posted'::text AS "status",
      'Moved'::text AS "categoryName",
      NULL::text AS "notes",
      FALSE AS "isBill",
      m."toKey" AS "bucketKey",
      m."fromKey" AS "coveredFrom",
      MIN(m."createdAt") AS "createdAt"
    FROM "bucket_moves" m
    WHERE ${Prisma.join(moveConditions, ' AND ')}
    GROUP BY m."createdAt", m."movedAt", m."fromKey", m."toKey", m."reason", m."expenseEntryId"
  `;
}

export async function listTransactions(userId: string, query: TransactionQuery) {
  const union = buildUnion(userId, query);
  const skip = (query.page - 1) * query.limit;

  const [data, countRows] = await Promise.all([
    prisma.$queryRaw<UnifiedTransaction[]>(Prisma.sql`
      SELECT * FROM (${union}) entries
      ORDER BY
        CASE "status"
          WHEN 'posted' THEN 0
          WHEN 'planned' THEN 1
          ELSE 2
        END,
        "date" DESC,
        "id" DESC
      OFFSET ${skip}
      LIMIT ${query.limit}
    `),
    prisma.$queryRaw<Array<{ count: number }>>(Prisma.sql`
      SELECT COUNT(*)::int AS count FROM (${union}) entries
    `),
  ]);

  return {
    data,
    meta: { page: query.page, limit: query.limit, total: countRows[0]?.count ?? 0 },
  };
}

export async function createTransfer(userId: string, input: CreateTransferInput) {
  const transferredAt = parseTransactionDate(input.transferredAt);
  const status = inferTransactionStatus(transferredAt, input.status);

  if (input.clientMutationId) {
    const existing = await prisma.accountTransfer.findUnique({
      where: { clientMutationId: input.clientMutationId },
    });
    if (existing) {
      if (existing.userId !== userId) throw new ConflictError('Client mutation ID already used');
      return existing;
    }
  }

  const accounts = await prisma.financialAccount.findMany({
    where: {
      userId,
      id: { in: [input.fromAccountId, input.toAccountId] },
      isArchived: false,
    },
    select: { id: true },
  });
  if (accounts.length !== 2) throw new NotFoundError('Both transfer accounts must be active');

  try {
    return await prisma.accountTransfer.create({
      data: {
        userId,
        fromAccountId: input.fromAccountId,
        toAccountId: input.toAccountId,
        amount: input.amount,
        transferredAt,
        status,
        notes: input.notes,
        clientMutationId: input.clientMutationId,
      },
    });
  } catch (error) {
    if (
      input.clientMutationId &&
      error instanceof Prisma.PrismaClientKnownRequestError &&
      error.code === 'P2002'
    ) {
      const existing = await prisma.accountTransfer.findUnique({
        where: { clientMutationId: input.clientMutationId },
      });
      if (existing?.userId === userId) return existing;
      throw new ConflictError('Client mutation ID already used');
    }
    throw error;
  }
}

export async function updateTransfer(userId: string, id: string, input: UpdateTransferInput) {
  const transfer = await prisma.accountTransfer.findFirst({
    where: { id, userId },
    select: { id: true },
  });
  if (!transfer) throw new NotFoundError('Transfer not found');

  const transferredAt = input.transferredAt ? parseTransactionDate(input.transferredAt) : undefined;
  return prisma.accountTransfer.update({
    where: { id },
    data: {
      transferredAt,
      status: transferredAt ? inferTransactionStatus(transferredAt, input.status) : input.status,
    },
  });
}

export async function deleteTransfer(userId: string, id: string) {
  const transfer = await prisma.accountTransfer.findFirst({
    where: { id, userId },
    select: { id: true },
  });
  if (!transfer) throw new NotFoundError('Transfer not found');
  await prisma.accountTransfer.delete({ where: { id } });
}

/**
 * The account balance right after one posted transaction, counted in the same
 * way as the current balance. Entries on the same moment are ordered by when
 * they were recorded. For a transfer this is the sending account. Returns a
 * null balance for planned, cancelled or future-dated entries.
 */
export async function getBalanceAfter(userId: string, id: string) {
  const rows = await prisma.$queryRaw<Array<{ accountId: string; balance: string | null }>>(Prisma.sql`
    WITH movements AS (
      SELECT "id", "accountId", -"amount" AS "delta", "spentAt" AS "at", "createdAt",
             "status"::text AS "status", TRUE AS "isTarget"
        FROM "expense_entries" WHERE "userId" = ${userId}
      UNION ALL
      SELECT "id", "accountId", "amount", "receivedAt", "createdAt", "status"::text, TRUE
        FROM "income_entries" WHERE "userId" = ${userId} AND "source" <> ${ESTIMATE_SOURCE}
      UNION ALL
      SELECT "id", "fromAccountId", -"amount", "transferredAt", "createdAt", "status"::text, TRUE
        FROM "account_transfers" WHERE "userId" = ${userId}
      UNION ALL
      SELECT "id", "toAccountId", "amount", "transferredAt", "createdAt", "status"::text, FALSE
        FROM "account_transfers" WHERE "userId" = ${userId}
      UNION ALL
      SELECT "id", "accountId", -"amount", "contributedAt", "createdAt", 'posted', TRUE
        FROM "savings_contributions" WHERE "userId" = ${userId} AND "accountId" IS NOT NULL
    ),
    target AS (
      SELECT * FROM movements WHERE "id" = ${id} AND "isTarget"
    )
    SELECT
      target."accountId",
      CASE WHEN target."status" = 'posted' AND target."at" <= ${ledgerNow()} THEN (
        a."openingBalance" + COALESCE((
          SELECT SUM(m."delta") FROM movements m
          WHERE m."accountId" = target."accountId"
            AND m."status" = 'posted'
            AND (m."at", m."createdAt", m."id") <= (target."at", target."createdAt", target."id")
        ), 0)
      )::numeric(14, 2)::text END AS "balance"
    FROM target
    JOIN "financial_accounts" a ON a."id" = target."accountId" AND a."userId" = ${userId}
    LIMIT 1
  `);

  const row = rows[0];
  if (!row) throw new NotFoundError('Transaction not found');
  return { accountId: row.accountId, balanceAfter: row.balance };
}
