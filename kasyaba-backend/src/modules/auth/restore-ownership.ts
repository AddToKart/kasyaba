import type { Prisma } from '@prisma/client';
import { ConflictError } from '../../lib/errors';

type BackupRecord = Record<string, any> | null | undefined;

export interface RestoreRecords {
  categories: BackupRecord[];
  accounts: BackupRecord[];
  expenses: BackupRecord[];
  incomes: BackupRecord[];
  transfers: BackupRecord[];
  goals: BackupRecord[];
  contributions: BackupRecord[];
  budgets: BackupRecord[];
  bills: BackupRecord[];
}

function idsFrom(records: BackupRecord[], ...keys: string[]): string[] {
  const found = new Set<string>();
  for (const record of records) {
    for (const key of keys) {
      const value = record?.[key];
      if (typeof value === 'string' && value.length > 0) found.add(value);
    }
  }
  return [...found];
}

/**
 * Restore writes records by their id, so every id in a backup, and every wallet
 * or category it points at, must be unused or already the caller's own.
 * Otherwise nothing is restored.
 *
 * Returns the ids of shared built-in categories, which restore must not change.
 */
export async function assertRestoreOwnership(
  tx: Prisma.TransactionClient,
  userId: string,
  records: RestoreRecords,
): Promise<Set<string>> {
  const refuse = () => {
    throw new ConflictError(
      'This backup contains records that belong to another account, so nothing was restored.',
    );
  };
  const { categories, accounts, expenses, incomes, transfers, goals, contributions, budgets, bills } =
    records;

  const owned: Array<[{ findMany: (args: any) => PromiseLike<Array<{ userId: string | null }>> }, string[]]> = [
    [
      tx.financialAccount,
      [
        ...idsFrom(accounts, 'id'),
        ...idsFrom([...expenses, ...incomes], 'accountId'),
        ...idsFrom(transfers, 'fromAccountId', 'toAccountId'),
      ],
    ],
    [tx.expenseEntry, idsFrom(expenses, 'id')],
    [tx.incomeEntry, idsFrom(incomes, 'id')],
    [tx.accountTransfer, idsFrom(transfers, 'id')],
    [tx.savingsGoal, idsFrom(goals, 'id')],
    [tx.savingsContribution, idsFrom(contributions, 'id')],
    [tx.budget, idsFrom(budgets, 'id')],
    [tx.billTemplate, idsFrom(bills, 'id')],
  ];

  for (const [model, ids] of owned) {
    if (ids.length === 0) continue;
    const rows = await model.findMany({ where: { id: { in: ids } }, select: { userId: true } });
    if (rows.some((row) => row.userId !== userId)) refuse();
  }

  // A category without an owner is built in and shared by every user.
  const categoryIds = [
    ...new Set([
      ...idsFrom(categories, 'id'),
      ...idsFrom([...expenses, ...budgets, ...bills], 'categoryId'),
    ]),
  ];
  if (categoryIds.length === 0) return new Set();
  const rows = await tx.expenseCategory.findMany({
    where: { id: { in: categoryIds } },
    select: { id: true, userId: true },
  });
  if (rows.some((row) => row.userId !== null && row.userId !== userId)) refuse();
  return new Set(rows.filter((row) => row.userId === null).map((row) => row.id));
}
