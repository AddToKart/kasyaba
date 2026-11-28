import { describe, expect, it } from 'vitest';
import { assertRestoreOwnership, type RestoreRecords } from './restore-ownership';

type Row = { id: string; userId: string | null };

/** A stand-in for the database that answers `id in [...]` lookups. */
function database(tables: Record<string, Row[]>) {
  const model = (name: string) => ({
    findMany: async ({ where }: { where: { id: { in: string[] } } }) =>
      (tables[name] ?? []).filter((row) => where.id.in.includes(row.id)),
  });
  return Object.fromEntries(
    [
      'financialAccount',
      'expenseCategory',
      'expenseEntry',
      'incomeEntry',
      'accountTransfer',
      'savingsGoal',
      'savingsContribution',
      'budget',
      'billTemplate',
    ].map((name) => [name, model(name)]),
  ) as any;
}

const backup = (records: Partial<RestoreRecords>): RestoreRecords => ({
  categories: [],
  accounts: [],
  expenses: [],
  incomes: [],
  transfers: [],
  goals: [],
  contributions: [],
  budgets: [],
  bills: [],
  ...records,
});

const tx = database({
  financialAccount: [
    { id: 'my-wallet', userId: 'me' },
    { id: 'their-wallet', userId: 'them' },
  ],
  expenseCategory: [
    { id: 'built-in', userId: null },
    { id: 'my-category', userId: 'me' },
    { id: 'their-category', userId: 'them' },
  ],
  savingsGoal: [{ id: 'their-goal', userId: 'them' }],
  savingsContribution: [{ id: 'their-contribution', userId: 'them' }],
  billTemplate: [{ id: 'their-bill', userId: 'them' }],
});

describe('assertRestoreOwnership', () => {
  it('allows my own and brand new records, and reports shared categories', async () => {
    const shared = await assertRestoreOwnership(
      tx,
      'me',
      backup({
        categories: [{ id: 'built-in' }, { id: 'my-category' }, { id: 'new-category' }],
        accounts: [{ id: 'my-wallet' }, { id: 'new-wallet' }],
        expenses: [{ id: 'new-expense', accountId: 'new-wallet', categoryId: 'built-in' }],
        goals: [{ id: 'new-goal' }],
      }),
    );
    expect([...shared]).toEqual(['built-in']);
  });

  it.each<[string, Partial<RestoreRecords>]>([
    ['their wallet', { accounts: [{ id: 'their-wallet' }] }],
    ['an expense pointing at their wallet', { expenses: [{ id: 'new', accountId: 'their-wallet' }] }],
    ['income pointing at their wallet', { incomes: [{ id: 'new', accountId: 'their-wallet' }] }],
    ['a transfer into their wallet', { transfers: [{ id: 'new', fromAccountId: 'my-wallet', toAccountId: 'their-wallet' }] }],
    ['their category', { categories: [{ id: 'their-category' }] }],
    ['a budget using their category', { budgets: [{ id: 'new', categoryId: 'their-category' }] }],
    ['their goal', { goals: [{ id: 'their-goal' }] }],
    ['their goal contribution', { contributions: [{ id: 'their-contribution' }] }],
    ['their bill', { bills: [{ id: 'their-bill' }] }],
  ])('refuses %s', async (_label, records) => {
    await expect(assertRestoreOwnership(tx, 'me', backup(records))).rejects.toMatchObject({
      statusCode: 409,
    });
  });
});
